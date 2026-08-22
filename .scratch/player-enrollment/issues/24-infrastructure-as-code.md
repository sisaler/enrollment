# 24 — Infrastructure as code: real CloudFormation

**What to build:** The infrastructure this system needs is described in real CloudFormation and provisioned against a local AWS emulator, so what is written locally is what would be submitted to AWS. No emulator-specific dialect appears anywhere.

**Blocked by:** 19, 28.

**Status:** ready-for-agent

- [ ] Templates cover the document bucket and its lifecycle rules, IAM roles and policies, the master-key secret, and configuration parameters. The bucket and role were first written in 28; this ticket takes them from a sandbox exercise to the real description of this system's infrastructure.
- [ ] The master-key secret is described here. If 22 has not landed, describe the secret and leave it unused rather than blocking — the template is the deliverable, not its consumer.
- [ ] **The broker is deliberately not described.** The emulator has no MSK provisioner, so a stack containing one reports success with no broker created. Record why, in the template's own comments.
- [ ] Every template is asserted by **describing the resources it created**, never by reading stack status. Resource types the emulator does not implement are accepted silently, given a stub ARN, and reported complete — an assertion on stack status would pass against nothing.
- [ ] Template validation is not trusted as a check; the emulator's validate call is a no-op stub.
- [ ] The emulator is version-pinned, and the pin is documented alongside the reason.
- [ ] Signature verification is switched on so Upload Grants are validated as genuine SigV4. The emulator's alternative bespoke-HMAC mode is not used, and a comment records that it would validate a scheme AWS does not implement.
- [ ] The privileges the emulator requires — Docker socket, root — are documented as a deliberate posture decision, not a footnote.
- [ ] Nothing in this ticket runs the BEAM cluster on the emulator. See ADR-0011.
