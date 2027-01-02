extends SceneTree

## Gate: every sewn glider's authored MODEL reaches the body that wears it
## (art/models round 1, the glider family).
##
## Before this round the six MountData GLIDER records carried `model_path = ""`
## and the registry had no `models/gliders` family, so a glide drew nothing: the
## body flew with its hands empty. This gate pins the whole chain, not one link:
##   1. every glider names a model, and that model resolves through the registry
##      to a PROP record whose GLB exists, with provenance and a description
##   2. the shipped mesh MEASURES as a worn wing: its base (the grip bar, the
##      pivot) sits at y = 0, the skin rides ABOVE that base, and the span is
##      wider than a body
##   3. the grip law: `attachment_points.grip` is what GliderVisual reads, and a
##      record with no grip keeps the catalog fallback
##   4. the DOOR: GliderVisual wears the model and clears it, and a glider that
##      authors no model draws nothing (negative control)
##   5. the wiring is static-checked: the body wears the wing on the GLIDING
##      state and stows it when the wing closes, and its default glider names a
##      record that really has a model -- a door nothing opens is a phantom
##
## No GPU: everything here is decoded geometry and numbers.

const GLIDER_DIR := "res://data/gliders"
const MODEL_DIR := "res://data/models/gliders"
const PLAYER_SRC := "res://entities/globe_player.gd"
const EXPECTED_GLIDERS := 6
const BASE_TOLERANCE_M := 0.02
const MIN_SPAN_M := 2.4
const SKIN_MIN_M := 0.5
const SKIN_MAX_M := 1.3

var _passed := 0
var _failed := 0
var _ds = null


func _initialize() -> void:
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()

	_leg_data()
	_leg_mesh()
	_leg_grip_law()
	_leg_door()
	_leg_wiring()

	print("")
	print("== %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _bad(msg: String) -> void:
	_failed += 1
	push_error("   FAIL  %s" % msg)
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_bad(msg)


## Every glider record, read off disk so a record the registry forgot still
## shows up as a failure rather than a silent skip.
func _glider_ids() -> Array:
	var out := []
	var dir := DirAccess.open(GLIDER_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".tres"):
			out.append(f.get_basename())
	out.sort()
	return out


func _model_of(id: String):
	var glider = load("%s/%s.tres" % [GLIDER_DIR, id])
	if glider == null:
		return null
	return _ds.get_model(GliderVisual.model_id_for(glider))


# --- 1. data ---------------------------------------------------------------
func _leg_data() -> void:
	print("-- 1. every glider names a model that resolves")
	var ids := _glider_ids()
	_check(ids.size() == EXPECTED_GLIDERS,
		"the glider catalog holds %d records (got %d)" % [EXPECTED_GLIDERS, ids.size()])
	var missing := []
	var unresolved := []
	var no_asset := []
	var no_record := []
	var not_prop := []
	var no_desc := []
	var no_provenance := []
	for id in ids:
		var glider = load("%s/%s.tres" % [GLIDER_DIR, id])
		if glider == null:
			no_record.append(id)
			continue
		var path := str(glider.get("model_path"))
		if path.is_empty():
			missing.append(id)
			continue
		var model = _ds.get_model(str(path).get_file().get_basename())
		if model == null:
			unresolved.append("%s -> %s" % [id, path])
			continue
		if not FileAccess.file_exists(str(model.asset_path)):
			no_asset.append("%s -> %s" % [id, str(model.asset_path)])
		if int(model.get("kind")) != ModelData.Kind.PROP:
			not_prop.append(id)
		if str(model.get("description")).strip_edges().is_empty():
			no_desc.append(id)
		for field in ["generator", "license", "source_path"]:
			if str(model.get(field)).strip_edges().is_empty():
				no_provenance.append("%s.%s" % [id, field])
	_check(no_record.is_empty(), "every glider record loads %s" % str(no_record))
	_check(missing.is_empty(), "every glider authors model_path %s" % str(missing))
	_check(unresolved.is_empty(), "every model_path resolves to a ModelData %s" % str(unresolved))
	_check(no_asset.is_empty(), "every glider GLB exists on disk %s" % str(no_asset))
	_check(not_prop.is_empty(), "every glider model is a PROP, not an actor %s" % str(not_prop))
	_check(no_desc.is_empty(), "every glider model carries a description %s" % str(no_desc))
	_check(no_provenance.is_empty(), "every glider model carries its provenance %s" % str(no_provenance))


# --- 2. mesh ---------------------------------------------------------------
func _leg_mesh() -> void:
	print("-- 2. the shipped mesh measures as a worn wing")
	var ids := _glider_ids()
	var not_scene := []
	var no_mesh := []
	var bad_base := []
	var skin_low := []
	var skin_high := []
	var narrow := []
	for id in ids:
		var model = _model_of(id)
		if model == null:
			continue
		var packed = load(str(model.asset_path))
		if not (packed is PackedScene):
			not_scene.append(id)
			continue
		var inst = (packed as PackedScene).instantiate()
		var meshes := _mesh_instances(inst)
		if meshes.is_empty():
			no_mesh.append(id)
		var lo := _extreme_y(inst, meshes, true)
		var hi := _extreme_y(inst, meshes, false)
		if absf(lo) > BASE_TOLERANCE_M:
			bad_base.append("%s base y %.3f" % [id, lo])
		if hi < SKIN_MIN_M:
			skin_low.append("%s skin %.3f" % [id, hi])
		if hi > SKIN_MAX_M:
			skin_high.append("%s skin %.3f" % [id, hi])
		if _span_x(inst, meshes) < MIN_SPAN_M:
			narrow.append("%s span %.3f" % [id, _span_x(inst, meshes)])
		inst.queue_free()
	_check(not_scene.is_empty(), "every glider asset is a PackedScene %s" % str(not_scene))
	_check(no_mesh.is_empty(), "every glider mesh carries geometry %s" % str(no_mesh))
	_check(bad_base.is_empty(), "every glider's base IS the grip bar (y = 0) %s" % str(bad_base))
	_check(skin_low.is_empty(), "every glider's skin rides above its grip (>= %.1f m) %s" % [SKIN_MIN_M, str(skin_low)])
	_check(skin_high.is_empty(), "no glider's skin rides absurdly high (<= %.1f m) %s" % [SKIN_MAX_M, str(skin_high)])
	_check(narrow.is_empty(), "every glider spans wider than a body (>= %.1f m) %s" % [MIN_SPAN_M, str(narrow)])


func _mesh_instances(node: Node) -> Array:
	var out := []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_mesh_instances(c))
	return out


func _extreme_y(root_node: Node, meshes: Array, lowest: bool) -> float:
	var best := INF if lowest else -INF
	for m in meshes:
		var xf: Transform3D = _global_xf(root_node, m)
		for corner in _corners((m as MeshInstance3D).get_aabb()):
			var wp: Vector3 = xf * corner
			best = minf(best, wp.y) if lowest else maxf(best, wp.y)
	return 0.0 if is_inf(best) else best


## The eight corners of a box, in the box's own space (AABB has no endpoint
## iterator in 4.7.2, and a transformed AABB's own corners are the cheap way to
## measure a rotated mesh).
func _corners(aabb: AABB) -> Array:
	var o := aabb.position
	var s := aabb.size
	return [
		o,
		o + Vector3(s.x, 0.0, 0.0),
		o + Vector3(0.0, s.y, 0.0),
		o + Vector3(0.0, 0.0, s.z),
		o + Vector3(s.x, s.y, 0.0),
		o + Vector3(s.x, 0.0, s.z),
		o + Vector3(0.0, s.y, s.z),
		o + s,
	]


func _span_x(root_node: Node, meshes: Array) -> float:
	var lo := INF
	var hi := -INF
	for m in meshes:
		var xf: Transform3D = _global_xf(root_node, m)
		for corner in _corners((m as MeshInstance3D).get_aabb()):
			var wp: Vector3 = xf * corner
			lo = minf(lo, wp.x)
			hi = maxf(hi, wp.x)
	return 0.0 if is_inf(lo) else (hi - lo)


func _global_xf(root_node: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root_node:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


# --- 3. the grip law -------------------------------------------------------
func _leg_grip_law() -> void:
	print("-- 3. the grip law")
	var model = _model_of("glider_drift_kite")
	_check(model != null, "the starter wing resolves")
	if model == null:
		return
	var grip := GliderVisual.grip_height_of(model)
	_check(absf(grip - 0.02) < 0.001, "the record's grip reads 0.02 m above the base (got %.3f)" % grip)
	var visual := GliderVisual.new()
	visual.model = model
	_check(absf(visual.origin_lift() - (GliderVisual.GRIP_ABOVE_FEET_M - grip)) < 0.001,
		"the model rides at the shoulder line minus its grip (%.3f m)" % visual.origin_lift())
	visual.free()

	var bare = load("res://core/schemas/model_data.gd").new()
	bare.id = "no_grip_probe"
	_check(absf(GliderVisual.grip_height_of(bare) - GliderVisual.DEFAULT_GRIP_M) < 0.001,
		"a record with no grip falls back to the catalog default (%.2f m)" % GliderVisual.DEFAULT_GRIP_M)
	var wrong = load("res://core/schemas/model_data.gd").new()
	wrong.attachment_points = {"seat_driver": Vector3(0, 1.35, 0)}
	_check(absf(GliderVisual.grip_height_of(wrong) - GliderVisual.DEFAULT_GRIP_M) < 0.001,
		"a saddle point is not a grip (negative control)")

	# A real body's node origin is wherever its model was authored around -- the
	# hero's is its WAIST (feet -1.00, crown +0.675). The constant above assumes
	# feet, so a worn wing is SEATED by measurement: applying the constant to the
	# hero floated the wing 1.65 m over its head.
	var body := Node3D.new()
	root.add_child(body)
	var mesh := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.32
	capsule.height = 1.675
	mesh.mesh = capsule
	mesh.position = Vector3(0.0, -0.1625, 0.0)  # crown at +0.675, feet at -1.00
	body.add_child(mesh)
	var worn := GliderVisual.new()
	worn.model = model
	body.add_child(worn)
	worn.seat_on_body(body)
	_check(absf(worn.position.y - (0.675 - grip)) < 0.02,
			"the wing seats on the body's OWN crown (%.3f m; a feet-origin law would say %.3f)"
			% [worn.position.y, maxf(GliderVisual.GRIP_ABOVE_FEET_M - grip, 0.0)])
	_check(absf(GliderVisual.body_top_of(body) - 0.675) < 0.02,
			"the body's crown is measured off its mesh (%.3f m)" % GliderVisual.body_top_of(body))
	var bare_body := Node3D.new()
	root.add_child(bare_body)
	_check(absf(GliderVisual.body_top_of(bare_body) - GliderVisual.GRIP_ABOVE_FEET_M) < 0.001,
			"a body with no mesh falls back to the stand-in constant (negative control)")

	# A body carries meshes that are NOT its body: the hero's SkySigns sits
	# ~2.2 km up its node tree, so a union over every mesh under the body
	# measured the sky and put the wing out of frame entirely.
	var sky_body := Node3D.new()
	root.add_child(sky_body)
	var model_root := Node3D.new()
	model_root.name = "ModelRoot"
	sky_body.add_child(model_root)
	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.3
	torso_mesh.height = 1.6
	torso.mesh = torso_mesh
	torso.position = Vector3(0.0, -0.1, 0.0)
	model_root.add_child(torso)
	var sky := MeshInstance3D.new()
	var sky_mesh := BoxMesh.new()
	sky.mesh = sky_mesh
	sky.position = Vector3(0.0, 2196.0, 0.0)
	sky_body.add_child(sky)
	_check(absf(GliderVisual.body_top_of(sky_body) - 0.7) < 0.05,
			"only the body's model is measured -- a sky mesh 2.2 km up is not a head (%.3f m)"
			% GliderVisual.body_top_of(sky_body))
	var sky_worn := GliderVisual.new()
	sky_worn.model = model
	sky_body.add_child(sky_worn)
	sky_worn.seat_on_body(sky_body)
	_check(sky_worn.position.y < 1.0,
			"the wing stays on the body, not on the sky mesh (%.3f m)" % sky_worn.position.y)
	sky_worn.free()
	sky_body.free()
	worn.free()
	body.free()
	bare_body.free()


# --- 4. the door -----------------------------------------------------------
func _leg_door() -> void:
	print("-- 4. GliderVisual wears the model")
	var glider = _ds.get_mount("glider_drift_kite")
	_check(glider != null, "DataService resolves the glider through get_mount")
	var visual := GliderVisual.new()
	_check(visual.wear(glider, _ds), "wear() instances the authored GLB")
	_check(visual.is_worn(), "the wing reports itself worn")
	_check(visual.model != null and str(visual.model.id) == "glider_drift_kite",
		"the worn record is the one the glider named")
	_check(visual.get_child_count() >= 1, "the mesh is parented under the visual")
	visual.clear()
	_check(not visual.is_worn(), "clear() stows the wing")

	# negative control: a glider that authors no model draws nothing
	var bare = load("res://data/gliders/glider_drift_kite.tres").duplicate()
	bare.model_path = ""
	_check(not visual.wear(bare, _ds), "a glider with no model_path wears nothing (negative control)")
	_check(not visual.is_worn(), "and the visual stays empty")
	visual.free()


# --- 5. the wiring ---------------------------------------------------------
func _leg_wiring() -> void:
	print("-- 5. the body wears and stows the wing")
	var src := ""
	var f := FileAccess.open(PLAYER_SRC, FileAccess.READ)
	if f != null:
		src = f.get_as_text()
		f.close()
	_check(not src.is_empty(), "the body source is readable")
	_check(src.contains("_wear_glider()"), "the body wears a wing")
	_check(src.contains("_stow_glider()"), "the body stows a wing")
	var wear_at := src.rfind("_wear_glider()")
	var gliding_at := src.find("gstate == glider.State.GLIDING")
	_check(wear_at > 0 and gliding_at > 0 and wear_at > gliding_at,
		"the wear call sits inside the GLIDING branch")
	# the default glider must name a record that really has a model: a default
	# that resolves to nothing is a door nothing opens.
	var player := load(PLAYER_SRC)
	_check(player != null, "the body script parses")
	var default_id := _default_glider_id(src)
	_check(not default_id.is_empty(), "the body authors a default glider id")
	var rec = _ds.get_mount(default_id)
	_check(rec != null, "the default glider '%s' is a real record" % default_id)
	if rec != null:
		var m = _ds.get_model(GliderVisual.model_id_for(rec))
		_check(m != null, "the default glider's model resolves")
		if m != null:
			_check(FileAccess.file_exists(str(m.asset_path)),
				"the default glider's GLB exists -- the door opens on pixels, not a promise")


## The default glider id, read off the body source (a static read, so the leg
## still works in --script mode where the body cannot be instanced).
func _default_glider_id(src: String) -> String:
	# The field may name its default literally or through the ONE constant
	# that holds it (the fallback wing). Either way the answer is the id the
	# body really starts with, so this read cannot drift from the body.
	var marker := "var glider_id: String = "
	var at := src.find(marker)
	if at < 0:
		return ""
	var rest := src.substr(at + marker.length())
	var line_end := rest.find("\n")
	var token := (rest.substr(0, line_end) if line_end >= 0 else rest).strip_edges()
	if token.begins_with("\""):
		var end := token.find("\"", 1)
		return "" if end < 0 else token.substr(1, end - 1)
	if token.is_empty():
		return ""
	var const_marker := "const %s: String = \"" % token
	var cat := src.find(const_marker)
	if cat < 0:
		return ""
	var crest := src.substr(cat + const_marker.length())
	var cend := crest.find("\"")
	return "" if cend < 0 else crest.substr(0, cend)
