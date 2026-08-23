# The compose loop

Every application, Postgres and Kafka, on one command. This is the daily loop, and the environment every later deployment ticket is compared against.

## Running it without Docker

One node, all eight applications, in a shell:

```sh
./rebar3 shell
```

The gateway is on `localhost:8080` and the metrics port on `localhost:9091`. No cluster, no Postgres and no Kafka — it is a cluster of one, which is what `config/shell.sys.config` describes. Everything below needs Docker instead.

## Prerequisites

Docker, and nothing else. No Erlang, no rebar3, no AWS account, no `.env` file, and nothing to edit — a clean clone works as it stands, on Apple Silicon and on Intel alike.

## Up and down

```sh
docker compose -f deploy/compose/compose.yaml up --build -d     # up
docker compose -f deploy/compose/compose.yaml down -v           # down, volumes included
```

Then, from the host:

```sh
curl localhost:8080/health
{"status":"ok","version":"0.1.0"}
```

The first `up` builds the image and takes a few minutes; later ones reuse the cached dependency and build trees and take seconds. `down` without `-v` keeps the Postgres and Kafka volumes; with `-v` the next `up` starts from nothing.

## What is running

Ten containers. Postgres, one Kafka broker, and each of the eight applications as its own container, each running its own release:

| | Reachable from the host | Reachable inside the stack |
|---|---|---|
| gateway | `localhost:8080` | `enrollment_gateway:8080` |
| metrics (every node) | not published | `<service>:9091/metrics` |
| Postgres | `localhost:55432` | `postgres:5432` |
| Kafka | `localhost:29092` | `kafka:9092` |

The metrics port is deliberately unpublished. Every node serves `/metrics` on it, including the seven that answer no external traffic, because mailbox length, run-queue depth and memory are properties of a node — but metrics reveal traffic shape and internal process names, so nothing outside the stack network reaches it.

Postgres is published on 55432 rather than 5432 because 5432 is a port developers already have something on. Kafka advertises two listeners for the same reason a local Kafka is usually broken: a client is told the broker's real address and reconnects to it, and the right address differs depending on which side of the Docker network the client is on.

Each application is a separate container so that a crash is observably a crash of one application — the container that dies is the one that failed. They form one BEAM cluster: every application container answers to the network alias `enrollment.cluster.local`, so resolving that name returns one address per node, which is exactly what node discovery asks for. A headless Service in Kubernetes has the same shape; see `docs/adr/0012`.

## Checking it

```sh
deploy/compose/verify.sh
```

Four checks: the gateway answers from the host, every node sees the other seven, a process registered on one node is found by pid from another, and Postgres and Kafka accept connections.

To look at a running node:

```sh
docker compose -f deploy/compose/compose.yaml exec enrollment_gateway enrollment-ctl remote_console
docker compose -f deploy/compose/compose.yaml exec player_store enrollment-ctl eval 'nodes().'
```

Use `enrollment-ctl` rather than the release's own start script. The start script regenerates `vm.args` from the environment on every invocation, and a `docker exec` does not inherit the address the entrypoint worked out at boot; running it directly rewrites `vm.args` with an empty node name and then reports that the node is not running.

## Configuration and secrets

Nothing is baked into the image. `config/sys.config.src` and `config/vm.args.src` are substituted from the environment by the release start script at boot, and `deploy/compose/entrypoint.sh` supplies a default for every variable they name — with one exception. `ERLANG_COOKIE` has no default anywhere: it is the shared secret that authorises one node to run arbitrary code on every other, and a container without it refuses to start rather than inheriting a shipped credential.

The cookie and the database password in `compose.yaml` are local development values, chosen so a clean clone needs no editing. They are the reason this file describes a laptop and nothing else.

`enrollment_cluster_config_tests` asserts that every variable the two `.src` files name is supplied by the entrypoint, and that the cookie is not — so adding configuration without supplying it fails the build rather than a container.

## Footprint

Measured, not estimated:

```sh
deploy/compose/measure-footprint.sh
```

The numbers from a real run are in `FOOTPRINT.md`, alongside what they mean for Docker Desktop's default memory allocation.

## What this stack does not do yet

- **No sign-in.** Ticket `19` asks for a developer to complete a sign-in against the gateway; Google OIDC arrives with `03`, and the gateway currently answers `/health` and `/metrics` only.
- **Nothing connects to Postgres or Kafka at boot.** Both are up, healthy and reachable, and every container is given `DATABASE_HOST`, `DATABASE_NAME`, `DATABASE_USERNAME` and `DATABASE_PASSWORD`; slice `03` is the first to open a connection with them. The password has no default anywhere, exactly like the distribution cookie.
- **No Player processes.** The cluster registry that locates them is here and proven; the `gen_statem` it will hold arrives with `04`.
- **No tracing.** The gateway produces one span per request and its logs carry `trace_id` beside the correlation id, but nothing exports the spans yet.

## The platform sandbox

Prometheus, Grafana and an AWS emulator extend this stack rather than forking it:

```sh
docker compose -f deploy/compose/compose.yaml -f deploy/compose/sandbox.yaml up -d
```

Grafana is on <http://localhost:3000> and opens on a live BEAM runtime dashboard. What that exercise taught, including two traps worth knowing before writing any infrastructure code, is in `SANDBOX.md`.
