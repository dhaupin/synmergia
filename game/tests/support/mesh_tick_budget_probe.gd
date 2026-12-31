## mesh_tick_budget_probe.gd -- deterministic world-state proof for the
## T151-SYN-16B6T round 10 shard tick budget.
##
## Drives a fixed, order-sensitive simulated shard world through the SAME
## shard_tick_budget.gd clock/carry queue used by mesh_shard.gd and
## mesh_packed_shard.gd, once with no stall and once with an injected 500 ms
## external stall while work is pending. Both runs must drain every queue and
## end with the same entities, the same ordered emitted route sequence, the
## same final per-peer broadcast rows and the same state digest.
##
## Run under the minimal shard project:
##   godot --headless --path srv/scale_shard \
##     --script "$PWD/game/tests/support/mesh_tick_budget_probe.gd"
extends SceneTree

const ShardTickBudget = preload("res://core/mesh/shard_tick_budget.gd")

const BUDGET_US: int = 50000
const STALL_US: int = 500000
const WORK_US_UPDATE: int = 700
const WORK_US_ROUTE: int = 900
const WORK_US_BROADCAST: int = 250
const ENTITY_COUNT: int = 100
const INBOUND_COUNT: int = 600
const EMIT_COUNT: int = 150
const MAX_TICKS: int = 1000

var _now_us: int = 0
var _entities: Dictionary = {}
var _emitted: Array = []
var _peer_views: Dictionary = {}
var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _clock() -> int:
	return _now_us


func _apply_event(raw: Variant) -> void:
	var ev: Dictionary = raw
	var key: String = str(ev.get("peer", ""))
	var value: int = int(_entities.get(key, 0))
	var seq: int = int(ev.get("seq", 0))
	var delta: int = int(ev.get("delta", 0))
	_entities[key] = (value * 31 + seq + delta) % 1000003
	_now_us += WORK_US_UPDATE


func _apply_emit(raw: Variant) -> void:
	var ev: Dictionary = raw
	_emitted.append(int(ev.get("seq", -1)))
	_now_us += WORK_US_ROUTE


func _make_events() -> Array:
	var events: Array = []
	for seq in range(INBOUND_COUNT):
		events.append({
			"seq": seq,
			"peer": "e%d" % (seq % ENTITY_COUNT),
			"delta": (seq * 7 + 3) % 31,
		})
	return events


func _make_emits() -> Array:
	var emits: Array = []
	for seq in range(EMIT_COUNT):
		emits.append({"seq": seq})
	return emits


func _canonical(events: Array) -> String:
	var ent_keys: Array = _entities.keys()
	ent_keys.sort()
	var ent_rows: Array = []
	for key in ent_keys:
		ent_rows.append([str(key), int(_entities[key])])
	var view_keys: Array = _peer_views.keys()
	view_keys.sort()
	var view_rows: Array = []
	for key in view_keys:
		view_rows.append([str(key), int(_peer_views[key])])
	return JSON.stringify({
		"entities": ent_rows,
		"peer_views": view_rows,
		"emitted": _emitted,
		"expected_events": events.size(),
	})


func _run_scenario(events: Array, emits: Array, inject_stall: bool) -> Dictionary:
	_now_us = 0
	_entities = {}
	for i in range(ENTITY_COUNT):
		_entities["e%d" % i] = (i * 17 + 3) % 997 + 100
	_emitted = []
	_peer_views = {}
	var budget = ShardTickBudget.new(BUDGET_US, Callable(self, "_clock"))
	budget.enqueue_emit(emits)
	# First half arrives immediately. The second half arrives in five 60-event
	# chunks at ticks 4..8 in the baseline run; in the stalled run all of it
	# arrived during the 500 ms external freeze, so tick 4 resumes with a
	# larger backlog. The FIFO event order (seq 300..599) is identical.
	budget.enqueue_routed(events.slice(0, INBOUND_COUNT / 2))
	var second_half: Array = events.slice(INBOUND_COUNT / 2)
	var chunk_size: int = second_half.size() / 5
	var ticks: int = 0
	var deferred_ticks: int = 0
	var max_tick_work_us: int = 0
	var broadcast_cursor: int = 0
	var stall_injected: bool = false
	while ticks < MAX_TICKS:
		if inject_stall and ticks == 4 and not stall_injected:
			_now_us += STALL_US
			stall_injected = true
		budget.begin_tick(_now_us)
		if ticks == 4:
			if inject_stall:
				budget.enqueue_routed(second_half)
			else:
				budget.enqueue_routed(second_half.slice(0, chunk_size))
		elif not inject_stall and ticks >= 5 and ticks <= 8:
			var chunk_i: int = ticks - 5
			var from_i: int = (chunk_i + 1) * chunk_size
			var to_i: int = mini(second_half.size(), from_i + chunk_size)
			budget.enqueue_routed(second_half.slice(from_i, to_i))
		# Inbound routed work and route emission share the same tick budget
		# and FIFO carry queue helper the shard scripts use.
		budget.drain_pending("routed", Callable(self, "_apply_event"))
		budget.drain_pending("emit", Callable(self, "_apply_emit"))
		# Once both work queues are empty, run the budgeted final broadcast
		# pass over all 100 peers; its cursor carries across ticks.
		if budget.pending_routed_count() == 0 and budget.pending_emit_count() == 0 \
				and broadcast_cursor < ENTITY_COUNT:
			while broadcast_cursor < ENTITY_COUNT:
				if budget.expired(ShardTickBudget.DRAIN_RESERVE_US):
					budget.note_deferred()
					break
				var peer_key: String = "e%d" % broadcast_cursor
				_peer_views[peer_key] = int(_entities.get(peer_key, 0))
				broadcast_cursor += 1
				_now_us += WORK_US_BROADCAST
		var deferred: bool = budget.finish_tick()
		if deferred:
			deferred_ticks += 1
		var tick_work_us: int = _now_us - budget.start_us
		if tick_work_us > max_tick_work_us:
			max_tick_work_us = tick_work_us
		ticks += 1
		if budget.pending_routed_count() == 0 and budget.pending_emit_count() == 0 \
				and broadcast_cursor >= ENTITY_COUNT:
			break
	var canonical: String = _canonical(events)
	return {
		"ticks": ticks,
		"deferred_ticks": deferred_ticks,
		"max_tick_work_us": max_tick_work_us,
		"pending_routed": budget.pending_routed_count(),
		"pending_emit": budget.pending_emit_count(),
		"pending_routed_max": budget.pending_routed_max,
		"entities": _entities.duplicate(true),
		"peer_views": _peer_views.duplicate(true),
		"emitted": _emitted.duplicate(),
		"canonical": canonical,
		"digest": canonical.sha256_text(),
		"stall_us": STALL_US if stall_injected else 0,
	}


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("PASS: " + label)
	else:
		_fail += 1
		print("FAIL: " + label)


func _run() -> void:
	var events: Array = _make_events()
	var emits: Array = _make_emits()
	var base: Dictionary = _run_scenario(events, emits, false)
	var stalled: Dictionary = _run_scenario(events, emits, true)
	print("baseline: ticks=%d deferred_ticks=%d max_tick_work_us=%d pending_routed_max=%d" % [
		int(base["ticks"]), int(base["deferred_ticks"]),
		int(base["max_tick_work_us"]), int(base["pending_routed_max"])])
	print("stalled: ticks=%d deferred_ticks=%d max_tick_work_us=%d pending_routed_max=%d stall_us=%d" % [
		int(stalled["ticks"]), int(stalled["deferred_ticks"]),
		int(stalled["max_tick_work_us"]), int(stalled["pending_routed_max"]),
		int(stalled["stall_us"])])
	_check(int(base["max_tick_work_us"]) <= BUDGET_US,
		"baseline tick work stayed within 50 ms (max %d us)" % int(base["max_tick_work_us"]))
	_check(int(stalled["max_tick_work_us"]) <= BUDGET_US,
		"stalled tick work stayed within 50 ms (max %d us)" % int(stalled["max_tick_work_us"]))
	_check(int(base["deferred_ticks"]) > 0 and int(stalled["deferred_ticks"]) > 0,
		"both runs carried work across ticks (deferred %d / %d)" % [
			int(base["deferred_ticks"]), int(stalled["deferred_ticks"])])
	_check(int(stalled["stall_us"]) == STALL_US,
		"stalled run injected the 500 ms external stall")
	_check(int(base["pending_routed"]) == 0 and int(base["pending_emit"]) == 0
			and int(stalled["pending_routed"]) == 0 and int(stalled["pending_emit"]) == 0,
		"all carry queues drained (pending routed/emit %d/%d / %d/%d)" % [
			int(base["pending_routed"]), int(base["pending_emit"]),
			int(stalled["pending_routed"]), int(stalled["pending_emit"])])
	_check(base["entities"] == stalled["entities"],
		"final world entities identical with and without a stall")
	_check(base["peer_views"] == stalled["peer_views"],
		"final broadcast peer state identical with and without a stall")
	_check(base["emitted"] == stalled["emitted"] and (base["emitted"] as Array).size() == EMIT_COUNT,
		"ordered emitted route sequence identical with and without a stall (%d routes)" % EMIT_COUNT)
	_check(str(base["digest"]) == str(stalled["digest"]),
		"FINAL STATE SAME digest=%s" % str(base["digest"]))
	print("=== MESH TICK BUDGET PROBE: %d passed / %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
