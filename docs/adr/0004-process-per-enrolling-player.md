# One supervised process per enrolling player, rehydrated by replay

Each enrolling player is a lightweight `gen_statem` process under a dynamic supervisor, located cluster-wide via `syn`, rather than enrollment being handled by stateless request handlers over a database. The states, legal transitions and timeouts of the journey are the actual domain, so encoding them as explicit states makes an illegal transition a crash rather than a silently-wrong branch.

## Consequences

The process is a coordinator, not the source of truth — it can be killed at any point and rebuilt by replaying the event log. Nothing may live only in process state. A lost node's players rehydrate elsewhere with no special-case code.
