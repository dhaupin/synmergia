extends SceneTree

## probe_enemy_world_frame -- the enemy bodies as the GLOBE WORLD draws them.
##
## The asset probe (`probe_enemy_orientation`) proves the .glb is upright; this
## one proves the body the player meets is upright too, because the world adds
## its own stand law (`Enemy._stand_at_rest`). It boots the real world scene,
## finds the starter bodies by their template id, puts a camera 3.2 m off each
## one along the local horizon, and saves one PNG per body to /tmp/orient/.
##
## Run (needs an X display and a renderer; headless draws nothing):
##   xvfb-run -a -s "-screen 0 800x600x24" godot --path game --resolution 800x600 \
##     --script res://tests/probe_enemy_world_frame.gd

const WORLD := "res://scenes/worlds/globe_world.tscn"
const OUT := "/tmp/orient"
const WANTED: Array[String] = ["training_dummy", "wolf", "thistle_boar"]
## The one seat/view law: a receipt camera stands on the seat like a body does.
const SeatLawScript = preload("res://core/world/seat_law.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var packed: PackedScene = load(WORLD)
	if packed == null:
		printerr("FAIL no world scene")
		quit(1)
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	for _i in 8:
		await process_frame
	for _i in 120:
		await physics_frame
	var center: Vector3 = globe.get("planet_center")
	var bodies: Array = []
	_find(globe, bodies)
	var seen: Dictionary = {}
	for body in bodies:
		var data = body.get("enemy_data")
		if data == null:
			continue
		var id := str(data.get("id"))
		if not WANTED.has(id):
			continue
		seen[id] = int(seen.get(id, 0)) + 1
		var up: Vector3 = (body.global_position - center).normalized()
		var fwd: Vector3 = -body.global_transform.basis.z
		fwd = (fwd - up * fwd.dot(up)).normalized()
		var cam := Camera3D.new()
		cam.fov = 50.0
		# A RECEIPT CAMERA IS A BODY AT THIS SEAT: its up is the body's radial,
		# never world +Y. An aim with a world-up hint here shows the body in a
		# rolled view, and a level world on its side reads as a world defect.
		cam.position = body.global_position + fwd * 3.2 + up * 1.3
		root.add_child(cam)
		if not bool(SeatLawScript.aim(cam, body.global_position + up * 0.9, up)):
			print("WORLD %-16s CAMERA AIM REFUSED (up %s)" % [id, str(up)])
		cam.current = true
		var meshes: Array = []
		_collect_meshes(body, meshes)
		var draw := AABB()
		var have := false
		for m in meshes:
			var mi := m as MeshInstance3D
			if not mi.is_visible_in_tree() or mi.mesh == null:
				continue
			var part: AABB = mi.global_transform * mi.get_aabb()
			draw = part if not have else draw.merge(part)
			have = true
		await process_frame
		# The globe re-makes its own pivot camera current every physics frame, so a
		# one-shot `current` is not enough: re-assert it on the frame that draws.
		cam.current = true
		var roll: float = float(SeatLawScript.roll_deg(cam, up))
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png("%s/world_%s_%d.png" % [OUT, id, int(seen[id])])
		print("WORLD %-16s #%d drawn_box=%s up=%.2f,%.2f,%.2f roll=%.2f deg" % [
			id, int(seen[id]), str(draw), up.x, up.y, up.z, roll])
		cam.queue_free()
		await process_frame
	for id in WANTED:
		if not seen.has(id):
			print("WORLD %-16s NOT IN THE WORLD" % id)
	print("DONE")
	quit(0)


func _find(n: Node, out: Array) -> void:
	var script = n.get_script()
	if script != null and str(script.resource_path).ends_with("entities/enemy.gd"):
		out.append(n)
	for c in n.get_children():
		_find(c, out)


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)
