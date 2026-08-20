# Country rules are data, and unknown countries are promo-prohibited

Per-country behaviour (required checks, self-exclusion registry, KYC timeout, promo eligibility) is declarative configuration rather than per-country modules or branching, because compliance needs to review and sign off the rules without reading Erlang. Crucially, a country that is not configured at all is **promo-prohibited**, not promo-permitted.

The distinction matters and is easy to blur. There are three cases, not two: a country with its own rule set uses it; a country explicitly mapped to the Default rule set gets identity plus age verification with the promo permitted; and a country that appears nowhere resolves to prohibited. "Default" is an opt-in mapping, never a fallback for the unrecognised.

## Consequences

The deny-by-default is deliberate and should not be "fixed". A forgotten configuration entry then costs us nothing; the opposite default ships a welcome bonus into a jurisdiction that may prohibit it, which is a licensing risk rather than a bug. The failure mode of being wrong is "no promo granted" instead of "promo granted illegally".
