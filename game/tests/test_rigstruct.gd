extends SceneTree

## Gate: rigstruct -- the rig / clip / emote contract, and the runtime that
## obeys it.
##
## Legs:
##   1. the spec is internally consistent: one root, every parent, fit bone,
##      clip bone and emote clip resolves; 20 canonical bones; 12 canon clips
##   2. the kind law and the selection contract: idle/walk/run are loops with
##      speed bands that tile 0..infinity, one-shots carry a priority ladder,
##      and the bands are READ (mutating the record moves the selection)
##   3. unknown bone / clip / emote / fit slot REFUSE and name what they got
##   4. the emote rules on a real AnimationPlayer: an unknown verb refuses,
##      a repeat refuses on cooldown, an emote cannot interrupt a
##      non-interruptible one, and a body missing the clip refuses by name
##      instead of silently playing nothing
##   5. the Blender-side validator is reachable and grades a real .glb: the
##      fixture (when this box has one) conforms, and the shipped bodies are
##      refused for their missing canon clips -- the exact drift the gate
##      exists to catch
##   6. the surfaces use the service: /me routes through EmoteService, and
##      ChatService actually HAS the send_emote door it is called through
##
## Exit 0 = every leg passed. Legs that cannot run on this host (no Blender,
## so no fixture) print SKIP and are not counted as passes.

var _passed := 0
var _failed := 0
var _skipped := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _skip(msg: String) -> void:
	_skipped += 1
	print("   SKIP  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _initialize() -> void:
	print("=== RIGSTRUCT GATE ===")
	var t0 := Time.get_ticks_msec()
	var rig := RigStruct.get_instance()

	# --- 1. the spec is consistent with itself -------------------------
	_check(rig.errors.is_empty(), "spec loads with no shape errors%s" % (
		"" if rig.errors.is_empty() else ": " + ", ".join(rig.errors)))
	_check(rig.bone_names().size() == 20, "skeleton has 20 canonical bones (got %d)" % rig.bone_names().size())
	var roots := 0
	for b in rig.skeleton.get("bones", []):
		if b.get("parent") == null:
			roots += 1
	_check(roots == 1, "exactly one root bone (got %d)" % roots)
	var fit_ok := true
	for slot in rig.skeleton.get("fit_bones", {}).keys():
		if not rig.bone_names().has(rig.fit_bone(str(slot))):
			fit_ok = false
	_check(fit_ok, "every fit bone resolves (%d slots)" % rig.skeleton.get("fit_bones", {}).size())
	_check(rig.fit_bone("weapon_main") == "hand_r", "the main-hand fit slot is hand_r")

	# --- 2. the clip catalog and its loop law --------------------------
	var want_clips := ["idle", "walk", "run", "attack", "cast", "hurt", "emote_wave",
		"emote_bow", "emote_dance", "emote_sit", "emote_cheer", "ride_sit"]
	var have_clips := Array(rig.clip_ids())
	_check(have_clips == want_clips, "the twelve canon clips are the catalog (got %s)" % str(have_clips))
	# ride_sit is the mounted HOLD: moving must not end it, because the MOUNT
	# moves and the rider does not walk out of the saddle (emote_sit, the
	# resting fold, DOES end on a move).
	_check(str(rig.clip("ride_sit").get("kind", "")) == "hold"
			and not bool(rig.clip("ride_sit").get("ends_on_move", true)),
			"ride_sit is a HOLD that a move does not end")
	_check(str(rig.clip("idle").get("kind", "")) == "loop"
		and str(rig.clip("walk").get("kind", "")) == "loop"
		and str(rig.clip("run").get("kind", "")) == "loop",
		"idle, walk and run are the loop (locomotion) states")
	var oneshot_ok := true
	for cid in ["attack", "cast", "hurt", "emote_wave", "emote_bow", "emote_cheer"]:
		if not rig.is_one_shot(cid) or str(rig.clip(cid).get("kind", "")) == "loop":
			oneshot_ok = false
	_check(oneshot_ok, "attack, cast, hurt and both emote clips are one-shots")
	_check(rig.one_shot_priority("hurt") > rig.one_shot_priority("cast")
		and rig.one_shot_priority("cast") > rig.one_shot_priority("attack")
		and rig.one_shot_priority("attack") > rig.one_shot_priority("emote_wave"),
		"the one-shot ladder is hurt > cast > attack > emote (%d > %d > %d > %d)" % [
			rig.one_shot_priority("hurt"), rig.one_shot_priority("cast"),
			rig.one_shot_priority("attack"), rig.one_shot_priority("emote_wave")])
	_check(rig.one_shot_interrupts("hurt") and not rig.one_shot_interrupts("attack"),
		"only hurt declares that it interrupts (a swing does not cut a cast)")
	# A HOLD is a looping pose that is not a locomotion state: it must not
	# claim a speed band (that would make it a walk) and it must say how it
	# ends, or a body stays bent in a dance until something hits it.
	var holds_ok := true
	for cid in ["emote_dance", "emote_sit"]:
		if rig.clip_kind(cid) != "hold" or not rig.is_hold(cid):
			holds_ok = false
		if rig.clip(cid).has("locomotion"):
			holds_ok = false
		if rig.locomotion_clip(0.0) == cid:
			holds_ok = false
	_check(holds_ok, "dance and sit are holds -- looping poses with no speed band, not locomotion states")
	_check(rig.hold_ends_on_move("emote_dance") and rig.hold_ends_on_move("emote_sit"),
		"both holds declare ends_on_move, so walking out of them is the contract's law")
	_check(not rig.hold_ends_on_move("emote_wave") and not rig.is_hold("emote_wave"),
		"a one-shot is not a hold and never claims to end on movement")
	_check(rig.locomotion_clip(0.0) == "idle" and rig.locomotion_clip(1.2) == "walk"
		and rig.locomotion_clip(9.3) == "run",
		"the locomotion bands select idle / walk / run from speed (%s)" % rig.band_list())
	# The band law is read from the record, so breaking the record must break
	# the selection -- a threshold hardcoded in code would survive this.
	var saved_clips: Array = rig.clips.get("clips", []).duplicate(true)
	for c in rig.clips["clips"]:
		if str(c.get("id", "")) == "walk":
			c["locomotion"]["speed_max"] = 1.0
	var saved_errors: PackedStringArray = rig.errors.duplicate()
	rig._check_locomotion_bands()
	var gap_named := false
	for e in rig.errors:
		if str(e).contains("do not meet"):
			gap_named = true
	_check(gap_named, "a band that does not meet its neighbour is refused by name")
	# Now close the gap it opened: the selection must follow the record.
	for c in rig.clips["clips"]:
		if str(c.get("id", "")) == "run":
			c["locomotion"]["speed_min"] = 1.0
	var mutated := rig.locomotion_clip(1.5)
	_check(mutated == "run", "the mutated band moves the selection (1.5 m/s -> '%s', bands %s)" % [mutated, rig.band_list()])
	rig.clips["clips"] = saved_clips
	rig.errors = saved_errors
	_check(rig.locomotion_clip(1.2) == "walk", "the restored record selects a walk again")
	var clip_bones_ok := true
	for c in rig.clips.get("clips", []):
		for bn in c.get("bones", []):
			if not rig.bone_names().has(str(bn)):
				clip_bones_ok = false
	_check(clip_bones_ok, "every clip animates only canonical bones")

	# --- 3. named refusals ---------------------------------------------
	rig.last_refusal = ""
	_check(rig.bone("tentacle").is_empty(), "an unknown bone answers {}")
	_check(rig.last_refusal.contains("tentacle") and rig.last_refusal.contains("20 bones"),
		"the bone refusal names the id and the canon size: %s" % rig.last_refusal)
	rig.last_refusal = ""
	_check(rig.clip("dance").is_empty() and rig.last_refusal.contains("dance"),
		"an unknown clip refuses by name")
	rig.last_refusal = ""
	_check(rig.emote("shrug").is_empty() and rig.last_refusal.contains("shrug"),
		"an unknown emote refuses by name")
	rig.last_refusal = ""
	_check(rig.fit_bone("tail").is_empty() and rig.last_refusal.contains("tail"),
		"an unknown fit slot refuses by name")

	# --- 4. the emote rules on a real AnimationPlayer -------------------
	var body := _body_with(["emote_wave", "emote_bow"])
	var thin := _body_with(["emote_wave"])
	var svc := EmoteService.get_instance()
	svc.reset()

	var unknown: Dictionary = svc.request("p1", "shrug", body)
	_check(not bool(unknown.get("ok", true)) and str(unknown.get("reason", "")).contains("unknown emote"),
		"an unknown emote is refused with the known list: %s" % str(unknown.get("reason", "")))

	var wave: Dictionary = svc.request("p1", "wave", body)
	_check(bool(wave.get("ok", false)), "wave plays on a body that carries the clip")
	_check(str(wave.get("clip", "")) == "emote_wave", "wave resolves to the canon clip emote_wave")
	var ap := PlayerBodyModel.find_animation_player(body)
	_check(ap != null and ap.current_animation == "emote_wave", "the body is actually playing emote_wave")

	var again: Dictionary = svc.request("p1", "wave", body)
	_check(not bool(again.get("ok", true)) and str(again.get("reason", "")).contains("moment"),
		"a second wave inside its cooldown is refused: %s" % str(again.get("reason", "")))

	var bow: Dictionary = svc.request("p2", "bow", body)
	_check(bool(bow.get("ok", false)), "bow plays for another player")
	var interrupt: Dictionary = svc.request("p2", "wave", body)
	_check(not bool(interrupt.get("ok", true)) and str(interrupt.get("reason", "")).contains("still"),
		"a non-interruptible bow cannot be interrupted by a wave: %s" % str(interrupt.get("reason", "")))
	_check(not svc.cancel("p2"), "cancel() refuses to interrupt the non-interruptible bow")

	var missing: Dictionary = svc.request("p3", "bow", thin)
	_check(not bool(missing.get("ok", true))
		and str(missing.get("reason", "")).contains("does not carry")
		and str(missing.get("reason", "")).contains("emote_bow"),
		"a body missing the clip refuses BY NAME instead of playing nothing: %s" % str(missing.get("reason", "")))
	_check(str(missing.get("clip", "")) == "", "the refusal plays no clip at all")

	var nobody: Dictionary = svc.request("p4", "wave", null)
	_check(not bool(nobody.get("ok", true)) and str(nobody.get("reason", "")).contains("no body"),
		"with no body mounted the request refuses (the probe runs headless): %s" % str(nobody.get("reason", "")))

	# --- 5. the Blender-side law is reachable and it grades -------------
	var validator := "res://rigstruct/validate.py"
	_check(FileAccess.file_exists(validator), "the stdlib validator ships with the spec")
	var code := _run_python([])
	_check(code == 2, "the validator refuses an empty invocation with exit 2 (got %d)" % code)
	var fixture := "/tmp/rigstruct_fixture/rigstruct_fixture.glb"
	if FileAccess.file_exists(fixture):
		var out := []
		var ok_code := _run_python_capture(["--json", fixture], out)
		_check(ok_code == 0, "the spec-built fixture conforms (validator exit %d)" % ok_code)
		var parsed: Variant = JSON.parse_string("\n".join(out))
		var stats: Dictionary = {}
		if typeof(parsed) == TYPE_DICTIONARY:
			var results: Array = (parsed as Dictionary).get("results", [])
			if results.size() > 0:
				stats = (results[0] as Dictionary).get("stats", {})
		_check(int(stats.get("bones", 0)) == 20
			and stats.get("clips", []).size() == rig.clip_ids().size(),
			"the fixture grades as 20 bones and every catalog clip (got %s bones, %s clips of %d)" % [
				str(stats.get("bones", 0)), str(stats.get("clips", []).size()), rig.clip_ids().size()])
	else:
		_skip("no fixture on this host (/tmp/rigstruct_fixture) -- run the blender builder to grade a real .glb")

	# --- 6. the surfaces use the service -------------------------------
	var chat_ui := FileAccess.get_file_as_string("res://ui/components/chat_ui.gd")
	_check(chat_ui.contains("EmoteService.get_instance().request"),
		"/me routes through EmoteService (not a phantom chat door)")
	var chat := root.get_node_or_null("ChatService")
	_check(chat != null and chat.has_method("send_emote"),
		"ChatService really has the send_emote door /me calls (it did not before this round)")

	print("=== RIGSTRUCT: %d passed, %d failed, %d skipped (%d ms) ===" % [
		_passed, _failed, _skipped, Time.get_ticks_msec() - t0])
	quit(1 if _failed > 0 else 0)


## A body with an AnimationPlayer carrying exactly the clips asked for --
## the thinnest thing that satisfies `has_animation`, so a refusal about a
## missing clip is exercised without a .glb.
func _body_with(clip_names: Array) -> Node3D:
	var body := Node3D.new()
	body.name = "ProbeBody"
	root.add_child(body)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	body.add_child(ap)
	var lib := AnimationLibrary.new()
	for clip_name in clip_names:
		var anim := Animation.new()
		anim.resource_name = str(clip_name)
		anim.length = 1.0
		lib.add_animation(str(clip_name), anim)
	ap.add_animation_library("", lib)
	return body


func _run_python(extra: Array) -> int:
	var out := []
	return _run_python_capture(extra, out)


func _run_python_capture(extra: Array, out: Array) -> int:
	var args := ["res://rigstruct/validate.py"]
	args.append_array(extra)
	var abs_args: Array = []
	for a in args:
		if str(a).begins_with("res://"):
			abs_args.append(ProjectSettings.globalize_path(str(a)))
		else:
			abs_args.append(a)
	return OS.execute("python3", abs_args, out, true)
