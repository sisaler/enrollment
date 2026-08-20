# 15 — Partition safety

**What to build:** Proof that a network partition during a Grant still yields exactly one €20 — the condition under which the exactly-once guarantee would actually be violated, and the single most important test in the project.

**This is a declared exception to vertical slicing.** It adds no path through the system; it is a property of the whole system that can only be tested once the whole system exists. Forcing it into a tracer bullet would mean either testing it too early against a partial system, or hiding it inside a feature slice where it would not get the attention it deserves.

**Blocked by:** 09.

**Status:** ready-for-agent

- [ ] A multi-node Common Test suite forms a real cluster.
- [ ] A partition induced during a Grant results in exactly one Promo Credit.
- [ ] The losing side's write is rejected by the unique constraint, counted as a conflict, and never retried into a second Grant.
- [ ] Players on a lost node rehydrate on a surviving node.
- [ ] The suite runs on its own CI trigger rather than every commit, and must be green before any phase is considered complete.
- [ ] If the constraint shows contention rather than clean rejection, record the finding — this is the evidence that would reopen the Raft question in ADR-0006.
