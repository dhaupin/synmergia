## GlobeClipmap - the player-centred polar clipmap terrain renderer.
##
## Replaces the retired globe_terrain_streamer's RENDERING (the icosa
## face-patch LOD with skirts + async derive + hot-reload graft) with a
## geometric ring ladder that draws the SAME ground law
## (TerrainGen.terrain_height + splat_skin). Addressing stays
## icosahedral; only the drawn mesh changes.
##
## WHY (see labs/prd-clipmap.md):
##  - The retired streamer's discrete per-face LOD draws the ground in ~165 m
##    cells at L7, so authored structures (which ride the analytic walk
##    law) float above the coarse drawn mesh and the LOD band flip makes
##    the gap SNAP on approach. The clipmap's innermost cells are ~8 m,
##    so the drawn ground under the player IS the law (measured delta
##    ~0.5 m) and the transition to coarse ground is smooth.
##  - Constant SEG cells across levels stitch the rings with NO skirts and
##    NO seams (level L's outer boundary shares directions with L+1's
##    inner boundary, and the centre cap shares ring 0's inner boundary).
##  - Constant triangle count regardless of visible range.
##
## THE COST LAW (measured, labs/prd-clipmap.md sec 2): a COLD ground-law
## sample is ~245 us (height) / ~681 us (height + splat color); a warm
## (sector-cache hit) sample is ~2 us. A 5.8k-vertex clipmap therefore
## costs ~3 s COLD, so the renderer:
##  L1 HYSTERESIS -- the lattice is snapped to a global arc grid and only
##     re-centres when the player crosses RE_CENTER_M from it, so a
##     rebuild is rare (not every frame, not every step).
##  L2 MEMOIZE -- height + color read through a per-quantized-direction
##     memo (the frame sector_cache); overlapping sectors hit at ~2 us.
##  L3 TIME-BUDGET -- a re-centre marks the rings dirty and the tick
##     advances an incremental builder at most BUDGET_MS per frame, so no
##     single frame pays the full rebuild.
##
## RefCounted helper (preloaded by the globe scene; no autoload), matching
## the retired streamer's shape so the swap is one line in globe_world.
extends RefCounted

const FacePatches = preload("res://core/frame/math/icosahedral_faces.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropLayer = preload("res://core/world/prop_layer.gd")
## T144: the grass law's tier profile (stop radius) drives the distant meadow
## blend's camera-distance band, so far ground agrees with the near carpet.
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const SectorCache = preload("res://core/frame/kv/sector_cache.gd")
const WaterKit = preload("res://core/world/water_kit.gd")

signal face_changed(old_face: int, new_face: int)
signal patch_loaded(face: int)
signal patch_unloaded(face: int)

## Mirrors globe_world.TILE_LIFT: the
## draw sits this far above the base shell so it never hides inside it.
const TILE_LIFT: float = 0.52

## THE RING LADDER. SEG angular cells and RSUB radial cells are CONSTANT
## across levels (the stitch law).
const SEG: int = 128          # angular cells per full circle
const RSUB: int = 8           # radial cells per level
## THE SHORELINE SPLIT LAW (r38): a ring quad that straddles the sea line is
## split this many levels deep at its edge midpoints (each midpoint sampled
## from the same ground law) before it is emitted, so the drawn coast follows
## the true shore. Only its land-side part is emitted: base ring ground under
## the sea line is not drawn (the sea shell is the water there), so the
## shallow seabed no longer z-fights the translucent shell into a pale apron
## with straight sawtooth edges along the coast.
const COAST_SPLIT_LEVELS: int = 4
const N_LEVELS: int = 5       # annuli 0..4 -> radii r0 .. r0*2^5
## Inner radius as a fraction of the planet radius. At R=20000 this is a
## ~156 m inner boundary, an ~8 m innermost cell, and level 4 reaches
## ~5 km (past the ~4 km camera far plane; the horizon sphere covers on).
const INNER_R_FRAC: float = 0.0078

## Re-centre hysteresis: the lattice re-snaps only when the player is this
## far (metres of ground arc) from its centre -- a rebuild is rare (L1).
const RE_CENTER_M: float = 150.0
## A recentre this far from the last centre is a teleport/world shift, not a
## walk: build the whole lattice with the parallel cold build in that frame
## (a few seconds) instead of streaming the cap and rings over many 4 ms
## frames, so a teleported player lands on terrain, never on the void.
const TELEPORT_BUILD_M: float = 600.0

## Per-frame rebuild budget (L3). The incremental builder advances until
## this many ms have elapsed, so a re-centre spreads over many frames.
const BUDGET_MS: float = 4.0

## Centre lattice quantization, metres of ground arc (L1). Sub-cell, so a
## snap moves the tessellation by a fraction of the innermost cell.
const CENTER_SNAP_M: float = 4.0

var radius: float = 20000.0
var world_seed: PackedByteArray = PackedByteArray()
var terrain_on: bool = true
var parent: Node3D = null

## The icosa face under the player (parity with the retired streamer's boot gate).
var current_face: int = -1

var _root: Node3D = null          # the clipmap holder under world_root
var _cap_mesh: MeshInstance3D = null
var _ring_meshes: Array = []      # int level -> MeshInstance3D
var _ring_tris: Array = []        # int level -> tri count
var _ring_built: Array = []       # int level -> bool (has a live mesh)
## The ground provider (labs/prd-clipmap.md 10): the clipmap reads ALL ground
## law through this seam, so the SAME renderer draws any globe. Default is the
## main world (TerrainProvider); a world passes its own into configure().
var provider = null
## The draw lift above the provider's ground (the tile-lift): the drawn mesh
## sits this far above the walk line to avoid z-fighting. A world whose
## authored geometry already rides the base shell passes 0 (so the draw and
## the structures share one walk line).
var draw_lift: float = TILE_LIFT

## Lattice state: the snapped centre direction (L1).
var _center_dir: Vector3 = Vector3.ZERO
var _last_player_dir: Vector3 = Vector3.ZERO
## Incremental build jobs, near-first: each {kind, level, cursor, st, grid}.
var _jobs: Array = []
var _building: bool = false
var _prop_layer = null            # PropLayer: the chunk-addressed flora
## Parallel cold-build book (build_all): per-job derived vertex arrays
## cross the mutex from the workers; the meshes are installed on the
## main thread (the retired streamer's derive/apply split, same law).
var _build_mutex := Mutex.new()
var _build_results: Dictionary = {}
var _build_next: int = 0
var _build_jobs: Array = []
## ASYNC COLD REBUILD (R5): a teleport past TELEPORT_BUILD_M derives the
## lattice jobs on WorkerThreadPool and installs them on the MAIN thread
## over the following budgeted ticks, near-first (cap, rings 0..N-1,
## detail anchors). The old meshes stay in the tree until each new job
## installs, so the teleport tick returns in a few ms instead of the
## synchronous cold build's seconds. `build_all()` stays for boot + probes.
## Workers derive against a DETACHED snapshot (`_cold_ctx`: a bare clipmap
## copy carrying the snapped `_center_dir` + a deep copy of `_detail`),
## never the live clipmap: a later re-centre may mutate the live lattice
## while an older generation's tasks still run (their results are dropped).
var _cold_pending: bool = false
var _cold_jobs: Array = []        # [{kind, level, task, done, data, water}]
var _cold_ctx = null              # detached derive-context snapshot
var _cold_book: Dictionary = {}   # {mutex, results{index: [ground, water]}}
var _cold_next_install: int = 0   # next job index to install (keeps order)
var _cold_gen: int = 0
var _cold_stale: Array = []       # [{task, ctx, book}]: superseded, await reap

## The per-quantized-direction ground sample (L2): ONE fused cache now
## serves both the height and the colour -- TerrainGen owns the memo, so
## the clipmap drops its old parallel _memo_h/_memo_col (Stage 4 of
## labs/prd-ground-sample.md). One ground_sample per vertex feeds both
## _memo_height and _memo_color.

const _skin_shader = preload("res://data/shaders/terrain_splat.gdshader")
## T149: the waterfall ribbon material (unshaded foam streaks, zero samplers).
const WATERFALL_SHADER = preload("res://data/shaders/waterfall.gdshader")
const WATERFALL_KEEP_M: float = 900.0
const WATERFALL_SEARCH_M: float = 160.0   # TerrainGen.cliff_fall_site's default search disc
var _waterfall_node: MeshInstance3D = null
var _waterfall_dir: Vector3 = Vector3.ZERO
var _waterfall_mat: ShaderMaterial = null
var _waterfall_site: Dictionary = {}
var _wf_task: int = -1                    # in-flight fall search (T164)
var _wf_book: Dictionary = {}
var _wf_ctx = null
var _wf_dir: Vector3 = Vector3.ZERO
var _wf_stale: Array = []
const QualityTierRef = preload("res://core/world/quality_tier.gd")
var _skin_mat: ShaderMaterial = null
## THE DETAIL PATCH (the LOD seam): authored regions named by the provider's
## `detail_anchors()` are drawn at a fine cell size over the coarse ring
## ladder; the base triangles whose centroid falls in a core rectangle are
## cut and the patch's margin ring blends from the analytic law to the base
## mesh surface so no seam shows. Detail tris are NOT counted in the ring
## ladder's constant triangle count (`detail_triangle_count()` reports them).
const DETAIL_MIN_RADIUS: float = 1000.0
const DETAIL_CONFORM_LIFT: float = 0.06
## THE NEAR-FIELD DETAIL PATCH (auto anchor, labs/prd-terrain-aaa.md 3.6): a
## fine patch centred on the clipmap's snapped `_center_dir`, sampled
## EXACTLY (SectorCache bypass) inside the core so the ground under the
## player is the analytic law with no 10 m sector quantization. Its margin
## blends height, splat, splat2, aux and tint into the base lattice sample.
## ONE TIER TABLE: cell / half / margin per quality tier (keys are the
## QualityTier ids). MEDIUM is the shipped 3 m / 60 m / 12 m law (49x49
## grid); HIGH buys a finer, wider patch; LOW a cheaper one. The anchor grid
## is derived from this table in `_refresh_near_anchor`, so no consumer
## carries its own copy.
const NEAR_LOD_TIERS: Dictionary = {
	"high": {"cell_m": 2.5, "half_m": 70.0, "margin_m": 10.0},
	"medium": {"cell_m": 3.0, "half_m": 60.0, "margin_m": 12.0},
	"low": {"cell_m": 4.0, "half_m": 48.0, "margin_m": 12.0},
}


## The near-patch grid config for a quality tier id (empty = installed
## tier). An unknown tier falls back to the MEDIUM law.
static func near_lod_config(tier_id: String = "") -> Dictionary:
	var key: String = tier_id if not tier_id.is_empty() else QualityTierRef.id()
	return NEAR_LOD_TIERS.get(key, NEAR_LOD_TIERS["medium"])
## THE POLAR CAP GRID: the centre cap is a polar sub-grid (radial rows at
## these fractions of r0, SEG angular cells) instead of a one-ring fan, so
## the near field under the player has real mesh resolution and the near
## patch can cut the base rows it covers. Constant vertex count (SEG per
## row) and front-facing through `_tri`, same law as the rings.
const CAP_ROW_FRAC: Array = [0.08, 0.16, 0.24, 0.31, 0.385, 0.4615, 0.6, 0.8, 1.0]
var _detail: Array = []
var _detail_meshes: Array = []
var _detail_tri_counts: Array = []
## T146: per detail level, the mesh surface index that carries the standing
## water sheet (-1 when none). The detail patch's surface 1 is the SEA sheet;
## the standing-water sheet is appended after it so the near field around the
## player draws ponds and lake shallows with still_water.gdshader too.
var _detail_sheet_surface: Dictionary = {}
var _detail_tris: int = 0
var _near_index: int = -1
## THE SEA LOOK on the detail patch: the world's own ocean material (handed
## in by set_sea_look) so the patch's sea surface matches the global shell
## where the coarse shell's chord sag would sink below the shallow bay.
var _sea_look: Material = null
var _sea_look_fallback: StandardMaterial3D = null
## The planet centre in WORLD space (floating-origin shift): the shader's
## radial up and projections must read planet-relative positions.
var _planet_center: Vector3 = Vector3.ZERO

## The standing-water sheet material (surface 1 on a ring/cap mesh) and the
## raised road-deck mesh. Both read vertex colours, so the tint/bridge laws
## the retired streamer authored actually show (its materials left
## `vertex_color_use_as_albedo` off, so its water/deck tints never rendered).
## T146: a ShaderMaterial from data/shaders/still_water.gdshader (depth falloff,
## ripple normal, foam line, sparkle, underwater branch); a StandardMaterial
## fallback when the shader file is absent.
var _water_mat: Material = null
var _deck_mesh: MeshInstance3D = null
var _sea: float = -1.0e9
## T146: the still-water shader path.
const STILL_WATER_SHADER_PATH: String = "res://data/shaders/still_water.gdshader"
## Minimum water depth (m) for a sheet to draw. T146 lowered this from 0.35 to
## the sheet's shallow line (WaterClarity.SHEET_MIN_DEPTH = 0.10, the same line
## the wading reed law uses), so the shallow fringe the reeds stand in is
## drawn water, not bare wet ground.
const WATER_BEACH_MIN: float = 0.10
## The cartway ribbon half-width, radians of arc (~64 m at the canon radius).
## OWNED BY THE ROAD LAW: TerrainGen draws the same number, because the law
## that carves the road also decides how much ground the deck occupies (the
## scatter layer refuses to plant on it). One constant, two readers.
const DECK_RIBBON_HALF: float = TerrainGen.ROAD_RIBBON_HALF_ANG
## The cartway ribbon draws inside this arc of the snapped centre (~1.2 km at
## 20 km): far enough to include the plaza-to-harbor road at spawn (its first
## node is ~980 m out; `probe_clipmap` G7), near enough to stay off the
## coarse rings where a ribbon over the terrain mesh would show daylight.
const DECK_REACH_ANG: float = 0.06
## The deck sits this far above the graded bed so the surface reads over the road
## tint the ground skin already lays down (and never z-fight it).
const DECK_LIFT: float = 0.15


## `p_provider` (optional): the world's GroundProvider. Omitted -> the main
## world's TerrainProvider (so existing callers keep working unchanged).
func configure(p_radius: float, _p_target_edge: float, p_parent: Node3D, p_provider = null, p_draw_lift: float = TILE_LIFT) -> void:
	# R5: a re-configure replaces the prop layer; release its worker tasks first.
	if _prop_layer != null and _prop_layer.has_method("shutdown"):
		_prop_layer.shutdown()
	radius = p_radius
	parent = p_parent
	provider = p_provider if p_provider != null else TerrainProvider.new()
	draw_lift = p_draw_lift
	world_seed = provider.seed_bytes() if provider.has_method("seed_bytes") else TerrainGen.world_seed_bytes()
	_sea = provider.sea_level()
	_root = Node3D.new()
	_root.name = "ClipmapRoot"
	parent.add_child(_root)
	for lvl in range(N_LEVELS):
		_ring_meshes.append(null)
		_ring_tris.append(0)
		_ring_built.append(false)
	_setup_detail()
	# THE PROP LAYER (labs/prd-clipmap.md 9): the ground MESH and the flora
	# are two systems. The clipmap draws the ground; this chunk-addressed
	# layer streams the trees/rocks/detail around the player, shared with
	# every renderer and every world through a GroundProvider.
	_prop_layer = PropLayer.new()
	_prop_layer.configure(provider, p_radius, _root)
	# Props ride the SAME drawn surface this clipmap lifts by draw_lift,
	# or every trunk/tuft seats itself under the mesh.
	_prop_layer.ground_lift = draw_lift


func terrain_on_flag() -> bool:
	return terrain_on


## Rebind the shader's planet centre after a floating-origin shift (the
## world root moved, so the planet-relative frame moved with it).
func set_planet_center(c: Vector3) -> void:
	_planet_center = c
	if _skin_mat != null:
		_skin_mat.set_shader_parameter("u_planet_center", c)
	if _prop_layer != null:
		_prop_layer.planet_center = c


## Hand the clipmap the world's ocean surface look (the material the sea
## shell draws with) so the detail patch's local sea surface reads the same.
func set_sea_look(mat: Material) -> void:
	_sea_look = mat
	for lv in range(_detail_meshes.size()):
		var mi = _detail_meshes[lv]
		if mi == null or mi.mesh == null:
			continue
		var sc: int = mi.mesh.get_surface_count()
		# A mesh with NO sea sheet but a standing-water sheet at surface 1
		# keeps still_water there; the sea surface sits at 2 only in that case.
		var sea_i: int = 2 if int(_detail_sheet_surface.get(lv, -1)) == 1 else 1
		if sc > sea_i:
			mi.set_surface_override_material(sea_i, _sea_surface_material())


## Push a moved sun direction into the EXISTING local sea-sheet material in
## place (no fresh material copy). The world updates the shell material at its
## source; this keeps the sheets the detail patches already draw in step.
func push_sea_sun(sun_dir: Vector3) -> bool:
	if _sea_sheet_mat == null:
		return false
	return WaterKit.set_sea_sun(_sea_sheet_mat, sun_dir)


## The sea shader (the water lane's file): when the shell look is a
## ShaderMaterial built from it, the detail patch's local sea sheet uses the
## SAME shader (u_local_sheet = 1, colours copied from the shell look) so the
## patch and the global shell read as one water body. A StandardMaterial
## shell look (or no shader file) falls back to the look as handed in.
const SEA_WATER_SHADER_PATH := "res://data/shaders/sea_water.gdshader"
const SEA_LOOK_UNIFORMS: Array = ["shallow_color", "deep_color", "sky_color", "foam_color",
	"sun_color", "sun_dir", "u_alpha", "u_wave_scale", "u_foam_width",
	"u_foam_pulse", "u_wave_detail", "u_wave_strength", "shoal_color", "u_shoal_mix",
	"u_wave_dir", "u_wave_amp", "u_wave_freq", "u_breaker_bands", "u_breaker_gap",
	"u_breaker_speed", "u_whitecap"]
var _sea_sheet_mat: ShaderMaterial = null
var _sea_sheet_look: Material = null

func _sea_surface_material() -> Material:
	if _sea_look is ShaderMaterial and ResourceLoader.exists(SEA_WATER_SHADER_PATH):
		if _sea_sheet_mat == null or _sea_sheet_look != _sea_look:
			var sh: Shader = load(SEA_WATER_SHADER_PATH) as Shader
			if sh != null:
				var sm := ShaderMaterial.new()
				sm.shader = sh
				sm.set_shader_parameter("u_local_sheet", 1.0)
				var src: ShaderMaterial = _sea_look
				for u in SEA_LOOK_UNIFORMS:
					var val: Variant = src.get_shader_parameter(u)
					if val != null:
						sm.set_shader_parameter(u, val)
				_sea_sheet_mat = sm
				_sea_sheet_look = _sea_look
		if _sea_sheet_mat != null:
			return _sea_sheet_mat
	if _sea_look != null:
		return _sea_look
	if _sea_look_fallback == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.12, 0.35, 0.5, 0.62)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.15
		m.metallic = 0.1
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_sea_look_fallback = m
	return _sea_look_fallback


## Normalize the provider's detail anchors into the patch grid (see
## `detail_anchors()`): axis x is the anchor's east, z its north, both in
## metres of arc from the anchor direction. Empty on sub-planet worlds.
func _setup_detail() -> void:
	_detail.clear()
	_detail_meshes.clear()
	_detail_tri_counts.clear()
	_detail_sheet_surface.clear()
	_detail_tris = 0
	_near_index = -1
	if radius < DETAIL_MIN_RADIUS:
		return
	var raw: Array = provider.detail_anchors() if provider.has_method("detail_anchors") else []
	for item in raw:
		_detail.append(_make_detail_anchor(item as Dictionary, false, 0.0))
		_detail_meshes.append(null)
		_detail_tri_counts.append(0)


## One anchor's patch grid: axis x is the anchor's east, z its north, both in
## metres of arc from the anchor direction. `exact` samples the core with the
## SectorCache bypass. `cut_pad_m` widens the base-triangle cut rectangle past
## the core (the near patch cuts to its full covered square, core + margin).
func _make_detail_anchor(d: Dictionary, exact: bool, cut_pad_m: float) -> Dictionary:
	var dir: Vector3 = (d["dir"] as Vector3).normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(dir)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(dir)
	east = east.normalized()
	var north: Vector3 = dir.cross(east).normalized()
	var cell: float = float(d["cell_m"])
	var half_x: float = float(d["core_x"])
	var zr: Vector2 = d["core_z"]
	var m: int = int(d.get("margin_cells", 2))
	var nx: int = int(round(2.0 * half_x / cell))
	var nz: int = int(round((zr.y - zr.x) / cell))
	return {
		"dir": dir, "east": east, "north": north, "cell": cell,
		"half_x": half_x, "z_lo": float(zr.x), "z_hi": float(zr.x) + float(nz) * cell,
		"margin": float(m) * cell, "m": m, "nx": nx, "nz": nz,
		"cols": nx + 1 + 2 * m, "rows": nz + 1 + 2 * m,
		"exact": exact, "cut_pad": cut_pad_m,
	}


## Refresh the automatic near-field anchor at the clipmap's snapped centre
## (called whenever `_center_dir` changes, BEFORE the jobs are queued). The
## anchor slot (and its mesh node) is stable across re-centres; only the grid
## origin moves, so the rebuild replaces the same detail mesh.
func _refresh_near_anchor() -> void:
	if radius < DETAIL_MIN_RADIUS or _center_dir == Vector3.ZERO:
		return
	var cfg: Dictionary = near_lod_config()
	var cell_m: float = float(cfg["cell_m"])
	var half_m: float = float(cfg["half_m"])
	var margin_m: float = float(cfg["margin_m"])
	var near_margin_cells: int = int(ceil(margin_m / cell_m))
	var a: Dictionary = _make_detail_anchor({
		"dir": _center_dir, "cell_m": cell_m, "core_x": half_m,
		"core_z": Vector2(-half_m, half_m),
		"margin_cells": near_margin_cells,
	}, true, margin_m)
	if _near_index < 0:
		_near_index = _detail.size()
		_detail.append(a)
		_detail_meshes.append(null)
		_detail_tri_counts.append(0)
	else:
		_detail[_near_index] = a


func detail_anchor_count() -> int:
	return _detail.size()


func detail_patch_count() -> int:
	var n: int = 0
	for mi in _detail_meshes:
		if mi != null:
			n += 1
	return n


func detail_triangle_count() -> int:
	var n: int = 0
	for t in _detail_tri_counts:
		n += int(t)
	return n


## Snap/re-centre + budgeted build tick. Returns the retired streamer-shaped dict.
func update(player_pos: Vector3) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var pdir: Vector3 = player_pos.normalized() if player_pos.length() > 0.001 else _spawn_dir()
	_last_player_dir = pdir

	var old_face: int = current_face
	current_face = FacePatches.face_for_direction(pdir)

	# Re-centre only past the hysteresis ring (L1).
	var jump_m: float = 0.0
	if _center_dir != Vector3.ZERO:
		jump_m = _center_dir.angle_to(pdir) * radius
	var recenter: bool = _center_dir == Vector3.ZERO or jump_m >= RE_CENTER_M
	var cold_built: bool = false
	if recenter:
		_center_dir = _snap_dir(pdir)
		_push_ground_frame(_center_dir)
		_refresh_near_anchor()
		if jump_m > TELEPORT_BUILD_M:
			# R5: the teleport tick only submits the cold derives; the tick
			# path installs the meshes over the next budgeted ticks.
			_start_cold_build()
			cold_built = true
		else:
			_cold_supersede()
			_queue_all()

	# T149: the waterfall ribbon follows the centre (a new fall face is
	# searched only when the centre moved past WATERFALL_KEEP_M).
	# T164: the fall search lands on ANY tick -- a teleport submits it, and the
	# ribbon installs once the pool answers, without waiting for the next recentre.
	_wf_poll()
	if recenter and terrain_on:
		_maybe_update_waterfall()
	# Rebuild the deck whenever the lattice re-centres: its reach cull
	# follows the drawn ground, so a moving player keeps planks on real
	# terrain (the deck is cheap -- one quad per road node).
	if recenter and terrain_on and not cold_built:
		_install_deck()
	var built: Array = _advance_build(BUDGET_MS)

	# The flora streams on the SAME player position, independent of the mesh.
	if _prop_layer != null and terrain_on:
		_prop_layer.update(player_pos)

	if old_face != current_face:
		face_changed.emit(old_face, current_face)
	return {"face": current_face, "loaded": built, "unloaded": [], "active": active_faces(), "ms": Time.get_ticks_msec() - t0}


## Build the centre cap + all rings synchronously (boot + probes). Returns
## the wall clock ms. This is the COLD build (~3 s); the tick path is the
## budgeted one.
func build_all() -> int:
	var t0: int = Time.get_ticks_msec()
	if _center_dir == Vector3.ZERO:
		var seed_dir: Vector3 = _last_player_dir if _last_player_dir != Vector3.ZERO else _spawn_dir()
		_center_dir = _snap_dir(seed_dir)
	_push_ground_frame(_center_dir)
	_refresh_near_anchor()
	_jobs.clear()
	# S6 (labs/prd-clipmap.md): the cap + each ring is an INDEPENDENT
	# derive, so the cold build fans them onto workers and installs the
	# meshes on the main thread. The terrain law is thread-safe (the
	# sector caches are mutex-guarded; the retired streamer already derives
	# off-thread), so this is the same derive/apply split, not a new law.
	var jobs: Array = [{"kind": "cap", "level": 0}]
	for lvl in range(N_LEVELS):
		jobs.append({"kind": "ring", "level": lvl})
	for ai in range(_detail.size()):
		jobs.append({"kind": "detail", "level": ai})
	var derived: Array = _derive_jobs(jobs)
	for i in range(jobs.size()):
		var pair: Array = derived[i]
		var water: Array = pair[1] if pair.size() > 1 else []
		var sheet: Array = pair[2] if pair.size() > 2 else []
		_install_mesh_sheet(str(jobs[i]["kind"]), int(jobs[i]["level"]), pair[0], water, sheet)
	_install_deck()
	return Time.get_ticks_msec() - t0


## -- async cold rebuild (R5) -------------------------------------------

## The cold job list in install order (the SAME list build_all derives:
## cap, rings 0..N_LEVELS-1, detail anchors).
func _cold_job_list() -> Array:
	var jobs: Array = [{"kind": "cap", "level": 0}]
	for lvl in range(N_LEVELS):
		jobs.append({"kind": "ring", "level": lvl})
	for ai in range(_detail.size()):
		jobs.append({"kind": "detail", "level": ai})
	return jobs


## A detached copy of the derive inputs. `_derive_job_arrays` and every
## helper it calls read only these plain fields + `provider` (the terrain
## law is thread-safe: the existing cold build already derives on worker
## threads) and create no scene nodes, so the snapshot is safe off-thread
## while the live clipmap re-centres.
func _cold_snapshot():
	var ctx = get_script().new()
	ctx.radius = radius
	ctx.draw_lift = draw_lift
	ctx.terrain_on = terrain_on
	ctx.provider = provider
	ctx.world_seed = world_seed
	ctx._sea = _sea
	ctx._center_dir = _center_dir
	ctx._near_index = _near_index
	ctx._detail = _detail.duplicate(true)
	return ctx


## One WorkerThreadPool task, run on the snapshot: derive job `idx` and
## store the arrays in the shared book. The main thread pulls them.
func _cold_derive(book: Dictionary, idx: int, kind: String, level: int) -> void:
	var arr: Array = _derive_job_arrays(kind, level)
	var m: Mutex = book["mutex"]
	m.lock()
	(book["results"] as Dictionary)[idx] = arr
	m.unlock()


## Start a cold rebuild for the current `_center_dir` / `_detail`: submit
## every job's pure derive to WorkerThreadPool, then `_advance_cold_build`
## installs them in order on the main thread over the following ticks.
## SUBMIT order is longest-derive-first (the detail patches, the exact
## near-field patch first) so the long pole starts at t=0 on a pool worker;
## INSTALL order stays the near-first `_cold_job_list()` (cap, rings, detail).
## Returns at once.
func _start_cold_build() -> void:
	_cold_supersede()
	_jobs.clear()
	_cold_gen += 1
	var ctx = _cold_snapshot()
	var book: Dictionary = {"mutex": Mutex.new(), "results": {}}
	var list: Array = _cold_job_list()
	var jobs: Array = []
	for i in range(list.size()):
		jobs.append({"kind": str(list[i]["kind"]), "level": int(list[i]["level"]), "task": -1, "done": false})
	var submit: Array = []
	# Detail anchors first: the near patch is the exact-sample long pole.
	if _near_index >= 0 and _near_index < _detail.size():
		submit.append(1 + N_LEVELS + _near_index)
	for ai in range(_detail.size()):
		if ai != _near_index:
			submit.append(1 + N_LEVELS + ai)
	submit.append(0)   # the cap
	for lvl in range(N_LEVELS):
		submit.append(1 + lvl)
	for i in submit:
		var kind: String = str(jobs[i]["kind"])
		var level: int = int(jobs[i]["level"])
		# High priority: a rebuilt lattice under a teleported player is the
		# most visible work on the pool, and it lets a NEW generation's jobs
		# jump ahead of a superseded generation's not-yet-started jobs.
		jobs[i]["task"] = WorkerThreadPool.add_task(
			Callable(ctx, "_cold_derive").bind(book, i, kind, level),
			true, "clipmap cold %s/%d" % [kind, level])
	_cold_ctx = ctx
	_cold_book = book
	_cold_jobs = jobs
	_cold_next_install = 0
	_cold_pending = true


## Drop the active cold rebuild (superseded by a newer teleport or a walk
## re-centre): every unfinished task moves to the stale list, its result is
## discarded, and its snapshot is released once the task has been reaped.
func _cold_supersede() -> void:
	if _cold_jobs.size() > 0:
		for job in _cold_jobs:
			var tid: int = int(job.get("task", -1))
			if tid >= 0 and not bool(job.get("done", false)):
				_cold_stale.append({"task": tid, "ctx": _cold_ctx, "book": _cold_book})
	_cold_jobs = []
	_cold_book = {}
	_cold_ctx = null
	_cold_next_install = 0
	_cold_pending = false


## Release stale tasks that have finished (never blocks on a running one).
func _cold_reap() -> void:
	if _cold_stale.is_empty():
		return
	var keep: Array = []
	for entry in _cold_stale:
		var tid: int = int(entry["task"])
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
		else:
			keep.append(entry)
	_cold_stale = keep


## Install ready cold-build jobs IN ORDER on the main thread, at most
## `budget_ms` of install work per tick (the first ready job always
## makes progress; a job whose derive is still running blocks the later ones
## so near-first order holds). T108/T109: EVERY job's install is staged
## across ticks -- `_install_step` advances the smooth-normal pass inside the
## tick budget and the mesh is built + assigned once the pass completes -- so
## a 24,576-tri detail patch (~35-57 ms) no longer lands whole in one tick,
## and a cap/ring install (5-14 ms) is split the same way. Returns the job
## names installed this tick.
func _advance_cold_build(budget_ms: float) -> Array:
	var done: Array = []
	if not _cold_pending:
		return done
	var budget: float = maxf(1.0, budget_ms)
	var deadline_us: int = Time.get_ticks_usec() + int(budget * 1000.0)
	var deadline: int = Time.get_ticks_msec() + int(budget)
	var installed_any: bool = false
	var m: Mutex = _cold_book["mutex"]
	var results: Dictionary = _cold_book["results"]
	while _cold_next_install < _cold_jobs.size():
		var job: Dictionary = _cold_jobs[_cold_next_install]
		if not bool(job["done"]):
			if not WorkerThreadPool.is_task_completed(int(job["task"])):
				break
			WorkerThreadPool.wait_for_task_completion(int(job["task"]))
			job["task"] = -1
			job["done"] = true
			m.lock()
			var pair = results.get(_cold_next_install)
			results.erase(_cold_next_install)
			m.unlock()
			if pair is Array and (pair as Array).size() >= 2:
				job["data"] = pair[0]
				job["water"] = pair[1]
				job["sheet"] = pair[2] if (pair as Array).size() > 2 else []
			else:
				job["data"] = null
		if installed_any and Time.get_ticks_usec() >= deadline_us:
			break
		var data = job.get("data")
		if data != null:
			var k: String = str(job["kind"])
			var lv: int = int(job["level"])
			# T109: cap, ring and detail installs all run staged.
			var ins = job.get("install")
			if ins == null:
				ins = _install_begin(k, lv, data, job.get("water", []))
				ins["sheet"] = job.get("sheet", [])
				job["install"] = ins
			if not _install_step(ins, deadline_us):
				break
			done.append(_installed_name(k, lv))
		_cold_next_install += 1
		installed_any = true
		if Time.get_ticks_msec() >= deadline:
			break
	if _cold_next_install >= _cold_jobs.size():
		_cold_pending = false
		_cold_jobs = []
		_cold_book = {}
		_cold_ctx = null
		_cold_next_install = 0
		_install_deck()
	return done


## The parallel-build gate: the retired streamer's mesh-lane setting
## (synmergia/world/async_mesh, default on) so the boot-wall bench can
## A/B both laws in one build; a single-core host stays serial.
func _parallel_build_ok() -> bool:
	var gate: bool = true
	if ProjectSettings.has_setting("synmergia/world/async_mesh"):
		gate = bool(ProjectSettings.get_setting("synmergia/world/async_mesh"))
	return gate and OS.get_processor_count() > 1


## Derive every job's vertex arrays, in order. Parallel when the gate
## allows (one worker per job), else serial. Pure derives only -- no
## shared clipmap state is touched off the main thread.
## The worker count for the cold build: one per core, capped at the
## job count. Oversubscribing (one thread PER job) contends the terrain
## law's coarse per-cache mutexes and LOSES wall time -- measured, a
## bounded pool is the win.
func _build_workers() -> int:
	return clampi(OS.get_processor_count(), 1, 16)


func _derive_jobs(jobs: Array) -> Array:
	var out: Array = []
	out.resize(jobs.size())
	if _parallel_build_ok() and jobs.size() > 1:
		_build_mutex.lock()
		_build_results.clear()
		_build_next = 0
		_build_jobs = jobs
		_build_mutex.unlock()
		var workers: int = mini(_build_workers(), jobs.size())
		var threads: Array = []
		for w in range(workers):
			var t := Thread.new()
			threads.append(t)
			t.start(Callable(self, "_derive_worker"), Thread.PRIORITY_LOW)
		for t in threads:
			t.wait_to_finish()
		_build_mutex.lock()
		for i in range(jobs.size()):
			out[i] = _build_results.get(i)
		_build_results.clear()
		_build_jobs = []
		_build_mutex.unlock()
		return out
	for i in range(jobs.size()):
		out[i] = _derive_job_arrays(str(jobs[i]["kind"]), int(jobs[i]["level"]))
	return out


## One pool worker: pull the next job index, derive it, store the arrays.
## The counter + result book live behind _build_mutex.
func _derive_worker() -> void:
	while true:
		_build_mutex.lock()
		var idx: int = _build_next
		_build_next += 1
		var job: Dictionary = _build_jobs[idx] if idx < _build_jobs.size() else {}
		_build_mutex.unlock()
		if job.is_empty():
			return
		var arr: Array = _derive_job_arrays(str(job["kind"]), int(job["level"]))
		_build_mutex.lock()
		_build_results[idx] = arr
		_build_mutex.unlock()


## The full geometry of ONE job (cap or ring), derived with a local
## SurfaceTool so it can run on a worker. The incremental tick path
## builds the same geometry row-by-row instead (the time budget).
func _derive_job_arrays(kind: String, level: int) -> Array:
	if kind == "detail":
		return _derive_detail_arrays(level)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var stw := SurfaceTool.new()
	stw.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == "cap":
		# THE POLAR CAP GRID: centre vertex, then CAP_ROW_FRAC rows (SEG
		# angular cells each). Row 0 is a fan to the first row; the rest are
		# quads, cut where a detail core covers them (same rule as the rings).
		var c_v: Dictionary = _vertex_of(_center_dir)
		var upper: Array = [c_v]
		for k in range(CAP_ROW_FRAC.size()):
			var upper_was_center: bool = k == 0
			var rr: float = _cap_row_radius(k)
			var lower: Array = []
			for ci in range(SEG):
				lower.append(_vertex_of(_ring_dir(TAU * float(ci) / float(SEG), rr)))
			if upper_was_center:
				for ci in range(SEG):
					var cj: int = (ci + 1) % SEG
					_emit_base_tri(st, stw, c_v, lower[ci], lower[cj])
			else:
				_emit_cap_quad(st, stw, upper, lower)
			upper = lower
	else:
		var upper: Array = _ring_row(level, 0)
		for ri in range(1, RSUB + 1):
			var lower: Array = _ring_row(level, ri)
			for ci in range(SEG):
				_emit_quad(st, upper, lower, ci)
				var cj: int = (ci + 1) % SEG
				_add_water(stw, upper[ci], lower[cj], upper[cj])
				_add_water(stw, upper[ci], lower[ci], lower[cj])
			upper = lower
	return [st.commit_to_arrays(), stw.commit_to_arrays()]


## Install a derived job's arrays as a mesh on the MAIN thread (the
## MeshInstance3D + material live in the scene tree). Shared by the
## parallel build and the incremental commit.
## Replace the radial vertex normals with area-weighted smooth surface
## normals from the emitted triangles, shared across duplicate corner
## vertices. The terrain shader lights hills with these real slope normals
## instead of radial up (flat far hills) or screen-space derivatives (which
## quantize to stipple at 20 km planet coordinates). Radial normals stay on
## the water/deck surfaces and as the outward orientation reference.
## T108: the smooth-normal pass is RESUMABLE so the detail-patch install can
## run on a tick budget. `_smooth_begin` seeds the state; `_smooth_step`
## advances it against `deadline_us` (0 = no deadline) and returns true when
## the shaped arrays are ready. `_smooth_terrain_normals` runs the SAME two
## functions to completion, so the sync and budgeted paths produce the same
## normals bit for bit (pinned by test_detail_install_budget).
const SMOOTH_KEY_CHUNK: int = 1024
const SMOOTH_TRI_CHUNK: int = 256
const SMOOTH_OUT_CHUNK: int = 1024


func _smooth_begin(arrays: Array) -> Dictionary:
	var st: Dictionary = {"arrays": arrays, "phase": "done", "shaped": arrays}
	if arrays == null or arrays.size() <= Mesh.ARRAY_NORMAL:
		return st
	var verts = arrays[Mesh.ARRAY_VERTEX]
	var nrm = arrays[Mesh.ARRAY_NORMAL]
	if verts == null or nrm == null or verts.is_empty() or verts.size() != nrm.size():
		return st
	var n: int = verts.size()
	var keys: Array = []
	keys.resize(n)
	st["verts"] = verts
	st["nrm"] = nrm
	st["n"] = n
	st["keys"] = keys
	st["acc"] = {}
	st["i"] = 0
	st["t"] = 0
	st["phase"] = "keys"
	return st


func _smooth_step(st: Dictionary, deadline_us: int = 0) -> bool:
	var phase: String = str(st.get("phase", "done"))
	if phase == "done":
		return true
	var n: int = int(st["n"])
	var verts = st["verts"]
	var keys: Array = st["keys"]
	if phase == "keys":
		var i: int = int(st["i"])
		while i < n:
			var p: Vector3 = verts[i]
			keys[i] = Vector3i(roundi(p.x * 100.0), roundi(p.y * 100.0), roundi(p.z * 100.0))
			i += 1
			if (i % SMOOTH_KEY_CHUNK) == 0 and deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				st["i"] = i
				return false
		st["i"] = 0
		st["t"] = 0
		st["phase"] = "tris"
		phase = "tris"
	if phase == "tris":
		var acc: Dictionary = st["acc"]
		var t: int = int(st["t"])
		var ntri: int = n / 3
		while t < ntri:
			var i0: int = t * 3
			var fn: Vector3 = ((verts[i0 + 1] as Vector3) - (verts[i0] as Vector3)).cross((verts[i0 + 2] as Vector3) - (verts[i0] as Vector3))
			if fn.length_squared() > 1.0e-12:
				for j in range(3):
					var k = keys[i0 + j]
					if acc.has(k):
						acc[k] = (acc[k] as Vector3) + fn
					else:
						acc[k] = fn
			t += 1
			if (t % SMOOTH_TRI_CHUNK) == 0 and deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				st["t"] = t
				return false
		var out0 := PackedVector3Array()
		out0.resize(n)
		st["out"] = out0
		st["i"] = 0
		st["phase"] = "out"
		phase = "out"
	if phase == "out":
		var acc2: Dictionary = st["acc"]
		var out: PackedVector3Array = st["out"]
		var nrm = st["nrm"]
		var i2: int = int(st["i"])
		while i2 < n:
			var sn: Vector3 = acc2.get(keys[i2], Vector3.ZERO)
			if sn.length_squared() <= 1.0e-14:
				out[i2] = nrm[i2]
			else:
				sn = sn.normalized()
				if sn.dot(nrm[i2]) < 0.0:
					sn = -sn
				out[i2] = sn
			i2 += 1
			if (i2 % SMOOTH_OUT_CHUNK) == 0 and deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				st["out"] = out
				st["i"] = i2
				return false
		st["out"] = out
		var shaped: Array = (st["arrays"] as Array).duplicate()
		shaped[Mesh.ARRAY_NORMAL] = out
		st["shaped"] = shaped
		st["phase"] = "done"
		return true
	return true


func _smooth_terrain_normals(arrays: Array) -> Array:
	var st: Dictionary = _smooth_begin(arrays)
	_smooth_step(st, 0)
	return st.get("shaped", arrays)


## The `loaded` name for a job kind (T109): "cap", "detail" or the ring level.
func _installed_name(kind: String, level: int) -> Variant:
	if kind == "cap":
		return "cap"
	if kind == "detail":
		return "detail"
	return level


## Begin a BUDGETED mesh install (T108/T109): `_install_step` advances the
## smooth normals against a deadline and then builds + assigns the mesh. The
## detail patch (24,576 tris) is ~90 % smooth-normal work, so staging it keeps
## the cold-rebuild and re-centre detail install ticks inside the frame
## budget; cap and ring installs use the same stage (T109).
## `_install_mesh` is the synchronous wrapper: both paths call `_apply_mesh`,
## so the installed mesh is identical.
func _install_begin(kind: String, level: int, arrays: Array, water_arrays: Array = [], sheet_arrays: Array = []) -> Dictionary:
	return {"kind": kind, "level": level, "arrays": arrays, "water": water_arrays, "sheet": sheet_arrays,
		"smooth": _smooth_begin(arrays), "done": false}


func _install_step(st: Dictionary, deadline_us: int = 0) -> bool:
	if bool(st.get("done", false)):
		return true
	var sm: Dictionary = st["smooth"]
	if not _smooth_step(sm, deadline_us):
		return false
	st["done"] = true
	_apply_mesh(str(st["kind"]), int(st["level"]), sm.get("shaped", st["arrays"]), st.get("water", []), st.get("sheet", []))
	return true


## T149: find the steepest fall face around the centre (TerrainGen's pure
## cliff_fall_site law) and rebuild the ribbon mesh when the centre moved far
## enough. A centre with no fall face drops the ribbon (no stale node).
## T164: the fall search costs ~330 ms (a 33x33 exact-sample sweep plus a
## refine walk), which a teleport tick cannot afford -- the same tick already
## submits the cold rebuild, so the tick measured 400-494 ms against R5's
## 250 ms bound while the mesh path stayed at p50 2.7 ms. A memo hit still
## installs here (free); a miss goes to a worker and `_wf_poll` installs the
## ribbon on a later tick. The ribbon is decoration: it may lag a teleport by
## a frame or two, and nothing else in the tick reads it.
func _maybe_update_waterfall() -> void:
	if _center_dir == Vector3.ZERO or provider == null:
		return
	if _waterfall_dir != Vector3.ZERO and _waterfall_dir.angle_to(_center_dir) * radius < WATERFALL_KEEP_M:
		return
	_waterfall_dir = _center_dir
	var look: Dictionary = TerrainGen.cliff_fall_site_lookup(_center_dir, world_seed, WATERFALL_SEARCH_M)
	if not bool(look.get("known", false)):
		_wf_submit(_center_dir)
		return
	_install_waterfall(_center_dir, look.get("site", {}), [])


## Submit the fall search for `dir` on the pool. One task in flight: a newer
## centre supersedes the old task (its result is reaped and dropped).
func _wf_submit(dir: Vector3) -> void:
	_wf_reap()
	if _wf_task >= 0:
		_wf_stale.append({"task": _wf_task, "ctx": _wf_ctx, "book": _wf_book})
		_wf_task = -1
	var ctx = get_script().new()
	ctx.radius = radius
	ctx.world_seed = world_seed
	var book: Dictionary = {"mutex": Mutex.new(), "site": {}, "arrays": [], "done": false}
	_wf_ctx = ctx
	_wf_book = book
	_wf_dir = dir
	_wf_task = WorkerThreadPool.add_task(Callable(ctx, "_wf_derive").bind(book, dir), false, "clipmap waterfall")


## The pool half: search the fall site and build the ribbon arrays. Runs on a
## detached snapshot and writes only into `book`.
func _wf_derive(book: Dictionary, dir: Vector3) -> void:
	var site: Dictionary = TerrainGen.cliff_fall_site_uncached(dir, world_seed, WATERFALL_SEARCH_M)
	var arr: Array = []
	if not site.is_empty():
		arr = TerrainGen.waterfall_ribbon_arrays(site, radius)
	var m: Mutex = book["mutex"]
	m.lock()
	book["site"] = site
	book["arrays"] = arr
	book["done"] = true
	m.unlock()


## Install a finished fall search on the main thread (and memoize it there).
func _wf_poll() -> void:
	_wf_reap()
	if _wf_task < 0 or not WorkerThreadPool.is_task_completed(_wf_task):
		return
	WorkerThreadPool.wait_for_task_completion(_wf_task)
	var site: Dictionary = _wf_book.get("site", {})
	var arr: Array = _wf_book.get("arrays", [])
	var dir: Vector3 = _wf_dir
	_wf_task = -1
	_wf_book = {}
	_wf_ctx = null
	if dir != _center_dir:
		return
	_install_waterfall(dir, site, arr)


## Release finished superseded tasks (never blocks on a running one).
func _wf_reap() -> void:
	if _wf_stale.is_empty():
		return
	var keep: Array = []
	for entry in _wf_stale:
		var tid: int = int(entry["task"])
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
		else:
			keep.append(entry)
	_wf_stale = keep


## Build the ribbon mesh for `site` (arrays precomputed on a worker when the
## derive went to the pool) and hand the site to the main-thread memo.
func _install_waterfall(dir: Vector3, site: Dictionary, prebuilt: Array) -> void:
	if site.is_empty():
		if _waterfall_node != null and is_instance_valid(_waterfall_node):
			_waterfall_node.queue_free()
		_waterfall_node = null
		_waterfall_site = {}
		return
	var arr: Array = prebuilt if prebuilt != null and prebuilt.size() >= 4 else TerrainGen.waterfall_ribbon_arrays(site, radius)
	if arr.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = arr[0]
	arrays[Mesh.ARRAY_TEX_UV] = arr[1]
	arrays[Mesh.ARRAY_NORMAL] = arr[2]
	arrays[Mesh.ARRAY_INDEX] = arr[3]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _waterfall_mat == null:
		_waterfall_mat = ShaderMaterial.new()
		_waterfall_mat.shader = WATERFALL_SHADER
	if _waterfall_node == null or not is_instance_valid(_waterfall_node):
		_waterfall_node = MeshInstance3D.new()
		_waterfall_node.name = "WaterfallRibbon"
		_waterfall_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_root.add_child(_waterfall_node)
	_waterfall_node.mesh = mesh
	_waterfall_node.material_override = _waterfall_mat
	_waterfall_site = site
	TerrainGen.remember_fall_site(dir, world_seed, WATERFALL_SEARCH_M, site)


## T149: read the current waterfall ribbon state (probes / tests).
func waterfall_info() -> Dictionary:
	return {"site": _waterfall_site, "has_node": _waterfall_node != null and is_instance_valid(_waterfall_node),
		"tris": int(_waterfall_site.get("points", []).size() - 1) * 2 if not _waterfall_site.is_empty() else 0,
		"dir": _waterfall_dir}


func _install_mesh(kind: String, level: int, arrays: Array, water_arrays: Array = []) -> void:
	var ga: Array = _smooth_terrain_normals(arrays)
	_apply_mesh(kind, level, ga, water_arrays)


## T146: the synchronous install WITH the detail patch's standing-water sheet
## (the 4-argument `_install_mesh` stays the pinned entry point above).
func _install_mesh_sheet(kind: String, level: int, arrays: Array, water_arrays: Array, sheet_arrays: Array) -> void:
	var ga: Array = _smooth_terrain_normals(arrays)
	_apply_mesh(kind, level, ga, water_arrays, sheet_arrays)


## Build the ArrayMesh from the smoothed arrays and assign it to the clipmap's
## node. Shared by the synchronous `_install_mesh` and the budgeted
## `_install_step` (T108).
func _apply_mesh(kind: String, level: int, arrays: Array, water_arrays: Array = [], sheet_arrays: Array = []) -> void:
	var ga: Array = arrays
	var mesh := ArrayMesh.new()
	# THE CUSTOM CHANNEL (CUSTOM0 = biome tint + wetness): SurfaceTool
	# commit_to_arrays() hands the floats back as a plain Array, while
	# add_surface_from_arrays() wants PackedFloat32Array plus the format
	# flag (ARRAY_CUSTOM_RGBA_FLOAT in the CUSTOM0 slot). Convert once here
	# so every derive path (parallel, incremental, serial) shares it.
	# R39: a ring wholly under the sea emits no land triangles (the round 38
	# shoreline split drops the sea side), so its ground array is empty. Do not
	# add an empty surface: the engine logs an error for a mesh surface with
	# no vertex array, and the node simply draws nothing.
	var has_ground: bool = ga.size() > Mesh.ARRAY_VERTEX and ga[Mesh.ARRAY_VERTEX] != null \
		and not (ga[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty()
	var flags: int = 0
	if has_ground:
		if ga.size() > Mesh.ARRAY_CUSTOM0 and ga[Mesh.ARRAY_CUSTOM0] != null:
			if not (ga[Mesh.ARRAY_CUSTOM0] is PackedFloat32Array):
				ga = ga.duplicate()
				var fl: Array = ga[Mesh.ARRAY_CUSTOM0]
				var pf := PackedFloat32Array()
				pf.resize(fl.size())
				for fi in range(fl.size()):
					pf[fi] = float(fl[fi])
				ga[Mesh.ARRAY_CUSTOM0] = pf
			flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ga, [], {}, flags)
	# Standing water rides a SECOND surface (the retired streamer's surface 2), drawn
	# only where the tile is fully wet, so the mesh is empty on dry rings.
	var has_water: bool = false
	if water_arrays != null and water_arrays.size() > Mesh.ARRAY_VERTEX:
		var wv = water_arrays[Mesh.ARRAY_VERTEX]
		has_water = wv != null and wv.size() > 0
	var water_idx: int = mesh.get_surface_count() if has_water else -1
	if has_water:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, water_arrays)
	# T146: the near detail patch also draws the STANDING-WATER sheet (ponds,
	# lake shallows) as one more surface, on still_water.gdshader -- the base
	# rings are cut away under the near patch, so before this the sheet
	# vanished around the player and only the bare bed showed.
	var has_sheet: bool = false
	if kind == "detail" and sheet_arrays != null and sheet_arrays.size() > Mesh.ARRAY_VERTEX:
		var sv = sheet_arrays[Mesh.ARRAY_VERTEX]
		has_sheet = sv != null and sv.size() > 0
	var sheet_idx: int = mesh.get_surface_count() if has_sheet else -1
	if has_sheet:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sheet_arrays)
	if kind == "detail":
		var dmi: MeshInstance3D = _detail_meshes[level]
		if dmi == null:
			dmi = MeshInstance3D.new()
			dmi.name = "ClipmapDetail%d" % level
			_root.add_child(dmi)
			_detail_meshes[level] = dmi
		dmi.mesh = mesh
		if has_ground:
			dmi.set_surface_override_material(0, _skin_material())
		if has_water:
			dmi.set_surface_override_material(water_idx, _sea_surface_material())
		_detail_sheet_surface[level] = sheet_idx
		if has_sheet:
			dmi.set_surface_override_material(sheet_idx, _water_material())
		var dv = arrays[Mesh.ARRAY_VERTEX] if arrays.size() > Mesh.ARRAY_VERTEX else null
		var dtris: int = int(dv.size()) / 3 if dv != null else 0
		if level >= 0 and level < _detail_tri_counts.size():
			_detail_tri_counts[level] = dtris
		var sum_tris: int = 0
		for t in _detail_tri_counts:
			sum_tris += int(t)
		_detail_tris = sum_tris
		return
	if kind == "cap":
		if _cap_mesh == null:
			_cap_mesh = MeshInstance3D.new()
			_cap_mesh.name = "ClipmapCap"
			_root.add_child(_cap_mesh)
		_cap_mesh.mesh = mesh
		if has_ground:
			_cap_mesh.set_surface_override_material(0, _skin_material())
		if has_water:
			_cap_mesh.set_surface_override_material(water_idx, _water_material())
		return
	var mi: MeshInstance3D = _ring_meshes[level]
	if mi == null:
		mi = MeshInstance3D.new()
		mi.name = "ClipmapRing%d" % level
		_root.add_child(mi)
		_ring_meshes[level] = mi
	mi.mesh = mesh
	if has_ground:
		mi.set_surface_override_material(0, _skin_material())
	if has_water:
		mi.set_surface_override_material(water_idx, _water_material())
	# r38: the counted tris are the emitted ground verts (the shoreline split
	# adds tris near coasts and the sea-side cut drops their underwater part).
	# r39: an all-sea ring draws nothing, so its count is 0, not the old formula.
	var gv_count = ga[Mesh.ARRAY_VERTEX] if ga.size() > Mesh.ARRAY_VERTEX else null
	_ring_tris[level] = int((gv_count as PackedVector3Array).size()) / 3 if gv_count != null else 0
	_ring_built[level] = true
	patch_loaded.emit(level)


## -- public reads (the drawn terrain's seams) --------------------------

## The WALK LAW: unchanged (law + small-rock caps). Physics + props ride
## this, never the mesh.
func walk_surface_h(dir: Vector3) -> float:
	return provider.walk_height(dir.normalized()) if terrain_on else 0.0


func terrain_h(dir: Vector3) -> float:
	return provider.ground_height(dir.normalized()) if terrain_on else 0.0


func is_loaded(_face: int) -> bool:
	return _ring_built.size() > 0 and _ring_built[0]


func active_faces() -> Array:
	return [current_face] if current_face >= 0 else []


func patch_count() -> int:
	var n: int = 0
	for b in _ring_built:
		if b:
			n += 1
	return n


func triangle_count() -> int:
	var total: int = 0
	for t in _ring_tris:
		total += int(t)
	return total


func visible_patch_count() -> int:
	return patch_count()


func pending_jobs() -> int:
	return mesh_pending()


## Drain-wait seam: probes/tests wait for the async build queue to empty
## by polling this (the clipmap builds incrementally through _jobs, or
## installs an async cold rebuild's jobs on WorkerThreadPool derives).
func mesh_pending() -> int:
	if _cold_pending:
		return (_cold_jobs.size() - _cold_next_install) + _jobs.size()
	return _jobs.size()


func prop_pending() -> int:
	if _prop_layer == null:
		return 0
	return _prop_layer.pending_build()


## The built flora node count (probe/census surface).
func prop_count() -> int:
	if _prop_layer == null:
		return 0
	return _prop_layer.built_count()


## The standing-water surface triangle count across the cap + rings (the
## retired streamer's `_patch_water_tris` analogue). Reads the committed meshes.
func water_triangle_count() -> int:
	var n: int = 0
	for mi in _all_ground_meshes():
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 1:
			n += int(mi.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX].size()) / 3
	return n


## The raised road-deck quad count (0 when the world has no road).
func deck_quad_count() -> int:
	if _deck_mesh == null or not is_instance_valid(_deck_mesh) or _deck_mesh.mesh == null:
		return 0
	return int(_deck_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()) / 6


## Every ground mesh the clipmap owns (cap + live rings + detail patches).
func _all_ground_meshes() -> Array:
	var out: Array = []
	if _cap_mesh != null:
		out.append(_cap_mesh)
	for mi in _ring_meshes:
		if mi != null:
			out.append(mi)
	for mi in _detail_meshes:
		if mi != null:
			out.append(mi)
	return out


## Async build-lane census (probe/bench surface).
func lane_stats() -> Dictionary:
	return {"pending": mesh_pending(), "lanes": 0}


## The drawn ground meshes (cap + live rings) and the flora layer -- the
## public seam receipts read instead of the retired streamer's internals.
func ground_meshes() -> Array:
	return _all_ground_meshes()


func prop_layer():
	return _prop_layer


## Predictive prefetch passthrough: the world arms it once the local
## player's identity is known, so the flora layer warms the chunk the
## player is heading into (the canonical read side).
func enable_prop_prefetch(viewer_id: String) -> void:
	if _prop_layer != null:
		_prop_layer.enable_prefetch(viewer_id)


func prop_prefetch_current_chunk() -> int:
	if _prop_layer == null:
		return -1
	return _prop_layer.current_chunk_key()


func async_shutdown() -> void:
	_jobs.clear()
	# R5: no WorkerThreadPool task may outlive the clipmap. The workers derive
	# on detached snapshots (never on `self`), so waiting here is bookkeeping
	# hygiene: every in-flight task completes and its pool slot is released.
	_cold_pending = false
	for job in _cold_jobs:
		var tid: int = int(job.get("task", -1))
		if tid >= 0 and not bool(job.get("done", false)):
			WorkerThreadPool.wait_for_task_completion(tid)
	_cold_jobs = []
	_cold_book = {}
	_cold_ctx = null
	_cold_next_install = 0
	for entry in _cold_stale:
		WorkerThreadPool.wait_for_task_completion(int(entry["task"]))
	_cold_stale = []
	# T164: the fall search is the second pool task this node owns.
	if _wf_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_wf_task)
		_wf_task = -1
	for entry in _wf_stale:
		WorkerThreadPool.wait_for_task_completion(int(entry["task"]))
	_wf_stale = []
	_wf_book = {}
	_wf_ctx = null
	_cold_gen += 1
	# The prop layer owns its own worker tasks (R5): release them too.
	if _prop_layer != null and _prop_layer.has_method("shutdown"):
		_prop_layer.shutdown()
	if _deck_mesh != null and is_instance_valid(_deck_mesh):
		_deck_mesh.queue_free()
	_deck_mesh = null


func lod_levels() -> Dictionary:
	var d: Dictionary = {}
	for lvl in range(N_LEVELS):
		d[lvl] = _ring_tris[lvl]
	return d


## -- internals ---------------------------------------------------------

func _skin_material() -> ShaderMaterial:
	if _skin_mat != null:
		return _skin_mat
	_skin_mat = ShaderMaterial.new()
	_skin_mat.shader = _skin_shader
	_skin_uniforms = {}
	# THE TEXTURE BINDING: the shader samples the ground tiles and NOTHING
	# ever bound them, so every terrain vertex fell back to the unbound-
	# sampler white -- the ground read as a pale sheet with the shape of a
	# landscape. The tiles ship in data/textures/terrain/.
	#
	# WEBGL2 / GLES3 TEXTURE-UNIT LAW: the Compatibility renderer reserves
	# 9 of WebGL2's 16 texture units for the scene (shadow atlas, lightmap,
	# reflection probes, screen/depth), leaving SEVEN custom units. The old
	# 15-sampler layout (7 albedo + 7 normals + detail) failed to link on
	# the web client and the ground drew as a flat white fallback. The shader
	# now takes one albedo Texture2DArray (7 layers) and one normal
	# Texture2DArray (7 layers) plus the shared detail normal: 3 units.
	# Layer order must match the L_* constants in terrain_splat.gdshader.
	var layer_slots: Array = ["grass", "dirt", "rock", "sand", "litter", "scree", "snow"]
	if _shader_has_uniform("tex_layers"):
		_bind_skin_array("tex_layers", layer_slots, false)
		if _shader_has_uniform("tex_layers_n"):
			_bind_skin_array("tex_layers_n", layer_slots, true)
	else:
		# Legacy per-slot shaders (a custom skin shader that still declares
		# tex_<slot>): bind each tile directly.
		for slot in layer_slots:
			_bind_skin_texture("tex_%s" % slot, "res://data/textures/terrain/%s.png" % slot)
		for slot in layer_slots:
			for cand in ["tex_%s_n" % slot, "tex_%s_normal" % slot, "n_%s" % slot]:
				if _shader_has_uniform(cand):
					_bind_skin_texture(cand, "res://data/textures/terrain/%s%s.png" % [slot, "_n"])
					break
	# THE DETAIL NORMAL: the near-field relief tile (pebbles, grit, strata
	# ripples) sampled on the ground plane. Same runtime mip-chain rule as
	# the skins; a missing tile keeps the slot unbound (the shader's
	# u_detail_normal stays 0 on LOW, so nothing reads it).
	_bind_skin_texture("tex_detail_n", "res://data/textures/terrain/detail_n.png")
	# THE DETAIL RELIEF strength rides the quality tier: the ground's surface
	# bump costs two derivatives per fragment, so LOW turns it off and the
	# higher tiers buy real light response on every pebble and tuft.
	var tier: String = QualityTierRef.id()
	var bump: float = 0.0
	var grain: float = 0.08
	var detail_normal: float = 0.0
	if tier == QualityTierRef.HIGH:
		bump = 0.60
		grain = 0.20
		detail_normal = 0.60
	elif tier == QualityTierRef.MEDIUM:
		bump = 0.36
		grain = 0.16
		detail_normal = 0.35
	_skin_mat.set_shader_parameter("u_detail_bump", bump)
	# The detail normal rides the same tier: one extra texture fetch in the
	# near field only (faded out with distance), so LOW pays nothing.
	_skin_mat.set_shader_parameter("u_detail_normal", detail_normal)
	# The near-field grain rides the same tier: three noise lookups, so LOW
	# keeps only a hint of it and the far ring never pays at all (faded).
	_skin_mat.set_shader_parameter("u_grain", grain)
	# THE GROUND PLANE (round 61): the shader's top projection used pos.xz,
	# and the boot seat is the planet's +X axis, so one UV axis was constant
	# across the whole near field -- the skins smeared into radial striations
	# and dashed seams. Bind the CLIPMAP CENTRE's own tangent frame (spawn
	# fallback at boot); every re-centre re-pushes it, so a player who walks
	# or teleports far from spawn still sees a square, unstretched ground
	# plane instead of a projection pinned to the old seat.
	# THE PLANET CENTRE: the shader reads planet-relative positions for its
	# radial up and ground frame after any floating-origin shift.
	_skin_mat.set_shader_parameter("u_planet_center", _planet_center)
	# MID/FAR DETAIL UNIFORMS ride the tier too (the crag strata block is
	# gated off on LOW; HIGH pays full strength). The 26 m dry/lush patch
	# field is sampled on EVERY tier because the meadow hue lean reads it,
	# so LOW keeps its tone drift at no extra sample: the web canvas is
	# phone-sized, so the web client runs LOW, and live noon frames there
	# read as one flat bright-green lawn while u_patch_tone was 0. The
	# meadow dry/lush lean is strongest on LOW, where no relief or layer
	# normals carry the break, and gentler on the higher tiers.
	var patch_tone: float = 0.10
	var crag_strata: float = 0.0
	var meadow_lush: float = 0.40
	if tier == QualityTierRef.HIGH:
		patch_tone = 0.16
		crag_strata = 0.6
		meadow_lush = 0.24
	elif tier == QualityTierRef.MEDIUM:
		patch_tone = 0.12
		crag_strata = 0.4
		meadow_lush = 0.32
	_skin_mat.set_shader_parameter("u_patch_tone", patch_tone)
	_skin_mat.set_shader_parameter("u_crag_strata", crag_strata)
	_skin_mat.set_shader_parameter("u_meadow_lush", meadow_lush)
	# THE AAA SKIN UNIFORMS (labs/prd-terrain-aaa.md 3.4): layer normal maps
	# and the biome tint mix ride the tier too (HIGH spends the extra normal
	# fetches; MEDIUM keeps the albedo layers and the shared detail normal).
	var layer_normals: float = 0.0
	var biome_tint: float = 0.6
	if tier == QualityTierRef.HIGH:
		layer_normals = 1.0
		biome_tint = 0.85
	elif tier == QualityTierRef.MEDIUM:
		biome_tint = 0.75
	_skin_mat.set_shader_parameter("u_layer_normals", layer_normals)
	_skin_mat.set_shader_parameter("u_biome_tint", biome_tint)
	_bind_worn_trails()
	_bind_atmosphere()
	_bind_shore()
	_bind_meadow_far()
	_push_ground_frame(_center_dir if _center_dir != Vector3.ZERO else _spawn_dir())
	return _skin_mat


## NIGHT EARTH FLOOR (T078): the trail shader's unlit fill at FULL night, in
## linear RGB. Measured live at pinned night (sky phase 0.56): the trail core
## read (44,30,15) against (48,87,79) grass. GlobeWorld scales it by the sky
## clock each frame through set_trail_fill (0 by day, 1 at deep night).
const TRAIL_FILL_NIGHT := Vector3(0.250, 0.180, 0.100)


## Feed the trail night floor a 0..1 night weight: 0 through the day (the noon
## earth stays the same dark umber), 1 at deep night so the ribbon never
## crushes to black under the dim night ambient.
func set_trail_fill(k: float) -> void:
	if _skin_mat == null or not _shader_has_uniform("u_trail_fill"):
		return
	_skin_mat.set_shader_parameter("u_trail_fill", TRAIL_FILL_NIGHT * clampf(k, 0.0, 1.0))


## WORN TRAILS (top-10 win 3): bind the terrain law's footpath segments to the
## skin shader. The shader paints a narrow packed-earth ribbon along each chord
## (planet-relative direction vs the segment, metres via the planet radius);
## the arrays stay fixed-size at TerrainGen.WORN_TRAIL_SEG_MAX and the count
## gates the loop, plus a guard distance from the spawn hub so ground far from
## the plaza pays one compare and skips the loop. Bound once per material.
func _bind_worn_trails() -> void:
	if _skin_mat == null or not _shader_has_uniform("u_trail_count"):
		return
	var seed_b: PackedByteArray = world_seed if world_seed != null and world_seed.size() > 0 else TerrainGen.world_seed_bytes()
	var segs: Array = TerrainGen.worn_trail_segments(seed_b)
	var max_n: int = TerrainGen.WORN_TRAIL_SEG_MAX
	var a_arr := PackedVector3Array()
	var b_arr := PackedVector3Array()
	var h_arr := PackedFloat32Array()
	a_arr.resize(max_n)
	b_arr.resize(max_n)
	h_arr.resize(max_n)
	var n: int = mini(segs.size(), max_n)
	var hub: Vector3 = TerrainGen.SPAWN_CENTER.normalized()
	var reach_m: float = 0.0
	for i in range(n):
		var seg: Dictionary = segs[i]
		var a: Vector3 = seg["a"]
		var b: Vector3 = seg["b"]
		a_arr[i] = a
		b_arr[i] = b
		h_arr[i] = float(seg["half_m"])
		reach_m = maxf(reach_m, maxf(hub.angle_to(a), hub.angle_to(b)) * radius + float(seg["half_m"]) * 2.0)
	_skin_mat.set_shader_parameter("u_trail_a", a_arr)
	_skin_mat.set_shader_parameter("u_trail_b", b_arr)
	_skin_mat.set_shader_parameter("u_trail_half", h_arr)
	_skin_mat.set_shader_parameter("u_trail_count", n)
	_skin_mat.set_shader_parameter("u_trail_origin", hub)
	_skin_mat.set_shader_parameter("u_trail_reach_m", reach_m + 24.0)
	_skin_mat.set_shader_parameter("u_planet_radius", radius)
	# Start with the night floor off; GlobeWorld._push_trail_fill lifts it as
	# the sky clock turns to night.
	set_trail_fill(0.0)


## AERIAL PERSPECTIVE, CLOUD SHADOWS AND BIOME EDGE BLENDING (top-10 wins 4
## and 5): the far ring already rides the world's exponential fog; the skin
## shader adds a pale horizon airlight on distant ridges and drifting soft
## cloud-shadow patches on the mid-ground (both noise-only, no sampler units),
## and warps mixed layer weights over a ~30 m field so biome seams read as an
## organic 20-40 m blend instead of a ruled band. Ride the quality tier: LOW
## keeps the haze and the edge blend, skips the two cloud octaves.
## `u_haze_color` is tuned to the sky dome's day horizon (SkyLaw DAY_BG lifted
## toward DAY_HAZE), linear-space, because it is mixed into albedo pre-light.
const HAZE_COLOR: Vector3 = Vector3(0.46, 0.56, 0.69)
const CLOUD_TINT: Vector3 = Vector3(0.62, 0.68, 0.78)
const HAZE_START_M: float = 160.0
const HAZE_FULL_M: float = 1800.0
const CLOUD_SCALE: float = 0.0052
const CLOUD_SPEED: float = 0.011
const CLOUD_WIND: Vector2 = Vector2(0.86, 0.50)
const BIOME_EDGE_M: float = 30.0

func _bind_atmosphere() -> void:
	if _skin_mat == null:
		return
	var tier: String = QualityTierRef.id()
	var haze: float = 0.34
	var cloud: float = 0.0
	var edge: float = 0.32
	if tier == QualityTierRef.HIGH:
		haze = 0.62
		cloud = 0.45
		edge = 0.55
	elif tier == QualityTierRef.MEDIUM:
		haze = 0.48
		cloud = 0.30
		edge = 0.45
	if _shader_has_uniform("u_haze"):
		_skin_mat.set_shader_parameter("u_haze", haze)
		_skin_mat.set_shader_parameter("u_haze_color", HAZE_COLOR)
		_skin_mat.set_shader_parameter("u_haze_start_m", HAZE_START_M)
		_skin_mat.set_shader_parameter("u_haze_full_m", HAZE_FULL_M)
	if _shader_has_uniform("u_cloud_shadow"):
		_skin_mat.set_shader_parameter("u_cloud_shadow", cloud)
		_skin_mat.set_shader_parameter("u_cloud_scale", CLOUD_SCALE)
		_skin_mat.set_shader_parameter("u_cloud_speed", CLOUD_SPEED)
		_skin_mat.set_shader_parameter("u_cloud_wind", CLOUD_WIND)
		_skin_mat.set_shader_parameter("u_cloud_tint", CLOUD_TINT)
	if _shader_has_uniform("u_biome_edge"):
		_skin_mat.set_shader_parameter("u_biome_edge", edge)
		_skin_mat.set_shader_parameter("u_biome_edge_m", BIOME_EDGE_M)


## SHORE AND WATER EDGE (top-10 win 8): bind the sea line and the shore band
## widths to the skin shader. `u_sea_radius` is the SEA SURFACE's radial
## distance from the planet centre in the same vertex space the trail chords
## use: radius + draw_lift + provider sea level (metres above the radius). A
## world with no sea (`_sea <= -900`, the provider's -1e9) binds -1.0, which
## switches the whole shore block (wet sand, foam, shallow tint, puddles) off.
## Puddles only exist where there is a sea and a water cycle, so they ride the
## same gate and the quality tier (LOW skips the three noise lookups).
func _bind_shore() -> void:
	if _skin_mat == null or not _shader_has_uniform("u_sea_radius"):
		return
	var has_sea: bool = _sea > -900.0
	var sea_r: float = radius + draw_lift + _sea if has_sea else -1.0
	_skin_mat.set_shader_parameter("u_sea_radius", sea_r)
	_skin_mat.set_shader_parameter("u_shore_mix", 1.0)
	_skin_mat.set_shader_parameter("u_shore_wet_m", 1.8)
	_skin_mat.set_shader_parameter("u_shore_foam_m", 0.45)
	_skin_mat.set_shader_parameter("u_wet_sand_tint", Vector3(0.58, 0.55, 0.50))
	_skin_mat.set_shader_parameter("u_shore_tint", Vector3(0.10, 0.26, 0.26))
	_skin_mat.set_shader_parameter("u_foam_color", Vector3(0.80, 0.86, 0.88))
	if _shader_has_uniform("u_puddle"):
		var tier: String = QualityTierRef.id()
		var puddle: float = 0.0
		if has_sea:
			if tier == QualityTierRef.HIGH:
				puddle = 0.55
			elif tier == QualityTierRef.MEDIUM:
				puddle = 0.40
		_skin_mat.set_shader_parameter("u_puddle", puddle)
		_skin_mat.set_shader_parameter("u_puddle_tint", Vector3(0.30, 0.40, 0.48))


## DISTANT MEADOW BLEND (T144): the terrain splat shader turns grass-splat
## ground past the grass stop radius into meadow canopy colour (lush green /
## olive / straw gold by the same wetness-tint dryness law the grass carpet
## uses), so the carpet does not end on a bare scanned-tile boundary and the
## far field costs no instances. The band rides the tier's own stop radius
## (GrassCarpet.tier_profile): blended from 0.85x to 1.6x the radius. The
## shader measures camera distance in view space, so the band follows the
## camera every frame with no per-frame rebind.
const MEADOW_FAR_STRENGTH: float = 0.86
const MEADOW_FAR_START_K: float = 0.85
const MEADOW_FAR_END_K: float = 1.60

func _bind_meadow_far() -> void:
	if _skin_mat == null or not _shader_has_uniform("u_meadow_far"):
		return
	var r: float = float(GrassCarpet.tier_profile()["radius_m"])
	_skin_mat.set_shader_parameter("u_meadow_far", MEADOW_FAR_STRENGTH)
	_skin_mat.set_shader_parameter("u_meadow_far_start", r * MEADOW_FAR_START_K)
	_skin_mat.set_shader_parameter("u_meadow_far_end", r * MEADOW_FAR_END_K)


## Bind the terrain shader's ground tangent frame to the clipmap's current
## centre (spawn fallback before the first centre snap). Without the per-
## recentre push the plane stays at the spawn seat, so ground far away is
## projected nearly edge-on and stretches into aliased stripes.
func _push_ground_frame(up_in: Vector3) -> void:
	if _skin_mat == null:
		return
	var up: Vector3 = up_in.normalized() if up_in.length() > 0.001 else _spawn_dir()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	_skin_mat.set_shader_parameter("u_frame_east", east)
	_skin_mat.set_shader_parameter("u_frame_north", north)


## The names of the uniforms the installed skin shader declares (cached):
## texture binding follows the shader, so a renamed slot never goes silent.
var _skin_uniforms: Dictionary = {}

func _shader_has_uniform(uname: String) -> bool:
	if _skin_uniforms.is_empty() and _skin_mat != null and _skin_mat.shader != null:
		for u in _skin_mat.shader.get_shader_uniform_list():
			_skin_uniforms[str(u["name"])] = true
	return _skin_uniforms.has(uname)


## Bind all seven ground layers as one Texture2DArray so the shader spends
## a single texture unit on albedo and one on normals (the Compatibility
## renderer leaves only 7 custom units; 15 separate samplers broke web).
## Every layer is decoded to RGBA8 with a runtime mip chain; a missing tile
## leaves the uniform unbound instead of failing the boot.
func _bind_skin_array(uname: String, slots: Array, normal_map: bool) -> void:
	if not _shader_has_uniform(uname):
		return
	# WEB (#342): the tiles are excluded from the web pck and fetched from the
	# terrain Function; native loads them from res:// (below).
	if OS.has_feature("web"):
		_bind_skin_array_web(uname, slots, normal_map)
		return
	# R4 (T107-SYN-HQCQ5): the 15 terrain .import files are tracked with VRAM
	# compression + mipmaps (DXT5 albedo, RGTC_RG layer normals), so a
	# compressed image that already carries its mip chain goes STRAIGHT into
	# the array: the layers keep the compressed format in VRAM (1 B/px vs
	# 4 B/px RGBA8; the three skin textures drop from 19.00 MB to ~4.75 MB).
	# A compressed image with NO mip chain cannot mint one (Image.generate_mipmaps
	# refuses compressed images), so it is unpacked and takes the old
	# decompress -> RGBA8 -> mips path; a lossless tile takes that path too,
	# and a mixed set is normalised to RGBA8 so the array always has ONE format.
	var images: Array[Image] = []
	var compressed: int = 0
	var uncompressed: int = 0
	for slot in slots:
		var path := "res://data/textures/terrain/%s%s.png" % [slot, "_n" if normal_map else ""]
		if not ResourceLoader.exists(path):
			return
		var tex: Texture2D = load(path)
		if tex == null:
			return
		var img: Image = tex.get_image()
		if img == null or img.is_empty():
			return
		if img.is_compressed() and img.has_mipmaps():
			compressed += 1
			images.append(img)
			continue
		uncompressed += 1
		if img.is_compressed() and img.decompress() != OK:
			return
		img.convert(Image.FORMAT_RGBA8)
		if not img.has_mipmaps():
			img.generate_mipmaps()
		images.append(img)
	if images.size() != slots.size():
		return
	if compressed > 0 and uncompressed > 0:
		# Mixed import policy: unpack the compressed layers (decompress keeps
		# their mip chain) so every layer has the same RGBA8 format.
		for i in range(images.size()):
			var mixed: Image = images[i]
			if mixed.is_compressed():
				if mixed.decompress() != OK:
					return
				images[i] = mixed
	if images[0].is_compressed():
		var fmt0: int = images[0].get_format()
		for img_c in images:
			if not img_c.is_compressed() or img_c.get_format() != fmt0:
				return
	var arr := Texture2DArray.new()
	if arr.create_from_images(images) != OK:
		return
	_skin_mat.set_shader_parameter(uname, arr)


## Bind one terrain tile to the skin material under `uname` (mip chain
## minted at runtime when the shipped texture carries none: the import
## cache is not tracked, and the shader samples filter_linear_mipmap).
func _bind_skin_texture(uname: String, path: String) -> void:
	if not _shader_has_uniform(uname):
		return
	if OS.has_feature("web"):
		_bind_skin_texture_web(uname, path)
		return
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	if tex == null:
		return
	var img: Image = tex.get_image()
	if img != null and not img.has_mipmaps():
		# A lossless tile mints its runtime mip chain; a compressed tile with
		# no chain is unpacked first (R4: the tracked terrain .import generates
		# mips, so the compressed texture is bound directly with its chain and
		# never rebuilt at boot).
		if img.is_compressed() and img.decompress() != OK:
			return
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	_skin_mat.set_shader_parameter(uname, tex)


## The world's authored spawn direction (renderer boot fallback), read
## through the provider so a world declares its own seat.
func _spawn_dir() -> Vector3:
	return provider.spawn_dir()


## Snap the centre direction to a global arc lattice (L1). Tangential
## offsets are measured against a FIXED world frame (spawn east/north), so
## the lattice is global -- a player-relative lattice would slide.
func _snap_dir(pdir: Vector3) -> Vector3:
	var d: Vector3 = pdir.normalized()
	var ref: Vector3 = _spawn_dir().normalized()
	var ref_east: Vector3 = Vector3(0, 1, 0).cross(ref)
	if ref_east.length() < 0.001:
		ref_east = Vector3(0, 0, 1).cross(ref)
	ref_east = ref_east.normalized()
	var ref_north: Vector3 = ref.cross(ref_east).normalized()
	var arc: float = maxf(CENTER_SNAP_M / maxf(radius, 1.0), 0.0000001)
	# GLOBAL SPHERE LATTICE: azimuth and latitude about the fixed spawn frame,
	# rounded to `arc` and reconstructed on the sphere. The old tangent fold
	# (ref + east*(d.east) + north*(d.north)) only reconstructs d NEAR the
	# spawn: at the Sun Pans it landed 86 deg away, so every frame re-centred
	# and the atoll rendered no ground at all.
	var lon: float = atan2(d.dot(ref_east), d.dot(ref))
	var lat: float = asin(clampf(d.dot(ref_north), -1.0, 1.0))
	var lon_q: float = roundf(lon / arc) * arc
	var lat_q: float = roundf(lat / arc) * arc
	return (ref * cos(lat_q) * cos(lon_q) + ref_east * cos(lat_q) * sin(lon_q) + ref_north * sin(lat_q)).normalized()


## Queue every ring dirty, near-first (the centre cap first; detail last).
func _queue_all() -> void:
	_jobs.clear()
	_jobs.append(_new_job("cap", 0))
	for lvl in range(N_LEVELS):
		_jobs.append(_new_job("ring", lvl))
	for ai in range(_detail.size()):
		_jobs.append(_new_job("detail", ai))


func _new_job(kind: String, level: int) -> Dictionary:
	return {"kind": kind, "level": level, "ri": 0, "ci": 0, "qci": 0, "phase": "row",
		"st": null, "stw": null, "wtris": 0, "grid": [], "row": [], "center": null, "rim": []}


## Advance the incremental builder until `budget_ms` elapse or the queue
## drains. Each call completes at most one grid row of work between time
## checks, so a cold frame stays bounded.
func _advance_build(budget_ms: float) -> Array:
	_cold_reap()
	if _cold_pending:
		return _advance_cold_build(budget_ms)
	var done: Array = []
	# L3: the budget is honored INSIDE a row too -- a cold ring row is
	# 128 derives (~50 ms), so the row/rim loops check this deadline per
	# cell and resume next tick. Without it a re-centre tick spiked to a
	# whole row (probe_clipmap G5).
	var budget: float = maxf(1.0, budget_ms)
	var deadline: int = Time.get_ticks_msec() + int(budget)
	var deadline_us: int = Time.get_ticks_usec() + int(budget * 1000.0)
	while _jobs.size() > 0:
		var job: Dictionary = _jobs[0]
		# T108: a finished detail patch hands its arrays to the budgeted
		# install, which resumes on the next tick until the smooth-normal
		# pass completes; only then does the job leave the queue.
		if job.has("install"):
			if _install_step(job["install"], deadline_us):
				done.append(_installed_name(str(job["kind"]), int(job["level"])))
				_jobs.pop_front()
			if Time.get_ticks_usec() >= deadline_us:
				break
			continue
		_step_job(job, done, deadline)
		if int(job["ri"]) >= _job_rows(job) and int(job["ci"]) == 0 and not job.has("install"):
			_jobs.pop_front()
		if Time.get_ticks_msec() >= deadline:
			break
	return done


func _job_rows(job: Dictionary) -> int:
	if job["kind"] == "cap":
		return CAP_ROW_FRAC.size() + 1
	if job["kind"] == "detail":
		return int(_detail[int(job["level"])]["rows"])
	return RSUB + 1


## One unit of job progress: the cap advances one angular cell per call;
## a ring advances one grid row per call (its verts are emitted when the
## row above arrives); a detail patch is a ring-like grid over its anchor.
func _step_job(job: Dictionary, done: Array, deadline: int) -> void:
	if job["kind"] == "cap":
		_step_cap(job, done, deadline)
	elif job["kind"] == "detail":
		_step_detail(job, done, deadline)
	else:
		_step_ring(job, done, deadline)


## The cap: centre vertex, then the rim ring, then the fan cells -- each
## phase chunked against `deadline` (L3: the 4 ms budget is honored INSIDE
## a row; a cold 128-derive phase must not land whole). `phase` tracks
## where we are so a mid-phase return resumes correctly.
func _step_cap(job: Dictionary, done: Array, deadline: int) -> void:
	var st_v = job["st"]
	var st: SurfaceTool
	var stw_v = job["stw"]
	var stw: SurfaceTool
	if st_v == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		job["st"] = st
		stw = SurfaceTool.new()
		stw.begin(Mesh.PRIMITIVE_TRIANGLES)
		job["stw"] = stw
	else:
		st = st_v
		stw = stw_v
	var grid: Array = job["grid"]
	var ri: int = int(job["ri"])
	var phase: String = str(job["phase"])
	var rows: int = CAP_ROW_FRAC.size() + 1
	if phase == "row":
		var row: Array = job["row"]
		if ri == 0:
			if row.is_empty():
				row.append(_vertex_of(_center_dir))
		else:
			var rr: float = _cap_row_radius(ri - 1)
			var c: int = row.size()
			while c < SEG:
				row.append(_vertex_of(_ring_dir(TAU * float(c) / float(SEG), rr)))
				c += 1
				if c < SEG and Time.get_ticks_msec() >= deadline:
					job["row"] = row
					return
		grid.append(row)
		job["row"] = []
		job["grid"] = grid
		job["phase"] = "quads"
		phase = "quads"
	var wtris: int = int(job.get("wtris", 0))
	if ri >= 1:
		var upper: Array = grid[ri - 1]
		var lower: Array = grid[ri]
		var qci: int = int(job["qci"])
		if ri == 1:
			var c_v: Dictionary = upper[0]
			while qci < SEG:
				var cj: int = (qci + 1) % SEG
				wtris += _emit_base_tri(st, stw, c_v, lower[qci], lower[cj])
				qci += 1
				if qci < SEG and Time.get_ticks_msec() >= deadline:
					job["qci"] = qci
					job["wtris"] = wtris
					return
		else:
			while qci < SEG:
				var cj2: int = (qci + 1) % SEG
				wtris += _emit_base_tri(st, stw, upper[qci], upper[cj2], lower[cj2])
				wtris += _emit_base_tri(st, stw, upper[qci], lower[cj2], lower[qci])
				qci += 1
				if qci < SEG and Time.get_ticks_msec() >= deadline:
					job["qci"] = qci
					job["wtris"] = wtris
					return
		grid[ri - 1] = null  # row consumed (keep memory flat)
	job["ri"] = ri + 1
	job["qci"] = 0
	job["phase"] = "row"
	job["wtris"] = wtris
	if ri + 1 >= rows:
		job["ri"] = rows
		job["ci"] = 0
		_commit_cap(job, st, stw)


## The radial row radius of the polar cap grid (row k, fraction of r0).
func _cap_row_radius(k: int) -> float:
	return radius * INNER_R_FRAC * float(CAP_ROW_FRAC[k])


## One quad ring of the polar cap grid, cut by the detail cores like a ring
## quad (no emit site spells a winding: every triangle goes through _tri).
func _emit_cap_quad(st: SurfaceTool, stw: SurfaceTool, upper: Array, lower: Array) -> void:
	for ci in range(SEG):
		var cj: int = (ci + 1) % SEG
		_emit_base_tri(st, stw, upper[ci], upper[cj], lower[cj])
		_emit_base_tri(st, stw, upper[ci], lower[cj], lower[ci])


## A ring: build each grid row, then emit the quads joining it to the row
## above. Both loops are chunked against `deadline`; `phase` (row|quads)
## keeps a mid-row / mid-quad return resumable.
func _step_ring(job: Dictionary, done: Array, deadline: int) -> void:
	var level: int = int(job["level"])
	var st_v = job["st"]
	var st: SurfaceTool
	var stw_v = job["stw"]
	var stw: SurfaceTool
	if st_v == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		job["st"] = st
		stw = SurfaceTool.new()
		stw.begin(Mesh.PRIMITIVE_TRIANGLES)
		job["stw"] = stw
	else:
		st = st_v
		stw = stw_v
	var grid: Array = job["grid"]
	var ri: int = int(job["ri"])
	var phase: String = str(job["phase"])
	if phase == "row":
		var row: Array = job["row"]
		var c: int = row.size()
		while c < SEG:
			row.append(_vertex_of(_ring_dir(TAU * float(c) / float(SEG), _row_radius(level, ri))))
			c += 1
			if c < SEG and Time.get_ticks_msec() >= deadline:
				job["row"] = row
				return
		grid.append(row)
		job["row"] = []
		job["phase"] = "quads"
		phase = "quads"
	var wtris: int = int(job.get("wtris", 0))
	if ri >= 1:
		var upper: Array = grid[ri - 1]
		var lower: Array = grid[ri]
		var ci: int = int(job["qci"])
		while ci < SEG:
			_emit_quad(st, upper, lower, ci)
			var cj: int = (ci + 1) % SEG
			# Do not short-circuit: when both triangles of the quad are wet,
			# BOTH must land or the sheet draws as an alternating checkerboard.
			var wa: bool = _add_water(stw, upper[ci], lower[cj], upper[cj])
			var wb: bool = _add_water(stw, upper[ci], lower[ci], lower[cj])
			if wa or wb:
				wtris += 1
			ci += 1
			if ci < SEG and Time.get_ticks_msec() >= deadline:
				job["qci"] = ci
				job["wtris"] = wtris
				return
		grid[ri - 1] = null  # row consumed (keep memory flat)
	job["ri"] = ri + 1
	job["qci"] = 0
	job["phase"] = "row"
	job["wtris"] = wtris
	if int(job["ri"]) >= RSUB + 1:
		job["ri"] = RSUB + 1
		job["ci"] = 0
		_commit_ring(job, level, st, stw)


func _row_radius(level: int, ri: int) -> float:
	var r0: float = radius * INNER_R_FRAC
	var r_in: float = r0 * pow(2.0, float(level))
	var r_out: float = r_in * 2.0
	return r_in + (r_out - r_in) * float(ri) / float(RSUB)


func _ring_row(level: int, ri: int) -> Array:
	var rr: float = _row_radius(level, ri)
	var row: Array = []
	for ci in range(SEG):
		row.append(_vertex_of(_ring_dir(TAU * float(ci) / float(SEG), rr)))
	return row


## The one quad emitter (ring rows ri-1/ri, angular cell ci), shared by
## the incremental tick path and the parallel cold build so the two can
## never drift.
## WINDING LAW: no build site spells an order. _tri() routes every ground
## triangle through IcosahedralFaces.front_order(), which owns Godot's
## front-face convention (clockwise: a front face's right-hand normal
## points INTO the body -- anchored on the engine's own SphereMesh, see
## test_icosahedral_faces). Hand-written orders are how the cap fan, the
## ring quads and the road deck drifted into three different conventions;
## probe_clipmap G8 measures every surface, G7b the deck.
func _emit_quad(st: SurfaceTool, upper: Array, lower: Array, ci: int) -> void:
	var cj: int = (ci + 1) % SEG
	_emit_coast_quad(st, upper[ci], upper[cj], lower[cj], lower[ci], 0)


## True when the four corners straddle the sea line (some at/below it and
## some above): the quad's chord plane would bridge over the water.
func _straddles_sea4(a: Dictionary, b: Dictionary, c: Dictionary, d: Dictionary) -> bool:
	var lo: float = float(a["gh"])
	var hi: float = lo
	for v in [b, c, d]:
		var h: float = float(v["gh"])
		if h < lo:
			lo = h
		if h > hi:
			hi = h
	return lo <= _sea and hi > _sea


func _edge_mid(a: Dictionary, b: Dictionary) -> Dictionary:
	var dm: Vector3 = ((a["d"] as Vector3) + (b["d"] as Vector3)).normalized()
	return _vertex_of(dm)


## The shoreline split: straddling quads subdivide up to COAST_SPLIT_LEVELS;
## every other quad emits only its land side (sea-side ground is skipped, so
## the sea shell is the water at the coast instead of a z-fighting seabed).
func _emit_coast_quad(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary, d: Dictionary, depth: int) -> void:
	if terrain_on and depth < COAST_SPLIT_LEVELS and _straddles_sea4(a, b, c, d):
		var ab: Dictionary = _edge_mid(a, b)
		var bc: Dictionary = _edge_mid(b, c)
		var cd: Dictionary = _edge_mid(c, d)
		var da: Dictionary = _edge_mid(d, a)
		var mid: Dictionary = _vertex_of(((ab["d"] as Vector3) + (cd["d"] as Vector3)).normalized())
		_emit_coast_quad(st, a, ab, mid, da, depth + 1)
		_emit_coast_quad(st, ab, b, bc, mid, depth + 1)
		_emit_coast_quad(st, mid, bc, c, cd, depth + 1)
		_emit_coast_quad(st, da, mid, cd, d, depth + 1)
		return
	_emit_land_tri(st, a, b, c)
	_emit_land_tri(st, a, c, d)


## Emit ONE ground triangle's land side: wholly above the sea line it goes
## through _emit_base_tri; wholly at/below it draws nothing; a straddling
## triangle is clipped on the sea plane (crossing vertices interpolated from
## the corners' own samples) and only its land polygon is emitted.
func _emit_land_tri(st: SurfaceTool, p: Dictionary, q: Dictionary, r: Dictionary) -> void:
	if not terrain_on:
		_emit_base_tri(st, null, p, q, r)
		return
	var hp: float = float(p["gh"])
	var hq: float = float(q["gh"])
	var hr: float = float(r["gh"])
	var sea: float = _sea
	if hp <= sea and hq <= sea and hr <= sea:
		return
	if hp > sea and hq > sea and hr > sea:
		_emit_base_tri(st, null, p, q, r)
		return
	# Clip the triangle on the sea plane: the land side is a triangle (one
	# corner above) or a quad (two corners above).
	var corners: Array = [p, q, r]
	var hs: Array = [hp, hq, hr]
	var poly: Array = []
	for i in range(3):
		var j: int = (i + 1) % 3
		var hi_h: float = float(hs[i])
		var hj_h: float = float(hs[j])
		if hi_h > sea:
			poly.append(corners[i])
		if (hi_h > sea) != (hj_h > sea):
			var t: float = (sea - hi_h) / (hj_h - hi_h)
			poly.append(_sea_cross(corners[i], corners[j], t))
	for i in range(1, poly.size() - 1):
		_emit_base_tri(st, null, poly[0], poly[i], poly[i + 1])


## The vertex where a triangle edge crosses the sea plane, at fraction t from
## a (above) to b (at/below): height pinned to the sea line, the skin fields
## interpolated from the two corners' own samples.
func _sea_cross(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var da: Vector3 = a["d"]
	var db: Vector3 = b["d"]
	var d: Vector3 = da.lerp(db, t).normalized()
	var s2a: Vector2 = a.get("splat2", Vector2.ZERO)
	var s2b: Vector2 = b.get("splat2", Vector2.ZERO)
	var ta: Color = a.get("tint", Color(1.0, 1.0, 1.0, 0.0))
	var tb: Color = b.get("tint", Color(1.0, 1.0, 1.0, 0.0))
	var ax: Vector2 = a["aux"]
	var bx: Vector2 = b["aux"]
	return {"p": d * (radius + draw_lift + _sea), "d": d, "splat": (a["splat"] as Color).lerp(b["splat"], t),
		"aux": ax.lerp(bx, t), "splat2": s2a.lerp(s2b, t), "tint": ta.lerp(tb, t), "gh": _sea,
		"ws": a.get("ws", -1.0e9)}


## Emit ONE ground triangle. The corners may be given in any order: the
## order they are drawn in is decided by the convention owner, so this is
## the only place a ground winding is expressed.
func _tri(st: SurfaceTool, p: Dictionary, q: Dictionary, r: Dictionary) -> void:
	var va: Vector3 = p["p"]
	var vb: Vector3 = q["p"]
	var vc: Vector3 = r["p"]
	var outward: Vector3 = ((va + vb + vc) / 3.0).normalized()
	var corners: Array = [p, q, r]
	for i in IcosahedralFaces.front_order(va, vb, vc, outward):
		_add_vert(st, corners[i])


## T109: the cap and ring installs are budgeted like the detail install --
## the finished job hands its arrays to `_install_begin`, and `_advance_build`
## advances the smooth-normal pass inside the tick budget on the next ticks.
## The job stays in the queue until its install lands, and only then does its
## name appear in `loaded`.
func _commit_cap(job: Dictionary, st: SurfaceTool, stw: SurfaceTool) -> void:
	job["install"] = _install_begin("cap", 0, st.commit_to_arrays(), stw.commit_to_arrays())


func _commit_ring(job: Dictionary, level: int, st: SurfaceTool, stw: SurfaceTool) -> void:
	job["install"] = _install_begin("ring", level, st.commit_to_arrays(), stw.commit_to_arrays())


## -- detail patch (the cove shelf LOD) ---------------------------------

## -- base clipping against the near patch's covered square -------------------
##
## The near patch draws the analytic ground over its whole covered square
## (core + conform margin) and its margin blends toward the coarse base rows
## outside it. The base rows cannot be hidden under that blend: on a steep
## hill the coarse cap triangles stand up to 1.3 m ABOVE the blending margin
## at LOW tier and poke through as flat slivers (the pinned 0.13 wedges on
## the far hillside). So base ground triangles are CLIPPED to the outside of
## the near square: the part inside is never drawn, the part outside is kept
## (no hole), and the patch's DETAIL_CONFORM_LIFT lip hides the join.
## Authored detail anchors keep the corner cut law in `_in_detail_core`.
func _near_cut_rect() -> Dictionary:
	if _near_index < 0 or _near_index >= _detail.size():
		return {}
	var a: Dictionary = _detail[_near_index]
	if not bool(a.get("exact", false)):
		return {}
	var pad: float = float(a.get("cut_pad", 0.0))
	return {
		"a": a, "x0": -float(a["half_x"]) - pad, "x1": float(a["half_x"]) + pad,
		"z0": float(a["z_lo"]) - pad, "z1": float(a["z_hi"]) + pad,
	}


func _near_xz(rect: Dictionary, v: Dictionary) -> Vector2:
	var a: Dictionary = rect["a"]
	var delta: Vector3 = ((v["d"] as Vector3) - (a["dir"] as Vector3)) * radius
	return Vector2(delta.dot(a["east"]), delta.dot(a["north"]))


## One clipped edge vertex: every per-vertex channel interpolates linearly so
## the clipped piece is the same surface the base triangle drew.
func _lerp_vert(p: Dictionary, q: Dictionary, t: float) -> Dictionary:
	var d: Vector3 = ((p["d"] as Vector3).lerp(q["d"] as Vector3, t)).normalized()
	var gh: float = lerpf(float(p["gh"]), float(q["gh"]), t)
	var out: Dictionary = p.duplicate()
	out["d"] = d
	out["gh"] = gh
	out["p"] = d * (radius + draw_lift + gh)
	out["splat"] = (p["splat"] as Color).lerp(q["splat"] as Color, t)
	out["aux"] = (p["aux"] as Vector2).lerp(q["aux"] as Vector2, t)
	out["splat2"] = (p.get("splat2", Vector2.ZERO) as Vector2).lerp(q.get("splat2", Vector2.ZERO) as Vector2, t)
	out["tint"] = (p.get("tint", Color(1.0, 1.0, 1.0, 0.0)) as Color).lerp(q.get("tint", Color(1.0, 1.0, 1.0, 0.0)) as Color, t)
	if p.has("ws") or q.has("ws"):
		out["ws"] = lerpf(float(p.get("ws", -1.0e9)), float(q.get("ws", -1.0e9)), t)
	return out


## Sutherland-Hodgman against one rect half-plane (axis 0 = x, 1 = z).
func _clip_poly_axis(rect: Dictionary, poly: Array, axis: int, bound: float, keep_ge: bool) -> Array:
	var out: Array = []
	var n: int = poly.size()
	if n == 0:
		return out
	for i in range(n):
		var p: Dictionary = poly[i]
		var q: Dictionary = poly[(i + 1) % n]
		var cp: float = _near_xz(rect, p)[axis]
		var cq: float = _near_xz(rect, q)[axis]
		var pin: bool = cp >= bound if keep_ge else cp <= bound
		var qin: bool = cq >= bound if keep_ge else cq <= bound
		if pin:
			out.append(p)
		if pin != qin:
			out.append(_lerp_vert(p, q, clampf((bound - cp) / (cq - cp), 0.0, 1.0)))
	return out


func _fan_polys(polys: Array) -> Array:
	var tris: Array = []
	for poly in polys:
		for i in range(1, poly.size() - 1):
			# Drop zero-area slivers: a base corner grazing the clip square
			# leaves a micron-thin fan triangle with no winding to trust
			# (front_facing refuses it under its absolute cutoff, and the
			# winding gate counts such a stray as a back face).
			var va: Vector3 = poly[0]["p"]
			var vb: Vector3 = poly[i]["p"]
			var vc: Vector3 = poly[i + 1]["p"]
			var n: Vector3 = (vb - va).cross(vc - va)
			if n.length_squared() < 1e-18 or not IcosahedralFaces.has_area(va, vb, vc):
				continue
			tris.append([poly[0], poly[i], poly[i + 1]])
	return tris


## The base triangle MINUS the near patch's covered square (as triangles).
## The outside is partitioned into four disjoint pieces (left, right, below,
## above the rect) so no piece is drawn twice; the inside part is dropped.
func _clip_out_near(p: Dictionary, q: Dictionary, r: Dictionary) -> Array:
	var rect: Dictionary = _near_cut_rect()
	if rect.is_empty():
		return [[p, q, r]]
	var p0: Vector2 = _near_xz(rect, p)
	var p1: Vector2 = _near_xz(rect, q)
	var p2: Vector2 = _near_xz(rect, r)
	var lo := Vector2(minf(p0.x, minf(p1.x, p2.x)), minf(p0.y, minf(p1.y, p2.y)))
	var hi := Vector2(maxf(p0.x, maxf(p1.x, p2.x)), maxf(p0.y, maxf(p1.y, p2.y)))
	var x0: float = float(rect["x0"])
	var x1: float = float(rect["x1"])
	var z0: float = float(rect["z0"])
	var z1: float = float(rect["z1"])
	if hi.x <= x0 or lo.x >= x1 or hi.y <= z0 or lo.y >= z1:
		return [[p, q, r]]
	if lo.x >= x0 and hi.x <= x1 and lo.y >= z0 and hi.y <= z1:
		return []
	var polys: Array = []
	var rest: Array = [p, q, r]
	var piece: Array = _clip_poly_axis(rect, rest, 0, x0, false)
	if piece.size() >= 3:
		polys.append(piece)
	rest = _clip_poly_axis(rect, rest, 0, x0, true)
	if rest.size() < 3:
		return _fan_polys(polys)
	piece = _clip_poly_axis(rect, rest, 0, x1, true)
	if piece.size() >= 3:
		polys.append(piece)
	rest = _clip_poly_axis(rect, rest, 0, x1, false)
	if rest.size() < 3:
		return _fan_polys(polys)
	piece = _clip_poly_axis(rect, rest, 1, z0, false)
	if piece.size() >= 3:
		polys.append(piece)
	rest = _clip_poly_axis(rect, rest, 1, z0, true)
	if rest.size() < 3:
		return _fan_polys(polys)
	piece = _clip_poly_axis(rect, rest, 1, z1, true)
	if piece.size() >= 3:
		polys.append(piece)
	return _fan_polys(polys)


## Emit ONE base ground triangle (plus its standing-water piece when `stw`
## is given): clipped to the outside of the near patch square, then still
## cut by any authored detail core. Returns the water triangles added.
func _emit_base_tri(st: SurfaceTool, stw: SurfaceTool, p: Dictionary, q: Dictionary, r: Dictionary) -> int:
	var wtris: int = 0
	for t in _clip_out_near(p, q, r):
		if _in_detail_core(t[0], t[1], t[2]):
			continue
		_tri(st, t[0], t[1], t[2])
		if stw != null and _add_water(stw, t[0], t[1], t[2]):
			wtris += 1
	return wtris


## True when ALL THREE corners of the triangle fall inside a detail core
## rectangle (in the anchor's tangent metres). Base ring/cap triangles are
## cut there: the patch draws the law instead, and its conforming margin
## covers the cut edge. The test is on the corners, not the centroid: a
## centroid test cuts triangles that reach past the patch's covered square
## and leaves a hole between the patch edge and the next base rows (round 13:
## sky showed through in blue slivers 72..100 m from the player). A triangle
## that straddles the edge is NOT cut; it stays drawn, and the margin (lifted
## DETAIL_CONFORM_LIFT above the same base sample) hides the part under it.
## The automatic near patch does not rely on that hide: its base triangles
## are clipped instead (see `_clip_out_near`).
func _in_detail_core(p: Dictionary, q: Dictionary, r: Dictionary) -> bool:
	if _detail.is_empty():
		return false
	for a in _detail:
		# `cut_pad` widens the cut past the core: the near patch replaces the
		# base over its whole covered square (core + conform margin), so the
		# coarse rows it would otherwise poke through are cut with it.
		var px: float = float(a["half_x"]) + float(a.get("cut_pad", 0.0))
		var pz: float = float(a.get("cut_pad", 0.0))
		var z0: float = float(a["z_lo"]) - pz
		var z1: float = float(a["z_hi"]) + pz
		var adir: Vector3 = a["dir"]
		var aeast: Vector3 = a["east"]
		var anorth: Vector3 = a["north"]
		var all_in: bool = true
		for v in [p, q, r]:
			var delta: Vector3 = ((v["d"] as Vector3) - adir) * radius
			var x: float = delta.dot(aeast)
			var z: float = delta.dot(anorth)
			if absf(x) > px or z < z0 or z > z1:
				all_in = false
				break
		if all_in:
			return true
	return false


## True when ALL THREE corners of an AUTHORED detail patch's triangle fall
## inside the near patch's covered square: the exact near patch owns its
## square (the cove patch would otherwise double-draw under the player with
## its coarser quantized samples). Corner test for the same reason as
## `_in_detail_core`: never skip a triangle the near patch does not cover.
func _in_near_cover(p: Dictionary, q: Dictionary, r: Dictionary, self_ai: int) -> bool:
	if _near_index < 0 or self_ai == _near_index:
		return false
	var a: Dictionary = _detail[_near_index]
	var px: float = float(a["half_x"]) + float(a.get("cut_pad", 0.0))
	var z0: float = float(a["z_lo"]) - px
	var z1: float = float(a["z_hi"]) + px
	var adir: Vector3 = a["dir"]
	var aeast: Vector3 = a["east"]
	var anorth: Vector3 = a["north"]
	for v in [p, q, r]:
		var delta: Vector3 = ((v["d"] as Vector3) - adir) * radius
		var x: float = delta.dot(aeast)
		var z: float = delta.dot(anorth)
		if absf(x) > px or z < z0 or z > z1:
			return false
	return true


## One detail-patch vertex: analytic inside the core, blended across the
## margin to the base clipmap's own surface height at the same direction
## (so the patch's outer ring meets the coarse triangles it overlaps).
func _detail_vertex(a: Dictionary, ix: int, iz: int) -> Dictionary:
	var cell: float = float(a["cell"])
	var m: int = int(a["m"])
	var x: float = -float(a["half_x"]) - float(m) * cell + float(ix) * cell
	var z: float = float(a["z_lo"]) - float(m) * cell + float(iz) * cell
	var dir: Vector3 = ((a["dir"] as Vector3) * radius + (a["east"] as Vector3) * x + (a["north"] as Vector3) * z).normalized()
	# THE EXACT CORE: an anchor flagged `exact` (the near patch) samples the
	# law at the exact vertex direction -- SectorCache bypass makes every
	# memoized sub-law recompute from its raw body (labs/prd-terrain-aaa.md
	# 3.5/3.6). The margin's conform targets stay pop'd: they must read the
	# CACHED base lattice sample the coarse mesh actually draws.
	var exact: bool = bool(a.get("exact", false))
	if exact:
		SectorCache.push_bypass()
	var v: Dictionary = _vertex_of(dir)
	if exact:
		SectorCache.pop_bypass()
	var dx: float = maxf(0.0, absf(x) - float(a["half_x"]))
	var dz: float = maxf(0.0, maxf(float(a["z_lo"]) - z, z - float(a["z_hi"])))
	var d_out: float = maxf(dx, dz)
	if d_out > 0.0:
		var t: float = clampf(d_out / float(a["margin"]), 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		var base: Dictionary = _detail_base_sample(dir)
		var gh: float = lerpf(float(v["gh"]), float(base["gh"]) + DETAIL_CONFORM_LIFT, t)
		v = v.duplicate()
		v["gh"] = gh
		v["splat"] = (v["splat"] as Color).lerp(base["splat"] as Color, t)
		v["aux"] = (v["aux"] as Vector2).lerp(base["aux"] as Vector2, t)
		v["splat2"] = (v.get("splat2", Vector2.ZERO) as Vector2).lerp(base.get("splat2", Vector2.ZERO) as Vector2, t)
		v["tint"] = (v.get("tint", Color(1, 1, 1, 0)) as Color).lerp(base.get("tint", Color(1, 1, 1, 0)) as Color, t)
		v["p"] = dir * (radius + draw_lift + gh)
	return v


## Barycentric blend of three lattice vertex samples (height, splat, aux):
## what the base mesh itself draws inside that base triangle.
func _detail_lattice_blend(c0: Dictionary, w0: float, c1: Dictionary, w1: float, c2: Dictionary, w2: float) -> Dictionary:
	var gh: float = w0 * float(c0["gh"]) + w1 * float(c1["gh"]) + w2 * float(c2["gh"])
	var sp: Color = (c0["splat"] as Color) * w0 + (c1["splat"] as Color) * w1 + (c2["splat"] as Color) * w2
	var ax: Vector2 = (c0["aux"] as Vector2) * w0 + (c1["aux"] as Vector2) * w1 + (c2["aux"] as Vector2) * w2
	var s2: Vector2 = (c0.get("splat2", Vector2.ZERO) as Vector2) * w0 + (c1.get("splat2", Vector2.ZERO) as Vector2) * w1 + (c2.get("splat2", Vector2.ZERO) as Vector2) * w2
	var tn: Color = (c0.get("tint", Color(1, 1, 1, 0)) as Color) * w0 + (c1.get("tint", Color(1, 1, 1, 0)) as Color) * w1 + (c2.get("tint", Color(1, 1, 1, 0)) as Color) * w2
	return {"gh": gh, "splat": sp, "aux": ax, "splat2": s2, "tint": tn}


## The base ring/cap mesh sample at a direction: height plus splat and aux,
## blended over the same lattice the rings draw (level annuli, RSUB radial
## rows, SEG cells) so the patch margin meets the coarse mesh without a seam.
func _detail_base_sample(d: Vector3) -> Dictionary:
	if _center_dir == Vector3.ZERO:
		var one: Dictionary = _vertex_of(d)
		return {"gh": float(one["gh"]), "splat": one["splat"], "aux": one["aux"],
			"splat2": one.get("splat2", Vector2.ZERO), "tint": one.get("tint", Color(1, 1, 1, 0))}
	var up: Vector3 = _center_dir
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	var delta: Vector3 = (d - up) * radius
	var r: float = delta.length()
	var r0: float = radius * INNER_R_FRAC
	var ang: float = atan2(delta.dot(north), delta.dot(east))
	var fg: float = fposmod(ang / TAU, 1.0) * float(SEG)
	var ci0: int = int(floor(fg)) % SEG
	var ci1: int = (ci0 + 1) % SEG
	var vv: float = clampf(fg - floor(fg), 0.0, 1.0)
	var a0: float = TAU * float(ci0) / float(SEG)
	var a1: float = TAU * float(ci1) / float(SEG)
	if r < r0:
		# THE POLAR CAP GRID: centre fan out to CAP_ROW_FRAC[0], then quads
		# between adjacent rows (same diagonal as _emit_cap_quad) -- the
		# barycentric surface the base cap actually draws inside `r < r0`.
		var n_rows: int = CAP_ROW_FRAC.size()
		var r_first: float = _cap_row_radius(0)
		if r < r_first:
			var t_cap: float = clampf(r / maxf(r_first, 0.0001), 0.0, 1.0)
			var c_v: Dictionary = _vertex_of(up)
			var r0v: Dictionary = _vertex_of(_ring_dir(a0, r_first))
			var r1v: Dictionary = _vertex_of(_ring_dir(a1, r_first))
			return _detail_lattice_blend(c_v, 1.0 - t_cap, r0v, t_cap * (1.0 - vv), r1v, t_cap * vv)
		var rr_c: float = clampf(r, r_first, r0)
		var k: int = n_rows - 2
		var u: float = 0.0
		for i in range(n_rows - 1):
			var ra_: float = _cap_row_radius(i)
			var rb_: float = _cap_row_radius(i + 1)
			if rr_c <= rb_ or i == n_rows - 2:
				k = i
				u = clampf((rr_c - ra_) / maxf(rb_ - ra_, 0.0001), 0.0, 1.0)
				break
		var ra: float = _cap_row_radius(k)
		var rb: float = _cap_row_radius(k + 1)
		var va: Dictionary = _vertex_of(_ring_dir(a0, ra))
		var vb: Dictionary = _vertex_of(_ring_dir(a1, ra))
		var vc: Dictionary = _vertex_of(_ring_dir(a1, rb))
		var vd: Dictionary = _vertex_of(_ring_dir(a0, rb))
		if vv >= u:
			return _detail_lattice_blend(va, 1.0 - vv, vb, vv - u, vc, u)
		return _detail_lattice_blend(va, 1.0 - u, vc, vv, vd, u - vv)
	var r_max: float = r0 * pow(2.0, float(N_LEVELS))
	var rr: float = clampf(r, r0, r_max)
	var lvl: int = clampi(int(floor(log(rr / r0) / log(2.0))), 0, N_LEVELS - 1)
	var r_in: float = r0 * pow(2.0, float(lvl))
	var r_out: float = r_in * 2.0
	var fr: float = clampf((rr - r_in) / (r_out - r_in), 0.0, 1.0) * float(RSUB)
	var ri0: int = clampi(int(floor(fr)), 0, RSUB - 1)
	var u: float = clampf(fr - float(ri0), 0.0, 1.0)
	var ra: float = r_in + (r_out - r_in) * float(ri0) / float(RSUB)
	var rb: float = r_in + (r_out - r_in) * float(ri0 + 1) / float(RSUB)
	var va: Dictionary = _vertex_of(_ring_dir(a0, ra))
	var vb: Dictionary = _vertex_of(_ring_dir(a1, ra))
	var vc: Dictionary = _vertex_of(_ring_dir(a1, rb))
	var vd: Dictionary = _vertex_of(_ring_dir(a0, rb))
	if vv >= u:
		return _detail_lattice_blend(va, 1.0 - vv, vb, vv - u, vc, u)
	return _detail_lattice_blend(va, 1.0 - u, vc, vv, vd, u - vv)


## A detail-patch quad (no angular wrap: the grid is a finite rectangle):
## the ground triangle plus its sea-surface triangle where the patch is
## under the sea line (the local water sheet that keeps the drawn waterline
## exactly on the patch's own beach).
func _emit_detail_quad(st: SurfaceTool, stw: SurfaceTool, stw2: SurfaceTool, upper: Array, lower: Array, ix: int, ai: int) -> void:
	if not _in_near_cover(upper[ix], upper[ix + 1], lower[ix + 1], ai):
		_tri(st, upper[ix], upper[ix + 1], lower[ix + 1])
		_add_detail_water(stw, upper[ix], upper[ix + 1], lower[ix + 1])
		if stw2 != null:
			_add_water(stw2, upper[ix], upper[ix + 1], lower[ix + 1])
	if not _in_near_cover(upper[ix], lower[ix + 1], lower[ix], ai):
		_tri(st, upper[ix], lower[ix + 1], lower[ix])
		_add_detail_water(stw, upper[ix], lower[ix + 1], lower[ix])
		if stw2 != null:
			_add_water(stw2, upper[ix], lower[ix + 1], lower[ix])


## Emit ONE sea-surface triangle of the detail patch when any corner is at or
## below the sea line (+0.6 m so the sheet continues under the first dry
## triangles and the shoreline falls exactly where the mesh crosses the sea
## plane; the dry parts are hidden under the ground). Returns true when a
## triangle landed.
func _add_detail_water(stw: SurfaceTool, p: Dictionary, q: Dictionary, r: Dictionary) -> bool:
	if not terrain_on:
		return false
	var sea: float = provider.sea_level()
	if float(p["gh"]) > sea + 0.6 and float(q["gh"]) > sea + 0.6 and float(r["gh"]) > sea + 0.6:
		return false
	var d_mid: Vector3 = ((p["d"] as Vector3) + (q["d"] as Vector3) + (r["d"] as Vector3)).normalized()
	var wpos: Array = [_water_vertex(p["d"], sea), _water_vertex(q["d"], sea), _water_vertex(r["d"], sea)]
	# THE DEPTH CHANNEL (sea_water.gdshader contract 3.7): vertex alpha is
	# the local depth fraction (0 at the shore, 1 at 2 m and deeper), so the
	# sheet's shader colours the shallows and places its foam band exactly on
	# the patch's own beach.
	var corners: Array = [p, q, r]
	for i in IcosahedralFaces.front_order(wpos[0], wpos[1], wpos[2], d_mid):
		var gh: float = float(corners[i]["gh"])
		stw.set_normal(d_mid)
		stw.set_color(Color(1.0, 1.0, 1.0, clampf((sea - gh) / 2.0, 0.0, 1.0)))
		stw.add_vertex(wpos[i])
	return true


## Cold derive of one detail patch (parallel build path): [ground, sea].
func _derive_detail_arrays(ai: int) -> Array:
	var a: Dictionary = _detail[ai]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var stw := SurfaceTool.new()
	stw.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stw2 := SurfaceTool.new()
	stw2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols: int = int(a["cols"])
	var rows: int = int(a["rows"])
	var upper: Array = []
	for iz in range(rows):
		var lower: Array = []
		for ix in range(cols):
			lower.append(_detail_vertex(a, ix, iz))
		if iz >= 1:
			for ix in range(cols - 1):
				_emit_detail_quad(st, stw, stw2, upper, lower, ix, ai)
		upper = lower
	return [st.commit_to_arrays(), stw.commit_to_arrays(), stw2.commit_to_arrays()]


## Incremental detail-patch job: one grid row + one quad row per step,
## chunked against `deadline` like a ring (see _step_ring).
func _step_detail(job: Dictionary, done: Array, deadline: int) -> void:
	var ai: int = int(job["level"])
	var a: Dictionary = _detail[ai]
	var st_v = job["st"]
	var st: SurfaceTool
	var stw_v = job["stw"]
	var stw: SurfaceTool
	var stw2: SurfaceTool
	if st_v == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		job["st"] = st
		stw = SurfaceTool.new()
		stw.begin(Mesh.PRIMITIVE_TRIANGLES)
		job["stw"] = stw
		stw2 = SurfaceTool.new()
		stw2.begin(Mesh.PRIMITIVE_TRIANGLES)
		job["stw2"] = stw2
	else:
		st = st_v
		stw = stw_v
		stw2 = job.get("stw2")
	var grid: Array = job["grid"]
	var ri: int = int(job["ri"])
	var phase: String = str(job["phase"])
	var cols: int = int(a["cols"])
	var qcols: int = cols - 1
	if phase == "row":
		var row: Array = job["row"]
		var c: int = row.size()
		while c < cols:
			row.append(_detail_vertex(a, c, ri))
			c += 1
			if c < cols and Time.get_ticks_msec() >= deadline:
				job["row"] = row
				return
		grid.append(row)
		job["row"] = []
		job["grid"] = grid
		job["phase"] = "quads"
	if ri >= 1:
		var upper: Array = grid[ri - 1]
		var lower: Array = grid[ri]
		var ci: int = int(job["qci"])
		while ci < qcols:
			_emit_detail_quad(st, stw, stw2, upper, lower, ci, ai)
			ci += 1
			if ci < qcols and Time.get_ticks_msec() >= deadline:
				job["qci"] = ci
				return
		grid[ri - 1] = null
	job["ri"] = ri + 1
	job["qci"] = 0
	job["phase"] = "row"
	if ri + 1 >= int(a["rows"]):
		job["ri"] = int(a["rows"])
		job["ci"] = 0
		# T108: the install is budgeted -- `_advance_build` advances it on
		# the following ticks and appends "detail" to `done` when it lands.
		job["install"] = _install_begin("detail", ai, st.commit_to_arrays(), stw.commit_to_arrays())
		job["install"]["sheet"] = stw2.commit_to_arrays() if stw2 != null else []


## The planet-relative direction for angular cell `ang` at radius `rr`,
## in the lattice frame (east/north of the snapped centre).
func _ring_dir(ang: float, rr: float) -> Vector3:
	var up: Vector3 = _center_dir
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	return (up * radius + east * (cos(ang) * rr) + north * (sin(ang) * rr)).normalized()


## Emit a prebuilt vertex (pos + skin already resolved by _vertex_of).
## The ring quad pass emits each shared vertex up to 6x, so resolving the
## full ground sample + splat ONCE per distinct vertex (not per emission)
## is the S8 slow-system win: the splat is the priciest limb and it is
## identical across a vertex's emissions.
func _add_vert(st: SurfaceTool, v: Dictionary) -> void:
	var p: Vector3 = v["p"]
	st.set_normal(v["d"])
	st.set_color(v["splat"])
	st.set_uv2(v["aux"])
	# THE AAA VERTEX CHANNELS (labs/prd-terrain-aaa.md 3.1): UV carries the
	# extra layer weights (litter, scree) and CUSTOM0 carries the biome tint
	# (rgb, multiplicative, mean ~1.0) plus wetness in alpha.
	var s2: Vector2 = v.get("splat2", Vector2.ZERO)
	st.set_uv(Vector2(s2.x, s2.y))
	st.set_custom(0, v.get("tint", Color(1.0, 1.0, 1.0, 0.0)))
	st.add_vertex(p)


## Emit ONE standing-water triangle (a,b,c are ground vertices carrying "ws"
## + "gh"). Emits only when ALL three corners are wet (the retired streamer's law);
## returns true when a triangle landed.
func _add_water(st_w: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary) -> bool:
	if not terrain_on:
		return false
	for v in [a, b, c]:
		var ws: float = float(v.get("ws", -1.0e9))
		if ws <= -1.0e8 or ws <= float(v["gh"]) + WATER_BEACH_MIN:
			return false
	var t_h: float = (float(a["ws"]) + float(b["ws"]) + float(c["ws"])) / 3.0
	# Standing water is water ABOVE the sea line (rivers, high ponds): the
	# sea itself is the globe's WaterShell sphere, so a sheet at/below the
	# sea line would double-draw the ocean (the streamer had this flaw; the
	# opaque shell merely hid it).
	if t_h <= _sea + 0.05:
		return false
	# Every corner rides its OWN water-table height (not the triangle's
	# average): a flat averaged sheet dipped under the terrain on one half of
	# a coarse quad, so the lake drew as an alternating wet/dry checkerboard
	# of triangles. Per-vertex heights make water and ground the same linear
	# surface over the triangle, so the 0.35 m clearance holds everywhere.
	var d_mid: Vector3 = ((a["d"] + b["d"] + c["d"]) / 3.0).normalized()
	var g_mid: float = (float(a["gh"]) + float(b["gh"]) + float(c["gh"])) / 3.0
	var tint: Color = provider.water_tint(d_mid, t_h - g_mid)
	var murk: float = _water_murk_at(d_mid)
	var wpos: Array = [_water_vertex(a["d"], float(a["ws"])), _water_vertex(b["d"], float(b["ws"])), _water_vertex(c["d"], float(c["ws"]))]
	# T146: UV.x carries the water DEPTH above the ground at that corner (m),
	# read by still_water.gdshader for the clarity falloff, foam line and glow.
	# ROUND 33: UV.y carries the water body murk (0 clear .. 1 bog).
	var wdep: Array = [maxf(float(a["ws"]) - float(a["gh"]), 0.0), maxf(float(b["ws"]) - float(b["gh"]), 0.0), maxf(float(c["ws"]) - float(c["gh"]), 0.0)]
	for i in IcosahedralFaces.front_order(wpos[0], wpos[1], wpos[2], d_mid):
		st_w.set_normal(d_mid)
		st_w.set_color(tint)
		st_w.set_uv(Vector2(wdep[i], murk))
		st_w.add_vertex(wpos[i])
	return true


## One fused ground_sample per vertex (TerrainGen memoizes it), feeding
## both the height and the colour -- no parallel clipmap caches. Called
## ONCE per distinct vertex; the quad pass reuses the result.
func _vertex_of(dir: Vector3) -> Dictionary:
	if not terrain_on:
		return {"p": dir * (radius + draw_lift), "d": dir, "splat": Color(0.42, 0.55, 0.30), "aux": Vector2(0.0, 1.0),
			"splat2": Vector2.ZERO, "tint": Color(1.0, 1.0, 1.0, 0.0)}
	var ss: Dictionary = provider.surface_sample(dir)
	var gh: float = float(ss["height"])
	return {"p": dir * (radius + draw_lift + gh), "d": dir, "splat": ss["splat"], "aux": ss["aux"],
		"splat2": ss.get("splat2", Vector2.ZERO), "tint": ss.get("tint", Color(1.0, 1.0, 1.0, 0.0)),
		"gh": gh, "ws": _water_surface_at(dir)}


## -- standing water (the retired streamer's surface 2) -------------------------
##
## The clipmap draws the ground mesh; standing water ABOVE the sea line
## (rivers, high ponds) is a SECOND surface of tile quads at the water
## table, drawn only where a tile is FULLY wet (its three corners each
## clear the ground by BEACH_MIN). The retired streamer owned this law; the clipmap
## now owns it too, so retiring the retired streamer loses no drawn water. The sea
## itself is NOT drawn here -- the globe's WaterShell sphere floods it.

func _water_material() -> Material:
	if _water_mat != null:
		return _water_mat
	var mat: Material = null
	if ResourceLoader.exists(STILL_WATER_SHADER_PATH):
		var sh: Shader = load(STILL_WATER_SHADER_PATH) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_meta("still_water", true)
			var wc = preload("res://core/world/water_clarity.gd")
			sm.set_shader_parameter("u_min_depth", float(wc.SHEET_MIN_DEPTH))
			sm.set_shader_parameter("u_clear_depth", float(wc.CLEAR_DEPTH))
			sm.set_shader_parameter("u_deep_depth", float(wc.DEEP_DEPTH))
			sm.set_shader_parameter("u_clear_alpha", float(wc.CLEAR_ALPHA))
			sm.set_shader_parameter("u_deep_alpha", float(wc.DEEP_ALPHA))
			sm.set_shader_parameter("u_alpha_power", float(wc.ALPHA_POWER))
			sm.set_shader_parameter("u_teal_tint", wc.TEAL_TINT)
			sm.set_shader_parameter("u_deep_tint", wc.DEEP_TINT)
			sm.set_shader_parameter("u_foam_depth_m", float(wc.FOAM_DEPTH_M))
			sm.set_shader_parameter("u_under_alpha_add", float(wc.UNDER_ALPHA_ADD))
			sm.set_shader_parameter("u_under_deep_mix", float(wc.UNDER_DEEP_MIX))
			# T0G06T-SYN-BGNAZ: the kelp bed look -- generated weed texture on the
			# underwater bed, ripple-normal refraction, animated caustics.
			sm.set_shader_parameter("u_weed_uv", float(wc.WEED_UV_SCALE))
			sm.set_shader_parameter("u_weed_mix", float(wc.WEED_MIX))
			sm.set_shader_parameter("u_refract", float(wc.REFRACT))
			sm.set_shader_parameter("u_caustics", float(wc.CAUSTICS))
			sm.set_shader_parameter("u_caustic_tint", wc.CAUSTIC_TINT)
			var weed_tex: Texture2D = load("res://data/textures/kelp/weed.png") as Texture2D
			if weed_tex != null:
				sm.set_shader_parameter("weed_tex", weed_tex)
			mat = sm
	if mat == null:
		# The streamer left vertex colours OFF, so its water/deck tints never
		# rendered; the clipmap turns them ON so the tint law actually shows.
		var fb := StandardMaterial3D.new()
		fb.vertex_color_use_as_albedo = true
		fb.roughness = 0.12
		fb.metallic = 0.0
		mat = fb
	_water_mat = mat
	return _water_mat


## The standing-water surface height at `dir`, or -1e9 if none. Reads the
## provider's water table; a world with no standing water reports the sea
## line (so a sheet never fires above it).
func _water_surface_at(dir: Vector3) -> float:
	return provider.water_surface(dir)


func _water_murk_at(dir: Vector3) -> float:
	if provider != null and provider.has_method("water_murk"):
		return clampf(float(provider.water_murk(dir)), 0.0, 1.0)
	return 0.0


## The world-space vertex for a tile corner at radius (radius + draw_lift +
## surface height). `h` is the surface lift above the base shell (NOT above
## the ground) -- the sheet rides the water table, the ground rides its own.
func _water_vertex(dir: Vector3, surf_h: float) -> Vector3:
	return dir * (radius + draw_lift + surf_h)


## Build the standing-water surface for the ring/cap triangle (three
## directions). Returns { "arrays": PackedVector3Array-committed or null,
## "tris": int }. The three corners are the tile's own dirs; the sheet is a
## flat-ish lens at the average table height, tinted by the tile's climate.
func _water_arrays_for(tri_dirs: Array, tri_ground: Array) -> Array:
	if not terrain_on:
		return [null, 0]
	var surf: Array = []
	var all_wet: bool = true
	for i in range(3):
		var s: float = _water_surface_at(tri_dirs[i])
		surf.append(s)
		if s <= -1.0e8 or s <= float(tri_ground[i]) + WATER_BEACH_MIN:
			all_wet = false
	if not all_wet:
		return [null, 0]
	var t_h: float = (float(surf[0]) + float(surf[1]) + float(surf[2])) / 3.0
	if t_h <= _sea + 0.05:
		return [null, 0]
	var d_mid: Vector3 = ((tri_dirs[0] + tri_dirs[1] + tri_dirs[2]) / 3.0).normalized()
	var g_mid: float = (float(tri_ground[0]) + float(tri_ground[1]) + float(tri_ground[2])) / 3.0
	var tint: Color = provider.water_tint(d_mid, t_h - g_mid)
	var murk: float = _water_murk_at(d_mid)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: Vector3 = d_mid
	var wpos: Array = [_water_vertex(tri_dirs[0], t_h), _water_vertex(tri_dirs[1], t_h), _water_vertex(tri_dirs[2], t_h)]
	# T146: UV.x = water depth above the ground at each corner (m).
	# ROUND 33: UV.y = water body murk (0 clear .. 1 bog).
	var wdep: Array = [maxf(float(surf[0]) - float(tri_ground[0]), 0.0), maxf(float(surf[1]) - float(tri_ground[1]), 0.0), maxf(float(surf[2]) - float(tri_ground[2]), 0.0)]
	for i in IcosahedralFaces.front_order(wpos[0], wpos[1], wpos[2], d_mid):
		st.set_normal(n)
		st.set_color(tint)
		st.set_uv(Vector2(wdep[i], murk))
		st.add_vertex(wpos[i])
	return [st.commit_to_arrays(), 1]


## -- raised road deck (the retired streamer's surface 3) -----------------------

func _deck_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	return m


## Build the raised cartway ribbon: a plank quad per road segment, its four
## corners seated on the walk law's own surface at each CORNER direction
## (so the ribbon conforms across the hillside under it and feet, planks and
## ground agree). The old build gave all four corners the CENTRELINE bed
## height, so on a cross-slope the 128 m ribbon floated up to 40 m above the
## ground (and cut 26 m into it): from the capitol it read as a giant pale
## flat sheet across the sky. The deck is world-space (not tile-addressed),
## so it is rebuilt whole whenever the clipmap re-centres.
func _build_deck() -> MeshInstance3D:
	if not terrain_on:
		return null
	# THE ROAD TABLE: every cartway gets its own ribbon in its own surface
	# colour -- cobble for the trade road to the capitol, packed earth for the
	# mountain trail. One mesh, one draw call, whatever the table holds.
	var specs: Array = provider.road_specs() if provider.has_method("road_specs") else []
	if specs.is_empty():
		var single = provider.road_spec()
		if single != null:
			specs = [single]
	if specs.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads: int = 0
	# The clipmap's rings beyond ring1 have 30-245 m cells, coarser than the
	# 128 m ribbon: a ribbon built on the analytic walk law there cannot follow
	# the coarse triangles and reads as a pale floating band on the horizon.
	# Draw the ribbon only inside DECK_REACH_ANG of the snapped centre; the
	# terrain's own road tint keeps the cartway painted out to the horizon.
	# Re-centred every RE_CENTER_M (150 m), so the ribbon always covers the
	# near field and the road while the player walks it.
	var reach: float = DECK_REACH_ANG
	var c: Vector3 = _center_dir if _center_dir != Vector3.ZERO else _spawn_dir()
	for spec in specs:
		if spec == null or not ("path" in spec):
			continue
		var path: PackedVector3Array = spec.path
		var bridges: PackedFloat32Array = spec.bridges
		if path.size() < 2:
			continue
		var kind: int = int(spec.get("kind")) if spec.get("kind") != null else 0
		for i in range(path.size() - 1):
			var p0: Vector3 = path[i]
			var p1: Vector3 = path[i + 1]
			var is_bridge: bool = bridges[i] > 0.4 or bridges[i + 1] > 0.4
			var seg: Vector3 = p0.cross(p1).normalized()
			if seg.length() < 0.001:
				continue
			var half: float = DECK_RIBBON_HALF
			var a0: Vector3 = p0.rotated(seg, half).normalized()
			var b0: Vector3 = p0.rotated(seg, -half).normalized()
			var a1: Vector3 = p1.rotated(seg, half).normalized()
			var b1: Vector3 = p1.rotated(seg, -half).normalized()
			# Cull by the quad's OWN corners: a segment whose centreline is
			# inside the reach can still throw a 64 m-wide edge past it, so a
			# quad is kept only when ALL FOUR corners sit inside the fine reach.
			if a0.angle_to(c) > reach or b0.angle_to(c) > reach \
					or a1.angle_to(c) > reach or b1.angle_to(c) > reach:
				continue
			var va0: Vector3 = a0 * (radius + draw_lift + walk_surface_h(a0) + DECK_LIFT)
			var vb0: Vector3 = b0 * (radius + draw_lift + walk_surface_h(b0) + DECK_LIFT)
			var va1: Vector3 = a1 * (radius + draw_lift + walk_surface_h(a1) + DECK_LIFT)
			var vb1: Vector3 = b1 * (radius + draw_lift + walk_surface_h(b1) + DECK_LIFT)
			var mid: Vector3 = ((a0 + b0 + a1 + b1) * 0.25).normalized()
			var col: Color = TerrainGen.road_tint(kind, 1.0 if is_bridge else 0.0)
			if is_bridge:
				col = col.lightened(0.12)
			for tri in [[va0, vb0, va1], [vb0, vb1, va1]]:
				for ord_i in IcosahedralFaces.front_order(tri[0], tri[1], tri[2], mid):
					st.set_normal(mid)
					st.set_color(col)
					st.add_vertex(tri[ord_i])
			quads += 1
	if quads == 0:
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	var mi := MeshInstance3D.new()
	mi.name = "ClipmapDeck"
	mi.mesh = mesh
	mi.set_surface_override_material(0, _deck_material())
	return mi



## Rebuild the world-space deck under the clipmap root (called after a cold
## build). Idempotent: replaces the previous deck node.
func _install_deck() -> void:
	if _deck_mesh != null and is_instance_valid(_deck_mesh):
		_deck_mesh.queue_free()
	_deck_mesh = null
	var mi: MeshInstance3D = _build_deck()
	if mi != null and _root != null:
		_root.add_child(mi)
		_deck_mesh = mi


## -- web terrain streaming (#342) --------------------------------------
## The 14 half-megabyte terrain tiles are the pck's largest content and are
## EXCLUDED from the web pack; they stream from the terrain Function
## (functions/game/terrain.js -> R2 -> bundled dist/game/terrain fallback).
## The arrays build asynchronously; the material draws the unbound (flat)
## fallback until they land, and a failed fetch leaves that fallback in place
## (fail-safe -- no boot crash). Native never takes this path.
func _bind_skin_array_web(uname: String, slots: Array, normal_map: bool) -> void:
	var images: Array[Image] = []
	var suffix: String = "_n" if normal_map else ""
	for slot in slots:
		var img: Image = await _fetch_terrain_tile(str(slot), suffix)
		if img == null:
			return
		images.append(img)
	if images.size() != slots.size() or _skin_mat == null or _root == null or not _root.is_inside_tree():
		return
	var arr := build_skin_array(images)
	if arr == null:
		return
	_skin_mat.set_shader_parameter(uname, arr)


func _bind_skin_texture_web(uname: String, path: String) -> void:
	var base: String = path.get_file().get_basename()
	var suffix: String = "_n" if base.ends_with("_n") else ""
	var slot: String = base.substr(0, base.length() - suffix.length())
	var img: Image = await _fetch_terrain_tile(slot, suffix)
	if img == null or _skin_mat == null or _root == null or not _root.is_inside_tree():
		return
	if not img.has_mipmaps():
		img.generate_mipmaps()
	_skin_mat.set_shader_parameter(uname, ImageTexture.create_from_image(img))


## One terrain tile over the wire: <origin>/game/terrain?tile=<slot><suffix>.
## Decoded to RGBA8, or null on any failure (the caller keeps the unbound
## fallback).
##
## THE ABSOLUTE-URL LAW (found in a live web frame, 2026-12-23): HTTPRequest
## refuses a bare path with ERR_INVALID_PARAMETER (31, "Error parsing URL")
## before any request leaves the page. Every tile fetch returned null, the
## skin arrays were never bound, and the web ground drew as a pale flat
## sheet. The web path prefixes window.location.origin (_web_origin).
##
## NO TIMEOUT: the same live frame measured ~9 s for one 600 KB tile while
## the page ran at ~1 fps, so the old 20 s timeout (RESULT_TIMEOUT, 13)
## expired before the engine polled a response the browser had already
## received. A slow client waits for its tiles instead of dropping them.
func _fetch_terrain_tile(slot: String, suffix: String) -> Image:
	if _root == null or not _root.is_inside_tree():
		return null
	var url: String = terrain_tile_url("%s%s" % [slot, suffix], _web_origin())
	var http := HTTPRequest.new()
	http.timeout = 0.0
	_root.add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return null
	var resp: Array = await http.request_completed
	http.queue_free()
	if int(resp[0]) != HTTPRequest.RESULT_SUCCESS or int(resp[1]) != 200:
		return null
	var bytes = resp[3]
	if not (bytes is PackedByteArray):
		return null
	return decode_terrain_png(bytes)


## The absolute tile URL a web fetch must use: <origin>/game/terrain?tile=<tile>.
## `origin` is window.location.origin (scheme + host); a trailing slash is
## trimmed. Static so a headless test pins the law.
static func terrain_tile_url(tile: String, origin: String) -> String:
	var base: String = origin.strip_edges().rstrip("/")
	return "%s/game/terrain?tile=%s" % [base, tile]


## The page origin on web (the scheme + host HTTPRequest needs); "" off-web.
func _web_origin() -> String:
	if not OS.has_feature("web"):
		return ""
	var o = JavaScriptBridge.eval("window.location.origin", true)
	return str(o) if o != null else ""


## Decode a served terrain PNG (the exact bytes the Function returns) into a
## runtime RGBA8 Image. Static so a test can drive the real path headlessly.
static func decode_terrain_png(bytes: PackedByteArray) -> Image:
	if bytes == null or bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


## Build the Texture2DArray the skin shader samples, minting the runtime mip
## chain (the shipped texture carries none). Static so the build is testable.
static func build_skin_array(images: Array[Image]) -> Texture2DArray:
	if images.is_empty():
		return null
	for img in images:
		if img == null:
			return null
		if not img.has_mipmaps():
			img.generate_mipmaps()
	var arr := Texture2DArray.new()
	if arr.create_from_images(images) != OK:
		return null
	return arr
