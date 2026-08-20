# 05 — Webhook decides the Background Check

**What to build:** The provider's verdict arrives and resolves the Enrollment — a genuine approval enrolls the Player, a forged one does nothing at all. First slice where getting it wrong is a fraud vector rather than a bug, so it ships with its own alert and runbook.

**Blocked by:** 04.

**Status:** ready-for-agent

- [ ] A validly signed approval moves the Player to `ENROLLED`; a rejection moves them to `REJECTED` and they are told.
- [ ] An invalid or absent HMAC signature returns 401, changes no Status, and increments the authentication failure counter. *(Money-safety case 2.)*
- [ ] A request from outside the provider's allow-listed addresses is rejected, independently of the signature check.
- [ ] The same provider event id delivered twice changes Status exactly once; the second returns 200 as a no-op, so the provider is not encouraged to retry. *(Money-safety case 1, status half.)*
- [ ] A Check Result of pending review routes to `MANUAL_REVIEW`; an unrecognised result routes there too rather than being guessed at.
- [ ] Signature verification happens before anything downstream is touched.
- [ ] **An alert fires on webhook authentication failures, with a runbook entry** — a forgery attempt must be visible while it is happening.
- [ ] The Background Check duration histogram is completed here, measurable against the 60-second median target.
