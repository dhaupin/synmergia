extends SceneTree

## Gate: the GEAR SET is authored data, and the mesh matches its own record.
##
## The parts table (`data/models/gear/gear_parts.json`) is what the generator
## builds and what this gate reads, so a piece cannot drift from its record.
## Legs:
##   1. the record parses; every asset has a ModelData that validates and an
##      asset on disk under res://data/models/
##   2. every attach bone exists in the canon skeleton and every fit mode and
##      girth region is one the runtime implements (a fit nobody implements
##      would mount nothing at equip time, silently)
##   3. the MEASURED bounding box of the shipped .glb matches the parts table
##      and the authored `declared_m` intent -- measured from the mesh, never
##      from the generator's own print
##   4. the origin is inside the mesh: it IS the attach point (a grip, or an
##      armour piece's centre), which is what makes the one-scale fit law work
##   5. every asset has an ITEM whose slot, fit, bone and model id agree with
##      the record -- a piece with no item is a mesh nobody can wear
##   6. the 4-piece set mounts on BOTH human presentations from the SAME
##      assets, on four distinct bones, each scaled by that body's profile
##   7. a bad fit refuses by name and mounts nothing
##
## No GPU: everything here is decoded geometry, bone names and numbers.

const ItemSchema = preload("res://core/schemas/item.gd")

const RECORD_PATH: String = "res://data/models/gear/gear_parts.json"
const SKELETON_PATH: String = "res://rigstruct/skeleton.json"
const MODEL_ROOT: String = "res://data/models/gear/"

## Declared intent is a designer's rounding of a real piece, and the builder's
## boxes are exact, so the two are allowed to disagree by less than a finger.
const DECLARED_TOLERANCE_M: float = 0.03
## The parts table IS the build, so it is held tighter.
const PARTS_TOLERANCE_M: float = 0.02

var _passed := 0
var _failed := 0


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


func _initialize() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()

	var rec := _read_json(RECORD_PATH)
	if rec.is_empty():
		_fail("gear parts record parses (%s)" % RECORD_PATH)
		_finish()
		return
	var assets: Array = rec.get("assets", [])
	_check(assets.size() >= 11, "the record authors a gear roster (got %d assets)" % assets.size())
	var palette: Dictionary = rec.get("palette", {})
	var canon_bones := _canon_bones()
	_check(canon_bones.size() == 20, "canon skeleton parses (%d bones)" % canon_bones.size())
	var girth_regions := _girth_regions()
	_check(girth_regions.size() >= 4, "body profiles author girth regions (%s)" % str(girth_regions.keys()))

	var by_id := {}
	for asset in assets:
		var aid := str(asset.get("id", ""))
		by_id[aid] = asset
		var declared: Dictionary = asset.get("declared_m", {})
		var parts: Array = asset.get("parts", [])
		var fit: Dictionary = asset.get("fit", {})
		_check(not aid.is_empty(), "asset row names an id")
		_check(not parts.is_empty(), "%s authors parts (got %d)" % [aid, parts.size()])

		# --- 1. the record is installable ---
		var model: ModelData = ds.get_model(aid)
		_check(model != null, "%s resolves a ModelData record" % aid)
		if model == null:
			continue
		var errs := model.validate()
		_check(errs.is_empty(), "%s record validates (%s)" % [aid, "; ".join(errs)])
		_check(model.asset_path == MODEL_ROOT + aid + ".glb",
			"%s asset path follows the registry law (%s)" % [aid, model.asset_path])
		_check(ResourceLoader.exists(model.asset_path), "%s asset exists" % aid)

		# --- 2. the fit the record asks for is one the runtime implements ---
		var bone := str(fit.get("attach_bone", ""))
		var mode := str(fit.get("mode", ""))
		var region := str(fit.get("region", ""))
		_check(bone in canon_bones, "%s attaches to canon bone '%s'" % [aid, bone])
		_check(mode in ["BONE", "GIRTH", "HEIGHT"], "%s names an implemented fit ('%s')" % [aid, mode])
		if mode == "GIRTH":
			_check(girth_regions.has(region), "%s fits by girth on an authored region ('%s')" % [aid, region])
		elif mode == "BONE":
			_check(region.is_empty(), "%s fits by bone and authors no girth region" % aid)

		# --- 3. measure the SHIPPED mesh ---
		var measured := _measure_asset(model.asset_path)
		_check(measured.size.x > 0.0 and measured.size.y > 0.0 and measured.size.z > 0.0,
			"%s mesh has volume (%.3f x %.3f x %.3f m)" % [aid, measured.size.x, measured.size.y, measured.size.z])
		for axis in ["x", "y", "z"]:
			var want := float(declared.get(axis, 0.0))
			var got: float = measured.size[axis]
			_check(want > 0.0 and absf(got - want) <= DECLARED_TOLERANCE_M,
				"%s %s measures %.3f m against declared %.3f m" % [aid, axis, got, want])
		var built := _parts_extent(parts)
		for axis in ["x", "y", "z"]:
			var want2: float = built[axis]
			var got2: float = measured.size[axis]
			_check(absf(got2 - want2) <= PARTS_TOLERANCE_M,
				"%s %s matches its parts table (%.3f vs %.3f m)" % [aid, axis, got2, want2])

		# --- 4. the origin is the attach point ---
		_check(_contains_point(measured, Vector3.ZERO, 0.005),
			"%s origin sits inside the mesh (it is the attach point)" % aid)

		# --- 5. the piece has something to wear it ---
		var item := _item_for(aid)
		_check(item != null, "%s has an item that wears it" % aid)
		if item == null:
			continue
		_check(str(item.gear_model_id) == aid, "%s: item '%s' names this model" % [aid, item.id])
		_check(str(item.attach_bone) == bone, "%s: item bone '%s' agrees with the record" % [aid, item.attach_bone])
		_check(str(item.gear_region) == region, "%s: item region '%s' agrees with the record" % [aid, item.gear_region])
		_check(_fit_name(int(item.gear_fit)) == mode, "%s: item fit '%s' agrees with the record" % [aid, _fit_name(int(item.gear_fit))])
		var slot_name := str(asset.get("slot", ""))
		_check(_slot_name(int(item.equip_slot)) == slot_name,
			"%s: item slot '%s' agrees with the record ('%s')" % [aid, _slot_name(int(item.equip_slot)), slot_name])
		# A PAIR is data on both sides of the record, and its bone must be one the
		# skeleton spec can mirror -- a pair authored on `chest` is a typo that
		# would otherwise mount one side and say nothing.
		var pair_flag := bool(asset.get("pair", false))
		_check(bool(item.gear_pair) == pair_flag,
			"%s: item pair flag (%s) agrees with the record (%s)" % [aid, str(item.gear_pair), str(pair_flag)])
		if pair_flag:
			var mirrored := RigStruct.get_instance().mirror_bone(bone)
			_check(not mirrored.is_empty(), "%s: paired bone '%s' has a mirror ('%s')" % [aid, bone, mirrored])

	# --- 6. the sets, mounted on both presentations -----------------------
	# More than one set is authored now (the armour and the fighting kit), so the
	# law here is about EVERY set: pieces exist, resolve, and the armour set keeps
	# its six pieces and eight bones. Coverage -- every asset in a set, no piece
	# in two -- is `test_gear_sets`' job; this file asks whether the pieces mount.
	var sets: Array = rec.get("sets", [])
	_check(sets.size() >= 2, "the record authors more than one set (got %d)" % sets.size())
	if sets.is_empty():
		_finish()
		return
	var set_items: Array = []
	var seen_piece := {}
	for set_rec in sets:
		var pieces: Array = (set_rec as Dictionary).get("pieces", [])
		var sid := str((set_rec as Dictionary).get("id", ""))
		_check(pieces.size() >= 4, "set '%s' has at least four pieces (got %d)" % [sid, pieces.size()])
		var slots := {}
		var bones := {}
		for pid in pieces:
			_check(not seen_piece.has(str(pid)),
				"piece '%s' belongs to one set only" % pid)
			seen_piece[str(pid)] = sid
			var it := _item_by_id(str(pid))
			_check(it != null, "set '%s' piece '%s' exists as an item" % [sid, pid])
			if it == null:
				continue
			slots[int(it.equip_slot)] = true
			bones[str(it.attach_bone)] = true
			if bool(it.gear_pair):
				var m := RigStruct.get_instance().mirror_bone(str(it.attach_bone))
				_check(not m.is_empty(), "'%s' is a pair on a sided bone (%s -> %s)" % [pid, it.attach_bone, m])
				if not m.is_empty():
					bones[m] = true
			_check(str(it.gear_model_id) in by_id, "set '%s' piece '%s' names a recorded gear model" % [sid, pid])
		# An ARMOUR set covers a distinct slot per piece; a fighting kit carries
		# several arms in one hand slot by design, so only the armour set owes
		# slot-per-piece.
		if sid == "set_concord_vanguard":
			_check(slots.size() == pieces.size(), "set '%s' covers %d distinct slots" % [sid, slots.size()])
		else:
			_check(slots.size() >= 2, "set '%s' spans at least two slots (%d)" % [sid, slots.size()])
		if sid == "set_concord_vanguard":
			_check(pieces.size() == 6, "the armour set has six pieces (got %d)" % pieces.size())
			_check(bones.size() == 8, "the armour set's pieces cover eight distinct bones incl. mirrors (got %d)" % bones.size())
			set_items = []
			for pid in pieces:
				var it := _item_by_id(str(pid))
				if it != null:
					set_items.append(it)

	for ptype in ["male", "female"]:
		var profile: BodyProfile = BodyProfile.for_body("human", ptype)
		if profile == null:
			_fail("no human/%s profile to fit the set on" % ptype)
			continue
		var host := Node3D.new()
		root.add_child(host)
		var body_rec: ModelData = ds.get_model(BodyProfile.model_id_for("human", ptype))
		var body := PlayerBodyModel.mount_record(host, body_rec)
		var root_node: Node = body.get("root", null)
		_check(root_node != null, "human/%s body mounts for the set" % ptype)
		if root_node == null:
			continue
		var mounted_bones := {}
		var mounted_nodes := 0
		for it in set_items:
			var res: Dictionary = GearMount.mount(root_node, it, profile, ds)
			var node: Node = res.get("node", null)
			var want_sides := 2 if bool(it.gear_pair) else 1
			_check(node != null, "human/%s wears '%s'" % [ptype, it.id])
			if node == null:
				continue
			var nodes: Array = res.get("nodes", [])
			var attachments: Array = res.get("attachments", [])
			_check(nodes.size() == want_sides,
				"human/%s: '%s' mounts %d side(s) (got %d)" % [ptype, it.id, want_sides, nodes.size()])
			_check(attachments.size() == want_sides,
				"human/%s: '%s' hangs from %d attachment(s) (got %d)" % [ptype, it.id, want_sides, attachments.size()])
			for i in attachments.size():
				var att = attachments[i]
				_check(att is BoneAttachment3D, "human/%s: '%s' side %d rides a bone attachment" % [ptype, it.id, i])
				if att is BoneAttachment3D:
					var bn := str((att as BoneAttachment3D).bone_name)
					mounted_bones[bn] = true
					_check(bn == str(it.attach_bone) or bn == RigStruct.get_instance().mirror_bone(str(it.attach_bone)),
						"human/%s: '%s' side %d hangs from a bone the record names (%s)" % [ptype, it.id, i, bn])
			for n in nodes:
				mounted_nodes += 1
				# The SAME body, so the SAME ratio: a mirror that scaled
				# differently would be a second fit law wearing a pair's clothes.
				_check(is_equal_approx((n as Node3D).scale.x, float(res.get("scale", 0.0))),
					"human/%s: '%s' side scales %.4f like the first" % [ptype, it.id, (n as Node3D).scale.x])
			_check(float(res.get("scale", 0.0)) > 0.0,
				"human/%s: '%s' scaled by %.4f" % [ptype, it.id, float(res.get("scale", 0.0))])
		_check(mounted_nodes == 8,
			"human/%s: six pieces draw eight meshes (got %d)" % [ptype, mounted_nodes])
		_check(mounted_bones.size() == 8,
			"human/%s: eight distinct bones worn (got %d)" % [ptype, mounted_bones.size()])

	# --- 7. a fit nobody implements refuses by name and mounts nothing ---
	var broken: ItemSchema = (load("res://data/items/item_gear_helm_canon.tres") as ItemSchema).duplicate(true)
	broken.id = "item_gear_broken_fit_probe"
	broken.gear_fit = 7
	var bad_profile: BodyProfile = BodyProfile.for_body("human", "male")
	var bad := GearMount.fit_ratio(broken, bad_profile)
	_check(not str(bad.get("why", "")).is_empty(), "an unknown fit refuses by name (%s)" % str(bad.get("why", "")))
	var host2 := Node3D.new()
	root.add_child(host2)
	var body2 := PlayerBodyModel.mount_record(host2, ds.get_model(BodyProfile.model_id_for("human", "male")))
	var bad_mount: Dictionary = GearMount.mount(body2.get("root", null), broken, bad_profile, ds)
	_check(bad_mount.get("node", null) == null, "a refused fit mounts no node")

	# --- 8. a pair on an unsided bone refuses by name, and still wears its one side ---
	var unsided: ItemSchema = (load("res://data/items/item_gear_pauldrons_canon.tres") as ItemSchema).duplicate(true)
	unsided.id = "item_gear_unsided_pair_probe"
	unsided.attach_bone = "chest"
	unsided.gear_pair = true
	var one_side: Dictionary = GearMount.mount(body2.get("root", null), unsided, bad_profile, ds)
	_check(one_side.get("node", null) != null, "an unsided pair still wears the bone it names")
	_check(str(one_side.get("mirror_refusal", "")).is_empty() == false,
		"an unsided pair refuses by name (%s)" % str(one_side.get("mirror_refusal", "")))
	_check((one_side.get("nodes", []) as Array).size() == 1, "an unsided pair draws one side, not two")

	# --- 9. the mirror convention is the SPEC's, not a string map in gear code ---
	var rig := RigStruct.get_instance()
	_check(not (rig.skeleton.get("mirror", {}) as Dictionary).is_empty(),
		"the skeleton spec declares a mirror convention")
	_check(rig.mirror_bone("clavicle_l") == "clavicle_r" and rig.mirror_bone("foot_r") == "foot_l",
		"the spec mirrors a sided bone to its opposite")
	_check(rig.mirror_bone("chest") == "" and not rig.last_refusal.is_empty(),
		"an unsided bone has no mirror and says why")
	_check(rig.errors.is_empty(), "the skeleton spec is internally consistent (%s)" % "; ".join(rig.errors))

	_finish()


func _finish() -> void:
	print("")
	if _failed == 0:
		print("PASS: gear_models (%d checks)" % _passed)
		quit(0)
	else:
		print("FAIL: gear_models (%d passed, %d failed)" % [_passed, _failed])
		quit(1)


# --- record helpers -------------------------------------------------------

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		return parsed
	return {}


func _canon_bones() -> Array:
	var sk := _read_json(SKELETON_PATH)
	var out := []
	for b in sk.get("bones", []):
		out.append(str(b.get("name", "")))
	return out


## The girth regions the body profiles author, read from the same record the
## fit law reads -- a region no profile carries would silently scale by 1.0.
func _girth_regions() -> Dictionary:
	var out := {}
	var f := FileAccess.open("res://data/body/profiles.json", FileAccess.READ)
	if f == null:
		return out
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return out
	# The record authors profiles as a LIST, so iterate values, not keys.
	for prof in parsed.get("profiles", []):
		if not (prof is Dictionary):
			continue
		for region in prof.get("girth", {}).keys():
			out[str(region)] = true
	return out


## The extent the parts table describes, in glTF axes (Blender Z becomes Y).
func _parts_extent(parts: Array) -> Dictionary:
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := Vector3(-1e9, -1e9, -1e9)
	for p in parts:
		var size: Array = p.get("size", [0.0, 0.0, 0.0])
		var at: Array = p.get("at", [0.0, 0.0, 0.0])
		# Blender (x, y, z) -> glTF (x, z, y)
		var centre := Vector3(float(at[0]), float(at[2]), float(at[1]))
		var half := Vector3(float(size[0]), float(size[2]), float(size[1])) * 0.5
		lo = lo.min(centre - half)
		hi = hi.max(centre + half)
	return {"size": hi - lo, "x": hi.x - lo.x, "y": hi.y - lo.y, "z": hi.z - lo.z}


## The SHIPPED mesh's bounding box, measured from the instantiated scene.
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
	# Accumulate transforms by hand: the imported pieces carry their size in
	# the NODE transform (the mesh data is a unit cube), and a SceneTree script
	# must not assume global transforms have been flushed yet. AABB is a value
	# type, so the walk RETURNS the merged box instead of mutating one.
	var box: AABB = _merged_aabb(inst, Transform3D.IDENTITY)
	host.queue_free()
	return box


func _merged_aabb(n: Node, parent: Transform3D) -> AABB:
	var xf: Transform3D = parent * (n as Node3D).transform if n is Node3D else parent
	var out := AABB()
	var has := [false]
	if n is MeshInstance3D:
		out = xf * (n as MeshInstance3D).get_aabb()
		has[0] = true
	for c in n.get_children():
		var child: AABB = _merged_aabb(c, xf)
		# An empty AABB has size zero; merge only real meshes.
		if child.size == Vector3.ZERO:
			continue
		if bool(has[0]):
			out = out.merge(child)
		else:
			out = child
			has[0] = true
	return out


func _contains_point(box: AABB, p: Vector3, slack: float) -> bool:
	var grown := box.grow(slack)
	return grown.has_point(p)


func _item_for(model_id: String) -> ItemSchema:
	var dir := DirAccess.open("res://data/items")
	if dir == null:
		return null
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.ends_with(".tres"):
			var it := load("res://data/items/" + name) as ItemSchema
			if it != null and str(it.gear_model_id) == model_id:
				dir.list_dir_end()
				return it
		name = dir.get_next()
	dir.list_dir_end()
	return null


func _item_by_id(id: String) -> ItemSchema:
	var path := "res://data/items/%s.tres" % id
	if not ResourceLoader.exists(path):
		return null
	return load(path) as ItemSchema


func _fit_name(v: int) -> String:
	match v:
		ItemSchema.GearFit.BONE:
			return "BONE"
		ItemSchema.GearFit.GIRTH:
			return "GIRTH"
		ItemSchema.GearFit.HEIGHT:
			return "HEIGHT"
	return "UNKNOWN(%d)" % v


func _slot_name(v: int) -> String:
	match v:
		ItemSchema.EquipSlot.HEAD:
			return "HEAD"
		ItemSchema.EquipSlot.CHEST:
			return "CHEST"
		ItemSchema.EquipSlot.LEGS:
			return "LEGS"
		ItemSchema.EquipSlot.FEET:
			return "FEET"
		ItemSchema.EquipSlot.SHOULDERS:
			return "SHOULDERS"
		ItemSchema.EquipSlot.MAIN_HAND:
			return "MAIN_HAND"
		ItemSchema.EquipSlot.OFF_HAND:
			return "OFF_HAND"
		ItemSchema.EquipSlot.BELT:
			return "BELT"
		ItemSchema.EquipSlot.CLOAK:
			return "CLOAK"
	return "OTHER(%d)" % v
