## probe_world_perf -- what the world COSTS to draw.
## Run: godot --headless --path . --script res://tests/probe_world_perf.gd
##
## "Make it performant" needs numbers, not adjectives. This measures the two
## things a headless host can honestly measure -- the CPU cost of deriving a
## chunk, and the NODE/MATERIAL count that becomes the draw bill -- and pins the
## structural half as a budget so a future round cannot quietly double it.
##
## Wall-clock timings are reported as [info] and never asserted: a loaded CI
## runner can burn a second without the code changing (the flake law).
## Structural counts ARE asserted, because they are the same number on every
## machine.
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## Budgets: measured on the shipped world (344 nodes, 44 materials per chunk
## near spawn) with ~1.5x headroom. A round that doubles the bill -- a family
## dropping its batch, a material minted per instance -- trips this.
const BUDGET_NODES_PER_CHUNK: int = 600
const BUDGET_MATERIALS_PER_CHUNK: int = 70

var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(Provider.new(), 20000.0, parent)
	layer.chunk_depth = 6

	var spawn_key: int = PropChunk.chunk_for_dir(TerrainGen.SPAWN_CENTER, 6)

	# P1: derive cost (info only -- wall clock).
	var t0: int = Time.get_ticks_usec()
	var samples: int = 12
	for i in range(samples):
		layer.derive_fresh(spawn_key + i * 7919)
	var per_derive_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(samples)
	print("  [info] chunk derive: %.1f ms/chunk (%d samples)" % [per_derive_ms, samples])

	# P2: build one chunk and count what it puts in the tree.
	for _i in range(40):
		layer.update(TerrainGen.SPAWN_CENTER * 20000.0)
	var built: int = layer.built_count()
	_check("P2 streaming built chunks near the viewer (%d)" % built, built > 0)

	var acc: Dictionary = {"nodes": 0, "meshes": 0, "mm": 0, "mmi": 0, "mats": {}}
	for chunk in parent.get_children():
		_count_rec(chunk, acc)
	var nodes: int = int(acc["nodes"])
	var meshes: int = int(acc["meshes"])
	var multimeshes: int = int(acc["mm"])
	var multimesh_instances: int = int(acc["mmi"])
	var mats: int = (acc["mats"] as Dictionary).size()
	print("  [info] near set: %d chunks, %d nodes, %d MeshInstance3D, %d MultiMesh (%d instances), %d unique materials" % [
			parent.get_child_count(), nodes, meshes, multimeshes, multimesh_instances, mats])

	if parent.get_child_count() > 0:
		var nodes_per_chunk: int = int(round(float(nodes) / float(parent.get_child_count())))
		var mats_per_chunk: int = int(round(float(mats) / float(parent.get_child_count())))
		print("  [info] per chunk: %d nodes, %d materials" % [nodes_per_chunk, mats_per_chunk])
		_check("P3 nodes per chunk within budget (%d <= %d)" % [nodes_per_chunk, BUDGET_NODES_PER_CHUNK],
				nodes_per_chunk <= BUDGET_NODES_PER_CHUNK)
		_check("P4 materials per chunk within budget (%d <= %d)" % [mats_per_chunk, BUDGET_MATERIALS_PER_CHUNK],
				mats_per_chunk <= BUDGET_MATERIALS_PER_CHUNK)

	# P5: the batch law holds -- the high-cardinality families (tufts, loose
	# stones, far trees) must be MultiMesh, never one node each.
	_check("P5 the dense families are batched (MultiMesh present, %d batches)" % multimeshes,
			multimeshes > 0)
	_check("P5 the batches carry many instances (%d)" % multimesh_instances,
			multimesh_instances > 100)

	# P6: the material BUCKET is a bucket. The prop families used to mint a
	# StandardMaterial3D per instance (74 materials in one chunk); the same
	# colour must now resolve to the same object, or the bucket has quietly
	# become a cache miss and the draw bill is back.
	var m1: Material = layer._mat_bucket(Color(0.3, 0.2, 0.1))
	var m2: Material = layer._mat_bucket(Color(0.302, 0.201, 0.099))
	var m3: Material = layer._mat_bucket(Color(0.9, 0.1, 0.1))
	_check("P6 the same colour resolves to the same material", m1 == m2 and m1 != null)
	_check("P6 a different colour gets its own material", m1 != m3)

	# P7: the rock field is ONE batch at any density. Sample chunks for the
	# heaviest rock population, build that chunk, and prove the field emits no
	# node per rock -- the defect this round removed (one MeshInstance3D, and one
	# material, per rock and per scree stone).
	var best_key: int = spawn_key
	var best_rocks: int = 0
	for k in layer._rocks_by_chunk.keys():
		var n: int = (layer._rocks_by_chunk[k] as Array).size()
		if n > best_rocks:
			best_rocks = n
			best_key = k
	print("  [info] rock-heaviest sampled chunk %d holds %d rocks" % [best_key, best_rocks])
	if best_rocks > 0:
		layer._build_chunk(best_key, PropChunk.chunk_center_dir(best_key, layer.chunk_depth))
		var rock_chunk = layer._built.get(best_key)
		var batch = null
		var loose_rocks: int = 0
		for ch in rock_chunk.get_children():
			if ch is MultiMeshInstance3D and String(ch.name) == "Rocks":
				batch = ch
			elif ch is MeshInstance3D and String(ch.name).begins_with("Rock"):
				loose_rocks += 1
		var painted: int = batch.multimesh.instance_count if batch != null else 0
		var rocks_n: int = int(batch.get_meta("rock_count", -1)) if batch != null else -1
		var scree_n: int = int(batch.get_meta("scree_count", -1)) if batch != null else -1
		print("  [info] that chunk paints %d rocks + %d scree stones in ONE batch (%d instances), %d loose rock nodes" % [
				rocks_n, scree_n, painted, loose_rocks])
		_check("P7 the rock field is a single batch (%d instances)" % painted, batch != null and painted >= best_rocks)
		_check("P7 every rock and collar stone is painted (%d == %d + %d)" % [painted, rocks_n, scree_n],
				painted == rocks_n + scree_n)
		_check("P7 no node is emitted per rock (%d loose)" % loose_rocks, loose_rocks == 0)

	if _fails > 0:
		push_error("[probe_world_perf] FAILURES (%d fails)" % _fails)
		quit(1)
		return
	print("[probe_world_perf] all checks passed")
	quit(0)


func _count_rec(n: Node, acc: Dictionary) -> void:
	acc["nodes"] = int(acc["nodes"]) + 1
	if n is MeshInstance3D:
		acc["meshes"] = int(acc["meshes"]) + 1
		var mi := n as MeshInstance3D
		if mi.material_override != null:
			acc["mats"][mi.material_override] = true
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var m: Material = mi.mesh.surface_get_material(s)
				if m != null:
					acc["mats"][m] = true
	if n is MultiMeshInstance3D:
		acc["mm"] = int(acc["mm"]) + 1
		var mmi := n as MultiMeshInstance3D
		if mmi.multimesh != null:
			acc["mmi"] = int(acc["mmi"]) + mmi.multimesh.instance_count
		if mmi.material_override != null:
			acc["mats"][mmi.material_override] = true
	for c in n.get_children():
		_count_rec(c, acc)


func _check(label: String, cond: bool) -> void:
	if cond:
		print("  [OK] %s" % label)
	else:
		_fails += 1
		push_error("  [FAIL] %s" % label)
