# 14 — Erasure and data protection

**What to build:** A Player asks to be erased and their personal data goes, while the identity data still held is encrypted and kept where it is legally required to stay.

**Blocked by:** 03, 22, 23.

**Status:** ready-for-agent

- [ ] An erasure request removes the Player's personal data.
- [ ] **Resolve the genuine tension here explicitly:** compliance also requires an immutable auditable record of every Status change. Erasing personal data while retaining a non-identifying audit trail is the likely answer — whichever way it is resolved, record the decision and why.
- [ ] Identity and Background Check data is encrypted at rest. For Identity Documents this is delivered by 22 — envelope encryption performed before the data leaves this system, not server-side encryption performed by the store. Do not re-implement it here; assert it holds for the data this ticket covers.
- [ ] Retention windows are enforced and data past its window is removed. For Identity Documents the sweep is delivered by 23; this ticket covers retention of the remaining personal data.
- [ ] An erasure request removes the Player's Identity Documents alongside their other personal data, and a document already removed by the Retention Window sweep does not make erasure fail.
- [ ] Per-jurisdiction data residency is respected.
- [ ] A test proves Identity Documents cannot reach the logs at any level.
