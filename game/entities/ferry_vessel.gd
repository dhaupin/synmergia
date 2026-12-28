## FerryVessel -- the Pans Runner (S14.5's missing boat, S14.6's ride).
## The route +
## schedule are live server truth (data/vehicles/veh_pans_ferry.tres
## through FerrySchedule's closed form); the VESSEL physically rides
## the lane AND carries who stands on her deck:
##
##   - build() stands the hull from plain authored primitives (timber
##     hull + deck, hold tent, lateen mast + yard + canvas, stern
##     lantern) -- the engine-ban dialect (no combustion, wind and
##     water only); the hull collides in PIECES the way the pier
##     plates do (the deck walkable, the belly + hold solid, a thin
##     mast blocker) so the deck is STANDABLE for the ride;
##   - place(t) rides the pier<->pans lane: t=0 berthed at the capitol
##     pier's water face, t=1 floating off the pans mooring flank; in
##     between the hull floats ON the sea line (the ocean is the water
##     law's own surface; walk_surface_h at sea dirs returns the
##     seabed, so the sea level clamps it back up) and the vessel's
##     frame points along the travel tangent, bow toward the pans leg;
##   - THE DECK RIDE (S14.6): whoever stands on the deck panel rides
##     the hull's delta -- place() finds the riders BEFORE the hull
##     moves, then re-weaves each through the old->new transform, and
##     every carried body carries the "deck_rides" anchor meta (the
##     player's snap law honors it; the roster clears it on step-off).
##
## The pier-end dir is TerrainGen's pier law (pier_berth_dir: alongside
## the pier head) so the visible berth IS the pier the route declares. RefCounted
## builder (static build()), no autoload, no class_name.
extends RefCounted

const DressMerge = preload("res://core/world/dress_merge.gd")

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")

# Seamless grain tiles (scripts/gen_village_textures.py); read-only here.
const TEX_DIR: String = "res://data/textures/village/"

# The pans-side berthing flank: the PansMonolith's own moor step
# (the same south-axis beat keeps the two laws one dialect).
const PAN_MOOR_STEP: float = 0.004

# The hull draft: the float height ABOVE the water line.
const FLOAT_LIFT: float = 0.45

# The pier berth: the ferry now ties up ALONGSIDE the pier head over open
# water (TerrainGen.pier_berth_dir), so she floats on the same sea line as
# the rest of her lane -- no lift above the water. Her deck top sits
# ~0.27 m above the head boards (a step up at the gangway).
const PIER_BERTH_LIFT: float = FLOAT_LIFT

# The pans moor (the far end's berth, v12): the runner ties off at
# the mooring flank in the shallows -- beached lightly, keel just at
# the bank line.
const PAN_MOOR_LIFT: float = 0.9


# THE DECK RIDE (S14.6): where a rider's CENTER must sit (vessel-
# local) to be carried, around the deck panel's mid-deck line. The
# deck top is local y 0.94 (the 0.85 panel lift + half plate); a
# body standing there centers ~0.9-1.2 m above its feet, so the
# band spans the deck top through the hold-tent roof (standing on
# the tent also rides -- a body does not fall off a tent mid-lane).
const DECK_RIDE_SYM: Vector3 = Vector3(0.0, 1.15, 0.0)
const DECK_RIDE_HALF: Vector3 = Vector3(1.7, 1.85, 5.4)

# The anchor meta the carry law stamps on every carried body (the
# player's snap law honors it: the terrain radial home never pulls
# a body whose ground is a moving hull).
const RIDER_ANCHOR: String = "deck_rides"


## Route dirs (precomputed once): [pier_dir, pans_moor_dir].
static func lane_dirs() -> Array:
	var pier_dir: Vector3 = TerrainGen.pier_berth_dir()
	var spawn_dir: Vector3 = TerrainGen.SPAWN_CENTER
	var pans_dir: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var pans_south: Vector3 = spawn_dir.cross(pans_dir).normalized()
	var pans_moor: Vector3 = pans_dir.rotated(pans_south, PAN_MOOR_STEP).normalized()
	return [pier_dir.normalized(), pans_moor.normalized()]


static func build(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable, sea_level: float) -> Node3D:
	var lane: Array = lane_dirs()
	return build_vessel(parent, "PansRunner", lane[0], lane[1],
		planet_radius, surface_lift, walk_surface_h, sea_level)


## THE SUNDERED BARQUE (S14.7.3): Old Brack's last boat, the data route
## veh_sundered_barque already declares (waypoint_strait_moor <->
## waypoint_strait_seaward through FerrySchedule). Same hull dialect,
## same place() law -- only the LANE differs: the two pins' own
## positions from the gateway data, normalized to dirs at boot by the
## caller (DataService truth, never an in-file bearing).
static func build_barque(parent: Node3D, lane_a: Vector3, lane_b: Vector3,
		planet_radius: float, surface_lift: float,
		walk_surface_h: Callable, sea_level: float) -> Node3D:
	return build_vessel(parent, "SunderedBarque", lane_a.normalized(),
		lane_b.normalized(), planet_radius, surface_lift,
		walk_surface_h, sea_level)


## THE GENERIC HULL: one builder, any lane, any name. The place() law
## reads ONLY the metas this stamps (the two lane dirs, radius, lift,
## sea level, the walk callable); the piece colliders and the deck
## ride ride along for free (one law, any caller -- the barque carries
## riders exactly like the runner).
static func build_vessel(parent: Node3D, vessel_name: String,
		lane_a: Vector3, lane_b: Vector3, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable,
		sea_level: float) -> Node3D:
	var vessel := Node3D.new()
	vessel.name = vessel_name
	parent.add_child(vessel)
	# The lane lives on the vessel so place() needs no recompute
	# (importantly: the walk callable is stored too -- the tick law
	# calls place with no extra plumbing).
	vessel.set_meta("lane_a", lane_a.normalized())
	vessel.set_meta("lane_b", lane_b.normalized())
	vessel.set_meta("radius", planet_radius)
	vessel.set_meta("surface_lift", surface_lift)
	vessel.set_meta("sea", sea_level)
	vessel.set_meta("walk", walk_surface_h)

	# THE HULL: a lean lateen runner in the box dialect -- flat
	# belly + rising bow/stern prisms + deck panels + hold tent.
	# THE PIECE-COLLIDER LAW (the deck ride): the old one-belt attach
	# boxed the WHOLE vessel (mast + rig included), so its top face
	# rode ~7 m up and the deck below was unreachable -- nobody could
	# ever stand a ride. The hull now collides in PIECES the way the
	# pier plates do: the walkable deck panel, the solid belly + hold,
	# and a thin mast blocker; the hanging rig stays uncollided.
	var hull := Node3D.new()
	hull.name = "Hull"
	vessel.add_child(hull)
	_box(hull, Vector3(0, 0.0, 0), Vector3(3.2, 1.1, 9.0), _HULL)
	_prism(hull, Vector3(0, 0.55, 5.1), Vector3(3.0, 1.4, 2.2), _HULL)  # the bow
	_prism(hull, Vector3(0, 0.55, -5.1), Vector3(3.0, 1.4, 2.0), _HULL)  # the stern
	var deck_panel := Node3D.new()
	deck_panel.name = "DeckPanel"
	vessel.add_child(deck_panel)
	_box(deck_panel, Vector3(0, 0.85, 0), Vector3(3.0, 0.18, 9.6), _DECK)
	var hold := Node3D.new()
	hold.name = "Hold"
	vessel.add_child(hold)
	_box(hold, Vector3(0, 1.8, -1.6), Vector3(2.6, 1.5, 3.4), _CANVAS)  # the hold tent
	var mast_block := Node3D.new()
	mast_block.name = "MastBlock"
	vessel.add_child(mast_block)
	_box(mast_block, Vector3(0, 3.8, 0.4), Vector3(0.16, 6.4, 0.16), _MAST)  # the mast
	# THE LATEEN RIG: the long spar canted off vertical; the canvas a
	# slim panel flying under the spar. DECORATIVE by law (no
	# collider): rigging is how it hangs, not a wall.
	var yard := Node3D.new()
	yard.name = "LateenYard"
	yard.position = Vector3(0, 5.6, 0.4)
	yard.rotation_degrees = Vector3(0.0, 0.0, 35.0)
	vessel.add_child(yard)
	_box(yard, Vector3(0, -1.6, 0.0), Vector3(0.12, 7.2, 0.12), _MAST)
	# THE SAIL: a raked lateen triangle stitched from gores along the spar
	# so the cloth tapers to the tack, billows and carries seams instead
	# of one flat slab.
	var gores: int = 8
	for g in range(gores):
		var t: float = (float(g) + 0.5) / float(gores)
		var gy: float = -4.7 + 6.3 * t
		var gd: float = 6.3 / float(gores) + 0.02
		var gw: float = 0.5 + 4.2 * pow(t, 0.85)
		var belly: float = 0.16 * sin(PI * t)
		var gmat: StandardMaterial3D = _CANVAS_SHADE if g % 2 == 1 else _CANVAS
		_box(yard, Vector3(belly, gy, -gw * 0.5), Vector3(0.06, gd, gw), gmat)
	# Sail tell-tales (reef points) along the leech.
	for g in range(3):
		var tt: float = 0.35 + 0.25 * float(g)
		var tw: float = 0.5 + 4.2 * pow(tt, 0.85)
		var ty: float = -4.7 + 6.3 * tt
		_cyl(yard, Vector3(0.08, ty, -tw - 0.06), 0.03, 0.12, _ROPE, Vector3(PI * 0.5, 0.0, 0.0))
	# Two stitched canvas repair patches on the leech gores -- the sail reads
	# as mended cloth from the shore, never a fresh single sheet.
	_box(yard, Vector3(0.17, -0.37, -1.62), Vector3(0.03, 0.62, 0.72), _PATCH)
	_box(yard, Vector3(0.145, -1.7, -1.92), Vector3(0.03, 0.44, 0.5), _PATCH)
	# THE STERN LANTERN: the Concord marker light (the crossing is
	# honest water time; the light is what the beach watches for).
	var lamp := MeshInstance3D.new()
	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.16
	lamp_mesh.height = 0.32
	# T099: small stern lantern orb: 10x5 (120 tris, was 4,224).
	lamp_mesh.radial_segments = 10
	lamp_mesh.rings = 5
	lamp.mesh = lamp_mesh
	lamp.material_override = _LANTERN
	lamp.layers = BodyFinish.BODY_LAYER
	lamp.position = Vector3(0, 1.7, -5.4)
	vessel.add_child(lamp)
	# DECORATIVE DETAIL (siblings of the four collider pieces, so the
	# piece-collider AABBs and the deck ride law stay exactly as authored).
	_hull_detail(vessel)
	_deck_detail(vessel)
	_tent_detail(vessel)
	_rig_detail(vessel)
	_stern_lantern_detail(vessel)
	_sail_detail(yard)
	_bow_detail(vessel)
	_helm_detail(vessel)
	_variant_detail(vessel, vessel_name)

	# THE BERTH COLLIDERS (the piece law): the moored boat is a dock
	# face walk-up AND a standable deck: the deck panel is the
	# walkable surface, the belly + hold block like any prop, a thin
	# blocker stands in the mast line. Each joins the climbable group
	# (the deck is climbable out of the water), and the piece bodies
	# feed the "colliders" meta the ride query excludes.
	var excl: Array[RID] = []
	for piece in [hull, deck_panel, hold, mast_block]:
		var pb: StaticBody3D = PropCollider.attach(piece)
		if pb != null:
			excl.append(pb.get_rid())
	vessel.set_meta("colliders", excl)
	# THE DRESS MERGE runs AFTER the berth colliders: a piece that carries a
	# StaticBody3D has a child, and the merge never touches a node with children.
	DressMerge.merge_under(vessel)

	place(vessel, 0.0)
	return vessel


## RIDE LAW: t in [0, 1] walks the lane pier -> pans. At sea the hull
## floats on the sea line; at the pier end it rides the berth lift.
## THE DECK RIDE: place() finds the riders ON the deck BEFORE the
## hull moves (they are local to the old frame), then re-weaves each
## through the old->new transform -- one law, any caller, so a
## carried rider and the hull never disagree (the globe's 1 s tick
## is the caller today; the closed-form t is the only input). The
## carried roster keeps the "deck_rides" anchor live while a body
## stands on her and CLEARS it the tick after they step off.
static func place(vessel: Node3D, t: float) -> void:
	var riders: Array = _deck_riders(vessel)
	var old_xform: Transform3D = vessel.global_transform
	var walk_surface_h: Callable = vessel.get_meta("walk")
	var lane_a: Vector3 = vessel.get_meta("lane_a")
	var lane_b: Vector3 = vessel.get_meta("lane_b")
	var radius: float = float(vessel.get_meta("radius"))
	var surface_lift: float = float(vessel.get_meta("surface_lift"))
	var sea: float = float(vessel.get_meta("sea"))
	# THE LANE: spherical slerp pier -> pans (the arc the ferry runs).
	var dir: Vector3 = lane_a.slerp(lane_b, clampf(t, 0.0, 1.0)).normalized()
	# THE LIFT LAW: the hull floats at the SEA line (never the seabed);
	# at the pier start the berth rides the pier berth lift.
	var walk: float = float(walk_surface_h.call(dir))
	var lift_extra: float = FLOAT_LIFT
	if t <= 0.02:
		lift_extra = PIER_BERTH_LIFT
	elif t >= 0.98:
		lift_extra = PAN_MOOR_LIFT
	var r: float = radius + surface_lift + maxf(walk, sea) + lift_extra
	vessel.position = dir * r
	# THE FRAME: up = radial; the bay model's forward (+Z, where the
	# bow prism sits) points along the travel tangent -- the projection
	# of the pans leg onto the plane orthogonal to up (the slerp's own
	# tangent at this point).
	var up: Vector3 = dir
	var tangent: Vector3 = (lane_b - up * lane_b.dot(up))
	if tangent.length() < 0.001:
		return
	tangent = tangent.normalized()
	var side: Vector3 = up.cross(tangent).normalized()
	vessel.basis = Basis(side, up, tangent)
	_carry_riders(vessel, riders, old_xform)


## THE CARRY: each rider's old position is a point of the OLD frame;
## pulled through the old->new transform, they stand where the deck
## carried them. Anchor meta live while they stand, cleared on the
## first tick after a step-off (the roster vs the fresh detection).
static func _carry_riders(vessel: Node3D, riders: Array, old_xform: Transform3D) -> void:
	var new_xform: Transform3D = vessel.global_transform
	var kept: Dictionary = {}
	for b in riders:
		if b == null or not is_instance_valid(b):
			continue
		var local: Vector3 = old_xform.affine_inverse() * b.global_position
		b.global_position = new_xform * local
		b.set_meta(RIDER_ANCHOR, vessel)
		kept[b.get_instance_id()] = true
	var roster: Dictionary = {}
	if vessel.has_meta("ride_roster"):
		roster = vessel.get_meta("ride_roster")
	for id_old in roster:
		if kept.has(id_old):
			continue
		var gone: Node = instance_from_id(id_old)
		if gone != null and is_instance_valid(gone) and gone.has_meta(RIDER_ANCHOR):
			var anchor = gone.get_meta(RIDER_ANCHOR)
			# Only THIS vessel's anchor clears (a future second vessel
			# never steals another's rider).
			if anchor == vessel:
				gone.remove_meta(RIDER_ANCHOR)
	vessel.set_meta("ride_roster", kept)


## The riders standing on the deck panel RIGHT NOW (vessel-local
## center box). Two legs, same box law: players ride as real physics
## bodies (space shape-query, the vessel's own piece colliders
## excluded); Entity bodies (NPCs, guards, enemies) are code-moved
## and carry no physics shape, so they come off the entity roster
## when the service is live (defensive: script-mode probes may mount
## none). Nothing outside the box ever rides.
static func _deck_riders(vessel: Node3D) -> Array:
	if vessel == null or not is_instance_valid(vessel) or not vessel.is_inside_tree():
		return []
	var out: Array = []
	var space := vessel.get_world_3d().direct_space_state
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.0 * DECK_RIDE_HALF.x, 2.0 * DECK_RIDE_HALF.y, 2.0 * DECK_RIDE_HALF.z)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = vessel.global_transform * Transform3D(Basis(), DECK_RIDE_SYM)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.collision_mask = 0xffffffff
	if vessel.has_meta("colliders"):
		q.exclude = vessel.get_meta("colliders")
	for h in space.intersect_shape(q, 32):
		var c = h.get("collider")
		if c is CharacterBody3D and _in_deck_box(vessel, c):
			out.append(c)
	var es = vessel.get_tree().root.get_node_or_null("EntityService")
	if es != null and es.has_method("get_entities_in_radius"):
		var EntityScript = load("res://core/entities/entity.gd")
		for etype in [EntityScript.EntityType.PLAYER, EntityScript.EntityType.NPC, EntityScript.EntityType.ENEMY]:
			for e in es.get_entities_in_radius(vessel.global_position, 12.0, etype):
				if e != null and is_instance_valid(e) and (e is Node3D) and not out.has(e) and _in_deck_box(vessel, e):
					out.append(e)
	return out


## The vessel-local box test every candidate rider must pass.
static func _in_deck_box(vessel: Node3D, body: Node3D) -> bool:
	var local: Vector3 = vessel.global_transform.affine_inverse() * body.global_position
	var d: Vector3 = (local - DECK_RIDE_SYM).abs()
	return d.x <= DECK_RIDE_HALF.x and d.y <= DECK_RIDE_HALF.y and d.z <= DECK_RIDE_HALF.z


static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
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


static func _cyl(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	# T103: <=0.34 m casks, bedrolls, barrels, masts: 12x1 (72 tris, was 768).
	mesh.radial_segments = 12
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## A thin spar/rope stretched between two points of the SAME parent frame.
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


## A tapered round cap (lantern roofs, crown pips, finials).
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


# The painted runner: dark tar hull, pale deck, weathered canvas,
# tall timber spars, and the Concord lantern light (emissive). The
# timber/deck carry the village wood grain triplanar in local metres.
static var _HULL: StandardMaterial3D = _make_mat(Color(0.30, 0.20, 0.14), 0.9, "wood", 1.6)
static var _DECK: StandardMaterial3D = _make_mat(Color(0.55, 0.42, 0.28), 0.85, "wood", 1.1)
static var _CANVAS: StandardMaterial3D = _make_mat(Color(0.84, 0.80, 0.68), 0.95)
static var _CANVAS_SHADE: StandardMaterial3D = _make_mat(Color(0.74, 0.70, 0.58), 0.95)
static var _MAST: StandardMaterial3D = _make_mat(Color(0.42, 0.30, 0.18), 0.85, "wood", 0.7)
static var _DARK: StandardMaterial3D = _make_mat(Color(0.22, 0.16, 0.12), 0.9, "wood", 1.4)
static var _ROPE: StandardMaterial3D = _make_mat(Color(0.60, 0.52, 0.36), 0.95)
static var _IRON: StandardMaterial3D = _make_mat(Color(0.24, 0.25, 0.27), 0.55)
## Mended sail canvas and the masthead pennant: sun-faded ochre.
static var _PATCH: StandardMaterial3D = _make_mat(Color(0.64, 0.50, 0.34), 0.95)
static var _PENNANT: StandardMaterial3D = _make_mat(Color(0.66, 0.28, 0.22), 0.95)
static var _LANTERN: StandardMaterial3D = _make_lantern()
## Round-10 dress: warm brass fittings, pale painted trim, amber glass that
## stays DARK to the sun (the night law owns the lamp sphere's emission),
## a tarpaulin blue, and the barque's crimson.
static var _BRASS: StandardMaterial3D = _make_metal(Color(0.74, 0.58, 0.28), 0.38)
static var _TRIM: StandardMaterial3D = _make_mat(Color(0.80, 0.74, 0.60), 0.9)
static var _GLASS: StandardMaterial3D = _make_mat(Color(0.95, 0.82, 0.55), 0.15)
static var _TARP: StandardMaterial3D = _make_mat(Color(0.36, 0.44, 0.50), 0.95)
static var _CRIMSON: StandardMaterial3D = _make_mat(Color(0.52, 0.13, 0.12), 0.92)


static func _make_metal(c: Color, rough: float) -> StandardMaterial3D:
	var m := _make_mat(c, rough)
	m.metallic = 0.6
	m.metallic_specular = 0.55
	return m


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


static func _make_lantern() -> StandardMaterial3D:
	var m := _make_mat(Color(1.0, 0.75, 0.35), 0.4)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.62, 0.20)
	m.emission_energy_multiplier = 1.6
	return m


## Hull silhouette dress: keel, stem and stern posts, gunwales, wales,
## outer frames, transom board and a rope rail on stanchions. All in
## the decorative sibling group, never inside a collider piece.
static func _hull_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "HullDetail"
	vessel.add_child(g)
	_box(g, Vector3(0, -0.68, 0), Vector3(0.26, 0.28, 9.0), _DARK)
	var stem := _box(g, Vector3(0, 0.9, 6.16), Vector3(0.26, 1.7, 0.32), _DARK)
	stem.rotation.x = -0.24
	var sternpost := _box(g, Vector3(0, 0.75, -6.12), Vector3(0.26, 1.2, 0.32), _DARK)
	sternpost.rotation.x = 0.18
	# Transom board behind the deck.
	_box(g, Vector3(0, 1.08, -4.86), Vector3(2.9, 0.72, 0.14), _MAST)
	_box(g, Vector3(0, 1.48, -4.86), Vector3(3.0, 0.1, 0.2), _DARK)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 1.5, 0.66, -0.1), Vector3(0.16, 0.22, 8.8), _MAST)
		_box(g, Vector3(sx * 1.64, 0.22, 0), Vector3(0.12, 0.18, 8.8), _DARK)
		_box(g, Vector3(sx * 1.67, -0.14, 0), Vector3(0.1, 0.14, 8.4), _HULL)
		for z in [-3.9, -2.6, 2.6, 3.9]:
			_box(g, Vector3(sx * 1.67, -0.06, z), Vector3(0.14, 0.95, 0.16), _DARK)
		for z in [-4.2, -3.0, -1.8, -0.6, 0.6, 1.8, 3.0, 4.2]:
			_box(g, Vector3(sx * 1.44, 0.95, z), Vector3(0.07, 0.4, 0.07), _MAST)
		_box(g, Vector3(sx * 1.44, 1.12, 0), Vector3(0.035, 0.035, 8.6), _ROPE)
	# Rudder blade and tiller at the stern.
	_box(g, Vector3(0.0, 0.08, -6.42), Vector3(0.14, 1.1, 0.62), _DARK)
	_box(g, Vector3(0.0, 1.05, -5.85), Vector3(0.08, 0.08, 1.1), _MAST)
	# Hemp rope fenders hung from the gunwale on both sides -- the rub rail
	# that keeps the tar hull off the pier.
	for sx in [-1.0, 1.0]:
		for z in [-2.4, 0.6, 3.0]:
			_cyl(g, Vector3(sx * 1.57, 0.42, z), 0.11, 0.5, _ROPE)
			_box(g, Vector3(sx * 1.5, 0.8, z), Vector3(0.05, 0.26, 0.05), _ROPE)
	# Round-10 hull dress: strake relief, a wider cap rail, extra outer frames,
	# chain plates with deadeyes, belaying pins, rudder straps, stern
	# pilasters and the painted name board on the transom.
	for sx in [-1.0, 1.0]:
		for band in [-0.36, -0.04, 0.28, 0.46]:
			var bm: Material = _DARK if band < -0.2 else _HULL
			_box(g, Vector3(sx * 1.61, band, 0.0), Vector3(0.05, 0.09, 8.86), bm)
		_box(g, Vector3(sx * 1.50, 0.80, 0.0), Vector3(0.22, 0.08, 8.9), _MAST)
		for ez in [-4.42, 4.42]:
			_box(g, Vector3(sx * 1.50, 0.86, ez), Vector3(0.26, 0.12, 0.2), _DARK)
		for fz in [-1.3, 1.3]:
			_box(g, Vector3(sx * 1.66, -0.08, fz), Vector3(0.12, 0.88, 0.14), _MAST)
		for cz in [-1.2, 0.3]:
			_box(g, Vector3(sx * 1.63, 0.62, cz), Vector3(0.07, 0.42, 0.12), _IRON)
			_torus(g, Vector3(sx * 1.69, 0.85, cz), 0.05, 0.09, _DARK, Vector3(0.0, 0.0, PI * 0.5))
		for pz in [-3.2, -1.8, 1.2, 2.4]:
			_box(g, Vector3(sx * 1.39, 0.86, pz), Vector3(0.05, 0.13, 0.05), _MAST)
	for ry in [0.36, -0.06]:
		_box(g, Vector3(0.0, ry, -6.42), Vector3(0.19, 0.08, 0.68), _IRON)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 1.34, 1.12, -4.9), Vector3(0.16, 0.86, 0.16), _MAST)
		_box(g, Vector3(sx * 1.34, 1.58, -4.9), Vector3(0.2, 0.1, 0.2), _BRASS)
	var nb := _box(g, Vector3(0.0, 1.24, -4.95), Vector3(1.7, 0.34, 0.06), _TRIM)
	nb.name = "NameBoard"
	_box(g, Vector3(0.0, 1.24, -4.985), Vector3(1.26, 0.13, 0.035), _BRASS)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(g, Vector3(sx * 0.74, 1.24 + sy * 0.11, -4.985), Vector3(0.07, 0.07, 0.04), _BRASS)


## Deck furniture: hatch coaming and battens, thwarts, plank seams,
## a shipped barrel, a crate and a coiled mooring rope.
static func _deck_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "DeckDetail"
	vessel.add_child(g)
	for x in [-1.0, -0.5, 0.5, 1.0]:
		_box(g, Vector3(x, 0.947, -0.05), Vector3(0.03, 0.012, 9.4), _DARK)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.72, 1.02, 1.75), Vector3(0.12, 0.16, 1.9), _MAST)
	_box(g, Vector3(0, 1.02, 0.80), Vector3(1.56, 0.16, 0.12), _MAST)
	_box(g, Vector3(0, 1.02, 2.70), Vector3(1.56, 0.16, 0.12), _MAST)
	_box(g, Vector3(0, 1.04, 1.75), Vector3(1.44, 0.06, 1.76), _DECK)
	for z in [1.03, 1.51, 1.99, 2.47]:
		_box(g, Vector3(0, 1.09, z), Vector3(1.48, 0.04, 0.1), _DARK)
	for z in [3.45, -3.85]:
		_box(g, Vector3(0, 1.02, z), Vector3(2.6, 0.08, 0.42), _DECK)
		for sx in [-1.0, 1.0]:
			_box(g, Vector3(sx * 1.1, 0.9, z), Vector3(0.18, 0.26, 0.28), _MAST)
	# Shipped cargo and the coil of rope by the bow thwart.
	_cyl(g, Vector3(-0.95, 1.30, 3.05), 0.3, 0.72, _DECK)
	_cyl(g, Vector3(-0.95, 1.12, 3.05), 0.32, 0.07, _IRON)
	_cyl(g, Vector3(-0.95, 1.48, 3.05), 0.32, 0.07, _IRON)
	_box(g, Vector3(0.84, 1.25, 2.95), Vector3(0.66, 0.62, 0.66), _DECK)
	_box(g, Vector3(0.84, 1.14, 2.95), Vector3(0.7, 0.06, 0.7), _DARK)
	_box(g, Vector3(0.84, 1.36, 2.95), Vector3(0.7, 0.06, 0.7), _DARK)
	_torus(g, Vector3(0.55, 1.0, 4.1), 0.14, 0.3, _ROPE)
	_torus(g, Vector3(0.58, 1.04, 4.12), 0.13, 0.26, _ROPE)
	# Provision sacks, a slop bucket and two oars lashed along the hold sides.
	_box(g, Vector3(0.95, 1.08, 3.75), Vector3(0.48, 0.28, 0.36), _CANVAS_SHADE)
	_box(g, Vector3(1.02, 1.34, 3.72), Vector3(0.4, 0.24, 0.3), _CANVAS)
	_cyl(g, Vector3(-0.35, 1.1, 4.25), 0.16, 0.28, _DECK)
	_cyl(g, Vector3(-0.35, 1.21, 4.25), 0.17, 0.04, _IRON)
	for sx in [-1.0, 1.0]:
		_cyl(g, Vector3(sx * 1.35, 1.48, -1.4), 0.035, 2.9, _MAST, Vector3(PI * 0.5, 0.0, 0.0))
		_box(g, Vector3(sx * 1.35, 1.48, 0.16), Vector3(0.05, 0.16, 0.62), _DARK)
		for z in [-1.9, -0.6]:
			_box(g, Vector3(sx * 1.36, 1.48, z), Vector3(0.07, 0.12, 0.08), _ROPE)
	# Round-10 deck dress: a second cask, a stacked crate, a fish trunk, a
	# stern locker with brass catches and two more rope coils.
	var cask := _cyl(g, Vector3(-1.0, 1.26, 1.02), 0.25, 0.58, _DECK)
	cask.name = "DeckCask"
	for hy in [1.12, 1.4]:
		_cyl(g, Vector3(-1.0, hy, 1.02), 0.27, 0.06, _IRON)
	var topcrate := _box(g, Vector3(0.82, 1.62, 2.95), Vector3(0.48, 0.4, 0.48), _MAST)
	topcrate.name = "CrateTop"
	_box(g, Vector3(0.82, 1.62, 2.95), Vector3(0.52, 0.05, 0.52), _IRON)
	_box(g, Vector3(-0.62, 1.12, 3.72), Vector3(0.44, 0.34, 0.38), _TARP)
	_box(g, Vector3(-0.62, 1.3, 3.72), Vector3(0.48, 0.05, 0.42), _DARK)
	var locker := _box(g, Vector3(0.0, 1.06, -4.46), Vector3(1.8, 0.24, 0.44), _MAST)
	locker.name = "SternLocker"
	_box(g, Vector3(0.0, 1.2, -4.46), Vector3(1.84, 0.05, 0.48), _DARK)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.88, 1.09, -4.46), Vector3(0.06, 0.08, 0.08), _BRASS)
	_torus(g, Vector3(-0.9, 1.0, -4.16), 0.1, 0.22, _ROPE)
	_torus(g, Vector3(-0.94, 1.06, -4.14), 0.09, 0.19, _ROPE)


## The hold tent dress: ridge cap, corner poles and tie-down lines.
static func _tent_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "TentDetail"
	vessel.add_child(g)
	_box(g, Vector3(0, 2.62, -1.6), Vector3(0.08, 0.08, 3.7), _MAST)
	_prism(g, Vector3(0, 2.62, -1.6), Vector3(2.62, 0.62, 3.44), _CANVAS)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(g, Vector3(sx * 1.33, 1.83, -1.6 + sz * 1.72), Vector3(0.07, 1.55, 0.07), _MAST)
	_strut(g, Vector3(0, 2.86, 0.12), Vector3(0, 0.97, 0.78), 0.03, _ROPE)
	_strut(g, Vector3(0, 2.86, -3.32), Vector3(0, 0.97, -4.02), 0.03, _ROPE)
	# Lashing rope band around the tent walls at waist height.
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 1.31, 1.55, -1.6), Vector3(0.03, 0.06, 3.44), _ROPE)
		_box(g, Vector3(0, 1.55, -1.6 + sx * 1.72), Vector3(2.62, 0.06, 0.03), _ROPE)
	# Round-10 tent dress: ridge roll, a lashed bedroll, brass grommets and two
	# sewn canvas patches on the side walls.
	_box(g, Vector3(0.0, 2.92, -1.6), Vector3(0.2, 0.12, 3.5), _CANVAS_SHADE)
	var roll := _cyl(g, Vector3(0.0, 3.02, -1.1), 0.13, 0.95, _TARP, Vector3(0.0, 0.0, PI * 0.5))
	roll.name = "Bedroll"
	for bx in [-0.28, 0.28]:
		_cyl(g, Vector3(bx, 3.02, -1.1), 0.145, 0.05, _ROPE, Vector3(0.0, 0.0, PI * 0.5))
	for sx in [-1.0, 1.0]:
		for gz in [-2.9, -1.6, -0.3]:
			_torus(g, Vector3(sx * 1.34, 1.58, gz), 0.045, 0.085, _BRASS, Vector3(0.0, 0.0, PI * 0.5))
		_box(g, Vector3(sx * 1.32, 2.0, -1.6), Vector3(0.03, 0.5, 0.72), _CANVAS_SHADE)


## Mast fittings, stays, shrouds and sheets. The yard ends are computed
## from the authored yard transform (35 deg cant, 7.2 m spar).
static func _rig_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "RigDetail"
	vessel.add_child(g)
	for y in [1.7, 3.1, 4.6, 6.2]:
		_cyl(g, Vector3(0, y, 0.4), 0.115, 0.14, _IRON)
	_cyl(g, Vector3(0, 6.25, 0.4), 0.26, 0.1, _MAST)
	_cyl(g, Vector3(0, 7.08, 0.4), 0.1, 0.16, _IRON)
	# Stays: masthead to stem head and to the transom cap.
	_strut(g, Vector3(0, 6.72, 0.4), Vector3(0, 1.62, 6.1), 0.045, _ROPE)
	_strut(g, Vector3(0, 6.72, 0.4), Vector3(0, 1.5, -4.86), 0.04, _ROPE)
	# Shrouds: two per side, down to the rope rail.
	for sx in [-1.0, 1.0]:
		_strut(g, Vector3(0, 5.9, 0.4), Vector3(sx * 1.44, 0.8, 0.55), 0.035, _ROPE)
		_strut(g, Vector3(0, 5.9, 0.4), Vector3(sx * 1.44, 0.8, -1.7), 0.035, _ROPE)
	# Halyard and sheets off the canted yard.
	_strut(g, Vector3(0, 6.86, 0.4), Vector3(-1.15, 7.15, 0.4), 0.035, _ROPE)
	_strut(g, Vector3(2.98, 1.36, 0.4), Vector3(1.35, 0.97, -3.55), 0.035, _ROPE)
	_strut(g, Vector3(2.98, 1.36, 0.4), Vector3(1.35, 0.97, 3.5), 0.035, _ROPE)
	# Masthead pennant: three tapering streamers trailing aft from the truck.
	_box(g, Vector3(0, 7.12, 0.15), Vector3(0.035, 0.3, 0.5), _PENNANT)
	_box(g, Vector3(0, 7.08, -0.32), Vector3(0.035, 0.22, 0.44), _PENNANT)
	_box(g, Vector3(0, 7.03, -0.7), Vector3(0.035, 0.14, 0.32), _PENNANT)
	# Round-10 rig dress: crosstrees, yard bands, ratlines, braces, a topping
	# lift, mast partners and a pin rail at the mast foot.
	_box(g, Vector3(0.0, 5.86, 0.4), Vector3(1.5, 0.08, 0.16), _MAST)
	_box(g, Vector3(0.0, 5.92, 0.4), Vector3(0.2, 0.08, 1.3), _MAST)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.72, 5.82, 0.4), Vector3(0.07, 0.2, 0.07), _IRON)
		_box(g, Vector3(sx * 0.26, 1.06, 0.4), Vector3(0.16, 0.14, 0.34), _DARK)
	_box(g, Vector3(0.0, 1.06, -0.08), Vector3(0.72, 0.1, 0.12), _MAST)
	for px in [-0.24, -0.08, 0.08, 0.24]:
		_cyl(g, Vector3(px, 1.1, -0.08), 0.025, 0.22, _MAST)
	var yard: Node3D = vessel.get_node_or_null("LateenYard")
	if yard != null:
		for yy in [-3.2, 0.2, 3.3]:
			_torus(yard, Vector3(0.0, yy, 0.0), 0.085, 0.12, _IRON)
		var high_end: Vector3 = yard.transform * Vector3(0.0, 3.3, 0.0)
		var low_end: Vector3 = yard.transform * Vector3(0.0, -3.3, 0.0)
		_strut(g, high_end, Vector3(0.0, 7.0, 0.4), 0.03, _ROPE)
		_strut(g, high_end, Vector3(-1.34, 0.94, -4.3), 0.028, _ROPE)
		_strut(g, low_end, Vector3(1.34, 0.94, -4.3), 0.028, _ROPE)
		_strut(g, low_end, Vector3(1.34, 0.98, 3.6), 0.028, _ROPE)
	var mast_pt := Vector3(0.0, 5.9, 0.4)
	for sx in [-1.0, 1.0]:
		var aft_de := Vector3(sx * 1.44, 0.8, 0.55)
		var fwd_de := Vector3(sx * 1.44, 0.8, -1.7)
		for s in [0.18, 0.36, 0.54, 0.72]:
			_strut(g, mast_pt.lerp(aft_de, float(s)), mast_pt.lerp(fwd_de, float(s)), 0.022, _ROPE)


## The lantern's davit and cage so the stern light reads as a lamp
## hung on a bracket instead of a glowing ball in the air.
static func _stern_lantern_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "LanternDetail"
	vessel.add_child(g)
	_box(g, Vector3(0, 1.55, -4.9), Vector3(0.12, 0.8, 0.12), _MAST)
	_box(g, Vector3(0, 1.95, -5.25), Vector3(0.1, 0.1, 0.8), _MAST)
	_box(g, Vector3(0, 1.93, -5.4), Vector3(0.34, 0.06, 0.34), _IRON)
	_box(g, Vector3(0, 1.49, -5.4), Vector3(0.28, 0.05, 0.28), _IRON)
	for sx in [-1.0, 1.0]:
		_box(g, Vector3(sx * 0.15, 1.71, -5.4), Vector3(0.03, 0.4, 0.03), _IRON)
		_box(g, Vector3(0, 1.71, -5.4 + sx * 0.15), Vector3(0.03, 0.4, 0.03), _IRON)
	# Round-10 lantern dress: amber panes (dark glass to the sun), a brass
	# cap and a three-link hanging chain from the davit arm.
	var pane_i: int = 0
	for sx in [-1.0, 1.0]:
		var px := _box(g, Vector3(sx * 0.155, 1.71, -5.4), Vector3(0.02, 0.38, 0.31), _GLASS)
		px.name = "LanternGlass%d" % pane_i
		pane_i += 1
		var pz := _box(g, Vector3(0.0, 1.71, -5.4 + sx * 0.155), Vector3(0.31, 0.38, 0.02), _GLASS)
		pz.name = "LanternGlass%d" % pane_i
		pane_i += 1
	var cap := _cone(g, Vector3(0.0, 2.02, -5.4), 0.04, 0.3, 0.18, _BRASS)
	cap.name = "LanternCap"
	for ch in range(3):
		_torus(g, Vector3(0.0, 1.95 + float(ch) * 0.045, -5.32 + float(ch) * 0.03), 0.035, 0.06, _IRON, Vector3(PI * 0.5, 0.0, 0.0))


## ROUND-10 SAIL DRESS: reef bands across the lateen canvas, a bolt rope
## along the leech, a clew outhaul and three more mended patches. Lives
## under the canted yard so the cloth follows the spar's own frame. No
## leaf is named: DressMerge folds them per material under SailDetail
## (reef bands 3 -> one _CANVAS_SHADE draw, patches 3 -> one _PATCH draw,
## rope stays one _ROPE draw).
static func _sail_detail(yard: Node3D) -> void:
	if yard == null:
		return
	var g := Node3D.new()
	g.name = "SailDetail"
	yard.add_child(g)
	for k in range(3):
		var tt: float = 0.30 + 0.25 * float(k)
		var tw: float = 0.5 + 4.2 * pow(tt, 0.85)
		var ty: float = -4.7 + 6.3 * tt
		var bx: float = 0.16 * sin(PI * tt) + 0.045
		_box(g, Vector3(bx, ty, -tw * 0.5), Vector3(0.03, 0.05, tw * 0.94), _CANVAS_SHADE)
		for rz in [0.25, 0.75]:
			_cyl(g, Vector3(bx + 0.02, ty, -tw * rz), 0.022, 0.14, _ROPE, Vector3(PI * 0.5, 0.0, 0.0))
	_strut(g, Vector3(0.0, -4.72, -0.5), Vector3(0.0, 1.62, -4.72), 0.035, _ROPE)
	_strut(g, Vector3(0.04, -4.7, -0.52), Vector3(0.0, -4.92, 0.12), 0.03, _ROPE)
	_box(g, Vector3(0.18, -0.79, -2.1), Vector3(0.03, 0.5, 0.6), _PATCH)
	_box(g, Vector3(0.13, 0.34, -2.5), Vector3(0.03, 0.4, 0.46), _PATCH)
	_box(g, Vector3(0.18, -2.31, -1.35), Vector3(0.03, 0.38, 0.42), _PATCH)


## ROUND-10 BOW DRESS: bowsprit with gammoning and stays, a furled jib
## lashed along it, a figurehead scroll, the anchor on a cathead with a
## hawse ring and a low bow rail of posts and rope. All decorative.
static func _bow_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "BowDetail"
	vessel.add_child(g)
	var spar := _strut(g, Vector3(0.0, 0.92, 5.55), Vector3(0.0, 1.52, 8.6), 0.13, _MAST)
	spar.name = "Bowsprit"
	_box(g, Vector3(0.0, 1.04, 6.02), Vector3(0.3, 0.3, 0.36), _DARK)
	_box(g, Vector3(0.0, 1.2, 6.28), Vector3(0.36, 0.08, 0.12), _IRON)
	_strut(g, Vector3(0.0, 1.5, 8.52), Vector3(0.0, 0.48, 6.12), 0.035, _ROPE)
	_strut(g, Vector3(0.0, 1.52, 8.48), Vector3(0.0, 6.62, 0.4), 0.04, _ROPE)
	_cyl(g, Vector3(0.0, 1.54, 8.55), 0.17, 0.16, _BRASS, Vector3(PI * 0.5, 0.0, 0.0))
	var jib := _box(g, Vector3(0.0, 1.6, 7.72), Vector3(0.18, 0.16, 1.3), _CANVAS)
	jib.name = "FurledJib"
	for gz in [7.25, 7.6, 7.95, 8.25]:
		_box(g, Vector3(0.0, 1.6, gz), Vector3(0.22, 0.2, 0.05), _ROPE)
	var fh := _prism(g, Vector3(0.0, 0.62, 6.36), Vector3(0.34, 0.5, 0.4), _TRIM)
	fh.name = "Figurehead"
	_box(g, Vector3(0.0, 0.85, 6.5), Vector3(0.2, 0.14, 0.2), _BRASS)
	var ank := Node3D.new()
	ank.name = "Anchor"
	ank.position = Vector3(1.62, 0.0, 5.3)
	g.add_child(ank)
	_box(ank, Vector3(0.0, 0.34, 0.0), Vector3(0.09, 1.2, 0.11), _IRON)
	_box(ank, Vector3(0.0, 0.8, 0.0), Vector3(0.66, 0.08, 0.13), _DARK)
	_torus(ank, Vector3(0.0, 0.98, 0.0), 0.06, 0.11, _IRON, Vector3(PI * 0.5, 0.0, 0.0))
	for sx in [-1.0, 1.0]:
		var arm := _box(ank, Vector3(sx * 0.19, -0.26, 0.0), Vector3(0.44, 0.1, 0.15), _IRON)
		arm.rotation.z = sx * 0.55
		var fluke := _prism(ank, Vector3(sx * 0.36, -0.12, 0.0), Vector3(0.24, 0.26, 0.2), _IRON)
		fluke.rotation.z = sx * PI
	_box(g, Vector3(1.56, 0.78, 5.46), Vector3(0.44, 0.14, 0.16), _MAST)
	_box(g, Vector3(1.6, 0.5, 5.9), Vector3(0.06, 0.28, 0.28), _DARK)
	_torus(g, Vector3(1.64, 0.5, 5.9), 0.08, 0.14, _BRASS, Vector3(0.0, 0.0, PI * 0.5))
	for sx in [-1.0, 1.0]:
		var prev := Vector3(sx * 1.44, 1.16, 3.9)
		for bp in [Vector3(sx * 1.34, 0.98, 4.6), Vector3(sx * 1.12, 0.98, 5.25), Vector3(sx * 0.78, 0.98, 5.78)]:
			_box(g, bp, Vector3(0.08, 0.46, 0.08), _MAST)
			var cur: Vector3 = bp + Vector3(0.0, 0.2, 0.0)
			_strut(g, prev, cur, 0.03, _ROPE)
			prev = cur


## ROUND-10 HELM DRESS: a brass ship's wheel on a timber pedestal, a
## compass binnacle with a glass face, and radial handles on the rim.
static func _helm_detail(vessel: Node3D) -> void:
	var g := Node3D.new()
	g.name = "HelmDetail"
	vessel.add_child(g)
	_box(g, Vector3(0.0, 1.08, -3.62), Vector3(0.36, 0.48, 0.3), _MAST)
	_box(g, Vector3(0.0, 1.34, -3.62), Vector3(0.44, 0.08, 0.36), _DARK)
	var wheel := _torus(g, Vector3(0.0, 1.72, -3.7), 0.3, 0.37, _BRASS, Vector3(PI * 0.5, 0.0, 0.0))
	wheel.name = "HelmWheel"
	for k in range(4):
		var spoke := _box(g, Vector3(0.0, 1.72, -3.7), Vector3(0.05, 0.66, 0.05), _MAST)
		spoke.rotation.z = PI * 0.25 * float(k)
	_box(g, Vector3(0.0, 1.72, -3.72), Vector3(0.13, 0.13, 0.16), _BRASS)
	for k in range(8):
		var ang: float = TAU * float(k) / 8.0
		_cyl(g, Vector3(cos(ang) * 0.4, 1.72 + sin(ang) * 0.4, -3.7), 0.035, 0.12, _MAST, Vector3(0.0, 0.0, ang - PI * 0.5))
	_box(g, Vector3(0.0, 1.13, -3.38), Vector3(0.36, 0.4, 0.26), _MAST)
	_box(g, Vector3(0.0, 1.36, -3.38), Vector3(0.3, 0.06, 0.26), _BRASS)
	_box(g, Vector3(0.0, 1.41, -3.38), Vector3(0.22, 0.03, 0.18), _GLASS)


## ROUND-10 VARIANT DRESS: the merchant runner gets a striped cargo awning,
## extra crates, a rope garland with brass tags; the Strait barque gets a
## crimson stern hood, lashed boat hooks and a crimson masthead jack.
static func _variant_detail(vessel: Node3D, vessel_name: String) -> void:
	var runner: bool = vessel_name == "PansRunner"
	var g := Node3D.new()
	g.name = "RunnerDetail" if runner else "BarqueDetail"
	vessel.add_child(g)
	if runner:
		var cov := _prism(g, Vector3(0.0, 1.62, 3.32), Vector3(2.0, 0.5, 1.5), _CANVAS)
		cov.name = "RunnerAwning"
		for az in [2.72, 3.32, 3.92]:
			_box(g, Vector3(0.0, 1.41, az), Vector3(2.02, 0.07, 0.12), _PENNANT)
		for sx in [-1.0, 1.0]:
			_cyl(g, Vector3(sx * 0.98, 1.28, 3.9), 0.04, 1.1, _MAST)
		_box(g, Vector3(0.82, 1.74, 2.95), Vector3(0.46, 0.4, 0.46), _MAST)
		_box(g, Vector3(0.82, 1.94, 2.95), Vector3(0.5, 0.05, 0.5), _IRON)
		_box(g, Vector3(-0.62, 1.12, 3.72), Vector3(0.42, 0.34, 0.36), _TARP)
		_box(g, Vector3(-0.62, 1.3, 3.72), Vector3(0.46, 0.05, 0.4), _DARK)
		_strut(g, Vector3(-1.42, 1.15, 3.6), Vector3(-1.42, 1.15, -3.2), 0.03, _ROPE)
		for z in [2.4, 0.8, -0.8, -2.4]:
			_box(g, Vector3(-1.42, 1.04, z), Vector3(0.07, 0.2, 0.07), _BRASS)
		_torus(g, Vector3(0.62, 1.02, 4.24), 0.12, 0.24, _ROPE)
	else:
		var hood := _box(g, Vector3(0.0, 1.62, -4.42), Vector3(2.3, 0.34, 0.72), _DARK)
		hood.name = "BarqueHood"
		_prism(g, Vector3(0.0, 1.93, -4.42), Vector3(2.5, 0.5, 0.8), _CRIMSON)
		_box(g, Vector3(0.0, 2.19, -4.42), Vector3(0.14, 0.1, 0.86), _BRASS)
		for sx in [-1.0, 1.0]:
			_box(g, Vector3(sx * 1.18, 1.7, -4.42), Vector3(0.08, 0.56, 0.78), _MAST)
			_box(g, Vector3(sx * 1.02, 1.03, -4.3), Vector3(0.3, 0.16, 0.3), _DARK)
		for hk in [Vector3(-1.46, 1.3, -0.6), Vector3(-1.46, 1.3, 0.9)]:
			_cyl(g, hk, 0.03, 2.4, _MAST, Vector3(PI * 0.5, 0.0, 0.0))
			_box(g, hk + Vector3(0.0, 0.12, 0.95), Vector3(0.06, 0.28, 0.08), _IRON)
			_box(g, hk + Vector3(0.0, -0.02, 1.05), Vector3(0.06, 0.08, 0.26), _IRON)
			_box(g, hk, Vector3(0.08, 0.1, 0.1), _ROPE)
		_box(g, Vector3(0.0, 6.95, 0.4), Vector3(0.035, 0.42, 0.72), _CRIMSON)
		_box(g, Vector3(0.0, 6.95, 0.78), Vector3(0.04, 0.12, 0.12), _BRASS)
		_torus(g, Vector3(0.0, 1.06, -4.3), 0.14, 0.28, _ROPE)
