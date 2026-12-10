extends SceneTree

## Probe: the enemy roster is MODELLED, not placeholder (#193).
##
## The claim under test is not "some models exist": it is "every enemy record
## resolves a ModelData whose asset is a real GLB with geometry and the clips
## the record names" -- so an enemy that silently falls back to its placeholder
## body fails here BY NAME, and the remaining count is printed, never implied.
##
## Why this shape: `enemy.gd::_mount_model` keeps the placeholder when
## `model_id` is empty and only warns when the record or asset is missing.
## Both of those are silent in play -- a placeholder looks like a game, it
## just looks like the wrong game. This probe is the difference between "26
## models shipped" and "26 models are reachable from the roster".
##
## _initialize(), not _init(): DataService attaches after _init.

const REQUIRED_CLIPS := ["idle", "walk"]

var _fails := 0
var _modelled := 0
var _unmodelled: Array[String] = []
# The autoload is fetched off the root at runtime: a probe run with
# `--script` compiles before autoload identifiers exist, so the bare name is a
# compile error here (probe_wolf_model does the same).
var _ds = null


func _initialize() -> void:
	# Deferred: the autoloads exist by now but DataService loads its catalogs a
	# few frames later, so a probe that reads the roster in _initialize sees an
	# empty corpus and reports a false failure.
	call_deferred("_run")


func _run() -> void:
	print("=== ENEMY MODEL RECEIPT ===")
	var frames := 0
	while frames < 600:
		_ds = root.get_node_or_null("DataService")
		if _ds != null and not _ds.get_all_enemies().is_empty():
			break
		await process_frame
		frames += 1
	if _ds == null:
		push_error("FAIL: no DataService -- cannot judge the roster")
		quit(1)
		return
	var enemies: Array = _ds.get_all_enemies()
	if enemies.is_empty():
		push_error("FAIL: DataService returned no enemies -- cannot judge the roster")
		quit(1)
		return
	print("  roster: %d enemy record(s)" % enemies.size())
	for e in enemies:
		_check_enemy(e)
	_report(enemies.size())
	quit(1 if _fails > 0 else 0)


func _check_enemy(e) -> void:
	var eid: String = str(e.get("id"))
	var model_id: String = str(e.get("model_id"))
	if model_id.strip_edges().is_empty():
		# The one finding this probe exists for: an enemy with no model_id runs
		# its placeholder, and no other test in the repo notices.
		_fail("%s: model_id is empty (renders the placeholder body)" % eid)
		_unmodelled.append(eid)
		return
	var model = _ds.get_model(model_id)
	if model == null:
		_fail("%s: model_id '%s' resolves no ModelData record" % [eid, model_id])
		_unmodelled.append(eid)
		return
	var errs: PackedStringArray = model.validate()
	if not errs.is_empty():
		_fail("%s: record '%s' is invalid: %s" % [eid, model_id, ", ".join(errs)])
		return
	if not ResourceLoader.exists(model.asset_path):
		_fail("%s: asset missing: %s" % [eid, model.asset_path])
		return
	var packed := load(model.asset_path) as PackedScene
	if packed == null:
		_fail("%s: asset does not load as a scene: %s" % [eid, model.asset_path])
		return
	var inst := packed.instantiate()
	root.add_child(inst)
	var meshes := _mesh_instances(inst)
	if meshes.is_empty():
		_fail("%s: GLB carries no MeshInstance3D (%s)" % [eid, model.asset_path])
		inst.queue_free()
		return
	var verts := 0
	var box := AABB()
	var have_box := false
	for mi in meshes:
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			verts += mesh.surface_get_array_len(s)
		# Parts are separate nodes, so each local AABB is only that part's box:
		# the body's height is the union in the model root's space. Reading
		# max(get_aabb().size.y) reported 0.18 m for a 1.7 m biped -- a height
		# column that cannot see a body is not a check.
		var part: AABB = mi.transform * mi.get_aabb()
		if have_box:
			box = box.merge(part)
		else:
			box = part
			have_box = true
	var height := box.size.y
	if verts <= 0:
		_fail("%s: GLB geometry is empty (0 vertices across %d surface(s))" % [eid, meshes.size()])
		inst.queue_free()
		return
	if height < 0.2:
		_fail("%s: GLB is degenerate (body height %.3f m)" % [eid, height])
		inst.queue_free()
		return
	# A STATIC body is legal: the training dummy is a thing to hit, not a
	# creature, and it authors no clip map. Every animated record must carry
	# both clips in its GLB, and every clip its record names must exist -- a
	# key naming a missing clip is a silently frozen body in play.
	var ap := _anim_player(inst)
	var clips: PackedStringArray = PackedStringArray()
	if ap != null:
		clips = ap.get_animation_list()
	if not model.animation_clips.is_empty():
		if ap == null:
			_fail("%s: record names clips %s but the GLB has no AnimationPlayer" % [eid, str(model.animation_clips.keys())])
			inst.queue_free()
			return
		for want in REQUIRED_CLIPS:
			if not clips.has(want):
				_fail("%s: clip '%s' missing (has %s)" % [eid, want, str(clips)])
				inst.queue_free()
				return
		for key in model.animation_clips.keys():
			var clip_name := str(model.animation_clips[key])
			if not clips.has(clip_name):
				_fail("%s: record maps '%s' -> '%s' but the GLB has %s" % [eid, str(key), clip_name, str(clips)])
				inst.queue_free()
				return
	# enemy.gd::_body_scale returns model.scale and DROPS the enemy's own, so a
	# modelled enemy's size lives in the record. Only an enemy that AUTHORS a
	# scale can contradict it -- the two shipped records that predate this round
	# (wolf 1.2, boar 1.1) author none and are deliberately sized by their own
	# model, which the runtime honours.
	var authored_scale := _authored_scale(e)
	if authored_scale > 0.0 and not is_equal_approx(model.scale, authored_scale):
		_fail("%s: record scale %.2f != authored enemy scale %.2f (the record's wins at runtime)" % [
			eid, model.scale, authored_scale])
		inst.queue_free()
		return
	_modelled += 1
	print("  PASS %-24s %-26s %5d verts, %2d mesh(es), h=%.2f m, scale=%.2f, clips=%s" % [
		eid, model_id, verts, meshes.size(), height, model.scale, str(clips)])
	inst.queue_free()


## The scale the ENEMY authors, or -1 when the record does not author one.
## Reading the property cannot tell an authored 1.0 from the schema default,
## so the authored line is read off the record text -- the difference matters:
## it is the difference between a wrong size and a record that never claimed
## one.
func _authored_scale(e) -> float:
	var eid: String = str(e.get("id"))
	var path := "res://data/enemies/enemy_%s.tres" % eid
	if not FileAccess.file_exists(path):
		return -1.0
	var text := FileAccess.get_file_as_string(path)
	for line in text.split("\n"):
		if line.begins_with("scale = "):
			return float(line.substr(8).strip_edges())
	return -1.0


func _mesh_instances(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_mesh_instances(c))
	return out


func _anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _anim_player(c)
		if f != null:
			return f
	return null


func _fail(msg: String) -> void:
	_fails += 1
	push_error("FAIL " + msg)
	print("  FAIL " + msg)


func _report(total: int) -> void:
	print("")
	print("  modelled: %d/%d enemy record(s)" % [_modelled, total])
	if _unmodelled.is_empty():
		print("  placeholder bodies left: 0")
	else:
		print("  placeholder bodies left: %d -> %s" % [_unmodelled.size(), str(_unmodelled)])
	print("=== ENEMY MODEL RECEIPT: %d checks, %d failed ===" % [total, _fails])
