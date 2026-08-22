# 10 — UK rule set

**What to build:** A UK Player is age-verified and checked against GAMSTOP before any Background Check begins, and a self-excluded person is genuinely stopped. Introduces the Self-Exclusion Registry seam that Germany and Spain reuse.

**Blocked by:** 08.

**Status:** ready-for-agent

- [ ] A UK Player has their age verified as part of Enrollment.
- [ ] GAMSTOP is consulted before the Background Check is started.
- [ ] A registry match ends the Enrollment and the Player is told clearly.
- [ ] Every registry consultation is recorded with its outcome, so compliance can demonstrate the check was performed.
- [ ] Promo terms and conditions are shown before the Player accepts the offer.
- [ ] **Registry unavailability never lets a Player through as though clear** — the Enrollment waits or escalates, and failing open is explicitly tested against.
- [ ] The registry adapter is bound at the seam and shaped so other jurisdictions reuse it rather than reinventing it.
- [ ] The UK rule set declares its required Identity Documents and its Retention Window, alongside the fields it already carries. Consumed by 20 and 23; declared here so a jurisdiction is defined in one place.
