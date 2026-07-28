# JBoss EAP 8 — Podman domain mode (full-ha / Artemis AMQ)

Two Podman containers form a managed domain with a single configuration point
(`domain.xml` on the Domain Controller). Artemis runs **shared-store live/backup**
(active/passive) with a project-local shared journal volume.

> **Deep dive:**
> - [docs/artemis-shared-store.md](docs/artemis-shared-store.md) — **current** active/passive shared-store HA  
> - [docs/messaging-ha-and-http.md](docs/messaging-ha-and-http.md) — redistribution vs shared store vs mod_cluster  
> - [docs/CHANGELOG.md](docs/CHANGELOG.md) — update history

## Topology

```
                    ┌─────────────────────────────────────┐
                    │  eap-primary                        │
                    │  • Domain Controller                │
                    │  • server-primary                   │
                    │  • Artemis LIVE (shared-store)      │
                    │  HTTP :8080  Mgmt :9990             │
                    └──────────┬──────────────────────────┘
                               │ domain mgmt + shared volume
                    ┌──────────▼──────────────────────────┐
                    │  eap-secondary                      │
                    │  • server-secondary                 │
                    │  • Artemis BACKUP (passive)         │
                    │  HTTP :8081                         │
                    └─────────────────────────────────────┘
                               ▲
                    data/artemis-shared (journal/bindings/…)
```

| Piece | Value |
| --- | --- |
| Product | JBoss EAP 8.1 Update 7 |
| Mode | Domain |
| LIVE server group | `artemis-live-group` → profile `full-ha-live` (`shared-store-primary`) |
| BACKUP server group | `artemis-backup-group` → profile `full-ha-backup` (`shared-store-secondary`) |
| Artemis HA | **Active / passive** shared-store (`data/artemis-shared`) |
| Discovery | JGroups **TCPPING** |
| Admin | `admin` / `Admin#2024` |
| App (JMS guest) | `guest` / `Guest#2024` |

## Prerequisites

- Podman 4+ (tested with 5.x)
- Maven 3.8+ (to build the demo app)
- `jboss-eap-8.1.7.zip` (patched install; `./scripts/build.sh` can package
  `/opt/MW/jboss/jboss-eap-8.1` if that tree is already updated)
- Optional: `./scripts/patch-eap-mw.sh` extracts `jboss-eap-8.1.0.zip` and
  offline-updates it with `jboss-eap-8.1.7-maven-repository.zip` under
  `/opt/MW/jboss/jboss-eap-8.1`

## Quick start

```bash
chmod +x scripts/*.sh
./scripts/build.sh
./scripts/start.sh
./scripts/deploy-app.sh
./scripts/status.sh
```

Or with Compose (image must already be built):

```bash
./scripts/build.sh
podman compose up -d
./scripts/deploy-app.sh
```

Stop:

```bash
./scripts/stop.sh
# or: podman compose down
```

## Endpoints

| URL | Purpose |
| --- | --- |
| http://localhost:9990 | Admin console (primary / Domain Controller) |
| http://localhost:8080 | HTTP on `server-primary` |
| http://localhost:8081 | HTTP on `server-secondary` |
| http://localhost:8080/artemis-ha-demo/send.xhtml | Send messages to `DemoQueue` |
| http://localhost:8080/artemis-ha-demo/monitor.xhtml | Browse / mark as read / consume |

## Sample application (`app/artemis-ha-demo`)

JSF web app with two pages against the **LIVE** Artemis broker (shared-store):

| Page | URL | Purpose |
| --- | --- | --- |
| Send | `/artemis-ha-demo/send.xhtml` | Produce messages onto `DemoQueue` |
| Monitor | `/artemis-ha-demo/monitor.xhtml` | Browse pending messages, **mark as read**, discard, or consume |

**Mark as read** moves a message from `DemoQueue` → `DemoQueue.Read`.

Each EAP server participates in **Artemis shared-store HA**:

- **LIVE** (`:8080`, `artemis-live-group`) — active broker, use for send/monitor  
- **BACKUP** (`:8081`, `artemis-backup-group`) — passive until failover  
- Shared journal: `data/artemis-shared` → `/var/lib/artemis-shared` in both containers  
  (Podman mount uses **`:z`** — shared SELinux label; do **not** use `:Z`, which is private to one container)  

Details: [docs/artemis-shared-store.md](docs/artemis-shared-store.md).

Deploy to the **live** server group (default):

```bash
./scripts/deploy-app.sh
```

Then open the LIVE UI:

- http://localhost:8080/artemis-ha-demo/send.xhtml
- http://localhost:8080/artemis-ha-demo/monitor.xhtml

### Failover demo

**Do not** `podman stop eap-primary` — that container hosts the Domain Controller.
Stopping it blocks domain deploy and leaves the secondary HC reconnecting.

Use the helper instead (stops only managed server `server-primary`):

```bash
./scripts/failover-demo.sh
# → backup Artemis activates, app deploys to artemis-backup-group
# → http://localhost:8081/artemis-ha-demo/
```

See [docs/artemis-shared-store.md](docs/artemis-shared-store.md) for manual CLI steps and failback.

## Artemis / HTTP clustering (short)

| Mechanism | Role |
| --- | --- |
| Domain + server groups | Shared **config** and **deployments** |
| **Shared-store live/backup** | One journal, **active/passive** broker HA (**current lab**) |
| Artemis redistribution (two actives) | Alternate model — see messaging-ha doc |
| **mod_cluster** (Apache httpd) | HTTP sticky front end — does **not** merge broker browse |

## Useful CLI checks

```bash
# Hosts registered with the domain
/:read-children-names(child-type=host)

# Server status
/host=primary/server-config=server-primary:read-attribute(name=status)
/host=secondary/server-config=server-secondary:read-attribute(name=status)

# Messaging subsystem on a running server
/host=primary/server=server-primary/subsystem=messaging-activemq:read-resource
```

## Files

| Path | Role |
| --- | --- |
| `Containerfile` | EAP 8 image (primary + secondary roles) |
| `config/domain.xml` | Central domain config (full-ha + TCPPING) |
| `config/host-primary.xml` | Domain Controller + `server-primary` |
| `config/host-secondary.xml` | Secondary HC + Elytron auth + `server-secondary` |
| `app/artemis-ha-demo` | JSF send/monitor WAR |
| `docs/artemis-shared-store.md` | Current active/passive shared-store design |
| `docs/messaging-ha-and-http.md` | Messaging HA models + mod_cluster notes |
| `docs/CHANGELOG.md` | Lab update history |
| `data/artemis-shared/` | Shared Artemis journal (mounted into both containers) |
| `scripts/*` | Build, start, deploy, failover-demo, status, patch-eap-mw |
| `compose.yaml` | Optional `podman compose` stack |
