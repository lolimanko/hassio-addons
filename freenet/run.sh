#!/bin/bash
set -e

# =====================================================================
# Freenet node launcher (runs as the unprivileged `freenet` user)
# =====================================================================

FREENET_DATA="${FREENET_DATA:-/config}"

# Loopback HTTP/WebSocket client API. nginx (same container, loopback)
# is the only thing that talks to it, so it stays bound to 127.0.0.1 and
# we never expose the fully-privileged client API to the LAN directly.
WS_API_ADDRESS="127.0.0.1"
WS_API_PORT=7509

# P2P network (UDP) port. Overridable from the add-on options.
NETWORK_PORT="$(jq -r '.network_port // 31337' /data/options.json 2>/dev/null || echo 31337)"
if ! [[ "${NETWORK_PORT}" =~ ^[0-9]+$ ]]; then
    NETWORK_PORT=31337
fi

CONFIG_DIR="${FREENET_DATA}"
DATA_DIR="${FREENET_DATA}/data"

echo "========================================"
echo " Freenet (freenet.org) - v${FREENET_VERSION:-unknown}"
echo "========================================"
echo "User:          $(whoami)"
echo "Config dir:    ${CONFIG_DIR}"
echo "Data dir:      ${DATA_DIR}"
echo "WS API:        ${WS_API_ADDRESS}:${WS_API_PORT} (loopback, behind nginx)"
echo "Network port:  ${NETWORK_PORT}/udp"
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
    --disable-auto-update
