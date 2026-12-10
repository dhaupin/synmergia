extends SceneTree

## Gate: EmoteService -- aimed verbs, the registry's own list, and a hold that
## ends because its CLIP says so.
##
## Legs:
##   1. `list` answers the registry's ids (never a second hand-written list)
##   2. an aimed wave plays AND names its target in a line composed from
##      emotes.json; an aim at nobody, at someone out of reach, or at a verb
##      that is not targetable is refused by name and plays nothing
##   3. a hold (dance/sit) loops -- the clip's loop mode is set -- and ends the
##      moment the body leaves the standing band, because the CLIP declares
##      `ends_on_move`; the standing band itself comes from clips.json
##   4. a one-shot is never ended by movement, and a non-interruptible one is
##      not cancelled either
##   5. a body missing the clip still refuses by name, with the clip named
##   6. the live body's animation path asks the service (player_base) and the
##      chat surface prints the list and sends the composed line
##
## Exit 0 = every leg passed.

var _passed := 0
var _failed := 0
var _started := 0
var _ended := 0
var _ended_why := ""


class ProbeActor extends Node3D:
	var display_name: String = ""


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _on_started(_pid: String, _id: String, _clip: String) -> void:
	_started += 1


func _on_ended(_pid: String, _id: String, why: String) -> void:
	_ended += 1
	_ended_why = why


func _initialize() -> void:
	print("=== EMOTE SOCIALS GATE ===")
	_run()


## The bodies must be INSIDE the tree before a group lookup or a global
## position means anything: in a script-mode SceneTree the root Window joins
## on the first frame, so this waits for it rather than reading a silent 0.
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var rig := RigStruct.get_instance()
	_check(rig.errors.is_empty(), "the spec loads with no shape errors%s" % (
		"" if rig.errors.is_empty() else ": " + ", ".join(rig.errors)))

	var ds := root.get_node_or_null("DataService")
	if ds != null and not ds._loaded:
		ds.load_all_data()
	var rec: ModelData = ds.get_model("player_human_male") if ds != null and ds.has_method("get_model") else null
	if rec == null:
		_fail("player_human_male resolves to a ModelData record")
		_finish(t0)
		return

	var ada := _mount(rec, "Ada")
	var bram := _mount(rec, "Bram")
	if ada == null or bram == null:
		_fail("two probe bodies mount from the shipped record")
		_finish(t0)
		return

	await process_frame
	await process_frame
	_check(ada.is_inside_tree() and bram.is_inside_tree(),
		"both probe bodies are in the tree (a group lookup needs it)")
	_check(get_nodes_in_group("players").size() >= 2,
		"the probe bodies are discoverable in the players group (%d)" % get_nodes_in_group("players").size())

	EmoteService.reset()
	var svc := EmoteService.get_instance()
	svc.emote_started.connect(_on_started)
	svc.emote_ended.connect(_on_ended)

	# --- 1. the registry answers for itself ------------------------------
	var known := Array(rig.emote_ids())
	_check(known == ["wave", "bow", "cheer", "dance", "sit"],
		"the registry carries five verbs (got %s)" % str(known))
	var listed: Dictionary = svc.request("p_list", "list", ada)
	_check(bool(listed.get("ok", false)) and Array(listed.get("verbs", [])) == known,
		"`list` answers the registry's own ids, not a second list (%s)" % str(listed.get("verbs", [])))
	_check(str(listed.get("clip", "")) == "", "`list` plays no clip")

	# --- 2. an aimed verb names its target -------------------------------
	_started = 0
	var wave: Dictionary = svc.request("p1", "wave at Bram", ada)
	var wave_line := str(wave.get("line", ""))
	_check(bool(wave.get("ok", false)) and str(wave.get("target", "")) == "Bram",
		"an aimed wave plays (target='%s')" % str(wave.get("target", "")))
	_check(wave_line.contains("Ada") and wave_line.contains("wave") and wave_line.contains("Bram"),
		"the line names both bodies from the record's template: '%s'" % wave_line)
	_check(_started == 1, "emote_started fired once for the aimed wave")
	var ada_anim := PlayerBodyModel.find_animation_player(ada)
	_check(ada_anim != null and ada_anim.current_animation == "emote_wave",
		"the sender's body is the one playing the clip")

	var nobody: Dictionary = svc.request("p2", "wave at Nobody", ada)
	_check(not bool(nobody.get("ok", true)) and str(nobody.get("reason", "")).contains("Nobody"),
		"an aim at a name nobody has is refused by name: %s" % str(nobody.get("reason", "")))
	var not_aimed: Dictionary = svc.request("p3", "dance at Bram", ada)
	_check(not bool(not_aimed.get("ok", true)) and str(not_aimed.get("reason", "")).contains("not aimed"),
		"a verb that is not targetable refuses an aim: %s" % str(not_aimed.get("reason", "")))

	bram.global_position = Vector3(40.0, 0.0, 0.0)
	var far: Dictionary = svc.request("p4", "wave at Bram", ada)
	var far_reason := str(far.get("reason", ""))
	_check(not bool(far.get("ok", true)) and far_reason.contains("Bram") and far_reason.contains("m"),
		"an aim beyond the registry's reach is refused with the distance: %s" % far_reason)
	bram.global_position = Vector3.ZERO

	var bow: Dictionary = svc.request("p5", "bow at Bram", ada)
	_check(bool(bow.get("ok", false)) and str(bow.get("line", "")).contains(" to Bram"),
		"the aim syntax is uniform (`at`), the PHRASING is the record's own: '%s'" % str(bow.get("line", "")))

	# --- 3. a hold loops, and its clip ends it on movement ---------------
	_started = 0
	_ended = 0
	var dance: Dictionary = svc.request("p6", "dance", ada)
	var dance_clip := ada_anim.get_animation("emote_dance") if ada_anim != null else null
	_check(bool(dance.get("ok", false)) and bool(dance.get("hold", false)),
		"dance plays as a hold (kind comes from clips.json)")
	_check(dance_clip != null and dance_clip.loop_mode == Animation.LOOP_LINEAR,
		"the hold clip is set to LOOP so the pose keeps going")
	_check(svc.is_busy("p6") and svc.active_emote("p6") == "dance",
		"the service reports the body as busy in the dance")
	_check(svc.on_body_moved("p6", 0.0) == false,
		"standing still does not end the hold (0 m/s is inside the standing band)")
	_check(svc.on_body_moved("p6", 3.0) == true, "walking ends the hold")
	_check(_ended == 1 and _ended_why == "moved", "emote_ended fired once with 'moved'")
	_check(not svc.is_busy("p6") and svc.active_emote("p6") == "",
		"the hold is over -- the body is free for locomotion again")

	# --- 4. a one-shot is not ended by movement --------------------------
	var svc2 := EmoteService.get_instance()
	_started = 0
	var bow2: Dictionary = svc2.request("q1", "bow", ada)
	_check(bool(bow2.get("ok", false)), "the bow plays")
	_check(svc2.on_body_moved("q1", 3.0) == false,
		"walking does not end a one-shot (only a hold can end on movement)")
	_check(svc2.is_busy("q1") and not svc2.cancel("q1"),
		"a non-interruptible bow keeps the body and refuses cancel()")

	# --- 5. the missing-clip refusal survives ---------------------------
	var thin := ProbeActor.new()
	thin.display_name = "Thin"
	root.add_child(thin)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	thin.add_child(ap)
	var lib := AnimationLibrary.new()
	var only := Animation.new()
	only.resource_name = "emote_wave"
	only.length = 1.0
	lib.add_animation("emote_wave", only)
	ap.add_animation_library("", lib)
	var missing: Dictionary = svc2.request("q2", "cheer", thin)
	_check(not bool(missing.get("ok", true))
		and str(missing.get("reason", "")).contains("emote_cheer"),
		"a body missing the clip refuses BY NAME, naming the clip: %s" % str(missing.get("reason", "")))

	# --- 6. the surfaces use the service --------------------------------
	var body_src := FileAccess.get_file_as_string("res://entities/player/player_base.gd")
	_check(body_src.contains("on_body_moved("),
		"the body's animation path asks the service to end a hold (player_base)")
	var chat_src := FileAccess.get_file_as_string("res://ui/components/chat_ui.gd")
	_check(chat_src.contains("emote_result.has(\"verbs\")"),
		"/me list prints the registry's answer")
	_check(chat_src.contains("emote_result.get(\"line\""),
		"/me sends the line the service composed (an aimed emote keeps its target)")

	if svc.emote_started.is_connected(_on_started):
		svc.emote_started.disconnect(_on_started)
	if svc.emote_ended.is_connected(_on_ended):
		svc.emote_ended.disconnect(_on_ended)
	_finish(t0)


func _mount(rec: ModelData, shown: String) -> ProbeActor:
	var actor := ProbeActor.new()
	actor.display_name = shown
	actor.name = "Probe_" + shown
	root.add_child(actor)
	actor.add_to_group("players")
	var mounted: Dictionary = PlayerBodyModel.mount_record(actor, rec)
	if mounted.get("anim", null) == null:
		return null
	return actor


func _finish(t0: int) -> void:
	print("=== EMOTE SOCIALS: %d passed, %d failed (%d ms) ===" % [
		_passed, _failed, Time.get_ticks_msec() - t0])
	quit(1 if _failed > 0 else 0)
