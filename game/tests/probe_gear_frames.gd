## probe_gear_frames.gd -- rendered look receipt for the T102 gear library.
##
## Puts the fourteen sculta-authored gear models (T102-SYN-PG07M) on the real
## human male body through GearMount and on a daylight stage, then saves frames:
##   melee  -- mace, legs, bracers (pair), amulet + canon cloak/helm/boots
##   ranged -- crossbow, breather, bracelet (pair), tablet + canon chest/legs
##   bow    -- longbow, legs, amulet + canon chest/boots
##   lineup -- the nine new weapon GLBs side by side, bare meshes
## Every frame is an A/B pair: the gear is hidden for the baseline capture and
## shown for the second, so the ink delta proves the gear is really drawn.
##
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this file is a receipt, not a build gate.
##
## Run:
##   SYN_GEAR_FRAMES_DIR=/tmp/gear_frames \
##   godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_gear_frames.gd
## Optional: SYN_GEAR_FRAMES_ONLY=melee,ranged,bow,lineup renders a subset.
## Pinned in [untriaged] in scripts/testsets.conf (needs a renderer).
extends SceneTree

const ItemSchema = preload("res://core/schemas/item.gd")
const GearMount = preload("res://core/equipment/gear_mount.gd")
const PlayerBodyModel = preload("res://core/entities/player_body_model.gd")
const BodyProfileScript = preload("res://core/schemas/body_profile.gd")

const KITS := [
	{
		"short": "melee",
		"items": [
			"res://data/weapons/wep_guardian_maul.tres",
			"res://data/armors/arm_leather_legs.tres",
			"res://data/armors/arm_iron_armguards.tres",
			"res://data/accessories/acc_necklace_haven_pearl.tres",
			"res://data/accessories/acc_cloak_saltworn.tres",
			"res://data/armors/arm_leather_helm.tres",
			"res://data/armors/arm_leather_boots.tres",
		],
	},
	{
		"short": "ranged",
		"items": [
			"res://data/weapons/wep_iron_crossbow.tres",
			"res://data/armors/arm_diving_helm.tres",
			"res://data/accessories/acc_bracelet_copper.tres",
			"res://data/accessories/acc_tablet_clay.tres",
			"res://data/armors/arm_leather_chest.tres",
			"res://data/armors/arm_leather_legs.tres",
		],
	},
	{
		"short": "bow",
		"items": [
			"res://data/weapons/wep_longbow.tres",
			"res://data/armors/arm_leather_legs.tres",
			"res://data/accessories/acc_necklace_haven_pearl.tres",
			"res://data/armors/arm_leather_boots.tres",
			"res://data/armors/arm_leather_chest.tres",
		],
	},
]
const LINEUP := [
	"gear_mace", "gear_spear", "gear_lance", "gear_scythe",
	"gear_bow", "gear_crossbow", "gear_wand", "gear_relic",
	"gear_sword_longsword",
]
const FOV_BODY := 45.0
const FOV_LINEUP := 55.0
const STRIDE := 4
const INK_THRESHOLD := 0.05
const KIT_MIN_INK := 0.01

var _out_dir := ""
var _pass := 0
var _fail := 0
var _cam: Camera3D = null
var _ds: Node = null


class GearHost extends Node3D:
	var body_model: Node3D = null
	var species_id: String = "human"
	var body_type: String = "male"


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)


func _run() -> void:
	_out_dir = OS.get_environment("SYN_GEAR_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/gear_frames"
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

	# Stage: daylight sky, grass ground, the sun and a front fill light.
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
	_cam.name = "GearFrameCamera"
	_cam.current = true
	root.add_child(_cam)

	var only: String = OS.get_environment("SYN_GEAR_FRAMES_ONLY")
	var wanted: PackedStringArray = only.split(",", false) if not only.is_empty() else PackedStringArray()
	for kit in KITS:
		var short_id: String = str(kit["short"])
		if not wanted.is_empty() and not wanted.has(short_id):
			continue
		await _shoot_kit(kit)
	if wanted.is_empty() or wanted.has("lineup"):
		await _shoot_lineup()
	_finish()


func _mount_body() -> GearHost:
	var host := GearHost.new()
	host.name = "GearFrameHost"
	root.add_child(host)
	var rec: ModelData = PlayerBodyModel.record_for_body("human", "male", _ds)
	var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
	host.body_model = mounted.get("root", null)
	return host


func _shoot_kit(kit: Dictionary) -> void:
	var short_id: String = str(kit["short"])
	var host := _mount_body()
	await process_frame
	await process_frame
	_assert(host.body_model != null, "%s: the human male body mounts" % short_id)
	if host.body_model == null:
		host.queue_free()
		return
	var profile: BodyProfile = BodyProfileScript.for_body("human", "male")
	_assert(profile != null, "%s: the human male profile resolves" % short_id)
	var atts: Array = []
	var models: Array = []
	for path in kit["items"]:
		var item := load(str(path)) as ItemSchema
		_assert(item != null, "%s: %s loads" % [short_id, str(path).get_file()])
		if item == null:
			continue
		var res: Dictionary = GearMount.mount(host.body_model, item, profile, _ds)
		_assert(res.get("node", null) != null, "%s: %s (%s) mounts through GearMount" % [
			short_id, item.id, item.gear_model_id])
		models.append("%s=%s" % [str(item.id), str(item.gear_model_id)])
		for a in res.get("attachments", []):
			atts.append(a)
	# A mounted body faces -Z (the game's forward), so the look camera stands on
	# the -Z side to see the face, the visor and the amulet from the front.
	_cam.fov = FOV_BODY
	_cam.global_position = Vector3(1.05, 1.28, -1.95)
	_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	for a in atts:
		(a as Node3D).visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	for a in atts:
		(a as Node3D).visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= KIT_MIN_INK, "%s: gear draws real ink (%.2f%% of sampled pixels changed)" % [short_id, pct * 100.0])
	var path: String = _out_dir.path_join("gear_%s.png" % short_id)
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	var bare: String = _out_dir.path_join("gear_%s_body_only.png" % short_id)
	_assert(before.save_png(bare) == OK, "saved %s" % bare.get_file())
	print("    %s: %.2f%% changed, %d attachment(s): %s" % [short_id, pct * 100.0, atts.size(), ", ".join(models)])
	for a in atts:
		(a as Node).queue_free()
	host.queue_free()
	await process_frame
	await process_frame


func _shoot_lineup() -> void:
	var group := Node3D.new()
	group.name = "GearLineup"
	root.add_child(group)
	var mounted := 0
	for i in LINEUP.size():
		var mid: String = str(LINEUP[i])
		var model: ModelData = _ds.get_model(mid)
		_assert(model != null and ResourceLoader.exists(model.asset_path), "lineup: %s resolves its GLB" % mid)
		if model == null:
			continue
		var packed := load(model.asset_path) as PackedScene
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		# The row is centred on the LIST, so the eight-model receipt keeps the
		# exact geometry it had and a ninth model joins it in frame.
		var stride: float = float(LINEUP.size() - 1) * 0.62
		inst.position = Vector3(-stride * 0.5 + float(i) * 0.62, 0.72, 0.0)
		inst.rotation.y = deg_to_rad(-28.0)
		group.add_child(inst)
		mounted += 1
	await process_frame
	await process_frame
	_assert(mounted == LINEUP.size(), "lineup: %d of %d weapon models instantiate" % [mounted, LINEUP.size()])
	_cam.fov = FOV_LINEUP
	_cam.global_position = Vector3(0.0, 1.18, 4.0 * float(LINEUP.size()) / 8.0)
	_cam.look_at(Vector3(0.0, 1.02, 0.0), Vector3.UP)
	group.visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	group.visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= KIT_MIN_INK, "lineup: weapons draw real ink (%.2f%% of sampled pixels changed)" % (pct * 100.0))
	var path: String = _out_dir.path_join("gear_lineup_weapons.png")
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    lineup: %.2f%% changed, %d models" % [pct * 100.0, mounted])
	group.queue_free()
	await process_frame
	await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


## Fraction of sampled pixels that changed by more than INK_THRESHOLD between
## the hidden baseline and the shown frame.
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


func _finish() -> void:
	print("GearFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
