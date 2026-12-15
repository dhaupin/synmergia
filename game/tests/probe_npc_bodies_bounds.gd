## probe_npc_bodies_bounds.gd - are the NPC bodies assembled, or exploded?
##
## Round 43's four model lanes each rendered their GLB in Blender and saw the
## body parts floating apart with gaps, while Godot measured an assembled
## body. A render is not a measurement, so this probe measures: it loads each
## shipped NPC GLB the way the game does, walks every MeshInstance3D under it,
## and reads that part's WORLD-space AABB. A body is a stack of parts, so a
## gap between neighbouring part ranges larger than MAX_GAP_M says the mesh is
## exploded -- whatever a render looks like.
##
##   cd game && godot --headless --path . --script res://tests/probe_npc_bodies_bounds.gd
##
## Exit 0 = every body is a continuous stack; the gaps are printed either way.
extends SceneTree

## CALIBRATED, not guessed: the shipped player body (the hero every session
## mounts) measures 0.150 m on this metric, because a part's AABB union sorted
## by Y interleaves limbs and a knee reads as a seam. A real exploded mesh in
## these generators separates whole limbs by metres, so 0.20 m is the line
## between an anatomical seam and a broken body.
const MAX_GAP_M: float = 0.20
## A NEGATIVE CONTROL rides in the list: the shipped player body (2000+ lines of
## working art, mounted in every session) tells us what an ankle seam measures
## as on a body nobody calls broken.
## Round 49 added four more generated bodies (herbalist, ferryman, tidewright,
## deep warden), so the sweep is nine generated bodies plus the control.
const BODIES: Array[String] = [
	"npc_blacksmith_village",
	"npc_guard_village",
	"npc_village_elder",
	"npc_merchant_general",
	"npc_academy_trainer",
	"npc_herbalist_village",
	"npc_ferryman_sundered",
	"npc_tidewright_fenwick",
	"npc_deep_warden",
	# Round 83: the capitol's own bodies, from one PROFILES table
	# (scripts/gen_capital_npc_models.py). They ride the same 14-bone chain, so
	# a clip authored for the guard retargets to them.
	"npc_armory_capital",
	"npc_banker_capital",
	"npc_concord_herald",
	"npc_elder_capital",
	"npc_merchant_capital",
	"player_human_male",
]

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
	for id in BODIES:
		await _measure(id)
	print("NPC bodies bounds: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _measure(id: String) -> void:
	var path := "res://data/models/npcs/%s.glb" % id
	if id.begins_with("player_"):
		path = "res://data/models/players/%s.glb" % id
	var packed: PackedScene = load(path) as PackedScene
	_ok("%s loads" % id, packed != null, "(%s)" % path)
	if packed == null:
		return
	var body: Node3D = packed.instantiate() as Node3D
	root.add_child(body)
	await process_frame
	var ranges: Array = []
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var box: AABB = mi.global_transform * mi.get_aabb()
		ranges.append({
			"name": str(mi.name),
			"lo": box.position.y,
			"hi": box.position.y + box.size.y,
		})
	_ok("%s has parts" % id, ranges.size() > 0, "(%d mesh parts)" % ranges.size())
	if ranges.is_empty():
		body.queue_free()
		return
	ranges.sort_custom(func(a, b) -> bool: return float(a["lo"]) < float(b["lo"]))
	var lo_y: float = float(ranges[0]["lo"])
	var hi_y: float = float(ranges[0]["hi"])
	var worst_gap: float = 0.0
	var worst_pair: String = ""
	var prev_hi: float = float(ranges[0]["hi"])
	var prev_name: String = str(ranges[0]["name"])
	for r in ranges:
		var part_lo: float = float(r["lo"])
		var gap: float = part_lo - prev_hi
		if gap > worst_gap:
			worst_gap = gap
			worst_pair = "%s -> %s" % [prev_name, str(r["name"])]
		prev_hi = maxf(prev_hi, float(r["hi"]))
		prev_name = str(r["name"])
		lo_y = minf(lo_y, part_lo)
		hi_y = maxf(hi_y, float(r["hi"]))
	print("  BODY %s: %d parts, height %.3f m, biggest gap %.3f m (%s)" % [
		id, ranges.size(), hi_y - lo_y, worst_gap,
		worst_pair if worst_pair != "" else "none"])
	for r in ranges:
		print("    %-24s y %.3f .. %.3f" % [str(r["name"]), float(r["lo"]), float(r["hi"])])
	_ok("%s is a continuous stack" % id, worst_gap <= MAX_GAP_M,
		"(biggest gap %.3f m %s)" % [worst_gap, worst_pair])
	# THE LAW THAT WAS BROKEN (round 48): at rest, joint_global * inverse_bind
	# MUST be the identity. The node-AABB check above cannot see this: it reads
	# authored transforms, and it passed every day while the plaza drew a pile
	# of boxes, because the joint nodes carried the posed stance and the inverse
	# binds came from the unposed rest (measured scatter 1.385-1.415 m). Godot's
	# imported Skin does not expose the bind bone index, so the law is measured
	# from the FILE -- the same numbers a renderer uses.
	var worst_bind := _worst_rest_offset(path)
	_ok("%s skin bind matches the rest pose" % id, worst_bind >= 0.0 and worst_bind < 0.01,
		"(worst rest offset %.4f m)" % worst_bind)
	body.queue_free()
	await process_frame

## --- the file-level bind law ------------------------------------------------
## Read the GLB's two chunks: the JSON (nodes, skins, accessors) and the binary
## buffer the inverse bind matrices live in. A failure is a named -1.0.

static func _glb_chunks(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	f.seek(12)
	var json_len := f.get_32()
	f.get_32()
	var json_text := f.get_buffer(json_len).get_string_from_utf8()
	var bin_len := f.get_32()
	f.get_32()
	var bin := f.get_buffer(bin_len)
	f.close()
	return [json_text, bin]


static func _node_trs(n: Dictionary) -> Transform3D:
	var t: Array = n.get("translation", [0.0, 0.0, 0.0])
	var q: Array = n.get("rotation", [0.0, 0.0, 0.0, 1.0])
	var s: Array = n.get("scale", [1.0, 1.0, 1.0])
	var b := Basis(Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3])))
	b = Basis(b.x * float(s[0]), b.y * float(s[1]), b.z * float(s[2]))
	return Transform3D(b, Vector3(float(t[0]), float(t[1]), float(t[2])))


static func _node_world(nodes: Array, parent: Dictionary, cache: Dictionary, i: int) -> Transform3D:
	if cache.has(i):
		return cache[i]
	var m := _node_trs(nodes[i])
	if parent.has(i):
		m = _node_world(nodes, parent, cache, int(parent[i])) * m
	cache[i] = m
	return m


## Worst |origin| of (joint global * inverse bind) over every joint. 0.0 means
## the body stands where it was authored; metres means the draw scatters.
static func _worst_rest_offset(path: String) -> float:
	var chunks := _glb_chunks(path)
	if chunks.size() != 2:
		return -1.0
	var parsed = JSON.parse_string(str(chunks[0]))
	if not (parsed is Dictionary):
		return -1.0
	var js: Dictionary = parsed
	var bin: PackedByteArray = chunks[1]
	var nodes: Array = js.get("nodes", [])
	var parent := {}
	for i in nodes.size():
		for c in (nodes[i].get("children", []) as Array):
			parent[int(c)] = i
	var cache := {}
	var worst := 0.0
	for skin in (js.get("skins", []) as Array):
		var acc_i := int(skin.get("inverseBindMatrices", -1))
		if acc_i < 0:
			return -1.0
		var acc: Dictionary = (js["accessors"] as Array)[acc_i]
		var bv: Dictionary = (js["bufferViews"] as Array)[int(acc["bufferView"])]
		var off := int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
		var joints: Array = skin["joints"]
		if int(acc["count"]) != joints.size():
			return -1.0
		for k in joints.size():
			var world := _node_world(nodes, parent, cache, int(joints[k]))
			var m := PackedFloat32Array()
			for c in 16:
				m.append(bin.decode_float(off + k * 64 + c * 4))
			var basis := Basis(Vector3(m[0], m[1], m[2]), Vector3(m[4], m[5], m[6]), Vector3(m[8], m[9], m[10]))
			var inv := Transform3D(basis, Vector3(m[12], m[13], m[14]))
			worst = maxf(worst, (world * inv).origin.length())
	return worst
