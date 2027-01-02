## prop_stream.gd -- T109: the prop streaming engine extracted from
## prop_layer.gd (derive, cache, prefetch, async worker, build queue).
## State stays on PropLayer; every instance function takes `layer` as
## its first parameter and reads/writes the layer's own fields. PropLayer
## keeps a thin wrapper for every function, so callers are unchanged.
extends RefCounted

# Constants the moved code reads (owned by prop_layer.gd / prop_layout.gd).
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const SeedChain = preload("res://core/frame/kv/seed_chain.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const MarkovScript = preload("res://core/frame/srv/markov.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
const GenWorker = preload("res://core/world/gen_worker.gd")
const PropLayout = preload("res://core/world/prop_layout.gd")
const FAMILY_TREE: int = PropLayout.FAMILY_TREE
const FAMILY_ROCK: int = PropLayout.FAMILY_ROCK
const FAMILY_BOULDER: int = PropLayout.FAMILY_BOULDER
const FAMILY_DETAIL: int = PropLayout.FAMILY_DETAIL
const KIND_TUFT: int = PropLayout.KIND_TUFT
const KIND_FLOWER: int = PropLayout.KIND_FLOWER
const KIND_MUSHROOM: int = PropLayout.KIND_MUSHROOM
const KIND_MYCELIUM: int = PropLayout.KIND_MYCELIUM
const KIND_SHELL: int = PropLayout.KIND_SHELL
const KIND_WRACK: int = PropLayout.KIND_WRACK
const KIND_CATTAIL: int = PropLayout.KIND_CATTAIL
const KIND_BUSH: int = PropLayout.KIND_BUSH
const KIND_ORE: int = PropLayout.KIND_ORE
const KIND_CACTUS: int = PropLayout.KIND_CACTUS
const KIND_FERN: int = PropLayout.KIND_FERN
const KIND_LOG: int = PropLayout.KIND_LOG
const KIND_REED: int = PropLayout.KIND_REED
const KIND_STUMP: int = PropLayout.KIND_STUMP
const KIND_BERRY: int = PropLayout.KIND_BERRY
const KIND_TALLGRASS: int = PropLayout.KIND_TALLGRASS
const KIND_PANSCRUB: int = PropLayout.KIND_PANSCRUB
const KIND_LICHEN: int = PropLayout.KIND_LICHEN
const KIND_MARISCO: int = PropLayout.KIND_MARISCO
const KIND_WILDFLOWER: int = PropLayout.KIND_WILDFLOWER
const KIND_DRYGRASS: int = PropLayout.KIND_DRYGRASS
const KIND_BROADLEAF: int = PropLayout.KIND_BROADLEAF
const KIND_PINESAPLING: int = PropLayout.KIND_PINESAPLING
const DRIFT_SLICE_MS: int = 4
const PREFETCH_DRIFT_MS: int = 2
const _DRIFT_READY_CAP: int = 64
const _DRIFT_STAGE_CAP: int = 4
const FAMILY_DEEP: int = PropLayout.FAMILY_DEEP
const BUILD_BUDGET_MS: int = 3
## T144: raised from 32,000 to 64,000 sites per chunk so the HIGH tier's
## 62,000-site chunk budget and MEDIUM's 60,000-site budget fit under it (the
## T143 ceiling would have clamped both back to 32,000). The per-frame derive
## slice (GRASS_BUDGET_MS 3.0 ms) is unchanged.
const GRASS_PER_CHUNK_CAP: int = 90000
const TREE_SHAPE := PropLayout.TREE_SHAPE
const NEAR_RADIUS_M: float = 220.0
const GRASS_NEAR_M: float = 260.0
const GRASS_KEEP_M: float = 320.0
const GRASS_BUDGET_MS: float = 3.0
const GRASS_PARTIAL_MIN: int = 150
const DETAIL_CULL_M: float = PropLayout.DETAIL_CULL_M
const CULL_END_MARGIN_M: float = PropLayout.CULL_END_MARGIN_M
const Quality = preload("res://core/world/quality_tier.gd")
## T143: the grass-carpet law (tier profiles, splat gate, species, falloff,
## sparse layers). Pure static module; this engine only executes it.
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const _PREFETCH_LOG_CAP: int = 512
const ASYNC_INFLIGHT_MAX: int = 4

static func configure(layer, p_provider, p_radius: float, p_parent: Node3D, p_depth: int = PropChunk.DEFAULT_DEPTH) -> void:
	# A reconfigure on a live layer must not leave a job reading the old
	# provider: drain first, then point at the new ground.
	shutdown(layer)
	layer._grass_lat_cache.clear()
	layer._pump_stamp = -1
	layer._same_frame_pump = false
	layer._in_frame_tick = false
	layer._prefetch_pending.clear()
	layer.provider = p_provider
	layer.radius_m = p_radius
	layer.chunk_depth = p_depth
	layer._root = Node3D.new()
	layer._root.name = "PropLayerRoot"
	# R5 teardown fence: when the layer's node leaves the tree (world unload,
	# test teardown, SceneTree finalize) reap every in-flight derive job so no
	# worker outlives the engine or runs its script after teardown.
	layer._root.tree_exiting.connect(shutdown.bind(layer))
	p_parent.add_child(layer._root)
	# The streaming radius scales with the globe: a 2 km world's 1600 m load
	# radius would cover most of the sphere, so clamp to a fraction of the
	# radius (the main world keeps its tuned 1600 m).
	layer._load_radius = minf(1600.0, maxf(layer.radius_m * 0.35, 120.0))
	layer._unload_radius = layer._load_radius * 1.2
	layer.world_seed = layer.provider.seed_bytes() if layer.provider.has_method("seed_bytes") else TerrainGen.world_seed_bytes()
	# The decorative salt: a day-granular session salt so canopies/grass
	# recombine between sessions while anchored culture stays seed-stable.
	layer._decor_salt = int(Time.get_unix_time_from_system()) / 86400



## Turn on predictive prefetch for one viewer. The layer learns the
## viewer's canonical chunk-to-chunk movement and warms the predicted
## next cell before arrival (the read side of the canonical addressing).
static func enable_prefetch(layer, viewer_id: String) -> void:
	layer._markov = MarkovScript.new()
	layer._prefetch_viewer_id = viewer_id
	layer._prefetch_enabled = true



static func disable_prefetch(layer) -> void:
	layer._prefetch_enabled = false



## The canonical chunk key the viewer currently occupies.
static func current_chunk_key(layer) -> int:
	if layer._markov == null or layer._prefetch_viewer_id == "":
		return -1
	return int(layer._markov.get_current_chunk(layer._prefetch_viewer_id))



## One prefetch step: observe the viewer's cell, then derive (cache) the
## top predicted cell so the build queue has nothing to do on arrival.
## `budget_ms` bounds the staged drift work spent warming the target this
## tick; the streaming path passes PREFETCH_DRIFT_MS (the warm completes on
## a later step), a probe/test passes a large budget to warm in one call.
static func _prefetch_step(layer, viewer_dir: Vector3, budget_ms: float = float(PREFETCH_DRIFT_MS)) -> void:
	var key: int = PropChunk.chunk_for_dir(viewer_dir, layer.chunk_depth)
	layer._markov.observe(layer._prefetch_viewer_id, key, layer.chunk_depth)
	var preds: Array = layer._markov.predict_next(layer._prefetch_viewer_id)
	if preds.is_empty():
		return
	var target: int = int(preds[0].get("chunk_key", -1))
	if target < 0 or target == key:
		return
	# Only warm cells inside the load radius -- a prediction never
	# reaches past what the retired streamer could build anyway.
	var ang_load: float = layer._load_radius / maxf(layer.radius_m, 1.0)
	if PropChunk.chunk_center_dir(target, layer.chunk_depth).angle_to(viewer_dir) > ang_load:
		return
	# R5: on a real per-frame tick the predicted cell is warmed by a worker
	# (the same book the build queue feeds, never a second task for a key
	# already in flight); direct callers and same-frame pumps keep the
	# synchronous staged path below, whose budget law tests pin.
	if layer._in_frame_tick and _async_ok(layer) and layer._root != null and not layer._cache.has(target) and not layer._drift_ready.has(target):
		_submit_prefetch_worker(layer, target)
		return
	if not layer._cache.has(target):
		# Stage the drift inside the budget; warm the cell only when ready.
		if not layer._drift_ready.has(target):
			if not _drift_step(layer, target, Time.get_ticks_usec() + int(budget_ms * 1000.0)):
				return
		_derive_chunk(layer, target)          # pure: fills the LRU, no scene nodes
		layer._prefetched[target] = true
		# Keep the diagnostic log bounded; drop the oldest entry.
		while layer._prefetched.size() > _PREFETCH_LOG_CAP:
			layer._prefetched.erase(layer._prefetched.keys()[0])



## Feed one predicted prefetch cell to the worker book (no-op when it is
## cached, already in flight or the book is full -- the next tick retries).
static func _submit_prefetch_worker(layer, key: int) -> void:
	if layer._worker == null:
		layer._worker = GenWorker.new()
		layer._worker.configure(ASYNC_INFLIGHT_MAX)
	if layer._worker.is_closed() or layer._worker.has_key(key) or layer._worker.full():
		return
	if layer._built.has(key) or layer._cache.has(key):
		return
	_submit_chunk_job(layer, key)
	if layer._worker.has_key(key):
		layer._prefetch_pending[key] = true



## The streaming tick: recenter on the viewer, queue near chunks, build
## within budget, unload far chunks. `viewer_pos` is planet-relative.
## HYSTERESIS: the chunk set only re-scans when the viewer drifts past
## `_recenter_m` from the last scan center (the clipmap's own law) -- a
## stationary or slowly-moving viewer pays nothing after the first scan.
static func update(layer, viewer_pos: Vector3) -> void:
	if layer._root == null:
		return
	# R5: one clock stamp per call -- the same value on two consecutive calls
	# means a synchronous pump inside one engine frame (tests/probes).
	var stamp: int = Engine.get_process_frames() + Engine.get_physics_frames()
	layer._same_frame_pump = stamp == layer._pump_stamp
	layer._pump_stamp = stamp
	layer._in_frame_tick = not layer._same_frame_pump
	var dir: Vector3 = viewer_pos.normalized() if viewer_pos.length() > 0.001 else Vector3(1, 0, 0)
	layer._last_center = dir
	# Predictive prefetch rides the SAME viewer direction: observe the
	# current canonical chunk and warm the predicted next one.
	if layer._prefetch_enabled:
		_prefetch_step(layer, dir)
	if layer._scan_center != Vector3.ZERO and layer._scan_center.angle_to(dir) * layer.radius_m < layer._recenter_m:
		_advance_build(layer, dir)
		_update_grass_band(layer, dir)
		return
	layer._scan_center = dir
	_queue_promotions(layer, dir)
	var ang_load: float = layer._load_radius / maxf(layer.radius_m, 1.0)
	var ang_unload: float = layer._unload_radius / maxf(layer.radius_m, 1.0)
	# Queue chunks in radius (nearest first). A recentre is a teleport or a
	# long walk: the queue still holds cells around the OLD centre, and
	# building those (each drift-sliced over many frames) starved the cells
	# under the player's feet -- a teleport waited out the whole old queue.
	# Rebuild the queue for the new centre and drop staged drift out of range.
	var want: Array = PropChunk.chunks_in_radius(dir, ang_load, layer.chunk_depth)
	want.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, layer.chunk_depth).dot(dir) > PropChunk.chunk_center_dir(b, layer.chunk_depth).dot(dir))
	layer._build_queue.clear()
	var want_set: Dictionary = {}
	for k in want:
		want_set[k] = true
		if not layer._built.has(k):
			layer._build_queue.append(k)
	for sk in layer._drift_stage.keys():
		if not want_set.has(sk):
			layer._drift_stage.erase(sk)
	for rk in layer._drift_ready.keys():
		if not want_set.has(rk):
			layer._drift_ready.erase(rk)
	# Unload chunks past the unload radius.
	var drop: Array = []
	for k in layer._built.keys():
		if PropChunk.chunk_center_dir(k, layer.chunk_depth).angle_to(dir) > ang_unload:
			drop.append(k)
	for k in drop:
		_unload_chunk(layer, k)
	_advance_build(layer, dir)
	_update_grass_band(layer, dir)



## Build queued chunks within the frame budget, near first. R5: the drift pass
## and the chunk compute run on WorkerThreadPool workers (`_submit_async`),
## and this tick only polls finished records (`_poll_async`), builds chunks
## whose records are already cached, and keeps promotions first. A real
## per-frame tick never slices the drift on the main thread: it waits for the
## pool. A same-frame pump of update() calls (tests/probes without an await)
## and a single-core host keep the historical budgeted drift slice
## (DRIFT_SLICE_MS) so the stream still progresses; the slice still lands its
## ~100 ms drift scan over many ticks, never in one.
static func _advance_build(layer, viewer_dir: Vector3) -> void:
	var t0: int = Time.get_ticks_msec()
	var guard: int = 0
	# #516: a chunk install is ATOMIC (12-25 ms), so the slice above cannot split
	# it. The old shape checked the slice BEFORE each install and fell through to
	# the next loop, so one overrunning install let another start: measured 1-3
	# installs per tick against a 4 ms slice (probe_clipmap G5c). A tick now pays
	# at most ONE install; the rest of the work waits for the next tick.
	var installed: bool = false
	# Merging finished worker records is cheap and must happen before the
	# build budget is measured, so a tick that collects a result still gets
	# the whole slice to insert its node.
	_poll_async(layer)
	var deadline_us: int = Time.get_ticks_usec() + DRIFT_SLICE_MS * 1000
	var allow_slices: bool = layer._same_frame_pump or not _async_ok(layer)
	# Promotions come FIRST: the chunk under the player's feet must carry its
	# colliders before a chunk 800 m out is emitted. A far chunk has no trunk
	# bodies and no authored detail forms, so walking into one must re-emit it
	# as near nodes -- same budget, same tick, never a stalled frame.
	while not layer._promote_queue.is_empty() and Time.get_ticks_msec() - t0 < BUILD_BUDGET_MS:
		var pk: int = layer._promote_queue.pop_front()
		if not layer._built.has(pk) or bool(layer._near_flags.get(pk, true)):
			continue
		_unload_chunk(layer, pk)
		_build_chunk(layer, pk, viewer_dir)
		installed = true
		break

	while not installed and not layer._build_queue.is_empty() and guard < 64:
		guard += 1
		var k: int = layer._build_queue[0]
		if layer._built.has(k):
			layer._build_queue.pop_front()
			continue
		if not layer._cache.has(k):
			# No records yet: on a real tick the chunk waits for its worker;
			# only a same-frame pump / single-core host slices the drift here.
			if not allow_slices:
				break
			if not layer._drift_ready.has(k):
				if Time.get_ticks_usec() >= deadline_us:
					break
				if not _drift_step(layer, k, deadline_us):
					break
		if Time.get_ticks_usec() >= deadline_us:
			break
		layer._build_queue.pop_front()
		_build_chunk(layer, k, viewer_dir)
		installed = true
		break
	# Feed the pool LAST: the main-thread snapshots a job needs (face bucket,
	# rock blockers, rock-field specs) can be expensive on a cold cell, so
	# they never eat the build slice above and are capped per tick.
	_submit_async(layer)



## True when this host can run derive jobs off the main thread (a single-core
## host keeps the pure synchronous sliced path).
static func _async_ok(layer) -> bool:
	return layer.provider != null and OS.get_processor_count() > 1



## Collect every finished worker job: its chunk records go into the LRU cache
## (and any partially staged drift for that key is dropped) so the next build
## tick finds a cache hit. Main thread only; never blocks.
static func _poll_async(layer) -> int:
	if layer._worker == null:
		return 0
	var merged: int = 0
	for item in layer._worker.poll():
		var k: int = int(item["key"])
		var res = item["result"]
		if not (res is Dictionary):
			continue
		if layer._cache.has(k):
			layer._async_dropped += 1
			layer._prefetch_pending.erase(k)
			continue
		_cache_put(layer, k, res as Dictionary)
		layer._drift_stage.erase(k)
		layer._drift_ready.erase(k)
		layer._async_merged += 1
		merged += 1
		if layer._prefetch_pending.has(k):
			layer._prefetch_pending.erase(k)
			layer._prefetched[k] = true
			while layer._prefetched.size() > _PREFETCH_LOG_CAP:
				layer._prefetched.erase(layer._prefetched.keys()[0])
	return merged



## Keep the pool fed: submit the nearest queued chunks that are neither built,
## cached nor already in flight (bounded by ASYNC_INFLIGHT_MAX). Main thread
## only: the read-only snapshots a job needs are taken HERE so the worker never
## touches the layer's dictionaries.
static func _submit_async(layer) -> void:
	if not _async_ok(layer) or layer._build_queue.is_empty() or layer._root == null:
		return
	if layer._worker == null:
		layer._worker = GenWorker.new()
		layer._worker.configure(ASYNC_INFLIGHT_MAX)
	if layer._worker.is_closed():
		return
	var t0: int = Time.get_ticks_usec()
	for k in layer._build_queue:
		if layer._worker.full():
			break
		var key: int = int(k)
		if layer._built.has(key) or layer._cache.has(key) or layer._worker.has_key(key):
			continue
		_submit_chunk_job(layer, key)
		# At least one job per tick, then stop once the snapshot prep has
		# spent ~2 ms: a cold cell's face bucket is a one-time cost that must
		# not land four deep in one tick.
		if Time.get_ticks_usec() - t0 >= 2000:
			break



## Snapshot one chunk's main-thread-owned inputs, then hand the pure compute
## (staged drift + loose stones + chunk records) to a worker. The snapshots
## are fresh arrays: the worker reads them and mutates only its own locals.
static func _submit_chunk_job(layer, key: int) -> void:
	# Warm the provider's lazy main-thread books (structure seats, density
	# content record) before a worker reads them; both calls hit after the
	# first job, so the worker only ever reads warmed provider state.
	var centre: Vector3 = PropChunk.chunk_center_dir(key, layer.chunk_depth)
	if layer.provider.has_method("scatter_refusal"):
		layer.provider.scatter_refusal(centre, "detail")
	if layer.provider.has_method("tree_density"):
		layer.provider.tree_density(layer.provider.biome_id(centre))
	var face: int = PropChunk.face_of(key)
	_bucket_face_content(layer, face)
	_bucket_deep_content(layer, face)
	# _rock_blockers also buckets the neighbour faces (their lists are read on
	# the main thread here, never by the worker).
	var blockers: Array = _rock_blockers(layer, key)
	var rocks: Array = (layer._rocks_by_chunk.get(key, []) as Array).duplicate()
	var boulders: Array = (layer._boulders_by_chunk.get(key, []) as Array).duplicate()
	var deep: Array = (layer._deep_by_chunk.get(key, []) as Array).duplicate()
	var field_specs: Array = (layer.provider.rock_field_specs(key) as Array).duplicate() if layer.provider.has_method("rock_field_specs") else []
	var has_stone: bool = layer.provider.has_method("stone_density")
	# `self` is bound as an explicit argument so the Callable the pool holds
	# keeps this RefCounted layer alive for as long as the job can run (a
	# Callable target alone is a weak ObjectID reference).
	layer._worker.submit(key, Callable(layer, "_async_job_run").bind(layer, key, rocks, boulders, deep, blockers, field_specs, has_stone))



## WorkerThreadPool entry point. Pure math: the staged drift + loose-stone pass
## (_drift_advance at an unbounded slice) and the chunk compute. Reads the
## provider (its terrain-law caches are mutex-guarded) and the snapshots; the
## answer lands in the slot GenWorker hands in (the callable's return value is
## not read through wait_for_task_completion). `slot` comes FIRST because
## Callable.bind() prepends a later bind in front of earlier ones; `keep` is
## the layer, bound so the pool's Callable keeps it alive until the job is
## reaped.
static func _async_job_run(layer, slot: Dictionary, keep: Object, key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array, field_specs: Array, has_stone: bool) -> void:
	var st: Dictionary = layer._drift_begin(key, [], true)
	layer._drift_advance(st, 0)
	var staged: Dictionary = {"drift": st["drift"], "stones": st["stones"] if st["stones"] != null else []}
	slot["result"] = layer._compute_chunk(key, rocks, boulders, deep, blockers, field_specs, has_stone, staged)



## Drain every in-flight derive job and close the book (call before the layer
## is discarded; globe_clipmap.async_shutdown() calls this). A layer updated
## again afterwards opens a fresh book lazily.
static func shutdown(layer) -> void:
	if layer._worker != null:
		layer._worker.shutdown()
		layer._worker = null



## The one LRU insert (worker merge and the synchronous derive both use it).
static func _cache_put(layer, key: int, out: Dictionary) -> void:
	layer._cache[key] = out
	if not layer._cache_order.has(key):
		layer._cache_order.append(key)
	while layer._cache_order.size() > layer._cache_cap:
		var old = layer._cache_order.pop_front()
		layer._cache.erase(old)


## A chunk built while far is a silhouette batch: no trunk colliders, no
## authored detail forms. When the viewer walks inside the near radius it has
## to be re-emitted as near nodes, or the player walks through trunks and the
## ground loses its flowers. Queued (not rebuilt inline) so the emission stays
## inside the build budget.
static func _queue_promotions(layer, viewer_dir: Vector3) -> void:
	for k in layer._built.keys():
		if bool(layer._near_flags.get(k, true)) or layer._promote_queue.has(k):
			continue
		if _chunk_is_near(layer, k, viewer_dir):
			layer._promote_queue.append(k)
	# Nearest first, like the build queue: the chunk under the player's feet
	# is the one whose colliders matter this second.
	layer._promote_queue.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, layer.chunk_depth).dot(viewer_dir) > PropChunk.chunk_center_dir(b, layer.chunk_depth).dot(viewer_dir))



## Build one chunk's scene node (near nodes or far batch) and cache it.
## True when the viewer stands within NEAR_RADIUS_M of the chunk's BOUNDS
## (0 inside the cell). Measured to the cell edge, never its centre: a
## depth-6 cell is ~350 m wide, so a centre test drops near-field cover
## (flowers, lichen, reeds, trunk colliders) in the chunk the player is in.
static func _chunk_is_near(layer, key: int, viewer_dir: Vector3) -> bool:
	return PropChunk.chunk_edge_dist_m(viewer_dir, key, layer.radius_m, layer.chunk_depth) <= NEAR_RADIUS_M



static func _build_chunk(layer, key: int, viewer_dir: Vector3) -> void:
	var data: Dictionary = _derive_chunk(layer, key)
	var rocks: Array = []
	var node: Node3D = Node3D.new()
	node.name = "PropChunk_%d" % key
	layer._root.add_child(node)
	var center: Vector3 = PropChunk.chunk_center_dir(key, layer.chunk_depth)
	var near: bool = _chunk_is_near(layer, key, viewer_dir)
	layer._near_flags[key] = near
	if near:
		# DETAILS ARE BATCHED NEAR TOO (the batch law): a detail prop has no
		# collider, and its harvest side is the node-free service registration
		# keyed on site_id + position, so a near chunk paints its flower /
		# mushroom / bush / fern / cattail family as one MultiMesh per kind (or
		# per body part) instead of 1-7 MeshInstance3D per site. Trees stay
		# near NODES because they carry trunk colliders (PropCollider); rocks
		# already ride the chunk's rock batch below.
		var near_details: Array = []
		var near_trees: Array = []
		var near_boulders: Array = []
		for inst in data.get("instances", []):
			var fam_n: int = int(inst.get("family", -1))
			if fam_n == FAMILY_ROCK:
				rocks.append(inst)
			elif fam_n == FAMILY_DETAIL:
				near_details.append(inst)
			elif fam_n == FAMILY_TREE:
				# Near trees are batched too: trunk, flare, limbs and crown
				# become four MultiMeshes for the chunk instead of four nodes
				# per tree. The trunk colliders stay per tree, so a batched
				# tree is still solid.
				near_trees.append(inst)
			elif fam_n == FAMILY_BOULDER:
				# Boulders batch too (bodies, moss caps, rim collars): the
				# climbable body stays per boulder (the near-tree pattern).
				near_boulders.append(inst)
			else:
				_build_instance(layer, inst, node, true)
		if not near_trees.is_empty():
			layer._build_near_tree_batch(near_trees, node)
		if not near_boulders.is_empty():
			layer._build_boulder_batch(near_boulders, node)
		if not near_details.is_empty():
			layer._build_detail_batch(near_details, node)
	else:
		# A far chunk paints as BATCHES: trees as two MultiMeshes (trunk +
		# canopy), details as one proxy MultiMesh per big kind, rocks as one
		# MultiMesh per chunk, boulders as one batch each for bodies / moss /
		# collars. Deep beds stay one grove node per bed (few, and they are
		# landmarks under the Sundered Sea's water line); inside the grove
		# every part is a MultiMesh.
		var far_trees: Array = []
		var far_details: Array = []
		var far_boulders: Array = []
		for inst in data.get("instances", []):
			var fam: int = int(inst.get("family", -1))
			if fam == FAMILY_ROCK:
				rocks.append(inst)
			elif fam == FAMILY_TREE:
				far_trees.append(inst)
			elif fam == FAMILY_DETAIL:
				# Harvest registration is node-free (id + position), so a
				# batched far detail still gathers once the player is there.
				layer._register_land_harvest(inst)
				far_details.append(inst)
			elif fam == FAMILY_BOULDER:
				far_boulders.append(inst)
			else:
				_build_instance(layer, inst, node, false)
		if not far_trees.is_empty():
			layer._build_far_tree_batch(far_trees, node)
		if not far_boulders.is_empty():
			layer._build_boulder_batch(far_boulders, node)
		if not far_details.is_empty():
			layer._build_far_detail_batch(far_details, node)
	# GROUND COVER IS NEAR-FIELD, like the grass carpet. A pebble is 0.10-0.34 m
	# (stone scale) and a tuft ~0.25 m, so past NEAR_RADIUS_M both cover 1-2 px
	# of low-contrast grey and green. They used to be submitted for every far
	# chunk anyway: measured (probe_prop_far_batch) pebbles were 86% of the far
	# ring's instances and tufts 7.8%, 1.4 of its 3.6 draws per chunk, for
	# sub-pixel coverage -- the ring's whole cost was things nobody can resolve.
	# The far ring now paints only what READS at that distance, the same cut
	# `_build_far_detail_batch` already makes for flowers and mushrooms. The
	# gate is the near/far split computed above, never a second radius.
	if near:
		if not data.get("tufts", []).is_empty():
			layer._build_tuft_batch(data["tufts"], node)
		if not data.get("stones", []).is_empty():
			layer._build_stone_batch(data["stones"], node)
	if not rocks.is_empty():
		layer._build_rock_batch(rocks, node)
	layer._built[key] = node
	layer._built_order.append(key)
	# The grass carpet is a NEAR-FIELD layer, so it is queued against the
	# viewer, not cached with the chunk (see _update_grass_band).
	if center.angle_to(viewer_dir) * layer.radius_m <= GRASS_NEAR_M:
		_grass_enqueue(layer, key, node)



static func _unload_chunk(layer, key: int) -> void:
	var node = layer._built.get(key)
	if node != null and is_instance_valid(node):
		node.queue_free()
	layer._built.erase(key)
	layer._built_order.erase(key)
	layer._near_flags.erase(key)
	layer._promote_queue.erase(key)
	layer._chunk_nodes.erase(key)
	layer._grass_lat_cache.erase(key)



## Keep the near-field grass carpet in step with the viewer: enqueue a carpet
## for a chunk that just entered the band, drop one that left, and advance the
## pending derives inside the frame budget (a 13k-blade carpet is cheap with a
## warm sector cache but must never land in one unbudgeted tick).
##
## T143: the band and the per-chunk budget come from the tier profile
## (grass_carpet.gd); the blade count, radius falloff and splat gate are
## applied in `_grass_advance`. A chunk owns up to six grass children
## (`GrassCarpet.CHILD_NAMES`), so the band asks for ANY of them, not only the
## base "Grass" node (a dry chunk owns "GrassGold" and no "Grass").
static func _update_grass_band(layer, viewer_dir: Vector3) -> void:
	if layer._root == null or layer.provider == null or not layer.provider.has_method("grass_density"):
		return
	# The viewer the placement falloff measures against; stored on the layer so
	# a job enqueued by the band (or by a probe) carries it on its job record.
	layer._grass_viewer = viewer_dir
	var prof: Dictionary = GrassCarpet.tier_profile()
	var band: float = GrassCarpet.band_m(float(prof["radius_m"]))
	var keep: float = GrassCarpet.keep_m(band)
	for k in layer._built.keys():
		var node = layer._built.get(k)
		if node == null or not is_instance_valid(node):
			continue
		var dist: float = PropChunk.chunk_center_dir(k, layer.chunk_depth).angle_to(viewer_dir) * layer.radius_m
		var any_child: bool = _grass_any_child(layer, k) != null
		if dist <= band:
			if not any_child and not layer._grass_jobs.has(k) \
					and PropChunk.chunk_edge_dist_m(viewer_dir, k, layer.radius_m, layer.chunk_depth) <= float(prof["radius_m"]) + 1.0 \
					and _grass_band_has_node(layer, k, viewer_dir, band):
				_grass_enqueue(layer, k, node)
		elif dist > keep and (any_child or layer._grass_jobs.has(k)):
			_grass_free_children(layer, k)
			layer._grass_jobs.erase(k)
	_grass_advance(layer, GRASS_BUDGET_MS)



## T160 band test: a chunk is in the band only while a grass-weighted lattice
## node (proposal weight > 0) lies inside the viewer's stop radius. A chunk
## whose lattice is not read yet answers true and its job decides (the pass
## caches the lattice and ends at once with zero blades when no node
## qualifies); from then on this answers false and the band does not enqueue
## it again -- no zero-blade job cycles every pass.
static func _grass_band_has_node(layer, key: int, viewer_dir: Vector3, radius: float) -> bool:
	var lat = layer._grass_lat_cache.get(key)
	if lat == null:
		return true
	return GrassCarpet.lattice_grass_nodes(lat["dirs"], lat["ak"], viewer_dir, layer.radius_m, radius) > 0



## The first live grass-layer child of a chunk (any of CHILD_NAMES), or null.
static func _grass_any_child(layer, key: int):
	for child_name in GrassCarpet.CHILD_NAMES:
		var c = _chunk_child(layer, key, child_name)
		if c != null:
			if is_instance_valid(c):
				return c
			_chunk_child_set(layer, key, child_name, null)
	return null



## Free every grass-layer child of a chunk and forget them.
static func _grass_free_children(layer, key: int) -> void:
	for child_name in GrassCarpet.CHILD_NAMES:
		var c = _chunk_child(layer, key, child_name)
		if c != null:
			if is_instance_valid(c):
				c.queue_free()
			_chunk_child_set(layer, key, child_name, null)



## Queue one chunk's carpet. The blade count is the tier budget times the
## biome's own density (stochastic, so a sparse band still gets some).
static func _chunk_child(layer, key: int, child_name: String):
	var entry = layer._chunk_nodes.get(key)
	if entry == null:
		return null
	return entry.get(child_name)



static func _chunk_child_set(layer, key: int, child_name: String, node) -> void:
	var entry = layer._chunk_nodes.get(key)
	if entry == null:
		entry = {}
		layer._chunk_nodes[key] = entry
	entry[child_name] = node



static func _grass_enqueue(layer, key: int, node: Node3D) -> void:
	if layer._grass_jobs.has(key):
		return
	var prof: Dictionary = GrassCarpet.tier_profile()
	var area_km2: float = PropChunk.chunk_area_km2(layer.radius_m, layer.chunk_depth)
	var gated: bool = layer.provider.has_method("grass_ground")
	var base_target: int = 0
	if gated:
		# The prop grid's interior cells are full squares (edge x edge);
		# chunk_area_km2 reports half of that (the triangular-cell formula), so
		# the gated carpet budgets the full cell area and lets the lattice's own
		# grass share (in _grass_lattice_step) size the chunk: a savanna chunk
		# whose centre biome is sparse still grows the grass its splat paints.
		base_target = mini(GrassCarpet.blade_target(float(prof["sites_km2"]), area_km2 * 2.0, str(prof["id"])),
			mini(int(prof["cap"]), GRASS_PER_CHUNK_CAP))
	else:
		var bid: int = layer.provider.biome_id(PropChunk.chunk_center_dir(key, layer.chunk_depth))
		base_target = mini(GrassCarpet.blade_target(layer.provider.grass_density(bid), area_km2, str(prof["id"])),
			mini(int(prof["cap"]), GRASS_PER_CHUNK_CAP))
	if base_target <= 0:
		return
	base_target = _stochastic_count(layer, float(base_target), _chunk_rng(layer, key, "gcount", false))
	if base_target <= 0:
		return
	layer._grass_jobs[key] = {
		"node": node,
		"base_target": base_target,
		"target": base_target,
		"attempts": 0,
		"attempts_cap": base_target * GrassCarpet.ATTEMPTS_PER_SITE,
		"blades": [],
		"rng": _chunk_rng(layer, key, "grass", true),
		"sea": layer.provider.sea_level(),
		"viewer": layer._grass_viewer,
		"radius": float(prof["radius_m"]),
		"detail": float(prof["detail"]),
		"flat": bool(prof["flat"]),
		# Providers with the T143 site read get the splat lattice and the
		# distance falloff; a stub / moon / underworld provider keeps the
		# legacy placement law unchanged.
		"gated": layer.provider.has_method("grass_ground"),
		"lat_i": 0,
		"lat_raw": [],
		"lat_dirs": PackedVector3Array(),
		"lat_buf": PackedFloat32Array(),
		"lat_near": PackedByteArray(),
		"lat_mixed": PackedByteArray(),
		"lat_ak": PackedFloat32Array(),
		"site": {},
	}



## T160: derive (or reuse) one chunk's ground lattice. The lattice is a pure
## property of the chunk key and the provider -- node directions, the ground
## splat buffer, the near-water and mixed flags and the two node weights -- so
## it is computed once and cached on the layer: every later viewer reuses it,
## and the band test can ask whether any grass-weighted node lies inside the
## stop radius without re-reading the ground (see _grass_band_has_node).
## Pass 1 samples the provider's grass_ground read at every node; the finalise
## pass measures the local slope from the node heights and re-reads the sloped
## nodes (so the splat's own slope-rock factor applies: cliffs refuse grass
## where the paint is rock). Returns true when the chunk's lattice is cached.
static func _grass_lattice_ground(layer, key: int, job: Dictionary, t0: int, budget_ms: float) -> bool:
	if layer._grass_lat_cache.has(key):
		return true
	var n: int = GrassCarpet.LAT_N
	var total: int = n * n
	var raw: Array = job["lat_raw"]
	var i: int = int(job["lat_i"])
	while i < total and float(Time.get_ticks_msec() - t0) < budget_ms:
		var u: float = float(i % n) / float(n - 1)
		var v: float = float(int(floor(float(i) / float(n)))) / float(n - 1)
		# T144: the grass-scoped projection folds a face-diagonal cut cell
		# back across the face edge (no hypotenuse collapse), so the lattice
		# and every candidate sample the cell's real triangle uniformly.
		var dir: Vector3 = GrassCarpet.grass_point(key, u, v, layer.chunk_depth)
		raw.append({"dir": dir, "g": layer.provider.grass_ground(dir, 0.0)})
		i += 1
	job["lat_i"] = i
	if i < total:
		return false
	var edge_m: float = 1.0515 * layer.radius_m / float(PropChunk.cells_per_edge(layer.chunk_depth)) / float(n - 1)
	var fields: Array = GrassCarpet.LAT_FIELDS
	var nf: int = fields.size()
	var stride: int = GrassCarpet.LAT_STRIDE
	var buf := PackedFloat32Array()
	buf.resize(total * stride)
	var dirs := PackedVector3Array()
	dirs.resize(total)
	for k in range(total):
		var ix: int = k % n
		var jy: int = int(floor(float(k) / float(n)))
		var hl: float = float(raw[jy * n + maxi(ix - 1, 0)]["g"]["height"])
		var hr: float = float(raw[jy * n + mini(ix + 1, n - 1)]["g"]["height"])
		var hd: float = float(raw[maxi(jy - 1, 0) * n + ix]["g"]["height"])
		var hu: float = float(raw[mini(jy + 1, n - 1) * n + ix]["g"]["height"])
		var dx: int = mini(ix + 1, n - 1) - maxi(ix - 1, 0)
		var dy: int = mini(jy + 1, n - 1) - maxi(jy - 1, 0)
		var gx: float = (hr - hl) / (float(dx) * edge_m) if dx > 0 else 0.0
		var gy: float = (hu - hd) / (float(dy) * edge_m) if dy > 0 else 0.0
		var steep: float = clampf(sqrt(gx * gx + gy * gy), 0.0, 1.0)
		var node_dir: Vector3 = raw[k]["dir"]
		var g: Dictionary = layer.provider.grass_ground(node_dir, steep) if steep > 0.002 else raw[k]["g"]
		dirs[k] = node_dir
		var base: int = k * stride
		for f in range(nf):
			buf[base + f] = float(g.get(fields[f], 0.0))
	job["lat_raw"] = []
	var near_flags: PackedByteArray = GrassCarpet.lattice_near_water(buf)
	# T144: nodes whose cell has disagreeing corners (splat gate, density
	# weight or species) also take exact ground reads per candidate, so exact
	# reads are no longer limited to the waterline.
	var mixed_flags: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf, near_flags)
	# Two weights per node, both read off the splat's own paint:
	#   wk = the budget weight the control law always used: the density weight
	#        on accepted ground, kelp at half weight, 0 on refused ground;
	#   ak = the proposal weight: the same density weight on accepted ground,
	#        kelp at its full water weight, PROPOSAL_FLOOR on near-water and
	#        mixed nodes (their exact reads can pass where the node refuses)
	#        and 0 on refused ground.
	var wk := PackedFloat32Array()
	var ak := PackedFloat32Array()
	wk.resize(total)
	ak.resize(total)
	var probe: Dictionary = {}
	for k in range(total):
		for f in range(nf):
			probe[fields[f]] = buf[k * stride + f]
		var w_budget: float = 0.0
		var w_prop: float = 0.0
		if GrassCarpet.splat_ok(probe):
			var dw: float = GrassCarpet.density_w(probe)
			w_budget = dw
			w_prop = dw
		elif GrassCarpet.kelp_ok(probe):
			var kw: float = GrassCarpet.kelp_weight(probe)
			w_budget = kw * 0.5
			w_prop = kw
		elif near_flags[k] != 0 or mixed_flags[k] != 0:
			w_prop = GrassCarpet.PROPOSAL_FLOOR
		wk[k] = w_budget
		ak[k] = w_prop
	layer._grass_lat_cache[key] = {"dirs": dirs, "buf": buf, "near": near_flags,
		"mixed": mixed_flags, "wk": wk, "ak": ak}
	return true



## Size one chunk's carpet for the viewer: the control target law, the lattice
## CDF the importance path draws its cells from, and the attempt budget.
## Returns true when the lattice is ready and the job is sized.
##
## Target law (the control, unchanged since T144/T149): base x chunk grass
## share x the disc's lattice share, zero outside any viewer disc. The budget
## sums (`grass_sum`, `accept_sum`) read `wk` only, exactly as the control
## did. The importance switch fires when the control rejection budget would
## run more than 12 x base_target draws deep.
##
## T160: a chunk with no grass-weighted node inside the radius (`wsum` == 0)
## gets target 0 and ends at once with zero blades; the band test skips it
## from then on. The importance path is the SAME law as the control rejection
## sampler (see _grass_advance), so its attempts_cap is the number of
## proposals that places the control's realised count:
## target x P(real) / accept_sum, where P(real) is the real mean acceptance.
static func _grass_lattice_step(layer, key: int, job: Dictionary, t0: int, budget_ms: float) -> bool:
	if not _grass_lattice_ground(layer, key, job, t0, budget_ms):
		return false
	var lat: Dictionary = layer._grass_lat_cache[key]
	var dirs: PackedVector3Array = lat["dirs"]
	var wk: PackedFloat32Array = lat["wk"]
	var ak: PackedFloat32Array = lat["ak"]
	job["lat_dirs"] = dirs
	job["lat_buf"] = lat["buf"]
	job["lat_near"] = lat["near"]
	job["lat_mixed"] = lat["mixed"]
	job["lat_ak"] = ak
	var n: int = GrassCarpet.LAT_N
	var total: int = n * n
	var viewer: Vector3 = job["viewer"]
	var radius: float = float(job["radius"])
	var planet_r: float = layer.radius_m
	var grass_sum: float = 0.0
	var accept_sum: float = 0.0
	var inside: int = 0
	var node_w := PackedFloat32Array()
	node_w.resize(total)
	for k in range(total):
		var fw: float = 1.0
		if viewer != Vector3.ZERO:
			var dm: float = dirs[k].angle_to(viewer) * planet_r
			fw = GrassCarpet.falloff(dm, radius) if dm <= radius else 0.0
		if fw > 0.0:
			inside += 1
		grass_sum += wk[k]
		accept_sum += fw * wk[k]
		node_w[k] = fw * ak[k]
	grass_sum /= float(total)
	accept_sum /= float(total)
	var m: int = n - 1
	var cellw := PackedFloat32Array()
	cellw.resize(m * m)
	var cdf := PackedFloat32Array()
	cdf.resize(m * m)
	var wsum: float = 0.0
	for cy in range(m):
		for cx in range(m):
			var w: float = (node_w[cy * n + cx] + node_w[cy * n + cx + 1]
				+ node_w[(cy + 1) * n + cx] + node_w[(cy + 1) * n + cx + 1]) * 0.25
			cellw[cy * m + cx] = w
			wsum += w
			cdf[cy * m + cx] = wsum
	job["lat_cellw"] = cellw
	job["lat_cdf"] = cdf
	job["lat_wsum"] = wsum
	var base_target: int = int(job["base_target"])
	var disc_share: float = 1.0
	if viewer != Vector3.ZERO:
		disc_share = float(inside) / float(total)
	var target: int = int(round(float(base_target) * grass_sum * disc_share))
	if viewer != Vector3.ZERO and inside == 0:
		target = 0
	if wsum <= 0.0:
		target = 0
	var attempts_est: float = float(target) / maxf(accept_sum, 0.0001)
	var imp: bool = attempts_est > 12.0 * float(base_target)
	var cap: int = 0
	if target > 0:
		if imp:
			# T160: importance proposals are drawn from q ~ fw x ak and
			# reweighted back by d / ak, so each proposal places P / mean(q)
			# blades in expectation. N = target x mean(q) / accept_sum
			# proposals therefore place target x P(real) / accept_sum blades
			# (the count the control rejection law places) at the control's
			# own realised density fw x d. A chunk whose lattice budget is
			# zero (no accepted node inside the disc, only exact-read cells)
			# gets up to 12 x target draws: the control law would reach its
			# target there too, just after millions of uniform draws.
			var wbar: float = wsum / float(m * m)
			if accept_sum > 0.0:
				cap = int(round(float(target) * wbar / accept_sum))
			else:
				cap = target * 12
			cap = clampi(cap, target, target * 12)
		else:
			cap = int(round(float(target) / maxf(accept_sum, 0.0001)))
	job["lat_imp"] = imp
	job["target"] = clampi(target, 0, base_target)
	job["attempts_cap"] = cap
	return true



## Place pending grass blades for at most `budget_ms`, one chunk at a time,
## then install that chunk's MultiMesh set. Resumable: the RNG, the ground
## lattice and the blade list live on the job, so a carpet split over frames
## is byte-identical to one derived in a single pass.
##
## T143 gated path, per candidate (in this order, so the draw order is fixed):
##   u, v -> dir on the chunk lattice; the stop radius (cheap early refusal);
##   the authored-ground refusal (road, structure clearance, snow); the
##   site's splat read (lattice, or an exact ground read in a near-water
##   cell); the splat gate; the sea floor; the distance falloff; yaw, scale;
##   the density lottery; then the exact seat height and the species /
##   sparse-layer classification. Exact provider calls happen only for
##   candidates that pass the cheap gates, and the exact height only for
##   placed blades.
## Legacy path (providers without grass_ground): the round-12 law, unchanged.
static func _grass_advance(layer, budget_ms: float) -> void:
	if layer._grass_jobs.is_empty():
		return
	var t0: int = Time.get_ticks_msec()
	while not layer._grass_jobs.is_empty() and float(Time.get_ticks_msec() - t0) < budget_ms:
		var key: int = int(layer._grass_jobs.keys()[0])
		var job: Dictionary = layer._grass_jobs[key]
		var node = job["node"]
		if node == null or not is_instance_valid(node):
			layer._grass_jobs.erase(key)
			continue
		var gated: bool = bool(job["gated"])
		if gated and (job["lat_dirs"] as PackedVector3Array).is_empty():
			if not _grass_lattice_step(layer, key, job, t0, budget_ms):
				if float(Time.get_ticks_msec() - t0) >= budget_ms:
					break
				continue
		var rng: RandomNumberGenerator = job["rng"]
		var blades: Array = job["blades"]
		var target: int = int(job["target"])
		var max_attempts: int = int(job["attempts_cap"])
		var sea: float = float(job["sea"])
		var viewer: Vector3 = job["viewer"]
		var radius: float = float(job["radius"])
		var detail: float = float(job["detail"])
		var flat_tier: bool = bool(job["flat"])
		var lat_dirs: PackedVector3Array = job["lat_dirs"] if gated else PackedVector3Array()
		var lat_cdf: PackedFloat32Array = job["lat_cdf"] if gated else PackedFloat32Array()
		var lat_cellw: PackedFloat32Array = job["lat_cellw"] if gated else PackedFloat32Array()
		var lat_wsum: float = float(job["lat_wsum"]) if gated else 0.0
		var lat_ak: PackedFloat32Array = job["lat_ak"] if gated else PackedFloat32Array()
		var lat_m: int = GrassCarpet.LAT_N - 1
		var lat_imp: bool = gated and bool(job.get("lat_imp", false))
		while blades.size() < target and int(job["attempts"]) < max_attempts \
				and float(Time.get_ticks_msec() - t0) < budget_ms:
			job["attempts"] = int(job["attempts"]) + 1
			if gated:
				# T160: the control rejection law is restored for the uniform
				# path: a candidate is accepted with probability cw x dweight
				# (falloff x splat density). T154's shared lottery (`cw < lot`
				# then `dweight < lot * cw`) accepted by min(cw, d/cw) instead,
				# which oversampled thin sites (+23 % at the lake).
				# The importance branch draws its cell from the lattice CDF
				# (falloff x proposal weight) and reweights it back in the
				# density lottery below, so both branches place the same law.
				var u: float = 0.0
				var v: float = 0.0
				var cw: float = 0.0
				var dir: Vector3
				var d_m: float = 0.0
				if lat_imp:
					var pick: float = rng.randf() * lat_wsum
					var lo: int = 0
					var hi: int = lat_cdf.size() - 1
					while lo < hi:
						var mid: int = (lo + hi) >> 1
						if lat_cdf[mid] < pick:
							lo = mid + 1
						else:
							hi = mid
					cw = lat_cellw[lo]
					u = (float(lo % lat_m) + rng.randf()) / float(lat_m)
					v = (float(lo / lat_m) + rng.randf()) / float(lat_m)
					dir = GrassCarpet.lattice_dir(lat_dirs, u, v)
					if cw <= 0.000001:
						continue
					if viewer != Vector3.ZERO:
						d_m = dir.angle_to(viewer) * layer.radius_m
						if d_m > radius:
							continue
				else:
					u = rng.randf()
					v = rng.randf()
					dir = GrassCarpet.lattice_dir(lat_dirs, u, v)
					if viewer != Vector3.ZERO:
						d_m = dir.angle_to(viewer) * layer.radius_m
						if d_m > radius:
							continue
					# T144: no accepted site carries a density weight above 1.0,
					# so the steepest part of the falloff lottery rejects here --
					# before any exact ground read, authored-ground refusal or
					# height read. cw = fw feeds the shared density gate below.
					cw = 1.0 if viewer == Vector3.ZERO else GrassCarpet.falloff(d_m, radius)
				var yaw_v: float = rng.randf_range(0.0, TAU)
				var lot: float = GrassCarpet.lot_roll(dir, yaw_v)
				if not lat_imp and cw < lot:
					continue
				var site: Dictionary = job["site"]
				var is_wade: bool = false
				var is_kelp: bool = false
				var dweight: float = 1.0
				# T144: near-water and mixed cells take the exact ground read
				# (real gate, density, species, waterline) instead of the
				# interpolated lattice; pure interior cells read the lattice.
				if GrassCarpet.lattice_cell_flag(job["lat_near"], u, v):
					site = layer.provider.grass_ground(dir)
					if float(site["water_gap"]) < -WATER_MARGIN:
						# T144 wading reeds: shallow standing water (0.10-1.0 m)
						# on a cell that touches grass-splat shore is open to the
						# reed fringe; deeper water and open-water cells refuse.
						if GrassCarpet.wade_ok(site) and GrassCarpet.lattice_shore_grass(job["lat_buf"], u, v) >= GrassCarpet.SPLAT_MIN_GRASS:
							is_wade = true
							dweight = GrassCarpet.wade_weight(site)
						elif GrassCarpet.kelp_ok(site) and float(site["height"]) >= sea - 0.6:
							# T146 submerged kelp / weed bed: standing water deeper
							# than the wade line (1.0-2.8 m) grows the kelp layer on
							# any near-water cell; the sheet's depth falloff reads it
							# as the blue-green bed.
							is_kelp = true
							dweight = GrassCarpet.kelp_weight(site)
						else:
							continue
					elif not GrassCarpet.splat_ok(site):
						continue
					else:
						dweight = GrassCarpet.density_w(site)
				elif GrassCarpet.lattice_cell_flag(job["lat_mixed"], u, v):
					site = layer.provider.grass_ground(dir)
					if not GrassCarpet.splat_ok(site):
						continue
					dweight = GrassCarpet.density_w(site)
				else:
					GrassCarpet.lattice_sample(job["lat_buf"], u, v, site)
					if not GrassCarpet.splat_ok(site):
						continue
					dweight = GrassCarpet.density_w(site)
				if float(site["height"]) < sea - 0.6:
					continue
				# Density lottery. Uniform path: the control law, reject when
				# cw x dweight < lot (P = falloff x splat density). Importance
				# path: reweight by the interpolated proposal weight ak, reject
				# when dweight < lot * ak (P = dweight / ak), so the placed
				# density is (proposal fw x ak) x (d / ak) = fw x d.
				if lat_imp:
					var akv: float = GrassCarpet.lattice_ak(lat_ak, u, v)
					if akv <= 0.000001 or dweight < lot * akv:
						continue
				elif cw * dweight < lot:
					continue
				if _scatter_refused(layer, dir, "grass") != "":
					continue
				var scale_v: float = rng.randf_range(0.70, 1.35)
				var h: float = layer.provider.ground_height(dir)
				var c: Dictionary = GrassCarpet.classify(dir, site, yaw_v, detail)
				var sp: int = int(c["species"])
				var sp_here: float = 1.0 if viewer == Vector3.ZERO else clampf(1.0 - d_m / maxf(radius, 1.0), 0.0, 1.0)
				var tall: float = 1.10 if sp == GrassCarpet.SPECIES_REED else (1.15 if sp == GrassCarpet.SPECIES_KELP else 1.0)
				if is_wade:
					# Wading reeds rise taller out of the deeper water so the
					# stand clears the sheet instead of drowning in it.
					tall += 0.45 * GrassCarpet.wade_depth(site)
				blades.append({
					"dir": dir, "h": h, "scale": scale_v * (0.86 + 0.22 * sp_here) * tall, "yaw": yaw_v,
					"tone": c["tone"], "dry": c["dry"], "species": sp, "seed": c["seed"] if not is_kelp else false,
					"bloom": c["bloom"], "red": c["red"], "size": c["size"], "hue": c["hue"],
					"seed_scale": c["seed_scale"], "bloom_scale": c["bloom_scale"],
					"red_scale": c["red_scale"], "head_yaw": c["head_yaw"], "flat": flat_tier,
					# T146: a wading reed carries its water-surface height so the
					# chunk builds a ripple ring at the waterline it stands in.
					"ripple": is_wade, "ws": (h - float(site["water_gap"])) if is_wade else 0.0,
				})
			else:
				var u2: float = rng.randf()
				var v2: float = rng.randf()
				var dir2: Vector3 = PropChunk.cell_point(key, u2, v2, layer.chunk_depth)
				if layer.provider.grass_density(layer.provider.biome_id(dir2)) <= 0.0:
					continue
				var h2: float = layer.provider.ground_height(dir2)
				if h2 < sea - 0.6:
					continue
				if not _cover_legal(layer, dir2, h2, "grass"):
					continue
				var yaw2: float = rng.randf_range(0.0, TAU)
				var scale2: float = rng.randf_range(0.55, 1.65)
				var tone2: float = fposmod(sin(dir2.x * 131.7 + dir2.z * 71.3 + yaw2 * 3.1) * 43758.5453, 1.0)
				blades.append({"dir": dir2, "h": h2, "scale": scale2, "yaw": yaw2, "tone": tone2})
		var done: bool = blades.size() >= target or int(job["attempts"]) >= max_attempts
		# Install a partial carpet once it is thick enough to read, so a
		# cold-cache derive still puts grass on the ground while it finishes;
		# the finished carpet replaces it (one rebuild, not one per slice).
		if not blades.is_empty() and (done or (not bool(job.get("installed", false)) \
				and blades.size() >= GRASS_PARTIAL_MIN)):
			layer._build_grass_batch(blades, node, key)
			job["installed"] = true
		if done:
			layer._grass_jobs.erase(key)


## DERIVE one chunk (synchronous door: tests, derive_fresh, direct callers,
## the single-core path and the same-frame pump fallback). Takes the main-thread
## snapshots, runs the pure compute (`_compute_chunk`, the same body a worker
## runs) and caches the result. Returns { "instances": [...], "tufts": [...],
## "stones": [...] }.
static func _derive_chunk(layer, key: int, allow_stage: bool = true) -> Dictionary:
	var cached = layer._cache.get(key)
	if cached != null:
		return cached
	# Rocks + boulders + deep beds: bucket the face on the main thread (the
	# lazy per-face books), then snapshot this chunk's lists for the compute.
	var face: int = PropChunk.face_of(key)
	_bucket_face_content(layer, face)
	_bucket_deep_content(layer, face)
	# THE OCCUPANCY LAW: flora does not grow inside stone. Rocks and boulders
	# are placed first, so their footprints are known here; every later family
	# rejects a site that lands inside one (a tree trunk through a boulder was
	# the visible half of "layers colliding"). Neighbour chunks are included:
	# a rock bucketed into the next chunk still occupies this one's border.
	var blockers: Array = _rock_blockers(layer, key)
	var field_specs: Array = layer.provider.rock_field_specs(key) if layer.provider.has_method("rock_field_specs") else []
	var has_stone: bool = layer.provider.has_method("stone_density")
	# Round 14: lichen / wildflower drifts (decorative colonies, batched).
	# A staged prep (drift + loose stones, derived in time slices inside the
	# build budget) is consumed here; a direct derive (tests, derive_fresh)
	# runs the same one-owner passes synchronously.
	var staged: Dictionary = {}
	if allow_stage and layer._drift_ready.has(key):
		staged = layer._drift_ready[key]
		layer._drift_ready.erase(key)
		layer._drift_stage.erase(key)
	else:
		layer._drift_stage.erase(key)
	var out: Dictionary = _compute_chunk(layer, key, layer._rocks_by_chunk.get(key, []), layer._boulders_by_chunk.get(key, []),
			layer._deep_by_chunk.get(key, []), blockers, field_specs, has_stone, staged)
	_cache_put(layer, key, out)
	return out



## PURE chunk compute: the body BOTH the synchronous derive and the
## WorkerThreadPool job run. Reads the provider + the read-only snapshots it
## is handed (rocks / boulders / deep / blockers / rock-field specs) and writes
## only its local `out`; it never touches `_cache`, `_drift_*`, `_built` or
## any per-face book. `staged` is the finished staged drift prep (drift +
## stones) or {} for the direct drift pass.
static func _compute_chunk(layer, key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array,
		field_specs: Array, has_stone: bool, staged: Dictionary) -> Dictionary:
	var out: Dictionary = {"key": key, "instances": [], "tufts": [], "stones": []}
	var center: Vector3 = PropChunk.chunk_center_dir(key, layer.chunk_depth)
	var area_km2: float = PropChunk.chunk_area_km2(layer.radius_m, layer.chunk_depth)
	var bid: int = layer.provider.biome_id(center)
	var sea: float = layer.provider.sea_level()
	for r in rocks:
		out["instances"].append(r)
	for b in boulders:
		out["instances"].append(b)
	# The rock FIELD (the density layer): this chunk's own rocks, derived
	# from the chunk key so the walk law reads the same list (rock_top_height).
	# Landmarks above are the rare hero rocks; these are the field that makes
	# a plain, a scree apron or a highland rise read as stone.
	var fi: int = 0
	var facc: int = layer._chunk_acc(key)
	for s in field_specs:
		var fd: Vector3 = s.dir
		var fh: float = layer.provider.ground_height(fd)
		if fh < sea - 0.6:
			continue
		# T146: stones may stand in SHALLOW standing water (river and lake
		# stones with a wet dark base, up to ROCK_WATER_MAX_M); deeper water
		# still refuses them. `shore_gap` = ground height - water surface
		# (negative above the waterline) drives the darker, mossier tint
		# near water; `water` is the depth the stone actually stands in.
		var ws_here: float = -1.0e9
		if layer.provider.has_method("water_surface"):
			ws_here = float(layer.provider.water_surface(fd))
		var depth_here: float = ws_here - fh if ws_here > -1.0e8 else -1.0e9
		if depth_here > TerrainGen.ROCK_WATER_MAX_M:
			continue
		if _scatter_refused(layer, fd, "rock") != "":
			continue
		var frec: Dictionary = {"family": FAMILY_ROCK, "dir": fd, "h": fh,
				"scale": s.scale, "yaw": s.yaw, "face": PropChunk.face_of(key),
				"water": maxf(depth_here, 0.0), "shore_gap": depth_here if ws_here > -1.0e8 else 9.0}
		_scree_for(layer, frec, facc, fi, fd, fh, float(s.scale))
		out["instances"].append(frec)
		fi += 1
	for bed in deep:
		out["instances"].append(bed)
	# Trees. Count = density * area with UNBIASED stochastic rounding, so a
	# small chunk still gets a tree some of the time and the average matches
	# the density (a plain round() would zero every chunk below 0.5 expected).
	var tree_density: float = layer.provider.tree_density(bid) * Quality.mult("tree")
	var tree_n: int = _stochastic_count(layer, tree_density * area_km2, _chunk_rng(layer, key, "tcount"))
	if tree_n > 0:
		_derive_trees(layer, key, tree_n, out, blockers)
	# Detail props (the dense near-field layer: tufts, flowers, mushrooms,
	# mycelium, shells, wrack, cattail, bush, ore).
	var detail_density: float = layer.provider.detail_density(bid) * Quality.mult("detail")
	var detail_n: int = _stochastic_count(layer, detail_density * area_km2, _chunk_rng(layer, key, "dcount", false))
	if detail_n > 0:
		_derive_details(layer, key, detail_n, out, blockers)
	if not staged.is_empty():
		for rec in staged.get("drift", []):
			# The staged pass runs WITHOUT the rock-blocker list (building it
			# costs a face bucket); the occupancy law is applied here, where
			# the chunk's blockers are already in hand.
			if _blocked_by_rock(layer, rec["dir"], blockers, DETAIL_CLEAR_M):
				continue
			out["instances"].append(rec)
	else:
		_derive_flora_drift(layer, key, out, blockers)
	# Loose stones (batched: one MultiMesh per chunk, so density is cheap).
	if has_stone:
		if not staged.is_empty():
			# Staged stones are filtered against the rocks AND the trees derived
			# above (the sync loop sees the same blockers when it runs).
			var sb: Array = blockers.duplicate()
			_append_tree_blockers(layer, out, sb)
			for rec in staged.get("stones", []):
				if _blocked_by_rock(layer, rec["dir"], sb, STONE_CLEAR_M):
					continue
				out["stones"].append(rec)
		else:
			var stone_density: float = layer.provider.stone_density(bid) * Quality.mult("stone")
			var stone_n: int = _stochastic_count(layer, stone_density * area_km2, _chunk_rng(layer, key, "scount"))
			if stone_n > 0:
				_derive_stones(layer, key, stone_n, out, blockers)
	return out


## A standing-water sheet (river / high pond) above this much over the ground
## drowns a trunk or a stone. Shallows stay legal for the small plants that
## belong in them (cattails, mycelium); trees, rocks and boulders do not.
const WATER_MARGIN: float = 0.08


static func _in_standing_water(layer, dir: Vector3, h: float) -> bool:
	if layer.provider == null or not layer.provider.has_method("water_surface"):
		return false
	var ws: float = float(layer.provider.water_surface(dir))
	return ws > -1.0e8 and ws > h + WATER_MARGIN



## The world's AUTHORED-GROUND refusal at a site ("" = the ground is soil).
## The provider answers for surfaces it builds rather than grows -- the cartway
## deck is drawn ground, so nothing plants on it. A provider that does not
## answer (the moon, the underworld) inherits no refusals. `family` is this
## layer's roster name, so a surface can refuse a blocker and keep its cover
## (the boot plaza takes no tree but keeps its grass carpet).
static func _scatter_refused(layer, dir: Vector3, family: String) -> String:
	if layer.provider == null or not layer.provider.has_method("scatter_refusal"):
		return ""
	return str(layer.provider.scatter_refusal(dir, family))



## THE COVER LAW: a ground-cover site (a grass blade, a detail prop) may stand
## only on soil -- never on authored ground (the cartway deck) and never under
## standing water. The carpet (`_grass_advance`) and the detail/tuft field both
## ask it, so a road or a riverbed cannot grow either one. (The chunk record
## once carried its own blade list too; that path had no caller and is gone --
## the carpet is the one grass the player walks on.)
static func _cover_legal(layer, dir: Vector3, h: float, family: String) -> bool:
	if _scatter_refused(layer, dir, family) != "":
		return false
	return not _in_standing_water(layer, dir, h)



## Loose stones: the batched pebble/scree layer. Pure derive (no scene nodes),
## so it is safe on the clipmap's worker threads; the build is one MultiMesh.
## Trees are blockers for the ground layer too: a flower or a pebble inside a
## trunk is the same collision one layer down. The radius is the renderer's
## (0.22 * the species' trunk width multiplier, the trunk's base radius).
static func _append_tree_blockers(layer, out: Dictionary, blockers: Array) -> void:
	for rec in out["instances"]:
		if int(rec.get("family", -1)) != FAMILY_TREE:
			continue
		var shape: Dictionary = TREE_SHAPE.get(int(rec["species"]), TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
		blockers.append({"dir": rec["dir"], "r": 0.22 * float(shape["trunk_w"])})


## How far each family keeps its centre from a rock's footprint (m). The
## trunk and the boulder are what a player sees intersecting; a pebble may
## rest against a rock, so the stone pad is tight.
const TREE_CLEAR_M: float = 0.55
const DETAIL_CLEAR_M: float = 0.20
const STONE_CLEAR_M: float = 0.05



## Every rock and boulder that can occupy this chunk: the chunk's own plus its
## six neighbours' (a rock bucketed into the next chunk still stands on this
## chunk's border). Face-border cells ask the grid instead of the offset math,
## because their neighbours live on the other face.
static func _rock_blockers(layer, key: int) -> Array:
	var out: Array = []
	var keys: Array = [key]
	var n: int = PropChunk.cells_per_edge(layer.chunk_depth)
	var c: Vector2i = PropChunk.cell_of(key)
	if c.x == 0 or c.y == 0 or c.x + c.y >= n - 1:
		keys = PropChunk.chunks_in_radius(PropChunk.chunk_center_dir(key, layer.chunk_depth),
			PropChunk.chunk_angular_radius(layer.chunk_depth) * 1.5, layer.chunk_depth)
	else:
		var f: int = PropChunk.face_of(key)
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			keys.append(PropChunk.make_key(f, c.x + off.x, c.y + off.y))
	for k in keys:
		_bucket_face_content(layer, PropChunk.face_of(k))
		for rec in layer._rocks_by_chunk.get(k, []):
			out.append({"dir": rec["dir"], "r": TerrainGen.ROCK_RADIUS * float(rec["scale"])})
		for rec in layer._boulders_by_chunk.get(k, []):
			out.append({"dir": rec["dir"], "r": float(rec["radius"])})
		if layer.provider.has_method("rock_field_specs"):
			for s in layer.provider.rock_field_specs(k):
				out.append({"dir": s.dir, "r": TerrainGen.ROCK_RADIUS * float(s.scale)})
	return out



## True when `dir` falls inside a rock footprint plus `pad` metres.
static func _blocked_by_rock(layer, dir: Vector3, blockers: Array, pad: float) -> bool:
	for b in blockers:
		var ang: float = (float(b["r"]) + pad) / layer.radius_m
		if (dir - b["dir"]).length_squared() < ang * ang:
			return true
	return false



static func _derive_stones(layer, key: int, count: int, out: Dictionary, blockers: Array) -> void:
	_append_tree_blockers(layer, out, blockers)
	var rng: RandomNumberGenerator = _chunk_rng(layer, key, "stone")
	var sea: float = layer.provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 2:
		attempts += 1
		var dir: Vector3 = PropChunk.cell_point(key, rng.randf(), rng.randf(), layer.chunk_depth)
		if layer.provider.stone_density(layer.provider.biome_id(dir)) <= 0.0:
			continue
		var h: float = layer.provider.ground_height(dir)
		if h < sea - 0.4:
			continue
		if _in_standing_water(layer, dir, h):
			continue
		if _scatter_refused(layer, dir, "stone") != "":
			continue
		if _blocked_by_rock(layer, dir, blockers, STONE_CLEAR_M):
			continue
		placed += 1
		out["stones"].append({
			"dir": dir, "h": h,
			"scale": rng.randf_range(0.10, 0.34),
			"flat": rng.randf_range(0.45, 0.75),
			"yaw": rng.randf_range(0.0, TAU),
			"shade": 0.30 + 0.16 * rng.randf(),
			"warm": 0.06 * rng.randf(),
		})



static func _derive_trees(layer, key: int, count: int, out: Dictionary, blockers: Array) -> void:
	var rng: RandomNumberGenerator = _chunk_rng(layer, key, "tree")
	var sea: float = layer.provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 3:
		attempts += 1
		var u: float = rng.randf()
		var v: float = rng.randf()
		var dir: Vector3 = PropChunk.cell_point(key, u, v, layer.chunk_depth)
		var bid: int = layer.provider.biome_id(dir)
		if layer.provider.tree_density(bid) <= 0.0:
			continue
		var h: float = layer.provider.ground_height(dir)
		if h < sea - 0.6:
			continue
		if _in_standing_water(layer, dir, h):
			continue
		if _scatter_refused(layer, dir, "tree") != "":
			continue
		if _blocked_by_rock(layer, dir, blockers, TREE_CLEAR_M):
			continue
		var sp: int = layer.provider.species_at(dir)
		var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
		# THE VINE LAW (v7): wood-creeper threads hang from the wet bands'
		# canopies -- JUNGLE dense (2..4), FOREST sparse (0..2), SWAMP mossy
		# (1..3). Pure paint (no collider, no harvest); a dead snag bears none.
		var vine_n: int = 0
		if sp != TerrainGen.TreeSpecies.DEAD_SNAG:
			match bid:
				TerrainGen.BiomeId.JUNGLE:
					vine_n = 2 + (rng.randi() % 3)
				TerrainGen.BiomeId.FOREST:
					vine_n = rng.randi() % 3
				TerrainGen.BiomeId.SWAMP:
					vine_n = 1 + (rng.randi() % 3)
		out["instances"].append({
			"family": FAMILY_TREE, "dir": dir, "h": h, "species": sp,
			"trunk_h": rng.randf_range(1.8, 3.2) * float(shape.get("trunk_mul", 1.0)),
			"crown": rng.randf_range(1.1, 2.0) * float(shape.get("crown_mul", 1.0)),
			"gval": 0.3 + 0.14 * rng.randf(),
			"tint_r": 0.18 + 0.06 * rng.randf(),
			"yaw": rng.randf_range(0.0, TAU),
			"vine_n": vine_n,
		})
		placed += 1



## Detail props: a biome-weighted kind per site, placed on the ground.
## The kind law mirrors the retired streamer's tiers (tufts fill the meadow; the
## wet bands grow mushrooms + mycelium; the dry bands split brush vs ore;
## the shore splits shells vs kelp wrack; the marsh grows cattail; shrub
## bands grow bushes).
static func _derive_details(layer, key: int, count: int, out: Dictionary, blockers: Array) -> void:
	_append_tree_blockers(layer, out, blockers)
	# The site PLACEMENT (and every harvestable kind's params) is anchored:
	# world-seed only, so the drawn prop is the gatherable node across days.
	var rng: RandomNumberGenerator = _chunk_rng(layer, key, "detail", false)
	# The tuft field is the decorative band (grass): it mixes the session
	# salt so the meadow look recombines between days (FIELD-2 split).
	var tuft_rng: RandomNumberGenerator = _chunk_rng(layer, key, "tuft", true)
	var sea: float = layer.provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 3:
		attempts += 1
		var u: float = rng.randf()
		var v: float = rng.randf()
		var dir: Vector3 = PropChunk.cell_point(key, u, v, layer.chunk_depth)
		var bid: int = layer.provider.biome_id(dir)
		if layer.provider.detail_density(bid) <= 0.0:
			continue
		var h: float = layer.provider.ground_height(dir)
		if h < sea - 0.6:
			continue
		var refusal: String = _scatter_refused(layer, dir, "detail")
		var kind: int = _detail_kind(layer, bid, rng)
		if kind < 0:
			continue
		# Round 14: alpine is fully snow-covered (snow_cover >= SNOW_COVER_MAX
		# on every alpine point), so the snow-buried refusal killed every
		# alpine detail -- lichen and stonecrop included. Lichen crusts rock,
		# so it is the ONE detail allowed on snow; road, settlement and
		# structure refusals still hold for it.
		if refusal != "" and not (kind == KIND_LICHEN and refusal == "snow"):
			continue
		if _blocked_by_rock(layer, dir, blockers, DETAIL_CLEAR_M):
			continue
		# THE SHALLOW LAW: standing water drowns a land plant. The marsh's own
		# cattail and the wet bands' mycelium are the plants that BELONG in the
		# shallows, so they stay legal; a flower or a mushroom on a riverbed is
		# flora under a sheet.
		if _in_standing_water(layer, dir, h) and kind != KIND_CATTAIL and kind != KIND_MYCELIUM:
			continue
		if kind == KIND_TUFT:
			# The tuft field is one MultiMesh per chunk (the batch law); each
			# site is a CLUMP (top-10 win 6), not one lone blade.
			_append_tuft_clump(layer, dir, h, bid, out, tuft_rng)
			placed += 1
			continue
		# The stable per-site id (chunk-keyed): the paint and the harvest
		# registration derive it from the SAME cell, so the drawn prop is the
		# gatherable node (the one placement law, both halves).
		var site_id: String = "hs_%d_%d" % [key, placed]
		var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": dir, "h": h,
				"bid": bid, "site_id": site_id}
		match kind:
			KIND_FLOWER:
				rec["stem_h"] = rng.randf_range(0.18, 0.42)
				rec["r_h"] = rng.randf_range(0.05, 0.125)
				rec["pal"] = rng.randi() % 5
				rec["hue"] = rng.randf()
			KIND_MUSHROOM:
				rec["cap_r"] = rng.randf_range(0.08, 0.32)
				rec["stem_h"] = rng.randf_range(0.16, 0.58)
				rec["pal"] = rng.randi() % 4
				rec["hue"] = rng.randf()
			KIND_MYCELIUM:
				rec["patch_r"] = rng.randf_range(0.5, 1.3)
				rec["hue"] = rng.randf()
			KIND_SHELL:
				rec["r_s"] = rng.randf_range(0.05, 0.12)
			KIND_WRACK:
				rec["r_w"] = rng.randf_range(0.25, 0.55)
				rec["tint"] = rng.randf()
			KIND_CATTAIL:
				rec["h_stalk"] = rng.randf_range(0.9, 1.4)
			KIND_BUSH:
				rec["r_b"] = rng.randf_range(0.38, 0.95)
				rec["tint_r"] = 0.18 + 0.16 * rng.randf()
				rec["tint_g"] = 0.36 + 0.18 * rng.randf()
				rec["asp"] = rng.randf_range(0.85, 1.38)
			KIND_ORE:
				rec["r_o"] = rng.randf_range(0.35, 0.7)
			KIND_CACTUS:
				rec["h_c"] = rng.randf_range(1.0, 2.2)
				rec["arms"] = rng.randi() % 3
				rec["tint"] = rng.randf()
			KIND_FERN:
				rec["fronds"] = 5 + rng.randi() % 3
				rec["frond_h"] = rng.randf_range(0.4, 0.9)
				rec["tint"] = rng.randf()
				rec["tilt"] = rng.randf_range(40.0, 58.0)
			KIND_LOG:
				rec["r_l"] = rng.randf_range(0.14, 0.24)
				rec["len"] = rng.randf_range(1.2, 2.6)
				rec["yaw"] = rng.randf_range(0.0, TAU)
				rec["tint"] = rng.randf()
			KIND_REED:
				rec["h_r"] = rng.randf_range(0.7, 1.35)
				rec["n"] = 3 + rng.randi() % 3
				rec["yaw"] = rng.randf_range(0.0, TAU)
				rec["tint"] = rng.randf()
			KIND_STUMP:
				rec["stump_r"] = rng.randf_range(0.20, 0.36)
				rec["stump_h"] = rng.randf_range(0.35, 0.70)
				rec["yaw"] = rng.randf_range(0.0, TAU)
				rec["tint"] = rng.randf()
			KIND_BERRY:
				rec["r_b"] = rng.randf_range(0.32, 0.62)
				rec["h_b"] = rng.randf_range(0.55, 1.05)
				rec["tint"] = rng.randf()
				rec["berry_n"] = 5 + rng.randi() % 5
				rec["yaw"] = rng.randf_range(0.0, TAU)
			KIND_TALLGRASS:
				rec["h_t"] = rng.randf_range(0.65, 1.25)
				rec["n"] = 5 + rng.randi() % 4
				rec["tint"] = rng.randf()
				rec["yaw"] = rng.randf_range(0.0, TAU)
			KIND_PANSCRUB:
				rec["r_b"] = rng.randf_range(0.30, 0.62)
				rec["h_b"] = rng.randf_range(0.45, 0.85)
				rec["tint"] = rng.randf()
				rec["tip_n"] = 4 + rng.randi() % 5
				rec["yaw"] = rng.randf_range(0.0, TAU)
			KIND_LICHEN:
				_append_flora_record(layer, kind, rng, rec)
			KIND_MARISCO:
				rec["h_m"] = rng.randf_range(0.85, 1.50)
				rec["tint"] = rng.randf()
				rec["n"] = 4 + rng.randi() % 4
				rec["yaw"] = rng.randf_range(0.0, TAU)
			KIND_WILDFLOWER:
				_append_flora_record(layer, kind, rng, rec)
			KIND_DRYGRASS, KIND_BROADLEAF, KIND_PINESAPLING:
				_append_flora_record(layer, kind, rng, rec)
			_:
				rec["scale"] = rng.randf_range(0.7, 1.6)
				rec["yaw"] = rng.randf_range(0.0, TAU)
		out["instances"].append(rec)
		placed += 1
		if kind == KIND_WILDFLOWER and (bid == TerrainGen.BiomeId.GRASSLAND \
				or bid == TerrainGen.BiomeId.SAVANNA or bid == TerrainGen.BiomeId.ALPINE_MEADOW):
			# Top-10 win 6: a ladder wildflower site grows a companion patch so
			# one site reads as a small drift.
			placed += _append_wildflower_companion(layer, rec, out, rng, blockers, sea)



## A tuft CLUMP (top-10 win 6): one tall centre tuft (0.95-1.40) plus 1-3
## shorter rim tufts 0.36-0.86 m out on the tangent plane, shrinking with
## reach so each clump reads as a tussock instead of a field of identical
## single blades. Lush wet biomes get the fuller 3-4 member clumps, the dry
## bands the 2-3 member ones. Deterministic from `tuft_rng` (the salted
## decorative stream); every rim tuft samples ground_height at its OWN dir
## and is skipped when it would stand in water. Paint only: tufts are never
## harvested, so no site_id is minted.
static func _append_tuft_clump(layer, dir: Vector3, h: float, bid: int, out: Dictionary, rng: RandomNumberGenerator) -> void:
	var lush: bool = bid == TerrainGen.BiomeId.FOREST or bid == TerrainGen.BiomeId.JUNGLE \
			or bid == TerrainGen.BiomeId.SWAMP or bid == TerrainGen.BiomeId.GRASSLAND \
			or bid == TerrainGen.BiomeId.ALPINE_MEADOW or bid == TerrainGen.BiomeId.SAVANNA
	var rim_n: int = (2 + rng.randi() % 2) if lush else (1 + rng.randi() % 2)
	out["tufts"].append({"dir": dir, "h": h,
			"scale": rng.randf_range(0.95, 1.40), "yaw": rng.randf_range(0.0, TAU),
			"clump_n": rim_n + 1})
	var frame: Basis = layer._tangent_basis(dir, 0.0)
	var sea: float = layer.provider.sea_level()
	var base_ang: float = rng.randf_range(0.0, TAU)
	for k in range(rim_n):
		var ang: float = base_ang + TAU * float(k) / float(rim_n) + rng.randf_range(-0.42, 0.42)
		var reach: float = rng.randf_range(0.36, 0.86)
		var side: Vector3 = frame.x * cos(ang) + frame.z * sin(ang)
		var sdir: Vector3 = (dir + side * (reach / layer.radius_m)).normalized()
		var falloff: float = 1.0 - 0.42 * (reach / 0.86)
		var sscale: float = rng.randf_range(0.72, 1.05) * falloff
		var syaw: float = rng.randf_range(0.0, TAU)
		var sh: float = layer.provider.ground_height(sdir)
		if sh < sea - 0.6 or _in_standing_water(layer, sdir, h) or _in_standing_water(layer, sdir, sh):
			continue
		out["tufts"].append({"dir": sdir, "h": sh, "scale": sscale, "yaw": syaw, "clump_n": 0})



## A companion wildflower patch 0.8-1.6 m from a ladder site (same palette
## stop, hue nudged <= 0.06) so one wildflower site reads as a small drift
## (top-10 win 6). Returns 1 when a patch was appended, 0 when the site
## rolled no companion or the spot was refused (water / road / snow / rock).
static func _append_wildflower_companion(layer, base: Dictionary, out: Dictionary, rng: RandomNumberGenerator, blockers: Array, sea: float) -> int:
	if rng.randf() < 0.25:
		return 0
	var dir: Vector3 = base["dir"]
	var frame: Basis = layer._tangent_basis(dir, 0.0)
	var ang: float = rng.randf_range(0.0, TAU)
	var reach: float = rng.randf_range(0.8, 1.6)
	var cdir: Vector3 = (dir + (frame.x * cos(ang) + frame.z * sin(ang)) * (reach / layer.radius_m)).normalized()
	var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": KIND_WILDFLOWER, "dir": cdir, "h": 0.0,
			"bid": int(base.get("bid", -1)), "site_id": "%s_c" % str(base.get("site_id", "hs"))}
	_append_flora_record(layer, KIND_WILDFLOWER, rng, rec)
	rec["pal"] = int(base.get("pal", 0))
	rec["hue"] = fposmod(float(base.get("hue", 0.5)) + rng.randf_range(-0.06, 0.06), 1.0)
	var ch: float = layer.provider.ground_height(cdir)
	if ch < sea - 0.6:
		return 0
	if _scatter_refused(layer, cdir, "detail") != "":
		return 0
	if _blocked_by_rock(layer, cdir, blockers, DETAIL_CLEAR_M):
		return 0
	if _in_standing_water(layer, cdir, ch):
		return 0
	rec["h"] = ch
	out["instances"].append(rec)
	return 1




## Round-14 flora params (one owner for the ladder record AND the drift
## record): a lichen colony 1.1-2.1 m across with upright stonecrop crests up
## to ~0.9 m, and a wildflower patch 1.1-2.2 m across with 5-8 blooms on
## stems 0.45-0.9 m -- tall enough to clear the grass carpet so the petals
## read from the third-person camera.
static func _append_flora_record(layer, kind: int, rng: RandomNumberGenerator, rec: Dictionary) -> void:
	if kind == KIND_LICHEN:
		rec["r_l"] = rng.randf_range(0.55, 1.05)
		rec["tint"] = rng.randf()
		rec["n"] = 5 + rng.randi() % 4
		rec["yaw"] = rng.randf_range(0.0, TAU)
	elif kind == KIND_WILDFLOWER:
		rec["patch_r"] = rng.randf_range(0.65, 1.25)
		rec["stem_h"] = rng.randf_range(0.55, 1.05)
		rec["bloom_n"] = 6 + rng.randi() % 4
		rec["pal"] = rng.randi() % 4
		rec["hue"] = rng.randf()
		rec["yaw"] = rng.randf_range(0.0, TAU)
	elif kind == KIND_DRYGRASS:
		rec["h_d"] = rng.randf_range(0.60, 1.10)
		rec["n"] = 5 + rng.randi() % 4
		rec["tint"] = rng.randf()
		rec["yaw"] = rng.randf_range(0.0, TAU)
	elif kind == KIND_BROADLEAF:
		rec["h_bl"] = rng.randf_range(0.70, 1.30)
		rec["leaf_n"] = 6 + rng.randi() % 4
		rec["tint"] = rng.randf()
		rec["yaw"] = rng.randf_range(0.0, TAU)
	elif kind == KIND_PINESAPLING:
		rec["h_p"] = rng.randf_range(0.80, 1.40)
		rec["tier_n"] = 4 + rng.randi() % 3
		rec["tint"] = rng.randf()
		rec["yaw"] = rng.randf_range(0.0, TAU)



static func _drift_kinds(layer, bid: int) -> Array:
	return PropLayout._drift_kinds(bid)


static func _drift_kind_for(layer, bid: int) -> int:
	return PropLayout._drift_kind_for(bid)


static func _drift_total_km2(layer, bid: int) -> float:
	return PropLayout._drift_total_km2(bid)


static func _drift_density_km2(layer, kind: int) -> float:
	return PropLayout._drift_density_km2(kind)


static func _pick_drift_kind(layer, kinds: Array, rng: RandomNumberGenerator) -> int:
	return PropLayout._pick_drift_kind(kinds, rng)



## Round 14: the lichen / wildflower DRIFT pass. Decorative colonies at a
## field density, seeded per chunk (world seed only, deterministic). Every
## colony is a normal detail record of KIND_LICHEN or KIND_WILDFLOWER, so the
## near batch paints it with the same builder as the ladder sites. A cell
## that straddles a biome border places each colony by its OWN biome.
## Synchronous drift pass (tests, `derive_fresh`, direct callers): runs the
## one-owner stage to completion and appends its records.
static func _derive_flora_drift(layer, key: int, out: Dictionary, blockers: Array) -> void:
	var st: Dictionary = _drift_begin(layer, key, blockers, false)
	_drift_advance(layer, st, 0)
	for rec in st["drift"]:
		out["instances"].append(rec)



## Fresh staged-prep state for one chunk (RNGs seeded, nothing sampled yet):
## the flora drift records plus the loose-stone batch (skipped when
## `want_stones` is false, the drift-only test caller).
static func _drift_begin(layer, key: int, blockers: Array, want_stones: bool = true) -> Dictionary:
	return {"key": key, "blockers": blockers, "rng": _chunk_rng(layer, key, "flora_drift", false),
		"probed": false, "want": 0, "placed": 0, "attempts": 0,
		"drift": [], "stones": [] if want_stones else null,
		"stone_rng": _chunk_rng(layer, key, "stone"), "stone_probed": not want_stones,
		"stone_want": 0, "stone_placed": 0, "stone_attempts": 0,
		"sea": layer.provider.sea_level()}



## The drift pass loop, resumable: advances until `deadline_us`
## (Time.get_ticks_usec(); <= 0 = run to completion). TRUE when complete.
## The RNG OBJECT carries its state between slices, so a sliced run emits
## the identical record list as the synchronous run.
static func _drift_advance(layer, st: Dictionary, deadline_us: int) -> bool:
	var key: int = int(st["key"])
	if not bool(st["probed"]):
		st["probed"] = true
		# A cell can straddle a biome border: the round-14 steppe sample stood
		# in a cell whose centre is badlands, so a centre-only gate skipped the
		# whole cell's drift. Probe the centre plus the four quadrants instead.
		var probes: Array = [PropChunk.chunk_center_dir(key, layer.chunk_depth),
			PropChunk.cell_point(key, 0.25, 0.25, layer.chunk_depth),
			PropChunk.cell_point(key, 0.75, 0.25, layer.chunk_depth),
			PropChunk.cell_point(key, 0.25, 0.75, layer.chunk_depth),
			PropChunk.cell_point(key, 0.75, 0.75, layer.chunk_depth)]
		var per_km2: float = 0.0
		for probe in probes:
			per_km2 = maxf(per_km2, _drift_total_km2(layer, layer.provider.biome_id(probe)))
		var want: int = 0
		if per_km2 > 0.0:
			var area_km2: float = PropChunk.chunk_area_km2(layer.radius_m, layer.chunk_depth)
			want = _stochastic_count(layer, per_km2 * area_km2 * Quality.mult("detail"),
				_chunk_rng(layer, key, "flora_drift_count", false))
		st["want"] = want
	if int(st["placed"]) < int(st["want"]) and int(st["attempts"]) < int(st["want"]) * 4:
		var rng: RandomNumberGenerator = st["rng"]
		var blockers: Array = st["blockers"]
		var want: int = int(st["want"])
		var sea: float = float(st["sea"])
		var placed: int = int(st["placed"])
		var attempts: int = int(st["attempts"])
		var drift: Array = st["drift"]
		while placed < want and attempts < want * 4:
			if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				break
			attempts += 1
			var dir: Vector3 = PropChunk.cell_point(key, rng.randf(), rng.randf(), layer.chunk_depth)
			var bid: int = layer.provider.biome_id(dir)
			var kinds: Array = _drift_kinds(layer, bid)
			if kinds.is_empty():
				continue
			var kind: int = _pick_drift_kind(layer, kinds, rng)
			if kind < 0:
				continue
			var h: float = layer.provider.ground_height(dir)
			if h < sea - 0.6:
				continue
			var refusal: String = _scatter_refused(layer, dir, "detail")
			if refusal != "" and not (kind == KIND_LICHEN and refusal == "snow"):
				continue
			if _blocked_by_rock(layer, dir, blockers, DETAIL_CLEAR_M):
				continue
			if _in_standing_water(layer, dir, h):
				continue
			var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": dir, "h": h,
					"bid": bid, "site_id": "fd_%d_%d" % [key, placed]}
			_append_flora_record(layer, kind, rng, rec)
			drift.append(rec)
			placed += 1
			# WILDFLOWER DRIFTS (top-10 win 6): a wildflower site grows a
			# clustered drift of 2-4 patches (same palette stop, hue nudged
			# <= 0.06) 0.8-2.2 m apart on the tangent plane, capped at the
			# chunk's stochastic count, so meadow bloom reads as colour drifts
			# with bare grass between them instead of a uniform dust. The inner
			# loop runs to completion inside one slice (its rng state and
			# `placed` are plain locals), so a sliced stage resumes identical.
			if kind == KIND_WILDFLOWER and placed < want:
				var cluster_want: int = mini(2 + (rng.randi() % 3), want - placed)
				var base_frame: Basis = layer._tangent_basis(dir, 0.0)
				var base_pal: int = int(rec.get("pal", 0))
				var base_hue: float = float(rec.get("hue", 0.5))
				for ci in range(cluster_want):
					var cang: float = TAU * float(ci) / float(maxi(cluster_want, 1)) + rng.randf_range(-0.5, 0.5)
					var creach: float = rng.randf_range(0.8, 2.2)
					var cdir: Vector3 = (dir + (base_frame.x * cos(cang) + base_frame.z * sin(cang)) * (creach / layer.radius_m)).normalized()
					var crec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": cdir, "h": 0.0,
							"bid": bid, "site_id": "fd_%d_%d" % [key, placed]}
					_append_flora_record(layer, kind, rng, crec)
					crec["pal"] = base_pal
					crec["hue"] = fposmod(base_hue + rng.randf_range(-0.06, 0.06), 1.0)
					var ch2: float = layer.provider.ground_height(cdir)
					if ch2 < sea - 0.6:
						continue
					if _scatter_refused(layer, cdir, "detail") != "":
						continue
					if _blocked_by_rock(layer, cdir, blockers, DETAIL_CLEAR_M):
						continue
					if _in_standing_water(layer, cdir, ch2):
						continue
					crec["h"] = ch2
					drift.append(crec)
					placed += 1
		st["placed"] = placed
		st["attempts"] = attempts
		if placed < want and attempts < want * 4:
			return false
	if st["stones"] == null:
		return true
	# Loose stones: the same one-owner loop as `_derive_stones`, sliced inside
	# the same budget (a spawn chunk has ~140 stones -> ~30 ms). The staged
	# loop runs without the rock list; rocks and trees are filtered at consume.
	if not bool(st["stone_probed"]):
		st["stone_probed"] = true
		var sw: int = 0
		if layer.provider.has_method("stone_density"):
			var cbid: int = layer.provider.biome_id(PropChunk.chunk_center_dir(key, layer.chunk_depth))
			var area_s: float = PropChunk.chunk_area_km2(layer.radius_m, layer.chunk_depth)
			sw = _stochastic_count(layer, layer.provider.stone_density(cbid) * Quality.mult("stone") * area_s,
				_chunk_rng(layer, key, "scount"))
		st["stone_want"] = sw
	var swant: int = int(st["stone_want"])
	if swant > 0:
		var srng: RandomNumberGenerator = st["stone_rng"]
		var ssea: float = float(st["sea"])
		var sblock: Array = st["blockers"]
		var splaced: int = int(st["stone_placed"])
		var sattempts: int = int(st["stone_attempts"])
		var stones: Array = st["stones"]
		while splaced < swant and sattempts < swant * 2:
			if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				break
			sattempts += 1
			var dir: Vector3 = PropChunk.cell_point(key, srng.randf(), srng.randf(), layer.chunk_depth)
			if layer.provider.stone_density(layer.provider.biome_id(dir)) <= 0.0:
				continue
			var h: float = layer.provider.ground_height(dir)
			if h < ssea - 0.4:
				continue
			if _in_standing_water(layer, dir, h):
				continue
			if _scatter_refused(layer, dir, "stone") != "":
				continue
			if _blocked_by_rock(layer, dir, sblock, STONE_CLEAR_M):
				continue
			splaced += 1
			stones.append({
				"dir": dir, "h": h,
				"scale": srng.randf_range(0.10, 0.34),
				"flat": srng.randf_range(0.45, 0.75),
				"yaw": srng.randf_range(0.0, TAU),
				"shade": 0.30 + 0.16 * srng.randf(),
				"warm": 0.06 * srng.randf(),
			})
		st["stone_placed"] = splaced
		st["stone_attempts"] = sattempts
		return splaced >= swant or sattempts >= swant * 2
	return true



## Advance the staged drift for `key` inside the caller's deadline. TRUE
## when the chunk's drift records are ready in `_drift_ready` (the staged
## state moves there and `_derive_chunk` consumes it, or an empty list when
## the cell grows no drift).
static func _drift_step(layer, key: int, deadline_us: int) -> bool:
	if layer._drift_ready.has(key):
		return true
	var st: Dictionary = layer._drift_stage.get(key, {})
	if st.is_empty():
		if layer._drift_stage.size() >= _DRIFT_STAGE_CAP:
			# Evict an abandoned stage (a stale prefetch target), never the
			# chunk the build queue is waiting on.
			var protected: int = int(layer._build_queue[0]) if not layer._build_queue.is_empty() else -1
			for sk in layer._drift_stage.keys():
				if int(sk) != protected:
					layer._drift_stage.erase(sk)
					break
		st = _drift_begin(layer, key, [])
		layer._drift_stage[key] = st
	if not _drift_advance(layer, st, deadline_us):
		return false
	layer._drift_stage.erase(key)
	layer._drift_ready[key] = {"drift": st["drift"], "stones": st["stones"] if st["stones"] != null else []}
	if layer._drift_ready.size() > _DRIFT_READY_CAP:
		layer._drift_ready.erase(layer._drift_ready.keys()[0])
	return true



## The detail kind for a biome (mirrors the retired streamer's tier ladder).
static func _detail_kind(layer, bid: int, rng: RandomNumberGenerator) -> int:
	# A world may own the biome->kind law (BiomeBand family dispatch); the
	# provider returns -2 to defer to this built-in main-world ladder.
	if layer.provider != null and layer.provider.has_method("detail_kind"):
		var owned: int = layer.provider.detail_kind(bid, rng)
		if owned != -2:
			return owned
	match bid:
		TerrainGen.BiomeId.SHORE:
			var r: float = rng.randf()
			if r < 0.44:
				return KIND_SHELL
			if r < 0.57:
				return KIND_WRACK
			if r < 0.68:
				return KIND_REED
			if r < 0.86:
				return KIND_MARISCO
			return -1  # bare sand
		TerrainGen.BiomeId.SWAMP:
			var fs: float = rng.randf()
			if fs < 0.13:
				return KIND_MUSHROOM
			if fs < 0.21:
				return KIND_MYCELIUM
			if fs < 0.33:
				return KIND_CATTAIL
			if fs < 0.45:
				return KIND_REED
			if fs < 0.60:
				return KIND_BROADLEAF
			if fs < 0.72:
				return KIND_BUSH
			if fs < 0.84:
				return KIND_TUFT
			if fs < 0.92:
				return KIND_BROADLEAF
			return KIND_REED
		TerrainGen.BiomeId.FOREST:
			var ff: float = rng.randf()
			if ff < 0.12:
				return KIND_MUSHROOM
			if ff < 0.19:
				return KIND_MYCELIUM
			if ff < 0.29:
				return KIND_BUSH
			if ff < 0.38:
				return KIND_FERN
			if ff < 0.44:
				return KIND_LOG
			if ff < 0.50:
				return KIND_FLOWER
			if ff < 0.55:
				return KIND_STUMP
			if ff < 0.61:
				return KIND_BERRY
			if ff < 0.67:
				return KIND_TALLGRASS
			if ff < 0.81:
				return KIND_TUFT
			if ff < 0.87:
				return KIND_FERN
			if ff < 0.93:
				return KIND_FLOWER
			if ff < 0.97:
				return KIND_TALLGRASS
			return KIND_BERRY
		TerrainGen.BiomeId.JUNGLE:
			var fj: float = rng.randf()
			if fj < 0.10:
				return KIND_MUSHROOM
			if fj < 0.16:
				return KIND_MYCELIUM
			if fj < 0.24:
				return KIND_BUSH
			if fj < 0.32:
				return KIND_FERN
			if fj < 0.37:
				return KIND_LOG
			if fj < 0.42:
				return KIND_FLOWER
			if fj < 0.46:
				return KIND_STUMP
			if fj < 0.51:
				return KIND_BERRY
			if fj < 0.56:
				return KIND_TALLGRASS
			if fj < 0.78:
				return KIND_BROADLEAF
			if fj < 0.89:
				return KIND_TUFT
			if fj < 0.94:
				return KIND_TALLGRASS
			if fj < 0.97:
				return KIND_FERN
			return KIND_FLOWER
		TerrainGen.BiomeId.TAIGA:
			var fg: float = rng.randf()
			if fg < 0.09:
				return KIND_MUSHROOM
			if fg < 0.15:
				return KIND_MYCELIUM
			if fg < 0.22:
				return KIND_BUSH
			if fg < 0.28:
				return KIND_FERN
			if fg < 0.33:
				return KIND_LOG
			if fg < 0.37:
				return KIND_FLOWER
			if fg < 0.41:
				return KIND_STUMP
			if fg < 0.46:
				return KIND_BERRY
			if fg < 0.52:
				return KIND_TALLGRASS
			if fg < 0.74:
				return KIND_PINESAPLING
			if fg < 0.87:
				return KIND_TUFT
			if fg < 0.93:
				return KIND_PINESAPLING
			if fg < 0.97:
				return KIND_FERN
			return KIND_FLOWER
		TerrainGen.BiomeId.DESERT:
			var fd: float = rng.randf()
			if fd < 0.26:
				return KIND_CACTUS
			if fd < 0.46:
				return KIND_PANSCRUB
			if fd < 0.50:
				return KIND_PANSCRUB
			if fd < 0.62:
				return KIND_TUFT
			if fd < 0.70:
				return KIND_PANSCRUB
			return KIND_ORE
		TerrainGen.BiomeId.BADLANDS:
			var fb: float = rng.randf()
			if fb < 0.18:
				return KIND_CACTUS
			if fb < 0.40:
				return KIND_PANSCRUB
			if fb < 0.48:
				return KIND_TUFT
			if fb < 0.62:
				return KIND_DRYGRASS
			if fb < 0.72:
				return KIND_PANSCRUB
			return KIND_ORE
		TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.ALPINE:
			var ft: float = rng.randf()
			if ft < 0.16:
				return KIND_TUFT
			if ft < 0.48:
				return KIND_LICHEN
			if ft < 0.64:
				return KIND_TALLGRASS
			if ft < 0.80:
				return KIND_LICHEN
			return KIND_ORE
		TerrainGen.BiomeId.STEPPE:
			var fsp: float = rng.randf()
			if fsp < 0.12:
				return KIND_TUFT
			if fsp < 0.44:
				return KIND_LICHEN
			if fsp < 0.58:
				return KIND_TALLGRASS
			if fsp < 0.74:
				return KIND_DRYGRASS
			if fsp < 0.88:
				return KIND_LICHEN
			return KIND_ORE
		TerrainGen.BiomeId.GRASSLAND:
			var fg2: float = rng.randf()
			if fg2 < 0.035:
				return KIND_LOG
			if fg2 < 0.09:
				return KIND_FLOWER
			if fg2 < 0.26:
				return KIND_WILDFLOWER
			if fg2 < 0.29:
				return KIND_STUMP
			if fg2 < 0.33:
				return KIND_BERRY
			if fg2 < 0.50:
				return KIND_TALLGRASS
			if fg2 > 0.90:
				return KIND_BUSH
			if fg2 < 0.68:
				return KIND_TUFT
			if fg2 < 0.80:
				return KIND_FLOWER
			return KIND_WILDFLOWER
		TerrainGen.BiomeId.SAVANNA:
			var fsv: float = rng.randf()
			if fsv < 0.05:
				return KIND_FLOWER
			if fsv < 0.25:
				return KIND_WILDFLOWER
			if fsv < 0.47:
				return KIND_DRYGRASS
			if fsv < 0.50:
				return KIND_STUMP
			if fsv < 0.53:
				return KIND_BERRY
			if fsv < 0.64:
				return KIND_TALLGRASS
			if fsv > 0.90:
				return KIND_BUSH
			if fsv < 0.74:
				return KIND_TUFT
			if fsv < 0.82:
				return KIND_WILDFLOWER
			return KIND_DRYGRASS
		TerrainGen.BiomeId.ALPINE_MEADOW:
			var fv: float = rng.randf()
			if fv < 0.06:
				return KIND_FLOWER
			if fv < 0.24:
				return KIND_WILDFLOWER
			if fv < 0.27:
				return KIND_STUMP
			if fv < 0.30:
				return KIND_BERRY
			if fv < 0.42:
				return KIND_TALLGRASS
			if fv > 0.90:
				return KIND_BUSH
			if fv < 0.62:
				return KIND_TUFT
			if fv < 0.76:
				return KIND_FLOWER
			return KIND_WILDFLOWER
	return -1



## Bucket a face's fixed rock/boulder specs into their chunks (once per
## face). Each spec lands in the chunk containing its direction, so the
## chunk grid stays the addressing truth and no prop is duplicated.
static func _bucket_face_content(layer, face: int) -> void:
	if layer._rocks_faces_done.has(face):
		return
	layer._rocks_faces_done[face] = true
	var sea: float = layer.provider.sea_level()
	var face_acc: int = layer._face_acc(face)
	var rock_i: int = 0
	for s in layer.provider.rock_specs(face):
		var d: Vector3 = s.dir
		var h: float = layer.provider.ground_height(d)
		if h < sea - 0.6:
			continue
		if _in_standing_water(layer, d, h):
			continue
		if _scatter_refused(layer, d, "rock") != "":
			continue
		var k: int = PropChunk.chunk_for_dir(d, layer.chunk_depth)
		if not layer._rocks_by_chunk.has(k):
			layer._rocks_by_chunk[k] = []
		var rec: Dictionary = {"family": FAMILY_ROCK, "dir": d, "h": h,
				"scale": s.scale, "yaw": s.yaw, "face": face}
		_scree_for(layer, rec, face_acc, rock_i, d, h, float(s.scale))
		layer._rocks_by_chunk[k].append(rec)
		rock_i += 1
	var boulder_i: int = 0
	for b in layer.provider.boulder_specs(face):
		var d2: Vector3 = b.dir
		var h2: float = layer.provider.ground_height(d2)
		if h2 < sea - 0.6:
			continue
		if _in_standing_water(layer, d2, h2):
			continue
		if _scatter_refused(layer, d2, "boulder") != "":
			continue
		var k2: int = PropChunk.chunk_for_dir(d2, layer.chunk_depth)
		if not layer._boulders_by_chunk.has(k2):
			layer._boulders_by_chunk[k2] = []
		var rec2: Dictionary = {"family": FAMILY_BOULDER, "dir": d2, "h": h2,
				"radius": b.radius, "yaw": b.yaw, "face": face}
		_collar_for(layer, rec2, face_acc, boulder_i, d2, float(b.radius))
		layer._boulders_by_chunk[k2].append(rec2)
		boulder_i += 1



## The scree collar (v7): in the rocky bands (alpine/tundra/badlands) each
## rock drops a seeded 2..4-rubble collar on its rim. Pure paint -- no
## walk-cap change (the rubble sits below the cap the rock already raises).
## Computed once per rock at bucket time (deterministic from the face seed).
static func _scree_for(layer, rec: Dictionary, face_acc: int, rock_i: int, dir: Vector3, h: float, scale: float) -> void:
	var bid: int = layer.provider.biome_id(dir)
	if bid != TerrainGen.BiomeId.ALPINE and bid != TerrainGen.BiomeId.TUNDRA \
			and bid != TerrainGen.BiomeId.BADLANDS:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = (face_acc * 131 + rock_i * 7 + 3) % 9007199254740991
	var rock_r: float = layer.radius_m + layer.ground_lift + h + TerrainGen.ROCK_EMBED
	var n: int = rng.randi_range(2, 4)
	var out: Array = []
	for _k in range(n):
		var hint: Vector3 = Vector3(0, 1, 0) if absf(dir.dot(Vector3(0, 1, 0))) < 0.9 else Vector3(1, 0, 0)
		var axis: Vector3 = dir.cross(hint).normalized()
		var sdir: Vector3 = dir.rotated(axis, \
				(TerrainGen.ROCK_RADIUS * scale * (1.25 + 0.4 * rng.randf())) / maxf(rock_r, 1.0) \
				+ rng.randf_range(0.0, 0.03)).normalized()
		out.append({"dir": sdir, "r": TerrainGen.ROCK_RADIUS * rng.randf_range(0.22, 0.45)})
	rec["scree"] = out



## The boulder rim collar (v7): 1-2 small rocks decorate a boulder's base.
## Decorative only -- the walk-over caps already cover the ring.
static func _collar_for(layer, rec: Dictionary, face_acc: int, boulder_i: int, dir: Vector3, radius: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = (face_acc * 257 + boulder_i * 13 + 5) % 9007199254740991
	var boulder_r: float = layer.radius_m + layer.ground_lift + radius * 0.28
	var n: int = rng.randi_range(1, 2)
	var out: Array = []
	for _k in range(n):
		var hint: Vector3 = Vector3(0, 1, 0) if absf(dir.dot(Vector3(0, 1, 0))) < 0.9 else Vector3(1, 0, 0)
		var axis: Vector3 = dir.cross(hint).normalized()
		var rdir: Vector3 = dir.rotated(axis, \
				(radius * 0.95) / maxf(boulder_r, 1.0) + rng.randf_range(0.0, 0.02)).normalized()
		out.append({"dir": rdir})
	rec["collar"] = out



## Bucket the world's authored deep beds (provider.deep_beds()) into
## chunks: each bed is a per-bed cluster that rides the chunk containing
## its direction. Computed once per face.
static func _bucket_deep_content(layer, face: int) -> void:
	if layer._deep_faces_done.has(face):
		return
	layer._deep_faces_done[face] = true
	if layer.provider == null or not layer.provider.has_method("deep_beds"):
		return
	for bed in layer.provider.deep_beds():
		var d: Vector3 = bed["dir"]
		if PropChunk.face_containing(d) != face:
			continue
		var k: int = PropChunk.chunk_for_dir(d, layer.chunk_depth)
		if not layer._deep_by_chunk.has(k):
			layer._deep_by_chunk[k] = []
		layer._deep_by_chunk[k].append({"family": FAMILY_DEEP, "dir": d,
				"deep_kind": int(bed["kind"]), "bed": int(bed["bed"]),
				"face": face})



## Unbiased stochastic rounding of a non-negative expected count: returns
## floor(x) + 1 with probability frac(x). Average == x.
static func _stochastic_count(layer, x: float, rng: RandomNumberGenerator) -> int:
	if x <= 0.0:
		return 0
	var base: int = int(floor(x))
	var frac: float = x - float(base)
	if rng.randf() < frac:
		base += 1
	return base



## Pin the day-granular decorative salt. A receipt that grades a SALTED family
## (grass, tufts, trees, stones) calls this after configure(): the live salt is
## the UTC day number, so an unpinned count flips red at midnight on a date
## nobody touched. Anchored culture (the detail kinds) derives from the world
## seed alone and needs no pin.
static func pin_decor_salt(layer, salt: int = 0) -> void:
	layer._decor_salt = salt


## A deterministic RNG for one chunk's family stream (SeedChain-derived).
static func _chunk_rng(layer, key: int, family: String, salted: bool = true) -> RandomNumberGenerator:
	var seed_bytes: PackedByteArray = SeedChain.derive_seed([layer.world_seed], "props/%s/%d/%d" % [family, layer.chunk_depth, key])
	var acc: int = 0
	for b in seed_bytes:
		acc = (acc * 131 + b) % 9007199254740991
	var rng := RandomNumberGenerator.new()
	# THE FIELD-2 SPLIT: decorative families (canopies, tufts) mix the
	# session salt so nature recombines between days; anchored culture
	# (the harvestable detail kinds) derives from the world seed alone so
	# depletion/respawn ownership survives a re-stream (salted=false).
	rng.seed = (acc + (layer._decor_salt if salted else 0)) % 9007199254740991
	return rng



## Build one prop instance into the chunk node.
static func _build_instance(layer, inst: Dictionary, node: Node3D, near: bool) -> void:
	var from_index: int = node.get_child_count()
	var family: int = int(inst.get("family", -1))
	match family:
		FAMILY_TREE:
			layer._build_tree(inst, node, near)
		FAMILY_ROCK:
			# A lone rock still paints through the batch law (one instance), so a
			# caller that skipped the chunk-level collection cannot drop it.
			layer._build_rock_batch([inst], node)
		FAMILY_BOULDER:
			layer._build_boulder(inst, node)
		FAMILY_DETAIL:
			layer._build_detail(inst, node)
		FAMILY_DEEP:
			layer._build_deep_bed(inst, node, near)
	_cull_since(layer, node, from_index, PropLayout.cull_reach_m(family))



## Stamp the draw-call cull on every MeshInstance3D a builder just added under
## `node`. `from_index` is the child count BEFORE the build, so a builder that
## added nothing costs nothing. A MultiMeshInstance3D is deliberately skipped:
## one draw already covers the whole batch.
static func _cull_since(layer, node: Node3D, from_index: int, reach_m: float) -> void:
	if reach_m <= 0.0 or node == null:
		return
	var stack: Array[Node] = []
	for i in range(from_index, node.get_child_count()):
		stack.append(node.get_child(i))
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MultiMeshInstance3D:
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.visibility_range_end <= 0.0 or mi.visibility_range_end > reach_m:
				mi.visibility_range_end = reach_m
				mi.visibility_range_end_margin = CULL_END_MARGIN_M
		for c in n.get_children():
			stack.append(c)



## SINGLE-DETAIL PLACEABLE PATH (issue #341): the 23 per-instance builders
## (`_build_detail` -> `_build_flower` .. `_build_pinesapling`) are the law for
## placing ONE detail outside the chunk scatter -- a biome-landmark sprig, a
## quest prop, a hand-placed garnish. `_build_chunk` batches the scattered
## thousands through `_build_detail_batch`; a lone placement comes through
## here, so every per-instance builder has a live caller again. `spec` carries
## `kind` + `dir` (plus optional `h` and per-kind fields); missing fields take
## the same defaults the batch law reads. Returns the built node, or null when
## the spec names no kind / no direction / no parent.
static func place_detail(layer, spec: Dictionary, parent: Node3D = null) -> Node3D:
	var target: Node3D = parent if parent != null else layer._root
	if target == null:
		return null
	var dir_v: Variant = spec.get("dir", Vector3.ZERO)
	if not (dir_v is Vector3):
		return null
	var dir: Vector3 = dir_v as Vector3
	if dir.length_squared() < 0.000001:
		return null
	var kind: int = int(spec.get("kind", -1))
	if kind < 0:
		return null
	var rec: Dictionary = PropLayout.detail_record(kind, dir.normalized(), float(spec.get("h", 0.0)), spec)
	var before: int = target.get_child_count()
	layer._build_detail(rec, target)
	# The cull is stamped BEFORE the fold, so the fold's group state carries it
	# (a fern's 5 fronds and a cactus's trunk+arms share parent, material and
	# cull range: they fold into one culled draw; the wrapper node stays).
	_cull_since(layer, target, before, DETAIL_CULL_M)
	if target.get_child_count() <= before:
		return null
	var built: Node3D = target.get_child(target.get_child_count() - 1) as Node3D
	if built != null:
		DressMerge.merge_under(built)
	return built



## The detail seat radial: the drawn surface (radius + ground_lift) plus the
## site height and an authored vertical offset. One owner for the formula, so
## the batch builder and the receipts cannot drift apart.
static func detail_seat_radial(layer, h: float, offset: float = 0.0) -> float:
	return layer.radius_m + layer.ground_lift + h + offset
