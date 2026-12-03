## The rock FIELD gate (the density layer under the landmark rocks).
##
## Rocks ship in two layers: `rock_specs` (per-face landmarks, rare and
## large) and `rock_field_specs` (a per-chunk density). The field exists
## because the landmark layer was written for the retired whole-face
## streamer: 26 per 251 km2 is 0.1/km2, so a clipmap boot built 97 chunks
## and showed ZERO rocks. This test pins the four things that make the
## field a law rather than a scatter:
##
##   1. it is DENSITY-DRIVEN, and the density is the terrain's logic:
##      highland (alpine/tundra/badlands) is stonier than a grassland
##      plain -- the ordering, measured on chunks, not read off the table;
##   2. it COVERS every land biome (a row that never fires is dead data);
##   3. it is DETERMINISTIC (same chunk key -> same rocks, every boot);
##   4. the WALK LAW SEES IT: `rock_top_height` at a field rock's own
##      direction is the cap height, so a rock you see is a rock you ride
##      (the renderer and the walker read one list).
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const SAMPLES := 4000
## Density rows that must fire on most chunks they own.
const ROCKY := [TerrainGen.BiomeId.ALPINE, TerrainGen.BiomeId.BADLANDS, TerrainGen.BiomeId.TUNDRA]

var _ok: bool = true


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var per_biome: Dictionary = {}
	var keys: Dictionary = {}
	var golden: float = 2.399963229728653
	for i in range(SAMPLES):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(SAMPLES)
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = golden * float(i)
		var d := Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
		keys[PropChunk.chunk_for_dir(d, TerrainGen.ROCK_FIELD_DEPTH)] = true
	var sea: float = TerrainGen.sea_level(seed_b)
	var wet: int = 0
	for k in keys.keys():
		var center: Vector3 = PropChunk.chunk_center_dir(k, TerrainGen.ROCK_FIELD_DEPTH)
		var bid: int = TerrainGen.climate_biome_id(center, seed_b)
		if not per_biome.has(bid):
			per_biome[bid] = {"chunks": 0, "rocky": 0, "rocks": 0}
		var row: Dictionary = per_biome[bid]
		row["chunks"] = int(row["chunks"]) + 1
		var specs: Array = TerrainGen.rock_field_specs(seed_b, k)
		if not specs.is_empty():
			row["rocky"] = int(row["rocky"]) + 1
			row["rocks"] = int(row["rocks"]) + specs.size()
		for s in specs:
			if TerrainGen.terrain_height(s.dir, seed_b) < sea - 0.6:
				wet += 1
	_keep(wet == 0, "no field rock below the waterline (%d wet)" % wet)
	_check_coverage(per_biome)
	_check_ordering(per_biome)
	_check_determinism(seed_b, keys.keys())
	_check_walk_law(seed_b)
	if _ok:
		print("rock field: %d checks, ALL PASS" % 5)
	quit(0 if _ok else 1)


func _keep(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS " + msg)
	else:
		print("  FAIL " + msg)
		push_error("FAIL: " + msg)
		_ok = false


## Every biome with a density row must actually grow rocks somewhere.
func _check_coverage(per_biome: Dictionary) -> void:
	var dead: Array = []
	var names: Array = []
	for bid in TerrainGen.ROCK_FIELD_DENSITY_KM2.keys():
		if per_biome.has(bid):
			names.append("%s %.2f" % [str(bid), _rate(per_biome, bid)])
	print("  [table] rocks/chunk: " + ", ".join(names))
	for bid in TerrainGen.ROCK_FIELD_DENSITY_KM2.keys():
		var row = per_biome.get(bid)
		if row == null or int(row["chunks"]) < 5:
			continue  # the sweep did not visit this band enough to judge
		if int(row["rocks"]) == 0:
			dead.append(str(bid))
	_keep(dead.is_empty(), "every density row fires (dead rows: %s)" % str(dead))


## The terrain's own logic: stony highlands out-rock the green lowlands.
func _check_ordering(per_biome: Dictionary) -> void:
	var alpine: float = _rate(per_biome, TerrainGen.BiomeId.ALPINE)
	var badlands: float = _rate(per_biome, TerrainGen.BiomeId.BADLANDS)
	var tundra: float = _rate(per_biome, TerrainGen.BiomeId.TUNDRA)
	var grass: float = _rate(per_biome, TerrainGen.BiomeId.GRASSLAND)
	var rocky_ok: bool = true
	for bid in ROCKY:
		if _rate(per_biome, bid) < 0.15:
			rocky_ok = false
	_keep(rocky_ok, "rocky bands are dense (alpine %.2f, badlands %.2f, tundra %.2f rocks/chunk)" % [
		alpine, badlands, tundra])
	_keep(grass > 0.0 and grass < alpine and grass < badlands,
		"highlands out-rock the plain (grassland %.2f < alpine %.2f rocks/chunk)" % [grass, alpine])


func _rate(per_biome: Dictionary, bid: int) -> float:
	var row = per_biome.get(bid)
	if row == null or int(row["chunks"]) == 0:
		return 0.0
	return float(row["rocks"]) / float(row["chunks"])


## Same key, same rocks: the seed law, checked on real chunks.
func _check_determinism(seed_b: PackedByteArray, keys: Array) -> void:
	var same: bool = true
	var n: int = mini(64, keys.size())
	for i in range(n):
		var k: int = int(keys[i])
		var a: Array = TerrainGen.rock_field_specs(seed_b, k)
		var b: Array = TerrainGen.rock_field_specs(seed_b, k)
		if a.size() != b.size():
			same = false
			break
		for j in range(a.size()):
			if a[j].dir != b[j].dir or a[j].scale != b[j].scale:
				same = false
				break
	_keep(same, "same chunk key derives the same rocks (%d chunks)" % n)


## The walk law reads the field: a rock's own direction carries its cap.
func _check_walk_law(seed_b: PackedByteArray) -> void:
	var checked: int = 0
	var agreed: int = 0
	var golden: float = 2.399963229728653
	for i in range(600):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / 600.0
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = golden * float(i)
		var d := Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
		var k: int = PropChunk.chunk_for_dir(d, TerrainGen.ROCK_FIELD_DEPTH)
		var specs: Array = TerrainGen.rock_field_specs(seed_b, k)
		if specs.is_empty():
			continue
		var s = specs[0]
		checked += 1
		var face: int = PropChunk.face_of(k)
		var cap: float = TerrainGen.rock_top_height(s.dir, seed_b, face, TerrainGen.ROCK_FIELD_RADIUS)
		var want: float = TerrainGen.ROCK_EMBED + TerrainGen.ROCK_RADIUS * float(s.scale)
		if cap >= want - 0.001:
			agreed += 1
		if checked >= 40:
			break
	_keep(checked > 0 and agreed == checked,
		"the walk law rides every field rock it renders (%d/%d)" % [agreed, checked])
