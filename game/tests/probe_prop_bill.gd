## probe_prop_bill -- T0G06T-SYN-MMS5J: the per-family prop bill at one capture
## spot, on any tree, measured from the real builders.
##
## It drives the real PropLayer + TerrainProvider + grass band at a capture
## direction, drains the grass, builds every in-band chunk's props, and prints
## one line per family: instances, surface triangles, and triangles per
## instance. A MultiMeshInstance3D counts instances x triangles; a
## MeshInstance3D counts its own triangles. Families are the node names the
## builders already give their output, with trailing instance indices stripped.
##
## Run the SAME probe on two commits and diff the table: the per-family delta
## IS the primitive attribution. Terrain (the clipmap) is not in this bill --
## globe_clipmap.gd is identical between the two commits under test, so it
## cannot move.
##
## Run: godot --headless --path . --script res://tests/probe_prop_bill.gd
##   optional args after `--`: <spot> [x y z]   (spot: spawn|hill|dry|lake|kelpfall|all)
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const SPOTS := {
	"spawn": Vector3(1.0, 0.0, 0.0),
	"hill": Vector3(0.99937, 0.00045, 0.03535),
	"dry": Vector3(0.94071, 0.22700, -0.25205),
	"lake": Vector3(0.99854, 0.05395, -0.00030),
	"kelpfall": Vector3(0.93558, -0.34705, 0.06520),
}

var _prov
var _parent: Node3D
var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	QualityTier.install(QualityTier.MEDIUM, {"grass": 0.7})
	_prov = TerrainProvider.new()
	if _prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		print("FAIL: no world content in this mode")
		quit(1)
		return
	_parent = Node3D.new()
	get_root().add_child(_parent)
	var which: String = "all"
	var dir: Vector3 = Vector3.ZERO
	var argv: PackedStringArray = OS.get_cmdline_user_args()
	if argv.size() >= 1:
		which = String(argv[0])
	if argv.size() >= 4:
		dir = Vector3(float(argv[1]), float(argv[2]), float(argv[3]))
	var ids: Array = SPOTS.keys()
	ids.sort()
	for id in ids:
		if which != "all" and which != String(id):
			continue
		await _spot(String(id), SPOTS[id])
	if dir != Vector3.ZERO:
		await _spot("custom", dir)
	print("--- PROP BILL: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _spot(id: String, dir_in: Vector3) -> void:
	var dir: Vector3 = dir_in.normalized()
	var prof: Dictionary = GrassCarpet.tier_profile()
	var radius: float = float(prof["radius_m"])
	var band: float = GrassCarpet.band_m(radius)
	var layer := PropLayer.new()
	layer.configure(_prov, RADIUS, _parent, 6)
	layer._grass_viewer = dir
	var in_band: Array = []
	for k in PropChunk.chunks_in_radius(dir, band / RADIUS, 6):
		if PropChunk.chunk_center_dir(k, 6).angle_to(dir) * RADIUS <= band \
				and PropChunk.chunk_edge_dist_m(dir, k, RADIUS, 6) <= radius + 1.0:
			in_band.append(k)
	for k in in_band:
		var cnode := Node3D.new()
		get_root().add_child(cnode)
		layer._built[k] = cnode
		layer._chunk_nodes[k] = {}
	layer._update_grass_band(dir)
	var guard: int = 0
	while not layer._grass_jobs.is_empty() and guard < 8000:
		layer._grass_advance(60.0)
		guard += 1
	var fam: Dictionary = {}
	# Grass first: the carpet lives under the pre-created chunk nodes, and a
	# chunk build replaces them.
	for k in in_band:
		var nd = layer._built.get(k)
		if nd != null and is_instance_valid(nd):
			_walk(nd, fam)
	for k in in_band:
		layer._build_chunk(k, dir)
	_walk(layer._root, fam)
	_report(id, fam, in_band.size())


func _walk(node: Node, fam: Dictionary) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var mesh: Mesh = null
		var instances: int = 1
		# A MultiMeshInstance3D is a GeometryInstance3D, NOT a MeshInstance3D:
		# test it first or every batched family reads as nothing.
		if n is MultiMeshInstance3D:
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			if mm == null:
				continue
			mesh = mm.mesh
			instances = mm.instance_count
		elif n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
		else:
			continue
		if mesh == null or instances <= 0:
			continue
		var key: String = _family(String(n.get_name()))
		if not fam.has(key):
			fam[key] = {"instances": 0, "tris": 0}
		var rec: Dictionary = fam[key]
		rec["instances"] = int(rec["instances"]) + instances
		rec["tris"] = int(rec["tris"]) + _tris(mesh) * instances


func _tris(mesh: Mesh) -> int:
	var total: int = 0
	for i in range(mesh.get_surface_count()):
		var arr: Array = mesh.surface_get_arrays(i)
		if arr.is_empty():
			continue
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() >= 3:
			total += int((idx as PackedInt32Array).size() / 3)
			continue
		var verts = arr[Mesh.ARRAY_VERTEX]
		if verts != null:
			total += int((verts as PackedVector3Array).size() / 3)
	return total


func _family(name: String) -> String:
	var s: String = name
	while s.length() > 1 and s[s.length() - 1].is_valid_int():
		s = s.substr(0, s.length() - 1)
	return s


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("PASS %s" % label)
	else:
		_fail += 1
		print("FAIL %s" % label)


func _report(id: String, fam: Dictionary, chunks: int) -> void:
	var keys: Array = fam.keys()
	keys.sort()
	var total: int = 0
	var grass: int = 0
	for k in keys:
		total += int(fam[k]["tris"])
		if String(k).begins_with("Grass"):
			grass += int(fam[k]["tris"])
	print("=== %s: %d chunks, %d tris (grass %d, other %d)" % [id, chunks, total, grass, total - grass])
	var thin: Array = []
	for k in keys:
		var r: Dictionary = fam[k]
		var inst: int = int(r["instances"])
		var per: float = (float(r["tris"]) / float(inst)) if inst > 0 else 0.0
		if per <= 0.0:
			thin.append(String(k))
		print("  %-26s %9d inst %12d tris %7.1f/inst" % [String(k), inst, int(r["tris"]), per])
	# Two checks, so the table can never be an empty receipt: a spot must bill
	# something, and no family may report zero triangles per instance.
	_check("%s bills a non-empty prop set (%d chunks, %d tris)" % [id, chunks, total], chunks > 0 and total > 0)
	_check("%s every family has a positive triangle count (%d families)" % [id, keys.size()], thin.is_empty())
