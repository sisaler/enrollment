# 27 — Spike: the AWS identity model on the emulator

**What to build:** A time-boxed spike against the emulator's IRSA implementation — real OIDC keypair, real assume-role-with-web-identity validation against a real trust policy — because it is the one part of the AWS identity model that can be exercised locally at all. This produces understanding and a written note, not a deliverable.

**This ticket blocks nothing.** It must never become a dependency of delivery work.

**Blocked by:** 28.

**Status:** ready-for-agent

- [ ] A workload running in the emulator's cluster assumes a role through the OIDC path and is refused when the trust policy does not permit it.
- [ ] The refusal is observed, not assumed — a spike that only shows the happy path teaches nothing about the mechanism.
- [ ] Findings are written to `docs/research/`, alongside the existing emulator research and in the same cited style.
- [ ] The open question of whether a pod inside the emulator's cluster can reach the emulator's data services is settled by direct experiment, and the answer recorded. ADR-0011 currently rests on the assumption that it cannot.
- [ ] Time-boxed. If the box expires with the question unsettled, that is the finding, and it is written down as such.
