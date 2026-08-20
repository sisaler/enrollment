# 07 — Welcome email

**What to build:** A newly enrolled Player gets one welcome email in their own language, and gets it even if the email provider is briefly broken. Completes the Default-country journey end to end — the first slice a person could be shown start to finish.

**Blocked by:** 06.

**Status:** ready-for-agent

- [ ] A Player reaching `ENROLLED` receives exactly one welcome email.
- [ ] Redelivery of the same event sends no second email.
- [ ] A transient provider failure is retried with backoff until delivery succeeds. *(Money-safety case 5.)*
- [ ] A permanent failure stops retrying and is recorded, distinguishably from a transient one.
- [ ] Email outcome never changes Player Status and never blocks anything else.
- [ ] Content is localized to the Player's country.
- [ ] The delivery counter is incremented on success, measurable against the 99% auto-retried-to-success target.
