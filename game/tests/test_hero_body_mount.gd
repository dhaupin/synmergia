## test_hero_body_mount - the hero's body is the species body, not a ball.
##
## The defect (round 34, real 800x450 frame): the hero drew as a smooth olive
## ball. The globe scene built a gold SphereMesh placeholder and named it
## NOTHING, while PlayerBase._apply_species_model() mounts the species body
## from its ModelData record and hides only placeholder meshes BY NAME. The
## mount worked; the hide pass could not find the ball.
##
## Legs:
##   1. the globe body mounts the human/male record and its measured height is
##      the profile's authored height (the ball is gone by name)
##   2. a second identity (akkan/female) reaches the mount through the same
##      CharacterData door -- the body cannot wear one species' hitbox and
##      another species' mesh
##   3. the placeholder is HIDDEN only after a real mount, and a refused mount
##      leaves it VISIBLE (a missing asset is never erased)
##   4. the scene's placeholder is named by the one law the hide pass reads
##   5. the collision shape is untouched by the mount
##
## No pixels here: this gate is geometry, names and numbers. The lane's frame
## is `artifacts/play/lane35-body-first-frame.png`.
extends SceneTree

const HERO_BODY := "res://entities/globe_player.gd"
const SCENE_SRC := "res://scenes/worlds/globe_world.gd"
const CHARACTER := "res://core/schemas/character_data.gd"

var _passed := 0
var _failed := 0
var _ds: Node = null


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _initialize() -> void:
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()

	var gm = root.get_node_or_null("GameManager")

	# --- 1. the hero mounts its own species body -------------------------
	var human := _hero("human", "male", gm)
	await process_frame
	await process_frame
	await process_frame
	if human == null:
		_fail("the globe body could not be built under root")
		_finish()
		return
	_check(human.body_model != null,
		"the globe body mounts a ModelData body (mounted=%s)" % str(human.body_model != null))
	_check(human.body_model_anim != null, "the mounted body carries an AnimationPlayer")
	var h: float = _mounted_height(human.body_model)
	var want: float = 1.633
	_check(absf(h - want) <= 0.05,
		"the mounted human/male body measures %.3f m (profile authors %.3f m)" % [h, want])

	var placeholder := human.get_node_or_null("BodyPlaceholder")
	_check(placeholder != null, "the scene's placeholder exists on the body")
	_check(placeholder != null and not placeholder.visible,
		"the placeholder is HIDDEN once the record's body mounted")

	# The mount never touches the collider; the deferred HITBOX law replaces
	# the scene's sphere with the one species-fair player capsule. Assert the
	# capsule (the law), not the sphere (the scene's pre-ready guess).
	var col: Shape3D = _first_shape(human)
	var col_h: float = -1.0
	if col is CapsuleShape3D:
		col_h = (col as CapsuleShape3D).height
	_check(col_h >= 1.0,
		"the collider is the one player hitbox capsule after the mount (h=%.2f m)" % col_h)
	human.queue_free()

	# --- 2. a second identity reaches the same mount door ------------------
	var akkan := _hero("akkan", "female", gm)
	if akkan != null:
		await process_frame
		await process_frame
		await process_frame
		_check(akkan.body_model != null, "an akkan/female body mounts its own record")
		var ah: float = _mounted_height(akkan.body_model)
		_check(absf(ah - 1.742) <= 0.05,
			"the mounted akkan/female body measures %.3f m (profile authors 1.742 m)" % ah)
		akkan.queue_free()

	# --- 3. a refused mount keeps the placeholder VISIBLE -----------------
	var kept := _bare_body()
	var refused: Dictionary = PlayerBodyModel.mount_body(kept, "no_such_species", "male", _ds)
	_check(refused.get("root", null) == null, "a species with no record mounts nothing")
	var kept_ph := kept.get_node_or_null("BodyPlaceholder")
	_check(kept_ph != null and kept_ph.visible,
		"a refused mount leaves the placeholder VISIBLE (never an empty hero)")
	kept.queue_free()

	# --- 4. the scene names its placeholder by the one hide law ----------
	var scene_src: String = _read(SCENE_SRC)
	_check(scene_src.contains("mi.name = \"BodyPlaceholder\""),
		"globe_world._build_player names its placeholder BodyPlaceholder")
	_check(scene_src.contains("PlayerBase._apply_species_model"), "the scene records WHY the name matters")

	# --- 5. the hide law's own spelling is the one the model uses --------
	var base_src: String = _read("res://entities/player/player_base.gd")
	_check(base_src.contains("to_lower().contains(\"placeholder\")"),
		"the hide pass matches the word 'placeholder' (one law, one spelling)")

	_finish()


## Build a globe body with the scene's own placeholder shape, seated under
## root. `selected_character_data` carries the species/presentation identity
## through the SAME door the boot uses.
func _hero(species_id: String, body_type: String, gm) -> Node:
	var script: GDScript = load(HERO_BODY)
	if script == null:
		return null
	var body: CharacterBody3D = CharacterBody3D.new()
	body.set_script(script)
	body.name = "HeroProbe_%s_%s" % [species_id, body_type]
	var col := CollisionShape3D.new()
	var capsule := SphereShape3D.new()
	capsule.radius = 1.0
	col.shape = capsule
	col.name = "CollisionShape3D"
	body.add_child(col)
	var placeholder := MeshInstance3D.new()
	placeholder.name = "BodyPlaceholder"
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	placeholder.mesh = mesh
	body.add_child(placeholder)
	if gm != null:
		var cd = load(CHARACTER).new()
		cd.species_id = species_id
		cd.body_type = body_type
		gm.selected_character_data = cd
	root.add_child(body)
	return body


## A bare Node3D host with the placeholder only: the refusal leg must not need
## a whole globe.
func _bare_body() -> Node3D:
	var host := Node3D.new()
	var placeholder := MeshInstance3D.new()
	placeholder.name = "BodyPlaceholder"
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	placeholder.mesh = mesh
	host.add_child(placeholder)
	root.add_child(host)
	return host


func _first_shape(n: Node) -> Shape3D:
	for c in n.get_children():
		if c is CollisionShape3D:
			return (c as CollisionShape3D).shape
	return null


func _mounted_height(node: Node) -> float:
	if node == null:
		return 0.0
	var lo := INF
	var hi := -INF
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			var aabb: AABB = n.get_aabb()
			var p0: Vector3 = n.global_transform * aabb.position
			var p1: Vector3 = n.global_transform * (aabb.position + Vector3(0, aabb.size.y, 0))
			lo = minf(lo, minf(p0.y, p1.y))
			hi = maxf(hi, maxf(p0.y, p1.y))
		for c in n.get_children():
			stack.append(c)
	return 0.0 if hi < lo else hi - lo


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


func _finish() -> void:
	print("[test_hero_body_mount] %d passed, %d failed" % [_passed, _failed])
	if _passed + _failed == 0:
		print("   FAIL  the gate ran no checks")
		quit(2)
		return
	quit(0 if _failed == 0 else 1)
