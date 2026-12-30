## Regression test: the housing gaps round 108 filled (labs/mvp-status.md).
##
##   A. UPKEEP CHARGE -- a deed carries an upkeep window bought with one period
##      of `upkeep_period_hours` (data/balance/housing_balance.tres). When the
##      housing clock passes it, `upkeep_due` is true and `upkeep_owed` names the
##      plot's own `upkeep_gold` (data/balance/housing_catalog.tres); an overdue
##      plot refuses `build_house` ("upkeep_due"); `pay_upkeep` charges the gold
##      once through `_spend_gold`, extends the deed's `upkeep_paid_until` and
##      persists it; `/payupkeep` is wired in `handle_housing_command`.
##   B. VISITOR LIST -- a non-owner standing on an owned plot is noted
##      (`visit_plot` / `plotinfo`), deduped per visitor, newest first, capped,
##      persisted under "housing:visitors"; the owner is never listed as a
##      visitor and an unowned plot refuses visits.
##
## Run: godot --headless --path . --script res://tests/test_housing_gaps.gd

extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const SVC_PATH := "res://core/services/housing_service.gd"
const PLOT_ID := "plot_hearthstone_meadow"
const OTHER_ID := "plot_saltwind_shelf"


class Body extends Node3D:
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0


var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- HOUSING GAPS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _body(root_node: Node, pid: String, gold: int, shown: String) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = shown
	body.gold = gold
	body.name = "Body_" + pid
	root_node.add_child(body)
	return body


func _run() -> void:
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	if ds == null:
		_fail("DataService autoload missing")
		_finish()
		return
	var Svc = load(SVC_PATH)
	if Svc == null:
		_fail("housing_service.gd did not load")
		_finish()
		return
	# A clean store for the two housing keys this receipt writes.
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	var svc = Svc.new()
	svc.name = "HousingGapsSvc"
	root_node.add_child(svc)
	await process_frame
	svc.clear_test_state()
	svc._ensure_catalog()
	_ok("housing service instance up (catalog read from data/balance)")

	# --- the data: balance clock + plot charges ------------------------------
	var balance = ds.get_housing_balance()
	var catalog = ds.get_housing_catalog()
	if balance == null or catalog == null:
		_fail("housing balance or catalog record missing/invalid")
		_finish()
		return
	var period_h: int = int(balance.upkeep_period_hours)
	var period_sec: int = period_h * 3600
	_check(period_h >= 1, "data/balance/housing_balance.tres carries upkeep_period_hours = %d" % period_h,
		"upkeep_period_hours invalid (%d)" % period_h)
	var row_found: Dictionary = {}
	for row in catalog.plots:
		if str(row.get("id", "")) == PLOT_ID:
			row_found = row
	var charge: int = int(row_found.get("upkeep_gold", 0))
	_check(charge > 0, "the catalog's %s authors an upkeep charge (%d gold)" % [PLOT_ID, charge],
		"catalog plot %s has no upkeep_gold" % PLOT_ID)

	# --- A. purchase starts the upkeep window --------------------------------
	var owner_id := "housing_gaps_owner"
	var owner := _body(root_node, owner_id, 5000, "Owner One")
	var t0: int = 1700000000
	svc.set_test_now(t0)
	_check(not svc.upkeep_due(PLOT_ID), "an unowned plot carries no upkeep due",
		"upkeep due on an unowned plot")
	var bought: Dictionary = svc.buy_plot(owner, PLOT_ID)
	_check(bool(bought.get("ok", false)) and int(owner.gold) == 5000 - 2500,
		"buy_plot buys the deed (2500 gold) through the real door",
		"buy_plot returned %s gold=%d" % [str(bought), int(owner.gold)])
	var deed: Dictionary = svc.owned_record(PLOT_ID)
	_check(int(deed.get("upkeep_paid_until", 0)) == t0 + period_sec,
		"the deed is stamped upkeep_paid_until = bought_at + %d h" % period_h,
		"deed upkeep_paid_until=%d, expected %d" % [int(deed.get("upkeep_paid_until", 0)), t0 + period_sec])
	_check(not svc.upkeep_due(PLOT_ID) and svc.upkeep_owed(PLOT_ID) == 0,
		"a fresh deed is paid up: upkeep_due false, upkeep_owed 0",
		"fresh deed shows upkeep due=%s owed=%d" % [str(svc.upkeep_due(PLOT_ID)), svc.upkeep_owed(PLOT_ID)])
	var early_pay: Dictionary = svc.pay_upkeep(owner, PLOT_ID)
	_check(str(early_pay.get("reason", "")) == "not_due" and int(owner.gold) == 2500,
		"pay_upkeep while paid up is refused \"not_due\" and takes no gold",
		"early pay_upkeep: %s gold=%d" % [str(early_pay), int(owner.gold)])

	# --- the clock passes the window ------------------------------------------
	svc.advance_test_clock(period_sec - 1)
	_check(not svc.upkeep_due(PLOT_ID), "one second before the window ends upkeep is not due yet",
		"upkeep due early")
	svc.advance_test_clock(1)
	_check(svc.upkeep_due(PLOT_ID) and svc.upkeep_owed(PLOT_ID) == charge,
		"at upkeep_paid_until upkeep_due is true and upkeep_owed is the plot's %d gold" % charge,
		"due=%s owed=%d" % [str(svc.upkeep_due(PLOT_ID)), svc.upkeep_owed(PLOT_ID)])

	# --- an overdue plot refuses build_house ----------------------------------
	var gold_before_build: int = int(owner.gold)
	owner.gold = 5000
	var blocked: Dictionary = svc.build_house(owner, PLOT_ID)
	_check(not bool(blocked.get("ok", true)) and str(blocked.get("reason", "")) == "upkeep_due",
		"build_house on an overdue plot is refused \"upkeep_due\"",
		"build_house on overdue plot: %s" % str(blocked))
	_check(int(owner.gold) == 5000, "the refused build spent no gold",
		"the refused build moved gold to %d" % int(owner.gold))
	owner.gold = gold_before_build

	# --- pay_upkeep: wrong body / poor purse / the real payment --------------
	var stranger := _body(root_node, "housing_gaps_stranger", 999, "Stranger")
	_check(str(svc.pay_upkeep(stranger, PLOT_ID).get("reason", "")) == "not_owner"
			and int(stranger.gold) == 999,
		"pay_upkeep by a non-owner is refused \"not_owner\" and takes no gold",
		"stranger pay_upkeep: %s" % str(svc.pay_upkeep(stranger, PLOT_ID)))
	var broke_body := _body(root_node, owner_id, 10, "Owner One")
	_check(str(svc.pay_upkeep(broke_body, PLOT_ID).get("reason", "")) == "insufficient_gold"
			and int(broke_body.gold) == 10 and svc.upkeep_due(PLOT_ID),
		"pay_upkeep with too little gold is refused \"insufficient_gold\"; the upkeep stays due",
		"poor pay_upkeep: gold=%d due=%s" % [int(broke_body.gold), str(svc.upkeep_due(PLOT_ID))])
	var paid_events: Array = []
	var on_paid := func(pid, plot_id, amount): paid_events.append("%s:%s:%d" % [str(pid), str(plot_id), int(amount)])
	svc.upkeep_paid.connect(on_paid)
	var now_before_pay: int = svc._now()
	var gold_before_pay: int = int(owner.gold)
	var paid: Dictionary = svc.pay_upkeep(owner, PLOT_ID)
	if svc.upkeep_paid.is_connected(on_paid):
		svc.upkeep_paid.disconnect(on_paid)
	_check(bool(paid.get("ok", false)) and int(paid.get("amount", 0)) == charge
			and int(owner.gold) == gold_before_pay - charge,
		"pay_upkeep charges exactly %d gold through the purse" % charge,
		"pay_upkeep: %s gold %d -> %d" % [str(paid), gold_before_pay, int(owner.gold)])
	var deed_after: Dictionary = svc.owned_record(PLOT_ID)
	_check(int(deed_after.get("upkeep_paid_until", 0)) == now_before_pay + period_sec
			and not svc.upkeep_due(PLOT_ID),
		"the deed's upkeep_paid_until moves to now + %d h and the plot is paid up" % period_h,
		"paid_until=%d expected %d due=%s" % [int(deed_after.get("upkeep_paid_until", 0)),
			now_before_pay + period_sec, str(svc.upkeep_due(PLOT_ID))])
	_check(paid_events == ["%s:%s:%d" % [owner_id, PLOT_ID, charge]],
		"upkeep_paid fired once with the payer, plot and amount",
		"upkeep_paid events: %s" % str(paid_events))
	_check(str(svc.pay_upkeep(owner, PLOT_ID).get("reason", "")) == "not_due",
		"a second pay_upkeep right after paying is refused \"not_due\"",
		"second pay_upkeep after payment: %s" % str(svc.pay_upkeep(owner, PLOT_ID)))
	# The paid-up plot builds again (it reaches the gold gate, not upkeep_due).
	var after_pay_build: Dictionary = svc.build_house(_body(root_node, owner_id, 0, "Owner One"), PLOT_ID)
	_check(not bool(after_pay_build.get("ok", true)) and str(after_pay_build.get("reason", "")) == "insufficient_gold",
		"once paid up, build_house passes the upkeep gate and reaches the gold gate",
		"paid-up build_house returned %s" % str(after_pay_build))

	# --- persisted: a restarted service reads the same upkeep clock ----------
	var restart = Svc.new()
	restart.name = "HousingGapsRestart"
	root_node.add_child(restart)
	await process_frame
	restart.set_test_now(svc._now())
	var restarted_deed: Dictionary = restart.owned_record(PLOT_ID)
	_check(int(restarted_deed.get("upkeep_paid_until", 0)) == now_before_pay + period_sec
			and not restart.upkeep_due(PLOT_ID),
		"a restarted service reads the paid-up deed from the store (upkeep not due)",
		"restarted deed=%s due=%s" % [str(restarted_deed), str(restart.upkeep_due(PLOT_ID))])
	restart.advance_test_clock(period_sec)
	_check(restart.upkeep_due(PLOT_ID),
		"the restarted service sees the next period fall due on the same clock",
		"restarted service missed the due period")

	# --- B. visitor list ------------------------------------------------------
	var visitor := _body(root_node, "housing_gaps_visitor", 0, "Visitor Mira")
	var visitor2 := _body(root_node, "housing_gaps_visitor2", 0, "Visitor Tomas")
	_check(str(svc.visit_plot(owner, PLOT_ID).get("reason", "")) == "own_plot",
		"the owner visiting their own plot is refused \"own_plot\"",
		"owner visit_plot returned %s" % str(svc.visit_plot(owner, PLOT_ID)))
	var visits: Array = []
	var on_visit := func(plot_id, vid): visits.append("%s:%s" % [str(plot_id), str(vid)])
	svc.plot_visited.connect(on_visit)
	var v1: Dictionary = svc.visit_plot(visitor, PLOT_ID)
	var v1_again: Dictionary = svc.visit_plot(visitor, PLOT_ID)
	if svc.plot_visited.is_connected(on_visit):
		svc.plot_visited.disconnect(on_visit)
	_check(visits == ["%s:housing_gaps_visitor" % PLOT_ID, "%s:housing_gaps_visitor" % PLOT_ID],
		"plot_visited fired for each recorded visit (%d)" % visits.size(),
		"plot_visited events: %s" % str(visits))
	_check(bool(v1.get("ok", false)) and bool(v1_again.get("ok", false)),
		"a non-owner's visit_plot on an owned plot is recorded",
		"visitor visit_plot returned %s / %s" % [str(v1), str(v1_again)])
	_check(svc.visitor_count(PLOT_ID) == 1,
		"the same visitor twice is listed once (deduped)",
		"visitor_count after a repeat visit = %d" % svc.visitor_count(PLOT_ID))
	var listed1: Array = svc.visitors_for(PLOT_ID)
	_check(listed1.size() == 1 and str(listed1[0].get("visitor_id", "")) == "housing_gaps_visitor"
			and str(listed1[0].get("visitor_name", "")) == "Visitor Mira",
		"visitors_for names the visitor by the display name the body carries",
		"visitors_for: %s" % str(listed1))
	svc.visit_plot(visitor2, PLOT_ID)
	var listed2: Array = svc.visitors_for(PLOT_ID)
	_check(listed2.size() == 2 and str(listed2[0].get("visitor_id", "")) == "housing_gaps_visitor2",
		"visitors_for lists the newest visitor first",
		"visitors_for order: %s" % str(listed2))
	var unowned_visit: Dictionary = svc.visit_plot(visitor, OTHER_ID)
	_check(str(unowned_visit.get("reason", "")) == "unowned" and svc.visitor_count(OTHER_ID) == 0,
		"visiting an unowned plot is refused \"unowned\" and records nothing",
		"unowned visit returned %s count=%d" % [str(unowned_visit), svc.visitor_count(OTHER_ID)])
	# The owner is never stamped into their own visitor list by the command door.
	svc.note_visitor(PLOT_ID, owner_id, "Owner One")
	_check(svc.visitor_count(PLOT_ID) == 2,
		"note_visitor refuses the owner (still 2 visitors)",
		"note_visitor let the owner in: count=%d" % svc.visitor_count(PLOT_ID))

	# --- persisted: the visitor list survives a restart ----------------------
	var restart2 = Svc.new()
	restart2.name = "HousingGapsRestartVisitors"
	root_node.add_child(restart2)
	await process_frame
	var restarted_visitors: Array = restart2.visitors_for(PLOT_ID)
	_check(restarted_visitors.size() == 2
			and str(restarted_visitors[0].get("visitor_id", "")) == "housing_gaps_visitor2"
			and str(restarted_visitors[1].get("visitor_id", "")) == "housing_gaps_visitor",
		"a restarted service reads the same visitor list (newest first)",
		"restarted visitors: %s" % str(restarted_visitors))
	root_node.remove_child(restart2)
	restart2.free()

	# --- clean up -------------------------------------------------------------
	root_node.remove_child(restart)
	restart.free()
	root_node.remove_child(svc)
	svc.free()
	for n in [owner, stranger, broke_body, visitor, visitor2]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	_finish()
