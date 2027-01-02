# probe_two_rooms_frame.gd -- a PIXEL RECEIPT of two live rooms on ONE floor.
#
# The gates measure that two rooms of one dungeon answer one floor line with
# separate boss slots. This probe DRAWS it: it boots the real globe, opens TWO
# real rooms of the same dungeon, seats a hero in each through the seat door,
# lets both bosses stand on their own slots, settles the room's gravity, and
# photographs the frame through the FIRST HERO'S OWN PIVOT CAMERA -- the one
# camera a player really looks through, never a camera this probe adds.
#
# Output: res://captures/agent/two_rooms.png (game/captures/agent/), plus the
# measured y and slot of both bosses and both heroes on stdout.
#
# It needs a renderer (Mesa lavapipe under xvfb is enough); under --headless
# there are no pixels, so this file is a receipt, not a build gate.
#
# Run (with the Mesa staging play_native.sh performs):
#   export PATH=/workspace/homes/c7378c158f5585a2e5d359fb/.local/bin:$PATH
#   GL=/tmp/play-gl/root
#   LD_LIBRARY_PATH=$GL/usr/lib/x86_64-linux-gnu \
#   VK_ICD_FILENAMES=$GL/usr/share/vulkan/icd.d/lvp_icd.json \
#   LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
#   xvfb-run -a -s "-screen 0 1280x720x24" \
#     godot --path game --rendering-driver vulkan --resolution 1280x720 \
#       --script res://tests/probe_two_rooms_frame.gd
extends SceneTree

const DUNGEON := "zone_dungeon_sunken_vault"
const OUT_PNG := "res://captures/agent/two_rooms.png"
## Two seconds of room gravity at 60 Hz, so all four bodies really land.
const SETTLE_FRAMES := 120
## Frames after the aim/camera so the pivot and the draw both catch up.
const SHOT_FRAMES := 12
## Where each hero stands behind the bosses: inside the hall, on the slab.
const HERO_BACK_M: float = 8.0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, 20000.0, "")
	if globe == null:
		printerr("FAIL: the globe did not boot")
		quit(1)
		return
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	if zm == null or es == null or svc == null or ds == null:
		printerr("FAIL: services missing zm=%s es=%s spawn=%s ds=%s" % [
			str(zm != null), str(es != null), str(svc != null), str(ds != null)])
		quit(1)
		return
	zm.register_zone(load("res://data/zones/%s.tres" % DUNGEON))
	# TWO rooms of the SAME dungeon: one floor line, two slots.
	var room_a: String = str(zm.create_instance(DUNGEON, "frame_room_a"))
	var room_b: String = str(zm.create_instance(DUNGEON, "frame_room_b"))
	if room_a == "" or room_b == "":
		printerr("FAIL: the two rooms did not open")
		quit(1)
		return
	var frame_a: Dictionary = zm.resolve_zone_or_room(room_a)
	var frame_b: Dictionary = zm.resolve_zone_or_room(room_b)
	var seat: Vector3 = frame_a.get("seat", Vector3.ZERO)
	var boss_a_point: Vector3 = frame_a.get("boss_seat", Vector3.ZERO)
	var boss_b_point: Vector3 = frame_b.get("boss_seat", Vector3.ZERO)
	print("  rooms %s/%s slots %s/%s" % [room_a, room_b,
		str(frame_a.get("slot", -1)), str(frame_b.get("slot", -2))])
	print("  seat=%s bosses %s / %s" % [str(seat), str(boss_a_point), str(boss_b_point)])

	# The scene's own player boots on the surface with a camera and a death
	# panel in this --script lane; park it and hide the panel.
	var scene_player = boot.player(globe)
	if scene_player != null and is_instance_valid(scene_player):
		scene_player.set("is_local_player", false)
		var dead_panel = root.find_child("RespawnUI", true, false)
		if dead_panel != null and dead_panel is CanvasItem:
			(dead_panel as CanvasItem).visible = false

	var GP: GDScript = load("res://entities/globe_player.gd")
	var hero_a: Node3D = GP.new()
	hero_a.name = "RoomAHero"
	hero_a.entity_id = "two_rooms_hero_a"
	hero_a.display_name = "Room A Hero"
	hero_a.level = 60
	globe.add_child(hero_a)
	# The WORLD SCENE builds this pivot on its own player; a probe body has
	# none, so build the same one and let `_place_camera_pivot` carry it.
	var pivot: Node3D = Node3D.new()
	pivot.name = "CameraPivot"
	hero_a.add_child(pivot)
	var hero_cam: Camera3D = Camera3D.new()
	hero_cam.name = "Camera3D"
	hero_cam.position = Vector3(0, 2.2, 4.5)
	hero_cam.fov = 70.0
	hero_cam.current = true
	pivot.add_child(hero_cam)
	await process_frame
	es.register_entity(hero_a, null, str(hero_a.entity_id))

	var hero_b: Node3D = GP.new()
	hero_b.name = "RoomBHero"
	hero_b.entity_id = "two_rooms_hero_b"
	hero_b.display_name = "Room B Hero"
	hero_b.level = 60
	globe.add_child(hero_b)
	await process_frame
	es.register_entity(hero_b, null, str(hero_b.entity_id))

	# Each hero stands BEHIND its own room's boss, so one camera sees both.
	var hero_a_point: Vector3 = seat + Vector3(2.5, 0.0, HERO_BACK_M)
	var hero_b_point: Vector3 = seat + Vector3(7.5, 0.0, HERO_BACK_M)
	var seated_a: bool = zm.seat_in_instance(hero_a, room_a, hero_a_point)
	var seated_b: bool = zm.seat_in_instance(hero_b, room_b, hero_b_point)
	# A frame takes wall-clock seconds and the entry grace is 10 s: extend the
	# SAME reason the game grants, so the shot shows living bodies, not corpses.
	var df = root.get_node_or_null("DeathFeatures")
	if df != null and df.has_method("grant_invincibility"):
		df.grant_invincibility("two_rooms_hero_a", 600.0, "instance_entry")
		df.grant_invincibility("two_rooms_hero_b", 600.0, "instance_entry")
	var boss_a = svc.get_instance_boss(room_a)
	var boss_b = svc.get_instance_boss(room_b)
	if boss_a == null:
		boss_a = svc.spawn_instance_boss(room_a, ds.get_zone(DUNGEON),
			svc.world_boss_spec_for_zone(DUNGEON))
	if boss_b == null:
		boss_b = svc.spawn_instance_boss(room_b, ds.get_zone(DUNGEON),
			svc.world_boss_spec_for_zone(DUNGEON))
	print("  seated hero_a=%s hero_b=%s bosses %s/%s" % [str(seated_a), str(seated_b),
		str(boss_a != null), str(boss_b != null)])

	for _i in range(SETTLE_FRAMES):
		await physics_frame

	# Aim with the body's OWN look law at the midpoint between the two bosses,
	# so both are framed with the hero in the foreground.
	if boss_a != null and is_instance_valid(boss_a) and boss_b != null and is_instance_valid(boss_b):
		var mid: Vector3 = ((boss_a as Node3D).global_position
			+ (boss_b as Node3D).global_position) * 0.5
		var toward: Vector3 = mid - hero_a.global_position
		var yaw: float = float(hero_a.call("facing_yaw", Vector3.UP, toward))
		hero_a.set("look_yaw", yaw)
		hero_a.set("look_pitch", -0.06)
	for _i in range(3):
		var panel = root.find_child("RespawnUI", true, false)
		if panel != null and panel is CanvasItem:
			(panel as CanvasItem).visible = false
		await process_frame
	var cam: Camera3D = hero_a.call("_get_camera")
	if cam != null:
		cam.current = true
	for _i in range(SHOT_FRAMES):
		await process_frame

	print("  hero_a y %.2f (on_floor=%s) at %s" % [
		hero_a.global_position.y, str(hero_a.call("is_on_floor")),
		str(hero_a.global_position)])
	print("  hero_b y %.2f (on_floor=%s) at %s" % [
		hero_b.global_position.y, str(hero_b.call("is_on_floor")),
		str(hero_b.global_position)])
	for pair in [["boss_a", boss_a], ["boss_b", boss_b]]:
		var body = pair[1]
		print("  %s y %.2f at %s" % [str(pair[0]),
			(body as Node3D).global_position.y if body != null and is_instance_valid(body) else INF,
			str((body as Node3D).global_position) if body != null and is_instance_valid(body) else "none"])
	print("  camera=%s pos=%s current=%s" % [str(cam != null),
		str(cam.global_position) if cam != null else "none",
		str(cam.current) if cam != null else "false"])

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://captures/agent"))
	var image: Image = null
	var deadline: int = Time.get_ticks_msec() + 8000
	while image == null and Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		image = root.get_texture().get_image()
	if image == null or image.is_empty():
		printerr("FAIL: no viewport image was returned")
		quit(1)
		return
	var path: String = ProjectSettings.globalize_path(OUT_PNG)
	var err: int = image.save_png(path)
	print("  saved %s (err=%d, %dx%d)" % [path, err, image.get_width(), image.get_height()])

	await boot.teardown(globe, self)
	quit(0 if err == OK else 1)
