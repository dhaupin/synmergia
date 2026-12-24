## test_model_stream.gd -- the web model streaming lane (#336).
##
## The actor GLBs (players/enemies/npcs, ~3.5 MB) are excluded from the web pack
## and fetched from /game/models (functions/game/models.js -> R2). This gate
## pins the pieces that can be proven headlessly:
##   1. the URL + family law (three families stream, gear/markers stay packed)
##   2. the real NPC bytes decode to a skinned, animated scene and survive
##      PackedScene.pack/instantiate (skeleton + idle/walk clips intact)
##   3. every actor record's asset_path passes the Function's allow-list
##   4. the Function exists, keys R2 under models/, and serves gltf-binary
##   5. the Web presets exclude the three families and the native preset does not
##   6. the service cache seam answers an installed scene
extends SceneTree

const ELDER := "res://data/models/npcs/npc_village_elder.glb"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	# 1. URL + family law
	_check("player url", ModelStreamLaw.web_url_for("res://data/models/players/player_human_male.glb") == "/game/models?s=players/player_human_male")
	_check("npc url", ModelStreamLaw.web_url_for(ELDER) == "/game/models?s=npcs/npc_village_elder")
	# THE ABSOLUTE-URL LAW: HTTPRequest refuses a bare path on web
	# (ERR_INVALID_PARAMETER 31), so the fetch prefixes window.location.origin.
	_check("url prefixes the page origin", ModelStreamLaw.web_url_for("res://data/models/players/player_human_male.glb", "https://play.example") == "https://play.example/game/models?s=players/player_human_male")
	_check("url trims a trailing slash on the origin", ModelStreamLaw.web_url_for(ELDER, "https://play.example/") == "https://play.example/game/models?s=npcs/npc_village_elder")
	_check("a blank origin keeps the path (never invents a host)", ModelStreamLaw.web_url_for(ELDER, "  ") == "/game/models?s=npcs/npc_village_elder")
	var msvc_src := FileAccess.get_file_as_string("res://core/autoload/model_stream_service.gd")
	_check("service requests the absolute URL through the page origin", msvc_src.contains("ModelStreamLaw.web_url_for(path, WebStreamUrl.page_origin())"))
	_check("service has no wall timeout on the stream fetch", msvc_src.contains("http.timeout = 0.0"))
	var web_law_src := FileAccess.get_file_as_string("res://core/utils/web_stream_url.gd")
	_check("page origin reads window.location.origin on web only", web_law_src.contains("window.location.origin") and web_law_src.contains("OS.has_feature(\"web\")"))
	_check("players stream", ModelStreamLaw.is_streamed("res://data/models/players/player_human_male.glb"))
	_check("enemies stream", ModelStreamLaw.is_streamed("res://data/models/enemies/wolf.glb"))
	_check("npcs stream", ModelStreamLaw.is_streamed(ELDER))
	_check("gear stays packed", not ModelStreamLaw.is_streamed("res://data/models/gear/wep_iron_sword.glb"))
	_check("markers stay packed", not ModelStreamLaw.is_streamed("res://data/models/markers/marker_ancient_door.glb"))
	_check("non-glb is not streamed", not ModelStreamLaw.is_streamed("res://data/models/players/x.tres"))

	# 2. real bytes -> skinned, animated scene -> PackedScene
	var glb := FileAccess.get_file_as_bytes(ELDER)
	_check("elder bytes present", not glb.is_empty())
	var node := ModelStreamLaw.decode_glb(glb)
	_check("decode_glb yields a Node3D", node is Node3D)
	if node != null:
		_check("decoded scene has a Skeleton3D", _first(node, "Skeleton3D") != null)
		var ap := _first(node, "AnimationPlayer") as AnimationPlayer
		_check("decoded scene has an AnimationPlayer", ap != null)
		if ap != null:
			var clips := ap.get_animation_list()
			_check("decoded clips include idle+walk (%s)" % str(clips), clips.has("idle") and clips.has("walk"))
		node.free()
	var packed := ModelStreamLaw.packed_from_glb(glb)
	_check("packed_from_glb yields a PackedScene", packed != null)
	if packed != null:
		var inst := packed.instantiate()
		_check("instantiate", inst != null)
		if inst != null:
			_check("instance keeps skeleton + animation",
				_first(inst, "Skeleton3D") != null and _first(inst, "AnimationPlayer") != null)
			inst.free()
	var bad := PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	_check("garbage refuses (decode)", ModelStreamLaw.decode_glb(bad) == null)
	_check("garbage refuses (pack)", ModelStreamLaw.packed_from_glb(bad) == null)

	# 3. every actor record passes the Function allow-list
	var re := RegEx.new()
	re.compile("^(players|enemies|npcs)/[a-z0-9_]+(/[a-z0-9_]+)*$")
	var checked := 0
	for p in _tres_paths("res://data/models"):
		var rec = load(p)
		if not (rec is ModelData):
			continue
		var ap: String = rec.asset_path
		if not ModelStreamLaw.is_streamed(ap):
			continue
		checked += 1
		var rel := ap.trim_prefix(ModelStreamLaw.MODEL_ROOT).trim_suffix(".glb")
		_check("record asset passes allow-list: " + rel, re.search(rel) != null)
	_check("actor records checked > 0 (%d)" % checked, checked > 0)

	# 4. the Function
	var fn := FileAccess.get_file_as_string(_repo_path("functions/game/models.js"))
	_check("Function exists", not fn.is_empty())
	_check("Function keys R2 under models/", fn.contains('"models/" + name'))
	_check("Function serves model/gltf-binary", fn.contains("model/gltf-binary"))
	_check("Function allow-lists the three families", fn.contains("players|enemies|npcs"))

	# 5. preset split: Web excludes the three families, native keeps them
	var cfg := FileAccess.get_file_as_string(_repo_path("game/export_presets.cfg"))
	var web_filters: Array = []
	var native_filters: Array = []
	for block in cfg.split("[preset."):
		if not block.contains("exclude_filter="):
			continue
		var f := _line_value(block, "exclude_filter=")
		if block.contains('platform="Web"'):
			web_filters.append(f)
		elif block.contains('platform="Linux'):
			native_filters.append(f)
	_check("found both Web presets (%d)" % web_filters.size(), web_filters.size() >= 2)
	_check("found a native preset (%d)" % native_filters.size(), native_filters.size() >= 1)
	# ONLY THE GLBs STREAM. The first filter excluded the whole family folder
	# (`data/models/players/*`), which also dropped every ModelData .tres record
	# from game.pck: the web client resolved NO actor model record, so
	# PlayerBodyModel refused before any /game/models request was made (a live
	# web frame showed the placeholder sphere and zero model requests). The web
	# filter must name *.glb ONLY, so the records stay packed and the game knows
	# which GLBs to fetch.
	for f in web_filters:
		_check("Web excludes player GLBs", f.contains("data/models/players/*.glb"))
		_check("Web excludes enemy GLBs", f.contains("data/models/enemies/*.glb"))
		_check("Web excludes npc GLBs", f.contains("data/models/npcs/*.glb"))
		for raw_entry in f.split(","):
			var entry: String = raw_entry.strip_edges()
			for fam in ["players", "enemies", "npcs"]:
				if entry.begins_with("data/models/%s/" % fam):
					_check("Web filter entry under %s excludes only GLBs (%s)" % [fam, entry], entry.ends_with(".glb"))
	for f in native_filters:
		_check("native keeps players", not f.contains("data/models/players/*"))
		_check("native keeps enemies", not f.contains("data/models/enemies/*"))
		_check("native keeps npcs", not f.contains("data/models/npcs/*"))

	# 6. the service cache seam
	var svc = root.get_node_or_null("ModelStreamService")
	_check("ModelStreamService autoload present", svc != null)
	if svc != null and packed != null:
		svc.install_for_test(ELDER, packed)
		_check("packed_for answers the installed scene", svc.packed_for(ELDER) == packed)
		svc.forget(ELDER)

	# 7. a streamed record answers "streaming" (not a refusal) and mounts once
	#    the bytes are installed -- the player path's web behaviour, headless.
	if svc != null and packed != null:
		var fake := ModelData.new()
		fake.id = "fake_streamed_body"
		fake.asset_path = "res://data/models/players/does_not_exist.glb"
		var holder := Node3D.new()
		root.add_child(holder)
		var pending: Dictionary = PlayerBodyModel.mount_record(holder, fake)
		_check("streamed record answers streaming (root null)", pending.get("root", null) == null and bool(pending.get("streaming", false)))
		svc.install_for_test(fake.asset_path, packed)
		var landed: Dictionary = PlayerBodyModel.mount_record(holder, fake)
		_check("after install the body mounts", landed.get("root", null) != null)
		holder.queue_free()
		svc.forget(fake.asset_path)

	print("--- RESULTS: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _repo_path(rel: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join("../" + rel)


func _line_value(block: String, key: String) -> String:
	for line in block.split("\n"):
		if line.strip_edges().begins_with(key):
			return line.strip_edges().trim_prefix(key).trim_prefix('"').trim_suffix('"')
	return ""


func _tres_paths(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			out.append_array(_tres_paths(full))
		elif name.ends_with(".tres"):
			out.append(full)
		name = d.get_next()
	d.list_dir_end()
	return out


func _first(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for ch in n.get_children():
		var r := _first(ch, cls)
		if r != null:
			return r
	return null


func _check(label: String, cond: bool) -> bool:
	if cond:
		_passed += 1
		print("PASSED: ", label)
	else:
		_failed += 1
		print("FAILED: ", label)
	return cond
