## test_enemy_box_size.gd - is a box part on a shipped ENEMY body the size it says?
##
## Round 94. `scripts/model_primitives.py` is now the ONE `box()` every body is
## built from. Before it, five enemy generators kept their own copy of the
## helper, and every copy kept a `/ 2.0` scale: `primitive_cube_add(size=1.0)`
## is ALREADY a 1 m cube, so dividing by two drew every box part at HALF its
## authored size while `sph()`, `cone()` and `cyl()` stayed honest. A body then
## read as shrunken cuboids floating off its own bones -- each box collapsed
## toward its own centre while the skeleton kept the authored spacing.
##
## The same line has been found and fixed three times by three lanes: the hero
## (round 59), the nine NPC bodies (round 93), and every enemy here. That is
## the signature of a SECOND COPY, not of a hard bug, which is why the fix was
## to give the primitive one owner and alias it in the generators.
##
## The law this gate holds, measured on the SHIPPED .glb the game loads:
##   a part authored (0.42, 0.44, 0.42) m measures 0.42 x 0.44 x 0.42 m.
## The numbers below are copied from the generators, one box part per body, and
## the set covers BOTH paths: a generator that always stood alone (wolf, bandit,
## boar) and the roster generator that builds 27 bodies from part tables
## (humanoid, quadruped, troll plans).
##
## WHICH FILE: every body is loaded through its ModelData record's own
## `asset_path` (DataService.get_model), never through a path guessed from the
## id. That is the file the game mounts, and it is the record law in AGENTS.md
## (no actor carries a GLB path).
##
## WHY the authored size and not `authored * record.scale`: the record's
## `scale` is applied by the BODY at mount (`enemy.gd::_body_scale`), not baked
## into the geometry. The one path that bakes it is `scripts/model_import.sh`,
## and it imports the same numbers, so the file stays metric.
##
## WHY the AABB and not a render: a render proves what is DRAWN, and this defect
## is drawn correctly -- it is the geometry that is small. The mesh's own AABB
## is the number the exporter wrote.
##
## Run:
##   godot --headless --path game --script res://tests/test_enemy_box_size.gd
##
## Exit 0 = every measured part is its authored size.
extends SceneTree

## Tolerance: the exporter writes float32 positions, so 2 mm per axis.
const TOLERANCE_M: float = 0.002
## The defect's own signature: a halved part. Used as the negative-control
## label, never as an expectation.
const HALF_RATIO: float = 0.5

## body id -> [part name, authored size in metres, where the number comes from]
const PARTS := {
	"enemy_wolf": ["chest", Vector3(0.42, 0.44, 0.42), "gen_wolf_model.py:79"],
	"enemy_bandit": ["torso", Vector3(0.44, 0.26, 0.50), "gen_bandit_model.py:146"],
	"enemy_thistle_boar": ["body_chest", Vector3(0.52, 0.46, 0.42), "gen_thistle_boar_model.py:113"],
	"enemy_salt_wretch": ["torso", Vector3(0.34, 0.24, 0.34), "gen_enemy_models.py:84 (HUMAN_PARTS)"],
	"enemy_gloamwood_stalker": ["chest_body", Vector3(0.38, 0.42, 0.36), "gen_enemy_models.py:141 (QUAD_PARTS)"],
	"enemy_troll_elite": ["torso", Vector3(0.56, 0.40, 0.40), "gen_enemy_models.py:105 (TROLL_PARTS)"],
}

## The one body this defect never touched, and the reason the harness itself is
## trustworthy: the training dummy is a post, a barrel, two rope rings, an arm
## peg and a head -- NO box part at all, and it is a STATIC body (every
## primitive joined into one mesh). So a correct harness must measure the whole
## joined body at its authored extent whatever the box defect did; if this leg
## moves, the measurement is wrong, not the bodies.
##
## The expected triple is summed from `gen_training_dummy_model.py`'s own
## numbers: the arm peg is 1.05 m along X, the base cylinder is 0.84 m across,
## and the head's top minus the base's bottom is 1.72 m. The tolerance is wider
## than the box tolerance because a 16-gon cylinder's own vertices sit a facet
## inside its nominal radius.
const CONTROL_BODY: String = "enemy_training_dummy"
const CONTROL_PART: String = "enemy_training_dummy"
const CONTROL_SIZE: Vector3 = Vector3(1.05, 0.84, 1.72)
const CONTROL_TOLERANCE_M: float = 0.03

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _run() -> void:
	for id in PARTS.keys():
		await _measure(id, str(PARTS[id][0]), PARTS[id][1], str(PARTS[id][2]))
	await _control_measures_the_right_number()
	print("Enemy box size: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## The shipped path for a body, read from its own ModelData record. Empty when
## there is no record -- a body with no record is a data defect this gate must
## say out loud, not paper over with a folder guess.
func _asset_path(body_id: String) -> String:
	var ds = root.get_node_or_null("DataService")
	if ds == null or not ds.has_method("get_model"):
		return ""
	var rec = ds.get_model(body_id)
	if rec == null:
		return ""
	return str(rec.asset_path)


## The world-space size of one named part, or (-1,-1,-1) when the body or the
## part is missing. World space is what a camera draws, and it is where the
## node's own scale and the armature would show up.
func _part_size(body_id: String, part: String) -> Vector3:
	var path := _asset_path(body_id)
	if path == "":
		return Vector3(-1, -1, -1)
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		return Vector3(-1, -1, -1)
	var node: Node3D = packed.instantiate() as Node3D
	if node == null:
		return Vector3(-1, -1, -1)
	root.add_child(node)
	await process_frame
	var found := Vector3(-1, -1, -1)
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if str(mi.name) != part:
			continue
		var world: AABB = mi.global_transform * mi.get_aabb()
		found = world.size
		break
	node.queue_free()
	await process_frame
	return found


## The three extents as a sorted triple.
##
## WHY sorted: glTF is Y-up and the generators author Z-up, so the importer
## swaps two axes (measured on the NPC family: a helm authored 0.230 x 0.250 x
## 0.220 draws 0.230 x 0.220 x 0.250). A box's SIZE is its three extents, in any
## order -- comparing them sorted keeps the law about size and leaves the
## coordinate frame to the frame.
static func _sorted_extents(v: Vector3) -> Array:
	var out: Array = [v.x, v.y, v.z]
	out.sort()
	return out


func _measure(body_id: String, part: String, authored: Vector3, source: String) -> void:
	var path := _asset_path(body_id)
	_ok("%s resolves a ModelData record to a shipped .glb" % body_id, path != "",
		"(asset_path '%s')" % path)
	var size := await _part_size(body_id, part)
	_ok("%s has a '%s' part" % [body_id, part], size.x > 0.0,
		"(authored %s, %s)" % [str(authored), source])
	if size.x <= 0.0:
		return
	var got := _sorted_extents(size)
	var want := _sorted_extents(authored)
	var worst: float = 0.0
	for i in range(3):
		worst = maxf(worst, absf(float(got[i]) - float(want[i])))
	_ok("%s '%s' is the size it authors" % [body_id, part], worst <= TOLERANCE_M,
		"(measured %.3f x %.3f x %.3f, authored %.3f x %.3f x %.3f, worst %.4f m)" % [
			size.x, size.y, size.z, authored.x, authored.y, authored.z, worst])
	# The defect's own signature, named so a regression reads as the bug it is
	# and not as a tolerance miss. A halved box is 0.210 where it says 0.420 on
	# its longest side.
	var ratio: float = float(got[2]) / float(want[2]) if float(want[2]) > 0.0 else 0.0
	_ok("%s '%s' is NOT the old half-size box" % [body_id, part],
		absf(ratio - HALF_RATIO) > 0.05,
		"(longest side ratio %.3f of the authored size)" % ratio)


## The harness's own control: a body with no box part measures what it authors,
## so a failure above is the body's geometry and not the measurement.
func _control_measures_the_right_number() -> void:
	var path := _asset_path(CONTROL_BODY)
	_ok("%s resolves a ModelData record to a shipped .glb" % CONTROL_BODY, path != "",
		"(asset_path '%s')" % path)
	var size := await _part_size(CONTROL_BODY, CONTROL_PART)
	_ok("%s has a '%s' part (a body this defect never touched)" % [CONTROL_BODY, CONTROL_PART],
		size.x > 0.0, "(measured %s)" % str(size))
	if size.x <= 0.0:
		return
	var got := _sorted_extents(size)
	var want := _sorted_extents(CONTROL_SIZE)
	var worst: float = 0.0
	for i in range(3):
		worst = maxf(worst, absf(float(got[i]) - float(want[i])))
	# (the comparison below uses the wider faceting tolerance, declared above)
	_ok("the dummy's whole joined body is the size it authors (the untouched control)",
		worst <= CONTROL_TOLERANCE_M,
		"(measured %.3f x %.3f x %.3f, authored %.3f x %.3f x %.3f, worst %.4f m)" % [
			size.x, size.y, size.z, CONTROL_SIZE.x, CONTROL_SIZE.y, CONTROL_SIZE.z, worst])
	# The negative control the round asks for: an authored size that differs
	# from the measurement MUST fail this comparison, so a gate that silently
	# compared nothing would pass vacuously.
	var wrong := Vector3(CONTROL_SIZE.x * HALF_RATIO, CONTROL_SIZE.y * HALF_RATIO,
		CONTROL_SIZE.z * HALF_RATIO)
	var wrong_extents := _sorted_extents(wrong)
	var agrees := true
	for i in range(3):
		if absf(float(got[i]) - float(wrong_extents[i])) > TOLERANCE_M:
			agrees = false
	_ok("a deliberately HALF-size expectation is refused (the leg can fail)",
		not agrees, "(expected %s against measured %s)" % [str(wrong), str(size)])
