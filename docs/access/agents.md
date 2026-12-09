---
permalink: /access/agents/
layout: default
title: Agent Access
description: The local AgentDoor wire, stable handles, MCP projection, seats, sign-off gates, and the fail-closed remote posture.
---

# Agent access

<p class="lede">An agent is a player with its own character, not a backdoor. It observes named handles, acts through the same game verbs a person uses, and refuses honestly when it cannot.</p>

## The contract

gamestruct defines four primitives and one optional fifth:

| Primitive | Meaning |
|---|---|
| `observe()` | The current state for this seat |
| `act(handle, verb?, value?)` | Do one thing by stable handle |
| `wait_for(predicate, timeoutMs)` | Resolve when a condition holds, or time out honestly. `observe().predicates` names the keys this door evaluates; an unknown key is refused by name (HTTP 400), never waited out |
| `events(sinceFrame)` | What changed since a cursor. The cursor is the ring's own sequence, strictly increasing per event, so a turn's own act events always land past the cursor its `observe` returned |
| `see(opts?)` | Optional: capture a frame and return a path or URL, never pixels. Without a renderer the door answers a labeled perception tree (`mode: "structure"`); in-page (wasm) the descriptor carries the PNG itself as `base64` |

Synmergia adds one multi-agent extension: `/coord`. The protocol layer is not reimplemented in the game; gamestruct owns the MCP projection.

The verb-by-verb and handle-by-handle map, including the remaining gaps, is [Agent and a11y coverage](/access/agent-coverage/).

## The local door

`AgentDoor` is the HTTP listener. It is off unless `SYN_AGENT=1`, binds `127.0.0.1:3789` by default, and runs its transport on a separate thread. The main thread remains the only scene-tree mutator.

| Route | Method | Body or query | Returns |
|---|---|---|---|
| `/health` | GET | none | liveness and the current frame |
| `/observe` | GET | optional `principal` query | the current snapshot |
| `/act` | POST | `{ "id": "...", "verb": "...", "value": ..., "approval": N }` | the act result, or `409 { ok: false, reason: "awaiting approval", approval: { token } }` |
| `/wait_for` | POST | `{ "predicate": {...}, "timeoutMs": 8000, "principal": "..." }` | `{ ok, waited_ms }` or an honest timeout |
| `/events` | GET | `?since=N` | the event ring |
| `/see` | GET or POST | optional `{ "label": "..." }` | a PNG descriptor |
| `/coord` | POST | `{ "op": "register", ... }` | the coordinator result |

`/act` folds the gamestruct body onto the driver's `id` plus a verb-specific args object. A scalar `value` stays a value; a dictionary is folded into args. A `principal` in the body routes the verb to that agent's own body.

The gate is on the act, not on a queue. A gated verb sent to `/act` answers `409` with `{ ok: false, reason: "awaiting approval", approval: { token, verb, handle, summary } }`; the token is the coordinator's work id. A human signs it with `POST /coord { "op": "approve", "handle": "...", "work_id": N }`, and the act runs when it is re-sent with `"approval": N` -- one approval buys one act. The ring carries `approval_parked` when the act parks and `approval` with `{ token, decision, by, reason }` when it is decided, so `wait_for({ "event": "approval" })` resolves on the answer rather than on the request.

A decision surface reads the same gate in one call. `POST /coord { "op": "status" }` carries `parked`, a bounded list (`50`) of `{ seat, token, verb, handle, summary }`: `seat` is who must sign (the local seat's acts park under `"local"`, which never joins the roster), `handle` is the act's own target and is empty for a bare verb. `web/control.html` renders that list and sends `approve`/`reject` with the row's real token, so the surface decides the same items the wire reports. An item leaves the list the moment it is decided, approved or expired.

## The event ring

`GET /events?since=N` answers `{ ok, frame, events[] }`. Each entry is
`{ t, frame, event, data }`, and `frame` is the cursor: pass the last `frame`
back as `since` and the ring answers only what is new. Every EventHub signal
the door taps is recorded under its own name, so `wait_for({ "event": "<name>" })`
resolves on the real thing:

| name | `data` |
|---|---|
| `entity_died`, `player_died`, `player_respawned`, `kill_rewarded` | `a` entity, `b` killer or source, `c` reward or metadata |
| `damage_dealt` | `a` source, `b` target, `c` amount, `d` damage type, `e` crit |
| `skill_executed` | `a` caster, `b` skill, `c` target ids |
| `entity_entered_zone`, `entity_exited_zone` | `a` entity, `b` zone |
| `entity_entered_combat`, `entity_exited_combat` | `a` entity |
| `gold_changed` | `a` entity, `b` amount |
| `target_action_executed` | `a` source, `b` target, `c` action, `d` ok |
| `notification` | `{ entity_id, kind, message }` |
| `approval_parked`, `approval` | the gate's park, and its decision |
| `see` | the last capture's descriptor |

`data` is keyed `a`..`e` in signal order, and an argument the signal did not
carry is absent rather than `null`.

## Enable it

```bash
SYN_AGENT=1 \
SYN_AGENT_DOOR_PORT=3789 \
SYN_AGENT_DOOR_BIND=127.0.0.1 \
godot --headless --server --path game/
```

The door is local development and self-hosted surface, not a public API. For remote access, put an authenticated TLS proxy in front of it and set a token.

That command is the FAST lane and it has no eyes: `/see` answers a labelled
tree. When you need to see the game, pick one of the four runs below.

## Play in every mode

The wire never changes (`/observe`, `/act`, `/wait_for`, `/events`, `/see`). Only
the renderer changes, and the renderer decides what `/see` can answer.

| Mode | Use it for | `/see` answers |
|---|---|---|
| Headless | fast play, world state, CI | `mode: "structure"` (handles, no picture) |
| Native with a renderer | "does it look right on this host" | `mode: "image"`, `provider: "engine"`, a PNG path |
| Dev container (noVNC) | a person driving in a browser tab | screenshots in `game/captures/screenshots/` |
| Browser / wasm | the shipped client | `mode: "image"`, `provider: "engine"` / `"eyestruct"` / `"session"` |

**Headless** -- no renderer, so `see` says so and lists the surface instead:

```bash
SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789 godot --headless --server --path game/
```

**Native with a renderer** -- one command, one frame per `/see`:

```bash
sh scripts/play_native.sh            # 800x450 on a throwaway X display
sh scripts/play_native.sh 1280 720   # bigger, slower
curl -s -X POST http://127.0.0.1:3789/see
```

The script finds a renderer or stages one: **Vulkan on lavapipe** (Mesa's
software Vulkan driver) by default, because a bare Xvfb has no GLX and
`--rendering-driver opengl3` crashes there. `RENDERER=opengl3` suits a host with
real GL; `scripts/probe_hud_pixels.sh` is the fixed-frame colour-blind receipt
and needs the same GLX it does not have.

**Dev container** -- a human watches and clicks through noVNC:

```bash
START_MODE=dev docker compose up      # Xvfb + xfwm4 + x11vnc + noVNC on :6080
```

**Browser / wasm** -- labels, not coordinates, over the shipped client:

```bash
node scripts/agent_play/play.mjs start
node scripts/agent_play/play.mjs look
node scripts/agent_play/play.mjs act "Start playing"
node scripts/agent_play/play.mjs shot --out /tmp/f.png
```

In the page the descriptor carries the PNG itself as `base64` (an exported build
cannot hand back a `res://` path). If the door is blind, `shot --cdp-port 9333`
borrows the browser through gamestruct's eyestruct adapter, and the descriptor
names that lane (`provider: "eyestruct"`).

### The first-boot journey

`Start` -> `Create Account` -> `Username`, `Password`, `Display Name`, `Email`
-> **the PRIMARY button submits**. `Create Account` is a toggle: it flips the
form into register mode and a second press flips back, so pressing it twice
registers nothing. Then: Lobby -> `Create` -> species -> class -> `Enter World`.

Wait on state, not on a clock -- `wait_for {"in_world": true}` on the door,
`play wait in_world` on the rig. A body that reads right carries `in_world:
true`, a player id, and health and mana in `observe().player`.

### What a frame proves

A frame proves what is DRAWN. `observe()` and the event ring prove what is
SIMULATED. Report each for its own question and say which one you used.
Software rendering is slow (seconds per frame at 1280x720), so never quote a
frame rate from it. A sound claim needs a host with an audio device; the CI and
sandbox runs use the dummy driver, so "nothing was heard" stays true there.

### The first twenty minutes

The offline journey needs no account and is the fastest way to a body:

```bash
GL_PREFIX=$HOME/.local/share/synmergia-tools/xsys \
SYN_AGENT_DOOR_PORT=3789 sh scripts/play_native.sh 800 450
```

`Start playing` -> `Continue offline` -> Lobby -> `Create New` -> `Choose Human`
-> `Play Warrior` -> `Enter World`, then wait on `{"in_world": true}`. Every
`/observe` row carries `id`, `action` (the spoken label) and `verb`; there is no
`name` key, so match a label on `action` and fall back to `id`.

Five traps, each with the file that owns it:

- **The drawn window is not the canvas.** The project stretches a 1280x720
  canvas into the window, so a layout law that reads only the canvas places a
  panel where the frame cannot show it (`ui/components/notification_toast.gd`).
- **The content boot is slow.** Model records landed 41.9 s after ready here, so
  a 6 s mount retry expired and the hero stayed a placeholder
  (`entities/player/player_base.gd`).
- **A placeholder must be named** for the model-hide pass to find it
  (`BodyPlaceholder` in `scenes/worlds/globe_world.gd` and
  `core/services/agent_body_service.gd`).
- **Zone notices belong to players**, not to every body that crosses a seam
  (`core/services/zone_manager.gd`).
- **A desktop run keeps a durable snapshot; a `--script` run does not**
  (`adapters/persistence/durable_store.gd`, `SYN_DURABLE=1|0`).

## Tokens: one shared secret, or one per principal

Two modes, both fail closed (a tokenless call is `401`, and `/health` alone
stays open):

| Env | What the token means | Who the request acts as |
|---|---|---|
| `SYN_AGENT_TOKEN=<secret>` | one shared secret | the trusted peer: the body's `principal` is honoured |
| `SYN_AGENT_TOKENS='{"<token>":"<principal>"}'` | a token per seat | the token's principal -- the body cannot claim another |

```bash
SYN_AGENT=1 \
SYN_AGENT_DOOR_BIND=0.0.0.0 \
SYN_AGENT_TOKENS='{"tok-alpha":"alpha","tok-beta":"beta"}' \
godot --headless --server --path game/
```

A bound token is authoritative. A body that claims a different principal is
refused with `403` and the reason names both (`principal 'beta' does not match
the token's principal 'alpha'`), never silently swapped. The same rule covers
`/coord`: a bound token may only register its own handle, and it signs
`approve`/`reject` as itself -- so a brain cannot approve its own parked work
by omitting `by`, which is exactly what the coordinator's self-approval
refusal would otherwise miss.

`SYN_AGENT_TOKEN` stays the simple mode for a single trusted brain on a
loopback or private network. Use the map whenever more than one agent shares a
door, and always behind TLS: the door speaks plain HTTP.

## Behind a reverse proxy

The door keeps no per-connection state and answers one request per connection,
so a proxy that terminates TLS and forwards is all the remote posture needs.
nginx:

```nginx
location /agent/ {
    proxy_pass http://127.0.0.1:3789/;
    proxy_set_header Authorization $http_authorization;
    proxy_http_version 1.1;
    proxy_set_header Connection "";
}
```

The token rides in `Authorization: Bearer ...` (or `x-api-key`), so nothing is
rewritten on the way through. A brain that drops reconnects and resumes with
`GET /events?since=<frame>` -- the ring is the cursor, and a dead socket costs
the door nothing.

Clients retry reads, never writes. `web/shared/agent-client.js`'s remote
transport retries `observe`/`events` (three tries, 150 ms then 300 ms apart)
because a read is idempotent and the door keeps no per-connection state; it
never retries `act`, `wait_for`, `see` or `coord`, because a write that timed
out may already have happened and a second one would spend twice. The control
surface keeps polling through an outage, shows `reconnecting...`, and returns
to `connected` on its own when the door comes back.

## Enable it in the web build

The wasm export has no process env, so `SYN_AGENT=1` has no browser
equivalent. The in-page wire (`window.SynmergiaAgent`, backed by the
`WebInputBridge` hooks) installs regardless, but the driver stays OFF until
the operator opts in -- fail-closed, exactly like an unset `SYN_AGENT`. Set
the flag in `web/config.js` (the deploy config) before the engine boots:

```js
window.SynmergiaConfig.agent = true;   // window.SynmergiaAgent verbs go live
```

With the flag unset, every verb returns `{ ok: false, reason: "agent driver
disabled" }`. With it set, the same `observe`/`act`/`events` verbs run against
the real `AgentDriver` -- a browser agent plays by the real rules, driven by
stable handles (`ui:<path>` / `world:<id>`), never screen coordinates. The
`scripts/web_probe/probe_agent_wire.js` probe is the end-to-end oracle: it
drives menu -> register -> lobby -> species -> class -> world entirely through
`window.SynmergiaAgent`.

Two wasm marshalling facts the hooks are built around (a `create_callback`
cannot carry either direction of a rich value): a callback's RETURN VALUE
never crosses back to JS (it publishes JSON on `window.__synAgentResult`
instead), and a JS OBJECT argument arrives as an opaque `JavaScriptObject`,
not a Dictionary (so the facade passes JSON strings the hook decodes).

## Observe, then act

```bash
# Read the current surface.
curl -s http://127.0.0.1:3789/observe | jq '{scene, in_world, player, actions}'

# Pick a handle by its human label, then activate it.
ID=$(curl -s http://127.0.0.1:3789/observe \
  | jq -r '.actions[] | select(.action == "Start Adventure") | .id' \
  | head -1)
curl -s -X POST http://127.0.0.1:3789/act \
  -H 'content-type: application/json' \
  -d "{\"id\":\"$ID\",\"verb\":\"activate\"}"
```

Wait for the world instead of sleeping:

```bash
curl -s -X POST http://127.0.0.1:3789/wait_for \
  -H 'content-type: application/json' \
  -d '{"predicate":{"in_world":true},"timeoutMs":15000}'
```

Then read the event cursor:

```bash
curl -s 'http://127.0.0.1:3789/events?since=-1'
```

### Wait for the world to be dressed

A world that streams its content says so. `observe` carries `ready`, and
`world_ready` is a predicate, so an agent can wait for the last wave instead of
acting into a half-built world:

```bash
curl -s -X POST http://127.0.0.1:3789/wait_for \
  -H 'content-type: application/json' \
  -d '{"predicate":{"world_ready":true},"timeoutMs":30000}'
```

`/wait_for` honours the `timeoutMs` you send. If the transport itself gives up
it answers 504 with `reason: "door gave up waiting for 'wait_for' after N ms"`
-- the driver is still alive, the door stopped waiting. A predicate the door
does not evaluate is refused by name (400) instead of being waited out.

### The tree never publishes a verb it cannot land

A body beyond your reach is still listed -- that is how a blind lane finds its
way -- but it is published `disabled: true` with `beyond_reach: true` and a
detail that says so ("41m away, beyond reach"). Walking closer clears both.
`act` on a `disabled` handle is an honest refusal, never a silent no-op.

`act` takes one of two shapes, and says which one it wanted when you mix them:

```bash
# A handle: the id names the thing, the verb names the action.
{"id": "world:entity_24", "verb": "activate"}

# A bare verb: the verb IS the id; extra arguments ride in "value".
{"id": "move", "value": {"forward": 1.0}}
```

## In the browser

The web build installs `window.SynmergiaAgent` with synchronous `observe`, `act`, and `events` hooks. `web/shared/agent-client.js` wraps both transports behind one companion:

```js
const syn = SynmergiaCompanion.auto();
const state = await syn.observe();
const talk = state.actions.find((a) => a.action.startsWith('Talk '));
if (talk) await syn.act(talk.id);
```

`auto()` picks the in-page hooks when they are live, otherwise the remote door. `waitFor` is server-side on the door and JS-side polling in-page. Both reach the same driver.

The in-page transport rides gamestruct's **embedded binding** (SPEC N27), and the wasm boundary is why. A `JavaScriptBridge.create_callback` return value never crosses back to JS, and a structured argument arrives as an opaque handle -- so the host publishes each hook's JSON text on `window.__synAgentResult` and the client reads it back in the same turn. `scripts/build_embedded_bundle.mjs` derives `web/shared/gamestruct-embedded.js` from the installed package (never hand-edit it; `npm run check:embedded` fails on drift), and `agent-client.js` builds the facade over it. Every failure mode -- a hook that is not installed, one that throws, an empty publish, malformed JSON -- comes back as an honest `{ ok: false, reason }` rather than a throw.

One act body, two distances: both the in-page hook and the HTTP door fold `{id, verb, value}` through `AgentDriver.fold_act_body`, so a `set_value` from the page is a value write and not an activate. `see` answers in both places: the door writes a PNG and returns its path, while the page asks for the bytes (`inline`) because an exported build's `res://` is read-only and the page cannot fetch a virtual file back. Both carry the same descriptor shape (`mode`, `width`, `height`, `bytes`, `frame`); the in-page one adds `base64`, so a companion on the same page needs no door to look at the world. `see` rides the embedded facade's optional fifth primitive, so the host's published text is decoded in one place and `canSee` tells a companion whether the surface has eyes before it asks.

## MCP is a projection, not a route

The door does **not** serve MCP JSON-RPC. gamestruct owns that binding; it speaks MCP `2024-11-05` over JSON-RPC 2.0:

```js
import { DoorClient } from 'gamestruct/adapters/vant';
import { doorNodes } from 'gamestruct/adapters/synmergia';

const door = new DoorClient({
  url: 'http://127.0.0.1:3789',
  mapNodes: doorNodes,
});

const state = await door.observe();
const catalog = await door.catalog();
```

For an MCP server, a host builds a gamestruct bridge from the current snapshot and wraps it with `bindings.mcp.createHandler(bridge)`. `initialize`, `tools/list`, and `tools/call` are the MCP methods; `tools/list` carries each tool's `inputSchema`, and `_handle` carries the exact handle the door understands. The MCP host owns transport, auth, and lifecycle.

## Identity and safety

- **Own character.** An agent belongs to exactly one account, has its own character, and can party with humans. It cannot drive a human's body.
- **Principal.** `/observe` and `/act` accept `principal` so a caller can address a specific agent body. An unknown principal is refused by name, never silently mapped onto the human.
- **One door, many clients.** The door serves a small connection table, one request per connection, and closes a socket that goes idle for 15 s, so a watcher surface and a brain can knock at the same time. A connection that is opened and left silent cannot hold the serving slot.

- **Sign-off gate.** `trade`, `drop`, `destroy`, `spend`, `purchase`, and `sell` park for explicit human approval on every path -- the door's `/act`, the in-page hook, and the coordinator's queue read one list. A gated verb never silently executes. The approver is the parent human's seat, never the agent: a self-approval is refused by name. A parked approval lives exactly as long as the seat it belongs to; when the seat closes (idle or logout), it is decided as a rejection (`approval expired: the human left`), which is itself an `approval` event.
- **Off by default.** `AgentDriver` is disabled unless `SYN_AGENT=1` or the runtime enables it. The door is not bound when the driver is off.
- **Fail closed.** When `SYN_AGENT_TOKEN` is set, every route requires `Authorization: Bearer` or `x-api-key`. A non-loopback bind without a token is refused.
- **No pixel truth.** `see` returns a descriptor; the agent reads the file with its own vision. A surface with no renderer refuses honestly and advertises no `see` tool.

## Verify

```bash
SYN_AGENT=1 xvfb-run -a godot --path game --script res://tests/test_agent_driver.gd
xvfb-run -a godot --path game --script res://tests/test_agent_coordinator.gd
SYN_AGENT=1 xvfb-run -a godot --path game --script res://tests/test_agent_body_door_spec.gd
```

The driver receipt proves the real input path, honest timeouts, refusals by name, and a live HTTP round-trip. The coordinator receipt proves the roster, delegated work, round-robin turns, the sign-off gate, and fail-closed auth. The body-door receipt proves the same body over the gamestruct wire.

Read [Agent Play](https://github.com/dhaupin/synmergia/blob/main/labs/prd-agent-play.md) for the full design, and [gamestruct]({{ '/access/gamestruct/' | relative_url }}) for the carrier.
