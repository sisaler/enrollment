# 28 — Platform sandbox: observability and AWS, early

**What to build:** A place to learn the platform tools now, against real telemetry, without waiting for the Enrollment behaviour that will eventually fill them. Prometheus, Grafana, tracing and the AWS emulator come up beside the compose loop, and a first real CloudFormation template provisions against the emulator.

**This is a learning environment, and it is deliberately a horizontal slice** — the one place in this plan where that is the right shape, because its purpose is understanding rather than delivery. Two rules keep it honest:

- It **extends** the compose stack from 19 rather than forking it. A parallel stack drifts, and then it teaches a system that does not exist.
- **No delivery ticket may depend on it.** If something here turns out to be load-bearing, it belongs in 24 or 26, not here.

There is real telemetry to graph from day one: 01 already exports BEAM internals — per-process mailbox length, run-queue depth, memory — along with structured logs carrying correlation ids and one span per inbound request. Nothing needs to be fabricated.

**Blocked by:** 01.

**Status:** ready-for-agent

## Metrics and dashboards

- [ ] Prometheus scrapes the metrics endpoint 01 exposes, and Grafana reads from Prometheus. Both come up with the rest of the stack, no manual setup.
- [ ] A runtime dashboard shows mailbox length, run-queue depth and memory per node, live.
- [ ] A crude load generator — hammering the health endpoint is enough — makes those graphs move visibly. This is the point of the ticket: the numbers must be observed changing under load, not merely rendered.
- [ ] Dashboards are provisioned from files in the repository, not clicked together in the UI and lost on the next container rebuild.
- [ ] **No funnel panels.** Player counts per Status, completion rate and promo uptake have no source until 09, and a dashboard showing invented data is worse than no dashboard. That work stays in 17.

## Tracing and logs

- [ ] Spans from the gateway reach a collector and are viewable, with one trace per inbound request.
- [ ] A correlation id supplied on a request can be followed from the log line to the trace and back.

## AWS, via the emulator

- [ ] The emulator comes up with the stack, version-pinned, and its S3, CloudFormation, Secrets Manager, SSM and IAM surfaces are reachable from the host.
- [ ] A first **real** CloudFormation template — a bucket and an IAM role, nothing application-specific — is provisioned against it.
- [ ] That template is asserted by **describing the resources it created**, never by reading stack status. Resource types the emulator does not implement are accepted silently, given a stub ARN, and reported complete; an assertion on stack status would pass against nothing. Learn this failure mode here, deliberately, where it is cheap: provision a template containing an unsupported resource type and watch it go green.
- [ ] Secrets Manager and SSM hold a value that is read back, so the config-and-secrets path is understood before 24 relies on it.
- [ ] The privileges the emulator needs — Docker socket, root — are recorded, along with the note that this is a posture decision rather than a footnote.

## Boundaries

- [ ] The BEAM cluster is not run on the emulator. See ADR-0011.
- [ ] Testcontainers-backed tests are untouched and still pass. The emulator is not a test seam and does not become one.
- [ ] A short written note captures what was learned and what surprised you — that note is the actual deliverable, more than the containers are.
