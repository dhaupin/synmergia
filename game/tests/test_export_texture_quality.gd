## test_export_texture_quality.gd -- the web/native texture-quality switch.
##
## Texture quality is decided PER EXPORT PRESET, so a native release can ship
## full-quality (lossless) textures while the web build ships the smaller,
## VRAM-compressed set (the browser corner-cut). The knob is
## `vram_texture_compression/for_desktop` under a preset's options:
##   - Web presets MUST set it true  -> VRAM-compressed 3D textures (lossy BC,
##     smaller pck + VRAM) = the browser cut.
##   - Native presets MUST NOT set it true -> textures keep their .import mode
##     (Lossless) = the GPU polish we re-enable on a native release.
## The per-texture *.import is untracked on purpose, so THIS preset split is the
## only durable place the trade lives. Flipping a release to polish/the cut is a
## one-line edit per preset -- this test keeps that intent honest.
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
