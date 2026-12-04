## probe_prop_far_batch -- the FAR ring's draw-call inventory.
##
## The law this measures (AGENTS.md, "the ground seat contract"): density of
## the UNBATCHED families is bounded by DRAW CALLS, not triangles, so the far
## ring must be batches only. `_build_chunk`'s far path claims exactly that
## (trees -> FarTrunks/FarCanopies, details -> one proxy MultiMesh per big
## kind). This probe counts it instead of trusting the comment: per far chunk,
## the draw calls (a mesh's surface count), the instances, and WHICH batch
## carries them. It also reports the whole ring's extrapolation, so a family
## that is cheap per chunk but submitted for 2 km of ground shows up.
##
## Run: godot --headless --path . --script res://tests/probe_prop_far_batch.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const DEPTH: int = 6
const SAMPLE: int = 10

var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(Provider.new(), RADIUS, parent, DEPTH)
	var viewer: Vector3 = TerrainGen.SPAWN_CENTER

	# ---- The ring, as the streaming tick sees it -------------------------
	var ring: Array = PropChunk.chunks_in_radius(viewer, layer._load_radius / RADIUS, DEPTH)
	var near_keys: Array = []
	var far_keys: Array = []
	for k in ring:
		var dist: float = PropChunk.chunk_center_dir(k, DEPTH).angle_to(viewer) * RADIUS
		if dist <= PropLayer.NEAR_RADIUS_M:
			near_keys.append(k)
		else:
			far_keys.append(k)
	far_keys.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, DEPTH).angle_to(viewer) \
			< PropChunk.chunk_center_dir(b, DEPTH).angle_to(viewer))
	print("[far] ring %d chunks: %d near (<= %.0f m), %d far (load %.0f m)"
		% [ring.size(), near_keys.size(), PropLayer.NEAR_RADIUS_M, far_keys.size(), layer._load_radius])
	_check("R1 the ring splits into near and far sets", near_keys.size() > 0 and far_keys.size() > 0)

	# ---- Sample the far ring: spread across the whole radius -------------
	var picks: Array = []
	var step: int = maxi(1, far_keys.size() / SAMPLE)
	for i in range(0, far_keys.size(), step):
		picks.append(far_keys[i])
		if picks.size() >= SAMPLE:
			break

	var total_draws: int = 0
	var total_inst: int = 0
	var by_name: Dictionary = {}
	var per_chunk: Array = []
	var derive_us: int = 0
	for k in picks:
		var t0: int = Time.get_ticks_usec()
		layer._build_chunk(k, viewer)
		derive_us += Time.get_ticks_usec() - t0
		var node = layer._built.get(k)
		var inv: Dictionary = _inventory(node)
		per_chunk.append({"key": k, "draws": int(inv["draws"]), "inst": int(inv["instances"]),
			"nodes": int(inv["nodes"]), "dist": PropChunk.chunk_center_dir(k, DEPTH).angle_to(viewer) * RADIUS})
		total_draws += int(inv["draws"])
		total_inst += int(inv["instances"])
		for n in inv["by_name"].keys():
			if not by_name.has(n):
				by_name[n] = {"draws": 0, "inst": 0}
			by_name[n]["draws"] = int(by_name[n]["draws"]) + int(inv["by_name"][n]["draws"])
			by_name[n]["inst"] = int(by_name[n]["inst"]) + int(inv["by_name"][n]["inst"])
		var leaks: int = _count_desc(node, "Tree") + _count_desc(node, "Bush") \
			+ _count_desc(node, "Flower") + _count_desc(node, "Mushroom") + _count_desc(node, "Ore")
		_check("F%d far chunk %d: %d batch nodes, %d draws, %d instances, no per-prop nodes"
			% [picks.find(k), k, int(inv["nodes"]), int(inv["draws"]), int(inv["instances"])], leaks == 0)
		_check("F%db far chunk draws <= 8" % picks.find(k), int(inv["draws"]) <= 8 and int(inv["nodes"]) <= 8)

	var n: int = maxi(1, picks.size())
	print("[far] per far chunk (avg over %d): %.1f draws, %.1f instances, %.1f nodes, build %.2f ms"
		% [picks.size(), float(total_draws) / n, float(total_inst) / n,
			float(_nodes_total(per_chunk)) / n, float(derive_us) / 1000.0 / n])
	print("[far] ring extrapolation: %d far chunks -> %d draws, %d instances"
		% [far_keys.size(), int(round(float(total_draws) / n * far_keys.size())),
			int(round(float(total_inst) / n * far_keys.size()))])
	var names: Array = by_name.keys()
	names.sort()
	for nm in names:
		var share: float = 100.0 * float(by_name[nm]["inst"]) / maxf(1.0, float(total_inst))
		print("[far]   %-12s %6.1f draws/chunk  %8.1f instances/chunk  (%4.1f%% of instances, %d of %d chunks)"
			% [nm, float(by_name[nm]["draws"]) / n, float(by_name[nm]["inst"]) / n, share,
				_names_in(per_chunk, nm), picks.size()])

	# ---- The near chunk for contrast -------------------------------------
	var nk: int = near_keys[0]
	layer._build_chunk(nk, viewer)
	var ninv: Dictionary = _inventory(layer._built.get(nk))
	print("[near] one near chunk: %d draws, %d instances, %d nodes" \
		% [int(ninv["draws"]), int(ninv["instances"]), int(ninv["nodes"])])

	# ---- Warm derive cost (the number the budget is spent against) --------
	var warm_us: int = 0
	for k in picks:
		var t: int = Time.get_ticks_usec()
		layer.derive_fresh(k)
		warm_us += Time.get_ticks_usec() - t
	print("[far] warm derive %.2f ms/chunk (cold build incl. derive %.2f ms/chunk)"
		% [float(warm_us) / 1000.0 / n, float(derive_us) / 1000.0 / n])

	print("[probe_prop_far_batch] %s (%d fails)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(0 if _fails == 0 else 1)


## What one built chunk actually submits: draw calls (surface count, the one
## number a batching change moves), instances, and the nodes behind them.
func _inventory(node: Node) -> Dictionary:
	var inv: Dictionary = {"draws": 0, "instances": 0, "nodes": 0, "by_name": {}}
	if node == null:
		return inv
	for ch in node.get_children():
		inv["nodes"] = int(inv["nodes"]) + 1
		var mm = ch.get("multimesh") if ch is MultiMeshInstance3D else null
		var mesh = ch.get("mesh") if ch is MeshInstance3D else null
		if mm != null:
			var d: int = mm.mesh.get_surface_count() if mm.mesh != null else 0
			inv["draws"] = int(inv["draws"]) + d
			inv["instances"] = int(inv["instances"]) + int(mm.instance_count)
			(inv["by_name"] as Dictionary)[str(ch.name)] = {"draws": d, "inst": int(mm.instance_count)}
		elif mesh != null:
			var d2: int = mesh.get_surface_count()
			inv["draws"] = int(inv["draws"]) + d2
			inv["instances"] = int(inv["instances"]) + 1
			(inv["by_name"] as Dictionary)[str(ch.name)] = {"draws": d2, "inst": 1}
		# Deep beds are whole nodes (grove + stalks); count what they carry.
		var sub: Dictionary = _inventory(ch)
		inv["draws"] = int(inv["draws"]) + int(sub["draws"])
		inv["instances"] = int(inv["instances"]) + int(sub["instances"])
		inv["nodes"] = int(inv["nodes"]) + int(sub["nodes"])
		for sn in (sub["by_name"] as Dictionary).keys():
			if not (inv["by_name"] as Dictionary).has(sn):
				(inv["by_name"] as Dictionary)[sn] = {"draws": 0, "inst": 0}
			(inv["by_name"] as Dictionary)[sn]["draws"] = int((inv["by_name"] as Dictionary)[sn]["draws"]) + int(sub["by_name"][sn]["draws"])
			(inv["by_name"] as Dictionary)[sn]["inst"] = int((inv["by_name"] as Dictionary)[sn]["inst"]) + int(sub["by_name"][sn]["inst"])
	return inv


func _nodes_total(rows: Array) -> int:
	var t: int = 0
	for r in rows:
		t += int(r["nodes"])
	return t


func _names_in(rows: Array, nm: String) -> int:
	var c: int = 0
	for r in rows:
		if int(r["draws"]) > 0 and nm != "":
			c += 1
	return c


func _count_desc(node: Node, prefix: String) -> int:
	var c: int = 0
	if node == null:
		return 0
	for ch in node.get_children():
		if str(ch.name).begins_with(prefix):
			c += 1
		c += _count_desc(ch, prefix)
	return c


func _check(label: String, cond: bool) -> void:
	if cond:
		print("  [OK] " + label)
	else:
		print("  [FAIL] " + label)
		_fails += 1
