## test_glider_equip.gd -- the wing's EQUIP lane, headless.
##
## A sewn wing used to be a constant: every body wore `glider_drift_kite`
## because no slot, no record and no door existed to wear anything else. This
## gate pins the lane end to end, on real records and a real body:
##
##   A the RECORDS: six GliderData records, each carrying a span and a lift
##     that the shipped GLB really measures (re-measured here, not trusted),
##     and flight numbers that climb with the wing's own speed_multiplier.
##   B the VOCABULARY: GLIDER is an appended slot (every old value keeps its
##     number), the identity law refuses a non-wing there, and the character
##     panel draws a row for it.
##   C the BAG: a wing equips into GLIDER, reports itself as the worn wing,
##     unequips back to the bag, and the wear law still grades its level.
##   D the BODY: `glider_id` comes from EQUIPMENT -- six wings, six worn
##     models -- and an unequipped body still flies the fallback wing.
##   E the FLIGHT LAW: the worn record's numbers land on the machine (a storm
##     spine sinks less and flies faster than a drift kite), and an unauthored
##     wing keeps the shipped constants.
##   F the SAVE: the wing rides the "inventories" row (a DURABLE store) and
##     comes back on the GLIDER slot through the loader's own serializer.
##   G the DOOR: the stable sells the wing into the bag, arms an empty slot,
##     refunds a duplicate, and leaves a beast mount on the ride ledger.
##   H the SEAT: the glide camera seat is derived from the wing's measured
##     span (the widest wing reproduces the receipted seat exactly).
##   I the STARTER: a wingless bag earns the starter wing; a bag that already
##     carries one (unequipped) is left alone.
##
## Run: godot --headless --path game --script res://tests/test_glider_equip.gd
extends SceneTree

const ItemSchema = preload("res://core/schemas/item.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const EquipmentLaw = preload("res://core/equipment/equipment_law.gd")
const EquipmentSlots = preload("res://core/schemas/equipment_slots.gd")
const GliderState = preload("res://core/frame/srv/glider_state.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const BackendFactoryScript = preload("res://adapters/backend_factory.gd")
const CharacterData = preload("res://core/schemas/character_data.gd")
const BodyScript = preload("res://entities/globe_player.gd")
const StarterKitScript = preload("res://core/services/starter_kit_service.gd")

const WINGS := ["glider_drift_kite", "glider_gullwing_shade", "glider_reclaimer_ribs",
	"glider_sewn_swallow", "glider_storm_spine", "glider_weaver_kite"]
const SPAN_TOLERANCE_M := 0.02
const LIFT_TOLERANCE_M := 0.02

var _passed := 0
var _failed := 0
var _ds: Node = null


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _init() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		print("GLIDER EQUIP: no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()
	_records()
	_vocabulary()
	await _bag()
	await _body()
	_flight_law()
	_save()
	await _door()
	_reachability()
	_seat()
	await _starter()
	print("GLIDER EQUIP: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- A. the records -------------------------------------------------------
func _records() -> void:
	print("-- A. six wings, and their measured facts")
	var missing := []
	var not_glider := []
	var no_span := []
	var no_numbers := []
	for id in WINGS:
		var rec = _ds.get_mount(id)
		if rec == null:
			missing.append(id)
			continue
		if not rec.has_method("is_glider") or not rec.is_glider():
			not_glider.append(id)
			continue
		if float(rec.span_m) <= 0.0 or float(rec.lift_m) <= 0.0:
			no_span.append(id)
		if rec.sink() <= 0.0 or rec.level_speed() <= 0.0 or rec.dive_speed() <= 0.0:
			no_numbers.append(id)
	_check(missing.is_empty(), "every wing has its record %s" % str(missing))
	_check(not_glider.is_empty(), "every record is a GLIDER %s" % str(not_glider))
	_check(no_span.is_empty(), "every wing authors its measured span and lift %s" % str(no_span))
	_check(no_numbers.is_empty(), "every wing authors its flight numbers %s" % str(no_numbers))

	# The record states a MEASURED fact, so re-measure it: a hand-edited span
	# that disagrees with the mesh is the drift this leg exists to catch.
	var wrong_span := []
	var wrong_lift := []
	for id in WINGS:
		var rec = _ds.get_mount(id)
		if rec == null:
			continue
		var model = _ds.get_model(id)
		if model == null:
			wrong_span.append("%s has no model record" % id)
			continue
		var m := _measure(str(model.asset_path))
		# The receipt: each wing's MEASURED read beside its record.
		print("   %-24s span %.3f / %.3f   lift %.3f / %.3f" % [
			id, m.x, float(rec.span_m), m.y, float(rec.lift_m)])
		if absf(m.x - float(rec.span_m)) > SPAN_TOLERANCE_M:
			wrong_span.append("%s record %.3f vs mesh %.3f" % [id, float(rec.span_m), m.x])
		if absf(m.y - float(rec.lift_m)) > LIFT_TOLERANCE_M:
			wrong_lift.append("%s record %.3f vs mesh %.3f" % [id, float(rec.lift_m), m.y])
	_check(wrong_span.is_empty(), "every authored span IS the shipped mesh's span %s" % str(wrong_span))
	_check(wrong_lift.is_empty(), "every authored lift IS the shipped mesh's skin height %s" % str(wrong_lift))

	# SIX WINGS, SIX SILHOUETTES. The six bodies used to be ONE plan scaled to
	# each record's span (aspect 2.75 on all six), so a Drift Kite and a Storm
	# Spine wore the same wing and the identity lived only in the numbers. A
	# scaled copy keeps its ASPECT, so six distinct aspects is the leg that
	# refuses a re-scaled family; the triangle count catches a copied mesh.
	var signatures: Array = []
	for id in WINGS:
		var model = _ds.get_model(id)
		if model == null:
			continue
		var plan := _plan_stats(str(model.asset_path))
		signatures.append(plan)
		print("   %-24s plan aspect %.2f, %d tris, cover %.2f"
			% [id, plan.x, int(plan.y), plan.z])
	_check(signatures.size() == WINGS.size(), "every wing's plan was measured (%d/%d)"
		% [signatures.size(), WINGS.size()])
	_check(_plans_distinct(signatures), "six wings fly six distinct PLANS %s" % str(signatures))
	# Negative control: the checker must refuse a family that IS one plan
	# scaled -- a duplicated signature is exactly what that drift looks like.
	var copies := signatures.duplicate()
	copies[1] = copies[0]
	_check(not _plans_distinct(copies), "negative control: a duplicated plan is refused")

	# A WING'S ICON IS ITS OWN. All six records pointed `icon_path` at a BEAST's
	# icon (icons/mounts/gullwing.png), so a bag row or a stable row could not
	# tell a Drift Kite from a Storm Spine. Each record now names its own file,
	# the file resolves, and no two wings share one.
	var icon_owner: Dictionary = {}
	var icon_problems: Array = []
	for id in WINGS:
		var rec = _ds.get_mount(id)
		if rec == null:
			continue
		var path := str(rec.icon_path)
		if path == "" or not ResourceLoader.exists(path):
			icon_problems.append("%s -> '%s' does not resolve" % [id, path])
			continue
		if icon_owner.has(path):
			icon_problems.append("%s shares %s with %s" % [id, path, str(icon_owner[path])])
		icon_owner[path] = id
		if path.get_file().get_basename() != id.replace("glider_", ""):
			icon_problems.append("%s -> %s (not its own name)" % [id, path])
	_check(icon_problems.is_empty(), "each wing's icon is its own file %s" % str(icon_problems))
	_check(icon_owner.size() == WINGS.size(), "six wings, six distinct icons (%d)" % icon_owner.size())

	# Negative control: the agreement leg must REFUSE a nudged record.
	var drifted = _ds.get_mount("glider_sewn_swallow").duplicate()
	drifted.span_m = float(drifted.span_m) + 0.5
	var m2 := _measure(str(_ds.get_model("glider_sewn_swallow").asset_path))
	_check(absf(m2.x - float(drifted.span_m)) > SPAN_TOLERANCE_M,
		"negative control: a span nudged 0.5 m fails the agreement leg")

	# The flight numbers climb with the wing: a faster wing sinks less.
	var faster_sinks_more := []
	var faster_flies_slower := []
	for a in WINGS:
		for b in WINGS:
			var ra = _ds.get_mount(a)
			var rb = _ds.get_mount(b)
			if float(ra.speed_multiplier) <= float(rb.speed_multiplier):
				continue
			if float(ra.sink()) >= float(rb.sink()):
				faster_sinks_more.append("%s vs %s" % [a, b])
			if float(ra.level_speed()) <= float(rb.level_speed()):
				faster_flies_slower.append("%s vs %s" % [a, b])
	_check(faster_sinks_more.is_empty(), "a faster wing never sinks faster %s" % str(faster_sinks_more))
	_check(faster_flies_slower.is_empty(), "a faster wing never flies slower %s" % str(faster_flies_slower))


# --- B. the vocabulary ----------------------------------------------------
func _vocabulary() -> void:
	print("-- B. the slot, the identity law and the panel row")
	var slot := int(ItemSchema.EquipSlot.GLIDER)
	_check(slot == 31, "GLIDER is the appended slot 31 (old values keep their numbers)")
	_check(EquipmentSlots.is_known_slot(slot), "the slot vocabulary knows GLIDER")
	_check(EquipmentSlots.family(slot) == "", "GLIDER is one lane, not a capacity family")

	var wing = _ds.get_glider_item("glider_storm_spine")
	_check(wing != null and wing.is_glider(), "the record yields a wing item")
	_check(wing != null and int(wing.equip_slot) == slot, "the wing item authors the GLIDER slot")
	_check(wing != null and str(wing.glider_id) == "glider_storm_spine", "the wing item names its record")

	# A non-wing in the GLIDER slot is a cross-slot attempt, not a soft refusal.
	var helm = null
	for item in _ds.get_all_items():
		if item != null and int(item.equip_slot) == int(ItemSchema.EquipSlot.HEAD):
			helm = item
			break
	if helm != null:
		var refused: Dictionary = EquipmentLaw.can_place(helm, slot, {}, null)
		_check(not bool(refused.get("ok", true)), "a helm is refused by the GLIDER slot")
		_check(str(refused.get("code", "")) == "glider_identity", "the refusal is glider_identity")
		_check(bool(refused.get("suspicious", false)), "and it is a SUSPICIOUS cross-slot attempt")
	else:
		_fail("no HEAD item in the catalog to run the identity leg")

	var wing_in_head: Dictionary = EquipmentLaw.can_place(wing, int(ItemSchema.EquipSlot.HEAD), {}, null)
	_check(not bool(wing_in_head.get("ok", true)), "a wing is refused by the HEAD slot")

	var beasts := 0
	var beast_wings := 0
	for rec in _ds.get_all_mounts().values():
		if rec == null or rec.is_glider():
			continue
		beasts += 1
		if _ds.get_glider_item(str(rec.id)) != null:
			beast_wings += 1
	_check(beasts > 0 and beast_wings == 0,
		"a beast record yields NO wing item (%d beasts, %d wings)" % [beasts, beast_wings])

	var panel := FileAccess.get_file_as_string("res://ui/components/character_panel.gd")
	_check(panel.contains("Item.EquipSlot.GLIDER"), "the character panel draws a Glider row")


# --- C. the bag -----------------------------------------------------------
func _bag() -> void:
	print("-- C. equip, wear, unequip")
	var bag: InventoryComponent = InventoryComponent.new()
	var wing = ItemSchema.from_dict(_ds.get_glider_item("glider_sewn_swallow").to_dict())
	_check(bag.add_item(wing), "the wing enters the bag")
	_check(bag.carries_glider() and bag.get_equipped_glider() == null,
		"a wing in the bag is carried but not yet worn")
	var idx: int = bag.find_item(str(wing.id))
	_check(idx >= 0 and bag.equip_item(idx, int(ItemSchema.EquipSlot.GLIDER)),
		"the wing equips into the GLIDER slot")
	_check(bag.get_equipped_glider() != null, "the bag reports its worn wing")
	_check(bag.carries_glider(), "and the bag carries a wing")
	_check(bag.unequip_item(int(ItemSchema.EquipSlot.GLIDER)), "the wing unequips")
	_check(bag.get_equipped_glider() == null, "an emptied GLIDER slot reports no wing")

	# The wear law still grades a wing: the slot is a lane, not a bypass.
	var high = ItemSchema.from_dict(_ds.get_glider_item("glider_reclaimer_ribs").to_dict())
	var low_body = BodyScript.new()
	low_body.level = 1
	_check(high.wear_refusal(low_body) != "", "the wear law refuses a level-30 wing on a level-1 body")
	low_body.level = 30
	_check(high.wear_refusal(low_body) == "", "and permits it at level 30")
	low_body.free()


# --- D. the body ----------------------------------------------------------
func _body() -> void:
	print("-- D. the body wears what the EQUIPMENT lane says")
	var body = BodyScript.new()
	root.add_child(body)
	await process_frame
	var bag: InventoryComponent = InventoryComponent.new()
	body.inventory_component = bag
	bag.set_owner_id(str(body.entity_id))
	_check(body.equipped_glider_id() == "", "an empty bag equips no wing")
	_check(body._worn_glider_id() == body.FALLBACK_GLIDER_ID,
		"an unequipped body still flies the fallback wing")

	var wrong := []
	var unworn := []
	for id in WINGS:
		if bag.get_equipped_glider() != null:
			bag.unequip_item(int(ItemSchema.EquipSlot.GLIDER))
		var wing = ItemSchema.from_dict(_ds.get_glider_item(id).to_dict())
		if not bag.add_item(wing):
			wrong.append("%s would not enter the bag" % id)
			continue
		var idx: int = bag.find_item(id)
		if not bag.equip_item(idx, int(ItemSchema.EquipSlot.GLIDER)):
			wrong.append("%s would not equip" % id)
			continue
		if body._worn_glider_id() != id:
			wrong.append("%s resolved as %s" % [id, body._worn_glider_id()])
			continue
		body._wear_glider()
		if body.glider_visual == null or not body.glider_visual.is_worn():
			unworn.append("%s drew no mesh" % id)
		elif str(body.glider_visual.glider_id) != id:
			unworn.append("%s drew %s" % [id, str(body.glider_visual.glider_id)])
	_check(wrong.is_empty(), "six wings, six resolutions through the bag %s" % str(wrong))
	_check(unworn.is_empty(), "six wings, six WORN models %s" % str(unworn))

	# An explicit wing survives an empty slot (a probe photographs a wing that
	# way), and the fallback answers when nothing is set either.
	bag.unequip_item(int(ItemSchema.EquipSlot.GLIDER))
	body.glider_id = "glider_storm_spine"
	_check(body._worn_glider_id() == "glider_storm_spine", "an explicit wing survives with an empty slot")
	body.queue_free()
	await process_frame


# --- E. the flight law ----------------------------------------------------
func _flight_law() -> void:
	print("-- E. the worn record's numbers are the machine's numbers")
	var machine = GliderState.new()
	_check(is_equal_approx(machine.glide_vertical_speed(), machine.GLIDE_SINK_SPEED),
		"an unauthored wing sinks at the shipped constant")
	_check(is_equal_approx(machine.glide_forward_speed(0.0), machine.GLIDE_SPEED_LEVEL),
		"and flies level at the shipped constant")
	var drift = _ds.get_mount("glider_drift_kite")
	var storm = _ds.get_mount("glider_storm_spine")
	var a = GliderState.new()
	a.stamp_wing(drift.sink(), drift.level_speed(), drift.dive_speed(), drift.span_m)
	var b = GliderState.new()
	b.stamp_wing(storm.sink(), storm.level_speed(), storm.dive_speed(), storm.span_m)
	_check(is_equal_approx(a.glide_vertical_speed(), drift.sink()),
		"a drift kite sinks at ITS authored rate")
	_check(b.glide_vertical_speed() < a.glide_vertical_speed(),
		"a storm spine sinks slower than a drift kite")
	_check(b.glide_forward_speed(0.0) > a.glide_forward_speed(0.0), "and flies faster level")
	_check(b.glide_forward_speed(1.0) > a.glide_forward_speed(1.0), "and dives faster")
	_check(is_equal_approx(a.span_m, drift.span_m), "the wing's span rides the machine")


# --- F. the save ----------------------------------------------------------
func _save() -> void:
	print("-- F. the wing rides the named store")
	var svc = root.get_node_or_null("InventoryService")
	if svc == null:
		_fail("no InventoryService autoload")
		return
	_check(BackendFactoryScript.DURABLE_STORES.has(svc.STORE_NAME),
		"the bag's store (%s) is a DURABLE store" % svc.STORE_NAME)

	var pid := "glider_equip_probe"
	var bag: InventoryComponent = InventoryComponent.new()
	bag.set_owner_id(pid)
	var wing = ItemSchema.from_dict(_ds.get_glider_item("glider_gullwing_shade").to_dict())
	bag.add_item(wing)
	bag.equip_item(bag.find_item(str(wing.id)), int(ItemSchema.EquipSlot.GLIDER))
	svc.register_inventory(pid, bag)
	svc.persist_inventory(pid)

	var store = DictStore.new(svc.STORE_NAME)
	var row = store.get_kv("inventory:player:" + pid, {})
	_check(row is Dictionary and not (row as Dictionary).is_empty(),
		"the bag wrote its row to the inventories store")
	var equip: Dictionary = (row as Dictionary).get("equipment", {})
	_check(equip.has(str(int(ItemSchema.EquipSlot.GLIDER))),
		"the row carries the GLIDER slot under its own number")

	# The loader's own serializer is the reload door.
	var restored: InventoryComponent = InventoryComponent.from_dict(row)
	var back = restored.get_equipped_glider()
	_check(back != null and str(back.glider_id) == "glider_gullwing_shade",
		"a reload puts the wing back on the GLIDER slot")
	svc.unregister_inventory(pid)
	store.erase("inventory:player:" + pid)


# --- G. the door ----------------------------------------------------------
func _door() -> void:
	print("-- G. the stable sells the wing into the bag")
	var svc = root.get_node_or_null("InventoryService")
	var ride = root.get_node_or_null("RideService")
	if svc == null or ride == null:
		_fail("no InventoryService/RideService autoload")
		return
	var pid := "glider_door_probe"
	var bag: InventoryComponent = InventoryComponent.new()
	bag.set_owner_id(pid)
	bag.set_gold(500)
	svc.register_inventory(pid, bag)

	_rider(ride, pid, 1)
	var low: Dictionary = ride.purchase_mount(pid, "glider_sewn_swallow")
	_check(not bool(low.get("success", true)), "a level-1 hero cannot buy a level-15 wing")
	_check(bag.find_item("glider_sewn_swallow") < 0, "and receives no wing")
	_check(bag.get_gold() == 500, "and is charged nothing")

	_rider(ride, pid, 20)
	var bought: Dictionary = ride.purchase_mount(pid, "glider_sewn_swallow")
	_check(bool(bought.get("success", false)), "a level-20 hero with 500 gold buys the sewn swallow")
	_check(bool(bought.get("wing", false)), "the door reports a WING, not a mount")
	_check(bag.find_item("glider_sewn_swallow") >= 0 or bag.get_equipped_glider() != null,
		"the wing lands in the bag (or straight onto the empty slot)")
	var worn = bag.get_equipped_glider()
	_check(worn != null and str(worn.glider_id) == "glider_sewn_swallow",
		"and an empty GLIDER slot is armed")
	_check(bag.get_gold() == 50, "the purse paid the record's price (500 -> 50)")

	var again: Dictionary = ride.purchase_mount(pid, "glider_sewn_swallow")
	_check(not bool(again.get("success", true)), "a second purchase of the same wing is refused")
	_check(bag.get_gold() == 50, "and the duplicate is refunded")

	# The shop asks ONE question about ownership: the wing is owned in the bag,
	# and the wing never enters the summonable ledger (a wing is not a beast).
	_check(ride.owns_record(pid, "glider_sewn_swallow"), "the stable's shop reads the wing as OWNED")
	_check(not ride.owns_mount(pid, "glider_sewn_swallow"), "and the ride ledger stays beast-only")

	bag.set_gold(0)
	var poor: Dictionary = ride.purchase_mount(pid, "glider_gullwing_shade")
	_check(not bool(poor.get("success", true)), "a poor hero cannot buy a wing")
	_check(bag.find_item("glider_gullwing_shade") < 0, "and receives none")

	# The negative control: a BEAST still goes to the ride ledger.
	_rider(ride, pid, 60)
	bag.set_gold(99999)
	var beast: Dictionary = ride.purchase_mount(pid, "mount_meadow_pacer")
	_check(bool(beast.get("success", false)) and not bool(beast.get("wing", false)),
		"a beast mount still buys into the ride ledger")
	_check(ride.owns_mount(pid, "mount_meadow_pacer"), "and the ledger owns it")
	_check(bag.find_item("mount_meadow_pacer") < 0, "and no item was minted for the beast")

	svc.unregister_inventory(pid)


## Feed the rider the way the game does (player_entered_world), so the door's
## own level gate is the one under test.
func _rider(ride, pid: String, level: int) -> void:
	var cd: CharacterData = CharacterData.new()
	cd.character_id = pid
	cd.display_name = "Glider Probe"
	cd.level = level
	ride._on_player_entered_world(pid, cd)


# --- G2. every wing reaches a door ---------------------------------------
## A wing that no door names is a row a player can never hold, however good its
## numbers are: `glider_storm_spine` carried `source = EVENT`, `cost = 0` and no
## event, so the fastest wing in the game was unreachable while the stable's
## shop happily listed the four cheaper ones. This leg enumerates the doors the
## game really has -- the stable's vendor catalog (gold or a vendor-kind
## currency), a hosted recipe's output, and the starter kit -- and refuses an
## orphan. It also pins the storm spine's place at the TOP of the wing ladder,
## because "fastest wing" is what its price has to match.
func _reachability() -> void:
	print("-- G2. every wing reaches a door that names it")
	var ride = root.get_node_or_null("RideService")
	if ride == null:
		_fail("no RideService autoload")
		return

	# Door 1: the stable's vendor catalog (get_shop_catalog = every priced mount
	# the shop can sell, gold or vendor-kind currency).
	var shop: Dictionary = {}
	for entry in ride.get_shop_catalog():
		shop[str(entry.get("id", ""))] = int(entry.get("price", 0))

	# Door 2: a hosted recipe whose OUTPUT is the wing.
	var crafted: Dictionary = {}
	for recipe in _ds.get_all_recipes():
		if recipe == null:
			continue
		var out = recipe.output
		if out is Dictionary and str(out.get("item_id", "")) == "":
			continue
		var item_id := str((out as Dictionary).get("item_id", "")) if out is Dictionary else ""
		if item_id.begins_with("glider_"):
			crafted[item_id] = str(recipe.id)

	# Door 3: the starter kit gives a wingless bag its first wing.
	var starter := str(StarterKitScript.STARTER_WING_ID)

	var doors: Dictionary = {}
	var orphans: Array = []
	for id in WINGS:
		if shop.has(id):
			doors[id] = "stable shop, %d" % int(shop[id])
		elif crafted.has(id):
			doors[id] = "recipe %s" % str(crafted[id])
		elif id == starter:
			doors[id] = "starter kit"
		else:
			orphans.append(id)
	_check(orphans.is_empty(), "every wing reaches a door that names it %s -- doors: %s" % [
		str(orphans), str(doors)])

	# The storm spine is the FASTEST wing (highest speed_multiplier of the six)
	# and must be sold for the most: a wing nobody can reach is not a wing.
	var storm = _ds.get_mount("glider_storm_spine")
	_check(storm != null and shop.has("glider_storm_spine"),
		"the fastest wing is on the stable's shelf (price %s)" % str(shop.get("glider_storm_spine", 0)))
	var fastest := true
	var price_high := true
	for id in WINGS:
		var rec = _ds.get_mount(id)
		if rec == null or id == "glider_storm_spine":
			continue
		if float(rec.speed_multiplier) >= float(storm.speed_multiplier):
			fastest = false
		if shop.has(id) and int(shop[id]) >= int(shop.get("glider_storm_spine", 0)):
			price_high = false
	_check(fastest, "the storm spine's speed_multiplier is the highest of the six wings")
	_check(price_high, "and its price tops every other priced wing's (%s)" % str(shop))

	# Negative control: the door enumeration REFUSES a wing with no door.
	var fabricated := "glider_no_door_control"
	var orphan_check: Array = []
	for id in WINGS + [fabricated]:
		var has_door: bool = shop.has(id) or crafted.has(id) or id == starter
		if not has_door:
			orphan_check.append(id)
	_check(orphan_check == [fabricated], "negative control: a wing with no door is refused (%s)" % str(orphan_check))


# --- H. the seat ----------------------------------------------------------
func _seat() -> void:
	print("-- H. the glide seat follows the wing's own span")
	var body = BodyScript.new()
	root.add_child(body)
	body.glider = GliderState.new()

	var storm = _ds.get_mount("glider_storm_spine")
	var gull = _ds.get_mount("glider_gullwing_shade")
	body.glider.stamp_wing(storm.sink(), storm.level_speed(), storm.dive_speed(), storm.span_m)
	var wide: Vector3 = body.glide_camera_seat()
	_check(absf(wide.z - body.GLIDE_CAMERA_SEAT.z) < 0.05,
		"the widest wing reproduces the receipted seat (z %.2f)" % wide.z)
	body.glider.stamp_wing(gull.sink(), gull.level_speed(), gull.dive_speed(), gull.span_m)
	var narrow: Vector3 = body.glide_camera_seat()
	_check(narrow.z < wide.z - 0.1, "a narrower wing pulls the seat in (%.2f < %.2f)" % [narrow.z, wide.z])
	_check(narrow.y <= wide.y, "and never raises it")
	_check(narrow.z >= float(gull.span_m) * 1.3, "the seat still clears the narrow wing's span")

	var low := []
	for id in WINGS:
		var rec = _ds.get_mount(id)
		body.glider.stamp_wing(rec.sink(), rec.level_speed(), rec.dive_speed(), rec.span_m)
		var seat: Vector3 = body.glide_camera_seat()
		var skin: float = body.GLIDE_SEAT_CROWN_M + float(rec.lift_m)
		if seat.y < skin + body.GLIDE_SEAT_SKIN_CLEARANCE_M - 0.001:
			low.append("%s seat %.2f under skin %.2f" % [id, seat.y, skin])
	_check(low.is_empty(), "every seat rides above its own wing's skin %s" % str(low))

	body.glider.stamp_wing(0.0, 0.0, 0.0, 0.0)
	var unknown: Vector3 = body.glide_camera_seat()
	_check(absf(unknown.z - body.GLIDE_CAMERA_SEAT.z) < 0.05,
		"an unauthored span is treated as the widest (never a seat inside the wing)")
	body.queue_free()


# --- I. the starter wing --------------------------------------------------
func _starter() -> void:
	print("-- I. a wingless bag earns the starter wing")
	var svc = root.get_node_or_null("InventoryService")
	var kit = root.get_node_or_null("StarterKitService")
	if svc == null or kit == null:
		_fail("no InventoryService/StarterKitService autoload")
		return
	var pid := "glider_starter_probe"
	var bag: InventoryComponent = InventoryComponent.new()
	bag.set_owner_id(pid)
	svc.register_inventory(pid, bag)
	kit.ensure_wing(pid)
	await process_frame
	await process_frame
	_check(bag.carries_glider(), "a wingless bag is given a wing")
	_check(bag.get_equipped_glider() != null, "and wears it")
	if bag.get_equipped_glider() != null:
		_check(str(bag.get_equipped_glider().glider_id) == kit.STARTER_WING_ID,
			"the starter wing is the fallback wing")

	# A wing already in the bag (unequipped) is a CHOICE, not a gap.
	bag.unequip_item(int(ItemSchema.EquipSlot.GLIDER))
	kit.ensure_wing(pid)
	await process_frame
	await process_frame
	_check(bag.get_equipped_glider() == null, "an unequipped wing stays unequipped")
	_check(bag.find_item(kit.STARTER_WING_ID) >= 0, "and is not granted twice")
	svc.unregister_inventory(pid)


# --- measurement ----------------------------------------------------------
## The shipped mesh's lateral span and skin height, measured the way
## test_glider_visual measures them (AABB corners through the node transforms).
func _measure(path: String) -> Vector2:
	var packed = load(path)
	if not (packed is PackedScene):
		return Vector2.ZERO
	var inst = (packed as PackedScene).instantiate()
	var meshes := _meshes(inst)
	var xlo := INF
	var xhi := -INF
	var hi := -INF
	for m in meshes:
		var xf: Transform3D = _xf(inst, m)
		var aabb: AABB = (m as MeshInstance3D).get_aabb()
		for i in range(8):
			var corner: Vector3 = aabb.position + Vector3(aabb.size.x * float(i & 1),
				aabb.size.y * float((i >> 1) & 1), aabb.size.z * float((i >> 2) & 1))
			var wp: Vector3 = xf * corner
			xlo = minf(xlo, wp.x)
			xhi = maxf(xhi, wp.x)
			hi = maxf(hi, wp.y)
	inst.queue_free()
	if is_inf(xlo) or is_inf(xhi):
		return Vector2.ZERO
	return Vector2(xhi - xlo, hi)


## A mesh's plan signature: aspect (span / chord), triangle count, and the
## projected COVER (triangle area projected on the ground / the plan's bounding
## box, both faces counted, so a solid sail reads near 2.0) -- three numbers a
## scaled copy keeps and a different silhouette does not.
func _plan_stats(path: String) -> Vector3:
	var packed = load(path)
	if not (packed is PackedScene):
		return Vector3.ZERO
	var inst = (packed as PackedScene).instantiate()
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var tris := 0
	var area := 0.0
	for m in _meshes(inst):
		var xf: Transform3D = _xf(inst, m)
		var aabb: AABB = (m as MeshInstance3D).get_aabb()
		for i in range(8):
			var corner: Vector3 = aabb.position + Vector3(aabb.size.x * float(i & 1),
				aabb.size.y * float((i >> 1) & 1), aabb.size.z * float((i >> 2) & 1))
			var wp: Vector3 = xf * corner
			lo = Vector3(minf(lo.x, wp.x), minf(lo.y, wp.y), minf(lo.z, wp.z))
			hi = Vector3(maxf(hi.x, wp.x), maxf(hi.y, wp.y), maxf(hi.z, wp.z))
		var mesh: Mesh = (m as MeshInstance3D).mesh
		if mesh != null:
			var faces: PackedVector3Array = mesh.get_faces()
			tris += faces.size() / 3
			for i in range(0, faces.size() - 2, 3):
				var a: Vector3 = xf * faces[i]
				var b: Vector3 = xf * faces[i + 1]
				var c: Vector3 = xf * faces[i + 2]
				area += absf((b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)) * 0.5
	inst.queue_free()
	if is_inf(lo.x):
		return Vector3.ZERO
	var span := hi.x - lo.x
	var chord := hi.z - lo.z
	if chord <= 0.0 or span <= 0.0:
		return Vector3.ZERO
	return Vector3(span / chord, float(tris), area / (span * chord))


## True when every pair of plan signatures differs in at least one measure.
## A scaled copy keeps all three (aspect, triangles, fill); a different
## silhouette changes at least one -- so the pair rule is "any one differs".
func _plans_distinct(signatures: Array) -> bool:
	for i in range(signatures.size()):
		for j in range(i + 1, signatures.size()):
			var a: Vector3 = signatures[i]
			var b: Vector3 = signatures[j]
			if absf(a.x - b.x) < 0.10 and absf(a.y - b.y) < 1.0 and absf(a.z - b.z) < 0.04:
				return false
	return true


func _meshes(node: Node) -> Array:
	var out := []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_meshes(c))
	return out


func _xf(root_node: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur := node
	while cur != null:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		if cur == root_node:
			break
		cur = cur.get_parent()
	return xf
