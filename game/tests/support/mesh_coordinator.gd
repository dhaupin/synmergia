## mesh_coordinator.gd -- the coordinator process of the scale round 4 item 3
## mesh harness (T144-SYN-EMGD9).
##
## Runs the REAL CoordinatorService autoload bound to the TCP mesh broker
## (SHARD_BUS_BACKEND=tcp, START_MODE=coordinator) and calls its
## coordinator_tick() at 20 Hz (--tick_ms=50). Each tick ingests mesh
## registrations, drains the shards' route requests from coordinator:route,
## resolves the destination shard (roster or explicit target) and publishes
## the routed envelope to coordinator:shard:<target>. The coordinator does NOT
## serve ENet seats: it only routes cross-shard traffic.
##
## Args:
##   --shards=2 --hold=35 --tick_ms=50 --mem_every_ms=5000
##
## Prints:
##   COORDINATOR READY pid, bus, budget_ms, tick_ms, shards_expected,
##                     route_topic
##   COORDINATOR MEM t, rss_kb, shards, roster, routed, dropped
##   COORDINATOR RESULT pid, bus, ticks, tick_us, tick_p50_us, tick_p99_us,
##                     tick_max_us, tick_over_budget, budget_ms,
##                     tick_gap_max_us, routed_total, dropped_total,
##                     by_player_total, by_shard_total, roster_messages,
##                     batch_max, shards_seen, roster_peak, registered_shards,
##                     roster_players, shard_ids, rss_kb, rss_peak_kb, wall_ms
extends SceneTree

const TICK_BUDGET_US: int = 50000
const TickLatencyHist = preload("res://core/mesh/tick_latency_hist.gd")

var _coord
var _shards_expected: int = 2
var _hold_sec: int = 35
var _tick_ms: int = 50
var _mem_every_ms: int = 5000
## Round 11 (T157-SYN-ZPJ83): fixed-memory histograms replace the unbounded
## tick Arrays so a 30-minute soak stays RSS-flat (~1.9 MB was retained by
## the old _tick_us/_route_tick_us arrays).
var _tick_hist = TickLatencyHist.new()
## Ticks that actually processed cross-shard route traffic (routed or dropped).
## The target-load p50/p99 are reported over THESE ticks; tick_p50/tick_p99
## stay the all-tick figures (boot, idle and drain ticks included).
var _route_tick_hist = TickLatencyHist.new()
var _route_over_budget: int = 0
var _prev_tick_us: int = 0
var _tick_gap_max_us: int = 0
var _phase_ingest_max_us: int = 0
var _phase_poll_max_us: int = 0
var _phase_route_max_us: int = 0
var _phase_publish_max_us: int = 0
var _over_budget: int = 0
var _shards_seen: int = 0
var _roster_peak: int = 0
## Early exit: once every expected shard has registered and then all of them
## have announced unregister (registered_shards == 0), stay a short grace
## window and exit. This does not depend on process boot time, so a slow
## runner never cuts the coordinator off before its shards finish.
var _all_gone_since_ms: int = -1
var _mem_samples: int = 0
var _next_mem_ms: int = 0
var _rss_kb: int = -1
var _rss_peak_kb: int = -1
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
## T0G08A-SYN-P142B: cross-shard HANDOFF at load. When > 0, every interval the
## coordinator hands one live roster player to another online shard through the
## handoff law, and the gate asserts the moves landed, none were refused, and
## the roster still counts every player exactly once.
var _handoff_every_ms: int = 0
var _next_handoff_ms: int = 0
var _handoff_ok: int = 0
var _handoff_refused: int = 0
var _handoff_last_id: int = 0
var _handoff_roster_sum: int = -1
## Per-tick roster invariant: the shards' player_count must sum to the
## roster's own size, or a move double-counted (or lost) a player.
var _roster_sum_peak: int = 0
var _roster_mismatch_ticks: int = -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_shards_expected = int(args.get("shards", "2"))
	_hold_sec = int(args.get("hold", "35"))
	_tick_ms = int(args.get("tick_ms", "50"))
	if _tick_ms < 1:
		_tick_ms = 50
	_mem_every_ms = int(args.get("mem_every_ms", "5000"))
	_stall_gap_us = max(0, int(args.get("stall_gap_us", "0")))
	_handoff_every_ms = max(0, int(args.get("handoff_every_ms", "0")))
	_stall_expected = max(1, int(args.get("stall_expected", "1")))
	## T151-SYN-16B6T round 12: the harness writes STOP_FILE once every shard
	## has drained (no live peers). Without this the coordinator can hold for
	## its full --hold budget when a packed shard's unregister does not land
	## (measured at 100 shards: one logical shard lingered, holding 605 s). The
	## stop file bounds every rung to its drain time while still printing the
	## COORDINATOR RESULT line; a run that never drains still ends at --hold.
	var stop_file: String = str(args.get("stop_file", ""))
	await process_frame
	await process_frame
	_coord = root.get_node_or_null("CoordinatorService")
	if _coord == null:
		print("COORDINATOR REFUSED: no CoordinatorService autoload")
		quit(1)
		return
	if not _coord.has_method("coordinator_tick") or not _coord.has_method("get_coordinator_stats"):
		print("COORDINATOR REFUSED: CoordinatorService has no coordinator_tick/get_coordinator_stats")
		quit(1)
		return
	var bus = _coord.bus()
	var bus_id: String = str(bus.get_id()) if bus != null else "none"
	if bus == null or bus_id != "tcp":
		print("COORDINATOR REFUSED: CoordinatorService bus is '%s', expected 'tcp'" % bus_id)
		quit(1)
		return
	var stats0: Dictionary = _coord.get_coordinator_stats()
	var budget_ms: float = float(stats0.get("budget_ms", 50.0))
	var started_ms: int = Time.get_ticks_msec()
	_next_mem_ms = started_ms
	_snapshot_proc()
	print("COORDINATOR READY pid=%d bus=%s budget_ms=%.1f tick_ms=%d shards_expected=%d route_topic=%s" % [
		OS.get_process_id(), bus_id, budget_ms, _tick_ms, _shards_expected,
		"coordinator:route"])

	var deadline_ms: int = started_ms + int(_hold_sec) * 1000
	var tick_usec: int = _tick_ms * 1000
	var next_tick_us: int = Time.get_ticks_usec() + tick_usec
	while Time.get_ticks_msec() < deadline_ms:
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		var now_ms: int = Time.get_ticks_msec()
		if stop_file != "" and FileAccess.file_exists(stop_file):
			break
		if now_us >= next_tick_us:
			var tick_no: int = _tick_hist.count + 1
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
					print("COORDINATOR STALL tick=%d stall_index=%d gap_us=%d threshold_us=%d" % [
						tick_no, _stall_count, gap_us, _stall_gap_us])
					_open_recovery_window()
			_prev_tick_us = now_us
			next_tick_us += tick_usec
			if next_tick_us < now_us - tick_usec:
				next_tick_us = now_us + tick_usec
			var t0: int = Time.get_ticks_usec()
			var res: Dictionary = _coord.coordinator_tick()
			var cost: int = Time.get_ticks_usec() - t0
			_tick_hist.add(cost)
			if _stall_seen:
				_post_stall_tick_hist.add(cost)
				if cost > TICK_BUDGET_US:
					_post_stall_over_budget += 1
				_record_recovery_tick(cost)
			var route_events: int = int(res.get("routed", 0)) + int(res.get("dropped", 0))
			if route_events > 0:
				_route_tick_hist.add(cost)
				if cost > TICK_BUDGET_US:
					_route_over_budget += 1
			if cost > TICK_BUDGET_US:
				_over_budget += 1
			var p_ingest: int = int(res.get("ingest_us", 0))
			var p_poll: int = int(res.get("poll_us", 0))
			var p_route: int = int(res.get("route_us", 0))
			var p_publish: int = int(res.get("publish_us", 0))
			if p_ingest > _phase_ingest_max_us:
				_phase_ingest_max_us = p_ingest
			if p_poll > _phase_poll_max_us:
				_phase_poll_max_us = p_poll
			if p_route > _phase_route_max_us:
				_phase_route_max_us = p_route
			if p_publish > _phase_publish_max_us:
				_phase_publish_max_us = p_publish
			if cost >= 10000:
				print("COORDINATOR SLOW tick=%d total_us=%d ingest_us=%d ingest_io_us=%d ingest_parse_us=%d ingest_lines=%d ingest_bytes=%d poll_us=%d read_io_us=%d read_parse_us=%d read_lines=%d read_bytes=%d route_us=%d publish_us=%d batch=%d routed=%d dropped=%d roster=%d deferred=%d pending_mesh=%d pending_route=%d pending_publish=%d budget_us=%d" % [
					tick_no, cost, p_ingest, int(res.get("ingest_io_us", 0)),
					int(res.get("ingest_parse_us", 0)), int(res.get("ingest_lines", 0)),
					int(res.get("ingest_bytes", 0)), p_poll,
					int(res.get("read_io_us", 0)), int(res.get("read_parse_us", 0)),
					int(res.get("read_lines", 0)), int(res.get("read_bytes", 0)),
					p_route, p_publish,
					int(res.get("batch", 0)), int(res.get("routed", 0)),
					int(res.get("dropped", 0)), int(res.get("roster", 0)),
					int(res.get("deferred", 0)), int(res.get("pending_mesh", 0)),
					int(res.get("pending_route", 0)), int(res.get("pending_publish", 0)),
					int(res.get("budget_us", 0))])
			var st: Dictionary = _coord.get_coordinator_stats()
			var reg: int = int(st.get("registered_shards", 0))
			if reg > _shards_seen:
				_shards_seen = reg
			var rp: int = int(st.get("roster_players", 0))
			if rp > _roster_peak:
				_roster_peak = rp
			if rp > 0:
				if _roster_mismatch_ticks < 0:
					_roster_mismatch_ticks = 0
				var sum_now: int = _roster_sum()
				if sum_now > _roster_sum_peak:
					_roster_sum_peak = sum_now
				if sum_now != rp:
					_roster_mismatch_ticks += 1
			if _shards_expected > 0 and _shards_seen >= _shards_expected and reg == 0:
				if _all_gone_since_ms < 0:
					_all_gone_since_ms = now_ms
				elif now_ms - _all_gone_since_ms >= 300:
					break
			else:
				_all_gone_since_ms = -1
		if now_ms >= _next_mem_ms:
			_next_mem_ms = now_ms + _mem_every_ms
			_sample_mem(now_ms - started_ms)
		if _handoff_every_ms > 0 and now_ms >= _next_handoff_ms:
			_next_handoff_ms = now_ms + _handoff_every_ms
			_handoff_once()
		OS.delay_msec(1)

	# Exit-only lossless drain: report any queued work before the flush, then
	# fold every remaining route/mesh item into the final totals so the
	# lossless harness equality (emitted == routed + dropped) holds.
	var st_pre: Dictionary = _coord.get_coordinator_stats()
	var pending_mesh_pre: int = int(st_pre.get("tick_pending_mesh_end", 0))
	var pending_route_pre: int = int(st_pre.get("tick_pending_route_end", 0))
	var pending_publish_pre: int = int(st_pre.get("tick_pending_publish_end", 0))
	var flush_res: Dictionary = {}
	if _coord.has_method("flush_coordinator_pending"):
		flush_res = _coord.flush_coordinator_pending()
	var wall_ms: int = Time.get_ticks_msec() - started_ms
	_snapshot_proc()
	var st_end: Dictionary = _coord.get_coordinator_stats()
	_handoff_roster_sum = _roster_sum()
	_finalize_recovery_window()
	var ticks: int = _tick_hist.count
	var p50: int = _tick_hist.percentile(0.50)
	var p99: int = _tick_hist.percentile(0.99)
	var worst: int = _tick_hist.max_us if ticks > 0 else 0
	var route_ticks: int = _route_tick_hist.count
	var route_p50: int = _route_tick_hist.percentile(0.50)
	var route_p99: int = _route_tick_hist.percentile(0.99)
	var route_worst: int = _route_tick_hist.max_us if route_ticks > 0 else 0
	var post_ticks: int = _post_stall_tick_hist.count
	var post_p50: int = _post_stall_tick_hist.percentile(0.50)
	var post_p99: int = _post_stall_tick_hist.percentile(0.99)
	var post_worst: int = _post_stall_tick_hist.max_us if post_ticks > 0 else 0
	var rec_ticks: int = _recovery_tick_hist.count
	var rec_p50: int = _recovery_tick_hist.percentile(0.50)
	var rec_p99: int = _recovery_tick_hist.percentile(0.99)
	var rec_worst: int = _recovery_tick_hist.max_us if rec_ticks > 0 else 0
	var budget_final: float = float(st_end.get("budget_ms", budget_ms))
	var ids_raw: Variant = st_end.get("shard_ids", [])
	var ids_parts: Array = []
	if ids_raw is Array:
		for sid in ids_raw:
			ids_parts.append(str(sid))
	var shard_ids: String = ",".join(ids_parts)
	if shard_ids == "":
		shard_ids = "none"
	# Seam band read counters (T0G33P-SYN-8ZKNJ): the read stage's own numbers,
	# reported beside the tick so a seam cost is attributable without a profiler.
	var _band_stats: Dictionary = _coord.get_coordinator_stats()
	print("COORDINATOR RESULT pid=%d bus=%s ticks=%d tick_us=%d tick_p50_us=%d tick_p99_us=%d tick_max_us=%d tick_over_budget=%d route_ticks=%d route_tick_p50_us=%d route_tick_p99_us=%d route_tick_max_us=%d route_tick_over_budget=%d budget_ms=%.1f tick_gap_max_us=%d phase_ingest_max_us=%d phase_poll_max_us=%d phase_route_max_us=%d phase_publish_max_us=%d routed_total=%d dropped_total=%d by_player_total=%d by_shard_total=%d roster_messages=%d batch_max=%d shards_seen=%d roster_peak=%d registered_shards=%d roster_players=%d roster_sum=%d roster_sum_peak=%d roster_mismatch_ticks=%d handoff_ok=%d handoff_refused=%d handoff_last_id=%d shard_ids=%s band_requests=%d band_forwarded=%d band_replies=%d band_rows=%d band_bytes=%d band_refused=%d band_deferred=%d band_budget_us=%d band_us_max=%d rss_kb=%d rss_peak_kb=%d wall_ms=%d stall_seen=%d stall_gap_max_us=%d stall_threshold_us=%d post_stall_ticks=%d post_stall_tick_p50_us=%d post_stall_tick_p99_us=%d post_stall_tick_max_us=%d post_stall_tick_over_budget=%d recovery_ticks=%d recovery_tick_p50_us=%d recovery_tick_p99_us=%d recovery_tick_max_us=%d recovery_tick_over_budget=%d stall_expected=%d stall_count=%d recovery_windows_started=%d recovery_windows_complete=%d recovery_min_ticks=%d recovery_p99_max_us=%d recovery_max_us=%d recovery_over_total=%d tick_budget_us=%d tick_budget_deferred_ticks=%d tick_pending_mesh_max=%d tick_pending_mesh_end=%d tick_pending_route_max=%d tick_pending_route_end=%d tick_pending_publish_max=%d tick_pending_publish_end=%d pending_mesh_end_preflush=%d pending_route_end_preflush=%d pending_publish_end_preflush=%d flushed_mesh=%d flushed_routed=%d flushed_dropped=%d flushed_roster=%d" % [
		OS.get_process_id(), bus_id, ticks, ticks, p50, p99, worst,
		_over_budget, route_ticks, route_p50, route_p99, route_worst,
		_route_over_budget, budget_final, _tick_gap_max_us,
		_phase_ingest_max_us, _phase_poll_max_us, _phase_route_max_us,
		_phase_publish_max_us,
		int(st_end.get("routed_total", 0)), int(st_end.get("dropped_total", 0)),
		int(st_end.get("by_player_total", 0)), int(st_end.get("by_shard_total", 0)),
		int(st_end.get("roster_messages", 0)), int(st_end.get("batch_max", 0)),
		_shards_seen, _roster_peak, int(st_end.get("registered_shards", 0)),
		int(st_end.get("roster_players", 0)), _handoff_roster_sum, _roster_sum_peak, _roster_mismatch_ticks, _handoff_ok,
		_handoff_refused, _handoff_last_id, shard_ids,
		int(_band_stats.get("band_requests", 0)), int(_band_stats.get("band_forwarded", 0)),
		int(_band_stats.get("band_replies", 0)), int(_band_stats.get("band_rows", 0)),
		int(_band_stats.get("band_bytes", 0)), int(_band_stats.get("band_refused", 0)),
		int(_band_stats.get("band_deferred", 0)), int(_band_stats.get("band_budget_us", 0)),
		int(_band_stats.get("band_us_max", 0)), _rss_kb,
		_rss_peak_kb, wall_ms, int(_stall_seen), _stall_gap_max_us, _stall_gap_us,
		post_ticks, post_p50, post_p99, post_worst, _post_stall_over_budget,
		rec_ticks, rec_p50, rec_p99, rec_worst, _recovery_over_budget,
		_stall_expected, _stall_count, _recovery_windows_started,
		_recovery_windows_complete, _recovery_min_ticks, _recovery_p99_max_us,
		_recovery_max_us, _recovery_over_total,
		int(st_end.get("tick_budget_us", TICK_BUDGET_US)),
		int(st_end.get("tick_budget_deferred_ticks", 0)),
		int(st_end.get("tick_pending_mesh_max", 0)),
		int(st_end.get("tick_pending_mesh_end", 0)),
		int(st_end.get("tick_pending_route_max", 0)),
		int(st_end.get("tick_pending_route_end", 0)),
		int(st_end.get("tick_pending_publish_max", 0)),
		int(st_end.get("tick_pending_publish_end", 0)),
		pending_mesh_pre, pending_route_pre, pending_publish_pre,
		int(flush_res.get("mesh", 0)), int(flush_res.get("routed", 0)),
		int(flush_res.get("dropped", 0)), int(flush_res.get("roster", 0))])
	quit(0)


## Hand ONE live roster player to another online shard through the real law.
## The roster is the coordinator's own player->shard map (never a harness
## invention), and the target is a shard that is actually online, so a landed
## handoff is a move the mesh could perform. A refusal is counted, not hidden.
func _handoff_once() -> void:
	if _coord == null or not _coord.has_method("handoff_player"):
		return
	var snap: Dictionary = _coord.to_dict()
	var map_v: Variant = snap.get("player_shard_map", {})
	if not (map_v is Dictionary):
		return
	var map: Dictionary = map_v
	var ids: Array = map.keys()
	ids.sort()
	var shards: Array = _coord.get_all_shard_ids()
	shards.sort()
	if ids.is_empty() or shards.size() < 2:
		return
	for pid in ids:
		var from_shard: String = str(map.get(pid, ""))
		if from_shard.is_empty():
			continue
		for to_shard in shards:
			if str(to_shard) == from_shard or not _coord.is_shard_online(str(to_shard)):
				continue
			var res: Dictionary = _coord.handoff_player(str(pid), from_shard, str(to_shard), "soak")
			if bool(res.get("ok", false)):
				_handoff_ok += 1
				_handoff_last_id = int(res.get("handoff_id", 0))
				return
			_handoff_refused += 1


## Every player counted exactly once across the shards: the invariant a handoff
## must preserve (a double count is what a broken move looks like).
func _roster_sum() -> int:
	var total: int = 0
	for sid in _coord.get_all_shard_ids():
		total += int(_coord.get_shard_info(str(sid)).get("player_count", 0))
	return total


func _sample_mem(rel_ms: int) -> void:
	_snapshot_proc()
	_mem_samples += 1
	var st: Dictionary = _coord.get_coordinator_stats()
	print("COORDINATOR MEM t=%d rss_kb=%d shards=%d roster=%d routed=%d dropped=%d" % [
		rel_ms, _rss_kb, int(st.get("registered_shards", 0)),
		int(st.get("roster_players", 0)), int(st.get("routed_total", 0)),
		int(st.get("dropped_total", 0))])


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
