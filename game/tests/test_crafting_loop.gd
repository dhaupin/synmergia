## test_crafting_loop.gd -- the forge loop a player can actually act on.
##
## `probe_crafting` already proves the gate chain (unknown recipe, no partial
## consumes, bill arithmetic, data defect, provenance, citizen symmetry).
## This gate proves the parts a player meets:
##   1. a refusal NAMES what is short (item, need, have), not just "missing";
##   2. a deterministic recipe consumes its bill and lands the product;
##   3. the product resolves as real data (so the bag entry is usable);
##   4. a FULL bag refuses BEFORE the forge eats the inputs -- the old order
##      consumed the ore and dropped a failed grant while answering ok;
##   5. a wing output lands in the bag; a beast still rides the ledger.
extends SceneTree

var _checks: int = 0
var _fails: int = 0


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])


func _count_id(bag, item_id: String) -> int:
	var total := 0
	for slot in bag._inventory:
		if slot != null and str(slot.id) == item_id:
			total += maxi(1, int(slot.current_stack))
	return total


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	# A run that graded nothing must never exit 0: the first version of this
	# gate died on a parse error in a dependency and the runner called it a
	# pass with zero checks.
	if _checks == 0:
		print("FAIL: no checks ran (the world or a dependency did not load)")
		quit(2)
		return
	quit(0 if _fails == 0 else 1)


## The crafter's body (the level gate reads EntityService, not a local int).
func _body(pid: String, level: int) -> Node:
	var BodyScript = load("res://entities/player/player_base.gd")
	var body = BodyScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	var es = root.get_node_or_null("EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(body, null, pid)
	return body


func _run() -> void:
	var cs = root.get_node_or_null("CraftingService")
	var inv_svc = root.get_node_or_null("InventoryService")
	var ds = root.get_node_or_null("DataService")
	if cs == null or inv_svc == null or ds == null:
		_check("the forge, the purse and the catalog are booted", false,
			"crafting=%s inventory=%s data=%s" % [str(cs != null), str(inv_svc != null), str(ds != null)])
		return
	var InvComp = load("res://core/components/inventory_component.gd")
	_check("the inventory component compiles (a bag can be made)",
		InvComp != null, "inventory_component.gd load")

	# ---- 1. an unknown recipe is refused by name, nothing eaten --------
	var fresh = InvComp.new()
	fresh.set_owner_id("craft_loop_a")
	inv_svc.register_inventory("craft_loop_a", fresh)
	fresh.add_item(ds.get_item("res_iron_ore"), 4)
	var unknown: Dictionary = cs.craft("craft_loop_a", "recipe_not_a_recipe")
	_check("an unknown recipe refuses by name and eats nothing",
		not bool(unknown.get("ok", true)) and str(unknown.get("reason", "")) == "unknown_recipe"
			and _count_id(fresh, "res_iron_ore") == 4,
		"reason='%s' ore=%d" % [str(unknown.get("reason", "")), _count_id(fresh, "res_iron_ore")])

	# ---- 2. a short purse NAMES the shortfall --------------------------
	var short_bag = InvComp.new()
	short_bag.set_owner_id("craft_loop_b")
	inv_svc.register_inventory("craft_loop_b", short_bag)
	short_bag.add_item(ds.get_item("res_iron_ore"), 1)
	var short: Dictionary = cs.craft("craft_loop_b", "recipe_iron_ingot")
	var short_row: Dictionary = {}
	var short_results: Array = short.get("results", [])
	if not short_results.is_empty():
		short_row = short_results[0]
	var short_missing: Array = short_row.get("missing", [])
	var named: Dictionary = short_missing[0] if not short_missing.is_empty() else {}
	_check("a short purse refuses missing_inputs AND names the item, need and have",
		str(short_row.get("reason", "")) == "missing_inputs"
			and str(named.get("item_id", "")) == "res_iron_ore"
			and int(named.get("need", 0)) == 2 and int(named.get("have", -1)) == 1,
		"reason='%s' missing=%s" % [str(short_row.get("reason", "")), str(short_missing)])
	_check("a short purse leaves the purse untouched (no partial eats)",
		_count_id(short_bag, "res_iron_ore") == 1 and _count_id(short_bag, "res_iron_ingot") == 0,
		"ore=%d ingot=%d" % [_count_id(short_bag, "res_iron_ore"), _count_id(short_bag, "res_iron_ingot")])

	# ---- 3. a deterministic craft: bill out, product in ----------------
	# The reed authors required_level 2, so the loop registers a body the
	# level gate can read (an unresolved level is a refusal, not a pass).
	_body("craft_loop_c", 2)
	var loop = InvComp.new()
	loop.set_owner_id("craft_loop_c")
	inv_svc.register_inventory("craft_loop_c", loop)
	loop.add_item(ds.get_item("res_timber"), 1)
	var reed: Dictionary = cs.craft("craft_loop_c", "recipe_reed_breather")
	_check("the reed breather (failure_rate 0.0) consumes its bill and lands the product",
		bool(reed.get("ok", false)) and int(reed.get("crafted", 0)) == 1
			and _count_id(loop, "res_timber") == 0 and _count_id(loop, "acc_breather_reed") == 1,
		"ok=%s crafted=%d timber=%d breather=%d" % [
			str(reed.get("ok", false)), int(reed.get("crafted", 0)),
			_count_id(loop, "res_timber"), _count_id(loop, "acc_breather_reed")])

	# ---- 4. the product resolves as real data --------------------------
	var product = ds.get_item("acc_breather_reed")
	_check("the product resolves as data with a name and a usable slot shape",
		product != null and str(product.display_name) != ""
			and int(product.stack_size) >= 1 and str(product.id) == "acc_breather_reed",
		"item=%s name='%s' stack=%d" % [
			str(product != null), (str(product.display_name) if product != null else ""),
			(int(product.stack_size) if product != null else -1)])

	# ---- 5. a FULL bag refuses before the forge eats -------------------
	# Weapons stack 1, so each one takes a slot: fill every free slot with a
	# dagger, keeping the timber in the bag, and the forge must refuse whole.
	_body("craft_loop_d", 2)
	var full = InvComp.new()
	full.set_owner_id("craft_loop_d")
	inv_svc.register_inventory("craft_loop_d", full)
	full.add_item(ds.get_item("res_timber"), 1)
	var dagger = ds.get_item("wep_iron_dagger")
	# `get_free_slot_count()` only counts NULL slots in an array that a
	# detached component never sized, so fill until the bag itself refuses:
	# that is the honest "no room" state to craft against.
	var filler := 0
	while filler < 512 and bool(full.add_item(dagger, 1)):
		filler += 1
	var room_for_reed: bool = bool(full.can_add(ds.get_item("acc_breather_reed"), 1))
	var stuffed: Dictionary = cs.craft("craft_loop_d", "recipe_reed_breather")
	var stuffed_row: Dictionary = {}
	var stuffed_results: Array = stuffed.get("results", [])
	if not stuffed_results.is_empty():
		stuffed_row = stuffed_results[0]
	_check("a full bag refuses inventory_full BEFORE consuming the bill",
		not room_for_reed and not bool(stuffed.get("ok", true))
			and str(stuffed_row.get("reason", "")) == "inventory_full"
			and _count_id(full, "res_timber") == 1 and _count_id(full, "acc_breather_reed") == 0,
		"room=%s reason='%s' timber=%d breather=%d (filled with %d daggers)" % [
			str(room_for_reed), str(stuffed_row.get("reason", "")),
			_count_id(full, "res_timber"), _count_id(full, "acc_breather_reed"), filler])

	# ---- 6. a mount output rides the ownership ledger ------------------
	_body("craft_loop_e", 5)
	var kite_bag = InvComp.new()
	kite_bag.set_owner_id("craft_loop_e")
	inv_svc.register_inventory("craft_loop_e", kite_bag)
	kite_bag.add_item(ds.get_item("res_timber"), 6)
	kite_bag.add_item(ds.get_item("res_stone"), 1)
	var kite: Dictionary = cs.craft("craft_loop_e", "recipe_weaver_kite")
	var rides = root.get_node_or_null("RideService")
	# A WING is owned by the BAG (it is a GLIDER-slot item now); a BEAST
	# still rides the ownership ledger. One acquisition law, two homes.
	var carried: bool = _count_id(kite_bag, "glider_weaver_kite") == 1
	var owned_wing: bool = rides != null and rides.has_method("owns_record") \
			and bool(rides.owns_record("craft_loop_e", "glider_weaver_kite"))
	var on_ledger: bool = rides != null and bool(rides.owns_mount("craft_loop_e", "glider_weaver_kite"))
	_check("a wing output lands in the bag as a GLIDER item, never on the ride ledger",
		bool(kite.get("ok", false)) and carried and owned_wing and not on_ledger,
		"ok=%s carried=%s owned=%s ledger=%s" % [str(kite.get("ok", false)),
			str(carried), str(owned_wing), str(on_ledger)])

	# ---- 7. the citizen law: no crafter, no craft ----------------------
	var nobody: Dictionary = cs.craft("", "recipe_reed_breather")
	_check("a craft with no crafter refuses by name",
		not bool(nobody.get("ok", true)) and str(nobody.get("reason", "")) == "no_crafter",
		"reason='%s'" % str(nobody.get("reason", "")))

	print("")
	if _fails == 0:
		print("=== CRAFTING LOOP: %d/%d checks passed ===" % [_checks, _checks])
	else:
		print("=== CRAFTING LOOP: %d passed, %d failed ===" % [_checks - _fails, _fails])
