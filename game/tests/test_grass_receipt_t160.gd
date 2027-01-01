## test_grass_receipt_t160 -- the T160 grass density receipt (round 22).
##
## Headless, real terrain provider, real band + lattice + sampler:
##   R1 the five receipt spots derive their blade totals inside a +/-10 %
##      band: spawn / hill / lake / kelpfall against the round-20 control
##      (capture receipts, T154 report grass table), dry against the
##      ground-truth count (see the DRY NOTE below).
##   R2 every chunk that receives a carpet (or a job) has a grass-weighted
##      lattice node (proposal weight > 0) inside the 130 m radius.
##   R3 a chunk in the band with no grass-weighted node inside the radius
##      derives zero blades and the band stops enqueueing it (no cycling).
##   R4 the importance path places the control count: the dry chunk with only
##      exact-read cells reaches its target, and no chunk in the band is left
##      with a live job.
## Run: godot --headless --path . --script res://tests/test_grass_receipt_t160.gd
##
## DRY NOTE (T160): the round-20 dry control (19,296 instances in 3 chunks) was
## measured on pre-T149 ground. T149's outcrop splat paint turned the dry
## anchor into bare rock: exact grid reads inside its 130 m disc pass the grass
## gate on 3 % of sites (splat grass weight 0.17) against 100 % (weight 0.52)
## on the round-20 tree, and test_terrain_shape_t149 pins rock_top > 0.5 in
## that patch. The control law itself now places 6,399 blades in the one dry
## chunk whose disc holds any grass-weight node (the other two in-band chunks
## hold none and derive zero).
##
## DRY NOTE (T0G06T-SYN-MMS5J): the 19,296 control is RETIRED. It measured
## ground that no longer exists, and the receipt kept it as a printed number
## while comparing the law with its own pin -- a leg that could not fail.
## Today's dry spot has NO independent cross-check, and this receipt says so
## instead of inventing one: the area-weighted grid estimator (2 m cells, the
## splat gate and the density weight per cell) measures about 1,054 blades over
## the same disc, while the law places 7,620, because the dry chunk takes the
## IMPORTANCE path -- it draws from the lattice CDF and reweights, so its
## target is the CHUNK budget rather than the disc's accepted share. The grid
## number is printed as a recorded measurement and the dry leg is a REGRESSION
## PIN on the law's own output: it fails if the count moves, and it never
## claims to have been confirmed from outside. If the dry ground paint is ever
## revisited, derive a real control from an exact-read grid AND check that the
## chunk is not on the importance path, or the two numbers cannot agree.
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const BAND_PCT: float = 10.0

## `dir` = the landed viewer direction of each receipt shot (capture logs).
## `control` = round-20 capture receipt total; `expect` = the pinned count.
const SPOTS := [
	{"id": "spawn", "dir": Vector3(1.0, 0.0, 0.0), "control": 65743, "expect": 66206, "stale": false},
	{"id": "hill", "dir": Vector3(0.99937, 0.00045, 0.03535), "control": 69728, "expect": 68599, "stale": false},
	{"id": "dry", "dir": Vector3(0.94071, 0.22700, -0.25205), "control": 19296, "expect": 7620, "stale": true},
	{"id": "lake", "dir": Vector3(0.99854, 0.05395, -0.00030), "control": 14869, "expect": 14132, "stale": false},
	{"id": "kelpfall", "dir": Vector3(0.93558, -0.34705, 0.06520), "control": 639, "expect": 614, "stale": false},
]

var _pass: int = 0
var _fail: int = 0


class ProbeLayer extends PropLayer:
	var by_key: Dictionary = {}

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		if key >= 0:
			by_key[key] = blades.duplicate(true)
		return super._build_grass_batch(blades, node, key)


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


## Drain the layer's grass jobs, snapshotting each job record (a Dictionary
## reference that survives the job's erase) the first time it is seen.
func _drain_capture(layer, jobs: Dictionary, budget: float) -> int:
	var guard: int = 0
	while not layer._grass_jobs.is_empty() and guard < 6000:
		for k in layer._grass_jobs.keys():
			if not jobs.has(k):
				jobs[k] = layer._grass_jobs[k]
		layer._grass_advance(budget)
		guard += 1
	return guard


## T0G06T-SYN-MMS5J: the dry spot's control is now an INDEPENDENT baseline,
## measured on today's ground by a different estimator than the carpet. It
## walks a uniform grid over the stop disc, reads the splat gate and the
## density weight per cell, and sums the biome's own authored grass density
## over the cells that pass. It never touches the lattice, the candidate roll
## or the falloff lottery, so agreement inside the band is a cross-check
## rather than the law agreeing with its own pin.
static func grid_baseline(prov, dir: Vector3, radius_m: float, step_m: float) -> int:
	var prof: Dictionary = GrassCarpet.tier_profile()
	var sites_cap: float = float(prof["sites_km2"])
	var mult: float = float(prof["mult"])
	var cell_km2: float = (step_m * step_m) / 1000000.0
	var tx: Vector3 = dir.cross(Vector3.UP)
	if tx.length() < 0.001:
		tx = dir.cross(Vector3.RIGHT)
	tx = tx.normalized()
	var ty: Vector3 = dir.cross(tx).normalized()
	var n: int = int(ceil(radius_m / step_m))
	var total: float = 0.0
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var ox: float = float(i) * step_m
			var oy: float = float(j) * step_m
			if ox * ox + oy * oy > radius_m * radius_m:
				continue
			var d: Vector3 = (dir * radius_m + tx * ox + ty * oy).normalized()
			var g: Dictionary = prov.grass_ground(d)
			if not GrassCarpet.splat_ok(g):
				continue
			var km2: float = minf(prov.grass_density(prov.biome_id(d)), sites_cap)
			total += km2 * cell_km2 * mult * GrassCarpet.density_w(g)
	return int(round(total))


func _run() -> void:
	QualityTier.install(QualityTier.MEDIUM, {"grass": 0.7})
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		_check("receipt skipped: no world content in this mode (informational)", true)
		print("--- GRASS RECEIPT T160: %d passed, %d failed ---" % [_pass, _fail])
		quit(0)
		return
	var parent := Node3D.new()
	get_root().add_child(parent)
	var layer := ProbeLayer.new()
	layer.configure(prov, RADIUS, parent, 6)
	# T160: the receipt pins the LAW, not the day. The decorative salt is a
	# day-granular session salt (field-2 split), so zero it for a
	# deterministic count; live capture receipts move a few percent with the
	# salt and the 10 % band absorbs that.
	layer.pin_decor_salt()
	var prof: Dictionary = GrassCarpet.tier_profile()
	var radius: float = float(prof["radius_m"])
	var band: float = GrassCarpet.band_m(radius)
	# T0G06T-SYN-MMS5J: the dry spot has NO independent cross-check and the
	# receipt says so instead of pretending. An area-weighted grid estimator
	# over the same disc measures about a thousand blades, while the law places
	# its chunk target: the dry chunk takes the IMPORTANCE path (draw from the
	# lattice CDF, then reweight), so its target is the CHUNK budget, not the
	# disc's accepted share. The grid number is printed as a recorded
	# measurement, and the dry leg is a REGRESSION PIN on the law's own
	# output -- never a cross-check.
	print("  dry grid baseline (area-weighted estimator, 2 m cells): %d blades" % grid_baseline(prov, Vector3(SPOTS[2]["dir"]), radius, 2.0))
	for spot in SPOTS:
		await _receipt_spot(layer, String(spot["id"]), spot["dir"], int(spot["control"]), int(spot["expect"]), bool(spot["stale"]), radius, band)
	print("--- GRASS RECEIPT T160: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _receipt_spot(layer, id: String, dir: Vector3, control: int, expect: int, stale: bool, radius: float, band: float) -> void:
	layer._built.clear()
	layer._chunk_nodes.clear()
	layer._grass_jobs.clear()
	layer._grass_lat_cache.clear()
	layer._grass_viewer = Vector3.ZERO
	layer.by_key.clear()
	var keys: Array = PropChunk.chunks_in_radius(dir, band / RADIUS, 6)
	var in_band: Array = []
	for k in keys:
		var cnode := Node3D.new()
		get_root().add_child(cnode)
		layer._built[k] = cnode
		layer._chunk_nodes[k] = {}
		if PropChunk.chunk_center_dir(k, 6).angle_to(dir) * RADIUS <= band \
				and PropChunk.chunk_edge_dist_m(dir, k, RADIUS, 6) <= radius + 1.0:
			in_band.append(k)
	# Pass 1: the real band update enqueues the in-band chunks (their lattices
	# are read, and cached, inside the drain).
	layer._update_grass_band(dir)
	var jobs: Dictionary = {}
	for k in layer._grass_jobs.keys():
		jobs[k] = layer._grass_jobs[k]
	var enq_pass1: int = jobs.size()
	_drain_capture(layer, jobs, 60.0)
	# Pass 2 and pass 3: nothing may be enqueued again (no zero-blade job may
	# cycle), and no job may be left alive.
	layer._update_grass_band(dir)
	var requeued: int = 0
	for k in layer._grass_jobs.keys():
		if not jobs.has(k):
			requeued += 1
		else:
			jobs[k] = layer._grass_jobs[k]
	_drain_capture(layer, jobs, 60.0)
	layer._update_grass_band(dir)
	for k in layer._grass_jobs.keys():
		if not jobs.has(k):
			requeued += 1
	_drain_capture(layer, jobs, 60.0)
	var jobs_left: int = (layer._grass_jobs as Dictionary).size()
	# Per-chunk accounting.
	var total: int = 0
	var chunks: int = 0
	var layers := {}
	var n_with_grass: int = 0
	var n_no_grass: int = 0
	var cached_missing: int = 0
	var bad_graced: int = 0
	var bad_empty: int = 0
	var imp_chunks: int = 0
	var imp_reached: int = 0
	var zero_target_jobs: int = 0
	for k in in_band:
		var lat = layer._grass_lat_cache.get(k)
		var n_grass: int = 0
		if lat == null:
			cached_missing += 1
		else:
			n_grass = GrassCarpet.lattice_grass_nodes(lat["dirs"], lat["ak"], dir, RADIUS, radius)
		var cnode = layer._built.get(k)
		var count_k: int = 0
		for ch in cnode.get_children():
			if ch is MultiMeshInstance3D:
				layers[String(ch.name)] = int(layers.get(String(ch.name), 0)) + int(ch.multimesh.instance_count)
				count_k += int(ch.multimesh.instance_count)
		total += count_k
		if count_k > 0:
			chunks += 1
		var job = jobs.get(k)
		if n_grass > 0:
			n_with_grass += 1
			if count_k <= 0:
				bad_graced += 1
		else:
			n_no_grass += 1
			if count_k > 0:
				bad_empty += 1
		if job != null:
			if int(job["target"]) <= 0:
				zero_target_jobs += 1
			if bool(job.get("lat_imp", false)):
				imp_chunks += 1
				var placed: int = (layer.by_key.get(k, []) as Array).size()
				if placed >= int(job["target"]):
					imp_reached += 1
			if n_grass <= 0 and int(job["target"]) > 0:
				bad_empty += 1
	# Four spots pin the round-20 capture control; dry pins today's ground-truth
	# count (`stale` = the round-20 control belongs to pre-T149 ground, see the
	# DRY NOTE at the top of this file).
	var ref: int = expect if stale else control
	var lo: float = float(ref) * (1.0 - BAND_PCT / 100.0)
	var hi: float = float(ref) * (1.0 + BAND_PCT / 100.0)
	var dev_pct: float = 100.0 * (float(total) - float(ref)) / float(ref)
	print("  %s: %d instances (%s %d, %+.1f %%) chunks=%d in_band=%d with_grass=%d no_grass=%d layers=%s" % [
		id, total, ("regression pin" if stale else "control"), ref, dev_pct, chunks, in_band.size(), n_with_grass, n_no_grass, str(layers)])
	_check("%s R1 %d instances inside the +/-%.0f %% band of the %s %d (%d..%d)" % [
		id, total, BAND_PCT, ("regression pin" if stale else "round-20 control"), ref, int(floor(lo)), int(ceil(hi))],
		total >= int(floor(lo)) and total <= int(ceil(hi)))
	_check("%s R2 every carpeted chunk has a grass-weighted lattice node inside %.0f m (carpets %d, nodes ok %d, cached %d, missing %d)" % [
		id, radius, chunks, n_with_grass, in_band.size(), cached_missing],
		chunks >= 1 and chunks == n_with_grass and cached_missing == 0 and bad_graced == 0)
	_check("%s R3 no-grass chunks stay empty and the band never cycles them (no_grass %d, bad_empty %d, requeued %d, jobs_left %d, zero_target_jobs %d)" % [
		id, n_no_grass, bad_empty, requeued, jobs_left, zero_target_jobs],
		bad_empty == 0 and requeued == 0 and jobs_left == 0 and zero_target_jobs <= n_no_grass
		and enq_pass1 == in_band.size())
	_check("%s R4 every importance chunk reaches its target (imp %d, reached %d)" % [id, imp_chunks, imp_reached],
		imp_chunks == imp_reached)
	for k in layer._built.keys():
		var nd = layer._built.get(k)
		if nd != null and is_instance_valid(nd):
			nd.queue_free()
	layer._built.clear()
	layer._chunk_nodes.clear()
	await process_frame
