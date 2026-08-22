#!/usr/bin/env bash
#
# Checks the four claims the local stack makes, against a stack that is already
# up. Nothing here is a substitute for the test suite -- it asserts on the
# deployment, not on the code -- and everything it does, a developer could do by
# hand from a terminal.
#
#   1. The gateway answers its health endpoint from the host.
#   2. Every application container is in the cluster and sees all the others.
#   3. A process registered on one node is found, by pid, from another.
#   4. Postgres and Kafka are up and accepting connections.
#
# Usage: deploy/compose/verify.sh

set -euo pipefail

COMPOSE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/compose.yaml"
compose() { docker compose -f "${COMPOSE_FILE}" "$@"; }

GATEWAY_URL="http://localhost:${GATEWAY_PORT:-8080}"
APPS=(
    enrollment_gateway
    enrollment_orchestrator
    player_store
    country_rules
    kyc_service
    promo_service
    notification_service
    scheduler
)
EXPECTED_PEERS=$((${#APPS[@]} - 1))
# Unique per run. A fixed key would be claimed by the first run's probe, which
# outlives it, and every later run would fail to register rather than reporting
# on the cluster.
PROBE_KEY="<<\"verify-probe-$$-$(date +%s)\">>"

failures=0
pass() { printf '  ok    %s\n' "$1"; }
fail() {
    printf '  FAIL  %s\n' "$1" >&2
    failures=$((failures + 1))
}

# Evaluates an Erlang expression on the running node inside a container and
# prints its value. `enrollment-ctl' is the same wrapper an operator uses for a
# remote console; nothing here is a back door opened for this script.
#
# `eval', not `rpc': the release's `rpc' subcommand takes a module, a function
# and arguments, not an expression, and hands anything else back as a usage
# banner with a zero exit status -- which would be read here as an answer.
#
# The expression must *return* its answer rather than print it. `eval' prints
# the value of the expression itself, so an expression that also printed would
# produce its output followed by `ok'.
node_eval() {
    local service="$1" expression="$2"
    compose exec -T "${service}" enrollment-ctl eval "${expression}"
}

# A node name comes back as a quoted Erlang atom, on its own line. Stripping the
# quotes and the whitespace in a named function keeps that quoting out of the
# command substitutions below, where nesting it is a good way to produce a
# script that parses but does something else.
plain_atom() {
    tr -d "'" | tr -d '[:space:]'
}

echo "1. The gateway answers from the host"
if health="$(curl -fsS --max-time 5 "${GATEWAY_URL}/health")"; then
    pass "GET ${GATEWAY_URL}/health -> ${health}"
else
    fail "GET ${GATEWAY_URL}/health did not answer"
fi

echo "2. Every node is in the cluster"
for service in "${APPS[@]}"; do
    peers="$(node_eval "${service}" 'length(nodes()).' | tr -d '[:space:]')"
    if [[ "${peers}" == "${EXPECTED_PEERS}" ]]; then
        pass "${service} sees ${peers} other nodes"
    else
        fail "${service} sees ${peers} other nodes, expected ${EXPECTED_PEERS}"
    fi
done

echo "3. A process on one node is located from another"
# Registered on player_store, looked up from the gateway. The assertion is on
# the node the returned pid lives on: a registry that was only node-local would
# answer `undefined' here, and one that returned a local impostor would answer
# with the gateway's own node.
owner="$(node_eval player_store "
    Pid = spawn(fun() -> timer:sleep(60000) end),
    ok = enrollment_cluster_registry:register_player(${PROBE_KEY}, Pid),
    node(Pid).
" | plain_atom)"

found="$(node_eval enrollment_gateway "
    case enrollment_cluster_registry:whereis_player(${PROBE_KEY}) of
        undefined -> undefined;
        Pid -> node(Pid)
    end.
" | plain_atom)"

if [[ -n "${owner}" && "${found}" == "${owner}" ]]; then
    pass "gateway located the process running on ${owner}"
else
    fail "gateway located '${found}', expected '${owner}'"
fi

# The probe would otherwise hold its key for a minute and keep a process alive
# on a node this script does not own.
node_eval player_store "
    case enrollment_cluster_registry:whereis_player(${PROBE_KEY}) of
        undefined -> ok;
        Pid -> exit(Pid, kill)
    end.
" >/dev/null

echo "4. Postgres and Kafka accept connections"
if compose exec -T postgres pg_isready -U enrollment -d enrollment >/dev/null 2>&1; then
    pass "postgres is accepting connections"
else
    fail "postgres is not accepting connections"
fi

if compose exec -T kafka /opt/kafka/bin/kafka-broker-api-versions.sh \
    --bootstrap-server localhost:9092 >/dev/null 2>&1; then
    pass "kafka is answering on its internal listener"
else
    fail "kafka is not answering on its internal listener"
fi

echo
if ((failures == 0)); then
    echo "The stack is up and the cluster has formed."
else
    echo "${failures} check(s) failed." >&2
    exit 1
fi
