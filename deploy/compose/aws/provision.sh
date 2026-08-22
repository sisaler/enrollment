#!/bin/sh
#
# The AWS exercise: provision real CloudFormation against the emulator, assert
# on it correctly, and then demonstrate the trap that makes asserting correctly
# necessary.
#
# Run it with:
#
#   docker compose -f deploy/compose/compose.yaml -f deploy/compose/sandbox.yaml \
#       run --rm awscli
#
# Every assertion below describes a resource. None reads stack status. That is
# the whole point of the fourth section, and the reason the first three are
# written the way they are.

set -eu

STACK=enrollment-sandbox
BUCKET=enrollment-sandbox-documents
TRAP_STACK=enrollment-sandbox-broker

failures=0
pass() { printf '  ok    %s\n' "$1"; }
note() { printf '  note  %s\n' "$1"; }
# Both on standard output, deliberately. This script's output is a report meant
# to be read top to bottom, and a failure written to standard error arrives
# somewhere else in the transcript entirely.
fail() {
    printf '  FAIL  %s\n' "$1"
    failures=$((failures + 1))
}

# A property this emulator does not implement. Reported rather than failed --
# but reported the other way round if it ever starts working, because a note in
# SANDBOX.md that has quietly stopped being true is worse than no note.
known_gap() {
    description="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        fail "${description} now works. The emulator has changed; update SANDBOX.md."
    else
        note "${description} was silently dropped (see SANDBOX.md)"
    fi
}

# Re-runnable on purpose. A sandbox somebody runs twice and which fails the
# second time teaches them to stop running it.
drop_stack() {
    if aws cloudformation describe-stacks --stack-name "$1" >/dev/null 2>&1; then
        aws cloudformation delete-stack --stack-name "$1"
        aws cloudformation wait stack-delete-complete --stack-name "$1" || true
    fi
}

echo "0. Starting from nothing"
drop_stack "${STACK}"
drop_stack "${TRAP_STACK}"
pass "any previous run's stacks are gone"

echo
echo "1. Provisioning a real CloudFormation template"
aws cloudformation create-stack \
    --stack-name "${STACK}" \
    --template-body file:///aws/bucket-and-role.yaml \
    --parameters "ParameterKey=BucketName,ParameterValue=${BUCKET}" \
    --capabilities CAPABILITY_IAM >/dev/null
aws cloudformation wait stack-create-complete --stack-name "${STACK}"
pass "stack ${STACK} reached CREATE_COMPLETE"

echo
echo "2. Asserting by describing the resources, never the stack"
# The distinction this whole ticket turns on. Stack status is what the emulator
# reports about its own bookkeeping; these calls ask the services themselves
# whether the things exist.
if aws s3api head-bucket --bucket "${BUCKET}" >/dev/null 2>&1; then
    pass "the bucket exists (s3api head-bucket)"
else
    fail "the bucket does not exist, despite the stack reporting complete"
fi

ROLE_NAME="$(
    aws cloudformation describe-stacks --stack-name "${STACK}" \
        --query "Stacks[0].Outputs[?OutputKey=='RoleName'].OutputValue" --output text
)"
if aws iam get-role --role-name "${ROLE_NAME}" >/dev/null 2>&1; then
    pass "the role exists (iam get-role ${ROLE_NAME})"
else
    fail "the role ${ROLE_NAME} does not exist"
fi

POLICIES="$(aws iam list-role-policies --role-name "${ROLE_NAME}" --query "PolicyNames" --output text)"
if [ "${POLICIES}" = "read-documents" ]; then
    pass "the role carries its inline policy (never evaluated here -- IAM enforcement is off)"
else
    fail "the role's inline policies are '${POLICIES}', expected 'read-documents'"
fi

# And then a level deeper, because the resource existing is not the same as the
# resource being what the template said. This is the sharper half of the lesson
# in section 4: `AWS::S3::Bucket' is a resource type the emulator *does*
# implement, and it still discards two of the three properties below without
# saying so. A describe-the-resource assertion passes; only a
# describe-the-property assertion catches it.
if aws s3api get-bucket-encryption --bucket "${BUCKET}" >/dev/null 2>&1; then
    pass "BucketEncryption was applied (metadata only here -- no bytes are encrypted at rest)"
else
    fail "BucketEncryption was not applied"
fi

known_gap "LifecycleConfiguration" \
    aws s3api get-bucket-lifecycle-configuration --bucket "${BUCKET}"
known_gap "PublicAccessBlockConfiguration" \
    aws s3api get-public-access-block --bucket "${BUCKET}"

echo
echo "3. Secrets Manager and SSM hold a value and give it back"
# The config-and-secrets path 24 will rely on, exercised before it does.
aws secretsmanager delete-secret --secret-id enrollment/sandbox/master-key \
    --force-delete-without-recovery >/dev/null 2>&1 || true
aws secretsmanager create-secret --name enrollment/sandbox/master-key \
    --secret-string "not-a-real-key" >/dev/null
SECRET="$(
    aws secretsmanager get-secret-value --secret-id enrollment/sandbox/master-key \
        --query SecretString --output text
)"
if [ "${SECRET}" = "not-a-real-key" ]; then
    pass "Secrets Manager returned the value it was given"
else
    fail "Secrets Manager returned '${SECRET}'"
fi

aws ssm put-parameter --name /enrollment/sandbox/kyc-timeout-seconds \
    --value "86400" --type SecureString --overwrite >/dev/null
PARAMETER="$(
    aws ssm get-parameter --name /enrollment/sandbox/kyc-timeout-seconds \
        --with-decryption --query Parameter.Value --output text
)"
if [ "${PARAMETER}" = "86400" ]; then
    pass "SSM returned the SecureString it was given"
else
    fail "SSM returned '${PARAMETER}'"
fi

echo
echo "4. The trap, on purpose: a green stack that created nothing"
aws cloudformation create-stack \
    --stack-name "${TRAP_STACK}" \
    --template-body file:///aws/unsupported-resource.yaml >/dev/null
aws cloudformation wait stack-create-complete --stack-name "${TRAP_STACK}"
STATUS="$(
    aws cloudformation describe-stacks --stack-name "${TRAP_STACK}" \
        --query "Stacks[0].StackStatus" --output text
)"
echo "  stack ${TRAP_STACK} reports ${STATUS}"

CLUSTERS="$(aws kafka list-clusters --query "length(ClusterInfoList)" --output text 2>/dev/null || echo 0)"
if [ "${STATUS}" = "CREATE_COMPLETE" ] && [ "${CLUSTERS}" = "0" ]; then
    pass "and no broker exists. This is why stack status is never the assertion."
else
    fail "expected CREATE_COMPLETE with zero clusters, got ${STATUS} with ${CLUSTERS}"
fi

echo
if [ "${failures}" -eq 0 ]; then
    echo "The AWS exercise passed. See deploy/compose/SANDBOX.md for what it means."
else
    echo "${failures} check(s) failed." >&2
    exit 1
fi
