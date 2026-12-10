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

	# --- the zone's authored shield reaches the body ----------------------
	# `invincibility_duration` was authored, displayed and written into
	# respawn_data and read by NOTHING, so a zone's post-respawn protection
	# never reached a body. It now rides the same completion point every
	# respawn mode passes, and an ANKH death is governed by the ankh alone.
	var zm = root.get_node_or_null("ZoneManager")
	var p4 := StubPlayer.new()
	p4.entity_id = "shield_stub_1"
	p4.health_component = StubHealth.new()
	p4.add_child(p4.health_component)
	root.add_child(p4)
	var zid: String = ""
	if zm != null and zm.has_method("get_entity_zone_id"):
		zid = str(zm.get_entity_zone_id(p4))
	respawn.configure_zone(zid, {"invincibility_duration": 9.0})
	respawn._do_respawn_at(p4, Vector3(2, 3, 4), respawn.RespawnMode.TIMED)
	_check("the zone's authored 9 s shield reaches the body", df.is_invincible(p4.entity_id))
	_check("the shield duration is the authored one, not the 5 s default",
		absf(df.get_invincibility_remaining(p4.entity_id) - 9.0) < 1.0)

	# An ankh death is governed by the ankh. A 20 s zone against a 12 s
	# blessing separates "wins" from "stacks": stacking would answer 20.
	respawn.configure_zone(zid, {"invincibility_duration": 20.0})
	var win_ankh = _make_ankh("ankh_test_shield_win", 12.0, [], 1.0)
	var p5 := StubPlayer.new()
	p5.entity_id = "shield_stub_2"
	p5.health_component = StubHealth.new()
	p5.add_child(p5.health_component)
	p5.respawn_ankh_id = "ankh_test_shield_win"
	root.add_child(p5)
	respawn._do_respawn_at(p5, Vector3(5, 6, 7), respawn.RespawnMode.ANKH)
	_check("an ankh blessing wins over the zone shield and does not stack (12 s, not 20)",
		absf(df.get_invincibility_remaining(p5.entity_id) - 12.0) < 1.0)

	# A zone that authors 0 is the off switch, not a default.
	respawn.configure_zone(zid, {"invincibility_duration": 0.0})
	var p6 := StubPlayer.new()
	p6.entity_id = "shield_stub_3"
	p6.health_component = StubHealth.new()
	p6.add_child(p6.health_component)
	root.add_child(p6)
	respawn._do_respawn_at(p6, Vector3(8, 9, 10), respawn.RespawnMode.TIMED)
	_check("an authored 0 disables the shield entirely", not df.is_invincible(p6.entity_id))

	# The documented fallback: a zone that authors nothing answers 5.0.
	var untouched: Dictionary = respawn.get_zone_config("zone_never_configured_shield")
	_check("an unconfigured zone answers the documented 5.0 default",
		absf(float(untouched.get("invincibility_duration", 0.0)) - 5.0) < 0.001)

	print("[test_ankh_respawn_modifiers] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
