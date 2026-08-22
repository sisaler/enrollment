# floci as a local AWS deployment target for Project Onboard

**Research note — 2026-08-22.**
Subject: [`floci-io/floci`](https://github.com/floci-io/floci). All repository citations are against
commit `a2389e7733249102c9736cfb3698cf409f41bc4b` (2026-08-22), the tip of `main` at the time of
writing. Repository file paths below are relative to that repo unless prefixed with `enrollment:`.

Scope: floci is evaluated **only as a deployment-level concern** — a way to run an AWS-shaped
deployment of this system locally, in containers, instead of paying for and learning on real AWS.
The Common Test + Testcontainers integration suite described in `enrollment:spec.md` is **not** in
scope and is not proposed for change. floci is not a test seam here.

---

## Verdict

**Yes, with significant caveats — and not for the reason you might expect.**

floci is real, MIT-licensed, and startlingly active: 21k stars, 1,314 merged PRs, ~200 commits in
the last two weeks, release `1.7.0` on 2026-08-18. It is not vapourware and it is not a toy. Its
EKS support starts a genuine **k3s container with a live Kubernetes API server**, its MSK support
starts a genuine Kafka-protocol broker (Redpanda), and its RDS support starts a genuine
`postgres:16-alpine`. Those are not mocks.

But the shape of the win is narrower than "run Project Onboard on local AWS":

- **Where it earns its place:** learning and exercising the *AWS control plane* — CloudFormation
  templates that actually provision resources, IAM roles, Secrets Manager, SSM Parameter Store,
  IRSA trust policies with real OIDC and real `sts:AssumeRoleWithWebIdentity` validation. That is
  transferable AWS knowledge, obtained for the price of a Docker daemon.
- **Where it does not:** as a fidelity-bearing runtime for a BEAM cluster. floci's EKS is a
  **single-node k3s** — managed node groups are metadata only, no containers are started for them
  ([`EksService.java:212`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksService.java)).
  Every multi-AZ, multi-node, partition, drain and topology property that this system's PRD and
  spec care about (`enrollment:prd.md:153`, `enrollment:spec.md:290`) is structurally
  unobservable there.
- **The concrete blocker for question 4:** `libcluster`'s Kubernetes strategy + `syn` should form a
  cluster inside floci's k3s, because it is a conformant Kubernetes API server. But floci's
  *data services* (MSK, RDS) live on the **Docker network**, not inside the k3s pod network, and
  floci has engineered no DNS bridge between the two. The MSK broker advertises itself as
  `floci-msk-<name>:9092`
  ([`RedpandaManager.java:90`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/RedpandaManager.java)) —
  a Docker-embedded-DNS name that pods resolving through CoreDNS have no route to by default.
  `brod` would connect to a bootstrap address, receive that name in the Metadata response, and fail
  to reconnect. This is fixable (ExternalName Service, Endpoints, CoreDNS `hosts` entry), but it is
  plumbing you own, not plumbing floci provides.

**Recommendation.** Adopt floci for the *IaC and control-plane learning track* — write
CloudFormation, provision RDS/Secrets/SSM/IAM against it, drive it with the AWS CLI. Do **not**
adopt it as the everyday local runtime for the BEAM cluster; docker-compose (for the loop) and
`kind`/`k3d` (for anything genuinely Kubernetes-shaped, including multi-node libcluster behaviour)
are simpler and more faithful for that. Keep Testcontainers exactly where it is.

---

## Learning-target scorecard

| Service | floci support | Fidelity vs. real AWS | Good enough to learn from? |
|---|---|---|---|
| **CloudFormation** | Real CFN templates, real provisioning of ~25 services' resource types, nested stacks, change sets, StackSets, SAM transform, CDK output | **High for what it covers.** Unsupported resource types are silently accepted and given a stub ARN, reaching `CREATE_COMPLETE` with nothing created. `ValidateTemplate` is a no-op stub. Stack policies not enforced. **No `AWS::MSK::Cluster` provisioner at all.** | **Yes — this is the strongest reason to adopt floci.** You write real, transferable CloudFormation. Just never trust a green stack as proof the template is right. |
| **MSK** | One Redpanda container per cluster, Kafka wire protocol on 9092, MSK control plane (Create/Describe/Delete cluster, GetBootstrapBrokers, configurations + revisions) | **Kafka: good. MSK: thin.** Redpanda, not Apache Kafka. Always **one broker** regardless of `numberOfBrokerNodes`. **Zero SASL/SCRAM, TLS or IAM auth code in the MSK service** — plaintext 9092 only. No `bootstrap-brokers-tls` / `-sasl-iam` endpoints. | **Partially.** You learn the MSK *control plane* and the "get bootstrap brokers, then use a Kafka client" shape. You learn **nothing** about MSK's auth model, which is the part `brod` config actually differs on. Your Testcontainers suite already runs real Kafka and is *more* faithful. |
| **S3** | Broad and genuinely deep: presigned GET/PUT, multipart, versioning, object lock, tagging, lifecycle *storage*, SSE headers, event notifications that really dispatch to SQS/SNS/Lambda/EventBridge | **Mixed, and the gaps land exactly on your regulated-data requirements.** Presigned URLs are **not signature-verified by default**. SSE is metadata only — **no bytes are encrypted at rest**. Lifecycle rules are stored as XML and **never executed**. Bucket policies are stored, not evaluated. | **Yes for the mechanics, no for the compliance story.** Presigned-PUT upload flow, multipart, and ObjectCreated → SQS all work well enough to build and learn against. Encryption-at-rest and retention expiry (ticket 14) cannot be demonstrated on floci at all. |

---

## 1. What floci actually is

**In its own words.** "Floci is a free, open-source local AWS emulator for development, testing, and
CI." ([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). Its stated positioning
is as a replacement for LocalStack Community: "LocalStack's community edition sunset in March 2026,
requiring auth tokens and freezing security updates. Floci is the no-strings-attached alternative."
(same file). *Note: that claim about LocalStack is floci's own framing of a competitor; it is
sourced to a LocalStack blog post that I did not independently verify.*

Its own agent-facing contributor doc is blunter and more useful: "Floci is a Java-based local AWS
emulator built on Quarkus. Its goal is full AWS SDK and AWS CLI compatibility through real AWS wire
protocols, not convenience APIs or simplified abstractions."
([`AGENTS.md`](https://github.com/floci-io/floci/blob/main/AGENTS.md)). The first principles listed
there — "Do not introduce custom endpoint shapes", "Do not change request or response formats for
convenience" — are the right instincts for a project whose value is fidelity.

**Maturity.** The repository was created **2026-02-18** and the latest release is **1.7.0**
(2026-08-18) — roughly six months old
([GitHub API `/repos/floci-io/floci`](https://api.github.com/repos/floci-io/floci),
[`/releases`](https://api.github.com/repos/floci-io/floci/releases)). Versioning is driven by
semantic-release from Conventional Commits
([`CHANGELOG.md`](https://github.com/floci-io/floci/blob/main/CHANGELOG.md)). Nothing in the README
or docs labels it alpha, beta, or experimental.

**Activity.** Extremely high. 21,000 stars, 2,200 forks, **1,314 merged pull requests**, 926 issues
filed of which **114 open** (GitHub search API, 2026-08-22). The most recent 200 commits span
2026-08-09 to 2026-08-22 — about fifteen merged changes a day, a mix of `feat(...)` and `fix(...)`
across dozens of services. Release cadence is roughly fortnightly for minors with patch releases in
between.

The flip side of that velocity: the README's own pinned-version example still says `1.5.11` while
the current release is `1.7.0`. Documentation lags the code. Pin a version.

**Licence.** MIT, "Copyright (c) 2025 Hector Ventura"
([`LICENSE`](https://github.com/floci-io/floci/blob/main/LICENSE)). No feature gates, no auth token,
no commercial tier for functionality — the project is funded by GitHub Sponsors
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)).

**Self-testing.** floci runs 2,506 automated compatibility tests across the Java, Node, Python, Go
and CLI SDKs plus Terraform, OpenTofu and CDK
([`compatibility-tests/`](https://github.com/floci-io/floci/tree/main/compatibility-tests)). Worth
noting what those *don't* cover: grepping the Terraform, OpenTofu and CDK suites finds **no
`aws_eks_cluster`, `aws_msk_cluster` or `aws_ecs_*` resources** — the IaC compatibility guarantee
does not extend to the three container-backed services this evaluation cares about most.

---

## 2. Which AWS services it stands up, and at what fidelity

floci claims 72 services ([`docs/index.md`](https://github.com/floci-io/floci/blob/main/docs/index.md)).
The distinction that matters is **emulated API surface** (Java code answering AWS wire protocol from
an in-process store) versus **real thing in a container**. floci is explicit about which is which
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md), "Real Docker Integration").

For the services named in this project's PRD:

### EKS / Kubernetes-shaped compute — **real container, single node**

Real mode (the default) starts **one `rancher/k3s` container per cluster**, privileged, with a live
Kubernetes API server bound on a host port from `6500–6599`
([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)). The
launch args are `server --disable=traefik --tls-san=localhost`
([`EksClusterManager.java:268`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksClusterManager.java)) —
so flannel CNI, kube-proxy and CoreDNS are all present and enabled by default. `--flannel-backend=none
--disable-network-policy --disable-kube-proxy` is available behind `disableCni` for bring-your-own-CNI
work (same file, issue [#1793](https://github.com/floci-io/floci/issues/1793)).

`aws eks update-kubeconfig` then `kubectl get nodes` works end to end. `aws eks get-token` bearer
tokens are validated by a **TokenReview webhook** floci wires into the k3s API server, which maps
the token to `system:masters`, bound to `cluster-admin`
([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)).

**Managed node groups are metadata only.** `CreateNodegroup` writes a `Nodegroup` record into a JSON
storage backend and starts nothing
([`EksService.java:212`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksService.java);
the doc says "Create node group **metadata** for a cluster"). Fargate profiles likewise. The cluster
is therefore permanently one node.

**IRSA is unusually good.** Every cluster gets an RSA-2048 signing keypair and an AWS-shaped issuer
URL; `sts:AssumeRoleWithWebIdentity` genuinely validates the RS256 signature, `iss`, `aud`,
`exp`/`nbf` with 60s skew, and the role's trust policy `Principal.Federated` and `Condition` block
([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)). This is
the single highest-fidelity thing in floci's EKS support and the best learning value there.

Not implemented, per floci's own list (same file): `UpdateClusterConfig`, `UpdateClusterVersion`,
add-ons, identity provider configs, **access entries and policies**, encryption config.

### ECS — real containers, control plane in-process

`ECS` starts real containers from user-specified task images: "Clusters, task definitions, tasks,
services, capacity providers, task sets"
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). `awsvpc` network mode is
accepted in the API surface
([`docs/services/ecs.md`](https://github.com/floci-io/floci/blob/main/docs/services/ecs.md)) but the
docs do not claim ENI-per-task semantics. Cloud Map integration exists at the API level
(`ListServicesByNamespace`, same file).

### MSK / Kafka — real broker, one of them

Redpanda, one container per cluster. See §9 for the detail that matters for `brod`.

### RDS / Postgres — real engine, real proxy

Real `postgres:16-alpine` containers, reached through a **TCP proxy that runs inside the floci
container** on ports `7001–7099`
([`docs/services/rds.md`](https://github.com/floci-io/floci/blob/main/docs/services/rds.md),
[`docs/configuration/ports.md`](https://github.com/floci-io/floci/blob/main/docs/configuration/ports.md)).
IAM database authentication is supported. `MultiAZ` is parsed from the request, stored on the model
and echoed back in `DescribeDBInstances`
([`RdsQueryHandler.java:139,1221`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/rds/RdsQueryHandler.java)) —
but one container is started either way. No standby, no failover, no read replicas.

DB proxies carry an explicit warning in floci's own docs: endpoint routing for multiple proxies on
the same engine port is not implemented, "for DB proxy provisioning workflows until a dedicated
endpoint-routing design is implemented"
([`docs/services/rds.md`](https://github.com/floci-io/floci/blob/main/docs/services/rds.md)).

### ALB / networking — control plane only, mostly

ELBv2 is **in-process**. "The control plane is AWS SDK / CLI / Terraform compatible, and HTTP
listeners can forward to registered instance targets using the target's reachable local address."
([`docs/services/elb.md`](https://github.com/floci-io/floci/blob/main/docs/services/elb.md)). Target
health is "health records maintained by Floci", not measured. Real ALB behaviours — idle timeouts,
header rewriting, connection draining, slow-start, cross-zone balancing — are not modelled.

VPC/subnet/security-group resources exist as EC2 metadata, but "Security group rules are not
enforced as a firewall (Docker bridge networking handles routing)"
([`docs/services/ec2.md:596`](https://github.com/floci-io/floci/blob/main/docs/services/ec2.md)).

### Secrets Manager / SSM Parameter Store — in-process, good coverage

Secrets Manager: create/get/put/update/describe/list/delete with recovery window, restore,
rotation (via Lambda), versions, resource policies, tags, `GetRandomPassword`, `BatchGetSecretValue`
([`docs/services/secrets-manager.md`](https://github.com/floci-io/floci/blob/main/docs/services/secrets-manager.md)).
SSM: Parameter Store with version history, labels, `SecureString`, tagging, plus Run Command
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). Both are covered by the
Terraform compatibility suite (`aws_secretsmanager_secret`, `aws_ssm_parameter` in
[`compatibility-tests/compat-terraform/main.tf`](https://github.com/floci-io/floci/blob/main/compatibility-tests/compat-terraform/main.tf)).
These are the least surprising services in floci and fine to learn against.

### IAM — **not enforced by default**

`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED` defaults to **`false`**
([`docs/configuration/environment-variables.md:223`](https://github.com/floci-io/floci/blob/main/docs/configuration/environment-variables.md)).
With it off, every API call succeeds regardless of policy. With it on, "the policy evaluator [runs]
as a JAX-RS request filter [and] every inbound request is then evaluated against the identity-based
policies of the calling IAM user or assumed role"
([`docs/services/iam.md:269`](https://github.com/floci-io/floci/blob/main/docs/services/iam.md)) —
but only identity-based policies. Explicitly *not* evaluated even then: KMS grants
([`docs/services/kms.md:53`](https://github.com/floci-io/floci/blob/main/docs/services/kms.md)),
ECR repository policies
([`docs/services/ecr.md:185`](https://github.com/floci-io/floci/blob/main/docs/services/ecr.md)),
OpenSearch access policies, S3 bucket policies, SQS queue policies (CloudFormation doc marks both
"accepted; policy not enforced"). Seeded managed policies "use a permissive wildcard document since
Floci does not enforce IAM policy evaluation by default"
([`docs/services/iam.md:249`](https://github.com/floci-io/floci/blob/main/docs/services/iam.md)).

---

## 3. How a workload is described to it

**There is no floci manifest format.** This is the single most important structural fact about the
tool, and it is good news.

floci is a server that speaks AWS wire protocols on `http://localhost:4566`. You describe your
workload the way you would describe it to AWS — AWS CLI, an AWS SDK, Terraform, OpenTofu, CDK, or
CloudFormation — and point the endpoint at floci
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). Nothing you write is
floci-specific. See §8 for the CloudFormation detail.

**What floci itself is configured with:**

- Environment variables prefixed `FLOCI_`, or an `application.yml`
  ([`docs/configuration/advanced/application-yml.md`](https://github.com/floci-io/floci/blob/main/docs/configuration/advanced/application-yml.md)).
- A `docker-compose.yml` service block — the minimum is four lines
  ([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)).
- Optionally the CLI's YAML profiles at `~/.floci/profiles/<name>.yaml`
  ([`floci-cli README`](https://github.com/floci-io/floci-cli/blob/main/README.md)).

**CLI surface** ([`floci-cli README`](https://github.com/floci-io/floci-cli/blob/main/README.md)):
`floci start | stop | restart | status | logs | wait | version | services | doctor | env`, plus
`floci snapshot save/load/list/delete` and `floci config show/validate/profile/default-product`.
`eval $(floci env)` exports `AWS_ENDPOINT_URL`, region and dummy credentials. The CLI also fronts
GCP (`floci gcp`, port 4588), Azure (`floci az`, 4577) and OCI (`floci oci`, 4599) emulators — worth
knowing the project's ambitions are wider than AWS.

**LocalStack drop-in behaviour.** Init scripts mounted at `/etc/localstack/init/` run unchanged,
`/_localstack/init` and `/_localstack/health` are served, LocalStack env vars are auto-translated,
and the log ends with a LocalStack-style `Ready.` line so Testcontainers' `LocalStackContainer`
default wait strategy works
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)).

---

## 4. Networking, service discovery, and whether libcluster + syn can form a cluster

This is the highest-value question, so it gets the most detail — including an explicit line between
what the primary sources establish and what I am inferring.

### 4.1 What the primary sources establish

1. floci's EKS real mode runs **a conformant single-node Kubernetes**: k3s with flannel CNI,
   kube-proxy and CoreDNS enabled (only `--disable=traefik` by default)
   ([`EksClusterManager.java:268`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksClusterManager.java)).
   Pods therefore get real pod IPs on a real pod network, real ServiceAccounts, real Services and
   real cluster DNS.
2. The k3s container joins a Docker network: `FLOCI_SERVICES_EKS_DOCKER_NETWORK`, falling back to
   the global `FLOCI_SERVICES_DOCKER_NETWORK`, falling back to auto-detecting floci's own network
   ([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)).
3. floci's Docker-backed data services also join that Docker network — MSK
   ([`RedpandaManager.java:105`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/RedpandaManager.java)),
   RDS, ElastiCache, ECR.
4. When floci itself runs in a container, the MSK broker is started with
   `--advertise-kafka-addr floci-msk-<name>:9092`, described in a comment as "Sibling containers on
   the docker network resolve the broker via its container name through Docker's embedded DNS."
   ([`RedpandaManager.java:88-91`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/RedpandaManager.java)).
5. floci solved in-cluster image pulls **at the node level, not the pod level**: it injects
   `/etc/rancher/k3s/registries.yaml` into the k3s container so *containerd* mirrors ECR hostnames
   to `http://floci-ecr-registry:5000`
   ([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)).
   containerd resolves through the k3s container's own `/etc/resolv.conf`, i.e. Docker's embedded
   DNS. Pods do not.
6. floci's Lambda-on-Kubernetes executor — the only other place floci talks about pod networking —
   requires an **explicit, routable address** for pods to reach floci
   (`FLOCI_SERVICES_LAMBDA_KUBERNETES_FLOCI_ADDRESS`, "for example your machine's LAN IP for a
   `kind` cluster"), and warns "Prefer an IP for [it]. With a bare hostname, S3 SDKs inside
   functions may use virtual-hosted-style addressing (`bucket.<hostname>`), and **nothing in the
   cluster resolves those subdomains**."
   ([`docs/services/lambda.md`](https://github.com/floci-io/floci/blob/main/docs/services/lambda.md)).

### 4.2 What follows for a BEAM cluster

**`libcluster` + `syn` should work — inside the cluster.** The `Kubernetes` strategy lists pods via
the Kubernetes API using the pod's projected ServiceAccount token and the in-cluster
`KUBERNETES_SERVICE_HOST`/`_PORT` environment; `Kubernetes.DNS` and `Kubernetes.DNSSRV` use headless
Service records from CoreDNS. k3s provides all of those. Erlang distribution (epmd on 4369 plus the
distribution port) between pods on the flannel pod network is ordinary pod-to-pod TCP. `syn` then
rides on top of the formed distribution mesh and needs nothing from Kubernetes.

*This is an inference, not a cited claim.* Nothing in floci's repository, docs or issue tracker
mentions Erlang, BEAM, libcluster or distribution. No one has demonstrated this. It should be
spiked before it is relied on.

**Two things it will not prove.** Because the cluster is one node:

- Every pod lands on the same kubelet. Cross-node scheduling, topology spread constraints, pod
  anti-affinity, node drain during a rolling deploy, and node loss are all unobservable — and
  "Rolling deploys drain in-flight enrollments rather than dropping them"
  (`enrollment:spec.md:290`) is only partially exercised by a same-node pod rollout.
- The multi-node partition test that `enrollment:spec.md` calls "the one that matters most" cannot
  be run more meaningfully here than it can under Testcontainers or plain compose. floci adds
  nothing to it.

**The real blocker: pods cannot reach floci's data services by name.** A pod's DNS goes to CoreDNS,
whose default k3s Corefile forwards to the node's upstream resolver. On a Docker user-defined
network that resolver is `127.0.0.11`, which inside a pod's network namespace is the pod's own
loopback, not Docker's embedded resolver. So `floci-msk-<name>` — the address the broker advertises
in every Kafka Metadata response — does not resolve from a pod. `brod` would connect to whatever
bootstrap you configured, receive `floci-msk-<name>:9092` as the broker's advertised address, and
fail on the reconnect. The same applies to reaching floci's RDS proxy (which listens on
`localhost:7001+` *inside the floci container*) and to `http://localhost:4566` for the AWS API.

*The mechanism above is inference.* What the primary sources establish is narrower but points the
same way: floci solved node-level name resolution with an explicit containerd mirror, and solved
pod→floci reachability in its Lambda executor with an explicit IP setting and a warning that
"nothing in the cluster resolves those subdomains". Neither is a general pod-level DNS bridge, and
floci's docs never claim one exists.

**Mitigations if you go this route** (all yours to build, none provided by floci):
create an `ExternalName` Service, or a headless Service with a manually-managed `Endpoints` object
pointing at the container IP, or a CoreDNS `hosts` plugin block, for each floci-side hostname the
app must reach — including the exact name Redpanda advertises. Or set
`FLOCI_SERVICES_EKS_ENDPOINT_MODE=network` and work entirely in container-DNS terms.

### 4.3 The fork in the road

| | **Path A — BEAM inside floci's EKS k3s** | **Path B — BEAM as containers on floci's Docker network** |
|---|---|---|
| libcluster strategy | `Kubernetes` (production strategy — the one you want to exercise) | Must switch to `Gossip`, `Epmd` or a DNS strategy — **not** the production path |
| Reaching MSK / RDS / S3 | Needs DNS plumbing you build (see above) | Trivial — Docker embedded DNS resolves `floci-msk-*`, `floci` |
| Multi-node | No (single k3s node) | Yes — trivially, N app containers |
| Fidelity to `enrollment:prd.md:153` | Kubernetes-shaped, single-AZ | Not Kubernetes-shaped at all |

Neither path gives you what the PRD describes. Path A is the better learning vehicle for the
Kubernetes discovery path; Path B is the better everyday loop. `kind` or `k3d` with a multi-node
config gives you Path A's benefits *plus* multi-node, without floci in the picture at all.

---

## 5. Comparison to the alternatives

| Tool | What it does better than floci here | Where floci wins |
|---|---|---|
| **plain docker-compose** | Simplest possible local loop. Postgres, Kafka, N app containers, one flat network, Docker DNS resolves everything. No AWS shape and no need for one. Zero new concepts. | No AWS control plane at all — you learn nothing transferable about CloudFormation, IAM, IRSA or Secrets Manager. |
| **kind / k3d** | Genuinely multi-node Kubernetes, mature, well-documented, arm64-native, purpose-built for exactly the "does my libcluster+syn cluster form and roll out correctly" question. Multi-node makes drain, anti-affinity and partition behaviour real. | No AWS API surface. You would still hand-roll Postgres/Kafka and there is no `aws eks create-cluster` to learn from, no IRSA. |
| **LocalStack** | The incumbent; far more prior art, blog coverage and battle-testing. Historically the reference implementation of this idea. | Per floci's own comparison table, LocalStack Community lacks API Gateway v2, Cognito, and real-Docker RDS/ElastiCache/MSK/ECS/EC2/EKS entirely, requires an auth token, and has frozen security updates ([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). *That is floci's characterisation of a competitor and I did not independently verify it against LocalStack's own sources.* If true, floci is straightforwardly better for this use case, and it is MIT. |
| **Testcontainers (already in use)** | Per-test isolation, real Postgres and real Apache Kafka, no shared state, already wired into `enrollment:spec.md`'s CI. Strictly higher fidelity for Kafka than floci's Redpanda. | Different job. Testcontainers is a test seam; floci is a deployment target. They do not compete, and this evaluation does not propose changing the test seam. |

**Where floci genuinely earns its place:** you want to learn AWS — CloudFormation, IAM, IRSA,
Secrets Manager, SSM, presigned S3 — and you do not want an AWS bill or a production-account
accident. Nothing else on this list gives you that. The IRSA implementation in particular (real
OIDC keypair, real `AssumeRoleWithWebIdentity` validation against a real trust policy) is a
teaching aid nothing else here provides locally.

**Where it does not:** as the runtime that makes you confident the BEAM cluster behaves. Use
`kind`/`k3d` for that, or plain compose for the day-to-day loop.

---

## 6. Divergences from real AWS — the failure modes you would be buying

Ordered roughly by how likely each is to let a local run pass while a real deployment fails.

1. **CloudFormation silently accepts unsupported resource types.** "All other resource types are
   accepted without error and assigned a synthetic physical ID (with an `arn:aws:stub:::<logicalId>`
   ARN attribute), so templates with unsupported types still reach `CREATE_COMPLETE` rather than
   failing."
   ([`docs/services/cloudformation.md`](https://github.com/floci-io/floci/blob/main/docs/services/cloudformation.md)).
   There is **no `AWS::MSK::Cluster` provisioner** (verified by grep across `src/main` and `docs/`).
   A template declaring your MSK cluster goes green locally and creates nothing. `ValidateTemplate`
   is also "accepted; returns success without validating (stub)". This is the single biggest
   false-pass risk in the whole tool.
2. **IAM is off by default.** A deployment missing a policy statement works perfectly locally and
   fails on AWS. Turning enforcement on still leaves resource-based policies (S3 bucket, SQS queue,
   KMS grants, ECR repository) unevaluated. See §2.
3. **Single-node EKS with metadata-only node groups.** No multi-AZ, no cross-node scheduling, no
   drain, no node failure. `enrollment:prd.md:153` describes multi-AZ EKS; floci cannot represent it.
4. **MSK: one Redpanda broker, no auth.** RF=1, no ISR, no leader election, no broker failover, no
   SASL/TLS/IAM. See §9 — the `brod` configuration that works on floci is not the one that works on
   real MSK.
5. **RDS `MultiAZ` is a stored boolean.** No standby, no failover, no read replica. Anything you
   assert about failover behaviour locally is fiction. Connections also traverse floci's in-process
   TCP proxy, a hop that does not exist on AWS.
6. **S3 SSE encrypts nothing and lifecycle expires nothing.** See §10. Both land directly on ticket
   `14-erasure-and-data-protection.md`'s acceptance criteria.
7. **Presigned URL signatures are not verified by default.** See §10. A local run cannot demonstrate
   that a tampered or expired-credential URL is rejected.
8. **Security groups are not a firewall.** "Security group rules are not enforced as a firewall
   (Docker bridge networking handles routing)"
   ([`docs/services/ec2.md:596`](https://github.com/floci-io/floci/blob/main/docs/services/ec2.md)).
   A missing ingress rule is invisible locally and an outage on AWS.
9. **EKS authorization is not modelled.** Access entries and policies are on floci's not-implemented
   list, and the token webhook maps *any* valid `aws eks get-token` token to `system:masters`
   ([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)). RBAC
   and `aws-auth` mistakes get a false pass.
10. **IRSA works differently by construction.** "Real EKS has the kubelet project a token into the
    pod. Floci has no kubelet, so a local-dev harness requests one and writes it to the file named
    by `AWS_WEB_IDENTITY_TOKEN_FILE`" via a `POST /_floci/eks/clusters/<name>/oidc-token` endpoint
    that floci itself flags as "Floci plumbing under `_floci/…`, not an AWS API"
    ([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)). The
    *validation* half is faithful; the *token acquisition* half is not, so the pod manifest you test
    locally is not the manifest you deploy.
11. **k3s ≠ EKS at the networking layer.** k3s uses flannel and kine/SQLite; EKS uses etcd and the
    AWS VPC CNI, where pods get VPC IPs subject to per-instance-type ENI limits. Pod IP exhaustion —
    a classic real-EKS incident — cannot occur locally.
12. **ALB is a control plane.** Idle timeouts, header handling, health-check semantics and target
    draining are not modelled ([`docs/services/elb.md`](https://github.com/floci-io/floci/blob/main/docs/services/elb.md)).
13. **Default storage mode is `memory`** — state is lost when the container stops
    ([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). Set
    `FLOCI_STORAGE_MODE=hybrid` or `persistent` or be surprised.
14. **The project is six months old and moving fast.** 114 open issues, ~15 merges a day. EKS alone
    accumulated bug reports for stuck `CREATING` status ([#633](https://github.com/floci-io/floci/issues/633)),
    containers failing to start ([#664](https://github.com/floci-io/floci/issues/664)), state lost on
    restart ([#1136](https://github.com/floci-io/floci/issues/1136)) and unreachable clusters
    ([#1118](https://github.com/floci-io/floci/issues/1118)) between April and June 2026. All closed —
    but the surface is young. Pin a version; expect to hit and report bugs.

---

## 7. Prerequisites and cost of adoption

**To install.** Docker 20.10+ and `docker compose` v2
([`docs/getting-started/installation.md`](https://github.com/floci-io/floci/blob/main/docs/getting-started/installation.md)).
Optionally the CLI: `brew install floci-io/floci/floci`
([`floci-cli README`](https://github.com/floci-io/floci-cli/blob/main/README.md)). That is the whole
list — no Java needed unless building from source (Java 25 + Maven 3.9, or GraalVM/Mandrel for a
native image).

**Apple Silicon / darwin: fine.** floci's images are "published as multi-arch manifests supporting
`linux/amd64` and `linux/arm64`"
([`docs/configuration/docker-images.md:59`](https://github.com/floci-io/floci/blob/main/docs/configuration/docker-images.md)),
confirmed on Docker Hub (`floci/floci:latest` → `amd64`, `arm64`; 120 MB). Every backing image this
project would touch also publishes arm64, checked against the Docker Hub registry API:
`rancher/k3s:latest` (amd64/arm/arm64), `redpandadata/redpanda:latest` (amd64/arm64),
`postgres:16-alpine` (arm64 among others). No emulation penalty expected. floci's RDS docs
explicitly address macOS: "Named volumes work correctly on Docker Desktop for macOS. Bind mounts to
paths inside the Floci container are not supported"
([`docs/services/rds.md:287`](https://github.com/floci-io/floci/blob/main/docs/services/rds.md)),
and the k3s manager carries a comment explaining that a named volume is used precisely because
bind-mounting kine's socket onto APFS crashes k3s
([`EksClusterManager.java:104-113`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksClusterManager.java)).
Someone has clearly hit these on a Mac and fixed them.

**Privileges required.** Docker-backed services need the Docker socket mounted and floci running as
root: `-v /var/run/docker.sock:/var/run/docker.sock -u root`
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)). EKS additionally starts
**privileged** containers
([`EksClusterManager.java:122`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/eks/EksClusterManager.java),
and see the "Docker socket required" warning in
[`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md)). That is
a real security posture decision, not a footnote.

**Ports to reserve** ([`docs/configuration/ports.md`](https://github.com/floci-io/floci/blob/main/docs/configuration/ports.md)):
`4566` (all AWS APIs), `5100–5199` (ECR), `6379–6399` (ElastiCache), `6500–6599` (EKS k3s API),
`7001–7099` (RDS proxy), `9200–9299` (Lambda runtime), `9400–9499` (OpenSearch). Only 4566, the
ElastiCache range and the RDS range need compose `ports:` mappings; the rest are bound directly by
their own containers.

**Resource footprint.** floci's own claims are ~24 ms startup, ~13 MiB idle, ~90 MB image
([`README.md`](https://github.com/floci-io/floci/blob/main/README.md); Docker Hub reports 120 MB
compressed for `latest`). Those numbers are for the emulator process alone and are not the number
that matters. A realistic local run of this system is: floci + one k3s container + one Redpanda +
one Postgres + eight application pods. Budget several GB of Docker Desktop VM memory; the default
allocation will not be enough.

**Ongoing cost.** Pin a version and re-read the changelog when bumping — with fifteen merges a day
and documentation that already lags (README pins `1.5.11` against a `1.7.0` release), `latest` is
not a stable target.

---

## 8. CloudFormation in depth — does it speak real IaC?

**Straight answer: yes. floci consumes real CloudFormation templates and there is no bespoke floci
format anywhere in the picture.** This is the strongest argument for adopting floci as a learning
vehicle.

`CreateStack`, `UpdateStack`, `DeleteStack`, change sets (`CreateChangeSet`, `DescribeChangeSet`,
`ExecuteChangeSet`, `ListChangeSets`, `DeleteChangeSet`), `DescribeStackEvents`,
`DescribeStackResources`, `GetTemplate`, `GetTemplateSummary`, `ListExports`, and full StackSets
(create/update/delete, stack instances across accounts and regions, operations)
([`docs/services/cloudformation.md`](https://github.com/floci-io/floci/blob/main/docs/services/cloudformation.md)).

Resource provisioning is real, not recorded: "Each delegates to the backing service and sets a real
physical ID plus the `Ref` / `Fn::GetAtt` attributes used by cross-resource references." (same
file). Covered resource types span S3, SQS, SNS, DynamoDB, Lambda (zip via S3, inline `ZipFile`, and
image; layers, event source mappings, versions, aliases), **IAM** (Role, User, AccessKey, Policy,
ManagedPolicy, InstanceProfile), **SSM Parameter**, KMS, **Secrets Manager** (Secret and
SecretTargetAttachment, which really wires RDS connection fields into the secret), ECR, ECS
(Cluster/TaskDefinition/Service), **EKS (Cluster and Nodegroup)**, **RDS** (DBInstance and DBCluster
start real containers), a broad EC2/VPC set, ELBv2, Auto Scaling, Route 53, API Gateway v1 and v2,
Step Functions, Batch, EventBridge, Kinesis, Firehose, CloudWatch, nested stacks, and Lambda-backed
`Custom::*` resources.

**SAM and CDK both work through this path.** `AWS::Serverless::HttpApi` is expanded via SAM
transform, SAM's `AutoPublishAlias` expands into `Version` + `Alias`, and `CDK::Metadata` is
accepted as a no-op (same file). CDK is in the compatibility suite with 20 tests
([`compatibility-tests/`](https://github.com/floci-io/floci/tree/main/compatibility-tests)).

**Three caveats, all of which matter for learning:**

1. **Unsupported types pass silently.** Anything outside the provisioner list is "accepted without
   error and assigned a synthetic physical ID (with an `arn:aws:stub:::<logicalId>` ARN attribute)",
   reaching `CREATE_COMPLETE`. **`AWS::MSK::Cluster` is on the wrong side of that line** — no MSK
   provisioner exists. If you are learning IaC by writing the stack for this system, the Kafka half
   of it will appear to work and will not exist. Check `DescribeStackResources` for
   `arn:aws:stub:::` prefixes as a habit.
2. **`ValidateTemplate` is a stub** — "Accepted; returns success without validating". Do not treat a
   successful validate as syntax checking.
3. **Stack policies are not enforced** — `SetStackPolicy` is a no-op, `GetStackPolicy` returns empty.

**Verdict: learnable on floci.** Everything you write is a real CloudFormation template that would
run on real AWS. You learn genuine, transferable IaC. The one discipline to build is never trusting
`CREATE_COMPLETE` as proof — verify each resource exists through its own service API.

---

## 9. MSK in depth — and what it means for `brod`

**Is there a real Kafka broker? Yes — but it is Redpanda, and there is exactly one.**

floci "emulates Amazon MSK by orchestrating **Redpanda** containers. This provides high
compatibility with the Kafka API while maintaining a low footprint."
([`docs/services/msk.md`](https://github.com/floci-io/floci/blob/main/docs/services/msk.md)). Default
image `redpandadata/redpanda:latest`; started with
`redpanda start --overprovisioned --smp 1 --memory 512M --reserve-memory 0M --advertise-kafka-addr <addr>`
([`RedpandaManager.java:95-98`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/RedpandaManager.java)).
One container per cluster. `numberOfBrokerNodes` is stored on the model and defaults to 1
([`MskCluster.java:27,59`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/model/MskCluster.java));
nothing in `RedpandaManager` starts more than one container regardless of what you ask for.

**The MSK-specific parts:**

- **Control plane — present.** `CreateCluster`, `CreateClusterV2`, `DescribeCluster(V2)`,
  `ListClusters(V2)`, `DeleteCluster`, `GetBootstrapBrokers`, and the full configuration/revision
  API (`CreateConfiguration`, `UpdateConfiguration`, `ListConfigurationRevisions`,
  `DescribeConfigurationRevision`)
  ([`docs/services/msk.md`](https://github.com/floci-io/floci/blob/main/docs/services/msk.md)).
  Configurations round-trip `server.properties`; nothing suggests they are applied to Redpanda.
- **Auth — absent.** Grepping the entire `services/msk/` package for `sasl`, `scram`, `tls`, `iam`,
  `ClientAuthentication`, `EncryptionInfo`, `9094` and `9096` returns **nothing**. Same grep against
  `docs/services/msk.md`: nothing. There is no SASL/SCRAM, no mTLS, no MSK IAM auth, no
  `bootstrap-brokers-tls` or `bootstrap-brokers-sasl-iam` variant of `GetBootstrapBrokers`.
  `GetBootstrapBrokers` returns a single `bootstrapBrokerString`
  ([`MskController.java:90-93`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/MskController.java)),
  and the default when no container is running is the literal `localhost:9092`
  ([`MskService.java:93`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/msk/MskService.java)).

**What this means concretely for `brod`:**

| | On floci | On real MSK |
|---|---|---|
| Bootstrap endpoint | `localhost:<hostport>` (floci native) or `floci-msk-<name>:9092` (floci in Docker) — from `GetBootstrapBrokers` | `GetBootstrapBrokers` returns different strings per auth mode; you must pick the right one |
| Transport | Plaintext, port 9092 | TLS by default on 9094; plaintext usually disabled by policy |
| Auth | None | IAM (SASL/OAUTHBEARER with a SigV4-derived token), SASL/SCRAM, or mTLS |
| `brod` client config | `[{ssl, false}]`, no `sasl` — i.e. defaults | Needs `{ssl, [...]}` with the Amazon trust store, plus `{sasl, {callback, Module, Opts}}` for IAM. There is no first-party Erlang MSK-IAM token provider; that is a piece you would write |
| Broker count / replication | 1 broker, RF necessarily 1 | ≥2 (usually 3), RF 3, `min.insync.replicas` 2 |
| Failover, ISR shrink, leader election | Cannot occur | The behaviours the transactional-outbox relay (`enrollment:spec.md:175`) must survive |
| Broker implementation | Redpanda (C++ reimplementation of the Kafka protocol) | Apache Kafka |

The `brod` connection and auth configuration that works against floci is therefore **not** the
configuration that works against real MSK, and the difference is exactly the part you would want to
learn. Meanwhile the Testcontainers integration suite already runs **real Apache Kafka**
(`enrollment:spec.md`, "Postgres and Kafka run for real under Testcontainers"), which is strictly
more faithful at the protocol level than Redpanda.

**Verdict: partially learnable.** You learn the MSK control plane and the
`create-cluster` → `get-bootstrap-brokers` → point-a-Kafka-client-at-it shape, which is genuinely
how MSK works. You learn nothing about MSK's transport security or IAM auth model, and you cannot
exercise any multi-broker durability property. For the auth half, real AWS (MSK Serverless has no
free tier, but a smallest-size provisioned cluster for an afternoon is cheap) or reading the AWS
docs is the only route.

---

## 10. S3 in depth — for KYC document upload

Use case assumed: the gateway mints a presigned URL, the client `PUT`s an identity document
directly to S3, the platform never proxies the bytes, and an object-created event resumes the
Background Check. Regulated personal data, subject to ticket
`enrollment:.scratch/player-enrollment/issues/14-erasure-and-data-protection.md`.

### Presigned PUT — works, but the signature is not checked by default

floci's presigned URL handling parses the standard SigV4 query parameters — it requires
`X-Amz-Algorithm=AWS4-HMAC-SHA256`, rejects anything else with `AuthorizationQueryParametersError`,
validates the required parameter set, and enforces `X-Amz-Expires` between 1 and 604800 seconds and
`X-Amz-Date` expiry
([`PreSignedUrlFilter.java:44-103`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/PreSignedUrlFilter.java)).
So a URL generated by any AWS SDK — or by `erlcloud` — has the right shape and is accepted, and the
flow works end to end.

**Signature verification has three distinct modes, and the default checks nothing:**

| Configuration | Behaviour |
|---|---|
| Default (`FLOCI_AUTH_VALIDATE_SIGNATURES=false`, `FLOCI_SERVICES_S3_ENFORCE_AUTH=false`) | **No signature check at all.** Any well-formed, unexpired URL is accepted. floci's own docs say so: "When `validate-signatures` is `false` (the default), S3 presigned URL signatures are not verified." ([`docs/configuration/multi-account.md:171`](https://github.com/floci-io/floci/blob/main/docs/configuration/multi-account.md)) |
| `FLOCI_AUTH_VALIDATE_SIGNATURES=true` alone | floci verifies **its own bespoke HMAC**, not SigV4: `HMAC-SHA256(secret, method + "\n" + bucket + "/" + key + "\n" + amzDate + "\n" + expires)` with a static shared secret defaulting to `local-emulator-secret` ([`PreSignedUrlGenerator.java:108-118`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/PreSignedUrlGenerator.java), [`EmulatorConfig.java:543-548`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/config/EmulatorConfig.java)). **An SDK-generated SigV4 presigned URL will be rejected in this mode.** This is a trap. |
| `FLOCI_SERVICES_S3_ENFORCE_AUTH=true` | **Real SigV4 verification** — canonical request, credential scope, derived signing key, constant-time compare against the IAM user's secret ([`PreSignedUrlFilter.java:104-207`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/PreSignedUrlFilter.java)). This is the mode you want. |

**This is a significant finding and it cuts both ways.** The default is permissive enough that a
local run cannot demonstrate a tampered URL being rejected — a security property you would want to
prove. But `FLOCI_SERVICES_S3_ENFORCE_AUTH=true` gives you genuine SigV4 verification, which is
better than most emulators manage. Set it, and treat the middle mode as a footgun to avoid.

### Multipart upload — supported

`CreateMultipartUpload`, `UploadPart`, `CompleteMultipartUpload`, `AbortMultipartUpload`,
`ListMultipartUploads`
([`docs/services/s3.md`](https://github.com/floci-io/floci/blob/main/docs/services/s3.md)).
Server-side-encryption headers propagate from the create call through to the completed object
([`S3Service.java:1892-2051`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/S3Service.java)).
Fine for large document scans.

### Server-side encryption — **metadata only, nothing is encrypted**

`PutObject` and `CreateMultipartUpload` accept `x-amz-server-side-encryption`, validate it against
`{AES256, aws:kms, aws:kms:dsse, aws:fsx}`, reject conflicts with SSE-C headers, store it on the
object, and echo it back
([`S3Service.java:54,383-402`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/S3Service.java)).
Grepping the entire `services/s3/` package for `javax.crypto.Cipher` or `Cipher.getInstance` returns
**nothing** — no bytes are encrypted at rest. `PutBucketEncryption`/`GetBucketEncryption` likewise
round-trip configuration.

**Impact on ticket 14:** "Identity and Background Check data is encrypted at rest" cannot be
demonstrated on floci. You can prove your *code* sets the header correctly; you cannot prove
anything about the data. Treat SSE as a contract test, not an encryption test.

### Bucket policy / IAM surface — stored, not evaluated

`PutBucketPolicy`/`GetBucketPolicy`/`DeleteBucketPolicy` and the ACL and Public Access Block
operations all exist
([`docs/services/s3.md`](https://github.com/floci-io/floci/blob/main/docs/services/s3.md)), and
CloudFormation's `AWS::S3::BucketPolicy` is marked "accepted; policy not enforced"
([`docs/services/cloudformation.md`](https://github.com/floci-io/floci/blob/main/docs/services/cloudformation.md)).
`FLOCI_SERVICES_S3_ENFORCE_AUTH` does "Enforce S3 public/private read access and reject unknown
signed S3 access keys" ([`README.md`](https://github.com/floci-io/floci/blob/main/README.md)) — a
coarser thing than policy evaluation. A bucket policy that should deny unencrypted uploads will not
deny them.

### Deletion and lifecycle — deletes real, lifecycle inert

`DeleteObject`, `DeleteObjects`, versioning and `ListObjectVersions` are all implemented
([`docs/services/s3.md`](https://github.com/floci-io/floci/blob/main/docs/services/s3.md)), so the
*erasure* half of ticket 14 is exercisable — an explicit delete really removes the object, and with
versioning on you can reason about delete markers.

**Lifecycle rules are not.** `PutBucketLifecycle` stores the raw XML on the bucket and
`GetBucketLifecycle` returns it
([`S3Service.java:2262-2290`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/S3Service.java));
there is no expiry engine anywhere in the S3 service that scans objects against rules. So
"Retention windows are enforced and data past its window is removed" (ticket 14) cannot be
demonstrated via S3 lifecycle on floci. If retention must be provable, drive it from your own
scheduler (`enrollment:apps/scheduler`) issuing explicit deletes — which is arguably the better
design here anyway, since it is testable and auditable.

Object Lock (`PutObjectLockConfiguration`, retention, legal hold) is present at the API level, which
is at least the right shape for the "immutable audit record" side of ticket 14's tension.

### Event notifications — real, and a viable Background Check trigger

This one is genuinely good. `PutBucketNotification` configuration is not merely stored — floci
dispatches on object events to **SQS**, **SNS**, **Lambda** and **EventBridge**, with event-name
pattern matching and key prefix/suffix filter rules
([`S3Service.java:2775-2830`](https://github.com/floci-io/floci/blob/main/src/main/java/io/github/hectorvent/floci/services/s3/S3Service.java)).
The event JSON is built in the S3 event shape with bucket, key, region and version-id.

So `ObjectCreated:*` on a `kyc-documents/` prefix → SQS is a working local trigger for "documents
arrived, resume the Background Check", and it is the same pattern you would build on real AWS.
Note there is **no S3 → Kafka/MSK path** — but that is equally true of real AWS, so the local shape
is faithful: S3 → SQS (or EventBridge) → a consumer that publishes onto your Kafka topics.

### Which Erlang client

There is no floci-specific client. Any SigV4-capable client with a configurable endpoint works.

- **`erlcloud`** (hex `erlcloud` 3.8.3, [github.com/erlcloud/erlcloud](https://github.com/erlcloud/erlcloud))
  is the realistic choice. Its `#aws_config{}` record carries `s3_scheme`, `s3_host`, `s3_port` and
  `s3_bucket_access_method` (`vhost | path | auto`) as first-class fields
  ([`include/erlcloud_aws.hrl:30-39`](https://github.com/erlcloud/erlcloud/blob/master/include/erlcloud_aws.hrl)),
  so pointing it at floci is: `s3_scheme = "http://"`, `s3_host = "localhost"`, `s3_port = 4566`,
  and **`s3_bucket_access_method = path`**. That last one is not optional — floci's endpoint is
  `http://localhost:4566/{bucket}/{key}`
  ([`docs/services/s3.md`](https://github.com/floci-io/floci/blob/main/docs/services/s3.md)) and
  every SDK example in floci's README sets path-style (`o.UsePathStyle = true`,
  `forcePathStyle: true`). Virtual-hosted style needs `bucket.localhost` to resolve, which floci's
  own Lambda docs warn does not work in-cluster. erlcloud also has a presigned-URL generator, so
  minting the PUT URL server-side stays in the same library.
- **`aws_erlang`** (hex `aws_erlang` 1.3.2, [github.com/aws-beam/aws-erlang](https://github.com/aws-beam/aws-erlang))
  is the generated-from-Smithy alternative. It is a viable second choice; I did not verify its
  endpoint-override or path-style ergonomics against its source.
- **Hand-rolled SigV4 over hackney/httpc** is not worth it. SigV4 canonicalisation is fiddly enough
  that getting it subtly wrong against a permissive emulator (which, by default, does not check your
  signature at all — see above) is a realistic way to ship a signer that only works locally.

**Adding either client is an addition to `enrollment:rebar.config`**, which currently carries only
`cowboy`, `prometheus`, `opentelemetry_api` and `opentelemetry`.

**Verdict: learnable on floci, with two holes.** The upload mechanics — presigned PUT, multipart,
path-style addressing, ObjectCreated → SQS — all work and all transfer to real AWS. Encryption at
rest and lifecycle-driven retention do not exist behind the API and cannot be learned or
demonstrated here.

---

## Open questions

Things the primary sources do not settle. Each is a spike, not a research gap.

1. **Does `libcluster`'s Kubernetes strategy actually form a cluster in floci's k3s?** No primary
   source addresses BEAM, Erlang distribution or libcluster anywhere in the floci repository, docs
   or issue tracker. My §4.2 reasoning says it should. Spike: two pods, a headless Service, a
   `libcluster` `Kubernetes` strategy, `syn` registering a process on one and looked up from the
   other. A day's work, and it settles the whole question.
2. **Can a pod in floci's k3s cluster resolve `floci-msk-<name>` or reach floci's `:4566`?** The
   mechanism I describe in §4.2 is inference from how floci solved the adjacent problems (node-level
   containerd mirror; explicit IP for the Lambda k8s executor), not a documented statement. Test it
   directly: `kubectl run -it --rm dnstest --image=busybox -- nslookup floci-msk-<name>`. This is
   the single highest-value ten-minute experiment in this document.
3. **Does k3s's kubelet project ServiceAccount tokens in a way `libcluster` can use?** Standard
   Kubernetes says yes; unverified on floci's specific k3s invocation.
4. **Redpanda vs. `brod` compatibility in anger.** Redpanda claims Kafka API compatibility and
   floci's docs repeat it, but neither is a statement about `brod` specifically — consumer group
   protocol version, `describe_configs`, and transactional producer support are the usual friction
   points. Your Testcontainers suite runs real Apache Kafka, so this only matters if floci becomes a
   runtime.
5. **How much Docker Desktop memory does the full stack actually need?** floci's published figures
   (~13 MiB idle) describe the emulator process only and say nothing about k3s + Redpanda + Postgres
   + eight app pods. Measure before promising anyone this runs on a 16 GB laptop.
6. **Is the LocalStack Community sunset claim accurate?** floci's comparison table is the source for
   every LocalStack statement in §5 and it is a competitor's characterisation. If LocalStack is
   under real consideration, verify against LocalStack's own announcement and licence.
7. **`FLOCI_SERVICES_EKS_ENDPOINT_MODE=network` as a mitigation.** The docs describe it as returning
   container DNS names instead of `localhost` ([`docs/services/eks.md`](https://github.com/floci-io/floci/blob/main/docs/services/eks.md))
   but do not discuss whether it helps with pod-side reachability at all. Probably orthogonal; worth
   ten minutes to confirm.
8. **Does floci's MSK apply the `server.properties` from a configuration revision to the Redpanda
   container?** The configuration API round-trips revisions, but nothing in the docs or
   `RedpandaManager` suggests the properties reach the broker. If topic defaults
   (`min.insync.replicas`, retention) matter to your learning, verify before relying on them.
9. **`aws_erlang` endpoint-override ergonomics.** Recommended `erlcloud` on the strength of its
   explicit `s3_host`/`s3_port`/`s3_bucket_access_method` config record fields; the equivalent for
   `aws_erlang` was not checked against its source.
