#!/usr/bin/env bash
# Stop and remove the EAP domain containers
set -euo pipefail

NETWORK="${NETWORK:-eap-domain-net}"

for c in eap-secondary eap-primary; do
  if podman container exists "${c}" 2>/dev/null; then
    echo "Removing ${c}..."
    podman rm -f "${c}" >/dev/null
  fi
done

if [[ "${REMOVE_NETWORK:-0}" == "1" ]] && podman network exists "${NETWORK}" 2>/dev/null; then
  echo "Removing network ${NETWORK}..."
  podman network rm "${NETWORK}" >/dev/null || true
fi

echo "Stopped."
