## WorldChart - the full map's equirectangular terrain chart.
##
## THE LOAD LAW: the chart is a PURE function of (world seed, terrain
## RULESET_VERSION, size), so it does not belong to any one player's
## session. It is baked ONCE and shipped with the game as a PNG
## (`res://data/maps/world_chart_<signature>.png`); every player loads
## that file and paints nothing. A world seed with no baked chart (a
## shard, a new seed) falls back to a row-chunked runtime bake that is
## then cached under `user://map_cache/` keyed by the SAME signature,
## so the second open is instant too.
##
## The signature carries the ruleset version AND a seed tag, so a
## stale chart can never be served for a changed world: it simply is
## not found and the cache/bake path runs.
##
## One law, one owner: `TerrainGen.land_map_color` paints every pixel here
## (water/shore depth bands from `map_color`, then the climate biome palette
## and the real ridge/valley snow law), so the chart shows the ground the
## player actually sees instead of a height-band snow oval. The minimap radar
## and the globe fold all read this same image. No second palette exists.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## Equirect pixels per side. 1024 = 0.35 deg/px (~122 km at the 20 km
## planet radius): the whole continent fits on screen with coastlines
## that read at map scale, and the PNG stays a few hundred KB.
const SIZE: int = 1024

## MEASURED COST (headless, 2026-12): a terrain sample is ~135 us, so
## the 1024 bake is ~2.5 MINUTES. That is exactly why it is a shipped
## file: a player never pays it. A seed with no shipped bake (a shard, a
## new seed) bakes this cheaper size instead (~9 s, row-chunked behind a
## progress line) and caches it on disk.
const FALLBACK_SIZE: int = 256

## Rows per yielded frame. 256 px wide x 12 rows = ~3k terrain samples a
## chunk, so a fallback bake stays responsive while it fills in.
const ROWS_PER_CHUNK: int = 12

const BAKED_DIR: String = "res://data/maps"
const CACHE_DIR: String = "user://map_cache"
const FILE_PREFIX: String = "world_chart_"
## Chart law revision. The chart pixels moved from the height-band `map_color`
## palette to `land_map_color` (biome palette + ridge/valley snow) without
## changing the terrain height seeds, so the chart signature carries its own
## law tag under the terrain ruleset prefix (the old v7 PNG stays untouched as
## a historical artifact; the new bake gets a new file name).
const CHART_LAW_VERSION: String = "terrain_v7_snow1"
## Deep ocean: the fill a partial runtime bake starts from, and the colour a
## sample of a missing chart answers. One constant, so the two cannot drift.
const OCEAN_COLOR: Color = Color(0.07, 0.20, 0.30)


## Stable 32-bit FNV-1a over the seed bytes. NOT `hash()`: the chart
## filename must be identical across engine builds and machines.
static func seed_tag(seed_bytes: PackedByteArray) -> String:
	var h: int = 2166136261
	for b in seed_bytes:
		h = (h ^ int(b)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return "%08x" % h


## The chart identity. Everything that changes the pixels is in here:
## the ruleset version (terrain law), the resolution, the seed.
static func signature(seed_bytes: PackedByteArray, size: int = SIZE) -> String:
	return "%s_%d_%s" % [CHART_LAW_VERSION, size, seed_tag(seed_bytes)]


static func baked_path(sig: String) -> String:
	return "%s/%s%s.png" % [BAKED_DIR, FILE_PREFIX, sig]


static func cache_path(sig: String) -> String:
	return "%s/%s%s.png" % [CACHE_DIR, FILE_PREFIX, sig]


## The chart for `sig`, or null when neither a baked PNG nor a cached
## bake exists. `source` receives "baked" or "cache" for the caller's
## status line.
static func load_chart(sig: String, size: int = SIZE, source: Dictionary = {}) -> Image:
	var baked := _load_png(baked_path(sig), size)
	if baked != null:
		source["source"] = "baked"
		return baked
	var cached := _load_png(cache_path(sig), size)
	if cached != null:
		source["source"] = "cache"
		return cached
	return null


static func _load_png(path: String, size: int) -> Image:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var img: Image = null
	# An imported PNG (the shipped bake) loads as a Texture2D resource;
	# a raw file (a fresh bake, or one the importer has not seen yet)
	# loads through Image. Both must yield the exact same pixels.
	if path.begins_with("res://"):
		var res: Resource = load(path)
		if res is Texture2D:
			img = (res as Texture2D).get_image()
	if img == null or img.is_empty():
		img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.get_width() != size or img.get_height() != size:
		return null
	if img.get_format() != Image.FORMAT_RGB8 and img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGB8)
	return img


## Cache a runtime bake for THIS machine (and any seed with no shipped
## PNG). Returns true when the file landed.
static func store_cache(img: Image, sig: String) -> bool:
	if img == null or img.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var path := cache_path(sig)
	var err: int = img.save_png(ProjectSettings.globalize_path(path))
	return err == OK


## The bake itself: row-chunked equirectangular scan of the terrain law.
## Row 0 is the NORTH pole (the one convention shared with
## `WorldMap.lat_lon_to_uv`), u grows east from lon -180.
##
## `tree` supplies the yield point; pass null to bake synchronously (the
## offline tool does its own frame yields). `on_chunk(row, size)` fires
## after each committed chunk so a UI can show real progress.
static func build(tree: SceneTree, seed_bytes: PackedByteArray, size: int = SIZE,
		on_chunk: Callable = Callable(), into: Image = null) -> Image:
	var img: Image = into
	if img == null:
		img = Image.create(size, size, false, Image.FORMAT_RGB8)
		# RGB8 zeroes are opaque black: start from deep ocean so a partial
		# runtime bake can never show a black region.
		img.fill(OCEAN_COLOR)
	var sea: float = TerrainGen.sea_level(seed_bytes)
	var row: int = 0
	while row < size:
		var last: int = mini(row + ROWS_PER_CHUNK, size)
		for py in range(row, last):
			var lat: float = 90.0 - 180.0 * (float(py) + 0.5) / float(size)
			var lat_r: float = deg_to_rad(lat)
			var cy: float = cos(lat_r)
			var sy: float = sin(lat_r)
			for px in range(size):
				var lon: float = -180.0 + 360.0 * (float(px) + 0.5) / float(size)
				var lon_r: float = deg_to_rad(lon)
				# Same convention as Spherical.spherical_to_cartesian.
				var d := Vector3(cy * cos(lon_r), sy, cy * sin(lon_r))
				img.set_pixel(px, py, TerrainGen.land_map_color(d, seed_bytes, sea))
		row = last
		if on_chunk.is_valid():
			on_chunk.call(row, size)
		if tree != null:
			await tree.process_frame
	return img


## Bilinear sample by normalised UV. The globe fold reads through this so
## a 512 px disk off a 1024 px chart does not alias into blocky steps.
static func sample(img: Image, u: float, v: float) -> Color:
	if img == null or img.is_empty():
		return OCEAN_COLOR
	var w: int = img.get_width()
	var h: int = img.get_height()
	var fx: float = clampf(u, 0.0, 0.9999999) * float(w) - 0.5
	var fy: float = clampf(v, 0.0, 0.9999999) * float(h) - 0.5
	var x0: int = clampi(int(floor(fx)), 0, w - 1)
	var y0: int = clampi(int(floor(fy)), 0, h - 1)
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var tx: float = fx - floor(fx)
	var ty: float = fy - floor(fy)
	var top: Color = img.get_pixel(x0, y0).lerp(img.get_pixel(x1, y0), tx)
	var bot: Color = img.get_pixel(x0, y1).lerp(img.get_pixel(x1, y1), tx)
	return top.lerp(bot, ty)
