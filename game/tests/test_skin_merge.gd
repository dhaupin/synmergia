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
##   A2 the palette stage: every flat boot body is ONE draw (25 bodies, 25 parts)
##   B  a raw body asset still carries many skinned parts sharing ONE skin
##   B2 every part of the body shares ONE skin
##   B3 finish + dress give the body new ACTIVE materials
##   C  the fold collapses the flat body to ONE mesh (57 parts -> 1)
##   D  the vertex count survives EXACTLY (nothing dropped, nothing duplicated)
##   E  every bone index in the merged mesh is valid for the skin
##   F  the merged node carries `merged_from` = every source surface
##   G  VISUAL PARITY: the merged node keeps the body light layer and its palette
##      reproduces every ACTIVE (finished + dressed) material, within 8-bit
##   G2 the merged material keeps the shared finish (rim/tint/specular/shading/cull)
##   H  a second fold is a no-op (the fold is idempotent)
##   I/J/K  `enabled()`: env override 1/0, else the quality law
##   L  `fold_if_enabled` is the mount door: OFF folds nothing, the law folds
##   M  every actor mount calls the door (source text: NPC 2, enemy 2, hero 1;
##      the second NPC call is the T097 LOD variant mount)
##   N  a detailed body (twice the parts) still folds to ONE mesh, verts exact
##   O  one offset-transform part refuses the palette stage and the per-material
##      fold keeps it as its own node
##   P  SYN_SKIN_PALETTE=0: the same body folds per material, ACTIVE materials kept
##   Q  a textured material falls back to the per-material fold
##   R  siblings differing in a non-palette field (rim) fall back too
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


func _surfaces(parts: Array) -> int:
	var n: int = 0
	for p in parts:
		var mi := p as MeshInstance3D
		if mi.mesh != null:
			n += mi.mesh.get_surface_count()
	return n


## The palette texel a constant UV lands on (the palette stage writes one UV
## per folded surface, at its texel centre).
func _texel_of(uv: Vector2, w: int) -> int:
	return clampi(int(floor(uv.x * float(w))), 0, w - 1)


## Palette parity: every source ACTIVE material must be found in the merged
## material's palette (albedo rgb, roughness, metallic, emission rgb) within
## the 8-bit step, and the merged UVs must use exactly one texel per source.
func _palette_parity(merged: MeshInstance3D, sources: Dictionary) -> Dictionary:
	var out := {"ok": false, "why": "", "matched": 0, "texels": 0}
	if merged == null or merged.mesh == null:
		out["why"] = "no merged mesh"
		return out
	var mat: Material = merged.get_active_material(0)
	if not (mat is StandardMaterial3D) or mat.get_class() != "StandardMaterial3D":
		out["why"] = "merged surface is not StandardMaterial3D"
		return out
	var m := mat as StandardMaterial3D
	if m.albedo_texture == null or m.roughness_texture == null or m.metallic_texture == null or m.emission_texture == null:
		out["why"] = "palette texture missing"
		return out
	if m.roughness_texture_channel != BaseMaterial3D.TEXTURE_CHANNEL_GREEN or m.metallic_texture_channel != BaseMaterial3D.TEXTURE_CHANNEL_BLUE:
		out["why"] = "palette channels not G/B"
		return out
	if absf(m.albedo_color.r - 1.0) > 0.0001 or absf(m.albedo_color.g - 1.0) > 0.0001 or absf(m.albedo_color.b - 1.0) > 0.0001:
		out["why"] = "albedo tint is not white (would double-tint the palette)"
		return out
	if m.roughness != 1.0 or m.metallic != 1.0:
		out["why"] = "roughness/metallic scale not 1.0"
		return out
	var ia: Image = m.albedo_texture.get_image()
	var io: Image = m.roughness_texture.get_image()
	var ie: Image = m.emission_texture.get_image()
	if ia == null or io == null or ie == null:
		out["why"] = "palette image unavailable"
		return out
	var w: int = ia.get_width()
	if io.get_width() != w or ie.get_width() != w:
		out["why"] = "palette widths differ"
		return out
	var arr: Array = merged.mesh.surface_get_arrays(0)
	var uvs = arr[Mesh.ARRAY_TEX_UV]
	if uvs == null:
		out["why"] = "merged surface has no UVs"
		return out
	var used: Dictionary = {}
	for uv in uvs:
		used[_texel_of(uv, w)] = true
	out["texels"] = used.size()
	if used.size() != int(sources.size()):
		out["why"] = "texels used %d != source materials %d" % [used.size(), int(sources.size())]
		return out
	# Image.set_pixel on RGBA8 truncates, so a stored value is off by less
	# than one 8-bit step (1/255); nothing may be off by more.
	var tol: float = 1.0 / 255.0 + 0.0002
	var matched: int = 0
	for id in sources.keys():
		var s: StandardMaterial3D = sources[id] as StandardMaterial3D
		if s == null:
			continue
		var e: Color = s.emission if s.emission_enabled else Color(0.0, 0.0, 0.0, 1.0)
		var hit: bool = false
		for ti in w:
			if not used.has(ti):
				continue
			var ca: Color = ia.get_pixel(ti, 0)
			var co: Color = io.get_pixel(ti, 0)
			var ce: Color = ie.get_pixel(ti, 0)
			if absf(ca.r - s.albedo_color.r) <= tol and absf(ca.g - s.albedo_color.g) <= tol \
					and absf(ca.b - s.albedo_color.b) <= tol \
					and absf(co.g - s.roughness) <= tol and absf(co.b - s.metallic) <= tol \
					and absf(ce.r - e.r) <= tol and absf(ce.g - e.g) <= tol and absf(ce.b - e.b) <= tol:
				hit = true
				break
		if hit:
			matched += 1
	out["matched"] = matched
	out["ok"] = matched == int(sources.size())
	if not out["ok"]:
		out["why"] = "palette matched %d of %d active materials" % [matched, int(sources.size())]
	return out


## One palette-refusal case: a finished + dressed body whose first part carries
## an override material that differs in one non-palette field. The body must
## fall back to the per-material fold and keep that part its own node.
func _fallback_case(tweak: String) -> Dictionary:
	var body: Node3D = _fresh_body()
	await process_frame
	var before: Array = _parts(body)
	BodyFinish.finish(body)
	BodyFinish.dress(body, ACCENT)
	var groups: int = _group_counts(before).size()
	var victim: MeshInstance3D = before[0] as MeshInstance3D
	var src: StandardMaterial3D = (victim.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
	if tweak == "texture":
		src.normal_enabled = true
		src.normal_texture = GradientTexture2D.new()
	elif tweak == "rim":
		src.rim = 0.2
	victim.set_surface_override_material(0, src)
	var rep: Dictionary = SkinMerge.merge_under(body)
	await process_frame
	await process_frame
	var after: Array = _parts(body)
	var kept: bool = false
	for p in after:
		var mi := p as MeshInstance3D
		if mi == victim:
			kept = mi.get_active_material(0) == src and not mi.has_meta("merged_from")
	return {"before": before.size(), "after": after.size(), "groups": groups, "kept": kept,
		"refused": int(rep["refused"]), "folded": int(rep["folded"])}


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
	var globe: Node = await boot.boot(self, 20000.0, "")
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
	# -- A2: the palette stage on the live roster -----------------------------
	var roster_bodies: int = 0
	var roster_one_draw: int = 0
	stack = [globe]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Skeleton3D and n.get_parent() != null:
			roster_bodies += 1
			var rp: Array = _parts(n.get_parent())
			if rp.size() == 1:
				var mm: Material = (rp[0] as MeshInstance3D).get_active_material(0)
				if mm is StandardMaterial3D and (mm as StandardMaterial3D).albedo_texture != null:
					roster_one_draw += 1
	_check("A2 every flat boot body is ONE palette draw (%d of %d bodies, %d parts)" % [
			roster_one_draw, roster_bodies, total_parts],
		roster_bodies >= 20 and roster_one_draw == roster_bodies and total_parts == roster_bodies,
		"one-draw bodies=%d parts=%d" % [roster_one_draw, total_parts])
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
	var surfaces_before: int = _surfaces(before)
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
	_check("C the fold collapses the flat body to ONE mesh (%d -> %d)" % [before.size(), after.size()],
		after.size() == 1 and int(report["refused"]) == 0,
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
	var from_total: int = 0
	var layers_ok: bool = true
	for p in after:
		var mi := p as MeshInstance3D
		if (mi.layers & BodyFinish.BODY_LAYER) == 0:
			layers_ok = false
		if not String(mi.name).ends_with("_merged"):
			continue
		folded_nodes += 1
		if mi.has_meta("merged_from"):
			tagged += 1
			from_total += int(mi.get_meta("merged_from"))
	_check("F the folded node carries merged_from = every source surface (%d of %d folded, from=%d of %d)" % [
			tagged, folded_nodes, from_total, surfaces_before],
		folded_nodes > 0 and tagged == folded_nodes and from_total == surfaces_before)
	# -- G: VISUAL PARITY -- the merged node keeps the body layer, and its palette
	# reproduces every ACTIVE material the fold replaced (finished + dressed
	# copies, never the raw GLB material: albedo lift, rim and the dress accent
	# live in those), within one 8-bit step.
	var par: Dictionary = {"ok": false, "why": "no single merged node", "matched": 0, "texels": 0}
	if after.size() == 1:
		par = _palette_parity(after[0] as MeshInstance3D, active_before)
	_check("G the merged node keeps the body layer and its palette reproduces every ACTIVE material (layers_ok=%s matched=%d of %d, texels=%d, %s)" % [
			str(layers_ok), int(par["matched"]), active_before.size(), int(par["texels"]), str(par["why"])],
		layers_ok and bool(par["ok"]))
	var fin_ok: bool = false
	if after.size() == 1:
		var gm := (after[0] as MeshInstance3D).get_active_material(0) as StandardMaterial3D
		var first_src: StandardMaterial3D = null
		var all_same: bool = true
		for id in active_before.keys():
			var sm := active_before[id] as StandardMaterial3D
			if sm == null:
				all_same = false
				break
			if first_src == null:
				first_src = sm
			elif not (is_equal_approx(sm.rim, first_src.rim) and is_equal_approx(sm.rim_tint, first_src.rim_tint) \
					and is_equal_approx(sm.metallic_specular, first_src.metallic_specular) \
					and sm.shading_mode == first_src.shading_mode and sm.cull_mode == first_src.cull_mode):
				all_same = false
		if gm != null and first_src != null and all_same:
			fin_ok = gm.rim_enabled == first_src.rim_enabled and is_equal_approx(gm.rim, first_src.rim) \
				and is_equal_approx(gm.rim_tint, first_src.rim_tint) and is_equal_approx(gm.metallic_specular, first_src.metallic_specular) \
				and gm.shading_mode == first_src.shading_mode and gm.cull_mode == first_src.cull_mode \
				and gm.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST \
				and gm.emission_enabled and gm.emission_operator == BaseMaterial3D.EMISSION_OP_ADD \
				and is_equal_approx(gm.emission_energy_multiplier, 1.0)
	_check("G2 the merged material keeps the shared finish (rim/tint/specular/shading/cull) and samples NEAREST", fin_ok)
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
	# T097: the NPC mount also folds its LOD variant through the same door, so
	# the NPC file has two call sites like enemy.gd (level 0 + LOD).
	_check("M every actor mount calls the door (npc=%d enemy=%d hero=%d)" % [
			npc_src.count(door), enemy_src.count(door), player_src.count(door)],
		npc_src.count(door) == 2 and enemy_src.count(door) == 2 and player_src.count(door) == 1)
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
	_check("N a detailed body folds to ONE mesh (parts %d -> %d, verts %d -> %d, folded=%d, refused=%d)" % [
			det_parts.size(), det_after.size(), det_before_verts, det_after_verts,
			int(det_rep["folded"]), int(det_rep["refused"])],
		det_parts.size() == base_parts.size() * 2 and det_after.size() == 1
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
	# -- P: the palette stage OFF -> the same body folds per material, and every
	# folded node keeps the ACTIVE material its hosts drew.
	OS.set_environment(SkinMerge.PALETTE_ENV, "0")
	var pbody: Node3D = _fresh_body()
	await process_frame
	var p_before: Array = _parts(pbody)
	BodyFinish.finish(pbody)
	BodyFinish.dress(pbody, ACCENT)
	var p_active: Dictionary = _active_materials(p_before)
	var p_groups: int = _group_counts(p_before).size()
	var p_rep: Dictionary = SkinMerge.merge_under(pbody)
	await process_frame
	await process_frame
	OS.set_environment(SkinMerge.PALETTE_ENV, "")
	var p_after: Array = _parts(pbody)
	var p_kept: bool = true
	for p in p_after:
		var pm: Material = (p as MeshInstance3D).get_active_material(0)
		if pm == null or not p_active.has(pm.get_instance_id()) or p_active[pm.get_instance_id()] != pm:
			p_kept = false
	_check("P with the palette stage off the body folds per material (%d -> %d parts, groups %d, active materials kept=%s, refused=%d)" % [
			p_before.size(), p_after.size(), p_groups, str(p_kept), int(p_rep["refused"])],
		p_after.size() == p_groups and p_after.size() > 1 and p_kept and int(p_rep["refused"]) == 0)
	# -- Q/R: a material that is not palette-flat (a texture, or a sibling that
	# differs in rim) refuses the palette stage; the per-material fold runs and
	# the odd part keeps its own node.
	var q: Dictionary = await _fallback_case("texture")
	_check("Q a textured material falls back to the per-material fold (%d -> %d parts, groups %d, victim kept=%s, refused=%d)" % [
			int(q["before"]), int(q["after"]), int(q["groups"]), str(q["kept"]), int(q["refused"])],
		int(q["after"]) > 1 and int(q["after"]) <= int(q["groups"]) + 1 and bool(q["kept"]) and int(q["refused"]) == 0)
	var r: Dictionary = await _fallback_case("rim")
	_check("R siblings differing in rim fall back to the per-material fold (%d -> %d parts, groups %d, victim kept=%s, refused=%d)" % [
			int(r["before"]), int(r["after"]), int(r["groups"]), str(r["kept"]), int(r["refused"])],
		int(r["after"]) > 1 and int(r["after"]) <= int(r["groups"]) + 1 and bool(r["kept"]) and int(r["refused"]) == 0)
	_finish()


func _finish() -> void:
	for h in _hosts:
		if is_instance_valid(h):
			h.queue_free()
	print("RESULT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
