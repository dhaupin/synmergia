## StarterVillage -- the authored plaza PROTO (the ledger's parked
## "starter-village PROTO build": the strait content's boots-and-stalls
## village law).
##
## THREE authored laws carry the structures -- the village needs NO terrain law
## of its own:
##   - the spawn plaza is flat at exactly SPAWN_HEIGHT out to SPAWN_FLAT_ANG
##     (the retired streamer's mesh saw it), so every structure foot lands on
##     exact flat ground;
##   - the apron keeps the ring dry and owns its ground (the boot apron
##     outranks the cartway), so the road never regrades or paints under the
##     village;
##   - PropCollider.attach carries the one-law collision + climb group, the
##     same belt every other world prop rides.
##
## THE FRAME IS DATA, IN METRES. The four plaza structures used to be angular
## constants in THIS file (HALL_REACH 0.017 rad = ~340 m on the 20 km planet),
## so the hall stood 340 m from the elder who lives in it while the round-25
## seat edit put that elder 24 m from spawn. The frame now lives in
## `data/balance/village_frames.tres` (schema:
## `core/schemas/village_frame_data.gd`): one row per prop, authored as a
## BEARING plus a DISTANCE IN METRES from the spawn centre, installed by
## DataService at boot. This file keeps NO copy of the ring.
##
## A metre row is scale-honest: `distance_m` is converted to the tangent
## frame's angle with `distance_m / planet_radius`, so the same record places
## the same metres at 20 km and on a 100 m bench. A radius too small to carry
## the ring refuses each row BY NAME with its angle (see
## `VillageFrameData.MAX_LAYOUT_REACH_RAD`); the old `reach_floor` pad existed
## only because the ring was authored in angles, and is gone with them.
##
## TWO SEAT LAWS ride the build (round 27): a row whose seat falls below the
## base shell is refused by name (the 100 m bench's store lands at walk height
## -1.37 m / seat r 99.15 m), and two rows whose footprints overlap are refused
## by name (the earlier prop keeps its ground). Every row's measured seat --
## walk height, plaza height, off-flat delta, seat radius, footprint -- rides
## the `village_frames` meta whether it built or not.
##
## ALL OR NOTHING (round 30). A refused row no longer leaves a HALF-BUILT
## plaza: on the 100 m bench the store was named-refused while the hall stood
## 81 m above the plaza flat, so the village read as a hill with three sheds.
## If any row fails a seat law, the layout budget or the footprint law, the
## frame builds NOTHING and the report opens with one whole-frame refusal that
## names the first failure plus both numbers a designer needs: the planet's
## plaza flat width (`SPAWN_FLAT_FULL_ANG * radius`) and the ring's widest
## authored row. A ring wider than the paving is a hillside, not a plaza. The
## harbor is not a row and still rides its own anchor law.
##
## HarborDock is NOT a row: it rides its own anchor law (`harbor_frame()`)
## down the authored cove bearing, on the dry strand of the cove shelf
## (TerrainGen's COVE_* law), and its pier walks seaward across the real
## waterline. (`TerrainGen.village_harbor_dir` is a different place: the
## mainland ferry landing on the strait the cart road crosses to.)
##
## Placement is the gateway's own frame: tangent bearings around SPAWN_CENTER,
## each dir lifted to planet_radius + tile lift + walk_surface_h (the plaza's
## exact 9 m).
##
## RefCounted builder (static build()), no autoload, no class_name.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
## The record's schema, not the class_name global: this file is const-preloaded
## by script-mode probes, which must resolve without the class registry.
const FrameData = preload("res://core/schemas/village_frame_data.gd")


## Build the village under `parent` (globe_world's world_root):
## planet_radius + the retired streamer's tile lift + the walk law answer the
## lift for each structure's dir; walk provider must be the retired streamer's
## walk_surface_h Callable (law-consistent ground under every boot).
##
## The authored frame report rides on the returned node as the
## `village_frames` meta: {built: [prop_name], refused: ["<prop>: <reason>"]}.
## A missing or malformed record refuses every plaza structure BY NAME (the
## harbor still builds -- it owns its own anchor law), never a remembered ring.
static func build(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable) -> Node3D:
	var village := Node3D.new()
	village.name = "StarterVillage"
	parent.add_child(village)

	var report: Dictionary = _build_authored_frame(village, planet_radius,
		surface_lift, walk_surface_h)
	_build_harbor(village, planet_radius, surface_lift, walk_surface_h)
	if not (report.get("built", []) as Array).is_empty():
		_build_fill(village, planet_radius, surface_lift, walk_surface_h)
	# THE DRESS MERGE: every structure is ~70-350 unnamed boxes, prisms and tori
	# sharing a handful of palette materials. Folded per material (DressMerge) a
	# structure is a dozen draws: the iron rings, rope coils, davit sheave and
	# awning valance drops carry no names, so they fold into their material's draw
	# too and the look gates count dress WEIGHT per material. Runs after every
	# collider attaches: a node with children (a structure root, a PropBody) is
	# never folded.
	DressMerge.merge_under(village)
	for refused in (report["refused"] as Array):
		push_warning("StarterVillage: %s" % str(refused))
	village.set_meta("village_frames", report)
	_log_build(report)
	return village


## The one sentence a boot log says about the frame. Before this, the builder
## spoke ONLY through push_warning, so a reader of a boot log could not tell a
## plaza that stood from a frame that refused WHOLE -- round 35 spent three
## frames trying to answer "is the village drawn?" because the success case was
## silent. A success names the structures that stand; a refusal names the first
## sentence and the count, and an empty report names the missing reason instead
## of inventing one.
static func build_line(report: Dictionary) -> String:
	var built: Array = report.get("built", [])
	if not built.is_empty():
		return "starter village built %d structure(s): %s" % [built.size(), ", ".join(PackedStringArray(built))]
	var refused: Array = report.get("refused", [])
	if refused.is_empty():
		return "starter village built NOTHING: the report names no reason"
	return "starter village built NOTHING (%d row(s) refused): %s" % [refused.size(), str(refused[0])]


## Route that sentence to the boot log once. Static and tree-safe: the builder
## runs before any scene owns a logger, so a missing GameLog is a quiet no-op
## (the meta still carries the report for a probe).
static func _log_build(report: Dictionary) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog"))
	if gl == null:
		return
	var line: String = build_line(report)
	if (report.get("built", []) as Array).is_empty():
		if gl.has_method("warn"):
			gl.warn(line)
	else:
		if gl.has_method("info"):
			gl.info(line)


## The four authored plaza rows -> four structures. Each row is one decision:
## a missing record costs all four (there is no remembered ring), a missing row
## costs that prop, and a distance past the radius's layout budget costs that
## row. Every refusal is a sentence a log reader can act on.
##
## THE SEAT LAW (round 27): a row whose seat falls BELOW the base shell
## (`surface_lift + walk_h < 0`) is refused by name -- a structure cannot stand
## under the world. The 100 m bench proves the case: its terrain field is
## absolute metres, so the 60 m store row lands at walk height -1.37 m and a
## seat radius of 99.15 m on a 100 m globe. The row is refused, not clamped,
## and the rows that stay above the shell still build.
##
## The report also carries every row's measured seat (`seats`): walk height,
## plaza height, off-flat delta, seat radius, footprint and whether it built.
## The deltas are REPORTED, not gated: a small globe whose terrain does not
## carry the plaza flat still seats the rows that stay above the shell, and the
## numbers say how far off the flat they are.
##
## THE FOOTPRINT LAW: two props whose centres stand closer than the sum of
## their authored half-extents overlap. The earlier prop in `PROPS` order keeps
## its ground; the later one is refused by name with the pair and the shortfall.
static func _build_authored_frame(village: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> Dictionary:
	var report := {"built": [], "refused": [], "seats": [], "closest_pair_m": -1.0}
	var record = FrameData.current()
	if record == null:
		report["refused"].append(
			"plaza frame refused: no '%s' record is installed (data/balance/village_frames.tres); the frame is data, never a constant"
			% FrameData.DATA_ID)
		return report
	if planet_radius <= 0.0:
		report["refused"].append(
			"plaza frame refused: planet_radius %s is not a distance" % str(planet_radius))
		return report
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var seats: Array = report["seats"]
	var plaza_h: float = float(walk_surface_h.call(spawn))
	# 1. Every row: budget, direction, seat numbers. A row refused here never
	#    reaches the footprint pass.
	var placed: Array = []
	for prop_name in FrameData.PROPS:
		var row: Dictionary = record.row_for(prop_name)
		if row.is_empty():
			report["refused"].append("%s: the record authors no row for this prop" % prop_name)
			continue
		var distance_m: float = float(row.get("distance_m", 0.0))
		var reach: float = distance_m / planet_radius
		if reach > FrameData.MAX_LAYOUT_REACH_RAD:
			report["refused"].append(
				"%s: %.1f m is %.3f rad on a %.0f m planet, past the %.2f rad layout budget"
				% [prop_name, distance_m, reach, planet_radius, FrameData.MAX_LAYOUT_REACH_RAD])
			continue
		var dir: Vector3 = _dir_for(spawn, east, north,
			float(row.get("bearing_deg", 0.0)), reach)
		var walk_h: float = float(walk_surface_h.call(dir))
		var footprint: float = float(row.get("footprint_m", 0.0))
		var seat := {
			"prop_name": prop_name,
			"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"distance_m": distance_m,
			"footprint_m": footprint,
			"walk_h": walk_h,
			"plaza_h": plaza_h,
			"off_flat_m": walk_h - plaza_h,
			"seat_r": planet_radius + surface_lift + walk_h,
			"built": false,
		}
		seats.append(seat)
		if surface_lift + walk_h < 0.0:
			report["refused"].append(
				"%s: seats at r %.2f m, below the base shell (walk height %.2f m on a %.0f m planet); a structure cannot stand under the world"
				% [prop_name, float(seat["seat_r"]), walk_h, planet_radius])
			continue
		placed.append({"prop_name": prop_name, "dir": dir, "footprint": footprint, "seat": seat})
	# 2. Footprint clearance: the earlier prop keeps its ground, the later one is
	#    refused by name -- never shuffled, never shrunk.
	var accepted: Array = []
	for candidate in placed:
		var clash: Dictionary = {}
		for taken in accepted:
			var centres := _arc_m(Vector3(candidate["dir"]), Vector3(taken["dir"]), planet_radius)
			var short := centres - float(candidate["footprint"]) - float(taken["footprint"])
			if short < 0.0:
				clash = {"other": taken, "centres": centres, "short": short}
				break
		if clash.is_empty():
			accepted.append(candidate)
			continue
		var other: Dictionary = clash["other"]
		report["refused"].append(
			"%s: footprint %.1f m overlaps %s's %.1f m (centres %.2f m apart, %.2f m short)"
			% [str(candidate["prop_name"]), float(candidate["footprint"]),
				str(other["prop_name"]), float(other["footprint"]),
				float(clash["centres"]), -float(clash["short"])])
	# 3. ALL OR NOTHING. A row that failed a law does not leave a half-built
	#    plaza: the frame refuses WHOLE and the report opens with one sentence
	#    naming the first failure plus the flat width and the ring's reach.
	if not (report["refused"] as Array).is_empty():
		_refuse_whole(report, planet_radius)
		return report
	# 4. Build what passed both laws; the closest accepted pair is the margin the
	#    ring actually has left.
	var built: Array = report["built"]
	for entry in accepted:
		_structure(village, Vector3(entry["dir"]), planet_radius, surface_lift,
			walk_surface_h, str(entry["prop_name"]))
		(entry["seat"] as Dictionary)["built"] = true
		built.append(str(entry["prop_name"]))
	var closest: float = -1.0
	for i in accepted.size():
		for j in range(i + 1, accepted.size()):
			var centres := _arc_m(Vector3(accepted[i]["dir"]), Vector3(accepted[j]["dir"]), planet_radius)
			var room := centres - float(accepted[i]["footprint"]) - float(accepted[j]["footprint"])
			if closest < 0.0 or room < closest:
				closest = room
	report["closest_pair_m"] = closest
	return report


## The whole-frame refusal: no row builds and the report says why in one
## sentence, with the planet's plaza flat and the ring's widest row. The
## per-row refusals stay behind it -- they name each failure, and this names
## the consequence.
static func _refuse_whole(report: Dictionary, planet_radius: float) -> void:
	var refused: Array = report["refused"]
	var failed: int = refused.size()
	# The record owns the authored ring; the seats only exist for rows that got
	# as far as a direction (a past-budget row never appends one), so read the
	# reach from the record and keep seats as the fallback.
	var widest := 0.0
	var record = FrameData.current()
	if record != null:
		for prop_name in FrameData.PROPS:
			widest = maxf(widest, float(record.row_for(prop_name).get("distance_m", 0.0)))
	for seat in (report["seats"] as Array):
		widest = maxf(widest, float((seat as Dictionary).get("distance_m", 0.0)))
	var first := "unknown" if refused.is_empty() else str(refused[0])
	var flat_m: float = TerrainGen.plaza_flat_full_ang() * planet_radius
	refused.insert(0,
		"plaza frame refused WHOLE on a %.0f m planet: %d of %d rows cannot stand, so nothing is built (the plaza is all-or-nothing; the harbor still rides its own anchor law). First failure: %s. This planet's plaza flat is %.2f m wide (plaza_flat_full_ang %.4f rad) and the ring's widest authored row is %.1f m; a ring wider than the paving is a hillside, not a plaza."
		% [planet_radius, failed, FrameData.PROPS.size(), first, flat_m,
			TerrainGen.plaza_flat_full_ang(), widest])


## The ground arc in metres between two surface directions at `radius`.
static func _arc_m(a: Vector3, b: Vector3, radius: float) -> float:
	return a.normalized().angle_to(b.normalized()) * radius


## THE HARBOR DOCK: the village landing on the authored cove bearing
## (TerrainGen.COVE_BEARING_DEG -- the starter coast the plaza overlooks),
## at HARBOR_REACH_RAD: on the dry cove strand (sea + COVE_STRAND_LIFT),
## outside the plaza flat and the capitol bench. The pier walks seaward
## from the shed across the real waterline (TerrainGen.cove_waterline_ang)
## to a head over the shallow bay. HARBOR_SIDE_DEG steps the landing ~45 m
## to the side of the capitol pier (TerrainGen.pier_head_dir) so the shed
## and its pier stand beside the ferry pier, never on top of it. The dock
## is NOT a frame row: it rides the coast law, and it survives a refused
## plaza frame.
const HARBOR_REACH_RAD: float = 0.0586
const HARBOR_SIDE_DEG: float = 2.2


## The harbor pier's length in metres from the shed root to its head (the
## gate reads this with `harbor_frame()` to prove the waterline is inside it).
static func harbor_pier_end_z() -> float:
	return 35.1

## The authored harbor seat, as data a gate can read: bearing on the cove
## and reach from spawn. One owner for the builder and the tests.
static func harbor_frame() -> Dictionary:
	return {"bearing_deg": float(TerrainGen.COVE_BEARING_DEG) + HARBOR_SIDE_DEG,
		"reach_rad": HARBOR_REACH_RAD}

static func _build_harbor(village: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> void:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var frame: Dictionary = harbor_frame()
	var bearing: float = float(frame["bearing_deg"])
	var reach: float = float(frame["reach_rad"])
	var harbor_dir: Vector3 = TerrainGen.cove_bearing_dir(bearing, reach)
	# The seaward tangent: the great-circle step away from spawn along the
	# harbor bearing, so the pier points down the shelf into the water.
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var rad: float = deg_to_rad(bearing)
	var bearing_tangent: Vector3 = (east * cos(rad) + north * sin(rad)).normalized()
	var seaward: Vector3 = (-spawn * sin(reach) + bearing_tangent * cos(reach)).normalized()
	_structure(village, harbor_dir, planet_radius, surface_lift,
		walk_surface_h, "HarborDock", seaward)


## THE VILLAGE'S OWN FILL (round 39). Why it exists: the world's ambient is
## the sky's (SkyLaw owns it) and at day it reads on horizontal ground, but a
## VERTICAL wall that faces away from the sun received almost nothing -- real
## 800x450 frames showed the hall and forge as near-black cutouts while the
## grass, the roofs' sun-side slopes and the window strips were lit. That is a
## lighting gap the village can answer for itself without touching the
## world's ambient or inventing a second sun: one soft, shadowless omni at the
## plaza's own seat, low energy, sky-tinted, ranged to the frame's widest row.
## Every number lives here, and `fill_spec()` is the one reader a gate uses.
const FILL_ENERGY: float = 0.35
const FILL_RANGE_M: float = 70.0
const FILL_HEIGHT_M: float = 8.0
const FILL_ATTENUATION: float = 1.0
const FILL_COLOR: Color = Color(0.72, 0.80, 0.95)


## THE FILL IS A DAYLIGHT BOUNCE (round 41). It was built once at FILL_ENERGY
## and never asked the sky, so it kept burning at night: a 0.35 omni over the
## plaza washed out the moon fill and the player's lamp, and the village read
## as day at midnight. The energy is now a pure function of the sky phase --
## exactly FILL_ENERGY at high day, exactly 0.0 at deep night -- so a gate can
## read both ends without a renderer, and `globe_world` pushes the same law
## every frame so the plaza dims through dusk instead of freezing at boot.
static func fill_energy(phase: float) -> float:
	return FILL_ENERGY * SkyLaw.day_factor(phase)


## The sky phase the fill is built at: the SAME epoch SkySun, SkyMoon and
## SignService read (one clock). No clock answers -> the fill is built DARK and
## says so: guessing "day" is exactly how it burned at night before.
static func _sky_phase() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	var svc: Node = tree.root.get_node_or_null(NodePath("SignService")) if tree != null and tree.root != null else null
	if svc == null or not svc.has_method("sky_epoch_days"):
		push_warning("StarterVillage: no sky clock -- the plaza fill is built dark")
		return 0.0
	return fposmod(float(svc.sky_epoch_days()), 1.0)


## What the fill is, as data a gate can assert without a renderer.
static func fill_spec() -> Dictionary:
	return {
		"name": "VillageFill",
		"energy": FILL_ENERGY,
		"range_m": FILL_RANGE_M,
		"height_m": FILL_HEIGHT_M,
		"attenuation": FILL_ATTENUATION,
		"color": FILL_COLOR,
	}


## The plaza fill: ONE shadowless omni over the spawn seat, sized by the frame's
## own widest row (FILL_RANGE_M covers the 60 m store row with headroom). A
## village that built nothing gets no light -- a dark plaza is already named by
## `build_line()`, and a lamp over an empty ring would hide that refusal.
static func _build_fill(village: Node3D, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable) -> OmniLight3D:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var ground: float = surface_lift + float(walk_surface_h.call(spawn))
	var base := maxf(0.0, planet_radius + ground)
	var fill := OmniLight3D.new()
	fill.name = "VillageFill"
	fill.light_color = FILL_COLOR
	# The sky's own day weight, not the authored constant: a village built at
	# night must not light itself like noon.
	fill.light_energy = fill_energy(_sky_phase())
	fill.omni_range = FILL_RANGE_M
	fill.omni_attenuation = FILL_ATTENUATION
	# A fill is not a shadow caster: one extra shadow pass per frame buys
	# nothing a soft upward bounce should show.
	fill.shadow_enabled = false
	# The plaza fill fades out past its own 70 m reach instead of staying in
	# the clustered light list across the whole globe (T097 idle lights).
	SkyLaw.fade_omni(fill)
	# A fill built at deep night (energy 0) starts parked, not visible at 0.0.
	fill.visible = fill.light_energy > 0.0
	fill.position = spawn * base + spawn * FILL_HEIGHT_M
	village.add_child(fill)
	return fill


## An EXACT great-circle step: the arc from spawn is `reach_rad` radians at
## every planet scale. The old tangent-offset form made the step atan(reach)
## instead -- invisible at 0.002 rad, but 6 m short at a 100 m bench -- which is
## exactly the drift a metres-authored frame must not have.
static func _dir_for(spawn: Vector3, east: Vector3, north: Vector3,
		bearing_deg: float, reach_rad: float) -> Vector3:
	var rad := deg_to_rad(bearing_deg)
	var tangent: Vector3 = (east * cos(rad) + north * sin(rad)).normalized()
	return (spawn * cos(reach_rad) + tangent * sin(reach_rad)).normalized()


static func _structure(village: Node3D, dir: Vector3, planet_radius: float,
		surface_lift: float, walk_surface_h: Callable, prop_name: String,
		front_tangent: Vector3 = Vector3.ZERO) -> void:
	var lift: float = surface_lift + float(walk_surface_h.call(dir))
	var root := Node3D.new()
	root.name = prop_name
	root.position = dir * (planet_radius + lift)
	# Align the structure's up with the ground normal (radial); the
	# tangent stays east-aligned so authored shapes read the same
	# at any planet scale. A structure with its own front (the harbor
	# wharf, whose pier aims at the sea) passes that front tangent.
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var z_axis: Vector3 = east.cross(up).normalized()
	if front_tangent.length_squared() > 0.000001:
		z_axis = (front_tangent - up * front_tangent.dot(up)).normalized()
		east = up.cross(z_axis).normalized()
	root.basis = Basis(east, up, z_axis)
	village.add_child(root)
	_build_parts(root, prop_name)
	PropCollider.attach(root)


## The authored structures. Every part stays inside the row's authored
## footprint (village_frames.tres) and inside the same palette family, so the
## seat, footprint and collider laws are unchanged while each building reads
## as architecture instead of a box: plinths, timber frames, framed doors,
## warm-lit windows, overhanging eaves, chimneys, striped canvas and goods.
static func _build_parts(root: Node3D, prop_name: String) -> void:
	match prop_name:
		"VillageHall":
			_build_hall(root)
		"ForgeStall":
			_build_forge(root)
		"WaySignpost":
			_build_signpost(root)
		"GeneralStore":
			_build_store(root)
		"HarborDock":
			_build_harbor_dock(root)
		_:
			pass


## The elder's hall: stone plinth, timber-framed stucco walls, a framed door
## with a stone step, warm-lit windows, a gabled roof with overhanging eaves
## and a ridge beam, and a stone chimney.
static func _build_hall(root: Node3D) -> void:
	_box(root, Vector3(0, 0.15, 0), Vector3(6.4, 0.3, 5.4), _STONE)
	_box(root, Vector3(0, 1.75, 0), Vector3(6.0, 3.0, 5.0), _STUCCO)
	# Timber frame: corner posts, sill beam and belt beam.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, Vector3(sx * 2.95, 1.75, sz * 2.45), Vector3(0.22, 3.0, 0.22), _TIMBER)
	_box(root, Vector3(0, 3.22, 0), Vector3(6.2, 0.18, 5.2), _TIMBER)
	_box(root, Vector3(0, 1.62, 0), Vector3(6.06, 0.12, 5.06), _TIMBER)
	# Gabled roof with overhanging eaves, bargeboards and a ridge beam.
	_box(root, Vector3(0, 3.36, 0), Vector3(7.2, 0.14, 6.2), _TIMBER)
	_prism(root, Vector3(0, 4.2, 0), Vector3(7.2, 2.2, 6.2), _ROOF)
	_box(root, Vector3(0, 5.28, 0), Vector3(0.24, 0.18, 6.3), _TIMBER)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			var bb := _box(root, Vector3(sx * 1.8, 4.2, sz * 3.12), Vector3(4.3, 0.18, 0.14), _TIMBER)
			bb.rotation.z = -sx * 0.5486
	# Gable attic window and stone chimney.
	_window(root, Vector3(0, 4.25, 3.12), Vector3(0.72, 0.72, 0.1), Vector3(0, 0, 1))
	_box(root, Vector3(1.9, 5.0, -1.2), Vector3(0.6, 1.6, 0.6), _STONE)
	_box(root, Vector3(1.9, 5.86, -1.2), Vector3(0.76, 0.16, 0.76), _STONE)
	# Front door: plank slab, jambs, lintel, iron handle and stone step.
	_box(root, Vector3(0, 1.25, 2.53), Vector3(1.1, 1.9, 0.14), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(sx * 0.68, 1.3, 2.56), Vector3(0.16, 2.1, 0.2), _TIMBER)
	_box(root, Vector3(0, 2.38, 2.56), Vector3(1.52, 0.18, 0.22), _TIMBER)
	_box(root, Vector3(0.32, 1.2, 2.62), Vector3(0.07, 0.22, 0.06), _IRON)
	_box(root, Vector3(0, 0.1, 2.95), Vector3(1.8, 0.2, 0.6), _STONE)
	# Wall lantern beside the door.
	_box(root, Vector3(-1.0, 2.42, 2.66), Vector3(0.06, 0.06, 0.3), _IRON)
	_box(root, Vector3(-1.0, 2.22, 2.84), Vector3(0.16, 0.24, 0.16), _LAMP)
	_box(root, Vector3(-1.0, 2.36, 2.84), Vector3(0.24, 0.05, 0.24), _IRON)
	# Warm-lit windows: front pair with shutters and flower boxes, plus sides.
	for sx in [-1.0, 1.0]:
		_window(root, Vector3(sx * 1.9, 1.95, 2.52), Vector3(1.1, 1.2, 0.1), Vector3(0, 0, 1))
		_box(root, Vector3(sx * 2.66, 1.95, 2.56), Vector3(0.34, 1.26, 0.08), _SHUTTER)
		_box(root, Vector3(sx * 1.9, 1.26, 2.66), Vector3(1.1, 0.16, 0.24), _TIMBER)
		_box(root, Vector3(sx * 1.9, 1.38, 2.66), Vector3(1.02, 0.12, 0.2), _LEAF)
		for k in [-1.0, 0.0, 1.0]:
			_box(root, Vector3(sx * 1.9 + k * 0.32, 1.47, 2.68), Vector3(0.12, 0.12, 0.12), _BLOOM)
	_window(root, Vector3(-3.02, 1.95, 0), Vector3(0.1, 1.1, 1.1), Vector3(-1, 0, 0))
	_window(root, Vector3(3.02, 1.95, 0), Vector3(0.1, 1.1, 1.1), Vector3(1, 0, 0))
	# ---- Round 10 architectural dress (visual only; inside the existing body) -
	# Alternating stone quoins up the four wall corners.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for k in range(4):
				var qw: float = 0.46 if k % 2 == 0 else 0.3
				_box(root, Vector3(sx * 3.0, 0.56 + float(k) * 0.62, sz * 2.5),
					Vector3(qw, 0.34, 0.26), _STONE)
	# Shingle courses, ridge cresting and eave rafter tails on the roof.
	_shingle_rows(root, 0.0, 0.0, 5.3, 3.12, 3.6, 3.08, 0.5486, 6, _ROOF, _ROOF_TRIM)
	_ridge_tiles(root, 0.0, 5.39, 0.0, [-2.4, -1.2, 0.0, 1.2, 2.4], _ROOF_TRIM)
	for sx in [-1.0, 1.0]:
		for z in [-2.3, -1.15, 0.0, 1.15, 2.3]:
			_box(root, Vector3(sx * 3.26, 3.24, z), Vector3(0.6, 0.1, 0.14), _TIMBER)
	# Gable tie beams and diagonal braces on both ends (rear gets its own attic
	# window so the hall reads dressed from the plaza ring and the back lane).
	for gz in [-3.11, 3.13]:
		_box(root, Vector3(0, 3.55, gz), Vector3(5.9, 0.14, 0.09), _TIMBER)
		for sx in [-1.0, 1.0]:
			_span(root, Vector3(sx * 2.35, 3.58, gz), Vector3(sx * 0.56, 4.88, gz), 0.085, _TIMBER)
	_window(root, Vector3(0, 4.25, -3.11), Vector3(0.72, 0.72, 0.1), Vector3(0, 0, -1))
	# Chimney courses, soot band and flue mouth.
	_box(root, Vector3(1.9, 4.42, -1.2), Vector3(0.72, 0.1, 0.72), _STONE)
	_box(root, Vector3(1.9, 5.12, -1.2), Vector3(0.68, 0.12, 0.68), _SOOT)
	_box(root, Vector3(1.9, 5.91, -1.2), Vector3(0.36, 0.06, 0.36), _COAL)
	# Front door ironwork (plank seams, hinge straps, ring pull) and threshold.
	_door_ironwork(root, 0.0, 1.25, 2.53, 1.1, 1.9, 0.09)
	# Bronze hall emblem over the lintel.
	_box(root, Vector3(0, 2.72, 2.62), Vector3(0.52, 0.36, 0.06), _TIMBER)
	_prism(root, Vector3(0, 2.72, 2.66), Vector3(0.24, 0.26, 0.05), _BRONZE)
	# Matching lantern on the right of the door.
	_box(root, Vector3(1.0, 2.42, 2.66), Vector3(0.06, 0.06, 0.3), _IRON)
	_box(root, Vector3(1.0, 2.22, 2.84), Vector3(0.16, 0.24, 0.16), _LAMP)
	_box(root, Vector3(1.0, 2.36, 2.84), Vector3(0.24, 0.05, 0.24), _IRON)
	# Side-window shutters and sill boxes.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 0.0, 1.0]:
			if sz != 0.0:
				_box(root, Vector3(sx * 3.06, 1.95, sz * 0.78), Vector3(0.08, 1.26, 0.32), _SHUTTER)
		_box(root, Vector3(sx * 3.1, 1.32, 0), Vector3(0.22, 0.16, 1.14), _TIMBER)
		_box(root, Vector3(sx * 3.1, 1.44, 0), Vector3(0.18, 0.12, 1.06), _LEAF)
		for zz in [-0.34, 0.0, 0.34]:
			_box(root, Vector3(sx * 3.1, 1.53, zz), Vector3(0.14, 0.12, 0.14), _BLOOM)
	# A bench under the right-hand window, with a rain barrel and planter left.
	_box(root, Vector3(2.45, 0.52, 2.74), Vector3(1.15, 0.1, 0.4), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(2.45 + sx * 0.45, 0.26, 2.74), Vector3(0.12, 0.52, 0.34), _TIMBER)
	_box(root, Vector3(2.45, 0.86, 2.92), Vector3(1.15, 0.28, 0.06), _TIMBER)
	_barrel(root, Vector3(-2.62, 0.34, 2.7), 0.24, 0.68)
	_pot(root, Vector3(-2.2, 0.16, 2.72), 0.2, 0.32)
	_box(root, Vector3(-2.2, 0.4, 2.72), Vector3(0.28, 0.16, 0.28), _LEAF)
	_box(root, Vector3(-2.14, 0.51, 2.68), Vector3(0.1, 0.1, 0.1), _BLOOM)
	_box(root, Vector3(-2.26, 0.5, 2.76), Vector3(0.09, 0.09, 0.09), _BLOOM)


## The forge: stone plinth and body, timber posts, a gabled roof with eaves,
## a stone chimney/hood, an iron-framed ember mouth with grate bars, and the
## anvil on its stump plus a quench barrel out front.
static func _build_forge(root: Node3D) -> void:
	_box(root, Vector3(0, 0.12, 0), Vector3(3.9, 0.24, 3.4), _STONE)
	_box(root, Vector3(0, 1.25, 0), Vector3(3.5, 2.3, 3.0), _STONE)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, Vector3(sx * 1.66, 1.3, sz * 1.41), Vector3(0.18, 2.4, 0.18), _TIMBER)
	_box(root, Vector3(0, 2.46, 0), Vector3(4.3, 0.12, 3.7), _TIMBER)
	_prism(root, Vector3(0, 3.0, 0), Vector3(4.2, 1.6, 3.6), _ROOF)
	_box(root, Vector3(0, 3.82, 0), Vector3(0.2, 0.14, 3.7), _TIMBER)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			var bb := _box(root, Vector3(sx * 1.05, 3.0, sz * 1.82), Vector3(2.7, 0.14, 0.12), _TIMBER)
			bb.rotation.z = -sx * 0.651
	# Stone chimney/hood over the forge fire with a soot band.
	_box(root, Vector3(0.9, 3.4, -0.8), Vector3(0.7, 2.0, 0.7), _STONE)
	_box(root, Vector3(0.9, 2.5, -0.8), Vector3(0.74, 0.34, 0.74), _SOOT)
	_box(root, Vector3(0.9, 4.46, -0.8), Vector3(0.86, 0.14, 0.86), _STONE)
	# Ember mouth: stone arch frame, iron surround, glowing coals, grate.
	_box(root, Vector3(0, 1.72, 1.54), Vector3(1.9, 0.24, 0.18), _STONE)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(sx * 0.86, 1.08, 1.54), Vector3(0.24, 1.24, 0.16), _STONE)
	_box(root, Vector3(0, 1.0, 1.52), Vector3(1.5, 1.1, 0.1), _IRON)
	_box(root, Vector3(0, 1.02, 1.56), Vector3(1.26, 0.88, 0.08), _EMBER)
	for y in [1.24, 0.84]:
		_box(root, Vector3(0, y, 1.62), Vector3(1.26, 0.06, 0.05), _IRON)
	for x in [-0.4, 0.4]:
		_box(root, Vector3(x, 1.04, 1.62), Vector3(0.05, 0.84, 0.05), _IRON)
	var fire := OmniLight3D.new()
	fire.name = "ForgeGlow"
	fire.light_color = Color(1.0, 0.56, 0.24)
	fire.light_energy = 1.0
	fire.omni_range = 5.5
	fire.omni_attenuation = 1.4
	fire.shadow_enabled = false
	SkyLaw.fade_omni(fire)
	fire.position = Vector3(0, 1.05, 2.0)
	root.add_child(fire)
	# Tool rack on the front wall (left of the ember mouth).
	_box(root, Vector3(-1.3, 1.78, 1.53), Vector3(0.66, 0.07, 0.07), _TIMBER)
	_box(root, Vector3(-1.45, 1.46, 1.53), Vector3(0.08, 0.5, 0.05), _IRON)
	_box(root, Vector3(-1.2, 1.42, 1.53), Vector3(0.11, 0.42, 0.05), _IRON)
	_box(root, Vector3(-1.32, 1.16, 1.53), Vector3(0.34, 0.08, 0.05), _IRON)
	# Anvil on a stump and a quench barrel out front.
	_box(root, Vector3(-0.6, 0.2, 1.86), Vector3(0.6, 0.4, 0.8), _TIMBER)
	_anvil(root, Vector3(-0.6, 0.55, 1.86))
	_barrel(root, Vector3(1.05, 0.35, 1.86), 0.28, 0.7)
	# Stacked firewood beside the wall.
	_log(root, Vector3(-2.0, 0.18, 0.25), 0.14, 0.7)
	_log(root, Vector3(-2.0, 0.18, 0.6), 0.14, 0.7)
	_log(root, Vector3(-2.0, 0.44, 0.42), 0.14, 0.7)
	# ---- Round 10 forge dress (visual only; inside the existing body) --------
	# Shingle courses and ridge cresting on the forge roof.
	_shingle_rows(root, 0.0, 0.0, 3.8, 2.23, 2.1, 1.78, 0.651, 4, _ROOF, _ROOF_TRIM)
	_ridge_tiles(root, 0.0, 3.86, 0.0, [-1.1, 0.0, 1.1], _ROOF_TRIM)
	# Timber knee braces under the eaves at the four posts.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_span(root, Vector3(sx * 1.62, 1.78, sz * 1.46),
				Vector3(sx * 1.16, 2.4, sz * 1.46), 0.08, _TIMBER)
	# Chimney bands and flue mouth.
	_box(root, Vector3(0.9, 3.22, -0.8), Vector3(0.78, 0.11, 0.78), _SOOT)
	_box(root, Vector3(0.9, 3.95, -0.8), Vector3(0.78, 0.11, 0.78), _STONE)
	_box(root, Vector3(0.9, 4.5, -0.8), Vector3(0.44, 0.06, 0.44), _COAL)
	# Bronze crest over the ember arch.
	_box(root, Vector3(0, 2.12, 1.53), Vector3(0.4, 0.26, 0.06), _TIMBER)
	_prism(root, Vector3(0, 2.12, 1.57), Vector3(0.2, 0.2, 0.04), _BRONZE)
	# Side-wall tool rail with three hanging iron rings.
	_box(root, Vector3(1.78, 1.78, 0.2), Vector3(0.06, 0.08, 1.2), _TIMBER)
	for rz in [-0.25, 0.2, 0.65]:
		_iron_ring(root, Vector3(1.84, 1.62, rz), 0.12, Vector3(1, 0, 0))
	# Quench trough with its water sheet, and a bellows by the ember mouth.
	_box(root, Vector3(1.76, 0.08, 1.86), Vector3(0.68, 0.12, 0.46), _STONE)
	_box(root, Vector3(1.76, 0.24, 1.86), Vector3(0.62, 0.44, 0.4), _TIMBER)
	_box(root, Vector3(1.76, 0.47, 1.86), Vector3(0.5, 0.04, 0.3), _TROUGH)
	_box(root, Vector3(-1.25, 0.32, 1.28), Vector3(0.5, 0.16, 0.72), _TIMBER)
	var bel := _box(root, Vector3(-1.25, 0.5, 1.28), Vector3(0.5, 0.08, 0.72), _TIMBER)
	bel.rotation.x = -0.22
	_box(root, Vector3(-1.5, 0.42, 1.28), Vector3(0.06, 0.26, 0.68), _TIMBER)
	_box(root, Vector3(-1.0, 0.42, 1.28), Vector3(0.06, 0.26, 0.68), _TIMBER)
	_box(root, Vector3(-0.88, 0.4, 1.54), Vector3(0.3, 0.07, 0.08), _IRON)
	# Coal heap at the forge front and a grindstone on its timber stand.
	for c in [[1.42, 0.11, 1.62, 0.3], [1.66, 0.09, 1.44, -0.35], [1.5, 0.24, 1.46, 0.7]]:
		var coal := _box(root, Vector3(float(c[0]), float(c[1]), float(c[2])),
			Vector3(0.28, 0.2, 0.26), _COAL)
		coal.rotation.y = float(c[3])
	var gsw := MeshInstance3D.new()
	var gsm := CylinderMesh.new()
	gsm.top_radius = 0.34
	gsm.bottom_radius = 0.34
	gsm.height = 0.14
	# T100: 0.34 m grindstone: 12x1 (72 tris, was 768).
	gsm.radial_segments = 12
	gsm.rings = 1
	gsw.mesh = gsm
	gsw.material_override = _STONE
	gsw.layers = BodyFinish.BODY_LAYER
	gsw.position = Vector3(1.86, 0.64, 0.32)
	gsw.rotation.z = PI * 0.5
	root.add_child(gsw)
	_box(root, Vector3(1.86, 0.2, 0.32), Vector3(0.44, 0.4, 0.44), _TIMBER)
	_box(root, Vector3(1.86, 0.68, 0.7), Vector3(0.05, 0.05, 0.22), _IRON)
	# Iron bands on the anvil stump.
	_box(root, Vector3(-0.6, 0.08, 1.86), Vector3(0.63, 0.06, 0.83), _IRON)
	_box(root, Vector3(-0.6, 0.32, 1.86), Vector3(0.63, 0.06, 0.83), _IRON)


## The way signpost: stone base, timber pole with a cap, two boards and a
## third angled board.
static func _build_signpost(root: Node3D) -> void:
	_box(root, Vector3(0, 0.1, 0), Vector3(0.5, 0.2, 0.5), _STONE)
	_pole(root)
	_box(root, Vector3(0, 2.44, 0), Vector3(0.24, 0.08, 0.24), _TIMBER)
	_box(root, Vector3(0.25, 1.9, 0), Vector3(0.9, 0.22, 0.06), _TIMBER)
	_box(root, Vector3(-0.2, 1.5, 0), Vector3(0.9, 0.22, 0.06), _TIMBER)
	var board := _box(root, Vector3(-0.05, 2.15, 0), Vector3(0.8, 0.2, 0.06), _TIMBER)
	board.rotation.y = 0.32
	# ---- Round 10 signpost dress --------------------------------------------
	_box(root, Vector3(0, 0.06, 0), Vector3(0.74, 0.12, 0.74), _STONE)
	_box(root, Vector3(0, 0.5, 0), Vector3(0.19, 0.08, 0.19), _IRON)
	_box(root, Vector3(0, 1.05, 0), Vector3(0.18, 0.08, 0.18), _IRON)
	# Bronze arrowheads and carved plaque strips on the boards.
	for bd in [[0.25, 1.9, 1.0], [-0.2, 1.5, -1.0]]:
		var bx: float = float(bd[0])
		var by: float = float(bd[1])
		var tip := _box(root, Vector3(bx + float(bd[2]) * 0.48, by, 0), Vector3(0.13, 0.13, 0.07), _BRONZE)
		tip.rotation.y = PI * 0.25
		_box(root, Vector3(bx, by, 0.035), Vector3(0.52, 0.07, 0.02), _BRONZE)
		_box(root, Vector3(bx, by, -0.035), Vector3(0.52, 0.07, 0.02), _BRONZE)
	var plaque := _box(root, Vector3(-0.05, 2.15, 0), Vector3(0.44, 0.07, 0.08), _BRONZE)
	plaque.rotation.y = 0.32
	# Small lantern hanging off the cap arm.
	_span(root, Vector3(0, 2.5, 0), Vector3(0.34, 2.5, 0), 0.05, _IRON)
	_box(root, Vector3(0.32, 2.4, 0), Vector3(0.03, 0.16, 0.03), _IRON)
	_box(root, Vector3(0.32, 2.27, 0), Vector3(0.14, 0.2, 0.14), _LAMP)
	_box(root, Vector3(0.32, 2.39, 0), Vector3(0.2, 0.04, 0.2), _IRON)


## The merchant's shop: stone plinth, timber-framed stucco walls, a gabled
## terracotta roof with overhanging eaves, a counter with goods, a striped
## awning on two posts, a door, a warm window, a hanging sign, crates and a
## barrel.
static func _build_store(root: Node3D) -> void:
	_box(root, Vector3(0, 0.12, 0), Vector3(5.8, 0.24, 4.6), _STONE)
	_box(root, Vector3(0, 1.75, 0), Vector3(5.6, 3.3, 4.4), _STUCCO)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, Vector3(sx * 2.74, 1.75, sz * 2.14), Vector3(0.2, 3.3, 0.2), _TIMBER)
	_box(root, Vector3(0, 3.36, 0), Vector3(5.8, 0.16, 4.6), _TIMBER)
	_box(root, Vector3(0, 3.46, 0), Vector3(6.8, 0.14, 5.6), _TERRA)
	_prism(root, Vector3(0, 4.3, 0), Vector3(6.6, 2.2, 5.4), _ROOF)
	_box(root, Vector3(0, 5.38, 0), Vector3(0.22, 0.16, 5.5), _TIMBER)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			var bb := _box(root, Vector3(sx * 1.65, 4.3, sz * 2.72), Vector3(4.1, 0.16, 0.14), _TIMBER)
			bb.rotation.z = -sx * 0.588
	# Counter: waist-high plank front with a timber top, goods on display.
	_box(root, Vector3(0.35, 0.5, 2.62), Vector3(3.4, 1.0, 0.55), _TIMBER)
	_box(root, Vector3(0.35, 1.06, 2.62), Vector3(3.72, 0.12, 0.72), _CRATE)
	_box(root, Vector3(0.35, 0.2, 2.92), Vector3(3.4, 0.14, 0.06), _CRATE)
	_box(root, Vector3(-0.55, 1.32, 2.62), Vector3(0.36, 0.36, 0.36), _CRATE)
	_box(root, Vector3(0.05, 1.28, 2.64), Vector3(0.34, 0.22, 0.42), _CANVAS)
	_pot(root, Vector3(0.62, 1.32, 2.6), 0.15, 0.3)
	_box(root, Vector3(1.3, 1.32, 2.62), Vector3(0.34, 0.32, 0.36), _CRATE)
	for k in [-1.0, 0.0, 1.0]:
		_box(root, Vector3(-0.55 + k * 0.11, 1.56, 2.62), Vector3(0.08, 0.08, 0.3), _BLOOM if k == 0.0 else _LEAF)
	# Striped awning on two posts.
	_striped_awning(root)
	# Door on the left, warm window on the right with shutters and a box.
	_box(root, Vector3(-2.25, 1.1, 2.22), Vector3(0.8, 1.9, 0.1), _TIMBER)
	_box(root, Vector3(-2.25, 2.12, 2.24), Vector3(1.0, 0.14, 0.16), _TIMBER)
	_box(root, Vector3(-1.92, 1.05, 2.3), Vector3(0.06, 0.2, 0.06), _IRON)
	_box(root, Vector3(-2.25, 0.08, 2.62), Vector3(1.2, 0.16, 0.5), _STONE)
	_window(root, Vector3(1.9, 1.95, 2.22), Vector3(1.0, 1.0, 0.1), Vector3(0, 0, 1))
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(1.9 + sx * 0.68, 1.95, 2.26), Vector3(0.3, 1.06, 0.08), _SHUTTER)
	_box(root, Vector3(1.9, 1.3, 2.36), Vector3(1.0, 0.16, 0.22), _TIMBER)
	_box(root, Vector3(1.9, 1.42, 2.36), Vector3(0.92, 0.12, 0.18), _LEAF)
	# Hanging sign on a bracket.
	_box(root, Vector3(2.3, 3.05, 2.26), Vector3(0.9, 0.08, 0.08), _IRON)
	_box(root, Vector3(2.6, 2.9, 2.08), Vector3(0.03, 0.2, 0.03), _IRON)
	_box(root, Vector3(2.6, 2.9, 2.44), Vector3(0.03, 0.2, 0.03), _IRON)
	_box(root, Vector3(2.6, 2.58, 2.26), Vector3(0.08, 0.56, 0.74), _CRATE)
	_box(root, Vector3(2.64, 2.58, 2.26), Vector3(0.02, 0.26, 0.3), _CANVAS_STRIPE)
	# Crates and a barrel beside the counter.
	_crate(root, Vector3(2.25, 0.4, 1.7))
	_crate(root, Vector3(2.25, 1.1, 1.5))
	_barrel(root, Vector3(-2.2, 0.4, 1.9), 0.3, 0.8)
	# ---- Round 10 store dress (visual only; inside the existing body) --------
	_shingle_rows(root, 0.0, 0.0, 5.4, 3.3, 3.3, 2.68, 0.588, 5, _ROOF, _ROOF_TRIM)
	_ridge_tiles(root, 0.0, 5.43, 0.0, [-1.8, 0.0, 1.8], _ROOF_TRIM)
	_box(root, Vector3(0, 5.44, 2.68), Vector3(0.18, 0.14, 0.2), _BRONZE)
	for gz in [-2.71, 2.71]:
		_box(root, Vector3(0, 3.62, gz), Vector3(4.6, 0.13, 0.08), _TIMBER)
		for sx in [-1.0, 1.0]:
			_span(root, Vector3(sx * 1.9, 3.66, gz), Vector3(sx * 0.5, 4.86, gz), 0.08, _TIMBER)
	# Scalloped awning valance drops in the two canvas stripes.
	for i in range(9):
		var vx: float = -1.65 + float(i) * 0.49
		var vmat: Material = _CANVAS_STRIPE if i % 2 == 0 else _CANVAS
		var dropm := _prism(root, Vector3(vx, 2.42, 3.6), Vector3(0.36, 0.26, 0.05), vmat)
		dropm.rotation.z = PI
	# More counter goods: folded cloth, a second jug and a ledger box.
	_box(root, Vector3(1.12, 1.28, 2.58), Vector3(0.34, 0.1, 0.38), _CANVAS_STRIPE)
	_box(root, Vector3(1.12, 1.37, 2.58), Vector3(0.32, 0.08, 0.36), _SHUTTER)
	_box(root, Vector3(0.36, 1.32, 2.58), Vector3(0.28, 0.09, 0.28), _LEAF)
	_pot(root, Vector3(0.36, 1.4, 2.58), 0.1, 0.16)
	_box(root, Vector3(0.86, 1.3, 2.6), Vector3(0.2, 0.28, 0.26), _TIMBER)
	_box(root, Vector3(0.86, 1.45, 2.6), Vector3(0.16, 0.03, 0.22), _CANVAS)
	# Door dress: seams, hinges, ring pull and a lantern by the jamb.
	_door_ironwork(root, -2.25, 1.1, 2.22, 0.8, 1.9, 0.07)
	_box(root, Vector3(-1.56, 2.34, 2.32), Vector3(0.05, 0.05, 0.26), _IRON)
	_box(root, Vector3(-1.56, 2.16, 2.44), Vector3(0.14, 0.2, 0.14), _LAMP)
	_box(root, Vector3(-1.56, 2.28, 2.44), Vector3(0.2, 0.04, 0.2), _IRON)
	# Bronze emblem and iron curl on the hanging sign.
	_box(root, Vector3(2.74, 2.9, 2.26), Vector3(0.08, 0.08, 0.08), _BRONZE)
	_prism(root, Vector3(2.68, 2.58, 2.26), Vector3(0.04, 0.3, 0.3), _BRONZE)
	# Side display rack on the right wall with hanging wares.
	for sz in [-1.0, 1.0]:
		_box(root, Vector3(3.1, 1.2, sz * 1.0), Vector3(0.1, 2.4, 0.1), _TIMBER)
	_box(root, Vector3(3.1, 2.38, 0), Vector3(0.12, 0.1, 2.2), _TIMBER)
	for sz in [-0.62, -0.2, 0.22, 0.64]:
		_box(root, Vector3(3.1, 2.12, sz), Vector3(0.04, 0.24, 0.04), _ROPE)
		_box(root, Vector3(3.1, 1.92, sz), Vector3(0.2, 0.26, 0.2), _SACK if sz < 0.0 else _CRATE)
	_box(root, Vector3(3.12, 1.26, 0.0), Vector3(0.34, 0.12, 1.9), _TIMBER)
	_pot(root, Vector3(3.14, 1.44, -0.55), 0.15, 0.26)
	_pot(root, Vector3(3.14, 1.42, 0.05), 0.13, 0.22)
	_box(root, Vector3(3.14, 1.4, 0.62), Vector3(0.26, 0.18, 0.3), _CRATE)
	# Sacks stacked between the crates and the flower-box window.
	_sack(root, Vector3(2.62, 0.0, 2.3), 1.0)
	_sack(root, Vector3(2.72, 0.0, 1.95), 0.9)


## The harbor dock: a goods shed on the dry strand and a timber pier walking
## seaward across the real waterline to a head over the bay, with mooring
## posts, bollards and lanterns at the wharf and the head.
static func _build_harbor_dock(root: Node3D) -> void:
	# The wharf deck and pier first (local +z is the seaward tangent).
	_pier(root)
	# Goods shed on the dry strand just behind the deck: a low stone base,
	# timber plank walls, corner quoins, a gabled terracotta roof, a plank
	# door and a warm window.
	var sz0: float = 1.05
	_box(root, Vector3(0, -0.15, sz0), Vector3(3.4, 0.9, 2.8), _STONE)
	_box(root, Vector3(0, 1.7, sz0), Vector3(3.2, 2.8, 2.6), _TIMBER)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, Vector3(sx * 1.54, 1.7, sz0 + sz * 1.24), Vector3(0.16, 2.8, 0.16), _STONE)
	_box(root, Vector3(0, 3.14, sz0), Vector3(4.0, 0.12, 3.2), _TIMBER)
	_prism(root, Vector3(0, 3.6, sz0), Vector3(3.8, 1.6, 3.0), _ROOF)
	_box(root, Vector3(0, 4.42, sz0), Vector3(0.2, 0.14, 3.1), _TIMBER)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			var bb := _box(root, Vector3(sx * 0.95, 3.6, sz0 + sz * 1.52), Vector3(2.45, 0.14, 0.12), _TIMBER)
			bb.rotation.z = -sx * 0.7
	_box(root, Vector3(0, 1.2, sz0 + 1.33), Vector3(0.9, 1.8, 0.1), _TIMBER)
	_box(root, Vector3(0, 2.16, sz0 + 1.35), Vector3(1.1, 0.14, 0.16), _TIMBER)
	_box(root, Vector3(0.32, 1.15, sz0 + 1.4), Vector3(0.06, 0.18, 0.05), _IRON)
	_window(root, Vector3(-0.95, 1.85, sz0 + 1.31), Vector3(0.72, 0.72, 0.1), Vector3(0, 0, 1))
	# Hanging harbor sign over the goods-shed door: iron bracket, two chains
	# and a plank board (the goods shed's mark, readable from the pier).
	_box(root, Vector3(0, 2.96, sz0 + 1.56), Vector3(0.06, 0.06, 0.62), _IRON)
	_box(root, Vector3(0, 2.82, sz0 + 1.27), Vector3(0.06, 0.34, 0.06), _IRON)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(sx * 0.3, 2.78, sz0 + 1.68), Vector3(0.035, 0.26, 0.035), _IRON)
	_box(root, Vector3(0, 2.46, sz0 + 1.68), Vector3(0.86, 0.42, 0.07), _CRATE)
	_box(root, Vector3(0, 2.69, sz0 + 1.7), Vector3(0.92, 0.055, 0.09), _IRON)
	_box(root, Vector3(0, 2.23, sz0 + 1.7), Vector3(0.92, 0.055, 0.09), _IRON)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(sx * 0.45, 2.46, sz0 + 1.7), Vector3(0.05, 0.42, 0.09), _IRON)
	# Mooring posts and bollards along the pier.
	_pole_at(root, Vector3(-1.2, 0.55, 4.6))
	_pole_at(root, Vector3(1.1, 0.55, 6.9))
	_bollard(root, Vector3(-0.62, 0.55, 3.35))
	_bollard(root, Vector3(0.62, 0.55, 3.35))
	_bollard(root, Vector3(-0.62, 0.55, 8.6))
	_bollard(root, Vector3(0.62, 0.55, 8.6))
	# Lantern post at the wharf landing: timber post, arm and a warm lamp.
	_pole_at(root, Vector3(1.1, 1.25, 3.2))
	_box(root, Vector3(1.1, 2.22, 3.2), Vector3(0.44, 0.06, 0.06), _TIMBER)
	_box(root, Vector3(1.3, 2.09, 3.2), Vector3(0.18, 0.24, 0.18), _LAMP)
	_box(root, Vector3(1.3, 2.23, 3.2), Vector3(0.26, 0.05, 0.26), _IRON)
	var lamp := OmniLight3D.new()
	lamp.name = "HarborLamp"
	lamp.light_color = Color(1.0, 0.82, 0.54)
	lamp.light_energy = 0.9
	lamp.omni_range = 7.0
	lamp.omni_attenuation = 1.5
	lamp.shadow_enabled = false
	SkyLaw.fade_omni(lamp)
	lamp.position = Vector3(1.3, 2.0, 3.2)
	root.add_child(lamp)
	# Cargo on the wharf landing and the head of the pier.
	_crate(root, Vector3(-0.85, 0.65, 2.95))
	_crate(root, Vector3(-0.8, 1.25, 2.92))
	_barrel(root, Vector3(0.82, 0.66, 3.98), 0.3, 0.72)
	_barrel(root, Vector3(1.0, 0.6, 4.95), 0.26, 0.62)
	# The pier head: bollards for the mooring lines and a second lantern so
	# the landing reads from the water at dusk.
	_bollard(root, Vector3(-1.25, 0.62, 34.4))
	_bollard(root, Vector3(1.25, 0.62, 34.4))
	_pole_at(root, Vector3(1.2, 1.25, 36.2))
	_box(root, Vector3(1.2, 2.22, 36.2), Vector3(0.44, 0.06, 0.06), _TIMBER)
	_box(root, Vector3(1.0, 2.09, 36.2), Vector3(0.18, 0.24, 0.18), _LAMP)
	_box(root, Vector3(1.0, 2.23, 36.2), Vector3(0.26, 0.05, 0.26), _IRON)
	var head_lamp := OmniLight3D.new()
	head_lamp.name = "HarborHeadLamp"
	head_lamp.light_color = Color(1.0, 0.82, 0.54)
	head_lamp.light_energy = 0.7
	head_lamp.omni_range = 8.0
	head_lamp.omni_attenuation = 1.5
	head_lamp.shadow_enabled = false
	SkyLaw.fade_omni(head_lamp)
	head_lamp.position = Vector3(1.0, 2.0, 36.2)
	root.add_child(head_lamp)
	# Pier-head cargo and coiled lines: the landing reads as a working quay,
	# with the cargo stacked against the outboard corners clear of the walk.
	_crate(root, Vector3(-1.02, 0.67, 36.05))
	_crate(root, Vector3(-0.96, 1.32, 36.02))
	_barrel(root, Vector3(0.86, 0.64, 34.05), 0.28, 0.68)
	_rope_coil(root, Vector3(0.9, 0.34, 35.86), 0.26)
	_rope_coil(root, Vector3(-0.95, 0.34, 33.98), 0.22)
	_rope_coil(root, Vector3(-0.64, 0.34, 3.68), 0.2)
	# A small timber davit at the head's seaward corner: post, canted boom,
	# iron sheave and a rope lowering a crate over the water.
	_box(root, Vector3(-1.4, 1.56, 36.18), Vector3(0.16, 2.5, 0.16), _TIMBER)
	_box(root, Vector3(-1.4, 0.38, 36.18), Vector3(0.36, 0.12, 0.36), _IRON)
	_box(root, Vector3(-1.4, 2.68, 36.18), Vector3(0.26, 0.14, 0.26), _IRON)
	_span(root, Vector3(-1.4, 2.72, 36.18), Vector3(-2.32, 2.98, 36.38), 0.11, _TIMBER)
	_span(root, Vector3(-1.4, 1.86, 36.18), Vector3(-1.98, 2.78, 36.3), 0.075, _TIMBER)
	_wheel(root, Vector3(-2.3, 2.92, 36.38), 0.15, _IRON)
	_span(root, Vector3(-2.32, 2.82, 36.38), Vector3(-2.32, 1.08, 36.38), 0.035, _ROPE)
	_box(root, Vector3(-2.32, 1.0, 36.38), Vector3(0.12, 0.08, 0.12), _IRON)
	_crate(root, Vector3(-2.32, 0.6, 36.38))
	# ---- Round 10 harbor dress (visual only; pier walk and deck stay clear) ---
	# Goods shed: shingle courses, ridge cresting, gable braces and a wall lamp.
	_shingle_rows(root, 0.0, sz0, 4.4, 2.83, 1.9, 1.48, 0.7, 4, _ROOF, _ROOF_TRIM)
	_ridge_tiles(root, 0.0, 4.46, sz0, [-0.6, 0.6], _ROOF_TRIM)
	for gz in [sz0 - 1.52, sz0 + 1.52]:
		_box(root, Vector3(0, 2.88, gz), Vector3(2.9, 0.11, 0.08), _TIMBER)
		for sx in [-1.0, 1.0]:
			_span(root, Vector3(sx * 1.16, 2.92, gz), Vector3(sx * 0.32, 3.86, gz), 0.075, _TIMBER)
	_box(root, Vector3(0.62, 2.1, sz0 + 1.32), Vector3(0.06, 0.06, 0.26), _IRON)
	_box(root, Vector3(0.62, 1.92, sz0 + 1.43), Vector3(0.14, 0.2, 0.14), _LAMP)
	_box(root, Vector3(0.62, 2.04, sz0 + 1.43), Vector3(0.2, 0.04, 0.2), _IRON)
	_box(root, Vector3(0, 2.44, sz0 + 1.33), Vector3(1.06, 0.1, 0.12), _TIMBER)
	# Drying rack beside the shed: two posts, a crossbar, hanging net lines
	# and three drying boards (inside the harbor's existing footprint).
	for rz in [0.15, 1.45]:
		_box(root, Vector3(-2.35, 0.95, rz), Vector3(0.1, 1.9, 0.1), _TIMBER)
		_box(root, Vector3(-2.35, 1.88, rz), Vector3(0.16, 0.06, 0.16), _TIMBER)
	_span(root, Vector3(-2.35, 1.84, 0.15), Vector3(-2.35, 1.84, 1.45), 0.07, _TIMBER)
	for rz in [0.4, 0.8, 1.2]:
		_span(root, Vector3(-2.35, 1.82, rz), Vector3(-2.3, 1.44, rz + 0.06), 0.03, _ROPE)
		var board := _box(root, Vector3(-2.3, 1.28, rz + 0.06), Vector3(0.07, 0.34, 0.26), _CRATE)
		board.rotation.x = 0.08
	# Sacks and a crate on the wharf landing, clear of the pier mouth.
	_sack(root, Vector3(0.98, 0.3, 3.0), 0.95)
	_sack(root, Vector3(0.94, 0.3, 3.32), 0.9)
	_sack(root, Vector3(0.96, 0.86, 3.14), 0.88)
	_crate(root, Vector3(-1.05, 0.65, 3.32))
	# Rope wraps around the wharf bollards and the pier-head bollards.
	_rope_coil(root, Vector3(-0.62, 0.58, 3.35), 0.2)
	_rope_coil(root, Vector3(0.62, 0.58, 3.35), 0.2)
	_rope_coil(root, Vector3(-0.62, 0.58, 8.6), 0.19)
	_rope_coil(root, Vector3(0.62, 0.58, 8.6), 0.19)
	# Fish crates and sacks at the pier head, and a pennant on the head pole.
	_sack(root, Vector3(1.16, 0.32, 35.35), 0.95)
	_sack(root, Vector3(1.08, 0.32, 35.68), 0.9)
	_sack(root, Vector3(1.12, 0.88, 35.5), 0.86)
	_box(root, Vector3(-0.9, 1.34, 35.9), Vector3(0.46, 0.3, 0.34), _CRATE)
	_box(root, Vector3(-0.9, 1.52, 35.9), Vector3(0.5, 0.05, 0.38), _IRON)
	_box(root, Vector3(1.2, 2.46, 36.2), Vector3(0.05, 0.52, 0.05), _TIMBER)
	_box(root, Vector3(1.45, 2.62, 36.2), Vector3(0.44, 0.26, 0.03), _CANVAS_STRIPE)
	_box(root, Vector3(1.45, 2.62, 36.2), Vector3(0.44, 0.07, 0.035), _CANVAS)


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


## A framed window: timber frame, warm-lit pane and a cross mullion. `out` is
## the outward unit axis of the wall the window sits on.
static func _window(parent: Node3D, pos: Vector3, size: Vector3, out: Vector3) -> void:
	_box(parent, pos, size, _TIMBER)
	var pane := size
	var bar := size
	if absf(out.x) > 0.5:
		pane.x = 0.06
		pane.y -= 0.2
		pane.z -= 0.2
		bar = pane
		bar.x = 0.08
		bar.y = 0.06
		_box(parent, pos + out * 0.03, pane, _WINDOW)
		_box(parent, pos + out * 0.06, bar, _TIMBER)
		bar = pane
		bar.x = 0.08
		bar.z = 0.06
		_box(parent, pos + out * 0.06, bar, _TIMBER)
	else:
		pane.z = 0.06
		pane.x -= 0.2
		pane.y -= 0.2
		bar = pane
		bar.z = 0.08
		bar.y = 0.06
		_box(parent, pos + out * 0.03, pane, _WINDOW)
		_box(parent, pos + out * 0.06, bar, _TIMBER)
		bar = pane
		bar.z = 0.08
		bar.x = 0.06
		_box(parent, pos + out * 0.06, bar, _TIMBER)


static func _anvil(parent: Node3D, pos: Vector3) -> void:
	_box(parent, pos, Vector3(0.36, 0.22, 0.7), _IRON)
	_box(parent, pos + Vector3(0, -0.13, 0), Vector3(0.24, 0.06, 0.34), _IRON)
	_box(parent, pos + Vector3(0, 0.14, -0.4), Vector3(0.2, 0.14, 0.22), _IRON)


## A striped canvas awning over the store counter, with a front valance and
## two timber posts.
static func _striped_awning(parent: Node3D) -> void:
	# A sloped striped canopy over the counter bay (shifted right of the
	# door), braced back to the wall on two timber posts.
	var stripes: int = 7
	var width: float = 0.6
	var x0: float = 0.35 - float(stripes - 1) * width * 0.5
	for i in stripes:
		var mat: Material = _CANVAS if i % 2 == 0 else _CANVAS_STRIPE
		var plank := _box(parent, Vector3(x0 + float(i) * width, 2.95, 2.92), Vector3(width - 0.02, 0.1, 1.5), mat)
		plank.rotation.x = 0.42
	_box(parent, Vector3(0.35, 2.62, 3.58), Vector3(float(stripes) * width, 0.2, 0.06), _CANVAS_STRIPE)
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(0.35 + sx * 2.0, 1.42, 3.5), Vector3(0.1, 2.84, 0.1), _TIMBER)
		_box(parent, Vector3(0.35 + sx * 2.0, 2.66, 2.92), Vector3(0.08, 0.1, 1.4), _TIMBER)


static func _crate(parent: Node3D, pos: Vector3) -> void:
	_box(parent, pos, Vector3(0.7, 0.7, 0.7), _CRATE)


## A thin timber/rope span between two points of the same parent frame.
static func _span(parent: Node3D, from: Vector3, to: Vector3, thickness: float, mat: Material) -> MeshInstance3D:
	var mid: Vector3 = (from + to) * 0.5
	var delta: Vector3 = to - from
	var length: float = maxf(delta.length(), 0.01)
	var dir: Vector3 = delta / length
	var hint: Vector3 = Vector3.UP
	if absf(dir.dot(hint)) > 0.99:
		hint = Vector3.RIGHT
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thickness, thickness, length)
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.transform = Transform3D(Basis.looking_at(dir, hint), mid)
	parent.add_child(mi)
	return mi


## A flat iron pulley wheel lying in the vertical plane (crane sheave).
static func _wheel(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - 0.045
	mesh.outer_radius = radius
	mesh.rings = 14
	mesh.ring_segments = 8
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	mi.rotation.y = PI * 0.5
	parent.add_child(mi)


## A horizontal rope ring (coiled mooring line) on a deck.
static func _rope_coil(parent: Node3D, pos: Vector3, radius: float = 0.28) -> void:
	for i in range(3):
		var mi := MeshInstance3D.new()
		var mesh := TorusMesh.new()
		mesh.inner_radius = radius - 0.06
		mesh.outer_radius = radius
		mesh.rings = 14
		mesh.ring_segments = 8
		mi.mesh = mesh
		mi.material_override = _ROPE
		mi.layers = BodyFinish.BODY_LAYER
		mi.position = pos + Vector3(0.0, float(i) * 0.045, 0.0)
		mi.scale = Vector3.ONE * (1.0 - float(i) * 0.12)
		parent.add_child(mi)


## Round 10: overlapping shingle-course strips laid on a gabled roof's two
## slopes -- visual relief over the existing roof prism (no collider change:
## the strips stay inside the roof's own envelope).
static func _shingle_rows(parent: Node3D, cx: float, cz: float, ridge_y: float,
		eaves_y: float, half_w: float, half_d: float, slope_rot: float,
		rows: int, mat_a: Material, mat_b: Material) -> void:
	for sx in [-1.0, 1.0]:
		for k in range(rows):
			var t: float = (float(k) + 0.5) / float(rows)
			var mat: Material = mat_a if k % 2 == 0 else mat_b
			var strip := _box(parent,
				Vector3(cx + sx * half_w * t, eaves_y + (ridge_y - eaves_y) * (1.0 - t) + 0.03, cz),
				Vector3(0.52, 0.055, half_d * 2.0 + 0.06), mat)
			strip.rotation.z = -sx * slope_rot


## Round 10: ridge cresting tiles along the roof's ridge beam.
static func _ridge_tiles(parent: Node3D, cx: float, ridge_y: float, cz: float,
		offsets: Array, mat: Material) -> void:
	for o in offsets:
		_box(parent, Vector3(cx, ridge_y, cz + float(o)), Vector3(0.3, 0.1, 0.46), mat)


## Round 10: a burlap sack with tied neck.
static func _sack(parent: Node3D, pos: Vector3, s: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.17 * s
	mesh.bottom_radius = 0.27 * s
	mesh.height = 0.6 * s
	# T100: 0.27 m sack: 10x1 (60 tris, was 768).
	mesh.radial_segments = 10
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _SACK
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos + Vector3(0, 0.3 * s, 0)
	parent.add_child(mi)
	_box(parent, pos + Vector3(0, 0.62 * s, 0), Vector3(0.2 * s, 0.08 * s, 0.2 * s), _ROPE)
	_box(parent, pos + Vector3(0, 0.68 * s, 0), Vector3(0.12 * s, 0.08 * s, 0.12 * s), _SACK)


## Round 10: a small iron ring (door pull, horse ring) facing `facing`.
static func _iron_ring(parent: Node3D, pos: Vector3, radius: float,
		facing: Vector3 = Vector3(0, 0, 1)) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - 0.03
	mesh.outer_radius = radius
	mesh.rings = 12
	mesh.ring_segments = 8
	mi.mesh = mesh
	mi.material_override = _IRON
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	if absf(facing.x) > 0.5:
		mi.rotation.z = PI * 0.5
	elif absf(facing.z) > 0.5:
		mi.rotation.x = PI * 0.5
	parent.add_child(mi)
	return mi


## Round 10: a plank door's ironwork: seams, hinge straps and a ring pull.
static func _door_ironwork(parent: Node3D, x: float, y: float, z: float,
		width: float, height: float, out_z: float) -> void:
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(x + sx * width * 0.2, y, z + out_z), Vector3(0.03, height * 0.86, 0.03), _SOOT)
	_box(parent, Vector3(x + width * 0.16, y - height * 0.26, z + out_z), Vector3(width * 0.42, 0.07, 0.04), _IRON)
	_box(parent, Vector3(x + width * 0.16, y + height * 0.24, z + out_z), Vector3(width * 0.42, 0.07, 0.04), _IRON)
	_iron_ring(parent, Vector3(x + width * 0.3, y - 0.02, z + out_z + 0.03), 0.09, Vector3(0, 0, 1))


## A timber barrel with two iron hoops.
static func _barrel(parent: Node3D, pos: Vector3, radius: float, height: float) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.9
	mesh.bottom_radius = radius * 0.9
	mesh.height = height
	# T100: barrel body: 12x1 (72 tris, was 768).
	mesh.radial_segments = 12
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _CRATE
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)
	for hy in [-0.28, 0.28]:
		var hoop := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = radius * 0.94
		hm.bottom_radius = radius * 0.94
		hm.height = 0.06
		# T100: iron barrel hoop: 12x1 (72 tris, was 768).
		hm.radial_segments = 12
		hm.rings = 1
		hoop.mesh = hm
		hoop.material_override = _IRON
		hoop.layers = BodyFinish.BODY_LAYER
		hoop.position = pos + Vector3(0, hy * height, 0)
		parent.add_child(hoop)


## A short timber mooring bollard.
static func _bollard(parent: Node3D, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.11
	mesh.bottom_radius = 0.13
	mesh.height = 0.5
	# T100: 0.13 m bollard: 10x1 (60 tris, was 768).
	mesh.radial_segments = 10
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)


## The pier: the wharf landing at the shed floor (deck top y = 0.30, flush
## with the plinth), then planks walking seaward (local +z) across the
## strand, over the waterline and out to a head over the bay. The root
## stands on the strand (sea + 0.9 m), so the deck rides ~1.2 m above the
## sea line at the head; the posts reach the seabed through the water.
static func _pier(parent: Node3D) -> void:
	_box(parent, Vector3(0, 0.24, 2.95), Vector3(2.6, 0.12, 1.3), _TIMBER)
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(sx * 1.24, 0.06, 2.95), Vector3(0.14, 0.5, 1.2), _TIMBER)
	_box(parent, Vector3(0, 0.06, 3.55), Vector3(2.6, 0.5, 0.14), _TIMBER)
	var z: int = 7
	while z <= 64:
		_box(parent, Vector3(0, 0.24, float(z) * 0.54), Vector3(1.7, 0.14, 0.42), _TIMBER)
		z += 1
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(sx * 0.76, 0.1, 19.2), Vector3(0.12, 0.18, 31.2), _TIMBER)
		_box(parent, Vector3(sx * 1.05, 0.55, 3.6), Vector3(0.12, 0.9, 0.12), _TIMBER)
	# Head landing over the bay (3.2 m square) on four corner posts.
	_box(parent, Vector3(0, 0.24, 35.1), Vector3(3.2, 0.16, 3.0), _TIMBER)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(parent, Vector3(sx * 1.35, 0.6, 35.1 + sz * 1.25), Vector3(0.16, 0.7, 0.16), _TIMBER)
	# Pier posts sink into the water every fourth plank, down to the seabed.
	# Each piling carries a weather cap above the deck and an iron band at
	# the waterline so the walk reads as a built pier, not floating timber.
	z = 8
	while z <= 64:
		_box(parent, Vector3(-0.62, -1.2, float(z) * 0.54), Vector3(0.16, 3.6, 0.16), _TIMBER)
		_box(parent, Vector3(0.62, -1.2, float(z) * 0.54), Vector3(0.16, 3.6, 0.16), _TIMBER)
		for sx in [-1.0, 1.0]:
			_box(parent, Vector3(sx * 0.62, 0.67, float(z) * 0.54), Vector3(0.24, 0.12, 0.24), _TIMBER)
			_box(parent, Vector3(sx * 0.62, 0.38, float(z) * 0.54), Vector3(0.2, 0.07, 0.2), _IRON)
		z += 4
	# Rope rails along both sides of the walk: slim posts every 3.5 m with
	# two sagging hemp lines (decorative only -- the deck wide stays clear).
	var rail_z0: float = 5.5
	var rail_z1: float = 33.5
	for sx in [-1.0, 1.0]:
		var zp: float = rail_z0
		while zp <= rail_z1 + 0.01:
			_box(parent, Vector3(sx * 0.84, 0.68, zp), Vector3(0.07, 0.78, 0.07), _TIMBER)
			_box(parent, Vector3(sx * 0.84, 1.08, zp), Vector3(0.12, 0.06, 0.12), _TIMBER)
			zp += 3.5
		_span(parent, Vector3(sx * 0.84, 0.98, rail_z0), Vector3(sx * 0.84, 0.98, rail_z1), 0.035, _ROPE)
		_span(parent, Vector3(sx * 0.84, 0.72, rail_z0), Vector3(sx * 0.84, 0.72, rail_z1), 0.035, _ROPE)
	# Rope fenders along the head landing's outboard faces (the ferry's
	# rub rail). Thin, so they never hide the deck edge.
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(sx * 1.62, 0.34, 35.1), Vector3(0.08, 0.08, 2.8), _ROPE)
		for sz in [-1.0, 1.0]:
			_box(parent, Vector3(sx * 1.62, 0.46, 35.1 + sz * 1.05), Vector3(0.05, 0.28, 0.05), _ROPE)
	# Head posts: driven from the deck to below the seabed (~2.0 m below
	# the root at the head) so the landing never floats.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(parent, Vector3(sx * 1.4, -1.25, 35.1 + sz * 1.3), Vector3(0.18, 3.4, 0.18), _TIMBER)


static func _log(parent: Node3D, pos: Vector3, radius: float, length: float) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	# T100: 0.14-0.22 m log: 12x1 (72 tris, was 768).
	mesh.radial_segments = 12
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _CRATE
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	mi.rotation.x = PI * 0.5
	parent.add_child(mi)


static func _pot(parent: Node3D, pos: Vector3, radius: float, height: float) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius * 0.7
	mesh.height = height
	# T100: 0.2-0.3 m flower pot: 10x1 (60 tris, was 768).
	mesh.radial_segments = 10
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _TERRA
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)


static func _pole_at(parent: Node3D, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.07
	mesh.bottom_radius = 0.09
	mesh.height = 1.9
	# T100: 0.09 m pole: 8x1 (48 tris, was 768).
	mesh.radial_segments = 8
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = pos
	parent.add_child(mi)


static func _pole(parent: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.08
	mesh.bottom_radius = 0.10
	mesh.height = 2.4
	# T100: 0.1 m pole: 8x1 (48 tris, was 768).
	mesh.radial_segments = 8
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.layers = BodyFinish.BODY_LAYER
	mi.position = Vector3(0, 1.2, 0)
	parent.add_child(mi)


## The authored palette (village style slice 1): lime stucco walls,
## dark timber framing, terracotta roofs, stone forge, iron wares. Each
## surface carries a seamless neutral grain tile (scripts/gen_village
## _textures.py) triplanar-mapped in local metres plus its normal map, so
## plaster, plank, shingle and blockwork catch the sun and the camera fill.
## The authored albedo colours are unchanged.
const TEX_DIR: String = "res://data/textures/village/"
static var _STUCCO: StandardMaterial3D = _make_mat(Color(0.78, 0.73, 0.62), "plaster", 2.4, 0.8)
static var _TIMBER: StandardMaterial3D = _make_mat(Color(0.40, 0.27, 0.16), "wood", 0.9, 1.0)
static var _STONE: StandardMaterial3D = _make_mat(Color(0.60, 0.58, 0.54), "stone", 1.8, 1.0)
static var _IRON: StandardMaterial3D = _make_mat(Color(0.30, 0.31, 0.34))
static var _TERRA: StandardMaterial3D = _make_mat(Color(0.72, 0.40, 0.27), "roof", 1.8, 1.0)
static var _ROOF: StandardMaterial3D = _make_mat(Color(0.48, 0.30, 0.20), "roof", 1.8, 1.0)
static var _CANVAS: StandardMaterial3D = _make_mat(Color(0.82, 0.80, 0.74))
static var _CRATE: StandardMaterial3D = _make_mat(Color(0.55, 0.38, 0.22), "wood", 0.7, 0.9)
## The awning's second stripe: a muted brick red in the canvas family.
static var _CANVAS_STRIPE: StandardMaterial3D = _make_mat(Color(0.62, 0.30, 0.22))
## Painted shutters, planter leaf and bloom, and a soot band on the forge.
static var _SHUTTER: StandardMaterial3D = _make_mat(Color(0.30, 0.40, 0.38), "wood", 0.8, 0.8)
static var _LEAF: StandardMaterial3D = _make_mat(Color(0.28, 0.42, 0.20))
static var _BLOOM: StandardMaterial3D = _make_mat(Color(0.80, 0.34, 0.24))
static var _SOOT: StandardMaterial3D = _make_mat(Color(0.20, 0.19, 0.18), "stone", 1.8, 0.9)
## Warm-lit window panes: low emission so they read at dusk, never a lamp.
static var _WINDOW: StandardMaterial3D = _make_glow(Color(0.95, 0.78, 0.45), Color(1.0, 0.72, 0.35), 0.55)
## The forge's ember mouth: a deeper orange glow.
static var _EMBER: StandardMaterial3D = _make_glow(Color(0.85, 0.38, 0.14), Color(1.0, 0.42, 0.12), 0.8)
## The harbor lantern: a small warm lamp.
static var _LAMP: StandardMaterial3D = _make_glow(Color(1.0, 0.86, 0.55), Color(1.0, 0.8, 0.45), 1.0)
## Tarred mooring rope: tan hemp, never a painted stripe.
static var _ROPE: StandardMaterial3D = _make_mat(Color(0.58, 0.50, 0.35), "wood", 0.6, 0.6)
## Round 10 architectural dress: roof course trim, burlap sacks, bronze
## emblems, coal, trough water and plaza paving stone.
static var _ROOF_TRIM: StandardMaterial3D = _make_mat(Color(0.58, 0.36, 0.25), "roof", 1.5, 1.0)
static var _SACK: StandardMaterial3D = _make_mat(Color(0.66, 0.58, 0.42), "plaster", 0.6, 0.6)
static var _BRONZE: StandardMaterial3D = _make_mat(Color(0.64, 0.47, 0.20))
static var _COAL: StandardMaterial3D = _make_mat(Color(0.17, 0.16, 0.16), "stone", 0.7, 0.8)
static var _TROUGH: StandardMaterial3D = _make_mat(Color(0.26, 0.40, 0.46))
static var _PAVING: StandardMaterial3D = _make_mat(Color(0.64, 0.62, 0.58), "stone", 1.6, 0.9)


static func _make_mat(c: Color, grain: String = "", tile_m: float = 2.0, normal_scale: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if grain != "":
		m.albedo_texture = load(TEX_DIR + grain + ".png")
		m.normal_enabled = true
		m.normal_texture = load(TEX_DIR + grain + "_n.png")
		m.normal_scale = normal_scale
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
