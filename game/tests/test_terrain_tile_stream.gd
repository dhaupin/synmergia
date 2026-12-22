## test_terrain_tile_stream.gd -- drives the #342 web streaming decode + array
## build against the REAL terrain PNGs (the exact bytes /game/terrain serves),
## so the risky half of the async web path is tested headlessly, no browser.
## The HTTP transport itself is web-only and needs a browser render.
extends SceneTree

const Clipmap = preload("res://scenes/worlds/globe_clipmap.gd")
const SLOTS := ["grass", "dirt", "rock", "sand", "litter", "scree", "snow"]

func _init() -> void:
	var ok := true
	ok = _check("empty bytes -> null", Clipmap.decode_terrain_png(PackedByteArray()) == null) and ok
	ok = _check("garbage bytes -> null", Clipmap.decode_terrain_png(PackedByteArray([1, 2, 3, 4])) == null) and ok
	ok = _check("empty image list -> null array", Clipmap.build_skin_array([]) == null) and ok
	ok = _check("a null image refuses the array", Clipmap.build_skin_array([null]) == null) and ok
	for suffix in ["", "_n"]:
		var images: Array[Image] = []
		for slot in SLOTS:
			var path := "res://data/textures/terrain/%s%s.png" % [slot, suffix]
			var bytes := FileAccess.get_file_as_bytes(path)
			ok = _check("%s bytes present" % path, not bytes.is_empty()) and ok
			var img: Image = Clipmap.decode_terrain_png(bytes)
			ok = _check("%s decodes 512x512 RGBA8" % path, img != null and img.get_width() == 512 and img.get_height() == 512 and img.get_format() == Image.FORMAT_RGBA8) and ok
			if img != null:
				images.append(img)
		var label := "normal" if suffix == "_n" else "albedo"
		var arr: Texture2DArray = Clipmap.build_skin_array(images)
		ok = _check("%s array: 7 layers @512 with mips" % label, arr != null and arr.get_layers() == 7 and arr.get_width() == 512 and arr.has_mipmaps()) and ok
	print("--- RESULTS: %s" % ("PASSED" if ok else "FAILED"))
	quit(0 if ok else 1)

func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
