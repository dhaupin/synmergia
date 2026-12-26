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
const DressMerge = preload("res://core/world/dress_merge.gd")
const CapitolQuarterData = preload("res://core/schemas/capitol_quarter_data.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")

# Seamless grain tiles (scripts/gen_village_textures.py); read-only here.
const TEX_DIR: String = "res://data/textures/village/"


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
	var plinth := _box(capitol, Vector3(0, 0.35, 0), Vector3(7.0, 0.7, 7.0), _STONE)
	## THE SHAFT: the monolith itself -- a tall seamed block rising
	## 14 m off the plaza, its faces reading the carved band rows.
	var shaft := _box(capitol, Vector3(0, 6.8, 0), Vector3(2.6, 12.6, 2.6), _MONO)
	for row in range(3):
		_box(capitol, Vector3(0, 2.4 + 3.4 * float(row), 0), \
			Vector3(2.7, 0.22, 2.7), _BRONZE)
	## THE CAPSTONE: a low prism crowning the shaft.
	var capstone := _prism(capitol, Vector3(0, 13.9, 0), Vector3(3.4, 1.5, 3.4), _STONE)
	_monolith_detail(plinth, shaft, capstone)
	## THE PENNANT POLES: two flanking masts (the cart approach arcs
	## between them), each a slim pole with a small banner.
	for side in [-1.0, 1.0]:
		var pole := _pole(capitol, Vector3(side * 4.6, 2.0, 2.2))
		_sphere(pole, Vector3(0, 2.18, 0), 0.14, _BRONZE)
		_cyl(pole, Vector3(0, 1.72, 0), 0.11, 0.08, _BRONZE)
		var banner := _box(capitol, Vector3(side * 4.6, 3.2, 2.2), Vector3(0.9, 0.7, 0.05), _BRONZE)
		_box(banner, Vector3(0, -0.28, 0), Vector3(0.94, 0.09, 0.07), _DARK)
		_box(banner, Vector3(0, 0.28, 0), Vector3(0.94, 0.06, 0.07), _BRONZE)
		for bz in [-1.0, 1.0]:
			_rot_cyl(banner, Vector3(0, 0.02, bz * 0.04), 0.15, 0.03, _STONE, Vector3(PI / 2.0, 0, 0))
		# Round 10: gilt collars, finial spike and a banner tassel.
		_torus(pole, Vector3(0, 1.55, 0), 0.09, 0.17, _GOLD)
		_torus(pole, Vector3(0, 1.04, 0), 0.09, 0.17, _GOLD)
		_cyl(pole, Vector3(0, 2.42, 0), 0.02, 0.44, _GOLD)
		_sphere(pole, Vector3(0, 2.68, 0), 0.06, _GOLD)
		_box(banner, Vector3(0, -0.44, 0), Vector3(0.05, 0.24, 0.05), _GOLD)
		_sphere(banner, Vector3(0, -0.62, 0), 0.07, _GOLD)
		_rot_cyl(banner, Vector3(0, 0.0, 0), 0.10, 0.035, _GLOW, Vector3(PI / 2.0, 0, 0))
	## THE BENCH RING: four plaza stools facing the monolith (the
	## concord audience) -- small blocks at the plinth's edge.
	for k in range(4):
		var ang: float = TAU * float(k) / 4.0 + PI / 4.0
		var bench := _box(capitol, Vector3(cos(ang) * 4.4, 0.6, sin(ang) * 4.4),
			Vector3(0.9, 0.55, 0.9), _STONE)
		_box(bench, Vector3(0, 0.31, 0), Vector3(1.0, 0.08, 1.0), _BRONZE)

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
	## walking seaward from the dry cove strand across the waterline to
	## its landing head (TerrainGen's pier law -- one owner for the
	## planks, the head, the ferry berth and the pier beacon). Planks
	## stay level over the bay at PIER_DECK_CLEAR above the sea line and
	## clamp up to 0.14 m over ground where the strand is higher.
	var cap_dir2: Vector3 = TerrainGen.capitol_plaza_dir()
	var sea: float = TerrainGen.sea_level(TerrainGen.world_seed_bytes())
	var plank_dirs: Array = TerrainGen.pier_plank_dirs()
	for step in range(plank_dirs.size()):
		var pdir: Vector3 = plank_dirs[step]
		var pwalk: float = float(walk_surface_h.call(pdir))
		var plift: float = surface_lift + maxf(pwalk + 0.14, sea + TerrainGen.PIER_DECK_CLEAR - 0.09)
		var plank_world: Vector3 = pdir * (planet_radius + plift)
		_pier_plank(capitol, capitol_local_from_world(plank_world, planet_radius,
			cap_dir2, lift), pdir, step)
	var pier_tip: Vector3 = TerrainGen.pier_head_dir()
	var head_walk: float = float(walk_surface_h.call(pier_tip))
	var head_world: Vector3 = pier_tip * (planet_radius + surface_lift \
		+ maxf(head_walk + 0.14, sea + TerrainGen.PIER_DECK_CLEAR - 0.275))
	_pier_head(capitol, capitol_local_from_world(head_world, planet_radius,
		cap_dir, lift), pier_tip)

	PropCollider.attach(capitol)
	# THE DRESS MERGE: the monolith detail and the pier legs are unnamed boxes sharing
	# a handful of materials; folded per material they are a handful of draws. A NAMED
	# part (LampStandard, SunRayFin, CapitolPierPlankN, ...) is a reference handle and
	# stays. Runs after PropCollider.attach so the collider's AABB is the authored one;
	# the deferred quarters and pier head fold themselves before their own deferred add.
	DressMerge.merge_under(capitol)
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


static func _cyl(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _torus(parent: Node3D, pos: Vector3, inner: float, outer: float, mat: Material) -> MeshInstance3D:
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
	parent.add_child(mi)
	return mi


static func _pole(parent: Node3D, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.07
	mesh.bottom_radius = 0.09
	mesh.height = 4.2
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _sphere(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _rot_cyl(parent: Node3D, pos: Vector3, radius: float, height: float,
		mat: Material, rot: Vector3) -> MeshInstance3D:
	var mi := _cyl(parent, pos, radius, height, mat)
	mi.rotation = rot
	return mi


## Deferred in-tree attach: PropCollider only reads transforms
## inside the tree, so the city quarters carry their body the frame
## after the deferred add lands (the same warning the probe caught).
static func _attach_collider(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	PropCollider.attach(node)


## One capitol quarter: an authored building at a LOCAL origin under the
## capitol root (computed by `quarter_local_origin` from its own dir + walk
## lift). Stone walls, shingled timber roof, a framed door, quilted-lit
## windows, cut-stone quoins and flower planters; ConcordHall adds the hall
## cupola and pennant. Kept inside the authored 6.2 x 5.6 m roof footprint.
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
	# Shell: stone plinth + textured walls + the bronze-tile roof (kept
	# inside the authored 6.2 x 5.6 m roof footprint).
	_box(b, Vector3(0, 0.17, 0), Vector3(5.56, 0.34, 4.96), _STONE)
	_box(b, Vector3(0, 1.7, 0), Vector3(5.2, 3.4, 4.6), _STONE)
	_prism(b, Vector3(0, 4.3, 0), Vector3(6.2, 2.0, 5.6), _ROOF)
	# Timber frame: corner posts, sill beam, top plate, side studs.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(b, Vector3(sx * 2.5, 1.86, sz * 2.2), Vector3(0.22, 3.1, 0.22), _TIMBER)
		_box(b, Vector3(sx * 2.58, 1.9, 0), Vector3(0.12, 2.9, 0.16), _TIMBER)
		_box(b, Vector3(sx * 2.58, 1.9, 1.05), Vector3(0.1, 2.9, 0.14), _TIMBER)
		_box(b, Vector3(sx * 2.58, 1.9, -1.05), Vector3(0.1, 2.9, 0.14), _TIMBER)
	_box(b, Vector3(0, 0.4, 0), Vector3(5.46, 0.16, 4.86), _TIMBER)
	_box(b, Vector3(0, 3.27, 0), Vector3(5.5, 0.18, 4.9), _TIMBER)
	# Roof dress: bargeboards, ridge beam, ridge cresting.
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			var bb := _box(b, Vector3(sx * 1.55, 4.31, sz * 2.84), Vector3(3.3, 0.15, 0.1), _TIMBER)
			bb.rotation.z = -sx * 0.312
		var attic_frame := _box(b, Vector3(0, 3.95, sz * 2.81), Vector3(0.72, 0.72, 0.08), _TIMBER)
		attic_frame.name = "AtticFrame"
		_box(b, Vector3(0, 3.95, sz * 2.83), Vector3(0.54, 0.54, 0.08), _WINDOW)
	_box(b, Vector3(0, 5.35, 0), Vector3(0.24, 0.16, 5.7), _TIMBER)
	for z in [-1.6, 0.0, 1.6]:
		_box(b, Vector3(0, 5.47, z), Vector3(0.16, 0.2, 0.24), _BRONZE)
	_box(b, Vector3(1.75, 5.35, -1.05), Vector3(0.5, 1.5, 0.5), _STONE)
	_box(b, Vector3(1.75, 6.16, -1.05), Vector3(0.62, 0.14, 0.62), _STONE)
	# Front door keep + frame, plank seams, hinges, handle and stone step.
	_box(b, Vector3(0, 1.1, 2.4), Vector3(1.3, 2.2, 0.3), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(b, Vector3(sx * 0.74, 1.21, 2.38), Vector3(0.18, 2.4, 0.24), _TIMBER)
	_box(b, Vector3(0, 2.42, 2.38), Vector3(1.9, 0.18, 0.28), _TIMBER)
	for x in [-0.42, -0.14, 0.14, 0.42]:
		_box(b, Vector3(x, 1.1, 2.56), Vector3(0.03, 1.9, 0.03), _DARK)
	for y in [0.62, 1.55]:
		_box(b, Vector3(-0.28, y, 2.57), Vector3(0.52, 0.08, 0.04), _IRON)
	_box(b, Vector3(0.42, 1.15, 2.58), Vector3(0.08, 0.2, 0.06), _IRON)
	_box(b, Vector3(0, 0.09, 2.7), Vector3(1.9, 0.18, 0.5), _STONE)
	# Warm-lit windows: front pair with shutters and sills, one per side.
	for sx in [-1.0, 1.0]:
		_box(b, Vector3(sx * 1.65, 1.85, 2.34), Vector3(0.98, 1.2, 0.1), _TIMBER)
		_box(b, Vector3(sx * 1.65, 1.85, 2.36), Vector3(0.78, 1.0, 0.08), _WINDOW)
		_box(b, Vector3(sx * 1.65, 1.85, 2.39), Vector3(0.07, 1.0, 0.06), _TIMBER)
		_box(b, Vector3(sx * 1.65, 1.85, 2.39), Vector3(0.78, 0.07, 0.06), _TIMBER)
		_box(b, Vector3(sx * 2.32, 1.85, 2.36), Vector3(0.32, 1.14, 0.07), _SHUTTER)
		_box(b, Vector3(sx * 1.65, 1.21, 2.4), Vector3(1.08, 0.1, 0.18), _STONE)
		# Wall lantern beside the door.
		_box(b, Vector3(sx * 1.08, 2.52, 2.42), Vector3(0.06, 0.06, 0.3), _IRON)
		_box(b, Vector3(sx * 1.08, 2.32, 2.56), Vector3(0.16, 0.24, 0.16), _LAMP)
		_box(b, Vector3(sx * 1.08, 2.46, 2.56), Vector3(0.24, 0.05, 0.24), _IRON)
		# Side windows.
		_box(b, Vector3(sx * 2.62, 1.95, 0), Vector3(0.1, 1.1, 1.0), _TIMBER)
		_box(b, Vector3(sx * 2.64, 1.95, 0), Vector3(0.08, 0.9, 0.8), _WINDOW)
		_box(b, Vector3(sx * 2.67, 1.95, 0), Vector3(0.06, 0.07, 0.8), _TIMBER)
		_box(b, Vector3(sx * 2.67, 1.95, 0), Vector3(0.06, 0.9, 0.07), _TIMBER)
	# --- ROUND 10 DRESS: quoins, shingle rows, planters, door crest, cupola ---
	# Cut-stone quoins at the four corners (clear of the roof overhang).
	var qy: float = 0.75
	var qi: int = 0
	while qy < 3.1:
		var qc: int = 0
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var qw: float = 0.3 if (qi % 2) == 0 else 0.22
				var qb := _box(b, Vector3(sx * 2.52, qy, sz * 2.24), Vector3(qw, 0.3, qw), _QUOIN)
				qb.name = "Quoin%d_%d" % [qi, qc]
				qc += 1
		qy += 0.62
		qi += 1
	# Roof shingle courses on the two slopes, eave fascia and ridge caps.
	var slope_ang: float = atan2(1.0, 3.1)
	for sx in [-1.0, 1.0]:
		for k in range(5):
			var t: float = 0.16 + 0.175 * float(k)
			var sc := _box(b, Vector3(sx * 3.1 * t, 5.3 - t + 0.035, 0), Vector3(0.2, 0.06, 5.52), _SHINGLE)
			sc.rotation.z = -sx * slope_ang
			sc.name = "ShingleCourse%d_%d" % [0 if sx < 0.0 else 1, k]
		_box(b, Vector3(sx * 3.12, 3.27, 0), Vector3(0.1, 0.14, 5.66), _DARK)
	for gz in [-2.3, -0.8, 0.8, 2.3]:
		_box(b, Vector3(0, 5.34, gz), Vector3(0.34, 0.1, 0.5), _SHINGLE)
	# Timber corbels under the eaves on both side walls.
	for sx in [-1.0, 1.0]:
		for bz in [-1.45, -0.5, 0.5, 1.45]:
			var br := _box(b, Vector3(sx * 2.72, 3.16, bz), Vector3(0.34, 0.12, 0.14), _TIMBER)
			br.name = "EaveBracket%d_%d" % [0 if sx < 0.0 else 1, int(round((bz + 1.45) / 0.05))]
	# Gable finials on the ridge beam ends.
	for sz in [-1.0, 1.0]:
		_sphere(b, Vector3(0, 5.42, sz * 2.92), 0.09, _GOLD)
	# Flower planters under the front windows, with three bloom inks.
	var bloom_mats: Array = [_BLOOM_R, _BLOOM_Y, _BLOOM_V]
	for sx in [-1.0, 1.0]:
		var box_x: float = sx * 1.65
		var pbox := _box(b, Vector3(box_x, 1.02, 2.56), Vector3(1.04, 0.22, 0.24), _TIMBER)
		pbox.name = "FlowerBox%d" % (0 if sx < 0.0 else 1)
		_box(b, Vector3(box_x, 1.14, 2.56), Vector3(1.08, 0.04, 0.28), _DARK)
		_box(b, Vector3(box_x, 1.19, 2.56), Vector3(0.94, 0.12, 0.16), _LEAF)
		for bi in range(4):
			var bx: float = float(bi) * 0.25 - 0.375
			var bloom: Material = bloom_mats[(bi + (0 if sx < 0.0 else 1)) % 3]
			_sphere(b, Vector3(box_x + bx, 1.28 + 0.02 * float(bi % 2), 2.57), 0.07, bloom)
	# Gilt sun crest over the front door lintel.
	_rot_cyl(b, Vector3(0, 2.76, 2.56), 0.24, 0.07, _BRONZE, Vector3(PI / 2.0, 0, 0))
	_rot_cyl(b, Vector3(0, 2.76, 2.605), 0.11, 0.03, _GLOW, Vector3(PI / 2.0, 0, 0))
	# ConcordHall alone carries the ridge cupola and its teal pennant.
	if qname == "ConcordHall":
		var cup := _box(b, Vector3(0, 5.8, 0), Vector3(0.95, 0.62, 0.95), _STONE)
		cup.name = "HallCupola"
		_box(b, Vector3(0, 5.54, 0), Vector3(1.08, 0.12, 1.08), _TIMBER)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_box(b, Vector3(sx * 0.42, 5.84, sz * 0.42), Vector3(0.1, 0.52, 0.1), _TIMBER)
			_box(b, Vector3(sx * 0.485, 5.84, 0), Vector3(0.04, 0.34, 0.46), _WINDOW)
			_box(b, Vector3(sx * 0.497, 5.84, 0), Vector3(0.05, 0.36, 0.07), _TIMBER)
		for sz in [-1.0, 1.0]:
			_box(b, Vector3(0, 5.84, sz * 0.485), Vector3(0.46, 0.34, 0.04), _WINDOW)
			_box(b, Vector3(0, 5.84, sz * 0.497), Vector3(0.07, 0.36, 0.05), _TIMBER)
		_prism(b, Vector3(0, 6.42, 0), Vector3(1.34, 0.62, 1.34), _ROOF)
		_sphere(b, Vector3(0, 6.82, 0), 0.12, _GOLD)
		_cyl(b, Vector3(0, 7.3, 0), 0.035, 1.0, _IRON)
		_box(b, Vector3(0.3, 7.58, 0), Vector3(0.6, 0.3, 0.03), _BANNER)
		_sphere(b, Vector3(0, 7.82, 0), 0.07, _GOLD)
	# THE DRESS MERGE: fold the quarter's unnamed dress per material while it is
	# still detached (the fold composes LOCAL transforms only); a NAMED handle
	# (Quoin*, ShingleCourse*, EaveBracket*, FlowerBox*, HallCupola, AtticFrame)
	# stays unfolded. The deferred collider then reads the merged geometry's AABB.
	DressMerge.merge_under(b)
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
	var plen: float = TerrainGen.PIER_PLANK_LEN_M
	mesh.size = Vector3(2.2, 0.18, plen)
	plank.mesh = mesh
	plank.material_override = _TIMBER
	plank.layers = BodyFinish.BODY_LAYER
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
	# Board dress (children of the plank, so the planks keep their count
	# directly under the capitol root): edge stringers, caulk seams and
	# iron nail plates.
	_box(plank, Vector3(-1.04, 0.0, 0), Vector3(0.12, 0.19, plen + 0.02), _DARK)
	_box(plank, Vector3(1.04, 0.0, 0), Vector3(0.12, 0.19, plen + 0.02), _DARK)
	for z in [-plen * 0.36, -plen * 0.12, plen * 0.12, plen * 0.36]:
		_box(plank, Vector3(0, 0.092, z), Vector3(2.16, 0.02, 0.035), _DARK)
	for sx in [-1.0, 1.0]:
		for sz in [-plen * 0.42, plen * 0.42]:
			_box(plank, Vector3(sx * 0.96, 0.092, sz), Vector3(0.14, 0.025, 0.14), _IRON)
	# Bracing: two legs tick down through the water band into the seabed
	# (local offsets; 3.8 m clears the ~1.8 m depth at the pier head).
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		var leg_mesh := BoxMesh.new()
		leg_mesh.size = Vector3(0.18, 3.8, 0.18)
		leg.mesh = leg_mesh
		leg.material_override = _TIMBER
		leg.layers = BodyFinish.BODY_LAYER
		# Legs hang DOWN-radial from the deck.
		leg.position = plank.position + local_basis * Vector3(side, -1.81, 0)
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
	# Seabed piles: the landing stands on four driven piles, not air.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(head, Vector3(sx * 1.35, -1.3, sz * 1.7), Vector3(0.26, 2.9, 0.26), _DARK)
	# Deck dress: caulk seams, edge beams and corner bollards.
	for z in [-1.4, -0.7, 0.0, 0.7, 1.4]:
		_box(head, Vector3(0.22, 0.281, z), Vector3(2.9, 0.02, 0.035), _DARK)
	for side in [-1.0, 1.0]:
		_box(head, Vector3(side * 1.7, 0.12, 0), Vector3(0.16, 0.32, 4.2), _DARK)
		_box(head, Vector3(0, 0.12, side * 2.1), Vector3(3.4, 0.32, 0.16), _DARK)
		_box(head, Vector3(side * 1.4, 0.75, -1.6), Vector3(0.26, 0.9, 0.26), _DARK)
		_cyl(head, Vector3(side * 1.4, 1.28, -1.6), 0.19, 0.1, _IRON)
	# Mooring posts (the ferry's lines run here) with iron caps.
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.08
		post_mesh.bottom_radius = 0.10
		post_mesh.height = 1.6
		post.mesh = post_mesh
		post.material_override = _TIMBER
		post.layers = BodyFinish.BODY_LAYER
		post.position = Vector3(side * 1.4, 1.05, 1.6)
		head.add_child(post)
		_cyl(head, Vector3(side * 1.4, 1.9, 1.6), 0.13, 0.09, _IRON)
		# Rope wraps round each post.
		_torus(head, Vector3(side * 1.4, 1.42, 1.6), 0.1, 0.18, _ROPE)
		_torus(head, Vector3(side * 1.4, 1.52, 1.6), 0.1, 0.18, _ROPE)
	# Cargo and coiled line on the landing.
	_box(head, Vector3(-0.85, 0.58, -1.05), Vector3(0.7, 0.6, 0.7), _TIMBER)
	_box(head, Vector3(-0.82, 0.47, -1.05), Vector3(0.74, 0.06, 0.74), _DARK)
	_box(head, Vector3(-0.82, 0.7, -1.05), Vector3(0.74, 0.06, 0.74), _DARK)
	_box(head, Vector3(-0.78, 1.16, -1.0), Vector3(0.58, 0.56, 0.58), _TIMBER)
	_box(head, Vector3(-0.78, 1.0, -1.0), Vector3(0.62, 0.06, 0.62), _DARK)
	_cyl(head, Vector3(0.8, 0.64, -1.3), 0.3, 0.72, _TIMBER)
	_cyl(head, Vector3(0.8, 0.46, -1.3), 0.32, 0.07, _IRON)
	_cyl(head, Vector3(0.8, 0.82, -1.3), 0.32, 0.07, _IRON)
	_torus(head, Vector3(0.75, 0.32, 0.75), 0.16, 0.34, _ROPE)
	_torus(head, Vector3(0.78, 0.37, 0.78), 0.15, 0.3, _ROPE)
	# Warm dock lamp on the seaward post: caged amber globe.
	var lamp_post := _box(head, Vector3(0, 2.12, 2.0), Vector3(0.1, 0.14, 0.1), _IRON)
	lamp_post.name = "PierLampBracket"
	_box(head, Vector3(0, 2.28, 2.0), Vector3(0.24, 0.24, 0.24), _LAMP)
	_box(head, Vector3(0, 2.44, 2.0), Vector3(0.32, 0.05, 0.32), _IRON)
	for sx in [-1.0, 1.0]:
		_box(head, Vector3(sx * 0.1, 2.28, 2.0), Vector3(0.025, 0.24, 0.025), _IRON)
		_box(head, Vector3(0, 2.28, 2.0 + sx * 0.1), Vector3(0.025, 0.24, 0.025), _IRON)
	# THE DRESS MERGE: fold the landing's unnamed deck dress per material before
	# the deferred add (a NAMED handle -- PierLampBracket -- stays unfolded).
	DressMerge.merge_under(head)
	# THE IN-TREE COLLIDER LAW (the quarters' same law): attach after
	# the deferred add lands, never while the capitol root is detached.
	capitol.add_child.call_deferred(head)
	_attach_collider.call_deferred(head)


## Monolith dress: plinth footing and trim, shaft pilasters, base and
## cap collars, bronze inlay rings, carved ember rune slits and a
## bronze finial on the capstone. Every piece is a child of the existing
## plinth/shaft/capstone node, so the capitol root's child roster and
## collider footprint stay as authored.
static func _monolith_detail(plinth: Node3D, shaft: Node3D, capstone: Node3D) -> void:
	# --- PLINTH: skirt, stepped top, rim trim, processional steps, braziers ---
	_box(plinth, Vector3(0, -0.27, 0), Vector3(7.3, 0.16, 7.3), _STONE)
	_box(plinth, Vector3(0, 0.43, 0), Vector3(5.2, 0.16, 5.2), _STONE)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, 0.525, sz * 2.48), Vector3(4.9, 0.03, 0.08), _BRONZE)
	for sx in [-1.0, 1.0]:
		_box(plinth, Vector3(sx * 2.48, 0.525, 0), Vector3(0.08, 0.03, 4.9), _BRONZE)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, 0.3, sz * 3.46), Vector3(7.08, 0.12, 0.16), _STONE)
		_box(plinth, Vector3(0, 0.37, sz * 3.44), Vector3(2.6, 0.025, 0.045), _GLOW)
	for sx in [-1.0, 1.0]:
		_box(plinth, Vector3(sx * 3.46, 0.3, 0), Vector3(0.16, 0.12, 7.08), _STONE)
		_box(plinth, Vector3(sx * 3.44, 0.37, 0), Vector3(0.045, 0.025, 2.6), _GLOW)
	# Processional steps on both faces along the Z approach axis.
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, 0.22, sz * 3.78), Vector3(3.4, 0.16, 0.56), _STONE)
		_box(plinth, Vector3(0, 0.06, sz * 4.08), Vector3(3.9, 0.16, 0.60), _STONE)
		_box(plinth, Vector3(0, 0.145, sz * 4.36), Vector3(3.9, 0.03, 0.04), _BRONZE)
	# Corner blocks with bronze collar, pedestal and ember braziers.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(plinth, Vector3(sx * 3.3, 0.0, sz * 3.3), Vector3(0.5, 0.74, 0.5), _STONE)
			_box(plinth, Vector3(sx * 3.3, 0.40, sz * 3.3), Vector3(0.56, 0.10, 0.56), _BRONZE)
			_box(plinth, Vector3(sx * 3.3, 0.53, sz * 3.3), Vector3(0.34, 0.22, 0.34), _STONE)
			_cyl(plinth, Vector3(sx * 3.3, 0.69, sz * 3.3), 0.25, 0.12, _BRONZE)
			_sphere(plinth, Vector3(sx * 3.3, 0.79, sz * 3.3), 0.16, _GLOW)
	# --- SHAFT: pilasters, collars, bronze ribs, bands, runes, medallions ---
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(shaft, Vector3(sx * 1.28, 0, sz * 1.28), Vector3(0.26, 12.4, 0.26), _STONE)
			_box(shaft, Vector3(sx * 1.41, 0, sz * 1.41), Vector3(0.09, 11.6, 0.09), _BRONZE)
	_box(shaft, Vector3(0, -6.1, 0), Vector3(3.0, 0.4, 3.0), _STONE)
	_box(shaft, Vector3(0, -5.92, 0), Vector3(3.16, 0.12, 3.16), _BRONZE)
	_box(shaft, Vector3(0, 5.95, 0), Vector3(2.9, 0.3, 2.9), _STONE)
	_box(shaft, Vector3(0, 6.05, 0), Vector3(3.35, 0.16, 3.35), _BRONZE)
	_box(shaft, Vector3(0, 6.18, 0), Vector3(3.5, 0.16, 3.5), _STONE)
	for ly in [-5.6, -2.7, 0.7, 4.1, 5.6]:
		_box(shaft, Vector3(0, ly, 0), Vector3(2.68, 0.08, 2.68), _BRONZE)
	# Gilded vertical ribs on every face.
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			_box(shaft, Vector3(sx * 0.88, 0, sz * 1.335), Vector3(0.08, 11.4, 0.06), _BRONZE)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(shaft, Vector3(sx * 1.335, 0, sz * 0.88), Vector3(0.06, 11.4, 0.08), _BRONZE)
	# Ember rune glyphs (two registers) on all four faces.
	for sz in [-1.0, 1.0]:
		for ly in [-2.1, 0.6]:
			_box(shaft, Vector3(0, ly, sz * 1.35), Vector3(0.14, 1.5, 0.05), _GLOW)
			for sx in [-1.0, 1.0]:
				_box(shaft, Vector3(sx * 0.46, ly, sz * 1.35), Vector3(0.07, 0.8, 0.05), _GLOW)
				_box(shaft, Vector3(sx * 0.46, ly + 0.48, sz * 1.35), Vector3(0.26, 0.06, 0.05), _GLOW)
				_box(shaft, Vector3(sx * 0.46, ly - 0.48, sz * 1.35), Vector3(0.26, 0.06, 0.05), _GLOW)
	for sx in [-1.0, 1.0]:
		for ly in [-2.1, 0.6]:
			_box(shaft, Vector3(sx * 1.35, ly, 0), Vector3(0.05, 1.5, 0.14), _GLOW)
			for sz in [-1.0, 1.0]:
				_box(shaft, Vector3(sx * 1.35, ly, sz * 0.46), Vector3(0.05, 0.8, 0.07), _GLOW)
				_box(shaft, Vector3(sx * 1.35, ly + 0.48, sz * 0.46), Vector3(0.05, 0.06, 0.26), _GLOW)
				_box(shaft, Vector3(sx * 1.35, ly - 0.48, sz * 0.46), Vector3(0.05, 0.06, 0.26), _GLOW)
	# Bronze sun-wheel medallions on all four faces.
	for sz in [-1.0, 1.0]:
		_rot_cyl(shaft, Vector3(0, 2.45, sz * 1.36), 0.42, 0.10, _BRONZE, Vector3(PI / 2.0, 0, 0))
		_rot_cyl(shaft, Vector3(0, 2.45, sz * 1.415), 0.20, 0.04, _GLOW, Vector3(PI / 2.0, 0, 0))
	for sx in [-1.0, 1.0]:
		_rot_cyl(shaft, Vector3(sx * 1.36, 2.45, 0), 0.42, 0.10, _BRONZE, Vector3(0, 0, PI / 2.0))
		_rot_cyl(shaft, Vector3(sx * 1.415, 2.45, 0), 0.20, 0.04, _GLOW, Vector3(0, 0, PI / 2.0))
	# --- CAPSTONE: base band, ridge beam, corner turrets, haloed finial ---
	_box(capstone, Vector3(0, -0.68, 0), Vector3(3.56, 0.16, 3.56), _BRONZE)
	_box(capstone, Vector3(0, 0.78, 0), Vector3(0.20, 0.14, 3.3), _BRONZE)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(capstone, Vector3(sx * 1.30, -0.42, sz * 1.30), Vector3(0.28, 0.56, 0.28), _STONE)
			_prism(capstone, Vector3(sx * 1.30, -0.02, sz * 1.30), Vector3(0.36, 0.34, 0.36), _BRONZE)
	_sphere(capstone, Vector3(0, 1.0, 0), 0.22, _BRONZE)
	_torus(capstone, Vector3(0, 1.0, 0), 0.28, 0.40, _BRONZE)
	_box(capstone, Vector3(0, 0.72, 0), Vector3(0.16, 0.26, 0.16), _BRONZE)
	# --- ROUND 10 DRESS: processional apron, lamp standards, hanging banners,
	# --- relief tablets, crown vents, sunburst halo, crown medallions -------
	# The lower apron is a broad step under the plinth skirt: paving joints, a
	# bronze inlay ring and corner curbs (plinth local y = root y - 0.35).
	_box(plinth, Vector3(0, -0.39, 0), Vector3(9.4, 0.1, 9.4), _STONE)
	for dj in [-2.7, 2.7]:
		_box(plinth, Vector3(0, -0.334, dj), Vector3(9.2, 0.012, 0.045), _DARK)
		_box(plinth, Vector3(dj, -0.334, 0), Vector3(0.045, 0.012, 9.2), _DARK)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, -0.326, sz * 4.12), Vector3(8.3, 0.014, 0.07), _BRONZE)
	for sx in [-1.0, 1.0]:
		_box(plinth, Vector3(sx * 4.12, -0.326, 0), Vector3(0.07, 0.014, 8.3), _BRONZE)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(plinth, Vector3(sx * 4.5, -0.26, sz * 4.5), Vector3(0.6, 0.22, 0.6), _STONE)
			_box(plinth, Vector3(sx * 4.5, -0.13, sz * 4.5), Vector3(0.68, 0.05, 0.68), _BRONZE)
	# Four plaza lamp standards flank the processional steps on the apron.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var lx: float = sx * 3.95
			var lz: float = sz * 1.7
			var gy: float = -0.35
			var lamp_base := _box(plinth, Vector3(lx, gy + 0.24, lz), Vector3(0.5, 0.48, 0.5), _STONE)
			lamp_base.name = "LampStandard%d" % ((0 if sx < 0.0 else 2) + (0 if sz < 0.0 else 1))
			_box(plinth, Vector3(lx, gy + 0.5, lz), Vector3(0.58, 0.08, 0.58), _BRONZE)
			_box(plinth, Vector3(lx, gy + 0.86, lz), Vector3(0.18, 0.68, 0.18), _STONE)
			_cyl(plinth, Vector3(lx, gy + 1.3, lz), 0.065, 0.5, _IRON)
			_cyl(plinth, Vector3(lx, gy + 1.55, lz), 0.12, 0.06, _BRONZE)
			_cyl(plinth, Vector3(lx, gy + 1.71, lz), 0.21, 0.08, _IRON)
			_box(plinth, Vector3(lx, gy + 1.96, lz), Vector3(0.3, 0.4, 0.3), _WINDOW)
			for cx in [-1.0, 1.0]:
				for cz in [-1.0, 1.0]:
					_box(plinth, Vector3(lx + cx * 0.15, gy + 1.96, lz + cz * 0.15), Vector3(0.045, 0.44, 0.045), _IRON)
				for cz2 in [-1.0, 1.0]:
					_box(plinth, Vector3(lx + cx * 0.16, gy + 1.96, lz + cz2 * 0.16), Vector3(0.03, 0.42, 0.03), _IRON)
			_prism(plinth, Vector3(lx, gy + 2.27, lz), Vector3(0.42, 0.22, 0.42), _BRONZE)
			_sphere(plinth, Vector3(lx, gy + 2.4, lz), 0.07, _GOLD)
	# Concord teal banners hang on the approach faces of the shaft, between the
	# sun-wheel medallion and the upper band (shaft local y = root y - 6.8).
	for sz in [-1.0, 1.0]:
		var hang := _box(shaft, Vector3(0, 3.5, sz * 1.36), Vector3(0.9, 1.16, 0.05), _BANNER)
		hang.name = "HangingBanner%d" % (0 if sz < 0.0 else 1)
		_box(shaft, Vector3(0, 4.11, sz * 1.375), Vector3(0.98, 0.07, 0.06), _GOLD)
		_box(shaft, Vector3(0, 2.9, sz * 1.375), Vector3(0.94, 0.07, 0.06), _GOLD)
		_rot_cyl(shaft, Vector3(0, 3.48, sz * 1.392), 0.23, 0.035, _GOLD, Vector3(PI / 2.0, 0, 0))
		_rot_cyl(shaft, Vector3(0, 3.48, sz * 1.407), 0.11, 0.025, _GLOW, Vector3(PI / 2.0, 0, 0))
		for sx in [-1.0, 1.0]:
			_box(shaft, Vector3(sx * 0.36, 3.48, sz * 1.392), Vector3(0.028, 1.05, 0.02), _GOLD)
		var pendant := _prism(shaft, Vector3(0, 2.7, sz * 1.365), Vector3(0.9, 0.3, 0.05), _BANNER)
		pendant.rotation.z = PI
		_sphere(shaft, Vector3(0, 2.53, sz * 1.37), 0.055, _GOLD)
	# Gilt wreaths on the side faces at the same height.
	for sx in [-1.0, 1.0]:
		var wreath := _torus(shaft, Vector3(sx * 1.39, 3.5, 0), 0.24, 0.34, _GOLD)
		wreath.name = "ShaftWreath%d" % (0 if sx < 0.0 else 1)
		wreath.rotation.z = PI / 2.0
		_rot_cyl(shaft, Vector3(sx * 1.4, 3.5, 0), 0.14, 0.03, _MONO, Vector3(0, 0, PI / 2.0))
		_sphere(shaft, Vector3(sx * 1.42, 3.5, 0), 0.085, _GLOW)
	# Carved relief tablets on the lower shaft, above the base collar.
	var tab_i: int = 0
	for sz in [-1.0, 1.0]:
		var tab := _box(shaft, Vector3(0, -4.2, sz * 1.345), Vector3(1.66, 0.86, 0.06), _STONE)
		tab.name = "ReliefTablet%d" % tab_i
		tab_i += 1
		_box(shaft, Vector3(0, -4.2, sz * 1.378), Vector3(1.4, 0.6, 0.03), _MONO)
		_box(shaft, Vector3(0, -4.05, sz * 1.397), Vector3(0.9, 0.07, 0.025), _GOLD)
		_box(shaft, Vector3(0, -4.33, sz * 1.397), Vector3(0.6, 0.05, 0.025), _GOLD)
		for gx in [-0.45, 0.0, 0.45]:
			_box(shaft, Vector3(gx, -4.2, sz * 1.398), Vector3(0.07, 0.38, 0.025), _GLOW)
	for sx in [-1.0, 1.0]:
		var tabx := _box(shaft, Vector3(sx * 1.345, -4.2, 0), Vector3(0.06, 0.86, 1.66), _STONE)
		tabx.name = "ReliefTablet%d" % tab_i
		tab_i += 1
		_box(shaft, Vector3(sx * 1.378, -4.2, 0), Vector3(0.03, 0.6, 1.4), _MONO)
		_box(shaft, Vector3(sx * 1.397, -4.05, 0), Vector3(0.025, 0.07, 0.9), _GOLD)
		_box(shaft, Vector3(sx * 1.397, -4.33, 0), Vector3(0.025, 0.05, 0.6), _GOLD)
		for gz in [-0.45, 0.0, 0.45]:
			_box(shaft, Vector3(sx * 1.398, -4.2, gz), Vector3(0.025, 0.38, 0.07), _GLOW)
	# Crown vents (three ember slits per face) under the top collar.
	for sz in [-1.0, 1.0]:
		for gx in [-0.5, 0.0, 0.5]:
			_box(shaft, Vector3(gx, 4.85, sz * 1.345), Vector3(0.09, 0.48, 0.05), _GLOW)
	for sx in [-1.0, 1.0]:
		for gz in [-0.5, 0.0, 0.5]:
			_box(shaft, Vector3(sx * 1.345, 4.85, gz), Vector3(0.05, 0.48, 0.09), _GLOW)
	# Gilt corner edge bands running the shaft's four arrises.
	var edge_i: int = 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for ey in [-4.9, -1.2, 2.4, 5.0]:
				var edge := _box(shaft, Vector3(sx * 1.405, ey, sz * 1.405), Vector3(0.07, 1.7, 0.07), _GOLD)
				edge.name = "EdgeBand%d" % edge_i
				edge_i += 1
	# Gilt sunburst halo around the finial orb and gable medallions.
	for k in range(8):
		var ra: float = TAU * float(k) / 8.0
		var rd: Vector2 = Vector2(cos(ra), sin(ra))
		var ray := _box(capstone, Vector3(rd.x * 0.54, 1.0, rd.y * 0.54), Vector3(0.36, 0.05, 0.075), _GOLD)
		ray.rotation.y = -ra
		ray.name = "SunRayFin%d" % k
	for sz in [-1.0, 1.0]:
		var cm := _rot_cyl(capstone, Vector3(0, -0.06, sz * 1.715), 0.26, 0.08, _BRONZE, Vector3(PI / 2.0, 0, 0))
		cm.name = "CrownMedallion%d" % (0 if sz < 0.0 else 1)
		_rot_cyl(capstone, Vector3(0, -0.06, sz * 1.762), 0.12, 0.03, _GOLD, Vector3(PI / 2.0, 0, 0))


## The capitol palette: deep mountain stone, a dark seam-cut monolith
## face, bronze banding and tile roof (the Concord's marker metal -- the
## same tint family the signs read). Stone and timber carry the village
## grain tiles triplanar in local metres.
static var _STONE: StandardMaterial3D = _make_mat(Color(0.58, 0.56, 0.52), "stone", 2.4)
static var _MONO: StandardMaterial3D = _make_mat(Color(0.34, 0.35, 0.38), "stone", 2.8)
static var _BRONZE: StandardMaterial3D = _make_mat(Color(0.60, 0.42, 0.22))
static var _TIMBER: StandardMaterial3D = _make_mat(Color(0.40, 0.27, 0.16), "wood", 0.9)
static var _DARK: StandardMaterial3D = _make_mat(Color(0.24, 0.18, 0.13), "wood", 1.2)
static var _ROOF: StandardMaterial3D = _make_mat(Color(0.50, 0.36, 0.24), "roof", 1.7)
static var _SHUTTER: StandardMaterial3D = _make_mat(Color(0.28, 0.36, 0.33), "wood", 0.8)
static var _IRON: StandardMaterial3D = _make_mat(Color(0.24, 0.25, 0.27))
static var _ROPE: StandardMaterial3D = _make_mat(Color(0.60, 0.52, 0.36))
## Warm-lit opening panes, dock lantern and the shaft's ember rune slits.
static var _WINDOW: StandardMaterial3D = _make_glow(Color(0.95, 0.80, 0.50), Color(1.0, 0.72, 0.35), 0.7)
static var _LAMP: StandardMaterial3D = _make_glow(Color(1.0, 0.86, 0.55), Color(1.0, 0.8, 0.45), 1.1)
static var _GLOW: StandardMaterial3D = _make_glow(Color(0.92, 0.60, 0.24), Color(1.0, 0.58, 0.22), 0.8)
## Round 10 dress: gilt accents, Concord teal banners, cut-stone quoins, roof
## shingle courses, planter leaves and three bloom inks.
static var _GOLD: StandardMaterial3D = _make_mat(Color(0.80, 0.64, 0.30))
static var _BANNER: StandardMaterial3D = _make_mat(Color(0.14, 0.27, 0.34), "wood", 0.7)
static var _QUOIN: StandardMaterial3D = _make_mat(Color(0.68, 0.65, 0.58), "stone", 1.8)
static var _SHINGLE: StandardMaterial3D = _make_mat(Color(0.40, 0.29, 0.19), "roof", 1.0)
static var _LEAF: StandardMaterial3D = _make_mat(Color(0.22, 0.35, 0.19))
static var _BLOOM_R: StandardMaterial3D = _make_mat(Color(0.74, 0.22, 0.20))
static var _BLOOM_Y: StandardMaterial3D = _make_mat(Color(0.86, 0.69, 0.24))
static var _BLOOM_V: StandardMaterial3D = _make_mat(Color(0.50, 0.32, 0.62))


static func _make_mat(c: Color, grain: String = "", tile_m: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if grain != "":
		m.albedo_texture = load(TEX_DIR + grain + ".png")
		m.normal_enabled = true
		m.normal_texture = load(TEX_DIR + grain + "_n.png")
		m.normal_scale = 0.9
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * (1.0 / tile_m)
		m.uv1_triplanar_sharpness = 4.0
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _make_glow(c: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m
