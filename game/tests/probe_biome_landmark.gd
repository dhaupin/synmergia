## probe_biome_landmark -- round 15 gate for the procedural biome landmarks
## (entities/biome_landmark.gd + the globe's biome_landmark content family),
## extended in round 19 to the seven placed named world landmarks.
##
##   B1  each of the declared kinds builds under a parent: Node3D with its
##       BiomeLandmark_ root name, >= 8 dress pieces (fold WEIGHT), the dress
##       folded per material (only MergedDressN outputs carry names; the
##       leaves below the fold threshold stay auto-named), every mesh node
##       reads a palette material, >= 2 distinct albedo colours;
##   B2  size: AABB height in 6..14 m, base y within 0.5 m of the seat;
##   B3  seat: the node sits at dir * (planet_radius + lift + ground_h) and
##       its +Y is the radial (tilt < 1 deg), including an exact-pole dir;
##   B4  determinism: building twice gives the same part count and AABB;
##   B5  the primitives stay inside the structure (no zero-size part);
##   W1  unknown kinds return null and add no child; kind_for_landmark
##       refuses foreign ids and unknown slugs;
##   W2  the separable placement door builds ONLY known main-world rows
##       (biome and named landmarks, dictionary and LandmarkData rows),
##       skipping other worlds, dropped bands and unknown slugs;
##   W3  the globe declares biome_landmark in its content manifest.
## Run: godot --headless --path . --script res://tests/probe_biome_landmark.gd
extends SceneTree

const BL_PATH := "res://entities/biome_landmark.gd"
const GLOBE_SCRIPT := "res://scenes/worlds/globe_world.gd"
const LANDMARK_SCHEMA := "res://core/schemas/landmark_data.gd"
const PLANET_R := 20000.0
const LIFT := 0.52
const GH := 3.25

const DIRS := {
	"badlands_arch": Vector3(1, 0, 0),
	"jungle_shrine": Vector3(0.3, 0.6, -0.74),
	"taiga_stela": Vector3(-0.6, 0.35, 0.72),
	"savanna_totem": Vector3(-0.55, 0.15, 0.82),
	"tundra_cairn": Vector3(0, 1, 0),
	"swamp_causeway": Vector3(0.927186, 0.363125, -0.092008),
	"haven_shore": Vector3(1, 0, 0),
	"gloamwood_meadow": Vector3(0.9471, 0.1312, 0.2931),
	"gull_island": Vector3(0.866, 0, 0.5),
	"high_tarn": Vector3(0.2811, 0.2610, 0.9235),
	"sundered_strait": Vector3(-0.2545, 0.7634, 0.5937),
	"novo_concord": Vector3(0.9988, 0.0488, 0),
	"nexus_central": Vector3(0.9988, 0.04898, 0),
	"home_ring": Vector3(0.86981, 0.364583, 0.33243),
	"deep_root": Vector3(0, 1, 0),
}

var _pass: int = 0
var _fail: int = 0


func _check(label: String, cond: bool) -> bool:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var BL: GDScript = load(BL_PATH)
	if not _check("builder script loads", BL != null):
		_finish()
		return
	var host := Node3D.new()
	host.name = "BiomeLandmarkHost"
	root.add_child(host)
	await process_frame

	for kind in BL.KINDS:
		await _leg_kind(BL, host, str(kind))
	for kind in BL.NAMED_KINDS:
		await _leg_kind(BL, host, str(kind))
	await _leg_refusals(BL, host)
	await _leg_placement(BL, host)
	_leg_manifest()
	host.queue_free()
	await process_frame
	_finish()


func _leg_kind(BL: GDScript, host: Node3D, kind: String) -> void:
	var dir: Vector3 = (DIRS[kind] as Vector3).normalized()
	var seat: Vector3 = dir * (PLANET_R + LIFT + GH)
	var node: Node3D = BL.build(host, kind, PLANET_R, LIFT, dir, GH, 5)
	await process_frame
	await process_frame
	if not _check("B1 %s builds a Node3D" % kind, node != null and node is Node3D):
		return
	_check("B1 %s is parented under the host" % kind, node.get_parent() == host)
	var meshes: Array = []
	_collect_meshes(node, meshes)
	_check("B1 %s root keeps its BiomeLandmark_ name (got %s)" % [kind, str(node.name)],
		str(node.name) == "BiomeLandmark_" + kind)
	var weight: int = 0
	var fold_outputs: int = 0
	var odd_named: int = 0
	var palette: Array = BL.palette(kind)
	var off_palette: int = 0
	var colours: Dictionary = {}
	for m in meshes:
		var mi: MeshInstance3D = m
		var nm: String = str(mi.name)
		if mi.has_meta("merged_from"):
			fold_outputs += 1
			weight += int(mi.get_meta("merged_from"))
			if not nm.begins_with("MergedDress"):
				odd_named += 1
		else:
			weight += 1
			if not nm.begins_with("@"):
				odd_named += 1
		var mat: Material = mi.material_override
		if mat == null or not palette.has(mat):
			off_palette += 1
		elif mat is StandardMaterial3D:
			var col: Color = (mat as StandardMaterial3D).albedo_color
			colours[col.to_html()] = true
	_check("B1 %s has >= 8 dress pieces (weight %d across %d mesh nodes)" % [kind, weight, meshes.size()], weight >= 8)
	_check("B1 %s dress folds per material (%d fold outputs, %d loose leaves, weight %d)" % [kind, fold_outputs, meshes.size() - fold_outputs, weight],
		fold_outputs >= 1 and weight > fold_outputs)
	_check("B1 %s only fold outputs carry names; loose leaves stay auto-named (%d odd)" % [kind, odd_named], odd_named == 0)
	_check("B1 %s every mesh part reads a kind palette material (%d off)" % [kind, off_palette], off_palette == 0)
	_check("B1 %s palette has >= 2 distinct albedo colours (got %d)" % [kind, colours.size()], colours.size() >= 2)
	if kind == "badlands_arch":
		# ROUND 32: arch stone reads as stone: one procedural sandstone shader
		# covers the columns/spans, and chipped base + capital pieces exist.
		var stone_n: int = 0
		var chip_n: int = 0
		for m in meshes:
			var smi: MeshInstance3D = m
			if smi.material_override == BL._BAD_STONE:
				stone_n += 1
			if int(smi.get_meta("merged_from", 0)) > 0:
				chip_n += 1
		var sh: Shader = load("res://data/shaders/badlands_stone.gdshader") as Shader
		var ssrc: String = FileAccess.get_file_as_string("res://data/shaders/badlands_stone.gdshader")
		var bsrc: String = FileAccess.get_file_as_string("res://entities/biome_landmark.gd")
		_check("B1 badlands stone uses one procedural sand shader (stone nodes %d, shader %s, continuous strata/grain/base, bump relief, no colour-band materials)" % [stone_n, str(sh != null)],
			stone_n >= 1 and sh != null and ssrc.contains("v_pos") and ssrc.contains("_s_fbm") and ssrc.contains("base_w")
			and ssrc.contains("u_relief") and ssrc.contains("bump_n")
			and BL.palette(kind).has(BL._BAD_STONE) and chip_n >= 1)
		_check("B1 badlands rock lofts carry rugged strata, cap ledges and vertical fractures",
			bsrc.contains("layer_scale") and bsrc.contains("cap") and bsrc.contains("crack_a0") and bsrc.contains("fracture"))
		var chips: int = 0
		for c in node.get_children():
			if c is MeshInstance3D and str(c.name).begins_with("MergedDress"):
				chips += 1
		_check("B1 badlands arch has chipped base/capital geometry folded into the stone draw (%d stone folds)" % chips, chips >= 1)

	var box: AABB = _mesh_aabb(node)
	_check("B2 %s radial height in 6..14 m (got %.2f m)" % [kind, box.size.y], box.size.y >= 6.0 and box.size.y <= 14.0)
	# ROUND 31: bases now root INTO the ground (skirt / pilings below the
	# seat plane), so the local base may sit up to 2 m below the seat while
	# the structure top still rises from it.
	_check("B2 %s base stands at or rooted below the seat (local base y %.2f)" % [kind, box.position.y],
		box.position.y <= 0.5 and box.position.y >= -2.0)
	_check("B3 %s node sits at dir * (R + lift + ground_h) (err %.3f m)" % [kind, node.global_position.distance_to(seat)],
		node.global_position.distance_to(seat) < 0.05)
	var tilt: float = rad_to_deg(node.global_transform.basis.y.normalized().angle_to(dir))
	_check("B3 %s +Y is the radial (tilt %.3f deg)" % [kind, tilt], tilt < 1.0)
	_check("B3 %s basis is right-handed (det %.3f)" % [kind, node.global_transform.basis.determinant()],
		absf(node.global_transform.basis.determinant() - 1.0) < 0.01)

	# B5: every primitive has real extents and finite material data.
	var bad_mesh: int = 0
	for m in meshes:
		var mi2: MeshInstance3D = m
		if mi2.mesh == null:
			bad_mesh += 1
			continue
		var mb: AABB = mi2.mesh.get_aabb()
		if mb.size.x <= 0.0 or mb.size.y <= 0.0 or mb.size.z <= 0.0:
			bad_mesh += 1
	_check("B5 %s every part carries a non-degenerate mesh (%d bad)" % [kind, bad_mesh], bad_mesh == 0)

	# B4: determinism -- build again, same part count and AABB.
	var other := Node3D.new()
	other.name = "TwinHost"
	host.add_child(other)
	var twin: Node3D = BL.build(other, kind, PLANET_R, LIFT, dir, GH, 5)
	await process_frame
	await process_frame
	if twin == null:
		_check("B4 %s twin builds" % kind, false)
		other.queue_free()
		return
	var meshes2: Array = []
	_collect_meshes(twin, meshes2)
	var box2: AABB = _mesh_aabb(twin)
	_check("B4 %s rebuild is deterministic (parts %d/%d, dAABB pos %.4f size %.4f)" % [kind, meshes.size(), meshes2.size(), box.position.distance_to(box2.position), box.size.distance_to(box2.size)],
		meshes.size() == meshes2.size()
		and box.position.distance_to(box2.position) < 0.001
		and box.size.distance_to(box2.size) < 0.001)
	other.queue_free()
	await process_frame


func _leg_refusals(BL: GDScript, host: Node3D) -> void:
	var before: int = host.get_child_count()
	var bad: Node3D = BL.build(host, "lava_falls", PLANET_R, LIFT, Vector3(1, 0, 0), GH, 1)
	_check("W1 unknown kind returns null", bad == null)
	_check("W1 unknown kind adds no child", host.get_child_count() == before)
	var zero: Node3D = BL.build(host, "badlands_arch", PLANET_R, LIFT, Vector3.ZERO, GH, 1)
	_check("W1 zero dir returns null", zero == null)
	_check("W1 kind_for_landmark maps a known id", BL.kind_for_landmark("landmark_biome_badlands_arch") == "badlands_arch")
	_check("W1 kind_for_landmark refuses an unknown slug", BL.kind_for_landmark("landmark_biome_lava_falls") == "")
	_check("W1 kind_for_landmark maps a named landmark", BL.kind_for_landmark("landmark_haven_shore") == "haven_shore")
	_check("W1 kind_for_landmark maps the Home Ring band to home_ring", BL.kind_for_landmark("landmark_home_ring") == "home_ring")
	_check("W1 kind_for_landmark maps a Home Ring anchor key to home_ring", BL.kind_for_landmark("landmark_home_ring__home_ring_saddle") == "home_ring")
	_check("W1 kind_for_landmark maps the Deep Root world-level entry to deep_root", BL.kind_for_landmark("landmark_deep_root") == "deep_root")
	_check("W1 kind_for_landmark refuses a foreign id", BL.kind_for_landmark("landmark_does_not_exist") == "")
	_check("W1 kind_for_landmark maps a composite band key by its base landmark id", BL.kind_for_landmark("landmark_home_ring__nowhere") == "home_ring")


func _leg_placement(BL: GDScript, host: Node3D) -> void:
	var shelf := Node3D.new()
	shelf.name = "ShelfHost"
	host.add_child(shelf)
	var LM: GDScript = load(LANDMARK_SCHEMA)
	var res_row = LM.new()
	res_row.id = "landmark_biome_taiga_stela"
	res_row.world_id = "main"
	res_row.dir = Vector3(-0.6, 0.35, 0.72).normalized()
	var rows: Array = [
		{"id": "landmark_biome_badlands_arch", "world_id": "main", "dir": Vector3(1, 0, 0)},
		{"id": "landmark_biome_tundra_cairn", "world_id": "main", "dir": Vector3(0, 0.6, 0.8)},
		res_row,
		{"id": "landmark_biome_lava_falls", "world_id": "main", "dir": Vector3(0.2, 0.2, 0.95)},
		{"id": "landmark_biome_jungle_shrine", "world_id": "underworld", "dir": Vector3(0.2, 0.3, 0.9)},
		{"id": "landmark_haven_shore", "world_id": "main", "dir": Vector3(1, 0, 0)},
		{"id": "landmark_gull_island", "world_id": "main", "dir": Vector3(0.866, 0, 0.5)},
		{"id": "landmark_home_ring", "world_id": "main", "dir": Vector3.ZERO, "anchor_points": [
			{"id": "home_ring_saddle", "dir": Vector3(0.86981, 0.364583, 0.33243)},
			{"id": "home_ring_pass", "dir": Vector3(0.914436, -0.292083, 0.280169)},
			{"id": "home_ring_high_shoulder", "dir": Vector3(0.868459, -0.341417, 0.359463)},
		]},
		{"id": "landmark_deep_root", "world_id": "underworld", "dir": Vector3.ZERO},
	]
	var flat: float = 2.0
	var ground_h_at: Callable = func(_d: Vector3) -> float: return flat
	var built: Dictionary = BL.place_landmarks(shelf, rows, PLANET_R, LIFT, ground_h_at)
	await process_frame
	await process_frame
	var keys: Array = built.keys()
	keys.sort()
	var expected: Array = ["landmark_biome_badlands_arch", "landmark_biome_taiga_stela", "landmark_biome_tundra_cairn", "landmark_gull_island", "landmark_haven_shore",
		"landmark_home_ring__home_ring_high_shoulder", "landmark_home_ring__home_ring_pass", "landmark_home_ring__home_ring_saddle"]
	expected.sort()
	_check("W2 only the known main-world rows and band anchors build (got %s)" % str(keys), keys == expected)
	_check("W2 the shelf holds exactly eight structures (got %d)" % shelf.get_child_count(), shelf.get_child_count() == 8)
	var seat_ok := true
	for id in expected:
		var n: Node3D = built.get(id)
		if n == null:
			seat_ok = false
			continue
		if str(n.name) != id:
			seat_ok = false
		var radial: Vector3 = n.global_position.normalized()
		if absf(n.global_position.length() - (PLANET_R + LIFT + flat)) > 0.08:
			seat_ok = false
		if rad_to_deg(n.global_transform.basis.y.normalized().angle_to(radial)) > 1.0:
			seat_ok = false
	_check("W2 each built node is named by its landmark id and seated at R + lift + ground_h", seat_ok)
	var none: Dictionary = BL.place_landmarks(shelf, [], PLANET_R, LIFT, ground_h_at)
	_check("W2 an empty atlas builds nothing", none.is_empty() and shelf.get_child_count() == 8)
	shelf.queue_free()
	await process_frame


func _leg_manifest() -> void:
	var src: String = GLOBE_SCRIPT
	var script_text: String = ""
	if FileAccess.file_exists(src):
		script_text = FileAccess.get_file_as_string(src)
	_check("W3 globe_world declares biome_landmark in its content manifest",
		script_text.find("\"biome_landmark\"") >= 0)
	var parsed: GDScript = load(src)
	_check("W3 globe_world parses", parsed != null)
	if parsed != null:
		var manifest: Array = parsed.get_script_constant_map().get("CONTENT_MANIFEST", [])
		_check("W3 CONTENT_MANIFEST includes biome_landmark (has %s)" % str(manifest),
			manifest.has("biome_landmark") and manifest.has("pans_monolith"))


func _collect_meshes(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			out.append(child)
		_collect_meshes(child, out)


## The structure's own frame AABB: node-local +Y is the radial up, so the
## height and the base are read on the axis the model was built on (a world
## AABB would smear the lateral spread into world Y on a tilted radial).
func _mesh_aabb(node: Node3D) -> AABB:
	var meshes: Array = []
	_collect_meshes(node, meshes)
	var out := AABB()
	var first := true
	var inv: Transform3D = node.global_transform.affine_inverse()
	for m in meshes:
		var mi: MeshInstance3D = m
		var rel: Transform3D = inv * mi.global_transform
		var b: AABB = rel * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out


func _finish() -> void:
	print("probe_biome_landmark: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
