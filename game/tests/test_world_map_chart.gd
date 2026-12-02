## test_world_map_chart.gd - receipt: the full map's chart is ONE
## deterministic bake, shipped so every player loads it instantly.
##
##   C1. The signature pins the terrain ruleset + resolution + seed
##       (a changed world can never serve a stale chart).
##   C2. A baked PNG SHIPS with the client, and its pixels ARE the
##       terrain law at each pixel's own lat/lon (not decoration).
##   C3. The runtime fallback bake (chunked) writes the same law.
##   C4. The disk cache round-trips a bake for a seed with no PNG.
##
## Run: godot --headless --path game --script res://tests/test_world_map_chart.gd
extends SceneTree

const Chart = preload("res://ui/components/world_chart.gd")
const Gen = preload("res://scenes/worlds/terrain_gen.gd")

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _near(a: Color, b: Color) -> bool:
	var tol: float = 2.0 / 255.0
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func _dir_at(lat: float, lon: float) -> Vector3:
	var lat_r: float = deg_to_rad(lat)
	var lon_r: float = deg_to_rad(lon)
	return Vector3(cos(lat_r) * cos(lon_r), sin(lat_r), cos(lat_r) * sin(lon_r))


## Compare one chart pixel with the law evaluated at that pixel's OWN
## lat/lon centre, so the check is exact rather than half-a-pixel fuzzy.
func _pixel_matches(img: Image, px: int, py: int, seed_b: PackedByteArray, sea: float) -> bool:
	var size: int = img.get_width()
	var lat: float = 90.0 - 180.0 * (float(py) + 0.5) / float(size)
	var lon: float = -180.0 + 360.0 * (float(px) + 0.5) / float(size)
	var want: Color = Gen.map_color(Gen.terrain_height(_dir_at(lat, lon), seed_b), sea)
	return _near(img.get_pixel(px, py), want)


func _run() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	var sea: float = Gen.sea_level(seed_b)
	var sig: String = Chart.signature(seed_b, Chart.SIZE)

	# --- C1. signature identity ---------------------------------------
	_check("signature is stable across calls", sig == Chart.signature(seed_b, Chart.SIZE))
	_check("signature carries the terrain ruleset", sig.begins_with(Gen.RULESET_VERSION + "_"))
	_check("signature carries the resolution", sig.contains("_%d_" % Chart.SIZE))
	_check("a different seed has a different signature",
		Chart.signature("not-the-same-world".to_utf8_buffer(), Chart.SIZE) != sig)
	_check("a different resolution has a different signature",
		Chart.signature(seed_b, Chart.SIZE / 2) != sig)
	print("  chart signature: %s" % sig)

	# --- C2. the shipped bake IS the law -----------------------------
	var src := {}
	var baked: Image = Chart.load_chart(sig, Chart.SIZE, src)
	_check("a baked chart ships with the client (%s)" % Chart.baked_path(sig), baked != null)
	_check("the shipped chart reports its source as baked",
		baked != null and str(src.get("source", "")) == "baked")
	if baked != null:
		_check("shipped chart is %d x %d" % [Chart.SIZE, Chart.SIZE],
			baked.get_width() == Chart.SIZE and baked.get_height() == Chart.SIZE)
		var size: int = baked.get_width()
		var matched: int = 0
		var total: int = 0
		for fy in [0.1, 0.25, 0.4, 0.55, 0.7, 0.85]:
			for fx in [0.05, 0.2, 0.35, 0.5, 0.65, 0.8, 0.95]:
				total += 1
				if _pixel_matches(baked, int(fx * size), int(fy * size), seed_b, sea):
					matched += 1
		_check("shipped chart pixels are the terrain law (%d/%d)" % [matched, total], matched == total)
		# North-up: the chart and the marker share ONE UV law, and it puts
		# the north pole at the TOP of the image.
		var wm_script = load("res://ui/components/world_map.gd")
		var north: Vector2 = wm_script.lat_lon_to_uv(80.0, 0.0)
		var south: Vector2 = wm_script.lat_lon_to_uv(-80.0, 0.0)
		_check("chart UV is north-up (v(80N)=%.3f < v(80S)=%.3f)" % [north.y, south.y],
			north.y < 0.5 and south.y > 0.5)

	# --- C3. the runtime fallback bake -------------------------------
	var small: Image = await Chart.build(self, seed_b, 64)
	_check("runtime bake returns a 64 x 64 chart", small != null and small.get_width() == 64)
	if small != null and small.get_width() == 64:
		var ok: int = 0
		var n: int = 0
		for py in [4, 17, 33, 48, 60]:
			for px in [3, 19, 31, 44, 58]:
				n += 1
				if _pixel_matches(small, px, py, seed_b, sea):
					ok += 1
		_check("runtime bake writes the same law (%d/%d)" % [ok, n], ok == n)
		# An ocean-squared bake cannot sneak through: the chart has to
		# carry at least two distinct bands somewhere.
		var bands := {}
		for py in range(0, 64, 4):
			for px in range(0, 64, 4):
				bands[small.get_pixel(px, py).to_html(false)] = true
		_check("runtime bake carries terrain bands (%d distinct colours)" % bands.size(), bands.size() >= 2)

	# --- C4. the disk cache ------------------------------------------
	var fake_sig: String = "probe_cache_%d" % Time.get_ticks_usec()
	var payload := Image.create(8, 8, false, Image.FORMAT_RGB8)
	payload.fill(Color(0.1, 0.5, 0.2))
	var stored: bool = Chart.store_cache(payload, fake_sig)
	_check("a bake can be cached to disk", stored)
	var cache_src := {}
	var reloaded: Image = Chart.load_chart(fake_sig, 8, cache_src)
	_check("the cache round-trips (source=%s)" % str(cache_src.get("source", "")),
		reloaded != null and reloaded.get_width() == 8)
	if reloaded != null:
		_check("cached pixels survive the round trip", _near(reloaded.get_pixel(3, 3), Color(0.1, 0.5, 0.2)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Chart.cache_path(fake_sig)))

	print("--- WORLD CHART: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
