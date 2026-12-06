## test_enemy_models.gd - the enemy roster's SIZE and IDENTITY, not just its
## geometry.
##
## `probe_enemy_models` already proves every template resolves a ModelData with
## a real GLB and the clips it names. Two lies hid outside that question:
##
##   1. `enemy_vault_warden` (the L20 Sunken Vault boss) named
##      `enemy_ledgewarden_construct`'s record. `enemy.gd::_body_scale()`
##      returns ModelData.scale and DROPS the enemy's authored scale once a
##      record resolves -- so a template authored at 1.8 m rendered at 1.3 m,
##      and looked exactly like the surface construct it was cloned from.
##   2. Nothing named a template that renders its PLACEHOLDER. An empty
##      model_id and a typo'd one both draw the grey box; only a log line
##      distinguished them, and only until the log scrolled.
##
## The law: every template reads `resolved`; a template that AUTHORS a scale
## has that scale in its record (a template that authors none takes the
## model's); no two templates share a model record or a byte-identical asset;
## and the unnamed states are NAMED through `EnemyData.model_state`, so a
## placeholder cannot be mistaken for a model.
##
## Extents are measured (bounds and vertex counts), never pixel claims.
extends SceneTree

const ENEMY_DIR: String = "res://data/enemies/"

## The bodies a player meets first, printed with their measured height.
const FIRST_HOUR: Array[String] = ["wolf", "thistle_boar", "bandit", "slime", "training_dummy"]

var _pass: int = 0
var _fail: int = 0
var _ds = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL  %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	print("=== ENEMY MODELS ===")
	var frames := 0
	while frames < 900:
		_ds = root.get_node_or_null("DataService")
		if _ds != null and not _ds.get_all_enemies().is_empty():
			break
		await process_frame
		frames += 1
	if _ds == null:
		_check(false, "DataService is up")
		_finish()
		return
	var enemies: Array = _ds.get_all_enemies()
	_check(enemies.size() == 32, "the roster is 32 templates", "count=%d" % enemies.size())

	var unresolved: Array[String] = []
	var scale_bad: Array[String] = []
	var shared: Dictionary = {}
	var digests: Dictionary = {}
	var heights: Dictionary = {}
	var authored_scale: int = 0
	for e in enemies:
		var eid: String = str(e.get("id"))
		var mid: String = str(e.get("model_id"))
		var model = _ds.get_model(mid) if mid != "" else null
		var state: String = str(e.model_state(model))
		if not state.begins_with("resolved"):
			unresolved.append("%s: %s" % [eid, state])
			continue
		shared[mid] = int(shared.get(mid, 0)) + 1
		var dig: String = FileAccess.get_md5(model.asset_path.replace("res://", "res://"))
		digests[dig] = str(digests.get(dig, "")) + ("," if digests.has(dig) else "") + eid
		var authored: float = _authored_scale(eid)
		if authored > 0.0:
			authored_scale += 1
			if abs(authored - float(model.scale)) > 0.000001:
				scale_bad.append("%s authored %.2f m, record %.2f m" % [eid, authored, float(model.scale)])
		var h: float = _measure(model.asset_path)
		heights[eid] = h
	_check(unresolved.is_empty(), "every template resolves a real model", "" if unresolved.is_empty() else str(unresolved))
	_check(scale_bad.is_empty(),
		"a template that authors a scale has that scale in its model record",
		"checked %d authored, %d bad%s" % [authored_scale, scale_bad.size(), (": " + str(scale_bad)) if not scale_bad.is_empty() else ""])

	var shared_pairs: Array[String] = []
	for mid in shared.keys():
		if int(shared[mid]) > 1:
			shared_pairs.append("%s <- %d templates" % [mid, int(shared[mid])])
	_check(shared_pairs.is_empty(), "no two templates share one model record", str(shared_pairs))

	var dup_assets: Array[String] = []
	for dig in digests.keys():
		var who: String = str(digests[dig])
		if who.contains(","):
			dup_assets.append("%s: %s" % [dig, who])
	_check(dup_assets.is_empty(), "no two templates draw a byte-identical asset", str(dup_assets))

	var used: Dictionary = {}
	for e in enemies:
		used[str(e.get("model_id"))] = true
	var orphan: Array[String] = []
	for p in DirAccess.get_files_at("res://data/models/enemies"):
		if not p.ends_with(".tres"):
			continue
		var rid: String = p.get_basename()
		if not used.has(rid):
			orphan.append(rid)
	_check(orphan.is_empty(), "no model record is orphaned", str(orphan))

	# The Warden was the clone. It is now its own hover rig at its authored size.
	var warden: float = float(heights.get("vault_warden", 0.0))
	var ledge: float = float(heights.get("ledgewarden_construct", 0.0))
	_check(warden > 0.0 and ledge > 0.0 and abs(warden - ledge) > 0.01,
		"the Vault Warden is its own body, not the ledge construct's",
		"base warden %.2f m, base construct %.2f m" % [warden, ledge])
	# The glb is BASE geometry; the record's scale is applied at mount, so the
	# body height in play is base x scale. The Warden's record carries 1.8 (the
	# scale law above holds it to the template), and its base is the hover rig.
	var warden_model = _ds.get_model("enemy_vault_warden")
	_check(warden_model != null and abs(float(warden_model.scale) - 1.8) < 0.000001,
		"the Warden's record carries its authored 1.8 scale",
		"record %.2f x base %.2f m = %.2f m in play" % [float(warden_model.scale) if warden_model != null else 0.0, warden, (float(warden_model.scale) * warden) if warden_model != null else 0.0])

	for eid in FIRST_HOUR:
		var h: float = float(heights.get(eid, 0.0))
		_check(h > 0.2, "%s has a body a player can see" % eid, "height %.2f m" % h)
	var printed: Array[String] = []
	for eid in heights.keys():
		printed.append("%s=%.2f" % [eid, float(heights[eid])])
	print("  measured heights (m): " + ", ".join(printed))

	# The unnamed states must be named.
	var blank = load("res://core/schemas/enemy_data.gd").new()
	_check(str(blank.model_state(null)).begins_with("placeholder"),
		"a template with no model_id names its placeholder", str(blank.model_state(null)))
	blank.model_id = "enemy_not_a_real_id"
	_check(str(blank.model_state(null)).begins_with("missing model id"),
		"a typo'd model_id names itself", str(blank.model_state(null)))
	var wolf = _ds.get_enemy("enemy_wolf") if _ds.has_method("get_enemy") else null
	if wolf != null:
		_check(str(wolf.model_state(_ds.get_model(str(wolf.model_id)))).begins_with("resolved"),
			"a resolved template names its record", str(wolf.model_state(_ds.get_model(str(wolf.model_id)))))
	_finish()


## The scale a template AUTHORED, or -1 when the record has no `scale` line (the
## default 1.0 is not an authored size -- the model's scale wins there).
func _authored_scale(eid: String) -> float:
	# The id is the record stem WITHOUT the file's `enemy_` prefix.
	var path: String = ENEMY_DIR + "enemy_" + eid + ".tres"
	if not FileAccess.file_exists(path):
		return -1.0
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1.0
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("scale = "):
			return float(line.substr("scale = ".length()))
	return -1.0


## Measured body height: the union of every part's AABB in the model root's
## space (the probe's lesson -- max(part.y) is not a body).
func _measure(asset_path: String) -> float:
	var packed := load(asset_path) as PackedScene
	if packed == null:
		return 0.0
	var inst := packed.instantiate()
	root.add_child(inst)
	var box := AABB()
	var have := false
	for mi in _meshes(inst):
		var part: AABB = mi.transform * mi.get_aabb()
		if have:
			box = box.merge(part)
		else:
			box = part
			have = true
	var h: float = box.size.y if have else 0.0
	inst.queue_free()
	return h


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_meshes(c))
	return out


func _finish() -> void:
	print("RESULT: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
