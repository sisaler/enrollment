# 25 — Smoke test against the deployed stack

**What to build:** One scripted run enrolls a single Player end to end against the compose stack, proving the adapters speak the wire protocols the fakes only stand in for. Because the Document Store sits behind the seam, this is the only test in the codebase that proves we speak the store's protocol correctly.

**Blocked by:** 09, 19.

**Status:** ready-for-agent

- [ ] One command runs the smoke test against a freshly started stack.
- [ ] It carries one Player from sign-in through Background Check approval to enrolled, including an Identity Document upload and the Promo Credit grant.
- [ ] It asserts on observable outcomes, not on internal state.
- [ ] It has its own trigger and does **not** run on every commit; the commit loop stays fast.
- [ ] It fails loudly and legibly when an adapter has drifted from the real protocol — that is its entire reason to exist.
- [ ] The testing table in the spec carries it as its own row, distinct from the integration suite.
