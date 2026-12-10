## test_model_bone_hygiene.gd - no shipped GLB carries a generator residue.
##
## The defect this pins: every generator built its armature with
## `bpy.ops.object.armature_add(radius=0.1)`, which seeds an extra bone
## literally named "Bone". The canon player generator was fixed when rigstruct's
## validator refused all three bodies; the six enemy/NPC generators still
## shipped it, so 30 of 41 GLBs carried a joint no rig authored.
##
## This is the rig-FAMILY-agnostic half of rigstruct's validator: canon
## conformance only applies to the 20-bone player skeleton, but a residue is a
## residue in any rig. Parses the GLB JSON chunk directly -- no Blender, no
## python, no GPU.
##
## Run headless:
##   scripts/godot_test_runner.sh test_model_bone_hygiene -j 1
## Exit 0 = every shipped model is clean, AND the scanner still flags a stray.
extends SceneTree

const MODELS := "res://data/models"
const STRAY_JOINTS := ["Bone"]
const MIN_FILES := 40

var _checks := 0
var _fails := 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	var files := _glbs(MODELS)
	_check("the model tree holds the shipped roster (%d files)" % files.size(),
		files.size() >= MIN_FILES)
	var strays: Array = []
	var joint_total := 0
	var skinned := 0
	var unparsed: Array = []
	for path in files:
		var read := _joints_of(path)
		if not read.get("ok", false):
			unparsed.append(path.get_file())
			continue
		if read["skinned"]:
			skinned += 1
		var joints: Array = read["joints"]
		joint_total += joints.size()
		for j in joints:
			var joint_name := str(j)
			if joint_name in STRAY_JOINTS or joint_name.strip_edges() == "":
				strays.append("%s:%s" % [path.get_file(), joint_name])
	_check("every GLB parses (%d of %d)" % [files.size() - unparsed.size(), files.size()],
		unparsed.is_empty())
	if not unparsed.is_empty():
		print("     unparsed: %s" % str(unparsed))
	_check("no shipped GLB carries a bone named 'Bone' or an unnamed joint (%d skinned of %d, %d joints)"
		% [skinned, files.size(), joint_total], strays.is_empty())
	if not strays.is_empty():
		print("     strays: %s" % str(strays.slice(0, 10)))

	# --- the scanner has teeth -------------------------------------------
	# A clean sweep proves nothing if the reader cannot see a stray. Build the
	# smallest GLB that HAS one and require the same reader to flag it, then a
	# clean one to confirm the flag is not unconditional.
	var fixture := "/tmp/syn_bone_hygiene_stray.glb"
	_write_glb(fixture, ["root", "Bone"])
	var flagged := _joints_of(fixture)
	var found := false
	for j in flagged.get("joints", []):
		if str(j) == "Bone":
			found = true
	_check("negative control: the scanner flags a fixture with a 'Bone' joint", found)

	var clean := "/tmp/syn_bone_hygiene_clean.glb"
	_write_glb(clean, ["root", "hips"])
	var quiet := _joints_of(clean)
	var no_false_positive := true
	for j in quiet.get("joints", []):
		if str(j) in STRAY_JOINTS:
			no_false_positive = false
	_check("negative control: a clean fixture is not flagged", no_false_positive)
	DirAccess.remove_absolute(fixture)
	DirAccess.remove_absolute(clean)

	print("[test_model_bone_hygiene] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)


func _glbs(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = d.get_next()
			continue
		var full := dir_path.path_join(entry)
		if d.current_is_dir():
			out.append_array(_glbs(full))
		elif entry.ends_with(".glb"):
			out.append(full)
		entry = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


## Skin joints of a GLB (or every node name for an unskinned model).
func _joints_of(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 20:
		return {"ok": false}
	var magic := f.get_32()
	f.get_32()
	f.get_32()
	if magic != 0x46546C67:
		return {"ok": false}
	var json_len := f.get_32()
	var json_type := f.get_32()
	if json_type != 0x4E4F534A:
		return {"ok": false}
	var text := f.get_buffer(json_len).get_string_from_utf8()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {"ok": false}
	var doc := parsed as Dictionary
	var nodes: Array = doc.get("nodes", [])
	var names: Array = []
	for node in nodes:
		names.append(str((node as Dictionary).get("name", "")))
	var skins: Array = doc.get("skins", [])
	var joints: Array = names.duplicate()
	if not skins.is_empty():
		joints = []
		var skin: Dictionary = skins[0]
		for idx in skin.get("joints", []):
			var i := int(idx)
			if i >= 0 and i < names.size():
				joints.append(names[i])
	return {"ok": true, "joints": joints, "skinned": not skins.is_empty()}


## The smallest GLB that carries a skin: one JSON chunk, no binary chunk.
func _write_glb(path: String, joint_names: Array) -> void:
	var node_rows: Array = []
	for n in joint_names:
		node_rows.append({"name": str(n)})
	var indices: Array = []
	for i in node_rows.size():
		indices.append(i)
	var doc := JSON.stringify({
		"asset": {"version": "2.0"},
		"nodes": node_rows,
		"skins": [{"joints": indices}],
	})
	var payload := doc.to_utf8_buffer()
	while payload.size() % 4 != 0:
		payload.append(0x20)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_32(0x46546C67)
	f.store_32(2)
	f.store_32(12 + 8 + payload.size())
	f.store_32(payload.size())
	f.store_32(0x4E4F534A)
	f.store_buffer(payload)
	f.close()
