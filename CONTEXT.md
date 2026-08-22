# Player Enrollment

The context that takes a prospective player from first sign-in to a fully enrolled account: proving who they are, running the eligibility checks their jurisdiction requires, and granting the welcome credit where it is legally permitted.

## Language

### People and accounts

**Player**:
A person enrolling on, or enrolled on, the platform.
_Avoid_: User, customer, account, member. Note: if the business unit is rideshare rather than gaming, this term becomes **Driver** — the enrollment shape is unchanged, only the checks differ. This substitution is unconfirmed and must be settled before implementation.

**Google Subject**:
The stable identifier Google issues for a person, used as the external identity key. Maps to at most one Player, ever.
_Avoid_: Google ID, sub, external ID.

### The journey

**Enrollment**:
The whole journey a Player makes from first sign-in to being able to play. Has exactly one outcome per Player: enrolled, rejected, or under manual review.
_Avoid_: Signup, registration, onboarding.

**Status**:
Which stage of Enrollment a Player currently occupies.
_Avoid_: State, stage, phase.

**Manual Review**:
The terminal outcome for a Player whose eligibility could not be decided automatically. Resolved by a human, outside this system.
_Avoid_: Pending, escalation, referral.

### Checks

**Background Check**:
The eligibility investigation a third-party provider performs on a Player. Started by us, answered later by the provider, and always one of approved, rejected, or pending review.
_Avoid_: KYC, verification, screening. Note: "KYC" is the industry term and survives in some external names, but Background Check is the term to use in prose and in new code.

**Check Result**:
The provider's verdict on a Background Check.
_Avoid_: Outcome, decision, response.

**Self-Exclusion Registry**:
A jurisdiction's register of people who have excluded themselves from gambling. Consulting the one that applies is mandatory, and a match ends the Enrollment.
_Avoid_: Blocklist, exclusion list, blacklist.

**Identity Document**:
A file a Player supplies to evidence their identity or their address, held for the Background Check. Supplied while the Background Check is already running: the provider withholds its Check Result until the documents it requires have arrived. Always personal data, always encrypted, never logged.
_Avoid_: Doc, file, attachment, upload, KYC doc, scan.

**Document Store**:
The third party that holds Identity Documents. Reached only through the single seam, exactly like the Background Check provider.
_Avoid_: S3, bucket, blob store, object store, file storage.

**Upload Grant**:
The short-lived, single-use permission we issue to a Player so they can place one Identity Document into the Document Store themselves. Bytes never pass through our system.
_Avoid_: Presigned URL, signed link, upload token, upload URL.

**Retention Window**:
How long an Identity Document may be kept for a given jurisdiction before it must be removed. Part of the Country Rule Set, and deny-by-default: an unspecified jurisdiction gets the shortest window we support, not the longest.
_Avoid_: TTL, expiry, lifecycle, retention policy.

### Rules and money

**Country Rule Set**:
The declarative configuration governing one country's Enrollment: which checks are required, which Self-Exclusion Registry applies, how long to wait for a Check Result, and whether a Promo Credit is permitted at all.
_Avoid_: Country config, jurisdiction rules, locale settings.

**Promo Code**:
A code a Player may submit during Enrollment to claim an offer. Usable once per Player.
_Avoid_: Voucher, coupon, referral code.

**Promo Credit**:
The €20 welcome balance granted to an eligible Player after successful Enrollment. Money — never modelled as anything else.
_Avoid_: Bonus, reward, free credit, welcome bonus.

**Grant**:
The single, irrevocable act of giving a Player their Promo Credit. There is at most one per Player and Promo Code pair, enforced by the database.
_Avoid_: Award, issue, credit (as a verb), payout.

**Promo Eligibility**:
Whether a Player's country permits them to receive a Promo Credit at all. A legal question, not a marketing one.
_Avoid_: Promo enabled, bonus allowed, qualifies.
