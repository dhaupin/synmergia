## TerrainProvider -- the main world's `GroundProvider` (labs/prd-clipmap.md
## section 10). A thin adapter over `TerrainGen`'s public statics, so the
## clipmap and the prop layer read the main world through the SAME interface
## the underworld and the moon will implement. No new ground law lives here:
## every method delegates to `TerrainGen`, and the seed is captured at
## construction so the interface stays pure in `dir`.
extends "res://core/world/ground_provider.gd"

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const Faces = preload("res://core/frame/math/icosahedral_faces.gd")
## The prop belt's own authored seats (the structure clearance reads them, so
## the law cannot drift from where a prop really stands).
const VillageProps = preload("res://entities/village_props.gd")

## The canon planet radius (rock walk-over caps scale by it).
const PLANET_RADIUS: float = 20000.0

## The world's authored density table (#192 follow-up, slice 4). The four
## `const` Dictionaries that used to sit here -- TREE_DENSITY_KM2,
## DETAIL_DENSITY_KM2, STONE_DENSITY_KM2, GRASS_DENSITY_KM2 -- were authored
## world content wearing a constant's clothes (this file's own comment called
## the tree ladder "the one art knob, deliberately data"). They are rows of
## `data/world_content/world_content_main.tres` now, resolved through
## `DataService`, and this provider is the door onto them.
##
## A density is a fact about a PLACE (how loud a band of stone is on this
## world), so it belongs to the world's record -- and it moved there VERBATIM,
## which is why the readings below are unchanged to the last blade.
var _content: WorldContentData = null
var _content_refusal: String = ""
## One warning per (biome, field): a refused read happens per prop chunk, and
## a hundred copies of the same line is not more evidence than one.
var _refused: Dictionary = {}

var _seed: PackedByteArray
var _sea: float

## THE ZONE LAW's book: biome id -> the one zone that admits it, the number of
## claims made, and the named refusal when the catalog cannot answer.
var _zone_owner: Dictionary = {}
var _zone_claims: int = 0
var _zone_law_refusal: String = ""
var _zone_law_loaded: bool = false
## One warning per biome (a chunk load asks this per drawn site).
var _zone_refused: Dictionary = {}


func _init() -> void:
	_seed = TerrainGen.world_seed_bytes()
	_sea = TerrainGen.sea_level(_seed)
	_resolve_content()


## Where this world's record is expected, and the named refusal when it is not
## there. Lazy as well as eager: a provider built before DataService has
## scanned `data/world_content/` tries again on the first density read.
func _resolve_content() -> void:
	if _content != null:
		return
	var ds: Node = _data_service()
	var record: WorldContentData = null
	if ds != null and ds.has_method("get_world_content"):
		record = ds.get_world_content("main")
	if record == null:
		_content_refusal = WorldContentData.missing_refusal("main")
		return
	# A record that covers SOME bands would half-work: the bands it omitted
	# would read as zero trees on a forest. The conjured providers refuse a
	# record with a hole, and so does this one -- by id, at construction.
	var missing: Array = []
	for bid in _biome_ids():
		if record.biome_row(bid).is_empty():
			missing.append(str(bid))
	if not missing.is_empty():
		_content_refusal = "world_content 'main': no row for biome(s) %s (author them in %s)" % [", ".join(missing), WorldContentData.record_path("main")]
		return
	_content = record
	_content_refusal = ""
	_refused.clear()
	_publish_ground_palette()


## Hand the authored palette to the terrain law. The rows that carry the
## densities carry the albedo too, so one record owns both and the law keeps
## only the per-direction wobble. Called from `_resolve_content`, i.e. before the
## first sample that could read a colour.
func _publish_ground_palette() -> void:
	var by_code: Dictionary = {}
	if _content != null:
		for row in _content.biome_plan():
			by_code[int(row["biome_id"])] = row["ground_color"]
	TerrainGen.set_ground_palette(by_code)


## The albedo this world paints a biome with, through the same door the moon and
## the underworld providers expose (`biome_color(bid)`): the authored row's
## colour, else the law's built-in. No direction, so no wobble -- the wobble is
## `TerrainGen.biome_color`'s job.
func biome_color(bid: int) -> Color:
	return TerrainGen.biome_base_color(bid)


## The palette as published to the law (biome code -> Color), so a gate prints
## what the renderer actually blends toward.
func ground_palette() -> Dictionary:
	if _content == null:
		_resolve_content()
	return TerrainGen.ground_palette()


## The scene-tree door onto DataService. The autoload identifier is not
## resolvable when this script is compiled by a `--script` test run, which is
## why the conjured providers read the node too.
func _data_service() -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	var root_node: Node = (ml as SceneTree).root
	if root_node == null:
		return null
	return root_node.get_node_or_null("DataService")


## The bands the ground law can emit: every stable BiomeId, never renumbered.
func _biome_ids() -> Array:
	var out: Array = []
	for bid in range(TerrainGen.BiomeId.LAST + 1):
		out.append(bid)
	return out


## The reason no record resolved, or "" when one did. A test (and the scene)
## can ask instead of reading the warning log.
func content_refusal() -> String:
	return _content_refusal


## The record itself, for a caller that wants to read a row rather than a
## density. Null until `_resolve_content` succeeds.
func world_content() -> WorldContentData:
	return _content


func ground_height(dir: Vector3) -> float:
	return TerrainGen.terrain_height(dir, _seed)


func walk_height(dir: Vector3) -> float:
	var face: int = Faces.face_for_direction(dir)
	return TerrainGen.terrain_height(dir, _seed) + TerrainGen.rock_top_height(dir, _seed, face, PLANET_RADIUS)


func biome_id(dir: Vector3) -> int:
	return TerrainGen.climate_biome_id(dir, _seed)


func species_at(dir: Vector3) -> int:
	return TerrainGen.tree_species_at(dir, _seed)


func sea_level() -> float:
	return _sea


## THE COVE SHELF DETAIL ANCHOR (see GroundProvider.detail_anchors): the
## main world's authored harbor shelf is drawn at 6 m cells by the clipmap.
func detail_anchors() -> Array:
	return TerrainGen.detail_anchors()


func water_surface(dir: Vector3) -> float:
	return TerrainGen.hydro_water_surface(dir, _seed)


## The standing-water tint (the retired streamer's climate law): depth band, then a
## frozen sheet near the snowline, then the marsh murk in a swamp basin.
func water_tint(dir: Vector3, depth: float) -> Color:
	var wcol: Color = Color(0.72, 0.82, 0.86).lerp(Color(0.42, 0.62, 0.68), clampf(depth / 2.0, 0.0, 1.0))
	if depth > 2.0:
		wcol = wcol.lerp(Color(0.30, 0.44, 0.55), clampf((depth - 2.0) / 4.0, 0.0, 1.0))
	if TerrainGen.climate_temperature(dir, _seed) < TerrainGen.SNOWLINE_T:
		wcol = wcol.lerp(Color(0.86, 0.90, 0.94), 0.8)
	elif TerrainGen.swamp_site_arc_m(dir) <= TerrainGen.SWAMP_SITE_RADIUS_M:
		# ROUND 31: the Drowned Causeway pond is dark bog water, not pale
		# snow-melt shallows (the pond bed resolves as LAKE, so the SWAMP
		# murk branch below never fired there).
		wcol = wcol.lerp(Color(0.12, 0.16, 0.09), 0.90)
	elif TerrainGen.climate_biome_id(dir, _seed) == TerrainGen.BiomeId.SWAMP:
		wcol = wcol.lerp(Color(0.42, 0.46, 0.30), 0.7)
	return wcol


## How murky/organic a standing water body is: 0 = clear or frozen alpine water,
## 1 = dark bog. The shader uses this to scale shallow darkening and mud/weed
## tint, so clear lakes stay blue-green while marsh water stays dark bog.
func water_murk(dir: Vector3) -> float:
	if TerrainGen.climate_temperature(dir, _seed) < TerrainGen.SNOWLINE_T + 0.06:
		return 0.0
	if TerrainGen.swamp_site_arc_m(dir) <= TerrainGen.SWAMP_SITE_RADIUS_M:
		return 1.0
	var bid: int = TerrainGen.climate_biome_id(dir, _seed)
	if bid == TerrainGen.BiomeId.SWAMP:
		return 0.85
	if bid == TerrainGen.BiomeId.LAKE or bid == TerrainGen.BiomeId.RIVER:
		var moist: float = TerrainGen.climate_moisture(dir, _seed)
		var warm: float = smoothstep(0.35, 0.78, TerrainGen.climate_temperature(dir, _seed))
		return clampf(0.16 + 0.28 * moist + 0.12 * warm, 0.08, 0.52)
	return 0.22


## The main world's authored cartway (the retired streamer's road spec, now a provider
## read so the renderer draws the deck). Cached in TerrainGen.
func road_spec():
	return TerrainGen.road_spec_cached(_seed)


## EVERY cartway the world ships (the road table: the capitol highway and
## the mountain trail). The renderer draws one ribbon per road, each in its
## own surface colour.
func road_specs() -> Array:
	return TerrainGen.road_specs_cached(_seed)


## The fused draw sample (one call per clipmap vertex): the ground_sample
## memo + the splat skin, exactly what the clipmap used to inline. Carries
## the six-layer skin weights ("splat" + "splat2") and the biome tint
## ("tint") the terrain shader reads (labs/prd-terrain-aaa.md 3.1/3.3).
func surface_sample(dir: Vector3) -> Dictionary:
	var gs = TerrainGen.ground_sample(dir, _seed)
	var skin: Dictionary = TerrainGen.splat_skin_from(gs, _seed, gs.height, 0.2)
	return {"height": gs.height, "splat": skin["splat"], "aux": skin["aux"],
		"splat2": skin.get("splat2", Vector2.ZERO), "tint": skin.get("tint", Color(1, 1, 1, 0))}


## T143: the grass site read. One ground sample + the terrain's OWN splat
## skin (the same weights the terrain shader paints), plus the wetness and
## the gap to sea level / the standing-water surface. `steep` is the local
## slope (rise over run) the lattice measured; it feeds the splat's own
## slope-rock factor, so cliffs refuse grass exactly where the paint is rock.
## The grass carpet reads species, colour and the splat gate from this one
## dictionary -- never from a second map.
func grass_ground(dir: Vector3, steep: float = 0.0) -> Dictionary:
	var gs = TerrainGen.ground_sample(dir, _seed)
	var skin: Dictionary = TerrainGen.splat_skin_from(gs, _seed, gs.height, clampf(steep, 0.0, 1.0))
	var splat: Color = skin["splat"]
	var splat2: Vector2 = skin.get("splat2", Vector2.ZERO)
	var aux: Vector2 = skin["aux"]
	var tint: Color = skin.get("tint", Color(1, 1, 1, 0))
	var water_gap: float = 99.0
	if gs.water_surface > -1.0e8:
		water_gap = gs.height - gs.water_surface
	return {"grass": splat.r, "dirt": splat.g, "rock": splat.b, "sand": splat.a,
		"litter": splat2.x, "scree": splat2.y, "snow": aux.x,
		"wet": tint.a, "tr": tint.r, "tg": tint.g, "tb": tint.b,
		"sea_gap": gs.height - gs.sea, "water_gap": water_gap,
		"moisture": gs.moisture, "height": gs.height, "steep": steep}


func spawn_dir() -> Vector3:
	return TerrainGen.SPAWN_CENTER


func rock_specs(face: int) -> Array:
	return TerrainGen.rock_specs(_seed, face)


func boulder_specs(face: int) -> Array:
	return TerrainGen.boulder_specs(_seed, face)


## The rock FIELD (the density layer): one chunk's rocks, keyed by the prop
## chunk the caller is deriving. The walk law reads the same list from
## TerrainGen, so a rock the player sees is a rock the walker rides.
func rock_field_specs(chunk_key: int) -> Array:
	return TerrainGen.rock_field_specs(_seed, chunk_key)


func tree_density(bid: int) -> float:
	return _density(bid, "tree_km2")


func detail_density(bid: int) -> float:
	return _density(bid, "detail_km2")


func grass_density(bid: int) -> float:
	return _density(bid, "grass_km2")


func stone_density(bid: int) -> float:
	return _density(bid, "stone_km2")


## One density, through the record. A refused read is 0 density AND a warning
## that names what is missing -- never a plausible number: the whole point of
## moving these tables was that a band nobody filled in used to look like a band
## that grows nothing.
func _density(bid: int, key: String) -> float:
	if _content == null:
		_resolve_content()
	var read: Dictionary = density_read(_content, bid, key)
	var why: String = str(read["refusal"])
	if why != "":
		var mark: String = "%d/%s" % [bid, key]
		if not _refused.has(mark):
			_refused[mark] = true
			push_warning("TerrainProvider: " + why)
	return float(read["value"])


## The pure read, so a test can drive the refusal without a scene: a world
## record, a biome id and a density key in, {"value": float, "refusal": String}
## out. `refusal` is "" only when the row carries the field; an ABSENT density
## is -1.0 in `biome_plan`, and -1.0 is refused as a value, so "this world grows
## no trees" (0.0, authored) can never pass for "nobody filled this in".
static func density_read(record: WorldContentData, bid: int, key: String) -> Dictionary:
	if record == null:
		return {"value": 0.0, "refusal": WorldContentData.missing_refusal("main")}
	var row: Dictionary = record.biome_row(bid)
	if row.is_empty():
		return {"value": 0.0, "refusal": record.biome_refusal(bid)}
	var v: float = float(row.get(key, -1.0))
	if v < 0.0:
		return {"value": 0.0, "refusal": "world_content '%s': biome %d ('%s') authors no %s (author it in %s)" % [record.id, bid, str(row.get("name", "")), key, WorldContentData.record_path(record.id)]}
	return {"value": v, "refusal": ""}


func seed_bytes() -> PackedByteArray:
	return _seed


## THE ZONE LAW (round 93): the land-harvest zone for a prop site.
##
## This used to be a nine-biome `match` in THIS file. The nine names were the
## homeland cluster the retired streamer hardcoded to `zone_starter_plains`, and
## the two bands it did not name -- the badlands and the alpine -- answered "",
## so their ore was DRAWN and never registered with HarvestService: the gather
## door a player walks up to was missing on that ground. Round 42 measured six
## of thirty-six land sites unowned.
##
## A biome is a fact about a PLACE, so the claim moved into the place: the zone
## record's own `biome_ids` (`ZoneData.admits_biome`). This door reads the
## catalog and answers with the ONE zone that admits the biome. A biome no zone
## admits is still paint only -- but it says so once, by name, instead of
## falling through a `match` that never had a branch for it.
func zone_for_dir(dir: Vector3) -> String:
	_resolve_zone_law()
	var bid: int = TerrainGen.climate_biome_id(dir, _seed)
	var owner: String = str(_zone_owner.get(bid, ""))
	if owner != "":
		return owner
	# One warning per biome, not per site: a chunk load reads this per blade.
	if not _zone_refused.has(bid):
		_zone_refused[bid] = true
		push_warning("TerrainProvider: no zone admits biome %d ('%s'), so a harvest site there is paint only (author ZoneData.biome_ids)" % [bid, biome_name(bid)])
	return ""


## The zone law's own reading: which zone owns each biome, how many claims were
## made, and the named refusal when the catalog cannot answer. A gate reads this
## instead of re-deriving the table.
func zone_law() -> Dictionary:
	_resolve_zone_law()
	return {"owner": _zone_owner.duplicate(), "claims": _zone_claims,
		"refusal": _zone_law_refusal, "loaded": _zone_law_loaded}


## Build the biome -> zone table once, from the catalog. SORTED by zone id so a
## duplicate claim is refused in a stable order (a Dictionary's insertion order
## is not a law), and the FIRST zone alphabetically keeps the biome while the
## second is named.
func _resolve_zone_law() -> void:
	if _zone_law_loaded:
		return
	var ds: Node = _data_service()
	if ds == null or not ds.has_method("get_all_zones"):
		_zone_law_refusal = "DataService is not mounted, so no zone owns a biome yet"
		return
	_zone_law_loaded = true
	var zones: Array = ds.get_all_zones()
	zones.sort_custom(func(a, b): return str(a.id) < str(b.id))
	for record in zones:
		if record == null or not ("biome_ids" in record):
			continue
		for raw in record.biome_ids:
			var bid: int = int(raw)
			var previous: String = str(_zone_owner.get(bid, ""))
			if previous != "":
				if previous != str(record.id):
					_zone_law_refusal = "biome %d is claimed by both '%s' and '%s' (one zone per biome)" % [bid, previous, str(record.id)]
					push_warning("TerrainProvider: " + _zone_law_refusal)
				continue
			_zone_owner[bid] = str(record.id)
			_zone_claims += 1
	if _zone_owner.is_empty():
		_zone_law_refusal = "no zone record admits a biome: every land harvest site is paint only (author ZoneData.biome_ids)"


## A biome's authored name, for a refusal a reader can act on.
func biome_name(bid: int) -> String:
	var record: WorldContentData = world_content()
	if record == null:
		return ""
	return str(record.biome_row(bid).get("name", ""))


## The Sundered Sea's authored beds (the retired streamer's DEEP_BEDS): chart
## coordinates -> a world direction, owned by the world's own face. Kept
## here so the prop layer grows the gardens; the renderer no longer owns
## them.
const DEEP_BED_CHART: Array = [
	[0.40, -0.07, 1], [0.45, 0.00, 1], [0.50, 0.07, 1],
	[0.58, -0.04, 2], [0.64, 0.00, 2], [0.70, 0.04, 2],
]


func deep_beds() -> Array:
	var chart = load("res://core/services/strait_chart.gd")
	if chart == null:
		return []
	var out: Array = []
	for i in range(DEEP_BED_CHART.size()):
		var bed: Array = DEEP_BED_CHART[i]
		var d: Vector3 = chart.dir_from_chart(float(bed[0]), float(bed[1]))
		out.append({"dir": d, "kind": int(bed[2]), "bed": i})
	return out


## The authored ground the scatter layer must keep off. The cartway's deck is a
## drawn plank surface: nothing stands on it (a tree through the deck was the
## visible half of "layers colliding"). The law lives in TerrainGen, which owns
## the road; this is only the provider door onto it.
##
## The boot plaza is the other authored surface, but it refuses only what would
## OBSTRUCT the settlement: a tree through the village hall, a boulder in the
## plaza, stones and flowers on the ring's own ground. Its ground is painted
## grass, so the carpet and the blade field stay -- and so does the scenery
## past the ring (see SETTLEMENT_RESERVE_M).
const SETTLEMENT_BLOCKERS: Array = ["tree", "rock", "boulder", "stone", "detail"]
## THE SETTLEMENT RESERVE (round 61): the PROPS, not the paving.
##
## This used to be `TerrainGen.in_settlement` -- the whole fully-flat paving
## (`plaza_flat_full_ang`, 320 m at the shipped radius). The paving is a
## MESH-RESOLUTION law (the boot must sit on ground the clipmap can draw), not
## the settlement's footprint, and the authored rows reach only 60 m
## (data/balance/village_frames.tres). So every tree, rock, boulder, stone,
## tuft and flower was refused for 320 m around spawn: measured 2026-12-11 on
## the boot seat, 14 trees + 1 rock + 645 stones inside the 500 m seat, NEAREST
## tree 323.7 m, and 0 of either family inside the paving -- the bare green
## disc the round-59 frames showed. The reserve is the widest authored row
## (60 m) plus its footprint and a margin, in METRES so the law means the same
## thing at every planet scale, capped by the paving it sits in.
const SETTLEMENT_RESERVE_M: float = 75.0
## Families the snow buries. A pine on a white slope is right (a snowy forest is
## still a forest); a green blade or a fern through the snow is the two layers
## disagreeing about the same ground.
const SNOW_BURIED: Array = ["grass", "detail"]


## THE STRUCTURE CLEARANCE (round 97): the authored prop belt stands OUTSIDE
## the settlement reserve -- the ankh is 240 m out, the moon gate 320 m -- so the
## reserve cannot keep their ground clear. Measured: a scatter stone landed
## 3.4 m from VillageMoonGate, inside the space a player needs to stand at it
## and inside the gate's own arch. Every authored structure keeps the same
## 6 m of clear ground here, in METRES (the reserve's own convention), so a
## bench-scale planet gets the same clearance a 20 km one does.
##
## The seats are NOT re-authored here: `VillageProps.structure_seats()` returns
## the directions its own builders walk, so a moved beat moves its clearance.
const STRUCTURE_CLEAR_M: float = 6.0
var _structure_seats: Array = []


## Every authored structure's own direction (built once).
func structure_seats() -> Array:
	if _structure_seats.is_empty():
		_structure_seats = VillageProps.structure_seats(PLANET_RADIUS)
	return _structure_seats


## Is `dir` inside an authored structure's clearance (the ground a player needs
## to stand at it)? `STRUCTURE_CLEAR_M` is an arc in metres, converted here the
## same way `in_settlement_reserve` converts its own.
func in_structure_clearance(dir: Vector3) -> bool:
	var unit: Vector3 = dir.normalized()
	for seat in structure_seats():
		if unit.angle_to(seat) * PLANET_RADIUS <= STRUCTURE_CLEAR_M:
			return true
	return false


func scatter_refusal(dir: Vector3, family: String) -> String:
	if TerrainGen.on_road_ribbon(dir, _seed):
		return "road"
	if SETTLEMENT_BLOCKERS.has(family) and in_settlement_reserve(dir):
		return "spawn"
	if SETTLEMENT_BLOCKERS.has(family) and in_structure_clearance(dir):
		return "structure"
	if SNOW_BURIED.has(family) and snow_cover(dir) >= TerrainGen.SNOW_COVER_MAX:
		return "snow"
	var unit_d: Vector3 = dir.normalized()
	# ROUND 31: no boulders or field rocks in the Drowned Causeway basin; the
	# landmark's own footing stones and reed belt dress it (the stray blue
	# boulder sat in the pond).
	if TerrainGen.swamp_site_arc_m(unit_d) <= TerrainGen.SWAMP_SITE_RADIUS_M \
			and (family == "boulder" or family == "rock" or family == "stone"):
		return "marsh"
	# ROUND 31: no scatter on the steep hillsides whose coarse far rings
	# interpolate below the exact seat height -- those were the floating
	# specks above the Emberreach hills. Bare eroded slope reads correctly.
	if family == "detail" or family == "rock" or family == "grass" or family == "tree" \
			or family == "boulder" or family == "stone":
		var bid: int = TerrainGen.climate_biome_id(unit_d, _seed)
		if bid == TerrainGen.BiomeId.BADLANDS or bid == TerrainGen.BiomeId.ALPINE:
			var slope: float = TerrainGen.terrain_slope(unit_d, _seed)
			var limit: float = 0.20 if family == "grass" else 0.07
			if slope > limit:
				return "steep"
		# The pale ridge behind Emberreach Arch sits well above the seat and
		# its scatter reads as floating on the coarse mesh: keep scatter on
		# the gentler shelf around the Arch only.
		if bid == TerrainGen.BiomeId.BADLANDS \
				and unit_d.angle_to(TerrainGen.BADLANDS_ARCH_SITE_DIR) * 20000.0 < 260.0 \
				and TerrainGen.terrain_height(unit_d, _seed) > 93.0:
			return "high_ridge"
	return ""


## Is `dir` inside the settlement's reserve (the authored ring's own ground)?
## The angle is the metre reserve converted at the reference radius, capped by
## the world's paving: a reserve wider than the flat disc it must stand on
## would refuse cover on ground the settlement never reaches.
func in_settlement_reserve(dir: Vector3) -> bool:
	var ang: float = minf(SETTLEMENT_RESERVE_M / PLANET_RADIUS, TerrainGen.plaza_flat_full_ang())
	return dir.normalized().angle_to(TerrainGen.SPAWN_CENTER) < ang


## The painted snow cover (the ground's own law, so a blade and the paint under
## it cannot disagree).
func snow_cover(dir: Vector3) -> float:
	return TerrainGen.snow_cover_at(dir, _seed)
