## test_npc_box_size.gd - is a box part on a shipped NPC body the size it says?
##
## Round 93. `scripts/npc_body_lib.py`'s `box()` built a 1 m cube and then
## scaled it by `size / 2`, so every box part on every generated NPC body drew
## at HALF its authored size, while `cyl()` and `cone()` were honest. The same
## line had already been found and fixed in the HERO generator (round 59: the
## hero read as ~8 disconnected cuboids because each box shrank toward its own
## centre while the bones kept their authored spacing), which is why the hero
## and the NPCs disagreed on scale. Five of the NPC generators had retyped the
## helper and kept the defect; all eighteen bodies now build from the one
## library helper.
##
## The law this gate holds, measured on the SHIPPED .glb the game loads:
##   a part authored (0.23, 0.25, 0.22) m measures 0.23 x 0.25 x 0.22 m.
## The numbers below are copied from the generators, one part per body, and
## the pair covers both paths (a generator that always used the library, and
## one that used to keep its own copy).
##
## Why the AABB and not a render: a render proves what is DRAWN, and this
## defect is drawn correctly -- it is the geometry that is small. The mesh's
## own AABB is the number the exporter wrote.
##
## WHICH FILE: every body is loaded through its ModelData record's own
## `asset_path` (DataService.get_model), never through a path guessed from the
## id. That is the file the game mounts, and it is the record law in AGENTS.md
## (no actor carries a GLB path). The first version of this gate built
## `res://data/models/npcs/<id>.glb`, so the hero leg asked for a file in the
## NPC folder that does not exist and measured the (-1,-1,-1) sentinel.
##
## Run:
##   godot --headless --path game --script res://tests/test_npc_box_size.gd
##
## Exit 0 = every measured part is its authored size.
extends SceneTree

## Tolerance: the exporter writes float32 positions, so 2 mm per axis.
const TOLERANCE_M: float = 0.002
## The defect's own signature: a halved part. Used as the negative control
## label, never as an expectation.
const HALF_RATIO: float = 0.5

## body id -> [part name, authored size in metres, where the number comes from]
const PARTS := {
	"npc_guard_village": ["helm", Vector3(0.23, 0.25, 0.22), "gen_guard_model.py:151"],
	"npc_village_elder": ["head", Vector3(0.19, 0.20, 0.21), "gen_elder_model.py:146"],
	"npc_blacksmith_village": ["torso", Vector3(0.44, 0.26, 0.50), "gen_blacksmith_model.py:108"],
	"npc_merchant_general": ["torso", Vector3(0.52, 0.34, 0.52), "gen_merchant_model.py:148"],
	"npc_herbalist_village": ["skull", Vector3(0.19, 0.20, 0.21), "gen_herbalist_model.py:90"],
	"npc_ferryman_sundered": ["skull", Vector3(0.19, 0.20, 0.21), "gen_ferryman_model.py:110"],
	"npc_tidewright_fenwick": ["skull", Vector3(0.19, 0.20, 0.21), "gen_tidewright_model.py:77"],
	"npc_deep_warden": ["torso", Vector3(0.46, 0.28, 0.44), "gen_warden_model.py:64"],
	"npc_armory_capital": ["skull", Vector3(0.19, 0.20, 0.21), "gen_capital_npc_models.py:120"],
}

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
	await _hero_shares_the_scale()
	print("NPC box size: %d passed, %d failed" % [_pass, _fail])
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
## swaps two axes (measured: the guard's helm draws 0.230 x 0.220 x 0.250
## against an authored 0.230 x 0.250 x 0.220). A box's SIZE is its three
## extents, in any order -- comparing them sorted keeps the law about size and
## leaves the coordinate frame to the frame.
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
	# and not as a tolerance miss. A halved box is 0.125 where it says 0.250
	# on its longest side.
	var ratio: float = float(got[2]) / float(want[2]) if float(want[2]) > 0.0 else 0.0
	_ok("%s '%s' is NOT the old half-size box" % [body_id, part],
		absf(ratio - HALF_RATIO) > 0.05,
		"(longest side ratio %.3f of the authored size)" % ratio)


## The hero and the NPCs must agree on scale: round 59 fixed the hero's own
## copy of this helper, and a body that regresses alone would make the cast
## shrink next to the player. The hero's head authors (0.22, 0.24, 0.24) at
## `gen_player_models.py:90`, and the hero's parts carry a `part_` prefix
## (`part_head`, `part_chestplate`) while the NPC parts do not -- that is the
## only naming difference between the two families, and the first version of
## this leg missed it too.
const HERO_PART: String = "part_head"
const HERO_HEAD: Vector3 = Vector3(0.22, 0.24, 0.24)


func _hero_shares_the_scale() -> void:
	var path := _asset_path("player_human_male")
	_ok("player_human_male resolves a ModelData record to a shipped .glb", path != "",
		"(asset_path '%s')" % path)
	var size := await _part_size("player_human_male", HERO_PART)
	_ok("the hero body still carries its authored %s" % HERO_PART, size.x > 0.0,
		"(measured %s)" % str(size))
	if size.x <= 0.0:
		return
	var got := _sorted_extents(size)
	var want := _sorted_extents(HERO_HEAD)
	var worst: float = 0.0
	for i in range(3):
		worst = maxf(worst, absf(float(got[i]) - float(want[i])))
	# The hero was never affected by the NPC defect, so its head is the control:
	# the same law, on a body this round did not touch, measures the same.
	_ok("the hero's head is the size it authors (the untouched control)", worst <= TOLERANCE_M,
		"(measured %.3f x %.3f x %.3f, authored %.3f x %.3f x %.3f, worst %.4f m)" % [
			size.x, size.y, size.z, HERO_HEAD.x, HERO_HEAD.y, HERO_HEAD.z, worst])
