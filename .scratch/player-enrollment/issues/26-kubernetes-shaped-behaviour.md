# 26 — Kubernetes-shaped behaviour on kind or k3d

**What to build:** The properties that only a real, multi-node Kubernetes can show — cluster formation through node discovery, rolling deploy, drain — are proven on kind or k3d. They are not proven on the AWS emulator, whose cluster is a single node; see ADR-0011.

**Blocked by:** 19.

**Status:** ready-for-agent

- [ ] Manifests bring the applications up on a multi-node local cluster.
- [ ] The BEAM cluster forms through the production node-discovery path, not through a local-only fallback strategy.
- [ ] A Player's process is locatable from a node other than the one that started it.
- [ ] A rolling deploy drains in-flight enrollments rather than dropping them, and a test shows it.
- [ ] Killing a node leaves no Player stranded: the affected processes rehydrate elsewhere by replay.
- [ ] The multi-node partition suite from 15 can run here, and the relationship between the two is written down.
