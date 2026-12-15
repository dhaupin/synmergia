## test_gear_equip_path.gd - equipping gear actually DRAWS it, and a created
## character carries the body the player picked.
##
## TWO GAPS THIS EXISTS FOR (owner rounds, 2026-12-05..06):
##   1. GearMount shipped the one-asset fit law, but only a TEST ever called it:
##      equipping in game changed stats and drew nothing. The equipment state is
##      now the truth and the mounted node is a VIEW of it -- `equip_item`,
##      `unequip_item`, a forced strip and a LOAD all reconcile through one
##      door (`refresh_gear_visuals`).
##   2. Six bodies (3 species x male/female) existed while nothing let a player
##      choose one: creation wrote a character with an empty body_type, so the
##      body always resolved to the species default.
##
## LEGS (all driven through the real doors, not the helpers directly):
##   1-2. a body mounts, and equipping through `equip_item` draws the sword on
##        the authored bone (hand_r), exactly one node.
##   3-4. unequip removes it; re-equip draws exactly one again (no duplicates).
##   5.   a swap to an item with a different gear model replaces the node --
##        never two meshes in one slot.
##   6.   armour mounts on its own bone beside the weapon (two slots, two nodes).
##   7.   the SAME sword asset is scaled by each body: the female ratio and the
##        male ratio differ, and each equals its own profile's hand_r ratio.
##   8.   a saved bag reloaded through `from_dict` and attached to a body mounts
##        the gear it carries (the load path, not just the equip path).
##   9.   a gear record naming a bone the body lacks still equips its stats and
##        mounts nothing, and GearMount names the refusal.
##  10-13. the creation picker: it exists for a chosen species, offers both
##        presentations, writes the chosen body_type into the character data,
##        refuses an unauthored presentation by name, and saves body_type.
##
## Run: godot --headless --path game --script res://tests/test_gear_equip_path.gd
## Exit 0 = every leg observed. Failures print FAIL lines and exit 1.
extends SceneTree

const MAIN_HAND := 7
const CHEST := 2
const CANON_ARMOUR_WIDTH := 0.40

var _passed := 0
var _failed := 0
var _ds: Node = null


## A stand-in for a player body: the two members the gear seam reads (a mounted
## `body_model` root and the identity resolvers). Using a host keeps this gate
## on the equip door rather than on scene boot.
class GearHost extends Node3D:
	var body_model: Node3D = null
	var species_id: String = "human"
	var body_type: String = "male"
	## The WEAR law's duck surface (leg 15). The default is a high-level body
	## because the mount legs below equip authored canon pieces that really do
	## author level floors (the breastplate 10, the boots 4); the legs that JUDGE
	## requirements set the level they mean.
	var level: int = 60
	var character_class: String = "human_warrior"
	## PlayerBase's shape: the stats ride a dict behind get_stat, NOT one
	## property per stat, so the stat floor is judged through the accessor the
	## live body really exposes.
	var stats: Dictionary = {}

	func get_stat(stat_name: String) -> int:
		return int(stats.get(stat_name, 0))

	func resolve_species_id() -> String:
		return species_id

	func resolve_body_type() -> String:
		return body_type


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


func _finish() -> void:
	print("=== GEAR EQUIP PATH RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("GEAR EQUIP PATH RECEIPT PASSED")
		quit(0)
	else:
		push_error("GEAR EQUIP PATH RECEIPT FAILED")
		quit(1)


func _initialize() -> void:
	_run.call_deferred()


## Mount a species body and hang an inventory component on it.
func _make_body(species_id: String, body_type: String) -> Dictionary:
	var host := GearHost.new()
	host.name = "Host_%s_%s" % [species_id, body_type]
	host.species_id = species_id
	host.body_type = body_type
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body(species_id, body_type, _ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	host.body_model = mounted.get("root", null)
	var bag := InventoryComponent.new()
	host.add_child(bag)
	return {"host": host, "bag": bag, "mounted": mounted}


func _slot_of(bag, item_id: String) -> int:
	for i in bag.inventory_capacity():
		var it = bag.get_item(i)
		if it != null and str(it.id) == item_id:
			return i
	return -1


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


## An item the corpus does not need to carry: the swap fixture and the
## unknown-bone fixture are authored here so a test never ships as content.
func _fixture_item(item_id: String, model_id: String, bone: String,
		p_slot: int = Item.EquipSlot.MAIN_HAND,
		p_category: int = Item.ItemCategory.WEAPON) -> Item:
	var it := Item.new()
	it.id = item_id
	it.display_name = item_id
	it.item_category = p_category
	it.equip_slot = p_slot
	if p_category == Item.ItemCategory.WEAPON:
		it.weapon_type = Item.WeaponType.SWORD
	else:
		it.armor_type = Item.ArmorType.PLATE
	it.gear_model_id = model_id
	it.attach_bone = bone
	it.gear_fit = Item.GearFit.BONE
	it.stack_size = 1
	it.sell_price = 1
	it.buy_price = 1
	return it


func _run() -> void:
	print("--- GEAR EQUIP PATH RECEIPT ---")
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_check(_ds != null, "DataService autoload is present")
	if _ds == null:
		_finish()
		return

	var sword: Item = load("res://data/items/item_gear_sword_canon.tres").duplicate(true)
	var plate: Item = load("res://data/items/item_gear_breastplate_canon.tres").duplicate(true)
	_check(sword != null and plate != null, "the authored gear items load")
	if sword == null or plate == null:
		_finish()
		return
	_check(not str(sword.gear_model_id).is_empty() and not str(plate.gear_model_id).is_empty(),
		"both items author a gear_model_id (they draw, not just add stats)")

	# --- 1-2. the body mounts, and equip DRAWS -----------------------------
	var male := _make_body("human", "male")
	await process_frame
	await process_frame
	var host: Node = male["host"]
	var bag = male["bag"]
	_check(host.body_model != null, "the male human body mounts")
	if host.body_model == null:
		_finish()
		return

	bag.add_item(sword)
	var sword_slot := _slot_of(bag, "item_gear_sword_canon")
	_check(sword_slot >= 0, "the sword lands in the bag (slot %d)" % sword_slot)
	var equipped: bool = bag.equip_item(sword_slot)
	_check(equipped, "equip_item accepts the sword through the REAL door")
	await process_frame
	await process_frame
	var skel := _find_skeleton(host.body_model)
	if skel != null:
		skel.force_update_all_bone_transforms()
	var hand_node: Node3D = bag.get_gear_node(MAIN_HAND)
	_check(hand_node != null, "equipping DRAWS the sword (a mounted node exists)")
	if hand_node != null:
		var parent := hand_node.get_parent()
		_check(parent is BoneAttachment3D and (parent as BoneAttachment3D).bone_name == "hand_r",
			"the sword hangs from the authored bone (hand_r)")
		_check(String(hand_node.name) == "gear_sword_canon",
			"the mounted node is the authored gear asset (%s)" % hand_node.name)
	_check(_gear_attachments(host).size() == 1,
		"exactly one gear attachment on the body (%d)" % _gear_attachments(host).size())

	# --- 3-4. unequip removes; re-equip draws exactly one -------------------
	var unequipped: bool = bag.unequip_item(MAIN_HAND)
	await process_frame
	_check(unequipped and bag.get_gear_node(MAIN_HAND) == null,
		"unequip_item removes the mounted sword")
	var again := _slot_of(bag, "item_gear_sword_canon")
	_check(again >= 0 and bag.equip_item(again), "the sword re-equips")
	await process_frame
	await process_frame
	_check(bag.get_gear_node(MAIN_HAND) != null and _gear_attachments(host).size() == 1,
		"re-equipping leaves EXACTLY one gear node (no duplicate on the bone)")

	# --- 5. a swap to a different model replaces the node -------------------
	var swap := _fixture_item("test_swap_blade", "gear_armor_chest_canon", "hand_r")
	bag.add_item(swap)
	var swap_slot := _slot_of(bag, "test_swap_blade")
	_check(swap_slot >= 0 and bag.equip_item(swap_slot, MAIN_HAND),
		"a second main-hand item equips over the first (swap)")
	await process_frame
	await process_frame
	var swapped: Node3D = bag.get_gear_node(MAIN_HAND)
	_check(swapped != null and String(swapped.name) == "gear_armor_chest_canon",
		"the swap replaced the mesh with the new item's model (%s)" %
			(swapped.name if swapped != null else "null"))
	_check(_gear_attachments(host).size() == 1,
		"the swap left one attachment, not two (%d)" % _gear_attachments(host).size())

	# --- 6. armour mounts on its own bone beside the weapon -----------------
	var plate_slot := -1
	bag.add_item(plate)
	plate_slot = _slot_of(bag, "item_gear_breastplate_canon")
	_check(plate_slot >= 0 and bag.equip_item(plate_slot), "the breastplate equips")
	await process_frame
	await process_frame
	var chest_node: Node3D = bag.get_gear_node(CHEST)
	_check(chest_node != null and chest_node.get_parent() is BoneAttachment3D
			and (chest_node.get_parent() as BoneAttachment3D).bone_name == "chest",
		"the breastplate mounts on the chest bone")
	_check(_gear_attachments(host).size() == 2,
		"weapon + armour are two nodes on two bones (%d)" % _gear_attachments(host).size())

	# --- 9 (early, so the count above is unaffected). an unknown bone -------
	# NOTE: a HAND change here would be denied by the equipment law's hotswap
	# window (two hand swaps in one burst is exactly what it exists to stop),
	# so the unknown-bone fixture takes the chest slot instead.
	var ghost := _fixture_item("test_ghost_bone", "gear_sword_canon", "tail",
		Item.EquipSlot.CHEST, Item.ItemCategory.ARMOR)
	bag.add_item(ghost)
	var ghost_slot := _slot_of(bag, "test_ghost_bone")
	var ghost_equipped: bool = bag.equip_item(ghost_slot)
	await process_frame
	_check(ghost_equipped and bag.get_gear_node(CHEST) == null,
		"an unknown attach bone equips its stats and mounts NOTHING (named refusal, no silent 1.0 fit)")

	# --- 7. one asset, two bodies, two scales ------------------------------
	var male_ratio: float = BodyProfile.for_body("human", "male").bone_scale("hand_r")
	var sword2: Item = load("res://data/items/item_gear_sword_canon.tres").duplicate(true)
	var female := _make_body("human", "female")
	await process_frame
	await process_frame
	var fhost: Node = female["host"]
	var fbag = female["bag"]
	_check(fhost.body_model != null, "the female human body mounts")
	if fhost.body_model != null:
		fbag.add_item(sword2)
		var fs := _slot_of(fbag, "item_gear_sword_canon")
		_check(fbag.equip_item(fs), "the female body equips the SAME sword item")
		await process_frame
		await process_frame
		var fnode: Node3D = fbag.get_gear_node(MAIN_HAND)
		var female_ratio: float = BodyProfile.for_body("human", "female").bone_scale("hand_r")
		_check(fnode != null and absf(fnode.scale.x - female_ratio) < 0.001,
			"the female sword scale is HER hand_r ratio (%.4f vs %.4f)" % [
				fnode.scale.x if fnode != null else -1.0, female_ratio])
		_check(absf(female_ratio - male_ratio) > 0.001,
			"the two bodies really do scale the one asset differently (%.4f vs %.4f)" % [
				female_ratio, male_ratio])
	else:
		_fail("the female human body did not mount")

	# --- 8. a LOADED bag mounts what it carries -----------------------------
	var blob: Dictionary = fbag.to_dict()
	var reloaded = InventoryComponent.from_dict(blob)
	var host3 := GearHost.new()
	host3.species_id = "human"
	host3.body_type = "male"
	root.add_child(host3)
	var rec3: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	var m3: Dictionary = PlayerBodyModel.mount_record(host3, rec3)
	host3.body_model = m3.get("root", null)
	host3.add_child(reloaded)
	await process_frame
	await process_frame
	await process_frame
	_check(reloaded.get_equipped(MAIN_HAND) != null,
		"the save carried the equipped sword (%s)" % str(reloaded.get_equipped(MAIN_HAND)))
	_check(reloaded.get_gear_node(MAIN_HAND) != null,
		"attaching a LOADED bag mounts its gear with no equip call (the load path)")

	# --- 14. a PAIR mounts twice through the REAL door ---------------------
	# Boots and pauldrons come in twos: ONE authored asset, mounted on the sided
	# bone and again on its mirror (the convention is rigstruct/skeleton.json's).
	# The failure this exists for is an unequip that frees one boot.
	var boots: Item = load("res://data/items/item_gear_boots_canon.tres").duplicate(true)
	_check(boots != null and bool(boots.gear_pair), "the authored boots are a pair")
	if boots != null:
		bag.add_item(boots)
		var bs := _slot_of(bag, "item_gear_boots_canon")
		var boots_ok: bool = bag.equip_item(bs) if bs >= 0 else false
		await process_frame
		await process_frame
		var feet_nodes: Array = bag.get_gear_nodes(Item.EquipSlot.FEET)
		_check(boots_ok and feet_nodes.size() == 2,
			"equipping the boots draws BOTH sides (got %d)" % feet_nodes.size())
		var foot_bones: Array = []
		var foot_scales: Array = []
		for n in feet_nodes:
			var par = n.get_parent()
			if par is BoneAttachment3D:
				foot_bones.append(str((par as BoneAttachment3D).bone_name))
			foot_scales.append(float((n as Node3D).scale.x))
		foot_bones.sort()
		_check(foot_bones == ["foot_l", "foot_r"],
			"the two boots hang from the mirrored pair (%s)" % str(foot_bones))
		_check(foot_scales.size() == 2 and absf(float(foot_scales[0]) - float(foot_scales[1])) < 0.0001
				and float(foot_scales[0]) > 0.0,
			"both sides take the SAME profile ratio (%s)" % str(foot_scales))
		var boots_off: bool = bag.unequip_item(Item.EquipSlot.FEET)
		await process_frame
		var left: Array = bag.get_gear_nodes(Item.EquipSlot.FEET)
		_check(boots_off and left.size() == 0,
			"unequipping frees BOTH boots, not one (%d left)" % left.size())

	# --- 10-13. the creation picker ---------------------------------------
	var scene := load("res://ui/menus/character_select.tscn")
	_check(scene != null, "character_select.tscn loads")
	if scene != null:
		var panel = scene.instantiate()
		root.add_child(panel)
		await process_frame
		panel._on_species_card_selected("human")
		await process_frame
		await process_frame
		var row = panel._presentation_row
		_check(row != null, "species selection builds the BODY picker row")
		if row != null:
			var tabs: Node = row.get_node_or_null("Tabs")
			_check(tabs != null and tabs.get_child_count() == 2,
				"the picker offers both presentations (%d)" %
					(tabs.get_child_count() if tabs != null else 0))
			if tabs != null:
				var male_btn := tabs.get_child(0) as Button
				var female_btn := tabs.get_child(1) as Button
				_check(not male_btn.disabled and not female_btn.disabled,
					"both presentations are offered for a species that authors both")
				_check(String(male_btn.text).to_lower() == "male"
						and String(female_btn.text).to_lower() == "female",
					"the tabs are named Male and Female (%s / %s)" % [male_btn.text, female_btn.text])
		panel._on_class_selected("human_warrior")
		panel._on_body_type_selected("female")
		var built = panel._build_character_data()
		_check(str(built.body_type) == "female",
			"the picker writes body_type into the created character (%s)" % str(built.body_type))
		_check(str(built.to_dict().get("body_type", "")) == "female",
			"body_type is saved with the character (it would otherwise reload as the default)")
		# The named refusal: an unauthored presentation does not replace the
		# choice the player made.
		panel._on_body_type_selected("other")
		_check(str(panel.selected_body_type) == "female",
			"an unauthored presentation is refused and the picker keeps the last choice")
		panel.queue_free()

	# --- 15. THE WEAR LAW: the item's requirements bite at the EQUIP door ---
	# `Item.required_level` / `required_class` / the three stat floors were read
	# by the vendor and by the use door, and by NOTHING on the equip door: a
	# level-1 body could wear a level-60 helm, and the fields read as decoration.
	var rookie := GearHost.new()
	rookie.name = "RookieLevel1"
	rookie.level = 1
	rookie.stats = {"strength": 5, "agility": 5, "intelligence": 5}
	root.add_child(rookie)
	var rbag := InventoryComponent.new()
	rookie.add_child(rbag)
	var veteran := GearHost.new()
	veteran.name = "VeteranLevel60"
	veteran.level = 60
	root.add_child(veteran)
	var vbag := InventoryComponent.new()
	veteran.add_child(vbag)

	var helm: Item = load("res://data/armors/arm_zenithforged_mail_helm.tres").duplicate(true)
	_check(helm != null and int(helm.required_level) > 1,
		"the helm authors a level floor (required_level %d)" %
			(int(helm.required_level) if helm != null else -1))
	if helm != null:
		var refusals: Array = []
		rbag.equip_transition_rejected.connect(func(v: Dictionary) -> void: refusals.append(v))
		rbag.add_item(helm.duplicate(true))
		var rs := _slot_of(rbag, str(helm.id))
		var wore: bool = rbag.equip_item(rs)
		_check(not wore and rbag.get_equipped(Item.EquipSlot.HEAD) == null,
			"a level-1 body is REFUSED the level-%d helm at the equip door" % int(helm.required_level))
		_check(rbag.get_item(rs) != null, "the refused helm stays in the bag")
		_check(not rbag.can_equip_in_slot(rbag.get_item(rs)),
			"the equip preview agrees with the door (no lit button for an illegal wear)")
		_check(not refusals.is_empty()
				and str(refusals[refusals.size() - 1].get("code")) == "requirement"
				and String(refusals[refusals.size() - 1].get("reason")).contains("level 60"),
			"the refusal names the requirement (%s)" %
				(str(refusals[refusals.size() - 1].get("reason")) if not refusals.is_empty() else "no verdict"))

		vbag.add_item(helm.duplicate(true))
		var vs := _slot_of(vbag, str(helm.id))
		_check(vbag.equip_item(vs) and vbag.get_equipped(Item.EquipSlot.HEAD) != null,
			"a level-60 body wears the SAME helm (the law judges the body, not the item)")

		# The class floor is its own sentence: a sorcerer cannot wear the
		# warrior chest even at the item's own level.
		var wizard := GearHost.new()
		wizard.name = "WizardLevel60"
		wizard.level = 60
		wizard.character_class = "human_sorcerer"
		root.add_child(wizard)
		var wbag := InventoryComponent.new()
		wizard.add_child(wbag)
		var chest: Item = load("res://data/armors/arm_warrior_chest.tres").duplicate(true)
		_check(chest != null and str(chest.required_class) != "",
			"the warrior chest authors a class floor (%s)" %
				(str(chest.required_class) if chest != null else "none"))
		if chest != null:
			wbag.add_item(chest)
			var cs := _slot_of(wbag, str(chest.id))
			_check(not wbag.equip_item(cs),
				"another class is refused the class armour even at its level")

		# The STAT floor, read through the body's own get_stat (the live player
		# shape). wep_iron_axe authors strength 5 at level 5, so a level-60 body
		# with no strength is refused by the STAT, not by the level.
		var weakling := GearHost.new()
		weakling.name = "StrongHandNone"
		weakling.level = 60
		weakling.stats = {"strength": 0}
		root.add_child(weakling)
		var xbag := InventoryComponent.new()
		weakling.add_child(xbag)
		var axe: Item = load("res://data/weapons/wep_iron_axe.tres").duplicate(true)
		_check(axe != null and int(axe.required_strength) > 0,
			"the axe authors a strength floor (%d)" %
				(int(axe.required_strength) if axe != null else -1))
		if axe != null:
			xbag.add_item(axe.duplicate(true))
			var axe_slot := _slot_of(xbag, str(axe.id))
			var stat_why: String = xbag.wear_refusal(xbag.get_item(axe_slot))
			_check(not xbag.equip_item(axe_slot) and stat_why.contains("requires strength"),
				"a body below the strength floor is refused by the STAT (%s)" % stat_why)
			weakling.stats = {"strength": int(axe.required_strength)}
			var axe_slot2 := _slot_of(xbag, str(axe.id))
			_check(xbag.equip_item(axe_slot2),
				"the same body with the strength the axe asks for wears it")

	# --- 16. THE CLASS LEFT THE WEAR LAW, AND IT MUST NOT COME BACK ---
	# `CharacterClass.can_equip_item()` was dead (no caller) AND wrong: it
	# compared `item.equip_slot` (an int enum) to the slot NAME strings, so every
	# branch fell through and the method answered `true` for everything. A
	# second copy of a law that already has an owner is the drift this gate
	# forbids, so the class must declare no equip predicate at all.
	var class_script: Script = load("res://core/schemas/character_class.gd")
	_check(class_script != null, "the class schema loads")
	if class_script != null:
		var probe = class_script.new()
		_check(not probe.has_method("can_equip_item"),
			"the class declares no equip predicate (the item owns the wear law)")
		probe = null
	var class_src := FileAccess.get_file_as_string("res://core/schemas/character_class.gd")
	_check(class_src.find("func can_equip_item") == -1,
		"no `can_equip_item` function is left in the class schema")
	var item_src := FileAccess.get_file_as_string("res://core/schemas/item.gd")
	_check(item_src.find("func wear_refusal") != -1,
		"the item schema still owns `wear_refusal`")

	_finish()
