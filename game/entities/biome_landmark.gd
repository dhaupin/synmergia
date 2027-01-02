## BiomeLandmark -- round 15's procedural biome landmark models.
##
## Five authored structures, one per biome kind, that stand at the landmark
## rows the world atlas names (`data/landmarks/landmark_biome_*.tres`):
##
##   badlands_arch   layered red sandstone arch, hoodoo spires, fallen slab
##   jungle_shrine   stepped vine-wrapped stone shrine with a glowing brazier
##   taiga_stela     rune-carved standing stone, frosted cap, leaning ring
##   savanna_totem   painted carved totem pole with horns and a sun disc
##   tundra_cairn    stacked pale cairn, lichen stones, leaning traveller mark
##
## RefCounted builder, no autoload, no class_name -- the monolith dialect
## (entities/capitol_monolith.gd, entities/pans_monolith.gd). Every part is
## an auto-named MeshInstance3D primitive with a StandardMaterial3D from the
## kind's authored palette; no external textures. The piece label passed to
## the helpers is documentation only: no reader looks a landmark part up by
## name, so the leaves stay auto-named and `DressMerge` folds them per material
## (the landmark root and the PropBody keep their names). Pivot law: origin at
## the base, +Y is the radial up at `dir`, 1 unit = 1 m. Deterministic from
## `seed_i`.
##
## The placement door (`place_landmarks`) is separable from the world scene:
## it takes the landmark rows, keeps `world_id == "main"` rows whose id names a
## KNOWN kind -- either `landmark_biome_<kind>` or one of the named world
## landmarks below -- and builds one structure at each row's own dir. Named
## structures whose landmark shares a site with an existing settlement
## (Haven, the capitol strand) carry an authored tangent offset. Unknown kinds,
## bands and other worlds are skipped quietly.
##
## Round 19 adds the seven placed main-world landmarks that are not biome
## kinds: Haven Shore, Gloamwood Meadow, Gull Island, the High Tarn, the
## Sundered Strait, Novo Concord and Nexus Central.
##
## Round 20 closes the two seats that have no single point. `landmark_home_ring`
## is a band: its `anchor_points` (saddle, pass, high shoulder) each carry a
## `home_ring` structure at that point, keyed `<landmark>__<anchor>`. The
## `landmark_deep_root` world-level entry carries `deep_root`; the underworld
## globe builds it at the world's own `landmark_anchor_dir` (Root Camp).
extends RefCounted

const PropCollider = preload("res://entities/prop_collider.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")

const PREFIX: String = "landmark_biome_"

## The kinds this builder owns, in atlas order. The slug is the landmark id
## with `PREFIX` stripped; an unknown slug is refused, never guessed.
const KINDS: Array[String] = [
	"badlands_arch",
	"jungle_shrine",
	"taiga_stela",
	"savanna_totem",
	"tundra_cairn",
	"swamp_causeway",
]

## The seven placed main-world landmarks outside the biome set. Each kind id is
## exactly the landmark's slug, mapped from its full record id below.
const NAMED_KINDS: Array[String] = [
	"haven_shore",
	"gloamwood_meadow",
	"gull_island",
	"high_tarn",
	"sundered_strait",
	"novo_concord",
	"nexus_central",
	"home_ring",
	"deep_root",
]
const NAMED_KIND_BY_ID: Dictionary = {
	"landmark_haven_shore": "haven_shore",
	"landmark_gloamwood_meadow": "gloamwood_meadow",
	"landmark_gull_island": "gull_island",
	"landmark_high_tarn": "high_tarn",
	"landmark_sundered_strait": "sundered_strait",
	"landmark_novo_concord": "novo_concord",
	"landmark_nexus_central": "nexus_central",
	"landmark_home_ring": "home_ring",
	"landmark_deep_root": "deep_root",
}
## Authored tangent offsets (metres: x = tangent east, z = tangent forward of
## `surface_basis`) for named landmarks whose record dir is already occupied by
## an existing authored build: the Haven plaza, the capitol monolith strand.
const SEAT_OFFSETS: Dictionary = {
	"haven_shore": Vector3(10.0, 0.0, 18.0),
	"novo_concord": Vector3(-29.4, 0.0, 17.0),
	"nexus_central": Vector3(31.2, 0.0, 18.0),
	"deep_root": Vector3(12.0, 0.0, 6.0),
}

## One warning per unknown kind (a world boot asks once per atlas row).
static var _warned: Dictionary = {}

# -- palettes ----------------------------------------------------------------
# Badlands: one procedural weathered sandstone shader for every arch stone
# part (round 32), with earth/pale apron shell materials and the shadow.
const STONE_SHADER: Shader = preload("res://data/shaders/badlands_stone.gdshader")
static var _BAD_STONE: ShaderMaterial = _make_stone_shader()
static var _BAD_BASE: StandardMaterial3D = _make_shell_mat(Color(0.66, 0.44, 0.28))
static var _BAD_EDGE: StandardMaterial3D = _make_shell_mat(Color(0.43, 0.24, 0.17))
static var _SHADOW: ShaderMaterial = _make_shadow()

# Jungle shrine: moss-grey stone, deep moss, dark basalt, gilt trim, ember glow.
static var _JUN_STONE: StandardMaterial3D = _make_mat(Color(0.45, 0.48, 0.40))
static var _JUN_MOSS: StandardMaterial3D = _make_mat(Color(0.18, 0.42, 0.16))
static var _JUN_DARK: StandardMaterial3D = _make_mat(Color(0.22, 0.25, 0.22))
static var _JUN_GOLD: StandardMaterial3D = _make_mat(Color(0.78, 0.62, 0.25))
static var _JUN_VINE: StandardMaterial3D = _make_mat(Color(0.12, 0.34, 0.14))
static var _JUN_GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.68, 0.32), Color(1.0, 0.55, 0.18), 1.1)

# Taiga stela: cold slate, frost, moss, dark base, teal rune glow.
static var _TAI_STONE: StandardMaterial3D = _make_mat(Color(0.50, 0.54, 0.58))
static var _TAI_FROST: StandardMaterial3D = _make_mat(Color(0.82, 0.90, 0.95))
static var _TAI_MOSS: StandardMaterial3D = _make_mat(Color(0.20, 0.36, 0.28))
static var _TAI_DARK: StandardMaterial3D = _make_mat(Color(0.30, 0.33, 0.38))
static var _TAI_RUNE: StandardMaterial3D = _make_glow(Color(0.45, 0.95, 0.85), Color(0.25, 0.85, 0.75), 1.0)

# Savanna totem: warm wood, dark wood, ochre, red and teal paint, gold sun.
static var _SAV_WOOD: StandardMaterial3D = _make_mat(Color(0.45, 0.28, 0.16))
static var _SAV_WOOD_DARK: StandardMaterial3D = _make_mat(Color(0.28, 0.17, 0.10))
static var _SAV_OCHRE: StandardMaterial3D = _make_mat(Color(0.85, 0.58, 0.20))
static var _SAV_RED: StandardMaterial3D = _make_mat(Color(0.72, 0.24, 0.16))
static var _SAV_TEAL: StandardMaterial3D = _make_mat(Color(0.20, 0.55, 0.52))
static var _SAV_GOLD: StandardMaterial3D = _make_mat(Color(0.90, 0.75, 0.30))
static var _SAV_SUN: StandardMaterial3D = _make_glow(Color(0.98, 0.82, 0.40), Color(1.0, 0.72, 0.24), 1.2)

# Tundra cairn: pale stone, frost-pale, shadow stone, gold lichen, wood, ember.
static var _TUN_STONE: StandardMaterial3D = _make_mat(Color(0.62, 0.64, 0.66))
static var _TUN_PALE: StandardMaterial3D = _make_mat(Color(0.80, 0.82, 0.84))
static var _TUN_DARK: StandardMaterial3D = _make_mat(Color(0.42, 0.45, 0.48))
static var _TUN_LICHEN: StandardMaterial3D = _make_mat(Color(0.78, 0.72, 0.36))
static var _TUN_WOOD: StandardMaterial3D = _make_mat(Color(0.36, 0.26, 0.18))
static var _TUN_GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.76, 0.38), Color(1.0, 0.62, 0.22), 1.0)

# Swamp causeway: wet timber, dark timber, marsh reed, mossy stone, amber lantern.
static var _SWA_TIMBER: StandardMaterial3D = _make_mat(Color(0.34, 0.26, 0.18))
static var _SWA_TIMBER_DARK: StandardMaterial3D = _make_mat(Color(0.22, 0.17, 0.12))
static var _SWA_REED: StandardMaterial3D = _make_mat(Color(0.42, 0.50, 0.24))
static var _SWA_STONE: StandardMaterial3D = _make_mat(Color(0.42, 0.45, 0.40))
static var _SWA_BANK: StandardMaterial3D = _make_shell_mat(Color(0.30, 0.28, 0.21))
static var _SWA_GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.72, 0.40), Color(1.0, 0.58, 0.22), 1.0)

# Haven Shore landing: warm limestone, wet dark stone, timber, bronze, ember.
static var _HVN_STONE: StandardMaterial3D = _make_mat(Color(0.62, 0.58, 0.50))
static var _HVN_DARK: StandardMaterial3D = _make_mat(Color(0.34, 0.35, 0.34))
static var _HVN_WOOD: StandardMaterial3D = _make_mat(Color(0.40, 0.28, 0.17))
static var _HVN_BRONZE: StandardMaterial3D = _make_mat(Color(0.76, 0.58, 0.26))
static var _HVN_GLOW: StandardMaterial3D = _make_glow(Color(0.98, 0.74, 0.36), Color(1.0, 0.58, 0.22), 1.0)

# Gloamwood Meadow: moss-grey stone, dark stone, timber, moss, thistle, pale glow.
static var _GLO_STONE: StandardMaterial3D = _make_mat(Color(0.48, 0.50, 0.44))
static var _GLO_DARK: StandardMaterial3D = _make_mat(Color(0.28, 0.31, 0.27))
static var _GLO_WOOD: StandardMaterial3D = _make_mat(Color(0.36, 0.26, 0.17))
static var _GLO_MOSS: StandardMaterial3D = _make_mat(Color(0.20, 0.38, 0.20))
static var _GLO_THISTLE: StandardMaterial3D = _make_mat(Color(0.55, 0.34, 0.68))
static var _GLO_GLOW: StandardMaterial3D = _make_glow(Color(0.72, 0.92, 0.95), Color(0.42, 0.80, 0.86), 0.9)

# Gull Island: black basalt, survey stone, pale salt stone, timber, Concord teal.
static var _GUL_BASALT: StandardMaterial3D = _make_mat(Color(0.18, 0.19, 0.22))
static var _GUL_STONE: StandardMaterial3D = _make_mat(Color(0.55, 0.57, 0.58))
static var _GUL_PALE: StandardMaterial3D = _make_mat(Color(0.82, 0.84, 0.82))
static var _GUL_WOOD: StandardMaterial3D = _make_mat(Color(0.33, 0.26, 0.19))
static var _GUL_BRONZE: StandardMaterial3D = _make_mat(Color(0.72, 0.58, 0.30))
static var _GUL_GLOW: StandardMaterial3D = _make_glow(Color(0.45, 0.86, 0.95), Color(0.22, 0.72, 0.86), 1.0)

# High Tarn: black highland rock, ash grey, snow, meltwater, ember.
static var _TARN_BLACK: StandardMaterial3D = _make_mat(Color(0.16, 0.17, 0.20))
static var _TARN_ASH: StandardMaterial3D = _make_mat(Color(0.38, 0.38, 0.40))
static var _TARN_SNOW: StandardMaterial3D = _make_mat(Color(0.86, 0.91, 0.96))
static var _TARN_WATER: StandardMaterial3D = _make_mat(Color(0.28, 0.55, 0.68))
static var _TARN_GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.45, 0.16), Color(1.0, 0.36, 0.10), 1.1)

# Sundered Strait: basalt, wet timber, dark timber, salt-pale, channel teal, amber.
static var _STR_BASALT: StandardMaterial3D = _make_mat(Color(0.18, 0.20, 0.23))
static var _STR_TIMBER: StandardMaterial3D = _make_mat(Color(0.33, 0.25, 0.17))
static var _STR_TIMBER_DARK: StandardMaterial3D = _make_mat(Color(0.21, 0.16, 0.11))
static var _STR_PALE: StandardMaterial3D = _make_mat(Color(0.76, 0.76, 0.70))
static var _STR_TEAL: StandardMaterial3D = _make_mat(Color(0.22, 0.65, 0.62))
static var _STR_GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.72, 0.35), Color(1.0, 0.58, 0.22), 1.0)

# Novo Concord waterfront: city stone, deep stone, bronze, Concord blue, glow, timber.
static var _CON_STONE: StandardMaterial3D = _make_mat(Color(0.62, 0.58, 0.50))
static var _CON_DARK: StandardMaterial3D = _make_mat(Color(0.32, 0.31, 0.30))
static var _CON_BRONZE: StandardMaterial3D = _make_mat(Color(0.76, 0.60, 0.28))
static var _CON_BANNER: StandardMaterial3D = _make_mat(Color(0.22, 0.36, 0.62))
static var _CON_GLOW: StandardMaterial3D = _make_glow(Color(0.35, 0.82, 0.95), Color(0.20, 0.68, 0.88), 1.0)
static var _CON_WOOD: StandardMaterial3D = _make_mat(Color(0.36, 0.26, 0.18))

# Nexus Central gate: machine metal, dark steel, copper, pale concrete, teal, amber.
static var _NEX_METAL: StandardMaterial3D = _make_mat(Color(0.30, 0.32, 0.35))
static var _NEX_DARK: StandardMaterial3D = _make_mat(Color(0.16, 0.18, 0.21))
static var _NEX_COPPER: StandardMaterial3D = _make_mat(Color(0.62, 0.42, 0.24))
static var _NEX_PALE: StandardMaterial3D = _make_mat(Color(0.58, 0.57, 0.52))
static var _NEX_GLOW: StandardMaterial3D = _make_glow(Color(0.35, 0.88, 0.95), Color(0.18, 0.72, 0.86), 1.0)
static var _NEX_AMBER: StandardMaterial3D = _make_glow(Color(0.95, 0.68, 0.28), Color(1.0, 0.52, 0.16), 1.0)

# Home Ring anchor: highland slate, pale crest stone, heather, ember light.
static var _RING_SLATE: StandardMaterial3D = _make_mat(Color(0.24, 0.26, 0.30))
static var _RING_CREST: StandardMaterial3D = _make_mat(Color(0.62, 0.64, 0.66))
static var _RING_HEATHER: StandardMaterial3D = _make_mat(Color(0.42, 0.30, 0.42))
static var _RING_GLOW: StandardMaterial3D = _make_glow(Color(0.96, 0.62, 0.28), Color(1.0, 0.48, 0.16), 1.0)

# Deep Root anchor: root bark, dark bark, shell basalt, strata glow.
static var _ROOT_BARK: StandardMaterial3D = _make_mat(Color(0.34, 0.25, 0.18))
static var _ROOT_BARK_DARK: StandardMaterial3D = _make_mat(Color(0.20, 0.14, 0.10))
static var _ROOT_STONE: StandardMaterial3D = _make_mat(Color(0.20, 0.19, 0.24))
static var _ROOT_GLOW: StandardMaterial3D = _make_glow(Color(0.45, 0.86, 0.62), Color(0.22, 0.76, 0.48), 1.1)


## The kind slug a landmark id names, or "" when the id is not a biome
## landmark or names a kind this builder does not own.
static func kind_for_landmark(id: String) -> String:
	var base_id: String = id
	var cut: int = base_id.find("__")
	if cut >= 0:
		base_id = base_id.substr(0, cut)
	if NAMED_KIND_BY_ID.has(base_id):
		return str(NAMED_KIND_BY_ID[base_id])
	if not base_id.begins_with(PREFIX):
		return ""
	var slug: String = base_id.substr(PREFIX.length())
	if not KINDS.has(slug):
		return ""
	return slug


## The authored tangent offset for a named landmark, zero for kinds that stand
## directly on their record dir.
static func seat_offset_for_kind(kind: String) -> Vector3:
	return SEAT_OFFSETS.get(kind, Vector3.ZERO)


## The palette of one kind (its distinct authored materials), [] for unknown.
static func palette(kind: String) -> Array:
	match kind:
		"badlands_arch":
			return [_BAD_STONE, _BAD_BASE, _BAD_EDGE, _SHADOW]
		"jungle_shrine":
			return [_JUN_STONE, _JUN_MOSS, _JUN_DARK, _JUN_GOLD, _JUN_VINE, _JUN_GLOW]
		"taiga_stela":
			return [_TAI_STONE, _TAI_FROST, _TAI_MOSS, _TAI_DARK, _TAI_RUNE]
		"savanna_totem":
			return [_SAV_WOOD, _SAV_WOOD_DARK, _SAV_OCHRE, _SAV_RED, _SAV_TEAL, _SAV_GOLD, _SAV_SUN]
		"tundra_cairn":
			return [_TUN_STONE, _TUN_PALE, _TUN_DARK, _TUN_LICHEN, _TUN_WOOD, _TUN_GLOW]
		"swamp_causeway":
			return [_SWA_TIMBER, _SWA_TIMBER_DARK, _SWA_REED, _SWA_STONE, _SWA_BANK, _SHADOW, _SWA_GLOW]
		"haven_shore":
			return [_HVN_STONE, _HVN_DARK, _HVN_WOOD, _HVN_BRONZE, _HVN_GLOW]
		"gloamwood_meadow":
			return [_GLO_STONE, _GLO_DARK, _GLO_WOOD, _GLO_MOSS, _GLO_THISTLE, _GLO_GLOW]
		"gull_island":
			return [_GUL_BASALT, _GUL_STONE, _GUL_PALE, _GUL_WOOD, _GUL_BRONZE, _GUL_GLOW]
		"high_tarn":
			return [_TARN_BLACK, _TARN_ASH, _TARN_SNOW, _TARN_WATER, _TARN_GLOW]
		"sundered_strait":
			return [_STR_BASALT, _STR_TIMBER, _STR_TIMBER_DARK, _STR_PALE, _STR_TEAL, _STR_GLOW]
		"novo_concord":
			return [_CON_STONE, _CON_DARK, _CON_BRONZE, _CON_BANNER, _CON_GLOW, _CON_WOOD]
		"nexus_central":
			return [_NEX_METAL, _NEX_DARK, _NEX_COPPER, _NEX_PALE, _NEX_GLOW, _NEX_AMBER]
		"home_ring":
			return [_RING_SLATE, _RING_CREST, _RING_HEATHER, _RING_GLOW]
		"deep_root":
			return [_ROOT_BARK, _ROOT_BARK_DARK, _ROOT_STONE, _ROOT_GLOW]
	return []


## The radial-up tangent frame at `dir`: +Y is the radial, the other two axes
## lie on the horizon. A polar dir falls back to a stable reference axis.
static func surface_basis(dir: Vector3) -> Basis:
	var up: Vector3 = dir.normalized()
	var ref: Vector3 = Vector3(0, 1, 0)
	if absf(ref.dot(up)) > 0.98:
		ref = Vector3(1, 0, 0)
	var east: Vector3 = ref.cross(up).normalized()
	var zref: Vector3 = east.cross(up).normalized()
	return Basis(east, up, zref)


## A stable per-kind seed offset so the layout jitter is the same every boot.
static func seed_for_kind(kind: String) -> int:
	match kind:
		"badlands_arch":
			return 11
		"jungle_shrine":
			return 23
		"taiga_stela":
			return 37
		"savanna_totem":
			return 53
		"tundra_cairn":
			return 71
		"swamp_causeway":
			return 89
		"haven_shore":
			return 101
		"gloamwood_meadow":
			return 113
		"gull_island":
			return 127
		"high_tarn":
			return 139
		"sundered_strait":
			return 151
		"novo_concord":
			return 163
		"nexus_central":
			return 179
		"home_ring":
			return 191
		"deep_root":
			return 211
	return 0


## Build one biome landmark at `dir`.
##
## `ground_lift` is the renderer's drawn-surface lift (the clipmap's TILE_LIFT)
## and `ground_h` is the ground height at `dir` (the same lift the monoliths
## ride), so the base stands on the DRAWN surface, not under it. Returns the
## built Node3D, or null for an unknown kind / empty dir (logged once).
static func build(parent: Node3D, kind: String, planet_radius: float, ground_lift: float,
		dir: Vector3, ground_h: float, seed_i: int, ground_h_at: Callable = Callable()) -> Node3D:
	if parent == null:
		return null
	if not KINDS.has(kind) and not NAMED_KINDS.has(kind):
		if not _warned.has(kind):
			_warned[kind] = true
			push_warning("BiomeLandmark: unknown kind '%s' -- skipped" % kind)
		return null
	if dir.length_squared() < 0.000001:
		return null
	var u: Vector3 = dir.normalized()
	var node := Node3D.new()
	node.name = "BiomeLandmark_" + kind
	parent.add_child(node)
	node.position = u * (planet_radius + ground_lift + ground_h)
	node.basis = surface_basis(u)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i * 7919 + seed_for_kind(kind) * 131 + 17
	# Local ground heights for terrain-conforming bases / reeds. Without a
	# callback (bare probes) the ground is the flat seat plane (local y = 0).
	var g: Callable = _ground_fn(u, node.basis, planet_radius, ground_h, ground_h_at)
	match kind:
		"badlands_arch":
			_build_badlands_arch(node, rng, g)
		"jungle_shrine":
			_build_jungle_shrine(node, rng)
		"taiga_stela":
			_build_taiga_stela(node, rng)
		"savanna_totem":
			_build_savanna_totem(node, rng)
		"tundra_cairn":
			_build_tundra_cairn(node, rng)
		"swamp_causeway":
			_build_swamp_causeway(node, rng, g)
		"haven_shore":
			_build_haven_shore(node, rng)
		"gloamwood_meadow":
			_build_gloamwood_meadow(node, rng)
		"gull_island":
			_build_gull_island(node, rng)
		"high_tarn":
			_build_high_tarn(node, rng)
		"sundered_strait":
			_build_sundered_strait(node, rng)
		"novo_concord":
			_build_novo_concord(node, rng)
		"nexus_central":
			_build_nexus_central(node, rng)
		"home_ring":
			_build_home_ring(node, rng)
		"deep_root":
			_build_deep_root(node, rng)
	PropCollider.attach(node)
	# THE DRESS MERGE: every landmark part is an auto-named leaf sharing one of
	# the kind's 4-7 palette materials, so the whole structure folds to one draw
	# per material (the collider's AABB above is the authored one). Runs before
	# the caller renames the node (`place_landmarks` sets the id).
	DressMerge.merge_under(node)
	return node


## THE PLACEMENT DOOR: build one structure per biome-landmark row.
##
## `rows` may hold LandmarkData resources or plain Dictionaries with the same
## keys (`id`, `world_id`, `dir`). Only `world_id == "main"` rows whose id is
## `landmark_biome_<known kind>` and carry a non-zero dir build; everything
## else is skipped. Returns { landmark_id: Node3D }.
static func place_landmarks(parent: Node3D, rows: Array, planet_radius: float,
		ground_lift: float, ground_h_at: Callable = Callable(), seed_base: int = 0) -> Dictionary:
	var out: Dictionary = {}
	if parent == null or rows == null:
		return out
	for row in rows:
		if row == null:
			continue
		var id: String = _row_str(row, "id")
		var world: String = _row_str(row, "world_id")
		if world == "":
			world = "main"
		if world != "main":
			continue
		var kind: String = kind_for_landmark(id)
		if kind == "":
			continue
		var anchors: Variant = _row_anchors(row)
		if anchors is Array and not (anchors as Array).is_empty():
			for a in anchors:
				if not (a is Dictionary):
					continue
				var arow: Dictionary = a
				var aid: String = str(arow.get("id", ""))
				var ad: Variant = arow.get("dir", Vector3.ZERO)
				if aid == "" or not (ad is Vector3) or (ad as Vector3).length_squared() < 0.000001:
					continue
				_place_one_landmark(parent, out, id + "__" + aid, kind, ad as Vector3,
					planet_radius, ground_lift, ground_h_at, seed_base)
			continue
		var d: Variant = _row_dir(row)
		if not (d is Vector3):
			continue
		var dir: Vector3 = d as Vector3
		if dir.length_squared() < 0.000001:
			continue
		_place_one_landmark(parent, out, id, kind, dir,
			planet_radius, ground_lift, ground_h_at, seed_base)
	return out


static func _place_one_landmark(parent: Node3D, out: Dictionary, key: String, kind: String,
		raw_dir: Vector3, planet_radius: float, ground_lift: float,
		ground_h_at: Callable, seed_base: int) -> void:
	var dir: Vector3 = raw_dir.normalized()
	var off: Vector3 = seat_offset_for_kind(kind)
	if off.length_squared() > 0.000001:
		var base_frame: Basis = surface_basis(dir)
		dir = (dir * planet_radius + base_frame.x * off.x + base_frame.z * off.z).normalized()
	var gh: float = 0.0
	if ground_h_at.is_valid():
		gh = float(ground_h_at.call(dir))
	var s: int = seed_base + seed_for_kind(kind)
	var node: Node3D = build(parent, kind, planet_radius, ground_lift, dir, gh, s, ground_h_at)
	if node == null:
		return
	node.name = key
	out[key] = node


static func _row_str(row: Variant, key: String) -> String:
	if row is Dictionary:
		var d: Dictionary = row
		return str(d.get(key, ""))
	var v: Variant = row.get(key)
	return str(v) if v != null else ""


static func _row_dir(row: Variant) -> Variant:
	if row is Dictionary:
		var d: Dictionary = row
		return d.get("dir", null)
	return row.get("dir")


static func _row_anchors(row: Variant) -> Variant:
	if row is Dictionary:
		var d: Dictionary = row
		return d.get("anchor_points", [])
	return row.get("anchor_points") if row.get("anchor_points") != null else []


# -- badlands_arch ------------------------------------------------------------
# T077-SYN-R7BHC silhouette pass: the arch was ~11.3 m and the two pillars 6.2 m
# apart -- on the 200-300 m horizon it read as a low bench. The stance is now
# 7.2 m wide (±3.6 m pillars) and the left hoodoo tops out at ~13.4 m, with the
# broken span stretched to bridge the taller gap.
static func _rock_hash(p: Vector3) -> float:
	return fposmod(sin(p.dot(Vector3(127.1, 311.7, 74.7))) * 43758.5453, 1.0)


## A tapered, lumpy rock loft: irregular ring outline, bulging strata, a slight
## lean and a rough cap. Used for the Arch pillars and hoodoo spires so the
## silhouette reads as eroded sandstone, not stacked boxes.
static func _rock_loft_mesh(seed_i: int, sides: int, rings: int, height: float,
		r_bottom: float, r_top: float, depth_scale: float,
		lean_x: float, lean_z: float, bulge: float, lump: float,
		rugged: float = 1.0) -> ArrayMesh:
	var phase: float = float(seed_i) * 0.37
	var strata_n: float = maxf(4.0, height / 0.95)
	var crack_a0: float = phase * 1.31 + 0.7
	var crack_a1: float = phase * 0.83 + 2.9
	var ring_pts: Array = []
	for iy in range(rings + 1):
		var t: float = float(iy) / float(rings)
		var base_r: float = lerpf(r_bottom, r_top, pow(t, 0.85))
		base_r += bulge * (0.50 * sin(t * PI * 3.0 + phase) + 0.32 * sin(t * PI * 5.0 + phase * 1.7))
		# ROUND 34: rugged strata. Each layer has its own radius, a stepped
		# offset and a hard cap lip that overhangs the softer bed below, so the
		# column silhouette breaks into ledges instead of one smooth taper.
		var s_val: float = t * strata_n + 0.13
		var layer: float = floor(s_val)
		var lf: float = s_val - layer
		var lh: float = fposmod(sin(layer * 12.9898 + float(seed_i) * 1.73) * 43758.5453, 1.0)
		var lh2: float = fposmod(sin(layer * 7.233 + float(seed_i) * 3.17 + 1.3) * 15731.743, 1.0)
		var layer_scale: float = 1.0 + rugged * ((lh - 0.5) * 0.30)
		var cap: float = smoothstep(0.0, 0.10, lf) * (1.0 - smoothstep(0.10, 0.34, lf))
		var bed: float = smoothstep(0.34, 0.46, lf) * (1.0 - smoothstep(0.46, 0.86, lf))
		base_r *= layer_scale + rugged * (cap * 0.20 - bed * 0.11)
		base_r = maxf(base_r, 0.12)
		var cx: float = lean_x * t + 0.10 * sin(t * 4.0 + phase) + rugged * (lh2 - 0.5) * 0.26
		var cz: float = lean_z * t + 0.08 * cos(t * 3.2 + phase) + rugged * (lh - 0.5) * 0.20
		var row: Array = []
		for ix in range(sides):
			var ang: float = TAU * float(ix) / float(sides)
			var irregular: float = 1.0 + lump * (0.55 * sin(ang * 3.0 + t * 2.4 + phase)
				+ 0.30 * sin(ang * 5.0 - t * 3.1 + phase * 1.7)
				+ 0.15 * sin(ang * 7.0 + t * 4.8 + phase * 0.6))
			# Deep vertical fractures cut inward at two fixed angles; their
			# depth changes per layer so fractures open and close up the shaft.
			var da0: float = atan2(sin(ang - crack_a0), cos(ang - crack_a0))
			var da1: float = atan2(sin(ang - crack_a1), cos(ang - crack_a1))
			var f0: float = exp(-(da0 * da0) / 0.035) * (0.35 + 0.65 * lh2)
			var f1: float = exp(-(da1 * da1) / 0.022) * (0.25 + 0.75 * lh)
			var fracture: float = maxf(f0, f1) * 0.24 * rugged
			var rr: float = base_r * irregular * maxf(0.42, 1.0 - fracture)
			var yy: float = height * t + 0.06 * height * lump * sin(ang * 2.0 + t * 4.0 + phase)
			var p := Vector3(cx + cos(ang) * rr, yy, cz + sin(ang) * rr * depth_scale)
			var n := Vector3(cos(ang), 0.12 * sin(t * 6.0 + phase), sin(ang) / maxf(depth_scale, 0.25)).normalized()
			row.append([p, n])
		ring_pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iy in range(rings):
		for ix in range(sides):
			var ix2: int = (ix + 1) % sides
			var a = ring_pts[iy][ix]
			var b = ring_pts[iy][ix2]
			var c = ring_pts[iy + 1][ix]
			var d = ring_pts[iy + 1][ix2]
			for v in [a, b, c, b, d, c]:
				var vv: Array = v
				st.set_normal(vv[1] as Vector3)
				st.add_vertex(vv[0] as Vector3)
	# Top and bottom caps, slightly domed, so the loft is a closed rock body.
	var top_row: Array = ring_pts[rings]
	var top_c: Vector3 = Vector3.ZERO
	for v in top_row:
		var vv: Array = v
		top_c += vv[0] as Vector3
	top_c = top_c / float(sides) + Vector3(0.0, 0.12, 0.0)
	for ix in range(sides):
		var ix2: int = (ix + 1) % sides
		var a2: Vector3 = (top_row[ix] as Array)[0]
		var b2: Vector3 = (top_row[ix2] as Array)[0]
		for p in [a2, top_c, b2]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
	var bot_row: Array = ring_pts[0]
	var bot_c: Vector3 = Vector3.ZERO
	for v in bot_row:
		bot_c += (v as Array)[0] as Vector3
	bot_c = bot_c / float(sides)
	for ix in range(sides):
		var ix2b: int = (ix + 1) % sides
		var a3: Vector3 = (bot_row[ix] as Array)[0]
		var b3: Vector3 = (bot_row[ix2b] as Array)[0]
		for p in [a3, b3, bot_c]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(p)
	return st.commit()


## A lumpy rounded boulder: unit-radius blob mesh, scaled by the caller.
static func _rock_blob_mesh(seed_i: int, sides: int = 10, rings: int = 6, lump: float = 0.22) -> ArrayMesh:
	var phase: float = float(seed_i) * 0.41
	var ring_pts: Array = []
	for iy in range(rings):
		var lat: float = -PI * 0.5 + PI * (float(iy) + 0.5) / float(rings)
		var row: Array = []
		for ix in range(sides):
			var lon: float = TAU * float(ix) / float(sides)
			var dir := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			var n: float = 1.0 + lump * (0.55 * sin(dir.x * 4.7 + phase) * sin(dir.y * 3.3 + 1.1 + phase)
				+ 0.45 * sin(dir.z * 5.1 + lon * 2.0 + phase * 1.3)
				+ 0.16 * sin(lon * 3.0 + lat * 4.0 + phase))
			var p: Vector3 = dir * n
			row.append([p, p.normalized()])
		ring_pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iy in range(rings - 1):
		for ix in range(sides):
			var ix2: int = (ix + 1) % sides
			var a = ring_pts[iy][ix]
			var b = ring_pts[iy][ix2]
			var c = ring_pts[iy + 1][ix]
			var d = ring_pts[iy + 1][ix2]
			for v in [a, b, c, b, d, c]:
				var vv: Array = v
				st.set_normal(vv[1] as Vector3)
				st.add_vertex(vv[0] as Vector3)
	var top := Vector3(0.0, 1.0 + lump * 0.25, 0.0)
	var bot := Vector3(0.0, -1.0 - lump * 0.25, 0.0)
	var top_row: Array = ring_pts[rings - 1]
	var bot_row: Array = ring_pts[0]
	for ix in range(sides):
		var ix2t: int = (ix + 1) % sides
		for p in [(top_row[ix] as Array)[0], top, (top_row[ix2t] as Array)[0]]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
		for p in [(bot_row[ix] as Array)[0], (bot_row[ix2t] as Array)[0], bot]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(p)
	return st.commit()


## A curved, lumpy arch bridge: a thick swept rock beam from (x0,y0) to
## (x1,y1) with a raised crown, irregular cross-section and jagged ends buried
## into the pillar tops.
static func _arch_bridge_mesh(seed_i: int, x0: float, y0: float, x1: float, y1: float,
		rise: float, radius: float, depth_half: float, sides: int = 10, rings: int = 18, lump: float = 0.16) -> ArrayMesh:
	var phase: float = float(seed_i) * 0.33
	var p0 := Vector2(x0, y0)
	var p2 := Vector2(x1, y1)
	var p1 := Vector2((x0 + x1) * 0.5, maxf(y0, y1) + rise)
	var ring_pts: Array = []
	for iy in range(rings + 1):
		var t: float = float(iy) / float(rings)
		var omt: float = 1.0 - t
		var p: Vector2 = p0 * (omt * omt) + p1 * (2.0 * omt * t) + p2 * (t * t)
		var tan: Vector2 = ((p1 - p0) * (2.0 * omt) + (p2 - p1) * (2.0 * t)).normalized()
		var n2: Vector2 = Vector2(-tan.y, tan.x)
		var row: Array = []
		for ix in range(sides):
			var ang: float = TAU * float(ix) / float(sides)
			var irregular: float = 1.0 + lump * (0.55 * sin(ang * 3.0 + t * 4.2 + phase)
				+ 0.32 * sin(ang * 5.0 - t * 5.1 + phase * 1.4)
				+ 0.16 * sin(ang * 7.0 + t * 6.3 + phase * 0.5))
			var rx: float = radius * irregular * (0.88 + 0.20 * sin(t * PI))
			var rz: float = depth_half * irregular
			var pos := Vector3(p.x + n2.x * cos(ang) * rx,
				p.y + n2.y * cos(ang) * rx,
				sin(ang) * rz + 0.09 * sin(t * 5.0 + ang * 2.0 + phase))
			var nrm := Vector3(n2.x * cos(ang), n2.y * cos(ang), sin(ang)).normalized()
			row.append([pos, nrm])
		ring_pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iy in range(rings):
		for ix in range(sides):
			var ix2: int = (ix + 1) % sides
			var a = ring_pts[iy][ix]
			var b = ring_pts[iy][ix2]
			var c = ring_pts[iy + 1][ix]
			var d = ring_pts[iy + 1][ix2]
			for v in [a, b, c, b, d, c]:
				var vv: Array = v
				st.set_normal(vv[1] as Vector3)
				st.add_vertex(vv[0] as Vector3)
	for end in [0, rings]:
		var row: Array = ring_pts[end]
		var ctr := Vector3.ZERO
		for v in row:
			ctr += (v as Array)[0] as Vector3
		ctr = ctr / float(sides)
		var nrm_e: Vector3 = Vector3(1.0, 0.0, 0.0) if end == 0 else Vector3(-1.0, 0.0, 0.0)
		for ix in range(sides):
			var ix2e: int = (ix + 1) % sides
			var a4: Vector3 = (row[ix] as Array)[0]
			var b4: Vector3 = (row[ix2e] as Array)[0]
			var tri: Array = [a4, b4, ctr] if end == 0 else [a4, ctr, b4]
			for p4 in tri:
				st.set_normal(nrm_e)
				st.add_vertex(p4)
	return st.commit()


static func _arch_rock(root: Node3D, pos: Vector3, size: Vector3, rot: Vector3, seed_i: int, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _rock_blob_mesh(seed_i)
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = size * 0.5
	root.add_child(mi)
	return mi


static func _arch_rock_on_ground(root: Node3D, g: Callable, x: float, z: float, size: Vector3,
		yaw: float = 0.0, embed: float = 0.15, seed_i: int = 0, mat: Material = null) -> MeshInstance3D:
	var gy: float = float(g.call(x, z))
	return _arch_rock(root, Vector3(x, gy + size.y * 0.5 - embed, z), size,
		Vector3(0.0, yaw, 0.0), seed_i, mat if mat != null else _BAD_STONE)


static func _build_badlands_arch(root: Node3D, rng: RandomNumberGenerator, g: Callable) -> void:
	# ROUND 34: rugged rock silhouette. Two lofted sandstone columns carry
	# stepped strata, cap overhangs, vertical fractures and protruding ledges,
	# leaning toward a curved, broken rock bridge with an open arch beneath it.
	# Hoodoo spires crown both pillars, with chipped capitals, half-buried foot
	# blocks and fallen slabs, all in one stone material.
	_conform_shell(root, g, -5.4, 5.4, -3.4, 3.4, 6, 4, 0.16, 0.85, _BAD_BASE, _BAD_EDGE, rng)
	var l_base: float = float(g.call(-3.6, 0.0)) + 0.10
	var r_base: float = float(g.call(3.6, 0.0)) + 0.10
	var lh: float = 10.30
	var rh: float = 7.85
	var ltop: float = l_base + lh
	var rtop: float = r_base + rh
	var lp := MeshInstance3D.new()
	lp.mesh = _rock_loft_mesh(101, 18, 40, lh, 2.05, 0.90, 0.90, 0.32, -0.10, 0.16, 0.33, 1.15)
	lp.material_override = _BAD_STONE
	lp.position = Vector3(-3.6, l_base, 0.05)
	root.add_child(lp)
	var rp := MeshInstance3D.new()
	rp.mesh = _rock_loft_mesh(102, 18, 34, rh, 1.82, 0.82, 0.88, -0.24, 0.10, 0.14, 0.31, 1.05)
	rp.material_override = _BAD_STONE
	rp.position = Vector3(3.6, r_base, -0.08)
	root.add_child(rp)
	# The curved arch bridge: open under the crown, ends buried in the pillars.
	var bridge := MeshInstance3D.new()
	bridge.mesh = _arch_bridge_mesh(103, -3.42, ltop - 0.58, 3.42, rtop - 0.50, 2.95, 0.98, 1.02, 11, 20, 0.17)
	bridge.material_override = _BAD_STONE
	root.add_child(bridge)
	# Chipped capitals, hoodoo spires and half-buried base blocks.
	_arch_capital(root, rng, -3.6, ltop, 2.35, 2.05, 201)
	_arch_capital(root, rng, 3.6, rtop, 2.10, 1.85, 202)
	_arch_base_chips(root, rng, g, -3.6, 0.0, 301)
	_arch_base_chips(root, rng, g, 3.6, 0.0, 302)
	# ROUND 34: protruding strata ledges and broken overhang shelves break the
	# column silhouette at three heights on each shaft.
	_arch_rock(root, Vector3(-4.72, l_base + 2.85, 0.36), Vector3(2.85, 0.78, 2.35), Vector3(0.08, 0.35, -0.10), 121, _BAD_STONE)
	_arch_rock(root, Vector3(-2.45, l_base + 5.55, 0.18), Vector3(2.55, 0.66, 2.15), Vector3(-0.06, -0.55, 0.10), 122, _BAD_STONE)
	_arch_rock(root, Vector3(-4.15, l_base + 8.05, -0.25), Vector3(2.25, 0.60, 1.95), Vector3(0.10, 0.70, -0.08), 123, _BAD_STONE)
	_arch_rock(root, Vector3(4.55, r_base + 2.45, -0.20), Vector3(2.55, 0.72, 2.10), Vector3(-0.07, -0.40, 0.08), 124, _BAD_STONE)
	_arch_rock(root, Vector3(2.70, r_base + 4.85, 0.34), Vector3(2.20, 0.60, 1.90), Vector3(0.08, 0.52, -0.09), 125, _BAD_STONE)
	_arch_rock(root, Vector3(4.10, r_base + 6.90, 0.10), Vector3(2.00, 0.54, 1.75), Vector3(-0.05, -0.65, 0.06), 126, _BAD_STONE)
	var ln := MeshInstance3D.new()
	ln.mesh = _rock_loft_mesh(111, 12, 14, 2.10, 0.72, 0.42, 0.92, 0.16, 0.06, 0.18, 0.24, 0.75)
	ln.material_override = _BAD_STONE
	ln.position = Vector3(-3.62, ltop + 0.08, 0.02)
	root.add_child(ln)
	_arch_rock(root, Vector3(-3.62, ltop + 2.30, 0.02), Vector3(1.15, 0.72, 1.05), Vector3(0.10, 0.30, -0.12), 112, _BAD_STONE)
	var rn := MeshInstance3D.new()
	rn.mesh = _rock_loft_mesh(113, 12, 12, 1.50, 0.60, 0.36, 0.92, -0.10, 0.04, 0.14, 0.22, 0.70)
	rn.material_override = _BAD_STONE
	rn.position = Vector3(3.62, rtop + 0.06, -0.04)
	root.add_child(rn)
	_arch_rock(root, Vector3(3.62, rtop + 1.68, -0.04), Vector3(0.95, 0.60, 0.90), Vector3(-0.08, 0.50, 0.10), 114, _BAD_STONE)
	# Fallen slabs and rubble around the base, seated on the local slope.
	_arch_rock_on_ground(root, g, 1.7, 4.3, Vector3(4.1, 0.95, 1.9), 0.35, 0.22, 401)
	_arch_rock_on_ground(root, g, -2.9, 3.9, Vector3(2.0, 0.80, 1.35), -0.40, 0.20, 402)
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0 + 0.6 + rng.randf_range(-0.2, 0.2)
		var rad: float = 5.0 + rng.randf_range(-0.4, 0.6)
		_arch_rock_on_ground(root, g, cos(ang) * rad, sin(ang) * rad, Vector3(1.05, 0.62, 0.88), ang, 0.18, 410 + i)
	_contact_shadow(root, g, 0.0, 0.2, 6.6, 4.4, _SHADOW, 0.62, -100.0, 16, 10)


## A broken overhanging capital plus loose chipped rim stones, rock-mesh blobs
## in the same weathered stone material so only the silhouette reads as rock.
static func _arch_capital(root: Node3D, rng: RandomNumberGenerator, cx: float, top_y: float, w: float, d: float, seed_i: int = 0) -> void:
	_arch_rock(root, Vector3(cx + rng.randf_range(-0.10, 0.10), top_y + 0.08, rng.randf_range(-0.08, 0.08)),
		Vector3(w, 0.78, d), Vector3(rng.randf_range(-0.06, 0.06), rng.randf_range(-0.2, 0.2), rng.randf_range(-0.08, 0.08)),
		seed_i, _BAD_STONE)
	for i in range(7):
		var ang: float = TAU * float(i) / 7.0 + rng.randf_range(-0.22, 0.22)
		var rad: float = rng.randf_range(0.62, 1.08)
		var px: float = cx + cos(ang) * rad * (w / 2.0)
		var pz: float = sin(ang) * rad * (d / 2.0)
		var sz := Vector3(rng.randf_range(0.46, 0.78), rng.randf_range(0.34, 0.62), rng.randf_range(0.42, 0.72))
		_arch_rock(root, Vector3(px, top_y + rng.randf_range(0.0, 0.34), pz), sz,
			Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.8, 0.8), rng.randf_range(-0.45, 0.45)),
			seed_i + 10 + i, _BAD_STONE)


## Chipped stones and broken blocks seated around a pillar foot on the apron,
## half buried so the base reads weathered into the ground.
static func _arch_base_chips(root: Node3D, rng: RandomNumberGenerator, g: Callable, cx: float, cz: float, seed_i: int = 0) -> void:
	for i in range(8):
		var ang: float = TAU * float(i) / 8.0 + rng.randf_range(-0.28, 0.28)
		var rad: float = rng.randf_range(1.48, 2.30)
		var sx: float = cx + cos(ang) * rad
		var sz: float = cz + sin(ang) * rad * 0.86
		var size := Vector3(rng.randf_range(0.48, 0.92), rng.randf_range(0.34, 0.64), rng.randf_range(0.44, 0.80))
		_arch_rock_on_ground(root, g, sx, sz, size, rng.randf_range(-0.9, 0.9), size.y * 0.40, seed_i + i)
	_arch_rock_on_ground(root, g, cx + 1.35, cz + 0.85, Vector3(1.12, 0.72, 0.95), 0.42, 0.24, seed_i + 20)
	_arch_rock_on_ground(root, g, cx - 1.42, cz - 0.78, Vector3(0.98, 0.62, 0.80), -0.55, 0.22, seed_i + 21)


# -- jungle_shrine -------------------------------------------------------------
# T077-SYN-R7BHC silhouette pass: five tiers (was four) and a taller summit
# tower -- the gold spire tops out at ~13.3 m (was ~11.3 m).
static func _build_jungle_shrine(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Stepped pyramid: five tiers, each with a moss lip.
	var tw: Array = [9.4, 7.6, 5.8, 4.0, 2.6]
	var th: Array = [1.35, 1.45, 1.35, 1.25, 1.15]
	var ty: Array = [0.675, 2.075, 3.475, 4.775, 5.975]
	var tm: Array = [_JUN_DARK, _JUN_STONE, _JUN_STONE, _JUN_DARK, _JUN_STONE]
	for i in range(tw.size()):
		var w: float = float(tw[i])
		_box(root, "ShrineTier%d" % i, Vector3(0, float(ty[i]), 0), Vector3(w, float(th[i]), w), tm[i])
		var lip: float = float(ty[i]) + float(th[i]) * 0.5
		_box(root, "ShrineMoss%d" % i, Vector3(0, lip + 0.07, 0), Vector3(w + 0.24, 0.14, w + 0.24), _JUN_MOSS)
	# Sanctum on the summit tier (tier 4 top = 6.55 m).
	_box(root, "ShrineSanctum", Vector3(0, 7.7, 0), Vector3(2.3, 2.3, 2.3), _JUN_STONE)
	_box(root, "ShrineDoor", Vector3(0, 7.5, 1.16), Vector3(0.9, 1.6, 0.08), _JUN_GLOW)
	_box(root, "ShrineDoorL", Vector3(-0.56, 7.5, 1.17), Vector3(0.18, 1.8, 0.1), _JUN_GOLD)
	_box(root, "ShrineDoorR", Vector3(0.56, 7.5, 1.17), Vector3(0.18, 1.8, 0.1), _JUN_GOLD)
	_box(root, "ShrineDoorLintel", Vector3(0, 8.45, 1.17), Vector3(1.4, 0.22, 0.12), _JUN_GOLD)
	# Gable roof, ridge cap, gilt finial and the tall spire (top ~13.3 m).
	_prism(root, "ShrineRoof", Vector3(0, 9.6, 0), Vector3(3.1, 1.5, 3.1), _JUN_MOSS)
	_box(root, "ShrineRidge", Vector3(0, 10.45, 0), Vector3(0.35, 0.3, 3.2), _JUN_DARK)
	_sphere(root, "ShrineFinial", Vector3(0, 10.85, 0), 0.42, _JUN_GOLD)
	_cyl(root, "ShrineSpire", Vector3(0, 12.25, 0), 0.04, 0.18, 2.1, _JUN_GOLD)
	_sphere(root, "ShrineSpireTip", Vector3(0, 13.3, 0), 0.12, _JUN_GOLD)
	# Front stair (the approach from the landward side).
	_box(root, "ShrineStair0", Vector3(0, 0.2, 5.4), Vector3(2.6, 0.4, 1.6), _JUN_STONE)
	_box(root, "ShrineStair1", Vector3(0, 0.6, 5.1), Vector3(2.6, 0.4, 1.4), _JUN_STONE)
	_box(root, "ShrineStair2", Vector3(0, 1.0, 4.8), Vector3(2.6, 0.4, 1.2), _JUN_STONE)
	# Hanging vines and leaves down the tiers.
	var vine_spots: Array = [
		[-4.6, 2.7, 2.8], [4.6, 2.6, -2.4], [2.6, 3.9, 4.4],
		[-2.9, 5.1, -4.3], [-1.6, 6.2, 2.5], [1.8, 6.4, -2.4],
	]
	for i in range(vine_spots.size()):
		var vp: Array = vine_spots[i]
		var h: float = 2.4 + rng.randf_range(0.0, 1.2)
		var px: float = float(vp[0])
		var pz: float = float(vp[2])
		_box(root, "ShrineVine%d" % i, Vector3(px, float(vp[1]), pz), Vector3(0.14, h, 0.14), _JUN_VINE,
			Vector3(0, rng.randf_range(-0.4, 0.4), rng.randf_range(-0.08, 0.08)))
		_box(root, "ShrineLeaf%d" % i, Vector3(px + 0.16, float(vp[1]) + h * 0.28, pz + 0.1),
			Vector3(0.46, 0.12, 0.5), _JUN_MOSS, Vector3(0, rng.randf_range(0, 1.2), 0.1))
	# Twin braziers on the tier above the stair (tier 2 top = 4.15 m).
	for side in [-1.0, 1.0]:
		var bx: float = float(side) * 1.9
		_cyl(root, "ShrineBrazierPed%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 4.7, 2.4), 0.24, 0.28, 1.1, _JUN_DARK)
		_cyl(root, "ShrineBrazier%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 5.3, 2.4), 0.5, 0.3, 0.25, _JUN_GOLD)
		_sphere(root, "ShrineFlame%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 5.65, 2.4), 0.28, _JUN_GLOW)


# -- taiga_stela ---------------------------------------------------------------
# T077-SYN-R7BHC silhouette pass: the standing stone rose from 8 m to 10.8 m
# and the ring stones from 1.7 m to 2.3 m -- the stela's frost-capped heart
# now tops out at ~13.6 m (was ~11.6 m).
static func _build_taiga_stela(root: Node3D, rng: RandomNumberGenerator) -> void:
	_box(root, "StelaPlinth", Vector3(0, 0.4, 0), Vector3(4.8, 0.8, 4.8), _TAI_DARK)
	_box(root, "StelaStep", Vector3(0, 1.05, 0), Vector3(3.6, 0.5, 3.6), _TAI_STONE)
	# Moss on the plinth corners.
	for i in range(3):
		var ang: float = TAU * float(i) / 3.0 + 0.4
		_box(root, "StelaMoss%d" % i, Vector3(cos(ang) * 2.15, 0.84, sin(ang) * 2.15),
			Vector3(0.85, 0.1, 0.62), _TAI_MOSS, Vector3(0, ang, 0))
	# The standing stone: a 10.8 m slab (1.3..12.1) with dark arris edges.
	_box(root, "StelaShaft", Vector3(0, 6.7, 0), Vector3(2.3, 10.8, 1.25), _TAI_STONE)
	_box(root, "StelaArrisL", Vector3(-1.17, 6.7, 0), Vector3(0.12, 10.8, 1.32), _TAI_DARK)
	_box(root, "StelaArrisR", Vector3(1.17, 6.7, 0), Vector3(0.12, 10.8, 1.32), _TAI_DARK)
	# Frosted gable cap and frost lumps (cap spans 12.1..13.3).
	_prism(root, "StelaCap", Vector3(0, 12.7, 0), Vector3(2.8, 1.2, 1.7), _TAI_FROST)
	for i in range(3):
		_sphere(root, "StelaFrost%d" % i, Vector3(-0.85 + float(i) * 0.85, 13.28 + rng.randf_range(-0.03, 0.04), 0.1),
			0.3, _TAI_FROST, Vector3(1.2, 0.6, 1.0))
	# Rune bands on both faces plus vertical pips (seven bands over the slab).
	for i in range(7):
		var ry: float = 2.8 + float(i) * 1.3
		_box(root, "StelaRune%d" % i, Vector3(0, ry, 0.64), Vector3(1.25, 0.22, 0.08), _TAI_RUNE)
		_box(root, "StelaRuneB%d" % i, Vector3(0, ry, -0.64), Vector3(1.25, 0.22, 0.08), _TAI_RUNE)
		_box(root, "StelaRunePip%d" % i, Vector3(-0.84 * (1.0 if i % 2 == 0 else -1.0), ry + 0.22, 0.64),
			Vector3(0.18, 0.55, 0.08), _TAI_RUNE)
	# Dark crown band at the cap root and the glowing heart above the cap.
	_box(root, "StelaCrown", Vector3(0, 12.2, 0), Vector3(1.75, 0.5, 1.05), _TAI_DARK)
	_sphere(root, "StelaHeart", Vector3(0, 13.36, 0), 0.22, _TAI_RUNE)
	# Ring of six taller leaning stones (each with a cap), deterministic jitter.
	for i in range(6):
		var ang2: float = TAU * float(i) / 6.0 + rng.randf_range(-0.12, 0.12)
		var rad: float = 3.9 + rng.randf_range(-0.2, 0.25)
		var pos := Vector3(cos(ang2) * rad, 1.2, sin(ang2) * rad)
		var tilt: float = 0.24 + rng.randf_range(-0.04, 0.06)
		var b := Basis.from_euler(Vector3(0, -ang2, tilt))
		_box(root, "RingStone%d" % i, pos, Vector3(0.72, 2.3, 0.5), _TAI_STONE if i % 2 == 0 else _TAI_DARK, b.get_euler())
		_box(root, "RingStoneCap%d" % i, pos + b * Vector3(0, 1.16, 0), Vector3(0.8, 0.18, 0.56),
			_TAI_FROST if i % 2 == 0 else _TAI_MOSS, b.get_euler())


# -- savanna_totem -------------------------------------------------------------
# T077-SYN-R7BHC silhouette pass: a taller pole (poles at 3.8 / 3.2 / 2.6 m),
# wider horns (±3.3 m tips) and a bigger sun disc with twelve rays -- the top
# ray reaches ~13.5 m (was ~12.5 m).
static func _build_savanna_totem(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Packed-earth mound and stone ring.
	_cyl(root, "TotemBase", Vector3(0, 0.5, 0), 2.7, 2.8, 1.0, _SAV_WOOD_DARK)
	_cyl(root, "TotemBaseCap", Vector3(0, 1.05, 0), 2.3, 2.4, 0.18, _SAV_OCHRE)
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0 + 0.5
		_box(root, "TotemStone%d" % i, Vector3(cos(ang) * 3.3, 0.4, sin(ang) * 3.3),
			Vector3(1.0, 0.8, 0.86), _SAV_WOOD_DARK if i % 2 == 0 else _SAV_OCHRE,
			Vector3(0, ang, rng.randf_range(-0.08, 0.08)))
	# Three stacked pole sections (1.1..4.9, 4.9..8.1, 8.1..10.7 m).
	_cyl(root, "TotemPole0", Vector3(0, 3.0, 0), 0.92, 0.98, 3.8, _SAV_WOOD)
	_cyl(root, "TotemPole1", Vector3(0, 6.5, 0), 0.8, 0.88, 3.2, _SAV_WOOD)
	_cyl(root, "TotemPole2", Vector3(0, 9.4, 0), 0.64, 0.78, 2.6, _SAV_WOOD)
	# Painted bands.
	_cyl(root, "TotemBand0", Vector3(0, 2.0, 0), 1.02, 1.02, 0.32, _SAV_OCHRE)
	_cyl(root, "TotemBand1", Vector3(0, 3.6, 0), 1.0, 1.0, 0.32, _SAV_RED)
	_cyl(root, "TotemBand2", Vector3(0, 5.2, 0), 0.92, 0.92, 0.3, _SAV_TEAL)
	_cyl(root, "TotemBand3", Vector3(0, 7.0, 0), 0.86, 0.86, 0.3, _SAV_OCHRE)
	_cyl(root, "TotemBand4", Vector3(0, 8.9, 0), 0.76, 0.76, 0.28, _SAV_RED)
	# Carved faces (lower and upper).
	_box(root, "TotemBrow0", Vector3(0, 3.15, 0.97), Vector3(1.35, 0.19, 0.12), _SAV_WOOD_DARK)
	_box(root, "TotemEye0L", Vector3(-0.31, 2.85, 0.99), Vector3(0.31, 0.17, 0.1), _SAV_TEAL)
	_box(root, "TotemEye0R", Vector3(0.31, 2.85, 0.99), Vector3(0.31, 0.17, 0.1), _SAV_TEAL)
	_box(root, "TotemMouth0", Vector3(0, 2.4, 0.99), Vector3(0.84, 0.19, 0.1), _SAV_WOOD_DARK)
	_box(root, "TotemBrow1", Vector3(0, 6.6, 0.87), Vector3(1.3, 0.19, 0.12), _SAV_WOOD_DARK)
	_box(root, "TotemEye1L", Vector3(-0.31, 6.32, 0.89), Vector3(0.31, 0.17, 0.1), _SAV_OCHRE)
	_box(root, "TotemEye1R", Vector3(0.31, 6.32, 0.89), Vector3(0.31, 0.17, 0.1), _SAV_OCHRE)
	_box(root, "TotemMouth1", Vector3(0, 5.92, 0.9), Vector3(0.8, 0.19, 0.1), _SAV_WOOD_DARK)
	# Horn crossbars curving upward, with painted tips.
	_box(root, "TotemHornL", Vector3(-2.0, 7.9, 0), Vector3(2.8, 0.26, 0.26), _SAV_WOOD_DARK, Vector3(0, 0, -0.42))
	_box(root, "TotemHornR", Vector3(2.0, 7.9, 0), Vector3(2.8, 0.26, 0.26), _SAV_WOOD_DARK, Vector3(0, 0, 0.42))
	_sphere(root, "TotemHornTipL", Vector3(-3.3, 8.6, 0), 0.2, _SAV_OCHRE)
	_sphere(root, "TotemHornTipR", Vector3(3.3, 8.6, 0), 0.2, _SAV_OCHRE)
	# Upper cross arms.
	_box(root, "TotemCrossL", Vector3(-1.3, 9.6, 0), Vector3(1.7, 0.18, 0.18), _SAV_OCHRE, Vector3(0, 0, -0.2))
	_box(root, "TotemCrossR", Vector3(1.3, 9.6, 0), Vector3(1.7, 0.18, 0.18), _SAV_OCHRE, Vector3(0, 0, 0.2))
	_sphere(root, "TotemCrossTipL", Vector3(-2.15, 9.82, 0), 0.12, _SAV_TEAL)
	_sphere(root, "TotemCrossTipR", Vector3(2.15, 9.82, 0), 0.12, _SAV_TEAL)
	# Sun disc crowning the pole: gold rim, glowing core, twelve rays.
	_cyl(root, "TotemSunDisc", Vector3(0, 11.55, 0), 1.4, 1.4, 0.26, _SAV_GOLD, Vector3(PI / 2.0, 0, 0))
	_cyl(root, "TotemSunCore", Vector3(0, 11.55, 0.12), 0.8, 0.8, 0.2, _SAV_SUN, Vector3(PI / 2.0, 0, 0))
	for i in range(12):
		var ra: float = TAU * float(i) / 12.0
		_box(root, "TotemRay%d" % i, Vector3(cos(ra) * 1.6, 11.55 + sin(ra) * 1.6, 0),
			Vector3(0.62, 0.12, 0.12), _SAV_GOLD, Vector3(0, 0, ra))


# -- tundra_cairn --------------------------------------------------------------
# T077-SYN-R7BHC silhouette pass: twelve stacked slabs (was nine) rising to
# 12.05 m, a bigger cap stone (top ~12.7 m, was ~7.5 m) and a taller leaning
# traveller post with its lantern at ~7.5 m.
static func _build_tundra_cairn(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Twelve stacked slabs, each slightly smaller and jittered.
	var cw: Array = [5.6, 5.0, 4.5, 4.0, 3.5, 3.0, 2.6, 2.2, 1.85, 1.5, 1.2, 0.9]
	var cd: Array = [4.9, 4.4, 3.9, 3.5, 3.0, 2.6, 2.2, 1.9, 1.6, 1.3, 1.05, 0.8]
	var ch: Array = [1.6, 1.45, 1.35, 1.25, 1.15, 1.05, 0.95, 0.85, 0.75, 0.65, 0.55, 0.45]
	var cm: Array = [_TUN_STONE, _TUN_DARK, _TUN_STONE, _TUN_PALE, _TUN_STONE, _TUN_DARK,
		_TUN_PALE, _TUN_STONE, _TUN_DARK, _TUN_PALE, _TUN_STONE, _TUN_DARK]
	var cy: float = 0.0
	for i in range(cw.size()):
		var h: float = float(ch[i])
		var jx: float = rng.randf_range(-0.08, 0.08)
		var jz: float = rng.randf_range(-0.08, 0.08)
		_box(root, "CairnLayer%d" % i, Vector3(jx, cy + h * 0.5, jz),
			Vector3(float(cw[i]), h, float(cd[i])), cm[i], Vector3(0, rng.randf_range(-0.07, 0.07), 0))
		cy += h
	_sphere(root, "CairnCapStone", Vector3(0, 12.27, 0), 0.55, _TUN_PALE, Vector3(1.1, 0.8, 1.05))
	# Lichen patches on the layer tops (top of layer i is the running sum).
	var lich: Array = [
		[2.2, 1.65, 0.9], [-2.3, 1.65, -0.9], [1.9, 3.1, 0.5], [-1.6, 3.1, 1.3],
		[1.5, 4.45, -1.0], [-1.3, 5.7, 0.8], [1.0, 6.85, -0.6], [-0.8, 7.9, 0.5],
		[0.6, 8.85, 0.35], [-0.5, 9.7, -0.4], [0.2, 10.45, 0.2], [-0.3, 11.1, -0.2],
	]
	for i in range(lich.size()):
		var lp: Array = lich[i]
		_box(root, "CairnLichen%d" % i, Vector3(float(lp[0]), float(lp[1]), float(lp[2])),
			Vector3(0.95 - 0.045 * float(i), 0.09, 0.62), _TUN_LICHEN,
			Vector3(0, rng.randf_range(-0.5, 0.5), 0))
	# Leaning traveller marker: tall post, board, band and an amber lantern.
	var post_base := Vector3(-4.0, 3.6, 0.5)
	var post_basis := Basis.from_euler(Vector3(0, 0, 0.26))
	_box(root, "CairnMarkerPost", post_base, Vector3(0.26, 7.6, 0.26), _TUN_WOOD, post_basis.get_euler())
	var board_pos: Vector3 = post_base + post_basis * Vector3(0, 3.0, 0)
	_box(root, "CairnMarkerBoard", board_pos, Vector3(2.0, 0.84, 0.16), _TUN_WOOD, post_basis.get_euler())
	_box(root, "CairnMarkerBand", board_pos + post_basis * Vector3(0, 0, 0.11), Vector3(1.76, 0.18, 0.06),
		_TUN_LICHEN, post_basis.get_euler())
	var lantern_pos: Vector3 = post_base + post_basis * Vector3(0, 4.05, 0)
	_sphere(root, "CairnMarkerLantern", lantern_pos, 0.26, _TUN_GLOW)
	# Ring of taller lichen-tinted stones at the base.
	for i in range(4):
		var ang: float = PI * 0.25 + TAU * float(i) / 4.0 + rng.randf_range(-0.12, 0.12)
		var rad: float = 4.2
		var px: float = cos(ang) * rad
		var pz: float = sin(ang) * rad
		_box(root, "CairnLichenStone%d" % i, Vector3(px, 0.5, pz), Vector3(1.3, 1.0, 1.05), _TUN_STONE, Vector3(0, ang, 0))
		_box(root, "CairnLichenCap%d" % i, Vector3(px, 1.05, pz), Vector3(1.15, 0.11, 0.92), _TUN_LICHEN, Vector3(0, ang, 0))


# -- swamp_causeway -----------------------------------------------------------
# A broken timber causeway stepping out into the low marsh: a stone abutment,
# three pairs of leaning pilings, a split plank deck with one span given way,
# reed clumps at the edges, and a tall waymarker post with a board and an
# amber lantern topping out near 7 m.
static func _build_swamp_causeway(root: Node3D, rng: RandomNumberGenerator, g: Callable) -> void:
	# ROUND 31: the Drowned Causeway is a broken crossing over marsh water.
	# The old grey plinth slab is gone: irregular bank footing stones meet
	# the mud, pilings run down into the pond bed, the left deck lands on a
	# rough timber approach ramp, a reed/cattail belt stands at the waterline
	# (sampled from the ground callback), and a soft contact shadow grounds
	# deck and bank. Local waterline matches TerrainGen.SWAMP_SITE_WATER_DROP
	# (the node origin sits on the pad at the site seat).
	var water_y: float = -0.26
	# Irregular footing stones on the mud bank under the abutment end.
	_box_on_ground(root, g, -3.7, 0.65, Vector3(1.5, 0.78, 1.3), _SWA_STONE, 0.25, 0.24)
	_box_on_ground(root, g, -4.7, -0.9, Vector3(1.25, 0.66, 1.05), _SWA_STONE, -0.3, 0.22)
	_box_on_ground(root, g, -3.2, 1.65, Vector3(1.05, 0.58, 0.95), _SWA_STONE, 0.5, 0.2)
	_box_on_ground(root, g, -5.0, 0.55, Vector3(0.95, 0.52, 1.0), _SWA_STONE, -0.2, 0.2)
	# Pilings: from below the pond bed (or bank root) up to the deck.
	for i in range(3):
		var x: float = -2.9 + 2.9 * float(i)
		var h: float = 2.7 + 0.5 * float(i) + rng.randf_range(-0.12, 0.12)
		var gy_a: float = float(g.call(x, 0.95))
		var bot_a: float = gy_a - 0.65
		var ha: float = h - bot_a
		_box(root, "CausewayPilingA%d" % i, Vector3(x, bot_a + ha * 0.5, 0.95),
			Vector3(0.44, ha, 0.44), _SWA_TIMBER, Vector3(0, 0, rng.randf_range(-0.05, 0.05)))
		var gy_b: float = float(g.call(x, -0.95))
		var bot_b: float = gy_b - 0.65
		var top_b: float = h - 0.3
		var hb: float = top_b - bot_b
		_box(root, "CausewayPilingB%d" % i, Vector3(x, bot_b + hb * 0.5, -0.95),
			Vector3(0.4, hb, 0.4), _SWA_TIMBER_DARK, Vector3(0, 0, rng.randf_range(-0.06, 0.06)))
	# Split timber deck.
	_box(root, "CausewayDeckL", Vector3(-2.2, 2.75, 0), Vector3(3.2, 0.28, 3.1), _SWA_TIMBER)
	_box(root, "CausewayDeckM", Vector3(0.9, 2.95, 0), Vector3(2.8, 0.26, 3.0), _SWA_TIMBER, Vector3(0, 0.03, -0.03))
	_box(root, "CausewayDeckR", Vector3(3.7, 2.55, 0.1), Vector3(2.1, 0.24, 2.9), _SWA_TIMBER_DARK, Vector3(0, -0.05, 0.08))
	# Timber approach ramp from the mud bank up to the left deck edge.
	var ramp_gy: float = float(g.call(-5.85, 0.0))
	_box(root, "CausewayRamp", Vector3(-5.85, ramp_gy + 1.42, 0), Vector3(4.3, 0.18, 1.5), _SWA_TIMBER, Vector3(0, 0, 0.68))
	_box_on_ground(root, g, -6.45, 0.66, Vector3(0.2, 1.3, 0.2), _SWA_TIMBER_DARK, 0.0, 0.08)
	_box_on_ground(root, g, -6.45, -0.66, Vector3(0.2, 1.3, 0.2), _SWA_TIMBER_DARK, 0.0, 0.08)
	# Given-way plank floating half-sunk at the waterline.
	_box(root, "CausewayFallenPlank", Vector3(4.4, water_y - 0.02, 1.2), Vector3(2.6, 0.2, 0.9), _SWA_TIMBER, Vector3(0.12, 0.35, 0.06))
	# Reed and cattail belt along the waterline, sampled on the real ground.
	for i in range(56):
		var ang: float = TAU * float(i) / 56.0 + rng.randf_range(-0.16, 0.16)
		var rad: float = rng.randf_range(3.6, 27.8)
		var cx: float = 0.6 + cos(ang) * rad
		var cz: float = sin(ang) * rad * 0.82
		var cgy: float = float(g.call(cx, cz))
		var gap: float = cgy - water_y
		if gap > 0.2 or gap < -0.82:
			continue
		var stalks: int = rng.randi_range(3, 5)
		for j in range(stalks):
			var sx: float = cx + rng.randf_range(-0.38, 0.38)
			var sz: float = cz + rng.randf_range(-0.38, 0.38)
			var sy: float = float(g.call(sx, sz))
			if sy > water_y + 0.15:
				continue
			var tall: float = 1.05 + rng.randf_range(0.0, 0.75)
			var bottom: float = sy - 0.08
			var top: float = sy + tall
			var hh: float = top - bottom
			_cyl(root, "CausewayReed%d_%d" % [i, j], Vector3(sx, bottom + hh * 0.5, sz),
				0.018, 0.036, hh, _SWA_REED,
				Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.06, 0.06)))
			if j == 0 and i % 3 == 0:
				_sphere(root, "CausewayCattail%d" % i, Vector3(sx, top + 0.02, sz),
					0.058, _SWA_TIMBER_DARK, Vector3(0.8, 2.5, 0.8))
	# Tall waymarker post on the mud bank, clear of the ramp.
	var post_base := Vector3(-4.6, float(g.call(-4.6, -1.9)), -1.9)
	var post_basis := Basis.from_euler(Vector3(0, 0, -0.14))
	_box(root, "CausewayMarkerPost", post_base + post_basis * Vector3(0, 3.4, 0), Vector3(0.32, 6.8, 0.32),
		_SWA_TIMBER_DARK, post_basis.get_euler())
	var board_pos: Vector3 = post_base + post_basis * Vector3(0, 5.5, 0)
	_box(root, "CausewayMarkerBoard", board_pos, Vector3(2.4, 0.9, 0.18), _SWA_TIMBER, post_basis.get_euler())
	_box(root, "CausewayMarkerBand", board_pos + Vector3(0, 0, 0.12), Vector3(2.05, 0.16, 0.06), _SWA_REED, post_basis.get_euler())
	var lantern_pos: Vector3 = post_base + post_basis * Vector3(1.5, 5.8, 0)
	_box(root, "CausewayLanternArm", lantern_pos + Vector3(-0.6, 0.1, 0), Vector3(1.3, 0.14, 0.14), _SWA_TIMBER_DARK)
	_sphere(root, "CausewayLantern", lantern_pos, 0.28, _SWA_GLOW)
	# Contact shadow across deck, bank and pond surface.
	_contact_shadow(root, g, 0.4, 0.0, 5.6, 3.4, _SHADOW, 0.48, water_y, 16, 10)


# -- named world landmarks (round 19) ------------------------------------------
# Seven placed main-world landmarks outside the biome set. Each is a real
# walk-to structure in the same material/primitive/pivot dialect as the biome
# landmarks: origin at the base, +Y radial up, deterministic per kind.
static func _build_haven_shore(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# The first shore: a limestone landing slab with a tablet-bearer waystone,
	# two harbor posts bearing amber lanterns, and bronze-bound bollards.
	_box(root, "HavenSlab", Vector3(0, 0.45, 0), Vector3(6.4, 0.9, 5.2), _HVN_STONE)
	_box(root, "HavenSlabEdge", Vector3(0, 0.94, 0), Vector3(6.8, 0.14, 5.6), _HVN_DARK)
	_box(root, "HavenStep", Vector3(0, 0.16, 3.1), Vector3(4.8, 0.32, 1.6), _HVN_DARK)
	_box(root, "HavenWaystone", Vector3(0, 4.5, 0), Vector3(1.9, 7.2, 1.2), _HVN_STONE)
	_box(root, "HavenArrisL", Vector3(-0.98, 4.5, 0), Vector3(0.14, 7.2, 1.28), _HVN_DARK)
	_box(root, "HavenArrisR", Vector3(0.98, 4.5, 0), Vector3(0.14, 7.2, 1.28), _HVN_DARK)
	_box(root, "HavenBand0", Vector3(0, 2.6, 0.62), Vector3(1.35, 0.18, 0.08), _HVN_BRONZE)
	_box(root, "HavenBand1", Vector3(0, 3.6, 0.62), Vector3(1.35, 0.18, 0.08), _HVN_BRONZE)
	_box(root, "HavenGlyph0", Vector3(0, 4.7, 0.62), Vector3(0.7, 0.5, 0.08), _HVN_GLOW)
	_box(root, "HavenGlyph1", Vector3(0, 5.7, 0.62), Vector3(1.0, 0.16, 0.08), _HVN_GLOW)
	_prism(root, "HavenCap", Vector3(0, 8.7, 0), Vector3(2.6, 1.3, 1.6), _HVN_DARK)
	_sphere(root, "HavenFinial", Vector3(0, 9.55, 0), 0.3, _HVN_BRONZE)
	for side in [-1.0, 1.0]:
		var px: float = float(side) * 2.45
		_cyl(root, "HavenPost", Vector3(px, 2.75, 1.9), 0.17, 0.22, 5.3, _HVN_WOOD)
		_cyl(root, "HavenPostBand", Vector3(px, 4.9, 1.9), 0.23, 0.23, 0.2, _HVN_BRONZE)
		_cyl(root, "HavenRope", Vector3(px, 0.35, 2.6), 0.34, 0.4, 0.22, _HVN_DARK)
		_sphere(root, "HavenLantern", Vector3(px, 4.25, 2.05), 0.24, _HVN_GLOW)
		_cyl(root, "HavenBollard", Vector3(float(side) * 2.85, 0.85, 0.6), 0.24, 0.3, 1.7, _HVN_DARK)
		_sphere(root, "HavenBollardCap", Vector3(float(side) * 2.85, 1.76, 0.6), 0.27, _HVN_BRONZE)
	_box(root, "HavenBeam", Vector3(0, 5.45, 1.9), Vector3(5.5, 0.28, 0.3), _HVN_WOOD)
	_box(root, "HavenBeamBand", Vector3(0, 5.45, 1.9), Vector3(1.1, 0.32, 0.34), _HVN_BRONZE)
	_cyl(root, "HavenShoalRope", Vector3(-2.2, 0.18, 2.3), 0.5, 0.55, 0.16, _HVN_WOOD)


static func _build_gloamwood_meadow(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# A thistle-cut boundary stone at the treeline, split-rail fence on both
	# sides, a hanging pale lantern and the stile steps over the wet grass.
	_box(root, "GloamStone", Vector3(0, 3.6, 0), Vector3(1.7, 7.2, 1.1), _GLO_STONE)
	_box(root, "GloamArrisL", Vector3(-0.88, 3.6, 0), Vector3(0.12, 7.2, 1.18), _GLO_DARK)
	_box(root, "GloamArrisR", Vector3(0.88, 3.6, 0), Vector3(0.12, 7.2, 1.18), _GLO_DARK)
	_prism(root, "GloamCap", Vector3(0, 7.75, 0), Vector3(2.3, 1.1, 1.5), _GLO_MOSS)
	_box(root, "GloamMossBaseL", Vector3(-0.75, 0.22, 0.25), Vector3(1.2, 0.44, 1.1), _GLO_MOSS)
	_box(root, "GloamMossBaseR", Vector3(0.78, 0.18, -0.2), Vector3(1.0, 0.36, 0.9), _GLO_MOSS)
	_box(root, "GloamThistleStem", Vector3(0, 4.6, 0.58), Vector3(0.14, 2.3, 0.1), _GLO_THISTLE)
	_sphere(root, "GloamThistleBloom", Vector3(0, 5.85, 0.6), 0.34, _GLO_THISTLE, Vector3(1.0, 0.85, 0.4))
	_box(root, "GloamThistleLeafL", Vector3(-0.32, 4.55, 0.59), Vector3(0.5, 0.14, 0.08), _GLO_THISTLE, Vector3(0, 0, 0.5))
	_box(root, "GloamThistleLeafR", Vector3(0.32, 4.95, 0.59), Vector3(0.5, 0.14, 0.08), _GLO_THISTLE, Vector3(0, 0, -0.5))
	_box(root, "GloamGlyph0", Vector3(0, 2.6, 0.58), Vector3(1.0, 0.14, 0.08), _GLO_GLOW)
	_box(root, "GloamGlyph1", Vector3(0, 3.2, 0.58), Vector3(0.7, 0.14, 0.08), _GLO_GLOW)
	for side in [-1.0, 1.0]:
		var px: float = float(side) * 3.1
		var fx: float = float(side) * 5.1
		_box(root, "GloamPost", Vector3(px, 2.8, -0.8), Vector3(0.34, 5.6, 0.34), _GLO_WOOD, Vector3(0, 0, float(side) * 0.05))
		_box(root, "GloamPostFar", Vector3(fx, 2.2, -0.8), Vector3(0.3, 4.4, 0.3), _GLO_WOOD, Vector3(0, 0, -float(side) * 0.07))
		_box(root, "GloamRailTop", Vector3(float(side) * 4.1, 3.25, -0.8), Vector3(2.1, 0.2, 0.14), _GLO_WOOD)
		_box(root, "GloamRailLow", Vector3(float(side) * 4.1, 2.05, -0.8), Vector3(2.1, 0.2, 0.14), _GLO_WOOD)
	_box(root, "GloamLanternArm", Vector3(3.1, 4.95, -0.3), Vector3(0.14, 0.14, 1.1), _GLO_WOOD)
	_sphere(root, "GloamLantern", Vector3(3.1, 4.65, 0.2), 0.24, _GLO_GLOW)
	_box(root, "GloamStileStep", Vector3(0, 0.7, 1.5), Vector3(2.4, 0.25, 1.0), _GLO_WOOD)
	_box(root, "GloamStileStepLow", Vector3(0, 0.35, 2.1), Vector3(2.4, 0.22, 0.9), _GLO_WOOD)


static func _build_gull_island(root: Node3D, rng: RandomNumberGenerator) -> void:
	# The black basalt survey cairn with its Concord mast and beacon, moor posts
	# and the survey stele facing the landing.
	_cyl(root, "GullBase", Vector3(0, 0.6, 0), 3.6, 4.0, 1.2, _GUL_BASALT)
	_cyl(root, "GullBaseBand", Vector3(0, 1.28, 0), 3.2, 3.4, 0.22, _GUL_STONE)
	var gw: Array = [4.5, 3.9, 3.2, 2.4, 1.6]
	var gd: Array = [4.0, 3.4, 2.8, 2.1, 1.4]
	var gh: Array = [1.15, 1.05, 0.95, 0.85, 0.75]
	var gm: Array = [_GUL_STONE, _GUL_BASALT, _GUL_PALE, _GUL_STONE, _GUL_BASALT]
	var gcy: float = 1.35
	for i in range(gw.size()):
		var h: float = float(gh[i])
		_box(root, "GullCairn%d" % i, Vector3(rng.randf_range(-0.08, 0.08), gcy + h * 0.5, rng.randf_range(-0.08, 0.08)),
			Vector3(float(gw[i]), h, float(gd[i])), gm[i], Vector3(0, rng.randf_range(-0.08, 0.08), 0))
		gcy += h
	_sphere(root, "GullCap", Vector3(0, gcy + 0.22, 0), 0.55, _GUL_PALE, Vector3(1.1, 0.7, 1.0))
	_cyl(root, "GullMast", Vector3(0, gcy + 2.5, 0), 0.09, 0.15, 5.1, _GUL_WOOD)
	_box(root, "GullArmLow", Vector3(0, gcy + 1.95, 0), Vector3(3.4, 0.18, 0.18), _GUL_WOOD)
	_box(root, "GullArmHigh", Vector3(0, gcy + 3.1, 0), Vector3(2.2, 0.16, 0.16), _GUL_WOOD)
	_cyl(root, "GullBeaconCollar", Vector3(0, gcy + 4.9, 0), 0.3, 0.22, 0.2, _GUL_BRONZE)
	_sphere(root, "GullBeacon", Vector3(0, gcy + 5.2, 0), 0.28, _GUL_GLOW)
	_box(root, "GullSurveyPlaque", Vector3(0, 2.55, 1.72), Vector3(1.5, 1.1, 0.16), _GUL_PALE)
	_box(root, "GullSurveyBand", Vector3(0, 2.75, 1.81), Vector3(1.1, 0.14, 0.05), _GUL_GLOW)
	_box(root, "GullSurveyMark", Vector3(0, 2.35, 1.81), Vector3(0.6, 0.22, 0.05), _GUL_BRONZE)
	for side in [-1.0, 1.0]:
		var mx: float = float(side) * 2.9
		_box(root, "GullMoorPost", Vector3(mx, 2.3, 2.0), Vector3(0.32, 4.6, 0.32), _GUL_WOOD, Vector3(0, 0, float(side) * 0.06))
		_cyl(root, "GullMoorCap", Vector3(mx, 4.65, 2.0), 0.22, 0.2, 0.2, _GUL_BRONZE)
		_cyl(root, "GullRope", Vector3(mx, 0.35, 2.65), 0.32, 0.38, 0.2, _GUL_STONE)


static func _build_home_ring(root: Node3D, rng: RandomNumberGenerator) -> void:
	# A named point on the ridgeline band: the saddle gate, a crest cairn and
	# three ridge slabs mark the crossing and face the high shoulder.
	for sx in [-2.4, 2.4]:
		_box(root, "RingPost", Vector3(float(sx), 2.8, 0.0), Vector3(1.0, 5.6, 1.0), _RING_SLATE, Vector3(0, 0, float(sx) * 0.012))
		_box(root, "RingPostFoot", Vector3(float(sx), 0.35, 0.0), Vector3(1.5, 0.7, 1.5), _RING_CREST)
	_box(root, "RingLintel", Vector3(0, 5.9, 0.0), Vector3(6.0, 0.8, 1.2), _RING_SLATE)
	_box(root, "RingLintelBand", Vector3(0, 5.9, 0.62), Vector3(4.2, 0.3, 0.1), _RING_GLOW)
	_prism(root, "RingCrest", Vector3(0, 6.75, 0.0), Vector3(2.4, 1.0, 1.2), _RING_CREST)
	var cw: Array = [1.7, 1.35, 1.05, 0.78, 0.52]
	var cy: float = 0.0
	for i in range(cw.size()):
		var hh: float = 0.36
		_box(root, "RingCairn%d" % i, Vector3(-3.3 + rng.randf_range(-0.05, 0.05), cy + hh * 0.5, 1.4), Vector3(float(cw[i]), hh, float(cw[i]) * 0.9), _RING_CREST if i % 2 == 0 else _RING_SLATE, Vector3(0, rng.randf_range(-0.18, 0.18), 0))
		cy += hh
	for i in range(3):
		var rx: float = 3.6 + 0.5 * float(i)
		_box(root, "RingRidge%d" % i, Vector3(rx, 0.9 + 0.25 * float(i), -0.8 - 0.4 * float(i)), Vector3(0.9, 1.8 + 0.5 * float(i), 1.4), _RING_SLATE, Vector3(0.1 * float(i), 0.4 * float(i), -0.12))
	_box(root, "RingHeatherL", Vector3(-3.0, 0.25, -1.4), Vector3(1.8, 0.5, 1.1), _RING_HEATHER)
	_box(root, "RingHeatherR", Vector3(2.9, 0.25, 1.5), Vector3(1.6, 0.5, 1.0), _RING_HEATHER)
	_box(root, "RingStep", Vector3(0, 0.2, 0.9), Vector3(2.6, 0.4, 0.8), _RING_CREST)


static func _build_deep_root(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# The Deep Root's seat at the Root Camp: a root arch over a basalt plinth,
	# a glowing heart, leaning root braces and shell slabs.
	_box(root, "RootPlinth", Vector3(0, 0.3, 0), Vector3(7.2, 0.6, 4.4), _ROOT_STONE)
	_box(root, "RootPlinthTop", Vector3(0, 0.66, 0), Vector3(6.4, 0.14, 3.6), _ROOT_BARK_DARK)
	for sx in [-2.7, 2.7]:
		_box(root, "RootPost", Vector3(float(sx), 3.9, 0.0), Vector3(1.1, 6.6, 1.3), _ROOT_BARK, Vector3(0, 0, -0.07 * signf(float(sx))))
		_box(root, "RootFoot", Vector3(float(sx), 0.95, 0.0), Vector3(1.8, 0.7, 1.9), _ROOT_STONE)
	_box(root, "RootArchL", Vector3(-1.1, 7.05, 0), Vector3(3.8, 0.85, 1.2), _ROOT_BARK_DARK, Vector3(0, 0, -0.42))
	_box(root, "RootArchR", Vector3(1.1, 7.05, 0), Vector3(3.8, 0.85, 1.2), _ROOT_BARK_DARK, Vector3(0, 0, 0.42))
	_box(root, "RootKeystone", Vector3(0, 7.85, 0), Vector3(1.8, 1.0, 1.5), _ROOT_BARK)
	_sphere(root, "RootHeart", Vector3(0, 3.2, 0.0), 0.85, _ROOT_GLOW, Vector3(1.0, 1.35, 1.0))
	_prism(root, "RootHeartSpire", Vector3(0, 4.75, 0), Vector3(0.9, 1.6, 0.9), _ROOT_GLOW)
	_box(root, "RootTendrilL", Vector3(-3.7, 0.55, 0.6), Vector3(1.6, 0.35, 0.55), _ROOT_BARK_DARK, Vector3(0, 0.35, 0.1))
	_box(root, "RootTendrilR", Vector3(3.7, 0.55, -0.5), Vector3(1.6, 0.35, 0.55), _ROOT_BARK_DARK, Vector3(0, -0.3, -0.1))
	_box(root, "RootSlabL", Vector3(-2.0, 1.55, -1.4), Vector3(1.1, 2.5, 0.8), _ROOT_STONE, Vector3(0.08, 0.3, 0.1))
	_box(root, "RootSlabR", Vector3(2.1, 1.35, 1.4), Vector3(1.0, 2.1, 0.8), _ROOT_STONE, Vector3(-0.1, -0.4, -0.08))
	_box(root, "RootGlowVein", Vector3(0, 1.1, 1.02), Vector3(2.2, 0.26, 0.12), _ROOT_GLOW)


static func _build_high_tarn(root: Node3D, rng: RandomNumberGenerator) -> void:
	# The snowmelt basin: a dark snow-capped rim, a six-layer ash cairn, the
	# Stair Keeper's ember stone, a kerbed melt channel and side stair blocks.
	var rim: Array = [[-4.0, 0.8, -0.6], [-2.6, 1.0, -2.6], [0.0, 1.1, -3.2], [2.6, 1.0, -2.6], [4.0, 0.8, -0.6]]
	for i in range(rim.size()):
		var rp: Array = rim[i]
		var rx: float = float(rp[0])
		var ry: float = float(rp[1])
		var rz: float = float(rp[2])
		_box(root, "TarnRim%d" % i, Vector3(rx, ry, rz), Vector3(1.6, ry * 2.0, 1.3), _TARN_BLACK)
		_box(root, "TarnRimSnow%d" % i, Vector3(rx, ry * 2.0 + 0.08, rz), Vector3(1.55, 0.16, 1.25), _TARN_SNOW)
	var tw: Array = [4.4, 3.7, 3.0, 2.4, 1.8, 1.25]
	var td: Array = [3.8, 3.2, 2.6, 2.1, 1.6, 1.15]
	var th: Array = [1.5, 1.35, 1.25, 1.15, 1.0, 0.9]
	var tm: Array = [_TARN_BLACK, _TARN_ASH, _TARN_BLACK, _TARN_ASH, _TARN_BLACK, _TARN_ASH]
	var tcy: float = 0.0
	for i in range(tw.size()):
		var hh: float = float(th[i])
		_box(root, "TarnLayer%d" % i, Vector3(rng.randf_range(-0.06, 0.06), tcy + hh * 0.5, rng.randf_range(-0.06, 0.06)),
			Vector3(float(tw[i]), hh, float(td[i])), tm[i], Vector3(0, rng.randf_range(-0.06, 0.06), 0))
		tcy += hh
	_sphere(root, "TarnSnowCap", Vector3(0, tcy + 0.28, 0), 0.7, _TARN_SNOW, Vector3(1.15, 0.7, 1.05))
	_box(root, "TarnMarker", Vector3(-3.5, 4.2, 0.0), Vector3(1.3, 8.2, 1.15), _TARN_BLACK)
	_box(root, "TarnMarkerBand0", Vector3(-3.5, 2.2, 0.0), Vector3(1.42, 0.18, 1.27), _TARN_ASH)
	_box(root, "TarnMarkerBand1", Vector3(-3.5, 5.8, 0.0), Vector3(1.42, 0.18, 1.27), _TARN_ASH)
	_box(root, "TarnMarkerEmber", Vector3(-3.5, 4.1, 0.62), Vector3(0.55, 0.75, 0.1), _TARN_GLOW)
	_prism(root, "TarnMarkerCap", Vector3(-3.5, 8.7, 0.0), Vector3(1.8, 1.0, 1.5), _TARN_SNOW)
	_sphere(root, "TarnSnow0", Vector3(1.4, 1.55, 0.4), 0.5, _TARN_SNOW, Vector3(1.2, 0.35, 1.0))
	_sphere(root, "TarnSnow1", Vector3(-1.3, 2.9, 0.6), 0.48, _TARN_SNOW, Vector3(1.2, 0.35, 1.0))
	_sphere(root, "TarnSnow2", Vector3(1.0, 4.15, 0.3), 0.44, _TARN_SNOW, Vector3(1.1, 0.35, 0.95))
	_box(root, "TarnKerbL", Vector3(-0.85, 0.2, 3.7), Vector3(0.3, 0.4, 3.4), _TARN_BLACK)
	_box(root, "TarnKerbR", Vector3(0.85, 0.2, 3.7), Vector3(0.3, 0.4, 3.4), _TARN_BLACK)
	_box(root, "TarnMelt", Vector3(0, 0.24, 3.7), Vector3(1.15, 0.12, 3.1), _TARN_WATER)
	_box(root, "TarnSpillLip", Vector3(0, 0.32, 5.35), Vector3(2.0, 0.26, 0.4), _TARN_ASH)
	_box(root, "TarnStep0", Vector3(3.2, 0.25, 1.4), Vector3(1.7, 0.5, 1.1), _TARN_BLACK)
	_box(root, "TarnStep1", Vector3(2.9, 0.65, 1.0), Vector3(1.5, 0.6, 1.1), _TARN_ASH)
	_box(root, "TarnStep2", Vector3(2.6, 1.05, 0.6), Vector3(1.3, 0.7, 1.1), _TARN_BLACK)
	_box(root, "TarnFootL", Vector3(-2.8, 0.35, 2.0), Vector3(1.3, 0.7, 1.0), _TARN_BLACK)
	_box(root, "TarnFootSnowL", Vector3(-2.8, 0.74, 2.0), Vector3(1.25, 0.1, 0.95), _TARN_SNOW)


static func _build_sundered_strait(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# The strait's tide beacon: a timber deck on four pilings above the channel,
	# broken keel ribs at the base, a chart table, a ladder and a lamp mast.
	for sx in [-2.0, 2.0]:
		for sz in [-1.5, 1.5]:
			_box(root, "StraitPiling", Vector3(float(sx), 3.2, float(sz)), Vector3(0.42, 6.4, 0.42), _STR_TIMBER_DARK, Vector3(0, 0, float(sx) * 0.015))
	_box(root, "StraitBraceX0", Vector3(0, 2.1, 1.5), Vector3(4.6, 0.2, 0.22), _STR_TIMBER)
	_box(root, "StraitBraceX1", Vector3(0, 2.1, -1.5), Vector3(4.6, 0.2, 0.22), _STR_TIMBER)
	_box(root, "StraitBraceZ0", Vector3(2.0, 3.5, 0), Vector3(0.22, 0.2, 3.4), _STR_TIMBER)
	_box(root, "StraitBraceZ1", Vector3(-2.0, 3.5, 0), Vector3(0.22, 0.2, 3.4), _STR_TIMBER)
	_box(root, "StraitDeck", Vector3(0, 6.6, 0), Vector3(5.6, 0.32, 4.6), _STR_TIMBER)
	_box(root, "StraitDeckEdge", Vector3(0, 6.77, 0), Vector3(5.8, 0.1, 4.8), _STR_PALE)
	_box(root, "StraitRib0", Vector3(-2.5, 2.4, 0.3), Vector3(0.22, 4.8, 0.32), _STR_TIMBER_DARK, Vector3(0, 0.2, 0.16))
	_box(root, "StraitRib1", Vector3(2.45, 2.1, -0.3), Vector3(0.2, 4.2, 0.3), _STR_TIMBER_DARK, Vector3(0, -0.3, -0.2))
	_box(root, "StraitRib2", Vector3(0.1, 1.8, -2.15), Vector3(0.2, 3.6, 0.3), _STR_TIMBER_DARK, Vector3(0.22, 0.1, 0))
	_box(root, "StraitChartTable", Vector3(-1.4, 7.05, 0.9), Vector3(1.6, 0.5, 1.0), _STR_PALE)
	_box(root, "StraitChartTop", Vector3(-1.4, 7.32, 0.9), Vector3(1.8, 0.12, 1.2), _STR_TEAL)
	_cyl(root, "StraitMast", Vector3(0, 9.7, -0.6), 0.11, 0.17, 5.9, _STR_TIMBER_DARK)
	_box(root, "StraitArm", Vector3(0, 11.0, -0.6), Vector3(2.8, 0.18, 0.18), _STR_TIMBER_DARK)
	_box(root, "StraitMarkL", Vector3(-1.25, 10.5, -0.6), Vector3(0.28, 0.85, 0.12), _STR_TEAL)
	_box(root, "StraitMarkR", Vector3(1.25, 10.5, -0.6), Vector3(0.28, 0.85, 0.12), _STR_TEAL)
	_sphere(root, "StraitLantern", Vector3(0, 12.75, -0.6), 0.35, _STR_GLOW)
	_cyl(root, "StraitLanternCap", Vector3(0, 13.1, -0.6), 0.16, 0.4, 0.22, _STR_TIMBER_DARK)
	for i in range(5):
		_box(root, "StraitRung%d" % i, Vector3(2.52, 1.0 + 1.25 * float(i), 2.05), Vector3(0.75, 0.15, 0.16), _STR_TIMBER)
	_box(root, "StraitLadderRailL", Vector3(2.15, 3.5, 2.05), Vector3(0.12, 6.6, 0.12), _STR_TIMBER_DARK)
	_box(root, "StraitLadderRailR", Vector3(2.9, 3.5, 2.05), Vector3(0.12, 6.6, 0.12), _STR_TIMBER_DARK)


static func _build_novo_concord(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# The Concord waterfront: a stone quay with the ledger monolith, a blue
	# banner mast, bronze-bound bollards and cargo at the pier head.
	_box(root, "ConcordQuay", Vector3(0, 0.4, 0), Vector3(6.0, 0.8, 5.0), _CON_STONE)
	_box(root, "ConcordQuayEdge", Vector3(0, 0.86, 0), Vector3(6.4, 0.12, 5.4), _CON_DARK)
	_box(root, "ConcordStep", Vector3(0, 0.16, 3.2), Vector3(4.4, 0.32, 1.6), _CON_DARK)
	_box(root, "ConcordLedger", Vector3(0, 3.8, 0), Vector3(1.8, 6.2, 1.2), _CON_STONE)
	_box(root, "ConcordLedgerL", Vector3(-0.93, 3.8, 0), Vector3(0.14, 6.2, 1.28), _CON_DARK)
	_box(root, "ConcordLedgerR", Vector3(0.93, 3.8, 0), Vector3(0.14, 6.2, 1.28), _CON_DARK)
	_box(root, "ConcordBand0", Vector3(0, 2.2, 0.62), Vector3(1.35, 0.18, 0.08), _CON_BRONZE)
	_box(root, "ConcordBand1", Vector3(0, 5.2, 0.62), Vector3(1.35, 0.18, 0.08), _CON_BRONZE)
	_box(root, "ConcordGlyph", Vector3(0, 3.7, 0.62), Vector3(1.0, 1.5, 0.08), _CON_GLOW)
	_box(root, "ConcordGlyphBar", Vector3(0, 3.7, 0.68), Vector3(0.16, 1.5, 0.06), _CON_DARK)
	_prism(root, "ConcordCap", Vector3(0, 7.5, 0), Vector3(2.4, 1.1, 1.6), _CON_DARK)
	_sphere(root, "ConcordFinial", Vector3(0, 8.25, 0), 0.3, _CON_BRONZE)
	_cyl(root, "ConcordMast", Vector3(-2.5, 5.2, -1.5), 0.12, 0.16, 9.0, _CON_WOOD)
	_sphere(root, "ConcordMastFinial", Vector3(-2.5, 9.8, -1.5), 0.18, _CON_BRONZE)
	_box(root, "ConcordArm", Vector3(-1.9, 8.8, -1.5), Vector3(1.5, 0.16, 0.16), _CON_WOOD)
	_box(root, "ConcordBanner", Vector3(-1.25, 7.55, -1.5), Vector3(0.95, 2.2, 0.08), _CON_BANNER)
	_box(root, "ConcordBannerStripe", Vector3(-1.25, 8.2, -1.43), Vector3(0.68, 0.18, 0.05), _CON_BRONZE)
	_box(root, "ConcordBannerTail", Vector3(-1.25, 6.35, -1.5), Vector3(0.32, 0.4, 0.05), _CON_BANNER, Vector3(0, 0, 0.2))
	for side in [-1.0, 1.0]:
		var bx: float = float(side) * 2.55
		_cyl(root, "ConcordBollard", Vector3(bx, 1.25, 2.1), 0.26, 0.32, 1.7, _CON_DARK)
		_sphere(root, "ConcordBollardCap", Vector3(bx, 2.14, 2.1), 0.28, _CON_BRONZE)
	_box(root, "ConcordCrate0", Vector3(2.1, 1.25, -1.7), Vector3(1.2, 0.9, 1.1), _CON_WOOD)
	_box(root, "ConcordCrate1", Vector3(2.2, 2.05, -1.65), Vector3(0.95, 0.7, 0.9), _CON_WOOD)
	_box(root, "ConcordCrateBand", Vector3(2.2, 2.05, -1.65), Vector3(1.0, 0.12, 0.95), _CON_BRONZE)


static func _build_nexus_central(root: Node3D, _rng: RandomNumberGenerator) -> void:
	# The old-world gantry gate: two copper-banded pylons, a lit lintel, dormant
	# machine wheel behind, threshold steps and hanging lamps at the capital.
	for side in [-1.0, 1.0]:
		var px: float = float(side) * 2.4
		_box(root, "NexusFooting", Vector3(px, 0.45, 0), Vector3(1.9, 0.9, 2.0), _NEX_PALE)
		_box(root, "NexusPylon", Vector3(px, 3.8, 0), Vector3(1.35, 6.8, 1.5), _NEX_METAL)
		_box(root, "NexusPylonSeam", Vector3(px, 3.8, 0.77), Vector3(0.5, 5.6, 0.08), _NEX_DARK)
		_box(root, "NexusPylonBand0", Vector3(px, 2.6, 0), Vector3(1.45, 0.22, 1.6), _NEX_COPPER)
		_box(root, "NexusPylonBand1", Vector3(px, 5.2, 0), Vector3(1.45, 0.22, 1.6), _NEX_COPPER)
		_cyl(root, "NexusLamp", Vector3(float(side) * 1.55, 6.25, 0.75), 0.2, 0.24, 0.5, _NEX_AMBER)
		_box(root, "NexusLampArm", Vector3(float(side) * 1.9, 6.55, 0.4), Vector3(0.75, 0.14, 0.75), _NEX_DARK)
	_box(root, "NexusLintel", Vector3(0, 7.45, 0), Vector3(6.6, 0.8, 1.5), _NEX_METAL)
	_box(root, "NexusConduit", Vector3(0, 7.45, 0.78), Vector3(4.4, 0.18, 0.08), _NEX_GLOW)
	_box(root, "NexusCrown", Vector3(0, 8.15, 0), Vector3(4.6, 0.55, 1.05), _NEX_DARK)
	_box(root, "NexusCrownGlow", Vector3(0, 8.15, 0.56), Vector3(3.1, 0.12, 0.06), _NEX_AMBER)
	for side in [-1.0, 1.0]:
		_cyl(root, "NexusPipe", Vector3(float(side) * 1.15, 3.3, 0.65), 0.12, 0.12, 6.6, _NEX_COPPER)
		_cyl(root, "NexusPipeElbow", Vector3(float(side) * 1.15, 6.6, 0.2), 0.13, 0.13, 0.5, _NEX_COPPER, Vector3(PI / 2.0, 0, 0))
	_cyl(root, "NexusWheel", Vector3(0, 4.6, -1.75), 1.75, 1.75, 0.28, _NEX_METAL, Vector3(PI / 2.0, 0, 0))
	_cyl(root, "NexusWheelHub", Vector3(0, 4.6, -1.58), 0.55, 0.55, 0.18, _NEX_COPPER, Vector3(PI / 2.0, 0, 0))
	_box(root, "NexusWheelSpoke", Vector3(0, 4.6, -1.58), Vector3(3.0, 0.2, 0.16), _NEX_DARK)
	_box(root, "NexusStep0", Vector3(0, 0.2, 2.2), Vector3(5.0, 0.4, 1.8), _NEX_PALE)
	_box(root, "NexusStep1", Vector3(0, 0.55, 1.4), Vector3(4.4, 0.3, 1.4), _NEX_METAL)
	_box(root, "NexusThreshold", Vector3(0, 0.9, 0.8), Vector3(4.0, 0.16, 0.7), _NEX_GLOW)
	_box(root, "NexusCrate", Vector3(3.3, 0.6, 1.8), Vector3(1.2, 1.2, 1.1), _NEX_PALE)
	_box(root, "NexusCrateBand", Vector3(3.3, 0.9, 1.8), Vector3(1.25, 0.18, 1.15), _NEX_COPPER)
	_cyl(root, "NexusPost", Vector3(-3.4, 1.6, 2.0), 0.24, 0.3, 3.2, _NEX_METAL)
	_sphere(root, "NexusPostCap", Vector3(-3.4, 3.25, 2.0), 0.26, _NEX_GLOW)


# -- terrain-conforming helpers ------------------------------------------------
# A local ground callable: metres relative to the landmark seat (local 0).
static func _ground_fn(site_dir: Vector3, frame: Basis, planet_radius: float, site_gh: float, ground_h_at: Callable) -> Callable:
	if not ground_h_at.is_valid():
		return func(_x: float, _z: float) -> float:
			return 0.0
	return func(x: float, z: float) -> float:
		var wd: Vector3 = (site_dir * planet_radius + frame.x * x + frame.z * z).normalized()
		return float(ground_h_at.call(wd)) - site_gh


## A box basis whose +Y follows the local slope, yawed by `yaw`.
static func _ground_basis(g: Callable, x: float, z: float, yaw: float) -> Basis:
	var e: float = 0.45
	var hx: float = float(g.call(x + e, z)) - float(g.call(x - e, z))
	var hz: float = float(g.call(x, z + e)) - float(g.call(x, z - e))
	var n: Vector3 = Vector3(-hx / (2.0 * e), 1.0, -hz / (2.0 * e)).normalized()
	var yaw_b := Basis(Vector3.UP, yaw)
	var x0: Vector3 = yaw_b * Vector3.RIGHT
	var bx: Vector3 = (x0 - n * x0.dot(n)).normalized()
	var bz: Vector3 = bx.cross(n).normalized()
	return Basis(bx, n, bz)


static func _box_on_ground(parent: Node3D, g: Callable, x: float, z: float, size: Vector3,
		mat: Material, yaw: float = 0.0, embed: float = 0.15) -> MeshInstance3D:
	var gy: float = float(g.call(x, z))
	var mi: MeshInstance3D = _box(parent, "", Vector3.ZERO, size, mat)
	mi.position = Vector3(x, gy + size.y * 0.5 - embed, z)
	mi.basis = _ground_basis(g, x, z, yaw)
	return mi


## A terrain-conforming stone/earth apron: a grid top following local ground
## plus a skirt that runs below the ground on every edge, so no corner can
## hover over a slope (the round-30 pasted ledge).
static func _conform_shell(root: Node3D, g: Callable, x0: float, x1: float, z0: float, z1: float,
		nx: int, nz: int, top_raise: float, skirt: float, top_mat: Material, edge_mat: Material,
		rng: RandomNumberGenerator) -> void:
	var pts: Array = []
	for iz in range(nz + 1):
		var row: Array = []
		var z: float = lerpf(z0, z1, float(iz) / float(nz))
		for ix in range(nx + 1):
			var x: float = lerpf(x0, x1, float(ix) / float(nx))
			var y: float = float(g.call(x, z)) + top_raise + rng.randf_range(-0.035, 0.035)
			row.append(Vector3(x, y, z))
		pts.append(row)
	var top_st := SurfaceTool.new()
	top_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(nz):
		for ix in range(nx):
			var a: Vector3 = pts[iz][ix]
			var b: Vector3 = pts[iz][ix + 1]
			var c: Vector3 = pts[iz + 1][ix]
			var d: Vector3 = pts[iz + 1][ix + 1]
			for v in [a, c, b, b, c, d]:
				top_st.set_normal(Vector3.UP)
				top_st.add_vertex(v as Vector3)
	var top_mesh: ArrayMesh = top_st.commit()
	var top_mi := MeshInstance3D.new()
	top_mi.mesh = top_mesh
	top_mi.material_override = top_mat
	root.add_child(top_mi)
	var edge_st := SurfaceTool.new()
	edge_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ix in range(nx):
		_skirt_quad(edge_st, g, pts[0][ix], pts[0][ix + 1], Vector3(0, 0, -1), skirt)
		_skirt_quad(edge_st, g, pts[nz][ix + 1], pts[nz][ix], Vector3(0, 0, 1), skirt)
	for iz in range(nz):
		_skirt_quad(edge_st, g, pts[iz + 1][0], pts[iz][0], Vector3(-1, 0, 0), skirt)
		_skirt_quad(edge_st, g, pts[iz][nx], pts[iz + 1][nx], Vector3(1, 0, 0), skirt)
	var edge_mesh: ArrayMesh = edge_st.commit()
	var edge_mi := MeshInstance3D.new()
	edge_mi.mesh = edge_mesh
	edge_mi.material_override = edge_mat
	root.add_child(edge_mi)


static func _skirt_quad(st: SurfaceTool, g: Callable, a: Vector3, b: Vector3, normal: Vector3, skirt: float) -> void:
	var a2 := Vector3(a.x, float(g.call(a.x, a.z)) - skirt, a.z)
	var b2 := Vector3(b.x, float(g.call(b.x, b.z)) - skirt, b.z)
	for v in [a, a2, b, b, a2, b2]:
		st.set_normal(normal)
		st.add_vertex(v as Vector3)


## Soft vertex-alpha contact shadow that follows the ground (or the pond
## surface, when `floor_y` is set) under a landmark footprint.
static func _contact_shadow(root: Node3D, g: Callable, cx: float, cz: float, hx: float, hz: float,
		mat: Material, strength: float, floor_y: float, nx: int, nz: int) -> void:
	var pts: Array = []
	for iz in range(nz + 1):
		var row: Array = []
		var tz: float = float(iz) / float(nz)
		var z: float = cz + lerpf(-hz, hz, tz)
		for ix in range(nx + 1):
			var tx: float = float(ix) / float(nx)
			var x: float = cx + lerpf(-hx, hx, tx)
			var gy: float = float(g.call(x, z)) + 0.035
			if floor_y > -50.0:
				gy = maxf(gy, floor_y + 0.025)
			var r: float = sqrt((x - cx) * (x - cx) / (hx * hx) + (z - cz) * (z - cz) / (hz * hz))
			row.append([Vector3(x, gy, z), r])
		pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(nz):
		for ix in range(nx):
			var a: Array = pts[iz][ix]
			var b: Array = pts[iz][ix + 1]
			var c: Array = pts[iz + 1][ix]
			var d: Array = pts[iz + 1][ix + 1]
			for v in [a, c, b, b, c, d]:
				var vv: Array = v
				var alpha: float = strength * (1.0 - smoothstep(0.55, 1.02, float(vv[1])))
				st.set_color(Color(0.008, 0.007, 0.006, alpha))
				st.set_normal(Vector3.UP)
				st.add_vertex(vv[0] as Vector3)
	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


# -- primitive helpers ---------------------------------------------------------
# `_pname` is the piece label (documentation only): leaves are NOT named, so a
# NAMED node stays reserved for real reference handles and DressMerge folds
# these parts per material.
static func _box(parent: Node3D, _pname: String, pos: Vector3, size: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, _pname: String, pos: Vector3, top_radius: float, bottom_radius: float,
		height: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _sphere(parent: Node3D, _pname: String, pos: Vector3, radius: float, mat: Material,
		scale_v: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	parent.add_child(mi)
	return mi


static func _prism(parent: Node3D, _pname: String, pos: Vector3, size: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _make_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


static func _make_stone_shader() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = STONE_SHADER
	return m


static func _make_shell_mat(c: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = _make_mat(c)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _make_shadow() -> ShaderMaterial:
	# Explicit vertex-alpha shader: the StandardMaterial3D vertex-color path
	# did not carry the alpha per vertex reliably and the swamp shadow drew
	# as a pale rectangular patch on the pond. Unshaded, depth-write off.
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;\nvarying vec4 v_col;\nvoid vertex() { v_col = COLOR; }\nvoid fragment() { ALBEDO = v_col.rgb; ALPHA = v_col.a; }\n"
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


static func _make_glow(c: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m
