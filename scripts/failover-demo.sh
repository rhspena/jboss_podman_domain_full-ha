#!/usr/bin/env bash
# Demo Artemis shared-store failover WITHOUT killing the Domain Controller.
#
# Wrong:  podman stop eap-primary   # takes down DC → can't deploy; HC reconnect storms
# Right:  stop only managed server server-primary via CLI (this script)
#
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADMIN_USER="${EAP_ADMIN_USER:-admin}"
ADMIN_PASSWORD="${EAP_ADMIN_PASSWORD:-Admin#2024}"
PRIMARY="${EAP_PRIMARY_CONTAINER:-eap-primary}"
SECONDARY="${EAP_SECONDARY_CONTAINER:-eap-secondary}"

cli_primary() {
  podman exec "${PRIMARY}" /opt/eap/bin/jboss-cli.sh --connect \
    --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
    --command="$1"
}

cli_secondary_local() {
  podman exec "${SECONDARY}" /opt/eap/bin/jboss-cli.sh --connect \
    --controller=127.0.0.1:9990 \
    --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
    --command="$1"
}

if ! podman container exists "${PRIMARY}" 2>/dev/null \
   || [[ "$(podman inspect -f '{{.State.Running}}' "${PRIMARY}")" != "true" ]]; then
  echo "ERROR: ${PRIMARY} must be running (it hosts the Domain Controller)." >&2
  echo "If you already stopped it, start it again: podman start ${PRIMARY}" >&2
  echo "Then re-run this script, or use: ./scripts/start.sh" >&2
  exit 1
fi
if ! podman container exists "${SECONDARY}" 2>/dev/null \
   || [[ "$(podman inspect -f '{{.State.Running}}' "${SECONDARY}")" != "true" ]]; then
  echo "ERROR: ${SECONDARY} must be running." >&2
  exit 1
fi

echo "=== Before ==="
cli_primary '/host=primary/server=server-primary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' || true
cli_primary '/host=secondary/server=server-secondary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' || true

echo
echo "Stopping LIVE managed server server-primary (Domain Controller stays up)..."
cli_primary '/host=primary/server-config=server-primary:stop'

echo "Waiting for BACKUP Artemis to become active on secondary..."
for i in $(seq 1 60); do
  active="$(cli_primary '/host=secondary/server=server-secondary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' 2>/dev/null || true)"
  if echo "${active}" | grep -q '"result" => true'; then
    echo "BACKUP is active."
    break
  fi
  # Fallback: local HC on secondary (still works if domain ops are slow)
  active2="$(cli_secondary_local '/host=secondary/server=server-secondary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' 2>/dev/null || true)"
  if echo "${active2}" | grep -q '"result" => true'; then
    echo "BACKUP is active (via secondary HC)."
    break
  fi
  sleep 2
  if [[ "${i}" -eq 60 ]]; then
    echo "ERROR: backup did not activate in time. Check secondary server.log for AMQ221010." >&2
    exit 1
  fi
done

echo
echo "Deploying demo to artemis-backup-group (broker is active now)..."
DEPLOY_BACKUP=1 "${ROOT}/scripts/deploy-app.sh"

echo
echo "Failover demo ready:"
echo "  UI on BACKUP : http://localhost:8081/artemis-ha-demo/send.xhtml"
echo "  (primary HTTP :8080 is down until you start server-primary again)"
echo
echo "Failback (optional):"
echo "  podman exec ${PRIMARY} /opt/eap/bin/jboss-cli.sh --connect \\"
echo "    --user=${ADMIN_USER} --password='***' \\"
echo "    --command='/host=primary/server-config=server-primary:start'"
