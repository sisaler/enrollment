# Tests fake only third parties; nothing we own is ever mocked

There is exactly one seam in the codebase: outbound calls to parties we do not own (Google OIDC, the KYC provider, self-exclusion registries, the email sender) go through behaviours whose implementation module is resolved from application environment. Tests bind scriptable fakes there, drive the system with real HTTP into the gateway, and assert on real Postgres rows and real Kafka messages. No internal module is ever mocked.

Where that seam lives is ADR-0013.

## Consequences

The integration suite takes minutes and needs a container runtime in CI. That cost is accepted deliberately: the properties this system exists to guarantee are properties of the whole path, so a test that mocks the player store stops exercising the unique constraint that *is* the guarantee, and would pass while the system was broken.

Relatedly, there is no clock abstraction anywhere. The KYC timeout is already a per-country configuration value, so tests set it to milliseconds and exercise the real timeout path through a production knob. Do not introduce a mockable clock — it would be a second seam earning nothing.
