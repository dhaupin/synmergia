## test_agent_door_honesty -- an ok answer must mean something happened.
##
## Two shapes round 89's rig measured on the shipped client, both in the agent
## door:
##
##   A. A WORLD VERB SAID IT DID NOTHING WHILE IT DID DO SOMETHING. The rig
##      acted on the training dummy's `world:` handle and got back
##      "resolved to 'Attack Training Dummy' but the verb did nothing" -- and the
##      dummy WAS targeted. The Attack row sets the game's target FIRST and asks
##      the body for the swing SECOND, so a swing the body could not start (a
##      cooldown, no damage) left a changed target behind a sentence about
##      nothing. The truth test is the state the verb writes.
##
##   B. A SWING WITH NO TARGET WAS ACCEPTED AND RESOLVED NOTHING. `attack`
##      answered ok:true at 21 m before anything was targeted: the reach test
##      only runs when a target exists, so the missing half was never asked.
##      `Skill.cast_refusal` cannot answer it either -- every target-shaped
##      answer of its own is guarded by `target != null`.
##
## Leg A builds a REAL world row through the real A11yService (the staging
## `test_world_target_act` uses: a registered body, a local seat, the published
## snapshot) and acts on the PUBLISHED handle through the driver. Leg B drives
## `_verb_attack` on a body carrying real skill shapes and reads both answers,
## so a blanket refusal cannot pass: a ground skill and a self-buff must still
## cast with no body in hand.
##
## Run: godot --headless --path game --script res://tests/test_agent_door_honesty.gd
extends SceneTree

const DUMMY_EID := "entity_door_dummy_89"

var _pass: int = 0
var _fail: int = 0

var _world: Node3D = null
var _driver: Node = null
var _a11y: Node = null
var _tm: Node = null
var _player: Node3D = null
var _dummy: Node3D = null


## A body with the surface the world lane and the door both read: an id, a
## name, a family, and its own doors. `swing_started` is the half that fails in
## leg A -- the target is set and the swing is not.
class Body extends Node3D:
	var entity_id: String = ""
	var display_name: String = ""
	var entity_type: int = 1
	var level: int = 1
	var skillbar: Array = []
	var last_slot: int = -1
	var swings: int = 0
	var swing_started: bool = false

	func basic_attack_target(_target) -> bool:
		swings += 1
		return swing_started

	func use_skill(slot: int) -> Variant:
		last_slot = slot
		return null


## A skill with a damage range: the cast door refuses nothing about it when no
## target is in hand, which is exactly why the door had to ask.
class DamageSkill extends RefCounted:
	var skill_id := "human_strike"
	var skill_name := "Strike"
	var range := 2.8
	var cooldown := 3.0
	var is_ground_targeted: bool = false

	func get_damage_range() -> Vector2:
		return Vector2(18, 27)

	func cast_refusal(_caster, _target = null) -> String:
		return ""

	func can_cast(_caster, _target = null) -> bool:
		return true


## A ground-targeted damage skill: no body needed, so it must stay castable.
class GroundSkill extends DamageSkill:
	func _init() -> void:
		skill_id = "human_quake"
		skill_name = "Quake"
		range = 6.0
		is_ground_targeted = true


## A self-buff: no damage range at all, so no target is needed either.
class SelfSkill extends RefCounted:
	var skill_id := "human_guard"
	var skill_name := "Guard"
	var range := 0.0
	var cooldown := 8.0

	func cast_refusal(_caster, _target = null) -> String:
		return ""

	func can_cast(_caster, _target = null) -> bool:
		return true


func _initialize() -> void:
	print("=== AGENT DOOR HONESTY: an ok answer must mean something happened ===")
	_build.call_deferred()


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  PASS  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
		return
	_fail += 1
	print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _build() -> void:
	_world = Node3D.new()
	_world.name = "DoorHonestyWorld"
	root.add_child(_world)
	current_scene = _world
	_driver = root.get_node_or_null("AgentDriver")
	_a11y = root.get_node_or_null("A11yService")
	_tm = root.get_node_or_null("TargetingManager")
	var es = root.get_node_or_null("EntityService")
	var pm = root.get_node_or_null("PlayerManager")
	_check(_driver != null and _a11y != null and _tm != null and es != null and pm != null,
		"the services the receipt drives are present")
	if _driver == null or _a11y == null or _tm == null or es == null or pm == null:
		_finish()
		return

	_player = Body.new()
	_player.name = "Hero"
	_player.entity_id = "player_door_89"
	_player.display_name = "Hero"
	_player.entity_type = 1
	_world.add_child(_player)
	# Inside Strike's authored 2.8 m reach, so leg B's positive press is a real
	# swing and not a distance refusal.
	_dummy = Body.new()
	_dummy.name = "Dummy"
	_dummy.entity_id = DUMMY_EID
	_dummy.display_name = "Training Dummy"
	_dummy.entity_type = 2
	_dummy.global_position = Vector3(0, 0, 2)
	_world.add_child(_dummy)

	es.register_entity(_player, null, _player.entity_id)
	es.register_entity(_dummy, null, _dummy.entity_id)
	pm.local_player = _player
	_driver.set_enabled(true)
	await process_frame
	await process_frame

	_leg_world_act_names_what_it_did()
	_leg_attack_needs_a_target()
	_finish()


# == Leg A: the world handle =============================================

## The row the world lane publishes for the dummy, or {}.
func _attack_row() -> Dictionary:
	var want := "world:" + DUMMY_EID
	for r in _a11y.snapshot(_player):
		if String(r.get("id", "")) == want:
			return r
	return {}


func _leg_world_act_names_what_it_did() -> void:
	_tm.clear_target()
	var row: Dictionary = _attack_row()
	_check(not row.is_empty(), "the snapshot publishes the dummy's world: handle")
	if row.is_empty():
		return
	var handle := String(row.get("id", ""))
	var label := String(row.get("action", ""))
	print("  row: %s | %s | disabled=%s" % [handle, label, str(row.get("disabled", "?"))])
	_check(label == "Attack Training Dummy", "the row reads 'Attack Training Dummy'", label)
	_check(not bool(row.get("disabled", false)), "the row is actionable (in reach)")

	# The swing the body cannot start. The target is still set by the row --
	# that is the half the old sentence denied. The hedge is the PLAYER's: the
	# world lane asks `player.basic_attack_target(entity)`, not the target.
	_player.swing_started = false
	var had_target: bool = _tm.has_target()
	var resp: Dictionary = _driver._act_world_handle(handle, "activate", _player)
	print("  act(%s) -> %s" % [handle, str(resp)])

	var info = _tm.get_current_target()
	var target_node = info.get("node") if info != null else null
	_check(not had_target, "no target was set before the act", str(had_target))
	_check(target_node == _dummy, "the act SET the game's target to the dummy",
		"target=%s" % str(target_node))
	_check(_player.swings >= 1, "the act asked the body for the swing", str(_player.swings))

	var reason := String(resp.get("reason", ""))
	_check(not bool(resp.get("ok", true)), "the answer is ok:false (the swing did not happen)", str(resp))
	# THE DEFECT: on HEAD this answer read "... but the verb did nothing" while
	# the target had just changed.
	_check(not reason.contains("did nothing"),
		"the answer never says 'the verb did nothing' after the target changed", reason)
	_check(reason.contains("set the target") and reason.contains("Training Dummy"),
		"the answer names the target it set", reason)
	_check(reason.contains("the swing did not start"),
		"the answer names the half that did not happen", reason)
	_check(String(resp.get("target", "")) == "Training Dummy",
		"the answer carries the target as data, not only in prose", str(resp.get("target", "")))

	# The positive control: the SAME row answers ok:true when the swing really
	# starts, so the sentence above is about the half that failed and not a
	# blanket refusal.
	_tm.clear_target()
	_player.swing_started = true
	var started: Dictionary = _driver._act_world_handle(handle, "activate", _player)
	_check(bool(started.get("ok", false)), "the same row answers ok:true when the swing starts", str(started))

	# The other half of the law: an act that changes NOTHING still says so. With
	# the dummy already targeted and the swing failing again, "did nothing" is
	# the truth -- so the helper is a state comparison, not a softer sentence.
	_player.swing_started = false
	var unchanged: Dictionary = _driver._act_world_handle(handle, "activate", _player)
	_check(String(unchanged.get("reason", "")).contains("the verb did nothing"),
		"an act that changes nothing still says so", String(unchanged.get("reason", "")))
	_tm.clear_target()


# == Leg B: the attack verb ==============================================

func _skilled(skill) -> void:
	_player.skillbar = [skill]
	_player.last_slot = -1


func _leg_attack_needs_a_target() -> void:
	_tm.clear_target()
	_check(not _tm.has_target(), "the seat holds no target")

	_skilled(DamageSkill.new())
	var resp: Dictionary = _driver._verb_attack(_player, {"skill": 0})
	print("  attack with no target -> %s" % str(resp))
	# THE DEFECT: on HEAD this answered ok:true at 21 m and resolved nothing.
	_check(not bool(resp.get("ok", true)), "an attack with no target is NOT ok:true", str(resp))
	_check(String(resp.get("reason", "")) == "No target selected",
		"the refusal is the targeting door's own sentence", String(resp.get("reason", "")))
	_check(_player.last_slot == -1, "a swing with no target never reaches use_skill()",
		str(_player.last_slot))

	# A body in reach is still a swing: the law refuses a MISSING target, not
	# an attack.
	_tm.set_target(DUMMY_EID, _schema_id(2), "Training Dummy", _dummy.global_position, _dummy, 2, {})
	_check(_tm.has_target(), "the target seat holds the dummy")
	var reached: Dictionary = _driver._verb_attack(_player, {"skill": 0})
	_check(bool(reached.get("ok", false)), "an attack on a body in reach is still ok:true", str(reached))
	_check(_player.last_slot == 0, "the accepted press reaches use_skill(0)", str(_player.last_slot))

	# Law, not a blanket: a ground skill and a self-buff legitimately need no
	# body, and a refusal here would be a new defect in place of the old one.
	_tm.clear_target()
	_skilled(GroundSkill.new())
	var ground: Dictionary = _driver._verb_attack(_player, {"skill": 0})
	_check(bool(ground.get("ok", false)), "a ground-targeted skill needs no body", str(ground))
	_skilled(SelfSkill.new())
	var self_cast: Dictionary = _driver._verb_attack(_player, {"skill": 0})
	_check(bool(self_cast.get("ok", false)), "a self-buff needs no body", str(self_cast))


## The schema id the targeting seat expects for a family, read from the same
## table the shipped target path reads.
func _schema_id(entity_type: int) -> String:
	var rid := "enemy"
	if _tm.has_method("get_schema_for_entity_type"):
		var schema = _tm.get_schema_for_entity_type(entity_type)
		if schema != null and String(schema.id) != "":
			rid = String(schema.id)
	return rid


func _finish() -> void:
	if _world != null:
		_world.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
