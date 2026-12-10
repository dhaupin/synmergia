## test_gear_sets.gd - two items must not draw one mesh, and one set is not a
## system.
##
## Two defects hid here:
##
##   1. `item_gear_harness_canon` and `item_gear_breastplate_canon` both named
##      `gear_armor_chest_canon`, so one of them drew the other's art. An asset
##      is a piece of content; two items wearing it means one of them is a lie.
##   2. `set_concord_vanguard` was the only set, and it covered the armour. Five
##      weapon assets belonged to no set at all, so a future set-bonus table
##      would have had nothing to pay for a sword.
##
## The law: asset -> item is 1:1, every authored asset belongs to at least one
## set, every set has at least four pieces that resolve, a piece belongs to ONE
## set, and every piece mounts on both human presentations. The harness proves
## it is its own mesh by MEASURED extent and vertex count -- not a pixel claim,
## the two numbers a headless build can hold.
##
## Fails-first: point the harness item back at `gear_armor_chest_canon` and the
## 1:1 leg reds naming both items.
extends SceneTree

const ItemSchema = preload("res://core/schemas/item.gd")

const RECORD_PATH: String = "res://data/models/gear/gear_parts.json"
const ITEM_DIR: String = "res://data/items"
const MODEL_DIR: String = "res://data/models/gear/"
const HARNESS_ID: String = "gear_harness_canon"
const CHEST_ID: String = "gear_armor_chest_canon"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL  %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _finish() -> void:
	print("")
	var total := _pass + _fail
	if _fail == 0:
		print("PASS: gear_sets (%d checks)" % total)
		quit(0)
	else:
		print("FAIL: gear_sets (%d passed, %d failed)" % [_pass, _fail])
		quit(1)


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		_check(false, "DataService autoload exists")
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()

	var rec := _read_json(RECORD_PATH)
	_check(not rec.is_empty(), "the gear record parses", RECORD_PATH)
	if rec.is_empty():
		_finish()
		return
	var assets: Array = rec.get("assets", [])
	var sets: Array = rec.get("sets", [])
	_check(assets.size() >= 12, "the record authors the gear roster", "%d assets" % assets.size())

	# --- 1. asset -> item is 1:1 -----------------------------------------
	var owners := {}
	for aid in assets:
		owners[str(aid.get("id", ""))] = []
	var items := _load_items()
	for item in items:
		var mid := str(item.gear_model_id)
		if mid.is_empty():
			continue
		if not owners.has(mid):
			_check(false, "item '%s' names a recorded asset" % item.id, "model '%s' is not in the record" % mid)
			continue
		(owners[mid] as Array).append(str(item.id))
	var dupes: Array = []
	var unowned: Array = []
	for aid in owners.keys():
		var who: Array = owners[aid]
		if who.size() > 1:
			dupes.append("%s <- %s" % [aid, str(who)])
		elif who.is_empty():
			unowned.append(str(aid))
	_check(dupes.is_empty(), "no two items draw one asset", str(dupes))
	_check(unowned.is_empty(), "every recorded asset has exactly one item", str(unowned))

	# --- 2. the harness is its own mesh ----------------------------------
	var h_box := _measure_asset(MODEL_DIR + HARNESS_ID + ".glb")
	var c_box := _measure_asset(MODEL_DIR + CHEST_ID + ".glb")
	var h_verts := _vertex_count(MODEL_DIR + HARNESS_ID + ".glb")
	var c_verts := _vertex_count(MODEL_DIR + CHEST_ID + ".glb")
	_check(h_box.size != Vector3.ZERO and c_box.size != Vector3.ZERO,
		"both chest pieces ship a mesh", "harness=%s chest=%s" % [str(h_box.size), str(c_box.size)])
	_check(not h_box.size.is_equal_approx(c_box.size),
		"the harness measures differently from the breastplate",
		"harness=%s chest=%s" % [str(h_box.size), str(c_box.size)])
	_check(h_verts > 0 and h_verts != c_verts,
		"the harness has its own vertex count",
		"harness=%d chest=%d" % [h_verts, c_verts])
	_check(bool(owners.get(HARNESS_ID, []).has("item_gear_harness_canon")),
		"the harness item draws the harness mesh", str(owners.get(HARNESS_ID, [])))

	# --- 3. every asset belongs to a set, every set is four or more ------
	var membership := {}
	var bad_pieces: Array = []
	for set_rec in sets:
		var sid := str((set_rec as Dictionary).get("id", ""))
		var pieces: Array = (set_rec as Dictionary).get("pieces", [])
		_check(pieces.size() >= 4, "set '%s' has at least four pieces" % sid, "%d" % pieces.size())
		for pid in pieces:
			if membership.has(str(pid)):
				bad_pieces.append("%s in '%s' and '%s'" % [pid, membership[str(pid)], sid])
			membership[str(pid)] = sid
			var it = _item_by_id(items, str(pid))
			_check(it != null, "set '%s' piece '%s' resolves" % [sid, pid])
			if it != null:
				_check(owners.has(str(it.gear_model_id)),
					"set '%s' piece '%s' names a recorded asset" % [sid, pid], str(it.gear_model_id))
	_check(bad_pieces.is_empty(), "a piece belongs to one set", str(bad_pieces))
	var uncovered: Array = []
	for aid in owners.keys():
		var covered := false
		for item_id in owners[aid]:
			if membership.has(str(item_id)):
				covered = true
		if not covered:
			uncovered.append(str(aid))
	_check(uncovered.is_empty(), "every gear asset belongs to a set", str(uncovered))

	# --- 4. every piece mounts on both presentations ---------------------
	for ptype in ["male", "female"]:
		var profile: BodyProfile = BodyProfile.for_body("human", ptype)
		if profile == null:
			_check(false, "human/%s profile exists" % ptype)
			continue
		var host := Node3D.new()
		root.add_child(host)
		var body_rec = ds.get_model(BodyProfile.model_id_for("human", ptype))
		var body := PlayerBodyModel.mount_record(host, body_rec)
		var root_node: Node = body.get("root", null)
		var mounted := 0
		var refused: Array = []
		for item in items:
			if str(item.gear_model_id).is_empty() or not owners.has(str(item.gear_model_id)):
				continue
			var res: Dictionary = GearMount.mount(root_node, item, profile, ds)
			if res.get("node", null) != null:
				mounted += 1
			else:
				refused.append("%s: %s" % [item.id, str(res.get("refusal", "no node"))])
		_check(refused.is_empty(), "every gear piece mounts on human/%s" % ptype,
			"%d mounted, refused=%s" % [mounted, str(refused)])
		host.queue_free()

	print("sets: %s" % str(sets.map(func(s): return "%s(%d)" % [str(s.get("id", "")), (s.get("pieces", []) as Array).size()])))
	_finish()


# --- helpers -------------------------------------------------------------

func _load_items() -> Array:
	var out: Array = []
	var dir := DirAccess.open(ITEM_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.ends_with(".tres"):
			var res = load(ITEM_DIR + "/" + f)
			if res != null and res is ItemSchema:
				out.append(res)
		f = dir.get_next()
	dir.list_dir_end()
	return out


func _item_by_id(items: Array, id: String):
	for item in items:
		if str(item.id) == id:
			return item
	return null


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


func _merged_aabb(n: Node, parent: Transform3D) -> AABB:
	var xf: Transform3D = parent * (n as Node3D).transform if n is Node3D else parent
	var out := AABB()
	var has := [false]
	if n is MeshInstance3D:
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


func _vertex_count(path: String) -> int:
	if not ResourceLoader.exists(path):
		return 0
	var packed := load(path) as PackedScene
	if packed == null:
		return 0
	var inst := packed.instantiate()
	var n := _sum_verts(inst)
	inst.free()
	return n


func _sum_verts(n: Node) -> int:
	var out := 0
	if n is MeshInstance3D:
		var mesh := (n as MeshInstance3D).mesh
		if mesh != null:
			for i in mesh.get_surface_count():
				out += mesh.surface_get_array_len(i)
	for c in n.get_children():
		out += _sum_verts(c)
	return out
