# The single seam is its own application

Every outbound call to a party we do not own goes through a behaviour declared in `third_party`, whose implementation module is resolved from application environment at runtime. `third_party:adapter(Party)` is how a caller finds it. Production binds adapters that speak the real protocol; `config/test.sys.config` binds scriptable fakes.

ADR-0007 already fixed the policy: fake third parties, mock nothing we own. This decides where it lives.

A tenth application, in an umbrella that ADR-0001 describes as eight. It is not a tenth domain boundary — it holds no Enrollment behaviour and no rule of the business. It exists because "the only seam" should be a place a reviewer can point at rather than a convention four applications each half-implement. The alternatives were each worse in the same way: putting the behaviours in the applications that call them means `enrollment_gateway` owning the OIDC verifier while `kyc_service` owns two more and `notification_service` a fourth, with resolution logic copied into each and no single place that answers "what does this node call out to?".

## Consequences

Adding a party is a file and a line: a behaviour module, an adapter, an entry in the `adapters` map. ADR-0009 adds the Document Store this way in slice 20, and nothing existing changes to accommodate it. A *second* seam would be a second application, and therefore visible in review rather than discovered later.

`third_party:adapters/0` returns the whole map, so the seam can be asserted as a whole. `third_party_SUITE` uses it twice: that every party is bound, and that everything bound in a test run resolves to a module compiled from `test/` rather than `src/`. The second is the one that matters — every other suite in the repository inherits its fakes from `config/test.sys.config`, and a production adapter left bound there would leave those suites passing while quietly reaching for the network.

The fakes share one scripting mechanism, `third_party_fake`, and each fake module is a line or three on top of it. The fakes are queues of answers rather than stubs because the behaviour worth testing is *how* a third party misbehaves — the same result twice, silence, a transient failure that clears on the third attempt — and a stub cannot express any of it.

Production adapters exist and are bound before they are implemented. Today each answers `{error, not_implemented}`, and the slice that needs one fills in its body without touching any configuration. That is deliberate: it makes the wiring provable now, and it means a slice adding a real adapter cannot also silently change what production resolves to.

Resolution reads the application environment on every call rather than caching. The cost is a map lookup in front of a network call. The benefit is that binding is configuration all the way down: a test rebinds between cases, and an operator can swap a misbehaving adapter without a restart.
