## test_loop_audio_cues -- the core loop has a voice, and silence is a choice.
##
## The MVP loop is: hit a body, kill it, take its loot, finish its quest, gain a
## level -- and hear that a press was refused. Before this round only two of
## those made a sound (the blow and the door), and the mix could be taken to
## zero while the service still claimed a pool player and still logged the play,
## so "muted" and "not played" were two different states.
##
## Legs:
##   1. THE REGISTRY RESOLVES. Every cue the loop names exists on disk, loads,
##      has a category row, and `LOOP_CUES` covers every loop event. A cue that
##      points at a missing file is a silent hole in the loop.
##   2. EVERY LOOP EVENT MAKES ITS CUE. Driven through the REAL bridge and the
##      real AudioService: a blow, a kill, a pickup, a closed quest, a gained
##      level and a refused press each record their own cue -- and another
##      body's event records none of the hero's.
##   3. SILENCE IS A CHOICE. Master 0 and an sfx strip at 0 record NOTHING; the
##      same call at full mix records one; the UI toggle silences the UI path
##      only. The play log is the truth about the CALL, so the mute law is
##      graded without a speaker.
##
## No sound is heard here: this box has no audio card and AudioService runs the
## dummy driver. Every claim below is about the CALL and the recorded play.
extends SceneTree

# The service is NOT preloaded: it names the `GameLog` autoload as a bare
# identifier, which a --script boot cannot resolve, and a failed preload here
# left /root/AudioService a plain Node. It is reached through the tree instead.
const BridgeScript = preload("res://ui/hud/combat_feedback_bridge.gd")
const ZONE: String = "zone_starter_plains"


class RecordingLog extends Node:
	var rows: Array[String] = []

	func add_message(text: String, _entry_type: int = 2) -> void:
		rows.append(text)

	func log_damage(target: String, amount: int, _type: String = "", attacker: String = "") -> void:
		rows.append("damage %s %d %s" % [target, amount, attacker])

	func log_critical(target: String, amount: int) -> void:
		rows.append("crit %s %d" % [target, amount])

	func log_heal(target: String, amount: int, _source: String = "") -> void:
		rows.append("heal %s %d" % [target, amount])

	func log_miss(text: String) -> void:
		rows.append("miss %s" % text)

	func log_loot(item_name: String, quantity: int = 1) -> void:
		rows.append("loot %s %d" % [item_name, quantity])

	func log_system(message: String) -> void:
		rows.append("system %s" % message)


class RecordingMinimap extends Node:
	const MARKER_LOOT: int = 9
	var markers: Dictionary = {}

	func add_marker(entity_id: String, _position: Vector3, _type: int, _label: String = "", _x: Variant = null, _y: Variant = null) -> void:
		markers[entity_id] = true

	func remove_marker(entity_id: String) -> void:
		markers.erase(entity_id)


class FakeSkill extends RefCounted:
	var skill_id := ""
	var skill_name := ""

	func _init(id: String, display: String) -> void:
		skill_id = id
		skill_name = display


var _pass: int = 0
var _fail: int = 0
var _audio: Node = null
var _bridge: Node = null
var _hero = null
var _npc = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


## How many times a cue was recorded since `from` (the index before the event).
func _plays_of(sound: String, from: int = 0) -> int:
	var n: int = 0
	var log: Array = _audio.recent_plays()
	for i in range(from, log.size()):
		if str(log[i].get("sound", "")) == sound:
			n += 1
	return n


func _log_size() -> int:
	return _audio.recent_plays().size()


func _run() -> void:
	await process_frame
	_audio = root.get_node_or_null("AudioService")
	var pm = root.get_node_or_null("PlayerManager")
	var hub = root.get_node_or_null("EventHub")
	var svc = root.get_node_or_null("SpawnService")
	var qs = root.get_node_or_null("QuestService")
	var cs = root.get_node_or_null("CombatSystem")
	if not _check(_audio != null and pm != null and hub != null and svc != null,
			"AudioService + PlayerManager + EventHub + SpawnService are up",
			"audio=%s pm=%s hub=%s svc=%s" % [str(_audio != null), str(pm != null), str(hub != null), str(svc != null)]):
		_finish()
		return
	_audio.ensure_initialized()

	# -- 1. the registry resolves ---------------------------------------------
	var loop_cues: Dictionary = _audio.LOOP_CUES
	var sounds: Dictionary = _audio.SOUNDS
	var categories: Dictionary = _audio.SOUND_CATEGORY
	_check(loop_cues.size() >= 7, "the loop cue table names every core-loop event",
		"events=%s" % str(loop_cues.keys()))
	var missing_events: Array[String] = []
	for event in ["hit", "crit", "kill", "level_up", "loot_pickup", "quest_complete", "cast_refused"]:
		if not loop_cues.has(event):
			missing_events.append(event)
	_check(missing_events.is_empty(), "all seven loop events have a cue", str(missing_events))
	var unresolved: Array[String] = []
	var unrowed: Array[String] = []
	var unloaded: Array[String] = []
	for event in loop_cues.keys():
		var cue: String = str(loop_cues[event])
		if not sounds.has(cue):
			unresolved.append("%s->%s (no SOUNDS row)" % [event, cue])
		elif not ResourceLoader.exists(str(sounds[cue])):
			unresolved.append("%s->%s (%s missing)" % [event, cue, str(sounds[cue])])
		elif load(str(sounds[cue])) == null:
			unresolved.append("%s->%s (does not load)" % [event, cue])
		if not categories.has(cue):
			unrowed.append(cue)
		if not _audio._streams.has(cue):
			unloaded.append(cue)
	_check(unresolved.is_empty(), "every loop cue resolves to a file that loads", str(unresolved))
	_check(unrowed.is_empty(), "every loop cue has a category row", str(unrowed))
	_check(unloaded.is_empty(), "every loop cue is preloaded into the service", str(unloaded))
	# The new five are the round's own debt; name them so a renamed file fails
	# here and not as a silent missing sound in the field.
	for cue in ["kill_land", "level_up", "loot_pickup", "quest_complete", "ui_refuse"]:
		_check(sounds.has(cue) and ResourceLoader.exists(str(sounds[cue])),
			"the round-72 cue exists: %s" % cue,
			str(sounds.get(cue, "(absent)")))
	# Negative control: a bogus cue refuses by name and records nothing.
	var before_bogus: int = _log_size()
	_audio.play("no_such_loop_cue")
	_audio.play_at("no_such_loop_cue", Vector3.ZERO)
	_check(_log_size() == before_bogus, "a bogus cue is refused and never recorded",
		"log %d -> %d" % [before_bogus, _log_size()])

	# -- the bridge on a HUD, the way HudLayer installs it --------------------
	var hud := CanvasLayer.new()
	hud.name = "HudLayer"
	root.add_child(hud)
	var log := RecordingLog.new()
	log.name = "CombatLog"
	hud.add_child(log)
	var map := RecordingMinimap.new()
	map.name = "Minimap"
	hud.add_child(map)
	_bridge = BridgeScript.new()
	_bridge.name = "CombatFeedbackBridge"
	hud.add_child(_bridge)
	_bridge.bind(hud)
	var cam := Camera3D.new()
	var cam_root := Node3D.new()
	root.add_child(cam_root)
	cam_root.add_child(cam)
	cam.position = Vector3(0.0, 2.0, 10.0)
	cam.look_at(Vector3(2.0, 0.0, 0.0))
	cam.current = true
	await process_frame

	_hero = svc.spawn_enemy_direct("training_dummy", Vector3(2.0, 0.0, 0.0), ZONE, 1, -1, false)
	_npc = svc.spawn_enemy_direct("training_dummy", Vector3(12.0, 0.0, 0.0), ZONE, 1, -1, false)
	if not _check(_hero != null and _npc != null, "the hero and a second body are spawned"):
		_finish()
		return
	pm.set_local_player(_hero)
	await process_frame

	# -- 2a. a blow (the cue that already existed) ----------------------------
	var mark: int = _log_size()
	_npc.take_damage(7, _hero)
	await process_frame
	_check(_plays_of("hit_land", mark) == 1, "the hero's blow makes the impact voice",
		"hit_land=%d" % _plays_of("hit_land", mark))

	# -- 2b. another body's blow is not the hero's voice ----------------------
	mark = _log_size()
	_npc.take_damage(7, _hero)
	await process_frame
	var far_mark: int = _log_size()
	# The bridge throttles impacts inside 70 ms, so a second blow in the same
	# frame cannot be the leg; the leg is that a NON-local event makes none.
	var other = svc.spawn_enemy_direct("training_dummy", Vector3(20.0, 0.0, 0.0), ZONE, 1, -1, false)
	await process_frame
	far_mark = _log_size()
	other.take_damage(7, _npc)
	await process_frame
	_check(_plays_of("hit_land", far_mark) == 0,
		"an NPC-on-NPC blow makes no hero impact voice (and no log row)",
		"hit_land=%d rows=%d" % [_plays_of("hit_land", far_mark), log.rows.size()])

	# -- 2c. a kill ----------------------------------------------------------
	# A CREDITED kill: `kill_rewarded` fires only for a kill the reward path
	# pays (KillRewards refuses a body with no reward record), and a training
	# dummy is deliberately creditless. The cue rides the same signal as the
	# "+XP, +gold" float, so the leg kills a real wolf.
	var wolf = svc.spawn_enemy_direct("wolf", Vector3(6.0, 0.0, 0.0), ZONE, 1, -1, false)
	if not _check(wolf != null, "a wolf is spawned for the credited-kill leg"):
		_finish()
		return
	await process_frame
	# The signal's own arguments are graded first: a cue that never fires is
	# either a missing voice or a handler that never ran, and the two look the
	# same from the play log alone.
	var seen: Array = []
	var listener := func(entity, killer, _rewards: Dictionary) -> void:
		seen.append({"hero_is_killer": killer == _hero, "hero_is_local": _hero == pm.get_local_player(),
			"entity_valid": is_instance_valid(entity)})
	hub.kill_rewarded.connect(listener)
	mark = _log_size()
	wolf.take_damage(99999, _hero)
	await process_frame
	await process_frame
	if hub.kill_rewarded.is_connected(listener):
		hub.kill_rewarded.disconnect(listener)
	_check(seen.size() == 1, "the hero's kill fires kill_rewarded exactly once", str(seen))
	_check(_plays_of("kill_land", mark) >= 1, "the hero's kill makes the death voice",
		"kill_land=%d log=%s" % [_plays_of("kill_land", mark), str(log.rows)])
	# An honest second law: a creditless kill (a training dummy) makes NO death
	# voice, because the reward path never reported it. Named here so a future
	# lane that wants a voice for every corpse sees the choice it is changing.
	mark = _log_size()
	_npc.take_damage(99999, _hero)
	await process_frame
	await process_frame
	_check(_plays_of("kill_land", mark) == 0,
		"a creditless kill makes no death voice (it is not a reward event)",
		"kill_land=%d" % _plays_of("kill_land", mark))

	# -- 2d. loot ------------------------------------------------------------
	mark = _log_size()
	hub.ground_loot_picked_up.emit(_hero, "loot_gate_1", [])
	await process_frame
	_check(_plays_of("loot_pickup", mark) == 1, "the hero's pickup makes the loot voice",
		"loot_pickup=%d" % _plays_of("loot_pickup", mark))
	# Negative control: another body's pickup makes none of the hero's voice.
	mark = _log_size()
	hub.ground_loot_picked_up.emit(other, "loot_gate_2", [])
	await process_frame
	_check(_plays_of("loot_pickup", mark) == 0,
		"another body's pickup makes no hero loot voice",
		"loot_pickup=%d" % _plays_of("loot_pickup", mark))

	# -- 2e. a closed quest --------------------------------------------------
	if _check(qs != null and qs.has_signal("quest_completed"), "QuestService carries quest_completed"):
		mark = _log_size()
		qs.quest_completed.emit(str(_hero.entity_id), "quest_wolves_hunt")
		await process_frame
		_check(_plays_of("quest_complete", mark) == 1, "a closed quest makes the chime",
			"quest_complete=%d" % _plays_of("quest_complete", mark))

	# -- 2f. a refused press -------------------------------------------------
	if _check(cs != null and cs.has_signal("skill_refused"), "CombatSystem carries skill_refused"):
		mark = _log_size()
		cs.skill_refused.emit(_hero, FakeSkill.new("sk_test", "Test Toss"), "mana",
			"Not enough mana (10 needed).")
		await process_frame
		_check(_plays_of("ui_refuse", mark) == 1, "a refused press makes the refusal buzz",
			"ui_refuse=%d" % _plays_of("ui_refuse", mark))
		# It is the hero's own press: another body's refusal is silent.
		mark = _log_size()
		cs.skill_refused.emit(other, FakeSkill.new("sk_test", "Test Toss"), "mana",
			"Not enough mana (10 needed).")
		await process_frame
		_check(_plays_of("ui_refuse", mark) == 0, "another body's refusal makes no hero buzz",
			"ui_refuse=%d" % _plays_of("ui_refuse", mark))

	# -- 2g. a level ---------------------------------------------------------
	mark = _log_size()
	pm.level_up.emit(2)
	await process_frame
	_check(_plays_of("level_up", mark) == 1, "a gained level makes the rise",
		"level_up=%d" % _plays_of("level_up", mark))

	# -- 3. silence is a choice ----------------------------------------------
	_audio.apply_audio_settings({"master_volume": 0.0})
	var muted: int = _log_size()
	_audio.play_world("kill_land")
	_audio.play_at("kill_land", Vector3.ZERO)
	_audio.play_ui("ui_refuse")
	_check(_log_size() == muted, "master volume 0 records NO play at all",
		"log %d -> %d" % [muted, _log_size()])
	_audio.apply_audio_settings({"master_volume": 1.0})
	var live: int = _log_size()
	_audio.play_world("kill_land")
	_check(_log_size() == live + 1, "the same call at full master records one play",
		"log %d -> %d" % [live, _log_size()])

	_audio.apply_audio_settings({"sfx_volume": 0.0})
	var sfx_muted: int = _log_size()
	_audio.play_world("hit_land")
	_audio.play_at("hit_land", Vector3.ZERO)
	_check(_log_size() == sfx_muted, "an sfx strip at 0 records no sfx play",
		"log %d -> %d" % [sfx_muted, _log_size()])
	_audio.play_ui("ui_refuse")
	_check(_log_size() == sfx_muted + 1, "the UI path still plays while sfx is silent",
		"log %d -> %d" % [sfx_muted, _log_size()])
	_audio.apply_audio_settings({"sfx_volume": 1.0})

	_audio.apply_audio_settings({"ui_sounds": false})
	var ui_off: int = _log_size()
	_audio.play_ui("ui_refuse")
	_check(_log_size() == ui_off, "ui_sounds off records no UI play",
		"log %d -> %d" % [ui_off, _log_size()])
	_audio.play_world("hit_land")
	_check(_log_size() == ui_off + 1, "ui_sounds off leaves the world cues audible",
		"log %d -> %d" % [ui_off, _log_size()])
	_audio.apply_audio_settings({"ui_sounds": true})

	# Leave the mix as the boot found it.
	_audio.apply_audio_settings({
		"master_volume": 1.0, "sfx_volume": 1.0, "ui_sounds": true,
		"music_volume": 0.8, "ambient_volume": 0.7, "enable_music": true,
	})
	_finish()


func _finish() -> void:
	print("[test_loop_audio_cues] %d passed, %d failed" % [_pass, _fail])
	if _fail > 0:
		printerr("[test_loop_audio_cues] FAILED")
	quit(0 if _fail == 0 else 1)
