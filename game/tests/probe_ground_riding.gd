## Probe: the GROUND-RIDING sweep -- a placed prop's seat is DERIVED.
## Headless script mode:
##   godot --headless --path game --script res://tests/probe_ground_riding.gd
##
## The law is one helper (`core/world/ground_seat.gd`): a prop is placed at a
## DIRECTION and the ground law says how high the DRAWN ground stands there.
## A Y written by hand -- `dir * (radius + lift)` -- is buried under the plaza
## (28 m of paved flat above the bare shell on the 20 km planet), and a WORLD
## anchor written into a node whose parent already stands somewhere throws the
## prop a whole radius away: the capitol's ankh, moon gate, bout stones and
## Concord shrine stood 8,914-9,040 m off the capitol that way.
##
## Legs:
##   A. every NAMED content prop re-derives its seat from the walk law
##      (|residual| <= SEAT_TOL_M), and the measured residual is the receipt.
##   B. the four authored pads still ARE authored features of the law (a flat
##      plaza, a graded capitol bench, the cove's shelf profile, the atoll's
##      rise) -- so a prop standing there reads the law like anywhere else and
##      needs no exception of its own.
##   C. the negative control: a node seated by hand (radius + lift, no law
##      read) FAILS the same checker, and one seated through the helper PASSES.
##   D. the static ratchet: no shipped script seats content on a globe without
##      reading a ground law (a new hand-set Y fails here before it boots).
extends SceneTree

const GroundSeat = preload("res://core/world/ground_seat.gd")

const SEAT_TOL_M: float = 0.5
const LIFT_M: float = 0.52

## A. The content props the world names. Each must re-derive onto the law.
## (Sub-parts -- a monolith's plinth, a hull's deck -- are NOT seats: they
## stand at their own local height above the seat, by design. `StarterVillage`
## is a CONTAINER at the planet centre, not a placed prop, so it is not here.)
const NAMED_PROPS: Array = [
	"VillageHall", "ForgeStall", "WaySignpost",
	"GeneralStore", "HarborDock", "VillageAnkh", "VillageMoonGate",
	"VillageBoutStones", "AncientDoor", "ConcordStone", "HavenWaystone",
	"CapitolMonolith", "CapitolAnkh", "CapitolMoonGate", "CapitolBoutStones",
	"ConcordSinkShrine", "ArenaGateway", "PierBeacon", "PansMonolith",
]

## A prop that stands at its own AUTHORED height above the seat -- a declared
## offset, never a guessed Y. name -> [min_m, max_m, why]. A prop with a
## declared offset must land inside it; every other prop must land on the law.
const SEAT_OFFSETS: Dictionary = {
	"ArenaGateway": [0.5, 1.5, "the trigger volume's authored lift so a walking body crosses it"],
	"PierBeacon": [1.0, 3.0, "the beacon stands on the pier deck, not the strand"],
}

## B. The authored flats and carves. Each is a place the terrain law ITSELF
## authors, so a prop seated there reads the law like anywhere else -- these
## are the declared exceptions a relief-based reader would otherwise misread.
const PADS: Array = [
	{"name": "capitol flat", "kind": "bench", "max_spread_m": 5.0},
	{"name": "plaza apron", "kind": "flat", "max_spread_m": 0.25},
	{"name": "boot cove", "kind": "shelf", "max_gap_m": 2.0},
	{"name": "Pans atoll", "kind": "rise", "min_rise_m": 50.0},
]

## D. A script that seats content on a globe without reading a law. The
## allowlist is three script-local discs (a minimap bake, a chat bubble ring,
## a mote ring) and the helper itself; nothing that places WORLD content.
const SEAT_SCAN_ALLOW := [
	"core/world/ground_seat.gd",
	"ui/components/minimap.gd",
	"core/services/chat_service.gd",
	"entities/blessed_mark.gd",
]


var _fails: int = 0
var _passes: int = 0


func _check(label: String, cond: bool) -> bool:
	if cond:
		_passes += 1
		print("PASS: " + label)
	else:
		_fails += 1
		printerr("FAIL: " + label)
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_static_leg()
	var boot = load("res://tests/support/globe_boot.gd")
	var wd = load("res://data/worlds/world_main.tres")
	var radius: float = float(wd.radius_m)
	var globe = await boot.boot(self, radius, "main")
	if globe == null:
		_check("the shipped world boots through the shared recipe", false)
		quit(1)
		return
	var clipmap = globe.get("clipmap")
	var walker: Callable = Callable(clipmap, "walk_surface_h")
	var world_root: Node3D = boot.world_root(globe)
	var centre: Vector3 = world_root.global_position

	_seat_leg(world_root, centre, radius, walker)
	_pad_leg(walker)
	_control_leg(radius, walker)

	print("ground-riding: %d passed, %d failed" % [_passes, _fails])
	await boot.teardown(globe, self)
	quit(0 if _fails == 0 else 1)


## A. Every named prop re-derives onto the walk law.
func _seat_leg(world_root: Node3D, centre: Vector3, radius: float, walker: Callable) -> void:
	var seen := 0
	for pname in NAMED_PROPS:
		var node: Node3D = _find_named(world_root, pname)
		if not _check("A: %s is in the world" % pname, node != null):
			continue
		seen += 1
		var rel: Vector3 = node.global_position - centre
		var res: float = GroundSeat.residual(rel, radius, LIFT_M, walker)
		if SEAT_OFFSETS.has(pname):
			var band: Array = SEAT_OFFSETS[pname]
			_check("A: %s stands at its declared offset (%+.2f m in [%.1f, %.1f]: %s)" % [
					pname, res, band[0], band[1], band[2]],
					res >= float(band[0]) and res <= float(band[1]))
		else:
			_check("A: %s rides the ground law (residual %+.2f m)" % [pname, res],
					absf(res) <= SEAT_TOL_M)
	_check("A: the named prop list resolved (%d of %d)" % [seen, NAMED_PROPS.size()],
			seen == NAMED_PROPS.size())


## B. The authored pads are still authored features of the law.
func _pad_leg(walker: Callable) -> void:
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var Lay = load("res://scenes/worlds/terrain_layout.gd")
	var sea: float = float(Gen.sea_level(Gen.world_seed_bytes()))
	var spawn: Vector3 = (Gen.SPAWN_CENTER as Vector3).normalized()
	var cap: Vector3 = (Gen.capitol_plaza_dir() as Vector3).normalized()
	var pans: Vector3 = (Gen.sun_pans_dir() as Vector3).normalized()

	for pad in PADS:
		match str(pad["kind"]):
			"flat":
				var spread: float = _spread(spawn, float(Gen.plaza_flat_full_ang()), walker)
				_check("B: %s is the authored flat (spread %.2f m <= %.2f)" % [
						pad["name"], spread, pad["max_spread_m"]],
						spread <= float(pad["max_spread_m"]))
			"bench":
				# The capitol bench is GRADED, not a perfect plane: the prop belt
				# stands inside 0.007 rad of the anchor. The control is the same
				# measurement at the flat's outer angle, which reads natural relief.
				var belt: float = _spread(cap, 0.007, walker)
				var relief: float = _spread(cap, float(Gen.CAPITOL_FLAT_OUT_ANG), walker)
				_check("B: %s is a graded bench (belt spread %.2f m <= %.2f)" % [
						pad["name"], belt, pad["max_spread_m"]],
						belt <= float(pad["max_spread_m"]))
				_check("B: %s control -- natural relief beyond it spreads %.1f m" % [
						pad["name"], relief], relief > belt * 4.0)
			"shelf":
				var worst: float = 0.0
				for ang in [0.02, 0.04, 0.06]:
					var d: Vector3 = (Lay.cove_bearing_dir(Lay.COVE_BEARING_DEG, ang) as Vector3).normalized()
					var law_h: float = float(walker.call(d))
					worst = maxf(worst, absf(law_h - float(Lay.cove_shelf_h(ang, sea))))
				_check("B: %s follows the authored shelf (worst gap %.2f m <= %.2f)" % [
						pad["name"], worst, pad["max_gap_m"]],
						worst <= float(pad["max_gap_m"]))
			"rise":
				var east: Vector3 = Vector3(0, 1, 0).cross(pans).normalized()
				var rim: Vector3 = (pans * cos(float(Gen.SUN_PANS_ANG))
						+ east * sin(float(Gen.SUN_PANS_ANG))).normalized()
				var rise: float = float(walker.call(pans)) - float(walker.call(rim))
				_check("B: %s is the authored rise (%.1f m >= %.1f)" % [
						pad["name"], rise, pad["min_rise_m"]],
						rise >= float(pad["min_rise_m"]))


## C. The checker can fail: a hand-set Y fails it, the helper passes it.
## Both seats are PLANET-frame points (what the builders write), so neither
## subtracts the centre -- the residual law already reads them as radii.
func _control_leg(radius: float, walker: Callable) -> void:
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var dir: Vector3 = (Gen.SPAWN_CENTER as Vector3).normalized()
	var law_h: float = float(walker.call(dir))
	_check("C: the control direction stands on real relief (|h| %.1f m > 2 m)" % absf(law_h),
			absf(law_h) > 2.0)
	var by_hand: Vector3 = dir * (radius + LIFT_M)
	var by_law: Vector3 = GroundSeat.world(dir, radius, LIFT_M, walker)
	var hand_res: float = GroundSeat.residual(by_hand, radius, LIFT_M, walker)
	var law_res: float = GroundSeat.residual(by_law, radius, LIFT_M, walker)
	_check("C: a hand-set seat FAILS the law (residual %+.1f m)" % hand_res,
			absf(hand_res) > SEAT_TOL_M)
	_check("C: the helper's seat PASSES the law (residual %+.3f m)" % law_res,
			absf(law_res) <= 0.001)


## D. The static ratchet: a new hand-set Y fails before it boots.
func _static_leg() -> void:
	var law := RegEx.create_from_string(
			"walk_surface_h|terrain_h|ground_height|walk_height|ground_h|GroundProvider|GroundSeat")
	var seat := RegEx.create_from_string(
			"\\*\\s*\\(?\\s*[A-Za-z_]*radius[A-Za-z_]*\\s*(\\+|\\))")
	var scanned := 0
	var offenders: Array = []
	for path in _gd_files("res://"):
		var rel: String = str(path).trim_prefix("res://")
		if rel.begins_with("tests/") or rel.begins_with("tools/"):
			continue
		if rel in SEAT_SCAN_ALLOW:
			continue
		var text: String = FileAccess.get_file_as_string(path)
		if text.is_empty():
			continue
		scanned += 1
		if law.search(text) != null:
			continue
		for line in text.split("\n"):
			if seat.search(line) != null and line.contains("position"):
				offenders.append("%s: %s" % [rel, line.strip_edges()])
				break
	_check("D: the seat scan read the shipped scripts (%d files)" % scanned, scanned > 300)
	_check("D: no script seats content on a globe without a ground law (%s)" % str(offenders),
			offenders.is_empty())


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var entry: String = d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full: String = dir_path.path_join(entry)
			if d.current_is_dir():
				out.append_array(_gd_files(full))
			elif entry.ends_with(".gd"):
				out.append(full)
		entry = d.get_next()
	d.list_dir_end()
	return out


func _find_named(root: Node, pname: String) -> Node3D:
	if root.name == pname and root is Node3D:
		return root as Node3D
	for c in root.get_children():
		var hit: Node3D = _find_named(c, pname)
		if hit != null:
			return hit
	return null


func _spread(dir: Vector3, half_ang: float, walker: Callable) -> float:
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var north: Vector3 = dir.cross(east).normalized()
	var lo: float = float(walker.call(dir))
	var hi: float = lo
	for k in range(4):
		var t: Vector3 = (east * cos(TAU * float(k) / 4.0) + north * sin(TAU * float(k) / 4.0)).normalized()
		var d: Vector3 = (dir * cos(half_ang) + t * sin(half_ang)).normalized()
		var h: float = float(walker.call(d))
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo
