# 17 — Enrollment funnel dashboard

**What to build:** A growth analyst opens a dashboard and can see where Players are dropping out of Enrollment, and whether the completion rate is meeting its target.

**Blocked by:** 09.

**Status:** ready-for-agent

- [ ] A dashboard shows Player counts per Status, from started through to `ENROLLED`.
- [ ] Completion rate is visible and measurable against the 65% target.
- [ ] Background Check duration is visible against the 60-second median target.
- [ ] Promo uptake is visible from the promo events, so the cost of the offer can be measured.
- [ ] Documents uploaded, rejected and expired are visible, so a broken upload path shows as a funnel drop rather than as support tickets. Built from the metrics 20 emits.
- [ ] The dashboard is built from metrics the earlier slices already emit; no new instrumentation is retrofitted here.
