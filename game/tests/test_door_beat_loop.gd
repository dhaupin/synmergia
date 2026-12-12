extends SceneTree

## test_door_beat_loop.gd -- the first dungeon beat, measured on a real door.
##
## The beat is: a sealed Ancient Door REFUSES with words that say where the
## truth lives, the earned day OPENS it, the Chronicle records its chapters
## ONCE, the way is then PASSABLE, and a second press pays nothing.
##
## Round 74 found the collider defect this gate pins: `_play_open_animation`
## sank the slab 2.4 m but the StaticBody3D never moved, so an OPEN door
## still blocked the player. A door that says "the way is open" and then
## stops the body is a lie, so the open/re-seal law now owns the collider.
##
## Two doors, so both open paths are real:
##   A -- the PRESS law (`try_interact`), with its own `_process` off, so a
##        frame poll cannot open it before the press does.
##   B -- the POLL law (`_refresh_state`), which opens at the day flip
##        without any press (that is how a door opens for everyone at dawn).
##   C -- a NEGATIVE control: a door that tracks a day nobody earned stays
##        sealed and blocked.
##
## Run: godot --headless --path . --script res://tests/test_door_beat_loop.gd
## Exit 0 = the beat holds; a failed leg prints [FAIL] and exits 1.

## Loaded at RUN time, not preloaded: the door script names autoloads
## (`SignService`), and a `--script` run has not registered them at preload.
var _door_script: GDScript = null

var _pass: int = 0
var _fail: int = 0
var _svc = null
var _acts = null
var _day: int = -1
var _door_a: Node3D = null
var _door_b: Node3D = null
var _door_c: Node3D = null
var _opened_a: Array = []
var _opened_b: Array = []
var _opened_c: Array = []
var _failed_a: Array = []


func _initialize() -> void:
	await process_frame
	var ds = root.get_node_or_null("DataService")
	_svc = root.get_node_or_null("SignService")
	_acts = root.get_node_or_null("ActsService")
	if ds == null or _svc == null or _acts == null:
		push_error("FAIL: DataService/SignService/ActsService autoload missing")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()
	if _svc.has_method("ensure_initialized"):
		_svc.ensure_initialized()
	_acts.ensure_initialized()
	_acts._scan_doors()

	# ONE instant for the whole run: the door resolves its day from the wall
	# clock, the service stamps reveals at ITS now. Two reads can cross
	# midnight UTC and reveal the wrong day (the probe_ancient_loop lesson).
	var at := float(Time.get_unix_time_from_system())
	_svc.set_clock_override(at)
	var now_day: int = int(_svc.day_index_for(at))
	_day = now_day

	_door_a = _make_door("BeatDoorPress", 1)
	_door_b = _make_door("BeatDoorPoll", 1)
	_door_c = _make_door("BeatDoorControl", 45)
	# A: the press is the only door opener, so a frame poll never steals it.
	_door_a.set_process(false)
	await process_frame
	await process_frame

	# A door tracks TOMORROW by default; clear that day's unlock so EVERY
	# run starts sealed (an earlier run may have forced it).
	for d in [_door_a, _door_b, _door_c]:
		_svc._unlocked_days.erase(int(_svc.day_index_for(at)) + int(d.for_day_offset))

	_door_a.door_opened.connect(func(day_index: int) -> void: _opened_a.append(day_index))
	_door_a.interact_failed.connect(func(reason: String) -> void: _failed_a.append(reason))
	_door_b.door_opened.connect(func(day_index: int) -> void: _opened_b.append(day_index))
	_door_c.door_opened.connect(func(day_index: int) -> void: _opened_c.append(day_index))

	var day_a: int = int(_svc.day_index_for(at)) + int(_door_a.for_day_offset)
	_check(not _svc.is_ancient_unlocked(day_a), "precondition: the door's day is not earned", str(day_a))

	# --- 1. Sealed: refusal with words, no leak, blocked way -------------
	_check(String(_door_a.get_interaction_prompt()).contains("Read"),
		"a sealed door asks to be read", str(_door_a.get_interaction_prompt()))
	var sealed: Dictionary = _door_a.try_interact(null)
	_check(not bool(sealed.get("ok", true)) and String(sealed.get("reason", "")) == "sealed",
		"a sealed door refuses by name", str(sealed))
	var sealed_msg := String(sealed.get("message", ""))
	_check(sealed_msg.contains("of 4 glyphs"), "the refusal says where the truth lives", sealed_msg)
	var today_code := String(_svc.get_ancient_code(day_a - 1))
	_check(today_code == "" or not sealed_msg.contains(today_code),
		"the refusal never leaks the code it wants", sealed_msg)
	_check(_failed_a.size() == 1 and String(_failed_a[0]) == "sealed",
		"the refusal is heard by the world (interact_failed)", str(_failed_a))
	_check(_way_shape(_door_a) != null, "a door carries a way-shape to block with")
	_check(_way_blocked(_door_a), "a sealed door blocks the body")
	_check(_opened_a.is_empty(), "a sealed door opens nothing", str(_opened_a))

	# --- 2. The earned day opens it, once --------------------------------
	var before := _recorded_total()
	_svc._unlocked_days[day_a] = true
	var opened: Dictionary = _door_a.try_interact(null)
	_check(bool(opened.get("ok", false)) and String(opened.get("reason", "")) == "opened",
		"the earned day opens the door on a press", str(opened))
	_check(_opened_a.size() == 1 and int(_opened_a[0]) == day_a,
		"door_opened fires exactly once, for its day", str(_opened_a))
	_check(not _way_blocked(_door_a), "an open door lets the body through")
	_check(String(_door_a.get_interaction_prompt()).contains("open"),
		"the open prompt says the way is open", String(_door_a.get_interaction_prompt()))
	var after := _recorded_total()
	_check(after > before, "the open records Chronicle chapters", "%d -> %d" % [before, after])

	# The payoff record: one world delta, named by the door, for its day.
	var proj = root.get_node_or_null("WorldStateProjection")
	if proj != null and proj.has_method("world_state"):
		var delta: Dictionary = proj.world_state().get_world_state("main", "gates/%s" % str(_door_a.name))
		var payload: Dictionary = delta.get("payload", {}) if delta.get("payload", {}) is Dictionary else {}
		_check(int(payload.get("opened_for_day", -1)) == day_a and str(delta.get("actor", "")) == str(_door_a.name),
			"the open writes one world delta with provenance", str(delta))
	else:
		_check(false, "WorldStateProjection is missing, so the beat has no record", "")

	# --- 3. A second press pays nothing ---------------------------------
	var ledger_before: Dictionary = _acts._recorded.duplicate(true)
	var again: Dictionary = _door_a.try_interact(null)
	_check(bool(again.get("ok", false)) and String(again.get("reason", "")) == "already_open",
		"a second press answers already open", str(again))
	_check(_opened_a.size() == 1, "a second press opens nothing again", str(_opened_a))
	_check(_acts._recorded == ledger_before,
		"a second press records no chapter twice", "%d -> %d" % [before, _recorded_total()])

	# --- 4. The poll law: a door opens for everyone at the day flip ------
	_check(_opened_b.is_empty(), "the poll door starts closed", str(_opened_b))
	for w in _svc.WINDOWS_PER_DAY:
		_svc.force_reveal_window(now_day, w)
	var deadline: int = Time.get_ticks_msec() + 3000
	while _opened_b.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(_opened_b.size() == 1, "the earned day opens the world's door without a press", str(_opened_b))
	await process_frame
	_check(not _way_blocked(_door_b), "the polled-open door lets the body through")

	# --- 5. Dawn re-seal: the way closes and blocks again ---------------
	var day_b: int = int(_svc.day_index_for(at)) + int(_door_b.for_day_offset)
	_svc._unlocked_days.erase(day_b)
	_door_b._refresh_state()
	_check(not bool(_door_b._is_open), "the door re-seals when its day is unearned", str(_door_b._is_open))
	_check(_way_blocked(_door_b), "a re-sealed door blocks the body again")
	if proj != null and proj.has_method("world_state"):
		var cleared: Dictionary = proj.world_state().get_world_state("main", "gates/%s" % str(_door_b.name))
		var cpl: Dictionary = cleared.get("payload", {}) if cleared.get("payload", {}) is Dictionary else {}
		_check(bool(cpl.get("cleared", false)), "the re-seal erases its world delta", str(cleared))

	# --- 6. Negative control: an unearned day never opens ---------------
	_check(not bool(_door_c._is_open), "a control door on an unearned day stays sealed")
	_check(_way_blocked(_door_c), "the control door still blocks")
	var c_refusal: Dictionary = _door_c.try_interact(null)
	_check(not bool(c_refusal.get("ok", true)) and String(c_refusal.get("reason", "")) == "sealed",
		"the control door refuses by name", str(c_refusal))
	_check(_opened_c.is_empty(), "the control door opens nothing", str(_opened_c))

	# --- 7. Every shipped act is a record a door can advance ------------
	var bad_acts: Array = []
	for act_id in _acts.get_acts().keys():
		var act = _acts.get_act(act_id)
		if act == null or String(act.display_name) == "" or not ("chapters" in act) or act.chapters.is_empty():
			bad_acts.append(str(act_id))
	_check(bad_acts.is_empty(), "every shipped act record resolves with chapters", str(bad_acts))

	_finish()


## A door in the tree, with a real body, and its opening signals listened to.
func _make_door(node_name: String, offset: int) -> Node3D:
	if _door_script == null:
		_door_script = load("res://entities/ancient_door.gd") as GDScript
	var door: Node3D = _door_script.new()
	door.name = node_name
	door.for_day_offset = offset
	root.add_child(door)
	return door


## The door's own way-shape. The built collider is a CollisionShape3D
## created WITHOUT a name, so it is found by CLASS under the StaticBody3D,
## never by node name.
func _way_shape(door: Node3D) -> CollisionShape3D:
	var body := door.find_child("StaticBody3D", true, false) as StaticBody3D
	if body != null:
		for c in body.get_children():
			if c is CollisionShape3D:
				return c
	for c in door.get_children():
		if c is CollisionShape3D:
			return c
	return null


## The sealed law, read off the body: a door with no collider cannot block,
## so a missing one is a FAIL (reported by its own leg below).
func _way_blocked(door: Node3D) -> bool:
	var shape := _way_shape(door)
	if shape == null:
		return false
	return not shape.disabled


func _recorded_total() -> int:
	var n := 0
	for rid in _acts._recorded.keys():
		n += (_acts._recorded[rid] as Dictionary).size()
	return n


func _finish() -> void:
	for d in [_door_a, _door_b, _door_c]:
		if d != null and is_instance_valid(d):
			d.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  [PASS] %s" % what)
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])
