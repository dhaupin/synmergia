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
		var d: float = PropChunk.chunk_edge_dist_m(viewer, k, RADIUS, 6)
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

	# B7: THE SINGLE-DETAIL PLACEABLE PATH (issue #341): the 23 per-instance
	# builders have a live caller through place_detail + detail_record. Every
	# detail kind builds exactly one wrapped node, and bad specs are refused.
	var kinds: Array = [PropLayer.KIND_FLOWER, PropLayer.KIND_MUSHROOM, PropLayer.KIND_MYCELIUM,
		PropLayer.KIND_SHELL, PropLayer.KIND_WRACK, PropLayer.KIND_CATTAIL, PropLayer.KIND_BUSH,
		PropLayer.KIND_ORE, PropLayer.KIND_CACTUS, PropLayer.KIND_FERN, PropLayer.KIND_LOG,
		PropLayer.KIND_REED, PropLayer.KIND_STUMP, PropLayer.KIND_BERRY, PropLayer.KIND_TALLGRASS,
		PropLayer.KIND_PANSCRUB, PropLayer.KIND_LICHEN, PropLayer.KIND_MARISCO,
		PropLayer.KIND_WILDFLOWER, PropLayer.KIND_DRYGRASS, PropLayer.KIND_BROADLEAF,
		PropLayer.KIND_PINESAPLING]
	var place_root := Node3D.new()
	get_root().add_child(place_root)
	var built_ok: int = 0
	var built_bad: Array = []
	for kd2 in kinds:
		var placed: Node3D = layer.place_detail({"kind": int(kd2), "dir": TerrainGen.SPAWN_CENTER, "h": 5.0}, place_root)
		if placed != null and _drawn_count(placed) > 0:
			built_ok += 1
		else:
			built_bad.append(int(kd2))
	_check("B7a place_detail builds one node for every kind (%d/%d, bad=%s)" % [built_ok, kinds.size(), str(built_bad)],
		built_ok == kinds.size() and built_bad.is_empty())
	_check("B7b place_detail places into the caller's parent (%d nodes)" % place_root.get_child_count(),
		place_root.get_child_count() == kinds.size())
	_check("B7c place_detail refuses a bad spec (kind -1 / zero dir)",
		layer.place_detail({"kind": -1, "dir": TerrainGen.SPAWN_CENTER}, place_root) == null
		and layer.place_detail({"kind": PropLayer.KIND_FLOWER, "dir": Vector3.ZERO}, place_root) == null)
	var rec_auto: Dictionary = PropLayer.detail_record(PropLayer.KIND_LICHEN, TerrainGen.SPAWN_CENTER, 5.0)
	var rec_over: Dictionary = PropLayer.detail_record(PropLayer.KIND_LICHEN, TerrainGen.SPAWN_CENTER, 5.0, {"r_l": 1.0})
	_check("B7d detail_record fills defaults and honours overrides",
		rec_auto.get("family", -1) == PropLayer.FAMILY_DETAIL and float(rec_auto.get("r_l", 0.0)) > 0.0
		and absf(float(rec_over.get("r_l", 0.0)) - 1.0) < 0.0001)

	# B8: BOULDERS BATCH (issue #341): a chunk with boulders emits MultiMesh
	# bodies/moss/collars, one climbable body per boulder, and no loose mesh.
	var b_key: int = _pick_boulder_key(layer, near_keys + far_keys)
	if b_key == -1:
		_check("B8 a boulder chunk exists in the ring", false)
	else:
		var bdata: Dictionary = layer.derive_fresh(b_key)
		var want_b: int = 0
		for rec in bdata.get("instances", []):
			if int(rec.get("family", -1)) == PropLayer.FAMILY_BOULDER:
				want_b += 1
		layer._unload_chunk(b_key)
		layer._build_chunk(b_key, viewer)
		var bnode = layer._built.get(b_key)
		var batched_b: int = 0
		var batch_n: int = 0
		var wired_n: int = 0
		var loose_b: int = 0
		if bnode != null:
			for ch in bnode.get_children():
				if ch is MultiMeshInstance3D and String(ch.name) == "Boulders" and ch.multimesh != null:
					batched_b += int(ch.multimesh.instance_count)
					batch_n += 1
				elif String(ch.name) == "BoulderBody":
					var pb = ch.get_node_or_null("PropBody")
					if pb != null and pb.is_in_group("climbable"):
						wired_n += 1
				elif ch is MeshInstance3D and String(ch.name).begins_with("Boulder"):
					loose_b += 1
		_check("B8a boulders batch into MultiMeshes (%d instances across %d batches, want %d)" % [batched_b, batch_n, want_b],
			want_b > 0 and batched_b == want_b and batch_n >= 1)
		_check("B8b every boulder keeps a climbable body (%d of %d)" % [wired_n, want_b],
			want_b > 0 and wired_n == want_b)
		_check("B8c no loose per-boulder visual mesh survives (%d leaks)" % loose_b, loose_b == 0)
		# B8d: THE BOULDER'S OWN RADIUS -- `_rock_mesh` is the UNIT lumpy sphere,
		# so every climbable body must be scaled by its spec radius (was 1.0 m
		# for every boulder, with rim collars floating at the spec rim).
		var want_radii: Array = []
		for rec in bdata.get("instances", []):
			if int(rec.get("family", -1)) == PropLayer.FAMILY_BOULDER:
				want_radii.append(snappedf(float(rec.get("radius", 0.0)), 0.01))
		want_radii.sort()
		var got_radii: Array = []
		if bnode != null:
			for ch in bnode.get_children():
				if String(ch.name) == "BoulderBody" and ch is Node3D:
					got_radii.append(snappedf((ch as Node3D).basis.get_scale().x, 0.01))
		got_radii.sort()
		_check("B8d every boulder body is scaled to its spec radius (%s of %s)" % [str(got_radii.slice(0, 3)), str(want_radii.slice(0, 3))],
			not want_radii.is_empty() and got_radii == want_radii and float(got_radii[0]) >= 3.0)
		layer._unload_chunk(b_key)

	# B9: THE LIVE CALLER: the world's biome-landmark wave dresses each
	# landmark through place_detail (the per-instance builders' game caller).
	var world_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	var landmark_src: String = _region(world_src, "func _dress_biome_landmarks(", "\nfunc ")
	_check("B9 the globe dresses biome landmarks through PropLayer.place_detail",
		world_src.contains("_dress_biome_landmarks()") and landmark_src.contains("place_detail(")
		and landmark_src.contains("detail_record("))

	# B10: TELEPORT REQUEUE: a recentre rebuilds the build queue around the new
	# viewer instead of grinding through cells around the old centre first (a
	# teleport used to wait out the whole stale queue before the chunk under
	# the player's feet was built).
	var ang_load: float = layer._load_radius / RADIUS
	layer.update(Vector3(1, 0, 0) * RADIUS)
	var old_n: int = layer._build_queue.size()
	var old_front: int = int(layer._build_queue[0]) if old_n > 0 else -1
	layer.update(Vector3(-1, 0, 0) * RADIUS)
	var fresh_set: Dictionary = {}
	for wk in PropChunk.chunks_in_radius(Vector3(-1, 0, 0), ang_load, 6):
		fresh_set[int(wk)] = true
	var stale_q: int = 0
	for qk in layer._build_queue:
		if not fresh_set.has(int(qk)):
			stale_q += 1
	_check("B10 a teleport rebuilds the prop build queue on the new viewer (was %d, now %d, stale %d)"
		% [old_n, layer._build_queue.size(), stale_q],
		old_n > 0 and not layer._build_queue.has(old_front)
		and layer._build_queue.size() > 0 and stale_q == 0)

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


## Drawn parts under a placed detail node (itself or any child).
func _drawn_count(n: Node) -> int:
	var c: int = 1 if n is GeometryInstance3D else 0
	for ch in n.get_children():
		c += _drawn_count(ch)
	return c


## The first chunk in `keys` whose derived records hold a boulder. Boulders
## are bucketed per face (2-3 per face), so bucket every face first: the
## spawn's own ring may hold none.
func _pick_boulder_key(layer, keys: Array) -> int:
	for face in range(6):
		layer._bucket_face_content(face)
	for k in keys:
		if layer._boulders_by_chunk.has(k):
			return k
	if not layer._boulders_by_chunk.is_empty():
		return int(layer._boulders_by_chunk.keys()[0])
	return -1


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
