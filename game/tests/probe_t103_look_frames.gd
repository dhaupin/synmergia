## probe_t103_look_frames.gd -- rendered look receipts for the T103 perf changes
## (T103-SYN-DEXY5): the capped fallback primitives and the capped cylinders.
##
## Three receipts, each rendered at 1280x720 on the real node/mesh/material:
##   1. T103-SYN-DEXY5-portal.png + -portal-crop.png
##      The real dungeon portal from `globe_world._build_portal_visuals(portal)`
##      (stone arch folded by DressMerge.merge_under, rune band BoxMesh, the
##      upright teal torus ring, the inner shimmer disc cylinder, the lamp) on a
##      dusk stage, plus a 4x nearest crop of the ring's right tube edge.
##   2. T103-SYN-DEXY5-cylinders.png + -cylinders-crop.png
##      A prop line-up built by the real entity builders whose bare
##      `CylinderMesh.new()` defaults T103 capped: `VillageProps._glow_column`,
##      `StarterVillage._barrel/_sack/_bollard/_pot/_pole_at/_log`,
##      `PansMonolith._cyl/_pole`, `FerryVessel._cyl`, `CapitolMonolith._cyl/_pole`.
##      The crop is a 4x nearest blow-up of the pans drum, ferry cask and
##      capitol drum so the 10-14 sided silhouettes are readable.
##   3. T103-SYN-DEXY5-placeholders.png + -placeholders-crop.png
##      The capped fallback bodies side by side: the guard placeholder capsule
##      (`globe_world._build_guard_visuals`), a real escort post
##      (`entities/escort_post.gd` `_ready`: Torso capsule, Head sphere, Satchel,
##      WayToken torus), the agent placeholder sphere
##      (`core/services/agent_body_service.gd._mesh`) and the player fallback
##      ball (mesh/material mirrored from `globe_world`'s player BodyPlaceholder;
##      the segment counts are read back from the source file and asserted).
##
## Needs a real renderer: Mesa lavapipe (Vulkan) under Xvfb; `--headless`
## draws nothing, so this file is a pixel receipt, not a build gate.
##
## Run (staged roots /tmp/t096gl/root + /tmp/lookgl; see the T099 report):
##   unshare -rm sh -c 'mount --bind /tmp/lookgl/bin /usr/bin && export
##     LD_LIBRARY_PATH=/tmp/lookgl/root/usr/lib/x86_64-linux-gnu:/tmp/t096gl/root/usr/lib/x86_64-linux-gnu
##     && exec /tmp/t096gl/root/usr/bin/Xvfb :97 -screen 0 1280x720x24 -nolisten tcp
##     -xkbdir /tmp/t096gl/root/usr/share/X11/xkb' > /tmp/look_xvfb.log 2>&1 &
##   DISPLAY=:97 LD_LIBRARY_PATH=/tmp/lookgl/root/usr/lib/x86_64-linux-gnu:/tmp/t096gl/root/usr/lib/x86_64-linux-gnu \
##     VK_ICD_FILENAMES=/tmp/t096gl/root/usr/share/vulkan/icd.d/lvp_icd.json \
##     VK_DRIVER_FILES=$VK_ICD_FILENAMES LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
##     SYN_LOOK_FRAMES_DIR=<abs dir> godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_t103_look_frames.gd
## Output names are prefixed T103-SYN-DEXY5-. Pinned in [untriaged] in
## scripts/testsets.conf (needs a GL stack).
extends SceneTree

const WIDTH := 1280
const HEIGHT := 720
const FOV := 70.0
const PREFIX := "T103-SYN-DEXY5-"

var _out_dir := ""
var _pass := 0
var _fail := 0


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
	if DisplayServer.get_name() == "headless":
		print("T103LookFrames: headless display draws nothing; run under Xvfb + lavapipe (see header)")
		quit(0)
		return
	_out_dir = OS.get_environment("SYN_LOOK_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/look_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	print("-- dungeon portal (capped torus ring + shimmer disc, real globe_world._build_portal_visuals)")
	await _stage_portal()
	print("-- cylinder props (capped CylinderMesh builders, real entity builders)")
	await _stage_cylinders()
	print("-- placeholders + escort post (capped fallback primitives)")
	await _stage_placeholders()
	print("T103LookFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## ---------------------------------------------------------------------------
## Helpers


func _mesh_tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var t := 0
	for i in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(i)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and idx.size() > 0:
			t += int(idx.size()) / 3
		else:
			var vt = arr[Mesh.ARRAY_VERTEX]
			if vt != null:
				t += int(vt.size()) / 3
	return t


func _mesh_instances(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_mesh_instances(c))
	return out


func _subtree_tris(node: Node) -> int:
	var t := 0
	for mi in _mesh_instances(node):
		var m := mi as MeshInstance3D
		if m.mesh != null:
			t += _mesh_tris(m.mesh)
	return t


func _shoot(file: String) -> Image:
	for _i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = img.save_png(path)
	_assert(err == OK and not img.is_empty(), "saved %s (%dx%d)" % [path.get_file(), img.get_width(), img.get_height()])
	return img


## Crop a rect of half extents (half_w, half_h) px around `center` (clamped to
## the image) and blow it up `scale`x nearest-neighbour.
func _crop_scaled(img: Image, center: Vector2, half_w: int, half_h: int, scale: int, file: String, label: String) -> void:
	var w := int(img.get_width())
	var h := int(img.get_height())
	var cx := clampi(int(round(center.x)), 0, w - 1)
	var cy := clampi(int(round(center.y)), 0, h - 1)
	var x0 := clampi(cx - half_w, 0, w - 1)
	var y0 := clampi(cy - half_h, 0, h - 1)
	var x1 := clampi(cx + half_w, 0, w)
	var y1 := clampi(cy + half_h, 0, h)
	var region: Image = img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
	_assert(region != null and not region.is_empty(), "%s crop of %s" % [label, file])
	if region == null or region.is_empty():
		return
	region.resize(region.get_width() * scale, region.get_height() * scale, Image.INTERPOLATE_NEAREST)
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = region.save_png(path)
	_assert(err == OK, "saved %s (%dx%d, %dx nearest)" % [path.get_file(), region.get_width(), region.get_height(), scale])


## A stage: "day" (sky blue, warm sun) or "dusk" (dark sky, low warm sun, so
## the emissive portal ring reads). Sun + fill carry cull mask 0xFFFFF so
## body-layer meshes are lit; a grass ground plane and a 70-degree camera.
func _stage(kind: String, with_ground: bool = true) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var sun := DirectionalLight3D.new()
	sun.light_cull_mask = 0xFFFFF
	var fill := DirectionalLight3D.new()
	fill.light_cull_mask = 0xFFFFF
	fill.shadow_enabled = false
	if kind == "dusk":
		env.background_color = Color(0.07, 0.09, 0.15)
		env.ambient_light_color = Color(0.30, 0.36, 0.52)
		env.ambient_light_energy = 0.35
		sun.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
		sun.light_color = Color(0.85, 0.72, 0.62)
		sun.light_energy = 0.55
		sun.shadow_enabled = true
		fill.rotation_degrees = Vector3(-15.0, 40.0, 0.0)
		fill.light_energy = 0.20
	else:
		env.background_color = Color(0.42, 0.56, 0.72)
		env.ambient_light_color = Color(0.60, 0.66, 0.76)
		env.ambient_light_energy = 0.55
		sun.rotation_degrees = Vector3(-48.0, 20.0, 0.0)
		sun.light_energy = 1.6
		sun.shadow_enabled = true
		fill.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
		fill.light_energy = 0.45
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	root.add_child(sun)
	root.add_child(fill)
	var ground: MeshInstance3D = null
	if with_ground:
		var gm := PlaneMesh.new()
		gm.size = Vector2(160.0, 160.0)
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.27, 0.36, 0.20) if kind != "dusk" else Color(0.13, 0.17, 0.12)
		gmat.roughness = 1.0
		gm.material = gmat
		ground = MeshInstance3D.new()
		ground.name = "Ground"
		ground.mesh = gm
		root.add_child(ground)
	var cam := Camera3D.new()
	cam.name = "T103LookFrameCamera"
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)
	return {"env": we, "sun": sun, "fill": fill, "ground": ground, "cam": cam}


func _free_nodes(nodes: Array) -> void:
	for n in nodes:
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	for _i in 3:
		await process_frame


## ---------------------------------------------------------------------------
## 1. Dungeon portal: real builder, torus ring + shimmer disc capped


func _stage_portal() -> void:
	var gw_script: GDScript = load("res://scenes/worlds/globe_world.gd")
	_assert(gw_script != null, "scenes/worlds/globe_world.gd loads")
	if gw_script == null:
		return
	var gw = gw_script.new()  # not added to the tree: _ready would boot the whole world
	var stage: Dictionary = _stage("dusk", true)
	var cam: Camera3D = stage["cam"]
	var portal := Node3D.new()
	portal.name = "DungeonPortalProbe"
	root.add_child(portal)
	gw._build_portal_visuals(portal)
	await process_frame
	gw.free()
	var ring: MeshInstance3D = null
	var disc: MeshInstance3D = null
	var band: MeshInstance3D = null
	var arch_tris := 0
	var light: OmniLight3D = null
	for c in portal.get_children():
		if c is OmniLight3D:
			light = c as OmniLight3D
		if not (c is MeshInstance3D) or (c as MeshInstance3D).mesh == null:
			continue
		var mi := c as MeshInstance3D
		if mi.mesh is TorusMesh:
			ring = mi
		elif mi.mesh is CylinderMesh:
			disc = mi
		elif mi.mesh is BoxMesh:
			band = mi
		else:
			arch_tris += _mesh_tris(mi.mesh)
	_assert(ring != null and disc != null and band != null, "portal visuals built by globe_world._build_portal_visuals (ring, disc, rune band)")
	if ring == null or disc == null:
		await _free_nodes([stage["env"], stage["sun"], stage["fill"], stage["ground"], cam, portal])
		return
	var torus := ring.mesh as TorusMesh
	var rtris: int = _mesh_tris(torus)
	_assert(torus.rings >= 16 and torus.rings <= 32 and torus.ring_segments >= 8 and torus.ring_segments <= 16,
		"ring torus segments capped: %dx%d (the old default was 64x32)" % [torus.rings, torus.ring_segments])
	_assert(rtris > 0 and rtris <= 1000, "ring tris %d (the old 64x32 default was 4,096)" % rtris)
	_assert(absf(torus.inner_radius - 1.1) < 0.001 and absf(torus.outer_radius - 1.5) < 0.001,
		"ring keeps its 3.0 m span (inner 1.1, outer 1.5)")
	_assert(absf(ring.position.y - 1.6) < 0.001 and absf(ring.rotation_degrees.x - 90.0) < 0.5,
		"ring stands upright at y=1.6")
	var rmat := ring.material_override as StandardMaterial3D
	_assert(rmat != null and rmat.emission_enabled, "ring carries the teal emissive material")
	var cyl := disc.mesh as CylinderMesh
	var dtris: int = _mesh_tris(cyl)
	_assert(cyl.radial_segments <= 24 and cyl.rings <= 2,
		"shimmer disc cylinder capped: %dx%d (the old default was 64x4)" % [cyl.radial_segments, cyl.rings])
	_assert(dtris > 0 and dtris <= 300, "shimmer disc tris %d (the old 64x4 default was 768)" % dtris)
	_assert(absf(cyl.top_radius - 1.08) < 0.001 and absf(cyl.bottom_radius - 1.08) < 0.001 and absf(cyl.height - 0.04) < 0.001,
		"shimmer disc keeps r=1.08, h=0.04")
	var smat := disc.material_override as StandardMaterial3D
	_assert(smat != null and smat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and smat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED,
		"shimmer disc keeps the alpha, unshaded material")
	_assert(disc.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "shimmer disc casts no shadow")
	_assert(band != null and _mesh_tris(band.mesh) == 12, "rune band BoxMesh present (12 tris)")
	_assert(arch_tris == 60, "stone arch folds to one 5-box mesh (%d tris)" % arch_tris)
	_assert(light != null, "portal lamp present")
	print("    portal: ring %dx%d = %d tris, disc %dx%d = %d tris, arch %d tris, band 12 tris (old defaults: 4,096 + 768 + boxes)" % [
		torus.rings, torus.ring_segments, rtris, cyl.radial_segments, cyl.rings, dtris, arch_tris])
	cam.global_position = Vector3(2.6, 1.85, 5.4)
	cam.look_at(Vector3(0.0, 1.5, 0.0), Vector3.UP)
	for _i in 3:
		await process_frame
	var img: Image = await _shoot("portal.png")
	if img != null:
		var edge: Vector3 = Vector3(1.47, 1.6, 0.12)
		var ep: Vector2 = cam.unproject_position(edge)
		print("    ring right tube edge at %s -> crop half (86, 60) px, 4x" % str(ep))
		_crop_scaled(img, ep, 86, 60, 4, "portal-crop.png", "portal")
	await _free_nodes([stage["env"], stage["sun"], stage["fill"], stage["ground"], cam, portal])


## ---------------------------------------------------------------------------
## 2. Cylinder props: real builders from the five entity scripts


func _stage_cylinders() -> void:
	var vp: GDScript = load("res://entities/village_props.gd")
	var sv: GDScript = load("res://entities/starter_village.gd")
	var pm: GDScript = load("res://entities/pans_monolith.gd")
	var fv: GDScript = load("res://entities/ferry_vessel.gd")
	var cm: GDScript = load("res://entities/capitol_monolith.gd")
	_assert(vp != null and sv != null and pm != null and fv != null and cm != null,
		"the five entity prop scripts load (village_props, starter_village, pans_monolith, ferry_vessel, capitol_monolith)")
	if vp == null or sv == null or pm == null or fv == null or cm == null:
		return
	var stage: Dictionary = _stage("day", true)
	var cam: Camera3D = stage["cam"]
	var props := Node3D.new()
	props.name = "CylinderPropsProbe"
	root.add_child(props)
	var sand := StandardMaterial3D.new()
	sand.albedo_color = Color(0.74, 0.64, 0.46)
	sand.roughness = 0.9
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.30, 0.18)
	wood.roughness = 0.9
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.60, 0.58, 0.54)
	stone.roughness = 0.95
	var defs := [
		{"label": "VillageProps._glow_column", "pos": Vector3(-4.9, 0.0, 0.0)},
		{"label": "StarterVillage._barrel", "pos": Vector3(-3.3, 0.4, 0.0)},
		{"label": "StarterVillage._sack", "pos": Vector3(-2.5, 0.0, 0.0)},
		{"label": "StarterVillage._bollard", "pos": Vector3(-1.8, 0.25, 0.0)},
		{"label": "StarterVillage._pot", "pos": Vector3(-1.1, 0.275, 0.0)},
		{"label": "StarterVillage._pole_at", "pos": Vector3(-0.35, 0.95, 0.0)},
		{"label": "StarterVillage._log", "pos": Vector3(0.6, 0.2, 0.0)},
		{"label": "PansMonolith._cyl/_pole", "pos": Vector3(1.8, 0.0, 0.0)},
		{"label": "FerryVessel._cyl", "pos": Vector3(2.7, 0.25, 0.0)},
		{"label": "CapitolMonolith._cyl/_pole", "pos": Vector3(3.5, 0.0, 0.0)},
	]
	var holders: Array = []
	for d in defs:
		var h := Node3D.new()
		h.name = "Prop_" + str(d["label"]).replace(".", "_")
		h.position = d["pos"]
		props.add_child(h)
		holders.append(h)
	vp._glow_column(holders[0], Color(0.30, 0.90, 0.84))
	sv._barrel(holders[1], Vector3.ZERO, 0.34, 0.8)
	sv._sack(holders[2], Vector3.ZERO, 1.0)
	sv._bollard(holders[3], Vector3.ZERO)
	sv._pot(holders[4], Vector3.ZERO, 0.3, 0.55)
	sv._pole_at(holders[5], Vector3.ZERO)
	holders[6].rotation.y = PI * 0.5
	sv._log(holders[6], Vector3.ZERO, 0.2, 1.2)
	pm._cyl(holders[7], Vector3(0.0, 0.3, 0.0), 0.32, 0.6, sand)
	pm._pole(holders[7], Vector3(0.85, 1.0, 0.0), 2.0)
	fv._cyl(holders[8], Vector3.ZERO, 0.24, 0.5, wood)
	cm._cyl(holders[9], Vector3(0.0, 0.3, 0.0), 0.3, 0.6, stone)
	cm._pole(holders[9], Vector3(0.8, 2.1, 0.0))
	await process_frame

	var cyl_total := 0
	var cyl_tris := 0
	var max_radial := 0
	var max_rings := 0
	var bad: Array = []
	var lines: Array = []
	for i in range(holders.size()):
		var h: Node3D = holders[i]
		var n_here := 0
		var t_here := 0
		for mi in _mesh_instances(h):
			var m := mi as MeshInstance3D
			if not (m.mesh is CylinderMesh):
				continue
			var c := m.mesh as CylinderMesh
			var t: int = _mesh_tris(c)
			n_here += 1
			t_here += t
			cyl_total += 1
			cyl_tris += t
			max_radial = maxi(max_radial, c.radial_segments)
			max_rings = maxi(max_rings, c.rings)
			if c.radial_segments > 24 or c.rings > 2 or t > 200:
				bad.append("%s %dx%d=%d" % [str(defs[i]["label"]), c.radial_segments, c.rings, t])
		_assert(n_here > 0, "%s builds at least one CylinderMesh (%d here, %d tris)" % [str(defs[i]["label"]), n_here, t_here])
		lines.append("%s: %d cyl, %d tris" % [str(defs[i]["label"]), n_here, t_here])
	_assert(cyl_total >= 12, "line-up holds %d CylinderMesh instances across %d builders" % [cyl_total, holders.size()])
	_assert(bad.is_empty(), "every CylinderMesh is capped (radial <= 24, rings <= 2, tris <= 200); max seen %dx%d; bad=%s" % [max_radial, max_rings, str(bad)])
	var old_tris: int = cyl_total * 768
	_assert(cyl_tris <= old_tris / 4, "cylinder tris %d vs old 64x4 default bill %d (-%.0f%%)" % [cyl_tris, old_tris, 100.0 * float(old_tris - cyl_tris) / float(old_tris)])
	for l in lines:
		print("    " + str(l))
	print("    cylinders: %d instances, %d tris total (old default bill %d), max %dx%d" % [cyl_total, cyl_tris, old_tris, max_radial, max_rings])

	cam.global_position = Vector3(0.15, 1.55, 6.8)
	cam.look_at(Vector3(0.15, 1.15, 0.0), Vector3.UP)
	for _i in 3:
		await process_frame
	var img: Image = await _shoot("cylinders.png")
	if img != null:
		var focus: Vector3 = Vector3(2.68, 0.36, 0.2)
		var fp: Vector2 = cam.unproject_position(focus)
		print("    small drums focus at %s -> crop half (170, 80) px, 4x" % str(fp))
		_crop_scaled(img, fp, 170, 80, 4, "cylinders-crop.png", "cylinders")
	await _free_nodes([stage["env"], stage["sun"], stage["fill"], stage["ground"], cam, props])


## ---------------------------------------------------------------------------
## 3. Placeholders + escort post: real builders and the source-parsed ball


## The player fallback ball lives inline in globe_world's player builder. Read
## its `radial_segments` / `rings` back from the source file so the probe
## checks the shipped code, not a copy that could drift.
func _parse_player_ball_segments() -> Vector2i:
	var src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	if src.is_empty():
		return Vector2i.ZERO
	var re := RegEx.new()
	re.compile("SphereMesh\\.new\\(\\)\\s*\\n\\s*mesh\\.radius = 0\\.6\\s*\\n\\s*mesh\\.height = 1\\.2[\\s\\S]{0,420}?radial_segments = (\\d+)[\\s\\S]{0,80}?rings = (\\d+)")
	var m := re.search(src)
	if m == null:
		return Vector2i.ZERO
	return Vector2i(int(m.get_string(1)), int(m.get_string(2)))


func _stage_placeholders() -> void:
	var gw_script: GDScript = load("res://scenes/worlds/globe_world.gd")
	var abs_script: GDScript = load("res://core/services/agent_body_service.gd")
	var ep_script: GDScript = load("res://entities/escort_post.gd")
	_assert(gw_script != null and abs_script != null and ep_script != null,
		"globe_world, agent_body_service and escort_post scripts load")
	if gw_script == null or abs_script == null or ep_script == null:
		return
	var stage: Dictionary = _stage("day", true)
	var cam: Camera3D = stage["cam"]
	var nodes: Array = [stage["env"], stage["sun"], stage["fill"], stage["ground"], cam]
	var gw = gw_script.new()  # not added to the tree

	# 1) Player fallback ball: segments parsed from globe_world.gd; same mesh +
	# material values as the player BodyPlaceholder block.
	var pseg: Vector2i = _parse_player_ball_segments()
	_assert(pseg.x >= 8 and pseg.x <= 12 and pseg.y >= 4 and pseg.y <= 6,
		"globe_world.gd player BodyPlaceholder sphere is capped in source: radial_segments=%d, rings=%d (old default 64x32)" % [pseg.x, pseg.y])
	var player_h := Node3D.new()
	player_h.name = "PlayerPlaceholderProbe"
	player_h.position = Vector3(-2.6, 0.0, 0.0)
	root.add_child(player_h)
	nodes.append(player_h)
	var pball := MeshInstance3D.new()
	pball.name = "BodyPlaceholder"
	var pmesh := SphereMesh.new()
	pmesh.radius = 0.6
	pmesh.height = 1.2
	if pseg.x > 0:
		pmesh.radial_segments = pseg.x
	if pseg.y > 0:
		pmesh.rings = pseg.y
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.9, 0.75, 0.3)
	pmesh.material = pmat
	pball.mesh = pmesh
	pball.position = Vector3(0.0, 0.6, 0.0)
	player_h.add_child(pball)
	var ptris: int = _mesh_tris(pmesh)
	_assert(ptris > 0 and ptris <= 200, "player fallback ball tris %d (the old 64x32 default was 4,224)" % ptris)

	# 2) Guard placeholder capsule: the real _build_guard_visuals builder.
	var guard := Node3D.new()
	guard.name = "GuardPlaceholderProbe"
	guard.position = Vector3(-1.3, 0.0, 0.0)
	root.add_child(guard)
	nodes.append(guard)
	gw._build_guard_visuals(guard)
	var gmi: MeshInstance3D = null
	var gcol := false
	for c in guard.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).name == "BodyPlaceholder":
			gmi = c as MeshInstance3D
		if c is CollisionShape3D:
			gcol = true
	_assert(gmi != null and gmi.mesh is CapsuleMesh, "guard builder adds a MeshInstance3D named BodyPlaceholder (CapsuleMesh)")
	_assert(gcol, "guard builder still adds its CapsuleShape3D collider")
	var gtris := 0
	if gmi != null and gmi.mesh is CapsuleMesh:
		var gcap := gmi.mesh as CapsuleMesh
		gtris = _mesh_tris(gcap)
		_assert(gcap.radial_segments <= 12 and gcap.rings <= 6,
			"guard capsule capped: %dx%d (the old default was 64x8)" % [gcap.radial_segments, gcap.rings])
		_assert(gtris > 0 and gtris <= 600, "guard capsule tris %d (the old 64x8 default was 3,456)" % gtris)
		_assert(absf(gcap.radius - 0.45) < 0.001 and absf(gcap.height - 1.8) < 0.001 and absf(gmi.position.y - 0.9) < 0.001,
			"guard capsule keeps r=0.45, h=1.8, centre y=0.9")

	# 3) Escort post: the real entity script builds its visuals in _ready.
	var ep = ep_script.new()
	ep.name = "EscortPostProbe"
	ep.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(ep)
	nodes.append(ep)
	await process_frame
	var e_torso: MeshInstance3D = ep.get_node_or_null("Torso") as MeshInstance3D
	var e_head: MeshInstance3D = ep.get_node_or_null("Head") as MeshInstance3D
	var e_satchel: MeshInstance3D = ep.get_node_or_null("Satchel") as MeshInstance3D
	var e_token: MeshInstance3D = ep.get_node_or_null("WayToken") as MeshInstance3D
	var e_light: OmniLight3D = ep.get_node_or_null("TokenLight") as OmniLight3D
	_assert(e_torso != null and e_torso.mesh is CapsuleMesh and e_head != null and e_head.mesh is SphereMesh and e_satchel != null and e_satchel.mesh is BoxMesh and e_token != null and e_token.mesh is TorusMesh and e_light != null,
		"escort post builds Torso (capsule), Head (sphere), Satchel (box), WayToken (torus) and TokenLight")
	var e_tris := 0
	if e_torso != null and e_torso.mesh is CapsuleMesh:
		var tcap := e_torso.mesh as CapsuleMesh
		e_tris += _mesh_tris(tcap)
		_assert(tcap.radial_segments <= 12 and tcap.rings <= 6,
			"escort Torso capsule capped: %dx%d (the old default was 64x8)" % [tcap.radial_segments, tcap.rings])
		_assert(absf(tcap.radius - 0.32) < 0.001 and absf(tcap.height - 1.15) < 0.001, "escort Torso capsule keeps r=0.32, h=1.15")
	if e_head != null and e_head.mesh is SphereMesh:
		var hsp := e_head.mesh as SphereMesh
		e_tris += _mesh_tris(hsp)
		_assert(hsp.radial_segments >= 14 and hsp.radial_segments <= 16 and hsp.rings >= 7 and hsp.rings <= 8,
			"escort Head sphere raised to 14x7..16x8 (T107-SYN-HQCQ5; T103 was 12x6, the old default 64x32): %dx%d" % [hsp.radial_segments, hsp.rings])
		_assert(absf(hsp.radius - 0.22) < 0.001 and absf(hsp.height - 0.44) < 0.001, "escort Head sphere keeps r=0.22, h=0.44")
	if e_token != null and e_token.mesh is TorusMesh:
		var ttor := e_token.mesh as TorusMesh
		var ttris: int = _mesh_tris(ttor)
		e_tris += ttris
		_assert(ttor.rings >= 16 and ttor.rings <= 32 and ttris > 0 and ttris <= 1000,
			"escort WayToken torus capped: %dx%d = %d tris (the old 64x32 default was 4,096)" % [ttor.rings, ttor.ring_segments, ttris])
		_assert(absf(ttor.inner_radius - 0.20) < 0.001 and absf(ttor.outer_radius - 0.32) < 0.001, "escort WayToken keeps r 0.20-0.32")
	_assert(e_tris > 0 and e_tris <= 1200, "escort post mesh bill %d tris (was 4,224 + 3,456 + 4,096 = 11,776 before T103)" % e_tris)

	# 4) Agent placeholder sphere: the real AgentBodyService._mesh builder.
	var abs_svc = abs_script.new()
	var ami: MeshInstance3D = abs_svc._mesh("probe_agent")
	abs_svc.free()
	_assert(ami != null and ami.name == "BodyPlaceholder" and ami.mesh is SphereMesh, "agent service _mesh(handle) returns a BodyPlaceholder SphereMesh")
	var atris := 0
	if ami != null and ami.mesh is SphereMesh:
		var asp := ami.mesh as SphereMesh
		atris = _mesh_tris(asp)
		_assert(asp.radial_segments <= 12 and asp.rings <= 6,
			"agent placeholder sphere capped: %dx%d (the old default was 64x32)" % [asp.radial_segments, asp.rings])
		_assert(atris > 0 and atris <= 200, "agent placeholder tris %d (the old 64x32 default was 4,224)" % atris)
		_assert(absf(asp.radius - 0.6) < 0.001 and absf(asp.height - 1.2) < 0.001, "agent placeholder keeps r=0.6, h=1.2")
	var agent_h := Node3D.new()
	agent_h.name = "AgentPlaceholderProbe"
	agent_h.position = Vector3(1.3, 0.0, 0.0)
	root.add_child(agent_h)
	nodes.append(agent_h)
	ami.position = Vector3(0.0, 0.6, 0.0)
	agent_h.add_child(ami)

	gw.free()
	print("    placeholders: player ball %d tris, guard capsule %d tris, escort post %d tris (torso+head+token), agent ball %d tris" % [ptris, gtris, e_tris, atris])

	cam.global_position = Vector3(-0.55, 1.35, 4.0)
	cam.look_at(Vector3(-0.55, 0.98, 0.0), Vector3.UP)
	for _i in 3:
		await process_frame
	var img: Image = await _shoot("placeholders.png")
	if img != null:
		var focus: Vector3 = Vector3(-0.65, 0.95, 0.1)
		var fp: Vector2 = cam.unproject_position(focus)
		print("    guard + escort post focus at %s -> crop half (205, 158) px, 3x" % str(fp))
		_crop_scaled(img, fp, 205, 158, 3, "placeholders-crop.png", "placeholders")
	await _free_nodes(nodes)
