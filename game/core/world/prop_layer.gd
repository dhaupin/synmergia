## PropLayer -- the renderer-agnostic, chunk-addressed prop system
## (labs/prd-clipmap.md section 9).
##
## The clipmap draws the ground MESH and nothing else; every prop law lived
## only in the legacy streamer, addressed by icosa FACE. This layer is a
## THIRD system, independent of any renderer, addressed by a stable prop
## CHUNK (`PropChunk`): a chunk is a PURE FUNCTION of `(world_seed, key)`, so
## its content re-derives byte-identically everywhere, caches in an LRU, and
## streams around every viewer. The clipmap, the retired streamer, the underworld, and
## the moon all consume this one layer.
##
## The layer owns three things and nothing else:
##   1. DERIVE  -- `_derive_chunk(key)` -> an ordered list of prop instances,
##      pure, off the main thread: R5 runs the drift pass and the chunk compute
##      as WorkerThreadPool jobs (`gen_worker.gd`); the main thread polls the
##      finished records, merges them into the cache and never derives on a
##      real per-frame tick.
##   2. CACHE   -- an LRU keyed by chunk key so overlapping viewers share one
##      derive.
##   3. APPLY   -- build the chunk's scene nodes (near: real Node3D + colliders
##      + harvest; far: batched MultiMesh), budgeted per frame so no frame
##      stalls.
##
## It reads the ground through a `GroundProvider`, never `TerrainGen`
## directly, so any globe can back it. It never touches the mesh renderer.
extends RefCounted

const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const SeedChain = preload("res://core/frame/kv/seed_chain.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const MarkovScript = preload("res://core/frame/srv/markov.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
const GenWorker = preload("res://core/world/gen_worker.gd")
## The foliage wind shader (data/shaders/foliage_wind.gdshader): one vertex
## sway law shared by the grass carpet, the tuft field and the tree canopies.
const FoliageWindShader = preload("res://data/shaders/foliage_wind.gdshader")

## T143: the grass-carpet layer shader (zero-texture, same wind constants).
const GrassBladeShader = preload("res://data/shaders/grass_blade.gdshader")

## T108: the authored prop layout law lives in core/world/prop_layout.gd (the
## R6 module-split pattern, after scenes/worlds/terrain_layout.gd): families,
## detail kinds, drift tables, the tree shape table, the draw-call cull reach
## and the detail record defaults are DEFINED there. This file re-exports every
## constant and keeps a thin wrapper for every moved function, so every caller
## and test is unchanged.
const PropLayout = preload("res://core/world/prop_layout.gd")
## T109: the streaming engine and the scene builders live in two
## modules; this file keeps the state and a thin wrapper for every
## function (the facade pattern of T108's prop_layout.gd).
const PropStream = preload("res://core/world/prop_stream.gd")
const PropBuilders = preload("res://core/world/prop_builders.gd")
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
const LICHEN_DRIFT_KM2: float = PropLayout.LICHEN_DRIFT_KM2
const WILDFLOWER_DRIFT_KM2: float = PropLayout.WILDFLOWER_DRIFT_KM2
const DRYGRASS_DRIFT_KM2: float = PropLayout.DRYGRASS_DRIFT_KM2
const BROADLEAF_DRIFT_KM2: float = PropLayout.BROADLEAF_DRIFT_KM2
const PINESAPLING_DRIFT_KM2: float = PropLayout.PINESAPLING_DRIFT_KM2

## The drift pass samples terrain per colony (~0.2 ms each; ~100 ms for a
## full chunk), so the streaming build derives it in TIME SLICES inside the
## frame budget instead of inside one `_build_chunk` (probe_clipmap G5: a
## per-tick hitch under 40 ms). The candidate loop is the same one-owner loop
## either way; a slice saves the RNG object state, so the records are
## identical to the synchronous pass.
const DRIFT_SLICE_MS: int = 4
const PREFETCH_DRIFT_MS: int = 2
const _DRIFT_READY_CAP: int = 64
const _DRIFT_STAGE_CAP: int = 4

## T109: constants that stayed with the moved streaming/builder functions keep
## their PropLayer names so subclasses and probes resolve them as before.
const WATER_MARGIN: float = PropStream.WATER_MARGIN
const TREE_CLEAR_M: float = PropStream.TREE_CLEAR_M
const DETAIL_CLEAR_M: float = PropStream.DETAIL_CLEAR_M
const STONE_CLEAR_M: float = PropStream.STONE_CLEAR_M
const ROCK_DETAIL_SHADER_PATH: String = PropBuilders.ROCK_DETAIL_SHADER_PATH
const REED_RIPPLE_SHADER_PATH: String = PropBuilders.REED_RIPPLE_SHADER_PATH

const FAMILY_DEEP: int = PropLayout.FAMILY_DEEP
## Deep-bed tuning: respawn windows, the seat embed and the gather reach.
## THE FLOOR SEAT (2026-12-22): a bed sits on the DRAWN sea floor, never at a
## fixed depth below the waterline. The retired streamer rooted the shelf at
## sea_r - 38 m and the trench at sea_r - 54 m, but the authored chart sites
## carry only 3.5-12.4 m of water (the deepest sea floor on the planet is
## ~14.8 m), so every garden sat 13-33 m under the terrain. Each part now
## seats on its own `_deep_floor_r(dir)`; the harvest band follows the
## plant's own floor depth (a body may gather from up to
## DEEP_GATHER_REACH_M above the bed, and never from below the seat slack).
const DEEP_KELP_RESPAWN: float = 420.0
const DEEP_PEARL_RESPAWN: float = 900.0
const DEEP_SEAT_EMBED_M: float = 0.2
const DEEP_GATHER_REACH_M: float = 6.0
const DEEP_GATHER_SLACK_M: float = 1.0

## Per-frame build budget (ms) -- the clipmap's own L3 law.
const BUILD_BUDGET_MS: int = 3

## The grass carpet's per-chunk ceiling: even a very dense biome caps its
## blades per chunk so the derive stays bounded (the near view still reads
## as a carpet; the far view never pays for it).
const GRASS_PER_CHUNK_CAP: int = PropStream.GRASS_PER_CHUNK_CAP

## Near/far split: chunks within this many meters of the viewer build real
## nodes (colliders, harvest); beyond, batched MultiMesh; beyond
## `_load_radius`, not built at all. A 1.6 km load radius keeps the near
## view full (grassland ~9 trees/km2 -> ~40 trees) without a huge chunk set.
const TREE_SHAPE := PropLayout.TREE_SHAPE

static func _tree_lobes(shape: Dictionary) -> Array:
	return PropLayout._tree_lobes(shape)

static func _tree_max_dy(lobes: Array) -> float:
	return PropLayout._tree_max_dy(lobes)

static func _tree_variant(inst: Dictionary) -> int:
	return PropLayout._tree_variant(inst)

static func _tree_variant_lobes(shape: Dictionary, variant: int) -> Array:
	return PropLayout._tree_variant_lobes(shape, variant)

static func _tree_lobe_color(inst: Dictionary, shape: Dictionary, dy: float, max_dy: float) -> Color:
	return PropLayout._tree_lobe_color(inst, shape, dy, max_dy)

static func _tree_lobe_vertex_color(dy: float, max_dy: float) -> Color:
	return PropLayout._tree_lobe_vertex_color(dy, max_dy)

static func _tree_base_color(inst: Dictionary, shape: Dictionary) -> Color:
	return PropLayout._tree_base_color(inst, shape)


const NEAR_RADIUS_M: float = 220.0

## The grass carpet's band. Grass is the one family whose value is purely
## near-field (a blade at 400 m is sub-pixel), and it is the one family cheap
## enough to be dense: once the sector cache is warm a blade costs <1 us. So
## the carpet is derived only for chunks whose centre is inside GRASS_NEAR_M
## and dropped past GRASS_KEEP_M, instead of paying for 110 chunks of blades
## nobody can see.
const GRASS_NEAR_M: float = 260.0
const GRASS_KEEP_M: float = 320.0
## Per-tick blade-placement budget (the clipmap's L3 law): a carpet that has
## to sample cold ground is spread over frames, never one stalled tick.
const GRASS_BUDGET_MS: float = 3.0
## The first slice's blades are drawn as soon as the carpet reads as grass,
## then replaced by the finished one (bounded: at most one rebuild).
const GRASS_PARTIAL_MIN: int = 150

const DETAIL_CULL_M: float = PropLayout.DETAIL_CULL_M
const STONE_CULL_M: float = PropLayout.STONE_CULL_M
const TREE_CULL_M: float = PropLayout.TREE_CULL_M
const DEEP_CULL_M: float = PropLayout.DEEP_CULL_M
const CULL_END_MARGIN_M: float = PropLayout.CULL_END_MARGIN_M

## The quality band this client runs (data/quality/*.tres, installed by
## DataService). Preloaded rather than referenced by class_name so a
## script-mode probe resolves it without the global class registry.
const Quality = preload("res://core/world/quality_tier.gd")

var provider                # GroundProvider
var world_seed: PackedByteArray
var radius_m: float = 20000.0
## The renderer's draw lift above the ground law. The clipmap draws its mesh
## at `radius + draw_lift + height`, so a prop seated on the law would sink by
## exactly this much. The clipmap sets this from its own `draw_lift`; a
## renderer that draws on the law leaves it 0.
var ground_lift: float = 0.0
## World-space planet centre for the rock detail shader's radial laws (moss
## on radial-up faces, the wet base band above the sea surface). The layer
## root sits at the planet centre (0,0,0) unless a floating-origin shift moved
## it; the clipmap's set_planet_center mirrors its centre here.
var planet_center: Vector3 = Vector3.ZERO
var chunk_depth: int = PropChunk.DEFAULT_DEPTH
var _root: Node3D           # the layer's scene parent (set by the renderer)
var _salt: int = 0          # the decorative session salt (FIELD-2 split)

var _cache: Dictionary = {}       # key -> derived chunk data
var _cache_order: Array = []      # LRU order (oldest first)
var _cache_cap: int = 4096
var _built: Dictionary = {}       # key -> Node3D (the built chunk node)
var _built_order: Array = []      # streaming order
var _build_queue: Array = []      # keys awaiting build (nearest first)
var _near_flags: Dictionary = {}  # key -> built as near nodes (colliders/harvest forms)
var _promote_queue: Array = []    # far-built keys the viewer walked into
var _grass_jobs: Dictionary = {}   # key -> resumable near-field carpet
## T160: key -> the chunk's ground lattice {dirs, buf, near, mixed, wk, ak}.
## It is a pure property of the chunk key and the provider, so it is derived
## once and reused by every viewer (the band test reads it too).
var _grass_lat_cache: Dictionary = {}
## T143: the viewer direction the grass band last streamed for. Blade
## placement measures its distance falloff and near-viewer size against it;
## Vector3.ZERO (direct probe calls that never ran the band) means "no
## viewer-dependent falloff", so a carpet built by a probe still fills the
## chunk under the legacy law.
var _grass_viewer: Vector3 = Vector3.ZERO
## One cache for every per-chunk child a band may ask for ("Grass", "Details",
## ...). The per-frame band used to walk each chunk's node with
## get_node_or_null; this answers from the dict the installer already filled.
var _chunk_nodes: Dictionary = {}  # key -> { child_name: Node }
var _load_radius: float = 1600.0
var _unload_radius: float = 1900.0
var _last_center: Vector3 = Vector3.ZERO
var _scan_center: Vector3 = Vector3.ZERO
var _recenter_m: float = 120.0
var _decor_salt: int = 0

# The shared prop mesh registry (quantized-key dedup, the retired streamer's law).
var _mesh_registry: Dictionary = {}

# Rocks + boulders are PER-FACE fixed content (TerrainGen.rock_specs /
# boulder_specs), bucketed into chunks lazily: the first time a chunk near a
# face is derived, that face's specs are computed once and each spec is
# assigned to the chunk containing its direction. Same specs the retired streamer
# used, so parity holds; the chunk grid stays the addressing truth.
var _rocks_by_chunk: Dictionary = {}
var _boulders_by_chunk: Dictionary = {}
var _rocks_faces_done: Dictionary = {}

# Deep beds are per-face authored content (provider.deep_beds()), bucketed
# into chunks the same way rocks/boulders are.
var _deep_by_chunk: Dictionary = {}
var _deep_faces_done: Dictionary = {}
# Beds already registered this session (a chunk reload must NOT reset the
# service's depletion book -- register once per bed, ever).
var _deep_registered: Dictionary = {}

# Land harvestables (mushrooms / ore / bushes) already registered this
# session, keyed by node id -- a chunk reload must not re-register.
var _land_registered: Dictionary = {}

# Predictive prefetch (the canonical read side): a Markov model of the
# viewer's chunk-to-chunk movement warms the cell it is heading into
# BEFORE arrival, so props are ready and the build queue is empty on
# crossing. Off by default; a consumer enables it via enable_prefetch().
var _markov = null
var _prefetch_enabled: bool = false
var _prefetch_viewer_id: String = ""
var _prefetched: Dictionary = {}   # diagnostic: cells warmed this session (bounded)
const _PREFETCH_LOG_CAP: int = 512

# Staged flora drift (round 14): `_drift_stage[key]` is a drift pass paused
# mid-loop inside the frame budget, `_drift_ready[key]` is its finished
# record list waiting for `_derive_chunk` to consume it.
var _drift_stage: Dictionary = {}
var _drift_ready: Dictionary = {}

## R5 async derive: pure drift + chunk compute jobs run on WorkerThreadPool
## workers (GenWorker). The main thread only polls finished jobs, merges their
## records into the LRU cache and inserts nodes. `_pump_stamp` is the engine
## frame clock at the last update(): a synchronous loop of update() calls
## inside ONE frame (tests and probes pumping without awaiting a frame) is a
## same-frame pump and keeps the historical budgeted drift slice so the stream
## still progresses deterministically; a real per-frame tick never slices the
## drift on the main thread -- it waits for the worker.
const ASYNC_INFLIGHT_MAX: int = 4
var _worker = null                # GenWorker (lazy; null until the first job)
var _pump_stamp: int = -1         # process + physics frame clock at the last update()
var _same_frame_pump: bool = false
var _async_merged: int = 0        # worker records merged into _cache
var _async_dropped: int = 0       # worker records dropped (key already cached)
var _in_frame_tick: bool = false  # the current update() is a real per-frame tick
var _prefetch_pending: Dictionary = {}  # predicted keys submitted to the worker




## -- T109 facade wrappers: prop_stream.gd -----------------------------
func configure(p_provider, p_radius: float, p_parent: Node3D, p_depth: int = PropChunk.DEFAULT_DEPTH) -> void:
	PropStream.configure(self, p_provider, p_radius, p_parent, p_depth)

func pin_decor_salt(salt: int = 0) -> void:
	PropStream.pin_decor_salt(self, salt)

func enable_prefetch(viewer_id: String) -> void:
	PropStream.enable_prefetch(self, viewer_id)

func disable_prefetch() -> void:
	PropStream.disable_prefetch(self)

func current_chunk_key() -> int:
	return PropStream.current_chunk_key(self)

func _prefetch_step(viewer_dir: Vector3, budget_ms: float = float(PREFETCH_DRIFT_MS)) -> void:
	PropStream._prefetch_step(self, viewer_dir, budget_ms)

func _submit_prefetch_worker(key: int) -> void:
	PropStream._submit_prefetch_worker(self, key)

func update(viewer_pos: Vector3) -> void:
	PropStream.update(self, viewer_pos)

func _advance_build(viewer_dir: Vector3) -> void:
	PropStream._advance_build(self, viewer_dir)

func _async_ok() -> bool:
	return PropStream._async_ok(self)

func _poll_async() -> int:
	return PropStream._poll_async(self)

func _submit_async() -> void:
	PropStream._submit_async(self)

func _submit_chunk_job(key: int) -> void:
	PropStream._submit_chunk_job(self, key)

func _async_job_run(slot: Dictionary, keep: Object, key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array, field_specs: Array, has_stone: bool) -> void:
	PropStream._async_job_run(self, slot, keep, key, rocks, boulders, deep, blockers, field_specs, has_stone)

func shutdown() -> void:
	PropStream.shutdown(self)

func _cache_put(key: int, out: Dictionary) -> void:
	PropStream._cache_put(self, key, out)

func _queue_promotions(viewer_dir: Vector3) -> void:
	PropStream._queue_promotions(self, viewer_dir)

func _chunk_is_near(key: int, viewer_dir: Vector3) -> bool:
	return PropStream._chunk_is_near(self, key, viewer_dir)

func _build_chunk(key: int, viewer_dir: Vector3) -> void:
	PropStream._build_chunk(self, key, viewer_dir)

func _unload_chunk(key: int) -> void:
	PropStream._unload_chunk(self, key)

func _update_grass_band(viewer_dir: Vector3) -> void:
	PropStream._update_grass_band(self, viewer_dir)

func _chunk_child(key: int, child_name: String):
	return PropStream._chunk_child(self, key, child_name)

func _chunk_child_set(key: int, child_name: String, node) -> void:
	PropStream._chunk_child_set(self, key, child_name, node)

func _grass_enqueue(key: int, node: Node3D) -> void:
	PropStream._grass_enqueue(self, key, node)

func _grass_advance(budget_ms: float) -> void:
	PropStream._grass_advance(self, budget_ms)

func _grass_any_child(key: int):
	return PropStream._grass_any_child(self, key)

func _grass_free_children(key: int) -> void:
	PropStream._grass_free_children(self, key)

func _grass_lattice_step(key: int, job: Dictionary, t0: int, budget_ms: float) -> bool:
	return PropStream._grass_lattice_step(self, key, job, t0, budget_ms)

func _grass_band_has_node(key: int, viewer_dir: Vector3, radius: float) -> bool:
	return PropStream._grass_band_has_node(self, key, viewer_dir, radius)

func _grass_lattice_ground(key: int, job: Dictionary, t0: int, budget_ms: float) -> bool:
	return PropStream._grass_lattice_ground(self, key, job, t0, budget_ms)

func _derive_chunk(key: int, allow_stage: bool = true) -> Dictionary:
	return PropStream._derive_chunk(self, key, allow_stage)

func _compute_chunk(key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array,
		field_specs: Array, has_stone: bool, staged: Dictionary) -> Dictionary:
	return PropStream._compute_chunk(self, key, rocks, boulders, deep, blockers, field_specs, has_stone, staged)

func _in_standing_water(dir: Vector3, h: float) -> bool:
	return PropStream._in_standing_water(self, dir, h)

func _scatter_refused(dir: Vector3, family: String) -> String:
	return PropStream._scatter_refused(self, dir, family)

func _cover_legal(dir: Vector3, h: float, family: String) -> bool:
	return PropStream._cover_legal(self, dir, h, family)

func _append_tree_blockers(out: Dictionary, blockers: Array) -> void:
	PropStream._append_tree_blockers(self, out, blockers)

func _rock_blockers(key: int) -> Array:
	return PropStream._rock_blockers(self, key)

func _blocked_by_rock(dir: Vector3, blockers: Array, pad: float) -> bool:
	return PropStream._blocked_by_rock(self, dir, blockers, pad)

func _derive_stones(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	PropStream._derive_stones(self, key, count, out, blockers)

func _derive_trees(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	PropStream._derive_trees(self, key, count, out, blockers)

func _derive_details(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	PropStream._derive_details(self, key, count, out, blockers)

func _append_tuft_clump(dir: Vector3, h: float, bid: int, out: Dictionary, rng: RandomNumberGenerator) -> void:
	PropStream._append_tuft_clump(self, dir, h, bid, out, rng)

func _append_wildflower_companion(base: Dictionary, out: Dictionary, rng: RandomNumberGenerator, blockers: Array, sea: float) -> int:
	return PropStream._append_wildflower_companion(self, base, out, rng, blockers, sea)

func _append_flora_record(kind: int, rng: RandomNumberGenerator, rec: Dictionary) -> void:
	PropStream._append_flora_record(self, kind, rng, rec)

func _drift_kinds(bid: int) -> Array:
	return PropStream._drift_kinds(self, bid)

func _drift_kind_for(bid: int) -> int:
	return PropStream._drift_kind_for(self, bid)

func _drift_total_km2(bid: int) -> float:
	return PropStream._drift_total_km2(self, bid)

func _drift_density_km2(kind: int) -> float:
	return PropStream._drift_density_km2(self, kind)

func _pick_drift_kind(kinds: Array, rng: RandomNumberGenerator) -> int:
	return PropStream._pick_drift_kind(self, kinds, rng)

func _derive_flora_drift(key: int, out: Dictionary, blockers: Array) -> void:
	PropStream._derive_flora_drift(self, key, out, blockers)

func _drift_begin(key: int, blockers: Array, want_stones: bool = true) -> Dictionary:
	return PropStream._drift_begin(self, key, blockers, want_stones)

func _drift_advance(st: Dictionary, deadline_us: int) -> bool:
	return PropStream._drift_advance(self, st, deadline_us)

func _drift_step(key: int, deadline_us: int) -> bool:
	return PropStream._drift_step(self, key, deadline_us)

func _detail_kind(bid: int, rng: RandomNumberGenerator) -> int:
	return PropStream._detail_kind(self, bid, rng)

func _bucket_face_content(face: int) -> void:
	PropStream._bucket_face_content(self, face)

func _scree_for(rec: Dictionary, face_acc: int, rock_i: int, dir: Vector3, h: float, scale: float) -> void:
	PropStream._scree_for(self, rec, face_acc, rock_i, dir, h, scale)

func _collar_for(rec: Dictionary, face_acc: int, boulder_i: int, dir: Vector3, radius: float) -> void:
	PropStream._collar_for(self, rec, face_acc, boulder_i, dir, radius)

func _bucket_deep_content(face: int) -> void:
	PropStream._bucket_deep_content(self, face)

func _stochastic_count(x: float, rng: RandomNumberGenerator) -> int:
	return PropStream._stochastic_count(self, x, rng)

func _chunk_rng(key: int, family: String, salted: bool = true) -> RandomNumberGenerator:
	return PropStream._chunk_rng(self, key, family, salted)

func _build_instance(inst: Dictionary, node: Node3D, near: bool) -> void:
	PropStream._build_instance(self, inst, node, near)

func _cull_since(node: Node3D, from_index: int, reach_m: float) -> void:
	PropStream._cull_since(self, node, from_index, reach_m)

func place_detail(spec: Dictionary, parent: Node3D = null) -> Node3D:
	return PropStream.place_detail(self, spec, parent)

func detail_seat_radial(h: float, offset: float = 0.0) -> float:
	return PropStream.detail_seat_radial(self, h, offset)


## -- T109 facade wrappers: prop_builders.gd ---------------------------
func _detail_plain_material() -> StandardMaterial3D:
	return PropBuilders._detail_plain_material(self)

func _detail_ore_material() -> StandardMaterial3D:
	return PropBuilders._detail_ore_material(self)

func _detail_mycelium_material() -> StandardMaterial3D:
	return PropBuilders._detail_mycelium_material(self)

func _mycelium_site_material(col: Color) -> StandardMaterial3D:
	return PropBuilders._mycelium_site_material(self, col)

func _mycelium_disc(r: float) -> CylinderMesh:
	return PropBuilders._mycelium_disc(self, r)

func _detail_unit_disc() -> Mesh:
	return PropBuilders._detail_unit_disc(self)

func _batch_mmi(name: String, mesh: Mesh, mat: Material, xforms: Array, colors: Array, node: Node3D) -> MultiMeshInstance3D:
	return PropBuilders._batch_mmi(self, name, mesh, mat, xforms, colors, node)

func _build_detail_batch(details: Array, node: Node3D) -> void:
	PropBuilders._build_detail_batch(self, details, node)

func _batch_ball_details(bname: String, list: Array, node: Node3D, aspect_y: float, lift_k: float, fixed_col, bush_col: bool = false) -> void:
	PropBuilders._batch_ball_details(self, bname, list, node, aspect_y, lift_k, fixed_col, bush_col)

func _detail_bush_col(d: Dictionary) -> Color:
	return PropBuilders._detail_bush_col(self, d)

func _shared_bush_mesh() -> Mesh:
	return PropBuilders._shared_bush_mesh(self)

func _batch_bush_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_bush_details(self, list, node)

func _batch_wrack_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_wrack_details(self, list, node)

func _batch_ore_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_ore_details(self, list, node)

func _batch_mycelium_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_mycelium_details(self, list, node)

func _batch_flower_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_flower_details(self, list, node)

func _batch_mushroom_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_mushroom_details(self, list, node)

func _batch_cattail_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_cattail_details(self, list, node)

func _batch_cactus_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_cactus_details(self, list, node)

func _batch_fern_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_fern_details(self, list, node)

func _batch_log_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_log_details(self, list, node)

func _batch_reed_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_reed_details(self, list, node)

func _batch_stump_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_stump_details(self, list, node)

func _batch_berry_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_berry_details(self, list, node)

func _batch_tallgrass_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_tallgrass_details(self, list, node)

func _batch_panscrub_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_panscrub_details(self, list, node)

func _batch_lichen_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_lichen_details(self, list, node)

func _batch_marisco_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_marisco_details(self, list, node)

func _batch_wildflower_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_wildflower_details(self, list, node)

func _batch_drygrass_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_drygrass_details(self, list, node)

func _batch_broadleaf_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_broadleaf_details(self, list, node)

func _batch_pinesapling_details(list: Array, node: Node3D) -> void:
	PropBuilders._batch_pinesapling_details(self, list, node)

func _build_detail(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_detail(self, inst, node)

func _panscrub_col(d: Dictionary) -> Color:
	return PropBuilders._panscrub_col(self, d)

static func lichen_pad_col(tint: float, tone: float) -> Color:
	return PropBuilders.lichen_pad_col(tint, tone)

static func lichen_crest_col(tone: float) -> Color:
	return PropBuilders.lichen_crest_col(tone)

static func lichen_crest_height(rl: float, tone: float) -> float:
	return PropBuilders.lichen_crest_height(rl, tone)

static func _kelp_tone_color(tone: float) -> Color:
	return PropBuilders._kelp_tone_color(tone)

func _wildflower_palette() -> Array:
	return PropBuilders._wildflower_palette(self)

static func wildflower_head_radius(hue_k: float) -> float:
	return PropBuilders.wildflower_head_radius(hue_k)

static func _wildflower_bloom_col(pal_idx: int, hue: float) -> Color:
	return PropBuilders._wildflower_bloom_col(pal_idx, hue)

static func drygrass_stalk_height(h_d: float, tone: float) -> float:
	return PropBuilders.drygrass_stalk_height(h_d, tone)

static func drygrass_stalk_col(tone: float) -> Color:
	return PropBuilders.drygrass_stalk_col(tone)

static func drygrass_plume_col(tone: float) -> Color:
	return PropBuilders.drygrass_plume_col(tone)

static func broadleaf_leaf_len(h_bl: float, tone: float) -> float:
	return PropBuilders.broadleaf_leaf_len(h_bl, tone)

static func broadleaf_leaf_col(tint: float, tone: float) -> Color:
	return PropBuilders.broadleaf_leaf_col(tint, tone)

static func broadleaf_stem_col(tint: float) -> Color:
	return PropBuilders.broadleaf_stem_col(tint)

static func pinesapling_tier_radius(h_p: float, tier: float) -> float:
	return PropBuilders.pinesapling_tier_radius(h_p, tier)

static func pinesapling_needle_col(tint: float, tone: float) -> Color:
	return PropBuilders.pinesapling_needle_col(tint, tone)

static func pinesapling_frost_col(tone: float) -> Color:
	return PropBuilders.pinesapling_frost_col(tone)

static func _grass_tone_color(tone: float, dry: float) -> Color:
	return PropBuilders._grass_tone_color(tone, dry)

static func _tuft_tone_color(tone: float, dry: float) -> Color:
	return PropBuilders._tuft_tone_color(tone, dry)

static func _clump_dry(dir: Vector3, yaw: float) -> float:
	return PropBuilders._clump_dry(dir, yaw)

static func _gold_tone_color(tone: float, dry: float) -> Color:
	return PropBuilders._gold_tone_color(tone, dry)

static func _reed_tone_color(tone: float, dry: float) -> Color:
	return PropBuilders._reed_tone_color(tone, dry)

static func _seed_tone_color(sp: int, tone: float, dry: float) -> Color:
	return PropBuilders._seed_tone_color(sp, tone, dry)

static func _bloom_tone_color(kind: int, pick: float) -> Color:
	return PropBuilders._bloom_tone_color(kind, pick)

static func _red_accent_tone_color(tone: float) -> Color:
	return PropBuilders._red_accent_tone_color(tone)

func _build_tuft_batch(tufts: Array, node: Node3D) -> void:
	PropBuilders._build_tuft_batch(self, tufts, node)

func stone_seat_radial(h: float, scale: float, flat: float) -> float:
	return PropBuilders.stone_seat_radial(self, h, scale, flat)

func _build_stone_batch(stones: Array, node: Node3D) -> void:
	PropBuilders._build_stone_batch(self, stones, node)

func _tangent_basis(up: Vector3, yaw: float) -> Basis:
	return PropBuilders._tangent_basis(self, up, yaw)

func _tangent_stretch(up: Vector3, yaw: float, height: float) -> Basis:
	return PropBuilders._tangent_stretch(self, up, yaw, height)

static func _basis_y(axis: Vector3) -> Basis:
	return PropBuilders._basis_y(axis)

static func _y_scaled_basis(axis: Vector3, sx: float, sy: float, sz: float) -> Basis:
	return PropBuilders._y_scaled_basis(axis, sx, sy, sz)

func _build_far_tree_batch(trees: Array, node: Node3D) -> void:
	PropBuilders._build_far_tree_batch(self, trees, node)

func _build_near_tree_batch(trees: Array, node: Node3D) -> void:
	PropBuilders._build_near_tree_batch(self, trees, node)

func _add_mm(node: Node3D, label: String, mesh: Mesh, mat: Material, xforms: Array) -> void:
	PropBuilders._add_mm(self, node, label, mesh, mat, xforms)

func _build_far_detail_batch(details: Array, node: Node3D) -> void:
	PropBuilders._build_far_detail_batch(self, details, node)

func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
	return PropBuilders._build_grass_batch(self, blades, node, key)

func _shared_grass_mesh() -> Mesh:
	return PropBuilders._shared_grass_mesh(self)

func _foliage_material(key: String, tint: Color, strength: float, root_y: float,
		span: float, translucency: float, speed: float = 1.6, phase: float = 0.0,
		far_start: float = 0.0, far_end: float = 0.0) -> ShaderMaterial:
	return PropBuilders._foliage_material(self, key, tint, strength, root_y, span, translucency, speed, phase, far_start, far_end)

func _flower_material() -> ShaderMaterial:
	return PropBuilders._flower_material(self)

func _panscrub_material() -> ShaderMaterial:
	return PropBuilders._panscrub_material(self)

func _lichen_material() -> ShaderMaterial:
	return PropBuilders._lichen_material(self)

func _marisco_material() -> ShaderMaterial:
	return PropBuilders._marisco_material(self)

func _wildflower_material() -> ShaderMaterial:
	return PropBuilders._wildflower_material(self)

func _drygrass_material() -> ShaderMaterial:
	return PropBuilders._drygrass_material(self)

func _broadleaf_material() -> ShaderMaterial:
	return PropBuilders._broadleaf_material(self)

func _pinesapling_material() -> ShaderMaterial:
	return PropBuilders._pinesapling_material(self)

func _grass_material() -> ShaderMaterial:
	return PropBuilders._grass_material(self)

func _blade_material(key: String, tint: Color, strength: float, span: float,
		translucency: float, speed: float, phase: float, bend: float,
		far_start: float, far_end: float, flat: bool) -> ShaderMaterial:
	return PropBuilders._blade_material(self, key, tint, strength, span, translucency, speed, phase, bend, far_start, far_end, flat)

func _grass_lush_material(flat: bool = false) -> ShaderMaterial:
	return PropBuilders._grass_lush_material(self, flat)

func _grass_gold_material(flat: bool = false) -> ShaderMaterial:
	return PropBuilders._grass_gold_material(self, flat)

func _reed_material(flat: bool = false) -> ShaderMaterial:
	return PropBuilders._reed_material(self, flat)


func _meadow_kelp_material(flat: bool = false) -> ShaderMaterial:
	return PropBuilders._meadow_kelp_material(self, flat)


func _ripple_material() -> Material:
	return PropBuilders._ripple_material(self)

func _ripple_instances(node: Node3D, key: int, ripples: Array) -> MultiMeshInstance3D:
	return PropBuilders._ripple_instances(self, node, key, ripples)

func _seed_head_material() -> ShaderMaterial:
	return PropBuilders._seed_head_material(self)

func _blossom_material() -> ShaderMaterial:
	return PropBuilders._blossom_material(self)

func _red_accent_material() -> ShaderMaterial:
	return PropBuilders._red_accent_material(self)

func _grass_instances(node: Node3D, key: int, child_name: String, items: Array,
		mesh: Mesh, mat: Material, mode: String) -> MultiMeshInstance3D:
	return PropBuilders._grass_instances(self, node, key, child_name, items, mesh, mat, mode)

func _shared_grass_lush_mesh() -> Mesh:
	return PropBuilders._shared_grass_lush_mesh(self)

func _shared_grass_gold_mesh() -> Mesh:
	return PropBuilders._shared_grass_gold_mesh(self)

func _shared_reed_mesh() -> Mesh:
	return PropBuilders._shared_reed_mesh(self)


func _shared_kelp_mesh() -> Mesh:
	return PropBuilders._shared_kelp_mesh(self)


func _shared_ripple_mesh() -> Mesh:
	return PropBuilders._shared_ripple_mesh(self)

func _shared_seed_head_mesh() -> Mesh:
	return PropBuilders._shared_seed_head_mesh(self)

func _shared_blossom_mesh() -> Mesh:
	return PropBuilders._shared_blossom_mesh(self)

func _shared_red_accent_mesh() -> Mesh:
	return PropBuilders._shared_red_accent_mesh(self)

func _shared_tuft_mesh() -> Mesh:
	return PropBuilders._shared_tuft_mesh(self)

func _unit_cyl() -> Mesh:
	return PropBuilders._unit_cyl(self)

func _mat_bucket(col: Color, rough: float = 1.0) -> StandardMaterial3D:
	return PropBuilders._mat_bucket(self, col, rough)

func _bark_material() -> StandardMaterial3D:
	return PropBuilders._bark_material(self)

func _bark_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	return PropBuilders._bark_noise_texture(self, seed_val, freq, as_normal)

func _bark_material_for(shape: Dictionary) -> StandardMaterial3D:
	return PropBuilders._bark_material_for(self, shape)

func _canopy_material() -> ShaderMaterial:
	return PropBuilders._canopy_material(self)

func _far_detail_mesh(kind: int) -> Mesh:
	return PropBuilders._far_detail_mesh(self, kind)

func _far_detail_material(kind: int) -> StandardMaterial3D:
	return PropBuilders._far_detail_material(self, kind)

func _shared_stone_mesh() -> Mesh:
	return PropBuilders._shared_stone_mesh(self)

func _wildflower_bloom_mesh() -> Mesh:
	return PropBuilders._wildflower_bloom_mesh(self)

func _wildflower_stem_mesh() -> Mesh:
	return PropBuilders._wildflower_stem_mesh(self)

func _stone_material() -> StandardMaterial3D:
	return PropBuilders._stone_material(self)

func _tuft_material() -> ShaderMaterial:
	return PropBuilders._tuft_material(self)

func _build_flower(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_flower(self, inst, node)

func _bloom_palette() -> Array:
	return PropBuilders._bloom_palette(self)

func _build_mushroom(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_mushroom(self, inst, node)

func _build_mycelium(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_mycelium(self, inst, node)

func _build_shell(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_shell(self, inst, node)

func _build_wrack(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_wrack(self, inst, node)

func _build_cattail(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_cattail(self, inst, node)

func _build_bush(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_bush(self, inst, node)

func _build_ore(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_ore(self, inst, node)

func _build_cactus(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_cactus(self, inst, node)

func _build_fern(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_fern(self, inst, node)

func _build_log(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_log(self, inst, node)

func _build_reed(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_reed(self, inst, node)

func _build_stump(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_stump(self, inst, node)

func _build_berry(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_berry(self, inst, node)

func _build_tallgrass(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_tallgrass(self, inst, node)

func _build_panscrub(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_panscrub(self, inst, node)

func _build_lichen(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_lichen(self, inst, node)

func _build_marisco(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_marisco(self, inst, node)

func _build_wildflower(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_wildflower(self, inst, node)

func _build_drygrass(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_drygrass(self, inst, node)

func _build_broadleaf(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_broadleaf(self, inst, node)

func _build_pinesapling(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_pinesapling(self, inst, node)

func _rock_color(dir: Vector3, shore_gap: float = 9.0) -> Color:
	return PropBuilders._rock_color(self, dir, shore_gap)

func _rock_batch_basis(dir: Vector3, yaw: float, r: float) -> Basis:
	return PropBuilders._rock_batch_basis(self, dir, yaw, r)

func _build_rock_batch(rocks: Array, node: Node3D) -> void:
	PropBuilders._build_rock_batch(self, rocks, node)

func _rock_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	return PropBuilders._rock_noise_texture(self, seed_val, freq, as_normal)

func _rock_mesh(r: float, aspect: float, seed_val: int) -> ArrayMesh:
	return PropBuilders._rock_mesh(self, r, aspect, seed_val)

func _moss_material() -> StandardMaterial3D:
	return PropBuilders._moss_material(self)

func _moss_color_for(dir: Vector3) -> Color:
	return PropBuilders._moss_color_for(self, dir)

func _moss_material_for(dir: Vector3) -> StandardMaterial3D:
	return PropBuilders._moss_material_for(self, dir)

func _boulder_moss_on(dir: Vector3) -> bool:
	return PropBuilders._boulder_moss_on(self, dir)

func _rock_detail_shader() -> Shader:
	return PropBuilders._rock_detail_shader(self)

func _bind_rock_detail(mat: Material) -> void:
	PropBuilders._bind_rock_detail(self, mat)

func _rock_detail_material(key: String, tint: Color, rough: float, moss: float) -> Material:
	return PropBuilders._rock_detail_material(self, key, tint, rough, moss)

func _boulder_material() -> Material:
	return PropBuilders._boulder_material(self)

func _rock_batch_material() -> Material:
	return PropBuilders._rock_batch_material(self)

func _vine_material() -> StandardMaterial3D:
	return PropBuilders._vine_material(self)

func _boulder_color(dir: Vector3) -> Color:
	return PropBuilders._boulder_color(self, dir)

func _boulder_batch_material() -> Material:
	return PropBuilders._boulder_batch_material(self)

func _moss_batch_material() -> StandardMaterial3D:
	return PropBuilders._moss_batch_material(self)

func _build_boulder_batch(boulders: Array, node: Node3D) -> void:
	PropBuilders._build_boulder_batch(self, boulders, node)

func _build_boulder(inst: Dictionary, node: Node3D) -> void:
	PropBuilders._build_boulder(self, inst, node)

func _build_tree(inst: Dictionary, node: Node3D, near: bool) -> void:
	PropBuilders._build_tree(self, inst, node, near)

func _tree_crown_mesh(sp: int, shape: Dictionary, crown: float, variant: int = 0) -> Mesh:
	return PropBuilders._tree_crown_mesh(self, sp, shape, crown, variant)

func _tree_limbs_mesh(sp: int, shape: Dictionary, trunk_h: float, crown: float) -> Mesh:
	return PropBuilders._tree_limbs_mesh(self, sp, shape, trunk_h, crown)

func _append_limb(st: SurfaceTool, start: Vector3, dir: Vector3, length: float, bottom_r: float, top_r: float) -> void:
	PropBuilders._append_limb(self, st, start, dir, length, bottom_r, top_r)

static func _lobe_point(centre: Vector3, r: float, hh: float, theta: float, phi: float) -> Vector3:
	return PropBuilders._lobe_point(centre, r, hh, theta, phi)

static func _lobe_normal(r: float, hh: float, theta: float, phi: float) -> Vector3:
	return PropBuilders._lobe_normal(r, hh, theta, phi)

static func _lobe_vertex_col(col: Color, theta: float, phi: float) -> Color:
	return PropBuilders._lobe_vertex_col(col, theta, phi)

static func _add_lobe(st: SurfaceTool, centre: Vector3, r: float, hh: float, col: Color, segs: int, rings: int) -> void:
	PropBuilders._add_lobe(st, centre, r, hh, col, segs, rings)

func _canopy_tint_material(col: Color) -> ShaderMaterial:
	return PropBuilders._canopy_tint_material(self, col)

func _shared_cyl(top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	return PropBuilders._shared_cyl(self, top_r, bottom_r, height)

func _shared_sphere(r: float, aspect: float) -> SphereMesh:
	return PropBuilders._shared_sphere(self, r, aspect)

static func _q64(v: float) -> float:
	return PropBuilders._q64(v)

func _build_deep_bed(inst: Dictionary, node: Node3D, near: bool) -> void:
	PropBuilders._build_deep_bed(self, inst, node, near)

func _deep_seat_audit(audit: Array, center_r: float, height: float, floor_r: float, sea_r: float) -> void:
	PropBuilders._deep_seat_audit(self, audit, center_r, height, floor_r, sea_r)

func _deep_floor_r(dir: Vector3) -> float:
	return PropBuilders._deep_floor_r(self, dir)

func _register_deep_bed(zone_id: String, kind: int, plant_ids: Array,
		plant_dirs: Array, plant_depths: Array, sea_r: float) -> void:
	PropBuilders._register_deep_bed(self, zone_id, kind, plant_ids, plant_dirs, plant_depths, sea_r)

func _register_land_harvest(inst: Dictionary) -> void:
	PropBuilders._register_land_harvest(self, inst)

func _bush_item(bid: int) -> String:
	return PropBuilders._bush_item(self, bid)

func _nearest_plant(plant_dirs: Array, d: Vector3) -> int:
	return PropBuilders._nearest_plant(self, plant_dirs, d)

func _claim_plant(plant_dirs: Array, d: Vector3, covered: Array) -> int:
	return PropBuilders._claim_plant(self, plant_dirs, d, covered)

func _face_acc(face: int) -> int:
	return PropBuilders._face_acc(self, face)

func _chunk_acc(key: int) -> int:
	return PropBuilders._chunk_acc(self, key)

func _harvest_service():
	return PropBuilders._harvest_service(self)

func _kelp_material() -> StandardMaterial3D:
	return PropBuilders._kelp_material(self)

func _reef_material() -> StandardMaterial3D:
	return PropBuilders._reef_material(self)


## -- kept facade: read-only counts + fresh derive ---------------------
static func cull_reach_m(family: int) -> float:
	return PropLayout.cull_reach_m(family)

static func detail_record(kind: int, dir: Vector3, h: float = 0.0, overrides: Dictionary = {}) -> Dictionary:
	return PropLayout.detail_record(kind, dir, h, overrides)

## Read-only counts for probes.
func built_count() -> int:
	return _built.size()

func pending_build() -> int:
	return _build_queue.size()

func cached_count() -> int:
	return _cache.size()

## A full deterministic re-derive of one chunk (bypasses the cache) -- the
## determinism probe compares this against the cached value.
func derive_fresh(key: int) -> Dictionary:
	var saved: Dictionary = _cache
	_cache = {}
	_cache_order = []
	var out: Dictionary = _derive_chunk(key, false)
	_cache = saved
	return out
