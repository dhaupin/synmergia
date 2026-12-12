# probe_arena_world_entry.gd - the coliseum entry on the SHIPPED world.
#
# Round 61: a body that queued at the arena stone was carried into Haven
# Coliseum and the world wedged (main thread 100%, /health dead, the log
# stops after the lobby notice). Every room probe passes in isolation
# (probe_arena_instance, probe_bout_flow, probe_trial_bout, probe_scene_swap),
# so the missing leg is the globe + the room + a REAL body in one tree.
#
# Three legs, each printed BEFORE it runs, so a wedge leaves the last line as
# the call that never returned:
#   A. stand the body inside the stone's trigger box (what a fresh spawn at
#      the old stone position did, and what a walk-in does),
#   B. the stone's own path: InstanceService.join_instance,
#   C. the lobby loop: solo queue -> aging sweep -> trial room -> bout start,
#      then the return home.
#
# Run: godot --headless --path . --script res://tests/probe_arena_world_entry.gd
# Exit 0 = the world survived every leg; 1 = a leg failed; a timeout = wedge.

extends SceneTree

const ZONE := "zone_arena_coliseum"

var _boot = null
var _globe: Node = null
var _player: Node = null
var _fails: int = 0
var _zm: Node = null


func _initialize() -> void:
	print("[entry] booting the shipped globe")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	_globe = await _boot.boot(self, 20000.0, "main")
	if _globe == null:
		print("[entry] FAIL the globe did not boot")
		quit(1)
		return
	current_scene = _globe
	_run.call_deferred()


func _zone_of(entity) -> String:
	if _zm == null or entity == null:
		return "?"
	var z = _zm.get_entity_zone(entity)
	return str(z.id) if z != null else "(none)"


func _frames_advance(leg: String) -> void:
	var f0: int = Engine.get_process_frames()
	for i in range(90):
		await process_frame
	var f1: int = Engine.get_process_frames()
	print("[entry] %s: frames %d -> %d" % [leg, f0, f1])
	if f1 <= f0:
		print("[entry] FAIL the main loop stopped after %s" % leg)
		_fails += 1


func _run() -> void:
	_player = _boot.player(_globe)
	_zm = root.get_node_or_null("ZoneManager")
	var lobby = root.get_node_or_null("LobbyService")
	var host = root.get_node_or_null("BoutHostService")
	var rooms = root.get_node_or_null("ArenaRoomService")
	var scope = root.get_node_or_null("ScopeService")
	var isvc = root.get_node_or_null("InstanceService")
	print("[entry] player=%s frames=%d" % [str(_player), Engine.get_process_frames()])
	if _player == null or lobby == null or host == null or rooms == null or isvc == null:
		print("[entry] FAIL services missing")
		quit(1)
		return
	var eid: String = str(_player.entity_id)

	var gateway = _globe.get("arena_gateway")
	if gateway == null or not is_instance_valid(gateway):
		print("[entry] FAIL no arena gateway in the world")
		quit(1)
		return
	var stone: Vector3 = gateway.global_position
	print("[entry] stone=%s gateway monitoring=%s mask=%d" % [
		str(stone), str(gateway.monitoring), gateway.collision_mask])
	print("[entry] body layer=%d (entity bit=%d)" % [
		_player.collision_layer, gateway.collision_mask])

	# ---- Leg A: stand the body inside the trigger box ----------------------
	print("[entry] A: standing the body in the stone box (zone before: %s)" % _zone_of(_player))
	var want: Vector3 = stone + Vector3(0, 2.0, 0)
	_player.global_position = want
	await process_frame
	await process_frame
	print("[entry] A: wanted=%s body=%s distance=%.2f" % [
		str(want), str(_player.global_position), _player.global_position.distance_to(want)])
	print("[entry] A: overlapping bodies=%d queue_mode=%s" % [
		gateway.get_overlapping_bodies().size(), str(gateway.queue_mode)])
	await _frames_advance("stone stand")
	print("[entry] A: zone after=%s queue_for=%s instance zoned=%s" % [
		_zone_of(_player), lobby.queue_for(eid), str(_zm.get_zone("instance_0") != null)])
	# A stone is the lobby's door (queue_mode default): standing in it must
	# ENQUEUE, not book a room nobody hosts.
	if lobby.queue_for(eid) != ZONE:
		print("[entry] FAIL the walk-in stone did not enqueue the body")
		_fails += 1
	if _zm.get_zone("instance_0") != null:
		print("[entry] FAIL the walk-in stone booked a direct instance")
		_fails += 1
	lobby.leave_queue(eid)

	# ---- Leg B: the stone's own path ---------------------------------------
	print("[entry] B: direct join_instance (the stone's walk-in path)")
	var direct: Dictionary = isvc.join_instance(_player, ZONE)
	print("[entry] B: join_instance -> %s" % str(direct))
	await _frames_advance("direct join")
	print("[entry] B: zone after=%s" % _zone_of(_player))
	if bool(direct.get("capacity_ok")) and str(direct.get("instance_id", "")) != "":
		_zm.destroy_instance(str(direct.get("instance_id")))
		print("[entry] B: destroyed %s" % str(direct.get("instance_id")))
		if _zone_of(_player) != "zone_village_center":
			print("[entry] WARN the body is still booked in the destroyed room (%s)" % _zone_of(_player))

	# ---- Leg C: the lobby loop ---------------------------------------------
	var stone_pos: Vector3 = gateway.global_position
	print("[entry] C: queueing %s solo" % eid)
	# The queue rides QoSService's "party" bucket, so a probe that queued in
	# leg A (and left again) can be rate-limited for a moment. Retry on a
	# named refusal rather than reporting a false failure.
	var queued: bool = false
	for attempt in range(5):
		queued = lobby.join_queue(eid, 1, ZONE, false, stone_pos)
		print("[entry] C: queue attempt %d -> %s" % [attempt, str(queued)])
		if queued:
			break
		await create_timer(1.0).timeout
	print("[entry] C: queued=%s queue_for=%s" % [str(queued), lobby.queue_for(eid)])
	if not queued:
		print("[entry] FAIL the queue refused the body")
		quit(1)
		return
	var zone_queue: Array = lobby._queues.get(ZONE, [])
	if zone_queue.size() > 0:
		zone_queue[0]["joined_at"] = Time.get_unix_time_from_system() - float(lobby.TRIAL_PATIENCE_SECONDS) - 1.0
	print("[entry] C: sweeping the aging queue (the call round 61 wedged on)")
	lobby._sweep_queue_aging()
	print("[entry] C: sweep returned; hosted=%s" % str(host.hosted_bout_ids()))

	var ids: Array = host.hosted_bout_ids()
	var room = rooms.room_by_id(str(ids[0])) if ids.size() > 0 else null
	print("[entry] C: room=%s scope=%s" % [str(room), scope.scope_of(eid) if scope != null else "?"])
	if room == null:
		print("[entry] FAIL no room was hosted")
		_fails += 1
		quit(1)
		return
	if not room.has_fighter(eid):
		print("[entry] FAIL the body was not seated")
		_fails += 1
	if scope != null and not scope.is_in_bout_scope(eid):
		print("[entry] FAIL the body did not enter the room scope")
		_fails += 1

	var started_at: int = Time.get_ticks_msec()
	var last_frames: int = Engine.get_process_frames()
	while not room.is_started() and Time.get_ticks_msec() - started_at < 12000:
		await process_frame
		if Engine.get_process_frames() - last_frames >= 180:
			last_frames = Engine.get_process_frames()
			print("[entry] C: waiting for the start (frames=%d started=%s)" % [last_frames, str(room.is_started())])
	print("[entry] C: bout started=%s frames=%d" % [str(room.is_started()), Engine.get_process_frames()])
	if not room.is_started():
		print("[entry] FAIL the bout never started")
		_fails += 1
	else:
		await _frames_advance("bout start")

	print("[entry] C: returning the body home")
	var back: Dictionary = {}
	for fid in room._fighters:
		back[str(fid)] = stone_pos
	room.bout_return_requested.emit(back)
	await _frames_advance("return home")
	print("[entry] C: scope after=%s zone=%s" % [
		scope.scope_of(eid) if scope != null else "?", _zone_of(_player)])

	print("[entry] %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)
