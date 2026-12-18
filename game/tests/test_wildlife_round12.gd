## test_wildlife_round12.gd -- the placeholder enemy body is a SPECIES, not one box.
##
## Round 12 wildlife lane. A template whose ModelData cannot mount (empty or
## missing model_id) used to draw one generic silhouette. enemy.gd now picks a
## species profile from the template id (animation_set only as fallback) and
## builds a deterministic, named, bounded procedural body in a per-species
## palette with a subtle idle pose.
##
## Legs:
##   W1  every shipped template id maps to the expected species profile (32)
##   W2  animation_set / empty-id fallback picks the right profile
##   W3  each of the 9 profiles builds its expected named parts, forward +Z,
##       feet on the ground, bounded part count (8..20) and height (<= 2.6 m)
##   W4  sibling names are unique under every parent; parts carry materials
##       with alpha 1 and eyes/cores glow
##   W5  rebuild is deterministic (names, transforms, vertex counts, colours)
##   W6  species palettes differ; id tone differs within a species; palette
##       return is a copy (never mutates PROFILE_PALETTES)
##   W7  idle pose is seed-deterministic and differs between seed ids
##   W8  Enemy._ready placeholder path builds ProceduralBody, hides the old
##       placeholder mesh, reports procedural_profile(), and sways on tick
##   W9  a template with a real mounted .glb model builds NO ProceduralBody
##
## Run: godot --headless --path . --script res://tests/test_wildlife_round12.gd
extends SceneTree

const ENEMY_SCRIPT_PATH := "res://entities/enemy.gd"
const ENEMY_DATA_PATH := "res://core/schemas/enemy_data.gd"

## Every shipped enemy template id -> expected profile (game/data/enemies).
const EXPECTED_PROFILE: Dictionary = {
	"mirage_hound": "hound", "wolf": "hound", "thistle_boar": "hound",
	"depths_thornhide": "hound", "blight_lizard": "hound",
	"gloamwood_stalker": "hound", "tusker_sow": "hound",
	"field_hopper": "strider",
	"coast_pecker": "flyer", "gull_nestmaw": "flyer", "shrike_owl": "flyer",
	"gloam_whisp_moth": "flyer",
	"rust_root_crab": "crustacean", "feral_spore_spider": "crustacean",
	"void_lord": "elemental", "tidebound_ancient": "elemental",
	"trench_sentinel": "elemental",
	"bandit": "humanoid", "salt_wretch": "humanoid",
	"bloomwrought_warden": "humanoid", "mossbound_herald": "humanoid",
	"tidecursed_diver": "humanoid", "drowned_custodian": "humanoid",
	"troll_elite": "colossus", "rootmaw_brute": "colossus",
	"sporebound_matriarch": "colossus",
	"slime": "blob", "gloam_polyp": "blob",
	"training_dummy": "construct", "clockwork_saint": "construct",
	"ledgewarden_construct": "construct", "vault_warden": "construct",
}

## Named parts every profile must carry, plus its forward-most cue part.
const REQUIRED_PARTS: Dictionary = {
	"hound": ["Torso", "Head", "Snout", "EarL", "EarR", "Tail", "LegFL", "LegBR", "EyeL", "EyeR"],
	"strider": ["Hip", "Torso", "Head", "Beak", "Crest", "Tail", "LegL", "LegR", "FootL", "EyeL"],
	"flyer": ["Torso", "Head", "Beak", "WingL", "WingR", "WingTipL", "Tail", "TalonL", "EyeL"],
	"crustacean": ["Carapace", "ShellPlate", "Head", "ClawL", "ClawR", "PincerL", "StalkL", "LegL1", "LegR3", "EyeL"],
	"elemental": ["Base", "Torso", "Core", "Head", "Visor", "SpireA", "SpireB", "ArmL", "ShardL", "EyeL"],
	"humanoid": ["Torso", "Hips", "Belt", "Head", "Hood", "ShoulderL", "ArmL", "ForearmR", "LegL", "FootL", "EyeL"],
	"colossus": ["Torso", "Chest", "Head", "Jaw", "TuskL", "ShoulderL", "ArmR", "FistL", "LegL", "BackSpines", "EyeL"],
	"blob": ["Body", "Membrane", "Core", "PseudopodA", "PseudopodC", "EyeL", "EyeR", "BubbleA"],
	"construct": ["Plinth", "Post", "Torso", "ChestPlate", "RuneBand", "ShoulderL", "Head", "Visor", "Halo", "LegR"],
}

const FORWARD_CUE: Dictionary = {
	"hound": "Snout", "strider": "Beak", "flyer": "Beak", "crustacean": "ClawL",
	"elemental": "Visor", "humanoid": "EyeL", "colossus": "Jaw",
	"blob": "EyeL", "construct": "Visor",
}

var _pass: int = 0
var _fail: int = 0
var _enemy_script: GDScript = null


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS  %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL  %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _make_data(eid: String, anim: String = "") -> Resource:
	var d = load(ENEMY_DATA_PATH).new()
	d.id = eid
	d.display_name = eid.capitalize() if eid != "" else "Unnamed"
	d.animation_set = anim
	d.model_id = ""
	return d


func _collect_parts(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is MeshInstance3D:
			out.append(c)
		_collect_parts(c, out)


func _duplicate_siblings(node: Node, dups: Array) -> void:
	var seen: Dictionary = {}
	for c in node.get_children():
		var nm: String = str(c.name)
		if seen.has(nm):
			dups.append(nm)
		seen[nm] = true
		_duplicate_siblings(c, dups)


func _vertex_count(mi: MeshInstance3D) -> int:
	if mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return 0
	var arr: Array = mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	return verts.size()


func _signature(body: Node3D) -> String:
	var parts: Array = []
	_collect_parts(body, parts)
	var rows: PackedStringArray = PackedStringArray()
	for p in parts:
		var mi: MeshInstance3D = p
		var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
		var col: Color = mat.albedo_color if mat != null else Color.BLACK
		rows.append("%s|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f|%d|%.4f,%.4f,%.4f,%.4f|%s" % [
			str(mi.name), mi.position.x, mi.position.y, mi.position.z,
			mi.rotation.x, mi.rotation.y, mi.rotation.z, _vertex_count(mi),
			col.r, col.g, col.b, col.a, "e" if (mat != null and mat.emission_enabled) else "-",
		])
	return "\n".join(rows)


func _colour_distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func _run() -> void:
	print("=== WILDLIFE ROUND 12: species procedural bodies ===")
	_enemy_script = load(ENEMY_SCRIPT_PATH)
	_check("W0 enemy.gd loads", _enemy_script != null)
	if _enemy_script == null:
		_finish()
		return

	# --- W1: every shipped template id maps to its species profile ---------
	var wrong: Array[String] = []
	for eid in EXPECTED_PROFILE.keys():
		var got: String = _enemy_script.species_profile_for(_make_data(str(eid), ""))
		if got != str(EXPECTED_PROFILE[eid]):
			wrong.append("%s=%s (want %s)" % [eid, got, EXPECTED_PROFILE[eid]])
	_check("W1 all 32 shipped template ids map to their species profile",
		wrong.is_empty() and EXPECTED_PROFILE.size() == 32,
		"wrong: %s" % ", ".join(wrong) if not wrong.is_empty() else "32/32")

	# --- W2: animation_set fallback + unknown id ---------------------------
	_check("W2 empty id falls back to animation_set wolf -> hound",
		_enemy_script.species_profile_for(_make_data("", "wolf")) == "hound")
	_check("W2 unknown id with animation_set void -> elemental",
		_enemy_script.species_profile_for(_make_data("mystery_thing", "void")) == "elemental")
	_check("W2 unknown id with animation_set troll -> colossus",
		_enemy_script.species_profile_for(_make_data("mystery_thing", "troll")) == "colossus")
	_check("W2 unknown id with animation_set slime -> blob",
		_enemy_script.species_profile_for(_make_data("mystery_thing", "slime")) == "blob")
	_check("W2 unknown id with empty animation_set -> construct",
		_enemy_script.species_profile_for(_make_data("mystery_thing", "")) == "construct")
	_check("W2 null template still answers a profile",
		_enemy_script.species_profile_for(null) == "construct")

	# --- W3/W4/W5: build each profile and inspect the parts ----------------
	var profiles: Array = _enemy_script.SPECIES_PROFILES
	_check("W3 nine species profiles are declared", profiles.size() == 9, "count=%d" % profiles.size())
	for profile_v in profiles:
		var profile: String = str(profile_v)
		var palette: Dictionary = _enemy_script.species_palette(profile, "seed_" + profile)
		var body: Node3D = _enemy_script.build_species_body(profile, palette, "seed_" + profile)
		_check("W3 [%s] body is named ProceduralBody with profile meta" % profile,
			body != null and str(body.name) == "ProceduralBody" and str(body.get_meta("profile", "")) == profile)
		var parts_by_name: Dictionary = {}
		var parts: Array = []
		_collect_parts(body, parts)
		for p in parts:
			parts_by_name[str(p.name)] = p
		var missing: Array[String] = []
		for req in REQUIRED_PARTS[profile]:
			if not parts_by_name.has(str(req)):
				missing.append(str(req))
		_check("W3 [%s] carries its species parts" % profile, missing.is_empty(),
			"missing: %s" % ", ".join(missing) if not missing.is_empty() else "%d parts" % parts.size())
		_check("W3 [%s] part count is bounded (8..20)" % profile,
			parts.size() >= 8 and parts.size() <= 20, "count=%d" % parts.size())

		# AABB bounds: feet on the ground, height <= 2.6 m, width/depth sane.
		var min_y: float = 1.0e9
		var max_y: float = -1.0e9
		var max_x: float = 0.0
		var bad_mesh: int = 0
		var bad_mat: int = 0
		var glowing: int = 0
		for p in parts:
			var mi: MeshInstance3D = p
			if _vertex_count(mi) <= 0:
				bad_mesh += 1
			var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
			if mat == null or not is_equal_approx(mat.albedo_color.a, 1.0):
				bad_mat += 1
			elif mat.emission_enabled:
				glowing += 1
			var box: AABB = mi.transform * mi.mesh.get_aabb()
			min_y = minf(min_y, box.position.y)
			max_y = maxf(max_y, box.position.y + box.size.y)
			max_x = maxf(max_x, maxf(absf(box.position.x), absf(box.position.x + box.size.x)))
		_check("W3 [%s] feet on ground (min y %.3f >= -0.06) and height %.2f m <= 2.6" % [profile, min_y, max_y],
			min_y >= -0.06 and max_y <= 2.6 and max_x <= 1.4)
		_check("W4 [%s] every part has geometry and an opaque material" % profile,
			bad_mesh == 0 and bad_mat == 0, "bad_mesh=%d bad_mat=%d" % [bad_mesh, bad_mat])
		_check("W4 [%s] glows (eyes/cores) are emissive" % profile, glowing >= 2, "glowing=%d" % glowing)
		var dups: Array = []
		_duplicate_siblings(body, dups)
		_check("W4 [%s] sibling names are unique under every parent" % profile, dups.is_empty(),
			"dups: %s" % str(dups) if not dups.is_empty() else "")
		var cue: Node3D = parts_by_name.get(FORWARD_CUE[profile]) as Node3D
		_check("W3 [%s] forward cue '%s' sits on +Z" % [profile, FORWARD_CUE[profile]],
			cue != null and cue.position.z > 0.05, "z=%.3f" % (cue.position.z if cue != null else 0.0))

		# W5 determinism: same profile + seed rebuilds identically.
		var body2: Node3D = _enemy_script.build_species_body(profile, _enemy_script.species_palette(profile, "seed_" + profile), "seed_" + profile)
		_check("W5 [%s] rebuild is deterministic (names, transforms, verts, colours)" % profile,
			_signature(body) == _signature(body2))
		body.free()
		body2.free()

	# --- W6: species palettes differ and are copies ------------------------
	var palettes: Dictionary = {}
	for profile_v in profiles:
		palettes[str(profile_v)] = _enemy_script.species_palette(str(profile_v), "")
	var min_pair: float = 99.0
	var min_names: String = ""
	var keys: Array = palettes.keys()
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			var da: Color = palettes[keys[i]]["primary"]
			var db: Color = palettes[keys[j]]["primary"]
			var dist: float = _colour_distance(da, db)
			if dist < min_pair:
				min_pair = dist
				min_names = "%s/%s" % [keys[i], keys[j]]
	_check("W6 every pair of species primary colours differs (min %.3f at %s)" % [min_pair, min_names],
		min_pair > 0.08 and palettes.size() == 9)
	_check("W6 species accent/eye colours differ between hound, elemental and blob",
		_colour_distance(palettes["hound"]["eye"], palettes["elemental"]["eye"]) > 0.15
		and _colour_distance(palettes["elemental"]["eye"], palettes["blob"]["eye"]) > 0.15
		and _colour_distance(palettes["hound"]["accent"], palettes["blob"]["accent"]) > 0.15)
	var hound_a: Dictionary = _enemy_script.species_palette("hound", "mirage_hound")
	var hound_b: Dictionary = _enemy_script.species_palette("hound", "wolf")
	var hound_a2: Dictionary = _enemy_script.species_palette("hound", "mirage_hound")
	_check("W6 id tone differs within a species and is deterministic",
		_colour_distance(hound_a["primary"], hound_b["primary"]) > 0.0001
		and _colour_distance(hound_a["primary"], hound_a2["primary"]) < 0.0000001)
	var before_copy: Color = _enemy_script.PROFILE_PALETTES["hound"]["primary"]
	hound_a["primary"] = Color(1.0, 0.0, 1.0)
	_check("W6 species_palette returns a copy, never mutating PROFILE_PALETTES",
		_enemy_script.PROFILE_PALETTES["hound"]["primary"] == before_copy)

	# --- W7: idle pose is seed-deterministic and varies by seed ------------
	var body_w1: Node3D = _enemy_script.build_species_body("hound", _enemy_script.species_palette("hound", "mirage_hound"), "mirage_hound")
	var body_w2: Node3D = _enemy_script.build_species_body("hound", _enemy_script.species_palette("hound", "mirage_hound"), "mirage_hound")
	var body_w3: Node3D = _enemy_script.build_species_body("hound", _enemy_script.species_palette("hound", "wolf"), "wolf")
	var head1: Node3D = body_w1.get_node("Head")
	var head2: Node3D = body_w1.get_node_or_null("Head")
	var head_same: Node3D = body_w2.get_node("Head")
	var head_other: Node3D = body_w3.get_node("Head")
	_check("W7 idle pose is deterministic for the same seed",
		head2 != null and head1.rotation.is_equal_approx(head_same.rotation))
	_check("W7 idle pose differs for a different template id",
		not head1.rotation.is_equal_approx(head_other.rotation),
		"a=(%.4f,%.4f,%.4f) b=(%.4f,%.4f,%.4f)" % [head1.rotation.x, head1.rotation.y, head1.rotation.z, head_other.rotation.x, head_other.rotation.y, head_other.rotation.z])
	body_w1.free()
	body_w2.free()
	body_w3.free()

	# --- W8: the Enemy placeholder path wires the species body -------------
	var enemy = _enemy_script.new()
	enemy.enemy_data = _make_data("mirage_hound", "wolf")
	var placeholder := MeshInstance3D.new()
	placeholder.name = "Placeholder"
	placeholder.mesh = BoxMesh.new()
	enemy.add_child(placeholder)
	root.add_child(enemy)
	await process_frame
	var proc: Node3D = enemy.get_node_or_null("ProceduralBody") as Node3D
	_check("W8 Enemy placeholder path builds a ProceduralBody", proc != null)
	_check("W8 procedural_profile() reports hound", str(enemy.procedural_profile()) == "hound",
		"got='%s'" % str(enemy.procedural_profile()))
	_check("W8 the old generic placeholder mesh is hidden", placeholder != null and not placeholder.visible)
	_check("W8 no ModelRoot is mounted for a template with no model", enemy.get_node_or_null("ModelRoot") == null)
	var proc_head: Node3D = proc.get_node_or_null("Head") as Node3D if proc != null else null
	var proc_snout: Node3D = proc.get_node_or_null("Snout") as Node3D if proc != null else null
	_check("W8 species parts are present in the live enemy (Head, Snout)", proc_head != null and proc_snout != null)
	var rot_before: Vector3 = proc_head.rotation if proc_head != null else Vector3.ZERO
	enemy._tick_procedural_idle(0.45)
	var rot_after: Vector3 = proc_head.rotation if proc_head != null else Vector3.ZERO
	_check("W8 idle tick sways the procedural head", not rot_before.is_equal_approx(rot_after),
		"before=%s after=%s" % [str(rot_before), str(rot_after)])
	enemy.queue_free()
	await process_frame

	# --- W9: a real mounted .glb model suppresses the procedural body ------
	var ds = root.get_node_or_null("DataService")
	var frames: int = 0
	while frames < 600 and (ds == null or ds.get_all_enemies().is_empty()):
		await process_frame
		frames += 1
	var wolf_data = ds.get_enemy("wolf") if ds != null and ds.has_method("get_enemy") else null
	if wolf_data == null:
		_check("W9 DataService wolf template resolves", false)
	else:
		var wolf_enemy = _enemy_script.new()
		wolf_enemy.enemy_data = wolf_data
		root.add_child(wolf_enemy)
		await process_frame
		await process_frame
		var modeled: bool = wolf_enemy.get_node_or_null("ModelRoot") != null
		_check("W9 a mounted .glb model keeps ModelRoot and builds NO ProceduralBody",
			modeled and wolf_enemy.get_node_or_null("ProceduralBody") == null and str(wolf_enemy.procedural_profile()) == "",
			"modeled=%s proc=%s" % [str(modeled), str(wolf_enemy.procedural_profile())])
		wolf_enemy.queue_free()
		await process_frame

	_finish()


func _finish() -> void:
	print("test_wildlife_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
