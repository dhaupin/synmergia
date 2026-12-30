## test_terrain_texture_import.gd -- R4 of labs/OPTIMIZATION_NIGHT.md: the
## terrain skin tiles' VRAM-compression import policy is DURABLE and the
## clipmap actually keeps the compressed textures in VRAM.
##
## Before R4 the 15 terrain tiles (7 albedo + 7 normal 512x512, plus the 256
## detail normal) imported lossless (compress/mode=0, no mipmaps) and the
## `*.import` files were untracked, so a fresh checkout always re-imported
## them lossless. The clipmap then decompressed them to RGBA8 and built RGBA8
## Texture2DArray layers with a runtime mip chain (~19.0 MB of skin VRAM).
##
## R4 pins, in one gate:
##   P1  every `*.png.import` under data/textures/terrain/ sets
##       compress/mode=2 (VRAM compressed) + mipmaps/generate=true, writes
##       the S3TC variant (path.s3tc, vram_texture=true) and marks the 7
##       `*_n` layer normals as normal maps (RGTC_RG, 2-channel -- the
##       terrain shader reads only their .xy) while the albedo tiles and the
##       detail normal stay 4-channel (the albedo alpha is the height blend);
##   P2  the files are NOT gitignored: .gitignore re-includes
##       `!game/data/textures/terrain/*.import`, so the policy travels with
##       the tree instead of being regenerated as lossless on CI;
##   P3  the loaded textures really are what the policy promises (512x512,
##       compressed, mipmapped; DXT5 albedo, RGTC_RG normals, 256 detail);
##   P4  the REAL clipmap skin material binds DXT5 / RGTC_RG Texture2DArray
##       layers (7 layers each, mips) and a compressed detail texture, and
##       the implied skin VRAM is under 5 MB (the lossless RGBA8 baseline is
##       19.0 MB -- a ~-75% cut);
##   P5  the 512 contract (test_terrain_splat_skin) still holds, and the web
##       streaming path (`build_skin_array` from PNG bytes) still builds an
##       uncompressed RGBA8 array (the web tiles stream as PNG and are not
##       touched by the native .import policy).
##
## Run: godot --headless --path game --script res://tests/test_terrain_texture_import.gd
extends SceneTree

const Clipmap = preload("res://scenes/worlds/globe_clipmap.gd")
const TERRAIN_DIR := "res://data/textures/terrain/"
const SLOTS: Array = ["grass", "dirt", "rock", "sand", "litter", "scree", "snow"]
const DETAIL := "detail_n"
const GITIGNORE_RULE := "!game/data/textures/terrain/*.import"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	_check("terrain directory exists", DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(TERRAIN_DIR)))

	# -- P1: the import policy on every terrain .png.import ------------------
	var da := DirAccess.open(TERRAIN_DIR)
	var imports: Array = []
	if da != null:
		for f in da.get_files():
			if f.ends_with(".png.import"):
				imports.append(f)
	imports.sort()
	_check("all 15 terrain tiles carry a .png.import (%d found)" % imports.size(), imports.size() == 15)
	var bad_mode: Array = []
	var bad_mips: Array = []
	var bad_normal: Array = []
	var bad_s3tc: Array = []
	var bad_meta: Array = []
	var checked: int = 0
	for f in imports:
		var name: String = str(f).trim_suffix(".png.import")
		var path: String = TERRAIN_DIR + str(f)
		if not FileAccess.file_exists(path):
			continue
		checked += 1
		var txt: String = FileAccess.get_file_as_string(path)
		var want_normal: bool = name.ends_with("_n") and name != DETAIL
		if not txt.contains("compress/mode=2"):
			bad_mode.append(name)
		if not txt.contains("mipmaps/generate=true"):
			bad_mips.append(name)
		if want_normal:
			if not txt.contains("compress/normal_map=1"):
				bad_normal.append(name)
		else:
			if not txt.contains("compress/normal_map=0"):
				bad_normal.append(name)
		if not txt.contains("path.s3tc="):
			bad_s3tc.append(name)
		if not txt.contains("\"vram_texture\": true"):
			bad_meta.append(name)
	_check("P1 every terrain .import is VRAM compressed (compress/mode=2): %d checked, bad=%s" % [checked, str(bad_mode)],
		checked == 15 and bad_mode.is_empty())
	_check("P1 every terrain .import generates mipmaps (mipmaps/generate=true): bad=%s" % str(bad_mips), bad_mips.is_empty())
	_check("P1 layer normals are normal maps (normal_map=1 => RGTC_RG); albedo + detail stay 4-channel (normal_map=0): bad=%s" % str(bad_normal),
		bad_normal.is_empty())
	_check("P1 every terrain .import carries the S3TC variant (path.s3tc=): bad=%s" % str(bad_s3tc), bad_s3tc.is_empty())
	_check("P1 every terrain .import records vram_texture=true in its metadata: bad=%s" % str(bad_meta), bad_meta.is_empty())

	# -- P2: tracked, not ignored -------------------------------------------
	var gi: String = FileAccess.get_file_as_string("res://../.gitignore")
	if gi.is_empty():
		# res:// is the game/ project root; the repo .gitignore sits one up.
		gi = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("..").path_join(".gitignore"))
	_check("P2 .gitignore re-includes the terrain .import files (%s)" % GITIGNORE_RULE,
		gi.contains(GITIGNORE_RULE) and gi.contains("*.import"))

	# -- P3: the loaded textures are what the policy promises ----------------
	var bad_tex: Array = []
	for slot in SLOTS:
		var a: Texture2D = load(TERRAIN_DIR + str(slot) + ".png")
		if a == null or a.get_size() != Vector2(512, 512):
			bad_tex.append(str(slot) + " size")
			continue
		var ai: Image = a.get_image()
		if not ai.is_compressed() or not ai.has_mipmaps() or ai.get_format() != Image.FORMAT_DXT5:
			bad_tex.append("%s albedo fmt=%d comp=%s mips=%s" % [slot, ai.get_format(), str(ai.is_compressed()), str(ai.has_mipmaps())])
		var n: Texture2D = load(TERRAIN_DIR + str(slot) + "_n.png")
		if n == null or n.get_size() != Vector2(512, 512):
			bad_tex.append(str(slot) + "_n size")
			continue
		var ni: Image = n.get_image()
		if not ni.is_compressed() or not ni.has_mipmaps() or ni.get_format() != Image.FORMAT_RGTC_RG:
			bad_tex.append("%s_n fmt=%d comp=%s mips=%s" % [slot, ni.get_format(), str(ni.is_compressed()), str(ni.has_mipmaps())])
	var dt: Texture2D = load(TERRAIN_DIR + DETAIL + ".png")
	var dti: Image = dt.get_image() if dt != null else null
	_check("P3 the 7 albedo tiles load 512x512 DXT5 (BC3) with mipmaps", bad_tex.filter(func(s): return not str(s).ends_with("_n") and not str(s).contains("_n fmt")).is_empty())
	_check("P3 the 7 layer normals load 512x512 RGTC_RG (BC5) with mipmaps", bad_tex.filter(func(s): return str(s).contains("_n")).is_empty())
	_check("P3 the detail normal loads 256x256 compressed (DXT1/BC1, RGB only) with mipmaps",
		dt != null and dt.get_size() == Vector2(256, 256) and dti != null and dti.is_compressed()
			and dti.has_mipmaps() and dti.get_format() == Image.FORMAT_DXT1)
	if not bad_tex.is_empty():
		print("    bad tiles: ", str(bad_tex))

	# -- P4: the REAL clipmap skin material keeps them compressed ------------
	var cm = Clipmap.new()
	cm.radius = 20000.0
	cm.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var mat: ShaderMaterial = cm._skin_material()
	var tex_a = mat.get_shader_parameter("tex_layers") if mat != null else null
	var tex_n = mat.get_shader_parameter("tex_layers_n") if mat != null else null
	var tex_d = mat.get_shader_parameter("tex_detail_n") if mat != null else null
	var a_ok: bool = tex_a is Texture2DArray
	var n_ok: bool = tex_n is Texture2DArray
	if a_ok:
		var arr: Texture2DArray = tex_a
		a_ok = arr.get_layers() == 7 and arr.get_width() == 512 and arr.get_format() == Image.FORMAT_DXT5 and arr.has_mipmaps()
	if n_ok:
		var arrn: Texture2DArray = tex_n
		n_ok = arrn.get_layers() == 7 and arrn.get_width() == 512 and arrn.get_format() == Image.FORMAT_RGTC_RG and arrn.has_mipmaps()
	_check("P4 clipmap tex_layers = 7 layers x 512 DXT5 with mipmaps", a_ok)
	_check("P4 clipmap tex_layers_n = 7 layers x 512 RGTC_RG with mipmaps", n_ok)
	var d_ok: bool = tex_d is Texture2D
	if d_ok:
		var di: Image = (tex_d as Texture2D).get_image()
		d_ok = di != null and di.is_compressed() and di.has_mipmaps() and di.get_size() == Vector2i(256, 256) and di.get_format() == Image.FORMAT_DXT1
	_check("P4 clipmap tex_detail_n = compressed texture 256 (DXT1/BC1) with mipmaps", d_ok)
	var vram_mb: float = _skin_mb(tex_a, tex_n, tex_d)
	print("    [info] skin textures (measured formats): %.2f MB vs lossless RGBA8 baseline 18.67 + 0.33 = 19.00 MB" % vram_mb)
	_check("P4 skin VRAM under 5 MB (%.2f MB; lossless baseline 19.00 MB)" % vram_mb, vram_mb > 0.0 and vram_mb < 5.0)
	# Byte math: 2 compressed arrays of 7x512x512 at 1 B/px x 4/3 mips + 256
	# detail at 1 B/px x 4/3 = 2.333 x 2 + 0.083 = 4.75 MB -> -75% of 19.00 MB. (detail_n has no alpha, so the importer picks DXT1 at 0.5 B/px: 0.04 MB.)
	_check("P4 the cut is ~-75% (19.00 MB -> 4.67 + 0.04 = 4.71 MB measured)", vram_mb >= 4.0 and vram_mb <= 5.0)

	# -- P5: the web streaming path stays RGBA8 (PNGs are not .import-bound) --
	var images: Array[Image] = []
	for slot in SLOTS:
		var bytes := FileAccess.get_file_as_bytes(TERRAIN_DIR + str(slot) + ".png")
		var img: Image = Clipmap.decode_terrain_png(bytes)
		_check("P5 web decode %s is 512x512 RGBA8" % str(slot), img != null and img.get_format() == Image.FORMAT_RGBA8 and img.get_width() == 512)
		if img != null:
			images.append(img)
	var web_arr: Texture2DArray = Clipmap.build_skin_array(images)
	_check("P5 web build_skin_array still builds an uncompressed RGBA8 7-layer 512 array with mips (negative control: native arrays are compressed)",
		web_arr != null and web_arr.get_layers() == 7 and web_arr.get_width() == 512
			and web_arr.get_format() == Image.FORMAT_RGBA8 and web_arr.has_mipmaps())

	print("")
	print("--- RESULTS: %d passed, %d failed (%s) ---" % [_passed, _failed, "OK" if _failed == 0 else "FAILED"])
	quit(0 if _failed == 0 and _passed > 0 else 1)


## Bytes per pixel of the compressed format an Image reports (0 = not in the
## budget). DXT5/RGTC_RG are 1 B/px; DXT1/ETC2_RGB8 are 0.5 B/px.
func _fmt_bpp(fmt: int) -> float:
	if fmt == Image.FORMAT_DXT1 or fmt == Image.FORMAT_ETC2_RGB8:
		return 0.5
	if fmt == Image.FORMAT_DXT5 or fmt == Image.FORMAT_RGTC_RG or fmt == Image.FORMAT_RGTC_R:
		return 1.0
	if fmt == Image.FORMAT_RGBA8:
		return 4.0
	if fmt == Image.FORMAT_RGB8:
		return 3.0
	return 0.0


func _tex_mb(tex) -> float:
	if tex == null:
		return 0.0
	var layers: int = 1
	var w: int = 0
	var h: int = 0
	var fmt: int = Image.FORMAT_RGBA8
	var mips: bool = false
	if tex is Texture2DArray:
		var arr: Texture2DArray = tex
		layers = arr.get_layers()
		w = arr.get_width()
		h = arr.get_height()
		fmt = arr.get_format()
		mips = arr.has_mipmaps()
	elif tex is Texture2D:
		var img: Image = (tex as Texture2D).get_image()
		if img == null:
			return 0.0
		w = img.get_width()
		h = img.get_height()
		fmt = img.get_format()
		mips = img.has_mipmaps()
	var bytes: float = float(w) * float(h) * _fmt_bpp(fmt) * float(layers) * (4.0 / 3.0 if mips else 1.0)
	return bytes / 1048576.0


func _skin_mb(tex_a, tex_n, tex_d) -> float:
	return _tex_mb(tex_a) + _tex_mb(tex_n) + _tex_mb(tex_d)


func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("PASSED: %s" % label)
	else:
		_failed += 1
		print("FAILED: %s" % label)
