# Messaging HA models, queue visibility, and HTTP front ends

This document explains how Artemis behaves in this EAP 8 **domain / full-ha**
Podman lab, why the demo queues look “per node”, what **redistribution** and
**live/backup + shared store** mean, and how an **Apache HTTP** front end
(**mod_cluster** / **mod_proxy_cluster**) relates to Undertow — including why
that does **not** by itself give a single UI that sees every message on every
broker.

---

## 1. What you have today

```
  Browser ──► :8080 ──► eap-primary   (Undertow + Artemis broker A + journal A)
  Browser ──► :8081 ──► eap-secondary (Undertow + Artemis broker B + journal B)

  Domain Controller on primary → one domain.xml for both servers
  Server group: other-server-group → profile full-ha
```

Important separation of concerns:

| Layer | Shared across nodes? | Notes |
| --- | --- | --- |
| **Domain config** (`domain.xml`) | Yes | Single point of configuration |
| **Deployments** | Yes (server group) | One `deploy` → both servers |
| **HTTP sessions (JSF)** | No (unless clustered + sticky LB) | Each node has its own session by default |
| **Embedded Artemis broker** | No — one broker **per** server | Same queue *names*, separate *stores* |
| **DemoQueue messages (current lab)** | Yes — one shared journal | **Shared-store live/backup** (see [artemis-shared-store.md](artemis-shared-store.md)) |

So: **same JNDI name** (`java:/jms/queue/DemoQueue`) on both nodes does **not**
mean one shared pile of messages. It means each broker has a queue with that
name.

Current demo settings (see `config/domain.xml`):

- Artemis cluster connection `my-cluster` (default **message load-balancing
  ON_DEMAND**)
- Address setting `#` with `redistribution-delay="1000"` (inherited by
  `DemoQueue` / `DemoQueue.Read`)

Messages can therefore move to a node that has a consumer. The JSF monitor
still lists only what sits on **this** broker at browse time.

---

## 2. Three ways to think about “shared JMS”

### A. Embedded Artemis **cluster** (scale-out / redistribution)

- Two (or more) **active** brokers.
- Each has its **own** journal.
- Cluster links them (here via JGroups / `http-connector`).
- With load-balancing / **redistribution** enabled, messages can move toward a
  node that has a **consumer**.
- Good for: consuming MDBs/apps on any node, horizontal scale.
- Not the same as: one disk, one copy of every message.

### B. Artemis **live / backup + shared store** (failover / true shared disk)

- **One logical broker**.
- **Live** alone owns the journal and serves clients.
- **Backup** is passive; on live failure it activates and opens the **same**
  store.
- You pass both containers a **shared volume** (journal, bindings, paging).
- That volume is for **active–passive** use — **not** two actives writing the
  same files (that corrupts the journal).

```
   Clients ──► Live ──► shared volume (journal/bindings/paging)
                 │
                 │ failover
                 ▼
              Backup (was standby; now opens same volume)
```

| Shared folder? | Both “read the queue files”? |
| --- | --- |
| Yes — mount the same dir | Only the **live** may use it actively; backup waits |

This is the “true shared” story for **HA failover**, not for two concurrent
monitor UIs both browsing as active brokers.

### C. **External AMQ Broker** cluster

- EAP nodes are JMS *clients* of a remote Artemis/AMQ cluster.
- Sharing and HA live in the broker tier; EAP stays simpler.
- Common in production.

---

## 3. Option: redistribution back on (clustered consumers)

### What redistribution does

With redistribution enabled (typical defaults in stock `full-ha`):

1. You send a message on node A → it is stored in **A’s** journal first.
2. If node B has a **consumer** (MDB, `JMSConsumer`, etc.) and A does not (or
   balancing decides so), Artemis can **move** (redistribute) the message to B.
3. Consumers on any node can therefore drain the logical queue name without
   caring which node originally accepted the produce.

Rough picture:

```
  Produce on primary ──► journal A
                            │  redistribution (if consumer elsewhere)
                            ▼
  MDB/consumer on secondary ◄── message delivered on B
```

Useful when:

- MDBs run on both nodes and you want work shared.
- You care that **someone** consumes, not **which UI** lists the backlog.

### Why “browse all from one UI” is still awkward

`QueueBrowser` / our monitor page does:

```text
open browser on THE LOCAL broker → list messages in THAT broker’s queue
```

It does **not** call a cluster-wide “list every message on every node” API.

So with redistribution **on**:

| Action | What you see |
| --- | --- |
| Open monitor on primary | Pending messages **currently sitting on primary’s broker** |
| Open monitor on secondary | Pending messages **currently sitting on secondary’s broker** |
| Message already redistributed to the other node | **Disappears** from this node’s browse (it moved) |
| No consumer anywhere | Message usually stays where it was produced; other node’s browse still empty |

There is no built-in “god view” that merges both journals into one HTML table
just because the queue **name** is the same.

Ways people *do* get a unified backlog view:

1. **Always consume on one node** (or pin the monitor) and enable redistribution
   so leftovers drain toward that consumer — browse that node.
2. **Management / ops tooling** (CLI, Jolokia, custom code) that queries **both**
   brokers and merges results in the app.
3. **Shared-store live/backup** or **external AMQ** — one active store to look at
   (different HA model).
4. **Don’t use browse for ops** — use metrics, DLQ, and consumer apps.

Redistribution optimizes **consumption**, not **multi-broker browse UX**.

---

## 4. Apache HTTP in front of Undertow — the name is **mod_cluster**

What you are remembering is almost certainly:

- Classic: **mod_cluster** (Apache HTTP Server + EAP workers over AJP/HTTP)
- Newer httpd naming: **mod_proxy_cluster** (same family of ideas)

EAP `full-ha` already includes the **modcluster** subsystem on the workers
(advertise + AJP listener). There is also a domain **`load-balancer`** profile
that can run an Undertow mod_cluster manager, but the classic pattern is:

```
  Browser
     │
     ▼
  Apache httpd  (+ mod_cluster / mod_proxy_cluster)
     │         sticky sessions (JSF!)
     ├──► EAP node 1  Undertow :8080 / AJP :8009
     └──► EAP node 2  Undertow :8080 / AJP :8009
```

### What the front end **does** give you

- **One URL** (e.g. `http://localhost/artemis-ha-demo/`) instead of `:8080` vs `:8081`
- Load balancing across Undertow instances
- **Sticky sessions** (session affinity) so JSF ViewState / `JSESSIONID` stay
  on one node — avoids many `ViewExpiredException` issues when hopping nodes
- Health-aware routing (workers advertise; bad nodes dropped)

That matches “consume the HTTP Undertow cluster” as an **HTTP** cluster.

### What it does **not** give you

**mod_cluster does not merge Artemis brokers.**

Each HTTP request is still handled by **one** EAP JVM → **one** local Artemis.
The monitor page on that request still browses **that** broker only.

```
  httpd sticky → node 2 → monitor.xhtml → QueueBrowser on broker B only
```

So:

| Goal | Solved by mod_cluster? |
| --- | --- |
| Single web entrypoint | Yes |
| Sticky JSF sessions | Yes (with correct stickiness) |
| One UI listing all messages on all brokers | **No** (needs redistribution+design, aggregation, or shared-store/external AMQ) |

Think of it as:

- **mod_cluster** = cluster the **web tier** (Undertow)
- **Artemis cluster / redistribution** = move **messages** between **brokers**
- **Shared store live/backup** = one **disk**, one active broker

They compose; they are not substitutes.

---

## 5. Putting it together (decision guide)

| You want… | Prefer… |
| --- | --- |
| Simple demo with predictable local browse | Temporarily set LB OFF / `redistribution-delay=-1` (previous lab experiment) |
| MDBs on any node drain the queue | **Current lab:** redistribution / load-balancing **ON** |
| One hostname for the web app | Apache **mod_cluster** (or Undertow LB profile) + sticky sessions |
| One UI that always sees “the” backlog | Aggregation code, or pin browse to one node + redistribution, or shared-store / external AMQ |
| Failover with one shared journal | Live/backup + **shared volume** (active–passive) |
| Production-style shared messaging | Often **external AMQ Broker** + EAP as client |

---

## 6. Live/backup + shared store (detail)

### Shared folder in Podman

Yes — you can bind the same host path into both containers, e.g.:

```text
/var/lib/artemis-shared/journal
/var/lib/artemis-shared/bindings
/var/lib/artemis-shared/paging
```

Mounted on both `eap-primary` and `eap-secondary`.

### Rules

1. Configure Artemis **HA policy = shared-store** with a defined live and backup
   (colocated backup on the peer is a common EAP pattern).
2. Only the live opens the store for read/write.
3. Use storage that supports proper file locking (NFS has documented Artemis
   requirements; a local laptop bind-mount is fine for learning only).
4. JMS clients should use HA connection logic (`ha=true`, reconnect) so they
   follow the new live after failover.

### Not the same as

“Both domain servers are active and both UIs browse the same files.”  
After failover you still have **one** active broker; the other is (or becomes)
backup.

---

## 7. This lab’s demo app behaviour

| Page | Behaviour |
| --- | --- |
| Send | Produces to **local** `DemoQueue` |
| Monitor | Browses **local** pending / read queues |
| Mark as read | Local move `DemoQueue` → `DemoQueue.Read` |

With current settings (**redistribution on**), produce on either node; messages
may move if the other node has a consumer. Monitor always shows the **local**
broker snapshot only:

- Primary: `http://localhost:8080/artemis-ha-demo/`
- Secondary: `http://localhost:8081/artemis-ha-demo/`

JSF: client-side state saving + view-expired redirect reduce errors when
switching nodes; sticky httpd would help further if you add mod_cluster.

---

## 8. Related files in this repo

| Path | Relevance |
| --- | --- |
| `config/domain.xml` | `full-ha` messaging, cluster connection, DemoQueue, modcluster subsystem, `load-balancer` profile |
| `app/artemis-ha-demo` | JSF send/monitor against local broker |
| `README.md` | Quick start and endpoints |
| `compose.yaml` / `scripts/*` | Podman topology |

---

## 9. Possible next steps (not implemented until requested)

1. ~~Re-enable Artemis redistribution~~ **Done** (default ON_DEMAND + delay 1000).
2. Add an **httpd + mod_cluster** container — skipped unless HTTP sticky UX is needed
   (does not unify queue browse).
3. Prototype **shared-store live/backup** with a Podman volume (learning setup).
4. Enhance the monitor to **aggregate** browse results from both nodes via
   management API or a small sidecar (true “browse all” UI on top of two brokers).

Item (4) or (3) is what you need for a single backlog view — **not** mod_cluster.
