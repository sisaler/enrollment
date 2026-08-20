# 03 — Google sign-in records a Player

**What to build:** A person completes a Google sign-in and becomes a Player at `IDENTITY_OK`. The first tracer bullet: a complete path from browser through OAuth verification to a durable event log and the fold that derives Status from it.

**Blocked by:** 02.

**Status:** ready-for-agent

- [ ] Completing the authorization-code flow with PKCE creates a Player at `IDENTITY_OK`.
- [ ] The id_token's signature, audience, issuer and expiry are all verified before the Google Subject is trusted.
- [ ] A token failing any one of those checks is rejected and creates no Player.
- [ ] Signing in again with the same Google Subject returns the existing Player.
- [ ] A second Player for the same Google Subject is rejected by the database, not by an application check performed first.
- [ ] Player Status is derived by folding the event log; no mutable status column exists anywhere.
- [ ] The token verifier is bound at the seam, and its fake produces malformed, expired and wrongly-audienced tokens.
- [ ] A sign-in that fails tells the person so rather than leaving them on a blank page.
- [ ] Sign-in outcomes are counted, and the funnel counter for this Status is emitted.
