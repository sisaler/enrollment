# 01 — Foundations and CI

**What to build:** A service that starts and answers a health request, with CI that will refuse anything failing the Definition of Done. **This is prefactoring, not a tracer bullet** — it delivers no Enrollment behaviour, and exists so that every slice after it inherits its guarantees rather than bolting them on. Kept deliberately thin: only the observability *wiring*, with the actual metrics and spans arriving in the slices that have something to observe.

**Blocked by:** None — can start immediately.

**Status:** ready-for-agent

- [ ] An HTTP health request returns 200 and the running release version.
- [ ] The umbrella contains the eight applications named in the spec, each starting under its own supervision tree.
- [ ] Every supervisor declares a deliberately chosen restart strategy and bounded restart intensity, with a comment explaining the choice.
- [ ] The build runs with warnings as errors; Dialyzer runs clean in CI with specs on all exported functions.
- [ ] Formatting and linting fail the build rather than warn.
- [ ] A metrics endpoint exists and exports BEAM internals: per-process mailbox length, run-queue depth, memory.
- [ ] Logs are structured JSON, and a correlation id supplied on a request appears on every line emitted while handling it.
- [ ] Trace context is propagated, with one span per inbound request.
- [ ] Log redaction is in place and tested, so fields that later carry identity data cannot be emitted. This is what 14 and 20 rely on for the guarantee that no Identity Document and no Upload Grant ever reaches a log.
