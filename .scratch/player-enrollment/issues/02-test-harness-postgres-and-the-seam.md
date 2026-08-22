# 02 — Test harness: Postgres and the seam

**What to build:** The test environment slice 03 needs, and nothing more. **This is prefactoring, not a tracer bullet.** Scoped deliberately to Postgres only — Kafka arrives in slice 06, which is the first slice that actually needs it. Building a broker four slices before anything publishes to it is exactly the horizontal infrastructure work tracer bullets exist to avoid.

**Blocked by:** 01.

**Status:** ready-for-agent

- [ ] A Common Test suite starts Postgres in a container and tears it down cleanly, including after a failing test.
- [ ] Schema migrations run against the container at suite start.
- [ ] A test writes a row and reads it back.
- [ ] Third-party adapters resolve from application environment, with real implementations bound in production and fakes in the test profile.
- [ ] This is established as the only seam in the codebase; no other mocking mechanism is introduced, now or later. The seam gains a fifth member in 20 (the Document Store, ADR-0009) — shape it so a fifth behaviour is an addition, not a rework.
- [ ] The harness runs in CI on a clean machine with no manual setup.
