#!/usr/bin/env bash
# Entrypoint for EAP 8 domain primary (DC+HC) or secondary (HC) containers.
set -euo pipefail

EAP_HOME="${EAP_HOME:-/opt/eap}"
EAP_ROLE="${EAP_ROLE:-primary}"
BIND_ADDRESS="${BIND_ADDRESS:-0.0.0.0}"
PRIMARY_ADDRESS="${PRIMARY_ADDRESS:-eap-primary}"
PRIMARY_PORT="${PRIMARY_PORT:-9990}"
MESSAGING_CLUSTER_PASSWORD="${MESSAGING_CLUSTER_PASSWORD:-ClusterPassword1!}"
TCPPING_INITIAL_HOSTS="${TCPPING_INITIAL_HOSTS:-eap-primary[7600],eap-secondary[7600]}"
ARTEMIS_SHARED="${ARTEMIS_SHARED:-/var/lib/artemis-shared}"

# Unique node ids are required for clustering / transactions across hosts
NODE_ID="${NODE_ID:-${EAP_ROLE}}"
TX_NODE_ID="${TX_NODE_ID:-${EAP_ROLE}}"

# JGroups cannot bind to 0.0.0.0 — use the container's real address
if [[ "${BIND_ADDRESS}" == "0.0.0.0" || "${BIND_ADDRESS}" == "::" ]]; then
  PRIVATE_ADDRESS="$(hostname -i 2>/dev/null | awk '{print $1}')"
  if [[ -z "${PRIVATE_ADDRESS}" || "${PRIVATE_ADDRESS}" == "127.0.0.1" ]]; then
    PRIVATE_ADDRESS="$(getent hosts "$(hostname)" | awk '{print $1}' | head -1)"
  fi
  if [[ -z "${PRIVATE_ADDRESS}" ]]; then
    echo "WARN: could not resolve container IP; falling back to 127.0.0.1" >&2
    PRIVATE_ADDRESS="127.0.0.1"
  fi
else
  PRIVATE_ADDRESS="${BIND_ADDRESS}"
fi

case "${EAP_ROLE}" in
  primary)
    HOST_CONFIG="host-primary.xml"
    ARTEMIS_ROLE="LIVE (shared-store-primary)"
    ;;
  secondary)
    HOST_CONFIG="host-secondary.xml"
    ARTEMIS_ROLE="BACKUP (shared-store-secondary, passive until failover)"
    ;;
  *)
    echo "ERROR: EAP_ROLE must be 'primary' or 'secondary' (got: ${EAP_ROLE})" >&2
    exit 1
    ;;
esac

# Ensure shared-store directories exist (volume mount)
mkdir -p \
  "${ARTEMIS_SHARED}/journal" \
  "${ARTEMIS_SHARED}/bindings" \
  "${ARTEMIS_SHARED}/largemessages" \
  "${ARTEMIS_SHARED}/paging" \
  || true

echo "========================================================================="
echo " JBoss EAP 8 domain container"
echo " Role            : ${EAP_ROLE}"
echo " Host config     : ${HOST_CONFIG}"
echo " Artemis HA      : ${ARTEMIS_ROLE}"
echo " Shared store    : ${ARTEMIS_SHARED}"
echo " Public bind     : ${BIND_ADDRESS}"
echo " Private/JGroups : ${PRIVATE_ADDRESS}"
echo " Domain primary  : ${PRIMARY_ADDRESS}:${PRIMARY_PORT}"
echo " JGroups TCPPING : ${TCPPING_INITIAL_HOSTS}"
echo "========================================================================="

exec "${EAP_HOME}/bin/domain.sh" \
  --host-config="${HOST_CONFIG}" \
  -b="${BIND_ADDRESS}" \
  -bmanagement="${BIND_ADDRESS}" \
  -bprivate="${PRIVATE_ADDRESS}" \
  -bunsecure="${BIND_ADDRESS}" \
  -Djboss.domain.primary.address="${PRIMARY_ADDRESS}" \
  -Djboss.domain.primary.port="${PRIMARY_PORT}" \
  -Djboss.messaging.cluster.password="${MESSAGING_CLUSTER_PASSWORD}" \
  -Djgroups.tcpping.initial_hosts="${TCPPING_INITIAL_HOSTS}" \
  -Djgroups.bind_addr="${PRIVATE_ADDRESS}" \
  -Djboss.node.name="${NODE_ID}" \
  -Djboss.tx.node.id="${TX_NODE_ID}" \
  -Djava.net.preferIPv4Stack=true \
  "$@"
