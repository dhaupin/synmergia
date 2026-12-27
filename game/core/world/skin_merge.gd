## SkinMerge -- fold a skinned body's parts into one mesh per material.
##
## A GLB body imports as N MeshInstance3D nodes that all share ONE `Skin` (census:
## 18 bodies, 1,079 parts, 140 (body, material) pairs -- 7.8 materials per body).
## Because the skin is shared, ARRAY_BONES in every part is already in the
## skeleton's own space, so the fold is a pure surface concatenation: no bone
## remapping, no second Skin, no bind-pose math.
##
## That is what makes this safe where a general skinned merge is not: two parts of
## one body carrying DIFFERENT skins are refused and left alone, because their
## bone indices are in different spaces and only a bind transform could join them.
##
## Payoff: 40-216 draws per body become 6-9, on the category that is 25-70% of a
## player's view.
##
## The palette stage (T094): the boot census after that fold is 25 bodies,
## 192 parts, 145 distinct materials -- one part per material, 0 pairs left to
## merge per material. A body whose remaining parts are all flat
## StandardMaterial3D (no textures; siblings differ only in albedo, roughness,
## metallic and emission) folds further to ONE mesh, its single material
## reading those four values from three one-row palette textures (one texel
## per surface). Any other material falls back to the per-material fold.
extends RefCounted

## Surfaces a group needs before folding is worth it.
const MIN_GROUP: int = 2


## Fold every skinned MeshInstance3D under `root` sharing (skeleton, skin,
## material). Returns {bodies, parts_before, parts_after, folded, refused}.
## The quality family this fold answers to. Authored in data/quality with the
## other families: 1.0 folds, 0.0 leaves the body's parts alone. `mult()` answers
## 1.0 when nothing is installed, so the fold is ON by default and a tier that
## cannot afford the build can turn it off in DATA rather than in code.
const FAMILY: String = "skin_merge"

## Is the fold enabled here? ONE reader, so the spawn path and any future door
## cannot disagree. An environment override exists for a native look-and-see
## (SYN_SKIN_MERGE=1/0) because a desktop run is where you compare two frames --
## but the WEB build has no environment at all (OS.get_environment returns ""),
## so the quality law, not an env var, is what reaches the shipped client.
static func enabled() -> bool:
	var env: String = OS.get_environment("SYN_SKIN_MERGE").strip_edges()
	if env == "1":
		return true
	if env == "0":
		return false
	return QualityTier.mult(FAMILY) >= 0.5

## The palette stage's native A/B switch (SYN_SKIN_PALETTE=1/0). With no
## override the stage follows the fold's own law, so the web client gets it.
const PALETTE_ENV: String = "SYN_SKIN_PALETTE"

static func palette_enabled() -> bool:
	var env: String = OS.get_environment(PALETTE_ENV).strip_edges()
	if env == "1":
		return true
	if env == "0":
		return false
	return enabled()

## THE MOUNT DOOR: every actor mount (NPC, enemy level 0 + LOD, hero) calls
## this ONE helper right after BodyFinish.finish/dress, so a new mount cannot
## ship a body that skips the fold and the enabled() law has one reader.
static func fold_if_enabled(root: Node) -> Dictionary:
	if not enabled():
		return {"bodies": 0, "parts_before": 0, "parts_after": 0, "folded": 0, "refused": 0}
	return merge_under(root)


static func merge_under(root: Node) -> Dictionary:
	var report: Dictionary = {"bodies": 0, "parts_before": 0, "parts_after": 0, "folded": 0, "refused": 0}
	if root == null:
		return report
	var bodies: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if mi.skin == null or mi.mesh == null:
			continue
		var skel: Skeleton3D = _skeleton_of(mi)
		if skel == null:
			continue
		var key: int = skel.get_instance_id()
		if not bodies.has(key):
			bodies[key] = []
		(bodies[key] as Array).append(mi)
	for key in bodies.keys():
		var parts: Array = bodies[key]
		report["bodies"] = int(report["bodies"]) + 1
		report["parts_before"] = int(report["parts_before"]) + parts.size()
		report["parts_after"] = int(report["parts_after"]) + _fold_body(parts, report)
	return report


static func _skeleton_of(mi: MeshInstance3D) -> Skeleton3D:
	var cur: Node = mi.get_parent()
	while cur != null:
		if cur is Skeleton3D:
			return cur as Skeleton3D
		cur = cur.get_parent()
	return null


## The fold key for a part's local transform: parts at the same transform share
## one host space (the concatenation bakes vertices in it), so a material group
## is split by this key. A body with one offset part folds the aligned majority
## and leaves the offset part its own node; nothing is ever drawn in the wrong
## place and one stray part no longer costs the whole group its fold.
static func _xf_key(t: Transform3D) -> String:
	var b: Basis = t.basis
	return "%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f" % [
		b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z,
		t.origin.x, t.origin.y, t.origin.z]


static func _fold_body(parts: Array, report: Dictionary) -> int:
	if palette_enabled():
		var pal: int = _try_palette_fold(parts, report)
		if pal > 0:
			return pal
	var groups: Dictionary = {}
	for p in parts:
		var mi := p as MeshInstance3D
		var skin_id: int = mi.skin.get_instance_id()
		var xf_key: String = _xf_key(mi.transform)
		for si in mi.mesh.get_surface_count():
			# Group by the material the surface ACTUALLY DRAWS (the finished /
			# dressed override when one is set), never the raw mesh material:
			# folding by the raw source dropped BodyFinish's albedo lift, rim and
			# the NPC dress accent, and could merge two differently-dressed
			# surfaces under one material.
			var mat: Material = mi.get_active_material(si)
			var mat_id: int = mat.get_instance_id() if mat != null else 0
			var gk: String = "%d|%d|%s" % [skin_id, mat_id, xf_key]
			if not groups.has(gk):
				groups[gk] = {"skin": mi.skin, "material": mat, "items": []}
			(groups[gk]["items"] as Array).append([mi, si])
	var after: int = 0
	for gk in groups.keys():
		var g: Dictionary = groups[gk]
		var items: Array = g["items"]
		if items.size() < MIN_GROUP:
			after += items.size()
			continue
		var host: MeshInstance3D = items[0][0] as MeshInstance3D
		var merged: ArrayMesh = _concat(items, g["material"])
		if merged == null:
			report["refused"] = int(report["refused"]) + 1
			after += items.size()
			continue
		_spawn_merged(host, merged, items.size())
		for it in items:
			var old := it[0] as MeshInstance3D
			if is_instance_valid(old):
				old.queue_free()
		report["folded"] = int(report["folded"]) + items.size()
		after += 1
	return after


## VISUAL PARITY: a merged node replaces the hosts it folded, so it carries
## what the renderer reads off them -- above all the layers mask
## (BodyFinish.BODY_LAYER is the camera fill light; a default layer 1 leaves
## the body unlit on the shadow side) and the draw-call cull.
static func _spawn_merged(host: MeshInstance3D, merged: ArrayMesh, from_count: int) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = String(host.name) + "_merged"
	node.mesh = merged
	node.skin = host.skin
	node.skeleton = host.skeleton
	node.transform = host.transform
	node.visible = host.visible
	node.cast_shadow = host.cast_shadow
	node.layers = host.layers
	node.gi_mode = host.gi_mode
	node.visibility_range_begin = host.visibility_range_begin
	node.visibility_range_begin_margin = host.visibility_range_begin_margin
	node.visibility_range_end = host.visibility_range_end
	node.visibility_range_end_margin = host.visibility_range_end_margin
	node.set_meta("merged_from", from_count)
	host.get_parent().add_child(node)
	return node


## Encode-able fields: everything else on a material must agree across the body.
const _PALETTE_FREE: Array[String] = ["albedo_color", "roughness", "metallic", "emission",
	"emission_enabled", "emission_energy_multiplier", "resource_name", "script",
	"texture_filter", "texture_repeat"]


## Can this material be encoded as one palette texel? Flat StandardMaterial3D
## only: no texture in any slot, opaque, no UV transform, additive emission at
## energy 1 (the palette reads as albedo rgb, roughness in G, metallic in B).
static func _is_palette_flat(mat: Material) -> bool:
	if mat == null or not (mat is StandardMaterial3D) or mat.get_class() != "StandardMaterial3D":
		return false
	var b := mat as StandardMaterial3D
	if b.next_pass != null:
		return false
	# any texture slot holding a texture (albedo, normal, orm maps, detail,
	# flowmap, ...) makes the material more than one flat colour.
	for pd in b.get_property_list():
		if (int(pd["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var pname: String = str(pd["name"])
		if pname in _PALETTE_FREE or not (pname in b):
			continue
		if b.get(pname) is Texture:
			return false
	if b.albedo_color.a < 0.999 or b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	if b.blend_mode != BaseMaterial3D.BLEND_MODE_MIX:
		return false
	if b.emission_enabled and b.emission_operator != BaseMaterial3D.EMISSION_OP_ADD:
		return false
	if absf(b.emission_energy_multiplier - 1.0) > 0.0001:
		return false
	if b.emission_on_uv2 or b.uv1_triplanar or b.uv1_world_triplanar or b.uv2_triplanar or b.uv2_world_triplanar:
		return false
	if b.uv1_scale != Vector3.ONE or b.uv1_offset != Vector3.ZERO or b.uv2_scale != Vector3.ONE or b.uv2_offset != Vector3.ZERO:
		return false
	return true


## Everything a material carries that the palette does NOT encode. Two parts
## of one body fold together only when this signature is identical.
static func _palette_sig(mat: StandardMaterial3D) -> String:
	var parts: PackedStringArray = []
	for pd in mat.get_property_list():
		if (int(pd["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var pname: String = str(pd["name"])
		if pname in _PALETTE_FREE or not (pname in mat):
			continue
		var v = mat.get(pname)
		if v is Texture:
			continue
		parts.append("%s=%s" % [pname, str(v)])
	return "|".join(parts)


static func _same_draw_state(a: MeshInstance3D, b: MeshInstance3D) -> bool:
	return a.get_parent() == b.get_parent() and a.visible == b.visible \
		and a.cast_shadow == b.cast_shadow and a.layers == b.layers and a.gi_mode == b.gi_mode \
		and is_equal_approx(a.visibility_range_begin, b.visibility_range_begin) \
		and is_equal_approx(a.visibility_range_begin_margin, b.visibility_range_begin_margin) \
		and is_equal_approx(a.visibility_range_end, b.visibility_range_end) \
		and is_equal_approx(a.visibility_range_end_margin, b.visibility_range_end_margin)


## Fold a whole body into ONE mesh when every surface is palette-flat. Returns
## 1 when it folded the body, 0 when the body is not palette-flat (the caller
## then runs the per-material fold).
static func _try_palette_fold(parts: Array, report: Dictionary) -> int:
	if parts.size() < MIN_GROUP:
		return 0
	var host: MeshInstance3D = parts[0] as MeshInstance3D
	if host == null or host.mesh == null or host.skin == null:
		return 0
	var skin_id: int = host.skin.get_instance_id()
	var xf_key: String = _xf_key(host.transform)
	var sig: String = ""
	var items: Array = []
	var rows: Array = []
	var row_of: Dictionary = {}
	var item_row: Array = []
	for p in parts:
		var mi := p as MeshInstance3D
		if mi == null or mi.mesh == null or mi.skin == null:
			return 0
		if mi.skin.get_instance_id() != skin_id or _xf_key(mi.transform) != xf_key:
			return 0
		if not _same_draw_state(host, mi):
			return 0
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			if not _is_palette_flat(mat):
				return 0
			var msig: String = _palette_sig(mat as StandardMaterial3D)
			if sig == "":
				sig = msig
			elif msig != sig:
				return 0
			items.append([mi, si])
			var mid: int = mat.get_instance_id()
			if not row_of.has(mid):
				row_of[mid] = rows.size()
				rows.append(mat)
			item_row.append(int(row_of[mid]))
	var w: int = rows.size()
	var albedo_img := Image.create(w, 1, false, Image.FORMAT_RGBA8)
	var orm_img := Image.create(w, 1, false, Image.FORMAT_RGBA8)
	var emis_img := Image.create(w, 1, false, Image.FORMAT_RGBA8)
	for i in w:
		var m: StandardMaterial3D = rows[i] as StandardMaterial3D
		var a: Color = m.albedo_color
		albedo_img.set_pixel(i, 0, Color(a.r, a.g, a.b, 1.0))
		orm_img.set_pixel(i, 0, Color(1.0, m.roughness, m.metallic, 1.0))
		var e: Color = m.emission if m.emission_enabled else Color(0.0, 0.0, 0.0, 1.0)
		emis_img.set_pixel(i, 0, Color(e.r, e.g, e.b, 1.0))
	var tex_a: ImageTexture = ImageTexture.create_from_image(albedo_img)
	var tex_orm: ImageTexture = ImageTexture.create_from_image(orm_img)
	var tex_e: ImageTexture = ImageTexture.create_from_image(emis_img)
	var merged_mat: StandardMaterial3D = (rows[0] as StandardMaterial3D).duplicate() as StandardMaterial3D
	merged_mat.resource_name = "skin_palette_" + String(host.name)
	merged_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	merged_mat.texture_repeat = false
	merged_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	merged_mat.albedo_texture = tex_a
	merged_mat.roughness = 1.0
	merged_mat.roughness_texture = tex_orm
	merged_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	merged_mat.metallic = 1.0
	merged_mat.metallic_texture = tex_orm
	merged_mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	merged_mat.emission_enabled = true
	merged_mat.emission = Color(0.0, 0.0, 0.0, 1.0)
	merged_mat.emission_energy_multiplier = 1.0
	merged_mat.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	merged_mat.emission_texture = tex_e
	var uvs: Array = []
	for i in items.size():
		uvs.append(Vector2((float(item_row[i]) + 0.5) / float(w), 0.5))
	var merged: ArrayMesh = _concat(items, merged_mat, uvs)
	if merged == null:
		report["refused"] = int(report["refused"]) + 1
		return 0
	_spawn_merged(host, merged, items.size())
	for p in parts:
		var old := p as MeshInstance3D
		if is_instance_valid(old):
			old.queue_free()
	report["folded"] = int(report["folded"]) + items.size()
	return 1


static func _concat(items: Array, material: Material, palette_uvs: Array = []) -> ArrayMesh:
	var vtx := PackedVector3Array()
	var nrm := PackedVector3Array()
	var tan := PackedFloat32Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	var idx := PackedInt32Array()
	var nrm_ok: bool = true
	var tan_ok: bool = true
	var uv_ok: bool = true
	var col_ok: bool = true
	var offset: int = 0
	var use_palette: bool = palette_uvs.size() == items.size()
	for ii in items.size():
		var it = items[ii]
		var mi := it[0] as MeshInstance3D
		var arr: Array = mi.mesh.surface_get_arrays(int(it[1]))
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if v.is_empty():
			return null
		var b = arr[Mesh.ARRAY_BONES]
		var w = arr[Mesh.ARRAY_WEIGHTS]
		if b == null or w == null:
			return null
		vtx.append_array(v)
		# Every optional channel is all-or-nothing across the group: a surface that
		# lacks UVs cannot be joined to one that has them under a single material,
		# so the merged surface omits the channel rather than mixing two formats.
		if arr[Mesh.ARRAY_NORMAL] != null and nrm_ok:
			nrm.append_array(arr[Mesh.ARRAY_NORMAL])
		else:
			nrm_ok = false
		if arr[Mesh.ARRAY_TANGENT] != null and tan_ok:
			tan.append_array(arr[Mesh.ARRAY_TANGENT])
		else:
			tan_ok = false
		if use_palette:
			# The palette stage: every vertex of this surface samples its own
			# texel centre, so the surface's drawn albedo / roughness / metallic /
			# emission are the values of the material it replaced.
			var piece_uv := PackedVector2Array()
			piece_uv.resize(v.size())
			piece_uv.fill(palette_uvs[ii])
			uv.append_array(piece_uv)
		elif arr[Mesh.ARRAY_TEX_UV] != null and uv_ok:
			uv.append_array(arr[Mesh.ARRAY_TEX_UV])
		else:
			uv_ok = false
		if arr[Mesh.ARRAY_COLOR] != null and col_ok:
			col.append_array(arr[Mesh.ARRAY_COLOR])
		else:
			col_ok = false
		bones.append_array(b)
		wts.append_array(w)
		var piece_idx = arr[Mesh.ARRAY_INDEX]
		if piece_idx == null:
			for i in v.size():
				idx.append(i + offset)
		elif offset == 0:
			# First piece of the group: its indices already are the merged
			# indices, so copy them in one call instead of a GDScript loop per
			# index (the loop is the one part of the fold that grows with model
			# detail).
			idx.append_array(piece_idx)
		else:
			for i in piece_idx:
				idx.append(int(i) + offset)
		offset += v.size()
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = vtx
	out[Mesh.ARRAY_BONES] = bones
	out[Mesh.ARRAY_WEIGHTS] = wts
	out[Mesh.ARRAY_INDEX] = idx
	if nrm_ok and nrm.size() == vtx.size():
		out[Mesh.ARRAY_NORMAL] = nrm
	if tan_ok and tan.size() == vtx.size() * 4:
		out[Mesh.ARRAY_TANGENT] = tan
	if uv_ok and uv.size() == vtx.size():
		out[Mesh.ARRAY_TEX_UV] = uv
	if col_ok and col.size() == vtx.size():
		out[Mesh.ARRAY_COLOR] = col
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	mesh.surface_set_material(0, material)
	return mesh
