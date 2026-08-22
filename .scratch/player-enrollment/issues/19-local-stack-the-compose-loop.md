# 19 — Local stack: the compose loop

**What to build:** One command brings the whole system up on a developer's machine — every application, Postgres, and Kafka — and a developer who has just cloned the repository can reach the gateway and complete a sign-in against it. This is the daily loop, and it is the environment every later deployment ticket is compared against.

**Blocked by:** 01.

**Status:** ready-for-agent

- [ ] One documented command brings the full stack up, and one takes it down cleanly.
- [ ] Each application runs as its own container from a release, not from a development shell.
- [ ] Configuration and secrets reach a running node through the environment, never baked into an image.
- [ ] The cluster forms: any node can locate a given Player's process.
- [ ] The gateway is reachable from the host and answers its health endpoint.
- [ ] A developer with only Docker installed can do all of the above from a clean clone, on Apple Silicon, with no manual editing of any file.
- [ ] Memory and CPU needed by the full stack are measured and written down. The published footprint of any single component is not the number that matters.
- [ ] Testcontainers-backed tests are untouched by this ticket and still pass.
