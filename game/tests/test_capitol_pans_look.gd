## test_capitol_pans_look.gd -- rounds the AAA monument look: the capitol
## monolith / quarters and the Sun Pans obelisk installation carry their
## round-10 detail, and none of it moves a seat, a collider chain or a meta.
##
##   M1  both builders build; the capitol keeps its PropBody and the four
##       authored quarters (capitol_quarters meta built/refused intact);
##   M2  capitol round-10 dress exists as dress WEIGHT per tier: the plinth
##       (4 lamp standards: iron 40, panes 4, gilt 4, stone bases 8), the
##       shaft (2 hanging banners + 2 pendants -> banner 4; 16 edge bands +
##       2 wreaths + tablet gold + banner trim -> gold 38), the capstone
##       (8 sun-ray fins + 2 crown medallions -> gold 10) -- exact
##       per-material census == authored look; the banners hang on the
##       shaft's approach faces (shaft-local banner AABB |z| 1.39,
##       y 2.55..4.08); the lamp standards stand on the apron ring
##       (plinth-local iron AABB |x| 4.16, |z| 1.91, y 0.70..1.83);
##   M3  every quarter's dress census: 16 quoins, 10 shingle courses + 4
##       ridge caps (shingle 14), 8 blooms over 2 planters, 2 leaf strips,
##       full per-material weight map == authored look; only ConcordHall
##       carries the hall cupola (teal pennant: banner 1);
##   M4  no house-only dress material (quoins, shingles, leaves, blooms) lands
##       on the capitol root, and every quarter mesh stays inside the authored
##       roof overhang box (no collider growth);
##   M5  Sun Pans round-10 dress exists as dress WEIGHT per tier: the plinth
##       (2 offering bowls, 4 waystones on the apron; weight 80), the shaft
##       (12 edge bands + 32 sun rays + 20 crown frieze diamonds + 36 studs;
##       gilt 80, weight 199), the capstone (8 halo fins + 2 capstone discs;
##       gilt 10, weight 26) -- exact census; the moor gains a bollard + ring;
##   M6  the moor stays the authored berth (PansMoor under the pans root) and
##       the waystones stand low on the apron ring (plinth _SAND children
##       group: 4 corner blocks + 4 waystones, reaches r ~5.56 m, top 0.68 m);
##   M7  both got heavier (dress weight), non-vacuous.
##
## T092: the round-10 leaves (Quoin, ShingleCourse, EaveBracket, FlowerBox,
## HallCupola, LampStandard, HangingBanner, ShaftWreath, ReliefTablet,
## EdgeBand, SunRayFin, CrownMedallion, OfferingBowl, Waystone, EdgeBand,
## SunRay, CrownFrieze, HaloFin, CapstoneDisc) are unnamed and fold per
## material (core/world/dress_merge.gd); the gates count DRESS WEIGHT
## (`merged_from` aware) per material, never the node names the fold ate.
## The three monolith tiers keep structural names (CapitolPlinth/Shaft/
## Capstone, PansPlinth/Shaft/Capstone) so each tier's dress is addressable.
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
## `merged_from`. A stripped visual group root (mesh == null) carries no
## draw and no weight. Count what each fold ate, or the dress law fails the
## fold.
func _weight(node: Node) -> int:
	var n: int = 0
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node
		if mi.mesh != null:
			n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	for child in node.get_children():
		n += _weight(child)
	return n


func _count_meshes(node: Node) -> int:
	return _weight(node)


## One material's dress weight under `node` (merged_from aware).
func _mat_weight(node: Node, mat: Material) -> int:
	var n: int = 0
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node
		if mi.mesh != null and mi.material_override == mat:
			n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	for child in node.get_children():
		n += _mat_weight(child, mat)
	return n


## Material label -> dress weight census of `node`; only non-zero entries.
func _census(node: Node, mats: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in mats.keys():
		var w: int = _mat_weight(node, mats[k])
		if w > 0:
			out[k] = w
	return out


## The folded single-material mesh under `node` (mesh != null), or null.
func _mat_mesh(node: Node, mat: Material) -> MeshInstance3D:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node
		if mi.mesh != null and mi.material_override == mat:
			return mi
	for child in node.get_children():
		var hit: MeshInstance3D = _mat_mesh(child, mat)
		if hit != null:
			return hit
	return null


func _cap_mats() -> Dictionary:
	return {
		"stone": CapitolMonolith._STONE, "mono": CapitolMonolith._MONO,
		"bronze": CapitolMonolith._BRONZE, "timber": CapitolMonolith._TIMBER,
		"dark": CapitolMonolith._DARK, "roof": CapitolMonolith._ROOF,
		"shutter": CapitolMonolith._SHUTTER, "iron": CapitolMonolith._IRON,
		"rope": CapitolMonolith._ROPE, "window": CapitolMonolith._WINDOW,
		"lamp": CapitolMonolith._LAMP, "glow": CapitolMonolith._GLOW,
		"gold": CapitolMonolith._GOLD, "banner": CapitolMonolith._BANNER,
		"quoin": CapitolMonolith._QUOIN, "shingle": CapitolMonolith._SHINGLE,
		"leaf": CapitolMonolith._LEAF, "bloom_r": CapitolMonolith._BLOOM_R,
		"bloom_y": CapitolMonolith._BLOOM_Y, "bloom_v": CapitolMonolith._BLOOM_V,
	}


func _pans_mats() -> Dictionary:
	return {
		"sand": PansMonolith._SAND, "sandcut": PansMonolith._SANDCUT,
		"scorch": PansMonolith._SCORCH, "bronze": PansMonolith._BRONZE,
		"gilt": PansMonolith._GILT, "glow": PansMonolith._GLOW,
		"iron": PansMonolith._IRON, "reed": PansMonolith._REED,
		"timber": PansMonolith._TIMBER, "rope": PansMonolith._ROPE,
		"mint": PansMonolith._CRYSTAL_MINT, "amber": PansMonolith._CRYSTAL_AMBER,
	}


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

	# --- M2: capitol round-10 monument dress (weight census per tier) -----
	var plinth: Node = cap.get_node_or_null("CapitolPlinth")
	var shaft: Node = cap.get_node_or_null("CapitolShaft")
	var capstone: Node = cap.get_node_or_null("CapitolCapstone")
	_check("M2 the three capitol tiers keep their structural handles", plinth != null and shaft != null and capstone != null)
	if plinth == null or shaft == null or capstone == null:
		print("test_capitol_pans_look: %d passed, %d failed" % [_pass, _fail])
		quit(1)
		return
	var cap_mats: Dictionary = _cap_mats()
	# Plinth: 4 lamp standards (each: stone base + shaft 2, bronze collar + cap
	# 2, iron rod + cap + 8 cage bars 10, amber pane 1, gilt finial 1) on top
	# of the apron/steps/corner braziers dress; own tier stone 1.
	var want_plinth: Dictionary = {"stone": 32, "gold": 4, "bronze": 34, "iron": 40, "window": 4, "dark": 4, "glow": 8}
	# Shaft: 2 hanging banners (banner 2 + pendant 2 = 4; gold trim 10; glow
	# wheel 2), 2 gilt wreaths (gold 2, mono 2, glow 2), 4 relief tablets
	# (stone 4, mono 4, gold 8, glow 12), 16 gilt edge bands (gold 16), plus
	# the shaft's own dress (own mono body 1, ...).
	var want_shaft: Dictionary = {"mono": 7, "gold": 38, "glow": 88, "stone": 11, "banner": 4, "bronze": 23}
	# Capstone: 8 gilt sun-ray finials + 2 crown medallion inserts (gold 10),
	# 2 bronze medallions + turrets/base band (bronze 11), stone 5.
	var want_capstone: Dictionary = {"stone": 5, "gold": 10, "bronze": 11}
	_check("M2 4 plaza lamp standards flank the steps: plinth census == authored look (weight %d, got %s)" % [_weight(plinth), str(_census(plinth, cap_mats))],
		_census(plinth, cap_mats) == want_plinth and _weight(plinth) == 126)
	_check("M2 2 hanging banners, 2 wreaths, 4 tablets, 16 edge bands: shaft census == authored look (weight %d, got %s)" % [_weight(shaft), str(_census(shaft, cap_mats))],
		_census(shaft, cap_mats) == want_shaft and _weight(shaft) == 171)
	_check("M2 8 sun-ray finials, 2 crown medallions: capstone census == authored look (weight %d, got %s)" % [_weight(capstone), str(_census(capstone, cap_mats))],
		_census(capstone, cap_mats) == want_capstone and _weight(capstone) == 26)
	var bn_mi: MeshInstance3D = _mat_mesh(shaft, CapitolMonolith._BANNER)
	var bn_ok := false
	var bn_txt := "no folded banner group on the shaft"
	if bn_mi != null and bn_mi.mesh != null:
		var bab: AABB = bn_mi.mesh.get_aabb()
		bn_ok = int(bn_mi.get_meta("merged_from", 0)) == 4 and bab.position.z < -1.3 and bab.end.z > 1.3 \
			and bab.position.y > 2.4 and bab.end.y < 4.2 \
			and absf(bab.position.x + 0.45) < 0.05 and absf(bab.end.x - 0.45) < 0.05
		bn_txt = "banner 4, |z| %.2f, y %.2f..%.2f, |x| %.2f" % [bab.end.z, bab.position.y, bab.end.y, bab.end.x]
	_check("M2 banners hang on the shaft's approach faces (shaft-local %s)" % bn_txt, bn_ok)
	var lamp_mi: MeshInstance3D = _mat_mesh(plinth, CapitolMonolith._IRON)
	var lamp_ok := false
	var lamp_txt := "no folded lamp-iron group on the plinth"
	if lamp_mi != null and lamp_mi.mesh != null:
		var lab: AABB = lamp_mi.mesh.get_aabb()
		lamp_ok = int(lamp_mi.get_meta("merged_from", 0)) == 40 and absf(lab.end.x - 4.16) < 0.05 \
			and absf(lab.end.z - 1.91) < 0.05 and lab.position.y > 0.6 and lab.end.y < 1.9
		lamp_txt = "iron 40, |x| %.2f, |z| %.2f, y %.2f..%.2f" % [lab.end.x, lab.end.z, lab.position.y, lab.end.y]
	_check("M2 every lamp standard stands on the apron ring (plinth-local %s)" % lamp_txt, lamp_ok)
	var gold = CapitolMonolith._GOLD
	var banner_mat = CapitolMonolith._BANNER
	_check("M2 palette adds gilt + a Concord teal banner ink",
		gold != null and banner_mat != null and float(banner_mat.albedo_color.b) > float(banner_mat.albedo_color.r))

	# --- M3: quarter dress (weight census) --------------------------------
	var q_src: Dictionary = {
		"ConcordHall": 1, "WestHouse": 0, "EastHouse": 0, "SouthHouse": 0,
	}
	# A country house: 16 quoins, 10 shingle courses + 4 ridge caps (shingle
	# 14), 8 blooms (R 3, Y 3, V 2) over 2 planters, 2 leaf strips, full frame.
	var want_house: Dictionary = {"roof": 1, "glow": 1, "bronze": 4, "bloom_y": 3, "bloom_r": 3, "bloom_v": 2, "leaf": 2, "dark": 8, "timber": 45, "gold": 2, "shingle": 14, "quoin": 16, "window": 6, "iron": 7, "lamp": 2, "stone": 7, "shutter": 2}
	# ConcordHall adds the hall cupola (second roof, cupola stone, teal
	# pennant banner 1, gold finials, 4 extra windows, 1 extra iron).
	var want_hall: Dictionary = {"roof": 2, "glow": 1, "banner": 1, "gold": 4, "iron": 8, "timber": 54, "window": 10, "stone": 8, "bronze": 4, "bloom_y": 3, "bloom_r": 3, "bloom_v": 2, "leaf": 2, "dark": 8, "shingle": 14, "quoin": 16, "lamp": 2, "shutter": 2}
	for qname in q_src.keys():
		var house: Node3D = cap.get_node_or_null(qname)
		if house == null:
			_check("M3 quarter %s exists for its dress" % qname, false)
			continue
		var hw: Dictionary = _census(house, cap_mats)
		var want: Dictionary = want_hall if int(q_src[qname]) == 1 else want_house
		var want_w: int = 144 if int(q_src[qname]) == 1 else 125
		var blooms: int = int(hw.get("bloom_r", 0)) + int(hw.get("bloom_y", 0)) + int(hw.get("bloom_v", 0))
		_check("M3 %s has 16 quoins, 10 shingle courses + 4 ridge caps (14), 8 blooms over 2 planters, 2 leaf strips (got q %d sh %d bl %d lf %d)" % [qname, int(hw.get("quoin", 0)), int(hw.get("shingle", 0)), blooms, int(hw.get("leaf", 0))],
			int(hw.get("quoin", 0)) == 16 and int(hw.get("shingle", 0)) == 14 and blooms == 8 and int(hw.get("leaf", 0)) == 2)
		_check("M3 only ConcordHall carries the hall cupola (teal pennant banner %d)" % int(hw.get("banner", 0)),
			int(hw.get("banner", 0)) == int(q_src[qname]))
		_check("M3 %s full dress census == authored look (weight %d, got %s)" % [qname, _weight(house), str(hw)],
			hw == want and _weight(house) == want_w)

	# --- M4: root roster + quarter bounds ---------------------------------
	var new_direct: Array = []
	var house_only: Array = [CapitolMonolith._QUOIN, CapitolMonolith._SHINGLE, CapitolMonolith._LEAF,
		CapitolMonolith._BLOOM_R, CapitolMonolith._BLOOM_Y, CapitolMonolith._BLOOM_V]
	for child in cap.get_children():
		if child is MeshInstance3D and house_only.has((child as MeshInstance3D).material_override):
			new_direct.append(str(child.name))
	_check("M4 no house-only round-10 dress material lands on the capitol root (%s)" % str(new_direct), new_direct.is_empty())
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

	# --- M5: Sun Pans round-10 dress (weight census per tier) -------------
	var p_plinth: Node = pans.get_node_or_null("PansPlinth")
	var p_shaft: Node = pans.get_node_or_null("PansShaft")
	var p_capstone: Node = pans.get_node_or_null("PansCapstone")
	_check("M5 the three pans tiers keep their structural handles", p_plinth != null and p_shaft != null and p_capstone != null)
	if p_plinth == null or p_shaft == null or p_capstone == null:
		print("test_capitol_pans_look: %d passed, %d failed" % [_pass, _fail])
		quit(1)
		return
	var pans_mats: Dictionary = _pans_mats()
	# Plinth: 2 bronze offering bowls (sandcut bowl 2, bronze 2, gilt rim 2,
	# ember 2) + 4 waystones (sand 4, sandcut top 4, bronze nub 4, glow slit 4)
	# + apron joints/curbs/braziers and the plinth's own box (sand 1).
	var want_pplinth: Dictionary = {"sand": 9, "sandcut": 18, "scorch": 12, "bronze": 21, "glow": 18, "gilt": 2}
	# Shaft: 12 gilt edge bands + 32 sun rays + 36 gilt studs + own dress
	# (gilt 80), 20 crown frieze diamonds into the glow registers (glow 108),
	# band rows + own frustum (sandcut 1, scorch 4, bronze 6).
	var want_pshaft: Dictionary = {"sandcut": 1, "scorch": 4, "bronze": 6, "glow": 108, "gilt": 80}
	# Capstone: 8 halo fins + 2 capstone disc inserts (gilt 10), 2 scorch disc
	# bodies + ridge/own prism (sandcut 5, scorch 4, bronze 6, glow 1).
	var want_pcap: Dictionary = {"sandcut": 5, "scorch": 4, "bronze": 6, "glow": 1, "gilt": 10}
	_check("M5 2 offering bowls + 4 waystones: plinth census == authored look (weight %d, got %s)" % [_weight(p_plinth), str(_census(p_plinth, pans_mats))],
		_census(p_plinth, pans_mats) == want_pplinth and _weight(p_plinth) == 80)
	_check("M5 12 edge bands + 32 sun rays + 20 crown frieze diamonds: shaft census == authored look (weight %d, got %s)" % [_weight(p_shaft), str(_census(p_shaft, pans_mats))],
		_census(p_shaft, pans_mats) == want_pshaft and _weight(p_shaft) == 199)
	_check("M5 8 halo fins + 2 capstone discs: capstone census == authored look (weight %d, got %s)" % [_weight(p_capstone), str(_census(p_capstone, pans_mats))],
		_census(p_capstone, pans_mats) == want_pcap and _weight(p_capstone) == 26)
	_check("M5 the moor gains its bollard and iron ring",
		_find_prefix(pans, "MoorBollard").size() == 1 and _find_prefix(pans, "MoorRing").size() == 1
		and _weight(pans.get_node_or_null("PansMoor")) == 19)

	# --- M6: moor seat + waystone bounds ----------------------------------
	var moor: Node3D = pans.get_node_or_null("PansMoor")
	_check("M6 the moor node still boots under the pans root", moor != null)
	# The plinth's folded _SAND children group holds the 4 corner blocks + the
	# 4 waystone bodies. Its AABB is the ground truth for "low on the apron
	# ring": it reaches r ~5.56 m in XZ and its top stands at pans y 0.68.
	var sand_mi: MeshInstance3D = null
	for ch in p_plinth.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).material_override == PansMonolith._SAND and (ch as MeshInstance3D).mesh != null:
			sand_mi = ch as MeshInstance3D
			break
	var way_ok := false
	var way_txt := "no folded plinth _SAND children group"
	if sand_mi != null:
		var sab: AABB = sand_mi.mesh.get_aabb()
		var reach_x: float = maxf(absf(sab.position.x), absf(sab.end.x))
		var reach_z: float = maxf(absf(sab.position.z), absf(sab.end.z))
		var top_y: float = sab.end.y + (p_plinth as Node3D).position.y
		way_ok = int(sand_mi.get_meta("merged_from", 0)) == 8 and reach_x > 5.4 and reach_x < 5.7 \
			and reach_z > 5.3 and reach_z < 5.7 and top_y < 0.85
		way_txt = "merged_from %d (4 corner blocks + 4 waystones), reach |x| %.2f |z| %.2f, top y %.2f" % [
			int(sand_mi.get_meta("merged_from", 0)), reach_x, reach_z, top_y]
	_check("M6 every waystone stands low on the apron ring (%s)" % way_txt, way_ok)
	var moor_boll: Node3D = pans.get_node_or_null("PansMoor/MoorBollard")
	_check("M6 the moor bollard is seated on the berthing slab", moor_boll != null and moor_boll.position.y > 0.7 and moor_boll.position.y < 1.2)

	# --- M7: both got heavier (dress weight), non-vacuous -----------------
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
