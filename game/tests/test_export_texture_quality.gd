## test_export_texture_quality.gd -- the web/native texture-quality switch.
##
## Texture quality is decided PER EXPORT PRESET, so a native release can ship
## full-quality (lossless) textures while the web build ships the smaller,
## VRAM-compressed set (the browser corner-cut). The knob is
## `vram_texture_compression/for_desktop` under a preset's options:
##   - Web presets MUST set it true  -> VRAM-compressed 3D textures (lossy BC,
##     smaller pck + VRAM) = the browser cut.
##   - Native presets MUST NOT set it true -> packed textures keep their .import
##     mode = the GPU polish we re-enable on a native release.
## The per-texture *.import is untracked on purpose, so THIS preset split is the
## durable place the trade lives for the packed textures. The ONE tracked
## exception is the terrain skin (R4, T106-SYN-E87AX): its 15 tiles commit
## their .import (VRAM-compressed BC3/RGTC + mipmaps, gated by
## test_terrain_texture_import) because they are streamed out of the web pack
## and are the runtime's biggest texture surface on native too. Flipping a
## release to polish/the cut is a one-line edit per preset -- this test keeps
## that intent honest.
##
## THE MODEL RECORD GUARD (#336, live web regression): the Web presets stream
## the actor GLBs from R2, so the exclude_filter names *.glb ONLY. The first
## filter excluded the whole family folder (`data/models/players/*`), which
## also dropped every ModelData .tres record from game.pck: the web client
## resolved NO actor model record and made zero /game/models requests (hero
## stayed a placeholder). This test walks the real actor model files and
## matches every exclude entry against them, so ANY filter shape that would
## drop a .tres record fails here by name.
extends SceneTree

const MODEL_FAMILIES: Array = ["players", "enemies", "npcs"]
## Runtime roots the dead-asset reader guard scans (plus the two literal
## needles below). tests/, tools/, captures/ and data/art/ are not runtime.
const RUNTIME_ROOTS: Array = ["res://core", "res://ui", "res://entities",
	"res://scenes", "res://adapters", "res://data", "res://connectors", "res://rigstruct"]
const RUNTIME_FILES: Array = ["res://project.godot"]
## Web-only excludes that carry no runtime reader (the trim trims).
const DEAD_NEEDLES: Array = ["res://tools/", "res://data/relations.json"]
const DEAD_UI_PATTERNS: Array = ["res://ui/textures/classes/card_*.webp",
	"res://ui/textures/interiors/interior_inn.webp",
	"res://ui/textures/interiors/interior_gateway.webp"]

func _init() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	if err != OK:
		push_error("FAIL: cannot load export_presets.cfg (err %d)" % err)
		quit(1)
		return
	var ok := true
	var web := 0
	var native := 0
	# The real actor model files on disk: records stay packed, GLBs stream.
	var records: Array = _model_files(".tres")
	var glbs: Array = _model_files(".glb")
	ok = _check("actor model folders hold ModelData records and GLBs (%d .tres, %d .glb)" % [records.size(), glbs.size()],
		records.size() >= 50 and glbs.size() >= 50) and ok
	# NEGATIVE CONTROL: the guard's matcher sees the shape that broke the web
	# build. A folder glob takes a .tres record; the *.glb glob takes only GLBs.
	ok = _check("filter guard: a folder glob drops a ModelData record (the #346 shape)",
		_glob_match("data/models/players/player_human_male.tres", "data/models/players/*")
			and _glob_match("data/models/players/player_human_male.tres", "data/models/*")) and ok
	ok = _check("filter guard: the *.glb glob skips the record and takes the GLB",
		not _glob_match("data/models/players/player_human_male.tres", "data/models/players/*.glb")
			and _glob_match("data/models/players/player_human_male.glb", "data/models/players/*.glb")) and ok
	# THE DEAD-ASSET GUARD: the web trim excludes tools/, data/relations.json
	# and two UI art sets nothing reads. If runtime code ever starts reading
	# one of them, this fails by name until the exclude is removed (shipping
	# the asset again), so the trim can never become a missing-texture bug.
	var runtime: Array = _runtime_texts()
	for needle in DEAD_NEEDLES:
		var hits: Array = _files_containing(runtime, str(needle))
		ok = _check("dead-web-asset guard: %s has no runtime reader" % str(needle),
			hits.is_empty()) and ok
		if not hits.is_empty():
			print("    readers: ", ", ".join(PackedStringArray(hits.slice(0, 6))))
	for rel in DEAD_UI_PATTERNS:
		var art_hits: int = 0
		var dead_files: Array = _glob_files(str(rel))
		ok = _check("dead-web-asset guard: %s matches real files on disk (%d)" % [str(rel), dead_files.size()],
			dead_files.size() > 0) and ok
		for df in dead_files:
			var base: String = str(df).get_file()
			var art_users: Array = _files_containing(runtime, base)
			if not art_users.is_empty():
				art_hits += art_users.size()
				print("    readers of %s: %s" % [base, ", ".join(PackedStringArray(art_users.slice(0, 4)))])
		ok = _check("dead-web-asset guard: %s (%d files) has no runtime reader" % [str(rel), dead_files.size()],
			art_hits == 0) and ok
	for section in cfg.get_sections():
		if not section.begins_with("preset.") or section.ends_with(".options"):
			continue
		var platform: String = str(cfg.get_value(section, "platform", ""))
		var pname: String = str(cfg.get_value(section, "name", section))
		var forced: String = str(cfg.get_value(section + ".options", "vram_texture_compression/for_desktop", "absent"))
		var excl: String = str(cfg.get_value(section, "exclude_filter", ""))
		var patterns: Array = _exclude_patterns(excl)
		var dropped_records: Array = _matched(records, patterns)
		if platform == "Web":
			web += 1
			ok = _check("Web preset '%s' forces VRAM compression (for_desktop=true)" % pname, forced == "true") and ok
			ok = _check("Web preset '%s' streams terrain from R2 (terrain excluded from pck, #342)" % pname, excl.contains("textures/terrain")) and ok
			ok = _check("Web preset '%s' streams audio from R2 (audio excluded from pck, #336)" % pname, excl.contains("audio/")) and ok
			# The client pack carries runtime content only: tests/ (labs gates),
			# captures/ (local screenshots) and data/art/ (sculta sources and
			# concept art, read only by tools and tests) are NOT shipped.
			ok = _check("Web preset '%s' stays lean: tests/, captures/ and data/art/ are not packed for the browser" % pname,
				excl.contains("tests/*") and excl.contains("captures/*") and excl.contains("data/art/*")) and ok
			ok = _check("Web preset '%s' drops tools/, data/relations.json and the dead UI art (cards, interior_inn, interior_gateway)" % pname,
				excl.contains("tools/*") and excl.contains("data/relations.json")
					and excl.contains("ui/textures/classes/card_*.webp")
					and excl.contains("ui/textures/interiors/interior_inn.webp")
					and excl.contains("ui/textures/interiors/interior_gateway.webp")) and ok
			ok = _check("Web preset '%s' streams actor GLBs from R2 (only *.glb excluded, ModelData records stay packed, #336)" % pname,
				excl.contains("data/models/players/*.glb") and excl.contains("data/models/enemies/*.glb") and excl.contains("data/models/npcs/*.glb")) and ok
			ok = _check("Web preset '%s' packs all %d ModelData records (no exclude entry matches a .tres)" % [pname, records.size()],
				dropped_records.is_empty()) and ok
			if not dropped_records.is_empty():
				print("    dropped by exclude_filter: ", ", ".join(PackedStringArray(dropped_records.slice(0, 6))))
			var kept_glbs: Array = _unmatched(glbs, patterns)
			ok = _check("Web preset '%s' streams every actor GLB (%d of %d excluded)" % [pname, glbs.size() - kept_glbs.size(), glbs.size()],
				kept_glbs.is_empty()) and ok
			if not kept_glbs.is_empty():
				print("    GLBs left in the pck: ", ", ".join(PackedStringArray(kept_glbs.slice(0, 6))))
		else:
			native += 1
			ok = _check("native preset '%s' (%s) keeps lossless polish (for_desktop != true)" % [pname, platform], forced != "true") and ok
			ok = _check("native preset '%s' ships terrain locally (terrain NOT excluded)" % pname, not excl.contains("textures/terrain")) and ok
			ok = _check("native preset '%s' ships audio locally (audio NOT excluded)" % pname, not excl.contains("audio/")) and ok
			ok = _check("native preset '%s' ships actor models locally (models NOT excluded)" % pname,
				not excl.contains("data/models/players/*") and not excl.contains("data/models/enemies/*") and not excl.contains("data/models/npcs/*")) and ok
			ok = _check("native preset '%s' ships every ModelData record and actor GLB" % pname,
				dropped_records.is_empty() and _matched(glbs, patterns).is_empty()) and ok
	ok = _check("there is at least one Web preset", web > 0) and ok
	ok = _check("there is at least one native preset (the polish target)", native > 0) and ok
	print("--- RESULTS: %d %s" % [web + native, "presets OK" if ok else "FAILED"])
	quit(0 if ok else 1)


## Runtime text files under the runtime roots (rel, text) for the dead-asset
## reader guard. data/art is skipped (it is excluded from the pack and holds
## sculta/concept sources, not runtime code).
func _runtime_texts() -> Array:
	var out: Array = []
	for f in RUNTIME_FILES:
		var abs_path: String = ProjectSettings.globalize_path(f)
		if FileAccess.file_exists(abs_path):
			out.append([f, FileAccess.get_file_as_string(abs_path)])
	for root in RUNTIME_ROOTS:
		_collect_texts(str(root), out)
	return out


func _collect_texts(res_dir: String, out: Array) -> void:
	var da := DirAccess.open(res_dir)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if da.current_is_dir():
			if not name.begins_with(".") and name != "art" and name != "captures" and name != "tests" and name != "tools":
				_collect_texts(res_dir + "/" + name, out)
		elif name.ends_with(".gd") or name.ends_with(".tscn") or name.ends_with(".tres") or name.ends_with(".json"):
			out.append([res_dir + "/" + name, FileAccess.get_file_as_string(res_dir + "/" + name)])
		name = da.get_next()
	da.list_dir_end()


func _files_containing(files: Array, needle: String) -> Array:
	var hits: Array = []
	for f in files:
		if str(f[1]).contains(needle):
			hits.append(f[0])
	return hits


## Real files on disk matching a res:// glob pattern (the exclude shapes).
func _glob_files(pattern: String) -> Array:
	var out: Array = []
	var abs_pat: String = ProjectSettings.globalize_path(pattern)
	var dir_abs: String = abs_pat.get_base_dir()
	var rx := RegEx.new()
	var name_pat: String = abs_pat.get_file()
	rx.compile("^" + name_pat.replace(".", "\\.").replace("*", ".*") + "$")
	var da := DirAccess.open(dir_abs)
	if da == null:
		return out
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if not da.current_is_dir() and rx.search(name) != null:
			out.append(pattern.get_base_dir() + "/" + name)
		name = da.get_next()
	da.list_dir_end()
	out.sort()
	return out


## Every file under game/data/models/<family>/ (recursive) with this suffix,
## as project-relative paths ("data/models/players/<name>.tres").
func _model_files(suffix: String) -> Array:
	var out: Array = []
	for fam in MODEL_FAMILIES:
		_walk("res://data/models/%s" % fam, "data/models/%s" % fam, suffix, out)
	out.sort()
	return out


func _walk(res_dir: String, rel_dir: String, suffix: String, out: Array) -> void:
	var da := DirAccess.open(res_dir)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if da.current_is_dir():
			if not name.begins_with("."):
				_walk(res_dir + "/" + name, rel_dir + "/" + name, suffix, out)
		elif name.ends_with(suffix):
			out.append(rel_dir + "/" + name)
		name = da.get_next()
	da.list_dir_end()


func _exclude_patterns(excl: String) -> Array:
	var out: Array = []
	for raw in excl.split(","):
		var entry: String = raw.strip_edges()
		if not entry.is_empty():
			out.append(entry)
	return out


func _matched(files: Array, patterns: Array) -> Array:
	var out: Array = []
	for f in files:
		for p in patterns:
			if _glob_match(str(f), str(p)):
				out.append(f)
				break
	return out


func _unmatched(files: Array, patterns: Array) -> Array:
	var out: Array = []
	for f in files:
		var hit: bool = false
		for p in patterns:
			if _glob_match(str(f), str(p)):
				hit = true
				break
		if not hit:
			out.append(f)
	return out


## Godot's export filter wildcard: `*` is any run (path separators included),
## `?` is one character. Same shape the exporter applies to relative paths.
func _glob_match(path: String, pattern: String) -> bool:
	var src: String = pattern.replace("\\", "/")
	var re: String = "^"
	for i in src.length():
		var ch: String = src[i]
		if ch == "*":
			re += ".*"
		elif ch == "?":
			re += "."
		elif ".+()[]{}^$|\\".contains(ch):
			re += "\\" + ch
		else:
			re += ch
	re += "$"
	var rx := RegEx.new()
	if rx.compile(re) != OK:
		return false
	return rx.search(path) != null


func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
