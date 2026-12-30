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
##   B7  place_detail builds one node for all 22 detail kinds (issue #341);
##   B8  boulders batch and keep their spec radius; B9 the globe dresses
##       landmarks through place_detail; B10 teleport rebuilds the build queue;
##   B11 the rock field / boulders / collars ride the shared rock detail
##       shader (top-10 win 7: grain, bump, wet base line, moss top faces)
##       with the planet frame + sea radius bound on every read;
##   B12 tufts arrive in clumps and wildflowers in palette-cohesive drifts
##       (top-10 win 6) from the pure scatter law.
## Run: godot --headless --path game --script res://tests/test_prop_batch.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const LIFT: float = 0.52

const DETAIL_PREFIXES: Array = ["Flower", "Mushroom", "Mycelium", "Shell", "Wrack",
	"Cattail", "Bush", "Ore", "Cactus", "Fern", "Log", "Reed", "Stump",
	"Berry", "Berries", "TallGrass", "SeedHeads", "PanScrub", "PanCrystal",
	"Lichen", "Marisco", "Wildflower", "DryGrass", "Broadleaf", "PineSapling",
	"PineFrost"]


## A pinned-biome provider for the pure scatter-law legs (B12): every site is
## dry grassland at h = 12 m with a density that passes the detail gate.
class GrassBiome:
	var bi: int = 0
	func biome_id(_d: Vector3) -> int:
		return bi
	func detail_density(_b: int) -> float:
		return 20.0
	func ground_height(_d: Vector3) -> float:
		return 12.0
	func sea_level() -> float:
		return -10.0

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
	var src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var batch_src: String = _region(src, "func _build_detail_batch(layer,", "## Detail prop build:")
	var raw_seat: bool = batch_src.contains("radius_m + ground_lift")
	_check("B4c the batch builders seat through detail_seat_radial (no raw radius_m + ground_lift)",
		batch_src.contains("detail_seat_radial(") and batch_src.contains("_build_detail_batch(layer, details") and not raw_seat)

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
	# B7e (T097): the per-instance detail builders share cached materials: no
	# leaf under a placed detail may carry a material the layer did not put in
	# _mesh_registry (each builder used to mint a StandardMaterial3D per leaf,
	# and mycelium a CylinderMesh per patch).
	var cached_mats: Dictionary = {}
	for rk in layer._mesh_registry:
		if layer._mesh_registry[rk] is Material:
			cached_mats[(layer._mesh_registry[rk] as Material).get_instance_id()] = true
	var leaf_meshes: int = 0
	var minted_mats: int = 0
	for placed in place_root.get_children():
		var st_pl: Array = [placed]
		while not st_pl.is_empty():
			var pn: Node = st_pl.pop_back()
			for pc in pn.get_children():
				st_pl.append(pc)
			if pn is MeshInstance3D and (pn as MeshInstance3D).mesh != null:
				var pm: Material = (pn as MeshInstance3D).material_override
				if pm == null and (pn as MeshInstance3D).mesh.get_surface_count() > 0:
					pm = (pn as MeshInstance3D).mesh.surface_get_material(0)
				if pm != null:
					leaf_meshes += 1
					if not cached_mats.has(pm.get_instance_id()):
						minted_mats += 1
	_check("B7e every placed detail leaf rides a cached material (%d leaves, %d uncached)" % [leaf_meshes, minted_mats],
		leaf_meshes > 0 and minted_mats == 0)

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
	# B9b: T099 -- the static dress MultiMesh parts that share a mesh + material
	# merge into one batch per part after the leaf fold, in both dress callers
	# (globe_world._dress_biome_landmarks and detail_garnish.dress).
	var garnish_src: String = FileAccess.get_file_as_string("res://entities/detail_garnish.gd")
	_check("B9b the dress owners batch static MultiMesh parts after fold_leaves",
		landmark_src.contains("DressMerge.fold_leaves(dress_root)")
		and landmark_src.contains("DressMerge.batch_multimeshes(dress_root)")
		and garnish_src.contains("DressMerge.batch_multimeshes(hub_root)")
		and garnish_src.contains("DressMerge.batch_multimeshes(shore_root)"))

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

	# B11: THE ROCK DETAIL MATERIAL (top-10 win 7): the rock field, boulders,
	# their scree / collars and the single-boulder builder share one spatial
	# shader; the planet frame + sea surface radius are bound on every read.
	var rmat: Material = layer._rock_batch_material()
	var bmat_batch: Material = layer._boulder_batch_material()
	var bmat_one: Material = layer._boulder_material()
	var sh_path: String = ""
	if rmat is ShaderMaterial and (rmat as ShaderMaterial).shader != null:
		sh_path = (rmat as ShaderMaterial).shader.resource_path
	_check("B11a rock + boulder batch materials are the shared rock detail ShaderMaterial (%s)" % sh_path,
		rmat is ShaderMaterial and bmat_batch is ShaderMaterial and bmat_one is ShaderMaterial
		and sh_path.ends_with("rock_detail.gdshader")
		and (rmat as ShaderMaterial).shader == (bmat_batch as ShaderMaterial).shader
		and (rmat as ShaderMaterial).shader == (bmat_one as ShaderMaterial).shader
		and rmat != bmat_batch and rmat.get_meta("rock_detail", false) == true)
	_check("B11b the rock detail material is cached (same instance on a second read)",
		layer._rock_batch_material() == rmat and layer._boulder_batch_material() == bmat_batch
		and layer._boulder_material() == bmat_one)
	var sea_exp: float = RADIUS + LIFT + Provider.new().sea_level()
	var bound_ok: bool = rmat is ShaderMaterial
	if rmat is ShaderMaterial:
		var smr: ShaderMaterial = rmat
		bound_ok = absf(float(smr.get_shader_parameter("u_planet_radius")) - RADIUS) < 0.01 \
			and absf(float(smr.get_shader_parameter("u_sea_radius")) - sea_exp) < 0.01 \
			and (smr.get_shader_parameter("u_planet_center") as Vector3).length() < 0.0001 \
			and absf(float(smr.get_shader_parameter("u_moss_amount")) - 0.85) < 0.001
	_check("B11c the planet frame and sea radius (radius + lift + sea level) are bound on read (sea %.2f)" % sea_exp,
		bound_ok)
	layer.planet_center = Vector3(1.5, -2.0, 3.25)
	layer.ground_lift = LIFT + 1.0
	layer._rock_batch_material()
	var shifted_ok: bool = false
	if rmat is ShaderMaterial:
		var sm2: ShaderMaterial = rmat
		shifted_ok = (sm2.get_shader_parameter("u_planet_center") as Vector3) == Vector3(1.5, -2.0, 3.25) \
			and absf(float(sm2.get_shader_parameter("u_sea_radius")) - (sea_exp + 1.0)) < 0.01
	layer.planet_center = Vector3.ZERO
	layer.ground_lift = LIFT
	layer._rock_batch_material()
	_check("B11d a floating-origin shift and a lift change are picked up by the cached material", shifted_ok)
	var rock_holder := Node3D.new()
	get_root().add_child(rock_holder)
	layer._build_rock_batch([{"family": PropLayer.FAMILY_ROCK, "dir": TerrainGen.SPAWN_CENTER,
		"h": 5.0, "scale": 1.0, "yaw": 0.3}], rock_holder)
	var rocks_mmi: MultiMeshInstance3D = rock_holder.get_node_or_null("Rocks") as MultiMeshInstance3D
	_check("B11e the built rock field batch carries the rock detail material",
		rocks_mmi != null and rocks_mmi.material_override == rmat and rocks_mmi.material_override is ShaderMaterial)
	var sh_src: String = FileAccess.get_file_as_string("res://data/shaders/rock_detail.gdshader")
	_check("B11f the rock detail shader carries grain, bump, wet base line and moss uniforms and reads no TIME",
		sh_src.contains("float u_grain_scale") and sh_src.contains("float u_bump_strength")
		and sh_src.contains("float u_wet_band_m") and sh_src.contains("float u_sea_radius")
		and sh_src.contains("float u_moss_amount") and sh_src.contains("float u_moss_top")
		and sh_src.contains("ALBEDO = ") and not sh_src.contains("TIME"))
	var rsrc: String = _region(src, "func _rock_detail_material(", "## The boulder material (single builder)")
	_check("B11g the material builder keeps the StandardMaterial3D grain fallback when the shader is absent",
		rsrc.contains("ShaderMaterial.new()") and rsrc.contains("StandardMaterial3D.new()")
		and src.contains("ROCK_DETAIL_SHADER_PATH") and src.contains("func _rock_detail_shader("))

	# B12: NEAR-RING CLUSTERED TUFTS AND WILDFLOWER DRIFTS (top-10 win 6).
	var grass = GrassBiome.new()
	grass.bi = TerrainGen.BiomeId.GRASSLAND
	var clayer = PropLayer.new()
	var cparent := Node3D.new()
	get_root().add_child(cparent)
	clayer.configure(grass, RADIUS, cparent, 6)
	clayer.ground_lift = LIFT
	var ckey: int = PropChunk.make_key(0, 9, 9)
	var cout: Dictionary = {"instances": [], "tufts": []}
	clayer._derive_details(ckey, 260, cout, [])
	var cout2: Dictionary = {"instances": [], "tufts": []}
	clayer._derive_details(ckey, 260, cout2, [])
	_check("B12a the tuft/wildflower scatter law stays deterministic for one chunk key",
		var_to_str(cout) == var_to_str(cout2))
	var tuft_list: Array = cout["tufts"]
	var centres: Array = []
	var rims: Array = []
	for tf in tuft_list:
		if int(tf.get("clump_n", 0)) >= 2:
			centres.append(tf)
		elif int(tf.get("clump_n", -1)) == 0:
			rims.append(tf)
	var clump_ok: bool = centres.size() >= 5 and rims.size() >= centres.size() * 2
	var clump_log: Array = []
	var used_rims: Dictionary = {}
	for c in centres:
		var cdir: Vector3 = c["dir"]
		var want_rim: int = int(c["clump_n"]) - 1
		var found: int = 0
		var frames: Array = []
		for ri in range(rims.size()):
			if used_rims.has(ri):
				continue
			var rdir: Vector3 = rims[ri]["dir"]
			var dm: float = cdir.angle_to(rdir) * RADIUS
			if dm > 1.0:
				continue
			used_rims[ri] = true
			found += 1
			frames.append(dm)
			if dm < 0.30 or dm > 0.92 or float(rims[ri]["scale"]) > float(c["scale"]):
				clump_ok = false
				clump_log.append("reach %.2f rim %.2f centre %.2f" % [dm, float(rims[ri]["scale"]), float(c["scale"])])
		if found != want_rim or want_rim < 1 or want_rim > 3:
			clump_ok = false
			clump_log.append("clump rim count %d want %d" % [found, want_rim])
	_check("B12b every tuft site is a 2-4 member clump (centre + 1-3 shorter rim tufts 0.30-0.92 m out; %d centres, %d members, %d rims) %s"
		% [centres.size(), tuft_list.size(), rims.size(), str(clump_log.slice(0, 3))],
		clump_ok and tuft_list.size() > centres.size() * 2)
	# Tuft sites were trimmed so the instance count stays bounded: the tuft
	# share of the ladder draw is 18% (was 50%) in grassland.
	var rngk := RandomNumberGenerator.new()
	rngk.seed = 424242
	var tuft_draws: int = 0
	for _i in range(2000):
		if clayer._detail_kind(TerrainGen.BiomeId.GRASSLAND, rngk) == PropLayer.KIND_TUFT:
			tuft_draws += 1
	_check("B12c the grassland tuft site share is trimmed for the clumped law (%d of 2000, <= 22%%)" % tuft_draws,
		tuft_draws > 200 and tuft_draws <= 440)
	# Ladder wildflowers: a companion patch within 1.7 m sharing the palette stop.
	var wf_ladder: Array = []
	for rec in cout["instances"]:
		if int(rec.get("kind", -1)) == PropLayer.KIND_WILDFLOWER:
			wf_ladder.append(rec)
	var wf_pairs: int = 0
	for a in wf_ladder:
		for b in wf_ladder:
			if a == b:
				continue
			if int(a.get("pal", -1)) == int(b.get("pal", -2)) and (a["dir"] as Vector3).angle_to(b["dir"] as Vector3) * RADIUS < 1.7:
				wf_pairs += 1
				break
	_check("B12d ladder wildflower sites grow palette-cohesive companion patches (%d records, %d with a partner)" % [wf_ladder.size(), wf_pairs],
		wf_ladder.size() >= 8 and wf_pairs >= int(wf_ladder.size() * 0.6))
	# Drift pass: wildflower records cluster (a same-palette neighbour within
	# 2.4 m) and the field density was raised 8500 -> 11500 sites/km2.
	var dout: Dictionary = {"instances": [], "tufts": []}
	clayer._derive_flora_drift(ckey, dout, [])
	var wf_drift: Array = []
	for rec in dout["instances"]:
		if int(rec.get("kind", -1)) == PropLayer.KIND_WILDFLOWER:
			wf_drift.append(rec)
	var wf_near: int = 0
	for a in wf_drift:
		for b in wf_drift:
			if a == b:
				continue
			if int(a.get("pal", -1)) == int(b.get("pal", -2)) and (a["dir"] as Vector3).angle_to(b["dir"] as Vector3) * RADIUS < 2.4:
				wf_near += 1
				break
	var cluster_frac: float = float(wf_near) / float(maxi(wf_drift.size(), 1))
	_check("B12e wildflower drift records cluster into same-palette drifts (%d records, %.0f%% with a neighbour within 2.4 m, density %.0f/km2)"
		% [wf_drift.size(), cluster_frac * 100.0, PropLayer.WILDFLOWER_DRIFT_KM2],
		wf_drift.size() >= 20 and cluster_frac >= 0.75 and PropLayer.WILDFLOWER_DRIFT_KM2 >= 11000.0)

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
			PropLayer.KIND_BERRY:
				want["BerryBush"] = int(want.get("BerryBush", 0)) + 1
				want["Berries"] = int(want.get("Berries", 0)) + int(rec.get("berry_n", 6))
			PropLayer.KIND_TALLGRASS:
				want["TallGrass"] = int(want.get("TallGrass", 0)) + int(rec.get("n", 6))
				want["SeedHeads"] = int(want.get("SeedHeads", 0)) + int(rec.get("n", 6))
			PropLayer.KIND_PANSCRUB:
				want["PanScrub"] = int(want.get("PanScrub", 0)) + 1
				want["PanCrystal"] = int(want.get("PanCrystal", 0)) + int(rec.get("tip_n", 5))
			PropLayer.KIND_LICHEN:
				want["Lichen"] = int(want.get("Lichen", 0)) + int(rec.get("n", 5))
				want["LichenCrest"] = int(want.get("LichenCrest", 0)) + int(rec.get("n", 5))
			PropLayer.KIND_MARISCO:
				want["Marisco"] = int(want.get("Marisco", 0)) + int(rec.get("n", 5))
				want["MariscoHead"] = int(want.get("MariscoHead", 0)) + int(rec.get("n", 5))
			PropLayer.KIND_WILDFLOWER:
				want["WildflowerStem"] = int(want.get("WildflowerStem", 0)) + int(rec.get("bloom_n", 4))
				want["Wildflower"] = int(want.get("Wildflower", 0)) + int(rec.get("bloom_n", 4))
			PropLayer.KIND_DRYGRASS:
				want["DryGrass"] = int(want.get("DryGrass", 0)) + int(rec.get("n", 6))
				want["DryGrassPlume"] = int(want.get("DryGrassPlume", 0)) + int(rec.get("n", 6))
			PropLayer.KIND_BROADLEAF:
				want["BroadleafStem"] = int(want.get("BroadleafStem", 0)) + 1
				want["Broadleaf"] = int(want.get("Broadleaf", 0)) + int(rec.get("leaf_n", 7))
			PropLayer.KIND_PINESAPLING:
				want["PineSapling"] = int(want.get("PineSapling", 0)) + int(rec.get("tier_n", 5))
				want["PineFrost"] = int(want.get("PineFrost", 0)) + int(rec.get("tier_n", 5)) + 1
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
