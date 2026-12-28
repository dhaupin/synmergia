## test_globe_gates_guards - PLANAR-RETIREMENT STEP 3 LIVES ON THE GLOBE.
##
## world_playable was the only scene that wired the transit gates, the
## town watch, the dungeon portal, and the housing plot; the planet the
## player actually boots (globe_world) had NONE of them. This receipt
## proves the port, system by system:
##   1. GATES: the Moon Gate + the Ascent stand under world_root, joined
##      to "moon_gates", each named with a real target world and reading
##      the dev-hatch law (state 2).
##   2. GUARDS: the town watch is created from GuardData, carries a live
##      GuardAI brain, registers with EntityService, and is posted (a
##      REAL non-zero post -- the return-to-post law needs it).
##   3. PORTAL: the dungeon gateway is registered with WorldService and
##      targetable as TELEPORT (the walk-up Enter path resolves it).
##   4. HOUSING: the demo plot is registered with HousingService.
##   5. INTERACT: the globe body's E dispatch binds the village ankh
##      through the real bind_player path (and resolves a nearby gate).
##
## The S16 transit itself (conjure + scope swap) is probe_multiworld's
## scope; this receipt stops at "the gate is real and reachable".
##
## Run: godot --headless --path game --script res://tests/test_globe_gates_guards.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const TELEPORT_TYPE: int = 32  # Entity.EntityType.TELEPORT
const NPC_TYPE: int = 4  # Entity.EntityType.NPC

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_ok(msg)
	else:
		_fail(msg)
	return cond


func _init() -> void:
	call_deferred("_run")



func _run() -> void:
	print("--- GLOBE GATES/GUARDS/PORTAL/HOUSING RECEIPT ---")
	await process_frame

	await _leg_boot()
	await _leg_gates()
	await _leg_guards()
	await _leg_portal()
	await _leg_housing()
	await _leg_return_home()
	await _leg_interact()

	print("=== GLOBE GATES RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("GLOBE GATES RECEIPT PASSED")
		quit(0)
	else:
		print("GLOBE GATES RECEIPT FAILED")
		quit(1)


## Boot the globe and drain the boot waves (the world dresses).
func _leg_boot() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, 100.0)
	var packed: PackedScene = load(GLOBE_SCENE)
	if not _check(packed != null and packed.can_instantiate(), "globe scene loads"):
		return
	var globe = packed.instantiate()
	root.add_child(globe)
	var deadline: int = Time.get_ticks_msec() + 60000
	while not globe.has_meta("boot_waves_done_ms") and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(globe.has_meta("boot_waves_done_ms"), "the boot waves finish (the world dresses)")
	var clipmap = globe.get("clipmap")
	var drain_deadline: int = Time.get_ticks_msec() + 60000
	while clipmap != null and clipmap.mesh_pending() > 0 and Time.get_ticks_msec() < drain_deadline:
		await process_frame
	await process_frame


## LEG 1: the transit gates stand and read the dev-hatch law.
func _leg_gates() -> void:
	var globe := _find_globe()
	if globe == null:
		_fail("no globe for the gate leg")
		return
	var gates := get_nodes_in_group("moon_gates")
	var by_name := {}
	for g in gates:
		by_name[str(g.name)] = g
	_check(by_name.has("MoonGate"), "the Moon Gate stands on the globe")
	_check(by_name.has("AscentGate"), "the Ascent stands on the globe")
	if by_name.has("MoonGate"):
		var mg = by_name["MoonGate"]
		_check(str(mg.get("target_world")) == "moon", "the Moon Gate names the pale stone")
		_check(int(mg._law_state()) == 2, "the Moon Gate reads the dev-hatch law (state 2)")
		_check(str(mg.get_interaction_prompt()).begins_with("[E]"), "the Moon Gate speaks a prompt")
	if by_name.has("AscentGate"):
		var ag = by_name["AscentGate"]
		_check(str(ag.get("target_world")) == "underworld", "the Ascent names the Deep Root")
		_check(int(ag._law_state()) == 2, "the Ascent reads the dev-hatch law (state 2)")


## LEG 2: the town watch is live, registered, brained, and posted.
func _leg_guards() -> void:
	var globe := _find_globe()
	if globe == null:
		_fail("no globe for the guard leg")
		return
	var es = root.get_node_or_null("EntityService")
	var tm = root.get_node_or_null("TargetingManager")
	var world_root: Node = globe.get("world_root")
	var guards: Array = []
	for child in world_root.get_children():
		if child.get("guard_data") != null:
			guards.append(child)
	_check(guards.size() == 4, "the town watch stands on the globe (%d guards)" % guards.size())
	var with_ai := 0
	var registered := 0
	var posted := 0
	for g in guards:
		if g.get("_guard_ai") != null:
			with_ai += 1
		var gid: String = str(g.entity_id)
		if es != null and gid != "" and es.get_entity(gid) != null:
			registered += 1
		var data = g.get("guard_data")
		if data != null and "post_position" in data \
				and (data.post_position as Vector3).length() > 0.5:
			posted += 1
	_check(with_ai == 4, "each guard carries a live GuardAI brain (%d)" % with_ai)
	_check(registered == 4, "each guard is registered with EntityService (%d)" % registered)
	_check(posted == 4, "each guard is posted at a REAL post (the return-to-post law) (%d)" % posted)
	if tm != null and not guards.is_empty():
		var gid: String = str(guards[0].entity_id)
		_check(not tm.get_targetable(gid).is_empty(), "the guard is registered as targetable")


## LEG 3: the dungeon portal is registered + targetable as TELEPORT.
func _leg_portal() -> void:
	var ws = root.get_node_or_null("WorldService")
	var tm = root.get_node_or_null("TargetingManager")
	if ws == null:
		_fail("no WorldService for the portal leg")
		return
	# The zone the door stands in is the RECORD's own `source_zone_id`, so this
	# leg cannot go stale: it was hardcoded to "zone_village_center" before, and
	# that went red the moment the record named another zone. The record now
	# names `zone_village_center` again -- measured, not assumed: the portal
	# node stands 12 m off the plaza centre and the claim law tracks a body
	# there as `zone_village_center` (test_dungeon_portal leg 8).
	var door = load("res://data/gateways/dungeon_forest_depths_entrance.tres")
	if door == null:
		_fail("the dungeon door record loads")
		return
	var door_zone := str(door.source_zone_id)
	var found = null
	for gw in ws.get_zone_gateways(door_zone):
		if str(gw.to_zone_id) == str(door.destination_zone_id):
			found = gw
			break
	if not _check(found != null,
			"the dungeon gateway is registered with WorldService ('%s' stands in '%s')"
				% [str(door.id), door_zone]):
		return
	if tm != null:
		# The player's walk-up path asks the targeting manager for a TELEPORT
		# target at the door, so that is what is proven -- not the registry
		# KEY. The registry publishes the door's record id while the world
		# targets it under the minted `gateway_<from>_to_<to>` id, so asking by
		# id only proves which of the two names a caller happened to guess.
		var doors: Array = tm.get_targetables_by_type(TELEPORT_TYPE) \
			if tm.has_method("get_targetables_by_type") else []
		var at_door := 0
		for d in doors:
			var spot: Vector3 = d.get("position", Vector3.ZERO)
			if spot.distance_to(found.position) <= 6.0:
				at_door += 1
		_check(at_door == 1,
			"the portal is targetable as TELEPORT at the door (%d of %d teleport targets)"
				% [at_door, doors.size()])


## LEG 4: the demo housing plot is registered.
func _leg_housing() -> void:
	var dw = root.get_node_or_null("HousingService")
	if dw == null:
		_fail("no HousingService for the housing leg")
		return
	var plot: Dictionary = dw.get_plot("plot_haven_1") if dw.has_method("get_plot") else {}
	if not _check(not plot.is_empty(), "the demo plot is registered with HousingService"):
		return
	_check(str(plot.get("zone_id", "")) == "zone_village_center", "the plot rides the village zone")
	_check(int(plot.get("price", 0)) > 0, "the plot carries a purchase price")
	# Round 110 live-browser bug: the plot centre was registered in the
	# planet-centred frame (surface without world_root.global_position), 20 km
	# from the hero's seat after the floating-origin shift, so /plotinfo said
	# "No plot nearby" on the spot. The receipt measures the REAL distance.
	var globe := _find_globe()
	var wroot: Node3D = globe.get("world_root") if globe != null else null
	var player = globe.get("player") if globe != null else null
	if _check(globe != null and wroot != null and player != null, "globe + world_root + player stand for the housing leg"):
		var center: Vector3 = plot["center"]
		var reach: float = float(plot.get("radius", 10.0))
		# The demo plot centre must sit on the LIVE walk surface (world_root.
		# global_position + the planet-centred surface): the bug registered the
		# raw planet-centred surface, 20 km off after the floating-origin shift.
		var seat: Vector3 = plot.get("seat_dir", Vector3.ZERO)
		var live: Vector3 = globe.surface_global_for_dir(seat)
		_check(center.distance_to(live) < 0.05,
			"the demo plot centre sits on the live walk surface (gap %.3f m)" % center.distance_to(live))
		# A floating-origin rebase moves the planet under the stored plot
		# centres; bind_planet_frame re-seats them on the new world_root frame.
		var shift := Vector3(-500.0, 0.0, 0.0)
		wroot.position += shift
		dw.bind_planet_frame(globe)
		var shifted_center: Vector3 = plot["center"]
		_check((shifted_center - center).distance_to(shift) < 0.05,
			"a floating-origin rebase moves the plot centre with world_root (delta %s)" % str(shifted_center - center))
		wroot.position -= shift
		dw.bind_planet_frame(globe)
		center = plot["center"]
		# The catalog was read at autoload boot before the globe existed; once
		# the globe boots, every authored plot rides the live walk surface too.
		var authored: Dictionary = dw.authored_plots()
		var seated: int = 0
		for pid in authored:
			var row: Dictionary = authored[pid]
			var seat_row: Vector3 = row.get("seat_dir", Vector3.ZERO)
			var live_row: Vector3 = globe.surface_global_for_dir(seat_row)
			if (row["center"] as Vector3).distance_to(live_row) < 0.05:
				seated += 1
		_check(authored.size() == 3 and seated == authored.size(),
			"all %d catalog plots are re-seated on the live walk surface (%d)" % [authored.size(), seated])
		# The outside house stands upright on the planet and lives under
		# world_root: +Y is the radial (not lying on its side), and the interior
		# lifts 400 m along the SAME radial (not the global centre's .normalized()).
		if "gold" in player:
			player.set("gold", maxi(int(player.get("gold")), 500000))
		dw.register_test_plot("plot_globe_ring", "zone_village_center", str(player.entity_id), center, reach)
		var built: Dictionary = dw.build_house(player, "plot_globe_ring", "house_claim")
		_check(bool(built.get("ok", false)), "a house builds on the live-globe plot (reason='%s')" % str(built.get("reason", "")))
		var house = dw._house_nodes.get("plot_globe_ring") if dw.get("_house_nodes") != null else null
		if house != null and is_instance_valid(house):
			_check(house.get_parent() == wroot, "the outside house spawns under world_root (rides floating-origin rebases)")
			var radial: Vector3 = (center - wroot.global_position).normalized()
			var up: Vector3 = (house as Node3D).global_transform.basis.y.normalized()
			_check(up.dot(radial) > 0.999, "the outside house stands upright: local +Y is the planet radial (dot %.3f)" % up.dot(radial))
			_check((house as Node3D).global_position.distance_to(center) < 0.05, "the house sits on the plot centre")
		var interior = dw._ensure_interior("plot_globe_ring") if dw.has_method("_ensure_interior") else null
		if _check(interior != null and is_instance_valid(interior), "the house interior builds for the live-globe plot"):
			var radial_i: Vector3 = (center - wroot.global_position).normalized()
			var want: Vector3 = center + radial_i * 400.0
			_check(interior.get_parent() == wroot, "the house interior spawns under world_root")
			_check((interior as Node3D).global_position.distance_to(want) < 0.5,
				"the interior lifts 400 m along the plot's radial (gap %.2f m)" % (interior as Node3D).global_position.distance_to(want))
			# Enter through the real gate and stand inside: the zone seam must
			# stand down (the room sits 400 m off the plot and lands inside other
			# zones' discs -- round 110 live receipt: "Entered: Dark Highlands").
			var outside_before: Vector3 = (player as Node3D).global_position
			var entered: Dictionary = dw.enter_house(player, "plot_globe_ring")
			_check(bool(entered.get("ok", false)) and dw.is_inside(str(player.entity_id)),
				"the hero enters the live-globe house through the real gate")
			var zm = root.get_node_or_null("ZoneManager")
			if zm != null and zm.has_method("_in_house_interior"):
				_check(bool(zm.call("_in_house_interior", player)) and zm.check_seamless_transition(player) == null,
					"a body inside a house interior gets no seamless world-zone transition")
			var left: Dictionary = dw.leave_house(player)
			_check(bool(left.get("ok", false)) and not dw.is_inside(str(player.entity_id)) \
					and (player as Node3D).global_position.distance_to(outside_before) < 0.05,
				"leaving returns the hero to the outside spot with the globe seat restored")
		# Clean up the extra ring so later legs see the stock plot book.
		var plots: Dictionary = dw.get_plots()
		plots.erase("plot_globe_ring")
		for holder in ["_house_nodes", "_interior_nodes", "_furnishing_nodes"]:
			var m = dw.get(holder)
			if m is Dictionary:
				m.erase("plot_globe_ring")
		if house != null and is_instance_valid(house):
			house.queue_free()
		if interior != null and is_instance_valid(interior):
			interior.queue_free()


## LEG 4b: THE WAY HOME (round 7, live web build). The Moon Gate's hatch
## conjures the moon, the visitor lands on the regolith, and the moon's
## Earthward Gate rides the same seam back: main resolves its REAL
## world_root (in world_root_main), the scope swap calls this scene's
## receive_visitor, and the hero stands on the seat it left with the main
## planet frame, gravity and walk law. While away, the main world stands
## down: no floating-origin rebase around the far world's coordinates.
func _leg_return_home() -> void:
	var globe := _find_globe()
	if globe == null:
		_fail("no globe for the return-home leg")
		return
	var player = globe.get("player")
	var scope = root.get_node_or_null("ScopeService")
	if not _check(player != null and scope != null, "globe + ScopeService present for the return-home leg"):
		return
	var wroot: Node3D = globe.get("world_root")
	_check(wroot.is_in_group("world_root_main"), "the main world root registers in world_root_main (the home destination root)")
	var moon_gate = null
	for g in get_nodes_in_group("moon_gates"):
		if str(g.name) == "MoonGate":
			moon_gate = g
			break
	if not _check(moon_gate != null, "the Moon Gate stands on the globe for the return-home leg"):
		return
	var pid: String = str(player.entity_id)
	# Pretend the hero leaves main from a real seat: the outbound gate
	# stamps it, then the hatch conjures the moon and swaps the scope.
	var seat: Vector3 = player.global_position
	var res: Dictionary = moon_gate.try_interact(player)
	if not _check(bool(res.get("ok")) and str(scope.world_of(pid)) == "moon", "the hatch gate carries the hero to the moon"):
		return
	await process_frame
	await process_frame
	var mroot: Node3D = get_first_node_in_group("world_root_moon") as Node3D
	var moon_globe: Node = mroot.get_parent() if mroot != null else null
	if not _check(moon_globe != null and moon_globe.get_script() != null \
			and str(moon_globe.get_script().resource_path).ends_with("globe_moon.gd"),
			"the moon globe is conjured for the visit"):
		return
	_check(player.get_parent() == mroot, "the visitor renders under the moon's world root")
	_check(player.has_meta("main_return_pos") and (player.get_meta("main_return_pos") as Vector3).distance_to(seat) < 0.01,
		"leaving main stamps the home seat (main_return_pos)")
	_check(bool(globe._is_player_away()), "the main world reads the visitor as away")
	# Far-from-origin visitor coordinates (the Deep Root camp sits 2000 m
	# from the origin, past SHIFT_RADIUS): the main world must NOT rebase
	# or stamp its planet frame on the visitor.
	var pc_before: Vector3 = globe.get("planet_center")
	var shifts_before: int = int(globe.get("scene_shift_count"))
	var r_before: float = float(player.get("planet_radius"))
	player.global_position = Vector3(0.0, 2000.0, 0.0)
	globe._physics_process(1.0 / 60.0)
	globe._physics_process(1.0 / 60.0)
	_check((globe.get("planet_center") as Vector3) == pc_before and int(globe.get("scene_shift_count")) == shifts_before,
		"the main world stands down while the visitor is away (no rebase, no shift)")
	_check(absf(float(player.get("planet_radius")) - r_before) < 0.001 and absf(float(player.get("gravity_force")) - 6.0) < 0.001,
		"the away visitor keeps the moon's frame and gravity")
	# The ride home through the moon's Earthward Gate.
	var return_gate = moon_globe.get("_return_gate")
	if not _check(return_gate != null and str(return_gate.get("target_world")) == "main", "the moon's return gate names main"):
		return
	var home: Dictionary = return_gate.try_interact(player)
	_check(bool(home.get("ok")) and str(scope.world_of(pid)) == "main", "the return gate rides the seam home")
	_check(player.get_parent() == globe, "the returning hero is parented to the main scene itself (the floating-origin anchor law)")
	_check((player.global_position as Vector3).distance_to(seat) < 0.05, "the hero stands on the seat it left (%.2f m from the stamp)" % (player.global_position as Vector3).distance_to(seat))
	_check((player.get("planet_center") as Vector3) == pc_before and absf(float(player.get("planet_radius")) - float(globe.get("planet_radius"))) < 0.001,
		"the hero wears the main planet frame again")
	_check(absf(float(player.get("gravity_force")) - 20.0) < 0.001, "the hero wears the main gravity again (20 m/s^2)")
	_check(not bool(globe._is_player_away()), "the main world is awake again")
	await process_frame
	await process_frame
	_check(not is_instance_valid(moon_globe), "the moon folds back into derivation when the last visitor leaves")


## LEG 5: the globe body's E dispatch binds the village ankh + resolves a
## nearby gate. (The gate's transit itself is probe_multiworld's scope.)
func _leg_interact() -> void:
	var globe := _find_globe()
	if globe == null:
		_fail("no globe for the interact leg")
		return
	var player = globe.get("player")
	if not _check(player != null, "the globe has a local player body"):
		return
	_check(player.has_method("_try_interact"), "the globe body has the interact dispatch")
	_check(player.has_method("_activate_nearby_ankh"), "the ankh leg is wired")
	_check(player.has_method("_activate_nearby_moon_gate"), "the moon-gate leg is wired")
	# The village ankh: stand on it and press E through the real dispatch.
	var ankh = null
	for n in get_nodes_in_group("ankhs"):
		if str(n.name) == "VillageAnkh":
			ankh = n
			break
	if ankh == null:
		_fail("the VillageAnkh stands in the world")
		return
	player.global_position = (ankh as Node3D).global_position
	player._try_interact()
	_check(str(player.get("respawn_ankh_id")) != "", "pressing E binds the respawn point at the ankh")
	# The gate resolves by proximity (the dispatch's gate leg).
	player.global_position = (get_nodes_in_group("moon_gates")[0] as Node3D).global_position
	var resolved = player._nearest_in_group("moon_gates")
	_check(resolved != null, "the gate leg resolves a gate under the player")
	await _leg_gather_no_steal(player)
	await _leg_loot_pickup(player)
	globe.queue_free()
	await process_frame


## LEG 5b: a ready gatherable node in reach (the gather door's 8 m reach) must
## NOT steal E from an ankh, an NPC menu or a gate. T072 first called the gather
## leg right after ground loot, so a flower or ore node in reach took the press
## before any prop leg could see it. The station leg has no placed station in
## this receipt world; its order is pinned in test_worn_trails E5/E6.
func _leg_gather_no_steal(player) -> void:
	var hs = root.get_node_or_null("HarvestService")
	var tm = root.get_node_or_null("TargetingManager")
	if not _check(hs != null and hs.has_method("register_node") and hs.has_method("is_depleted")
			and tm != null, "HarvestService + TargetingManager present for the gather-steal leg"):
		return
	var body: Node3D = player as Node3D
	# 1. ANKH: a ready ore node at the ankh's feet.
	var ankh = null
	for n in get_nodes_in_group("ankhs"):
		if str(n.name) == "VillageAnkh":
			ankh = n
			break
	if _check(ankh != null, "the VillageAnkh stands for the gather-steal leg"):
		var at: Vector3 = (ankh as Node3D).global_position
		body.global_position = at
		var nid_a: String = str(hs.register_node("receipt_steal_ankh", "zone_starter_plains", "res_copper_ore", at, 1, 60.0))
		if _check(nid_a != "", "a ready ore node registers at the ankh seat"):
			# The first bind (above) armed the ankh's 60 s rebind cooldown; clear
			# it so THIS press is a clean bind chance the gather leg could steal.
			var times = ankh.get("_player_bind_times")
			if times is Dictionary:
				(times as Dictionary).clear()
			player.respawn_ankh_id = ""
			player._try_interact()
			_check(str(player.get("respawn_ankh_id")) != "" and not bool(hs.is_depleted(nid_a)),
				"E at the ankh binds the respawn point, not the ready node in reach (node stays ready)")
	# 2. NPC MENU: a ready ore node at a town NPC's feet.
	var npc_types: Array[int] = [NPC_TYPE]
	var info = tm.get_nearest_targetable_by_types(body.global_position, npc_types, 1.0e9)
	if _check(info != null and info.node != null and is_instance_valid(info.node) and info.node is Node3D,
			"an NPC targetable stands for the gather-steal leg"):
		var npc_pos: Vector3 = (info.node as Node3D).global_position
		body.global_position = npc_pos
		var nid_n: String = str(hs.register_node("receipt_steal_npc", "zone_starter_plains", "res_copper_ore", npc_pos, 1, 60.0))
		if _check(nid_n != "", "a ready ore node registers at the NPC seat"):
			tm.clear_target()
			player.is_targeting = false
			player._try_interact()
			var cur = tm.get_current_target()
			_check(cur != null and cur.id == info.id and bool(player.get("is_targeting")) and not bool(hs.is_depleted(nid_n)),
				"E at an NPC opens the NPC menu, not the ready node in reach (node stays ready)")
			tm.clear_target()
			player.is_targeting = false
			var menu = player.get("_action_menu")
			if menu != null and is_instance_valid(menu) and menu.has_method("close"):
				menu.close()
	# 3. GATE: a ready ore node at the Moon Gate's foot. On this 100 m bench a
	# town NPC stands 0.06 m from the gate, so the NPC action menu (6 m range)
	# would claim the press first; park that NPC 40 m out for this leg and put
	# it back after, so the GATE leg is the one on trial against the gather leg.
	var gate = null
	for g in get_nodes_in_group("moon_gates"):
		if str(g.name) == "MoonGate":
			gate = g
			break
	var scope = root.get_node_or_null("ScopeService")
	if _check(gate != null and scope != null, "the Moon Gate + ScopeService stand for the gather-steal leg"):
		var gpos: Vector3 = (gate as Node3D).global_position
		# The bench collapses the town layout: every NPC stands within a few
		# metres of the gate. Park each one 40 m out for this leg and put them
		# all back after, so the GATE leg is the one on trial against gather.
		var parked_list: Array = []
		var pc: Vector3 = player.get("planet_center") as Vector3
		# Park the NPCs AND the dungeon gateway (a TELEPORT menu target on this
		# bench) that stand within 8 m of the gate, so the NPC/gate action menu
		# leg cannot claim the press before the gate leg is reached.
		for ptype in [NPC_TYPE, TELEPORT_TYPE]:
			for tid in tm.get_targetables_by_type(int(ptype)):
				var rec = tm.get_targetable(str(tid))
				var nd = rec.get("node", null) if rec is Dictionary else null
				if nd == null or not is_instance_valid(nd) or not (nd is Node3D):
					continue
				var nd3: Node3D = nd
				if nd3.global_position.distance_to(gpos) > 8.0:
					continue
				var at: Vector3 = nd3.global_position
				var upv: Vector3 = (at - pc).normalized()
				nd3.global_position = at + upv * 40.0
				parked_list.append([nd3, at])
		tm.clear_target()
		player.is_targeting = false
		body.global_position = gpos
		var nid_g: String = str(hs.register_node("receipt_steal_gate", "zone_starter_plains", "res_copper_ore", gpos, 1, 60.0))
		if _check(nid_g != "", "a ready ore node registers at the Moon Gate seat"):
			var pid: String = str(player.entity_id)
			player._try_interact()
			_check(str(scope.world_of(pid)) == "moon" and not bool(hs.is_depleted(nid_g)),
				"E at the Moon Gate enters the gate, not the ready node in reach (node stays ready)")
			# Ride the moon's return gate home so the later legs run on main.
			var mroot: Node3D = get_first_node_in_group("world_root_moon") as Node3D
			var moon_globe: Node = mroot.get_parent() if mroot != null else null
			var return_gate = moon_globe.get("_return_gate") if moon_globe != null else null
			if return_gate != null:
				return_gate.try_interact(player)
				await process_frame
				await process_frame
			_check(str(scope.world_of(pid)) == "main", "the hero rides the return gate home after the gate leg")
		for entry in parked_list:
			var pn: Node3D = entry[0]
			if is_instance_valid(pn):
				pn.global_position = entry[1]


## LEG 6: the E dispatch picks up a real ground drop (Step 2 made the
## wildlife drop loot; the pickup leg is what closes the loop).
func _leg_loot_pickup(player) -> void:
	var gls = root.get_node_or_null("GroundLootService")
	if gls == null or not gls.has_method("create_drop"):
		_fail("no GroundLootService for the loot leg")
		return
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		_fail("no DataService for the loot leg")
		return
	gls.clear_all()
	var drop_pos: Vector3 = (player as Node3D).global_position
	var drop_id: String = gls.create_drop(drop_pos, [{"item_id": "res_iron_ore", "quantity": 2}], {"source": "receipt"})
	_check(drop_id != "", "a ground drop lands under the player")
	player._try_interact()
	_check(gls.get_drop_count() == 0, "pressing E picks the drop up (the loot leg is wired)")
	var bag = player.get("inventory_component")
	if bag != null and bag.has_method("find_item"):
		_check(bag.find_item("res_iron_ore") >= 0, "the ore landed in the bag")


func _find_globe() -> Node:
	for c in root.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("globe_world.gd"):
			return c
	return null
