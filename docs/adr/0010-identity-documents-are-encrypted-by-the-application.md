# Identity Documents are encrypted by the application, and retention is enforced by a sweep

Every Identity Document is encrypted before it leaves the process: a per-document data key, itself encrypted under a master key held in Secrets Manager. Only ciphertext is ever handed to the Document Store. Server-side encryption is declared in the infrastructure template as well, but it is not what makes the guarantee true.

Retention is enforced the same way. The Retention Window for each jurisdiction is data in the Country Rule Set, and a sweep in the `scheduler` application removes documents past their window. Lifecycle rules are declared in the template for the same reason SSE is — they document intent — but the sweep is the authority.

## Consequences

Both compliance criteria become properties we can test in the normal suite rather than properties of a provider we have to take on trust. A test can assert that what reached the Document Store is unreadable without the master key, and that a document one second past its window is gone.

This was forced by the local emulator, which stores SSE headers as metadata and encrypts nothing, and stores lifecycle rules as XML and executes nothing. But the decision would be the right one against real AWS too, and the emulator's gap is better read as having exposed a claim we could not otherwise have proven.

The shape mirrors ADR-0006: the enforcement authority is the mechanism you can actually test, not the one the platform advertises.

The cost is key management we now own — rotation, and the fact that losing the master key destroys every document held. That is the trade accepted for provable encryption.
