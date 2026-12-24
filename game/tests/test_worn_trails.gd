## test_worn_trails -- top-10 win 3: worn trails law + the live gather door's
## reach law. Pins the TerrainGen worn-trail table (gate endpoints on the real
## gate seats, the hill crest derived from the ground, the segment cap) and
## GatherReach (nearest READY node in reach, planet-relative, a deep bed taken
## from the water column above its floor).
## Run: godot --headless --path . --script res://tests/test_worn_trails.gd
extends SceneTree

var _ok := true
var _pass := 0


class StubHarvest extends RefCounted:
	var nodes: Dictionary = {}
	var gone: Dictionary = {}
	func node_ids() -> Array:
		return nodes.keys()
	func node_record(nid: String) -> Dictionary:
		return nodes.get(nid, {})
	func is_depleted(nid: String) -> bool:
		return bool(gone.get(nid, false))


func _init() -> void:
	var TGen = load("res://scenes/worlds/terrain_gen.gd")
	var GR = load("res://core/world/gather_reach.gd")
	var Provider = load("res://scenes/worlds/terrain_provider.gd")
	var seed_b: PackedByteArray = TGen.world_seed_bytes()
	var R: float = 20000.0
	var up: Vector3 = TGen.SPAWN_CENTER.normalized()

	# ---- A. the gate trails ----
	var defs: Array = TGen.worn_trail_defs(seed_b)
	_check("A1 three worn trails: two gates + the hill path", defs.size() == 3)
	var ids: Array = []
	for t in defs:
		ids.append(str(t["id"]))
	_check("A2 trail ids (%s)" % str(ids), ids == ["trail_moon_gate", "trail_ascent_gate", "trail_into_the_hills"])
	var defs2: Array = TGen.worn_trail_defs(seed_b)
	var same: bool = defs2.size() == defs.size()
	for i in range(mini(defs.size(), defs2.size())):
		same = same and (defs2[i]["pts"] as PackedVector3Array) == (defs[i]["pts"] as PackedVector3Array)
	_check("A3 deterministic per seed", same)
	var east: Vector3 = Vector3(0, 1, 0).cross(up).normalized()
	var north: Vector3 = up.cross(east).normalized()
	for gi in range(2):
		var bearing: float = deg_to_rad(92.0 if gi == 0 else -92.0)
		var seat: Vector3 = (up + east * (0.0005 * cos(bearing)) + north * (0.0005 * sin(bearing))).normalized()
		var pts: PackedVector3Array = defs[gi]["pts"]
		var end_m: float = pts[pts.size() - 1].angle_to(seat) * R
		var start_m: float = pts[0].angle_to(up) * R
		_check("A4.%d gate trail ends on the gate seat (%.3f m)" % [gi, end_m], end_m < 0.5)
		_check("A5.%d gate trail leaves from the plaza edge (start %.2f m from spawn)" % [gi, start_m],
			start_m > 1.5 and start_m < 2.5)
		_check("A6.%d gate trail half-width %.2f m" % [gi, float(defs[gi]["half_m"])],
			is_equal_approx(float(defs[gi]["half_m"]), TGen.WORN_TRAIL_GATE_HALF_M))

	# ---- B. the hill trail ----
	var hill_def: Dictionary = defs[2]
	var hp: PackedVector3Array = hill_def["pts"]
	var hill_dir: Vector3 = TGen.worn_hill_dir(seed_b)
	var best_d: Vector3 = up
	var best_h: float = -1e18
	for k in range(TGen.WORN_TRAIL_HILL_SCAN_N):
		var b: float = TAU * float(k) / float(TGen.WORN_TRAIL_HILL_SCAN_N)
		var cand: Vector3 = TGen._tangent_reach(up, b, TGen.WORN_TRAIL_HILL_RING_ANG)
		var h: float = TGen._terrain_height_base(cand, seed_b)
		if h > best_h:
			best_h = h
			best_d = cand
	var hill_h: float = TGen._terrain_height_base(hill_dir, seed_b)
	_check("B1 hill dir is the highest sampled crest on the ~900 m ring (h=%.1f m, dir=%s)" % [hill_h, str(hill_dir)],
		hill_dir.is_equal_approx(best_d) and hill_h > 50.0)
	_check("B2 hill trail ends at the crest (%.2f m)" % (hp[hp.size() - 1].angle_to(hill_dir) * R),
		hp[hp.size() - 1].angle_to(hill_dir) * R < 2.5)
	_check("B3 hill trail starts on the plaza rim (%.1f m)" % (hp[0].angle_to(up) * R),
		absf(hp[0].angle_to(up) * R - TGen.plaza_flat_full_ang() * R) < 1.0)
	var lat: float = _max_lateral(hp, up, hill_dir, R)
	_check("B4 hill path meanders off the direct chord (max lateral %.1f m)" % lat, lat > 4.0 and lat < 20.0)
	var steps_ok: bool = hp.size() == TGen.WORN_TRAIL_HILL_STEPS + 1
	for i in range(hp.size()):
		steps_ok = steps_ok and absf(hp[i].length() - 1.0) < 0.001
		if i + 1 < hp.size():
			var st_m: float = hp[i].angle_to(hp[i + 1]) * R
			steps_ok = steps_ok and st_m > 20.0 and st_m < 120.0
	_check("B5 hill trail is %d unit points in ~40-120 m steps" % hp.size(), steps_ok)
	_check("B6 hill trail half-width %.2f m" % float(hill_def["half_m"]),
		is_equal_approx(float(hill_def["half_m"]), TGen.WORN_TRAIL_HILL_HALF_M))

	# ---- C. the shader segment table ----
	var segs: Array = TGen.worn_trail_segments(seed_b)
	var expect: int = 0
	for t in defs:
		expect += (t["pts"] as PackedVector3Array).size() - 1
	_check("C1 every segment is present (%d = %d, cap %d)" % [segs.size(), expect, TGen.WORN_TRAIL_SEG_MAX],
		segs.size() == expect and segs.size() > 0 and segs.size() <= TGen.WORN_TRAIL_SEG_MAX)
	var seg_ok: bool = true
	for s in segs:
		var a: Vector3 = s["a"]
		var b: Vector3 = s["b"]
		seg_ok = seg_ok and absf(a.length() - 1.0) < 0.001 and absf(b.length() - 1.0) < 0.001 \
			and float(s["half_m"]) > 0.0 and a.angle_to(b) > 1e-7
	_check("C2 segments are unit directions with a positive half-width", seg_ok)

	# ---- D. GatherReach: the live E-door's reach law ----
	var hs := StubHarvest.new()
	var near_dir: Vector3 = (up + Vector3(0, 0, 1) * (3.0 / R)).normalized()
	var far_dir: Vector3 = (up + Vector3(0, 0, 1) * (30.0 / R)).normalized()
	hs.nodes["node_a"] = {"pos": near_dir * (R + 28.0)}
	hs.nodes["node_b"] = {"pos": far_dir * (R + 28.0)}
	_check("D1 standing 3 m from a ready node reaches it", GR.nearest_ready(hs, up, R + 29.0, R, 8.0) == "node_a")
	hs.gone["node_a"] = true
	_check("D2 a depleted node is skipped and nothing else is in reach", GR.nearest_ready(hs, up, R + 29.0, R, 8.0) == "")
	hs.gone["node_a"] = false
	hs.gone["node_b"] = true
	_check("D3 the depleted far node never wins", GR.nearest_ready(hs, up, R + 29.0, R, 8.0) == "node_a")
	var prov = Provider.new()
	var beds: Array = prov.deep_beds()
	var bed_dir: Vector3 = beds[0]["dir"]
	var sea: float = prov.sea_level()
	var depth: float = sea - prov.ground_height(bed_dir)
	var deep_id := "deep_kelp_0_0_0"
	var deep_r: float = R + 0.52 + sea - depth
	hs.nodes[deep_id] = {"pos": bed_dir * deep_r}
	var dive_r: float = R + 0.52 + sea - 6.5
	_check("D4 a diver 4.7 m above the bed reaches the plant (depth %.2f m)" % depth,
		GR.nearest_ready(hs, bed_dir, dive_r, R, 8.0) == deep_id)
	var surf_r: float = R + 0.52 + sea
	_check("D5 ... a body on the surface (%.2f m above the floor) does not" % depth,
		GR.nearest_ready(hs, bed_dir, surf_r, R, 8.0) == "")

	# ---- E. the gather door is wired on the globe body and runs LAST ----
	var psrc := FileAccess.get_file_as_string("res://entities/globe_player.gd")
	var loot_at: int = psrc.find("loot.try_pickup(self)")
	var gather_at: int = psrc.find("if _try_harvest_nearby():")
	_check("E1 _try_interact calls the gather leg after ground loot",
		gather_at > 0 and loot_at > 0 and gather_at > loot_at)
	# NO STOLEN E: every prop leg (station, ankh, ancient door, concord stone),
	# the NPC/gate action menu and the direct gate leg resolve BEFORE the
	# gather leg, so a flower or ore node within 8 m never takes the press.
	var prop_legs: Array = ["_use_nearby_placed_station()", "_activate_nearby_ankh()",
		"_activate_nearby_ancient_door()", "_activate_nearby_concord_stone()",
		"_try_target_context_interact()", "_activate_nearby_moon_gate()"]
	var last_leg: int = -1
	var legs_ok: bool = gather_at > 0
	for leg in prop_legs:
		var at: int = psrc.find("if " + str(leg) + ":")
		legs_ok = legs_ok and at > 0
		last_leg = maxi(last_leg, at)
	_check("E5 every prop / NPC menu / gate leg resolves before the gather leg (no stolen E)",
		legs_ok and gather_at > last_leg)
	var after_gather: String = psrc.substr(gather_at, psrc.find("const GATHER_REACH_M") - gather_at)
	_check("E6 the gather leg is the LAST leg of _try_interact (only its return follows)",
		gather_at > 0 and not after_gather.contains("_nearest_in_group(") and not after_gather.contains("_activate_nearby_")
			and not after_gather.contains("_use_nearby_") and not after_gather.contains("_try_target_context_interact()"))
	_check("E2 the door asks GatherReach and hands the node to HarvestService.harvest",
		psrc.contains("GatherReach.nearest_ready(hs, rel / body_r, body_r, planet_radius, GATHER_REACH_M)")
		and psrc.contains("hs.harvest(pid, node_id)"))
	_check("E3 the door toasts the yield through NotificationService (ITEM_ADDED)",
		psrc.contains("NotifKind.ITEM_ADDED") and psrc.contains("Gathered %s x%d."))
	_check("E4 refusals a diver can act on are toasted",
		psrc.contains("_harvest_refusal_text(reason)") and psrc.contains("\"too_shallow\", \"too_deep\", \"not_in_water\", \"depleted\""))

	print("WORN TRAILS + GATHER REACH: %d passed, %s" % [_pass, "ALL GREEN" if _ok else "FAILURES ABOVE"])
	quit(0 if _ok else 1)


func _max_lateral(pts: PackedVector3Array, up: Vector3, hill: Vector3, R: float) -> float:
	var side: Vector3 = up.cross(hill)
	if side.length() < 0.001:
		return 0.0
	side = side.normalized()
	var worst: float = 0.0
	for p in pts:
		worst = maxf(worst, absf(p.dot(side)) * R)
	return worst


func _check(what: String, cond: bool) -> bool:
	if cond:
		_pass += 1
		print("PASSED: %s" % what)
	else:
		_ok = false
		print("FAILED: %s" % what)
	return cond
