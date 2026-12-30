## probe_housing_models.gd -- authored housing models receipt (T101).
##
## The three house tiers carry authored sculta models in HouseData.model_path
## and the eleven furnishing props carry sculta models in their ModelData
## records; HousingService mounts them folded per material
## (DressMerge.merge_imported). This probe holds those laws:
##   A. Each tier: HouseData.model_path resolves to a PROP ModelData record
##      whose GLB loads, is static (no Skeleton3D/AnimationPlayer), sits on
##      y = 0 and covers the record's footprint.
##   B. The built house node mounts the model folded: one mesh per material,
##      merged_from sums to the source part count, and the collision stays
##      procedural: the doorway is OPEN at chest height, the front wall beside
##      it is SOLID, and both roof slabs exist.
##   C. Each functional station: the placed node mounts its furnishing model
##      folded, its collider box matches the folded mesh AABB, and the old
##      1x1x1 placeholder box is kept only when no model resolves.
##   D. The whole furnishing wave (11 props) folds to one mesh per material.
##   E. The 7 decorative Hearth Kit items mount their authored prop GLB folded
##      on the room floor while the collision box stays the item furnishing_size.
##   F. The house interior shell: each tier's HouseData.interior_model_path
##      names a PROP ModelData record (interior_<tier>.glb, built with sculta)
##      that the interior node mounts folded; the collision boxes (piece_*)
##      keep the old law as BoxShape3D-only bodies; the folded shell's floor
##      top sits on y = 0, the wainscot faces on the inner half extents, the
##      ceiling underside on wall_h, the doorway volume is clear of triangles,
##      and a tier with no interior model keeps the flat-coloured box room.
##
## Run: godot --headless --path game --script res://tests/probe_housing_models.gd
## Exit 0 = all legs pass.
extends SceneTree

const DressMerge = preload("res://core/world/dress_merge.gd")

const TIERS := ["house_claim", "house_cottage", "house_hall"]
const STATIONS := [
	{"id": "furn_anvil_iron", "fn": "blacksmith"},
	{"id": "furn_forge_coal", "fn": "crafting_forge"},
	{"id": "furn_workbench_oak", "fn": "crafting_workbench"},
	{"id": "furn_cauldron_brew", "fn": "crafting_alchemy"},
]
const FURNISHINGS := [
	"furn_anvil_iron", "furn_bookshelf", "furn_cauldron_brew", "furn_coat_rack",
	"furn_fireplace_stone", "furn_forge_coal", "furn_lantern_post",
	"furn_plank_bed", "furn_potted_megaseed", "furn_wooden_chair",
	"furn_workbench_oak",
]
## Decorative Hearth Kit items (provides_function is not a craft/repair station):
## placed inside a house interior through HousingService.place_furnishing.
const DECOR := [
	"furn_bookshelf", "furn_coat_rack", "furn_fireplace_stone",
	"furn_lantern_post", "furn_plank_bed", "furn_potted_megaseed",
	"furn_wooden_chair",
]
## Folded model AABB size (W x H x D, metres, node-local space) pinned per
## decorative id. Two authored props are larger than the item's grid box
## (furnishing_size): the lantern post's bracket arm reaches +0.08 m past +X
## (x -0.19..0.58 against a 1.0 m box) and the megaseed's leaves stand 0.13 m
## above its 1 m box. Both mount at authored scale, base on the floor.
## Cross beams on the interior shell ceiling per tier (authored: claim 4,
## cottage 6, hall 7), pinned so a beam drop or a missing beam reads red.
const INT_BEAMS := {"house_claim": 4, "house_cottage": 6, "house_hall": 7}
const DECOR_MODEL_SIZE := {
	"furn_bookshelf": Vector3(1.5, 2.0, 0.4),
	"furn_coat_rack": Vector3(0.83, 1.73, 0.82),
	"furn_fireplace_stone": Vector3(1.9, 2.0, 0.72),
	"furn_lantern_post": Vector3(0.77, 1.92, 0.38),
	"furn_plank_bed": Vector3(1.88, 0.85, 0.92),
	"furn_potted_megaseed": Vector3(0.79, 1.13, 0.79),
	"furn_wooden_chair": Vector3(0.5, 0.96, 0.48),
}

var _passed: int = 0
var _failed: int = 0


func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("HousingService")
	_check("autoloads present (DataService/HousingService)", ds != null and svc != null)
	if ds == null or svc == null:
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()

	# ---- A + B: the three tiers ---------------------------------------
	for tier in TIERS:
		var hdata = ds.get_house(tier)
		var model = ds.get_model(tier)
		_check("%s: HouseData + ModelData resolve" % tier, hdata != null and model != null)
		if hdata == null or model == null:
			continue
		var glb_path: String = "res://data/models/props/%s.glb" % tier
		_check("%s: HouseData.model_path names the prop GLB" % tier,
			str(hdata.model_path) == glb_path)
		_check("%s: ModelData is a PROP pointing at the same GLB" % tier,
			model.kind == ModelData.Kind.PROP and str(model.asset_path) == glb_path
			and ResourceLoader.exists(glb_path))
		_check("%s: ModelData.validate() clean" % tier, model.validate().is_empty())
		var src_path: String = str(model.source_path)
		var src_full: String = ProjectSettings.globalize_path("res://").path_join("../").path_join(src_path).simplify_path()
		_check("%s: provenance source/generator/license present" % tier,
			not src_path.is_empty() and not str(model.generator).is_empty()
			and not str(model.license).is_empty() and FileAccess.file_exists(src_full))

		var scene := load(glb_path) as PackedScene
		_check("%s: GLB loads as PackedScene" % tier, scene != null)
		if scene == null:
			continue
		var raw := scene.instantiate() as Node3D
		root.add_child(raw)
		var raw_meshes: Array = []
		_collect_meshes(raw, raw_meshes)
		var raw_mats := _material_count(raw_meshes)
		var bounds := _combined_bounds(raw, raw_meshes)
		_check("%s: raw model static (no Skeleton3D/AnimationPlayer)" % tier,
			_find_type(raw, "Skeleton3D") == null and _find_type(raw, "AnimationPlayer") == null)
		_check("%s: base sits on y = 0 (min y %.4f)" % [tier, bounds.position.y],
			absf(bounds.position.y) <= 0.05)
		_check("%s: covers the record footprint %.1f x %.1f (model %.2f x %.2f)"
			% [tier, hdata.footprint.x, hdata.footprint.z, bounds.size.x, bounds.size.z],
			bounds.size.x >= float(hdata.footprint.x) - 0.05
			and bounds.size.z >= float(hdata.footprint.z) - 0.05 and bounds.size.y >= float(hdata.wall_height))
		raw.queue_free()

		var built: StaticBody3D = svc._build_house_node("probe_%s" % tier, Vector3.ZERO, hdata)
		root.add_child(built)
		var model_root := built.get_node_or_null("ModelRoot")
		# Count the FOLDED MODEL's meshes, not the house's other children: the
		# plot door (HouseDoor.Panel, round 109) is a separate gameplay node with
		# its own mesh and material and is not part of the folded imported model.
		var built_meshes: Array = []
		if model_root != null:
			_collect_meshes(model_root, built_meshes)
		var folded_mats := _material_count(built_meshes)
		var merged_total := _merged_from_total(built_meshes)
		_check("%s: built house mounts ModelRoot with one mesh per material (%d parts -> %d meshes, %d materials)"
			% [tier, raw_meshes.size(), built_meshes.size(), folded_mats],
			model_root != null and built_meshes.size() == raw_mats and folded_mats == raw_mats
			and built_meshes.size() < raw_meshes.size() and merged_total == raw_meshes.size())
		var half_d: float = float(hdata.footprint.z) / 2.0
		var half_w: float = float(hdata.footprint.x) / 2.0
		var door_pt := Vector3(0.0, 1.0, half_d - 0.1)
		var wall_pt := Vector3(half_w - 0.5, 1.0, half_d - 0.1)
		_check("%s: doorway is open at chest height" % tier, not _point_in_collision(built, door_pt))
		_check("%s: front wall beside the door is solid" % tier, _point_in_collision(built, wall_pt))
		_check("%s: two roof collision slabs present" % tier,
			built.get_node_or_null("roof_neg") != null and built.get_node_or_null("roof_pos") != null)
		var want_pieces: int = 7 if float(hdata.wall_height) > 2.2 else 6
		var pieces := 0
		for c in built.get_children():
			if str(c.name).begins_with("piece_"):
				pieces += 1
		_check("%s: collision bodies = %d wall/floor pieces + 2 roofs (got %d + 2)"
			% [tier, want_pieces, pieces], pieces == want_pieces)
		built.queue_free()

	# ---- C: the four functional stations ------------------------------
	for st in STATIONS:
		var sid: String = str(st["id"])
		var fn: String = str(st["fn"])
		var model = ds.get_model(sid)
		_check("%s: ModelData resolves" % sid, model != null)
		if model == null:
			continue
		var scene := load(str(model.asset_path)) as PackedScene
		_check("%s: GLB loads" % sid, scene != null)
		if scene == null:
			continue
		var raw := scene.instantiate() as Node3D
		root.add_child(raw)
		var raw_meshes: Array = []
		_collect_meshes(raw, raw_meshes)
		var raw_mats := _material_count(raw_meshes)
		var raw_part_count := raw_meshes.size()
		raw.queue_free()

		var node: StaticBody3D = svc._build_station_node(sid, fn, 0)
		root.add_child(node)
		var meshes: Array = []
		_collect_meshes(node, meshes)
		var merged_total := _merged_from_total(meshes)
		_check("%s: placed station mounts folded model (%d parts -> %d meshes, %d materials)"
			% [sid, raw_part_count, meshes.size(), raw_mats],
			node.get_node_or_null("ModelRoot") != null and meshes.size() == raw_mats
			and meshes.size() < raw_part_count and merged_total == raw_part_count)
		_check("%s: metadata + placed_stations group kept" % sid,
			node.is_in_group("placed_stations") and str(node.get_meta("furnishing_id", "")) == sid
			and str(node.get_meta("provides_function", "")) == fn)
		var mesh_box := _combined_bounds(node, meshes)
		var col_box := _collider_box(node)
		_check("%s: collider box matches folded mesh AABB (mesh %s, box %s)"
			% [sid, str(mesh_box.size.snapped(Vector3(0.01, 0.01, 0.01))), str(col_box.size.snapped(Vector3(0.01, 0.01, 0.01)))],
			_size_close(col_box.size, mesh_box.size, 0.05)
			and _size_close(col_box.get_center(), mesh_box.get_center(), 0.05))
		node.queue_free()

	# Fallback: an id with no model keeps the 1x1x1 placeholder box.
	var fallback: StaticBody3D = svc._build_station_node("furn_no_such_model", "blacksmith", 1)
	root.add_child(fallback)
	var fb_meshes: Array = []
	_collect_meshes(fallback, fb_meshes)
	var fb_box := _collider_box(fallback)
	_check("fallback: no model -> one 1x1x1 placeholder BoxMesh at slot 1 (x 1.5)",
		fallback.get_node_or_null("ModelRoot") == null and fb_meshes.size() == 1
		and (fb_meshes[0] as MeshInstance3D).mesh is BoxMesh
		and is_equal_approx(fallback.position.x, 1.5)
		and _size_close(fb_box.size, Vector3(1, 1, 1), 0.001)
		and _size_close(fb_box.get_center(), Vector3.ZERO, 0.001))
	fallback.queue_free()

	# ---- D: the whole furnishing wave folds per material ---------------
	var wave_ok := true
	var parts_total := 0
	var draws_total := 0
	for fid in FURNISHINGS:
		var fm = ds.get_model(fid)
		if fm == null or not ResourceLoader.exists(str(fm.asset_path)):
			wave_ok = false
			continue
		var fsc := load(str(fm.asset_path)) as PackedScene
		if fsc == null:
			wave_ok = false
			continue
		var holder := Node3D.new()
		root.add_child(holder)
		var inst := fsc.instantiate() as Node3D
		holder.add_child(inst)
		var before_meshes: Array = []
		_collect_meshes(holder, before_meshes)
		var metrics := DressMerge.merge_imported(holder)
		var after_meshes: Array = []
		_collect_meshes(holder, after_meshes)
		var mats := _material_count(after_meshes)
		var ok: bool = (after_meshes.size() == mats and after_meshes.size() <= before_meshes.size()
			and _merged_from_total(after_meshes) == before_meshes.size()
			and int(metrics["meshes_before"]) - int(metrics["meshes_after"]) == int(metrics["draws_saved"]))
		if not ok:
			wave_ok = false
			print("    %s: %d parts -> %d meshes, %d materials" % [fid, before_meshes.size(), after_meshes.size(), mats])
		parts_total += before_meshes.size()
		draws_total += after_meshes.size()
		holder.queue_free()
	_check("11 furnishing props fold to one mesh per material (%d parts -> %d draws)" % [parts_total, draws_total],
		wave_ok and parts_total > 0)

	# ---- E: decorative furnishing nodes mount their authored props ------
	# The 7 decorative Hearth Kit items placed in a house interior used to be
	# plain boxes; each now mounts its prop GLB folded on the room floor while
	# the collision box stays the item's furnishing_size.
	for fid in DECOR:
		var ditem = ds.get_item(fid)
		var fsize := Vector3(0.8, 0.8, 0.8)
		var glb_path := ""
		if ditem != null:
			var raw_size = ditem.get("furnishing_size")
			if raw_size is Vector3 and (raw_size as Vector3).length_squared() > 0.0001:
				fsize = raw_size as Vector3
			var raw_mp = ditem.get("model_path")
			if raw_mp != null:
				glb_path = str(raw_mp)
		var fscene: PackedScene = null
		if not glb_path.is_empty() and ResourceLoader.exists(glb_path):
			fscene = load(glb_path) as PackedScene
		_check("%s: decorative item resolves and names its prop GLB (%s)" % [fid, glb_path.get_file()],
			ditem != null and fscene != null)
		if fscene == null:
			continue
		var funit: StaticBody3D = svc._build_furnishing_node("probe_plot",
			{"uid": 1, "furnishing_id": fid, "x": 0.0, "z": 0.0})
		root.add_child(funit)
		var fraw := fscene.instantiate() as Node3D
		root.add_child(fraw)
		var fraw_meshes: Array = []
		_collect_meshes(fraw, fraw_meshes)
		var fraw_mats := _material_count(fraw_meshes)
		var fraw_parts := fraw_meshes.size()
		fraw.queue_free()
		var froot := funit.get_node_or_null("ModelRoot")
		var fmeshes: Array = []
		if froot != null:
			_collect_meshes(froot, fmeshes)
		var stray_boxes := 0
		for c in funit.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
				stray_boxes += 1
		_check("%s: furnishing node mounts folded ModelRoot (%d parts -> %d meshes, %d materials)"
			% [fid, fraw_parts, fmeshes.size(), fraw_mats],
			froot != null and fmeshes.size() == fraw_mats and fmeshes.size() < fraw_parts
			and _merged_from_total(fmeshes) == fraw_parts)
		_check("%s: no BoxMesh fallback remains on a mounted furnishing" % fid, stray_boxes == 0)
		var fcol := _collider_box(funit)
		_check("%s: collider box keeps the item furnishing_size %s (got %s)"
			% [fid, str(fsize), str(fcol.size.snapped(Vector3(0.001, 0.001, 0.001)))],
			_size_close(fcol.size, fsize, 0.001) and _size_close(fcol.get_center(), Vector3.ZERO, 0.001))
		var fbox := _combined_bounds(funit, fmeshes)
		var half: Vector3 = fsize * 0.5
		var want_size: Vector3 = DECOR_MODEL_SIZE.get(fid, Vector3.ZERO)
		_check("%s: model base stands on the room floor (min y %.3f vs -%.3f) at authored scale (model %s, pinned %s)"
			% [fid, fbox.position.y, half.y, str(fbox.size.snapped(Vector3(0.01, 0.01, 0.01))), str(want_size)],
			absf(fbox.position.y + half.y) <= 0.05 and _size_close(fbox.size, want_size, 0.06))
		# Footprint: centred on the item spot. Inside the collider footprint on
		# x/z for every prop except the lantern post, whose bracket arm the
		# authored data lets reach 0.08 m past +X; the megaseed's height over
		# the 1 m box is pinned in DECOR_MODEL_SIZE above.
		var arm_x: float = 0.08 if fid == "furn_lantern_post" else 0.0
		_check("%s: footprint inside the collider (x %.3f..%.3f, z %.3f..%.3f vs +/-%.2f/%.2f; arm allowance %.2f)"
			% [fid, fbox.position.x, fbox.end.x, fbox.position.z, fbox.end.z, half.x, half.z, arm_x],
			fbox.position.x >= -half.x - 0.05 and fbox.end.x <= half.x + arm_x + 0.05
			and fbox.position.z >= -half.z - 0.05 and fbox.end.z <= half.z + 0.05)
		_check("%s: node keeps group, metas and stands at half_height" % fid,
			funit.is_in_group("placed_furnishings") and str(funit.get_meta("furnishing_id", "")) == fid
			and str(funit.get_meta("plot_id", "")) == "probe_plot" and int(funit.get_meta("uid", 0)) == 1
			and absf(funit.position.y - half.y) <= 0.001)
		funit.queue_free()

	# Fallback: an item with no model_path keeps the box of its own size.
	var bare = ds.get_item("item_brass_fitting")
	var bare_mp := ""
	if bare != null and bare.get("model_path") != null:
		bare_mp = str(bare.get("model_path"))
	_check("fallback: item_brass_fitting resolves with no model_path", bare != null and bare_mp.is_empty())
	var bnode: StaticBody3D = svc._build_furnishing_node("probe_plot",
		{"uid": 2, "furnishing_id": "item_brass_fitting", "x": 0.0, "z": 0.0})
	root.add_child(bnode)
	var bmeshes: Array = []
	_collect_meshes(bnode, bmeshes)
	var bcol := _collider_box(bnode)
	# The Item schema defaults furnishing_size to Vector3.ONE, so a bare item
	# falls back to a 1 m cube BoxMesh and a 1 m collider (no ModelRoot).
	_check("fallback: no model -> one 1 m cube BoxMesh, no ModelRoot, collider 1 m",
		bnode.get_node_or_null("ModelRoot") == null and bmeshes.size() == 1
		and (bmeshes[0] as MeshInstance3D).mesh is BoxMesh
		and _size_close(((bmeshes[0] as MeshInstance3D).mesh as BoxMesh).size, Vector3.ONE, 0.001)
		and _size_close(bcol.size, Vector3.ONE, 0.001))
	bnode.queue_free()

	# ---- F: the house interior shell mounts its authored model ----------
	for tier in TIERS:
		var hdata = ds.get_house(tier)
		var iid: String = tier.replace("house_", "interior_")
		var imodel = ds.get_model(iid)
		var iglb: String = "res://data/models/props/%s.glb" % iid
		_check("%s: HouseData.interior_model_path names %s.glb" % [tier, iid],
			hdata != null and str(hdata.interior_model_path) == iglb)
		_check("%s: interior ModelData %s is a PROP on the same GLB, valid" % [tier, iid],
			imodel != null and imodel.kind == ModelData.Kind.PROP and str(imodel.asset_path) == iglb
			and ResourceLoader.exists(iglb) and imodel.validate().is_empty())
		if hdata == null or imodel == null or not ResourceLoader.exists(iglb):
			continue
		var isrc: String = str(imodel.source_path)
		var isrc_full: String = ProjectSettings.globalize_path("res://").path_join("../").path_join(isrc).simplify_path()
		_check("%s: interior provenance source/generator/license present" % tier,
			not isrc.is_empty() and not str(imodel.generator).is_empty()
			and not str(imodel.license).is_empty() and FileAccess.file_exists(isrc_full))
		var iscene := load(iglb) as PackedScene
		_check("%s: interior GLB loads as PackedScene" % tier, iscene != null)
		if iscene == null:
			continue
		var iraw := iscene.instantiate() as Node3D
		root.add_child(iraw)
		var iraw_meshes: Array = []
		_collect_meshes(iraw, iraw_meshes)
		var iraw_mats := _material_count(iraw_meshes)
		var iraw_parts := iraw_meshes.size()
		iraw.queue_free()

		var room: Node3D = svc._build_interior_node("probe_%s" % tier, hdata)
		root.add_child(room)
		var mroot := room.get_node_or_null("ModelRoot")
		var smeshes: Array = []
		if mroot != null:
			_collect_meshes(mroot, smeshes)
		_check("%s: interior node mounts ModelRoot folded (%d parts -> %d meshes, %d materials)"
			% [tier, iraw_parts, smeshes.size(), iraw_mats],
			mroot != null and smeshes.size() == iraw_mats and smeshes.size() < iraw_parts
			and _merged_from_total(smeshes) == iraw_parts)
		# Collision law (HousingService._build_interior_node, unchanged):
		# w = footprint.x - 0.4, d = footprint.z - 0.4, door_h = min(2, wall_h),
		# a lintel piece only when wall_h - door_h > 0.05.
		var hw: float = maxf(2.0, float(hdata.footprint.x) - 0.4) * 0.5
		var hd: float = maxf(2.0, float(hdata.footprint.z) - 0.4) * 0.5
		var wall_h: float = maxf(1.6, float(hdata.wall_height))
		var door_w: float = clampf(float(hdata.door_width), 0.8, hw * 2.0 - 0.4)
		var door_h: float = minf(2.0, wall_h)
		var want_pieces: int = 7 + (1 if (wall_h - door_h) > 0.05 else 0)
		var pieces := 0
		var collider_meshes := 0
		var stray_boxes := 0
		for c in room.get_children():
			if c is StaticBody3D and str(c.name).begins_with("piece_"):
				var has_box := false
				for cc in c.get_children():
					if cc is CollisionShape3D and (cc as CollisionShape3D).shape is BoxShape3D:
						has_box = true
					if cc is MeshInstance3D:
						collider_meshes += 1
				if has_box:
					pieces += 1
			if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
				stray_boxes += 1
		_check("%s: collision stays procedural: %d piece_* bodies, BoxShape3D only, no mesh on them"
			% [tier, want_pieces], pieces == want_pieces and collider_meshes == 0)
		_check("%s: no coloured BoxMesh fallback left on the room root" % tier, stray_boxes == 0)
		var xdoor := room.get_node_or_null("ExitDoor")
		_check("%s: exit HouseDoor stays at the doorway (0, %.2f, %.2f)" % [tier, door_h * 0.5, hd + 0.1],
			xdoor != null and xdoor is Node3D
			and (xdoor as Node3D).position.distance_to(Vector3(0.0, door_h * 0.5, hd + 0.1)) <= 0.001)
		_check("%s: collision law kept (doorway open, wall/floor/ceiling solid)" % tier,
			not _point_in_collision(room, Vector3(0.0, 1.0, hd + 0.1))
			and _point_in_collision(room, Vector3(hw - 0.2, 1.0, hd + 0.1))
			and _point_in_collision(room, Vector3(0.0, -0.1, 0.0))
			and _point_in_collision(room, Vector3(hw + 0.1, 1.0, 0.0))
			and _point_in_collision(room, Vector3(0.0, wall_h + 0.1, 0.0)))

		# Shell geometry, measured on the folded triangles in room-local space.
		var tris: Array = _triangles_under(room, smeshes)
		var vs: Array = []
		for t in tris:
			for v in t:
				vs.append(v)
		# Floor: plank top at y = 0 (board gaps show the subfloor at -0.02), sampled
		# on a 5x5 grid over the inner footprint; the subfloor slab spans the inner
		# footprint + 0.2 outward, -0.2 .. -0.02.
		var floor_top := -99.0
		var floor_low := 99.0
		var sub_min := Vector3(99, 99, 99)
		var sub_max := Vector3(-99, -99, -99)
		var floor_xs: Array = [0.0, hw * 0.5, -hw * 0.5, hw - 0.30, -(hw - 0.30)]
		var floor_zs: Array = [0.0, hd * 0.5, -hd * 0.5, hd - 0.30, -(hd - 0.30)]
		for qx in floor_xs:
			for qz in floor_zs:
				var top := -99.0
				for t in tris:
					var fa: Vector3 = t[0]
					var fb: Vector3 = t[1]
					var fc: Vector3 = t[2]
					if fa.y <= 0.03 and fb.y <= 0.03 and fc.y <= 0.03 and _tri_contains_xz(t, float(qx), float(qz)):
						top = maxf(top, maxf(fa.y, maxf(fb.y, fc.y)))
				floor_top = maxf(floor_top, top)
				floor_low = minf(floor_low, top)
		for v in vs:
			var p := v as Vector3
			if p.y <= -0.019:
				sub_min = Vector3(minf(sub_min.x, p.x), minf(sub_min.y, p.y), minf(sub_min.z, p.z))
				sub_max = Vector3(maxf(sub_max.x, p.x), maxf(sub_max.y, p.y), maxf(sub_max.z, p.z))
		var floor_ok: bool = floor_top >= -0.001 and floor_top <= 0.002 and floor_low >= -0.021 and floor_low <= 0.002 \
			and _size_close(sub_min, Vector3(-(hw + 0.2), -0.2, -(hd + 0.2)), 0.002) \
			and _size_close(sub_max, Vector3(hw + 0.2, -0.02, hd + 0.2), 0.002)
		_check("%s: floor top on y = 0 (sampled %.3f .. %.3f, gaps show the subfloor), slab spans inner + 0.2 (y %.2f .. %.2f)"
			% [tier, floor_low, floor_top, sub_min.y, sub_max.y], floor_ok)
		# Walls: the wainscot inner faces lie flush on x = +/-hw and z = +/-hd from
		# the floor to the waist (>= 0.60), spanning the full inner wall; the
		# plaster band reaches half + 0.2 outward on all four walls.
		var walls_ok := true
		var walls_desc := ""
		for wspec in [["x", -hw], ["x", hw], ["z", -hd], ["z", hd]]:
			var sp: Dictionary = _plane_span(tris, str(wspec[0]), float(wspec[1]), 0.002)
			var half_u: float = hd if str(wspec[0]) == "x" else hw
			var wok: bool = bool(sp["found"]) and float(sp["min_y"]) <= 0.002 and float(sp["max_y"]) >= 0.60 \
				and float(sp["min_u"]) <= -half_u + 0.003 and float(sp["max_u"]) >= half_u - 0.003
			walls_ok = walls_ok and wok
			walls_desc += "%s%s[%.2f..%.2f] " % [str(wspec[0]), "+" if float(wspec[1]) > 0.0 else "-", float(sp["min_y"]), float(sp["max_y"])]
		_check("%s: wainscot faces flush at +/-half, full wall span (y spans %s)" % [tier, walls_desc], walls_ok)
		var outer_ok := true
		for wspec in [["x", -(hw + 0.2)], ["x", hw + 0.2], ["z", -(hd + 0.2)], ["z", hd + 0.2]]:
			var so: Dictionary = _plane_span(tris, str(wspec[0]), float(wspec[1]), 0.002)
			outer_ok = outer_ok and bool(so["found"]) and float(so["max_y"]) >= wall_h - 0.30
		_check("%s: plaster band reaches half + 0.2 outward on all four walls (half %.2f/%.2f)" % [tier, hw, hd], outer_ok)
		# Nothing intrudes into the clear air box of the room (trim <= 0.12 m, beams drop 0.10).
		var intruders := 0
		for v in vs:
			var p := v as Vector3
			if absf(p.x) <= hw - 0.121 and absf(p.z) <= hd - 0.121 and p.y >= 0.03 and p.y <= wall_h - 0.13:
				intruders += 1
		_check("%s: room air box clear of shell geometry (|x| <= %.2f, |z| <= %.2f, y 0.03 .. %.2f; %d intruders)"
			% [tier, hw - 0.121, hd - 0.121, wall_h - 0.13, intruders], intruders == 0)
		# Ceiling: slab underside at wall_h (spanning inner + 0.2), top at
		# wall_h + 0.2, INT_BEAMS cross beams dropping to wall_h - 0.10.
		var has_beam_bottom := false
		var has_slab_under := false
		var has_slab_top := false
		var beam_mids: Dictionary = {}
		for hp in _horiz_planes(tris, 0.002):
			var hy: float = float(hp["y"])
			var span_x: float = maxf(absf(float(hp["min_x"])), absf(float(hp["max_x"])))
			if absf(hy - (wall_h - 0.10)) <= 0.002:
				has_beam_bottom = true
				if span_x >= hw + 0.05:
					beam_mids[int(round(((float(hp["min_z"]) + float(hp["max_z"])) * 0.5) * 100.0))] = true
			if absf(hy - wall_h) <= 0.002 and span_x >= hw + 0.2 - 0.003:
				has_slab_under = true
			if absf(hy - (wall_h + 0.20)) <= 0.002 and span_x >= hw + 0.2 - 0.003:
				has_slab_top = true
		var want_beams: int = int(INT_BEAMS.get(tier, 0))
		_check("%s: ceiling underside %.2f, slab top %.2f, %d beams drop to %.2f (found %d beam bottoms)"
			% [tier, wall_h, wall_h + 0.2, want_beams, wall_h - 0.10, beam_mids.size()],
			has_slab_under and has_slab_top and has_beam_bottom and beam_mids.size() == want_beams)
		# Door gap volume clear of triangles; frame posts flank it; lintel band above the door.
		var gap_hits := 0
		var front_band := 0
		for t in tris:
			var in_band := true
			for v in t:
				var p := v as Vector3
				if p.z < hd - 0.12 or p.y < 0.03:
					in_band = false
					break
			if not in_band:
				continue
			front_band += 1
			for gx in [-(door_w * 0.5 - 0.05), 0.0, door_w * 0.5 - 0.05]:
				for gy in [0.05, door_h * 0.5, door_h - 0.03]:
					if _tri_contains_xy(t, float(gx), float(gy)):
						gap_hits += 1
		_check("%s: doorway gap volume (|x| < %.2f, y < %.2f) clear of shell triangles (%d front-band tris, %d hits)"
			% [tier, door_w * 0.5, door_h, front_band, gap_hits], gap_hits == 0 and front_band > 0)
		var frame_pts := 0
		var lintel_pts := 0
		for v in vs:
			var p := v as Vector3
			if p.z >= hd - 0.07 and p.z <= hd + 0.08 and absf(p.x) >= door_w * 0.5 - 0.002 \
				and absf(p.x) <= door_w * 0.5 + 0.092 and p.y >= door_h - 0.01:
				frame_pts += 1
			if p.z >= hd - 0.12 and absf(p.x) <= door_w * 0.5 + 0.001 and p.y >= door_h + 0.05:
				lintel_pts += 1
		_check("%s: timber door frame flanks the gap to y = %.2f (%d post top verts)" % [tier, door_h, frame_pts], frame_pts > 0)
		if (wall_h - door_h) > 0.05:
			_check("%s: wall closes the lintel band above the door (%d verts at y >= %.2f)" % [tier, lintel_pts, door_h + 0.05], lintel_pts > 0)
		else:
			_check("%s: full-height doorway reaches the ceiling (no lintel band: %d verts)" % [tier, lintel_pts], lintel_pts == 0)
		room.queue_free()

		# Fallback: a tier with no interior model keeps the coloured box room.
		var copy: HouseData = hdata.duplicate() as HouseData
		copy.interior_model_path = ""
		var fb_room: Node3D = svc._build_interior_node("probe_fb_%s" % tier, copy)
		root.add_child(fb_room)
		var fb_boxes := 0
		for c in fb_room.get_children():
			if str(c.name).begins_with("piece_"):
				for cc in c.get_children():
					if cc is MeshInstance3D and (cc as MeshInstance3D).mesh is BoxMesh:
						fb_boxes += 1
		_check("%s: fallback (interior_model_path empty) keeps %d coloured BoxMesh pieces, no ModelRoot"
			% [tier, want_pieces], fb_room.get_node_or_null("ModelRoot") == null and fb_boxes == want_pieces)
		fb_room.queue_free()

	_finish()


func _finish() -> void:
	print("--- HOUSING MODELS PROBE: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _material_count(meshes: Array) -> int:
	var seen: Dictionary = {}
	for mi in meshes:
		var m := mi as MeshInstance3D
		if m.material_override != null:
			seen[m.material_override.get_instance_id()] = true
			continue
		for s in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(s)
			if mat != null:
				seen[mat.get_instance_id()] = true
	return seen.size()


func _merged_from_total(meshes: Array) -> int:
	var total := 0
	for mi in meshes:
		var v = (mi as MeshInstance3D).get_meta("merged_from", 1)
		total += int(v)
	return total


func _size_close(a: Vector3, b: Vector3, tol: float) -> bool:
	return absf(a.x - b.x) <= tol and absf(a.y - b.y) <= tol and absf(a.z - b.z) <= tol


func _find_type(n: Node, type_name: String) -> Node:
	if n.is_class(type_name):
		return n
	for c in n.get_children():
		var hit := _find_type(c, type_name)
		if hit != null:
			return hit
	return null


func _combined_bounds(root_node: Node3D, meshes: Array) -> AABB:
	var have := false
	var combined := AABB()
	for mi in meshes:
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var rel: Transform3D = _relative_xform(m, root_node)
		var box: AABB = rel * m.mesh.get_aabb()
		if not have:
			combined = box
			have = true
		else:
			combined = combined.merge(box)
	return combined


func _relative_xform(n: Node3D, ancestor: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != ancestor:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t


## The first BoxShape3D collider that is a direct child of `node`, in
## node-local space (the station collider).
func _collider_box(node: Node3D) -> AABB:
	for c in node.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var cs := c as CollisionShape3D
			var b := cs.shape as BoxShape3D
			return AABB(cs.position - b.size / 2.0, b.size)
	return AABB()


## True when `pt` (node-local space) sits inside any BoxShape3D collider
## under `node`.
func _point_in_collision(node: Node3D, pt: Vector3) -> bool:
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is CollisionShape3D and (n as CollisionShape3D).shape is BoxShape3D:
			var b := (n as CollisionShape3D).shape as BoxShape3D
			var local_box := AABB(-b.size / 2.0, b.size)
			if local_box.has_point(xf.affine_inverse() * pt):
				return true
		for c in n.get_children():
			var cxf: Transform3D = xf
			if c is Node3D:
				cxf = xf * (c as Node3D).transform
			stack.append([c, cxf])
	return false


## Every triangle of the given meshes in `host`-local space, as
## [Vector3 a, Vector3 b, Vector3 c] (section F shell measurements).
func _triangles_under(host: Node3D, meshes: Array) -> Array:
	var out: Array = []
	for mi in meshes:
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var rel: Transform3D = _relative_xform(m, host)
		for s in m.mesh.get_surface_count():
			var arrays: Array = m.mesh.surface_get_arrays(s)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx = arrays[Mesh.ARRAY_INDEX]
			if idx != null and (idx as PackedInt32Array).size() >= 3:
				var ia: PackedInt32Array = idx
				for k in range(0, ia.size() - 2, 3):
					out.append([rel * verts[ia[k]], rel * verts[ia[k + 1]], rel * verts[ia[k + 2]]])
			else:
				for k in range(0, verts.size() - 2, 3):
					out.append([rel * verts[k], rel * verts[k + 1], rel * verts[k + 2]])
	return out


## True when the 2D point (px, py) lies inside the X/Y projection of a
## [a, b, c] triangle (edge points count as inside). Section F doorway test.
func _tri_contains_xy(tri: Array, px: float, py: float) -> bool:
	return _tri_contains_pair(tri, px, py, 0, 1)


## Same test on the X/Z projection (floor sampling: px = world x, py = world z).
func _tri_contains_xz(tri: Array, px: float, pz: float) -> bool:
	return _tri_contains_pair(tri, px, pz, 0, 2)


func _tri_contains_pair(tri: Array, px: float, py: float, ia: int, ib: int) -> bool:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var ax: float = a[ia]
	var ay: float = a[ib]
	var bx: float = b[ia]
	var by: float = b[ib]
	var cx: float = c[ia]
	var cy: float = c[ib]
	var d1: float = (px - bx) * (ay - by) - (ax - bx) * (py - by)
	var d2: float = (px - cx) * (by - cy) - (bx - cx) * (py - cy)
	var d3: float = (px - ax) * (cy - ay) - (cx - ax) * (py - ay)
	var has_neg: bool = d1 < -0.000001 or d2 < -0.000001 or d3 < -0.000001
	var has_pos: bool = d1 > 0.000001 or d2 > 0.000001 or d3 > 0.000001
	return not (has_neg and has_pos)


## Horizontal triangles (all three vertices at the same y within `tol`):
## each entry is {y, min_x, max_x, min_z, max_z}. Section F ceiling test.
func _horiz_planes(tris: Array, tol: float) -> Array:
	var out: Array = []
	for t in tris:
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var c: Vector3 = t[2]
		if absf(a.y - b.y) <= tol and absf(a.y - c.y) <= tol:
			out.append({
				"y": a.y,
				"min_x": minf(a.x, minf(b.x, c.x)), "max_x": maxf(a.x, maxf(b.x, c.x)),
				"min_z": minf(a.z, minf(b.z, c.z)), "max_z": maxf(a.z, maxf(b.z, c.z)),
			})
	return out


## Union span of the triangles lying in the vertical plane `axis` = `value`
## (axis "x" or "z") within `tol`: {found, min_u, max_u, min_y, max_y} where
## `u` is the other horizontal coordinate (x for a z plane, z for an x plane).
func _plane_span(tris: Array, axis: String, value: float, tol: float) -> Dictionary:
	var out := {"found": false, "min_u": 99.0, "max_u": -99.0, "min_y": 99.0, "max_y": -99.0}
	for t in tris:
		var ok := true
		for v in t:
			var p := v as Vector3
			var cv: float = p.x if axis == "x" else p.z
			if absf(cv - value) > tol:
				ok = false
				break
		if not ok:
			continue
		out["found"] = true
		for v in t:
			var p := v as Vector3
			var u: float = p.z if axis == "x" else p.x
			out["min_u"] = minf(float(out["min_u"]), u)
			out["max_u"] = maxf(float(out["max_u"]), u)
			out["min_y"] = minf(float(out["min_y"]), p.y)
			out["max_y"] = maxf(float(out["max_y"]), p.y)
	return out
