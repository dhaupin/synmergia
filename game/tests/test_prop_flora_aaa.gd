## test_prop_flora_aaa.gd -- the AAA flora/prop pass checks.
##
##   F1  new decorative detail kinds exist and resolve by biome (log/stump in
##       the wooded + grassland bands, reed on the shore + marsh);
##   F2  their batch builders produce one MultiMesh per part with the derived
##       counts and every instance seated through detail_seat_radial;
##   F3  near trees carry a merged Limbs mesh (root buttresses + branch forks)
##       and per-tree canopy hue varies with yaw/tint;
##   F4  moist-biome boulders can wear a MossCap; rock field transforms vary
##       per instance without changing the rock/scree count.
## Run: godot --headless --path . --script res://tests/test_prop_flora_aaa.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(Provider.new(), 20000.0, parent, 6)
	layer.ground_lift = 0.52
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER

	# F1: kinds are new, distinct and reachable by biome.
	_check("F1a new kinds are appended after FERN (%d, %d, %d)" % [
		PropLayer.KIND_LOG, PropLayer.KIND_REED, PropLayer.KIND_STUMP],
		PropLayer.KIND_LOG > PropLayer.KIND_FERN
		and PropLayer.KIND_REED > PropLayer.KIND_LOG
		and PropLayer.KIND_STUMP > PropLayer.KIND_REED)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var counts: Dictionary = {}
	for bi in [TerrainGen.BiomeId.SHORE, TerrainGen.BiomeId.SWAMP,
			TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.GRASSLAND]:
		counts[bi] = {}
		for _i in range(1200):
			var kd: int = layer._detail_kind(bi, rng)
			counts[bi][kd] = int(counts[bi].get(kd, 0)) + 1
	_check("F1b shore carries reeds and swamp carries reeds (%d, %d)" % [
		int(counts[TerrainGen.BiomeId.SHORE].get(PropLayer.KIND_REED, 0)),
		int(counts[TerrainGen.BiomeId.SWAMP].get(PropLayer.KIND_REED, 0))],
		int(counts[TerrainGen.BiomeId.SHORE].get(PropLayer.KIND_REED, 0)) > 0
		and int(counts[TerrainGen.BiomeId.SWAMP].get(PropLayer.KIND_REED, 0)) > 0)
	_check("F1c forest carries logs and stumps (%d, %d)" % [
		int(counts[TerrainGen.BiomeId.FOREST].get(PropLayer.KIND_LOG, 0)),
		int(counts[TerrainGen.BiomeId.FOREST].get(PropLayer.KIND_STUMP, 0))],
		int(counts[TerrainGen.BiomeId.FOREST].get(PropLayer.KIND_LOG, 0)) > 0
		and int(counts[TerrainGen.BiomeId.FOREST].get(PropLayer.KIND_STUMP, 0)) > 0)
	_check("F1d grassland carries logs and stumps (%d, %d)" % [
		int(counts[TerrainGen.BiomeId.GRASSLAND].get(PropLayer.KIND_LOG, 0)),
		int(counts[TerrainGen.BiomeId.GRASSLAND].get(PropLayer.KIND_STUMP, 0))],
		int(counts[TerrainGen.BiomeId.GRASSLAND].get(PropLayer.KIND_LOG, 0)) > 0
		and int(counts[TerrainGen.BiomeId.GRASSLAND].get(PropLayer.KIND_STUMP, 0)) > 0)

	# F2: batch builders + seating.
	var holder := Node3D.new()
	get_root().add_child(holder)
	var recs: Array = [
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_LOG, "dir": spawn,
			"h": 5.0, "bid": 1, "site_id": "t_log", "r_l": 0.20, "len": 1.8,
			"yaw": 0.4, "tint": 0.5},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_REED, "dir": spawn,
			"h": 5.0, "bid": 1, "site_id": "t_reed", "h_r": 1.0, "n": 3,
			"yaw": 0.7, "tint": 0.2},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_STUMP, "dir": spawn,
			"h": 5.0, "bid": 1, "site_id": "t_stump", "stump_r": 0.28,
			"stump_h": 0.5, "yaw": 1.1, "tint": 0.4},
	]
	layer._build_detail_batch(recs, holder)
	var got: Dictionary = {}
	for ch in holder.get_children():
		if ch is MultiMeshInstance3D and ch.multimesh != null:
			got[String(ch.name)] = int(ch.multimesh.instance_count)
	_check("F2a log batch parts + counts (Log=%d LogMoss=%d)" % [
		int(got.get("Log", 0)), int(got.get("LogMoss", 0))],
		int(got.get("Log", 0)) == 1 and int(got.get("LogMoss", 0)) == 1)
	_check("F2b reed batch parts + counts (Reed=%d ReedHead=%d)" % [
		int(got.get("Reed", 0)), int(got.get("ReedHead", 0))],
		int(got.get("Reed", 0)) == 3 and int(got.get("ReedHead", 0)) == 3)
	_check("F2c stump batch parts + counts (Stump=%d StumpTop=%d)" % [
		int(got.get("Stump", 0)), int(got.get("StumpTop", 0))],
		int(got.get("Stump", 0)) == 1 and int(got.get("StumpTop", 0)) == 1)
	var lb: Basis = layer._y_scaled_basis(Vector3(1, 0, 0), 0.2, 1.8, 0.2)
	_check("F2d _y_scaled_basis runs Y along the lean axis at the requested scale",
		lb.y.normalized().distance_to(Vector3(1, 0, 0)) < 0.001
		and absf(lb.y.length() - 1.8) < 0.001 and absf(lb.x.length() - 0.2) < 0.001
		and absf(lb.z.length() - 0.2) < 0.001 and lb.determinant() > 0.0)

	# F3: near tree limbs + canopy hue variety.
	var th := Node3D.new()
	get_root().add_child(th)
	var tree_inst: Dictionary = {"family": PropLayer.FAMILY_TREE, "dir": spawn, "h": 5.0,
		"species": TerrainGen.TreeSpecies.BROADLEAF, "trunk_h": 2.5, "crown": 1.5,
		"gval": 0.35, "tint_r": 0.20, "yaw": 0.6, "vine_n": 0}
	layer._build_tree(tree_inst, th, false)
	var tree_node: Node3D = null
	for ch in th.get_children():
		if String(ch.name).begins_with("Tree"):
			tree_node = ch as Node3D
	var limbs: MeshInstance3D = null
	if tree_node != null:
		limbs = tree_node.get_node_or_null("Limbs") as MeshInstance3D
	_check("F3a near tree carries a Limbs mesh", limbs != null and limbs.mesh is ArrayMesh)
	if limbs != null and limbs.mesh is ArrayMesh:
		var arr: Array = limbs.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		_check("F3b limbs merge root buttresses and branch forks (%d verts)" % verts.size(),
			verts.size() >= 150 and verts.size() <= 1200)
		var shape: Dictionary = layer.TREE_SHAPE[TerrainGen.TreeSpecies.BROADLEAF]
		var limbs2: Mesh = layer._tree_limbs_mesh(TerrainGen.TreeSpecies.BROADLEAF, shape, 2.5, 1.5)
		_check("F3c limb mesh is cached by species + quantised size", limbs2 == limbs.mesh)
	var shape2: Dictionary = layer.TREE_SHAPE[TerrainGen.TreeSpecies.BROADLEAF]
	var c1: Color = layer._tree_base_color({"tint_r": 0.20, "gval": 0.38, "yaw": 0.1}, shape2)
	var c2: Color = layer._tree_base_color({"tint_r": 0.20, "gval": 0.38, "yaw": 2.9}, shape2)
	_check("F3d canopy hue varies per tree (b %.3f vs %.3f)" % [c1.b, c2.b], absf(c1.b - c2.b) > 0.01)

	# F4: boulder moss cap + varied rock transforms.
	var moist_dir: Vector3 = Vector3.ZERO
	for i in range(600):
		var d: Vector3 = Vector3(sin(float(i) * 2.399), 0.3, cos(float(i) * 1.7)).normalized()
		if layer._boulder_moss_on(d):
			moist_dir = d
			break
	_check("F4a a moist-biome direction selects a moss cap", moist_dir != Vector3.ZERO)
	var dry_dir: Vector3 = TerrainGen.sun_pans_dir()
	_check("F4b desert boulder carries no moss cap", not layer._boulder_moss_on(dry_dir))
	if moist_dir != Vector3.ZERO:
		var bh := Node3D.new()
		get_root().add_child(bh)
		layer._build_boulder({"family": PropLayer.FAMILY_BOULDER, "dir": moist_dir,
			"h": 5.0, "radius": 2.0, "yaw": 0.3, "face": 0}, bh)
		var bnode: Node3D = null
		for ch in bh.get_children():
			if String(ch.name).begins_with("Boulder"):
				bnode = ch as Node3D
		var cap: Node = bnode.get_node_or_null("MossCap") if bnode != null else null
		_check("F4c moist boulder gets a MossCap child", cap != null and cap is MeshInstance3D)
		# F4e: the single builder carries the spec radius as its scale (the unit
		# `_rock_mesh` painted a 1 m pebble before; the moss cap inherits it).
		var bsc: Vector3 = (bnode as Node3D).scale if bnode != null else Vector3.ZERO
		_check("F4e boulder mesh scales to its spec radius (2.0 m, was unit 1.0)",
			bnode != null and absf(bsc.x - 2.0) < 0.001 and absf(bsc.y - 2.0) < 0.001 and absf(bsc.z - 2.0) < 0.001)
	var rock_holder := Node3D.new()
	get_root().add_child(rock_holder)
	var r1: Vector3 = Vector3(0.3, 0.2, 0.9).normalized()
	var r2: Vector3 = Vector3(-0.6, 0.4, 0.5).normalized()
	layer._build_rock_batch([
		{"family": PropLayer.FAMILY_ROCK, "dir": r1, "h": 5.0, "scale": 1.0, "yaw": 0.1, "face": 0},
		{"family": PropLayer.FAMILY_ROCK, "dir": r2, "h": 5.0, "scale": 1.0, "yaw": 0.1, "face": 0},
	], rock_holder)
	var rocks_mmi: MultiMeshInstance3D = rock_holder.get_node_or_null("Rocks") as MultiMeshInstance3D
	var b1: Basis = layer._rock_batch_basis(r1, 0.1, 1.0)
	var b2: Basis = layer._rock_batch_basis(r2, 0.1, 1.0)
	_check("F4d rock field batch keeps its count and varies transforms per rock",
		rocks_mmi != null and rocks_mmi.multimesh != null
		and rocks_mmi.multimesh.instance_count == 2
		and int(rocks_mmi.get_meta("rock_count", -1)) == 2
		and not b1.is_equal_approx(b2) and b1.determinant() > 0.0 and b2.determinant() > 0.0)

	print("test_prop_flora_aaa: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
