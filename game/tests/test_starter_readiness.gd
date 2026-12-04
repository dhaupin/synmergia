## test_starter_readiness.gd - a brand-new character is READY, asserted over
## the whole catalog instead of a hand-picked pair.
##
## A playable identity is a species x class pair: 3 species x 6 roles = 18
## classes. The starter kit is authored PER ROLE (StarterKitData), so one role
## row is the only thing standing between three classes and an empty bag --
## which is exactly how half the roster shipped weaponless.
##
## Legs:
##   1. Catalog shape: 21 class records, 18 playable (role 1..6), 3 GM.
##   2. Every playable class carries positive crit_chance_bonus AND
##      crit_damage_bonus (AGENTS.md: a class left at 0.0 is a bug).
##   3. Every playable class's role kit is NON-EMPTY (a new body with only
##      the tablet is not a kit).
##   4. Every kit id resolves to a real item record.
##   5. Every kit item is LEGAL for every class in that role at level 1:
##      required_level <= 1, required_class empty or matching, the weapon
##      family permitted by the class's own can_use_* flags, and its
##      required_* stats affordable by the class's base_stats.
##   6. The kit fits the container capacity the record declares (24 base
##      inventory slots), read through the one container catalog.
##   7. The guaranteed tablet exists, resolves, is soulbound and names the
##      TABLET equip slot (the interaction tool cannot be a soft lock).
##   8. Class-flavoured weapons are COHERENT, not merely counted: every one
##      names a real class, every playable class owns exactly two (entry +
##      master tier), every in-lane flavour is legal for its OWN owner (family
##      permitted by that class's flags, stat needs affordable, required_level
##      reachable at its own item_level), the two SHIELD flavours are named
##      off-hands whose owners still hold steel, and the catalog never shrinks.
##      REPORTED (not asserted): no entry-tier flavour is usable at level 1,
##      and the kit record is keyed by ROLE, so a required_class weapon cannot
##      ride a role row -- class-flavoured starters need 18 entry-tier records
##      plus an items_by_class key.
##
## Run headless:
##   cd game && godot --headless --path . --script res://tests/test_starter_readiness.gd
## Exit 0 = all pass.

extends SceneTree

const ItemScript = preload("res://core/schemas/item.gd")
const ContainerSchema = preload("res://core/schemas/container_schema.gd")
const ContainerConfigData = preload("res://core/schemas/container_config_data.gd")

const CLASS_DIR := "res://data/classes"
const WEAPON_DIR := "res://data/weapons"
const ITEM_DIRS := ["items", "weapons", "armors", "accessories", "consumables"]

## The six playable roles. GM (0) is admin-only and never a fresh character.
const PLAYABLE_ROLES := [1, 2, 3, 4, 5, 6]

## Weapon families a class capability flag admits. A weapon family is one of
## these three lanes; a type in none of them (SHIELD, NONE) is not a weapon
## the kit hands out and is refused by name rather than assumed legal.
const MELEE_FAMILY := ["SWORD", "AXE", "MACE", "DAGGER", "SPEAR", "LANCE", "SCYTHE"]
const RANGED_FAMILY := ["BOW", "CROSSBOW"]
const STAFF_FAMILY := ["STAFF", "WAND", "RELIC"]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("--- STARTER READINESS: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  [FAIL] ", msg)


func _class_records() -> Array:
	var out: Array = []
	var dir := DirAccess.open(CLASS_DIR)
	if dir == null:
		return out
	for fn in dir.get_files():
		if not fn.ends_with(".tres"):
			continue
		var rec = load("%s/%s" % [CLASS_DIR, fn])
		if rec != null:
			out.append({"file": fn, "rec": rec})
	out.sort_custom(func(a, b): return str(a["file"]) < str(b["file"]))
	return out


## The one item resolver: the same directory ladder the grant path walks, so
## a kit id this test calls resolvable is one StarterKitService can grant.
func _item_record(item_id: String):
	for directory in ITEM_DIRS:
		var path := "res://data/%s/%s.tres" % [directory, item_id]
		if ResourceLoader.exists(path):
			return load(path)
	return null


func _weapon_type_name(weapon_type: int) -> String:
	var keys: Dictionary = ItemScript.WeaponType
	for key in keys.keys():
		if int(keys[key]) == weapon_type:
			return str(key)
	return "NONE"


## Is this weapon family permitted by the class's own capability flags?
func _family_allowed(rec, weapon_type: int) -> bool:
	var name := _weapon_type_name(weapon_type)
	if MELEE_FAMILY.has(name):
		return bool(rec.get("can_use_melee_weapons"))
	if RANGED_FAMILY.has(name):
		return bool(rec.get("can_use_ranged_weapons"))
	if STAFF_FAMILY.has(name):
		return bool(rec.get("can_use_staves"))
	return false


func _stats_affordable(rec, item) -> bool:
	var base: Dictionary = rec.get("base_stats")
	var pairs := {
		"required_strength": "strength",
		"required_agility": "agility",
		"required_intelligence": "intelligence",
	}
	for need_key in pairs.keys():
		var need := int(item.get(need_key))
		if need <= 0:
			continue
		var have := int(base.get(pairs[need_key], 0))
		if have < need:
			return false
	return true


func _run() -> void:
	var ds: Node = root.get_node_or_null("DataService")
	_assert(ds != null and ds.has_method("get_starter_kits"),
		"DataService exposes the starter kit record")
	if ds == null or not ds.has_method("get_starter_kits"):
		return
	var kit = ds.call("get_starter_kits")
	_assert(kit != null and kit.is_valid(), "starter kit record loads and is valid")
	if kit == null or not kit.is_valid():
		return

	var classes := _class_records()
	var playable: Array = []
	var gm: Array = []
	for entry in classes:
		var role := int(entry["rec"].get("role"))
		if PLAYABLE_ROLES.has(role):
			playable.append(entry)
		elif role == 0:
			gm.append(entry)
	print("  classes: %d records, %d playable, %d GM" % [classes.size(), playable.size(), gm.size()])
	_assert(classes.size() == 21, "21 class records on disk (got %d)" % classes.size())
	_assert(playable.size() == 18, "18 playable class records (got %d)" % playable.size())
	_assert(gm.size() == 3, "3 GM class records (got %d)" % gm.size())

	# --- 2. crit identity on every playable class ---------------------------
	var crit_ok := 0
	for entry in playable:
		var rec = entry["rec"]
		var chance := float(rec.get("crit_chance_bonus"))
		var damage := float(rec.get("crit_damage_bonus"))
		if chance > 0.0 and damage > 0.0:
			crit_ok += 1
		else:
			_assert(false, "%s authors positive crit bonuses (chance %.3f, damage %.3f)" % [entry["file"], chance, damage])
	_assert(crit_ok == playable.size(), "crit identity on %d of %d playable classes" % [crit_ok, playable.size()])

	# --- 3. every role kit is non-empty ------------------------------------
	var kit_ok := 0
	var roles_seen: Array = []
	for entry in playable:
		var role := int(entry["rec"].get("role"))
		if roles_seen.has(role):
			continue
		roles_seen.append(role)
		var items: Array = kit.call("items_for", role)
		if items.is_empty():
			_assert(false, "role %d has a NON-EMPTY starter kit" % role)
			continue
		kit_ok += 1
	_assert(kit_ok == PLAYABLE_ROLES.size(),
		"a non-empty kit for %d of %d playable roles" % [kit_ok, PLAYABLE_ROLES.size()])

	# --- 4. every kit id resolves ------------------------------------------
	var kit_ids: Array = []
	for role in PLAYABLE_ROLES:
		for item_id in kit.call("items_for", role):
			if not kit_ids.has(str(item_id)):
				kit_ids.append(str(item_id))
	for item_id in kit.call("guaranteed_for_all"):
		if not kit_ids.has(str(item_id)):
			kit_ids.append(str(item_id))
	var resolved := 0
	for item_id in kit_ids:
		var item = _item_record(item_id)
		if item != null:
			resolved += 1
		else:
			_assert(false, "kit id '%s' resolves to an item record" % item_id)
	_assert(resolved == kit_ids.size(),
		"%d of %d kit ids resolve" % [resolved, kit_ids.size()])

	# --- 5. level-1 legality, per class, per kit item -----------------------
	var legal_pairs := 0
	var total_pairs := 0
	for entry in playable:
		var rec = entry["rec"]
		var role := int(rec.get("role"))
		for item_id in kit.call("items_for", role):
			total_pairs += 1
			var item = _item_record(str(item_id))
			if item == null:
				continue
			var ok := true
			var why := ""
			var need_level := int(item.get("required_level"))
			if need_level > 1:
				ok = false
				why = "requires level %d" % need_level
			var need_class := str(item.get("required_class"))
			if ok and not need_class.is_empty() and need_class != str(rec.get("id")):
				ok = false
				why = "requires class '%s'" % need_class
			if ok and not _family_allowed(rec, int(item.get("weapon_type"))):
				ok = false
				why = "class cannot use weapon family %s" % _weapon_type_name(int(item.get("weapon_type")))
			if ok and not _stats_affordable(rec, item):
				ok = false
				why = "required stats exceed base_stats"
			if ok:
				legal_pairs += 1
			else:
				_assert(false, "%s may receive '%s' at level 1 (%s)" % [rec.get("id"), item_id, why])
	_assert(legal_pairs == total_pairs,
		"kit items legal for their class: %d of %d pairs" % [legal_pairs, total_pairs])

	# --- 6. the kit fits the declared container capacity -------------------
	var inv_row: Dictionary = ContainerConfigData.get_container(ContainerSchema.ContainerType.INVENTORY)
	_assert(not inv_row.is_empty(), "the container record declares an Inventory row")
	var base_slots := int(inv_row.get("base_slots", -1))
	_assert(base_slots > 0, "the Inventory row declares positive base_slots (got %d)" % base_slots)
	var biggest_kit := 0
	for role in PLAYABLE_ROLES:
		var n: int = kit.call("items_for", role).size() + kit.call("guaranteed_for_all").size()
		biggest_kit = maxi(biggest_kit, n)
	_assert(biggest_kit <= base_slots,
		"the largest role kit (%d items) fits base inventory (%d slots)" % [biggest_kit, base_slots])

	# --- 7. the guaranteed tablet ------------------------------------------
	var guaranteed: Array = kit.call("guaranteed_for_all")
	_assert(guaranteed.size() == 1, "exactly one guaranteed item (got %d)" % guaranteed.size())
	for item_id in guaranteed:
		var tablet = _item_record(str(item_id))
		_assert(tablet != null, "guaranteed '%s' resolves" % item_id)
		if tablet != null:
			_assert(bool(tablet.get("soulbound")), "guaranteed '%s' is soulbound" % item_id)
			_assert(int(tablet.get("equip_slot")) == ItemScript.EquipSlot.TABLET,
				"guaranteed '%s' names the TABLET equip slot" % item_id)

	# --- 8. class-flavoured weapons: the flavour a class actually owns ------
	# Every playable class authors TWO flavoured weapons: an entry tier
	# (item_level 10) and a starmetal master tier (40). A flavour its own
	# owner cannot hold is a data bug, so this section asserts the coherence
	# law instead of only counting records:
	#   8a every flavour names a class that EXISTS, and every playable class
	#      owns one (an unflavoured "class weapon" would silently be anybody's)
	#   8b every playable class owns exactly two -- one entry, one master
	#   8c every in-lane flavour (melee / ranged / staff) is legal for its OWN
	#      owner: the family is permitted by that class's flags, the stat needs
	#      are affordable by its base_stats, and required_level is reachable
	#      at its own item_level
	#   8d the two SHIELD flavours are off-hands, not kit weapons: named, and
	#      each owner still holds a melee weapon
	#   8e 18 entry + 18 master, and the catalog never shrinks (a floor)
	# REPORTED, not asserted -- closing it needs records and a schema field
	# this lane does not own: no entry-tier class flavour is usable at level 1,
	# and the kit record is keyed by ROLE, so a required_class weapon can never
	# ride a role row (the other two classes in the role would receive it).
	var class_weapons: Array = []
	var by_class: Dictionary = {}
	var known_classes: Dictionary = {}
	for entry in classes:
		known_classes[str(entry["rec"].get("id"))] = entry["rec"]
	var weapon_dir := DirAccess.open(WEAPON_DIR)
	if weapon_dir != null:
		for fn in weapon_dir.get_files():
			if not fn.ends_with(".tres"):
				continue
			var w = load("%s/%s" % [WEAPON_DIR, fn])
			if w == null:
				continue
			var holder := str(w.get("required_class"))
			if holder.is_empty():
				continue
			class_weapons.append(w)
			if not by_class.has(holder):
				by_class[holder] = []
			by_class[holder].append(w)

	# --- 8a. every flavour names a real class ------------------------------
	var named := 0
	for w in class_weapons:
		var holder := str(w.get("required_class"))
		if known_classes.has(holder):
			named += 1
		else:
			print("  [FAIL] %s names unknown class '%s'" % [w.get("id"), holder])
	_assert(named == class_weapons.size(),
		"every class flavour names a real class: %d of %d" % [named, class_weapons.size()])
	var covered := 0
	for entry in playable:
		if by_class.has(str(entry["rec"].get("id"))):
			covered += 1
		else:
			print("  [FAIL] %s ships NO flavoured weapon" % entry["rec"].get("id"))
	_assert(covered == playable.size(),
		"every playable class owns a flavour: %d of %d" % [covered, playable.size()])

	# --- 8b. one entry tier and one master tier each -----------------------
	var two_each := 0
	for entry in playable:
		var holder := str(entry["rec"].get("id"))
		var owned: Array = by_class.get(holder, [])
		if owned.size() == 2:
			two_each += 1
		else:
			print("  [FAIL] %s owns %d flavours (expected 2: entry + master)" % [holder, owned.size()])
	_assert(two_each == playable.size(),
		"two flavours (entry + master) on %d of %d classes" % [two_each, playable.size()])

	# --- 8c. coherence: a flavour its own owner can actually hold ----------
	var coherent := 0
	var in_lane := 0
	var shield_classes: Array = []
	var entry_damage_min := 9999
	var entry_damage_max := 0
	var level_one_flavours := 0
	for entry in playable:
		var rec = entry["rec"]
		var holder := str(rec.get("id"))
		for w in by_class.get(holder, []):
			var wid := str(w.get("id"))
			var need_level := int(w.get("required_level"))
			if need_level <= 1:
				level_one_flavours += 1
			if need_level <= 10:
				entry_damage_min = mini(entry_damage_min, int(w.get("weapon_damage_min")))
				entry_damage_max = maxi(entry_damage_max, int(w.get("weapon_damage_max")))
			var family := _weapon_type_name(int(w.get("weapon_type")))
			if family == "SHIELD":
				# An off-hand: the kit hands a held weapon, so it is excused from
				# 8c but NOT from coherence -- its owner must still hold steel.
				# Both tiers are shields, so the class joins the list once.
				if not shield_classes.has(holder):
					shield_classes.append(holder)
				_assert(bool(rec.get("can_use_melee_weapons")),
					"%s authors a SHIELD flavour and still holds a melee weapon" % holder)
				continue
			in_lane += 1
			var why := ""
			if not _family_allowed(rec, int(w.get("weapon_type"))):
				why = "family %s is not permitted by the class's own flags" % family
			elif not _stats_affordable(rec, w):
				why = "required stats exceed base_stats"
			elif need_level > int(w.get("item_level")):
				why = "required_level %d exceeds its own item_level %d" % [need_level, int(w.get("item_level"))]
			if why.is_empty():
				coherent += 1
			else:
				print("  [FAIL] %s cannot hold its own %s '%s' (%s)" % [holder, family, wid, why])
	_assert(in_lane > 0, "there are in-lane class flavours to check (got %d)" % in_lane)
	_assert(coherent == in_lane,
		"coherent class flavours: %d of %d in-lane" % [coherent, in_lane])

	# --- 8d. the two SHIELD flavours are off-hands, and only two -----------
	shield_classes.sort()
	_assert(shield_classes.size() == 2,
		"exactly two SHIELD flavours (got %d: %s)" % [shield_classes.size(), shield_classes])
	_assert(shield_classes == ["akkan_bulwark", "synthetic_warden"],
		"the SHIELD flavours belong to the two tower-shield classes (got %s)" % [shield_classes])

	# --- 8e. the structural floor: the tiers never vanish ------------------
	var entry_tier := 0
	var master_tier := 0
	for w in class_weapons:
		if int(w.get("required_level")) >= 40:
			master_tier += 1
		else:
			entry_tier += 1
	_assert(entry_tier == 18, "18 entry-tier class flavours (got %d)" % entry_tier)
	_assert(master_tier == 18, "18 master-tier class flavours (got %d)" % master_tier)
	_assert(class_weapons.size() >= 36,
		"the class-flavoured catalog never shrinks (36 floor, got %d)" % class_weapons.size())

	# --- REPORT: the level-1 gap and its two blockers ----------------------
	# Asserted above (8c/8e); only REPORTED here because closing it needs 18 new
	# entry-tier records at item_level 1 AND a per-class kit key, neither of which
	# this lane owns. The numbers are printed so the next round can size the job.
	var generic = _item_record("wep_iron_sword")
	var generic_band := "unresolved"
	if generic != null:
		generic_band = "%d-%d" % [int(generic.get("weapon_damage_min")), int(generic.get("weapon_damage_max"))]
	print("  REPORT: entry-tier class flavours deal %d-%d; the generic starter deals %s"
		% [entry_damage_min, entry_damage_max, generic_band])
	print("  REPORT: %d of %d class flavours are usable at level 1 -- every entry tier requires level 10"
		% [level_one_flavours, class_weapons.size()])
	print("  REPORT: lowering those to level 1 would hand a level-1 body a rare item_level-10 weapon,")
	print("  REPORT: so the honest fix is 18 entry-tier records (item_level 1, generic damage band).")
	print("  REPORT: the kit record is keyed by ROLE (StarterKitData.items_by_role), so a")
	print("  REPORT: required_class weapon cannot ride a role row -- the other two classes in the")
	print("  REPORT: role would receive it illegally. Class-flavoured starters need items_by_class.")
