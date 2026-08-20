# 06 — Status changes reach Kafka

**What to build:** Every Status transition becomes an event other services can react to, published so the source of truth and the event stream cannot disagree. This slice brings Kafka into the test harness, because this is the first slice that needs it.

**Blocked by:** 05.

**Status:** ready-for-agent

- [ ] The test harness starts Kafka alongside Postgres and creates topics before tests run.
- [ ] Every Status transition appears on the status topic, keyed by Player so per-Player ordering holds.
- [ ] Messages carry old Status, new Status and country.
- [ ] The Status event and its outbox entry are written inside a single transaction.
- [ ] A crash between the transaction and the publish still results in the message being published once the relay resumes.
- [ ] No message is ever published for a transition that was not durably recorded first.
- [ ] Tests consume the real topic to assert, never an in-process stub.
