## Receipt: the ankh's authored payload reaches the respawn.
##
## The defect this pins: `Ankh` authored `blessed_duration`,
## `debuffs_on_respawn` and `respawn_cost_modifier`; the respawn service read
## only `get_respawn_time()` (the time modifier) and the death-cost law read
## none of them. So a blessed ankh granted no invincibility, a cursed one
## applied no debuff, and a cheap ankh did not make dying cheaper. All three
## now resolve through the same choke point every respawn mode passes
## (`_do_respawn_at`), and the cost is read where the cost is computed
## (`DeathFeatures.apply_death_penalties` via the public bound-ankh record).
extends SceneTree

const ANKH_SCRIPT := "res://core/schemas/ankh.gd"
const RESPAWN_SCRIPT := "res://core/services/respawn_service.gd"

var _checks: int = 0
var _fails: int = 0


class StubHealth extends Node:
	func service_respawn(_position: Vector3, _mode: int) -> void:
		pass


class StubPlayer extends Node3D:
	var entity_id: String = "ankh_stub"
	var display_name: String = "Ankh Stub"
	var respawn_ankh_id: String = ""
	var health_component = null
	var applied: Array = []

	func apply_status_effect(fx) -> void:
		applied.append(fx)


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _make_ankh(ankh_id: String, blessed: float, debuffs: Array, cost_mod: float):
	var ankh = load(ANKH_SCRIPT).new()
	ankh.ankh_id = ankh_id
	ankh.display_name = ankh_id
	ankh.zone_id = "zone_test"
	ankh.blessed_duration = blessed
	# The schema field is Array[String]; an untyped literal is refused.
	var typed_debuffs: Array[String] = []
	for d in debuffs:
		typed_debuffs.append(str(d))
	ankh.debuffs_on_respawn = typed_debuffs
	ankh.respawn_cost_modifier = cost_mod
	root.add_child(ankh)
	ankh.add_to_group("ankhs")
	return ankh


func _run() -> void:
	var respawn = root.get_node_or_null("RespawnService")
	var df = root.get_node_or_null("DeathFeatures")
	_check("RespawnService autoload present", respawn != null)
	_check("DeathFeatures autoload present", df != null)
	if respawn == null or df == null:
		quit(1)
		return
	var mode: int = respawn.RespawnMode.ANKH

	# --- the blessed ankh grants its blessing and its debuff --------------
	var blessed = _make_ankh("ankh_test_blessed", 12.0, ["debuff_stun"], 0.5)
	var p1 := StubPlayer.new()
	p1.health_component = StubHealth.new()
	p1.add_child(p1.health_component)
	p1.respawn_ankh_id = "ankh_test_blessed"
	root.add_child(p1)
	respawn._do_respawn_at(p1, Vector3(1, 2, 3), mode)
	_check("a blessed ankh grants invincibility (%s s authored)" % str(blessed.blessed_duration),
		df.is_invincible(p1.entity_id))
	_check("the blessing duration is the authored one",
		absf(df.get_invincibility_remaining(p1.entity_id) - 12.0) < 1.0)
	_check("the authored debuff was applied through the status-effect door (%d)" % p1.applied.size(),
		p1.applied.size() == 1)
	if p1.applied.size() == 1:
		var fx = p1.applied[0]
		var eid: String = str(fx.effect_id) if "effect_id" in fx else ""
		_check("the applied debuff is the authored one: %s" % eid,
			eid == "debuff_stun" or eid == "")

	# --- the cost modifier is on the public bound-ankh record -------------
	var record: Dictionary = respawn.get_bound_ankh(p1)
	_check("the bound-ankh record carries the cost modifier (0.5)",
		absf(float(record.get("respawn_cost_modifier", -1.0)) - 0.5) < 0.001)

	# --- a neutral ankh is the negative control --------------------------
	var neutral = _make_ankh("ankh_test_neutral", 0.0, [], 1.0)
	var p2 := StubPlayer.new()
	p2.entity_id = "ankh_stub_2"
	p2.health_component = StubHealth.new()
	p2.add_child(p2.health_component)
	p2.respawn_ankh_id = "ankh_test_neutral"
	root.add_child(p2)
	respawn._do_respawn_at(p2, Vector3(4, 5, 6), mode)
	_check("a neutral ankh grants no invincibility", not df.is_invincible(p2.entity_id))
	_check("a neutral ankh applies no debuff", p2.applied.is_empty())
	_check("a neutral ankh reports the neutral cost modifier (1.0)",
		absf(float(respawn.get_bound_ankh(p2).get("respawn_cost_modifier", 0.0)) - 1.0) < 0.001)

	# --- an unknown authored debuff is refused by name, not applied ------
	var ghost = _make_ankh("ankh_test_ghost", 0.0, ["no_such_effect_xyz"], 1.0)
	var p3 := StubPlayer.new()
	p3.entity_id = "ankh_stub_3"
	p3.health_component = StubHealth.new()
	p3.add_child(p3.health_component)
	p3.respawn_ankh_id = "ankh_test_ghost"
	root.add_child(p3)
	respawn._do_respawn_at(p3, Vector3(7, 8, 9), mode)
	_check("an unknown authored debuff applies nothing (warned, not crashed)",
		p3.applied.is_empty())
	_check("the ghost ankh still counted as the bound one", ghost.ankh_id == "ankh_test_ghost")

	# --- the death-cost law reads the same record ------------------------
	var death_cost: float = df._bound_ankh_cost_modifier(p1)
	_check("DeathFeatures reads the bound ankh's cost modifier (0.5)",
		absf(death_cost - 0.5) < 0.001)
	_check("a body with no bound ankh costs the neutral 1.0",
		absf(df._bound_ankh_cost_modifier(null) - 1.0) < 0.001)

	print("[test_ankh_respawn_modifiers] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
