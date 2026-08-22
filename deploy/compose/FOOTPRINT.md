# What the local stack costs

Measured with `deploy/compose/measure-footprint.sh` against an idle stack, not estimated from what each component publishes about itself. The published footprint of any single component is not the number that matters here: Postgres alone is 21 MiB, and the question a developer is actually asking is whether ten containers together fit in the memory Docker Desktop has been given.

## Measured

Idle, all ten containers up, no traffic. Two samples thirty seconds apart, the second reported here.

| Container | Resident memory | CPU idle |
|---|---|---|
| kafka | 304 MiB | 3.5% |
| enrollment_orchestrator | 109 MiB | ~0% |
| scheduler | 108 MiB | ~0% |
| enrollment_gateway | 107 MiB | ~0% |
| player_store | 107 MiB | ~0% |
| notification_service | 107 MiB | ~0% |
| promo_service | 106 MiB | ~0% |
| country_rules | 105 MiB | ~0% |
| kyc_service | 104 MiB | ~0% |
| postgres | 21 MiB | ~0% |
| **Total** | **≈1.2 GiB** | |

The image is 498 MB on disk, and all ten application containers share it.

## With the platform sandbox

`sandbox.yaml` adds Prometheus, Grafana and the AWS emulator to the same stack. Same method, idle, thirteen containers:

| Container | Resident memory |
|---|---|
| kafka | 524 MiB |
| enrollment_gateway | 156 MiB |
| notification_service | 121 MiB |
| kyc_service | 121 MiB |
| enrollment_orchestrator | 114 MiB |
| scheduler | 112 MiB |
| promo_service | 112 MiB |
| country_rules | 111 MiB |
| player_store | 110 MiB |
| grafana | 87 MiB |
| prometheus | 79 MiB |
| floci | 31 MiB |
| postgres | 22 MiB |
| **Total** | **≈1.7 GiB** |

Two things moved that are worth naming. Kafka's JVM settled at 524 MiB against the 304 MiB it showed shortly after boot — it grows into its capped heap over time, so the earlier figure was a young process rather than a smaller one. And the BEAM nodes sit 5–50 MiB above their 19-only figures because this sample was taken after the load generator had run: the runtime does not hand allocated memory straight back, and a node that has been busy stays larger than one that never was.

floci at 31 MiB is close to its published ~13 MiB idle claim and is the cheapest thing in the stack — which is exactly the trap the ticket warns about, since that number describes the emulator process and not the k3s node, broker and Postgres it would start if anything asked it to. Nothing here asks it to.

## What this means

**Allow 2 GiB for the daily loop, 2.5 GiB with the sandbox, and give Docker Desktop at least 4 GiB.** The measured figures are idle floors with empty topics and an empty database; Kafka's heap is capped at 512 MiB in `compose.yaml` and it reaches it, and each BEAM node grows with the Players it is holding. Docker Desktop's default allocation is comfortable for both today. Re-measure — do not re-reason — when tracing is added to the sandbox, which brings a collector and a trace store with it.

**Every BEAM node costs about the same 105 MiB, whatever it runs.** `country_rules` starts one supervisor and nothing else and still costs what the gateway costs. That figure is the runtime, the release's loaded modules and the process registry, not the application — which is why splitting into eight containers costs roughly 800 MiB where co-locating all eight on one node would cost roughly 110 MiB. The split buys observable per-application failure, and this is its price.

**Kafka is the single largest component and the slowest to start.** It is also the only JVM here. If the stack is ever trimmed for a constrained machine, this is where the memory is.

## Where it was measured

Docker Engine 29.7.2 on macOS, `linux/amd64`, with 7.75 GiB and 16 CPUs available to the daemon.

**This was not measured on Apple Silicon**, because the machine available was Intel. Every base image the stack uses — `erlang:29-alpine`, `postgres:17-alpine`, `apache/kafka:4.1.0` — publishes a `linux/arm64` manifest, which is what makes a clean clone build and run there without emulation, but the numbers above are from `linux/amd64` and should be re-taken on an arm64 machine before being quoted as that platform's.
