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

## Budgets, measured on the shipped world near spawn: 344 geometry nodes across
## 40 streamed chunks (8.6 per chunk -- the far chunks are batches, not nodes)
## and 45 unique materials for the WHOLE near set, because the material bucket
## is shared by every chunk. Both numbers used to be divided by the wrong
## child count, which reported "344 nodes, 45 materials per chunk" -- off by
## the chunk count, and a budget 40x the real bill cannot catch a regression.
##
## A family dropping its batch is the defect these catch: one unbatched tree
## family is ~2 nodes per tree per chunk, so the node ratchet trips long before
## the old 600 would have.
const BUDGET_NODES_PER_CHUNK: int = 60
const BUDGET_MATERIALS_NEAR_SET: int = 70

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
	print("  [info] chunk derive COLD: %.1f ms/chunk (%d samples)" % [per_derive_ms, samples])
	# The cold number is one-time terrain-noise warmup; what a player feels when
	# a chunk streams in again is the WARM derive. Report both, so a regression
	# in either is visible instead of averaged into one misleading figure.
	t0 = Time.get_ticks_usec()
	for i in range(samples):
		layer.derive_fresh(spawn_key + i * 7919)
	var warm_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(samples)
	print("  [info] chunk derive WARM: %.2f ms/chunk (same %d keys, re-derived)" % [warm_ms, samples])

	# P2: build one chunk and count what it puts in the tree.
	# The streaming build is time-sliced (`DRIFT_SLICE_MS`), so a fixed number
	# of updates is a wall-clock race: a loaded runner built 0 chunks in 40
	# updates while a quiet one built 2. P2 only asks that the stream DOES
	# build, so pump until the first chunk lands (bounded) instead of timing
	# the absence of one.
	var pumps: int = 0
	while pumps < 1200 and layer.built_count() == 0:
		layer.update(TerrainGen.SPAWN_CENTER * 20000.0)
		pumps += 1
	var built: int = layer.built_count()
	print("  [info] P2 built the first chunk after %d update(s)" % pumps)
	_check("P2 streaming built chunks near the viewer (%d)" % built, built > 0)

	var acc: Dictionary = {"nodes": 0, "meshes": 0, "mm": 0, "mmi": 0, "mats": {}}
	for chunk in parent.get_children():
		_count_rec(chunk, acc)
	var nodes: int = int(acc["nodes"])
	var meshes: int = int(acc["meshes"])
	var multimeshes: int = int(acc["mm"])
	var multimesh_instances: int = int(acc["mmi"])
	var mats: int = (acc["mats"] as Dictionary).size()
	# The chunks live under the layer's own root, so the number of STREAMED
	# chunks is built_count(), not the parent's child count (which is 1).
	var chunk_n: int = layer.built_count()
	print("  [info] near set: %d chunks, %d nodes, %d MeshInstance3D, %d MultiMesh (%d instances), %d unique materials" % [
			chunk_n, nodes, meshes, multimeshes, multimesh_instances, mats])

	# P2b: the FAMILY census. "Should we add a distance LOD?" is a question about
	# which family carries the nodes, so count them per family instead of
	# arguing from the total. A family that is a MultiMesh is already paying one
	# draw; only an individual-mesh family can be worth a level of detail, and
	# only if its node count is large enough to matter.
	var census: Dictionary = {}
	for chunk in parent.get_children():
		_census_rec(chunk, census)
	var census_rows: Array = census.keys()
	census_rows.sort()
	for fam in census_rows:
		var row: Dictionary = census[fam]
		print("  [info] family %-14s nodes=%-4d meshes=%-3d batches=%-3d instances=%d" % [
				fam, int(row.get("nodes", 0)), int(row.get("meshes", 0)),
				int(row.get("batches", 0)), int(row.get("instances", 0))])

	if chunk_n > 0:
		var nodes_per_chunk: int = int(round(float(nodes) / float(chunk_n)))
		print("  [info] across %d streamed chunks: %d nodes (%.1f/chunk), %d unique materials (shared bucket)" % [
				chunk_n, nodes, float(nodes) / float(chunk_n), mats])
		_check("P3 nodes per chunk within budget (%d <= %d over %d chunks)" % [nodes_per_chunk, BUDGET_NODES_PER_CHUNK, chunk_n],
				nodes_per_chunk <= BUDGET_NODES_PER_CHUNK)
		_check("P4 the near set mints no material per chunk (%d <= %d shared)" % [mats, BUDGET_MATERIALS_NEAR_SET],
				mats <= BUDGET_MATERIALS_NEAR_SET)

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

	# P8: the census as a RATCHET. "Does a family need a distance LOD?" has one
	# measurable answer -- how many individual meshes a family emits -- so pin
	# the two facts that make the answer NO today. A family that stops batching,
	# or a near-field that starts emitting one node per prop, trips these long
	# before the node budget notices.
	var individual: int = 0
	var batched_families_with_nodes: Array = []
	for fam2 in census_rows:
		var r2: Dictionary = census[fam2]
		if String(fam2).begins_with("@"):
			individual += int(r2.get("meshes", 0))
			continue
		individual += int(r2.get("meshes", 0))
		if int(r2.get("batches", 0)) > 0 and int(r2.get("meshes", 0)) > 0:
			batched_families_with_nodes.append(String(fam2))
	_check("P8 the individual-mesh bill stays small (%d meshes across %d chunks)" % [individual, chunk_n],
			individual <= 80)
	_check("P8 no batched family also emits per-instance nodes (%s)" % str(batched_families_with_nodes),
			batched_families_with_nodes.is_empty())

	if _fails > 0:
		push_error("[probe_world_perf] FAILURES (%d fails)" % _fails)
		quit(1)
		return
	print("[probe_world_perf] all checks passed")
	quit(0)


## Per-family tally, keyed by the node-name stem the builders already use
## ("Tree_...", "Boulder...", "Rocks", "Grass", "Tuft..."). The stem is the
## family the builder chose, so this reads the renderer's own dispatch rather
## than re-deriving a taxonomy here.
func _census_rec(n: Node, census: Dictionary) -> void:
	var stem: String = _family_stem(String(n.name))
	if not census.has(stem):
		census[stem] = {"nodes": 0, "meshes": 0, "batches": 0, "instances": 0}
	var row: Dictionary = census[stem]
	row["nodes"] = int(row["nodes"]) + 1
	if n is MultiMeshInstance3D:
		row["batches"] = int(row["batches"]) + 1
		var mmi := n as MultiMeshInstance3D
		if mmi.multimesh != null:
			row["instances"] = int(row["instances"]) + mmi.multimesh.instance_count
	elif n is MeshInstance3D:
		row["meshes"] = int(row["meshes"]) + 1
	for c in n.get_children():
		_census_rec(c, census)


func _family_stem(node_name: String) -> String:
	var at: int = node_name.find("_")
	if at < 0:
		at = node_name.find("@")
	if at > 0:
		return node_name.substr(0, at)
	# "Boulder7", "Tuft12" -- a trailing digit run is an instance index.
	var end: int = node_name.length()
	while end > 0 and node_name[end - 1].is_valid_int():
		end -= 1
	if end > 0 and end < node_name.length():
		return node_name.substr(0, end)
	return node_name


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
