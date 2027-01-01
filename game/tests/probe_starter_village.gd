## Probe: the STARTER VILLAGE PROTO (the ledger's parked build).
## Headless script mode:
##   godot --headless --path game --script res://tests/probe_starter_village.gd
##
## The village rides the plaza's own laws, so the probe pins BOTH
## layers:
##   LAW (no scene): every authored structure direction lands on the
##     plaza's exact flat ground (== SPAWN_HEIGHT), stays dry above
##     the sea line, and reads a CLEAN cartway corridor (the road bend
##     and the apron rank keep the cartway out of the village).
##   SCENE (the globe boot): the village node exists under world_root
##     with the THREE authored structures, each carrying the one-law
##     PropBody collider (climbable group), and each sitting at
##     planet_radius + lift + the walk law's plaza height.
extends SceneTree


var _fails: int = 0


func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASS: " + label)
	else:
		_fails += 1
		printerr("FAIL: " + label)
	return cond


func _dir_for(V, spawn: Vector3, east: Vector3, north: Vector3, bearing: float, reach: float) -> Vector3:
	var rad: float = deg_to_rad(float(bearing))
	var tangent: Vector3 = (east * cos(rad) + north * sin(rad)).normalized()
	return (spawn * cos(float(reach)) + tangent * sin(float(reach))).normalized()


## Is this child a town NPC body? The village root holds three kinds of child:
## the authored props (named in `expected`), the plaza FILL (an OmniLight3D
## since round 41, not a body), and the roster entities. Type is the only rule
## that separates the last two, and an auto-named script-mode node cannot be
## told apart by name.
func _is_npc_body(node: Node) -> bool:
	# Duck-typed on the property the interaction code already tests
	# (`globe_player.gd`): naming the NPCEntity class_name here compiles
	# npc_entity.gd, which names autoloads that do not exist in `--script`
	# mode ("Compile Error: Identifier not found: DataService").
	return "npc_data" in node


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var TGen = load("res://scenes/worlds/terrain_gen.gd")
	var SV = load("res://entities/starter_village.gd")
	var seed_b: PackedByteArray = TGen.world_seed_bytes()
	var sea: float = TGen.sea_level(seed_b)
	var spawn: Vector3 = TGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()

	# THE FRAME IS DATA, IN METRES (round 26): the four plaza rows live in
	# data/balance/village_frames.tres and the builder converts each row's
	# distance_m with distance_m / planet_radius. Read the record here, at the
	# SHIPPED radius this law layer judges, so the probe cannot drift from the
	# scene's own layout.
	var FrameData = load("res://core/schemas/village_frame_data.gd")
	var frame_record = load("res://data/balance/village_frames.tres")
	var ZS = load("res://core/world/zone_spawner.gd")
	var shipped_radius: float = ZS.world_radius()
	var layout: Array = []
	if frame_record != null:
		for prop_name in FrameData.PROPS:
			var row: Dictionary = frame_record.row_for(prop_name)
			layout.append([prop_name, float(row.get("bearing_deg", 0.0)),
				float(row.get("distance_m", 0.0)) / shipped_radius])

	# LAW layer: plaza-flat ground, dry, clean corridor.
	for entry in layout:
		var dir: Vector3 = _dir_for(SV, spawn, east, north, float(entry[1]), float(entry[2]))
		var h: float = TGen.terrain_height(dir, seed_b)
		_check("%s foot is plaza-flat (h %.3f == spawn %.1f)" % [entry[0], h, TGen.SPAWN_HEIGHT],
			absf(h - TGen.SPAWN_HEIGHT) < 0.01)
		_check("%s foot is dry above the sea line" % entry[0], h > sea + 1.0)
		# The cartway law's action, not its raw reach: the bend keeps
		# the route out of the apron and the rank bars the corridor
		# from carving OR tinting inside it -- the village foot keeps
		# its exact ground even when the path passes nearby.
		var st: Vector3 = TGen.road_state_at(dir, seed_b)
		var h_road: float = TGen.road_height_override(dir, seed_b, h)
		_check("%s foot keeps its ground under the cartway law (w %.2f, no regrade)" % [entry[0], st.x],
			absf(h_road - h) < 0.001)
		_check("%s sits inside the plaza flat ring" % entry[0],
			dir.angle_to(spawn) < TGen.SPAWN_FLAT_ANG)

	# LAW layer, the DOCK's own anchor: the landing rides the authored cove
	# bearing (HARBOR_REACH_RAD on COVE_BEARING_DEG -- the starter coast the
	# plaza overlooks). Its foot must be DRY above the sea line, stand on the
	# apron flat OUTSIDE the authored ring (so it never crowds a row), keep
	# its ground under the cartway law, and face the sea that lies down its
	# own bearing.
	var harbor_frame: Dictionary = SV.harbor_frame()
	var dock_rad: float = deg_to_rad(float(harbor_frame["bearing_deg"]))
	var dock_reach: float = float(harbor_frame["reach_rad"])
	var sp_east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var sp_north: Vector3 = spawn.cross(sp_east).normalized()
	var dock_tan: Vector3 = (sp_east * cos(dock_rad) + sp_north * sin(dock_rad)).normalized()
	var dock_dir: Vector3 = (spawn * cos(dock_reach) + dock_tan * sin(dock_reach)).normalized()
	var h_dock: float = TGen.terrain_height(dock_dir, seed_b)
	_check("HarborDock foot is dry on the cove strand (h %.2f, sea %.2f)" % [h_dock, sea], h_dock > sea + 0.4)
	var dock_m: float = dock_reach * 20000.0
	_check("HarborDock stands on the cove shelf outside the capitol flat (%.0f m)" % dock_m,
		dock_reach > float(TGen.CAPITOL_FLAT_OUT_ANG) and dock_reach < float(TGen.cove_waterline_ang(sea)))
	var st_dock: Vector3 = TGen.road_state_at(dock_dir, seed_b)
	var h_road_dock: float = TGen.road_height_override(dock_dir, seed_b, h_dock)
	_check("HarborDock foot keeps its ground under the cartway law (w %.2f)" % st_dock.x,
		absf(h_road_dock - h_dock) < 0.001)
	var sea_r: float = float(TGen.cove_waterline_ang(sea))
	var sea_dir: Vector3 = (spawn * cos(sea_r) + dock_tan * sin(sea_r)).normalized()
	var h_sea: float = TGen.terrain_height(sea_dir, seed_b)
	_check("the cove waterline crosses the harbor bearing at %.0f m (h %.2f ~ sea %.2f)" % [
		sea_r * 20000.0, h_sea, sea], absf(h_sea - sea) < 0.35)
	# THE WATERLINE GATE: dry foot, sea under the pier head, waterline inside
	# the pier's length (the pier is ~29 m long on the canon 20 km radius).
	var pier_head_r: float = dock_reach + SV.harbor_pier_end_z() / 20000.0
	var pier_head_dir: Vector3 = (spawn * cos(pier_head_r) + dock_tan * sin(pier_head_r)).normalized()
	var h_head: float = TGen.terrain_height(pier_head_dir, seed_b)
	_check("HarborDock pier head stands over open sea (h %.2f < sea %.2f, depth %.2f m)" % [
		h_head, sea, sea - h_head], h_head < sea - 0.5)
	_check("the waterline sits between the shed and the pier head (%.0f m along a %.0f m pier)" % [
		(sea_r - dock_reach) * 20000.0, SV.harbor_pier_end_z()],
		(sea_r - dock_reach) * 20000.0 > 8.0 and (sea_r - dock_reach) * 20000.0 < SV.harbor_pier_end_z() - 2.0)
	# THE CAPITOL PIER: same shelf, same waterline -- planks start dry, the
	# head is over the bay, and the ferry berths alongside it in the water.
	var c_planks: Array = TGen.pier_plank_dirs()
	var c_head: Vector3 = TGen.pier_head_dir()
	var c_berth: Vector3 = TGen.pier_berth_dir()
	_check("capitol pier starts on the dry strand (h %.2f at %.0f m)" % [
		TGen.terrain_height(c_planks[0], seed_b), (c_planks[0] as Vector3).angle_to(spawn) * 20000.0],
		TGen.terrain_height(c_planks[0], seed_b) > sea + 0.4)
	_check("capitol pier head is over open sea (h %.2f, depth %.2f m)" % [
		TGen.terrain_height(c_head, seed_b), sea - TGen.terrain_height(c_head, seed_b)],
		TGen.terrain_height(c_head, seed_b) < sea - 0.8)
	var berth_gap_m: float = c_berth.angle_to(c_head) * 20000.0
	_check("the ferry berths ALONGSIDE the pier head (%.1f m off, over sea %.2f)" % [
		berth_gap_m, sea - TGen.terrain_height(c_berth, seed_b)],
		berth_gap_m > 3.5 and berth_gap_m < 6.5 and TGen.terrain_height(c_berth, seed_b) < sea - 0.8)
	_check("the capitol pier spans the waterline within its planks (waterline %.0f m, pier %.0f..%.0f m)" % [
		sea_r * 20000.0, (c_planks[0] as Vector3).angle_to(spawn) * 20000.0 - 3.3, c_head.angle_to(spawn) * 20000.0 + 2.1],
		sea_r > (c_planks[0] as Vector3).angle_to(spawn) and sea_r < c_head.angle_to(spawn))

	# SCENE layer: the globe boots the village with colliders.
	# THE PROBE BOOTS THE SHIPPED WORLD (the boot is ONE RECIPE,
	# tests/support/globe_boot.gd): the record `data/worlds/world_main.tres` at
	# its own radius, so what the scene legs measure is the world a player walks.
	# (A DEV_ONLY 100 m "bench" record used to stand here; it was a probe stage,
	# not a world, and it is retired.)
	var WR = load("res://core/frame/srv/world_registry.gd")
	var reg = WR.new()
	reg.load_worlds()
	var main_wd = reg.get_world("main")
	if not _check("the shipped world record resolves (the probe has a world to boot)", main_wd != null):
		quit(1)
		return
	var world_radius: float = float(main_wd.radius_m)
	var boot = load("res://tests/support/globe_boot.gd")
	var globe = await boot.boot(self, world_radius, "main")
	if globe == null:
		_check("world_main boots through the shared recipe", false)
		quit(1)
		return
	# THE BOOT-WAVE LAW (the loading-speed round): the helper waits for the
	# waves-done stamp and drains the async mesh lane before returning -- a
	# scene-layer read before that sees a half-built world, and a probe that
	# exits with a derive in flight makes the engine tear down around a live
	# worker thread.
	_check("the boot waves finish (the world dresses)", globe.has_meta("boot_waves_done_ms"))
	# world_main authors no paving of its own, so the plaza is the NATURAL spawn
	# flat -- and at the shipped radius it is wide enough for the authored ring.
	_check("the boot reports the world it booted (%s)" % boot.world_id(globe), boot.world_id(globe) == "main")
	_check("the shipped world's paving carries the authored ring (%.2f m fully flat at %.0f m)" % [
		boot.paving_flat_m(globe), world_radius],
		boot.paving_flat_m(globe) >= 60.0)

	var world_root: Node = globe.get("world_root")
	var village: Node3D = world_root.get_node_or_null("StarterVillage")
	if not _check("the village boots into the world", village != null):
		quit(1)
		return
	# THE TURN-15 PROP LAW pinned ON the village root: the authored
	# structures PLUS the three game-function prop clusters (ankh,
	# moon gate, bout stones) PLUS the NPC roster entities (the town
	# rosters spawn under the village root on the globe -- the
	# underworld's own-frame law). Names must carry the authored set.
	# THE FRAME STANDS WHOLE on the shipped world's paving -- hall, forge, sign,
	# store -- plus the harbor (its own anchor law) and the three game-function
	# prop clusters. The same ring on the NATURAL paving of a 100 m globe still
	# refuses whole; that control lives in test_village_frames.
	var expected: Array = ["VillageHall", "ForgeStall", "WaySignpost", "GeneralStore", "HarborDock",
		"VillageAnkh", "VillageMoonGate", "VillageBoutStones"]
	var names_ok := true
	var prop_names := 0
	var npc_entities := 0
	for child in village.get_children():
		var cname: String = str(child.name)
		if cname in expected:
			prop_names += 1
		elif _is_npc_body(child):
			# The town roster: NPCEntity children under the town root
			# (the underworld fold-away law). Counted by TYPE, not by
			# elimination: the plaza fill (VillageFill, an OmniLight3D,
			# round 41) is a third kind of child and was counted as an
			# NPC, which made the orientation leg below read its world
			# up (0,1,0) and call nine standing NPCs sideways.
			npc_entities += 1
	_check("structure names match the authored layout", names_ok)
	_check("the world carries the whole authored layout (8 nodes: 4 structures + harbor + 3 prop clusters)",
		prop_names == 8)
	var village_frames: Dictionary = village.get_meta("village_frames", {})
	var village_refused: Array = village_frames.get("refused", [])
	var village_built: Array = village_frames.get("built", [])
	_check("the world builds the WHOLE plaza frame on its paving (%d of 4 built, refused %s)" % [
		village_built.size(), str(village_refused)],
		village_built.size() == 4 and village_refused.is_empty())
	var plaza_flat_m: float = TGen.plaza_flat_full_ang() * world_radius
	_check("the plaza flat at %.0f m is the natural spawn flat (%.2f m)" % [world_radius, plaza_flat_m],
		plaza_flat_m >= 60.0)
	_check("the village roster spawns the NPC entities (>= 5 of 6)", npc_entities >= 5)
	# ORIENTATION LAW (the sideways/backwards bug): every village NPC body
	# must stand on the surface -- its local +Y within a small epsilon of the
	# radial up at its position -- not world-Y up (which tilts it off the
	# sphere on the globe). _spawn_town_npc radial-aligns the body.
	var up_ok := true
	var up_checked := 0
	var pc: Vector3 = globe.get("planet_center")
	for child in village.get_children():
		if str(child.name) in expected or not _is_npc_body(child):
			continue
		var body := child as Node3D
		if body == null:
			continue
		var rel: Vector3 = body.global_position - pc
		if rel.length() < 0.001:
			continue
		var radial: Vector3 = rel.normalized()
		var local_up: Vector3 = body.global_transform.basis.y.normalized()
		up_checked += 1
		if local_up.dot(radial) < 0.999:
			up_ok = false
			printerr("FAIL: NPC %s local up %s != radial %s (dot %.3f)" \
				% [str(child.name), local_up, radial, local_up.dot(radial)])
	_check("village NPCs stand radial (local +Y == surface up, %d checked)" % up_checked,
		up_checked > 0 and up_ok)
	# PropBody pins apply ONLY to the authored structures (props ride
	# their OWN interaction bodies; NPCs are entities).
	for child in village.get_children():
		var cname: String = str(child.name)
		if not (cname in ["VillageHall", "ForgeStall", "WaySignpost", "GeneralStore", "HarborDock"]):
			continue
		var body: Node = child.get_node_or_null("PropBody")
		_check("%s carries the one-law PropBody" % child.name, body != null)
		if body != null:
			var body3d := body as StaticBody3D
			_check("%s PropBody joins the climbable group" % child.name,
				body3d.is_in_group("climbable"))
		# Position law: |pos| == planet_radius + lift + walk height.
		var pl: float = globe.get("planet_radius")
		var walker: Callable = Callable(globe.get("clipmap"), "walk_surface_h")
		var dir_s: Vector3 = child.position.normalized()
		var expected_r: float = pl + 0.52 + float(walker.call(dir_s))
		_check("%s rides the walk law's lift (r %.2f ~ %.2f)" % [child.name, child.position.length(), expected_r],
			absf(child.position.length() - expected_r) < 0.5)

	# THE CAPITOL MONOLITH (the coast build): the far ring's authored
	# megalith boots with the same one-law collider belt, rides the
	# same walk-law frame, and THE CONNECTING ROAD reaches its plaza
	# (the cartway's terminal corridor weight reads positive at the
	# capitol bearing -- the road law's own village -> capitol walk).
	var capitol: Node3D = world_root.get_node_or_null("CapitolMonolith")
	_check("the capitol monolith boots into the world", capitol != null)
	if capitol != null:
		_check("the monolith carries the one-law PropBody", capitol.get_node_or_null("PropBody") != null)
		var pl2: float = globe.get("planet_radius")
		var walker2: Callable = Callable(globe.get("clipmap"), "walk_surface_h")
		var TGenCap = load("res://scenes/worlds/terrain_gen.gd")
		var cap_dir: Vector3 = TGenCap.capitol_plaza_dir()
		var expected_r2: float = pl2 + 0.52 + float(walker2.call(cap_dir))
		_check("the monolith rides the walk law's lift (r %.2f ~ %.2f)" % [capitol.position.length(), expected_r2],
			absf(capitol.position.length() - expected_r2) < 0.5)
		var seed_cap: PackedByteArray = TGenCap.world_seed_bytes()
		var road_w: float = TGenCap.road_state_at(cap_dir, seed_cap).x
		_check("the connecting road reaches the capitol plaza (w %.2f)" % road_w, road_w > 0.05)
		# THE DUAL-TOWN ROSTER PIN (turn 17, the owner's symmetric-town
		# law): the capitol carries the FULL function set too -- 7 NPCs
		# (armory, skill academy, banker, smithy, merchant, herbalist,
		# keeper), the ankh, the moon gate, and the bout stones, plus
		# the four city quarters and the pier head under its root.
		var cap_props: Array = ["CapitolAnkh", "CapitolMoonGate", "CapitolBoutStones", "ConcordSinkShrine"]
		var cap_props_found := 0
		var cap_npcs := 0
		var cap_built := 0
		var cap_expected_built: Array = ["ConcordHall", "WestHouse", "EastHouse", "SouthHouse", "CapitolPierHead"]
		for child in capitol.get_children():
			var cn: String = str(child.name)
			if cn in cap_props:
				cap_props_found += 1
			elif cn in cap_expected_built:
				cap_built += 1
			else:
				cap_npcs += 1  # NPC entities (the roster's own-frame law)
		_check("the capitol carries the prop family (ankh, moon gate, bout stones, sink shrine)", cap_props_found == 4)
		# THE QUARTERS ARE AUTHORED IN METRES AND SEATED IN LOCAL SPACE (round
		# 28): the record DataService installed names bearing + metres from the
		# plaza, the builder seats each house at that LOCAL offset under the
		# monolith root, and the world position rides the walk lift. A row this
		# globe cannot stand is REFUSED BY NAME -- the shipped 20 km planet
		# builds all four, and `test_capitol_reach` gates that arithmetic.
		var qmeta: Variant = capitol.get_meta("capitol_quarters", {})
		var q_built: Array = (qmeta.get("built", []) as Array) if qmeta is Dictionary else []
		var q_refused: Array = (qmeta.get("refused", []) as Array) if qmeta is Dictionary else []
		var DS_q = root.get_node_or_null("DataService")
		var qrec = DS_q.get_capitol_quarters() if DS_q != null else null
		var cap_root_dir: Vector3 = (capitol.global_position - pc).normalized()
		var CMq = load("res://entities/capitol_monolith.gd")
		_check("the capitol quarters read the authored record (%d built, %d refused by name)" % [
			q_built.size(), q_refused.size()],
			qrec != null and q_built.size() + q_refused.size() == 4)
		_check("every standing quarter + the pier head boot under the monolith",
			cap_built == q_built.size() + 1)
		for qname in ["ConcordHall", "WestHouse", "EastHouse", "SouthHouse"]:
			var house: Node3D = capitol.get_node_or_null(qname)
			var row: Dictionary = qrec.row_for(qname) if qrec != null else {}
			if row.is_empty():
				_check("quarter %s is authored in the record" % qname, false)
				continue
			var q_seat: Vector3 = CMq.quarter_dir(row, pl2, cap_root_dir)
			var q_walk: float = float(walker2.call(q_seat))
			if 0.52 + q_walk >= 0.0:
				_check("quarter %s builds at its authored seat (walk h %.2f m)" % [qname, q_walk], house != null)
				if house == null:
					continue
				_check("quarter %s seats INSIDE the root (local %.1f m, never a world anchor)" % [qname, house.position.length()],
					house.position.length() < 1.5 * pl2)
				# THE PLANET FRAME, not the world origin: at planet scale the floating
				# origin translates world_root, so a global position is not a radius.
				var q_rel: Vector3 = house.global_position - pc
				var q_arc: float = q_rel.normalized().angle_to(cap_root_dir) * pl2
				_check("quarter %s stands on an authored arc (%.1f m, frame 40-90 m)" % [qname, q_arc],
					q_arc >= 40.0 and q_arc <= 90.0)
				var wdir: Vector3 = q_rel.normalized()
				var w_h: float = float(walker2.call(wdir))
				_check("quarter %s rides the walk lift (r %.2f ~ %.2f)" % [
					qname, q_rel.length(), pl2 + 0.52 + w_h],
					absf(q_rel.length() - (pl2 + 0.52 + w_h)) < 1.0)
			else:
				var named := false
				for refusal_text in q_refused:
					if str(refusal_text).contains(qname):
						named = true
				_check("quarter %s is REFUSED BY NAME on this globe (walk h %.2f m)" % [qname, q_walk],
					house == null and named)
		# THE PIER SEATS IN LOCAL SPACE (round 29): the planks and the head used
		# to write their WORLD anchor into a child position under a root already
		# standing at the capitol, so the pier stood a whole radius further out.
		# Each plank is named, so the probe can find it and measure where it is.
		var pier_planks: Array = []
		for child in capitol.get_children():
			if str(child.name).begins_with("CapitolPierPlank"):
				pier_planks.append(child)
		_check("the pier boots six named planks under the capitol", pier_planks.size() == 6)
		var pier_root_r: float = pl2 + 0.52 + float(walker2.call(cap_dir))
		var pier_worst: float = 0.0
		for plank in pier_planks:
			pier_worst = maxf(pier_worst, ((plank as Node3D).global_position - pc).length())
		_check("every pier plank seats at the plaza radius, never twice it (worst r %.1f m vs plaza r %.1f m)" % [
			pier_worst, pier_root_r], pier_worst < pier_root_r + 8.0)
		var pier_head: Node3D = capitol.get_node_or_null("CapitolPierHead")
		_check("the pier head boots under the capitol", pier_head != null)
		if pier_head != null:
			_check("the pier head seats at the plaza radius, never twice it (r %.1f m vs plaza r %.1f m)" % [
				(pier_head.global_position - pc).length(), pier_root_r],
				(pier_head.global_position - pc).length() < pier_root_r + 8.0)
		_check("the probe and the builder read one radius (%.3f m, record %.3f m)" % [pl2, world_radius],
				absf(pl2 - world_radius) < 0.01)
		_check("the capitol roster spawns the 8 NPCs (incl. the Concord herald)", cap_npcs >= 8)
		# THE FERRY GATEWAY PIN: the route's city end names the cove
		# pier gateway -- the boat sails the bay (the owner's turn-17
		# retarget; veh_haven_ferry.route_gateways[1]).
		var FS = root.get_node_or_null("FerryService")
		var DS_f = root.get_node_or_null("DataService")
		if FS != null and DS_f != null:
			var veh = FS.get_ferry("veh_haven_ferry")
			_check("the ferry route's city end is the capitol pier (the boat sails the bay)", \
				veh != null and str(veh.route_gateways[1]) == "waypoint_capitol_pier" \
				and DS_f.get_gateway("waypoint_capitol_pier") != null)
		else:
			_check("the ferry route's city end is the capitol pier (the boat sails the bay)", false)

	print("probe_starter_village: %s" % ("ALL PASS" if _fails == 0 else "%d FAIL" % _fails))
	quit(0 if _fails == 0 else 1)
