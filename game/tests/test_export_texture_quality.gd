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
extends SceneTree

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
	for section in cfg.get_sections():
		if not section.begins_with("preset.") or section.ends_with(".options"):
			continue
		var platform: String = str(cfg.get_value(section, "platform", ""))
		var pname: String = str(cfg.get_value(section, "name", section))
		var forced: String = str(cfg.get_value(section + ".options", "vram_texture_compression/for_desktop", "absent"))
		var excl: String = str(cfg.get_value(section, "exclude_filter", ""))
		if platform == "Web":
			web += 1
			ok = _check("Web preset '%s' forces VRAM compression (for_desktop=true)" % pname, forced == "true") and ok
			ok = _check("Web preset '%s' streams terrain from R2 (terrain excluded from pck, #342)" % pname, excl.contains("textures/terrain")) and ok
			ok = _check("Web preset '%s' streams audio from R2 (audio excluded from pck, #336)" % pname, excl.contains("audio/")) and ok
			ok = _check("Web preset '%s' streams actor models from R2 (models excluded from pck, #336)" % pname,
				excl.contains("data/models/players/*") and excl.contains("data/models/enemies/*") and excl.contains("data/models/npcs/*")) and ok
		else:
			native += 1
			ok = _check("native preset '%s' (%s) keeps lossless polish (for_desktop != true)" % [pname, platform], forced != "true") and ok
			ok = _check("native preset '%s' ships terrain locally (terrain NOT excluded)" % pname, not excl.contains("textures/terrain")) and ok
			ok = _check("native preset '%s' ships audio locally (audio NOT excluded)" % pname, not excl.contains("audio/")) and ok
			ok = _check("native preset '%s' ships actor models locally (models NOT excluded)" % pname,
				not excl.contains("data/models/players/*") and not excl.contains("data/models/enemies/*") and not excl.contains("data/models/npcs/*")) and ok
	ok = _check("there is at least one Web preset", web > 0) and ok
	ok = _check("there is at least one native preset (the polish target)", native > 0) and ok
	print("--- RESULTS: %d %s" % [web + native, "presets OK" if ok else "FAILED"])
	quit(0 if ok else 1)

func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
