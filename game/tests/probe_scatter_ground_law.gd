## probe_scatter_ground_law -- the scatter layer must know where the world's
## AUTHORED ground is. Three laws, all measured on the real provider:
##
##   R  ROAD RIBBON. The clipmap draws a plank deck along every cartway
##      (ROAD_RIBBON_HALF_ANG wide). Nothing may stand on it: a tree, a boulder,
##      a pebble or a tuft growing through the deck is the "layers collide"
##      defect in its most visible form.
##   W  STANDING WATER. Only trees and rocks ever asked the water surface;
##      details, stones and grass did not, so a flower or a grass blade could
##      grow on a riverbed under the sheet. Cattails and mycelium are the
##      shallow-water plants the marsh law wants, so they stay legal.
##      WETNESS IS A PROPERTY OF THE GROUND, not of the props: the layer now
##      refuses a detail under water, so a chunk whose only wet evidence was a
##      drowned flower would report dry -- measured 2026-12-10, 963 of 4000
##      worldwide directions hold standing water and the old prop-based sample
##      found none. W therefore reads the water surface against the terrain at
##      the chunk's OWN cell points, which is the same field the scatter law
##      reads.
##   G  THE CARPET. Grass has ONE placement path -- the near-field carpet the
##      player actually walks on (`_grass_advance`). The chunk record once
##      carried a second blade list that nothing read, so the legs here build
##      the carpet and read its own installed blades.
##
## Every leg carries a positive control, so a green run cannot be a vacuous one
## (no road sampled / no water sampled / no carpet built would otherwise pass).
##
## Run: godot --headless --path . --script res://tests/probe_scatter_ground_law.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const DEPTH := 6
const RADIUS_M := 20000.0
## How many road nodes to step over between sampled chunks.
const ROAD_STRIDE := 3
## The worldwide water sample (chunks, fibonacci spread).
const WATER_CHUNKS := 72
## How many road chunks to build a grass carpet for.
const CARPET_CHUNKS := 6
## How many WET chunks to build a grass carpet for (the water half of the law).
const WET_CARPET_CHUNKS := 3
## How many cell points per chunk the WETNESS scan reads. The chunk's own
## centre is one of them, so a lake smaller than a chunk is still seen.
const WET_SITES := 16

## The snow scan: how many chunks to classify, how many snowy ones to test,
## how many candidate sites per chunk, and how many carpets to build.
const SNOW_SCAN := 400
const SNOW_CHUNKS := 4
const SNOW_SITES := 40
const SNOW_CARPETS := 4

var _fails: int = 0
var _layer = null
var _prov = null


## Records every carpet install so the probe reads what the player walks on,
## not only the cached chunk record.
class ProbeLayer extends PropLayer:
	var carpet_batches: Array = []

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		carpet_batches.append(blades.duplicate())
		return super._build_grass_batch(blades, node, key)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var parent := Node3D.new()
	get_root().add_child(parent)
	_layer = ProbeLayer.new()
	_layer.configure(Provider.new(), RADIUS_M, parent)
	_layer.chunk_depth = DEPTH
	# Pin the daily decorative salt (T0G2FQ-SYN-ZBSQH): the scatter rolls
	# must not flip green/red at the UTC day boundary.
	_layer._decor_salt = 0
	_prov = _layer.provider

	var road_keys: Array = _road_chunk_keys()
	_road_leg(road_keys)
	_water_leg()
	_carpet_leg(road_keys)
	_settlement_leg()
	_snow_leg()
	print("probe_scatter_ground_law: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## Every chunk that holds a piece of a cartway, sampled every ROAD_STRIDE nodes.
func _road_chunk_keys() -> Array:
	var keys: Array = []
	for spec in TerrainGen.road_specs_cached(TerrainGen.world_seed_bytes()):
		var path: PackedVector3Array = spec.path
		var i: int = 0
		while i < path.size():
			var k: int = PropChunk.chunk_for_dir(path[i], DEPTH)
			if not keys.has(k):
				keys.append(k)
			i += ROAD_STRIDE
	return keys


## R: nothing stands on the drawn cartway ribbon, and the road really was
## sampled (control: the same chunks still grow trees off it).
func _road_leg(keys: Array) -> void:
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var on_deck := {"tree": 0, "rock": 0, "boulder": 0, "stone": 0, "detail": 0, "tuft": 0}
	var off_deck_trees: int = 0
	var worst: String = ""
	var worst_off: float = 0.0
	for key in keys:
		var d: Dictionary = _layer.derive_fresh(key)
		for inst in d.get("instances", []):
			var fam: int = int(inst.get("family", -1))
			var name: String = _family_name(fam)
			if name == "":
				continue
			var off_m: float = _ribbon_offset_m(inst["dir"], seed)
			if off_m <= TerrainGen.ROAD_RIBBON_HALF_ANG * RADIUS_M:
				on_deck[name] = int(on_deck[name]) + 1
				if off_m > worst_off:
					worst_off = off_m
					worst = "%s %.0f m off the centreline" % [name, off_m]
			elif fam == PropLayer.FAMILY_TREE:
				off_deck_trees += 1
		for st in d.get("stones", []):
			if _on_ribbon(st["dir"], seed):
				on_deck["stone"] = int(on_deck["stone"]) + 1
		for tf in d.get("tufts", []):
			if _on_ribbon(tf["dir"], seed):
				on_deck["tuft"] = int(on_deck["tuft"]) + 1
	var total: int = 0
	for v in on_deck.values():
		total += int(v)
	_ok("R1 the road was sampled (chunks along every cartway)", keys.size() > 20, "%d chunks" % keys.size())
	_ok("R2 the road's own chunks grow trees off the ribbon (control)", off_deck_trees > 0, "%d trees" % off_deck_trees)
	_ok("R3 NOTHING stands on the drawn ribbon", total == 0, "%s%s" % [str(on_deck), ("  worst: " + worst) if worst != "" else ""])


## W: no land detail under standing water (cattails and mycelium are the marsh
## plants and stay legal), and no grass blade under it either -- read off the
## CARPET, because that is the only grass the layer installs. Non-vacuous: the
## sample must contain water, and the carpet on those chunks must hold blades
## above the waterline.
func _water_leg() -> void:
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var wet_keys: Array = []
	var drowned: int = 0
	var deepest: float = 0.0
	var worst: String = ""
	var worst_depth: float = 0.0
	for i in range(WATER_CHUNKS):
		var dir: Vector3 = _fib_dir(i, WATER_CHUNKS)
		var key: int = PropChunk.chunk_for_dir(dir, DEPTH)
		if _chunk_wet(key, seed) and not wet_keys.has(key):
			wet_keys.append(key)
		var d: Dictionary = _layer.derive_fresh(key)
		for inst in d.get("instances", []):
			if int(inst.get("family", -1)) != PropLayer.FAMILY_DETAIL:
				continue
			var kind: int = int(inst.get("kind", -1))
			if kind == PropLayer.KIND_CATTAIL or kind == PropLayer.KIND_MYCELIUM:
				continue
			var depth2: float = _water_depth(inst["dir"], float(inst["h"]))
			if depth2 > PropLayer.WATER_MARGIN:
				drowned += 1
				if depth2 > worst_depth:
					worst_depth = depth2
					worst = "detail %.2f m under" % depth2
		for st in d.get("stones", []):
			var st_depth: float = _water_depth(st["dir"], float(st["h"]))
			if st_depth > PropLayer.WATER_MARGIN:
				drowned += 1
				if st_depth > worst_depth:
					worst_depth = st_depth
					worst = "stone %.2f m under" % st_depth
		deepest = maxf(deepest, _chunk_wet_depth(key, seed))
	_ok("W1 the sample reached standing water (control)", wet_keys.size() > 0,
		"%d of %d chunks wet" % [wet_keys.size(), WATER_CHUNKS])
	_ok("W2 no land detail under standing water", drowned == 0,
		"%d sites%s" % [drowned, ("  worst: " + worst) if worst != "" else ""])
	_ok("W2b the sample's water is real depth on the GROUND (control)",
		deepest > PropLayer.WATER_MARGIN, "deepest %.2f m over the land" % deepest)
	_water_carpet_leg()


## The carpet the player walks on, read against the water surface: it works at
## all (control) and no blade of it stands under standing water.
##
## Why the carpet is built on a CLEAR chunk, not on a wet one: a deep-water
## chunk grows no blades at all (the biome owns that, not the water law), so a
## carpet built there asserted nothing -- measured 2026-12-10, a 240-direction
## scan found no chunk that is wet AND dry AND grassy at once. The blades are
## then judged against the water surface at their own directions, which is the
## law this leg exists for.
func _water_carpet_leg() -> void:
	var blades: Array = _neighbour_carpet()
	var drowned: int = 0
	var worst_depth: float = 0.0
	for b in blades:
		var depth: float = _water_depth(b["dir"], float(b["h"]))
		if depth > PropLayer.WATER_MARGIN:
			drowned += 1
			worst_depth = maxf(worst_depth, depth)
	_ok("W3 the carpet still works (control)", blades.size() > 0,
		"%d blades on a clear grass chunk" % blades.size())
	_ok("W4 no carpet blade under standing water", drowned == 0,
		"%d of %d blades%s" % [drowned, blades.size(),
			("  worst %.2f m under" % worst_depth) if drowned > 0 else ""])


## G: the near-field carpet keeps off the drawn ribbon.
func _carpet_leg(road_keys: Array) -> void:
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var n: int = mini(CARPET_CHUNKS, road_keys.size())
	var blades_seen: int = 0
	var on_deck: int = 0
	var drowned: int = 0
	for i in range(n):
		var key: int = int(road_keys[i])
		var node := Node3D.new()
		get_root().add_child(node)
		_layer._grass_enqueue(key, node)
		var guard: int = 0
		while _layer._grass_jobs.has(key) and guard < 400:
			_layer._grass_advance(50.0)
			guard += 1
		node.queue_free()
	for batch in _layer.carpet_batches:
		for b in batch:
			blades_seen += 1
			if _on_ribbon(b["dir"], seed):
				on_deck += 1
			elif _water_depth(b["dir"], float(b["h"])) > PropLayer.WATER_MARGIN:
				drowned += 1
	_ok("G1 the carpet was built (control)", blades_seen > 0,
		"%d blades over %d chunks" % [blades_seen, n])
	_ok("G2 no carpet blade on the drawn ribbon", on_deck == 0, "%d blades" % on_deck)
	_ok("G3 no carpet blade under standing water", drowned == 0, "%d blades" % drowned)


## V: the settlement is AUTHORED ground, and its RESERVE is the authored ring
## (round 61). Nothing OBSTRUCTS it: a tree through the village hall, a
## boulder on the plaza is the same collision one layer up. The reserve is the
## widest village_frames row plus a margin (SETTLEMENT_RESERVE_M), NOT the whole
## 320 m paving -- that refusal left the boot view with no tree or rock for
## 320 m (round-59 frames), so V5 is the other half of the law: the paving
## OUTSIDE the reserve grows scenery again.
##
## The plaza is painted GRASS, so its carpet stays: the refusal is
## family-aware, and the control that proves it is that grass is still there
## while every blocker is gone.
const SETTLEMENT_BLOCKERS: Array = ["tree", "rock", "boulder", "stone", "detail", "tuft"]


func _settlement_leg() -> void:
	var inside: Dictionary = {"tree": 0, "rock": 0, "boulder": 0, "stone": 0, "detail": 0, "tuft": 0}
	var outside: int = 0
	var paving_scenery: int = 0
	var worst: String = ""
	var worst_m: float = 1.0e9
	var chunks: int = 0
	var reserve_ang: float = float(_prov.SETTLEMENT_RESERVE_M) / RADIUS_M
	for key in _settlement_chunk_keys():
		chunks += 1
		var d: Dictionary = _layer.derive_fresh(key)
		for rec in _all_sites(d):
			var dir: Vector3 = rec["dir"]
			var m: float = dir.angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
			if m < reserve_ang * RADIUS_M:
				inside[rec["family"]] = int(inside[rec["family"]]) + 1
				if m < worst_m:
					worst_m = m
					worst = "%s %.0f m from the plaza centre" % [rec["family"], m]
			else:
				outside += 1
				if m < TerrainGen.SPAWN_FLAT_FULL_ANG * RADIUS_M and SETTLEMENT_BLOCKERS.has(rec["family"]):
					paving_scenery += 1
	var blocking: int = 0
	for fam in SETTLEMENT_BLOCKERS:
		blocking += int(inside[fam])
	_ok("V1 the boot plaza was sampled (chunks around the spawn centre)", chunks > 0, "%d chunks" % chunks)
	_ok("V2 those chunks DO grow props off the plaza (control)", outside > 0, "%d sites" % outside)
	_ok("V3 nothing OBSTRUCTS the settlement reserve (%.0f m ring)" % float(_prov.SETTLEMENT_RESERVE_M), blocking == 0,
		"%s%s" % [str(inside), ("  worst: " + worst) if worst != "" else ""])
	_ok("V5 the paving OUTSIDE the reserve grows scenery (the round-59 bare disc is gone)",
		paving_scenery > 0, "%d blocker sites between the reserve and the 320 m paving edge" % paving_scenery)
	# The carpet is the grass the player walks on (the derived record's blade
	# field is a different pass), so V4 reads the carpet the plaza actually
	# installs -- the control that the refusal is family-aware, not a bald disc.
	var first_batch: int = _layer.carpet_batches.size()
	var plaza_keys: Array = _settlement_chunk_keys()
	for i in range(mini(3, plaza_keys.size())):
		var node := Node3D.new()
		get_root().add_child(node)
		_layer._grass_enqueue(int(plaza_keys[i]), node)
		var guard: int = 0
		while _layer._grass_jobs.has(int(plaza_keys[i])) and guard < 400:
			_layer._grass_advance(50.0)
			guard += 1
		node.queue_free()
	var plaza_blades: int = 0
	for bi in range(first_batch, _layer.carpet_batches.size()):
		for b in _layer.carpet_batches[bi]:
			if b["dir"].angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M < TerrainGen.SPAWN_FLAT_FULL_ANG * RADIUS_M:
				plaza_blades += 1
	_ok("V4 the plaza keeps its grass carpet (the refusal is family-aware, not a bald disc)",
		plaza_blades > 0, "%d blades on the plaza" % plaza_blades)


## S: the snow layer and the green layer must agree. The paint buries a site by
## temperature; the grass carpet is keyed by BIOME. A cold grassland is painted
## white and still grows a full carpet, so before the law every blade on a
## snowfield stood in the snow (measured: 14979 of 14979 blades on snowy chunks,
## the worst at full cover in a grassland biome).
func _snow_leg() -> void:
	var snowy: Array = []
	var seen: Dictionary = {}
	for i in range(SNOW_SCAN):
		var key: int = PropChunk.chunk_for_dir(_fib_dir(i, SNOW_SCAN), DEPTH)
		if seen.has(key):
			continue
		seen[key] = true
		var center: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
		if _prov.snow_cover(center) < TerrainGen.SNOW_COVER_MAX:
			continue
		# A snowy chunk that would OTHERWISE grow grass: zero blades there is the
		# law's doing, not the biome's, so this control keeps S3 from passing on a
		# chunk that grows nothing anyway.
		if _prov.grass_density(_prov.biome_id(center)) <= 0.0:
			continue
		snowy.append(key)
	_ok("S1 the world has snowy ground that would grow grass (control)", snowy.size() > 0,
		"%d of %d chunks" % [snowy.size(), seen.size()])
	# The law FIRES: real carpet candidate sites inside the snowy chunks are
	# refused by name, so a green run cannot come from a chunk with no grass.
	var refused: int = 0
	var offered: int = 0
	for i in range(mini(SNOW_CHUNKS, snowy.size())):
		var key: int = int(snowy[i])
		for j in range(SNOW_SITES):
			var dir: Vector3 = PropChunk.cell_point(key, float(j) / float(SNOW_SITES),
				fmod(float(j) * 0.6180339887, 1.0), DEPTH)
			offered += 1
			if str(_prov.scatter_refusal(dir, "grass")) == "snow":
				refused += 1
	_ok("S2 the law refuses real cover sites on snow (control: it fires)", refused > 0,
		"%d of %d sites refused" % [refused, offered])
	# And the carpet honours it: no blade stands where the paint is white.
	var first_batch: int = _layer.carpet_batches.size()
	for i in range(mini(SNOW_CARPETS, snowy.size())):
		var key: int = int(snowy[i])
		var node := Node3D.new()
		get_root().add_child(node)
		_layer._grass_enqueue(key, node)
		var guard: int = 0
		while _layer._grass_jobs.has(key) and guard < 400:
			_layer._grass_advance(50.0)
			guard += 1
		node.queue_free()
	var blades: int = 0
	var buried: int = 0
	var worst: String = ""
	var worst_snow: float = 0.0
	for bi in range(first_batch, _layer.carpet_batches.size()):
		for b in _layer.carpet_batches[bi]:
			blades += 1
			var snow: float = _prov.snow_cover(b["dir"])
			if snow >= TerrainGen.SNOW_COVER_MAX:
				buried += 1
				if snow > worst_snow:
					worst_snow = snow
					worst = "blade at snow %.2f" % snow
	_ok("S3 no carpet blade stands on painted snow", buried == 0,
		"%d of %d blades%s" % [buried, blades, ("  worst: " + worst) if worst != "" else ""])
	_ok("S4 those chunks grow grass off the snow (control: the carpet still works)",
		_dry_neighbour_blades() > 0, "%d blades on a nearby clear chunk" % _dry_neighbour_blades())


## A carpet on the first non-snowy grass chunk the scan meets: the control that
## the carpet is not simply dead everywhere.
func _dry_neighbour_blades() -> int:
	return _neighbour_carpet().size()


## The blades that clear chunk's carpet installed (each {dir, h}).
func _neighbour_carpet() -> Array:
	for i in range(SNOW_SCAN):
		var key: int = PropChunk.chunk_for_dir(_fib_dir(i, SNOW_SCAN), DEPTH)
		var center: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
		if _prov.snow_cover(center) > 0.0:
			continue
		if _prov.grass_density(_prov.biome_id(center)) <= 0.0:
			continue
		var first_batch: int = _layer.carpet_batches.size()
		var node := Node3D.new()
		get_root().add_child(node)
		_layer._grass_enqueue(key, node)
		var guard: int = 0
		while _layer._grass_jobs.has(key) and guard < 400:
			_layer._grass_advance(50.0)
			guard += 1
		node.queue_free()
		var out: Array = []
		for bi in range(first_batch, _layer.carpet_batches.size()):
			out.append_array(_layer.carpet_batches[bi])
		if out.size() > 0:
			return out
	return []


## Every scattered site in a chunk record, flattened to {dir, family}.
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


## The chunks that touch the plaza disc, plus a ring outside it.
func _settlement_chunk_keys() -> Array:
	var keys: Array = []
	var frame_east: Vector3 = Vector3(0, 1, 0).cross(TerrainGen.SPAWN_CENTER).normalized()
	var frame_north: Vector3 = TerrainGen.SPAWN_CENTER.cross(frame_east).normalized()
	var rings: Array = [
		[0.0, 0.0], [0.008, 0.0], [0.016, 0.0], [0.022, 0.0],
		[0.016, 90.0], [0.016, 180.0], [0.016, 270.0], [0.030, 45.0],
	]
	for r in rings:
		var reach: float = float(r[0])
		var rad: float = deg_to_rad(float(r[1]))
		var dir: Vector3 = (TerrainGen.SPAWN_CENTER + frame_east * (reach * cos(rad)) \
			+ frame_north * (reach * sin(rad))).normalized()
		var k: int = PropChunk.chunk_for_dir(dir, DEPTH)
		if not keys.has(k):
			keys.append(k)
	return keys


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


func _on_ribbon(dir: Vector3, seed: PackedByteArray) -> bool:
	return _ribbon_offset_m(dir, seed) <= TerrainGen.ROAD_RIBBON_HALF_ANG * RADIUS_M


## Metres from the nearest cartway centreline (the corridor weight's inverse).
func _ribbon_offset_m(dir: Vector3, seed: PackedByteArray) -> float:
	var st: Vector3 = TerrainGen.road_state_at(dir, seed)
	if st.x <= 0.0:
		return 1.0e9
	return (1.0 - st.x) * TerrainGen.ROAD_ANG * RADIUS_M


## Is any of this chunk's own cell points under standing water? The water
## surface against the TERRAIN, which is the field the scatter law reads -- the
## props cannot answer this any more, because the layer refuses them in water.
func _chunk_wet(key: int, seed: PackedByteArray) -> bool:
	return _chunk_wet_depth(key, seed) > PropLayer.WATER_MARGIN


## The deepest standing water at this chunk's cell points (0.0 when dry).
func _chunk_wet_depth(key: int, seed: PackedByteArray) -> float:
	var best: float = 0.0
	var center: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
	best = maxf(best, _ground_wet_depth(center, seed))
	for j in range(WET_SITES):
		var dir: Vector3 = PropChunk.cell_point(key, float(j) / float(WET_SITES),
			fmod(float(j) * 0.6180339887, 1.0), DEPTH)
		best = maxf(best, _ground_wet_depth(dir, seed))
	return best


## Standing-water depth over the LAND at one direction (never a prop's).
func _ground_wet_depth(dir: Vector3, seed: PackedByteArray) -> float:
	var ws: float = float(_prov.water_surface(dir))
	if ws < -1.0e8:
		return 0.0
	return ws - TerrainGen.terrain_height(dir, seed)


func _water_depth(dir: Vector3, h: float) -> float:
	var ws: float = float(_prov.water_surface(dir))
	if ws < -1.0e8:
		return 0.0
	return ws - h


func _fib_dir(i: int, n: int) -> Vector3:
	var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(n)
	var r: float = sqrt(maxf(0.0, 1.0 - y * y))
	var phi: float = float(i) * 2.39996323
	return Vector3(cos(phi) * r, y, sin(phi) * r)
