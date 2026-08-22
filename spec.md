# Spec — Player Enrollment Platform ("Project Onboard")

| | |
|---|---|
| **Source PRD** | `prd.md` (Draft v1.0, 2026-08-19) |
| **Scope** | Rollout phases 0–5 (entire PRD) |
| **Repo state at writing** | Greenfield — no code, no tests |
| **Companion documents** | `CONTEXT.md` (domain glossary), `docs/adr/` (8 decision records) |
| **Triage** | `ready-for-agent` (apply when filed to a tracker) |

---

## Problem Statement

A new player wants to sign up and start playing. Today there is nothing to sign up to — the platform does not exist. When it does, the player's experience has to be:

- I sign in with a Google account I already have, rather than inventing another password.
- I am told, up front and in my own language, what checks I have to pass and whether the advertised €20 welcome credit is actually available where I live.
- I enter a promo code, and if I am eligible I get exactly €20 — once, not twice, not zero times, and not silently never.
- If the identity check takes hours, I am not left staring at a spinner or abandoned in limbo. Something eventually happens and I am told what.
- If I am rejected, I find out; I am not left guessing.

Three properties of the domain make this genuinely hard, and all three are the reason this needs a spec rather than a ticket:

1. **The €20 is real money.** A double-grant, a replayed webhook, or a forged "APPROVED" callback is a direct financial loss and an open fraud vector. Idempotency and webhook authentication are load-bearing, not hardening.
2. **Enrollment is a regulated flow, and the regulation differs per country.** In Germany a welcome bonus is restricted under GlüStV 2021. Shipping a promo into a country that prohibits it is a licensing risk, not a UX bug. Which self-exclusion registry must be consulted also varies: GAMSTOP in the UK, OASIS in Germany, DGOJ in Spain.
3. **The background check is asynchronous and owned by someone else.** The result may take seconds or hours, may arrive twice, or may never arrive at all. The system must behave correctly in all three cases, including the third.

The platform must also be operable: an on-call engineer needs to know why enrollments are failing, and compliance needs an auditable record of every status change per jurisdiction.

## Solution

Build an Erlang/OTP system decomposed into eight independent applications, each with its own supervision tree, communicating over Kafka for anything that crosses a service boundary asynchronously.

Each enrolling player is represented by one lightweight `gen_statem` process that walks the enrollment journey: `STARTED → IDENTITY_OK → KYC_PENDING → {APPROVED | REJECTED | MANUAL_REVIEW}`, and from `APPROVED` either through `PROMO_GRANTED` to `ENROLLED` or straight to `ENROLLED` where the promo is prohibited. Country rules parameterise the journey — which registry is checked, how long the KYC timeout is, and whether the edge into `PROMO_GRANTED` legally exists at all.

Player status is event-sourced in Postgres. Status is a fold over an append-only event log, so a crashed or relocated process rehydrates by replay rather than by trusting in-memory state. Every status transition is published to Kafka, and independent workers react: one grants the €20, another sends the localized welcome email. Neither can block or roll back the other.

A Player also supplies Identity Documents — a passport or ID scan, a proof of address — while their Background Check is already running. The Player uploads them directly to the Document Store using a short-lived Upload Grant we mint; the bytes never pass through this system. The check provider withholds its Check Result until the documents it requires have arrived, so the documents are load-bearing without adding a state to the journey.

Alongside the system itself, the repository grows three deployment paths that are deliberately not interchangeable: real CloudFormation templates provisioned against a local AWS emulator, a docker-compose stack for the daily loop, and kind/k3d manifests for anything genuinely Kubernetes-shaped. The BEAM cluster is never run on the emulator. See ADR-0011.

Three properties are enforced structurally rather than by convention:

- **The €20 cannot be double-granted**, because a database unique constraint on the grant's natural key makes a second grant physically impossible — even under concurrent consumers or a network partition.
- **A forged webhook cannot move a player forward**, because the gateway verifies the provider's HMAC signature before anything downstream is touched, and rejects on failure.
- **A player cannot be stranded in `KYC_PENDING`**, because a scheduled job re-polls the provider after the country-configured timeout and escalates to manual review on continued silence.

## User Stories

### The enrolling player — core journey

1. As a new player, I want to sign in with my Google account, so that I don't have to create and remember another password.
2. As a new player, I want the sign-in to fail safely and tell me so, so that I'm not left on a blank page when Google is unreachable.
3. As a returning player who signs in with Google again, I want to land in my existing account, so that I don't accidentally create a second one.
4. As a new player, I want to see which checks I'll need to pass before I start, so that I can decide whether to continue.
5. As a new player, I want to enter a promo code during enrollment, so that I can claim the advertised welcome offer.
6. As a new player, I want to skip the promo code field, so that I can enroll without an offer I don't have.
7. As a new player who mistypes a promo code, I want to be told it isn't valid, so that I can correct it rather than silently lose the offer.
8. As a new player, I want to be told my identity check has started and roughly how long it takes, so that I know the wait is expected.
9. As a new player, I want to close the page and come back later, so that I don't have to sit and wait for an asynchronous check.
10. As a new player whose check is approved, I want my account to become fully enrolled without further action, so that I can start playing.
11. As a new player whose check is approved in an eligible country, I want the €20 credited to my account, so that I receive what was advertised.
12. As a newly enrolled player, I want a welcome email in my own language, so that I have a record that enrollment succeeded.
13. As a newly enrolled player, I want exactly one welcome email, so that I don't think something has gone wrong with my account.
14. As a player whose check is rejected, I want to be told clearly, so that I'm not left waiting for something that will never happen.
15. As a player whose check needs human review, I want to be told it's being reviewed and given an expected timeframe, so that I don't repeatedly retry.
16. As a player whose provider result never arrives, I want the system to chase it on my behalf, so that I'm not stuck invisibly forever.

### The player in a promo-restricted country

17. As a player in Germany, I want to be told before I enter a code that a welcome bonus isn't available here, so that I'm not promised money I will never receive.
18. As a player in Germany, I want to complete enrollment normally despite the promo being unavailable, so that the restriction doesn't block me from playing.
19. As a player in Germany, I want to acknowledge the deposit limit as part of enrollment, so that I meet the local regulatory requirement in one flow.
20. As a player in Germany, I want my welcome email to say nothing about a bonus I didn't get, so that the communication matches reality.
21. As a player in a restricted country, I want any promo code I somehow submit to be refused rather than banked for later, so that expectations aren't left dangling.

### The player under jurisdiction-specific checks

22. As a UK player, I want my age verified as part of enrollment, so that the operator meets its licence conditions.
23. As a UK player registered with GAMSTOP, I want my self-exclusion honoured and enrollment stopped, so that my exclusion actually protects me.
24. As a UK player, I want the promo terms and conditions shown before I accept the offer, so that I know what I'm agreeing to.
25. As a German player registered with OASIS, I want my self-exclusion honoured, so that my exclusion is effective across operators.
26. As a Spanish player, I want my DGOJ registration checked, so that my enrollment is valid under Spanish licensing.
27. As a Spanish player, I want promo messaging that follows DGOJ advertising rules, so that the offer is presented lawfully.
28. As a player in a country with no specific rule set, I want a sensible default flow of identity plus age verification, so that I can still enroll.
29. As a player, I want the correct registry for my country consulted and not another country's, so that the check is meaningful.

### Compliance

30. As a compliance officer, I want every status transition recorded immutably with a timestamp, so that I can reconstruct any enrollment after the fact.
31. As a compliance officer, I want each recorded event to carry the player's country, so that I can audit per jurisdiction.
32. As a compliance officer, I want the required checks per country expressed as declarative configuration, so that I can review the rules without reading code.
33. As a compliance officer, I want a country's promo eligibility to be a single reviewable value, so that I can sign it off before launch.
34. As a compliance officer, I want Germany to default to promo-off, so that the unsafe direction requires an explicit decision.
35. As a compliance officer, I want changing a country's rules to require a deliberate, audited change, so that promo legality can't drift accidentally.
36. As a compliance officer, I want every self-exclusion check result recorded, so that I can demonstrate the check was performed.
37. As a compliance officer, I want players who fail a self-exclusion check to be blocked from enrollment entirely, so that the block is real rather than advisory.
38. As a compliance officer, I want a deterministic SLA on stuck checks, so that no player sits unresolved indefinitely.
39. As a compliance officer, I want identity documents never written to logs, so that we don't create a secondary store of sensitive data.
40. As a compliance officer, I want a player's data erasable on request, so that we can honour GDPR erasure.
41. As a compliance officer, I want per-jurisdiction data residency respected, so that data doesn't leave a region it must stay in.

### Fraud and security

42. As a security engineer, I want every KYC webhook's HMAC signature verified before processing, so that a forged "APPROVED" cannot enroll anyone.
43. As a security engineer, I want unsigned or invalidly signed webhooks rejected with a 401 and counted, so that an attack in progress is visible.
44. As a security engineer, I want webhook delivery restricted to the provider's IP ranges, so that signature verification isn't the only barrier.
45. As a security engineer, I want a replayed webhook to be a no-op, so that capturing one valid callback doesn't yield repeated payouts.
46. As a security engineer, I want the €20 grant keyed so that a second grant is rejected by the database, so that safety doesn't depend on application logic being correct.
47. As a security engineer, I want the OAuth id_token's signature, audience, issuer and expiry all verified, so that a token minted elsewhere isn't accepted.
48. As a security engineer, I want one Google subject to map to at most one player account, so that re-authentication can't be used to farm welcome credits.
49. As a security engineer, I want a promo code usable once per player, so that a single player can't repeatedly claim the same offer.
50. As a security engineer, I want a kill-switch on promo grants, so that an in-progress abuse can be stopped without a deploy.

### Operations and on-call

51. As an on-call engineer, I want funnel counters per enrollment state, so that I can see where players are dropping out.
52. As an on-call engineer, I want a histogram of time-to-KYC-result, so that I can tell provider slowness from our own.
53. As an on-call engineer, I want an alert when any promo grant conflict occurs, so that I hear about a near-miss on double-granting immediately.
54. As an on-call engineer, I want failed webhook authentications counted and alertable, so that I can spot a forgery attempt.
55. As an on-call engineer, I want per-process mailbox lengths and run-queue depth exported, so that I see overload building before the node dies.
56. As an on-call engineer, I want structured JSON logs carrying player, check, event, country and trace identifiers, so that I can follow one enrollment across services.
57. As an on-call engineer, I want one distributed trace per enrollment spanning gateway through Kafka consumers, so that I can find the slow hop.
58. As an on-call engineer, I want a lost node's players to rehydrate elsewhere from the event store, so that a node failure doesn't strand enrollments.
59. As an on-call engineer, I want backpressure and load shedding under an enrollment burst, so that a spike degrades service instead of killing the node.
60. As an on-call engineer, I want a runbook for each alert, so that I can act without reverse-engineering the system at 3am.
61. As an SRE, I want the promo path feature-flagged per country, so that limited launch can proceed one country at a time.

### Growth and analytics

62. As a growth analyst, I want an event when enrollment starts, so that I can measure the top of the funnel.
63. As a growth analyst, I want an event when a promo is granted, so that I can measure offer uptake and cost.
64. As a growth analyst, I want completion rate measurable from started to enrolled, so that I can track against the 65% target.

### Engineering

65. As an engineer, I want each service under a supervisor with bounded restart intensity, so that a crash loop is contained rather than cascading.
66. As an engineer, I want a crashed enrollment process to resume from replayed state, so that a restart never loses or duplicates money.
67. As an engineer, I want the database write and the Kafka publish to be atomic, so that the source of truth and the event stream cannot diverge.
68. As an engineer, I want to add a new country by adding configuration, so that country support doesn't fork the codebase.
69. As an engineer, I want every third-party call behind a swappable adapter, so that I can test the whole system without touching a real provider.
70. As an engineer, I want the integration suite to run in CI against real Postgres and Kafka, so that a green build actually means something.
71. As an engineer, I want the money-safety failure cases covered by tests, so that a regression is caught before it costs money.

### Identity documents

72. As an enrolling player, I want to upload my ID and proof of address, so that my Background Check can be completed.
73. As an enrolling player, I want to be told exactly which documents my jurisdiction requires, so that I don't guess and get rejected.
74. As an enrolling player, I want my upload to go straight to storage rather than through the enrollment system, so that a large scan doesn't time out.
75. As an enrolling player, I want to replace a document I uploaded by mistake, so that a blurred photo doesn't cost me my enrollment.
76. As an enrolling player, I want to know my documents arrived, so that I'm not left wondering whether to upload again.
77. As an enrolling player, I want an expired upload link to fail cleanly and be reissuable, so that a slow day doesn't strand me.
78. As a compliance officer, I want every Identity Document tied to exactly one Player and one Background Check, so that a document can never be attributed to the wrong person.
79. As a compliance officer, I want the check provider to receive only the documents for the check it is running, so that no cross-player leakage is possible.
80. As a security engineer, I want an Upload Grant to be single-use and short-lived, so that a leaked link is not a standing hole.
81. As a security engineer, I want an Upload Grant to be bound to one Player and one document slot, so that it cannot be replayed to overwrite a different document.
82. As a security engineer, I want uploads constrained by content type and size, so that the Document Store cannot be used as arbitrary file hosting.
83. As an on-call engineer, I want a metric for documents uploaded, rejected and expired, so that a broken upload path is visible before support tickets arrive.

### Data protection for documents

84. As a compliance officer, I want every Identity Document encrypted before it leaves this system, so that the storage provider never holds readable personal data.
85. As a compliance officer, I want each document encrypted under its own data key, so that compromising one document does not compromise the rest.
86. As a compliance officer, I want the master key held in a secret store rather than in configuration, so that it is never committed or logged.
87. As a compliance officer, I want documents removed once their jurisdiction's Retention Window has passed, so that we hold nothing longer than the law permits.
88. As a compliance officer, I want an unspecified jurisdiction to get the shortest Retention Window we support, so that a configuration gap fails safe.
89. As a compliance officer, I want an erasure request to remove the Player's Identity Documents along with their other personal data, so that erasure is complete.
90. As a security engineer, I want a test proving an Identity Document cannot reach the logs at any level, so that the guarantee is enforced rather than remembered.
91. As a security engineer, I want a test proving what reaches the Document Store is unreadable without the master key, so that the encryption claim is evidence rather than assertion.

### Local deployment and infrastructure as code

92. As an engineer, I want to bring the whole system up locally with one command, so that a new contributor is productive on day one.
93. As an engineer, I want the local stack to need no AWS account and no AWS bill, so that experimenting cannot cost money or touch a production account.
94. As an engineer, I want the infrastructure described in real CloudFormation, so that what I learn locally transfers to real AWS unchanged.
95. As an engineer, I want templates asserted against the resources they create rather than against stack status, so that a silently-stubbed resource cannot pass as provisioned.
96. As an engineer, I want the emulator's version pinned, so that an upstream release does not change my local environment underneath me.
97. As an engineer, I want a single smoke test that enrolls one Player against the deployed stack, so that I know the wiring is real and not just the fakes agreeing with each other.
98. As an engineer, I want the smoke test on its own trigger rather than every commit, so that the commit loop stays fast.
99. As an engineer, I want Kubernetes-shaped behaviour proven on kind or k3d rather than on the emulator, so that cluster formation and rollout are tested where they are actually observable.
100. As an engineer, I want a time-boxed spike against the emulator's IRSA implementation, so that I learn the AWS identity model without it blocking any delivery.

## Implementation Decisions

### Overall shape

- **Erlang/OTP umbrella project, eight applications.** Each has its own supervision tree and can be released separately or co-located on one node. The decomposition is: `enrollment_gateway`, `enrollment_orchestrator`, `country_rules`, `kyc_service`, `player_store`, `scheduler`, `promo_service`, `notification_service`.
- **Cluster membership** via `libcluster` for node discovery on Kubernetes, and `syn` as the cluster-wide process registry so any node can locate a given player's process.
- **One `gen_statem` per enrolling player**, started under a dynamic supervisor. `gen_statem` is chosen over `gen_server` because the states, the legal transitions between them, and the state timeouts are the actual domain — encoding them as explicit states means an illegal transition is a crash rather than a silently-wrong branch.

### The enrollment state machine

- States: `STARTED`, `IDENTITY_OK`, `KYC_PENDING`, `APPROVED`, `REJECTED`, `MANUAL_REVIEW`, `PROMO_GRANTED`, `ENROLLED`.
- Country rules parameterise exactly three things about the journey: which self-exclusion registry is consulted on the transition out of `IDENTITY_OK`, the KYC timeout duration applied on entering `KYC_PENDING`, and whether the `APPROVED → PROMO_GRANTED` edge legally exists.
- Where the promo edge does not exist, `APPROVED` proceeds directly to `ENROLLED`. There is no "granted zero euros" state — the promo path is either taken or absent.
- The process is not the source of truth. It is a coordinator over the event store, so it can be killed and rebuilt at any point.

### `country_rules` — declarative, not code

- A library module holding per-country configuration as data. No per-country branching in the orchestrator, no country-named modules.
- Each country's rule set names: required checks, the self-exclusion registry to consult, the KYC timeout, promo eligibility, and required acknowledgements.
- Launch rule sets: **UK** (identity + age verification, GAMSTOP, promo permitted with T&C display), **Germany** (identity, OASIS, promo prohibited, deposit-limit acknowledgement required), **Spain** (identity, DGOJ registration check, promo permitted subject to advertising rules), **Default** (identity + age verification, promo permitted).
- **Rule set resolution has three cases, not two.** A country with its own rule set uses it. A country explicitly mapped to the Default rule set gets identity plus age verification with the promo permitted. A country appearing nowhere in the configuration resolves to **promo-prohibited**. The Default rule set is an opt-in mapping, never a fallback for the unrecognised — an unknown country must not receive money because someone forgot to configure it.
- Rule sets are the compliance sign-off artifact. Changing one is a reviewed change, gated per country by a feature flag.

### Event sourcing and the source of truth

- Player status lives in Postgres as an append-only event log keyed by player, ordered by a monotonic sequence. Current status is a fold over that log.
- Rehydration on process start is replay. This makes the crash-restart path the same code path as the normal path, rather than a separate recovery routine that only runs during incidents.
- A separate table records promo grants with a **unique constraint on the (player, promo code) pair**. This constraint is the actual guarantee against double-granting; the application-level check is an optimisation that avoids a round trip, not the safety mechanism. Split-brain, concurrent consumers, and redelivery all resolve to one row.
- A third table records seen provider event identifiers for webhook replay protection.

### Durability before propagation, via transactional outbox

- The durable status write happens **before** anything is published. Publishing first and crashing before the write would leave consumers acting on a status the source of truth never recorded.
- The write and the publish are made atomic using the **transactional outbox** pattern: the event is written to an outbox table in the same transaction as the status event, and relayed to Kafka afterwards. Two independent writes to Postgres and Kafka are explicitly rejected as a design — they diverge under partial failure.

### Kafka topics and contracts

| Topic | Produced by | Consumed by | Key | Essentials in payload |
|---|---|---|---|---|
| `enrollment.started` | orchestrator | analytics | player | country, optional promo code |
| `kyc.check.requested` | kyc_service | audit | player | check id, provider |
| `kyc.check.completed` | kyc_service | orchestrator | player | check id, result, provider event id |
| `player.status.changed` | player_store | promo_service, notification_service, analytics | player | old status, new status, country |
| `promo.granted` | promo_service | ledger, analytics | player | amount in cents, promo code |
| `notification.requested` | orchestrator | notification_service | player | template, locale |

- Keying by player gives per-player ordering within a partition, which is what the state machine needs; global ordering is neither required nor available.
- **Every consumer is at-least-once, and every handler is idempotent on a natural key.** The keys are: provider event id for webhook processing, the (player, promo code) pair for grants, and the (player, template) pair for emails.
- Amounts are integer cents throughout. €20 is 2000. No floating point touches money.

### Webhook handling

- The gateway verifies the provider's HMAC signature first. Failure returns 401, increments the authentication-failure counter, and touches nothing downstream.
- The provider's source IP is checked against an allow-list, as a second barrier independent of the signature.
- An already-seen provider event id returns 200 as a no-op. Returning 200 rather than an error is deliberate: the provider must not be encouraged to retry something already processed.
- Recognised results are approved, rejected, and pending-review. An unrecognised result is logged and routed to manual review rather than guessed at.

### OAuth2

- Google OIDC authorization-code flow with PKCE.
- On callback the id_token's signature, audience, issuer and expiry are all verified before the subject is trusted.
- The Google subject is the external identity key and maps to at most one player, enforced at the database level rather than by a read-then-write check.

### Scheduled KYC timeout

- On entering `KYC_PENDING`, a timer is armed for the country-configured duration (default 24 hours).
- A webhook arriving first cancels the timer and the flow resumes.
- On expiry, the provider is re-polled. A definitive result resumes the flow; continued silence moves the player to `MANUAL_REVIEW` and emits a review-requested event.
- The timeout duration is a normal configuration value, not a constant. Tests set it to milliseconds and thereby exercise the real timeout path — this is why no clock abstraction is needed anywhere in the system.

### The single third-party seam

Every outbound call to a party we do not own goes through a behaviour whose implementation module is resolved from application environment at runtime. Five behaviours:

- **KYC provider** — start a check, re-poll a check, and translate a raw provider callback into a domain result.
- **Self-exclusion registry** — check a player against the jurisdiction's register.
- **Email sender** — send a rendered message, reporting transient and permanent failure distinctly so retry logic can tell them apart.
- **OIDC token verifier** — verify an id_token and return the verified subject.
- **Document Store** — mint an Upload Grant for one document slot, confirm a document arrived, fetch it for the check provider, and delete it. Added by ADR-0009; this is a fifth member of the existing seam, not a second seam.

Production binds HTTP adapters. Tests bind in-process fakes. Nothing else in the system is swappable, and no internal module is ever mocked. This is the only seam in the codebase.

### Identity Documents and the Document Store

- Documents are supplied **while the Background Check is already running**. No state is added to the enrollment state machine, and `04`, `05` and `13` are unaffected. The dependency lives in the provider contract instead: the check provider withholds its Check Result until the documents it requires have arrived, and the KYC timeout already covers the case where they never do.
- Which documents a jurisdiction requires is part of the Country Rule Set — data, not code, consistent with ADR-0005 and deny-by-default.
- The **Upload Grant** is short-lived, single-use, and bound to one Player and one document slot. Bytes never traverse this system: the gateway mints the grant, the Player uploads directly to the Document Store.
- Uploads are constrained by content type and maximum size. The constraint is expressed in the grant itself so the store enforces it, not only our own validation.
- Document arrival is confirmed by the store's own object-created notification rather than by trusting the client to tell us. That notification is what releases the documents to the check provider.

### Encryption and retention

- Every Identity Document is encrypted **before it leaves the process**: a per-document data key, itself encrypted under a master key held in the secret store. Only ciphertext reaches the Document Store. See ADR-0010.
- Server-side encryption is declared in the infrastructure templates as well, but it is not what makes the guarantee true, and nothing in this system relies on it.
- The **Retention Window** is per-jurisdiction Country Rule Set data. An unspecified jurisdiction gets the shortest window supported, never the longest.
- Retention is enforced by a sweep owned by `scheduler`. Lifecycle rules are declared in the templates for the same documentary reason as server-side encryption; the sweep is the authority. This mirrors ADR-0006 — the enforcement mechanism is the one that can actually be tested.
- Erasure removes Identity Documents alongside the Player's other personal data, within the audit-trail tension ticket `14` already carries.

### Local deployment and infrastructure as code

- Three deployment paths, deliberately distinct: CloudFormation templates provisioned against the local AWS emulator (the infrastructure-as-code track), a docker-compose stack (the daily loop), and kind/k3d manifests (anything Kubernetes-shaped). The BEAM cluster is never run on the emulator. See ADR-0011.
- Templates are **real CloudFormation** — no emulator-specific dialect anywhere. What is written locally is what would be submitted to AWS.
- Templates cover the document bucket and its lifecycle rules, IAM roles and policies, the master-key secret, and configuration parameters. **The broker is deliberately not described in CloudFormation**: the emulator has no MSK provisioner, so such a stack reaches `CREATE_COMPLETE` without a broker existing.
- Every template is asserted by **describing the resources it created**, never by reading stack status. Resource types the emulator does not implement are accepted silently, given a stub ARN, and reported as complete.
- The emulator is version-pinned. `latest` is not a stable target.
- Signature verification is switched on in the emulator so Upload Grants are validated as genuine SigV4. The emulator's alternative bespoke-HMAC mode is not used: it would validate a signing scheme AWS does not implement.
- `erlcloud` is the client for the Document Store adapter, configured for a custom endpoint and path-style addressing.

### Observability

- Prometheus metrics: funnel counters per state, a KYC-result-duration histogram, promo grant conflicts, webhook authentication failures, welcome emails delivered, and enrollment API latency. BEAM internals are exported too — per-process mailbox length, run-queue depth and memory, since mailbox growth is the leading indicator of overload on the BEAM and shows up well before the node dies.
- Structured JSON logs, every line carrying player, check, event, country and correlation identifiers. Identity documents are never logged.
- OpenTelemetry spans from gateway through the orchestrator and services into the Kafka consumers, one trace per enrollment.

### Libraries

`cowboy` for HTTP, `brod` for Kafka, `epgsql` for Postgres, `syn` for the cluster registry, `libcluster` for node discovery, `prometheus.erl` and OpenTelemetry for instrumentation. `ra` is deliberately **not** adopted up front — see Further Notes on OQ-4.

## Testing Decisions

### What makes a good test here

A good test in this codebase drives the system at an edge a real client uses and asserts on an outcome a real observer could see. It never reaches into a process's internal state, never asserts that one module called another, and never mocks anything we own. The reason is specific rather than dogmatic: the properties worth protecting — the €20 is granted exactly once, a forged webhook changes nothing, a partition doesn't double-pay — are properties of the *whole* path. A test that mocks `player_store` stops exercising the unique constraint, which is the actual guarantee. It would then pass while the system was broken.

Concretely: tests send real HTTP to the gateway and assert on rows in Postgres and messages on Kafka. Postgres and Kafka run for real under Testcontainers. Only the four third-party adapters are replaced, at the single seam described above.

The accepted cost is that the integration suite takes minutes rather than seconds, and needs a container runtime in CI. This is a deliberate trade: the alternative is a fast suite that cannot prove the things this system exists to guarantee.

### Prior art

**There is none — this repo is empty.** The patterns below are being established by this work, and later specs should follow them rather than invent alternatives. Worth stating plainly so nobody goes looking for an existing example to copy.

### What gets tested where

| Layer | Framework | What it proves |
|---|---|---|
| Unit | EUnit | Country rule resolution and its prohibited-by-default fallback; the status fold; HMAC verification; amount arithmetic in cents |
| Property-based | PropEr | Over random sequences of approve, reject, webhook-replay and timeout events: never a double grant, never a grant in a prohibited country, status never moves backwards, and the fold is always deterministic for a given log |
| Integration, single node | Common Test + Testcontainers | The full path from enroll through approval to promo and email, against real Postgres and Kafka |
| Integration, failure paths | Common Test + scripted third-party fakes | Webhook replay, forged signature, provider timeout, provider silence, email transient failure |
| Integration, crash | Common Test | Killing the orchestrator mid-flow and asserting replay restores state with no lost or duplicated promo |
| Multi-node | Common Test, multiple nodes | Network partition during a grant still yields exactly one €20 |
| Smoke, deployed stack | One scripted run against docker-compose | One Player enrolled end to end against real containers, proving the adapters speak the wire protocols the fakes only stand in for. Own trigger, not per-commit |

The shape is a pyramid by count and an inverted pyramid by importance: many fast EUnit tests, few slow multi-node tests — but the multi-node partition test is the one that matters most, because it is the only one that exercises the guarantee under the conditions where it would actually be violated.

### The fakes at the seam

The third-party fakes are not stubs returning fixed values. They are scriptable, because the interesting behaviour is in *how* a third party misbehaves. Each fake can be told to: delay a result, deliver the same result twice, deliver a result for a check nobody started, never deliver at all, sign a payload with the wrong key, and fail transiently a given number of times before succeeding.

The Document Store fake extends the same idea: it can reject an Upload Grant as expired, accept the same document twice, lose a document, confirm an arrival for a document nobody uploaded, and refuse a delete. Because the Document Store sits behind the seam (ADR-0009), no test in the normal suite proves we speak S3's wire protocol correctly — that proof lives in the smoke test and nowhere else.

### Non-negotiable test cases

These five must exist and must be green before any promo path is enabled in any environment where the money is real:

1. **Duplicate webhook** — the same provider event id delivered twice results in one status change and exactly one €20 granted.
2. **Forged approval** — a webhook with an invalid HMAC returns 401, changes no status, grants nothing, and increments the authentication-failure counter.
3. **Promo-prohibited country** — a German player reaching approval arrives at `ENROLLED` with no promo path taken, no grant row, and no promo event; and was informed of the restriction earlier in the flow.
4. **Concurrent grant** — two consumers processing the same approval simultaneously produce exactly one grant row and exactly one promo-granted event, with the loser rejected by the unique constraint.
5. **Email transient failure** — a 5xx from the email provider is retried with backoff until exactly one welcome mail is delivered, and the promo grant is entirely unaffected by the email outcome.

### CI

The full suite, including Testcontainers-backed integration tests, runs in CI from Phase 0. The multi-node partition suite is slow enough to run on a separate trigger rather than every commit, but must be green before each phase is considered complete.

## Code Standards

Two standards apply to every line merged: a definition of production-ready, and a documentation standard written for readers who know neither Erlang nor OTP. Both are enforced in review; neither is aspirational.

### Definition of Done

A change is not done until all of the following hold. "It works" is not on the list, because it is assumed.

**Supervision and failure**
- Every process runs under a supervisor with a deliberately chosen restart strategy and a bounded restart intensity. No process is ever spawned unsupervised.
- No process holds state that cannot be rebuilt. Anything durable is in the event log; process state is a cache of a fold over it.
- Expected errors are handled explicitly; unexpected errors crash and are restarted. A catch-all that swallows an error and continues is banned outright — it converts a loud, supervised, observable failure into a silent wrong answer, which in this system means money.
- Rolling deploys drain in-flight enrollments rather than dropping them.
- Queues are bounded and shed load under burst. An unbounded mailbox is an outage waiting for traffic.

**Correctness at the boundary**
- All external input — OAuth callbacks, webhooks, Kafka messages, HTTP bodies — is validated at the boundary before it reaches domain code. Domain code may assume its inputs are well-formed because the boundary guarantees it.
- Every handler of external input is idempotent on a natural key, and that key is named explicitly in a comment at the point of use.
- Money is integer cents everywhere. No floating point value ever represents an amount.

**Types and build**
- Every exported function has a spec. Dialyzer runs in CI and must be clean — zero warnings, no ignore file bypasses without an inline justification.
- The compiler runs with warnings as errors. Formatting and linting are enforced in CI, not by reviewers.

**Observability**
- Every status transition and every failure path emits a metric. If it can fail and nobody would know, it is not done.
- Every log line carries the player, check, event and country identifiers plus a correlation id. Identity documents are never logged, in any form, at any level.
- No secrets in code or configuration files committed to the repository.

**Tests and operations**
- Unit and integration tests accompany the change. A newly discovered failure path arrives with a test that reproduces it.
- The five non-negotiable money-safety cases are green. They gate the promo path in any environment where the money is real.
- Every alert has a runbook entry explaining what it means and what to do. An alert nobody knows how to action is noise.

**Hygiene**
- No `TODO` or `FIXME` reaches the main branch. Either the work is done, or there is a linked issue and the comment references it.

### Documentation standard

The premise is that a reader may know neither Erlang nor OTP, and should still be able to follow what the code does and why. That premise is unusual and it drives an unusually high comment density — see `docs/adr/0008-code-is-commented-for-readers-without-otp-background.md`.

1. **Every module opens with a header** stating what it is, why it exists, which OTP behaviour it implements, and — in plain language — what that behaviour actually means. "This is a `gen_statem`" tells a newcomer nothing; "this is a state machine process: it holds one player's position in the enrollment journey, and OTP restarts it if it crashes" tells them everything they need.

2. **Every OTP idiom is explained in plain language at first use in a module.** This is the part that decides whether a non-Erlang reader can proceed or gives up. It covers at minimum: what a supervision strategy is and why *this* one was chosen; what the callback mode means; what a mailbox is and why its length is a health signal; the difference between a link and a monitor; what arrives at `handle_info` and why it is different from a call; why a message send is asynchronous and what that implies for ordering; and what a process registry is doing when it finds a player on another node.

3. **Every line encoding a domain rule, safety property, ordering constraint, regulatory requirement or deliberate deviation carries its why.** Not what it does — why it must be that way, and what breaks if someone changes it. A reader should never have to guess whether a line is load-bearing.

4. **Money-critical and safety-critical paths are commented at per-line density.** The grant path, HMAC verification, the outbox write, the status fold and the idempotency checks are read line by line, because on those paths the reasoning genuinely is per-line and the cost of a misreading is financial.

5. **Comments that restate the code are banned.** `% increment the counter` above a counter increment adds nothing, rots on the first refactor, and dilutes the comments that matter until readers start skipping all of them.

6. **A comment that contradicts its code is a defect, not a nitpick.** It is fixed like any other bug, because a confidently wrong comment is worse than no comment.

7. **Domain terms are used exactly as `CONTEXT.md` defines them**, in code, comments and log messages alike. The glossary is opinionated about which word wins; the code does not get its own dialect.

### A note on comment density

The instruction behind this standard was "a comment on every line." Points 3 and 4 deliberately fall short of literal per-line coverage, and it is worth being explicit about why: requiring a comment on *every* line guarantees that most of them restate the code, and those are the comments that rot first, go stale silently, and train readers to ignore the whole channel — including the comments carrying the safety reasoning. The standard above targets the actual goal, which is that a new joiner with no OTP background can read this codebase unaided, and it applies genuine per-line density exactly where the reasoning is per-line. If literal whole-file coverage is wanted regardless, this section is the one to change.

## Out of Scope

Carried from the PRD's non-goals:

- **A manual-review console for compliance officers.** This system emits a review-requested event and raises a ticket; the review UI is a separate project. Players routed to `MANUAL_REVIEW` are handled out-of-band.
- **Real-money deposits and withdrawals.** The €20 is a promo credit. Payment rails are elsewhere.
- **Identity providers other than Google.** Apple and email/password are a later phase. The OIDC verifier being a behaviour makes this additive later, but nothing in this scope implements a second provider.
- **Native mobile SDK.** Web OAuth flow only.

Also explicitly out of scope:

- **The ledger.** `promo.granted` is published for a downstream ledger to consume; that consumer is not built here.
- **Analytics consumers.** The events are produced and contract-tested; the analytics pipeline reading them is not built here.
- **Promo mechanics beyond the single welcome credit** — tiered offers, referrals, expiry-driven reactivation. `scheduler` owns promo expiry timers, but no expiry *policy* is specified.
- **A document-review UI for compliance officers.** Documents are stored and handed to the check provider; a human viewer is out-of-band, like manual review itself.
- **Virus and malware scanning of uploaded documents.** A real deployment needs it. It is not specified here, and the seam makes it additive later.
- **Automated document quality checks** — blur detection, OCR, liveness. The check provider owns judging a document; we only carry it.
- **Running the BEAM cluster on the AWS emulator.** Structurally unobservable there; see ADR-0011.
- **Describing the broker in CloudFormation.** No provisioner exists in the emulator, so the template would be a lie that passes.
- **Deploying to real AWS.** Every path here is local. Nothing in this scope provisions a real account.
- **Deciding a country's actual promo legality.** This system enforces whatever the configured rule says. Determining the rule is compliance-owned, and is a launch blocker rather than an engineering task.

## Further Notes

### Open questions and the assumptions taken

The PRD carries four open questions. Full-scope coverage was chosen deliberately, so each is specified against a stated assumption rather than left as a hole. Each should be revisited when answered.

- **OQ-1 — which KYC providers, and do any require polling instead of webhooks?** *Assumption: webhook-first, with polling already present as the timeout fallback.* Because the re-poll path is built anyway for FR-11, a polling-only provider is a new adapter at the existing seam plus a scheduler configuration, not a redesign. If a launch country's provider is polling-only, the scheduler needs a recurring-poll mode rather than a one-shot timeout — that is the one piece of design this answer could change.
- **OQ-2 — is the €20 a non-withdrawable promo-wallet credit or cash-equivalent?** *Assumption: non-withdrawable promo credit.* This spec's grant is an entry keyed by player and promo code with an amount in cents; it does not model withdrawal eligibility. If the answer is cash-equivalent, AML treatment and ledger integration change materially, and that is a separate spec rather than an amendment to this one.
- **OQ-3 — the confirmed launch countries and their promo legality.** *Assumption: the PRD's UK/Germany/Spain characterisation is directionally right.* The rule sets in this spec are written against it, but **they are provisional and must not go live without compliance sign-off**. This is why unknown countries default to promo-prohibited: the failure mode of a wrong assumption is then "no promo granted" rather than "promo granted illegally."
- **OQ-4 — is Raft consensus needed for the promo authority, or is the database constraint enough?** *Assumption: the constraint is enough; `ra` is not adopted.* The unique constraint holds under partition because it is enforced at a single Postgres primary — a partitioned node simply fails its write. Consensus would add real operational weight to solve a problem the constraint already solves. The multi-node partition test is what would actually falsify this; if load testing at the 50k-concurrent-enrollments-per-node target shows the constraint becoming a contention bottleneck, revisit then, with data.

### Open questions carried from the emulator research

`docs/research/floci-as-local-aws-deployment.md` traced every claim to upstream source and left a set of things the sources do not settle. Two matter enough to name here; the rest live in that document.

- **Can a pod inside the emulator's Kubernetes cluster reach the emulator's data services?** The broker advertises itself by a Docker-network name that pods resolving through cluster DNS have no route to, so a client would connect to a bootstrap address, receive that name, and fail to reconnect. This is inference from how the emulator solved adjacent problems, not a documented statement. It is also a ten-minute experiment. *Assumption: it does not work without DNS plumbing we would own.* ADR-0011 is written on that assumption, and the assumption is what keeps the BEAM cluster off the emulator.
- **How much memory does the full local stack need?** The emulator's published footprint describes the emulator process alone, not the emulator plus a Kubernetes node plus a broker plus Postgres plus the application containers. *Assumption: several GB, above Docker Desktop's default allocation.* Worth measuring before the one-command local bring-up is promised to anyone.

### How this maps to the rollout phases

The PRD's phases are a sensible delivery order and this spec doesn't change them. Phase 0 builds the skeleton, supervision trees, gateway, Postgres and Kafka wiring, metrics baseline and CI. Phase 1 delivers the happy path for the Default country only, with no promo. Phase 2 adds the €20 and all five money-safety tests. Phase 3 adds the country rule sets and the self-exclusion registry checks. Phase 4 is hardening: the timeout and re-poll path, manual-review escalation, the partition test, load testing, tracing and runbooks. Phase 5 is a single feature-flagged country with a kill-switch on grants.

The document and deployment work added by this amendment does not disturb that order. The deployment paths belong with Phase 0, since they are the local environment everything else is built in. Identity Documents belong with Phase 1, alongside the happy path they are part of; encryption and the retention sweep belong with Phase 4's hardening, next to ticket `14`, which already carries the erasure and data-protection criteria they satisfy.

Two ordering constraints are worth stating explicitly, because getting them wrong is expensive:

- **The promo path must not be enabled in any environment handling real money until all five non-negotiable tests are green.** That is what makes Phase 2 a gate rather than a milestone.
- **Phase 3 cannot start until OQ-3 is answered.** The rules are the compliance artifact; writing them against assumptions and shipping them is precisely the licensing risk the PRD identifies.

### On terminology

The PRD notes the enrolling user is called a "player" and that the same flow shape applies to rideshare "drivers", differing only in which third-party checks run. This spec uses "player" throughout. If the business unit is in fact drivers, the substitution is mechanical — the checks are identity and right-to-work rather than identity, AML and self-exclusion, which is a different set of adapters at the same seam and a different set of rule-set fields. Nothing about the state machine, the idempotency keys or the event contracts changes. Worth confirming before implementation begins, since renaming the core domain term afterwards is tedious and touches everything.
