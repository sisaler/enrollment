# PRD — Player Enrollment Platform ("Project Onboard")

| | |
|---|---|
| **Status** | Draft v1.0 (greenfield) |
| **Owner** | Platform / Growth Engineering |
| **Last updated** | 2026-08-22 |
| **Reviewers** | Compliance, Payments, Security (AppSec), SRE |
| **Target runtime** | Erlang/OTP on AWS EKS (multi-AZ), Kafka (MSK), Postgres (RDS), object storage (S3) |
| **Local environments** | docker-compose (daily loop) · CloudFormation against a local AWS emulator (infrastructure-as-code) · kind/k3d (Kubernetes-shaped behaviour). No path here deploys to real AWS. See ADR-0011 |

> **Terminology note / assumption.** This PRD uses **"player"** for the enrolling user. If the business unit is rideshare "drivers," the flow shape is identical; only the third-party checks (identity/right-to-work vs. identity/AML/self-exclusion) differ. Substitute freely.

---

## 1. Problem & Overview

New users must be able to enroll, prove they are who they claim, pass a jurisdiction-appropriate background/eligibility check, and — where legally permitted — receive a **€20 welcome credit** for using a valid promo code. Enrollment is **not** a single global flow: legal requirements, required checks, self-exclusion registries, and even *whether a promo is allowed at all* differ by country.

The platform must:
- Authenticate via **Google OAuth2 / OpenID Connect**.
- Run an **asynchronous third-party background check** whose result arrives later via **webhook**.
- Collect the **Identity Documents** the check requires, uploaded by the player directly to object storage and never routed through this system.
- Drive a **country-specific enrollment state machine**.
- Grant the €20 promo **exactly once**, only to eligible players, only after successful enrollment.
- Be **event-driven**: status changes propagate via Kafka; independent workers react (grant promo, send email).
- Be observable and testable to production standard (metrics, structured logs, integration tests including failure paths).

### Why this is hard (brutally honest, read before estimating)
1. **The €20 is real money.** Any double-grant, replay, or spoofed "APPROVED" webhook is direct financial loss and a fraud vector. Idempotency and webhook authentication are not "nice to have."
2. **This is a regulated flow.** In several jurisdictions a welcome bonus is *restricted or prohibited* (e.g. Germany under GlüStV 2021). "Country differences" is a compliance requirement, not a UX preference. Shipping a promo into a country that bans it is a licensing risk.
3. **The background check is asynchronous and owned by a third party.** The result may take seconds or hours, may never arrive, or may arrive twice. The system must tolerate all three.
4. **Identity Documents are the most sensitive data this system touches.** A passport scan leaking is materially worse than a status field leaking. They are encrypted before they leave the process, never logged, and deleted on a schedule — none of which is optional, and all of which must be provable by test rather than asserted in a document.

---

## 2. Goals & Non-Goals

### Goals
- G1 — Enroll a player end-to-end via Google OAuth2 in ≤ 3 minutes of active user time (excluding async check wait).
- G2 — Support **≥ 3 country-specific flows** at launch (UK, Germany, Spain) plus a generic default, extensible without code forks.
- G3 — Grant the €20 promo **exactly once** to eligible players, gated by country rules and successful KYC.
- G4 — Handle background-check results via webhook with **idempotent, authenticated** processing.
- G5 — Fully event-driven internal propagation (status change → downstream reactions) with **at-least-once + idempotent** semantics.
- G6 — Production observability: metrics, structured logs, tracing, and integration tests covering failure paths.

### Non-Goals (v1)
- N1 — Manual-review UI for compliance officers (v1 emits an event + ticket; the review console is a separate project).
- N2 — Real-money deposits / withdrawals (the €20 is a promo credit; the payment rails are out of scope here).
- N3 — Non-Google identity providers (Apple, email/password) — later phase.
- N4 — Mobile-native SDK (web OAuth flow only in v1).

---

## 3. Success Metrics (KPIs)

| Metric | Target | Instrumented as |
|---|---|---|
| Enrollment completion rate (started → enrolled) | ≥ 65% | funnel counters per state |
| Median time to KYC result | < 60s | histogram `kyc_result_seconds` |
| Promo double-grant incidents | **0** | alert on `promo_grant_conflicts_total > 0` |
| Spoofed/invalid webhook attempts blocked | 100% | counter `webhook_auth_failures_total` |
| Enrollment p99 API latency (sync portion) | < 400ms | histogram `enroll_api_latency_seconds` |
| Failed email deliveries auto-retried to success | ≥ 99% | counter `welcome_email_delivered_total` |

---

## 4. Personas & User Stories

- **New player (eligible country).** "I sign in with Google, enter promo `WELCOME20`, pass the check, and get €20."
- **New player (restricted country, e.g. Germany).** "I enroll normally, but I'm correctly told the promo isn't available in my country — and I'm not silently promised money I'll never get."
- **Compliance.** "Every status change and check result is logged immutably and auditable per jurisdiction."
- **Fraud/Security.** "A forged 'APPROVED' webhook cannot enroll a player or release the €20."

Representative stories:
- **US-1**: As a player, I can enroll via Google OAuth2 so I don't manage another password.
- **US-2**: As a player in an eligible country, entering a valid promo code grants me €20 after I pass the background check.
- **US-3**: As the platform, I run a background check as a scheduled/async job and react to its webhook result.
- **US-4**: As the platform, when a player is approved I publish an event so other workers (promo, email) react independently.
- **US-5**: As compliance, the enrollment flow enforces country-specific required checks and promo eligibility.

---

## 5. Functional Requirements

### 5.1 Authentication (OAuth2)
- **FR-1** The system MUST authenticate players via Google OAuth2 / OIDC (authorization-code flow with PKCE).
- **FR-2** On callback, the system MUST verify the `id_token` signature, `aud`, `iss`, `exp`, and extract a stable `sub` (Google subject) as the external identity key.
- **FR-3** Google `sub` MUST map to at most one player account (no duplicate enrollment via re-auth).

### 5.2 Promo Code
- **FR-4** During enrollment the player MAY submit a promo code; the code MUST be validated for existence, active window, per-player single use, and **country eligibility** (FR-12).
- **FR-5** The €20 credit MUST be granted **exactly once**, only after the player reaches `ENROLLED`, and only if the promo is valid and country-eligible.
- **FR-6** Promo grant MUST be idempotent on a `(player_id, promo_code)` key — replays/retries never double-grant.

### 5.3 Background Check (KYC/Eligibility)
- **FR-7** On enrollment, the system MUST initiate an asynchronous background check with the jurisdiction-appropriate third-party provider, receiving a provider `check_id`.
- **FR-8** The player status MUST become `KYC_PENDING` while awaiting the result.
- **FR-9** The system MUST accept the provider's result via **webhook**; results are `APPROVED`, `REJECTED`, or `PENDING_REVIEW`.
- **FR-10** Webhook processing MUST be **authenticated** (provider HMAC signature) and **idempotent** on the provider event id.
- **FR-11** A **scheduled job** MUST enforce a KYC timeout (default 24h, country-configurable): if no result arrives, the system re-polls the provider and, on continued silence, routes the player to manual review.

### 5.3a Identity Documents
- **FR-11a** While a Background Check is running, the system MUST tell the player which Identity Documents their jurisdiction requires. The required set is part of the country rule set, not code.
- **FR-11b** The system MUST issue an **Upload Grant** — a short-lived, single-use permission bound to one player and one document slot — allowing the player to upload directly to the Document Store. Document bytes MUST NOT pass through this system.
- **FR-11c** The Upload Grant MUST constrain content type and maximum size, enforced by the store rather than by our validation alone.
- **FR-11d** Document arrival MUST be confirmed by the store's own object-created notification, never by trusting the client's claim to have uploaded.
- **FR-11e** Every Identity Document MUST be encrypted by this system before it leaves the process, under a per-document data key wrapped by a master key held in a secret store. Only ciphertext reaches the Document Store.
- **FR-11f** The system MUST make a stored document retrievable to the check provider running that specific check, and to no other check or player.
- **FR-11g** A player MUST be able to replace a document they uploaded in error.
- **FR-11h** Documents MUST be deleted once the jurisdiction's **Retention Window** has passed. An unspecified jurisdiction gets the shortest supported window, never the longest.

Documents do **not** add a state to the enrollment journey. The check starts as it does today; the provider withholds its result until the documents it requires have arrived, and FR-11's timeout already covers the case where they never do.

### 5.4 Country-Specific Flow
- **FR-12** The enrollment flow MUST vary by country, driven by a declarative rule set (not code forks). At launch:
  - **UK** — identity + age verification; GAMSTOP self-exclusion check; promo permitted with T&C display.
  - **Germany** — identity + OASIS self-exclusion check; **promo prohibited/withheld** (GlüStV 2021); deposit-limit acknowledgement required.
  - **Spain** — identity + DGOJ registration check; promo permitted subject to DGOJ advertising rules.
  - **Default** — identity + age verification; promo permitted.
- **FR-13** If a player's country prohibits the promo, the system MUST clearly inform them *before* they expect a credit, and MUST NOT enter any promo-grant path.

### 5.5 Status Propagation & Notification (Event-Driven)
- **FR-14** Every player status transition MUST publish a `player.status.changed` Kafka event.
- **FR-15** On `APPROVED`, the system MUST update player status, publish the event, and (in eligible countries) trigger the promo grant.
- **FR-16** A **separate** notification worker MUST consume enrollment-complete events and send a **welcome email** (localized per country/language).
- **FR-17** Email sending MUST be retried on transient failure and MUST be idempotent per `(player_id, template)` so players never get duplicate welcome mails.

---

## 6. Enrollment Journey (State Machine)

The per-player enrollment is modeled as an OTP `gen_statem` (a formal state machine — the right tool because states, transitions, and timeouts are explicit and country rules gate transitions).

```mermaid
stateDiagram-v2
    [*] --> STARTED
    STARTED --> IDENTITY_OK: OAuth2 verified
    IDENTITY_OK --> KYC_PENDING: background check started
    KYC_PENDING --> APPROVED: webhook APPROVED
    KYC_PENDING --> REJECTED: webhook REJECTED
    KYC_PENDING --> MANUAL_REVIEW: TIMEOUT (24h, no webhook)
    APPROVED --> PROMO_GRANTED: promo eligible (country rule)
    APPROVED --> ENROLLED: promo not eligible (skip grant)
    PROMO_GRANTED --> ENROLLED
    ENROLLED --> [*]: publish player.status.changed(ENROLLED)
    REJECTED --> [*]
    MANUAL_REVIEW --> [*]: emit review.requested
```

Country rules parameterize: which self-exclusion registry is checked at `IDENTITY_OK→KYC_PENDING`, the KYC timeout duration, and whether `APPROVED→PROMO_GRANTED` is even a legal edge.

---

## 7. Technical Architecture

### 7.1 Component / service topology

The system is deliberately decomposed into **independent Erlang/OTP applications** (each its own supervision tree; deployable as separate releases or co-located nodes). This satisfies "more than two microservices" while staying inside the BEAM's cheap-process model.

```mermaid
flowchart TB
    google([Google OAuth2]):::ext
    kycp([KYC provider<br/>Onfido / Jumio]):::ext
    selfex([Self-exclusion<br/>GAMSTOP / OASIS / DGOJ]):::ext
    email([Email<br/>SES / SendGrid]):::ext
    docs([Document Store<br/>S3]):::ext

    subgraph EKS["AWS EKS (multi-AZ) — BEAM cluster via libcluster"]
        gw["(1) enrollment_gateway<br/>Cowboy: /oauth2/callback, /enroll, /webhooks/kyc"]
        orch["(2) enrollment_orchestrator<br/>gen_statem per player + dynamic supervisor"]
        rules["(3) country_rules<br/>declarative per-country config"]
        kyc["(4) kyc_service<br/>calls 3rd party, maps webhook results"]
        store["(5) player_store<br/>event-sourced status (Postgres)"]
        sched["(6) scheduler<br/>KYC timeout, re-poll, escalate"]
        promo["(7) promo_service<br/>grants €20, idempotent"]
        notif["(8) notification_service<br/>welcome email, idempotent"]
        kafka{{Kafka / MSK<br/>status.changed · kyc.completed · promo.granted · notify.requested}}
    end

    google -. id_token .-> gw
    gw --> orch
    orch --> rules
    orch --> kyc
    orch --> store
    orch --> sched
    kyc <-. check + webhook .-> kycp
    kyc -. upload grant + encrypted document .-> docs
    docs -. object created .-> gw
    kyc -. eligibility .-> selfex
    store --> kafka
    kafka --> promo
    kafka --> notif
    promo --> kafka
    notif -. send .-> email

    classDef ext fill:#eee,stroke:#888,color:#333;
```

Cross-cutting: `prometheus.erl` → Prometheus → Grafana; structured JSON logs; OpenTelemetry traces (one per enrollment).

### 7.2 Component responsibilities

| # | Component (OTP app) | Behaviour | Responsibility |
|---|---|---|---|
| 1 | `enrollment_gateway` | Cowboy handlers | OAuth2 callback, `/enroll`, KYC webhook receiver (HMAC verify) |
| 2 | `enrollment_orchestrator` | `gen_statem` + dynamic `supervisor` | One state machine per enrolling player; drives the journey |
| 3 | `country_rules` | library module | Declarative per-country config: required checks, timeout, promo-eligibility |
| 4 | `kyc_service` | `gen_server` | Start provider check; translate webhook results; retry provider calls; mint Upload Grants, encrypt Identity Documents, hand them to the provider |
| 5 | `player_store` | `gen_server` + Postgres | Event-sourced player status; source of truth; publishes status events |
| 6 | `scheduler` | `gen_server` + timers | Scheduled jobs: KYC timeout, re-poll, promo expiry, Retention Window sweep over Identity Documents |
| 7 | `promo_service` | `gen_server` (Kafka consumer via brod) | Grant €20 exactly once, idempotent, country-gated |
| 8 | `notification_service` | Kafka consumer (brod) | Send localized welcome email, idempotent + retried |

### 7.3 Event-driven contract (Kafka topics)

| Topic | Produced by | Consumed by | Key | Payload (essentials) |
|---|---|---|---|---|
| `enrollment.started` | orchestrator | analytics | player_id | country, promo_code? |
| `kyc.check.requested` | kyc_service | audit | player_id | check_id, provider |
| `kyc.check.completed` | kyc_service | orchestrator | player_id | check_id, result, provider_event_id |
| `player.status.changed` | player_store | promo_service, notification_service, analytics | player_id | old→new status, country |
| `promo.granted` | promo_service | ledger, analytics | player_id | amount=2000 (cents), promo_code |
| `notification.requested` | orchestrator | notification_service | player_id | template, locale |

All consumers are **at-least-once**; every handler is **idempotent** on a natural key (provider_event_id, `(player_id, promo_code)`, `(player_id, template)`).

### 7.4 The webhook → status → Kafka → email flow (the core ask)

```mermaid
sequenceDiagram
    participant P as KYC provider
    participant GW as (1) gateway
    participant KYC as (4) kyc_service
    participant ORCH as (2) orchestrator
    participant STORE as (5) player_store
    participant K as Kafka
    participant PROMO as (7) promo_service
    participant NOTIF as (8) notification_service

    P->>GW: POST /webhooks/kyc {check_id, APPROVED, event_id, HMAC}
    GW->>GW: verify HMAC (fail → 401, inc webhook_auth_failures_total)
    GW->>GW: seen event_id? → 200 no-op (idempotent)
    GW->>KYC: result_received(check_id, APPROVED, event_id)
    KYC->>ORCH: resolve player_id; KYC_PENDING → APPROVED
    ORCH->>STORE: append status event (Postgres — durable FIRST)
    STORE->>K: publish player.status.changed(u_88, →APPROVED, ES)
    K->>PROMO: consume APPROVED
    PROMO->>PROMO: country_rules:promo_ok?(ES)=true; grant €20 idempotent (u_88, WELCOME20)
    PROMO->>K: publish promo.granted; status → ENROLLED
    STORE->>K: publish player.status.changed(u_88, →ENROLLED)
    K->>NOTIF: consume ENROLLED
    NOTIF->>NOTIF: idempotent (u_88, welcome_es); send email (retry w/ backoff)
    NOTIF-->>P: (player receives "Welcome — your €20 is ready")
```

**Why this shape (each decision):**
- **Durable status write *before* publishing the Kafka event** — if we published first and crashed before the DB write, consumers would act on a status the source of truth never recorded. Truth first, propagation second. (Combine via the **transactional outbox** pattern to make the DB write + publish atomic.)
- **promo_service and notification_service are separate consumers** — the €20 grant and the email are independent concerns with independent failure/retry. A failing email must never block or roll back a granted promo, and vice-versa. This is the point of event-driven decoupling.
- **Idempotency everywhere** — Kafka is at-least-once and the provider may resend the webhook. Every side-effect (status change, €20, email) is keyed so a redelivery is a no-op.

### 7.5 Scheduled job (KYC timeout)

```mermaid
flowchart TD
    A[orchestrator enters KYC_PENDING] --> B["scheduler.arm(player_id, check_id, 24h)"]
    B --> C{webhook arrives<br/>within 24h?}
    C -->|yes| D[cancel timer, resume flow]
    C -->|no, 24h elapse| E["scheduler fires: kyc_service.repoll(check_id)"]
    E --> F{provider result?}
    F -->|APPROVED / REJECTED| D
    F -->|still pending| G["status → MANUAL_REVIEW<br/>emit review.requested"]
```

Rationale: third-party webhooks are not guaranteed. A scheduled re-poll + escalation prevents players from being stuck invisibly in `KYC_PENDING` forever, and gives compliance a deterministic SLA.

### 7.6 Data model (event-sourced)

```mermaid
erDiagram
    player_events {
        bigserial   seq PK
        text        player_id "INDEX(player_id, seq)"
        text        event_type
        jsonb       payload
        text        country
        timestamptz created_at
    }
    promo_grants {
        text        player_id "UNIQUE(player_id, promo_code)"
        text        promo_code
        int         amount_cents
    }
    webhook_events {
        text        provider_event_id PK
        timestamptz received_at
        text        result
    }
    player_events ||--o{ promo_grants : "player_id"
```

Player status = fold over `player_events` ordered by `seq` (replayable on restart — the crash-safe design from the wallet work). The `UNIQUE(player_id, promo_code)` constraint is what makes the €20 grant physically un-double-grantable, even under concurrent consumers or split-brain.

---

## 8. Non-Functional Requirements

- **NFR-1 Reliability.** Every stateful process runs under an OTP supervisor with bounded restart intensity. Crash-and-restart must never lose or duplicate money or status (event-sourced replay on boot).
- **NFR-2 Idempotency.** All external-input handlers (OAuth callback, webhook, Kafka consumers) idempotent on a natural key. Target: **0** double-grants.
- **NFR-3 Webhook security.** HMAC signature verification mandatory; reject + count unsigned/invalid; provider IP allow-list; replay-protection via event-id store.
- **NFR-4 Metrics (Prometheus/Grafana).** Funnel counters per state; `kyc_result_seconds` histogram; `promo_grant_conflicts_total`; `webhook_auth_failures_total`; `welcome_email_delivered_total`; BEAM internals (per-process **mailbox length**, run-queue, memory) — the leading overload indicators.
- **NFR-5 Structured logging.** JSON logs with `player_id`, `check_id`, `event_id`, `country`, correlation/trace id on every line. No PII beyond what compliance permits; **Identity Documents never logged at any level, and a test proves it**.
- **NFR-6 Tracing.** OpenTelemetry spans across gateway → orchestrator → services → Kafka consumers, one trace per enrollment.
- **NFR-7 Data protection (GDPR).** Identity/background data encrypted at rest — for Identity Documents this is **application-level envelope encryption performed before the data leaves the process**, not server-side encryption performed by the storage provider (ADR-0010). Retention is enforced by a sweep this system owns, not by storage lifecycle rules. Right-to-erasure removes Identity Documents alongside other personal data. Per-jurisdiction data residency respected.
- **NFR-8 Scalability.** One lightweight `gen_statem` per enrolling player; dynamic supervisor + cluster-wide registry (`syn`) locate a player's process across nodes. Target: 50k concurrent enrollments/node.
- **NFR-9 Availability.** Multi-AZ; graceful handling of a lost node (players re-hydrate from `player_store`). **Split-brain must not double-grant** — the DB unique constraint is the backstop; consensus (`ra`) considered for the promo authority if scale demands.

---

## 9. Testing Strategy

Testing this system means testing the **failure paths**, not the happy path. Happy-path-only is how money bugs ship.

| Layer | Framework | What it proves |
|---|---|---|
| Unit | EUnit | country_rules branching; status fold math; HMAC verify |
| Property-based | PropEr | random sequences of {approve, reject, webhook-replay, timeout} never yield double-grant or negative/duplicate status |
| Integration (single node) | Common Test + Testcontainers (Postgres, Kafka) | full enroll→approve→promo→email with real DB + broker |
| Integration (failure) | Common Test + mock provider | webhook **replay** grants once; **spoofed HMAC** rejected; provider **timeout** → scheduled re-poll → manual review |
| Integration (crash) | Common Test | kill orchestrator mid-flow → restart replays state → no lost/duplicate promo |
| Multi-node | Common Test (nodes) | network partition during grant → still exactly one €20 |
| Smoke (deployed) | one scripted run against docker-compose | one player enrolled end-to-end against real containers — proves the adapters speak the wire protocols the fakes stand in for. Own trigger, not per-commit |

**Non-negotiable test cases (money/fraud safety):**
1. **Duplicate webhook** — same `provider_event_id` twice → status changes once, €20 granted once.
2. **Spoofed APPROVED** — invalid HMAC → 401, no status change, `webhook_auth_failures_total` incremented.
3. **Promo-prohibited country (Germany)** — APPROVED → `ENROLLED` with **no** promo path taken; player informed earlier.
4. **Concurrent grant** — two consumers process the same APPROVED simultaneously → DB unique constraint yields exactly one grant, one `promo.granted` event.
5. **Email transient failure** — SES 5xx → retried with backoff → exactly one welcome mail; promo unaffected.

```mermaid
flowchart TB
    A["EUnit — many, fast<br/>country rules, folds, signatures"]
    B["PropEr — some<br/>invariants: grant-once, status monotonic"]
    C["CT single — some<br/>real Postgres + Kafka, full flow"]
    D["CT + mocks — fewer<br/>replay / spoof / timeout / decline"]
    E["CT multinode — few, slow<br/>partition → still exactly one €20 (matters most)"]
    A --> B --> C --> D --> E
```

---

## 10. Rollout Plan

- **Phase 0 — Skeleton.** OTP umbrella project; supervision trees; Cowboy gateway; Kafka + Postgres wired; metrics/logging baseline; CI with Common Test + Testcontainers; the three local environments (compose loop, CloudFormation templates against the emulator, kind/k3d manifests) and the smoke test that runs against the compose stack.
- **Phase 1 — Happy path, one country (Default).** OAuth2, enroll, KYC (one provider, sandbox), Identity Document upload via Upload Grant, webhook, status events, welcome email. No promo yet.
- **Phase 2 — Promo (eligible country).** €20 grant, idempotency, promo Kafka path, all money-safety tests green.
- **Phase 3 — Country rules.** UK/Germany/Spain flows via `country_rules`; Germany promo-prohibition enforced; self-exclusion registry checks.
- **Phase 4 — Hardening.** Scheduled timeout/re-poll, manual-review escalation, split-brain test, load test to NFR-8 target, envelope encryption and the Retention Window sweep, tracing, runbooks, alerting.
- **Phase 5 — Limited launch.** One country live, feature-flagged, with kill-switch on promo grants.

---

## 11. Risks & Open Questions (brutally honest)

| Risk | Impact | Mitigation |
|---|---|---|
| Spoofed/replayed webhook releases €20 | Direct fraud loss | HMAC + IP allow-list + event-id idempotency + alert |
| Promo shipped to a country that bans it | Licensing / regulatory action | Compliance sign-off gates `country_rules`; Germany defaults to promo-off; feature flag per country |
| Split-brain double-grants promo | Financial loss at scale | DB unique constraint (backstop) + consider `ra`/Raft promo authority |
| Dual-write DB + Kafka diverge | Corrupt status vs. events | Transactional outbox + CDC (Debezium), not two independent writes |
| Provider webhook never arrives | Players stuck in KYC_PENDING | Scheduled re-poll + manual-review escalation (FR-11) |
| PII/identity data mishandled | GDPR breach, fines | Encrypt at rest, minimal logging, retention + erasure, data residency |
| Mailbox overflow on a hot enrollment burst | Node OOM / outage | Backpressure + load shedding; alert on per-process mailbox length |

**Open questions**
- OQ-1 Which KYC provider(s) per country, and do any require *polling* instead of webhooks? (Affects scheduler design.)
- OQ-2 Is the €20 a promo-wallet credit (non-withdrawable) or cash-equivalent? (Affects ledger + AML treatment.)
- OQ-3 Exact list of launch countries and their current promo legality (compliance-owned, must precede Phase 3).
- OQ-4 Do we need consensus (`ra`) for the promo authority at target scale, or is the DB constraint sufficient? (Load-test decides.)

---

## Appendix A — Third-party integrations

| Concern | Candidate providers | Notes |
|---|---|---|
| Identity (OAuth2) | Google OIDC | authorization-code + PKCE; verify id_token |
| KYC / background | Onfido, Jumio, Veriff | async, webhook result; sandbox for tests |
| Self-exclusion | GAMSTOP (UK), OASIS (DE), DGOJ (ES) | mandatory per jurisdiction; gate enrollment |
| Email | AWS SES, SendGrid | idempotent send, retry with backoff |
| Document Store | AWS S3 | Upload Grants (presigned PUT), object-created notification on arrival; holds only ciphertext |
| Infra | AWS EKS, MSK (Kafka), RDS (Postgres), S3 | multi-AZ. Described in real CloudFormation. Locally the templates run against an emulator — **the broker is deliberately not described in CloudFormation**, because the emulator has no MSK provisioner and such a stack reports success with no broker created (ADR-0011) |

> Provider and regulatory names are illustrative and MUST be confirmed with Compliance/Legal for each launch country before implementation — regulations change and vary by license.

## Appendix B — Erlang/OTP building blocks used

- `gen_statem` — the enrollment state machine (explicit states/timeouts).
- `gen_server` — kyc_service, player_store, promo_service, scheduler.
- `supervisor` (static + dynamic) — one supervised `gen_statem` per player.
- `brod` — Kafka client (produce/consume).
- `epgsql` — Postgres client (event store).
- `cowboy` — HTTP (OAuth callback, enroll, webhook).
- `syn` — cluster-wide process registry (find a player's process across nodes).
- `libcluster` — BEAM node discovery on Kubernetes.
- `prometheus.erl` / OpenTelemetry — metrics + tracing.
- `ra` — Raft consensus (optional, for a strongly-consistent promo authority).
- `erlcloud` — AWS client for the Document Store adapter (custom endpoint, path-style addressing).