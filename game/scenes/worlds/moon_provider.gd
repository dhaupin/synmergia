## MoonProvider -- the pale stone's ground law (labs/prd-clipmap.md 10.3).
##
## The moon globe used to draw a bare SphereMesh; its declared crater pool
## (`data/oceans/ocean_lunar_crater.tres`, "The Builder's Pool") was never
## built. This provider derives a gentle regolith heightfield, carves the
## crater bowl the pool fills, and declares the water surface -- so the moon
## gets real terrain the clipmap draws and the crater becomes a real dish.
##
## Every read is a PURE function of (seed, dir). Tabs, no class_name.
extends "res://core/world/ground_provider.gd"

const SeedNoise = preload("res://core/world/seed_noise.gd")
const SeedChain = preload("res://core/frame/kv/seed_chain.gd")
const PropLayer = preload("res://core/world/prop_layer.gd")

const WORLD_ID: String = "moon"
const PLANET_RADIUS: float = 1200.0

## The crater sits at the moon's top pole, where a bounded spherical-cap
## waterline (the "Builder's Pool") is honest. GIGANTIC by design: a 380 m
## footprint radius on the 1.2 km stone is an inland sea. Plane waterline
## would be dishonest at this scale (a 380 m dish sags ~60 m below a flat
## plane), so the pool declares a RADIAL waterline (surface_radius) with a
## bounded cap (pool_dir + pool_angular_radius). The crater's GEOMETRY (the
## waterline sphere, the rock dish, the shore) is read from that declaration
## at construction -- the same declared-geography law the underworld's
## `_ocean_decl` uses -- so a data edit can never desync the drawn sea from
## the swimmable sea. CRATER_DECL_FALLBACK is the builder's own copy, used
## only when OceanService is unavailable (script mode / a bare provider).
const CRATER_DIR: Vector3 = Vector3(0, 1, 0)
const CRATER_RADIUS_M: float = 380.0    # footprint radius (angular 380/1200 rad)
const CRATER_RIM_LIP_M: float = 6.0     # the raised lip the water stays inside
## The Pool's own declaration (data/oceans/ocean_lunar_crater.tres): the ONE
## truth the swim law (OceanService) and this ground law share.
const OCEAN_VOLUME_ID: String = "ocean_lunar_crater"
const CRATER_DECL_FALLBACK := {
        "surface_radius": 1188.0,       # waterline sphere radius about the moon's center
        "floor_radius": 980.0,          # the rock dish the sea sits in
        "pool_angular_radius": 0.305,   # the shore half-width (rad)
}
## The landing site: just outside the crater rim, on the flat the return gate
## and the earthrise stand on. Derived so the visitor always lands level.
const LANDING_ANG_MARGIN: float = 0.075
const LANDING_AZIMUTH: float = 0.6

## Regolith relief (m) and octaves -- the pale stone is gentle.
const RELIEF_AMP: float = 2.4
const RELIEF_OCTAVES: int = 4
const SALT_TERRAIN: int = 41

## Moon biome ids (local namespace; NEVER renumber).
const BIOME_REGOLITH: int = 0
const BIOME_CRATER: int = 1
const BIOME_RIM: int = 2

var _seed: PackedByteArray
var _acc: int = 0
var _crater_ang: float = 0.0
var _landing_dir: Vector3 = Vector3(0, 1, 0)
## The crater's declared geometry, resolved from the OceanVolume at _init
## (or CRATER_DECL_FALLBACK when OceanService is unavailable): water depth
## below the reference radius, rock depth below it, and the shore half-width.
var _crater_water_m: float = 12.0
var _crater_floor_m: float = 220.0
var _pool_ang: float = 0.305
## The world's biome surface table (#192 follow-up), resolved from
## `data/world_content/world_content_moon.tres` through DataService, and the
## named refusal when it could not be. Density and ground paint are AUTHORED
## content: they left this file as two const tables.
var _content: WorldContentData = null
var _content_refusal: String = ""


func _init() -> void:
        _seed = SeedChain.derive_seed([], "worlds/moon/ground")
        _acc = SeedNoise.seed_accumulator(_seed)
        var decl: Dictionary = _read_crater_decl()
        _pool_ang = float(decl["pool_angular_radius"])
        _crater_water_m = PLANET_RADIUS - float(decl["surface_radius"])
        _crater_floor_m = PLANET_RADIUS - float(decl["floor_radius"])
        _crater_ang = CRATER_RADIUS_M / PLANET_RADIUS
        _landing_dir = _derive_landing_dir()
        _read_content()


## The crater's declared geometry, read from the shared OceanVolume (the swim
## truth). Returns CRATER_DECL_FALLBACK when OceanService is absent (script
## mode / a bare provider) -- so a data edit flows into the ground law, and
## the fallback keeps the numbers honest with no service.
func _read_crater_decl() -> Dictionary:
        var ml := Engine.get_main_loop()
        if ml == null or not (ml is SceneTree):
                return CRATER_DECL_FALLBACK
        var root: Node = (ml as SceneTree).root
        if root == null:
                return CRATER_DECL_FALLBACK
        var ocean = root.get_node_or_null("OceanService")
        if ocean == null or not ocean.has_method("get_volume"):
                return CRATER_DECL_FALLBACK
        if ocean.has_method("ensure_loaded"):
                ocean.ensure_loaded()
        var v = ocean.get_volume(OCEAN_VOLUME_ID)
        if v == null:
                return CRATER_DECL_FALLBACK
        return {
                "surface_radius": float(v.surface_radius),
                "floor_radius": float(v.floor_radius),
                "pool_angular_radius": float(v.pool_angular_radius),
        }


## -- ground law --------------------------------------------------------

func ground_height(dir: Vector3) -> float:
        var d: Vector3 = dir.normalized()
        var base: float = SeedNoise.smooth_field(d, _acc, SALT_TERRAIN, RELIEF_OCTAVES) * RELIEF_AMP
        var a: float = d.angle_to(CRATER_DIR)
        var h: float = base
        if a < _crater_ang:
                # The bowl: a parabola to the floor, with a raised rim lip the
                # water stays inside (the lip is why an inland sea neither
                # spills nor dries).
                var t: float = a / _crater_ang
                h = -_crater_floor_m * (1.0 - t * t)
                if t > 0.85:
                        h += CRATER_RIM_LIP_M * (t - 0.85) / 0.15
        elif a < _crater_ang * 1.8:
                # The ejecta apron: blend the rim back to the regolith.
                var t2: float = (a - _crater_ang) / (_crater_ang * 0.8)
                h = base + CRATER_RIM_LIP_M * (1.0 - t2)
        # Flatten a small apron at the landing so the gate stands level.
        var land_ang: float = d.angle_to(_landing_dir)
        if land_ang < 0.05:
                h = base
        elif land_ang < 0.09:
                var f: float = (land_ang - 0.05) / 0.04
                h = lerpf(base, h, f)
        return h


func walk_height(dir: Vector3) -> float:
        return ground_height(dir)


func surface_sample(dir: Vector3) -> Dictionary:
        var d: Vector3 = dir.normalized()
        var bid: int = biome_id(d)
        var base: Color = biome_color(bid)
        var shade: float = 1.0 + 0.08 * clampf(ground_height(d) / RELIEF_AMP, -1.0, 1.0)
        var col := Color(base.r * shade, base.g * shade, base.b * shade)
        return {"height": ground_height(d), "splat": col, "aux": Vector2(0.0, 1.0)}


func spawn_dir() -> Vector3:
        return _landing_dir


## The crater's declared water surface (m above the reference radius); -1e9
## outside the dish. The pool is a bounded spherical cap: a body inside the
## shore direction reads the water height (the clipmap's standing-water sheet
## rides this), and the `ocean_lunar_crater` volume is the swim truth.
func water_surface(dir: Vector3) -> float:
        var d: Vector3 = dir.normalized()
        if d.angle_to(CRATER_DIR) < _pool_ang:
                return -_crater_water_m
        return -1.0e9


func sea_level() -> float:
        return -1.0e9


## -- biome law ---------------------------------------------------------

func biome_id(dir: Vector3) -> int:
        var d: Vector3 = dir.normalized()
        var a: float = d.angle_to(CRATER_DIR)
        if a < _crater_ang:
                return BIOME_CRATER
        if a < _crater_ang * 1.4:
                return BIOME_RIM
        return BIOME_REGOLITH


## -- props -------------------------------------------------------------

func tree_density(_bid: int) -> float:
        return 0.0


## The BiomeBand place id for a direction on the moon (T126): the band's own
## biome row in world_content_moon.tres names the band record (regolith /
## crater / rim -> biome_moon_<name>), so the arrival ledger and the surface
## table read the same law. Empty when the row cannot be resolved.
func band_id(dir: Vector3) -> String:
        var bid := biome_id(dir)
        var nm := ""
        if _content != null:
                nm = str(_content.biome_row(bid).get("name", "")).strip_edges()
        if nm == "":
                match bid:
                        BIOME_CRATER:
                                nm = "crater"
                        BIOME_RIM:
                                nm = "rim"
                        _:
                                nm = "regolith"
        return "biome_moon_" + nm


func detail_density(bid: int) -> float:
        if _content == null:
                return 0.0
        return float(_content.biome_row(bid).get("detail_km2", 0.0))


func detail_kind(bid: int, _rng: RandomNumberGenerator) -> int:
        match bid:
                BIOME_REGOLITH:
                        return PropLayer.KIND_ORE
                BIOME_RIM:
                        return PropLayer.KIND_ORE
        return -1   # the crater interior is bare regolith (a clean workshop)


## -- moon rock + boulder dressing (T077-SYN-R7BHC, top-10 win 10) -------
## The crater rim, five secondary crater rims and the regolith carry rock and
## boulder specs through the SAME per-face law the main world uses: PropLayer
## buckets provider.rock_specs(face) / boulder_specs(face) into chunks and
## draws them as the batched lumpy rock meshes (rocks + climbable boulders).
## Every list is a pure function of its index (golden-angle spiral + hash),
## bucketed by the icosahedral face that contains the site. No harvest sites.
const RIM_ROCK_COUNT: int = 40
const RIM_BOULDER_COUNT: int = 22
const SECONDARY_CRATERS: int = 5
const SECONDARY_RIM_ROCKS: int = 9
const REGOLITH_ROCK_COUNT: int = 84
const REGOLITH_BOULDER_COUNT: int = 12
var _rock_faces: Dictionary = {}
var _boulder_faces: Dictionary = {}
var _specs_built: bool = false
var _secondary_cache: Array = []


static func _drift(i: int, salt: float) -> float:
        return fposmod(sin(float(i) * 12.9898 + salt * 78.233) * 43758.5453, 1.0)


## A unit tangent at `dir` on azimuth `az`: the axis a rim ring rotates about.
static func _tangent_unit(dir: Vector3, az: float) -> Vector3:
        var hint: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
        var e: Vector3 = dir.cross(hint).normalized()
        var n: Vector3 = e.cross(dir).normalized()
        return (e * cos(az) + n * sin(az)).normalized()


## The secondary crater seats (dir + angular radius): off the pole, off the
## pool interior, off the landing flat. Cached; pure.
func _secondary_craters() -> Array:
        if not _secondary_cache.is_empty():
                return _secondary_cache
        var out: Array = []
        for i in range(SECONDARY_CRATERS):
                var az: float = TAU * (float(i) + 0.31) / float(SECONDARY_CRATERS) + 0.4
                var ang: float = 0.62 + 0.34 * _drift(i, 3.0)
                var dir: Vector3 = CRATER_DIR.rotated(_tangent_unit(CRATER_DIR, az), ang).normalized()
                if dir.angle_to(_landing_dir) < 0.20:
                        dir = dir.rotated(_tangent_unit(dir, 1.3), 0.16).normalized()
                out.append({"dir": dir, "ang": 0.040 + 0.030 * _drift(i, 7.0)})
        _secondary_cache = out
        return out


## Build the per-face rock and boulder buckets once (lazy, deterministic).
func _ensure_specs() -> void:
        if _specs_built:
                return
        _specs_built = true
        var rocks: Array = []
        var boulders: Array = []
        # 1. The crater rim lip ring: rocks and climbable boulders just outside
        #    the waterline, on the raised ejecta crest (dry, above the pool cap).
        for i in range(RIM_ROCK_COUNT):
                var az: float = TAU * (float(i) + 0.5 * _drift(i, 11.0)) / float(RIM_ROCK_COUNT)
                var ang: float = _crater_ang * (1.02 + 0.11 * _drift(i, 13.0))
                var d: Vector3 = CRATER_DIR.rotated(_tangent_unit(CRATER_DIR, az), ang).normalized()
                rocks.append({"dir": d, "scale": 1.5 + 1.9 * _drift(i, 17.0), "yaw": TAU * _drift(i, 19.0)})
        for i2 in range(RIM_BOULDER_COUNT):
                var az2: float = TAU * (float(i2) + 0.37 + 0.4 * _drift(i2, 23.0)) / float(RIM_BOULDER_COUNT)
                var ang2: float = _crater_ang * (1.04 + 0.10 * _drift(i2, 29.0))
                var d2: Vector3 = CRATER_DIR.rotated(_tangent_unit(CRATER_DIR, az2), ang2).normalized()
                boulders.append({"dir": d2, "radius": 2.6 + 2.9 * _drift(i2, 31.0), "yaw": TAU * _drift(i2, 37.0)})
        # 2. Secondary craters: a ring of rim rocks and boulders around each bowl.
        var secs: Array = _secondary_craters()
        for c in range(secs.size()):
                var sdir: Vector3 = secs[c]["dir"]
                var sang: float = float(secs[c]["ang"])
                for j in range(SECONDARY_RIM_ROCKS):
                        var saz: float = TAU * (float(j) + 0.5 * _drift(c * 31 + j, 41.0)) / float(SECONDARY_RIM_ROCKS)
                        var sd: Vector3 = sdir.rotated(_tangent_unit(sdir, saz), sang * (0.94 + 0.20 * _drift(c * 17 + j, 43.0))).normalized()
                        rocks.append({"dir": sd, "scale": 0.9 + 1.5 * _drift(c * 23 + j, 47.0), "yaw": TAU * _drift(c * 29 + j, 53.0)})
                for j2 in range(3):
                        var baz: float = TAU * (float(j2) + 0.25) / 3.0 + 0.5 * float(c)
                        var bd: Vector3 = sdir.rotated(_tangent_unit(sdir, baz), sang * (0.92 + 0.14 * _drift(c * 13 + j2, 59.0))).normalized()
                        boulders.append({"dir": bd, "radius": 1.6 + 1.6 * _drift(c * 19 + j2, 61.0), "yaw": TAU * _drift(c * 23 + j2, 67.0)})
        # 3. Regolith scatter: a golden-angle spiral, kept off the crater
        #    interior (the pool and bare bowl) and off the landing flat.
        var ga: float = PI * (3.0 - sqrt(5.0))
        var placed_r: int = 0
        var i3: int = 0
        while placed_r < REGOLITH_ROCK_COUNT and i3 < REGOLITH_ROCK_COUNT * 5:
                i3 += 1
                var y: float = 1.0 - 2.0 * (float(i3) + 0.5 * _drift(i3, 71.0)) / float(REGOLITH_ROCK_COUNT * 5)
                y = clampf(y, -0.98, 0.98)
                var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
                var th: float = ga * float(i3) + 0.5 * _drift(i3, 73.0)
                var d3: Vector3 = Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
                if d3.angle_to(CRATER_DIR) < _crater_ang * 1.28:
                        continue
                if d3.angle_to(_landing_dir) < 0.11:
                        continue
                rocks.append({"dir": d3, "scale": 0.8 + 1.3 * _drift(i3, 79.0), "yaw": TAU * _drift(i3, 83.0)})
                placed_r += 1
        # 4. Lone regolith boulders: real climbable stones across the pale stone.
        var placed_b: int = 0
        var i4: int = 0
        while placed_b < REGOLITH_BOULDER_COUNT and i4 < REGOLITH_BOULDER_COUNT * 8:
                i4 += 1
                var y2: float = 1.0 - 2.0 * (float(i4) + 0.5 * _drift(i4 + 97, 89.0)) / float(REGOLITH_BOULDER_COUNT * 8)
                y2 = clampf(y2, -0.95, 0.95)
                var rad2: float = sqrt(maxf(1.0 - y2 * y2, 0.0))
                var th2: float = ga * float(i4 + 211) + 0.5 * _drift(i4 + 211, 97.0)
                var d4: Vector3 = Vector3(cos(th2) * rad2, y2, sin(th2) * rad2).normalized()
                if d4.angle_to(CRATER_DIR) < _crater_ang * 1.6:
                        continue
                if d4.angle_to(_landing_dir) < 0.26:
                        continue
                boulders.append({"dir": d4, "radius": 2.2 + 2.2 * _drift(i4 + 211, 101.0), "yaw": TAU * _drift(i4 + 211, 103.0)})
                placed_b += 1
        # 5. Bucket by owning face (the PropLayer per-face law).
        var TG = load("res://scenes/worlds/terrain_gen.gd")
        var PC = load("res://core/frame/geometry/prop_chunk.gd")
        for r in rocks:
                var face: int = int(PC.face_containing(r["dir"]))
                if not _rock_faces.has(face):
                        _rock_faces[face] = []
                var rs = TG.RockSpec.new()
                rs.dir = r["dir"]
                rs.scale = float(r["scale"])
                rs.yaw = float(r["yaw"])
                (_rock_faces[face] as Array).append(rs)
        for b in boulders:
                var face2: int = int(PC.face_containing(b["dir"]))
                if not _boulder_faces.has(face2):
                        _boulder_faces[face2] = []
                var bs = TG.BoulderSpec.new()
                bs.dir = b["dir"]
                bs.radius = float(b["radius"])
                bs.yaw = float(b["yaw"])
                (_boulder_faces[face2] as Array).append(bs)


func rock_specs(face: int) -> Array:
        _ensure_specs()
        return _rock_faces.get(face, [])


func boulder_specs(face: int) -> Array:
        _ensure_specs()
        return _boulder_faces.get(face, [])


func seed_bytes() -> PackedByteArray:
        return _seed


## -- the biome surface table (the record, not a literal) ---------------

## Resolve the record once, at construction, and REFUSE by name when it is
## missing or does not cover a biome this law can emit. The refusal is logged
## here rather than per vertex: `detail_density` is called from the derive
## path, so a warning there would flood a log at walking pace.
func _read_content() -> void:
        var ds: Node = _data_service()
        var record: WorldContentData = null
        if ds != null and ds.has_method("get_world_content"):
                record = ds.get_world_content(WORLD_ID)
        if record == null:
                _content_refusal = WorldContentData.missing_refusal(WORLD_ID)
        else:
                var missing: Array = []
                for bid in _biome_ids():
                        if record.biome_row(bid).is_empty():
                                missing.append(str(bid))
                if missing.is_empty():
                        _content = record
                else:
                        _content_refusal = "world_biome '%s': no row for biome(s) %s (author them in %s)" % [WORLD_ID, ", ".join(missing), WorldContentData.record_path(WORLD_ID)]
        if _content_refusal != "":
                push_error(_content_refusal)


## The DataService autoload, or null in a bare script (no autoloads).
func _data_service() -> Node:
        var ml := Engine.get_main_loop()
        if ml == null or not (ml is SceneTree):
                return null
        var root_node: Node = (ml as SceneTree).root
        if root_node == null:
                return null
        return root_node.get_node_or_null("DataService")


## Every biome id this ground law can return. The record must cover all of
## them: a biome that falls through to a code literal is the defect the
## record exists to end.
func _biome_ids() -> Array:
        return [BIOME_REGOLITH, BIOME_CRATER, BIOME_RIM]


## The named refusal from construction, or "" when the record covered the law.
func content_refusal() -> String:
        return _content_refusal


## The albedo the clipmap paints under a biome, read from the record. A biome
## with no row paints MISSING-TEXTURE MAGENTA rather than a plausible grey:
## the refusal above is the words, this is the scream, and neither is silent.
func biome_color(bid: int) -> Color:
        if _content == null:
                return Color.MAGENTA
        var row: Dictionary = _content.biome_row(bid)
        if row.is_empty():
                return Color.MAGENTA
        return row["ground_color"]


## -- crater / landing geometry (public reads for the globe) ------------

func crater_dir() -> Vector3:
        return CRATER_DIR


func crater_angular_radius() -> float:
        return _crater_ang


## The Pool's shore half-width (rad): the angle from crater_dir where the
## bowl rises through the declared waterline. The `ocean_lunar_crater`
## volume's pool_angular_radius mirrors this, so the drawn sea and the
## swimmable sea share ONE shore (the one-shore law).
func crater_pool_ang() -> float:
        return _pool_ang


func landing_dir() -> Vector3:
        return _landing_dir


## The crater's waterline RADIUS (m from the moon's center): the reference
## radius minus the declared surface depth. The `ocean_lunar_crater` volume
## declares the same number as its surface_radius (a bounded radial pool).
func crater_water_radius() -> float:
        return PLANET_RADIUS - _crater_water_m


## The crater's water surface, in world_root-local planet coords along the
## crater direction (kept for callers that want the plane height at the pole).
func crater_water_y() -> float:
        return PLANET_RADIUS - _crater_water_m


func _derive_landing_dir() -> Vector3:
        # A direction at (crater rim + margin) from the pole, at a derived
        # azimuth -- level ground just outside the dish.
        var ang: float = _crater_ang + LANDING_ANG_MARGIN
        var east: Vector3 = Vector3(1, 0, 0)
        var north: Vector3 = Vector3(0, 0, 1)
        var tangent: Vector3 = (east * cos(LANDING_AZIMUTH) + north * sin(LANDING_AZIMUTH)).normalized()
        return (CRATER_DIR * cos(ang) + tangent * sin(ang)).normalized()
