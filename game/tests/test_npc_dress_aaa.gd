## test_npc_dress_aaa.gd -- the round-10 NPC dress accent law.
##
##   D1  the cloth family is recognized by its authored material name (skin,
##       hair, beard and leather are never cloth);
##   D2  dress() dyes ONLY the cloth surfaces: hue follows the accent, a
##       `_dark` garment keeps a deeper value of the same hue, the finished
##       material and the source stay untouched, rim stays on;
##   D3  dress() is a no-op with alpha 0 and on a null root, and returns the
##       number of recoloured surfaces;
##   D4  the cache is separate and shared: same cloth + same accent shares one
##       dressed material across two meshes, different accents do not, and
##       finish()'s own cache is not polluted (a plain finish still returns
##       the shared lifted copy);
##   D5  identity -> accent: family is read off the npc id first (shared
##       models: the capital blacksmith inherits the village model but dyes as
##       capitol), the accent is deterministic per id+model, and the real
##       roster gets distinct accents;
##   D6  every shipped NPC GLB has at least one cloth surface, and dressing it
##       recolours every cloth surface while leaving every non-cloth surface
##       (skin, leather, metal, hair...) on its finished material;
##   D7  wiring: NPCEntity._mount_model finishes then dresses the mounted body.
## Run: godot --headless --path . --script res://tests/test_npc_dress_aaa.gd
extends SceneTree

const BodyFinish = preload("res://core/world/body_finish.gd")

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _mat(name: String, col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.albedo_color = col
	return m


func _mesh_node(mats: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for m in mats:
		var box := BoxMesh.new()
		box.size = Vector3(0.2, 0.2, 0.2)
		box.material = m
		var arr: Array = box.get_mesh_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


func _meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_meshes(c, out)


func _run() -> void:
	var NE = load("res://core/entities/npc_entity.gd")

	# ---- D1: cloth classification ------------------------------------------
	var cloth_names: Array = ["m_cloth", "m_c_cloth", "m_t_cloth_dark", "m_robe", "m_robe_dark",
		"m_jerkin", "m_jerkin_dark", "m_coat", "m_coat_dark", "m_tabard", "m_t_linen",
		"m_linen_dark", "m_f_wool", "m_t_canvas", "m_w_cloak", "m_t_hood", "m_t_trouser"]
	var not_cloth: Array = ["m_apron", "m_skin", "m_c_skin", "m_hair", "m_c_hair", "m_beard", "m_g_leather",
		"m_c_leather_light", "m_f_leather", "m_iron", "m_c_brass", "m_t_steel", "m_c_teal",
		"m_wood", "m_t_parchment", "m_h_leaf", "m_soot"]
	var c_ok := true
	for n in cloth_names:
		if not BodyFinish.is_dress_cloth(_mat(n, Color(0.5, 0.5, 0.5))):
			c_ok = false
			print("    not classified cloth: " + str(n))
	var nc_ok := true
	for n in not_cloth:
		if BodyFinish.is_dress_cloth(_mat(n, Color(0.5, 0.5, 0.5))):
			nc_ok = false
			print("    wrongly classified cloth: " + str(n))
	_check("D1 %d garment names are cloth" % cloth_names.size(), c_ok)
	_check("D1 %d skin/leather/metal/prop names are refused" % not_cloth.size(), nc_ok)
	_check("D1 leather and skin are refused even with a cloth-ish suffix",
		not BodyFinish.is_dress_cloth(_mat("m_leather_cloth", Color(0.5, 0.5, 0.5))))

	# ---- D2: dress_mesh only dyes cloth ------------------------------------
	var accent := Color.from_hsv(0.60, 0.55, 0.45, 1.0)  # blue accent
	var src_cloth := _mat("m_c_cloth", Color(0.58, 0.60, 0.63))
	var src_dark := _mat("m_c_cloth_dark", Color(0.48, 0.51, 0.55))
	var src_skin := _mat("m_c_skin", Color(0.79, 0.68, 0.58))
	var src_leather := _mat("m_c_leather", Color(0.53, 0.44, 0.35))
	var src_metal := _mat("m_c_brass", Color(0.75, 0.67, 0.46))
	var mi := _mesh_node([src_cloth, src_dark, src_skin, src_leather, src_metal])
	BodyFinish.finish(mi)
	var fin_cloth: StandardMaterial3D = mi.get_active_material(0) as StandardMaterial3D
	var fin_skin: StandardMaterial3D = mi.get_active_material(2) as StandardMaterial3D
	var fin_leather: StandardMaterial3D = mi.get_active_material(3) as StandardMaterial3D
	var fin_metal: StandardMaterial3D = mi.get_active_material(4) as StandardMaterial3D
	var changed: int = BodyFinish.dress(mi, accent)
	_check("D2 dress recolours the 2 cloth surfaces only (got %d)" % changed, changed == 2)
	var got_cloth: StandardMaterial3D = mi.get_active_material(0) as StandardMaterial3D
	var got_dark: StandardMaterial3D = mi.get_active_material(1) as StandardMaterial3D
	_check("D2 cloth hue follows the accent (%.3f vs %.3f)" % [got_cloth.albedo_color.h, accent.h],
		absf(got_cloth.albedo_color.h - accent.h) < 0.02)
	_check("D2 cloth saturation reads as dyed (%.2f, was %.2f)" % [got_cloth.albedo_color.s, fin_cloth.albedo_color.s],
		got_cloth.albedo_color.s > 0.2 and got_cloth.albedo_color.s > fin_cloth.albedo_color.s)
	_check("D2 the dark garment keeps the same hue and a deeper value (%.2f < %.2f)" % [
			got_dark.albedo_color.v, got_cloth.albedo_color.v],
		absf(got_dark.albedo_color.h - accent.h) < 0.02 and got_dark.albedo_color.v < got_cloth.albedo_color.v)
	_check("D2 skin, leather and metal keep the plain finished material",
		mi.get_active_material(2) == fin_skin and mi.get_active_material(3) == fin_leather
		and mi.get_active_material(4) == fin_metal)
	_check("D2 the finished copy and the source stay untouched (cloth)",
		fin_cloth.albedo_color.is_equal_approx(BodyFinish.lift_albedo(src_cloth.albedo_color))
		and src_cloth.albedo_color.is_equal_approx(Color(0.58, 0.60, 0.63)))
	_check("D2 the dressed copy keeps the rim", got_cloth.rim_enabled and got_cloth.rim > 0.0)

	# ---- D3: no-op guards ---------------------------------------------------
	var mi2 := _mesh_node([src_cloth])
	BodyFinish.finish(mi2)
	var before: Material = mi2.get_active_material(0)
	_check("D3 alpha 0 is a no-op", BodyFinish.dress(mi2, Color(0.5, 0.5, 0.5, 0.0)) == 0
		and mi2.get_active_material(0) == before)
	_check("D3 a null root is a no-op", BodyFinish.dress(null, accent) == 0)
	_check("D3 dress on an empty node returns 0", BodyFinish.dress(Node3D.new(), accent) == 0)

	# ---- D4: cache separation and sharing -----------------------------------
	var mi_a := _mesh_node([src_cloth])
	var mi_b := _mesh_node([src_cloth])
	BodyFinish.finish(mi_a)
	BodyFinish.finish(mi_b)
	BodyFinish.dress(mi_a, accent)
	BodyFinish.dress(mi_b, accent)
	_check("D4 two meshes with the same accent share one dressed material",
		mi_a.get_active_material(0) == mi_b.get_active_material(0))
	var accent2 := Color.from_hsv(0.05, 0.5, 0.5, 1.0)
	BodyFinish.dress(mi_b, accent2)
	_check("D4 a different accent mints a different dressed material",
		mi_b.get_active_material(0) != mi_a.get_active_material(0))
	_check("D4 the red accent's hue is on the second mesh (%.3f)" % (mi_b.get_active_material(0) as StandardMaterial3D).albedo_color.h,
		absf((mi_b.get_active_material(0) as StandardMaterial3D).albedo_color.h - accent2.h) < 0.02)
	var mi_c := _mesh_node([src_cloth])
	BodyFinish.finish(mi_c)
	_check("D4 finish() still returns the shared lifted copy (cache not polluted)",
		mi_c.get_active_material(0) == fin_cloth)

	# ---- D5: identity -> accent --------------------------------------------
	_check("D5 a village id maps to the village family",
		NE.dress_family("npc_banker_village", "npc_banker_village") == "village")
	_check("D5 the shared village model under a capital id dyes as capitol",
		NE.dress_family("npc_blacksmith_capital", "npc_blacksmith_village") == "capitol")
	_check("D5 a travel id (ferryman / warden / herald) maps to travel",
		NE.dress_family("npc_ferryman_sundered", "npc_ferryman_sundered") == "travel"
		and NE.dress_family("npc_deep_warden", "npc_deep_warden") == "travel"
		and NE.dress_family("npc_concord_herald", "npc_concord_herald") == "travel")
	var roster: Array = [
		["npc_blacksmith_village", "npc_blacksmith_village"],
		["npc_banker_village", "npc_banker_village"],
		["npc_herbalist_village", "npc_herbalist_village"],
		["npc_village_elder", "npc_village_elder"],
		["npc_skill_academy_village", "npc_academy_trainer"],
		["npc_banker_capital", "npc_banker_capital"],
		["npc_merchant_capital", "npc_merchant_capital"],
		["npc_armory_capital", "npc_armory_capital"],
		["npc_elder_capital", "npc_elder_capital"],
		["npc_concord_herald", "npc_concord_herald"],
		["npc_guard_village", "npc_guard_village"],
		["npc_ferryman_sundered", "npc_ferryman_sundered"],
		["npc_tidewright_fenwick", "npc_tidewright_fenwick"],
		["npc_deep_warden", "npc_deep_warden"],
		["npc_merchant_general", "npc_merchant_general"],
		["npc_jeweler_haven", "npc_jeweler_haven"],
		["npc_salvor_wreck", "npc_salvor_wreck"],
		["npc_black_market_fixer", "npc_black_market_fixer"],
	]
	var all_det := true
	var all_sane := true
	var hues: Array = []
	for pair in roster:
		var a: Color = NE.dress_accent(pair[0], pair[1])
		if not a.is_equal_approx(NE.dress_accent(pair[0], pair[1])):
			all_det = false
		if a.s < 0.12 or a.v < 0.18 or a.v > 0.9:
			all_sane = false
		hues.append(snappedf(a.h, 0.01))
	_check("D5 every roster accent is deterministic", all_det)
	_check("D5 every roster accent is a real dye (s/v in range)", all_sane)
	var unique_hues: Dictionary = {}
	for hval in hues:
		unique_hues[hval] = true
	_check("D5 the roster spans many distinct hues (%d of %d)" % [unique_hues.size(), roster.size()],
		unique_hues.size() >= 6)
	var v_accent: Color = NE.dress_accent("npc_banker_village", "npc_banker_village")
	_check("D5 village and capitol accents differ (%.2f vs %.2f)" % [
			v_accent.h, NE.dress_accent("npc_banker_capital", "npc_banker_capital").h],
		not v_accent.is_equal_approx(NE.dress_accent("npc_banker_capital", "npc_banker_capital")))

	# ---- D6: every shipped NPC GLB dresses --------------------------------
	var dir := DirAccess.open("res://data/models/npcs")
	var glbs: Array = []
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".glb"):
				glbs.append(f)
	glbs.sort()
	var covered: int = 0
	var cloth_total: int = 0
	var noncloth_kept: bool = true
	var cloth_dyed: bool = true
	var real_accent: Color = Color.from_hsv(0.62, 0.52, 0.42, 1.0)
	for f in glbs:
		var packed := load("res://data/models/npcs/" + f) as PackedScene
		if packed == null:
			continue
		var inst: Node = packed.instantiate()
		BodyFinish.finish(inst)
		var nodes: Array = []
		_meshes(inst, nodes)
		var cloth_faces: int = 0
		var plain: Array = []
		for mi_n in nodes:
			var m: MeshInstance3D = mi_n as MeshInstance3D
			for i in range(m.mesh.get_surface_count()):
				var orig: Material = m.mesh.surface_get_material(i)
				if orig == null:
					orig = m.get_active_material(i)
				if orig is StandardMaterial3D and BodyFinish.is_dress_cloth(orig as StandardMaterial3D):
					cloth_faces += 1
				else:
					plain.append([m, i, m.get_active_material(i)])
		var dressed_count: int = BodyFinish.dress(inst, real_accent)
		if cloth_faces > 0 and dressed_count == cloth_faces:
			covered += 1
		elif cloth_faces == 0:
			print("    no cloth material in " + str(f))
		else:
			print("    cloth mismatch in %s: faces=%d dressed=%d" % [str(f), cloth_faces, dressed_count])
		cloth_total += cloth_faces
		for row in plain:
			var mm: MeshInstance3D = row[0] as MeshInstance3D
			if mm.get_active_material(int(row[1])) != row[2]:
				noncloth_kept = false
				print("    non-cloth surface changed in %s/%d" % [str(f), int(row[1])])
		for mi_n in nodes:
			var m2: MeshInstance3D = mi_n as MeshInstance3D
			for i in range(m2.mesh.get_surface_count()):
				var orig2: Material = m2.mesh.surface_get_material(i)
				if orig2 == null:
					orig2 = m2.get_active_material(i)
				if orig2 is StandardMaterial3D and BodyFinish.is_dress_cloth(orig2 as StandardMaterial3D):
					var got: StandardMaterial3D = m2.get_active_material(i) as StandardMaterial3D
					var expect_dark: bool = (orig2 as StandardMaterial3D).resource_name.to_lower().contains("dark")
					if got == null or absf(got.albedo_color.h - real_accent.h) > 0.02 \
							or (expect_dark and got.albedo_color.v >= 0.95):
						cloth_dyed = false
						print("    cloth not dyed in %s/%d" % [str(f), i])
		inst.free()
	_check("D6 every shipped NPC GLB (%d) has cloth and dresses all of it (%d cloth surfaces)" % [
			glbs.size(), cloth_total], glbs.size() > 10 and covered == glbs.size())
	_check("D6 every non-cloth surface keeps its finished material", noncloth_kept)
	_check("D6 every cloth surface takes the accent hue", cloth_dyed)

	# ---- D7: wiring ---------------------------------------------------------
	var src: String = FileAccess.get_file_as_string("res://core/entities/npc_entity.gd")
	var fi: int = src.find("BodyFinish.finish(inst)")
	var di: int = src.find("BodyFinish.dress(inst, accent)")
	_check("D7 NPCEntity finishes the mounted body and then dresses it",
		fi >= 0 and di > fi and src.contains("dress_accent(str(npc_data.id)"))

	print("test_npc_dress_aaa: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
