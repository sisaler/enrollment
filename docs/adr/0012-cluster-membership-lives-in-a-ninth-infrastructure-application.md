# Cluster membership lives in a ninth, infrastructural application

`enrollment_cluster` joins the eight applications ADR-0001 names. It holds no Enrollment behaviour and no rule of the business: only how a node finds the rest of the cluster, and how a process running on one node is located from another. Every release lists it, because a node that cannot join the cluster is not a node this system has a use for.

It is not a ninth domain boundary. ADR-0001 draws its boundaries so that a failing welcome email cannot roll back a granted Promo Credit; this one is drawn around the floor all eight stand on. The alternative was to put node discovery inside one of the eight, and since `deploy/compose/` runs each application as its own node, that node would have been the only one able to form a cluster.

## Node discovery is not libcluster

spec.md names `libcluster`, which is an Elixir library. Consuming it from a pure Erlang umbrella means an Elixir toolchain in the build image and in CI, in exchange for a strategy that is fifty lines of Erlang. `enrollment_cluster_discovery` implements libcluster's DNS strategy directly: one name, resolving to one address per member, polled; each address turned into the node name a node booted at that address would have; connect to the ones we are not already talking to.

The name is a shared Docker network alias under compose and a headless Service in Kubernetes. Both answer with one address record per member, which is why the same strategy covers the daily loop and the deployment ticket `26` has to prove — there is no local-only fallback strategy to be caught out by later.

Two consequences follow from reconstructing names rather than being told them. Every node in a cluster must share one basename, supplied as `NODE_BASENAME` to both `config/vm.args.src` and `config/sys.config.src`; the two are asserted to agree by `enrollment_cluster_config_tests`. And each new address ever resolved creates an atom, which is never reclaimed — irrelevant under compose, but worth revisiting in `26`, where every rolling deploy presents a fresh set of pod addresses.

`syn` is used as specified, and `enrollment_cluster_registry` is the only thing in the codebase that names it.

## Every release loads the gateway without starting it

`config/sys.config.src` points the logger at `enrollment_gateway_log_formatter`, so every node needs that module present, while only the gateway node needs an HTTP listener running. Each non-gateway release therefore lists `{enrollment_gateway, load}`: relx puts the modules in the release and the runtime never starts the application.

This is a wart and is recorded as one. The structurally correct fix is to move log formatting — a node-wide concern, not the gateway's — into this application, which would rename modules that slice `01` shipped and tested. It is deferred rather than hidden.
