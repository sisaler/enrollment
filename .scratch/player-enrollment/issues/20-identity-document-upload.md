# 20 — Identity Document upload via Upload Grant

**What to build:** A Player whose Background Check is running is told which Identity Documents their jurisdiction requires, uploads them directly to the Document Store, and learns that they arrived. The document bytes never pass through this system.

This ticket adds the **fifth behaviour** to the existing third-party seam — see ADR-0009. It is a fifth member of the one seam, not a second seam, and no other mocking mechanism appears anywhere.

**Blocked by:** 04.

**Status:** ready-for-agent

- [ ] The required document set for a jurisdiction is Country Rule Set data, not code, and an unspecified jurisdiction is handled deny-by-default consistently with ADR-0005.
- [ ] A Player is told which documents are required, before they attempt to upload.
- [ ] Requesting an upload yields an **Upload Grant**: short-lived, single-use, bound to one Player and one document slot.
- [ ] The Player uploads directly to the Document Store using the grant. No document byte traverses this system, and a test proves it.
- [ ] The grant constrains content type and maximum size, and the constraint is carried in the grant so the store enforces it — not by our validation alone.
- [ ] Arrival is confirmed by the store's own object-created notification. A client claiming to have uploaded, without the notification, changes nothing.
- [ ] Each Identity Document is attached to exactly one Player and one Background Check. A test proves a document cannot be attributed to another Player or another check.
- [ ] A Player can replace a document they uploaded in error, and the replaced document is no longer retrievable.
- [ ] An expired or already-used grant fails cleanly and a fresh one can be issued.
- [ ] The Document Store fake is scriptable in the same spirit as the existing fakes: reject a grant as expired, accept the same document twice, lose a document, confirm an arrival for a document nobody uploaded, refuse a delete.
- [ ] Metrics exist for documents uploaded, rejected and expired.
- [ ] No Identity Document, and no Upload Grant, appears in any log at any level.
