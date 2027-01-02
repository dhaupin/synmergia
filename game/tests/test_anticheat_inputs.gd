## test_anticheat_inputs - T179-SYN-J4AN7
## The anti-cheat detector's INPUTS. Four doors that were written and read by
## nobody (the GM exemption, the agent flag, the idle book, the periodic pass)
## and one check that had no possible producer at all. A clean anti-cheat gate
## has to mean "nothing suspicious happened", not "nothing was ever looked at".
extends SceneTree

var _svc: Node = null
var _perm: Node = null
var _pass: int = 0
var _fail: int = 0


class PermissionStub extends Node:
	var admins: Dictionary = {}

	func is_admin(player_id: String) -> bool:
		return admins.has(player_id)


func _init() -> void:
	_svc = load("res://core/services/anticheat_service.gd").new()
	_svc.name = "AntiCheatUnderTest"
	get_root().add_child(_svc)
	_perm = PermissionStub.new()
	_perm.name = "PermissionStub"
	_perm.admins["gm_seat"] = true
	get_root().add_child(_perm)
	_svc.set_permission_override(_perm)

	_leg_exempt_reports_no_violation()
	_leg_gm_seat_is_exempt_at_birth()
	_leg_agent_flag_upgrades_a_seat()
	_leg_a_long_silence_is_a_break()
	_leg_the_periodic_pass_judges_a_quiet_body()
	_leg_the_dead_check_is_gone()

	print("--- ANTI-CHEAT INPUTS: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(what: String) -> void:
	_pass += 1
	print("  [OK] " + what)


func _bad(what: String) -> void:
	_fail += 1
	print("  [FAIL] " + what)



## One helper so every leg walks the streak the same way.
func _any_violation(player_id: String, velocity: Vector3, frames: int) -> bool:
	var flagged := false
	for _i in frames:
		flagged = _svc.validate_movement(player_id, Vector3.ZERO, velocity, 0.016) or flagged
	return flagged
# 1. The exemption: `validate_movement` returns TRUE for a VIOLATION, so an
#    exempt body must report NONE at any velocity. (The return was already
#    right -- test_anticheat_limits pinned it; what the exemption lacked was a
#    caller to SET it, which leg 2 proves.)
func _leg_exempt_reports_no_violation() -> void:
	_svc.set_movement_exempt("gm_fly", true)
	var fast := Vector3(500.0, 0.0, 500.0)
	# A hard limit reports at a sustained STREAK, so each side walks 40 frames.
	if _any_violation("gm_fly", fast, 40):
		_bad("an exempt body must report NO violation at any velocity")
		return
	# Negative control: the same velocity on a body nobody exempted IS one.
	if not _any_violation("human_fly", fast, 40):
		_bad("a non-exempt body at 500 m/s must report a violation (control)")
		return
	_svc.set_movement_exempt("gm_fly", false)
	if not _any_violation("gm_fly", fast, 40):
		_bad("clearing the exemption must restore the limit")
		return
	_ok("exempt reports no violation (control: the same velocity on a plain body does)")

# 2. A GM seat is exempt at BIRTH: the setter had no caller, so the GM body
#    was validated like a human.
func _leg_gm_seat_is_exempt_at_birth() -> void:
	_svc.register_player("gm_seat")
	if not _svc.is_exempt("gm_seat"):
		_bad("a seat PermissionManager calls admin must be exempt at registration")
		return
	_svc.register_player("plain_seat")
	if _svc.is_exempt("plain_seat"):
		_bad("a plain seat must not be exempt (control)")
		return
	_ok("a GM seat is exempt at birth, a plain seat is not")


# 3. The agent flag. Movement telemetry registers a body before the world says
#    what it is; that implicit seat must not freeze an AGENT as human.
func _leg_agent_flag_upgrades_a_seat() -> void:
	_svc.register_player("agent_seat")  # implicit: human by default
	_svc._on_player_entered_world("agent_seat", {"controller_type": 1})
	var report: Dictionary = _svc.get_player_report("agent_seat")
	if not bool(report.get("is_agent", false)):
		_bad("the world's controller_type must upgrade an implicit seat to AGENT")
		return
	_svc._on_player_entered_world("human_seat", {"controller_type": 0})
	if bool(_svc.get_player_report("human_seat").get("is_agent", true)):
		_bad("a human controller must not be marked an agent (control)")
		return
	_ok("the world signal marks an agent seat, and only an agent seat")


# 4. The idle book had no producer. A silence of at least the idle threshold
#    is a BREAK, recorded once when the body speaks again.
func _leg_a_long_silence_is_a_break() -> void:
	var base := Time.get_ticks_msec()
	_svc.set_test_now_ms(base)
	_svc.set_idle_threshold_ms(60000)
	_svc.register_player("idle_body")
	_svc.record_action("idle_body", "combat_skill")
	_svc.set_test_now_ms(base + 1000)
	_svc.record_action("idle_body", "combat_skill")
	if int(_svc.get_player_report("idle_body").get("breaks_recorded", 0)) != 0:
		_bad("a 1 s gap is not a break (control)")
		return
	_svc.set_test_now_ms(base + 1000 + 120000)
	_svc.record_action("idle_body", "combat_skill")
	if int(_svc.get_player_report("idle_body").get("breaks_recorded", 0)) != 1:
		_bad("a 2 min silence must be recorded as ONE break")
		return
	_ok("a long silence is recorded as a break; a short gap is not")


# 5. The pass. A body that goes quiet still has its last batch judged, and a
#    body with no new telemetry is not re-analysed.
func _leg_the_periodic_pass_judges_a_quiet_body() -> void:
	var base := Time.get_ticks_msec() + 3600000
	_svc.set_test_now_ms(base)
	_svc.set_analysis_interval_ms(1000)
	_svc.register_player("pass_body")
	_svc.record_action("pass_body", "combat_skill")
	# Through the FRAME hook: the pass must be wired into _process, not just
	# callable.
	_svc._process(0.016)
	var prof = _svc._player_profiles["pass_body"]
	if int(prof.last_analysis_ms) != base:
		_bad("the pass must analyze a profile with telemetry and stamp it")
		return
	if int(prof.actions_since_analysis) != 0:
		_bad("the pass must clear the telemetry counter it judged")
		return
	_svc.set_test_now_ms(base + 5000)
	prof.last_analysis_ms = base - 5000  # provable: a stale stamp
	_svc._process(0.016)  # no new telemetry
	if int(prof.last_analysis_ms) != base - 5000:
		_bad("a profile with no new telemetry must not be re-analysed (control)")
		return
	_ok("the pass judges new telemetry and skips a silent profile")


# 6. The response-time check had no possible producer (nothing in this game
#    asks a player a question and times the answer), so it is DELETED with its
#    field -- not fed a number nobody produces.
func _leg_the_dead_check_is_gone() -> void:
	var src := FileAccess.get_file_as_string("res://core/services/anticheat_service.gd")
	if src.is_empty():
		_bad("the service source must be readable for the scan")
		return
	for dead in ["response_time", "_check_response_variance", "_calculate_avg_response"]:
		if src.contains(dead):
			_bad("the dead response-time path must be gone (found '%s')" % dead)
			return
	# Positive control: the checks that DO have a producer are still here.
	for alive in ["_check_perfect_timing", "_check_idle_patterns", "_check_action_rate"]:
		if not src.contains(alive):
			_bad("the live check '%s' must survive the deletion" % alive)
			return
	_ok("the unfeedable check is deleted; the feedable ones survive")
