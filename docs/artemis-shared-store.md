# Artemis shared-store live / backup (active–passive)

## Answer in one line

Yes — with this design Artemis is **active / passive**: **one live** broker owns the
shared journal; the **backup** is passive until failover.

## Topology

```
  data/artemis-shared/  (project folder)
       │
       ├──────────────────┬──────────────────┐
       ▼                  ▼                  │
  eap-primary        eap-secondary           │
  server-primary     server-secondary        │
  profile:           profile:                │
  full-ha-live       full-ha-backup          │
  shared-store-      shared-store-           │
  primary (LIVE)     secondary (BACKUP)      │
  :8080              :8081                   │
       │                  │                  │
       └──── /var/lib/artemis-shared ────────┘
```

| Node | Server group | Artemis role |
| --- | --- | --- |
| primary (`:8080`) | `artemis-live-group` | **LIVE** — accepts JMS |
| secondary (`:8081`) | `artemis-backup-group` | **BACKUP** — passive until live fails |

Shared directories (mounted into both containers):

- `data/artemis-shared/journal`
- `data/artemis-shared/bindings`
- `data/artemis-shared/largemessages`
- `data/artemis-shared/paging`

## How this differs from redistribution

| Redistribution (two actives) | Shared-store live/backup |
| --- | --- |
| Two journals | **One** journal |
| Messages can sit on either node | Messages always on the shared store |
| Browse is per local broker | Browse the **live** → see the logical queue |
| Scale-out consumers | Failover HA |

## Using the demo UI

1. Prefer **http://localhost:8080/artemis-ha-demo/** while primary is live.
2. Backup HTTP may be up, but the broker is **not active** for normal JMS until failover.
3. `./scripts/deploy-app.sh` deploys to the **live** group only.

## Failover (lab)

**Do not** `podman stop eap-primary`. That container runs the **Domain Controller**.
Stopping it leaves secondary reconnecting forever and blocks `deploy-app.sh`
(`DEPLOY_BACKUP=1` still talks to the DC on primary).

Correct demo:

```bash
# both containers must be running
./scripts/failover-demo.sh
# → stops only managed server server-primary
# → waits for AMQ221010 / active=true on secondary
# → deploys the app to artemis-backup-group
# → use http://localhost:8081/artemis-ha-demo/
```

Or manually:

```bash
podman exec eap-primary /opt/eap/bin/jboss-cli.sh --connect \
  --user=admin --password='Admin#2024' \
  --command='/host=primary/server-config=server-primary:stop'

# wait until secondary Artemis is active, then:
DEPLOY_BACKUP=1 ./scripts/deploy-app.sh
```

Failback (optional): start `server-primary` again; with `allow-failback=true` the
live broker can reclaim the shared store.

## Apply

```bash
./scripts/build.sh    # if domain/host XML changed
./scripts/start.sh    # mounts data/artemis-shared with :z (shared SELinux)
./scripts/deploy-app.sh
```

### Lab note: `DefaultJMSConnectionFactory`

EE `@Inject JMSContext` depends on `java:jboss/DefaultJMSConnectionFactory` as a
**primary** JNDI binder. Keep pooled CF entries ordered as:

`java:jboss/DefaultJMSConnectionFactory java:/JmsXA`

(If `java:/JmsXA` is first, DefaultJMS is only an alias and deploy fails with
missing `jboss.naming.context.java.jboss.DefaultJMSConnectionFactory`.)

### Lab note: volume permissions

If Artemis logs `AMQ222141` / `Permission denied` on `server.lock`, the shared
volume is not writable inside the container (often SELinux `:Z` vs `:z`).
`scripts/start.sh` uses `:U,z` and clears stale locks. Prefer **`:z`** so both
containers share the label.

## Failover notes (lab)

- `failover-on-server-shutdown=true` on the live policy helps when the live server stops cleanly.
- This lab uses a local bind-mount (fine for learning). Production shared store needs storage
  with proper locking (see Artemis / EAP HA docs for NFS requirements).
- Do **not** run two lives against the same journal.
