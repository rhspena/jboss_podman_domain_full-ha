#!/usr/bin/env bash
# Show container and domain topology status
set -euo pipefail

ADMIN_USER="${EAP_ADMIN_USER:-admin}"
ADMIN_PASSWORD="${EAP_ADMIN_PASSWORD:-Admin#2024}"

cli() {
  podman exec eap-primary /opt/eap/bin/jboss-cli.sh --connect \
    --user="${ADMIN_USER}" --password="${ADMIN_PASSWORD}" \
    --command="$1"
}

echo "=== Containers ==="
podman ps -a --filter name=eap- --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}' || true
echo

if ! podman container exists eap-primary 2>/dev/null; then
  echo "eap-primary is not running."
  exit 0
fi

echo "=== Domain hosts ==="
cli ':read-children-names(child-type=host)' || echo "(CLI not ready yet)"
echo
echo "=== Server status ==="
cli '/host=primary/server-config=server-primary:read-attribute(name=status)' || true
cli '/host=secondary/server-config=server-secondary:read-attribute(name=status)' || true
echo
echo "=== Artemis active? (LIVE node) ==="
cli '/host=primary/server=server-primary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' || true
echo
echo "=== Artemis active? (BACKUP node — often false until failover) ==="
cli '/host=secondary/server=server-secondary/subsystem=messaging-activemq/server=default:read-attribute(name=active)' || true
echo
echo "=== Deployments ==="
cli '/server-group=artemis-live-group:read-children-names(child-type=deployment)' || true
cli '/server-group=artemis-backup-group:read-children-names(child-type=deployment)' || true
