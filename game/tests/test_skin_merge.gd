## test_skin_merge -- the skinned-body fold (core/world/skin_merge.gd).
##
## The census that motivated it: 18 bodies, 1,079 skinned parts, 140 (body,
## material) pairs -- 7.8 materials per body, so a body is 40-216 draws that an
## art-side merge would make 6-9. This gate pins the RUNTIME proof on a real body
## in a real globe scene, because a claim about a merge has to be measured on the
## merged thing, not on the template.
##
## Legs:
##   A  a real body is found in the globe and has many skinned parts
##   B  every part shares ONE skin (the precondition that makes the fold a pure
##      concatenation; a second skin would need bind math this helper refuses)
##   C  the fold collapses the parts to one mesh per material
##   D  the vertex count survives EXACTLY (nothing dropped, nothing duplicated)
##   E  every bone index in the merged mesh is valid for the skin (no dangling
##      bone reference -- the failure a naive concatenation produces)
##   F  the merged nodes carry `merged_from`, so a dress/draw probe can count
##      weight instead of nodes
##
## Run: godot --headless --path game --script res://tests/test_skin_merge.gd

extends SceneTree

const SkinMerge = preload("res://core/world/skin_merge.gd")

var _pass: int = 0
var _fail: int = 0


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


func _run() -> void:
	await process_frame
	var boot = load("res://tests/support/globe_boot.gd")
	var globe: Node = await boot.boot(self, 20000.0)
	for i in 10:
		await process_frame
	# the body with the most skinned parts
	var best: Node = null
	var best_n: int = 0
	var stack: Array = [globe]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Skeleton3D:
			var p: Node = n.get_parent()
			if p == null:
				continue
			var cnt: int = _parts(p).size()
			if cnt > best_n:
				best_n = cnt
				best = p
	_check("A a real body carries many skinned parts (%d)" % best_n, best != null and best_n >= 20)
	if best == null:
		print("RESULT: %d passed, %d failed" % [_pass, _fail])
		quit(1)
		return
	var before: Array = _parts(best)
	var skins: Dictionary = {}
	for p in before:
		skins[str((p as MeshInstance3D).skin.get_instance_id())] = true
	_check("B every part of the body shares ONE skin (found %d)" % skins.size(), skins.size() == 1)
	var v_before: int = _verts(before)
	var report: Dictionary = SkinMerge.merge_under(best)
	await process_frame
	await process_frame
	var after: Array = _parts(best)
	_check("C the fold collapses the body to one mesh per material (%d -> %d)" % [before.size(), after.size()],
		after.size() < before.size() and int(report["refused"]) == 0)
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
	# A singleton material group is left as-is (MIN_GROUP), so the law is about the
	# nodes the fold actually PRODUCED, not about every node on the body.
	var folded_nodes: int = 0
	var tagged: int = 0
	for p in after:
		if String((p as Node).name).ends_with("_merged"):
			folded_nodes += 1
			if (p as Node).has_meta("merged_from"):
				tagged += 1
	_check("F every folded node carries merged_from (%d of %d folded)" % [tagged, folded_nodes],
		folded_nodes > 0 and tagged == folded_nodes)
	# -- the WHOLE ROSTER -----------------------------------------------------
	# One body proves the fold; the roster proves it is safe to wire. Every
	# skinned body on the globe is folded here: the total vertex count must be
	# unchanged across all of them, with no group refused.
	var skinned_before: int = 0
	var skinned_verts_before: int = 0
	var stack3: Array = [globe]
	while not stack3.is_empty():
		var n3: Node = stack3.pop_back()
		for c3 in n3.get_children():
			stack3.append(c3)
		if n3 is Skeleton3D and n3.get_parent() != null:
			var parts3: Array = _parts(n3.get_parent())
			skinned_before += parts3.size()
			skinned_verts_before += _verts(parts3)
	var roster: Dictionary = SkinMerge.merge_under(globe)
	await process_frame
	await process_frame
	var skinned_after: int = 0
	var skinned_verts_after: int = 0
	var stack4: Array = [globe]
	while not stack4.is_empty():
		var n4: Node = stack4.pop_back()
		for c4 in n4.get_children():
			stack4.append(c4)
		if n4 is MeshInstance3D and (n4 as MeshInstance3D).skin != null:
			skinned_after += 1
			skinned_verts_after += _verts([n4])
	_check("G the whole roster folds with no refusal (%d bodies, %d -> %d parts)" % [
			int(roster["bodies"]), skinned_before, skinned_after],
		int(roster["refused"]) == 0 and skinned_after < skinned_before)
	_check("H every body's vertices survive the roster fold (%d -> %d)" % [
			skinned_verts_before, skinned_verts_after], skinned_verts_before == skinned_verts_after)
	# -- the READER -----------------------------------------------------------
	# The spawn gate must not be an env var: a WEB build has no environment, so a
	# switch that only reads one can never reach the shipped client. enabled()
	# follows the quality law and keeps the env var as a native A/B override.
	OS.set_environment("SYN_SKIN_MERGE", "1")
	_check("I SYN_SKIN_MERGE=1 forces the fold on", SkinMerge.enabled())
	OS.set_environment("SYN_SKIN_MERGE", "0")
	_check("J SYN_SKIN_MERGE=0 forces the fold off", not SkinMerge.enabled())
	OS.set_environment("SYN_SKIN_MERGE", "")
	var by_law: bool = SkinMerge.enabled()
	_check("K with no override the QUALITY LAW decides (%s at family mult %.2f)" % [
			("on" if by_law else "off"), QualityTier.mult(SkinMerge.FAMILY)],
		by_law == (QualityTier.mult(SkinMerge.FAMILY) >= 0.5))
	print("RESULT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
