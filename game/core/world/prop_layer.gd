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

## Prop families (the dispatch key). BiomeBand.Family maps onto these.
const FAMILY_TREE: int = 0
const FAMILY_ROCK: int = 1
const FAMILY_BOULDER: int = 2
const FAMILY_DETAIL: int = 3

## Detail-prop kinds (the dense near-field layer).
const KIND_TUFT: int = 0
const KIND_FLOWER: int = 1
const KIND_MUSHROOM: int = 2
const KIND_MYCELIUM: int = 3
const KIND_SHELL: int = 4
const KIND_WRACK: int = 5
const KIND_CATTAIL: int = 6
const KIND_BUSH: int = 7
const KIND_ORE: int = 8
const KIND_CACTUS: int = 9
const KIND_FERN: int = 10
const KIND_LOG: int = 11
const KIND_REED: int = 12
const KIND_STUMP: int = 13
## Round-10 decorative understory (paint only, never harvested): a leafy berry
## shrub and a tall seed-head grass clump. Appended so every old kind keeps
## its id and the harvest law (mushroom/ore/bush only) is untouched.
const KIND_BERRY: int = 14
const KIND_TALLGRASS: int = 15
## Round-12 biome flora (decorative, paint only, never harvested): dry desert
## pan scrub with glassy crystal tips, alpine/tundra lichen and stonecrop
## tufts, salt-coast marisco reeds with pale seed heads, and grassland
## wildflower patches in four petal colours. Appended after round 10 so every
## old kind keeps its id and the harvest law (mushroom/ore/bush only) holds.
const KIND_PANSCRUB: int = 16
const KIND_LICHEN: int = 17
const KIND_MARISCO: int = 18
const KIND_WILDFLOWER: int = 19
## Round-15 biome-flora dress (decorative, paint only, never harvested): dry
## golden bunch-grass for savanna/steppe/badlands, a tall broadleaf understory
## rosette for jungle/swamp, and a snow-dusted dwarf conifer sapling for taiga.
## Appended after round 14 so every old kind keeps its id and the harvest law
## (mushroom/ore/bush only) is untouched.
const KIND_DRYGRASS: int = 20
const KIND_BROADLEAF: int = 21
const KIND_PINESAPLING: int = 22

## Round-14 lichen and wildflower DRIFT tuning (sites per km2). The detail
## ladder gives these two kinds about one site per depth-6 chunk, and a
## round-12 site was ~0.6 m across -- 2-3 px from the third-person camera.
## The drift pass scatters larger colonies at a field density so a tundra,
## steppe, alpine or meadow drift reads at gameplay distance (one MultiMesh
## per kind per chunk; decorative only, never harvested).
const LICHEN_DRIFT_KM2: float = 5500.0
## Top-10 win 6: wildflower sites are now CLUSTERED drifts (2-4 patches, see
## `_drift_advance`) and the field density is 35% higher (8500 -> 11500), so a
## meadow reads as poppy / white colour drifts instead of a sparse dust.
const WILDFLOWER_DRIFT_KM2: float = 11500.0
## Round-15 drift rates (sites per km2). Same readable-scale law as round 14:
## a dry-grass clump 0.6-1.1 m, a broadleaf rosette 0.7-1.3 m and a conifer
## sapling 0.8-1.4 m, scattered as seeded drifts on their biomes.
const DRYGRASS_DRIFT_KM2: float = 6500.0
const BROADLEAF_DRIFT_KM2: float = 4200.0
const PINESAPLING_DRIFT_KM2: float = 3200.0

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

## The DEEP family (the Sundered Sea's kelp/pearl gardens): a per-bed
## cluster, not a scattered point. Owned by the world's provider
## (`deep_beds()`), grown here so the RENDERER no longer owns the garden.
const FAMILY_DEEP: int = 4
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
const GRASS_PER_CHUNK_CAP: int = 16000

## Near/far split: chunks within this many meters of the viewer build real
## nodes (colliders, harvest); beyond, batched MultiMesh; beyond
## `_load_radius`, not built at all. A 1.6 km load radius keeps the near
## view full (grassland ~9 trees/km2 -> ~40 trees) without a huge chunk set.
## The tree shape table: ONE owner for a species' proportions and tint. The
## near node builder and the far silhouette batch both read it -- a second
## copy of these numbers is how a near tree and its far batch drift apart.
## Each species also carries `lobes`: the crown is a CLUSTER of canopy
## volumes, not one ball. A lobe is [dx, dy, dz, r_mul, h_mul]: dx and dz
## scale crown * canopy_w, dy scales crown * canopy_h from the TRUNK TOP
## (a lobe's lowest point is dy - h_mul, so keeping that near 0 leaves the
## trunk standing clear under the crown), r_mul scales the lobe radius and
## h_mul its half-height. The near node and the far batch both read this
## table, so a species' silhouette is the same at any distance.
## Round 10: each species also owns its bark paint, a trunk-height and a
## crown-width multiplier (read by _derive_trees, so the shape stays one
## table), and a richer lobe cluster: a 5-tier fir, a 9-frond palm, a flat
## umbrella acacia, a fuller broadleaf, a tall-topped baobab and a rounded
## mangrove. The same table still drives the near crown mesh and the far
## canopy batch.
const TREE_SHAPE := {
	TerrainGen.TreeSpecies.BROADLEAF: {"trunk_w": 1.0, "canopy_h": 1.05, "canopy_w": 1.18, "tint": 0.0, "bare": false,
		"bark": Color(0.36, 0.26, 0.17), "trunk_mul": 1.0, "crown_mul": 1.0,
		"lobes": [[0.0, 0.95, 0.0, 0.95, 0.95], [0.62, 0.58, 0.26, 0.68, 0.74],
			[-0.58, 0.62, -0.32, 0.72, 0.78], [0.08, 0.52, -0.62, 0.60, 0.70],
			[-0.10, 1.26, 0.14, 0.56, 0.60], [0.36, 1.02, -0.30, 0.48, 0.56]]},
	TerrainGen.TreeSpecies.CONIFER: {"trunk_w": 1.0, "canopy_h": 2.0, "canopy_w": 0.66, "tint": -0.06, "bare": false,
		"bark": Color(0.30, 0.22, 0.15), "trunk_mul": 1.15, "crown_mul": 0.95,
		"lobes": [[0.0, 0.44, 0.0, 1.04, 0.46], [0.0, 0.78, 0.0, 0.80, 0.42],
			[0.0, 1.08, 0.0, 0.58, 0.38], [0.0, 1.34, 0.0, 0.36, 0.32],
			[0.0, 1.54, 0.0, 0.20, 0.24]]},
	TerrainGen.TreeSpecies.ACACIA: {"trunk_w": 1.0, "canopy_h": 0.72, "canopy_w": 1.66, "tint": 0.05, "bare": false,
		"bark": Color(0.42, 0.34, 0.25), "trunk_mul": 0.95, "crown_mul": 1.05,
		"lobes": [[0.0, 0.86, 0.0, 0.92, 0.52], [0.86, 0.78, 0.16, 0.60, 0.42],
			[-0.82, 0.80, -0.24, 0.62, 0.44], [0.10, 0.90, -0.68, 0.52, 0.40],
			[-0.14, 0.88, 0.64, 0.50, 0.38]]},
	TerrainGen.TreeSpecies.PALM: {"trunk_w": 0.5, "canopy_h": 0.55, "canopy_w": 0.98, "tint": 0.12, "bare": false,
		"bark": Color(0.50, 0.43, 0.31), "trunk_mul": 1.25, "crown_mul": 1.0,
		"lobes": [[0.0, 0.95, 0.0, 0.42, 0.72], [0.88, 0.66, 0.0, 0.40, 0.32],
			[-0.88, 0.66, 0.0, 0.40, 0.32], [0.0, 0.66, 0.88, 0.40, 0.32],
			[0.0, 0.66, -0.88, 0.40, 0.32], [0.62, 0.64, 0.62, 0.38, 0.30],
			[-0.62, 0.64, -0.62, 0.38, 0.30], [0.62, 0.64, -0.62, 0.38, 0.30],
			[-0.62, 0.64, 0.62, 0.38, 0.30]]},
	TerrainGen.TreeSpecies.MANGROVE: {"trunk_w": 1.0, "canopy_h": 1.1, "canopy_w": 1.28, "tint": -0.08, "bare": false,
		"bark": Color(0.27, 0.23, 0.19), "trunk_mul": 0.85, "crown_mul": 1.0,
		"lobes": [[0.0, 0.88, 0.0, 0.90, 0.85], [0.68, 0.55, 0.24, 0.66, 0.66],
			[-0.62, 0.58, -0.34, 0.70, 0.68], [0.05, 0.50, -0.66, 0.60, 0.62],
			[0.30, 1.24, 0.22, 0.46, 0.48]]},
	TerrainGen.TreeSpecies.DEAD_SNAG: {"trunk_w": 1.0, "canopy_h": 1.8, "canopy_w": 1.0, "tint": 0.0, "bare": true,
		"bark": Color(0.44, 0.40, 0.35), "trunk_mul": 1.05, "crown_mul": 1.0},
	TerrainGen.TreeSpecies.BAOBAB: {"trunk_w": 2.6, "canopy_h": 1.8, "canopy_w": 1.38, "tint": 0.04, "bare": false,
		"bark": Color(0.42, 0.33, 0.24), "trunk_mul": 0.72, "crown_mul": 1.05,
		"lobes": [[0.0, 0.90, 0.0, 0.90, 0.78], [0.70, 0.58, 0.22, 0.62, 0.58],
			[-0.62, 0.60, -0.28, 0.66, 0.60], [0.16, 1.02, -0.22, 0.44, 0.44],
			[-0.20, 0.98, 0.30, 0.40, 0.40]]},
}

## The lobes a species' crown carries. A shape without a lobe table falls
## back to one centred ball. Read by BOTH the near builder and the far batch.
static func _tree_lobes(shape: Dictionary) -> Array:
	var l = shape.get("lobes", [])
	if l is Array and not (l as Array).is_empty():
		return l
	return [[0.0, 0.75, 0.0, 1.0, 1.0]]


## The highest lobe centre (dy) in a crown: the shade ramp's top stop.
static func _tree_max_dy(lobes: Array) -> float:
	var top: float = 0.001
	for lobe in lobes:
		top = maxf(top, float(lobe[1]))
	return top


## Per-tree crown variant (0..3): a seeded twist + width/height change of the
## lobe cluster, so two trees of one species do not read as copies. Both the
## near crown mesh and the far canopy batch read THIS ONE law.
static func _tree_variant(inst: Dictionary) -> int:
	return int(fposmod(float(inst.get("yaw", 0.0)) * 1.618 + float(inst.get("tint_r", 0.2)) * 11.0, 4.0))


## The shape's lobes for one variant. Variant 0 is the authored cluster.
static func _tree_variant_lobes(shape: Dictionary, variant: int) -> Array:
	var base: Array = _tree_lobes(shape)
	var v: int = posmod(variant, 4)
	if v == 0:
		return base
	var ang: float = 0.62 * float(v)
	var wx: float = 1.0 + (0.09 if v % 2 == 1 else -0.05)
	var hy: float = 1.0 - 0.045 * float(v % 3)
	var c: float = cos(ang)
	var s: float = sin(ang)
	var out: Array = []
	for lobe in base:
		var dx: float = float(lobe[0]) * c - float(lobe[2]) * s
		var dz: float = float(lobe[0]) * s + float(lobe[2]) * c
		out.append([dx, float(lobe[1]) * hy, dz, float(lobe[3]) * wx, float(lobe[4]) * hy])
	return out


## One canopy lobe's colour: the authored tint plus the species' extra,
## shaded by the lobe's height in the crown (lower lobes darker, top lobes
## lighter) so a clustered crown reads as volume, not a flat ball. Near node
## and far batch both read THIS law: the near crown bakes the same shade and
## hue shift into vertex colours over `_tree_base_color`, the far batch reads
## the finished colour directly, so near and far canopies match.
static func _tree_lobe_color(inst: Dictionary, shape: Dictionary, dy: float, max_dy: float) -> Color:
	var base: Color = _tree_base_color(inst, shape)
	var vcol: Color = _tree_lobe_vertex_color(dy, max_dy)
	return Color(base.r * vcol.r, base.g * vcol.g, base.b * vcol.b)


## The crown's per-lobe shade + hue shift (the colour the near crown bakes
## into its vertex colours). One owner for both render paths.
static func _tree_lobe_vertex_color(dy: float, max_dy: float) -> Color:
	var t: float = clampf(dy / maxf(max_dy, 0.001), 0.0, 1.0)
	var shade: float = 0.78 + 0.30 * t
	return Color(shade, shade, 0.86 + 0.22 * t)


## The unshaded crown paint of one tree (the near crown's material albedo;
## the far batch multiplies the lobe vertex colour into it per lobe).
static func _tree_base_color(inst: Dictionary, shape: Dictionary) -> Color:
	var extra: float = float(shape["tint"])
	var hue: float = fposmod(float(inst.get("yaw", 0.0)) * 1.618 + float(inst.get("tint_r", 0.2)) * 7.3, 1.0)
	return Color(
		clampf(float(inst["tint_r"]) + extra, 0.0, 0.6),
		clampf(float(inst["gval"]) + extra * 0.5, 0.1, 0.7),
		clampf(0.13 + 0.07 * hue, 0.12, 0.21))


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

## THE DRAW-CALL CULL. The scatter batches what it can -- grass, stones and the
## tree bands are one MultiMesh per chunk -- but a flower, a bush, an ore vein, a
## boulder and a hand-placed sprig are individual MeshInstance3D nodes (3-5 draws
## each), so their cost is DRAW CALLS, not triangles. Past its family's reach a
## prop is not drawn at all. The reach is per family because a 0.3 m flower stops
## reading long before a 12 m trunk does, and it is FIXED rather than a quality
## multiplier: a weaker client must never draw further than a strong one.
const DETAIL_CULL_M: float = 120.0
const STONE_CULL_M: float = 260.0
const TREE_CULL_M: float = 320.0
const DEEP_CULL_M: float = 200.0
## Hysteresis, so a prop sitting on its boundary cannot flicker per frame.
const CULL_END_MARGIN_M: float = 15.0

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


func configure(p_provider, p_radius: float, p_parent: Node3D, p_depth: int = PropChunk.DEFAULT_DEPTH) -> void:
	# A reconfigure on a live layer must not leave a job reading the old
	# provider: drain first, then point at the new ground.
	shutdown()
	_pump_stamp = -1
	_same_frame_pump = false
	_in_frame_tick = false
	_prefetch_pending.clear()
	provider = p_provider
	radius_m = p_radius
	chunk_depth = p_depth
	_root = Node3D.new()
	_root.name = "PropLayerRoot"
	# R5 teardown fence: when the layer's node leaves the tree (world unload,
	# test teardown, SceneTree finalize) reap every in-flight derive job so no
	# worker outlives the engine or runs its script after teardown.
	_root.tree_exiting.connect(shutdown)
	p_parent.add_child(_root)
	# The streaming radius scales with the globe: a 2 km world's 1600 m load
	# radius would cover most of the sphere, so clamp to a fraction of the
	# radius (the main world keeps its tuned 1600 m).
	_load_radius = minf(1600.0, maxf(radius_m * 0.35, 120.0))
	_unload_radius = _load_radius * 1.2
	world_seed = provider.seed_bytes() if provider.has_method("seed_bytes") else TerrainGen.world_seed_bytes()
	# The decorative salt: a day-granular session salt so canopies/grass
	# recombine between sessions while anchored culture stays seed-stable.
	_decor_salt = int(Time.get_unix_time_from_system()) / 86400


## Turn on predictive prefetch for one viewer. The layer learns the
## viewer's canonical chunk-to-chunk movement and warms the predicted
## next cell before arrival (the read side of the canonical addressing).
func enable_prefetch(viewer_id: String) -> void:
	_markov = MarkovScript.new()
	_prefetch_viewer_id = viewer_id
	_prefetch_enabled = true


func disable_prefetch() -> void:
	_prefetch_enabled = false


## The canonical chunk key the viewer currently occupies.
func current_chunk_key() -> int:
	if _markov == null or _prefetch_viewer_id == "":
		return -1
	return int(_markov.get_current_chunk(_prefetch_viewer_id))


## One prefetch step: observe the viewer's cell, then derive (cache) the
## top predicted cell so the build queue has nothing to do on arrival.
## `budget_ms` bounds the staged drift work spent warming the target this
## tick; the streaming path passes PREFETCH_DRIFT_MS (the warm completes on
## a later step), a probe/test passes a large budget to warm in one call.
func _prefetch_step(viewer_dir: Vector3, budget_ms: float = float(PREFETCH_DRIFT_MS)) -> void:
	var key: int = PropChunk.chunk_for_dir(viewer_dir, chunk_depth)
	_markov.observe(_prefetch_viewer_id, key, chunk_depth)
	var preds: Array = _markov.predict_next(_prefetch_viewer_id)
	if preds.is_empty():
		return
	var target: int = int(preds[0].get("chunk_key", -1))
	if target < 0 or target == key:
		return
	# Only warm cells inside the load radius -- a prediction never
	# reaches past what the retired streamer could build anyway.
	var ang_load: float = _load_radius / maxf(radius_m, 1.0)
	if PropChunk.chunk_center_dir(target, chunk_depth).angle_to(viewer_dir) > ang_load:
		return
	# R5: on a real per-frame tick the predicted cell is warmed by a worker
	# (the same book the build queue feeds, never a second task for a key
	# already in flight); direct callers and same-frame pumps keep the
	# synchronous staged path below, whose budget law tests pin.
	if _in_frame_tick and _async_ok() and _root != null and not _cache.has(target) and not _drift_ready.has(target):
		_submit_prefetch_worker(target)
		return
	if not _cache.has(target):
		# Stage the drift inside the budget; warm the cell only when ready.
		if not _drift_ready.has(target):
			if not _drift_step(target, Time.get_ticks_usec() + int(budget_ms * 1000.0)):
				return
		_derive_chunk(target)          # pure: fills the LRU, no scene nodes
		_prefetched[target] = true
		# Keep the diagnostic log bounded; drop the oldest entry.
		while _prefetched.size() > _PREFETCH_LOG_CAP:
			_prefetched.erase(_prefetched.keys()[0])


## Feed one predicted prefetch cell to the worker book (no-op when it is
## cached, already in flight or the book is full -- the next tick retries).
func _submit_prefetch_worker(key: int) -> void:
	if _worker == null:
		_worker = GenWorker.new()
		_worker.configure(ASYNC_INFLIGHT_MAX)
	if _worker.is_closed() or _worker.has_key(key) or _worker.full():
		return
	if _built.has(key) or _cache.has(key):
		return
	_submit_chunk_job(key)
	if _worker.has_key(key):
		_prefetch_pending[key] = true


## The streaming tick: recenter on the viewer, queue near chunks, build
## within budget, unload far chunks. `viewer_pos` is planet-relative.
## HYSTERESIS: the chunk set only re-scans when the viewer drifts past
## `_recenter_m` from the last scan center (the clipmap's own law) -- a
## stationary or slowly-moving viewer pays nothing after the first scan.
func update(viewer_pos: Vector3) -> void:
	if _root == null:
		return
	# R5: one clock stamp per call -- the same value on two consecutive calls
	# means a synchronous pump inside one engine frame (tests/probes).
	var stamp: int = Engine.get_process_frames() + Engine.get_physics_frames()
	_same_frame_pump = stamp == _pump_stamp
	_pump_stamp = stamp
	_in_frame_tick = not _same_frame_pump
	var dir: Vector3 = viewer_pos.normalized() if viewer_pos.length() > 0.001 else Vector3(1, 0, 0)
	_last_center = dir
	# Predictive prefetch rides the SAME viewer direction: observe the
	# current canonical chunk and warm the predicted next one.
	if _prefetch_enabled:
		_prefetch_step(dir)
	if _scan_center != Vector3.ZERO and _scan_center.angle_to(dir) * radius_m < _recenter_m:
		_advance_build(dir)
		_update_grass_band(dir)
		return
	_scan_center = dir
	_queue_promotions(dir)
	var ang_load: float = _load_radius / maxf(radius_m, 1.0)
	var ang_unload: float = _unload_radius / maxf(radius_m, 1.0)
	# Queue chunks in radius (nearest first). A recentre is a teleport or a
	# long walk: the queue still holds cells around the OLD centre, and
	# building those (each drift-sliced over many frames) starved the cells
	# under the player's feet -- a teleport waited out the whole old queue.
	# Rebuild the queue for the new centre and drop staged drift out of range.
	var want: Array = PropChunk.chunks_in_radius(dir, ang_load, chunk_depth)
	want.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, chunk_depth).dot(dir) > PropChunk.chunk_center_dir(b, chunk_depth).dot(dir))
	_build_queue.clear()
	var want_set: Dictionary = {}
	for k in want:
		want_set[k] = true
		if not _built.has(k):
			_build_queue.append(k)
	for sk in _drift_stage.keys():
		if not want_set.has(sk):
			_drift_stage.erase(sk)
	for rk in _drift_ready.keys():
		if not want_set.has(rk):
			_drift_ready.erase(rk)
	# Unload chunks past the unload radius.
	var drop: Array = []
	for k in _built.keys():
		if PropChunk.chunk_center_dir(k, chunk_depth).angle_to(dir) > ang_unload:
			drop.append(k)
	for k in drop:
		_unload_chunk(k)
	_advance_build(dir)
	_update_grass_band(dir)


## Build queued chunks within the frame budget, near first. R5: the drift pass
## and the chunk compute run on WorkerThreadPool workers (`_submit_async`),
## and this tick only polls finished records (`_poll_async`), builds chunks
## whose records are already cached, and keeps promotions first. A real
## per-frame tick never slices the drift on the main thread: it waits for the
## pool. A same-frame pump of update() calls (tests/probes without an await)
## and a single-core host keep the historical budgeted drift slice
## (DRIFT_SLICE_MS) so the stream still progresses; the slice still lands its
## ~100 ms drift scan over many ticks, never in one.
func _advance_build(viewer_dir: Vector3) -> void:
	var t0: int = Time.get_ticks_msec()
	var guard: int = 0
	# Merging finished worker records is cheap and must happen before the
	# build budget is measured, so a tick that collects a result still gets
	# the whole slice to insert its node.
	_poll_async()
	var deadline_us: int = Time.get_ticks_usec() + DRIFT_SLICE_MS * 1000
	var allow_slices: bool = _same_frame_pump or not _async_ok()
	# Promotions come FIRST: the chunk under the player's feet must carry its
	# colliders before a chunk 800 m out is emitted. A far chunk has no trunk
	# bodies and no authored detail forms, so walking into one must re-emit it
	# as near nodes -- same budget, same tick, never a stalled frame.
	while not _promote_queue.is_empty() and Time.get_ticks_msec() - t0 < BUILD_BUDGET_MS:
		var pk: int = _promote_queue.pop_front()
		if not _built.has(pk) or bool(_near_flags.get(pk, true)):
			continue
		_unload_chunk(pk)
		_build_chunk(pk, viewer_dir)
		if Time.get_ticks_msec() - t0 >= BUILD_BUDGET_MS:
			break

	while not _build_queue.is_empty() and guard < 64:
		guard += 1
		var k: int = _build_queue[0]
		if _built.has(k):
			_build_queue.pop_front()
			continue
		if not _cache.has(k):
			# No records yet: on a real tick the chunk waits for its worker;
			# only a same-frame pump / single-core host slices the drift here.
			if not allow_slices:
				break
			if not _drift_ready.has(k):
				if Time.get_ticks_usec() >= deadline_us:
					break
				if not _drift_step(k, deadline_us):
					break
		if Time.get_ticks_usec() >= deadline_us:
			break
		_build_queue.pop_front()
		_build_chunk(k, viewer_dir)
		if Time.get_ticks_usec() >= deadline_us:
			break
	# Feed the pool LAST: the main-thread snapshots a job needs (face bucket,
	# rock blockers, rock-field specs) can be expensive on a cold cell, so
	# they never eat the build slice above and are capped per tick.
	_submit_async()


## True when this host can run derive jobs off the main thread (a single-core
## host keeps the pure synchronous sliced path).
func _async_ok() -> bool:
	return provider != null and OS.get_processor_count() > 1


## Collect every finished worker job: its chunk records go into the LRU cache
## (and any partially staged drift for that key is dropped) so the next build
## tick finds a cache hit. Main thread only; never blocks.
func _poll_async() -> int:
	if _worker == null:
		return 0
	var merged: int = 0
	for item in _worker.poll():
		var k: int = int(item["key"])
		var res = item["result"]
		if not (res is Dictionary):
			continue
		if _cache.has(k):
			_async_dropped += 1
			_prefetch_pending.erase(k)
			continue
		_cache_put(k, res as Dictionary)
		_drift_stage.erase(k)
		_drift_ready.erase(k)
		_async_merged += 1
		merged += 1
		if _prefetch_pending.has(k):
			_prefetch_pending.erase(k)
			_prefetched[k] = true
			while _prefetched.size() > _PREFETCH_LOG_CAP:
				_prefetched.erase(_prefetched.keys()[0])
	return merged


## Keep the pool fed: submit the nearest queued chunks that are neither built,
## cached nor already in flight (bounded by ASYNC_INFLIGHT_MAX). Main thread
## only: the read-only snapshots a job needs are taken HERE so the worker never
## touches the layer's dictionaries.
func _submit_async() -> void:
	if not _async_ok() or _build_queue.is_empty() or _root == null:
		return
	if _worker == null:
		_worker = GenWorker.new()
		_worker.configure(ASYNC_INFLIGHT_MAX)
	if _worker.is_closed():
		return
	var t0: int = Time.get_ticks_usec()
	for k in _build_queue:
		if _worker.full():
			break
		var key: int = int(k)
		if _built.has(key) or _cache.has(key) or _worker.has_key(key):
			continue
		_submit_chunk_job(key)
		# At least one job per tick, then stop once the snapshot prep has
		# spent ~2 ms: a cold cell's face bucket is a one-time cost that must
		# not land four deep in one tick.
		if Time.get_ticks_usec() - t0 >= 2000:
			break


## Snapshot one chunk's main-thread-owned inputs, then hand the pure compute
## (staged drift + loose stones + chunk records) to a worker. The snapshots
## are fresh arrays: the worker reads them and mutates only its own locals.
func _submit_chunk_job(key: int) -> void:
	# Warm the provider's lazy main-thread books (structure seats, density
	# content record) before a worker reads them; both calls hit after the
	# first job, so the worker only ever reads warmed provider state.
	var centre: Vector3 = PropChunk.chunk_center_dir(key, chunk_depth)
	if provider.has_method("scatter_refusal"):
		provider.scatter_refusal(centre, "detail")
	if provider.has_method("tree_density"):
		provider.tree_density(provider.biome_id(centre))
	var face: int = PropChunk.face_of(key)
	_bucket_face_content(face)
	_bucket_deep_content(face)
	# _rock_blockers also buckets the neighbour faces (their lists are read on
	# the main thread here, never by the worker).
	var blockers: Array = _rock_blockers(key)
	var rocks: Array = (_rocks_by_chunk.get(key, []) as Array).duplicate()
	var boulders: Array = (_boulders_by_chunk.get(key, []) as Array).duplicate()
	var deep: Array = (_deep_by_chunk.get(key, []) as Array).duplicate()
	var field_specs: Array = (provider.rock_field_specs(key) as Array).duplicate() if provider.has_method("rock_field_specs") else []
	var has_stone: bool = provider.has_method("stone_density")
	# `self` is bound as an explicit argument so the Callable the pool holds
	# keeps this RefCounted layer alive for as long as the job can run (a
	# Callable target alone is a weak ObjectID reference).
	_worker.submit(key, Callable(self, "_async_job_run").bind(self, key, rocks, boulders, deep, blockers, field_specs, has_stone))


## WorkerThreadPool entry point. Pure math: the staged drift + loose-stone pass
## (_drift_advance at an unbounded slice) and the chunk compute. Reads the
## provider (its terrain-law caches are mutex-guarded) and the snapshots; the
## answer lands in the slot GenWorker hands in (the callable's return value is
## not read through wait_for_task_completion). `slot` comes FIRST because
## Callable.bind() prepends a later bind in front of earlier ones; `keep` is
## the layer, bound so the pool's Callable keeps it alive until the job is
## reaped.
func _async_job_run(slot: Dictionary, keep: Object, key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array, field_specs: Array, has_stone: bool) -> void:
	var layer = keep
	var st: Dictionary = layer._drift_begin(key, [], true)
	layer._drift_advance(st, 0)
	var staged: Dictionary = {"drift": st["drift"], "stones": st["stones"] if st["stones"] != null else []}
	slot["result"] = layer._compute_chunk(key, rocks, boulders, deep, blockers, field_specs, has_stone, staged)


## Drain every in-flight derive job and close the book (call before the layer
## is discarded; globe_clipmap.async_shutdown() calls this). A layer updated
## again afterwards opens a fresh book lazily.
func shutdown() -> void:
	if _worker != null:
		_worker.shutdown()
		_worker = null


## The one LRU insert (worker merge and the synchronous derive both use it).
func _cache_put(key: int, out: Dictionary) -> void:
	_cache[key] = out
	if not _cache_order.has(key):
		_cache_order.append(key)
	while _cache_order.size() > _cache_cap:
		var old = _cache_order.pop_front()
		_cache.erase(old)

## A chunk built while far is a silhouette batch: no trunk colliders, no
## authored detail forms. When the viewer walks inside the near radius it has
## to be re-emitted as near nodes, or the player walks through trunks and the
## ground loses its flowers. Queued (not rebuilt inline) so the emission stays
## inside the build budget.
func _queue_promotions(viewer_dir: Vector3) -> void:
	for k in _built.keys():
		if bool(_near_flags.get(k, true)) or _promote_queue.has(k):
			continue
		if _chunk_is_near(k, viewer_dir):
			_promote_queue.append(k)
	# Nearest first, like the build queue: the chunk under the player's feet
	# is the one whose colliders matter this second.
	_promote_queue.sort_custom(func(a, b):
		return PropChunk.chunk_center_dir(a, chunk_depth).dot(viewer_dir) > PropChunk.chunk_center_dir(b, chunk_depth).dot(viewer_dir))


## Build one chunk's scene node (near nodes or far batch) and cache it.
## True when the viewer stands within NEAR_RADIUS_M of the chunk's BOUNDS
## (0 inside the cell). Measured to the cell edge, never its centre: a
## depth-6 cell is ~350 m wide, so a centre test drops near-field cover
## (flowers, lichen, reeds, trunk colliders) in the chunk the player is in.
func _chunk_is_near(key: int, viewer_dir: Vector3) -> bool:
	return PropChunk.chunk_edge_dist_m(viewer_dir, key, radius_m, chunk_depth) <= NEAR_RADIUS_M


func _build_chunk(key: int, viewer_dir: Vector3) -> void:
	var data: Dictionary = _derive_chunk(key)
	var rocks: Array = []
	var node: Node3D = Node3D.new()
	node.name = "PropChunk_%d" % key
	_root.add_child(node)
	var center: Vector3 = PropChunk.chunk_center_dir(key, chunk_depth)
	var near: bool = _chunk_is_near(key, viewer_dir)
	_near_flags[key] = near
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
				_build_instance(inst, node, true)
		if not near_trees.is_empty():
			_build_near_tree_batch(near_trees, node)
		if not near_boulders.is_empty():
			_build_boulder_batch(near_boulders, node)
		if not near_details.is_empty():
			_build_detail_batch(near_details, node)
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
				_register_land_harvest(inst)
				far_details.append(inst)
			elif fam == FAMILY_BOULDER:
				far_boulders.append(inst)
			else:
				_build_instance(inst, node, false)
		if not far_trees.is_empty():
			_build_far_tree_batch(far_trees, node)
		if not far_boulders.is_empty():
			_build_boulder_batch(far_boulders, node)
		if not far_details.is_empty():
			_build_far_detail_batch(far_details, node)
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
			_build_tuft_batch(data["tufts"], node)
		if not data.get("stones", []).is_empty():
			_build_stone_batch(data["stones"], node)
	if not rocks.is_empty():
		_build_rock_batch(rocks, node)
	_built[key] = node
	_built_order.append(key)
	# The grass carpet is a NEAR-FIELD layer, so it is queued against the
	# viewer, not cached with the chunk (see _update_grass_band).
	if center.angle_to(viewer_dir) * radius_m <= GRASS_NEAR_M:
		_grass_enqueue(key, node)


func _unload_chunk(key: int) -> void:
	var node = _built.get(key)
	if node != null and is_instance_valid(node):
		node.queue_free()
	_built.erase(key)
	_built_order.erase(key)
	_near_flags.erase(key)
	_promote_queue.erase(key)
	_chunk_nodes.erase(key)


## Keep the near-field grass carpet in step with the viewer: enqueue a carpet
## for a chunk that just entered the band, drop one that left, and advance the
## pending derives inside the frame budget (a 13k-blade carpet is cheap with a
## warm sector cache but must never land in one unbudgeted tick).
func _update_grass_band(viewer_dir: Vector3) -> void:
	if _root == null or provider == null or not provider.has_method("grass_density"):
		return
	for k in _built.keys():
		var node = _built.get(k)
		if node == null or not is_instance_valid(node):
			continue
		var dist: float = PropChunk.chunk_center_dir(k, chunk_depth).angle_to(viewer_dir) * radius_m
		var grass = _chunk_child(k, "Grass")
		if grass != null and not is_instance_valid(grass):
			_chunk_child_set(k, "Grass", null)
			grass = null
		if dist <= GRASS_NEAR_M:
			if grass == null:
				_grass_enqueue(k, node)
		elif dist > GRASS_KEEP_M and grass != null:
			grass.queue_free()
			_chunk_child_set(k, "Grass", null)
			_grass_jobs.erase(k)
	_grass_advance(GRASS_BUDGET_MS)


## Queue one chunk's carpet. The blade count is the provider's density times
## the chunk area (stochastic, so a sparse band still gets some).
func _chunk_child(key: int, child_name: String):
	var entry = _chunk_nodes.get(key)
	if entry == null:
		return null
	return entry.get(child_name)


func _chunk_child_set(key: int, child_name: String, node) -> void:
	var entry = _chunk_nodes.get(key)
	if entry == null:
		entry = {}
		_chunk_nodes[key] = entry
	entry[child_name] = node


func _grass_enqueue(key: int, node: Node3D) -> void:
	if _grass_jobs.has(key):
		return
	var area_km2: float = PropChunk.chunk_area_km2(radius_m, chunk_depth)
	var bid: int = provider.biome_id(PropChunk.chunk_center_dir(key, chunk_depth))
	var n: int = _stochastic_count(provider.grass_density(bid) * area_km2 * Quality.mult("grass"), _chunk_rng(key, "gcount", false))
	if n <= 0:
		return
	_grass_jobs[key] = {
		"node": node,
		"target": mini(n, GRASS_PER_CHUNK_CAP),
		"blades": [],
		"attempts": 0,
		"rng": _chunk_rng(key, "grass", true),
		"sea": provider.sea_level(),
	}


## Place pending grass blades for at most `budget_ms`, one chunk at a time,
## then install that chunk's MultiMesh. Resumable: the RNG and the blade list
## live on the job, so a carpet split over frames is byte-identical to one
## derived in a single pass.
func _grass_advance(budget_ms: float) -> void:
	if _grass_jobs.is_empty():
		return
	var t0: int = Time.get_ticks_msec()
	while not _grass_jobs.is_empty() and float(Time.get_ticks_msec() - t0) < budget_ms:
		var key: int = int(_grass_jobs.keys()[0])
		var job: Dictionary = _grass_jobs[key]
		var node = job["node"]
		if node == null or not is_instance_valid(node):
			_grass_jobs.erase(key)
			continue
		var rng: RandomNumberGenerator = job["rng"]
		var blades: Array = job["blades"]
		var target: int = int(job["target"])
		while blades.size() < target and int(job["attempts"]) < target * 2 \
				and float(Time.get_ticks_msec() - t0) < budget_ms:
			job["attempts"] = int(job["attempts"]) + 1
			var dir: Vector3 = PropChunk.cell_point(key, rng.randf(), rng.randf(), chunk_depth)
			if provider.grass_density(provider.biome_id(dir)) <= 0.0:
				continue
			var h: float = provider.ground_height(dir)
			if h < float(job["sea"]) - 0.6:
				continue
			if not _cover_legal(dir, h, "grass"):
				continue
			var yaw_v: float = rng.randf_range(0.0, TAU)
			# Per-clump tint: derived from the site itself (no extra RNG draw),
			# so a split derive stays byte-identical to one pass.
			var tone_v: float = fposmod(sin(dir.x * 131.7 + dir.z * 71.3 + yaw_v * 3.1) * 43758.5453, 1.0)
			blades.append({"dir": dir, "h": h,
				"scale": rng.randf_range(0.55, 1.65), "yaw": yaw_v, "tone": tone_v})
		var done: bool = blades.size() >= target or int(job["attempts"]) >= target * 2
		# Install a partial carpet once it is thick enough to read, so a
		# cold-cache derive still puts grass on the ground while it finishes;
		# the finished carpet replaces it (one rebuild, not one per slice).
		if not blades.is_empty() and (done or (not bool(job.get("installed", false)) \
				and blades.size() >= GRASS_PARTIAL_MIN)):
			_chunk_child_set(key, "Grass", _build_grass_batch(blades, node, key))
			job["installed"] = true
		if done:
			_grass_jobs.erase(key)


## DERIVE one chunk (synchronous door: tests, derive_fresh, direct callers,
## the single-core path and the same-frame pump fallback). Takes the main-thread
## snapshots, runs the pure compute (`_compute_chunk`, the same body a worker
## runs) and caches the result. Returns { "instances": [...], "tufts": [...],
## "stones": [...] }.
func _derive_chunk(key: int, allow_stage: bool = true) -> Dictionary:
	var cached = _cache.get(key)
	if cached != null:
		return cached
	# Rocks + boulders + deep beds: bucket the face on the main thread (the
	# lazy per-face books), then snapshot this chunk's lists for the compute.
	var face: int = PropChunk.face_of(key)
	_bucket_face_content(face)
	_bucket_deep_content(face)
	# THE OCCUPANCY LAW: flora does not grow inside stone. Rocks and boulders
	# are placed first, so their footprints are known here; every later family
	# rejects a site that lands inside one (a tree trunk through a boulder was
	# the visible half of "layers colliding"). Neighbour chunks are included:
	# a rock bucketed into the next chunk still occupies this one's border.
	var blockers: Array = _rock_blockers(key)
	var field_specs: Array = provider.rock_field_specs(key) if provider.has_method("rock_field_specs") else []
	var has_stone: bool = provider.has_method("stone_density")
	# Round 14: lichen / wildflower drifts (decorative colonies, batched).
	# A staged prep (drift + loose stones, derived in time slices inside the
	# build budget) is consumed here; a direct derive (tests, derive_fresh)
	# runs the same one-owner passes synchronously.
	var staged: Dictionary = {}
	if allow_stage and _drift_ready.has(key):
		staged = _drift_ready[key]
		_drift_ready.erase(key)
		_drift_stage.erase(key)
	else:
		_drift_stage.erase(key)
	var out: Dictionary = _compute_chunk(key, _rocks_by_chunk.get(key, []), _boulders_by_chunk.get(key, []),
			_deep_by_chunk.get(key, []), blockers, field_specs, has_stone, staged)
	_cache_put(key, out)
	return out


## PURE chunk compute: the body BOTH the synchronous derive and the
## WorkerThreadPool job run. Reads the provider + the read-only snapshots it
## is handed (rocks / boulders / deep / blockers / rock-field specs) and writes
## only its local `out`; it never touches `_cache`, `_drift_*`, `_built` or
## any per-face book. `staged` is the finished staged drift prep (drift +
## stones) or {} for the direct drift pass.
func _compute_chunk(key: int, rocks: Array, boulders: Array, deep: Array, blockers: Array,
		field_specs: Array, has_stone: bool, staged: Dictionary) -> Dictionary:
	var out: Dictionary = {"key": key, "instances": [], "tufts": [], "stones": []}
	var center: Vector3 = PropChunk.chunk_center_dir(key, chunk_depth)
	var area_km2: float = PropChunk.chunk_area_km2(radius_m, chunk_depth)
	var bid: int = provider.biome_id(center)
	var sea: float = provider.sea_level()
	for r in rocks:
		out["instances"].append(r)
	for b in boulders:
		out["instances"].append(b)
	# The rock FIELD (the density layer): this chunk's own rocks, derived
	# from the chunk key so the walk law reads the same list (rock_top_height).
	# Landmarks above are the rare hero rocks; these are the field that makes
	# a plain, a scree apron or a highland rise read as stone.
	var fi: int = 0
	var facc: int = _chunk_acc(key)
	for s in field_specs:
		var fd: Vector3 = s.dir
		var fh: float = provider.ground_height(fd)
		if fh < sea - 0.6:
			continue
		if _in_standing_water(fd, fh):
			continue
		if _scatter_refused(fd, "rock") != "":
			continue
		var frec: Dictionary = {"family": FAMILY_ROCK, "dir": fd, "h": fh,
				"scale": s.scale, "yaw": s.yaw, "face": PropChunk.face_of(key)}
		_scree_for(frec, facc, fi, fd, fh, float(s.scale))
		out["instances"].append(frec)
		fi += 1
	for bed in deep:
		out["instances"].append(bed)
	# Trees. Count = density * area with UNBIASED stochastic rounding, so a
	# small chunk still gets a tree some of the time and the average matches
	# the density (a plain round() would zero every chunk below 0.5 expected).
	var tree_density: float = provider.tree_density(bid) * Quality.mult("tree")
	var tree_n: int = _stochastic_count(tree_density * area_km2, _chunk_rng(key, "tcount"))
	if tree_n > 0:
		_derive_trees(key, tree_n, out, blockers)
	# Detail props (the dense near-field layer: tufts, flowers, mushrooms,
	# mycelium, shells, wrack, cattail, bush, ore).
	var detail_density: float = provider.detail_density(bid) * Quality.mult("detail")
	var detail_n: int = _stochastic_count(detail_density * area_km2, _chunk_rng(key, "dcount", false))
	if detail_n > 0:
		_derive_details(key, detail_n, out, blockers)
	if not staged.is_empty():
		for rec in staged.get("drift", []):
			# The staged pass runs WITHOUT the rock-blocker list (building it
			# costs a face bucket); the occupancy law is applied here, where
			# the chunk's blockers are already in hand.
			if _blocked_by_rock(rec["dir"], blockers, DETAIL_CLEAR_M):
				continue
			out["instances"].append(rec)
	else:
		_derive_flora_drift(key, out, blockers)
	# Loose stones (batched: one MultiMesh per chunk, so density is cheap).
	if has_stone:
		if not staged.is_empty():
			# Staged stones are filtered against the rocks AND the trees derived
			# above (the sync loop sees the same blockers when it runs).
			var sb: Array = blockers.duplicate()
			_append_tree_blockers(out, sb)
			for rec in staged.get("stones", []):
				if _blocked_by_rock(rec["dir"], sb, STONE_CLEAR_M):
					continue
				out["stones"].append(rec)
		else:
			var stone_density: float = provider.stone_density(bid) * Quality.mult("stone")
			var stone_n: int = _stochastic_count(stone_density * area_km2, _chunk_rng(key, "scount"))
			if stone_n > 0:
				_derive_stones(key, stone_n, out, blockers)
	return out


## A standing-water sheet (river / high pond) above this much over the ground
## drowns a trunk or a stone. Shallows stay legal for the small plants that
## belong in them (cattails, mycelium); trees, rocks and boulders do not.
const WATER_MARGIN: float = 0.08

func _in_standing_water(dir: Vector3, h: float) -> bool:
	if provider == null or not provider.has_method("water_surface"):
		return false
	var ws: float = float(provider.water_surface(dir))
	return ws > -1.0e8 and ws > h + WATER_MARGIN


## The world's AUTHORED-GROUND refusal at a site ("" = the ground is soil).
## The provider answers for surfaces it builds rather than grows -- the cartway
## deck is drawn ground, so nothing plants on it. A provider that does not
## answer (the moon, the underworld) inherits no refusals. `family` is this
## layer's roster name, so a surface can refuse a blocker and keep its cover
## (the boot plaza takes no tree but keeps its grass carpet).
func _scatter_refused(dir: Vector3, family: String) -> String:
	if provider == null or not provider.has_method("scatter_refusal"):
		return ""
	return str(provider.scatter_refusal(dir, family))


## THE COVER LAW: a ground-cover site (a grass blade, a detail prop) may stand
## only on soil -- never on authored ground (the cartway deck) and never under
## standing water. The carpet (`_grass_advance`) and the detail/tuft field both
## ask it, so a road or a riverbed cannot grow either one. (The chunk record
## once carried its own blade list too; that path had no caller and is gone --
## the carpet is the one grass the player walks on.)
func _cover_legal(dir: Vector3, h: float, family: String) -> bool:
	if _scatter_refused(dir, family) != "":
		return false
	return not _in_standing_water(dir, h)


## Loose stones: the batched pebble/scree layer. Pure derive (no scene nodes),
## so it is safe on the clipmap's worker threads; the build is one MultiMesh.
## Trees are blockers for the ground layer too: a flower or a pebble inside a
## trunk is the same collision one layer down. The radius is the renderer's
## (0.22 * the species' trunk width multiplier, the trunk's base radius).
func _append_tree_blockers(out: Dictionary, blockers: Array) -> void:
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
func _rock_blockers(key: int) -> Array:
	var out: Array = []
	var keys: Array = [key]
	var n: int = PropChunk.cells_per_edge(chunk_depth)
	var c: Vector2i = PropChunk.cell_of(key)
	if c.x == 0 or c.y == 0 or c.x + c.y >= n - 1:
		keys = PropChunk.chunks_in_radius(PropChunk.chunk_center_dir(key, chunk_depth),
			PropChunk.chunk_angular_radius(chunk_depth) * 1.5, chunk_depth)
	else:
		var f: int = PropChunk.face_of(key)
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			keys.append(PropChunk.make_key(f, c.x + off.x, c.y + off.y))
	for k in keys:
		_bucket_face_content(PropChunk.face_of(k))
		for rec in _rocks_by_chunk.get(k, []):
			out.append({"dir": rec["dir"], "r": TerrainGen.ROCK_RADIUS * float(rec["scale"])})
		for rec in _boulders_by_chunk.get(k, []):
			out.append({"dir": rec["dir"], "r": float(rec["radius"])})
		if provider.has_method("rock_field_specs"):
			for s in provider.rock_field_specs(k):
				out.append({"dir": s.dir, "r": TerrainGen.ROCK_RADIUS * float(s.scale)})
	return out


## True when `dir` falls inside a rock footprint plus `pad` metres.
func _blocked_by_rock(dir: Vector3, blockers: Array, pad: float) -> bool:
	for b in blockers:
		var ang: float = (float(b["r"]) + pad) / radius_m
		if (dir - b["dir"]).length_squared() < ang * ang:
			return true
	return false


func _derive_stones(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	_append_tree_blockers(out, blockers)
	var rng: RandomNumberGenerator = _chunk_rng(key, "stone")
	var sea: float = provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 2:
		attempts += 1
		var dir: Vector3 = PropChunk.cell_point(key, rng.randf(), rng.randf(), chunk_depth)
		if provider.stone_density(provider.biome_id(dir)) <= 0.0:
			continue
		var h: float = provider.ground_height(dir)
		if h < sea - 0.4:
			continue
		if _in_standing_water(dir, h):
			continue
		if _scatter_refused(dir, "stone") != "":
			continue
		if _blocked_by_rock(dir, blockers, STONE_CLEAR_M):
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


func _derive_trees(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	var rng: RandomNumberGenerator = _chunk_rng(key, "tree")
	var sea: float = provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 3:
		attempts += 1
		var u: float = rng.randf()
		var v: float = rng.randf()
		var dir: Vector3 = PropChunk.cell_point(key, u, v, chunk_depth)
		var bid: int = provider.biome_id(dir)
		if provider.tree_density(bid) <= 0.0:
			continue
		var h: float = provider.ground_height(dir)
		if h < sea - 0.6:
			continue
		if _in_standing_water(dir, h):
			continue
		if _scatter_refused(dir, "tree") != "":
			continue
		if _blocked_by_rock(dir, blockers, TREE_CLEAR_M):
			continue
		var sp: int = provider.species_at(dir)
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
func _derive_details(key: int, count: int, out: Dictionary, blockers: Array) -> void:
	_append_tree_blockers(out, blockers)
	# The site PLACEMENT (and every harvestable kind's params) is anchored:
	# world-seed only, so the drawn prop is the gatherable node across days.
	var rng: RandomNumberGenerator = _chunk_rng(key, "detail", false)
	# The tuft field is the decorative band (grass): it mixes the session
	# salt so the meadow look recombines between days (FIELD-2 split).
	var tuft_rng: RandomNumberGenerator = _chunk_rng(key, "tuft", true)
	var sea: float = provider.sea_level()
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 3:
		attempts += 1
		var u: float = rng.randf()
		var v: float = rng.randf()
		var dir: Vector3 = PropChunk.cell_point(key, u, v, chunk_depth)
		var bid: int = provider.biome_id(dir)
		if provider.detail_density(bid) <= 0.0:
			continue
		var h: float = provider.ground_height(dir)
		if h < sea - 0.6:
			continue
		var refusal: String = _scatter_refused(dir, "detail")
		var kind: int = _detail_kind(bid, rng)
		if kind < 0:
			continue
		# Round 14: alpine is fully snow-covered (snow_cover >= SNOW_COVER_MAX
		# on every alpine point), so the snow-buried refusal killed every
		# alpine detail -- lichen and stonecrop included. Lichen crusts rock,
		# so it is the ONE detail allowed on snow; road, settlement and
		# structure refusals still hold for it.
		if refusal != "" and not (kind == KIND_LICHEN and refusal == "snow"):
			continue
		if _blocked_by_rock(dir, blockers, DETAIL_CLEAR_M):
			continue
		# THE SHALLOW LAW: standing water drowns a land plant. The marsh's own
		# cattail and the wet bands' mycelium are the plants that BELONG in the
		# shallows, so they stay legal; a flower or a mushroom on a riverbed is
		# flora under a sheet.
		if _in_standing_water(dir, h) and kind != KIND_CATTAIL and kind != KIND_MYCELIUM:
			continue
		if kind == KIND_TUFT:
			# The tuft field is one MultiMesh per chunk (the batch law); each
			# site is a CLUMP (top-10 win 6), not one lone blade.
			_append_tuft_clump(dir, h, bid, out, tuft_rng)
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
				_append_flora_record(kind, rng, rec)
			KIND_MARISCO:
				rec["h_m"] = rng.randf_range(0.85, 1.50)
				rec["tint"] = rng.randf()
				rec["n"] = 4 + rng.randi() % 4
				rec["yaw"] = rng.randf_range(0.0, TAU)
			KIND_WILDFLOWER:
				_append_flora_record(kind, rng, rec)
			KIND_DRYGRASS, KIND_BROADLEAF, KIND_PINESAPLING:
				_append_flora_record(kind, rng, rec)
			_:
				rec["scale"] = rng.randf_range(0.7, 1.6)
				rec["yaw"] = rng.randf_range(0.0, TAU)
		out["instances"].append(rec)
		placed += 1
		if kind == KIND_WILDFLOWER and (bid == TerrainGen.BiomeId.GRASSLAND \
				or bid == TerrainGen.BiomeId.SAVANNA or bid == TerrainGen.BiomeId.ALPINE_MEADOW):
			# Top-10 win 6: a ladder wildflower site grows a companion patch so
			# one site reads as a small drift.
			placed += _append_wildflower_companion(rec, out, rng, blockers, sea)


## A tuft CLUMP (top-10 win 6): one tall centre tuft (0.95-1.40) plus 1-3
## shorter rim tufts 0.36-0.86 m out on the tangent plane, shrinking with
## reach so each clump reads as a tussock instead of a field of identical
## single blades. Lush wet biomes get the fuller 3-4 member clumps, the dry
## bands the 2-3 member ones. Deterministic from `tuft_rng` (the salted
## decorative stream); every rim tuft samples ground_height at its OWN dir
## and is skipped when it would stand in water. Paint only: tufts are never
## harvested, so no site_id is minted.
func _append_tuft_clump(dir: Vector3, h: float, bid: int, out: Dictionary, rng: RandomNumberGenerator) -> void:
	var lush: bool = bid == TerrainGen.BiomeId.FOREST or bid == TerrainGen.BiomeId.JUNGLE \
			or bid == TerrainGen.BiomeId.SWAMP or bid == TerrainGen.BiomeId.GRASSLAND \
			or bid == TerrainGen.BiomeId.ALPINE_MEADOW or bid == TerrainGen.BiomeId.SAVANNA
	var rim_n: int = (2 + rng.randi() % 2) if lush else (1 + rng.randi() % 2)
	out["tufts"].append({"dir": dir, "h": h,
			"scale": rng.randf_range(0.95, 1.40), "yaw": rng.randf_range(0.0, TAU),
			"clump_n": rim_n + 1})
	var frame: Basis = _tangent_basis(dir, 0.0)
	var sea: float = provider.sea_level()
	var base_ang: float = rng.randf_range(0.0, TAU)
	for k in range(rim_n):
		var ang: float = base_ang + TAU * float(k) / float(rim_n) + rng.randf_range(-0.42, 0.42)
		var reach: float = rng.randf_range(0.36, 0.86)
		var side: Vector3 = frame.x * cos(ang) + frame.z * sin(ang)
		var sdir: Vector3 = (dir + side * (reach / radius_m)).normalized()
		var falloff: float = 1.0 - 0.42 * (reach / 0.86)
		var sscale: float = rng.randf_range(0.72, 1.05) * falloff
		var syaw: float = rng.randf_range(0.0, TAU)
		var sh: float = provider.ground_height(sdir)
		if sh < sea - 0.6 or _in_standing_water(sdir, h) or _in_standing_water(sdir, sh):
			continue
		out["tufts"].append({"dir": sdir, "h": sh, "scale": sscale, "yaw": syaw, "clump_n": 0})


## A companion wildflower patch 0.8-1.6 m from a ladder site (same palette
## stop, hue nudged <= 0.06) so one wildflower site reads as a small drift
## (top-10 win 6). Returns 1 when a patch was appended, 0 when the site
## rolled no companion or the spot was refused (water / road / snow / rock).
func _append_wildflower_companion(base: Dictionary, out: Dictionary, rng: RandomNumberGenerator, blockers: Array, sea: float) -> int:
	if rng.randf() < 0.25:
		return 0
	var dir: Vector3 = base["dir"]
	var frame: Basis = _tangent_basis(dir, 0.0)
	var ang: float = rng.randf_range(0.0, TAU)
	var reach: float = rng.randf_range(0.8, 1.6)
	var cdir: Vector3 = (dir + (frame.x * cos(ang) + frame.z * sin(ang)) * (reach / radius_m)).normalized()
	var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": KIND_WILDFLOWER, "dir": cdir, "h": 0.0,
			"bid": int(base.get("bid", -1)), "site_id": "%s_c" % str(base.get("site_id", "hs"))}
	_append_flora_record(KIND_WILDFLOWER, rng, rec)
	rec["pal"] = int(base.get("pal", 0))
	rec["hue"] = fposmod(float(base.get("hue", 0.5)) + rng.randf_range(-0.06, 0.06), 1.0)
	var ch: float = provider.ground_height(cdir)
	if ch < sea - 0.6:
		return 0
	if _scatter_refused(cdir, "detail") != "":
		return 0
	if _blocked_by_rock(cdir, blockers, DETAIL_CLEAR_M):
		return 0
	if _in_standing_water(cdir, ch):
		return 0
	rec["h"] = ch
	out["instances"].append(rec)
	return 1



## Round-14 flora params (one owner for the ladder record AND the drift
## record): a lichen colony 1.1-2.1 m across with upright stonecrop crests up
## to ~0.9 m, and a wildflower patch 1.1-2.2 m across with 5-8 blooms on
## stems 0.45-0.9 m -- tall enough to clear the grass carpet so the petals
## read from the third-person camera.
func _append_flora_record(kind: int, rng: RandomNumberGenerator, rec: Dictionary) -> void:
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


## Round-15 drift palette: which drift kinds (and sites per km2 of each) a
## biome grows. The list order is the primary-first order; a biome with one
## entry keeps the round-14 behaviour (no extra draw, one kind), while a
## two-kind biome (steppe, savanna) picks by density weight at each site.
func _drift_kinds(bid: int) -> Array:
	match bid:
		TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.ALPINE:
			return [[KIND_LICHEN, LICHEN_DRIFT_KM2]]
		TerrainGen.BiomeId.STEPPE:
			return [[KIND_LICHEN, LICHEN_DRIFT_KM2], [KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.BADLANDS:
			return [[KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.ALPINE_MEADOW:
			return [[KIND_WILDFLOWER, WILDFLOWER_DRIFT_KM2]]
		TerrainGen.BiomeId.SAVANNA:
			return [[KIND_WILDFLOWER, WILDFLOWER_DRIFT_KM2], [KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.JUNGLE, TerrainGen.BiomeId.SWAMP:
			return [[KIND_BROADLEAF, BROADLEAF_DRIFT_KM2]]
		TerrainGen.BiomeId.TAIGA:
			return [[KIND_PINESAPLING, PINESAPLING_DRIFT_KM2]]
	return []


## The primary drift kind for a biome (compat read; the palette above is the
## owner). -1 when the biome grows no drift.
func _drift_kind_for(bid: int) -> int:
	var kinds: Array = _drift_kinds(bid)
	if kinds.is_empty():
		return -1
	return int((kinds[0] as Array)[0])


## The biome's total drift density (sites per km2 across its palette).
func _drift_total_km2(bid: int) -> float:
	var total: float = 0.0
	for entry in _drift_kinds(bid):
		total += float((entry as Array)[1])
	return total


func _drift_density_km2(kind: int) -> float:
	if kind == KIND_LICHEN:
		return LICHEN_DRIFT_KM2
	if kind == KIND_WILDFLOWER:
		return WILDFLOWER_DRIFT_KM2
	if kind == KIND_DRYGRASS:
		return DRYGRASS_DRIFT_KM2
	if kind == KIND_BROADLEAF:
		return BROADLEAF_DRIFT_KM2
	if kind == KIND_PINESAPLING:
		return PINESAPLING_DRIFT_KM2
	return 0.0


## Pick the drift kind for one site from the biome's palette. A one-entry
## palette returns WITHOUT an rng draw, so single-kind biomes keep the exact
## round-14 record stream; a multi-kind palette draws once and picks by
## density weight.
func _pick_drift_kind(kinds: Array, rng: RandomNumberGenerator) -> int:
	if kinds.is_empty():
		return -1
	if kinds.size() == 1:
		return int((kinds[0] as Array)[0])
	var total: float = 0.0
	for entry in kinds:
		total += float((entry as Array)[1])
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for entry in kinds:
		acc += float((entry as Array)[1])
		if roll <= acc:
			return int((entry as Array)[0])
	return int((kinds[kinds.size() - 1] as Array)[0])


## Round 14: the lichen / wildflower DRIFT pass. Decorative colonies at a
## field density, seeded per chunk (world seed only, deterministic). Every
## colony is a normal detail record of KIND_LICHEN or KIND_WILDFLOWER, so the
## near batch paints it with the same builder as the ladder sites. A cell
## that straddles a biome border places each colony by its OWN biome.
## Synchronous drift pass (tests, `derive_fresh`, direct callers): runs the
## one-owner stage to completion and appends its records.
func _derive_flora_drift(key: int, out: Dictionary, blockers: Array) -> void:
	var st: Dictionary = _drift_begin(key, blockers, false)
	_drift_advance(st, 0)
	for rec in st["drift"]:
		out["instances"].append(rec)


## Fresh staged-prep state for one chunk (RNGs seeded, nothing sampled yet):
## the flora drift records plus the loose-stone batch (skipped when
## `want_stones` is false, the drift-only test caller).
func _drift_begin(key: int, blockers: Array, want_stones: bool = true) -> Dictionary:
	return {"key": key, "blockers": blockers, "rng": _chunk_rng(key, "flora_drift", false),
		"probed": false, "want": 0, "placed": 0, "attempts": 0,
		"drift": [], "stones": [] if want_stones else null,
		"stone_rng": _chunk_rng(key, "stone"), "stone_probed": not want_stones,
		"stone_want": 0, "stone_placed": 0, "stone_attempts": 0,
		"sea": provider.sea_level()}


## The drift pass loop, resumable: advances until `deadline_us`
## (Time.get_ticks_usec(); <= 0 = run to completion). TRUE when complete.
## The RNG OBJECT carries its state between slices, so a sliced run emits
## the identical record list as the synchronous run.
func _drift_advance(st: Dictionary, deadline_us: int) -> bool:
	var key: int = int(st["key"])
	if not bool(st["probed"]):
		st["probed"] = true
		# A cell can straddle a biome border: the round-14 steppe sample stood
		# in a cell whose centre is badlands, so a centre-only gate skipped the
		# whole cell's drift. Probe the centre plus the four quadrants instead.
		var probes: Array = [PropChunk.chunk_center_dir(key, chunk_depth),
			PropChunk.cell_point(key, 0.25, 0.25, chunk_depth),
			PropChunk.cell_point(key, 0.75, 0.25, chunk_depth),
			PropChunk.cell_point(key, 0.25, 0.75, chunk_depth),
			PropChunk.cell_point(key, 0.75, 0.75, chunk_depth)]
		var per_km2: float = 0.0
		for probe in probes:
			per_km2 = maxf(per_km2, _drift_total_km2(provider.biome_id(probe)))
		var want: int = 0
		if per_km2 > 0.0:
			var area_km2: float = PropChunk.chunk_area_km2(radius_m, chunk_depth)
			want = _stochastic_count(per_km2 * area_km2 * Quality.mult("detail"),
				_chunk_rng(key, "flora_drift_count", false))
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
			var dir: Vector3 = PropChunk.cell_point(key, rng.randf(), rng.randf(), chunk_depth)
			var bid: int = provider.biome_id(dir)
			var kinds: Array = _drift_kinds(bid)
			if kinds.is_empty():
				continue
			var kind: int = _pick_drift_kind(kinds, rng)
			if kind < 0:
				continue
			var h: float = provider.ground_height(dir)
			if h < sea - 0.6:
				continue
			var refusal: String = _scatter_refused(dir, "detail")
			if refusal != "" and not (kind == KIND_LICHEN and refusal == "snow"):
				continue
			if _blocked_by_rock(dir, blockers, DETAIL_CLEAR_M):
				continue
			if _in_standing_water(dir, h):
				continue
			var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": dir, "h": h,
					"bid": bid, "site_id": "fd_%d_%d" % [key, placed]}
			_append_flora_record(kind, rng, rec)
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
				var base_frame: Basis = _tangent_basis(dir, 0.0)
				var base_pal: int = int(rec.get("pal", 0))
				var base_hue: float = float(rec.get("hue", 0.5))
				for ci in range(cluster_want):
					var cang: float = TAU * float(ci) / float(maxi(cluster_want, 1)) + rng.randf_range(-0.5, 0.5)
					var creach: float = rng.randf_range(0.8, 2.2)
					var cdir: Vector3 = (dir + (base_frame.x * cos(cang) + base_frame.z * sin(cang)) * (creach / radius_m)).normalized()
					var crec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": cdir, "h": 0.0,
							"bid": bid, "site_id": "fd_%d_%d" % [key, placed]}
					_append_flora_record(kind, rng, crec)
					crec["pal"] = base_pal
					crec["hue"] = fposmod(base_hue + rng.randf_range(-0.06, 0.06), 1.0)
					var ch2: float = provider.ground_height(cdir)
					if ch2 < sea - 0.6:
						continue
					if _scatter_refused(cdir, "detail") != "":
						continue
					if _blocked_by_rock(cdir, blockers, DETAIL_CLEAR_M):
						continue
					if _in_standing_water(cdir, ch2):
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
		if provider.has_method("stone_density"):
			var cbid: int = provider.biome_id(PropChunk.chunk_center_dir(key, chunk_depth))
			var area_s: float = PropChunk.chunk_area_km2(radius_m, chunk_depth)
			sw = _stochastic_count(provider.stone_density(cbid) * Quality.mult("stone") * area_s,
				_chunk_rng(key, "scount"))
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
			var dir: Vector3 = PropChunk.cell_point(key, srng.randf(), srng.randf(), chunk_depth)
			if provider.stone_density(provider.biome_id(dir)) <= 0.0:
				continue
			var h: float = provider.ground_height(dir)
			if h < ssea - 0.4:
				continue
			if _in_standing_water(dir, h):
				continue
			if _scatter_refused(dir, "stone") != "":
				continue
			if _blocked_by_rock(dir, sblock, STONE_CLEAR_M):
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
func _drift_step(key: int, deadline_us: int) -> bool:
	if _drift_ready.has(key):
		return true
	var st: Dictionary = _drift_stage.get(key, {})
	if st.is_empty():
		if _drift_stage.size() >= _DRIFT_STAGE_CAP:
			# Evict an abandoned stage (a stale prefetch target), never the
			# chunk the build queue is waiting on.
			var protected: int = int(_build_queue[0]) if not _build_queue.is_empty() else -1
			for sk in _drift_stage.keys():
				if int(sk) != protected:
					_drift_stage.erase(sk)
					break
		st = _drift_begin(key, [])
		_drift_stage[key] = st
	if not _drift_advance(st, deadline_us):
		return false
	_drift_stage.erase(key)
	_drift_ready[key] = {"drift": st["drift"], "stones": st["stones"] if st["stones"] != null else []}
	if _drift_ready.size() > _DRIFT_READY_CAP:
		_drift_ready.erase(_drift_ready.keys()[0])
	return true


## The detail kind for a biome (mirrors the retired streamer's tier ladder).
func _detail_kind(bid: int, rng: RandomNumberGenerator) -> int:
	# A world may own the biome->kind law (BiomeBand family dispatch); the
	# provider returns -2 to defer to this built-in main-world ladder.
	if provider != null and provider.has_method("detail_kind"):
		var owned: int = provider.detail_kind(bid, rng)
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
func _bucket_face_content(face: int) -> void:
	if _rocks_faces_done.has(face):
		return
	_rocks_faces_done[face] = true
	var sea: float = provider.sea_level()
	var face_acc: int = _face_acc(face)
	var rock_i: int = 0
	for s in provider.rock_specs(face):
		var d: Vector3 = s.dir
		var h: float = provider.ground_height(d)
		if h < sea - 0.6:
			continue
		if _in_standing_water(d, h):
			continue
		if _scatter_refused(d, "rock") != "":
			continue
		var k: int = PropChunk.chunk_for_dir(d, chunk_depth)
		if not _rocks_by_chunk.has(k):
			_rocks_by_chunk[k] = []
		var rec: Dictionary = {"family": FAMILY_ROCK, "dir": d, "h": h,
				"scale": s.scale, "yaw": s.yaw, "face": face}
		_scree_for(rec, face_acc, rock_i, d, h, float(s.scale))
		_rocks_by_chunk[k].append(rec)
		rock_i += 1
	var boulder_i: int = 0
	for b in provider.boulder_specs(face):
		var d2: Vector3 = b.dir
		var h2: float = provider.ground_height(d2)
		if h2 < sea - 0.6:
			continue
		if _in_standing_water(d2, h2):
			continue
		if _scatter_refused(d2, "boulder") != "":
			continue
		var k2: int = PropChunk.chunk_for_dir(d2, chunk_depth)
		if not _boulders_by_chunk.has(k2):
			_boulders_by_chunk[k2] = []
		var rec2: Dictionary = {"family": FAMILY_BOULDER, "dir": d2, "h": h2,
				"radius": b.radius, "yaw": b.yaw, "face": face}
		_collar_for(rec2, face_acc, boulder_i, d2, float(b.radius))
		_boulders_by_chunk[k2].append(rec2)
		boulder_i += 1


## The scree collar (v7): in the rocky bands (alpine/tundra/badlands) each
## rock drops a seeded 2..4-rubble collar on its rim. Pure paint -- no
## walk-cap change (the rubble sits below the cap the rock already raises).
## Computed once per rock at bucket time (deterministic from the face seed).
func _scree_for(rec: Dictionary, face_acc: int, rock_i: int, dir: Vector3, h: float, scale: float) -> void:
	var bid: int = provider.biome_id(dir)
	if bid != TerrainGen.BiomeId.ALPINE and bid != TerrainGen.BiomeId.TUNDRA \
			and bid != TerrainGen.BiomeId.BADLANDS:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = (face_acc * 131 + rock_i * 7 + 3) % 9007199254740991
	var rock_r: float = radius_m + ground_lift + h + TerrainGen.ROCK_EMBED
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
func _collar_for(rec: Dictionary, face_acc: int, boulder_i: int, dir: Vector3, radius: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = (face_acc * 257 + boulder_i * 13 + 5) % 9007199254740991
	var boulder_r: float = radius_m + ground_lift + radius * 0.28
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
func _bucket_deep_content(face: int) -> void:
	if _deep_faces_done.has(face):
		return
	_deep_faces_done[face] = true
	if provider == null or not provider.has_method("deep_beds"):
		return
	for bed in provider.deep_beds():
		var d: Vector3 = bed["dir"]
		if PropChunk.face_containing(d) != face:
			continue
		var k: int = PropChunk.chunk_for_dir(d, chunk_depth)
		if not _deep_by_chunk.has(k):
			_deep_by_chunk[k] = []
		_deep_by_chunk[k].append({"family": FAMILY_DEEP, "dir": d,
				"deep_kind": int(bed["kind"]), "bed": int(bed["bed"]),
				"face": face})


## Unbiased stochastic rounding of a non-negative expected count: returns
## floor(x) + 1 with probability frac(x). Average == x.
func _stochastic_count(x: float, rng: RandomNumberGenerator) -> int:
	if x <= 0.0:
		return 0
	var base: int = int(floor(x))
	var frac: float = x - float(base)
	if rng.randf() < frac:
		base += 1
	return base


## A deterministic RNG for one chunk's family stream (SeedChain-derived).
func _chunk_rng(key: int, family: String, salted: bool = true) -> RandomNumberGenerator:
	var seed_bytes: PackedByteArray = SeedChain.derive_seed([world_seed], "props/%s/%d/%d" % [family, chunk_depth, key])
	var acc: int = 0
	for b in seed_bytes:
		acc = (acc * 131 + b) % 9007199254740991
	var rng := RandomNumberGenerator.new()
	# THE FIELD-2 SPLIT: decorative families (canopies, tufts) mix the
	# session salt so nature recombines between days; anchored culture
	# (the harvestable detail kinds) derives from the world seed alone so
	# depletion/respawn ownership survives a re-stream (salted=false).
	rng.seed = (acc + (_decor_salt if salted else 0)) % 9007199254740991
	return rng


## Build one prop instance into the chunk node.
func _build_instance(inst: Dictionary, node: Node3D, near: bool) -> void:
	var from_index: int = node.get_child_count()
	var family: int = int(inst.get("family", -1))
	match family:
		FAMILY_TREE:
			_build_tree(inst, node, near)
		FAMILY_ROCK:
			# A lone rock still paints through the batch law (one instance), so a
			# caller that skipped the chunk-level collection cannot drop it.
			_build_rock_batch([inst], node)
		FAMILY_BOULDER:
			_build_boulder(inst, node)
		FAMILY_DETAIL:
			_build_detail(inst, node)
		FAMILY_DEEP:
			_build_deep_bed(inst, node, near)
	_cull_since(node, from_index, cull_reach_m(family))


## The reach a family is drawn to, or 0.0 for a family that is always batched
## (a MultiMesh is one draw for every instance, so culling it saves nothing).
static func cull_reach_m(family: int) -> float:
	match family:
		FAMILY_DETAIL:
			return DETAIL_CULL_M
		FAMILY_ROCK, FAMILY_BOULDER:
			return STONE_CULL_M
		FAMILY_TREE:
			return TREE_CULL_M
		FAMILY_DEEP:
			return DEEP_CULL_M
	return 0.0


## Stamp the draw-call cull on every MeshInstance3D a builder just added under
## `node`. `from_index` is the child count BEFORE the build, so a builder that
## added nothing costs nothing. A MultiMeshInstance3D is deliberately skipped:
## one draw already covers the whole batch.
func _cull_since(node: Node3D, from_index: int, reach_m: float) -> void:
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
func place_detail(spec: Dictionary, parent: Node3D = null) -> Node3D:
	var target: Node3D = parent if parent != null else _root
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
	var rec: Dictionary = detail_record(kind, dir.normalized(), float(spec.get("h", 0.0)), spec)
	var before: int = target.get_child_count()
	_build_detail(rec, target)
	# The cull is stamped BEFORE the fold, so the fold's group state carries it
	# (a fern's 5 fronds and a cactus's trunk+arms share parent, material and
	# cull range: they fold into one culled draw; the wrapper node stays).
	_cull_since(target, before, DETAIL_CULL_M)
	if target.get_child_count() <= before:
		return null
	var built: Node3D = target.get_child(target.get_child_count() - 1) as Node3D
	if built != null:
		DressMerge.merge_under(built)
	return built


## The record one detail needs, from `kind` + `dir` + `h` and optional
## overrides. Defaults mirror `_append_flora_record` / `_derive_details`, so a
## hand-placed detail reads like a scattered one. Pure (a test pins it).
static func detail_record(kind: int, dir: Vector3, h: float = 0.0, overrides: Dictionary = {}) -> Dictionary:
	var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": dir, "h": h,
			"yaw": 0.0, "tint": 0.5, "hue": 0.5, "pal": 0}
	match kind:
		KIND_FLOWER:
			rec.merge({"stem_h": 0.30, "r_h": 0.06}, true)
		KIND_MUSHROOM:
			rec.merge({"stem_h": 0.16, "cap_r": 0.11}, true)
		KIND_MYCELIUM:
			rec.merge({"patch_r": 0.60}, true)
		KIND_SHELL:
			rec.merge({"r_s": 0.12}, true)
		KIND_WRACK:
			rec.merge({"r_w": 0.30}, true)
		KIND_CATTAIL:
			rec.merge({"h_stalk": 1.10}, true)
		KIND_BUSH:
			rec.merge({"r_b": 0.65, "asp": 1.12, "tint_r": 0.25, "tint_g": 0.45}, true)
		KIND_ORE:
			rec.merge({"r_o": 0.50}, true)
		KIND_CACTUS:
			rec.merge({"h_c": 1.40, "arms": 2}, true)
		KIND_FERN:
			rec.merge({"frond_h": 0.70, "fronds": 5, "tilt": 48.0}, true)
		KIND_LOG:
			rec.merge({"r_l": 0.32, "len": 2.20}, true)
		KIND_REED:
			rec.merge({"h_r": 1.40, "n": 4}, true)
		KIND_STUMP:
			rec.merge({"stump_r": 0.40, "stump_h": 0.38}, true)
		KIND_BERRY:
			rec.merge({"r_b": 0.45, "h_b": 0.75, "berry_n": 6}, true)
		KIND_TALLGRASS:
			rec.merge({"h_t": 0.90, "n": 6}, true)
		KIND_PANSCRUB:
			rec.merge({"r_b": 0.60, "h_b": 0.70, "tip_n": 5}, true)
		KIND_LICHEN:
			rec.merge({"r_l": 0.80, "n": 6}, true)
		KIND_MARISCO:
			rec.merge({"h_m": 1.10, "n": 5}, true)
		KIND_WILDFLOWER:
			rec.merge({"patch_r": 0.80, "stem_h": 0.58, "bloom_n": 6}, true)
		KIND_DRYGRASS:
			rec.merge({"h_d": 0.85, "n": 6}, true)
		KIND_BROADLEAF:
			rec.merge({"h_bl": 1.00, "leaf_n": 7}, true)
		KIND_PINESAPLING:
			rec.merge({"h_p": 1.10, "tier_n": 5}, true)
	rec.merge(overrides, true)
	rec["family"] = FAMILY_DETAIL
	rec["kind"] = kind
	rec["dir"] = dir
	rec["h"] = h
	return rec


## The detail seat radial: the drawn surface (radius + ground_lift) plus the
## site height and an authored vertical offset. One owner for the formula, so
## the batch builder and the receipts cannot drift apart.
func detail_seat_radial(h: float, offset: float = 0.0) -> float:
	return radius_m + ground_lift + h + offset


## The detail batch's plain paint: albedo comes from the MultiMesh instance
## colour (one shared material for flower, mushroom, bush, shell, wrack,
## cattail, cactus and fern parts instead of one StandardMaterial3D per node).
func _detail_plain_material() -> StandardMaterial3D:
	var key: String = "detail_plain_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	_mesh_registry[key] = mat
	return mat


## Ore batch paint: metallic dark stone (the same look the ore node carried).
func _detail_ore_material() -> StandardMaterial3D:
	var key: String = "detail_ore_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.26, 0.30)
	mat.metallic = 0.7
	mat.roughness = 0.4
	_mesh_registry[key] = mat
	return mat


## Mycelium batch paint: per-instance colour plus the soft glow the node had.
func _detail_mycelium_material() -> StandardMaterial3D:
	var key: String = "detail_mycelium_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color(0.30, 0.45, 0.75)
	mat.emission_energy_multiplier = 1.2
	_mesh_registry[key] = mat
	return mat


## Single-detail mycelium (place_detail path): the batch paint with the site's
## hue colour baked in, cached per quantised colour so a placed patch never
## mints a material of its own.
func _mycelium_site_material(col: Color) -> StandardMaterial3D:
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "mycelium_site_mat:%d:%d:%d" % [qr, qg, qb]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0, col.a)
	mat.emission_enabled = true
	mat.emission = Color(0.30, 0.45, 0.75)
	mat.emission_energy_multiplier = 1.2
	_mesh_registry[key] = mat
	return mat


## The single-detail mycelium pad: one cached 10-sided thin disc per radius
## (the builder used to mint a CylinderMesh per patch).
func _mycelium_disc(r: float) -> CylinderMesh:
	var rq: float = _q64(r)
	var key: String = "mycelium_disc@%d" % int(round(rq * 64.0))
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var disc := CylinderMesh.new()
	disc.top_radius = rq
	disc.bottom_radius = rq
	disc.height = 0.03
	disc.radial_segments = 10
	_mesh_registry[key] = disc
	return disc


## A unit disc (r=1, h=1, 10 sides): the mycelium batch scales it per site.
func _detail_unit_disc() -> Mesh:
	var key: String = "detail_disc"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 10
	cm.rings = 1
	_mesh_registry[key] = cm
	return cm


## One MultiMeshInstance3D from parallel transform/colour lists. Empty
## `colors` leaves the batch uncoloured (the material's own albedo paints it).
func _batch_mmi(name: String, mesh: Mesh, mat: Material, xforms: Array, colors: Array, node: Node3D) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i] as Transform3D)
		if mm.use_colors:
			mm.set_instance_color(i, colors[i] as Color)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.material_override = mat
	node.add_child(mmi)
	return mmi


## DETAIL FAMILY BATCH (near path): every non-tuft detail kind as one
## MultiMesh per body part per chunk. Grouping by kind keeps each kind's
## authored look (flower stem + head, fern fronds, cactus trunk + arms) while
## making the chunk's detail cost 1-2 draws per kind instead of one node per
## site. Harvest registration still runs here (node-free service book).
func _build_detail_batch(details: Array, node: Node3D) -> void:
	if details.is_empty():
		return
	var groups: Dictionary = {}
	for d in details:
		_register_land_harvest(d)
		var k: int = int(d.get("kind", -1))
		if k < 0:
			continue
		if not groups.has(k):
			groups[k] = []
		(groups[k] as Array).append(d)
	for k in groups.keys():
		var list: Array = groups[k]
		match int(k):
			KIND_FLOWER:
				_batch_flower_details(list, node)
			KIND_MUSHROOM:
				_batch_mushroom_details(list, node)
			KIND_MYCELIUM:
				_batch_mycelium_details(list, node)
			KIND_SHELL:
				_batch_ball_details("Shell", list, node, 0.7, 0.35, Color(0.92, 0.90, 0.84))
			KIND_WRACK:
				_batch_wrack_details(list, node)
			KIND_CATTAIL:
				_batch_cattail_details(list, node)
			KIND_BUSH:
				_batch_bush_details(list, node)
			KIND_ORE:
				_batch_ore_details(list, node)
			KIND_CACTUS:
				_batch_cactus_details(list, node)
			KIND_FERN:
				_batch_fern_details(list, node)
			KIND_LOG:
				_batch_log_details(list, node)
			KIND_REED:
				_batch_reed_details(list, node)
			KIND_STUMP:
				_batch_stump_details(list, node)
			KIND_BERRY:
				_batch_berry_details(list, node)
			KIND_TALLGRASS:
				_batch_tallgrass_details(list, node)
			KIND_PANSCRUB:
				_batch_panscrub_details(list, node)
			KIND_LICHEN:
				_batch_lichen_details(list, node)
			KIND_MARISCO:
				_batch_marisco_details(list, node)
			KIND_WILDFLOWER:
				_batch_wildflower_details(list, node)
			KIND_DRYGRASS:
				_batch_drygrass_details(list, node)
			KIND_BROADLEAF:
				_batch_broadleaf_details(list, node)
			KIND_PINESAPLING:
				_batch_pinesapling_details(list, node)


## Ball-shaped detail kinds (shell, wrack, bush): unit sphere scaled per site.
## Vertical radius = horizontal radius * `aspect_y` (the node's sphere aspect
## times its own y scale); origin offset = radius * `lift_k` along the radial.
func _batch_ball_details(bname: String, list: Array, node: Node3D, aspect_y: float, lift_k: float, fixed_col, bush_col: bool = false) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d.get("r_s", d.get("r_b", 0.1)))
		# A shrub may author its own squat/tall aspect; a ball kind keeps 1.0.
		var asp: float = float(d.get("asp", aspect_y))
		var frame: Basis = _tangent_basis(up, 0.0)
		var origin: Vector3 = up * detail_seat_radial(float(d["h"]), r * lift_k)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * asp, r)), origin))
		cols.append(_detail_bush_col(d) if bush_col else (fixed_col as Color))
	_batch_mmi(bname, _shared_stone_mesh(), _detail_plain_material(), xf, cols, node)


## One owner for the shrub paint (near batch + far proxy read it): the site's
## own green plus a blue lean from its red channel so olive, moss and deep
## pine bushes read as different plants.
func _detail_bush_col(d: Dictionary) -> Color:
	var tr: float = float(d.get("tint_r", 0.25))
	var tg: float = float(d.get("tint_g", 0.45))
	return Color(tr, tg, 0.16 + 0.22 * (0.55 - tr) + 0.10 * tg)


## The near shrub as a leafy CLUSTER: five overlapping lobes with baked
## top-lit vertex shading, inside the unit envelope the old single ball used
## (x/z +-1, y +-1) so the batch scale (r, r*asp, r) and the 0.25r lift seat
## every bush exactly where the ball sat, while the silhouette now reads as a
## shrub with a crown, shoulders and a skirt instead of one smooth egg. One
## shared mesh per batch: still ONE MultiMesh and ONE draw call per chunk.
func _shared_bush_mesh() -> Mesh:
	var key: String = "bush_mesh"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	# [centre, radius, half-height, lobe paint]: upper lobes are paler (sunlit
	# crown), shoulders and skirt darker (inner shade). The batch's per-site
	# green multiplies through, so the lobes keep the shrub's own hue.
	var lobes: Array = [
		[Vector3(0.0, 0.06, 0.0), 0.66, 0.62, Color(0.86, 0.90, 0.84)],
		[Vector3(0.54, -0.06, 0.18), 0.46, 0.42, Color(0.76, 0.82, 0.76)],
		[Vector3(-0.50, -0.08, -0.20), 0.48, 0.44, Color(0.74, 0.80, 0.74)],
		[Vector3(0.10, 0.46, -0.12), 0.40, 0.36, Color(0.96, 0.99, 0.92)],
		[Vector3(-0.18, 0.34, 0.40), 0.36, 0.32, Color(0.90, 0.94, 0.88)],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lobe in lobes:
		_add_lobe(st, lobe[0] as Vector3, float(lobe[1]), float(lobe[2]),
			lobe[3] as Color, 8, 4)
	_mesh_registry[key] = st.commit()
	return _mesh_registry[key]


func _batch_bush_details(list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d.get("r_b", 0.1))
		var asp: float = float(d.get("asp", 1.12))
		var frame: Basis = _tangent_basis(up, 0.0)
		var origin: Vector3 = up * detail_seat_radial(float(d["h"]), r * 0.25)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * asp, r)), origin))
		cols.append(_detail_bush_col(d))
	_batch_mmi("Bush", _shared_bush_mesh(), _detail_plain_material(), xf, cols, node)


func _batch_wrack_details(list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_w"])
		var frame: Basis = _tangent_basis(up, 0.0)
		var origin: Vector3 = up * detail_seat_radial(float(d["h"]), r * 0.25)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * 1.05, r)), origin))
		cols.append(Color(0.42, 0.32, 0.18).lerp(Color(0.30, 0.24, 0.14), float(d["tint"])))
	_batch_mmi("Wrack", _shared_stone_mesh(), _detail_plain_material(), xf, cols, node)


func _batch_ore_details(list: Array, node: Node3D) -> void:
	var xf: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_o"])
		var frame: Basis = _tangent_basis(up, 0.0)
		var origin: Vector3 = up * detail_seat_radial(float(d["h"]), r * 0.2)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * 1.2, r)), origin))
	_batch_mmi("Ore", _shared_stone_mesh(), _detail_ore_material(), xf, [], node)


func _batch_mycelium_details(list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["patch_r"])
		var frame: Basis = _tangent_basis(up, 0.0)
		var origin: Vector3 = up * detail_seat_radial(float(d["h"]), 0.03)
		xf.append(Transform3D(frame.scaled(Vector3(r, 0.03, r)), origin))
		var hue: float = float(d["hue"])
		cols.append(Color(0.35 + 0.2 * hue, 0.30, 0.55 + 0.2 * (1.0 - hue)))
	_batch_mmi("Mycelium", _detail_unit_disc(), _detail_mycelium_material(), xf, cols, node)


func _batch_flower_details(list: Array, node: Node3D) -> void:
	var stem_xf: Array = []
	var stem_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	var pal: Array = _bloom_palette()
	for d in list:
		var up: Vector3 = d["dir"]
		var stem_h: float = float(d["stem_h"])
		var r_h: float = float(d["r_h"])
		var hue: float = float(d.get("hue", 0.5))
		var frame: Basis = _tangent_basis(up, 0.0)
		var base: Vector3 = up * detail_seat_radial(float(d["h"]))
		stem_xf.append(Transform3D(frame.scaled(Vector3(0.022, stem_h, 0.022)), base + up * (stem_h * 0.5)))
		stem_col.append(Color(0.22 + 0.06 * hue, 0.36 + 0.08 * hue, 0.16))
		head_xf.append(Transform3D(frame.scaled(Vector3(r_h, r_h * 1.3, r_h)), base + up * stem_h))
		var bloom: Color = pal[int(d["pal"]) % pal.size()]
		# Per-site bloom drift: a meadow of one palette still reads as many
		# blooms (value 0.88..1.10, saturation 0.86..1.14 around the stop).
		head_col.append(Color.from_hsv(fposmod(bloom.h + (hue - 0.5) * 0.045, 1.0),
			clampf(bloom.s * (0.86 + 0.28 * hue), 0.0, 1.0),
			clampf(bloom.v * (0.88 + 0.22 * (1.0 - hue)), 0.0, 1.0)))
	_batch_mmi("FlowerStem", _unit_cyl(), _flower_material(), stem_xf, stem_col, node)
	_batch_mmi("Flower", _shared_stone_mesh(), _flower_material(), head_xf, head_col, node)


func _batch_mushroom_details(list: Array, node: Node3D) -> void:
	var stem_xf: Array = []
	var stem_col: Array = []
	var cap_xf: Array = []
	var cap_col: Array = []
	var caps: Array = [Color(0.75, 0.30, 0.25), Color(0.55, 0.35, 0.70), Color(0.85, 0.70, 0.30), Color(0.35, 0.55, 0.45)]
	for d in list:
		var up: Vector3 = d["dir"]
		var stem_h: float = float(d["stem_h"])
		var cap_r: float = float(d["cap_r"])
		var frame: Basis = _tangent_basis(up, 0.0)
		var base: Vector3 = up * detail_seat_radial(float(d["h"]))
		stem_xf.append(Transform3D(frame.scaled(Vector3(0.04, stem_h, 0.04)), base + up * (stem_h * 0.5)))
		stem_col.append(Color(0.85, 0.82, 0.72))
		cap_xf.append(Transform3D(frame.scaled(Vector3(cap_r, cap_r * 0.9, cap_r)), base + up * (stem_h + cap_r * 0.2)))
		var cap: Color = caps[int(d["pal"]) % 4]
		var mh: float = float(d.get("hue", 0.5))
		cap_col.append(cap.lerp(Color(0.92, 0.80, 0.58), 0.22 * mh))
	_batch_mmi("MushroomStem", _unit_cyl(), _detail_plain_material(), stem_xf, stem_col, node)
	_batch_mmi("Mushroom", _shared_stone_mesh(), _detail_plain_material(), cap_xf, cap_col, node)


func _batch_cattail_details(list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h: float = float(d["h_stalk"])
		var frame: Basis = _tangent_basis(up, 0.0)
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.05)
		stalk_xf.append(Transform3D(frame.scaled(Vector3(0.02, h, 0.02)), base + up * (h * 0.5)))
		stalk_col.append(Color(0.35, 0.45, 0.25))
		head_xf.append(Transform3D(frame.scaled(Vector3(0.05, 0.22, 0.05)), base + up * (h - 0.1)))
		head_col.append(Color(0.42, 0.30, 0.16))
	_batch_mmi("CattailStalk", _unit_cyl(), _detail_plain_material(), stalk_xf, stalk_col, node)
	_batch_mmi("Cattail", _unit_cyl(), _detail_plain_material(), head_xf, head_col, node)


func _batch_cactus_details(list: Array, node: Node3D) -> void:
	var trunk_xf: Array = []
	var trunk_col: Array = []
	var arm_xf: Array = []
	var arm_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h: float = float(d["h_c"])
		var tint: float = float(d.get("tint", 0.5))
		var skin: Color = Color(0.20 + 0.10 * tint, 0.40 + 0.10 * (1.0 - tint), 0.24 + 0.08 * tint)
		var frame: Basis = _tangent_basis(up, 0.0)
		var base: Vector3 = up * detail_seat_radial(float(d["h"]))
		trunk_xf.append(Transform3D(frame.scaled(Vector3(0.175, h, 0.175)), base + up * (h * 0.5)))
		trunk_col.append(skin)
		for a in range(int(d.get("arms", 0))):
			var arm_h: float = h * (0.35 + 0.15 * float(a))
			var side: float = 1.0 if a % 2 == 0 else -1.0
			var local: Basis = Basis(Vector3(0, 0, 1), side * deg_to_rad(70.0)).scaled(Vector3(0.105, arm_h * 0.5, 0.105))
			var origin: Vector3 = base + up * arm_h + frame.x * (side * 0.16)
			arm_xf.append(Transform3D(frame * local, origin))
			arm_col.append(skin)
	_batch_mmi("Cactus", _unit_cyl(), _detail_plain_material(), trunk_xf, trunk_col, node)
	_batch_mmi("CactusArm", _unit_cyl(), _detail_plain_material(), arm_xf, arm_col, node)


func _batch_fern_details(list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var frond_h: float = float(d["frond_h"])
		var n: int = int(d.get("fronds", 5))
		var tint: float = float(d.get("tint", 0.3))
		var tilt: float = deg_to_rad(float(d.get("tilt", 48.0)))
		var frame: Basis = _tangent_basis(up, 0.0)
		var base: Vector3 = up * detail_seat_radial(float(d["h"]))
		for k in range(n):
			var fa: float = TAU * float(k) / float(n)
			var fh: float = frond_h * (0.80 + 0.24 * fposmod(float(k) * 0.37 + tint, 1.0))
			var local: Basis = Basis.from_euler(Vector3(sin(fa) * tilt, 0.0, -cos(fa) * tilt)).scaled(Vector3(0.0225, fh, 0.0225))
			var origin: Vector3 = base + up * (fh * 0.42) + frame.x * (cos(fa) * 0.05) + frame.z * (sin(fa) * 0.05)
			xf.append(Transform3D(frame * local, origin))
			var frond_tone: float = fposmod(float(k) * 0.41 + tint, 1.0)
			cols.append(Color(0.15 + 0.11 * frond_tone, 0.34 + 0.12 * tint, 0.15 + 0.06 * (1.0 - frond_tone)))
	_batch_mmi("Fern", _unit_cyl(), _detail_plain_material(), xf, cols, node)


func _batch_log_details(list: Array, node: Node3D) -> void:
	var log_xf: Array = []
	var log_col: Array = []
	var moss_xf: Array = []
	var moss_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_l"])
		var length: float = float(d["len"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(up, float(d["yaw"]))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), r * 0.82)
		var axis: Vector3 = frame.x
		log_xf.append(Transform3D(_y_scaled_basis(axis, r, length, r), base))
		log_col.append(Color(0.30 + 0.08 * tint, 0.22 + 0.05 * tint, 0.14 + 0.03 * tint))
		var mb: Basis = Basis(frame.x * (length * 0.34), frame.y * (r * 0.30), frame.z * (r * 1.15))
		moss_xf.append(Transform3D(mb, base + up * (r * 0.86) - axis * (length * 0.06)))
		moss_col.append(Color(0.22 + 0.10 * tint, 0.34 + 0.10 * tint, 0.15 + 0.03 * tint))
	_batch_mmi("Log", _unit_cyl(), _detail_plain_material(), log_xf, log_col, node)
	_batch_mmi("LogMoss", _shared_stone_mesh(), _detail_plain_material(), moss_xf, moss_col, node)


func _batch_reed_details(list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h_r: float = float(d["h_r"])
		var n: int = int(d["n"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(up, float(d["yaw"]))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(n):
			var fa: float = TAU * float(k) / float(n)
			var off: Vector3 = frame.x * (cos(fa) * 0.10) + frame.z * (sin(fa) * 0.10)
			var lean: Vector3 = (up + off.normalized() * 0.11).normalized()
			var sh: float = h_r * (0.78 + 0.22 * fposmod(float(k) * 0.37 + tint, 1.0))
			var foot: Vector3 = base + off
			stalk_xf.append(Transform3D(_y_scaled_basis(lean, 0.022, sh, 0.022), foot + lean * (sh * 0.5)))
			stalk_col.append(Color(0.23 + 0.10 * tint, 0.38 + 0.08 * tint, 0.16))
			head_xf.append(Transform3D(_y_scaled_basis(lean, 0.055, 0.22, 0.055), foot + lean * (sh - 0.08)))
			head_col.append(Color(0.40, 0.28, 0.14))
	_batch_mmi("Reed", _unit_cyl(), _detail_plain_material(), stalk_xf, stalk_col, node)
	_batch_mmi("ReedHead", _unit_cyl(), _detail_plain_material(), head_xf, head_col, node)


func _batch_stump_details(list: Array, node: Node3D) -> void:
	var stump_xf: Array = []
	var stump_col: Array = []
	var top_xf: Array = []
	var top_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["stump_r"])
		var h: float = float(d["stump_h"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(up, float(d["yaw"]))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.01)
		stump_xf.append(Transform3D(Basis(frame.x * r, frame.y * h, frame.z * r), base + up * (h * 0.5)))
		stump_col.append(Color(0.30 + 0.07 * tint, 0.22 + 0.05 * tint, 0.14))
		top_xf.append(Transform3D(Basis(frame.x * (r * 0.94), frame.y * 0.035, frame.z * (r * 0.94)), base + up * (h + 0.012)))
		top_col.append(Color(0.58 + 0.08 * tint, 0.46 + 0.06 * tint, 0.30))
	_batch_mmi("Stump", _unit_cyl(), _detail_plain_material(), stump_xf, stump_col, node)
	_batch_mmi("StumpTop", _unit_cyl(), _detail_plain_material(), top_xf, top_col, node)


## Berry shrub (round 10): one leafy ellipsoid per site ("BerryBush") plus
## "Berries" dots on its outer shell (red to blue-violet per site). Paint only:
## never harvested, and the part names sit outside the old detail roster.
func _batch_berry_details(list: Array, node: Node3D) -> void:
	var bush_xf: Array = []
	var bush_col: Array = []
	var berry_xf: Array = []
	var berry_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rb: float = float(d["r_b"])
		var hb: float = float(d["h_b"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(up, float(d["yaw"]))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]))
		bush_xf.append(Transform3D(frame.scaled(Vector3(rb, hb * 0.62, rb)), base + up * (hb * 0.48)))
		bush_col.append(Color(0.14 + 0.10 * tint, 0.32 + 0.14 * tint, 0.15 + 0.05 * (1.0 - tint)))
		var bn: int = int(d.get("berry_n", 6))
		for k in range(bn):
			var a: float = TAU * float(k) / float(bn) + tint * 5.0
			var elev: float = 0.20 + 0.60 * fposmod(float(k) * 0.618 + tint, 1.0)
			var rad: float = rb * (0.80 + 0.10 * cos(float(k) * 2.1))
			var off: Vector3 = frame.x * (cos(a) * rad) + frame.z * (sin(a) * rad)
			var centre: Vector3 = base + up * (hb * (0.30 + 0.60 * elev)) + off
			berry_xf.append(Transform3D(frame.scaled(Vector3(0.055, 0.055, 0.055)), centre))
			var tone: float = fposmod(float(k) * 0.37 + tint * 3.1, 1.0)
			berry_col.append(Color(0.72, 0.14, 0.16).lerp(Color(0.24, 0.26, 0.66), tone))
	_batch_mmi("BerryBush", _shared_stone_mesh(), _detail_plain_material(), bush_xf, bush_col, node)
	_batch_mmi("Berries", _shared_stone_mesh(), _detail_plain_material(), berry_xf, berry_col, node)


## Tall seed-head grass clump (round 10): "TallGrass" stalks fanned from one
## root, each leaning a little, plus a pale "SeedHeads" plume at each tip.
## Paint only; the clump is taller than the meadow tuft field so it breaks
## the grass line in the far view of a plain.
func _batch_tallgrass_details(list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var ht: float = float(d["h_t"])
		var n: int = int(d.get("n", 6))
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(up, float(d["yaw"]))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(n):
			var fa: float = TAU * float(k) / float(n) + tint * 0.8
			var off: Vector3 = frame.x * (cos(fa) * 0.13) + frame.z * (sin(fa) * 0.13)
			var lean: Vector3 = (up + off.normalized() * (0.10 + 0.08 * fposmod(float(k) * 0.37 + tint, 1.0))).normalized()
			var sh: float = ht * (0.70 + 0.30 * fposmod(float(k) * 0.53 + tint, 1.0))
			var foot: Vector3 = base + off
			var dry: float = fposmod(float(k) * 0.31 + tint * 2.3, 1.0)
			stalk_xf.append(Transform3D(_y_scaled_basis(lean, 0.024, sh, 0.024), foot + lean * (sh * 0.5)))
			stalk_col.append(Color(0.24 + 0.16 * dry, 0.38 + 0.10 * tint, 0.16 + 0.03 * dry))
			head_xf.append(Transform3D(_y_scaled_basis(lean, 0.050, 0.20 + 0.12 * dry, 0.050), foot + lean * (sh - 0.06)))
			head_col.append(Color(0.60 + 0.16 * dry, 0.52 + 0.10 * tint, 0.28 + 0.14 * (1.0 - dry)))
	_batch_mmi("TallGrass", _unit_cyl(), _detail_plain_material(), stalk_xf, stalk_col, node)
	_batch_mmi("SeedHeads", _unit_cyl(), _detail_plain_material(), head_xf, head_col, node)


## Pan scrub (round 12): one dry sage/saltbush ellipsoid per site ("PanScrub")
## with a few glassy crystal tips ("PanCrystal") standing out of its crown.
## Paint only; never harvested.
func _batch_panscrub_details(list: Array, node: Node3D) -> void:
	var bush_xf: Array = []
	var bush_col: Array = []
	var tip_xf: Array = []
	var tip_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rb: float = float(d["r_b"])
		var hb: float = float(d["h_b"])
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), rb * 0.18)
		bush_xf.append(Transform3D(frame.scaled(Vector3(rb, hb * 0.55, rb)), base + up * (hb * 0.42)))
		bush_col.append(_panscrub_col(d))
		var tn: int = int(d.get("tip_n", 5))
		for k in range(tn):
			var a: float = TAU * float(k) / float(tn) + tint * 4.0
			var rad: float = rb * (0.45 + 0.35 * fposmod(float(k) * 0.618, 1.0))
			var tw: float = hb * (0.22 + 0.20 * fposmod(float(k) * 0.41 + tint, 1.0))
			var foot: Vector3 = base + frame.x * (cos(a) * rad) + frame.z * (sin(a) * rad) + up * (hb * 0.55)
			tip_xf.append(Transform3D(_y_scaled_basis(up, 0.035, tw, 0.035), foot + up * (tw * 0.5)))
			var glassy: float = fposmod(float(k) * 0.37 + tint, 1.0)
			tip_col.append(Color(0.70 + 0.12 * glassy, 0.86 + 0.08 * glassy, 0.90))
	_batch_mmi("PanScrub", _shared_stone_mesh(), _panscrub_material(), bush_xf, bush_col, node)
	_batch_mmi("PanCrystal", _unit_cyl(), _panscrub_material(), tip_xf, tip_col, node)


## Lichen / stonecrop (round 12, scaled for reading in round 14): crusty pads
## ("Lichen") ringing the site plus upright golden stonecrop crests
## ("LichenCrest") on each pad. Paint only; never harvested.
func _batch_lichen_details(list: Array, node: Node3D) -> void:
	var pad_xf: Array = []
	var pad_col: Array = []
	var crest_xf: Array = []
	var crest_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rl: float = float(d["r_l"])
		var tint: float = float(d.get("tint", 0.5))
		var n: int = int(d.get("n", 5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(n):
			var a: float = TAU * float(k) / float(n) + tint * 3.0
			var rad: float = rl * (0.35 + 0.55 * fposmod(float(k) * 0.618, 1.0))
			var pad_r: float = rl * (0.42 + 0.22 * fposmod(float(k) * 0.29 + tint, 1.0))
			var centre: Vector3 = base + frame.x * (cos(a) * rad) + frame.z * (sin(a) * rad)
			pad_xf.append(Transform3D(frame.scaled(Vector3(pad_r, pad_r * 0.34, pad_r)), centre + up * (pad_r * 0.12)))
			var tone: float = fposmod(float(k) * 0.43 + tint, 1.0)
			pad_col.append(lichen_pad_col(tint, tone))
			var cw: float = lichen_crest_height(rl, tone)
			crest_xf.append(Transform3D(_y_scaled_basis(up, rl * 0.20, cw, rl * 0.20), centre + up * (pad_r * 0.22 + cw * 0.5)))
			crest_col.append(lichen_crest_col(tone))
	_batch_mmi("Lichen", _shared_stone_mesh(), _lichen_material(), pad_xf, pad_col, node)
	_batch_mmi("LichenCrest", _unit_cyl(), _lichen_material(), crest_xf, crest_col, node)


## Marisco reeds (round 12): salt-coast reed clumps ("Marisco" stalks) with a
## pale drift-seed plume ("MariscoHead") on each tip. Paint only.
func _batch_marisco_details(list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hm: float = float(d["h_m"])
		var n: int = int(d.get("n", 5))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(n):
			var fa: float = TAU * float(k) / float(n) + tint * 0.8
			var off: Vector3 = frame.x * (cos(fa) * 0.12) + frame.z * (sin(fa) * 0.12)
			var lean: Vector3 = (up + off.normalized() * (0.14 + 0.08 * fposmod(float(k) * 0.41 + tint, 1.0))).normalized()
			var sh: float = hm * (0.72 + 0.28 * fposmod(float(k) * 0.53 + tint, 1.0))
			var foot: Vector3 = base + off
			var dry: float = fposmod(float(k) * 0.31 + tint * 2.3, 1.0)
			stalk_xf.append(Transform3D(_y_scaled_basis(lean, 0.020, sh, 0.020), foot + lean * (sh * 0.5)))
			stalk_col.append(Color(0.44 + 0.16 * dry, 0.46 + 0.10 * tint, 0.24 + 0.04 * dry))
			head_xf.append(Transform3D(_y_scaled_basis(lean, 0.060, 0.26 + 0.12 * dry, 0.060), foot + lean * (sh - 0.10)))
			head_col.append(Color(0.86 + 0.10 * dry, 0.80 + 0.08 * tint, 0.58 + 0.12 * (1.0 - dry)))
	_batch_mmi("Marisco", _unit_cyl(), _marisco_material(), stalk_xf, stalk_col, node)
	_batch_mmi("MariscoHead", _unit_cyl(), _marisco_material(), head_xf, head_col, node)


## Wildflower patch (round 12, scaled for reading in round 14):
## "WildflowerStem" stalks fanned over a low patch and "Wildflower" bloom
## discs in one of the four palette stops, drifted per bloom by the site's
## hue. Stems clear the grass carpet and the bloom disc is 22-36 cm wide, so
## a patch reads from the third-person camera. Paint only; never harvested.
func _batch_wildflower_details(list: Array, node: Node3D) -> void:
	var stem_xf: Array = []
	var stem_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rp: float = float(d["patch_r"])
		var stem_h: float = float(d["stem_h"])
		var hue: float = float(d.get("hue", 0.5))
		var bn: int = int(d.get("bloom_n", 4))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		var petal: Color = _wildflower_bloom_col(int(d.get("pal", 0)), hue)
		for k in range(bn):
			var a: float = TAU * float(k) / float(bn) + hue * 2.0
			var rad: float = rp * (0.25 + 0.65 * fposmod(float(k) * 0.618, 1.0))
			var off: Vector3 = frame.x * (cos(a) * rad) + frame.z * (sin(a) * rad)
			var sh: float = stem_h * (0.72 + 0.36 * fposmod(float(k) * 0.37 + hue, 1.0))
			var foot: Vector3 = base + off
			stem_xf.append(Transform3D(_y_scaled_basis(up, 0.022, sh, 0.022), foot + up * (sh * 0.5)))
			stem_col.append(Color(0.20 + 0.06 * hue, 0.36 + 0.08 * hue, 0.16))
			var hr: float = wildflower_head_radius(fposmod(float(k) * 0.47 + hue, 1.0))
			head_xf.append(Transform3D(frame.scaled(Vector3(hr, hr * 0.72, hr)), foot + up * (sh + hr * 0.30)))
			head_col.append(petal.lerp(Color(1.0, 0.97, 0.80), 0.18 * fposmod(float(k) * 0.29, 1.0)))
	_batch_mmi("WildflowerStem", _wildflower_stem_mesh(), _wildflower_material(), stem_xf, stem_col, node)
	_batch_mmi("Wildflower", _wildflower_bloom_mesh(), _wildflower_material(), head_xf, head_col, node)


## Dry bunch-grass (round 15): warm golden straw clumps ("DryGrass" stalks)
## with pale seed-head plumes ("DryGrassPlume") on each tip. The h_d record
## (0.60-1.10 m) and the pure height/paint laws keep the clump readable above
## the savanna/steppe grass line. Paint only; never harvested.
func _batch_drygrass_details(list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var plume_xf: Array = []
	var plume_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hd: float = float(d["h_d"])
		var n: int = int(d.get("n", 6))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(n):
			var fa: float = TAU * float(k) / float(n) + tint * 0.9
			var off: Vector3 = frame.x * (cos(fa) * 0.14) + frame.z * (sin(fa) * 0.14)
			var lean_k: float = 0.12 + 0.10 * fposmod(float(k) * 0.41 + tint, 1.0)
			var lean: Vector3 = (up + off.normalized() * lean_k).normalized()
			var tone: float = fposmod(float(k) * 0.53 + tint, 1.0)
			var sh: float = drygrass_stalk_height(hd, tone)
			var foot: Vector3 = base + off
			stalk_xf.append(Transform3D(_y_scaled_basis(lean, 0.022, sh, 0.022), foot + lean * (sh * 0.5)))
			stalk_col.append(drygrass_stalk_col(tone))
			var plume_h: float = 0.16 + 0.12 * tone
			var plume_r: float = 0.075 + 0.025 * tone
			plume_xf.append(Transform3D(_y_scaled_basis(lean, plume_r, plume_h, plume_r), foot + lean * (sh + plume_h * 0.25)))
			plume_col.append(drygrass_plume_col(tone))
	_batch_mmi("DryGrass", _unit_cyl(), _drygrass_material(), stalk_xf, stalk_col, node)
	_batch_mmi("DryGrassPlume", _shared_stone_mesh(), _drygrass_material(), plume_xf, plume_col, node)


## Broadleaf understory (round 15): a tall rosette of big paddle leaves
## ("Broadleaf") fanned around a pale stem ("BroadleafStem"). The h_bl record
## (0.70-1.30 m) and leaf length law keep the plant above the understory.
## Paint only; never harvested.
func _batch_broadleaf_details(list: Array, node: Node3D) -> void:
	var leaf_xf: Array = []
	var leaf_col: Array = []
	var stem_xf: Array = []
	var stem_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hbl: float = float(d["h_bl"])
		var ln: int = int(d.get("leaf_n", 7))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		var stem_h: float = hbl * 0.42
		stem_xf.append(Transform3D(_y_scaled_basis(up, 0.035, stem_h, 0.035), base + up * (stem_h * 0.5)))
		stem_col.append(broadleaf_stem_col(tint))
		for k in range(ln):
			var fa: float = TAU * float(k) / float(ln) + tint * 1.3
			var tone: float = fposmod(float(k) * 0.37 + tint, 1.0)
			var length: float = broadleaf_leaf_len(hbl, tone)
			var dirv: Vector3 = (up + frame.x * (cos(fa) * 0.72) + frame.z * (sin(fa) * 0.72)).normalized()
			var foot: Vector3 = base + up * (stem_h * 0.72) + frame.x * (cos(fa) * 0.05) + frame.z * (sin(fa) * 0.05)
			var width: float = length * 0.34
			leaf_xf.append(Transform3D(_y_scaled_basis(dirv, width, length * 0.5, width * 0.22), foot + dirv * (length * 0.45)))
			leaf_col.append(broadleaf_leaf_col(tint, tone))
	_batch_mmi("BroadleafStem", _unit_cyl(), _broadleaf_material(), stem_xf, stem_col, node)
	_batch_mmi("Broadleaf", _shared_stone_mesh(), _broadleaf_material(), leaf_xf, leaf_col, node)


## Dwarf conifer sapling (round 15): a stack of dark blue-green needle tiers
## ("PineSapling") narrowing to a frosted leader, with pale frost caps
## ("PineFrost") on each tier. The h_p record (0.80-1.40 m) and the tier
## radius law shape the fir cone. Paint only; never harvested.
func _batch_pinesapling_details(list: Array, node: Node3D) -> void:
	var tier_xf: Array = []
	var tier_col: Array = []
	var frost_xf: Array = []
	var frost_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hp: float = float(d["h_p"])
		var tn: int = int(d.get("tier_n", 5))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * detail_seat_radial(float(d["h"]), 0.02)
		for k in range(tn):
			var tier: float = float(k) / float(maxi(tn - 1, 1))
			var tone: float = fposmod(float(k) * 0.31 + tint, 1.0)
			var r: float = pinesapling_tier_radius(hp, tier)
			var tier_h: float = hp * (0.26 - 0.06 * tier)
			var centre: Vector3 = base + up * (hp * (0.20 + 0.68 * tier))
			tier_xf.append(Transform3D(frame.scaled(Vector3(r, tier_h, r)), centre))
			tier_col.append(pinesapling_needle_col(tint, tone))
			var fr: float = r * 0.58
			frost_xf.append(Transform3D(frame.scaled(Vector3(fr, tier_h * 0.34, fr)), centre + up * (tier_h * 0.52)))
			frost_col.append(pinesapling_frost_col(tone))
		var top_h: float = hp * 0.16
		frost_xf.append(Transform3D(frame.scaled(Vector3(hp * 0.055, top_h, hp * 0.055)), base + up * (hp + top_h * 0.35)))
		frost_col.append(pinesapling_frost_col(1.0))
	_batch_mmi("PineSapling", _shared_stone_mesh(), _pinesapling_material(), tier_xf, tier_col, node)
	_batch_mmi("PineFrost", _shared_stone_mesh(), _pinesapling_material(), frost_xf, frost_col, node)


## Detail prop build: tufts go to the batch (below); the rest are small nodes.
## `_build_chunk` routes the near detail family through `_build_detail_batch`;
## this per-instance path stays for a direct `_build_instance` caller.
func _build_detail(inst: Dictionary, node: Node3D) -> void:
	_register_land_harvest(inst)
	match int(inst.get("kind", -1)):
		KIND_FLOWER:
			_build_flower(inst, node)
		KIND_MUSHROOM:
			_build_mushroom(inst, node)
		KIND_MYCELIUM:
			_build_mycelium(inst, node)
		KIND_SHELL:
			_build_shell(inst, node)
		KIND_WRACK:
			_build_wrack(inst, node)
		KIND_CATTAIL:
			_build_cattail(inst, node)
		KIND_BUSH:
			_build_bush(inst, node)
		KIND_ORE:
			_build_ore(inst, node)
		KIND_CACTUS:
			_build_cactus(inst, node)
		KIND_FERN:
			_build_fern(inst, node)
		KIND_LOG:
			_build_log(inst, node)
		KIND_REED:
			_build_reed(inst, node)
		KIND_STUMP:
			_build_stump(inst, node)
		KIND_BERRY:
			_build_berry(inst, node)
		KIND_TALLGRASS:
			_build_tallgrass(inst, node)
		KIND_PANSCRUB:
			_build_panscrub(inst, node)
		KIND_LICHEN:
			_build_lichen(inst, node)
		KIND_MARISCO:
			_build_marisco(inst, node)
		KIND_WILDFLOWER:
			_build_wildflower(inst, node)
		KIND_DRYGRASS:
			_build_drygrass(inst, node)
		KIND_BROADLEAF:
			_build_broadleaf(inst, node)
		KIND_PINESAPLING:
			_build_pinesapling(inst, node)


## Round-12 biome flora paint (near batch + far proxy read the same owners).
## Pan scrub: dry sage/saltbush with a jaundiced sun-bleached lean per site.
func _panscrub_col(d: Dictionary) -> Color:
	var tint: float = float(d.get("tint", 0.5))
	return Color(0.42 + 0.16 * tint, 0.44 + 0.12 * tint, 0.28 + 0.10 * (1.0 - tint))


## The lichen pad paint (pure, static so a headless test can pin it): the
## site's sage-gold crust leaning toward warm ochre by the pad's own tone.
static func lichen_pad_col(tint: float, tone: float) -> Color:
	var sage := Color(0.66 + 0.16 * tint, 0.68 + 0.10 * (1.0 - tint), 0.40 + 0.12 * tint)
	return sage.lerp(Color(0.88, 0.74, 0.30), 0.25 + 0.35 * clampf(tone, 0.0, 1.0))


## The lichen crest paint (pure, static): pale ivory-yellow to bright amber
## ochre, so the upright stonecrop separates from grass, soil and snow alike.
static func lichen_crest_col(tone: float) -> Color:
	return Color(0.90, 0.88, 0.62).lerp(Color(0.95, 0.62, 0.18), clampf(tone, 0.0, 1.0))


## The lichen crest height in metres (pure, static): r_l 0.55-1.05 with tone
## 0..1 gives 0.28-0.89 m -- taller than the 0.55 m grass sway band top.
static func lichen_crest_height(rl: float, tone: float) -> float:
	return rl * (0.50 + 0.35 * clampf(tone, 0.0, 1.0))


## The four wildflower petal stops (sun gold, dusk violet, ember red, snow
## white). Four distinct hues so a patch reads as a mixed meadow, not one
## repeated stamp; the site's hue drifts value and saturation around its stop.
func _wildflower_palette() -> Array:
	return [Color(1.0, 0.82, 0.20), Color(0.68, 0.42, 0.96),
			Color(0.96, 0.30, 0.28), Color(0.98, 0.97, 0.92)]


## Bloom-disc radius in metres (pure, static): 0.14-0.22 m, a 28-44 cm disc
## that reads from the third-person camera.
static func wildflower_head_radius(hue_k: float) -> float:
	return 0.14 + 0.08 * clampf(hue_k, 0.0, 1.0)


## The wildflower bloom paint (pure, static so a headless test can pin it):
## the site's palette stop drifted in value/saturation by the site hue.
static func _wildflower_bloom_col(pal_idx: int, hue: float) -> Color:
	var pal: Array = [Color(1.0, 0.82, 0.20), Color(0.68, 0.42, 0.96),
			Color(0.96, 0.30, 0.28), Color(0.98, 0.97, 0.92)]
	var bloom: Color = pal[posmod(pal_idx, pal.size())]
	return Color.from_hsv(fposmod(bloom.h + (hue - 0.5) * 0.05, 1.0),
		clampf(bloom.s * (0.85 + 0.30 * hue), 0.0, 1.0),
		clampf(bloom.v * (0.86 + 0.24 * (1.0 - hue)), 0.0, 1.0))


## Round-15 biome-flora paint and size laws (pure, static so a headless test
## pins them; the near batch and the far proxy read the same colour owners).
## Dry bunch-grass: golden straw stalks whose height rides h_d (0.60-1.10 m).
static func drygrass_stalk_height(h_d: float, tone: float) -> float:
	return h_d * (0.72 + 0.26 * clampf(tone, 0.0, 1.0))


static func drygrass_stalk_col(tone: float) -> Color:
	return Color(0.92, 0.76, 0.34).lerp(Color(0.99, 0.84, 0.42), clampf(tone, 0.0, 1.0))


static func drygrass_plume_col(tone: float) -> Color:
	return Color(0.98, 0.93, 0.74).lerp(Color(0.99, 0.86, 0.48), clampf(tone, 0.0, 1.0))


## Broadleaf understory: a paddle leaf whose length rides h_bl (0.70-1.30 m),
## painted bright deep green against the jungle floor.
static func broadleaf_leaf_len(h_bl: float, tone: float) -> float:
	return h_bl * (0.58 + 0.32 * clampf(tone, 0.0, 1.0))


static func broadleaf_leaf_col(tint: float, tone: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var k: float = clampf(tint, 0.0, 1.0)
	return Color(0.26 + 0.10 * k, 0.82 + 0.08 * t, 0.32 + 0.06 * (1.0 - k))


static func broadleaf_stem_col(tint: float) -> Color:
	var k: float = clampf(tint, 0.0, 1.0)
	return Color(0.58 + 0.06 * k, 0.82 + 0.06 * (1.0 - k), 0.40 + 0.04 * k)


## Dwarf conifer sapling: the needle tier radius narrows with tier height
## (tier 0 = skirt, 1 = leader), so a 0.80-1.40 m sapling reads as a fir cone.
static func pinesapling_tier_radius(h_p: float, tier: float) -> float:
	return h_p * (0.34 - 0.20 * clampf(tier, 0.0, 1.0))


static func pinesapling_needle_col(tint: float, tone: float) -> Color:
	var k: float = clampf(tint, 0.0, 1.0)
	var t: float = clampf(tone, 0.0, 1.0)
	return Color(0.04 + 0.04 * k, 0.09 + 0.07 * t, 0.20 + 0.08 * (1.0 - k))


static func pinesapling_frost_col(tone: float) -> Color:
	return Color(0.80, 0.92, 0.96).lerp(Color(0.90, 0.97, 1.0), clampf(tone, 0.0, 1.0))


## Round-12 clump paint: two laws shared by the grass carpet and the tuft
## field. `tone` (0..1) is the lush/deep-grass gradient; `dry` (0..1) above
## 0.72 drifts that clump toward sun-cured gold, so a meadow reads as wet green
## hollows and dry golden rises instead of one flat sheet. Pure and static so
## a headless test can pin the colour law.
static func _grass_tone_color(tone: float, dry: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var lush := Color(0.74 + 0.26 * t, 0.90 + 0.14 * t, 0.72 + 0.22 * (1.0 - t))
	var sun := Color(0.96 + 0.10 * t, 0.90 + 0.10 * (1.0 - t), 0.62 + 0.16 * t)
	return lush.lerp(sun, clampf((clampf(dry, 0.0, 1.0) - 0.72) / 0.28, 0.0, 1.0) * 0.65)


static func _tuft_tone_color(tone: float, dry: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var lush := Color(0.80 + 0.22 * t, 0.86 + 0.16 * t, 0.72 + 0.14 * t)
	var sun := Color(0.96 + 0.10 * t, 0.88 + 0.12 * (1.0 - t), 0.60 + 0.14 * t)
	return lush.lerp(sun, clampf((clampf(dry, 0.0, 1.0) - 0.70) / 0.30, 0.0, 1.0) * 0.55)


## A per-site dry-clump factor, derived from the site itself (no extra RNG
## draw, so a split derive stays byte-identical to one pass).
static func _clump_dry(dir: Vector3, yaw: float) -> float:
	return fposmod(sin(dir.x * 57.1 + dir.z * 113.9 + yaw * 1.7) * 43758.5453, 1.0)


## The tuft field: one MultiMesh per chunk (a node per blade would flood
## the tree; the retired streamer paints the field the same way).
func _build_tuft_batch(tufts: Array, node: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_tuft_mesh()
	mm.instance_count = tufts.size()
	for i in range(tufts.size()):
		var t: Dictionary = tufts[i]
		var dir: Vector3 = t["dir"]
		var up: Vector3 = dir
		var hint := Vector3(0, 1, 0)
		if absf(up.dot(hint)) > 0.999:
			hint = Vector3(1, 0, 0)
		var east: Vector3 = (hint - up * hint.dot(up)).normalized()
		var yaw: float = float(t["yaw"])
		var b := Basis(east, up, east.cross(up)).rotated(up, yaw).scaled(Vector3.ONE * float(t["scale"]))
		mm.set_instance_transform(i, Transform3D(b, dir * (radius_m + ground_lift + float(t["h"]))))
		var tone: float = fposmod(sin(dir.x * 97.3 + dir.z * 53.1 + yaw * 2.7) * 43758.5453, 1.0)
		mm.set_instance_color(i, _tuft_tone_color(tone, _clump_dry(dir, yaw)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Tufts"
	mmi.multimesh = mm
	mmi.material_override = _tuft_material()
	node.add_child(mmi)


## The stone seat radial: the drawn surface (radius + ground_lift) plus the
## instance's terrain height and its half-bury offset. One owner for the
## formula, so the builder and the receipts cannot drift apart.
func stone_seat_radial(h: float, scale: float, flat: float) -> float:
	return radius_m + ground_lift + h + scale * flat * 0.35


## Loose ground stones: one MultiMesh per chunk (batched, so the density is
## nearly free). Small, flattened, stone-coloured -- the pebble/scree layer
## that keeps a plain from reading as a painted plane. No collider: a 0.2 m
## pebble is walk-over, and the landmark rocks keep their own colliders.
func _build_stone_batch(stones: Array, node: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_stone_mesh()
	mm.instance_count = stones.size()
	for i in range(stones.size()):
		var st: Dictionary = stones[i]
		var dir: Vector3 = st["dir"]
		var up: Vector3 = dir
		var hint := Vector3(0, 1, 0)
		if absf(up.dot(hint)) > 0.999:
			hint = Vector3(1, 0, 0)
		var east: Vector3 = (hint - up * hint.dot(up)).normalized()
		var north: Vector3 = east.cross(up)
		var s: float = float(st["scale"])
		var flat: float = float(st["flat"])
		var b := Basis(east, up, north).rotated(up, float(st["yaw"])).scaled(Vector3(s, s * flat, s * 1.15))
		# Seat the pebble so a little more than half sits above the ground.
		mm.set_instance_transform(i, Transform3D(b, dir * stone_seat_radial(float(st["h"]), s, flat)))
		var shade: float = float(st["shade"])
		mm.set_instance_color(i, Color(shade + float(st["warm"]), shade, shade * 0.93))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Stones"
	mmi.multimesh = mm
	mmi.material_override = _stone_material()
	node.add_child(mmi)


## The tangent frame at a surface direction (east/up/north, yawed). ONE owner:
## every oriented instance (tree, stone, far batch) is placed through it, so
## a prop can never be built in a frame the others do not share.
func _tangent_basis(up: Vector3, yaw: float) -> Basis:
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(1, 0, 0)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	return Basis(east, up, east.cross(up)).rotated(up, yaw)


## `_tangent_basis(up, yaw)` with its local +Y (radial) column stretched by
## `height`: a kelp strand, spire or reef block grows UP from the sea floor
## instead of leaning toward world +Y. `Basis.scaled(Vector3(1, h, 1))`
## scales in the PARENT frame, so on a rotated basis it shears the radial
## column toward +Y and drags the X column off the tangent plane.
func _tangent_stretch(up: Vector3, yaw: float, height: float) -> Basis:
	var f: Basis = _tangent_basis(up, yaw)
	return Basis(f.x, f.y * height, f.z)


## A right-handed basis whose +Y axis points along `axis`: the limb and
## detail transforms rotate a unit cylinder's height axis onto a lean/root/
## branch direction without a quaternion.
static func _basis_y(axis: Vector3) -> Basis:
	var y: Vector3 = axis.normalized()
	if y.length_squared() < 0.000001:
		y = Vector3.UP
	var hint := Vector3(0, 0, 1)
	if absf(y.dot(hint)) > 0.95:
		hint = Vector3(1, 0, 0)
	var x: Vector3 = hint.cross(y).normalized()
	return Basis(x, y, x.cross(y))


## `_basis_y(axis)` with the three basis columns scaled (sx, sy, sz) -- the
## cylinder's local Y (height) runs `sy` metres along `axis`.
static func _y_scaled_basis(axis: Vector3, sx: float, sy: float, sz: float) -> Basis:
	var b: Basis = _basis_y(axis)
	return Basis(b.x * sx, b.y * sy, b.z * sz)


## FAR trees: two MultiMeshes per chunk (all trunks, all canopies) instead of
## 3-5 nodes per tree. Beyond NEAR_RADIUS_M a tree is a silhouette, so the
## batch keeps the species' proportions and tint and drops the per-tree vines
## (sub-pixel there). A dead snag is trunk-only, as in the near build.
func _build_far_tree_batch(trees: Array, node: Node3D) -> void:
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = _unit_cyl()
	trunk_mm.instance_count = trees.size()
	var leafy: Array = []
	for i in range(trees.size()):
		var t: Dictionary = trees[i]
		var up: Vector3 = t["dir"]
		var sp: int = int(t["species"])
		var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
		var trunk_h: float = float(t["trunk_h"])
		var frame: Basis = _tangent_basis(up, float(t["yaw"]))
		var seat: Vector3 = up * (radius_m + ground_lift + float(t["h"]))
		trunk_mm.set_instance_transform(i, Transform3D(
			frame.scaled(Vector3(0.18 * float(shape["trunk_w"]), trunk_h, 0.18 * float(shape["trunk_w"]))),
			seat + up * (trunk_h * 0.5)))
		if not bool(shape["bare"]):
			leafy.append({"t": t, "frame": frame, "up": up, "seat": seat, "trunk_h": trunk_h, "shape": shape})
	var trunk_mmi := MultiMeshInstance3D.new()
	trunk_mmi.name = "FarTrunks"
	trunk_mmi.multimesh = trunk_mm
	trunk_mmi.material_override = _bark_material()
	node.add_child(trunk_mmi)
	if leafy.is_empty():
		return
	# One far canopy instance per lobe, from the same table the near tree reads:
	# the far silhouette is the near crown's cluster, never a single ball.
	var leaves: Array = []
	for e in leafy:
		var t2: Dictionary = e["t"]
		var shape2: Dictionary = e["shape"]
		var up2: Vector3 = e["up"]
		var seat2: Vector3 = e["seat"]
		var frame2: Basis = e["frame"]
		var trunk_h2: float = e["trunk_h"]
		var crown2: float = float(t2["crown"])
		var hm: float = float(shape2["canopy_h"])
		var wm: float = float(shape2["canopy_w"])
		var lobes2: Array = _tree_variant_lobes(shape2, _tree_variant(t2))
		var max_dy2: float = _tree_max_dy(lobes2)
		for lobe in lobes2:
			var dx: float = float(lobe[0])
			var dy: float = float(lobe[1])
			var dz: float = float(lobe[2])
			var r_mul: float = float(lobe[3])
			var h_mul: float = float(lobe[4])
			var b: Basis = frame2.scaled(Vector3(crown2 * wm * r_mul, crown2 * hm * h_mul, crown2 * wm * r_mul))
			var centre: Vector3 = seat2 + up2 * (trunk_h2 + dy * crown2 * hm) \
				+ frame2.x * (dx * crown2 * wm) + frame2.z * (dz * crown2 * wm)
			leaves.append({"basis": b, "centre": centre,
				"color": _tree_lobe_color(t2, shape2, dy, max_dy2)})
	if leaves.is_empty():
		return
	var canopy_mm := MultiMesh.new()
	canopy_mm.transform_format = MultiMesh.TRANSFORM_3D
	canopy_mm.use_colors = true
	canopy_mm.mesh = _shared_stone_mesh()
	canopy_mm.instance_count = leaves.size()
	for j in range(leaves.size()):
		var lf: Dictionary = leaves[j]
		canopy_mm.set_instance_transform(j, Transform3D(lf["basis"], lf["centre"]))
		canopy_mm.set_instance_color(j, lf["color"])
	var canopy_mmi := MultiMeshInstance3D.new()
	canopy_mmi.name = "FarCanopies"
	canopy_mmi.multimesh = canopy_mm
	canopy_mmi.material_override = _canopy_material()
	node.add_child(canopy_mmi)


## FAR details: only the kinds that still read at 220 m are painted (bush,
## ore, cactus). Everything smaller is sub-pixel at that distance, so batch
## proxies for them would cost draws and show nothing. One MultiMesh per kind.
func _build_near_tree_batch(trees: Array, node: Node3D) -> void:
	if trees.is_empty():
		return
	var trunk_x: Array = []
	var flare_x: Array = []
	var limbs_groups: Dictionary = {}
	var canopy_groups: Dictionary = {}
	var vine_groups: Dictionary = {}
	for t in trees:
		var up: Vector3 = t["dir"]
		var sp: int = int(t["species"])
		var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
		var trunk_h: float = float(t["trunk_h"])
		var frame: Basis = _tangent_basis(up, float(t["yaw"]))
		var seat: Vector3 = up * (radius_m + ground_lift + float(t["h"]))
		var w: float = float(shape["trunk_w"])
		trunk_x.append(Transform3D(frame.scaled(Vector3(0.14 * w, trunk_h, 0.14 * w)), seat + up * (trunk_h * 0.5)))
		flare_x.append(Transform3D(frame.scaled(Vector3(0.20 * w, 0.36, 0.20 * w)), seat + up * 0.14))
		if sp != TerrainGen.TreeSpecies.PALM:
			var lk: String = "limbs@%d@%d" % [sp, int(round(trunk_h * 16.0))]
			if not limbs_groups.has(lk):
				limbs_groups[lk] = {"mesh": _tree_limbs_mesh(sp, shape, trunk_h, float(t["crown"])), "x": []}
			limbs_groups[lk]["x"].append(Transform3D(frame, seat))
		if not bool(shape["bare"]):
			var ck: String = "crown@%d@%d@%d" % [sp, int(round(float(t["crown"]) * 16.0)), posmod(_tree_variant(t), 4)]
			if not canopy_groups.has(ck):
				canopy_groups[ck] = {"mesh": _tree_crown_mesh(sp, shape, float(t["crown"]), _tree_variant(t)),
						"mat": _canopy_tint_material(_tree_base_color(t, shape)), "x": []}
			canopy_groups[ck]["x"].append(Transform3D(frame, seat + up * trunk_h))
			# The vine hangs (v7) ride a shared batch too: one cylinder per
			# hang (quantised length), the same seats the single-tree builder
			# uses, so a batched jungle canopy keeps its hanging threads.
			var vine_n: int = int(t.get("vine_n", 0))
			var canopy_rim: float = trunk_h + float(t["crown"]) * float(shape["canopy_h"]) * 0.5
			for kv in range(vine_n):
				var hang_len: float = float(t["crown"]) * 0.9 + 0.3
				var hq: int = int(round(hang_len * 16.0))
				if not vine_groups.has(hq):
					vine_groups[hq] = {"mesh": _shared_cyl(0.035, 0.012, float(hq) / 16.0), "x": []}
				var vang: float = TAU * float(kv) / float(vine_n) + 0.4
				var vx: float = cos(vang) * float(t["crown"]) * float(shape["canopy_w"]) * 0.75
				var vz: float = sin(vang) * float(t["crown"]) * float(shape["canopy_w"]) * 0.75
				(vine_groups[hq]["x"] as Array).append(Transform3D(frame,
					seat + frame.x * vx + up * (canopy_rim - hang_len * 0.5) + frame.z * vz))
		# The trunk collider is per tree: the batch paints the visual, this
		# invisible body keeps a batched tree solid.
		var body := Node3D.new()
		body.name = "TreeBody"
		body.position = seat
		body.basis = frame
		# Readable duplicate names (TreeBody2, ...), not @Node3D@NNN.
		node.add_child(body, true)
		PropCollider.attach_trunk(body)
	_add_mm(node, "NearTrunks", _unit_cyl(), _bark_material(), trunk_x)
	_add_mm(node, "NearFlares", _shared_cyl(0.20, 0.34, 0.36), _bark_material(), flare_x)
	for lk in limbs_groups.keys():
		_add_mm(node, "NearLimbs", limbs_groups[lk]["mesh"], _bark_material(), limbs_groups[lk]["x"])
	for ck in canopy_groups.keys():
		_add_mm(node, "NearCanopies", canopy_groups[ck]["mesh"], canopy_groups[ck]["mat"], canopy_groups[ck]["x"])
	for vk in vine_groups.keys():
		_add_mm(node, "NearVines", vine_groups[vk]["mesh"], _vine_material(), vine_groups[vk]["x"])


func _add_mm(node: Node3D, label: String, mesh: Mesh, mat: Material, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	mmi.material_override = mat
	# Readable duplicate names (NearCanopies2, NearLimbs2, ...), not
	# @MultiMeshInstance3D@NNN -- the biodiversity census counts by name.
	node.add_child(mmi, true)


func _build_far_detail_batch(details: Array, node: Node3D) -> void:
	var groups: Dictionary = {}
	for d in details:
		var k: int = int(d.get("kind", -1))
		if k == KIND_BUSH or k == KIND_ORE or k == KIND_CACTUS or k == KIND_PANSCRUB \
				or k == KIND_DRYGRASS or k == KIND_BROADLEAF or k == KIND_PINESAPLING:
			if not groups.has(k):
				groups[k] = []
			groups[k].append(d)
	for k in groups.keys():
		var list: Array = groups[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = int(k) == KIND_BUSH or int(k) == KIND_PANSCRUB \
				or int(k) == KIND_DRYGRASS or int(k) == KIND_BROADLEAF or int(k) == KIND_PINESAPLING
		mm.mesh = _far_detail_mesh(int(k))
		mm.instance_count = list.size()
		for i in range(list.size()):
			var d2: Dictionary = list[i]
			var up: Vector3 = d2["dir"]
			var seat: Vector3 = up * (radius_m + ground_lift + float(d2["h"]))
			var frame: Basis = _tangent_basis(up, 0.0)
			match int(k):
				KIND_BUSH:
					var rb: float = float(d2["r_b"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(rb, rb * 0.8, rb)), seat + up * (rb * 0.25)))
					mm.set_instance_color(i, _detail_bush_col(d2))
				KIND_PANSCRUB:
					var rp: float = float(d2["r_b"])
					var hp: float = float(d2["h_b"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(rp, hp * 0.55, rp)), seat + up * (hp * 0.42)))
					mm.set_instance_color(i, _panscrub_col(d2))
				KIND_ORE:
					var ro: float = float(d2["r_o"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(ro, ro * 1.2, ro)), seat + up * (ro * 0.2)))
				KIND_CACTUS:
					var hc: float = float(d2["h_c"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(0.18, hc, 0.18)), seat + up * (hc * 0.5)))
				KIND_DRYGRASS:
					var hd2: float = float(d2.get("h_d", 0.8))
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(0.30, hd2, 0.30)), seat + up * (hd2 * 0.5)))
					mm.set_instance_color(i, drygrass_stalk_col(float(d2.get("tint", 0.5))))
				KIND_BROADLEAF:
					var hbl2: float = float(d2.get("h_bl", 1.0))
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(hbl2 * 0.50, hbl2 * 0.42, hbl2 * 0.50)), seat + up * (hbl2 * 0.36)))
					mm.set_instance_color(i, broadleaf_leaf_col(float(d2.get("tint", 0.5)), 0.5))
				KIND_PINESAPLING:
					var hp2: float = float(d2.get("h_p", 1.0))
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(hp2 * 0.32, hp2, hp2 * 0.32)), seat + up * (hp2 * 0.5)))
					mm.set_instance_color(i, pinesapling_needle_col(float(d2.get("tint", 0.5)), 0.5))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FarDetail%d" % int(k)
		mmi.multimesh = mm
		mmi.material_override = _far_detail_material(int(k))
		node.add_child(mmi)


## The grass carpet: one MultiMesh per chunk (a node per blade would flood
## the tree; the retired streamer paints the field the same way). The mesh is a
## shared 3-blade cluster; per-site variance rides the transform (scale/yaw).
func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_grass_mesh()
	mm.instance_count = blades.size()
	for i in range(blades.size()):
		var b: Dictionary = blades[i]
		var dir: Vector3 = b["dir"]
		var up: Vector3 = dir
		var hint := Vector3(0, 1, 0)
		if absf(up.dot(hint)) > 0.999:
			hint = Vector3(1, 0, 0)
		var east: Vector3 = (hint - up * hint.dot(up)).normalized()
		var basis := Basis(east, up, east.cross(up)).rotated(up, float(b["yaw"])).scaled(Vector3.ONE * float(b["scale"]))
		mm.set_instance_transform(i, Transform3D(basis, dir * (radius_m + ground_lift + float(b["h"]))))
		# One clump tint per site: a meadow reads as many greens, never one flat
		# sheet. `tone` is absent on callers that hand-place a blade -> 0.5;
		# the dry factor is derived from the site when absent.
		var tone: float = float(b.get("tone", 0.5))
		var dry: float = float(b.get("dry", _clump_dry(dir, float(b["yaw"]))))
		mm.set_instance_color(i, _grass_tone_color(tone, dry))
	var old = _chunk_child(key, "Grass") if key >= 0 else null
	if old == null:
		old = node.get_node_or_null("Grass")
	if old != null:
		# Detach before freeing: a queued node keeps its name until the frame
		# ends, so the new carpet would be renamed and the band (which looks
		# up "Grass") would re-derive the chunk forever, stacking carpets.
		node.remove_child(old)
		old.queue_free()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Grass"
	mmi.multimesh = mm
	mmi.material_override = _grass_material()
	node.add_child(mmi)
	return mmi


## The grass-blade cluster: one shared 9-blade clump, vertex-graded dark root ->
## sunlit tip and tinted per instance (`_build_grass_batch`). One instance per
## grass site; the density is the world record's (250k sites/km2 on grassland),
## so the clump itself carries the lushness: blades fan over a ~0.35 m root
## disc with varied heights and leans instead of standing as five pale spikes.
##
## THE LIGHT LAW, and it is one line: every vertex carries the GROUND's normal,
## (0, 1, 0) in model space. `_build_grass_batch` builds each instance's basis as
## `Basis(east, up, east.cross(up))` with `up` the seat's radial direction, so
## model +Y IS the ground's own surface normal under the blade -- the carpet and
## the terrain are then lit by the same dot product against the same light.
##
## This mesh used to set VERTEX and COLOR and NOT a NORMAL (measured: 15
## vertices, 0 normals) while its material is a per-pixel LIT
## `StandardMaterial3D`. A lit surface with no normal has no light term, so the
## blades were not shaded and the tonemap washed them out: a deep-night frame
## measured the brightest blade at (203, 205, 168) against ground at (13, 38, 35),
## i.e. the carpet read BRIGHTER than its own authored tip colour (0.62, 0.70,
## 0.34) under the dimmest light of the clock. `test_grass_night` gates it.
func _shared_grass_mesh() -> Mesh:
	var key: String = "grass_mesh"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EED61
	var blade_normal := Vector3.UP
	var root_col := Color(0.11, 0.21, 0.08)
	var tip_a := Color(0.30, 0.45, 0.16)
	var tip_b := Color(0.48, 0.58, 0.24)
	var blades: int = 7
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.24, 0.24)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		# Alternating tall outer blades and short inner shoots: a clump, not a
		# symmetric star.
		var tall: bool = (b % 2) == 0
		var ring: float = rng.randf_range(0.02, 0.34) if tall else rng.randf_range(0.0, 0.16)
		var h: float = rng.randf_range(0.36, 0.64) if tall else rng.randf_range(0.18, 0.36)
		var lean: float = rng.randf_range(0.14, 0.46) if tall else rng.randf_range(0.04, 0.18)
		var wide: float = rng.randf_range(0.038, 0.064) if tall else rng.randf_range(0.026, 0.046)
		var tone: float = rng.randf()
		var root: Vector3 = radial * ring
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		# A touch of per-blade hue: warm dry blades and cool deep blades mix in
		# the one clump instead of seven copies of the same green.
		var hue := Color(1.0 + (tone - 0.5) * 0.18, 1.0, 1.0 - (tone - 0.5) * 0.24)
		# TWO CROSSED PLANES per blade: one spans the fan (side vector), the
		# other stands across it (radial vector), so the blade reads as volume
		# from every walk angle instead of vanishing edge-on. One tapered
		# triangle per plane: root edge dark, tip pale.
		for plane in range(2):
			var wv: Vector3 = (side * wide) if plane == 0 else (radial * wide * 0.9)
			st.set_normal(blade_normal)
			st.set_color(root_col * hue)
			st.add_vertex(root - wv)
			st.set_normal(blade_normal)
			st.set_color(root_col * hue)
			st.add_vertex(root + wv)
			st.set_normal(blade_normal)
			st.set_color(tip_col * hue)
			st.add_vertex(tip)
	_mesh_registry[key] = st.commit()
	return _mesh_registry[key]


## One cached foliage wind material (the shader above, quantised params):
## `tint` is the material paint, `strength` the tip sway in world metres,
## `root_y`/`span` the local-space sway band, `translucency` the tip lift,
## `far_start`/`far_end` the optional camera-distance fade band for blossoms
## (0/0 leaves the batch at full range, the default for grass and trees).
## The shader is LIT (no unshaded, no emission) and paints ALBEDO from
## COLOR * tint, the same law as StandardMaterial3D.vertex_color_use_as_albedo.
func _foliage_material(key: String, tint: Color, strength: float, root_y: float,
		span: float, translucency: float, speed: float = 1.6, phase: float = 0.0,
		far_start: float = 0.0, far_end: float = 0.0) -> ShaderMaterial:
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := ShaderMaterial.new()
	mat.shader = FoliageWindShader
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("wind_strength", strength)
	mat.set_shader_parameter("root_y", root_y)
	mat.set_shader_parameter("wind_height", span)
	mat.set_shader_parameter("wind_speed", speed)
	mat.set_shader_parameter("wind_dir", Vector2(1.0, 0.25))
	mat.set_shader_parameter("wind_gust_dir", Vector2(0.35, -0.85))
	mat.set_shader_parameter("wind_phase", phase)
	mat.set_shader_parameter("gust", 0.55)
	mat.set_shader_parameter("translucency", translucency)
	mat.set_shader_parameter("roughness", 1.0)
	mat.set_shader_parameter("specular", 0.1)
	mat.set_shader_parameter("far_fade_start", far_start)
	mat.set_shader_parameter("far_fade_end", far_end)
	_mesh_registry[key] = mat
	return mat


## Single meadow flowers (KIND_FLOWER): the same paint as the plain detail
## material, with the blossom fade so a field of 10 cm heads turns back into
## meadow past ~40 m instead of sparkling as confetti. Sway is disabled here:
## each stem and head is its own instance, so they must stay locked together.
func _flower_material() -> ShaderMaterial:
	return _foliage_material("flower_mat", Color.WHITE, 0.0, 0.0, 0.42, 0.16, 1.4, 0.9, 14.0, 40.0)


## Round-12 biome-flora wind materials: one cached wind material per kind, each
## with its own phase offset and sway band so the four new batches never tick
## in step with each other or with the meadow carpet.
func _panscrub_material() -> ShaderMaterial:
	return _foliage_material("panscrub_mat", Color.WHITE, 0.030, 0.0, 0.85, 0.16, 1.05, 1.7)


func _lichen_material() -> ShaderMaterial:
	return _foliage_material("lichen_mat", Color.WHITE, 0.020, 0.0, 0.65, 0.14, 0.90, 2.6)


func _marisco_material() -> ShaderMaterial:
	return _foliage_material("marisco_mat", Color.WHITE, 0.075, 0.0, 1.50, 0.24, 1.45, 3.4)


func _wildflower_material() -> ShaderMaterial:
	# The drift patch stays rich at close range and melts into the meadow
	# from 22 m to 64 m, so mid/far drifts stop reading as confetti dots.
	return _foliage_material("wildflower_mat", Color.WHITE, 0.060, 0.0, 0.85, 0.34, 1.65, 5.1, 22.0, 64.0)


## Round-15 biome-flora wind materials: one cached material per kind, each
## with its own phase so the three new drifts never sway in step.
func _drygrass_material() -> ShaderMaterial:
	return _foliage_material("drygrass_mat", Color.WHITE, 0.085, 0.0, 1.10, 0.22, 1.35, 6.3)


func _broadleaf_material() -> ShaderMaterial:
	return _foliage_material("broadleaf_mat", Color.WHITE, 0.050, 0.0, 1.30, 0.20, 1.05, 7.7)


func _pinesapling_material() -> ShaderMaterial:
	return _foliage_material("pinesapling_mat", Color.WHITE, 0.030, 0.0, 1.40, 0.14, 0.80, 8.9)


## The grass carpet's material: the foliage wind shader (cull_disabled lives
## in the shader -- blades are two-sided cards; the ground convention does not
## apply to a prop). COLOR carries the clump gradient times the per-instance
## tint, so a meadow still reads as many greens.
func _grass_material() -> ShaderMaterial:
	return _foliage_material("grass_mat", Color.WHITE, 0.115, 0.0, 0.55, 0.38, 1.75)


## A tuft: a small vertex-graded blade clump (rooted at the ground, model +Y
## up like the grass carpet) so the detail layer reads as a thicker clump of
## grass rather than a smooth green cone. Vertex colours are LINEAR albedo,
## so the tips stay a deep green (the old 0.44/0.55/0.22 authored linear
## read as a pale yellow-white spike once tonemapped), and the blades are
## shorter and denser: a rooted clump, not a thin pale spike.
func _shared_tuft_mesh() -> Mesh:
	var key: String = "tuft"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x70F7
	var blade_normal := Vector3.UP
	var root_col := Color(0.045, 0.11, 0.04)
	var tip_a := Color(0.12, 0.27, 0.09)
	var tip_b := Color(0.20, 0.36, 0.13)
	var blades: int = 7
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.28, 0.28)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var ring: float = rng.randf_range(0.0, 0.12)
		var h: float = rng.randf_range(0.20, 0.38)
		var lean: float = rng.randf_range(0.04, 0.16)
		var wide: float = rng.randf_range(0.022, 0.042)
		var root: Vector3 = radial * ring
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tone: float = rng.randf()
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		var hue := Color(1.0 + (tone - 0.5) * 0.16, 1.0, 1.0 - (tone - 0.5) * 0.20)
		# Two crossed planes per blade, root edge dark -> pale tip, the same
		# clump law as the grass carpet.
		for plane in range(2):
			var wv: Vector3 = (side * wide) if plane == 0 else (radial * wide * 0.9)
			st.set_normal(blade_normal)
			st.set_color(root_col * hue)
			st.add_vertex(root - wv)
			st.set_normal(blade_normal)
			st.set_color(root_col * hue)
			st.add_vertex(root + wv)
			st.set_normal(blade_normal)
			st.set_color(tip_col * hue)
			st.add_vertex(tip)
	_mesh_registry[key] = st.commit()
	return _mesh_registry[key]


## A unit cylinder (r=1, h=1, origin-centred): the far tree batch and the
## cactus proxy scale it per instance, so one mesh serves every trunk.
func _unit_cyl() -> Mesh:
	var key: String = "unit_cyl"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	_mesh_registry[key] = cm
	return cm


## A cached opaque material for a colour. The families used to mint a
## StandardMaterial3D PER INSTANCE, so a built chunk carried 74 unique
## materials -- 74 draw-call state changes for a handful of tints. Colours
## are quantised to 1/16 per channel: the same colour to the eye, one
## material to the renderer (probe_world_perf pins the budget).
func _mat_bucket(col: Color, rough: float = 1.0) -> StandardMaterial3D:
	var key: String = "mb:%d:%d:%d:%d" % [
		int(round(clampf(col.r, 0.0, 1.0) * 16.0)),
		int(round(clampf(col.g, 0.0, 1.0) * 16.0)),
		int(round(clampf(col.b, 0.0, 1.0) * 16.0)),
		int(round(rough * 16.0))]
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(
		round(clampf(col.r, 0.0, 1.0) * 16.0) / 16.0,
		round(clampf(col.g, 0.0, 1.0) * 16.0) / 16.0,
		round(clampf(col.b, 0.0, 1.0) * 16.0) / 16.0,
		col.a)
	mat.roughness = rough
	_mesh_registry[key] = mat
	return mat


## Bark: one shared material for every trunk (near nodes and the far batch).
func _bark_material() -> StandardMaterial3D:
	var key: String = "bark_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.26, 0.17)
	mat.roughness = 1.0
	_mesh_registry[key] = mat
	return mat


## A seamless bark grain / normal tile (the rock noise law, with a warm ramp
## around 1.0 for the albedo so the species' bark colour keeps its authored
## value while the grooves read -- a raw 0..1 noise would halve every trunk).
func _bark_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var key: String = "bark_noise:%d:%d:%s" % [seed_val, int(round(freq * 1000.0)), str(as_normal)]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.as_normal_map = as_normal
	nt.bump_strength = 5.0
	if not as_normal:
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.70, 0.68, 0.64))
		ramp.set_color(1, Color(1.07, 1.04, 0.98))
		nt.color_ramp = ramp
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 4
	nt.noise = fn
	_mesh_registry[key] = nt
	return nt


## Species bark paint (round 10): the near trunk, flare and limbs read the
## species' own bark colour from TREE_SHAPE through the quantised material
## bucket, so a stand of birches, firs and baobabs is not one brown.
## T009 polish: the quantised colour carries a procedural bark grain and
## normal (triplanar, the rock-noise law), so a near trunk reads as bark
## instead of a flat painted pole; the material is cached per colour.
func _bark_material_for(shape: Dictionary) -> StandardMaterial3D:
	var col: Color = shape.get("bark", Color(0.36, 0.26, 0.17))
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "bark_mat:%d:%d:%d" % [qr, qg, qb]
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0, col.a)
	mat.albedo_texture = _bark_noise_texture(23, 0.085, false)
	mat.normal_enabled = true
	mat.normal_texture = _bark_noise_texture(29, 0.115, true)
	mat.normal_scale = 0.8
	mat.uv1_triplanar = true
	mat.uv1_triplanar_sharpness = 4.0
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	mat.roughness = 1.0
	_mesh_registry[key] = mat
	return mat


## Foliage: albedo comes from the batch's per-instance colour (the canopy
## tint), so the batch and the near node paint the same green. The crown rides
## the foliage wind shader with a small tip sway (world metres): the far lobes
## are unit spheres (local y -1..1), so the sway band is the whole sphere.
func _canopy_material() -> ShaderMaterial:
	return _foliage_material("canopy_mat", Color.WHITE, 0.065, -1.0, 2.0, 0.28, 1.15)


## The far proxy mesh for a detail kind: the kinds big enough to read at
## NEAR_RADIUS_M are a blob (bush/ore) or a column (cactus).
func _far_detail_mesh(kind: int) -> Mesh:
	if kind == KIND_CACTUS or kind == KIND_PINESAPLING:
		return _unit_cyl()
	return _shared_stone_mesh()


func _far_detail_material(kind: int) -> StandardMaterial3D:
	var key: String = "far_detail_mat_%d" % kind
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	match kind:
		KIND_BUSH:
			mat.albedo_color = Color.WHITE
			mat.vertex_color_use_as_albedo = true
		KIND_ORE:
			mat.albedo_color = Color(0.28, 0.26, 0.30)
			mat.metallic = 0.7
			mat.roughness = 0.4
		KIND_PANSCRUB, KIND_DRYGRASS, KIND_BROADLEAF, KIND_PINESAPLING:
			mat.albedo_color = Color.WHITE
			mat.vertex_color_use_as_albedo = true
		_:
			mat.albedo_color = Color(0.26, 0.42, 0.24)
	_mesh_registry[key] = mat
	return mat


## A unit low-poly sphere: the stone batch scales it per instance, so one
## shared mesh serves every pebble in every chunk.
func _shared_stone_mesh() -> Mesh:
	var key: String = "stone"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 7
	sm.rings = 4
	_mesh_registry[key] = sm
	return sm


## Round 17 clipmap primitive audit: the wildflower bloom is a 22-36 cm head
## seen in drifts of thousands (18,955 blooms on the boot seat), and the old
## shared sphere (7x4 = 70 tris) made the two wildflower families 96% of the
## whole MultiMesh triangle bill (2.01M of 2.10M). One 8-tri octahedron with
## the same unit bounds and smooth sphere normals reads the same from the
## third-person camera and costs an eighth of the triangles.
func _wildflower_bloom_mesh() -> Mesh:
	var key: String = "wildflower_bloom"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var eq: Array = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	var top := Vector3(0, 1, 0)
	var bot := Vector3(0, -1, 0)
	var faces: Array = [[top, eq[0], eq[2]], [top, eq[2], eq[1]], [top, eq[1], eq[3]], [top, eq[3], eq[0]],
		[bot, eq[2], eq[0]], [bot, eq[1], eq[2]], [bot, eq[3], eq[1]], [bot, eq[0], eq[3]]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		for v in (f as Array):
			st.set_normal((v as Vector3).normalized())
			st.add_vertex(v as Vector3)
	var mesh: ArrayMesh = st.commit()
	_mesh_registry[key] = mesh
	return mesh


## The stalk: a 3-sided open tube (6 tris, no caps) instead of the shared
## 6-segment capped cylinder (36 tris). A 2.2 cm stalk needs no rounder, and
## the foliage shader is cull_disabled so both windings read.
func _wildflower_stem_mesh() -> Mesh:
	var key: String = "wildflower_stem"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0: float = -0.5
	var y1: float = 0.5
	for k in range(3):
		var a0: float = TAU * float(k) / 3.0
		var a1: float = TAU * float(k + 1) / 3.0
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var v00: Vector3 = d0 + Vector3(0.0, y0, 0.0)
		var v01: Vector3 = d0 + Vector3(0.0, y1, 0.0)
		var v10: Vector3 = d1 + Vector3(0.0, y0, 0.0)
		var v11: Vector3 = d1 + Vector3(0.0, y1, 0.0)
		for tri in [[v00, d0], [v10, d1], [v11, d1], [v00, d0], [v11, d1], [v01, d0]]:
			var pair: Array = tri
			st.set_normal(pair[1] as Vector3)
			st.add_vertex(pair[0] as Vector3)
	var mesh: ArrayMesh = st.commit()
	_mesh_registry[key] = mesh
	return mesh


## Stones take their albedo from the MultiMesh's per-instance colour.
func _stone_material() -> StandardMaterial3D:
	var key: String = "stone_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 1.0
	mat.vertex_color_use_as_albedo = true
	_mesh_registry[key] = mat
	return mat


## The tuft field's material: the foliage wind shader (cull_disabled lives in
## the shader: a tuft is seen from every side, so there is no front to pick
## and no winding to get wrong). A shorter, softer sway than the grass carpet.
func _tuft_material() -> ShaderMaterial:
	return _foliage_material("tuft_mat", Color.WHITE, 0.060, 0.0, 0.36, 0.28, 1.55)


func _build_flower(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (radius_m + ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Flower%d" % node.get_child_count()
	g.position = base
	var stem_h: float = float(inst["stem_h"])
	var stem := MeshInstance3D.new()
	stem.mesh = _shared_cyl(0.022, 0.022, stem_h)
	stem.position = Vector3(0.0, stem_h * 0.5, 0.0)
	stem.material_override = _mat_bucket(Color(0.25, 0.40, 0.18))
	g.add_child(stem)
	var head := MeshInstance3D.new()
	head.mesh = _shared_sphere(float(inst["r_h"]), 1.3)
	head.position = Vector3(0.0, stem_h, 0.0)
	head.material_override = _mat_bucket(_bloom_palette()[int(inst["pal"]) % _bloom_palette().size()])
	g.add_child(head)
	node.add_child(g)


func _bloom_palette() -> Array:
	return [Color(0.95, 0.85, 0.35), Color(0.90, 0.45, 0.60), Color(0.75, 0.55, 0.90),
			Color(0.95, 0.60, 0.30), Color(0.92, 0.92, 0.88)]


func _build_mushroom(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (radius_m + ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Mushroom%d" % node.get_child_count()
	g.position = base
	var stem_h: float = float(inst["stem_h"])
	var stem := MeshInstance3D.new()
	stem.mesh = _shared_cyl(0.04, 0.04, stem_h)
	stem.position = Vector3(0.0, stem_h * 0.5, 0.0)
	stem.material_override = _mat_bucket(Color(0.85, 0.82, 0.72))
	g.add_child(stem)
	var cap := MeshInstance3D.new()
	cap.mesh = _shared_sphere(float(inst["cap_r"]), 1.5)
	cap.position = Vector3(0.0, stem_h + float(inst["cap_r"]) * 0.2, 0.0)
	cap.scale = Vector3(1.0, 0.6, 1.0)
	cap.material_override = _mat_bucket([Color(0.75, 0.30, 0.25), Color(0.55, 0.35, 0.70),
			Color(0.85, 0.70, 0.30), Color(0.35, 0.55, 0.45)][int(inst["pal"]) % 4])
	g.add_child(cap)
	node.add_child(g)


func _build_mycelium(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var mi := MeshInstance3D.new()
	mi.name = "Mycelium%d" % node.get_child_count()
	mi.mesh = _mycelium_disc(float(inst["patch_r"]))
	var hue: float = float(inst["hue"])
	mi.material_override = _mycelium_site_material(Color(0.35 + 0.2 * hue, 0.30, 0.55 + 0.2 * (1.0 - hue)))
	mi.position = dir * (radius_m + ground_lift + float(inst["h"]) + 0.03)
	node.add_child(mi)


func _build_shell(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_s"])
	var mi := MeshInstance3D.new()
	mi.name = "Shell%d" % node.get_child_count()
	mi.mesh = _shared_sphere(r, 1.4)
	mi.scale = Vector3(1.0, 0.5, 1.0)
	mi.material_override = _mat_bucket(Color(0.92, 0.90, 0.84))
	mi.position = dir * (radius_m + ground_lift + float(inst["h"]) + r * 0.35)
	node.add_child(mi)


func _build_wrack(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_w"])
	var mi := MeshInstance3D.new()
	mi.name = "Wrack%d" % node.get_child_count()
	mi.mesh = _shared_sphere(r, 1.5)
	mi.scale = Vector3(1.0, 0.7, 1.0)
	mi.material_override = _mat_bucket(Color(0.42, 0.32, 0.18).lerp(Color(0.30, 0.24, 0.14), float(inst["tint"])))
	mi.position = dir * (radius_m + ground_lift + float(inst["h"]) + r * 0.25)
	node.add_child(mi)


func _build_cattail(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (radius_m + ground_lift + float(inst["h"]) + 0.05)
	var g := Node3D.new()
	g.name = "Cattail%d" % node.get_child_count()
	g.position = base
	var h: float = float(inst["h_stalk"])
	var stalk := MeshInstance3D.new()
	stalk.mesh = _shared_cyl(0.02, 0.02, h)
	stalk.position = Vector3(0.0, h * 0.5, 0.0)
	stalk.material_override = _mat_bucket(Color(0.35, 0.45, 0.25))
	g.add_child(stalk)
	var head := MeshInstance3D.new()
	head.mesh = _shared_cyl(0.05, 0.05, 0.22)
	head.position = Vector3(0.0, h - 0.1, 0.0)
	head.material_override = _mat_bucket(Color(0.42, 0.30, 0.16))
	g.add_child(head)
	node.add_child(g)


func _build_bush(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_b"])
	var mi := MeshInstance3D.new()
	mi.name = "Bush%d" % node.get_child_count()
	mi.mesh = _shared_sphere(r, 1.4)
	mi.scale = Vector3(1.0, 0.8, 1.0)
	mi.material_override = _mat_bucket(Color(float(inst["tint_r"]), float(inst["tint_g"]), 0.22))
	mi.position = dir * (radius_m + ground_lift + float(inst["h"]) + r * 0.25)
	node.add_child(mi)


func _build_ore(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_o"])
	var mi := MeshInstance3D.new()
	mi.name = "Ore%d" % node.get_child_count()
	mi.mesh = _shared_sphere(r, 1.2)
	mi.material_override = _detail_ore_material()
	mi.position = dir * (radius_m + ground_lift + float(inst["h"]) + r * 0.2)
	node.add_child(mi)


func _build_cactus(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (radius_m + ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Cactus%d" % node.get_child_count()
	g.position = base
	var h: float = float(inst["h_c"])
	var mat: StandardMaterial3D = _mat_bucket(Color(0.26, 0.42, 0.24), 1.0)
	var trunk := MeshInstance3D.new()
	trunk.mesh = _shared_cyl(0.16, 0.19, h)
	trunk.position = Vector3(0.0, h * 0.5, 0.0)
	trunk.material_override = mat
	g.add_child(trunk)
	for a in range(int(inst.get("arms", 0))):
		var arm_h: float = h * (0.35 + 0.15 * float(a))
		var arm := MeshInstance3D.new()
		arm.mesh = _shared_cyl(0.10, 0.11, arm_h * 0.5)
		arm.material_override = mat
		var side: float = 1.0 if a % 2 == 0 else -1.0
		arm.position = Vector3(side * 0.16, arm_h, 0.0)
		arm.rotation.z = side * deg_to_rad(70.0)
		g.add_child(arm)
	node.add_child(g)


func _build_fern(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (radius_m + ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Fern%d" % node.get_child_count()
	g.position = base
	var frond_h: float = float(inst["frond_h"])
	var n: int = int(inst.get("fronds", 5))
	var mat: StandardMaterial3D = _mat_bucket(Color(0.22, 0.40, 0.20), 1.0)
	for k in range(n):
		var frond := MeshInstance3D.new()
		frond.mesh = _shared_cyl(0.015, 0.03, frond_h)
		frond.material_override = mat
		var fa: float = TAU * float(k) / float(n)
		frond.position = Vector3(cos(fa) * 0.05, frond_h * 0.42, sin(fa) * 0.05)
		frond.rotation = Vector3(sin(fa) * deg_to_rad(48.0), 0.0, -cos(fa) * deg_to_rad(48.0))
		g.add_child(frond)
	node.add_child(g)


func _build_log(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Log%d" % node.get_child_count()
	node.add_child(g)
	_batch_log_details([inst], g)


func _build_reed(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Reed%d" % node.get_child_count()
	node.add_child(g)
	_batch_reed_details([inst], g)


func _build_stump(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Stump%d" % node.get_child_count()
	node.add_child(g)
	_batch_stump_details([inst], g)


func _build_berry(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Berry%d" % node.get_child_count()
	node.add_child(g)
	_batch_berry_details([inst], g)


func _build_tallgrass(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "TallGrass%d" % node.get_child_count()
	node.add_child(g)
	_batch_tallgrass_details([inst], g)


func _build_panscrub(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "PanScrub%d" % node.get_child_count()
	node.add_child(g)
	_batch_panscrub_details([inst], g)


func _build_lichen(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Lichen%d" % node.get_child_count()
	node.add_child(g)
	_batch_lichen_details([inst], g)


func _build_marisco(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Marisco%d" % node.get_child_count()
	node.add_child(g)
	_batch_marisco_details([inst], g)


func _build_wildflower(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Wildflower%d" % node.get_child_count()
	node.add_child(g)
	_batch_wildflower_details([inst], g)


func _build_drygrass(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "DryGrass%d" % node.get_child_count()
	node.add_child(g)
	_batch_drygrass_details([inst], g)


func _build_broadleaf(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Broadleaf%d" % node.get_child_count()
	node.add_child(g)
	_batch_broadleaf_details([inst], g)


func _build_pinesapling(inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "PineSapling%d" % node.get_child_count()
	node.add_child(g)
	_batch_pinesapling_details([inst], g)


## The rock's biome color law (ported from the retired streamer: alpine/tundra gray,
## badlands rust, desert sandstone, swamp mossy, default weathered).
## T009 polish: a per-site tonal + warm/cool drift rides the biome hue, so a
## rock field batched behind one MultiMesh reads as many stones of one
## geology instead of one tint cloned across the hillside.
func _rock_color(dir: Vector3) -> Color:
	var base: Color = Color(0.45, 0.42, 0.40)
	match provider.biome_id(dir):
		TerrainGen.BiomeId.ALPINE, TerrainGen.BiomeId.TUNDRA:
			base = Color(0.52, 0.54, 0.58)
		TerrainGen.BiomeId.BADLANDS:
			base = Color(0.52, 0.33, 0.24)
		TerrainGen.BiomeId.DESERT:
			base = Color(0.60, 0.52, 0.38)
		TerrainGen.BiomeId.SWAMP:
			base = Color(0.36, 0.40, 0.30)
	var t: float = fposmod(sin(dir.x * 91.7 + dir.y * 37.3 + dir.z * 57.9 + 1.3) * 43758.5453, 1.0)
	var warm: float = fposmod(sin(dir.x * 23.9 + dir.y * 71.1 + dir.z * 41.3 + 0.7) * 24634.6345, 1.0)
	var c: Color = base.lerp(base.lightened(0.20), 0.18 + 0.64 * t)
	return Color(clampf(c.r * (0.97 + 0.09 * warm), 0.0, 1.0),
		clampf(c.g * (0.98 + 0.04 * (1.0 - warm)), 0.0, 1.0),
		clampf(c.b * (0.93 + 0.09 * (1.0 - warm)), 0.0, 1.0))


## A rock: a squat ellipsoid on its own radial, embedded ROCK_EMBED.
## THE ROCK FIELD, batched. A rock and each scree stone of its collar are the
## SAME unit sphere at different transforms, so a chunk paints the whole field
## as one MultiMesh. It used to emit one MeshInstance3D per rock and one per
## scree stone, each with its own material -- the rock field was the largest
## single source of nodes and materials in a built chunk (probe_world_perf).
## The tint the per-rock material carried now rides the instance colour, so the
## field keeps its variety at one draw call.
## The rock field's per-instance transform: yaw + a small seeded tilt and
## non-uniform scale from the rock's own direction, so one MultiMesh reads as
## varied stone instead of clones. Pure, so a test can drive it headless.
func _rock_batch_basis(dir: Vector3, yaw: float, r: float) -> Basis:
	var vh: float = fposmod(dir.x * 131.3 + dir.y * 47.1 + dir.z * 71.7, 1.0)
	var vs: float = fposmod(dir.x * 53.1 + dir.z * 97.9 + 0.37, 1.0)
	var rb: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, (vh - 0.5) * 0.30) * Basis(Vector3.FORWARD, (vs - 0.5) * 0.30)
	return Basis(rb.x * (r * (0.86 + 0.26 * vs)), rb.y * (r * (0.88 + 0.28 * vh)), rb.z * (r * (0.86 + 0.24 * (1.0 - vs))))


func _build_rock_batch(rocks: Array, node: Node3D) -> void:
	var total: int = 0
	for inst in rocks:
		total += 1 + (inst.get("scree", []) as Array).size()
	if total == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _rock_mesh(1.0, 2.0, 3)
	mm.instance_count = total
	var i: int = 0
	var rocks_n: int = 0
	var scree_n: int = 0
	for inst in rocks:
		var dir: Vector3 = inst["dir"]
		var seat: float = radius_m + ground_lift + float(inst["h"])
		var r: float = TerrainGen.ROCK_RADIUS * float(inst["scale"])
		mm.set_instance_transform(i, Transform3D(_rock_batch_basis(dir, float(inst["yaw"]), r),
			dir * (seat + TerrainGen.ROCK_EMBED)))
		mm.set_instance_color(i, _rock_color(dir))
		i += 1
		rocks_n += 1
		# The scree collar (v7): rubble on the rock's rim, two tints darker.
		for rubble in inst.get("scree", []):
			var sdir: Vector3 = rubble["dir"]
			var sr: float = float(rubble["r"])
			mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, 0.0).scaled(Vector3(sr, sr, sr)),
				sdir * (seat + TerrainGen.ROCK_EMBED * 0.4)))
			mm.set_instance_color(i, _rock_color(sdir).darkened(0.25))
			i += 1
			scree_n += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Rocks"
	mmi.multimesh = mm
	mmi.material_override = _rock_batch_material()
	mmi.set_meta("rock_count", rocks_n)
	mmi.set_meta("scree_count", scree_n)
	node.add_child(mmi)


## A seamless procedural rock grain. The boulders and the rock field used a
## flat albedo on a smooth sphere, so at spawn they read as white untextured
## blobs. One FastNoiseLite tile gives the stone a mottled grain and a bumpy
## normal without shipping a texture; triplanar mapping keeps the grain the
## same size on every face and every instance scale.
func _rock_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var key: String = "rock_noise:%d:%d:%s" % [seed_val, int(round(freq * 1000.0)), str(as_normal)]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.as_normal_map = as_normal
	nt.bump_strength = 7.0
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 4
	nt.noise = fn
	_mesh_registry[key] = nt
	return nt


## A lumpy rock mesh: the shared sphere with its vertices pushed in and out by
## a smooth lump field, then re-normalled so the facets catch the light. Cached
## per (radius, aspect, seed) like the plain sphere was.
func _rock_mesh(r: float, aspect: float, seed_val: int) -> ArrayMesh:
	var key: String = "rockmesh@%d@%d@%d" % [int(round(r * 64.0)), int(round(aspect * 64.0)), seed_val]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0 * aspect
	sm.radial_segments = 12
	sm.rings = 6
	var arrays: Array = sm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ph: float = float(seed_val) * 1.37
	for i in range(verts.size()):
		var v: Vector3 = verts[i]
		var d: Vector3 = v.normalized()
		# T009 polish: ridged (abs-sin) terms add angular breaks and flat facets
		# to the smooth lumps, so a stone reads as fractured rock instead of a
		# rippled egg; the base lump terms keep the overall silhouette.
		var ridge: float = 0.11 * (absf(sin(d.x * 5.3 + d.z * 4.1 + ph * 0.8)) - 0.5) \
			+ 0.08 * (absf(sin(d.y * 6.7 - d.x * 3.9 + ph * 1.1)) - 0.5)
		var lump: float = 0.17 * sin(d.x * 3.1 + ph) * cos(d.z * 2.7 + ph * 0.7) \
			+ 0.11 * sin(d.y * 4.3 + ph * 1.3) + 0.06 * sin(d.x * 7.1 + d.z * 5.3 + ph) \
			+ 0.035 * sin(d.x * 9.7 + d.y * 6.9 + d.z * 8.3 + ph * 0.5) + ridge
		verts[i] = v * (1.0 + lump)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays, Mesh.PRIMITIVE_TRIANGLES)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_registry[key] = mesh
	return mesh


## The boulder moss cap: damp green growth on the wet biome boulders.
func _moss_material() -> StandardMaterial3D:
	var key: String = "moss_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.23, 0.35, 0.16)
	mat.albedo_texture = _rock_noise_texture(13, 0.05, false)
	mat.normal_enabled = true
	mat.normal_texture = _rock_noise_texture(17, 0.07, true)
	mat.normal_scale = 0.5
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.6, 0.6, 0.6)
	mat.roughness = 1.0
	_mesh_registry[key] = mat
	return mat


## Round-10 moss variety: a damp boulder's cap drifts between deep moss and
## sunlit lichen green from its own direction (pure, deterministic).
func _moss_color_for(dir: Vector3) -> Color:
	var t: float = fposmod(sin(dir.x * 41.7 + dir.y * 27.3 + dir.z * 63.1) * 43758.5453, 1.0)
	return Color(0.17 + 0.10 * t, 0.31 + 0.12 * t, 0.12 + 0.05 * (1.0 - t))


## The moss cap's material for one boulder: the textured moss material with a
## quantised per-direction albedo, cached in the shared registry.
func _moss_material_for(dir: Vector3) -> StandardMaterial3D:
	var col: Color = _moss_color_for(dir)
	var qr: int = int(round(col.r * 16.0))
	var qg: int = int(round(col.g * 16.0))
	var key: String = "moss_mat:%d:%d" % [qr, qg]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat: StandardMaterial3D = _moss_material().duplicate() as StandardMaterial3D
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, col.b)
	_mesh_registry[key] = mat
	return mat


## True when a boulder in this biome wears a moss cap (deterministic from
## the boulder's own direction; no RNG sequence change).
func _boulder_moss_on(dir: Vector3) -> bool:
	var bid: int = provider.biome_id(dir)
	var moist: bool = bid == TerrainGen.BiomeId.FOREST or bid == TerrainGen.BiomeId.JUNGLE \
			or bid == TerrainGen.BiomeId.TAIGA or bid == TerrainGen.BiomeId.SWAMP \
			or bid == TerrainGen.BiomeId.GRASSLAND or bid == TerrainGen.BiomeId.ALPINE_MEADOW
	if not moist:
		return false
	return fposmod(dir.x * 37.7 + dir.y * 61.3 + dir.z * 83.9, 1.0) > 0.30


## THE ROCK DETAIL MATERIAL (top-10 win 7): one shared spatial shader
## (`data/shaders/rock_detail.gdshader`) for the rock field, boulders, their
## scree/collars and the single-boulder builder. The albedo is the
## per-instance tint times a planet-space procedural grain, the normal is
## bumped by the grain gradient, stones within u_wet_band_m above the sea
## surface darken and gloss over, and radial-up faces take patchy moss (dry
## rust / sandstone tints stay mostly bare). When the shader resource is
## absent the old grain StandardMaterial3D is built instead, so a headless
## run without the resource still paints stone.
const ROCK_DETAIL_SHADER_PATH: String = "res://data/shaders/rock_detail.gdshader"


func _rock_detail_shader() -> Shader:
	var key: String = "rock_detail_shader"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var sh: Shader = null
	if ResourceLoader.exists(ROCK_DETAIL_SHADER_PATH):
		sh = load(ROCK_DETAIL_SHADER_PATH) as Shader
	_mesh_registry[key] = sh
	return sh


## Push the planet-relative frame + sea surface radius onto a rock detail
## material. Called on every read, so a late ground_lift or a floating-origin
## shift is picked up by the cached material. The sea surface sits at
## `radius + ground_lift + sea_level` -- the same radial the deep beds and
## the drawn sea shell use.
func _bind_rock_detail(mat: Material) -> void:
	if mat == null or not (mat is ShaderMaterial):
		return
	var sm: ShaderMaterial = mat
	var sea_r: float = 0.0
	if provider != null and provider.has_method("sea_level") and radius_m > 0.0:
		sea_r = radius_m + ground_lift + float(provider.sea_level())
	sm.set_shader_parameter("u_planet_center", planet_center)
	sm.set_shader_parameter("u_planet_radius", radius_m)
	sm.set_shader_parameter("u_sea_radius", sea_r)


## The shared rock detail paint: shader material when the shader loads, the
## old StandardMaterial3D grain fallback otherwise. `tint` is the raw linear
## base multiplier (white for the batches, which carry their stone tint in
## the MultiMesh instance COLOR).
func _rock_detail_material(key: String, tint: Color, rough: float, moss: float) -> Material:
	if _mesh_registry.has(key):
		var cached: Material = _mesh_registry[key]
		_bind_rock_detail(cached)
		return cached
	var sh: Shader = _rock_detail_shader()
	var mat: Material = null
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("u_tint", Vector3(tint.r, tint.g, tint.b))
		sm.set_shader_parameter("u_roughness", rough)
		sm.set_shader_parameter("u_moss_amount", moss)
		sm.set_meta("rock_detail", true)
		mat = sm
	else:
		var fb := StandardMaterial3D.new()
		fb.albedo_color = tint
		fb.vertex_color_use_as_albedo = tint == Color.WHITE
		fb.albedo_texture = _rock_noise_texture(7, 0.035, false)
		fb.normal_enabled = true
		fb.normal_texture = _rock_noise_texture(11, 0.05, true)
		fb.normal_scale = 0.9
		fb.uv1_triplanar = true
		fb.uv1_world_triplanar = true
		fb.uv1_scale = Vector3(0.22, 0.22, 0.22)
		fb.roughness = rough
		mat = fb
	_mesh_registry[key] = mat
	_bind_rock_detail(mat)
	return mat


## The boulder material (single builder): warm grey stone through the shared
## rock detail shader (the builder carries its own separate moss cap).
func _boulder_material() -> Material:
	return _rock_detail_material("boulder_mat", Color(0.42, 0.39, 0.36), 0.95, 0.0)


## The rock batch's material: albedo comes from the per-instance colour (the
## tint the per-rock material used to carry) times the shared rock detail
## grain, so one material serves a field.
func _rock_batch_material() -> Material:
	return _rock_detail_material("rock_batch_mat", Color.WHITE, 0.94, 0.85)


## The shared vine-hang material (the single-tree builder used to mint one per
## hang; the near-tree batch and the single builder now read one).
func _vine_material() -> StandardMaterial3D:
	var key: String = "vine_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.40, 0.20)
	mat.roughness = 1.0
	_mesh_registry[key] = mat
	return mat


## A boulder's per-site stone tint (the batch's instance colour; the single
## builder's material carries the base tone).
func _boulder_color(dir: Vector3) -> Color:
	var t: float = fposmod(sin(dir.x * 71.3 + dir.y * 39.7 + dir.z * 83.1 + 0.9) * 43758.5453, 1.0)
	var base: Color = Color(0.42, 0.39, 0.36)
	return base.lerp(base.lightened(0.14), 0.20 + 0.60 * t)


## The boulder batch paints per-instance tones through the shared rock detail
## material (grain, bump, wet base line and moss on top faces included; the
## separate MossCaps batch stays).
func _boulder_batch_material() -> Material:
	return _rock_detail_material("boulder_batch_mat", Color.WHITE, 0.94, 0.85)


## The moss-cap batch paints per-instance moss tones through the shared moss grain.
func _moss_batch_material() -> StandardMaterial3D:
	var key: String = "moss_batch_mat"
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var mat: StandardMaterial3D = _moss_material().duplicate() as StandardMaterial3D
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	_mesh_registry[key] = mat
	return mat


## BOULDER FAMILY BATCH (issue #341): a chunk paints its boulders as
## MultiMeshes instead of 3-5 MeshInstance3D per boulder. Bodies group by lump
## seed (one batch per seed, unit mesh scaled per boulder), moss caps are one
## coloured batch and rim collars are one batch. The climbable body stays per
## boulder as an invisible copy of the unit mesh (the near-tree pattern), so
## PropCollider sizes the real box and `probe_terrain_planet` still finds one
## climbable body per boulder.
func _build_boulder_batch(boulders: Array, node: Node3D) -> void:
	if boulders.is_empty():
		return
	var body_groups: Dictionary = {}
	var moss_xf: Array = []
	var moss_col: Array = []
	var collar_xf: Array = []
	var collar_col: Array = []
	for inst in boulders:
		var dir: Vector3 = inst["dir"]
		var br: float = float(inst["radius"])
		var h: float = float(inst.get("h", 0.0))
		var yaw: float = float(inst.get("yaw", 0.0))
		var frame: Basis = _tangent_basis(dir, yaw)
		var seat: Vector3 = dir * (radius_m + ground_lift + h + br * 0.28)
		var seed_i: int = 3 + int(absf(dir.x + dir.z) * 17.0) % 5
		if not body_groups.has(seed_i):
			body_groups[seed_i] = {"mesh": _rock_mesh(1.0, 1.7, seed_i), "xf": [], "col": []}
		# THE BOULDER'S OWN RADIUS (2026-12-22): `_rock_mesh` always returns the
		# UNIT lumpy sphere (its `r` argument only keys the cache), so a boulder
		# used to paint and collide at ~1 m radius no matter its spec (3.5-6.5
		# m), with its rim collar floating at the spec rim. The spec radius now
		# scales the body transform, its moss cap and its climbable body.
		var bscale: Vector3 = Vector3(br, br, br)
		var body_xf: Transform3D = Transform3D(frame.scaled(bscale), seat)
		(body_groups[seed_i]["xf"] as Array).append(body_xf)
		(body_groups[seed_i]["col"] as Array).append(_boulder_color(dir))
		if _boulder_moss_on(dir):
			var cap_local := Transform3D(Basis().scaled(Vector3(0.66, 0.28, 0.62)), Vector3(0.04, 1.58, -0.03))
			moss_xf.append(body_xf * cap_local)
			moss_col.append(_moss_color_for(dir))
		for rim in inst.get("collar", []):
			var rdir: Vector3 = rim["dir"]
			collar_xf.append(Transform3D(_tangent_basis(rdir, 0.0),
				rdir * (radius_m + ground_lift + h + TerrainGen.ROCK_EMBED)))
			collar_col.append(_boulder_color(rdir).darkened(0.12))
		var body := MeshInstance3D.new()
		body.name = "BoulderBody"
		body.mesh = body_groups[seed_i]["mesh"]
		body.visible = false
		body.position = seat
		body.basis = frame.scaled(bscale)
		node.add_child(body)
		PropCollider.attach(body)
	for seed_k in body_groups.keys():
		var g: Dictionary = body_groups[seed_k]
		_batch_mmi("Boulders", g["mesh"], _boulder_batch_material(), g["xf"], g["col"], node)
	_batch_mmi("MossCaps", _rock_mesh(1.0, 0.42, 11), _moss_batch_material(), moss_xf, moss_col, node)
	_batch_mmi("BoulderCollars", _rock_mesh(1.0, 2.0, 5), _boulder_batch_material(), collar_xf, collar_col, node)


## A boulder: a squat climbable ellipsoid, collider-carried (blocks/climb).
func _build_boulder(inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var bmi := MeshInstance3D.new()
	bmi.name = "Boulder%d" % node.get_child_count()
	var br: float = float(inst["radius"])
	bmi.mesh = _rock_mesh(br, 1.7, 3 + int(absf(dir.x + dir.z) * 17.0) % 5)
	var bmat := _boulder_material()
	bmi.material_override = bmat
	bmi.position = dir * (radius_m + ground_lift + float(inst["h"]) + br * 0.28)
	var up: Vector3 = dir
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(0, 0, -1)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	var north: Vector3 = east.cross(up)
	# The mesh is the UNIT lumpy sphere, so the spec radius is the scale (the
	# moss cap child inherits it; the rim collars stay children of the chunk).
	bmi.basis = Basis(east, up, north).rotated(up, float(inst.get("yaw", 0.0))).scaled(Vector3(br, br, br))
	node.add_child(bmi)
	PropCollider.attach(bmi)
	if _boulder_moss_on(dir):
		var moss := MeshInstance3D.new()
		moss.name = "MossCap"
		moss.mesh = _rock_mesh(1.0, 0.42, 11)
		moss.scale = Vector3(0.66, 0.28, 0.62)
		moss.position = Vector3(0.04, 1.58, -0.03)
		moss.material_override = _moss_material_for(dir)
		bmi.add_child(moss)
	# The rim collar (v7): 1-2 small decorative rocks at the base.
	for rim in inst.get("collar", []):
		var rdir: Vector3 = rim["dir"]
		var crmi := MeshInstance3D.new()
		crmi.name = "Collar%d" % node.get_child_count()
		crmi.mesh = _rock_mesh(TerrainGen.ROCK_RADIUS, 2.0, 5)
		crmi.material_override = bmat
		crmi.position = rdir * (radius_m + ground_lift + float(inst["h"]) + TerrainGen.ROCK_EMBED)
		node.add_child(crmi)


## A tree: trunk cylinder + species canopy sphere, radial placement.
func _build_tree(inst: Dictionary, node: Node3D, near: bool) -> void:
	var dir: Vector3 = inst["dir"]
	var tree := Node3D.new()
	tree.name = "Tree%d" % node.get_child_count()
	var up: Vector3 = dir
	var basis: Basis = _tangent_basis(up, float(inst["yaw"]))
	var trunk_h: float = float(inst["trunk_h"])
	var crown: float = float(inst["crown"])
	var sp: int = int(inst["species"])
	var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
	var trunk_w_mult: float = float(shape["trunk_w"])
	var canopy_h_mult: float = float(shape["canopy_h"])
	var canopy_w_mult: float = float(shape["canopy_w"])
	var bare: bool = bool(shape["bare"])
	var bark_mat: StandardMaterial3D = _bark_material_for(shape)
	var trunk := MeshInstance3D.new()
	trunk.mesh = _shared_cyl(0.14 * trunk_w_mult, 0.22 * trunk_w_mult, trunk_h)
	trunk.material_override = bark_mat
	trunk.position = Vector3(0, trunk_h * 0.5, 0)
	tree.add_child(trunk)
	# Root flare: a short wider collar so the trunk meets the ground, not a pin.
	var flare := MeshInstance3D.new()
	flare.mesh = _shared_cyl(0.20 * trunk_w_mult, 0.34 * trunk_w_mult, 0.36)
	flare.material_override = bark_mat
	flare.position = Vector3(0, 0.14, 0)
	tree.add_child(flare)
	if sp != TerrainGen.TreeSpecies.PALM:
		# Limbs: root buttresses + branch forks merged into one bark mesh,
		# so the richer near tree costs one draw call instead of six.
		var limbs := MeshInstance3D.new()
		limbs.name = "Limbs"
		limbs.mesh = _tree_limbs_mesh(sp, shape, trunk_h, crown)
		limbs.material_override = bark_mat
		tree.add_child(limbs)
	if not bare:
		# The crown: ONE mesh carrying the species' lobe cluster (TREE_SHAPE),
		# positioned at the trunk top so the bark stays visible under the
		# foliage -- one centred ball used to swallow the whole trunk. The
		# crown's height shade rides its vertex colours, so a near tree keeps
		# the same per-tree material bucket it had before (no per-lobe nodes).
		var canopy := MeshInstance3D.new()
		canopy.mesh = _tree_crown_mesh(sp, shape, crown, _tree_variant(inst))
		canopy.material_override = _canopy_tint_material(_tree_base_color(inst, shape))
		canopy.position = Vector3(0, trunk_h, 0)
		tree.add_child(canopy)
		# The vine hangs (v7): thin tapered threads chained down the canopy rim.
		var vine_n: int = int(inst.get("vine_n", 0))
		var canopy_rim: float = trunk_h + crown * canopy_h_mult * 0.5
		for kv in range(vine_n):
			var hang_len: float = crown * 0.9 + 0.3
			var hang := MeshInstance3D.new()
			hang.mesh = _shared_cyl(0.035, 0.012, hang_len)
			hang.material_override = _vine_material()
			var vang: float = TAU * float(kv) / float(vine_n) + 0.4
			hang.position = Vector3(cos(vang) * crown * canopy_w_mult * 0.75, canopy_rim - hang_len * 0.5, sin(vang) * crown * canopy_w_mult * 0.75)
			tree.add_child(hang)
	tree.position = dir * (radius_m + ground_lift + float(inst["h"]))
	tree.basis = basis
	node.add_child(tree)
	if near:
		PropCollider.attach_trunk(tree)


# -- shared mesh registry (quantized keys; one resource per size class) --

## A species' crown as ONE mesh for the near tree: every lobe of TREE_SHAPE
## baked as a low-poly sphere at its lobe seat, with the crown's height shade
## in the vertex colours (multiplied by the tree's own tint material). Cached
## per (species, quantised crown), so trees of a size class share one mesh.
func _tree_crown_mesh(sp: int, shape: Dictionary, crown: float, variant: int = 0) -> Mesh:
	var v: int = posmod(variant, 4)
	var q: int = int(round(crown * 16.0))
	var key: String = "crown@%d@%d@%d" % [sp, q, v]
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var cq: float = float(q) / 16.0
	var hm: float = float(shape["canopy_h"])
	var wm: float = float(shape["canopy_w"])
	var lobes: Array = _tree_variant_lobes(shape, v)
	var max_dy: float = _tree_max_dy(lobes)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lobe in lobes:
		var dx: float = float(lobe[0])
		var dy: float = float(lobe[1])
		var dz: float = float(lobe[2])
		var r: float = cq * wm * float(lobe[3])
		var hh: float = cq * hm * float(lobe[4])
		var centre := Vector3(dx * cq * wm, dy * cq * hm, dz * cq * wm)
		_add_lobe(st, centre, r, hh, _tree_lobe_vertex_color(dy, max_dy), 9, 5)
	_mesh_registry[key] = st.commit()
	return _mesh_registry[key]


## The near tree's limbs mesh: four root buttresses plus two branch forks
## (three with a secondary twig on a bare snag), baked as one SurfaceTool
## ArrayMesh and cached per (species, quantised trunk_h, quantised crown).
func _tree_limbs_mesh(sp: int, shape: Dictionary, trunk_h: float, crown: float) -> Mesh:
	var qh: int = int(round(trunk_h * 16.0))
	var qc: int = int(round(crown * 16.0))
	var key: String = "limbs@%d@%d@%d" % [sp, qh, qc]
	if _mesh_registry.has(key):
		return _mesh_registry[key]
	var th: float = float(qh) / 16.0
	var cr: float = float(qc) / 16.0
	var tw: float = clampf(float(shape["trunk_w"]), 0.8, 1.7)
	var bare: bool = bool(shape.get("bare", false))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A mangrove (round 10) grows SIX long arched stilt roots instead of four
	# short buttresses, so its trunk reads as standing on legs at the tide line.
	var stilt: bool = sp == TerrainGen.TreeSpecies.MANGROVE
	var root_n: int = 6 if stilt else 4
	var root_len: float = 1.15 if stilt else clampf(0.42 + 0.22 * tw, 0.45, 0.95)
	var root_drop: float = -0.55 if stilt else -0.32
	for k in range(root_n):
		var ra: float = TAU * float(k) / float(root_n) + 0.35
		var rdir: Vector3 = Vector3(cos(ra), root_drop, sin(ra)).normalized()
		var rstart := Vector3(cos(ra) * 0.06 * tw, 0.20, sin(ra) * 0.06 * tw)
		_append_limb(st, rstart, rdir, root_len, 0.13 * tw, 0.035 * tw)
	var branch_n: int = 3 if bare else 2
	var reach: float = clampf(cr * 0.62, 0.55, 1.45)
	for k in range(branch_n):
		var frac: float = 0.46 + 0.32 * float(k) / maxf(float(branch_n - 1), 1.0)
		if not bare:
			frac = minf(frac, 0.66)
		var ba: float = 0.8 + float(k) * 2.35
		var bdir: Vector3 = Vector3(cos(ba), 0.48 + 0.12 * float(k % 2), sin(ba)).normalized()
		var bstart := Vector3(cos(ba) * 0.08 * tw, th * frac, sin(ba) * 0.08 * tw)
		var blen: float = reach * (0.90 + 0.15 * float(k))
		_append_limb(st, bstart, bdir, blen, 0.085 * tw, 0.028 * tw)
		if bare or k == 0:
			var tip: Vector3 = bstart + bdir * (blen * 0.62)
			var tdir: Vector3 = (bdir + Vector3(-sin(ba) * 0.55, 0.35, cos(ba) * 0.55)).normalized()
			_append_limb(st, tip, tdir, blen * 0.50, 0.045 * tw, 0.018 * tw)
	var mesh: ArrayMesh = st.commit()
	_mesh_registry[key] = mesh
	return mesh


## Append one tapered cylinder segment (a root or branch) to a SurfaceTool.
func _append_limb(st: SurfaceTool, start: Vector3, dir: Vector3, length: float, bottom_r: float, top_r: float) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = length
	cm.radial_segments = 8
	cm.rings = 1
	st.append_from(cm, 0, Transform3D(_basis_y(dir), start + dir * (length * 0.5)))


## One point on a lobe ellipsoid: theta from the top pole, phi around.
static func _lobe_point(centre: Vector3, r: float, hh: float, theta: float, phi: float) -> Vector3:
	var st: float = sin(theta)
	return centre + Vector3(st * cos(phi) * r, cos(theta) * hh, st * sin(phi) * r)


static func _lobe_normal(r: float, hh: float, theta: float, phi: float) -> Vector3:
	var st: float = sin(theta)
	return Vector3(st * cos(phi) / maxf(r, 0.001), cos(theta) / maxf(hh, 0.001), st * sin(phi) / maxf(r, 0.001)).normalized()


## One lobe vertex colour (T009 polish): the lobe's flat `col` shaded by its
## height inside the ellipsoid (dark underside, sunlit crown top) plus a
## gentle sun-side lift, so every canopy or shrub lobe reads as a rounded
## volume instead of a flat disc. Clamped so a bright tint can never clip.
static func _lobe_vertex_col(col: Color, theta: float, phi: float) -> Color:
	var yn: float = cos(theta)
	var sun: float = sin(theta) * (cos(phi) * 0.55 + sin(phi) * 0.35)
	var k: float = 0.84 + 0.24 * (0.5 + 0.5 * yn) + 0.05 * sun
	return Color(clampf(col.r * k, 0.0, 1.0), clampf(col.g * k, 0.0, 1.0),
		clampf(col.b * k, 0.0, 1.0), col.a)


## Add one ellipsoid lobe to a SurfaceTool with smooth outward normals and a
## per-vertex volume shade (the lobe's height + sun side around `col`).
static func _add_lobe(st: SurfaceTool, centre: Vector3, r: float, hh: float, col: Color, segs: int, rings: int) -> void:
	for i in range(rings):
		var t0: float = PI * float(i) / float(rings)
		var t1: float = PI * float(i + 1) / float(rings)
		for j in range(segs):
			var p0: float = TAU * float(j) / float(segs)
			var p1: float = TAU * float(j + 1) / float(segs)
			var a: Vector3 = _lobe_point(centre, r, hh, t0, p0)
			var b: Vector3 = _lobe_point(centre, r, hh, t1, p0)
			var c: Vector3 = _lobe_point(centre, r, hh, t1, p1)
			var d: Vector3 = _lobe_point(centre, r, hh, t0, p1)
			var na: Vector3 = _lobe_normal(r, hh, t0, p0)
			var nb: Vector3 = _lobe_normal(r, hh, t1, p0)
			var nc: Vector3 = _lobe_normal(r, hh, t1, p1)
			var nd: Vector3 = _lobe_normal(r, hh, t0, p1)
			var ca: Color = _lobe_vertex_col(col, t0, p0)
			var cb: Color = _lobe_vertex_col(col, t1, p0)
			var cc: Color = _lobe_vertex_col(col, t1, p1)
			var cd: Color = _lobe_vertex_col(col, t0, p1)
			for tri in [[a, na, ca], [c, nc, cc], [b, nb, cb],
					[a, na, ca], [d, nd, cd], [c, nc, cc]]:
				st.set_normal(tri[1] as Vector3)
				st.set_color(tri[2] as Color)
				st.add_vertex(tri[0] as Vector3)


## Near canopy material: the tree's tint as albedo, the crown's baked lobe
## shade as vertex colour (multiplied in), cached per 1/16 colour bucket.
## The near crown's per-tree paint bucket (quantised to 1/16): the foliage
## wind shader with the tree's own tint, the lobe vertex colours carrying the
## crown's height shade. Quantised so nearby trees share one material.
func _canopy_tint_material(col: Color) -> ShaderMaterial:
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "ctm:%d:%d:%d" % [qr, qg, qb]
	return _foliage_material(key, Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0),
		0.055, -1.0, 2.0, 0.25, 1.15)


func _shared_cyl(top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	var key: String = "c@%d@%d@%d" % [int(round(top_r * 64.0)), int(round(bottom_r * 64.0)), int(round(height * 64.0))]
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var cm := CylinderMesh.new()
	cm.top_radius = _q64(top_r)
	cm.bottom_radius = _q64(bottom_r)
	cm.height = _q64(height)
	# T097: the near-path detail stems, cactus arms/fern fronds and near tree
	# trunks share this cached cylinder. Godot's default is 64 sides x 4 rings
	# (768 tris per leaf); every caller is a 2-20 cm stalk, a 14-22 cm trunk or
	# a distant sea shape, so 8 sides x 1 ring (48 tris) reads the same and is
	# 16x lighter. Same segment law as _unit_cyl (6x1) and _append_limb (8x1).
	cm.radial_segments = 8
	cm.rings = 1
	_mesh_registry[key] = cm
	return cm


func _shared_sphere(r: float, aspect: float) -> SphereMesh:
	var key: String = "s@%d@%d" % [int(round(r * 64.0)), int(round(aspect * 64.0))]
	var hit = _mesh_registry.get(key)
	if hit != null:
		return hit
	var sm := SphereMesh.new()
	sm.radius = _q64(r)
	sm.height = _q64(r * 2.0 * aspect)
	# T097: blooms, mushroom caps, shells, wrack, bushes and ore are 10-80 cm
	# balls lit by flat vertex-coloured StandardMaterial3D (no normal map, no
	# UV read), so the default 64 x 32 sphere (4,224 tris per leaf) is waste;
	# 8 x 4 (80 tris, smooth normals kept) is 52x lighter and keeps the round
	# silhouette from the third-person camera.
	sm.radial_segments = 8
	sm.rings = 4
	_mesh_registry[key] = sm
	return sm


static func _q64(v: float) -> float:
	return round(v * 64.0) / 64.0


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


## A deep-water bed (the Sundered Sea's kelp shelf / pearl trench): a
## per-bed CLUSTER -- kelp strands + reef boulders on the shelf, vent
## spires + drowned stones in the trench -- plus three hidden stumps the
## deep_garden_binder flips per the harvest book. The garden rides a
## 'deep_garden' node carrying the plant ids, so the binder joins paint to
## the service's own depletion truth (the S14.7.3 law, now chunk-addressed).
func _build_deep_bed(inst: Dictionary, node: Node3D, near: bool) -> void:
	var dir: Vector3 = inst["dir"]
	var kind: int = int(inst["deep_kind"])
	var face: int = int(inst["face"])
	var bed_idx: int = int(inst["bed"])
	var zone_id: String = str(inst.get("zone_id", "zone_sundered_sea"))
	var up: Vector3 = dir
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(1, 0, 0)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	var north: Vector3 = up.cross(east)
	var sea_r: float = radius_m + ground_lift + provider.sea_level()
	var acc: int = _face_acc(face)
	# THE PER-PLANT TRUTH (the register call's jitter replayed seed-for-seed):
	# the paint learns which strand stands on which registered plant, so
	# per-plant depletion can shear the paint honestly.
	var plants := RandomNumberGenerator.new()
	plants.seed = (acc + 9091 + bed_idx * 101) % 9007199254740991
	var plant_dirs: Array = []
	var plant_depths: Array = []
	for k in range(3):
		var jx: float = plants.randf_range(-0.0016, 0.0016)
		var jy: float = plants.randf_range(-0.0016, 0.0016)
		plant_dirs.append((dir + east * jx + north * jy).normalized())
		# The jitter draw stays so the plant dirs keep their rng stream; the
		# depth is the plant's OWN sea-floor column, not a fixed band offset.
		var _jitter: float = plants.randf_range(-3.0, 3.0)
		plant_depths.append(maxf(0.5, sea_r - _deep_floor_r(plant_dirs[k])))
	var prefix := "deep_kelp" if kind == 1 else "deep_pearl"
	var plant_ids: Array = []
	for k in range(3):
		plant_ids.append("%s_%d_%d_%d" % [prefix, face, bed_idx, k])
	_register_deep_bed(zone_id, kind, plant_ids, plant_dirs, plant_depths, sea_r)
	var grove := Node3D.new()
	grove.name = "DeepGarden%d_%d" % [face, bed_idx]
	grove.add_to_group("deep_garden")
	grove.set_meta("deep_kind", kind)
	grove.set_meta("harvest_ids", plant_ids)
	var rng := RandomNumberGenerator.new()
	rng.seed = (acc + 31337 + bed_idx * 101) % 9007199254740991
	# THE PER-PLANT COVERAGE LAW: every registered plant must paint at least one
	# strand, else a live harvest node would show nothing to gather. Strands are
	# labelled plant_k in order, each first claimed by the nearest still-unpainted
	# plant; once all three are covered the rest fall back to plain nearest.
	var covered: Array = [false, false, false]
	# BATCHED PER GROVE (issue #341): a bed used to emit up to 21
	# MeshInstance3D (14 kelp + 4 reef + 3 stumps). Every part is now a
	# MultiMesh on the grove: strands/spires grouped per plant (one batch per
	# plant_k -- also the unit the binder shears), reef / drowned stones one
	# batch each, and each hidden stump a one-instance batch carrying its own
	# plant_k. The rng draw order is the old one, so the layout is unchanged.
	var kelp_groups: Dictionary = {}
	var spire_groups: Dictionary = {}
	var reef_xf: Array = []
	var stone_xf: Array = []
	# THE SEAT AUDIT (test seam): every part records its base minus the drawn
	# floor at its own radial and its top minus the sea line, so a probe can
	# prove the garden rides the sea floor without reading MultiMesh buffers.
	# [base_min, base_max, top_max, count].
	var audit: Array = [INF, -INF, -INF, 0]
	grove.set_meta("bed_depth_m", maxf(0.0, sea_r - _deep_floor_r(dir)))
	if kind == 1:
		# THE KELP SHELF: strands tall enough to read from the surface, seated
		# on the sea floor and sized to the local water column so the tips never
		# poke out of the water.
		for k in range(14):
			var spread: float = rng.randf_range(0.0008, 0.0075)
			var d_k: Vector3 = (dir + east * rng.randf_range(-spread, spread)
				+ north * rng.randf_range(-spread, spread)).normalized()
			var frac: float = rng.randf_range(0.55, 0.98)
			var floor_k: float = _deep_floor_r(d_k)
			var water_k: float = maxf(0.5, sea_r - floor_k)
			var h: float = maxf(0.4, (water_k - 0.25) * frac)
			# The strand rides the SAME tangent frame as every other oriented prop
			# (`_tangent_basis`), built at the strand's OWN radial `d_k`, and the
			# unit tapered kelp cylinder is scaled along that radial by `h`. It
			# used to be `Basis(east, d_k, north)` (determinant -1, sheared) and
			# per-strand MeshInstance3D nodes.
			var sframe: Basis = _tangent_stretch(d_k, rng.randf_range(0.0, TAU), h)
			var pk: int = _claim_plant(plant_dirs, d_k, covered)
			if not kelp_groups.has(pk):
				kelp_groups[pk] = []
			(kelp_groups[pk] as Array).append(Transform3D(sframe,
				d_k * (floor_k - DEEP_SEAT_EMBED_M + h * 0.5)))
			_deep_seat_audit(audit, floor_k - DEEP_SEAT_EMBED_M + h * 0.5, h, floor_k, sea_r)
		for k in range(4):
			var bd: Vector3 = (dir + east * rng.randf_range(-0.004, 0.004)
				+ north * rng.randf_range(-0.004, 0.004)).normalized()
			var bh: float = rng.randf_range(1.4, 2.8)
			var floor_bd: float = _deep_floor_r(bd)
			reef_xf.append(Transform3D(_tangent_stretch(bd, 0.0, bh),
				bd * (floor_bd - DEEP_SEAT_EMBED_M + bh * 0.5)))
			_deep_seat_audit(audit, floor_bd - DEEP_SEAT_EMBED_M + bh * 0.5, bh, floor_bd, sea_r)
	else:
		# THE TRENCH: pale vent spires + drowned stones, seated on the floor.
		for k in range(6):
			var sd: Vector3 = (dir + east * rng.randf_range(-0.003, 0.003)
				+ north * rng.randf_range(-0.003, 0.003)).normalized()
			var frac_s: float = rng.randf_range(0.45, 0.92)
			var floor_sd: float = _deep_floor_r(sd)
			var water_sd: float = maxf(0.5, sea_r - floor_sd)
			var sh: float = maxf(0.4, (water_sd - 0.25) * frac_s)
			var pk2: int = _claim_plant(plant_dirs, sd, covered)
			if not spire_groups.has(pk2):
				spire_groups[pk2] = []
			(spire_groups[pk2] as Array).append(Transform3D(
				_tangent_stretch(sd, 0.0, sh),
				sd * (floor_sd - DEEP_SEAT_EMBED_M + sh * 0.5)))
			_deep_seat_audit(audit, floor_sd - DEEP_SEAT_EMBED_M + sh * 0.5, sh, floor_sd, sea_r)
		for k in range(2):
			var pd: Vector3 = (dir + east * rng.randf_range(-0.002, 0.002)
				+ north * rng.randf_range(-0.002, 0.002)).normalized()
			var th: float = rng.randf_range(1.0, 1.8)
			var floor_pd: float = _deep_floor_r(pd)
			stone_xf.append(Transform3D(_tangent_stretch(pd, 0.0, th),
				pd * (floor_pd - DEEP_SEAT_EMBED_M + th * 0.5)))
			_deep_seat_audit(audit, floor_pd - DEEP_SEAT_EMBED_M + th * 0.5, th, floor_pd, sea_r)
	for pk in kelp_groups.keys():
		var km: MultiMeshInstance3D = _batch_mmi("Kelp%d" % int(pk), _shared_cyl(0.09, 0.17, 1.0),
			_kelp_material(), kelp_groups[pk], [], grove)
		if km != null:
			km.set_meta("plant_k", int(pk))
	for pk in spire_groups.keys():
		var sm: MultiMeshInstance3D = _batch_mmi("Spire%d" % int(pk), _shared_cyl(0.35, 1.1, 1.0),
			_reef_material(), spire_groups[pk], [], grove)
		if sm != null:
			sm.set_meta("plant_k", int(pk))
	_batch_mmi("Reef", _shared_cyl(1.2, 2.4, 1.0), _reef_material(), reef_xf, [], grove)
	_batch_mmi("TrenchStone", _shared_cyl(1.0, 1.8, 1.0), _reef_material(), stone_xf, [], grove)
	# THE STUMPS: hidden at build; the deep_garden_binder flips them off the
	# service's own depletion book (never a second book here). One one-instance
	# batch per plant so the binder's per-plant visibility law is unchanged.
	var stump_mat: Material = _kelp_material() if kind == 1 else _reef_material()
	var stump_dims: Vector3 = Vector3(0.10, 0.16, 0.55) if kind == 1 else Vector3(0.35, 0.6, 0.6)
	for k in range(3):
		var floor_st: float = _deep_floor_r(plant_dirs[k])
		var stump_r: float = floor_st - DEEP_SEAT_EMBED_M * 0.5 + stump_dims.z * 0.5
		var stump: MultiMeshInstance3D = _batch_mmi("Stump%d" % k,
			_shared_cyl(stump_dims.x, stump_dims.y, stump_dims.z), stump_mat,
			[Transform3D(_tangent_basis(plant_dirs[k], 0.0),
				(plant_dirs[k] as Vector3) * stump_r)], [], grove)
		_deep_seat_audit(audit, stump_r, stump_dims.z, floor_st, sea_r)
		if stump != null:
			stump.set_meta("plant_k", k)
			stump.visible = false
	grove.set_meta("floor_audit", {"base_min": float(audit[0]), "base_max": float(audit[1]),
		"top_max": float(audit[2]), "count": int(audit[3])})
	node.add_child(grove)


## Record one deep-bed part's seat: base minus the drawn floor at its own
## radial, and top minus the sea line. The builder calls this for every
## transform it appends, so the grove's `floor_audit` meta is the real seat.
func _deep_seat_audit(audit: Array, center_r: float, height: float, floor_r: float, sea_r: float) -> void:
	var base: float = center_r - height * 0.5 - floor_r
	var top: float = center_r + height * 0.5 - sea_r
	audit[0] = minf(float(audit[0]), base)
	audit[1] = maxf(float(audit[1]), base)
	audit[2] = maxf(float(audit[2]), top)
	audit[3] = int(audit[3]) + 1


## The DRAWN sea-floor radius at a direction: the clipmap's own vertex law
## (`radius + draw_lift + ground_height`), read through the prop layer's
## ground_lift. Every deep-bed part seats on this value so the garden rides
## the ground the player sees.
func _deep_floor_r(dir: Vector3) -> float:
	return radius_m + ground_lift + provider.ground_height(dir)


## Register a bed's three plants as live HarvestService nodes (the gather
## half of the one placement law). Main thread only (service registration
## is a side effect, never worker work).
func _register_deep_bed(zone_id: String, kind: int, plant_ids: Array,
		plant_dirs: Array, plant_depths: Array, sea_r: float) -> void:
	var svc = _harvest_service()
	if svc == null or not svc.has_method("register_node"):
		return
	if _deep_registered.has(plant_ids[0]):
		return
	_deep_registered[plant_ids[0]] = true
	var item_id := "res_kelp_fiber" if kind == 1 else "res_abyss_pearl"
	var respawn: float = DEEP_KELP_RESPAWN if kind == 1 else DEEP_PEARL_RESPAWN
	for k in range(plant_ids.size()):
		var d_k: Vector3 = plant_dirs[k]
		var depth_k: float = float(plant_depths[k])
		# THE BAND FOLLOWS THE FLOOR: the plant's own sea-floor depth +- the
		# gather reach. A fixed 30-45 / 50-58 m band was unreachable (the
		# planet's deepest sea floor is ~14.8 m), so no live diver could ever
		# gather a bed even once it was visible.
		var band_min: float = maxf(0.5, depth_k - DEEP_GATHER_REACH_M)
		var band_max: float = depth_k + DEEP_GATHER_SLACK_M
		svc.register_node(str(plant_ids[k]), zone_id, item_id,
			d_k * (sea_r - depth_k), 1, respawn, band_min, band_max)


## Register a land detail's harvestable node (the gather half of the one
## placement law, for the drawn mushrooms / ore / bushes). The zone comes
## from the provider (the main world's homeland -> the starter plains);
## a world with no zone law registers nothing (its flora is paint only).
## Main thread only (service registration is a side effect).
func _register_land_harvest(inst: Dictionary) -> void:
	var kind: int = int(inst.get("kind", -1))
	var item_id: String = ""
	var respawn: float = 60.0
	match kind:
		KIND_MUSHROOM:
			item_id = "res_mooncap"
			respawn = 240.0
		KIND_ORE:
			item_id = "res_iron_ore"
			respawn = 90.0
		KIND_BUSH:
			item_id = _bush_item(int(inst.get("bid", -1)))
			respawn = 45.0
		_:
			return
	var dir: Vector3 = inst["dir"]
	var zone_id: String = provider.zone_for_dir(dir) if provider.has_method("zone_for_dir") else ""
	if zone_id.is_empty():
		return
	var svc = _harvest_service()
	if svc == null or not svc.has_method("register_node"):
		return
	var site_id: String = str(inst.get("site_id", ""))
	if site_id.is_empty() or _land_registered.has(site_id):
		return
	_land_registered[site_id] = true
	svc.register_node(site_id, zone_id, item_id,
		dir * (radius_m + ground_lift + float(inst.get("h", 0.0))), 1, respawn)


## The bush's yield: the alpine meadow's herb, else iron ore (the retired streamer's
## own bush law -- the biome the site stands in decides).
func _bush_item(bid: int) -> String:
	if bid == TerrainGen.BiomeId.ALPINE_MEADOW:
		return "res_moonpetal"
	return "res_iron_ore"


## The plant a strand stands on (nearest of the bed's three), so per-plant
## depletion shears the paint honestly.
func _nearest_plant(plant_dirs: Array, d: Vector3) -> int:
	var owner: int = 0
	for pk in range(plant_dirs.size()):
		if (plant_dirs[pk] as Vector3).angle_to(d) < (plant_dirs[owner] as Vector3).angle_to(d):
			owner = pk
	return owner


## Assign a strand to the nearest plant, but guarantee every plant is painted
## at least once: an unpainted plant outranks a painted one so no registered
## harvest node is left with nothing to gather. `covered` is mutated in place.
func _claim_plant(plant_dirs: Array, d: Vector3, covered: Array) -> int:
	var owner: int = -1
	var best: float = INF
	for pk in range(plant_dirs.size()):
		if bool(covered[pk]):
			continue
		var a: float = (plant_dirs[pk] as Vector3).angle_to(d)
		if a < best:
			best = a
			owner = pk
	if owner < 0:
		return _nearest_plant(plant_dirs, d)
	covered[owner] = true
	return owner


## The stable per-face accumulator the bed seeds read (world-seed only, no
## day salt -- anchored culture must survive a re-stream). Reads the SAME
## face seed bytes the retired streamer's authored beds derived from, so the garden
## paint (strand placement + its plant_k shearing) is byte-identical to the
## pre-port look.
func _face_acc(face: int) -> int:
	var bytes: PackedByteArray = TerrainGen.face_seed_bytes(world_seed, face)
	var acc: int = 0
	for b in bytes:
		acc = (acc * 131 + b) % 9007199254740991
	return acc


## The same fold, keyed by a prop chunk: the rock field's scree collars
## need a per-chunk seed (the landmarks use the face's).
func _chunk_acc(key: int) -> int:
	var bytes: PackedByteArray = SeedChain.derive_seed([world_seed], "props/chunk_acc/%d" % key)
	var acc: int = 0
	for b in bytes:
		acc = (acc * 131 + b) % 9007199254740991
	return acc


## The HarvestService (absent in bare hosts; registration is then skipped).
func _harvest_service():
	var tree = Engine.get_main_loop()
	if tree == null or not (tree is SceneTree):
		return null
	return (tree as SceneTree).root.get_node_or_null(NodePath("HarvestService"))


## The shelf's green-black kelp (one cached material).
var _kelp_mat_res: StandardMaterial3D = null
var _reef_mat_res: StandardMaterial3D = null

func _kelp_material() -> StandardMaterial3D:
	if _kelp_mat_res != null:
		return _kelp_mat_res
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.32, 0.24)
	m.roughness = 1.0
	_kelp_mat_res = m
	return m


## The reef's wet stone (one cached material).
func _reef_material() -> StandardMaterial3D:
	if _reef_mat_res != null:
		return _reef_mat_res
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.27, 0.27)
	m.roughness = 1.0
	_reef_mat_res = m
	return m
