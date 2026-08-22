# 21 — The Check Result waits for its Identity Documents

**What to build:** The Background Check provider does not answer until the Identity Documents it requires have arrived. This is what makes the upload load-bearing: no state is added to the enrollment journey, and the dependency lives in the provider contract instead.

**Blocked by:** 13, 20.

**Status:** ready-for-agent

- [ ] A Background Check with documents outstanding produces no Check Result, and the Player's Status does not move.
- [ ] Once every required document has arrived, the check proceeds and the Check Result is delivered normally.
- [ ] Documents that arrive for a check that already has a result change nothing.
- [ ] The provider receives only the documents belonging to the check it is running.
- [ ] A Player whose documents never arrive is carried by the existing Background Check timeout to manual review — the timeout path from 13, not a new mechanism.
- [ ] The enrollment state machine is unchanged. A test asserts the set of states is exactly what it was before this ticket.
