# The Document Store is a fifth behaviour at the single seam, not infrastructure

Identity Documents are held by a third party we do not own. Reaching it goes through a behaviour resolved from application environment, alongside the KYC provider, the self-exclusion registry, the email sender and the OIDC token verifier. This adds a fifth member to the existing seam; it does not add a second seam.

The alternative was real: floci is a LocalStack drop-in, so a `LocalStackContainer` under Testcontainers would have given the integration suite a real S3-compatible endpoint, and object storage would then have sat beside Postgres and Kafka as infrastructure rather than behind a fake.

## Consequences

The integration suite gains no new container, and the logic that actually carries risk — envelope encryption, the retention sweep, erasure — is exercised against an in-process fake that can be scripted to misbehave the way the other fakes are: reject an Upload Grant, accept a document twice, lose one, expire a grant early.

The cost is that no test in the normal suite proves we speak S3's wire protocol correctly. That proof lives in the smoke test against the deployed stack, and nowhere else. If the adapter drifts from real S3, the integration suite stays green — accepted, because the same is already true of every other adapter behind this seam.

Note the asymmetry with Postgres and Kafka, which are real in tests. Those are infrastructure we operate. The Document Store is a vendor we call. The line the seam draws is ownership, not protocol.
