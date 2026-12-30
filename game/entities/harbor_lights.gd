## HarborLights - the coast's answer to the ferry lantern (S14.8's
## two-end light law). The v11 stern lantern settled the BOAT's light;
## the beach never gave the sailor one. This builder stands the two
## landings' lights:
##
##   - build_pier_beacon(): a stone column + caged amber lamp beside
##     the capitol pier head (a flank step off the pier dir, the same
##     south-axis dialect the pans moor uses) -- the sailor reads it
##     from the dark sea;
##   - build_moor_guide(): a flat guide stone at the pans moor flank,
##     an amber ember panel carved into its face -- the far country
##     lights its own sand.
##
## THE NIGHT LAW: both lamps ride the CONCORD SKY CLOCK (the same
## epoch the ferry's closed form reads) -- lit from DUSK_H (18.0) to
## DAWN_H (6.0) sky hours, dark to the sun. One derivation, any
## caller: the globe's ferry tick calls place_night() every second
## with the epoch it already holds. RefCounted builder (static
## build_*), no autoload, no class_name.
extends RefCounted

const DressMerge = preload("res://core/world/dress_merge.gd")

const PropCollider = preload("res://entities/prop_collider.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")

# Seamless grain tiles (scripts/gen_village_textures.py); read-only here.
const TEX_DIR: String = "res://data/textures/village/"

# The night band on the Concord day (hours 0..24). The lamp wakes at
# the dusk boundary itself and sleeps at the dawn one (>= DUSK_H OR
# < DAWN_H) -- the same boundary-honesty the ferry's boarding window
# rides.
const DUSK_H: float = 18.0
const DAWN_H: float = 6.0

# The flank beat: the lights stand one LATERAL step off their berth dirs
# (rotated around the radial up, toward increasing bearing; ~15 m at the
# canon radius), so the pier beacon stands IN THE SHALLOWS beside the pier
# head instead of 80 m up the strand or out to sea.
const BEACON_FLANK_STEP: float = 0.00075

# Heights: the beacon column rises so the SUN-lit band is visible
# from a boat (the lamp sits at ~5.2 m); the guide stone stays low
# (the moor bank is the sand's own light, not a mast).
const BEACON_TOTAL_H: float = 6.4
const GUIDE_TOTAL_H: float = 1.8

# THE DUSK-READ PASS (the two lights must read AT dusk, not only in
# night's black): a lit lamp carries a small warm halo light -- the
# caged lamp breathes it at sea, the ember panel pools it low on the
# sand. Two halos total, tied to the same NIGHT LAW flip, so the
# light budget never grows beyond the two ends it serves.
const HALO_COLOR: Color = Color(1.0, 0.78, 0.42)
const HALO_RANGE_M: float = 9.0
const LAMP_ENERGY_LIT: float = 1.8


## Route dirs come from the vessel law's ONE derivation (lane_dirs)
## so the lights, the boat and the arrival pins share their worlds.
static func _flank(dir: Vector3, spawn_dir: Vector3, sign: float) -> Vector3:
	var lateral: Vector3 = spawn_dir.cross(dir)
	if lateral.length() < 0.001:
		lateral = Vector3(0, 0, 1).cross(dir)
	lateral = lateral.normalized()
	return (dir + lateral * sin(BEACON_FLANK_STEP * sign)).normalized()


## THE PIER BEACON: a stone column beside the pier head. The lamp
## material is carried on the returned node's meta ("lamp") so
## place_night() needs no re-derivation.
static func build_pier_beacon(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable, pier_dir: Vector3, sea_level: float) -> Node3D:
	var spawn_dir: Vector3 = Vector3(0, 1, 0)
	# The beacon stands on the pier side of the ferry's berth (the ferry
	# berths alongside the head one lateral step toward the harbor dock).
	var dir: Vector3 = _flank(pier_dir.normalized(), spawn_dir, -1.0)
	var node := Node3D.new()
	node.name = "PierBeacon"
	parent.add_child(node)
	node.set_meta("walk", walk_surface_h)
	node.set_meta("dir", dir)
	node.set_meta("radius", planet_radius)
	node.set_meta("surface_lift", surface_lift)
	node.set_meta("sea", sea_level)
	var walk: float = float(walk_surface_h.call(dir))
	# THE SEA CLAMP (the vessel law): a light may stand IN the
	# shallows, never UNDER them -- the base reads max(walk, sea).
	var base_r: float = planet_radius + surface_lift + maxf(walk, sea_level)
	node.position = dir * base_r
	_set_tangent_frame(node, dir, spawn_dir)
	# THE COLUMN: stone shaft + door void + the caged lamp head --
	# grey-green stone, a gold finial (the art law: gold = active only,
	# so the metal CAP glows with the lamp band, never the stone).
	# Footing step, corner quoins, cornice and iron shaft bands. In the
	# shallows the base reads max(walk, sea) = sea, so a driven stone
	# plinth below the footing grounds the column on the seabed.
	_box(node, Vector3(0, -1.35, 0), Vector3(2.5, 2.7, 2.5), _STONE_DARK)
	_box(node, Vector3(0, 0.16, 0), Vector3(2.06, 0.32, 2.06), _STONE_DARK)
	_box(node, Vector3(0, 1.2, 0), Vector3(1.7, 2.4, 1.7), _STONE)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(node, Vector3(sx * 0.82, 1.25, sz * 0.82), Vector3(0.22, 2.4, 0.22), _STONE)
	for y in [2.42, 3.92]:
		_box(node, Vector3(0, y, 0), Vector3(1.96, 0.14, 1.96), _STONE)
	_box(node, Vector3(0, 3.2, 0), Vector3(0.55, 1.6, 0.55), _STONE)
	for y in [2.78, 3.58]:
		_box(node, Vector3(0, y, 0), Vector3(0.62, 0.1, 0.62), _FINIAL)
	# THE LANDWARD DOOR: plank slab, stone jambs and lintel, iron straps and
	# a worn stone step -- the keeper's way in from the pier side.
	_box(node, Vector3(0, 0.98, 0.87), Vector3(0.62, 1.28, 0.06), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(sx * 0.41, 1.0, 0.89), Vector3(0.14, 1.46, 0.13), _STONE_DARK)
		_box(node, Vector3(sx * 0.2, 1.02, 0.91), Vector3(0.05, 1.1, 0.04), _IRON)
	_box(node, Vector3(0, 1.74, 0.89), Vector3(1.08, 0.16, 0.15), _STONE_DARK)
	_box(node, Vector3(0, 1.88, 0.9), Vector3(0.32, 0.14, 0.17), _FINIAL)
	for y in [0.68, 1.3]:
		_box(node, Vector3(0, y, 0.91), Vector3(0.56, 0.06, 0.05), _IRON)
	_box(node, Vector3(0, 0.34, 1.04), Vector3(1.04, 0.14, 0.36), _STONE_DARK)
	# SLIT WINDOWS: recessed dark openings with stone sills on both flanks.
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(sx * 0.865, 1.68, 0), Vector3(0.06, 0.72, 0.32), _IRON)
		_sill(node, sx, 2.08)
		_sill(node, sx, 1.28, true)
		for sz in [-1.0, 1.0]:
			_box(node, Vector3(sx * 0.875, 1.68, sz * 0.22), Vector3(0.08, 0.82, 0.08), _STONE_DARK)
	# KEEPER'S LADDER: iron rails and rungs up the seaward back face.
	for sx in [0.26, 0.66]:
		_box(node, Vector3(sx, 2.25, -0.9), Vector3(0.05, 3.3, 0.05), _IRON)
	for i in range(9):
		_box(node, Vector3(0.46, 0.76 + float(i) * 0.36, -0.9), Vector3(0.44, 0.045, 0.06), _IRON)
	# THE GALLERY: a timber deck on four stone corbels with a low post-and-
	# rail balustrade around the lantern room.
	_box(node, Vector3(0, 3.96, 0), Vector3(2.72, 0.14, 2.72), _TIMBER)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(node, Vector3(sx * 1.06, 3.78, sz * 1.06), Vector3(0.28, 0.3, 0.28), _STONE_DARK)
	var rail_pts: Array = [
		Vector3(1.3, 0, 1.3), Vector3(-1.3, 0, 1.3), Vector3(1.3, 0, -1.3), Vector3(-1.3, 0, -1.3),
		Vector3(1.3, 0, 0), Vector3(-1.3, 0, 0), Vector3(0, 0, 1.3), Vector3(0, 0, -1.3)]
	for p in rail_pts:
		_box(node, p + Vector3(0, 4.28, 0), Vector3(0.075, 0.5, 0.075), _TIMBER)
		_box(node, p + Vector3(0, 4.56, 0), Vector3(0.13, 0.06, 0.13), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(0, 4.5, sx * 1.3), Vector3(2.63, 0.065, 0.075), _TIMBER)
		_box(node, Vector3(sx * 1.3, 4.5, 0), Vector3(0.075, 0.065, 2.63), _TIMBER)
		_box(node, Vector3(0, 4.26, sx * 1.3), Vector3(2.63, 0.05, 0.06), _TIMBER)
		_box(node, Vector3(sx * 1.3, 4.26, 0), Vector3(0.06, 0.05, 2.63), _TIMBER)
	# THE CAGE: four slim posts + cap plate + the amber lamp under it.
	for corner in [Vector3(1.0, 4.0, 1.0), Vector3(-1.0, 4.0, 1.0), Vector3(1.0, 4.0, -1.0), Vector3(-1.0, 4.0, -1.0)]:
		_box(node, corner + Vector3(0, 0.4, 0), Vector3(0.14, 0.8, 0.14), _STONE)
	_box(node, Vector3(0, 4.85, 0), Vector3(2.3, 0.15, 2.3), _FINIAL)
	_box(node, Vector3(0, 4.98, 0), Vector3(0.34, 0.2, 0.34), _FINIAL)
	for e in [Vector3(1.0, 0, 0), Vector3(-1.0, 0, 0), Vector3(0, 0, 1.0), Vector3(0, 0, -1.0)]:
		_box(node, e * 1.08 + Vector3(0, 4.4, 0), Vector3(0.08 if absf(e.x) < 0.5 else 0.12, 0.08, 0.12 if absf(e.x) < 0.5 else 0.08), _FINIAL)
	# THE CROWN: stepped stone spire over the gold cap, topped with a slim
	# finial rod and ball (top stays inside BEACON_TOTAL_H).
	_box(node, Vector3(0, 5.1, 0), Vector3(2.08, 0.16, 2.08), _STONE_DARK)
	_box(node, Vector3(0, 5.26, 0), Vector3(1.5, 0.14, 1.5), _STONE_DARK)
	_box(node, Vector3(0, 5.4, 0), Vector3(0.95, 0.14, 0.95), _STONE)
	_box(node, Vector3(0, 5.52, 0), Vector3(0.5, 0.14, 0.5), _STONE)
	_box(node, Vector3(0, 5.78, 0), Vector3(0.12, 0.42, 0.12), _FINIAL)
	_box(node, Vector3(0, 6.02, 0), Vector3(0.22, 0.22, 0.22), _FINIAL)
	var lamp := _lamp(node, Vector3(0, 4.35, 0), 0.34)
	node.set_meta("lamp", lamp.material_override)
	node.set_meta("halo", _halo(node, Vector3(0, 4.35, 0)))
	PropCollider.attach(node)
	# Round-10 dress is added AFTER attach so the collider AABB stays the authored one.
	_beacon_detail(node)
	# The column body + BeaconDetail are ~330 unnamed primitives; fold the whole node
	# per material (named handles -- BeaconDetail, the lantern glass panes -- stay).
	DressMerge.merge_under(node)
	return node


## THE MOOR GUIDE: a flat stone at the pans moor flank, the warm ember
## panel carved on the seaward face.
static func build_moor_guide(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable, moor_dir: Vector3, sea_level: float) -> Node3D:
	var spawn_dir: Vector3 = Vector3(0, 1, 0)
	var dir: Vector3 = _flank(moor_dir.normalized(), spawn_dir, -1.0)
	var node := Node3D.new()
	node.name = "MoorGuide"
	parent.add_child(node)
	node.set_meta("walk", walk_surface_h)
	node.set_meta("dir", dir)
	node.set_meta("radius", planet_radius)
	node.set_meta("surface_lift", surface_lift)
	node.set_meta("sea", sea_level)
	var walk: float = float(walk_surface_h.call(dir))
	var base_r: float = planet_radius + surface_lift + maxf(walk, sea_level)
	node.position = dir * base_r
	_set_tangent_frame(node, dir, spawn_dir)
	_box(node, Vector3(0, 0.13, 0), Vector3(2.6, 0.26, 1.2), _STONE_DARK)
	_box(node, Vector3(0, 0.7, 0), Vector3(2.2, 1.4, 0.8), _STONE)
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(sx * 1.02, 0.7, 0), Vector3(0.2, 1.4, 0.86), _STONE_DARK)
	# THE EMBER PANEL: the amber face plate (a stone inset, not a
	# flame -- the engine-ban dialect keeps wind and water honest).
	var ember := _lamp(node, Vector3(0, 0.7, 0.45), 0.0)
	var ember_mat: Material = ember.material_override
	_box(node, Vector3(0, 0.7, 0.35), Vector3(0.9, 0.8, 0.12), ember_mat)
	_box(node, Vector3(0, 1.55, -0.1), Vector3(1.2, 0.15, 0.9), _FINIAL)
	for z in [-0.24, 0.24]:
		_box(node, Vector3(0, 1.66, z), Vector3(1.5, 0.12, 0.55), _FINIAL)
	node.set_meta("lamp", ember_mat)
	node.set_meta("halo", _halo(node, Vector3(0, 0.7, 0.5)))
	PropCollider.attach(node)
	_guide_detail(node)
	# Fold the guide's unnamed dress per material (named GuideDetail / GuideSunRing stay).
	DressMerge.merge_under(node)
	return node


## THE STRAIT BUOYS (S14.7.4): the Sundered barque's two pins finally
## get their harbor marks -- a floating drum + moor mast + amber lamp
## ON the sea line at a flank step off each pin (one sign each way, the
## BEACON_FLANK_STEP law), so the berthed hull never touches its own
## marker. The lamp rides the SAME night law (place_night -> set_lit),
## so both buoys lit dusk to dawn off the epoch the barque's tick
## already holds. No walk callable by design: a buoy is not a moor
## bank -- its base IS the sea line (the vessel law's float truth),
## which is exactly what makes it a buoy and not a beacon.
static func build_strait_buoys(parent: Node3D, planet_radius: float,
		surface_lift: float, pin_a: Vector3, pin_b: Vector3,
		sea_level: float) -> Array:
	var spawn_dir: Vector3 = Vector3(0, 1, 0)
	var out: Array = []
	var names: Array = ["StraitBuoyMoor", "StraitBuoySeaward"]
	for i in range(2):
		var pin: Vector3 = (pin_a.normalized() if i == 0 else pin_b.normalized())
		var dir: Vector3 = _flank(pin, spawn_dir, -1.0 if i == 0 else 1.0)
		var node := Node3D.new()
		node.name = names[i]
		parent.add_child(node)
		node.set_meta("dir", dir)
		node.set_meta("radius", planet_radius)
		node.set_meta("surface_lift", surface_lift)
		node.set_meta("sea", sea_level)
		# THE SEA LINE IS THE BASE: the drum's bottom sits exactly on
		# the water the vessel law floats on (no walk read -- read the
		# law's comment above).
		var base_r: float = planet_radius + surface_lift + sea_level
		node.position = dir * base_r
		_set_tangent_frame(node, dir, spawn_dir)
		# THE DRUM: a barrel with its own ring band, buoyant by build
		# (it straddles the line: half above, half below). Below it, a
		# short mooring shaft anchors the honest way.
		_box(node, Vector3(0, 0.55, 0), Vector3(1.4, 1.1, 1.4), _STONE)
		for sx in [-1.0, 1.0]:
			_box(node, Vector3(sx * 0.74, 0.55, 0), Vector3(0.1, 1.1, 1.52), _STONE_DARK)
			_box(node, Vector3(0, 0.55, sx * 0.74), Vector3(1.52, 1.1, 0.1), _STONE_DARK)
		_box(node, Vector3(0, 0.55, 0), Vector3(1.55, 0.22, 1.55), _FINIAL)
		_box(node, Vector3(0, -0.45, 0), Vector3(0.4, 0.7, 0.4), _STONE)
		# THE MAST + CAGED LAMP: a slim stick and the amber head, the
		# pier beacon's proportions shrunk to buoy size (it reads from
		# the berthed deck, ~2 m at the waterline below).
		_box(node, Vector3(0, 1.75, 0), Vector3(0.12, 1.4, 0.12), _STONE)
		_box(node, Vector3(0, 2.32, 0), Vector3(0.34, 0.08, 0.34), _FINIAL)
		_box(node, Vector3(0, 2.9, 0), Vector3(0.42, 0.08, 0.42), _FINIAL)
		var lamp := _lamp(node, Vector3(0, 2.62, 0), 0.26)
		node.set_meta("lamp", lamp.material_override)
		node.set_meta("halo", _halo(node, Vector3(0, 2.62, 0)))
		PropCollider.attach(node)
		_buoy_detail(node)
		# Fold the buoy's unnamed dress per material (named BuoyDetail / panes stay).
		DressMerge.merge_under(node)
		out.append(node)
	return out


## THE NIGHT LAW: lit from dusk (18.0) through dawn (6.0), dark to
## the sun. Pure -- the caller carries the epoch; the globe's ferry
## tick passes the epoch it already holds, so the lights and the
## berth clock share one sky.
static func place_night(node: Node3D, epoch_days: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_meta("lamp"):
		return
	var hour: float = fposmod(epoch_days, 1.0) * 24.0
	set_lit(node, hour >= DUSK_H or hour < DAWN_H)


## The lamp flip: emission ON/OFF on the carried material (the truth
## the lamp mesh renders) + the halo light rides the same flip (the
## dusk-read law: the lamp READS at dusk -- a bright face alone dies
## against the fresnel of a lit horizon). The door-void stays stone;
## the metal cap is static.
static func set_lit(node: Node3D, lit: bool) -> void:
	var mat = node.get_meta("lamp")
	if mat == null or not is_instance_valid(mat):
		return
	mat.emission_enabled = lit
	var halo = node.get_meta("halo")
	if halo != null and is_instance_valid(halo):
		halo.visible = lit


## The tangent frame: up = radial, forward = the projection of the
## spawn direction onto the tangent plane (any light is symmetric
## about its mast, so ONE honest frame serves both lands) -- the
## vessel law's own shape: Basis(side, up, forward).
static func _set_tangent_frame(node: Node3D, dir: Vector3, spawn_hint: Vector3) -> void:
	var up: Vector3 = dir
	var fwd: Vector3 = (spawn_hint - up * spawn_hint.dot(up))
	if fwd.length_squared() < 0.0001:
		return
	fwd = fwd.normalized()
	var east: Vector3 = up.cross(fwd).normalized()
	node.basis = Basis(east, up, fwd)


static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _prism(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


## A thin brace/rope stretched between two points of the SAME parent frame.
static func _strut(parent: Node3D, from: Vector3, to: Vector3, thickness: float, mat: Material) -> MeshInstance3D:
	var mid: Vector3 = (from + to) * 0.5
	var span: Vector3 = to - from
	var length: float = maxf(span.length(), 0.01)
	var dir: Vector3 = span / length
	var up_hint: Vector3 = Vector3.UP
	if absf(dir.dot(up_hint)) > 0.99:
		up_hint = Vector3.RIGHT
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thickness, thickness, length)
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.transform = Transform3D(Basis.looking_at(dir, up_hint), mid)
	parent.add_child(mi)
	return mi


static func _torus(parent: Node3D, pos: Vector3, inner: float, outer: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 16
	mesh.ring_segments = 10
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _cone(parent: Node3D, pos: Vector3, top_r: float, bot_r: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bot_r
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


## ROUND-10 BEACON DRESS: a driven waterline skirt, coursed stone blocks on
## the shaft flanks and back face, a door keystone and ring handle, a frieze
## of corbels under the gallery, gallery braces and balusters, ladder
## brackets, a brass lamp room with dark amber panes, crown pinnacles and a
## weather vane. Added after PropCollider.attach (collider AABB unchanged).
static func _beacon_detail(node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "BeaconDetail"
	node.add_child(g)
	_box(g, Vector3(0.0, -0.3, 0.0), Vector3(2.72, 0.28, 2.72), _STONE_DARK)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(g, Vector3(sx * 1.14, 0.3, sz * 1.14), Vector3(0.3, 0.22, 0.3), _STONE)
	var courses: Array = [0.42, 0.82, 1.22, 1.62, 2.02]
	for ci in range(courses.size()):
		var cy: float = float(courses[ci])
		var mat: Material = _STONE_LIGHT if ci % 2 == 0 else _STONE
		for sx in [-1.0, 1.0]:
			for bz in [-0.55, 0.55]:
				_box(g, Vector3(sx * 0.876, cy, bz), Vector3(0.06, 0.3, 0.42), mat)
		for bx in [-0.56, -0.2]:
			_box(g, Vector3(bx, cy, -0.876), Vector3(0.36, 0.3, 0.06), mat)
	# Door dress: extra straps, ring handle, keystone and a worn threshold step.
	for dy in [0.86, 1.5]:
		_box(g, Vector3(0.0, dy, 0.925), Vector3(0.56, 0.055, 0.05), _IRON)
	_torus(g, Vector3(0.19, 1.1, 0.95), 0.05, 0.09, _IRON, Vector3(PI * 0.5, 0.0, 0.0))
	_prism(g, Vector3(0.0, 1.9, 0.95), Vector3(0.24, 0.22, 0.16), _STONE_LIGHT)
	_box(g, Vector3(0.0, 0.42, 1.2), Vector3(1.0, 0.08, 0.22), _STONE_DARK)
	# Frieze corbels under the gallery deck.
	for sx in [-1.0, 1.0]:
		for dz in [-0.72, -0.36, 0.0, 0.36, 0.72]:
			_box(g, Vector3(sx * 0.93, 3.82, dz), Vector3(0.1, 0.12, 0.16), _STONE_LIGHT)
		for dx in [-0.72, -0.36, 0.0, 0.36, 0.72]:
			_box(g, Vector3(dx, 3.82, sx * 0.93), Vector3(0.16, 0.12, 0.1), _STONE_LIGHT)
	# Gallery braces down to the pedestal, plus balusters between the posts.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_strut(g, Vector3(sx * 0.28, 3.28, sz * 0.28), Vector3(sx * 1.15, 3.86, sz * 1.15), 0.07, _TIMBER)
		_box(g, Vector3(sx * 1.3, 4.36, 0.65), Vector3(0.05, 0.36, 0.05), _TIMBER)
		_box(g, Vector3(sx * 1.3, 4.36, -0.65), Vector3(0.05, 0.36, 0.05), _TIMBER)
		_box(g, Vector3(0.65, 4.36, sx * 1.3), Vector3(0.05, 0.36, 0.05), _TIMBER)
		_box(g, Vector3(-0.65, 4.36, sx * 1.3), Vector3(0.05, 0.36, 0.05), _TIMBER)
	# Ladder standoffs and top brackets on the seaward face.
	for sx in [0.26, 0.66]:
		_box(g, Vector3(sx, 3.72, -0.96), Vector3(0.06, 0.2, 0.16), _IRON)
		_box(g, Vector3(sx, 0.62, -0.94), Vector3(0.08, 0.08, 0.12), _IRON)
	# Lamp room: brass mullions and amber panes (non-emissive glass, so the
	# night law still owns the lamp sphere's emission), plus outer cage ties.
	var pane_i: int = 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(g, Vector3(sx * 0.42, 4.46, sz * 0.42), Vector3(0.07, 0.66, 0.07), _BRASS)
		var pane_x := _box(g, Vector3(sx * 0.42, 4.46, 0.0), Vector3(0.025, 0.56, 0.72), _GLASS)
		pane_x.name = "BeaconLanternGlass%d" % pane_i
		pane_i += 1
		var pane_z := _box(g, Vector3(0.0, 4.46, sx * 0.42), Vector3(0.72, 0.56, 0.025), _GLASS)
		pane_z.name = "BeaconLanternGlass%d" % pane_i
		pane_i += 1
		_box(g, Vector3(sx * 1.0, 4.3, 0.0), Vector3(0.06, 0.06, 2.12), _FINIAL)
		_box(g, Vector3(sx * 1.0, 4.74, 0.0), Vector3(0.06, 0.06, 2.12), _FINIAL)
		_box(g, Vector3(0.0, 4.3, sx * 1.0), Vector3(2.12, 0.06, 0.06), _FINIAL)
		_box(g, Vector3(0.0, 4.74, sx * 1.0), Vector3(2.12, 0.06, 0.06), _FINIAL)
	# Crown pinnacles and a slim weather vane on the finial rod.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_cone(g, Vector3(sx * 0.94, 5.3, sz * 0.94), 0.02, 0.11, 0.26, _FINIAL)
	_box(g, Vector3(0.0, 5.68, 0.0), Vector3(0.5, 0.045, 0.045), _FINIAL)
	_prism(g, Vector3(0.0, 5.68, 0.28), Vector3(0.14, 0.2, 0.16), _FINIAL)
	_torus(g, Vector3(0.0, 5.68, 0.0), 0.06, 0.1, _FINIAL)


## ROUND-10 MOOR GUIDE DRESS: stepped footing blocks, a bronze frame around
## the ember panel, rune bars and discs flanking it, an offering step and a
## crowned sun ring (top stays under GUIDE_TOTAL_H).
static func _guide_detail(node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "GuideDetail"
	node.add_child(g)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 1.18, 0.29, 0.44), Vector3(0.26, 0.3, 0.3), _STONE_LIGHT)
		_box(g, Vector3(sx * 1.18, 0.29, -0.44), Vector3(0.26, 0.3, 0.3), _STONE_DARK)
		_box(g, Vector3(sx * 1.14, 0.72, 0.0), Vector3(0.16, 0.5, 0.2), _STONE_LIGHT)
		_box(g, Vector3(sx * 0.62, 1.5, -0.1), Vector3(0.1, 0.12, 0.1), _FINIAL)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.48, 0.7, 0.44), Vector3(0.05, 0.86, 0.08), _BRASS)
		_box(g, Vector3(sx * 0.66, 0.5, 0.42), Vector3(0.16, 0.05, 0.06), _BRASS)
		_box(g, Vector3(sx * 0.66, 0.72, 0.42), Vector3(0.11, 0.05, 0.06), _BRASS)
		_box(g, Vector3(sx * 0.66, 0.94, 0.42), Vector3(0.16, 0.05, 0.06), _BRASS)
		_torus(g, Vector3(sx * 0.66, 1.24, 0.42), 0.04, 0.075, _BRASS, Vector3(PI * 0.5, 0.0, 0.0))
	_box(g, Vector3(0.0, 1.13, 0.44), Vector3(1.02, 0.05, 0.08), _BRASS)
	_box(g, Vector3(0.0, 0.27, 0.44), Vector3(1.02, 0.05, 0.08), _BRASS)
	_box(g, Vector3(0.0, 0.7, 0.42), Vector3(0.06, 0.82, 0.06), _BRASS)
	_box(g, Vector3(0.0, 0.04, 0.78), Vector3(1.3, 0.08, 0.34), _STONE_DARK)
	_box(g, Vector3(0.0, 1.72, -0.1), Vector3(0.1, 0.06, 0.1), _FINIAL)
	var ring := _torus(g, Vector3(0.0, 1.745, -0.1), 0.07, 0.11, _FINIAL)
	ring.name = "GuideSunRing"


## ROUND-10 STRAIT BUOY DRESS: rope bands and timber bumper strakes on the
## drum, a mini lantern room of brass posts with dark amber panes around the
## lamp, a crown boss and a coil of rope on the drum head.
static func _buoy_detail(node: Node3D) -> void:
	var g := Node3D.new()
	g.name = "BuoyDetail"
	node.add_child(g)
	for ry in [0.22, 0.88]:
		_torus(g, Vector3(0.0, ry, 0.0), 0.79, 0.88, _ROPE)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.78, 0.55, 0.0), Vector3(0.06, 0.8, 0.5), _TIMBER)
		_box(g, Vector3(0.0, 0.55, sx * 0.78), Vector3(0.5, 0.8, 0.06), _TIMBER)
	var bpane_i: int = 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(g, Vector3(sx * 0.3, 2.6, sz * 0.3), Vector3(0.04, 0.52, 0.04), _IRON)
		var bx := _box(g, Vector3(sx * 0.3, 2.6, 0.0), Vector3(0.02, 0.44, 0.44), _GLASS)
		bx.name = "BuoyLanternGlass%d" % bpane_i
		bpane_i += 1
		var bz := _box(g, Vector3(0.0, 2.6, sx * 0.3), Vector3(0.44, 0.44, 0.02), _GLASS)
		bz.name = "BuoyLanternGlass%d" % bpane_i
		bpane_i += 1
	_box(g, Vector3(0.0, 3.0, 0.0), Vector3(0.12, 0.12, 0.12), _FINIAL)
	_torus(g, Vector3(0.48, 1.14, 0.0), 0.11, 0.2, _ROPE)
	_torus(g, Vector3(0.48, 1.19, 0.02), 0.1, 0.18, _ROPE)


## The stone sill/lintel pair around a flank slit window.
static func _sill(parent: Node3D, sx: float, y: float, lower: bool = false) -> void:
	_box(parent, Vector3(sx * 0.885, y, 0), Vector3(0.1, 0.1, 0.5), _STONE_DARK)
	if not lower:
		_box(parent, Vector3(sx * 0.895, y + 0.06, 0), Vector3(0.13, 0.06, 0.58), _STONE)


static func _lamp(parent: Node3D, pos: Vector3, radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = maxf(radius, 0.2)
	mesh.height = mesh.radius * 2.0
	# T099: a 0.2-0.34 m lamp globe needs no 64x32 grid (4,224 -> 120 tris).
	mesh.radial_segments = 10
	mesh.rings = 5
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _LAMP
	parent.add_child(mi)
	return mi


# The painted night: grey-green stone, gold finial caps, and the amber
# lamp law the ferry lantern already set.
static var _STONE: StandardMaterial3D = _make_mat(Color(0.42, 0.48, 0.45), 0.95, "stone", 1.6)
static var _STONE_DARK: StandardMaterial3D = _make_mat(Color(0.32, 0.37, 0.35), 0.95, "stone", 1.4)
static var _STONE_LIGHT: StandardMaterial3D = _make_mat(Color(0.54, 0.58, 0.52), 0.95, "stone", 1.6)
static var _TIMBER: StandardMaterial3D = _make_mat(Color(0.38, 0.27, 0.17), 0.9, "wood", 0.9)
static var _IRON: StandardMaterial3D = _make_mat(Color(0.24, 0.25, 0.27), 0.55)
static var _ROPE: StandardMaterial3D = _make_mat(Color(0.60, 0.52, 0.36), 0.95)
static var _BRASS: StandardMaterial3D = _make_mat(Color(0.74, 0.58, 0.28), 0.38)
## Amber glass: non-emissive so the night law still owns the lamp's glow.
static var _GLASS: StandardMaterial3D = _make_mat(Color(0.95, 0.82, 0.55), 0.15)
static var _FINIAL: StandardMaterial3D = _make_mat(Color(0.85, 0.70, 0.30), 0.5)
static var _LAMP: StandardMaterial3D = _make_lamp()


static func _make_mat(c: Color, rough: float, grain: String = "", tile_m: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if grain != "":
		m.albedo_texture = load(TEX_DIR + grain + ".png")
		m.normal_enabled = true
		m.normal_texture = load(TEX_DIR + grain + "_n.png")
		m.normal_scale = 0.85
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * (1.0 / tile_m)
		m.uv1_triplanar_sharpness = 4.0
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _make_lamp() -> StandardMaterial3D:
	var m := _make_mat(Color(1.0, 0.75, 0.35), 0.4)
	# DARK at build time by law (the dawn build is not a lit lamp --
	# the NIGHT LAW owns the flip, not the builder). The LIT energy is
	# set here so the dusk flip pops (a 1.0 face is a dim ember against
	# the fresnel of a lit horizon).
	m.emission_enabled = false
	m.emission_energy_multiplier = LAMP_ENERGY_LIT
	return m


## The warm halo light: small reach, ties to the NIGHT LAW flip via
## set_lit (visible false at build -- a dawn-built light must sleep).
static func _halo(parent: Node3D, pos: Vector3) -> OmniLight3D:
	var halo := OmniLight3D.new()
	halo.light_color = HALO_COLOR
	halo.omni_range = HALO_RANGE_M
	halo.light_energy = 1.4
	halo.shadow_enabled = false
	# Drop out of the light list past the lamp's own reach (T097 idle lights).
	SkyLaw.fade_omni(halo)
	halo.position = pos
	halo.visible = false
	parent.add_child(halo)
	return halo
