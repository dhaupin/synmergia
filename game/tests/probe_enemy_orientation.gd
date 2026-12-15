extends SceneTree

## probe_enemy_orientation -- one PNG per enemy body beside a 1 m reference post,
## so "does this body stand upright" is a picture and not an opinion.
##
## It draws the shipped .glb (the file the game mounts), not the generator's
## scene, and it prints the body's world-space box from the same nodes, so the
## picture and the number describe one thing.
##
## Run (needs an X display and a renderer; headless draws nothing):
##   xvfb-run -a -s "-screen 0 800x600x24" godot --path game --resolution 800x600 \
##     --script res://tests/probe_enemy_orientation.gd
## PNGs land in /tmp/orient/.

const OUT := "/tmp/orient"
const MODELS := [
	["enemy_training_dummy", "res://data/models/enemies/enemy_training_dummy.glb"],
	["enemy_wolf", "res://data/models/enemies/enemy_wolf.glb"],
	["enemy_slime", "res://data/models/enemies/enemy_slime.glb"],
	["enemy_coast_pecker", "res://data/models/enemies/enemy_coast_pecker.glb"],
	["enemy_salt_wretch", "res://data/models/enemies/enemy_salt_wretch.glb"],
	["enemy_bandit", "res://data/models/enemies/enemy_bandit.glb"],
	["enemy_tidebound_ancient", "res://data/models/enemies/enemy_tidebound_ancient.glb"],
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	light.light_energy = 1.6
	root.add_child(light)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.62, 0.72)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.8
	env.environment = e
	root.add_child(env)
	var cam := Camera3D.new()
	cam.look_at_from_position(Vector3(2.6, 1.5, 2.6), Vector3(0.0, 0.9, 0.0), Vector3.UP)
	cam.fov = 55.0
	cam.current = true
	root.add_child(cam)
	# The reference: a 1 m post beside each body, and a floor at y = 0.
	var ruler := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.04, 1.0, 0.04)
	ruler.mesh = box
	ruler.position = Vector3(-1.0, 0.5, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.85, 0.2)
	ruler.material_override = mat
	root.add_child(ruler)
	var floor_mi := MeshInstance3D.new()
	var plane := BoxMesh.new()
	plane.size = Vector3(6.0, 0.02, 6.0)
	floor_mi.mesh = plane
	floor_mi.position = Vector3(0.0, -0.01, 0.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.34, 0.42, 0.30)
	floor_mi.material_override = fmat
	root.add_child(floor_mi)
	await process_frame

	for row in MODELS:
		var id: String = str(row[0])
		var packed: PackedScene = load(str(row[1]))
		if packed == null:
			print("MISSING %s" % id)
			continue
		var inst := packed.instantiate()
		root.add_child(inst)
		await process_frame
		await process_frame
		var meshes: Array = []
		_collect(inst, meshes)
		var box3 := AABB()
		var have := false
		for m in meshes:
			var mi := m as MeshInstance3D
			if mi.mesh == null:
				continue
			var part: AABB = mi.global_transform * mi.get_aabb()
			box3 = part if not have else box3.merge(part)
			have = true
		print("MODEL %-24s meshes=%d world_box=%s" % [id, meshes.size(), str(box3)])
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png("%s/%s.png" % [OUT, id])
			print("SHOT %s/%s.png" % [OUT, id])
		inst.queue_free()
		await process_frame
	print("DONE")
	quit(0)


func _collect(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)
