# 16 — Enrolling under load

**What to build:** A Player enrolling during a traffic burst gets a clear answer — served or plainly refused — rather than a hang, and the node survives. Verified against the stated target rather than assumed.

**Blocked by:** 15.

**Status:** ready-for-agent

- [ ] A Player enrolling beyond capacity receives an explicit, actionable refusal rather than a timeout or a hang.
- [ ] All queues are bounded; no unbounded mailbox exists on any hot path.
- [ ] No Player is left at an inconsistent Status as a result of shedding.
- [ ] **An alert fires on mailbox growth, with a runbook entry**, early enough to act before the node runs out of memory.
- [ ] A load test reaches 50k concurrent Enrollments per node, and **the figure actually achieved is recorded** — not just a pass or fail against the target.
