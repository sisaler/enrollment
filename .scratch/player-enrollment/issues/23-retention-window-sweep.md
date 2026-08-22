# 23 — The Retention Window sweep

**What to build:** Identity Documents are deleted once the jurisdiction's Retention Window has passed. The sweep this system owns is the authority; storage lifecycle rules are documentation, not enforcement — see ADR-0010.

**Blocked by:** 22.

**Status:** ready-for-agent

- [ ] The Retention Window is per-jurisdiction Country Rule Set data.
- [ ] An unspecified jurisdiction gets the shortest supported window, never the longest. Deny-by-default, consistent with ADR-0005.
- [ ] A sweep owned by `scheduler` removes documents past their window.
- [ ] A test proves a document one second past its window is gone, and one second before it is not.
- [ ] The sweep is idempotent and safe to run concurrently with itself.
- [ ] A document already deleted by an erasure request does not cause the sweep to fail.
- [ ] Deletions are counted in a metric, and an unexpectedly large sweep is visible.
