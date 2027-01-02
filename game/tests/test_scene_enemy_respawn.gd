## test_scene_enemy_respawn.gd - globe-placed enemy respawn cycle, driven.
##
## Run headless through the one runner:
##
##   sh ./scripts/godot_test_runner.sh test_scene_enemy_respawn -j 1
##
## Chain exercised (planar-retirement Step 5: the globe is the open world):
##   globe boot places the wildlife roster + captures a GlobeSpawn record
##     -> kill a Wolf via the real take_damage path
##     -> EventHub.entity_died -> GlobeWorld schedules the return ON THE CLOCK
##     -> advance the clock: half the interval is not enough, the whole one is
##     -> fresh Enemy at the original spawn point, real data/level/HP,
##        registered with EntityService
##     -> second kill also respawns (record re-pointed at the new entity)
##
## This test used to sleep through real seconds and took ~84-131 s. It now owns
## the respawn clock (`take_control`) and advances it, so the waits are exact:
## half an interval proves the body is still gone, the second half proves it is
## back. The frame/wall-time leg between them proves the return came from the
## clock's line and not from frames merely passing.
##
## The globe roster has MULTIPLE wolves and every wolf's AI starts wandering
## immediately, so position matching is inherently racy. Identity is matched by
## entity-id sets instead: snapshot all wolf ids before the kill; after death
## the living set must lose exactly the target; the respawn is any living wolf
## id not in the pre-kill snapshot AND reachable through a spawn record (a
## horde wolf spawned by the weather seam has no record and must not pass as a
## respawn).
##
## Exit 0 = all hops observed.
extends SceneTree

const ENEMY_NAME := "Wolf"
const FAMILY := "enemy_wildlife"
const PATCHED_SECONDS := 2.0
## How long real time must pass, with the clock frozen, before we believe the
## body is not coming back on its own. The globe's headless frame is expensive
## (a frame costs close to a second on the test box), so this is a couple of
## frames -- and it is real time, not frames, exactly as the proof requires.
const FROZEN_WALL_MS := 1200
## How often the polling phases look. One frame is slow here; every second
## frame is still far finer than the waits it watches.
const POLL_STRIDE := 2

var _pass := 0
var _fail := 0
var _armed := false
var _finished := false
var _frames := 0

var _target: Node = null
var _target_id := ""
var _spawn_pos: Vector3 = Vector3.ZERO
var _known_ids: Dictionary = {}  # pre-kill wolf id -> true
var _phase := 0  # 1 death, 2 frozen proof + both halves, 4 whole interval, 5 second kill
var _deadline_ms := 0
var _advanced_second := false
var _globe: Node = null
var _boot = null
var _clock = null
var _frozen_from_ms := 0

var got_entity_died := false

var _t0_ms := 0
var _boot_ms := 0


func _initialize() -> void:
	_t0_ms = Time.get_ticks_msec()
	print("=== SCENE ENEMY RESPAWN TEST: booting globe scene ===")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	_globe = await _boot.boot_shipped(self)
	_boot_ms = Time.get_ticks_msec() - _t0_ms
	if _globe == null:
		print("  FAIL: could not load globe_world.tscn")
		quit(1)
		return
	current_scene = _globe
	print("    [time] globe boot %d ms" % _boot_ms)


func _process(_delta: float) -> bool:
	if _globe == null:
		return false
	_frames += 1
	if _frames == 5 and not _armed:
		_run()
	elif _armed and not _finished and _frames % POLL_STRIDE == 0:
		_tick()
	return false


func _past_deadline() -> bool:
	return Time.get_ticks_msec() > _deadline_ms


func _run() -> void:
	_armed = true

	_clock = root.get_node_or_null("RespawnClock")
	_assert(_clock != null, "the respawn clock is present (one clock for every return)")
	if _clock == null:
		_finish()
		return

	var hub := root.get_node_or_null("EventHub")
	_assert(hub != null, "autoloads present (EventHub)")
	if hub == null:
		_finish()
		return

	var wolf := _roster_wolf()
	_assert(wolf != null, "living roster wolf with a captured record found")
	if wolf == null:
		_finish()
		return

	_target = wolf
	_target_id = str(wolf.entity_id)
	_spawn_pos = Vector3.INF
	print("    wolf '%s' (%s) at %s" % [wolf.display_name, _target_id, str(wolf.global_position)])

	# Pre-kill identity snapshot + spawn-point lookup + interval patch.
	var record_found := false
	for e in get_nodes_in_group("enemies"):
		if is_instance_valid(e) and not e.is_dead and str(e.display_name) == ENEMY_NAME:
			_known_ids[str(e.entity_id)] = true
	if _globe != null and "_globe_spawns" in _globe:
		for record in _globe._globe_spawns:
			if record.entity_id == _target_id:
				record.respawn_time = PATCHED_SECONDS
				_spawn_pos = record.spawn_position
				record_found = true
				break
	_assert(record_found, "captured record exists for the wolf")
	print("    captured spawn point: %s; known wolf ids: %s" % [str(_spawn_pos), str(_known_ids.keys())])

	var interval: float = _clock.interval_for(FAMILY, PATCHED_SECONDS)
	_assert(is_equal_approx(interval, PATCHED_SECONDS),
		"the authored %.1fs interval survives the family's bounds" % PATCHED_SECONDS)

	# The test owns the clock from here: real time can no longer return the body.
	_clock.take_control()
	_assert(_clock.is_controlled(), "the test owns the clock (real time cannot advance a return)")

	hub.entity_died.connect(func(_e, _k, _m): got_entity_died = true)

	# Kill through the real damage path.
	var dealt: int = wolf.take_damage(99999, null)
	_assert(dealt > 0, "lethal damage applied")
	_phase = 1
	_deadline_ms = Time.get_ticks_msec() + 30000


func _tick() -> void:
	if _phase == 2:
		# Frames and wall time pass; the clock does not move. Nothing may come
		# back -- that is what makes "advance fired it" mean something.
		var waited_ms: int = Time.get_ticks_msec() - _frozen_from_ms
		if waited_ms < FROZEN_WALL_MS:
			return
		_assert(_find_new_enemy() == null,
			"with the clock frozen, %d ms of wall time returns nobody" % waited_ms)
		_assert(_clock.pending(FAMILY) == 1, "exactly one return is pending after the kill")
		# Half an interval: the return is still pending, and nothing spawned.
		# Both are answerable in this frame -- a fired return spawns
		# synchronously -- so the test does not wait to prove an absence.
		print("    [hop] advancing half the interval (%.1fs)" % (PATCHED_SECONDS * 0.5))
		_assert(_clock.advance(PATCHED_SECONDS * 0.5) == 0, "half the interval fires nobody")
		_assert(_find_new_enemy() == null, "half the interval is not enough")
		_assert(_clock.pending(FAMILY) == 1, "the return is still pending at half")
		var fired: int = _clock.advance(PATCHED_SECONDS * 0.5)
		_assert(fired == 1, "the second half fires exactly one return")
		_phase = 4
		_deadline_ms = Time.get_ticks_msec() + 20000
		print("    [hop] whole interval advanced; waiting for the body")
		return
	if _phase == 4:
		var fresh := _find_new_enemy()
		if fresh != null:
			print("    [hop] fresh wolf %s at %s (captured spawn: %s)" % [
				str(fresh.entity_id), str(fresh.global_position), str(_spawn_pos)])
			_verify_first(fresh)
		elif _past_deadline():
			_assert(false, "wolf respawned after the whole patched interval")
			_finish()
		return
	if _phase == 5:
		# The second death emits through the hub (deferred), so the return is
		# scheduled a frame later: wait for it to be pending before advancing.
		var fresh2 := _find_new_enemy()
		if fresh2 != null:
			_assert(true, "second kill also respawns (record re-pointed)")
			_finish()
			return
		if not _advanced_second:
			if _clock.pending(FAMILY) < 1:
				if _past_deadline():
					_assert(false, "the second death scheduled a return on the clock")
					_finish()
				return
			_advanced_second = true
			_assert(_clock.advance(PATCHED_SECONDS) == 1,
				"the second return fires on the same clock")
		elif _past_deadline():
			_assert(false, "second kill also respawned on the clock")
			_finish()
		return
	if _phase == 1:
		# The TARGET must be gone/dead (other wolves still live).
		var gone: bool = not is_instance_valid(_target) or _target.is_dead
		if got_entity_died and gone:
			_assert(_clock.pending(FAMILY) >= 1,
				"the return is scheduled on the clock, not on a private timer")
			_frozen_from_ms = Time.get_ticks_msec()
			_phase = 2
			print("    [hop] wolf died; the clock owns the return")
		elif _past_deadline():
			_assert(got_entity_died, "entity_died observed for the wolf")
			_assert(gone, "target wolf removed after death")
			_finish()


## The living wolf a captured GlobeSpawn record points at.
##
## The first living wolf in the group is NOT this: the weather-event horde
## (WeatherEventService -> SpawnService) spawns wolves through the service
## pipeline, which registers them but keeps no GlobeSpawn record, so a kill
## on one of them has no respawn contract to exercise. Picking by identity
## (record membership) is the only selection that tests the documented
## chain instead of whichever wolf happened to be first in the group.
func _record_ids() -> Dictionary:
	var by_id := {}
	if _globe == null or not ("_globe_spawns" in _globe):
		return by_id
	for record in _globe._globe_spawns:
		by_id[str(record.entity_id)] = true
	return by_id


func _roster_wolf() -> Node:
	var by_id := _record_ids()
	for e in get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.is_dead:
			continue
		if str(e.display_name) != ENEMY_NAME:
			continue
		if by_id.has(str(e.entity_id)):
			return e
	return null


## A living wolf the respawn record was re-pointed at: not in the pre-kill
## snapshot AND reachable through a record. Without the record leg, a horde
## wolf spawned after the kill would pass as "the respawn".
func _find_new_enemy() -> Node:
	var by_id := _record_ids()
	for e in get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if e.is_dead or str(e.display_name) != ENEMY_NAME:
			continue
		if _known_ids.has(str(e.entity_id)):
			continue
		if not by_id.has(str(e.entity_id)):
			continue
		return e
	return null


## Shorten a captured record's delay by entity id (used for the second
## kill). Returns false when no record matches (re-point broken).
func _patch_respawn_time(id: String, value: float) -> bool:
	if _globe == null or not ("_globe_spawns" in _globe):
		return false
	for record in _globe._globe_spawns:
		if record.entity_id == id:
			record.respawn_time = value
			return true
	return false


func _verify_first(fresh: Node) -> void:
	_phase = 0
	_assert(got_entity_died, "entity_died fired for the wolf")
	# Soft diagnostic: expected at the captured spawn point, but wander
	# can move the fresh mob before the next poll, so never assert this.
	if _spawn_pos != Vector3.INF \
			and fresh.global_position.distance_to(_spawn_pos) > 5.0:
		print("    INFO: fresh wolf already wandered (%.1fm from spawn point)" % fresh.global_position.distance_to(_spawn_pos))
	_assert(fresh.health_component != null
			and fresh.health_component.current_health == fresh.health_component.max_health,
			"fresh wolf has full health")
	_assert("attach_ai" in fresh, "fresh wolf has AI surface")

	var es := root.get_node_or_null("EntityService")
	var registered: bool = es != null and es.get_entity(str(fresh.entity_id)) != null
	_assert(registered, "fresh wolf registered with EntityService")

	# Second kill: the record must have been re-pointed.
	_target = fresh
	_target_id = str(fresh.entity_id)
	_known_ids[str(fresh.entity_id)] = true  # it's known now; next fresh wins
	if not _patch_respawn_time(_target_id, PATCHED_SECONDS):
		# Record not re-pointed: the second kill would not respawn.
		_assert(false, "record re-pointed at the new entity")
		_finish()
		return
	fresh.take_damage(99999, null)
	_phase = 5
	_advanced_second = false
	_deadline_ms = Time.get_ticks_msec() + 20000


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _clock != null and _clock.is_controlled():
		_clock.release()
	print("    [time] total %d ms (globe boot %d ms)" % [Time.get_ticks_msec() - _t0_ms, _boot_ms])
	print("SceneEnemyRespawn: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
