## test_icon_paths - every icon the code names exists, carries ink, and resolves
## through the one door.
##
## The gap this closes: the UI declared an icon vocabulary it never shipped.
## Nine container buttons, four target-frame role marks, three faction
## relations and two effect defaults pointed at paths that were never minted
## (and two of those paths were under the retired `game/assets/`), so every one
## of them rendered as the resolver's grey placeholder -- silently, because a
## missing texture is a null, not an error.
##
## Three legs:
##
##   1. EXISTENCE  every `res://...png` literal in the tree resolves on disk.
##   2. INK        every shipped placeholder has opaque pixels. A fully
##                 transparent PNG passes a path check and renders as an empty
##                 button, which is how four *blade*-shaped weapon icons shipped
##                 blank.
##   3. DOOR       IconResolver returns one shared fallback instance and caches
##                 its misses, so a missing icon is the same grey tile
##                 everywhere instead of a fresh Image per lookup.
##
## Run: cd game && godot --headless --path . --script res://tests/test_icon_paths.gd
##
## The ink leg reads IMPORTED images; run `godot --headless --path game --import`
## after minting (scripts/gen_icons.py), the same class-cache rule as a new
## class_name. CI imports from scratch.
extends SceneTree

const IconResolver = preload("res://core/utils/icon_resolver.gd")
const ICON_ROOTS: Array[String] = ["res://icons", "res://ui/icons", "res://ui/textures"]

var _pass := 0
var _fail := 0

func _initialize() -> void:
	_run()
	print("icon_paths: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("FAIL: %s" % what)

## Every png a declaration names, however it names it: an `icon_path = "..."`
## assignment, a `"icon": "..."` dictionary entry, or an inline argument to
## get_icon_for_path(). The runtime-composed paths (`%s`) are skipped here --
## they have no literal to check -- and the generator's RUNTIME_COMPOSED list is
## what keeps those honest.
func _named_paths() -> Array[String]:
	var seen: Dictionary = {}
	var literal := RegEx.new()
	literal.compile('"(res://[^"]*\\.png)"')
	for path in _scan_files("res://", [".gd", ".tres"]):
		var text := _read(path)
		for m in literal.search_all(text):
			var p: String = m.get_string(1)
			if "%s" not in p:
				seen[p] = true
	var out: Array[String] = []
	for p in seen.keys():
		out.append(p)
	out.sort()
	return out

func _test_existence() -> void:
	var named := _named_paths()
	_check(named.size() > 100, "the scan finds the icon vocabulary (%d paths)" % named.size())
	var missing: Array[String] = []
	for p in named:
		if not FileAccess.file_exists(p):
			missing.append(p)
	for p in missing:
		print("  MISSING:", p)
	_check(missing.is_empty(), "every named icon exists (%d missing)" % missing.size())

func _test_ink() -> void:
	var pngs: Array[String] = []
	for root in ICON_ROOTS:
		pngs.append_array(_scan_files(root, [".png"]))
	_check(pngs.size() > 50, "there are placeholders to check (%d files)" % pngs.size())
	var blank: Array[String] = []
	for p in pngs:
		var tex := load(p) as Texture2D
		if tex == null:
			blank.append(p)
			continue
		if _ink(tex) <= 0:
			blank.append(p)
	for p in blank:
		print("  BLANK:", p)
	_check(blank.is_empty(), "no shipped icon is blank (%d blank)" % blank.size())

func _test_door() -> void:
	# One shared fallback: two lookups of an absent path are the same instance.
	var a := IconResolver.get_icon_for_path("res://definitely/not/here.png")
	var b := IconResolver.get_icon_for_path("res://definitely/not/here.png")
	_check(a != null, "the door never returns null")
	_check(a != null and is_same(a, b), "an absent path resolves to ONE shared fallback")
	var item_fallback := IconResolver.get_item_icon(null)
	_check(is_same(a, item_fallback), "the fallback is shared across entry points")

	# A real path round-trips, and a second call is the cached instance.
	var real := "res://ui/textures/map/map.png"
	var r1 := IconResolver.get_icon_for_path(real)
	_check(r1 != null and r1.resource_path == real, "a real path resolves to its own texture")
	_check(is_same(r1, IconResolver.get_icon_for_path(real)), "a resolved texture is memoised")

	# The faction trio: three relations, three DIFFERENT marks, none the fallback.
	var marks: Dictionary = {}
	for relation in ["hostile", "enemy", "friendly", "ally", "neutral"]:
		var t := IconResolver.get_faction_icon(relation)
		_check(t != null and not is_same(t, a), "the '%s' relation has real art" % relation)
		marks[relation] = t
	_check(is_same(marks["hostile"], marks["enemy"]), "enemy is an alias of hostile")
	_check(is_same(marks["friendly"], marks["ally"]), "ally is an alias of friendly")
	_check(not is_same(marks["hostile"], marks["friendly"]), "hostile and friendly differ")
	_check(not is_same(marks["neutral"], marks["friendly"]), "neutral and friendly differ")

	# The effect defaults: buff and debuff are different marks, not the fallback.
	var buff := IconResolver.get_effect_icon_from_dict({"is_debuff": false})
	var debuff := IconResolver.get_effect_icon_from_dict({"is_debuff": true})
	_check(buff != null and not is_same(buff, a), "the buff default has real art")
	_check(debuff != null and not is_same(debuff, a), "the debuff default has real art")
	_check(not is_same(buff, debuff), "buff and debuff differ")
	IconResolver.clear_cache()

func _run() -> void:
	_test_existence()
	_test_ink()
	_test_door()

## Opaque pixels, sampled on a 2 px grid: a blank texture scores 0. The dark
## 1 px frame the generator draws is not ink, so the border is excluded.
func _ink(tex: Texture2D) -> int:
	var img := tex.get_image()
	if img == null:
		return 0
	var ink := 0
	for y in range(1, img.get_height() - 1, 2):
		for x in range(1, img.get_width() - 1, 2):
			if img.get_pixel(x, y).a > 0.5:
				ink += 1
	return ink

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()

## Recursive file listing under a res:// dir, filtered by suffix, dot-dirs
## skipped (.godot, .git) and tests/ excluded so a test's own fixture strings
## are not mistaken for the shipped vocabulary.
func _scan_files(dir_path: String, suffixes: Array) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path.path_join(name) if not dir_path.ends_with("/") else dir_path + name
		if dir.current_is_dir():
			if name != "tests":
				out.append_array(_scan_files(full, suffixes))
		else:
			for suffix in suffixes:
				if name.ends_with(suffix):
					out.append(full)
					break
		name = dir.get_next()
	dir.list_dir_end()
	return out
