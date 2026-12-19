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
## a named MeshInstance3D primitive with a StandardMaterial3D from the kind's
## authored palette; no external textures. Pivot law: origin at the base,
## +Y is the radial up at `dir`, 1 unit = 1 m. Deterministic from `seed_i`.
##
## The placement door (`place_landmarks`) is separable from the world scene:
## it takes the landmark rows, keeps `world_id == "main"` rows whose id is
## `landmark_biome_<kind>` with a KNOWN kind, and builds one structure at each
## row's own dir. Unknown kinds and other worlds are skipped quietly.
extends RefCounted

const PropCollider = preload("res://entities/prop_collider.gd")

const PREFIX: String = "landmark_biome_"

## The kinds this builder owns, in atlas order. The slug is the landmark id
## with `PREFIX` stripped; an unknown slug is refused, never guessed.
const KINDS: Array[String] = [
	"badlands_arch",
	"jungle_shrine",
	"taiga_stela",
	"savanna_totem",
	"tundra_cairn",
]

## One warning per unknown kind (a world boot asks once per atlas row).
static var _warned: Dictionary = {}

# -- palettes ----------------------------------------------------------------
# Badlands: rust rock, ochre sand, shadow strata, pale caprock.
static var _BAD_ROCK: StandardMaterial3D = _make_mat(Color(0.62, 0.30, 0.20))
static var _BAD_SAND: StandardMaterial3D = _make_mat(Color(0.78, 0.55, 0.34))
static var _BAD_DARK: StandardMaterial3D = _make_mat(Color(0.38, 0.20, 0.15))
static var _BAD_PALE: StandardMaterial3D = _make_mat(Color(0.86, 0.72, 0.50))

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


## The kind slug a landmark id names, or "" when the id is not a biome
## landmark or names a kind this builder does not own.
static func kind_for_landmark(id: String) -> String:
	if not id.begins_with(PREFIX):
		return ""
	var slug: String = id.substr(PREFIX.length())
	if not KINDS.has(slug):
		return ""
	return slug


## The palette of one kind (its distinct authored materials), [] for unknown.
static func palette(kind: String) -> Array:
	match kind:
		"badlands_arch":
			return [_BAD_ROCK, _BAD_SAND, _BAD_DARK, _BAD_PALE]
		"jungle_shrine":
			return [_JUN_STONE, _JUN_MOSS, _JUN_DARK, _JUN_GOLD, _JUN_VINE, _JUN_GLOW]
		"taiga_stela":
			return [_TAI_STONE, _TAI_FROST, _TAI_MOSS, _TAI_DARK, _TAI_RUNE]
		"savanna_totem":
			return [_SAV_WOOD, _SAV_WOOD_DARK, _SAV_OCHRE, _SAV_RED, _SAV_TEAL, _SAV_GOLD, _SAV_SUN]
		"tundra_cairn":
			return [_TUN_STONE, _TUN_PALE, _TUN_DARK, _TUN_LICHEN, _TUN_WOOD, _TUN_GLOW]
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
	return 0


## Build one biome landmark at `dir`.
##
## `ground_lift` is the renderer's drawn-surface lift (the clipmap's TILE_LIFT)
## and `ground_h` is the ground height at `dir` (the same lift the monoliths
## ride), so the base stands on the DRAWN surface, not under it. Returns the
## built Node3D, or null for an unknown kind / empty dir (logged once).
static func build(parent: Node3D, kind: String, planet_radius: float, ground_lift: float,
		dir: Vector3, ground_h: float, seed_i: int) -> Node3D:
	if parent == null:
		return null
	if not KINDS.has(kind):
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
	match kind:
		"badlands_arch":
			_build_badlands_arch(node, rng)
		"jungle_shrine":
			_build_jungle_shrine(node, rng)
		"taiga_stela":
			_build_taiga_stela(node, rng)
		"savanna_totem":
			_build_savanna_totem(node, rng)
		"tundra_cairn":
			_build_tundra_cairn(node, rng)
	PropCollider.attach(node)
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
		var d: Variant = _row_dir(row)
		if not (d is Vector3):
			continue
		var dir: Vector3 = d as Vector3
		if dir.length_squared() < 0.000001:
			continue
		dir = dir.normalized()
		var gh: float = 0.0
		if ground_h_at.is_valid():
			gh = float(ground_h_at.call(dir))
		var s: int = seed_base + seed_for_kind(kind)
		var node: Node3D = build(parent, kind, planet_radius, ground_lift, dir, gh, s)
		if node == null:
			continue
		node.name = id
		out[id] = node
	return out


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


# -- badlands_arch ------------------------------------------------------------
static func _build_badlands_arch(root: Node3D, rng: RandomNumberGenerator) -> void:
	_box(root, "ArchLedge", Vector3(0, 0.35, 0), Vector3(9.4, 0.7, 5.6), _BAD_SAND)
	_box(root, "ArchLedgeTrim", Vector3(0, 0.78, 0), Vector3(8.6, 0.16, 4.8), _BAD_DARK)
	# Left pillar: taller, six strata.
	var lw: Array = [2.8, 2.6, 2.4, 2.1, 1.8, 1.5]
	var ld: Array = [2.6, 2.4, 2.2, 2.0, 1.8, 1.5]
	var lh: Array = [1.7, 1.6, 1.5, 1.4, 1.3, 1.2]
	var lm: Array = [_BAD_ROCK, _BAD_DARK, _BAD_SAND, _BAD_ROCK, _BAD_DARK, _BAD_PALE]
	var cy: float = 0.86
	for i in range(lw.size()):
		var h: float = float(lh[i])
		var jx: float = rng.randf_range(-0.09, 0.09)
		var jz: float = rng.randf_range(-0.08, 0.08)
		_box(root, "ArchStrataL%d" % i, Vector3(-3.1 + jx, cy + h * 0.5, jz),
			Vector3(float(lw[i]), h, float(ld[i])), lm[i], Vector3(0, rng.randf_range(-0.06, 0.06), 0))
		cy += h
	# Right pillar: shorter, five strata.
	var rw: Array = [2.5, 2.3, 2.1, 1.8, 1.5]
	var rd: Array = [2.4, 2.2, 2.0, 1.8, 1.5]
	var rh: Array = [1.6, 1.5, 1.4, 1.2, 1.0]
	var rm: Array = [_BAD_ROCK, _BAD_SAND, _BAD_DARK, _BAD_ROCK, _BAD_PALE]
	var ry: float = 0.86
	for i in range(rw.size()):
		var h2: float = float(rh[i])
		var jx2: float = rng.randf_range(-0.09, 0.09)
		var jz2: float = rng.randf_range(-0.08, 0.08)
		_box(root, "ArchStrataR%d" % i, Vector3(3.1 + jx2, ry + h2 * 0.5, jz2),
			Vector3(float(rw[i]), h2, float(rd[i])), rm[i], Vector3(0, rng.randf_range(-0.06, 0.06), 0))
		ry += h2
	# The broken span: three weathered slabs bridging the two pillars.
	_box(root, "ArchSpanL", Vector3(-1.6, 8.95, 0), Vector3(2.4, 0.85, 2.0), _BAD_ROCK, Vector3(0, 0, -0.28))
	_box(root, "ArchKeystone", Vector3(0, 8.35, 0), Vector3(2.2, 0.9, 1.9), _BAD_PALE, Vector3(0, 0, -0.14))
	_box(root, "ArchSpanR", Vector3(1.55, 7.5, 0), Vector3(2.2, 0.8, 1.8), _BAD_SAND, Vector3(0, 0, 0.18))
	# Hoodoo spires crowning each pillar.
	_cyl(root, "HoodooLNeck", Vector3(-3.1, 10.12, 0), 0.95, 0.55, 1.12, _BAD_ROCK)
	_sphere(root, "HoodooLCap", Vector3(-3.1, 10.86, 0), 0.52, _BAD_PALE, Vector3(1.0, 0.86, 1.0))
	_cyl(root, "HoodooRNeck", Vector3(3.1, 8.0, 0), 0.82, 0.42, 0.88, _BAD_ROCK)
	_sphere(root, "HoodooRCap", Vector3(3.1, 8.58, 0), 0.42, _BAD_PALE, Vector3(1.0, 0.86, 1.0))
	# Fallen slabs and rubble around the base (readable from a distance).
	_box(root, "ArchFallenSlab", Vector3(1.4, 0.5, 3.7), Vector3(3.8, 0.55, 1.7), _BAD_ROCK, Vector3(0.12, 0.35, 0.18))
	_box(root, "ArchFallenSlab2", Vector3(-2.6, 0.42, 3.3), Vector3(1.8, 0.45, 1.2), _BAD_DARK, Vector3(0.05, -0.4, 0.1))
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0 + 0.6 + rng.randf_range(-0.2, 0.2)
		var rad: float = 4.2 + rng.randf_range(-0.4, 0.6)
		_box(root, "ArchRubble%d" % i, Vector3(cos(ang) * rad, 0.28, sin(ang) * rad),
			Vector3(0.85, 0.5, 0.72), _BAD_SAND if i % 2 == 0 else _BAD_ROCK,
			Vector3(0, ang, rng.randf_range(-0.12, 0.12)))


# -- jungle_shrine -------------------------------------------------------------
static func _build_jungle_shrine(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Stepped pyramid: four tiers, each with a moss lip.
	var tw: Array = [8.6, 6.8, 5.0, 3.4]
	var th: Array = [1.3, 1.4, 1.3, 1.2]
	var ty: Array = [0.65, 2.0, 3.35, 4.6]
	var tm: Array = [_JUN_DARK, _JUN_STONE, _JUN_STONE, _JUN_DARK]
	for i in range(tw.size()):
		var w: float = float(tw[i])
		_box(root, "ShrineTier%d" % i, Vector3(0, float(ty[i]), 0), Vector3(w, float(th[i]), w), tm[i])
		var lip: float = float(ty[i]) + float(th[i]) * 0.5
		_box(root, "ShrineMoss%d" % i, Vector3(0, lip + 0.07, 0), Vector3(w + 0.24, 0.14, w + 0.24), _JUN_MOSS)
	# Sanctum on the summit tier.
	_box(root, "ShrineSanctum", Vector3(0, 6.4, 0), Vector3(2.7, 2.1, 2.7), _JUN_STONE)
	_box(root, "ShrineDoor", Vector3(0, 6.2, 1.36), Vector3(1.0, 1.5, 0.08), _JUN_GLOW)
	_box(root, "ShrineDoorL", Vector3(-0.62, 6.2, 1.37), Vector3(0.2, 1.7, 0.1), _JUN_GOLD)
	_box(root, "ShrineDoorR", Vector3(0.62, 6.2, 1.37), Vector3(0.2, 1.7, 0.1), _JUN_GOLD)
	_box(root, "ShrineDoorLintel", Vector3(0, 7.1, 1.37), Vector3(1.5, 0.22, 0.12), _JUN_GOLD)
	# Gable roof, ridge cap, gilt finial and spire.
	_prism(root, "ShrineRoof", Vector3(0, 8.05, 0), Vector3(3.6, 1.5, 3.6), _JUN_MOSS)
	_box(root, "ShrineRidge", Vector3(0, 8.85, 0), Vector3(0.35, 0.3, 3.7), _JUN_DARK)
	_sphere(root, "ShrineFinial", Vector3(0, 9.25, 0), 0.4, _JUN_GOLD)
	_cyl(root, "ShrineSpire", Vector3(0, 10.35, 0), 0.04, 0.16, 2.0, _JUN_GOLD)
	# Front stair (the approach from the landward side).
	_box(root, "ShrineStair0", Vector3(0, 0.2, 5.0), Vector3(2.4, 0.4, 1.6), _JUN_STONE)
	_box(root, "ShrineStair1", Vector3(0, 0.6, 4.7), Vector3(2.4, 0.4, 1.4), _JUN_STONE)
	_box(root, "ShrineStair2", Vector3(0, 1.0, 4.4), Vector3(2.4, 0.4, 1.2), _JUN_STONE)
	# Hanging vines and leaves down the tiers.
	var vine_spots: Array = [
		[-4.2, 2.6, 2.6], [4.2, 2.4, -2.2], [2.4, 3.6, 4.1],
		[-2.7, 4.8, -4.0], [-1.5, 5.7, 2.3], [1.7, 5.9, -2.2],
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
	# Twin braziers on the tier above the stair.
	for side in [-1.0, 1.0]:
		var bx: float = float(side) * 1.9
		_cyl(root, "ShrineBrazierPed%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 4.55, 1.9), 0.24, 0.28, 1.1, _JUN_DARK)
		_cyl(root, "ShrineBrazier%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 5.15, 1.9), 0.5, 0.3, 0.25, _JUN_GOLD)
		_sphere(root, "ShrineFlame%s" % ("L" if side < 0.0 else "R"), Vector3(bx, 5.5, 1.9), 0.28, _JUN_GLOW)


# -- taiga_stela ---------------------------------------------------------------
static func _build_taiga_stela(root: Node3D, rng: RandomNumberGenerator) -> void:
	_box(root, "StelaPlinth", Vector3(0, 0.4, 0), Vector3(4.6, 0.8, 4.6), _TAI_DARK)
	_box(root, "StelaStep", Vector3(0, 1.05, 0), Vector3(3.4, 0.5, 3.4), _TAI_STONE)
	# Moss on the plinth corners.
	for i in range(3):
		var ang: float = TAU * float(i) / 3.0 + 0.4
		_box(root, "StelaMoss%d" % i, Vector3(cos(ang) * 2.0, 0.84, sin(ang) * 2.0),
			Vector3(0.8, 0.1, 0.6), _TAI_MOSS, Vector3(0, ang, 0))
	# The standing stone: a tall slab with dark arris edges.
	_box(root, "StelaShaft", Vector3(0, 5.3, 0), Vector3(2.0, 8.0, 1.1), _TAI_STONE)
	_box(root, "StelaArrisL", Vector3(-1.02, 5.3, 0), Vector3(0.1, 8.0, 1.16), _TAI_DARK)
	_box(root, "StelaArrisR", Vector3(1.02, 5.3, 0), Vector3(0.1, 8.0, 1.16), _TAI_DARK)
	# Frosted gable cap and frost lumps.
	_prism(root, "StelaCap", Vector3(0, 9.85, 0), Vector3(2.5, 1.1, 1.5), _TAI_FROST)
	for i in range(3):
		_sphere(root, "StelaFrost%d" % i, Vector3(-0.8 + float(i) * 0.8, 10.42 + rng.randf_range(-0.04, 0.06), 0.1),
			0.3, _TAI_FROST, Vector3(1.2, 0.6, 1.0))
	# Rune bands on both faces plus vertical pips.
	for i in range(5):
		var ry: float = 2.6 + float(i) * 1.4
		_box(root, "StelaRune%d" % i, Vector3(0, ry, 0.57), Vector3(1.1, 0.2, 0.08), _TAI_RUNE)
		_box(root, "StelaRuneB%d" % i, Vector3(0, ry, -0.57), Vector3(1.1, 0.2, 0.08), _TAI_RUNE)
		_box(root, "StelaRunePip%d" % i, Vector3(-0.72 * (1.0 if i % 2 == 0 else -1.0), ry + 0.2, 0.57),
			Vector3(0.16, 0.5, 0.08), _TAI_RUNE)
	# Crown stone and the glowing heart above it.
	_box(root, "StelaCrown", Vector3(0, 10.75, 0), Vector3(1.5, 0.7, 0.9), _TAI_DARK)
	_sphere(root, "StelaHeart", Vector3(0, 11.35, 0), 0.25, _TAI_RUNE)
	# Ring of six leaning stones (each with a cap), deterministic jitter.
	for i in range(6):
		var ang2: float = TAU * float(i) / 6.0 + rng.randf_range(-0.12, 0.12)
		var rad: float = 3.5 + rng.randf_range(-0.2, 0.25)
		var pos := Vector3(cos(ang2) * rad, 0.78, sin(ang2) * rad)
		var tilt: float = 0.24 + rng.randf_range(-0.04, 0.06)
		var b := Basis.from_euler(Vector3(0, -ang2, tilt))
		_box(root, "RingStone%d" % i, pos, Vector3(0.6, 1.7, 0.42), _TAI_STONE if i % 2 == 0 else _TAI_DARK, b.get_euler())
		_box(root, "RingStoneCap%d" % i, pos + b * Vector3(0, 0.86, 0), Vector3(0.66, 0.16, 0.48),
			_TAI_FROST if i % 2 == 0 else _TAI_MOSS, b.get_euler())


# -- savanna_totem -------------------------------------------------------------
static func _build_savanna_totem(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Packed-earth mound and stone ring.
	_cyl(root, "TotemBase", Vector3(0, 0.5, 0), 2.5, 2.6, 1.0, _SAV_WOOD_DARK)
	_cyl(root, "TotemBaseCap", Vector3(0, 1.05, 0), 2.1, 2.2, 0.18, _SAV_OCHRE)
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0 + 0.5
		_box(root, "TotemStone%d" % i, Vector3(cos(ang) * 3.1, 0.36, sin(ang) * 3.1),
			Vector3(0.9, 0.72, 0.78), _SAV_WOOD_DARK if i % 2 == 0 else _SAV_OCHRE,
			Vector3(0, ang, rng.randf_range(-0.08, 0.08)))
	# Three stacked pole sections.
	_cyl(root, "TotemPole0", Vector3(0, 2.9, 0), 0.9, 0.95, 3.6, _SAV_WOOD)
	_cyl(root, "TotemPole1", Vector3(0, 6.2, 0), 0.78, 0.86, 3.0, _SAV_WOOD)
	_cyl(root, "TotemPole2", Vector3(0, 8.9, 0), 0.62, 0.76, 2.4, _SAV_WOOD)
	# Painted bands.
	_cyl(root, "TotemBand0", Vector3(0, 1.9, 0), 0.99, 0.99, 0.3, _SAV_OCHRE)
	_cyl(root, "TotemBand1", Vector3(0, 3.4, 0), 0.97, 0.97, 0.3, _SAV_RED)
	_cyl(root, "TotemBand2", Vector3(0, 5.0, 0), 0.9, 0.9, 0.28, _SAV_TEAL)
	_cyl(root, "TotemBand3", Vector3(0, 6.9, 0), 0.84, 0.84, 0.28, _SAV_OCHRE)
	_cyl(root, "TotemBand4", Vector3(0, 8.6, 0), 0.74, 0.74, 0.26, _SAV_RED)
	# Carved faces (lower and upper).
	_box(root, "TotemBrow0", Vector3(0, 3.05, 0.94), Vector3(1.3, 0.18, 0.12), _SAV_WOOD_DARK)
	_box(root, "TotemEye0L", Vector3(-0.3, 2.75, 0.96), Vector3(0.3, 0.16, 0.1), _SAV_TEAL)
	_box(root, "TotemEye0R", Vector3(0.3, 2.75, 0.96), Vector3(0.3, 0.16, 0.1), _SAV_TEAL)
	_box(root, "TotemMouth0", Vector3(0, 2.3, 0.96), Vector3(0.8, 0.18, 0.1), _SAV_WOOD_DARK)
	_box(root, "TotemBrow1", Vector3(0, 6.3, 0.84), Vector3(1.25, 0.18, 0.12), _SAV_WOOD_DARK)
	_box(root, "TotemEye1L", Vector3(-0.3, 6.02, 0.86), Vector3(0.3, 0.16, 0.1), _SAV_OCHRE)
	_box(root, "TotemEye1R", Vector3(0.3, 6.02, 0.86), Vector3(0.3, 0.16, 0.1), _SAV_OCHRE)
	_box(root, "TotemMouth1", Vector3(0, 5.62, 0.87), Vector3(0.75, 0.18, 0.1), _SAV_WOOD_DARK)
	# Horn crossbars curving upward, with painted tips.
	_box(root, "TotemHornL", Vector3(-1.7, 7.55, 0), Vector3(2.3, 0.22, 0.22), _SAV_WOOD_DARK, Vector3(0, 0, -0.42))
	_box(root, "TotemHornR", Vector3(1.7, 7.55, 0), Vector3(2.3, 0.22, 0.22), _SAV_WOOD_DARK, Vector3(0, 0, 0.42))
	_sphere(root, "TotemHornTipL", Vector3(-2.75, 8.1, 0), 0.17, _SAV_OCHRE)
	_sphere(root, "TotemHornTipR", Vector3(2.75, 8.1, 0), 0.17, _SAV_OCHRE)
	# Upper cross arms.
	_box(root, "TotemCrossL", Vector3(-1.1, 9.05, 0), Vector3(1.4, 0.16, 0.16), _SAV_OCHRE, Vector3(0, 0, -0.2))
	_box(root, "TotemCrossR", Vector3(1.1, 9.05, 0), Vector3(1.4, 0.16, 0.16), _SAV_OCHRE, Vector3(0, 0, 0.2))
	_sphere(root, "TotemCrossTipL", Vector3(-1.8, 9.2, 0), 0.1, _SAV_TEAL)
	_sphere(root, "TotemCrossTipR", Vector3(1.8, 9.2, 0), 0.1, _SAV_TEAL)
	# Sun disc crowning the pole: gold rim, glowing core, eight rays.
	_cyl(root, "TotemSunDisc", Vector3(0, 11.05, 0), 1.15, 1.15, 0.22, _SAV_GOLD, Vector3(PI / 2.0, 0, 0))
	_cyl(root, "TotemSunCore", Vector3(0, 11.05, 0.1), 0.66, 0.66, 0.18, _SAV_SUN, Vector3(PI / 2.0, 0, 0))
	for i in range(8):
		var ra: float = TAU * float(i) / 8.0
		_box(root, "TotemRay%d" % i, Vector3(cos(ra) * 1.42, 11.05 + sin(ra) * 1.42, 0),
			Vector3(0.62, 0.11, 0.11), _SAV_GOLD, Vector3(0, 0, ra))


# -- tundra_cairn --------------------------------------------------------------
static func _build_tundra_cairn(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Nine stacked slabs, each slightly smaller and jittered.
	var cw: Array = [4.8, 4.1, 3.6, 3.1, 2.6, 2.15, 1.75, 1.4, 1.05]
	var cd: Array = [4.2, 3.7, 3.2, 2.8, 2.3, 1.95, 1.6, 1.25, 0.95]
	var ch: Array = [1.2, 1.0, 1.0, 0.9, 0.8, 0.7, 0.58, 0.46, 0.36]
	var cm: Array = [_TUN_STONE, _TUN_DARK, _TUN_STONE, _TUN_PALE, _TUN_STONE, _TUN_DARK, _TUN_PALE, _TUN_STONE, _TUN_DARK]
	var cy: float = 0.0
	for i in range(cw.size()):
		var h: float = float(ch[i])
		var jx: float = rng.randf_range(-0.08, 0.08)
		var jz: float = rng.randf_range(-0.08, 0.08)
		_box(root, "CairnLayer%d" % i, Vector3(jx, cy + h * 0.5, jz),
			Vector3(float(cw[i]), h, float(cd[i])), cm[i], Vector3(0, rng.randf_range(-0.07, 0.07), 0))
		cy += h
	_sphere(root, "CairnCapStone", Vector3(0, 7.18, 0), 0.34, _TUN_PALE, Vector3(1.1, 0.8, 1.05))
	# Lichen patches on the layer tops.
	var lich: Array = [
		[2.15, 1.23, 0.7], [-2.35, 1.23, -0.8], [1.85, 2.22, 0.35],
		[-1.5, 2.22, 1.15], [1.35, 3.12, -0.9], [-1.2, 4.02, 0.7],
	]
	for i in range(lich.size()):
		var lp: Array = lich[i]
		_box(root, "CairnLichen%d" % i, Vector3(float(lp[0]), float(lp[1]), float(lp[2])),
			Vector3(0.86 - 0.06 * float(i), 0.08, 0.62), _TUN_LICHEN,
			Vector3(0, rng.randf_range(-0.5, 0.5), 0))
	# Leaning traveller marker: post, board, band and a small amber lantern.
	var post_base := Vector3(-3.1, 2.8, 0.5)
	var post_basis := Basis.from_euler(Vector3(0, 0, 0.26))
	_box(root, "CairnMarkerPost", post_base, Vector3(0.22, 5.4, 0.22), _TUN_WOOD, post_basis.get_euler())
	var board_pos: Vector3 = post_base + post_basis * Vector3(0, 2.05, 0)
	_box(root, "CairnMarkerBoard", board_pos, Vector3(1.7, 0.72, 0.14), _TUN_WOOD, post_basis.get_euler())
	_box(root, "CairnMarkerBand", board_pos + post_basis * Vector3(0, 0, 0.1), Vector3(1.5, 0.16, 0.06),
		_TUN_LICHEN, post_basis.get_euler())
	var lantern_pos: Vector3 = post_base + post_basis * Vector3(0, 2.86, 0)
	_sphere(root, "CairnMarkerLantern", lantern_pos, 0.22, _TUN_GLOW)
	# Ring of low lichen-tinted stones at the base.
	for i in range(4):
		var ang: float = PI * 0.25 + TAU * float(i) / 4.0 + rng.randf_range(-0.12, 0.12)
		var rad: float = 3.45
		var px: float = cos(ang) * rad
		var pz: float = sin(ang) * rad
		_box(root, "CairnLichenStone%d" % i, Vector3(px, 0.42, pz), Vector3(1.1, 0.84, 0.9), _TUN_STONE, Vector3(0, ang, 0))
		_box(root, "CairnLichenCap%d" % i, Vector3(px, 0.9, pz), Vector3(0.95, 0.1, 0.78), _TUN_LICHEN, Vector3(0, ang, 0))


# -- primitive helpers ---------------------------------------------------------
static func _box(parent: Node3D, pname: String, pos: Vector3, size: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = pname
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, pname: String, pos: Vector3, top_radius: float, bottom_radius: float,
		height: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = pname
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


static func _sphere(parent: Node3D, pname: String, pos: Vector3, radius: float, mat: Material,
		scale_v: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = pname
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


static func _prism(parent: Node3D, pname: String, pos: Vector3, size: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = pname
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


static func _make_glow(c: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m
