# 14 — Erasure and data protection

**What to build:** A Player asks to be erased and their personal data goes, while the identity data still held is encrypted and kept where it is legally required to stay.

**Blocked by:** 03.

**Status:** ready-for-agent

- [ ] An erasure request removes the Player's personal data.
- [ ] **Resolve the genuine tension here explicitly:** compliance also requires an immutable auditable record of every Status change. Erasing personal data while retaining a non-identifying audit trail is the likely answer — whichever way it is resolved, record the decision and why.
- [ ] Identity and Background Check data is encrypted at rest.
- [ ] Retention windows are enforced and data past its window is removed.
- [ ] Per-jurisdiction data residency is respected.
- [ ] A test proves identity documents cannot reach the logs at any level.
