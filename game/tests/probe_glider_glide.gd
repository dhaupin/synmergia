extends SceneTree

## Receipt probe: a glider worn by the HERO, IN THE WORLD, mid-glide.
##
## `probe_glider_worn.gd` stages a stand-in body on a bare plane. That proves
## the socket, not the flight: a wing can sit right on a capsule and still be
## the wrong size over a real hero on real ground. This probe boots the REAL
## globe, lifts the hero 60 m along its own radial, lets the body's OWN glide
## law open the wing (GliderState deploys on the height gate -- no state is
## poked in by hand), and photographs the pair through the camera the player
## actually plays from (`get_viewport().get_camera_3d()`, the hero's pivot).
##
## Needs a renderer: run it under Xvfb with a software driver, not --headless.
##
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game/ --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_glider_glide.gd
##
## Frames land in labs/reports/T0G0BK-SYN-F3VQH-glide_<glider>.png.

const OUT_DIR := "/workspace/project/synmergia/labs/reports"
const OPEN_WORLD_M := 20000.0
const LIFT_M := 60.0
const SETTLE_FRAMES := 90
## Frames to wait for the body's own deploy gate after the drop.
const DEPLOY_WAIT_FRAMES := 240
const GLIDERS := [
        "glider_drift_kite", "glider_gullwing_shade", "glider_reclaimer_ribs",
        "glider_sewn_swallow", "glider_storm_spine", "glider_weaver_kite",
]

var _fail: int = 0


func _initialize() -> void:
        _run()


func _run() -> void:
        await process_frame
        var boot = load("res://tests/support/globe_boot.gd")
        var globe: Node = await boot.boot(self, OPEN_WORLD_M)
        var hero: Node3D = boot.player(globe)
        if hero == null:
                push_error("PROBE FAIL: the globe booted no hero")
                quit(1)
                return
        for _i in range(SETTLE_FRAMES):
                await physics_frame

        for id in GLIDERS:
                await _shot(hero, str(id))

        await boot.teardown(globe, self)
        print("PROBE glider glide: %d gliders, %d failures" % [GLIDERS.size(), _fail])
        quit(0 if _fail == 0 else 1)


## Lift the body along its own up, then let the glide law do the deploying.
func _shot(hero: Node3D, glider_id: String) -> void:
        if "glider_id" in hero:
                hero.set("glider_id", glider_id)
        var up: Vector3 = hero.up_direction if "up_direction" in hero else Vector3.UP
        if up.length_squared() < 0.5:
                up = Vector3.UP
        hero.set("look_pitch", -0.25)
        hero.global_position += up.normalized() * LIFT_M
        # The globe body GLUES to the walk surface: a teleport alone leaves it
        # snapped to the ground with is_on_floor() true, so the glide machine
        # never hears `on_airborne`. Drop the snap and give the body a real
        # downward velocity, which is what walking off a ledge does.
        if "snap_enabled" in hero:
                hero.set("snap_enabled", false)
        if "velocity" in hero:
                hero.set("velocity", -up.normalized() * 3.0)
        var gliding := false
        for _i in range(DEPLOY_WAIT_FRAMES):
                await physics_frame
                var g = hero.get("glider")
                if g != null and g.state == g.State.GLIDING:
                        gliding = true
                        break
        if not gliding:
                push_error("PROBE FAIL: %s never deployed (glider state never reached GLIDING)" % glider_id)
                _fail += 1
        var visual = hero.get("glider_visual")
        if visual == null:
                push_error("PROBE FAIL: %s is not worn (no GliderVisual on the body)" % glider_id)
                _fail += 1
                return
        for _i in range(4):
                await process_frame
        var cam: Camera3D = root.get_viewport().get_camera_3d()
        if cam == null:
                push_error("PROBE FAIL: the viewport has no camera")
                _fail += 1
                return
        var img := root.get_viewport().get_texture().get_image()
        var path := "%s/T0G0BK-SYN-F3VQH-glide_%s.png" % [OUT_DIR, glider_id]
        var err := img.save_png(path)
        if err != OK:
                push_error("PROBE FAIL: could not write %s (err %d)" % [path, err])
                _fail += 1
                return
        print("PROBE wrote %s (%dx%d) gliding=%s cam=%s" % [
                path, img.get_width(), img.get_height(), str(gliding), cam.name])
