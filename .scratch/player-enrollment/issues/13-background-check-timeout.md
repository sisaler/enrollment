# 13 — Background Check timeout

**What to build:** A Player whose Check Result never arrives is chased on their behalf rather than left stuck invisibly forever, and is told where they stand. Compliance gets a deterministic SLA out of it.

**Blocked by:** 05, 08.

**Status:** ready-for-agent

- [ ] Entering `KYC_PENDING` arms a timer for the duration in that country's rule set.
- [ ] A Check Result arriving first cancels the timer and the flow resumes.
- [ ] On expiry the provider is re-polled; a definitive result resumes the flow normally.
- [ ] Continued silence moves the Player to `MANUAL_REVIEW` and emits a review-requested event.
- [ ] The Player is told they are under review, with an expected timeframe, so they stop retrying.
- [ ] A restart while a timer is armed re-arms it from the event log rather than losing it.
- [ ] This timeout is also what carries a Player whose Identity Documents never arrive (21). No separate document timeout is introduced.
- [ ] Tests set the timeout to milliseconds and exercise the real path. **No clock abstraction is introduced** — the duration is already production configuration, and a mockable clock would be a second seam earning nothing.
