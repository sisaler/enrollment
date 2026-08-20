# Status changes reach Kafka via a transactional outbox

The durable status write and the Kafka publish happen atomically, by writing the event to an outbox table inside the same Postgres transaction as the status event and relaying it to Kafka afterwards.

## Considered Options

Writing to Postgres and publishing to Kafka as two independent operations was rejected. Publishing first and crashing before the write leaves consumers acting on a status the source of truth never recorded — and one of those consumers grants €20. Writing first and crashing before the publish silently strands the player. There is no ordering of two independent writes that is safe under partial failure, which is the whole reason the outbox exists.
