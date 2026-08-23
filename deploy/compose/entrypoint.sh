#!/bin/sh
#
# Starts one release from the image, in the foreground, as the container's
# process 1.
#
# The image holds every release; the container is told which one it is. That is
# what makes "each application runs as its own container from a release" true
# without eight nearly identical Dockerfiles, and it is why the argument is
# checked here rather than discovered as a confusing error later.
#
# This script's other job is to supply the values config/sys.config.src and
# config/vm.args.src substitute at boot. An unset variable is substituted with
# nothing, leaving a term that does not parse -- so every variable those files
# name is defaulted below, with one deliberate exception.

set -eu

RELEASE="${1:-}"
if [ -z "${RELEASE}" ]; then
    echo "usage: entrypoint.sh <release-name>" >&2
    exit 64
fi

BIN="/opt/enrollment/${RELEASE}/bin/${RELEASE}"
if [ ! -x "${BIN}" ]; then
    echo "no release named '${RELEASE}' in this image; have:" >&2
    ls -1 /opt/enrollment >&2
    exit 64
fi

# The address this node is reachable at, and therefore the address half of its
# node name. Discovery learns the addresses of the other nodes and rebuilds
# their names from them, so a node must be named after an address the others can
# actually reach -- a container address here, a pod address in Kubernetes.
if [ -z "${NODE_ADDRESS:-}" ]; then
    NODE_ADDRESS="$(hostname -i 2>/dev/null | awk '{print $1}')"
    if [ -z "${NODE_ADDRESS}" ]; then
        NODE_ADDRESS="$(getent hosts "$(hostname)" | awk '{print $1}' | head -n 1)"
    fi
fi
export NODE_ADDRESS

# Defaults for every remaining variable the two `.src' files name. They describe
# a single node that logs at info and looks for no cluster, so that `docker run'
# on this image alone produces a working node rather than a boot failure.
: "${NODE_BASENAME:=enrollment}"
: "${LOG_LEVEL:=info}"
# Lowercased, because it is substituted into config/sys.config.src as a bare
# Erlang atom. `LOG_LEVEL=DEBUG' -- a variable plenty of developers already have
# exported -- would become the Erlang *variable* `DEBUG', and all eight
# containers would refuse to boot reporting a config parse error that names
# neither the variable nor the shell it came from.
LOG_LEVEL="$(echo "${LOG_LEVEL}" | tr '[:upper:]' '[:lower:]')"
: "${HTTP_PORT:=8080}"
: "${ADMIN_PORT:=9091}"
: "${CLUSTER_DISCOVERY_HOST:=}"
: "${CLUSTER_DISCOVERY_INTERVAL_MS:=5000}"
: "${DATABASE_HOST:=postgres}"
: "${DATABASE_PORT:=5432}"
: "${DATABASE_NAME:=enrollment}"
: "${DATABASE_USERNAME:=enrollment}"
export NODE_BASENAME LOG_LEVEL HTTP_PORT ADMIN_PORT
export CLUSTER_DISCOVERY_HOST CLUSTER_DISCOVERY_INTERVAL_MS
export DATABASE_HOST DATABASE_PORT DATABASE_NAME DATABASE_USERNAME

# The deliberate exceptions. Both are credentials, and a default credential is
# one shipped in an image, inherited by every deployment built from it, and
# noticed by nobody. Refusing to start is the point.
#
# The cookie authorises one node to run arbitrary code on every other; the
# database password reaches the event log that is this system's source of truth.
if [ -z "${ERLANG_COOKIE:-}" ]; then
    echo "ERLANG_COOKIE is not set: refusing to boot with a default cookie." >&2
    echo "It is a shared secret -- supply it from the environment." >&2
    exit 78
fi

if [ -z "${DATABASE_PASSWORD:-}" ]; then
    echo "DATABASE_PASSWORD is not set: refusing to boot with a default password." >&2
    exit 78
fi

# Every value computed above, recorded where a later `docker exec' can find it.
#
# The release start script re-reads the environment on every invocation, not
# only at boot: it regenerates vm.args from config/vm.args.src each time. A
# `docker exec' does not inherit what this script worked out, so without this
# file a remote console would regenerate vm.args with an empty node name, fail
# to find the running node, and report that the node is not running -- having
# just overwritten the file that says what the node is called.
#
# `enrollment-ctl' below reads it back. Use that rather than the release script
# directly:  docker compose exec <service> enrollment-ctl remote_console
# Each value is single-quoted, with any embedded quote closed and reopened, so
# that a cookie containing a space -- or a backtick, or `$(...)' -- is read back
# as the string it is rather than executed by the shell that sources this.
quoted() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

{
    echo "ENROLLMENT_RELEASE=$(quoted "${RELEASE}")"
    echo "NODE_ADDRESS=$(quoted "${NODE_ADDRESS}")"
    echo "NODE_BASENAME=$(quoted "${NODE_BASENAME}")"
    echo "LOG_LEVEL=$(quoted "${LOG_LEVEL}")"
    echo "HTTP_PORT=$(quoted "${HTTP_PORT}")"
    echo "ADMIN_PORT=$(quoted "${ADMIN_PORT}")"
    echo "CLUSTER_DISCOVERY_HOST=$(quoted "${CLUSTER_DISCOVERY_HOST}")"
    echo "CLUSTER_DISCOVERY_INTERVAL_MS=$(quoted "${CLUSTER_DISCOVERY_INTERVAL_MS}")"
    echo "ERLANG_COOKIE=$(quoted "${ERLANG_COOKIE}")"
    echo "DATABASE_HOST=$(quoted "${DATABASE_HOST}")"
    echo "DATABASE_PORT=$(quoted "${DATABASE_PORT}")"
    echo "DATABASE_NAME=$(quoted "${DATABASE_NAME}")"
    echo "DATABASE_USERNAME=$(quoted "${DATABASE_USERNAME}")"
    echo "DATABASE_PASSWORD=$(quoted "${DATABASE_PASSWORD}")"
} >/tmp/enrollment.env
chmod 0600 /tmp/enrollment.env

# exec, so the release replaces this shell as process 1 and receives SIGTERM
# from Docker directly. A shell in between would swallow it and every shutdown
# would be a ten-second timeout followed by SIGKILL.
exec "${BIN}" foreground
