# The platform sandbox: what it taught

The containers are not the deliverable. This note is.

Bring it up alongside the daily loop:

```sh
docker compose -f deploy/compose/compose.yaml -f deploy/compose/sandbox.yaml up -d
```

| | |
|---|---|
| Grafana | <http://localhost:3000> — opens on the BEAM runtime dashboard, no login |
| Prometheus | <http://localhost:9090> |
| AWS emulator | <http://localhost:4566> |

Two things are behind profiles, so neither runs unless asked for:

```sh
docker compose -f deploy/compose/compose.yaml -f deploy/compose/sandbox.yaml \
    --profile load up -d loadgen               # make the graphs move
docker compose -f deploy/compose/compose.yaml -f deploy/compose/sandbox.yaml \
    run --rm awscli                            # the CloudFormation exercise
```

This file **extends** `compose.yaml` rather than forking it, so the eight applications under observation are the same eight containers the daily loop runs. Nothing in the delivery plan depends on anything here; if something in this file turns out to be load-bearing it belongs in `24` or `26`.

---

## What surprised me

### 1. A supported resource type is a worse trap than an unsupported one

The trap the ticket set out to demonstrate is real and works exactly as described. `deploy/compose/aws/unsupported-resource.yaml` declares an `AWS::MSK::Cluster`; the stack reaches `CREATE_COMPLETE`, and `aws kafka list-clusters` then returns nothing at all. Asserting on stack status would have passed against a broker that does not exist. That is why the broker is deliberately not described in CloudFormation, and why every template is asserted by describing the resources it created.

**The sharper version was not expected.** `AWS::S3::Bucket` is a resource type the emulator *does* implement, and it still discards properties without a word:

| Property | Outcome |
|---|---|
| `BucketEncryption` | applied — but metadata only; no bytes are encrypted at rest here |
| `LifecycleConfiguration` | **silently dropped**; `get-bucket-lifecycle-configuration` returns `NoSuchLifecycleConfiguration` |
| `PublicAccessBlockConfiguration` | **silently dropped**; `get-public-access-block` finds nothing |

The resource exists. `describe-stack-resources` reports `CREATE_COMPLETE` for it. `head-bucket` succeeds. Every assertion at the level of *the resource* passes, and two of the three properties the template asked for are not there.

So "assert by describing the resources, never the stack" is not enough on its own. **Assert on the property, not on the resource.** `24` should describe each property it depends on, and `provision.sh` here is written that way — with the two known gaps reported as gaps, and written so that they fail loudly if the emulator ever starts implementing them, because a note that has quietly stopped being true is worse than no note.

The research note had predicted lifecycle rules would be *stored and never executed*. They are not stored either. That difference matters for ticket `23`: nothing about the Retention Window can be demonstrated here at all, and the sweep owned by `scheduler` is the only thing that can be tested — which is what ADR-0006 already says.

### 2. IAM is created but never consulted

`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED` defaults to `false`, and the sandbox leaves it there. The role is created, the inline policy is attached, and `list-role-policies` confirms both — while every API call succeeds regardless of what that policy says. A green run proves the role **exists**, never that it **grants**. Worth knowing before `27` goes near IRSA.

### 3. Measuring the system costs a measurable amount of the system

Eight nodes scraped every five seconds: **~25 ms per scrape**, **2,359 samples per node**, **18,872 samples per collection** — for an idle system doing nothing. 624 of those series are `erlang_vm_process_message_queue_length`, one per named process per node.

That is roughly half a percent of a core per node spent describing itself, and it shows up in `docker stats` as several percent because a one-second sampling window either catches a scrape or does not. Nobody was harmed here, but the shape is worth carrying forward: the per-process mailbox series is the high-cardinality one, and if a future slice registers many named processes it will grow with them. The aggregate `erlang_vm_process_message_queue_length_max` is the panel worth watching; the per-process breakdown is the one worth capping.

### 4. A load generator is usually its own bottleneck

The first version forked a `curl` per request. It drove context switches on the gateway from nothing to ~10,000/s, moved memory a few megabytes, and left run-queue depth and mailbox length flat at zero — which reads exactly like "the system is fine under load" and was in fact "the loop cannot generate load".

Handing `curl` a long list of URLs so that one connection carries five hundred requests changed the picture completely:

| | idle | under load |
|---|---|---|
| gateway memory | 79 MB | 93 MB |
| run-queue depth (max) | 0 | 23 |
| largest mailbox | 0 | 219 |
| context switches | ~0/s | ~34,000/s |
| gateway CPU | 0.1% | 808% |

All three panels the ticket asks for move visibly. The lesson generalises to `16`: a load test that shows nothing has two possible explanations, and the boring one should be eliminated first.

### 5. Run-queue depth aliases badly against a five-second scrape

Under sustained load the run-queue gauge alternated between 0 and 23 on consecutive scrapes. It is an instantaneous reading of something that empties in microseconds, so a scrape catches a queue or it does not, and the graph is a sawtooth rather than a level. It is still the right signal — sustained non-zero readings mean CPU-bound — but a single zero proves nothing, and no alert should ever be written against one sample of it.

### 6. floci is a LocalStack drop-in in more than spirit

Its health endpoint is `/_localstack/health` and its data directory is `/var/lib/localstack`. Pinned to `1.7.0` deliberately: the project merges around fifteen times a day and its own README pins a version older than its current release, so `latest` would mean learning whatever it happened to be that morning.

---

## The privileges this needs, which is a posture decision

floci mounts the host's Docker socket and runs as root, because it starts real containers for its Docker-backed services.

Anything that can reach that socket can start a privileged container on the host, and a privileged container is root on the host. That is not a footnote and it is not mitigated by anything in this file. It is accepted here because this file describes a laptop, it is the reason no delivery ticket may depend on the sandbox, and it is the reason the emulator is not reachable from anywhere but localhost.

**The BEAM cluster is never run on the emulator.** See ADR-0011. Nothing here starts EKS, and no k3s container is involved.

## What is deliberately not here

- **No funnel panels.** Player counts per Status, completion rate and promo uptake have no source until `09`, and a dashboard showing invented data is worse than no dashboard. That work is `17`.
- **No tracing.** The gateway already produces one span per request and its logs already carry `trace_id` and `span_id` beside the correlation id, so the join exists — but nothing exports the spans yet. Adding an OTLP collector needs `opentelemetry_exporter` and its gRPC stack, and it was left out of this pass on purpose. It is the obvious next slice of this ticket.
- **Testcontainers is untouched.** The emulator is not a test seam and does not become one. `rebar3 ct` neither knows nor cares that any of this exists.

## Footprint

The sandbox roughly doubles what the daily loop costs on its own — see `FOOTPRINT.md` for both numbers, measured rather than estimated.
