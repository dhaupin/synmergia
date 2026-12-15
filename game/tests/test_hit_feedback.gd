## test_hit_feedback -- a landed blow is visible and audible, once.
##
## What a hit did BEFORE this round, measured: `damage_dealt` drew a floating
## number and a combat-log row (the bridge has existed since the planar
## retirement), and NOTHING was heard -- `AudioService` shipped three UI /
## ambience sounds and no impact, and no combat listener called it.
##
## The legs pin the half that was missing and the half that already worked:
##   - one blow -> exactly one number carrying the RESOLVED amount, and exactly
##     one positional impact sound at the body that took it
##   - a crit -> one number and the crit voice (never two numbers, never both
##     voices)
##   - a same-frame burst -> every number, ONE sound (a four-hit burst is one
##     blow to the ear)
##   - a zero/absorbed blow -> nothing at all
##   - a hit 100 m away -> the number, no sound (the ears localize)
##
## The bodies are spawned with `alert = false`: an engaged wolf swings back,
## and a second body's damage would pollute every count in this file (it did,
## on the first run: "one blow drew two numbers", one of them the hero's).
##
## The impact sounds are generated data (`scripts/gen_combat_audio.py`), so the
## assertion reads `AudioService.recent_plays()` -- the service's own record of
## what it was asked to play -- rather than a player node's private state.
extends SceneTree

const BridgeScript = preload("res://ui/hud/combat_feedback_bridge.gd")
const ZONE: String = "zone_starter_plains"
## The bridge's own window is 70 ms; a gap larger than that is what makes a
## burst a burst rather than a continuation of the previous leg.
const GAP_MS: int = 120

var _pass: int = 0
var _fail: int = 0
var _bridge: Node = null
var _dn: Node = null
var _audio: Node = null
var _hero = null
var _target = null
var _reported: int = -1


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


## The amount the body itself reported for the last blow -- the truth the number
## must carry, rather than the amount the caller asked for.
func _on_target_damage(_source, _body, amount: int, _type: String, _crit: bool = false) -> void:
	_reported = amount


## The DAMAGE floats only. A regenerating body emits `heal_dealt` every tick and
## the bridge draws those as "+1" -- measured: ten of them arrived inside one
## crit leg and made "one blow" read as eleven. This gate grades damage, so it
## filters by the float's own authored type.
func _numbers() -> Array:
	var out: Array = []
	for n in _dn.get("_active_numbers"):
		var label = n.get("label", null)
		if label == null:
			continue
		# A heal reads "+N", a reward "+N XP"; a damage float is a bare or
		# "CRIT! "-prefixed number. The authored TYPE is the school
		# ("physical"), not a category, so the text is the honest filter.
		if str(label.text).begins_with("+"):
			continue
		out.append(n)
	return out


func _clear_numbers() -> void:
	_dn.get("_active_numbers").clear()


func _plays() -> int:
	return _audio.recent_plays().size()


func _last_play() -> Dictionary:
	var plays: Array = _audio.recent_plays()
	return plays[plays.size() - 1] if plays.size() > 0 else {}


func _wait_gap() -> void:
	await create_timer(float(GAP_MS) / 1000.0).timeout


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var pm = root.get_node_or_null("PlayerManager")
	_audio = root.get_node_or_null("AudioService")
	if not _check(svc != null and pm != null and _audio != null,
			"SpawnService + PlayerManager + AudioService are up"):
		_finish()
		return

	# A camera, because the floating text unprojects through one. It must FACE the
	# dummies: DamageNumbers now draws nothing for a body behind the camera plane
	# (an unprojected point there is mirrored, so the number would float in front
	# of the player for an enemy at their back). Measured with a default-yaw
	# camera at the origin: both dummies sat on the near plane and no number drew.
	var cam := Camera3D.new()
	cam.current = true
	root.add_child(cam)
	cam.look_at_from_position(Vector3(3.0, 8.0, 12.0), Vector3(3.0, 0.0, 0.0), Vector3.UP)
	await process_frame

	# The face the real game uses: the bridge is installed the way HudLayer
	# installs it, on a CanvasLayer, without the rest of the HUD.
	var hud := CanvasLayer.new()
	hud.name = "HudLayer"
	root.add_child(hud)
	_bridge = BridgeScript.new()
	_bridge.name = "CombatFeedbackBridge"
	hud.add_child(_bridge)
	_bridge.bind(hud)
	_dn = hud.get_node_or_null("DamageNumbers")
	if not _check(_dn != null, "the bridge builds its DamageNumbers on the HUD"):
		_finish()
		return

	# The TARGETS are dummies: a real wolf swings back the moment it is hit, and
	# its retaliation drew the extra numbers that made "one blow" read as three
	# (measured). A dummy has no AI brain, so the only damage in this file is
	# the damage this file deals.
	# The hero is a dummy too: a wolf `local_player` still runs its AI brain and
	# attacked the target by itself (measured: eleven numbers after one crit).
	_hero = svc.spawn_enemy_direct("training_dummy", Vector3(2.0, 0.0, 0.0), ZONE, 1, -1, false)
	_target = svc.spawn_enemy_direct("training_dummy", Vector3(4.0, 0.0, 0.0), ZONE, 1, -1, false)
	if not _check(_hero != null and _target != null, "the local body and the target body are spawned"):
		_finish()
		return
	pm.set_local_player(_hero)
	_check(str(pm.get_local_player_id()) == str(_hero.entity_id),
		"the hero is the local player", str(_hero.entity_id))
	_target.damage_dealt.connect(_on_target_damage)
	await process_frame

	# -- 1. one blow -----------------------------------------------------------
	_clear_numbers()
	await _wait_gap()
	var before_plays: int = _plays()
	var hp_before: int = int(_target.current_health)
	_reported = -1
	var applied: int = int(_target.take_damage(20, _hero))
	await process_frame
	var numbers := _numbers()
	_check(_reported > 0 and int(_target.current_health) <= hp_before,
		"the blow landed for its resolved amount", "requested=20 applied=%d hp %d->%d" % [
			_reported, hp_before, int(_target.current_health)])
	_check(numbers.size() == 1, "exactly one number for one blow",
		"numbers=%d" % numbers.size())
	var label = numbers[0].get("label", null) if numbers.size() > 0 else null
	_check(label != null and str(label.text) == str(_reported),
		"the number carries the amount the body reported", "text='%s' reported=%d" % [
			str(label.text) if label != null else "<none>", _reported])
	_check(_plays() == before_plays + 1, "exactly one sound for one blow",
		"plays %d -> %d" % [before_plays, _plays()])
	var play := _last_play()
	_check(str(play.get("sound", "")) == "hit_land",
		"the blow uses the normal impact voice", str(play.get("sound", "")))
	_check(bool(play.get("positional", false)) and play.get("position", null) is Vector3
			and (play.get("position") as Vector3).distance_to(_target.global_position) < 0.01,
		"the sound is placed at the body that took it", str(play.get("position", "null")))

	# -- 2. a crit -------------------------------------------------------------
	_clear_numbers()
	await _wait_gap()
	var before_crit_plays: int = _plays()
	_target.take_damage(20, _hero, "physical", true)
	await process_frame
	var crit_numbers := _numbers()
	_check(crit_numbers.size() == 1, "a crit draws one number, not two",
		"numbers=%d" % crit_numbers.size())
	_check(crit_numbers.size() > 0 and bool(crit_numbers[0].get("is_crit", false)),
		"the crit number is marked critical")
	_check(_plays() == before_crit_plays + 1 and str(_last_play().get("sound", "")) == "hit_crit",
		"the crit has its own voice", "plays %d -> %d sound='%s'" % [
			before_crit_plays, _plays(), str(_last_play().get("sound", ""))])

	# -- 3. a same-frame burst -------------------------------------------------
	# Four blows inside one frame, after the window has cleared: four numbers,
	# ONE sound.
	_clear_numbers()
	await _wait_gap()
	var before_burst_plays: int = _plays()
	for i in 4:
		_target.take_damage(5, _hero)
	await process_frame
	_check(_numbers().size() == 4, "a four-hit burst draws four numbers",
		"numbers=%d" % _numbers().size())
	_check(_plays() == before_burst_plays + 1, "a four-hit burst makes one sound",
		"plays %d -> %d" % [before_burst_plays, _plays()])

	# -- 4. nothing for nothing ------------------------------------------------
	_clear_numbers()
	await _wait_gap()
	var before_zero_plays: int = _plays()
	var zero := int(_target.take_damage(0, _hero))
	await process_frame
	_check(zero == 0, "a zero blow resolves to zero", "applied=%d" % zero)
	_check(_numbers().is_empty(), "a zero blow draws no number",
		"numbers=%d" % _numbers().size())
	_check(_plays() == before_zero_plays, "a zero blow makes no sound",
		"plays %d -> %d" % [before_zero_plays, _plays()])

	# -- 4b. the bridge's own guard --------------------------------------------
	# `take_damage(0)` never reaches the hub (the body returns before emitting),
	# so leg 4 proves the BODY stays quiet. A zero-amount event from any other
	# path would still be drawn as "0" if the bridge did not guard, so one event
	# is emitted straight at the hub here -- the only place the guard is visible.
	var hub = root.get_node_or_null("EventHub")
	if _check(hub != null, "EventHub is up"):
		_clear_numbers()
		await _wait_gap()
		var before_guard_plays: int = _plays()
		hub.damage_dealt.emit(_hero, _target, 0, "physical", false)
		await process_frame
		_check(_numbers().is_empty(), "a zero-amount event draws no number at the bridge")
		_check(_plays() == before_guard_plays, "a zero-amount event makes no sound at the bridge")

	# -- 5. the ears localize --------------------------------------------------
	var far = svc.spawn_enemy_direct("training_dummy", Vector3(104.0, 0.0, 0.0), ZONE, 1, -1, false)
	if _check(far != null, "a body 100 m out is spawned"):
		_clear_numbers()
		await _wait_gap()
		var before_far_plays: int = _plays()
		far.take_damage(15, _hero)
		await process_frame
		_check(_numbers().size() == 1, "a far hit still draws its number",
			"numbers=%d" % _numbers().size())
		_check(_plays() == before_far_plays, "a far hit makes no sound",
			"plays stayed %d" % before_far_plays)

	# -- 6. the asset is real data --------------------------------------------
	for path in ["res://audio/hit_land.wav", "res://audio/hit_crit.wav"]:
		_check(ResourceLoader.exists(path), "the impact sound ships as data: %s" % path)

	_finish()


func _finish() -> void:
	if _target != null and is_instance_valid(_target) and _target.damage_dealt.is_connected(_on_target_damage):
		_target.damage_dealt.disconnect(_on_target_damage)
	print("test_hit_feedback: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
