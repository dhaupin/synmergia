## probe_mount_frames.gd -- rendered look receipt for the eleven mount models.
##
## Puts each mount's authored model through MountVisual under a real human male
## body, seated by the ONE law GlobeWorldPlayer uses (`-(SKIN + seat)` for the
## model, the body's soles on the pad top), on a daylight stage, and saves
## frames. Every frame is an A/B pair: the mount is hidden for the baseline
## capture and shown for the second, so the ink delta proves the model is really
## DRAWN and not just resolved.
##
## Needs a real renderer; --headless draws nothing, so this file is a receipt,
## not a build gate.
##
## Run:
##   SYN_MOUNT_FRAMES_DIR=/tmp/mount_frames \
##   xvfb-run -a godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_mount_frames.gd
## Optional: SYN_MOUNT_FRAMES_ONLY=mount_gullwing,mount_pearl_ray
## Pinned in [untriaged] in scripts/testsets.conf (needs a renderer).
extends SceneTree

const MountVisualScript = preload("res://entities/mount_visual.gd")
const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")

const SKIN: float = 1.0          # GlobeWorldPlayer.SKIN (the body's origin above its soles)
const MOUNTS := [
        "mount_plains_runner",
        "mount_meadow_pacer",
        "mount_storm_lancer",
        "mount_gm_skywarden",
        "mount_gullwing",
        "mount_moonwing_moth",
        "mount_skyreef_soarer",
        "mount_vesper_whale",
        "mount_trench_wyrm",
        "mount_pearl_ray",
        "mount_reef_glider",
]
const FOV_BODY: float = 44.0
const FOV_LINEUP: float = 50.0
const INK_THRESHOLD: float = 0.06
const STRIDE: int = 4
const MIN_INK: float = 0.02

var _ds = null
var _cam: Camera3D = null
var _out_dir: String = ""
var _passed: int = 0
var _failed: int = 0


func _init() -> void:
        _out_dir = OS.get_environment("SYN_MOUNT_FRAMES_DIR")
        if _out_dir.is_empty():
                _out_dir = "res://captures/agent/mount_frames"
        if _out_dir.begins_with("res://"):
                _out_dir = ProjectSettings.globalize_path(_out_dir)
        DirAccess.make_dir_recursive_absolute(_out_dir)
        await process_frame
        await process_frame
        _ds = root.get_node_or_null("DataService")
        _assert(_ds != null, "DataService autoload present")
        if _ds == null:
                _finish()
                return
        if not _ds._loaded:
                _ds.load_all_data()

        _stage()

        var only: String = OS.get_environment("SYN_MOUNT_FRAMES_ONLY")
        var wanted: PackedStringArray = only.split(",", false) if not only.is_empty() else PackedStringArray()
        for mount_id in MOUNTS:
                if not wanted.is_empty() and not wanted.has(str(mount_id)):
                        continue
                await _shoot_mount(str(mount_id))
        if wanted.is_empty() or wanted.has("lineup"):
                await _shoot_lineup()
        _finish()


func _stage() -> void:
        var world_env := WorldEnvironment.new()
        var env := Environment.new()
        env.background_mode = Environment.BG_COLOR
        env.background_color = Color(0.42, 0.56, 0.72)
        env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
        env.ambient_light_color = Color(0.60, 0.66, 0.76)
        env.ambient_light_energy = 0.55
        world_env.environment = env
        root.add_child(world_env)

        var sun := DirectionalLight3D.new()
        sun.rotation_degrees = Vector3(-48.0, 20.0, 0.0)
        sun.light_energy = 1.6
        sun.shadow_enabled = true
        sun.light_cull_mask = 0xFFFFF
        root.add_child(sun)
        var fill := DirectionalLight3D.new()
        fill.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
        fill.light_energy = 0.45
        fill.shadow_enabled = false
        fill.light_cull_mask = 0xFFFFF
        root.add_child(fill)

        var ground_mesh := PlaneMesh.new()
        ground_mesh.size = Vector2(160.0, 160.0)
        var ground_mat := StandardMaterial3D.new()
        ground_mat.albedo_color = Color(0.30, 0.36, 0.26)
        ground_mat.roughness = 1.0
        ground_mesh.material = ground_mat
        var ground := MeshInstance3D.new()
        ground.name = "Ground"
        ground.mesh = ground_mesh
        root.add_child(ground)

        _cam = Camera3D.new()
        _cam.name = "MountFrameCamera"
        _cam.current = true
        root.add_child(_cam)


## One mount, one body: the model at the body's ground point, the body's soles
## on the pad top -- the same two numbers GlobeWorldPlayer applies.
func _shoot_mount(mount_id: String) -> void:
        var mount = _ds.get_mount(mount_id)
        _assert(mount != null, "%s: the mount record resolves" % mount_id)
        if mount == null:
                return
        var record = _ds.get_model(mount_id)
        _assert(record != null, "%s: its ModelData record resolves" % mount_id)
        if record == null:
                return
        var seat: float = MountVisualScript.seat_height_of(record)
        _assert(seat > 0.0, "%s: authors a seat (%.3f m)" % [mount_id, seat])

        var host := Node3D.new()
        host.name = "MountHost"
        host.position.y = SKIN + seat   # the body origin's height over the ground
        root.add_child(host)

        var visual = MountVisualScript.new()
        visual.name = "MountVisual"
        host.add_child(visual)
        var worn: bool = visual.wear(mount)
        _assert(worn, "%s: MountVisual wears the model" % mount_id)
        if not worn:
                host.queue_free()
                return
        visual.position = Vector3(0.0, -(SKIN + seat), 0.0)

        var body := _body_at(seat)
        await process_frame
        await process_frame

        _cam.fov = FOV_BODY
        _cam.global_position = Vector3(3.2, 2.7, -4.8)
        _cam.look_at(Vector3(0.0, 1.5, 0.0), Vector3.UP)

        visual.visible = false
        await process_frame
        await process_frame
        var before: Image = await _grab()
        visual.visible = true
        await process_frame
        await process_frame
        var after: Image = await _grab()
        var pct: float = _ink_delta(before, after)
        _assert(pct >= MIN_INK, "%s: the model draws real ink (%.2f%% changed)" % [mount_id, pct * 100.0])
        var shot: String = _out_dir.path_join("mount_%s.png" % mount_id.trim_prefix("mount_"))
        _assert(after.save_png(shot) == OK, "%s: saved %s" % [mount_id, shot.get_file()])
        var bare: String = _out_dir.path_join("mount_%s_bare.png" % mount_id.trim_prefix("mount_"))
        before.save_png(bare)
        print("    %s: seat %.2f m, %.2f%% changed -> %s" % [mount_id, seat, pct * 100.0, shot.get_file()])

        if body != null:
                body.queue_free()
        host.queue_free()
        await process_frame
        await process_frame


## The human male body with its soles on `seat` (the pad top), seated by the
## same law GlobeWorldPlayer._seat_species_model applies: the model's lowest
## point lands SKIN below the body origin, and the origin sits `seat` above the
## ground while mounted.
func _body_at(seat: float) -> Node3D:
        var host := Node3D.new()
        host.name = "RiderBody"
        host.position.y = SKIN + seat
        root.add_child(host)
        var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
        if rec == null:
                _assert(false, "the human male body record resolves")
                return host
        var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
        var body := mounted.get("root", null) as Node3D
        _assert(body != null, "the human male body mounts")
        if body != null:
                var lowest: float = _lowest_y(body, host)
                body.position.y = -SKIN - lowest
        return host


## The body model's lowest drawn point in `frame`'s local space (the same walk
## GlobeWorldPlayer._seat_species_model does).
func _lowest_y(node: Node3D, frame: Node3D) -> float:
        var to_frame: Transform3D = frame.global_transform.affine_inverse()
        var lowest: float = INF
        var stack: Array = [node]
        while not stack.is_empty():
                var n: Node = stack.pop_back()
                for c in n.get_children():
                        stack.append(c)
                if n is MeshInstance3D:
                        var mi := n as MeshInstance3D
                        var ab: AABB = mi.get_aabb()
                        var xform: Transform3D = to_frame * mi.global_transform
                        for xi in [ab.position.x, ab.end.x]:
                                for yi in [ab.position.y, ab.end.y]:
                                        for zi in [ab.position.z, ab.end.z]:
                                                var p: Vector3 = xform * Vector3(xi, yi, zi)
                                                lowest = minf(lowest, p.y)
        return 0.0 if lowest == INF else lowest


func _shoot_lineup() -> void:
        var group := Node3D.new()
        group.name = "MountLineup"
        root.add_child(group)
        var shown := 0
        for i in MOUNTS.size():
                var model: ModelData = _ds.get_model(str(MOUNTS[i]))
                if model == null or not ResourceLoader.exists(model.asset_path):
                        _assert(false, "lineup: %s resolves its GLB" % str(MOUNTS[i]))
                        continue
                var packed := load(model.asset_path) as PackedScene
                if packed == null:
                        continue
                var inst := packed.instantiate() as Node3D
                inst.position = Vector3((float(i) - 5.0) * 1.55, 0.0, 0.0)
                inst.rotation.y = deg_to_rad(-24.0)
                group.add_child(inst)
                shown += 1
        await process_frame
        await process_frame
        _assert(shown == MOUNTS.size(), "lineup: %d of %d mount models instantiate" % [shown, MOUNTS.size()])
        _cam.fov = FOV_LINEUP
        _cam.global_position = Vector3(0.0, 3.4, 13.5)
        _cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
        group.visible = false
        await process_frame
        await process_frame
        var before: Image = await _grab()
        group.visible = true
        await process_frame
        await process_frame
        var after: Image = await _grab()
        var pct: float = _ink_delta(before, after)
        _assert(pct >= MIN_INK, "lineup: the mounts draw real ink (%.2f%% changed)" % (pct * 100.0))
        var shot: String = _out_dir.path_join("mount_lineup.png")
        _assert(after.save_png(shot) == OK, "lineup: saved %s" % shot.get_file())
        print("    lineup: %.2f%% changed, %d models -> %s" % [pct * 100.0, shown, shot.get_file()])
        group.queue_free()
        await process_frame
        await process_frame


func _grab() -> Image:
        await RenderingServer.frame_post_draw
        return root.get_texture().get_image()


func _ink_delta(a: Image, b: Image) -> float:
        var w: int = mini(a.get_width(), b.get_width())
        var h: int = mini(a.get_height(), b.get_height())
        var changed: int = 0
        var total: int = 0
        var y := 0
        while y < h:
                var x := 0
                while x < w:
                        var ca: Color = a.get_pixel(x, y)
                        var cb: Color = b.get_pixel(x, y)
                        var d: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
                        if d > INK_THRESHOLD:
                                changed += 1
                        total += 1
                        x += STRIDE
                y += STRIDE
        return float(changed) / float(maxi(total, 1))


func _assert(ok: bool, label: String) -> void:
        if ok:
                _passed += 1
                print("  PASS %s" % label)
        else:
                _failed += 1
                print("  FAIL %s" % label)


func _finish() -> void:
        print("MOUNT FRAMES: %d passed, %d failed" % [_passed, _failed])
        quit(0 if _failed == 0 else 1)
