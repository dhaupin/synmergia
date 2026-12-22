## test_asset_stream_loaders.gd -- de-risks the #336 follow-up (stream models
## + audio from R2 like #342 streams terrain). The two runtime-load APIs are the
## unknown: GLTFDocument.append_from_buffer -> generate_scene (GLB) and
## AudioStreamWAV.load_from_buffer (WAV). Drive BOTH on the REAL shipped bytes,
## headlessly, so the streaming plan rests on a proven primitive, not a hope.
extends SceneTree

func _init() -> void:
	var ok := true
	# ---- GLB: parse the largest shipped marker model from bytes ----
	var glb_path := "res://data/models/markers/marker_ancient_door.glb"
	var glb := FileAccess.get_file_as_bytes(glb_path)
	ok = _check("%s bytes present" % glb_path, not glb.is_empty()) and ok
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_buffer(glb, "", st)
	ok = _check("GLTFDocument parses the GLB from bytes (err=%d)" % err, err == OK) and ok
	var scene: Node = doc.generate_scene(st) if err == OK else null
	ok = _check("generate_scene yields a Node3D", scene is Node3D) and ok
	var meshes := _count_meshes(scene)
	ok = _check("generated model carries >=1 MeshInstance3D (got %d)" % meshes, meshes >= 1) and ok
	if scene != null:
		scene.free()
	# ---- WAV: parse a real one-shot from bytes ----
	var wav_path := "res://audio/ui_click.wav"
	var wav := FileAccess.get_file_as_bytes(wav_path)
	ok = _check("%s bytes present" % wav_path, not wav.is_empty()) and ok
	var stream := AudioStreamWAV.load_from_buffer(wav)
	ok = _check("AudioStreamWAV parses the WAV from bytes", stream != null) and ok
	ok = _check("WAV length > 0 (got %.3fs)" % (stream.get_length() if stream else 0.0), stream != null and stream.get_length() > 0.0) and ok
	# negative controls: garbage bytes must refuse, not crash.
	var bad := PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	var bad_doc := GLTFDocument.new()
	var bad_err := bad_doc.append_from_buffer(bad, "", GLTFState.new())
	ok = _check("garbage is NOT a valid GLB (err != OK)", bad_err != OK) and ok
	ok = _check("garbage WAV -> no stream", AudioStreamWAV.load_from_buffer(bad) == null) and ok
	print("--- RESULTS: %s" % ("PASSED" if ok else "FAILED"))
	quit(0 if ok else 1)

func _count_meshes(n: Node) -> int:
	if n == null:
		return 0
	var c := 1 if n is MeshInstance3D else 0
	for ch in n.get_children():
		c += _count_meshes(ch)
	return c

func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
