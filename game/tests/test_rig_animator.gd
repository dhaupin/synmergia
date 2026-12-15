extends SceneTree

## Gate: RigAnimator -- the one clip chooser, and the body that obeys it.
##
## Legs:
##   1. speed selects the locomotion state from clips.json's bands, and the
##      BANDS ARE READ: mutating the record in memory moves the selection at
##      a speed code never mentions (a threshold in code would survive that)
##   2. walk -> run keeps the stride phase (the feet do not snap to frame 1)
##   3. one-shot priority: a wave cannot cut an attack, a hurt cuts anything,
##      and an attack cannot cut a hurt -- each refusal names what outranks it
##   4. a finished one-shot hands the body back to locomotion, mid-stride
##   5. a body that does not carry a clip is refused BY NAME and keeps
##      playing the clip it had (never a silent idle)
##   6. the live player body obeys it: walking plays walk, a cast plays cast,
##      a landed hit plays hurt, and the globe body passes a SPEED (not a
##      boolean) into the one selection door
##
## Exit 0 = every leg passed.

var _passed := 0
var _failed := 0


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


func _initialize() -> void:
	print("=== RIG ANIMATOR GATE ===")
	var t0 := Time.get_ticks_msec()
	var rig := RigStruct.get_instance()
	_check(rig.errors.is_empty(), "the clip catalog loads with no shape errors%s" % (
		"" if rig.errors.is_empty() else ": " + ", ".join(rig.errors)))

	var ds := root.get_node_or_null("DataService")
	# Script-mode runs boot before the service's own _ready ordering in some
	# harnesses: load the records the way the wolf probe documents.
	if ds != null and not ds._loaded:
		ds.load_all_data()
	if ds == null or not ds.has_method("get_model"):
		_fail("DataService resolved: the gate needs a real body record")
		print("=== RIG ANIMATOR: %d passed, %d failed (%d ms) ===" % [
			_passed, _failed, Time.get_ticks_msec() - t0])
		quit(1)
		return
	var rec: ModelData = ds.get_model("player_human_male")
	if rec == null:
		_fail("player_human_male resolves to a ModelData record")
		print("=== RIG ANIMATOR: %d passed, %d failed (%d ms) ===" % [
			_passed, _failed, Time.get_ticks_msec() - t0])
		quit(1)
		return
	var host := Node3D.new()
	host.name = "AnimHost"
	root.add_child(host)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	var anim: AnimationPlayer = mounted.get("anim", null)
	_check(anim != null and anim.has_animation("run") and anim.has_animation("hurt"),
		"the shipped body carries run and hurt (the two clips this round added)")
	var an := RigAnimator.new(host, anim, rec)

	# --- 1. the bands select the state, and they are READ ----------------
	_check(rig.locomotion_clip(0.0) == "idle", "0 m/s selects idle")
	_check(an.apply_speed(0.0) == "idle" and anim.current_animation == "idle",
		"a standing body plays the idle clip")
	_check(an.apply_speed(1.2) == "walk" and anim.current_animation == "walk",
		"1.2 m/s plays walk (the band [0.5, 7.5) covers it)")
	_check(an.apply_speed(9.3) == "run" and anim.current_animation == "run",
		"9.3 m/s (the globe body's sprint) plays run")
	_check(an.is_moving(0.0) == false and an.is_moving(1.2) == true,
		"is_moving() reads the standing band from the catalog (no 0.5 literal in code)")
	var saved_clips: Array = rig.clips.get("clips", []).duplicate(true)
	for c in rig.clips["clips"]:
		if str(c.get("id", "")) == "walk":
			c["locomotion"]["speed_max"] = 1.0
		if str(c.get("id", "")) == "run":
			c["locomotion"]["speed_min"] = 1.0
	_check(an.speed_state(2.0) == "run",
		"mutating the record moves the selection (2.0 m/s is now a run) -- the bands are read, not copied")
	rig.clips["clips"] = saved_clips
	_check(an.speed_state(2.0) == "walk", "the restored record selects walk at 2.0 m/s again")

	# --- 2. changing band keeps the stride -------------------------------
	an.apply_speed(1.2)
	var walk_len: float = anim.get_animation("walk").length
	anim.seek(walk_len * 0.4, true)
	var phase_before: float = anim.current_animation_position / walk_len
	var swapped := an.apply_speed(9.3)
	var run_len: float = anim.get_animation("run").length
	var phase_after: float = anim.current_animation_position / run_len if run_len > 0.0 else 0.0
	_check(swapped == "run" and absf(phase_after - phase_before) < 0.2,
		"walk -> run keeps the stride phase (%.2f -> %.2f), so the feet do not snap" % [
			phase_before, phase_after])

	# --- 3. one-shot priority --------------------------------------------
	var swing: Dictionary = an.request_one_shot("attack")
	_check(bool(swing.get("ok", false)) and anim.current_animation == "attack",
		"attack plays and takes the body")
	_check(an.is_playing_one_shot(), "the animator knows the one-shot owns the body")
	an.last_refusal = ""
	var wave: Dictionary = an.request_one_shot("emote_wave")
	_check(not bool(wave.get("ok", true)) and str(wave.get("reason", "")).contains("attack"),
		"a wave cannot cut an attack, and the refusal names it: %s" % str(wave.get("reason", "")))
	var flinch: Dictionary = an.request_one_shot("hurt")
	_check(bool(flinch.get("ok", false)) and anim.current_animation == "hurt",
		"hurt interrupts an attack (priority 40 over 20)")
	an.last_refusal = ""
	var again: Dictionary = an.request_one_shot("attack")
	_check(not bool(again.get("ok", true)) and str(again.get("reason", "")).contains("hurt"),
		"an attack cannot cut a hurt, and the refusal names it: %s" % str(again.get("reason", "")))

	# --- 4. the body comes back mid-stride ------------------------------
	anim.seek(0.0, true)
	anim.stop()
	var back := an.tick()
	_check(not an.is_playing_one_shot(), "a stopped one-shot no longer owns the body")
	_check(back == "run" and anim.current_animation == "run",
		"tick() hands the body back to the state it was in (run), got '%s'" % back)

	# --- 5. a missing clip refuses by name ------------------------------
	var thin := _body_with(["idle", "walk"])
	var thin_rec := ModelData.new()
	thin_rec.id = "probe_thin_body"
	thin_rec.animation_clips = {"idle": "idle", "walk": "walk", "run": "run"}
	var thin_ap := PlayerBodyModel.find_animation_player(thin)
	var an2 := RigAnimator.new(thin, thin_ap, thin_rec)
	an2.apply_speed(0.0)
	an2.last_refusal = ""
	var missing := an2.apply_speed(9.3)
	_check(missing == "idle" and thin_ap.current_animation == "idle",
		"a body missing run keeps playing idle (got '%s')" % missing)
	_check(an2.last_refusal.contains("run") and an2.last_refusal.contains("no such clip"),
		"the refusal names the missing clip: %s" % an2.last_refusal)
	var no_rec := RigAnimator.new(thin, thin_ap, null)
	no_rec.apply_speed(0.0)
	_check(no_rec.last_refusal.contains("no ModelData"),
		"an animator with no record refuses by name: %s" % no_rec.last_refusal)

	# --- 6. the live player body obeys it -------------------------------
	var base_script = load("res://entities/player/player_base.gd")
	var pb = base_script.new()
	root.add_child(pb)
	pb._apply_species_model()
	_check(pb.rig_animator != null, "the player body mounts a RigAnimator with its model")
	if pb.rig_animator != null:
		pb._update_body_model_anim(1.2)
		var pb_anim: AnimationPlayer = pb.body_model_anim
		_check(pb_anim != null and pb_anim.current_animation == "walk",
			"the LIVE player body walks at 1.2 m/s through _update_body_model_anim")
		var cast: Dictionary = pb.play_body_one_shot("cast")
		_check(bool(cast.get("ok", false)) and pb_anim.current_animation == "cast",
			"the body's one-shot door plays cast")
		pb._update_body_model_anim(1.2)
		_check(pb_anim.current_animation == "cast",
			"a locomotion tick does not overwrite a running one-shot")
		# A bare body added from _initialize() has not run _ready yet, so the
		# health component is created explicitly before a blow can land.
		pb._ensure_health_component()
		var dealt: int = pb.take_damage(60)
		_check(dealt > 0 and pb_anim.current_animation == "hurt",
			"a landed hit plays the hurt flinch (dealt %d, clip '%s')" % [
				dealt, pb_anim.current_animation])
	pb.queue_free()

	var globe_src := FileAccess.get_file_as_string("res://entities/globe_player.gd")
	var base_src := FileAccess.get_file_as_string("res://entities/player/player_base.gd")
	_check(globe_src.contains("var anim_up: Vector3 = SeatLaw.planet_up(self)")
			and globe_src.contains("velocity - anim_up * velocity.dot(anim_up)")
			and globe_src.contains("_update_body_model_anim(anim_vel.length())")
			and not globe_src.contains("_update_body_model_anim(Vector3(velocity.x"),
		"the globe body passes its own ground-plane SPEED into the one selection door")
	_check(not globe_src.contains("_update_body_model_anim(velocity.length() > 0.5)"),
		"the old boolean walk/idle call is gone")
	_check(not base_src.contains("\"walk\" if moving else \"idle\""),
		"the body holds no second copy of the walk/idle choice")
	_check(base_src.contains("RigAnimator.new(") and base_src.contains("play_body_one_shot("),
		"the player mounts the animator and exposes one one-shot door")

	host.queue_free()
	print("=== RIG ANIMATOR: %d passed, %d failed (%d ms) ===" % [
		_passed, _failed, Time.get_ticks_msec() - t0])
	quit(1 if _failed > 0 else 0)


## A body with an AnimationPlayer carrying exactly the clips asked for.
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
