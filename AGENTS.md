# Synmergia - Developer Notes for AI Agents

> **Purpose:** This file is a **stable reference** for AI agents
> working on Synmergia. It documents code conventions, architecture,
> and patterns that don't change frequently.
>
> **What this file is NOT:** An operational log, debugging status,
> or session history. (Session notes go in `labs/TASKS.md`.)

> **Root docs:** [README.md](./README.md) (product + architecture) ·
> [CONTRIBUTING.md](./CONTRIBUTING.md) (setup, tests, PRs) ·
> [DEVCODE.md](./DEVCODE.md) (dev environment) · [DEPLOY.md](./DEPLOY.md)
> (server) · [DEPLOY_WEB.md](./DEPLOY_WEB.md) (web) ·
> [DEPLOY-GPU.md](./DEPLOY-GPU.md) (3D pipeline) ·
> [labs/prd-db.md](./labs/prd-db.md) (storage spec) ·
> [labs/prd-ui.md](./labs/prd-ui.md) (UI tokens + theme) ·
> [srv/README.md](./srv/README.md) (sidecars + operations) ·
> [SECURITY.md](./SECURITY.md) · [CREDITS.md](./CREDITS.md) ·
> [TRADEMARK.md](./TRADEMARK.md) · [LICENSE](./LICENSE).

> **Repo skills:** the eight how-to packets (art-tooling, models, images,
> icons, skins, terrain, biome, props) live in
> [`.agents/skills/`](./.agents/skills/), which is where an agent runtime
> loads them from -- OpenHands reads `.agents/skills/<name>/SKILL.md` (older
> builds read `.openhands/skills/`). [`skills/README.md`](./skills/README.md)
> is only the index. A folder anywhere else is invisible to the loader, and a
> SYMLINK does not work either: the loader skips a skill path that resolves
> through one, so a move is `git mv` into `.agents/skills/`, never a link. A
> running conversation keeps the copy it booted with, so a new or edited skill
> reaches an agent only when a NEW conversation starts.

## Recent rounds -- moved to `labs/AGENTS_LOG.md`

This file is a stable reference. The dated round logs that used to sit at the
top (91 entries, 2026-10-28 .. 2026-11-16) now live verbatim in
[`labs/AGENTS_LOG.md`](./labs/AGENTS_LOG.md). Read it when you need the WHY
behind a subsystem; [`labs/TASKS.md`](./labs/TASKS.md) carries the current
session board.

Facts from that log that still shape every round:

- **Godot 4.7.2 is pinned.** A freshly pulled tree or a new worktree has NO
  `.godot` class cache -- run `godot --headless --path game --import` once
  BEFORE trusting a test result, or every `class_name` looks undeclared and
  a suite can exit 0 while compiling half the project.
- **One test runner:** `scripts/godot_test_runner.sh` (`-j N`, `--set NAME`,
  `--all`, `--resume`). Bare = `smoke` (<=90 s). The sets are data in
  `scripts/testsets.conf`; `scripts/test_select.sh` picks them from a diff.
- **The clipmap is the sole terrain renderer.** `LODManager` and the legacy
  `globe_terrain_streamer` are retired; the one idea that survived (Markov
  prefetch) is `PropLayer.enable_prefetch`.
- **One tier scale:** `GameTier` is the single source for skill tiers, item
  rarity, titles and achievements. `UNCOMMON` is retired.
- **Admin keys are gated:** `WardGateService` + `data/gates/` hold role 0 and
  the Skywarden token, fail-closed on every leg -- keep that gate closed.
- **A privileged power has THREE keys, and the BODY is the first one.**
  `core/admin/admin_rank.gd` is the one ladder: **Guide** (a logged-in GM-class
  body, role 0) < **GM** (+ the keyring's Skywarden in the mount ledger) <
  **Admin** (+ an OWNER-level account, `GameConfig.Security.OWNER_LEVEL`, which
  had no constant while `PermissionManager.Level.OWNER` claimed to match it).
  `AdminRank.of_player` reads the session book through `WardGateService`
  (`keys_held`), so the rung is a property of the BODY, never of a client
  claim; `AdminCommands.admit(cmd, level, rank)` is the one door law every
  command goes through, and the top rung owns the server-level acts
  (`shutdown`, `invalidate_sessions` are OWNER-level now). The keyring's
  `opens` list is WIRING, not a comment: `WardGateService.can_enter(pid,
  "admin_shell")` resolves the gate that names the door, and
  `admin_toolbar._open_dashboard` asks it before it builds the panel (the gate
  had NO caller in the game until T0G2JW, and the toolbar's `_get_admin_id`
  invented `"admin_test"` when nobody was logged in -- now it fails closed).
  A harness that drives a privileged door must seat a real keyed body
  (`GameManager.notify_player_entered_world` + the Skywarden), or the door
  refuses for having no privileged body at all. `test_admin_rank` is the gate.
- **Crowd control is flags, not labels.** A skill-authored stun/root/slow only
  works because the builders set `can_move`/`can_cast`/`can_attack`; consumers
  gate by duck-type, so a missing flag is an inert buff-bar icon. A slow is a
  negative `movement_speed_multiplier` delta from the entry's authored `value`.
- **A control is a property of the EFFECT, not of its name.** `ControlFlags`
  (`core/combat/control_flags.gd`) resolves `effect_id -> record` and reads
  `effect_type == CONTROL` / `control_type` / `is_taunt`. Do not classify an
  effect by id prefix: the prefix scan missed nine authored controls
  (`debuff_stun`, `debuff_void_snare`, `debuff_time_stop`, ...) whose names did
  not start with the magic words, so their skills never counted as carrying
  crowd control. `test_control_flags` pins both directions (no regression on
  the old names, no misses on the new ones, whole-catalog agreement).
- **One palette, and a missing key THROWS.** `UIStyles.COLORS` is the only
  palette; `TEXT_COLORS`/`TOOLTIP_COLORS`/`SKILL_COLORS` were folded into it
  (they had drifted -- `TEXT_COLORS.info` was a different blue from
  `COLORS.info`), and `RARITY_COLORS` remains only as the `GameTier.COLORS`
  alias. A Dictionary property read on a missing key is a **runtime error**,
  not a null: the skill academy read five `SKILL_COLORS.tier_*` keys that never
  existed, so every stat row threw. `test_ui_theme`'s dead-read leg now
  resolves every `UIStyles.<PALETTE>.<key>` against the dict.
- **A per-frame fade is `modulate.a`, never a theme override.** An
  `add_theme_*_override` call is a map mutation plus a theme-changed
  notification, so writing one per node per frame re-resolves that node's whole
  theme 60x a second. `DamageNumbers` did exactly that to fade alpha.
  `test_damage_numbers_fade` asserts the authored colour stays OPAQUE for the
  whole animation, which is what fails if the alpha creeps back onto
  `font_color`.
- **A focus ring steps from `gui_get_focus_owner()`.** `UIPanel._cycle_focus`
  asked for `get_node_or_null(".")`, which returns the panel itself -- never a
  ring member -- so Tab re-grabbed the first focusable child forever and the
  rest of the panel was unreachable by keyboard. `test_panel_tab_ring` walks
  the ring both ways, across the wrap, past a hidden stop and from outside.

- **A stored number reads back as a FLOAT, so `x is int` is a dead reader.**
  The KV envelope is JSON, and JSON types every number as a float: `42` written
  by `DictStore.set_value` comes back `42.0`. `CoordinatorService._load_state`
  asked `if hlc_data is int:` and never matched, so the HLC logical clock
  restarted at 0 on every boot -- a silent no-op that reads as working code.
  Read a counter with `int(x)`; `test_dict_store_load_all` leg
  `an_int_reads_back_as_a_float` pins the law for both write doors.
- **A wire is two calls: `load_prefix` to read a prefix, `save_batch` to write a
  bag.** `load_prefix` is the key list plus ONE batched read; `save_batch`
  encodes every value exactly as `set_value` does and issues ONE `set_many`.
  `set_batch` is NOT the write door -- it only stores non-empty Dictionaries and
  ERASES anything else, which is the negative control in the same test. A
  multi-key save loop is the defect: `CoordinatorService._persist_state` wrote
  five keys per event (3.92 ms) and now writes one frame (0.99 ms).
- **A Rust lane takes Python's BYTES; it does not re-implement CPython's
  `json.dumps`.** mycelium's WAL row assembler moved to Rust for the framing
  (key prefixes, the float32 copy, the header and CRC32) and left the payload
  JSON in Python: one `json.dumps` of the whole batch, then a structural scan in
  Rust cuts the array back into per-row slices, so the bytes are identical by
  construction. Re-deriving `ensure_ascii` escaping and float repr in Rust is a
  second copy of a contract that can only drift. The same shape applies here:
  a native lane may own assembly, never a second serializer.
- **A byte on the JSON wire costs 3.5 chars, and the client must decode it
  BACK.** `_serialize_payload` is `JSON.stringify`, so a tick row's two 32-byte
  hashes and its value blob were spelled as DECIMAL NUMBERS: on 7,803 B of real
  state-tree rows the paths were 152 B, the hashes 2,409 and the values 5,024.
  The round that planned to intern paths retired that plan on its own number
  (2%) and moved the byte encoding instead. `NetworkManager.encode_wire_payload`
  sends byte fields as base64 (4 chars per 3 bytes) and `decode_wire_payload`
  (at the top of `_process_reassembled_world_state`) turns them back into
  `PackedByteArray` -- which is also the fix for a silent client defect:
  `T3.apply_diff` REFUSED the JSON number arrays, so a diff that crossed the
  wire never moved the client's tree (root size 0, then a full resync). A field
  that will not decode is DROPPED and counted (`wire_rows_refused`), never
  applied; the legacy number-array form still decodes. Measured 912 B/row ->
  350 B. `test_net_aoi_scope`'s wire legs are the gate, fails-first proven.
- **A ladder must run the ROW SHAPE the codec touches, and a percentile over a
  time series is not positional.** #587's codec was proven by unit legs until
  the ladder was re-run in the production row shape (`ROW_SHAPE=tick`:
  `[path, old_hash, new_hash, value_bytes]` through `send_to_peer`, 200 B value
  blobs, one hash per row per tick). At 100 peers the codec is a THIRD on both
  rungs -- flat 4,958,446 -> 1,553,648 B/tick (94.57 -> 29.63 MB/s), AOI 25 m +
  delta 679,268 -> 226,535 (12.96 -> 4.32 MB/s), ratio 0.313 / 0.333, a property
  of the row shape rather than of the peer count. The flat door does not fit the
  budget there (p99 108 ms, 147/380 ticks over 50 ms, 26 connect failures); the
  AOI/delta door does (p99 19.77 ms, 0/501). The harness's `_pct` read the
  element at `size * fraction` of an UNSORTED series -- "the tick halfway
  through the run" -- so every p50/p99 it ever printed was a positional sample;
  it sorts a copy now, and older round files' p99s are not percentiles. A tick
  timer must also cover build + select + send: the first cut timed the send loop
  alone and read p50 0.21 ms on a saturated rung. The gate is
  `tick_bytes_encoded_avg < tick_bytes_plain_avg`, printed as
  `[nmscale] tick wire:`; with the codec stubbed it reads 1303 vs 1303 and fails
  by name. `test_net_aoi_scope`'s `_test_wire_coverage` pins the other half --
  `plain_byte_fields=13 encoded_byte_arrays=0`, every byte field of a tick in
  wire form and back as bytes after the client decode. T0G311-SYN-WZFEF.
- **A player row needs a NAMED store, and a named store needs ONE reader.**
  `DictStore.new()` with no name is the `"default"` store, which
  `BackendFactory` registers with PLAIN memory even when every named store is
  durable -- so a mailbox or a deed written through it dies with the client
  process, and a "restart" receipt that builds a second service instance in the
  SAME process proves nothing (same RAM). Mail and housing now name their stores
  (`STORE_NAME` = `"mail"` / `"housing"`, both in `DURABLE_STORES`), commit their
  whole row set in ONE `_commit()` (`save_batch`) and read it in ONE
  `_load_all()` (`get_many`), so a crash cannot split a deed from its receipt.
  `test_durable_stores` is the gate: a durable name must have a CONSUMER, and no
  file may write a named service's key prefix through the unnamed store --
  `DialogService`'s deed reader did exactly that, and the Concord Herald went
  blind to a held deed the moment housing named its store (on a memory backend
  the two names only alias by accident). A durability receipt is
  `game/tests/durable_restart.gd`: the engine runs AGAIN (`--quiet`, its answer
  written to a file, `SYN_DURABLE=1`, a per-run `SYN_SNAPSHOT_ROOT`) and the
  second process reads the row back; the same two processes on `"default"` must
  LOSE it, which is what makes the receipt non-vacuous.

- **The ratchet is a LIST, not a number: 34 files still build an unnamed store,
  and each one is filed with a reason.** Round T0G06V-SYN-2MJ1T counted every
  file that builds an unnamed `DictStore` (46 files / 129 sites) and pinned the
  count. T0G0F9-SYN-GKV0M named the twelve that own a PLAYER's row (quests,
  achievements, waypoints, skills, reputation, karma, death stats, the vendor
  once-claimed ledger, chat settings, the transfer ledger, the Chronicle, the
  sky signs), and
  `labs/tasks/reports/T0G0F9-SYN-GKV0M_UNNAMED_STORES.md` classifies the 34 that
  remain into session/scratch rows, world/frame state, and the admin/money rows
  deferred to their own round. A pin that falls without that list is a number
  nobody can act on; a row taken for a session cache is worse (see
  `player_lock_service` -- a durable lock wedges a player after a crash).
- **A store name is only durable if the BOOT does not wipe it.** Naming
  `sky_signs` exposed a second defect one layer up: `SignService._maybe_roll_day`
  treated a first boot (`_current_day == -1`) as a day flip, so it cleared and
  saved the rumor ledgers one frame after `_load_state()` had loaded them --
  a durable row that no boot could ever read. The row now carries its sky day
  (`signs:day`) and only a DIFFERENT day clears. `test_owned_rows_restart` pins
  both halves: a same-day reboot keeps an insight across two real processes, and
  a row stamped yesterday is rolled. When you name a store, read the loader's
  first-boot branch before believing the write.
- **A session row is a ROW, and a row needs an expiry rule.** `sessions` was the
  last declared durable name with no consumer: the session lived in the CACHE as
  `{account, epoch}`, so a reconnect knew WHO but not WHERE or WHEN, and the
  declared name was a promise nobody kept. `LoginService` now owns it
  (`STORE_NAME = "sessions"`, one `_store()`), one row per live session keyed
  `session:<token>` carrying `{token, account, character, shard, zone,
  minted_at, last_seen, epoch}`. `shard` is read from `ShardManager.shard_id`;
  `character`/`zone` are stamped by `mark_presence()`, whose one caller is
  `ZoneManager.player_entered_zone` (the world tells the session, never the
  reverse). **The expiry rule is one rule with two bounds:** a row is live while
  `now - last_seen <= SESSION_TTL_SEC` (24 h), `validate_session` is the
  HEARTBEAT that refreshes it, and `sweep_expired()` deletes what the rule
  refuses -- at boot, and on every mint, where it also enforces
  `MAX_SESSION_ROWS` (512) by dropping the OLDEST rows first. A registry with no
  expiry is a leak; a cap with no sweep is a table that fills with dead rows.
  Because the store can be scanned, `invalidate_all_tokens` now ERASES every row
  instead of leaving a retired one to linger until its TTL. `test_session_registry`
  is the gate (idle row refused AND deleted, cap drops the oldest, heartbeat
  moves `last_seen`); `test_durable_stores`'s `UNCONSUMED_DURABLE_PIN` is now
  EMPTY, and `sessions` joined `NAMED_SERVICES` + `STORE_PREFIX`.
- **A handoff moves OWNERSHIP; the SOCKET is what a routed event must reach.**
  The handoff law (#544) moved roster ownership and left delivery resolving to
  the new owner, so a handed-off player's events landed on a shard with no
  socket for that client: the order probe's handoff case measured **20 of 160
  events** leaving the client's shard at the seams, while the coordinator's own
  `dropped=0` stayed true and useless (it delivered to the wrong shard). The
  fix is a field split, not a new mechanism: the session row's `shard` is the
  SOCKET shard and does NOT move (the first cut moved it and re-measured the
  same 140/160), the row gains `owner`/`handed_from` via
  `LoginService.note_handoff`, and `CoordinatorService.delivery_shard_for` is
  ONE ladder for one question -- session row -> socket shard learned from the
  shard's own `roster_add` -> roster owner -- which routing uses. After it:
  160/160 and 159/159, 0 dups, 0 gaps, 0 reorder across 8 live handoffs.
  `test_session_follows_handoff` + the probe's `--require-handoff` (a case that
  cannot pass when no handoff landed) are the gates. Two seams left open and
  named: the CONNECTION still does not migrate, and with churn on a shard's
  `player_count` is a socket count while a handoff adjusts the roster count, so
  the handoff case runs `CHURN=0` until a connection handover reconciles them.

- **A durable store is `user://`, so ask WHO MAY WRITE the row, not how
  valuable it is.** `DURABLE_STORES` means "snapshot to a file the player owns"
  (IndexedDB on web, a JSON file on desktop). That is right for a row the
  player already authored -- a bag, a quest counter, an OPEN CHECKOUT, a
  completed trade, a guild's land claim -- and wrong for a row that decides
  what the player MAY do (a role, a ban, a trust score, an embargo) or that
  arbitrates money against a third party (the provider's order book): naming
  one puts the decision in the player's own file, where erasing a ban is
  editing JSON. The authority rows therefore stay UNNAMED, and that is honest
  -- an unenforceable ban reads as unenforceable, while a durable one is a
  false receipt a cheater deletes. They need `STORAGE_BACKEND=postgres`, not a
  snapshot. `test_durable_stores` leg G pins the ten authority files WITH their
  reason (`AUTHORITY_UNNAMED`), so naming one without a decision reds the gate;
  `labs/tasks/reports/T167-SYN-12TKW_ADMIN_MONEY_STORES.md` carries the table
  and the audit path for each (GameLog / the admin notification).
- **A `complete` states its AMOUNT, and the PROCESSOR owns it.** A payment
  provider's `"complete"` answer must carry `sigils` -- the figure it
  authorises -- and `PremiumShopService.poll_purchase` credits the order's
  quoted figure only when the two AGREE (`payment_provider.gd` is the contract
  file). Over, under and silent are all refused with the order LEFT OPEN, so a
  corrected report can settle it and nothing is buried or overpaid; the order
  row records what the buyer was quoted, and it is not an authority for what
  gets paid. `test_premium_amount_authority` is the gate (fails-first proven:
  disabling the check pays the quote on a 50-sigil report).
  **Round 5 (T0G06V-SYN-2MJ1T) finished the player-owned half of that list.**
  `InventoryService` and `VaultService` were the two services whose rows a
  player notices first, and both still built `DictStore.new()` -- so
  `DURABLE_STORES` carried `"inventories"`, `"vaults"` and `"equipment"` with
  no consumer at all (three of the round-4 pins). Each now declares a
  `STORE_NAME` and one `_store()`, and `"equipment"` is RETIRED rather than
  wired: equipment is a field of the inventory row, so a store of its own
  could only hold a second copy. `test_owned_rows_restart` is the two-process
  receipt (bag 4321, vault 777, read back by a second engine run; the same rows
  on `"default"` lost), and `test_durable_stores` grew the ratchet that makes
  the rest visible: 46 files still build an unnamed `DictStore`, and that
  number may fall but not grow.

## How an agent plays, in every mode (READ BEFORE SAYING "NOTHING WAS SEEN")

The door (`core/services/agent_door.gd`) is the same wire in every mode:
`/health`, `/observe`, `/act`, `/wait_for`, `/events`, `/see`, `/coord`. What
changes is only WHO TAKES THE PICTURE. Choose a mode by whether you need pixels.

| mode | what it is for | eyes | `see` answers |
|---|---|---|---|
| **headless** | fast play, world logic, CI | none | `mode: "structure"` -- a labelled tree of the same `world:`/`ui:` handles `act` takes |
| **native + renderer** | "does it LOOK right on this host" | the engine's own viewport | `mode: "image"`, `provider: "engine"`, a PNG path |
| **dev container (noVNC)** | a person clicking in a browser tab | the X display | PrintScreen writes `game/captures/screenshots/` |
| **browser / wasm** | the shipped client | in-page engine, or eyestruct from outside | `mode: "image"`, `provider: "engine"` / `"eyestruct"` / `"session"` |

**A rig walks with `walk_to` -- and that is the ONLY copy of the walk law.**
Closing a 20-50 m gap used to be the client's job: `move` holds a stick and
`look` turns, and a rig had to run the homing loop itself. The door now owns
that loop once: `act {"id": "walk_to", "value": {"npc":
"npc_banker_village", "stand": 2.5}}` (or `handle`/`at`). It aims with the
BODY's own `facing_yaw`, holds the body's own stick, and ANSWERS ON ARRIVAL --
`arrived`, `distance_m`, `stand_m` -- or by name (`stalled`, `timed out`),
inside a bounded budget. Every ending releases the stick AND restores the input
source, so a human body reads its keyboard again.

**A test PLACES a body with `go_to` -- walking is only for movement tests.**
`go_to` answers at once and takes the SAME mark vocabulary as `walk_to`
(`core/world/waypoint_marks.gd`): `at` `{x,y,z}`, `gateway` (a `waypoint_*`
gate pin), `zone`, `room` (a live room id), `waypoint` (a saved
WaypointService waypoint by name/id), `npc`, `handle` (`world:` id), or `mark`
(a name tried as gateway, zone, room, waypoint, NPC, entity). It places the
body on the mark's own ground through the spawn law, seats it upright on its
radial (`SeatLaw`), stands it in the destination zone through `ZoneManager`,
and cancels any walk or follow first. A walking/running/jumping/sliding/
following/party test still moves the body for real; every other test calls
`go_to` (or `WaypointMarks.resolve`) instead of walking the world.
`test_agent_go_to.gd` pins the mark law (zone, gateway, point, NPC, saved
waypoint and named refusals).

Walking is not a CI gate: a test places the body on the mark instead of walking
it across the world. The browser client reaches `walk_to` and `go_to` through
`SynmergiaAgent.submit`/`poll`/`drop` (or `play goto` on the rig).

**1. Headless -- fast, honest, blind.**

```bash
SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789 godot --headless --server --path game/
```

`see` answers `mode: "structure"`: up to twelve `world` and twelve `ui` entries
with the real handles, plus `world_total`/`ui_total`. That is an answer, not a
failure -- but do NOT report it as a screenshot, and do not claim anything about
how the game looks from it.

**2. Native with pixels -- one command.**

```bash
sh scripts/play_native.sh              # 800x450 on a throwaway X display
sh scripts/play_native.sh 1280 720     # bigger frames, slower
```

Then, in another shell:

```bash
curl -s http://127.0.0.1:3789/health                 # {"ok":true,"in_world":...,"frame":N}
curl -s -X POST http://127.0.0.1:3789/see            # mode "image", provider "engine", path ...
```

The PNG lands under `game/captures/agent/`. Read it with your own vision.

The script stages its own Mesa when the host has no GL, and picks the driver by
what is there: **Vulkan on lavapipe** by default, because a bare Xvfb has **no
GLX** (no `-modulepath`, no `-config`, and its module directory is a root path),
so `--rendering-driver opengl3` dies in EGL init. `RENDERER=opengl3` is for a
host whose X server does have GLX. `scripts/probe_hud_pixels.sh` is the other
receipt (fixed colour-blind frames, `+extension GLX`, opengl3) and cannot run
where GLX is missing.

**3. The dev container.** `START_MODE=dev` starts Xvfb `:99`, xfwm4, x11vnc,
noVNC on `:6080` and Godot with `LIBGL_ALWAYS_SOFTWARE=1 --rendering-driver
opengl3`. A human watches (and clicks) through noVNC; PrintScreen writes into
`game/captures/screenshots/`. Use it when a person should drive, not you.

**4. Browser / wasm -- the shipped client.**

```bash
node scripts/agent_play/play.mjs start        # boots the local web/ export
node scripts/agent_play/play.mjs look         # scene, body, target, first actions
node scripts/agent_play/play.mjs read         # the screen-reader view of the SAME tree
node scripts/agent_play/play.mjs act "Start playing"
node scripts/agent_play/play.mjs shot --out /tmp/f.png
```

`act` takes a LABEL (exact, then case-insensitive, then a unique substring; an
ambiguous label is refused, never guessed). In-page `see` returns the PNG as
`base64` (an exported build's `res://` is read-only), and a blind door falls
back to gamestruct's eyestruct adapter over a DevTools port -- `shot --cdp-port
9333` -- which stamps `provider: "eyestruct"` (or `"session"` for a host
capture). Never add a third capture path: `scripts/test_see_parity.mjs` fails a
rig that screenshots the page itself.

**What Pages serves must be IN GIT.** The site build copies `web/` into
`dist/game/` from the CHECKOUT (`vite.config.ts` `copyGodotWebToDist`), and
only `game.wasm` (over the 25 MiB per-file cap) and `game.pck` (content,
rewritten per push) are streamed from R2 by `functions/game/*.js`. So a
`.gitignore` rule over a shell file is a dead client: `web/game.js` sat in the
ignore list until 2026-12-11, `/game/game.js` answered 404 on the live site,
`index.html` found no `Engine`, and every visit said "game.js failed to load
(Engine unavailable)" while the wasm and pack returned 200. Presence, not
pixels, is the tell -- `curl -sI <site>/game/game.js` first, `observe()`
second. `python3 scripts/check_web_shell.py` is the gate: it fails when a
loaded shell file is missing or untracked, when an R2 file is tracked, or when
`game.js` does not define `window.Engine`; `web-ci.yml` runs it before export.

**The first-boot journey is the same in every mode.** `Start` -> `Create
Account` -> fill `Username`, `Password`, `Display Name`, `Email` -> **the
PRIMARY button submits** (the `RegisterButton` is a TOGGLE: it flips the form
into register mode, and its second press flips back -- pressing it twice
registers nothing) -> Lobby -> `Create` -> a species -> a class -> `Enter World`.
Wait on state, never on a clock: `wait_for {"in_world": true}` (door) or
`play wait in_world` (rig). A body that reads right has `in_world: true`, a
player id, and health/mana in `observe().player`.

**Rules that keep the evidence honest.** A rendered frame proves what is
DRAWN, not what is simulated: report pixels for looks and `observe()`/events for
state, and say which one you used. Software rendering is slow (seconds per
frame at 1280x720) -- this is a look lane, not a performance lane, so never
quote fps from it. No audio device exists in CI or the sandbox: `AudioService`
runs the dummy driver, so a sound claim needs a host with a card, and "nothing
was heard" stays true here.

**The first twenty minutes, as measured on 2026-12-09.** The journey that works
without an account: `Start playing` -> `Continue offline` -> Lobby ->
`Create New` -> `Choose Human` -> `Play Warrior` -> `Enter World`, then wait on
`{"in_world": true}`. Every `/observe` row carries `id`, `action` (the spoken
label) and `verb`; there is no `name` key, so match a label on `action` and fall
back to `id`. Five traps, each with the file that owns it:

- **The drawn window is not the canvas.** The project stretches a 1280x720
  canvas into the window, so `get_visible_rect().size` answers 1280x720 on an
  800x450 boot. A layout law that reads only the canvas puts a panel where the
  frame cannot show it (`ui/components/notification_toast.gd` takes both).
- **The content boot is slow.** Model records landed **41.9 s** after ready on
  this host, so a 6 s mount retry expired and a hero stayed a placeholder
  (`entities/player/player_base.gd`, `IDENTITY_WINDOW_S` 120).
- **A placeholder must be NAMED.** The model-hide pass finds placeholders by
  node name (`contains("placeholder")`), so an unnamed sphere buries the body
  it should hide (`scenes/worlds/globe_world.gd`,
  `core/services/agent_body_service.gd`: `BodyPlaceholder`).
- **Zone notices belong to players.** A seamless transition used to announce
  for every body, so NPCs crossing a seam spoke on the local screen
  (`core/services/zone_manager.gd`, `_announce_player_zone`).
- **A desktop run keeps a durable snapshot; a `--script` run does not.** That
  is why an offline character survives a restart now and why a test must not
  inherit one (`adapters/persistence/durable_store.gd`, `SYN_DURABLE=1|0`).

## A visual PR carries frames, and the frames are taken ONE way

A change to terrain, a landmark, a prop family or a panel is a claim about what
is DRAWN, and a diff cannot show it. So a visual PR includes two or three real
pictures, taken with the one script that owns the walk:

```bash
sh scripts/shot_scene.sh                      # every fixed spot
sh scripts/shot_scene.sh plaza capitol        # named spots only
sh scripts/shot_scene.sh --list               # the spots and their aims
OUT=~/syn_shots/my-round sh scripts/shot_scene.sh plaza
sh scripts/shot_scene.sh --probe probe_biome_hub_frames   # a probe's own frames
```

- **The frames land OUTSIDE the repo.** `$OUT` defaults to
  `~/syn_shots/<date>/<lane>`; nothing is committed, and `game/captures/` is
  gitignored anyway. Attach the PNGs to the PR description (or link the folder
  path in a comment) -- never commit them.
- **The spots are fixed so two rounds are comparable.** `plaza`, `village`,
  `capitol`, `pans`, `causeway`, `arch`, each a `WaypointMarks` mark plus a
  camera aim in the door's milliradian units (`spot_mark` / `spot_look` in the
  script). A new place to look is a new row there, not a new script.
- **The body is PLACED, never walked** (`go_to`), because a frame is not a
  movement test; `SETTLE` (12 s default) is the clipmap's stream time before the
  sample, and the capture waits out any `Loading ...` overlay first -- a frame
  of the loader is not a frame of the place.
- **The capture is the engine's** (`see`, `provider: "engine"`). Do not add a
  third path: `scripts/test_see_parity.mjs` fails a rig that screenshots the
  page itself.
- **`scripts/gl_stage.sh` is the ONE staging owner.** `play_native.sh` and
  `shot_scene.sh` both source it. It stages Mesa (lavapipe) and, on a host with
  no X server, Xvfb itself -- by apt-downloading the host's OWN suite into
  `/tmp/play-gl/root` and extracting it, which needs no dpkg lock and no root.
  Two traps it already pays for: a bare Xvfb has no GLX (so Vulkan on lavapipe
  is the default renderer), and a staged Xvfb runs `XKB_BIN_DIR + "xkbcomp"`
  from a COMPILE-TIME path, so with no `/usr/bin/xkbcomp` the keymap compile is
  a fatal startup error -- the script repoints that string in a copy of the
  binary rather than requiring root.
- **A slow verb is not a refusal.** Entering the world and `go_to` can outlive
  the door's HTTP budget (a 504 at 1 fps on lavapipe); the driver treats an
  empty answer as "unknown" and decides on STATE (`observe`), and a `see` that
  times out polls the capture dir for the PNG it still wrote.
- **Say which evidence you used.** A frame proves what is DRAWN, not what is
  simulated: pixels for looks, `observe()`/events for state. On a software
  renderer the content boot is slow, so an early frame may show a placeholder
  body -- raise `SETTLE` rather than claiming the model is missing.


## The ground seat contract: props ride the DRAWN surface, not the law

`GlobeClipmap` draws its mesh at `radius + draw_lift + ground_height(dir)`
(main world `TILE_LIFT` = 0.52 m). `PropLayer` used to seat every tree,
bush, flower and rock at `radius + ground_height(dir)`, i.e. 0.52 m UNDER
the mesh -- invisible on a trunk, decisive on a 0.55 m blade of grass, so
the ground read as bare ("I have not seen trees or rocks on the starter
plains"). The fix is a two-line contract, and it is the pattern for every
future renderer:

- The RENDERER owns `draw_lift` and pushes it: `_prop_layer.ground_lift =
  draw_lift` (`globe_clipmap.gd`).
- The PROP LAYER adds `ground_lift` at EVERY seat it computes and never
  guesses one. A renderer that does not wire it gets `0.0` (correct for a
  world whose geometry rides the base shell -- the underworld).
- Standing water above `WATER_MARGIN` refuses trunks/rocks/boulders;
  shallow-water plants stay legal.
- `test_prop_ground_agreement.gd` (in `DEFAULT_SET`) pins the clipmap's
  draw height, the prop's seat, both negative controls, and the wiring.

Two more laws learned with it:

- **Grass/tufts are one `MultiMesh` per chunk; details and trees are
  individual `MeshInstance3D` nodes (3-5 draws each).** Density of the
  unbatched families is bounded by DRAW CALLS, not triangles: on the
  wasm/SwiftShader client tripling `DETAIL_DENSITY_KM2` took a frame from
  ~1 s to >10 s, while tripling the batched grass was free. Raise grass
  density freely; raise detail/tree density only behind a batch.
- **A draw-call receipt is only comparable at an IDENTICAL node count.** Chunk
  streaming moves the bill more than most optimisations do: four runs of the same
  journey gave base 2534 / cull 2000 / base 2013 / cull 2015 draws, and the 2534
  was one extra chunk having streamed, not the change under test. Pin the sample
  moment AND report `nodes` beside `draw_calls` -- two runs with the same node
  count differ only by the change, and the first version of this round claimed a
  -20% win that was pure variance. A null at one camera state is also a receipt:
  the unbatched-dress cull changes nothing at the spawn moment (the camera looks
  down at nearby ground) and -18% once the world settles.
- **An unbatched prop family is bounded by DRAW CALLS, and `visibility_range_end`
  is the free bound.** The globe carries 5,191 individual `MeshInstance3D` nodes
  beside 187 MultiMesh batches (39,368 instances, 510 materials), so
  detail/stone/tree/deep each carry a per-family reach (`DETAIL_CULL_M` 120,
  `STONE_CULL_M` 260, `TREE_CULL_M` 320, `DEEP_CULL_M` 200) stamped by
  `PropLayer._cull_since` on what a builder just added. END-only: Godot measures
  the range from the CAMERA, so a `visibility_range_begin` would hide a prop you
  are standing next to. A `MultiMeshInstance3D` is never stamped -- one draw
  already covers every instance. `test_prop_view_cull` is the gate.
- **The grass carpet is a viewer-centred async band** (`GRASS_NEAR_M` =
  260 m against the ~220 m nearest-chunk-centre distance at depth 6;
  `GRASS_KEEP_M` = 320). A narrower band silently excludes the chunk the
  viewer stands in -- the carpet vanished at spawn when it was 150 m.
- **`look` on a body must go through the body's own look law.** The globe
  body re-derives its pivot basis from `look_yaw`/`look_pitch` every
  physics frame, so `AgentDriver._orbit_body` calls `orbit_camera()` first
  (touch-HUD path), then the camera's `orbit()`, then a raw pivot turn. The
  old synthetic mouse-motion path was a silent no-op: an agent could move
  but never turn.
- **A camera seat is a property of the STATE, and it is rewritten every
  frame.** `GlobeWorldPlayer._place_camera_pivot` asks
  `camera_seat_for_state()` -- mounted > gliding > walking -- instead of a
  branch moving the seat once. Two defects were both one-way state: the
  glide branch of the tick RETURNS before the tick's own camera pass (so
  the pivot kept whatever frame it had when the wing opened -- the look
  orbit froze mid-air and no seat law could reach a gliding body), and the
  mount branch never put the walk seat back (a dismounted rider kept the
  beast's framing for good). A seat law that only ever applies is half a
  law; write the state selector and let the tick re-seat. Only a camera the
  rig BUILT is re-seated (`rig_seat`, stamped on the first frame it sits on
  the walk seat) -- a world scene that places its own camera keeps it.
- **A worn visual's size is a CAMERA input, not just a model fact.** A sewn
  glider spans 6.2-7.0 m and rides at the crown (2.32 m), so the walk seat
  (0, 2.2, 4.5) put the eye INSIDE the wing plane: the span round's own
  receipt showed sailcloth edge to edge with the horizon behind it. The
  glide seat is `(0, 3.9, 9.5)`; `test_hero_framing` asserts it clears the
  worn wing's MEASURED top (1.30 m on a stand-in body), not a constant.
- **A source-scanning gate must anchor on its own marker.** `probe_riding`
  located the tick's saddle gate with `gp_src.find("if is_mounted():")` --
  the FIRST match in the file. A new `camera_seat_for_state()` asking the
  same question 900 lines earlier moved the window off the tick, and a
  correct change went red. It anchors on the gate's own
  `# THE MOUNTED FRAME INTEGRATES` comment now, with the tab-exact
  assertions unchanged and the negative control re-proven. A generic
  literal is not an anchor; the marker you wrote for the gate is.

**A day-granular salt is pinned by any receipt that grades it.** `PropStream`
salts its decorative families (grass, tufts, trees, stones) with the UTC day
number (`_decor_salt`), so an unpinned count flips red at midnight on a date
nobody touched: on 2027-01-01 `test_meadow_rocks_t146` (the spawn-lake kelp
rolled 0) and `probe_scatter_ground_law` went red with no code change at all.
A receipt that grades a salted family calls `layer.pin_decor_salt()` after
`configure()` -- the ONE owner of the pin (`PropStream.pin_decor_salt`); the
anchored detail kinds derive from the world seed and need no pin. Swept the
other 49 layer-building and world-look files under `SYN_DECOR_SALT=0` and `=1`
(a temporary seam in `PropStream.configure`, since removed): every verdict was
identical, so those two were the only offenders.

## The game OS: services + schemas, canonicalized (READ THIS BEFORE A SYSTEM)

Synmergia is not a pile of single-purpose static systems. It is a **game OS**:
a fluid lattice of **services** (`game/core/services/*.gd`, autoloaded) that
read **canonical definitions** (schemas in `game/core/schemas/*.gd`, data in
`game/data/**/*.tres`). The substrate is extractable -- the reusable frame is
the point, not a byproduct (see `labs/world-building-arch.md`).

Five laws. They are how we keep the OS fluid instead of accruing copies.

1. **Define from schema + data, not from code.** A new system's shape belongs
   in a `core/schemas/*.gd` `@export` surface and its values in a `.tres`. A
   service *consumes* a definition; it does not hardcode one. If you are
   writing a `match`/`if` ladder of literal values, that ladder is a schema
   asking to exist. `labs/data-authoring-baseline.md` is the authoring
   contract; `test_data_naming_lint.gd` is the gate.
2. **One source per concept -- canonicalize, never re-inline.** The recurring
   bug in this repo is a second copy of a thing that already had a home:
   `GameTier` (five rungs) re-inlined as a local dict; a stat key spelled by
   hand instead of `StatId`; `crit_chance` hand-copied in five spawn paths and
   dropped in three. When you need a value another system already owns, READ
   it (`GameTier.color(name)`, `StatId.is_valid(key)`,
   `EnemyData.apply_stats_to(...)`). If no single owner exists yet, make one --
   do not add a second copy.
3. **Services are shared, not per-site.** A behavior every caller needs (stat
   seeding, hit resolution, crit, cooldowns) is one service/helper the callers
   route through. Copy-paste-per-callsite is how the crit bug happened: five
   pipelines each remembered the primaries and three forgot the crit identity.
   When a second caller wants the same logic, extract the helper; the second
   call site is the signal, not the exception.
4. **Players, enemies, agents, NPCs are the same bodies.** An enemy uses
   skills, crit, and cooldowns through the SAME `CombatComponent` / hit table /
   `StatId` math a player does -- enemies are not a parallel implementation.
   Author a behavior once, on the shared body, and every actor gets it. This is
   the reuse rule (3) applied to actors.
5. **Bands and tiers are the FIVE rungs, always.** common / rare / epic /
   legendary / mythic, from `GameTier`. A local 4-rung ladder or a private
   palette is drift, and `test_skill_tier_parity.gd` exists to fail it.

### The core / data boundary

`game/core/` owns **how**: schemas (`@export` shape + validation), services,
loaders, algorithms, lifecycle. `game/data/` owns **what**: `.tres` values,
ids, prices, stat lines, spawn tables, clip maps, asset paths, catalogs, and
the model/art/brand/texture/shader assets themselves.

The `@export` surface stays in core; the record that fills it moves to
`game/data`. A service resolves the record through `DataService`; it does not
keep a literal copy. If a designer can change the value without changing
behavior, it is data. `game/assets/` and `game/models/` are retired.

Every runtime model has a `ModelData` record under `game/data/models/`. Actors
carry `model_id`; `DataService.get_model(model_id)` resolves `asset_path`,
scale, and clips. No actor carries a GLB path. The record and registry law is
`labs/prd-models.md`.

### The current use case: classes within species

Species are **bodies** (`core/schemas/species.gd`: stat deltas, relations,
hitbox fairness law). Classes are the **verbs** layered on a body
(`core/schemas/character_class.gd`: role, focal stats, resource type,
`starting_skills`). A playable identity is a **species x class** pair, and the
18 classes are distributed across the 3 species -- there is no separate
"species skill system"; species-skill work is the class layer that already
exists, authored per species.

- **Identity verbs are canonical and shared.** A class's FIRST
  `starting_skills` entry carries its family identity verb, read off `role`
  (TANK=control, BENDER=teleport, HEALER=heal, DD/MAGE/ROGUE=damage). The verb
  is a property of the LANE, so it is authored once and shared by every class
  in that lane -- not re-invented per class. Enforced by
  `test_data_naming_lint.gd` (see "The starter law").
- **The class field surface is the contract.** `crit_chance_bonus`,
  `crit_damage_bonus`, `attack_speed_bonus`, `focal_stat_1/2`,
  `resource_type`, `base_stats`/`stat_growth` are all DATA. A class's identity
  (a ranger crits harder, a rogue is faster) is authored in the `.tres`, not
  special-cased in a service. Prefer adding a field + data over a code branch.
- **Crit is one system on three AXES, and every class carries it.**
  `StatId.crit_axis_for` picks the axis off the skill: a magical skill crits off
  INT, a heal off WIS, anything else off agility. One formula
  (`StatId.crit_chance_on_axis`: base + axis_value * rate + the `crit_chance`
  delta) serves all three, so a mage/healer crit and a rogue crit are the same
  shape with a different per-point rate. Every playable class authors a positive
  `crit_chance_bonus` AND `crit_damage_bonus` in its `.tres` (TANK/DD/MAGE/
  ROGUE/BENDER/HEALER each a lane value); the ranger trio is the highest. A
  class left at the `0.0` default is a bug -- `test_crit_system` section 8 fails
  on it. Enforced by `test_crit_system.gd`.
- **When you extend this layer:** put the shape in the schema, the values in
  the `.tres`, the behavior in one shared service, and the vocabulary in
  `StatId` / `GameTier`. Then add the test that asserts it on the SPAWNED/
  built body, not just on the template (see the enemy-seeder note below).

## The in-game UI: one theme, one scale (READ BEFORE ANY PANEL)

The UI had a style guide (`ui/components/ui_styles.gd`) and no enforcement:
331 `Color()` literals, 68 `StyleBoxFlat.new()` sites, six corner radii,
205 `Button.new()` of which 35 styled themselves, and no `gui/theme` in
`project.godot` -- so every unstyled Control rendered in Godot's stock theme
next to a styled one. The audit and the migration ladder live in
[`labs/prd-ui.md`](./labs/prd-ui.md).

- **The enforcement point is a `Theme` on the `Window`.** `UITheme` (in
  `core/ui/ui_theme.gd`) builds it from `UIThemeData` (in
  `data/balance/ui_theme.tres`); `UITheme.apply_root(get_tree().root)` runs
  once from the HUD and the main menu. A Control that styles nothing inherits
  the type scale, the spacing, the radii and the button states.
- **Tokens are data.** Six type rungs (10/12/14/16/18/24), five spaces,
  three radii, three durations. `validate()` refuses a scale that does not
  climb. Retune the interface by editing the `.tres`, not by editing panels.
- **One vocabulary.** Buttons: default, `PrimaryButton`, `DangerButton`,
  `GhostButton`, `TabButton`. Panels: default, `CardPanel`. Labels: default,
  `CaptionLabel`, `TitleLabel`, `DisplayLabel`, `MutedLabel`. A new visual
  kind is a new variation in `UITheme`, not a private stylebox in a panel.
- **`UIStyles` keeps the palette and the factories.** The theme reads
  `UIStyles.COLORS`; do not introduce a second palette to "fix" a colour.
- **The player's settings are honoured, not just the OS.** `reduce_motion`
  was written by the settings panel and read by nobody;
  `is_reduce_motion_enabled()` now consults the account setting, and
  `create_accessible_tween` finishes on the first frame instead of calling
  `set_parallel(true)` (which skips nothing). Same defect class as
  `ui_text_scale`.
- **Theme lookup is only resolved once the tree enters.** A test that asserts
  inheritance must `await process_frame` first; in `_init()` every Control
  reads the engine default and the leg passes for the wrong reason.
- **Gate:** `test_ui_theme` (in DEFAULT_SET) asserts the tokens, the states,
  the variations, bare-Control inheritance and the reduce-motion toggle.
- **There is no hand-built button factory any more.** `create_button_style` /
  `apply_button_styles` / `_make_button_stylebox` were deleted once their last
  caller moved to a variation: keeping them meant a future caller could bypass
  the theme. `apply_cta_button` sets the `PrimaryButton` variation instead of
  building a private green stylebox; a tab stop is `TabButton` +
  `toggle_mode`, never a per-tab `normal` override.
  `UIStyles.ensure_theme(ctrl)` attaches the theme to whatever window a screen
  lands in, so login/lobby/character-select look finished without the HUD.
- **Six type rungs, and nothing else.** `caption/small/body/label/title/display`
  live in `data/balance/ui_theme.tres`; read one with `UIStyles.font_rung(step)`
  and snap an arbitrary size with `UIStyles.snap_font(px)` (ties climb, so
  snapping never shrinks text). A `font_size` literal that is not a rung fails
  `test_ui_type_scale`. The only exception is the main-menu wordmark, allowlisted
  by node path in that test. `UIStyles._tokens()` caches ONLY a real record: an
  autoload that builds UI in `_ready` runs before DataService reads
  `data/balance/`, and caching the defaults there would make the .tres inert.
- **Five spacing steps, and nothing else.** `xs/sm/md/lg/xl` (4/8/12/16/24)
  live in the same record; read one with `UIStyles.space(step)` and snap an
  arbitrary gap with `UIStyles.snap_space(px)` (ties climb, mirroring
  `snap_font`). A literal in `add_theme_constant_override("separation", N)` or
  a `margin_*` override that is not a rung fails `test_ui_theme`. `0` and
  `custom_minimum_size` are not gaps and are not gated.
- **One tab row.** `UIStyles.create_tab_row(tabs, on_select)` builds the bar:
  `TabButton` stops (the variation paints off/on -- a panel never adds
  `font_color`), one `ButtonGroup` so two tabs can never be lit, the first tab
  on, and `on_select` bound to each tab's id. `create_tab_button` is the single
  stop. A private `func ...tab_button(...)` outside `ui_styles.gd` fails
  `test_ui_buttons`; a per-channel palette (chat) is the documented exception.
- **One box per panel.** A `UIPanel` subclass builds into `Panel/Main` -- the
  same VBox the standard header pass fills. `add_content_to_panel(panel)` and
  `get_content()` return that box; they used to add a sibling `Content` VBox,
  which split the header from the body. `test_ui_theme` asserts it.
- **One veil, one alpha.** The black rectangle a modal puts between the world
  and itself reads `UIStyles.scrim()` -- authored once as
  `UIThemeData.scrim_alpha` (0.6). A site that wants a softer one passes a
  weight (`UIStyles.scrim(0.5)`, a bar's trough); a site that wants a darker
  one gets high contrast, which multiplies by `SCRIM_HIGH_CONTRAST_GAIN` (1.5,
  landing on the 0.9 the retired high-contrast palette entry held). Do NOT add
  a `background_overlay` palette colour back: that entry existed twice (0.7 and
  0.9) with no readers. A `Color(0, 0, 0, 0.x)` literal in `game/ui` fails
  `test_ui_theme` unless the line is a text outline.
- **`is_high_contrast_enabled()` reads the account setting.** It read only the
  OS feature, so the settings toggle was a dead write -- the same defect
  `is_reduce_motion_enabled()` had. Any new settings toggle needs its reader
  wired in the same change.
- **A panel is three one-liners, and `_setup_header` finally runs.** The box is
  `UIStyles.create_panel_style(bg, border, w, radius_step, pad_step)` -- radius
  and padding are RUNGS, and padding defaults to `lg` (16) so content is never
  flush against the border. The heading is the `TitleLabel` variation via
  `UIStyles.apply_panel_title` (it owns the size and the accent; a panel that
  paints its own title is a second source). The row is
  `UIPanel.create_header_row(title)`, which also writes `_panel_title` so the
  a11y label matches. `_setup_header()` is now called by `UIPanel._ready`
  BEFORE the standard pass; it previously had no caller, so eleven panels'
  authored titles never rendered and the node-name fallback showed instead.
  `test_ui_theme` fails a hand-built `Header` HBoxContainer in a UIPanel
  subclass.
- **A button is a variation, or a chip -- never a private stylebox.** Five
  kinds cover the semantics (default / `PrimaryButton` / `DangerButton` /
  `GhostButton` / `TabButton`); a control drawn ON the 3D world (minimap
  toggle, menu-bar stop, tooltip action, context row) is a chip:
  `UIStyles.apply_overlay_button(btn, accent, border_width, radius_step,
  pad_step)`. The chip's translucency is authored once as
  `UIThemeData.overlay_alpha` (0.9) and its pressed state fills with the
  accent, so a toggle reads ON without a second stylebox. `test_ui_buttons`
  fails an `add_theme_stylebox_override("normal"/"hover"/"pressed")` in `ui/`
  that does not pass a factory, and fails a `theme_type_variation` the theme
  does not register (a typo there is silent -- the Control keeps the default
  look). `virtual_joystick`'s circular drag handles are the one exemption,
  marked `# ui-button-exempt: <reason>`. High contrast is a PALETTE: re-run
  the factory with `high_contrast = true`, never rebuild the styleboxes.
- **A shop says the PRICE, even when it refuses.** The vendor's info line used
  to swap the price for the till's refusal ("requires level 7"), so a level-1
  hero could read no price anywhere in the shop. The price and the total now
  own the info line and the refusal follows on its own caption line
  (`RefusalLabel`), one line each and ellipsised, so a sentence can never push
  a price off the board. And a trade's CEILING is one STACK: the stepper's
  maximum is `min(shelf stock, ware stack_size)` (`ShopUI.trade_ceiling`),
  because an unlimited vendor stocks 9999 -- a number no hand reaches and no
  stack holds. `test_shop_pane` legs I/J gate both.
- **Every box comes from `ui_styles.gd`.** No `StyleBoxFlat.new()` exists in
  `ui/` outside that file -- a panel is `create_panel_style`, a dot / tinted
  row / bar trough drawn as a Panel is `create_solid_style`, and radius takes a
  rung or one of two SHAPES: `"none"` (0 px, a slot) and `"round"` (999 px, a
  circle). A bar is not a box at all: the theme styles `ProgressBar`
  background + fill, and `UIStyles.apply_bar_styles(bar, fill_colour)` states
  only what the bar MEANS -- eleven of the fifteen HUD bars had no style and
  inherited Godot's stock grey/blue before that. `test_ui_buttons` fails a
  hand-built box anywhere under `ui/`.
- **A wait says what it is waiting for, in the place the user is looking.**
  Three doors: the screen is changing -> the full-screen `LoadingUI` overlay
  (threaded load, real progress, 700 ms minimum so it reads as intentional);
  the screen is NOT changing (a login, a save) -> `UIStyles.set_busy(button,
  true, "Signing in...")`, which disables the button so a second click cannot
  start the work twice; a panel filling in -> a status line. `LoadingUI`'s
  ERROR state is reachable only through `show_error(message, retry)` and every
  load failure in `GameManager` goes through `_direct_change_or_fail`, so a
  failed transition says so and offers "Try again" instead of falling back to
  the old screen silently. Two traps: a SYNCHRONOUS call that blocks (login is
  PBKDF2 + a rollup rebuild) must `await get_tree().process_frame` after
  setting the busy label or the label never paints; and a LOOPING animation
  (the spinner) cannot be "skipped" under reduce motion -- it must never
  start. `test_ui_loading` gates all of it.
- **Motion has a helper and three exemptions.** `UIStyles.create_accessible_tween`
  collapses a one-shot animation under the player's reduce-motion setting. It is
  the WRONG tool for a looping pulse (speeding it up only spins it -- gate the
  loop with `is_reduce_motion_enabled()` instead), for a dwell (a toast's hold is
  reading time, so collapse only the fade via `get_animation_duration()`), and
  for a timer/readout. A raw `create_tween()` in `game/ui` needs a
  `# ui-motion-exempt: <reason>` marker on its line or the two above it;
  `test_ui_motion` fails an unmarked one.
- **Chat is a bottom-left DOCK, collapsed by default.** The panel used to be a
  400x290 block at z 300 that covered the HUD. It is now one 28 px bar at the
  bottom-left (`Chat | <latest message>`, `Chat (N)` while unread) that expands
  on Enter/click and folds on Escape, a sent line, or a second click. Keep it in
  the MenuManager z-stack law (HUD 100 < chat 300 < menus 350 < panels 500).
  `test_chat_dock` is the gate.

- **The a11y surface walk prunes; the prunes must stay exact.** The walk behind
  `A11yService.surface_rows()` never descends into a subtree that holds no
  `Control`, `CanvasLayer` or `PopupMenu` (`_ui_bearing`, marked as UI enters
  the tree; the ancestor walk runs to the ROOT -- stopping at the first marked
  ancestor looks free and loses the new host of a reparented control) and never
  into a hidden `Control` or `CanvasLayer` (every descendant is already
  invisible, so nothing under it could be a row). Both are exact, not
  heuristics: a live globe went 6.6 ms -> 54 us per `observe()`, which an
  in-page `wait_for` calls every 25 ms. Any future prune must be provable the
  same way -- a cheap heuristic here silently drops rows a screen reader
  needed. `test_a11y_surface_rows` is the gate.

- **A synthesized click hit-tests at its POINT, not at the pointer.** The guard
  in `A11yService._synthesize_click` reads `gui_get_hovered_control()`, which is
  the control under the human's mouse. Pushing the press at the target's centre
  without moving the hover first refused every target but the one the pointer
  happened to sit on (round 111: the vendor's first cell selected and the rest
  did nothing). The click now pushes an `InputEventMouseMotion` at the point
  first -- what a real pointer does before it clicks -- so the guard still
  refuses a click an overlay would eat, and no longer refuses a click that is
  merely elsewhere on the screen. `test_a11y_click_point` is the gate, and it
  pins both halves: the far cell's handler runs, the overlay still swallows.

- **A pane's seat has TWO producers: the window's size and the Interface Scale.**
  `content_scale_factor` changes the canvas without changing the window's pixel
  size, so `root.size_changed` never fires for a zoom. `GraphicsService` emits
  `canvas_scale_applied(scale)` from the one place that applies it, and `UIPanel`
  queues the same deferred re-seat for both causes (`_queue_reseat`). A new cause
  of a new box must join that path, not add a second one. `test_panel_reseat` is
  the gate: one resize leg and one zoom leg, each asserting the seat the NEW
  canvas asks for.

- **A saved choice is a PALETTE KEY, and it is saved TWICE.** The player's title
  colour was a pane-local `Color` seeded from a private table of eight literals:
  it repainted one pane, a reopen read the seed again, and no colour ever
  reached the world. A choice is now a key into `UIStyles.COLORS` stored by the
  service that owns it (`TitleService.title_color_key`), read through ONE
  function (`UIStyles.title_color(key)`, which falls back on an unknown key
  because a missing palette key is a runtime error). Saving it means two things,
  and a change must do both: put it in the record (`set_` + `_persist_`) AND
  write through a NAMED store listed in `BackendFactory.DURABLE_STORES` -- the
  unnamed `"default"` store is plain memory on a memory backend, so a correct
  save still died with the process, which is what a restart measured. The row
  also leads with a DEFAULT stop (`""`), because a choice with no way back is a
  trap. `test_title_color_law` is the gate.

- **A damage school's ink is a PALETTE entry, resolved through ONE reader.**
  `DamageNumbers` carried a private four-key table of raw `Color()` literals, so
  fire, frost, lightning, poison, arcane, holy and shadow all drew the physical
  red -- a fireball was indistinguishable from a sword. `UIStyles.school_color
  (school)` is the only reader: it resolves the authored spelling through
  `StatId.canonical_school` (so `magic` is magical), then `SCHOOL_COLOR_KEYS`,
  then falls back to the muted `text_secondary` -- NOT to a school's red, because
  an unknown school must not claim a school it is not. The key map covers the
  nine canonical schools plus every extra spelling the content authors (`true`,
  `nature`, `reflected`); `test_damage_school_ink` scans `res://data` for both
  `school =` and `damage_type =` so a new spelling in a `.tres` fails the gate
  instead of drawing an unknown ink. A hit with no authored school is physical.

- **A dead predicate is DELETED, and a law has ONE owner.**
  `CharacterClass.can_equip_item()` had no caller AND compared `equip_slot` (an
  int enum) to the slot NAME strings, so every branch fell through and it
  answered `true` for everything -- a second copy of the wear law that could only
  ever lie. The wear law is `Item.wear_refusal(body)`; the class declares no
  equip predicate, and `test_gear_equip_path` fails if one grows back. Same test
  for a helper: no caller plus no truth is a deletion, not a TODO.
- **A door that REFUSES leaves ONE receipt an admin can see, addressed to the
  admins.** `SecurityService._receipt_refusal` writes `GameLog.warn("ADMIN: ")`
  AND one `ADMIN_ALERT` per admin (`PermissionManager.is_admin` over the live
  player list). Never `notify(..., recipient "")`: that is
  `AlertScope.server_wide()`, i.e. EVERY player, and a security refusal must
  not tell a cheater (or anyone else) that they were caught.
  `test_security_check_polarity` L2b asserts the receipt reaches the admin and
  names the player and the item.

- **A check that FIRES is the violation, and a check that CANNOT RUN says so.**
  `SecurityService` registered four check rules as `TOP_WINS, default_allow =
  false` while every door read `if result.allow == true: report a violation`.
  Both halves were inverted, and `RulesEngine.evaluate` answers `allow: false`
  for an UNKNOWN action too, so a door could not tell "denied" from "there is
  no rule": `check_item_duplication` answered "clean" for every input, on the
  item-pickup path of every body (`InventoryComponent.add_item`), while the
  AutoResponse handler for `item_duplication` waited for a finding that could
  never come. The law is a three-state verdict --
  `{violation, evaluated, code}` with `cheat` / `clean` / `not_applicable` /
  `exempt` / `unevaluated` -- and a rule that MEASURES is `PREDICATE_GATED`
  with the arithmetic in the predicate and `default_allow = true` (a fired
  check denies the rule). The same defect in the opposite direction was
  `permission_check` (BOTTOM_WINS, `default_allow = true`, no predicate): it
  answered "yes" for every pair, so `can_admin(0)` was true -- an escalation
  door waiting for its first caller. Wire a threshold-reader to its real door
  (the rate check reads `GameConfig.Security.MAX_ITEMS_PER_MINUTE`, the
  permission rule the two levels in the context) and read who may bypass from
  the ONE exemption list (`AntiCheatService.is_exempt`), never a second one:
  a GM's admin catalog adds through `add_item`, so a rate check without the
  exemption refuses an admin at work. `test_security_check_polarity` is the
  gate (9 legs: the bound, the live door, the blind check, the deleted doors,
  the permission polarity, the exemption).
  Three doors were DELETED rather than wired, because each was a second copy
  of a live law or had no door to read it: `check_movement_speed` duplicates
  `AntiCheatService.validate_movement` (streaks, launch/dive tickets, sea
  current), `check_teleport` and `check_input_anomaly` have no caller and no
  exemption surface (fast travel, respawn, `go_to` and the zone/dungeon seat
  doors move a body by design, so a naive distance check would flag honest
  travel). The thresholds they read stay authored in `GameConfig.Security` as
  reserved doors, and the test fails if either door grows back unwired.

- **An offering record is worth the door behind it.** Four
  `data/npc_offerings` records named an id that nothing opened: a second General
  Store no NPC referenced (the level gate graded the dead copy), two bench
  services with no `CraftingService` leg and no host NPC, and a dialogue wrapper
  whose id the elder inlines. The rule: a service offering must reach a door that
  reads the record's OWN fields -- the bench now opens at the record's
  `service_params.station` instead of station 0, where a forge recipe never
  lists. `test_offering_doors` opens each record through its real door. And a
  `.tres` change moves the generated `src/data/godot_data.json` with it
  (`npx tsx scripts/sync_godot_data.ts`), or the web mirror keeps a record the
  game deleted.

- **A CanvasLayer Control draws in CANVAS space; a camera unprojects in
  VIEWPORT space -- and a frame is WINDOW pixels.** The project stretches a
  1280x720 canvas into the window, so at an 800x450 glass the capture is 800x450
  pixels while every rect a leg authors is in canvas units. `probe_hud_pixels`
  measured a band around a body at canvas (640, 206) at frame pixel (640, 206),
  read 0 ink for a float that had really drawn, and looked like a drawing bug.
  The fix is in the MEASUREMENT: `_shot` scales the copy the legs grade back to
  the canvas (NEAREST, because the ink legs compare a glyph core with an
  authored colour) and leaves the saved PNG at the frame's own size, because
  the PNG is the receipt. Any future pixel gate that samples a rect has to say
  which space that rect is in.

- **A body derives its own up from its SEAT, and a receipt is staged where a
  PLAYER stands.** Two orientation bugs in the same round had one shape: a law
  applied at placement instead of on the body. `GlobeWorld._align_radial` wrote
  a LOCAL basis, so the nine capitol NPCs reparented under
  `capitol_monolith` (whose own node basis is a tangent frame) composed the
  monolith's rotation and stood **87.1-87.3 deg off their own radial** while the
  eight village bodies measured 0.0 deg; `NPCEntity` now stands each body on its
  own radial on its first physics frame (`stand_on_radial`), the same one-frame
  stand `Enemy._stand_at_rest` does, so parenting cannot tilt a body.
  Round 119 found the LAST body with no up of its own: the HERO's, measured
  **88.2 deg off its radial** at a boot seat, because the globe player set
  `up_direction` to the radial and never a basis -- a body lying on its side
  under a level camera, which reads as an NPC on the ground in every frame. The
  basis math is now one owner, `SeatLaw.stand` / `SeatLaw.tilt_deg`
  (`core/world/seat_law.gd`): `NPCEntity.stand_on_radial` and
  `GlobePlayer._physics_process` both call it, and `test_body_seat_law`
  measures the hero at 0.00 deg (its negative control at 88.2).
  The other shape: the round-117 receipt frames showed the training dummy on its
  side, and the DUMMY WAS FINE -- `probe_hud_pixels` spawned it at the WORLD
  ORIGIN, ~28 m under the spawn plaza, then moved the camera onto a dummy that
  has no look law. A pixel receipt must be staged on the ground a player walks,
  from a camera at a player's eye, or it proves a view nobody plays; the probe
  now seats the body 3.5 m in front of the DRAWING camera (not the body's own
  -Z, which is not the camera's forward once the pivot carries an orbit yaw) and
  leg 5.3e fails unless the body is 0.2-4 m above and 2-12 m from that camera.
  Round 120 added the CAMERA half of the same law. The round-119 proof frames
  were shot by a throwaway probe camera, and they read as "the whole world is on
  its side": a camera a probe builds has no level law, so its roll is free. The
  player's camera is the pivot (`Basis(east, up, -north)`, yawed around `up`,
  pitched around its own x -- it cannot roll), measured at **0.000 deg** at rest,
  after a 90 deg yaw and after a 34.4 deg pitch. A frame is a receipt only of the
  camera it was shot from: photograph through
  `get_viewport().get_camera_3d()` (the body's own pivot camera), never a camera
  the receipt adds. `test_world_orientation` is the gate: camera roll in three
  orbit states, the hero and its model, all 17 live NPCs, the wildlife and the
  drawn props, each against its own radial, with a 90 deg negative control.
  A small-globe boot (100 m) is a fine stage for the HERO but NOT for content
  bodies: the town roster is authored in metres on the 20 km sphere, so on a
  100 m globe it lands ~600 m out and measures 82-140 deg off a radial it does
  not stand on. Stage a body where the world really seats it.
  Round 125 RETIRED THE BENCH: `data/worlds/world_bench.tres` (a DEV_ONLY 100 m
  record) was a probe stage, not a world, and it is deleted. A 100 m stage is a
  FIXTURE a test authors for itself (`test_village_frames` installs its own
  paving; `test_keyboard_loop` boots the unnamed natural shell), and content
  probes boot the SHIPPED record (`probe_starter_village` -> `world_main` at
  20 km, 82 checks, the capitol quarters really build). Two laws came with it:
  **a global position is not a radius at planet scale** -- the floating origin
  translates `world_root`, so measure from `planet_center`
  (`house.global_position - pc`), which the bench probe only got away with
  because the 100 m shift was zero; and **a leaf's declaration moves with its
  record** -- the bench left `gen-relations.mjs`, `relations.json`,
  `leaf_manifest.json` and the `godot_data.json` mirror, and the codex counts
  (records 1731, edges 7165, orphans/leaves 107) with their shas were re-pinned
  in the same change.
  Round 120 also settled WHERE a planet frame comes from: presence, never value.
  The old laws treated `planet_center == Vector3.ZERO` as "no planet frame", so
  on a globe whose centre IS the origin (the 1200 m moon, the 100 m bench) every
  wildlife body stood on world +Y and lay down.   `SeatLaw.planet_owner` answers
  the frame in ONE order -- the nearest ANCESTOR declaring `planet_center` (the
  world owns the frame), then a copy the body carries itself, then the session's
  local body -- and `SeatLaw.planet_up` is the ONE up every body reads. Round 121
  finished that fold: `NPCEntity.surface_up` was a full SECOND copy of the rule
  (read through the local player) and it still treated a zero centre as "no
  frame"; `GlobeWorldPlayer.planet_up` read its own centre too. Both call the law
  now, and `test_moon_seat` proves it on the zero-centre globe: the 1200 m moon,
  centre `(0,0,0)`, three real wildlife templates seated on its equator stand
  **0.00 deg** off their radial with a **90.0 deg** negative control. The hero's pivot has one builder too
  (`_place_camera_pivot`), called by the spherical AND the planar branch: the
  planar branch used to return before the stand and the pivot rebuild, so a room
  kept the globe seat's tilt. Round 122 added the OTHER half of the same law: a
  PLANAR room has no planet frame at all. `Entity.planar_seat` is the one
  declaration (set by `SpawnService._declare_room_frame` -- which asks
  `ZoneManager.is_room_zone` and calls `ZoneManager.declare_room_frame`, ONE
  owner for both the spawn door and the seat door -- and by `ArenaInstance`'s
  own root), and `SeatLaw.planet_owner` stops its ancestor walk there. The defect it fixes was
  measured: the spawn doors parent under `current_scene`, so a dungeon boss
  hosted in the globe scene inherited the globe's radial and stood **90.0 deg**
  off its own room floor; with the declaration it stands **0.00 deg**, and the
  same body WITHOUT it still measures **90.0 deg** (fails-first). The family
  gates are `test_underworld_seat` (wildlife off the pole, **0.00 deg**, control
  **90.0**), `test_instance_seat` (three rooms, every body **0.00 deg** off +Y)
  and `test_dungeon_seat` (two rooms, nine bodies **0.00 deg**), beside
  `test_world_orientation` and `test_moon_seat`.
  Round 123 finished the law for the PLAYER, the one body a room never spawns.
  A joined hero keeps rendering as a child of the globe scene (the
  floating-origin anchor) and a dungeon has no room NODE, so the door that
  seats the body declares the frame ON the body
  (`ZoneManager.seat_in_instance` -> `_declare_room_frame`) and `entity_exit_zone`
  drops it. Measured on ONE real player body in a real globe scene, before and
  after the seat: **90.0 deg** off the room floor, then **0.00 deg**, then
  **90.2 deg** again after the exit. A JOIN ALONE must declare NOTHING: the
  Rooms board's join only books a roster, and the round-123 eyes caught that
  shape as a live fall (a hero declared to be in a room it was not in stood on
  +Y over the globe and fell out of the world). The same round fixed the room's
  GRAVITY SIGN: the planar branch subtracted `Vector3.DOWN * gravity_force`,
  i.e. it ACCELERATED a moved-in hero upward (measured: y 2 -> 64.9 m in 150
  frames, never landing); it now pulls along `-up`, the same shape the radial
  branch has. `test_dungeon_seat` P legs and `test_instance_seat` S10 legs pin
  both halves (fails-first included) on real bodies in a real globe scene.
  Round 124 gave that door its LIVE caller and found the rest of the law around
  it. `InstanceService.join_dungeon` (the Rooms board's Join) seats every body it
  admits at the room's derived seat, so a player really lands on the floor. A
  ROOM NEEDS A FLOOR: a dungeon is a zone record with no scene, so the body put
  on the floor line fell out of the world (measured y -4.6 -> -71.6, `is_on_floor`
  false) -- `ZoneManager.create_instance` now builds the room's own slab, and
  ONLY for a dungeon room, because an arena room is a scene with its own floor
  and the first cut of that law laid a 240 m invisible plate 2 m over the spawn
  village. `seat_in_instance` is now the whole door: it refuses a body with no
  id by name (a plain `Node3D` used to raise an engine error), resolves a zero
  point from the room and refuses a seatless room by its own refusal, and keeps
  ONE body in ONE room (a hop used to burn a seat in both). The RETURN is an
  exit too: `_return_members` released the seat but left the body tracked in the
  room with the frame on -- the same fall shape one door over.

- **`(-dir).slide(dir)` is ZERO, and a zero vector is a silent refusal.**
  `_face_npc` turned a body "toward the plaza" with `(−dir).slide(up)` where
  `up == dir`, so the length guard always fired and no town NPC was ever turned:
  all 17 stood 89.9-90.9 deg off inward, side-on to a player walking in. The
  plaza centre is a DIRECTION on the sphere; its tangent part is what points
  inward (`center.slide(up)`). `test_npc_stand` W5 now measures every live body's
  face against the tangent of ITS OWN family frame (village rows ride
  `SPAWN_CENTER`, capitol rows ride `capitol_plaza_dir()`), because reading only
  one centre called eight correct bodies wrong.

- **A worn visual is SEATED by measurement, and a body carries meshes that
  are not its body.** `GliderVisual.GRIP_ABOVE_FEET_M` (1.70) assumes the
  body's node origin IS its feet -- true of the stand-in a staged probe builds,
  false of the hero, whose origin is its WAIST (feet -1.00, crown +0.675), so
  the worn wing floated **1.65 m over its head** in the world while every staged
  receipt stayed green. `seat_on_body` now measures the crown off the body's own
  `ModelRoot`; the first cut unioned EVERY mesh under the body and measured
  `SkySigns` **2.2 km** up the node tree, which put the wing out of frame
  entirely. Measure the model, never the node; and read a child's transform by
  walking `transform` up the chain, because a node added this frame has no
  propagated `global_transform` yet. `test_glider_visual` pins the measured
  crown, the sky-mesh control and the no-mesh fallback; `probe_glider_glide`
  is the in-world receipt (the hero lifted along its own radial, `GliderState`
  deploying through the body's own gate, shot through the player's camera).

- **Do not satisfy a law by deleting the thing it guards.** The bandit's
  `wep_iron_wristguard` asked level 6 on a level-5 body, and the fix swapped the
  item for arm guards: the wear law went quiet, but the bandit stopped carrying
  the one thing the lesser block lane exists for, and two legs of
  `test_damage_ranges` went red on the branch. The floors moved (the ITEM is
  level 5) and the kit stayed whole. When a law refuses authored data, ask which
  of the two is wrong -- and if the law is right, change the number, not the
  content it exists to protect.

- **An A/B pixel receipt must FREEZE the clock, and a probe that measures must
  state a verdict.** `probe_kelp_bed_frames` rendered two frames and printed
  nothing, so the vacuous guard refused it (#513) -- and once it did measure, the
  metric was still wrong: the water shader animates off `TIME`, so the ON and OFF
  frames differed by **4.8%** of samples with every effect uniform PINNED to a
  constant (it was measuring the ripple). `Engine.time_scale = 0.0` freezes the
  shader clock, a same-state pair then reads **0.0% / 0.00**, and the real effect
  measures **1.5% / 3.42**; a pinned switch reads zero and the leg reds. A
  headless `DisplayServer` never emits `frame_post_draw`, so the pixel half is
  skipped by `_has_renderer()` and the structural half (constants live, every
  bound uniform DECLARED -- an undeclared one makes `set_shader_parameter` a
  no-op -- and the texture loads) is the whole verdict there. The probe states
  which half it ran instead of claiming a pass for pixels it never drew.

- **A plate is stamped by the BODY, and restamped on the signal.**
  `FloatingName.player_text` existed with NO caller, so the world never drew a
  player nameplate at all -- a title and its colour could only live in a pane.
  The body calls `FloatingName.ensure_player(self)` (text AND tint from one
  function, so the two can never disagree) and connects the title signals to the
  same handler, guarded by `is_connected` and idempotent through `ensure`. A
  world feature needs a caller on the body, not only a law in a helper.

- **A pose bakes ONE stance; the saddle is DATA, so the stance is a
  MODIFIER.** `ride_sit` holds a single astride pose, and its thigh angles
  fit the 0.44 m back it was authored against -- on a 0.66 m plains runner
  both legs sat INSIDE the barrel (a frame showed only a sliver of blue and
  no foot). `ModelData.seat_width_m` (measured off each mount mesh: the x
  span of the widest band inside the seat line, monotone hips-to-knee) is
  the mount's own number, and `SeatSplay` (`core/rig/seat_splay.gd`) is the
  modifier that reads it: each thigh joint moves by HALF the width
  difference, about the leg's own fore-aft axis, so the knees land on the
  flank the record was measured at (0.664 m measured for a 0.660 m authored
  width). A `SkeletonModifier3D` writes the pose SKINNING uses, which is
  `get_bone_global_pose_no_override()` -- `get_bone_global_pose()` answers
  the pose BEFORE the modifier, so a measurement that reads it reports every
  splay as no change. The width is a stance, never a seat: the pelvis stays
  on the pad (asserted with the splay on). `test_ride_seat` S5/S6 pin the
  span and the pad; `probe_mount_frames` shoots side/behind frames per mount
  as a baked-vs-authored pair.

- **A WING is owned by the BAG, and its record is the flight law.**
  A glider used to be a constant (`GlobePlayer.glider_id` was a literal), so
  six authored wings were unreachable: no slot to wear one in, no door to
  buy one, and no number that made one fly differently from another. Three
  pieces, each in its one home:
  - `Item.EquipSlot.GLIDER` (appended, value 31 -- appending keeps every old
    value; `test_equipment_vocabulary` pins the ladder) and
    `Item.glider_id`, the id of the wing's record. `EquipmentLaw` refuses a
    non-wing in the lane as a SUSPICIOUS `glider_identity`, the same shape
    BREATHER and TABLET already had.
  - `GliderData` (`extends MountData`) owns `span_m`, `lift_m` (MEASURED off
    the GLB -- `test_glider_equip` re-measures every mesh and fails a record
    that disagrees, negative control included) and `sink_mps` /
    `level_speed_mps` / `dive_speed_mps`. `GliderState.stamp_wing` puts those
    on the machine the body flies; 0.0 means "the shipped constant", so an
    unequipped body glides exactly as the mechanic always has.
  - The OWNERSHIP row is DERIVED (`DataService.get_glider_item`), never
    authored a second time, and the stable's existing `purchase_mount` hands
    a glider record to the BAG instead of the ride ledger (arming an empty
    slot, refunding a duplicate) -- one door, no new UI. `StarterKitService.
    ensure_wing` gives a wingless bag the starter wing and leaves an
    UNEQUIPPED wing alone (a choice, not a gap).
  A glider is a MOUNT record and a WING item at once, and that is deliberate:
  `is_glider()` on the record decides which door it leaves by, and no record
  is written twice. The glide camera seat is derived from the same span
  (`GlobePlayer.glide_camera_seat`), anchored so the widest wing reproduces
  the receipted `(0, 3.9, 9.5)` exactly.
  Two consequences worth keeping: the stable's shop asks ONE question
  (`RideService.owns_record`, ledger OR bag) -- asking only the ledger left a
  bought wing's "Buy" row lit forever -- and a CRAFTED wing resolves as an
  item first (`DataService.get_item` falls back to the glider catalog), so it
  lands in the bag while a crafted beast still rides the ledger. The body
  reads the equipped wing FRESH on every wear (`_worn_glider_id`), so an
  unequip cannot leave the last wing in charge of the machine.
- **A wing's identity is its PLAN, and six wings need six plans.** The six
  gliders shipped ONE delta scaled to each record's span (aspect 2.75 on all
  six), so a Drift Kite and a Storm Spine wore the same wing; the icons hid it
  behind an emblem. `scripts/gen_glider_bodies.py` holds each wing's plan as
  DATA and emits one Sculta-Pipe source per body -- wide slow kite (2.54),
  narrow spined blade (4.67), bare ribs with torn salvage (2.85), a gull elbow
  with a raised tip (the tallest body, 0.960 m), a forked swallow (3.40), a
  hexagonal kite face (2.29) -- and `test_glider_equip` leg A refuses a family
  that is one plan scaled: the signature is (aspect, triangle count, projected
  cover), because a scaled copy keeps all three while a ratio alone does not
  separate two real plans (the gull and the reclaimer read 3.120 vs 3.113).
  The record's `span_m`/`lift_m` stay MEASURED facts and move with the body.
  The sculta laws that cost: a member that merely touches `x = 0` makes
  `mirror(x)` a shifted-tool boolean (start it 8 cm ACROSS), a grazing or
  coplanar union is a non-manifold refusal, crossing bare members cannot be one
  union, and a GLB part is a NODE with its own translation -- read the vertex
  buffers raw and every wing reports "lift 0.510 m" (the harness's height).

## READ FIRST

Four things that have caused repeated agent damage in this
repo. If you only read one section of this file, read these:

1. **[Autoloads and class_name](#autoloads-and-class_name)** —
   the autoload identifier and `class_name` register different
   things. Putting them on the same script with the same name
   silently breaks code. Read this BEFORE adding any new
   autoload or class.
2. **[Tabs, not spaces](#indentation)** — once a `.gd` file uses
   tabs, every subsequent line must use tabs. Mixed indentation
   is a parse error in 4.7.2.
3. **[No UTF-8 in source](#code-standards)** — emoji, smart
   quotes, and non-ASCII characters cause Godot import failures.
   The existing codebase has 142 lines with emoji (mostly in
   `discord_webhook.gd` and `waypoint_service.gd`); don't
   add more.
4. **[There is ONE test runner](#testing)** — `scripts/godot_test_runner.sh`
   (parallel built in, `-j N`/JOBS default 4). It is LIVE and already
   parallel; run it freely, and let `scripts/test_select.sh` pick the sets. Do NOT write or repeat a "do not run the
   runners" note — that stale instruction has been purged many times and
   keeps creeping back from copied briefs. Never reintroduce it.

---

## Three gate laws the ban-source round settled

Learned while taking #482, #499 and #500 from red to green (2027-01-01). Each
one cost a round to see; each is cheap to obey.

### A budget ceiling is trimmed first, and never raised to swallow a screen

`test_autoload_audit` pins the autoload preload closure to a line count. When a
round grows it, the order is: **trim** (move a UI screen, a server-only store or
a rare-path script to first-use `load()` -- the T097 move), and only then move
the ceiling to the MEASURED cost, with the number and the round written above
the constant. A ceiling raised "to leave room" is the defect the ceiling exists
to catch, because the next round then fits inside the slack instead of being
noticed. Two rounds in a row moved it this way: 129,000 -> 129,100 for the
cross-shard handoff law (#548, a base red that blocked every open PR), then
129,700 inside the ban-source branch for the ban authority. The margin stays
small on purpose; a screen tree slipping into boot costs thousands of lines,
not tens.

**The ceiling is a BUDGET, and it is not the lesson.** Measured on 2027-01-02:
the constant moved **16 times in five days** (129,000 -> 131,170) and **9 of the
last 40 PRs into cairn carried a re-pin (22.5%)**, typically for ~50 lines,
because it is one shared scalar compared against each branch's own measurement
-- so two closure-growing PRs always conflict on that line, and the value ended
one day at whatever the last rebase wrote (it went DOWN once, 131,159 ->
131,110). The growth behind it is diffuse: the largest file in the closure is
3.8% of it and the top three are 6.3%, so **splitting files would not stop the
pin moving** (T0G354-SYN-271XY, `labs/tasks/log/2027-01-02/T0G354-SYN-271XY.md`).
What the round DID do: the failure now prints the measured value, the delta and
the exact line to write (`RE-PIN: const AUTOLOAD_CLOSURE_LINE_CEILING := N`),
and a pass that sits more than 1,000 lines above the tree prints a note to lower
it. The rule is still `AUTOLOAD_CLOSURE_BANNED` (a UI screen may never enter the
closure); a re-cut is normal bookkeeping, not a design decision.

Corollary, and the reason #548 was needed at all: **a merged round that leaves
a gate red leaves it red for every PR behind it.** `cairn` was failing
`test_autoload_audit` and `[stale-index]` at the same time, and each looked like
the next lane's regression. Measure the gate on a clean `cairn` checkout BEFORE
believing a PR broke it.

### One authority row may be NAMED, and the name costs a receipt

`test_durable_stores` law G keeps authority rows (roles, bans, trust scores,
embargoes, an order book) in the UNNAMED store on purpose: a durable store is a
`user://` snapshot, and a file the player owns must not hold the row that
decides what the player may do. Naming one is a security decision, and the gate
says exactly how to take it: **delete the `AUTHORITY_UNNAMED` pin AND write the
receipt (who may write the row) first.**

The ban ledger (`core/utils/app_firewall.gd`, store `"bans"`) is the one row
that has taken it, on this asymmetry: a ban only REFUSES a privilege, never
grants one; the authoritative server reads the row before a join and at the
identity door, so the server's store is what decides; and a client carries the
same autoload, so a corrupted client copy can lock a player OUT of their own
client but never IN to a server. An RBAC bucket, a trust score or a provider's
order book has no such server-side re-derivation, which is why they stay
pinned. The receipt lives in the law's own doc block and in
`labs/reports/T162-SYN-8KHHK_SECURITY_BAN_SOURCE.md`.

Two rules follow. A gate that refuses authored data is asking WHICH of the two
is wrong -- never rename the store or move the number just to silence it. And a
pin is only deleted together with its receipt; a bare deletion is the thing the
pin was guarding against.

### A profile's stub must answer the door the real service refuses on

`NetworkManager.start_server` refuses to start a server whose firewall cannot
prove its ban ledger is readable (`AppFirewall.ledger_refusal()`), because a
server that cannot read a ban admits banned players. The scale harness keeps an
inert `srv/scale_shard/stub_app_firewall.gd` on the transport path, and that
stub did not implement the door, so **every mesh shard refused to start**:

```
Refusing to start the server: the ban ledger has no readiness door (AppFirewall.ledger_refusal)
SHARD REFUSED: NetworkManager.start_server(42692) returned false
```

The fix is not to weaken the refusal. A stub answers the door and says what its
profile IS ("this profile runs the transport path only, no ledger, loopback
peers"), and the profile that must be real is pinned by
`scripts/check_mesh_prod_profile.py` (`REAL_AUTOLOADS` keeps `AdapterRegistry`,
`BackendFactory` and `AppFirewall` real: `autoloads=115 real=7 hooks=6`). The
same law applies to every stub: when a real service grows a gate, the stub that
replaces it needs the gate's answer, or the profile using the stub dies at the
door rather than at the feature.

## The task store has ONE honest door: `scripts/tasks_gate.sh`

`npx @creadev.org/tasks@0.5.0 <verb>` executes NOTHING and exits 0. The package
decides whether to run by matching `process.argv[1]` against `/cli\.(js|ts)$/`,
and npm installs the bin as a symlink named `creadev-tasks`, so every `npx`
spelling -- `check`, `index`, `fmt` -- is a silent no-op that reports success.
`scripts/tasks_gate.sh` resolves the real `dist/cli.js`, refuses to report a
pass unless `--version` answers `0.5.0`, then runs `check labs/tasks --strict`.

The same trap ate two things in one round: a "strict gate PASS" that was the
no-op, and an `index` that never rewrote `labs/tasks/README.md` (CI's `check`
job then reds on `[stale-index]`). `fmt` is the same no-op through `npx` and
works through the resolved CLI -- but neither is the door the gate uses now.

**The gate regenerates the index itself, and the index is NOT tracked.**
`labs/tasks/README.md` is DERIVED from the rows, so `scripts/tasks_gate.sh` runs
`node "$CLI" index labs/tasks` before `check --strict`. A committed copy bought
the gate nothing (it regenerates before it looks) and cost every PR: the counts
are ONE line per lane, so every row's status change rewrote the same line, **75
of 327 merges in five days rewrote the file**, and every open PR conflicted on
it -- two rebases in one round touched that file and nothing else. Both indexes
are gitignored now (`labs/tasks/README.md`, `labs/tasks/log/<date>.md`) and the
gate writes them locally; the lane files and the round files are the only
tracked members of the store (T0G360-SYN-J5Z58). When the rows are the problem
(a bad status, a duplicate key) the gate prints the CLI's own error and exits 2
rather than blaming the index.

## Task keys (new work)

Work lives in the task store at `labs/tasks/` -- one lane file
(`labs/tasks/SYN.md`), one row per task, session notes in
`labs/tasks/log/<date>/<round>.md`. A row is claimed with
`creadev-tasks next labs/tasks --claim <tag>` (see "Claiming work" below). The board that used to be `labs/TASKS.md` is
retired (2026-12-31) and is a pointer now; its prose moved into the log
verbatim.

**A round is a FILE, not an append.** The log used to be one append-per-date
file, so every lane that finished a round appended at the same end-of-file line
and git could never merge two of them -- one round conflicted four times in a
day (`labs/prd-task-logs.md`). Now:

```
labs/tasks/log/
  2027-01-01.md              <- GENERATED index of the day (do not edit)
  2027-01-01/
    T0G2MM-SYN-TVBTF.md      <- one round, written once, by one branch
    2027-01-01b.md
```

`scripts/tasks_log.py append --key T0G2XX-SYN-SCALE-ABCDE --title "..."` writes
the round file from stdin and regenerates the day index; `index --all`
regenerates every day index (the gate runs it, and a stale one is repaired
rather than merged by hand); `split --date D` is the one-shot conversion the
dated files went through. A round file is never appended to, so two branches
cannot touch the same bytes -- the conflict is gone by construction, not by
discipline. `creadev-tasks log` still writes the OLD path and must not be used
until appstruct ships `log --lane` (dhaupin/appstruct#138).

**A key can carry the WORK lane as a tag.** `T0G2XX-SYN-SCALE-ABCDE` is lane
`SYN`, tag `SCALE`, nonce `ABCDE`: the same shape the CLI already parses
(`LANE_PATH_RE`), with the tag a WORD and never a hex chunk. The tag is the
same word the title leads with (`SCALE:`, `ART:`, `SECURITY:`, `EXP:`,
`ENG:`, `UX:`), so a reader and a filter agree. The store's own check still
refuses a tagged key in its lane file as `wrong-lane` on the pinned CLI
(0.5.0/0.5.1); `dhaupin/appstruct` carries the rule that a key's lane may be its
file's lane plus a declared tag, and rows switch to the tagged form when that
release lands.

Mint the key with the CLI, never by hand and never with a number. The `npx`
spelling below is the SILENT NO-OP described above -- resolve the CLI first and
call it directly, or the mint reports success and writes nothing:

```bash
CLI=$(npm exec --yes --package=@creadev.org/tasks@0.5.0 -- \
  sh -c 'readlink -f "$(command -v creadev-tasks)"' | tail -n 1)
node "$CLI" add --lane SYN --title "one clear goal" --link '#1234'
```

Keys are the **slot** family (`T0G06Q-SYN-VX2AK`): the token after `T` is a
minute slot, so two clones cannot mint the same key. `labs/tasks/tasks.config.json`
sets that family and still reads the serial history (`T###-SYN-<nonce>`).

### Claiming work: `next --claim` is the door, and the row IS the brief

A lane PICKS ITS OWN WORK from the store. Nothing is handed to it in a launch
prompt, and no brief is written by hand -- the row already carries the goal (its
title), the context (its links) and the key (its id).

```bash
creadev-tasks next labs/tasks --claim SYN-SCALE   # what can start now, claimed in one call
creadev-tasks next labs/tasks                     # just look, claim nothing
creadev-tasks close <KEY> --link '#565'           # close it with the PR that shipped it
```

`next` lists the rows that can start NOW (open, prerequisites met) with their
full titles; `--claim <tag>` writes the owner and moves the row to
`in_progress` in the same call, so two lanes cannot take one row. `--lane SYN`
filters to this store's lane, `--limit n` bounds the list, `--json` is for a
script.

**Six rules, and they are the whole process.** Rules 3 and 4 are the ones
that cost rounds: a board is a cache of a distributed fact, and both failures
were a lane trusting the cache.

1. **One row at a time.** Claim one row, finish it, close it, then claim the
   next. A lane holding three rows is three half-rounds nobody can merge.
2. **Claim before work.** `next --claim` first, so the board says who is on
   what before the first edit. A row with no owner is unclaimed work, not work
   in progress.
3. **Look for the other lane before you claim.** A row can read `todo` on cairn
   while a lane already has it in flight -- the board only learns about a claim
   when that claim is PUSHED, and a lane that picked the row from the same
   `todo` a minute earlier has not pushed yet. So the row is not the only
   signal, and the other two are cheap:

   ```bash
   sh scripts/task_claim.sh check <KEY>    # open PR titles/branches/bodies + remote branches
   ```

   It greps every open PR (title, head branch, body) and every remote branch for
   the key, and exits 1 with what it found. **Skip the row if anything answers**
   -- then take the next one. This is not hypothetical: `T172-SYN-G1C90` was
   taken by the Security lane (#560) and `T0G2M0-SYN-NV43D` by Experiences
   (#555) while this lane read both as `todo`, and a third row
   (`T173-SYN-K7M2X`) was caught by the check on its first run, by its branch
   alone. Two of those cost a round each; the third cost nothing.
4. **A claim only counts once it is PUSHED to cairn.** `creadev-tasks claim`
   writes a file in your checkout and nothing else: a lane that dies before its
   first push has claimed nothing, and the board keeps offering the row. Push
   the claim with the first piece that builds -- and the cheap way is the same
   script, which does claim + index + gate + commit + push in one call:

   ```bash
   sh scripts/task_claim.sh claim <KEY> --owner SYN-openhands --branch <slug>
   ```

   It refuses a key that is already in flight, and it says "the claim is local
   only" by name if the push fails. Do not claim a row in a branch you do not
   intend to push within the hour.
5. **Close with the PR link.** `close <KEY> --link '#565'` when the PR is
   open. The link is a REF, not a URL (`#565`, `dhaupin/appstruct#141`,
   `T052-PAY-EJ2DK`): the CLI refuses a full URL by name. A row that ships
   without its ref is a row nobody can trace back to the change;
   `set <KEY> --link` adds a second one.
6. **Run the focused gate sets for the touched files before merging.**
   `scripts/test_select.sh` maps a diff to the sets that can see it; run those
   (JOBS=2, one set at a time), plus any gate the change could move. The full
   sweep is CI's job, not a lane's.

**If a row cannot be started as written, fix the ROW** -- `creadev-tasks set
<KEY> --title "..."` -- and claim it. A brief written somewhere else is a second
copy of the board that drifts the moment the row changes.

Put the full key in the branch slug, the PR title, the commit subject, and the
report or receipt filename under `labs/tasks/reports/` (the graded directory --
`labs/reports/` holds T001..T162, whose keys are history). `sh scripts/tasks_gate.sh`
(`npx @creadev.org/tasks@0.5.0 check labs/tasks --strict`) is the gate;
`.github/workflows/task-ids.yml` runs it, plus `python3 scripts/task_ids.py
check --legacy`, which keeps the artifact-mention and frozen-session rules.
Legacy session IDs and round numbers stay valid and frozen; `check --legacy`
reports the duplicates that predate the keys. The lane token is `SYN` unless a
promotion proposal says otherwise.

---

## Project Overview

Synmergia is a Godot 4.7.2 based MMORPG with an authoritative
server architecture. The architecture has four layers:
**Godot client → Multi-iso orchestrator → State tree
(content-hash) → Postgres + cache**. The orchestrator and
state tree are the **frame**; they live in `/game/core/frame/` and can
extract to their own project.

- **Language:** GDScript
- **Engine:** Godot 4.7.2
- **Architecture:** Client + Authoritative Server + Multi-iso orchestrator + State tree
- **Game root:** `game/` (open this in the Godot editor)
- **Frame root:** `/game/core/frame/` (in Godot project)
- **Persistence layer:** `game/adapters/` (Postgres, Redis, memory)
  — defined in `labs/prd-db.md`. Adapter layer is the official
  interface for all service-level storage.

---

## Code Style Conventions

### Indentation
- **GDScript files (.gd)**: Use **tabs** (not spaces)
- Tab width: 4 characters visually
- `.editorconfig` is configured for automatic enforcement

### Naming Conventions
- Files: `snake_case.gd`
- Classes: `PascalCase`
- Signals: `entity_spawned`, `player_joined`, `target_acquired`
- Enums: `PascalCase.VALUE` (e.g., `Entity.EntityType.PLAYER`)
- Constants: `SCREAMING_SNAKE_CASE`

### Code Patterns
- **Inner classes** for related utilities:
  - `SpawnMetadata`
  - `NotificationService.AlertScope`
  - `NotifKind`
  - `CommunityGovernance.Vote`
  - `CommunityGovernance.ModeratorProgression`
- **Signal naming:** verb past tense (`entity_spawned`, `player_left`)
- **Factory methods** for complex object creation
- **Service singletons** via autoload
- **Frame primitives** in `/game/core/frame/`: NO autoload, NO `class_name`, NO GameManager dependency

### Working with Code

**File Editing:**
- Shell commands and heredocs can be problematic to edit programmatically — prefer direct file edits when possible
- Pay close attention to indentation (GDScript uses tabs, not spaces)
- Always check for unclosed braces, parentheses, and quotes

**Code Standards:**
- Use **tabs** for indentation in GDScript files — `.editorconfig` enforces this
- **No UTF-8 special characters** in the codebase — they cause Godot import issues
- Use `TODO` comments for incomplete work or stubs
- Avoid legacy code, wrappers, and aliases — use current methods when available

**Implementation:**
- Wire and integrate features as you go — look for other code that could benefit from the same wiring
- **Work to completion** — avoid leaving code in a half-baked or non-functional state
- Use existing architecture, methodology, and systems — don't reinvent patterns or go rogue
- The system should function as a **cohesive unit**, not a scattered collection of unrelated pieces

---

---

## Autoloads and class_name

Autoloads are singleton services available globally. `class_name` registers a
script's type as a global identifier. **They look identical when you write
code but behave very differently.** Misuse causes silent runtime errors
(null instance, wrong method dispatch) that cascade through `_ready` and
look like parse errors elsewhere.

**The two rules:**

1. **Autoload name and `class_name` MUST NOT be the same string.** The
   autoload identifier shadows the class_name; you lose the ability to
   call `X.new()` or `extends X` reliably. One of them wins, the parser
   does not warn, and the loser silently does the wrong thing.

2. **Autoloads cannot be instantiated.** `X.new()` on an autoload
   identifier fails at runtime (autoloads are Nodes, not Scripts).
   To make a fresh instance, `load("res://path.gd").new()`.

### Naming

| Aspect | Rule | Example |
|--------|------|---------|
| Filename | `snake_case.gd` | `notification_service.gd` |
| Autoload name | `PascalCase` | `NotificationService` |
| `class_name` | Pick one of: omit it OR rename it differently from the autoload | `class_name NotifDispatcher` is OK; `class_name NotificationService` is NOT if `NotificationService` is also an autoload |

### When to add `class_name`

Add `class_name` when you need to:

- **Instantiate**: `var x := MyClass.new()` (the class is not an autoload)
- **Type-annotate a parameter or variable**: `func process(e: MyClass)`
- **Type-check at runtime**: `if node is MyClass`

Do **not** add `class_name` when the script is an autoload, unless you have
a concrete reason (see below). Autoloads are already globally accessible by
their autoload name; adding `class_name X` where X is also the autoload name
creates a shadow.

### The one case where `class_name` on an autoload is legitimate

If a file is an autoload AND is also extended by other classes (e.g.
`extends Entity` where `Entity` is an autoload), then `class_name Entity`
on the base script is needed so the parser can resolve the parent type
in the `extends` statement. But this is a **smell**: the script is doing
two things (base class + autoload singleton). If you find yourself here,
consider:

- **Option A**: Split. Make the base class its own file (no autoload),
  have the autoload be a small wrapper that `extends BaseClass` and adds
  the singleton state. Other code does `extends BaseClass` and
  `BaseClass.new()`. No shadow.
- **Option B**: Keep `class_name`, but use the autoload ONLY for the
  singleton globals (logger, registry, dispatcher) and never call
  `Entity.new()`. To spawn new entities, use a dedicated subclass
  (`class_name EnemyEntity extends Entity` in a separate file) or
  `load("res://core/entities/entity.gd").new()`.

The current code uses **Option A** for `Entity`: the base class
`res://core/entities/entity.gd` is **not** an autoload. The autoload
was removed from `project.godot` and the script now exposes only
`class_name Entity`. Spawning is done via `Entity.new()` (or
`load("res://core/entities/entity.gd").new()` from contexts that
should not depend on the global class registry). Subclasses
(`extends Entity`) live in `entities/enemy.gd`,
`core/entities/npc_entity.gd`, and `core/entities/skill_academy_npc.gd`.

The old `const Entity = preload("res://core/entities/entity.gd")`
workarounds in 27 callers were removed: they are no longer needed
since `class_name Entity` resolves cleanly without an autoload shadow.
The regression test `tests/test_entity_autoload.gd` covers the fix.

**Allowlist of intentional `class_name` + autoload collisions.** A
small number of autoloads keep both, and they are tracked in
`tests/test_autoload_audit.gd`:

- `QoSService` -- the script exposes static shim methods (e.g.
  `QoSService.rate_limit(...)`) that internally resolve the autoload
  at runtime. The static methods are convenience wrappers; the
  actual state lives in the autoload. The class_name also lets
  callers type-annotate `func (svc: QoSService)`. Do not add more
  entries to this allowlist without updating the audit test and
  this section.

### Accessing autoloads

```gdscript
# Correct: use the autoload name directly (it's already an instance)
NotificationService.notify(...)
QoSService.rate_limit(player_id, "combat")

# Correct: type-check via the autoload name (no class_name needed)
if node.get_parent() == GameManager:
    pass

# Correct: type-annotate a parameter using the autoload name
func process(svc: NotificationService) -> void:
    pass

# Wrong: trying to create a new instance of an autoload
var ns := NotificationService.new()  # FAILS at runtime

# Correct: instantiate a non-autoload class
var math := CombatMath.new()         # class_name CombatMath, no autoload
```

### Extending an autoload's script

```gdscript
# If the autoload file has class_name, this works:
extends Entity  # requires class_name Entity in entity.gd
class_name EnemyEntity

# If the autoload file does NOT have class_name, you must preload:
const EntityScript = preload("res://core/entities/entity.gd")
extends EntityScript
class_name EnemyEntity
```

Preload is more verbose but removes the shadowing risk. Prefer it when
the base script is an autoload.

### Autoload order

The autoload list in `project.godot` is the load and `_ready` order. Top
to bottom. If autoload A's `_ready` calls a method on autoload B, then
A must be listed **after** B. Get this wrong and you get:

```
Attempt to call function 'X' on a null instance
```

This error is misleading. It points to the *caller* (A) but the *cause*
is the *callee* (B) not being ready. Walking the call stack backward
often reveals the real problem.

To check autoload order:

```bash
awk '/^\[autoload\]/{flag=1; next} /^\[/{flag=0} flag' game/project.godot \
  | grep -oP '^\w+(?==)'
```

To detect forward references (autoload using another that comes later
in the list), scan each autoload's source for bare references to other
autoload names. A reference like `GameManager.foo` in `QoSService.gd`
is a forward reference if `GameManager` is listed after `QoSService`
in the autoload list.

### Cycles

Three flavors of cycle, all silent:

1. **`_ready` cycle**: A._ready() calls B.method(), B._ready() calls
   A.method(). Both fail with null instance. No "circular dependency"
   diagnostic. Fix: defer the cross-service calls with
   `call_deferred()` or `await get_tree().process_frame`.

2. **Preload cycle**: A preloads B, B preloads A. Parse error in both
   files. The error message names both, but the root cause is the
   cycle, not the parse error. Fix: extract a third file C that both A
   and B depend on, or use `load()` (runtime) instead of `preload()`
   (parse-time) for one of the references.

3. **Autoload name cycle**: A's autoload entry references B (via direct
   call in `_ready`), B's references A. Same null instance error as
   case 1. Fix: same as case 1.

### When you cannot `extends` an autoload

You cannot use an autoload as the parent class in `extends`. The autoload
is a singleton instance, not a script type. If you need to extend the
script that backs an autoload, you must give that script a `class_name`
(no name collision with the autoload) or preload it.

### Self-recovery playbook (when in a loop)

If the project won't load and you're seeing a cascade of errors:

1. **Stop and identify the FIRST parse error.** Godot reports many
   files failed; usually one is the root cause and the rest are
   downstream. Read the error list top to bottom.

2. **For each candidate root file, check**:
   - Does the file have `class_name X` where X is also an autoload?
     Remove the `class_name` or rename the autoload.
   - Is the file trying `X.new()` where X is an autoload? Use
     `load("res://path.gd").new()` or refactor to a subclass.
   - Does the file extend an autoload's script? Add `class_name` to
     the parent (no collision) or use `preload(...).new()`.
   - Does the file reference an autoload that comes LATER in
     `project.godot`? Move the reference to `call_deferred` or move
     the autoload up in the list.
   - Is the file using a reserved keyword as a variable name
     (`class_name`, `signal`, `func`)? Rename it.
   - Mixed indentation (tabs vs spaces)? Run `cat -A file.gd` to see
     the actual whitespace; pick one and stick to it.
   - `Resource.get("key", default)` parse error? In 4.7.2, default
     args to `Resource.get` were removed. Use `if resource.has(key)`
     guard or `resource.get(key, null)`.
   - Type inference on ternary (`var x := a if cond else b`)? Add
     explicit type: `var x: T = a if cond else b`.

3. **If the file itself is unrecoverable**, do NOT delete the
   business logic as a first resort. Instead:
   - `git stash` to save the working file
   - Reduce the file to: `## Header\nextends Node\nconst Deps = preload(...)`
   - Verify the rest of the project loads
   - Restore the file piece by piece (or use `git checkout HEAD~1 -- file`)
     to find which lines reintroduce the error

4. **Last resort: gut the file.** Only acceptable if (a) the file is
   not on the critical path for the boot sequence, (b) you've checked
   that no other file preloads it, and (c) you record the deletion
   in the commit message with `BREAKING:` so a future agent can
   restore it from history. The pattern:
   ```
   ## OldName - what it did
   ## One-line summary of what was lost
   extends Node
   const Dep = preload("res://path.gd")
   ```
   This is a 3-line stub that does not cascade.

5. **If a stub was created, file a follow-up** to restore the
   implementation. The git history (`git log --all -- path/to/file.gd`)
   has every prior version.

### Diagnostic commands

```bash
# List autoloads in order
awk '/^\[autoload\]/{flag=1; next} /^\[/{flag=0} flag' game/project.godot \
  | grep -oP '^\w+(?==)'

# Find class_name collisions with autoloads
awk '/^\[autoload\]/{flag=1; next} /^\[/{flag=0} flag' game/project.godot \
  | grep -oP '^\w+(?==)' | sort -u \
  | while read a; do
      grep -lP "^\s*class_name\s+${a}\s*$" game/ -r --include="*.gd"
    done

# Find .new() calls on autoload names
# (autoloads are PascalCase; bare class_names are also PascalCase; this
#  returns all .new() calls; manually filter for autoloads)
grep -rEn "\b[A-Z]\w+\.new\(\)" game/ --include="*.gd"

# Find tabs vs spaces in a file
cat -A game/path/to/file.gd | head -5  # ^I = tab, $ = end of line
```

## Architecture

### Core Services (Autoloaded)

A curated subset. For the full autoload list (50+ entries), see
`game/project.godot` `[autoload]` section. This table groups by
purpose; if a service is missing here, it doesn't mean it doesn't
exist.

| Service | Purpose |
|---------|---------|
| **Core base class** | |
| `Entity` | Base class for all entities (`class_name Entity`, NOT an autoload). Use `extends Entity` and `Entity.new()`. |
| **World building & frame** | |
| `FrameService` | Frame execution isolation, seed authority, and T3 state tree management (D030). |
| `ShardParameters` | Dynamic world/shard parameters with immediate or 5-min coalesced persistence (D033). |
| `OpenSeedRegistry` | Reconnect window TTL tracking (5-min default) and instance state finalization (D032). |
| **Storage / persistence** | |
| `AdapterRegistry` | Pluggable storage adapter registry. See `labs/prd-db.md` for the spec. |
| `BackendFactory` | Builds persistence + cache adapters from config. Used during boot. |
| **Event & notification** | |
| `EventHub` | Central event hub with unified entity signals (was named `EventBus` historically). |
| `NotificationService` | Player notifications and alerts. Use `notify()` not `send_to_player()`. |
| **Game state** | |
| `GameManager` | Overall game state, player management |
| `GameLog` | Centralized logger. Use `GameLog.info()` / `GameLog.warn()` / `GameLog.error()`. |
| `GameConfig` | Game-wide configuration access |
| `PlayerConfig` | Per-player config (loaded from disk) |
| **Entities & spawning** | |
| `EntityService` | Track all entities (players, enemies, NPCs) |
| `SpawnService` | Enemy/NPC spawning with metadata |
| `ZoneManager` | Zone transitions and state |
| **Networking** | |
| `NetworkManager` | Authoritative server transport, peer management |
| `PlayerManager` | Connected player state, peer ↔ player_id mapping |
| `InputManager` | Client-side input handling |
| `InteractionLayer` | Range-based interaction resolver |
| **Combat & targeting** | |
| `TargetingManager` | Unified targeting system |
| `CombatSystem` | Combat loop, ability resolution |
| `CombatMath` | Damage/effect calculations (NOT an autoload; a static utility class) |
| `AuraComponent` | (component) Buffs/debuffs |
| `AggroComponent` | (component) Threat/aggro management |
| **Player systems** | |
| `InventoryService` | Player inventory management |
| `TradeService` | Item trading |
| `PartyService` | Party/raid management |
| `GuildService` | Guild management |
| `LootService` | Loot distribution |
| `RespawnService` | Player respawn logic |
| `DeathFeatures` | Death screen, corpse, recovery options |
| `FactionManager` | Faction relationships and PvP modes |
| `TerritoryService` | Zone-group ownership, claims, war contests (`data/territories/`) |
| **Account & login** | |
| `AccountService` | Account creation, password reset |
| `LoginService` | Login + character selection |
| `FriendsService` | Friends list, requests, block/ignore |
| `SameAccountTransferService` | Cross-character transfer within one account |
| **World content** | |
| `DataService` | Static data loader (`.tres` files) |
| `WorldService` | World state, instances, save/load |
| `ShardManager` | Multi-shard routing |
| `ServerManager` | Per-server lifecycle |
| `DialogService` | NPC dialog trees |
| `QuestService` | Quest state and progress |
| `ActsService` | Concord Chronicle (acts/chapters on door_opened) + mystery ledger |
| `AudioService` | Round-robin WAV playback (play/play_world/play_ui); generated assets in `game/audio/` |
| `AchievementService` | Achievement tracking and unlocks |
| `TitleService` | Player titles, prefix/suffix display |
| `WaypointService` | Waypoint discovery, fast travel |
| `FollowService` | Player /party follow mode |
| `BlacksmithService` | Item crafting/upgrading |
| `SkillAcademyService` | Skill learning, training |
| `StarterKitService` | New character starting equipment |
| `VaultService` | Account-wide shared storage |
| `RespawnUIManager` | UI for respawn flow |
| **Moderation & safety** | |
| `AutoResponseService` | Admin alerts and moderation |
| `SecurityService` | Anti-cheat and rate limiting |
| `AppFirewall` | Tool-call firewall, depth limits, recursion guards |
| `SecurityMonitor` | Security event aggregation |
| `CommunityGovernance` | Voting, moderator progression |
| `PermissionManager` | RBAC for admin commands |
| `PlayerReporter` | Player report handling |
| `AdminCommands` | Admin command dispatcher |
| **Infrastructure** | |
| `QoSService` | Latency and rate limiting (also has `class_name`; no `.new()`) |
| `IDRegistry` | Stable ID generation for content -- RESERVED (`res://core/utils/id_registry.gd`, NOT autoloaded: 0 callers; load by path) |
| `PlayerLockService` | Per-player mutex to prevent race conditions |
| `CooldownService` | Cooldown tracking |
| `SlotService` | Data-driven item slots, no legacy fallbacks |
| **System** | |
| `RegisterTypes` | Type registry initialization (autoload before all services) |
| `DebugOverlay` | Debug HUD (autoload; F-key toggled) |
| `ScreenshotService` | Screenshot capture and storage |
| `WebhookManager` | Outbound webhook dispatch -- RESERVED module (`class_name WebhookManager`, NOT autoloaded: 0 callers; load by class if a webhook lane lands) |
| `AntiCheatService` | Server-side anti-cheat detection |

> **Naming caveat:** `EventBus` may appear in comments or older
> code, but the autoload is `EventHub`. If you see `EventBus.X`,
> check whether it's a pre-rename reference (replace with
> `EventHub.X`) or the `class_name SpawnMetadata` (which is a
> bare global defined in `game/core/events/spawn_metadata.gd`).

### Components (Attached to Entities)

| Component | Purpose |
|-----------|---------|
| `HealthComponent` | Health, death, respawn |
| `CombatComponent` | Combat state, skills, damage |
| `AuraComponent` | Buffs/debuffs |
| `AggroComponent` | Threat/aggro management |
| `InventoryComponent` | Item storage and equipment |

### UI Components

| Component | Purpose |
|-----------|---------|
| `UIStyles` | Common styling, colors, fonts |
| `UIPanel` | Base panel class with overlay |
| `ActionMenu` | Context menus (mouse/touch) |
| `TooltipManager` | Unified tooltip system |
| `MenuManager` | HUD management |
| `InventoryUI` | Player inventory grid |
| `BuffBar` | Buff/debuff display |
| `GuildUI` | Guild management |
| `PartyUI` | Party management |
| `TradeUI` | Item trading interface |

---

## Event Patterns

**Unified entity events carry `SpawnMetadata`:**
```gdscript
# Signal signature:
entity_spawned.emit(entity: Entity, metadata: SpawnMetadata)

# Handler must match:
func _on_entity_spawned(entity: Entity, metadata: SpawnMetadata) -> void:
    pass
```

> **WARNING:** Mismatched signal handlers cause runtime errors. Always verify signatures.

---

## Common Operations

### Creating Spawn Metadata
```gdscript
var metadata := SpawnMetadata.world_boss("Dragon", "zone_1", position, 50)
```

### Accessing Enums
```gdscript
# SpawnMetadata types
var type := SpawnMetadata.SpawnType.BOSS
var priority := SpawnMetadata.NotificationPriority.CRITICAL

# Entity types
if target.entity_type == Entity.EntityType.PLAYER:
    pass

# Notification types
NotifKind.WARNING
NotifKind.ALERT
```

### Sending Notifications

Use the **typed-Kind pipeline** (`NotificationService.notify()`) for
all service-level toasts. The frame handles dedupe, type-mapping, and
priority automatically based on the kind.

```gdscript
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

# To a specific player
NotificationService.notify(
    NotifKind.ITEM_ADDED,
    "Picked up Sword of Truth",
    "InventoryService",                       # source_service label
    "inv_add:%s:%s" % [player_id, item_id], # dedupe key (5s window)
    {"item_id": item_id, "rarity": "epic"},
    player_id                                 # recipient
)

# Server-wide / admin scope (recipient = "")
NotificationService.notify(
    NotifKind.ADMIN_ALERT,
    "RecursionGuard exceeded depth 16",
    "AppFirewall",
    "fw:%s" % message.hash(),
    {"context": "agent_tool_call", "depth": 16}
)
```

> **Don't** call `NotificationService.send_to_player()` directly for
> new code — that's the legacy path. Use `notify()` instead.

### Notification → Toast Pipeline
Every service-level event ends up in a toast panel in `HudLayer`:

```
Service → NotificationService.notify() → NotificationDispatcher → TooltipManager.show_toast()
```

When adding a new service:
- For **in-game state changes** (death, level-up, item equipped): emit a typed signal
- For **infrastructure events** (throttled, restricted, banned): call `notify()` so the player sees a toast

```gdscript
# GOOD (infrastructure): player must see the toast
NotificationService.notify(NotifKind.RATE_LIMITED, "You're casting too fast", "QoSService", ...)

# GOOD (in-game state): emit a signal
signal item_equipped(player_id: String, item_id: String)
item_equipped.emit(player_id, item_id)
```

### Range-Based Entity Queries
```gdscript
var nearby := EntityService.get_entities_in_radius(
    player.global_position,
    20.0,  # range
    Entity.EntityType.PLAYER
)
```

---

## File Organization

```
.
├── game/                          # the Godot 4.7.2 project
│   ├── adapters/                  # Storage adapter layer (Postgres, Redis, memory)
│   │   ├── persistence/           # PersistenceStore interface + impls
│   │   ├── cache/                 # CacheStore interface + impls
│   │   ├── memory_layer/          # In-memory state store
│   │   ├── registry.gd            # AdapterRegistry autoload
│   │   ├── backend_factory.gd     # BackendFactory autoload
│   │   └── README.md              # Adapter layer spec summary
│   ├── core/
│   │   ├── admin/                 # Admin shell, permission, reports
│   │   ├── ai/                    # NPC AI (decision trees, behaviors)
│   │   ├── autoload/              # Global singletons (~20)
│   │   ├── combat/                # Combat system, ability resolution
│   │   ├── community/             # Voting, moderator progression
│   │   ├── components/            # Entity components (health, combat, etc.)
│   │   ├── entities/              # Base entity classes (Entity, NPCEntity, ...)
│   │   ├── events/                # Event hubs + metadata types
│   │   ├── frame/                 # Frame primitives (moved from labs/)
│   │   │   ├── math/              # NSC-9, icosahedral
│   │   │   ├── kv/                # LRU, state_tree, T3
│   │   │   ├── srv/               # RulesEngine, ScopeEngine, Markov, LOD, Axis
│   │   │   └── db/                # snapshot_store
│   │   ├── input/                 # Interaction layer, input maps
│   │   ├── notifications/         # NotificationService + NotifKind enum
│   │   ├── schemas/               # Data schemas (Resource subclasses)
│   │   ├── services/              # Game services (30+)
│   │   ├── targeting/             # Targeting system
│   │   ├── ui/                    # Core UI base classes
│   │   └── utils/                 # Generic utilities (id_registry, app_firewall, ...)
│   ├── entities/                  # Concrete entity types (enemy, character, ...)
│   ├── scenes/                    # .tscn scenes (world, NPCs)
│   ├── connectors/                # AI agent connectors (discord, webhook, ...)
│   ├── data/                      # canonical content: .tres, models, art, brand, textures, shaders
│   ├── ui/                        # User interface (panels, dialogs, HUD)
│   └── tests/
│       ├── adapters/              # Adapter layer tests (unit + integration)
│       └── *.gd                   # Smoke tests (one per major system)
│
├── labs/                          # Frame + design docs
│   ├── prd.md                     # Product requirements
│   ├── prd-db.md                  # Storage adapter spec (authoritative)
│   ├── TASKS.md                   # Session log + open tasks
│   ├── world-building*.md         # World/architecture docs
│
├── srv/                           # Deployment configs (docker, certs)
├── AGENTS.md                      # This file
└── README.md                      # Project overview
```

The Godot project root is `game/`. The `labs/` directory is outside
the project so it doesn't taint the stable build with experimental work.

`game/data/` is the canonical content root (gameplay `.tres`, models, art,
brand, textures, shaders). `game/assets/` and `game/models/` are retired; do
not recreate them. Models are `ModelData` records (`labs/prd-models.md`).

`game/adapters/` is the **only** directory that services should use
for persistence. See `labs/prd-db.md` for the full spec.

---

## Scene & World Naming Conventions (spatial layer)

Decided 2026-09-30 after the globe rename. The DATA layer names by
category prefix (`world_`, `zone_`); the SCENE layer names by
containment relation so orbit/nesting is readable from the filename.

| Thing | Pattern | Example |
|-------|---------|---------|
| Generic globe scene (radius from `synmergia/world/planet_radius` -- boots AS Synmergia at 20 km, the prototype at 100 m) | `globe_world.gd/.tscn` | the S3 spherical scene root |
| A world's moon globe | `globe_<world>.gd/.tscn` | `globe_moon.gd` (the pale stone, dev target) |
| Future orbiting/nested bodies | `globe_<world>` | `globe_underworld` when S15 gets its own scene (today it reuses the generic globe via `world_underworld.tres` radius) |
| Runtime node names | `Globe<Scope>`, PascalCase | `GlobeWorld`, `GlobeMoon` (globe_driver waits on these names) |
| Player controller on any globe | `globe_player.gd` (`class_name GlobeWorldPlayer`) | scope-generic on purpose; one controller, every globe |
| World declarations (data) | `world_<id>.tres` | `world_main.tres` (Synmergia), `world_moon.tres` (the pale stone), `world_underworld.tres` (The Deep Root) |

Rules:
- Scene filenames never contain category words in REVERSE order
  (`moon_globe` was the inconsistency; fixed to `globe_moon`).
- The generic globe scene is NOT named after any one world -- it is
  the shape, and `world_<id>.tres` declarations give it identity
  (radius, gravity, orbit, lore). One scene, every planet.
- Canon display names live ONLY in the .tres (`display_name`,
  `lore`); code comments may use them, code identifiers may not.
  Canon today: planet = Synmergia, moon = the pale stone,
  underworld = The Deep Root.
- When renaming a scene, grep `globe_driver.gd` node-name waits and
  the `game/tests/probe_*` paths BEFORE committing; the runtime node
  name changes with the file (`.tscn` root `name=`).

## ID Naming Conventions (data ids)

Decided 2026-09-25 after the data/npc + data/npcs consolidation.
One id per entity, filename equals the id for prefixed categories,
and NO dual-format compatibility shims in code (no trim_prefix
fallbacks, no display-name OR id candidate loops). Quest bridges and
consumers read exactly one form.

| Category | Id style | Example | File |
|----------|----------|---------|------|
| NPCs | `npc_` prefix | `npc_village_elder` | `npc_village_elder.tres` |
| Quests | `quest_` prefix | `quest_wolves_hunt` | `quest_wolves_hunt.tres` |
| Zones | `zone_` prefix | `zone_starter_plains` | `zone_starter_plains.tres` |
| Factions | `faction_` prefix | `faction_human` | `faction_human.tres` |
| Items | kind prefix | `wep_iron_sword`, `potion_soul_gem`, `res_iron_ore` | filename == id |
| Misc items (data/items) | `item_` prefix | `item_ancient_coin` | filename == id |
| Quest items | `item_quest_` prefix | `item_quest_sealed_writ` | filename == id, `is_quest_item = true` |
| Status effects | `buff_` prefix | `buff_barrier_field` | filename == id |
| Loot tables | `loot_` prefix | `loot_wolf` | filename == id |
| Hitbox profiles | `hitbox_` prefix | `hitbox_beast_medium` | filename == id |
| Sky Signs | `sign_` prefix | `sign_the_awakening` | filename == id |
| Chronicle Acts | `act_` prefix | `act_1_the_first_vault` | filename == id; chapters are plain dicts (the QuestData pattern); no faith language in copy (prd-psy sec 4) |
| Mysteries | `mystery_` prefix | `mystery_the_first_vault` | filename == id; answers are DERIVED (never stored) -- SKY_CODE re-derives SignService.get_ancient_code(answer_day), OBSERVATION_TALLY from the live sign catalog; reward titles must exist in data/titles |
| Daily sky quest | `quest_watch_the_sky` | `quest_watch_the_sky.tres` | RECORD_INSIGHT objective targets the literal `sky_insight`; reset keys off SignService.current_day_index() |
| Ancient doors | bare id on the node | `AncientDoor` (entities/ancient_door.gd) | no .tres (door state is SignService unlock history) |
| Furnishings | `furn_` prefix | `furn_fireplace_stone` | filename == id |
| Currencies | `currency_` prefix | `currency_gold` | filename == id |
| Mounts | `mount_` prefix | `mount_plains_runner` | filename == id |
| Vehicles | `veh_` prefix | `veh_haven_ferry` | filename == id |
| Accessories (items) | `acc_` prefix | `acc_ring_first_light` | filename == id |
| Enemies | bare id | `wolf` | `enemy_wolf.tres` (file keeps prefix) |
| Dialogues | bare id | `village_elder_greeting` | filename == id |
| Offerings | bare filename key | `village_quests` | `village_quests.tres` |
| Species / titles / achievements / world bosses / targets | bare id | `human`, `slayer`, `first_blood` | filename == id or schema prefix |

Quest data contracts (single-form, no fallbacks):
- TALK objectives target the NPCData id verbatim (`npc_village_elder`).
- EXPLORE objectives target the ZoneData id verbatim (`zone_starter_plains`).
- KILL objectives target the enemy display_name ("Wolf") -- combat
  bridge credits display_name.
- COLLECT objectives target the item display_name ("Moonpetal Flower").
- Quest items (Item.is_quest_item) carry a resolvable `quest_id` and
  never vendor; the lint enforces the ref.

`game/tests/test_data_naming_lint.gd` enforces the prefixed styles,
filename==id, and cross-file references (zone_id, quest chains,
giver/turn_in, offering quest_ids, dialogue npc_id, zone rosters).
Run it after adding or renaming any data ids.

## Data Schemas

### TargetSchema (`data/targets/`)
- `target_player.tres`, `target_enemy.tres`, `target_npc.tres`
- `target_loot.tres`, `target_dwelling.tres`, `target_gateway.tres`

### EnemyData
- `enemy_type`: NORMAL, ELITE, BOSS, WORLD_BOSS
- `level`, `health`, `attack_power`, `defense`

### Respawn delay is zone data

`ZoneData.respawn_timer` (seconds) is the ONE source for a zone's timed
respawn delay. `RespawnService._get_zone_config` seeds
`ZoneRespawnConfig.timed_respawn_seconds` from it the first time a zone is
asked for; `set_zone_timed_respawn(zone_id, seconds)` is the runtime override.
Before this the config kept a hardcoded 10 s and the authored field had NO
reader, so the 12+ zones authoring 5-8 s all silently ran at 10 s. The
respawn panel must resolve its zone with the SAME resolver the service uses
(`ZoneManager.get_entity_zone_id`), or it builds a second config and shows a
delay the service never honours. Pinned by `test_respawn_zone_config`.

### HouseData (`data/houses/`)
Plot STRUCTURE tiers a player raises with `/buildhouse [tier]`. Three
tiers (`house_claim` / `house_cottage` / `house_hall`) matching the canon
sheet (`labs/prompts/gemini_housing.md` sec. 1). Fields: `tier`, `cost`,
`footprint`, `wall_height`, `door_width`, `roof_pitch`, `wall_color`,
`roof_color`, `features[]`. Loaded by `DataService.load_houses()` (pure
`_houses` registry, never merged into `_items`) and read by
`HousingService.build_house` via `get_house`. NOT hardcoded: a new tier
ships as a `.tres`. An unknown tier is refused; there is no no-data
fallback house.

### Item
- `soulbound`, `bind_on_pickup`, `bind_on_equip`
- `unique`, `stack_size`, `rarity`

### GM Classes
Three admin-only classes hidden from normal character selection:
- `gm_akkan`, `gm_human`, `gm_synthetic`
- All have `role = 0` (Role.GM)

GM visibility: `[GM]` prefix in chat, gold name color, "GAME MASTER" badge in tooltip (no emoji; see the no-UTF-8 rule).

### Skill scope bands (`ScopeBand`)
A skill's reach is folded from the authored ladder in
`data/balance/scope_bands.tres` (schema: `core/schemas/scope_band_data.gd`),
keyed by upgrade level, one six-row table per verb. `ScopeBand` is the reader,
not the owner: it stays static/autoload-free (script-mode probes preload it),
and `DataService.load_balance()` pushes the validated record into it with
`ScopeBand.install()`. A missing or malformed record refuses WHOLE and leaves
`ScopeBand.DEFAULT_BAND` -- single target, no sweep -- so a data mistake costs
reach, never grants it. A designer changes reach by editing the `.tres`; adding
a VERB is the only thing that touches code. Opt in per verb:
- `scope_bands = true` -- the HEAL verb. Also gates the banded CONTROL fan-out
  (an AoE stun/slow/taunt hits every hostile in reach once a landed hit lands).
- `guard_band = true` -- the GUARD verb (shields/armor). Runs at cast, fans to
  allies from the epic band up. Separate from `scope_bands` so a self
  damage-buff is never fanned to the party.
- `rally_band = true` -- the RALLY verb (the DD's Charge: damage / cooldown /
  mana-regen buffs). Runs at cast like a guard, fans to the party from the epic
  band up, and its band's `duration_mult` lengthens the buffs (DD's reach verb).
  A rally also sunders the enemy ring with its `debuff` payload, in one cast.
- `blast_band = true` -- the BLAST verb (the mage's nuke: a `damage` skill). The
  fan-out is the CombatSystem HITBOX SWEEP (`create_hitbox` reads the band's
  `max_targets` into `HitboxData.max_hits`), not a per-verb helper: single-target
  through rare, a hostile ring from epic (cap 4), uncapped from legendary up. A
  skill that authors its own `aoe_radius` (Fireball, Frost Nova) is already a ring
  and is never capped down by the band. Only a skill that deals direct `damage`
  bands, so a ward/DoT authored with the flag set stays single-target.
The tank's identity is control/guard, so its control skills carry
`scope_bands` and its party-shield auras carry `guard_band`; the mage's identity
is the blast, so its damage skills carry `blast_band`. The DD's rally and
the Bender's amplify are class-agnostic verbs of the Concord (like
`general_shield` for the guard), so they are authored under `data/skills/general/`
and every class carries them (`general_rally`, `general_amplify`).

### Support-lane reach stats (`StatId`)
Two stat keys carry the support lanes' verbs, read off the caster's stat block
at cast and clamped by `StatId`:
- `effect_duration_mult` -- DD LENGTHENS. A delta on 1.0 (`0.25` = +25%) that
  scales every authored entry duration and the skill's own CC/shield duration.
- `effect_power_mult` -- Bender AMPLIFIES. A delta on 1.0 that scales outgoing
  heal and shield magnitudes and buff stat magnitudes.
- `cooldown_reduction` -- a flat fraction (`0.25` = 25% faster) applied at the
  one cooldown set point in `Skill.execute` (`remaining_cooldown = cooldown *
  (1 - cdr)`), clamped to `MAX_COOLDOWN_REDUCTION` so it never reaches zero.
A buff can grant any of these: author them in a `StatusEffectData`'s
`stat_multipliers` (`effect_duration_mult`, `effect_power_mult`,
`cooldown_reduction`), and `StatusEffectFactory` maps them onto the runtime stat
block. The authored key IS the `StatId` key, so the data vocabulary and the stat
vocabulary are one.

### The starter law
A class's FIRST `starting_skills` entry carries the family identity verb,
read off the class `role`: TANK=control, BENDER=teleport, HEALER=heal,
DD/MAGE/ROGUE=damage. The role -> verb map is
`CharacterClass.IDENTITY_VERB_BY_ROLE` (with `identity_verb(role)` as the
accessor) -- the SCHEMA owns the mapping, and `test_data_naming_lint.gd` loads
it and asserts every class's first starter carries its role's verb. Enforced by
`test_data_naming_lint.gd`; a new class cannot ship a starter that ignores its
lane. Do NOT re-inline the map in a consumer -- read the const.

---

## Labs Conventions

The `/labs/` directory is for experimental primitives that could
extract to the multi-iso frame. Different rules apply:

| Rule | Game (`game/`) | Frame (`labs/`) |
|------|-----------------|-----------------|
| Autoload | Yes (mind the rules) | No |
| `class_name` | Only when needed (see below) | No |
| GameManager dep | Allowed (singleton access) | No |
| Adapter layer | Yes (Postgres, Redis, memory) | No (pure functions) |
| Tests | Co-located in `game/tests/adapters/`, smoke tests in `game/tests/` | Co-located (`foo.gd` + `test_foo.gd`) |

> **`class_name` in `game/`:** add it ONLY when you need
> `X.new()`, type-annotation, or `is X` checks. Do not add it
> to autoloads (the autoload name is already a global
> identifier). Do not add it to scripts that are only ever
> used by `preload`. See [Autoloads and class_name](#autoloads-and-class_name)
> for the full rules.

### Frame Primitive Rules
1. Each primitive is its own `.gd` file
2. Tests are co-located: `nsc9.gd` + `test_nsc9.gd`
3. No autoload, no `class_name`, no GameManager dependency
4. New code goes here first. The game consumes from here.

### Frame Contents
| Subdirectory | Contains | Examples |
|--------------|----------|----------|
| `game/core/frame/math/` | Pure functions. No state. | NSC-9 encoding, icosahedral projection |
| `game/core/frame/geometry/` | Pure functions for spatial addressing | NSC-9 encoding, spatial fragmenter, bridge |
| `game/core/frame/kv/` | In-memory data structures | LRU cache, content-hash, state tree |
| `game/core/frame/srv/` | Service logic | RulesEngine, ScopeEngine, Markov, LOD, Axis |
| `game/core/frame/db/` | Database integration | snapshot_store, migrations |

See [`labs/README.md`](./labs/README.md) for the full conventions.

---

## Security: BBCode XSS

All `RichTextLabel` nodes have `bbcode_enabled = true`. User-supplied
strings embedded in BBCode format strings are a potential injection vector.

**Pattern to avoid:**
```gdscript
"[color=%s]%s[/color]" % [color, user_string]   # DANGEROUS
```

**The fix:** replace every `[` with the bbcode LITERAL escape `[lb]`:
```gdscript
static func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")
```
`[lb]` renders as a real `[`, so the text still reads correctly, and no tag can
form. Escaping the `]` is unnecessary once every `[` is neutralised; the old
guidance here said "full-width equivalents" (`［`/`］`), which is NOT what the
code does -- `[lb]` is the engine's own escape and the one every escaper uses.
Only `core/admin/admin_shell.gd` still uses the full-width form; it is the last
straggler, not the standard.

**Files that own an escaper** (each has one, and it is the same law):
- `core/services/chat_service.gd` (`_escape_bbcode` -- the service law)
- `ui/components/chat_ui.gd` (`_esc` -- delegates to the service law)
- `ui/components/combat_log.gd`, `ui/components/dialog_ui.gd`,
  `ui/components/waypoint_ui.gd`, `ui/admin/admin_dashboard.gd`
- `core/services/dialog_service.gd`, `core/services/quest_service.gd`
- `core/admin/player_shell.gd`, `core/admin/permission_manager.gd`,
  `core/admin/player_reporter.gd`
- `core/autoload/logger.gd`

When adding new `RichTextLabel` BBCode with user input, pass it through one of
these first -- do not write a fourth escaper. `test_xss_bbcode` asserts the
payload table cannot form a tag, that the panel and the service apply the SAME
transformation, and that both escapers are wired.

---

## Important Patterns

### Null Checks for Services
Always check if a service exists before using:
```gdscript
if NotificationService:
    NotificationService.send_to_player(player_id, message)
```

### Instance Validation
Always validate entities before use:
```gdscript
if is_instance_valid(entity) and entity.entity_id != sender_id:
    # safe to use
```

### Defensive Helper Pattern
When a helper bridges two services, prefer try-known-methods fallback:
```gdscript
func _get_peer_for_player(player_id: String) -> int:
    if PlayerManager == null:
        return -1
    for method_name in ["get_player_info", "get_player", "find_player"]:
        if PlayerManager.has_method(method_name):
            var result = PlayerManager.call(method_name, player_id)
            if result is Dictionary:
                var info: Dictionary = result
                var peer_id = info.get("peer_id", -1)
                if peer_id is int and peer_id > 0:
                    return peer_id
    return -1
```

### Godot GDScript Rules
- **`extends` must precede `class_name`** when both are present
- **Mixed indentation is fatal:** Once a file uses tabs, every subsequent line must use tabs
- **Inner class methods cannot call outer class methods** without qualification
- **`extends Control` for scene-instantiated UIs:** Use `extends Control` + manual stubs for UIPanel methods

### NPC Scene Pattern
NPC entities use `scene_path` in NPCData to specify their `.tscn`:
```gdscript
# NPCData schema
@export var scene_path: String = ""  # Path to NPC .tscn scene

# SpawnService loads the scene and configures it:
if npc_data.scene_path:
    var packed := load(npc_data.scene_path) as PackedScene
    var entity := packed.instantiate() as NPCEntity
```

### Player Spawn Signal
Use `GameManager.player_entered_world` to trigger services when a player enters:
```gdscript
# Connect in your service:
GameManager.player_entered_world.connect(_on_player_entered)

func _on_player_entered(player_id: String, character_data) -> void:
    # Give starter items, initialize player state, etc.
```

---

## Testing

Smoke tests live in `game/tests/`. Run with Godot headless:

```bash
cd game
godot --headless --path . --script res://tests/test_notification_toast.gd
godot --headless --path . --script res://tests/test_hud_integration.gd
godot --headless --path . --script res://tests/test_login_flow.gd
godot --headless --path . --script res://tests/test_auto_response_signals.gd
```

Or run a named SET. The sets are DATA in
[`scripts/testsets.conf`](./scripts/testsets.conf) -- not a list in the
runner, and not one giant default block. `smoke` is the <=90 s gate
(compile + the law lints); every other set is one area of the game. This is
the ONE parallel runner -- boots overlap `-j N`/`JOBS` at a time (default 4,
capped at 2x cores and a RAM budget), with timing-sensitive movement/terrain
probes run ALONE (JOBS=1) first so CPU contention cannot fake a result:

```bash
sh ./scripts/godot_test_runner.sh                       # smoke (<=90 s), parallel
sh ./scripts/godot_test_runner.sh --set world            # terrain/biomes/props
sh ./scripts/godot_test_runner.sh --set smoke --set ui   # compose, deduped
sh ./scripts/godot_test_runner.sh --list-sets            # what exists
sh ./scripts/godot_test_runner.sh --set ui --dry-run     # resolve, run nothing
sh ./scripts/godot_test_runner.sh --all                  # every test_*.gd
sh ./scripts/godot_test_runner.sh test_foo               # one named test
```

**Pick the set from the diff, not from habit.** `scripts/test_select.sh`
maps changed paths to the sets that can see them (`smoke` always included),
and `godot-ci.yml` uses it: a PR runs smoke + the sets its diff touches. The
diff is taken against the branch the change is FOR (`pull_request.base.sha`,
or a push's `before`), never against `staging` -- a `cairn`-based PR measured
against staging carries every commit cairn has, which selected `all` (831
tests, ~10 min) for a two-file change on every PR until T162-SYN-8FVFD. The
matrix is sized from `--count` at <=100 tests per group (max 8), so an area
set that grows fans out instead of becoming the critical path. An unclassified
path under `game/` selects `all` on purpose -- guessing narrow on code nobody
filed is how a regression ships untested. The heavy tier (the mesh soak, the
full wasm export, `[all-heavy]`) lives in `ci-nightly.yml` on a schedule and
`workflow_dispatch`. The soak is owed where it protects a promote -- mode
`full` (a push to main, a PR into main, the `full-ci` label) -- or on a
dispatch that asks for it by name (`soak: on`); an ordinary PR never pays it.
It used to key off the diff touching a mesh path, and because the groups and
the soak run in parallel that made the soak the WHOLE wall of exactly the PRs
that owed one (292 s against a 202 s slowest group, T0G34J-SYN-CN0NP).

**Two tiers: a push pays the fast sets, a promote pays the matrix.**
`scripts/testtiers.conf` is the ONE place that says which set is which, and
`scripts/test_tier.sh` is its only reader (`list`, `filter`, `--lint`). A push
and a PR pay the FAST sets -- the diff's own area, narrowed to that tier, with
`all` (a diff the selector could not narrow) becoming the tier's union instead
of every test in the tree. The FULL matrix (`all`, ~863 tests, 8 groups) is
reserved for a PROMOTE -- a PR whose base is `main`, or a push to `main` -- for
a PR carrying the `full-ci` label, and for `ci-nightly.yml`. The plan job says
which mode it chose (`[ci] mode: fast|full|explicit`), and the gate summary
repeats it, so a green check never hides which tier paid. Why: measured on
2027-01-02, one push selected `all` and ran 863 tests in 8 groups for **14m45s**
of wall time for a change that touched three scripts; the fast union is 389
tests in 4 groups, and a single-area diff is a smoke run (~3m30s). A lane that
touches a full-tier area and wants it BEFORE the promote adds the `full-ci`
label (or runs the set locally) -- that is the deliberate trade, not an
oversight: the deep areas are paid for at the promote, once, instead of on
every commit. `--tier fast|full` on `test_select.sh` is the human-facing form
of the same decision, and `test_tier.sh --lint` fails when a set is filed in
neither tier or in both, so a new set cannot be silently free.

**A client cap is measured over ONE FULL PASS, and a sliced tick is not a
sample.** `mesh_shard.gd` derives the soak's client cap from a measured
per-client cost. #488 took that cost as the MAX of the full-load tick samples,
and the 6x100 rung at `db20d6bc` measured `tick_us_per_client_max`
75/604/129/448/582/276 us/peer: `cap_derived` 512/82/387/111/85/181 against
`expected=100`, so four healthy shards were called too small while every tick
p99 stayed at 4100 us with 0/7480 over the 50 ms budget. Patching it to the
p99 of those samples still failed (600 us/peer) -- because the broadcast
SLICES under a wall budget, and one slice's fixed overhead divided by the few
peers it visited projects as a per-peer cost the whole set never pays. The
sample is now one COMPLETE pass (bundle + broadcast summed over the ticks that
carried it, over the clients it served), and the cap is the p99 of those
applied to the budget; `full_passes` says how many were measured. This is the
question the tick-p99 law cannot answer under slicing: deferring keeps any
tick short, so a shard whose pass costs 55 ms for 100 clients derives 90 and
fails there and nowhere else. `test_shard_client_capacity` legs F/G pin the
wiring and both directions. T0G08Q-SYN-6515B.

**A test nobody registers is a test nobody runs.** `--lint-sets` is the
coverage gate (plan-only, no Godot, seconds): every runnable test on disk --
a SceneTree script, directly or through the playthrough entry seam -- must be
in a set or pinned in `[untriaged]`, every name a set declares must resolve,
and a `[untriaged]` entry that a set now names is STALE. The ratchet is the
point: legacy debt is pinned by name so new debt is refused, and promoting a
test means deleting its line (the count only goes down). 183 tests were
outside every set when the gate landed. `godot-ci.yml` runs it in the `plan`
job, so a PR that adds a test without filing it fails in seconds instead of
never.

**`--set untriaged` is refused (exit 2).** The ratchet is a pin list, not a
runnable suite -- it holds play sessions, two-peer harnesses and benchmarks
that cannot pass as tests. `test_select.sh` does not count it as an owning set
either, so touching a pinned test selects only its real area instead of the
whole ratchet. Run a pin by name when you are working on it.

**GODOT_BIN is honoured.** The runner resolves the engine once
(`GODOT_BIN`, default `godot` on PATH) and exports it to the xargs workers.
The docs promised this knob for months while the script hard-required `godot`
on PATH, so a host that followed the docs got "godot not on PATH".

**How CI fans out.** The workflow has a `plan` job that resolves the selection
and emits `--groups N` (`godot_test_runner.sh --groups N` prints a JSON
matrix); a `test` matrix job then runs one group per runner. The matrix is
sized from the COUNT -- `PER_GROUP_FAST=50` on a PR or push,
`PER_GROUP_FULL=100` on a promote, capped at `MAX_GROUPS=8` -- so the narrow
tier buys wall time with runner minutes (free on a public repo).

**The DEAL is by measured cost, because a run's wall is its slowest group.**
Round-robin by count is only fair when every test costs the same: eight
50-test groups measured 96 s to 208 s on one run, so the run paid 255 s for a
205 s average. `scripts/testcosts.conf` is a measured weight list (868
entries, whole seconds, the MEDIAN of several runner logs -- `python3
scripts/test_costs.py from-log <log> [more...]`; the runner prints
`PASS <name> <n>s`), and `--groups` deals longest-first, each test to the
lightest group, and hands each group its OWN tests longest-first too (the
group is fed to `xargs -P4` in order, so a 145 s test that arrives last is a
145 s tail on one core). A test with no entry costs the table's median, so a
new test is typical, not free.

Measured on the fast tier: slowest group 208-255 s -> 191-206 s, run wall
4m12s-4m42s -> 3m39s-4m13s. **It is a WEIGHT LIST, never a gate** -- a stale
entry mis-balances a group and never fails a run, no per-PR edit is owed, and
with no table or no `python3` the splitter falls back to round-robin.
`python3 scripts/test_costs.py --self-test` pins its laws in the plan job (even
dealing, a monster test standing alone, the median default, every test exactly
once, longest-first inside a group, determinism).

**A static table cannot control a SLOW RUNNER.** Equal predicted weights still
produced group test-times of 419 s to 712 s across one run (0.79x to 1.35x of
prediction), and the spread moves run to run: that is per-runner speed jitter,
correlated within a job, not a bad deal. So the deal removes the avoidable
half and nothing more; the tail at eight jobs is the slowest of eight draws and
lands ~3m40s on this tree. Closing the last 20 s means more groups (10-12) or a
narrower fast tier, not a better table.

`smoke` + one area stays a SINGLE job -- setup (checkout, Godot download,
warm import) is ~47 s per job, so splitting a short run costs more than it
saves. `workflow_dispatch` takes `sets` and `groups` inputs for a manual
full or partial run.

```bash
scripts/test_select.sh                    # sets for this branch vs origin/staging
scripts/test_select.sh --explain          # say why each set was picked
```

**Adding a test means filing it in a set.** A test in no set never runs in
CI. Then `node scripts/gen_fleet_packs.mjs` (idempotent) so the fleet packs
stay derived from the same file.

**Locally, run the suites you touched -- the PR runs smoke + that area.** A
full `--set all` pass is 10-13 minutes of four concurrent Godot boots plus the
playthrough driver, which is the heaviest thing this sandbox does; the owner's
standing instruction (2026-12-02) is to leave the full run to `godot-ci.yml`
and keep the local loop on the touched suites plus any gate the change could
move. The runner is still free to use -- it is the long full sweep that is
CI's job.

Or run all tests via Docker (see [DEPLOY.md](./DEPLOY.md)):

```bash
docker run --rm -e START_MODE=test synmergia
```

| Test | Coverage |
|------|----------|
| `test_notification_frame.gd` | NotificationService frame (context, kind, dedupe) |
| `test_notification_toast.gd` | NotificationService → TooltipManager.show_toast() end-to-end |
| `test_hud_integration.gd` | HudIntegrator handlers, NotificationService → CombatLog |
| `test_login_flow.gd` | Account + login + character flow |
| `test_auto_response_signals.gd` | AutoResponseService signals and ActionType enum |
| `test_islands.gd` | Core island logic (island_poc.gd) |
| `test_e2e_flow.gd` | End-to-end account flow |
| `test_notif_migration_*.gd` | Notification migration tests |
| `test_acts_service.gd` | ActsService: door_opened consumer, gate/fill/fence logic, voice-law check, almanac watch button, Chronicle panel, DictStore round-trip (int keys normalized on load -- JSON stringifies them) |
| `test_mysteries.gd` | Chapter-gated mysteries: data shape, gate-before-answer ordering, derived sky-code + tally answers, per-player solved ledger + reboot round-trip, TitleService reward |
| `test_audio_service.gd` | AudioService: WAVs load, pool built, unknown names rejected, round-robin advances (structural only -- headless has no audio device) |
| `test_daily_quest.gd` | quest_watch_the_sky: RECORD_INSIGHT credit per player, turn-in, REWARDED-daily reset at the sky day boundary, full re-earn loop |
| `test_blessed_mark.gd` | Blessed-class motif: sigil truth (earn-gated), GM-gold distinctness, mote-ring visuals, transition toast, title composition order |

> **Note:** `--script` mode does not pre-load autoloads. Resolve them via
> `root.get_node_or_null("NotificationService")` rather than the bare identifier.

### Test structure

Tests live in two places:

- **`game/tests/`** — smoke tests for one system each
  (login flow, notification dispatch, etc.). These run the full
  game boot and exercise real autoloads.
- **`game/tests/adapters/`** — unit and integration tests for
  the storage adapter layer. Do not require the full game boot;
  instantiate `AdapterRegistry` and backends directly.

A typical test file uses the `SceneTree` pattern:

```gdscript
extends SceneTree

func _init() -> void:
    var ok := true
    if not _test_basic_crud():
        push_error("FAIL: basic_crud")
        ok = false
    quit(0 if ok else 1)

func _test_basic_crud() -> bool:
    var store := MemoryPersistenceStore.new()
    # ... actual test ...
    return true
```

Run with `godot --headless --path . --script res://tests/test_foo.gd`.
Exit code 0 = pass, 1 = fail.

For adapter tests, use the same pattern but reference backends
through the registry:

```gdscript
extends SceneTree

func _init() -> void:
    AdapterRegistry.register("default", MemoryPersistenceStore.new())
    var store: PersistenceStore = AdapterRegistry.get("default")
    # ... exercise store ...
    quit(0)
```

When adding a new adapter backend (e.g., a new database), add a
test in `game/tests/adapters/` that:
1. Constructs the backend
2. Runs CRUD against `MemoryPersistenceStore` (the reference)
3. Verifies the new backend returns the same results

Do not test against the live database in unit tests; spin up a
test container or use the memory backend as the oracle.

### The playthrough slices

The four `playthrough_{core,shop,progress,social}` slices and their harness were
removed before the world reseed. They booted the real globe and drove live
input, which cost 20-35 s each and depended on the old spawn content. Cover
the same laws with focused tests that do not walk the world.

**The vertical slice is a different family, and it is ALIVE** (corrected
2026-12-30, T0G06V-SYN-VPQ1A): `play_vertical_slice` (917 lines: quests, shop,
craft, a level-gated door, an instance boss, death and respawn, a class skill),
`play_world_loop` (the body half: physics, input, a mounted skeleton) and
`play_dungeon_run` (two live rooms, two wardens, one payment) all run
**headless** in 25-59 s and live in `[world-slow]` (nightly / on demand), not
the PR gate. They were pinned as `[untriaged]` with no reason and never ran, so
two drifts hid there: the vertical slice's door leg compared the hero's ROOM id
to the destination ZONE id (an instanced dungeon can never match), and the prop
facade had lost four wrappers and one constant. A playthrough receipt is only a
receipt if a set runs it -- and a room id is not a zone id.

### Adapter layer overview

Services should NEVER touch Postgres, Redis, or any storage
backend directly. They go through `AdapterRegistry`:

```gdscript
# In a service:
var store: PersistenceStore = AdapterRegistry.get("accounts")
await store.put(player_id, account_data)
var data = await store.get(player_id)
```

The registry returns a `PersistenceStore` (memory, Postgres, or
any other impl) based on boot configuration. See
`labs/prd-db.md` §3-5 for the full spec.

---

## Key Godot Rules

1. **Entity autoload is REQUIRED:** `Entity` must be in the
   `[autoload]` section BEFORE `RegisterTypes`. The parser needs
   `Entity` to be a known type when RegisterTypes walks the type
   tree. (Same logic for `AdapterRegistry` and `BackendFactory`:
   they must come before any service that uses them in `_ready`.)

2. **`load()` vs `preload()` vs `class_name.new()`:** pick by use
   case, not by habit.

   ```gdscript
   # Use class_name + .new() when the class is registered globally
   # (preferred for non-autoload, frequently-instantiated types):
   class_name SkillBook          # in res://core/schemas/skill_book.gd
   var book := SkillBook.new()   # works at parse time

   # Use load() + .new() when you do NOT want class_name globally
   # registered (e.g., to avoid an autoload/class_name collision,
   # or to load lazily at runtime):
   var script := load("res://core/schemas/skill_book.gd")
   var book = script.new()

   # Use preload() + .new() only when the file is constant
   # (resource path hard-coded) AND has class_name. Otherwise
   # use load(). Mixing these causes "Identifier X not declared"
   # parse errors.
   ```

3. **`extends` must precede `class_name`** in any file that has
   both. The parser reads them in order; if `class_name` comes
   first, the parse fails.

4. **Tabs only, in GDScript files.** Once a line uses a tab, every
   line in that scope must use a tab. `.editorconfig` is supposed
   to enforce this, but copy-paste from the web and shell heredocs
   frequently introduce spaces. When in doubt, run
   `cat -A file.gd | head -20` — tabs render as `^I`, spaces as ` `.

---

## GDScript 4 Gotchas

Common mistakes agents make with GDScript 4.7.2:

```gdscript
# Scene instantiation — use instantiate(), NOT .instance()
var instance := preload("res://scene.tscn").instantiate()  # Godot 4
var instance := preload("res://scene.tscn").instance()     # Godot 3, breaks in 4

# Script instantiation — load() vs preload() vs class_name
# See "Key Godot Rules" #2 above for the full decision tree.
var book := SkillBook.new()                              # class_name registered
var book := load("res://schemas/SkillBook.gd").new()     # runtime, no class_name

# Node removal — use queue_free(), NOT free()
instance.queue_free()  # safe, deferred
instance.free()        # can break children cleanup

# Null checks — always validate with is_instance_valid()
if node != null and is_instance_valid(node):  # safe
if node != null:                              # can hold stale references

# String formatting — both work in 4.7.2; pick one and be consistent
var msg := f"Hello {name}"   # f-string (Godot 4+, recommended for new code)
var msg := "Hello %s" % name # old style, still works
var msg := "Hello {0}".format([name])  # also works, rarely used

# Reserved keywords — `class_name`, `signal`, `func`, etc. cannot
# be variable names. Use `char_class_name`, `signal_name`, etc.
var class_name := "warrior"   # PARSE ERROR
var char_class_name := "warrior"  # OK
```

### New 4.7.2 strictness (the things that broke during the parse-error cascade)

- `Resource.get(key, default)` default arg was removed. Use
  `if resource.has(key): resource.get(key)` or
  `resource.get(key, null)` then null-check.
- Type inference on ternary requires explicit type. Use
  `var x: T = a if cond else b` not `var x := a if cond else b`.
- `class_name`, `signal`, `func`, `var`, `const` are reserved
  variable names. Rename to `char_class_name` etc.
- `assert(cond, "msg")` in release builds compiles to no-op; use
  for invariants only. For runtime checks that must run in
  release, use explicit `if not cond: return` or push to a logger.
- `await get_tree().process_frame` in `_ready()` is a valid
  way to defer past the autoload order; cheaper than
  `call_deferred` for one-shot deferred work.
- **Don't grep the horcrux.** `horcrux/*.svg` stones are one ~800 KB
  line of base64 ciphertext; a ripgrep-style match echoes the whole
  wall and starves the search result budget. They are listed in the
  repo-root `.ignore` (which search tools honor and git does not --
  the stone stays tracked and committed). If you must inspect the
  stone, use `vant horcrux inspect horcrux/<file>.svg` or read the
  README, never text search.

## Lane working rules -- four, every round, on every box

A lane lost a whole round when its sandbox died mid-way with the work only in
that sandbox. These are the rules that make that cost a re-clone instead of a
round. They are not advice; a lane that skips them is the lane that repeats it.

1. **Push before you gate.** Commit and push the branch as soon as the first
   small piece builds -- BEFORE running a gate, not after it goes green. Run
   `git ls-remote --heads origin <branch>` first: if the branch is already
   there you are adding to it, and if it is not, that first push is the thing
   that survives a dead sandbox. `git push` needs no extra setup (the sandbox
   provides the credential helper); a hook that fails is a cause to fix, never
   something to bypass with `--no-verify`.
2. **One gate set at a time, with limited jobs, and no full sweep.** A lane box
   runs `JOBS=2 sh scripts/godot_test_runner.sh --set <area>`, one set at a
   time. Two boots are ~1-1.5 GiB each; the runner's own cap is
   `min(2 x cores, RAM/1536)`, which is 8 on a 4-core/16 GiB box, and letting
   it choose is how the box OOMs. The full `--all` sweep is NOT a lane's job:
   `godot-ci.yml` fans it out and `ci-nightly.yml` owns the heavy tier. A lane
   runs the sets its diff can move, plus any gate the change could break.
3. **Never run the same set twice to get a pass.** A red that goes green on a
   re-run is a bug in the TEST, and re-running it teaches the lane that the
   gate is noise -- which is how "merged with weaker evidence" starts. Reproduce
   it deterministically first (a widened window, a shortened timer, a stubbed
   predicate), fix the test, and record what proved the fix. The two worked
   examples are in
   [`labs/reports/T162-SYN-8FVFD_CI_SPEED.md`](./labs/reports/T162-SYN-8FVFD_CI_SPEED.md).
4. **Stop a command that hangs past a few minutes, and report it.** A blocked
   foreground command reads to the client as a lost sandbox. Kill it, say what
   it was doing, and move on. A long run belongs in the background with its
   output in a file -- `sh scripts/godot_test_runner.sh --set ui > /tmp/ui.log
   2>&1 &` -- polled, not held open.

## Session hygiene (the 2026-10-13 disk-full incident — read this)

### Push to GitHub early and often

One working-tree-only incident cost a full day of terrain law work:
the file existed ONLY in the sandbox when the disk filled, and
`git checkout HEAD` restored a much older era. The law now:
- If it has been **a couple of hours** since the last push, push.
- After any sizeable law/battery step goes green, **commit and push
  immediately** — don't batch three turns' work into one uncommitted
  wedge. The sandbox provides `GITHUB_TOKEN`; nothing manual is needed
  and running `git push` normally is the whole job. (Do NOT use
  `--no-verify` to get past a hook — if a hook fails, fix the cause;
  see the Git LFS note below.)
- **The repo is public (since 2026-11-14).** Actions minutes are free, so
  the old "staging saves the bill" rationale is gone; the staging-first flow
  stays because staging is the integration/review branch, and `main` is
  promoted from it.

  ### staging mirrors main automatically (learned 2026-11-27)

  - **`.github/workflows/staging-ff-sync.yml` fast-forwards staging to main**
    on every push to main, so a promotion no longer leaves staging one behind.
    Ported from tresridge, where the lane already did this; synmergia did not
    have it and staging had to be pushed by hand after each promote PR.
  - **A failed sync job is information, not noise.** The push is ff-only by
    refspec (`origin/main:refs/heads/staging`), so the job fails exactly when
    staging holds a commit main lacks. That is a real divergence - do not
    force-push it away; find the commit that landed on staging and promote or
    revert it.
  - **A promote PR's head IS staging**, so `gh pr merge --delete-branch`
    deletes the permanent branch. The workflow's `delete` trigger restores it
    at main, but the flag should still be omitted. Only a repo ruleset can
    actually prevent the delete.
  - **A squash promote breaks the mirror, and the fix is a reset, not a merge.**
    The promote commit on `main` is a squash, so staging's commits are not in
    main's history and the ff-only sync job fails on every subsequent push to
    main (it had been failing for several rounds). At that moment the two trees
    are IDENTICAL -- confirm with `git diff --stat origin/main origin/staging`
    being empty -- so point staging at main's tip with a
    `--force-with-lease` push. Nothing is lost because nothing differs. Do this
    right after the promote, before the `game.pck.hash` commit re-triggers the
    lane, and it then fast-forwards cleanly.
  - **The lane needs the file on `main` to exist at all** - GitHub registers
    workflows from the default branch only. It does not appear in
    `gh workflow list` until it is promoted, which is why it must ride a
    promote PR rather than sit on staging.

### A CI cache may only hold UNTRACKED sidecars (learned 2026-12-30)

- **`godot-ci.yml` caches `game/**/*.import` beside `game/.godot`, and a
  near-miss restore SHADOWED tracked files.** 25 of those `.import` files are
  tracked and carry policy (`compress/mode=2`, mipmaps, `normal_map=1`: the 15
  terrain skins from R4, the 10 grain tiles from T108). The exact cache key is
  `hashFiles('game/**')`, which any game change busts, so the common path is
  `restore-keys` -- a PREFIX match that hands back a cache made BEFORE a policy
  landed. The checkout's files were silently replaced by lossless ones and
  `--import` then saw them as valid and left them alone, so
  `test_grain_texture_import` was **green locally, green in a fresh worktree,
  and red only in CI** (#490).
- **The fix is a step after the cache restore, in every job that caches:**
  `git checkout -- '*.import' '*.uid'`. The CHECKOUT is authoritative; the
  cache may only fill in the untracked sidecars. A re-import follows by itself
  -- flipping the policy rewrites `dest_files` from `*.s3tc.ctex`/`*.etc2.ctex`
  to a plain `.ctex`, so the restored `.import` names a dest the stale cache
  does not have.
- **Reproduce a CI-only red by clobbering the file, not by re-running.** Copying
  the pre-policy settings over the 10 grain `.import` produced the same three
  FAILED lines and the same `bad` lists as CI in one command; `git checkout --`
  restored them and the same test went 13/0. A gate is honest only if the tree
  it reads is the tree in git.
- **A push that touches only docs or workflows does NOT re-trigger
  `Godot Tests`** (push runs are path-filtered to `game/**`, `scripts/**` and
  the workflow file itself; `pull_request` is not filtered, but an agent-token
  synchronize may create no run at all -- see the 2026-12-01 note). After a fix
  that lives in `.github/workflows/`, dispatch it:
  `POST /actions/workflows/godot-ci.yml/dispatches {"ref": "<branch>", "inputs": {"sets": "all"}}`
  -- that run's green check is what makes the PR's required check green on the
  real head.

### An agent-opened PR may show NO CI at all (learned 2026-12-01)

- **A green tick on an agent PR can mean "nothing ran".** PRs #178/#179 showed
  exactly one check, `Cloudflare Pages`, and **zero** `Godot Tests` runs --
  despite touching `game/tests/**`, `game/ui/**` and `scripts/godot_test_runner.sh`,
  all of which match `godot-ci.yml`'s `paths`. `actions/runs?branch=<pr-branch>`
  returned `[]` for both, while `staging` fired all four workflows normally.
- **Cause: GitHub suppresses workflow runs for events raised by the default
  `GITHUB_TOKEN`.** An agent that pushes a branch and opens the PR with that
  token produces a `pull_request` event that creates no run. A human's PR, or one
  opened with a PAT/OAuth token, runs normally. The suppression is silent, and
  it is INVERTED from intuition: the most automated PRs are the least verified.
  `Cloudflare Pages` still runs because it is an external GitHub App, not an
  Actions workflow -- so one green check is not evidence that anything tested.
- **The rule: before merging an agent-opened PR, run the default set yourself**
  and say so in the merge/PR. Both a11y PRs added a test AND registered it in
  `DEFAULT_SET`; that test had never executed anywhere, so the check was
  vacuous. `sh scripts/godot_test_runner.sh <new_test>` is the whole fix.
- **Do not conclude the triggers are broken.** Check the run history first
  (`actions/runs?branch=...`). A paths filter that looks wrong is usually an
  event that was never raised. Tracking issue: #198.

### This clone fetches `staging` only -- `origin/main` is a frozen ref (learned 2026-12-03)

- **The clone's fetch refspec covers staging and nothing else.** `git config
  --get-all remote.origin.fetch` returns
  `+refs/heads/staging:refs/remotes/origin/staging` (a single-branch clone).
  So neither `git fetch origin` NOR `git fetch --prune origin` can ever move
  `origin/main`: it keeps whatever value it was given once (here `431e2009`,
  #220) while the branch moved on. `--prune` only deletes refs -- it does not
  widen the refspec, which is why an earlier version of this note was wrong.
- **What a stale `origin/main` looks like:** main behind staging, with the
  promote merge commits reachable from `origin/staging` but not from the local
  `origin/main` -- exactly the signature of a force-pushed-backwards main. I
  wrote that into a PR body (#238) before the API's own `base.sha` said
  otherwise. Twice in one round, the stale ref fooled a "main did not move"
  reading immediately after a successful merge.
- **Move it explicitly, or widen the refspec once:**

  ```bash
  git fetch origin refs/heads/main:refs/remotes/origin/main   # once per need
  git config --add remote.origin.fetch '+refs/heads/main:refs/remotes/origin/main'  # permanently
  ```
- **Trust the server over your refs.** `GET /repos/<owner>/<repo>/branches/main`
  (and `/branches/staging`) reports the real tips; when it disagrees with
  `git rev-parse origin/main`, the ref is stale, not the branch. A PR's
  `base.sha` is the same kind of evidence.
- The promote flow itself is sound: a merge commit plus `staging-ff-sync.yml`
  leaves `main == staging`, which is what #238 (`983bad6a`) and #243
  (`caed232f` -> `6e71fac0`) both produced.

### The sandbox OOMs on a big `--all` run (read before blaming the code)

"Sandbox no longer available" mid-round is usually the box dying, not the
project. The most likely cause here is the test runner's own parallelism:

- A worker is a **full Godot boot**, measured at **~1-1.5 GiB peak**
  (`MEM_PER_JOB_MB=1536` in `scripts/godot_test_runner.sh`).
- The cap is `min(2 x cores, MemAvailable / 1536)`. On the default cloud
  sandbox (**4 cores, 16 GiB**) that is **JOBS=8** -- about 12 GiB of Godot
  plus the agent server and code-server. `--all` at that width is a coin
  flip on an OOM kill, and an OOM kill reads to the client as a lost sandbox.
- So: run `--all` with `JOBS=2` in a sandbox (`JOBS=2 sh
  scripts/godot_test_runner.sh --all`), and prefer the sets (`--set ui`,
  `--set smoke`, `--set agent`) for the normal loop. Start a long run in the
  background with its output redirected to a file and poll the file
  (`sh scripts/godot_test_runner.sh --set ui > /tmp/ui.log 2>&1 &`) rather
  than holding one command open for minutes: a blocked foreground command is
  the other way a round "crashes".
- The other classic is disk: see the 2026-10-13 incident above, and check
  `df -h` before any large write.

Nothing here changes the fix discipline: **push early and often** (previous
section), so a dead sandbox costs a re-clone, not a day.

### Bound the logs

Probe/test stdout goes to /tmp and is regenerable — but it must
never be allowed to pile up:
- The test runner caps any single log file at 256 MB (`ulimit -f`):
  a runaway logger dies with SIGXFSZ (the test fails visibly, the
  disk survives) instead of eating the workspace.
- The runner sweeps `syn_*` logs older than a day at startup.
- **The aggregate is bounded too (`LOG_BUDGET_MB`, default 512).** A
  per-file cap is not a budget: a sweep writes one file per test, so 858
  names could hold 858 x 256 MB. At startup the runner now drops the
  oldest `syn_*` logs until the whole set is under the budget.
- Probes log per-CHECK, never per-tick/per-frame. A frame-loop
  print inside a headless probe is a disk bomb.
- Before any multi-hundred-KB file REPLACEMENT, check `df -h`. A
  failed str_replace mid-write once truncated the source file the
  check-out later had to restore.
### A cross-shard move is ONE law, and the memory bus skips the publisher (2027-01-01)

- **`CoordinatorService.handoff_player(player, from, to, reason)` owns every
  cross-shard move.** The caller NAMES the source it expects, so a stale
  caller cannot move a player another shard now owns; the target must be
  online, because a handoff into a dead shard strands the player. Refusals are
  named and counted (`empty_ids`, `no_player`, `source_mismatch`, `same_shard`,
  `target_offline`) and read back through `get_handoff_stats()`. The move is
  ONE roster row, one count each way, and `player_shard_changed` +
  `player_handoff` + the HLC-stamped `player_migration` event.
  `assign_player_to_shard` routes its MOVE case through the same law -- two
  doors that each do their own counting is how a player ends up owned twice.
- **A handoff moves ROSTER ownership, not a socket.** The routed stream follows
  the new owner; the client's connection still belongs to the shard they
  joined. So a shard can legitimately RECEIVE traffic for a player it no longer
  owns, and the mesh harness's "no same-source delivery" law only holds on a
  rung that never hands off. Seat migration is a transport problem, not a
  roster one.
- **`MemoryShardBus.publish` skips the PUBLISHER**, so a single-identity test
  that publishes and polls the same topic reads nothing (`routed=0 dropped=1`
  -- it looks like a routing bug and is not). Give the test two peer identities
  (`set_self_id("shard_a")` / `("shard_b")`, both `subscribe(shard_topic(id))`
  over the shared process store): that is the memory bus's documented shape,
  and it makes "the route landed on shard_b" a real delivery.
- **The autoload compile closure ceiling moves with the MEASURED size, and the
  margin is the point.** The handoff law pushed the closure to 129,044 against
  a 129,000 ceiling and `test_autoload_audit` reded on cairn itself. Two things
  happened, in this order: the law was rewritten tight (129,044 -> 128,998 --
  one-line returns, compact ledger dicts, the "why" in this file and the report
  rather than the source), and then the ceiling was set to 129,100 with the
  reason written beside it (#548). The gate exists to catch a UI tree slipping
  back into boot, not to absorb one, so it may follow a real feature -- but
  never by enough to swallow a screen: T097's lever for a rare-path script is
  `load()` at first use, not a bigger number.
- **A gate that reads an end-of-run sum can pass vacuously.** The roster
  "counted exactly once" leg summed shard `player_count`s after the shards had
  unregistered -- 0 == 0. It samples per TICK now (`roster_mismatch_ticks`,
  `roster_sum_peak` in `mesh_coordinator.gd`), and the load rung proves it on
  100 clients: `sum_peak=100 == roster_peak=100`, 0 mismatched ticks, 300 live
  handoffs, 0 refused, 119,990 routed, 0 dropped, memory flat over ten minutes.

### Lane budgets: the numbers a heavy round runs under (measured 2027-01-01)

A round that crashed its sandbox three times has one question to answer
before it runs anything heavy: what does the box actually have, and what
does the work actually cost? Measured on the default cloud sandbox
(4 cores, 15.99 GiB, **no swap**):

| thing | measured |
|---|---|
| light full-game boot (`test_ui_theme`) | **267 MiB** peak RSS, ~6 s |
| heavy playthrough (`play_vertical_slice`) | **1901 MiB** peak RSS, ~61 s |
| mesh scale rung 6 shards x 100 real clients, 30 s | **927 MiB** total (coordinator 114 + 6 shards 691 + guests 122), tick p99 4.2 ms, 0 dropped |
| one full `--all` sweep at the runner's old default width | 8 concurrent boots x 1901 MiB = **14.9 GiB** |

So the scale harness is NOT what kills a box; **concurrent full-game boots
are.** Two defects let that happen and both are fixed in
`scripts/godot_test_runner.sh`:

- **`JOBS=N` in the environment was IGNORED** (only `-j N` was read), so the
  lane rule "`JOBS=2 sh scripts/godot_test_runner.sh --set <area>`" silently
  ran the 4-wide default. `JOBS` is now the knob it always claimed to be.
- **The per-worker memory figure was 1536 MiB, under the measured 1901 MiB
  peak**, and the width cap was `2 x cores` = 8. The budget is now
  `MEM_PER_JOB_MB` (2048) with `MEM_RESERVE_MB` (3072) left for the agent
  server and page cache, so this box derives **5**, not 8, and says so:
  `[runner] JOBS 8 > RAM budget (5 x 2048 MiB + 3072 MiB reserve of 13615 MiB), capped`.

For anything that is NOT the runner -- a scale harness, a wasm export, a
Blender pass, a soak -- run it through `scripts/lane_guard.sh`, which sets the
limits this repo learned the hard way and kills a run that breaks them:

```bash
sh scripts/lane_guard.sh check                       # cores, RAM, disk, leaks, log volume
sh scripts/lane_guard.sh run --label soak --rss-mb 8192 -- sh scripts/mesh_scale_harness.sh
sh scripts/lane_guard.sh prune --max-mb 256          # regenerable logs, captures, lane logs
sh scripts/lane_guard.sh reap                        # kill leaked harness trees
```

What the guard enforces, and why each bound exists: `ulimit -f 262144` (a
256 MB log dies visibly instead of filling the disk), `ulimit -c 0` (core
dumps would be GBs -- note a SIGSEGV writes NO core here anyway, `/` is not
writable by the agent, so the disk-fill theory for a lost sandbox is dead),
a hard RSS wall (`--rss-mb`, default 8192) and a disk floor (2 GiB) that kill
the tree by name, `setsid` + `pkill -g` so a kill takes the children, and a
refusal to start when the box is already over budget. It prints the numbers it
used so a receipt can quote them.

- **The CONVERSATION is the biggest log, and nothing here bounds it.**
  Every load writes a `full_state` snapshot of the whole agent config
  (~11.6 MB once this repo's skills are in it), so one 33-day thread
  reached 2.19 GB -- 86% of it those snapshots, written 324 times. That
  thread died over and over with "sandbox no longer available" and no
  error inside its own log, because the death is orchestrator-side. Keep
  a conversation per round and let this file carry the state.
- **`file_editor` echoes the WHOLE file back after every edit.** Editing
  a 1.8 MB board costs 1.8 MB of conversation per edit; 129 such edits
  put 52.5 MB into one thread. Append with a heredoc (`cat >>`) and keep
  `labs/TASKS.md` small -- the bulk belongs in `TASKS_ARCHIVE.md`.

### The 5.7 s boot is a DEV-MODE filesystem scan, not autoloads (learned 2026-12-21)

Measured with `Time.get_ticks_msec()` probes: the main loop initializes at
**~5.3 s** and autoload #1 (`AdapterRegistry._ready`) fires at **~5.53 s**, so
the whole cost is BEFORE any of our code. An empty project boots in **167 ms**;
this one takes **5294 ms** to the main loop, so ~5.1 s is the project's own
engine-side filesystem/import scan (394 `.import` assets, 1298 `.tres`,
1375 `.gd`; a warm `--import` is 8.7 s).

- It is a DEV-MODE artifact. An EXPORT packs `res://` into a `.pck` with an
  in-memory index, so the shipped client does not do the slow directory scan.
- **Lazy-loading autoload preloads does NOT reduce it.** Making `SpawnService`'s
  five non-type preloads lazy (`EnemyScript`/`EnemyAIScript`/`ContentPacks`/
  `ZoneSpawner`/`ZonePins`) changed boot by **0 ms** -- the scan happens before
  autoloads. Do not spend a round on that; it is measured dead.
- Autoload script parsing is only ~260 ms (#1 at 5.53 s -> #113 at 5.79 s);
  `DataService.load_all_data` is 227 ms. The steady-state tick is 0-1 ms at 8
  bodies / 60 fps. None of these is the boot.
- The asset footprint is all USED: terrain textures load by convention
  (`globe_clipmap.gd` `"res://data/textures/terrain/%s.png" % slot`), music by
  `AudioService`, models via `ModelData`. `data/art/screenshots/` is
  `.gdignore`d and `game/captures/` is gitignored, so neither is in the bill or
  the scan. The web-bill lever is texture COMPRESSION, not deletion.


### Terrain textures: 512 is a TESTED contract, and `.import` is untracked (learned 2026-12-21)

- The terrain skins (7 albedo + 7 normal + detail_n) are 512x512 and
  `test_terrain_splat_skin.gd` ASSERTS `get_size() == Vector2(512, 512)`. They
  are 15 of the ~5.9 MB committed texture footprint (inside a ~25.5 MB pck),
  all imported `compress/mode=0` (LOSSLESS = uncompressed RGBA in VRAM) with
  `mipmaps/generate=false` -- mips are minted at runtime in
  `globe_clipmap._bind_skin_array`, so the pck deliberately stores no mips.
- The shader tiles them at `u_tile_meters = 6.0` (~85 px/m at ground), which is
  generously oversampled, BUT downscaling to 256 drops the tested 512 contract:
  it is a DESIGN change (update the test + accept a softer close-up), not a
  free win. Do not "just downscale" -- the test fails 14 legs, and that is right.
- **The bill/VRAM lever IS VRAM compression, and R4 spent the policy call**
  (corrected 2026-12-30, T0G06V-SYN-VPQ1A -- this bullet used to say the lever
  was "BLOCKED by `.gitignore`"; it is not blocked any more). The 15 terrain
  `.import` files ARE tracked, each at `compress/mode=2` +
  `mipmaps/generate=true`, so the policy travels with the tree instead of being
  regenerated lossless on CI; `.gitignore` re-includes them explicitly. The web
  preset additionally forces `vram_texture_compression/for_desktop=true,
  for_mobile=false`. `test_terrain_texture_import` is the gate: it reads the
  tracked `.import` files, asserts the S3TC/RGTC variants and the normal-map
  flags, and binds the real clipmap skin material to prove the arrays are
  compressed and under 5 MB. It is headless and clock-free, so it runs in
  `[world]` on every PR -- it was pinned and never ran until T0G06V-SYN-VPQ1A.
- Net: boot AND textures are already deliberate/optimal. The real frame-rate
  lever is the render path (draw calls, grass band, shader cost), which needs a
  real-GPU / web measurement, not headless.


### The web-vs-native quality switch is the EXPORT PRESET, not code (learned 2026-12-21)

The browser ships a corner-cut texture set; a native release can re-enable full
GPU polish. That switch already exists and is per-export-preset:

- **Texture quality** = `vram_texture_compression/for_desktop` under a preset's
  options (`game/export_presets.cfg`, TRACKED). `true` re-imports 3D textures as
  VRAM-compressed AT EXPORT (lossy BC; ~-30% pck, ~-65% VRAM on the terrain set)
  = the browser cut. A native preset leaves it off so textures keep their
  `.import` mode (Lossless) = full-quality polish. The per-texture `*.import` is
  untracked on purpose, so THIS preset split is the one durable place the trade
  lives. Current: Web + Web Default `true`; Linux `false`/absent (polish).
- **Runtime quality** = `QualityTier.auto_select(width, height, is_mobile)`
  (canvas pixels + the OS mobile hint). It is NOT web-specific -- a big native
  window already lands on HIGH, a small one on MEDIUM/LOW; grass density, detail
  relief and shader tier read `QualityTier.mult(family)`.
- **The gate:** `test_export_texture_quality.gd` (in `[smoke]`) parses
  `export_presets.cfg` and fails if a Web preset stops forcing compression, or a
  native preset starts forcing it -- so a release edit cannot silently ship a
  compressed native build (or an uncompressed web one). Negative control proven.
- To change a release: flip `vram_texture_compression/for_desktop` on that preset
  (one line). A NEW native preset must omit it (or set false).


### Terrain tiles stream from R2 on web, load locally on native (#342) (learned 2026-12-21)

- The 14 terrain skins are the web pck's largest content. The WEB presets
  EXCLUDE `data/textures/terrain/*` from the pck; the client fetches each tile
  from the Function (`/game/terrain?tile=<slot>[_n]` -> `functions/game/terrain.js`
  -> R2 -> the bundled `dist/game/terrain/` fallback the vite copy fills). Native
  presets keep the tiles and `_bind_skin_array` loads them from res:// as before.
- The split is in `globe_clipmap.gd`: `_bind_skin_array`/`_bind_skin_texture`
  branch on `OS.has_feature("web")` to an async HTTPRequest path. The risky half
  (PNG decode + `Texture2DArray` build) is the static `decode_terrain_png` /
  `build_skin_array`, driven HEADLESSLY by `test_terrain_tile_stream` against the
  real served bytes. The material draws the unbound (flat) fallback until the
  arrays land; a failed fetch keeps it (fail-safe, no boot crash).
- `test_export_texture_quality` pins the preset split: Web presets exclude
  terrain + force VRAM compression; native presets do neither.
- VERIFY WITH PIXELS: the HTTP transport is web-only and cannot be tested
  headless -- a real browser render (`scripts/agent_play/play.mjs shot`) is the
  receipt that terrain still draws. Probe presence first:
  `curl -sI <site>/game/terrain?tile=grass`.


### The parse gate fails on ERR_PARSE_ERROR (43) only, never "any non-OK" (#338) (learned 2026-12-21)

`test_parse_check` loads every declared autoload's script first (`_load_autoloads`,
in project.godot order) and then fails a file ONLY when `script.reload() ==
ERR_PARSE_ERROR` (43). Other non-OK codes -- notably 36, a bare autoload
identifier absent in `--script` mode -- are TOLERATED on purpose: ~133 clean
files answer 36, so "fail on any non-OK" would false-red a perf micro-cache that
merely names an autoload (the exact #338 trap). `test_parse_gate_contract` pins
the split with user:// scratch files (a bare ref reloads 36, a duplicate member
43), so a revert to "any non-OK" fails the gate suite at once.


### Cloudflare edge-compresses application/wasm but NOT application/octet-stream (learned 2026-12-21)

The wasm streams `content-encoding: br` from the edge for free -- probe:
`curl -sI -H 'Accept-Encoding: br' https://synmergia.pages.dev/game/game.wasm`
answers `200`, `content-encoding: br`, a WEAK ETag (CF rewrote it). The PCK is
`application/octet-stream`, which the edge does NOT compress (strong ETag, no
content-encoding), so it is the REAL uncompressed download; #336's "38.8 MB
wasm" is R2/raw size, not the wire.

**A pre-compressed pack is a DEAD CLIENT, and #336 shipped one (learned
2026-12-24).** `game.pck.js` used to answer a br-accepting client with a
`game.pck.br` object and `Content-Encoding: br`, on the theory that a 9%
smaller pack was free. It was not: the edge normalizes `Accept-Encoding`
upstream, so the branch fired for clients that cannot decode it, and what
reached the browser was the brotli blob itself -- `cb ff ff 89` then `GDPC` --
where Godot expected a GDPC archive at offset 0. Every visitor got
`ERROR: Cannot open resource pack` and the game never booted, while
`test_pck_brotli.mjs` (which asserted exactly that behaviour) stayed green
because it drove `onRequest` with fake R2 and nothing ever ran it. Two laws:

- **Serve the raw object, always.** No `.br` copy is published; the Function
  has no `Content-Encoding` branch and the edge does no compression of
  `application/octet-stream`. `test_pck_serving.mjs` pins it, with a negative
  control: a `.br` object sitting in the bucket must be IGNORED.
- **A unit test of the Function is not a receipt for the wire.** `npm run
  verify:pack` (`scripts/web_probe/verify_pack_live.mjs`) fetches the DEPLOYED
  pack, asserts `GDPC` magic and `sha256 == web/game.pck.hash`, and names the
  brotli signature when it sees one. Run it after any deploy that touches the
  pack path; `web-ci.yml` also reads the R2 object back after upload and fails
  if it is not the pack it just hashed.

Any future octet-stream asset needs its own br; application/wasm / javascript /
text is already free at the edge.


### No Git LFS — and why (read before adding `.gitattributes`)

This repo does **not** use Git LFS, and must not. An early commit
(805317cd, 2026-09-16) added an LFS pattern for the Godot engine binary,
but that binary is gitignored under `tools/` and was never committed — no
LFS object ever existed. The pattern was inert but not harmless:
`git lfs install` writes pre-push/post-commit/post-checkout/post-merge
hooks that `exit 2` whenever `git-lfs` is absent from PATH. The agent
server runs with `PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:
/sbin:/bin` (no `~/.local/bin`), so those hooks made `git worktree add`
return non-zero — which is exactly how agent/subagent lanes get their
checkout, so subagent spawning failed outright. The vestige was removed
in `3b37efec` and `scripts/setup-dev.sh` now strips any git-lfs-written
hook on setup. If a tool ever asks for LFS, do NOT re-add it here: the
engine binary is provisioned by `scripts/setup-dev.sh`, not by LFS.


### Canon + surface facts learned in the Part C lore round (2026-11-13)

- **The Bloom woods are "Gloamwood"** (owner call 2026-11-13). Ids always
  read `gloam` (`enemy_gloamwood_stalker`, `quest_gloamwood_ledger`,
  `loot_gloam_*`, `res_gloam_spore`, `elixir_gloamward`); the DISPLAY strings
  had drifted to "Gloomwood". `test_data_naming_lint.gd` now has a gate that
  fails if `Gloomwood` reappears anywhere in `game/data` (recursive).
- **`game/data/signs/*.tres` is the SKY SIGN surface**, not an inscription
  surface. Signs are constellation glyphs (`WAKE`/`SUNKEN`/`GROVE`) picked by
  `(day, window)`; `SignService.get_ancient_code` derives the daily vault code
  and the Watcher's Tally reads the same feed. Do NOT author "roadside sign"
  text into that directory — it corrupts the puzzle. A place-inscription prop
  would be a new feature, not a data edit.
- **A day's sky code is FOUR glyphs** (`sign_service.gd`
  `WINDOWS_PER_DAY = 4`), from three signs — so "speak the four words" in
  `mystery_the_first_vault` is consistent; "the three signs' order" is not.
- **Weather band vocab has two sources.** `weather.gd` STATES =
  clear/cloudy/rain/storm/aurora (the ambience/climate names). `CosmicEntropy.
  WEATHER_BANDS` = calm/…/active/…/tempest (the kp→spark band names that
  `WeatherEventService.on_spark_band` matches `band_names` against). Both are
  valid trigger vocab; don't "fix" a `"active"` band name to a climate word.
- **Hordes stir only from specific weather events**: `storm_wolves` (storm
  spark) and `bloom_cull` (the Bloom Stirs, `"active"` band, gloam-scoped).
  The aurora window stirs none.
- **`src/data/godot_data.json` is generated** by `npm run sync:data`
  (`scripts/sync_godot_data.ts`). Never hand-edit it; regenerate after any
  `.tres` change and commit the regen. `npm install` creates an untracked
  `package-lock.json` — do NOT commit it (not tracked on staging).
- **Opening a PR when `create_pr` fails**: the sandbox has a git credential
  helper at `~/.openhands/git-credential-helper`; `printf 'protocol=https\n
  host=github.com\n\n' | <helper> github get` returns `password=<token>`.
  Use that token with `Authorization: token <token>` against
  `POST /repos/dhaupin/synmergia/pulls`. (`$GITHUB_TOKEN` may be empty in the
  shell even when git push works.)
- **Local clone lives at `/workspace/project/synmergia`** (NOT `/tmp`, which
  the sandbox wipes). A `/tmp/synmergia` symlink points at it for
  compatibility. Godot 4.7.2 at `~/godot-bin/godot`; run tests with
  `GODOT_BIN=~/godot-bin/godot scripts/godot_test_runner.sh`.

### A screen reader cannot run here, so test its INPUT (learned 2026-11-30)

- **You cannot install or hear a screen reader in this sandbox.** No root
  (`apt-get` fails on the dpkg lock), no `/dev/snd`. An X display IS available
  when the host ships one (`xvfb-run` and the rootless prefix in `$HOME/.local`);
  `scripts/play_native.sh` uses it to render real frames -- see
  "How an agent plays, in every mode" above before claiming a sandbox is blind.
  Orca would have nothing to draw into and nothing to speak out of, so an
  "installed screen reader" would be a claim with no evidence behind it.
- **What a screen reader consumes IS testable: the computed accessibility
  tree.** `scripts/web_probe/a11y_tree.mjs` (`npm run a11y:tree`) drives the
  Chromium already on PATH over the DevTools Protocol -- Node 22+ has `fetch`
  and `WebSocket`, so this needs no puppeteer, no playwright, no npm install --
  and asserts on `Accessibility.getFullAXTree`: every interactive node has a
  name, exactly one `h1`, no skipped heading levels, a `main` landmark, named
  dialogs, and a Tab walk that never drops focus to `<body>`.
- **The AX tree catches what HTML cannot.** A `<div onClick>` is a control in
  the source and a `generic` in the tree; an icon-only button is fine markup
  and nameless to AT; an `aria-labelledby` that points at a missing id is a
  silent empty name. `a11y_pass.mjs` parses what we ship; `a11y_tree.mjs` reads
  what the browser computed. Keep both.
- **`--self-test` is the canary, and it runs in CI.** It loads a `data:` page
  built to fail (two `h1`s, a skipped level, an unnamed icon button, a fake
  button) and asserts the gate REPORTS those failures. Same law as the
  tresridge pin: a gate that cannot fail proves nothing.
- **The live pass needs the deployed site**, so it stays a manual/local run
  like `a11y:pass`; only the self-test is offline and safe for CI.

### Wall-clock waits in tests are a race (learned 2026-11-20)

- **`test_a11y_service` failed on CI's `default-set` job (199 passed, 1
  failed) while passing locally 3/3.** The test was not wrong about the
  service -- the WAIT was wrong. `A11yService._process` accumulates
  `_debounce += delta` and fires at `>= 0.25` of ACCUMULATED process delta,
  but the test waited a fixed **2.5s of WALL time**. A loaded CI runner can
  burn a wall-clock second without the engine banking much delta at all, so
  the wait expires before the debounce does. Same class hit the R38
  disabled-signature legs and the wolf-damage leg (`create_timer(0.3)`).
- **The fix is to poll a predicate, not to raise the constant.** A new
  `_wait_until(cond, max_wall := 20.0)` polls every 0.05s and is bounded so a
  real regression fails instead of hanging. For a "state changed since X"
  leg, take the baseline AFTER the debounce settles (`_wait_until(n >= 1)`
  then a short settle) -- otherwise the flip is measured against a moving
  count. Side benefit: 6s instead of 12s, because it no longer sleeps out
  walls it does not need.
- **Prove a polled wait is non-vacuous.** Stub the thing being waited on
  (here `_debounce >= 0.25` -> `>= 99999.0`) and confirm the legs FAIL. All
  three did. A poll that cannot fail is worse than the fixed wall it
  replaced.
- **You cannot read the failing assertion from CI**: the runner writes
  `/tmp/syn_<test>.log` on the RUNNER and `godot-ci.yml` uploads no artifact,
  so the summary line (`FAIL <test>`) is all you get. Reproduce under load
  locally, or reason from the test's own waits.

### A merged a11y PR is not a verified behaviour (learned 2026-11-30)

- **The source read passed; the deployed page failed.** `a11y_tree` against the
  staging PREVIEW of the merged #157 said `11 passed, 2 failed`: the modal
  focused its `tabindex=-1` container (the probe refuses `a === d` on purpose),
  and "focus is never dropped" fired on the 22nd of 25 presses because the page
  has 21 stops and Tab had left for the browser chrome. Both were real; one was
  the component, one was the check.
- **Cloudflare Pages publishes a preview per branch**, so a merged-but-not-
  promoted change is testable live: `https://staging.synmergia.pages.dev/`, and
  `https://<branch-slug>.synmergia.pages.dev/` for a PR. The slug is the branch
  name truncated to 28 characters, so a long branch name 404s under its full
  spelling -- check the alias before concluding the deploy is broken.
- **Run the probe against the deployed page before calling an a11y lane done.**
  Typecheck and `--self-test` prove the tool; only the live walk proves the
  page.
- **`npm install` is blocked in this sandbox** (`EALLOWGIT` on the `gamestruct`
  git dependency), so there is no local `tsc`/vite build. `npx --yes
  esbuild@0.24.2 <file> --bundle --external:react --external:lucide-react ...`
  parses TSX and resolves the local import graph (it caught a default-vs-named
  export), and `npx --yes tsx scripts/sync_godot_data.ts` works because that
  script imports only `fs`/`path`. CI runs the real typecheck.

### The web agent door is a derived artifact (learned 2026-11-20)

- **`web/shared/gamestruct-embedded.js` is GENERATED from the INSTALLED
  package**, not from source: `scripts/build_embedded_bundle.mjs` reads
  `node_modules/gamestruct` and stamps the version into the header
  (`// Source: gamestruct@<v> lib/bindings/embedded.mjs`). So a pin bump is a
  THREE-part change -- `package.json` + `bun.lock` + the regenerated bundle.
  Bumping the pin without reinstalling leaves the old bundle and the
  `check:embedded` drift gate fails (it compares the bundle to the installed
  version, so it cannot be satisfied by hand-editing).
- **The Web Lockfile Guard job runs three things that must all pass**:
  `bun install --frozen-lockfile` (package.json and bun.lock must agree),
  `bun run check:embedded` (bundle matches the installed gamestruct), and
  `bun run test:web-agent` (the in-page transport). Reproduce all three
  locally before pushing -- the job only fires on paths that can drift the
  lockfile, so a stale bundle otherwise surfaces at the Cloudflare build.
- **`bun` may not be installed and there is no root in this sandbox.**
  `apt-get` fails on the dpkg lock and `bun.sh/install` needs `unzip`. What
  works: download `bun-linux-x64.zip` from the oven-sh/bun releases, extract
  the `bun-linux-x64/bun` member with Python's `zipfile` (the archive has no
  `bin/` prefix), `chmod +x`, and put it in `~/.bun/bin`. `bun install`
  rewrites `bun.lock` -- commit it with the pin, never alone.

### `web/game.pck` is not in git, and the upload order is the invariant (2026-11-30)

- **Only `web/game.pck.hash` is tracked** (65 bytes). The pack is served from
  R2 by `functions/game/game.pck.js` (`R2_GAME_WASM` binding); committing it
  back added ~9 MB of history per content push. Do NOT re-add it to git or
  "restore" the commit-back step -- `DEPLOY_WEB.md` explains why.
- **CI uploads to R2 BEFORE it commits the hash**, and that order is
  load-bearing: the client appends `?v=<sha256>` and the cache law marks that
  URL immutable for a year, so a hash published before its object pins the OLD
  pack to the NEW url permanently. `web-ci.yml` fails loudly on `main` when
  `CLOUDFLARE_API_TOKEN` is missing rather than skipping the upload.
- **A local build still writes `web/game.pck`** (`scripts/pack_web.sh`,
  `scripts/export_clients.sh --web-only`); it is gitignored, which is why
  `npm run build` previews work without a bucket but a fresh clone has no pack.

### Flake + five-rung rarity parity (learned 2026-11-14)

- **`test_globe_input_parity` was flaky by design, not by timing.** Its
  attack leg can KILL the spawned dummy, and the later Tab leg asserted that
  `target_next` re-acquires a target -- but a dead enemy is not targetable and
  the `enemies` group is empty, so the leg passed only when the camera raycast
  happened to hit an unrelated registered prop (an NPC/ankh in view). Fix: the
  Tab leg spawns its OWN live dummy (high HP so the prior leg's still-live
  attack hitbox cannot one-shot it). A test that "passes on a lucky ray" is the
  flake -- instrument the failing assertion's world state before assuming
  timing.
- **`RARITY_COLORS` is `GameTier.COLORS`, keyed `legendary` -- NOT
  `rarity_legendary`.** `combat_log.gd` read `...RARITY_COLORS.rarity_legendary`
  / `...COLORS.rarity_legendary`; the throw aborted `_build_ui` mid-way, leaving
  `_rich_label` null and every later entry erroring `clear on a null value`. A
  UI script error that surfaces as "clear on a null value" usually means an
  earlier line in the same `_build_ui` threw.
- **The five-rung scale is game-wide: common/rare/epic/legendary/mythic**
  (`GameTier.NAMES`; `uncommon` retired). `ScopeBand` band tables are keyed by
  upgrade LEVEL (0 = base, 1..5 = the five rungs), so they are already
  canonical. Watch the WEB side: `src/lib/codex.ts` `RARITY` and
  `src/types.ts` `ItemRarity` still listed six rungs (with `Uncommon`), so
  `rarityLabel(i)` -- which indexes the game's int -- shifted every item/title
  label by one (epic -> "Rare"). Any "mirror the GDScript enums, by index" map
  on the web side must be re-checked whenever a game enum changes size.

### The five-rung ladder: one source, and a guard that keeps it that way (learned 2026-10-28)

- **A re-inlined rung ladder is the recurring parity bug.** `GameTier` is the
  one scale (common/rare/epic/legendary/mythic), but consumers kept copying it.
  Two shipped defects in one sweep: `notification_service.notify_item_loot`
  stopped its `match rarity` at `legendary`, so a mythic drop got no prefix and
  only HIGH priority; `notification_toast.show_loot` carried its own rarity
  palette whose `legendary`/`mythic` colours disagreed with `GameTier.COLORS`,
  so a loot toast did not match the inventory border. Fix the re-inline by
  reading the canonical map (`GameTier.COLORS`, `GameTier.color(name)`), never
  by copying the literals.
- **`test_skill_tier_parity` now scans for the drift.** It walks every shipped
  `.gd` for a dict literal keyed by rung names and fails if the dict omits a
  rung or paints a colour that disagrees with `GameTier.COLORS` (0.02 epsilon).
  A positive control (a temp dict missing `mythic`) makes it fail as intended.
  It reports "0 scanned" when nothing re-inlines -- which is the goal, not a
  broken check.
- **`ui_styles.get_rarity_color`/`get_rarity_display_name` keep an `uncommon`
  shim on purpose.** Legacy saves can carry the retired spelling; the shim maps
  it onto `common`. Do NOT "clean up" those `"uncommon"` checks -- they are a
  migration door, not stale data.
- **The generated fleet packs drift silently.** `scripts/gen_fleet_packs.mjs`
  derives `packs/public/*/main.mjs` from the runner's `DEFAULT_SET`. The
  checked-in packs were stale (they named `test_world_chunks`, a test that no
  longer ships). When you touch `DEFAULT_SET`, run
  `node scripts/gen_fleet_packs.mjs`; it is idempotent. A pack naming a test the
  runner does not carry is the exact violation packstruct exists to refuse.
- **Register new tests in `DEFAULT_SET` or they are dead weight.** `test_attack_speed`
  and `test_crit_system` shipped but were not in the runner block, so CI never
  ran them. Add the name, then regenerate the packs.

### Enemy spawn: one stat seeder (learned 2026-10-28)

- **Crit was authored but did not reach the entity on 3 of 5 spawn paths.**
  Five pipelines each hand-copied the primaries; only `spawn_enemy_direct` and
  the horde producer also copied `crit_chance`/`crit_damage`. `spawn_boss`,
  `_create_enemy` (spawn points) and the globe wildlife spawner dropped the
  crit identity, so all five crit-authoring bosses spawned with their authored
  `crit_chance = 0.20` discarded and fell back to agility-only crit (the Void
  Lord rolled 0.17 instead of 0.28). The crit *system* was fine; the *copy* was
  not.
- **`EnemyData.apply_stats_to(entity, level_override)` is THE one stat-copy
  path.** It seeds the primaries (+ optional level scaling) AND the crit
  identity. Every spawn pipeline routes through it, so a path cannot "forget" a
  field -- there is only one path. When you add a spawn route, call this; do NOT
  hand-copy `stats[...]` from a template.
- **Scaling differs by path, and the helper preserves it.** `level_override > 0`
  scales the primaries via `get_scaled_stat` (the horde path's behavior, and how
  level-raised direct spawns are meant to be tougher); otherwise raw primaries
  are copied (direct/boss/globe). `crit_chance`/`crit_damage` are a flat
  authored identity and are never level-scaled.
- **A test that checks the TEMPLATE is not a test that checks the SPAWN.**
  `test_crit_system` asserted `boss.get_stats_for_level()` authored crit -- which
  passed while the spawned entity got none. Assert on the spawned entity (or a
  live `spawn_boss` through `SpawnService`), not just the template. Negative
  control: deleting the seeder's crit lines must fail the test.

### Quest objective bridges + CI triggers (learned 2026-11-13)

- **Objective types and their bridges.** `quest_data.gd` `ObjectiveType`
  has 14 members; `quest_service.gd` bridges **8** of them (KILL, COLLECT,
  TALK, EXPLORE, RECORD_INSIGHT, SWIM, GLIDE, CRAFT). An authored objective
  type with no bridge is a **dead counter** the player can never advance.
  `game/tests/test_quest_bridge_coverage.gd` guards this: it parses the
  enum, scans `game/data/quests/*.tres` for authored `"type"` values, and
  requires data types is a subset of bridged types. It counts a "bridge"
  only as a QuestService reference to the enum member **before** the
  display-text switch (`match obj_type:`) -- the switch is presentation,
  so it cannot fake a bridge. Add a bridge by calling
  `update_quest_progress(player_id, ObjectiveType.X, target, amount)`
  from a signal handler; then add the type to the data.
  - Bridge targets are ONE id style, verbatim: TALK -> `npc_` id,
    EXPLORE -> `zone_` id, SWIM -> `ocean_` id, CRAFT -> `recipe_` id.
    No display-name fallback candidates.
  - Deferred connects (the signal owner is a LATER autoload than
    QuestService): insight (SignService), swim (OceanService), glide
    (ThermalService), craft (CraftingService). `has_signal` keeps each
    optional for old pack contexts.
- **The bridge tests must be in `DEFAULT_SET`.** `test_quest_lore_bridges`,
  `test_quest_explore_bridge`, `test_quest_swim_bridge`,
  `test_quest_glide_bridge` existed and passed for months but were NOT in
  the runner's DEFAULT_SET, so CI never ran them. When you add a test,
  file it under a set in `scripts/testsets.conf` or it is dead weight.
- **CI gates staging (updated 2026-11-14).** `godot-ci.yml` runs the
  `DEFAULT_SET` on PRs to `staging`/`main` and on staging pushes;
  `docs-ci.yml` checks relative Markdown links; `web-ci.yml` now includes
  `staging` in its triggers. The local runner is still the faster loop and
  the place to reproduce a red check, but a staging PR now has a real
  Godot + docs gate.
- **The default set is the gate.** It is green on current staging; a red
  default run is a regression, not a pre-existing floor. The full `--all`
  set still includes environment-only legs (agent driver, full boot, and
  web/UI probes); check the latest session notes before treating one as
  code drift.
- **Achievement triggers are the same dead-counter class.**
  `AchievementService.track/unlock_event` are keyed by a string
  `target_type` declared in `game/data/achievements/*.tres` and fed only
  by code. `game/tests/test_achievement_trigger_coverage.gd` asserts every
  authored `target_type` is fed by a real call site under `res://` (tests
  excluded). Producers are found by a paren-balanced scan -- a nested
  call like `track(pid, "glide_distance", int(float(x)))` must still be
  seen, so never match on "the last literal in the args". Fed-but-
  unauthored categories (raw stat names `distance`/`time`/`max_altitude`,
  the follow/waypoint convenience verbs) print as `[info]`, not failures.

### Canon gates in the naming lint (learned 2026-11-13, canon-gates round)

- **Objective integrity covers 8 types, now including CRAFT.** The lint's
  objective leg validates KILL(0)/COLLECT(1)/EXPLORE(4)/TALK(5)/
  RECORD_INSIGHT(11)/SWIM(12)/GLIDE(13)/**CRAFT(8)** targets against the
  SAME catalog their credit bridge reads (CRAFT -> `data/recipes` ids).
  When you wire a new objective bridge, add its type to this leg or the
  target goes unchecked.
- **The quest chain is bidirectional and gated.** Every `next_quest_id`
  link's target must name it back as `previous_quest_id`, and vice-versa
  (the `_first_unmet_prereq` reader). The lint checks both resolve AND
  symmetry -- a one-sided link is drift. (Fixed `quest_main_teachings`,
  which lacked its back-edge to the Awakening.)
- **Confirm a reader before you "wire up" a field.** Most per-category
  schema fields are unread: `MountData.source_ref` has ZERO readers, and
  `MountData.source` is consulted ONLY for the GM door (`source == GM` in
  `ride_service.gd` + `sigil_sink_service.gd`) -- so every other value
  (DROP/QUEST/EVENT/VENDOR/FACTION) is documentation, not an acquisition
  gate. The K3 baseline deliberately closed 43 phantom fields (see
  `labs/data-authoring-baseline.md` "Closed phantoms"). Do NOT add a
  reader just because data authors a field -- confirm intent first; and do
  NOT delete a field just because nothing reads it -- it may be a reserved
  door for content not yet built.
- **The sigil sink catalog is the live mount surface** (`sigil_sink_service
  .gd SINKS`). It prices five mounts the data marks `DROP`
  (lancer/wyrm/reef_glider/plains_runner) even though its own comment says
  "only VENDOR is sold here" -- a known inconsistency left for a deliberate
  call (re-source the mounts, or relax the comment), not a drive-by edit.

### The in-page agent door: two transports, ONE act fold (learned 2026-11-20)

- **The agent wire is the same protocol at two distances, and the fold is
  shared.** `AgentDriver.fold_act_body` is the ONLY place `{id, verb, value}`
  becomes `{id, args}`. The HTTP door (`agent_door.gd`) and the in-page hook
  (`web_input_bridge.gd`) both call it. A private copy per transport is how the
  in-page `set_value` silently degraded to an ACTIVATE: the page sent flat
  `{id, verb, value}` into a reader that only looked at `{id, args}`, so the
  verb was dropped and `_act_handle` treated the write as a click. A silent
  wrong-verb is worse than a refusal -- pin the fold, and pin that BOTH call
  sites use it (`test_agent_web_hooks.gd`).
- **The wasm boundary does not return values.** A
  `JavaScriptBridge.create_callback` return value arrives in JS as null and a
  JS OBJECT argument arrives in GDScript as an opaque `JavaScriptObject`. The
  host therefore publishes each hook's JSON on `window.__synAgentResult` and the
  page reads it back in the SAME turn. That is gamestruct's embedded binding
  (SPEC N27); the client half is `createFacade({callbacks, read})`.
- **`web/` is loaded as plain `<script>` tags -- there is no bundler on that
  path.** gamestruct ships ESM, so the client half must be pre-bundled into a
  classic-script global. `scripts/build_embedded_bundle.mjs` DERIVES
  `web/shared/gamestruct-embedded.js` from the installed package and
  `--check` (npm `check:embedded`) fails on drift. Never hand-edit the bundle;
  regenerate after a gamestruct re-pin. The bundle must load BEFORE
  `agent-client.js` (it assigns `window.GamestructEmbedded`).
- **`see` is door-only.** A viewport capture writes a PNG into the wasm virtual
  filesystem, which the page cannot fetch back, so in-page `see()` refuses by
  name ("the in-page surface has no eyes") instead of returning a path that
  does not resolve. The facade reports a missing `see` callback the same way.
- **A step NAME is not a condition.** `web-ci.yml`'s "Sync art to R2 (push
  to main)" had that name and a comment saying it ran on push-to-main, but no
  `if:` at all -- so it ran on every PR and could overwrite the production R2
  assets (game.wasm / game.pck) with an unmerged branch's build. It surfaced
  only because a PR run hit a Cloudflare 500. The two sibling write-steps in
  the same job already carried `github.event_name == 'push' && github.ref ==
  'refs/heads/main'`; audit every write/publish step against its siblings
  rather than trusting its name.
- **`web/**` had no CI watcher.** `web-ci.yml` triggers on `game/**` only, so a
  change under `web/` ran nothing. `web-lockfile-guard.yml` now also triggers
  on `web/**` + `scripts/build_embedded_bundle.mjs` and runs the bundle-drift
  check and `npm run test:web-agent`. When you add a JS test, put it under
  `scripts/web_probe/` -- NOT `web/`, which the vite copy plugin ships verbatim
  to `dist/game/`.

### Look before you build (learned 2026-12-02)

- **Scan for the law before writing it.** A river was built from scratch --
  mountain bearing, village, capitol, its own path and its own fall -- while
  the terrain already owned rivers end to end: `river_springs` draws them,
  `river_path` walks each downhill, `terrain_height_carved` carves the
  channel, `RiverSpec.drops` tracks the waterfall seams, and the ROAD law
  already raises a bridge deck wherever a road crosses a channel. The new
  line was a second copy of a law that had a home, which is the exact
  re-inline law 2 forbids.
- **The scan is three greps, and it is cheaper than the rewrite.** The
  concept's own vocabulary (`river`, `channel`, `spring`, `bridge`,
  `estuary`, `delta`), the data folder (`data/<category>/`), and the schema
  surface (`core/schemas/`). A hit in any of them means you CONVERT what
  exists, not invent a parallel one.
- **"It does not exist" is a claim, so test it.** The first scan searched
  `core/ scenes/ entities/` for `river|estuary|delta` and reported nothing
  usable -- because the law is spelled `river_channel`, `river_springs` and
  `_river_spec_far`, and it lives in `scenes/worlds/terrain_gen.gd`, a file
  the concept name alone does not point at. Grep the STEM, and grep the
  whole project, before concluding a system is absent.
- **When the scan finds a half-built system, finish it -- do not wrap it.**
  The conversion (10 rivers on the test seed) was smaller than the invented
  river it replaced, and it inherited the carve, the drops and the bridges
  for free.

### Layers collide where two laws disagree (learned 2026-12-02)

- **A surface collision is usually two laws using different references, not
  bad geometry.** The road deck cleared `hydro_water_surface`, but the water
  *sheet* draws wherever it is 0.35 m above the **drawn** ground, and the road
  override produced that ground as a blend between probe points. Both laws
  were individually correct; they disagreed about which waterline counted.
  When two systems meet, compare their *inputs* before their outputs.
- **A per-node fix cannot close a between-node gap.** The road's walk surface
  is a nearest-probe-point lookup, so a lake sitting mid-segment was invisible
  to a per-node waterline floor. The floor now lives in `road_height_override`
  (where the surface is produced) and in `_build_road_probe_set` (which owns
  the mid-segment membership points). Fix the producer, not the consumer.
- **Order matters more than the law.** The grade clamp runs AFTER the deck
  law, so a crossing pinned at deck height was pulled back into the water by
  a high neighbour. A law applied before the step that can undo it is not a
  law. The waterline floor is the last thing that runs.
- **Rivers are not lakes.** `hydro_water_surface` is the standing-water law
  (water table); a river draws its own ribbon at `(base rim - RIVER_SINK_M)`
  and never reads the table. A probe that compares a river bed to the table
  reports 77 "dry channels" that are not defects. Read
  `river_corridor_defs` before judging a river.
- **`probe_layer_collisions` is the cross-layer gate** (C1..C6, registered in
  DEFAULT_SET). It samples ALONG the road and river polylines: a uniform
  globe sweep hits a ~200 m road 7 times in 6000 samples, which cannot judge
  it. Negative controls: `ROAD_WADE_MARGIN = -1000` restores C1/C2;
  reverting the water clamp restores C5. Keep both when you touch either law.
