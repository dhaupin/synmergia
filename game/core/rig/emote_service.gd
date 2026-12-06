## EmoteService - the runtime player behind `res://rigstruct/emotes.json`.
##
## WHY A SERVICE AND NOT A UI BRANCH: an emote is a social verb with rules
## (cooldown, interruption, an aimed target, a clip that must exist on the
## body), and a rule implemented in the chat panel is a rule a second surface
## will forget. The chat command, a HUD button and a future emote wheel all
## call `request()`.
##
## THE CLIP IS THE BODY'S, AND THE CLIP DECIDES THE SHAPE. rigstruct defines
## what "wave" means (`emote_wave`); a body that does not carry that clip is
## refused BY NAME, never played as idle -- a wave that silently does nothing
## is worse than a refusal a player can read. Whether the clip LOOPS is read
## from `clip.kind` in clips.json ("hold" = a looping pose, "one_shot" = play
## once); emotes.json deliberately does not carry a second copy of that.
##
## A HOLD ENDS WHEN THE BODY MOVES, and that is a property of the CLIP
## (`ends_on_move`), not of this file: a future "hold a lantern" pose inherits
## the law by declaring the field. The body's own animation path calls
## `on_body_moved()` with its horizontal speed, so the standing band comes from
## the catalog's locomotion contract and never from a 0.5 written here.
##
## AN AIMED VERB NAMES ITS TARGET. `targetable` and the phrasing templates
## live in emotes.json; the reach (`target_range_m`) is registry data too. An
## aim at a name nobody has, or at someone outside the reach, is refused by
## name -- the emote does not play and no line goes out.
##
## REFUSAL SHAPE. `request()` always answers a Dictionary:
##   {"ok": bool, "emote": id, "clip": name, "reason": text, "line": text}
## `reason` is authored for a player ("You are already bowing."), not for a
## log; the service also emits `emote_refused` so a surface can surface it
## without parsing strings.
class_name EmoteService
extends RefCounted

signal emote_started(player_id: String, emote_id: String, clip: String)
signal emote_refused(player_id: String, emote_id: String, reason: String)
## A hold ended without being replaced (a body walked out of it).
signal emote_ended(player_id: String, emote_id: String, why: String)

static var _instance: EmoteService

## player_id -> {emote_id: msec} -- when each emote was last STARTED.
var _last_started: Dictionary = {}
## player_id -> {id, clip, interruptible, hold, ends_on_move, until_ms}
var _active: Dictionary = {}


static func get_instance() -> EmoteService:
	if _instance == null:
		_instance = EmoteService.new()
	return _instance


static func reset() -> void:
	_instance = null


## Play an emote for a player. `text` is the command's argument ("wave",
## "wave at bram", "list" -- the first word is the emote id and an `at <name>`
## tail aims it). `target_name` is for a caller that already resolved the aim
## (a UI selection) and wins over the text. `body` is the local body when the
## caller has it; otherwise the first node in the "players" group is used,
## which is the same lookup the action bar uses.
func request(player_id: String, text: String, body: Node = null, target_name: String = "") -> Dictionary:
	var rig := RigStruct.get_instance()
	if not rig.errors.is_empty():
		return _refuse(player_id, "", "the rig spec is not loadable: %s" % rig.errors[0])
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return _refuse(player_id, "", "say which emote: %s" % ", ".join(rig.emote_ids()))
	var emote_id := str(trimmed.split(" ", false, 1)[0]).to_lower()

	# `list` is a registry query, not a verb: it answers the known ids rather
	# than naming them in a second place a new emote would have to be added to.
	if emote_id == "list":
		return {"ok": true, "emote": "list", "clip": "", "reason": "",
			"line": "", "verbs": rig.emote_ids()}

	if target_name.strip_edges().is_empty():
		target_name = _aim_from_text(trimmed)
	var record := rig.emote(emote_id)
	if record.is_empty():
		return _refuse(player_id, emote_id, "unknown emote '%s' (try: %s)" % [
			emote_id, ", ".join(rig.emote_ids())])

	var now := Time.get_ticks_msec()
	var active: Dictionary = _active.get(player_id, {})
	if not active.is_empty() and not bool(active.get("interruptible", true)):
		return _refuse(player_id, emote_id,
			"You are still in the middle of '%s' -- wait for it to finish." % str(active.get("id", "an emote")))
	if _on_cooldown(player_id, emote_id, float(record.get("cooldown_s", 0.0)), now):
		return _refuse(player_id, emote_id, "Give it a moment before you %s again." % str(record.get("verb", emote_id)))

	var actor := body if body != null else _local_body()
	var clip_kind := rig.clip_kind(str(record.get("clip", "")))
	var aimed := target_name.strip_edges()

	# The aim is a rule of the RECORD: a verb that is not targetable cannot be
	# aimed at someone, even if the caller can see a body to aim at.
	var target_body: Node = null
	if aimed != "":
		if not bool(record.get("targetable", false)):
			return _refuse(player_id, emote_id, "you cannot %s at someone -- '%s' is not aimed" % [
				str(record.get("verb", emote_id)), emote_id])
		var found := _find_body(aimed)
		if found.get("body", null) == null:
			return _refuse(player_id, emote_id, "no one called '%s' is here to %s at" % [
				aimed, str(record.get("verb", emote_id))])
		var reach := float(rig.emotes.get("target_range_m", 0.0))
		var distance := _distance(actor, found.get("body", null))
		if distance < 0.0:
			return _refuse(player_id, emote_id,
				"'%s' has no position, so the reach of an aimed emote cannot be measured" % aimed)
		if reach > 0.0 and distance > reach:
			return _refuse(player_id, emote_id, "'%s' is %.1f m away -- an emote reaches %.1f m" % [
				aimed, distance, reach])
		target_body = found.get("body", null)

	var played := _play_on(actor, record, rig)
	if str(played.get("clip", "")).is_empty():
		return _refuse(player_id, emote_id, str(played.get("reason", "")))

	if not _last_started.has(player_id):
		_last_started[player_id] = {}
	_last_started[player_id][emote_id] = now
	var clip_name := str(played.get("clip", ""))
	var hold := clip_kind == "hold"
	var clip_len := float(played.get("length_s", 0.5))
	_active[player_id] = {
		"id": emote_id,
		"clip": clip_name,
		"interruptible": bool(record.get("interruptible", true)),
		"hold": hold,
		"ends_on_move": rig.hold_ends_on_move(clip_name),
		# A hold has no end time: it lasts until something ends it, and the
		# clip's own `ends_on_move` is what decides whether walking does.
		"until_ms": 0 if hold else now + int(clip_len * 1000.0),
	}
	var line := _compose_line(record, actor, target_body)
	emote_started.emit(player_id, emote_id, clip_name)
	return {"ok": true, "emote": emote_id, "clip": clip_name, "reason": "",
		"line": line, "target": aimed, "hold": hold}


## Is this player mid-emote right now? A hold stays busy until it is ended.
func is_busy(player_id: String) -> bool:
	var active: Dictionary = _active.get(player_id, {})
	if active.is_empty():
		return false
	if bool(active.get("hold", false)):
		return true
	if Time.get_ticks_msec() >= int(active.get("until_ms", 0)):
		_active.erase(player_id)
		return false
	return true


## The body's movement path tells the service how fast it is going. A HOLD
## whose clip declares `ends_on_move` ends once the body leaves the standing
## band (the band itself is the clip catalog's, not a number here), and a
## one-shot is never ended this way -- a bow interrupted by its own animation
## would be the same defect in the other direction.
func on_body_moved(player_id: String, speed: float) -> bool:
	var active: Dictionary = _active.get(player_id, {})
	if active.is_empty():
		return false
	if not bool(active.get("hold", false)) or not bool(active.get("ends_on_move", false)):
		return false
	var rig := RigStruct.get_instance()
	var standing := rig.locomotion_clip(0.0)
	var now_state := rig.locomotion_clip(absf(speed))
	if standing.is_empty() or now_state.is_empty() or now_state == standing:
		return false
	_active.erase(player_id)
	emote_ended.emit(player_id, str(active.get("id", "")), "moved")
	return true


func cancel(player_id: String) -> bool:
	if not _active.has(player_id):
		return false
	var active: Dictionary = _active[player_id]
	if not bool(active.get("interruptible", true)):
		return false
	_active.erase(player_id)
	return true


## The emote a player is holding/playing right now ("" when none).
func active_emote(player_id: String) -> String:
	var active: Dictionary = _active.get(player_id, {})
	return str(active.get("id", ""))


func _on_cooldown(player_id: String, emote_id: String, cooldown_s: float, now: int) -> bool:
	if cooldown_s <= 0.0:
		return false
	var per_player: Dictionary = _last_started.get(player_id, {})
	if not per_player.has(emote_id):
		return false
	var elapsed_ms := now - int(per_player[emote_id])
	return elapsed_ms < int(cooldown_s * 1000.0)


## "wave at bram" -> "bram". "wave" -> "". Reads the tail after a lone "at".
func _aim_from_text(text: String) -> String:
	var parts := text.strip_edges().split(" ", false)
	for i in range(1, parts.size()):
		if str(parts[i]).to_lower() == "at":
			return " ".join(parts.slice(i + 1)) if parts.size() > i + 1 else ""
	return ""


## The live body in the "players" group whose display name matches (case
## insensitive). Answers {"body": Node} -- {"body": null} when nobody matches,
## which the caller turns into a refusal that names the wanted person.
func _find_body(name: String) -> Dictionary:
	var wanted := name.strip_edges().to_lower()
	if wanted.is_empty():
		return {"body": null}
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return {"body": null}
	for node in tree.get_nodes_in_group("players"):
		if node == null or not is_instance_valid(node):
			continue
		var shown := ""
		if node is Node:
			shown = str(node.get("display_name")) if node.get("display_name") != null else ""
		if shown.strip_edges().to_lower() == wanted:
			return {"body": node}
	return {"body": null}


## Horizontal distance between two bodies, or -1 when either has no position.
func _distance(a: Node, b: Node) -> float:
	if a == null or b == null:
		return -1.0
	if not (a is Node3D) or not (b is Node3D):
		return -1.0
	var va := (a as Node3D).global_position
	var vb := (b as Node3D).global_position
	return Vector2(va.x - vb.x, va.z - vb.z).length()


## The chat line, composed from the record's own templates (a second phrasing
## in code would drift the moment a designer retunes a verb).
func _compose_line(record: Dictionary, actor: Node, target: Node) -> String:
	var actor_name := "Someone"
	if actor != null and actor.get("display_name") != null:
		actor_name = str(actor.get("display_name"))
	var label := str(record.get("label", str(record.get("verb", ""))))
	var template := str(record.get("line", "{actor} {label}"))
	if target != null:
		template = str(record.get("line_target", template))
		var target_name := ""
		if target.get("display_name") != null:
			target_name = str(target.get("display_name"))
		return template.replace("{actor}", actor_name).replace("{label}", label).replace("{target}", target_name)
	return template.replace("{actor}", actor_name).replace("{label}", label)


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
	# A hold is a looping pose; a one-shot must not loop, or a bow would start
	# over instead of returning the body.
	if clip != null:
		clip.loop_mode = Animation.LOOP_LINEAR if rig.is_hold(clip_name) else Animation.LOOP_NONE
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
	return {"ok": false, "emote": emote_id, "clip": "", "reason": reason, "line": ""}
