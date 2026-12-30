# PRD: Shard Mesh (multi-container deployment)

> **Status:** PARTIAL — Phase 3.3 (single-host mesh registry, topology, edge
> proxy, content packs, player routing) SHIPPED. Phase 4 (multi-container
> orchestration + edge shards) is not built.

> **For:** sub-agent implementation
> **Phase:** 1 -> 4 (per `world-building-arch.md` sec.11)
> **Depends on:** `prd-db.md` (adapter layer), `world-building-arch.md` sec.11 (deployment topology)
> **Unblocks:** the "4-5 dockers acting as one" deployment intent

## 1. Introduction/Overview

The original architecture intent is a mesh: several
`synmergia` server processes ("shards") running as separate
containers, coordinated by a shared registry, backed by shared
Postgres + Redis, presented to players as one world.

Today the codebase ships **Phase 1** (one Godot process, all
services autoloaded, in-process frame primitives). The shard
layer is *scaffolded* -- `ShardManager`, `CoordinatorService`,
`ShardParameters`, and the adapter bridges all exist -- but
nothing wires them for multi-container operation. This note is
the intent-vs-reality audit, the transport decision, and the
phased path to close the gap.

**Why this exists:** a Docker audit (PR #50 follow-up) asked
whether the image can run the dev env AND the game server as a
*shard*. Answer: the image runs a dev env and a single server;
it cannot run as a mesh shard without the work below.

## 2. Intent vs reality

| Concern | Intent (arch doc) | Reality today |
|---|---|---|
| Shard identity | Each container a distinct shard (`SHARD_ID`) | No env read; every process is `shard_1`/"Alpha" |
| Shared state | Postgres + Redis across shards | Engine defaults to `memory`; compose sets no backend; bridges default to `sqlite`/`inmemory` |
| Cross-shard bus | Coordinator routes events | `CoordinatorService` is in-process only, zero transport |
| Orchestrator | Julia `multi-iso` orchestrator | `MultiIsoService` DORMANT (not autoload, zero call sites); `julia-bridge/` has no compose service |
| Transport | Proxyable to an LB | ENet **UDP** server; no WebSocket *server*; nginx cannot front it |
| Scaling | N shards behind an LB | 5 fixed host port binds block `--scale`; nginx hardcodes one upstream |

### 2.1 The boot path today

`NetworkManager._ready` (game/core/autoload/network_manager.gd:107)
reads `START_MODE`; for `prod|headless|server` it calls
`_auto_start_server(GODOT_PORT or 9876)`. That is the whole
server boot. No shard identity, no coordinator registration, no
backend choice beyond what the env happens to carry.

### 2.2 Env surface the engine actually reads

Only these env vars are consumed anywhere in `game/`:

```
START_MODE  GODOT_PORT  STORAGE_BACKEND  CACHE_BACKEND
PG_BRIDGE_URL  REDIS_BRIDGE_URL
WEBHOOK_BRIDGE_URL  WEBHOOK_TRANSPORT_TIMEOUT_MS
PAYMENT_WEBHOOK_PROVIDER  ASYNC_MESH  VISTA_EYE_H  SYNMERGIA_SCAN_SEED
GODOT_PROBE_XVFB
```

There is **no** `SHARD_ID`, `SHARD_NAME`, `IS_PRIMARY`, or
`COORDINATOR_URL`. Compose sets `POSTGRES_*`/`REDIS_*` for the
bridge containers, but the *game* container never receives the
bridge URLs, so the adapters never leave memory.

### 2.3 The silent one: `DictStore` "default"

`ShardManager._load_shards` / `_persist_shard` and
`CoordinatorService._persist_state` write through
`DictStore.new()` with the default store name `"default"`.
`BackendFactory.boot_defaults()` registers every name in
`STORE_MANIFEST` -- but `"default"` is **not in that manifest**,
and `AdapterRegistry.get_persistence("default")` returns null.
`DictStore._ensure_store` then falls back to a *process-local*
`MemoryPersistenceStore`. So even with `STORAGE_BACKEND=postgres`,
shard and coordinator registries stay per-process and evaporate
on restart. This is a correctness bug for the mesh, independent
of the transport question.

## 3. The transport fork (decision required)

The mesh's transport decides everything downstream. Two options:

**Option A -- ENet (UDP) + L4 load balancer.**
Keep `ENetMultiplayerPeer`. Front the shards with an L4 (UDP)
proxy or per-shard address + a routing/redirect tier. Pros:
no engine change to the hot path; ENet is already the client
protocol. Cons: nginx (L7) cannot front it; sticky routing is
on us; browser clients cannot use raw UDP.

**Option B -- WebSocket server + nginx upgrade.**
Add a `WebSocketServer` in the engine (Godot 4 supports
`WebSocketMultiplayerPeer.create_server`). nginx proxies
`/ws/` with `Upgrade`/`Connection` headers. Pros: one L7 entry,
works for native + browser clients, standard LB. Cons: engine
work; WS overhead vs ENet.

**Recommendation:** Option B for the *edge* (nginx-fronted,
browser-capable), with Option A retained for native clients
that want ENet directly. The immediate slice below (identity +
shared state) is transport-agnostic and should land first --
it makes shards *distinct* and *persistent*, which both options
need.

## 4. Phased path

### Phase 0 -- Shard identity + shared state (this PR)

- **Identity:** read `SHARD_ID`/`SHARD_NAME`/`IS_PRIMARY`/
  `WORLD_SIZE_KM2`/`MAX_PLAYERS_PER_SHARD` at boot and call
  `ShardManager.configure()`; register with `CoordinatorService`.
- **Shared state:** register the `"default"` store in
  `BackendFactory`; set `STORAGE_BACKEND`/`CACHE_BACKEND` +
  bridge URLs in compose; install `psycopg`/`redis` in the image;
  run bridges on real backends.

Outcome: shards are distinct and persistent. Still single-node
for routing, but the foundation both transport options require.

### Phase 1 -- Cross-shard bus (this PR)

Give `CoordinatorService` a real transport (Redis pub/sub is the
natural fit -- Redis is already a compose service). Extract the
coordinator to its own process if contention warrants.

Shipped: the transport is a **swappable seam** (`game/core/mesh/`),
mirroring the payment-provider plugin law. `ShardBus` is the contract
(`subscribe`/`publish`/`poll`); `ShardBusRegistry` is the plugin board
(re-registering an id replaces it; `make_default` re-points), seeded
with `MemoryShardBus` so dev/CI are unchanged. `RedisShardBus` is the
cross-process transport over the redis-bridge sidecar.

The mailbox protocol: each bus instance has a self id (its shard id),
`publish(topic, message)` drops a JSON copy into the per-(subscriber,
topic) inbox list of every OTHER subscriber (the no-echo law), and
`poll(topic)` drains the self inbox. `CoordinatorService` publishes on
every `emit_cross_shard_event` and drains remote mail inside
`get_pending_events`, so remote events ride the same exactly-once path
as local emits. Transport selection is `SHARD_BUS_BACKEND`, defaulting
to follow `CACHE_BACKEND`; a failed Redis connect falls back to the
memory bus rather than failing the boot.

Outcome: separate shard processes can exchange cross-shard events. The
edge (LB + sticky routing) is still Phase 2.

### Phase 2 -- Edge transport

**Decision: Option B (WebSocket server + nginx L7).** Option A (ENet
+ L4) is retained for native clients that want UDP directly, but the
*edge* is websocket: one nginx entry, browser-capable, standard LB.

Shipped: `NetworkManager` selects the server transport from
`EDGE_TRANSPORT` (`enet` default, `websocket`; aliases `ws`/`wss`,
case-insensitive; unknown values fall back to `enet` with a warn).
`_make_server_peer(port)` builds the matching `MultiplayerPeer` --
`ENetMultiplayerPeer.create_server` or
`WebSocketMultiplayerPeer.create_server` -- and `start_server` /
`connect_to_server` ride it unchanged. The client path already spoke
websocket for browser builds; a mesh now routes native clients there
too, so one L7 entry serves both.

nginx: the `upstream godot` block carries `ip_hash` (sticky routing,
so a websocket upgrade and the client's follow-up requests land on the
same shard). `GODOT_UPSTREAM` is now a comma/space list; the entrypoint
expands it into one `server` line per shard. A single-container deploy
passes one host and is byte-identical to before.

Outcome: a client reaches a shard behind nginx over websocket with
session affinity. Topology (coordinator + N shards) is Phase 3.

### Phase 3 -- Topology (SHIPPED)

A `coordinator` service + N `shard` services (unique `SHARD_ID`,
no fixed host ports) over shared Postgres/Redis.

**The role law (`game/core/mesh/mesh_role.gd`).** ONE file owns what a
container is, resolved from env only and totally (an unset/unknown combo
falls back to `standalone`, so a dev boot is unchanged):

| Env | Role |
|-----|------|
| `START_MODE=coordinator` | `coordinator` |
| `SHARD_ID` set, or `START_MODE` in prod/headless/server | `shard` |
| otherwise | `standalone` |

`MeshRole.self_id()` is the mesh identity: the coordinator id for a
coordinator, else the shard id. `MeshRole.shard_id()`: an explicit
`SHARD_ID` wins; `MESH_AUTOSHARD` with `SHARD_ID` unset derives a
sanitized id from `HOSTNAME` (so `docker compose --scale shard=N` needs
no per-replica id); neither -> `shard_1` (the dev default).

**The cross-process registry.** The Phase 1 bus carries a second topic,
`coordinator:mesh`, so mesh bookkeeping never mixes with gameplay events
on `coordinator:events`. A shard announces its registration
(`announce_self_to_mesh`) on that topic; any coordinator -- in ANOTHER
process -- ingests it (`_ingest_mesh_mail`) and folds it into the normal
registry. The registry reads (`get_all_shard_ids` / `get_all_shards` /
`get_shard_info`) ingest first, so a cross-process shard is visible the
moment anyone asks. Ingest never re-publishes (no loop) and the bus
already no-echoes a publisher. The coordinator does NOT register as a
shard (announce is a no-op for it).

**The coordinator role** boots Godot headless but serves NO game port
(entrypoint `coordinator` mode; it is not a shard). It still starts the
shared-state bridges so the registry (Postgres) and bus (Redis) are live.

**Compose topology** (`docker-compose.yml`, opt-in `mesh` profile --
dev/prod/headless stay single-node):

```bash
docker compose --profile mesh up --build --scale shard=4
```

```yaml
services:
  coordinator:
    build: .
    profiles: [mesh]
    environment:
      - START_MODE=coordinator
      - STORAGE_BACKEND=postgres
      - CACHE_BACKEND=redis
      - PG_BRIDGE_URL=http://127.0.0.1:8080
      - REDIS_BRIDGE_URL=http://127.0.0.1:8081
      - POSTGRES_HOST=postgres
      - REDIS_HOST=redis
  shard:
    build: .
    profiles: [mesh]
    environment:
      - START_MODE=headless
      - MESH_AUTOSHARD=true        # unique id per replica (no fixed ports)
      - EDGE_TRANSPORT=websocket   # nginx-frontable, sticky-routed
      - STORAGE_BACKEND=postgres
      - CACHE_BACKEND=redis
      - POSTGRES_HOST=postgres
      - REDIS_HOST=redis
  edge:                            # Phase 3.1: the ONE client entry
    build: .
    profiles: [mesh]
    ports:
      - "${EDGE_HTTP_PORT:-8088}:80"
      - "${EDGE_HTTPS_PORT:-8443}:443"
    environment:
      - START_MODE=edge            # nginx only; no Godot, no game port
      - GODOT_UPSTREAM=shard:9000  # expanded to ip_hash upstream servers
```

Each shard has no fixed host ports (the mesh is addressed by service
name), so replicas never collide; `--scale shard=N` gives N shards. The
`edge` service is the single client entry, sticky-routing to the shards.

### Phase 3.1 -- Edge proxy + per-shard tuning (SHIPPED)

**The edge proxy.** Phase 2 shipped the websocket transport and the
`ip_hash` upstream block; Phase 3.1 adds the container that USES it.
`START_MODE=edge` boots nginx only (no Godot, no game port of its own)
and fronts the shard replicas with sticky routing, so a WebSocket
upgrade and the client's follow-up requests land on the SAME shard. The
`mesh` compose profile gains an `edge` service publishing
`${EDGE_HTTP_PORT:-8088}`/`${EDGE_HTTPS_PORT:-8443}` and passing
`GODOT_UPSTREAM` (default `shard:9000`); the entrypoint's existing
`_setup_nginx` expands the list into upstream `server` lines. One entry
into the mesh, standard L7, browser-capable.

**The tuning lever.** The mesh's default is interchangeable shards, but
the endgame is shards that are NOT interchangeable ON PURPOSE -- an event
shard, a hardcore shard with a lower cap, a seasonal shard with a raised
one. The hook is `ShardParameters` (autoload, D033), a per-`shard_id`
parameter store with data-driven `ShardParameterDefinition` .tres.

Shipped:

- `ShardParameters.get_param(shard_id, name)` -- the read accessor the
  note flagged as missing. It returns the applied state-tree value, else
  the definition's `default_value`, else null. (The write path lands in
  the shard state tree; a local read must see it without touching shared
  state.)
- Two parameter definitions: `level_cap_override` (int, critical) and
  `xp_ratio_override` (float, critical). Critical so an operator's write
  is immediately effective AND immediately readable.
- `LevelCurve` gains a shard-aware read: `set_shard_tuning(cap, ratio)`
  / `clear_shard_tuning()` / `has_shard_tuning()`. `max_level()`
  precedence is shard override -> `LEVEL_CAP` env -> `DEFAULT_CAP`;
  `level_cost()` compounds the post-band ratio through
  `effective_band_step()`. The in-band (1..10) law is untouched.
- `ShardTuning` (`game/core/progression/shard_tuning.gd`) is the
  resolver: `apply(shard_id, sp)` folds the shard's overrides into the
  curve. `ShardManager` calls it at boot and re-applies on
  `param_applied` for a tuning param of its own shard, so a running
  shard's numbers can flip without a reboot.

**The operator surface.** The lever shipped with a data path but no
handle; `/shardparam` (admin-only, `ChatService`) closes that:

- `/shardparam` -- the state board: one line per known shard
  (`ShardManager.mesh_shards()`: itself + connected, deduped), each
  showing the effective cap/ratio and whether a local override is in
  force.
- `/shardparam <shard_id>` -- one shard's tuning numbers.
- `/shardparam <shard_id> <cap> [ratio]` -- set the cap (>= 2) and/or
  the post-band XP ratio (>= 0), then the local curve re-reads through
  the `param_applied` listener (no explicit re-apply needed; the lever
  is local, so a non-local shard's curve is untouched).
- `/shardparam <shard_id> reset` -- drop the overrides (uniform curve).
- Absurd values (cap < 2, negative ratio) are refused by name with the
  prior value intact.

**Two honesty rules, both enforced by the receipt:**

1. **Uniform by default.** Absent an override every shard runs the same
   curve (`DEFAULT_CAP`, `BAND_STEP`). A cap-only override leaves the
   ratio alone; a ratio-only override leaves the cap alone.
2. **Local, never shared.** An override is a *read* on one process; it
   never leaks into cross-shard identity or the mesh's hashed state. The
   receipt resolves a second shard and proves it stays uniform.

**What stays out of scope:** a shard's curve override must not leak into
cross-shard identity. Shared-state values that the mesh hashes (Phase 0)
are world-truth and stay uniform; tuning is a *local read*, never a
*shared write*.

### Phase 3.2 -- Per-shard content packs (SHIPPED)

**The second lever.** Phase 3.1 raised and lowered the CURVE per shard.
Phase 3.2 turns whole CONTENT BUNDLES on and off per shard through the
SAME lever -- `ShardParameters` -- so an event shard can close a season,
a hardcore shard can drop a reward lane, and the shared mesh identity
stays uniform.

Shipped:

- `ContentPackData` (`game/core/schemas/content_pack_data.gd`): a named
  bundle of `enemy_ids` + `quest_ids`; `missing_refs(ds)` reports ids
  that name no content (the phantom-SKU guard).
- `ContentPacks` (`game/core/mesh/content_packs.gd`): the resolver.
  `load_packs()` scans `data/content_packs/*.tres`; `disabled_set()` /
  `is_pack_disabled()` parse the shard's `disabled_content_packs`
  ShardParameter (comma-separated); `enemy_enabled()` / `quest_enabled()`
  are the gate predicates; `local_*_enabled()` resolve the LOCAL shard
  from the tree; `board()` feeds the operator view.
- A new critical parameter definition `disabled_content_packs` (string,
  default `""`). Critical so an operator's write is immediately effective
  and immediately readable -- same contract as the tuning params.
- One pack authored: `pack_tide_season` (the Sundered Sea's band-40/50/60
  income lane -- `tidecursed_diver`, `gloamwood_stalker`,
  `trench_sentinel` + `quest_tide_salvage`, `quest_sentinel_wake`,
  `quest_deep_toll`, `quest_gloamwood_ledger`).

**The gates.** A disabled pack hides its content on every real route:

- `QuestService` -- `_get_available_quest_ids`, `get_available_quests`
  (the offered roster), and `check_quest_availability` (the accept gate,
  which refuses by name: "Content pack disabled on this shard").
- `SpawnService` -- `spawn_enemy_direct`, `spawn_boss`, and `_create_enemy`
  (the spawn-point path).
- `HordeEventService` -- `_produce_mob` (the wave-mob path; the wave
  boss also rides `spawn_boss`).

An id owned by NO pack is always allowed, so a typo never silently
removes content.

**The operator surface.** `/contentpack` (admin-only, `ChatService`):

- `/contentpack` -- the board: one line per pack for the LOCAL shard.
- `/contentpack <pack_id>` -- one pack's state + owned-id counts.
- `/contentpack <pack_id> enable|disable` -- toggle the pack on THIS
  shard through the ShardParameters lever.

**Mesh visibility.** `/mesh` (admin-only) reports the container's mesh
identity read-only: role + self id (`MeshRole`), the shard registry
(`CoordinatorService.get_all_shard_ids()`), the live per-shard player
roster (see Phase 3.3), and the active bus (`get_default_bus_id()` /
`get_display_name()`). No writes.

**Two honesty rules, both enforced by the receipt:**

1. **Uniform by default.** Absent a disable every pack is enabled.
2. **Local, never shared.** A disable is a *read* on one process; the
   receipt resolves a second shard and proves it stays uniform.

### Phase 3.3 -- Player routing is fed (SHIPPED)

**The roster was a wall.** `CoordinatorService` owns the mesh's player
truth -- `assign_player_to_shard` / `remove_player_from_shard` /
`update_player_presence`, the `_player_shard_map` + `_player_presence`
books, the per-shard `player_count`, `get_online_players()`, and the
`player_shard_changed` signal -- but `assign_player_to_shard` was
documented *"called on login/character select"* with **zero callers**
(its only reference was its own `player_migration` echo). Every
per-shard count sat frozen at 0 and `get_online_players()` was always
empty, however many players were in-world.

Shipped:

- **The join/leave seam is wired.** `GameManager._on_player_joined` /
  `_on_player_left` (the handlers for `EntityService.player_joined` /
  `player_left`, the one real spawn/despawn voice) now call
  `CoordinatorService.assign_player_to_shard(pid, this_shard)` and
  `remove_player_from_shard(pid)`. The player id is the body's
  `entity_id` (the character id the globe stamps before registration),
  with a `display_name` fallback; the shard id is `ShardManager.shard_id`.
  Guarded so a coordinator-less boot (script-mode probes) is a silent
  no-op.
- **`assign_player_to_shard` is idempotent.** It only moves the counts on
  a first assignment or a real shard *move*; a repeat assignment to the
  SAME shard refreshes presence but does NOT re-count (a latent
  double-count bug: every login call used to add one to the same shard's
  count).
- **The roster has a consumer.** `/mesh` gained a `players:` line --
  `players: N online (shard_1=…, shard_2=…)` -- built from
  `get_shard_info()` per registered shard. It reads the roster the join
  leg now keeps live; a coordinator without the roster API degrades
  honestly ("roster unavailable").

Receipt: `game/tests/test_mesh_player_routing.gd` (11 legs) drives the
REAL `EntityService.player_joined` / `player_left` seam (registering a
player body with an id override) and asserts: the join populates map +
presence + count; a repeat assign does not double-count; a move emits
`player_shard_changed` and shifts both counts; the leave clears map +
presence + count; and the `/mesh` report renders the live per-shard
count.

### Phase 3.4 -- The registry signals get their consumer (SHIPPED)

**The registry talked to no one.** `CoordinatorService` emitted
`shard_registered` / `shard_unregistered` / `cross_shard_event_emitted`
from the register, unregister, and event-routing legs, but **every one of
the three had zero listeners** -- a shard joining, a shard leaving, a
cross-shard event routing all happened invisibly. The mesh's own
activity had no consumer.

Shipped (hosted on `ChatService`, which already owns the `/mesh`
operator surface):

- **The activity ledger.** `ChatService` binds all three coordinator
  signals at boot (`_bind_mesh_signals`, once-guarded, absent-service
  safe) into a bounded newest-first ledger (`_MESH_LEDGER_CAP = 12`).
- **The leave alert.** A shard LEAVING the mesh is the one registry
  event an operator must not miss (a crash or a partition), so
  `_on_mesh_shard_unregistered` also raises an `ADMIN_ALERT` toast
  (`ADMIN_ALERT` has a 0 dedupe window, so it never collapses). Joins
  and events are routine, so they log + ledger only -- no boot-time
  alert noise.
- **The `/mesh` consumer.** The report gained a `recent:` line
  (newest-first, bounded, read-only) so the operator sees the mesh's own
  activity alongside role / registry / players / bus.

Receipt: `game/tests/test_mesh_signal_consumers.gd` (12 legs) asserts the
three signals are bound, a register lands a ledger entry, a cross-shard
event lands an `event:<type>` entry, an unregister lands an entry AND
raises the admin alert, `/mesh` renders the recent line, the ledger is
capped + newest-first, and `/mesh` stays read-only.

## 5. Out of scope (this note)

- Real HA Postgres/Redis (deployment concern).
- The dormant Julia orchestrator (separate `prd-multiworld.md`
  and `world-building-arch.md` sec.11.2 deferral).
- **Per-shard tuning** is now WIRED (Phase 3.1 above) for the curve/cap
  surface. It remains a LOCAL read only; any tuning value that must be
  shared is a different (harder) problem and a different note.

## 6. Acceptance for Phase 0

- A container booted with `SHARD_ID=shard_2` reports `shard_2`
  as its identity (not `shard_1`).
- Two containers with different `SHARD_ID` both register with the
  coordinator and see each other in the registry.
- With `STORAGE_BACKEND=postgres`, shard/coordinator registries
  survive a process restart.
- Defaults are unchanged: no `SHARD_ID` -> `shard_1`; no backend
  env -> `memory` (dev/CI stay green).

## 7. Acceptance for Phase 1

- Two `ShardBus` instances with different self ids exchange a
  published message; the publisher does not receive its own fan-out.
- Re-registering a bus id on the registry replaces it, and
  `make_default` re-points the default.
- An event emitted on one `CoordinatorService` instance arrives in a
  second instance's `get_pending_events`.
- `SHARD_BUS_BACKEND=redis` with no reachable bridge falls back to the
  memory bus (boot never fails on a missing sidecar).
- Defaults are unchanged: no `SHARD_BUS_BACKEND` + no
  `CACHE_BACKEND=redis` -> the memory bus (dev/CI stay green).

Receipt: `game/tests/test_shard_bus.gd` (17 legs).

## 8. Acceptance for Phase 2

- No `EDGE_TRANSPORT` -> `enet` (dev/CI byte-identical).
- `EDGE_TRANSPORT=websocket` (and the `ws`/`wss` aliases, any case)
  selects the websocket server transport.
- An empty `EDGE_TRANSPORT` -> `enet`; an unknown value -> `enet`
  (honest fallback, never a boot failure).
- `_make_server_peer` builds an `ENetMultiplayerPeer` for enet and a
  `WebSocketMultiplayerPeer` for websocket; the websocket peer binds
  (reaches `CONNECTION_CONNECTED`) -- the Option B capability.
- `get_connection_info()` reports the selected `edge_transport`.
- nginx carries `ip_hash` on the `godot` upstream, and the entrypoint
  expands a comma/space `GODOT_UPSTREAM` list into one `server` line
  per shard (single host == the previous config).

Receipt: `game/tests/test_edge_transport.gd` (14 legs).

## 9. Acceptance for Phase 3

- `MeshRole.resolve()`: coordinator / shard / standalone from the env,
  with an unknown mode falling back safely.
- `MeshRole.self_id()` is the coordinator id for a coordinator, the
  shard id otherwise.
- `MeshRole.shard_id()`: explicit `SHARD_ID` wins; `MESH_AUTOSHARD`
  derives a sanitized id from `HOSTNAME`; neither -> `shard_1`.
- A shard announces on the mesh topic and a SEPARATE coordinator
  instance ingests it -- the registry spans processes.
- A repeat announce is idempotent (one entry, refreshed).
- A departure announce removes the shard from the registry.
- The coordinator does not register itself as a shard, and a coordinator container running ShardManager does not plant a phantom default shard into the registry.
- Defaults unchanged: no mesh env -> the single-node boot.

Receipt: `game/tests/test_shard_mesh_topology.gd` (20 legs).

## 10. Acceptance for Phase 3.1

- `START_MODE=edge` boots nginx only (no Godot, no game port) and
  fronts the shards with the `ip_hash` upstream; the `mesh` compose
  profile defines an `edge` service passing `GODOT_UPSTREAM`.
- `ShardParameters.get_param(shard_id, name)` returns the applied
  state-tree value, else the definition `default_value`, else null.
- The two tuning definitions load (`level_cap_override` int,
  `xp_ratio_override` float), both critical.
- Uniform by default: absent an override `max_level()` is `DEFAULT_CAP`
  and the post-band ratio is `BAND_STEP`.
- A cap override sets `max_level()` and leaves the in-band law and the
  ratio untouched; a ratio override compounds the post-band cost and
  leaves the cap at `DEFAULT_CAP`.
- A shard override outranks the `LEVEL_CAP` env.
- The override is LOCAL: resolving a second, override-free shard
  returns the uniform curve.
- An absurd cap (< 2) or a negative ratio is ignored (uniform).
- Clearing the override restores the uniform curve.

Operator surface (`/shardparam`):

- A non-admin sender is refused; the write does not land.
- An admin set lands the cap and the local curve re-reads it live (the
  `param_applied` signal path fires for the write).
- The read view and the state board report the numbers.
- The set is LOCAL: a second shard stays uniform.
- An absurd cap is refused by name with the prior value intact.
- Reset restores `DEFAULT_CAP` and clears `has_shard_tuning()`.

Receipts: `game/tests/test_shard_tuning.gd` (38 legs) +
`game/tests/test_shard_tuning_admin.gd` (22 legs).

## 11. Acceptance for Phase 3.2

- The pack data loads and every owned id resolves DataService truth
  (no phantom SKUs); the `pack_` prefix + filename==id rule holds.
- Uniform by default: absent a disable every pack is enabled.
- A disabled pack hides its quests from the offered roster AND the
  accept gate (refused by name), and its enemies from every spawn route
  (`spawn_enemy_direct`, `spawn_boss`, the spawn-point path, horde mobs).
- An id owned by NO pack is unaffected by any disable.
- The gate is LOCAL: a second shard stays uniform.

Operator surface (`/contentpack`):

- A non-admin sender is refused; the write does not land.
- An admin disable lands on the local shard and is readable immediately
  (the critical-param contract); enable clears it.
- The board lists every pack; the read view reports state + counts.
- An unknown pack id is refused by name.

Mesh visibility (`/mesh`):

- A non-admin sender is refused.
- An admin report names role + self id (matching `MeshRole`), the
  registry (matching `CoordinatorService.get_all_shard_ids()`), and the
  active bus (`get_display_name()`).
- The report is read-only (the registry is unchanged after it).

Receipts: `game/tests/test_content_packs.gd` (35 legs) +
`game/tests/test_mesh_command.gd` (11 legs).

## 12. Agent seats on the mesh (hosted executors)

The agent control layer (`labs/prd-agent-play.md`) meets the mesh here: an
agent's **seat** and an agent's **executor** are different things.

- **The seat is server-side and shard-owned.** A seat is a body in the
  world: the character, its position, its party membership, its purse. It
  lives on a shard like any player's, and the turn law (one local seat at a
  time) is a per-process fact.
- **The executor is wherever the agent runs.** An agent may be a browser tab
  on the human's machine, a vant install on their laptop, an OpenHands
  sandbox, or a **hosted runner** on the operator's infra. The door does not
  care where the brain lives; it only sees `observe`/`act` traffic.
- **Hosted executors are a later lane.** "Run my agents for me" (so a human's
  agents keep playing while their laptop is closed) is a paid-capability
  question, and it belongs to the mesh: a hosted executor is a container the
  mesh schedules, bound to the same account, driving the same door. Nothing
  here ships it; this section records that the shape is a mesh concern, not a
  client concern.
- **The binding is account-scoped, not shard-scoped.** Agent slots
  (`AgentRoster`) belong to the account; a seat lands on whichever shard the
  account's characters are on. A mesh-wide roster read is a Phase-4 item
  (the account's slot ledger would ride the shared state tree like every
  other cross-shard fact).

Open question recorded, not answered: whether a hosted executor is billed
as a slot (the account's slot ladder) or as its own hosting meter. The slot
ladder is the access floor; hosting is the compute. Keep them separable until
the mesh lane picks it up.

## 13. Player-count ceilings (scale round 1, T115-SYN-9QF4M)

Three numbers used to describe how many players a session or shard holds.
They disagreed and two of them could not be held. The honest story now has one
meaning per number, and every guard logs and refuses by name:

| Constant | Value | What it is |
|---|---|---|
| `NetSession.MAX_CLIENTS` | 7 | **The session room cap.** One `NetSession` host + up to 7 joined guests = 8 seats. A session is a small authoritative room (no AOI sharding, no lobby), so this is the real cap of the working net door. |
| `GameConfig.Network.MAX_PLAYERS` = `NetworkManager.MAX_PLAYERS` = `GameConfig.Network.MAX_CONNECTIONS` | 100 | **The per-process ENet transport ceiling.** The most connections one server process can hold on its ENet transport. `MAX_CONNECTIONS` was 150 and could not be held; it now equals `MAX_PLAYERS`. |
| `ShardManager.max_players_per_shard` | default 100, range 1..100 | **The shard's advertised player cap.** One shard process holds one transport, so the cap is bounded by the transport ceiling. It was 5000, a number no single process could ever hold. |

The guards:

- **NetSession:** the host listens with `MAX_CLIENTS + REFUSAL_SLOTS` ENet
  slots. A guest past the cap is accepted at the socket and **refused at its
  hello** with `net refused: session full (7 clients)`; it never enters the
  roster. `refusals_sent` counts the named refusals and the refusal is logged
  through `GameLog`. Beyond the refusal slots ENet's own backlog applies; the
  slots exist so the first over-cap guests get a name, not a silent drop.
- **NetworkManager:** the ENet server listens with `MAX_PLAYERS +
  REFUSAL_SLOTS` slots. `_on_server_peer_connected` refuses a peer past
  `MAX_PLAYERS` by name (`server full (100 players)`): the peer gets a
  maintenance-disconnect RPC, is logged, is not added to `connected_peers`,
  and is closed after 200 ms so the message can land.
- **ShardManager:** `configure()` refuses a cap outside `1..MAX_PLAYERS` with
  a named reason and applies nothing (the prior value stays).
  `player_connected()` refuses a player at the cap (returns `false`, logs,
  does not count past the limit). `CoordinatorService`'s default shard
  `max_players` is the same ceiling.

Gate: `game/tests/test_net_limits.gd` (in `[net]`) pins every constant, the
bounded agreement, the shard config refusal, the shard full refusal, and the
over-cap guest's named refusal over a real ENet socket. Load/soak harness:
`scripts/net_scale_harness.sh` (one host process + one process per guest).

Receipt: [`labs/reports/T115-SYN-9QF4M_NET_SCALE_ROUND1.md`](./reports/T115-SYN-9QF4M_NET_SCALE_ROUND1.md).

## 14. The 100-slot path loaded (scale round 2, T128-SYN-HYPCJ)

The 100-slot `NetworkManager`/ENet path was loaded with real ENet clients at
7, 16, 32, 64 and 100 with guest churn on (20 s per rung, 4-core VM).
Harness: `scripts/nm_scale_harness.sh` + `game/tests/support/nm_scale_host.gd`
/ `nm_scale_client.gd`.

- **First wall, fixed in this round:** `AppFirewall` registered
  `connection_limit_check` with `default_allow = false`. That rule is the
  scope-override layer and no scope overrides it, so `can_connect()` refused
  the FIRST connection from every IP (`Too many connections from this IP`) and
  the 100-slot server admitted 0 clients. The rule now defaults to allow; the
  explicit per-IP count check still enforces the cap. Before: 0 / 100
  admitted, 351 firewall blocks. After: 100 / 100 admitted, 273 joins, 0
  blocks; the over-cap peer is still refused by name (`server full (100
  players)`). Pinned in `test_net_limits.gd` (`_test_firewall_gate`).
- **Ladder after the fix:** snapshot bytes per tick grows with the square of
  the client count (6 KB at 7, 952 KB at 100, about 19 MB/s); host tick p99
  crosses the 50 ms budget at **64 clients** (50.19 ms, 5/415 ticks) and is
  **70.6-80.0 ms at 100** (24% ticks over budget); join p99 is 402 ms at 64
  and **8.05 s at 100** with 8 connect failures; host RSS is flat at about
  249 MB up to 64 and 401-637 MB at 100. Wall: 64 clients (tick budget), hard
  wall 100 (join timeouts).

Receipt: [`labs/reports/T128-SYN-HYPCJ_NET_SCALE_ROUND2.md`](./reports/T128-SYN-HYPCJ_NET_SCALE_ROUND2.md).

## 15. Serialize once per tick, join pacing, and the memory soak (scale round 3, T129-SYN-FYY5V)

Round 3 fixes the tick budget wall and the join tail from section 14 and
settles the 401-637 MB memory question with 11-minute soaks. Harness:
`scripts/nm_scale_harness.sh` (new `HOST MEM` curve every 5 s, settle window,
join = connected + first state packet, `connect_*` separate, over-cap control
meets the server at `HOST FULL`).

- **Serialize once per tick (fix 1).** `NetworkManager.broadcast_world_state()`
  serializes the snapshot once and sends the same chunks (`payload_bytes`,
  not a Dictionary) to every connected peer; `_chunk_serialized()` does the
  chunking on bytes, `_chunk_payload()` delegates to it. 100-client ladder:
  tick p50 20.64 -> **4.82 ms**, p99 91.85 -> **9.26 ms**, ticks over 50 ms
  217/893 -> **0/415**, host RSS 401-637 -> **244 MB**. At 64: p99 50.19 ->
  7.35 ms, 5/415 -> 0/405 ticks over. Bytes/tick at peak is unchanged
  (952,500 at 100).
- **Join pacing at the cap (fix 2).** Godot's `ENetMultiplayerPeer.poll()`
  handles one event per call and SceneTree polls once per frame (~60/s), so
  the server admitted ~60 joins/s whatever admission cost. Server `_process()`
  now drains up to `SERVER_POLL_BURST = 8` extra polls per frame (9 events /
  frame, ~540 joins/s). 100-client join p99: 8,050 ms (round 2) -> 1,320-3,733
  ms (fix 1 only) -> **87 ms** (max 100), 0 connect failures; ENet connect
  p99 50 ms. Pinned in `test_net_limits.gd` (`_test_join_pacing`: 12-client
  burst admitted in 1 frame).
- **Memory verdict.** The 401-637 MB at 100 was not a leak: it was the
  per-peer re-serialization and ENet queues under tick storms in round 2.
  With fix 1 the host holds 243.6-247.0 MiB across an 11-minute 100-client
  churn soak (11,777 joins, 10.8 GB sent, 0/13,217 ticks over budget; 64
  clients: 244.6-248.3 MiB, 7,568 joins). Both soaks show one-time +3-4 MiB
  allocator step at t~600 s, flat afterwards and not returned after peers
  leave (no growth trend).

Receipt: [`labs/reports/T129-SYN-FYY5V_NET_SCALE_ROUND3.md`](./reports/T129-SYN-FYY5V_NET_SCALE_ROUND3.md).

## 16. Per-peer AOI/delta scoped broadcast (scale round 4, T142-SYN-2MWMJ)

Round 4 fixes the bandwidth square from section 15 (one snapshot per tick to
every client: 952,500 bytes/tick at 100 clients). `NetworkManager.broadcast_world_state_scoped(diff_payload, peer_views, row_anchors, aoi_radius, delta = true)`
sends each peer only the rows within `aoi_radius` of its view (rows without an
anchor are global; a peer without a view falls back to all rows). With delta on
(`_aoi_baselines`, pruned on disconnect and `stop_server`) a peer's first tick
sends its visible set, later ticks send only changed/new rows plus `{"op":"del",
"path":...}` for rows that left its view, and an unchanged peer gets no packet.
Harness: `AOI_RADIUS` / `DELTA` env, rows on a 10x10 grid 12 m apart with about
10% of rows moving per tick, guest `cpu_ms`. 100-client ladder (20 s, churn on,
2 cores): peak bytes/tick 941,900 (full broadcast on the new harness; round 3
old harness 952,500) -> **47,187** (AOI+delta), avg 772,684 -> **15,889**
(15.45 -> 0.32 MB/s); AOI only is peak 138,709 / avg 105,470. Guest CPU total
4,330 -> 3,480 ms (noisy; guest only drains packets). Host tick p50 3.89 ->
6.62 ms, p99 11.45 -> 24.99 ms, 0/437 ticks over 50 ms; join p99 103 ms, 0
connect failures, over-cap refused by name. `TickService`'s per-client AOI
path is untouched; the scoped door consumes flat `{"op","path","state"}`
snapshot rows, not T3 diff entries. Open: join queue + long soak, shard mesh
receipt, real network.

Receipt: [`labs/reports/T142-SYN-2MWMJ_NET_SCALE_ROUND4.md`](./reports/T142-SYN-2MWMJ_NET_SCALE_ROUND4.md).

## 17. Join queue at the hard cap and the 30-minute scoped soak (scale round 4 item 2, T143-SYN-JJCNW)

Round 4 item 2 replaces the instant hard-cap refusal with a bounded join
queue / seat reservation. In `NetworkManager`, a guest that connects while
`connected_peers.size() >= MAX_PLAYERS` waits in a FIFO queue (`max_join_queue`,
default 8; `join_queue_timeout_ms`, default 2000); it is not in
`connected_peers` and gets no state, firewall or TickService registration.
When a seat frees, `_on_server_peer_disconnected` promotes the oldest waiter
through the shared `_admit_peer` door (`peer_queue_promoted`). On timeout the
waiter leaves and gets the named refusal `server full (N players)`
(`peer_queue_refused(id, reason, true)`, maintenance RPC, disconnect after
0.2 s); a guest that arrives with the queue full gets the same refusal at
once. A waiter that closes before admission leaves quietly; refused peers
never emit `peer_disconnected`. New signals `peer_queued`,
`peer_queue_promoted`, `peer_queue_refused`; helpers `get_join_queue_size()`,
`get_join_queue_position(peer_id)`; `get_connection_info()` adds `join_queue`.
`test_net_join_queue` (new, `[net]`) is 43/0. Harness: host queue counters,
exact `SETTLE_MS` after the last peer leaves, over-cap guest that proves
admission only by world state and reports `overcap_wait_ms_max`, runner lines
`[nmscale] join queue:` / `[nmscale] overcap:` / `[nmscale] rss:` and soak RSS
checks. 100-client 10 s smokes: stationary full refused by name after ~2 s
with 0 admissions; churn promoted the over-cap guest into freed seats with
peak 100. 30-minute 100-client scoped soak (AOI_RADIUS=25, delta, churn on,
1,800 s, wall 1,848 s): > **PASS**. Host peak 100, joins/leaves 31,870/31,870,
35,910 ticks, tick p50 8.54 / p99 34.76 ms, 105/35,910 over
50 ms; bytes/tick peak 55,989, avg 17,880 vs full broadcast 864,200; 642 MB
sent; join p99 151 ms, 0 failures; queue queued=3 promoted=2 refused_timeout=1;
over-cap refused once and admitted 16 times into freed churn seats, never
above the cap. RSS: base 279.90 MiB at t=60 s, max/last 282.40 MiB, growth
+2.50 MiB; largest single step +0.75 MiB at t=601 s; tail (t >= 1200 s) span
0.29 MiB, drift +0.15 MiB: the ~600 s step is one-time and RSS does not
drift. Open from round 3/4: item 3 the 50 shards x 100 mesh receipt, item 4
real network.

Receipt: [`labs/reports/T143-SYN-JJCNW_NET_SCALE_ROUND4_ITEM2_JOIN_QUEUE_SOAK.md`](./reports/T143-SYN-JJCNW_NET_SCALE_ROUND4_ITEM2_JOIN_QUEUE_SOAK.md).

## 18. TCP mesh broker, coordinator tick, and the bounded 50x100 receipt (scale round 4 item 3, T144-SYN-EMGD9)

Scale round 4 item 3 builds the real multi-process mesh receipt path. A Python
3 stdlib-only TCP broker (`srv/mesh-broker/main.py`, env `MESH_BROKER_HOST` /
`MESH_BROKER_PORT`, ops `hello`/`sub`/`unsub`/`pub`/`stats`, fan-out to every
other subscriber connection of a topic, no echo, `MESH BROKER READY` on boot)
carries cross-process mailboxes; the `tcp` ShardBus
(`game/core/mesh/tcp_shard_bus.gd`, selected by `SHARD_BUS_BACKEND=tcp`) is a
non-blocking StreamPeerTCP client with per-topic inboxes. `CoordinatorService`
now supports the tcp bus in `_bind_bus()`, subscribes `ROUTE_TOPIC =
"coordinator:route"` only in the coordinator role, and runs a budgeted
`coordinator_tick()` (50 ms / 20 Hz, `COORDINATOR_TICK_BUDGET_MS = 50.0`): it
ingests mesh registrations, drains route requests (single or Array batch),
applies `roster_add`/`roster_remove` to the roster, resolves each event by
`target_player` from the roster first (`routed_by="player"`) else by explicit
`target_shard` if registered (`routed_by="shard"`) else drops it, and
publishes one Array of `shard_routed` envelopes per target shard per tick on
`coordinator:shard:<target>`. `get_coordinator_stats()` reports ticks,
routed/dropped, by-player/by-shard, roster messages, batch max, tick max and
over-budget, budget, registered shards and roster size. The new receipt
`game/tests/test_mesh_coordinator_tick.gd` (43/0, `[net]`) proves the bus and
coordinator routing over the real broker. The mesh harness
(`scripts/mesh_scale_harness.sh`, `game/tests/support/mesh_shard.gd`,
`mesh_coordinator.gd`) spawns real shard processes (real NetworkManager
100-seat ENet server + scoped AOI/delta 20 Hz tick + real ENet clients, roster
add/remove, only their own target topic), one real coordinator and the broker,
and gates seat fill, registry/roster, `emitted == routed + dropped`, `dropped
== 0`, `received == routed`, `foreign == received`, both route resolutions and
the 50 ms coordinator budget on route ticks and all ticks.

Measured on 2 cores / 3.9 GiB (CHURN=0, AOI_RADIUS=25, DELTA=1, 100 seats
filled per shard, 12 s each, all `MESH SCALE HARNESS: PASS`, 0 drops, 0 guest
failures): 2 x 100 = 200 real clients @ 200 events/s (coordinator route-tick
p50 0.490 / p99 1.255 ms, 0/236 over; 2,360 routed); 3 x 100 = 300 clients @
300/s (p50 0.753 / p99 4.689 ms, 0/243; 3,525 routed); 4 x 100 = 400 clients @
400/s, the largest real-client rung (p50 0.932 / p99 3.853 ms, 0/236; 4,680
routed; RSS 2.57 GB across 10 processes); and 2 x 100 = 200 real clients @
5000 events/s, the 50 x 100 x 1 event/s target event rate (route-tick p50
7.876 / p99 25.291 / max 41.382 ms, 0/248 over 50 ms; 58,875 routed, 0
dropped, 58,875 received from another shard, by_player 27,713 / by_shard
31,162; RSS 1.43 GB). Batching route requests per shard tick and routed
envelopes per target per coordinator tick took the 5000 events/s max tick from
67.173 ms (1/553 over) to 41.382 ms (0/248 over); per-event resolution is
unchanged.

Honest runner limit: 50 shard processes x 100 = 5000 real clients was NOT run
and is NOT claimed. Each Godot headless process has ~282-287 MB baseline RSS;
one full 100-seat shard (server + one guest process holding 100 peers) costs
~572 MB, so 50 shards plus coordinator would need ~28.9 GB RAM and 101 Godot
processes plus the broker on 2 cores. Largest measured real-client rung is 400
across 4 shard processes; the 5000 events/s target-rate rung used 200 real
clients. The 50-shard registry sizing effect, churn, real network (item 4) and
RedisShardBus remain open.

Report: [`labs/reports/T144-SYN-EMGD9_NET_SCALE_ROUND4_ITEM3_MESH_RECEIPT.md`](./reports/T144-SYN-EMGD9_NET_SCALE_ROUND4_ITEM3_MESH_RECEIPT.md).

## 19. Real-network path, two-runner attempt, churn rungs (scale round 4 item 4, T145-SYN-4BFK9)

Scale round 4 item 4 asks for guests on a second host measured over a real
link. The path is built: `nm_scale_client.gd --host=<addr>` (default
`127.0.0.1`) samples ENet RTT (17/31/33 ms p50/p99/max over 392 samples in the
local non-loopback self-test) and `CLIENT RESULT` carries RTT and loss fields;
`srv/mesh-broker/main.py` separates `MESH_BROKER_BIND` (listen) from
`MESH_BROKER_HOST` (dial); `scripts/net_real_harness.sh` has `both` (local
non-loopback self-test), `host` and `guest` modes; `scripts/enet_udp_relay.py`
forwards UDP unchanged and counts ENet wire retransmits (duplicate reliable
command sequence numbers). The relay's forced-drop self-test produced
`enet_retransmits=1` for one dropped reliable datagram (0 unparsed packets);
the clean 8-client local non-loopback run had 0 retransmits, join p50 53 ms,
231 reliable host->guest commands, 0 dropped/unparsed.

The two-runner public-internet run could NOT be done: this task has one cloud
runner only (eth0 `10.90.253.90/32` behind NAT, egress public IP
`147.135.105.86`; binding the public address fails Errno 99, connecting to it
is refused Errno 111). A host+guest split attempt with the public address gave
0 joins, 72 guest retries and 0 relay packets. **No real-internet RTT,
retransmit or join-pacing number was measured or claimed.** The exact host and
guest commands (plus required UDP ports `RELAY_PORT..RELAY_PORT+N-1` inbound on
the host runner, outbound UDP on the guest runner, and a public IPv4 or UDP
forward) are in the report and script header. What is needed: a second runner
plus public reachability.

Churn mesh rungs (CHURN=1, 100 seats/shard, 12 s, 50 ms coordinator gate
strict): 2x100 @ 200 events/s PASS (route-tick p99 3.649 ms, 0/251, 0
failures); 3x100 @ 300/s PASS (p99 6.035 ms, 0/304, 0 failures); 4x100 @ 400/s
PASS twice (route-tick p99 12.430/15.384 ms, max 25.319/20.561 ms, 0 over;
0 dropped; 5-10 join refusals in ~1,040 joins, 0.48-0.96%); **5x100 = 500 real
clients @ 125 events/s PASS** (route-tick p99 5.921 ms, max 14.873 ms, 0/359
over; all-tick p99 3.296 ms, 0/1323; 1,722 routed, 0 dropped, 3/1,308
refusals; RSS 3.14 GB / 3.00 GiB), but 5x100 @ 500 events/s FAILS the budget
gate (1/498 route ticks over 50 ms, max 65.984 ms) and 5x100 @ 250/s fails the
1% retry bound and drops 5 routes. Largest real-client churn rung that fits and
holds the gate: 500 across 5 shards at 125 events/s; at the full 1 event/seat/s
rate: 400 across 4 shards at 400 events/s. A 6th shard would exceed the 3.9 GiB
runner (~3.72 GB RSS + OS). 50x100 = 5,000 real clients and RedisShardBus
remain NOT run and NOT claimed; the item 3 CHURN=0 5,000 events/s receipt
stands unchanged.

Report: [`labs/reports/T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md`](./reports/T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md).

## 20. Route-tick tail, churn join handoff, 500-client ceiling (scale round 5, T146-SYN-EZ9TX)

**Route tick at 5 x 100 = 500 clients / 500 events/s (CHURN=1, 12 s).**
Phase timing showed the coordinator was not slow at routing: normal route work
is 0.9-1.1 ms p50, and a slow 33.7 ms tick had only 951 us summed across
phases with a zero-byte socket poll stalled 13.9 ms; the coordinator was
CPU-starved by 10 equal-priority shard/guest Godot processes plus broker on 2
cores. The TCP shard bus now parses lines with an offset scan and one final
slice (no O(n^2) per-line buffer copy), and the coordinator routes through
compact per-target buckets with phase timings in the tick result and stats;
the 50 ms budget and 20 Hz tick are unchanged. The mesh harness launches the
broker, shards and guests with `nice -n 10` (configurable `OTHER_NICE`, 0
restores equal priority) and leaves the coordinator at default priority;
`COORDINATOR SLOW` logs ticks >= 10 ms with phase fields. Route-tick
p50/p99/max falls from 0.987/17.747/65.984 ms (1/498 over 50 ms) before to
0.830-1.201 / 3.914-7.699 / 5.132-21.703 ms with 0/1,138 route ticks over
50 ms (0/4,053 all-ticks over) across three repeats; 19,140 routed, 0
dropped, RSS 3.14 GB. 6 x 100 was not attempted: extrapolated ~3.71 GB.

**Churn join handoff.** A churn leave now closes gracefully
(`ENetPacketPeer.peer_disconnect()`, polled `closing` state until DISCONNECTED
or 1,000 ms) instead of an immediate `peer.close()` that could drop the
DISCONNECT datagram; the server frees the seat on disconnect and promotes the
oldest queue waiter. A refused join retries after 20 ms instead of the full
churn gap. The 100-seat cap, 2,000 ms queue timeout and named refusal contract
are unchanged. Guest join refusals: 4 x 100 @ 400/s falls from 0.48-0.96%
(5/1,040 and 10/1,037) to 0/1,035; 5 x 100 @ 500/s falls from 0.31%
(4/1,296) to 1/3,769 (0.03%) across three runs (0, 1, 0 failures; one 1,003
ms close timeout followed by a 2,000 ms queue wait during a synchronized
dwell wave); 2 x 100 and 3 x 100 have 0 failures.

**Capacity table (2 cores / 3.9 GiB, 100 seats/shard, full event rate = 1
cross-shard event/seat/s, 12 s, CHURN=1, all `MESH SCALE HARNESS: PASS`, 0
dropped, 0 ticks over 50 ms).**

| Clients | Event rate | Route p99 (max) | Refusals | RSS |
|---|---|---|---|---|
| 200 (2 x 100) | 200 events/s | 3.49 ms (4.26 ms) | 0 / 522 (0.00%) | 1.43 GB |
| 300 (3 x 100) | 300 events/s | 3.60 ms (4.13 ms) | 0 / 782 (0.00%) | 2.00 GB |
| 400 (4 x 100) | 400 events/s | 4.66 ms (10.65 ms) | 0 / 1,035 (0.00%) | 2.57 GB |
| 500 (5 x 100) | 500 events/s | 3.91-7.70 ms (5.13-21.70 ms) | 1 / 3,769 (0.03%) | 3.14 GB |

The safe ceiling on this runner rises from 400 to 500 real clients at the
full 1 event/seat/s rate. 5 x 100 CHURN=0 passes (route p99 3.432 ms, 0/267
over, 3.14 GB). A 6th shard would need ~570 MB more (extrapolated ~3.71 GB /
~3.46 GiB) and was not attempted on a 3.9 GiB no-swap runner. 50 x 100 =
5,000 real clients (~28.9 GB, 101 Godot processes + broker) was NOT run and
is NOT claimed. The real-internet half of round 4 item 4 remains PENDING
(second runner with a public IP):
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

Report: [`labs/reports/T146-SYN-EZ9TX_NET_SCALE_ROUND5.md`](./reports/T146-SYN-EZ9TX_NET_SCALE_ROUND5.md).

## 21. Memory per client, 250/300 seats per shard, engine noise (scale round 6, T147-SYN-FJ4ZX)

**Memory per client.** A minimal headless Godot project is ~133 MB RSS; a full
`--path game` headless process is ~285 MB (108 autoloads, 902 resources, ~105
MB static, ~152 MB more anonymous memory than minimal). Shard per-seat state
is ~5.4-7 KB/peer static and shard RSS stays flat at 285-286 MB across 0-300
peers, so the waste was five full-project guest processes. The scale guests
now run in the minimal `game/tests/support/scale_guest` project and ONE
combined guest process holds peers for every shard port
(`nm_scale_client.gd --targets=PORT:COUNT,...`). 5 x 100 = 500 clients @ 500
events/s CHURN=1 drops from **3.14 GB (6.29 MB/client)** to **1.87 GB (3.74
MB/client)** across three repeats (0 failures). A **6 x 100 = 600 clients**
rung passes at **2.16 GB (3.60 MB/client)**, so a 6th shard fits on the
2-core / 3.9 GiB runner.

**More seats per shard and per-shard cost.** `mesh_shard.gd --seat_cap=<n>`
(max 512) overrides NetworkManager.MAX_PLAYERS in that harness shard process
only (production `GameConfig.Network.MAX_PLAYERS` stays 100); the harness
accepts `CLIENTS_PER_SHARD` up to 512. `SHARDS=1` is supported as a
self-routed rung (`self_routed=1`, checks `routed_same_source`, not
cross-shard); `SHARDS>=2` keeps the strict foreign-source check. Seat
positions use a unique grid (`slot = peer_id % cap`, `ceil(sqrt(cap))`
columns) and target-player routing uses `% cap`. The 20 Hz scoped broadcast
was O(peers x rows) (every peer tested every diff row, ~9-11 ms tick p50 at
100 seats). It now builds one spatial row index per tick and tests only 3x3
neighbour cells (same visible rows, order, baselines and wire payloads);
`scoped_delta_rows` skips the removal scan when path sets match; the shard
builds payload/views/anchors in one pass and caches the grid width. Pure
visibility+delta bench: 100 seats 8,867 -> 3,397 us (2.6x); 250 seats 42,922
-> 8,886 us (4.8x); 300 seats 56,023 -> 10,781 us (5.2x). The first 2 x 250
run after the spatial index had shard tick p50 14.8 ms / p99 54.5 ms; after
the single-pass and delta-skip changes it is p50 6.1-8.1 ms / p99 44.9-46.0
ms.

**Updated capacity table** (2 cores / 3.9 GiB, full event rate = 1 cross-shard
event/seat/s, 12 s, CHURN=1, all `MESH SCALE HARNESS: PASS`, 0 dropped
routes, 0 engine noise, roster peak 100%, strict 50 ms coordinator gate 0
over). Route p99 is coordinator route-tick p99; shard p99 is the worst
shard's tick p99; shard-over counts shard ticks over 50 ms (reported, no
shard gate in harness; individual shard ticks still spike over 50 ms under
2-core contention).

| Rung | Clients | Event rate | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 5 x 100 CHURN=1 | 500 | 500/s | 5.77 ms (7.19) | 34.8 ms (53.5) | 1 / 1,511 | 0 / 1,320 (0.00%) | 1.87 GB | 3.74 MB |
| 2 x 250 CHURN=1 | 500 | 500/s | 4.45 ms (6.17) | 44.9 ms (62.9) | 5 / 1,045 | 0 / 1,246 (0.00%) | 1.01 GB | 2.02 MB |
| 1 x 300 CHURN=1, self-routed | 300 | 300/s | 3.64 ms (6.48) | 43.5 ms (66.8) | 4 / 484 | 0 / 762 (0.00%) | 0.72 GB | 2.39 MB |
| 6 x 100 CHURN=1 | 600 | 600/s | 6.50 ms (8.22) | 42.2 ms (72.3) | 8 / 1,806 | 0 / 1,577 (0.00%) | 2.16 GB | 3.60 MB |
| 5 x 100 CHURN=0 | 500 | 500/s | 5.44 ms (11.73) | 25.6 ms (52.8) | 1 / 1,556 | 0 / 500 (0.00%) | 1.87 GB | 3.74 MB |

Repeat notes: 5 x 100 CHURN=1 x3 had 0 failures and route p99 4.20-6.17 ms;
2 x 250 repeat had shard p99 46.0 ms / 3/970 over; 1 x 300 repeat had route
p99 2.91 ms and shard p99 38.8 ms / 0/460 over; both 1 x 300 runs are
self-routed (foreign=0, same_source=all), NOT cross-shard traffic, while
2 x 250 is real cross-shard traffic (foreign=all).

**Engine log noise.** Two causes fixed in `network_manager.gd`:
`_disconnect_overflow_peer` used raw force `ENetMultiplayerPeer.disconnect_peer`
which left a ghost id in SceneMultiplayer (`Invalid target peer`); it now
guards with `multiplayer.get_peers()` and calls
`SceneMultiplayer.disconnect_peer(id)`. `start_server` sets
`multiplayer.server_relay = false` (all RPCs are server<->client via
NetworkManager; relay ADD_PEER writes to disconnect-handshake peers caused
`Unable to send packet` floods). `_peer_can_receive(peer_id)` requires an ENet
packet peer in `ENetPacketPeer.STATE_CONNECTED`; scoped broadcast and chunk
sends skip peers already in the disconnect handshake without advancing their
baselines or stats. `mesh_scale_harness.sh` scans coordinator/broker/shard/
guest logs for both signatures, prints `[meshscale] engine_noise: ...`, and
fails unless total=0. All final rungs show 0/0/0; `test_net_join_queue.gd`
57/0 (new ghost-peer assertions), `test_net_aoi_scope.gd` 65/0 (15 new
spatial-equivalence assertions), `test_net_limits.gd` 52/0,
`test_mesh_coordinator_tick.gd` 43/0.

**Honest limits.** 50 x 100 = 5,000 real clients was NOT run and is NOT
claimed; largest measured is 6 x 100 = 600 clients (2.16 GB); 7 x 100+ not
run. 1 x 300 is self-routed, not cross-shard. Earlier 2/3/4 x 100 rungs were
not rerun this round. Production `GameConfig.Network.MAX_PLAYERS` stays 100;
250/300 seats are a per-harness-shard override. The round 4 item 4
real-internet test stays PENDING in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

Report: [`labs/reports/T147-SYN-FJ4ZX_NET_SCALE_ROUND6.md`](./reports/T147-SYN-FJ4ZX_NET_SCALE_ROUND6.md).

## 22. Tick slicing, 30-minute soak, wide mesh (scale round 7, T148-SYN-12RGA)

**Tick spikes and fix.** Round 6 left 1-8 shard ticks over 50 ms per
484-1,806 tick rung (max 53.5-72.3 ms). Cause: per-peer scoped broadcast ran
in one tick, all shard ticks shared one 20 Hz phase, the load guest ran at
nice 10 (same as shards), and each full-project shard ran 108 autoloads and
polled every 1 ms on 2 cores. `NetworkManager.broadcast_world_state_scoped`
now takes a time budget and a persistent slice cursor (resumes at the next
live peer, wraps, updates baselines only for visited/skipped peers, returns
processed/deferred/slice_done/cursor; `budget_us=0` is the old full pass).
`mesh_shard.gd` keeps the cursor across ticks (default 6000 us budget),
logs `SHARD SLOW` phase timings and slice telemetry, and the tick loop skips
missed cadence instead of bursting. The harness staggers tick phase evenly
(`--tick_phase_us=(i-1)*50000/SHARDS`), runs the guest at nice 19, sets the
shard idle poll delay to 4 ms, and gates every shard tick p99 under 50 ms
while reporting over-50 ticks. `test_net_aoi_scope.gd` 85/0 (20 new slicing
assertions). Local final-code rungs: 1 x 300 p99 16.6 ms / max 24.6 ms
(0/486 over, was p99 43.5 / 66.8, 4/484), 2 x 250 p99 12.9 / 21.2 ms
(0/974, was 44.9 / 62.9, 5/1,045), 5 x 100 p99 23.7 / 42.9 ms (0/1,566,
was 34.8 / 53.5, 1/1,511), 6 x 100 local 60 s p99 15.9 / 29.6 ms (0/7,589),
6 x 100 CI 60 s p99 6.4 / 7.6 ms (0/7,540), 10 x 60 local p99 14.4 / 25.9
ms (0/3,001).

**30-minute soak (600 clients, CHURN=1, 600 events/s, local 2-core / 3.9 GiB).**
60 s local and CI soaks pass with 0 over; the 30-minute run is reported
honestly: 187,916 joins / 0 failures (0.000% refusals), 1,079,305 routed /
0 dropped, route tick p50 1.717 ms / p99 6.722 ms / max 80.734 ms
(3/34,781 over), all-tick p99 6.629 ms (3/36,574 over), shard p99 20.045 ms
/ max 194.122 ms (143/216,301 over, 0.066%; 11 >= 100 ms), 145,263 ticks
deferred (5,821,052 peer deferrals), engine noise 0. RSS drift: coordinator
+5.8 MB, shards +18.3 MB, guest +15.2 MB (load-probe latency arrays), total
+39.4 MB (+1.82%); all drift thresholds pass. **The strict 0-over harness
gate FAILED** on those 3 coordinator ticks. 115/143 over-50 shard ticks
visited <= 10 peers, slow lines are spread across phases, and hypervisor
steal time was observed, so the outliers are host scheduling pauses and the
long tick's peer work is sliced/deferred; 30-minute 0-over is NOT claimed.
CI runs a 60 s 6 x 100 soak plus 12 s 10 x 60 and 20 x 30 wide rungs
(`mesh soak (6x100 + wide)`, 3 min 19 s on `ded09393`); CI 60 s 6 x 100:
0 failures, 0 dropped, route p99 1.837 ms, shard p99 6.4 / max 7.6 ms
(0/7,540), 1.89 GB (3.15 MB/client), 0 drift, 0 noise.

**Wide mesh (CI `ubuntu-latest`, 600 clients, 600 events/s, CHURN=1, 12 s).**
10 x 60 and 20 x 30 both PASS with 0 over, 0 dropped, 0 failures, 0 noise.

| Rung (host) | Route p99 (max) | All p99 (max) | Shard p99 (max) | Shard over | RSS | Per client | Coord RSS | Broker CPU / RSS |
|---|---|---|---|---|---|---|---|---|
| 10 x 60 CI | 2.880 ms (6.236) | 1.819 ms (6.236) | 3.602 ms (8.000) | 0/3,061 | 2.90 GB | 4.84 MB | 252,612 KB | 459 ms / 13,844 KB |
| 20 x 30 CI | 3.311 ms (9.131) | 1.614 ms (16.205) | 2.097 ms (6.440) | 0/6,075 | 5.43 GB | 9.05 MB | 252,712 KB | 625 ms / 13,800 KB |
| 10 x 60 local | 6.524 ms (10.172) | 4.491 ms (13.010) | 14.398 ms (25.888) | 0/3,001 | 3.31 GB | 5.51 MB | 285,532 KB | 642 ms / 16,100 KB |

Coordinator cost is flat as shards double at fixed clients/events: route p50
1.054 -> 1.092 ms, p99 2.880 -> 3.311 ms, all-tick p99 1.819 -> 1.614 ms,
RSS +100 KB, batch max 516 -> 518. Broker RSS is flat (13,844 -> 13,800 KB);
CPU 459 -> 625 ms (+36%) because per-shard tick batches double (20 -> 40
route batches/tick at the same total events), published 7,923 -> 12,741
and delivered 8,058 -> 13,312; per-shard CPU falls 45.9 -> 31.3 ms, so total
growth is sublinear. `Broker.remove` now cleans only the leaving handler's
topics (O(handler topics)) instead of scanning all topics (O(shards));
broker stats add `cpu_ms`/`rss_kb` on graceful shutdown. 20 x 30 ran only on
CI (5.43 GB total RSS does not fit the local 3.9 GiB runner); local 10 x 60
fits at 3.31 GB.

**Updated capacity table** (final code, full event rate = 1 cross-shard
event/seat/s, CHURN=1; route p99 with max; shard p99 with max; refusals are
guest failures / joins).

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 1 x 300 self-routed (local, 12 s) | 300 | 300 | 3.40 ms (6.55) | 16.6 ms (24.6) | 0/486 | 0/729 | 0.72 GB | 2.39 MB |
| 2 x 250 (local, 12 s) | 500 | 500 | 4.05 ms (4.40) | 12.9 ms (21.2) | 0/974 | 0/1,232 | 1.01 GB | 2.02 MB |
| 5 x 100 (local, 12 s) | 500 | 500 | 7.79 ms (12.19) | 23.7 ms (42.9) | 0/1,566 | 0/1,301 | 1.87 GB | 3.74 MB |
| 6 x 100 (local, 60 s) | 600 | 600 | 6.39 ms (13.06) | 15.9 ms (29.6) | 0/7,589 | 0/6,572 | 2.16 GB | 3.61 MB |
| 6 x 100 (local, 30 min) | 600 | 600 | 6.72 ms (80.73, 3/34,781 over) | 20.0 ms (194.1) | 143/216,301 | 0/187,916 | 2.20 GB (+39.4 MB drift) | 3.66 MB |
| 6 x 100 (CI, 60 s) | 600 | 600 | 1.84 ms (6.83) | 6.4 ms (7.6) | 0/7,540 | 0/6,630 | 1.89 GB | 3.15 MB |
| 10 x 60 (local, 12 s) | 600 | 600 | 6.52 ms (10.17) | 14.4 ms (25.9) | 0/3,001 | 0/1,565 | 3.31 GB | 5.51 MB |
| 10 x 60 (CI, 12 s) | 600 | 600 | 2.88 ms (6.24) | 3.6 ms (8.0) | 0/3,061 | 0/1,603 | 2.90 GB | 4.84 MB |
| 20 x 30 (CI, 12 s) | 600 | 600 | 3.31 ms (9.13) | 2.1 ms (6.4) | 0/6,075 | 0/1,611 | 5.43 GB | 9.05 MB |

**Honest limits.** The 30-minute run FAILED the strict 0-over coordinator
gate (3/36,574; max 80.7 ms) and had 143/216,301 shard ticks over 50 ms
(max 194.1 ms) from host scheduling pauses; 30-minute 0-over is not claimed.
20 x 30 was run only on CI (does not fit local 3.9 GiB); 50 x 100 = 5,000
clients was NOT run and is NOT claimed; 7 x 100+ not run. 1 x 300 is
self-routed, not cross-shard; 2 x 250, 5 x 100, 6 x 100, 10 x 60 and 20 x 30
are real cross-shard. Production MAX_PLAYERS stays 100. The real-internet
item 4 remains PENDING in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

Report: [`labs/reports/T148-SYN-12RGA_NET_SCALE_ROUND7.md`](./reports/T148-SYN-12RGA_NET_SCALE_ROUND7.md).

## 23. Stall recovery, slim shard memory, 1,000 clients (scale round 8, T151-SYN-16B6T)

**Stalled host: 250 ms coordinator + shard freeze.** `mesh_scale_harness.sh`
accepts `STALL_MS`, `STALL_AT_S` (after the guest starts), `STALL_SHARD_INDEX`
and `STALL_GAP_US`. A Python child sends `SIGSTOP` to the explicit coordinator
PID and one shard PID together for 250 ms, then `SIGCONT` in a `finally`
block; cleanup resumes stopped targets before terminating them. Coordinator
and shard take `--stall_gap_us`, log `COORDINATOR STALL` / `SHARD STALL` with
the real tick gap, and report `stall_seen`, `stall_gap_max_us` and post-stall
and first-20-tick recovery p50/p99/max/over fields alongside the all-tick
stats. Stall-mode gates: stall observed in both processes, 0 guest join
failures, 0 dropped routes and lossless routing, recovery window p99/max
<= 50 ms with 0 over for coordinator and every shard, full post-stall p99
<= 50 ms with full-tail max/over reported; the freeze tick itself is not
failed in the all-tick gate, and both clean runs had 0 all-tick over ticks.
`scripts/mesh_stall_test.sh` wraps the default rung and `mesh_soak_ci.sh`
runs it in CI. **No mesh service defect reproduced**: 0 dropped, 0 join
failures, 0 recovery bursts; `coordinator_service.gd` and `tcp_shard_bus.gd`
are unchanged. Local 6 x 100 12 s CHURN=1: coordinator gap 253.4 ms and
shard_2 gap 289.8 ms, 7,165 routed / 0 dropped, 1,594 joins / 0 failures,
coordinator recovery 20 ticks max 8.066 ms over 0, full tail 166 ticks p99
5.502 / max 8.066 over 0, shard_2 recovery max 10.106 ms over 0, tail p99
9.772 / max 10.988 over 0, RSS 1.19 GB. CI: coordinator gap 305.0 ms, shard
gap 297.7 ms, 7,160 routed / 0 dropped, 1,600 joins / 0 failures, recovery
max 12.420 ms / 7.053 ms over 0, RSS 0.92 GB.

**Wide-mesh memory: cause and fix.** Round 7 CI 20 x 30 was 5,431,896 KB
(5.43 GB, 9.05 MB/client): shards 5,057,788 KB (~253 MB per full-project
process), coordinator 252,712 KB, guest 121,396 KB. Fixed per-process cost
(108 autoloads, 902 resources; ~286.6 MB local full shard vs 134.8 MB minimal
headless guest) dominated and was divided by only 30 seats per shard.
Summed RSS also counts shared engine pages once per process. The new minimal
`srv/scale_shard` project runs the real `NetworkManager`,
`CoordinatorService`, `TcpShardBus`, `ShardBusRegistry`, `MeshRole`,
`GameConfig` and `GameLog` through symlinked `core/` and `adapters/`, with
six inert autoload stubs (`AppFirewall`, `InputManager`,
`InteractionLayer`, `ChatService`, `LoginService`, `TickService`) named only
by non-scale NetworkManager paths. It lives under `srv/` (not `game/`) so
the full game's parse/autoload linters do not scan the symlinked trees and
report duplicate `class_name` declarations. The harness defaults
`SHARD_PROJECT` and `COORD_PROJECT` to `$ROOT_DIR/srv/scale_shard` with
absolute script paths; the full project is opt-in via env. Local shard RSS
falls ~286.6 -> 147.0 MB and coordinator ~285.5 -> 146.8 MB; CI 20 x 30
shard average 114.0 MB and coordinator 113.5 MB. CI 20 x 30 falls
**5,431,896 KB / 9.05 MB/client -> 2,514,808 KB / 4.19 MB/client (-53.7%)**,
within 12% of the round 7 3.74 flat figure; CI 10 x 60 2.90 GB / 4.84 ->
1.37 GB / 2.29 MB; CI 6 x 100 60 s 1.89 GB / 3.15 -> 0.92 GB / 1.54 MB;
local 5 x 100 1.87 GB / 3.74 -> 1.04 GB / 2.07 MB; local 6 x 100 60 s
2.16 GB / 3.61 -> 1.19 GB / 1.98 MB; local 10 x 60 3.31 GB / 5.51 ->
1.77 GB / 2.96 MB; local 20 x 30 now fits at 3.24 GB / 5.41 MB. Because
the slim project is used for every rung, the slim flat rungs also fell;
20 x 30 remains ~2.7x per client against slim 5 x 100/6 x 100 because each
of 20 processes pays the ~114 MB CI / ~147 MB local headless Godot floor.
Multi-shard process packing was not done; that is the remaining gap.

**10 x 100 = 1,000 clients at 1,000 events/s (CHURN=1, PASS).** Local 12 s:
12,015 routed / 0 dropped, 2,570 joins / 0 failures, route p99 11.767 ms
(max 13.681, 0/241), all p99 11.611 ms (0/345), shard p99 18.449 ms (max
29.784, 0/2,884), 1.79 GB / 1.79 MB/client. Local 60 s: 59,990 routed /
0 dropped, 10,938 joins / 0 failures, route p99 8.253 ms (max 14.611,
0/1,198), all p99 8.180 ms (0/1,292), shard p99 15.560 ms (max 42.365,
0/12,480), 1.79 GB / 1.79 MB/client. CI 12 s: 11,960 routed / 0 dropped,
2,641 joins / 0 failures, route p99 16.757 ms (max 18.914, 0/240), all p99
7.028 ms (0/327), shard p99 8.028 ms (max 14.332, 0/2,913), 1.39 GB /
1.39 MB/client. All are real cross-shard traffic (foreign=all), 0 engine
noise.

**CI and updated capacity table.** `mesh_soak_ci.sh` runs 60 s 6 x 100, 12 s
stall 6 x 100 (250 ms freeze), 12 s 10 x 60, 12 s 20 x 30 and 12 s 10 x 100.
On `b90c2212` (run 52745933175) the job PASSED in 2 min 55 s (all five
rungs; first-SHA validation/g4 failures from the nested project path were
fixed by the move to `srv/`). Rows are final round 8 code with minimal
`srv/scale_shard`; full event rate = 1 cross-shard event/seat/s, CHURN=1.

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 5 x 100 (local, 12 s) | 500 | 500 | 5.478 ms (10.441) | 11.267 ms (19.882) | 0/1,450 | 0/1,332 | 1.04 GB | 2.07 MB |
| 6 x 100 (local, 60 s) | 600 | 600 | 5.320 ms (8.697) | 11.509 ms (22.737) | 0/7,489 | 0/6,624 | 1.19 GB | 1.98 MB |
| 6 x 100 stall 250 ms (local, 12 s) | 600 | 600 | 7.145 ms (8.066) | 11.573 ms (14.197) | 0/1,709 | 0/1,594 | 1.19 GB | 1.98 MB |
| 10 x 60 (local, 12 s) | 600 | 600 | 9.399 ms (17.502) | 15.903 ms (23.918) | 0/2,880 | 0/1,582 | 1.77 GB | 2.96 MB |
| 20 x 30 (local, 12 s) | 600 | 600 | 11.736 ms (24.706) | 21.334 ms (36.191) | 0/5,794 | 0/1,576 | 3.24 GB | 5.41 MB |
| 10 x 100 (local, 12 s) | 1,000 | 1,000 | 11.767 ms (13.681) | 18.449 ms (29.784) | 0/2,884 | 0/2,570 | 1.79 GB | 1.79 MB |
| 10 x 100 (local, 60 s) | 1,000 | 1,000 | 8.253 ms (14.611) | 15.560 ms (42.365) | 0/12,480 | 0/10,938 | 1.79 GB | 1.79 MB |
| 6 x 100 (CI, 60 s) | 600 | 600 | 3.337 ms (9.032) | 7.648 ms (8.585) | 0/7,488 | 0/6,629 | 0.92 GB | 1.54 MB |
| 6 x 100 stall 250 ms (CI, 12 s) | 600 | 600 | 9.007 ms (12.420) | 7.573 ms (7.842) | 0/1,727 | 0/1,600 | 0.92 GB | 1.54 MB |
| 10 x 60 (CI, 12 s) | 600 | 600 | 5.822 ms (13.445) | 8.803 ms (11.548) | 0/2,919 | 0/1,609 | 1.37 GB | 2.29 MB |
| 20 x 30 (CI, 12 s) | 600 | 600 | 6.011 ms (18.844) | 4.301 ms (18.132) | 0/5,802 | 0/1,611 | 2.51 GB | 4.19 MB |
| 10 x 100 (CI, 12 s) | 1,000 | 1,000 | 16.757 ms (18.914) | 8.028 ms (14.332) | 0/2,913 | 0/2,641 | 1.39 GB | 1.39 MB |

**Honest limits.** 50 x 100 = 5,000 clients was NOT run and is NOT claimed;
7 x 100+ was not run. The 30-minute soak was not rerun (round 7's 30-minute
run still FAILED strict 0-over on 3/36,574 ticks; no round-8 30-minute
claim). Stall coverage is one 250 ms freeze of coordinator + shard_2 on
6 x 100 12 s; not tested at 20 x 30/10 x 100, repeated or longer stalls,
multiple shards or real hypervisor pauses. The minimal project is a harness
runtime entry, not the production launcher; six autoloads are inert stubs
and the symlinked paths are Linux-style. 10 x 100 60 s ran only locally.
No version bump or publish. The real-internet item 4 remains PENDING in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

Report: [`labs/reports/T151-SYN-16B6T_NET_SCALE_ROUND8.md`](./reports/T151-SYN-16B6T_NET_SCALE_ROUND8.md).

## 24. Packed shards, hard stalls, production shard, 30-minute soak (scale round 9, T151-SYN-16B6T)

**Packed shards: several logical shards in one Godot process.** New
`game/tests/support/mesh_packed_shard.gd` hosts several real
`NetworkManager` instances in one process. Each logical shard has its own
holder `Node`, its own `SceneMultiplayer` API
(`set_multiplayer(api, holder.get_path())`), its own ENet UDP port, its own
real `TcpShardBus` connection to the broker, roster, route emission, tick
slicing, stall windows and `SHARD RESULT` line; the process shares one
SceneTree loop, one `SHARD MEM` RSS stream and one firewall stub. The
harness (`SHARDS_PER_PROCESS`, default 1; `SHARD_PACK_SCRIPT`) launches
`ceil(shards / SHARDS_PER_PROCESS)` processes, waits for `SHARD POOL
READY/IDLE`, parses all `SHARD RESULT` lines per log by `shard_id`, dedupes
shard RSS by `proc_group` (`proc_rss_kb`) and maps stall target shards to
the explicit packed process PID. `mesh_soak_summary.py` parses all result
lines per log. Local 10 x 60 (2 processes, 5 each): 7,188 routed / **0
dropped**, 1,602 joins / **0 failures**, route p99 5.487 ms, **597,436 KB
(0.60 GB) / 0.996 MB per client** vs round 8 1.77 GB / 2.96 MB (-66.3%).
Local 20 x 30 (4 processes, 5 each): 7,186 routed / **0 dropped**, 1,612
joins / **0 failures**, route p99 5.243 ms, **895,944 KB (0.90 GB) / 1.49
MB per client** vs round 8 3.24 GB / 5.41 MB (-72.4%). CI receipt
`086abf50`: 10 x 60 **471,872 KB (0.47 GB) / 0.787 MB/client** (-65.7%),
20 x 30 **696,920 KB (0.70 GB) / 1.16 MB/client** (-72.3% vs round 8;
-87.2% vs round 7 5.43 GB / 9.05 MB). Both are below the flat rungs (local
6 x 100 slim 1.98 MB/client; CI 6 x 100 1.54 MB/client, CI 10 x 100 1.39
MB/client): the residual per-process Godot floor is no longer paid per
sparse shard.

**Slim vs production game project as shard (6 x 100, 60 s, CHURN=1).**
Both runs pinned coordinator/guest to the minimal projects and changed only
`SHARD_PROJECT` (`$PWD/game` production vs `$PWD/srv/scale_shard` slim);
`SHARDS_PER_PROCESS=1`. Production boots 114 autoloads vs 10 in slim; real
`TickService` runs its own timer, `_phase4_diff_emit` and persistence work
every tick, and real `AppFirewall` enforces per-IP limits (harness lifts it
to cap+16 as usual). Production: 36,000 routed / **0 dropped** / **0 join
failures** (6,552 joins), route p99 **10.480 ms** (max 31.982, 0/1,168),
coordinator all-tick p99 8.054 ms (0/1,752), worst shard p99 24.985 ms
(max 58.923, **3/7,528 over**), RSS **2,023,480 KB (2.02 GB) / 3.37
MB/client** (shard processes avg 286,773 KB). Slim: 35,985 routed / 0 /
0 (6,566 joins), route p99 10.168 ms (max 30.490, 0/1,155), all p99 10.032
ms (0/1,286), shard p99 35.066 ms (max 121.258, 22/7,497 over), RSS
1,187,452 KB (1.19 GB) / 1.98 MB/client (shard processes avg 147,465 KB).
Verdict: production is not worse in transport/routing behaviour (0 drops,
0 failures; route p99 +0.312 ms = +3.1%; shard p99/max/over lower in this
sample). The gap is fixed memory: +139.3 MB per shard process / +0.84 GB
total for 6 shards from 114 autoloads, full resources and real `TickService`;
full-project startup/teardown wall 87.6 s vs 64.3 s. No mesh transport
defect was hidden by the slim project; full production coordinator was not
tested.

**Hard stalls: 3 x 500 ms freezes of coordinator + two shards.**
`scripts/mesh_hard_stall_test.sh` and harness env
`STALL_SHARD_INDEXES`, `STALL_REPEAT`, `STALL_INTERVAL_S`, `STALL_AT_S`,
`STALL_MS`, `STALL_GAP_US`; a Python freezer sends `SIGSTOP` to the explicit
coordinator PID and target shard PID(s) for 500 ms, repeats three times at
5/9/13 s, and `SIGCONT`s in `finally`. Coordinator and shard scripts take
`--stall_expected=K` and emit per-stall 20-tick recovery windows
(`recovery_windows_started/complete`, `recovery_min_ticks`,
`recovery_p99_max_us`, `recovery_max_us`, `recovery_over_total`, legacy
first-stall fields). Gates: coordinator + targets see 3 stalls / 3 complete
windows / >=20 ticks / 0 over; every shard that saw a stall has 0 over in
all windows; 0 guest join failures; 0 dropped routes and lossless routing.
Local 10 x 100 (unpacked, indexes 2,3): coordinator gap 549.403 ms,
worst window 25.075 ms over 0, post 265 ticks p99 14.908 / max 25.075 over
0, all ticks 0/427; shard_2 gap 549.436 ms, worst window 14.412 ms over 0,
all-tick 1/385 (freeze tick 515.154 ms), shard_3 worst window 14.214 ms
over 0, 0/380; 17,685 routed / 0 dropped, 3,615 joins / 0 failures, all
shard ticks 1/4,055 over, RSS 1.79 GB. Local packed 20 x 30 (4 processes,
freeze indexes 2,7 = 2 processes / 10 logical shards): coordinator gap
544.828 ms, worst window 18.415 ms over 0, post 263 ticks p99 13.764 /
max 502.190 over 1 (freeze landed inside a route tick; route phase max
500.515 ms), all ticks 1/402; all 10 logical shards in the two frozen
processes saw 3 stalls each (30 complete windows, 0 over, worst window
14.777 ms), targeted shard_2 11.093 ms / shard_7 12.289 ms worst window
over 0; all shard ticks 5/7,858 over (max 512.869 ms freeze tick); 10,324
routed / 0 dropped, 2,198 joins / 0 failures, RSS 0.90 GB / 1.49 MB/client.
No mesh service defect reproduced; `coordinator_service.gd` and
`tcp_shard_bus.gd` are unchanged. The only over ticks are freeze ticks and
non-frozen host preemption, not post-stall bursts (every recovery window
0 over). CI hard stalls on `086abf50`: 10 x 100 0 all-tick over (0/402,
worst window 19.310 ms, 17,660 routed / 0 dropped, 3,682 joins / 0
failures, 1.40 GB), packed 20 x 30 0 all-tick over (0/394, worst window
8.932 ms, 10,336 routed / 0 dropped, 2,216 joins / 0 failures, 1.16 MB/client).

**30-minute 10 x 100 churn soak (FAILED strict 0-over coordinator gate).**
Local unpacked 10 x 100 at 1,000 clients / 1,000 events/s, CHURN=1, 1,808.1 s
wall: 1,787,035 routed / **0 dropped**, 303,614 guest joins / **0 failures**
(0.000% refusal), 303,645 shard joins/leaves, roster peak 1,000, final
registered 0, all traffic foreign-source, 0 engine noise. Coordinator
36,112 ticks: p50 3.112 / p99 16.250 / **max 136.244 ms**, **23/36,112 all
ticks over 50 ms** (route 35,242 ticks: p50 3.157 / p99 16.473 / max 136.244,
**23/35,242 over**). Shards 358,021 ticks: p50_max 8.541 / p99_max 41.942 /
**max 561.980 ms**; p99 is under the 50 ms gate, but **2,420/358,021 shard
ticks were over 50 ms** (per shard 207-255 over, max 327.970-561.980 ms).
Slice deferred 278,540 ticks / 11,838,043 peer deferrals / 7,236,350 peers
processed. RSS drift (t>=30 s): coordinator +2.0 MB (+1.35%), shard group
+8.8 MB (+0.60%), guest group +21.3 MB (+12.54%), **total +32.1 MB (+1.79%)**
from 1,791,884 to 1,823,956 KB; all four drift checks passed (limits
32/64/32/64 MB). Final sample 1,823,996 KB / **1.82 MB/client**; broker
1,270,299 published / 1,270,432 delivered / CPU 134,883 ms / RSS 17,084 KB.
Guest join p50 190 / p99 1,303 / max 5,005 ms; close p99 682 ms, 274 close
timeouts. Harness and `mesh_soak_summary.py` both reported **FAIL (2 checks
failed)** on the two coordinator 0-over gates; routing, refusal, noise and
drift checks passed. Top over ticks stalled one phase on a small batch
(tick 6633 136.244 ms ingest_parse 104.624 ms / 45 routed; tick 10084
129.827 ms publish 112.920 ms / 65 routed; tick 10677 108.305 ms route
96.370 ms / 35 routed), consistent with host scheduling pauses under 12
Godot processes on 2 cores, not load-proportional work. Compared with round
7's 6 x 100 30-minute soak (3/36,574 coordinator over max 80.73 ms;
143/216,301 shard over max 194.1 ms), this 1.67x-client run had more over
and larger maxima; no 30-minute 0-over claim is made.

**CI and updated capacity table.** `mesh_soak_ci.sh` now runs seven rungs:
60 s 6 x 100; 12 s 250 ms stall 6 x 100; 12 s packed 10 x 60 (5/process);
12 s packed 20 x 30 (5/process); 18 s hard stall 10 x 100; 18 s hard stall
packed 20 x 30; 12 s 10 x 100. On commit `086abf50` (run 52758918708, job
163294364625) the job PASSED in **3 min 24 s** (13:22:50-13:26:14 UTC), all
seven harness rungs PASS, summarized rungs PASS, log ends `[ci-soak] all
requested mesh rungs PASS`. Rows are final round 9 code; local 2 cores /
3.9 GiB, CI `ubuntu-latest`; full event rate = 1 cross-shard event/seat/s;
route p99 = coordinator route-tick p99 (max); shard p99 = worst shard tick
p99 (max); over = shard ticks over 50 ms; refusals = guest failures / guest
joins; all rows 0 dropped, 0 engine noise, lossless routing. Hard-stall rows
have 0 over in every 20-tick recovery window; all-tick max/over include the
freeze tick.

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 6 x 100 slim (local, 60 s) | 600 | 600 | 10.168 ms (30.490) | 35.066 ms (121.258) | 22/7,497 | 0/6,566 | 1.19 GB | 1.98 MB |
| 6 x 100 production shard (local, 60 s) | 600 | 600 | 10.480 ms (31.982) | 24.985 ms (58.923) | 3/7,528 | 0/6,552 | 2.02 GB | 3.37 MB |
| 10 x 60 packed 5/proc (local, 12 s) | 600 | 600 | 5.487 ms (8.046) | 9.353 ms (13.577) | 0/2,855 | 0/1,602 | **0.60 GB** | **0.996 MB** |
| 20 x 30 packed 5/proc (local, 12 s) | 600 | 600 | 5.243 ms (9.078) | 6.587 ms (12.124) | 0/5,771 | 0/1,612 | **0.90 GB** | **1.49 MB** |
| 10 x 100 hard stall 3 x 500 ms (local, 18 s) | 1,000 | 1,000 | 19.771 ms (25.075) | 18.213 ms (515.154) | 1/4,055 | 0/3,615 | 1.79 GB | 1.79 MB |
| 20 x 30 packed hard stall 3 x 500 ms (local, 18 s) | 600 | 600 | 13.764 ms (502.190) | 17.407 ms (512.869) | 5/7,858 | 0/2,198 | 0.90 GB | 1.49 MB |
| 10 x 100 churn soak (local, 30 min) | 1,000 | 1,000 | 16.473 ms (136.244) | 41.942 ms (561.980) | **2,420/358,021** | 0/303,614 | 1.82 GB (+32.1 MB drift) | 1.82 MB |
| 6 x 100 slim (CI, 60 s) | 600 | 600 | 1.421 ms (6.628) | 4.387 ms (6.544) | 0/7,473 | 0/6,636 | 0.92 GB | 1.54 MB |
| 6 x 100 stall 250 ms (CI, 12 s) | 600 | 600 | 6.158 ms (7.769) | 4.673 ms (5.959) | 0/1,705 | 0/1,606 | 0.92 GB | 1.54 MB |
| 10 x 60 packed 5/proc (CI, 12 s) | 600 | 600 | 2.838 ms (6.870) | 2.845 ms (4.091) | 0/2,838 | 0/1,612 | **0.47 GB** | **0.787 MB** |
| 20 x 30 packed 5/proc (CI, 12 s) | 600 | 600 | 2.000 ms (5.880) | 1.482 ms (2.143) | 0/5,703 | 0/1,615 | **0.70 GB** | **1.16 MB** |
| 10 x 100 (CI, 12 s) | 1,000 | 1,000 | 5.880 ms (8.932) | 5.750 ms (9.254) | 0/2,882 | 0/2,667 | 1.39 GB | 1.39 MB |
| 10 x 100 hard stall 3 x 500 ms (CI, 18 s) | 1,000 | 1,000 | 9.933 ms (19.310) | 6.811 ms (12.870) | 0/4,011 | 0/3,682 | 1.40 GB | 1.40 MB |
| 20 x 30 packed hard stall 3 x 500 ms (CI, 18 s) | 600 | 600 | 5.324 ms (8.932) | 1.426 ms (2.247) | 0/7,825 | 0/2,216 | 0.70 GB | 1.16 MB |

The 30-minute soak row is a measured **FAIL** on the strict coordinator 0-over
gate (23/36,112 all ticks, 23/35,242 route ticks over 50 ms, max 136.244 ms);
shard p99 41.942 ms passed the p99 gate but 2,420/358,021 shard ticks were
over 50 ms (max 561.980 ms). Routing, refusals, noise and drift checks passed.

**Honest limits.** 50 x 100 = 5,000 real clients was NOT run and is NOT
claimed. Packed shards share a process, not state/transport; in packed
20 x 30 freezing indexes 2 and 7 stops 10 logical shards, and RSS is summed
by deduped process RSS (4 shard processes), not PSS. Packed rows use the
minimal `srv/scale_shard`; packed production-game shards were not run.
Production comparison is one local 60 s sample with slim coordinator/guest
and the shard project as the only variable; full production coordinator and
guest were not tested. Hard stalls are 3 x 500 ms local + CI, not real
hypervisor pauses or >2 shard-process freezes. The 30-minute 10 x 100 soak
FAILED the strict 0-over coordinator gate (23/36,112 all ticks, 23/35,242
route ticks over 50 ms, max 136.244 ms; shard p99 41.942 ms passed but
2,420/358,021 shard ticks over, max 561.980 ms) while 0 drops, 0 join
failures, 0 engine noise and +32.1 MB RSS drift (within thresholds) passed;
round 7's 6 x 100 30-minute soak also failed (3/36,574 coordinator over, max
80.73 ms; 143/216,301 shard over, max 194.1 ms). The
slim project remains a harness runtime entry with six inert autoload stubs
and Linux-style symlinks, not the production launcher. Real-internet item 4
remains PENDING / NOT MEASURED / NOT CLAIMED in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
No version bump or publish.

Report: [`labs/reports/T151-SYN-16B6T_NET_SCALE_ROUND9.md`](./reports/T151-SYN-16B6T_NET_SCALE_ROUND9.md).


## 25. Production shard memory cut, 50 ms shard tick budget, 30-minute soak (scale round 10, T151-SYN-16B6T)

**Production memory gap closed.** Full production `game/` booted 114
autoloads and 902 resources at 286,904 KB RSS local; the mesh shard path
only needs the five transport autoloads (`GameLog`, `CoordinatorService`,
`GameConfig`, `AppFirewall`, `NetworkManager`). New
`scripts/mesh_prod_shard_project.sh` stages the real `game/` tree with an
`override.cfg` that keeps those five autoloads real and replaces the other
109 with inert stubs (five NetworkManager hook stubs plus
`srv/scale_shard/stub_noop.gd`). Staged boot is **150,220 KB RSS / 29.3 MB
static / 35 resources** vs full 286,904 KB / 100.5 MB / 902 resources and
slim 146,900 KB / 27.5 MB / 28 resources. Local staged production 6 x 100
60 s is **1,207,860 KB (1.15 GB) / 1.966 MB per client** vs slim 1,188,752 KB
/ 1.935 MB (shard average 150,837 vs 147,692 KB, **+3.1 MB/shard**; round 9
was +139.3 MB/shard and 3.37 MB/client). Production 10 x 100 60 s is
**1,825,992 KB (1.74 GB) / 1.783 MB per client** vs slim 1,794,672 KB /
1.753 MB (+3.1 MB/shard), 0 drops and 0 join refusals. The production
`project.godot` and client boot are unchanged; unused autoloads are optional
in shard mode, not lazily loaded inside the full client. Packed and slim
rows use the minimal shard project; packed production shards were not run.

**Hard 50 ms shard tick work budget with carry.** Both flat and packed
shards use shared `game/core/mesh/shard_tick_budget.gd` (default 50,000 us,
1 ms epilogue reserve, FIFO carry queues, deferred-tick counter).
`TcpShardBus.poll(topic, budget_us)` bounds receive/line parsing while
keeping unparsed bytes in `_rx_buf` at line boundaries. Broadcast slices,
queued routed messages and route emission credit stop at the 50 ms deadline
and carry to the next tick without loss or reordering; new SHARD RESULT
fields report budget, deferred ticks, pending max/end and deferred bus
bytes. Deterministic probe `scripts/mesh_tick_budget_test.sh` (shared helper,
100 entities, 600 ordered updates, 150 emitted routes, 500 ms injected
stall vs no stall): **9/9 pass**, max tick work 49.5 / 49.6 ms, 0 pending,
same entities, peer views, ordered route sequence and digest
`d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`. Local
hard-stall 10 x 100 (3 x 500 ms) passes with 0/4,054 shard ticks over,
0 drops, 0 join refusals and 0 recovery-window over ticks; packed 20 x 30
has one freeze-tick over (508.944 ms) with 0 recovery-window over. Wall ticks
above 50 ms from host scheduling pauses are reported, not hidden; the
budget bounds work, not a SIGSTOP or hypervisor pause inside a tick.
**30-minute 10 x 100 soak with the tick budget FAILED the strict 0-over
coordinator gate.** Wall 1,808 s: 1,799,710 routed / 0 dropped, 308,658
joins / 0 failures (0.000%), 0 engine noise, all traffic foreign-source;
coordinator 36,113 ticks p50 2.967 / p99 11.127 / max 63.104 ms with
**1/36,113 all ticks over 50 ms** (route 1/35,670 over, max 63.104 ms);
shard p99 25.027 ms passed but 442/360,474 wall ticks were over 50 ms (max
163.802 ms; round 9 2,420/358,021, max 561.980 ms), 397 budget-deferred
ticks, 35 max pending routed, 0 pending at exit, 4,195 max deferred bus
bytes; RSS drift +32.1 MB (+1.79%) within thresholds, final 1,825,432 KB /
1.783 MB per client. Harness and summary both FAIL with 2 coordinator
0-over checks; budget, pending, shard p99, routing, refusals, drift and
noise checks pass.

**Final capacity table (all local round 10 measured rungs).** Event rate is
configured aggregate events/s. Route tick p99 is coordinator route-tick p99;
shard tick p99 is the worst per-shard p99. RSS is coordinator + deduped shard
process RSS + guests; MB per client is total RSS / clients.

| Rung | Clients | Event rate | Route tick p99 | Shard tick p99 | Drops | Join refusals | RSS | MB per client |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Production shard 6 x 100 (60 s) | 600 | 600/s | 7.051 ms | 13.759 ms | 0 | 0 / 6,588 | 1,207,860 KB (1.15 GB) | **1.966 MB** |
| Slim shard 6 x 100 (60 s) | 600 | 600/s | 12.123 ms | 31.215 ms | 0 | 0 / 6,528 | 1,188,752 KB (1.13 GB) | 1.935 MB |
| Production shard 10 x 100 (60 s) | 1,000 | 1,000/s | 9.642 ms | 22.404 ms | 0 | 0 / 10,735 | 1,825,992 KB (1.74 GB) | **1.783 MB** |
| Slim shard 10 x 100 (60 s) | 1,000 | 1,000/s | 11.777 ms | 31.349 ms | 0 | 0 / 10,645 | 1,794,672 KB (1.71 GB) | 1.753 MB |
| Packed 10 x 60, 5/proc (12 s) | 600 | 600/s | 6.666 ms | 10.657 ms | 0 | 0 / 1,593 | 606,016 KB (0.58 GB) | **0.986 MB** |
| Packed 20 x 30, 5/proc (12 s) | 600 | 600/s | 8.734 ms | 11.232 ms | 0 | 0 / 1,576 | 897,288 KB (0.86 GB) | **1.460 MB** |
| Slim shard 10 x 100 (12 s) | 1,000 | 1,000/s | 14.854 ms | 23.530 ms | 0 | 0 / 2,436 | 1,793,204 KB (1.71 GB) | 1.751 MB |
| Hard stall 10 x 100, 3 x 500 ms (18 s) | 1,000 | 1,000/s | 18.208 ms | 23.597 ms | 0 | 0 / 3,522 | 1,793,584 KB (1.71 GB) | 1.752 MB |
| Packed 20 x 30 hard stall, 3 x 500 ms (18 s) | 600 | 600/s | 9.981 ms | 13.647 ms | 0 | 0 / 2,204 | 897,400 KB (0.86 GB) | 1.461 MB |
| 10 x 100 churn soak (30 min) | 1,000 | 1,000/s | 11.170 ms | 25.027 ms | 0 | 0 / 308,658 | 1,825,432 KB (1.74 GB) | **1.783 MB** |

**CI and limits.** On code commit `3e3d5b54` (run 52775835199, job
163351995932) the mesh-soak job passed in 3 min 48 s with the probe and all
eight rungs, including the new staged production 6 x 100 rung.
Final PR head checks are the merge gate. 50 x 100 = 5,000 clients was NOT run and is NOT claimed. Hard
stalls are 3 x 500 ms local + CI, not real hypervisor pauses or more than two
frozen shard processes. Real-internet item 4 remains PENDING / NOT MEASURED
/ NOT CLAIMED in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
No version bump or publish.

Report: [`labs/reports/T151-SYN-16B6T_NET_SCALE_ROUND10.md`](./reports/T151-SYN-16B6T_NET_SCALE_ROUND10.md).

## 26. Strict 0-over ticks, 16 x 100 30-minute soak, flat memory, production profile drift guard (scale round 11, T157-SYN-ZPJ83)

**Strict 0-over gate and 16 x 100 soak.** Packed 16 x 100 (1,600 clients / 1,600 events/s, CHURN=1, 1,803,701 ms) routed 2,783,235 / 0 dropped / 0 publish failures with 385,278 guest joins / 0 failures (0.000%), 0 close timeouts, 0 engine noise and flat memory. **Strict 0-wall-over FAILED for both coordinator and shard on the shared 2-core host:** coordinator 8/36,058 all ticks over 50 ms (route 4/34,583, max 119.995 ms, p99 17.6-17.9 ms); shards 12/557,464 wall over (max 267.951 ms, p99_max 6.600 ms). Every over tick is a single-phase 50-268 ms host pause with tiny work and pending 0 at exit; short 60 s runs at the same code pass 0 over (coordinator max 24.976 ms, shard max 31.069 ms). Memory passes: after 30 s coordinator +0.0 MB (+0.00%), shards +0.0 MB (+0.02%), guests +0.4 MB (+0.21%), total +0.5 MB (+0.09%); post-5-min drift 0.0 MB for all four (+0.00/+0.02/+0.00/+0.01%); final 529,076 KB (0.50 GiB) / 330.7 KB per client.

**Memory leak fixed.** Unbounded per-tick latency Arrays in coordinator/shard
harnesses grew ~460 KB/min at 16 packed shards (earlier soak: shards +13.6 MB,
coordinator +1.9 MB). New `game/core/mesh/tick_latency_hist.gd` keeps fixed
100 us bins (0..1 s) plus exact max; guest join/connect/close use fixed 1 ms
bins (0..60000 ms) with bounded RTT. Final 30-minute soak RSS: coordinator 146,080 KB flat, shards 192,572 -> 192,620 KB (+0.02%), guests 189,968 -> 190,376 KB (+0.21%), total 528,620 -> 529,076 KB (+0.5 MB / +0.09%); all <2% after 30 s and flat after 5 min (0.0 MB / +0.00% to +0.02% within max(1.0 MB, 1.00%)).

**Coordinator budget, carry and publish fix.** `CoordinatorService` now bounds
every tick phase under a 25 ms work deadline (50% of the 50 ms budget;
reserve clamp 90% for small budgets), with FIFO carry queues for mesh mail,
route requests and publish groups, budgeted line-boundary bus poll, exit-only
lossless drain folded into totals, and `publish_many` batches (final 12 groups
/ 144 events; groups split at 96). `TcpShardBus` now uses a bounded 8 MB TX
FIFO flushed with `put_partial_data` at 4 MB backpressure (no dropped carry),
a close drain, and no per-batch poll, removing the 40-112 ms blocking
`StreamPeer.put_data()` publish stalls; tuned runs use `BROKER_NICE=0`. The
30-minute soak below ran on the intermediate 10 ms deadline / 4-group /
48-event tuning; after merging cairn's 25 x 100 / 50 x 100 CI rungs, CI run
52855399525 passed 6 x 100 60 s, wide, hard-stall, production and 25 x 100
with strict 0-over, then 50 x 100 showed the TX FIFO overflow drop; the final
tuning fixed it (local 25 x 100 12 s: 30,545 routed / 0 dropped / received ==
routed / pending 0/0/0, one shard wall tick over from a host pause).
`network_manager.gd` caches spatial index, template, row/delete JSON and
packed row JSON across deferred broadcast slices and computes visibility by
row index; shard scripts reuse one state bundle across slices, clamp
`TICK_SLICE_US` to at least 250 us, and report phase maxima. Tests:
tick-budget probe 9/9 (digest
`d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`), coordinator
tick test 43/0, short tuned 16 x 100 60 s coordinator p99 14.1 / max 24.976 ms,
0 wall over 50 ms.

**Broker bugs fixed.** Slow/non-reading subscribers could block fan-out or
deadlock two publishers at `send_lock`; `send_bytes` is now non-blocking
(`MSG_DONTWAIT` + `select`) with bounded per-send wait
(`MESH_BROKER_SEND_TIMEOUT_MS`, default 250 ms) and `Broker.publish` removes
and aborts the slow handler. Oversized lines now discard their tail to the
next newline instead of parsing the tail as a command.
`scripts/mesh_bug_broker_test.py` passes. **Production shard profile:**
`scripts/check_mesh_prod_profile.py` now owns the policy/drift check and
staging derives the override from real `game/project.godot` every run; real
`AppFirewall` gets new `stub_notification_service.gd` (`notify`/`send_event`);
kept real-script closure autoload/method drift and headless boot are checked:
`PASS autoloads=115 real=5 hooks=6 noop=104 stubbed=110 keep_tick=0`.
**Harness/summary/CI:** validated CPU placement env (empty/unset = no
pinning), independent
`BROKER_NICE`, strict 0-wall-over coordinator and shard gates, long-soak
memory law (<2.00% drift after 30 s; no growth after 5 min beyond max(1.0 MB,
1.00%)). CI runs the broker test and production profile check before the mesh
soak job.

****Final capacity table (all local round 11 measured rungs).** Event rate is configured aggregate events/s; RSS is coordinator + deduped shard RSS + guests; tuned rows use slice 250, OTHER_NICE=0, BROKER_NICE=0, unpacked spread over CPUs 0,1 and packed CPU 0 (coord/guest/broker) / CPU 1 (shard).**

| Rung | Clients | Rate | Coord route p99 / max (over) | Shard p99 / max (over) | Drops | Joins / failures | RSS / per client | Gate |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Production shard 6 x 100 (60 s) | 600 | 600/s | 14.3 / 37.988 ms (0/1,115) | 13.3 / 46.196 ms (0/7,506) | 0 | 5,060 / 0 | 1,202,316 KB / 2,003.9 KB | PASS |
| Packed 16 x 100, 16/proc (60 s) | 1,600 | 1,600/s | 14.0 / 24.976 ms (0/1,173) | 5.7 / 31.069 ms (0/20,055) | 0 | 13,769 / 0 | 529,632 KB / 331.0 KB | PASS |
| Slim 10 x 100 (60 s) | 1,000 | 1,000/s | 20.3 / 165.285 ms (1/1,072) | 27.8 / 364.598 ms (24/12,433) | 0 | 8,176 / 0 | 1,785,844 KB / 1,785.8 KB | FAIL (host burst) |
| Packed 10 x 60, 5/proc (12 s) | 600 | 600/s | 10.6 / 12.377 ms (0/240) | 9.8 / 68.396 ms (1/2,873) | 0 | 1,254 / 0 | 593,392 KB / 989.0 KB | FAIL (1 over) |
| Packed 20 x 30, 5/proc (12 s) | 600 | 600/s | 12.0 / 14.761 ms (0/239) | 23.9 / 51.925 ms (1/5,796) | 0 | 1,419 / 0 | 894,832 KB / 1,491.4 KB | FAIL (1 over) |
| Packed 16 x 100 30-minute soak | 1,600 | 1,600/s | 17.6 / 89.265 ms (4/34,583) | 6.6 / 267.951 ms (12/557,464) | 0 | 385,278 / 0 | 529,076 KB / 330.7 KB | FAIL (strict wall; memory PASS) |

All rows have 0 drops and 0 guest join failures; the 30-minute row passes all
memory-law gates (2% and post-5-minute) but fails the strict wall 0-over
gates.

**Limits.** The strict shard and 30-minute coordinator 0-wall-over gates failed on host
vCPU pause bursts; short tuned 60 s runs pass. The coordinator over ticks are
also host pauses (single phase 50-120 ms with tiny work), not publish stall
backlog; the fixed publish path holds in short runs. Production client boot
is unchanged; packed production-profile shards and full production
coordinator/guest were not run. This T157 round did not run 50 x 100 = 5,000 clients; the merged T151
round 11 section 27 covers its 4-core packed 25 x 100 / 50 x 100 rungs.
Hard stalls were not rerun by T157 after the final code change.
Real-internet item 4 remains PENDING / NOT MEASURED / NOT CLAIMED in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
No version bump or publish.

Report: [`labs/reports/T157-SYN-ZPJ83_NET_SCALE_ROUND11.md`](./reports/T157-SYN-ZPJ83_NET_SCALE_ROUND11.md).
## 27. Coordinator over-tick closed on 4 cores, 50 x 100 = 5,000 clients cross-shard (scale round 11, T151-SYN-16B6T)

**The round-10 coordinator over-tick was host scheduling on 2 cores, and it
is closed by evidence on 4 cores.** The unchanged 30-minute 10 x 100 churn
soak, rerun on 4 vCPU / 15 GiB (AMD EPYC 9B14), passes the strict 0-over
coordinator gate: **coordinator 36,088 ticks p50 2.411 / p99 4.821 / max
14.176 ms, 0/36,088 over** (round 10 on 2 cores: 36,113 ticks p50 2.967 /
p99 11.127 / max 63.104 ms, **1/36,113 over**); route 35,978 ticks p50 2.413
/ p99 4.821 / max 14.176 / **0 over**. Shards 360,538 ticks p50_max 6.442 /
p99_max 9.794 / max 38.416 ms, **0/360,538 wall ticks over 50 ms** (round 10:
442/360,474, max 163.802). 1,799,925 routed / **0 dropped** / 0 publish
failures; 317,978 guest joins / **0 failures** (0.000%); roster peak 1,000;
all foreign source; 0 engine noise; guest join p50 58 / p99 151 / max 437 ms;
0 budget-deferred ticks, pending routed max 15, pending at exit 0/0; RSS
drift coordinator +1.0 / shards +9.1 / guests +21.8 / **total +31.9 MB
(+2.30%)** (all four drift checks PASS); final 1,422,184 KB (1.36 GB) /
1.422 MB per client. The same code on twice the cores cuts the worst tick
4.5x (63.104 -> 14.176 ms) and a 59 ms inter-tick host pause
(`gap_max_us=59360`) landed between ticks, not inside one, so the single
2-core over-tick was scheduler preemption, not a coordinator-loop stall. The
gate (`p99 <= 50 ms AND over == 0` on both route ticks and all ticks) is
unchanged.

**Cross-shard routing at the full 5,000-client target, packed.** 50 logical
shards x 100 = **5,000 real ENet clients at 5,000 events/s**, packed 5 shards
per Godot process (10 shard processes), each logical shard keeping the 50 ms
`shard_tick_budget.gd` including routed sends. 50 x 100 packed 60 s:
**coordinator p99 23.108 / max 36.742 ms, 0/1,297 over; shard p99 23.115 ms,
1/56,133 wall over; 0 dropped; 0 join failures; roster peak 5,000; all
foreign source; 0 engine noise; 1.55 GB total / 0.326 MB per client; drift
+1.2 MB (+0.07%)**. A 25 x 100 packed rung (2,500 clients, 0.87 GB, 0.366
MB/client) is the intermediate step. `scripts/mesh_soak_ci.sh` gains the
`RUN_SCALE50` block (default on) that runs both through the existing
`run_rung` so the same gates apply; `RUN_SCALE50=0` skips them.

**The exact 4-core limit, honestly.** 50 x 100 **unpacked** (50 shard
processes + guest) does NOT fit 4 cores: the coordinator is CPU-starved
(route-tick p99 136.617 ms, **30/327 over**, max 155.429 ms; phase publish
71,999 us vs 11,767 us packed) and the shards miss p99 (71.506 ms,
872/20,097 wall over), 3 shards left emit pending, 5.84 GB / 1.224 MB per
client. The same work packed publishes in 11.8 ms, so this is CPU
oversubscription, not a coordinator defect; unpacked 50-process fidelity
needs more than 4 cores. No mesh `.gd` code changed; the deterministic tick
budget probe still passes 9/9; no gate was weakened, skipped or re-tuned.

**Round 11 capacity table (4 cores / 15 GiB).**

| Rung | Clients | Shards/proc | Procs | Coord route p99 / over | Shard p99 / wall over | Drops | Join fail | RSS | MB/client | Verdict |
|---|---:|---:|---:|---|---|---:|---:|---:|---:|---|
| 10 x 100 soak (1800 s) | 1,000 | 1 | 10 | 4.821 ms / 0/35,978 | 9.794 ms / 0/360,538 | 0 | 0 | 1.39 GB | 1.422 | PASS |
| 25 x 100 (15 s, packed) | 2,500 | 5 | 5 | 16.030 ms / 0/299 | 14.458 ms / 0/8,781 | 0 | 0 | 0.87 GB | 0.366 | PASS |
| 50 x 100 (60 s, packed) | 5,000 | 5 | 10 | 23.402 ms / 0/1,202 | 23.115 ms / 1/56,133 | 0 | 0 | 1.55 GB | 0.326 | **PASS** |
| 50 x 100 (15 s, packed) | 5,000 | 5 | 10 | 27.105 ms / 0/299 | 23.647 ms / 4/15,737 | 0 | 0 | 1.55 GB | 0.324 | PASS |
| 50 x 100 (15 s, unpacked) | 5,000 | 1 | 50 | 136.617 ms / 30/327 | 71.506 ms / 872/20,097 | 0 | 0 | 5.84 GB | 1.224 | **FAIL** |

**CI and limits.** The CI mesh-soak job keeps `timeout-minutes: 20`; the two
new packed rungs add about 2 minutes. 50 x 100 = 5,000 clients is now run and
passes packed (10 shard processes); unpacked 50 processes does not fit 4
cores and its numbers are the honest limit. Wall ticks above 50 ms from host
pauses are reported, not hidden. Real-internet item 4 remains PENDING / NOT
MEASURED / NOT CLAIMED in
[`labs/reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./reports/T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
No version bump or publish.

Report: [`labs/reports/T151-SYN-16B6T_NET_SCALE_ROUND11.md`](./reports/T151-SYN-16B6T_NET_SCALE_ROUND11.md).
