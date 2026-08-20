# 04 — Enroll starts a Background Check

**What to build:** A Player enrolls, a Background Check starts with the provider, and they sit at `KYC_PENDING`. They can close the page and come back — nothing depends on them staying connected, and nothing depends on the process staying alive.

**Blocked by:** 03.

**Status:** ready-for-agent

- [ ] Enrolling a Player at `IDENTITY_OK` moves them to `KYC_PENDING` and records the provider's check identifier.
- [ ] The Player is told the check has started and roughly how long it takes.
- [ ] Each enrolling Player is one supervised process, locatable from any node in the cluster.
- [ ] Killing that process and asking for the Player again rebuilds it at the same Status, purely by replaying the event log.
- [ ] A test asserts no part of the Enrollment exists only in process memory.
- [ ] Enrolling a Player who is not at `IDENTITY_OK` is refused rather than silently accepted.
- [ ] The provider adapter is bound at the seam; its fake can delay a Check Result, deliver one twice, deliver one for a check nobody started, or never deliver at all.
- [ ] The funnel counter for `KYC_PENDING` is emitted, and check duration starts being measured here.
