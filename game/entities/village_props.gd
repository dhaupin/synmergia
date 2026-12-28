## VillageProps -- the authored GAME-FUNCTION props (the owner's
## turn-15 law: "starter village has all the NPCs, an ankh, a moon
## gate, and a duel/elim/tdm/royale gate; the capitol gets them too").
##
## The three instant kinds, all riding the SAME frame every authored
## install rides (dir -> planet_radius + tile lift + walk_surface_h),
## all parented under the globe's StarterVillage / CapitolCity prop
## roots:
##
##   - THE ANKH (a core/schemas/ankh.gd class_name node): the shared
##     respawn shrine. The bind law is Ankh's own (walk up, E --
##     the player body's _activate_nearby_ankh resolves the "ankhs"
##     group); the prop only SETS its identity + position.
##   - THE MOON GATE (entities/moon_gate.gd): the sealed way between
##     worlds. Its mystery-state visuals are the entity's own; the
##     prop stands it on the plaza edge, village and capitol alike.
##   - THE BOUT GATE STONES: three authored stone arches (Coliseum
##     for duel/elimination, Sandpit for TDM, Valley for royale),
##     each an Area3D loaded from scenes/worlds/arena_gateway.gd
##     carrying its zone id --
##     the S11 law: stones in towns are the lobby's doors; the queue
##     teleports in at assembly and every ending returns here.
##
## RefCounted builder (static build_village / build_capitol), no
## autoload, no class_name.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")

## The bout stone roster: (name, zone id, tint). zone ids are the
## data/zones .tres ids (the gateway law's target_lookup path).
## The mode door cluster the owner asked for ("duel/elim/tdm/Royale
## gate thing"): the coliseum stone fronts the duel/elimiation
## bouts, the sandpit stone the team-deathmatch bouts, and the
## valley stone the 30-fighter royale.
const BOUT_STONES: Array = [
	["BoutStoneDuel", "zone_arena_coliseum", Color(0.85, 0.68, 0.25)],
	["BoutStoneTDM", "zone_arena_sandpit", Color(0.30, 0.60, 0.45)],
	["BoutStoneRoyale", "zone_royale_valley", Color(0.55, 0.30, 0.70)],
]

## Village layout: authored bearings (spawn tangent frame) + reaches.
const VILLAGE_BATCH: Array = [
	# kind, name, bearing_deg, reach_rad
	["ankh", "VillageAnkh", -150.0, 0.012],
	["moongate", "VillageMoonGate", -110.0, 0.016],
	["boutstones", "VillageBoutStones", 120.0, 0.014],
]

## Capitol layout: the same prop family, spread around the capitol
## plaza anchor (the cove strand) in PLAZA-frame beats.
const CAPITOL_BATCH: Array = [
	# kind, name, bearing_deg, reach_rad
	["ankh", "CapitolAnkh", 20.0, 0.004],
	["moongate", "CapitolMoonGate", -35.0, 0.006],
	["boutstones", "CapitolBoutStones", 155.0, 0.005],
	# The Concord sink shrine: the physical home of the Sigil Vault
	# (the herald NPC stands plaza-side of it -- see globe_world's
	# CAPITOL_NPC_BATCH, same bearing, one step in).
	["concord_shrine", "ConcordSinkShrine", -95.0, 0.007],
]

## THE CONCORD LOOP BELT (planar-retirement Step 1): the Ancient Door
## and the Concord Stone. These are INTERACT props, so their reach is
## in METERS from the spawn plaza -- the radian reach the village belt
## uses spreads props 240+ m out, which is fine for scenery but puts an
## E-to-use prop far outside the 4 m interact range. Meter reach keeps
## them a short walk from spawn at every planet scale.
##
## The Haven Waystone (2026-12-22): the sculta-built prop
## (entities/waystone.gd; data/models/props/waystone.glb, ModelData id
## `waystone`) stands on the open side of the plaza, opposite the
## door/stone pair, 8 m of arc from spawn. It joins "waystones" and on E
## reads the Concord tally from SignService -- the loop's guide stone;
## the Concord Stone still owns recording an insight.
const CONCORD_BATCH: Array = [
	# kind, name, bearing_deg, reach_m
	["ancientdoor", "AncientDoor", -40.0, 7.0],
	["concordstone", "ConcordStone", 40.0, 7.0],
	["waystone", "HavenWaystone", 180.0, 8.0],
]


## Build the village prop belt under `village_root` (globe world's
## StarterVillage node). The plaza frame is the spawn plaza's own:
## SPAWN_CENTER tangent bearings, each dir lifted by the walk law.
static func build_village(village_root: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> void:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	_build_batch(village_root, spawn, VILLAGE_BATCH, planet_radius,
		surface_lift, walk_surface_h)


## The Concord loop (Ancient Door + Concord Stone) under `root`, placed
## in METER reach from the spawn plaza (see CONCORD_BATCH). The globe
## world's live Concord loop lives here.
static func build_concord(root: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> void:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	_build_batch_meters(root, spawn, CONCORD_BATCH, planet_radius,
		surface_lift, walk_surface_h)


## THE ERRAND SITES (round 108): the escort posts and defend stones the
## ESCORT and DEFEND objectives count. One node per row of the errands
## catalog (`data/balance/errands.tres`), seated on the SAME meter-reach
## spawn frame as the Concord belt (`_seat_dir_meters`), so the seat the
## builder stands the node on and the seat ErrandService measures arc
## distance from are one piece of math. An escort row also gets a gold
## destination ring at its `destination_*` seat so a player can see where
## the walk ends. Bad rows are skipped with a warning, never invented.
static func build_errand_sites(root: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable, rows: Array) -> void:
	if root == null:
		return
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	for row in rows:
		if not (row is Dictionary):
			continue
		var kind: String = str(row.get("kind", ""))
		var errand_id: String = str(row.get("id", ""))
		if errand_id.is_empty():
			continue
		var pname: String = "Errand_" + errand_id.trim_prefix("errand_")
		var dir: Vector3 = _seat_dir_meters(spawn, east, north,
			float(row.get("bearing_deg", 0.0)), float(row.get("reach_m", 0.0)), planet_radius)
		var pos: Vector3 = dir * (planet_radius + surface_lift \
				+ float(walk_surface_h.call(dir)))
		var node: Node3D = null
		if kind == "escort":
			node = _escort_post(pname, pos, dir)
		elif kind == "defend":
			node = _defend_site(pname, pos, dir)
		else:
			push_warning("VillageProps: errand '%s' has unknown kind '%s' -- skipped" % [errand_id, kind])
			continue
		if node == null:
			continue
		node.set("errand_id", errand_id)
		node.set("display_name", str(row.get("display_name", "")))
		if kind == "escort":
			node.set("destination_name", str(row.get("destination_name", "")))
		root.add_child(node)
		if kind == "escort":
			var ddir: Vector3 = _seat_dir_meters(spawn, east, north,
				float(row.get("destination_bearing_deg", 0.0)),
				float(row.get("destination_reach_m", 0.0)), planet_radius)
			var dpos: Vector3 = ddir * (planet_radius + surface_lift \
					+ float(walk_surface_h.call(ddir)))
			var ring: Node3D = _errand_destination_ring(pname + "_Destination", dpos, ddir)
			if ring != null:
				root.add_child(ring)


## Build the capitol prop belt under `capitol_root` (the CapitolCity
## node). The plaza frame is the capitol anchor's own tangent frame
## (the strand law); beats ride the capitol plaza's flat.
static func build_capitol(capitol_root: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> void:
	var cap: Vector3 = TerrainGen.capitol_plaza_dir()
	_build_batch(capitol_root, cap, CAPITOL_BATCH, planet_radius,
		surface_lift, walk_surface_h)


## THE SEAT LAW, in one place: the direction an authored beat stands at. The
## builders below use it, and `structure_seats()` uses it too, so the ground a
## prop really stands on and the ground the scatter law must keep clear can
## never drift apart (two copies of this math is how a stone ends up inside a
## gate's clearance).
static func _seat_dir(center: Vector3, east: Vector3, north: Vector3,
		bearing_deg: float, reach: float, reach_floor: float) -> Vector3:
	var bearing: float = deg_to_rad(bearing_deg)
	var span: float = maxf(reach, reach_floor)
	return (center + east * (span * cos(bearing)) \
		+ north * (span * sin(bearing))).normalized()


## The same law for a METER reach (the interact props): an angular offset of
## reach_m / planet_radius keeps a fixed short walk at every scale.
static func _seat_dir_meters(center: Vector3, east: Vector3, north: Vector3,
		bearing_deg: float, reach_m: float, planet_radius: float) -> Vector3:
	return _seat_dir(center, east, north, bearing_deg,
		reach_m / maxf(planet_radius, 1.0), 0.0)


## Every authored prop's own world direction, read off the SAME batches the
## builders walk. The scatter law asks this before it plants a blocker, because
## the village belt stands 240-320 m out -- outside the settlement reserve, so
## the reserve cannot protect the ankh, the moon gate or the bout stones.
## Returns one direction per authored beat (village belt, Concord pair, capitol
## belt); a world with no prop belt simply gets an empty list.
## THE BOOT-CLEAR REACH (one owner): the authored reaches are ANGULAR (the
## planet-scale layout), but the prototype bench radius shrinks them to ~1 m,
## dropping the ankh / moon gate / bout stones ON the spawn and wedging the
## player inside their colliders. Pad every reach out to 8 m at bench scale so
## clearance is scale-free in METERS; the planet keeps the authored layout.
##
## `_build_batch` and `structure_seats` BOTH read this, so the ground a prop
## really stands on and the ground the scatter law keeps clear cannot drift.
static func _reach_floor(planet_radius: float) -> float:
	if planet_radius > 1000.0:
		return 0.0  # the authored planet layout owns the reach
	return maxf(0.0, 8.0 / maxf(planet_radius, 1.0))


static func structure_seats(planet_radius: float) -> Array:
	var out: Array = []
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var reach_floor: float = _reach_floor(planet_radius)
	for entry in VILLAGE_BATCH:
		out.append(_seat_dir(spawn, east, north, float(entry[2]), float(entry[3]), reach_floor))
	for entry in CONCORD_BATCH:
		out.append(_seat_dir_meters(spawn, east, north, float(entry[2]), float(entry[3]), planet_radius))
	var cap: Vector3 = TerrainGen.capitol_plaza_dir()
	var cap_east: Vector3 = Vector3(0, 1, 0).cross(cap).normalized()
	var cap_north: Vector3 = cap.cross(cap_east).normalized()
	for entry in CAPITOL_BATCH:
		out.append(_seat_dir(cap, cap_east, cap_north, float(entry[2]), float(entry[3]), reach_floor))
	return out


static func _build_batch(root: Node3D, center: Vector3, batch: Array,
		planet_radius: float, surface_lift: float, walk_surface_h: Callable) -> void:
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	# THE BOOT-CLEAR REACH, read from its one owner (`_reach_floor`), so a seat
	# the builder walks and the seat the clearance keeps clear cannot drift.
	var reach_floor: float = _reach_floor(planet_radius)
	for entry in batch:
		var kind: String = entry[0]
		var pname: String = entry[1]
		var dir: Vector3 = _seat_dir(center, east, north, float(entry[2]), float(entry[3]), reach_floor)
		var pos: Vector3 = dir * (planet_radius + surface_lift \
			+ float(walk_surface_h.call(dir)))
		var node: Node3D = _instantiate(kind, pname, pos, dir)
		if node != null:
			root.add_child(node)


## Same batch law as `_build_batch`, but `reach` is METERS of arc along
## the surface (angular offset = reach / planet_radius). Interact props
## need a fixed short walk from spawn at every scale, which a radian
## reach cannot give (0.014 rad is 280 m on the 20 km planet).
static func _build_batch_meters(root: Node3D, center: Vector3, batch: Array,
		planet_radius: float, surface_lift: float, walk_surface_h: Callable) -> void:
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	for entry in batch:
		var kind: String = entry[0]
		var pname: String = entry[1]
		var dir: Vector3 = _seat_dir_meters(center, east, north, float(entry[2]), float(entry[3]), planet_radius)
		var pos: Vector3 = dir * (planet_radius + surface_lift \
				+ float(walk_surface_h.call(dir)))
		var node: Node3D = _instantiate(kind, pname, pos, dir)
		if node != null:
			root.add_child(node)


## One kind factory. Returns a configured Node3D (already positioned
## in world space) or null when the script is unavailable.
static func _instantiate(kind: String, pname: String, pos: Vector3,
		dir: Vector3) -> Node3D:
	match kind:
		"ankh":
			return _ankh(pname, pos, dir)
		"moongate":
			return _moongate(pname, pos, dir)
		"boutstones":
			return _bout_stones(pname, pos, dir)
		"concord_shrine":
			return _concord_shrine(pname, pos, dir)
		"ancientdoor":
			return _ancient_door(pname, pos, dir)
		"concordstone":
			return _concord_stone(pname, pos, dir)
		"waystone":
			return _waystone(pname, pos, dir)
	return null


# ---- THE ANCIENT DOOR (entities/ancient_door.gd) -----------------------

## The Concord Chronicle's door: the slab the tribe's watching opens at
## dawn. The entity owns its own state machine (adds itself to
## "ancient_doors", emits door_opened); the prop only SETS identity +
## position, exactly like the ankh and moon gate above.
static func _ancient_door(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/ancient_door.gd")
	if script == null:
		return null
	var door: Node3D = script.new()
	door.name = pname
	door.set("display_name", "The First Ancient")
	door.position = pos
	_align_radial(door, dir)
	return door


# ---- THE CONCORD STONE (entities/concord_stone.gd) ---------------------

## The player's window-insight trigger: press E to record a sky gaze
## (the stone adds itself to "concord_stones"; SignService owns the
## state). Same prop-only contract as the door.
static func _concord_stone(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/concord_stone.gd")
	if script == null:
		return null
	var stone: Node3D = script.new()
	stone.name = pname
	stone.set("display_name", "The Haven Stone")
	stone.position = pos
	_align_radial(stone, dir)
	return stone


# ---- THE WAYSTONE (entities/waystone.gd) --------------------------------

## The Concord loop's reading stone: the entity owns its visuals (the
## sculta-built `waystone` ModelData record), its cyan halo, its solid
## PropCollider body and the E-to-read sky tally (adds itself to
## "waystones"). The prop only SETS identity + position, exactly like the
## Ancient Door and the Concord Stone.
static func _waystone(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/waystone.gd")
	if script == null:
		return null
	var stone: Node3D = script.new()
	stone.name = pname
	stone.set("display_name", "Haven Waystone")
	stone.position = pos
	_align_radial(stone, dir)
	return stone


## The escort post (entities/escort_post.gd): the entity owns its look,
## its prompt and its E-press (adds itself to "escort_posts"); the builder
## only SETS identity, position and radial frame.
static func _escort_post(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/escort_post.gd")
	if script == null:
		return null
	var post: Node3D = script.new()
	post.name = pname
	post.position = pos
	_align_radial(post, dir)
	return post


## The defend stone (entities/defend_site.gd): the entity owns its look,
## its cold-to-gold light, its prompt and its E-press (adds itself to
## "defend_sites").
static func _defend_site(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/defend_site.gd")
	if script == null:
		return null
	var site: Node3D = script.new()
	site.name = pname
	site.position = pos
	_align_radial(site, dir)
	return site


## The gold destination ring that marks where an escort walk ends. Pure
## visual (no group, no interaction): a flat torus and a soft light.
static func _errand_destination_ring(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var ring := Node3D.new()
	ring.name = pname
	ring.add_to_group("errand_destinations")
	ring.position = pos
	_align_radial(ring, dir)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.78, 0.30)
	mat.emission_enabled = true
	mat.emission = Color(0.95, 0.78, 0.30)
	mat.emission_energy_multiplier = 1.1
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.75
	var mesh := MeshInstance3D.new()
	mesh.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 1.6
	torus.outer_radius = 2.0
	torus.rings = 24
	torus.ring_segments = 8
	mesh.mesh = torus
	mesh.material_override = mat
	mesh.position = Vector3(0, 0.25, 0)
	ring.add_child(mesh)
	var light := OmniLight3D.new()
	light.name = "RingLight"
	light.light_color = Color(0.95, 0.80, 0.40)
	light.light_energy = 0.6
	light.omni_range = 5.0
	light.position = Vector3(0, 1.0, 0)
	ring.add_child(light)
	return ring


# ---- THE ANKH (core/schemas/ankh.gd, class_name Ankh) ------------------

static func _ankh(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://core/schemas/ankh.gd")
	if script == null:
		return null
	var ankh: Node3D = script.new()
	ankh.name = pname
	ankh.set("ankh_id", pname.to_snake_case() + "_" + pname)
	ankh.set("display_name", pname.replace("Village", "Village ") \
		.replace("Capitol", "Capitol "))
	ankh.set("ankh_type", 0)  # Ankh.AnkhType.SHARED: anyone binds
	ankh.position = pos
	# Radial frame: up = radial, so the shrine stands on the ground.
	_align_radial(ankh, dir)
	_glow_column(ankh, Color(0.95, 0.82, 0.30))  # the gold ankh light
	return ankh


# ---- THE MOON GATE (entities/moon_gate.gd) -----------------------------

static func _moongate(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://entities/moon_gate.gd")
	if script == null:
		return null
	var gate := Node3D.new()
	gate.name = pname
	gate.set_script(script)
	gate.set("display_name", "Moon Gate")
	gate.set("target_world", "moon")
	gate.position = pos
	_align_radial(gate, dir)
	# Round 10: the gate's stone approach -- a low paving dais and two
	# rune pylons flanking the slab (visual only; the gate law owns the
	# slab, glow and blocking body).
	_gate_approach(gate)
	# THE DRESS MERGE: the 16 approach blocks fold per material (dark, stone,
	# rune) into 3 draws before the gate enters the tree; the gate's own slab
	# and glow are built later in _ready and never touched.
	DressMerge.merge_under(gate)
	return gate


# ---- THE BOUT GATE STONES (scenes/worlds/arena_gateway.gd) -------------

## Two stone arches: the queue stones the S11 law describes. Each is
## an Area3D carrying one zone id; collision rides the gateway's own
## shape/body config (the class is an Area3D itself).
static func _bout_stones(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var script: GDScript = load("res://scenes/worlds/arena_gateway.gd")
	if script == null:
		return null
	var cluster: Node3D = Node3D.new()
	cluster.name = pname
	cluster.position = pos
	_align_radial(cluster, dir)
	var k: int = 0
	for stone in BOUT_STONES:
		var gateway: Area3D = script.new()
		gateway.name = str(stone[0])
		gateway.set("zone_id", str(stone[1]))
		gateway.set("queue_mode", true)  # S11: stones are queue doors
		# Arch local frame: 2.6 m apart along the local east axis.
		gateway.position = Vector3(float(k) * 2.6, 0.0, 0.0)
		_stone_arch(gateway, Color(stone[2]))
		cluster.add_child(gateway)
		k += 1
	# THE DRESS MERGE: each arch is ~30 unnamed stone blocks over three materials;
	# folded per material inside the named gateway, the cluster is a handful of
	# draws. The named gateways and the cluster keep their names.
	DressMerge.merge_under(cluster)
	return cluster


## The authored stone arch (plain geometry; the gateway's Area3D
## handles the trigger -- the stone is the DOOR, not a collider).
static func _stone_arch(gateway: Node3D, tint: Color) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = tint.lerp(Color(0.52, 0.50, 0.47), 0.55)
	mat.roughness = 0.85
	var cap_mat: StandardMaterial3D = StandardMaterial3D.new()
	cap_mat.albedo_color = (tint.lerp(Color(0.52, 0.50, 0.47), 0.55)).darkened(0.18)
	cap_mat.roughness = 0.9
	var rune_mat: StandardMaterial3D = _rune_mat(tint)
	for side in [-1.0, 1.0]:
		var leg: MeshInstance3D = MeshInstance3D.new()
		var leg_mesh: BoxMesh = BoxMesh.new()
		leg_mesh.size = Vector3(0.45, 3.2, 0.45)
		leg.mesh = leg_mesh
		leg.material_override = mat
		leg.position = Vector3(side * 1.05, 1.6, 0.0)
		gateway.add_child(leg)
		# Round 10: stepped plinth, two banding courses and a capital.
		_box(gateway, Vector3(side * 1.05, 0.13, 0.0), Vector3(0.9, 0.26, 0.9), cap_mat)
		_box(gateway, Vector3(side * 1.05, 0.34, 0.0), Vector3(0.62, 0.16, 0.62), cap_mat)
		_box(gateway, Vector3(side * 1.05, 1.55, 0.0), Vector3(0.52, 0.12, 0.52), cap_mat)
		_box(gateway, Vector3(side * 1.05, 2.62, 0.0), Vector3(0.52, 0.12, 0.52), cap_mat)
		_box(gateway, Vector3(side * 1.05, 2.94, 0.0), Vector3(0.64, 0.22, 0.64), cap_mat)
		# Carved rune strip on the outer face of each leg.
		_box(gateway, Vector3(side * 1.05, 1.3, 0.235), Vector3(0.14, 1.5, 0.03), rune_mat)
		_box(gateway, Vector3(side * 1.05, 1.3, -0.235), Vector3(0.14, 1.5, 0.03), rune_mat)
	var lintel: MeshInstance3D = MeshInstance3D.new()
	var lintel_mesh: BoxMesh = BoxMesh.new()
	lintel_mesh.size = Vector3(2.55, 0.5, 0.55)
	lintel.mesh = lintel_mesh
	lintel.material_override = mat
	lintel.position = Vector3(0.0, 3.35, 0.0)
	gateway.add_child(lintel)
	# Round 10: lintel capstone, keystone, tinted sigil plate and a flanking
	# rune stele behind the arch.
	_box(gateway, Vector3(0.0, 3.68, 0.0), Vector3(2.95, 0.22, 0.75), cap_mat)
	_box(gateway, Vector3(0.0, 3.88, 0.0), Vector3(1.15, 0.2, 0.6), cap_mat)
	var key := _box(gateway, Vector3(0.0, 3.5, 0.29), Vector3(0.48, 0.48, 0.06), rune_mat)
	key.rotation.z = PI * 0.25
	var key_back := _box(gateway, Vector3(0.0, 3.5, -0.29), Vector3(0.48, 0.48, 0.06), rune_mat)
	key_back.rotation.z = PI * 0.25
	_box(gateway, Vector3(-0.78, 3.38, 0.29), Vector3(0.56, 0.1, 0.03), rune_mat)
	_box(gateway, Vector3(0.78, 3.38, 0.29), Vector3(0.56, 0.1, 0.03), rune_mat)
	_box(gateway, Vector3(1.34, 0.62, -0.62), Vector3(0.42, 1.24, 0.32), mat)
	_box(gateway, Vector3(1.34, 1.3, -0.62), Vector3(0.54, 0.14, 0.42), cap_mat)
	_box(gateway, Vector3(1.34, 0.86, -0.44), Vector3(0.16, 0.6, 0.03), rune_mat)


# ---- THE CONCORD SINK SHRINE (the Sigil Vault's home) ------------------

## The pillared stand where Concord Sigils find their honest out: the
## money-hub world-building for the sink catalog (steed deeds, degree
## stakes, and the vault's own ledger all resolve through the herald
## standing beside it). Authored stone riding the Plaza frame's laws
## like the bout stones, with the sky-cyan sigil band the Concord's
## mark carries -- and a PropCollider body so the pillar stays solid.
static func _concord_shrine(pname: String, pos: Vector3, dir: Vector3) -> Node3D:
	var shrine := Node3D.new()
	shrine.name = pname
	shrine.position = pos
	_align_radial(shrine, dir)
	var stone: StandardMaterial3D = StandardMaterial3D.new()
	stone.albedo_color = Color(0.55, 0.58, 0.60)
	stone.roughness = 0.85
	# The dais: a squat seat-ring the herald's clients can gather on.
	var dais: MeshInstance3D = MeshInstance3D.new()
	var dais_mesh: CylinderMesh = CylinderMesh.new()
	dais_mesh.top_radius = 2.4
	dais_mesh.bottom_radius = 3.0
	dais_mesh.height = 0.4
	# T103: 3 m shrine dais: 16x1 (96 tris, was 768).
	dais_mesh.radial_segments = 16
	dais_mesh.rings = 1
	dais.mesh = dais_mesh
	dais.material_override = stone
	dais.position = Vector3(0, 0.2, 0)
	shrine.add_child(dais)
	var pillar: MeshInstance3D = MeshInstance3D.new()
	var pillar_mesh: CylinderMesh = CylinderMesh.new()
	pillar_mesh.top_radius = 0.42
	pillar_mesh.bottom_radius = 0.62
	pillar_mesh.height = 5.0
	# T103: 0.6 m shrine pillar: 12x1 (72 tris, was 768).
	pillar_mesh.radial_segments = 12
	pillar_mesh.rings = 1
	pillar.mesh = pillar_mesh
	pillar.material_override = stone
	pillar.position = Vector3(0, 2.7, 0)
	shrine.add_child(pillar)
	# THE SIGIL BAND (the Concord's sky-cyan mark): an emissive ring
	# crowning the pillar -- static authored light, no fake pulse.
	var band: MeshInstance3D = MeshInstance3D.new()
	var band_mesh: TorusMesh = TorusMesh.new()
	band_mesh.inner_radius = 0.52
	band_mesh.outer_radius = 0.78
	# T099: 0.5 m sigil ring: 24x10 (480 tris, was 4,096).
	band_mesh.rings = 24
	band_mesh.ring_segments = 10
	var band_mat: StandardMaterial3D = StandardMaterial3D.new()
	band_mat.albedo_color = Color(0.55, 0.85, 0.9)
	band_mat.emission_enabled = true
	band_mat.emission = Color(0.55, 0.85, 0.9)
	band_mat.emission_energy_multiplier = 1.2
	band.mesh = band_mesh
	band.material_override = band_mat
	band.position = Vector3(0, 4.9, 0)
	band.name = "SigilBand"  # torus handle (test_village_look_round10 R6)
	shrine.add_child(band)
	# Round 10: a stepped outer dais, four standing-stone ribs with cyan
	# rune strips, and a bronze collar beneath the sigil band.
	var step_mesh: MeshInstance3D = MeshInstance3D.new()
	var sm: CylinderMesh = CylinderMesh.new()
	sm.top_radius = 3.05
	sm.bottom_radius = 3.3
	sm.height = 0.22
	# T103: 3.3 m sigil step: 16x1 (96 tris, was 768).
	sm.radial_segments = 16
	sm.rings = 1
	step_mesh.mesh = sm
	step_mesh.material_override = stone
	step_mesh.position = Vector3(0, 0.11, 0)
	shrine.add_child(step_mesh)
	var rune_mat: StandardMaterial3D = StandardMaterial3D.new()
	rune_mat.albedo_color = Color(0.42, 0.74, 0.82)
	rune_mat.roughness = 0.6
	rune_mat.emission_enabled = true
	rune_mat.emission = Color(0.55, 0.85, 0.9)
	rune_mat.emission_energy_multiplier = 0.9
	for k in range(4):
		var a: float = TAU * float(k) / 4.0 + PI * 0.25
		var rx: float = cos(a) * 1.95
		var rz: float = sin(a) * 1.95
		var rib: MeshInstance3D = MeshInstance3D.new()
		var rm: BoxMesh = BoxMesh.new()
		rm.size = Vector3(0.34, 1.1, 0.26)
		rib.mesh = rm
		rib.material_override = stone
		rib.position = Vector3(rx, 0.95, rz)
		rib.rotation.y = -a + PI * 0.5
		shrine.add_child(rib)
		var plate: MeshInstance3D = MeshInstance3D.new()
		var pm: BoxMesh = BoxMesh.new()
		pm.size = Vector3(0.14, 0.74, 0.03)
		plate.mesh = pm
		plate.material_override = rune_mat
		plate.position = Vector3(rx + cos(a) * 0.14, 0.98, rz + sin(a) * 0.14)
		plate.rotation.y = -a + PI * 0.5
		shrine.add_child(plate)
	var collar: MeshInstance3D = MeshInstance3D.new()
	var cm: TorusMesh = TorusMesh.new()
	cm.inner_radius = 0.56
	cm.outer_radius = 0.78
	# T099: 0.5 m collar ring: 24x10 (480 tris, was 4,096).
	cm.rings = 24
	cm.ring_segments = 10
	collar.mesh = cm
	collar.material_override = stone
	collar.position = Vector3(0, 4.42, 0)
	collar.name = "PillarCollar"  # torus handle (test_village_look_round10 R6)
	shrine.add_child(collar)
	for k in range(6):
		var fa: float = TAU * float(k) / 6.0
		var flute: MeshInstance3D = MeshInstance3D.new()
		var fm: BoxMesh = BoxMesh.new()
		fm.size = Vector3(0.09, 3.6, 0.09)
		flute.mesh = fm
		flute.material_override = stone
		flute.position = Vector3(cos(fa) * 0.57, 2.6, sin(fa) * 0.57)
		shrine.add_child(flute)
	# The capstone: a low bronze lid over the band's base ring.
	var cap: MeshInstance3D = MeshInstance3D.new()
	var cap_mesh: CylinderMesh = CylinderMesh.new()
	cap_mesh.top_radius = 0.55
	cap_mesh.bottom_radius = 0.7
	cap_mesh.height = 0.5
	# T103: 0.6-0.7 m cap: 12x1 (72 tris, was 768).
	cap_mesh.radial_segments = 12
	cap_mesh.rings = 1
	cap.mesh = cap_mesh
	cap.material_override = stone
	cap.position = Vector3(0, 5.35, 0)
	shrine.add_child(cap)
	# A soft warm halo at the pillar's crown so the shrine reads as a
	# lit place at dusk (the harbor-light school: light marks the
	# landmark, never a beacon you fast-travel to).
	var halo: OmniLight3D = OmniLight3D.new()
	halo.light_color = Color(0.62, 0.88, 0.95)
	halo.light_energy = 1.4
	halo.omni_range = 9.0
	# Drop out of the light list past the halo's own reach (T097 idle lights).
	SkyLaw.fade_omni(halo)
	halo.position = Vector3(0, 4.6, 0)
	shrine.add_child(halo)
	# THE DRESS MERGE: the 14 stone blocks and 4 rune plates fold per material
	# (band and collar stay named torus handles) before the deferred add and
	# the collider's AABB read.
	DressMerge.merge_under(shrine)
	# THE IN-TREE COLLIDER LAW (the capitol quarters' law): attach the
	# solid body one frame later, when the prop belt is inside the
	# tree and PropCollider's AABB read can resolve transforms. The
	# deferred lambda keeps the static call off the parse-time path.
	var attach_body := func() -> void:
		PropCollider.attach(shrine)
	attach_body.call_deferred()
	return shrine


# ---- SHARED HELPERS -----------------------------------------------------

## Round 10: an emissive rune/sigil material derived from a prop's own tint.
static func _rune_mat(tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint.lerp(Color(0.92, 0.9, 0.82), 0.35)
	m.roughness = 0.55
	m.emission_enabled = true
	m.emission = tint
	m.emission_energy_multiplier = 0.75
	return m


## Round 10: a plain box mesh at a local position (visual dress helper).
static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	return mi


## Round 10: the Moon Gate's stone approach: a low paving dais and two
## flanking rune pylons. Added before the gate's own body exists, so the
## gate's blocking slab and glow law are untouched.
static func _gate_approach(gate: Node3D) -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.58, 0.60, 0.62)
	stone.roughness = 0.88
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.46, 0.48, 0.52)
	dark.roughness = 0.9
	var rune := _rune_mat(Color(0.72, 0.8, 0.98))
	_box(gate, Vector3(0, 0.07, 0.55), Vector3(2.5, 0.14, 1.2), dark)
	_box(gate, Vector3(0, 0.19, 0.42), Vector3(1.8, 0.12, 0.5), stone)
	_box(gate, Vector3(0, 0.29, 0.3), Vector3(1.2, 0.1, 0.3), stone)
	for sx in [-1.0, 1.0]:
		_box(gate, Vector3(sx * 1.62, 0.12, 0.5), Vector3(0.72, 0.24, 0.72), dark)
		_box(gate, Vector3(sx * 1.62, 0.86, 0.5), Vector3(0.42, 1.3, 0.42), stone)
		_box(gate, Vector3(sx * 1.62, 1.54, 0.5), Vector3(0.56, 0.18, 0.56), dark)
		var gem := _box(gate, Vector3(sx * 1.62, 1.78, 0.5), Vector3(0.3, 0.3, 0.3), rune)
		gem.rotation.z = PI * 0.25
		_box(gate, Vector3(sx * 1.62, 0.9, 0.72), Vector3(0.14, 0.72, 0.03), rune)
		_box(gate, Vector3(sx * 1.62, 0.9, 0.28), Vector3(0.14, 0.72, 0.03), rune)
	_box(gate, Vector3(0, 0.2, 1.08), Vector3(0.16, 0.06, 0.9), rune)
## Lay the node's basis radial-up at `dir`: up = the radial (the same
## tangent frame every authored install rides, matching
## starter_village._structure's basis law).
static func _align_radial(node: Node3D, dir: Vector3) -> void:
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var z_axis: Vector3 = east.cross(up).normalized()
	node.basis = Basis(east, up, z_axis)


## A slim glowing pillar (the ankh's light mark; the shrine's model
## stays the entity's own -- this is the authored stand it sits on).
static func _glow_column(parent: Node3D, tint: Color) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.80, 0.72, 0.50)
	mat.roughness = 0.8
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = 0.5
	var ped: MeshInstance3D = MeshInstance3D.new()
	var ped_mesh: CylinderMesh = CylinderMesh.new()
	ped_mesh.top_radius = 0.45
	ped_mesh.bottom_radius = 0.65
	ped_mesh.height = 0.5
	# T103: 0.45-0.65 m ankh pedestal: 12x1 (72 tris, was 768).
	ped_mesh.radial_segments = 12
	ped_mesh.rings = 1
	ped.mesh = ped_mesh
	ped.material_override = mat
	ped.position = Vector3(0, 0.25, 0)
	parent.add_child(ped)
	# Round 10: broad footing step, gold collar ring and four rune blocks.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.58, 0.56, 0.52)
	stone.roughness = 0.9
	var step: MeshInstance3D = MeshInstance3D.new()
	var step_mesh: CylinderMesh = CylinderMesh.new()
	step_mesh.top_radius = 0.82
	step_mesh.bottom_radius = 0.98
	step_mesh.height = 0.18
	# T103: 0.82-0.98 m ankh step: 14x1 (84 tris, was 768).
	step_mesh.radial_segments = 14
	step_mesh.rings = 1
	step.mesh = step_mesh
	step.material_override = stone
	step.position = Vector3(0, 0.09, 0)
	parent.add_child(step)
	var ring: MeshInstance3D = MeshInstance3D.new()
	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.inner_radius = 0.4
	ring_mesh.outer_radius = 0.58
	# T099: 0.4 m gold collar ring: 24x10 (480 tris, was 4,096).
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 10
	ring.mesh = ring_mesh
	ring.material_override = _rune_mat(tint)
	ring.position = Vector3(0, 0.53, 0)
	parent.add_child(ring)
	for k in range(4):
		var a: float = TAU * float(k) / 4.0 + PI * 0.25
		var blk: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(0.26, 0.22, 0.2)
		blk.mesh = bm
		blk.material_override = _rune_mat(tint)
		blk.position = Vector3(cos(a) * 0.78, 0.3, sin(a) * 0.78)
		blk.rotation.y = -a + PI * 0.5
		parent.add_child(blk)
