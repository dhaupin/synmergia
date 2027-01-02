## slice_harness.gd - the shared body of the vertical-slice tests.
##
## WHY A BASE SCRIPT: the slice was one 1288-line SceneTree that had grown to 99 s
## and three 3D beats, and `WATCHDOG_S` had already been raised once as a stall
## guard. Splitting it keeps each file's stall guard meaningful, and the harness is
## what stops the split from duplicating the boot, the service handles, the signal
## bookkeeping and thirteen helpers.
##
## WHAT IT OWNS: the globe boot, the game-OS service handles, the signal counters
## the beats read, the watchdog, and every helper the beats call. A slice
## implements `title()`, `watchdog_seconds()` and `stages()` and nothing else:
##   - `play_vertical_slice.gd` grades the quest/economy/instance loop.
##   - `play_world_loop.gd` grades the body: dress and move.
##   - `play_dungeon_run.gd` grades two dungeon runs through the lobby door.
##
## WHY A SCENETREE: the runner invokes a slice with `--script`, so the file must
## be a SceneTree. The watchdog is armed in `_initialize` because a Timer created
## there is not in the tree yet (`start()` fails with "not inside the scene
## tree"), which is how a stalled beat once went unnoticed until an external
## timeout killed the run.
extends SceneTree

## The starter quest every slice's signal bookkeeping is keyed to. It lives here
## because the harness's own listeners filter on it; a slice reads the same const.
const QUEST_ID := "quest_wolves_hunt"

var _fails: Array = []
var _passes := 0
var _beat := "boot"
## A slice's `stages()` may call `_finish()` itself (an early return after a
## beat that could not be staged), and `_run()` calls it again afterwards.
## Without this latch the verdict printed TWICE -- "=== VERTICAL SLICE: 19/19
## beats passed ===" on two consecutive lines, which reads like two runs.
var _finished := false

var _globe: Node = null
var _player: Node = null
var _qs = null
var _ss = null
var _zm = null
var _hub = null
var _ds = null
var _es = null

## Signal bookkeeping the loop reads. Shared by every slice: a slice that does
## not read a counter pays nothing for it.
var _completed := [0]
var _kill_events := [0]
var _kill_credited := [0]
var _progress_events := [0]
var _rewarded: Array = []
var _level_ups := [0]
var _watchdog_fired := [false]

var _vs = null
var _ws = null
var _rs = null
var _ivs = null
var _df = null
var _tm = null
var _emote_svc = null
var _emote_started := [0]
var _gateway_refusals: Array = []
var _respawn_inits: Array = []
var _respawn_done: Array = []
var _boss_rewards: Array = []


func _initialize() -> void:
	var wd := Timer.new()
	wd.wait_time = watchdog_seconds()
	wd.one_shot = true
	# autostart, because a Timer created in _initialize is not in the tree yet.
	wd.autostart = true
	wd.timeout.connect(func() -> void:
		if not _watchdog_fired[0]:
			_watchdog_fired[0] = true
			print("FAIL: watchdog -- the slice stalled in beat '%s'" % _beat)
			quit(1))
	root.add_child(wd)
	_run.call_deferred()


## The verdict prefix; a slice overrides it so CI logs name the slice.
func title() -> String:
	return "PLAYTHROUGH"


## A STALL GUARD, not a performance target. Each slice states its own, justified
## by its own measured wall time (physics frames take 50-100 ms on a box running
## several lanes at once).
func watchdog_seconds() -> float:
	return 180.0


## The slice itself. Overridden by every runner.
func stages() -> void:
	pass


func _run() -> void:
	print("=== %s: one loop, start to save file ===" % title())
	await boot_world()
	if _globe == null or _player == null:
		_finish()
		return
	await stages()
	_finish()


## Boot the globe and resolve the service handles the beats drive. Leaves
## `_globe`/`_player` null when the world cannot be graded, so a slice never runs
## its beats against a half-built world. A boot failure is recorded as a failure
## (there is no `_check` label for it: the label set belongs to the slices).
func boot_world() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	# A play slice exercises the LOOP on the small shell (a slice is a speed
	# fixture, not a content-seat law); a content test calls boot_shipped.
	_globe = await boot.boot(self, boot.HERO_STAGE_M, "")
	if _globe == null:
		_fails.append("boot -- globe_world.tscn would not load")
		print("FAIL: boot -- globe_world.tscn would not load")
		return
	current_scene = _globe
	await process_frame

	_qs = root.get_node_or_null("QuestService")
	_ss = root.get_node_or_null("SpawnService")
	_zm = root.get_node_or_null("ZoneManager")
	_hub = root.get_node_or_null("EventHub")
	_ds = root.get_node_or_null("DataService")
	_es = root.get_node_or_null("EntityService")
	_ws = root.get_node_or_null("WorldService")
	_rs = root.get_node_or_null("RespawnService")
	_ivs = root.get_node_or_null("InventoryService")
	_df = root.get_node_or_null("DeathFeatures")
	_tm = root.get_node_or_null("TargetingManager")
	_vs = load("res://core/services/vendor_service.gd").singleton()
	_player = _globe.get("player")
	if _qs == null or _ss == null or _zm == null or _hub == null or _ds == null:
		_fails.append("boot -- core services missing")
		print("FAIL: boot -- core services missing (qs=%s ss=%s zm=%s hub=%s ds=%s)" % [
			str(_qs), str(_ss), str(_zm), str(_hub), str(_ds)])
		return
	if _player == null or not is_instance_valid(_player):
		_fails.append("boot -- no hero in the scene")
		print("FAIL: boot -- no hero in the scene")
		return

	_hub.kill_rewarded.connect(func(_e, _k, r) -> void:
		_kill_events[0] += 1
		if str(r.get("player_id", "")) != "":
			_kill_credited[0] += 1)
	_qs.quest_updated.connect(func(_pid: String, qid: String, _oid: String, _cur: int) -> void:
		if qid == QUEST_ID:
			_progress_events[0] += 1)
	_qs.quest_completed.connect(func(_pid: String, qid: String) -> void:
		if qid == QUEST_ID:
			_completed[0] += 1)
	_qs.quest_rewarded.connect(func(_pid: String, qid: String, rewards: Dictionary) -> void:
		if qid == QUEST_ID:
			_rewarded.append(rewards))
	if "leveled_up" in _player:
		_player.leveled_up.connect(func(_lvl: int) -> void: _level_ups[0] += 1)
	if _ws != null and _ws.has_signal("gateway_refused"):
		_ws.gateway_refused.connect(func(gid: String, _e, reason: String) -> void:
			_gateway_refusals.append({"gateway_id": gid, "reason": reason}))
	if _rs != null and _rs.has_signal("respawn_initiated"):
		_rs.respawn_initiated.connect(func(_p, mode, data: Dictionary) -> void:
			_respawn_inits.append({"mode": mode, "data": data}))
		_rs.respawn_completed.connect(func(_p, pos: Vector3) -> void:
			_respawn_done.append(pos))


## --------------------------------------------------------------- receipts

func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails.append(label)
		print("FAIL: %s -- %s" % [label, detail])


func _enter(name: String) -> void:
	_beat = name
	print("--- beat: %s (t=%d ms)" % [name, Time.get_ticks_msec()])


## The emote service is a STATIC singleton: it outlives this SceneTree, so a
## connection made from here must be dropped before quitting (a lambda left
## connected to a dead scene aborted the engine in cleanup).
func _on_emote_started(_pid: String, _id: String, _clip: String) -> void:
	_emote_started[0] += 1


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _emote_svc != null and _emote_svc.emote_started.is_connected(_on_emote_started):
		_emote_svc.emote_started.disconnect(_on_emote_started)
	print("")
	# A run that asserted nothing has not passed. The runner applies the same
	# rule from scripts/vacuous_check.sh; this guard is the in-process half.
	if _passes == 0 and _fails.is_empty():
		print("VACUOUS: %s ran zero checks" % title())
		quit(2)
		return
	if _fails.is_empty():
		print("=== %s: %d/%d beats passed ===" % [title(), _passes, _passes])
		quit(0)
	else:
		print("=== %s: %d passed, %d failed: %s ===" % [
			title(), _passes, _fails.size(), str(_fails)])
		quit(1)


## --------------------------------------------------------------- helpers

## Wait (bounded) until the spawned body is registered with EntityService, so the
## kill has a credit to resolve. Returns whether it got there.
func _wait_registered(mob) -> bool:
	var deadline := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < deadline:
		if mob == null or not is_instance_valid(mob):
			return false
		if _es == null or not ("entity_id" in mob):
			return true
		if _es.get_entity(str(mob.entity_id)) != null:
			return true
		await process_frame
	return false


## The hero's horizontal speed (the number the clip bands are read from).
func _hspd() -> float:
	if not ("velocity" in _player):
		return 0.0
	var v: Vector3 = _player.velocity
	return Vector3(v.x, 0.0, v.z).length()


## The clip name the live body is playing right now (re-resolved every read: a
## respawn remounts the body and frees the old player).
func _body_clip() -> String:
	var a: AnimationPlayer = PlayerBodyModel.find_animation_player(_player)
	return str(a.current_animation) if a != null and is_instance_valid(a) else ""


## The hero's animator (re-read for the same reason).
func _rig():
	return _player.get("rig_animator") if "rig_animator" in _player else null


## A body's health through whichever surface it exposes: the player mirrors
## `current_health`, an Enemy carries the same field.
func _body_health(body) -> int:
	if body == null or not is_instance_valid(body):
		return 0
	if "current_health" in body:
		return int(body.current_health)
	var hc = body.get("health_component")
	if hc != null and "current_health" in hc:
		return int(hc.current_health)
	return 0


## The journal's detail column, as a player reads it: every Label and
## RichTextLabel under the column, flattened. (RichTextLabel keeps its BBCode in
## `.text`, so the assertion matches the sentence inside the tags.)
func _detail_text(node: Node) -> String:
	var out := ""
	if node == null:
		return out
	for child in node.get_children():
		if child is Label:
			out += str(child.text) + " | "
		elif child is RichTextLabel:
			out += str(child.text) + " | "
		elif child.get_child_count() > 0:
			out += _detail_text(child)
	return out


## Spawn one enemy next to the hero, wait for its registration, kill it, and
## report whether the body actually died.
func _kill_one(enemy_id: String, zone_id: String) -> Dictionary:
	if enemy_id == "":
		return {"ok": false, "reason": "no enemy id"}
	var spot: Vector3 = _player.global_position + Vector3(1.5, 0.0, 0.0)
	var mob = _ss.spawn_enemy_direct(enemy_id, spot, zone_id, 0, -1, false)
	if mob == null or not is_instance_valid(mob):
		return {"ok": false, "reason": "spawn returned no body"}
	await _wait_registered(mob)
	# A body that is ALREADY DEAD (or already gone) satisfies "it is not alive"
	# without ever running the death chain, so a beat that only asks that one
	# question cannot tell a kill from a cleanup. Report the health the body
	# held before the blow, so the caller can tell the two apart.
	var hp_before: int = _body_health(mob) if is_instance_valid(mob) else 0
	var killed_by_us: bool = is_instance_valid(mob) and mob.is_alive()
	if killed_by_us:
		mob.take_damage(999999, _player)
	await _wait(0.05)
	return {"ok": (not is_instance_valid(mob)) or (not mob.is_alive()),
		"hp_before": hp_before, "killed_by_us": killed_by_us}


## Create a dungeon room, working around the instance rate limit (a burst of
## creates is throttled by QoS, which is a refusal, not a failure of the room).
func _create_room(owner_id: String) -> String:
	var tries := 0
	while tries < 3:
		var room := str(_zm.create_instance("zone_dungeon_forest_depths", owner_id))
		if room != "":
			await _wait(0.3)
			return room
		tries += 1
		await _wait(1.0)
	return ""


## Join a dungeon room through the LOBBY door -- the player's own door, not a
## teleport. The instanced-zone registry is settled first: a boot that never
## opened a room can hold a registry older than ZoneManager's zone load, and the
## lobby then answers "(open) is not a dungeon" (measured). A burst of creates is
## rate-limited by QoS, so a refusal is retried rather than read as a failure.
## The room's own roster is the seating truth; where the body stands is the
## seamless detector's call.
func _join_lobby(zone_id: String) -> Dictionary:
	var svc = root.get_node_or_null("InstanceService")
	if svc != null and svc.has_method("refresh_registry"):
		svc.refresh_registry()
	var kind := str(svc.zone_kind(zone_id)) if svc != null else ""
	var party: Array[String] = []
	var join: Dictionary = {}
	var tries := 0
	while tries < 4 and str(join.get("instance_id", "")) == "":
		join = svc.join_dungeon(_player, zone_id, party) if svc != null else {}
		if str(join.get("instance_id", "")) == "":
			tries += 1
			await _wait(_join_retry_wait())
	var room := str(join.get("instance_id", ""))
	if room == "" and svc != null:
		room = str(svc.live_instance_id(zone_id))
	var roster: Array = (_zm.get_instance(room).get("players", []) as Array) if room != "" else []
	var seated := false
	for member in roster:
		var mid := str(member.entity_id) if member != null and "entity_id" in member else str(member)
		if mid == str(_player.entity_id):
			seated = true
	return {"room": room, "join": join, "tries": tries, "seated": seated,
		"roster": roster, "kind": kind}


## How long to wait before knocking on the instance door again. Instance
## creation is 0.05/s per owner (20 s a token), so a room joined seconds
## after another is refused -- and four 1 s retries can never reach it
## (measured: the vault beat read tries=4, room='', and the resolve beat
## failed whenever it had to mint a room inside the window). Ask the
## limiter for its remaining window and spend it; a refusal that is NOT
## the limiter answers zero and keeps the short retry, so a closed door
## still fails fast.
func _join_retry_wait() -> float:
	var pid := str(_player.entity_id) if _player != null and "entity_id" in _player else ""
	var qos = root.get_node_or_null("QoSService")
	if qos == null or not qos.has_method("seconds_until_allowed"):
		return 1.0
	return maxf(1.0, float(qos.seconds_until_allowed(pid, "instance")) + 0.5)


## Earn a zone's written level gate through the real XP door, and answer the
## gate. The gate is the ZONE RECORD's own field (not a literal here), because
## the lobby refuses on it: a slice that boots a level-1 hero has to earn the
## room. Returns the authored requirement so a beat can print it.
func _level_to_gate(zone_id: String) -> int:
	var rec = _ds.get_zone(zone_id) if _ds != null and _ds.has_method("get_zone") else null
	var gate := int(rec.level_requirement) if rec != null else 1
	var guard := 0
	while int(_player.level) < gate and guard < 60:
		_player.add_experience(int(_player.experience_to_next_level))
		await _wait(0.02)
		guard += 1
	return gate


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## The bag's own slot walk (InventoryComponent has no find-by-id door: a has_item
## helper does not exist, and get_all_items() skips gaps so its index drifts from
## the slot every sale needs).
func _find_slot(bag, item_id: String) -> int:
	if bag == null:
		return -1
	for i in range(bag.get_total_slots()):
		var it = bag.get_item(i)
		if it != null and str(it.id) == item_id:
			return i
	return -1


## The purse may be a mounted wallet (the one-purse law) or the body's own
## mirror; read whichever owns the value so a reward delta is measured where
## gold actually lands.
func _gold() -> int:
	if "inventory_component" in _player:
		var comp = _player.get("inventory_component")
		if comp != null and is_instance_valid(comp) and comp.has_method("get_gold"):
			return int(comp.get_gold())
	if "gold" in _player:
		return int(_player.gold)
	return 0
