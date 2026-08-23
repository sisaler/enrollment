-- The two tables slice 03 needs, and nothing else.
--
-- Grants, seen provider events and the outbox are described by the slices that
-- first write to them (09, 05 and 06). A schema built ahead of its writers is a
-- schema nobody has checked against a use.

-- A Player: a person enrolling on, or enrolled on, the platform.
CREATE TABLE players (
    id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),

    -- The Google Subject is the external identity key and maps to at most one
    -- Player, ever. UNIQUE is that rule, and it is the *only* place the rule
    -- lives: an application-level check performed first would lose the race
    -- between two concurrent sign-ins, so slice 03 inserts and handles the
    -- rejection rather than looking before it writes.
    google_subject  text        NOT NULL UNIQUE,

    created_at      timestamptz NOT NULL DEFAULT now()
);

-- Player Status is a fold over this log, not a column anywhere (ADR-0002).
-- Compliance can reconstruct any Enrollment after the fact, and a crashed or
-- relocated process rehydrates by replaying rather than by trusting whatever it
-- had in memory.
CREATE TABLE player_status_events (
    player_id   uuid        NOT NULL REFERENCES players (id) ON DELETE CASCADE,

    -- Per Player, starting at 1. The primary key below is what makes a
    -- redelivered or replayed write fail rather than append a duplicate: two
    -- writers racing to record sequence 4 produce one row and one error.
    sequence    bigint      NOT NULL CHECK (sequence > 0),

    status      text        NOT NULL,

    -- Whatever the transition carried. Empty is normal; the status and the
    -- order are the parts the fold depends on.
    payload     jsonb       NOT NULL DEFAULT '{}'::jsonb,

    occurred_at timestamptz NOT NULL DEFAULT now(),

    PRIMARY KEY (player_id, sequence)
);

-- The fold always reads one Player's whole log in order, and this is that read.
CREATE INDEX player_status_events_by_player ON player_status_events (player_id, sequence);

-- "Append-only" enforced by the database, not by convention.
--
-- A trigger rather than REVOKE UPDATE, and the difference is not stylistic:
-- privileges are bypassed entirely by a superuser, and the role a local stack
-- or a test container connects as is one. A rule that holds only for
-- unprivileged roles is a rule that is absent exactly where somebody is most
-- likely to break it by hand.
--
-- Compliance needs this log to be what happened. A table that merely *ought*
-- not to be updated is one UPDATE away from not being that, and a bug that
-- tries is refused here instead of succeeding quietly.
--
-- DELETE is deliberately not blocked: erasure (slice 14) has to be possible.
-- It is a rare, auditable act rather than an ordinary write, and the tension
-- between erasure and the audit trail is that slice's to resolve.
CREATE FUNCTION player_status_events_are_append_only() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION
        'player_status_events is append-only: status is a fold over this log, never a column to update';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER player_status_events_no_update
    BEFORE UPDATE ON player_status_events
    FOR EACH ROW
    EXECUTE FUNCTION player_status_events_are_append_only();
