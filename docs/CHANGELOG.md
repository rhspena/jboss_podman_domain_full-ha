# Lab updates

Chronological notes for this repository (EAP 8 Podman domain / Artemis HA).

## 2026-07-24 — Failover demo (keep Domain Controller up)

- **Wrong:** `podman stop eap-primary` — kills the DC; `deploy-app.sh` / `DEPLOY_BACKUP=1`
  cannot run; secondary HC reconnects forever; app was never on backup group → `:8081` 404.
- **Right:** stop only managed server `server-primary` via CLI, wait for
  `AMQ221010` / `active=true` on secondary, then deploy to `artemis-backup-group`.
- Added `scripts/failover-demo.sh` and documented in README +
  [artemis-shared-store.md](artemis-shared-store.md).

## 2026-07-24 — Upgrade to EAP 8.1 Update 7

- Host install: extract `jboss-eap-8.1.0.zip` under `/opt/MW/jboss/jboss-eap-8.1`,
  then offline update with `jboss-eap-8.1.7-maven-repository.zip` via
  `jboss-eap-installation-manager.sh update perform --offline`.
- Lab image/build now consume `jboss-eap-8.1.7.zip` (packaged from the patched tree).
- `domain.xml` subsystem namespaces bumped for 8.1 (`messaging-activemq:17.0`,
  `remoting:7.0` + endpoint, `io:4.0`, `datasources:7.2`, etc.).
- Demo BOM: `jboss-eap-ee-with-tools` → `8.1.7.GA-redhat-00004`.

## 2026-07-24 — DefaultJMSConnectionFactory binding

- Deploy failed with missing `jboss.naming.context.java.jboss.DefaultJMSConnectionFactory`.
- Cause: with `entries="java:/JmsXA java:jboss/DefaultJMSConnectionFactory"`, IronJacamar
  treats DefaultJMS as an **alias**. The alias log appears, but the MSC naming service
  EE needs for `@Inject JMSContext` is not installed.
- Fix: put DefaultJMS **first** so it is the primary binder:
  `entries="java:jboss/DefaultJMSConnectionFactory java:/JmsXA"`.
- Shared volume SELinux must use **`:z`** (shared), not private `:Z`, or LIVE never
  starts and no CF binds at all.
- `deploy-app.sh` targets **live group only** by default (backup is passive and has
  no JMS bindings until failover). Use `DEPLOY_BACKUP=1` after failover.

## 2026-07-24 — Artemis shared-store live/backup (active/passive)

### Design change

- Replaced two-active + redistribution posture with **shared-store HA**:
  - `full-ha-live` + `shared-store-primary` → `artemis-live-group` / `server-primary`
  - `full-ha-backup` + `shared-store-secondary` → `artemis-backup-group` / `server-secondary`
- Shared volume: project `data/artemis-shared` → `/var/lib/artemis-shared` on both Podman containers
- Journal type `NIO` for friendlier shared filesystem behaviour in the lab
- Deploy script targets **live** server group (backup after failover via `DEPLOY_BACKUP=1`)
- Docs: [artemis-shared-store.md](artemis-shared-store.md)

### Behaviour

- **One logical broker / one journal**
- LIVE accepts JMS (use `:8080` for the demo UI)
- BACKUP is passive until failover; then it activates the **same** store

### Apply

```bash
./scripts/build.sh
./scripts/start.sh
./scripts/deploy-app.sh
```

---

## 2026-07-24 — Documentation + redistribution experiments

- Added [messaging-ha-and-http.md](messaging-ha-and-http.md) covering redistribution vs
  shared store vs external AMQ, and why mod_cluster does not unify queue browse.
- Temporarily used ON_DEMAND redistribution (two active brokers); **superseded** by
  shared-store active/passive above.
- JSF client-side state saving + `view-expired.xhtml`; safer browse error handling.
- Explicitly skipped Apache httpd/mod_cluster for UI purposes.
