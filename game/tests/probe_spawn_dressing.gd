## probe_spawn_dressing -- what the player actually sees around the boot seat.
##
## Round 59 read the frames: "no tree or rock exists within 17 m of spawn and
## grass appears on one bearing only". This probe measures the dressing the
## scatter layer really produces around SPAWN_CENTER on the shipped 20 km
## planet, WITHOUT booting the globe: it derives the chunks the boot seat
## touches (the same `derive_fresh` the layer's own build path calls) and bins
## every site by its true distance from spawn. Two legs:
##
##   D  DISTANCE LADDER: trees / rocks / boulders / stones / tufts / details
##      per band (0-17, 17-50, 50-100, 100-320, 320-500 m) and the nearest
##      member of each family. A bare band with a populated band behind it is
##      a refusal law, not a density: the report names which.
##   G  THE CARPET: the chunks the boot band enqueues (viewer = spawn, the
##      same `_update_grass_band` the renderer calls), the blades each one
##      installs, and their bearing spread over 16 sectors. "One bearing only"
##      is a spread number here, not a picture.
##
## Run: godot --headless --path game --script res://tests/probe_spawn_dressing.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const DEPTH := 6
const RADIUS_M := 20000.0

const BANDS: Array = [17.0, 50.0, 100.0, 320.0, 500.0]
const SECTORS := 16

var _fails: int = 0


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


class ProbeLayer extends PropLayer:
	var carpet_batches: Array = []
	var carpet_keys: Array = []

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		carpet_batches.append(blades.duplicate())
		carpet_keys.append(node.name)
		return super._build_grass_batch(blades, node, key)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var parent := Node3D.new()
	get_root().add_child(parent)
	var layer = ProbeLayer.new()
	layer.configure(Provider.new(), RADIUS_M, parent)
	layer.chunk_depth = DEPTH

	var keys: Array = _seat_chunk_keys()
	print("spawn dressing: %d chunks touch the 500 m seat" % keys.size())
	_distance_leg(layer, keys)
	_belt_leg(layer, keys)
	_clearance_leg(layer)
	_carpet_leg(layer, keys)
	print("probe_spawn_dressing: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


## Every chunk that holds part of the widest band around spawn. A tangent
## GRID, not a sphere-wide fibonacci scan: a 250 m chunk subtends ~1.5e-4 sr,
## which 4000 whole-sphere samples mostly miss (measured 2026-12-11: the
## fibonacci scan found ONE chunk for the whole 500 m seat).
func _seat_chunk_keys() -> Array:
	var keys: Array = []
	var seen: Dictionary = {}
	var widest: float = float(BANDS[BANDS.size() - 1])
	var step: float = 25.0
	var n: int = int(ceil(widest / step))
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var dist_m: float = Vector2(float(i), float(j)).length() * step
			if dist_m > widest:
				continue
			var dir: Vector3 = _tangent_dir(dist_m, rad_to_deg(atan2(float(j), float(i))))
			var key: int = PropChunk.chunk_for_dir(dir, DEPTH)
			if seen.has(key):
				continue
			seen[key] = true
			keys.append(key)
	return keys


func _band_of(dist_m: float) -> int:
	for i in range(BANDS.size()):
		if dist_m <= float(BANDS[i]):
			return i
	return -1


func _distance_leg(layer, keys: Array) -> void:
	var fams: Array = ["tree", "rock", "boulder", "stone", "tuft", "detail"]
	var counts: Dictionary = {}
	var nearest: Dictionary = {}
	for f in fams:
		counts[f] = [0, 0, 0, 0, 0]
		nearest[f] = {"m": 1.0e9, "dir": Vector3.ZERO}
	for key in keys:
		var d: Dictionary = layer.derive_fresh(key)
		for inst in d.get("instances", []):
			var fam: String = _family_name(int(inst.get("family", -1)))
			if fam == "":
				continue
			var dist_m: float = inst["dir"].angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
			var b: int = _band_of(dist_m)
			if b >= 0:
				counts[fam][b] = int(counts[fam][b]) + 1
			if dist_m < float(nearest[fam]["m"]):
				nearest[fam] = {"m": dist_m, "dir": inst["dir"]}
		for st in d.get("stones", []):
			var dm: float = st["dir"].angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
			var bs: int = _band_of(dm)
			if bs >= 0:
				counts["stone"][bs] = int(counts["stone"][bs]) + 1
			if dm < float(nearest["stone"]["m"]):
				nearest["stone"] = {"m": dm, "dir": st["dir"]}
		for tf in d.get("tufts", []):
			var dt: float = tf["dir"].angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
			var bt: int = _band_of(dt)
			if bt >= 0:
				counts["tuft"][bt] = int(counts["tuft"][bt]) + 1
			if dt < float(nearest["tuft"]["m"]):
				nearest["tuft"] = {"m": dt, "dir": tf["dir"]}
	var bands_txt: String = " < ".join(PackedStringArray(BANDS.map(func(v): return "%.0f m" % float(v))))
	print("D1 distance ladder from the boot seat (0-%.0f, %s-500):" % [float(BANDS[0]), bands_txt])
	for f in fams:
		var arr: Array = counts[f]
		print("   %-8s %s   nearest %.1f m" % [f, str(arr), float(nearest[f]["m"])])
	print("D2 the reserve law: in_settlement_reserve(0 m)=%s (75 m)=%s (200 m)=%s (400 m)=%s  [set reserve %.0f m]" % [
		str(_in_settlement(layer, 0.0)), str(_in_settlement(layer, 75.0)),
		str(_in_settlement(layer, 200.0)), str(_in_settlement(layer, 400.0)),
		float(layer.provider.SETTLEMENT_RESERVE_M)])
	print("D3 paving radius: %.0f m (SPAWN_FLAT_FULL_ANG %.4f rad)" % [
		TerrainGen.plaza_flat_full_ang() * RADIUS_M, TerrainGen.plaza_flat_full_ang()])
	# THE ROUND-59 LAW: the boot view must grow scenery INSIDE the paving, not
	# only past it. Before round 61 the nearest tree was 323.7 m (outside the
	# whole 320 m flat disc) and stones 320.3 m.
	_ok("D4 a tree stands inside the paving (the round-59 bare disc)",
		float(nearest["tree"]["m"]) < TerrainGen.SPAWN_FLAT_FULL_ANG * RADIUS_M,
		"nearest %.1f m" % float(nearest["tree"]["m"]))
	_ok("D5 stones stand inside the paving",
		float(nearest["stone"]["m"]) < TerrainGen.SPAWN_FLAT_FULL_ANG * RADIUS_M,
		"nearest %.1f m" % float(nearest["stone"]["m"]))
	_ok("D6 the reserve itself stays clear (the village's own ground)",
		int(counts["tree"][0]) + int(counts["rock"][0]) + int(counts["boulder"][0]) == 0,
		"trees/rocks/boulders within the first bands: %d" %
		(int(counts["tree"][0]) + int(counts["rock"][0]) + int(counts["boulder"][0])))


func _in_settlement(layer, dist_m: float) -> bool:
	var dir: Vector3 = _tangent_dir(dist_m, 0.0)
	return bool(layer.provider.in_settlement_reserve(dir))


func _tangent_dir(dist_m: float, bearing_deg: float) -> Vector3:
	var reach: float = dist_m / RADIUS_M
	var east: Vector3 = Vector3(0, 1, 0).cross(TerrainGen.SPAWN_CENTER).normalized()
	var north: Vector3 = TerrainGen.SPAWN_CENTER.cross(east).normalized()
	var rad: float = deg_to_rad(bearing_deg)
	return (TerrainGen.SPAWN_CENTER + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


## What the boot view installs: every chunk in the grass band gets a carpet and
## the layer finishes all of them (the game spreads this over frames).
func _carpet_leg(layer, keys: Array) -> void:
	var enqueued: int = 0
	for key in keys:
		var center: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
		if center.angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M > PropLayer.GRASS_NEAR_M:
			continue
		var node := Node3D.new()
		node.name = "chunk_%d" % int(key)
		get_root().add_child(node)
		layer._grass_enqueue(int(key), node)
		enqueued += 1
		var guard: int = 0
		while layer._grass_jobs.has(int(key)) and guard < 400:
			layer._grass_advance(50.0)
			guard += 1
	var sectors: Array = []
	for _i in range(SECTORS):
		sectors.append(0)
	var within_100: int = 0
	var within_17: int = 0
	var total: int = 0
	for batch in layer.carpet_batches:
		for b in batch:
			total += 1
			var dist_m: float = b["dir"].angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
			if dist_m <= 100.0:
				within_100 += 1
			if dist_m <= 17.0:
				within_17 += 1
			var bearing: float = _bearing_of(b["dir"])
			var sector: int = int(floor(fmod(bearing + 360.0, 360.0) / (360.0 / SECTORS))) % SECTORS
			sectors[sector] = int(sectors[sector]) + 1
	var lit: int = 0
	for v in sectors:
		if int(v) > 0:
			lit += 1
	print("G1 %d chunks inside GRASS_NEAR_M (%.0f m); %d carpets installed, %d blades" % [
		enqueued, PropLayer.GRASS_NEAR_M, layer.carpet_batches.size(), total])
	print("G2 blades within 17 m: %d; within 100 m: %d" % [within_17, within_100])
	print("G3 bearing spread within the band: %d of %d sectors hold a blade -> %s" % [
		lit, SECTORS, str(sectors)])
	# THE ROUND-59 LAW: once the band's carpets have installed, the carpet is
	# 360 degrees around the seat. The frame caught the boot's first seconds,
	# when only the standing chunk's carpet existed (a wedge, not a bearing law);
	# this pins the finished state the streaming converges on.
	_ok("G4 the finished band covers every bearing (16 of 16 sectors)", lit == SECTORS,
		"%d of %d" % [lit, SECTORS])
	_ok("G5 blades stand under the boot seat", within_17 > 0, "%d within 17 m" % within_17)


## B: the authored props the reserve law does NOT cover are the village prop
## belt's scenery reach (the ankh / moon gate / bout stones sit on the paving,
## 240-320 m out) and the Concord pair at 7 m. A blocker on top of one is the
## collision the old whole-paving refusal existed to prevent, so this prints
## the nearest blocker to each and names a clash under 6 m.
const BELT: Array = [
	["VillageAnkh", -150.0, 240.0],
	["VillageMoonGate", -110.0, 320.0],
	["VillageBoutStones", 120.0, 280.0],
	["AncientDoor", -40.0, 7.0],
	["ConcordStone", 40.0, 7.0],
]


func _belt_leg(layer, keys: Array) -> void:
	var sites: Array = []
	for key in keys:
		var d: Dictionary = layer.derive_fresh(key)
		for rec in _all_sites(d):
			sites.append(rec)
	for entry in BELT:
		var dir: Vector3 = _tangent_dir(float(entry[2]), float(entry[1]))
		var best: String = "nothing"
		var best_m: float = 1.0e9
		for rec in sites:
			var m: float = (rec["dir"] as Vector3).angle_to(dir) * RADIUS_M
			if m < best_m:
				best_m = m
				best = str(rec["family"])
		var clash: String = "  CLASH" if best_m < 6.0 else ""
		print("B1 nearest blocker to %s (%.0f m out): %s at %.1f m%s" % [entry[0], float(entry[2]), best, best_m, clash])
		_ok("B1 %s keeps its ground (no blocker within 6 m)" % entry[0], best_m >= 6.0,
			"nearest %s at %.1f m" % [best, best_m])


## B2: the DRESSING above is graded at 6 m; this grades the CLEARANCE that
## produces it, at every authored seat. A stone forced 3 m inside a gate is
## refused by the law itself, and 8 m out the same family is allowed -- so the
## green B1 legs are a law and not luck, and the law is a clearance, not a
## blanket refusal of the whole belt.
func _clearance_leg(layer) -> void:
	var seats: Array = layer.provider.structure_seats()
	var in_refused: int = 0
	var out_allowed: int = 0
	var nearest_m: float = 1.0e9
	var nearest_covered_m: float = 1.0e9
	var uncovered: int = 0
	for seat in seats:
		var near: Vector3 = _offset_from(seat, 3.0)
		var far: Vector3 = _offset_from(seat, 8.0)
		if str(layer.provider.scatter_refusal(near, "stone")) != "":
			in_refused += 1
		if str(layer.provider.scatter_refusal(far, "stone")) != "structure":
			out_allowed += 1
		# WHICH law has to keep this seat's ground? A seat inside the
		# settlement reserve (the Concord pair, 7 m out) is already covered;
		# the belt beyond it is what this clearance exists for. Grading the
		# NEAREST seat against 75 m mixed the two and red-flagged working
		# ground: measured nearest seat 7.0 m, and that one is the reserve's.
		var to_spawn: float = (seat as Vector3).angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
		if layer.provider.in_settlement_reserve(seat):
			nearest_covered_m = minf(nearest_covered_m, to_spawn)
		else:
			uncovered += 1
			nearest_m = minf(nearest_m, to_spawn)
	print("B2 structure seats: %d authored, 3 m in refused by %d, 8 m out allowed by %d, nearest uncovered seat %.1f m from spawn (nearest reserve-covered %.1f m)" % [
		seats.size(), in_refused, out_allowed, nearest_m, nearest_covered_m])
	_ok("B2 an authored structure refuses a blocker inside its 6 m clearance",
		not seats.is_empty() and in_refused == seats.size(),
		"%d of %d" % [in_refused, seats.size()])
	_ok("B2 the clearance is 6 m, not the whole belt (8 m out is legal)",
		out_allowed == seats.size(), "%d of %d" % [out_allowed, seats.size()])
	_ok("B2 the seats the reserve cannot cover stand outside it",
		uncovered > 0 and nearest_m > 75.0,
		"%d uncovered seats, nearest %.1f m" % [uncovered, nearest_m])


## A direction `meters` away from `seat` along the surface (the planet's own
## arc, so the test asks the same distance the law converts).
func _offset_from(seat: Vector3, meters: float) -> Vector3:
	var axis: Vector3 = seat.cross(Vector3.UP)
	if axis.length() < 0.001:
		axis = seat.cross(Vector3.RIGHT)
	return (seat as Vector3).rotated(axis.normalized(), meters / RADIUS_M)


func _all_sites(d: Dictionary) -> Array:
	var out: Array = []
	for inst in d.get("instances", []):
		var fam: String = _family_name(int(inst.get("family", -1)))
		if fam != "":
			out.append({"dir": inst["dir"], "family": fam})
	for st in d.get("stones", []):
		out.append({"dir": st["dir"], "family": "stone"})
	for tf in d.get("tufts", []):
		out.append({"dir": tf["dir"], "family": "tuft"})
	return out


func _bearing_of(dir: Vector3) -> float:
	var east: Vector3 = Vector3(0, 1, 0).cross(TerrainGen.SPAWN_CENTER).normalized()
	var north: Vector3 = TerrainGen.SPAWN_CENTER.cross(east).normalized()
	return rad_to_deg(atan2(dir.dot(north), dir.dot(east)))


func _family_name(fam: int) -> String:
	match fam:
		PropLayer.FAMILY_TREE:
			return "tree"
		PropLayer.FAMILY_ROCK:
			return "rock"
		PropLayer.FAMILY_BOULDER:
			return "boulder"
		PropLayer.FAMILY_DETAIL:
			return "detail"
	return ""

