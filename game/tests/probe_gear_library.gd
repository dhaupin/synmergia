## probe_gear_library.gd -- gate: the T102 gear library is authored, wears, and mounts.
##
## T102-SYN-PG07M added fourteen sculta-authored gear models (eight weapons, two
## armour pieces, four accessories) and wired them onto every equipment record
## in data/weapons, data/armors and data/accessories that a model now covers.
## This probe is the gate for that library, and it reads the SHIPPED files:
##
##   A. records: all 14 new ModelData records resolve through DataService,
##      validate, name their own GLB, and carry the sculta provenance; the gear
##      folder holds 31 records (12 canon + 14 sculta + the longsword door proof
##      + the leather chestpiece, legguards and boots, the armour half of that door)
##   B. meshes: every new GLB loads as a PackedScene, has volume, holds the
##      origin inside its bounds (the attach point law), and measures the
##      authored size
##   C. items: all 108 weapons, 79 armors and 41 accessories that a model
##      covers name a recorded model, a canon bone, an implemented fit mode, a
##      girth region the profiles author, and a pair only on a sided bone; the
##      11 rings stay model-less (no finger bone in the canon skeleton)
##   D. coverage: the per-model item counts are pinned, so a record that loses
##      or changes its model is caught
##   E. mounts: one item per new model mounts on the real human body through
##      GearMount at the profile's own ratio; paired pieces mount both sides
##
## No GPU: decoded geometry, records and numbers only.
## Run: godot --headless --path game --script res://tests/probe_gear_library.gd

extends SceneTree

const ItemSchema = preload("res://core/schemas/item.gd")
const GearMount = preload("res://core/equipment/gear_mount.gd")
const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")
const BodyProfileScript = preload("res://core/schemas/body_profile.gd")

const GEAR_DIR := "res://data/models/gear"
const MODEL_ROOT := "res://data/models/gear/"
const SKELETON_PATH := "res://rigstruct/skeleton.json"
const PROFILES_PATH := "res://data/body/profiles.json"
const SIZE_TOLERANCE_M: float = 0.05

## The fourteen new sculta-authored models and their authored Godot-space size
## (x width, y height, z depth), measured from the exported GLB.
const NEW_SIZES := {
	"gear_mace": Vector3(0.24, 0.925, 0.225),
	"gear_sword_longsword": Vector3(0.296, 1.062, 0.066),
	"gear_spear": Vector3(0.144, 2.315, 0.079),
	"gear_lance": Vector3(0.286, 2.46, 0.286),
	"gear_scythe": Vector3(0.088, 1.775, 0.76),
	"gear_bow": Vector3(0.048, 1.306, 0.229),
	"gear_crossbow": Vector3(0.66, 0.8, 0.137),
	"gear_wand": Vector3(0.096, 0.594, 0.096),
	"gear_relic": Vector3(0.353, 0.794, 0.104),
	"gear_legs": Vector3(0.383, 0.417, 0.315),
	"gear_bracers": Vector3(0.13, 0.26, 0.149),
	"gear_amulet": Vector3(0.214, 0.205, 0.23),
	"gear_bracelet": Vector3(0.126, 0.058, 0.126),
	"gear_breather": Vector3(0.344, 0.262, 0.289),
	"gear_tablet": Vector3(0.216, 0.358, 0.071),
	"gear_armor_leather_chest": Vector3(0.438, 0.505, 0.34),
	"gear_armor_leather_legs": Vector3(0.432, 0.36, 0.334),
	"gear_armor_leather_boots": Vector3(0.165, 0.42, 0.305),
	# A pauldron rides the CLAVICLE, whose local Y runs outboard: this asset
	# measures 0.400 across the shoulder, 0.400 front to back, 0.300 tall. The
	# brief's "0.86 m across the pair" is 2 x (0.06 m between the clavicle heads
	# + 0.37 m of shell).
	"gear_armor_bulwark_pauldrons": Vector3(0.4, 0.4, 0.3),
}

## Per-model item counts across data/weapons + data/armors + data/accessories.
const EXPECTED_COUNTS := {
	"gear_sword_canon": 15,
	"gear_sword_longsword": 1,
	"gear_armor_bulwark_pauldrons": 1,
	"gear_axe_canon": 6,
	"gear_mace": 8,
	"gear_dagger_canon": 11,
	"gear_bow": 8,
	"gear_crossbow": 8,
	"gear_staff_canon": 23,
	"gear_wand": 10,
	"gear_spear": 6,
	"gear_shield_canon": 9,
	"gear_lance": 2,
	"gear_scythe": 1,
	"gear_relic": 2,
	"gear_legs": 11,
	"gear_bracers": 11,
	"gear_boots_canon": 8,
	"gear_pauldrons_canon": 6,
	"gear_armor_chest_canon": 14,
	"gear_harness_canon": 11,
	"gear_girdle_canon": 7,
	"gear_cloak_canon": 7,
	"gear_amulet": 8,
	"gear_bracelet": 8,
	"gear_breather": 5,
	"gear_tablet": 8,
	"gear_helm_canon": 10,
	"gear_armor_leather_chest": 1,
	"gear_armor_leather_legs": 1,
	"gear_armor_leather_boots": 1,
}

const EQUIP_DIRS := ["res://data/weapons", "res://data/armors", "res://data/accessories"]

var _passed := 0
var _failed := 0
var _ds: Node = null


class GearHost extends Node3D:
	var body_model: Node3D = null
	var species_id: String = "human"
	var body_type: String = "male"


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
	print("=== GEAR LIBRARY PROBE: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("GEAR LIBRARY PROBE PASSED")
		quit(0)
	else:
		push_error("GEAR LIBRARY PROBE FAILED")
		quit(1)


func _initialize() -> void:
	_run.call_deferred()


func _tres_files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".tres"):
			out.append(fname)
		fname = dir.get_next()
	out.sort()
	return out


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _canon_bones() -> Array:
	var out: Array = []
	for b in _read_json(SKELETON_PATH).get("bones", []):
		out.append(str((b as Dictionary).get("name", "")))
	return out


func _girth_regions() -> Dictionary:
	var out := {}
	for prof in _read_json(PROFILES_PATH).get("profiles", []):
		if prof is Dictionary:
			for region in (prof as Dictionary).get("girth", {}).keys():
				out[str(region)] = true
	return out


func _merged_aabb(n: Node, parent: Transform3D) -> AABB:
	var xf: Transform3D = parent * (n as Node3D).transform if n is Node3D else parent
	var out := AABB()
	var has := [false]
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = xf * (n as MeshInstance3D).get_aabb()
		has[0] = true
	for c in n.get_children():
		var child: AABB = _merged_aabb(c, xf)
		if child.size == Vector3.ZERO:
			continue
		if bool(has[0]):
			out = out.merge(child)
		else:
			out = child
			has[0] = true
	return out


func _measure_asset(path: String) -> AABB:
	if not ResourceLoader.exists(path):
		return AABB()
	var packed := load(path) as PackedScene
	if packed == null:
		return AABB()
	var host := Node3D.new()
	root.add_child(host)
	var inst := packed.instantiate()
	host.add_child(inst)
	var box: AABB = _merged_aabb(inst, Transform3D.IDENTITY)
	host.queue_free()
	return box


func _mounts_of(n: Node) -> int:
	var count := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		count += 1
	for c in n.get_children():
		count += _mounts_of(c)
	return count

## A mounted piece's box in WORLD space. A BoneAttachment's transform comes from
## the skeleton pose, so a walk over LOCAL transforms reports the piece at the
## origin -- the worn span is a measurement, not a file property.
func _world_aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
		first = false
	for c in n.get_children():
		var b: AABB = _world_aabb(c)
		if b.size == Vector3.ZERO:
			continue
		out = b if first else out.merge(b)
		first = false
	return out



func _run() -> void:
	print("--- GEAR LIBRARY PROBE (T102-SYN-PG07M) ---")
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_check(_ds != null, "DataService autoload is present")
	if _ds == null:
		_finish()
		return
	if not _ds._loaded:
		_ds.load_all_data()

	# --- A. records --------------------------------------------------------
	var gear_files := _tres_files(GEAR_DIR)
	_check(gear_files.size() == 31, "the gear model folder holds 31 records (got %d)" % gear_files.size())
	for model_id in NEW_SIZES.keys():
		var mid := str(model_id)
		var model: ModelData = _ds.get_model(mid)
		_check(model != null, "%s resolves a ModelData record" % mid)
		if model == null:
			continue
		var errs: PackedStringArray = model.validate()
		_check(errs.is_empty(), "%s record validates (%s)" % [mid, "; ".join(errs)])
		_check(int(model.kind) == 1, "%s is a kind-1 gear model" % mid)
		_check(model.asset_path == MODEL_ROOT + mid + ".glb", "%s asset path follows the registry law" % mid)
		_check(ResourceLoader.exists(model.asset_path), "%s GLB exists" % mid)
		_check(load(model.asset_path) is PackedScene, "%s GLB imports as a PackedScene" % mid)
		_check(FileAccess.file_exists("res://data/art/src/%s/%s.sculta" % [mid, mid]),
			"%s keeps its sculta source beside the art tree" % mid)
		_check(str(model.generator).contains("sculta") and str(model.license) == "MIT",
			"%s carries sculta provenance and the MIT licence" % mid)

	# --- B. meshes ---------------------------------------------------------
	for model_id in NEW_SIZES.keys():
		var mid := str(model_id)
		var box: AABB = _measure_asset(MODEL_ROOT + mid + ".glb")
		_check(box.size.x > 0.0 and box.size.y > 0.0 and box.size.z > 0.0,
			"%s mesh has volume (%.3f x %.3f x %.3f m)" % [mid, box.size.x, box.size.y, box.size.z])
		_check(box.grow(0.01).has_point(Vector3.ZERO),
			"%s holds the origin inside its bounds (the attach point)" % mid)
		var want: Vector3 = NEW_SIZES[mid]
		_check(absf(box.size.x - want.x) <= SIZE_TOLERANCE_M and absf(box.size.y - want.y) <= SIZE_TOLERANCE_M
				and absf(box.size.z - want.z) <= SIZE_TOLERANCE_M,
			"%s measures the authored size (%.3f x %.3f x %.3f m)" % [mid, box.size.x, box.size.y, box.size.z])

	# --- C/D. items and coverage ------------------------------------------
	var canon_bones := _canon_bones()
	_check(canon_bones.size() == 20, "canon skeleton parses (%d bones)" % canon_bones.size())
	var girth_regions := _girth_regions()
	_check(girth_regions.size() >= 4, "body profiles author the girth regions (%s)" % str(girth_regions.keys()))
	var rig := RigStruct.get_instance()
	var profile: BodyProfile = BodyProfileScript.for_body("human", "male")
	_check(profile != null, "the human male body profile resolves")
	var counts := {}
	var wired := {"weapons": 0, "armors": 0, "accessories": 0}
	var rings_without_model := 0
	var bad_model: Array = []
	var bad_bone: Array = []
	var bad_fit: Array = []
	var bad_region: Array = []
	var bad_pair: Array = []
	var bad_ratio: Array = []
	var first_item_by_model := {}
	for dir_path in EQUIP_DIRS:
		var folder := str(dir_path).get_file()
		for fname in _tres_files(str(dir_path)):
			var item := load("%s/%s" % [str(dir_path), str(fname)]) as ItemSchema
			if item == null:
				continue
			var model_id := str(item.gear_model_id)
			if model_id.is_empty():
				if folder == "accessories" and int(item.accessory_type) == ItemSchema.AccessoryType.RING:
					rings_without_model += 1
				continue
			wired[folder] = int(wired[folder]) + 1
			counts[model_id] = int(counts.get(model_id, 0)) + 1
			if not first_item_by_model.has(model_id):
				first_item_by_model[model_id] = item
			if not EXPECTED_COUNTS.has(model_id):
				bad_model.append("%s -> %s" % [item.id, model_id])
				continue
			var model: ModelData = _ds.get_model(model_id)
			if model == null or not ResourceLoader.exists(MODEL_ROOT + model_id + ".glb"):
				bad_model.append("%s -> %s (no asset)" % [item.id, model_id])
			if not canon_bones.has(str(item.attach_bone)):
				bad_bone.append("%s -> %s" % [item.id, item.attach_bone])
			var fit := int(item.gear_fit)
			if not (fit in [ItemSchema.GearFit.BONE, ItemSchema.GearFit.GIRTH, ItemSchema.GearFit.HEIGHT]):
				bad_fit.append("%s -> %d" % [item.id, fit])
			elif fit == ItemSchema.GearFit.GIRTH:
				if not girth_regions.has(str(item.gear_region)) or str(item.gear_region).is_empty():
					bad_region.append("%s -> %s" % [item.id, item.gear_region])
			elif not str(item.gear_region).is_empty():
				bad_region.append("%s -> %s (fit %d takes no region)" % [item.id, item.gear_region, fit])
			if bool(item.gear_pair) and str(rig.mirror_bone(str(item.attach_bone))).is_empty():
				bad_pair.append("%s -> %s" % [item.id, item.attach_bone])
			if profile != null:
				var fitted: Dictionary = GearMount.fit_ratio(item, profile)
				if not str(fitted.get("why", "x")).is_empty() or float(fitted.get("ratio", 0.0)) <= 0.0:
					bad_ratio.append("%s -> %s" % [item.id, str(fitted.get("why", ""))])

	_check(int(wired["weapons"]) == 108, "every weapon record names a gear model (got %d of 108)" % int(wired["weapons"]))
	_check(int(wired["armors"]) == 79, "every armor record names a gear model (got %d of 79)" % int(wired["armors"]))
	_check(int(wired["accessories"]) == 41, "41 accessory records name a gear model (got %d)" % int(wired["accessories"]))
	_check(rings_without_model == 11, "11 ring records stay model-less, no finger bone exists (got %d)" % rings_without_model)
	_check(bad_model.is_empty(), "every wired item names a recorded model with a GLB on disk (%s)" % str(bad_model))
	_check(bad_bone.is_empty(), "every wired item attaches to a canon bone (%s)" % str(bad_bone))
	_check(bad_fit.is_empty(), "every wired item names an implemented fit mode (%s)" % str(bad_fit))
	_check(bad_region.is_empty(), "every GIRTH item names an authored region and no other fit names one (%s)" % str(bad_region))
	_check(bad_pair.is_empty(), "every paired item hangs on a sided bone with a mirror (%s)" % str(bad_pair))
	_check(bad_ratio.is_empty(), "GearMount.fit_ratio accepts every wired item on human/male (%s)" % str(bad_ratio))

	var count_drift: Array = []
	for model_id in EXPECTED_COUNTS.keys():
		var mid := str(model_id)
		if int(counts.get(mid, 0)) != int(EXPECTED_COUNTS[mid]):
			count_drift.append("%s %d != %d" % [mid, int(counts.get(mid, 0)), int(EXPECTED_COUNTS[mid])])
	_check(counts.size() == EXPECTED_COUNTS.size(),
		"the wired items cover exactly the %d gear models (got %d)" % [EXPECTED_COUNTS.size(), counts.size()])
	_check(count_drift.is_empty(), "every gear model keeps its pinned item count (%s)" % str(count_drift))
	_check(first_item_by_model.size() == EXPECTED_COUNTS.size(),
		"every gear model has at least one wearer (%d)" % first_item_by_model.size())

	# The twelve canon items in data/items keep naming the canon gear table.
	var canon_items := 0
	var canon_ok := true
	for fname in _tres_files("res://data/items"):
		if not str(fname).begins_with("item_gear_"):
			continue
		var it := load("res://data/items/" + str(fname)) as ItemSchema
		if it == null:
			continue
		canon_items += 1
		if str(it.gear_model_id).is_empty() or _ds.get_model(str(it.gear_model_id)) == null:
			canon_ok = false
	_check(canon_items == 12 and canon_ok, "the 12 canon gear items still resolve their models (got %d)" % canon_items)

	# --- E. mounts ---------------------------------------------------------
	var host := GearHost.new()
	host.name = "GearProbeHost"
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	host.body_model = mounted.get("root", null)
	await process_frame
	await process_frame
	_check(host.body_model != null, "the human male body mounts for the mount leg")
	if host.body_model != null and profile != null:
		for model_id in NEW_SIZES.keys():
			var mid := str(model_id)
			var item: ItemSchema = first_item_by_model.get(mid, null)
			if item == null:
				_fail("%s has no item to mount" % mid)
				continue
			var res: Dictionary = GearMount.mount(host.body_model, item, profile, _ds)
			var node: Node3D = res.get("node", null)
			var nodes: Array = res.get("nodes", [])
			_check(node != null and String(node.name) == mid and _mounts_of(node) > 0,
				"%s mounts on the real body through %s (%d mesh(es))" % [mid, item.id,
					_mounts_of(node) if node != null else 0])
			var fitted: Dictionary = GearMount.fit_ratio(item, profile)
			_check(node != null and absf(node.scale.x - float(fitted.get("ratio", -1.0))) < 0.001,
				"%s takes the body profile's own ratio (%.4f)" % [mid, float(fitted.get("ratio", 0.0))])
			if bool(item.gear_pair):
				var bones_n: Array = []
				for n in nodes:
					var par = (n as Node).get_parent()
					if par is BoneAttachment3D:
						bones_n.append(str((par as BoneAttachment3D).bone_name))
				bones_n.sort()
				var mirror := str(rig.mirror_bone(str(item.attach_bone)))
				var want_bones: Array = [str(item.attach_bone), mirror]
				want_bones.sort()
				_check(nodes.size() == 2 and bones_n == want_bones,
					"%s is a pair: two attachments on %s" % [mid, str(bones_n)])
			else:
				_check(nodes.size() == 1, "%s mounts exactly one attachment (%d)" % [mid, nodes.size()])
			for n in nodes:
				var att = (n as Node).get_parent()
				if att != null:
					att.queue_free()
		# The brief authors the pauldrons as "0.86 m across the pair", and no single
		# asset can show that: the pair is the ITEM's gear_pair mounting the SAME
		# asset on both clavicles. So measure what is WORN, not what is filed.
		var bulwark_item: ItemSchema = first_item_by_model.get("gear_armor_bulwark_pauldrons", null)
		if host.body_model != null and bulwark_item != null:
			var worn_res: Dictionary = GearMount.mount(host.body_model, bulwark_item, profile, _ds)
			await process_frame
			await process_frame
			var worn := AABB()
			var worn_first := true
			for n in worn_res.get("nodes", []):
				var wb: AABB = _world_aabb(n)
				if wb.size == Vector3.ZERO:
					continue
				worn = wb if worn_first else worn.merge(wb)
				worn_first = false
			_check(absf(worn.size.x - 0.86) <= 0.05,
				"the bulwark pair spans the brief's 0.86 m across the shoulders (got %.3f m)" % worn.size.x)
			for n in worn_res.get("nodes", []):
				var worn_att = (n as Node).get_parent()
				if worn_att != null:
					worn_att.queue_free()
			await process_frame
		await process_frame
	host.queue_free()
	await process_frame

	_finish()
