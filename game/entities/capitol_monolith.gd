## CapitolMonolith -- the authored capitol installation (the ledger's
## parked build: "the Capitol city monolith on the coast with the road
## connecting them"). The CONNECTING road already exists in the path
## law -- the cartway walks village harbor -> capitol plaza across the
## homeland, and the auto-walk arrival law reads the capitol anchor
## ring. This builder stands the MONOLITH the ring points at:
##
##   - placement rides `TerrainGen.capitol_plaza_dir()` (the far-coast
##     bearing at the harbor's own range), lifted by the SAME frame
##     every authored install rides (planet_radius + tile lift +
##     walk_surface_h);
##   - the megalith is plain authored boxes/prisms (stone + bronze)
##     with the one-law PropCollider belt (solid + climbable);
##   - the plaza bench ring reads the site's own radial gravity (the
##     up vector points INTO the planet), so benches sit like chairs.
##
## RefCounted builder (static build()), no autoload, no class_name.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const CapitolQuarterData = preload("res://core/schemas/capitol_quarter_data.gd")


static func build(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable) -> Node3D:
	var capitol := Node3D.new()
	capitol.name = "CapitolMonolith"
	parent.add_child(capitol)

	var dir: Vector3 = TerrainGen.capitol_plaza_dir()
	var lift: float = surface_lift + float(walk_surface_h.call(dir))
	capitol.position = dir * (planet_radius + lift)
	# The celestial frame: up = radial (into the sky at the capitol);
	# the tangent frame stays north-west styled so the monolith faces
	# the harbor road's approach arc.
	capitol.basis = capitol_basis(dir)

	## THE PLINTH: a broad stone step, the plaza's grazing bench.
	_box(capitol, Vector3(0, 0.35, 0), Vector3(7.0, 0.7, 7.0), _STONE)
	## THE SHAFT: the monolith itself -- a tall seamed block rising
	## 14 m off the plaza, its faces reading the carved band rows.
	_box(capitol, Vector3(0, 6.8, 0), Vector3(2.6, 12.6, 2.6), _MONO)
	for row in range(3):
		_box(capitol, Vector3(0, 2.4 + 3.4 * float(row), 0), \
			Vector3(2.7, 0.22, 2.7), _BRONZE)
	## THE CAPSTONE: a low prism crowning the shaft.
	_prism(capitol, Vector3(0, 13.9, 0), Vector3(3.4, 1.5, 3.4), _STONE)
	## THE PENNANT POLES: two flanking masts (the cart approach arcs
	## between them), each a slim pole with a small banner.
	for side in [-1.0, 1.0]:
		_pole(capitol, Vector3(side * 4.6, 2.0, 2.2))
		_box(capitol, Vector3(side * 4.6, 3.2, 2.2), Vector3(0.9, 0.7, 0.05), _BRONZE)
	## THE BENCH RING: four plaza stools facing the monolith (the
	## concord audience) -- small blocks at the plinth's edge.
	for k in range(4):
		var ang: float = TAU * float(k) / 4.0 + PI / 4.0
		_box(capitol, Vector3(cos(ang) * 4.4, 0.6, sin(ang) * 4.4),
			Vector3(0.9, 0.55, 0.9), _STONE)

	## THE CITY QUARTERS (the authored frame): four houses ringing the plaza.
	## Their bearings and metres come from `data/balance/capitol_quarters.tres`
	## (one row per house, authored in metres from the capitol plaza); each
	## rides its own dir, lifted by the SAME walk-law frame, and seats in this
	## root's LOCAL space. A row the record cannot stand is REFUSED BY NAME on
	## this node's meta, never placed from a remembered tangent offset.
	var cap_dir: Vector3 = TerrainGen.capitol_plaza_dir()
	var spawn_dir: Vector3 = TerrainGen.SPAWN_CENTER
	var south_axis: Vector3 = cap_dir.cross(spawn_dir).normalized()
	var q_built: Array = []
	var q_refused: Array = []
	var q_placed: Array = []
	var q_rows: Array = quarter_rows()
	if q_rows.is_empty():
		q_refused.append("capitol quarters record missing or malformed")
	for row in q_rows:
		if not (row is Dictionary):
			q_refused.append("a capitol quarter row is not a row")
			continue
		var qname := str(row.get("prop_name", ""))
		var refusal := quarter_seat_refusal(row, planet_radius, cap_dir)
		if refusal == "":
			refusal = quarter_overlap_refusal(row, q_placed, planet_radius, cap_dir)
		var bdir: Vector3 = quarter_dir(row, planet_radius, cap_dir)
		var bwalk: float = float(walk_surface_h.call(bdir))
		var blift: float = surface_lift + bwalk
		if refusal == "" and blift < 0.0:
			refusal = "'%s' seats below the base shell (walk height %.2f m at %.1f m from the plaza)" % [
				qname, bwalk, float(row.get("distance_m", 0.0))]
		if refusal != "":
			q_refused.append(refusal)
			continue
		var local: Vector3 = quarter_local_origin(row, planet_radius, cap_dir,
			blift, lift)
		_quarter(capitol, local, bdir, qname, planet_radius)
		q_placed.append(row)
		q_built.append(qname)
	capitol.set_meta("capitol_quarters", {"built": q_built, "refused": q_refused})
	## THE CAPITOL PIER (the ferry system's city end): a timber pier
	## extending from the city's seaward rim over the cove water --
	## the dock where the urban ferry calls. Rotating cap_dir around
	## the south axis by +steps lands the planks OUT toward the bay
	## (away from spawn); each plank rides its own dir's walk lift +
	## a deck raise, so the boards run level over the water band.
	var sea_axis_k: Vector3 = south_axis
	var pier_tip: Vector3 = cap_dir
	for step in range(6):
		var step_ang: float = CAPITOL_FLAT_OUT_STEP * float(step + 1)
		var pdir: Vector3 = cap_dir.rotated(sea_axis_k, step_ang).normalized()
		pier_tip = pdir
		var plift: float = surface_lift + float(walk_surface_h.call(pdir))
		var plank_world: Vector3 = pdir * (planet_radius + plift + 0.95)
		_pier_plank(capitol, capitol_local_from_world(plank_world, planet_radius,
			cap_dir, lift), pdir, step)
	var head_world: Vector3 = pier_tip * (planet_radius + surface_lift \
		+ float(walk_surface_h.call(pier_tip)) + 0.85)
	_pier_head(capitol, capitol_local_from_world(head_world, planet_radius,
		cap_dir, lift), pier_tip)

	PropCollider.attach(capitol)
	return capitol


## The authored quarter rows (a copy) -- the record DataService installed, or
## an empty array when none did (the builder then refuses every house by name).
static func quarter_rows() -> Array:
	var record = CapitolQuarterData.current()
	if record == null:
		return []
	return record.rows.duplicate(true)


## The seat dir for an authored quarter row: the capitol plaza's tangent frame,
## the authored bearing, the authored metres divided by the planet radius. This
## is the ONE arithmetic the builder and `test_capitol_reach` both read.
static func quarter_dir(row: Dictionary, planet_radius: float,
		cap_dir: Vector3 = Vector3.ZERO) -> Vector3:
	var cap: Vector3 = cap_dir
	if cap.length_squared() < 0.000001:
		cap = TerrainGen.capitol_plaza_dir()
	cap = cap.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(cap).normalized()
	var north: Vector3 = cap.cross(east).normalized()
	var reach: float = float(row.get("distance_m", 0.0)) / maxf(planet_radius, 1.0)
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var tangent: Vector3 = (east * cos(rad) + north * sin(rad)).normalized()
	# THE EXACT STEP: the authored metre is an ARC, so the tangent rides
	# sin(metres / radius). Adding a normalized tangent offset instead
	# compressed the arc at a bench radius (a 60 m row measured ~52.6 m on a
	# 100 m globe) while reading exact at 20 km, where the angle is tiny.
	return (cap * cos(reach) + tangent * sin(reach)).normalized()


## "" when the row may stand, otherwise the sentence naming why it cannot: a
## missing name, a footprint that is not a positive half-extent, or a distance
## outside the authored budget.
static func quarter_seat_refusal(row: Dictionary, planet_radius: float,
		cap_dir: Vector3 = Vector3.ZERO) -> String:
	var qname := str(row.get("prop_name", ""))
	if qname == "":
		return "a capitol quarter row has no prop_name"
	var d: float = float(row.get("distance_m", 0.0))
	var fp: float = float(row.get("footprint_m", 0.0))
	if not is_finite(d) or d <= 0.0:
		return "'%s' authors distance_m %.2f m from the plaza" % [qname, d]
	if not is_finite(fp) or fp <= 0.0:
		return "'%s' authors footprint_m %.2f m, expected a positive half-extent" % [qname, fp]
	if d < CapitolQuarterData.MIN_QUARTER_M:
		return "'%s' stands %.1f m from the capitol plaza (< %.0f m, inside the NPC ring)" % [
			qname, d, CapitolQuarterData.MIN_QUARTER_M]
	if d > CapitolQuarterData.MAX_QUARTER_M:
		return "'%s' stands %.1f m from the capitol plaza (> %.0f m)" % [
			qname, d, CapitolQuarterData.MAX_QUARTER_M]
	if planet_radius > 0.0 and d / planet_radius > 0.9:
		return "'%s' asks a %.0f m globe for a %.0f m ring (past the layout budget)" % [
			qname, planet_radius, d]
	return ""


## "" when `row` clears every already-placed house, otherwise the sentence
## naming the pair and the shortfall. The earlier row in authored order keeps
## its ground; a later overlap is refused.
static func quarter_overlap_refusal(row: Dictionary, placed: Array,
		planet_radius: float, cap_dir: Vector3 = Vector3.ZERO) -> String:
	var seat: Vector3 = quarter_dir(row, planet_radius, cap_dir)
	var own: float = float(row.get("footprint_m", 0.0))
	for other in placed:
		if not (other is Dictionary):
			continue
		var other_seat: Vector3 = quarter_dir(other, planet_radius, cap_dir)
		var gap := -1.0
		if seat.length_squared() > 0.000001 and other_seat.length_squared() > 0.000001:
			gap = seat.angle_to(other_seat) * planet_radius
		var need: float = own + float(other.get("footprint_m", 0.0))
		if gap < need:
			return "'%s' footprint (%.1f m) overlaps '%s' (%.1f m): centres %.1f m apart, need %.1f m" % [
				str(row.get("prop_name", "")), own, str(other.get("prop_name", "")),
				float(other.get("footprint_m", 0.0)), gap, need]
	return ""


## The LOCAL origin a house node is seated at under the capitol root. The root
## stands at `cap_dir * (planet_radius + plaza_lift)` with the radial basis, and
## `seat_lift` is the house's own walk lift; this returns the offset in the
## root's own space, so a house seats at the capitol's radius instead of one
## radius further out (the pre-round build wrote the world anchor into a
## child's local position, which doubled the distance).
static func quarter_local_origin(row: Dictionary, planet_radius: float,
		cap_dir: Vector3, seat_lift: float, plaza_lift: float) -> Vector3:
	var cap: Vector3 = cap_dir.normalized()
	var basis: Basis = capitol_basis(cap)
	var seat: Vector3 = quarter_dir(row, planet_radius, cap) * (planet_radius + seat_lift)
	var root: Vector3 = cap * (planet_radius + plaza_lift)
	return basis.inverse() * (seat - root)


## The LOCAL position of a WORLD anchor under the capitol root: the root stands
## at `cap_dir * (planet_radius + plaza_lift)`, so an anchor built at the plaza
## radius converts to an offset INSIDE the root, and a node seated with it
## stands where the anchor is -- never one whole radius further out (the pier's
## bug: a world anchor written into a child position doubled its radius).
static func capitol_local_from_world(world_anchor: Vector3, planet_radius: float,
		cap_dir: Vector3, plaza_lift: float) -> Vector3:
	var cap: Vector3 = cap_dir.normalized()
	var root: Vector3 = cap * (planet_radius + plaza_lift)
	return capitol_basis(cap).inverse() * (world_anchor - root)


## The capitol root's radial basis: Y is the plaza's up (the radial), X the
## tangent east and Z the north-west styled forward the city faces.
static func capitol_basis(dir: Vector3) -> Basis:
	var up: Vector3 = dir.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up).normalized()
	var zref: Vector3 = east.cross(up).normalized()
	return Basis(east, up, zref)


static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _prism(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _pole(parent: Node3D, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.07
	mesh.bottom_radius = 0.09
	mesh.height = 4.2
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.position = pos
	parent.add_child(mi)


## Deferred in-tree attach: PropCollider only reads transforms
## inside the tree, so the city quarters carry their body the frame
## after the deferred add lands (the same warning the probe caught).
static func _attach_collider(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	PropCollider.attach(node)


## One capitol quarter: a plain authored building at a LOCAL origin under the
## capitol root (computed by `quarter_local_origin` from its own dir + walk
## lift). Stone walls, timber roof, a door -- same placeholder dialect the
## starter village carries.
static func _quarter(capitol: Node3D, anchor: Vector3, dir: Vector3,
		qname: String, _planet_radius: float) -> void:
	var b := Node3D.new()
	b.name = qname
	b.position = anchor
	# Radial frame: up = the dir, tangent stays the authored axes.
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var z_axis: Vector3 = east.cross(up).normalized()
	b.basis = Basis(east, up, z_axis)
	_box(b, Vector3(0, 1.7, 0), Vector3(5.2, 3.4, 4.6), _STONE)
	_prism(b, Vector3(0, 4.3, 0), Vector3(6.2, 2.0, 5.6), _BRONZE)
	_box(b, Vector3(0, 1.1, 2.4), Vector3(1.3, 2.2, 0.3), _TIMBER)
	# THE IN-TREE COLLIDER LAW: PropCollider.attach reads
	# get_global_transform (an in-tree read); attach the body AFTER
	# the whole structure is inside the tree (deferred aliases into
	# the boot frame), not while the capitol root is still detached --
	# the out-of-tree read spams the engine warning every boot.
	capitol.add_child.call_deferred(b)
	_attach_collider.call_deferred(b)


## One pier plank: a timber board over the bay at its own dir. `anchor` is the
## plank's LOCAL seat under the capitol root (the caller converts the world
## anchor ONCE with `capitol_local_from_world`) -- a world anchor here would be
## added to a root already standing at the capitol, doubling the radius.
static func _pier_plank(capitol: Node3D, anchor: Vector3, dir: Vector3,
		index: int) -> void:
	var plank := MeshInstance3D.new()
	plank.name = "CapitolPierPlank%d" % index
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2.2, 0.18, 3.6)
	plank.mesh = mesh
	plank.material_override = _TIMBER
	plank.position = anchor
	# Radial-up frame so the board lies flat on the bay; the basis is LOCAL to
	# the capitol root, so the board's world up is still the radial it was
	# authored against (a world basis here would be applied on top of the root).
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var z_axis: Vector3 = east.cross(up).normalized()
	var local_basis: Basis = capitol.basis.inverse() * Basis(east, up, z_axis)
	plank.basis = local_basis
	capitol.add_child(plank)
	# Bracing: two legs tick down into the water band (local offsets).
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		var leg_mesh := BoxMesh.new()
		leg_mesh.size = Vector3(0.18, 2.4, 0.18)
		leg.mesh = leg_mesh
		leg.material_override = _TIMBER
		# Legs hang DOWN-radial from the deck.
		leg.position = plank.position + local_basis * Vector3(side, -1.45, 0)
		leg.basis = local_basis
		capitol.add_child(leg)


## The pier head: the dock's landing pad (the ferry berth). `anchor` is its
## LOCAL seat under the capitol root, converted once by the caller.
static func _pier_head(capitol: Node3D, anchor: Vector3, dir: Vector3) -> void:
	var head := Node3D.new()
	head.name = "CapitolPierHead"
	head.position = anchor
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var z_axis: Vector3 = east.cross(up).normalized()
	head.basis = capitol.basis.inverse() * Basis(east, up, z_axis)
	_box(head, Vector3(0, 0.15, 0), Vector3(3.4, 0.25, 4.2), _TIMBER)
	# Mooring posts.
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.08
		post_mesh.bottom_radius = 0.10
		post_mesh.height = 1.6
		post.mesh = post_mesh
		post.material_override = _TIMBER
		post.position = Vector3(side * 1.4, 1.05, 1.6)
		head.add_child(post)
	# THE IN-TREE COLLIDER LAW (the quarters' same law): attach after
	# the deferred add lands, never while the capitol root is detached.
	capitol.add_child.call_deferred(head)
	_attach_collider.call_deferred(head)


## The capitol palette: deep mountain stone, a dark seam-cut monolith
## face, bronze banding (the Concord's marker metal -- the same tint
## family the signs read). Plain colors; the terrain laws own the
## view budget.
## The city beat constants: the pier steps ~120 m each seaward.
const CAPITOL_FLAT_OUT_STEP: float = 0.006
static var _STONE: StandardMaterial3D = _make_mat(Color(0.58, 0.56, 0.52))
static var _MONO: StandardMaterial3D = _make_mat(Color(0.34, 0.35, 0.38))
static var _BRONZE: StandardMaterial3D = _make_mat(Color(0.60, 0.42, 0.22))
static var _TIMBER: StandardMaterial3D = _make_mat(Color(0.40, 0.27, 0.16))


static func _make_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m
