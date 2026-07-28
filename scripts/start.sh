#!/usr/bin/env bash
# Start the 2-node EAP 8 domain (Artemis shared-store live/backup)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

IMAGE="${IMAGE:-localhost/eap8-domain:latest}"
NETWORK="${NETWORK:-eap-domain-net}"
ADMIN_USER="${EAP_ADMIN_USER:-admin}"
ADMIN_PASSWORD="${EAP_ADMIN_PASSWORD:-Admin#2024}"
SHARED_DIR="${ROOT}/data/artemis-shared"

wait_for_mgmt() {
  local container="$1"
  local attempts="${2:-60}"
  for i in $(seq 1 "${attempts}"); do
    if podman exec "${container}" bash -c "echo > /dev/tcp/127.0.0.1/9990" 2>/dev/null; then
      return 0
    fi
    sleep 2
  done
  return 1
}

wait_for_servers() {
  local attempts="${1:-90}"
  for i in $(seq 1 "${attempts}"); do
    local primary secondary
    primary="$(podman exec eap-primary /opt/eap/bin/jboss-cli.sh --connect \
      --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
      --command='/host=primary/server-config=server-primary:read-attribute(name=status)' 2>/dev/null \
      | awk -F'"' '/result/ {print $4; exit}' || true)"
    secondary="$(podman exec eap-primary /opt/eap/bin/jboss-cli.sh --connect \
      --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
      --command='/host=secondary/server-config=server-secondary:read-attribute(name=status)' 2>/dev/null \
      | awk -F'"' '/result/ {print $4; exit}' || true)"
    if [[ "${primary}" == "STARTED" && "${secondary}" == "STARTED" ]]; then
      echo "Both managed servers are STARTED."
      return 0
    fi
    echo "  waiting... primary=${primary:-n/a} secondary=${secondary:-n/a}"
    sleep 3
  done
  return 1
}

if ! podman image exists "${IMAGE}"; then
  echo "Image ${IMAGE} not found — building..."
  "${ROOT}/scripts/build.sh"
fi

mkdir -p "${SHARED_DIR}"/{journal,bindings,largemessages,paging}
# Ownership/perms via podman unshare so container UID 185 can write (rootless)
if command -v podman >/dev/null; then
  podman unshare chown -R 185:0 "${SHARED_DIR}" 2>/dev/null || true
  podman unshare chmod -R a+rwX "${SHARED_DIR}" 2>/dev/null || true
fi
chmod -R a+rwX "${SHARED_DIR}" 2>/dev/null || true
# Drop stale lock files from failed boots
rm -f "${SHARED_DIR}"/journal/server.lock "${SHARED_DIR}"/journal/serverlock.* 2>/dev/null || true
# :z = shared SELinux label for BOTH containers (not private :Z)
chcon -Rt container_file_t "${SHARED_DIR}" 2>/dev/null || true

podman network exists "${NETWORK}" 2>/dev/null || podman network create "${NETWORK}"

for c in eap-primary eap-secondary; do
  if podman container exists "${c}" 2>/dev/null; then
    podman rm -f "${c}" >/dev/null
  fi
done

VOLUME_ARGS=( -v "${SHARED_DIR}:/var/lib/artemis-shared:U,z" )

echo "Starting eap-primary (Domain Controller + Artemis LIVE)..."
podman run -d \
  --name eap-primary \
  --hostname eap-primary \
  --network "${NETWORK}" \
  "${VOLUME_ARGS[@]}" \
  -e EAP_ROLE=primary \
  -e NODE_ID=primary \
  -e TX_NODE_ID=primary \
  -p 9990:9990 \
  -p 8080:8080 \
  -p 8443:8443 \
  "${IMAGE}"

echo "Waiting for Domain Controller management interface..."
if ! wait_for_mgmt eap-primary 60; then
  echo "ERROR: Domain Controller did not become ready in time" >&2
  podman logs --tail 80 eap-primary >&2 || true
  exit 1
fi
echo "Domain Controller is accepting connections."
sleep 5

echo "Starting eap-secondary (Host Controller + Artemis BACKUP / passive)..."
podman run -d \
  --name eap-secondary \
  --hostname eap-secondary \
  --network "${NETWORK}" \
  "${VOLUME_ARGS[@]}" \
  -e EAP_ROLE=secondary \
  -e NODE_ID=secondary \
  -e TX_NODE_ID=secondary \
  -e PRIMARY_ADDRESS=eap-primary \
  -p 8081:8080 \
  -p 8444:8443 \
  -p 9991:9990 \
  "${IMAGE}"

echo "Waiting for both managed servers to reach STARTED..."
if ! wait_for_servers 90; then
  echo "ERROR: managed servers did not all reach STARTED" >&2
  podman logs --tail 80 eap-primary >&2 || true
  podman logs --tail 80 eap-secondary >&2 || true
  exit 1
fi

echo
echo "Domain is ready (Artemis active/passive shared-store)."
echo "  Admin console : http://localhost:9990  (admin / ${ADMIN_PASSWORD})"
echo "  LIVE  (use for JMS UI) : http://localhost:8080/artemis-ha-demo/"
echo "  BACKUP node HTTP       : http://localhost:8081/  (broker passive until failover)"
echo "  Shared store           : ${SHARED_DIR}"
echo
echo "Deploy the Artemis demo:  ./scripts/deploy-app.sh"
echo "Check status with:        ./scripts/status.sh"
