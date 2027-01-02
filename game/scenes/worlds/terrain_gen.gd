## TerrainGen - SeedChain-driven deterministic per-face chunk content
## (prd-spherical-mvp.md S7 + the terrain arc). The world PRD's seed
## law: same seed + ruleset version = same world. Rock/boulder specs
## and terrain heights for a face derive ONLY from (world seed, face
## id, RULESET_VERSION) via SeedChain.derive_seed -- never from time,
## order, or locality.
##
## v2 TERRAIN ARC: the planet gains a seeded heightfield -- one large
## continent (the starting continent, spawn on its shore), rolling
## hills, inland mountains, a mountain lake, an offshore island
## plateau (the ferry destination), and an ocean floor below the sea
## line. Everything is a PURE FUNCTION of direction + seed:
##   terrain_height(dir, seed)  -- the ground law
##   walk_height(dir, seed, face, R, terrain_on) -- what the walker
##     rides: terrain (when on) + small-rock walk-over caps. Boulders
##     are NOT in the provider: they are big enough to block (their
##     PropCollider carries that) and the climb law's mantle raycast
##     reads their top from the collider itself.
##
## Also owns the walk-over height provider: small rock tops raise the
## player's radial snap height so colliders decorate, not block.
## v3 CLIMATE ARC (prd-terrain.md): pure climate fields on the same
## seed discipline -- temperature (latitude band + altitude lapse +
## noise), moisture (octave noise shaped by land mass), and the biome
## resolution law (discrete id + smooth blend weights for rendering).
## Hydrology (slice 3) now joins as a FIRST-CLASS height-independent
## law: standing water can sit at ANY elevation (a mountain lake is
## legal), carried by a water-table field -- not by pushing terrain
## down to one global sea shell. Rivers are carved polylines in the
## law itself (data, not nodes). RefCounted static helper (preloaded
## by the retired terrain streamer).
extends RefCounted

const SeedChain = preload("res://core/frame/kv/seed_chain.gd")
const Faces = preload("res://core/frame/math/icosahedral_faces.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const LRU_CACHE = preload("res://core/frame/kv/lru_cache.gd")
const SECTOR_CACHE = preload("res://core/frame/kv/sector_cache.gd")
## R6 module split: the authored world layout anchors (cove axis/bearing/
## shelf/waterline, capitol flat, pier law, detail anchors, sun pans atoll)
## live in terrain_layout.gd; this file keeps the TerrainGen.* facade.
const TerrainLayout = preload("res://scenes/worlds/terrain_layout.gd")

## THE CANONICAL CACHE SYSTEM (frame/kv/sector_cache.gd): all five
## statics below ride the one seeded quantized-sector primitive --
## a String key of (2048-quantized dir, seed hex) backed by an O(1)
## LRUCache, so bounds EVICT the least-recently-used sector instead
## of clearing the class wholesale (multi-world hot swaps keep the
## hot set; nothing but a reinstall flushes anything). Defaults keep
## the legacy 524288-entry law.
static var _height_cache = SECTOR_CACHE.new()
static var _water_surface_cache = SECTOR_CACHE.new()
static var _blend_cache = SECTOR_CACHE.new()
static var _channel_cache = SECTOR_CACHE.new()
static var _crag_cache = SECTOR_CACHE.new()
static var _river_spec_cache = LRU_CACHE.new(8)
## LANE-H2 CARVED-HEIGHT MEMO: terrain_height_carved in its default
## mode is a pure function of (dir sector, seed) -- base field, lake
## carve, river channel, road override all read only pure per-(dir,
## seed) laws. Measured ~207k calls per level-6 build, ~24 us each;
## only the inner _terrain_height_base was memoized, so the carve /
## channel / road legs re-ran every call. This caches the FULL carved
## height. The non-default modes ("_raw", "_noroad") stay uncached
## (they are the pathing law's own read, and the road seam hashes
## them).
static var _carved_cache = SECTOR_CACHE.new()

## GROUND-SAMPLE MEMO (the fused-sample refactor, labs/prd-ground-sample.md).
## Stage 1: one GroundSample per quantized direction, built by calling the
## existing sub-laws (so it is trivially bit-identical) and memoized together.
## Stage 2 rewires the public entry points to read THIS struct instead of
## re-deriving; Stage 3 collapses the per-field caches into this one.
static var _ground_cache = SECTOR_CACHE.new()

## SHRINK-THE-LAW MEMOS (labs/prd-ground-sample.md 6c): the fused
## sample re-enters these PURE shape/noise laws several times per
## vertex (measured: _land_mass 5x, _hydro_gates 2.4x,
## climate_moisture_field 2.3x -- 35.8 _vnoise calls per sample for
## only 20 distinct (salt,freq) pairs). Memoizing them by the sector
## key law is bit-identical (a pure function of (dir, seed)) and cuts
## the redundant cold derivation.
static var _land_cache = SECTOR_CACHE.new()
static var _coast_cache = SECTOR_CACHE.new()
static var _gates_cache = SECTOR_CACHE.new()
static var _moist_field_cache = SECTOR_CACHE.new()

## Bump to invalidate all derived content deliberately. v2: the
## heightfield + boulders join the world (all rocks/trees re-derive).
## v3: climate + hydrology join (biome ids/weights re-derive; the
## height law stays BIT-IDENTICAL -- see the v3 contract below).
## v4: THE VISIBILITY DENSITY RAISE (the play-day report measured
## tests/probe_prop_density.gd: the nearest prop to the boot was
## ~6.4 km over a ~251 km2 face): scatter counts now carry the face's
## real geometry (rock specs 6..10, boulders 2..3, tree site ladder
## in the retired streamer's _spawn_trees). Prop content re-derives; the
## height law is BIT-IDENTICAL through the v3->v4 move.
const RULESET_VERSION: String = "terrain_v7"

## Project default world seed (dev). Shards override per-shard later.
const DEFAULT_WORLD_SEED: String = "saltcrown-isle-4"
const WORLD_SEED_SETTING: String = "synmergia/world/seed"

## Base rock size (meters) before per-rock scale. ROCK_EMBED is how
## deep the rock sphere's center sits above the base surface; the
## visible top is therefore ROCK_EMBED + ROCK_RADIUS*scale above it,
## which the walk-over cap height matches exactly.
const ROCK_RADIUS: float = 1.2
const ROCK_EMBED: float = 0.3

## -- BIODIVERSITY LEG (v7) --------------------------------------------
## TREE SPECIES LAW (v7). Species codes -- NEVER renumber (sites may
## carry these into derived content). The biome at the tree SITE picks
## one via species_at(); the retired streamer's twin tree builders (sync node
## path + batched MultiMesh path) read the SAME code, so a promoted
## face and its far-face twin show the same tree.
class TreeSpecies:
	const BROADLEAF: int = 0   # the v4 default (trunk cylinder + canopy sphere)
	const CONIFER: int = 1     # taiga/alpine-meadow: stacked cone crown
	const ACACIA: int = 2      # savanna: flat-topped umbrella canopy
	const PALM: int = 3        # shore (warm): bare trunk + frond rosette
	const MANGROVE: int = 4    # swamp: dark mass on stilted root
	const DEAD_SNAG: int = 5   # badlands/tundra/steppe: bare gray snag
	const BAOBAB: int = 6      # savanna rare: fat bottle trunk

## The species pick (PURE, cached on the sector primitive -- one read
## per tree site). Biome -> species ladder with a seeded twist so two
## trees in the same biome still vary (savanna's acacia/baobab mix).
static var _species_cache = SECTOR_CACHE.new()
static func tree_species_at(dir: Vector3, world_seed: PackedByteArray) -> int:
	var cached = _species_cache.get_value(dir, world_seed)
	if cached != null:
		return int(cached)
	var bid: int = climate_biome_id(dir, world_seed)
	var t: float = climate_temperature(dir, world_seed)
	var salt: int = _seed_salt(world_seed, "tree_species")
	var acc: int = salt
	var q: Vector3i = Vector3i(int(dir.x * 4096.0), int(dir.y * 4096.0), int(dir.z * 4096.0))
	acc = (acc * 131 + absi(q.x) + absi(q.y) * 7 + absi(q.z) * 13) % 9007199254740991
	var roll: float = float(acc % 1000) / 1000.0
	var sp: int = TreeSpecies.BROADLEAF
	match bid:
		BiomeId.TAIGA:
			sp = TreeSpecies.CONIFER
		BiomeId.ALPINE_MEADOW:
			sp = TreeSpecies.CONIFER if roll < 0.7 else TreeSpecies.BROADLEAF
		BiomeId.SAVANNA:
			sp = TreeSpecies.ACACIA if roll < 0.8 else TreeSpecies.BAOBAB
		BiomeId.SHORE:
			sp = TreeSpecies.PALM if t > 0.55 else TreeSpecies.BROADLEAF
		BiomeId.SWAMP:
			sp = TreeSpecies.MANGROVE if roll < 0.75 else TreeSpecies.BROADLEAF
		BiomeId.BADLANDS, BiomeId.TUNDRA, BiomeId.STEPPE:
			sp = TreeSpecies.DEAD_SNAG if roll < 0.5 else TreeSpecies.BROADLEAF
		_:
			sp = TreeSpecies.BROADLEAF
	_species_cache.set_value(dir, world_seed, sp)
	return sp

## -- Terrain arc constants (planet-scale law; all heights in meters) --
## Hard ceiling on the ground law: nothing grows above this.
## THE RANGE RETUNE + SNOW-CAP BUMP: MOUNTAIN_AMP feeds BOTH mountain
## streams (the seed-anisotropic far chain below + the HOME-ANCHORED
## ring range, sampled in the SPAWN frame). The ~520 m climb through
## the ring ramp keeps ~3.5 m/law-step (under the 4 m continuity
## bound); TERRAIN_MAX 560 roofs the bump (snow-line summits legal at
## ~380+ m on the equator).
const MOUNTAIN_AMP: float = 1000.0
const RING_R0: float = 0.26
const RING_R1: float = 0.46
const RING_R2: float = 0.74
const RING_T_LO: float = 0.35
const RING_T_HI: float = 0.55
## THE HOMELAND PLAINS LAW: inside this angle of the boot the hot
## dry/tropical bands yield to GRASSLAND (temperate coastal starter
## plains by the town; water/shore/swamp laws outrank as always).
## v4 VISIBILITY EXTENSION (the density raise, the play-day report
## measured by tests/bench_site_deriv.gd + tests/probe_prop_density.gd):
## at 0.12 rad (2.4 km) the "starter plains" belt was SMALLER than the
## boot's own face corner -- the ground 3-10 km out resolved by raw
## latitude heat (desert/steppe/savanna bands), so the site-level
## species law drew no tree far or near and the plains read bare.
## 0.30 rad = ~6 km keeps the belt a real starter plains (the village,
## the boot, and the visible meadow country), while the dome edge
## (0.70 rad) still carries the authored variety bands.
const HOMELAND_PLAINS_ANG: float = 0.30
## Hard ceiling on the ground law: nothing grows above this.
const TERRAIN_MAX: float = 560.0
## The sea line above the base surface. Per-seed in a narrow band so
## shorelines shift between worlds but the shelf law holds.
const SEA_LEVEL_MIN: float = 4.0
const SEA_LEVEL_SPAN: float = 3.0
## Ocean floor depth range below the sea line (the swimmable shelf).
const OCEAN_DEPTH_MIN: float = 9.0
## SHALLOW-WATER SHELF: ocean water shallower than this reads SHELF, deeper
## reads DEEP. Measured on the shipped seed (24k-sample scan): the ocean
## floor spans 4.5 .. 20 m, so the old OCEAN_DEPTH_MIN * 0.5 (4.5 m) line
## selected NOTHING -- OCEAN_SHELF was dead content. 9 m puts the ring tight
## to the coasts (13% of the ocean) and still leaves the abyss (87%) DEEP.
## Pinned by test_biome_reachability.
const OCEAN_SHELF_DEPTH: float = 9.0
const OCEAN_DEPTH_SPAN: float = 6.0
## THE POLAR CAPS (v12, the "real planet" law): two authored ice/snow
## landmasses at the top and bottom of the sphere, like a real planet.
## The natural land band (`_land_mass`'s latitude gate) zeroes land above
## ~45 deg, so the poles resolve as open sea; this cap overrides that with
## a plateau-then-coast dome around each pole, paying the SAME max-law the
## homeland dome and the Sun Pans atoll pay (noise still carves the coast,
## the skirt floor keeps the ring dry). The temperature law already reads
## the poles as the coldest place on the sphere (lat 90 -> t = 0), so the
## cap resolves the freeze ladder (TUNDRA / ALPINE) and the vertex snowline
## tints it white -- ice/snow land with no new biome id. Symmetric across
## both poles (absf(d.y)), so the north/south compass + map law is
## untouched (the poles were "TBA" only because an early polar treatment
## broke the map's lat sign -- fixed since by the shared lat_lon_to_uv law).
## POLAR_CAP_ANG 0.34 rad ~ 6.8 km cap radius at the 20 km planet scale.
const POLAR_CAP_ANG: float = 0.34
## THE POLAR RELIEF: a masked mountain stream on the caps so the ice
## reads as broken country (ridges + peaks), not a flat white pancake.
## Lower than MOUNTAIN_AMP (1000) -- these are ice sheets, not the home
## range; the snowline already tints the whole cap white.
const POLAR_RELIEF_AMP: float = 420.0
## The mountain lake: direction (unit), angular radius, and how far
## its surface sits below the sea line (mountain bowls drain low).
const LAKE_CENTER: Vector3 = Vector3(0.28, 0.26, 0.92)
const LAKE_RADIUS_ANG: float = 0.055
const LAKE_DROP: float = 7.5
## The island: direction (unit) and plateau height. It rises from the
## ocean floor as a steep-sided volcanic plateau -- the ferry's
## destination. Placed OFFSHORE: lat 60, lon 90 = 1.57 rad from the
## spawn, beyond the continent plateau (1.2 rad) out on the coastal
## shelf -- an island in the sea, with the moat (below) cutting the
## channel the ferry owns. Angular reach 0.012 rad = a 240 m-radius
## island at the 20 km planet scale.
## THE AUTHORED STRAIT (turn 14, the starter-vista proto): the ferry
## island moved INTO the homeland's sea front - yes at the coast
## within the dome's falloff, so the moat law deliberately cuts the
## crossing between the village harbor and the island.
const ISLAND_CENTER: Vector3 = Vector3(0.866, 0.0, 0.5)
const ISLAND_ANGULAR_REACH: float = 0.012
const ISLAND_PLATEAU: float = 20.0
## THE BOOT COVE (2026-10-14, the owner's vista law: "grass hillside,
## the capitol city + coastline ~1 km out; mountains way off behind").
## An authored sea notch + shelf-city strand cut INTO the homeland's
## own plain, on the south bearing (COVE_BEARING_DEG in the spawn
## tangent frame):
##   - the CAPITOL CITY FLAT: grassland turf at sea + 22 m riding the
##     flat ring 0.86..1.1 km from the boot - the city basin clears
##     the boot's low-eye horizon (~654 m on the flats), so the
##     monolith + city skyline are VISIBLE from the spawn plaza over
##     the water;
##   - the COVE SEA: from the flat's outer rim out to the homeland
##     reach, the water cut opens - the coastline reads ~1.1 km off;
##   - the boot plaza + dry apron keep their own ground outside the
##     bearing window, so the W4 boot-dry law survives untouched;
##   - the ring range lives untouched all around at 5.2..14.8 km, so
##     the turn-around vista reads the mountain band kilometers off.
## The ferry island + strait moat law is untouched: the island keeps
## its own sea front and bearing.
## THE COVE / CAPITOL FLAT constants: defined in terrain_layout.gd (R6
## extraction); re-exported here so TerrainGen.<NAME> callers are unchanged.
const COVE_BEARING_DEG: float = TerrainLayout.COVE_BEARING_DEG
const COVE_HALF_WIDTH: float = TerrainLayout.COVE_HALF_WIDTH
const CAPITOL_FLAT_IN_ANG: float = TerrainLayout.CAPITOL_FLAT_IN_ANG
const CAPITOL_FLAT_OUT_ANG: float = TerrainLayout.CAPITOL_FLAT_OUT_ANG
const CAPITOL_BASE_LIFT: float = TerrainLayout.CAPITOL_BASE_LIFT
const COVE_FLOOR_DROP: float = TerrainLayout.COVE_FLOOR_DROP
## THE STRAND'S FIXED COLOR-NOISE SALT: authored features do not roll
## with the world seed (the cove is one authored coast, not biome).
## Defined in terrain_layout.gd; re-exported for TerrainGen.COVE_SALT.
const COVE_SALT: int = TerrainLayout.COVE_SALT
## THE COVE SHELF / COVE DETAIL ANCHOR constants: defined in
## terrain_layout.gd (R6 extraction); re-exported here so
## TerrainGen.<NAME> callers keep working.
const COVE_BANK_OUT_ANG: float = TerrainLayout.COVE_BANK_OUT_ANG
const COVE_STRAND_LIFT: float = TerrainLayout.COVE_STRAND_LIFT
const COVE_STRAND_OUT_ANG: float = TerrainLayout.COVE_STRAND_OUT_ANG
const COVE_BEACH_OUT_ANG: float = TerrainLayout.COVE_BEACH_OUT_ANG
const COVE_BEACH_DROP: float = TerrainLayout.COVE_BEACH_DROP
const COVE_SEABED_OUT_ANG: float = TerrainLayout.COVE_SEABED_OUT_ANG
const COVE_LOD_ANCHOR_ANG: float = TerrainLayout.COVE_LOD_ANCHOR_ANG
const COVE_LOD_CELL_M: float = TerrainLayout.COVE_LOD_CELL_M
const COVE_LOD_HALF_X_M: float = TerrainLayout.COVE_LOD_HALF_X_M
const COVE_LOD_Z_LO_M: float = TerrainLayout.COVE_LOD_Z_LO_M
const COVE_LOD_Z_HI_M: float = TerrainLayout.COVE_LOD_Z_HI_M
const COVE_LOD_MARGIN_M: float = TerrainLayout.COVE_LOD_MARGIN_M
const COVE_LOD_MARGIN_CELLS: int = TerrainLayout.COVE_LOD_MARGIN_CELLS
## THE VILLAGE HILLSIDE constant: defined in terrain_layout.gd (R6
## extraction); re-exported here so TerrainGen.<NAME> callers are unchanged.
const VILLAGE_HILLSIDE_LIFT: float = TerrainLayout.VILLAGE_HILLSIDE_LIFT

## THE CAPITOL PLAZA ANCHOR: the cove's far rim, 1.03 km from the
## boot on the same strand read. THIS is the Novo Concord city
## bearing (the "one of those is the Novo Concord Federation city",
## 2026-10-14); the plaza laws below turf it flat for the build.
## The spawn shore: guaranteed land + a flattened build/walk plaza.
## Defined in terrain_layout.gd; re-exported so TerrainGen.SPAWN_CENTER
## (and every facade call below) is unchanged.
const SPAWN_CENTER: Vector3 = TerrainLayout.SPAWN_CENTER

## THE DROWNED CAUSEWAY MARSH BASIN (round 31): the swamp seat's own
## local hydrology. The site resolves SWAMP but the global hydrology is dry
## there, so the marsh stood in temperate meadow on a grey slab. This basin
## is authored ONLY around the landmark direction: a mud bank tongue under
## the abutment, a shallow pond around the open span, and a gated standing
## water surface (hydro_water_surface) that the clipmap sheet and the
## splat wetness read. Same dir the landmark row uses; 1 m = 1/20000 dir.
const SWAMP_SITE_DIR: Vector3 = Vector3(0.927186, 0.363125, -0.092008)
## Emberreach Arch seat; the high ridge behind it is where coarse rings let
## provider scatter float (ROUND 31).
const BADLANDS_ARCH_SITE_DIR: Vector3 = Vector3(0.923262, 0.311513, -0.224825)
const SWAMP_SITE_RADIUS_M: float = 48.0
const SWAMP_SITE_WATER_DROP: float = 0.26
const SWAMP_SITE_BED_DROP: float = 0.92
const SWAMP_SITE_BANK_RISE: float = 0.32

static func cove_axis() -> Vector3:
	return TerrainLayout.cove_axis()

static func cove_bearing_dir(bearing_deg: float, reach_rad: float) -> Vector3:
	return TerrainLayout.cove_bearing_dir(bearing_deg, reach_rad)

static func cove_shelf_h(ang: float, sea: float) -> float:
	return TerrainLayout.cove_shelf_h(ang, sea)

static func cove_waterline_ang(sea: float) -> float:
	return TerrainLayout.cove_waterline_ang(sea)


## THE CAPITOL PIER LAW constants: defined in terrain_layout.gd (R6
## extraction); re-exported here so TerrainGen.<NAME> callers are unchanged.
const PIER_START_ANG: float = TerrainLayout.PIER_START_ANG
const PIER_STEP_ANG: float = TerrainLayout.PIER_STEP_ANG
const PIER_PLANK_COUNT: int = TerrainLayout.PIER_PLANK_COUNT
const PIER_PLANK_LEN_M: float = TerrainLayout.PIER_PLANK_LEN_M
const PIER_HEAD_HALF_ANG: float = TerrainLayout.PIER_HEAD_HALF_ANG
const PIER_DECK_CLEAR: float = TerrainLayout.PIER_DECK_CLEAR
const PIER_BERTH_SIDE_ANG: float = TerrainLayout.PIER_BERTH_SIDE_ANG


static func pier_plank_dirs() -> Array:
	return TerrainLayout.pier_plank_dirs()

static func pier_head_dir() -> Vector3:
	return TerrainLayout.pier_head_dir()


static func pier_berth_dir() -> Vector3:
	return TerrainLayout.pier_berth_dir()


## Facade wrapper: the detail-anchor law lives in terrain_layout.gd.
static func detail_anchors() -> Array:
	return TerrainLayout.detail_anchors()


## THE SUN PANS constants: defined in terrain_layout.gd (R6 extraction);
## re-exported here so TerrainGen.<NAME> callers keep working.
const SUN_PANS_HEAT: float = TerrainLayout.SUN_PANS_HEAT
const SUN_PANS_DRY: float = TerrainLayout.SUN_PANS_DRY
const SUN_PANS_ANG: float = TerrainLayout.SUN_PANS_ANG

static func sun_pans_dir() -> Vector3:
	return TerrainLayout.sun_pans_dir()

## THE STRAIT CENTRE DIRECTION: the Sundered channel's site anchor. The
## content-side anchor for the strait (the barque run, the sea tables).
## Reads the same constant the terrain backend shapes the channel with,
## so content and terrain can never disagree about where the strait is.
static func strait_center_dir() -> Vector3:
	return preload("res://scenes/worlds/backend_sundered.gd").STRAIT_CENTER.normalized()

## THE SPAWN TABLE ANCHOR: the world dir a spawn table's bearing/reach frame
## rides. The far landmasses ride their own centre so their authored bearings
## are true to that place; every other table rides the spawn frame (the
## homeland). One owner, so the roster, the seat probe and any future consumer
## cannot disagree about where a table lives.
static func spawn_table_anchor(table_id: String) -> Vector3:
	match table_id:
		"spawn_sun_pans":
			return sun_pans_dir()
		"spawn_gull_island":
			return ISLAND_CENTER.normalized()
		"spawn_sundered_sea":
			return strait_center_dir()
	return SPAWN_CENTER

static func sun_pans_factor(d: Vector3) -> float:
	return TerrainLayout.sun_pans_factor(d)

static func _sun_pans_island(d: Vector3) -> float:
	return TerrainLayout._sun_pans_island(d)

static func capitol_dir() -> Vector3:
	return TerrainLayout.capitol_dir()

## MESH-RESOLUTION LAW (web play-test round 15): at the v1 planet
## scale the streamed terrain mesh samples the heightfield only every
## ~330 m (icosahedral face edge ~21 km / 2^6 subdivisions). A 30 m
## plaza is smaller than ONE tile, so the mesh never saw it: the boot
## sat at SPAWN_HEIGHT (9 m) while the rendered ground stayed at the
## natural ~30 m peak. The camera ended up INSIDE the hillside, the
## backface-culled terrain vanished, and the water shell was the only
## surface left -- "I spawned on the ocean layer, land above me". The
## plaza must span several tiles to exist in the mesh at all.
## 0.04 rad = 800 m (~2.4 tiles), full-flat within 0.016 rad = 320 m
## (SPAWN_FLAT_FULL_ANG), past the ~360 m boot horizon at the deck, so the
## whole visible ground underfoot is plaza.
const SPAWN_FLAT_ANG: float = 0.04
## THE FULLY-FLAT PLAZA (the settlement's authored ground): the flatten law's
## smoothstep reaches 1 at 0.4 of SPAWN_FLAT_ANG, so inside this angle the
## ground is exactly SPAWN_HEIGHT -- the paving the village stands on. The
## scatter layer keeps off it (see `in_settlement`), the same way it keeps off
## the cartway deck.
const SPAWN_FLAT_FULL_ANG: float = SPAWN_FLAT_ANG * 0.4
## THE PAVING IS A WORLD DECLARATION. The two consts above are the natural
## law; a world that cannot stand its own settlement on them declares its own
## paving in `WorldData.plaza_flat_ang` / `plaza_flat_full_ang` (data owns
## what). A tiny dev globe authors a wide plateau, because a 60 m ring is 34
## degrees of a 100 m planet -- the paving has to follow the ring, not the
## other way round. 0 = the natural law, so the shipped 20 km planet is
## unchanged unless it authors something.
static var _plaza_flat_ang: float = 0.0
static var _plaza_flat_full_ang: float = 0.0


## Install a world's paving (angles from the spawn centre). A pair whose
## full-flat angle is wider than the blend can reach is refused WHOLE and the
## natural law stays installed -- a data mistake costs ground, never a claim.
static func install_plaza_flat(ang: float, full_ang: float) -> void:
	_plaza_flat_ang = maxf(0.0, ang)
	_plaza_flat_full_ang = maxf(0.0, full_ang)
	if _plaza_flat_ang > 0.0:
		# The flatten law reaches full flat at 0.6 of the blend angle.
		if _plaza_flat_full_ang <= 0.0:
			_plaza_flat_full_ang = _plaza_flat_ang * 0.4
		if _plaza_flat_full_ang > _plaza_flat_ang * 0.6 + 0.000001:
			_plaza_flat_ang = 0.0
			_plaza_flat_full_ang = 0.0
	# THE PAVING CHANGES THE GROUND: every cached sector answer was computed
	# under the old paving and is now wrong. A world install, or the same world
	# back on the natural law, must not read a flattened hill out of the cache.
	_height_cache.clear()
	_carved_cache.clear()
	_ground_cache.clear()
	_water_surface_cache.clear()
	_land_cache.clear()
	_coast_cache.clear()
	_blend_cache.clear()
	_channel_cache.clear()
	_crag_cache.clear()
	_gates_cache.clear()
	# The rock draws key their cache by (seed, face), not by paving: a spec
	# drawn under the natural law still carries its rock cap onto the widened
	# paving unless the draw cache is cleared with the height caches.
	_rock_specs_cache.clear()
	_rock_field_cache.clear()


## The paving's blend angle: the world's declaration, else the natural law.
static func plaza_flat_ang() -> float:
	return _plaza_flat_ang if _plaza_flat_ang > 0.0 else SPAWN_FLAT_ANG


## Where the ground is EXACTLY the plaza height: the world's declaration,
## else the natural law.
static func plaza_flat_full_ang() -> float:
	return _plaza_flat_full_ang if _plaza_flat_ang > 0.0 else SPAWN_FLAT_FULL_ANG
const SPAWN_HEIGHT: float = 9.0 + VILLAGE_HILLSIDE_LIFT
## No rock, boulder, or tree may center within this angle of spawn
## (at 20 km that is ~240 m of clear shore; at prototype scale it
## covers the old rock-cap-free spawn guarantee the probes pin).
const SPAWN_CLEAR_ANG: float = 0.012
## SPAWN SHORE APRON (play-test round 8): a guaranteed-dry ring around
## the plaza. The detail noise carved the coast right up to the plaza
## edge, so the boot view was half ocean and every report read
## "spawned in the ocean" while the truth line showed dry ground 3 m
## above the sea line. From the plaza edge out to this angle the land
## floors to (sea + margin), blending down from the plaza height so
## the ramp-continuity law still holds (no cliffs).
## Round 15: pushed out with SPAWN_FLAT_ANG -- the apron is the tier
## OUTSIDE the plaza, so its inner edge must never sit inside it.
const SPAWN_APRON_ANG: float = 0.06 # ~1200 m at the 20 km planet scale
const SPAWN_APRON_SEA_MARGIN: float = 0.25
## Tier 2 (play-test round 9): the 80 m apron was smaller than the
## boot horizon (~360 m from a 3 m eye height), so the screenshot
## still showed the sea beyond it and the report repeated. The shore
## floor is now HELD out to this angle -- the coast starts past the
## horizon, and the dome carve makes the first bays a journey away.
const SPAWN_APRON_OUTER_ANG: float = 0.09 # ~1800 m at the 20 km scale
## The homeland's angular reach: the STARTING CONTINENT's guaranteed
## land around the spawn. 2.0 rad = ~40 km at the 20 km planet scale
## -- the streamed neighborhood (faces span ~60 deg) is solid land,
## the coast is a journey, and the ocean lies beyond it. The dome is
## GATED BY LATITUDE (temperate band only), so the polar seas survive
## the big cap, and the detail noise carves the coast into bays and
## points (no circle coastline).
## The homeland's angular reach: the STARTING CONTINENT around the
## spawn. 0.70 rad = ~14 km at the 20 km planet scale - the recorded
## home continent (to ~12.6 km from boot, 159-251 km2); beyond it the
## detail noise carves the coast into bays and points, and the ocean
## lies beyond. The dome is shaped by the plateau falloff, and the
## ring range lives on its hinterland.
const HOMELAND_ANGULAR_REACH: float = 0.70
## The island moat: a deep channel ringing the island from
## ISLAND_ANGULAR_REACH out to this angle (the crossing the ferry
## owns -- even where the continent reaches, the channel cuts).
const ISLAND_MOAT_OUTER: float = 0.03
const ISLAND_MOAT_DEPTH: float = 5.0


## The world seed as bytes (from the project setting).
static func world_seed_bytes() -> PackedByteArray:
	var raw: String = str(ProjectSettings.get_setting(WORLD_SEED_SETTING, DEFAULT_WORLD_SEED))
	return raw.to_utf8_buffer()


## Deterministic 32-byte seed for one face's content.
static func face_seed_bytes(world_seed: PackedByteArray, face: int) -> PackedByteArray:
	return SeedChain.derive_seed([world_seed], "terrain/%s/face/%d" % [RULESET_VERSION, face])


## One rock's placement spec (all fields derived, nothing random here).
class RockSpec:
	var dir: Vector3
	var scale: float
	var yaw: float


## One boulder's placement spec. Boulders are the big climbable rocks:
## several meters across, embedded deep, collider-carried (they block
## -- walk around or climb). The mantle raycast reads their top off
## the collider, so no walk-over cap exists for them.
class BoulderSpec:
	var dir: Vector3
	var radius: float
	var yaw: float


## PRESOLVE INSTALL (perf-bridge Facet 3): face -> Array[RockSpec] /
## Array[BoulderSpec] served in place of the PCG32 derive, but ONLY for the
## seed they were derived from (`_presolve_seed`). Empty by default (the
## analytic law runs). `install_presolve` is the one writer: it takes the
## validated maps from core/world/presolve_props.gd and clears the spec
## cache so the next query picks up the artifact.
static var _presolve_rocks: Dictionary = {}
static var _presolve_boulders: Dictionary = {}
static var _presolve_seed: PackedByteArray = PackedByteArray()


static func install_presolve(rocks: Dictionary, boulders: Dictionary, world_seed: PackedByteArray) -> void:
	_presolve_rocks = rocks
	_presolve_boulders = boulders
	_presolve_seed = world_seed
	_rock_specs_cache.clear()


static func uninstall_presolve() -> void:
	_presolve_rocks = {}
	_presolve_boulders = {}
	_presolve_seed = PackedByteArray()
	_rock_specs_cache.clear()


static func has_presolve_for(world_seed: PackedByteArray) -> bool:
	return not _presolve_rocks.is_empty() and _presolve_seed == world_seed


## Per-seed scalar in [0, 1) from the seed bytes (stream salt).
## LANE-H2 SEED-CONSTANT MEMO: _seed_salt is a pure function of
## (world_seed, tag) -- no direction, no state. Measured: ~958k calls
## per level-6 patch build, each walking the whole seed + tag bytes
## through a modulo chain, always returning the same integer for the
## same (seed, tag). The memo answers the SAME integer from a per-seed
## tag table (pure law, zero behavior change). Mutex-guarded because
## the mesh derive runs on worker lanes (the same discipline the
## SectorCache statics already follow).
static var _salt_mutex := Mutex.new()
static var _salt_seed: PackedByteArray = PackedByteArray()
static var _salt_table: Dictionary = {}

static func _seed_salt(world_seed: PackedByteArray, tag: String) -> int:
	_salt_mutex.lock()
	if world_seed == _salt_seed and _salt_table.has(tag):
		var hit: int = _salt_table[tag]
		_salt_mutex.unlock()
		return hit
	_salt_mutex.unlock()
	var acc: int = 0
	for b in tag.to_utf8_buffer():
		acc = (acc * 131 + b) % 9007199254740991
	for b in world_seed:
		acc = (acc * 131 + b) % 9007199254740991
	_salt_mutex.lock()
	if world_seed != _salt_seed:
		_salt_seed = world_seed
		_salt_table = {}
	_salt_table[tag] = acc
	_salt_mutex.unlock()
	return acc


## The sea line for this world (pure function of the seed).
## LANE-H2: the sea line is a pure scalar per seed, yet it was
## re-derived ~353k times per level-6 build (every climate/hydro
## corner reads it). Memoized under the same seed-guarded table.
static var _sea_seed: PackedByteArray = PackedByteArray()
static var _sea_valid: bool = false
static var _sea_val: float = 0.0

static func sea_level(world_seed: PackedByteArray) -> float:
	_salt_mutex.lock()
	if _sea_valid and world_seed == _sea_seed:
		var hit: float = _sea_val
		_salt_mutex.unlock()
		return hit
	_salt_mutex.unlock()
	var v: float = SEA_LEVEL_MIN + SEA_LEVEL_SPAN * fposmod(float(_seed_salt(world_seed, "sea")), 1000003.0) / 1000003.0
	_salt_mutex.lock()
	_sea_seed = world_seed
	_sea_val = v
	_sea_valid = true
	_salt_mutex.unlock()
	return v


## Value-noise cell hash: integer lattice cell + salt -> [0, 1).
## Wrapping int math is the hash (deterministic everywhere).
static func _cell_hash(cell: Vector3i, salt: int) -> float:
	var h: int = salt
	h = (h * 668265263) ^ (cell.x * 374761393)
	h = (h * 1274126177) ^ (cell.y * 668265263)
	# THE MIRROR-TWIN FIX: the raw z term dominated the XOR fold and
	# left the field z-mirror symmetric (measured p50 height-delta
	# 0.0 m over 2000 mirror pairs - every landmass spawned a
	# lon-mirrored twin across the boot meridian). A one-way folded
	# z term: mirror cells now hash differently (post-fix measured
	# p50 1.4-2.0 m, p90 7.6-20.8 m - no structural pairing).
	var zterm: int = cell.z * 2147483647 + 7919
	h = (h * 974634733) ^ (zterm ^ (zterm >> 13))
	h = h ^ (h >> 15)
	h = h ^ (h >> 33)  # second avalanche: flattens the folded bits' skew
	return float(absi(h) % 1000003) / 1000003.0


## Trilinear value noise on the direction cube (continuous everywhere;
## per-octave wavelength fits inside a lattice cell, so no seam law is
## needed at this fidelity). freq = lattice cells per radius.
## THE WILDFLOWER DRIFT (the meadow's patch law): a pure signal in
## [0, 1] on the site direction -- two value-noise octaves at a meadow
## patch scale (~50 m cells at the planet scale), sharpened so only the
## strong cells form drifts and a high fraction of sites inside them
## bloom. THE MEADOW LAW readers (the retired streamer's rng-for-rng twins)
## raise the bloom draw gate by this member and weight the palette to
## the drift band -- a patch reads as ONE wildflower kind, then hands
## off to the next: real fields of wildflowers, not sprinkles. Pure
## reads, no stamping, no rng draw (the twin laws' draw counts stay
## untouched), and the field is of the LAND: seed-deterministic, like
## the pans' own name.
const FLDRIFT_SALT: int = 2879
static func wildflower_drift(d: Vector3) -> float:
	var base: float = _vnoise(d, FLDRIFT_SALT, 2600.0)
	var fine: float = _vnoise(d, FLDRIFT_SALT + 1, 6800.0)
	var n: float = base * 0.62 + fine * 0.38
	return clampf((n - 0.42) / 0.28, 0.0, 1.0)


static func _vnoise(d: Vector3, salt: int, freq: float) -> float:
	var p: Vector3 = d * freq
	var c: Vector3i = Vector3i(floori(p.x), floori(p.y), floori(p.z))
	var f: Vector3 = p - Vector3(c)
	var u: Vector3 = f * f * (Vector3(3.0, 3.0, 3.0) - 2.0 * f)
	var v000: float = _cell_hash(c + Vector3i(0, 0, 0), salt)
	var v100: float = _cell_hash(c + Vector3i(1, 0, 0), salt)
	var v010: float = _cell_hash(c + Vector3i(0, 1, 0), salt)
	var v110: float = _cell_hash(c + Vector3i(1, 1, 0), salt)
	var v001: float = _cell_hash(c + Vector3i(0, 0, 1), salt)
	var v101: float = _cell_hash(c + Vector3i(1, 0, 1), salt)
	var v011: float = _cell_hash(c + Vector3i(0, 1, 1), salt)
	var v111: float = _cell_hash(c + Vector3i(1, 1, 1), salt)
	var x00: float = lerpf(v000, v100, u.x)
	var x10: float = lerpf(v010, v110, u.x)
	var x01: float = lerpf(v001, v101, u.x)
	var x11: float = lerpf(v011, v111, u.x)
	return lerpf(lerpf(x00, x10, u.y), lerpf(x01, x11, u.y), u.z)


## Memoized _land_mass for the fused-sample path (same computation,
## cached by the sector key law). _land_mass itself stays uncached so
## probes/debug callers see the raw law.
static func _land_mass_seeded(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var cached = _land_cache.get_value(dn, world_seed)
	if cached != null:
		return float(cached)
	var out: float = _land_mass(dn, _seed_salt(world_seed, "terrain"))
	_land_cache.set_value(dn, world_seed, out)
	return out


## Land mass in [0, 1]: latitude band gate (the polar caps are sea --
## the Concord maps show white at the top of the world, ice later) x
## seeded continental noise, with the STARTING CONTINENT guaranteed
## around the spawn. Above ~0.18 is solid land. Near the homeland's
## edge the detail noise carves the guaranteed dome into bays and
## points -- the coast is organic, never a circle.
static func _land_mass(d: Vector3, salt: int) -> float:
	var lat: float = 90.0 - rad_to_deg(acos(clampf(d.y, -1.0, 1.0)))
	var band: float = cos(deg_to_rad(minf(absf(lat), 45.0) * (90.0 / 45.0)))
	band = clampf(band, 0.0, 1.0)
	var base: float = _vnoise(d, salt, 2.0)
	var detail: float = 0.65 * _vnoise(d, salt + 1, 5.0) + 0.35 * _vnoise(d, salt + 2, 11.0)
	var noise_land: float = clampf(band * (base * 1.15 + detail * 0.45 - 0.68), 0.0, 1.0)
	var dome: float = _homeland(d)
	if dome > 0.0:
		return clampf(maxf(noise_land, maxf(dome * 0.95 - detail * 0.35, dome * 0.42)), 0.0, 1.0)
	# THE SUN PANS ISLAND (v11): the authored desert atoll pays the
	# same max-law the homeland dome pays (noise still carves the
	# coast, the skirt floor keeps the ring dry).
	var pans: float = _sun_pans_island(d)
	if pans > 0.0:
		return clampf(maxf(noise_land, maxf(pans * 0.95 - detail * 0.35, pans * 0.42)), 0.0, 1.0)
	# THE POLAR CAPS (v12): the ice/snow landmasses at the poles pay the
	# same max-law (the natural latitude band zeroed land there). The cap
	# floor is HIGHER than the homeland's (0.72 vs 0.42): the cap has no
	# spawn/plains override to raise it, so its interior must sit solidly
	# above the sea line on its own (measured: the 0.42 floor left the
	# pole at -3.4 m -- noise tipped it under the sea).
	var cap: float = _polar_cap(d)
	if cap > 0.0:
		return clampf(maxf(noise_land, maxf(cap * 1.02 - detail * 0.25, cap * 0.72)), 0.0, 1.0)
	return noise_land


## THE SEA BIAS NOTE (the oceanify calibration): the world's land
## share lives inside the W1 budget band (100..380 km2); the recorded
## rolls measured 214 km2 on the winner seed up to 437 km2 on a
## moonstruck candidate. See the seed scans in game/tools/diagnostics for the
## calibration history.


## The spawn-shore homeland dome: guarantees land around the spawn
## direction regardless of the continental roll of the dice. PLATEAU
## shape: full strength within 60% of the reach, then a smoothstep
## falloff to the coast -- the streamed neighborhood rides the
## plateau, and the detail noise carves the coast into bays.
static func _homeland(d: Vector3) -> float:
	var ang: float = d.angle_to(SPAWN_CENTER)
	if ang >= HOMELAND_ANGULAR_REACH:
		return 0.0
	var t: float = ang / HOMELAND_ANGULAR_REACH
	return 1.0 if t <= 0.6 else smoothstep(1.0, 0.6, t)


## THE POLAR CAP shape (0..1): a plateau-then-coast dome around BOTH
## poles, symmetric in |d.y| (so north and south pay the same law and
## the map/compass lat sign is untouched). Angle from the pole axis
## (0,+1,0); full strength inside 60% of POLAR_CAP_ANG, then a
## smoothstep falloff to the polar sea -- the SAME plateau dialect the
## homeland dome uses, so the detail noise carves the ice coast into
## bays and points. Pure function of the direction (mesh, walk, biome,
## and dressing all read it).
static func _polar_cap(d: Vector3) -> float:
	var ang: float = acos(clampf(absf(d.y), -1.0, 1.0))
	if ang >= POLAR_CAP_ANG:
		return 0.0
	var t: float = ang / POLAR_CAP_ANG
	return 1.0 if t <= 0.6 else smoothstep(1.0, 0.6, t)


## Mountain bowl factor (0..1) for the lake direction.
static func _lake_bowl(d: Vector3) -> float:
	var ang: float = d.angle_to(LAKE_CENTER)
	if ang >= LAKE_RADIUS_ANG:
		return 0.0
	return smoothstep(0.0, 1.0, 1.0 - ang / LAKE_RADIUS_ANG)


## Island plateau shape (0 at the shore, 1 on the top).
static func _island_shape(d: Vector3) -> float:
	var ang: float = d.angle_to(ISLAND_CENTER)
	if ang >= ISLAND_ANGULAR_REACH:
		return 0.0
	var t: float = 1.0 - ang / ISLAND_ANGULAR_REACH
	return smoothstep(0.0, 1.0, clampf(t * 1.8, 0.0, 1.0))


## THE BOOT COVE WINDOW (0..1): angular proximity to the authored
## strand bearing, cone shaped around the cove axis with a wide
## smoothstep falloff -- the bay's land walls are the window's rim
## where the weight dies. Pure; sampled in the spawn tangent frame.
## ROUND 35 COASTLINE: the authored cove bay now closes into a bay instead
## of cutting a wedge of sea all the way to the homeland reach (the chart
## read as Pac-Man because of that slit). The capitol flat, pier waterline
## and cove shelf sit inside 0.066 rad and keep the full window; from the
## bay mouth outward the window fades into the natural/coastline shore.
const COVE_BAY_REACH_IN: float = 0.11
const COVE_BAY_REACH_OUT: float = 0.26

## THE COVE WINDOW (0..1): BEARING deviation from the authored stand
## axis, measured in the spawn tangent frame -- never a 3D cone (a
## cone at ring radii swallows the dry apron ring at other bearings).
## Full strength ON the axis bearing, dead past the half width.
static func _cove_window(d: Vector3) -> float:
	var east: Vector3 = Vector3(0, 1, 0).cross(SPAWN_CENTER).normalized()
	var north: Vector3 = SPAWN_CENTER.cross(east).normalized()
	var axis: Vector3 = cove_axis()
	var qa: Vector3 = axis - SPAWN_CENTER * SPAWN_CENTER.dot(axis)
	qa = qa.normalized()
	var q: Vector3 = d - SPAWN_CENTER * SPAWN_CENTER.dot(d)
	var qlen: float = q.length()
	if qlen < 1e-9:
		return 1.0
	q = q / qlen
	var dev: float = absf(atan2(q.dot(north), q.dot(east)) \
		- atan2(qa.dot(north), qa.dot(east)))
	if dev > PI:
		dev = TAU - dev
	# THE REACH GATE (v12, re-cut in round 35): the bearing window ALONE
	# wraps the WHOLE planet along the cove's great circle, so the window
	# must fade out with distance. The inner shelf (up to 0.066 rad) is
	# full strength; the authored bay closes into the shore between
	# COVE_BAY_REACH_IN and COVE_BAY_REACH_OUT instead of slicing the
	# homeland to the sea at 0.70 rad (the old Pac-Man outline).
	var ang_spawn: float = d.angle_to(SPAWN_CENTER)
	var reach: float = 1.0 - smoothstep(COVE_BAY_REACH_IN, \
		COVE_BAY_REACH_OUT, ang_spawn)
	var bearing: float = 1.0 - smoothstep(COVE_HALF_WIDTH, COVE_HALF_WIDTH * 2.0, dev)
	var new_w: float = bearing * reach
	# ROUND 35 ANCHOR: the Drowned Causeway marsh (round 31) sits on the old
	# cove shelf at 0.384 rad; shortening the bay reach for the Pac-Man fix
	# would have lifted its basin to the natural field. Keep the OLD reach
	# only in a small neighbourhood of the marsh seat (fading out by 0.022
	# rad), so the bay mouth stays closed elsewhere and the marsh keeps its
	# dry pad + pond.
	var old_reach: float = 1.0 - smoothstep(HOMELAND_ANGULAR_REACH - 0.04, \
		HOMELAND_ANGULAR_REACH, ang_spawn)
	var swamp_keep: float = 1.0 - smoothstep(0.012, 0.022, d.angle_to(SWAMP_SITE_DIR))
	if swamp_keep > 0.0:
		return new_w + (bearing * old_reach - new_w) * swamp_keep
	return new_w


## THE GROUND LAW (v2 core, renamed at v3). Height (meters) of the
## walkable terrain above the base surface at world direction `dir`
## BEFORE hydrology carving. Continuous everywhere (smoothstep blends;
## max/lerp of continuous fields). Bands: ocean floor -> continental
## shelf -> beach -> plains -> hills -> mountains -> snowline ceiling;
## the lake and island override their bowls; the spawn plaza flattens
## last (guaranteed flat ground under the boot). The PUBLIC
## terrain_height() now wraps this with the hydrology carve (lakes +
## river channels, prd-terrain.md) and delegates -- spawn carving
## stays LAST so the apron stays dry.
## PERFORMANCE LAW (v3, measured): the mesh pass now samples slopes
## too, so quantized-direction memoization lives HERE (the law is
## pure per direction; read-cache law as per the header block). world_seed
## keys the cache so multi-world callers never cross-contaminate.


## -- EXTERNAL TERRAIN BACKEND (the heightfield source seam) ----------
## An installable provider REPLACES the natural analytic landfield as
## the raw ground: imported heightmaps / server continents / any other
## height source flow through the WHOLE chain -- LOD, skirts, the walk
## law, the biome fields, the hydrology carve, the props -- because
## every downstream law reads terrain_height(). The contract for a
## backend Callable: (unit_dir: Vector3, seed_bytes: PackedByteArray)
## -> float (meters above the base surface, may be negative).
##
## What a backend does NOT own (the laws that stay LAW-NATIVE on top):
##   - the sculpt laws (mountain lake bowl, ferry island plateau,
##     the island moat) -- still applied over the imported field;
##   - the spawn guarantee (plaza flatten + dry shore apron) -- the
##     boot lands dry on ANY backend;
##   - the hydrology carve (lake basins + river channels) -- rivers
##     and lakes sit on top of whatever heightfield is installed;
##   - TERRAIN_MAX (the hard ceiling) -- no backend grows a mesa wall.
## The default is UNINSTALLED (analytic law runs as before): the natural analytic law is the body of
## the law and an install is an opt-in change of behavior only.
## Uninstall clears the height cache so a re-install never serves
## stale sectors.
static var _height_backend: Callable = Callable()

## THE LAW EPOCH (perf leg): bumped on every backend install/uninstall --
## derived caches elsewhere (the retired streamer's warm-mesh ring) compare
## their epoch against this to invalidate THEMSELVES, so a law change
## guards every consumer seam without wiring a flush into each one.
static var LAW_EPOCH: int = 0

static func install_terrain_backend(backend: Callable) -> void:
	_height_backend = backend
	LAW_EPOCH += 1
	# The one LEGAL wholesale flush: the LAW changed, so warm sectors
	# are not stale-able but wrong. Capacity eviction (the LRU path)
	# never lands here.
	_height_cache.clear()      # fresh sectors: no stale law answers
	_carved_cache.clear()      # the carved result rides the ground law
	_channel_cache.clear()     # channel field rides the ground law
	_temperature_cache.clear() # lapse rides the ground law
	_water_table_cache.clear() # perch rides the ground law
	_river_spec_cache.clear()  # springs/pathing re-derive under the seam
	_waterfall_cache.clear()   # the seam masks ride the specs
	_crag_cache.clear()        # the color noises ride the seed law
	_ground_cache.clear()      # the fused sample rides the ground law
	_land_cache.clear()        # land mass rides the ground law
	_coast_cache.clear()       # coastline layer rides the ground law
	_gates_cache.clear()       # hydro gates ride the ground law
	_moist_field_cache.clear() # moisture field rides the ground law


static func uninstall_terrain_backend() -> void:
	_height_backend = Callable()
	LAW_EPOCH += 1
	_height_cache.clear()
	_carved_cache.clear()
	_crag_cache.clear()
	_waterfall_cache.clear()
	_channel_cache.clear()
	_temperature_cache.clear()
	_water_table_cache.clear()
	_river_spec_cache.clear()
	_crag_cache.clear()
	_ground_cache.clear()
	_land_cache.clear()
	_coast_cache.clear()
	_gates_cache.clear()
	_moist_field_cache.clear()


static func terrain_backend_installed() -> bool:
	return _height_backend.is_valid()


static func _terrain_height_base(dir: Vector3, world_seed: PackedByteArray) -> float:
	dir = dir.normalized()
	if _shape_bypass > 0 or _coast_bypass > 0:
		# T149 / round 35: tracing and prop dry redraws read the pre-shape /
		# pre-coast land field and never touch the shared sector cache.
		return clampf(_terrain_height_base_nowrap(dir, world_seed), -TERRAIN_MAX, TERRAIN_MAX)
	var cached = _height_cache.get_value(dir, world_seed)
	if cached != null:
		return float(cached)
	var h: float = _terrain_height_base_nowrap(dir, world_seed)
	if _height_cache.set_value(dir, world_seed, h):
		return h
	# Poison guard tripped (a rogue backend answer): serve the
	# honest clamped number WITHOUT caching it -- the law stays
	# total, no poisoned sector ever enters (and can't be served		# forever by a hot key).
	return clampf(h, -TERRAIN_MAX, TERRAIN_MAX)


## THE RAW v2 height body (the cache wrapper's callee). TWO FIELDS,
## ONE TAIL: the raw landfield is either the installed EXTERNAL
## BACKEND or the analytic law (the uninstalled fallback, bit-identical
## to every pre-seam world) -- then BOTH paths run the same sculpt +
## spawn tail (ferry island + moat, spawn plaza, dry apron), so the
## law-native guarantees survive ANY backend. The TERRAIN_MAX ceiling
## roofs the raw field on BOTH paths; the mountain-lake bowl stays
## analytic-only (a foreign field brings its own water).
static func _terrain_height_base_nowrap(dir: Vector3, world_seed: PackedByteArray) -> float:
	var d: Vector3 = dir.normalized()
	var sea: float = sea_level(world_seed)
	if _height_backend.is_valid():
		# Backend contract: (unit_dir, seed_bytes) -> meters (may be
		# negative). Sector memoization is owned by _terrain_height_base
		# (the same quantized cache the analytic path uses).
		var bk: float = float(_height_backend.call(d, world_seed))
		if not is_finite(bk):
			bk = 0.0  # rogue backend: the law stays total (plaza-flat fall-through)
		var bh: float = minf(bk, TERRAIN_MAX)
		# T149: the shape detail rides the backend field too, so a backend that
		# serves the natural field composes to the law-native height (the
		# sundered compose law: spawn dome, poles and home unchanged).
		if _shape_bypass == 0 and bh > sea + 0.45:
			bh = minf(bh + shape_delta(d, world_seed, bh, sea), TERRAIN_MAX)
		# The island's lower ramp reads a shelf-floor number; under a
		# backend the analytic seafloor noise is not ours to read, so
		# the ramp blends from the flat nominal floor.
		return _sculpt_and_spawn(d, bh, sea, sea - OCEAN_DEPTH_MIN)
	# T149 hydrology/road tracing (the _shape_bypass legs) keeps reading the
	# pre-shape, pre-coast natural landfield, so the river network and the
	# cartway stay bit-identical to the pre-round hydrology.
	var raw_h: float = _natural_raw(d, world_seed) if (_shape_bypass > 0 or _coast_bypass > 0) else coastline_raw(d, world_seed)
	# T149: the terrain-shape detail rides the analytic raw field before the
	# shared sculpt + spawn tail (the Julia oracle pins _natural_raw itself).
	if _shape_bypass == 0 and raw_h > sea + 0.45:
		raw_h = minf(raw_h + shape_delta(d, world_seed, raw_h, sea), TERRAIN_MAX)
	# The island skirt's floor: JUST ABOVE the strait line (the ramp
	# rises from the coastal shelf, and the W2 cap sweep reads dry
	# around the moat - the minf moat carve still cuts the channel).
	return _sculpt_and_spawn(d, raw_h, sea, sea + 0.4)


## -- T149 TERRAIN SHAPE (look round 5) ----------------------------------
## The raw heightfield carried rolling hills and mountains but read as one
## smooth noise sheet up close: no channels for water, no worn ridges, no
## rock ledges. This layer adds the landform detail as a PURE height delta
## (direction + seed only, sector-cached like the height cache), gated off
## the spawn shore (plaza / apron / cove / island stay exact) and off the
## sea floor:
##   * GULLIES AND WASHES: a warped ridged-noise drainage network (zero
##     crossings of a value-noise field) with a flat floor and sloping
##     banks, plus finer rills that feed the main cuts; shallow in the
##     flats, deeper down the slopes, so water has somewhere to run;
##   * RIDGE EROSION: on ground above 16 m the ridge crests lift and one
##     face erodes (a biased signed field), breaking the uniform ridgeline
##     and steepening the worn side;
##   * ROCK OUTCROPS: in seeded outcrop patches above 8 m the slope is
##     terraced into benches and cliff bands (a 7 m band on a slope), so
##     bare rock breaks the surface on steep ground and ridge tops.
const SHAPE_GULLY_DEPTH: float = 1.7
const SHAPE_RILL_DEPTH: float = 0.55
const SHAPE_RIDGE_AMP: float = 2.6
const SHAPE_BENCH_STEP: float = 1.5
const SHAPE_CLIFF_STEP: float = 7.0
const SHAPE_GATE_IN_M: float = 1500.0
const SHAPE_GATE_OUT_M: float = 2300.0
const SHAPE_OUT_IN: float = 0.54
const SHAPE_OUT_FULL: float = 0.78
## River-corridor fade on the shape delta: zero on the river centreline and
## within SHAPE_RIVER_FADE_M of it, full past SHAPE_RIVER_CLEAR_M.
const SHAPE_RIVER_FADE_M: float = 24.0
const SHAPE_RIVER_CLEAR_M: float = 220.0
## The cartway corridor belt (ROAD_ANG * 20 km) and the distance past it where
## the shape detail is back at full strength.
const SHAPE_ROAD_FADE_M: float = 200.0
const SHAPE_ROAD_CLEAR_M: float = 420.0
## Depth of the river-tracing bypass (river_springs runs with the shape delta
## off so the river network is traced on the pre-shape land field).
static var _shape_bypass: int = 0
static var _river_fade_cache = SECTOR_CACHE.new()


## 0 on a river corridor, 1 away from it (the shape delta's river fade).
## Reads the river paths only -- no height call, so shape_delta stays free of
## recursion (river_channel reads _terrain_height_base, which reads this).
static func _river_shape_fade(d: Vector3, world_seed: PackedByteArray) -> float:
	if _river_spec_cache.get_value(world_seed.hex_encode()) == null:
		return 1.0  # hydrology not built yet (river tracing itself): no fade
	d = d.normalized()
	var cached = _river_fade_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var near: float = 1.0e9
	for spec in river_specs_cached(world_seed):
		if _river_spec_far(d, spec):
			continue
		var path: PackedVector3Array = spec.path
		var n: int = path.size()
		for i in range(n):
			near = minf(near, d.angle_to(path[i]))
			if i + 1 < n:
				var p0: Vector3 = path[i]
				var p1: Vector3 = path[i + 1]
				var seg: float = p0.angle_to(p1)
				var axis: Vector3 = p0.cross(p1)
				if seg > 1e-9 and axis.length() > 1e-9:
					var an: Vector3 = axis.normalized()
					for si in range(1, 4):
						near = minf(near, d.angle_to(p0.rotated(an, seg * float(si) / 4.0).normalized()))
		if near * ROCK_FIELD_RADIUS <= SHAPE_RIVER_FADE_M:
			break
	var out: float = smoothstep(SHAPE_RIVER_FADE_M, SHAPE_RIVER_CLEAR_M, near * ROCK_FIELD_RADIUS)
	_river_fade_cache.set_value(d, world_seed, out)
	return out


## 0 on a road corridor (within ROAD_ANG, ~200 m), 1 away from it (the shape
## delta's road fade). Reads the road paths only -- no height call, so
## shape_delta stays free of recursion. While the road table is being built
## the delta is skipped outright (`_shape_bypass` in road_specs_cached), so
## the cartway keeps its pre-shape graded benches and decks bit-identical.
static func _road_shape_fade(d: Vector3, world_seed: PackedByteArray) -> float:
	if _road_spec_cache.get_value(world_seed.hex_encode()) == null:
		return 1.0  # roads not built yet (the build itself bypasses the delta)
	d = d.normalized()
	var cached = _road_fade_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var near: float = 1.0e9
	for spec in road_specs_cached(world_seed):
		if not _road_spec_near(d, spec):
			continue
		var path: PackedVector3Array = spec.path
		var n: int = path.size()
		for i in range(n):
			near = minf(near, d.angle_to(path[i]))
			if i + 1 < n:
				var p0: Vector3 = path[i]
				var p1: Vector3 = path[i + 1]
				var seg: float = p0.angle_to(p1)
				var axis: Vector3 = p0.cross(p1)
				if seg > 1e-9 and axis.length() > 1e-9:
					var an: Vector3 = axis.normalized()
					for si in range(1, 4):
						near = minf(near, d.angle_to(p0.rotated(an, seg * float(si) / 4.0).normalized()))
		if near * ROCK_FIELD_RADIUS <= SHAPE_ROAD_FADE_M:
			break
	var out: float = smoothstep(SHAPE_ROAD_FADE_M, SHAPE_ROAD_CLEAR_M, near * ROCK_FIELD_RADIUS)
	_road_fade_cache.set_value(d, world_seed, out)
	return out
static var _road_fade_cache = SECTOR_CACHE.new()
static var _shape_cache = SECTOR_CACHE.new()
static var _shape_salt_bench: int = 0
static var _shape_salt_bench_seed: PackedByteArray = PackedByteArray()
static var _shape_salt_cliff: int = 0
static var _shape_salt_cliff_seed: PackedByteArray = PackedByteArray()


## The pure shape fields at one direction (PURE of dir + seed, cached):
##   x = gully / wash cut mask (0..1: flat floor at 1, banks rising out)
##   y = signed ridge-erosion weight (+ crest lift, - eroded face)
##   z = rock outcrop patch mask (0..1)
static func shape_weights(d: Vector3, world_seed: PackedByteArray) -> Vector3:
	d = d.normalized()
	var cached = _shape_cache.get_value(d, world_seed)
	if cached is Vector3:
		return cached
	var s: int = _seed_salt(world_seed, "terrain_shape")
	var ref: Vector3 = Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var e: Vector3 = ref.cross(d).normalized()
	var n: Vector3 = d.cross(e).normalized()
	# Domain warp bends the drainage lines and the ridge crests.
	var w1: float = _vnoise(d, s + 1, 120.0) - 0.5
	var w2: float = _vnoise(d, s + 2, 120.0) - 0.5
	var dw: Vector3 = (d + e * (w1 * 0.0026) + n * (w2 * 0.0026)).normalized()
	# Gullies: the zero crossings of a ridged value-noise field (1 - |2n-1|)
	# form a connected drainage network, with a second finer rill network
	# feeding it.
	var gn: float = _vnoise(dw, s + 3, 260.0)
	var gr: float = 1.0 - absf(2.0 * gn - 1.0)
	var main: float = smoothstep(0.50, 0.93, gr)
	var rn: float = _vnoise(d, s + 4, 560.0)
	var rr: float = 1.0 - absf(2.0 * rn - 1.0)
	var rill: float = smoothstep(0.55, 0.93, rr) * smoothstep(0.25, 0.70, gr)
	var gully: float = clampf(main + 0.45 * rill * (1.0 - main), 0.0, 1.0)
	# Ridge erosion: a crest field plus a bias field that picks the worn side.
	var rn2: float = _vnoise(dw, s + 5, 42.0)
	var crest: float = pow(clampf(1.0 - absf(2.0 * rn2 - 1.0), 0.0, 1.0), 1.8)
	var bias: float = _vnoise(d, s + 6, 17.0)
	var ridge: float = (crest - 0.42) * (0.45 + 0.9 * bias)
	# Rock outcrop patches (~150-300 m).
	var on: float = _vnoise(d, s + 7, 62.0)
	var outcrop: float = smoothstep(SHAPE_OUT_IN, SHAPE_OUT_FULL, on)
	var out := Vector3(gully, ridge, outcrop)
	_shape_cache.set_value(d, world_seed, out)
	return out


## The signed shape height delta in metres at one direction, given the raw
## land height `h` (before the delta) and the sea line. Pure; zero on the
## spawn shore, on the sea floor, on the island and in the cove.
static func shape_delta(d: Vector3, world_seed: PackedByteArray, h: float, sea: float) -> float:
	var ang_m: float = d.angle_to(SPAWN_CENTER) * ROCK_FIELD_RADIUS
	if ang_m <= SHAPE_GATE_IN_M:
		return 0.0
	var above: float = h - sea
	if above < 0.45:
		return 0.0
	var gate: float = smoothstep(SHAPE_GATE_IN_M, SHAPE_GATE_OUT_M, ang_m) * (1.0 - clampf(_island_shape(d), 0.0, 1.0)) * (1.0 - clampf(_cove_window(d), 0.0, 1.0))
	if gate <= 0.0:
		return 0.0
	# Rivers own their corridors: fade the shape detail out toward any river
	# channel so the carved bed and the perched water table keep the pre-shape
	# profile (probe_terrain_climate: a river must never step uphill).
	gate *= _river_shape_fade(d, world_seed)
	if gate <= 0.0:
		return 0.0
	# The cartway benches are authored ground: the same fade keeps the road
	# corridor on its graded pre-shape profile (the road build bypasses the
	# delta, so the deck, the bed and the walk surface are unchanged).
	gate *= _road_shape_fade(d, world_seed)
	if gate <= 0.0:
		return 0.0
	var w: Vector3 = shape_weights(d, world_seed)
	var rel: float = smoothstep(4.0, 48.0, above)
	var high: float = smoothstep(16.0, 60.0, above)
	# 1. Gullies and washes: shallow in the flats, deeper down the slopes.
	var cut: float = -SHAPE_GULLY_DEPTH * w.x * (0.26 + 0.74 * rel)
	# 2. Ridge erosion: crest lift and eroded face cut on high ground.
	var ridge: float = SHAPE_RIDGE_AMP * high * w.y
	# 3. Rock outcrop benches and cliff bands (a riser is ~8x the local slope,
	# so a 20-30 % hillside gets a 60-70 degree wall of SHAPE_CLIFF_STEP).
	var bench: float = 0.0
	if w.z > 0.001 and above > 8.0:
		if _shape_salt_bench_seed != world_seed:
			_shape_salt_bench = _seed_salt(world_seed, "terrain_bench")
			_shape_salt_bench_seed = world_seed
			_shape_salt_cliff = _seed_salt(world_seed, "terrain_cliff")
			_shape_salt_cliff_seed = world_seed
		var bh: float = h + SHAPE_BENCH_STEP * 0.5 * (_vnoise(d, _shape_salt_bench, 190.0) - 0.5)
		var bt: float = bh / SHAPE_BENCH_STEP
		var bf: float = bt - floorf(bt)
		var bq: float = (floorf(bt) + smoothstep(0.30, 0.70, bf)) * SHAPE_BENCH_STEP - bh
		var ch: float = h + SHAPE_CLIFF_STEP * 0.5 * (_vnoise(d, _shape_salt_cliff, 120.0) - 0.5)
		var ct: float = ch / SHAPE_CLIFF_STEP
		var cf: float = ct - floorf(ct)
		var cq: float = (floorf(ct) + smoothstep(0.76, 0.94, cf)) * SHAPE_CLIFF_STEP - ch
		bench = lerpf(bq, cq, w.z) * w.z * smoothstep(8.0, 26.0, above)
	return gate * (cut + ridge + bench)


## T149 THE STONE VALLEY: the seeded river valley (the spec with the largest
## single drop) that carries a slope of stones on its banks, plus the site of
## its biggest fall. Returns {} when the seed has no river.
const CLIFF_FALL_MIN_DROP: float = 4.5
const CLIFF_FALL_MIN_SLOPE: float = 0.9
const CLIFF_FALL_STEP_M: float = 2.4
const CLIFF_FALL_STEPS: int = 14
const CLIFF_FALL_WIDTH_M: float = 1.9
const STONE_VALLEY_REACH_K: float = 6.0
const BEACH_STRIP_M: float = 1.4
static var _valley_cache = SECTOR_CACHE.new()
static var _valley_pick: Dictionary = {}

static func major_river_spec(world_seed: PackedByteArray) -> Dictionary:
	var key: String = str(world_seed)
	if _valley_pick.has(key):
		return _valley_pick[key]
	var best: Dictionary = {}
	var best_drop: float = 0.0
	for spec in river_specs_cached(world_seed):
		if spec.path.size() < 2:
			continue
		for si in range(spec.path.size() - 1):
			var dr: float = float(spec.drops[si])
			if dr > best_drop:
				best_drop = dr
				best = {"spec": spec, "seg": si, "drop": dr}
	if _valley_pick.size() > 8:
		_valley_pick.clear()
	_valley_pick[key] = best
	return best


## The stone-valley bank mask at one direction (0..1), sector-cached.
static func river_stone_valley(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var cached = _valley_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var out: float = 0.0
	var pick: Dictionary = major_river_spec(world_seed)
	if not pick.is_empty():
		var path: PackedVector3Array = pick["spec"].path
		var r_m: float = Hydro.RIVER_RADIUS_ANG * ROCK_FIELD_RADIUS
		var reach_m: float = r_m * STONE_VALLEY_REACH_K
		var near: float = 1e9
		for p in path:
			near = minf(near, d.angle_to(p))
		if near * ROCK_FIELD_RADIUS < reach_m:
			out = 1.0 - smoothstep(r_m * 1.1, reach_m, near * ROCK_FIELD_RADIUS)
	_valley_cache.set_value(d, world_seed, out)
	return out


## Steepest-descent gradient (3D, uphill) at d, finite difference in metres.
static func _downhill_grad(d: Vector3, world_seed: PackedByteArray, step_m: float = 1.5) -> Vector3:
	var ref: Vector3 = Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var e: Vector3 = ref.cross(d).normalized()
	var n: Vector3 = d.cross(e).normalized()
	var h0: float = terrain_height_carved(d, world_seed)
	var he: float = terrain_height_carved((d + e * (step_m / ROCK_FIELD_RADIUS)).normalized(), world_seed)
	var hn: float = terrain_height_carved((d + n * (step_m / ROCK_FIELD_RADIUS)).normalized(), world_seed)
	return e * ((he - h0) / step_m) + n * ((hn - h0) / step_m)


## T149 THE WATERFALL SITE: the steepest fall face around a centre direction
## (a cliff band or a steep ridge face), or {} when no face drops
## CLIFF_FALL_MIN_DROP. The search runs EXACT (the SectorCache bypass, the
## same sampling the near detail patch uses) on a 16 m coarse grid, refines
## the best points at 2.5 m and walks the fall line down from the crest. The
## result is memoized per quantized centre direction + radius.
static var _fall_cache: Dictionary = {}

## The cached MAIN-THREAD entry: a memo hit is free, a miss derives and
## remembers. The search itself costs ~330 ms (T164), so a caller on a frame
## budget asks `cliff_fall_site_lookup` first and derives on a worker.
static func cliff_fall_site(center_dir: Vector3, world_seed: PackedByteArray, radius_m: float = 160.0) -> Dictionary:
	var c: Vector3 = center_dir.normalized()
	var key: String = _fall_key(c, world_seed, radius_m)
	if _fall_cache.has(key):
		return _fall_cache[key]
	var site: Dictionary = cliff_fall_site_uncached(c, world_seed, radius_m)
	remember_fall_site(c, world_seed, radius_m, site)
	return site


## The cache-only read: `known` says whether the memo holds an answer for this
## centre at all (an empty `site` with `known` true is "searched, no fall").
static func cliff_fall_site_lookup(center_dir: Vector3, world_seed: PackedByteArray, radius_m: float = 160.0) -> Dictionary:
	var key: String = _fall_key(center_dir.normalized(), world_seed, radius_m)
	if not _fall_cache.has(key):
		return {"known": false, "site": {}}
	return {"known": true, "site": _fall_cache[key]}


## The cache-free derive, SAFE ON A WORKER: the sector bypass is thread-local
## and the exact search reads only its arguments, so the one shared write
## (`_fall_cache`) is left to `remember_fall_site` on the main thread.
static func cliff_fall_site_uncached(center_dir: Vector3, world_seed: PackedByteArray, radius_m: float = 160.0) -> Dictionary:
	var c: Vector3 = center_dir.normalized()
	SECTOR_CACHE.push_bypass()
	var site: Dictionary = _cliff_fall_site_exact(c, world_seed, radius_m)
	SECTOR_CACHE.pop_bypass()
	return site


## Memoize a derived site. MAIN THREAD ONLY -- `_fall_cache` is a plain static
## Dictionary, so a pool thread must hand its result back instead of writing it.
static func remember_fall_site(center_dir: Vector3, world_seed: PackedByteArray, radius_m: float, site: Dictionary) -> void:
	if _fall_cache.size() > 48:
		_fall_cache.clear()
	_fall_cache[_fall_key(center_dir.normalized(), world_seed, radius_m)] = site


static func _fall_key(c: Vector3, world_seed: PackedByteArray, radius_m: float) -> String:
	return str(_seed_tag(world_seed)) + "/" + SECTOR_CACHE.sector_key(c, world_seed) + "/" + str(int(radius_m))


static func _cliff_fall_site_exact(c: Vector3, world_seed: PackedByteArray, radius_m: float) -> Dictionary:
	var sea: float = sea_level(world_seed)
	var ref: Vector3 = Vector3.UP if absf(c.y) < 0.9 else Vector3.RIGHT
	var e0: Vector3 = ref.cross(c).normalized()
	var n0: Vector3 = c.cross(e0).normalized()
	# Stage 1: a coarse grid over the search disc (16 m cells).
	var step: float = 16.0
	var n_cells: int = maxi(1, int(radius_m / step))
	var cands: Array = []
	for ix in range(-n_cells, n_cells + 1):
		for iz in range(-n_cells, n_cells + 1):
			var off: Vector3 = e0 * (float(ix) * step) + n0 * (float(iz) * step)
			if off.length() > radius_m:
				continue
			var d0: Vector3 = (c + off / ROCK_FIELD_RADIUS).normalized()
			var h0: float = terrain_height_carved(d0, world_seed)
			if h0 < sea + 6.0:
				continue
			var sl: float = _downhill_grad(d0, world_seed).length()
			if sl >= 0.35:
				cands.append({"d": d0, "sl": sl, "h": h0})
	cands.sort_custom(func(a, b): return a.sl > b.sl)
	# Stage 2: refine the best coarse points at 2.5 m and walk the fall line.
	var best: Dictionary = {}
	var best_score: float = 0.0
	var fine_step: float = 2.5
	for ci in range(mini(cands.size(), 6)):
		var cd: Vector3 = cands[ci].d
		var top_d: Vector3 = Vector3.ZERO
		var top_sl: float = 0.0
		var top_h: float = 0.0
		for ix in range(-3, 4):
			for iz in range(-3, 4):
				var dd: Vector3 = (cd + (e0 * float(ix) + n0 * float(iz)) * (fine_step / ROCK_FIELD_RADIUS)).normalized()
				var hh: float = terrain_height_carved(dd, world_seed)
				if hh < sea + 6.0:
					continue
				var s2: float = _downhill_grad(dd, world_seed).length()
				if s2 > top_sl:
					top_sl = s2
					top_d = dd
					top_h = hh
		if top_sl < CLIFF_FALL_MIN_SLOPE:
			continue
		var score: float = top_sl * minf(top_h - sea, 120.0)
		if score <= best_score:
			continue
		var pts: Array = [{"dir": top_d, "h": top_h}]
		var cur: Vector3 = top_d
		var ch: float = top_h
		for _s in range(CLIFF_FALL_STEPS):
			var gg: Vector3 = _downhill_grad(cur, world_seed)
			var gl: float = gg.length()
			if gl < 0.10:
				break
			cur = (cur - (gg / gl) * (CLIFF_FALL_STEP_M / ROCK_FIELD_RADIUS)).normalized()
			var nh: float = terrain_height_carved(cur, world_seed)
			if nh > ch + 0.08:
				break
			ch = nh
			pts.append({"dir": cur, "h": ch})
		while pts.size() > 4:
			var a1: float = float(pts[pts.size() - 3]["h"])
			var a2: float = float(pts[pts.size() - 2]["h"])
			var a3: float = float(pts[pts.size() - 1]["h"])
			if a2 - a3 < 0.20 and a1 - a2 < 0.20:
				pts.pop_back()
			else:
				break
		var drop2: float = float(pts[0]["h"]) - float(pts[pts.size() - 1]["h"])
		if drop2 < CLIFF_FALL_MIN_DROP or pts.size() < 4:
			continue
		best_score = score
		var top: Vector3 = pts[0]["dir"]
		var bot: Vector3 = pts[pts.size() - 1]["dir"]
		var fall: Vector3 = bot - top
		fall = fall - top * fall.dot(top)
		fall = fall.normalized() if fall.length() > 1e-7 else e0
		var side: Vector3 = top.cross(fall).normalized()
		best = {"top": top, "bottom": bot, "top_h": float(pts[0]["h"]), "bottom_h": float(pts[pts.size() - 1]["h"]),
			"drop": drop2, "side": side, "points": pts, "score": score}
	return best


## The ribbon arrays for one fall site in planet-relative coordinates
## (verts, uvs, normals, indices) -- a quad strip down the fall line.
static func waterfall_ribbon_arrays(site: Dictionary, radius: float = ROCK_FIELD_RADIUS) -> Array:
	var pts: Array = site.get("points", [])
	var side: Vector3 = site.get("side", Vector3.ZERO)
	if pts.size() < 2 or side == Vector3.ZERO:
		return []
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var n: int = pts.size()
	for i in range(n):
		var dd: Vector3 = pts[i]["dir"]
		var hh: float = float(pts[i]["h"])
		var t: float = float(i) / float(n - 1)
		var w: float = CLIFF_FALL_WIDTH_M * (1.0 + 0.35 * t)
		var a: float = w / radius
		var dl: Vector3 = dd.rotated(side, a).normalized()
		var dr: Vector3 = dd.rotated(side, -a).normalized()
		verts.append(dl * (radius + hh + 0.30))
		verts.append(dr * (radius + hh + 0.30))
		uvs.append(Vector2(0.0, t))
		uvs.append(Vector2(1.0, t))
		norms.append(dd)
		norms.append(dd)
	for i in range(n - 1):
		var a0: int = i * 2
		idx.append(a0)
		idx.append(a0 + 1)
		idx.append(a0 + 2)
		idx.append(a0 + 1)
		idx.append(a0 + 3)
		idx.append(a0 + 2)
	return [verts, uvs, norms, idx]


## -- ROUND 35 COASTLINE LAYER -------------------------------------------
## A pure, seed-deterministic coastline layer that composes over the natural
## landfield. The old outline came from one low-frequency noise band plus
## radial domes, so continents read as lone blobs (one as a face, the main
## one as an oval sliced by the cove slit). `coastline_offset(dir, seed)` is
## a signed push/pull field (bays, peninsulas, headlands, asymmetric lobes,
## offshore islet chains) built only from the existing deterministic value
## noise and seed salt; no RNG, no hash order, no clock.
## `coastline_land_delta(dir, seed)` gates it to the coastal land band and the
## anchor-free directions, and `coastline_raw(dir, seed)` feeds it into the
## natural raw height (the analytic landfield) and into the Sundered backend,
## which composes on `coastline_raw`.
## Anchors kept zero: spawn plateau/apron (inside 0.42 rad, with the shield
## reaching farther in broad lobes so bay heads do not sit on one circle),
## cove/capitol flat, island + moat, mountain lake, Sun Pans atoll, polar caps
## the Sundered Strait and the T149 stone river-valley/waterfall corridor.
## High inland land stays untouched (the layer fades out by land 0.92), so the
## ring range crests and snow interior keep their mass.
const COAST_LAND_AMP: float = 0.55
## The Sundered Sea's authored deep-garden beds (same chart coords as
## TerrainProvider.DEEP_BED_CHART). The coast layer stays zero around each
## so the gardens keep their measured water columns under the home law too.
const DEEP_BED_COAST_GUARD: Array = [
	[0.40, -0.07], [0.45, 0.00], [0.50, 0.07],
	[0.58, -0.04], [0.64, 0.00], [0.70, 0.04],
]

## The signed coastline push/pull at one direction, clamped to [-2.2, 2.8].
## Positive pushes the coast seaward (peninsulas, headlands, islets);
## negative cuts bays and inlets. Pure function of (dir, seed); sector-cached.
static func coastline_offset(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var cached = _coast_cache.get_value(dn, world_seed)
	if cached != null:
		return float(cached)
	var salt: int = _seed_salt(world_seed, "coastline_round35_b")
	# Domain warp: bends the coast features so they do not read as radial lobes.
	var wv := Vector3(_vnoise(dn, salt + 1, 2.1), _vnoise(dn, salt + 2, 2.4), _vnoise(dn, salt + 3, 2.8)) - Vector3(0.5, 0.5, 0.5)
	var dw: Vector3 = (dn + wv * 0.42).normalized()
	var n_low: float = _vnoise(dw, salt + 4, 2.7)
	var n_mid: float = _vnoise(dw, salt + 5, 6.7)
	var n_hi: float = _vnoise(dw, salt + 6, 14.3)
	var n_fine: float = _vnoise(dw, salt + 7, 29.0)
	var s_low: float = (n_low - 0.5) * 2.0
	var s_mid: float = (n_mid - 0.5) * 2.0
	var s_hi: float = (n_hi - 0.5) * 2.0
	var s_fine: float = (n_fine - 0.5) * 2.0
	# Broad one-sided lobes: a wide bay on some coasts, a long peninsula on others.
	var bay_lobe: float = smoothstep(0.42, 0.66, _vnoise(dw, salt + 8, 1.55))
	var bay_lobe_b: float = smoothstep(0.45, 0.68, _vnoise(dw, salt + 12, 1.35))
	var head_lobe: float = smoothstep(0.58, 0.80, _vnoise(dw, salt + 9, 1.75))
	var head_lobe_b: float = smoothstep(0.60, 0.82, _vnoise(dw, salt + 13, 1.90))
	var push: float = 0.85 * s_low + 0.35 * s_mid + 0.10 * s_hi + 0.03 * s_fine - 1.10 * bay_lobe - 0.85 * bay_lobe_b + 1.15 * head_lobe + 0.95 * head_lobe_b
	# Offshore islets: crests of a mid-high ridge field, only in discrete patches.
	var isl_r: float = 1.0 - absf(2.0 * _vnoise(dw, salt + 10, 31.0) - 1.0)
	var isl_patch: float = smoothstep(0.70, 0.87, _vnoise(dw, salt + 11, 6.3))
	push += 0.18 * smoothstep(0.94, 0.995, isl_r) * isl_patch
	var out: float = clampf(push, -2.2, 2.8)
	_coast_cache.set_value(dn, world_seed, out)
	return out

## The anchor shield: zero on the authored seats and their dry/water anchors.
static var _coast_valley_busy: bool = false
## Round 35: rock/boulder dry redraws stay on the pre-coast field so the
## Julia prop-scatter parity (seed + face only) is unchanged by the coast law.
static var _coast_bypass: int = 0
static func _coastline_gate(d: Vector3, world_seed: PackedByteArray = PackedByteArray()) -> float:
	var gate: float = 1.0
	var ang_spawn: float = d.angle_to(SPAWN_CENTER)
	var spawn_in: float = 0.42
	if world_seed.size() > 0:
		# The coastal shield stays solid out to the plateau cap (0.42 rad) and
		# reaches farther in broad lobes, so bay heads do not sit on one circle.
		var salt: int = _seed_salt(world_seed, "coastline_round35_b")
		spawn_in += 0.06 * smoothstep(0.35, 0.75, _vnoise(d, salt + 20, 2.2))
	gate *= smoothstep(spawn_in, spawn_in + 0.05, ang_spawn)
	if gate <= 0.0:
		return 0.0
	gate *= 1.0 - clampf(_cove_window(d), 0.0, 1.0)
	if gate <= 0.0:
		return 0.0
	var ang_isl: float = d.angle_to(ISLAND_CENTER.normalized())
	gate *= smoothstep(ISLAND_MOAT_OUTER + 0.004, ISLAND_MOAT_OUTER + 0.024, ang_isl)
	if gate <= 0.0:
		return 0.0
	var ang_lake: float = d.angle_to(LAKE_CENTER.normalized())
	gate *= smoothstep(LAKE_RADIUS_ANG * 1.35, LAKE_RADIUS_ANG * 2.3, ang_lake)
	if gate <= 0.0:
		return 0.0
	var ang_pans: float = d.angle_to(sun_pans_dir())
	gate *= smoothstep(SUN_PANS_ANG * 1.1, SUN_PANS_ANG * 2.5, ang_pans)
	if gate <= 0.0:
		return 0.0
	var pole_ang: float = acos(clampf(absf(d.y), -1.0, 1.0))
	gate *= smoothstep(POLAR_CAP_ANG, POLAR_CAP_ANG + 0.08, pole_ang)
	if gate <= 0.0:
		return 0.0
	var ang_strait: float = d.angle_to(strait_center_dir())
	gate *= smoothstep(0.32, 0.40, ang_strait)
	if gate <= 0.0:
		return 0.0
	var coast_swamp: Vector3 = SWAMP_SITE_DIR.normalized()
	gate *= smoothstep(0.008, 0.016, d.angle_to(coast_swamp))
	if gate <= 0.0:
		return 0.0
	var CoastBackend = preload("res://scenes/worlds/backend_sundered.gd")
	for bed in DEEP_BED_COAST_GUARD:
		var bed_dir: Vector3 = CoastBackend.from_chart(float(bed[0]), float(bed[1]))
		gate *= smoothstep(0.022, 0.040, d.angle_to(bed_dir))
		if gate <= 0.0:
			return 0.0
	if world_seed.size() > 0 and not _coast_valley_busy:
		# T149 stone valley + waterfall: keep the seeded major-drop river's
		# valley corridor off the coastline layer so its dry banks and cliff
		# face stay the same landmark (its old mouth was a bay before this).
		# The reentrancy flag lets a backend/hydrology trace that reads the
		# coast law while the valley pick is being built skip this guard.
		_coast_valley_busy = true
		var vpick: Dictionary = major_river_spec(world_seed)
		_coast_valley_busy = false
		if not vpick.is_empty():
			var vpath: PackedVector3Array = vpick["spec"].path
			var guard_ang: float = maxf(0.030, Hydro.RIVER_RADIUS_ANG * STONE_VALLEY_REACH_K)
			var near_valley: float = 1e9
			for p in vpath:
				near_valley = minf(near_valley, d.angle_to(p))
			gate *= smoothstep(guard_ang * 0.8, guard_ang, near_valley)
			if gate <= 0.0:
				return 0.0
	return gate

## The signed land-mass delta at one direction (added to the natural land field
## before the height law). Pure function of (dir, seed): the coastal band and
## anchor shield are fields of direction; no lookup is random.
static func coastline_land_delta(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var gate: float = _coastline_gate(dn, world_seed)
	if gate <= 0.0:
		return 0.0
	var land0: float = _land_mass_seeded(dn, world_seed)
	var band: float = smoothstep(0.015, 0.10, land0) * (1.0 - smoothstep(0.74, 0.92, land0))
	if band <= 0.0:
		return 0.0
	var shape: float = (COAST_LAND_AMP * coastline_offset(dn, world_seed) - 0.14) * band * gate
	return clampf(shape, -0.85, 0.48)

## The natural landfield WITH the coastline layer (before the sculpt tail and
## shape detail). The Sundered backend also composes on this function, so the
## authored strait is cut into the same coast the walking law sees.
static func coastline_raw(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var delta: float = coastline_land_delta(dn, world_seed)
	if delta == 0.0:
		return clampf(_natural_raw(d, world_seed), -TERRAIN_MAX, TERRAIN_MAX)
	var sea: float = sea_level(world_seed)
	var salt: int = _seed_salt(world_seed, "terrain")
	var land0: float = _land_mass_seeded(dn, world_seed)
	var land1: float = clampf(land0 + delta, 0.0, 1.0)
	return clampf(_raw_height_from_land(dn, sea, salt, land1), -TERRAIN_MAX, TERRAIN_MAX)


## The NATURAL analytic raw field (shelf -> land -> hills -> mountains
## -> native lake bowl), WITHOUT the island/moat/spawn tail. Named and
## public so authored backends can COMPOSE over the home world
## (sundered_sea: carve the strait INTO the natural land) instead of
## reimplementing geology. Bit-identical to the pre-seam analytic
## body: same band law, same noise streams, same TERRAIN_MAX clamp.
static func _natural_raw(d: Vector3, world_seed: PackedByteArray) -> float:
	var sea: float = sea_level(world_seed)
	var salt: int = _seed_salt(world_seed, "terrain")
	var land: float = _land_mass_seeded(d, world_seed)
	return _raw_height_from_land(d, sea, salt, land)


## The shared raw-height body for a given land mass: the analytic natural
## field and the coastline layer both call this, so the coast can move the
## land mass without changing the height dialect anywhere else.
static func _raw_height_from_land(d: Vector3, sea: float, salt: int, land: float) -> float:
	var ocean_floor: float = sea - (OCEAN_DEPTH_MIN + OCEAN_DEPTH_SPAN * _vnoise(d, salt + 7, 6.0))
	var land_h: float = -3.0 + land * 17.0
	var inland: float = smoothstep(0.18, 0.5, land)
	land_h += inland * (_vnoise(d, salt + 4, 9.0) * 6.0 - 2.0)
	var mnoise: float = _vnoise(d, salt + 3, 3.0)
	var mask: float = smoothstep(0.62, 0.94, mnoise) * smoothstep(0.35, 0.6, land)
	# THE RANGE RETUNE: the far chain rides MOUNTAIN_AMP (the shared
	# mountain stream with the home ring) - the old inlined cap left
	# the far continents hill-sized (measured: 93 m peak on the old
	# law). The powder keeps the crest family; wider mask band keeps
	# the carve slope inside the continuity bound.
	land_h += mask * pow(mnoise, 2.2) * MOUNTAIN_AMP
	# THE HOME-ANCHORED RING RANGE: real mountains on the boot's own
	# continent - a ring band 0.26..0.74 rad around the SPAWN, sampled
	# in the spawn's polar frame (bearing phi + ring distance), so the
	# projection is continuous (no seam law) and RADIAL walks see
	# gentle slope: climb rides the ramp, crest arcs ride the bearing.
	var ang_boot: float = d.angle_to(SPAWN_CENTER)
	var ramp: float = smoothstep(RING_R0, RING_R1, ang_boot) \
		* (1.0 - smoothstep(RING_R1, RING_R2, ang_boot))
	if ramp > 0.0:
		var east: Vector3 = Vector3(0.0, 1.0, 0.0).cross(SPAWN_CENTER).normalized()
		var north: Vector3 = SPAWN_CENTER.cross(east).normalized()
		var phi: float = atan2(d.dot(north), d.dot(east))
		var pf: Vector3 = Vector3(cos(phi), sin(phi), ang_boot)  # ring-continuous coords
		var crest_noise: float = _vnoise(pf, salt + 21, 0.55)
		var crest: float = 1.0 - absf(2.0 * crest_noise - 1.0)  # zero-crossing ridge arcs
		var blobs: float = _vnoise(pf, salt + 22, 0.9)
		var chain_gate: float = smoothstep(RING_T_LO, RING_T_LO + 0.2, blobs) \
			* (1.0 - smoothstep(RING_T_HI, RING_T_HI + 0.25, blobs))
		var land_gate: float = smoothstep(0.20, 0.34, land)
		land_h += ramp * chain_gate * (0.35 + 0.65 * pow(crest, 1.6)) * land_gate * MOUNTAIN_AMP
	# THE POLAR RELIEF (v12): a masked mountain stream on the ice caps so
	# the caps read as broken country, not a flat pancake. The mask rides
	# the cap strength, so the coast still ramps gently (continuity).
	var cap_r: float = _polar_cap(d)
	if cap_r > 0.0:
		var cap_noise: float = _vnoise(d, salt + 31, 4.0)
		var cap_mask: float = smoothstep(0.55, 0.92, cap_noise) * smoothstep(0.35, 0.7, land)
		land_h += cap_r * cap_mask * pow(cap_noise, 2.0) * POLAR_RELIEF_AMP
	var h: float = minf(lerpf(ocean_floor, land_h, smoothstep(0.0, 0.18, land)), TERRAIN_MAX)
	var bowl: float = _lake_bowl(d) * smoothstep(0.1, 0.3, land)
	if bowl > 0.0:
		h = lerpf(h, sea - LAKE_DROP, bowl)
	return h


## The SHARED sculpt + spawn tail (island + moat, spawn plaza, dry
## apron): applied over whichever landfield was installed, so the ferry
## crossing and the dry boot survive ANY backend. `island_floor` is the
## number the island's lower ramp blends from (the analytic seafloor
## field on the native path, the flat nominal floor under a backend).
static func _sculpt_and_spawn(d: Vector3, h_in: float, sea: float, island_floor: float) -> float:
	d = d.normalized()
	var h: float = h_in
	# THE BOOT COVE (the authored vista law, rides over ANY backend):
	# a shelf-city strand + sea notch cut into the homeland's own
	# plain on the cove bearing, ring-shaped in the spawn frame. First
	# the CITY FLAT (lift overrides the ring-range massif where the
	# window holds -- the strand is authored, not noise), then the
	# SEA cut OUTSIDE the flat rim out to the homeland reach.
	var cove_w: float = _cove_window(d)
	if cove_w > 0.0:
		var ang_cove: float = d.angle_to(SPAWN_CENTER)
		# The city flat: between the flat rings the strand floors at
		# sea + lift (an authored bench, ramping at both rims).
		if ang_cove < CAPITOL_FLAT_OUT_ANG:
			# The city bench: full authored lift inside the flat ring,
			# ramping UP only at the inland rim (the strand keeps its
			# sea+lift height to the water -- no headland wall between
			# the city and the cove).
			var inner: float = smoothstep(0.0, CAPITOL_FLAT_IN_ANG, ang_cove)
			h = lerpf(h, sea + cove_w * CAPITOL_BASE_LIFT, \
				clampf(cove_w * inner, 0.0, 1.0))
		else:
			# THE COVE SHELF: outside the flat rim the authored shelf
			# (bank -> strand -> beach -> seabed) replaces the natural
			# ground whole where the window holds, so the bench rim stays
			# continuous and a real waterline crosses the beach.
			h = lerpf(h, cove_shelf_h(ang_cove, sea), clampf(cove_w, 0.0, 1.0))
	# The island: volcanic plateau rising from the (floor) strait.
	# The tier OVERLAYS the base field (lerp, not max): the ring-range
	# crest or any other massif lives on the seat otherwise - the W5
	# law pins the top at EXACTLY sea+22 under any seed.
	var isl: float = _island_shape(d)
	if isl > 0.0:
		var top: float = sea + 2.0 + isl * ISLAND_PLATEAU
		h = lerpf(h, maxf(island_floor, lerpf(island_floor, top, isl)), isl)
	# The moat: a deep channel ringing the island (the ferry's
	# crossing, cut even where the continent reaches).
	var ang_isl: float = d.angle_to(ISLAND_CENTER)
	if ang_isl > ISLAND_ANGULAR_REACH and ang_isl < ISLAND_MOAT_OUTER:
		h = minf(h, sea - ISLAND_MOAT_DEPTH)
	# Spawn plaza: flatten last -- the boot always lands on known
	# ground (ramp reaches full flat at half the plaza radius).
	var ang_spawn: float = d.angle_to(SPAWN_CENTER)
	var flat_ang: float = plaza_flat_ang()
	if ang_spawn < flat_ang:
		var t: float = 1.0 - ang_spawn / flat_ang
		h = lerpf(h, SPAWN_HEIGHT, smoothstep(0.0, 1.0, clampf(t * 2.5, 0.0, 1.0)))
	# Spawn shore apron (see the const block): from the plaza edge out
	# to SPAWN_APRON_ANG the land floors to just above the sea line,
	# ramping down from the plaza height. The floor meets the plaza at
	# exactly SPAWN_HEIGHT (continuous) and ends at sea + margin (the
	# worst-case step down to the natural dome terrain stays under the
	# 4 m ramp-continuity bound the probe pins).
	# THE COVE YIELD: inside the cove window beyond the city flat the
	# apron STANDS DOWN -- the authored bay is the coast there, and
	# the apron's max() would raise the cove water back to dry land.
	var ang_apron: float = d.angle_to(SPAWN_CENTER)
	var apron_skip: bool = cove_w > 0.1 and ang_apron >= CAPITOL_FLAT_OUT_ANG
	if ang_apron >= flat_ang and ang_apron < SPAWN_APRON_OUTER_ANG and not apron_skip:
		var apron_floor: float = sea + SPAWN_APRON_SEA_MARGIN
		if ang_apron < SPAWN_APRON_ANG:
			var t_apron: float = 1.0 - (ang_apron - flat_ang) / (SPAWN_APRON_ANG - flat_ang)
			apron_floor = lerpf(sea + SPAWN_APRON_SEA_MARGIN, SPAWN_HEIGHT, smoothstep(0.0, 1.0, t_apron))
		h = maxf(h, apron_floor)
	return h


## Rock specs for a face. Pure function of the seed: a fresh RNG is
## seeded from the face's derived bytes every call, so any process on
## any machine derives identical content. Dirs too close to the spawn
## shore are RE-DRAWN (never dropped: the count contract 20..34 holds)
## so no walk-over cap ever covers the spawn plaza, and WATER draws
## re-roll the same way -- rocks belong on dry ground (they skipped at
## draw time put them all in the bay on wet-side faces). v4 DENSITY:
## the count carries the face's real ground footprint (~251 km2 at the
## 20 km scale) -- 2..5 rocks put the nearest stone kilometers off.
## v4 SITE COVERAGE (the corner-face fix): the old 70/30
## center/corner draws hug the cell CENTROID -- the boot sits in a
## near-face corner, and the whole visible boot arc went prop-bare
## (measured by tests/probe_prop_density). The draw is BARYCENTRIC
## now (center 0.25 + two corner verts 0.35/0.40): the sites cover
## the whole Voronoi cell evenly, boot corners included. The convex
## mix of the cell's four points cannot leave the cell, and the
## spawn-clear/water redraws below stay the guards.
## THE HOT-PATH CACHE: the walk-over provider calls this EVERY walk
## step, so the array memoizes per (world seed, face) on the
## LRU_CACHE primitive (bounds evict, capacity 64 faces -- the
## streamed set + its neighbors live well inside).
static var _rock_specs_cache = LRU_CACHE.new(64)
static func rock_specs(world_seed: PackedByteArray, face: int) -> Array:
	var ckey: String = str(world_seed) + "/" + str(face)
	var cached = _rock_specs_cache.get_value(ckey)
	if cached != null:
		return cached
	# PRESOLVE (perf-bridge Facet 3): a validated offline artifact
	# (core/world/presolve_props.gd) serves the specs without deriving the
	# PCG32 stream. Installed only when it matches this seed+ruleset on a
	# sample; absent/mismatched -> the analytic law below runs.
	if not _presolve_rocks.is_empty() and _presolve_seed == world_seed and _presolve_rocks.has(face):
		var pspecs: Array = _presolve_rocks[face]
		_rock_specs_cache.set_value(ckey, pspecs)
		return pspecs
	var bytes: PackedByteArray = face_seed_bytes(world_seed, face)
	# Fold the 32 seed bytes into one 64-bit RNG seed.
	var acc: int = 0
	for b in bytes:
		acc = (acc * 256 + b) % 9007199254740991
	var rng := RandomNumberGenerator.new()
	rng.seed = acc

	var count: int = rng.randi_range(20, 34)
	var center: Vector3 = Faces.face_center(face)

	var specs: Array = []
	for i in range(count):
		# Direction: BARYCENTRIC draw (v4 site coverage law -- see the
		# header block: center 0.25 + two corner verts 0.35/0.40, so
		# sites cover the whole Voronoi cell, boot corners included).
		# Spawn-adjacent draws (bounded: at most 4 redraws, then the
		# last draw stands -- deterministic on every machine).
		var verts: PackedInt32Array = Faces.face_vertices(face)
		var v: Vector3 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
		var v2: Vector3 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
		var dir: Vector3 = (center * 0.25 + v * 0.35 + v2 * 0.40).normalized()
		# THE PAVING IS CLEAR OF ROCKS TOO: a world that widens its plaza flat
		# widens this exclusion with it, or a rock cap stands 7.5 m proud of the
		# paving the village seats on (the walk law counts the cap).
		var clear_ang: float = maxf(SPAWN_CLEAR_ANG, plaza_flat_full_ang())
		for _try in range(4):
			if dir.angle_to(SPAWN_CENTER) >= clear_ang:
				break
			v = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			v2 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			dir = (center * 0.25 + v * 0.35 + v2 * 0.40).normalized()
		# THE DRY REDRAW (v4): a rock whose draw landed underwater re-rolls
		# the same way the spawn-clear redraw does -- bounded, so on an
		# all-water roll the last draw stands (deterministic; the site
		# pass still water-skips it, but a wet-side face never loses its
		# stones to the bay).
		var sea_rock: float = sea_level(world_seed)
		_coast_bypass += 1
		for _try in range(6):
			if terrain_height(dir, world_seed) >= sea_rock - 0.6:
				break
			v = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			v2 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			dir = (center * 0.25 + v * 0.35 + v2 * 0.40).normalized()
		_coast_bypass -= 1
		var spec := RockSpec.new()
		spec.dir = dir
		spec.scale = rng.randf_range(1.0, 2.2)
		spec.yaw = rng.randf_range(0.0, TAU)
		specs.append(spec)
	_rock_specs_cache.set_value(ckey, specs)
	return specs


## Boulder specs: 2-3 per face (v4 density: 1-2 left the homelands
## with one climbable boulder per hundreds of km2 at the planet
## scale) -- the VARIETY LAW is universal: any
## streamed set (a face + its 3 neighbors) always carries climbing
## content, so the guarantee is every face, not a lucky subset. Same seed
## discipline as rocks (independent derived stream, so adding
## boulders never reshuffles the rocks). Spawn-adjacent draws are
## re-rolled.
static func boulder_specs(world_seed: PackedByteArray, face: int) -> Array:
	# PRESOLVE (perf-bridge Facet 3): see rock_specs.
	if not _presolve_boulders.is_empty() and _presolve_seed == world_seed and _presolve_boulders.has(face):
		return _presolve_boulders[face]
	var bytes: PackedByteArray = SeedChain.derive_seed(
		[world_seed], "terrain/%s/boulders/%d" % [RULESET_VERSION, face])
	var acc: int = 0
	for b in bytes:
		acc = (acc * 256 + b) % 9007199254740991
	var rng := RandomNumberGenerator.new()
	rng.seed = acc

	var count: int = 2 + rng.randi_range(0, 1)
	var center: Vector3 = Faces.face_center(face)
	var specs: Array = []
	for i in range(count):
		var verts: PackedInt32Array = Faces.face_vertices(face)
		var v: Vector3 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
		var v2b: Vector3 = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
		var dir: Vector3 = (center * 0.25 + v * 0.35 + v2b * 0.40).normalized()
		# The paving exclusion, same law as the rock draw above.
		var clear_ang_b: float = maxf(SPAWN_CLEAR_ANG, plaza_flat_full_ang())
		for _try in range(4):
			if dir.angle_to(SPAWN_CENTER) >= clear_ang_b:
				break
			v = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			v2b = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			dir = (center * 0.25 + v * 0.35 + v2b * 0.40).normalized()
		# THE DRY REDRAW (v4, same bounded law as the rocks): a boulder
		# draw landing in the water keeps its climbable count on dry
		# ground wherever the face holds any.
		var sea_b: float = sea_level(world_seed)
		_coast_bypass += 1
		for _try in range(6):
			if terrain_height(dir, world_seed) >= sea_b - 0.6:
				break
			v = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			v2b = Icosahedral.VERTICES[verts[rng.randi_range(0, 2)]].normalized()
			dir = (center * 0.25 + v * 0.35 + v2b * 0.40).normalized()
		_coast_bypass -= 1

		var spec := BoulderSpec.new()
		spec.dir = dir
		spec.radius = rng.randf_range(3.5, 6.5)
		spec.yaw = rng.randf_range(0.0, TAU)
		specs.append(spec)
	return specs


## Stable fingerprint of a face's content (probe/determinism aid).
static func fingerprint(world_seed: PackedByteArray, face: int) -> String:
	var specs: Array = rock_specs(world_seed, face)
	var parts: PackedStringArray = PackedStringArray()
	for s in specs:
		parts.append("%s|%.4f|%.4f" % [s.dir, s.scale, s.yaw])
	return "%d rocks: %s" % [specs.size(), "; ".join(parts)]


# -- v3 CLIMATE ARC (prd-terrain.md slice 1) ---------------------------

## Stable biome integer codes (inner-class pattern like RockSpec).
## NEVER rennumber -- saves/worlds derive content from these.
class BiomeId:
	const OCEAN_DEEP: int = 0
	const OCEAN_SHELF: int = 1
	const SHORE: int = 2
	const ALPINE: int = 3
	const TUNDRA: int = 4
	const DESERT: int = 5
	const SWAMP: int = 6
	const TAIGA: int = 7
	const FOREST: int = 8
	const GRASSLAND: int = 9
	const ALPINE_MEADOW: int = 10
	const LAKE: int = 11
	const RIVER: int = 12
	# THE VARIETY LAW (appended 13..16; NEVER renumber - the old ids
	# untouched - saves/worlds derive content from these).
	const JUNGLE: int = 13
	const SAVANNA: int = 14
	const STEPPE: int = 15
	const BADLANDS: int = 16
	const LAST: int = BADLANDS


## Land boundary for the ocean bands (same _land_mass the height law
## reads: below this the heightfield is underwater).
const OCEAN_LAND_LINE: float = 0.18

## -- THE ROCK FIELD (the density layer) --------------------------------
## Rocks come in TWO layers, the way a scatter pipeline separates hero
## props from procedural fill:
##
##   LANDMARKS -- `rock_specs(face)`, a fixed 20-34 per face, rare and
##                large. Written for the retired whole-face streamer, where
##                a face WAS the streamed set. Under the clipmap only a few
##                km2 of a 251 km2 face are live, so these land mostly
##                outside the near view (measured: 0 rocks in the 97 chunks
##                a boot builds).
##   FIELD     -- this law. A density per km2 per biome, modulated by
##                slope, elevation and a patch noise, derived per prop
##                CHUNK from the chunk's own seed. That is the same shape
##                trees/details/stones already use, so it fills the near
##                view and re-derives identically on every machine.
##
## Both layers are walk-over caps: `rock_top_height` unions them, so the
## renderer and the walker can never disagree about where a rock is.
## Boulders stay per-face: they are the rare CLIMBABLE landmarks, and
## their colliders are what the mantle raycast reads.
##
## The table is rocks per km2 at slope 0 and sea level; the field then
## multiplies by slope (talus gathers under cliffs), elevation (the
## highlands are stonier than the lowlands) and a patch noise (fields and
## scree runs, not an even dusting). See rock_field_specs.
## T146 raised the table ~8-9x: the round-18 field (7 rocks/km2 on grassland,
## 0.42-1.38 m radius) read as an empty plain, not the boulder-strewn meadow
## of the references. Every row keeps its ordering (highlands still out-rock
## the plain; test_rock_field pins it).
const ROCK_FIELD_DENSITY_KM2 := {
	BiomeId.ALPINE: 190.0,
	BiomeId.BADLANDS: 165.0,
	BiomeId.TUNDRA: 140.0,
	BiomeId.ALPINE_MEADOW: 100.0,
	BiomeId.TAIGA: 85.0,
	BiomeId.STEPPE: 75.0,
	BiomeId.FOREST: 70.0,
	BiomeId.SAVANNA: 70.0,
	BiomeId.SHORE: 55.0,
	BiomeId.GRASSLAND: 60.0,
	BiomeId.DESERT: 40.0,
	BiomeId.JUNGLE: 35.0,
	BiomeId.SWAMP: 25.0,
}
## The field's addressing depth. It MUST match the prop layer's chunk
## depth, because that is what makes one chunk's rocks derivable by both
## the renderer (which owns the chunk) and the walk law (which owns a
## direction): same key, same list, no bookkeeping.
const ROCK_FIELD_DEPTH: int = 6
## The canon planet radius the density table is quoted at (chunk area
## scales with radius^2, so the count must be computed at a known radius).
const ROCK_FIELD_RADIUS: float = 20000.0
## Field rocks are smaller than landmarks: they read as individual stones
## (0.42..1.38 m radius at scale 1.0), not as the landmark boulders.
const ROCK_FIELD_SCALE_MIN: float = 0.35
const ROCK_FIELD_SCALE_MAX: float = 1.15
## T146 MEADOW BOULDERS: the field stone size is multiplied by the biome's
## own factor (a lush meadow or savanna holds big rounded boulders, a swamp
## or shore smaller ones) and lifted by the slope (talus under cliffs), so
## rock size reads the biome and the lie of the land.
const ROCK_FIELD_BIOME_SCALE := {
	BiomeId.ALPINE: 1.60,
	BiomeId.BADLANDS: 1.60,
	BiomeId.TUNDRA: 1.55,
	BiomeId.SAVANNA: 1.45,
	BiomeId.GRASSLAND: 1.35,
	BiomeId.ALPINE_MEADOW: 1.35,
	BiomeId.FOREST: 1.30,
	BiomeId.TAIGA: 1.25,
	BiomeId.JUNGLE: 1.25,
	BiomeId.DESERT: 1.25,
	BiomeId.STEPPE: 1.20,
	BiomeId.SHORE: 1.20,
	BiomeId.SWAMP: 1.15,
}
const ROCK_FIELD_SLOPE_SCALE: float = 0.35
## Largest scale the law can emit (base max x biome max x slope max): the walk
## law's neighbour reach is sized from this.
const ROCK_FIELD_SCALE_CEIL: float = 3.0
## Cluster law: a share of the field rolls (rising with the patch field) is a
## cluster of 3-6 stones within ROCK_CLUSTER_RADIUS_M of an anchor instead of
## a single stone.
const ROCK_CLUSTER_MIN: int = 3
const ROCK_CLUSTER_MAX: int = 6
const ROCK_CLUSTER_RADIUS_M: float = 3.4
## Shallow-water law: a field stone may stand in standing water up to this
## depth (river and lake stones with a wet dark base); deeper water refuses
## it. The walk law reads the same list, so a wading stone is still ridden over.
const ROCK_WATER_MAX_M: float = 0.85

## THE BOREAL LINE: the split between FOREST and TAIGA on the cold-wet
## ladder. It MUST sit above ALPINE_T or the band is dead: the freeze ladder
## already returned every t < ALPINE_T as ALPINE_MEADOW/TUNDRA, so the green
## ladder's `else TAIGA` could only fire at t == ALPINE_T exactly (measured
## 0/24000 samples -- the band and its 150 trees/km2 were unreachable).
## 0.46 keeps a real boreal belt between the alpine meadows and the forest.
## Pinned by test_biome_reachability.
const TAIGA_T: float = 0.46
## Temperature law bands (fractions, pure in [0,1]).
## THE RANGE-ERA LAPSE: the alpine line sits ~286 m and the snow line
## ~353 m at the subtropical base heat - foothills temperate, summits
## stone. The old 26 m ceiling put the alpine line at ~25 m (home
## plateaus read stone).
const TEMP_LAPSE_CEIL: float = 420.0  # meters of height over which heat falls off
const TEMP_LAPSE_RATE: float = 0.75  # fraction lost over the ceiling

## Moisture cells (wavelength inside a lattice cell; no seam law needed
## at this fidelity -- the noise family's own law).
const MOIST_FREQ_COARSE: float = 3.0
const MOIST_FREQ_FINE: float = 7.0

## Biome resolution thresholds (documented, pinned by probe).
const SNOWLINE_T: float = 0.22   # temperature below this freezes
## The cover a snowy site may still grow: at or past this snow weight the
## scatter layer refuses ground cover (grass, land detail) -- a green blade
## on white paint is the two layers disagreeing about the same ground.
const SNOW_COVER_MAX: float = 0.5
const ALPINE_T: float = 0.34     # freeze-adjacent stone band
const DRY_T: float = 0.32        # moisture below this in warmth = desert
const SWAMP_T: float = 0.68      # moisture above this + low = swamp
## THE LOWLAND MARSH LAW (round 15): the reachable body of SWAMP. The
## basin-ring wetness (climate_swamp_wetness) needs a gated water table
## under a bank, and the hydrology never puts one under dry ground -- so
## SWAMP fired 0/24000. The marsh now also stands on its OWN stream:
## wet lowland that is LOW, WET and GENTLE, arriving in seeded coveys
## (its own "marsh" salt, so no other field reshuffles). The moisture
## gate (SWAMP_T) still outranks it in the biome law, and the homeland
## plains belt is exempt so the spawn stays dry.
const MARSH_LOW_FULL_M: float = 6.0    # rel height above sea: full lowland weight
const MARSH_LOW_FADE_M: float = 18.0   # rel height above sea: lowland fades out
const MARSH_SLOPE_FULL: float = 0.05   # rise/run: gentle ground -> full weight
const MARSH_SLOPE_FADE: float = 0.16   # rise/run: steep ground -> no marsh
const MARSH_HOLLOW_FREQ: float = 8.0   # covey cell (wavelength ~ 0.125 rad)
const MARSH_HOLLOW_LO: float = 0.30    # noise below this: no covey
const MARSH_HOLLOW_HI: float = 0.55    # noise above this: full covey
const MARSH_STEP_ANG: float = 0.002    # slope probe step (~40 m on 20 km)
## THE VARIETY LAW bands (every threshold MEASURED on the live seed;
## each new band pins its OWN axis - the probe membership law
## re-states these so a threshold move that leaks into the wrong band
## is caught, not just "similar").
const JUNGLE_T: float = 0.72     # the tree band above forest heat
const SAVANNA_M: float = 0.55    # hot dry-mid (between dry and green)
const STEPPE_M: float = 0.50     # the reachable semi-arid cut (mild belt)
const BADLANDS_M: float = 0.45   # dry-warm broken country
const BADLANDS_T: float = 0.5
const EROSION_T: float = 0.55    # the badlands' own erosion-stream gate


## Possessive classes, named for the probes: what a climate reading
## resolves to at ONE direction.
class ClimateSample:
	var temperature: float
	var moisture: float
	var land: float
	var height: float
	var biome: int
	var wetness: float  # blend weight toward the biome palette (slice 2)


## THE SNOW COVER (0..1): the one snow law. The ground paints it (colour and
## splat weight) and the scatter layer refuses to grow cover past
## SNOW_COVER_MAX, so the white layer and the green layer cannot disagree.
## The boot apron is excepted: the spawn stays dry-green at any temperature.
static func snow_cover(d: Vector3, temperature: float) -> float:
	if temperature >= SNOWLINE_T + 0.04:
		return 0.0
	if d.normalized().angle_to(SPAWN_CENTER) <= SPAWN_APRON_OUTER_ANG:
		return 0.0
	return clampf((SNOWLINE_T + 0.04 - temperature) / 0.08, 0.0, 1.0)


## THE SNOWLINE SHIFT (round 36): the temperature offset that makes the snow
## line follow the ground's ridges and valleys instead of the latitude/lapse
## ring. Shape weights are the same cached fields that cut gullies and lift
## crests, so the snow gathers in real drainage tongues (cooler shift) and
## leaves wind-scoured crests and shoulders bare (warmer shift), with a slow
## seeded drift and a ridged finger field between them. Zero on average; pure
## of (direction, seed), no height probes.
static func snowline_shift(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var sw: Vector3 = shape_weights(dn, world_seed)
	var salt: int = _seed_salt(world_seed, "snowline")
	var tn: float = _vnoise(dn, salt, 24.0)
	var tongue: float = pow(clampf(1.0 - absf(2.0 * tn - 1.0), 0.0, 1.0), 2.0)
	var drift: float = _vnoise(dn, salt + 1, 7.0) - 0.5
	var shift: float = 0.0
	shift -= 0.100 * smoothstep(0.12, 0.80, sw.x)
	shift -= 0.045 * smoothstep(0.45, 0.90, tongue)
	shift += 0.110 * smoothstep(0.08, 0.55, sw.y)
	shift += 0.050 * drift
	return shift


## The snow cover with the ridge/valley snowline shape applied. The spawn
## apron stays dry-green exactly as the unscoped law keeps it.
static func snow_cover_shaped(d: Vector3, temperature: float, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	if dn.angle_to(SPAWN_CENTER) <= SPAWN_APRON_OUTER_ANG:
		return 0.0
	var t: float = temperature + snowline_shift(dn, world_seed)
	if t >= SNOWLINE_T + 0.04:
		return 0.0
	return clampf((SNOWLINE_T + 0.04 - t) / 0.08, 0.0, 1.0)


## The snow cover at a direction (the temperature read is cached).
static func snow_cover_at(d: Vector3, world_seed: PackedByteArray) -> float:
	return snow_cover_shaped(d, climate_temperature(d, world_seed), world_seed)


## TEMPERATURE: latitude in [0, 1] heat (1 at the equator, 0 at the
## poles, smoothstep), plus altitude lapse, plus seeded noise jitter.
## PERF: sector-memoized (the canonical quantized law -- the mesh pass
## asks temperature at every vertex corner through biome weights).
static var _temperature_cache = SECTOR_CACHE.new()
static func climate_temperature(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var cached = _temperature_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var lat: float = absf(90.0 - rad_to_deg(acos(clampf(d.y, -1.0, 1.0))))
	var t: float = 1.0 - smoothstep(0.0, 90.0, lat)
	var salt: int = _seed_salt(world_seed, "climate_temp")
	var jitter: float = (_vnoise(d, salt, 4.0) - 0.5) * 0.18
	var h: float = terrain_height(d, world_seed)
	# THE SUN PANS HEAT (v11): the atoll's volcanic lift PLUS the lapse
	# exemption -- the base latitude heat at the pans' ocean already
	# clears the desert line (the scan measured t=0.65 at the face),
	# and the pocket keeps ~85% of its ground-level heat at the crest,
	# so the salt pans read DESERT and the skirt keeps the ring.
	var pans_f: float = sun_pans_factor(d)
	var lapse: float = clampf(h, 0.0, TEMP_LAPSE_CEIL) / TEMP_LAPSE_CEIL \
		* TEMP_LAPSE_RATE * (1.0 - 0.85 * pans_f)
	var out: float = clampf(t + jitter - lapse + SUN_PANS_HEAT * pans_f, 0.0, 1.0)
	_temperature_cache.set_value(d, world_seed, out)
	# Note: by construction the output is clamped finite, so the
	# poison guard can never trip here; set_value's bool is ignored.
	return out


## MOISTURE: two octave noises shaped by land (interiors hold more;
## nothing reads below the shore line where sea spray owns the air).
static func climate_moisture(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	# RIVER RIPPLE (prd-terrain.md: rivers make downstream biome edges
	# real): the channel capsule lifts the moisture FIELD continuously,
	# so banks run wetter than their dry cell -- floodplain green on
	# rivers and a natural swamp tendency at their mouths. Pure: the
	# channel law reads only the carved specs (no moisture reads). The
	# RAW field stays exposed for probes (the boost is an exact,
	# checkable delta on top of it).
	var m_raw: float = clampf(climate_moisture_field_cached(d, world_seed), 0.0, 1.0)
	var c: float = river_channel(d, world_seed)
	return clampf(m_raw + Hydro.RIVER_MOIST_BOOST * c, 0.0, 1.0)


## Memoized moisture field for the fused-sample path (pure of (dir, seed)).
static func climate_moisture_field_cached(d: Vector3, world_seed: PackedByteArray) -> float:
	var dn: Vector3 = d.normalized()
	var cached = _moist_field_cache.get_value(dn, world_seed)
	if cached != null:
		return float(cached)
	var out: float = climate_moisture_field(dn, world_seed)
	_moist_field_cache.set_value(dn, world_seed, out)
	return out


## The moisture FIELD law (the raw, ripple-free body the ripple law
## rides: two-octave noise shaped by land; sea air stays moist). The
## ripple lives in climate_moisture; probes pin the boost as the exact
## delta between the two calls at the same direction.
static func climate_moisture_field(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var salt: int = _seed_salt(world_seed, "climate_moist")
	var m: float = 0.62 * _vnoise(d, salt, MOIST_FREQ_COARSE) + 0.38 * _vnoise(d, salt + 1, MOIST_FREQ_FINE)
	# THE SUN PANS DRY (v11): the atoll wrings the air out -- the pans
	# resolve DESERT at the core, the fade rings out through the dry
	# ladder to the wetter coast.
	m -= SUN_PANS_DRY * sun_pans_factor(d)
	var land: float = _land_mass_seeded(d, world_seed)
	if land <= OCEAN_LAND_LINE:
		return clampf(m * 0.4 + 0.5, 0.0, 1.0)  # sea air is moist
	return clampf(m + land * 0.1, 0.0, 1.0)


## THE EROSION FIELD (the variety law's badlands gate): its OWN seed
## salt ("erosion", freq 2.0) on the independent-stream discipline:
## adding the gate never reshuffles the other fields. Range [0, 1].
static func erosion_field(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var salt: int = _seed_salt(world_seed, "erosion")
	return _vnoise(d, salt, 2.0)


## THE BIOME RESOLUTION LAW. Discrete id at one direction. Order
## reads: ocean bands (the land law carries them), then the river
## channel (running water crosses every other band), then standing
## water at ANY height (the LAKE law: the GATED water surface -- the
## same basin+spawn gate the carve uses -- over the carved bed), then
## the damp shore ring, then the freeze ladder, swamp, desert, and
## the green ladder. `height`/`surface` are pre-read by the
## hydrology-aware caller; the plain path reads them itself.
static func climate_biome_at(d: Vector3, world_seed: PackedByteArray, height: float, surface: float) -> int:
	var t: float = climate_temperature(d, world_seed)
	var m: float = climate_moisture(d, world_seed)
	var land: float = _land_mass_seeded(d, world_seed)
	# THE ROAD BRIDGE: a deck crossing reads as LAND (the deck stands
	# above the water line and the road tint paints it - no water band
	# under a solid cartway). Sector-cached, one read per direction.
	var bridge: float = road_state_at(d, world_seed).y
	# Ocean bands by the land law (deep vs shelf by depth).
	if land < OCEAN_LAND_LINE:
		if height < sea_level(world_seed) - OCEAN_SHELF_DEPTH:
			return BiomeId.OCEAN_DEEP
		return BiomeId.OCEAN_SHELF
	# River channel: running water above every other land band (the
	# bridge deck outranks it - see the road bridge law above).
	if river_channel(d, world_seed) > WATER_PAINT_GATE and bridge <= DECK_PIN:
		return BiomeId.RIVER
	# Standing water at ANY elevation (the lake law). The surface is
	# the GATED one (basin + spawn), so this fires only where a real
	# carved bed holds real water -- height here is the CARVED height.
	if surface - height > Hydro.BEACH_MIN and bridge <= DECK_PIN:
		return BiomeId.LAKE
	# Damp shore ring above the waterline.
	if height < sea_level(world_seed) + 1.0:
		return BiomeId.SHORE
	# Freeze ladder (temperature bands, altitude-aware via the lapse
	# already inside temperature).
	if t < SNOWLINE_T:
		return BiomeId.ALPINE if m > 0.45 else BiomeId.TUNDRA
	if t < ALPINE_T:
		return BiomeId.ALPINE_MEADOW if m > 0.5 else BiomeId.TUNDRA
	# Wet hollows: the marsh ring -- gated-adjacent ground near the
	# water surface (the hydrology law carries the gate; see
	# climate_swamp_wetness). Bridge decks outrank the marsh too.
	if m > SWAMP_T and bridge <= DECK_PIN and climate_swamp_wetness(d, world_seed, height, surface) > 0.5:
		return BiomeId.SWAMP
	# THE HOMELAND PLAINS LAW (v4 extension): the boot's belt yields
	# to GRASSLAND outright once the water/freezes/swamp outrankers
	# have had their say (they returned above). The old placement
	# AFTER the green ladder only rescued jungle/savanna splits -- the
	# dry ladder (badlands/desert/steppe) resolved bare starter
	# country INSIDE the belt, so the plains read bare no matter how
	# the density asked (measured: tests/bench_site_deriv, face 18).
	if d.angle_to(SPAWN_CENTER) < HOMELAND_PLAINS_ANG:
		return BiomeId.GRASSLAND
	# THE SWING LADDER (variety): broken country -> desert -> steppe.
	# Badlands first: dry-warm rare broken country on its OWN erosion
	# gate (independent-stream discipline - adding the gate never
	# reshuffles the other fields). Then the dry warmth desert, then
	# the mild semi-arid steppe (mild + below the reachable cut).
	# THE SUN PANS CORE (v11): the atoll's pan floors resolve DESERT
	# outright -- the erosion gate keeps its hold only on the skirt,
	# so the island reads true salt pans inside a broken-country ring.
	if m < BADLANDS_M and t > BADLANDS_T and erosion_field(d, world_seed) >= EROSION_T \
			and sun_pans_factor(d) < 0.55:
		return BiomeId.BADLANDS
	if m < DRY_T and t > 0.55:
		return BiomeId.DESERT
	if m < STEPPE_M and t <= 0.55:
		return BiomeId.STEPPE  # the t-bound keeps the hot dry-mid in savanna
	# THE GREEN LADDER: jungle -> savanna -> forest/taiga -> grassland
	# (jungle = the tree band ABOVE forest heat; tropical coasts ride
	# the temperature split, not an unreachable saturation cut). The
	# savanna holds the HOT DRY-MID band only (m below its own cap -
	# the membership pin caught the m-over edge firing savanna where
	# the ladder had already crossed the jungle side).
	var warm_id: int = BiomeId.GRASSLAND
	if t > JUNGLE_T and m > SAVANNA_M:
		warm_id = BiomeId.JUNGLE
	elif t >= 0.55 and m >= DRY_T and m < SAVANNA_M:
		warm_id = BiomeId.SAVANNA
	elif m > 0.55:
		warm_id = BiomeId.FOREST if t > TAIGA_T else BiomeId.TAIGA
	# (the homeland plains yield fires ABOVE the dry ladder now: the
	# boot belt is grassland once water/freezes/swamp have had their
	# say, so no redundant rescue sits here anymore).
	return warm_id


## THE LOWLAND MARSH HOLLOW GATE (0..1): an independent-seed covey mask
## on its own "marsh" salt, so the marsh reads as patches, not a belt,
## and adding it reshuffles no other field. Pure of (dir, seed).
static func marsh_hollow(d: Vector3, world_seed: PackedByteArray) -> float:
	var salt: int = _seed_salt(world_seed, "marsh")
	return smoothstep(MARSH_HOLLOW_LO, MARSH_HOLLOW_HI, _vnoise(d.normalized(), salt, MARSH_HOLLOW_FREQ))


## Terrain slope (rise/run) at a direction, read from the SAME ground law
## the walk uses: two tangent samples (east/north) at MARSH_STEP_ANG; the
## steeper gradient wins. Pure; the height sector cache answers the reads.
## ROCK_FIELD_RADIUS is the 20 km planet radius this file already scales
## metre lengths by.
static func marsh_slope(d: Vector3, world_seed: PackedByteArray, height: float) -> float:
	d = d.normalized()
	var east: Vector3 = Vector3(0.0, 1.0, 0.0).cross(d)
	if east.length() < 0.001:
		east = Vector3(1.0, 0.0, 0.0)
	east = east.normalized()
	var north: Vector3 = d.cross(east).normalized()
	var run: float = MARSH_STEP_ANG * ROCK_FIELD_RADIUS
	var he: float = terrain_height((d + east * MARSH_STEP_ANG).normalized(), world_seed)
	var hn: float = terrain_height((d + north * MARSH_STEP_ANG).normalized(), world_seed)
	return maxf(absf(he - height), absf(hn - height)) / run


## THE SWAMP WETNESS law: two bodies, one reading. (1) The basin RING
## around gated water (a band of waterlogged ground straddling the
## surface line, at ANY height, where the basin gate stands). (2) THE
## LOWLAND MARSH (round 15): low, gentle, wet-warm land in seeded coveys
## -- the reachable body. The basin ring alone fired 0/24000 because the
## hydrology never puts a water table below dry ground (hydro_water_surface
## fades the surface into the ground at the basin rim), so the marsh now
## also stands on its own hollow/low/slope law with no water table
## needed. The biome law still gates it on moisture > SWAMP_T, a bridge
## deck still outranks it, and the homeland plains belt is exempt (the
## spawn stays dry). Pure; test_swamp_biome pins it.
static func climate_swamp_wetness(d: Vector3, world_seed: PackedByteArray, height: float, surface: float) -> float:
	d = d.normalized()
	var sea: float = sea_level(world_seed)
	var out: float = 0.0
	# (1) the basin ring: waterlogged bank around gated standing water.
	if surface > -1e8:
		var near_shore: float = clampf(1.0 - absf(surface - height) / 1.5, 0.0, 1.0)
		out = near_shore * clampf(1.0 - (height - sea) / 12.0, 0.0, 1.0)
	# (2) the lowland marsh: low + gentle + wet covey, outside the homeland.
	var rel: float = height - sea
	if rel > 1.0 and rel < MARSH_LOW_FADE_M \
			and d.angle_to(SPAWN_CENTER) > HOMELAND_PLAINS_ANG:
		var low: float = 1.0 - smoothstep(MARSH_LOW_FULL_M, MARSH_LOW_FADE_M, rel)
		if low > 0.0:
			var hollow: float = marsh_hollow(d, world_seed)
			if hollow > 0.0:
				var gentle: float = 1.0 - smoothstep(MARSH_SLOPE_FULL, MARSH_SLOPE_FADE, marsh_slope(d, world_seed, height))
				out = maxf(out, low * hollow * gentle)
	return out


## Convenience: the discrete biome at one direction (the plain path).
static func climate_biome_id(d: Vector3, world_seed: PackedByteArray) -> int:
	# GROUND-SAMPLE FUSION (stage 2): the biome id is a field on the fused
	# sample (the builder calls climate_biome_at with the same pre-read
	# height + surface), so this is bit-identical to the old recompute.
	return ground_sample(d.normalized(), world_seed).biome_id


## THE DROWNED CAUSEWAY SITE FRAME / BASIN helpers (round 31). The tangent
## basis matches BiomeLandmark.surface_basis so the pond, bank tongue and
## landmark local metres share one frame.
static func swamp_site_basis() -> Basis:
	var up: Vector3 = SWAMP_SITE_DIR.normalized()
	var ref: Vector3 = Vector3(0, 1, 0)
	if absf(ref.dot(up)) > 0.98:
		ref = Vector3(1, 0, 0)
	var east: Vector3 = ref.cross(up).normalized()
	var zref: Vector3 = east.cross(up).normalized()
	return Basis(east, up, zref)


static func _swamp_site_local_xz(d: Vector3) -> Vector2:
	var off: Vector3 = (d.normalized() - SWAMP_SITE_DIR) * ROCK_FIELD_RADIUS
	var b: Basis = swamp_site_basis()
	return Vector2(off.dot(b.x), off.dot(b.z))


static func swamp_site_arc_m(d: Vector3) -> float:
	return (d.normalized() - SWAMP_SITE_DIR).length() * ROCK_FIELD_RADIUS


static func swamp_site_water_h(world_seed: PackedByteArray) -> float:
	return _terrain_height_base(SWAMP_SITE_DIR, world_seed) - SWAMP_SITE_WATER_DROP


## The marsh form: pond bed inside ~22 m, waterline near ~27 m, a dry mud
## bank rising to +0.32 m, and a land tongue on the -X side carrying the
## abutment and marker so the open span stands in water. Continuous to the
## natural field at the 48 m rim.
static func swamp_site_carve(d: Vector3, world_seed: PackedByteArray, h: float) -> float:
	var l: Vector2 = _swamp_site_local_xz(d)
	var dist: float = sqrt(l.x * l.x + l.y * l.y)
	if dist > SWAMP_SITE_RADIUS_M:
		return h
	var base: float = _terrain_height_base(SWAMP_SITE_DIR, world_seed)
	# Ragged bank edges so the mud tongue reads as an eroded shore, not a
	# ruled rectangle in the water.
	var wob: float = (_vnoise(d, _seed_salt(world_seed, "swamp_site_bank"), 85.0) - 0.5) * 1.1
	var pad_x: float = 1.0 - smoothstep(0.3 + wob * 0.35, 1.5 + wob * 0.35, l.x)
	var pad_z: float = 1.0 - smoothstep(2.25, 3.5, absf(l.y + wob * 0.65))
	var tongue_end: float = 1.0 - smoothstep(6.0, 7.8, -l.x + wob)
	var pad: float = pad_x * pad_z * tongue_end
	var w_bed: float = 1.0 - smoothstep(22.0, 31.0, dist)
	var w_bank: float = 1.0 - smoothstep(36.0, 48.0, dist)
	var bed_h: float = base - SWAMP_SITE_BED_DROP \
		+ (_vnoise(d, _seed_salt(world_seed, "swamp_site_bed"), 140.0) - 0.5) * 0.18
	var out: float = lerpf(h, base + SWAMP_SITE_BANK_RISE, w_bank)
	out = lerpf(out, bed_h, w_bed)
	out = lerpf(out, base, pad)
	return out


## How muddy the Causeway basin paints: full mud through the pond and the
## low bank, fading out at the outer rim. Preserves the weight budget; the
## pinned biome palette and skin laws stay untouched.
static func swamp_site_mud_weight(d: Vector3, world_seed: PackedByteArray, height: float) -> float:
	var dist: float = swamp_site_arc_m(d)
	if dist > 44.0:
		return 0.0
	var w_loc: float = 1.0 - smoothstep(34.0, 44.0, dist)
	var gap: float = height - swamp_site_water_h(world_seed)
	var near: float = 1.0 - smoothstep(0.55, 1.25, gap)
	return w_loc * near


## THE GATED WATER SURFACE: where standing water actually IS. The raw
## table filtered by the shared gates, with the surface FADED to the
## bed at the fill window's rim (so it joins the ground continuously
## with the carve: the biome law and the mesh layer never disagree).
## -1e9 = no standing water here.
## PERFORMANCE LAW: per-direction results cache on the QUANTIZED
## direction (same law as the height cache) -- the mesh pass asks
## this once per corner, and each call re-runs the whole water-table
## law (noise + perch + height); without the cache a level-6 patch
## re-did the work for every triangle that shares the corner. Same
## answer per quantized sector, so the law stays pure-reading.
static func hydro_water_surface(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var cached = _water_surface_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var gates: Vector2 = _hydro_gates_cached(d, world_seed)
	var out: float = -1e9
	# THE DRY LAW (the rewiring): the surface SINKS into the ground by
	# max(suppress, 1 - gate) - the old guard read suppress BACKWARDS
	# (it treated suppress > 0 as "water allowed"; standing water was
	# legal ONLY inside a spawn-hugging halo). The full-dry branch
	# keeps the swamp sentinel law: outside real basin support the
	# surface reports NO water, so the marsh ring fires only inside
	# real basin support (same law, right direction).
	var dry: float = maxf(gates.y, 1.0 - gates.x)
	var sea_line: float = sea_level(world_seed)
	if dry < 0.995:
		var table: float = water_table_raw(d, world_seed)
		# THE PRE-ROAD DISCIPLINE (the stack cycle the perf-budget probe
		# cornered at 20 km): _road_build reads THIS surface to place
		# its water crossings, and this used to read the PUBLIC height
		# -- which includes the road override -- so the spec build
		# recursed through its own corridor forever. Standing water is
		# a product of the LAND, not of the cart: the read rides the
		# pre-road field (the same _noroad mode the river pathing law
		# already uses).
		var h: float = terrain_height_carved(d, world_seed, "_noroad")
		# THE SEA GATE (round 13): the sea surface owns everything at or below
		# the sea line. In the open ocean the wet-climate water table rises up
		# to ~19 m ABOVE the sea, so this law used to report a standing-water
		# surface at ~15.6 m over submerged ground, and the clipmap drew a
		# flat sheet 11 m above the ocean around the atolls -- seen from the
		# Sun Pans rim as a pale "picket fence" band at the horizon. A sheet
		# over submerged ground is never standing water: report none.
		if h > sea_line:
			var window: float = smoothstep(0.0, Hydro.LAKE_CARVE_MAX, h - (table - Hydro.LAKE_BEDDROP))
			var surface: float = lerpf(table, h, window)
			out = maxf(lerpf(surface, h, dry), h)  # gate fades it into the ground;
	# never under it: a buried plane is invisible water
	# ROUND 31: the Drowned Causeway marsh holds its own standing water
	# around the authored basin; the global dry gate stays as it was.
	if swamp_site_arc_m(d) <= SWAMP_SITE_RADIUS_M:
		out = swamp_site_water_h(world_seed)
	_water_surface_cache.set_value(d, world_seed, out)  # bounds evict, never clear
	return out


## THE BIOME PALETTE (slice 2, prd-terrain.md): the albedo law. One
## color per biome id, consumed by the retired streamer's vertex-tint pass via
## climate_biome_weights (band edges blend, no hard rings).
##
## WHAT is painted is DATA: `world_content_main.tres` authors a `ground_color`
## on every biome row (the same rows that carry the densities), and the main
## world's provider publishes them here once at resolve. This file keeps the
## HOW: the per-direction wobble that stops a tile reading as flat paint, and
## the built-in table below as the fallback for a boot that has not resolved a
## record yet (a `--script` test, a worker before the provider's first read).
## The authored values are verbatim copies of the built-ins, so the move changed
## no pixel; from here a designer retunes the palette without touching the law.
static var _ground_palette: Dictionary = {}
static var _palette_warned: bool = false


## Publish the authored palette (biome code -> Color). Called by the main
## world's provider once its record resolves; an empty table restores the
## built-in palette, which is what a world with no record paints.
static func set_ground_palette(by_code: Dictionary) -> void:
	_ground_palette = by_code.duplicate()


## The authored palette as published (biome code -> Color), for a test or a
## renderer that wants to print what it paints.
static func ground_palette() -> Dictionary:
	return _ground_palette.duplicate()


## The flat albedo for a biome code: the record's `ground_color` when one is
## published, else the built-in table. No wobble (this is the base a tint
## blends toward, and the moon/underworld providers' own `biome_color` shape).
static func biome_base_color(id: int) -> Color:
	if _ground_palette.has(id):
		return _ground_palette[id]
	return biome_builtin_color(id)


## The built-in palette. NOT the shipped truth anymore: it is the fallback for a
## boot with no resolved world record, and the origin the authored rows were
## copied from. Keep the two in step -- `test_biome_bands` fails naming any code
## whose authored colour and built-in disagree.
static func biome_builtin_color(id: int) -> Color:
	var c: Color
	match id:
		BiomeId.OCEAN_DEEP:
			c = Color(0.06, 0.15, 0.23)
		BiomeId.OCEAN_SHELF:
			c = Color(0.14, 0.34, 0.42)
		BiomeId.SHORE:
			c = Color(0.80, 0.73, 0.56)
		BiomeId.ALPINE:
			c = Color(0.50, 0.52, 0.56)
		BiomeId.TUNDRA:
			c = Color(0.64, 0.67, 0.55)
		BiomeId.DESERT:
			c = Color(0.86, 0.72, 0.44)
		BiomeId.SWAMP:
			c = Color(0.32, 0.37, 0.21)
		BiomeId.TAIGA:
			c = Color(0.19, 0.38, 0.29)
		BiomeId.FOREST:
			c = Color(0.17, 0.41, 0.19)
		BiomeId.GRASSLAND:
			c = Color(0.41, 0.59, 0.33)
		BiomeId.ALPINE_MEADOW:
			c = Color(0.38, 0.56, 0.42)
		BiomeId.LAKE:
			c = Color(0.11, 0.26, 0.38)
		BiomeId.RIVER:
			c = Color(0.25, 0.38, 0.40)
		# THE VARIETY LAW palettes: deep saturated green jungle, golden
		# savanna, olive steppe, rust badlands -- retuned with the AAA palette
		# pass so every land band separates by hue, not only by lightness.
		BiomeId.JUNGLE:
			c = Color(0.08, 0.37, 0.13)
		BiomeId.SAVANNA:
			c = Color(0.70, 0.59, 0.26)
		BiomeId.STEPPE:
			c = Color(0.49, 0.52, 0.30)
		BiomeId.BADLANDS:
			c = Color(0.62, 0.33, 0.22)
		_:
			c = Color(0.42, 0.42, 0.40)
	return c


## The albedo at one direction: the base (data or built-in) plus the wobble.
static func biome_color(id: int, world_seed: PackedByteArray, d: Vector3) -> Color:
	var c: Color = biome_base_color(id)
	# Per-direction variation: a gentle seeded lightness wobble so
	# tiles do not read as flat paint (deterministic, no order deps).
	var salt: int = _seed_salt(world_seed, "tint_wobble")
	var w: float = (_vnoise(d.normalized(), salt, 8.0) - 0.5) * 0.10
	return Color(clampf(c.r + w, 0.0, 1.0), clampf(c.g + w, 0.0, 1.0), clampf(c.b + w, 0.0, 1.0))


## THE VERTEX COLOR LAW (slice 2 entry point for the retired streamer): blended
## biome palette + the slope/snow physics. `steep` is [0, 1] slope
## factor (the retired streamer computes it from the local height gradient);
## steep ground blends toward rock gray. The snowline rides temperature
## (not a fixed lift) EXCEPT the spawn apron (dry boot ground). Below
## the waterline everything dims (the shell paints depth through it).
## PERFORMANCE LAW: the biome BLEND (weights x palette x wobble) is
## pure per direction, so it memoizes on the quantized direction +
## seed (same law as the height cache). `steep`/`lift` stay OUT of
## the cache -- the slope rock, snowline, and wet dim blend on top of
## the memoized base, so every vertex keeps its own physics dollar.
## THE CRAG NOISE BUNDLE read: the four per-color terrain noises
## (macro tone polish, crag streak, strata wobble, fracture chatter)
## memoized per quantized direction + seed (the SectorCache law).
## Recompute 4 _vnoise calls per vertex dominated the mesh pass after
## the crag slice; the memo brings the build back inside the budget.
static func _crag_noise(d: Vector3, world_seed: PackedByteArray) -> Vector4:
	var cached = _crag_cache.get_value(d, world_seed)
	if cached is Vector4:
		return cached
	var polish_salt: int = _seed_salt(world_seed, "polish")
	var strata_salt: int = _seed_salt(world_seed, "strata")
	var out := Vector4(
		_vnoise(d, polish_salt, 2.2),
		_vnoise(d, polish_salt + 1, 7.0),
		_vnoise(d, strata_salt, 3.0),
		_vnoise(d, strata_salt + 1, 14.0))
	_crag_cache.set_value(d, world_seed, out)
	return out


static func vertex_color(d: Vector3, world_seed: PackedByteArray, lift: float, steep: float) -> Color:
	d = d.normalized()
	var gs: GroundSample = ground_sample(d, world_seed)
	# GROUND-SAMPLE FUSION (stage 2): one fused read replaces the
	# individual biome/temperature/surface/height/road/crag calls.
	# Bit-identical: the same laws, read once and reused.
	var base_c = _blend_cache.get_value(d, world_seed)
	var base: Color
	if base_c is Color:
		base = base_c
	else:
		var c0: Color = Color(0, 0, 0)
		var weights: Dictionary = gs.biome_weights
		for id in weights:
			var bc: Color = biome_color(int(id), world_seed, d)
			var w: float = float(weights[id])
			c0 = Color(c0.r + bc.r * w, c0.g + bc.g * w, c0.b + bc.b * w)
		base = c0
		_blend_cache.set_value(d, world_seed, base)  # bounds evict, never clear
	var sea: float = gs.sea
	var c: Color = base
	# THE CRAG NOISE BUNDLE (the perf-budget catch): the four per-color
	# terrain noises are pure per (direction, seed), so they share ONE
	# quantized-direction memo (the same probability the height cache
	# rides). Uncached, they cost ~3.5 ms per vertex (~4 s per level-6
	# patch build); cached, the budget pin holds. Values:
	# x = macro tone noise, y = crag streak, z = strata wobble,
	# w = fracture chatter.
	var cn: Vector4 = gs.crag
	# THE BAND READ (one per vertex): the corner's biome drives the
	# crag streaks AND the grass expression below -- one cached read
	# instead of two passes through the climate law.
	var id_check: int = gs.biome_id
	# Slope physics: steep ground reads rock (bands: shallow slopes keep
	# their biome; cliffs gray out).
	c = c.lerp(Color(0.46, 0.42, 0.38), clampf(steep * 0.75, 0.0, 1.0))
	# THE CRAG LAW (the parked style slice, finished): a steep face is
	# no longer flat paint. Two roughness signals ride the slope so
	# cliffs read craggy in EVERY biome, not only badlands/alpine:
	#   STRATA -- horizontal sediment bands: the face's lift lands in
	#   wavelength bands, jittered by low-frequency field noise so the
	#   band edges wander like real bedding planes read.
	#   FRACTURE chatter -- high-frequency tone splits along ledges:
	#   dark cracks on the roughest cuts (deep steep), light dusting
	#   near the gentler ledge bands.
	if steep > 0.05:
		# The bundle read (see _crag_noise): fume + chatter come cached.
		var fume: float = cn.z
		var band: float = absf(fposmod(lift / 3.5 + fume, 1.0) * 2.0 - 1.0)
		var strata: float = pow(band, 2.0) * smoothstep(0.05, 0.45, steep)
		c = Color(c.r * (1.0 - strata * 0.20), c.g * (1.0 - strata * 0.24), c.b * (1.0 - strata * 0.20))
		var fracture: float = smoothstep(0.62, 0.9, cn.w) * smoothstep(0.3, 0.75, steep)
		c = c.darkened(fracture * 0.30)
	# Snowline via temperature: below the freeze band, snow takes over
	# (spawn apron excepted -- the boot stays dry-green).
	var snow: float = snow_cover_shaped(d, gs.temperature, world_seed)
	if snow > 0.0:
		c = c.lerp(Color(0.88, 0.90, 0.93), snow * 0.85)
	# Wet dimming below the waterline (the ocean shell paints the water
	# body; the dimmed ground reads as depth through it).
	if lift < sea - 0.2:
		c = c.darkened(0.45)
	# THE WET RING (visual polish slice 1): the ground within 1.5 m
	# UNDER any gated standing-water surface (lake rims, river banks,
	# pond edges - not just the sea ring) reads moist-darkened, fade
	# proportional. Sits AFTER the memoized blend (per-corner physics
	# stay out of the cache).
	var surf: float = gs.water_surface
	var under_g: float = surf - gs.height
	if under_g > 0.0 and under_g < 1.5:
		c = c.darkened((1.0 - under_g / 1.5) * 0.5)
	# THE SHORE FOAM + WAVE LINE (the owner's polish order): the last
	# hand-span of wet ground -- under EITHER the gated sheets (lakes,
	# rivers, ponds) or the ocean line itself -- reads a pale wash
	# band whose edge WAVES. The mask reuses the bundle's chatter
	# noise (cn.w), so the waviness costs no extra noise reads; the
	# band rides the same under-measure the wet ring just paid.
	var under: float = maxf(under_g, sea - lift if lift < sea else 0.0)
	if under > 0.0 and under < 0.45:
		var foam: float = (1.0 - under / 0.45) * 0.85 * smoothstep(0.45, 0.72, cn.w)
		c = c.lerp(Color(0.93, 0.94, 0.92), clampf(foam, 0.0, 1.0))
	# THE WATERFALL SEAM (the owner's polish order): where a river
	# fell hard, the face below the drop reads the falling water's
	# pale seam, flickered by the bundle's chatter so the streaks
	# read real instead of a painted band.
	var seam: float = waterfall_seam_at(d, world_seed)
	if seam > 0.01:
		var seam_c: float = seam * (0.55 + 0.4 * smoothstep(0.4, 0.8, cn.w))
		c = c.lerp(Color(0.88, 0.91, 0.93), clampf(seam_c, 0.0, 1.0))
	# THE GRASS EXPRESSION (the density slice's color half): the soft
	# growth bands carry a fine sparkle of dry-tuft specks -- the
	# bundle's chatter as the high-frequency mask -- with wet corners
	# skipped (the water laws own those), so meadows read lived-in
	# ground instead of flat green paint.
	if id_check == BiomeId.GRASSLAND or id_check == BiomeId.SAVANNA \
			or id_check == BiomeId.JUNGLE or id_check == BiomeId.FOREST \
			or id_check == BiomeId.TAIGA:
		if under <= 0.01:
			var tuft: float = smoothstep(0.78, 0.94, cn.w)
			c = c.lerp(Color(0.78, 0.80, 0.40), tuft * 0.30)
	# THE ROAD LAW TINT (v1): the cartway paints its material - the
	# dirt trail reads packed earth, the bridge deck reads plank wood.
	# Per-corner physics again: the road state cache answers both.
	var road_state: Vector3 = gs.road_state
	if road_state.x > 0.0 and d.angle_to(SPAWN_CENTER) >= SPAWN_APRON_OUTER_ANG:
		var road_c: Color = road_tint(gs.road_kind, road_state.y)
		c = c.lerp(road_c, road_state.x * 0.85)
	# THE GROUND POLISH PASS (the style slice the ledger parked): a
	# wide macro tone patch so tiles never read as flat paint, plus
	# the crag streaks on broken country (badlands/alpine ridges).
	# The bundle read again: macro tone + crag streak from the cache
	# (the whole color-noise family is pure per (dir, seed) -- one
	# memo, no fresh noise per vertex pass).
	var macro: float = (cn.x - 0.5) * 0.055
	c = Color(clampf(c.r + macro, 0.0, 1.0), clampf(c.g + macro, 0.0, 1.0), clampf(c.b + macro, 0.0, 1.0))
	if id_check == BiomeId.BADLANDS or id_check == BiomeId.ALPINE:
		var crag: float = pow(1.0 - absf(2.0 * cn.y - 1.0), 1.5)
		c = c.lerp(Color(0.52, 0.48, 0.45), crag * 0.22)
	# THE COASTAL BLUFF RIDER (the crag law's sea front): any face near
	# the waterline that steepness already flagged gets the shoreline
	# treatment -- a cut-cliff gray-brown with spray-darkened feet, so
	# the sea's edges read chiseled instead of painted slope gray.
	var bluff := smoothstep(0.5, 0.8, steep) * (1.0 - smoothstep(sea + 0.5, sea + 9.0, lift))
	if lift < sea + 9.0 and bluff > 0.01:
		c = c.lerp(Color(0.42, 0.38, 0.32), bluff)
		c = c.darkened(bluff * 0.5 * (1.0 - smoothstep(sea - 0.4, sea + 1.6, lift)))
	return c


## THE TEXTURE SKIN LAW (the spike round's splat export): the SAME
## physics vertex_color reads -- the climate weights, the slope rock,
## the snowline, the wet dim, the foam band, the waterfall seam, the
## road packed-earth, the bluff shading -- exported as SPLAT WEIGHTS
## instead of a palette color, so the terrain shader blends tileable
## texture skins UNDER our law-proven bones instead of overwriting
## them. Returns {"splat": Color(grass, dirt, rock, sand)} for the
## vertex COLOR and {"aux": Vector2(snow, bright)} for UV2, where
## bright folds every post-blend dimming into ONE faithful multiplier.
## THE LAWFUL SUBSET note (honest spike ledger): the vertex-color
## micro-tones (the tuft sparkle, the macro tone polish, the tint
## wobble salt, the crag strata/fracture dimming) stay COLOR-lane
## only -- the tileable skins carry their own grain, and the receipts
## pin exactly what moved and what did not. The color law itself is
## byte-identical: the spike adds a lane, never edits the law.
## Toggle: SPLAT_SKIN (below); the retired streamer's skin lane reads it.
const SPLAT_SKIN := true

static func skin_classes(d: Vector3, world_seed: PackedByteArray) -> Color:
	# GROUND-SAMPLE FUSION (stage 2): the class weights ride the fused
	# sample's biome_weights (bit-identical: the same weights law).
	var s: GroundSample = ground_sample(d.normalized(), world_seed)
	return _skin_from(s.biome_weights)


## The PURE class split (the fused builder's own entry; reads no laws).
static func _skin_from(weights: Dictionary) -> Color:
	var w_grass: float = 0.0
	var w_dirt: float = 0.0
	var w_rock: float = 0.0
	var w_sand: float = 0.0
	for id in weights:
		var w: float = float(weights[id])
		match int(id):
			BiomeId.GRASSLAND, BiomeId.ALPINE_MEADOW, BiomeId.STEPPE, \
			BiomeId.JUNGLE, BiomeId.FOREST, BiomeId.TAIGA, \
			BiomeId.TUNDRA:
				w_grass += w
			BiomeId.SAVANNA:
				# ROUND 36 DRY GROUND PAINT: savanna is dry grass first with
				# sand accents, not half bare sand. The old 60/40 split put the
				# splat gate on its sand edge (grass 0.528 against sand 0.472,
				# ratio floor 1.10) so any rock fleck refused the turf; the dry
				# savanna anchor lost most of its blades to a gate it barely
				# cleared. 82/18 keeps the warm dry-grass read and lets the
				# grass layer cover the ground the paint says is grass.
				w_grass += w * 0.70
				w_sand += w * 0.30
			BiomeId.ALPINE, BiomeId.BADLANDS:
				w_rock += w
			BiomeId.SWAMP:
				# Marsh ground is mud first: wet earth and silt, not lawn.
				w_grass += w * 0.45
				w_dirt += w * 0.35
				w_sand += w * 0.20
			BiomeId.SHORE, BiomeId.DESERT:
				w_sand += w
			BiomeId.OCEAN_DEEP, BiomeId.OCEAN_SHELF, BiomeId.LAKE, \
			BiomeId.RIVER:
				w_sand += w  # beds read sand through the water dim
			_:
				w_dirt += w
	var out := Color(clampf(w_grass, 0.0, 1.0), clampf(w_dirt, 0.0, 1.0), clampf(w_rock, 0.0, 1.0), clampf(w_sand, 0.0, 1.0))
	return out


## THE SIX-LAYER SKIN (terrain AAA pass): litter (forest-floor duff) and
## scree (broken stone) join the four base classes. Each biome carries a
## share of the weight budget for the two extra layers; the share is taken
## out of the four base layers so the six weights still sum to one. Water
## beds, grassland, savanna, desert and shore carry no litter share, so the
## spawn apron and the ocean bed stay exactly what they were.
const LITTER_SHARE: Dictionary = {
	BiomeId.FOREST: 0.70,
	BiomeId.TAIGA: 0.62,
	BiomeId.JUNGLE: 0.68,
	BiomeId.SWAMP: 0.50,
}
const SCREE_SHARE: Dictionary = {
	BiomeId.ALPINE: 0.75,
	BiomeId.BADLANDS: 0.55,
	BiomeId.TUNDRA: 0.40,
	BiomeId.STEPPE: 0.35,
	BiomeId.ALPINE_MEADOW: 0.20,
}
## The most the two extra layers may take together (the soft layers always
## keep at least 15% of the six-way budget).
const LAYER_EXTRA_MAX: float = 0.85
## The biome tint clamp band (multiplicative rgb around 1.0).
const TINT_MIN: float = 0.60
const TINT_MAX: float = 1.35
## THE ALTITUDE ROCK LINE: the ground sheds turf in seeded outcrop patches
## above this height above the sea (m), and reads stone at the cap. The
## spawn apron stays dry-green at any height (the dry boot law).
const ROCKLINE_H_MIN: float = 190.0
const ROCKLINE_H_FULL: float = 300.0


## The extra-layer shares at one biome mix (litter, scree), 0..LAYER_EXTRA_MAX
## together. Scree grows on steep ground and high-altitude rock exposure;
## the pair is scaled down together when their sum would pass the cap.
static func _extra_layer_shares(weights: Dictionary, steep: float, altitude: float = 0.0) -> Vector2:
	var l_share: float = 0.0
	var s_share: float = 0.0
	for id in weights:
		var bw: float = float(weights[id])
		# A neighbour PINCH (the weights law's 0.12 edge blend) is a colour
		# hint, not real ground: only a biome that owns a real share (its
		# weight clears the gate) contributes its duff or broken stone.
		var own: float = bw * smoothstep(0.25, 0.60, bw)
		l_share += own * float(LITTER_SHARE.get(int(id), 0.0))
		s_share += own * float(SCREE_SHARE.get(int(id), 0.0))
	l_share = clampf(l_share, 0.0, LAYER_EXTRA_MAX)
	# Broken ground: steep scree slopes shed more loose stone, and the high
	# outcrop patches carry broken stone even over turf biomes.
	s_share *= 1.0 + 0.35 * smoothstep(0.3, 0.8, clampf(steep, 0.0, 1.0))
	s_share = maxf(s_share, clampf(altitude, 0.0, 1.0) * 0.65)
	s_share = clampf(s_share, 0.0, LAYER_EXTRA_MAX)
	var total: float = l_share + s_share
	if total > LAYER_EXTRA_MAX:
		var sc: float = LAYER_EXTRA_MAX / total
		l_share *= sc
		s_share *= sc
	return Vector2(l_share, s_share)


## THE BIOME TINT: the authored biome ground palette as a multiplicative
## tint around 1.0 (rgb, luma-normalised, clamped to TINT_MIN..TINT_MAX),
## blended by the biome weights and wobbled by the crag field so
## neighbouring tiles differ. Alpha carries the wetness (0..1) from the
## moisture field, running water, standing water and the shore band.
static func biome_tint_from(gs: GroundSample, lift: float, f_rock: float, scree: float, snow: float) -> Color:
	var base_c := Color(0.0, 0.0, 0.0)
	for id in gs.biome_weights:
		var bc: Color = biome_base_color(int(id))
		var bw: float = float(gs.biome_weights[id])
		base_c = Color(base_c.r + bc.r * bw, base_c.g + bc.g * bw, base_c.b + bc.b * bw)
	var luma: float = maxf(0.299 * base_c.r + 0.587 * base_c.g + 0.114 * base_c.b, 0.05)
	var tint := Color(
		clampf(base_c.r / luma, TINT_MIN, TINT_MAX),
		clampf(base_c.g / luma, TINT_MIN, TINT_MAX),
		clampf(base_c.b / luma, TINT_MIN, TINT_MAX))
	# Crag wobble: gentle warm/cool drift so neighbouring tiles differ.
	var wob: float = (gs.crag.x - 0.5) * 0.10
	# Macro patches: the low-frequency crag fields carry broad warm/cool and
	# dry/wet drift (~30 m) so a large field does not read as one flat hue.
	var patch: float = (gs.crag.z - 0.5) * 0.20 + (gs.crag.y - 0.5) * 0.05
	tint = Color(
		clampf(tint.r * (1.0 + wob + patch), TINT_MIN, TINT_MAX),
		clampf(tint.g * (1.0 + wob * 0.5 + patch * 0.45), TINT_MIN, TINT_MAX),
		clampf(tint.b * (1.0 - wob - patch * 0.70), TINT_MIN, TINT_MAX))
	# Rock and scree faces read neutral stone; snow bleaches toward white.
	var f_stone: float = clampf(scree * 0.6 + f_rock * 0.5, 0.0, 0.8)
	tint = tint.lerp(Color(1.0, 0.99, 0.97), f_stone)
	if snow > 0.0:
		tint = tint.lerp(Color(1.04, 1.04, 1.06), clampf(snow, 0.0, 1.0))
	# WETNESS: moisture field + running water + standing water + shore band.
	var sea: float = gs.sea
	var wet: float = 0.08 + 0.50 * clampf(gs.moisture, 0.0, 1.0) + 0.45 * clampf(gs.river_channel, 0.0, 1.0)
	var under_g: float = gs.water_surface - gs.height
	if under_g > 0.0:
		wet = maxf(wet, 0.55 + 0.45 * clampf(under_g / 1.5, 0.0, 1.0))
	if lift < sea + 0.8:
		wet = maxf(wet, 0.55 + 0.45 * (1.0 - clampf((lift - sea) / 0.8, 0.0, 1.0)))
	if lift < sea - 0.2:
		wet = 1.0
	# ROUND 31: the Causeway basin is soaked mud and a dark pond bed; lean
	# the tint from marsh green toward wet earth and hold the wetness high.
	var site_dist: float = swamp_site_arc_m(gs.dir)
	if site_dist < 44.0:
		var site_w: float = 1.0 - smoothstep(28.0, 44.0, site_dist)
		wet = maxf(wet, lerpf(0.38, 0.92, site_w))
		tint = tint.lerp(Color(1.12, 0.99, 0.72), site_w * 0.62)
	return Color(tint.r, tint.g, tint.b, clampf(wet, 0.0, 1.0))


static func splat_skin(d: Vector3, world_seed: PackedByteArray, lift: float, steep: float) -> Dictionary:
	return splat_skin_from(ground_sample(d.normalized(), world_seed), world_seed, lift, steep)


## The PURE splat law (the fused builder's own entry): reads only the
## sample's fields + world_seed (the waterfall seam) -- no laws, no memo.
## The clipmap reads this from its fused sample so one ground_sample per
## vertex serves BOTH the height and the colour.
## Returns:
##   "splat"  Color(grass, dirt, rock, sand)  -- COLOR channel
##   "aux"    Vector2(snow, bright)           -- UV2 channel
##   "splat2" Vector2(litter, scree)          -- UV channel (the AAA pass)
##   "tint"   Color(r, g, b, wetness)         -- CUSTOM0 channel: the
##            multiplicative biome tint around 1.0 plus the wetness 0..1
static func splat_skin_from(gs: GroundSample, world_seed: PackedByteArray, lift: float, steep: float) -> Dictionary:
	var d: Vector3 = gs.dir
	var cls: Color = gs.skin
	var w_grass: float = cls.r
	var w_dirt: float = cls.g
	var w_rock: float = cls.b
	var w_sand: float = cls.a
	var sea: float = gs.sea
	# ROUND 31: the Drowned Causeway basin paints mud (dirt + silt) through
	# the pond bed, waterline and bank; mix toward a mud split while keeping
	# the weight budget.
	var site_mud: float = swamp_site_mud_weight(d, world_seed, gs.height)
	if site_mud > 0.001:
		var total: float = w_grass + w_dirt + w_rock + w_sand
		w_grass = lerpf(w_grass, total * 0.08, site_mud)
		w_dirt = lerpf(w_dirt, total * 0.50, site_mud)
		w_rock = lerpf(w_rock, total * 0.04, site_mud)
		w_sand = lerpf(w_sand, total * 0.38, site_mud)
	# THE SLOPE PHYSICS: the same rock lerp factor vertex_color rides.
	var f_rock: float = clampf(steep * 0.75, 0.0, 1.0)
	w_grass *= 1.0 - f_rock
	w_dirt *= 1.0 - f_rock
	w_sand *= 1.0 - f_rock
	w_rock = w_rock + (1.0 - w_rock) * f_rock
	# THE ALTITUDE ROCK EXPOSURE: above the rock line the turf gives way to
	# seeded outcrop patches (the spawn apron is exempt -- dry-green boot).
	var alt_h: float = maxf(lift - sea, 0.0)
	var f_alt_rock: float = 0.0
	if alt_h > ROCKLINE_H_MIN and gs.height > sea - 0.5 and d.angle_to(SPAWN_CENTER) > SPAWN_APRON_OUTER_ANG:
		var f_alt: float = smoothstep(ROCKLINE_H_MIN, ROCKLINE_H_FULL, alt_h)
		var outcrop: float = smoothstep(0.48, 0.78, _vnoise(d, _seed_salt(world_seed, "rock_outcrop"), 9.0))
		f_alt_rock = clampf(f_alt * (0.30 + 0.70 * outcrop), 0.0, 1.0)
		var keep_alt: float = 1.0 - f_alt_rock * 0.85
		w_grass *= keep_alt
		w_dirt *= keep_alt
		w_sand *= keep_alt
		w_rock = w_rock + (1.0 - w_rock) * f_alt_rock * 0.85
	# T149 ROCK OUTCROPS: the shape law's outcrop patches break bare rock
	# through the soil on steep ground and ridge tops (the splat's rock layer
	# is the same stone family the rock field uses, and the tint leans to the
	# dry-stone colour below, so a field stone and an outcrop are one geology).
	var f_out: float = 0.0
	if alt_h > 1.0 and d.angle_to(SPAWN_CENTER) > SPAWN_APRON_OUTER_ANG:
		var shp: Vector3 = shape_weights(d, world_seed)
		if shp.z > 0.001:
			# ROUND 36 DRY GROUND PAINT: the altitude leg used to paint the
			# whole 150-300 m outcrop patch solid rock on any high ground,
			# which turned the dry savanna anchor into bare rock (dry grass
			# 7,620 of 19,296). Break the altitude leg with a finer broken
			# outcrop core field so rock breaks through in stone islands and
			# the dry turf keeps the ground between them; steep faces still
			# paint rock through the slope leg.
			var fine_salt: int = _seed_salt(world_seed, "terrain_shape") + 19
			var core_n: float = _vnoise(d, fine_salt, 1275.0)
			var core: float = smoothstep(0.78, 0.94, core_n)
			f_out = clampf(shp.z * maxf(smoothstep(0.26, 0.58, steep), smoothstep(22.0, 70.0, alt_h) * 0.85 * core), 0.0, 1.0)
			var keep_o: float = 1.0 - f_out * 0.88
			w_grass *= keep_o
			w_dirt *= keep_o
			w_sand *= keep_o
			w_rock = w_rock + (1.0 - w_rock) * f_out * 0.88
	# T149 SANDY BEACH STRIP: a pale sand strip at the sea water edge
	# (0 .. BEACH_STRIP_M above the sea line, low slope only, noise broken).
	var beach: float = 0.0
	var above_sea: float = lift - sea
	if above_sea > -0.35 and above_sea < BEACH_STRIP_M and d.angle_to(SPAWN_CENTER) > SPAWN_APRON_OUTER_ANG:
		beach = (1.0 - smoothstep(BEACH_STRIP_M * 0.55, BEACH_STRIP_M, above_sea)) \
			* (1.0 - smoothstep(0.14, 0.38, steep)) \
			* (0.72 + 0.28 * _vnoise(d, _seed_salt(world_seed, "beach_strip"), 140.0))
		beach = clampf(beach, 0.0, 1.0)
		var keep_b: float = 1.0 - beach * 0.80
		w_grass *= keep_b
		w_dirt *= keep_b
		w_rock *= keep_b
		w_sand = w_sand + (1.0 - w_sand) * beach * 0.80
	# T149 STONE SLOPE IN ONE RIVER VALLEY: the seeded valley's banks read as
	# broken stone (rock + scree) on the slopes above the channel.
	var sv: float = river_stone_valley(d, world_seed)
	if sv > 0.001:
		var st_valley: float = sv * smoothstep(0.10, 0.42, steep)
		var keep_v: float = 1.0 - st_valley * 0.55
		w_grass *= keep_v
		w_dirt *= keep_v
		w_sand *= keep_v
		w_rock = w_rock + (1.0 - w_rock) * st_valley * 0.55
	var aux: Vector2 = Vector2(0.0, 1.0)
	# THE SNOWLINE (same law: temperature, spawn apron dry-green).
	aux.x = snow_cover_shaped(d, gs.temperature, world_seed) * 0.85
	# THE DIMMING STACK (post-blend leg), folded into aux.y:
	var cn: Vector4 = gs.crag
	if lift < sea - 0.2:
		aux.y *= 0.55  # the under-shell wet dim (darkest leg)
	var surf: float = gs.water_surface
	var under_g: float = surf - gs.height
	if under_g > 0.0 and under_g < 1.5:
		aux.y *= 1.0 - (1.0 - under_g / 1.5) * 0.5  # the wet ring
	# THE SHORE FOAM + WATERFALL SEAM: both pale-white washes ride the
	# snow slot in weight space (the color law lerps them toward the
	# same pale palette the snow phase sits on).
	var under: float = maxf(under_g, sea - lift if lift < sea else 0.0)
	if under > 0.0 and under < 0.45:
		var foam: float = (1.0 - under / 0.45) * 0.85 * smoothstep(0.45, 0.72, cn.w)
		aux.x = clampf(aux.x + foam, 0.0, 1.0)
	var seam: float = waterfall_seam_at(d, world_seed)
	if seam > 0.01:
		aux.x = clampf(aux.x + seam * (0.55 + 0.4 * smoothstep(0.4, 0.8, cn.w)), 0.0, 1.0)
	# THE EXTRA LAYERS (litter, scree): shares of the same weight budget,
	# taken out of the four base layers at the end so the six sum to one.
	var extra: Vector2 = _extra_layer_shares(gs.biome_weights, steep, f_alt_rock)
	if sv > 0.001:
		extra.y = clampf(maxf(extra.y, sv * 0.50 * smoothstep(0.08, 0.34, steep)), 0.0, LAYER_EXTRA_MAX)
		extra.x = clampf(extra.x, 0.0, maxf(0.0, LAYER_EXTRA_MAX - extra.y))
	if f_out > 0.001:
		# T149: the outcrop patch is bare rock, not scree: the extra shares
		# give way so an outcrop reads as stone, not as loose debris.
		var rel_o: float = 1.0 - f_out * 0.75
		extra.x *= rel_o
		extra.y *= rel_o
	var keep: float = 1.0 - extra.x - extra.y
	# THE BIOME TINT + WETNESS: read once from the sample fields (pure).
	var tint: Color = biome_tint_from(gs, lift, maxf(maxf(f_rock, f_alt_rock * 0.85), maxf(f_out, sv * 0.6)), extra.y, aux.x)
	if beach > 0.0:
		# The beach strip leans pale sand; the biome edge blend softens the lip.
		tint = Color(lerpf(tint.r, 1.11, beach * 0.70), lerpf(tint.g, 1.04, beach * 0.70), lerpf(tint.b, 0.86, beach * 0.70), tint.a)
	# THE ROAD LAW TINT: the cartway reads packed earth (dirt skin).
	var road_state: Vector3 = gs.road_state
	if road_state.x > 0.0 and d.angle_to(SPAWN_CENTER) >= SPAWN_APRON_OUTER_ANG:
		var f_road: float = road_state.x * 0.85
		w_grass *= 1.0 - f_road
		w_rock *= 1.0 - f_road
		w_sand *= 1.0 - f_road
		if gs.road_kind == RoadKind.COBBLE:
			# A cobbled highway is STONE underfoot: blend the rock slot,
			# not the earth slot, or the trade road reads as a mud track.
			w_grass *= 1.0 - f_road
			w_dirt *= 1.0 - f_road
			w_sand *= 1.0 - f_road
			w_rock = w_rock + (1.0 - w_rock) * f_road
		else:
			w_dirt = w_dirt + (1.0 - w_dirt) * f_road
	# THE COASTAL BLUFF RIDER: sea-cut faces darken (multiply, not mix).
	var bluff2 := smoothstep(0.5, 0.8, steep) * (1.0 - smoothstep(sea + 0.5, sea + 9.0, lift))
	if lift < sea + 9.0 and bluff2 > 0.01:
		aux.y *= 1.0 - bluff2 * 0.5 * (1.0 - smoothstep(sea - 0.4, sea + 1.6, lift))
	w_grass *= keep
	w_dirt *= keep
	w_rock *= keep
	w_sand *= keep
	return {
		"splat": Color(w_grass, w_dirt, w_rock, w_sand),
		"aux": aux,
		"splat2": extra,
		"tint": tint,
	}


## BLEND WEIGHTS for rendering (slice 2): a Dictionary of biome ->
## weight (fractions, sum: within 0.03 of 1.0). Consumed by
## vertex_color below. The WEIGHTS law: primary biome carries the
## bulk; adjacent bands carry a pinch -- colors blend across band edges.
static func climate_biome_weights(d: Vector3, world_seed: PackedByteArray) -> Dictionary:
	# GROUND-SAMPLE FUSION (stage 2): read the fused sample, then the pure
	# weight ladder (bit-identical -- the sample carries the same id/t/m/h).
	var s: GroundSample = ground_sample(d.normalized(), world_seed)
	return _biome_weights_from(s.biome_id, s.temperature, s.moisture, s.height, s.sea)


## The PURE weight ladder (the fused builder's own entry; reads no laws).
static func _biome_weights_from(id: int, t: float, m: float, h: float, sea: float) -> Dictionary:
	var weights: Dictionary = {id: 1.0}
	var pinch: float = 0.12
	if id == BiomeId.GRASSLAND:
		if m > SWAMP_T - 0.08:
			_pinch(weights, id, BiomeId.SWAMP, pinch)
		if t > 0.55 and m < DRY_T + 0.06:
			_pinch(weights, id, BiomeId.DESERT, pinch)
		if h > sea + 16.0:
			_pinch(weights, id, BiomeId.FOREST, pinch)
	elif id == BiomeId.FOREST or id == BiomeId.TAIGA:
		_pinch(weights, id, BiomeId.GRASSLAND, pinch)
	elif id == BiomeId.SHORE:
		_pinch(weights, id, BiomeId.OCEAN_SHELF, pinch)
	# THE VARIETY PINCHES: the weights law grew the neighbor pinches so
	# the new band edges blend, not ring.
	elif id == BiomeId.JUNGLE:
		_pinch(weights, id, BiomeId.FOREST, pinch)
	elif id == BiomeId.SAVANNA:
		_pinch(weights, id, BiomeId.DESERT if t > 0.62 else BiomeId.GRASSLAND, pinch)
	elif id == BiomeId.STEPPE:
		_pinch(weights, id, BiomeId.TUNDRA, pinch)  # the temperature-ladder pinch
	elif id == BiomeId.BADLANDS:
		_pinch(weights, id, BiomeId.DESERT, pinch)
	return weights


## Add one neighbour pinch and take it OUT of the primary. The old law
## wrote `weights[id] = 1.0 - pinch` per pinch, so a grassland that was
## both wet and high read {GRASSLAND 0.88, SWAMP 0.12, FOREST 0.12} --
## a 1.12 sum against this function's own documented "sum to 1.0 +- 0.03"
## contract, and vertex_color (which accumulates weight * palette with no
## normalise) painted it 12% too bright. Subtracting keeps the contract.
static func _pinch(weights: Dictionary, id: int, other: int, pinch: float) -> void:
	weights[other] = float(weights.get(other, 0.0)) + pinch
	weights[id] = float(weights[id]) - pinch


# -- v3 HYDROLOGY (prd-terrain.md slice 3, shipped with the climate) ----

## HYDRO constants (the height independence IS the law): standing
## water may sit at ANY height; the sea is just the water table at
## elevation zero.
class Hydro:
	const MIN_TABLE_SPAN: float = 0.5  # table field resolution (m)
	const BEACH_MIN: float = 0.35      # min water depth for a beach reading
	const CARVE_MAX: float = 4.0       # max carve step (the continuity law)
	const RIVER_STEP_ANG: float = 0.02 # river walk step (radians)
	const RIVER_MAX_STEPS: int = 64
	const RIVER_RADIUS_ANG: float = 0.018
	## ESTUARY LAW: how much a sea-terminating river's capsule widens
	## at its mouth (radius multiplier at t=1). Quadratic ramp; 1.8 =
	## an 80% wider bed at the mouth (a fordable fan, not a bay).
	const ESTUARY_WIDEN: float = 1.8
	const SWAMP_GAP: float = 0.62       # film band edge (m gap = swamp grade)
	const RIVER_BED_DEPTH: float = 1.8  # channel carve depth (m)
	const TABLE_LIFT: float = 9.0       # wet-cell table lift (m)
	const TABLE_PERCH: float = 0.6      # wet tables perch up to 60% of rel. elevation
	const BASIN_T: float = 0.6          # coarse-cell basin district band [T, T+0.35)
	const LAKE_BEDDROP: float = 0.9     # bed sits this far below the table
	const LAKE_CARVE_MAX: float = 10.0  # basin press depth (continuity is the GATE's smoothness, not this cap)
	const SUPPRESS_IN: float = 0.05     # hydrology suppress near boot...
	const SUPPRESS_OUT: float = 0.075   # ...fully ON past this angle (brackets the apron only)
	const RIVER_MOIST_BOOST: float = 0.22  # moisture lift on the channel capsule (floodplain law)
	const ISLAND_FLOW_WALL: float = 40.0  # the flow law's island wall (above any river-band relief)


## The WATER TABLE: the local standing-water surface height. Pure.
## A two-octave noise field in meters, riden by moisture (wet climate
## cells hold their table high; dry cells hold it below the shelf).
## NO cover clamp: a wet film over dry ground is NOT a lake -- the
## lake band comes only from CARVED basins (the basin gate below),
## and the swamp band reads the near-zero film gap. Returns meters.
static func water_table(d: Vector3, world_seed: PackedByteArray) -> float:
	return water_table_raw(d, world_seed)


## The RAW water table (the field the carve law and the biome law
## both read; one definition, no recursion). The MOUNTAIN LAW lives
## here: wet climates PERCH their table with the terrain (up to
## TABLE_PERCH of the local relief), so high bowls can hold standing
## water at ANY elevation -- the user's law, not a sea-only trick.
## PERF: sector-memoized (read by BOTH the water-surface law and the
## lake carve at every corner; two noise octaves + moisture + perch
## per miss is the priciest non-river corner call).
static var _water_table_cache = SECTOR_CACHE.new()
static func water_table_raw(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	if _shape_bypass == 0:
		var cached0 = _water_table_cache.get_value(d, world_seed)
		if cached0 != null:
			return float(cached0)
	var salt: int = _seed_salt(world_seed, "hydro_table")
	var sea: float = sea_level(world_seed)
	var base: float = _vnoise(d, salt, 2.0)
	var fine: float = 0.6 * _vnoise(d, salt + 1, 5.0)
	var raw: float = base * 0.75 + fine * 0.25
	var moist: float = climate_moisture(d, world_seed)
	var lift: float = smoothstep(DRY_T, SWAMP_T, moist) * Hydro.TABLE_LIFT
	var perch: float = smoothstep(SWAMP_T - 0.2, SWAMP_T + 0.1, moist) \
		* Hydro.TABLE_PERCH * maxf(_terrain_height_base(d, world_seed) - sea, 0.0)
	var out: float = sea - 4.0 + raw * 14.0 + lift * moist + perch
	if _shape_bypass == 0:
		_water_table_cache.set_value(d, world_seed, out)
	return out



## Memoized _hydro_gates for the fused-sample path (pure of (dir, seed)).
static func _hydro_gates_cached(d: Vector3, world_seed: PackedByteArray) -> Vector2:
	var dn: Vector3 = d.normalized()
	var cached = _gates_cache.get_value(dn, world_seed)
	if cached is Vector2:
		return cached
	var out: Vector2 = _hydro_gates(dn, world_seed)
	_gates_cache.set_value(dn, world_seed, out)
	return out


## THE HYDRO GATES (the ONE definition both the carve law and the
## water-surface law read): (gate, suppress). Gate = the basin
## DISTRICT band (a bump over the coarse cell: basins are discrete
## lake districts, not a planet-wide damp). Suppress = the spawn law
## (the boot plaza + apron stay dry). Both factors continuous.
static func _hydro_gates(d: Vector3, world_seed: PackedByteArray) -> Vector2:
	d = d.normalized()
	# THE SUN PANS EXCLUSION (v11): a desert atoll holds no basins --
	# the district gate dies over the pans, so the carve never presses
	# a lake into dry ground and the standing-water law never fills
	# the salt pans.
	if sun_pans_factor(d) > 0.0:
		return Vector2(0.0, 0.0)
	# THE POLAR EXCLUSION (v12): an ice cap holds no basins either --
	# the district gate dies over the caps, so the carve never presses a
	# lake into the polar land (measured: a stray basin pressed the north
	# pole to -3.4 m, under the sea, before this).
	if _polar_cap(d) > 0.0:
		return Vector2(0.0, 0.0)
	var salt: int = _seed_salt(world_seed, "hydro_table")
	var cell: float = _vnoise(d, salt, 2.0)
	var gate: float = smoothstep(Hydro.BASIN_T, Hydro.BASIN_T + 0.05, cell) \
		* (1.0 - smoothstep(Hydro.BASIN_T + 0.25, Hydro.BASIN_T + 0.35, cell))
	# THE ALPINE DISTRICTS (the rewiring): the coarse district field is
	# chance-blobbed per seed and its gate band never landed above sea
	# on every roll - upland basins died. A NEW independent salt
	# ("hydro_basin", freq 3.0) draws the UPLAND districts, opened only
	# ABOVE the lowland press horizon (base_h > sea + CARVE_MAX - 2,
	# smoothstepped +4) and faded by the same bump rim. Lowland
	# districts and every existing lake stay untouched.
	var basin_salt: int = _seed_salt(world_seed, "hydro_basin")
	var basin_cell: float = _vnoise(d, basin_salt, 3.0)
	var upland_gate: float = smoothstep(Hydro.BASIN_T, Hydro.BASIN_T + 0.05, basin_cell) \
		* (1.0 - smoothstep(Hydro.BASIN_T + 0.25, Hydro.BASIN_T + 0.35, basin_cell))
	if upland_gate > 0.0:
		var sea: float = sea_level(world_seed)
		var base_h: float = _terrain_height_base(d, world_seed)
		upland_gate *= smoothstep(sea + Hydro.LAKE_CARVE_MAX - 2.0, sea + Hydro.LAKE_CARVE_MAX + 2.0, base_h)
	gate = maxf(gate, upland_gate)
	# The SPAWN LAW is independent of the basin gate (a river flowing
	# through the apron still has its baseline honest): suppress = 1
	# near the boot. CONSUMERS read the COMPLEMENT (carve = press *
	# gate * (1 - suppress)) - the old raw multiply squeezed all the
	# planet's standing water into a spawn-hugging halo.
	var ang_spawn: float = d.angle_to(SPAWN_CENTER)
	var suppress: float = 1.0 - smoothstep(Hydro.SUPPRESS_IN, Hydro.SUPPRESS_OUT, ang_spawn)
	# THE BELT DRY LAW (v4, the visibility raise's hydrology half): the
	# apron's dry floor extends across the whole homeland plains belt
	# (HOMELAND_PLAINS_ANG) EXCEPT the authored cove bearing -- the
	# starter country reads meadow, not marsh. Measured
	# (tests/probe_tree_law_census): face 18's centroid + 133 of face
	# 16's plantable sites stood inside the water table's fill (LAKE
	# bands) within walking distance of the boot, so the species law
	# drew nothing -- the plaza's own suppress bracket (0.05..0.075)
	# stopped short of the belt. The cove window above stays its own
	# authored sea (the vista law outranks the belt).
	var cove_w2: float = _cove_window(d)
	if cove_w2 < 0.05:
		var belt: float = 1.0 - smoothstep(HOMELAND_PLAINS_ANG * 0.9, HOMELAND_PLAINS_ANG * 1.08, ang_spawn)
		suppress = maxf(suppress, belt)
	return Vector2(gate, suppress)


## THE RIVER CHANNEL field: how deep the river bed at a direction is
## (0 outside a channel). The channel is a capsule along each river
## segment: inside RIVER_RADIUS_ANG of the segment chord, depth falls
## off smoothly from the channel floor.
## PERFORMANCE LAW: per-direction results cache on the QUANTIZED
## direction (the same law the retired streamer's height cache reads) -- the
## mesh pass asks ~50k corners, each a O(rivers x steps) capsule
## sweep; without the cache a level-6 patch build hung the probe
## (measured: continent walk stalled). Same answer per quantized
## sector, so the law stays pure-reading.
## NOTE: cleared together with the height cache on any backend
## install/uninstall (the channel field and the spring/path derive
## both read the ground law; a stale cache would carve rivers with
## the OLD field's heights after a seam change).
## ESTUARY LAW (S14.7): a river's capsule radius GROWS toward its
## mouth. `mouth_factor` in [0,1]: 0 = spring end, 1 = the sea-side
## endpoint where the poly terminates against the sea line -- measured
## from the SEED (terminating height), so it is pure. Lake/hollow
## termini get 0 (no estuary on dry land). Sampled from paths the
## carve pass shares, so the channel field, bed carve, and the biome
## moisture ripple all widen together.
static func river_mouth_factor(seg_dir: Vector3, world_seed: PackedByteArray) -> float:
	var sea: float = sea_level(world_seed)
	for spec in river_specs_cached(world_seed):
		var n: int = spec.path.size()
		if n < 2:
			continue
		for i in range(n - 1):
			var p0: Vector3 = spec.path[i]
			var p1: Vector3 = spec.path[i + 1]
			var seg_len: float = p0.angle_to(p1)
			if seg_len < 1e-9:
				continue
			# Slerp position along the segment; mouth moves 0 -> 1 as
			# the terminating endpoint's BASE height approaches sea.
			var end_h: float = _terrain_height_base(spec.path[n - 1], world_seed)
			var t_l: float = clampf((end_h - sea) / 4.0, 0.0, 1.0)
			# Find the domain point's position along the whole path:
			# cheap version — the point's PROXIMITY to the mouth end
			# decides the factor (angular distance to path end,
			# normalized by the path span).
			if seg_dir.angle_to(spec.path[n - 1]) < seg_len * 4.0:
				return 1.0 - t_l
	return 0.0


## THE WATERFALL SEAM LAW (the owner's polish order): where a river
## fell HARD between two path nodes (drop >= WATERFALL_MIN_DROP),
## the face below the drop reads the falling water's pale seam.
## Value = the 0..1 paint mask (0 off-river). Geometry of the mask:
## along the chord the seam is a SHORT band centered on the drop
## segment's midpoint; across it a capsule of ~2x the river radius
## (the falling sheet is wider than the bed); vertically it covers
## the face from just under the drop TOP down past the landing.
static var _waterfall_cache = SECTOR_CACHE.new()
static var WATERFALL_MIN_DROP: float = 3.0
const WATERFALL_SEAM_SPAN_K: float = 0.6   # the along-chord band (x seg len)
const WATERFALL_SEAM_WIDTH_K: float = 2.0  # across-chord width (x river radius)
static func waterfall_seam_at(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var cached = _waterfall_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var best: float = 0.0
	var sea: float = sea_level(world_seed)
	# The surface height is INVARIANT across the spec scan (it reads d,
	# not the spec) -- hoisted so 32 waterfall segments pay ONE read.
	var lift: float = terrain_height(d, world_seed)
	for spec in river_specs_cached(world_seed):
		var n: int = spec.path.size()
		if n < 2:
			continue
		# STAGE-5 SEAM BOUND: skip a spec whose seam mask cannot reach d.
		if _river_spec_far_seam(d, spec):
			continue
		for si in range(n - 1):
			var drop: float = float(spec.drops[si])
			if drop < WATERFALL_MIN_DROP:
				continue
			var p0: Vector3 = spec.path[si]
			var p1: Vector3 = spec.path[si + 1]
			var seg_len: float = maxf(1e-6, p0.angle_to(p1))
			# The tangent-plane polyline read (same approximation the
			# channel capsule's chord law rides): project d onto the
			# segment frame, clamp along, weigh the perpendicular.
			var axis: Vector3 = (p1 - p0).normalized()
			var r: Vector3 = d - p0
			var along: float = r.dot(axis)
			var perp: float = (r - axis * along).length()
			var top_h: float = _terrain_height_base(p0, world_seed)
			var bottom_h: float = top_h - drop * 0.8
			var reach_ang: float = seg_len * WATERFALL_SEAM_SPAN_K
			var half_spread: float = (Hydro.RIVER_RADIUS_ANG if Hydro.RIVER_RADIUS_ANG > 0.0 else 0.004) * WATERFALL_SEAM_WIDTH_K
			var horiz: float = clampf(1.0 - (absf(along - seg_len * 0.5) / maxf(reach_ang, 1e-5)), 0.0, 1.0) \
					* clampf(1.0 - perp / maxf(half_spread, 1e-5), 0.0, 1.0)
			var band: float = smoothstep(bottom_h - 1.0, bottom_h + 1.0, lift) \
					* (1.0 - smoothstep(top_h - 0.5, top_h + 0.3, lift))
			var mask: float = clampf(horiz * band, 0.0, 1.0) * smoothstep(WATERFALL_MIN_DROP, WATERFALL_MIN_DROP + 3.0, drop)
			best = maxf(best, mask)
	_waterfall_cache.set_value(d, world_seed, minf(best, 1.0))
	return minf(best, 1.0)


## STAGE-5: the per-spec bounding test (exact reject). True when d
## is farther than the spec's bound from EVERY path point, so no
## capsule of this spec can contain d.
## The waterfall-seam analogue of _river_spec_far: the seam mask's
## reach is half_spread + one segment arc from an endpoint, so a
## query farther than seam_bound_ang from EVERY path point sees no
## seam -- an EXACT early-out (any mask hit implies an endpoint
## within seam_bound_ang).
static func _river_spec_far_seam(d_n: Vector3, spec) -> bool:
	var b: float = spec.seam_bound_ang
	for p in spec.path:
		if d_n.angle_to(p) <= b:
			return false
	return true


static func _river_spec_far(d_n: Vector3, spec) -> bool:
	var b: float = spec.bound_ang
	for p in spec.path:
		if d_n.angle_to(p) <= b:
			return false
	return true


static func river_channel(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	# Seed-tagged in the shared key law: different world seeds never
	# share a bucket (the untagged key read foreign specs' channels in
	# multi-seed callers).
	var cached = _channel_cache.get_value(d, world_seed)
	if cached != null:
		return float(cached)
	var best: float = 0.0
	var d_n: Vector3 = d
	var sea: float = sea_level(world_seed)
	for spec in river_specs_cached(world_seed):
		# STAGE-5 BOUND: reject the whole spec when d is farther than
		# its capsules can reach from EVERY path point.
		if _river_spec_far(d_n, spec):
			continue
		# PHY: the river's terminating BASE height decides the estuary:
		# sea-terminating poly = widen-to-mouth, otherwise constant.
		var end_h: float = _terrain_height_base(spec.path[spec.path.size() - 1], world_seed)
		var estuary_x: float = 0.0 if end_h > sea else 1.0
		var n: int = spec.path.size()
		for i in range(spec.path.size() - 1):
			var p0: Vector3 = spec.path[i]
			var p1: Vector3 = spec.path[i + 1]
			# Capsule test: min angle from d_n to the segment chord.
			var seg_len: float = p0.angle_to(p1)
			if seg_len < 1e-9:
				var ang: float = d_n.angle_to(p0)
				if ang < Hydro.RIVER_RADIUS_ANG:
					best = maxf(best, 1.0 - ang / Hydro.RIVER_RADIUS_ANG)
				continue
			# Slerp the chord: sample a few interior directions (a capsule
			# via direction-space samples, exact enough for a soft field).
			for si in range(1, 4):
				var t: float = float(si) / 4.0
				var axis: Vector3 = p0.cross(p1)
				if axis.length() < 1e-9:
					continue
				var mid: Vector3 = p0.rotated(axis.normalized(), seg_len * t).normalized()
				# ESTUARY: the radius at this sample grows toward the
				# mouth (t goes 0 spring-side -> 1 mouth-side along the
				# segment). i/(n-1) anchors the segment near the mouth.
				var mouth_t: float = clampf((float(i) + t) / maxf(float(n - 1), 1.0), 0.0, 1.0)
				var rad: float = Hydro.RIVER_RADIUS_ANG * (1.0 + Hydro.ESTUARY_WIDEN \
					* estuary_x * mouth_t * mouth_t)
				var ang2: float = d_n.angle_to(mid)
				if ang2 < rad:
					best = maxf(best, 1.0 - ang2 / rad)
		# Endpoints matter: the spring head + the mouth also carry a
		# round channel (the chord test above reads in-between samples
		# but a capsule END needs the endpoint disk).
		for ei in [0, spec.path.size() - 1]:
			var p: Vector3 = spec.path[ei]
			var pt: float = float(ei) / maxf(float(n - 1), 1.0)
			var rad_p: float = Hydro.RIVER_RADIUS_ANG * (1.0 + Hydro.ESTUARY_WIDEN \
				* estuary_x * pt * pt)
			var ang3: float = d_n.angle_to(p)
			if ang3 < rad_p:
				best = maxf(best, 1.0 - ang3 / rad_p)
	var out: float = clampf(best, 0.0, 1.0)
	_channel_cache.set_value(d, world_seed, out)  # bounds evict, never clear
	return out## The spring/path cache: one derive per process (deterministic). The
## carve and the channel field both read ONLY this cache.


static func river_specs_cached(world_seed: PackedByteArray) -> Array:
	var key: String = world_seed.hex_encode()
	var cached = _river_spec_cache.get_value(key)
	if cached != null:
		return cached
	var specs: Array = river_specs(world_seed)
	_river_spec_cache.set_value(key, specs)
	return specs


## PRIME seam: the boot must call this ONCE before any terrain height
## read (the hydrology carve reads springs/paths). Cheap (24 springs,
## 64 steps each). Returns the prime count for probes.
static func hydrology_prime(world_seed: PackedByteArray) -> int:
	var springs: Array = river_springs(world_seed)
	var key: String = world_seed.hex_encode()
	var filtered: Array = springs.filter(func(s): return s.path.size() >= 2)
	_river_spec_cache.set_value(key, filtered)
	return springs.size()


## Carved height law: terrain, then lakes/basins, then river channels.
## mode "_raw" = river carving ONLY (the flow law reads no lakes to
## avoid recursion); plain mode = full v3 law (lakes + channels).
static func terrain_height_carved(d: Vector3, world_seed: PackedByteArray, mode: String = "") -> float:
	# LANE-H2: the default mode is a pure per-(dir sector, seed) law, so
	# the whole carved result memoizes (not just the base field). Non-
	# default modes keep the original uncached path below.
	if mode == "" and _shape_bypass == 0 and _coast_bypass == 0:
		var ckey_dir: Vector3 = d.normalized()
		var cchit = _carved_cache.get_value(ckey_dir, world_seed)
		if cchit != null:
			return float(cchit)
		var ch: float = _terrain_height_carved_uncached(ckey_dir, world_seed, mode)
		_carved_cache.set_value(ckey_dir, world_seed, ch)
		return ch
	return _terrain_height_carved_uncached(d, world_seed, mode)


static func _terrain_height_carved_uncached(d: Vector3, world_seed: PackedByteArray, mode: String) -> float:
	var h: float = _terrain_height_base(d, world_seed)
	if mode != "_raw":
		h = hydro_lake_carve(d, world_seed, h)
	var channel: float = river_channel(d, world_seed)
	if channel > 0.0:
		var bed: float = minf(h - Hydro.RIVER_BED_DEPTH * channel, water_table_raw(d, world_seed) - 0.3)
		h = lerpf(h, bed, channel)
	# THE ROAD LAW (v1): the cart path owns its corridor - a smoothed
	# walk bed on land, a solid bridge deck over every water crossing
	# (the deck stands ABOVE the water line, never submerged). The
	# corridor fade keeps the 4 m walk-bound honest. "_noroad" serves
	# the pre-road field (the pathing law reads it - no cycle);
	# "_raw" is unchanged (river carving only).
	if mode != "_raw" and mode != "_noroad":
		h = road_height_override(d, world_seed, h)
		h = swamp_site_carve(d, world_seed, h)
	# THE PAVING IS THE LAST WORD: the settlement's paving outranks hydrology and
	# the cartway (a lake basin under the plaza is not a plaza). Inside the
	# paving's FULL angle the ground is exactly the plaza height, so the village
	# seats stand on the authored paving and nowhere else. The natural law keeps
	# its own full angle, so a world that authors nothing is unchanged.
	if mode != "_raw" and mode != "_noroad":
		if d.angle_to(SPAWN_CENTER) < plaza_flat_full_ang():
			h = SPAWN_HEIGHT
	return h


## The basin-carrying height component of standing water: press the
## bed toward (table - LAKE_BEDDROP). All gates live in the ONE shared
## definition (_hydro_gates) - the private pre-gate was removed (its
## smoothstep early-exit BEFORE reading the shared gates violated the
## one-definition law and starved every upland basin dry).
## THE BOWL LAW: the press COMPLETES the bowl - press = min(gap,
## reach); the reach scales with max(perched table, terrain altitude)
## (alpine bowls dig to their own scale; flatlands keep the flat
## pair). Continuity is the gate's smoothstep fades, never the cap -
## the 4 m walk-bound check still passes.
## THE SPAWN DIRECTION: the carve reads the COMPLEMENT of the
## suppress factor (the old raw multiply was the backwards halo).
## THE ISLAND SHIELD: seed-dependent carves yield to the island
## volcanic tier, faded across the ramp edge - the island top is
## exact under ANY seed (W5), banks/probe channels unaffected.
static func hydro_lake_carve(d: Vector3, world_seed: PackedByteArray, h: float) -> float:
	d = d.normalized()
	var gates: Vector2 = _hydro_gates_cached(d, world_seed)
	if gates.x <= 0.0:
		return h
	var table: float = water_table_raw(d, world_seed)
	var bed_target: float = table - Hydro.LAKE_BEDDROP
	var gap: float = h - bed_target
	if gap <= 0.0:
		return h
	var sea: float = sea_level(world_seed)
	var perched: float = maxf(table - sea, 0.0)
	var reach: float = maxf(Hydro.LAKE_CARVE_MAX, maxf(perched, h - sea))
	var press: float = minf(gap, reach)
	var carve: float = press * gates.x * (1.0 - gates.y) * (1.0 - _island_shape(d))
	return h - carve


## The v2 height law, kept bit-identical as _terrain_height_base.
static func terrain_height(dir: Vector3, world_seed: PackedByteArray) -> float:
	return terrain_height_carved(dir, world_seed, "")


## THE ONE MAP PALETTE: height band -> the colour a map paints. It used
## to live only inside world_map, so the minimap had no way to show real
## ground and painted a noise field instead. Both maps read this now.
static func map_color(h: float, sea: float) -> Color:
	if h < sea - 4.0:
		return Color(0.07, 0.20, 0.30)  # deep water
	if h < sea:
		return Color(0.13, 0.33, 0.44)  # shallow water
	if h < sea + 1.5:
		return Color(0.76, 0.70, 0.50)  # shore sand
	if h < 15.0:
		return Color(0.30, 0.46, 0.26)  # lowland
	if h < 28.0:
		return Color(0.24, 0.36, 0.21)  # highland
	if h < 38.0:
		return Color(0.45, 0.43, 0.40)  # mountain
	return Color(0.88, 0.90, 0.92)  # snow cap


## The LAND colour for a low-resolution map (the minimap radar): the drawn
## ground palette (climate biome base + snow cover), with water and shore on
## `map_color`'s depth bands. `map_color` alone reads absolute height, so the
## Haven plain (28-35 m, all grass) painted as one flat mountain-grey disk and
## the 122 m Sun Pans desert painted as snow. This reads the SAME climate
## biome law the drawn ground paints.
static func land_map_color(d: Vector3, world_seed: PackedByteArray, sea: float) -> Color:
	var dn: Vector3 = d.normalized()
	var gs: GroundSample = ground_sample(dn, world_seed)
	if gs.height < sea + 1.5:
		return map_color(gs.height, sea)
	var c: Color = biome_base_color(gs.biome_id)
	var snow: float = snow_cover_shaped(dn, gs.temperature, world_seed)
	if snow > 0.0:
		c = c.lerp(Color(0.88, 0.90, 0.93), clampf(snow, 0.0, 1.0) * 0.85)
	return c


## A river's spec: one carved polyline per spring.
class RiverSpec:
	var spring: Vector3
	var path: PackedVector3Array  # unit dirs, spring -> sea/lake
	## STAGE-5 BOUND (labs/prd-ground-sample.md): the largest angular
	## radius any point on this river's capsules can reach (the max
	## per-vertex radius + the slerp midpoints' arc bulge). A query
	## farther than bound_ang from EVERY path point is off the river
	## and the per-spec scan is skipped (an EXACT early-out: any hit
	## implies a path point within bound_ang, so the reject is safe).
	var bound_ang: float = 0.0
	## THE SEAM BOUND (same early-out for waterfall_seam_at): a
	## waterfall mask needs d within (half_spread + one segment arc)
	## of a path ENDPOINT, so a query farther than that from EVERY
	## path point sees no seam -- the per-spec scan is skipped.
	var seam_bound_ang: float = 0.0
	## THE DROP TRACKING (the waterfall seam law): per segment's base
	## height fall (meters, positive downhill). Zero = a gentle reach;
	## a DROP (>= WATERFALL_MIN_DROP) marks a waterfall seam.
	var drops: PackedFloat32Array = PackedFloat32Array()


## SPRINGS: seed-derived river sources. One per land noise cell (the
## coarse moisture grid). Pure: same seed, same springs everywhere.
## IMPORTANT: springs/pathing read the BASE heightfield only (the
## carve law reads THEM -- no cycle back).
static func river_springs(world_seed: PackedByteArray) -> Array:
	# T149: the river network is traced on the PRE-SHAPE land field (the shape
	# delta fades out along the river corridors), so the specs, their drops and
	# the carved beds stay identical to the pre-shape hydrology.
	_shape_bypass += 1
	var salt: int = _seed_salt(world_seed, "hydro_springs")
	var out: Array = []
	for i in range(24):
		var acc: int = salt
		acc = (acc * 131 + i) % 9007199254740991
		var rng := RandomNumberGenerator.new()
		rng.seed = acc
		# A random unit direction per spring (deterministic stream).
		var d: Vector3 = Vector3(rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0)
		if d.length() < 0.001:
			continue
		d = d.normalized()
		# Springs are LAND law only: air-starts die here.
		# THE SPRING REDRAW: a blind draw starves thin-land seeds (the
		# census fell to 1 river on the recalibrated ocean planet), so
		# sea/air draws RE-DRAW the same bounded way the rock specs
		# re-draw spawn-adjacent dirs. Deterministic (one rng stream):
		# same seed, same redraws on every machine. At most 8 redraws,
		# then this spring dies as before.
		var sea: float = sea_level(world_seed)
		var land: float = _land_mass_seeded(d, world_seed)
		var h: float = _terrain_height_base(d, world_seed)
		for _try in range(8):
			if land >= 0.3 and h > sea:
				break
			var d_new: Vector3 = Vector3(rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0)
			if d_new.length() < 0.001:
				continue
			d = d_new.normalized()
			land = _land_mass(d, _seed_salt(world_seed, "terrain"))
			h = _terrain_height_base(d, world_seed)
		if land < 0.3 or h < sea:
			continue
		var spec := RiverSpec.new()
		spec.spring = d
		spec.path = river_path(d, world_seed)
		# THE DROP TRACKING: per segment's base fall, measured from the
		# path itself (the river law's own read). Computed at spec
		# build so every waterfall scan pays O(segments) dict reads,
		# not the full base-height re-derivation per corner.
		var nn: int = spec.path.size()
		spec.drops.resize(nn - 1)
		for si in range(nn - 1):
			spec.drops[si] = _terrain_height_base(spec.path[si], world_seed) \
				- _terrain_height_base(spec.path[si + 1], world_seed)
		# STAGE-5 BOUND: the widest per-vertex radius over the path
		# (estuary mouth = the max), padded by the slerp midpoint bulge
		# + a hair for float error. Conservative (over-, never under-).
		var max_rad: float = Hydro.RIVER_RADIUS_ANG
		for bi in range(nn):
			var bt: float = float(bi) / maxf(float(nn - 1), 1.0)
			max_rad = maxf(max_rad, Hydro.RIVER_RADIUS_ANG * (1.0 + Hydro.ESTUARY_WIDEN * bt * bt))
		var max_seg: float = 0.0
		for mi in range(nn - 1):
			max_seg = maxf(max_seg, spec.path[mi].angle_to(spec.path[mi + 1]))
		var half_spread: float = (Hydro.RIVER_RADIUS_ANG if Hydro.RIVER_RADIUS_ANG > 0.0 else 0.004) * WATERFALL_SEAM_WIDTH_K
		spec.seam_bound_ang = half_spread + 2.0 * max_seg + 1e-3
		spec.bound_ang = max_rad + 0.02 * max_rad + 1e-4
		out.append(spec)
	_shape_bypass -= 1
	return out


## THE RIVER FLOW LAW: greedy steepest descent (deterministic ties by
## spring direction's own axes), max RIVER_MAX_STEPS steps of
## RIVER_STEP_ANG, until the sea or a deep table basin. Pure.
static func river_path(spring: Vector3, world_seed: PackedByteArray) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array([spring.normalized()])
	var cur: Vector3 = spring.normalized()
	var sea: float = sea_level(world_seed)
	for _step in range(Hydro.RIVER_MAX_STEPS):
		var best_dir: Vector3 = Vector3.ZERO
		var best_h: float = 1e9
		# Tangent frame around cur (deterministic: built from cur).
		var hint: Vector3 = Vector3(0, 1, 0) if absf(cur.dot(Vector3(0, 1, 0))) < 0.9 else Vector3(1, 0, 0)
		var t1: Vector3 = cur.cross(hint).normalized()
		var t2: Vector3 = cur.cross(t1).normalized()
		for k in range(8):
			var ang: float = TAU * float(k) / 8.0
			# Tangent ring around cur at RIVER_STEP_ANG: candidates sit
			# along the LOCAL surface tangent (great-circle sense), so the
			# ring is real directions on the sphere, not stretched chords
			# of (cur + tan) sums.
			var tangent: Vector3 = t1 * cos(ang) + t2 * sin(ang)
			var rot_axis: Vector3 = tangent.cross(cur)
			if rot_axis.length() <= 1e-9:
				rot_axis = t1
			var cand: Vector3 = cur.rotated(rot_axis.normalized(), Hydro.RIVER_STEP_ANG).normalized()
			# THE ISLAND SHIELD (pathing side): the volcanic island is a
			# WALL to the flow law - each candidate's cost carries the
			# tier's relief so greedy rivers ROUTE around it instead of
			# biting the plateau top under any seed. Banks/probe
			# channels are unaffected (the shield is island-local).
			var cand_raw: float = _terrain_height_base(cand, world_seed)
			var hh: float = cand_raw + Hydro.ISLAND_FLOW_WALL * _island_shape(cand)
			if hh < best_h:
				best_h = hh
				best_dir = cand
		# Kill: reached the sea.
		if best_h <= sea + 0.2 or best_dir.is_zero_approx():
			if not best_dir.is_zero_approx():
				out.append(best_dir)
			return out
		# HOLLOW LAW: no downhill step left => the river ENDS here (it
		# feeds a hollow -- a pond, a marsh, a basin lake). Greedy rivers
		# never climb: taking an uphill best-candidate was the bug the
		# probe caught (a 1.17 m up-step on a ridge crest).
		if best_h >= _terrain_height_base(cur, world_seed) - 0.05:
			return out
		cur = best_dir
		out.append(cur)
	return out


## The CLEARANCE law (probe-pin helper): does a river REALLY run
## downhill, step by step, and terminate? Strict L1 check. Reads the
## PRE-ROAD field (_noroad): the hydraulic truth is the river's own
## carve - a road deck or a graded bank landing on the channel is a
## structure OVER the water, not the water's law.
static func river_goes_downhill(path: PackedVector3Array, world_seed: PackedByteArray) -> float:
	var worst: float = 0.0
	for i in range(path.size() - 1):
		var h0: float = terrain_height_carved(path[i], world_seed, "_noroad")
		var h1: float = terrain_height_carved(path[i + 1], world_seed, "_noroad")
		worst = maxf(worst, h1 - h0)  # punish any up-step
	return worst  # <= ~0 means strictly downhill (within noise)


## Rivers that exist (specs with path length >= 2, land-legal).
## The retired streamer carves the bed + raises the local table by these in
## slice 3's render pass; the LAW already carries them as data.
static func river_specs(world_seed: PackedByteArray) -> Array:
	var out: Array = []
	for spec in river_springs(world_seed):
		if spec.path.size() >= 2:
			out.append(spec)
	return out


## THE ROCK FIELD LAW (see ROCK_FIELD_DENSITY_KM2). One prop chunk's field
## rocks, derived from the chunk key alone -- the same key the prop layer
## builds and the walk law looks up, so there is exactly one list.
##
## The count is `density(biome) * chunk_area * slope * elevation * patch`,
## stochastically rounded (unbiased: a chunk whose expected count is 0.4
## carries a rock 40% of the time, and the average over many chunks is
## exactly the density). Placement is uniform inside the cell
## (`PropChunk.cell_point`), so rocks do not clump on cell corners the way
## a barycentric draw on the face clustered the landmarks.
##
## Pure and cached per (seed, key): no scene nodes, no provider, no order
## dependence -- the walk law runs it on the main thread, the prop layer on
## its derive path.
static var _rock_field_cache: Dictionary = {}

## The cache key is an INT: the walk law runs this for every cell under the
## player every frame, and `str(world_seed)` builds a 32-byte string per call.
static var _rock_field_tag: int = 0
static var _rock_field_tag_seed: PackedByteArray = PackedByteArray()


## The seed as an int, cached: `str(world_seed)` builds a 32-byte string,
## and the walk law keys a cache on it per cell per frame.
static func _seed_tag(world_seed: PackedByteArray) -> int:
	if world_seed != _rock_field_tag_seed:
		var acc: int = 0
		for b in world_seed:
			acc = (acc * 131 + b) % 9007199254740991
		_rock_field_tag = acc
		_rock_field_tag_seed = world_seed
	return _rock_field_tag


static func _rock_field_key(world_seed: PackedByteArray, chunk_key: int) -> int:
	return (_seed_tag(world_seed) * 1000003 + chunk_key) % 9007199254740991


static func rock_field_specs(world_seed: PackedByteArray, chunk_key: int) -> Array:
	var ckey: int = _rock_field_key(world_seed, chunk_key)
	var hit = _rock_field_cache.get(ckey)
	if hit != null:
		return hit
	var out: Array = []
	var center: Vector3 = PropChunk.chunk_center_dir(chunk_key, ROCK_FIELD_DEPTH)
	var sea: float = sea_level(world_seed)
	var h: float = terrain_height(center, world_seed)
	# Below the waterline the seabed keeps its own beds (the deep gardens);
	# the field is dry-land dressing.
	if h < sea - 0.6:
		_rock_field_cache[ckey] = out
		return out
	var center_bid: int = climate_biome_id(center, world_seed)
	var base: float = float(ROCK_FIELD_DENSITY_KM2.get(center_bid, 0.0))
	if base <= 0.0:
		_rock_field_cache[ckey] = out
		return out
	# TALUS: rock gathers under cliffs and on broken ground. The slope term
	# is the measured gradient magnitude (rise over run), capped so a cliff
	# does not become a wall of rocks.
	var slope: float = terrain_slope(center, world_seed)
	var slope_mult: float = 1.0 + 1.6 * clampf(slope / 0.9, 0.0, 1.0)
	# THE HIGHLANDS ARE STONIER: exposure above the sea adds rock up to the
	# tree line, the way bare uplands shed soil.
	var elev: float = clampf((h - sea) / 240.0, 0.0, 1.0)
	var elev_mult: float = 1.0 + 0.8 * elev
	# PATCHES, not dust: one low-frequency field so rock arrives in runs and
	# fields (a scree apron, a boulder-strewn rise) instead of an even mist.
	var patch: float = _vnoise(center, _seed_salt(world_seed, "rock_field"), 11.0)
	var patch_mult: float = 0.30 + 1.40 * patch
	var dens: float = base * slope_mult * elev_mult * patch_mult
	var area: float = PropChunk.chunk_area_km2(ROCK_FIELD_RADIUS, ROCK_FIELD_DEPTH)
	var expect: float = dens * area
	var bytes: PackedByteArray = SeedChain.derive_seed(
		[world_seed], "terrain/%s/rock_field/%d" % [RULESET_VERSION, chunk_key])
	var acc: int = 0
	for b in bytes:
		acc = (acc * 131 + b) % 9007199254740991
	var rng := RandomNumberGenerator.new()
	rng.seed = acc
	var count: int = int(floor(expect))
	if rng.randf() < expect - float(count):
		count += 1
	# T146: sizes read the biome and the slope; clusters open in rocky runs.
	var bid: int = climate_biome_id(center, world_seed)
	var bs: float = float(ROCK_FIELD_BIOME_SCALE.get(bid, 1.0))
	var sf: float = 1.0 + ROCK_FIELD_SLOPE_SCALE * clampf(slope / 0.9, 0.0, 1.0)
	var up: Vector3 = center
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(0, 0, -1)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	var north: Vector3 = up.cross(east)
	var cluster_p: float = 0.22 + 0.50 * smoothstep(0.45, 0.78, patch)
	for i in range(count):
		# Reflect into the cell's TRIANGLE instead of clamping onto its
		# diagonal: clamping can land the point in the next cell over, and then
		# the walk law (which finds a chunk by direction) would not see a rock
		# the renderer drew (measured: 5 of 40 rocks off-cell). Reflection is
		# uniform on the triangle, so the density is unchanged.
		var cu: float = rng.randf()
		var cv: float = rng.randf()
		if cu + cv > 1.0:
			cu = 1.0 - cu
			cv = 1.0 - cv
		var cdir: Vector3 = PropChunk.cell_point(chunk_key, cu, cv, ROCK_FIELD_DEPTH)
		var as_cluster: bool = rng.randf() < cluster_p
		var members: int = rng.randi_range(ROCK_CLUSTER_MIN, ROCK_CLUSTER_MAX) if as_cluster else 1
		for m in range(members):
			var spec := RockSpec.new()
			if members == 1:
				spec.dir = cdir
				spec.scale = rng.randf_range(ROCK_FIELD_SCALE_MIN, ROCK_FIELD_SCALE_MAX) * bs * sf
			else:
				var ang: float = rng.randf_range(0.0, TAU)
				var rad: float = rng.randf_range(0.7, ROCK_CLUSTER_RADIUS_M) if m > 0 else 0.0
				spec.dir = (cdir * ROCK_FIELD_RADIUS + east * (cos(ang) * rad) + north * (sin(ang) * rad)).normalized()
				# The first stone is the cluster anchor; the satellites run
				# smaller, so a cluster reads as one big boulder and its rubble.
				var ck: float = 1.0 if m == 0 else rng.randf_range(0.55, 1.05)
				spec.scale = maxf(rng.randf_range(ROCK_FIELD_SCALE_MIN, ROCK_FIELD_SCALE_MAX) * ck, ROCK_FIELD_SCALE_MIN) * bs * sf
			spec.yaw = rng.randf_range(0.0, TAU)
			# THE WATER TEST runs HERE, not in the renderer: the walk law must
			# see exactly the rocks the prop layer builds, or a shoreline stone
			# that was filtered out still lifts the walker's feet.
			var sh: float = terrain_height(spec.dir, world_seed)
			if sh < sea - 0.6:
				continue
			var ws: float = hydro_water_surface(spec.dir, world_seed)
			# T146: shallow standing water keeps its river and lake stones (the
			# wet dark base sits at the local waterline); deeper water refuses.
			if ws > -1.0e8 and ws > sh + ROCK_WATER_MAX_M:
				continue
			out.append(spec)
	_rock_field_cache[ckey] = out
	return out


## The local ground gradient as rise-over-run at one direction (a 12 m
## stencil, so the read is a hillside, not a facet). Used by the rock field
## and available to any scatter law that wants a slope mask.
static func terrain_slope(dir: Vector3, world_seed: PackedByteArray) -> float:
	var d: Vector3 = dir.normalized()
	var hint: Vector3 = Vector3(0, 1, 0) if absf(d.y) < 0.9 else Vector3(1, 0, 0)
	var t1: Vector3 = d.cross(hint).normalized()
	var t2: Vector3 = d.cross(t1).normalized()
	var eps: float = 12.0 / ROCK_FIELD_RADIUS
	var h0: float = terrain_height(d, world_seed)
	var hx: float = terrain_height((d + t1 * eps).normalized(), world_seed)
	var hy: float = terrain_height((d + t2 * eps).normalized(), world_seed)
	return Vector2(hx - h0, hy - h0).length() / (eps * ROCK_FIELD_RADIUS)


## THE WALK-OVER CAP: the height the radial snap rides over small rocks.
## Unions BOTH layers -- the per-face landmarks and the density field of
## the direction's own cell plus its six neighbours, so a rock straddling a
## cell border never pops in and out of the walk.
static func rock_top_height(dir: Vector3, world_seed: PackedByteArray, face: int, base_radius: float) -> float:
	var d: Vector3 = dir.normalized()
	var best: float = _rock_caps_in(rock_specs(world_seed, face), d, base_radius)
	# THE DISC SET, not the cell: picking only the cell that holds `d` makes
	# the rock set a step function of direction, so the cap jumped ~1 m at
	# every cell border (test-caught: a march across a border kept its jump
	# at any resolution). A rock's cap is ~2.5 m and a cell is ~330 m, so
	# the cells that can contribute are the holder plus its 6 neighbours --
	# O(1) key arithmetic, no scan. A cell entering or leaving that set is
	# two cells away, i.e. farther than any cap, so the max stays continuous.
	var key: int = PropChunk.chunk_for_dir(d, ROCK_FIELD_DEPTH)
	best = maxf(best, _rock_caps_in(rock_field_specs(world_seed, key), d, base_radius))
	var c: Vector2i = PropChunk.cell_of(key)
	var n: int = PropChunk.cells_per_edge(ROCK_FIELD_DEPTH)
	if c.x == 0 or c.y == 0 or c.x + c.y >= n - 1:
		# A face-border cell has neighbours on the other face: ask the grid.
		var reach: float = (ROCK_RADIUS * ROCK_FIELD_SCALE_CEIL * 0.9) / maxf(base_radius, 1.0)
		for nk in PropChunk.chunks_in_radius(d, reach, ROCK_FIELD_DEPTH):
			if nk != key:
				best = maxf(best, _rock_caps_in(rock_field_specs(world_seed, nk), d, base_radius))
	else:
		var f: int = PropChunk.face_of(key)
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var nk2: int = PropChunk.make_key(f, c.x + off.x, c.y + off.y)
			best = maxf(best, _rock_caps_in(rock_field_specs(world_seed, nk2), d, base_radius))
	return best

## The tallest cap among `specs` at direction `d` (0.0 if none is near).
static func _rock_caps_in(specs: Array, d: Vector3, base_radius: float) -> float:
	var best: float = 0.0
	for s in specs:
		# CHORD, not angle: a cap is ~6e-5 rad wide, and acos on float32
		# unit vectors has ~5e-4 rad of error -- the angle test dropped the
		# rock at its OWN direction (test-caught). |d - dir| is exact enough
		# at this scale and costs no trig.
		var r: float = (ROCK_RADIUS * s.scale * 0.9) / base_radius
		var d2: float = (d - s.dir).length_squared()
		if d2 >= r * r:
			continue
		var h: float = (ROCK_EMBED + ROCK_RADIUS * s.scale) * smoothstep(0.0, 1.0, 1.0 - d2 / (r * r))
		if h > best:
			best = h
	return best

## THE WALK LAW: the height the radial snap rides. Terrain (when the
## heightfield is on -- planet scale) plus small-rock walk-over caps.
## Boulders are deliberately absent: they block (colliders), and the
## climb law's mantle raycast reads their tops from the colliders.
static func walk_height(dir: Vector3, world_seed: PackedByteArray, face: int, base_radius: float, terrain_on: bool) -> float:
	var h: float = 0.0
	if terrain_on:
		h = terrain_height(dir, world_seed)
	return h + rock_top_height(dir, world_seed, face, base_radius)


# -- THE RIVER FLOW LAW (the current slice, v1) -------------------------

## Rivers RUN: water moves spring -> mouth through every channel
## capsule, and standing water (lakes, ponds) drifts toward its
## outlet. The flow is PURE derived data riding the carved river
## specs (no per-tick state); the movement laws (the wade band, the
## swim driver, the water mounts) apply it as positional drift or a
## speed tax per their own profile. All heights/turns stay in the
## planar-tangent frame (no radial component - the water stays in
## its bed).

## The flow profile: full channel pull on the spring side, eased in
## the estuary (the mouth fans wide - the current dies there).
const RIVER_FLOW_BASE: float = 2.4      # m/s channel cruise
const RIVER_FLOW_MOUTH_EASE: float = 0.6
const LAKE_DRIFT_SPEED: float = 0.35    # m/s standing-water drift

static var _flow_cache = SECTOR_CACHE.new()
static var _drift_cache = SECTOR_CACHE.new()


## THE LOCAL FLOW DIRECTION (unit tangent, mouth-ward) at a
## direction. Zero vector off every channel.
static func river_flow_at(d: Vector3, world_seed: PackedByteArray) -> Vector3:
	d = d.normalized()
	var cached = _flow_cache.get_value(d, world_seed)
	if cached != null:
		return cached
	var best: float = 0.0
	var flow: Vector3 = Vector3.ZERO
	for spec in river_specs_cached(world_seed):
		# STAGE-5 BOUND: same reject as river_channel.
		if _river_spec_far(d, spec):
			continue
		var n: int = spec.path.size()
		for i in range(n - 1):
			var p0: Vector3 = spec.path[i]
			var p1: Vector3 = spec.path[i + 1]
			var seg_len: float = p0.angle_to(p1)
			if seg_len < 1e-9:
				continue
			var axis: Vector3 = p0.cross(p1).normalized()
			for si in range(1, 4):
				var t: float = float(si) / 4.0
				var mid: Vector3 = p0.rotated(axis, seg_len * t).normalized()
				var ang: float = d.angle_to(mid)
				if ang < Hydro.RIVER_RADIUS_ANG:
					var w: float = 1.0 - ang / Hydro.RIVER_RADIUS_ANG
					if w > best:
						best = w
						# The rotation derivative along p0 -> p1: the
						# tangent poised mouth-ward (axis x mid).
						flow = axis.cross(mid).normalized()
		# The spring head: no upstream segment sits there, so the head
		# disk carries the FIRST segment's tangent.
		if n > 1:
			var head: Vector3 = spec.path[0]
			var ang_head: float = d.angle_to(head)
			if ang_head < Hydro.RIVER_RADIUS_ANG \
					and 1.0 - ang_head / Hydro.RIVER_RADIUS_ANG > best:
				best = 1.0 - ang_head / Hydro.RIVER_RADIUS_ANG
				flow = head.cross(spec.path[1]).normalized()
	_flow_cache.set_value(d, world_seed, flow)  # bounds evict, never clear
	return flow


## THE FLOW SPEED (m/s) at a direction: the channel's pull, eased in
## the estuary. Zero off-channel.
static func river_flow_speed(d: Vector3, world_seed: PackedByteArray) -> float:
	d = d.normalized()
	var c: float = river_channel(d, world_seed)
	if c <= 0.0:
		return 0.0
	var mouth: float = river_mouth_factor(d, world_seed)
	return RIVER_FLOW_BASE * (1.0 - RIVER_FLOW_MOUTH_EASE * mouth)


## THE STANDING-WATER DRIFT: lakes and ponds drift TOWARD their
## outlet - the deepest rim direction of a small ring walk, applied
## at a slow stroll. Zero on dry ground and in the channel core (the
## river's own pull owns the river there).
static func water_drift_at(d: Vector3, world_seed: PackedByteArray) -> Vector3:
	d = d.normalized()
	var cached = _drift_cache.get_value(d, world_seed)
	if cached != null:
		return cached
	var out: Vector3 = Vector3.ZERO
	var surface: float = hydro_water_surface(d, world_seed)
	var h: float = terrain_height(d, world_seed)
	if surface - h > Hydro.BEACH_MIN:
		var c: float = river_channel(d, world_seed)
		if c > 0.4:
			out = river_flow_at(d, world_seed) * river_flow_speed(d, world_seed)
		else:
			# A small tangent-plane ring walk: the deepest neighbor
			# decides the outlet direction (the drift follows it).
			var frame: Vector3 = Vector3(0, 1, 0) if absf(d.dot(Vector3(0, 1, 0))) < 0.9 else Vector3(1, 0, 0)
			var t1: Vector3 = d.cross(frame).normalized()
			var t2: Vector3 = d.cross(t1).normalized()
			var deep: Vector3 = Vector3.ZERO
			var deep_h: float = h
			for k in range(4):
				var ang: float = TAU * float(k) / 4.0
				var rot_axis: Vector3 = t1 * cos(ang) + t2 * sin(ang)
				var cand: Vector3 = d.rotated(rot_axis, 0.003).normalized()
				var ch: float = terrain_height(cand, world_seed)
				if ch < deep_h:
					deep_h = ch
					deep = cand
			if not deep.is_zero_approx():
				var tangent: Vector3 = deep - d
				tangent = (tangent - d * tangent.dot(d)).normalized()
				out = tangent * LAKE_DRIFT_SPEED
	_drift_cache.set_value(d, world_seed, out)  # bounds evict, never clear
	return out


# -- THE ROAD LAW (v1: the village -> capitol cart path) ----------------

## An auto-generated cart road from the village harbor to the capitol
## plaza: a seeded cross-country meander that prefers flat land and
## river/lake crossings (every crossing gets a solid bridge deck),
## carving a smooth walkable bed through its corridor. Same seed
## discipline as every other law: pure, deterministic, data-first.

## The road kind ids (the RoadData schema carries the data-driven
## materials; the law carries the built-in palette defaults).
class RoadKind:
	const TRAIL: int = 0         # packed earth trail
	const COBBLE: int = 1        # cobblestone highway

const ROAD_STEP_ANG: float = 0.004        # 80 m segments at the 20 km planet
const ROAD_ANG: float = 0.010             # the corridor half-width (~200 m)
## THE DRAWN RIBBON: the plank deck the renderer builds along every cartway.
## The renderer draws it this wide (globe_clipmap reads this constant), so the
## law that owns the road also owns how much ground the road OCCUPIES: nothing
## stands on the deck, and the scatter layer asks `on_road_ribbon` before it
## plants. (~64 m at the canon 20 km radius.)
const ROAD_RIBBON_HALF_ANG: float = 0.0032
const ROAD_CLEAR_ANG: float = 0.030       # the respect belt (~600 m: spawns/aggro keep off)
const ROAD_BRIDGE_DECK: float = 1.2       # deck sits this far above the local waterline
## THE WATER/BRIDGE GATE PAIR: one source for both sides of the decision. The
## page paints a river where `river_channel > WATER_PAINT_GATE`, and a deck
## (a node whose weight is above DECK_PIN) suppresses that page because the
## planks cover it. The deck law pins a node at the SAME gate, so "a deck over
## water" and "water under a deck" cannot drift apart again.
const WATER_PAINT_GATE: float = 0.55
const DECK_PIN: float = 0.4
const ROAD_WADE_MARGIN: float = 0.5       # road floor never sits closer than this to water
const ROAD_CUT_MAX: float = 12.0          # max bed cut below the natural terrain
const ROAD_MAX_STEPS: int = 320
const ROAD_TURN_SPAN: int = 9             # aim-cone breadth (odd)

static var _road_spec_cache = LRU_CACHE.new(4)
# TWO state caches: the corridor probe and the respect belt probe ask
# DIFFERENT radii over the same keys - one shared cache would serve
# whichever radius ran first (a law break, caught at design time).
static var _road_state_cache = SECTOR_CACHE.new()
static var _road_clear_cache = SECTOR_CACHE.new()


## A built road: the meander polyline + per-node walk surface
## (bed or deck) + per-node deck weight (0 = open road bed, 1 = bridge).
class RoadSpec:
	var kind: int = RoadKind.TRAIL
	var id: String = ""
	var path: PackedVector3Array
	var beds: PackedFloat32Array   # meters above the base surface, per node
	var bridges: PackedFloat32Array
	## THE PROBE SET (the road analogue of RiverSpec.bound_ang): the
	## EXACT membership point set _road_probe scans -- every node plus
	## each segment's two slerp thirds -- precomputed ONCE at build so a
	## per-vertex query never re-derives a midpoint (cross + rotated +
	## normalized per segment). probe_bed/probe_deck = the surface to land
	## on a hit. The weight law is bit-identical to the inline probe.
	var probe_pts: PackedVector3Array = PackedVector3Array()
	var probe_bed: PackedFloat32Array = PackedFloat32Array()
	var probe_deck: PackedFloat32Array = PackedFloat32Array()
	## THE CHECKPOINT BOUND: a coarse node subset + the max nearest-
	## checkpoint distance over the probe set, padded by the widest query
	## radius. A query farther than bound_ang from EVERY checkpoint cannot
	## be within any probe radius -- an EXACT reject (like RiverSpec.bound_ang).
	var bound_pts: PackedVector3Array = PackedVector3Array()
	var bound_ang: float = 0.0


## THE MAINLAND FERRY HARBOR: the rim of the authored strait (the
## settlement that owns the strait crossing; the cart road's far leg).
## NOT the StarterVillage HarborDock, which rides `harbor_frame()` on the
## cove strand. Sits on the boot side of the moat band, at the island's
## bearing.
static func village_harbor_dir() -> Vector3:
	var isl: Vector3 = ISLAND_CENTER.normalized()
	return isl.rotated(Vector3(0, 1, 0), -(ISLAND_MOAT_OUTER + ISLAND_ANGULAR_REACH + 0.004)).normalized()


## THE CAPITOL PLAZA: the opposite bearing at the same range - the
## far coast of the starter continent (a real cart journey across
## the homeland, up to the road law to route it).
static func capitol_plaza_dir() -> Vector3:
	return capitol_dir()


## THE MOUNTAIN TRAIL BEARING: the trail's far end, DERIVED from the
## ground rather than authored -- sample a ring of bearings around the
## village at trail range and take the one whose crest is highest, so a
## seed that moves the range moves the trail with it.
const MOUNTAIN_SCAN_N: int = 24
const MOUNTAIN_RANGE_ANG: float = 0.11      # ~2.2 km out at the 20 km planet

static func mountain_trail_dir(world_seed: PackedByteArray) -> Vector3:
	var from: Vector3 = village_harbor_dir()
	var east: Vector3 = Vector3(0, 1, 0).cross(from)
	if east.length() < 0.001:
		east = Vector3(1, 0, 0)
	east = east.normalized()
	var north: Vector3 = from.cross(east).normalized()
	var best: Vector3 = from
	var best_h: float = -1e18
	for k in range(MOUNTAIN_SCAN_N):
		var ang: float = TAU * float(k) / float(MOUNTAIN_SCAN_N)
		var dir: Vector3 = (from * cos(MOUNTAIN_RANGE_ANG) \
			+ (east * cos(ang) + north * sin(ang)) * sin(MOUNTAIN_RANGE_ANG)).normalized()
		# The crest, not one sample: the trail aims at the high ground of
		# the last stretch, so a single noisy bump cannot steal the bearing.
		var h: float = -1e18
		for step in range(3):
			var dd: Vector3 = from.slerp(dir, 0.65 + 0.175 * float(step)).normalized()
			h = maxf(h, _terrain_height_base(dd, world_seed))
		if h > best_h:
			best_h = h
			best = dir
	return best

## THE CROSSING BEARING: where a cartway would actually meet water. The rivers
## are carved by the hydrology, so a crossing coordinate cannot be authored --
## it has to be DERIVED, the same way `mountain_trail_dir` derives the trail's
## far end from the ground. This walks every river node and takes the nearest
## one that sits on the village -> capitol corridor AND reads as a channel, so
## a seed that moves a river moves the bridge with it.
##
## Reach, not force: a river farther than CROSSING_REACH_ANG from the corridor
## is not called a crossing. When nothing is in reach the bearing is ZERO and
## the road table drops it -- a cartway with no bridge is an honest outcome,
## a cartway bridged over dry grass is the bug.
const CROSSING_REACH_ANG: float = 0.06    # ~1.2 km at the 20 km planet
const CROSSING_WATER_GATE: float = 0.55   # the gate the water page paints at

static func river_crossing_dir(world_seed: PackedByteArray) -> Vector3:
	var a: Vector3 = village_harbor_dir()
	var b: Vector3 = capitol_plaza_dir()
	var span: float = a.angle_to(b)
	var best_d: float = 1e18
	var best: Vector3 = Vector3.ZERO
	var best_where: String = ""
	for spec in river_specs_cached(world_seed):
		for i in range(spec.path.size()):
			var q: Vector3 = spec.path[i]
			var d: float = corridor_distance_ang(q, a, b, span)
			if d > CROSSING_REACH_ANG or d >= best_d:
				continue
			# A node only counts as the crossing if the water law agrees there
			# is water: the same gate the page is painted at.
			if river_channel(q, world_seed) <= CROSSING_WATER_GATE:
				continue
			best_d = d
			best = q
			best_where = "%d node %d" % [river_specs_cached(world_seed).find(spec), i]
	if best.is_zero_approx():
		push_warning("no river reaches the village->capitol corridor within %.0f m: the capitol cartway crosses no water on this seed"
			% (CROSSING_REACH_ANG * 20000.0))
	else:
		print("[roads] crossing bearing %s at %.0f m from the corridor" % [best_where, best_d * 20000.0])
	return best


## The angular distance from a direction to the geodesic arc a->b: project onto
## the arc's great circle and clamp to the endpoints (off-arc answers the
## nearer endpoint, which is what "how far from this road" means).
static func corridor_distance_ang(q: Vector3, a: Vector3, b: Vector3, span: float) -> float:
	var n: Vector3 = a.cross(b)
	if n.length() < 1e-9:
		return q.angle_to(a)
	var qp: Vector3 = (q - n.normalized() * q.dot(n.normalized())).normalized()
	var ang: float = a.angle_to(qp) + qp.angle_to(b)
	if absf(ang - span) < 0.02:
		return q.angle_to(qp)
	return minf(q.angle_to(a), q.angle_to(b))


## THE ROAD TABLE: every cartway the world ships, as (id, kind, from, to).
## Two lanes leave the village harbor: the capitol highway (cobblestone,
## the trade road to the coast city) and the mountain trail (packed earth,
## toward the range). Adding a road is a row here, not a new law.
## THE RIVER CORRIDORS: the terrain ALREADY owns rivers -- `river_springs`
## draws them, `river_path` walks each one downhill to the sea, and
## `terrain_height_carved` carves the channel. What was missing is the WATER:
## a volume the ocean law can sample and the current law can push. So this
## does not invent a river, it CONVERTS the hydrology the terrain already
## carved:
##
##   surface = the UNCARVED ground (the channel's rim, where water stands)
##   bed     = the CARVED ground (the channel floor the water sits in)
##
## One record per spec; `liquid` is the only difference from a lava run.
const RIVER_HALF_WIDTH_ANG: float = 0.0016   # ~32 m at the 20 km planet
const RIVER_DEPTH_MIN_M: float = 0.6
const RIVER_SINK_M: float = 0.45

static func river_corridor_defs(world_seed: PackedByteArray) -> Array:
	var r: float = float(ProjectSettings.get_setting("synmergia/planet_radius", 20000.0))
	var out: Array = []
	var idx: int = 0
	for spec in river_specs_cached(world_seed):
		var path: PackedVector3Array = spec.path
		if path.size() < 2:
			continue
		var surf := PackedFloat32Array()
		var bed := PackedFloat32Array()
		for d in path:
			var rim: float = maxf(_terrain_height_base(d, world_seed), 0.0)
			var floor_h: float = minf(terrain_height_carved(d, world_seed), rim)
			# The waterline sits JUST under the rim: drawn flush, a ribbon reads
			# as blue paint on the grass rather than water in a bed.
			surf.append(r + rim - RIVER_SINK_M)
			bed.append(r + minf(floor_h, rim - RIVER_DEPTH_MIN_M))
		out.append({
			"id": "river_%02d" % idx,
			"liquid": "water",
			"path": path,
			"bed": bed,
			"surface": surf,
			"half_width": RIVER_HALF_WIDTH_ANG,
			# THE PER-SEGMENT FALLS, straight off the spec the seam mask
			# reads. A renderer that draws a waterfall takes THESE numbers
			# (via the volume's corridor_drops) and never re-derives a drop
			# from heights -- a second derivation would put the drawn fall
			# at a different node than the seam and the swim law.
			"drops": spec.drops,
		})
		idx += 1
	return out


## THE WATERLINE A ROAD MUST CLEAR: the highest surface under a cartway at a
## direction. A river draws its own RIBBON at (base rim - RIVER_SINK_M) and the
## standing-water volume draws its sheet at `hydro_water_surface`; a deck judged
## against the volume sheet alone can sit under the river (measured 2026-12-05
## at the new crossing: deck 57.98, ribbon 60.53, i.e. 2.55 m submerged, while
## the volume law reported no water at all). So the cart clears whichever is
## higher, and both the deck law and the waterline floor read THIS.
static func road_waterline(d: Vector3, world_seed: PackedByteArray) -> float:
	var w: float = hydro_water_surface(d, world_seed)
	if river_channel(d, world_seed) > WATER_PAINT_GATE:
		var ribbon: float = maxf(_terrain_height_base(d, world_seed), 0.0) - RIVER_SINK_M
		w = maxf(w, ribbon)
	return w


static func road_defs(world_seed: PackedByteArray) -> Array:
	# THE HIGHWAY CROSSES THE RIVER, if the hydrography gives it one in reach:
	# a waypoint on the water the road would otherwise have skirted forever
	# (measured 2026-12-05: the highway never came within 806 m of a channel).
	var via: Array = []
	var crossing: Vector3 = river_crossing_dir(world_seed)
	if not crossing.is_zero_approx():
		via.append(crossing)
	return [
		{"id": "road_cobblestone", "kind": RoadKind.COBBLE,
			"from": village_harbor_dir(), "to": capitol_plaza_dir(), "via": via},
		{"id": "road_trail_dirt", "kind": RoadKind.TRAIL,
			"from": village_harbor_dir(), "to": mountain_trail_dir(world_seed)},
	]


# -- WORN TRAILS (top-10 win 3): tinted footpaths from the plaza to the ------
# gates and out into the hills. A cartway carves a ~200 m corridor and lays a
# 64 m deck; a WORN TRAIL is the opposite: a narrow ribbon of packed earth
# (3-4.5 m at the ragged outer lip, 1.3-2.4 m half-width) that boots have trodden. This law owns the bearings, the gate seats
# and the hill crest; the terrain shader paints each segment per fragment (no
# geometry, no collision change), so the path stays crisp at every distance and
# puts no collider or prop on edge.
const WORN_TRAIL_SEG_MAX: int = 16
const WORN_TRAIL_GATE_HALF_M: float = 0.95
const WORN_TRAIL_GATE_REACH: float = 0.0005       # 10 m (world_content gate rows)
const WORN_TRAIL_GATE_START_M: float = 2.0
const WORN_TRAIL_HILL_HALF_M: float = 1.30
const WORN_TRAIL_HILL_RING_ANG: float = 0.045     # ~900 m out at the canon radius
const WORN_TRAIL_HILL_SCAN_N: int = 24
const WORN_TRAIL_HILL_STEPS: int = 9
const WORN_TRAIL_HILL_MEANDER_M: float = 12.0


## A point `reach_ang` out from `center` on its tangent frame at `bearing`
## (0 = east, +90 deg = north) -- the same law `GlobeWorld._globe_angle_surface`
## places gates, guards and structures with, so a trail aimed at a bearing
## lands on the seat the structure stands on.
static func _tangent_reach(center: Vector3, bearing: float, reach_ang: float) -> Vector3:
	var up: Vector3 = center.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	return (up + east * (reach_ang * cos(bearing)) + north * (reach_ang * sin(bearing))).normalized()


## THE HILL BEARING: the highest crest on a ring ~900 m around the plaza,
## derived from the ground like `mountain_trail_dir` and never authored, so a
## seed that moves the hills moves the path with them.
static func worn_hill_dir(world_seed: PackedByteArray) -> Vector3:
	var up: Vector3 = SPAWN_CENTER.normalized()
	var best: Vector3 = up
	var best_h: float = -1e18
	for k in range(WORN_TRAIL_HILL_SCAN_N):
		var bearing: float = TAU * float(k) / float(WORN_TRAIL_HILL_SCAN_N)
		var cand: Vector3 = _tangent_reach(up, bearing, WORN_TRAIL_HILL_RING_ANG)
		var h: float = _terrain_height_base(cand, world_seed)
		if h > best_h:
			best_h = h
			best = cand
	return best


## THE WORN TRAIL TABLE: [{id, half_m, pts}] -- the plaza -> Moon Gate and
## plaza -> The Ascent footpaths (bearings +92 / -92 deg, the world_content
## gate rows), and one meandering path from the plaza rim out to the hill
## crest ring. Deterministic per seed; the shader table is `worn_trail_segments`.
static func worn_trail_defs(world_seed: PackedByteArray) -> Array:
	var up: Vector3 = SPAWN_CENTER.normalized()
	var r: float = float(ProjectSettings.get_setting("synmergia/planet_radius", 20000.0))
	var out: Array = []
	for gate in [["trail_moon_gate", 92.0], ["trail_ascent_gate", -92.0]]:
		var bearing: float = deg_to_rad(float(gate[1]))
		var pts := PackedVector3Array()
		# Start 2 m out from the spawn point (the hero's own feet stay clear),
		# bow the middle 0.6 m off the chord, end on the gate seat (10 m).
		for k in range(4):
			var t: float = float(k) / 3.0
			var rr: float = lerpf(WORN_TRAIL_GATE_START_M / r, WORN_TRAIL_GATE_REACH, t)
			var bow: float = sin(t * PI) * 0.6 / (rr * r)
			pts.append(_tangent_reach(up, bearing + bow, rr))
		out.append({"id": str(gate[0]), "half_m": WORN_TRAIL_GATE_HALF_M, "pts": pts})
	# The path into the hills: from the plaza rim (the flat paving's own
	# radius) out to the hill crest ring, with one slow S-meander.
	var hill: Vector3 = worn_hill_dir(world_seed)
	var east0: Vector3 = Vector3(0, 1, 0).cross(up).normalized()
	var north0: Vector3 = up.cross(east0).normalized()
	var hill_bearing: float = atan2(hill.dot(north0), hill.dot(east0))
	var rim_ang: float = plaza_flat_full_ang()
	var hp := PackedVector3Array()
	for k in range(WORN_TRAIL_HILL_STEPS + 1):
		var t: float = float(k) / float(WORN_TRAIL_HILL_STEPS)
		var rr: float = lerpf(rim_ang, WORN_TRAIL_HILL_RING_ANG, t)
		var lat_m: float = sin(t * TAU) * WORN_TRAIL_HILL_MEANDER_M * sin(t * PI)
		var lat_b: float = lat_m / maxf(rr * r, 1.0)
		hp.append(_tangent_reach(up, hill_bearing + lat_b, rr))
	out.append({"id": "trail_into_the_hills", "half_m": WORN_TRAIL_HILL_HALF_M, "pts": hp})
	return out


## THE SHADER TABLE: one row per segment ({a, b, half_m}), capped at
## WORN_TRAIL_SEG_MAX so the clipmap's uniform arrays stay fixed-size.
static func worn_trail_segments(world_seed: PackedByteArray) -> Array:
	var out: Array = []
	for trail in worn_trail_defs(world_seed):
		var pts: PackedVector3Array = trail["pts"]
		for i in range(pts.size() - 1):
			if out.size() >= WORN_TRAIL_SEG_MAX:
				return out
			if pts[i].angle_to(pts[i + 1]) < 1e-7:
				continue
			out.append({"a": pts[i], "b": pts[i + 1], "half_m": float(trail["half_m"])})
	return out


## THE PROBE SET BUILDER: expand a road path into the exact membership
## point set _road_probe scans (nodes + per-segment slerp thirds), with
## each point's bed/deck. Built ONCE at spec build; _road_probe then
## scans the flat set with no per-query midpoint derivation. The bed/deck
## mapping mirrors the inline law exactly (a third takes the MAX of its
## two endpoint beds/decks).
static func _build_road_probe_set(spec: RoadSpec, world_seed: PackedByteArray) -> void:
	var path: PackedVector3Array = spec.path
	var n: int = path.size()
	if n == 0:
		return
	var pts := PackedVector3Array()
	var bds := PackedFloat32Array()
	var dks := PackedFloat32Array()
	for i in range(n):
		pts.append(path[i])
		bds.append(spec.beds[i])
		dks.append(spec.bridges[i])
		if i + 1 < n:
			var p1: Vector3 = path[i + 1]
			var seg_len: float = path[i].angle_to(p1)
			if seg_len >= 1e-9:
				var axis: Vector3 = path[i].cross(p1).normalized()
				for si in range(1, 3):
					var mid: Vector3 = path[i].rotated(axis, seg_len * (float(si) / 3.0)).normalized()
					var mid_bed: float = maxf(spec.beds[i], spec.beds[i + 1])
					# THE WATERLINE FLOOR, at the membership point: a crossing
					# sits between two dry nodes as often as on one, and the
					# walk surface is read HERE.
					var mid_surf: float = road_waterline(mid, world_seed)
					if mid_surf > -1.0e8:
						mid_bed = maxf(mid_bed, mid_surf + ROAD_WADE_MARGIN)
					pts.append(mid)
					bds.append(mid_bed)
					dks.append(maxf(spec.bridges[i], spec.bridges[i + 1]))
	spec.probe_pts = pts
	spec.probe_bed = bds
	spec.probe_deck = dks
	# THE CHECKPOINT BOUND (exact): sample nodes every K steps, then take
	# the max over every probe point of its nearest-checkpoint distance,
	# padded by the WIDEST query radius (ROAD_CLEAR_ANG) so one bound
	# covers both radii. Any hit implies a checkpoint within bound_ang.
	var k: int = 6
	var ck := PackedVector3Array()
	var ci: int = 0
	while ci < n:
		ck.append(path[ci])
		ci += k
	if ck.is_empty():
		ck.append(path[0])
	var max_near: float = 0.0
	for p in pts:
		var best: float = 1e9
		for c in ck:
			best = minf(best, p.angle_to(c))
		max_near = maxf(max_near, best)
	spec.bound_pts = ck
	spec.bound_ang = max_near + ROAD_CLEAR_ANG


## EVERY road the world ships, built once per seed (the cache holds the
## table, so the deck, the corridor probe and the walk direction all read
## the same specs).
static func road_specs_cached(world_seed: PackedByteArray) -> Array:
	var key: String = world_seed.hex_encode()
	var cached = _road_spec_cache.get_value(key)
	if cached != null:
		return cached
	# T149: the cartway is built on the pre-shape land field (its corridor
	# fades the shape detail out: _road_shape_fade), so the authored road
	# path, beds, decks and the walk surface stay bit-identical to the
	# pre-shape law. The bypass never reads or writes the shared caches.
	_shape_bypass += 1
	var specs: Array = _road_build(world_seed)
	_shape_bypass -= 1
	_road_spec_cache.set_value(key, specs)
	return specs


## THE PRIMARY ROAD (the capitol highway). Kept as the single-spec door for
## callers that predate the road table; new code reads road_specs_cached().
static func road_spec_cached(world_seed: PackedByteArray) -> RoadSpec:
	var specs: Array = road_specs_cached(world_seed)
	return specs[0] if not specs.is_empty() else null


## THE ROAD PATH LAW: greedy aim-cone walk on the pre-road field,
## costed by water (bridges cost; sea is impossible for a cart), by
## slope (roads bend for passes), by a seeded meander (organic
## curves), and by turn economy (no zigzag). Two rotational
## smoothing passes follow, then the bed/deck law grades each node.
static func _road_build(world_seed: PackedByteArray) -> Array:
	var out: Array = []
	for def in road_defs(world_seed):
		out.append(_road_build_one(world_seed, def))
	return out


## One road from the table: the same greedy aim-cone walk, bed and bridge
## laws, parameterized by its endpoints, surface kind and optional `via`
## waypoints (one leg per waypoint, then the destination).
static func _road_build_one(world_seed: PackedByteArray, def: Dictionary) -> RoadSpec:
	var sea: float = sea_level(world_seed)
	var meadow_salt: int = _seed_salt(world_seed, "road_meadow")
	var village: Vector3 = def["from"]
	var capitol: Vector3 = def["to"]
	# THE LEGS: a def may carry `via` waypoints (the crossing bearing, in
	# the highway's case). Each leg walks to its target with the same
	# aim-cone law, and the target is appended EXACTLY -- a waypoint is a
	# node, not a near miss, or the bridge would be built next to the
	# river instead of on it.
	var targets: Array = []
	var via_dirs: Array = []
	for via in def.get("via", []):
		targets.append(via)
		via_dirs.append(via)
	targets.append(capitol)
	var path: PackedVector3Array = PackedVector3Array([village])
	var cur: Vector3 = village
	var prev_ang: float = 0.0
	for target in targets:
		for step in range(ROAD_MAX_STEPS):
			if cur.angle_to(target) < ROAD_STEP_ANG * 1.4:
				break
			# The aim cone: the leg target's bearing plus span/2 offsets.
			var aim_axis: Vector3 = cur.cross(target)
			if aim_axis.length() < 1e-9:
				aim_axis = Vector3(0, 1, 0)
			aim_axis = aim_axis.normalized()
			var prev_h: float = _terrain_height_base(cur, world_seed)
			var best_cost: float = 1e18
			var best_dir: Vector3 = Vector3.ZERO
			var best_ang: float = 0.0
			var mid: float = float(ROAD_TURN_SPAN - 1) / 2.0
			for jj in range(ROAD_TURN_SPAN):
				var ang: float = (float(jj) - mid) * ROAD_STEP_ANG * 0.45
				var cand: Vector3 = cur.rotated(aim_axis.rotated(cur, ang).normalized(), ROAD_STEP_ANG).normalized()
				var ch: float = _terrain_height_base(cand, world_seed)
				var cost: float = absf(ang - prev_ang) * 4.0
				cost += absf(ch - prev_h) * 1.5
				cost += river_channel(cand, world_seed) * 22.0
				var surf: float = hydro_water_surface(cand, world_seed)
				if surf - ch > 0.4:
					cost += 26.0
				if ch < sea - 0.5:
					cost += 4000.0  # a cart road never fords the sea (the ferry owns it)
				# THE BOOT RING: the road bends around the spawn plaza ring
			# (the plaza + apron laws outrank the cartway; traveling lands
			# right past it either way).
				if cand.angle_to(SPAWN_CENTER) < SPAWN_APRON_OUTER_ANG:
					cost += 220.0
				cost += _vnoise(cand, meadow_salt, 9.0) * 2.2
				if cost < best_cost:
					best_cost = cost
					best_dir = cand
					best_ang = ang
			if best_dir.is_zero_approx():
				break
			cur = best_dir
			prev_ang = best_ang
			path.append(cur)
	# THE WAYPOINT IS A NODE (see THE LEGS above): the leg ends on its
	# target, and the turn economy restarts there -- a waypoint is a
	# deliberate kink, not a meander to be smoothed away.
		cur = target
		prev_ang = 0.0
		path.append(target)
	# THE WAYPOINTS SURVIVE SMOOTHING: a rotational pass pulls every interior
	# node toward the chord of its neighbours, and the crossing is exactly the
	# node the chord pulls OFF the water it was aimed at (measured: 79 m off
	# the centre, i.e. a bridge over the dry shoulder). The waypoint is a
	# deliberate kink -- the same way the grade clamp protects a deck-pinned
	# node -- so each pass puts it back.
	var via_idx: Array = []
	for vd in via_dirs:
		via_idx.append(path.find(vd))

	# Rotational smoothing: two passes of geodesic midpoints (no zigzag).
	for _pass in range(2):
		var smooth_path: PackedVector3Array = PackedVector3Array([path[0]])
		for i in range(1, path.size() - 1):
			var m: Vector3 = (path[i - 1] + path[i + 1]).normalized()
			smooth_path.append(m.normalized())
		smooth_path.append(path[path.size() - 1])
		path = smooth_path
		# THE WAYPOINT GOES BACK (see above): never smoothed off its water.
		for vi in via_idx:
			if vi > 0 and vi < path.size() - 1:
				path[vi] = via_dirs[via_idx.find(vi)]

	# THE BED LAW: per-node walk surface graded under the continuity
	# bound (80 m step law: 16 m/step cap at the 0.2 m/m ramp grade).
	var spec := RoadSpec.new()
	spec.kind = int(def["kind"])
	spec.id = str(def["id"])
	spec.path = path
	var n: int = path.size()
	var beds := PackedFloat32Array()
	for i in range(n):
		var raw: float = terrain_height_carved(path[i], world_seed, "_noroad")
		beds.append(raw)
	for _pass in range(3):
		for i in range(1, n - 1):
			beds[i] = (beds[i - 1] + beds[i] * 2.0 + beds[i + 1]) / 4.0
	# THE CUT LAW first: the bed never trenches deeper than
	# ROAD_CUT_MAX under the natural terrain (the road bends for
	# passes instead of cutting canyons).
	# THE CAUSEWAY FLOOR: a wet node (came through a coastal dip) sits
	# dry above the waterline - the embankment law washes away the
	# flood of a greedy wander (should be rare: the sea cost bends the
	# path for the mountain pass instead).
	for i in range(n):
		var natural: float = terrain_height_carved(path[i], world_seed, "_noroad")
		beds[i] = maxf(beds[i], natural - ROAD_CUT_MAX)
		if natural < sea - 0.2:
			beds[i] = maxf(beds[i], sea + 0.4)
	# THE DECK LAW before the final grade: bridges stand above the
	# waterline; their approach ramps ride the graded bank heights.
	var bridges := PackedFloat32Array()
	var deck_pins := PackedFloat32Array()
	for i in range(n):
		var node_bed: float = beds[i]
		var channel_w: float = river_channel(path[i], world_seed)
		var surf: float = road_waterline(path[i], world_seed)
		# THE DEPTH-OVER-LAND GUARD: `hydro_water_surface` never returns a
		# plane under the ground (a buried plane is invisible water), so on a
		# dry gate it sinks to the GROUND ITSELF -- a zero-depth waterline.
		# Measured against the bed, that line reads as 0.5 m of water wherever
		# the cart cuts 0.5 m into dry ground, and a full deck gets pinned over
		# grass (17 cobblestone nodes on the shipped seed). Depth is a property
		# of the LAND, so the water term is measured against the road-free
		# ground -- the same `_noroad` field the river pathing law reads. Only
		# the candidate nodes pay for the extra sample.
		var depth_over_land: float = 0.0
		if surf > -1e8 and surf - node_bed > 0.15:
			depth_over_land = surf - terrain_height_carved(path[i], world_seed, "_noroad")
		# THE CHANNEL TERM IS A STEP AT THE PAINT GATE, not a ramp. The page
		# paints a river only above WATER_PAINT_GATE and suppresses it under any
		# deck, so a ramp pinned a "bridge" across the dry shoulder of the 360 m
		# carve: measured 2026-12-05, weight 0.72 at channel 0.35, ~240 m from
		# the river's centre, with no standing water under it. A deck exists
		# exactly where the water is, which is the same number on both sides.
		var bridge: float = 1.0 if channel_w > WATER_PAINT_GATE else 0.0
		bridge = maxf(bridge, smoothstep(0.15, 0.5, depth_over_land))
		if bridge > 0.0:
			var riverline: float = node_bed + Hydro.RIVER_BED_DEPTH
			if surf > -1e8:
				riverline = surf
			var deck: float = maxf(node_bed, riverline - 0.3 + ROAD_BRIDGE_DECK)
			node_bed = lerpf(node_bed, deck, bridge)
		beds[i] = node_bed
		deck_pins.append(bridge)
	# THE GRADE CLAMP (final): pull overshoots back onto the walk
	# bound. Deck-pinned nodes never get pulled DOWN below their deck
	# (the walk law pins the plank above the waterline) - the approach
	# banks do the yielding toward the deck there. Running the clamp
	# after the cut AND deck laws is the order the probe caught: the
	# earlier orders re-introduced the breaks they had ironed out.
	# THE WATERLINE FLOOR: a node over water never sits below that waterline.
	# It runs BEFORE the grade clamp, because the clamp may only RAISE a
	# node: run the other way round, the floor lifts a wet high side after the
	# clamp has already met the bound and re-opens the very gap it closed
	# (measured 2026-12-05: 15.00 m met, then 18.37 m after the floor).
	for i in range(n):
		var surf_i: float = road_waterline(path[i], world_seed)
		if surf_i > -1.0e8:
			beds[i] = maxf(beds[i], surf_i + ROAD_WADE_MARGIN)
	# THE GRADE CLAMP (final): pull overshoots back onto the walk bound. THE
	# BOUND IS MET BY FILL -- the lower side rises, nothing sinks. A node can be
	# at its waterline floor (wet) or pinned as a deck, and sinking it is undone
	# by the final floor anyway: the old pairwise "lower the high side" rule
	# oscillated against that floor (measured 2026-12-05 at the new crossing's
	# exit: 18.37 m, then 21.96 m, against a 15 m bound). Fill is always
	# available; a cut into water never is, so raising converges monotonically.
	for _pass in range(2 * n):
		var worst: float = 0.0
		for i in range(n - 1):
			var gap: float = beds[i + 1] - beds[i]
			if absf(gap) > 15.0:
				worst = maxf(worst, absf(gap))
				var fix: float = absf(gap) - 15.0
				if gap > 0.0:
					beds[i] += fix
				else:
					beds[i + 1] += fix
		if worst == 0.0:
			break
	spec.beds = beds
	spec.bridges = deck_pins
	spec.path = path
	_build_road_probe_set(spec, world_seed)
	return spec


## The corridor probe: (road weight, deck weight, walk surface, road kind)
## at a direction from a membership radius, over EVERY road in the table --
## the strongest corridor wins, so two cartways crossing read as one
## surface where they meet. Cached per quantized sector.
static func _road_probe4(d: Vector3, world_seed: PackedByteArray, ang_radius: float) -> Vector4:
	d = d.normalized()
	var cache = _road_state_cache if ang_radius == ROAD_ANG else _road_clear_cache
	var cached = cache.get_value(d, world_seed)
	if cached != null:
		return cached
	var w: float = 0.0
	var br: float = 0.0
	var bed: float = 0.0
	var kind: float = 0.0
	for spec in road_specs_cached(world_seed):
		# STAGE-5 ROAD BOUND (exact): when d is farther than the checkpoint
		# bound from EVERY checkpoint, no probe point can be within the query
		# radius -- skip this road's whole scan (mirrors RiverSpec.bound_ang).
		if not _road_spec_near(d, spec):
			continue
		# The precomputed probe set (nodes + slerp thirds), built ONCE -- no
		# per-query midpoint derivation. Order + weight law mirror the inline
		# probe exactly (node, its two thirds, next node, ...).
		var pts: PackedVector3Array = spec.probe_pts
		var np: int = pts.size()
		for i in range(np):
			var ang: float = d.angle_to(pts[i])
			if ang < ang_radius:
				var pw: float = 1.0 - ang / ang_radius
				if pw > w:
					w = pw
					br = spec.probe_deck[i]
					bed = spec.probe_bed[i]
					kind = float(spec.kind)
	var st: Vector4 = Vector4(clampf(w, 0.0, 1.0), clampf(br, 0.0, 1.0), bed, kind)
	cache.set_value(d, world_seed, st)
	return st


## The (weight, deck, surface) door the rest of the law reads.
static func _road_probe(d: Vector3, world_seed: PackedByteArray, ang_radius: float) -> Vector3:
	var v: Vector4 = _road_probe4(d, world_seed, ang_radius)
	return Vector3(v.x, v.y, v.z)


## THE ROAD KIND under a direction (RoadKind; TRAIL when off every road).
static func road_kind_at(d: Vector3, world_seed: PackedByteArray) -> int:
	var v: Vector4 = _road_probe4(d, world_seed, ROAD_ANG)
	return int(v.w) if v.x > 0.0 else RoadKind.TRAIL


## THE ROAD SURFACE PALETTE: the law's built-in material per kind (a
## RoadData record can re-tint through the provider later). `deck` lifts a
## bridge crossing toward its lighter, drier tone.
static func road_tint(kind: int, deck: float) -> Color:
	if kind == RoadKind.COBBLE:
		return Color(0.47, 0.45, 0.42).lerp(Color(0.58, 0.56, 0.52), deck)
	return Color(0.50, 0.38, 0.26).lerp(Color(0.58, 0.42, 0.30), deck)



## The road bound test (exact): true when d is within bound_ang of SOME
## checkpoint, so the probe scan must run. False means no probe point can
## be within any query radius.
static func _road_spec_near(d_n: Vector3, spec: RoadSpec) -> bool:
	var b: float = spec.bound_ang
	for c in spec.bound_pts:
		if d_n.angle_to(c) <= b:
			return true
	return false


## THE ROAD STATE at a direction: (corridor weight, deck weight, the
## walk surface - bed or deck height). Zero/zero/0 outside the road.
static func road_state_at(d: Vector3, world_seed: PackedByteArray) -> Vector3:
	var st: Vector3 = _road_probe(d, world_seed, ROAD_ANG)
	if st.x > 0.0:
		# THE ISLAND SHIELD (the W5 law): the volcanic tier outranks
		# the cartway -- the corridor weight fades across the seat's
		# ramp edge, so the island top reads EXACTLY sea+2+ISLAND_
		# PLATEAU under any seed. The same complement law the hydro
		# carve's shield uses; a road brushing the ring-band country
		# behind the seat never regrades the ferry plateau.
		st.x *= 1.0 - _island_shape(d)
	return st


## THE ROAD RIBBON TEST: is `d` on the DRAWN plank deck (the surface the
## renderer builds along the cartway)? The corridor weight fades linearly
## across ROAD_ANG, so the ribbon edge is one weight: a site is on the deck
## when it sits inside ROAD_RIBBON_HALF_ANG of a centreline. The scatter
## layer reads this -- nothing grows on the deck.
static func on_road_ribbon(d: Vector3, world_seed: PackedByteArray) -> bool:
	return road_state_at(d, world_seed).x > 1.0 - ROAD_RIBBON_HALF_ANG / ROAD_ANG


## THE SETTLEMENT TEST lives with the scatter law now, in METRES, because the
## paving is not the settlement: `TerrainProvider.in_settlement_reserve` holds
## the authored ring (villages_frames rows, widest 60 m) plus a margin. The
## whole-paving refusal this replaced (round 48's fix for 177 stones inside
## the 320 m flat) emptied the boot view for 320 m -- the round-59 frames.
## `plaza_flat_full_ang()` stays the one answer to "where is the paving?".


## THE ROAD HEIGHT: the carved law's corridor override (bed on land,
## deck over water). Called by terrain_height_carved.
static func road_height_override(d: Vector3, world_seed: PackedByteArray, h: float) -> float:
	var st: Vector3 = road_state_at(d, world_seed)
	if st.x <= 0.0:
		return h
	# THE SPAWN LAWS OUTRANK THE CARTWAY: the boot plaza is EXACTLY
	# SPAWN_HEIGHT and the apron holds its dry floor - the road never
	# regrades ground inside the apron ring (the path law bends
	# around it; this guard is the defensive belt).
	if d.angle_to(SPAWN_CENTER) < SPAWN_APRON_OUTER_ANG:
		# A REGRADE IS REFUSED; A DECK IS NOT A REGRADE (the moat precedent
		# below says the same thing). A bridge is a drawn surface the walker
		# reads, not a fill of the plaza floor, so a deck-pinned node keeps its
		# deck here. Measured 2026-12-05: the new river crossing lands 1.28 km
		# from spawn, and refusing the deck outright left the highway drawn
		# 12 m UNDER the river it crosses.
		if st.y > DECK_PIN and st.z > h:
			# ...and it still clears the waterline: returning the raw deck here
			# skipped the wade lift below, so an intermediate point between two
			# lifted probe points could sit 0.43 m under the ribbon.
			var wl: float = road_waterline(d, world_seed)
			return maxf(st.z, wl + ROAD_WADE_MARGIN) if wl > -1.0e8 else st.z
		return h
	# THE FERRY MOAT OUTRANKS THE CARTWAY (W5): the moat is the ferry's
	# crossing. A deck over it is a BRIDGE -- a drawn surface the walker
	# reads -- never a regraded floor. Filling the channel strands the boat,
	# so the carve keeps the floor here and the deck spans it.
	var ang_isl: float = d.angle_to(ISLAND_CENTER)
	if ang_isl > ISLAND_ANGULAR_REACH and ang_isl < ISLAND_MOAT_OUTER:
		return h
	var out_h: float = lerpf(h, st.z, st.x)
	# THE WADE LAW: the cartway surface is never under the waterline, ANYWHERE
	# in the corridor -- not just at the nodes. The bed is a blend between
	# probe points, so a road that ramps across a lakeshore dips below the
	# plane between two dry nodes and the sheet draws over it (the draw gate
	# only needs 0.35 m). The floor belongs here, where the surface is
	# produced, because a per-node floor cannot see the gap it leaves.
	var surf: float = road_waterline(d, world_seed)
	if surf > -1.0e8:
		out_h = maxf(out_h, surf + ROAD_WADE_MARGIN)
	return out_h


## THE ROAD RESPECT (the enemy law): 1 far from the road, 0 on it,
## smoothly across the respect belt - beasts spawn and hunt OUTSIDE
## the cartway (the spawn placement law and the aggro gate read it).
static func road_clearance_at(d: Vector3, world_seed: PackedByteArray) -> float:
	var w: float = _road_probe(d, world_seed, ROAD_CLEAR_ANG).x
	return clampf(1.0 - w * 2.0, 0.0, 1.0)


## THE ROAD WALK DIRECTION at a direction (for the auto-follow law):
## the tangent of the nearest corridor segment pointing toward the
## capitol. Zero vector off the road.
static func road_walk_dir(d: Vector3, world_seed: PackedByteArray) -> Vector3:
	d = d.normalized()
	var best: float = 0.0
	var walk: Vector3 = Vector3.ZERO
	for spec in road_specs_cached(world_seed):
		var n: int = spec.path.size()
		for i in range(n - 1):
			var p0: Vector3 = spec.path[i]
			var p1: Vector3 = spec.path[i + 1]
			var seg_len: float = p0.angle_to(p1)
			if seg_len < 1e-9:
				continue
			var axis: Vector3 = p0.cross(p1).normalized()
			for si in range(1, 3):
				var mid: Vector3 = p0.rotated(axis, seg_len * (float(si) / 3.0)).normalized()
				var ang: float = d.angle_to(mid)
				if ang < ROAD_ANG and 1.0 - ang / ROAD_ANG > best:
					best = 1.0 - ang / ROAD_ANG
					walk = axis.cross(mid).normalized()
	return walk



# -- THE GROUND SAMPLE (the fused-sample refactor, stage 1) -------------
#
# One value object holding every per-direction quantity the renderer, the
# walk law, and the biome law need. Built ONCE per quantized direction and
# memoized together (labs/prd-ground-sample.md). Stage 1 computes it by
# calling the existing sub-laws, so it is trivially bit-identical to the
# individual entry points; stage 2 rewires those entry points to read this
# struct, stage 3 collapses the per-field caches into _ground_cache.
#
# The `primary` flag marks a sector as "used as a ground sample" so
# _ground_cache can hold both fused samples (primary=true) and the bare
# raw samples stage 2 reads internally (primary=false) without a
# self-referential builder recursion.
class GroundSample:
	var dir: Vector3
	var height: float          # terrain_height (carved, default mode)
	var height_base: float     # _terrain_height_base
	var water_table: float     # water_table_raw
	var water_surface: float   # hydro_water_surface (-1e9 = no standing water)
	var temperature: float
	var moisture: float
	var biome_id: int
	var biome_weights: Dictionary
	var skin: Color            # skin_classes
	var crag: Vector4          # _crag_noise
	var river_channel: float
	var road_state: Vector3
	var road_kind: int = 0
	var sea: float
	var primary: bool = false


## Build the fused sample for a direction (no memo). All fields are read
## from the existing sub-laws, so the numbers are bit-identical to the
## public entry points.
static func _build_ground_sample(dir: Vector3, world_seed: PackedByteArray) -> GroundSample:
	var d: Vector3 = dir.normalized()
	var s := GroundSample.new()
	s.dir = d
	s.sea = sea_level(world_seed)
	s.height = terrain_height(d, world_seed)
	s.height_base = _terrain_height_base(d, world_seed)
	s.water_table = water_table_raw(d, world_seed)
	s.water_surface = hydro_water_surface(d, world_seed)
	s.temperature = climate_temperature(d, world_seed)
	s.moisture = climate_moisture(d, world_seed)
	s.biome_id = climate_biome_at(d, world_seed, s.height, s.water_surface)
	s.biome_weights = _biome_weights_from(s.biome_id, s.temperature, s.moisture, s.height, s.sea)
	s.skin = _skin_from(s.biome_weights)
	s.crag = _crag_noise(d, world_seed)
	s.river_channel = river_channel(d, world_seed)
	s.road_state = road_state_at(d, world_seed)
	s.road_kind = road_kind_at(d, world_seed)
	return s


## The fused ground sample at a direction, memoized together on the
## quantized sector. This is the ONE call a renderer needs per vertex.
static func ground_sample(dir: Vector3, world_seed: PackedByteArray) -> GroundSample:
	var d: Vector3 = dir.normalized()
	var cached = _ground_cache.get_value(d, world_seed)
	if cached is GroundSample and cached.primary:
		return cached
	var s: GroundSample = _build_ground_sample(d, world_seed)
	s.primary = true
	_ground_cache.set_value(d, world_seed, s)
	return s
