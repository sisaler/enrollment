# 18 — Feature flags and promo kill-switch

**What to build:** One country goes live on its own, and an operator can stop all Grants immediately without waiting for a deploy.

**Blocked by:** 11, 12.

**Status:** ready-for-agent

- [ ] The promo path is flaggable per country, independently of Promo Eligibility in the rule set.
- [ ] A kill-switch stops all Grants without a deploy.
- [ ] Engaging the kill-switch mid-flight leaves no Player partially granted; in-flight Enrollments complete to `ENROLLED` without a Grant.
- [ ] A single launch country can be enabled with all others off.
- [ ] Flag and kill-switch state is visible in both metrics and logs, so an operator can confirm what is actually live.
