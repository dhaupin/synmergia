## mesh_packed_shard.gd -- several logical mesh shards in ONE Godot process
## (scale round 9, T151-SYN-16B6T).
##
## Each logical shard gets its own real NetworkManager instance (its own
## SceneMultiplayer API and ENet server on its own UDP port), its own real
## TcpShardBus connection to the mesh broker, its own roster, route emission,
## tick slicing and tick statistics. The process shares one SceneTree loop,
## one RSS sample stream and one app firewall stub.
##
## Run from the minimal project (--path srv/scale_shard) with an absolute
## script path. The harness omits SHARD_BUS_BACKEND for packed processes so
## the CoordinatorService autoload stays on its memory bus; this script builds
## its own real TcpShardBus per shard from MESH_BROKER_HOST/MESH_BROKER_PORT.
##
## Args (all --key=value):
##   --shard_ids=shard_1,shard_2,... --ports=p1,p2,...
##   --target_shards=shard_2,... --tick_phases_us=0,0,... (optional)
##   --clients=N --seat_cap=N --proc_group=G --hold=N
##   --events_per_sec=N --aoi_radius=F --delta=0|1 --churn=0|1
##   --mem_every_ms=N --settle_ms=N --stop_file=path
##   --tick_slice_us=N --tick_budget_us=N --loop_delay_ms=N
##   --game_log=warn|info|debug (default warn; see mesh_shard.gd)
##   --stall_gap_us=N --stall_expected=K (tick_budget_us default 50000,
##   clamped 1000..50000; unfinished broadcast slices, routed messages and
##   route credit carry to the next tick; TICK_BUDGET_US env is a fallback)
##
## Prints SHARD READY per shard, SHARD POOL READY once, SHARD MEM once per
## mem interval for the process, SHARD IDLE per shard, SHARD POOL IDLE once,
## SHARD STALL per detected freeze, and SHARD RESULT per shard at exit.
extends SceneTree

const TICK_USEC: int = 50000
const TICK_BUDGET_US: int = 50000
const QUIET_EXIT_MS: int = 3000
const JOIN_WAIT_MS: int = 60000
const GRID_SPACING_M: float = 12.0
const HARNESS_MAX_SEATS: int = 512
const GRID_ORIGIN: Vector3 = Vector3(10.0, 0.0, 40.0)
const ROUTE_TOPIC: String = "coordinator:route"
const EVENTS_TOPIC: String = "coordinator:events"
const MESH_TOPIC: String = "coordinator:mesh"
const SHARD_TOPIC_PREFIX: String = "coordinator:shard:"
const MSG_SHARD_ROUTE: String = "shard_route"
const MSG_SHARD_ROUTED: String = "shard_routed"
const RECOVERY_TICKS: int = 20

var _args_cfg: Dictionary = {}
var _shards: Array = []
var _proc_group: int = 1
var _mem_every_ms: int = 5000
var _loop_delay_ms: int = 1
var _hold_sec: int = 40
var _settle_ms: int = 1500
var _stop_file: String = ""
var _rss_kb: int = -1
var _pool_idle_printed: bool = false


class ShardHost:
	extends RefCounted

	const TICK_USEC: int = 50000
	const TICK_BUDGET_US: int = 50000
	const TICK_BUDGET_MIN_US: int = 1000
	const ShardTickBudget = preload("res://core/mesh/shard_tick_budget.gd")
	const TickLatencyHist = preload("res://core/mesh/tick_latency_hist.gd")
	const JOIN_WAIT_MS: int = 60000
	const GRID_SPACING_M: float = 12.0
	const GRID_ORIGIN: Vector3 = Vector3(10.0, 0.0, 40.0)
	const ROUTE_TOPIC: String = "coordinator:route"
	const SHARD_TOPIC_PREFIX: String = "coordinator:shard:"
	const MSG_SHARD_ROUTE: String = "shard_route"
	const MSG_SHARD_ROUTED: String = "shard_routed"
	const RECOVERY_TICKS: int = 20
	const TICK_SLICE_DEFAULT_US: int = 6000
	const TICK_SLOW_LOG_US: int = 25000

	var shard_id: String = "shard_1"
	var target_shard: String = "shard_2"
	var shard_topic: String = ""
	var port: int = 18401
	var proc_group: int = 1
	var proc_shards: int = 1
	var expected: int = 8
	var cap: int = 0
	var cap_base: int = 100
	var grid_cols: int = 10
	var root_hash: PackedByteArray = PackedByteArray()
	var tick: int = 0
	var joins: int = 0
	var leaves: int = 0
	var peak_peers: int = 0
	var last_join_ms: int = 0
	var ready_ms: int = 0
	var first_join_ms: int = -1
	var last_join_rel_ms: int = -1
	var prev_tick_us: int = 0
	var tick_gap_max_us: int = 0
	## Round 11: fixed-memory histograms; 16 packed logical shards used to
	## retain ~13.6 MB of per-tick samples over a 30-minute soak.
	var tick_hist = TickLatencyHist.new()
	var tick_over_budget: int = 0
	var tick_slice_us: int = TICK_SLICE_DEFAULT_US
	var tick_budget_us: int = TICK_BUDGET_US
	var tick_budget = null
	var routed_apply_cb: Callable = Callable()
	var bus_rx_deferred_max: int = 0
	## Round 11: reuse one bundle snapshot across deferred broadcast slices and
	## report per-phase maxima for over-budget attribution.
	var bundle_state: Dictionary = {}
	var bundle_built: bool = false
	var phase_bundle_max_us: int = 0
	var phase_broadcast_max_us: int = 0
	var phase_poll_max_us: int = 0
	var phase_emit_max_us: int = 0
	var tick_phase_us: int = 0
	var tick_slice_state: Dictionary = {"cursor": 0, "done": true}
	var tick_slices_deferred: int = 0
	var tick_peers_deferred_max: int = 0
	var tick_peers_deferred_total: int = 0
	var tick_processed_total: int = 0
	## Wire bytes the scoped/delta broadcast actually put on the socket. This is
	## the number the AOI/diff measurements are judged by (T0G2W3-SYN-SES4E).
	var peer_bytes_total: int = 0
	var peer_bytes_max: int = 0
	var peer_rows_total: int = 0
	var rows_full_max: int = 0
	var peer_skipped_total: int = 0
	var bytes_ticks: int = 0

	var stall_gap_us: int = 0
	var stall_expected: int = 1
	var stall_seen: bool = false
	var stall_count: int = 0
	var stall_gap_max_us: int = 0
	var post_stall_tick_hist = TickLatencyHist.new()
	var post_stall_over_budget: int = 0
	var recovery_active: bool = false
	var recovery_current: Array = []
	var recovery_started: int = 0
	var recovery_window_ticks: Array = []
	var recovery_window_p99: Array = []
	var recovery_window_max: Array = []
	var recovery_window_over: Array = []
	var recovery_window_p50: Array = []
	## Backward-compatible first-stall recovery fields.
	var recovery_tick_hist = TickLatencyHist.new()
	var recovery_over_budget: int = 0
	var events_per_sec: int = 0
	var emit_credit: float = 0.0
	var route_seq: int = 0
	var route_emitted: int = 0
	var route_by_player_tx: int = 0
	var route_by_shard_tx: int = 0
	var route_publish_fail: int = 0
	var routed_received: int = 0
	var routed_foreign: int = 0
	var routed_same_source: int = 0
	var routed_batches_max: int = 0
	var routed_by_player_rx: int = 0
	var routed_by_shard_rx: int = 0
	var next_slot: int = 0
	var peer_player: Dictionary = {}
	var peer_slot: Dictionary = {}
	var live_slots: Dictionary = {}
	var roster_adds: int = 0
	var roster_removes: int = 0
	var churn: bool = false
	var aoi_radius: float = 25.0
	var delta: bool = true
	var nm = null
	var bus = null
	var next_tick_us: int = 0
	var idle_printed: bool = false
	var empty_since_ms: int = -1
	var done: bool = false
	var started_ms: int = 0
	var wall_ms: int = 0
	var proc_rss_kb: int = -1

	func setup(sid: String, prt: int, target: String, phase_us: int, args: Dictionary, group: int, nshards: int) -> void:
		shard_id = sid
		shard_topic = SHARD_TOPIC_PREFIX + sid
		port = prt
		target_shard = target
		tick_phase_us = clampi(phase_us, 0, TICK_USEC - 1)
		proc_group = group
		proc_shards = nshards
		expected = int(args.get("clients", "8"))
		tick_slice_us = int(args.get("tick_slice_us", str(TICK_SLICE_DEFAULT_US)))
		if tick_slice_us < 0:
			tick_slice_us = 0
		elif tick_slice_us > 0 and tick_slice_us < 250:
			tick_slice_us = 250
		var budget_raw: String = str(args.get("tick_budget_us", OS.get_environment("TICK_BUDGET_US"))).strip_edges()
		if budget_raw == "":
			budget_raw = str(TICK_BUDGET_US)
		tick_budget_us = clampi(int(budget_raw), TICK_BUDGET_MIN_US, TICK_BUDGET_US)
		tick_budget = ShardTickBudget.new(tick_budget_us, Callable())
		routed_apply_cb = Callable(self, "_apply_routed")
		stall_gap_us = max(0, int(args.get("stall_gap_us", "0")))
		stall_expected = max(1, int(args.get("stall_expected", "1")))
		churn = str(args.get("churn", "0")) == "1"
		var aoi_text: String = str(args.get("aoi_radius", "25")).strip_edges()
		if aoi_text == "":
			aoi_text = "25"
		aoi_radius = float(aoi_text)
		delta = str(args.get("delta", "1")) == "1"
		events_per_sec = int(args.get("events_per_sec", "0"))
		if args.has("seat_cap"):
			cap = int(str(args.get("seat_cap", "0")))
		else:
			cap = max(100, expected)
		grid_cols = max(1, int(ceil(sqrt(float(cap)))))
		root_hash.resize(32)
		root_hash.fill(7)

	func attach(nm_node, bus_obj) -> void:
		nm = nm_node
		bus = bus_obj
		nm.peer_connected.connect(_on_peer_joined)
		nm.peer_disconnected.connect(_on_peer_left)

	func live_peers() -> int:
		return nm.connected_peers.size() if nm != null else 0

	func publish_roster(kind: String, player_id: String, count: int) -> void:
		if bus == null:
			return
		var envelope: Dictionary = {
			"event_type": MSG_SHARD_ROUTE,
			"source_shard": shard_id,
			"source_entity_id": player_id,
			"hlc_timestamp": Time.get_ticks_usec(),
			"payload": {"kind": kind, "player_id": player_id, "count": count},
		}
		bus.publish(ROUTE_TOPIC, envelope)

	func _on_peer_joined(peer_id: int) -> void:
		joins += 1
		last_join_ms = Time.get_ticks_msec()
		var rel: int = last_join_ms - ready_ms
		if first_join_ms < 0:
			first_join_ms = rel
		last_join_rel_ms = rel
		var cap_eff: int = max(1, cap)
		var slot: int = -1
		for k in range(cap_eff):
			var cand: int = (next_slot + k) % cap_eff
			if not live_slots.has(cand):
				slot = cand
				next_slot = (cand + 1) % cap_eff
				break
		if slot < 0:
			slot = next_slot % cap_eff
			next_slot = (slot + 1) % cap_eff
		live_slots[slot] = true
		var player_id: String = "p_%s_%d" % [shard_id, slot]
		peer_player[peer_id] = player_id
		peer_slot[peer_id] = slot
		roster_adds += 1
		publish_roster("roster_add", player_id, live_peers())

	func _on_peer_left(peer_id: int) -> void:
		leaves += 1
		var player_id: String = str(peer_player.get(peer_id, ""))
		if player_id != "":
			peer_player.erase(peer_id)
			var freed_slot: int = int(peer_slot.get(peer_id, -1))
			peer_slot.erase(peer_id)
			if freed_slot >= 0:
				live_slots.erase(freed_slot)
			roster_removes += 1
			publish_roster("roster_remove", player_id, live_peers())

	func maybe_tick(now_us: int) -> void:
		if now_us < next_tick_us:
			return
		if prev_tick_us > 0:
			var gap_us: int = now_us - prev_tick_us
			if gap_us > tick_gap_max_us:
				tick_gap_max_us = gap_us
			if stall_gap_us > 0 and gap_us >= stall_gap_us:
				_on_stall(gap_us)
		prev_tick_us = now_us
		next_tick_us += TICK_USEC
		if next_tick_us < now_us - TICK_USEC:
			next_tick_us = now_us + TICK_USEC
		run_tick()

	func _on_stall(gap_us: int) -> void:
		stall_seen = true
		stall_count += 1
		if gap_us > stall_gap_max_us:
			stall_gap_max_us = gap_us
		if recovery_active and not recovery_current.is_empty():
			_finalize_recovery_window()
		recovery_started += 1
		recovery_active = true
		recovery_current = []
		print("SHARD STALL pid=%d shard_id=%s tick=%d stall_index=%d gap_us=%d threshold_us=%d proc_group=%d" % [
			OS.get_process_id(), shard_id, tick_hist.count + 1, stall_count, gap_us,
			stall_gap_us, proc_group])

	func _finalize_recovery_window() -> void:
		var values: Array = recovery_current.duplicate()
		values.sort()
		var n: int = values.size()
		var p50: int = _pct(values, 0.50)
		var p99: int = _pct(values, 0.99)
		var worst: int = int(values[n - 1]) if n > 0 else 0
		var over: int = 0
		for us in values:
			if int(us) > TICK_BUDGET_US:
				over += 1
		recovery_window_ticks.append(n)
		recovery_window_p50.append(p50)
		recovery_window_p99.append(p99)
		recovery_window_max.append(worst)
		recovery_window_over.append(over)
		if recovery_tick_hist.count == 0 and recovery_started == 1:
			for us in values:
				recovery_tick_hist.add(int(us))
			recovery_over_budget = over
		recovery_current = []
		recovery_active = false

	func finalize_recovery() -> void:
		if recovery_active and not recovery_current.is_empty():
			_finalize_recovery_window()
		elif recovery_active:
			recovery_active = false

	func update_live(now_ms: int, settle_ms: int, stop_file: String) -> void:
		var live: int = live_peers()
		if live > peak_peers:
			peak_peers = live
		if joins >= expected and live == 0 and joins > 0 and not idle_printed:
			idle_printed = true
			print("SHARD IDLE pid=%d shard_id=%s live=0 joins=%d leaves=%d ticks=%d" % [
				OS.get_process_id(), shard_id, joins, leaves, tick_hist.count])
		if stop_file != "":
			if FileAccess.file_exists(stop_file):
				done = true
		elif joins >= expected and live == 0 and joins > 0:
			if empty_since_ms < 0:
				empty_since_ms = now_ms
			if now_ms - empty_since_ms >= settle_ms:
				done = true
		else:
			empty_since_ms = -1
		if joins == 0 and now_ms - started_ms >= JOIN_WAIT_MS:
			done = true

	func _pct(values: Array, fraction: float) -> int:
		if values.is_empty():
			return -1
		var index: int = int(round(float(values.size() - 1) * fraction))
		index = clampi(index, 0, values.size() - 1)
		return int(values[index])

	func _apply_routed(raw: Variant) -> void:
		if not (raw is Dictionary):
			return
		var msg: Dictionary = raw
		if str(msg.get("event_type", "")) != MSG_SHARD_ROUTED:
			return
		routed_received += 1
		if str(msg.get("source_shard", "")) != shard_id:
			routed_foreign += 1
		else:
			routed_same_source += 1
		var by: String = str(msg.get("routed_by", ""))
		if by == "player":
			routed_by_player_rx += 1
		elif by == "shard":
			routed_by_shard_rx += 1

	func run_tick() -> void:
		var t0: int = Time.get_ticks_usec()
		tick += 1
		tick_budget.begin_tick(t0)
		var ids: Array = nm.connected_peers.keys()
		var live_n: int = ids.size()
		var visited: int = 0
		var deferred: int = 0
		var t_bundle_end: int = t0
		var t_broadcast_end: int = t0
		if not ids.is_empty():
			if tick_budget.expired(ShardTickBudget.DRAIN_RESERVE_US):
				tick_budget.note_deferred()
			else:
				ids.sort()
				var slice_done_before: bool = bool(tick_slice_state.get("done", true))
				if slice_done_before or not bundle_built or bundle_state.is_empty():
					bundle_state = _build_state_bundle(ids)
					bundle_built = true
				t_bundle_end = Time.get_ticks_usec()
				var state: Dictionary = bundle_state
				var rem_b: int = tick_budget.remaining_us() - ShardTickBudget.DRAIN_RESERVE_US
				if rem_b <= 0:
					tick_budget.note_deferred()
				else:
					var slice_budget: int = rem_b
					if tick_slice_us > 0 and tick_slice_us < slice_budget:
						slice_budget = tick_slice_us
					var slice_stats: Dictionary = nm.broadcast_world_state_scoped(
						state["payload"], state["views"], state["anchors"], aoi_radius, delta,
						slice_budget, tick_slice_state)
					visited = int(slice_stats.get("processed", live_n))
					deferred = int(slice_stats.get("deferred", 0))
					tick_processed_total += visited
					if deferred > 0:
						tick_slices_deferred += 1
						tick_peers_deferred_total += deferred
						if deferred > tick_peers_deferred_max:
							tick_peers_deferred_max = deferred
					if bool(slice_stats.get("slice_done", true)):
						bundle_built = false
						bundle_state = {}
					elif tick_budget.expired():
						tick_budget.note_deferred()
			t_broadcast_end = Time.get_ticks_usec()
		else:
			visited = 0
			if bundle_built or not bool(tick_slice_state.get("done", true)):
				bundle_built = false
				bundle_state = {}
				tick_slice_state["cursor"] = 0
				tick_slice_state["done"] = true
				tick_slice_state.erase("_prep")
			t_broadcast_end = t_bundle_end
		var t_poll_end: int = t_broadcast_end
		if bus != null:
			var rem_poll: int = tick_budget.remaining_us() - ShardTickBudget.DRAIN_RESERVE_US
			if rem_poll > 0:
				var raw_batch: Array = bus.poll(shard_topic, rem_poll)
				if bus.has_method("get_poll_debug"):
					var pdebug: Dictionary = bus.get_poll_debug()
					var dmax: int = int(pdebug.get("deferred_bytes_max", 0))
					if dmax > bus_rx_deferred_max:
						bus_rx_deferred_max = dmax
					if bool(pdebug.get("budget_stopped", false)):
						tick_budget.note_deferred()
				var batch: Array = []
				for item in raw_batch:
					if item is Array:
						batch.append_array(item)
					else:
						batch.append(item)
				var batch_size: int = batch.size()
				if batch_size > routed_batches_max:
					routed_batches_max = batch_size
				tick_budget.enqueue_routed(batch)
			else:
				tick_budget.note_deferred()
			tick_budget.drain_pending("routed", routed_apply_cb)
			t_poll_end = Time.get_ticks_usec()
		var emitting: bool = (ids.size() > 0) if churn else (ids.size() >= expected)
		if emitting and events_per_sec > 0 and bus != null:
			emit_credit += float(events_per_sec) / 20.0
			if emit_credit > 5000.0:
				emit_credit = 5000.0
			var out: Array = []
			var tx_player: int = 0
			var tx_shard: int = 0
			while emit_credit >= 1.0:
				if tick_budget.expired(ShardTickBudget.DRAIN_RESERVE_US):
					tick_budget.note_deferred()
					break
				emit_credit -= 1.0
				if _append_route(out):
					tx_player += 1
				else:
					tx_shard += 1
			if not out.is_empty():
				var ok: int = int(bus.publish(ROUTE_TOPIC, out))
				if ok > 0:
					route_emitted += out.size()
					route_by_player_tx += tx_player
					route_by_shard_tx += tx_shard
				else:
					route_publish_fail += out.size()
		var t_end: int = Time.get_ticks_usec()
		tick_budget.finish_tick()
		var cost: int = t_end - t0
		var bundle_cost: int = t_bundle_end - t0
		var broadcast_cost: int = t_broadcast_end - t_bundle_end
		var poll_cost: int = t_poll_end - t_broadcast_end
		var emit_cost: int = t_end - t_poll_end
		if bundle_cost > phase_bundle_max_us:
			phase_bundle_max_us = bundle_cost
		if broadcast_cost > phase_broadcast_max_us:
			phase_broadcast_max_us = broadcast_cost
		if poll_cost > phase_poll_max_us:
			phase_poll_max_us = poll_cost
		if emit_cost > phase_emit_max_us:
			phase_emit_max_us = emit_cost
		if cost >= TICK_SLOW_LOG_US:
			print("SHARD SLOW tick=%d total_us=%d bundle_us=%d broadcast_us=%d poll_us=%d emit_us=%d live=%d visited=%d deferred=%d budget_deferred=%d pending_routed=%d proc_group=%d shard_id=%s" % [
				tick, cost, bundle_cost, broadcast_cost, poll_cost, emit_cost, live_n, visited,
				deferred, int(tick_budget.deferred_this_tick), tick_budget.pending_routed_count(),
				proc_group, shard_id])
		tick_hist.add(cost)
		if cost > TICK_BUDGET_US:
			tick_over_budget += 1
		if stall_seen:
			post_stall_tick_hist.add(cost)
			if cost > TICK_BUDGET_US:
				post_stall_over_budget += 1
		if recovery_active:
			recovery_current.append(cost)
			if recovery_current.size() >= RECOVERY_TICKS:
				_finalize_recovery_window()

	func _append_route(out: Array) -> bool:
		var seq: int = route_seq
		route_seq += 1
		var payload: Dictionary = {
			"kind": "mesh_event",
			"seq": seq,
			"target_shard": target_shard,
			"data": {"seq": seq, "k": "mesh"},
		}
		var is_player_route: bool = (seq % 2) == 0
		if is_player_route:
			payload["target_player"] = "p_%s_%d" % [target_shard, int(seq / 2) % max(1, cap)]
		out.append({
			"event_type": MSG_SHARD_ROUTE,
			"source_shard": shard_id,
			"source_entity_id": "",
			"hlc_timestamp": Time.get_ticks_usec(),
			"payload": payload,
		})
		return is_player_route

	func _peer_pos(peer_id: int, tick_no: int) -> Vector3:
		var cap_eff: int = max(1, cap)
		var slot: int = absi(peer_id) % cap_eff
		var col: int = slot % grid_cols
		var row_i: int = int(slot / grid_cols)
		var pos := Vector3(GRID_ORIGIN.x + float(col) * GRID_SPACING_M, 0.0,
			GRID_ORIGIN.z + float(row_i) * GRID_SPACING_M)
		var phase: int = int((tick_no + slot) / 10)
		if (phase + slot) % 2 == 0:
			pos.x += 0.25
		return pos

	func _build_state_bundle(ids: Array) -> Dictionary:
		var rows: Array = []
		var views: Dictionary = {}
		var anchors: Dictionary = {}
		rows.append({"op": "set", "path": "world/host",
			"state": {"p": [GRID_ORIGIN.x, 0.0, GRID_ORIGIN.z], "y": 0.0, "hp": 100}})
		for raw in ids:
			var pid: int = int(raw)
			var pos: Vector3 = _peer_pos(pid, tick)
			rows.append({"op": "set", "path": "agent/peer_%d" % pid,
				"state": {"p": [pos.x, 0.0, pos.z], "y": 0.0, "hp": 100}})
			views[pid] = pos
			anchors["agent/peer_%d" % pid] = pos
		return {
			"payload": {"tick": tick, "root_hash": root_hash, "diff": rows, "lod_level": 0},
			"views": views, "anchors": anchors,
		}

	func emit_result(now_ms: int, proc_rss: int) -> void:
		finalize_recovery()
		wall_ms = now_ms - started_ms
		proc_rss_kb = proc_rss
		# Report pre-exit pending counts honestly; flush a tiny routed
		# remainder only so the lossless received==routed sum still holds.
		var tick_pending_routed_end: int = tick_budget.pending_routed_count()
		if tick_pending_routed_end > 0:
			tick_budget.flush_pending("routed", routed_apply_cb)
		var tick_pending_emit_end: int = int(floor(emit_credit)) if emit_credit >= 1.0 else 0
		var tick_budget_deferred_ticks: int = tick_budget.deferred_ticks_total
		var tick_pending_routed_max: int = tick_budget.pending_routed_max
		var ticks: int = tick_hist.count
		var p50: int = tick_hist.percentile(0.50)
		var p99: int = tick_hist.percentile(0.99)
		var worst: int = tick_hist.max_us if ticks > 0 else 0
		var over: int = tick_over_budget
		var post_ticks: int = post_stall_tick_hist.count
		var post_p50: int = post_stall_tick_hist.percentile(0.50)
		var post_p99: int = post_stall_tick_hist.percentile(0.99)
		var post_worst: int = post_stall_tick_hist.max_us if post_ticks > 0 else 0
		var rec_ticks: int = recovery_tick_hist.count
		var rec_p50: int = recovery_tick_hist.percentile(0.50)
		var rec_p99: int = recovery_tick_hist.percentile(0.99)
		var rec_worst: int = recovery_tick_hist.max_us if rec_ticks > 0 else 0
		var win_complete: int = 0
		var win_min_ticks: int = -1
		var win_p99_max: int = -1
		var win_max: int = -1
		var win_over_total: int = 0
		for i in range(recovery_window_ticks.size()):
			var wt: int = int(recovery_window_ticks[i])
			if wt >= RECOVERY_TICKS:
				win_complete += 1
			if win_min_ticks < 0 or wt < win_min_ticks:
				win_min_ticks = wt
			var wp99: int = int(recovery_window_p99[i])
			var wmax: int = int(recovery_window_max[i])
			var wover: int = int(recovery_window_over[i])
			if wp99 > win_p99_max:
				win_p99_max = wp99
			if wmax > win_max:
				win_max = wmax
			win_over_total += wover
		if win_min_ticks < 0:
			win_min_ticks = 0
		if win_p99_max < 0:
			win_p99_max = 0
		if win_max < 0:
			win_max = 0
		var bus_id: String = str(bus.get_id()) if bus != null else "none"
		var bytes_per_tick: int = int(peer_bytes_total / max(1, bytes_ticks))
		var bytes_per_peer_tick: int = int(float(bytes_per_tick) / float(max(1, peak_peers)))
		print("SHARD BYTES pid=%d shard_id=%s ticks=%d peers=%d bytes_total=%d bytes_per_tick=%d bytes_per_peer_tick=%d peer_bytes_max=%d rows_total=%d rows_full_max=%d skipped_total=%d bytes_per_sec=%d" % [
			OS.get_process_id(), shard_id, bytes_ticks, peak_peers, peer_bytes_total,
			bytes_per_tick, bytes_per_peer_tick, peer_bytes_max, peer_rows_total,
			rows_full_max, peer_skipped_total, bytes_per_tick * 20])
		print("SHARD RESULT pid=%d shard_id=%s port=%d cap=%d base_cap=%d expected=%d peak_peers=%d joins=%d leaves=%d ticks=%d tick_us=%d tick_p50_us=%d tick_p99_us=%d tick_max_us=%d tick_over_budget=%d routed_received=%d routed_foreign=%d routed_same_source=%d routed_batches_max=%d routed_by_player_rx=%d routed_by_shard_rx=%d route_emitted=%d route_by_player_tx=%d route_by_shard_tx=%d route_publish_fail=%d roster_adds=%d roster_removes=%d bus_id=%s target_shard=%s events_per_sec=%d churn=%d rss_kb=%d wall_ms=%d tick_slice_budget_us=%d tick_slices_deferred=%d tick_peers_deferred_max=%d tick_peers_deferred_total=%d tick_processed_total=%d stall_seen=%d stall_gap_max_us=%d stall_threshold_us=%d stall_expected=%d stall_count=%d post_stall_ticks=%d post_stall_tick_p50_us=%d post_stall_tick_p99_us=%d post_stall_tick_max_us=%d post_stall_tick_over_budget=%d recovery_ticks=%d recovery_tick_p50_us=%d recovery_tick_p99_us=%d recovery_tick_max_us=%d recovery_tick_over_budget=%d recovery_windows_started=%d recovery_windows_complete=%d recovery_min_ticks=%d recovery_p99_max_us=%d recovery_max_us=%d recovery_over_total=%d tick_budget_us=%d tick_budget_deferred_ticks=%d tick_pending_routed_max=%d tick_pending_routed_end=%d tick_pending_emit_end=%d tick_bus_rx_deferred_max=%d tick_phase_bundle_max_us=%d tick_phase_broadcast_max_us=%d tick_phase_poll_max_us=%d tick_phase_emit_max_us=%d proc_group=%d proc_shards=%d proc_rss_kb=%d" % [
			OS.get_process_id(), shard_id, port, cap, cap_base, expected, peak_peers,
			joins, leaves, ticks, ticks, p50, p99, worst, over,
			routed_received, routed_foreign, routed_same_source, routed_batches_max,
			routed_by_player_rx, routed_by_shard_rx, route_emitted,
			route_by_player_tx, route_by_shard_tx, route_publish_fail,
			roster_adds, roster_removes, bus_id, target_shard,
			events_per_sec, int(churn), proc_rss, wall_ms, tick_slice_us,
			tick_slices_deferred, tick_peers_deferred_max,
			tick_peers_deferred_total, tick_processed_total,
			int(stall_seen), stall_gap_max_us, stall_gap_us, stall_expected,
			stall_count, post_ticks, post_p50, post_p99, post_worst,
			post_stall_over_budget, rec_ticks, rec_p50, rec_p99, rec_worst,
			recovery_over_budget, recovery_started, win_complete, win_min_ticks,
			win_p99_max, win_max, win_over_total, tick_budget_us,
			tick_budget_deferred_ticks, tick_pending_routed_max,
			tick_pending_routed_end, tick_pending_emit_end, bus_rx_deferred_max,
			phase_bundle_max_us, phase_broadcast_max_us, phase_poll_max_us,
			phase_emit_max_us, proc_group, proc_shards, proc_rss])


func _initialize() -> void:
	_run.call_deferred()


func _split_list(raw: String) -> Array:
	var out: Array = []
	for part in raw.split(",", false):
		out.append(part.strip_edges())
	return out


func _refuse(msg: String) -> void:
	print("SHARD POOL REFUSED: " + msg)
	quit(1)


func _run() -> void:
	var args: Dictionary = _args()
	_args_cfg = args
	var shard_ids: Array = _split_list(str(args.get("shard_ids", "")))
	var port_parts: Array = _split_list(str(args.get("ports", "")))
	var target_parts: Array = _split_list(str(args.get("target_shards", "")))
	if shard_ids.is_empty():
		var single_id: String = str(args.get("shard_id", OS.get_environment("SHARD_ID"))).strip_edges()
		if single_id == "":
			_refuse("no --shard_ids (and no --shard_id / SHARD_ID env)")
			return
		shard_ids = [single_id]
	if port_parts.is_empty():
		_refuse("no --ports")
		return
	if target_parts.is_empty():
		_refuse("no --target_shards")
		return
	if port_parts.size() != shard_ids.size() or target_parts.size() != shard_ids.size():
		_refuse("shard_ids/ports/target_shards list lengths differ")
		return
	var phase_parts: Array = _split_list(str(args.get("tick_phases_us", "")))
	var phases: Array = []
	for i in range(shard_ids.size()):
		if i < phase_parts.size():
			phases.append(clampi(int(phase_parts[i]), 0, TICK_USEC - 1))
		else:
			phases.append(0)
	_proc_group = int(args.get("proc_group", "1"))
	_mem_every_ms = max(1, int(args.get("mem_every_ms", "5000")))
	_hold_sec = int(args.get("hold", "40"))
	_settle_ms = int(args.get("settle_ms", "1500"))
	_stop_file = str(args.get("stop_file", ""))
	_loop_delay_ms = clampi(int(args.get("loop_delay_ms", "1")), 0, 20)
	await process_frame
	await process_frame
	# Harness-only log level (same law as mesh_shard.gd): a churn storm logged
	# one formatted INFO line per join/leave. Direct SHARD lines stay visible.
	var game_log_mode: String = str(args.get("game_log", OS.get_environment("MESH_GAME_LOG_LEVEL"))).strip_edges().to_lower()
	var game_log = root.get_node_or_null("GameLog")
	if game_log != null and game_log.has_method("set_log_level"):
		if game_log_mode == "debug":
			game_log.set_log_level(0)
		elif game_log_mode == "info":
			game_log.set_log_level(1)
		else:
			game_log.set_log_level(2)
	var nm_script: GDScript = load("res://core/autoload/network_manager.gd")
	if nm_script == null:
		_refuse("NetworkManager script missing")
		return
	var bus_script: GDScript = load("res://core/mesh/tcp_shard_bus.gd")
	if bus_script == null:
		_refuse("TcpShardBus script missing")
		return

	for i in range(shard_ids.size()):
		var sid: String = str(shard_ids[i])
		var prt: int = int(port_parts[i])
		var target: String = str(target_parts[i])
		var sh := ShardHost.new()
		sh.setup(sid, prt, target, int(phases[i]), args, _proc_group, shard_ids.size())
		if sh.cap < 1 or sh.cap > HARNESS_MAX_SEATS:
			_refuse("seat_cap=%d is outside 1..%d" % [sh.cap, HARNESS_MAX_SEATS])
			return
		if sh.expected < 1 or sh.expected > sh.cap:
			_refuse("--clients=%d is outside 1..seat_cap=%d" % [sh.expected, sh.cap])
			return
		if target.strip_edges() == "":
			_refuse("--target_shards entry for %s is empty" % sid)
			return
		var holder := Node.new()
		holder.name = "PackedShard_%s" % sid
		root.add_child(holder)
		var api := SceneMultiplayer.new()
		set_multiplayer(api, holder.get_path())
		var nm = nm_script.new()
		nm.name = "NetworkManager"
		holder.add_child(nm)
		var bus = bus_script.new()
		bus.set_self_id(sid)
		if int(bus.open({})) != 0:
			_refuse("TcpShardBus.open failed for %s" % sid)
			return
		var bus_id: String = str(bus.get_id())
		if bus_id != "tcp":
			_refuse("shard %s bus is '%s', expected 'tcp'" % [sid, bus_id])
			return
		bus.subscribe(EVENTS_TOPIC)
		bus.subscribe(MESH_TOPIC)
		bus.subscribe(sh.shard_topic)
		sh.nm = nm
		sh.bus = bus
		_shards.append(sh)

	await process_frame
	var fw = root.get_node_or_null("AppFirewall")
	if fw != null and fw.has_method("configure"):
		for sh in _shards:
			fw.configure(-1, -1, sh.cap + 16)
	for sh in _shards:
		var nm = sh.nm
		sh.cap_base = int(nm.MAX_PLAYERS)
		nm.MAX_PLAYERS = sh.cap
		if not nm.has_method("broadcast_world_state_scoped"):
			_refuse("NetworkManager has no broadcast_world_state_scoped")
			return
		if not nm.start_server(sh.port):
			_refuse("NetworkManager.start_server(%d) failed for %s" % [sh.port, sh.shard_id])
			return
		sh.attach(nm, sh.bus)
	var started_ms: int = Time.get_ticks_msec()
	var started_us: int = Time.get_ticks_usec()
	for sh in _shards:
		sh.started_ms = started_ms
		sh.ready_ms = started_ms
		sh.next_tick_us = started_us + TICK_USEC + sh.tick_phase_us
		var shard_info: Dictionary = {
			"name": sh.shard_id, "is_primary": false, "world_name": "Synmergia",
			"max_players": sh.cap,
		}
		sh.bus.publish(MESH_TOPIC, {
			"kind": "mesh_register",
			"shard_id": sh.shard_id,
			"info": shard_info,
			"sent_at": Time.get_unix_time_from_system(),
		})
		print("SHARD READY pid=%d shard_id=%s port=%d cap=%d expected=%d bus=%s target_shard=%s events_per_sec=%d churn=%d proc_group=%d" % [
			OS.get_process_id(), sh.shard_id, sh.port, sh.cap, sh.expected,
			str(sh.bus.get_id()), sh.target_shard, sh.events_per_sec,
			int(sh.churn), _proc_group])
	print("SHARD POOL READY pid=%d proc_group=%d shard_ids=%s shards=%d" % [
		OS.get_process_id(), _proc_group, ",".join(shard_ids), _shards.size()])

	var deadline_ms: int = started_ms + _hold_sec * 1000
	var next_mem_ms: int = started_ms
	while Time.get_ticks_msec() < deadline_ms:
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		var now_ms: int = Time.get_ticks_msec()
		if now_ms >= next_mem_ms:
			next_mem_ms = now_ms + _mem_every_ms
			_sample_mem(now_ms - started_ms)
		for sh in _shards:
			sh.maybe_tick(now_us)
			sh.update_live(now_ms, _settle_ms, _stop_file)
		if not _pool_idle_printed:
			var all_idle: bool = true
			for sh in _shards:
				if not sh.idle_printed:
					all_idle = false
					break
			if all_idle:
				_pool_idle_printed = true
				print("SHARD POOL IDLE pid=%d proc_group=%d shards=%d" % [
					OS.get_process_id(), _proc_group, _shards.size()])
		var all_done: bool = true
		for sh in _shards:
			if not sh.done:
				all_done = false
				break
		if all_done:
			break
		if _loop_delay_ms > 0:
			OS.delay_msec(_loop_delay_ms)

	var end_ms: int = Time.get_ticks_msec()
	_sample_mem(end_ms - started_ms)
	var proc_rss: int = _snapshot_proc()
	for sh in _shards:
		sh.emit_result(end_ms, proc_rss)
	for sh in _shards:
		if sh.nm != null:
			sh.nm.stop_server()
		if sh.bus != null:
			sh.bus.publish(MESH_TOPIC, {
				"kind": "mesh_unregister",
				"shard_id": sh.shard_id,
				"sent_at": Time.get_unix_time_from_system(),
			})
	OS.delay_msec(30)
	for sh in _shards:
		if sh.bus != null:
			sh.bus.close()
	quit(0)


func _sample_mem(rel_ms: int) -> void:
	_snapshot_proc()
	var live_sum: int = 0
	var joins_sum: int = 0
	var leaves_sum: int = 0
	var ticks_sum: int = 0
	var routed_sum: int = 0
	for sh in _shards:
		live_sum += sh.live_peers()
		joins_sum += sh.joins
		leaves_sum += sh.leaves
		ticks_sum += sh.tick_hist.count
		routed_sum += sh.routed_received
	print("SHARD MEM t=%d rss_kb=%d proc_group=%d shards=%d live=%d joins=%d leaves=%d ticks=%d routed_received=%d" % [
		rel_ms, _rss_kb, _proc_group, _shards.size(), live_sum, joins_sum,
		leaves_sum, ticks_sum, routed_sum])


func _snapshot_proc() -> int:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return _rss_kb
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
			_rss_kb = _first_int(line)
	return _rss_kb


func _first_int(line: String) -> int:
	for token in line.split(" ", false):
		if token.is_valid_int():
			return int(token)
	return -1


func _args() -> Dictionary:
	var out: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var token: String = str(raw)
		if not token.begins_with("--") or not token.contains("="):
			continue
		var body: String = token.substr(2)
		var eq: int = body.find("=")
		out[body.substr(0, eq)] = body.substr(eq + 1)
	return out
