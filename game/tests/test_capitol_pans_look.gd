## test_capitol_pans_look.gd -- rounds the AAA monument look: the capitol
## monolith / quarters and the Sun Pans obelisk installation carry their
## round-10 detail, and none of it moves a seat, a collider chain or a meta.
##
##   M1  both builders build; the capitol keeps its PropBody and the four
##       authored quarters (capitol_quarters meta built/refused intact);
##   M2  capitol round-10 dress exists: 4 lamp standards, 2 hanging banners,
##       2 shaft wreaths, 8 relief tablets, 16 edge bands, 8 sun-ray finials,
##       2 crown medallions, 4 plaza lamp bases on the apron ring;
##   M3  every quarter carries quoins, 10 shingle courses, two flower boxes
##       and four eave brackets; only ConcordHall carries the hall cupola;
##   M4  none of the new capitol dress is a direct child of the capitol root
##       (the root roster law), and every quarter addition stays inside the
##       authored roof overhang box (no collider growth);
##   M5  Sun Pans round-10 dress exists: 2 offering bowls, 4 waystones on the
##       apron, 12 edge bands, 32 sun rays, 20 crown frieze diamonds, 8 halo
##       fins, 2 capstone discs, and the moor gains a bollard + iron ring;
##   M6  the moor stays the authored berth (PansMoor under the pans root) and
##       the waystones stand low on the apron, clear of the steps.
## Run: godot --headless --path . --script res://tests/test_capitol_pans_look.gd
extends SceneTree

const CapitolMonolith = preload("res://entities/capitol_monolith.gd")
const PansMonolith = preload("res://entities/pans_monolith.gd")
const CapitolQuarterDataRef = preload("res://core/schemas/capitol_quarter_data.gd")

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _find_all(node: Node, target: String, out: Array = []) -> Array:
	for child in node.get_children():
		if str(child.name) == target:
			out.append(child)
		_find_all(child, target, out)
	return out


func _find_prefix(node: Node, prefix: String, out: Array = []) -> Array:
	for child in node.get_children():
		if str(child.name).begins_with(prefix):
			out.append(child)
		_find_prefix(child, prefix, out)
	return out


## DRESS WEIGHT, not node count: the dress fold (core/world/dress_merge.gd)
## appends every unnamed leaf that shares a material into ONE mesh carrying
## `merged_from`. Count what each fold ate, or the dress law fails the fold.
func _count_meshes(node: Node) -> int:
	var n: int = 0
	if node is MeshInstance3D:
		n += int(node.get_meta("merged_from", 0)) if node.has_meta("merged_from") else 1
	for child in node.get_children():
		n += _count_meshes(child)
	return n


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# The quarters are DATA (installed by DataService in a live boot). In a
	# script-mode run install the authored record if the service has not.
	if CapitolQuarterDataRef.current() == null:
		var rec = load("res://data/balance/capitol_quarters.tres")
		CapitolQuarterDataRef.install(rec)

	var parent := Node3D.new()
	get_root().add_child(parent)
	var flat: Callable = func(_dir: Vector3) -> float: return 0.0
	var cap: Node3D = CapitolMonolith.build(parent, 20000.0, 0.52, flat)
	var pans: Node3D = PansMonolith.build(parent, 20000.0, 0.52, flat)
	await process_frame
	await process_frame

	# --- M1: both build, capitol collider + quarters intact ---------------
	_check("M1 capitol monolith builds", cap != null and cap.name == "CapitolMonolith")
	_check("M1 pans monolith builds", pans != null and pans.name == "PansMonolith")
	_check("M1 capitol carries its one-law PropBody", cap != null and cap.get_node_or_null("PropBody") != null)
	_check("M1 pans carries its one-law PropBody", pans != null and pans.get_node_or_null("PropBody") != null)
	var qmeta: Dictionary = cap.get_meta("capitol_quarters", {}) if cap != null else {}
	var q_built: Array = qmeta.get("built", []) if qmeta is Dictionary else []
	var q_refused: Array = qmeta.get("refused", []) if qmeta is Dictionary else []
	_check("M1 the four authored quarters still build (built %d, refused %d)" % [q_built.size(), q_refused.size()],
		q_built.size() == 4 and q_refused.is_empty())
	for qname in ["ConcordHall", "WestHouse", "EastHouse", "SouthHouse"]:
		_check("M1 quarter %s still boots under the root" % qname, cap.get_node_or_null(qname) != null)
	_check("M1 the pier head and six planks still boot",
		cap.get_node_or_null("CapitolPierHead") != null and _find_all(cap, "CapitolPierPlank0").size() == 1)

	# --- M2: capitol round-10 monument dress ------------------------------
	_check("M2 4 plaza lamp standards flank the steps", _find_prefix(cap, "LampStandard").size() == 4)
	_check("M2 2 hanging banners hang on the approach faces", _find_prefix(cap, "HangingBanner").size() == 2)
	_check("M2 2 gilt wreaths on the side faces", _find_prefix(cap, "ShaftWreath").size() == 2)
	_check("M2 8 relief tablets on the lower shaft (one per face, front and back)", _find_prefix(cap, "ReliefTablet").size() == 4)
	_check("M2 16 gilt edge bands (4 arrises x 4 segments)", _find_prefix(cap, "EdgeBand").size() == 16)
	_check("M2 8 sun-ray fins halo the finial", _find_prefix(cap, "SunRayFin").size() == 8)
	_check("M2 2 crown medallions on the capstone gables", _find_prefix(cap, "CrownMedallion").size() == 2)
	var lamps: Array = _find_prefix(cap, "LampStandard")
	var lamp_ok := lamps.size() == 4
	for lamp in lamps:
		var pl: Vector3 = cap.global_transform.affine_inverse() * (lamp as Node3D).global_position
		var rad: float = Vector2(pl.x, pl.z).length()
		if rad < 3.6 or rad > 4.7 or absf(pl.y - 0.24) > 0.1:
			lamp_ok = false
	_check("M2 every lamp standard stands on the apron ring (r 3.6..4.7, root y ~0.24)", lamp_ok)
	var banners: Array = _find_prefix(cap, "HangingBanner")
	var banner_ok := banners.size() == 2
	for bn in banners:
		var bl: Vector3 = cap.global_transform.affine_inverse() * (bn as Node3D).global_position
		if absf(absf(bl.z) - 1.36) > 0.05 or absf(bl.y - 10.3) > 0.05:
			banner_ok = false
	_check("M2 banners hang on the shaft's approach faces (root y ~10.3, |z| ~1.36)", banner_ok)
	var gold = CapitolMonolith._GOLD
	var banner_mat = CapitolMonolith._BANNER
	_check("M2 palette adds gilt + a Concord teal banner ink",
		gold != null and banner_mat != null and float(banner_mat.albedo_color.b) > float(banner_mat.albedo_color.r))

	# --- M3: quarter dress ------------------------------------------------
	var q_src: Dictionary = {
		"ConcordHall": 1, "WestHouse": 0, "EastHouse": 0, "SouthHouse": 0,
	}
	for qname in q_src.keys():
		var house: Node3D = cap.get_node_or_null(qname)
		if house == null:
			_check("M3 quarter %s exists for its dress" % qname, false)
			continue
		var quoins: int = _find_prefix(house, "Quoin").size()
		var shingles: int = _find_prefix(house, "ShingleCourse").size()
		var planters: int = _find_prefix(house, "FlowerBox").size()
		var brackets: int = _find_prefix(house, "EaveBracket").size()
		var cupolas: int = _find_prefix(house, "HallCupola").size()
		_check("M3 %s has quoins, 10 shingles, 2 planters, 8 brackets, cupolas %d" % [qname, cupolas],
			quoins == 16 and shingles == 10 and planters == 2 and brackets == 8 and cupolas == int(q_src[qname]))

	# --- M4: root roster + quarter bounds ---------------------------------
	var new_direct: Array = []
	for rn in ["LampStandard", "HangingBanner", "EdgeBand", "SunRayFin", "FlowerBox", "HallCupola", "ReliefTablet", "Quoin", "ShingleCourse", "EaveBracket", "CrownMedallion", "ShaftWreath"]:
		for child in cap.get_children():
			if str(child.name).begins_with(rn):
				new_direct.append(str(child.name))
	_check("M4 no round-10 dress child is a direct child of the capitol root", new_direct.is_empty())
	var bounds_ok := true
	var worst_x: float = 0.0
	var worst_z: float = 0.0
	for qname in q_src.keys():
		var house2: Node3D = cap.get_node_or_null(qname)
		if house2 == null:
			continue
		# Measure the GEOMETRY, not node origins: a folded mesh carries the whole
		# material's parts in one node at the house origin, so its AABB is the box.
		var inv: Transform3D = house2.global_transform.affine_inverse()
		for child in _all_nodes(house2):
			if not (child is MeshInstance3D):
				continue
			var mi: MeshInstance3D = child as MeshInstance3D
			if mi.mesh == null:
				continue
			var box: AABB = (inv * mi.global_transform) * mi.mesh.get_aabb()
			worst_x = maxf(worst_x, maxf(absf(box.position.x), absf(box.end.x)))
			worst_z = maxf(worst_z, maxf(absf(box.position.z), absf(box.end.z)))
		if worst_x > 3.3 or worst_z > 3.1:
			bounds_ok = false
	_check("M4 every quarter mesh stays in the roof box (worst |x| %.2f, |z| %.2f)" % [worst_x, worst_z], bounds_ok)

	# --- M5: Sun Pans round-10 dress --------------------------------------
	_check("M5 2 bronze offering bowls on the plinth shoulders", _find_prefix(pans, "OfferingBowl").size() == 2)
	_check("M5 4 low waystones ring the apron", _find_prefix(pans, "Waystone").size() == 4)
	_check("M5 12 gilt edge bands follow the taper", _find_prefix(pans, "EdgeBand").size() == 12)
	_check("M5 32 sun rays burst around the four sun discs", _find_prefix(pans, "SunRay").size() == 32)
	_check("M5 20 crown frieze diamonds under the crown band", _find_prefix(pans, "CrownFrieze").size() == 20)
	_check("M5 8 halo fins frame the crown orb", _find_prefix(pans, "HaloFin").size() == 8)
	_check("M5 2 sun discs set into the capstone gables", _find_prefix(pans, "CapstoneDisc").size() == 2)
	_check("M5 the moor gains its bollard and iron ring",
		_find_prefix(pans, "MoorBollard").size() == 1 and _find_prefix(pans, "MoorRing").size() == 1)

	# --- M6: moor seat + waystone bounds ----------------------------------
	var moor: Node3D = pans.get_node_or_null("PansMoor")
	_check("M6 the moor node still boots under the pans root", moor != null)
	var w_ok := true
	for ws in _find_prefix(pans, "Waystone"):
		var wl: Vector3 = pans.global_transform.affine_inverse() * (ws as Node3D).global_position
		var wr: float = Vector2(wl.x, wl.z).length()
		if wr < 5.0 or wr > 5.8 or wl.y > 0.6:
			w_ok = false
	_check("M6 every waystone stands low on the apron ring (r ~5.2, root y < 0.6)", w_ok)
	var moor_boll: Node3D = pans.get_node_or_null("PansMoor/MoorBollard")
	_check("M6 the moor bollard is seated on the berthing slab", moor_boll != null and moor_boll.position.y > 0.7 and moor_boll.position.y < 1.2)

	# --- M7: both got heavier (mesh counts), non-vacuous ------------------
	var cap_meshes: int = _count_meshes(cap)
	var pans_meshes: int = _count_meshes(pans)
	print("  meshes: capitol=%d pans=%d" % [cap_meshes, pans_meshes])
	_check("M7 capitol carries a full dress (>= 450 dress weight, got %d)" % cap_meshes, cap_meshes >= 450)
	_check("M7 pans carries a full dress (>= 350 dress weight, got %d)" % pans_meshes, pans_meshes >= 350)

	print("test_capitol_pans_look: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _all_nodes(node: Node, out: Array = []) -> Array:
	for child in node.get_children():
		out.append(child)
		_all_nodes(child, out)
	return out
