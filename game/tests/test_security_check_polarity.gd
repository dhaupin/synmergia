extends SceneTree

## The POLARITY of a security check (T0G2W6-SYN-N631A).
##
## `SecurityService` registered four check rules -- teleport_check,
## speed_hack_check, item_duplication_check, input_anomaly_check -- as
## `TOP_WINS, default_allow = false`, while every door read
## `if result.allow == true: report a violation`. Both halves were inverted, so
## neither could ever agree: the engine answered "deny" by default and the door
## turned "allow" into "cheat". A check therefore answered "clean" for every
## input, including a genuine flood -- and `item_duplication_check` had a LIVE
## caller (`InventoryComponent.add_item`), so the blind door was on the pickup
## path of every item in the game.
##
## The rule now answers the engine's own question ("may this action proceed?"):
## the predicate owns the measurement, a fired check DENIES the rule, and the
## door returns a three-state verdict -- cheat / clean / unevaluated -- because
## `false` used to mean both "clean" and "the check could not run".
##
##   L0  the rule is predicate-gated with the arithmetic attached, default allow
##   L1  an add inside the bound is CLEAN and EVALUATED
##   L2  the add that crosses the bound is a CHEAT, and it reports the exploit
##   L2b the refusal leaves ONE admin-facing receipt on the notification wire
##   L3  the LIVE door refuses that add through InventoryComponent.add_item
##   L4  a check that cannot run says so, and does not read as clean
##   L5  the three dead doors are gone (no method, no rule)
##   L6  a permission rule answers from the levels, not from a default
##   L7  an exempt body (a GM) is exempt, not a cheater
##   L8  a non-creation is not applicable, not a violation
##
## Every leg is driven through the real service; L3 additionally through the
## real inventory component, and L2/L4/L7 assert the signal/log state, not just
## a return value.
##
## Run:
##   godot --headless --path . --script res://tests/test_security_check_polarity.gd

const RulesEngineScript = preload("res://core/frame/srv/rules_engine.gd")

const PID_CLEAN := "acct_polarity_clean"
const PID_FLOOD := "acct_polarity_flood"
const PID_LIVE := "acct_polarity_live"
const PID_BLIND := "acct_polarity_blind"
const PID_GM := "acct_polarity_gm"
const PID_RECEIPT := "acct_polarity_receipt"
const PID_GM_CHAIN := "acct_polarity_gm_class"
const PID_ADMIN := "acct_polarity_admin"
const ITEM_ID := "item_event_xp_token"

var _security: Node = null
var _acs: Node = null

var _legs: int = 0
var _checks: int = 0
var _failures: Array = []
var _exploits: Array = []
var _receipts: Array = []
var _bag: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_security = root.get_node_or_null("SecurityService")
	_acs = root.get_node_or_null("AntiCheatService")
	if _security == null or _acs == null:
		_fail("SecurityService / AntiCheatService are not reachable")
		_finish()
		return
	_security.exploit_detected.connect(_on_exploit)

	_leg_rule_is_gated()
	_leg_inside_the_bound_is_clean()
	_leg_crossing_it_is_a_cheat()
	_leg_the_refusal_leaves_an_admin_receipt()
	_leg_the_live_door_refuses()
	_leg_a_blind_check_says_so()
	_leg_the_dead_doors_are_gone()
	_leg_permission_reads_the_levels()
	_leg_an_exempt_body_is_exempt()
	_leg_the_receipt_quotes_the_window_that_fired()
	_leg_a_gm_class_seat_is_exempt()
	_leg_not_applicable_is_not_a_violation()
	_finish()


## A stand-in for a GM seat's entity: `PermissionManager.is_gm` reads the class
## off the REGISTERED body, which is how a live GM seat is known.
class GMSeat extends Node:
	var entity_id: String = ""
	var display_name: String = "GM Probe"
	var character_class: String = ""
	var entity_type: int = 0


## L2c -- the receipt quotes the WINDOW THAT FIRED, never a count it does not
## have. On a live server the receipt read "(0 in 60s)" while 120 creations had
## been refused: the gate branch passed a literal 0 for a per-item count the
## cross-id gate never measured.
func _leg_the_receipt_quotes_the_window_that_fired() -> void:
	_legs += 1
	var Receipt = load("res://core/services/security_receipt.gd")
	var ns: Node = root.get_node_or_null("NotificationService")
	if ns == null:
		_fail("L2c NotificationService is not reachable, so the receipt cannot be observed")
		return
	Receipt.admin_ids_override = [PID_ADMIN]
	ns.notification_sent.connect(_on_notification)
	_receipts.clear()
	Receipt.refusal(PID_RECEIPT, ITEM_ID, 1, 7)
	Receipt.refusal(PID_RECEIPT, ITEM_ID, 1, -1, "gate_denied")
	ns.notification_sent.disconnect(_on_notification)
	var meter := false
	var gate := false
	var zero := false
	for row in _receipts:
		var msg: String = str(row["message"])
		meter = meter or msg.contains("(7 in 60s)")
		gate = gate or msg.contains("gate: gate_denied")
		zero = zero or msg.contains("(0 in 60s)")
	_check(meter, "L2c a meter refusal quotes its own count", "L2c the meter receipt did not quote 7 in 60s: %s" % JSON.stringify(_receipts))
	_check(gate, "L2c a gate refusal names the gate that fired", "L2c the gate receipt did not name the gate: %s" % JSON.stringify(_receipts))
	_check(not zero, "L2c no receipt claims '0 in 60s' for a gate refusal", "L2c a gate refusal still printed a zero per-minute count")


## L7b -- the exemption comes from the ROLE GATE, not from a flag a caller sets:
## a GM-class seat is admin (`PermissionManager`), and the seat's own registration
## marks it exempt -- so a GM's creations write no receipt at all.
func _leg_a_gm_class_seat_is_exempt() -> void:
	_legs += 1
	var es: Node = root.get_node_or_null("EntityService")
	var pm: Node = root.get_node_or_null("PermissionManager")
	var ns: Node = root.get_node_or_null("NotificationService")
	if es == null or pm == null or ns == null:
		_fail("L7b EntityService / PermissionManager / NotificationService are not reachable")
		return
	var body := GMSeat.new()
	body.entity_id = PID_GM_CHAIN
	body.character_class = "gm_human"
	es.register_entity(body, null, PID_GM_CHAIN)
	_check(bool(pm.is_gm(PID_GM_CHAIN)), "L7b a GM-class seat is a GM", "L7b PermissionManager did not read the GM class off the registered body")
	_check(bool(pm.is_admin(PID_GM_CHAIN)), "L7b a GM-class seat is an admin", "L7b the GM class did not grant admin")
	_acs.register_player(PID_GM_CHAIN)
	_check(bool(_acs.is_exempt(PID_GM_CHAIN)), "L7b the seat's own registration exempts it", "L7b register_player left the GM unexempt")
	load("res://core/services/security_receipt.gd").admin_ids_override = [PID_ADMIN]
	ns.notification_sent.connect(_on_notification)
	_receipts.clear()
	var verdict: Dictionary = {}
	for i in int(GameConfig.Security.MAX_ITEMS_PER_MINUTE) + 5:
		verdict = _security.check_item_duplication(PID_GM_CHAIN, ITEM_ID, 1)
	ns.notification_sent.disconnect(_on_notification)
	_check(verdict.get("code", "") == "exempt", "L7b a GM creating items reads exempt", "L7b a GM read %s instead of exempt" % str(verdict.get("code", "")))
	_check(_receipts.is_empty(), "L7b nothing is logged or toasted for a GM", "L7b a GM's creations left %d receipt(s): %s" % [_receipts.size(), JSON.stringify(_receipts)])
	_acs.set_movement_exempt(PID_GM_CHAIN, false)


func _on_exploit(player_id: String, exploit_type: String, _details: Dictionary) -> void:
	_exploits.append({"player": player_id, "type": exploit_type})



# ============================================================================
# LEGS
# ============================================================================

## L0 -- the shape of the rule this round fixed.
func _leg_rule_is_gated() -> void:
	_legs += 1
	var rule: Dictionary = _security._rules_engine.get_rule("item_duplication_check")
	_check(not rule.is_empty(),
			"L0 item_duplication_check is registered",
			"L0 item_duplication_check is not registered at all")
	_check(str(rule.get("resolution", "")) == RulesEngineScript.PREDICATE_GATED,
			"L0 the rule is PREDICATE_GATED, so the measured truth decides",
			"L0 the rule resolves %s, so a scope default (not a measurement) decides" % str(rule.get("resolution", "")))
	_check(bool(rule.get("default_allow", false)),
			"L0 the rule defaults ALLOW: a check that fires is the denial",
			"L0 the rule defaults to deny, so 'allow' can only come from a violation")
	# The predicate must be ATTACHED, or PREDICATE_GATED silently falls back to
	# default_allow and the check reads clean forever (the shape of the bug).
	_check(_security.has_method("_item_duplication_predicate"),
			"L0 the arithmetic predicate exists as one function",
			"L0 the predicate is gone; PREDICATE_GATED would fall back to 'allow'")


## L1 -- an ordinary creation.
func _leg_inside_the_bound_is_clean() -> void:
	_legs += 1
	var verdict: Dictionary = _security.check_item_duplication(PID_CLEAN, ITEM_ID, 1)
	_check(verdict.get("code", "") == "clean",
			"L1 the first creation is clean (code=clean)",
			"L1 the first creation is not clean: %s" % JSON.stringify(verdict))
	_check(bool(verdict.get("evaluated", false)),
			"L1 the verdict says it was EVALUATED",
			"L1 the verdict does not claim to have been evaluated")
	_check(not bool(verdict.get("violation", true)),
			"L1 a clean creation is not a violation",
			"L1 a clean creation reads as a violation")


## L2 -- the bound itself, and the report that rides with it.
func _leg_crossing_it_is_a_cheat() -> void:
	_legs += 1
	var max_per_minute: int = int(GameConfig.Security.MAX_ITEMS_PER_MINUTE)
	_exploits.clear()
	# Inside the bound: every one of these is clean.
	var last_clean: Dictionary = {}
	for i in max_per_minute:
		last_clean = _security.check_item_duplication(PID_FLOOD, ITEM_ID, 1)
	_check(last_clean.get("code", "") == "clean",
			"L2 the %dth creation in the window is still clean (the bound is the bound)" % max_per_minute,
			"L2 the %dth creation already reads %s, so the bound is not what is authored" % [max_per_minute, str(last_clean.get("code", ""))])
	var crossed: Dictionary = _security.check_item_duplication(PID_FLOOD, ITEM_ID, 1)
	_check(crossed.get("code", "") == "cheat",
			"L2 the creation PAST the bound is a cheat (code=cheat)",
			"L2 the creation past the bound reads %s -- the check is still blind" % str(crossed.get("code", "")))
	_check(bool(crossed.get("violation", false)),
			"L2 the verdict says violation",
			"L2 the verdict does not say violation")
	var reported := false
	for row in _exploits:
		if str(row["player"]) == PID_FLOOD and str(row["type"]) == "item_duplication":
			reported = true
	_check(reported,
			"L2 crossing the bound reports exploit_detected(item_duplication), so the moderation chain hears it",
			"L2 a crossing was detected but nothing was reported")


func _on_notification(entity_id: String, notification: Dictionary) -> void:
	var message := str(notification.get("message", ""))
	if message.begins_with("Item duplication refused:"):
		_receipts.append({
			"entity": entity_id,
			"message": message,
			"data": notification.get("data", {}),
		})


## L2b -- the refusal is VISIBLE TO AN ADMIN, not only to a log file.
func _leg_the_refusal_leaves_an_admin_receipt() -> void:
	_legs += 1
	var ns: Node = root.get_node_or_null("NotificationService")
	if ns == null:
		_fail("L2b NotificationService is not reachable, so the admin receipt cannot be observed")
		return
	load("res://core/services/security_receipt.gd").admin_ids_override = [PID_ADMIN]
	ns.notification_sent.connect(_on_notification)
	_receipts.clear()
	for i in int(GameConfig.Security.MAX_ITEMS_PER_MINUTE) + 1:
		_security.check_item_duplication(PID_RECEIPT, ITEM_ID, 1)
	ns.notification_sent.disconnect(_on_notification)
	_check(not _receipts.is_empty(),
		"L2b the refused add leaves an admin-facing receipt",
		"L2b a refused add left NO admin receipt -- an admin cannot see the attempt")
	var named := false
	for row in _receipts:
		var data: Dictionary = row["data"]
		if str(row["entity"]) == PID_ADMIN \
				and str(data.get("player_id", "")) == PID_RECEIPT \
				and str(data.get("item_id", "")) == ITEM_ID:
			named = true
	_check(named,
		"L2b the receipt reaches the ADMIN and names the player and the item",
		"L2b the receipt did not reach the admin with player and item: %s" % JSON.stringify(_receipts))


## L3 -- the live caller: the bag refuses the add the check flagged.
func _leg_the_live_door_refuses() -> void:
	_legs += 1
	var item: Resource = load("res://data/items/%s.tres" % ITEM_ID)
	if item == null:
		_fail("L3 the test item %s does not load, so the live door cannot be driven" % ITEM_ID)
		return
	var host := Node.new()
	host.name = "PolarityHost"
	root.add_child(host)
	var bag := InventoryComponent.new()
	host.add_child(bag)
	bag.set_owner_id(PID_LIVE)

	var max_per_minute: int = int(GameConfig.Security.MAX_ITEMS_PER_MINUTE)
	var refused_at := -1
	for i in max_per_minute + 1:
		if not bag.add_item(item.duplicate(true), 1):
			refused_at = i
			break
	_check(refused_at == max_per_minute,
			"L3 add_item accepts the first %d creations and REFUSES the one past the bound" % max_per_minute,
			"L3 add_item refused at add %d (expected %d) -- the live door does not honour the verdict" % [refused_at, max_per_minute])

	host.queue_free()


## L4 -- "the check could not run" must not read as "clean".
func _leg_a_blind_check_says_so() -> void:
	_legs += 1
	var real_engine: Variant = _security._rules_engine
	_security._rules_engine = RulesEngineScript.new()  # no rules registered
	var verdict: Dictionary = _security.check_item_duplication(PID_BLIND, ITEM_ID, 1)
	_security._rules_engine = real_engine
	_check(verdict.get("code", "") == "unevaluated",
			"L4 a check with no registered rule answers unevaluated",
			"L4 a check with no registered rule answers %s -- it reads as a verdict it never made" % str(verdict.get("code", "")))
	_check(not bool(verdict.get("evaluated", true)),
			"L4 the verdict admits it was NOT evaluated",
			"L4 the verdict claims to have been evaluated while blind")
	_check(not bool(verdict.get("violation", true)),
			"L4 a blind check does not accuse the player",
			"L4 a blind check accuses the player of cheating")


## L5 -- the deletion this round made, pinned so a re-add has to pass a gate.
func _leg_the_dead_doors_are_gone() -> void:
	_legs += 1
	for door in ["check_teleport", "check_movement_speed", "check_input_anomaly"]:
		_check(not _security.has_method(door),
				"L5 %s is gone (it had no caller; AntiCheatService owns the movement law)" % door,
				"L5 %s is back -- wire it to a real door and a test before it ships" % door)
	for rule_id in ["teleport_check", "speed_hack_check", "input_anomaly_check"]:
		_check(_security._rules_engine.get_rule(rule_id).is_empty(),
				"L5 the %s rule is gone with its door" % rule_id,
				"L5 the %s rule is still registered with no door to read it" % rule_id)


## L6 -- the permission rule, an escalation door waiting to happen.
func _leg_permission_reads_the_levels() -> void:
	_legs += 1
	var admin_level: int = int(GameConfig.Security.ADMIN_LEVEL)
	_check(not _security.can_admin(0),
			"L6 a level-0 body is NOT an admin",
			"L6 a level-0 body is reported as an admin -- the door grants everyone")
	_check(not _security.check_permission(admin_level - 1, admin_level),
			"L6 one level short of ADMIN is refused",
			"L6 one level short of ADMIN is permitted")
	_check(_security.check_permission(admin_level, admin_level),
			"L6 a body AT the admin level is permitted",
			"L6 a body at the admin level is refused")


## L7 -- a GM creates items by design (the admin catalog adds through add_item).
func _leg_an_exempt_body_is_exempt() -> void:
	_legs += 1
	_acs.set_movement_exempt(PID_GM, true)
	var verdict: Dictionary = {}
	for i in int(GameConfig.Security.MAX_ITEMS_PER_MINUTE) + 5:
		verdict = _security.check_item_duplication(PID_GM, ITEM_ID, 1)
	_acs.set_movement_exempt(PID_GM, false)
	_check(verdict.get("code", "") == "exempt",
			"L7 an exempt body reads exempt, however many items it creates",
			"L7 an exempt body reads %s -- a GM's admin catalog would be refused" % str(verdict.get("code", "")))
	_check(not bool(verdict.get("violation", true)),
			"L7 an exemption is not a violation",
			"L7 an exempt body is accused of cheating")


## L8 -- a removal is not a creation.
func _leg_not_applicable_is_not_a_violation() -> void:
	_legs += 1
	var verdict: Dictionary = _security.check_item_duplication(PID_CLEAN, ITEM_ID, 0)
	_check(verdict.get("code", "") == "not_applicable",
			"L8 a zero quantity is not_applicable",
			"L8 a zero quantity reads %s" % str(verdict.get("code", "")))
	_check(not bool(verdict.get("violation", true)),
			"L8 a zero quantity is not a violation",
			"L8 a zero quantity is reported as duplication")


# ============================================================================
# HARNESS
# ============================================================================

func _check(condition: bool, ok_msg: String, fail_msg: String) -> void:
	_checks += 1
	if condition:
		print("  ok   %s" % ok_msg)
	else:
		_fail(fail_msg)


func _fail(message: String) -> void:
	_failures.append(message)
	printerr("  FAIL %s" % message)


func _finish() -> void:
	print("=== SECURITY CHECK POLARITY: %d checks, %d failed ===" % [_checks, _failures.size()])
	if _failures.is_empty():
		print("PASS test_security_check_polarity (%d legs, %d checks)" % [_legs, _checks])
		quit(0)
	else:
		print("FAIL test_security_check_polarity (%d legs, %d checks, %d failed)" % [_legs, _checks, _failures.size()])
		quit(1)
