## test_pans_atoll_round12.gd -- the Sun Pans atoll dress (round 12): salt-pan
## crystals, a broken colonnade, wind-worn boundary stakes, dry reed clumps,
## inset bronze glyph plaques and brazier glow points around the obelisk.
##
##   A1  the dress root builds under the pans root and every piece stands on
##       the pan ring outside the apron slab (radius 6.2..14.0 m, root y 0);
##   A2  salt crystals: 12 clusters / 60 faceted shards (dress weight: mint +
##       amber glassy materials), shard side faces wound/normal-ed outward;
##   A3  colonnade ruins: 6 pillars (2 intact with capital, 4 broken with a
##       breach), 5 fallen drums, 2 lintel fragments (one high, one fallen);
##   A4  wind stakes: 8 stakes, each with a tattered banner of 3 streamers
##       (weight per material: 2 scorch strips + 1 timber strip + crossbar);
##   A5  dry reeds: 10 clumps of 6 blades each (weight 6), low on the pan;
##   A6  glyph plaques: 2 rows of 4, bronze face, gilt frame, 4 glow bars;
##   A7  braziers: 3 points spaced around the ring, each with an emissive
##       ember, bronze bowl, gilt ring, stone base/column and 3 iron prongs;
##   A8  every sibling name is unique, determinism across two builds (same
##       names, positions and vertex totals), materials sane, and the
##       round-10 dress pinned as an exact per-material weight census on the
##       three structural nodes (PansPlinth, PansShaft, PansCapstone).
##
## The atoll dress leaves are unnamed and fold per material (DressMerge);
## every count here is DRESS WEIGHT (`merged_from`), never node count.
## Run: godot --headless --path . --script res://tests/test_pans_atoll_round12.gd
extends SceneTree

const PansMonolith = preload("res://entities/pans_monolith.gd")

## Round-10 dress census per structural node, pinned by material weight (the
## fold packs every unnamed leaf into its material's draw and `merged_from`
## keeps the count; see core/world/dress_merge.gd). PLINTH: plinth body + skirt
## + curbs + corner braziers + 2 offering bowls + 4 waystones. SHAFT: shaft
## frustum + band rows + ember glyph registers + sun discs + 12 edge bands +
## 32 sun rays + 20 crown frieze diamonds + 36 gilt studs. CAPSTONE: capstone
## prism + ridge + corner spires + orb + 8 halo fins + 2 capstone discs.
const PLAN_PLINTH: Dictionary = {"_SAND": 9, "_SANDCUT": 18, "_SCORCH": 12, "_BRONZE": 21, "_GLOW": 18, "_GILT": 2}
const PLAN_SHAFT: Dictionary = {"_SANDCUT": 1, "_SCORCH": 4, "_BRONZE": 6, "_GLOW": 108, "_GILT": 80}
const PLAN_CAPSTONE: Dictionary = {"_SANDCUT": 5, "_SCORCH": 4, "_BRONZE": 6, "_GLOW": 1, "_GILT": 10}

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _find_prefix(node: Node, prefix: String, out: Array = []) -> Array:
	for child in node.get_children():
		if str(child.name).begins_with(prefix):
			out.append(child)
		_find_prefix(child, prefix, out)
	return out


func _find_exact(node: Node, target: String, out: Array = []) -> Array:
	for child in node.get_children():
		if str(child.name) == target:
			out.append(child)
		_find_exact(child, target, out)
	return out


func _count_meshes(node: Node) -> int:
	var n: int = 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		n += _count_meshes(child)
	return n


## DRESS WEIGHT, not node count: the dress fold (core/world/dress_merge.gd)
## appends every unnamed leaf that shares a material into ONE mesh carrying
## `merged_from`. Count what each fold ate, or the dress law fails the fold.
## A stripped visual group root (mesh == null) carries no draw and no weight.
func _weight_meshes(node: Node) -> int:
	var n: int = 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		n += int(node.get_meta("merged_from", 0)) if node.has_meta("merged_from") else 1
	for child in node.get_children():
		n += _weight_meshes(child)
	return n


## Dress weight per material: MeshInstance3D leaves carrying `mat`.
func _mat_weight(node: Node, mat: Material) -> int:
	var n: int = 0
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.material_override == mat:
			n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	for child in node.get_children():
		n += _mat_weight(child, mat)
	return n


## The mesh node under `node` carrying `mat` (merged or single), or null.
func _mat_mesh(node: Node, mat: Material) -> MeshInstance3D:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.material_override == mat:
			return mi
	for child in node.get_children():
		var hit: MeshInstance3D = _mat_mesh(child, mat)
		if hit != null:
			return hit
	return null


## Material -> dress weight map (only non-zero entries; keys with weight 0 are
## absent, so a pinned constant also asserts that material is NOT present).
func _mat_map(node: Node, mats: Dictionary) -> Dictionary:
	var d: Dictionary = {}
	for key in mats.keys():
		var w: int = _mat_weight(node, mats[key])
		if w > 0:
			d[key] = w
	return d


func _all_nodes(node: Node, out: Array = []) -> Array:
	for child in node.get_children():
		out.append(child)
		_all_nodes(child, out)
	return out


func _verts_of(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var total: int = 0
	if mesh is ArrayMesh:
		var am: ArrayMesh = mesh
		for s in range(am.get_surface_count()):
			var arr: Array = am.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			total += v.size()
		return total
	if mesh is PrimitiveMesh:
		var d: Array = (mesh as PrimitiveMesh).get_mesh_arrays()
		var pv: PackedVector3Array = d[Mesh.ARRAY_VERTEX]
		total = pv.size()
	return total


func _dress_signature(pans: Node3D) -> Dictionary:
	var dress: Node3D = pans.get_node_or_null("PansAtollDress")
	if dress == null:
		return {"names": [], "verts": 0, "pos_sum": Vector3.ZERO, "meshes": 0}
	var names: Array = []
	var pos_sum := Vector3.ZERO
	var verts: int = 0
	var meshes: int = 0
	var stack: Array = [dress]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		# Auto-named leaves carry instance ids (not comparable across builds);
		# the deterministic content is the handle names, the fold outputs
		# (MergedDressN), the vertex total and the position sum.
		if not str(node.name).begins_with("@"):
			names.append(str(node.name))
		if node is Node3D:
			var n3: Node3D = node
			pos_sum += n3.position
			if node is MeshInstance3D:
				meshes += 1
				verts += _verts_of((node as MeshInstance3D).mesh)
		for child in node.get_children():
			stack.append(child)
	return {"names": names, "verts": verts, "pos_sum": pos_sum, "meshes": meshes}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var parent := Node3D.new()
	get_root().add_child(parent)
	var flat: Callable = func(_dir: Vector3) -> float: return 0.0
	var pans: Node3D = PansMonolith.build(parent, 20000.0, 0.52, flat)
	await process_frame
	await process_frame

	var dress: Node3D = pans.get_node_or_null("PansAtollDress")
	_check("A1 PansAtollDress builds under the pans root", dress != null and dress.get_parent() == pans)

	# --- A1: placement on the pan ring, clear of the apron slab -----------
	if dress != null:
		var ring_ok := true
		var r_min: float = 999.0
		var r_max: float = 0.0
		for n in _all_nodes(dress):
			if not (n is MeshInstance3D):
				continue
			var loc: Vector3 = pans.global_transform.affine_inverse() * (n as Node3D).global_position
			var rad: float = Vector2(loc.x, loc.z).length()
			r_min = minf(r_min, rad)
			r_max = maxf(r_max, rad)
			if rad < 5.9 or rad > 14.5:
				ring_ok = false
		_check("A1 every dress mesh stands on the pan ring outside the apron slab (r %.2f..%.2f m)" % [r_min, r_max],
			ring_ok and r_min >= 5.9)
		var groups_ok := true
		for gname in ["SaltCrystals", "ColonnadeRuins", "WindStakes", "DryReeds", "GlyphPlaques", "BrazierPoints"]:
			if dress.get_node_or_null(gname) == null:
				groups_ok = false
		_check("A1 all six dress groups are present", groups_ok)

	# --- A2: salt-pan crystals --------------------------------------------
	var crystals: Node = dress.get_node_or_null("SaltCrystals") if dress != null else null
	var clusters: Array = _find_prefix(crystals, "SaltCrystal") if crystals != null else []
	_check("A2 12 salt crystal clusters ring the pan (got %d)" % clusters.size(), clusters.size() == 12)
	var shard_total: int = 0
	var shard_counts_ok := true
	var mint_n: int = 0
	var amber_n: int = 0
	for c in clusters:
		# Shard leaves fold per material inside their cluster: count the weight.
		var mw: int = _mat_weight(c, PansMonolith._CRYSTAL_MINT)
		var aw: int = _mat_weight(c, PansMonolith._CRYSTAL_AMBER)
		var sh: int = mw + aw
		shard_total += sh
		mint_n += mw
		amber_n += aw
		if sh < 4 or sh > 6 or _weight_meshes(c) != sh:
			shard_counts_ok = false
	_check("A2 60 faceted shards across the clusters (4..6 each, weight %d)" % shard_total,
		shard_total == 60 and shard_counts_ok)
	_check("A2 both crystal tints are placed (mint %d, amber %d)" % [mint_n, amber_n],
		mint_n > 0 and amber_n > 0 and mint_n + amber_n == shard_total)
	var mint: StandardMaterial3D = PansMonolith._CRYSTAL_MINT
	var amber: StandardMaterial3D = PansMonolith._CRYSTAL_AMBER
	_check("A2 crystal palette is glassy (mint g>r, amber r>b, roughness < 0.4, emissive)",
		mint != null and amber != null and mint != amber
		and mint.albedo_color.g > mint.albedo_color.r
		and amber.albedo_color.r > amber.albedo_color.b
		and float(mint.roughness) < 0.4 and float(amber.roughness) < 0.4
		and mint.emission_enabled and amber.emission_enabled)
	# Shard side normals face outward (front-face winding matches the normal).
	# The folded clusters hold shards as merged meshes, so the winding law reads
	# the shard generator directly; the cluster leg below proves it is in use.
	var side_ok := true
	var side_n: int = 0
	var shard_mesh: ArrayMesh = PansMonolith._shard_mesh(0.23, 0.98, 5)
	var arr: Array = shard_mesh.surface_get_arrays(0)
	var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for i in range(vv.size()):
		if nn[i].y <= -0.5:
			continue
		var rad_v := Vector3(vv[i].x, 0.0, vv[i].z)
		if rad_v.length() < 0.03:
			continue
		side_n += 1
		if nn[i].dot(rad_v.normalized()) <= 0.0:
			side_ok = false
	_check("A2 shard side faces are outward-wound (checked %d side normals)" % side_n,
		side_ok and side_n > 0)
	_check("A2 cluster 0 carries its folded mint and amber shards",
		not clusters.is_empty() and _mat_mesh(clusters[0], PansMonolith._CRYSTAL_MINT) != null
		and _mat_mesh(clusters[0], PansMonolith._CRYSTAL_AMBER) != null)

	# --- A3: colonnade ruins ----------------------------------------------
	var col: Node = dress.get_node_or_null("ColonnadeRuins") if dress != null else null
	var pillars: Array = _find_prefix(col, "BrokenPillar") if col != null else []
	var drums: Array = _find_prefix(col, "FallenDrum") if col != null else []
	var lintels: Array = _find_prefix(col, "LintelFragment") if col != null else []
	_check("A3 6 broken pillars on the approach arc (got %d)" % pillars.size(), pillars.size() == 6)
	var intact_n: int = 0
	var broken_n: int = 0
	for p in pillars:
		var has_cap: bool = (p as Node).get_node_or_null("PillarCapital") != null
		var has_breach: bool = (p as Node).get_node_or_null("PillarBreach") != null
		if has_cap and not has_breach:
			intact_n += 1
		elif has_breach and not has_cap:
			broken_n += 1
	_check("A3 2 intact pillars (capital + abacus) and 4 broken with a breach (got %d / %d)" % [intact_n, broken_n],
		intact_n == 2 and broken_n == 4)
	_check("A3 5 fallen drums lie on the pan (got %d)" % drums.size(), drums.size() == 5)
	var drum_low_ok: bool = true
	for d in drums:
		if (d as Node3D).position.y > 0.6:
			drum_low_ok = false
	_check("A3 every fallen drum sits on the pan (local y <= 0.6)", drum_low_ok)
	_check("A3 2 lintel fragments (got %d)" % lintels.size(), lintels.size() == 2)
	var lint_hi: int = 0
	var lint_lo: int = 0
	for l in lintels:
		var ly: float = (l as Node3D).position.y
		if ly > 3.0:
			lint_hi += 1
		if ly < 1.0:
			lint_lo += 1
	_check("A3 one lintel still spans the intact pillars, one lies fallen", lint_hi == 1 and lint_lo == 1)

	# --- A4: wind-worn boundary stakes ------------------------------------
	var stakes_n: Node = dress.get_node_or_null("WindStakes") if dress != null else null
	var stakes: Array = _find_prefix(stakes_n, "BoundaryStake") if stakes_n != null else []
	_check("A4 8 boundary stakes ring the pan (got %d)" % stakes.size(), stakes.size() == 8)
	var banners: Array = _find_prefix(stakes_n, "TatteredBanner") if stakes_n != null else []
	var streamers_ok := banners.size() == 8
	var strip_scorch: int = 0
	var strip_timber: int = 0
	for b in banners:
		# 3 streamers (two scorch strips + one timber strip) and the timber crossbar.
		var sc: int = _mat_weight(b, PansMonolith._SCORCH)
		var tm: int = _mat_weight(b, PansMonolith._TIMBER)
		strip_scorch += sc
		strip_timber += tm
		if sc != 2 or tm != 2 or _weight_meshes(b) != 4:
			streamers_ok = false
	_check("A4 each stake carries a tattered banner of 3 streamers (%d banners, scorch %d, timber %d)" % [banners.size(), strip_scorch, strip_timber],
		streamers_ok and strip_scorch == 16 and strip_timber == 16)

	# --- A5: dry reed clumps ----------------------------------------------
	var reeds_n: Node = dress.get_node_or_null("DryReeds") if dress != null else null
	var clumps: Array = _find_prefix(reeds_n, "ReedClump") if reeds_n != null else []
	_check("A5 10 dry reed clumps on the pan (got %d)" % clumps.size(), clumps.size() == 10)
	var blade_total: int = 0
	var blade_ok := true
	var blade_hi: float = 0.0
	var blade_lo: float = 999.0
	for c in clumps:
		var cnt: int = _mat_weight(c, PansMonolith._REED)
		blade_total += cnt
		if cnt != 6 or _weight_meshes(c) != 6:
			blade_ok = false
		var rm: MeshInstance3D = _mat_mesh(c, PansMonolith._REED)
		if rm == null:
			blade_ok = false
			continue
		# Blades fold into one merged mesh in clump-local space: read the
		# folded geometry's own box to prove they sit low on the pan.
		var ab: AABB = rm.mesh.get_aabb()
		blade_lo = minf(blade_lo, ab.position.y)
		blade_hi = maxf(blade_hi, ab.end.y)
	_check("A5 6 reed blades per clump, 60 blades total (got %d)" % blade_total,
		blade_ok and blade_total == 60)
	_check("A5 blades sit low on the pan (folded blade box y %.2f..%.2f)" % [blade_lo, blade_hi],
		blade_lo > -0.3 and blade_hi < 1.2)
	_check("A5 reed material is dry straw (_REED)", PansMonolith._REED != null)

	# --- A6: glyph plaques ------------------------------------------------
	var plaques_n: Node = dress.get_node_or_null("GlyphPlaques") if dress != null else null
	var plaques: Array = _find_prefix(plaques_n, "GlyphPlaque") if plaques_n != null else []
	_check("A6 2 rows of 4 glyph plaques flank the way (8 plaques, %d)" % plaques.size(), plaques.size() == 8)
	var bar_total: int = 0
	var bars_ok := true
	for p in plaques:
		var bw: int = _mat_weight(p, PansMonolith._GLOW)
		bar_total += bw
		if bw != 4:
			bars_ok = false
	_check("A6 4 glow glyph bars per plaque (32 total, got %d)" % bar_total, bars_ok and bar_total == 32)
	var rows_ok := true
	var row_left: int = 0
	var row_right: int = 0
	for p in plaques:
		var px: float = (p as Node3D).position.x
		var pz: float = (p as Node3D).position.z
		if px < -2.0 and px > -4.0 and pz < -5.5 and pz > -10.5:
			row_left += 1
		elif px > 2.0 and px < 4.0 and pz < -5.5 and pz > -10.5:
			row_right += 1
		else:
			rows_ok = false
	_check("A6 the plaques sit in two rows flanking the approach (left %d, right %d)" % [row_left, row_right],
		rows_ok and row_left == 4 and row_right == 4)
	var face_ok := true
	for p in plaques:
		# face = bronze, frame = gilt, bars = glow; one face and one frame per plaque.
		if _mat_weight(p, PansMonolith._BRONZE) != 1 or _mat_weight(p, PansMonolith._GILT) != 1 \
				or _mat_weight(p, PansMonolith._GLOW) != 4:
			face_ok = false
	_check("A6 plaque faces are bronze with a gilt frame (weight 1 each, 4 glow bars)", face_ok)

	# --- A7: brazier glow points ------------------------------------------
	var braz_n: Node = dress.get_node_or_null("BrazierPoints") if dress != null else null
	var braziers: Array = _find_prefix(braz_n, "BrazierPoint") if braz_n != null else []
	_check("A7 3 brazier glow points ring the pan (got %d)" % braziers.size(), braziers.size() == 3)
	var ember_n: int = 0
	var ember_ok := true
	var bowl_ok := true
	for b in braziers:
		var ew: int = _mat_weight(b, PansMonolith._GLOW)
		var ember: MeshInstance3D = _mat_mesh(b, PansMonolith._GLOW)
		if ew == 1 and ember != null:
			ember_n += 1
			var em: StandardMaterial3D = ember.material_override as StandardMaterial3D
			if em == null or not em.emission_enabled or float(em.emission_energy_multiplier) < 0.5:
				ember_ok = false
		# bowl = bronze (1), ring = gilt (1), base + column = sandcut (2), prongs = iron (3).
		if _mat_weight(b, PansMonolith._BRONZE) != 1 or _mat_weight(b, PansMonolith._IRON) != 3 \
				or _mat_weight(b, PansMonolith._GILT) != 1 or _mat_weight(b, PansMonolith._SANDCUT) != 2 \
				or _weight_meshes(b) != 8:
			bowl_ok = false
	_check("A7 each brazier has an emissive ember, a bronze bowl and 3 iron prongs (%d embers)" % ember_n,
		ember_n == 3 and ember_ok and bowl_ok)

	# --- A8: unique sibling names, determinism, existing roster intact ----
	var uniq_ok := true
	if dress != null:
		for n in _all_nodes(dress):
			var seen: Dictionary = {}
			for ch in n.get_children():
				var cn: String = str(ch.name)
				if seen.has(cn):
					uniq_ok = false
				seen[cn] = true
	_check("A8 every sibling name in the dress subtree is unique", uniq_ok)

	var parent2 := Node3D.new()
	get_root().add_child(parent2)
	var pans2: Node3D = PansMonolith.build(parent2, 20000.0, 0.52, flat)
	await process_frame
	await process_frame
	var sig1: Dictionary = _dress_signature(pans)
	var sig2: Dictionary = _dress_signature(pans2)
	var same_names: bool = sig1["names"] == sig2["names"]
	var same_verts: bool = int(sig1["verts"]) == int(sig2["verts"])
	var pos_diff: float = ((sig1["pos_sum"] as Vector3) - (sig2["pos_sum"] as Vector3)).length()
	_check("A8 two builds mint the same dress (meshes %d/%d, verts %d/%d, names %s, pos diff %.5f)" % [
		int(sig1["meshes"]), int(sig2["meshes"]), int(sig1["verts"]), int(sig2["verts"]),
		str(same_names), pos_diff],
		same_names and same_verts and pos_diff <= 0.0001 and int(sig1["verts"]) > 0)
	_check("A8 every dress mesh carries a mesh and a material",
		_all_dress_meshes_ok(dress))
	# Round-10 roster re-authored as an exact per-material weight census on the
	# three structural nodes (the fold eats the leaf names; `merged_from` keeps
	# the count, so a missing bowl, waystone, band, ray, diamond, fin or disc
	# shifts its material's weight and the census fails).
	var plan_mats: Dictionary = {
		"_SAND": PansMonolith._SAND, "_SANDCUT": PansMonolith._SANDCUT,
		"_SCORCH": PansMonolith._SCORCH, "_BRONZE": PansMonolith._BRONZE,
		"_TIMBER": PansMonolith._TIMBER, "_ROPE": PansMonolith._ROPE,
		"_GLOW": PansMonolith._GLOW, "_GILT": PansMonolith._GILT,
		"_IRON": PansMonolith._IRON, "_CRYSTAL_MINT": PansMonolith._CRYSTAL_MINT,
		"_CRYSTAL_AMBER": PansMonolith._CRYSTAL_AMBER, "_REED": PansMonolith._REED,
	}
	var plinth: Node = pans.get_node_or_null("PansPlinth")
	var shaft: Node = pans.get_node_or_null("PansShaft")
	var capstone: Node = pans.get_node_or_null("PansCapstone")
	var plinth_map: Dictionary = _mat_map(plinth, plan_mats) if plinth != null else {}
	var shaft_map: Dictionary = _mat_map(shaft, plan_mats) if shaft != null else {}
	var capstone_map: Dictionary = _mat_map(capstone, plan_mats) if capstone != null else {}
	_check("A8 the plinth round-10 census matches the plan (%s)" % str(plinth_map),
		plinth != null and plinth_map == PLAN_PLINTH)
	_check("A8 the shaft round-10 census matches the plan (%s)" % str(shaft_map),
		shaft != null and shaft_map == PLAN_SHAFT)
	_check("A8 the capstone round-10 census matches the plan (%s)" % str(capstone_map),
		capstone != null and capstone_map == PLAN_CAPSTONE)
	_check("A8 the moor, bollard, ring and PropBody still stand",
		_find_prefix(pans, "MoorBollard").size() == 1
		and _find_prefix(pans, "MoorRing").size() == 1
		and pans.get_node_or_null("PansMoor") != null
		and pans.get_node_or_null("PropBody") != null)
	var dress_weight: int = _weight_meshes(dress) if dress != null else 0
	_check("A8 the dress adds real weight (>= 280 dress weight under the dress root, got %d)" % dress_weight,
		dress != null and dress_weight >= 280)
	var pans_total: int = _weight_meshes(pans)
	print("  dress: pans weight=%d (nodes=%d, dress weight=%d, dress nodes=%d)" % [pans_total, _count_meshes(pans), dress_weight, _count_meshes(dress) if dress != null else 0])
	_check("A8 the pans install still carries a full dress (>= 650 dress weight, got %d)" % pans_total,
		pans_total >= 650)

	print("test_pans_atoll_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _all_dress_meshes_ok(dress: Node3D) -> bool:
	if dress == null:
		return false
	for n in _all_nodes(dress):
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			if mi.mesh == null or mi.material_override == null:
				return false
	return true
