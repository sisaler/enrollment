# A ninth, infrastructural application holds what every node needs

`enrollment_cluster` joins the eight applications ADR-0001 names. It holds no Enrollment behaviour and no rule of the business, only what is true of a node whichever application it runs: how it finds the rest of the cluster, how a process on one node is located from another, how it formats a log line, and the port it answers a scrape on. Every release lists it, because a node missing any of those is not a node this system has a use for.

Its name is narrower than its contents, which is a wart worth naming rather than a claim that logging is cluster membership. It is kept because renaming an application is churn in every release, every configuration file and every module prefix, and the honest description is one line in the `.app.src`.

It is not a ninth domain boundary. ADR-0001 draws its boundaries so that a failing welcome email cannot roll back a granted Promo Credit; this one is drawn around the floor all eight stand on. The alternative was to put node discovery inside one of the eight, and since `deploy/compose/` runs each application as its own node, that node would have been the only one able to form a cluster.

## Node discovery is not libcluster

spec.md names `libcluster`, which is an Elixir library. Consuming it from a pure Erlang umbrella means an Elixir toolchain in the build image and in CI, in exchange for a strategy that is fifty lines of Erlang. `enrollment_cluster_discovery` implements libcluster's DNS strategy directly: one name, resolving to one address per member, polled; each address turned into the node name a node booted at that address would have; connect to the ones we are not already talking to.

The name is a shared Docker network alias under compose and a headless Service in Kubernetes. Both answer with one address record per member, which is why the same strategy covers the daily loop and the deployment ticket `26` has to prove — there is no local-only fallback strategy to be caught out by later.

Two consequences follow from reconstructing names rather than being told them. Every node in a cluster must share one basename, supplied as `NODE_BASENAME` to both `config/vm.args.src` and `config/sys.config.src`; the two are asserted to agree by `enrollment_cluster_config_tests`. And each new address ever resolved creates an atom, which is never reclaimed — irrelevant under compose, but worth revisiting in `26`, where every rolling deploy presents a fresh set of pod addresses.

`syn` is used as specified, and `enrollment_cluster_registry` is the only thing in the codebase that names it.

## Logging and metrics are node-wide, so they live here

Slice `01` put the log formatter, the redaction pass, the mailbox collector and the metrics handler in `enrollment_gateway`, because at that point the gateway was the only thing running. It is not any more: `deploy/compose/` runs each application as its own node, and seven of the eight answer no external traffic at all.

Both concerns are properties of a node rather than of the gateway. `config/sys.config.src` points every node's logger at the formatter, so every node needs it present. Mailbox length, run-queue depth and memory are the numbers worth watching on the BEAM, and a scrape target covering only the node with an HTTP listener would show one eighth of the system while giving no hint that it was doing so. So `enrollment_cluster` starts a small listener on every node, on its own port, serving `/metrics` and nothing else.

That port is never published to the host and never routed by an ingress. Metrics reveal traffic shape, error rates and internal process names; the gateway's own port stays the only thing external traffic touches, and `/metrics` is deliberately absent from its routing table.

An earlier revision of this decision left the four modules in `enrollment_gateway` and had every other release list `{enrollment_gateway, load}` — the modules present, the application never started. It worked, and it meant every node carried the gateway's HTTP code to obtain a log formatter. Moving the modules removed that entry from eight releases.
