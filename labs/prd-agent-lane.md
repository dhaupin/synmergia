# The Agent Lane — vant <> gamestruct <> synmergia, made real (2026-12-03)

> **Status:** DESIGN. The world half ships today: `AgentDriver`, `AgentDoor`
> (seven routes), `AgentCoordinator` (roster, work items, sign-off gate) — the
> receipts are `prd-agent-play.md` sec 6 and sec 10. The brain half is a
> library, not a lane: vant's seam (`lib/adapters/synmergia.js`) is pinned at
> gamestruct 1.5.1, is wired to no vant surface, and its loop is one act
> (`pursueOne`). This PRD settles the composition and the three rulings below.
> It is canon for the work that follows; where it disagrees with a later
> convenience, this document wins or is amended in the same commit.

> **Purpose.** Owner directive, verbatim: "How do we make vant <> gamestruct
> <> synmergia real?" — with three rulings: (1) **synmergia owns approval**,
> it is the service and the source of truth; (2) **synmergia owns the clock**,
> same reasons; (3) **humans will want to watch**, and agents themselves use
> `see` / `spot` / `session` (eyestruct).

## 1. The three rulings

### 1.1 The world owns approval

The service is the authority. A brain that decides what may be spent, traded
or destroyed is a second authority, and two authorities is how two lanes
drift apart (gamestruct house rule 6). So the sign-off gate lives where the
act LANDS, not where the request originated: one gate, one owner, one audit
trail.

Consequence: the gate must cover every path to a gated verb — not just the
delegated work queue it covers today (sec 5).

### 1.2 The world owns the clock

The world's frame is the clock. `AgentCoordinator` already holds the turn
token that serializes the local seat (`prd-agent-play.md` sec 7), and the
driver's threading law keeps the main thread the only mutator. A brain that
also ticks would be a second clock, and two clocks disagree.

Consequence: the brain is a SUBSCRIBER. It observes, decides on its turn, and
reads the ring. It never sleeps a fixed interval to "wait", and it never
schedules the world.

### 1.3 Humans watch; agents see

The human lane watches the real game (the client) or the control surface
(`prd-agent-play.md` sec 9), and signs off gated work there. The agent lane
looks through `see`, and the looking is eyestruct's job: `spot` for a URL,
`spot --session <ws-endpoint|cdp-url>` for a browser already showing the page.
A headless door answers a labeled perception tree instead of pixels
(gamestruct SPEC N39), so a server with no renderer is not blind.

Consequence: `see` observes the SAME surface the human sees — it is never a
second world, and a brain branches on `mode` before treating an answer as a
photograph.

### 1.4 The human is the gate

An agent does not exist on its own. It is a **subaccount of a human's real
account** (`AccountService.ensure_subaccount`; `LoginService` refuses a
subaccount by name), and its lane is closed unless the parent human is
online and in-world (`AgentRoster.can_play`, the presence gate of
`prd-agent-play.md` sec 17.2). So "who approves" has one answer: the parent
human, in their own session.

Consequence: **there is no autopilot lane.** A brain that keeps acting while
its human is absent is not a feature to build around; it is the abuse the
presence gate exists to stop. The brain may be autonomous *within* a present
human's session, never outside one.

## 2. What "real" means

Five acceptance criteria. A claim that cannot point at a receipt here is not
shipped.

| # | Criterion | The receipt |
|---|-----------|-------------|
| A1 | A brain process drives a live world with no human INPUT per action: observe -> decide -> act -> wait -> events, repeatedly — while the human who owns the seat is present and can gate | a session log from `vant play --door ...`; the same door answering `labs/playtest.mjs` |
| A2 | The same door serves the human lane with parity: a screen reader and the agent act on the same handles | `gamestruct audit --door <url>` clean on a running world; the a11y dump and the agent tree agree |
| A3 | Memory survives a restart: the brain resumes at the right frame, and never treats a stale tree as truth | a killed brain resumes from `events(since=<cursor>)` and acts on the live tree |
| A4 | Refusals are honest end to end: a gated verb parks, someone decides, the decision is an event | a `trade` on `/act` answers `409 {ok:false, reason:'awaiting approval', approval:{token}}`; `approve` runs it; the ring carries `approval_parked` then `approval` (N35) |
| A5 | It runs somewhere that is not a laptop: token'd, remote, reconnectable | a door behind a reverse proxy, a per-principal token, a reconnect after the brain drops |

## 3. The houses

| House | Owns | Does not own |
|-------|------|--------------|
| **synmergia** (world) | seats, accounts, world state, the roster, the clock, the sign-off gate, the event ring | the wire vocabulary, the client, the agent loop |
| **gamestruct** (bridge) | the contract: four primitives + the eyes, the node shape, the predicate vocabulary, the reference client, the bindings | any game rule, any policy, any transport of its own |
| **vant** (brain) | the loop, brains, memory, policy, the SSRF wall, the MCP surface | approval authority, the clock, world state |

The two-houses law stands (`prd-vant-engines.md` sec 1): game logic never
travels upstream, and anything the lane teaches us about vant's models is
filed as an issue on `dhaupin/vant`. vant may be extended; it may not learn
that Synmergia exists beyond an issue number.

## 4. The loop

    world frame ──tick──► coordinator turn ──► agent act ──► ring event
         ▲                                                      │
         └──────────── brain: observe / events(since) ◄──────────┘

Rules the brain must keep:

- **One act per turn on the local seat.** The turn token is the world's, not
  the brain's. A remote agent on its own door is its own input space and is
  not serialized — that is the honest model of "agents are players", not an
  exemption to route around.
- **`wait_for` is the only sleep.** A fixed sleep is a race with a flake
  budget; the predicate resolves when the world says so, and an unknown key
  is refused by name (gamestruct N34) instead of timing out.
- **The cursor is the resume token.** `events(since=N)` is what a brain reads
  after a gap; the ring is bounded by size as well as count (N37), so a long
  gap means a snapshot resync, never an infinite replay.
- **`observe` is live truth.** A cached tree is a lie with a timestamp.

### 4.1 The heartbeat and the flywheel (the watcher's backpressure)

The engine already has ONE adaptive clock. `TickService._update_tick_interval()`
derives the tick interval from flywheel momentum — 50 ms above 80 % momentum,
100 ms with clients connected, 200 ms idle (`HEARTBEAT_FLOOR_*`) — and
`_get_client_lod_level()` degrades every client to L1 once momentum crosses
`FLYWHEEL_HIGH_THRESHOLD` (800). The agent lane rides that clock; it does not
invent a second one.

- A watcher reads the cadence from the world (`frame` in `/health` and
  `/observe`); it never assumes a rate.
- `events(since=N)` is a cursor into a bounded ring (N37). A cursor older
  than the ring's head means RESYNC with `observe()` — a snapshot is the
  honest answer to "I fell behind", never a fabricated replay.
- Under load the lane takes the same degradation a client takes: summaries
  and N39 structure instead of full frames. A watcher that insists on full
  fidelity at 80 % momentum is a load amplifier.
- The flywheel is a LOAD model, not a queue. Guaranteed delivery, if it is
  ever needed, belongs to the world delta ledger — never to the wheel.

## 5. The gate on the act path (the gap this PRD closes)

Today the sign-off gate lives in `AgentCoordinator.delegate()`
(`game/core/services/agent_coordinator.gd`: `APPROVAL_GATED` at the top, the
`pending_approval` state at the delegate). The door's `/act` route calls
`AgentDriver.act` directly, so a gated verb — `trade`, `spend`, `purchase`,
`sell`, `drop`, `destroy` — executes on `/act` while the same verb delegated
through `/coord` parks. Two ways to act, one gated: that is an authority
hole, and it contradicts ruling 1.1.

**The law:** the gate is on the ACT, whatever path it took. The contract
already says so — N35 is optional to claim, and a door that claims it MUST
refuse on the act, not on a queue.

- `AgentDriver.act` consults the same `APPROVAL_GATED` list (and an explicit
  `requires_approval` on the args). The coordinator's `delegate` reuses it
  rather than keeping a private copy — one implementation, two callers, the
  same reason the door and the in-page hook share `fold_act_body`.
- The refusal is N35 verbatim:
  `409 { ok: false, reason: "awaiting approval", approval: { token, verb?, handle?, summary? } }`
  The token is the coordinator's `work_id` — stable, attributable, and the
  thing `approve` / `reject` already take. A missing token is itself a
  refusal, because without one the human cannot decide.
- Two distinct events, so a waiter is not woken by its own request:
  `approval_parked` when the act parks, `approval` with
  `{ token, decision: "approve" | "reject", by?, reason?, summary? }` when it
  is decided. `wait_for({ event: "approval" })` resolves on the decision
  (N34) — that is how a brain waits without sleeping.
- The decision SURFACE belongs to the host: the control surface or the game
  UI renders the gate. The door carries the refusal and the event; it never
  invents a node for a decision it does not own (N35's last clause).
- A refusal is a value, never a throw (N21). A brain that cannot approve
  waits or escalates; it never guesses.

**Who decides.** The parent human account, in their own session. A
subaccount is real but un-loggable, so the approver is never the agent and
never the agent's handle: `approve` is called by the human's seat, and the
ring records `by: <parent account>`. An operator with shell access is out of
band; putting one on the wire would be the second authority ruling 1.1
forbids.

**How long a token lives.** There is no separate timer. A parked approval
lives exactly as long as the SEAT it belongs to, and the seat is governed by
the presence clock that already ships: `ActivityService` keeps a per-purpose
idle clock (`core/services/activity_service.gd`, the `agent` purpose defaults
to 900 s), and `AgentRoster` closes the lane on `went_idle` and on logout
with `leave_all` (bodies banked and despawned). So the sweep is not a new
mechanism — when the seat closes, its parked work is decided as a rejection
(`reason: "approval expired: the human left"`), and that rejection is itself
an `approval` event. The 24 h `LoginService.SESSION_TTL_SEC` is the AUTH
session, not the lane; it never extends a seat that presence has closed. A
crash of the human's client is a disconnect, which is the logout leg; a crash
of the brain leaves the work item parked only while the seat is live.

Non-negotiable: there is no "trusted brain" bypass. If a verb is gated for a
human, it is gated for an agent, on every transport — the same citizen law as
`prd-agent-law.md` sec 3.

## 6. The eyes

- **Human:** the client, or the control surface — the same handles, the same
  ring (`prd-agent-play.md` sec 9).
- **Agent:** `see({ label })`. The door captures and answers a descriptor;
  eyestruct does the capture (`spot` for a URL, `spot --session` for a live
  page, so the browser a human is using is the browser the agent sees).
- **Headless:** N39 structure mode. The answer is a labeled tree, not a file,
  and the brain must branch on `mode` before it treats the answer as pixels.
- **Capability is advertised, never assumed:** `observe()` carries `canSee`
  (N29) and the predicate set (N34). A door that cannot see says so.

## 7. Memory (the brain's side of the line)

The world owns state; the brain owns intent. What a brain stores is the
CURSOR, the wants, the decisions and the learned receipts — never the tree.

- The receipt already exists: `pursueOne` returns `learned: "… for want: …"`.
- The store is memstruct (vant already has the adapter), so the loop's memory
  is inspectable and versioned, not a private blob.
- Resume: `events(since=cursor)` -> if the gap exceeds the bounded ring,
  `observe()` and start a new epoch. A resumed brain must be able to say what
  it did, when, and why.

## 8. Build order

Each step names its receipt. No step starts before the one above it is green.

| # | Step | Where | Receipt |
|---|------|-------|---------|
| L0 | The wire, today: `labs/playtest.mjs` and vant's `pursueOne` against one live door | gamestruct + vant | both pass against `SYN_AGENT=1` on 3789 |
| L1 | vant's world surface: a `world_*` tool family in `bin/mcp.js` and `vant play --door` (the loop of sec 4) | vant | an MCP client lists the tools; a five-minute run writes a session log |
| L2 | The gate on the act path (sec 5) + the approval events (N35) | synmergia | `test_agent_driver`: a gated `trade` on `/act` answers 409 + token; `approve` runs it; the ring carries `approval_parked` then `approval` |
| L3 | The watcher lane: the control surface renders parked work and the decision flips it | synmergia | SHIPPED: `status().parked` -> `web/control.html` renders each row with its token; `approve` empties the list and the re-sent act passes the gate |
| L4 | Remote posture: relay in front, per-principal tokens, reconnect | vant `web/relay` + synmergia env surface | PART SHIPPED (synmergia): `SYN_AGENT_TOKENS` binds a token to a seat and a foreign claim is 403; a relay in front changes nothing but the socket. The vant relay half is still open |
| L5 | Multi-agent: `principal` on the wire (already shipped both ends), roster + multi-brain | both | two brains, two bodies, one world; the turn law holds |

**L2 shipped (2026-12-03).** `AgentDriver.act` consults
`AgentCoordinator.is_gated_verb` -- one list, two callers -- so the door's
`/act`, the in-page hook and the coordinator's queue all gate the same verbs.
The refusal is N35 verbatim (409 at the door), the token is the work id and is
claimed once (`approved` -> `running` -> `done`), and the decision is an
`approval` event beside the park's `approval_parked`, so
`wait_for({event:"approval"})` resolves on the human's answer. A parked
approval dies with its seat (`approval expired: the human left`), never on a
private timer. Receipts: `test_agent_driver` (409 + token + ring order on
`/act`, the re-sent act runs, a spent token does not) and
`test_agent_coordinator` (approve / reject / self-approval / expiry /
`wait_for`).

**L3 shipped (2026-12-03).** The surface had a stub: it listed agents with
queued work and sent `work_id: 0`, which the coordinator always refused, and
it never saw the local seat's parks at all. Now `AgentCoordinator.status()`
carries `parked` -- a bounded list of `{ seat, token, verb, handle, summary }`
-- so one poll renders the whole gate; `web/control.html` draws each row with
its real token and flips it with `approve`/`reject`, polling every two
seconds so a brain's park appears without a click. Two door defects had to go
first: it served ONE connection to completion (a browser's keep-alive socket
or a killed curl held the only slot and wedged the door -- a live `curl`
reproduced it), so the accept loop is now a small connection table with one
request per connection and a 15 s idle close. Receipts:
`test_agent_coordinator` (`status().parked` names seat + verb + summary and
empties on decision; the door answers beside an idle socket) and a live run:
park `trade` on `/act` -> 409 token 1 -> the surface shows "the local seat
wants to trade [#1]" -> click approve -> `parked: []` -> the re-sent act
passes the gate -> a second replay parks a fresh token.

**L4, the door half (2026-12-03).** The door had one token for everybody, and
the principal was whatever the body said -- so any token holder could act as
any seat, and a brain could approve its own parked work by sending `by` or
leaving it out (the coordinator's self-approval refusal only fires when `by`
is set). `SYN_AGENT_TOKENS` is now a JSON map of token -> principal: the token
IS the identity, a body that claims another seat is `403` with both names in
the reason, a bound token can only register its own handle, and it signs
`approve`/`reject` as itself. `SYN_AGENT_TOKEN` stays the shared-secret,
trusted-peer mode (one brain, private network) and is documented as such.
Receipts: `test_agent_coordinator` 65/0 (401 tokenless, 403 foreign claim,
the token's principal reaches the driver, the shared-secret mode does not
police a claim, a bound token cannot sign as `operator` or register `beta`),
plus a live run through a stand-in relay on 3790 -> the door on 3789: no token
401, `tok-alpha` 200 with the driver naming alpha, `?principal=beta` 403, and
three aborted requests followed by a fresh `/events?since=0` 200.

**L4, the client half (2026-12-03).** The remote transport in
`web/shared/agent-client.js` retries reads and never writes: `observe` and
`events` get three tries 150 ms and 300 ms apart (a read is idempotent and the
door holds no per-connection state), while `act`, `wait_for`, `see` and
`coord` get exactly one attempt -- a write that timed out may already have
happened. The control surface keeps polling through an outage, shows
`reconnecting...`, and comes back to `connected` on its own. Receipt: parked a
`trade`, killed the door mid-poll (the surface went amber with the last known
state and the failures in the Events pane), restarted it, and the next poll
reconnected and rendered a newly parked `spend` with no reload and no click.
The brain half (vant's `lib/world.js` / `lib/adapters/synmergia.js`: retry
reads, survive a drop, resume at the cursor) is filed as vant issue #499; the
vant relay hop (`web/relay`, HMAC chain-hop, a different mechanism from a
plain door proxy) stays a separate design call.

L1 is blocked on a small, real defect: gamestruct 1.6.0 folds the WHOLE
snapshot through `doorNodes` (the fix that let a remote brain see health,
target, party and log), so vant's `nodes()` now returns structural rows and
`find()` can return a container. vant's seam must filter to actionable rows
(`actions.length > 0`) and keep the whole tree opt-in, then bump its pin to
`^1.6.0`. A loop cannot be built on a broken pin.

## 9. Non-goals

- **No scheduler in the brain.** Ruling 1.2. If the brain needs to know when
  it may act, the world tells it.
- **No approval authority outside the world.** Ruling 1.1. A vant policy may
  decide *what to ask for*; it may not grant.
- **No second transport.** The contract is gamestruct's; the door and the
  in-page wire are implementations of it, not dialects of it.
- **No pixels where structure answers.** A headless world's `see` is a tree
  (N39), and paying for a render to get it is waste.
- **No game logic upstream.** The two-houses law.

## 10. Risks and open questions

1. **Token lifetime — RESOLVED (sec 5).** The seat is the TTL: the presence
   clock (900 s agent purpose) plus `leave_all` on idle/logout decide the
   parked work. Nothing new to build beyond the sweep.
2. **Who is the approver — RESOLVED (sec 1.4 / sec 5).** The parent human, in
   their own session; the ring records them. No operator principal on the
   wire.
3. **Ring capacity under a watcher — PROPOSED (sec 4.1).** Ride the adaptive
   heartbeat, resync from `observe()` when the cursor outruns the ring, and
   degrade to summaries/structure under high flywheel momentum. Still open:
   what a watcher should SEE when it resyncs in the middle of a decision —
   a replay of the decision event is required, and that is the one thing the
   ring must never drop.
4. **The local-seat serialization vs. remote agents.** Two agents on one
   process share one input space; two agents on two doors do not. The PRD
   states it; the brain must not assume either.
5. **Headless capture cost.** N39 exists so a server does not pay for
   pixels. Measure a `see` on a 4000-node world before promising it in a
   loop.

## 11. Receipts

- World half: `game/tests/test_agent_driver.gd`,
  `game/tests/test_agent_coordinator.gd` (prd-agent-play.md sec 10).
- Bridge: `tests/bridgeworks.test.mjs`, `labs/battery.json` (41 checks),
  `labs/playtest.mjs` as the reference brain.
- Brain: `tests/synmergia-adapter.test.js` (S0–S9) — 10/10 on gamestruct
  1.5.1, and 10/10 on 1.6.0 once the actionable filter lands.
- The release this lane runs on: gamestruct 1.6.0, SPEC v1.8 (N1–N39).
