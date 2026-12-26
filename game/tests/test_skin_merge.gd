## test_skin_merge -- the skinned-body fold (core/world/skin_merge.gd).
##
## The census that motivated it: 25 bodies at the spawn seat, 1,079 skinned
## parts, ~7.8 materials per body, so a body is 40-216 draws that a fold into
## one mesh per material turns into one draw per material.
##
## The fold is now wired at EVERY actor mount (NPC, enemy level 0 + LOD, hero)
## through ONE door (`SkinMerge.fold_if_enabled`), so the default boot is
## already folded. The gate pins both halves: the live roster the mounts built,
## and the helper's own laws on a raw, unfolded asset.
##
## Legs:
##   A  the default boot roster is folded AT MOUNT: every skinned body part
##      count equals its distinct (skin, active material) group count
##   B  a raw body asset still carries many skinned parts sharing ONE skin
##   C  the fold collapses that body to one mesh per ACTIVE material
##   D  the vertex count survives EXACTLY (nothing dropped, nothing duplicated)
##   E  every bone index in the merged mesh is valid for the skin
##   F  the merged nodes carry `merged_from`
##   G  VISUAL PARITY: the merged nodes keep the body light layer and the
##      ACTIVE material (finished + dressed), never the raw mesh material
##   H  a second fold is a no-op (the fold is idempotent)
##   I/J/K  `enabled()`: env override 1/0, else the quality law
##   L  `fold_if_enabled` is the mount door: OFF folds nothing, the law folds
##   M  every actor mount calls the door (source text: NPC 1, enemy 2, hero 1)
##
## Run: godot --headless --path game --script res://tests/test_skin_merge.gd

extends SceneTree

const SkinMerge = preload("res://core/world/skin_merge.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
## A real authored body with many skinned parts; loaded raw (unfolded) so the
## helper's own laws are measured on a body the mount gate has not touched.
const RAW_BODY := "res://data/models/npcs/npc_merchant_general.glb"
const ACCENT: Color = Color(0.24, 0.46, 0.62, 1.0)

var _pass: int = 0
var _fail: int = 0
var _hosts: Array = []


func _init() -> void:
	call_deferred("_run")


func _check(what: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS %s" % what)
	else:
		_fail += 1
		print("FAIL %s%s" % [what, ("" if detail == "" else " -- " + detail)])


func _parts(root: Node) -> Array:
	var out: Array = []
	if root == null:
		return out
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).skin != null:
			out.append(n)
	return out


func _verts(parts: Array) -> int:
	var n: int = 0
	for p in parts:
		var mi := p as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(si)
			if arr[Mesh.ARRAY_VERTEX] != null:
				n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n


## Count parts per (skin, ACTIVE material) group -- the grouping law the fold
## uses. A fully folded body has exactly ONE part in every group.
func _group_counts(parts: Array) -> Dictionary:
	var groups: Dictionary = {}
	for p in parts:
		var mi := p as MeshInstance3D
		if mi.mesh == null or mi.skin == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			var key: String = "%d|%d" % [mi.skin.get_instance_id(), (mat.get_instance_id() if mat != null else 0)]
			groups[key] = int(groups.get(key, 0)) + 1
	return groups


## Every active surface material id of `parts`, keyed id -> material object.
func _active_materials(parts: Array) -> Dictionary:
	var out: Dictionary = {}
	for p in parts:
		var mi := p as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			if mat != null:
				out[mat.get_instance_id()] = mat
	return out


## Every raw mesh-surface material id of `parts`.
func _raw_material_ids(parts: Array) -> Dictionary:
	var out: Dictionary = {}
	for p in parts:
		var mi := p as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.mesh.surface_get_material(si)
			if mat != null:
				out[mat.get_instance_id()] = true
	return out


func _fresh_body() -> Node3D:
	var packed := load(RAW_BODY) as PackedScene
	if packed == null:
		return null
	var host := Node3D.new()
	host.name = "FoldTestHost"
	root.add_child(host)
	_hosts.append(host)
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	host.add_child(inst)
	return inst


func _source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


func _run() -> void:
	await process_frame
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, 20000.0)
	for i in 10:
		await process_frame
	# -- A: the live roster is folded AT MOUNT by every actor mount ----------
	var total_parts: int = 0
	var bodies: int = 0
	var unfolded: Array = []
	var stack: Array = [globe]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Skeleton3D and n.get_parent() != null:
			bodies += 1
			var parts: Array = _parts(n.get_parent())
			total_parts += parts.size()
			var groups: Dictionary = _group_counts(parts)
			var loose: int = 0
			for k in groups.keys():
				if int(groups[k]) > 1:
					loose += int(groups[k]) - 1
			if loose > 0:
				unfolded.append("%s:%d parts loose=%d" % [n.get_parent().name, parts.size(), loose])
	_check("A every skinned body is folded at mount (%d bodies, %d parts, %d unfolded)" % [
			bodies, total_parts, unfolded.size()],
		bodies >= 20 and unfolded.is_empty() and total_parts <= 200,
		"unfolded: %s" % str(unfolded.slice(0, 6)))
	# -- B-F, G: the helper on a raw body ------------------------------------
	var raw: Node3D = _fresh_body()
	await process_frame
	var before: Array = _parts(raw)
	_check("B a raw body carries many skinned parts (%d)" % before.size(), raw != null and before.size() >= 20)
	if raw == null or before.size() < 20:
		_finish()
		return
	var skins: Dictionary = {}
	for p in before:
		skins[str((p as MeshInstance3D).skin.get_instance_id())] = true
	_check("B2 every part of the body shares ONE skin (found %d)" % skins.size(), skins.size() == 1)
	var v_before: int = _verts(before)
	# The mount finish + dress give every surface its ACTIVE (finished/dressed)
	# material and the body light layer -- the state a mount hands the fold.
	var raw_ids: Dictionary = _raw_material_ids(before)
	BodyFinish.finish(raw)
	BodyFinish.dress(raw, ACCENT)
	var active_before: Dictionary = _active_materials(before)
	var dressed_new: int = 0
	for id in active_before.keys():
		if not raw_ids.has(id):
			dressed_new += 1
	_check("B3 finish + dress give the body new ACTIVE materials (%d new)" % dressed_new, dressed_new > 0)
	var report: Dictionary = SkinMerge.merge_under(raw)
	await process_frame
	await process_frame
	var after: Array = _parts(raw)
	_check("C the fold collapses the body to one mesh per material (%d -> %d)" % [before.size(), after.size()],
		after.size() < before.size() and int(report["refused"]) == 0,
		"report=%s" % str(report))
	var v_after: int = _verts(after)
	_check("D the vertex count survives exactly (%d -> %d)" % [v_before, v_after], v_before == v_after)
	var bad: int = 0
	for p in after:
		var mi := p as MeshInstance3D
		var limit: int = mi.skin.get_bind_count()
		for si in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(si)
			var bones = arr[Mesh.ARRAY_BONES]
			if bones == null:
				continue
			for bi in bones:
				if int(bi) >= limit:
					bad += 1
	_check("E every bone index in the merged mesh is valid (bad=%d)" % bad, bad == 0)
	var folded_nodes: int = 0
	var tagged: int = 0
	var layers_ok: bool = true
	var material_ok: bool = true
	var kept_new: int = 0
	for p in after:
		var mi := p as MeshInstance3D
		if (mi.layers & BodyFinish.BODY_LAYER) == 0:
			layers_ok = false
		if not String(mi.name).ends_with("_merged"):
			continue
		folded_nodes += 1
		if mi.has_meta("merged_from"):
			tagged += 1
		var am: Material = mi.get_active_material(0)
		var aid: int = am.get_instance_id() if am != null else 0
		# The merged surface must draw the ACTIVE material the host drew, not
		# the raw mesh material the GLB shipped (albedo lift, rim and dress dye
		# live in the active copy).
		if not active_before.has(aid) or active_before[aid] != am:
			material_ok = false
		if not raw_ids.has(aid):
			kept_new += 1
	_check("F every folded node carries merged_from (%d of %d folded)" % [tagged, folded_nodes],
		folded_nodes > 0 and tagged == folded_nodes)
	_check("G the merged nodes keep the body layer and ACTIVE material (layers_ok=%s material_ok=%s new=%d)" % [
			str(layers_ok), str(material_ok), kept_new],
		layers_ok and material_ok and kept_new > 0)
	# -- H: a second fold is a no-op -----------------------------------------
	var again: Dictionary = SkinMerge.merge_under(raw)
	await process_frame
	await process_frame
	_check("H a second fold is a no-op (%d -> %d folded)" % [int(again["parts_before"]), int(again["folded"])],
		int(again["folded"]) == 0 and _parts(raw).size() == after.size())
	var roster_again: Dictionary = SkinMerge.merge_under(globe)
	await process_frame
	await process_frame
	_check("H2 the boot roster fold is already done (%d folded now)" % int(roster_again["folded"]),
		int(roster_again["folded"]) == 0 and _parts(globe).size() == total_parts)
	# -- I/J/K: the READER ----------------------------------------------------
	OS.set_environment("SYN_SKIN_MERGE", "1")
	_check("I SYN_SKIN_MERGE=1 forces the fold on", SkinMerge.enabled())
	OS.set_environment("SYN_SKIN_MERGE", "0")
	_check("J SYN_SKIN_MERGE=0 forces the fold off", not SkinMerge.enabled())
	OS.set_environment("SYN_SKIN_MERGE", "")
	var by_law: bool = SkinMerge.enabled()
	_check("K with no override the QUALITY LAW decides (%s at family mult %.2f)" % [
			("on" if by_law else "off"), QualityTier.mult(SkinMerge.FAMILY)],
		by_law == (QualityTier.mult(SkinMerge.FAMILY) >= 0.5))
	# -- L: the mount door -----------------------------------------------------
	var off_body: Node3D = _fresh_body()
	await process_frame
	var off_parts: int = _parts(off_body).size()
	OS.set_environment("SYN_SKIN_MERGE", "0")
	var off_rep: Dictionary = SkinMerge.fold_if_enabled(off_body)
	await process_frame
	await process_frame
	_check("L1 fold_if_enabled folds NOTHING when the reader is off (%d parts -> %d)" % [
			off_parts, _parts(off_body).size()],
		int(off_rep["folded"]) == 0 and _parts(off_body).size() == off_parts)
	OS.set_environment("SYN_SKIN_MERGE", "")
	var law_body: Node3D = _fresh_body()
	await process_frame
	var law_parts: int = _parts(law_body).size()
	var law_rep: Dictionary = SkinMerge.fold_if_enabled(law_body)
	await process_frame
	await process_frame
	_check("L2 fold_if_enabled folds under the law (%d parts -> %d, folded=%d)" % [
			law_parts, _parts(law_body).size(), int(law_rep["folded"])],
		int(law_rep["folded"]) > 0 and _parts(law_body).size() < law_parts)
	# -- M: every actor mount calls the ONE door -------------------------------
	var npc_src: String = _source("res://core/entities/npc_entity.gd")
	var enemy_src: String = _source("res://entities/enemy.gd")
	var player_src: String = _source("res://core/entities/player_body_model.gd")
	var door: String = "SkinMerge.fold_if_enabled("
	_check("M every actor mount calls the door (npc=%d enemy=%d hero=%d)" % [
			npc_src.count(door), enemy_src.count(door), player_src.count(door)],
		npc_src.count(door) == 1 and enemy_src.count(door) == 2 and player_src.count(door) == 1)
	# -- N/O: headroom for MORE DETAILED models -------------------------------
	# Bodies are expected to grow more detailed (more parts, more vertices).
	# N: a body with twice the parts still folds to ONE mesh per material with
	#    the exact vertex count. O: a material group with one offset-transform
	#    part folds its aligned members and leaves that part its own node -- one
	#    stray part no longer costs the whole group its fold.
	var det: Node3D = _fresh_body()
	await process_frame
	var base_parts: Array = _parts(det)
	for p in base_parts.duplicate():
		var src := p as MeshInstance3D
		var dup := MeshInstance3D.new()
		dup.name = String(src.name) + "_copy"
		dup.mesh = src.mesh
		dup.skin = src.skin
		dup.skeleton = src.skeleton
		dup.transform = src.transform
		src.get_parent().add_child(dup)
	var det_parts: Array = _parts(det)
	var det_groups: int = _group_counts(det_parts).size()
	var det_before_verts: int = _verts(det_parts)
	var det_rep: Dictionary = SkinMerge.merge_under(det)
	await process_frame
	await process_frame
	var det_after: Array = _parts(det)
	var det_after_verts: int = _verts(det_after)
	_check("N a detailed body folds to one mesh per material (parts %d -> %d, groups %d, verts %d -> %d, folded=%d, refused=%d)" % [
			det_parts.size(), det_after.size(), det_groups, det_before_verts, det_after_verts,
			int(det_rep["folded"]), int(det_rep["refused"])],
		det_parts.size() == base_parts.size() * 2 and det_after.size() == det_groups
			and det_after_verts == det_before_verts and int(det_rep["refused"]) == 0)
	var off: Node3D = _fresh_body()
	await process_frame
	var off_b: Array = _parts(off)
	var off_verts: int = _verts(off_b)
	var victim: MeshInstance3D = null
	for p in off_b:
		var mi := p as MeshInstance3D
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			var k: String = "%d|%d" % [mi.skin.get_instance_id(), (mat.get_instance_id() if mat != null else 0)]
			var n: int = 0
			for q in off_b:
				var mq := q as MeshInstance3D
				for sj in mq.mesh.get_surface_count():
					var mat2: Material = mq.get_active_material(sj)
					if "%d|%d" % [mq.skin.get_instance_id(), (mat2.get_instance_id() if mat2 != null else 0)] == k:
						n += 1
			if n >= 3:
				victim = mi
				break
		if victim != null:
			break
	if victim == null:
		_check("O one offset part keeps its own node and the group still folds", false, "no material group of >= 3 parts to offset")
	else:
		var moved: Transform3D = victim.transform
		moved.origin += Vector3(0.01, 0.0, 0.0)
		victim.transform = moved
		var off_rep2: Dictionary = SkinMerge.merge_under(off)
		await process_frame
		await process_frame
		var off_a: Array = _parts(off)
		var kept_victim: bool = false
		var merged_now: int = 0
		for p in off_a:
			var mi := p as MeshInstance3D
			if mi == victim:
				kept_victim = is_equal_approx(mi.transform.origin.x, moved.origin.x) and not mi.has_meta("merged_from")
			if String(mi.name).ends_with("_merged"):
				merged_now += 1
		_check("O one offset part keeps its own node and the group still folds (parts %d -> %d, merged=%d, kept=%s, refused=%d)" % [
				off_b.size(), off_a.size(), merged_now, str(kept_victim), int(off_rep2["refused"])],
			kept_victim and _verts(off_a) == off_verts and merged_now > 0 and int(off_rep2["refused"]) == 0)
	_finish()


func _finish() -> void:
	for h in _hosts:
		if is_instance_valid(h):
			h.queue_free()
	print("RESULT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
