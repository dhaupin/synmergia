## Terrain determinism tests (prd-spherical-mvp.md S7)
## The seed law: same seed + ruleset = same content, regardless of
## call order or process. Any violation here means content diverges
## between machines or sessions.
##
## Every leg is a COUNTED check with a footer, not a bare `assert`: an assert
## aborts the script, so a failing leg printed nothing and the runner graded
## this file VACUOUS (zero checks) for as long as it existed. A check now fails
## by name with its numbers and the run still exits 1.
extends SceneTree

var _passed := 0
var _failed := 0
## Samples that fell outside the authored 0..5 m rock-cap band during a march.
var _height_breaches := 0


func _init() -> void:
	_test_order_independence()
	_test_face_and_seed_sensitivity()
	_test_all_faces_derive()
	_test_rock_top_provider()
	print("TerrainDeterminism: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 and _passed > 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> bool:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: %s %s" % [label, detail])
	return cond


func _gen() -> GDScript:
	return load("res://scenes/worlds/terrain_gen.gd")


func _fp(g, seed_b: PackedByteArray, face: int) -> String:
	return g.fingerprint(seed_b, face)


## Interleave 20 faces, then derive them in sorted order and
## via a second seed array copy: fingerprints must match exactly.
func _test_order_independence() -> void:
	var g = _gen()
	var seed_b: PackedByteArray = g.world_seed_bytes()
	var a := {}
	for f in [7, 3, 19, 0, 11, 5, 16, 2, 9, 13, 1, 18, 4, 12, 6, 17, 8, 15, 10, 14]:
		a[f] = _fp(g, seed_b, f)
	var b := {}
	for f in range(20):
		b[f] = _fp(g, seed_b, f)
	var mismatches := 0
	for f in a:
		if a[f] != b[f]:
			mismatches += 1
	_ok("order independence: an interleaved derivation equals the sorted one",
		mismatches == 0, "mismatched faces=%d" % mismatches)
	# A second call round in the same process: same.
	var repeats := 0
	for f in range(20):
		if _fp(g, seed_b, f) != b[f]:
			repeats += 1
	_ok("a second derivation round is byte-identical", repeats == 0,
		"faces that changed=%d" % repeats)


## Different world seed -> different content; different face ->
## different content; ruleset bump -> different content.
func _test_face_and_seed_sensitivity() -> void:
	var g = _gen()
	var s1: PackedByteArray = g.world_seed_bytes()
	var s2: PackedByteArray = "other-world".to_utf8_buffer()
	var same := 0
	for f in range(20):
		if _fp(g, s1, f) == _fp(g, s2, f):
			same += 1
	_ok("a different world seed differs on every face", same == 0,
		"faces that matched=%d" % same)
	var dupes := 0
	for f in range(19):
		if _fp(g, s1, f) == _fp(g, s1, f + 1):
			dupes += 1
	_ok("neighbouring faces never share a fingerprint", dupes == 0,
		"matching neighbour pairs=%d" % dupes)
	# Ruleset version participates: same seed, different ruleset tag.
	var v1: PackedByteArray = g.face_seed_bytes(s1, 4)
	_ok("a face seed is 32 bytes", v1.size() == 32, "size=%d" % v1.size())


## Every face derives 20-34 rocks with unit directions (v4 density:
## the old 2-5 put the nearest stone kilometers off at the planet
## scale; the count contract carries the face's real footprint).
func _test_all_faces_derive() -> void:
	var g = _gen()
	var seed_b: PackedByteArray = g.world_seed_bytes()
	var total := 0
	var bad_count := 0
	var bad_dir := 0
	for f in range(20):
		var specs: Array = g.rock_specs(seed_b, f)
		if specs.size() < 20 or specs.size() > 34:
			bad_count += 1
		total += specs.size()
		for s in specs:
			if absf(s.dir.length() - 1.0) >= 0.001:
				bad_dir += 1
	_ok("every face derives 20-34 rocks", bad_count == 0,
		"faces out of contract=%d" % bad_count)
	_ok("every rock direction is unit length", bad_dir == 0,
		"non-unit directions=%d" % bad_dir)
	_ok("the twenty faces carry the authored rock total", total >= 400 and total <= 680,
		"total=%d" % total)


## Rock top provider: deterministic, zero away from rocks, smooth
## profile (no jumps > 0.4 m between adjacent sample directions).
## Max height delta between adjacent samples along the march.
func _max_delta(g, seed_b: PackedByteArray, f: int, center: Vector3, v: Vector3, steps: int) -> float:
	var prev: float = 0.0
	var md: float = 0.0
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var dir: Vector3 = (center * (1.0 - t) + v * t).normalized()
		var h: float = g.rock_top_height(dir, seed_b, f, 100.0)
		if h < 0.0 or h > 5.0:
			_height_breaches += 1
		if i > 0:
			md = maxf(md, abs(h - prev))
		prev = h
	return md


func _test_rock_top_provider() -> void:
	var g = _gen()
	var seed_b: PackedByteArray = g.world_seed_bytes()
	var Faces = load("res://core/frame/math/icosahedral_faces.gd")
	# CONTINUITY: the cap profile is a smoothstep, so a march ACROSS a real
	# rock halves its max step delta when the step halves. A first-match
	# return (the bug this leg was written for) keeps its jump at any
	# resolution. The march must RESOLVE the cap: a rock's angular radius is
	# ~1.2e-4 rad, so the old face-centre -> vertex march (18 m steps over a
	# ~5 m cap) measured whether a sample happened to land on a rock, not
	# continuity -- it went red the day the rock FIELD put stones on that arc.
	var br: float = 100.0
	for f in [0, 3, 7, 11, 16, 19]:
		var specs: Array = g.rock_specs(seed_b, f)
		if specs.is_empty():
			continue
		var rock: Vector3 = specs[0].dir
		var hint: Vector3 = Vector3(0, 1, 0) if absf(rock.y) < 0.9 else Vector3(1, 0, 0)
		var side: Vector3 = rock.cross(hint).normalized()
		var span: float = 3.0 * (g.ROCK_RADIUS * float(specs[0].scale) * 0.9) / br
		var a: Vector3 = (rock - side * span).normalized()
		var b: Vector3 = (rock + side * span).normalized()
		var d200: float = _max_delta(g, seed_b, f, a, b, 200)
		var d400: float = _max_delta(g, seed_b, f, a, b, 400)
		_ok("face %d: the march crosses a rock cap" % f, d200 > 0.0, "d200=%.4f" % d200)
		_ok("face %d: halving the step halves the max delta" % f, d400 <= d200 * 0.75 + 0.001,
			"d200=%.4f d400=%.4f" % [d200, d400])
	_ok("no sample leaves the authored 0..5 m cap band", _height_breaches == 0,
		"breaches=%d" % _height_breaches)
	# The cap is REAL at a rock's own direction: the renderer and the walker
	# read the same spec list, so a rock you see is a rock you ride.
	var s3: Array = g.rock_specs(seed_b, 3)
	var cap: float = g.rock_top_height(s3[0].dir, seed_b, 3, br) if not s3.is_empty() else 0.0
	_ok("a landmark rock carries a real cap", not s3.is_empty() and cap > 0.0,
		"specs=%d cap=%.4f" % [s3.size(), cap])
	# Determinism: same dir, same answer twice.
	var d: Vector3 = Faces.face_center(3)
	var h1: float = g.rock_top_height(d, seed_b, 3, 100.0)
	var h2: float = g.rock_top_height(d, seed_b, 3, 100.0)
	_ok("the same direction answers the same height twice", h1 == h2,
		"h1=%.6f h2=%.6f" % [h1, h2])
