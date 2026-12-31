extends SceneTree

## Receipt probe: a glider's authored model WORN over a body, with pixels.
##
## This is a STAGED model frame, not a gameplay frame: it builds a flat ground
## plane, a stand-in body at the origin and the real GliderVisual on the real
## record, then photographs the pair from a level camera at a player's eye
## height. It proves what the wing LOOKS like where the body wears it; it says
## nothing about glide physics (that is GliderState's law, and the world is not
## booted here).
##
## Needs a renderer: run it under Xvfb with a software driver, not --headless
## (a headless viewport has no texture to read).
##
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game/ --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_glider_worn.gd
##
## Frames land in labs/reports/T0G06V-SYN-0XPWG-worn_<glider>_<view>.png.

const OUT_DIR := "/workspace/project/synmergia/labs/reports"
const BODY_HEIGHT_M := 1.70
const BODY_RADIUS_M := 0.26

## The gliders to photograph, and the camera each is shot from (position,
## look-at). A 3/4 front and a side are the two views that show a wing.
const SHOTS := [
	{"id": "glider_drift_kite", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_drift_kite", "view": "side", "eye": Vector3(4.6, 2.6, 0.9), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_drift_kite", "view": "top", "eye": Vector3(0.8, 5.0, -2.4), "at": Vector3(0.0, 2.0, 0.0)},
	{"id": "glider_gullwing_shade", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_sewn_swallow", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_storm_spine", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_weaver_kite", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
	{"id": "glider_reclaimer_ribs", "view": "front", "eye": Vector3(2.2, 2.9, -4.0), "at": Vector3(0.0, 1.85, 0.0)},
]

var _ds = null


func _initialize() -> void:
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		push_error("PROBE FAIL: no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()

	var stage := Node3D.new()
	stage.name = "Stage"
	root.add_child(stage)
	_build_ground(stage)
	_build_light(stage)
	_build_body(stage)

	var camera := Camera3D.new()
	camera.name = "Eye"
	camera.fov = 62.0
	stage.add_child(camera)
	camera.current = true

	var visual := GliderVisual.new()
	visual.name = "GliderVisual"
	stage.add_child(visual)

	var failures := 0
	for shot in SHOTS:
		var glider = _ds.get_mount(str(shot["id"]))
		if glider == null:
			push_error("PROBE FAIL: no record %s" % shot["id"])
			failures += 1
			continue
		if not visual.wear(glider, _ds):
			push_error("PROBE FAIL: %s wears nothing" % shot["id"])
			failures += 1
			continue
		# The body's own wear law: the grip bar rides at the shoulder line.
		visual.position = Vector3(0.0, visual.origin_lift(), 0.0)
		camera.position = shot["eye"]
		camera.look_at_from_position(shot["eye"], shot["at"], Vector3.UP)
		for _i in range(6):
			await process_frame
		var img := root.get_viewport().get_texture().get_image()
		var path := "%s/T0G06V-SYN-0XPWG-worn_%s_%s.png" % [OUT_DIR, shot["id"], shot["view"]]
		var err := img.save_png(path)
		if err != OK:
			push_error("PROBE FAIL: could not write %s (err %d)" % [path, err])
			failures += 1
		else:
			print("PROBE wrote %s (%dx%d)" % [path, img.get_width(), img.get_height()])
		visual.clear()

	print("PROBE glider worn: %d shots, %d failures" % [SHOTS.size(), failures])
	quit(0 if failures == 0 else 1)


## A flat plane the body stands on, so the wing has a horizon behind it.
func _build_ground(stage: Node3D) -> void:
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	var plane := PlaneMesh.new()
	plane.size = Vector2(24.0, 24.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.45, 0.38)
	ground.material_override = mat
	stage.add_child(ground)


func _build_light(stage: Node3D) -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-46.0, 38.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	stage.add_child(sun)
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.72, 0.86)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.7
	sky.environment = env
	stage.add_child(sky)


## The body the wing is worn over: a capsule whose head is at BODY_HEIGHT_M.
## A stand-in, named so nobody mistakes it for a species model.
func _build_body(stage: Node3D) -> void:
	var body := MeshInstance3D.new()
	body.name = "BodyStandIn"
	var capsule := CapsuleMesh.new()
	capsule.radius = BODY_RADIUS_M
	capsule.height = BODY_HEIGHT_M
	body.mesh = capsule
	body.position = Vector3(0.0, BODY_HEIGHT_M * 0.5, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.32, 0.36)
	body.material_override = mat
	stage.add_child(body)
