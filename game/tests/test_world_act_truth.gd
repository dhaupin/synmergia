## test_world_act_truth -- a screen-reader world verb answers what it DID.
##
## Measured on HEAD: `A11yService._activate_world`'s Attack branch ended with
## `return player.basic_attack_target(entity)`. That call answers whether a SWING
## started, not whether the verb did anything -- and the branch had already set
## the game's target on the line above. So pressing Attack on a live enemy out of
## reach set the frame, started nothing, and answered `false`: "the verb did
## nothing", with no sentence at all. Round 90 made the agent door name the half
## that failed; the a11y door was still denying the half that succeeded.
##
## The law graded here is the state comparison, not a softer sentence:
##   - a verb that CHANGED the world answers true (the frame moved, or a swing
##     started), and a refused swing says why in the SKILL's own words, spoken
##     through the cast door's one refusal shape (`skill_refused`).
##   - a verb that changed nothing answers false (the same body is already
##     targeted and the swing fails again).
##   - a corpse is refused and nothing is aimed at it; an absent body and a path
##     outside the world lane are refused (the negative controls).
##
## Run: godot --headless --path . --script res://tests/test_world_act_truth.gd
## Exit 0 = every leg passed; a failed leg prints FAIL and exits 1.
extends SceneTree

const SkillScript := preload("res://core/combat/skill.gd")

var _pass: int = 0
var _fail: int = 0

var _a11y: Node = null
var _tm: Node = null
var _es: Node = null
var _cs: Node = null
var _player: Node3D = null
var _body: Node3D = null
var _body_id: String = ""
var _refusals: Array = []


## A world body with the surface the lane reads: an id, a name, a family and a
## life answer. The swing itself is the PLAYER's door -- the lane asks
## `player.basic_attack_target(entity)`, so `Presser.swing_started` is the half
## that lies on HEAD.
class Body extends Node3D:
	var entity_id: String = ""
	var display_name: String = "Training Dummy"
	var entity_type: int = 1
	var level: int = 1
	var seed: int = 0
	var alive: bool = true

	func is_alive() -> bool:
		return alive


## The human's body: it carries the basic attack (a REAL Skill, so the refusal
## sentence comes from the shipped law) and the swing door the lane calls.
class Presser extends Node3D:
	var entity_id: String = "hero_act_truth"
	var display_name: String = "Hero"
	var entity_type: int = 0
	var level: int = 1
	var basic_attack = null
	var swings: int = 0
	var swing_started: bool = false

	func basic_attack_target(_target) -> bool:
		swings += 1
		return swing_started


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


func _on_refused(caster, skill, code: String, message: String) -> void:
	_refusals.append({"caster": caster, "skill": skill, "code": code, "message": message})


func _run() -> void:
	print("=== WORLD ACT TRUTH: a world verb answers what it did ===")
	_a11y = root.get_node_or_null("A11yService")
	_tm = root.get_node_or_null("TargetingManager")
	_es = root.get_node_or_null("EntityService")
	_cs = root.get_node_or_null("CombatSystem")
	if not _check(_a11y != null and _tm != null and _es != null and _cs != null,
			"the services the world lane reads are present"):
		_finish()
		return
	if not _check(_cs.has_signal("skill_refused"),
			"CombatSystem carries the one refusal signal"):
		_finish()
		return
	_cs.skill_refused.connect(_on_refused)
	_stage()
	_leg_in_reach_swing()
	_leg_refused_swing_still_changed_the_frame()
	_leg_unchanged_press_is_false()
	_leg_corpse_refused()
	_leg_absent_body_refused()
	_leg_inspect_sets_the_frame()
	_leg_outside_the_world_lane()
	_cs.skill_refused.disconnect(_on_refused)
	_teardown()
	_finish()


func _finish() -> void:
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _stage() -> void:
	_player = Presser.new()
	_player.name = "ActTruthHero"
	# The basic attack a Warrior swings: a REAL Skill record, 2.5 m of reach.
	var strike: Skill = SkillScript.new()
	strike.skill_id = "strike"
	strike.skill_name = "Strike"
	strike.damage = 20
	strike.range = 2.5
	strike.cooldown = 1.0
	_player.basic_attack = strike
	root.add_child(_player)

	_body = Body.new()
	_body.name = "ActTruthDummy"
	# 20 m away: inside the world, outside the 2.5 m reach.
	_body.global_position = Vector3(0, 0, 20)
	root.add_child(_body)
	_body_id = str(_es.register_entity(_body, null, "entity_act_truth_dummy"))
	_check(_body_id == "entity_act_truth_dummy",
		"the world body registers under the id the handle names", _body_id)
	_tm.clear_target()


func _teardown() -> void:
	if _tm != null:
		_tm.clear_target()
	if _player != null and is_instance_valid(_player):
		_player.free()
	if _body != null and is_instance_valid(_body):
		_es.unregister_entity(_body, "test")
		_body.free()


func _handle() -> String:
	return "world:entity:%s" % _body_id


func _entry(action: String) -> Dictionary:
	return {"id": "world:" + _body_id, "path": "world/entity:%s" % _body_id,
		"action": action, "disabled": false}


func _targets_body() -> bool:
	var info = _tm.get_current_target()
	# The frame's record answers `node` (a TargetInfo object), or nothing when
	# it is cleared.
	var node = info.get("node") if info != null else null
	return node == _body


func _leg_in_reach_swing() -> void:
	_tm.clear_target()
	_refusals.clear()
	_body.alive = true
	_player.swing_started = true
	var before: int = _player.swings
	var ok: bool = _a11y._activate_world(_entry("Attack Training Dummy"), _player)
	_check(ok, "a swing that starts answers true", str(ok))
	_check(_targets_body(), "the press set the game's target to the body",
		str(_tm.get_current_target()))
	_check(_player.swings == before + 1, "the press asked the player for the swing",
		str(_player.swings - before))
	_check(_refusals.is_empty(), "a swing that starts says nothing about a refusal",
		str(_refusals.size()))


func _leg_refused_swing_still_changed_the_frame() -> void:
	_tm.clear_target()
	_refusals.clear()
	_player.swing_started = false
	var before: int = _player.swings
	# THE DEFECT: on HEAD this answered false while the frame moved to the body.
	var ok: bool = _a11y._activate_world(_entry("Attack Training Dummy"), _player)
	_check(ok, "a refused swing still answers true because it set the frame", str(ok))
	_check(_targets_body(), "the refused swing's frame is on the body",
		str(_tm.get_current_target()))
	_check(_player.swings == before + 1, "the player was still asked for the swing",
		str(_player.swings - before))
	_check(_refusals.size() == 1,
		"the refused swing is spoken ONCE through the cast door", str(_refusals.size()))
	if _refusals.size() == 1:
		# The sentence must be the skill's own, not a string this lane invented.
		var expected := str(_player.basic_attack.cast_refusal(_player, _body))
		_check(expected != "", "the skill refuses the swing at 20 m", expected)
		_check(str(_refusals[0].get("message", "")) == expected,
			"the sentence is the skill's own reach refusal",
			"said='%s' skill='%s'" % [str(_refusals[0].get("message", "")), expected])
		_check(_refusals[0].get("caster", null) == _player,
			"the refusal names the body that pressed")


func _leg_unchanged_press_is_false() -> void:
	# The frame is already on the body (the leg above left it there) and the
	# swing fails again: nothing changed, so the honest answer is false.
	_refusals.clear()
	var ok: bool = _a11y._activate_world(_entry("Attack Training Dummy"), _player)
	_check(not ok, "a press that changes nothing answers false", str(ok))
	_check(_refusals.size() == 1,
		"the second refused press is spoken too, so false is not silence",
		str(_refusals.size()))


func _leg_corpse_refused() -> void:
	_tm.clear_target()
	_refusals.clear()
	_body.alive = false
	var before: int = _player.swings
	var ok: bool = _a11y._activate_world(_entry("Attack Training Dummy"), _player)
	_check(not ok, "a corpse is refused", str(ok))
	_check(not _targets_body(), "no frame is set on a corpse",
		str(_tm.get_current_target()))
	_check(_player.swings == before, "a corpse is never asked for a swing",
		str(_player.swings - before))
	var spoken := ""
	for row in _a11y._pending:
		if String(row.get("text", "")) == str(_a11y.SWING_DEAD_REFUSAL):
			spoken = String(row.get("text", ""))
	_check(spoken == str(_a11y.SWING_DEAD_REFUSAL),
		"the refused corpse says so in the screen reader's own words", spoken)


func _leg_absent_body_refused() -> void:
	_tm.clear_target()
	var entry := {"id": "world:no_such_body", "path": "world/entity:no_such_body",
		"action": "Attack Training Dummy", "disabled": false}
	var ok: bool = _a11y._activate_world(entry, _player)
	_check(not ok, "an absent body is refused", str(ok))
	_check(_tm.get_current_target() == null, "an absent body sets no frame",
		str(_tm.get_current_target()))


func _leg_inspect_sets_the_frame() -> void:
	_tm.clear_target()
	_body.alive = true
	var ok: bool = _a11y._activate_world(_entry("Inspect Training Dummy"), _player)
	_check(ok, "Inspect answers true", str(ok))
	_check(_targets_body(), "Inspect sets the game's target", str(_tm.get_current_target()))


func _leg_outside_the_world_lane() -> void:
	var entry := {"id": "ui:menu", "path": "ui/menu", "action": "Open", "disabled": false}
	var ok: bool = _a11y._activate_world(entry, _player)
	_check(not ok, "a path outside the world lane is refused (negative control)", str(ok))
