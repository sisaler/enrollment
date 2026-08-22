# 22 — Envelope encryption for Identity Documents

**What to build:** Every Identity Document is encrypted before it leaves this system, so the Document Store never holds readable personal data. Server-side encryption offered by the store is not what makes this true — see ADR-0010.

**Blocked by:** 20.

**Status:** ready-for-agent

- [ ] Each document is encrypted under its own data key, and that data key is encrypted under a master key held in a secret store.
- [ ] The master key is never in configuration, never in an image, never in a log.
- [ ] A test proves that what reached the Document Store is unreadable without the master key. This is the criterion that makes the compliance claim evidence rather than assertion.
- [ ] A test proves compromising one document's data key does not expose any other document.
- [ ] Documents are decrypted only when handed to the check provider for the check they belong to.
- [ ] Master key rotation is possible without re-encrypting every stored document, and the procedure is written down.
- [ ] The consequence of losing the master key — every stored document unrecoverable — is written down where an operator will find it.
