## test_prop_batch -- the DETAIL family rides batches, not one node per site.
##
## The batch law (AGENTS.md, "the ground seat contract"): density of an
## unbatched family is bounded by DRAW CALLS, not triangles. Grass, tufts,
## stones, rocks and trees were already batched (or collider-bearing near
## nodes); the near detail family (flower, mushroom, mycelium, shell, wrack,
## cattail, bush, ore, cactus, fern) was still one Node3D / MeshInstance3D per
## site -- and a flower was 2 draws, a fern 5-7. This gate pins the new split:
##   B1  near chunk: every detail record lands in a MultiMesh batch; no
##       per-site detail node (old "Flower5" / "Bush3" style child) remains;
##   B2  the batch instance counts equal the derived records (flowers 2 parts,
##       ferns sum(fronds), cactus sum(arms), single-part kinds 1:1);
##   B3  near trees stay NODE-based (they carry trunk colliders);
##   B4  the detail seat law rides ground_lift (toggle moves the radial by the
##       lift, and the batch functions all seat through detail_seat_radial);
##   B5  far chunk: every big detail kind (bush/ore/cactus) is ONE FarDetail
##       MultiMesh per kind with the derived count, and no per-site nodes;
##   B6  the same chunk rebuilt near drops FarDetail and carries the near
##       detail batch instead (the promotion split).
## Run: godot --headless --path game --script res://tests/test_prop_batch.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const LIFT: float = 0.52

const DETAIL_PREFIXES: Array = ["Flower", "Mushroom", "Mycelium", "Shell", "Wrack",
	"Cattail", "Bush", "Ore", "Cactus", "Fern", "Log", "Reed", "Stump"]

var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  [OK] " + label)
	else:
		_fails += 1
		print("  [FAIL] " + label)


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(Provider.new(), RADIUS, parent, 6)
	layer.ground_lift = LIFT
	var viewer: Vector3 = TerrainGen.SPAWN_CENTER
	var ring: Array = PropChunk.chunks_in_radius(viewer, layer._load_radius / RADIUS, 6)
	var near_keys: Array = []
	var far_keys: Array = []
	for k in ring:
		var d: float = PropChunk.chunk_center_dir(k, 6).angle_to(viewer) * RADIUS
		if d <= PropLayer.NEAR_RADIUS_M:
			near_keys.append(k)
		else:
			far_keys.append(k)
	_check("N0 the ring has near and far chunks (%d near, %d far)" % [near_keys.size(), far_keys.size()],
		near_keys.size() > 0 and far_keys.size() > 0)

	# B1/B2/B3: near chunks -- detail family batched, trees node-based.
	var near_chunks: int = 0
	var near_details: int = 0
	var near_batches: int = 0
	var near_node_leaks: int = 0
	var count_mismatch: int = 0
	var tree_nodes: int = 0
	var tree_bad: int = 0
	for k in near_keys:
		layer._unload_chunk(k)
		layer._build_chunk(k, viewer)
		var node = layer._built.get(k)
		if node == null or not bool(layer._near_flags.get(k, false)):
			continue
		near_chunks += 1
		var data: Dictionary = layer.derive_fresh(k)
		var want: Dictionary = _expected_parts(data)
		var got: Dictionary = {}
		for ch in node.get_children():
			var nm: String = String(ch.name)
			if nm.begins_with("Tree"):
				if ch is Node3D and not (ch is MultiMeshInstance3D):
					tree_nodes += 1
				else:
					tree_bad += 1
				continue
			if _detail_prefix(nm) == "":
				continue
			if ch is MultiMeshInstance3D:
				var mm = ch.multimesh
				got[nm] = int(mm.instance_count) if mm != null else 0
				near_batches += 1
				near_details += got[nm]
			else:
				# An old per-site detail node (Flower5, Bush3, Fern7 ...).
				near_node_leaks += 1
		for part in want.keys():
			if int(got.get(part, 0)) != int(want[part]):
				count_mismatch += 1
				print("    mismatch key=%d %s want=%d got=%d" % [k, part, int(want[part]), int(got.get(part, 0))])
		for part in got.keys():
			if not want.has(part):
				count_mismatch += 1
				print("    unexpected batch key=%d %s got=%d" % [k, part, int(got[part])])
	_check("B1 near chunks read (%d built) and carry detail batches (%d batch nodes, %d instances)"
		% [near_chunks, near_batches, near_details], near_chunks > 0 and near_batches > 0 and near_details > 0)
	_check("B1b no per-site detail node survives in a near chunk (%d leaks)" % near_node_leaks,
		near_node_leaks == 0)
	_check("B2 near batch instance counts equal the derived records (%d mismatches)" % count_mismatch,
		count_mismatch == 0)
	_check("B3 near trees stay node-based with colliders (%d nodes, %d batched)" % [tree_nodes, tree_bad],
		tree_nodes > 0 and tree_bad == 0)

	# B4: the seat law rides ground_lift, and the batch builders use it.
	var base_seat: float = layer.detail_seat_radial(10.0, 0.5)
	var base_plain: float = layer.detail_seat_radial(10.0)
	layer.ground_lift = LIFT + 0.52
	var lifted_seat: float = layer.detail_seat_radial(10.0, 0.5)
	layer.ground_lift = LIFT
	_check("B4a detail_seat_radial = radius + ground_lift + h + offset",
		absf(base_plain - (RADIUS + LIFT + 10.0)) < 0.0001
		and absf(base_seat - (RADIUS + LIFT + 10.0 + 0.5)) < 0.0001)
	_check("B4b negative control: lifting ground_lift moves the detail seat by exactly the lift",
		absf((lifted_seat - base_seat) - 0.52) < 0.0001)
	var src: String = FileAccess.get_file_as_string("res://core/world/prop_layer.gd")
	var batch_src: String = _region(src, "func _build_detail_batch(", "## Detail prop build:")
	var raw_seat: bool = batch_src.contains("radius_m + ground_lift")
	_check("B4c the batch builders seat through detail_seat_radial (no raw radius_m + ground_lift)",
		batch_src.contains("detail_seat_radial(") and batch_src.contains("_build_detail_batch(details") and not raw_seat)

	# B5: far chunk -- big detail kinds as one FarDetail MultiMesh per kind.
	var far_key: int = _pick_far_detail_key(layer, far_keys)
	if far_key == -1:
		_check("B5 a far chunk with big detail kinds exists", false)
		_check("B6 the same chunk rebuilt near carries the near batch", false)
	else:
		var fdata: Dictionary = layer.derive_fresh(far_key)
		var big: Dictionary = {}
		for rec in fdata.get("instances", []):
			if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
				continue
			var kd: int = int(rec.get("kind", -1))
			if kd == PropLayer.KIND_BUSH or kd == PropLayer.KIND_ORE or kd == PropLayer.KIND_CACTUS:
				big[kd] = int(big.get(kd, 0)) + 1
		layer._unload_chunk(far_key)
		layer._build_chunk(far_key, viewer)
		var fnode = layer._built.get(far_key)
		_check("B5a far chunk is flagged far", fnode != null and not bool(layer._near_flags.get(far_key, true)))
		var far_counts: Dictionary = {}
		var far_leaks: int = 0
		if fnode != null:
			for ch in fnode.get_children():
				var nm: String = String(ch.name)
				if nm.begins_with("FarDetail") and ch is MultiMeshInstance3D:
					far_counts[int(nm.substr(9))] = int(ch.multimesh.instance_count)
				elif _detail_prefix(nm) != "":
					far_leaks += 1
		var far_ok: bool = far_leaks == 0
		for kd in big.keys():
			if int(far_counts.get(int(kd), -1)) != int(big[kd]):
				far_ok = false
				print("    far kind %d want=%d got=%d" % [int(kd), int(big[kd]), int(far_counts.get(int(kd), -1))])
		_check("B5b far big detail kinds are one FarDetail batch per kind with the derived count (%s, %d leaks)"
			% [str(far_counts), far_leaks], far_ok and not big.is_empty())

		# B6: the same chunk promoted back to near swaps FarDetail for the near batch.
		# The viewer now stands at the chunk's own centre, so `near` is true.
		layer._unload_chunk(far_key)
		layer._build_chunk(far_key, PropChunk.chunk_center_dir(far_key, 6))
		var pnode = layer._built.get(far_key)
		var pnear: bool = bool(layer._near_flags.get(far_key, false))
		var still_far: bool = pnode != null and pnode.get_node_or_null("FarDetail7") != null
		var pbatches: int = 0
		if pnode != null:
			for ch in pnode.get_children():
				if ch is MultiMeshInstance3D and _detail_prefix(String(ch.name)) != "":
					pbatches += 1
		_check("B6 a promoted near chunk drops FarDetail and carries the near detail batch (%d batches)" % pbatches,
			pnear and not still_far and pbatches > 0)

	print("[test_prop_batch] %s (%d fails)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(0 if _fails == 0 else 1)


## The expected MultiMesh part -> instance count from a chunk's derived detail
## records (tufts live in data["tufts"], not the detail family).
func _expected_parts(data: Dictionary) -> Dictionary:
	var want: Dictionary = {}
	for rec in data.get("instances", []):
		if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
			continue
		match int(rec.get("kind", -1)):
			PropLayer.KIND_FLOWER:
				want["FlowerStem"] = int(want.get("FlowerStem", 0)) + 1
				want["Flower"] = int(want.get("Flower", 0)) + 1
			PropLayer.KIND_MUSHROOM:
				want["MushroomStem"] = int(want.get("MushroomStem", 0)) + 1
				want["Mushroom"] = int(want.get("Mushroom", 0)) + 1
			PropLayer.KIND_MYCELIUM:
				want["Mycelium"] = int(want.get("Mycelium", 0)) + 1
			PropLayer.KIND_SHELL:
				want["Shell"] = int(want.get("Shell", 0)) + 1
			PropLayer.KIND_WRACK:
				want["Wrack"] = int(want.get("Wrack", 0)) + 1
			PropLayer.KIND_CATTAIL:
				want["CattailStalk"] = int(want.get("CattailStalk", 0)) + 1
				want["Cattail"] = int(want.get("Cattail", 0)) + 1
			PropLayer.KIND_BUSH:
				want["Bush"] = int(want.get("Bush", 0)) + 1
			PropLayer.KIND_ORE:
				want["Ore"] = int(want.get("Ore", 0)) + 1
			PropLayer.KIND_CACTUS:
				want["Cactus"] = int(want.get("Cactus", 0)) + 1
				var arms: int = int(rec.get("arms", 0))
				if arms > 0:
					want["CactusArm"] = int(want.get("CactusArm", 0)) + arms
			PropLayer.KIND_FERN:
				want["Fern"] = int(want.get("Fern", 0)) + int(rec.get("fronds", 5))
			PropLayer.KIND_LOG:
				want["Log"] = int(want.get("Log", 0)) + 1
				want["LogMoss"] = int(want.get("LogMoss", 0)) + 1
			PropLayer.KIND_REED:
				var reed_n: int = int(rec.get("n", 3))
				want["Reed"] = int(want.get("Reed", 0)) + reed_n
				want["ReedHead"] = int(want.get("ReedHead", 0)) + reed_n
			PropLayer.KIND_STUMP:
				want["Stump"] = int(want.get("Stump", 0)) + 1
				want["StumpTop"] = int(want.get("StumpTop", 0)) + 1
	return want


## The detail-kind prefix of a chunk child name, or "" for a non-detail node.
func _detail_prefix(nm: String) -> String:
	for p in DETAIL_PREFIXES:
		if nm.begins_with(String(p)):
			return String(p)
	return ""


## The first far chunk whose derived detail family has a big kind for the far
## batch (bush/ore/cactus), scanning nearest-first.
func _pick_far_detail_key(layer, far_keys: Array) -> int:
	var sorted: Array = far_keys.duplicate()
	sorted.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, 6).dot(TerrainGen.SPAWN_CENTER) \
			> PropChunk.chunk_center_dir(b, 6).dot(TerrainGen.SPAWN_CENTER))
	for k in sorted:
		var data: Dictionary = layer.derive_fresh(k)
		for rec in data.get("instances", []):
			if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
				continue
			var kd: int = int(rec.get("kind", -1))
			if kd == PropLayer.KIND_BUSH or kd == PropLayer.KIND_ORE or kd == PropLayer.KIND_CACTUS:
				return k
	return -1


## The slice of a source file from `start` (inclusive) to `end_marker` (exclusive).
func _region(src: String, start: String, end_marker: String) -> String:
	var i: int = src.find(start)
	if i < 0:
		return ""
	var j: int = src.find(end_marker, i + start.length())
	if j < 0:
		return src.substr(i)
	return src.substr(i, j - i)
