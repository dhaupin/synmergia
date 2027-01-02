## TickService - Authoritative tick loop for the Synmergia server
##
## Runs a 6-phase authoritative tick every 50ms (default).
## The tick is the ONLY place authoritative state changes occur.
## Between ticks, the state tree is read-only.
##
## Spec: labs/world-building-tick.md Sec.4, Sec.5, Sec.8
##
## Phase budgets:
##   Phase 1 (5ms):  Input collection
##   Phase 2 (25ms): World step
##   Phase 3 (10ms): State re-root + diff
##   Phase 4 (8ms):  Diff emit
##   Phase 5 (async): Persistence
##   Phase 6 (async): Predicted prefetch
##   Total sync: 48ms of 50ms budget (2ms slack)
##
## The tick heartbeat is adaptive via Q2 (world-building-tick.md Sec.8):
##   > 80% flywheel momentum: 50ms
##   < 80% flywheel momentum: 100ms
##   Idle (no players in AOI): 200ms
extends Node

const T3Script = preload("res://core/frame/kv/t3.gd")
const StateTreeScript = preload("res://core/frame/kv/state_tree.gd")
const SeedChainScript = preload("res://core/frame/kv/seed_chain.gd")
const CombatBalanceData = preload("res://core/schemas/combat_balance_data.gd")

signal tick_started(tick_number: int)
signal tick_completed(tick_number: int, phase_timings: Dictionary)
signal tick_overrun(tick_number: int, phase: String, elapsed_ms: float)
signal flywheel_updated(momentum: float, sub_meters: Dictionary)

## Phase budgets in milliseconds
const PHASE_1_BUDGET_MS: int = 5
const PHASE_2_BUDGET_MS: int = 25
const PHASE_3_BUDGET_MS: int = 10
const PHASE_4_BUDGET_MS: int = 8
const TOTAL_SYNC_BUDGET_MS: int = 48
const TICK_BUDGET_MS: int = 50

## Budget warning threshold (80% of 50ms)
const BUDGET_WARNING_THRESHOLD_MS: int = 40

## Adaptive tick intervals
const HEARTBEAT_FLOOR_HIGH_MS: int = 50   # >80% momentum
const HEARTBEAT_FLOOR_MID_MS: int = 100   # <80% momentum
const HEARTBEAT_FLOOR_IDLE_MS: int = 200  # idle

## Default tick interval
const DEFAULT_TICK_INTERVAL_MS: float = 50.0

## Flywheel decay rate per tick
const FLYWHEEL_DECAY: float = 0.5

## Flywheel max momentum
const FLYWHEEL_MAX_MOMENTUM: float = 1000.0

## AOI and chunk constants
const DEFAULT_AOI_RADIUS: int = 500
const CHUNK_SIZE: int = 100

## N014 tick-alignment tolerance (labs/world-building-risks.md N014): a
## recorded diff SEND may land at most this many ms past the tick's
## scheduled end before the tick counts as misaligned. Early sends are
## healthy (idle ticks run trivial phases 1-3).
const N014_TOLERANCE_MS: int = 2

## Side-queue retry cap: an overflow item is retried this many ticks,
## then dropped (a logged-off player's unappliable input must not loop
## forever). The queue drains every Phase 2, so it stays bounded.
const SIDE_QUEUE_RETRY_CAP: int = 5

## Tick-root history retained in the persistence store (N017). The
## per-tick "tick:N:root" keys have no reader today (the live-read
## keys are the latest_* pointers); without a window they grow one row
## per tick forever (~1.7M/day at 50ms ticks).
const TICK_ROOT_HISTORY: int = 100

## Root keys persisted by Phase 5, oldest first (drives the prune).
var _persisted_root_keys: Array[String] = []

## Per-tick phase timings are PROFILING data, not an operational log. Emitted
## unconditionally they format a Dictionary and print on EVERY tick (~5-20/s
## idle, more under load) -- pure string-formatting + console I/O churn that
## grows with uptime and server count. Off by default; `tick_completed`
## already carries `phase_timings` for any profiler that wants them. Enable
## with SYN_TICKS_VERBOSE=1 (or set_verbose_ticks(true)).
var verbose_ticks: bool = false

## Chaos weights per source
const CHAOS_PLAYER_INPUT: int = 1
const CHAOS_COMBAT_SKILL: int = 5
const CHAOS_MOB_AI: int = 10
const CHAOS_CROSS_SHARD: int = 50
const CHAOS_WALL_CLOCK: int = 1
const CHAOS_GENERATION: int = 100

## Flywheel high-entropy threshold (for adaptive tick rate)
const FLYWHEEL_HIGH_THRESHOLD: float = 800.0  # 80% of max

## Helper functions to safely resolve autoloads (avoids parse-time "Identifier not declared")
func _cooldown_service():
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("CooldownService")

func _adapter_registry():
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("AdapterRegistry")

## Tick state
var _tick_number: int = 0
var _is_running: bool = false
var _combat_balance = null
var _tick_timer: Timer = null
var _tick_interval: float = DEFAULT_TICK_INTERVAL_MS

## The state tree root (authoritative)
var _state_tree: StateTreeScript = null
var _previous_root_hash: PackedByteArray = PackedByteArray()
var _current_root_hash: PackedByteArray = PackedByteArray()

## Diff computed by Phase 3 for THIS tick, consumed by Phase 4.
## Phase 3 rotates _previous_root_hash at the end, so Phase 4 can no
## longer recover the tick's diff from the hash pair; it reads this.
## T109: the setter bumps `_aoi_diff_epoch`, so the per-tick AOI index
## rebuilds whenever the diff array is replaced (including direct
## assignment from tests and probes).
var _aoi_diff_epoch: int = 0
var _last_tick_diff: Array = []:
	set(value):
		_last_tick_diff = value
		_aoi_diff_epoch += 1

## T109: the AOI index built ONCE per tick from the diff (zone lists + boxes,
## instance lists, spatial entries bucketed by chunk key with the payload
## decoded once, and the non-spatial entries). Phase 4 used to rescan and
## re-decode the whole diff for EVERY client: at 50 clients x 5,200 entries
## that was 7.85 ms/client, so 2,000 clients paid ~15.7 s per tick.
var _aoi_index_key: String = ""
var _aoi_index: Dictionary = {}
var _aoi_index_diff: Array = []

## Flywheel momentum and sub-meters
var _flywheel_momentum: float = 0.0
var _sub_meters: Dictionary = {
	"player_inputs": 0.0,
	"mob_ai": 0.0,
	"cross_shard": 0.0,
	"wall_clock": 0.0,
}

## Queued inputs per player (collected in Phase 1)
var _input_queues: Dictionary = {}  # player_id -> Array[InputFrame]

## Connected clients for diff emit
var _connected_clients: Array = []

## Side queue for overflow work from Phase 2
var _side_queue: Array = []

## Per-section wall times of the last _phase2_world_step (microseconds), so a
## probe can say WHICH pass costs the tick instead of only the total.
var _phase2_sections: Dictionary = {}

## State command buffer: queues all state tree mutations for atomic application in Phase 2
## Commands: {"type": "insert|update|delete|re_root", "path": "...", "entity_id": "...", "state_type": "...", "payload": {...}}
var _state_command_buffer: Array = []

## Async persistence task
var _persistence_task = null

## Previous tick timing for N014 invariant check
var _last_tick_end_ms: int = 0

## Whether the tree is in a read-only state between ticks
var _is_read_only: bool = true

## Seed chain for content-hashable state. Phase 3 folds each tick's
## authoritative root into the chain head via update_root(). Created
## eagerly: the head must exist for every fold, not just ticks that
## happen to carry a diff.
var _seed_chain: SeedChainScript = SeedChainScript.new()

## Mark a phase as timed out (budget exceeded)
var _phase_overruns: Dictionary = {}

## ============================================================================
## GODOT LIFECYCLE
## ============================================================================

func _ready() -> void:
	GameLog.info("TickService: Ready")
	verbose_ticks = OS.get_environment("SYN_TICKS_VERBOSE") == "1"
	# The tick tree IS the shared world tree on FrameService: one tree,
	# one root hash over character projections, world entity projections
	# and tick-buffered state. FrameService loads earlier (autoload #5);
	# a missing FrameService (script mode) keeps a private tree with
	# identical semantics so the tick pipeline still runs.
	var fs: Node = get_node_or_null("/root/FrameService")
	if fs != null and fs.has_method("get_world_state_tree"):
		_state_tree = fs.get_world_state_tree()
	if _state_tree == null:
		_state_tree = StateTreeScript.new()
	_previous_root_hash = _state_tree.root_hash()
	_current_root_hash = _previous_root_hash
	# N017 boot policy: wipe the previous session's per-tick root
	# history before the loop starts (see _cleanup_orphan_root_keys).
	_cleanup_orphan_root_keys()
	_start_tick_loop()

func _exit_tree() -> void:
	_is_running = false
	if _tick_timer:
		_tick_timer.stop()
		_tick_timer.queue_free()
		_tick_timer = null
	GameLog.info("TickService: Stopped")

## ============================================================================
## TICK LOOP
## ============================================================================

## Start the authoritative tick loop using a Timer.
func _start_tick_loop() -> void:
	_tick_timer = Timer.new()
	_tick_timer.name = "TickLoop"
	_tick_timer.wait_time = _tick_interval / 1000.0
	_tick_timer.timeout.connect(_on_tick)
	add_child(_tick_timer)
	_tick_timer.start()
	_is_running = true
	GameLog.info("TickService: Tick loop started at %.1fms interval" % _tick_interval)

## Update the tick interval based on flywheel momentum (Q2 adaptive heartbeat).
func _update_tick_interval() -> void:
	if _flywheel_momentum >= FLYWHEEL_HIGH_THRESHOLD:
		_tick_interval = float(HEARTBEAT_FLOOR_HIGH_MS)
	elif _flywheel_momentum > 0.0 and _connected_clients.size() > 0:
		_tick_interval = float(HEARTBEAT_FLOOR_MID_MS)
	else:
		_tick_interval = float(HEARTBEAT_FLOOR_IDLE_MS)
	if _tick_timer:
		_tick_timer.wait_time = _tick_interval / 1000.0

## The main tick callback. Executes all 6 phases.
func _on_tick() -> void:
	var tick_start_ms := Time.get_ticks_msec()
	_tick_number += 1
	tick_started.emit(_tick_number)

	# SEAM: one drain per tick for the borrowed band. The read law lives in
	# SeamBand; this is its production caller. A boot with no seam partner pays
	# one partner lookup and returns.
	_seam_pump()

	# Mark tree as writable during tick
	_is_read_only = false

	var phase_timings: Dictionary = {}
	var total_sync_ms: float = 0.0

	# ---- Phase 1: Input collection (5ms) ----
	var phase1_start := Time.get_ticks_msec()
	var phase1_result := _phase1_collect_inputs()
	var phase1_elapsed := float(Time.get_ticks_msec() - phase1_start)
	phase_timings["phase1_input"] = phase1_elapsed
	total_sync_ms += phase1_elapsed
	if phase1_elapsed > PHASE_1_BUDGET_MS:
		_phase_overruns["phase1"] = phase1_elapsed
		tick_overrun.emit(_tick_number, "phase1", phase1_elapsed)

	# ---- Phase 2: World step (25ms) ----
	var phase2_start := Time.get_ticks_msec()
	var phase2_result := _phase2_world_step()
	var phase2_elapsed := float(Time.get_ticks_msec() - phase2_start)
	phase_timings["phase2_world"] = phase2_elapsed
	total_sync_ms += phase2_elapsed
	if phase2_elapsed > PHASE_2_BUDGET_MS:
		_phase_overruns["phase2"] = phase2_elapsed
		tick_overrun.emit(_tick_number, "phase2", phase2_elapsed)

	# ---- Phase 3: State re-root + diff (10ms) ----
	var phase3_start := Time.get_ticks_msec()
	var phase3_result := _phase3_reroot_and_diff()
	var phase3_elapsed := float(Time.get_ticks_msec() - phase3_start)
	phase_timings["phase3_reroot"] = phase3_elapsed
	total_sync_ms += phase3_elapsed
	if phase3_elapsed > PHASE_3_BUDGET_MS:
		_phase_overruns["phase3"] = phase3_elapsed
		tick_overrun.emit(_tick_number, "phase3", phase3_elapsed)

	# ---- Phase 4: Diff emit (8ms) ----
	var phase4_start := Time.get_ticks_msec()
	var phase4_result := _phase4_diff_emit()
	var phase4_elapsed := float(Time.get_ticks_msec() - phase4_start)
	phase_timings["phase4_emit"] = phase4_elapsed
	total_sync_ms += phase4_elapsed
	if phase4_elapsed > PHASE_4_BUDGET_MS:
		_phase_overruns["phase4"] = phase4_elapsed
		tick_overrun.emit(_tick_number, "phase4", phase4_elapsed)

	# ---- Phase 5: Persistence (async) ----
	_phase5_persistence()

	# Update flywheel
	_flywheel_decay()
	_flywheel_update_sub_meters()
	_update_tick_interval()

	# The cosmic wheel (CosmicService) decays on the same tick — one
	# heartbeat drives both laws so the sky and the shard stay in lockstep.
	if CosmicService != null and CosmicService.has_method("steer_decay"):
		CosmicService.steer_decay(_tick_interval / 1000.0)

	# Mark tree read-only between ticks
	_is_read_only = true

	var tick_end_ms := Time.get_ticks_msec()
	_last_tick_end_ms = tick_end_ms

	# N014 invariant check (labs/world-building-risks.md N014): measure
	# each recorded diff SEND timestamp against the tick's scheduled END
	# (tick_start + TICK_BUDGET_MS) -- when the next tick is due. Sends
	# PAST the boundary + tolerance started the next tick late (Q1);
	# early sends are healthy. The old form compared whole-tick duration
	# against the 48ms sync budget, which false-positived every quiet
	# tick (~47ms "deviation" with one connected client).
	var worst_late_ms: float = _n014_worst_late_ms(phase4_result.get("send_times", {}), tick_start_ms)
	if worst_late_ms > float(N014_TOLERANCE_MS):
		GameLog.warn("TickService: N014 violation tick=%d diff sent %.1fms past the tick boundary" % [_tick_number, worst_late_ms])

	# Budget warning: log phase breakdown when total sync exceeds 80% of tick budget (40ms)
	if total_sync_ms > BUDGET_WARNING_THRESHOLD_MS:
		var phase1_ms: float = phase_timings.get("phase1_input", 0.0)
		var phase2_ms: float = phase_timings.get("phase2_world", 0.0)
		var phase3_ms: float = phase_timings.get("phase3_reroot", 0.0)
		var phase4_ms: float = phase_timings.get("phase4_emit", 0.0)
		var msg := "TickService: TICK BUDGET BREACH tick=%d total_sync=%.1fms (threshold=%dms) phase1_input=%.1fms phase2_world=%.1fms phase3_reroot=%.1fms phase4_emit=%.1fms" % [
			_tick_number, total_sync_ms, BUDGET_WARNING_THRESHOLD_MS,
			phase1_ms, phase2_ms, phase3_ms, phase4_ms
		]
		GameLog.warn(msg)

	tick_completed.emit(_tick_number, phase_timings)
	if verbose_ticks:
		GameLog.debug("TickService: Tick %d complete. Sync=%.1fms PhaseTimings=%s" % [_tick_number, total_sync_ms, phase_timings])

## ============================================================================
## PHASE 1: Input Collection (5ms budget)
## ============================================================================

## Reads WebSocket frames, parses/validates, queues by player, auth + rate-limit.
## Each parsed input adds chaos to the flywheel: +1 normal, +5 combat-skill.
func _phase1_collect_inputs() -> Dictionary:
	var input_count: int = 0
	var combat_input_count: int = 0

	# Clear input queues from previous tick
	_input_queues.clear()

	# Read from NetworkManager connected peers
	if NetworkManager == null:
		return {"processed": 0, "combat": 0}

	var peers = NetworkManager.connected_peers
	for peer_id in peers:
		var player_id: String = _get_player_id_from_peer(peer_id)
		if player_id == "":
			continue

		# Read WebSocket frames for this player
		var frames = _read_websocket_frames(peer_id)
		for frame in frames:
			# Parse and validate the input frame
			var input_data = _parse_input_frame(frame)
			if input_data == null:
				continue

			# Auth and rate-limit at the boundary
			if not _auth_input(player_id, input_data):
				continue
			if not _rate_limit_input(player_id, input_data):
				continue

			# Queue by player
			if not _input_queues.has(player_id):
				_input_queues[player_id] = []
			_input_queues[player_id].append(input_data)
			input_count += 1

			# Add chaos to flywheel
			var is_combat: bool = _is_combat_input(input_data)
			if is_combat:
				_flywheel_momentum = min(FLYWHEEL_MAX_MOMENTUM, _flywheel_momentum + float(CHAOS_COMBAT_SKILL))
				_sub_meters["player_inputs"] += 5.0
				combat_input_count += 1
			else:
				_flywheel_momentum = min(FLYWHEEL_MAX_MOMENTUM, _flywheel_momentum + float(CHAOS_PLAYER_INPUT))
				_sub_meters["player_inputs"] += 1.0

	# Add wall-clock pulse (chaos +1 per tick, keeps flywheel alive)
	_flywheel_momentum = min(FLYWHEEL_MAX_MOMENTUM, _flywheel_momentum + float(CHAOS_WALL_CLOCK))
	_sub_meters["wall_clock"] += 1.0

	return {"processed": input_count, "combat": combat_input_count}

## Read WebSocket frames from a peer.
func _read_websocket_frames(peer_id: int) -> Array:
	# Stub: read from NetworkManager's WebSocket buffer
	# In production, reads from the ENetMultiplayerPeer or WebSocketMultiplayerPeer
	var frames: Array = []
	if NetworkManager and NetworkManager.multiplayer:
		# Poll for available messages on this peer
		pass
	return frames

## Parse a single input frame into structured data.
func _parse_input_frame(frame) -> Variant:
	if frame is Dictionary:
		return frame
	return null

## Authenticate an input for a player.
func _auth_input(player_id: String, input_data: Dictionary) -> bool:
	if EntityService == null:
		return false
	var entity = EntityService.get_entity(player_id)
	if entity == null:
		return false
	return true

## Rate-limit an input for a player.
func _rate_limit_input(player_id: String, input_data: Dictionary) -> bool:
	var cs = _cooldown_service()
	if cs == null:
		return true
	var action: String = input_data.get("action", "")
	return cs.try_consume(player_id, action)

## Determine if an input is a combat-skill message.
func _is_combat_input(input_data: Dictionary) -> bool:
	var action: String = input_data.get("action", "")
	return action.begins_with("ability_") or action == "attack" or action == "dodge"

## Get player_id from peer_id via NetworkManager's peer mapping, with
## the local-player fallback for headless/single-user sessions.
func _get_player_id_from_peer(peer_id: int) -> String:
	## 1. Real peer mapping (NetworkManager.connected_peers[peer][
	## "player_id"], populated by LoginService.on_character_selected and
	## persisted through the cache adapter). In headless/script mode
	## there is no NetworkManager autoload, so this is null there.
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null and nm.has_method("get_character_for_peer"):
		var mapped: String = str(nm.get_character_for_peer(peer_id))
		if mapped != "":
			return mapped
	## 2. Local-player fallback: single-user/headless sessions have no
	## peer handshake, but the local player is still a real AOI client.
	if PlayerManager and PlayerManager.has_method("get_local_player_id"):
		var pid: String = PlayerManager.get_local_player_id()
		if pid != "":
			return pid
	return "peer_%d" % peer_id

## ============================================================================
## PHASE 2: World Step (25ms budget)
## ============================================================================

## Apply queued inputs in deterministic order, step mob AI, decay effects,
## regen, advance wall clock, pull coordinator HLC events.
## The 25ms budget is a hard cap. Overflow goes to side queue.
func _phase2_world_step() -> Dictionary:
	var overflow: Array = []
	var entity_count: int = 0

	# Step 0: Process queued state tree mutations atomically
	var mutate_result := _phase2_mutate()
	if mutate_result["failed"] > 0:
		GameLog.warn("TickService: %d state commands failed in Phase 2" % mutate_result["failed"])

	# Step 0.5: Drain the side queue -- overflow work carried from
	# previous ticks is retried here (nothing is silently dropped).
	# Items past the retry cap are dropped with a log so a logged-off
	# player's unappliable input cannot loop forever.
	var carried: Array = _side_queue
	_side_queue = []
	for item in carried:
		if not (item is Dictionary):
			continue
		var retries: int = int(item.get("_retries", 0))
		var applied: bool = false
		if str(item.get("type", "")) == "input":
			applied = _apply_player_input(str(item.get("player_id", "")), item.get("data", {}))
		if applied:
			entity_count += 1
		elif retries >= SIDE_QUEUE_RETRY_CAP:
			GameLog.debug("TickService: side-queue item dropped after %d retries (type=%s)" % [retries, str(item.get("type", "?"))])
		else:
			item["_retries"] = retries + 1
			_side_queue.append(item)

	# Step 1: Apply queued player inputs in deterministic order
	# Deterministic by tick-local sequence, or by entity_id hash for fairness
	var player_ids: Array = _input_queues.keys()
	player_ids.sort()
	for player_id in player_ids:
		var inputs: Array = _input_queues[player_id]
		# Sort by tick-local sequence for deterministic ordering
		inputs.sort_custom(_compare_input_sequence)
		for input_data in inputs:
			if _apply_player_input(player_id, input_data):
				entity_count += 1
			else:
				overflow.append({"type": "input", "player_id": player_id, "data": input_data})

	# Step 2: Step mob AI for entities with AI decisions. The entity list is
	# fetched ONCE per tick and handed to the decay/regen passes: the old code
	# asked EntityService for the same array three times per tick.
	var tick_entities: Array = EntityService.get_all_entities() if EntityService else []
	var t_step0: int = Time.get_ticks_usec()
	for entity in tick_entities:
		if _should_step_entity(entity):
			var result = _step_entity(entity)
			if result.has("overflow") and result["overflow"]:
				overflow.append_array(result["overflow"])
			entity_count += 1
	var t_step1: int = Time.get_ticks_usec()

	# Step 3: Decay effects (buffs, dots, regen)
	_decay_effects(tick_entities)
	var t_decay1: int = Time.get_ticks_usec()
	# Step 4: Regen (health, mana, stamina)
	_regen_entities(tick_entities)
	var t_regen1: int = Time.get_ticks_usec()
	_phase2_sections = {
		"step_us": t_step1 - t_step0,
		"decay_us": t_decay1 - t_step1,
		"regen_us": t_regen1 - t_decay1,
		"entities": tick_entities.size(),
	}

	# Step 5: Pull coordinator HLC events (cross-shard)
	if ShardManager:
		var hlc_events = _pull_cross_shard_events()
		if hlc_events.size() > 0:
			_flywheel_momentum = min(FLYWHEEL_MAX_MOMENTUM, _flywheel_momentum + float(CHAOS_CROSS_SHARD) * float(hlc_events.size()))
			_sub_meters["cross_shard"] += float(hlc_events.size()) * 50.0

	# Step 6: Advance wall clock (day/night cycle)
	_advance_wall_clock()

	# Overflow from this tick retries next tick (the retry counter makes
	# the cap apply). The returned overflow stays informational.
	for item in overflow:
		if item is Dictionary:
			item["_retries"] = int(item.get("_retries", 0))
			_side_queue.append(item)

	return {"processed": entity_count, "overflow": overflow}

## Compare input frames by tick-local sequence for deterministic ordering.
static func _compare_input_sequence(a: Dictionary, b: Dictionary) -> bool:
	var seq_a: int = a.get("seq", 0)
	var seq_b: int = b.get("seq", 0)
	return seq_a < seq_b

## Determine if an entity should be stepped this tick.
func _should_step_entity(entity) -> bool:
	if entity == null:
		return false
	# Most bodies (props, plain spawns) declare NONE of the step flags, and a
	# dynamic get() on a missing key walks the whole script property table --
	# measured at ~30 us/entity on 400 plain bodies. Resolve "does this body
	# carry any step flag at all" ONCE and keep it on the node; a plain body
	# then answers false from one meta read per tick.
	var flags: int = entity.get_meta("_syn_step_flags", -1)
	if flags == -1:
		var carries: bool = ("has_input" in entity) or ("needs_ai" in entity) or ("effect_count" in entity)
		flags = 1 if carries else 0
		entity.set_meta("_syn_step_flags", flags)
	if flags == 0:
		return false
	if bool(entity.get("has_input")): return true
	if bool(entity.get("needs_ai")): return true
	return int(entity.get("effect_count", 0)) > 0

## Step a single entity (apply AI, movement, etc.).
## Movement/steering runs in EnemyAI's own physics loop; the tick step
## performs the SERVER-AUTHORITATIVE upkeep: grudge decay on the AI's
## threat memory at tick cadence (tick rate, not frame rate).
func _step_entity(entity) -> Dictionary:
	var overflow: Array = []
	if entity == null or not is_instance_valid(entity) or not entity.is_alive():
		return {"overflow": overflow}
	var ai = entity.get("_ai")
	if ai != null and is_instance_valid(ai):
		# The capability is a property of the AI class, so resolve it ONCE and
		# keep it on the node; a per-tick has_method() scans the method table for
		# every entity in the world.
		var capable: int = ai.get_meta("_syn_decay_grudges", -1)
		if capable == -1:
			capable = 1 if ai.has_method("_decay_grudges") else 0
			ai.set_meta("_syn_decay_grudges", capable)
		if capable == 1:
			ai._decay_grudges()
	return {"overflow": overflow}

## Apply a player input to the game state.
func _apply_player_input(player_id: String, input_data: Dictionary) -> bool:
	if EntityService == null:
		return false
	var entity = EntityService.get_entity(player_id)
	if entity == null:
		return false
	# Input is applied to the entity's state
	# The tree is authoritative - this is the only place state changes
	return true

## Process all queued state tree mutation commands atomically.
## This is called during Phase 2 (World Step) to ensure all mutations
## happen in a single deterministic batch before re-rooting in Phase 3.
func _phase2_mutate() -> Dictionary:
	var processed: int = 0
	var failed: int = 0

	if _state_tree == null or _state_command_buffer.is_empty():
		return {"processed": 0, "failed": 0}

	for command in _state_command_buffer:
		var cmd_type: String = command["type"]
		var success: bool = false

		match cmd_type:
			"insert", "update":
				var path: String = command["path"]
				var entity_id: String = command["entity_id"]
				var state_type: String = command["state_type"]
				var payload: Dictionary = command["payload"]
				_state_tree.insert_state(path, entity_id, state_type, payload)
				success = true

			"delete":
				var path: String = command["path"]
				_state_tree.delete_state(path)
				success = true

			"re_root":
				# Re-root is implicit after mutations; this is a no-op but kept for explicit signaling
				success = true

		if success:
			processed += 1
		else:
			failed += 1

	# Clear the buffer after processing
	_state_command_buffer.clear()

	return {"processed": processed, "failed": failed}

## Decay active effects (buffs, dots) on all entities.
## StatusEffects manage their own timers (duration/tick), so the tick
## is the SERVER-AUTHORITATIVE janitor: advance wall-clock remaining
## duration for duration-type effects, then sweep anything expired,
## inactive, or freed out of each entity's status_effects array.
const StatusEffectScript = preload("res://core/entities/status_effect.gd")

func _decay_effects(entities: Array = []) -> Dictionary:
	var swept: int = 0
	var advanced: int = 0
	if EntityService == null:
		return {"swept": swept, "advanced": advanced}
	var dt: float = _tick_interval / 1000.0
	if entities.is_empty():
		entities = EntityService.get_all_entities()
	for entity in entities:
		if entity == null or not is_instance_valid(entity):
			continue
		# Duck-type the liveness gate (the Entity/Enemy convention):
		# the player body is a CharacterBody3D with an implicit alive
		# state (no is_alive() method), Entities/Enemies have it.
		if entity.has_method("is_alive") and not entity.is_alive():
			continue
		if "status_effects" not in entity or entity.status_effects.is_empty():
			continue
		for effect in entity.status_effects.duplicate():
			if effect == null or not is_instance_valid(effect):
				entity.status_effects.erase(effect)
				swept += 1
				continue
			# DURATION and TICKED effects both carry a duration cap; the
			# wall-clock advance here is the backstop if an effect's own
			# Timer stalls (TICKED effects self-expire via total_ticks,
			# this catches the rest).
			if (effect.tick_behavior == StatusEffectScript.TickBehavior.DURATION \
					or effect.tick_behavior == StatusEffectScript.TickBehavior.TICKED) \
					and effect.remaining_duration > 0.0:
				effect.remaining_duration = maxf(0.0, effect.remaining_duration - dt)
				advanced += 1
			if effect.is_expired() or not effect.is_active:
				# remove_status_effect reverses the effect (it no-ops on
				# already-inactive effects) and erases from the array.
				entity.remove_status_effect(effect)
				swept += 1
	return {"swept": swept, "advanced": advanced}

## Health/mana/stamina regen per tick (rest/combat pacing, scaled by the
## tick interval). Fractional amounts accumulate per entity until a whole
## point applies, so the 50ms tick never rounds regen to zero. The
## percentages come from the combat balance record; the flat stat regen
## still rides the same accumulator, so baseline + skill/status regen
## stack. This is the ONLY owner of baseline regen for every body.
var _regen_health_acc: Dictionary = {}   # entity_id -> float
var _regen_mana_acc: Dictionary = {}     # entity_id -> float
var _regen_stamina_acc: Dictionary = {}  # entity_id -> float

func _combat_balance_record() -> CombatBalanceData:
	if _combat_balance != null:
		return _combat_balance
	var ds = get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_combat_balance"):
		var record = ds.get_combat_balance()
		if record is CombatBalanceData:
			_combat_balance = record
			return _combat_balance
	# A missing record falls back to the schema's declared defaults; the
	# shipped record is the tuning surface, not a second literal table.
	_combat_balance = CombatBalanceData.new()
	return _combat_balance

## The two rate shapes are the same for every body in a tick and only change
## when the balance record is replaced, so they are built once per record.
var _regen_rates_cache: Dictionary = {}
var _regen_rates_src = null


func _regen_rates(in_combat: bool) -> Dictionary:
	var balance := _combat_balance_record()
	if _regen_rates_src != balance:
		_regen_rates_src = balance
		_regen_rates_cache = {
			"rest": {
				"health_pct": balance.health_regen_pct_per_sec,
				"mana_pct": balance.mana_regen_pct_per_sec,
				"stamina_pct": balance.stamina_regen_pct_per_sec,
			},
			"combat": {
				"health_pct": balance.health_regen_combat_pct_per_sec,
				"mana_pct": balance.mana_regen_combat_pct_per_sec,
				"stamina_pct": balance.stamina_regen_combat_pct_per_sec,
			},
		}
	return _regen_rates_cache["combat" if in_combat else "rest"]

## The regen capability bits: a body class either has the surface or it does
## not, so the answer is cached on the node (see _regen_entities).
const REGEN_ALIVE: int = 1
const REGEN_HP: int = 2
const REGEN_MP: int = 4
const REGEN_ST: int = 8
const REGEN_CC: int = 16
const REGEN_STATS: int = 32


func _resolve_regen_flags(entity) -> int:
	var f: int = 0
	if entity.has_method("is_alive"):
		f |= REGEN_ALIVE
	if "current_health" in entity and "max_health" in entity:
		f |= REGEN_HP
	if "current_mana" in entity and "max_mana" in entity:
		f |= REGEN_MP
	if "current_stamina" in entity and "max_stamina" in entity:
		f |= REGEN_ST
	if "combat_component" in entity:
		f |= REGEN_CC
	if "stats" in entity:
		f |= REGEN_STATS
	return f


func _regen_entities(entities: Array = []) -> void:
	if EntityService == null:
		return
	var dt: float = _tick_interval / 1000.0
	if entities.is_empty():
		entities = EntityService.get_all_entities()
	for entity in entities:
		if entity == null or not is_instance_valid(entity):
			continue
		# Every capability below is a property of the BODY CLASS, not of the
		# tick, so resolve the set ONCE and keep it as a bitmask on the node.
		# The old code ran 9 duck-typed lookups (has_method + 8 `in`) per
		# entity per tick -- 3.4 us/entity on 400 bodies.
		var flags: int = int(entity.get_meta("_syn_regen_flags", -1))
		if flags < 0:
			flags = _resolve_regen_flags(entity)
			entity.set_meta("_syn_regen_flags", flags)
		# Duck-type the liveness gate (the Entity/Enemy convention):
		# the player body is a CharacterBody3D with an implicit alive
		# state (no is_alive() method), Entities/Enemies have it.
		if (flags & REGEN_ALIVE) and not entity.is_alive():
			continue
		var eid: String = entity.entity_id
		if eid == "":
			continue
		# The health surface is optional: a live Entity exposes
		# current_health/max_health directly, but a body that only
		# carries a health_component (stub mobs) does not. Guard so
		# regen skips those instead of erroring on a missing field.
		var has_health: bool = (flags & REGEN_HP) != 0
		var has_mana: bool = (flags & REGEN_MP) != 0
		var has_stamina: bool = (flags & REGEN_ST) != 0
		# Baseline regen is selected per body from rest/combat rates; flat
		# authored regen (StatId health_regen/mana_regen, e.g. a
		# "Regeneration" buff) rides the same accumulator, so a body with
		# both heals at the sum. This is the only owner of baseline regen.
		var in_combat: bool = false
		if (flags & REGEN_CC):
			var cc = entity.combat_component
			if cc != null and "in_combat" in cc:
				in_combat = bool(cc.in_combat)
		var rates := _regen_rates(in_combat)
		var health_pct: float = float(rates.get("health_pct", 0.0))
		var mana_pct: float = float(rates.get("mana_pct", 0.0))
		var stamina_pct: float = float(rates.get("stamina_pct", 0.0))
		var has_stats: bool = (flags & REGEN_STATS) != 0
		var flat_hp: float = float(entity.stats.get("health_regen", 0.0)) if has_stats else 0.0
		var flat_mp: float = float(entity.stats.get("mana_regen", 0.0)) if has_stats else 0.0
		var flat_st: float = float(entity.stats.get("stamina_regen", 0.0)) if has_stats else 0.0
		if has_health and (entity.current_health < entity.max_health or flat_hp != 0.0):
			var h_acc: float = float(_regen_health_acc.get(eid, 0.0)) + (float(entity.max_health) * health_pct + flat_hp) * dt
			while h_acc >= 1.0:
				h_acc -= 1.0
				entity.heal(1)
			_regen_health_acc[eid] = h_acc
		else:
			_regen_health_acc.erase(eid)
		if has_mana and (entity.current_mana < entity.max_mana or flat_mp != 0.0):
			var m_acc: float = float(_regen_mana_acc.get(eid, 0.0)) + (float(entity.max_mana) * mana_pct + flat_mp) * dt
			while m_acc >= 1.0:
				m_acc -= 1.0
				entity.current_mana = mini(entity.max_mana, entity.current_mana + 1)
			_regen_mana_acc[eid] = m_acc
		else:
			_regen_mana_acc.erase(eid)
		if has_stamina and (entity.current_stamina < entity.max_stamina or flat_st != 0.0):
			var s_acc: float = float(_regen_stamina_acc.get(eid, 0.0)) + (float(entity.max_stamina) * stamina_pct + flat_st) * dt
			while s_acc >= 1.0:
				s_acc -= 1.0
				if entity.has_method("restore_stamina"):
					entity.restore_stamina(1.0)
				else:
					entity.current_stamina = minf(entity.max_stamina, entity.current_stamina + 1.0)
			_regen_stamina_acc[eid] = s_acc
		else:
			_regen_stamina_acc.erase(eid)

## Pull cross-shard HLC events from the coordinator.
## Absorbs the coordinator's pending event queue into the world step:
## events are returned to the caller (Phase 2 counts chaos per event)
## and the queue is cleared -- each event is processed by exactly one
## tick. Returns array of {event_type, source_shard, source_entity_id,
## payload, hlc_timestamp}.
var _cross_shard_events_absorbed: int = 0

func _pull_cross_shard_events() -> Array:
	var coordinator := get_node_or_null("/root/CoordinatorService")
	if coordinator == null or not coordinator.has_method("get_pending_events"):
		return []
	var events: Array = coordinator.get_pending_events()
	if events.is_empty():
		return []
	if coordinator.has_method("clear_processed_events"):
		coordinator.clear_processed_events()
	_cross_shard_events_absorbed += events.size()
	return events

## Advance the wall clock (day/night cycle).
func _advance_wall_clock() -> void:
	# Drive WorldService time and events from authoritative tick
	if WorldService and WorldService.has_method("tick"):
		WorldService.tick(_tick_interval / 1000.0)

## ============================================================================
## PHASE 3: State Re-root + Diff (10ms budget)
## ============================================================================

## Computes the new state tree root hash and the diff vs. previous root.
## N022 target: <5ms p99 for v1.
## Diff is state-only (no seed bytes - seed chain is recomputable from world_seed + path).
func _phase3_reroot_and_diff() -> Dictionary:
	# Re-root the state tree
	# Only mutated subtrees change hashes
	_current_root_hash = _state_tree.root_hash()

	# Announce through FrameService so world_root_hash() stays the ONE
	# authoritative hash client resync keys off (dedupes internally: no
	# emission when nothing changed between ticks).
	var fs: Node = get_node_or_null("/root/FrameService")
	if fs != null and fs.has_method("touch_world_tree"):
		fs.touch_world_tree()

	# Compute diff vs previous root (state-only diff)
	var diff: Array = []
	if _previous_root_hash != _current_root_hash:
		diff = _state_tree.diff_states(_previous_root_hash, _current_root_hash)

	# Stash for Phase 4 BEFORE rotating the hash pair below: after the
	# rotation _previous_root_hash == _current_root_hash, which used to
	# leave _compute_aoi_diff() gated to an empty diff and clients never
	# received incremental updates in the live flow.
	_last_tick_diff = diff

	# Fold the authoritative root into the seed chain head (empty hash
	# on a first tick with an empty tree is a no-op inside update_root).
	if _current_root_hash.size() > 0:
		_seed_chain.update_root(_current_root_hash)

	# Update previous root hash for next tick
	_previous_root_hash = _current_root_hash

	return {"root_hash": _current_root_hash, "diff": diff, "diff_size": diff.size()}

## ============================================================================
## PHASE 4: Diff Emit (8ms budget)
## ============================================================================

## For each connected client, compute AOI diff, apply LOD, send.
## N014 invariant: every diff is sent within +/-2ms of the tick
## boundary. Wall-clock send timestamps are recorded per client and
## checked in _on_tick against the tick's scheduled end.
func _phase4_diff_emit() -> Dictionary:
	var client_count: int = 0
	var emit_times: Dictionary = {}
	var send_times: Dictionary = {}

	for client_id in _connected_clients:
		var emit_start := Time.get_ticks_msec()
		# T109: resolve the client's LOD tier ONCE per tick (it walked the
		# horde/zone services twice: once in _apply_lod, once in the payload).
		var lod_level: int = _get_client_lod_level(client_id)

		# Compute AOI diff for this client
		var client_diff = _compute_aoi_diff(client_id)

		# Apply LOD - distant clients get L1 summaries, not L0 detail
		var lod_diff = _apply_lod(client_id, client_diff, lod_level)

		# Flatten chunked AOI diff into T3 diff entry array for network transport
		var diff_entries: Array = _flatten_aoi_diff(lod_diff)

		# Send via NetworkManager
		if diff_entries.size() > 0 and NetworkManager and NetworkManager.is_server:
			var payload := {
				"tick": _tick_number,
				"root_hash": _current_root_hash,
				"diff": diff_entries,
				"lod_level": lod_level
			}
			NetworkManager.send_to_peer(client_id, payload)
			client_count += 1
			send_times[client_id] = Time.get_ticks_msec()

		var emit_elapsed := float(Time.get_ticks_msec() - emit_start)
		emit_times[client_id] = emit_elapsed

	return {"clients_emit": client_count, "emit_times": emit_times, "send_times": send_times}

## Worst lateness (ms) of any recorded diff send relative to the tick
## boundary -- the tick's scheduled END (tick_start + TICK_BUDGET_MS),
## when the next tick is due. 0.0 when nothing was sent or every send
## was early/on time. N014 violates when this exceeds N014_TOLERANCE_MS.
func _n014_worst_late_ms(send_times: Dictionary, tick_start_ms: int) -> float:
	var worst: float = 0.0
	for client_id in send_times:
		var send_ms: float = float(send_times[client_id])
		var late: float = send_ms - float(tick_start_ms + TICK_BUDGET_MS)
		if late > worst:
			worst = late
	return worst

## Sends a full scope state snapshot to a specific client.
## Used when client detects hash divergence and requests resync.
## The scope is the player's AOI (Area of Interest).
func send_full_scope_sync(client_id: int) -> void:
	if _state_tree == null or EntityService == null or not NetworkManager or not NetworkManager.is_server:
		return

	var player_id: String = _get_player_id_from_peer(client_id)
	if player_id == "":
		return

	var player = EntityService.get_entity(player_id)
	if player == null:
		return

	var pos: Vector3 = player.global_position if "global_position" in player else Vector3.ZERO

	# Build scope path from player's AOI chunks
	var min_cx: int = int(floor((pos.x - DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var max_cx: int = int(floor((pos.x + DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var min_cz: int = int(floor((pos.z - DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var max_cz: int = int(floor((pos.z + DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))

	# Create a scope path that covers the AOI
	# Use a parent scope path that encompasses all AOI chunks
	var scope_path: String = "world"

	# S16.5 world-scoped resync: the player's OWN world, not the whole
	# tree. ScopeService.world_of is the truth ("main" for globe/bout
	# scopes); the projection unions that world's zones + its state
	# deltas. A moon client's resync never pulls main-globe horde
	# state, and vice versa. Fallback: unscoped snapshot when the
	# projection is absent (deep script mode).
	var full_snapshot: Array = []
	var proj := get_node_or_null("/root/WorldStateProjection")
	if proj != null and proj.has_method("snapshot_for_world"):
		var wid: String = "main"
		var ss := get_node_or_null("/root/ScopeService")
		if ss != null and ss.has_method("world_of"):
			var pw: Variant = ss.world_of(player_id)
			if pw != null and str(pw) != "":
				wid = str(pw)
		full_snapshot = proj.snapshot_for_world(wid)
	if full_snapshot.is_empty():
		full_snapshot = _state_tree.get_full_scope_snapshot(scope_path)
	if full_snapshot.is_empty():
		return

	# Send as full state (empty diff marker in payload)
	var payload := {
		"tick": _tick_number,
		"root_hash": _current_root_hash,
		"diff": full_snapshot,
		"lod_level": 0,
		"is_full_sync": true  # Marker for client to know this is a full resync
	}
	NetworkManager.send_to_peer(client_id, payload)
	GameLog.debug("TickService: Sent full scope sync to client %d (%d entries)" % [client_id, full_snapshot.size()])


## Flatten chunked AOI diff (Dictionary of chunk_key -> Array[diff_entry])
## into a flat Array[diff_entry] for network transport.
func _flatten_aoi_diff(aoi_diff: Dictionary) -> Array:
	var result: Array = []
	for chunk_key in aoi_diff.keys():
		var chunk_changes: Array = aoi_diff[chunk_key]
		for entry in chunk_changes:
			if entry is Array and entry.size() >= 4:
				result.append(entry)
	return result

## === Seam band reads (T0G33P-SYN-8ZKNJ) ===
## The read half of the seam law. `SeamBand` owns the law, the row selection and
## the two mesh doors; these are the production callers: `_seam_pump` drains the
## shard topic once per tick (applying answers, serving the neighbour's asks) and
## `_seam_merge` asks for the foreign band of a client whose box crosses it.
var _seam_reader = null
var _seam_owner = null
var _seam_partner: String = ""
var _seam_topic: String = ""
var _seam_rows_merged: int = 0
var _seam_crossings: int = 0
## The BOX LIST for the tick being computed (T0G3AM-SYN-C347A): player id -> the
## foreign box that client asked for. `_seam_merge` fills it during the AOI pass
## and `_seam_pump` sends ONE request for the whole list, so N boundary clients
## cost one message, not N.
var _seam_boxes: Dictionary = {}
var _seam_batches: int = 0
var _seam_boxes_sent: int = 0


func _seam_shard_id() -> String:
	var sm := get_node_or_null("/root/ShardManager")
	if sm == null:
		return ""
	return str(sm.get("shard_id"))


func _seam_merge(player_id: String, aoi_box: Array, result: Dictionary) -> void:
	if _seam_reader == null or _seam_partner.is_empty():
		return
	var sid := _seam_shard_id()
	if sid.is_empty():
		return
	var foreign: Array = SeamBand.foreign_box(aoi_box, SeamBand.seam_chunk(CHUNK_SIZE), SeamBand.own_west(sid, _seam_partner))
	if foreign.is_empty():
		return
	_seam_crossings += 1
	# The request is NOT sent here: this pass only records the box, and the pump
	# sends the whole list once per tick.
	_seam_boxes[player_id] = foreign
	for entry in _seam_reader.rows_for_box(_seam_partner, foreign, CHUNK_SIZE):
		var key := SeamBand.chunk_key_of_row(entry, CHUNK_SIZE)
		if key.is_empty():
			continue
		if not result.has(key):
			result[key] = []
		(result[key] as Array).append(entry)
		_seam_rows_merged += 1


## One drain per tick: apply the answers (seat half) and serve the neighbour's
## asks (owner half). Nothing happens on a boot with no seam partner.
func _seam_pump() -> void:
	var coord := get_node_or_null("/root/CoordinatorService")
	if coord == null or not coord.has_method("seam_partner"):
		return
	var sid := _seam_shard_id()
	if sid.is_empty():
		return
	var partner := str(coord.seam_partner(sid))
	if partner.is_empty():
		return
	var b = coord.bus()
	if b == null:
		return
	if _seam_reader == null or _seam_partner != partner:
		_seam_reader = SeamBand.Reader.new()
		_seam_owner = SeamBand.Owner.new()
		_seam_partner = partner
		_seam_boxes.clear()
		_seam_topic = str(coord.shard_topic(sid)) if coord.has_method("shard_topic") else "coordinator:shard:" + sid
		b.subscribe(_seam_topic)
	for raw in b.poll(_seam_topic):
		if not (raw is Dictionary):
			continue
		var msg: Dictionary = raw
		match str(msg.get("kind", "")):
			SeamBand.MSG_REQUEST:
				_seam_owner.serve(b, msg, _state_tree, CHUNK_SIZE, sid)
			SeamBand.MSG_REPLY:
				_seam_reader.apply(msg)
			SeamBand.MSG_REFUSED:
				_seam_reader.apply(msg)
	# ONE request per pair per tick carrying EVERY crossing client's box.
	if not _seam_boxes.is_empty():
		_seam_reader.request(b, sid, partner, "", _seam_box_list(), _seam_partner)
		_seam_batches += 1
		_seam_boxes_sent += _seam_boxes.size()
		_seam_boxes.clear()


## The tick's box list as `[[client_id, box], ...]`, in id order so two runs of
## the same tick send the same bytes.
func _seam_box_list() -> Array:
	var out: Array = []
	var ids: Array = _seam_boxes.keys()
	ids.sort()
	for id in ids:
		out.append([str(id), _seam_boxes[id]])
	return out


## The seam's counters (a test or a harness reads the same numbers a log does).
func get_seam_stats() -> Dictionary:
	return {
		"partner": _seam_partner,
		"rows_merged": _seam_rows_merged,
		"crossings": _seam_crossings,
		"batches": _seam_batches,
		"boxes_sent": _seam_boxes_sent,
		"reader": _seam_reader.counters() if _seam_reader != null else {},
		"owner": _seam_owner.counters() if _seam_owner != null else {},
	}

## Get LOD level for a client (0 = full detail, 1 = summary).
## Under high flywheel load the server degrades detail globally: a real,
## deterministic lever (per-client distance tiering arrives with client
## position tracking in Phase 4).
func _get_client_lod_level(client_id: int) -> int:
	# Global load override: degraded service trumps everything.
	if _flywheel_momentum >= FLYWHEEL_HIGH_THRESHOLD:
		return 1
	# Distance tiering: clients with a resolvable AOI whose player is
	# FAR from an active horde zone get L1 summaries (the horde's live
	# half is high-volume); in/near the horde they keep full detail.
	var player_id: String = _get_player_id_from_peer(client_id)
	if _client_far_from_any_horde_zone(player_id):
		return 1
	return 0

## True when the player sits in a zone with an active horde that is NOT
## the player's own -- far clients summarize, participants keep detail.
## Unknown players/missing services degrade to false (full detail).
func _client_far_from_any_horde_zone(player_id: String) -> bool:
	var horde := get_node_or_null("/root/HordeEventService")
	if horde == null or not horde.has_method("active_horde_zones"):
		return false
	var active_zones: Array = horde.active_horde_zones()
	if active_zones.is_empty():
		return false
	var es := get_node_or_null("/root/EntityService")
	var zm := get_node_or_null("/root/ZoneManager")
	if es == null or zm == null or not zm.has_method("get_entity_zone_id"):
		return false
	var player = es.get_entity(player_id)
	if player == null:
		return false
	var player_zone: Variant = zm.get_entity_zone_id(player)
	if player_zone == null or str(player_zone) == "":
		return false
	return not active_zones.has(str(player_zone))

## Extract the instance scope token from a diff path
## "/world/instances/<scope>/..." -> "<scope>" ("" otherwise).
func _instance_scope_from_path(path: String) -> String:
	var p := path.strip_edges()
	if not p.begins_with("/"):
		p = "/" + p
	if not p.begins_with("/world/instances/"):
		return ""
	var rest: String = p.trim_prefix("/world/instances/")
	var slash: int = rest.find("/")
	return rest.substr(0, slash) if slash > 0 else ""

## Compute the AOI diff for a specific client.
## Zone-aware: entries under /world/zones/<z>/... flow to a client when
## the client is IN zone z or z's spatial box overlaps the client's AOI
## chunk square (horde state reaches everyone in/around the horde zone,
## and never leaks to unrelated zones). Position-bearing legacy payloads
## keep the chunk-box filter; everything else (character progress) rides
## the client's center chunk.
func _compute_aoi_diff(client_id: int) -> Dictionary:
	if EntityService == null or _state_tree == null:
		return {}

	var player_id: String = _get_player_id_from_peer(client_id)
	if player_id == "":
		return {}

	var player = EntityService.get_entity(player_id)
	if player == null:
		return {}

	var pos: Vector3 = player.global_position if "global_position" in player else Vector3.ZERO

	var min_cx: int = int(floor((pos.x - DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var max_cx: int = int(floor((pos.x + DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var min_cz: int = int(floor((pos.z - DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var max_cz: int = int(floor((pos.z + DEFAULT_AOI_RADIUS) / float(CHUNK_SIZE)))
	var aoi_box: Array = [min_cx, max_cx, min_cz, max_cz]
	var center_key: String = "%d_%d" % [int(floor(pos.x / float(CHUNK_SIZE))), int(floor(pos.z / float(CHUNK_SIZE)))]

	var player_zone := ""
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_entity_zone_id"):
		var zid: Variant = zm.get_entity_zone_id(player)
		if zid != null:
			player_zone = str(zid)

	# T109: ONE index per tick. Prefer the diff Phase 3 computed for this tick
	# (the hash pair is rotated at the end of Phase 3, so the recompute below
	# only serves direct Phase 4 entry that never ran Phase 3 -- e.g. tests
	# that set the hash pair by hand). The index is keyed by the diff epoch
	# (a stash replacement) or the hash pair (a direct-entry recompute).
	var full_diff: Array = _last_tick_diff
	var index_key: String = "stash:%d" % _aoi_diff_epoch
	if full_diff.is_empty() and _previous_root_hash.size() > 0 and _current_root_hash.size() > 0 and _previous_root_hash != _current_root_hash:
		index_key = "pair:%s:%s" % [str(_previous_root_hash), str(_current_root_hash)]
		if _aoi_index_key == index_key:
			full_diff = _aoi_index_diff
		else:
			full_diff = _state_tree.diff_states(_previous_root_hash, _current_root_hash)
	elif full_diff.is_empty():
		full_diff = []
	if _aoi_index_key != index_key:
		_aoi_index = _build_aoi_index(full_diff)
		_aoi_index_key = index_key
		_aoi_index_diff = full_diff
	var index: Dictionary = _aoi_index

	var result: Dictionary = {}
	for cx in range(min_cx, max_cx + 1):
		for cz in range(min_cz, max_cz + 1):
			result["%d_%d" % [cx, cz]] = []

	# The entries that ride the client's center chunk: its own zone, an
	# overlapping zone box, the instance it is pinned to, and every
	# non-spatial entry (the one delivery law, unchanged).
	# Every list below is sorted by diff index; they are MERGED (linear), not
	# sorted per client -- a 2,000-entry center list sorted per client was the
	# remaining 3 ms/client.
	var center_items: Array = []
	var zones: Dictionary = index.get("zones", {})
	for zone_id in zones:
		var zd: Dictionary = zones[zone_id]
		var box: Array = zd["box"]
		var include: bool = (str(zone_id) == player_zone)
		if not include and not box.is_empty() and _chunk_boxes_overlap(box, aoi_box):
			include = true
		if include:
			center_items = _aoi_merge_sorted(center_items, zd["items"])

	var instances: Dictionary = index.get("instances", {})
	if not instances.is_empty():
		# Deliver when the client's player is pinned to this instance
		# (horde participants): ONE override lookup per client, not per entry.
		var proj := get_node_or_null("/root/WorldStateProjection")
		if proj != null and proj.has_method("get_entity_scope_override"):
			var player_override: String = str(proj.get_entity_scope_override(player_id))
			if player_override.begins_with("instance:"):
				var scope_want: String = player_override.trim_prefix("instance:")
				if instances.has(scope_want):
					center_items = _aoi_merge_sorted(center_items, instances[scope_want])
	# Every non-spatial entry always reaches the client (the one law, unchanged),
	# even when no zone or instance entry matched.
	center_items = _aoi_merge_sorted(center_items, index.get("nonspatial", []))

	# Bucket [diff_index, entry] per chunk: spatial entries only for the AOI
	# chunks that actually have any (the index is keyed by chunk), merged with
	# the center list on the center chunk. The merge restores the exact
	# pre-T109 diff order.
	for cx in range(min_cx, max_cx + 1):
		for cz in range(min_cz, max_cz + 1):
			var ck: String = "%d_%d" % [cx, cz]
			var items: Array = index["spatial"].get(ck, []) if index.get("spatial", {}).has(ck) else []
			if ck == center_key and not center_items.is_empty():
				items = _aoi_merge_sorted(items, center_items)
			if items.is_empty():
				continue
			var bucket: Array = []
			for it in items:
				bucket.append(it[1])
			result[ck] = bucket

	# SEAM: the box may span chunks this shard does not own, and the local index
	# has nothing for them. The seat borrows that band from the shard that owns
	# it (one ask in flight per peer). A refused read leaves the foreign half
	# ABSENT and counted -- never stale rows from an older answer.
	_seam_merge(player_id, aoi_box, result)
	return result


## T109: build the per-tick AOI index from the diff. Every entry is classified
## ONCE per tick (was once per client): zone entries keep their zone box and
## ordered item list, instance entries their scope list, spatial entries are
## decoded once and bucketed by their chunk key, and non-spatial entries ride
## one list. Behaviour of the delivery law is unchanged; only WHERE the work
## happens moves (from per-client to per-tick).
func _build_aoi_index(diff: Array) -> Dictionary:
	var zones: Dictionary = {}      # zone_id -> {"box": Array, "items": [[idx, entry]]}
	var instances: Dictionary = {}  # scope -> [[idx, entry]]
	var spatial: Dictionary = {}    # "cx_cz" -> [[idx, entry]]
	var nonspatial: Array = []      # [[idx, entry]]
	var n: int = 0
	for entry in diff:
		n += 1
		if not entry is Array or entry.size() < 4:
			continue
		# T3 diff paths carry no leading slash (e.g. "world/zones/...");
		# normalize so the zone prefix checks below are shape-agnostic.
		var path: String = str(entry[0])
		if not path.begins_with("/"):
			path = "/" + path
		if path.begins_with("/world/zones/"):
			var zone_id: String = _zone_id_from_path(path)
			if zone_id == "":
				continue
			if not zones.has(zone_id):
				zones[zone_id] = {"box": _zone_chunk_box(zone_id), "items": []}
			(zones[zone_id]["items"] as Array).append([n, entry])
			continue
		if path.begins_with("/world/instances/"):
			var scope: String = _instance_scope_from_path(path)
			if scope == "":
				continue
			if not instances.has(scope):
				instances[scope] = []
			(instances[scope] as Array).append([n, entry])
			continue
		# Everything else: decode the payload ONCE (not per client) to learn
		# whether the entry is spatial; a position-bearing entry rides its
		# chunk key, a non-spatial entry always reaches the client.
		var value_bytes: PackedByteArray = entry[3]
		if value_bytes == null or value_bytes.size() == 0:
			continue
		var value: Variant = bytes_to_var(value_bytes)
		if value is Dictionary and value.has("position_x"):
			var ex: float = float(value.get("position_x", 0.0))
			var ez: float = float(value.get("position_z", 0.0))
			var key: String = "%d_%d" % [int(floor(ex / float(CHUNK_SIZE))), int(floor(ez / float(CHUNK_SIZE)))]
			if not spatial.has(key):
				spatial[key] = []
			(spatial[key] as Array).append([n, entry])
		else:
			nonspatial.append([n, entry])
	return {"zones": zones, "instances": instances, "spatial": spatial, "nonspatial": nonspatial}


## T109: merge two [diff_index, entry] lists that are each sorted by index.
## Linear in the output; returns an input list unchanged when the other is empty.
static func _aoi_merge_sorted(a: Array, b: Array) -> Array:
	if a.is_empty():
		return b
	if b.is_empty():
		return a
	var out: Array = []
	var na: int = a.size()
	var nb: int = b.size()
	var ia: int = 0
	var ib: int = 0
	while ia < na and ib < nb:
		if int((a[ia] as Array)[0]) <= int((b[ib] as Array)[0]):
			out.append(a[ia])
			ia += 1
		else:
			out.append(b[ib])
			ib += 1
	while ia < na:
		out.append(a[ia])
		ia += 1
	while ib < nb:
		out.append(b[ib])
		ib += 1
	return out


## Extract the zone id from a zone-scoped tree path:
## "/world/zones/<zone>/..." -> "<zone>" ("" when the shape is wrong).
func _zone_id_from_path(path: String) -> String:
	var prefix := "/world/zones/"
	if not path.begins_with(prefix):
		return ""
	var rest := path.substr(prefix.length())
	var slash := rest.find("/")
	return rest.substr(0, slash) if slash >= 0 else rest

## Chunk box [min_cx, max_cx, min_cz, max_cz] covering a zone's extent
## (center +/- radius, snapped to chunks); empty when the zone is
## unknown to ZoneManager.
func _zone_chunk_box(zone_id: String) -> Array:
	var zm := get_node_or_null("/root/ZoneManager")
	if zm == null or not zm.has_method("get_zone"):
		return []
	var zone: Variant = zm.get_zone(zone_id)
	if zone == null:
		return []
	# ZoneData carries zone_center/zone_radius; stub dictionaries in
	# tests may use center/radius. Duck-type both shapes.
	var center: Vector3 = Vector3.ZERO
	var radius: float = 0.0
	if "zone_center" in zone:
		center = zone.zone_center
	elif "center" in zone:
		center = zone.center
	if "zone_radius" in zone:
		radius = float(zone.zone_radius)
	elif "radius" in zone:
		radius = float(zone.radius)
	if radius <= 0.0:
		return []
	return [
		int(floor((center.x - radius) / float(CHUNK_SIZE))),
		int(floor((center.x + radius) / float(CHUNK_SIZE))),
		int(floor((center.z - radius) / float(CHUNK_SIZE))),
		int(floor((center.z + radius) / float(CHUNK_SIZE))),
	]

## Component-wise overlap of two [min_cx, max_cx, min_cz, max_cz] boxes.
func _chunk_boxes_overlap(a: Array, b: Array) -> bool:
	if a.size() != 4 or b.size() != 4:
		return false
	return int(a[0]) <= int(b[1]) and int(b[0]) <= int(a[1]) \
			and int(a[2]) <= int(b[3]) and int(b[2]) <= int(a[3])

## Apply LOD to a diff - distant/degraded clients get L1 summaries.
func _apply_lod(client_id: int, diff: Dictionary, lod_level: int = -1) -> Dictionary:
	var level: int = lod_level if lod_level >= 0 else _get_client_lod_level(client_id)
	if level <= 0:
		return diff
	# L1 summary: strip payload bytes on the high-volume live half
	# (/world/zones/...). Structure (path + hashes) survives so clients
	# can still count changes and request a targeted zone resync;
	# low-volume entries (character progress) keep full detail.
	var result: Dictionary = {}
	for chunk_key in diff.keys():
		var entries: Array = []
		for entry in diff[chunk_key]:
			if entry is Array and entry.size() >= 4 and str(entry[0]).begins_with("/world/zones/"):
				entries.append([entry[0], entry[1], entry[2], PackedByteArray()])
			else:
				entries.append(entry)
		result[chunk_key] = entries
	return result

## ============================================================================
## PHASE 5: Persistence (async)
## ============================================================================

## Postgres snapshot of root hash, Redis tick cache update,
## Redis LRU update, materialized intersections update.
## Runs after the tick has emitted, into the next tick.
func _phase5_persistence() -> void:
	# Cancel previous task if still running
	if _persistence_task and is_instance_valid(_persistence_task):
		_persistence_task.cancel()

	# Fire and forget - async, does not block the tick
	var task := _Task.new()
	add_child(task)

	task._setup(func() -> void:
		# Snapshot root hash to Postgres (N017)
		var ar = _adapter_registry()
		if ar and _current_root_hash.size() > 0:
			var store = ar.get_persistence("world_state")
			if store:
				var root_key := "tick:%d:root" % _tick_number
				# Batch the root snapshot with other world state
				var entries: Dictionary = {
					root_key: {"root_hash": _current_root_hash.hex_encode(), "tick": _tick_number},
					"world_state:latest_tick": _tick_number,
					"world_state:latest_root": _current_root_hash.hex_encode(),
				}
				if store.has_method("set_many"):
					store.set_many(entries)
				else:
					for key in entries.keys():
						store.set_kv(key, entries[key])

				# Bound the per-tick root history: prune keys older
				# than the retention window (nothing reads them back;
				# the latest_* pointers above are the live reads).
				_persisted_root_keys.append(root_key)
				var stale: Array = []
				while _persisted_root_keys.size() > TICK_ROOT_HISTORY:
					stale.append(_persisted_root_keys.pop_front())
				if stale.size() > 0 and store.has_method("delete_many"):
					store.delete_many(stale)

		# Update Redis tick cache (N013)
		ar = _adapter_registry()
		if ar:
			var cache = ar.get_cache("tick_cache")
			if cache:
				var cache_entries: Dictionary = {
					"current_tick": str(_tick_number),
					"current_root": _current_root_hash.hex_encode(),
					"intersections:last_tick": str(_tick_number),
				}
				if cache.has_method("set_many"):
					cache.set_many(cache_entries)
				else:
					for key in cache_entries.keys():
						cache.set(key, cache_entries[key])

		# Update Redis LRU (N013)
		ar = _adapter_registry()
		if ar:
			var cache = ar.get_cache("tick_cache")
			if cache:
				cache.touch("world_state")

		if verbose_ticks:
			GameLog.debug("TickService: Phase 5 persistence complete for tick %d" % _tick_number)
	)
	task.start()
	_persistence_task = task

## ============================================================================
## PHASE 6: Predicted Prefetch -- RETIRED
## ============================================================================
## The old planar predictive prefetch (Markov over the floor(pos/100) chunk
## grid, LOD-promoting into LODManager, then WorldService.generate_chunk) is
## gone: its addresses pointed at nothing the clipmap streams. The idea moved
## to the canonical read side -- PropLayer.enable_prefetch() warms the
## predicted PropChunk cell the viewer is heading into (frame/srv/markov.gd).
## N017 boot policy: the per-tick root history keys ("tick:N:root")
## are write-only telemetry -- nothing reads them back; the live reads
## are the world_state:latest_* pointers -- and the retention window
## (TICK_ROOT_HISTORY) only covers the CURRENT session. Any such key
## present at boot is therefore an orphan of a previous session:
## delete them all, once, for a clean slate. Best-effort: stores
## without the query shim skip cleanup (the session window still
## bounds current growth).
func _cleanup_orphan_root_keys() -> void:
	var ar = _adapter_registry()
	if ar == null:
		return
	var store = ar.get_persistence("world_state")
	if store == null or not store.has_method("query"):
		return
	var rows: Array = store.query("SELECT key FROM kv WHERE key LIKE 'tick:%'", [])
	var orphan_keys: Array = []
	for row in rows:
		if row is Dictionary and row.has("key"):
			var k: String = str(row["key"])
			if k.begins_with("tick:") and k.ends_with(":root"):
				orphan_keys.append(k)
	if orphan_keys.is_empty():
		return
	var removed: int = 0
	if store.has_method("delete_many"):
		removed = store.delete_many(orphan_keys)
	else:
		for k in orphan_keys:
			store.delete(k)
			removed += 1
	GameLog.info("TickService: N017 boot cleanup removed %d orphan tick-root key(s)" % removed)

## ============================================================================
## FLYWHEEL MANAGEMENT
## ============================================================================

## Decay the flywheel momentum.
func _flywheel_decay() -> void:
	_flywheel_momentum = max(0.0, _flywheel_momentum - FLYWHEEL_DECAY)

## Update sub-meters based on the current tick's activity.
func _flywheel_update_sub_meters() -> void:
	# Decay sub-meters
	for key in _sub_meters.keys():
		_sub_meters[key] = max(0.0, _sub_meters[key] - 0.1)

	var flywheel_data := {
		"momentum": _flywheel_momentum,
		"sub_meters": _sub_meters.duplicate(),
	}
	flywheel_updated.emit(_flywheel_momentum, _sub_meters)

## Get current flywheel momentum.
func get_flywheel_momentum() -> float:
	return _flywheel_momentum

## Get current sub-meters.
func get_sub_meters() -> Dictionary:
	return _sub_meters.duplicate()

## ============================================================================
## PUBLIC API
## ============================================================================

## Returns the current authoritative state tree root hash.
func get_root_hash() -> PackedByteArray:
	return _current_root_hash

## Returns the state tree (read-only between ticks).
func get_state_tree() -> StateTreeScript:
	return _state_tree

## Returns whether the tree is currently read-only.
func is_read_only() -> bool:
	return _is_read_only

## Returns the current tick number.
func get_tick_number() -> int:
	return _tick_number

## Returns the current tick interval in milliseconds.
func get_tick_interval() -> float:
	return _tick_interval

## Register a connected client for diff emission.
func register_client(client_id: int) -> void:
	if not _connected_clients.has(client_id):
		_connected_clients.append(client_id)
		GameLog.debug("TickService: Client %d registered" % client_id)

## Unregister a connected client.
func unregister_client(client_id: int) -> void:
	_connected_clients.erase(client_id)
	# Queued inputs are keyed by player_id, not peer id; resolve before
	# erasing. Phase 1 clears the queues every tick, so a failed
	# resolution self-heals next tick either way.
	var player_id: String = _get_player_id_from_peer(client_id)
	if player_id != "":
		_input_queues.erase(player_id)
	GameLog.debug("TickService: Client %d unregistered" % client_id)

## Queue a state tree mutation command for atomic application in Phase 2.
## This is the ONLY way to mutate the state tree. Direct mutations from RPC callbacks,
## agent connectors, or timers are forbidden.
##
## Command types:
##   insert: {"type": "insert", "path": String, "entity_id": String, "state_type": String, "payload": Dictionary}
##   update: {"type": "update", "path": String, "entity_id": String, "state_type": String, "payload": Dictionary}
##   delete: {"type": "delete", "path": String}
##   re_root: {"type": "re_root"} (triggers re-root; normally automatic after mutations)
func queue_state_command(command: Dictionary) -> void:
	if command == null or not command.has("type"):
		push_error("TickService.queue_state_command: invalid command (missing type)")
		return
	var cmd_type: String = command["type"]
	if cmd_type not in ["insert", "update", "delete", "re_root"]:
		push_error("TickService.queue_state_command: unknown command type '%s'" % cmd_type)
		return
	if cmd_type in ["insert", "update"] and (not command.has("path") or not command.has("entity_id") or not command.has("state_type") or not command.has("payload")):
		push_error("TickService.queue_state_command: insert/update command missing required fields")
		return
	if cmd_type == "delete" and not command.has("path"):
		push_error("TickService.queue_state_command: delete command missing path")
		return
	_state_command_buffer.append(command)

## Returns the number of pending state commands.
func get_pending_command_count() -> int:
	return _state_command_buffer.size()

## Returns the number of overflow items waiting in the side queue
## (carried work from previous ticks; drains each Phase 2).
func get_side_queue_size() -> int:
	return _side_queue.size()

## Submit chaos to the flywheel from external sources (NPC events, entity signals).
func add_chaos(source: String, amount: float) -> void:
	_flywheel_momentum = min(FLYWHEEL_MAX_MOMENTUM, _flywheel_momentum + amount)
	match source:
		"mob_ai":
			_sub_meters["mob_ai"] += amount
		"cross_shard":
			_sub_meters["cross_shard"] += amount
		"generation":
			_sub_meters["wall_clock"] += amount
		_:
			_sub_meters["wall_clock"] += amount

## ============================================================================
## INTERNAL HELPERS
## ============================================================================

## Task helper class for async phase execution.
class _Task extends Node:
	var _task_func: Callable = Callable()
	var _is_running: bool = false

	func _setup(callback: Callable) -> void:
		_task_func = callback

	func start() -> void:
		_is_running = true
		# Use call_deferred to run async after the current frame
		call_deferred("_execute")

	func _execute() -> void:
		if not _is_running or not _task_func.is_valid():
			if is_instance_valid(self):
				queue_free()
			return
		_is_running = false
		_task_func.call()
		if is_instance_valid(self):
			queue_free()

	func cancel() -> void:
		_is_running = false
		if is_instance_valid(self):
			queue_free()
