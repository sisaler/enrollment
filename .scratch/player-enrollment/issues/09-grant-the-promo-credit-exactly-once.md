# 09 — Grant the Promo Credit exactly once

**What to build:** An approved, eligible Player receives their €20 — once, under any combination of redelivery, retry, concurrency and mid-flight crash. **This slice is the Phase 2 gate: the promo path must not be enabled anywhere handling real money until every money-safety case here is green.**

**Blocked by:** 06, 08.

**Status:** ready-for-agent

- [ ] An approved Player with Promo Eligibility permitted and a valid Promo Code receives a Promo Credit of 2000 cents, moving through `PROMO_GRANTED` to `ENROLLED`.
- [ ] Money is integer cents throughout; no floating point value represents an amount on this path.
- [ ] Two consumers processing the same approval simultaneously produce exactly one Grant and exactly one promo event; the loser is rejected by the database unique constraint. *(Money-safety case 4.)*
- [ ] Redelivery of the approval grants nothing further. *(Money-safety case 1.)*
- [ ] A process killed between the durable Grant and its publish still yields exactly one promo event and exactly one Promo Credit.
- [ ] A Player whose country prohibits the credit reaches `ENROLLED` directly, with no Grant and no promo event.
- [ ] A failure in the Grant path does not block the welcome email, and a failure in the email path does not roll back a Grant.
- [ ] **An alert fires on any Grant conflict at all, with a runbook entry** — the target is zero, so one is worth waking someone for.
- [ ] Money-safety cases 1, 2, 4 and 5 are all green before this slice closes.
