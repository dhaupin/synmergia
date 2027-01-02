## prop_builders.gd -- T109: the prop scene builders extracted from
## prop_layer.gd (materials, meshes, batch/near builders, deep beds,
## harvest registration). State stays on PropLayer; every instance
## function takes `layer` as its first parameter and reads/writes the
## layer's own fields. PropLayer keeps a thin wrapper for every function.
extends RefCounted

# Constants the moved code reads (owned by prop_layer.gd / prop_layout.gd).
const SeedChain = preload("res://core/frame/kv/seed_chain.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const FoliageWindShader = preload("res://data/shaders/foliage_wind.gdshader")
## T143: the grass-carpet layer shader (zero textures, WebGL2 safe) and its
## pure law module (species ids, bloom kinds, tier profile).
const GrassBladeShader = preload("res://data/shaders/grass_blade.gdshader")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const PropLayout = preload("res://core/world/prop_layout.gd")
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
const DEEP_KELP_RESPAWN: float = 420.0
const DEEP_PEARL_RESPAWN: float = 900.0
const DEEP_SEAT_EMBED_M: float = 0.2
const DEEP_GATHER_REACH_M: float = 6.0
const DEEP_GATHER_SLACK_M: float = 1.0
const TREE_SHAPE := PropLayout.TREE_SHAPE
const NEAR_RADIUS_M: float = 220.0



## The detail batch's plain paint: albedo comes from the MultiMesh instance
## colour (one shared material for flower, mushroom, bush, shell, wrack,
## cattail, cactus and fern parts instead of one StandardMaterial3D per node).
static func _detail_plain_material(layer) -> StandardMaterial3D:
	var key: String = "detail_plain_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	layer._mesh_registry[key] = mat
	return mat



## Ore batch paint: metallic dark stone (the same look the ore node carried).
static func _detail_ore_material(layer) -> StandardMaterial3D:
	var key: String = "detail_ore_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.26, 0.30)
	mat.metallic = 0.7
	mat.roughness = 0.4
	layer._mesh_registry[key] = mat
	return mat



## Mycelium batch paint: per-instance colour plus the soft glow the node had.
static func _detail_mycelium_material(layer) -> StandardMaterial3D:
	var key: String = "detail_mycelium_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color(0.30, 0.45, 0.75)
	mat.emission_energy_multiplier = 1.2
	layer._mesh_registry[key] = mat
	return mat



## Single-detail mycelium (place_detail path): the batch paint with the site's
## hue colour baked in, cached per quantised colour so a placed patch never
## mints a material of its own.
static func _mycelium_site_material(layer, col: Color) -> StandardMaterial3D:
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "mycelium_site_mat:%d:%d:%d" % [qr, qg, qb]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0, col.a)
	mat.emission_enabled = true
	mat.emission = Color(0.30, 0.45, 0.75)
	mat.emission_energy_multiplier = 1.2
	layer._mesh_registry[key] = mat
	return mat



## The single-detail mycelium pad: one cached 10-sided thin disc per radius
## (the builder used to mint a CylinderMesh per patch).
static func _mycelium_disc(layer, r: float) -> CylinderMesh:
	var rq: float = _q64(r)
	var key: String = "mycelium_disc@%d" % int(round(rq * 64.0))
	var hit = layer._mesh_registry.get(key)
	if hit != null:
		return hit
	var disc := CylinderMesh.new()
	disc.top_radius = rq
	disc.bottom_radius = rq
	disc.height = 0.03
	disc.radial_segments = 10
	layer._mesh_registry[key] = disc
	return disc



## A unit disc (r=1, h=1, 10 sides): the mycelium batch scales it per site.
static func _detail_unit_disc(layer) -> Mesh:
	var key: String = "detail_disc"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 10
	cm.rings = 1
	layer._mesh_registry[key] = cm
	return cm



## One MultiMeshInstance3D from parallel transform/colour lists. Empty
## `colors` leaves the batch uncoloured (the material's own albedo paints it).
static func _batch_mmi(layer, name: String, mesh: Mesh, mat: Material, xforms: Array, colors: Array, node: Node3D) -> MultiMeshInstance3D:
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
static func _build_detail_batch(layer, details: Array, node: Node3D) -> void:
	if details.is_empty():
		return
	var groups: Dictionary = {}
	for d in details:
		_register_land_harvest(layer, d)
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
				_batch_flower_details(layer, list, node)
			KIND_MUSHROOM:
				_batch_mushroom_details(layer, list, node)
			KIND_MYCELIUM:
				_batch_mycelium_details(layer, list, node)
			KIND_SHELL:
				_batch_ball_details(layer, "Shell", list, node, 0.7, 0.35, Color(0.92, 0.90, 0.84))
			KIND_WRACK:
				_batch_wrack_details(layer, list, node)
			KIND_CATTAIL:
				_batch_cattail_details(layer, list, node)
			KIND_BUSH:
				_batch_bush_details(layer, list, node)
			KIND_ORE:
				_batch_ore_details(layer, list, node)
			KIND_CACTUS:
				_batch_cactus_details(layer, list, node)
			KIND_FERN:
				_batch_fern_details(layer, list, node)
			KIND_LOG:
				_batch_log_details(layer, list, node)
			KIND_REED:
				_batch_reed_details(layer, list, node)
			KIND_STUMP:
				_batch_stump_details(layer, list, node)
			KIND_BERRY:
				_batch_berry_details(layer, list, node)
			KIND_TALLGRASS:
				_batch_tallgrass_details(layer, list, node)
			KIND_PANSCRUB:
				_batch_panscrub_details(layer, list, node)
			KIND_LICHEN:
				_batch_lichen_details(layer, list, node)
			KIND_MARISCO:
				_batch_marisco_details(layer, list, node)
			KIND_WILDFLOWER:
				_batch_wildflower_details(layer, list, node)
			KIND_DRYGRASS:
				_batch_drygrass_details(layer, list, node)
			KIND_BROADLEAF:
				_batch_broadleaf_details(layer, list, node)
			KIND_PINESAPLING:
				_batch_pinesapling_details(layer, list, node)



## Ball-shaped detail kinds (shell, wrack, bush): unit sphere scaled per site.
## Vertical radius = horizontal radius * `aspect_y` (the node's sphere aspect
## times its own y scale); origin offset = radius * `lift_k` along the radial.
static func _batch_ball_details(layer, bname: String, list: Array, node: Node3D, aspect_y: float, lift_k: float, fixed_col, bush_col: bool = false) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d.get("r_s", d.get("r_b", 0.1)))
		# A shrub may author its own squat/tall aspect; a ball kind keeps 1.0.
		var asp: float = float(d.get("asp", aspect_y))
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var origin: Vector3 = up * layer.detail_seat_radial(float(d["h"]), r * lift_k)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * asp, r)), origin))
		cols.append(_detail_bush_col(layer, d) if bush_col else (fixed_col as Color))
	_batch_mmi(layer, bname, _shared_stone_mesh(layer), _detail_plain_material(layer), xf, cols, node)



## One owner for the shrub paint (near batch + far proxy read it): the site's
## own green plus a blue lean from its red channel so olive, moss and deep
## pine bushes read as different plants.
static func _detail_bush_col(layer, d: Dictionary) -> Color:
	var tr: float = float(d.get("tint_r", 0.25))
	var tg: float = float(d.get("tint_g", 0.45))
	return Color(tr, tg, 0.16 + 0.22 * (0.55 - tr) + 0.10 * tg)



## The near shrub as a leafy CLUSTER: five overlapping lobes with baked
## top-lit vertex shading, inside the unit envelope the old single ball used
## (x/z +-1, y +-1) so the batch scale (r, r*asp, r) and the 0.25r lift seat
## every bush exactly where the ball sat, while the silhouette now reads as a
## shrub with a crown, shoulders and a skirt instead of one smooth egg. One
## shared mesh per batch: still ONE MultiMesh and ONE draw call per chunk.
static func _shared_bush_mesh(layer) -> Mesh:
	var key: String = "bush_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



static func _batch_bush_details(layer, list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d.get("r_b", 0.1))
		var asp: float = float(d.get("asp", 1.12))
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var origin: Vector3 = up * layer.detail_seat_radial(float(d["h"]), r * 0.25)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * asp, r)), origin))
		cols.append(_detail_bush_col(layer, d))
	_batch_mmi(layer, "Bush", _shared_bush_mesh(layer), _detail_plain_material(layer), xf, cols, node)



static func _batch_wrack_details(layer, list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_w"])
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var origin: Vector3 = up * layer.detail_seat_radial(float(d["h"]), r * 0.25)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * 1.05, r)), origin))
		cols.append(Color(0.42, 0.32, 0.18).lerp(Color(0.30, 0.24, 0.14), float(d["tint"])))
	_batch_mmi(layer, "Wrack", _shared_stone_mesh(layer), _detail_plain_material(layer), xf, cols, node)



static func _batch_ore_details(layer, list: Array, node: Node3D) -> void:
	var xf: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_o"])
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var origin: Vector3 = up * layer.detail_seat_radial(float(d["h"]), r * 0.2)
		xf.append(Transform3D(frame.scaled(Vector3(r, r * 1.2, r)), origin))
	_batch_mmi(layer, "Ore", _shared_stone_mesh(layer), _detail_ore_material(layer), xf, [], node)



static func _batch_mycelium_details(layer, list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["patch_r"])
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var origin: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.03)
		xf.append(Transform3D(frame.scaled(Vector3(r, 0.03, r)), origin))
		var hue: float = float(d["hue"])
		cols.append(Color(0.35 + 0.2 * hue, 0.30, 0.55 + 0.2 * (1.0 - hue)))
	_batch_mmi(layer, "Mycelium", _detail_unit_disc(layer), _detail_mycelium_material(layer), xf, cols, node)



static func _batch_flower_details(layer, list: Array, node: Node3D) -> void:
	var stem_xf: Array = []
	var stem_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	var pal: Array = _bloom_palette(layer)
	for d in list:
		var up: Vector3 = d["dir"]
		var stem_h: float = float(d["stem_h"])
		var r_h: float = float(d["r_h"])
		var hue: float = float(d.get("hue", 0.5))
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]))
		stem_xf.append(Transform3D(frame.scaled(Vector3(0.022, stem_h, 0.022)), base + up * (stem_h * 0.5)))
		stem_col.append(Color(0.22 + 0.06 * hue, 0.36 + 0.08 * hue, 0.16))
		head_xf.append(Transform3D(frame.scaled(Vector3(r_h, r_h * 1.3, r_h)), base + up * stem_h))
		var bloom: Color = pal[int(d["pal"]) % pal.size()]
		# Per-site bloom drift: a meadow of one palette still reads as many
		# blooms (value 0.88..1.10, saturation 0.86..1.14 around the stop).
		head_col.append(Color.from_hsv(fposmod(bloom.h + (hue - 0.5) * 0.045, 1.0),
			clampf(bloom.s * (0.86 + 0.28 * hue), 0.0, 1.0),
			clampf(bloom.v * (0.88 + 0.22 * (1.0 - hue)), 0.0, 1.0)))
	_batch_mmi(layer, "FlowerStem", _unit_cyl(layer), _flower_material(layer), stem_xf, stem_col, node)
	_batch_mmi(layer, "Flower", _shared_stone_mesh(layer), _flower_material(layer), head_xf, head_col, node)



static func _batch_mushroom_details(layer, list: Array, node: Node3D) -> void:
	var stem_xf: Array = []
	var stem_col: Array = []
	var cap_xf: Array = []
	var cap_col: Array = []
	var caps: Array = [Color(0.75, 0.30, 0.25), Color(0.55, 0.35, 0.70), Color(0.85, 0.70, 0.30), Color(0.35, 0.55, 0.45)]
	for d in list:
		var up: Vector3 = d["dir"]
		var stem_h: float = float(d["stem_h"])
		var cap_r: float = float(d["cap_r"])
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]))
		stem_xf.append(Transform3D(frame.scaled(Vector3(0.04, stem_h, 0.04)), base + up * (stem_h * 0.5)))
		stem_col.append(Color(0.85, 0.82, 0.72))
		cap_xf.append(Transform3D(frame.scaled(Vector3(cap_r, cap_r * 0.9, cap_r)), base + up * (stem_h + cap_r * 0.2)))
		var cap: Color = caps[int(d["pal"]) % 4]
		var mh: float = float(d.get("hue", 0.5))
		cap_col.append(cap.lerp(Color(0.92, 0.80, 0.58), 0.22 * mh))
	_batch_mmi(layer, "MushroomStem", _unit_cyl(layer), _detail_plain_material(layer), stem_xf, stem_col, node)
	_batch_mmi(layer, "Mushroom", _shared_stone_mesh(layer), _detail_plain_material(layer), cap_xf, cap_col, node)



static func _batch_cattail_details(layer, list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h: float = float(d["h_stalk"])
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.05)
		stalk_xf.append(Transform3D(frame.scaled(Vector3(0.02, h, 0.02)), base + up * (h * 0.5)))
		stalk_col.append(Color(0.35, 0.45, 0.25))
		head_xf.append(Transform3D(frame.scaled(Vector3(0.05, 0.22, 0.05)), base + up * (h - 0.1)))
		head_col.append(Color(0.42, 0.30, 0.16))
	_batch_mmi(layer, "CattailStalk", _unit_cyl(layer), _detail_plain_material(layer), stalk_xf, stalk_col, node)
	_batch_mmi(layer, "Cattail", _unit_cyl(layer), _detail_plain_material(layer), head_xf, head_col, node)



static func _batch_cactus_details(layer, list: Array, node: Node3D) -> void:
	var trunk_xf: Array = []
	var trunk_col: Array = []
	var arm_xf: Array = []
	var arm_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h: float = float(d["h_c"])
		var tint: float = float(d.get("tint", 0.5))
		var skin: Color = Color(0.20 + 0.10 * tint, 0.40 + 0.10 * (1.0 - tint), 0.24 + 0.08 * tint)
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]))
		trunk_xf.append(Transform3D(frame.scaled(Vector3(0.175, h, 0.175)), base + up * (h * 0.5)))
		trunk_col.append(skin)
		for a in range(int(d.get("arms", 0))):
			var arm_h: float = h * (0.35 + 0.15 * float(a))
			var side: float = 1.0 if a % 2 == 0 else -1.0
			var local: Basis = Basis(Vector3(0, 0, 1), side * deg_to_rad(70.0)).scaled(Vector3(0.105, arm_h * 0.5, 0.105))
			var origin: Vector3 = base + up * arm_h + frame.x * (side * 0.16)
			arm_xf.append(Transform3D(frame * local, origin))
			arm_col.append(skin)
	_batch_mmi(layer, "Cactus", _unit_cyl(layer), _detail_plain_material(layer), trunk_xf, trunk_col, node)
	_batch_mmi(layer, "CactusArm", _unit_cyl(layer), _detail_plain_material(layer), arm_xf, arm_col, node)



static func _batch_fern_details(layer, list: Array, node: Node3D) -> void:
	var xf: Array = []
	var cols: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var frond_h: float = float(d["frond_h"])
		var n: int = int(d.get("fronds", 5))
		var tint: float = float(d.get("tint", 0.3))
		var tilt: float = deg_to_rad(float(d.get("tilt", 48.0)))
		var frame: Basis = _tangent_basis(layer, up, 0.0)
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]))
		for k in range(n):
			var fa: float = TAU * float(k) / float(n)
			var fh: float = frond_h * (0.80 + 0.24 * fposmod(float(k) * 0.37 + tint, 1.0))
			var local: Basis = Basis.from_euler(Vector3(sin(fa) * tilt, 0.0, -cos(fa) * tilt)).scaled(Vector3(0.0225, fh, 0.0225))
			var origin: Vector3 = base + up * (fh * 0.42) + frame.x * (cos(fa) * 0.05) + frame.z * (sin(fa) * 0.05)
			xf.append(Transform3D(frame * local, origin))
			var frond_tone: float = fposmod(float(k) * 0.41 + tint, 1.0)
			cols.append(Color(0.15 + 0.11 * frond_tone, 0.34 + 0.12 * tint, 0.15 + 0.06 * (1.0 - frond_tone)))
	_batch_mmi(layer, "Fern", _unit_cyl(layer), _detail_plain_material(layer), xf, cols, node)



static func _batch_log_details(layer, list: Array, node: Node3D) -> void:
	var log_xf: Array = []
	var log_col: Array = []
	var moss_xf: Array = []
	var moss_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["r_l"])
		var length: float = float(d["len"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(layer, up, float(d["yaw"]))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), r * 0.82)
		var axis: Vector3 = frame.x
		log_xf.append(Transform3D(_y_scaled_basis(axis, r, length, r), base))
		log_col.append(Color(0.30 + 0.08 * tint, 0.22 + 0.05 * tint, 0.14 + 0.03 * tint))
		var mb: Basis = Basis(frame.x * (length * 0.34), frame.y * (r * 0.30), frame.z * (r * 1.15))
		moss_xf.append(Transform3D(mb, base + up * (r * 0.86) - axis * (length * 0.06)))
		moss_col.append(Color(0.22 + 0.10 * tint, 0.34 + 0.10 * tint, 0.15 + 0.03 * tint))
	_batch_mmi(layer, "Log", _unit_cyl(layer), _detail_plain_material(layer), log_xf, log_col, node)
	_batch_mmi(layer, "LogMoss", _shared_stone_mesh(layer), _detail_plain_material(layer), moss_xf, moss_col, node)



static func _batch_reed_details(layer, list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var h_r: float = float(d["h_r"])
		var n: int = int(d["n"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(layer, up, float(d["yaw"]))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "Reed", _unit_cyl(layer), _detail_plain_material(layer), stalk_xf, stalk_col, node)
	_batch_mmi(layer, "ReedHead", _unit_cyl(layer), _detail_plain_material(layer), head_xf, head_col, node)



static func _batch_stump_details(layer, list: Array, node: Node3D) -> void:
	var stump_xf: Array = []
	var stump_col: Array = []
	var top_xf: Array = []
	var top_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var r: float = float(d["stump_r"])
		var h: float = float(d["stump_h"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(layer, up, float(d["yaw"]))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.01)
		stump_xf.append(Transform3D(Basis(frame.x * r, frame.y * h, frame.z * r), base + up * (h * 0.5)))
		stump_col.append(Color(0.30 + 0.07 * tint, 0.22 + 0.05 * tint, 0.14))
		top_xf.append(Transform3D(Basis(frame.x * (r * 0.94), frame.y * 0.035, frame.z * (r * 0.94)), base + up * (h + 0.012)))
		top_col.append(Color(0.58 + 0.08 * tint, 0.46 + 0.06 * tint, 0.30))
	_batch_mmi(layer, "Stump", _unit_cyl(layer), _detail_plain_material(layer), stump_xf, stump_col, node)
	_batch_mmi(layer, "StumpTop", _unit_cyl(layer), _detail_plain_material(layer), top_xf, top_col, node)



## Berry shrub (round 10): one leafy ellipsoid per site ("BerryBush") plus
## "Berries" dots on its outer shell (red to blue-violet per site). Paint only:
## never harvested, and the part names sit outside the old detail roster.
static func _batch_berry_details(layer, list: Array, node: Node3D) -> void:
	var bush_xf: Array = []
	var bush_col: Array = []
	var berry_xf: Array = []
	var berry_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rb: float = float(d["r_b"])
		var hb: float = float(d["h_b"])
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(layer, up, float(d["yaw"]))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]))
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
	_batch_mmi(layer, "BerryBush", _shared_stone_mesh(layer), _detail_plain_material(layer), bush_xf, bush_col, node)
	_batch_mmi(layer, "Berries", _shared_stone_mesh(layer), _detail_plain_material(layer), berry_xf, berry_col, node)



## Tall seed-head grass clump (round 10): "TallGrass" stalks fanned from one
## root, each leaning a little, plus a pale "SeedHeads" plume at each tip.
## Paint only; the clump is taller than the meadow tuft field so it breaks
## the grass line in the far view of a plain.
static func _batch_tallgrass_details(layer, list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var ht: float = float(d["h_t"])
		var n: int = int(d.get("n", 6))
		var tint: float = float(d["tint"])
		var frame: Basis = _tangent_basis(layer, up, float(d["yaw"]))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "TallGrass", _unit_cyl(layer), _detail_plain_material(layer), stalk_xf, stalk_col, node)
	_batch_mmi(layer, "SeedHeads", _unit_cyl(layer), _detail_plain_material(layer), head_xf, head_col, node)



## Pan scrub (round 12): one dry sage/saltbush ellipsoid per site ("PanScrub")
## with a few glassy crystal tips ("PanCrystal") standing out of its crown.
## Paint only; never harvested.
static func _batch_panscrub_details(layer, list: Array, node: Node3D) -> void:
	var bush_xf: Array = []
	var bush_col: Array = []
	var tip_xf: Array = []
	var tip_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rb: float = float(d["r_b"])
		var hb: float = float(d["h_b"])
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), rb * 0.18)
		bush_xf.append(Transform3D(frame.scaled(Vector3(rb, hb * 0.55, rb)), base + up * (hb * 0.42)))
		bush_col.append(_panscrub_col(layer, d))
		var tn: int = int(d.get("tip_n", 5))
		for k in range(tn):
			var a: float = TAU * float(k) / float(tn) + tint * 4.0
			var rad: float = rb * (0.45 + 0.35 * fposmod(float(k) * 0.618, 1.0))
			var tw: float = hb * (0.22 + 0.20 * fposmod(float(k) * 0.41 + tint, 1.0))
			var foot: Vector3 = base + frame.x * (cos(a) * rad) + frame.z * (sin(a) * rad) + up * (hb * 0.55)
			tip_xf.append(Transform3D(_y_scaled_basis(up, 0.035, tw, 0.035), foot + up * (tw * 0.5)))
			var glassy: float = fposmod(float(k) * 0.37 + tint, 1.0)
			tip_col.append(Color(0.70 + 0.12 * glassy, 0.86 + 0.08 * glassy, 0.90))
	_batch_mmi(layer, "PanScrub", _shared_stone_mesh(layer), _panscrub_material(layer), bush_xf, bush_col, node)
	_batch_mmi(layer, "PanCrystal", _unit_cyl(layer), _panscrub_material(layer), tip_xf, tip_col, node)



## Lichen / stonecrop (round 12, scaled for reading in round 14): crusty pads
## ("Lichen") ringing the site plus upright golden stonecrop crests
## ("LichenCrest") on each pad. Paint only; never harvested.
static func _batch_lichen_details(layer, list: Array, node: Node3D) -> void:
	var pad_xf: Array = []
	var pad_col: Array = []
	var crest_xf: Array = []
	var crest_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var rl: float = float(d["r_l"])
		var tint: float = float(d.get("tint", 0.5))
		var n: int = int(d.get("n", 5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "Lichen", _shared_stone_mesh(layer), _lichen_material(layer), pad_xf, pad_col, node)
	_batch_mmi(layer, "LichenCrest", _unit_cyl(layer), _lichen_material(layer), crest_xf, crest_col, node)



## Marisco reeds (round 12): salt-coast reed clumps ("Marisco" stalks) with a
## pale drift-seed plume ("MariscoHead") on each tip. Paint only.
static func _batch_marisco_details(layer, list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var head_xf: Array = []
	var head_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hm: float = float(d["h_m"])
		var n: int = int(d.get("n", 5))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "Marisco", _unit_cyl(layer), _marisco_material(layer), stalk_xf, stalk_col, node)
	_batch_mmi(layer, "MariscoHead", _unit_cyl(layer), _marisco_material(layer), head_xf, head_col, node)



## Wildflower patch (round 12, scaled for reading in round 14):
## "WildflowerStem" stalks fanned over a low patch and "Wildflower" bloom
## discs in one of the four palette stops, drifted per bloom by the site's
## hue. Stems clear the grass carpet and the bloom disc is 22-36 cm wide, so
## a patch reads from the third-person camera. Paint only; never harvested.
static func _batch_wildflower_details(layer, list: Array, node: Node3D) -> void:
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
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "WildflowerStem", _wildflower_stem_mesh(layer), _wildflower_material(layer), stem_xf, stem_col, node)
	_batch_mmi(layer, "Wildflower", _wildflower_bloom_mesh(layer), _wildflower_material(layer), head_xf, head_col, node)



## Dry bunch-grass (round 15): warm golden straw clumps ("DryGrass" stalks)
## with pale seed-head plumes ("DryGrassPlume") on each tip. The h_d record
## (0.60-1.10 m) and the pure height/paint laws keep the clump readable above
## the savanna/steppe grass line. Paint only; never harvested.
static func _batch_drygrass_details(layer, list: Array, node: Node3D) -> void:
	var stalk_xf: Array = []
	var stalk_col: Array = []
	var plume_xf: Array = []
	var plume_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hd: float = float(d["h_d"])
		var n: int = int(d.get("n", 6))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "DryGrass", _unit_cyl(layer), _drygrass_material(layer), stalk_xf, stalk_col, node)
	_batch_mmi(layer, "DryGrassPlume", _shared_stone_mesh(layer), _drygrass_material(layer), plume_xf, plume_col, node)



## Broadleaf understory (round 15): a tall rosette of big paddle leaves
## ("Broadleaf") fanned around a pale stem ("BroadleafStem"). The h_bl record
## (0.70-1.30 m) and leaf length law keep the plant above the understory.
## Paint only; never harvested.
static func _batch_broadleaf_details(layer, list: Array, node: Node3D) -> void:
	var leaf_xf: Array = []
	var leaf_col: Array = []
	var stem_xf: Array = []
	var stem_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hbl: float = float(d["h_bl"])
		var ln: int = int(d.get("leaf_n", 7))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "BroadleafStem", _unit_cyl(layer), _broadleaf_material(layer), stem_xf, stem_col, node)
	_batch_mmi(layer, "Broadleaf", _shared_stone_mesh(layer), _broadleaf_material(layer), leaf_xf, leaf_col, node)



## Dwarf conifer sapling (round 15): a stack of dark blue-green needle tiers
## ("PineSapling") narrowing to a frosted leader, with pale frost caps
## ("PineFrost") on each tier. The h_p record (0.80-1.40 m) and the tier
## radius law shape the fir cone. Paint only; never harvested.
static func _batch_pinesapling_details(layer, list: Array, node: Node3D) -> void:
	var tier_xf: Array = []
	var tier_col: Array = []
	var frost_xf: Array = []
	var frost_col: Array = []
	for d in list:
		var up: Vector3 = d["dir"]
		var hp: float = float(d["h_p"])
		var tn: int = int(d.get("tier_n", 5))
		var tint: float = float(d.get("tint", 0.5))
		var frame: Basis = _tangent_basis(layer, up, float(d.get("yaw", 0.0)))
		var base: Vector3 = up * layer.detail_seat_radial(float(d["h"]), 0.02)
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
	_batch_mmi(layer, "PineSapling", _shared_stone_mesh(layer), _pinesapling_material(layer), tier_xf, tier_col, node)
	_batch_mmi(layer, "PineFrost", _shared_stone_mesh(layer), _pinesapling_material(layer), frost_xf, frost_col, node)



## Detail prop build: tufts go to the batch (below); the rest are small nodes.
## `_build_chunk` routes the near detail family through `_build_detail_batch`;
## this per-instance path stays for a direct `_build_instance` caller.
static func _build_detail(layer, inst: Dictionary, node: Node3D) -> void:
	_register_land_harvest(layer, inst)
	match int(inst.get("kind", -1)):
		KIND_FLOWER:
			_build_flower(layer, inst, node)
		KIND_MUSHROOM:
			_build_mushroom(layer, inst, node)
		KIND_MYCELIUM:
			_build_mycelium(layer, inst, node)
		KIND_SHELL:
			_build_shell(layer, inst, node)
		KIND_WRACK:
			_build_wrack(layer, inst, node)
		KIND_CATTAIL:
			_build_cattail(layer, inst, node)
		KIND_BUSH:
			_build_bush(layer, inst, node)
		KIND_ORE:
			_build_ore(layer, inst, node)
		KIND_CACTUS:
			_build_cactus(layer, inst, node)
		KIND_FERN:
			_build_fern(layer, inst, node)
		KIND_LOG:
			_build_log(layer, inst, node)
		KIND_REED:
			_build_reed(layer, inst, node)
		KIND_STUMP:
			_build_stump(layer, inst, node)
		KIND_BERRY:
			_build_berry(layer, inst, node)
		KIND_TALLGRASS:
			_build_tallgrass(layer, inst, node)
		KIND_PANSCRUB:
			_build_panscrub(layer, inst, node)
		KIND_LICHEN:
			_build_lichen(layer, inst, node)
		KIND_MARISCO:
			_build_marisco(layer, inst, node)
		KIND_WILDFLOWER:
			_build_wildflower(layer, inst, node)
		KIND_DRYGRASS:
			_build_drygrass(layer, inst, node)
		KIND_BROADLEAF:
			_build_broadleaf(layer, inst, node)
		KIND_PINESAPLING:
			_build_pinesapling(layer, inst, node)



## Round-12 biome flora paint (near batch + far proxy read the same owners).
## Pan scrub: dry sage/saltbush with a jaundiced sun-bleached lean per site.
static func _panscrub_col(layer, d: Dictionary) -> Color:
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
static func _wildflower_palette(layer) -> Array:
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



## T143 dry-species paint: olive through wheat gold to sun-cured tan. The
## gold mesh carries the dry-palette vertex gradient (straw root, wheat tip);
## this multiplier shifts a clump between olive hollows and golden rises.
static func _gold_tone_color(tone: float, dry: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var d: float = clampf(dry, 0.0, 1.0)
	var olive := Color(0.74 + 0.16 * t, 0.84 + 0.10 * t, 0.52 + 0.08 * (1.0 - t))
	var wheat := Color(0.96 + 0.10 * t, 0.86 + 0.08 * (1.0 - t), 0.58 + 0.09 * t)
	var tan := Color(1.06 + 0.08 * t, 0.82 + 0.10 * (1.0 - t), 0.42 + 0.08 * t)
	var c: Color = olive.lerp(wheat, smoothstep(0.22, 0.60, d))
	return c.lerp(tan, smoothstep(0.62, 0.95, d) * (0.35 + 0.45 * t))



## Shoreline reeds: deep green blades that straw off toward a dry bank.
static func _reed_tone_color(tone: float, dry: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var green := Color(0.80 + 0.20 * t, 0.94 + 0.10 * t, 0.70 + 0.18 * (1.0 - t))
	var straw := Color(0.98 + 0.06 * t, 0.92 + 0.06 * (1.0 - t), 0.64 + 0.10 * t)
	return green.lerp(straw, clampf(dry, 0.0, 1.0) * 0.45)



## Seed-head paint: wheat gold over dry fields, pale green-cream in lush
## grass, cream-tan plumes on the reeds.
static func _seed_tone_color(sp: int, tone: float, dry: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	var d: float = clampf(dry, 0.0, 1.0)
	match sp:
		GrassCarpet.SPECIES_REED:
			return Color(0.98 + 0.06 * t, 0.94 + 0.05 * t, 0.78 + 0.08 * (1.0 - t))
		GrassCarpet.SPECIES_GOLD, GrassCarpet.SPECIES_OLIVE:
			return Color(0.96 + 0.08 * t, 0.90 + 0.08 * (1.0 - t), 0.78 + 0.08 * d)
	return Color(0.86 + 0.10 * t, 0.92 + 0.06 * t, 0.74 + 0.10 * (1.0 - t))



## Wildflower paint: white daisies, butter-yellow, the pink-to-purple heath
## mix and the two T144 drift kinds (small pink, purple) on the one blossom
## mesh (the mesh's petals are white, its eye yellow, its stems green).
static func _bloom_tone_color(kind: int, pick: float) -> Color:
	match kind:
		GrassCarpet.BLOOM_BUTTER:
			return Color(1.0, 0.84, 0.26).lerp(Color(1.0, 0.92, 0.42), clampf((pick - 0.60) / 0.20, 0.0, 1.0))
		GrassCarpet.BLOOM_HEATH:
			return Color(0.96, 0.60, 0.74).lerp(Color(0.64, 0.36, 0.84), clampf((pick - 0.80) / 0.20, 0.0, 1.0))
		GrassCarpet.BLOOM_PINK:
			return Color(1.0, 0.60, 0.74).lerp(Color(1.0, 0.76, 0.86), clampf((pick - 0.15) / 0.30, 0.0, 1.0))
		GrassCarpet.BLOOM_PURPLE:
			return Color(0.66, 0.40, 0.92).lerp(Color(0.50, 0.32, 0.86), clampf((pick - 0.75) / 0.20, 0.0, 1.0))
	return Color(1.0, 0.985, 0.95)



## Red accent plant paint: near-white multiplier, the crimson lives in the mesh.
static func _red_accent_tone_color(tone: float) -> Color:
	var t: float = clampf(tone, 0.0, 1.0)
	return Color(0.92 + 0.12 * t, 0.90 + 0.14 * t, 0.90 + 0.10 * t)



## The tuft field: one MultiMesh per chunk (a node per blade would flood
## the tree; the retired streamer paints the field the same way).
static func _build_tuft_batch(layer, tufts: Array, node: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_tuft_mesh(layer)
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
		mm.set_instance_transform(i, Transform3D(b, dir * (layer.radius_m + layer.ground_lift + float(t["h"]))))
		var tone: float = fposmod(sin(dir.x * 97.3 + dir.z * 53.1 + yaw * 2.7) * 43758.5453, 1.0)
		mm.set_instance_color(i, _tuft_tone_color(tone, _clump_dry(dir, yaw)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Tufts"
	mmi.multimesh = mm
	mmi.material_override = _tuft_material(layer)
	node.add_child(mmi)



## The stone seat radial: the drawn surface (radius + ground_lift) plus the
## instance's terrain height and its half-bury offset. One owner for the
## formula, so the builder and the receipts cannot drift apart.
static func stone_seat_radial(layer, h: float, scale: float, flat: float) -> float:
	return layer.radius_m + layer.ground_lift + h + scale * flat * 0.35



## Loose ground stones: one MultiMesh per chunk (batched, so the density is
## nearly free). Small, flattened, stone-coloured -- the pebble/scree layer
## that keeps a plain from reading as a painted plane. No collider: a 0.2 m
## pebble is walk-over, and the landmark rocks keep their own colliders.
static func _build_stone_batch(layer, stones: Array, node: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_stone_mesh(layer)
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
		mm.set_instance_transform(i, Transform3D(b, dir * stone_seat_radial(layer, float(st["h"]), s, flat)))
		var shade: float = float(st["shade"])
		mm.set_instance_color(i, Color(shade + float(st["warm"]), shade, shade * 0.93))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Stones"
	mmi.multimesh = mm
	mmi.material_override = _stone_material(layer)
	node.add_child(mmi)



## The tangent frame at a surface direction (east/up/north, yawed). ONE owner:
## every oriented instance (tree, stone, far batch) is placed through it, so
## a prop can never be built in a frame the others do not share.
static func _tangent_basis(layer, up: Vector3, yaw: float) -> Basis:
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
static func _tangent_stretch(layer, up: Vector3, yaw: float, height: float) -> Basis:
	var f: Basis = _tangent_basis(layer, up, yaw)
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
static func _build_far_tree_batch(layer, trees: Array, node: Node3D) -> void:
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = _unit_cyl(layer)
	trunk_mm.instance_count = trees.size()
	var leafy: Array = []
	for i in range(trees.size()):
		var t: Dictionary = trees[i]
		var up: Vector3 = t["dir"]
		var sp: int = int(t["species"])
		var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
		var trunk_h: float = float(t["trunk_h"])
		var frame: Basis = _tangent_basis(layer, up, float(t["yaw"]))
		var seat: Vector3 = up * (layer.radius_m + layer.ground_lift + float(t["h"]))
		trunk_mm.set_instance_transform(i, Transform3D(
			frame.scaled(Vector3(0.18 * float(shape["trunk_w"]), trunk_h, 0.18 * float(shape["trunk_w"]))),
			seat + up * (trunk_h * 0.5)))
		if not bool(shape["bare"]):
			leafy.append({"t": t, "frame": frame, "up": up, "seat": seat, "trunk_h": trunk_h, "shape": shape})
	var trunk_mmi := MultiMeshInstance3D.new()
	trunk_mmi.name = "FarTrunks"
	trunk_mmi.multimesh = trunk_mm
	trunk_mmi.material_override = _bark_material(layer)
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
		var lobes2: Array = PropLayout._tree_variant_lobes(shape2, PropLayout._tree_variant(t2))
		var max_dy2: float = PropLayout._tree_max_dy(lobes2)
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
				"color": PropLayout._tree_lobe_color(t2, shape2, dy, max_dy2)})
	if leaves.is_empty():
		return
	var canopy_mm := MultiMesh.new()
	canopy_mm.transform_format = MultiMesh.TRANSFORM_3D
	canopy_mm.use_colors = true
	canopy_mm.mesh = _shared_stone_mesh(layer)
	canopy_mm.instance_count = leaves.size()
	for j in range(leaves.size()):
		var lf: Dictionary = leaves[j]
		canopy_mm.set_instance_transform(j, Transform3D(lf["basis"], lf["centre"]))
		canopy_mm.set_instance_color(j, lf["color"])
	var canopy_mmi := MultiMeshInstance3D.new()
	canopy_mmi.name = "FarCanopies"
	canopy_mmi.multimesh = canopy_mm
	canopy_mmi.material_override = _canopy_material(layer)
	node.add_child(canopy_mmi)



## FAR details: only the kinds that still read at 220 m are painted (bush,
## ore, cactus). Everything smaller is sub-pixel at that distance, so batch
## proxies for them would cost draws and show nothing. One MultiMesh per kind.
static func _build_near_tree_batch(layer, trees: Array, node: Node3D) -> void:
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
		var frame: Basis = _tangent_basis(layer, up, float(t["yaw"]))
		var seat: Vector3 = up * (layer.radius_m + layer.ground_lift + float(t["h"]))
		var w: float = float(shape["trunk_w"])
		trunk_x.append(Transform3D(frame.scaled(Vector3(0.14 * w, trunk_h, 0.14 * w)), seat + up * (trunk_h * 0.5)))
		flare_x.append(Transform3D(frame.scaled(Vector3(0.20 * w, 0.36, 0.20 * w)), seat + up * 0.14))
		if sp != TerrainGen.TreeSpecies.PALM:
			var lk: String = "limbs@%d@%d" % [sp, int(round(trunk_h * 16.0))]
			if not limbs_groups.has(lk):
				limbs_groups[lk] = {"mesh": _tree_limbs_mesh(layer, sp, shape, trunk_h, float(t["crown"])), "x": []}
			limbs_groups[lk]["x"].append(Transform3D(frame, seat))
		if not bool(shape["bare"]):
			var ck: String = "crown@%d@%d@%d" % [sp, int(round(float(t["crown"]) * 16.0)), posmod(PropLayout._tree_variant(t), 4)]
			if not canopy_groups.has(ck):
				canopy_groups[ck] = {"mesh": _tree_crown_mesh(layer, sp, shape, float(t["crown"]), PropLayout._tree_variant(t)),
						"mat": _canopy_tint_material(layer, PropLayout._tree_base_color(t, shape)), "x": []}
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
					vine_groups[hq] = {"mesh": _shared_cyl(layer, 0.035, 0.012, float(hq) / 16.0), "x": []}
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
	_add_mm(layer, node, "NearTrunks", _unit_cyl(layer), _bark_material(layer), trunk_x)
	_add_mm(layer, node, "NearFlares", _shared_cyl(layer, 0.20, 0.34, 0.36), _bark_material(layer), flare_x)
	for lk in limbs_groups.keys():
		_add_mm(layer, node, "NearLimbs", limbs_groups[lk]["mesh"], _bark_material(layer), limbs_groups[lk]["x"])
	for ck in canopy_groups.keys():
		_add_mm(layer, node, "NearCanopies", canopy_groups[ck]["mesh"], canopy_groups[ck]["mat"], canopy_groups[ck]["x"])
	for vk in vine_groups.keys():
		_add_mm(layer, node, "NearVines", vine_groups[vk]["mesh"], _vine_material(layer), vine_groups[vk]["x"])



static func _add_mm(layer, node: Node3D, label: String, mesh: Mesh, mat: Material, xforms: Array) -> void:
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



static func _build_far_detail_batch(layer, details: Array, node: Node3D) -> void:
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
		mm.mesh = _far_detail_mesh(layer, int(k))
		mm.instance_count = list.size()
		for i in range(list.size()):
			var d2: Dictionary = list[i]
			var up: Vector3 = d2["dir"]
			var seat: Vector3 = up * (layer.radius_m + layer.ground_lift + float(d2["h"]))
			var frame: Basis = _tangent_basis(layer, up, 0.0)
			match int(k):
				KIND_BUSH:
					var rb: float = float(d2["r_b"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(rb, rb * 0.8, rb)), seat + up * (rb * 0.25)))
					mm.set_instance_color(i, _detail_bush_col(layer, d2))
				KIND_PANSCRUB:
					var rp: float = float(d2["r_b"])
					var hp: float = float(d2["h_b"])
					mm.set_instance_transform(i, Transform3D(
						frame.scaled(Vector3(rp, hp * 0.55, rp)), seat + up * (hp * 0.42)))
					mm.set_instance_color(i, _panscrub_col(layer, d2))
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
		mmi.material_override = _far_detail_material(layer, int(k))
		node.add_child(mmi)



## The grass carpet: one MultiMesh per chunk (a node per blade would flood
## the tree; the retired streamer paints the field the same way). The mesh is a
## shared 3-blade cluster; per-site variance rides the transform (scale/yaw).
##
## T143: the carpet is a SET of layers over the same accepted sites:
##   "Grass"      lush green clumps (the pinned round-12 mesh + material)
##   "GrassLush"  the tall wide lush clump over the same sites
##   "GrassGold"  olive / golden / tan dry-species clumps (grass_blade.gdshader)
##   "GrassReeds" shoreline reeds (broad tall blades)
##   "GrassSeeds" sparse seed heads (second layer)
##   "GrassBlooms" sparse wildflower mix: white daisies, butter, pink/purple
##   "GrassRed"   a few red accent plants
## On the flat LOW tier only the three base layers are built. A layer node is
## only created when it has instances; a layer that vanished between the
## partial and the finished carpet is removed, so replacements never stack.
static func _build_grass_batch(layer, blades: Array, node: Node3D, key: int = -1) -> Node3D:
	var lush: Array = []
	var gold: Array = []
	var reed: Array = []
	var kelp: Array = []
	var ripples: Array = []
	for b in blades:
		if bool(b.get("ripple", false)):
			ripples.append(b)
		match int(b.get("species", GrassCarpet.SPECIES_LUSH)):
			GrassCarpet.SPECIES_GOLD, GrassCarpet.SPECIES_OLIVE:
				gold.append(b)
			GrassCarpet.SPECIES_REED:
				reed.append(b)
			GrassCarpet.SPECIES_KELP:
				kelp.append(b)
			_:
				lush.append(b)
	var flat: bool = not blades.is_empty() and bool(blades[0].get("flat", false))
	var built: Array = []
	var head: Node3D = null
	if not lush.is_empty():
		head = _grass_instances(layer, node, key, "Grass", lush, _shared_grass_mesh(layer),
			_grass_material(layer), "_grass_pinned")
		built.append("Grass")
		_grass_instances(layer, node, key, "GrassLush", lush, _shared_grass_lush_mesh(layer),
			_grass_lush_material(layer, flat), "_grass_lush")
		built.append("GrassLush")
	if not gold.is_empty():
		var gnode: Node3D = _grass_instances(layer, node, key, "GrassGold", gold, _shared_grass_gold_mesh(layer),
			_grass_gold_material(layer, flat), "_grass_gold")
		built.append("GrassGold")
		if head == null:
			head = gnode
	if not reed.is_empty():
		var rnode: Node3D = _grass_instances(layer, node, key, "GrassReeds", reed, _shared_reed_mesh(layer),
			_reed_material(layer, flat), "_grass_reed")
		built.append("GrassReeds")
		if head == null:
			head = rnode
	if not kelp.is_empty():
		# T146 submerged kelp / weed bed (standing water 1.0-2.8 m deep).
		var knode: Node3D = _grass_instances(layer, node, key, "GrassKelp", kelp, _shared_kelp_mesh(layer),
			_meadow_kelp_material(layer, flat), "_grass_kelp")
		built.append("GrassKelp")
		if head == null:
			head = knode
	if not ripples.is_empty():
		# T146: ripple rings at the waterline of every wading reed.
		_ripple_instances(layer, node, key, ripples)
		built.append("GrassRipples")
	if not flat:
		var seeds: Array = []
		var blooms: Array = []
		var reds: Array = []
		for b in blades:
			if bool(b.get("seed", false)):
				seeds.append(b)
			if int(b.get("bloom", GrassCarpet.BLOOM_NONE)) != GrassCarpet.BLOOM_NONE:
				blooms.append(b)
			if bool(b.get("red", false)):
				reds.append(b)
		if not seeds.is_empty():
			_grass_instances(layer, node, key, "GrassSeeds", seeds, _shared_seed_head_mesh(layer),
				_seed_head_material(layer), "_grass_seed")
			built.append("GrassSeeds")
		if not blooms.is_empty():
			_grass_instances(layer, node, key, "GrassBlooms", blooms, _shared_blossom_mesh(layer),
				_blossom_material(layer), "_grass_bloom")
			built.append("GrassBlooms")
		if not reds.is_empty():
			_grass_instances(layer, node, key, "GrassRed", reds, _shared_red_accent_mesh(layer),
				_red_accent_material(layer), "_grass_red")
			built.append("GrassRed")
	# A grass child the new carpet does not own is stale (partial -> finished).
	for cn in GrassCarpet.CHILD_NAMES:
		if built.has(cn):
			continue
		var stale = layer._chunk_child(key, cn) if key >= 0 else null
		if stale == null:
			stale = node.get_node_or_null(cn)
		if stale != null:
			if is_instance_valid(stale):
				if stale.get_parent() != null:
					stale.get_parent().remove_child(stale)
				stale.queue_free()
			if key >= 0:
				layer._chunk_child_set(key, cn, null)
	return head



## Build ONE grass layer's MultiMeshInstance3D from the site records and
## install it under the pinned child name. The pinned lush layer keeps the
## round-12 transform + `_grass_tone_color` law byte-for-byte; the T143
## layers read their scale / head yaw / paint from the classified record.
static func _grass_instances(layer, node: Node3D, key: int, child_name: String, items: Array,
		mesh: Mesh, mat: Material, mode: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in range(items.size()):
		var b: Dictionary = items[i]
		var dir: Vector3 = b["dir"]
		var up: Vector3 = dir
		var hint := Vector3(0, 1, 0)
		if absf(up.dot(hint)) > 0.999:
			hint = Vector3(1, 0, 0)
		var east: Vector3 = (hint - up * hint.dot(up)).normalized()
		var seat: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(b["h"]))
		var yaw: float = float(b["yaw"])
		var tone: float = float(b.get("tone", 0.5))
		var dry: float = float(b.get("dry", _clump_dry(dir, yaw)))
		var sc: float = float(b["scale"])
		var use_yaw: float = yaw
		var col: Color = _grass_tone_color(tone, dry)
		match mode:
			"_grass_lush":
				col = _grass_tone_color(tone, dry)
			"_grass_gold":
				col = _gold_tone_color(tone, dry)
			"_grass_reed":
				col = _reed_tone_color(tone, dry)
			"_grass_seed":
				sc = float(b.get("seed_scale", 0.9))
				use_yaw = float(b.get("head_yaw", yaw))
				col = _seed_tone_color(int(b.get("species", GrassCarpet.SPECIES_LUSH)), tone, dry)
			"_grass_bloom":
				sc = float(b.get("bloom_scale", 1.0))
				use_yaw = float(b.get("head_yaw", yaw))
				var bkind: int = int(b.get("bloom", GrassCarpet.BLOOM_DAISY))
				# T144: daisies carry the big white heads, the pink/purple
				# drift kinds and buttercups read smaller (small pink).
				if bkind == GrassCarpet.BLOOM_PINK or bkind == GrassCarpet.BLOOM_PURPLE or bkind == GrassCarpet.BLOOM_HEATH:
					sc *= 0.80
				elif bkind == GrassCarpet.BLOOM_BUTTER:
					sc *= 0.88
				col = _bloom_tone_color(bkind, float(b.get("hue", 0.5)))
			"_grass_red":
				sc = float(b.get("red_scale", 1.0))
				use_yaw = float(b.get("head_yaw", yaw))
				col = _red_accent_tone_color(tone)
			"_grass_kelp":
				col = _kelp_tone_color(tone)
		var basis := Basis(east, up, east.cross(up)).rotated(up, use_yaw).scaled(Vector3.ONE * sc)
		mm.set_instance_transform(i, Transform3D(basis, seat))
		mm.set_instance_color(i, col)
	var old = layer._chunk_child(key, child_name) if key >= 0 else null
	if old == null:
		old = node.get_node_or_null(child_name)
	if old != null:
		# Detach before freeing: a queued node keeps its name until the frame
		# ends, so the new layer would be renamed and the band (which looks
		# the layer up by name) would re-derive the chunk forever, stacking
		# carpets.
		if is_instance_valid(old):
			if old.get_parent() != null:
				old.get_parent().remove_child(old)
			old.queue_free()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = child_name
	mmi.multimesh = mm
	mmi.material_override = mat
	node.add_child(mmi)
	if key >= 0:
		layer._chunk_child_set(key, child_name, mmi)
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
static func _shared_grass_mesh(layer) -> Mesh:
	var key: String = "grass_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 dry-species clump: the same crossed-plane clump law as the lush
## carpet (17 blades x 2 planes = 34 tris, 102 verts, every normal the ground's
## (0, 1, 0), one colour per vertex), but taller and painted in the dry palette:
## straw-dark root -> wheat / tan tip. The per-instance `_gold_tone_color`
## multiplier shifts a clump from olive hollows to golden rises.
static func _shared_grass_gold_mesh(layer) -> Mesh:
	var key: String = "grass_gold_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6D1D61
	var blade_normal := Vector3.UP
	var root_col := Color(0.24, 0.19, 0.09)
	var tip_a := Color(0.64, 0.50, 0.24)
	var tip_b := Color(0.88, 0.72, 0.40)
	var blades: int = 17
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.24, 0.24)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var tall: bool = (b % 2) == 0
		var ring: float = rng.randf_range(0.02, 0.36) if tall else rng.randf_range(0.0, 0.18)
		var h: float = rng.randf_range(0.58, 1.14) if tall else rng.randf_range(0.28, 0.54)
		var lean: float = rng.randf_range(0.10, 0.38) if tall else rng.randf_range(0.04, 0.16)
		var wide: float = rng.randf_range(0.030, 0.054) if tall else rng.randf_range(0.020, 0.036)
		var tone: float = rng.randf()
		var root: Vector3 = radial * ring
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		var hue := Color(1.0 + (tone - 0.5) * 0.20, 1.0, 1.0 - (tone - 0.5) * 0.20)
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
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 tall lush clump: the pinned 7-blade "Grass" clump carries the round-12
## contract, and this taller, finer 17-blade clump (34 tris, 102 verts) rides
## the same lush sites on grass_blade.gdshader so a green meadow reads as
## tall grass, not short turf. Same dry-tone paint as the pinned clump.
static func _shared_grass_lush_mesh(layer) -> Mesh:
	var key: String = "grass_lush_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6C5A61
	var blade_normal := Vector3.UP
	var root_col := Color(0.10, 0.20, 0.07)
	var tip_a := Color(0.30, 0.48, 0.16)
	var tip_b := Color(0.50, 0.62, 0.26)
	var blades: int = 17
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.24, 0.24)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var tall: bool = (b % 2) == 0
		var ring: float = rng.randf_range(0.02, 0.36) if tall else rng.randf_range(0.0, 0.18)
		var h: float = rng.randf_range(0.54, 1.10) if tall else rng.randf_range(0.26, 0.52)
		var lean: float = rng.randf_range(0.10, 0.36) if tall else rng.randf_range(0.04, 0.16)
		var wide: float = rng.randf_range(0.030, 0.052) if tall else rng.randf_range(0.020, 0.036)
		var tone: float = rng.randf()
		var root: Vector3 = radial * ring
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		var hue := Color(1.0 + (tone - 0.5) * 0.18, 1.0, 1.0 - (tone - 0.5) * 0.24)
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
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 shoreline reed stand: 9 broad tall blades (18 tris), deep green root
## to green-straw tips, fanned wider so a wading stand reads as a thicket at
## 20 m; the plumes ride the seed-head layer.
static func _shared_reed_mesh(layer) -> Mesh:
	var key: String = "reed_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x2EED51
	var blade_normal := Vector3.UP
	var root_col := Color(0.10, 0.17, 0.07)
	var tip_a := Color(0.34, 0.48, 0.20)
	var tip_b := Color(0.58, 0.60, 0.30)
	var blades: int = 9
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.20, 0.20)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var ring: float = rng.randf_range(0.0, 0.20)
		var h: float = rng.randf_range(0.84, 1.36)
		var lean: float = rng.randf_range(0.14, 0.42)
		var wide: float = rng.randf_range(0.050, 0.090)
		var tone: float = rng.randf()
		var root: Vector3 = radial * ring
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		for plane in range(2):
			var wv: Vector3 = (side * wide) if plane == 0 else (radial * wide * 0.85)
			st.set_normal(blade_normal)
			st.set_color(root_col)
			st.add_vertex(root - wv)
			st.set_normal(blade_normal)
			st.set_color(root_col)
			st.add_vertex(root + wv)
			st.set_normal(blade_normal)
			st.set_color(tip_col)
			st.add_vertex(tip)
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T146 KELP / submerged weed bed: 6 broad ribbon blades (0.55-1.55 m) over a
## 0.26 m root disc, each blade a two-segment curved ribbon (root -> mid ->
## tip, 4 tris a side), root dark olive green -> sunlit green tip, every
## normal the ground's (0, 1, 0). 48 tris, 108 verts. Zero textures; the
## still-water sheet's depth falloff reads it as the blue-green kelp bed.
static func _shared_kelp_mesh(layer) -> Mesh:
	var key: String = "kelp_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4E1B77
	var nrm := Vector3.UP
	# T160: dark root, lit leaf and a sunlit green tip (was 0.035/0.10/0.20-0.34:
	# the bed read as dim teal silhouettes against the underwater sheet).
	var root_col := Color(0.035, 0.085, 0.045)
	var mid_col := Color(0.15, 0.34, 0.13)
	var tip_a := Color(0.32, 0.58, 0.20)
	var tip_b := Color(0.55, 0.74, 0.28)
	var blades: int = 6
	for b in range(blades):
		var ang: float = TAU * (float(b) + rng.randf_range(-0.25, 0.25)) / float(blades)
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var root: Vector3 = radial * rng.randf_range(0.02, 0.24)
		var h: float = rng.randf_range(0.55, 1.55)
		var lean: float = rng.randf_range(0.10, 0.36)
		var wide: float = rng.randf_range(0.055, 0.105)
		var tone: float = rng.randf()
		var mid: Vector3 = root + radial * (lean * 0.35) + Vector3(0.0, h * 0.55, 0.0)
		var tip: Vector3 = root + radial * lean + Vector3(0.0, h, 0.0)
		var tip_col: Color = tip_a.lerp(tip_b, tone)
		for plane in range(2):
			var wv: Vector3 = (side * (wide * 0.55)) if plane == 0 else (radial * (wide * 0.45))
			var wm: Vector3 = wv * 1.45
			# root -> mid (a quad)
			for tri in [[root - wv, root + wv, mid + wm], [root - wv, mid + wm, mid - wm]]:
				var cols: Array = [root_col, root_col, mid_col]
				for k in range(3):
					st.set_normal(nrm)
					st.set_color(cols[k])
					st.add_vertex(tri[k])
			# mid -> tip (a triangle)
			for tri in [[mid - wm, mid + wm, tip]]:
				var cols2: Array = [mid_col, mid_col, tip_col]
				for k in range(3):
					st.set_normal(nrm)
					st.set_color(cols2[k])
					st.add_vertex(tri[k])
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T146 REED RIPPLE quad: one flat 1 m quad in the model XZ plane (model +Y
## up), 4 verts / 2 tris, normal +Y. The ripple shader draws two expanding
## rings from the reed base; each wading reed scales it 0.7-1.2 m.
static func _shared_ripple_mesh(layer) -> Mesh:
	var key: String = "reed_ripple_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nrm := Vector3.UP
	var corners: Array = [Vector3(-0.5, 0.0, -0.5), Vector3(0.5, 0.0, -0.5), Vector3(0.5, 0.0, 0.5), Vector3(-0.5, 0.0, 0.5)]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(nrm)
		st.set_color(Color.WHITE)
		st.add_vertex(corners[idx])
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 seed head: a clump of three stalks (0.72-0.90 m) in a 0.20 m root
## disc, each a tapered crossed stem topped by a feathery panicle: two
## crossed lanceolate rachis cards (to 0.97 m) and 8 drooping spikelet blades
## fanned around the top third. 42 tris, 126 verts, every normal the ground's
## (0, 1, 0). Painted in wheat / cream tones; the per-instance
## `_seed_tone_color` sets wheat, pale green or reed-plume cream. Reads as a
## plume at 20 m.
static func _shared_seed_head_mesh(layer) -> Mesh:
	var key: String = "seed_head_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EEDCA
	var nrm := Vector3.UP
	var stem_root := Color(0.30, 0.24, 0.11)
	var stem_top := Color(0.66, 0.58, 0.32)
	var plume_base := Color(0.80, 0.72, 0.44)
	var plume_tip := Color(0.99, 0.93, 0.70)
	for s in range(3):
		var ra: float = TAU * float(s) / 3.0 + rng.randf_range(-0.4, 0.4)
		var root: Vector3 = Vector3(cos(ra), 0.0, sin(ra)) * rng.randf_range(0.0, 0.11)
		var la: float = ra + rng.randf_range(-0.6, 0.6)
		var lean_dir := Vector3(cos(la), 0.0, sin(la))
		var lean: float = rng.randf_range(0.06, 0.18)
		var h: float = rng.randf_range(0.72, 0.90)
		var top: Vector3 = root + lean_dir * lean + Vector3(0.0, h, 0.0)
		for plane in range(2):
			var wv: Vector3 = Vector3(0.013, 0.0, 0.0) if plane == 0 else Vector3(0.0, 0.0, 0.013)
			st.set_normal(nrm)
			st.set_color(stem_root)
			st.add_vertex(root - wv)
			st.set_normal(nrm)
			st.set_color(stem_root)
			st.add_vertex(root + wv)
			st.set_normal(nrm)
			st.set_color(stem_top)
			st.add_vertex(top + wv * 0.6)
		# Feathery rachis: two crossed cards fanned along the stalk top.
		var y0: float = h * 0.56
		var axis_a: Vector3 = (top - root).normalized()
		var tip_top: Vector3 = top + axis_a * 0.07
		var mid_a: Vector3 = (root + lean_dir * (lean * 0.78) + Vector3(0.0, (y0 + h + 0.07) * 0.5, 0.0))
		for plane in range(2):
			var perp: Vector3 = lean_dir.cross(Vector3.UP) if plane == 0 else lean_dir
			var wm: Vector3 = perp * 0.026
			st.set_normal(nrm)
			st.set_color(plume_base)
			st.add_vertex(root + lean_dir * (lean * 0.56) + Vector3(0.0, y0, 0.0) - perp * 0.006)
			st.set_normal(nrm)
			st.set_color(plume_base)
			st.add_vertex(mid_a - wm)
			st.set_normal(nrm)
			st.set_color(plume_tip)
			st.add_vertex(mid_a + wm)
			st.set_normal(nrm)
			st.set_color(plume_base)
			st.add_vertex(root + lean_dir * (lean * 0.56) + Vector3(0.0, y0, 0.0) - perp * 0.006)
			st.set_normal(nrm)
			st.set_color(plume_tip)
			st.add_vertex(mid_a + wm)
			st.set_normal(nrm)
			st.set_color(plume_tip)
			st.add_vertex(tip_top + perp * 0.008)
		# Drooping spikelets fanned around the top third of the stalk.
		for sp in range(8):
			var sa: float = TAU * (float(sp) + rng.randf_range(-0.3, 0.3)) / 8.0
			var radial := Vector3(cos(sa), 0.0, sin(sa))
			var side := Vector3(-sin(sa), 0.0, cos(sa))
			var f: float = float(sp) / 7.0
			var base_y: float = y0 + (h + 0.05 - y0) * (0.15 + 0.80 * f)
			var base: Vector3 = root + lean_dir * (lean * (0.56 + 0.40 * f)) + Vector3(0.0, base_y, 0.0)
			var reach: float = rng.randf_range(0.09, 0.15) * (1.0 - 0.35 * f)
			var lift: float = rng.randf_range(-0.09, 0.03) - 0.05 * f
			var tip: Vector3 = base + radial * reach + Vector3(0.0, lift, 0.0)
			var half: Vector3 = side * rng.randf_range(0.012, 0.020) + radial * 0.038
			st.set_normal(nrm)
			st.set_color(plume_base)
			st.add_vertex(base - side * 0.006)
			st.set_normal(nrm)
			st.set_color(plume_base)
			st.add_vertex(base + half)
			st.set_normal(nrm)
			st.set_color(plume_tip.lerp(plume_base, rng.randf_range(0.0, 0.3)))
			st.add_vertex(tip)
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 wildflower head: a clump of three flowers on stems 0.38-0.70 m tall
## within a 0.14 m root disc. Each head is a daisy-like face (8 diamond
## petals around a domed yellow eye, radius 0.11-0.14 m, tilted 18-30 degrees
## toward the eye so it reads at 20 m) with a pair of green sepals. 72 tris,
## 216 verts. Petals are painted near white so `_bloom_tone_color` turns the
## head white (daisy), butter yellow, pink or purple; stems stay green.
static func _shared_blossom_mesh(layer) -> Mesh:
	var key: String = "blossom_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xD4157
	var nrm := Vector3.UP
	var stem_root := Color(0.10, 0.24, 0.07)
	var stem_top := Color(0.26, 0.42, 0.14)
	var petal_base := Color(0.96, 0.95, 0.90)
	var petal_tip := Color(1.0, 0.99, 0.95)
	var eye_c := Color(0.98, 0.80, 0.20)
	var eye_r := Color(0.72, 0.46, 0.08)
	for f in range(3):
		var fa: float = TAU * float(f) / 3.0 + rng.randf_range(-0.5, 0.5)
		var root: Vector3 = Vector3(cos(fa), 0.0, sin(fa)) * (0.0 if f == 0 else rng.randf_range(0.06, 0.14))
		var stem_h: float = rng.randf_range(0.40, 0.60) if f > 0 else rng.randf_range(0.52, 0.62)
		var lean_dir := Vector3(cos(fa + 1.3), 0.0, sin(fa + 1.3))
		var top: Vector3 = root + lean_dir * rng.randf_range(0.02, 0.08) + Vector3(0.0, stem_h, 0.0)
		for plane in range(2):
			var wv: Vector3 = Vector3(0.010, 0.0, 0.0) if plane == 0 else Vector3(0.0, 0.0, 0.010)
			st.set_normal(nrm)
			st.set_color(stem_root)
			st.add_vertex(root - wv)
			st.set_normal(nrm)
			st.set_color(stem_root)
			st.add_vertex(root + wv)
			st.set_normal(nrm)
			st.set_color(stem_top)
			st.add_vertex(top + wv * 0.6)
		# Calyx: two small green sepals under the head.
		for sv in range(2):
			var sdir := Vector3(cos(fa + float(sv) * PI), 0.0, sin(fa + float(sv) * PI))
			var sperp := Vector3(-sdir.z, 0.0, sdir.x)
			st.set_normal(nrm)
			st.set_color(stem_top)
			st.add_vertex(top - sperp * 0.018)
			st.set_normal(nrm)
			st.set_color(stem_top)
			st.add_vertex(top + sperp * 0.018)
			st.set_normal(nrm)
			st.set_color(stem_top * 1.12)
			st.add_vertex(top + sdir * 0.055 + Vector3(0.0, 0.020, 0.0))
		var c: Vector3 = top + Vector3(0.0, 0.030, 0.0)
		var tilt: float = deg_to_rad(rng.randf_range(16.0, 30.0))
		var yaw: float = rng.randf_range(0.0, TAU)
		var pu: Vector3 = (Vector3(1.0, 0.0, 0.0) * cos(yaw) + Vector3(0.0, 0.0, 1.0) * sin(yaw)).normalized()
		var pv: Vector3 = (Vector3(0.0, sin(tilt), 0.0) + pu.cross(Vector3.UP) * cos(tilt)).normalized()
		var an: Vector3 = pu.cross(pv).normalized()
		var head_r: float = rng.randf_range(0.110, 0.140)
		var petals: int = 8
		for p in range(petals):
			var ang: float = TAU * (float(p) + rng.randf_range(-0.12, 0.12)) / float(petals)
			var d: Vector3 = pu * cos(ang) + pv * sin(ang)
			var perp: Vector3 = -pu * sin(ang) + pv * cos(ang)
			var inner: Vector3 = c + d * 0.012
			var mid: Vector3 = c + d * (head_r * 0.58)
			var tp: Vector3 = c + d * head_r
			var hw: Vector3 = perp * (head_r * 0.17)
			st.set_normal(nrm)
			st.set_color(petal_base)
			st.add_vertex(inner)
			st.set_normal(nrm)
			st.set_color(petal_tip)
			st.add_vertex(mid + hw)
			st.set_normal(nrm)
			st.set_color(petal_tip)
			st.add_vertex(tp)
			st.set_normal(nrm)
			st.set_color(petal_base)
			st.add_vertex(inner)
			st.set_normal(nrm)
			st.set_color(petal_tip)
			st.add_vertex(tp)
			st.set_normal(nrm)
			st.set_color(petal_tip)
			st.add_vertex(mid - hw)
		var ec: Vector3 = c + an * 0.010
		var eye_rad: float = head_r * 0.37
		var ring: int = 4
		for p in range(ring):
			var a0: float = TAU * float(p) / float(ring)
			var a1: float = TAU * float(p + 1) / float(ring)
			var r0: Vector3 = ec + (pu * cos(a0) + pv * sin(a0)) * eye_rad
			var r1: Vector3 = ec + (pu * cos(a1) + pv * sin(a1)) * eye_rad
			st.set_normal(nrm)
			st.set_color(eye_c)
			st.add_vertex(ec)
			st.set_normal(nrm)
			st.set_color(eye_r)
			st.add_vertex(r0)
			st.set_normal(nrm)
			st.set_color(eye_r)
			st.add_vertex(r1)
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## T144 red accent plant: a crimson rosette of 8 diamond leaves (to 0.30 m
## reach) and 4 stems with 4-spike crimson heads up to 0.62 m (40 tris, 120
## verts). Sparse by law (a few per chunk), so the carpet carries scattered
## red accents like the references while the plants read at 20 m.
static func _shared_red_accent_mesh(layer) -> Mesh:
	var key: String = "red_accent_mesh"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x2EDACC
	var nrm := Vector3.UP
	var leaf_base := Color(0.34, 0.05, 0.04)
	var leaf_tip := Color(0.88, 0.15, 0.09)
	for l in range(8):
		var ang: float = TAU * (float(l) + rng.randf_range(-0.20, 0.20)) / 8.0
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var r0: float = rng.randf_range(0.02, 0.05)
		var r1: float = rng.randf_range(0.19, 0.30)
		var mid_r: float = r0 + (r1 - r0) * 0.55
		var y1: float = rng.randf_range(0.12, 0.28)
		var w: float = rng.randf_range(0.030, 0.048)
		var b0: Vector3 = radial * r0 + Vector3(0.0, 0.02, 0.0)
		var m0: Vector3 = radial * mid_r - side * w + Vector3(0.0, y1 * 0.55, 0.0)
		var m1: Vector3 = radial * mid_r + side * w + Vector3(0.0, y1 * 0.55, 0.0)
		var tp: Vector3 = radial * r1 + Vector3(0.0, y1, 0.0)
		st.set_normal(nrm)
		st.set_color(leaf_base)
		st.add_vertex(b0)
		st.set_normal(nrm)
		st.set_color(leaf_base)
		st.add_vertex(m1)
		st.set_normal(nrm)
		st.set_color(leaf_tip)
		st.add_vertex(tp)
		st.set_normal(nrm)
		st.set_color(leaf_base)
		st.add_vertex(b0)
		st.set_normal(nrm)
		st.set_color(leaf_tip)
		st.add_vertex(tp)
		st.set_normal(nrm)
		st.set_color(leaf_base)
		st.add_vertex(m0)
	var stem_col := Color(0.24, 0.20, 0.10)
	var head_col := Color(0.94, 0.16, 0.10)
	for s in range(4):
		var ang: float = TAU * (float(s) + rng.randf_range(0.1, 0.5)) / 4.0
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang))
		var top_y: float = rng.randf_range(0.46, 0.58)
		var foot: Vector3 = radial * 0.05
		var neck: Vector3 = radial * rng.randf_range(0.08, 0.15) + Vector3(0.0, top_y, 0.0)
		for plane in range(2):
			var sw: Vector3 = side * 0.010 if plane == 0 else radial * 0.008
			st.set_normal(nrm)
			st.set_color(stem_col)
			st.add_vertex(foot - sw)
			st.set_normal(nrm)
			st.set_color(stem_col)
			st.add_vertex(foot + sw)
			st.set_normal(nrm)
			st.set_color(head_col)
			st.add_vertex(neck)
		for hp in range(4):
			var ha: float = ang + TAU * float(hp) / 4.0
			var hd := Vector3(cos(ha), 0.30, sin(ha)).normalized()
			var hperp := Vector3(-sin(ha), 0.0, cos(ha))
			st.set_normal(nrm)
			st.set_color(head_col * 0.82)
			st.add_vertex(neck - hperp * 0.014)
			st.set_normal(nrm)
			st.set_color(head_col * 0.82)
			st.add_vertex(neck + hperp * 0.014)
			st.set_normal(nrm)
			st.set_color(head_col * 1.10)
			st.add_vertex(neck + hd * 0.060)
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## One cached foliage wind material (the shader above, quantised params):
## `tint` is the material paint, `strength` the tip sway in world metres,
## `root_y`/`span` the local-space sway band, `translucency` the tip lift,
## `far_start`/`far_end` the optional camera-distance fade band for blossoms
## (0/0 leaves the batch at full range, the default for grass and trees).
## The shader is LIT (no unshaded, no emission) and paints ALBEDO from
## COLOR * tint, the same law as StandardMaterial3D.vertex_color_use_as_albedo.
static func _foliage_material(layer, key: String, tint: Color, strength: float, root_y: float,
		span: float, translucency: float, speed: float = 1.6, phase: float = 0.0,
		far_start: float = 0.0, far_end: float = 0.0) -> ShaderMaterial:
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = mat
	return mat



## Single meadow flowers (KIND_FLOWER): the same paint as the plain detail
## material, with the blossom fade so a field of 10 cm heads turns back into
## meadow past ~40 m instead of sparkling as confetti. Sway is disabled here:
## each stem and head is its own instance, so they must stay locked together.
static func _flower_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "flower_mat", Color.WHITE, 0.0, 0.0, 0.42, 0.16, 1.4, 0.9, 14.0, 40.0)



## Round-12 biome-flora wind materials: one cached wind material per kind, each
## with its own phase offset and sway band so the four new batches never tick
## in step with each other or with the meadow carpet.
static func _panscrub_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "panscrub_mat", Color.WHITE, 0.030, 0.0, 0.85, 0.16, 1.05, 1.7)



static func _lichen_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "lichen_mat", Color.WHITE, 0.020, 0.0, 0.65, 0.14, 0.90, 2.6)



static func _marisco_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "marisco_mat", Color.WHITE, 0.075, 0.0, 1.50, 0.24, 1.45, 3.4)



static func _wildflower_material(layer) -> ShaderMaterial:
	# The drift patch stays rich at close range and melts into the meadow
	# from 22 m to 64 m, so mid/far drifts stop reading as confetti dots.
	return _foliage_material(layer, "wildflower_mat", Color.WHITE, 0.060, 0.0, 0.85, 0.34, 1.65, 5.1, 22.0, 64.0)



## Round-15 biome-flora wind materials: one cached material per kind, each
## with its own phase so the three new drifts never sway in step.
static func _drygrass_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "drygrass_mat", Color.WHITE, 0.085, 0.0, 1.10, 0.22, 1.35, 6.3)



static func _broadleaf_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "broadleaf_mat", Color.WHITE, 0.050, 0.0, 1.30, 0.20, 1.05, 7.7)



static func _pinesapling_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "pinesapling_mat", Color.WHITE, 0.030, 0.0, 1.40, 0.14, 0.80, 8.9)



## The grass carpet's material: the foliage wind shader (cull_disabled lives
## in the shader -- blades are two-sided cards; the ground convention does not
## apply to a prop). COLOR carries the clump gradient times the per-instance
## tint, so a meadow still reads as many greens.
static func _grass_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "grass_mat", Color.WHITE, 0.115, 0.0, 0.55, 0.38, 1.75)



## T143: one cached grass_blade.gdshader material (zero texture units, WebGL2
## safe). `wind_dir` / `wind_gust_dir` / `gust` are the SAME constants the
## base carpet material above sets, so every grass layer reads one wind
## direction and one global TIME. `flat` selects the flatter LOW-tier look
## (one sway harmonic, no flutter, shallow bend, steadier gust).
static func _blade_material(layer, key: String, tint: Color, strength: float, span: float,
		translucency: float, speed: float, phase: float, bend: float,
		far_start: float, far_end: float, flat: bool) -> ShaderMaterial:
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := ShaderMaterial.new()
	mat.shader = GrassBladeShader
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("wind_strength", strength)
	mat.set_shader_parameter("root_y", 0.0)
	mat.set_shader_parameter("wind_height", span)
	mat.set_shader_parameter("wind_speed", speed)
	mat.set_shader_parameter("wind_dir", Vector2(1.0, 0.25))
	mat.set_shader_parameter("wind_gust_dir", Vector2(0.35, -0.85))
	mat.set_shader_parameter("gust", 0.6)
	mat.set_shader_parameter("wind_phase", phase)
	mat.set_shader_parameter("wind_flat", 1.0 if flat else 0.0)
	mat.set_shader_parameter("bend", bend)
	mat.set_shader_parameter("translucency", translucency)
	mat.set_shader_parameter("roughness", 1.0)
	mat.set_shader_parameter("specular", 0.1)
	mat.set_shader_parameter("far_fade_start", far_start)
	mat.set_shader_parameter("far_fade_end", far_end)
	mat.set_shader_parameter("far_fade_tint", Color(0.46, 0.48, 0.28))
	layer._mesh_registry[key] = mat
	return mat



static func _grass_gold_material(layer, flat: bool = false) -> ShaderMaterial:
	return _blade_material(layer, "grass_gold_mat_flat" if flat else "grass_gold_mat", Color.WHITE,
		0.14, 0.90, 0.42, 1.55, 0.9, 1.0, 0.0, 0.0, flat)



static func _grass_lush_material(layer, flat: bool = false) -> ShaderMaterial:
	return _blade_material(layer, "grass_lush_mat_flat" if flat else "grass_lush_mat", Color.WHITE,
		0.13, 0.95, 0.40, 1.70, 0.3, 1.0, 0.0, 0.0, flat)



static func _reed_material(layer, flat: bool = false) -> ShaderMaterial:
	return _blade_material(layer, "reed_mat_flat" if flat else "reed_mat", Color.WHITE,
		0.17, 1.25, 0.36, 1.35, 1.7, 1.0, 0.0, 0.0, flat)



static func _seed_head_material(layer) -> ShaderMaterial:
	return _blade_material(layer, "seedhead_mat", Color.WHITE,
		0.20, 0.88, 0.55, 1.5, 2.4, 1.0, 0.0, 0.0, false)



static func _blossom_material(layer) -> ShaderMaterial:
	return _blade_material(layer, "blossom_mat", Color.WHITE,
		0.16, 0.62, 0.50, 1.6, 3.1, 0.5, 24.0, 64.0, false)



static func _red_accent_material(layer) -> ShaderMaterial:
	return _blade_material(layer, "redaccent_mat", Color.WHITE,
		0.11, 0.46, 0.35, 1.4, 3.9, 0.6, 0.0, 0.0, false)



## T146 kelp material: the grass-blade wind shader with a slow underwater
## sway and a cool blue-green tint on the blades (the still-water sheet's depth
## falloff adds the rest). Zero textures, WebGL2 safe.
## T160: the tint moved from cool blue-green (0.62, 0.86, 0.84) to a lit
## weed-bed green (0.74, 0.94, 0.72), so the clumps read green against the
## teal sheet instead of melting into it.
static func _meadow_kelp_material(layer, flat: bool = false) -> ShaderMaterial:
	return _blade_material(layer, "kelp_mat_flat" if flat else "kelp_mat", Color(0.74, 0.94, 0.72),
		0.20, 1.25, 0.30, 0.85, 4.6, 0.9, 0.0, 0.0, flat)



## T146 kelp per-instance paint: deep green -> teal, never dry.
static func _kelp_tone_color(tone: float) -> Color:
	# T160: per-clump paint spread widened and lifted (was 0.26-0.44 R): the
	# clumps carry more contrast between strands inside one bed.
	var a := Color(0.34, 0.56, 0.32)
	var b := Color(0.60, 0.78, 0.46)
	return a.lerp(b, clampf(tone, 0.0, 1.0))



## T146 reed ripple material: data/shaders/reed_ripple.gdshader (unshaded
## blend, zero textures); falls back to null when the file is absent.
const REED_RIPPLE_SHADER_PATH: String = "res://data/shaders/reed_ripple.gdshader"

static func _ripple_material(layer) -> Material:
	var key: String = "reed_ripple_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat: Material = null
	if ResourceLoader.exists(REED_RIPPLE_SHADER_PATH):
		var sh: Shader = load(REED_RIPPLE_SHADER_PATH) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_meta("reed_ripple", true)
			mat = sm
	layer._mesh_registry[key] = mat
	return mat



## T146: build the GrassRipples child of a grass chunk: one flat ring quad per
## wading reed seated 3.5 cm above its own water surface (the blade's "ws").
static func _ripple_instances(layer, node: Node3D, key: int, ripples: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _shared_ripple_mesh(layer)
	mm.instance_count = ripples.size()
	for i in range(ripples.size()):
		var b: Dictionary = ripples[i]
		var dir: Vector3 = b["dir"]
		var up: Vector3 = dir
		var hint := Vector3(0, 1, 0)
		if absf(up.dot(hint)) > 0.999:
			hint = Vector3(1, 0, 0)
		var east: Vector3 = (hint - up * hint.dot(up)).normalized()
		var ws: float = float(b.get("ws", b.get("h", 0.0)))
		var seat: Vector3 = dir * (layer.radius_m + layer.ground_lift + ws + 0.035)
		var sc: float = 0.70 + 0.55 * float(b.get("tone", 0.5))
		var basis := Basis(east, up, east.cross(up)).rotated(up, float(b.get("yaw", 0.0))).scaled(Vector3.ONE * sc)
		mm.set_instance_transform(i, Transform3D(basis, seat))
		mm.set_instance_color(i, Color.WHITE)
	var old = layer._chunk_child(key, "GrassRipples") if key >= 0 else null
	if old == null:
		old = node.get_node_or_null("GrassRipples")
	if old != null:
		if is_instance_valid(old):
			if old.get_parent() != null:
				old.get_parent().remove_child(old)
			old.queue_free()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GrassRipples"
	mmi.multimesh = mm
	mmi.material_override = _ripple_material(layer)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mmi)
	if key >= 0:
		layer._chunk_child_set(key, "GrassRipples", mmi)
	return mmi



## A tuft: a small vertex-graded blade clump (rooted at the ground, model +Y
## up like the grass carpet) so the detail layer reads as a thicker clump of
## grass rather than a smooth green cone. Vertex colours are LINEAR albedo,
## so the tips stay a deep green (the old 0.44/0.55/0.22 authored linear
## read as a pale yellow-white spike once tonemapped), and the blades are
## shorter and denser: a rooted clump, not a thin pale spike.
static func _shared_tuft_mesh(layer) -> Mesh:
	var key: String = "tuft"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## A unit cylinder (r=1, h=1, origin-centred): the far tree batch and the
## cactus proxy scale it per instance, so one mesh serves every trunk.
static func _unit_cyl(layer) -> Mesh:
	var key: String = "unit_cyl"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	layer._mesh_registry[key] = cm
	return cm



## A cached opaque material for a colour. The families used to mint a
## StandardMaterial3D PER INSTANCE, so a built chunk carried 74 unique
## materials -- 74 draw-call state changes for a handful of tints. Colours
## are quantised to 1/16 per channel: the same colour to the eye, one
## material to the renderer (probe_world_perf pins the budget).
static func _mat_bucket(layer, col: Color, rough: float = 1.0) -> StandardMaterial3D:
	var key: String = "mb:%d:%d:%d:%d" % [
		int(round(clampf(col.r, 0.0, 1.0) * 16.0)),
		int(round(clampf(col.g, 0.0, 1.0) * 16.0)),
		int(round(clampf(col.b, 0.0, 1.0) * 16.0)),
		int(round(rough * 16.0))]
	var hit = layer._mesh_registry.get(key)
	if hit != null:
		return hit
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(
		round(clampf(col.r, 0.0, 1.0) * 16.0) / 16.0,
		round(clampf(col.g, 0.0, 1.0) * 16.0) / 16.0,
		round(clampf(col.b, 0.0, 1.0) * 16.0) / 16.0,
		col.a)
	mat.roughness = rough
	layer._mesh_registry[key] = mat
	return mat



## Bark: one shared material for every trunk (near nodes and the far batch).
static func _bark_material(layer) -> StandardMaterial3D:
	var key: String = "bark_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.26, 0.17)
	mat.roughness = 1.0
	layer._mesh_registry[key] = mat
	return mat



## A seamless bark grain / normal tile (the rock noise law, with a warm ramp
## around 1.0 for the albedo so the species' bark colour keeps its authored
## value while the grooves read -- a raw 0..1 noise would halve every trunk).
static func _bark_noise_texture(layer, seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var key: String = "bark_noise:%d:%d:%s" % [seed_val, int(round(freq * 1000.0)), str(as_normal)]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = nt
	return nt



## Species bark paint (round 10): the near trunk, flare and limbs read the
## species' own bark colour from TREE_SHAPE through the quantised material
## bucket, so a stand of birches, firs and baobabs is not one brown.
## T009 polish: the quantised colour carries a procedural bark grain and
## normal (triplanar, the rock-noise law), so a near trunk reads as bark
## instead of a flat painted pole; the material is cached per colour.
static func _bark_material_for(layer, shape: Dictionary) -> StandardMaterial3D:
	var col: Color = shape.get("bark", Color(0.36, 0.26, 0.17))
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "bark_mat:%d:%d:%d" % [qr, qg, qb]
	var hit = layer._mesh_registry.get(key)
	if hit != null:
		return hit
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0, col.a)
	mat.albedo_texture = _bark_noise_texture(layer, 23, 0.085, false)
	mat.normal_enabled = true
	mat.normal_texture = _bark_noise_texture(layer, 29, 0.115, true)
	mat.normal_scale = 0.8
	mat.uv1_triplanar = true
	mat.uv1_triplanar_sharpness = 4.0
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	mat.roughness = 1.0
	layer._mesh_registry[key] = mat
	return mat



## Foliage: albedo comes from the batch's per-instance colour (the canopy
## tint), so the batch and the near node paint the same green. The crown rides
## the foliage wind shader with a small tip sway (world metres): the far lobes
## are unit spheres (local y -1..1), so the sway band is the whole sphere.
static func _canopy_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "canopy_mat", Color.WHITE, 0.065, -1.0, 2.0, 0.28, 1.15)



## The far proxy mesh for a detail kind: the kinds big enough to read at
## NEAR_RADIUS_M are a blob (bush/ore) or a column (cactus).
static func _far_detail_mesh(layer, kind: int) -> Mesh:
	if kind == KIND_CACTUS or kind == KIND_PINESAPLING:
		return _unit_cyl(layer)
	return _shared_stone_mesh(layer)



static func _far_detail_material(layer, kind: int) -> StandardMaterial3D:
	var key: String = "far_detail_mat_%d" % kind
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = mat
	return mat



## A unit low-poly sphere: the stone batch scales it per instance, so one
## shared mesh serves every pebble in every chunk.
static func _shared_stone_mesh(layer) -> Mesh:
	var key: String = "stone"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 7
	sm.rings = 4
	layer._mesh_registry[key] = sm
	return sm



## Round 17 clipmap primitive audit: the wildflower bloom is a 22-36 cm head
## seen in drifts of thousands (18,955 blooms on the boot seat), and the old
## shared sphere (7x4 = 70 tris) made the two wildflower families 96% of the
## whole MultiMesh triangle bill (2.01M of 2.10M). One 8-tri octahedron with
## the same unit bounds and smooth sphere normals reads the same from the
## third-person camera and costs an eighth of the triangles.
static func _wildflower_bloom_mesh(layer) -> Mesh:
	var key: String = "wildflower_bloom"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = mesh
	return mesh



## The stalk: a 3-sided open tube (6 tris, no caps) instead of the shared
## 6-segment capped cylinder (36 tris). A 2.2 cm stalk needs no rounder, and
## the foliage shader is cull_disabled so both windings read.
static func _wildflower_stem_mesh(layer) -> Mesh:
	var key: String = "wildflower_stem"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = mesh
	return mesh



## Stones take their albedo from the MultiMesh's per-instance colour.
static func _stone_material(layer) -> StandardMaterial3D:
	var key: String = "stone_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 1.0
	mat.vertex_color_use_as_albedo = true
	layer._mesh_registry[key] = mat
	return mat



## The tuft field's material: the foliage wind shader (cull_disabled lives in
## the shader: a tuft is seen from every side, so there is no front to pick
## and no winding to get wrong). A shorter, softer sway than the grass carpet.
static func _tuft_material(layer) -> ShaderMaterial:
	return _foliage_material(layer, "tuft_mat", Color.WHITE, 0.060, 0.0, 0.36, 0.28, 1.55)



static func _build_flower(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Flower%d" % node.get_child_count()
	g.position = base
	var stem_h: float = float(inst["stem_h"])
	var stem := MeshInstance3D.new()
	stem.mesh = _shared_cyl(layer, 0.022, 0.022, stem_h)
	stem.position = Vector3(0.0, stem_h * 0.5, 0.0)
	stem.material_override = _mat_bucket(layer, Color(0.25, 0.40, 0.18))
	g.add_child(stem)
	var head := MeshInstance3D.new()
	head.mesh = _shared_sphere(layer, float(inst["r_h"]), 1.3)
	head.position = Vector3(0.0, stem_h, 0.0)
	head.material_override = _mat_bucket(layer, _bloom_palette(layer)[int(inst["pal"]) % _bloom_palette(layer).size()])
	g.add_child(head)
	node.add_child(g)



static func _bloom_palette(layer) -> Array:
	return [Color(0.95, 0.85, 0.35), Color(0.90, 0.45, 0.60), Color(0.75, 0.55, 0.90),
			Color(0.95, 0.60, 0.30), Color(0.92, 0.92, 0.88)]



static func _build_mushroom(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Mushroom%d" % node.get_child_count()
	g.position = base
	var stem_h: float = float(inst["stem_h"])
	var stem := MeshInstance3D.new()
	stem.mesh = _shared_cyl(layer, 0.04, 0.04, stem_h)
	stem.position = Vector3(0.0, stem_h * 0.5, 0.0)
	stem.material_override = _mat_bucket(layer, Color(0.85, 0.82, 0.72))
	g.add_child(stem)
	var cap := MeshInstance3D.new()
	cap.mesh = _shared_sphere(layer, float(inst["cap_r"]), 1.5)
	cap.position = Vector3(0.0, stem_h + float(inst["cap_r"]) * 0.2, 0.0)
	cap.scale = Vector3(1.0, 0.6, 1.0)
	cap.material_override = _mat_bucket(layer, [Color(0.75, 0.30, 0.25), Color(0.55, 0.35, 0.70),
			Color(0.85, 0.70, 0.30), Color(0.35, 0.55, 0.45)][int(inst["pal"]) % 4])
	g.add_child(cap)
	node.add_child(g)



static func _build_mycelium(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var mi := MeshInstance3D.new()
	mi.name = "Mycelium%d" % node.get_child_count()
	mi.mesh = _mycelium_disc(layer, float(inst["patch_r"]))
	var hue: float = float(inst["hue"])
	mi.material_override = _mycelium_site_material(layer, Color(0.35 + 0.2 * hue, 0.30, 0.55 + 0.2 * (1.0 - hue)))
	mi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + 0.03)
	node.add_child(mi)



static func _build_shell(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_s"])
	var mi := MeshInstance3D.new()
	mi.name = "Shell%d" % node.get_child_count()
	mi.mesh = _shared_sphere(layer, r, 1.4)
	mi.scale = Vector3(1.0, 0.5, 1.0)
	mi.material_override = _mat_bucket(layer, Color(0.92, 0.90, 0.84))
	mi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + r * 0.35)
	node.add_child(mi)



static func _build_wrack(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_w"])
	var mi := MeshInstance3D.new()
	mi.name = "Wrack%d" % node.get_child_count()
	mi.mesh = _shared_sphere(layer, r, 1.5)
	mi.scale = Vector3(1.0, 0.7, 1.0)
	mi.material_override = _mat_bucket(layer, Color(0.42, 0.32, 0.18).lerp(Color(0.30, 0.24, 0.14), float(inst["tint"])))
	mi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + r * 0.25)
	node.add_child(mi)



static func _build_cattail(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + 0.05)
	var g := Node3D.new()
	g.name = "Cattail%d" % node.get_child_count()
	g.position = base
	var h: float = float(inst["h_stalk"])
	var stalk := MeshInstance3D.new()
	stalk.mesh = _shared_cyl(layer, 0.02, 0.02, h)
	stalk.position = Vector3(0.0, h * 0.5, 0.0)
	stalk.material_override = _mat_bucket(layer, Color(0.35, 0.45, 0.25))
	g.add_child(stalk)
	var head := MeshInstance3D.new()
	head.mesh = _shared_cyl(layer, 0.05, 0.05, 0.22)
	head.position = Vector3(0.0, h - 0.1, 0.0)
	head.material_override = _mat_bucket(layer, Color(0.42, 0.30, 0.16))
	g.add_child(head)
	node.add_child(g)



static func _build_bush(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_b"])
	var mi := MeshInstance3D.new()
	mi.name = "Bush%d" % node.get_child_count()
	mi.mesh = _shared_sphere(layer, r, 1.4)
	mi.scale = Vector3(1.0, 0.8, 1.0)
	mi.material_override = _mat_bucket(layer, Color(float(inst["tint_r"]), float(inst["tint_g"]), 0.22))
	mi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + r * 0.25)
	node.add_child(mi)



static func _build_ore(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var r: float = float(inst["r_o"])
	var mi := MeshInstance3D.new()
	mi.name = "Ore%d" % node.get_child_count()
	mi.mesh = _shared_sphere(layer, r, 1.2)
	mi.material_override = _detail_ore_material(layer)
	mi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + r * 0.2)
	node.add_child(mi)



static func _build_cactus(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Cactus%d" % node.get_child_count()
	g.position = base
	var h: float = float(inst["h_c"])
	var mat: StandardMaterial3D = _mat_bucket(layer, Color(0.26, 0.42, 0.24), 1.0)
	var trunk := MeshInstance3D.new()
	trunk.mesh = _shared_cyl(layer, 0.16, 0.19, h)
	trunk.position = Vector3(0.0, h * 0.5, 0.0)
	trunk.material_override = mat
	g.add_child(trunk)
	for a in range(int(inst.get("arms", 0))):
		var arm_h: float = h * (0.35 + 0.15 * float(a))
		var arm := MeshInstance3D.new()
		arm.mesh = _shared_cyl(layer, 0.10, 0.11, arm_h * 0.5)
		arm.material_override = mat
		var side: float = 1.0 if a % 2 == 0 else -1.0
		arm.position = Vector3(side * 0.16, arm_h, 0.0)
		arm.rotation.z = side * deg_to_rad(70.0)
		g.add_child(arm)
	node.add_child(g)



static func _build_fern(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var base: Vector3 = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]))
	var g := Node3D.new()
	g.name = "Fern%d" % node.get_child_count()
	g.position = base
	var frond_h: float = float(inst["frond_h"])
	var n: int = int(inst.get("fronds", 5))
	var mat: StandardMaterial3D = _mat_bucket(layer, Color(0.22, 0.40, 0.20), 1.0)
	for k in range(n):
		var frond := MeshInstance3D.new()
		frond.mesh = _shared_cyl(layer, 0.015, 0.03, frond_h)
		frond.material_override = mat
		var fa: float = TAU * float(k) / float(n)
		frond.position = Vector3(cos(fa) * 0.05, frond_h * 0.42, sin(fa) * 0.05)
		frond.rotation = Vector3(sin(fa) * deg_to_rad(48.0), 0.0, -cos(fa) * deg_to_rad(48.0))
		g.add_child(frond)
	node.add_child(g)



static func _build_log(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Log%d" % node.get_child_count()
	node.add_child(g)
	_batch_log_details(layer, [inst], g)



static func _build_reed(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Reed%d" % node.get_child_count()
	node.add_child(g)
	_batch_reed_details(layer, [inst], g)



static func _build_stump(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Stump%d" % node.get_child_count()
	node.add_child(g)
	_batch_stump_details(layer, [inst], g)



static func _build_berry(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Berry%d" % node.get_child_count()
	node.add_child(g)
	_batch_berry_details(layer, [inst], g)



static func _build_tallgrass(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "TallGrass%d" % node.get_child_count()
	node.add_child(g)
	_batch_tallgrass_details(layer, [inst], g)



static func _build_panscrub(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "PanScrub%d" % node.get_child_count()
	node.add_child(g)
	_batch_panscrub_details(layer, [inst], g)



static func _build_lichen(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Lichen%d" % node.get_child_count()
	node.add_child(g)
	_batch_lichen_details(layer, [inst], g)



static func _build_marisco(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Marisco%d" % node.get_child_count()
	node.add_child(g)
	_batch_marisco_details(layer, [inst], g)



static func _build_wildflower(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Wildflower%d" % node.get_child_count()
	node.add_child(g)
	_batch_wildflower_details(layer, [inst], g)



static func _build_drygrass(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "DryGrass%d" % node.get_child_count()
	node.add_child(g)
	_batch_drygrass_details(layer, [inst], g)



static func _build_broadleaf(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Broadleaf%d" % node.get_child_count()
	node.add_child(g)
	_batch_broadleaf_details(layer, [inst], g)



static func _build_pinesapling(layer, inst: Dictionary, node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "PineSapling%d" % node.get_child_count()
	node.add_child(g)
	_batch_pinesapling_details(layer, [inst], g)



## The rock's biome color law (ported from the retired streamer: alpine/tundra gray,
## badlands rust, desert sandstone, swamp mossy, default weathered).
## T009 polish: a per-site tonal + warm/cool drift rides the biome hue, so a
## rock field batched behind one MultiMesh reads as many stones of one
## geology instead of one tint cloned across the hillside.
static func _rock_color(layer, dir: Vector3, shore_gap: float = 9.0) -> Color:
	var base: Color = Color(0.45, 0.42, 0.40)
	match layer.provider.biome_id(dir):
		TerrainGen.BiomeId.ALPINE, TerrainGen.BiomeId.TUNDRA:
			base = Color(0.50, 0.52, 0.56)
		TerrainGen.BiomeId.BADLANDS:
			base = Color(0.52, 0.34, 0.25)
		TerrainGen.BiomeId.DESERT:
			base = Color(0.62, 0.54, 0.40)
		TerrainGen.BiomeId.SWAMP:
			base = Color(0.34, 0.38, 0.28)
		TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.STEPPE:
			# T146 dry fields: gold-grey stone (warm, so the rock shader's moss
			# law keeps most of its top faces bare).
			base = Color(0.55, 0.50, 0.40)
		TerrainGen.BiomeId.ALPINE_MEADOW:
			base = Color(0.50, 0.49, 0.42)
		TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.JUNGLE:
			base = Color(0.44, 0.43, 0.38)
		TerrainGen.BiomeId.SHORE:
			base = Color(0.48, 0.46, 0.41)
	var t: float = fposmod(sin(dir.x * 91.7 + dir.y * 37.3 + dir.z * 57.9 + 1.3) * 43758.5453, 1.0)
	var warm: float = fposmod(sin(dir.x * 23.9 + dir.y * 71.1 + dir.z * 41.3 + 0.7) * 24634.6345, 1.0)
	var c: Color = base.lerp(base.lightened(0.20), 0.18 + 0.64 * t)
	c = Color(clampf(c.r * (0.97 + 0.09 * warm), 0.0, 1.0),
		clampf(c.g * (0.98 + 0.04 * (1.0 - warm)), 0.0, 1.0),
		clampf(c.b * (0.93 + 0.09 * (1.0 - warm)), 0.0, 1.0))
	# T146 near water: darker and mossier. shore_gap is ground minus water
	# surface (metres; negative above the line, positive under water). Within
	# 2.5 m of the waterline the stone darkens and leans moss green, and the
	# rock shader's moss law (cooler, darker tint) greens its top faces.
	if shore_gap < 2.5:
		var wet_k: float = clampf(1.0 - shore_gap / 2.5, 0.0, 1.0)
		c = c.darkened(0.30 * wet_k).lerp(Color(0.33, 0.41, 0.29), 0.38 * wet_k)
	return c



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
static func _rock_batch_basis(layer, dir: Vector3, yaw: float, r: float) -> Basis:
	var vh: float = fposmod(dir.x * 131.3 + dir.y * 47.1 + dir.z * 71.7, 1.0)
	var vs: float = fposmod(dir.x * 53.1 + dir.z * 97.9 + 0.37, 1.0)
	var rb: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, (vh - 0.5) * 0.30) * Basis(Vector3.FORWARD, (vs - 0.5) * 0.30)
	return Basis(rb.x * (r * (0.86 + 0.26 * vs)), rb.y * (r * (0.88 + 0.28 * vh)), rb.z * (r * (0.86 + 0.24 * (1.0 - vs))))



static func _build_rock_batch(layer, rocks: Array, node: Node3D) -> void:
	var total: int = 0
	for inst in rocks:
		total += 1 + (inst.get("scree", []) as Array).size()
	if total == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	# T146: the custom channel carries the LOCAL waterline for the rock detail
	# shader's wet dark base: x = water surface above the instance origin (m),
	# y = 1 when the stone stands in or at local water (0 = dry).
	mm.use_custom_data = true
	mm.mesh = _rock_mesh(layer, 1.0, 2.0, 3)
	mm.instance_count = total
	var i: int = 0
	var rocks_n: int = 0
	var scree_n: int = 0
	for inst in rocks:
		var dir: Vector3 = inst["dir"]
		var seat: float = layer.radius_m + layer.ground_lift + float(inst["h"])
		var r: float = TerrainGen.ROCK_RADIUS * float(inst["scale"])
		mm.set_instance_transform(i, Transform3D(_rock_batch_basis(layer, dir, float(inst["yaw"]), r),
			dir * (seat + TerrainGen.ROCK_EMBED)))
		var gap: float = float(inst.get("shore_gap", 9.0))
		var water: float = float(inst.get("water", 0.0))
		mm.set_instance_color(i, _rock_color(layer, dir, gap))
		mm.set_instance_custom_data(i, Color(water - TerrainGen.ROCK_EMBED, 1.0 if water > 0.0 else 0.0, 0.0, 0.0))
		i += 1
		rocks_n += 1
		# The scree collar (v7): rubble on the rock's rim, two tints darker.
		for rubble in inst.get("scree", []):
			var sdir: Vector3 = rubble["dir"]
			var sr: float = float(rubble["r"])
			mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, 0.0).scaled(Vector3(sr, sr, sr)),
				sdir * (seat + TerrainGen.ROCK_EMBED * 0.4)))
			mm.set_instance_color(i, _rock_color(layer, sdir, gap).darkened(0.25))
			mm.set_instance_custom_data(i, Color(0, 0, 0, 0))
			i += 1
			scree_n += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Rocks"
	mmi.multimesh = mm
	mmi.material_override = _rock_batch_material(layer)
	mmi.set_meta("rock_count", rocks_n)
	mmi.set_meta("scree_count", scree_n)
	node.add_child(mmi)



## A seamless procedural rock grain. The boulders and the rock field used a
## flat albedo on a smooth sphere, so at spawn they read as white untextured
## blobs. One FastNoiseLite tile gives the stone a mottled grain and a bumpy
## normal without shipping a texture; triplanar mapping keeps the grain the
## same size on every face and every instance scale.
static func _rock_noise_texture(layer, seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var key: String = "rock_noise:%d:%d:%s" % [seed_val, int(round(freq * 1000.0)), str(as_normal)]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = nt
	return nt



## A lumpy rock mesh: the shared sphere with its vertices pushed in and out by
## a smooth lump field, then re-normalled so the facets catch the light. Cached
## per (radius, aspect, seed) like the plain sphere was.
static func _rock_mesh(layer, r: float, aspect: float, seed_val: int) -> ArrayMesh:
	var key: String = "rockmesh@%d@%d@%d" % [int(round(r * 64.0)), int(round(aspect * 64.0)), seed_val]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
	layer._mesh_registry[key] = mesh
	return mesh



## The boulder moss cap: damp green growth on the wet biome boulders.
static func _moss_material(layer) -> StandardMaterial3D:
	var key: String = "moss_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.23, 0.35, 0.16)
	mat.albedo_texture = _rock_noise_texture(layer, 13, 0.05, false)
	mat.normal_enabled = true
	mat.normal_texture = _rock_noise_texture(layer, 17, 0.07, true)
	mat.normal_scale = 0.5
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.6, 0.6, 0.6)
	mat.roughness = 1.0
	layer._mesh_registry[key] = mat
	return mat



## Round-10 moss variety: a damp boulder's cap drifts between deep moss and
## sunlit lichen green from its own direction (pure, deterministic).
static func _moss_color_for(layer, dir: Vector3) -> Color:
	var t: float = fposmod(sin(dir.x * 41.7 + dir.y * 27.3 + dir.z * 63.1) * 43758.5453, 1.0)
	return Color(0.17 + 0.10 * t, 0.31 + 0.12 * t, 0.12 + 0.05 * (1.0 - t))



## The moss cap's material for one boulder: the textured moss material with a
## quantised per-direction albedo, cached in the shared registry.
static func _moss_material_for(layer, dir: Vector3) -> StandardMaterial3D:
	var col: Color = _moss_color_for(layer, dir)
	var qr: int = int(round(col.r * 16.0))
	var qg: int = int(round(col.g * 16.0))
	var key: String = "moss_mat:%d:%d" % [qr, qg]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat: StandardMaterial3D = _moss_material(layer).duplicate() as StandardMaterial3D
	mat.albedo_color = Color(float(qr) / 16.0, float(qg) / 16.0, col.b)
	layer._mesh_registry[key] = mat
	return mat



## True when a boulder in this biome wears a moss cap (deterministic from
## the boulder's own direction; no RNG sequence change).
static func _boulder_moss_on(layer, dir: Vector3) -> bool:
	var bid: int = layer.provider.biome_id(dir)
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



static func _rock_detail_shader(layer) -> Shader:
	var key: String = "rock_detail_shader"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var sh: Shader = null
	if ResourceLoader.exists(ROCK_DETAIL_SHADER_PATH):
		sh = load(ROCK_DETAIL_SHADER_PATH) as Shader
	layer._mesh_registry[key] = sh
	return sh



## Push the planet-relative frame + sea surface radius onto a rock detail
## material. Called on every read, so a late ground_lift or a floating-origin
## shift is picked up by the cached material. The sea surface sits at
## `radius + ground_lift + sea_level` -- the same radial the deep beds and
## the drawn sea shell use.
static func _bind_rock_detail(layer, mat: Material) -> void:
	if mat == null or not (mat is ShaderMaterial):
		return
	var sm: ShaderMaterial = mat
	var sea_r: float = 0.0
	if layer.provider != null and layer.provider.has_method("sea_level") and layer.radius_m > 0.0:
		sea_r = layer.radius_m + layer.ground_lift + float(layer.provider.sea_level())
	sm.set_shader_parameter("u_planet_center", layer.planet_center)
	sm.set_shader_parameter("u_planet_radius", layer.radius_m)
	sm.set_shader_parameter("u_sea_radius", sea_r)



## The shared rock detail paint: shader material when the shader loads, the
## old StandardMaterial3D grain fallback otherwise. `tint` is the raw linear
## base multiplier (white for the batches, which carry their stone tint in
## the MultiMesh instance COLOR).
static func _rock_detail_material(layer, key: String, tint: Color, rough: float, moss: float) -> Material:
	if layer._mesh_registry.has(key):
		var cached: Material = layer._mesh_registry[key]
		_bind_rock_detail(layer, cached)
		return cached
	var sh: Shader = _rock_detail_shader(layer)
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
		fb.albedo_texture = _rock_noise_texture(layer, 7, 0.035, false)
		fb.normal_enabled = true
		fb.normal_texture = _rock_noise_texture(layer, 11, 0.05, true)
		fb.normal_scale = 0.9
		fb.uv1_triplanar = true
		fb.uv1_world_triplanar = true
		fb.uv1_scale = Vector3(0.22, 0.22, 0.22)
		fb.roughness = rough
		mat = fb
	layer._mesh_registry[key] = mat
	_bind_rock_detail(layer, mat)
	return mat



## The boulder material (single builder): warm grey stone through the shared
## rock detail shader (the builder carries its own separate moss cap).
static func _boulder_material(layer) -> Material:
	return _rock_detail_material(layer, "boulder_mat", Color(0.42, 0.39, 0.36), 0.95, 0.0)



## The rock batch's material: albedo comes from the per-instance colour (the
## tint the per-rock material used to carry) times the shared rock detail
## grain, so one material serves a field.
static func _rock_batch_material(layer) -> Material:
	return _rock_detail_material(layer, "rock_batch_mat", Color.WHITE, 0.94, 0.85)



## The shared vine-hang material (the single-tree builder used to mint one per
## hang; the near-tree batch and the single builder now read one).
static func _vine_material(layer) -> StandardMaterial3D:
	var key: String = "vine_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.40, 0.20)
	mat.roughness = 1.0
	layer._mesh_registry[key] = mat
	return mat



## A boulder's per-site stone tint (the batch's instance colour; the single
## builder's material carries the base tone).
static func _boulder_color(layer, dir: Vector3) -> Color:
	var t: float = fposmod(sin(dir.x * 71.3 + dir.y * 39.7 + dir.z * 83.1 + 0.9) * 43758.5453, 1.0)
	var base: Color = Color(0.42, 0.39, 0.36)
	return base.lerp(base.lightened(0.14), 0.20 + 0.60 * t)



## The boulder batch paints per-instance tones through the shared rock detail
## material (grain, bump, wet base line and moss on top faces included; the
## separate MossCaps batch stays).
static func _boulder_batch_material(layer) -> Material:
	return _rock_detail_material(layer, "boulder_batch_mat", Color.WHITE, 0.94, 0.85)



## The moss-cap batch paints per-instance moss tones through the shared moss grain.
static func _moss_batch_material(layer) -> StandardMaterial3D:
	var key: String = "moss_batch_mat"
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
	var mat: StandardMaterial3D = _moss_material(layer).duplicate() as StandardMaterial3D
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	layer._mesh_registry[key] = mat
	return mat



## BOULDER FAMILY BATCH (issue #341): a chunk paints its boulders as
## MultiMeshes instead of 3-5 MeshInstance3D per boulder. Bodies group by lump
## seed (one batch per seed, unit mesh scaled per boulder), moss caps are one
## coloured batch and rim collars are one batch. The climbable body stays per
## boulder as an invisible copy of the unit mesh (the near-tree pattern), so
## PropCollider sizes the real box and `probe_terrain_planet` still finds one
## climbable body per boulder.
static func _build_boulder_batch(layer, boulders: Array, node: Node3D) -> void:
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
		var frame: Basis = _tangent_basis(layer, dir, yaw)
		var seat: Vector3 = dir * (layer.radius_m + layer.ground_lift + h + br * 0.28)
		var seed_i: int = 3 + int(absf(dir.x + dir.z) * 17.0) % 5
		if not body_groups.has(seed_i):
			body_groups[seed_i] = {"mesh": _rock_mesh(layer, 1.0, 1.7, seed_i), "xf": [], "col": []}
		# THE BOULDER'S OWN RADIUS (2026-12-22): `_rock_mesh` always returns the
		# UNIT lumpy sphere (its `r` argument only keys the cache), so a boulder
		# used to paint and collide at ~1 m radius no matter its spec (3.5-6.5
		# m), with its rim collar floating at the spec rim. The spec radius now
		# scales the body transform, its moss cap and its climbable body.
		var bscale: Vector3 = Vector3(br, br, br)
		var body_xf: Transform3D = Transform3D(frame.scaled(bscale), seat)
		(body_groups[seed_i]["xf"] as Array).append(body_xf)
		(body_groups[seed_i]["col"] as Array).append(_boulder_color(layer, dir))
		if _boulder_moss_on(layer, dir):
			var cap_local := Transform3D(Basis().scaled(Vector3(0.66, 0.28, 0.62)), Vector3(0.04, 1.58, -0.03))
			moss_xf.append(body_xf * cap_local)
			moss_col.append(_moss_color_for(layer, dir))
		for rim in inst.get("collar", []):
			var rdir: Vector3 = rim["dir"]
			collar_xf.append(Transform3D(_tangent_basis(layer, rdir, 0.0),
				rdir * (layer.radius_m + layer.ground_lift + h + TerrainGen.ROCK_EMBED)))
			collar_col.append(_boulder_color(layer, rdir).darkened(0.12))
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
		_batch_mmi(layer, "Boulders", g["mesh"], _boulder_batch_material(layer), g["xf"], g["col"], node)
	_batch_mmi(layer, "MossCaps", _rock_mesh(layer, 1.0, 0.42, 11), _moss_batch_material(layer), moss_xf, moss_col, node)
	_batch_mmi(layer, "BoulderCollars", _rock_mesh(layer, 1.0, 2.0, 5), _boulder_batch_material(layer), collar_xf, collar_col, node)



## A boulder: a squat climbable ellipsoid, collider-carried (blocks/climb).
static func _build_boulder(layer, inst: Dictionary, node: Node3D) -> void:
	var dir: Vector3 = inst["dir"]
	var bmi := MeshInstance3D.new()
	bmi.name = "Boulder%d" % node.get_child_count()
	var br: float = float(inst["radius"])
	bmi.mesh = _rock_mesh(layer, br, 1.7, 3 + int(absf(dir.x + dir.z) * 17.0) % 5)
	var bmat := _boulder_material(layer)
	bmi.material_override = bmat
	bmi.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + br * 0.28)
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
	if _boulder_moss_on(layer, dir):
		var moss := MeshInstance3D.new()
		moss.name = "MossCap"
		moss.mesh = _rock_mesh(layer, 1.0, 0.42, 11)
		moss.scale = Vector3(0.66, 0.28, 0.62)
		moss.position = Vector3(0.04, 1.58, -0.03)
		moss.material_override = _moss_material_for(layer, dir)
		bmi.add_child(moss)
	# The rim collar (v7): 1-2 small decorative rocks at the base.
	for rim in inst.get("collar", []):
		var rdir: Vector3 = rim["dir"]
		var crmi := MeshInstance3D.new()
		crmi.name = "Collar%d" % node.get_child_count()
		crmi.mesh = _rock_mesh(layer, TerrainGen.ROCK_RADIUS, 2.0, 5)
		crmi.material_override = bmat
		crmi.position = rdir * (layer.radius_m + layer.ground_lift + float(inst["h"]) + TerrainGen.ROCK_EMBED)
		node.add_child(crmi)



## A tree: trunk cylinder + species canopy sphere, radial placement.
static func _build_tree(layer, inst: Dictionary, node: Node3D, near: bool) -> void:
	var dir: Vector3 = inst["dir"]
	var tree := Node3D.new()
	tree.name = "Tree%d" % node.get_child_count()
	var up: Vector3 = dir
	var basis: Basis = _tangent_basis(layer, up, float(inst["yaw"]))
	var trunk_h: float = float(inst["trunk_h"])
	var crown: float = float(inst["crown"])
	var sp: int = int(inst["species"])
	var shape: Dictionary = TREE_SHAPE.get(sp, TREE_SHAPE[TerrainGen.TreeSpecies.CONIFER])
	var trunk_w_mult: float = float(shape["trunk_w"])
	var canopy_h_mult: float = float(shape["canopy_h"])
	var canopy_w_mult: float = float(shape["canopy_w"])
	var bare: bool = bool(shape["bare"])
	var bark_mat: StandardMaterial3D = _bark_material_for(layer, shape)
	var trunk := MeshInstance3D.new()
	trunk.mesh = _shared_cyl(layer, 0.14 * trunk_w_mult, 0.22 * trunk_w_mult, trunk_h)
	trunk.material_override = bark_mat
	trunk.position = Vector3(0, trunk_h * 0.5, 0)
	tree.add_child(trunk)
	# Root flare: a short wider collar so the trunk meets the ground, not a pin.
	var flare := MeshInstance3D.new()
	flare.mesh = _shared_cyl(layer, 0.20 * trunk_w_mult, 0.34 * trunk_w_mult, 0.36)
	flare.material_override = bark_mat
	flare.position = Vector3(0, 0.14, 0)
	tree.add_child(flare)
	if sp != TerrainGen.TreeSpecies.PALM:
		# Limbs: root buttresses + branch forks merged into one bark mesh,
		# so the richer near tree costs one draw call instead of six.
		var limbs := MeshInstance3D.new()
		limbs.name = "Limbs"
		limbs.mesh = _tree_limbs_mesh(layer, sp, shape, trunk_h, crown)
		limbs.material_override = bark_mat
		tree.add_child(limbs)
	if not bare:
		# The crown: ONE mesh carrying the species' lobe cluster (TREE_SHAPE),
		# positioned at the trunk top so the bark stays visible under the
		# foliage -- one centred ball used to swallow the whole trunk. The
		# crown's height shade rides its vertex colours, so a near tree keeps
		# the same per-tree material bucket it had before (no per-lobe nodes).
		var canopy := MeshInstance3D.new()
		canopy.mesh = _tree_crown_mesh(layer, sp, shape, crown, PropLayout._tree_variant(inst))
		canopy.material_override = _canopy_tint_material(layer, PropLayout._tree_base_color(inst, shape))
		canopy.position = Vector3(0, trunk_h, 0)
		tree.add_child(canopy)
		# The vine hangs (v7): thin tapered threads chained down the canopy rim.
		var vine_n: int = int(inst.get("vine_n", 0))
		var canopy_rim: float = trunk_h + crown * canopy_h_mult * 0.5
		for kv in range(vine_n):
			var hang_len: float = crown * 0.9 + 0.3
			var hang := MeshInstance3D.new()
			hang.mesh = _shared_cyl(layer, 0.035, 0.012, hang_len)
			hang.material_override = _vine_material(layer)
			var vang: float = TAU * float(kv) / float(vine_n) + 0.4
			hang.position = Vector3(cos(vang) * crown * canopy_w_mult * 0.75, canopy_rim - hang_len * 0.5, sin(vang) * crown * canopy_w_mult * 0.75)
			tree.add_child(hang)
	tree.position = dir * (layer.radius_m + layer.ground_lift + float(inst["h"]))
	tree.basis = basis
	node.add_child(tree)
	if near:
		PropCollider.attach_trunk(tree)



# -- shared mesh registry (quantized keys; one resource per size class) --

## A species' crown as ONE mesh for the near tree: every lobe of TREE_SHAPE
## baked as a low-poly sphere at its lobe seat, with the crown's height shade
## in the vertex colours (multiplied by the tree's own tint material). Cached
## per (species, quantised crown), so trees of a size class share one mesh.
static func _tree_crown_mesh(layer, sp: int, shape: Dictionary, crown: float, variant: int = 0) -> Mesh:
	var v: int = posmod(variant, 4)
	var q: int = int(round(crown * 16.0))
	var key: String = "crown@%d@%d@%d" % [sp, q, v]
	var hit = layer._mesh_registry.get(key)
	if hit != null:
		return hit
	var cq: float = float(q) / 16.0
	var hm: float = float(shape["canopy_h"])
	var wm: float = float(shape["canopy_w"])
	var lobes: Array = PropLayout._tree_variant_lobes(shape, v)
	var max_dy: float = PropLayout._tree_max_dy(lobes)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lobe in lobes:
		var dx: float = float(lobe[0])
		var dy: float = float(lobe[1])
		var dz: float = float(lobe[2])
		var r: float = cq * wm * float(lobe[3])
		var hh: float = cq * hm * float(lobe[4])
		var centre := Vector3(dx * cq * wm, dy * cq * hm, dz * cq * wm)
		_add_lobe(st, centre, r, hh, PropLayout._tree_lobe_vertex_color(dy, max_dy), 9, 5)
	layer._mesh_registry[key] = st.commit()
	return layer._mesh_registry[key]



## The near tree's limbs mesh: four root buttresses plus two branch forks
## (three with a secondary twig on a bare snag), baked as one SurfaceTool
## ArrayMesh and cached per (species, quantised trunk_h, quantised crown).
static func _tree_limbs_mesh(layer, sp: int, shape: Dictionary, trunk_h: float, crown: float) -> Mesh:
	var qh: int = int(round(trunk_h * 16.0))
	var qc: int = int(round(crown * 16.0))
	var key: String = "limbs@%d@%d@%d" % [sp, qh, qc]
	if layer._mesh_registry.has(key):
		return layer._mesh_registry[key]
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
		_append_limb(layer, st, rstart, rdir, root_len, 0.13 * tw, 0.035 * tw)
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
		_append_limb(layer, st, bstart, bdir, blen, 0.085 * tw, 0.028 * tw)
		if bare or k == 0:
			var tip: Vector3 = bstart + bdir * (blen * 0.62)
			var tdir: Vector3 = (bdir + Vector3(-sin(ba) * 0.55, 0.35, cos(ba) * 0.55)).normalized()
			_append_limb(layer, st, tip, tdir, blen * 0.50, 0.045 * tw, 0.018 * tw)
	var mesh: ArrayMesh = st.commit()
	layer._mesh_registry[key] = mesh
	return mesh



## Append one tapered cylinder segment (a root or branch) to a SurfaceTool.
static func _append_limb(layer, st: SurfaceTool, start: Vector3, dir: Vector3, length: float, bottom_r: float, top_r: float) -> void:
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
static func _canopy_tint_material(layer, col: Color) -> ShaderMaterial:
	var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 16.0))
	var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 16.0))
	var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 16.0))
	var key: String = "ctm:%d:%d:%d" % [qr, qg, qb]
	return _foliage_material(layer, key, Color(float(qr) / 16.0, float(qg) / 16.0, float(qb) / 16.0),
		0.055, -1.0, 2.0, 0.25, 1.15)



static func _shared_cyl(layer, top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	var key: String = "c@%d@%d@%d" % [int(round(top_r * 64.0)), int(round(bottom_r * 64.0)), int(round(height * 64.0))]
	var hit = layer._mesh_registry.get(key)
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
	layer._mesh_registry[key] = cm
	return cm



static func _shared_sphere(layer, r: float, aspect: float) -> SphereMesh:
	var key: String = "s@%d@%d" % [int(round(r * 64.0)), int(round(aspect * 64.0))]
	var hit = layer._mesh_registry.get(key)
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
	layer._mesh_registry[key] = sm
	return sm



static func _q64(v: float) -> float:
	return round(v * 64.0) / 64.0



## A deep-water bed (the Sundered Sea's kelp shelf / pearl trench): a
## per-bed CLUSTER -- kelp strands + reef boulders on the shelf, vent
## spires + drowned stones in the trench -- plus three hidden stumps the
## deep_garden_binder flips per the harvest book. The garden rides a
## 'deep_garden' node carrying the plant ids, so the binder joins paint to
## the service's own depletion truth (the S14.7.3 law, now chunk-addressed).
static func _build_deep_bed(layer, inst: Dictionary, node: Node3D, near: bool) -> void:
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
	var sea_r: float = layer.radius_m + layer.ground_lift + layer.provider.sea_level()
	var acc: int = _face_acc(layer, face)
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
		plant_depths.append(maxf(0.5, sea_r - _deep_floor_r(layer, plant_dirs[k])))
	var prefix := "deep_kelp" if kind == 1 else "deep_pearl"
	var plant_ids: Array = []
	for k in range(3):
		plant_ids.append("%s_%d_%d_%d" % [prefix, face, bed_idx, k])
	_register_deep_bed(layer, zone_id, kind, plant_ids, plant_dirs, plant_depths, sea_r)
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
	grove.set_meta("bed_depth_m", maxf(0.0, sea_r - _deep_floor_r(layer, dir)))
	if kind == 1:
		# THE KELP SHELF: strands tall enough to read from the surface, seated
		# on the sea floor and sized to the local water column so the tips never
		# poke out of the water.
		for k in range(14):
			var spread: float = rng.randf_range(0.0008, 0.0075)
			var d_k: Vector3 = (dir + east * rng.randf_range(-spread, spread)
				+ north * rng.randf_range(-spread, spread)).normalized()
			var frac: float = rng.randf_range(0.55, 0.98)
			var floor_k: float = _deep_floor_r(layer, d_k)
			var water_k: float = maxf(0.5, sea_r - floor_k)
			var h: float = maxf(0.4, (water_k - 0.25) * frac)
			# The strand rides the SAME tangent frame as every other oriented prop
			# (`_tangent_basis`), built at the strand's OWN radial `d_k`, and the
			# unit tapered kelp cylinder is scaled along that radial by `h`. It
			# used to be `Basis(east, d_k, north)` (determinant -1, sheared) and
			# per-strand MeshInstance3D nodes.
			var sframe: Basis = _tangent_stretch(layer, d_k, rng.randf_range(0.0, TAU), h)
			var pk: int = _claim_plant(layer, plant_dirs, d_k, covered)
			if not kelp_groups.has(pk):
				kelp_groups[pk] = []
			(kelp_groups[pk] as Array).append(Transform3D(sframe,
				d_k * (floor_k - DEEP_SEAT_EMBED_M + h * 0.5)))
			_deep_seat_audit(layer, audit, floor_k - DEEP_SEAT_EMBED_M + h * 0.5, h, floor_k, sea_r)
		for k in range(4):
			var bd: Vector3 = (dir + east * rng.randf_range(-0.004, 0.004)
				+ north * rng.randf_range(-0.004, 0.004)).normalized()
			var bh: float = rng.randf_range(1.4, 2.8)
			var floor_bd: float = _deep_floor_r(layer, bd)
			reef_xf.append(Transform3D(_tangent_stretch(layer, bd, 0.0, bh),
				bd * (floor_bd - DEEP_SEAT_EMBED_M + bh * 0.5)))
			_deep_seat_audit(layer, audit, floor_bd - DEEP_SEAT_EMBED_M + bh * 0.5, bh, floor_bd, sea_r)
	else:
		# THE TRENCH: pale vent spires + drowned stones, seated on the floor.
		for k in range(6):
			var sd: Vector3 = (dir + east * rng.randf_range(-0.003, 0.003)
				+ north * rng.randf_range(-0.003, 0.003)).normalized()
			var frac_s: float = rng.randf_range(0.45, 0.92)
			var floor_sd: float = _deep_floor_r(layer, sd)
			var water_sd: float = maxf(0.5, sea_r - floor_sd)
			var sh: float = maxf(0.4, (water_sd - 0.25) * frac_s)
			var pk2: int = _claim_plant(layer, plant_dirs, sd, covered)
			if not spire_groups.has(pk2):
				spire_groups[pk2] = []
			(spire_groups[pk2] as Array).append(Transform3D(
				_tangent_stretch(layer, sd, 0.0, sh),
				sd * (floor_sd - DEEP_SEAT_EMBED_M + sh * 0.5)))
			_deep_seat_audit(layer, audit, floor_sd - DEEP_SEAT_EMBED_M + sh * 0.5, sh, floor_sd, sea_r)
		for k in range(2):
			var pd: Vector3 = (dir + east * rng.randf_range(-0.002, 0.002)
				+ north * rng.randf_range(-0.002, 0.002)).normalized()
			var th: float = rng.randf_range(1.0, 1.8)
			var floor_pd: float = _deep_floor_r(layer, pd)
			stone_xf.append(Transform3D(_tangent_stretch(layer, pd, 0.0, th),
				pd * (floor_pd - DEEP_SEAT_EMBED_M + th * 0.5)))
			_deep_seat_audit(layer, audit, floor_pd - DEEP_SEAT_EMBED_M + th * 0.5, th, floor_pd, sea_r)
	for pk in kelp_groups.keys():
		var km: MultiMeshInstance3D = _batch_mmi(layer, "Kelp%d" % int(pk), _shared_cyl(layer, 0.09, 0.17, 1.0),
			_kelp_material(layer), kelp_groups[pk], [], grove)
		if km != null:
			km.set_meta("plant_k", int(pk))
	for pk in spire_groups.keys():
		var sm: MultiMeshInstance3D = _batch_mmi(layer, "Spire%d" % int(pk), _shared_cyl(layer, 0.35, 1.1, 1.0),
			_reef_material(layer), spire_groups[pk], [], grove)
		if sm != null:
			sm.set_meta("plant_k", int(pk))
	_batch_mmi(layer, "Reef", _shared_cyl(layer, 1.2, 2.4, 1.0), _reef_material(layer), reef_xf, [], grove)
	_batch_mmi(layer, "TrenchStone", _shared_cyl(layer, 1.0, 1.8, 1.0), _reef_material(layer), stone_xf, [], grove)
	# THE STUMPS: hidden at build; the deep_garden_binder flips them off the
	# service's own depletion book (never a second book here). One one-instance
	# batch per plant so the binder's per-plant visibility law is unchanged.
	var stump_mat: Material = _kelp_material(layer) if kind == 1 else _reef_material(layer)
	var stump_dims: Vector3 = Vector3(0.10, 0.16, 0.55) if kind == 1 else Vector3(0.35, 0.6, 0.6)
	for k in range(3):
		var floor_st: float = _deep_floor_r(layer, plant_dirs[k])
		var stump_r: float = floor_st - DEEP_SEAT_EMBED_M * 0.5 + stump_dims.z * 0.5
		var stump: MultiMeshInstance3D = _batch_mmi(layer, "Stump%d" % k,
			_shared_cyl(layer, stump_dims.x, stump_dims.y, stump_dims.z), stump_mat,
			[Transform3D(_tangent_basis(layer, plant_dirs[k], 0.0),
				(plant_dirs[k] as Vector3) * stump_r)], [], grove)
		_deep_seat_audit(layer, audit, stump_r, stump_dims.z, floor_st, sea_r)
		if stump != null:
			stump.set_meta("plant_k", k)
			stump.visible = false
	grove.set_meta("floor_audit", {"base_min": float(audit[0]), "base_max": float(audit[1]),
		"top_max": float(audit[2]), "count": int(audit[3])})
	node.add_child(grove)



## Record one deep-bed part's seat: base minus the drawn floor at its own
## radial, and top minus the sea line. The builder calls this for every
## transform it appends, so the grove's `floor_audit` meta is the real seat.
static func _deep_seat_audit(layer, audit: Array, center_r: float, height: float, floor_r: float, sea_r: float) -> void:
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
static func _deep_floor_r(layer, dir: Vector3) -> float:
	return layer.radius_m + layer.ground_lift + layer.provider.ground_height(dir)



## Register a bed's three plants as live HarvestService nodes (the gather
## half of the one placement law). Main thread only (service registration
## is a side effect, never worker work).
static func _register_deep_bed(layer, zone_id: String, kind: int, plant_ids: Array,
		plant_dirs: Array, plant_depths: Array, sea_r: float) -> void:
	var svc = _harvest_service(layer)
	if svc == null or not svc.has_method("register_node"):
		return
	if layer._deep_registered.has(plant_ids[0]):
		return
	layer._deep_registered[plant_ids[0]] = true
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
static func _register_land_harvest(layer, inst: Dictionary) -> void:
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
			item_id = _bush_item(layer, int(inst.get("bid", -1)))
			respawn = 45.0
		_:
			return
	var dir: Vector3 = inst["dir"]
	var zone_id: String = layer.provider.zone_for_dir(dir) if layer.provider.has_method("zone_for_dir") else ""
	if zone_id.is_empty():
		return
	var svc = _harvest_service(layer)
	if svc == null or not svc.has_method("register_node"):
		return
	var site_id: String = str(inst.get("site_id", ""))
	if site_id.is_empty() or layer._land_registered.has(site_id):
		return
	layer._land_registered[site_id] = true
	svc.register_node(site_id, zone_id, item_id,
		dir * (layer.radius_m + layer.ground_lift + float(inst.get("h", 0.0))), 1, respawn)



## The bush's yield: the alpine meadow's herb, else iron ore (the retired streamer's
## own bush law -- the biome the site stands in decides).
static func _bush_item(layer, bid: int) -> String:
	if bid == TerrainGen.BiomeId.ALPINE_MEADOW:
		return "res_moonpetal"
	return "res_iron_ore"



## The plant a strand stands on (nearest of the bed's three), so per-plant
## depletion shears the paint honestly.
static func _nearest_plant(layer, plant_dirs: Array, d: Vector3) -> int:
	var owner: int = 0
	for pk in range(plant_dirs.size()):
		if (plant_dirs[pk] as Vector3).angle_to(d) < (plant_dirs[owner] as Vector3).angle_to(d):
			owner = pk
	return owner



## Assign a strand to the nearest plant, but guarantee every plant is painted
## at least once: an unpainted plant outranks a painted one so no registered
## harvest node is left with nothing to gather. `covered` is mutated in place.
static func _claim_plant(layer, plant_dirs: Array, d: Vector3, covered: Array) -> int:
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
		return _nearest_plant(layer, plant_dirs, d)
	covered[owner] = true
	return owner



## The stable per-face accumulator the bed seeds read (world-seed only, no
## day salt -- anchored culture must survive a re-stream). Reads the SAME
## face seed bytes the retired streamer's authored beds derived from, so the garden
## paint (strand placement + its plant_k shearing) is byte-identical to the
## pre-port look.
static func _face_acc(layer, face: int) -> int:
	var bytes: PackedByteArray = TerrainGen.face_seed_bytes(layer.world_seed, face)
	var acc: int = 0
	for b in bytes:
		acc = (acc * 131 + b) % 9007199254740991
	return acc



## The same fold, keyed by a prop chunk: the rock field's scree collars
## need a per-chunk seed (the landmarks use the face's).
static func _chunk_acc(layer, key: int) -> int:
	var bytes: PackedByteArray = SeedChain.derive_seed([layer.world_seed], "props/chunk_acc/%d" % key)
	var acc: int = 0
	for b in bytes:
		acc = (acc * 131 + b) % 9007199254740991
	return acc



## The HarvestService (absent in bare hosts; registration is then skipped).
static func _harvest_service(layer):
	var tree = Engine.get_main_loop()
	if tree == null or not (tree is SceneTree):
		return null
	return (tree as SceneTree).root.get_node_or_null(NodePath("HarvestService"))


## The shelf's green-black kelp (one cached material).
var _kelp_mat_res: StandardMaterial3D = null
var _reef_mat_res: StandardMaterial3D = null


static func _kelp_material(layer) -> StandardMaterial3D:
	if layer._kelp_mat_res != null:
		return layer._kelp_mat_res
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.32, 0.24)
	m.roughness = 1.0
	layer._kelp_mat_res = m
	return m



## The reef's wet stone (one cached material).
static func _reef_material(layer) -> StandardMaterial3D:
	if layer._reef_mat_res != null:
		return layer._reef_mat_res
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.27, 0.27)
	m.roughness = 1.0
	layer._reef_mat_res = m
	return m
