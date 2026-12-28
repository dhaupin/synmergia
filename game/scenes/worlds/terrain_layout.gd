## TerrainLayout -- the authored world layout anchors (R6 module split).
##
## Extracted verbatim from `scenes/worlds/terrain_gen.gd` with NO behaviour
## change: pure functions of the spawn frame that place the authored pieces
## of the world -- the cove axis / bearing / shelf profile / waterline, the
## capitol flat constants, the pier law and its detail anchor, the Sun Pans
## atoll direction and climate factor, and the capitol strand direction.
##
## `terrain_gen.gd` keeps the public facade: every constant is re-exported
## (`const X = TerrainLayout.X`) and every function has a thin static wrapper
## (`TerrainGen.foo(...) -> TerrainLayout.foo(...)`), so every caller in the
## game and the tests is unchanged. Nothing here reads terrain_gen.gd: the
## module depends only on `icosahedral_faces.gd` (preloaded inline, as the
## original function did).
extends RefCounted

const COVE_BEARING_DEG: float = 90.0
const COVE_HALF_WIDTH: float = 0.15
const CAPITOL_FLAT_IN_ANG: float = 0.043
const CAPITOL_FLAT_OUT_ANG: float = 0.055
const CAPITOL_BASE_LIFT: float = 22.0
const COVE_FLOOR_DROP: float = 8.0
## THE STRAND'S FIXED COLOR-NOISE SALT: authored features do not roll
## with the world seed (the cove is one authored coast, not biome).
const COVE_SALT: int = 733
## THE COVE SHELF (the harbor waterline pass): outside the capitol flat the
## authored coast is a real shelf, not a cliff. The old law lerped the ~88 m
## natural ground straight to the bay floor over 0.006 rad (~120 m), which
## built a wall at the flat rim and left no shore a dock could stand on.
## Now the bench rim (sea + 22) slopes down a grass bank to a flat dry
## strand, the strand crosses the sea line on a narrow beach, and the
## shallow seabed falls to the cove floor. The harbor dock and the ferry
## pier sit on this strand; the clipmap detail patch (see
## `detail_anchors()`) draws it at 6 m cells so the drawn waterline is the
## walked waterline.
const COVE_BANK_OUT_ANG: float = 0.0585     # ~70 m bank: strand edge (1170 m)
const COVE_STRAND_LIFT: float = 0.9         # dry strand height above the sea
const COVE_STRAND_OUT_ANG: float = 0.0592   # ~14 m flat strand: beach starts
const COVE_BEACH_OUT_ANG: float = 0.0604    # ~24 m beach: sea line ~mid-way
const COVE_BEACH_DROP: float = 1.6          # depth below sea at the beach foot
const COVE_SEABED_OUT_ANG: float = 0.0660   # ~112 m shallow shelf to the floor
## THE COVE DETAIL ANCHOR (the clipmap LOD pass): the shelf rectangle in
## the cove tangent frame (metres of arc from the anchor), the fine cell
## size, and the coarse margin that conforms to the base clipmap so no
## seam shows. The clipmap gates this to planet-scale worlds.
const COVE_LOD_ANCHOR_ANG: float = 0.0600   # 1200 m down the cove bearing
const COVE_LOD_CELL_M: float = 6.0
const COVE_LOD_HALF_X_M: float = 144.0
const COVE_LOD_Z_LO_M: float = -150.0
const COVE_LOD_Z_HI_M: float = 150.0
const COVE_LOD_MARGIN_M: float = 120.0
const COVE_LOD_MARGIN_CELLS: int = 2
## THE VILLAGE HILLSIDE (the owner's overlook read): the boot plaza
## benches up so the starter village reads "grassy hillside
## overlooking the capitol + coast" -- the plaza at 28 m sits above
## the capitol bench (sea+22) and the cove water, with the ring
## range 5+ km behind it. The plaza-flat + apron laws ride the same
## constant (ramps relaw), so the boot ground stays exact under the
## taller bench.
const VILLAGE_HILLSIDE_LIFT: float = 19.0  # plaza = VILLAGE..+SPAWN height

## THE CAPITOL PLAZA ANCHOR: the cove's far rim, 1.03 km from the
## boot on the same strand read. THIS is the Novo Concord city
## bearing (the "one of those is the Novo Concord Federation city",
## 2026-10-14); the plaza laws below turf it flat for the build.
## The spawn shore: guaranteed land + a flattened build/walk plaza.
const SPAWN_CENTER: Vector3 = Vector3(1.0, 0.0, 0.0)
## THE COVE AXIS (AUTHORED STAND UNIT): the strand's center bearing,
## tangent-plane placed at the capitol flat's mid ring (0.049 rad =
## ~980 m). Pure function of the spawn plaza's boot frame.
static func cove_axis() -> Vector3:
	var mid: float = 0.5 * (CAPITOL_FLAT_IN_ANG + CAPITOL_FLAT_OUT_ANG)
	return cove_bearing_dir(COVE_BEARING_DEG, mid)

## ONE bearing from the spawn frame, at an exact arc reach: the great-circle
## step the cove anchor, the harbor seat and the capitol pier all read. The
## old copies added a normalized tangent offset (not an arc), which drifted
## on non-20 km worlds; this owner keeps one step law.
static func cove_bearing_dir(bearing_deg: float, reach_rad: float) -> Vector3:
	var east: Vector3 = Vector3(0, 1, 0).cross(SPAWN_CENTER).normalized()
	var north: Vector3 = SPAWN_CENTER.cross(east).normalized()
	var rad: float = deg_to_rad(bearing_deg)
	var tangent: Vector3 = (east * cos(rad) + north * sin(rad)).normalized()
	return (SPAWN_CENTER * cos(reach_rad) + tangent * sin(reach_rad)).normalized()

## THE COVE SHELF PROFILE: the authored ground height (metres above the base
## sphere) at `ang` radians from spawn on the cove strand, for the full
## cove window. It matches the capitol flat exactly at its rim
## (CAPITOL_FLAT_OUT_ANG) and never returns the natural hillside: the
## bank, strand, beach and seabed are one continuous authored shape.
static func cove_shelf_h(ang: float, sea: float) -> float:
	if ang <= CAPITOL_FLAT_OUT_ANG:
		return sea + CAPITOL_BASE_LIFT
	if ang < COVE_BANK_OUT_ANG:
		return lerpf(sea + CAPITOL_BASE_LIFT, sea + COVE_STRAND_LIFT,
			smoothstep(CAPITOL_FLAT_OUT_ANG, COVE_BANK_OUT_ANG, ang))
	if ang < COVE_STRAND_OUT_ANG:
		return sea + COVE_STRAND_LIFT
	if ang < COVE_BEACH_OUT_ANG:
		return lerpf(sea + COVE_STRAND_LIFT, sea - COVE_BEACH_DROP,
			smoothstep(COVE_STRAND_OUT_ANG, COVE_BEACH_OUT_ANG, ang))
	if ang < COVE_SEABED_OUT_ANG:
		return lerpf(sea - COVE_BEACH_DROP, sea - COVE_FLOOR_DROP,
			smoothstep(COVE_BEACH_OUT_ANG, COVE_SEABED_OUT_ANG, ang))
	return sea - COVE_FLOOR_DROP

## THE COVE WATERLINE: the reach (radians from spawn) where the shelf profile
## crosses the sea line on the cove bearing. One owner for the gates, the
## pier length and any future coastal placement.
static func cove_waterline_ang(sea: float) -> float:
	var lo: float = COVE_STRAND_OUT_ANG
	var hi: float = COVE_BEACH_OUT_ANG
	for _i in range(40):
		var mid: float = 0.5 * (lo + hi)
		if cove_shelf_h(mid, sea) > sea:
			lo = mid
		else:
			hi = mid
	return 0.5 * (lo + hi)

## THE CAPITOL PIER LAW (one owner: the pier builder, the ferry's berth
## lane and the pier beacon all read it). The pier walks seaward along the
## cove bearing from the dry strand across the waterline: six 7.2 m planks
## (PIER_STEP_ANG at the canon radius), then the landing head. The old law
## rotated the plaza dir around the south axis, which walked INLAND onto
## the dry flat. Deck top rides PIER_DECK_CLEAR above the sea where the
## water is under it (level boards over the bay) and 0.14 m above the
## ground where the strand is higher.
const PIER_START_ANG: float = 0.0590
const PIER_STEP_ANG: float = 0.00036
const PIER_PLANK_COUNT: int = 6
const PIER_PLANK_LEN_M: float = 6.6
const PIER_HEAD_HALF_ANG: float = 0.000105
const PIER_DECK_CLEAR: float = 1.125
const PIER_BERTH_SIDE_ANG: float = 0.00024


static func pier_plank_dirs() -> Array:
	var out: Array = []
	for i in range(PIER_PLANK_COUNT):
		out.append(cove_bearing_dir(COVE_BEARING_DEG,
			PIER_START_ANG + PIER_STEP_ANG * (float(i) + 0.5)))
	return out


static func pier_head_dir() -> Vector3:
	return cove_bearing_dir(COVE_BEARING_DEG,
		PIER_START_ANG + PIER_STEP_ANG * float(PIER_PLANK_COUNT) + PIER_HEAD_HALF_ANG)


## The ferry berths ALONGSIDE the pier head (not on top of it): one lateral
## step toward the harbor dock side (increasing bearing).
static func pier_berth_dir() -> Vector3:
	var head: Vector3 = pier_head_dir()
	var lateral: Vector3 = SPAWN_CENTER.cross(head).normalized()
	return (head + lateral * sin(PIER_BERTH_SIDE_ANG)).normalized()


## THE DETAIL ANCHORS (the clipmap's LOD seam): a world names the authored
## regions its coarse ring ladder must refine. The clipmap skips its base
## triangles inside each core rectangle and draws the high-detail patch
## from the same provider law there, so the drawn shoreline matches the
## walk law metre for metre. Default: none (a world with no authored shelf).
static func detail_anchors() -> Array:
	return [{
		"dir": cove_bearing_dir(COVE_BEARING_DEG, COVE_LOD_ANCHOR_ANG),
		"cell_m": COVE_LOD_CELL_M,
		"core_x": COVE_LOD_HALF_X_M,
		"core_z": Vector2(COVE_LOD_Z_LO_M, COVE_LOD_Z_HI_M),
		"margin_m": COVE_LOD_MARGIN_M,
		"margin_cells": COVE_LOD_MARGIN_CELLS,
	}]

## THE SUN PANS (v11, the authored desert atoll): the water law never
## co-locates hot+dry on this seed (the globe scan measured ZERO
## desert bands), so the desert rides an AUTHORED feature: a small
## volcanic atoll on the face-12 bearing (the scan's warmest deep-
## ocean face: t=0.65, m=0.62, barely any land). The land dome + the
## climate pocket resolve DESERT at the core; the fade rings out
## through the dry ladder to the wetter coast -- desert -> savanna ->
## shore, all riding the existing dressing laws (straw tints, shells,
## wrack, ore). Pure functions of the direction: mesh, walk, biome,
## and dressing all read the same law. GM discovery: far-side ocean
## bearing, glide-reachable from the homeland islands.
const SUN_PANS_HEAT: float = 0.08   # the volcanic lift over face-12's base heat
const SUN_PANS_DRY: float = 0.48    # the pans wring the air out
const SUN_PANS_ANG: float = 0.028   # ~560 m island radius at the planet scale

static func sun_pans_dir() -> Vector3:
	return preload("res://core/frame/math/icosahedral_faces.gd").face_center(12).normalized()

## The pans' climate factor (0..1): 1 on the pan core, smoothstep
## falloff to the beach rim.
static func sun_pans_factor(d: Vector3) -> float:
	var ang: float = d.normalized().angle_to(sun_pans_dir())
	if ang >= SUN_PANS_ANG:
		return 0.0
	var t: float = 1.0 - ang / SUN_PANS_ANG
	return 1.0 if t >= 0.7 else smoothstep(0.0, 0.7, t)

## The pans' LAND dome (0..1): the same plateau-then-coast law the
## homeland dome uses, so the noise carve keeps a coast and the skirt
## floor keeps the ring dry.
static func _sun_pans_island(d: Vector3) -> float:
	var ang: float = d.normalized().angle_to(sun_pans_dir())
	if ang >= SUN_PANS_ANG:
		return 0.0
	var t: float = ang / SUN_PANS_ANG
	return 1.0 if t <= 0.55 else smoothstep(1.0, 0.55, t)

## THE CAPITOL PLAZA DIRECTION: the city strand anchor ON the flat
## ring (the monolith + city props ride it).
static func capitol_dir() -> Vector3:
	return cove_axis()
