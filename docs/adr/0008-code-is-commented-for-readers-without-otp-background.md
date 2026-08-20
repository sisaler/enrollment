# Code is commented for readers with no Erlang/OTP background

This codebase is commented well above normal Erlang density, on the explicit assumption that a reader may know neither Erlang nor OTP. Every module opens with why it exists; every OTP idiom is explained in plain language at first use in a module; every line encoding a domain rule, safety property or ordering constraint carries its *why*; and the money-critical paths are commented at genuinely per-line density.

## Consequences

The trade-off is accepted knowingly: comments rot, and the usual argument against this density is real. It is outweighed here because the domain is regulated, the failure modes are financial, and the population of engineers who can read idiomatic OTP unaided is small. Two rules keep the rot bounded — comments that merely restate the code are banned outright, and a comment that contradicts its code is treated as a defect, not a nitpick.

The full standard, including the Definition of Done it belongs to, is in `spec.md`.
