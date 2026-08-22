#!/usr/bin/env bash
#
# Measures what the running stack actually costs, so that the number written
# down in FOOTPRINT.md is one somebody observed rather than one somebody added
# up from vendor documentation.
#
# The published footprint of a single component is not the number that matters.
# Postgres alone is small, a broker alone is small, a BEAM node alone is very
# small; the question a developer is actually asking is whether the whole thing
# fits in the memory Docker Desktop has been given.
#
# Usage: deploy/compose/measure-footprint.sh [seconds-to-settle]

set -euo pipefail

COMPOSE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/compose.yaml"
SETTLE="${1:-30}"

compose() { docker compose -f "${COMPOSE_FILE}" "$@"; }

mapfile -t containers < <(compose ps --format '{{.Name}}' | sort)
if ((${#containers[@]} == 0)); then
    echo "nothing running: bring the stack up first" >&2
    exit 1
fi

# Idle, not at boot. A BEAM node's first seconds include loading every module in
# its release, and Kafka's include recovering its log; sampling then measures the
# start-up rather than the stack.
echo "settling for ${SETTLE}s so the sample is of an idle stack, not a booting one..."
sleep "${SETTLE}"

echo
printf '%-34s %12s %8s %10s\n' CONTAINER MEMORY CPU% PIDS
docker stats --no-stream --format '{{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}\t{{.PIDs}}' \
    "${containers[@]}" |
    sort |
    while IFS=$'\t' read -r name memory cpu pids; do
        printf '%-34s %12s %8s %10s\n' "${name}" "${memory%% /*}" "${cpu}" "${pids}"
    done

echo
total_mib="$(
    docker stats --no-stream --format '{{.MemUsage}}' "${containers[@]}" |
        awk -F' / ' '{
            value = $1
            unit = value
            sub(/[0-9.]+/, "", unit)
            sub(/[A-Za-z]+/, "", value)
            if (unit ~ /^GiB/) value *= 1024
            else if (unit ~ /^KiB/) value /= 1024
            else if (unit ~ /^B/) value /= 1048576
            total += value
        }
        END { printf "%.0f", total }'
)"
echo "total resident memory across ${#containers[@]} containers: ${total_mib} MiB"

echo
echo "image on disk:"
docker image ls enrollment-local:dev --format '  {{.Repository}}:{{.Tag}}  {{.Size}}'

echo
echo "host allocation Docker is working within:"
docker info --format '  memory {{.MemTotal}} bytes, {{.NCPU}} CPUs'
