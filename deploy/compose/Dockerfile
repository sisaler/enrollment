# syntax=docker/dockerfile:1
#
# One image holding every release in the umbrella. The container is told which
# release it is by the entrypoint's argument, so the eight application
# containers share one build and one layer cache while still each running a
# single release with a single application started in it.
#
# Built for whatever platform Docker is running on. Every base image below
# publishes linux/arm64 as well as linux/amd64, which is what makes a clean
# clone work on Apple Silicon with nothing to edit.

# ------------------------------------------------------------------
# Build
# ------------------------------------------------------------------
FROM erlang:29-alpine AS build

WORKDIR /src

# rebar3 comes from the copy committed to the repository, exactly as it does in
# CI, so the image and the pipeline cannot be running different build tools.
COPY rebar3 rebar.config rebar.lock ./
COPY apps ./apps
COPY config ./config

# Two cache mounts, for the two costs that would otherwise be paid on every
# edit: fetching the hex packages, and recompiling every dependency. Their
# contents are not part of the image, so the releases are copied out of the
# build tree in the same step that produces them.
#
# Each release is copied out by name rather than the whole of `rel/'. The cache
# survives a commit that renames or removes a release, and copying the directory
# wholesale would keep shipping the old one long after it left the repository.
#
# The `prod' profile is deliberately not used. It bundles a copy of ERTS into
# every release -- eight copies in one image -- and strips the debug information
# a remote console needs. Both are right for the deployment 24 and 26 build, and
# both are wrong for a loop whose entire purpose is looking at a running system.
RUN --mount=type=cache,target=/root/.cache/rebar3,sharing=locked \
    --mount=type=cache,target=/src/_build,sharing=locked \
    set -eu; \
    mkdir -p /opt/enrollment; \
    for release in \
        enrollment_gateway \
        enrollment_orchestrator \
        player_store \
        country_rules \
        kyc_service \
        promo_service \
        notification_service \
        scheduler; \
    do \
        ./rebar3 release -n "$release"; \
        cp -a "_build/default/rel/$release" /opt/enrollment/; \
    done

# ------------------------------------------------------------------
# Runtime
# ------------------------------------------------------------------
FROM erlang:29-alpine

# The releases are built with `include_erts, false', so the runtime image is the
# same Erlang image the build used. Two different Erlang installations either
# side of a `COPY --from' is a version mismatch waiting to happen, and the
# symptom would be a release that will not boot.

# curl is not installed on purpose: the health check below uses busybox wget,
# which is already here. An image gains packages when something needs them.

# A node that does not need to be root is not run as root. Nothing in a release
# binds a privileged port -- the gateway listens on 8080 -- so there is no
# reason to hold the capability.
RUN adduser -D -u 10001 -h /opt/enrollment enrollment

COPY --from=build --chown=enrollment:enrollment /opt/enrollment /opt/enrollment
COPY --chown=enrollment:enrollment deploy/compose/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chown=enrollment:enrollment deploy/compose/enrollment-ctl /usr/local/bin/enrollment-ctl
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/enrollment-ctl

USER enrollment
WORKDIR /opt/enrollment

# The release start script writes the substituted sys.config and vm.args beside
# the release at boot, which is why the tree above is owned by this user rather
# than merely readable by it.

EXPOSE 8080

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
