# 08 — Promo Code validation under Country Rule Sets

**What to build:** A Player submits a Promo Code and immediately learns whether it will be honoured — including being told plainly when their country does not permit one. No money moves in this slice; it exists so nobody is ever promised a Promo Credit they will not receive.

Country Rule Sets arrive here rather than in a ticket of their own, so the abstraction lands together with the first behaviour that consumes it and deny-by-default is proven by something a person can actually see.

**Blocked by:** 04.

**Status:** ready-for-agent

- [ ] A Country Rule Set names its required checks, its Self-Exclusion Registry, its Background Check timeout and its Promo Eligibility, as data.
- [ ] Rule set resolution has three cases: a country with its own set uses it; a country explicitly mapped to Default gets identity plus age verification with the promo permitted; **a country appearing nowhere resolves to promo-prohibited.** Default is an opt-in mapping, never a fallback for the unrecognised.
- [ ] Resolution is a pure function, unit tested for every launch country and for an unknown one.
- [ ] The rule sets are readable by someone who does not read Erlang — this is the compliance sign-off artifact.
- [ ] No country-named branching exists in the orchestrator, and no per-country modules are introduced.
- [ ] A valid, active, unused Promo Code in an eligible country is accepted and recorded against the Enrollment.
- [ ] A code that does not exist, is outside its active window, or has already been used by this Player is rejected — each distinguishably from the others.
- [ ] A Player whose country prohibits a Promo Credit is told **before** they could expect one, and their code is not banked for later.
- [ ] Enrollment proceeds normally when no code is submitted.
- [ ] No Grant occurs anywhere in this slice.
