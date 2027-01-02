## mesh_shard.gd -- ONE real shard process of the scale round 4 item 3 mesh
## harness (T144-SYN-EMGD9).
##
## Runs the REAL NetworkManager ENet server for its real ENet clients, sends
## the per-tick scoped AOI/delta state through broadcast_world_state_scoped,
## and routes traffic through the REAL coordinator process over the TCP mesh
## broker (cross-shard, or self-routed when the target shard is this shard):
##   shard -> broker topic coordinator:route -> coordinator tick ->
##   broker topic coordinator:shard:<target> -> target shard process.
## The shard is NOT the coordinator: it publishes route requests and roster
## updates, and polls only its own target topic. Every routed event it
## receives is counted (and a foreign-source check proves it came from
## another shard process).
##
## Env (set by scripts/mesh_scale_harness.sh):
##   SHARD_ID=shard_N SHARD_NAME=shard_N SHARD_BUS_BACKEND=tcp
##   MESH_BROKER_HOST=127.0.0.1 MESH_BROKER_PORT=<port>
## START_MODE is deliberately unset so NetworkManager does not auto-start:
## this script starts the ENet server itself on --port.
##
## Args:
##   --shard_id=shard_1 --port=18401 --clients=100 --seat_cap=100 --hold=40
##   --events_per_sec=100 --target_shard=shard_2
##   --aoi_radius=25 --delta=1 --mem_every_ms=5000 --settle_ms=1500
##   --seat_cap=<n> (T147-SYN-FJ4ZX: transport seat cap for this harness shard
##   process only, default max(NetworkManager.MAX_PLAYERS, --clients), max
##   512; sets NetworkManager.MAX_PLAYERS before start_server so one shard
##   process can hold 250 or 300 real ENet seats without changing the
##   production GameConfig default of 100). --target_shard may equal
##   --shard_id for a 1-shard self-routed rung; received routes are then
##   counted as routed_same_source, not routed_foreign.
##   --tick_slice_us=<n> (T148-SYN-12RGA: per-tick wall budget for scoped
##   broadcast; default 6000, values 1..999 clamp to 1000, 0 disables
##   slicing. A slice stops between peers when the budget elapses and resumes
##   at the saved cursor on the next tick, so a peer keeps its baseline until
##   visited again and no rows are lost.)
##   --tick_budget_us=<n> (T151-SYN-16B6T round 10: total per-tick work
##   budget in microseconds, default 50000, clamped 1000..50000; env
##   TICK_BUDGET_US is a fallback. Unfinished broadcast slices, routed
##   messages and route credit carry to the next tick without loss. Result
##   adds tick_budget_us, tick_budget_deferred_ticks, tick_pending_routed_max,
##   tick_pending_routed_end, tick_pending_emit_end, tick_bus_rx_deferred_max.)
##   --tick_phase_us=<n> (0..49999 offset inside the 50 ms tick period; the
##   harness spreads shards evenly so 6+ shards on 2 cores do not collide)
##   --loop_delay_ms=<n> (0..20 idle poll delay between frames; harness uses 4
##   to cut 108-autoload per-frame CPU while still polling ENet ~250 Hz)
##   --game_log=warn|info|debug (harness GameLog level; default warn suppresses
##   per-join INFO stdout writes. Direct SHARD lines and engine errors stay.)
##   --stop_file=<path> (optional: keep running until this file exists, so
##   the harness can drain every routed event before any shard unregisters;
##   without it the shard exits on the old settle rule)
##   --churn=0|1 (T145-SYN-4BFK9: with churn=1 route emission runs while the
##   shard has live peers, so cross-shard traffic continues through the churn
##   dips; with churn=0 it stays gated on a full shard)
##
## Prints:
##   SHARD READY pid, shard_id, port, cap, expected, bus, target_shard,
##               events_per_sec, churn
##   SHARD MEM t, rss_kb, live, joins, leaves, ticks, routed_received
##   SHARD RESULT pid, shard_id, port, cap, expected, peak_peers, joins,
##                leaves, ticks, tick_us, tick_p50_us, tick_p99_us,
##                tick_max_us, tick_over_budget, routed_received,
##                routed_foreign, routed_same_source, routed_batches_max, routed_by_player_rx,
##                routed_by_shard_rx, route_emitted, route_by_player_tx,
##                route_by_shard_tx, route_publish_fail, roster_adds,
##                roster_removes, bus_id, target_shard, events_per_sec,
##                churn, rss_kb, wall_ms, tick_slice_budget_us,
##                tick_slices_deferred, tick_peers_deferred_max,
##                tick_peers_deferred_total, tick_processed_total,
##                tick_phase_bundle_max_us, tick_phase_broadcast_max_us,
##                tick_phase_poll_max_us, tick_phase_emit_max_us
##   SHARD SLOW tick, total_us, bundle_us, broadcast_us, poll_us, emit_us,
##              live, visited, deferred (printed when a tick takes >= 25 ms)
extends SceneTree

const TICK_USEC: int = 50000
const TICK_BUDGET_US: int = 50000
const TICK_BUDGET_MIN_US: int = 1000
const ShardTickBudget = preload("res://core/mesh/shard_tick_budget.gd")
const TickLatencyHist = preload("res://core/mesh/tick_latency_hist.gd")
const ClientCapacity = preload("res://core/mesh/client_capacity.gd")
const QUIET_EXIT_MS: int = 3000
## No-join bailout. Must leave room for every shard and guest Godot process
## to boot on a 2-core runner (five niced 100-seat guests can take ~30 s on a
## cold cache); the run hold still bounds the shard process.
const JOIN_WAIT_MS: int = 60000
const GRID_SPACING_M: float = 12.0
## Harness seat-cap guard: a test shard process may override
## NetworkManager.MAX_PLAYERS up to this bound only (default stays 100). The
## bound is the client-capacity law's HARD_CAP so the cap has one source.
const HARNESS_MAX_SEATS: int = ClientCapacity.HARD_CAP
const GRID_ORIGIN: Vector3 = Vector3(10.0, 0.0, 40.0)
const ROUTE_TOPIC: String = "coordinator:route"
const SHARD_TOPIC_PREFIX: String = "coordinator:shard:"
const MSG_SHARD_ROUTE: String = "shard_route"
const MSG_SHARD_ROUTED: String = "shard_routed"

var _nm
var _coord
var _shard_id: String = "shard_1"
var _target_shard: String = "shard_2"
var _shard_topic: String = ""
var _port: int = 18401
var _expected: int = 8
var _hold_sec: int = 40
var _cap: int = 0
## Cached grid width ceil(sqrt(cap)); computed once when _cap is known.
var _grid_cols: int = 10
var _root_hash: PackedByteArray = PackedByteArray()
var _tick: int = 0
var _joins: int = 0
var _leaves: int = 0
var _peak_peers: int = 0
var _last_join_ms: int = 0
var _ready_ms: int = 0
var _first_join_ms: int = -1
var _last_join_rel_ms: int = -1
var _prev_tick_us: int = 0
var _tick_gap_max_us: int = 0
## Round 11: fixed-memory histograms (no per-tick Array growth).
var _tick_hist = TickLatencyHist.new()
var _tick_over_budget: int = 0
## T148-SYN-12RGA: sliced scoped broadcast state and telemetry.
const TICK_SLICE_DEFAULT_US: int = 6000
const TICK_SLOW_LOG_US: int = 25000
var _tick_slice_us: int = TICK_SLICE_DEFAULT_US
## T151-SYN-16B6T round 10: total per-tick work budget and carry queue.
var _tick_budget_us: int = TICK_BUDGET_US
var _tick_budget = null
var _routed_apply_cb: Callable = Callable()
var _bus_rx_deferred_max: int = 0
## Round 11: one bundle snapshot is reused across the deferred slices of one
## broadcast pass; per-phase maxima make over-budget attribution explicit.
var _tick_bundle_state: Dictionary = {}
var _tick_bundle_built: bool = false
var _tick_bundle_max_us: int = 0
var _tick_broadcast_max_us: int = 0
var _tick_poll_max_us: int = 0
var _tick_emit_max_us: int = 0
## Measured per-client tick cost (bundle + broadcast per peer) and the client
## cap it derives for the 50 ms budget. cap_honest=0 means the run's expected
## client count exceeds what the measured per-client cost allows in one tick.
## The cap reads the p99 of a FULL STATE PASS per client, at full load.
## Two distortions decide this:
##   - one scheduler hiccup on a shared host divides out to a per-client cost
##     the shard never paid again (CI measured 604 us/peer max against a
##     healthy p99 on the same 6x100 run), so the worst sample cannot decide;
##   - the broadcast slices under a wall budget, so one tick sees only part
##     of the peer set. Dividing that slice by the peers it visited turns its
##     fixed overhead into a per-peer cost the whole set never pays (CI:
##     600 us/peer at p99 while the shard's tick p99 was 4.6 ms for ~100
##     peers).
## So a sample is ONE COMPLETE PASS: the bundle and broadcast cost summed
## over the ticks that carried it, divided by the clients it served. The cap
## is then how many such clients fit one 50 ms tick -- a question the tick
## p99 law cannot answer under slicing, because slicing keeps any tick short.
## A shard whose pass costs 55 ms for its 100 clients derives 90 and fails.
var _per_client_hist = TickLatencyHist.new()
var _pass_active: bool = false
var _pass_cost_us: int = 0
var _pass_peers: int = 0
var _tick_slice_done: bool = true
var _cap_derived: int = 0
var _cap_honest: int = 1
var _tick_phase_us: int = 0
## Harness idle poll delay between frames (default 1 ms). A larger value
## keeps all 108 project autoloads from processing ~1000 frames/s per shard
## under a 6-shard soak while still polling ENet much faster than the 20 Hz
## tick (T148-SYN-12RGA).
var _loop_delay_ms: int = 1
## Harness idle poll delay between frames (default 1 ms). A larger value
## keeps all 108 project autoloads from processing ~1000 frames/s per shard
## under a 6-shard soak while still polling ENet much faster than the 20 Hz
## tick (T148-SYN-12RGA).
var _tick_slice_state: Dictionary = {"cursor": 0, "done": true}
var _tick_slices_deferred: int = 0
var _tick_peers_deferred_max: int = 0
var _tick_peers_deferred_total: int = 0
var _tick_processed_total: int = 0
## Wire bytes the scoped/delta broadcast actually put on the socket. This is
## the number the AOI/diff measurements are judged by (T0G2W3-SYN-SES4E):
## bytes_per_tick is what one tick costs on the wire at the peak peer count.
var _peer_bytes_total: int = 0
var _peer_bytes_max: int = 0
var _peer_rows_total: int = 0
var _rows_full_max: int = 0
var _peer_skipped_total: int = 0
var _bytes_ticks: int = 0

## T151-SYN-16B6T/T151-SYN-16B6T round 9: external-freeze probe. 0 disables;
## when >0, each tick start gap >= this threshold marks a stall, and every
## tick from the first stall on is recorded as a post-stall tick. Each stall
## opens its own RECOVERY_TICKS window; the worst window stats feed the gate.
var _stall_expected: int = 1
var _stall_gap_us: int = 0
var _stall_seen: bool = false
var _stall_count: int = 0
var _stall_gap_max_us: int = 0
var _stall_gaps_us: Array = []
var _post_stall_tick_hist = TickLatencyHist.new()
var _post_stall_over_budget: int = 0
## First RECOVERY_TICKS ticks after the FIRST stall (legacy fields; the
## multi-stall gate uses the worst-of-windows counters below).
const RECOVERY_TICKS: int = 20
var _recovery_tick_hist = TickLatencyHist.new()
var _recovery_over_budget: int = 0
var _recovery_current: Array = []
var _recovery_active: bool = false
var _recovery_windows_started: int = 0
var _recovery_windows_complete: int = 0
var _recovery_min_ticks: int = -1
var _recovery_p99_max_us: int = -1
var _recovery_max_us: int = 0
var _recovery_over_total: int = 0
var _proc_group: int = 1
var _mem_every_ms: int = 5000
var _settle_ms: int = 1500
var _stop_file: String = ""
var _idle_printed: bool = false
var _mem_samples: int = 0
var _next_mem_ms: int = 0
var _aoi_radius: float = 25.0
var _aoi_radius_text: String = "25"
var _delta: bool = true
## --move=1 makes every peer row change EVERY tick (the default jitters each
## row every 10 ticks, which is a mix, not a worst case), so a delta leg cannot
## pass by measuring a still world.
var _move_every_tick: bool = false
var _rss_kb: int = -1
var _rss_peak_kb: int = -1
# Cross-shard routing (T144-SYN-EMGD9).
var _events_per_sec: int = 0
var _emit_credit: float = 0.0
var _route_seq: int = 0
var _route_emitted: int = 0
var _route_by_player_tx: int = 0
var _route_by_shard_tx: int = 0
var _route_publish_fail: int = 0
var _routed_received: int = 0
var _routed_foreign: int = 0
var _routed_same_source: int = 0
var _routed_batches_max: int = 0
var _routed_by_player_rx: int = 0
var _routed_by_shard_rx: int = 0
# T151-SYN-16B6T round 12: deterministic cross-shard ordering probe. When
# ORDER_PROBE=1 each shard emits a fixed rate of sequenced route requests and
# every receiving shard records, per SOURCE shard, whether the seqs arrive in
# strictly increasing order with no duplicates or gaps. This is the correctness
# proof (per-pair ordered, lossless, duplicate-free delivery across shards, and
# recovery of that order after a stall), not a throughput measurement. Off by
# default, so the production soak path is byte-for-byte unchanged.
var _order_probe: bool = false
var _order_last: Dictionary = {}
var _order_recv: Dictionary = {}
var _order_dups: Dictionary = {}
var _order_gaps: Dictionary = {}
var _order_unordered: Dictionary = {}
var _order_first: Dictionary = {}
# Real roster: each admitted peer gets a free seat slot 0..cap-1 and a
# stable player id p_<shard>_<slot>; add/remove is published to the
# coordinator on the route topic so it can resolve target_player routing.
# Slots are freed on leave and never assigned twice to live peers, so player
# ids stay unique under churn wraps (~100 joins) while a target shard is full.
var _next_slot: int = 0
var _peer_player: Dictionary = {}
var _peer_slot: Dictionary = {}
var _live_slots: Dictionary = {}
var _roster_adds: int = 0
var _roster_removes: int = 0
# T145-SYN-4BFK9: churn mode. With churn=0 route emission waits for a full
# shard (item 3 behavior); with churn=1 it runs whenever live peers exist.
var _churn: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_shard_id = str(args.get("shard_id", OS.get_environment("SHARD_ID")))
	if _shard_id.strip_edges() == "":
		print("SHARD REFUSED: no --shard_id and no SHARD_ID env")
		quit(1)
		return
	_shard_topic = SHARD_TOPIC_PREFIX + _shard_id
	_target_shard = str(args.get("target_shard", ""))
	_port = int(args.get("port", "18401"))
	_expected = int(args.get("clients", "8"))
	_hold_sec = int(args.get("hold", "40"))
	_mem_every_ms = int(args.get("mem_every_ms", "5000"))
	_settle_ms = int(args.get("settle_ms", "1500"))
	_stop_file = str(args.get("stop_file", ""))
	_events_per_sec = int(args.get("events_per_sec", "0"))
	_tick_slice_us = int(args.get("tick_slice_us", str(TICK_SLICE_DEFAULT_US)))
	if _tick_slice_us < 0:
		_tick_slice_us = 0
	elif _tick_slice_us > 0 and _tick_slice_us < 250:
		_tick_slice_us = 250
	var budget_raw: String = str(args.get("tick_budget_us", OS.get_environment("TICK_BUDGET_US"))).strip_edges()
	if budget_raw == "":
		budget_raw = str(TICK_BUDGET_US)
	_tick_budget_us = clampi(int(budget_raw), TICK_BUDGET_MIN_US, TICK_BUDGET_US)
	_tick_budget = ShardTickBudget.new(_tick_budget_us, Callable())
	_routed_apply_cb = Callable(self, "_apply_routed_message")
	_tick_phase_us = clampi(int(args.get("tick_phase_us", "0")), 0, TICK_USEC - 1)
	_loop_delay_ms = clampi(int(args.get("loop_delay_ms", "1")), 0, 20)
	_stall_gap_us = max(0, int(args.get("stall_gap_us", "0")))
	_stall_expected = max(1, int(args.get("stall_expected", "1")))
	_proc_group = max(1, int(args.get("proc_group", "1")))
	_churn = str(args.get("churn", "0")) == "1"
	_order_probe = OS.get_environment("ORDER_PROBE") == "1"
	_aoi_radius_text = str(args.get("aoi_radius", "25")).strip_edges()
	if _aoi_radius_text == "":
		_aoi_radius_text = "25"
	_aoi_radius = float(_aoi_radius_text)
	_delta = str(args.get("delta", "1")) == "1"
	_move_every_tick = str(args.get("move", "0")) == "1"
	await process_frame
	await process_frame
	# Harness-only log level: per-join INFO lines (Client connected /
	# disconnected) are synchronous formatted stdout writes at churn rate and
	# were a measured hot-path I/O cost. --game_log=info|debug restores them
	# for diagnostics; direct SHARD lines and engine errors are unaffected.
	var game_log_mode: String = str(args.get("game_log", OS.get_environment("MESH_GAME_LOG_LEVEL"))).strip_edges().to_lower()
	var game_log = root.get_node_or_null("GameLog")
	if game_log != null and game_log.has_method("set_log_level"):
		if game_log_mode == "debug":
			game_log.set_log_level(0)
		elif game_log_mode == "info":
			game_log.set_log_level(1)
		else:
			game_log.set_log_level(2)
	_nm = root.get_node_or_null("NetworkManager")
	_coord = root.get_node_or_null("CoordinatorService")
	if _nm == null or _coord == null:
		print("SHARD REFUSED: NetworkManager/CoordinatorService autoload missing")
		quit(1)
		return
	var bus = _coord.bus()
	var bus_id: String = str(bus.get_id()) if bus != null else "none"
	if bus == null or bus_id != "tcp":
		print("SHARD REFUSED: CoordinatorService bus is '%s', expected 'tcp'" % bus_id)
		quit(1)
		return
	if _target_shard.strip_edges() == "":
		print("SHARD REFUSED: --target_shard is required for cross-shard routing")
		quit(1)
		return
	if not _nm.has_method("broadcast_world_state_scoped"):
		print("SHARD REFUSED: NetworkManager has no broadcast_world_state_scoped")
		quit(1)
		return
	# Per-harness-process seat cap (T147-SYN-FJ4ZX). The production default
	# MAX_PLAYERS stays GameConfig.Network.MAX_PLAYERS (100); only this test
	# shard process overrides its transport ceiling before start_server so a
	# single shard can hold 250 or 300 real ENet seats.
	var cap_base: int = int(_nm.MAX_PLAYERS)
	if args.has("seat_cap"):
		_cap = int(str(args.get("seat_cap", "0")))
	else:
		_cap = max(cap_base, _expected)
	if _cap < 1 or _cap > HARNESS_MAX_SEATS:
		print("SHARD REFUSED: seat_cap=%d is outside 1..%d" % [_cap, HARNESS_MAX_SEATS])
		quit(1)
		return
	if _expected < 1 or _expected > _cap:
		print("SHARD REFUSED: --clients=%d is outside 1..seat_cap=%d" % [_expected, _cap])
		quit(1)
		return
	_nm.MAX_PLAYERS = _cap
	_grid_cols = max(1, int(ceil(sqrt(float(_cap)))))
	# Register locally, announce on the mesh topic, and subscribe to THIS
	# shard's target topic. The TCP bus binds deferred in CoordinatorService,
	# so ShardManager's boot announce ran on the unwired memory bus before this
	# process was connected; announce again now that the bus is live so the
	# coordinator's cross-process registry sees this shard process.
	var shard_info: Dictionary = {
		"name": _shard_id, "is_primary": false, "world_name": "Synmergia",
		"max_players": _cap,
	}
	if _coord.has_method("register_shard"):
		_coord.register_shard(_shard_id, shard_info)
	if _coord.has_method("announce_self_to_mesh"):
		_coord.announce_self_to_mesh(_shard_id, shard_info)
	bus.subscribe(_shard_topic)
	# Loopback load test: 100 guests share 127.0.0.1, so lift the per-IP cap
	# (default 3) for this harness process only (same note as nm_scale_host).
	var fw = root.get_node_or_null("AppFirewall")
	if fw != null and fw.has_method("configure"):
		fw.configure(-1, -1, _cap + 16)
	if not _nm.start_server(_port):
		print("SHARD REFUSED: NetworkManager.start_server(%d) returned false" % _port)
		quit(1)
		return
	_root_hash.resize(32)
	_root_hash.fill(7)
	_nm.peer_connected.connect(_on_peer_joined)
	_nm.peer_disconnected.connect(_on_peer_left)
	var started_ms: int = Time.get_ticks_msec()
	_ready_ms = started_ms
	_snapshot_proc()
	print("SHARD READY pid=%d shard_id=%s port=%d cap=%d expected=%d bus=%s target_shard=%s events_per_sec=%d churn=%d" % [
		OS.get_process_id(), _shard_id, _port, _cap, _expected, bus_id,
		_target_shard, _events_per_sec, int(_churn)])

	var deadline_ms: int = started_ms + int(_hold_sec) * 1000
	_next_mem_ms = started_ms
	var next_tick_us: int = Time.get_ticks_usec() + TICK_USEC + _tick_phase_us
	var empty_since_ms: int = -1
	while Time.get_ticks_msec() < deadline_ms:
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		var now_ms: int = Time.get_ticks_msec()
		if now_ms >= _next_mem_ms:
			_next_mem_ms = now_ms + _mem_every_ms
			_sample_mem(now_ms - started_ms)
		if now_us >= next_tick_us:
			if _prev_tick_us > 0:
				var gap_us: int = now_us - _prev_tick_us
				if gap_us > _tick_gap_max_us:
					_tick_gap_max_us = gap_us
				if _stall_gap_us > 0 and gap_us >= _stall_gap_us:
					_stall_count += 1
					_stall_gaps_us.append(gap_us)
					if gap_us > _stall_gap_max_us:
						_stall_gap_max_us = gap_us
					if not _stall_seen:
						_stall_seen = true
					print("SHARD STALL pid=%d shard_id=%s tick=%d stall_index=%d gap_us=%d threshold_us=%d" % [
						OS.get_process_id(), _shard_id, _tick_hist.count + 1,
						_stall_count, gap_us, _stall_gap_us])
					_open_recovery_window()
			_prev_tick_us = now_us
			next_tick_us += TICK_USEC
			if next_tick_us < now_us - TICK_USEC:
				next_tick_us = now_us + TICK_USEC
			_run_tick()
		var live: int = _live_peers()
		if live > _peak_peers:
			_peak_peers = live
		if _joins >= _expected and live == 0 and _joins > 0 and not _idle_printed:
			_idle_printed = true
			print("SHARD IDLE pid=%d shard_id=%s live=0 joins=%d leaves=%d ticks=%d" % [
				OS.get_process_id(), _shard_id, _joins, _leaves, _tick_hist.count])
		if _stop_file != "":
			# Harness-controlled barrier: stay alive (polls still drain routed
			# traffic) until every guest is done and the drain window passed,
			# so no shard unregisters while another is still in the run.
			if FileAccess.file_exists(_stop_file):
				break
		elif _joins >= _expected and live == 0 and _joins > 0:
			if empty_since_ms < 0:
				empty_since_ms = now_ms
			if now_ms - empty_since_ms >= _settle_ms:
				break
		else:
			empty_since_ms = -1
		if _joins == 0 and Time.get_ticks_msec() - started_ms >= JOIN_WAIT_MS:
			break
		if _loop_delay_ms > 0:
			OS.delay_msec(_loop_delay_ms)

	_sample_mem(Time.get_ticks_msec() - started_ms)
	var wall_ms: int = Time.get_ticks_msec() - started_ms
	_snapshot_proc()
	_finalize_recovery_window()
	# Report pre-exit pending counts honestly. A tiny routed remainder is
	# flushed only so the lossless received==routed sum still holds; emit
	# credit is left as-is (normal runs end with 0 due routes).
	var tick_pending_routed_end: int = _tick_budget.pending_routed_count()
	if tick_pending_routed_end > 0:
		_tick_budget.flush_pending("routed", _routed_apply_cb)
	var tick_pending_emit_end: int = int(floor(_emit_credit)) if _emit_credit >= 1.0 else 0
	var tick_budget_deferred_ticks: int = _tick_budget.deferred_ticks_total
	var tick_pending_routed_max: int = _tick_budget.pending_routed_max
	var ticks: int = _tick_hist.count
	var p50: int = _tick_hist.percentile(0.50)
	var p99: int = _tick_hist.percentile(0.99)
	var worst: int = _tick_hist.max_us if ticks > 0 else 0
	var over: int = _tick_over_budget
	var post_ticks: int = _post_stall_tick_hist.count
	var post_p50: int = _post_stall_tick_hist.percentile(0.50)
	var post_p99: int = _post_stall_tick_hist.percentile(0.99)
	var post_worst: int = _post_stall_tick_hist.max_us if post_ticks > 0 else 0
	var rec_ticks: int = _recovery_tick_hist.count
	var rec_p50: int = _recovery_tick_hist.percentile(0.50)
	var rec_p99: int = _recovery_tick_hist.percentile(0.99)
	var rec_worst: int = _recovery_tick_hist.max_us if rec_ticks > 0 else 0
	var per_client_p99: int = maxi(0, _per_client_hist.percentile(0.99))
	var per_client_worst: int = _per_client_hist.max_us if _per_client_hist.count > 0 else 0
	_cap_derived = ClientCapacity.effective_cap(TICK_BUDGET_US, float(per_client_p99))
	_cap_honest = 1 if _expected <= _cap_derived else 0
	var _bytes_per_tick: int = int(_peer_bytes_total / max(1, _bytes_ticks))
	var _bytes_per_peer_tick: int = int(float(_bytes_per_tick) / float(max(1, _peak_peers)))
	print("SHARD BYTES pid=%d shard_id=%s ticks=%d peers=%d bytes_total=%d bytes_per_tick=%d bytes_per_peer_tick=%d peer_bytes_max=%d rows_total=%d rows_full_max=%d skipped_total=%d bytes_per_sec=%d" % [
		OS.get_process_id(), _shard_id, _bytes_ticks, _peak_peers, _peer_bytes_total,
		_bytes_per_tick, _bytes_per_peer_tick, _peer_bytes_max, _peer_rows_total,
		_rows_full_max, _peer_skipped_total, _bytes_per_tick * 20])
	print("SHARD RESULT pid=%d shard_id=%s port=%d cap=%d base_cap=%d expected=%d peak_peers=%d joins=%d leaves=%d ticks=%d tick_us=%d tick_p50_us=%d tick_p99_us=%d tick_max_us=%d tick_over_budget=%d routed_received=%d routed_foreign=%d routed_same_source=%d routed_batches_max=%d routed_by_player_rx=%d routed_by_shard_rx=%d route_emitted=%d route_by_player_tx=%d route_by_shard_tx=%d route_publish_fail=%d roster_adds=%d roster_removes=%d bus_id=%s target_shard=%s events_per_sec=%d churn=%d rss_kb=%d wall_ms=%d tick_slice_budget_us=%d tick_slices_deferred=%d tick_peers_deferred_max=%d tick_peers_deferred_total=%d tick_processed_total=%d stall_seen=%d stall_gap_max_us=%d stall_threshold_us=%d post_stall_ticks=%d post_stall_tick_p50_us=%d post_stall_tick_p99_us=%d post_stall_tick_max_us=%d post_stall_tick_over_budget=%d recovery_ticks=%d recovery_tick_p50_us=%d recovery_tick_p99_us=%d recovery_tick_max_us=%d recovery_tick_over_budget=%d stall_expected=%d stall_count=%d recovery_windows_started=%d recovery_windows_complete=%d recovery_min_ticks=%d recovery_p99_max_us=%d recovery_max_us=%d recovery_over_total=%d tick_budget_us=%d tick_budget_deferred_ticks=%d tick_pending_routed_max=%d tick_pending_routed_end=%d tick_pending_emit_end=%d tick_bus_rx_deferred_max=%d tick_phase_bundle_max_us=%d tick_phase_broadcast_max_us=%d tick_phase_poll_max_us=%d tick_phase_emit_max_us=%d proc_group=%d proc_shards=1 proc_rss_kb=%d tick_us_per_client_max=%d tick_us_per_client_p99=%d full_passes=%d cap_derived=%d cap_honest=%d" % [
		OS.get_process_id(), _shard_id, _port, _cap, cap_base, _expected, _peak_peers,
		_joins, _leaves, ticks, ticks, p50, p99, worst, over,
		_routed_received, _routed_foreign, _routed_same_source, _routed_batches_max,
		_routed_by_player_rx, _routed_by_shard_rx, _route_emitted,
		_route_by_player_tx, _route_by_shard_tx, _route_publish_fail,
		_roster_adds, _roster_removes, bus_id, _target_shard,
		_events_per_sec, int(_churn), _rss_kb, wall_ms, _tick_slice_us,
		_tick_slices_deferred, _tick_peers_deferred_max,
		_tick_peers_deferred_total, _tick_processed_total,
		int(_stall_seen), _stall_gap_max_us, _stall_gap_us, post_ticks,
		post_p50, post_p99, post_worst, _post_stall_over_budget,
		rec_ticks, rec_p50, rec_p99, rec_worst, _recovery_over_budget,
		_stall_expected, _stall_count, _recovery_windows_started,
		_recovery_windows_complete, _recovery_min_ticks, _recovery_p99_max_us,
		_recovery_max_us, _recovery_over_total, _tick_budget_us,
		tick_budget_deferred_ticks, tick_pending_routed_max,
		tick_pending_routed_end, tick_pending_emit_end, _bus_rx_deferred_max,
		_tick_bundle_max_us, _tick_broadcast_max_us, _tick_poll_max_us,
		_tick_emit_max_us, _proc_group, _rss_kb, per_client_worst, per_client_p99, _per_client_hist.count, _cap_derived, _cap_honest])
	if _order_probe:
		print("ORDER-EMIT shard_id=%s emitted=%d" % [_shard_id, _route_emitted])
		for src in _order_recv.keys():
			var recv_n: int = int(_order_recv[src])
			var last_n: int = int(_order_last[src])
			var dups_n: int = int(_order_dups[src])
			var gaps_n: int = int(_order_gaps[src])
			var unord_n: int = int(_order_unordered[src])
			var first_n: int = int(_order_first.get(src, -1))
			var ordered: int = 1 if (dups_n == 0 and gaps_n == 0 and first_n == 0 and recv_n == last_n + 1) else 0
			print("ORDER-PROBE shard_id=%s source=%s first=%d last=%d received=%d dups=%d gaps=%d unordered=%d ordered=%d" % [
				_shard_id, src, first_n, last_n, recv_n, dups_n, gaps_n, unord_n, ordered])
	_nm.stop_server()
	if _coord.has_method("announce_unregister_to_mesh"):
		_coord.announce_unregister_to_mesh(_shard_id)
	OS.delay_msec(20)
	quit(0)


func _live_peers() -> int:
	return _nm.connected_peers.size() if _nm != null else 0


func _sample_mem(rel_ms: int) -> void:
	_snapshot_proc()
	_mem_samples += 1
	print("SHARD MEM t=%d rss_kb=%d live=%d joins=%d leaves=%d ticks=%d routed_received=%d" % [
		rel_ms, _rss_kb, _live_peers(), _joins, _leaves, _tick_hist.count,
		_routed_received])


func _on_peer_joined(peer_id: int) -> void:
	_joins += 1
	_last_join_ms = Time.get_ticks_msec()
	var rel: int = _last_join_ms - _ready_ms
	if _first_join_ms < 0:
		_first_join_ms = rel
	_last_join_rel_ms = rel
	# Seat reservation is the real NetworkManager door; the mesh roster maps
	# each admitted peer to a stable player id for cross-shard targeting.
	# Pick a slot not held by a live peer so churn rejoin never collides.
	var cap_eff: int = max(1, _cap)
	var slot: int = -1
	for k in range(cap_eff):
		var cand: int = (_next_slot + k) % cap_eff
		if not _live_slots.has(cand):
			slot = cand
			_next_slot = (cand + 1) % cap_eff
			break
	if slot < 0:
		# More joins than cap (should not happen: NetworkManager queues past
		# cap); stay deterministic rather than dropping the roster entry.
		slot = _next_slot % cap_eff
		_next_slot = (slot + 1) % cap_eff
	_live_slots[slot] = true
	var player_id: String = "p_%s_%d" % [_shard_id, slot]
	_peer_player[peer_id] = player_id
	_peer_slot[peer_id] = slot
	_roster_adds += 1
	_publish_roster("roster_add", player_id, _live_peers())


func _on_peer_left(peer_id: int) -> void:
	_leaves += 1
	var player_id: String = str(_peer_player.get(peer_id, ""))
	if player_id != "":
		_peer_player.erase(peer_id)
		var freed_slot: int = int(_peer_slot.get(peer_id, -1))
		_peer_slot.erase(peer_id)
		if freed_slot >= 0:
			_live_slots.erase(freed_slot)
		_roster_removes += 1
		_publish_roster("roster_remove", player_id, _live_peers())


func _publish_roster(kind: String, player_id: String, count: int) -> void:
	var bus = _coord.bus() if _coord != null else null
	if bus == null:
		return
	var envelope: Dictionary = {
		"event_type": MSG_SHARD_ROUTE,
		"source_shard": _shard_id,
		"source_entity_id": player_id,
		"hlc_timestamp": Time.get_ticks_usec(),
		"payload": {"kind": kind, "player_id": player_id, "count": count},
	}
	bus.publish(ROUTE_TOPIC, envelope)


## One shard tick at 20 Hz: scoped world-state broadcast (only when live
## peers exist), drain the shard's routed target topic, then emit the tick's
## share of cross-shard route requests (only while the shard load is live).
func _apply_routed_message(raw: Variant) -> void:
	if not (raw is Dictionary):
		return
	var msg: Dictionary = raw
	if str(msg.get("event_type", "")) != MSG_SHARD_ROUTED:
		return
	_routed_received += 1
	if str(msg.get("source_shard", "")) != _shard_id:
		_routed_foreign += 1
	else:
		_routed_same_source += 1
	var by: String = str(msg.get("routed_by", ""))
	if by == "player":
		_routed_by_player_rx += 1
	elif by == "shard":
		_routed_by_shard_rx += 1
	if _order_probe:
		_record_order(msg)


## T151-SYN-16B6T round 12: record one routed event's seq against its source
## shard. A correct mesh delivers each source's seqs in strictly increasing
## order with no duplicates and no gaps; any of those faults is counted so the
## harness can refuse a run that lost, duplicated or reordered an event.
func _record_order(msg: Dictionary) -> void:
	var src: String = str(msg.get("source_shard", ""))
	var payload: Variant = msg.get("payload", {})
	var seq: int = -1
	if payload is Dictionary:
		seq = int((payload as Dictionary).get("seq", -1))
	if src == "" or seq < 0:
		return
	if not _order_recv.has(src):
		_order_recv[src] = 0
		_order_last[src] = -1
		_order_dups[src] = 0
		_order_gaps[src] = 0
		_order_unordered[src] = 0
		_order_first[src] = seq
	var last: int = int(_order_last[src])
	if seq <= last:
		_order_dups[src] = int(_order_dups[src]) + 1
		_order_unordered[src] = int(_order_unordered[src]) + 1
	elif seq > last + 1:
		_order_gaps[src] = int(_order_gaps[src]) + 1
		_order_last[src] = seq
	else:
		_order_last[src] = seq
	_order_recv[src] = int(_order_recv[src]) + 1


## One shard tick at 20 Hz: scoped world-state broadcast (only when live
## peers exist), drain the shard's routed target topic, then emit the tick's
## share of cross-shard route requests (only while the shard load is live).
## T151-SYN-16B6T round 10: every phase runs under the 50 ms tick budget;
## unfinished broadcast slices, routed messages and route credit carry to the
## next tick without loss or reordering.
func _run_tick() -> void:
	var t0: int = Time.get_ticks_usec()
	_tick += 1
	_tick_budget.begin_tick(t0)
	var ids: Array = _nm.connected_peers.keys()
	var live_n: int = ids.size()
	var visited: int = 0
	var deferred: int = 0
	var t_bundle_end: int = t0
	var t_broadcast_end: int = t0
	if not ids.is_empty():
		if _tick_budget.expired(ShardTickBudget.DRAIN_RESERVE_US):
			_tick_budget.note_deferred()
			_tick_slice_done = false
		else:
			ids.sort()
			# Build payload rows, peer views and row anchors in ONE pass per
			# broadcast pass, not once per deferred slice. NetworkManager
			# reuses the same payload snapshot while the cursor is mid-pass.
			var slice_done_before: bool = bool(_tick_slice_state.get("done", true))
			if slice_done_before:
				_pass_active = true
				_pass_cost_us = 0
				_pass_peers = live_n
			if slice_done_before or not _tick_bundle_built or _tick_bundle_state.is_empty():
				_tick_bundle_state = _build_state_bundle(ids)
				_tick_bundle_built = true
			t_bundle_end = Time.get_ticks_usec()
			var state: Dictionary = _tick_bundle_state
			var rem_b: int = _tick_budget.remaining_us() - ShardTickBudget.DRAIN_RESERVE_US
			if rem_b <= 0:
				_tick_budget.note_deferred()
				_tick_slice_done = false
			else:
				# T148-SYN-12RGA: process peers under a wall budget; an unfinished
				# slice resumes at its saved cursor next tick. The slice budget is
				# capped by the remaining total tick budget (leaving epilogue reserve).
				var slice_budget: int = rem_b
				if _tick_slice_us > 0 and _tick_slice_us < slice_budget:
					slice_budget = _tick_slice_us
				var slice_stats: Dictionary = _nm.broadcast_world_state_scoped(
					state["payload"], state["views"], state["anchors"], _aoi_radius, _delta,
					slice_budget, _tick_slice_state)
				visited = int(slice_stats.get("processed", live_n))
				deferred = int(slice_stats.get("deferred", 0))
				_peer_bytes_total += int(slice_stats.get("bytes", 0))
				var stat_peer_bytes: int = int(slice_stats.get("peer_bytes_max", 0))
				if stat_peer_bytes > _peer_bytes_max:
					_peer_bytes_max = stat_peer_bytes
				_peer_rows_total += int(slice_stats.get("rows", 0))
				var stat_rows_full: int = int(slice_stats.get("rows_full", 0))
				if stat_rows_full > _rows_full_max:
					_rows_full_max = stat_rows_full
				_peer_skipped_total += int(slice_stats.get("skipped", 0))
				_bytes_ticks += 1
				_tick_processed_total += visited
				if deferred > 0:
					_tick_slices_deferred += 1
					_tick_peers_deferred_total += deferred
					if deferred > _tick_peers_deferred_max:
						_tick_peers_deferred_max = deferred
				_tick_slice_done = bool(slice_stats.get("slice_done", true))
				if _tick_slice_done:
					_tick_bundle_built = false
					_tick_bundle_state = {}
				elif _tick_budget.expired():
					_tick_budget.note_deferred()
		t_broadcast_end = Time.get_ticks_usec()
	else:
		visited = 0
		_tick_slice_done = false
		if _tick_bundle_built or not bool(_tick_slice_state.get("done", true)):
			_tick_bundle_built = false
			_tick_bundle_state = {}
			_tick_slice_state["cursor"] = 0
			_tick_slice_state["done"] = true
			_tick_slice_state.erase("_prep")
		t_broadcast_end = t_bundle_end
	# Drain cross-shard routed traffic for THIS shard only. The coordinator
	# publishes one Array of routed envelopes per target per tick; flatten it
	# into the carry queue and process as many messages as the budget allows.
	var bus = _coord.bus()
	var t_poll_end: int = t_broadcast_end
	if bus != null:
		var rem_poll: int = _tick_budget.remaining_us() - ShardTickBudget.DRAIN_RESERVE_US
		if rem_poll > 0:
			var raw_batch: Array = bus.poll(_shard_topic, rem_poll)
			if bus.has_method("get_poll_debug"):
				var pdebug: Dictionary = bus.get_poll_debug()
				var dmax: int = int(pdebug.get("deferred_bytes_max", 0))
				if dmax > _bus_rx_deferred_max:
					_bus_rx_deferred_max = dmax
				if bool(pdebug.get("budget_stopped", false)):
					_tick_budget.note_deferred()
			var batch: Array = []
			for item in raw_batch:
				if item is Array:
					batch.append_array(item)
				else:
					batch.append(item)
			var batch_size: int = batch.size()
			if batch_size > _routed_batches_max:
				_routed_batches_max = batch_size
			_tick_budget.enqueue_routed(batch)
		else:
			_tick_budget.note_deferred()
		_tick_budget.drain_pending("routed", _routed_apply_cb)
		t_poll_end = Time.get_ticks_usec()
	# Emit cross-shard route requests only while the shard load is live. With
	# churn=0 that means full (all expected real clients seated), so the
	# target-rate run is not mixed with the join-ramp ticks; with churn=1 it
	# means as long as at least one real client is seated, so traffic continues
	# through the churn dips. One Array publish per tick carries this tick's
	# share; credit for routes not built before the deadline carries over.
	var emitting: bool = (ids.size() > 0) if _churn else (ids.size() >= _expected)
	if emitting and _events_per_sec > 0 and bus != null:
		_emit_credit += float(_events_per_sec) / 20.0
		if _emit_credit > 5000.0:
			_emit_credit = 5000.0
		var out: Array = []
		var tx_player: int = 0
		var tx_shard: int = 0
		while _emit_credit >= 1.0:
			if _tick_budget.expired(ShardTickBudget.DRAIN_RESERVE_US):
				_tick_budget.note_deferred()
				break
			_emit_credit -= 1.0
			if _append_route(out):
				tx_player += 1
			else:
				tx_shard += 1
		if not out.is_empty():
			var ok: int = int(bus.publish(ROUTE_TOPIC, out))
			if ok > 0:
				_route_emitted += out.size()
				_route_by_player_tx += tx_player
				_route_by_shard_tx += tx_shard
			else:
				_route_publish_fail += out.size()
	var t_end: int = Time.get_ticks_usec()
	_tick_budget.finish_tick()
	var cost: int = t_end - t0
	var bundle_cost: int = t_bundle_end - t0
	var broadcast_cost: int = t_broadcast_end - t_bundle_end
	var poll_cost: int = t_poll_end - t_broadcast_end
	var emit_cost: int = t_end - t_poll_end
	if _expected > 0 and live_n >= _expected:
		# Per-client tick cost, sampled only at FULL load (live_n >= expected):
		# a join-ramp tick serves a handful of peers, so its fixed overhead
		# divided by few clients reads as a huge per-client cost that never
		# recurs at the cap. A sample is ONE COMPLETE PASS (see the histogram's
		# note): the cost is summed over the ticks that carried it, because the
		# broadcast slices under a wall budget and one tick sees only part of
		# the peer set.
		if _pass_active and live_n >= _expected:
			_pass_cost_us += bundle_cost + broadcast_cost
			if _tick_slice_done:
				_per_client_hist.add(int(round(ClientCapacity.per_client_us(_pass_cost_us, maxi(1, _pass_peers)))))
				_pass_cost_us = 0
				_pass_active = false
	if bundle_cost > _tick_bundle_max_us:
		_tick_bundle_max_us = bundle_cost
	if broadcast_cost > _tick_broadcast_max_us:
		_tick_broadcast_max_us = broadcast_cost
	if poll_cost > _tick_poll_max_us:
		_tick_poll_max_us = poll_cost
	if emit_cost > _tick_emit_max_us:
		_tick_emit_max_us = emit_cost
	if cost >= TICK_SLOW_LOG_US:
		print("SHARD SLOW tick=%d total_us=%d bundle_us=%d broadcast_us=%d poll_us=%d emit_us=%d live=%d visited=%d deferred=%d budget_deferred=%d pending_routed=%d" % [
			_tick, cost, bundle_cost, broadcast_cost, poll_cost, emit_cost, live_n, visited,
			deferred, int(_tick_budget.deferred_this_tick), _tick_budget.pending_routed_count()])
	_tick_hist.add(cost)
	if cost > TICK_BUDGET_US:
		_tick_over_budget += 1
	if _stall_seen:
		_post_stall_tick_hist.add(cost)
		if cost > TICK_BUDGET_US:
			_post_stall_over_budget += 1
		_record_recovery_tick(cost)


## Build one route request into `out`; returns true for a player-targeted
## route (even seq) and false for an explicit target-shard route (odd seq).
func _append_route(out: Array) -> bool:
	var seq: int = _route_seq
	_route_seq += 1
	var payload: Dictionary = {
		"kind": "mesh_event",
		"seq": seq,
		"target_shard": _target_shard,
		"data": {"seq": seq, "k": ("move" if (seq % 2) == 0 else "chat") if _order_probe else "mesh"},
	}
	if _order_probe:
		payload["probe_pair"] = "%s->%s" % [_shard_id, _target_shard]
	var is_player_route: bool = (seq % 2) == 0
	if is_player_route:
		# Player-targeted: the coordinator resolves target_player through its
		# roster when known; target_shard stays as the fallback while the
		# target shard is still filling its seats.
		payload["target_player"] = "p_%s_%d" % [_target_shard, int(seq / 2) % max(1, _cap)]
	out.append({
		"event_type": MSG_SHARD_ROUTE,
		"source_shard": _shard_id,
		"source_entity_id": "",
		"hlc_timestamp": Time.get_ticks_usec(),
		"payload": payload,
	})
	return is_player_route


## Deterministic grid seat for a peer: slot = peer_id % cap, 12 m apart.
## The grid is square-ish: cols = ceil(sqrt(cap)) (10x10 for 100 seats, so
## 100-seat positions match the old grid; 16x16 for 250, 18x18 for 300) so
## seats above 100 get unique positions instead of repeating the first 100.
## About 10% of rows step 0.25 m every 10 ticks (same grid as nm_scale_host).
func _peer_pos(peer_id: int, tick: int) -> Vector3:
	var cap: int = max(1, _cap)
	var slot: int = absi(peer_id) % cap
	var col: int = slot % _grid_cols
	var row_i: int = int(slot / _grid_cols)
	var pos := Vector3(GRID_ORIGIN.x + float(col) * GRID_SPACING_M, 0.0,
		GRID_ORIGIN.z + float(row_i) * GRID_SPACING_M)
	var phase: int = int((tick + slot) / 10)
	if _move_every_tick:
		pos.x += 0.25 * float(tick % 4)
	elif (phase + slot) % 2 == 0:
		pos.x += 0.25
	return pos


func _build_state_bundle(ids: Array) -> Dictionary:
	var rows: Array = []
	var views: Dictionary = {}
	var anchors: Dictionary = {}
	var t: int = _tick
	rows.append({"op": "set", "path": "world/host",
		"state": {"p": [GRID_ORIGIN.x, 0.0, GRID_ORIGIN.z], "y": 0.0, "hp": 100}})
	for raw in ids:
		var pid: int = int(raw)
		var pos: Vector3 = _peer_pos(pid, t)
		rows.append({"op": "set", "path": "agent/peer_%d" % pid,
			"state": {"p": [pos.x, 0.0, pos.z], "y": 0.0, "hp": 100}})
		views[pid] = pos
		anchors["agent/peer_%d" % pid] = pos
	return {
		"payload": {"tick": t, "root_hash": _root_hash, "diff": rows, "lod_level": 0},
		"views": views, "anchors": anchors,
	}


func _open_recovery_window() -> void:
	if _recovery_active:
		_finalize_recovery_window()
	_recovery_current = []
	_recovery_active = true
	_recovery_windows_started += 1


func _record_recovery_tick(cost: int) -> void:
	if not _recovery_active:
		return
	_recovery_current.append(cost)
	if _stall_count == 1:
		_recovery_tick_hist.add(cost)
		if cost > TICK_BUDGET_US:
			_recovery_over_budget += 1
	if _recovery_current.size() >= RECOVERY_TICKS:
		_finalize_recovery_window()


func _finalize_recovery_window() -> void:
	if not _recovery_active:
		return
	var n: int = _recovery_current.size()
	if n > 0:
		var sorted: Array = _recovery_current.duplicate()
		sorted.sort()
		var p99: int = _pct(sorted, 0.99)
		var worst: int = int(sorted[n - 1])
		var over: int = 0
		for c in sorted:
			if int(c) > TICK_BUDGET_US:
				over += 1
		if _recovery_min_ticks < 0 or n < _recovery_min_ticks:
			_recovery_min_ticks = n
		if p99 > _recovery_p99_max_us:
			_recovery_p99_max_us = p99
		if worst > _recovery_max_us:
			_recovery_max_us = worst
		_recovery_over_total += over
		if n >= RECOVERY_TICKS:
			_recovery_windows_complete += 1
	_recovery_active = false
	_recovery_current = []


func _pct(values: Array, fraction: float) -> int:
	if values.is_empty():
		return -1
	var index: int = int(round(float(values.size() - 1) * fraction))
	index = clampi(index, 0, values.size() - 1)
	return int(values[index])


func _snapshot_proc() -> void:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
			_rss_kb = _first_int(line)
		elif line.begins_with("VmHWM:"):
			_rss_peak_kb = _first_int(line)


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
