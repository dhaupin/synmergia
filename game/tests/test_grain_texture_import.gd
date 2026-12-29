## test_grain_texture_import.gd -- T108-SYN-...: the model and prop grain
## textures get the same VRAM-compression import policy R4 gave the terrain
## skin tiles, and the real builders bind the compressed textures.
##
## Before this gate the 10 grain tiles (4 village albedo + 4 village normals
## in data/textures/village/, plus the stone_grain albedo/normal pair the
## marker material reads) imported lossless (compress/mode=0, no mipmaps)
## and their `*.import` files were untracked, so a fresh checkout always
## re-imported them as plain RGBA8 (10 x 256x256x4 = 2.50 MB of VRAM, no
## mip chain).
##
## G1  every grain `*.png.import` sets compress/mode=2 (VRAM compressed) +
##     mipmaps/generate=true, writes the S3TC variant (path.s3tc,
##     vram_texture=true) and marks the `*_n` normals as normal maps
##     (RGTC_RG, 2-channel) while the opaque albedo tiles stay 4-channel
##     RGB (the importer picks DXT1/BC1: half the bytes of BC3 for the same
##     RGB endpoints);
## G2  the files are NOT gitignored: .gitignore re-includes
##     `!game/data/textures/*.import` and `!game/data/textures/village/*.import`,
##     so the policy travels with the tree;
## G3  the loaded textures really are what the policy promises (256x256,
##     compressed, mipmapped; DXT1 albedo, RGTC_RG normals);
## G4  the REAL builders bind the compressed textures: StarterVillage's
##     plaster/wood/stone/roof materials and MarkerMaterial.build() carry
##     compressed mipmapped albedo + RGTC_RG normal maps, keep the triplanar
##     anisotropic sampling that reads the mip chain, and the 10-tile VRAM
##     totals under 0.7 MB (the lossless RGBA8 baseline is 2.50 MB, -75 %);
## G5  the source PNGs are untouched RGBA8 decodes (negative control: the
##     policy lives in the .import, not in the art).
##
## Run: godot --headless --path game --script res://tests/test_grain_texture_import.gd
extends SceneTree

const VILLAGE_DIR := "res://data/textures/village/"
const TOP_DIR := "res://data/textures/"
const VILLAGE_NAMES: Array = ["plaster", "plaster_n", "roof", "roof_n", "stone", "stone_n", "wood", "wood_n"]
const TOP_NAMES: Array = ["stone_grain", "stone_grain_n"]
const GITIGNORE_VILLAGE := "!game/data/textures/village/*.import"
const GITIGNORE_TOP := "!game/data/textures/*.import"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	# -- G1: the import policy on every grain .png.import --------------------
	var bad_mode: Array = []
	var bad_mips: Array = []
	var bad_normal: Array = []
	var bad_s3tc: Array = []
	var bad_meta: Array = []
	var checked: int = 0
	var files: Array = []
	for n in VILLAGE_NAMES:
		files.append([VILLAGE_DIR + str(n) + ".png.import", str(n)])
	for n in TOP_NAMES:
		files.append([TOP_DIR + str(n) + ".png.import", str(n)])
	for entry in files:
		var path: String = str(entry[0])
		var name: String = str(entry[1])
		if not FileAccess.file_exists(path):
			continue
		checked += 1
		var txt: String = FileAccess.get_file_as_string(path)
		var want_normal: bool = name.ends_with("_n")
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
	_check("G1 all 10 grain .png.import files exist (%d found)" % checked, checked == 10)
	_check("G1 every grain .import is VRAM compressed (compress/mode=2): bad=%s" % str(bad_mode), bad_mode.is_empty())
	_check("G1 every grain .import generates mipmaps (mipmaps/generate=true): bad=%s" % str(bad_mips), bad_mips.is_empty())
	_check("G1 grain normals are normal maps (normal_map=1 => RGTC_RG); albedo stays 4-channel (normal_map=0): bad=%s" % str(bad_normal),
		bad_normal.is_empty())
	_check("G1 every grain .import carries the S3TC variant (path.s3tc=): bad=%s" % str(bad_s3tc), bad_s3tc.is_empty())
	_check("G1 every grain .import records vram_texture=true in its metadata: bad=%s" % str(bad_meta), bad_meta.is_empty())

	# -- G2: tracked, not ignored -------------------------------------------
	var gi: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("..").path_join(".gitignore"))
	_check("G2 .gitignore re-includes the grain .import files (%s and %s)" % [GITIGNORE_TOP, GITIGNORE_VILLAGE],
		gi.contains("*.import") and gi.contains(GITIGNORE_TOP) and gi.contains(GITIGNORE_VILLAGE))

	# -- G3: the loaded textures are what the policy promises ----------------
	var bad_tex: Array = []
	var vram_mb: float = 0.0
	for entry in files:
		var p: String = str(entry[0]).trim_suffix(".import")
		var name: String = str(entry[1])
		var want_fmt: int = Image.FORMAT_RGTC_RG if name.ends_with("_n") else Image.FORMAT_DXT1
		var t: Texture2D = load(p)
		if t == null:
			bad_tex.append(name + " null")
			continue
		var img: Image = t.get_image()
		if img == null or img.get_width() != 256 or img.get_height() != 256:
			bad_tex.append(name + " size")
			continue
		if not img.is_compressed() or not img.has_mipmaps() or img.get_format() != want_fmt:
			bad_tex.append("%s fmt=%d comp=%s mips=%s" % [name, img.get_format(), str(img.is_compressed()), str(img.has_mipmaps())])
		vram_mb += _tex_mb(t)
	_check("G3 all 10 grain textures load 256x256, compressed, with mipmaps (DXT1 albedo, RGTC_RG normal): bad=%s" % str(bad_tex),
		bad_tex.is_empty())

	# -- G4: the real builders bind the compressed textures -----------------
	var sv: GDScript = load("res://entities/starter_village.gd")
	var mm: GDScript = load("res://core/world/marker_material.gd")
	_check("G4 StarterVillage and MarkerMaterial scripts load", sv != null and mm != null)
	if sv != null and mm != null:
		var mats: Dictionary = {
			"plaster": sv._STUCCO, "wood": sv._TIMBER, "stone": sv._STONE, "roof": sv._TERRA,
			"marker": mm.build(Color(0.62, 0.60, 0.56), 0.9),
		}
		var bad_mat: Array = []
		for key in mats:
			var m: StandardMaterial3D = mats[key]
			if m == null:
				bad_mat.append(str(key) + " null")
				continue
			if m.albedo_texture == null or m.normal_texture == null:
				bad_mat.append(str(key) + " missing texture")
				continue
			var ai: Image = m.albedo_texture.get_image()
			var ni: Image = m.normal_texture.get_image()
			if ai.get_format() != Image.FORMAT_DXT1 or not ai.has_mipmaps():
				bad_mat.append("%s albedo fmt=%d mips=%s" % [key, ai.get_format(), str(ai.has_mipmaps())])
			if ni.get_format() != Image.FORMAT_RGTC_RG or not ni.has_mipmaps():
				bad_mat.append("%s normal fmt=%d mips=%s" % [key, ni.get_format(), str(ni.has_mipmaps())])
			if not m.uv1_triplanar:
				bad_mat.append(str(key) + " lost triplanar")
			# The village materials sample anisotropic; the marker keeps Godot's
			# default linear-with-mipmaps filter. Both read the mip chain.
			var want_filter: int = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if key == "marker" else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if m.texture_filter != want_filter:
				bad_mat.append("%s filter=%d" % [key, m.texture_filter])
		_check("G4 the real village + marker materials bind compressed mipmapped albedo (DXT1) and RGTC_RG normals, triplanar + mip-reading filter: bad=%s" % str(bad_mat),
			bad_mat.is_empty())
	print("    [info] grain textures (measured formats): %.3f MB vs lossless RGBA8 baseline 2.500 MB (10 x 256x256x4, no mips)" % vram_mb)
	_check("G4 grain texture VRAM under 0.7 MB (%.3f MB; lossless baseline 2.500 MB)" % vram_mb, vram_mb > 0.0 and vram_mb < 0.7)
	# Byte math: 5 DXT1 albedo at 0.5 B/px x 4/3 mips + 5 RGTC_RG normals at
	# 1 B/px x 4/3 = 5 x 43,690 + 5 x 87,381 = 655,355 B = 0.625 MB (-75 %).
	_check("G4 the cut is ~-75 %% (2.500 MB -> 0.208 + 0.417 = 0.625 MB measured)", vram_mb >= 0.55 and vram_mb <= 0.70)

	# -- G5: the source PNGs stay plain RGBA8 (negative control) -------------
	var bad_src: Array = []
	for entry in files:
		var png: String = str(entry[0]).trim_suffix(".import")
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(png)
		var im := Image.new()
		if im.load_png_from_buffer(bytes) != OK or im.get_format() != Image.FORMAT_RGBA8:
			bad_src.append(png.get_file())
	_check("G5 the source PNGs still decode as RGBA8 (policy lives in the .import, not the art): bad=%s" % str(bad_src),
		bad_src.is_empty())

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
	var img: Image = (tex as Texture2D).get_image()
	if img == null:
		return 0.0
	var bytes: float = float(img.get_width()) * float(img.get_height()) * _fmt_bpp(img.get_format()) * (4.0 / 3.0 if img.has_mipmaps() else 1.0)
	return bytes / 1048576.0


func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("PASSED: %s" % label)
	else:
		_failed += 1
		print("FAILED: %s" % label)
