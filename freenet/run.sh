#!/bin/bash
set -e

# =====================================================================
# Freenet node launcher (runs as the unprivileged `freenet` user)
#
# Add-on options are read by the entrypoint (as root) and passed in via
# the environment (NETWORK_PORT, ALLOWED_HOST), because /data/options.json
# is not readable by this unprivileged user.
# =====================================================================

FREENET_DATA="${FREENET_DATA:-/config}"

# Loopback HTTP/WebSocket client API. nginx (same container, loopback)
# is the only thing that talks to it, so it stays bound to 127.0.0.1 and
# we never expose the fully-privileged client API to the LAN directly.
WS_API_ADDRESS="127.0.0.1"
WS_API_PORT=7509

# External host port of the direct listener (config.yaml maps 80/tcp -> 8888).
# Used to auto-expand a port-less allowed_host entry so users can type just
# the hostname. Keep in sync with config.yaml's `ports:` mapping.
DIRECT_PORT=8888

# P2P network (UDP) port (from the add-on options, via the entrypoint).
NETWORK_PORT="${NETWORK_PORT:-31337}"
if ! [[ "${NETWORK_PORT}" =~ ^[0-9]+$ ]]; then
    NETWORK_PORT=31337
fi

# External host(s) you reach the node at, e.g. "buvi.duckdns.org"
# (from the add-on options, via the entrypoint).
#
# The node validates the browser's Host header AND the dapp WebSocket Origin
# against this allowlist, matching the FULL "host:port" string. The port a
# browser sends depends on how you connect, so for each entry we register
# several forms automatically, meaning you can enter a bare hostname:
#   - the entry as given
#   - with the direct host port (:8888)  -> http://host:8888 direct access
#   - without any port                   -> access on :80/:443 via a proxy
# localhost and LAN IPs are always accepted by the node, so they need no entry,
# and HAOS ingress reaches the node over loopback, so ingress needs no entry
# either - it keeps working alongside direct access.
ALLOWED_HOST_OPT="${ALLOWED_HOST:-}"

CONFIG_DIR="${FREENET_DATA}"
DATA_DIR="${FREENET_DATA}/data"

EXTRA_ARGS=()
add_allowed() { EXTRA_ARGS+=(--allowed-host "$1"); }

if [ -n "${ALLOWED_HOST_OPT}" ]; then
    for h in $(echo "${ALLOWED_HOST_OPT}" | tr ',' ' '); do
        [ -z "$h" ] && continue
        add_allowed "$h"
        if [[ "$h" =~ :[0-9]+$ ]]; then
            # Explicit port given -> also register the bare host.
            add_allowed "${h%:*}"
        else
            # Bare host -> also register it on the direct host port.
            add_allowed "${h}:${DIRECT_PORT}"
        fi
    done
fi

echo "========================================"
echo " Freenet (freenet.org) - v${FREENET_VERSION:-unknown}"
echo "========================================"
echo "User:          $(whoami)"
echo "Config dir:    ${CONFIG_DIR}"
echo "Data dir:      ${DATA_DIR}"
echo "WS API:        ${WS_API_ADDRESS}:${WS_API_PORT} (loopback, behind nginx)"
echo "Network port:  ${NETWORK_PORT}/udp"
if [ ${#EXTRA_ARGS[@]} -gt 0 ]; then
    echo "Allowed hosts: ${EXTRA_ARGS[*]}"
else
    echo "Allowed hosts: <localhost / LAN / ingress only>"
fi
echo "========================================"

mkdir -p "${CONFIG_DIR}" "${DATA_DIR}"

# --disable-auto-update: this is a pinned, immutable container image.
# Without it the node would spot a newer release on freenet.org, exit
# with code 42 to request an update, and - having no supervisor that
# runs `freenet update` - simply stop. Updates for this add-on come by
# bumping the version in config.yaml and letting CI rebuild the image.
exec freenet network \
    --ws-api-address "${WS_API_ADDRESS}" \
    --ws-api-port "${WS_API_PORT}" \
    --network-address "::" \
    --network-port "${NETWORK_PORT}" \
    --config-dir "${CONFIG_DIR}" \
    --data-dir "${DATA_DIR}" \
    --disable-auto-update \
    "${EXTRA_ARGS[@]}"
