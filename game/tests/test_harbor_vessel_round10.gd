## test_harbor_vessel_round10.gd -- AAA round 10 harbor and vessel dress.
##
## The Pans Runner / Sundered barque and the pier beacon / moor guide / strait
## buoys get a richer visual pass. These legs pin the new dress AND the laws
## it must never disturb:
##   R1  the runner carries its new detail groups (sail, bow, helm, merchant
##       variant) and the named pieces (bowsprit, furled jib, anchor, helm
##       wheel, name board, deck cask, lantern glass/cap); the SailDetail
##       dress counts by WEIGHT per material (3 reef bands, 3 patches);
##   R2  the barque carries its own variant (crimson hood, boat hooks, jack)
##       and NOT the runner's awning;
##   R3  the FOUR collider pieces still hold exactly their authored meshes
##       (Hull 3, DeckPanel 1, Hold 1, MastBlock 1), colliders meta stays 4,
##       and no detail group carries a physics body;
##   R4  the ride box and the lane derivation are untouched;
##   R5  the pier beacon carries its coursed stone, lamp room panes, crown
##       pinnacles and vane, stays under BEACON_TOTAL_H, and its collider is
##       still the single belt attached to the node itself;
##   R6  the moor guide carries its bronze frame, rune bars and sun ring and
##       stays under GUIDE_TOTAL_H;
##   R7  the strait buoys carry rope bands and a mini lantern glass case;
##   R8  the new amber glass is NON-emissive (the night law owns the glow):
##       the lamp still sleeps at build and flips lit at dusk / dark at dawn;
##   R9  the builds are deterministic (two runner builds agree).
## Run: godot --headless --path . --script res://tests/test_harbor_vessel_round10.gd
extends SceneTree

const FV_PATH := "res://entities/ferry_vessel.gd"
const HL_PATH := "res://entities/harbor_lights.gd"

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _meshes(node: Node) -> int:
	# DRESS WEIGHT, not node count: the dress fold (core/world/dress_merge.gd)
	# appends every unnamed leaf that shares a material into ONE mesh, so a
	# vessel's ~340 planks become a handful of nodes carrying the same geometry.
	# Count what each fold ate (`merged_from`) or this law fails the very change
	# it should welcome.
	var n: int = 0
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	return n


## Prefix match: Godot auto-renames duplicate sibling node names, so a family
## of panes is named <prefix>0, <prefix>1, ... and counted by prefix.
func _named(node: Node, nm: String) -> Array:
	var out: Array = []
	for c in node.find_children(nm + "*", "MeshInstance3D", true, false):
		out.append(c)
	return out


## DRESS WEIGHT for ONE material: the dress fold puts every unnamed leaf of a
## material into one mesh carrying `merged_from`, so count what each fold ate.
func _mat_weight(node: Node, mat: Material) -> int:
	if node == null or mat == null:
		return 0
	var n: int = 0
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		if m.material_override == mat:
			n += int(m.get_meta("merged_from", 0)) if m.has_meta("merged_from") else 1
	return n


func _max_y(node: Node) -> float:
	var top: float = -INF
	for c in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var ab: AABB = mi.mesh.get_aabb()
		top = maxf(top, mi.position.y + ab.end.y)
	return top


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var FV = load(FV_PATH)
	var HL = load(HL_PATH)
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var world := Node3D.new()
	root.add_child(world)
	var walk: Callable = func(_d: Vector3) -> float: return 0.0
	var RADIUS: float = 20000.0

	# --- R1 / R2: the vessels and their variant dress -----------------------
	var runner: Node3D = FV.build(world, RADIUS, 0.52, walk, 4.0)
	var barque: Node3D = FV.build_barque(world, Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0), RADIUS, 0.52, walk, 4.0)
	_check("R1 the runner builds as PansRunner", runner != null and runner.name == "PansRunner")
	_check("R2 the barque builds as SunderedBarque", barque != null and barque.name == "SunderedBarque")
	var need_groups: Array = ["HullDetail", "DeckDetail", "TentDetail", "RigDetail", "LanternDetail", "SailDetail", "BowDetail", "HelmDetail"]
	var missing: Array = []
	for gn in need_groups:
		if runner.find_child(gn, true, false) == null:
			missing.append(gn)
	_check("R1 the runner carries every detail group (%s missing)" % str(missing), missing.is_empty())
	var missing_b: Array = []
	for gn in need_groups:
		if barque.find_child(gn, true, false) == null:
			missing_b.append(gn)
	_check("R2 the barque carries the shared detail groups (%s missing)" % str(missing_b), missing_b.is_empty())
	_check("R1 the runner carries RunnerDetail, not BarqueDetail",
		runner.find_child("RunnerDetail", true, false) != null and runner.find_child("BarqueDetail", true, false) == null)
	_check("R2 the barque carries BarqueDetail, not RunnerDetail",
		barque.find_child("BarqueDetail", true, false) != null and barque.find_child("RunnerDetail", true, false) == null)

	var runner_n: int = _meshes(runner)
	var barque_n: int = _meshes(barque)
	print("  [count] runner=%d barque=%d" % [runner_n, barque_n])
	_check("R1 the runner's dress reaches the round-10 count (%d meshes, was 149)" % runner_n, runner_n >= 200)
	_check("R2 the barque's dress reaches the round-10 count (%d meshes, was 149)" % barque_n, barque_n >= 200)

	var runner_names: Array = ["NameBoard", "DeckCask", "CrateTop", "SternLocker", "Bedroll", "Bowsprit",
		"FurledJib", "Figurehead", "Anchor", "HelmWheel", "RunnerAwning", "LanternGlass", "LanternCap"]
	var r_missing: Array = []
	for nm in runner_names:
		if _named(runner, nm).is_empty() and runner.find_child(nm, true, false) == null:
			r_missing.append(nm)
	_check("R1 the runner carries its named round-10 pieces (%s missing)" % str(r_missing), r_missing.is_empty())
	var barque_names: Array = ["BarqueHood", "Bowsprit", "FurledJib", "Anchor", "HelmWheel", "NameBoard"]
	var b_missing: Array = []
	for nm in barque_names:
		if _named(barque, nm).is_empty() and barque.find_child(nm, true, false) == null:
			b_missing.append(nm)
	_check("R2 the barque carries its named round-10 pieces (%s missing)" % str(b_missing), b_missing.is_empty())
	# Anchor arm/flukes live under the named Anchor group node.
	var anchor_node: Node = runner.find_child("Anchor", true, false)
	_check("R1 the anchor is a real dressed assembly (%d meshes)" % (_meshes(anchor_node) if anchor_node != null else 0),
		anchor_node != null and _meshes(anchor_node) >= 6)
	# Reef bands and patches all live under the sail group.
	var sail_node: Node = runner.find_child("SailDetail", true, false)
	_check("R1 the sail dress lives under SailDetail (%d dress weight)" % (_meshes(sail_node) if sail_node != null else 0),
		sail_node != null and _meshes(sail_node) >= 14)
	# WEIGHT, not names: the reef bands and patches are unnamed leaves folded
	# per material under SailDetail, so their count is the folded weight.
	var runner_shade: int = _mat_weight(sail_node, FV._CANVAS_SHADE)
	var runner_patch: int = _mat_weight(sail_node, FV._PATCH)
	_check("R1 the runner carries 3 reef bands and 3 sail patches by weight (shade %d, patch %d)" % [runner_shade, runner_patch],
		runner_shade == 3 and runner_patch == 3)
	var barque_sail: Node = barque.find_child("SailDetail", true, false)
	var barque_shade: int = _mat_weight(barque_sail, FV._CANVAS_SHADE)
	var barque_patch: int = _mat_weight(barque_sail, FV._PATCH)
	_check("R2 the barque carries 3 reef bands and 3 sail patches by weight (shade %d, patch %d)" % [barque_shade, barque_patch],
		barque_sail != null and barque_shade == 3 and barque_patch == 3)

	# --- R3: the piece-collider law and the detail sibling law --------------
	var piece_counts: Dictionary = {"Hull": 3, "DeckPanel": 1, "Hold": 1, "MastBlock": 1}
	var bad_pieces: Array = []
	for pn in piece_counts.keys():
		var pnode: Node = runner.get_node_or_null(String(pn))
		var got: int = _meshes(pnode) if pnode != null else -1
		if got != int(piece_counts[pn]):
			bad_pieces.append("%s=%d(expected %d)" % [pn, got, int(piece_counts[pn])])
	_check("R3 the four collider pieces keep exactly their authored meshes (%s)" % str(bad_pieces), bad_pieces.is_empty())
	var colliders: Array = runner.get_meta("colliders")
	_check("R3 the vessel still collides in exactly four pieces", colliders != null and colliders.size() == 4)
	var stray_phys: Array = []
	for gn in ["HullDetail", "DeckDetail", "TentDetail", "RigDetail", "LanternDetail", "SailDetail", "BowDetail", "HelmDetail", "RunnerDetail"]:
		var gnode: Node = runner.find_child(gn, true, false)
		if gnode == null:
			continue
		if not gnode.find_children("*", "StaticBody3D", true, false).is_empty() or not gnode.find_children("*", "CollisionShape3D", true, false).is_empty():
			stray_phys.append(gn)
	_check("R3 no detail group carries a physics body (%s)" % str(stray_phys), stray_phys.is_empty())
	var not_siblings: Array = []
	for gn in ["HullDetail", "DeckDetail", "TentDetail", "RigDetail", "LanternDetail", "BowDetail", "HelmDetail", "RunnerDetail"]:
		var gnode: Node = runner.get_node_or_null(gn)
		if gnode == null:
			not_siblings.append(gn)
	_check("R3 every vessel detail group is a direct sibling of the collider pieces (%s)" % str(not_siblings), not_siblings.is_empty())
	_check("R3 the SailDetail group rides the canted yard",
		sail_node != null and sail_node.get_parent() != null and str(sail_node.get_parent().name) == "LateenYard")

	# --- R4: the ride box and the lane derivation are untouched -------------
	_check("R4 DECK_RIDE_SYM is the authored box centre",
		(FV.DECK_RIDE_SYM as Vector3).is_equal_approx(Vector3(0.0, 1.15, 0.0)))
	_check("R4 DECK_RIDE_HALF is the authored box half extents",
		(FV.DECK_RIDE_HALF as Vector3).is_equal_approx(Vector3(1.7, 1.85, 5.4)))
	var lane: Array = FV.lane_dirs()
	var want_a: Vector3 = Gen.pier_berth_dir().normalized()
	var want_b: Vector3 = Gen.sun_pans_dir().normalized().rotated(
		Gen.SPAWN_CENTER.cross(Gen.sun_pans_dir().normalized()).normalized(), float(FV.PAN_MOOR_STEP)).normalized()
	_check("R4 lane_dirs still returns the pier berth and the pans moor flank",
		lane.size() == 2 and (lane[0] as Vector3).angle_to(want_a) < 0.0001 and (lane[1] as Vector3).angle_to(want_b) < 0.0001)
	_check("R4 the collider metas (lane, radius, lift, sea, walk) are all intact",
		runner.has_meta("lane_a") and runner.has_meta("lane_b") and runner.has_meta("radius")
		and runner.has_meta("surface_lift") and runner.has_meta("sea") and runner.has_meta("walk"))

	# --- R5: the pier beacon ------------------------------------------------
	var beacon: Node3D = HL.build_pier_beacon(world, RADIUS, 0.52, walk, Vector3(1.0, 0.0, 0.0), 4.0)
	var b_n: int = _meshes(beacon)
	print("  [count] beacon=%d" % b_n)
	var bd: Node = beacon.find_child("BeaconDetail", true, false) if beacon != null else null
	_check("R5 the pier beacon carries its round-10 BeaconDetail group", bd != null)
	_check("R5 the beacon's dress reaches the round-10 count (%d meshes, was 91)" % b_n, b_n >= 160)
	var glass_n: int = _named(beacon, "BeaconLanternGlass").size()
	_check("R5 the lamp room carries amber panes (%d)" % glass_n, glass_n >= 4)
	var b_top: float = _max_y(beacon)
	_check("R5 the beacon stays under BEACON_TOTAL_H + finial (top %.2f m vs %.1f)" % [b_top, float(HL.BEACON_TOTAL_H) + 0.3],
		b_top <= float(HL.BEACON_TOTAL_H) + 0.3)
	var b_bodies: Array = beacon.find_children("*", "StaticBody3D", true, false)
	_check("R5 the beacon keeps its one collider belt on the node itself (%d bodies)" % b_bodies.size(),
		b_bodies.size() == 1 and (b_bodies[0] as Node).get_parent() == beacon)
	_check("R5 BeaconDetail carries no physics body",
		bd != null and bd.find_children("*", "StaticBody3D", true, false).is_empty()
		and bd.find_children("*", "CollisionShape3D", true, false).is_empty())
	# A course block and a crown pinnacle exist as real geometry.
	var light_blocks: int = 0
	if bd != null:
		# WEIGHT, not node count: the dress fold (core/world/dress_merge.gd) puts a
		# whole material's course blocks into one mesh carrying `merged_from`.
		for c in bd.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).material_override == HL._STONE_LIGHT:
				light_blocks += int(c.get_meta("merged_from", 0)) if c.has_meta("merged_from") else 1
	_check("R5 the beacon carries coursed stone blocks and frieze corbels (%d light-stone pieces)" % light_blocks,
		light_blocks >= 25)

	# --- R6: the moor guide -------------------------------------------------
	var guide: Node3D = HL.build_moor_guide(world, RADIUS, 0.52, walk, Vector3(0.0, 1.0, 0.0), 4.0)
	var g_n: int = _meshes(guide)
	print("  [count] guide=%d" % g_n)
	var gd: Node = guide.find_child("GuideDetail", true, false) if guide != null else null
	_check("R6 the moor guide carries its round-10 GuideDetail group", gd != null)
	_check("R6 the guide's dress reaches the round-10 count (%d meshes, was 9)" % g_n, g_n >= 28)
	_check("R6 the guide carries its bronze frame and sun ring",
		not _named(guide, "GuideSunRing").is_empty())
	var g_top: float = _max_y(guide)
	_check("R6 the guide stays under GUIDE_TOTAL_H (top %.2f m vs %.1f)" % [g_top, float(HL.GUIDE_TOTAL_H)], g_top <= float(HL.GUIDE_TOTAL_H) + 0.01)
	_check("R6 the guide's collider is unchanged (one belt on the node, none in GuideDetail)",
		guide.find_children("*", "StaticBody3D", true, false).size() == 1
		and gd != null and gd.find_children("*", "StaticBody3D", true, false).is_empty())

	# --- R7: the strait buoys ----------------------------------------------
	var buoys: Array = HL.build_strait_buoys(world, RADIUS, 0.52, Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0), 4.0)
	_check("R7 both strait buoys still build", buoys.size() == 2)
	var buoy_n: int = _meshes(buoys[0]) if not buoys.is_empty() else 0
	print("  [count] buoy=%d" % buoy_n)
	_check("R7 the buoy carries BuoyDetail (%d meshes, was 11)" % buoy_n,
		not buoys.is_empty() and buoys[0].find_child("BuoyDetail", true, false) != null and buoy_n >= 24)
	_check("R7 the buoy carries its mini lantern glass case (%d panes)" % (_named(buoys[0], "BuoyLanternGlass").size() if not buoys.is_empty() else 0),
		not buoys.is_empty() and _named(buoys[0], "BuoyLanternGlass").size() >= 4)
	_check("R7 the buoy keeps its one collider belt on the node itself",
		not buoys.is_empty() and buoys[0].find_children("*", "StaticBody3D", true, false).size() == 1)

	# --- R8: the night law still owns the glow -----------------------------
	var glass_mat: StandardMaterial3D = null
	var panes: Array = _named(beacon, "BeaconLanternGlass")
	if not panes.is_empty():
		var gm = (panes[0] as MeshInstance3D).material_override
		if gm is StandardMaterial3D:
			glass_mat = gm
	_check("R8 the amber glass is non-emissive (daytime panes never glow)",
		glass_mat != null and not glass_mat.emission_enabled)
	for pair in [["beacon", beacon], ["guide", guide], ["buoy", buoys[0] if not buoys.is_empty() else null]]:
		var node: Node3D = pair[1]
		if node == null:
			_check("R8 %s lamp material present" % str(pair[0]), false)
			continue
		var lamp = node.get_meta("lamp")
		_check("R8 %s lamp material present" % str(pair[0]), lamp is StandardMaterial3D)
		if lamp is StandardMaterial3D:
			HL.place_night(node, 0.30)  # 07:12 -- day
			var dark_day: bool = not (lamp as StandardMaterial3D).emission_enabled
			HL.place_night(node, 0.77)  # 18:28 -- dusk
			var lit_dusk: bool = (lamp as StandardMaterial3D).emission_enabled
			HL.place_night(node, 0.30)
			_check("R8 %s lamp sleeps by day and lights at dusk" % str(pair[0]), dark_day and lit_dusk)
		var halo = node.get_meta("halo")
		_check("R8 %s keeps its halo on the same flip" % str(pair[0]), halo != null and halo is OmniLight3D)

	# --- R9: deterministic builds ------------------------------------------
	var runner2: Node3D = FV.build(world, RADIUS, 0.52, walk, 4.0)
	_check("R9 two runner builds agree on mesh count (%d == %d)" % [_meshes(runner2), runner_n], _meshes(runner2) == runner_n)
	var dom := ""
	for c in runner2.get_children():
		dom += str(c.name) + ","
	_check("R9 two runner builds agree on the detail group set", dom.contains("RunnerDetail") and dom.contains("BowDetail") and dom.contains("HelmDetail"))

	print("test_harbor_vessel_round10: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
