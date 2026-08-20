# The database unique constraint is the exactly-once authority for promo grants

Exactly-once granting of the €20 rests on a unique constraint over the (player, promo code) pair. The application-level "already granted?" check is an optimisation that avoids a round trip, not the safety mechanism.

## Considered Options

Raft consensus via `ra` for a strongly-consistent promo authority was considered and rejected for now. The constraint already holds under partition, because it is enforced at a single Postgres primary and a partitioned node simply fails its write; consensus would add real operational weight to solve a problem that is already solved. Revisit only if load testing toward the 50k-concurrent-enrollments-per-node target shows the constraint becoming a contention bottleneck — with data, not in the abstract.
