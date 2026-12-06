## EmoteService - the runtime player behind `res://rigstruct/emotes.json`.
##
## WHY A SERVICE AND NOT A UI BRANCH: an emote is a social verb with rules
## (cooldown, interruption, a clip that must exist on the body), and a rule
## implemented in the chat panel is a rule a second surface will forget. The
## chat command, a HUD button and a future emote wheel all call `request()`.
##
## THE CLIP IS THE BODY'S. rigstruct defines what "wave" means
## (`emote_wave`); a body that does not carry that clip is refused BY NAME,
## never played as idle -- a wave that silently does nothing is worse than a
## refusal a player can read.
##
## REFUSAL SHAPE. `request()` always answers a Dictionary:
##   {"ok": bool, "emote": id, "clip": name, "reason": text}
## `reason` is authored for a player ("You are already bowing."), not for a
## log; the service also emits `emote_refused` so a surface can surface it
## without parsing strings.
class_name EmoteService
extends RefCounted

signal emote_started(player_id: String, emote_id: String, clip: String)
signal emote_refused(player_id: String, emote_id: String, reason: String)

static var _instance: EmoteService

## player_id -> {emote_id: msec} -- when each emote was last STARTED.
var _last_started: Dictionary = {}
## player_id -> {id, clip, interruptible, until_ms}
var _active: Dictionary = {}

static func get_instance() -> EmoteService:
	if _instance == null:
		_instance = EmoteService.new()
	return _instance


static func reset() -> void:
	_instance = null


## Play an emote for a player. `text` is the command's argument ("wave",
## "wood", "wave at bob" -- the first word is the emote id, the rest is kept
## for the chat line by the caller). `body` is the local body when the caller
## has it; otherwise the first node in the "players" group is used, which is
## the same lookup the action bar uses.
func request(player_id: String, text: String, body: Node = null) -> Dictionary:
	var rig := RigStruct.get_instance()
	if not rig.errors.is_empty():
		return _refuse(player_id, "", "the rig spec is not loadable: %s" % rig.errors[0])
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return _refuse(player_id, "", "say which emote: %s" % ", ".join(rig.emote_ids()))
	var emote_id := trimmed.split(" ", false, 1)[0].to_lower()
	var record := rig.emote(emote_id)
	if record.is_empty():
		return _refuse(player_id, emote_id, "unknown emote '%s' (try: %s)" % [
			emote_id, ", ".join(rig.emote_ids())])

	var now := Time.get_ticks_msec()
	var active: Dictionary = _active.get(player_id, {})
	if not active.is_empty():
		if not bool(active.get("interruptible", true)):
			return _refuse(player_id, emote_id,
				"You are still in the middle of '%s' -- wait for it to finish." % str(active.get("id", "an emote")))
	if _on_cooldown(player_id, emote_id, float(record.get("cooldown_s", 0.0)), now):
		return _refuse(player_id, emote_id, "Give it a moment before you %s again." % str(record.get("verb", emote_id)))

	var target := body if body != null else _local_body()
	var played := _play_on(target, record, rig)
	if str(played.get("clip", "")).is_empty():
		return _refuse(player_id, emote_id, str(played.get("reason", "")))

	if not _last_started.has(player_id):
		_last_started[player_id] = {}
	_last_started[player_id][emote_id] = now
	var clip_len := float(played.get("length_s", 0.5))
	_active[player_id] = {
		"id": emote_id,
		"clip": str(played.get("clip", "")),
		"interruptible": bool(record.get("interruptible", true)),
		"until_ms": now + int(clip_len * 1000.0),
	}
	emote_started.emit(player_id, emote_id, str(played.get("clip", "")))
	return {"ok": true, "emote": emote_id, "clip": str(played.get("clip", "")), "reason": ""}


## Is this player mid-emote right now? Movement cancels an INTERRUPTIBLE
## emote through `cancel()`; a non-interruptible one keeps playing.
func is_busy(player_id: String) -> bool:
	var active: Dictionary = _active.get(player_id, {})
	if active.is_empty():
		return false
	if Time.get_ticks_msec() >= int(active.get("until_ms", 0)):
		_active.erase(player_id)
		return false
	return true


func cancel(player_id: String) -> bool:
	if not _active.has(player_id):
		return false
	var active: Dictionary = _active[player_id]
	if not bool(active.get("interruptible", true)):
		return false
	_active.erase(player_id)
	return true


func _on_cooldown(player_id: String, emote_id: String, cooldown_s: float, now: int) -> bool:
	if cooldown_s <= 0.0:
		return false
	var per_player: Dictionary = _last_started.get(player_id, {})
	if not per_player.has(emote_id):
		return false
	var elapsed_ms := now - int(per_player[emote_id])
	return elapsed_ms < int(cooldown_s * 1000.0)


func _play_on(body: Node, record: Dictionary, rig: RigStruct) -> Dictionary:
	var clip_name := str(record.get("clip", ""))
	if body == null:
		return {"clip": "", "reason": "no body is mounted, so '%s' has nothing to animate" % str(record.get("id", "?"))}
	var anim := PlayerBodyModel.find_animation_player(body)
	if anim == null:
		return {"clip": "", "reason": "the body has no AnimationPlayer, so '%s' cannot play" % str(record.get("id", "?"))}
	if not anim.has_animation(clip_name):
		return {"clip": "", "reason": "emote '%s' needs clip '%s', which this body does not carry (rigstruct clips.json)" % [
			str(record.get("id", "?")), clip_name]}
	var clip: Animation = anim.get_animation(clip_name)
	var length_s := clip.length if clip != null else 0.5
	anim.play(clip_name)
	return {"clip": clip_name, "length_s": length_s}


func _local_body() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_first_node_in_group("players")


func _refuse(player_id: String, emote_id: String, reason: String) -> Dictionary:
	emote_refused.emit(player_id, emote_id, reason)
	var tree := Engine.get_main_loop() as SceneTree
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
	if gl != null and gl.has_method("warn"):
		gl.warn("EmoteService: " + reason)
	return {"ok": false, "emote": emote_id, "clip": "", "reason": reason}
