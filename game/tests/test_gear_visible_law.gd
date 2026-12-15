## test_gear_visible_law - the Equipment tab reads the CANONICAL slots, and the
## name it shows is the name the item carries.
##
## WHY THIS EXISTS (round 72). The panel had its own private enum
## (`HEAD, CHEST, HANDS, LEGS, FEET, WEAPON, OFFHAND, RING1, RING2, AMULET`)
## whose numbers are NOT `Item.EquipSlot`'s (`NONE, HEAD, CHEST, LEGS, FEET,
## GLOVES, SHOULDERS, MAIN_HAND, OFF_HAND, RING_1, ...`). So every row asked
## the bag about a different slot than its own label: the weapon row showed
## GLOVES, the sword showed under "Ring", and the Head row could never be
## filled because slot 0 is NONE. The same file also titled an item with
## `item.name` (the Resource name, empty on a loaded .tres) instead of its
## `display_name`, so the equip menu fell back to "Equipped Item".
##
## LEGS
##   1-2. every row id IS the canonical Item.EquipSlot id, and the row label
##        comes from the canonical slot name.
##   3-4. with a sword equipped the Main Hand row reads its display_name and NO
##        other row reads it (the cross-talk the old enum caused).
##   5.   a helm fills the Head row (slot 0 is not NONE).
##   6.   an item's label is its display_name, never its Resource name.
##   7.   a change made through the BAG's own door (unequip) reaches the open
##        panel without the player reopening it.
##   8.   the panel and the body agree: the Main Hand name is the item drawn
##        under hand_r, exactly one node.
##
## Run: godot --headless --path game --script res://tests/test_gear_visible_law.gd
extends SceneTree

const PanelScript := preload("res://ui/components/character_panel.gd")
const InventoryComponent := preload("res://core/components/inventory_component.gd")
const Item := preload("res://core/schemas/item.gd")
const PlayerBodyModel := preload("res://core/entities/player_body_model.gd")

var _pass := 0
var _fail := 0


class GearHost extends Node3D:
	var body_model: Node3D = null
	var inventory_component = null
	var entity_id: String = "test_gear_hero"
	var species_id: String = "human"
	var body_type: String = "male"

	func resolve_species_id() -> String:
		return species_id

	func resolve_body_type() -> String:
		return body_type


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("   PASS  %s" % what)
	else:
		_fail += 1
		print("   FAIL  %s" % what)


func _initialize() -> void:
	await process_frame
	await _run()
	print("=== GEAR VISIBLE LAW: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _find_skeleton(n: Node) -> Skeleton3D:
	if n == null:
		return null
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var f := _find_skeleton(c)
		if f != null:
			return f
	return null


func _gear_attachments(host: Node) -> Array:
	var out: Array = []
	var skel := _find_skeleton(host.body_model)
	if skel == null:
		return out
	for c in skel.get_children():
		if c is BoneAttachment3D and String(c.name).begins_with("Gear_"):
			out.append(c)
	return out


func _row_button(panel, slot_id: int) -> Button:
	var container = panel._tab_contents.get(PanelScript.Tab.EQUIP)
	if container == null:
		return null
	var row = panel._find_equip_row(container, slot_id)
	if row == null:
		return null
	return row.get_node_or_null("SlotButton") as Button


func _row_texts(panel) -> Dictionary:
	var out := {}
	for slot_data in PanelScript.EQUIP_SLOTS:
		var btn := _row_button(panel, int(slot_data.id))
		out[int(slot_data.id)] = btn.text if btn != null else "<no row>"
	return out


func _run() -> void:
	print("--- GEAR VISIBLE LAW ---")
	print("canonical Item.EquipSlot: HEAD=%d CHEST=%d GLOVES=%d MAIN_HAND=%d OFF_HAND=%d RING_1=%d NECKLACE=%d"
		% [Item.EquipSlot.HEAD, Item.EquipSlot.CHEST, Item.EquipSlot.GLOVES,
			Item.EquipSlot.MAIN_HAND, Item.EquipSlot.OFF_HAND,
			Item.EquipSlot.RING_1, Item.EquipSlot.NECKLACE])

	# --- 1-2. the rows ARE the canonical slots --------------------------
	var rows: Array = []
	for slot_data in PanelScript.EQUIP_SLOTS:
		rows.append(int(slot_data.id))
	print("panel row ids: %s" % str(rows))
	_check(rows.has(Item.EquipSlot.HEAD), "a row is the canonical HEAD (%d)" % Item.EquipSlot.HEAD)
	_check(rows.has(Item.EquipSlot.CHEST), "a row is the canonical CHEST (%d)" % Item.EquipSlot.CHEST)
	_check(rows.has(Item.EquipSlot.MAIN_HAND), "a row is the canonical MAIN_HAND (%d)" % Item.EquipSlot.MAIN_HAND)
	_check(rows.has(Item.EquipSlot.OFF_HAND), "a row is the canonical OFF_HAND (%d)" % Item.EquipSlot.OFF_HAND)
	_check(not rows.has(Item.EquipSlot.NONE), "no row asks about NONE (the dead Head row)")
	var main_name: String = panel_slot_name(Item.EquipSlot.MAIN_HAND)
	_check(main_name.to_lower().contains("main"), "the main-hand row is named 'Main Hand' (got '%s')" % main_name)
	var neck_name: String = panel_slot_name(Item.EquipSlot.NECKLACE)
	_check(neck_name != "Unknown", "the necklace slot has a name (got '%s')" % neck_name)

	# --- a real body, a real bag, a real equip --------------------------
	var ds = root.get_node_or_null("DataService")
	_check(ds != null, "DataService is present")
	if ds == null:
		return
	var host := GearHost.new()
	host.name = "GearHost"
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	host.body_model = mounted.get("root", null)
	var bag = InventoryComponent.new()
	bag.name = "InventoryComponent"
	host.add_child(bag)
	host.inventory_component = bag
	var pm = root.get_node_or_null("PlayerManager")
	if pm != null:
		pm.local_player = host
	await process_frame
	await process_frame

	var sword: Item = load("res://data/items/item_gear_sword_canon.tres").duplicate(true)
	var helm: Item = load("res://data/items/item_gear_helm_canon.tres").duplicate(true) if ResourceLoader.exists("res://data/items/item_gear_helm_canon.tres") else null
	_check(sword != null, "the shipped sword loads")
	if sword == null:
		return
	bag.add_item(sword)
	var sword_slot := -1
	for i in bag.inventory_capacity():
		var it = bag.get_item(i)
		if it != null and str(it.id) == "item_gear_sword_canon":
			sword_slot = i
	_check(sword_slot >= 0, "the sword is in the bag (slot %d)" % sword_slot)
	_check(bag.equip_item(sword_slot), "the sword equips through the real door")

	var panel = PanelScript.new()
	root.add_child(panel)
	await process_frame
	await process_frame
	panel._on_open()
	await process_frame

	# --- 3-4. the right row, and only that row -------------------------
	var texts := _row_texts(panel)
	print("row texts: %s" % str(texts))
	var main_btn := _row_button(panel, Item.EquipSlot.MAIN_HAND)
	var main_text: String = main_btn.text if main_btn != null else "<no row>"
	_check(main_text == str(sword.display_name),
		"the Main Hand row reads the sword ('%s', want '%s')" % [main_text, sword.display_name])
	var crosstalk: Array = []
	for slot_id in texts.keys():
		if int(slot_id) == Item.EquipSlot.MAIN_HAND:
			continue
		if str(texts[slot_id]) == str(sword.display_name):
			crosstalk.append(int(slot_id))
	_check(crosstalk.is_empty(), "no other row claims the sword (cross-talk rows: %s)" % str(crosstalk))

	# --- 5. a helm fills the Head row ----------------------------------
	if helm != null:
		bag.add_item(helm)
		var helm_slot := -1
		for i in bag.inventory_capacity():
			var it = bag.get_item(i)
			if it != null and str(it.id) == str(helm.id):
				helm_slot = i
		var equipped_helm: bool = helm_slot >= 0 and bag.equip_item(helm_slot)
		await process_frame
		var head_btn := _row_button(panel, Item.EquipSlot.HEAD)
		_check(equipped_helm, "the helm equips through the real door")
		_check(head_btn != null and head_btn.text == str(helm.display_name),
			"the Head row reads the helm ('%s')" % (head_btn.text if head_btn != null else "<no row>"))
	else:
		print("   note  no shipped helm record at res://data/items/item_gear_helm_canon.tres")

	# --- 6. the label is the display_name ------------------------------
	print("sword resource_name: '%s'  display_name: '%s'" % [String(sword.resource_name), String(sword.display_name)])
	_check(panel._item_label(sword) == str(sword.display_name),
		"the panel's label is the display_name ('%s')" % panel._item_label(sword))
	var blank: Item = sword.duplicate(true)
	blank.display_name = ""
	_check(panel._item_label(blank) == str(blank.id),
		"a nameless item falls back to its id, not a Resource name ('%s')" % panel._item_label(blank))
	var code_hits: Array = []
	for line in FileAccess.get_file_as_string("res://ui/components/character_panel.gd").split("\n"):
		var code := String(line).strip_edges()
		if code.begins_with("#"):
			continue
		if code.contains("item.name"):
			code_hits.append(code)
	_check(code_hits.is_empty(), "no code line reads the Resource `name` (%s)" % str(code_hits))

	# --- 7. the bag's own door reaches the open panel ------------------
	var unequipped: bool = bag.unequip_item(Item.EquipSlot.MAIN_HAND)
	await process_frame
	await process_frame
	var after := _row_button(panel, Item.EquipSlot.MAIN_HAND)
	_check(unequipped, "the bag unequips through its own door")
	_check(after != null and after.text == "[Empty]",
		"the open panel follows the bag without a reopen ('%s')" % (after.text if after != null else "<no row>"))

	# --- 8. the panel and the body agree ------------------------------
	if helm != null:
		bag.unequip_item(Item.EquipSlot.HEAD)
		await process_frame
	bag.add_item(sword)
	var again := -1
	for i in bag.inventory_capacity():
		var it = bag.get_item(i)
		if it != null and str(it.id) == "item_gear_sword_canon":
			again = i
	_check(again >= 0 and bag.equip_item(again), "the sword re-equips")
	await process_frame
	await process_frame
	var skel := _find_skeleton(host.body_model)
	if skel != null:
		skel.force_update_all_bone_transforms()
	var drawn = bag.get_gear_node(Item.EquipSlot.MAIN_HAND)
	var atts := _gear_attachments(host)
	_check(drawn != null, "the equipped sword is DRAWN on the body")
	_check(atts.size() == 1, "exactly one gear attachment on the body (%d)" % atts.size())
	if drawn != null:
		var parent := drawn.get_parent()
		_check(parent is BoneAttachment3D and (parent as BoneAttachment3D).bone_name == "hand_r",
			"the sword hangs from hand_r (%s)" % (parent.bone_name if parent is BoneAttachment3D else str(parent)))
	var final_row := _row_button(panel, Item.EquipSlot.MAIN_HAND)
	_check(final_row != null and final_row.text == str(sword.display_name),
		"the panel's Main Hand name is the drawn item ('%s')" % (final_row.text if final_row != null else "<no row>"))
	panel.queue_free()


## The panel's own slot-name law, asked directly (the picker's title).
func panel_slot_name(slot_id: int) -> String:
	var panel = PanelScript.new()
	var out: String = panel._get_slot_name(slot_id)
	panel.free()
	return out
