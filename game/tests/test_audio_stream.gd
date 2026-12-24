## test_audio_stream.gd -- the web audio streaming law (#336).
##
## The WAVs are excluded from the web pack and fetched from /game/audio
## (functions/game/audio.js -> R2). AudioStreamLaw owns the pure halves; this
## pins:
##   - the URL a path streams as,
##   - the served bytes decode, and garbage refuses,
##   - every res://audio path the service references exists and passes the
##     Function's allow-list (so a new sound cannot 404 on web),
##   - the Function file is present and keyed under R2.
extends SceneTree

const LAW := "res://core/audio/audio_stream.gd"
const SERVICE := "res://core/autoload/audio_service.gd"

func _init() -> void:
	var ok := true
	var law = load(LAW)
	ok = _check("AudioStreamLaw loads standalone", law != null) and ok
	if law == null:
		quit(1)
		return

	ok = _check("a root one-shot maps to /game/audio?s=<name>",
		law.web_url_for("res://audio/ui_click.wav") == "/game/audio?s=ui_click") and ok
	ok = _check("an ambience loop keeps its subpath",
		law.web_url_for("res://audio/ambience/wind_loop.wav") == "/game/audio?s=ambience/wind_loop") and ok
	ok = _check("music maps under music/",
		law.web_url_for("res://audio/music/vault_descent.wav") == "/game/audio?s=music/vault_descent") and ok
	# THE ABSOLUTE-URL LAW: HTTPRequest refuses a bare path on web
	# (ERR_INVALID_PARAMETER 31), so the fetch prefixes window.location.origin.
	ok = _check("the URL prefixes the page origin",
		law.web_url_for("res://audio/ambience/wind_loop.wav", "https://play.example") == "https://play.example/game/audio?s=ambience/wind_loop") and ok
	ok = _check("a trailing slash on the origin is trimmed",
		law.web_url_for("res://audio/ui_click.wav", "https://play.example/") == "https://play.example/game/audio?s=ui_click") and ok
	ok = _check("a blank origin keeps the path (never invents a host)",
		law.web_url_for("res://audio/ui_click.wav", "  ") == "/game/audio?s=ui_click") and ok

	var wav := FileAccess.get_file_as_bytes("res://audio/ui_click.wav")
	ok = _check("ui_click.wav bytes present", not wav.is_empty()) and ok
	var stream = law.decode_wav(wav)
	ok = _check("decode_wav parses a shipped WAV", stream != null) and ok
	ok = _check("decoded WAV has length", stream != null and stream.get_length() > 0.0) and ok
	ok = _check("decode_wav refuses garbage", law.decode_wav(PackedByteArray([1, 2, 3, 4])) == null) and ok

	# Every audio path the service references must exist and pass the Function
	# allow-list. Read the source as text so this does not need the autoload to
	# compile in --script mode.
	var src := FileAccess.get_file_as_string(SERVICE)
	ok = _check("audio_service.gd reads as text", not src.is_empty()) and ok
	ok = _check("service requests the absolute URL through the page origin",
		src.count("AudioStreamLaw.web_url_for(path, WebStreamUrl.page_origin())") == 2) and ok
	ok = _check("service has no wall timeout on the stream fetches",
		src.count("http.timeout = 0.0") == 2) and ok
	var web_law_src := FileAccess.get_file_as_string("res://core/utils/web_stream_url.gd")
	ok = _check("page origin reads window.location.origin on web only",
		web_law_src.contains("window.location.origin") and web_law_src.contains("OS.has_feature(\"web\")")) and ok
	var find := RegEx.new()
	find.compile("res://audio/[a-z0-9_/]+\\.wav")
	var allow := RegEx.new()
	allow.compile("^[a-z0-9_]+(/[a-z0-9_]+)*$")
	var seen := {}
	for m in find.search_all(src):
		var path := m.get_string()
		if seen.has(path):
			continue
		seen[path] = true
		var rel: String = path.trim_prefix("res://audio/").trim_suffix(".wav")
		ok = _check("referenced path exists: %s" % path, FileAccess.file_exists(path)) and ok
		ok = _check("name '%s' passes the Function allow-list" % rel, allow.search(rel) != null) and ok
	ok = _check("the service references at least one WAV (got %d)" % seen.size(), seen.size() > 0) and ok

	var root := ProjectSettings.globalize_path("res://")
	var fn_path := root.path_join("../functions/game/audio.js").simplify_path()
	ok = _check("functions/game/audio.js exists", FileAccess.file_exists(fn_path)) and ok
	if FileAccess.file_exists(fn_path):
		var js := FileAccess.get_file_as_string(fn_path)
		ok = _check("the Function reads the R2_GAME_WASM bucket", js.contains("R2_GAME_WASM")) and ok
		ok = _check("the Function keys audio/ under R2", js.contains('"audio/" + name + ".wav"')) and ok
		ok = _check("the Function validates the name", js.contains("NAME_RE")) and ok

	print("--- RESULTS: %d audio paths, %s" % [seen.size(), "OK" if ok else "FAILED"])
	quit(0 if ok else 1)


func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
