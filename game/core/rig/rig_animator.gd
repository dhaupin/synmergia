## RigAnimator - the one thing that decides WHICH clip a body plays.
##
## WHAT THIS IS: the runtime that reads `res://rigstruct/clips.json` and picks
## a clip from what the body is doing. A body used to hold `walk` or `idle`
## because a caller passed a boolean; every speed band and one-shot priority
## is now authored in the clip catalog, and this file only obeys it. A
## threshold written in code would be a second copy of that document -- the
## failure this repo keeps paying for.
##
## TWO KINDS, ONE LAW:
##   - `loop` clips are locomotion states, each carrying the horizontal-speed
##     band it covers (idle / walk / run). `apply_speed()` picks the band.
##   - `one_shot` clips carry a priority and an `interrupts` flag. A higher
##     priority may cut a lower one only when the higher declares that it
##     interrupts; a hurt flinch beats a cast, a cast beats an attack, an
##     attack beats an emote -- and being hit is never invisible.
##
## RESUMING: a one-shot remembers the locomotion state AND its phase, so a
## hurt that cuts a run resumes the run mid-stride instead of snapping to
## frame 1. When a one-shot ends, `tick()` hands the body back.
##
## REFUSALS ARE NAMED. A body that does not carry a clip is refused by name
## (`ModelData.animation_clips` names it, the asset lacks it) and the previous
## clip keeps playing -- a silent idle is worse than a refusal a log can read.
extends RefCounted
class_name RigAnimator

## The body this animator drives. Null (or a missing AnimationPlayer) makes
## every call a named no-op rather than an error storm.
var body: Node = null
var anim: AnimationPlayer = null
var model: ModelData = null
var last_refusal: String = ""

## The locomotion STATE (canon clip id: idle / walk / run) currently held.
var locomotion_state: String = ""
## The clip name actually playing right now (a one-shot's name while it runs).
var current_clip: String = ""
## The one-shot canon id currently playing ("" when none).
var one_shot_state: String = ""
var _one_shot_priority: int = 0
var _one_shot_until: float = 0.0
## What to return to when the one-shot ends: the state and its phase fraction.
var _resume_state: String = ""
var _resume_phase: float = 0.0
## The canon HOLD clip this body is posed in ("" when none): a mount seat, a
## dance, a sit. A hold outranks locomotion -- a mounted rider does not walk --
## and a one-shot still cuts it, because being hit beats being seated.
var hold_state: String = ""
## How long a hold takes to blend in and out, from the clip record.
var _hold_blend: float = 0.0


func _init(body_node: Node = null, player: AnimationPlayer = null, data: ModelData = null) -> void:
	body = body_node
	anim = player
	model = data


## The locomotion state that covers `speed` (m/s), per the clip catalog. ""
## plus a refusal when no band covers it or the body cannot play it.
func speed_state(speed: float) -> String:
	var rig := RigStruct.get_instance()
	var state := rig.locomotion_clip(absf(speed))
	if state.is_empty():
		_refuse(rig.last_refusal)
		return ""
	return state


## True when `speed` is above the standing band (the band that covers 0 m/s).
## Read from the catalog so movement-cancels-an-emote has no magic number.
func is_moving(speed: float) -> bool:
	var rig := RigStruct.get_instance()
	var standing := rig.locomotion_clip(0.0)
	var now_state := rig.locomotion_clip(absf(speed))
	return not standing.is_empty() and not now_state.is_empty() and now_state != standing


## Pick and play the locomotion clip for `speed`. A running one-shot owns the
## body until `tick()` hands it back, so a walk step never overwrites a hurt.
func apply_speed(speed: float) -> String:
	if anim == null or not is_instance_valid(anim):
		return ""
	if is_playing_one_shot():
		return current_clip
	if not hold_state.is_empty():
		return current_clip
	var state := speed_state(speed)
	if state.is_empty():
		return current_clip
	var clip := _clip_name(state)
	if clip.is_empty():
		return current_clip
	if state == locomotion_state and anim.current_animation == clip:
		return clip
	var phase := _phase_fraction()
	var played := _play(clip, state)
	if played.is_empty():
		return current_clip
	if phase > 0.0:
		# Keep the stride when changing bands (walk -> run), so the feet do
		# not snap back to frame 1 on every speed change.
		anim.seek(phase * _length(clip), true)
	locomotion_state = state
	current_clip = clip
	return clip


## Hold a canon `hold` clip (a mounted seat, a dance, a sit). Answers
## {"ok", "clip", "reason"}; the pose stays until release_hold(), and
## locomotion will not replace it while it is held. A one-shot still cuts
## it and tick() hands the body back to the HOLD, not to a walk.
func hold(clip_id: String) -> Dictionary:
	var rig := RigStruct.get_instance()
	if not rig.is_hold(clip_id):
		return _refuse("clip '%s' is not a hold, so it cannot be held" % clip_id)
	var clip := _clip_name(clip_id)
	if clip.is_empty():
		return _refuse(last_refusal)
	var seat := rig.mount_seat(clip_id)
	_hold_blend = float(seat.get("blend_s", 0.0))
	if not _play(clip, clip_id, _hold_blend).is_empty():
		hold_state = clip_id
		locomotion_state = ""
		current_clip = clip
		return {"ok": true, "clip": clip, "reason": ""}
	return _refuse(last_refusal)


## Stand the body back up: clear the pose and hand it to locomotion for
## `speed` (0 m/s = the standing band). Answers the clip now playing.
func release_hold(speed: float = 0.0) -> String:
	if hold_state.is_empty():
		return apply_speed(speed)
	hold_state = ""
	var blend := _hold_blend
	_hold_blend = 0.0
	var state := speed_state(speed)
	if state.is_empty():
		return current_clip
	var clip := _clip_name(state)
	if clip.is_empty():
		return current_clip
	if _play(clip, state, blend).is_empty():
		return current_clip
	locomotion_state = state
	current_clip = clip
	return clip


## Is this body posed in a hold right now (a seat, a dance, a sit)?
func is_holding() -> bool:
	return not hold_state.is_empty()


## Play a one-shot by its canon id (`hurt`, `cast`, `attack`, an emote clip).
## Answers {"ok": bool, "clip": String, "reason": String}; a refusal names the
## clip that outranks it.
func request_one_shot(clip_id: String) -> Dictionary:
	var rig := RigStruct.get_instance()
	var record := rig.clip(clip_id)
	if record.is_empty():
		return _refuse(rig.last_refusal)
	if str(record.get("kind", "")) != "one_shot":
		return _refuse("clip '%s' is a %s, not a one-shot" % [clip_id, str(record.get("kind", "?"))])
	var priority := int(record.get("priority", 0))
	if is_playing_one_shot():
		var interrupts := bool(record.get("interrupts", false))
		if not interrupts or priority <= _one_shot_priority:
			return _refuse("'%s' (priority %d) cannot interrupt '%s' (priority %d) -- it is still playing" % [
				clip_id, priority, one_shot_state, _one_shot_priority])
	# Remember where the locomotion was, so the body resumes mid-stride.
	_resume_state = locomotion_state
	_resume_phase = _phase_fraction()
	var clip := _clip_name(clip_id)
	if clip.is_empty():
		return _refuse(last_refusal)
	var played := _play(clip, clip_id)
	if played.is_empty():
		return _refuse(last_refusal)
	one_shot_state = clip_id
	_one_shot_priority = priority
	_one_shot_until = _now() + _length(played)
	current_clip = played
	return {"ok": true, "clip": played, "reason": ""}


## Is a one-shot still running? Clears the state once the clip has finished
## (`AnimationPlayer.is_playing()` also reports false for a stopped player,
## which is why the caller tick() is the one place that hands the body back).
func is_playing_one_shot() -> bool:
	if one_shot_state.is_empty():
		return false
	if _now() < _one_shot_until and anim != null and anim.is_playing():
		return true
	return false


## Hand the body back to locomotion once the one-shot is over.
func tick() -> String:
	if one_shot_state.is_empty():
		return current_clip
	if is_playing_one_shot():
		return current_clip
	var back := _resume_state
	var phase := _resume_phase
	one_shot_state = ""
	_one_shot_priority = 0
	_one_shot_until = 0.0
	_resume_state = ""
	_resume_phase = 0.0
	if not hold_state.is_empty():
		var held := _clip_name(hold_state)
		if not held.is_empty() and not _play(held, hold_state, _hold_blend).is_empty():
			locomotion_state = ""
			current_clip = held
		return current_clip
	if back.is_empty():
		return current_clip
	var clip := _clip_name(back)
	if clip.is_empty():
		return current_clip
	if not _play(clip, back).is_empty():
		if phase > 0.0:
			anim.seek(phase * _length(clip), true)
		locomotion_state = back
		current_clip = clip
	return current_clip


## The clip NAME a state resolves to on this body, or "" plus a named refusal.
func _clip_name(state: String) -> String:
	if model == null:
		_refuse("no ModelData record is bound, so state '%s' has no clip name" % state)
		return ""
	var wanted := PlayerBodyModel.clip_for(model, state)
	if wanted.is_empty():
		_refuse("model '%s' authors no clip for state '%s' (ModelData.animation_clips)" % [model.id, state])
		return ""
	if anim == null or not is_instance_valid(anim):
		_refuse("no AnimationPlayer is bound, so state '%s' cannot play" % state)
		return ""
	if not anim.has_animation(wanted):
		_refuse("model '%s' names clip '%s' for state '%s' but the asset has no such clip" % [model.id, wanted, state])
		return ""
	return wanted


func _play(clip: String, state: String, blend: float = 0.0) -> String:
	if anim == null or not is_instance_valid(anim):
		_refuse("no AnimationPlayer is bound, so state '%s' cannot play" % state)
		return ""
	if anim.current_animation == clip and anim.is_playing():
		return clip
	if blend > 0.0:
		anim.play(clip, blend)
	else:
		anim.play(clip)
	return clip


func _length(clip: String) -> float:
	if anim == null or not is_instance_valid(anim):
		return 0.0
	var a := anim.get_animation(clip)
	return a.length if a != null else 0.0


func _phase_fraction() -> float:
	if anim == null or not is_instance_valid(anim):
		return 0.0
	var clip := anim.current_animation
	if clip.is_empty():
		return 0.0
	var length := _length(clip)
	if length <= 0.0:
		return 0.0
	return clampf(anim.current_animation_position / length, 0.0, 1.0)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _refuse(message: String) -> Dictionary:
	last_refusal = message
	var tree := Engine.get_main_loop() as SceneTree
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
	if gl != null and gl.has_method("warn"):
		gl.warn("RigAnimator: " + message)
	else:
		push_warning("RigAnimator: " + message)
	return {"ok": false, "clip": "", "reason": message}
