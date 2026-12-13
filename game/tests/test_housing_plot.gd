## test_housing_plot.gd - the plot catalog, the deed, and the panel.
##
## The gap this pins: HousingService could sell a plot only if a SCENE had
## called `register_plot` first, ownership lived in memory (a restart forgot
## every deed) and no surface listed a plot at all. What is graded here:
##
##   A. THE CATALOG.  `data/balance/housing_catalog.tres` is a valid record:
##      three plots, each with a real zone, a price and a seat on the globe.
##   B. THE SALE.     Buying takes the price EXACTLY once and writes a deed.
##   C. THE STORE.    A second service instance reading the same DictStore key
##      (a restart in miniature) knows who owns the plot.
##   D. THE REFUSALS. Already yours, already someone else's, one plot to a name,
##      not enough gold, an unknown id -- each answers its own code and sentence.
##   E. THE PANEL.    The built pane lists every authored plot, its Buy button
##      buys through the service, and the status line carries the service's own
##      sentence.
##   F. THE DOOR.     KeybindLaw routes `open_housing` to the `housing` panel on
##      a key nothing else claims.
##
## Run:
##   godot --headless --path game --script res://tests/test_housing_plot.gd
##
## Exit 0 = every leg passed, 1 = a leg failed, 2 = too few legs ran (a compile
## error still exits 0, so the run itself must be graded).
extends SceneTree

const SERVICE_PATH := "res://core/services/housing_service.gd"
const PANEL_PATH := "res://ui/components/housing_ui.gd"
const CATALOG_PATH := "res://data/balance/housing_catalog.tres"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const KeybindLaw = preload("res://core/input/keybind_law.gd")
const MIN_CHECKS: int = 18

var _pass: int = 0
var _fail: int = 0
var _svc: Node = null


## A body with a purse: exactly what `_spend_gold` duck-types.
class Body:
	extends Node
	var entity_id: String = ""
	var gold: int = 0
	signal gold_changed(value)


## The catalog stub. The real read is `DataService.get_housing_catalog()`; a
## `--script` run has no booted DataService, and the service's own seam exists
## for this (`set_service_override`).
class CatalogStub:
	extends RefCounted
	var record = null
	func get_housing_catalog():
		return record


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	print("")
	if _pass + _fail < MIN_CHECKS:
		print("=== HOUSING: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== HOUSING: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== HOUSING: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _body(pid: String, gold: int) -> Node:
	var body := Body.new()
	body.name = "body_" + pid
	body.entity_id = pid
	body.gold = gold
	root.add_child(body)
	return body


func _run() -> void:
	await process_frame

	# --- A. the catalog ----------------------------------------------------
	var record = load(CATALOG_PATH)
	_check(record != null, "the housing catalog record loads", CATALOG_PATH)
	if record == null:
		_finish()
		return
	var problems: Array = record.problems()
	_check(problems.is_empty(), "the record is valid (no fault in any row)",
		"problems=%s" % str(problems))
	_check(record.plots.size() == 3, "it lists three plots",
		"plots=%d ids=%s" % [record.plots.size(), str(record.ids())])
	var zones_ok := true
	var zone_detail := ""
	for row in record.plots:
		var zone_id := str(row.get("zone_id", ""))
		var path := "res://data/zones/%s.tres" % zone_id
		if not ResourceLoader.exists(path):
			zones_ok = false
			zone_detail += " missing:%s" % zone_id
	_check(zones_ok, "every plot names a zone that exists in data/zones",
		zone_detail if zone_detail != "" else "all zones resolve")

	# The service, with the catalog handed in through its own seam.
	var Svc = load(SERVICE_PATH)
	_svc = Svc.new()
	_svc.name = "HousingService"
	root.add_child(_svc)
	await process_frame
	# A shared store keeps a deed from an earlier run; start clean, then hand
	# the catalog back (clear_test_state wipes the seams too).
	DictStore.new().set_kv("housing:owned", {})
	_svc.clear_test_state()
	var stub := CatalogStub.new()
	stub.record = record
	_svc.set_service_override("DataService", stub)

	var plots: Dictionary = _svc.get_plots()
	_check(plots.size() == 3, "the service registers every authored plot",
		"registered=%d" % plots.size())
	var first_id := str(record.plots[0].get("id", ""))
	var first_price := int(record.plots[0].get("price", 0))
	var first_zone := str(record.plots[0].get("zone_id", ""))
	var seat_ok := true
	var seat_detail := ""
	for plot_id in plots:
		var seat_dir: Vector3 = plots[plot_id].get("seat_dir", Vector3.ZERO)
		var center: Vector3 = plots[plot_id].get("center", Vector3.ZERO)
		if absf(seat_dir.length() - 1.0) > 0.001 or absf(center.length() - 20000.0) > 1.0:
			seat_ok = false
			seat_detail += " %s=%s" % [plot_id, str(center)]
	_check(seat_ok, "each plot sits on the globe (a unit seat at the canon radius)",
		seat_detail if seat_detail != "" else "all seats on the 20 km shell")

	# --- B. the sale -------------------------------------------------------
	var alice := _body("housing_alice", first_price + 500)
	var bought: Dictionary = _svc.buy_plot(alice, first_id)
	_check(bool(bought.get("ok", false)), "buy -- the sale completes",
		"sentence='%s'" % str(bought.get("sentence", "")))
	_check(int(alice.gold) == 500, "buy -- the price is taken EXACTLY once",
		"gold=%d price=%d" % [int(alice.gold), first_price])
	var deed: Dictionary = _svc.owned_record(first_id)
	_check(str(deed.get("owner_id", "")) == "housing_alice"
			and str(deed.get("zone_id", "")) == first_zone,
		"buy -- a deed is written with the owner and the zone",
		"deed=%s" % str(deed))
	_check(_svc.owned_by("housing_alice").size() == 1,
		"buy -- the owner holds exactly one deed")

	# --- C. the store (a restart in miniature) -----------------------------
	var second = Svc.new()
	second.name = "HousingServiceRestart"
	root.add_child(second)
	await process_frame
	var stub2 := CatalogStub.new()
	stub2.record = record
	second.set_service_override("DataService", stub2)
	second._load_owned()
	var restarted: Dictionary = second.get_plots()
	_check(str(restarted.get(first_id, {}).get("owner_id", "")) == "housing_alice",
		"restart -- a second instance reads the deed from the store",
		"owner='%s'" % str(restarted.get(first_id, {}).get("owner_id", "")))
	second.queue_free()

	# --- D. the refusals ---------------------------------------------------
	var again: Dictionary = _svc.buy_plot(alice, first_id)
	_check(str(again.get("reason", "")) == "already_yours",
		"refuse -- the same body cannot buy its own deed again",
		"reason='%s'" % str(again.get("reason", "")))
	var second_id := str(record.plots[1].get("id", ""))
	var other: Dictionary = _svc.buy_plot(alice, second_id)
	_check(str(other.get("reason", "")) == "already_owns_plot",
		"refuse -- one plot to a name", "reason='%s'" % str(other.get("reason", "")))
	var bob := _body("housing_bob", 100000)
	var stolen: Dictionary = _svc.buy_plot(bob, first_id)
	_check(str(stolen.get("reason", "")) == "already_owned",
		"refuse -- another body cannot buy an owned plot",
		"reason='%s'" % str(stolen.get("reason", "")))
	var pauper := _body("housing_pauper", 10)
	var poor: Dictionary = _svc.buy_plot(pauper, second_id)
	_check(str(poor.get("reason", "")) == "insufficient_gold"
			and int(pauper.gold) == 10,
		"refuse -- not enough gold, and no gold moves",
		"reason='%s' gold=%d" % [str(poor.get("reason", "")), int(pauper.gold)])
	var unknown: Dictionary = _svc.buy_plot(bob, "plot_no_such_place")
	_check(str(unknown.get("reason", "")) == "unknown_plot"
			and str(unknown.get("sentence", "")) != "",
		"refuse -- an unknown id answers a code AND a sentence",
		"sentence='%s'" % str(unknown.get("sentence", "")))
	_check(str(_svc.owned_record(second_id).get("owner_id", "")) == "",
		"refuse -- a refused sale writes no deed")

	# --- E. the panel ------------------------------------------------------
	var Panel = load(PANEL_PATH)
	_check(Panel != null, "the housing panel script loads", PANEL_PATH)
	var panel = Panel.new() if Panel != null else null
	if panel != null:
		root.add_child(panel)
		await process_frame
		await process_frame
		panel.set_player_body(bob)
		panel.open("housing_bob")
		await process_frame
		panel.refresh()
		await process_frame
		_check(panel.row_count() == 3, "panel -- one row per authored plot",
			"rows=%d" % panel.row_count())
		panel._on_buy_pressed(second_id)
		await process_frame
		var words: String = panel.status_line()
		_check(words.contains("yours for"),
			"panel -- the Buy button buys through the service and says so",
			"status='%s'" % words)
		_check(panel.owned_line().contains(str(record.plots[1].get("display_name", ""))),
			"panel -- the owned line names the plot the body now holds",
			"line='%s'" % panel.owned_line())
		panel.queue_free()

	# --- F. the door -------------------------------------------------------
	_check(KeybindLaw.panel_for("open_housing") == "housing",
		"door -- the law routes 'open_housing' to the 'housing' panel",
		"panel=%s" % KeybindLaw.panel_for("open_housing"))
	_check(KeybindLaw.other_key("open_housing") == KEY_0,
		"door -- 0 is its key", "key=%d" % KeybindLaw.other_key("open_housing"))
	# `owner_of_key` skips SETTINGS rows only, so a row that lives in
	# OTHER_BINDINGS cannot ask it about itself. The law's own two doors answer
	# the real question: the key resolves to ONE action, and the whole table has
	# no duplicate (outside the deliberate SHARED_KEYS shares).
	_check(KeybindLaw.other_action_for_key(KEY_0) == "open_housing",
		"door -- the key resolves to housing and to nothing else",
		"action='%s'" % KeybindLaw.other_action_for_key(KEY_0))
	_check(KeybindLaw.duplicate_keys().is_empty(),
		"door -- no two bindings claim one key",
		"duplicates=%s" % str(KeybindLaw.duplicate_keys()))

	# Leave the shared store clean for the next run.
	DictStore.new().set_kv("housing:owned", {})
	_finish()
