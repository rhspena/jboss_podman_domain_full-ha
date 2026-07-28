#!/usr/bin/env bash
# Build and deploy artemis-ha-demo.
# Default: LIVE server group only (backup is passive under shared-store HA and
# does not bind DefaultJMSConnectionFactory until failover).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${ROOT}/app/artemis-ha-demo"
WAR="${APP_DIR}/target/artemis-ha-demo.war"
ADMIN_USER="${EAP_ADMIN_USER:-admin}"
ADMIN_PASSWORD="${EAP_ADMIN_PASSWORD:-Admin#2024}"
CONTAINER="${EAP_PRIMARY_CONTAINER:-eap-primary}"
# DEPLOY_BACKUP=1 also targets artemis-backup-group (only after failover / when active)
DEPLOY_BACKUP="${DEPLOY_BACKUP:-0}"

if ! podman container exists "${CONTAINER}" 2>/dev/null \
   || [[ "$(podman inspect -f '{{.State.Running}}' "${CONTAINER}" 2>/dev/null || echo false)" != "true" ]]; then
  echo "ERROR: ${CONTAINER} is not running (Domain Controller lives there)." >&2
  echo "Do NOT podman-stop eap-primary for failover — that removes the DC and blocks deploy." >&2
  echo "Use: ./scripts/failover-demo.sh   (stops only server-primary via CLI)" >&2
  echo "Or start the stack again: ./scripts/start.sh" >&2
  exit 1
fi

echo "Building ${APP_DIR} ..."
mvn -f "${APP_DIR}/pom.xml" -q -DskipTests clean package

if [[ ! -f "${WAR}" ]]; then
  echo "ERROR: WAR not found at ${WAR}" >&2
  exit 1
fi

echo "Copying WAR into ${CONTAINER} ..."
podman cp "${WAR}" "${CONTAINER}:/tmp/artemis-ha-demo.war"

# Note: do not use the name GROUPS — it is a readonly bash builtin array.
TARGET_SGS="artemis-live-group"
if [[ "${DEPLOY_BACKUP}" == "1" ]]; then
  TARGET_SGS="artemis-live-group,artemis-backup-group"
fi

echo "Deploying to ${TARGET_SGS} ..."
# Remove from all groups + content repo so a new WAR can be uploaded
podman exec "${CONTAINER}" /opt/eap/bin/jboss-cli.sh --connect \
  --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
  --command="undeploy artemis-ha-demo.war --all-relevant-server-groups" >/dev/null 2>&1 || true

# Non-interactive CLI wants server-groups in square brackets
podman exec "${CONTAINER}" /opt/eap/bin/jboss-cli.sh --connect \
  --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
  --command="deploy /tmp/artemis-ha-demo.war --server-groups=[${TARGET_SGS}]"

echo
echo "Deployed JSF demo (use LIVE node for JMS while primary is up):"
echo "  Send / Monitor : http://localhost:8080/artemis-ha-demo/send.xhtml"
echo "  Backup HTTP    : http://localhost:8081/artemis-ha-demo/ (broker passive until failover)"
echo "  After failover : DEPLOY_BACKUP=1 ./scripts/deploy-app.sh"
