# Player status is event-sourced

Player status is an append-only event log in Postgres, folded to derive current status, rather than a mutable status column. This is a regulated flow: compliance needs to reconstruct any enrollment after the fact, and a mutable column destroys the history that makes that possible. The second benefit is that crash recovery becomes ordinary replay rather than a separate recovery routine that only executes during incidents and is therefore never exercised.

## Consequences

Reading current status costs a fold rather than a column read. If that becomes a bottleneck, add a projection — do not add a mutable status column back.
