## probe_scatter_ground_law -- the scatter layer must know where the world's
## AUTHORED ground is. Two laws, both measured on the real provider:
##
##   R  ROAD RIBBON. The clipmap draws a plank deck along every cartway
##      (DECK_RIBBON_HALF wide). Nothing may stand on it: a tree, a boulder,
##      a pebble or a tuft growing through the deck is the "layers collide"
##      defect in its most visible form.
##   W  STANDING WATER. Only the trees and rocks ever asked the water surface;
##      details, stones and grass did not, so a flower or a grass blade could
##      grow on a riverbed under the sheet. Cattails and mycelium are the
##      shallow-water plants the marsh law wants, so they stay legal.
##
## Both legs are measured over the LIVE provider and both carry a positive
## control, so a green run cannot be a vacuous one (no road sampled / no water
## sampled would otherwise pass).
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

var _fails: int = 0
var _layer = null
var _prov = null


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var parent := Node3D.new()
	get_root().add_child(parent)
	_layer = PropLayer.new()
	_layer.configure(Provider.new(), RADIUS_M, parent)
	_layer.chunk_depth = DEPTH
	_prov = _layer.provider

	_road_leg()
	_water_leg()
	print("probe_scatter_ground_law: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## R: nothing stands on the drawn cartway ribbon, and the road really was
## sampled (positive control: the same chunks still grow trees off it).
func _road_leg() -> void:
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var keys: Array = []
	for spec in TerrainGen.road_specs_cached(seed):
		var path: PackedVector3Array = spec.path
		var i: int = 0
		while i < path.size():
			var k: int = PropChunk.chunk_for_dir(path[i], DEPTH)
			if not keys.has(k):
				keys.append(k)
			i += ROAD_STRIDE
	var on_deck := {"tree": 0, "rock": 0, "boulder": 0, "stone": 0, "detail": 0, "tuft": 0, "grass": 0}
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
			if _ribbon_offset_m(st["dir"], seed) <= TerrainGen.ROAD_RIBBON_HALF_ANG * RADIUS_M:
				on_deck["stone"] = int(on_deck["stone"]) + 1
		for tf in d.get("tufts", []):
			if _ribbon_offset_m(tf["dir"], seed) <= TerrainGen.ROAD_RIBBON_HALF_ANG * RADIUS_M:
				on_deck["tuft"] = int(on_deck["tuft"]) + 1
		for gb in d.get("grass", []):
			if _ribbon_offset_m(gb["dir"], seed) <= TerrainGen.ROAD_RIBBON_HALF_ANG * RADIUS_M:
				on_deck["grass"] = int(on_deck["grass"]) + 1
	var total: int = 0
	for v in on_deck.values():
		total += int(v)
	_ok("R1 the road was sampled (chunks along every cartway)", keys.size() > 20, "%d chunks" % keys.size())
	_ok("R2 the road's own chunks grow trees off the ribbon (control)", off_deck_trees > 0, "%d trees" % off_deck_trees)
	_ok("R3 NOTHING stands on the drawn ribbon", total == 0, "%s%s" % [str(on_deck), ("  worst: " + worst) if worst != "" else ""])


## W: no grass or land detail under standing water; cattails and mycelium are
## the marsh plants and stay legal. Non-vacuous: the sample must contain water.
func _water_leg() -> void:
	var wet_chunks: int = 0
	var drowned := {"grass": 0, "detail": 0, "stone": 0}
	var worst: String = ""
	var worst_depth: float = 0.0
	for i in range(WATER_CHUNKS):
		var dir: Vector3 = _fib_dir(i, WATER_CHUNKS)
		var key: int = PropChunk.chunk_for_dir(dir, DEPTH)
		var d: Dictionary = _layer.derive_fresh(key)
		var chunk_wet: bool = false
		for gb in d.get("grass", []):
			var depth: float = _water_depth(gb["dir"], float(gb["h"]))
			if depth > PropLayer.WATER_MARGIN:
				chunk_wet = true
				drowned["grass"] = int(drowned["grass"]) + 1
				if depth > worst_depth:
					worst_depth = depth
					worst = "grass %.2f m under" % depth
		for inst in d.get("instances", []):
			if int(inst.get("family", -1)) != PropLayer.FAMILY_DETAIL:
				continue
			var kind: int = int(inst.get("kind", -1))
			if kind == PropLayer.KIND_CATTAIL or kind == PropLayer.KIND_MYCELIUM:
				continue
			var depth2: float = _water_depth(inst["dir"], float(inst["h"]))
			if depth2 > PropLayer.WATER_MARGIN:
				chunk_wet = true
				drowned["detail"] = int(drowned["detail"]) + 1
				if depth2 > worst_depth:
					worst_depth = depth2
					worst = "detail %.2f m under" % depth2
		for st in d.get("stones", []):
			if _water_depth(st["dir"], float(st["h"])) > PropLayer.WATER_MARGIN:
				chunk_wet = true
		if chunk_wet:
			wet_chunks += 1
	_ok("W1 the sample reached standing water (control)", wet_chunks > 0, "%d of %d chunks wet" % [wet_chunks, WATER_CHUNKS])
	_ok("W2 no grass under standing water", int(drowned["grass"]) == 0, "%d blades" % int(drowned["grass"]))
	_ok("W3 no land detail under standing water", int(drowned["detail"]) == 0,
		"%d sites%s" % [int(drowned["detail"]), ("  worst: " + worst) if worst != "" else ""])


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


## Metres from the nearest cartway centreline (the corridor weight's inverse).
func _ribbon_offset_m(dir: Vector3, seed: PackedByteArray) -> float:
	var st: Vector3 = TerrainGen.road_state_at(dir, seed)
	if st.x <= 0.0:
		return 1.0e9
	return (1.0 - st.x) * TerrainGen.ROAD_ANG * RADIUS_M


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
