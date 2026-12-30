## Regression test: the housing gaps round 109 closed (labs/mvp-status.md).
##
##   A. A REAL PLOT DOOR -- a house raises a HouseDoor on its front wall (group
##      "house_doors"). Pressing E on it (HouseDoor.try_interact) enters the
##      house through HousingService.enter_house: the body stands in the
##      interior's own planar space (planar_seat true, 400 m off the plot, an
##      exit HouseDoor in front of it). Pressing E on the exit door leaves
##      through leave_house: the body returns to the spot it came from and the
##      globe seat comes back.
##   B. DECORATIVE FURNISHING PLACEMENT -- a Hearth Kit decorative item (not a
##      station) is placed at a spot, moved, and taken back into the bag; the
##      layout rides on the persisted deed under `furnishings` beside
##      `house_tier`, and a restarted service rebuilds the house, the interior
##      and every furnishing node at its stored spot.
##   C. THE DOOR IS LOCKED TO THE OWNER AND THE VISITOR LIST -- the owner always
##      passes; a non-owner is refused "not_on_list" until a visit notes them
##      (visit_plot / plotinfo), then passes as "visitor". Every refusal names
##      its reason (unknown_plot, unowned, no_house, not_on_list).
##
## Run: godot --headless --path . --script res://tests/test_housing_door_furnishings.gd

extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")
const SVC_PATH := "res://core/services/housing_service.gd"
const PLOT_ID := "plot_hearthstone_meadow"
const OTHER_ID := "plot_saltwind_shelf"
const NO_HOUSE_PLOT := "house_door_probe_no_house"

var _passed: int = 0
var _failed: int = 0


class Body extends Node3D:
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0
	var velocity: Vector3 = Vector3.ZERO
	var planar_seat: bool = false


class EntityStub extends Node:
	var bodies: Dictionary = {}
	func get_entity(id: String):
		return bodies.get(id, null)


class NotifyStub extends Node:
	var last: String = ""
	func notify(_kind, message, _source, _key, _data, _player) -> void:
		last = str(message)


var _docs: Node = null


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- HOUSING DOOR + FURNISHINGS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _body(root_node: Node, pid: String, shown: String, gold: int = 0) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = shown
	body.gold = gold
	body.name = "Body_" + pid
	root_node.add_child(body)
	return body


## Every live node in `group` that names `plot_id`.
func _nodes_for(group: String, plot_id: String) -> Array:
	var out: Array = []
	for n in get_nodes_in_group(group):
		if n != null and is_instance_valid(n) and str(n.get_meta("plot_id", "")) == plot_id:
			out.append(n)
	return out


func _run() -> void:
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var Svc = load(SVC_PATH)
	if Svc == null:
		_fail("housing_service.gd did not load")
		_finish()
		return
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	var svc = Svc.new()
	svc.name = "HousingDoorSvc"
	root_node.add_child(svc)
	await process_frame
	await process_frame
	svc.clear_test_state()
	svc._ensure_catalog()
	_ok("housing service instance up (catalog read from data/balance)")

	var owner_id := "door_owner"
	var owner := _body(root_node, owner_id, "Owner One", 2000000)
	var stranger_id := "door_stranger"
	var stranger := _body(root_node, stranger_id, "Stranger Sam", 0)
	var outsider_id := "door_outsider"
	var outsider := _body(root_node, outsider_id, "Outsider Una", 0)
	var owner2_id := "door_owner_two"
	var owner2 := _body(root_node, owner2_id, "Owner Two", 0)
	svc.set_test_now(1700000000)

	# The real purchase and build doors (the deed exists, the house stands).
	var bought: Dictionary = svc.buy_plot(owner, PLOT_ID)
	var built: Dictionary = svc.build_house(owner, PLOT_ID, "house_cottage")
	_check(bool(bought.get("ok", false)) and bool(built.get("ok", false)),
		"buy_plot + build_house raise a cottage on %s" % PLOT_ID,
		"buy=%s build=%s" % [str(bought), str(built)])
	var plot: Dictionary = svc.get_plot(PLOT_ID)
	_check(str(plot.get("house_tier", "")) == "house_cottage" and str(plot.get("house_id", "")) == "house_%s" % PLOT_ID,
		"the plot stamps house_tier house_cottage and house_id house_%s" % PLOT_ID,
		"plot house_tier=%s house_id=%s" % [str(plot.get("house_tier", "")), str(plot.get("house_id", ""))])

	# --- A. the real plot door ------------------------------------------------
	var doors: Array = _nodes_for("house_doors", PLOT_ID)
	var front_door = null
	for d in doors:
		if not bool(d.get("inside")):
			front_door = d
	_check(front_door != null and str(front_door.get("plot_id")) == PLOT_ID,
		"the built house carries a real front HouseDoor in group house_doors (plot_id %s)" % PLOT_ID,
		"front HouseDoor missing (house_doors=%d)" % doors.size())
	if front_door == null:
		_finish()
		return
	# The door resolves /root/HousingService at runtime; this receipt owns its
	# own service instance, so hand that one to the door (the seam on HouseDoor).
	front_door.service_override = svc
	_check(str(front_door.get_interaction_prompt()) == "[E] Enter the house",
		"the front door prompt reads \"[E] Enter the house\"",
		"front prompt: %s" % str(front_door.get_interaction_prompt()))

	# Owner enters through the real door node.
	owner.global_position = plot["center"] + Vector3(0, 0, 3.0)
	var outside_pos: Vector3 = owner.global_position
	var entered: Dictionary = front_door.try_interact(owner)
	var origin: Vector3 = svc.interior_origin(PLOT_ID)
	_check(bool(entered.get("ok", false)) and bool(entered.get("inside", false)) and svc.is_inside(owner_id),
		"E on the front door enters the house (enter_house ok, is_inside true)",
		"enter returned %s" % str(entered))
	_check(svc.inside_plot(owner_id) == PLOT_ID and owner.planar_seat,
		"the body stands in the interior's own space (inside_plot=%s, planar_seat=true)" % PLOT_ID,
		"inside_plot=%s planar_seat=%s" % [svc.inside_plot(owner_id), str(owner.planar_seat)])
	var interior_nodes: Array = _nodes_for("house_interiors", PLOT_ID)
	_check(interior_nodes.size() == 1 and origin.distance_to(plot["center"]) >= 399.0,
		"one interior room stands in group house_interiors, 400 m off the plot along its radial (%.1f m)" % origin.distance_to(plot["center"]),
		"interiors=%d origin gap=%.1f" % [interior_nodes.size(), origin.distance_to(plot["center"])])
	_check(owner.global_position.distance_to(origin) < 20.0 and owner.global_position.distance_to(outside_pos) > 300.0,
		"the body moved into the room (%.2f m from the interior origin, %.1f m from where it stood)" % [
			owner.global_position.distance_to(origin), owner.global_position.distance_to(outside_pos)],
		"body at %s, origin %s, outside %s" % [str(owner.global_position), str(origin), str(outside_pos)])

	# The exit door is a real HouseDoor in the room, and E on it leaves.
	var exit_door = null
	for d in _nodes_for("house_doors", PLOT_ID):
		if bool(d.get("inside")):
			exit_door = d
	if exit_door != null:
		exit_door.service_override = svc
	_check(exit_door != null and exit_door.get_parent() == interior_nodes[0]
			and str(exit_door.get_interaction_prompt()) == "[E] Leave the house",
		"the interior carries its own exit HouseDoor (\"[E] Leave the house\")",
		"exit door=%s parent ok=%s" % [str(exit_door != null), str(exit_door != null and interior_nodes.size() > 0 and exit_door.get_parent() == interior_nodes[0])])
	var again: Dictionary = svc.enter_house(owner, PLOT_ID)
	_check(str(again.get("reason", "")) == "already_inside",
		"enter_house while already inside is refused \"already_inside\"",
		"second enter returned %s" % str(again))
	var left: Dictionary = {}
	if exit_door != null:
		left = exit_door.try_interact(owner)
	_check(bool(left.get("ok", false)) and not svc.is_inside(owner_id)
			and not owner.planar_seat and owner.global_position.distance_to(outside_pos) < 0.05,
		"E on the exit door leaves: back at the outside spot, globe seat restored, is_inside false",
		"leave=%s inside=%s planar_seat=%s gap=%.2f" % [str(left), str(svc.is_inside(owner_id)), str(owner.planar_seat), owner.global_position.distance_to(outside_pos)])
	var left_again: Dictionary = svc.leave_house(owner)
	_check(str(left_again.get("reason", "")) == "not_inside" and str(left_again.get("message", "")) != "",
		"leave_house outside is refused \"not_inside\" with a sentence",
		"second leave returned %s" % str(left_again))

	# --- C. the lock: owner + visitor list only, refusal names the reason -----
	var unowned: Dictionary = svc.can_enter_house(owner, OTHER_ID)
	_check(str(unowned.get("reason", "")) == "unowned" and str(unowned.get("message", "")) != "",
		"entering on an unowned plot is refused \"unowned\" with a sentence",
		"unowned can_enter: %s" % str(unowned))
	var unknown: Dictionary = svc.can_enter_house(owner, "plot_does_not_exist")
	_check(str(unknown.get("reason", "")) == "unknown_plot",
		"entering on an unknown plot is refused \"unknown_plot\"",
		"unknown can_enter: %s" % str(unknown))
	var owner_gate: Dictionary = svc.can_enter_house(owner, PLOT_ID)
	_check(bool(owner_gate.get("ok", false)) and str(owner_gate.get("role", "")) == "owner",
		"the owner passes the door gate as \"owner\" even with an empty visitor list",
		"owner gate: %s" % str(owner_gate))
	var refused_pos: Vector3 = stranger.global_position
	var locked_gate: Dictionary = svc.can_enter_house(stranger, PLOT_ID)
	_check(not bool(locked_gate.get("ok", true)) and str(locked_gate.get("reason", "")) == "not_on_list"
			and str(locked_gate.get("message", "")).to_lower().contains("locked"),
		"a non-owner not on the list is refused \"not_on_list\" and the sentence names the locked door",
		"stranger gate: %s" % str(locked_gate))
	var locked_press: Dictionary = front_door.try_interact(stranger)
	_check(not bool(locked_press.get("ok", true)) and str(locked_press.get("reason", "")) == "not_on_list"
			and not svc.is_inside(stranger_id) and stranger.global_position.distance_to(refused_pos) < 0.01,
		"E on the door as a stranger is refused \"not_on_list\" and moves nothing",
		"stranger press: %s inside=%s" % [str(locked_press), str(svc.is_inside(stranger_id))])
	# A visit notes the stranger on the list, and then the same door lets them in.
	var visited: Dictionary = svc.visit_plot(stranger, PLOT_ID)
	var visitor_gate: Dictionary = svc.can_enter_house(stranger, PLOT_ID)
	_check(bool(visited.get("ok", false)) and bool(visitor_gate.get("ok", false)) and str(visitor_gate.get("role", "")) == "visitor",
		"after visit_plot notes them, the same stranger passes as \"visitor\"",
		"visit=%s gate=%s" % [str(visited), str(visitor_gate)])
	stranger.global_position = plot["center"] + Vector3(1.0, 0, 3.0)
	var stranger_out: Vector3 = stranger.global_position
	var visitor_entered: Dictionary = front_door.try_interact(stranger)
	_check(bool(visitor_entered.get("ok", false)) and svc.is_inside(stranger_id) and stranger.planar_seat
			and stranger.global_position.distance_to(origin) < 20.0,
		"the listed visitor enters through the same front door",
		"visitor enter: %s inside=%s" % [str(visitor_entered), str(svc.is_inside(stranger_id))])
	var visitor_left: Dictionary = exit_door.try_interact(stranger) if exit_door != null else {}
	_check(bool(visitor_left.get("ok", false)) and not svc.is_inside(stranger_id)
			and stranger.global_position.distance_to(stranger_out) < 0.05 and not stranger.planar_seat,
		"the listed visitor leaves through the exit door, back to their outside spot",
		"visitor leave: %s gap=%.2f" % [str(visitor_left), stranger.global_position.distance_to(stranger_out)])
	var still_locked: Dictionary = svc.can_enter_house(outsider, PLOT_ID)
	_check(str(still_locked.get("reason", "")) == "not_on_list" and not bool(still_locked.get("ok", true)),
		"a second non-owner who never visited is still refused \"not_on_list\"",
		"outsider gate: %s" % str(still_locked))

	# A plot with no house refuses by name too.
	svc.register_test_plot(NO_HOUSE_PLOT, "test_zone", owner2_id)
	var no_house_gate: Dictionary = svc.can_enter_house(owner2, NO_HOUSE_PLOT)
	_check(str(no_house_gate.get("reason", "")) == "no_house" and str(no_house_gate.get("message", "")) != "",
		"a deed with no house built refuses the door \"no_house\" with a sentence",
		"no-house gate: %s" % str(no_house_gate))

	# --- B. decorative furnishing placement -----------------------------------
	var bag := InvComp.new()
	bag.set_owner_id(owner_id)
	inv_svc.register_inventory(owner_id, bag)
	var chair = ds.get_item("furn_wooden_chair")
	var bed = ds.get_item("furn_plank_bed")
	var anvil = ds.get_item("furn_anvil_iron")
	if chair == null or bed == null or anvil == null:
		_fail("fixture furnishings missing from the catalog")
		_finish()
		return
	bag.add_item(chair, 3)
	bag.add_item(bed, 1)
	bag.add_item(anvil, 1)
	_check(svc.is_decorative_furnishing("furn_wooden_chair") and svc.is_decorative_furnishing("furn_plank_bed")
			and svc.is_decorative_furnishing("furn_fireplace_stone") and not svc.is_decorative_furnishing("furn_anvil_iron")
			and not svc.is_decorative_furnishing("item_brass_fitting"),
		"the decorative law accepts Hearth Kit furnishings and refuses stations and plain items",
		"decorative law disagree: anvil=%s chair=%s" % [str(svc.is_decorative_furnishing("furn_anvil_iron")), str(svc.is_decorative_furnishing("furn_wooden_chair"))])

	var placed_events: Array = []
	var on_placed := func(pid, plot_id, index, fid): placed_events.append("%s:%s:%d:%s" % [str(pid), str(plot_id), int(index), str(fid)])
	svc.furnishing_placed.connect(on_placed)
	var p1: Dictionary = svc.place_furnishing(owner, PLOT_ID, "furn_wooden_chair", Vector2(1.0, -1.0))
	var p2: Dictionary = svc.place_furnishing(owner, PLOT_ID, "furn_wooden_chair", Vector2(-1.0, 1.0))
	if svc.furnishing_placed.is_connected(on_placed):
		svc.furnishing_placed.disconnect(on_placed)
	_check(bool(p1.get("ok", false)) and bool(p2.get("ok", false)) and int(p1.get("index", -1)) == 0 and int(p2.get("index", -1)) == 1,
		"two chairs are placed at spots inside the room (index 0 and 1), one bag unit each",
		"place results: %s / %s" % [str(p1), str(p2)])
	_check(int(bag.count_item("furn_wooden_chair")) == 1 and placed_events == [
			"%s:%s:0:furn_wooden_chair" % [owner_id, PLOT_ID], "%s:%s:1:furn_wooden_chair" % [owner_id, PLOT_ID]],
		"the bag lost 2 chairs and furnishing_placed fired once per placement",
		"bag chairs=%d events=%s" % [int(bag.count_item("furn_wooden_chair")), str(placed_events)])
	var layout: Array = svc.furnishings_for(PLOT_ID)
	_check(layout.size() == 2 and str(layout[0].get("furnishing_id", "")) == "furn_wooden_chair"
			and is_equal_approx(float(layout[0].get("x", 99.0)), 1.0) and is_equal_approx(float(layout[0].get("z", 99.0)), -1.0),
		"furnishings_for returns the layout with the authored spot (1.0, -1.0)",
		"layout=%s" % str(layout))
	var chair_nodes: Array = _nodes_for("placed_furnishings", PLOT_ID)
	var room_nodes: Array = _nodes_for("house_interiors", PLOT_ID)
	_check(chair_nodes.size() == 2 and room_nodes.size() == 1 and chair_nodes[0].get_parent() == room_nodes[0],
		"two furniture nodes stand inside the room (group placed_furnishings, child of the interior)",
		"furniture nodes=%d" % chair_nodes.size())

	# Move the first chair.
	var moved_events: Array = []
	var on_moved := func(pid, plot_id, index): moved_events.append("%s:%s:%d" % [str(pid), str(plot_id), int(index)])
	svc.furnishing_moved.connect(on_moved)
	var node0_before = chair_nodes[0]
	var moved: Dictionary = svc.move_furnishing(owner, PLOT_ID, 0, Vector2(-1.2, 0.8))
	if svc.furnishing_moved.is_connected(on_moved):
		svc.furnishing_moved.disconnect(on_moved)
	var want_node_pos: Vector3 = origin + Vector3(-1.2, 0.5, 0.8)
	_check(bool(moved.get("ok", false)) and moved_events == ["%s:%s:0" % [owner_id, PLOT_ID]]
			and is_equal_approx(float(svc.furnishings_for(PLOT_ID)[0].get("x", 99.0)), -1.2)
			and is_equal_approx(float(svc.furnishings_for(PLOT_ID)[0].get("z", 99.0)), 0.8)
			and node0_before != null and node0_before.global_position.distance_to(want_node_pos) < 0.05,
		"move_furnishing moves chair #0 to (-1.2, 0.8): layout and room node both moved, signal fired",
		"move=%s layout=%s gap=%.2f" % [str(moved), str(svc.furnishings_for(PLOT_ID)),
			(node0_before.global_position.distance_to(want_node_pos) if node0_before != null else -1.0)])

	# Take the second chair back into the bag.
	var uid_taken := int(layout[1].get("uid", 0)) if layout.size() > 1 else 0
	var taken_events: Array = []
	var on_taken := func(pid, plot_id, index, fid): taken_events.append("%s:%s:%d:%s" % [str(pid), str(plot_id), int(index), str(fid)])
	svc.furnishing_taken.connect(on_taken)
	var taken: Dictionary = svc.take_furnishing(owner, PLOT_ID, 1)
	if svc.furnishing_taken.is_connected(on_taken):
		svc.furnishing_taken.disconnect(on_taken)
	var uid_still_live := false
	for n in _nodes_for("placed_furnishings", PLOT_ID):
		if int(n.get_meta("uid", -1)) == uid_taken:
			uid_still_live = true
	_check(bool(taken.get("ok", false)) and str(taken.get("furnishing_id", "")) == "furn_wooden_chair"
			and int(bag.count_item("furn_wooden_chair")) == 2 and svc.furnishings_for(PLOT_ID).size() == 1
			and _nodes_for("placed_furnishings", PLOT_ID).size() == 1
			and not uid_still_live and taken_events == ["%s:%s:1:furn_wooden_chair" % [owner_id, PLOT_ID]],
		"take_furnishing takes chair #1 back into the bag, removes its node and fires furnishing_taken",
		"take=%s bag=%d layout=%d nodes=%d live=%s" % [str(taken), int(bag.count_item("furn_wooden_chair")),
			svc.furnishings_for(PLOT_ID).size(), _nodes_for("placed_furnishings", PLOT_ID).size(), str(uid_still_live)])

	# Refusals name their reasons.
	var r_stranger: Dictionary = svc.place_furnishing(stranger, PLOT_ID, "furn_wooden_chair", Vector2.ZERO)
	var r_station: Dictionary = svc.place_furnishing(owner, PLOT_ID, "furn_anvil_iron", Vector2.ZERO)
	var r_missing: Dictionary = svc.place_furnishing(owner, PLOT_ID, "furn_coat_rack", Vector2.ZERO)
	var r_bounds: Dictionary = svc.place_furnishing(owner, PLOT_ID, "furn_wooden_chair", Vector2(2.0, 0.0))
	var r_move_idx: Dictionary = svc.move_furnishing(owner, PLOT_ID, 9, Vector2.ZERO)
	var r_take_idx: Dictionary = svc.take_furnishing(owner, PLOT_ID, 9)
	var r_move_stranger: Dictionary = svc.move_furnishing(stranger, PLOT_ID, 0, Vector2.ZERO)
	var r_take_stranger: Dictionary = svc.take_furnishing(stranger, PLOT_ID, 0)
	var r_no_house: Dictionary = svc.place_furnishing(owner2, NO_HOUSE_PLOT, "furn_wooden_chair", Vector2.ZERO)
	_check(str(r_stranger.get("reason", "")) == "not_owner" and str(r_station.get("reason", "")) == "not_decorative"
			and str(r_missing.get("reason", "")) == "item_not_in_bag" and str(r_bounds.get("reason", "")) == "out_of_bounds"
			and str(r_move_idx.get("reason", "")) == "no_such_furnishing" and str(r_take_idx.get("reason", "")) == "no_such_furnishing"
			and str(r_move_stranger.get("reason", "")) == "not_owner" and str(r_take_stranger.get("reason", "")) == "not_owner"
			and str(r_no_house.get("reason", "")) == "no_house",
		"place/move/take refusals name their reasons (not_owner, not_decorative, item_not_in_bag, out_of_bounds, no_such_furnishing, no_house)",
		"refusals: %s / %s / %s / %s / %s / %s / %s / %s / %s" % [str(r_stranger.get("reason", "")), str(r_station.get("reason", "")),
			str(r_missing.get("reason", "")), str(r_bounds.get("reason", "")), str(r_move_idx.get("reason", "")), str(r_take_idx.get("reason", "")),
			str(r_move_stranger.get("reason", "")), str(r_take_stranger.get("reason", "")), str(r_no_house.get("reason", ""))])
	_check(int(bag.count_item("furn_wooden_chair")) == 2 and int(bag.count_item("furn_anvil_iron")) == 1
			and svc.furnishings_for(PLOT_ID).size() == 1,
		"refused placements and takes leave the bag and the layout untouched",
		"bag chairs=%d anvil=%d layout=%d" % [int(bag.count_item("furn_wooden_chair")), int(bag.count_item("furn_anvil_iron")), svc.furnishings_for(PLOT_ID).size()])

	# The chat verbs drive the same doors (handle_housing_command).
	var entity_stub := EntityStub.new()
	entity_stub.bodies = {owner_id: owner, stranger_id: stranger}
	var notify_stub := NotifyStub.new()
	svc.set_service_override("EntityService", entity_stub)
	svc.set_service_override("NotificationService", notify_stub)
	var cmd_place: bool = svc.handle_housing_command(owner_id, "placefurnishing", ["furn_plank_bed", "0.6", "-0.4"])
	var place_msg := notify_stub.last
	var cmd_move: bool = svc.handle_housing_command(owner_id, "movefurnishing", ["1", "-1.0", "0.5"])
	var move_msg := notify_stub.last
	var layout_now: Array = svc.furnishings_for(PLOT_ID)
	_check(cmd_place and cmd_move and layout_now.size() == 2
			and str(layout_now[0].get("furnishing_id", "")) == "furn_wooden_chair"
			and is_equal_approx(float(layout_now[0].get("x", 99.0)), -1.0) and is_equal_approx(float(layout_now[0].get("z", 99.0)), 0.5)
			and str(layout_now[1].get("furnishing_id", "")) == "furn_plank_bed"
			and int(bag.count_item("furn_plank_bed")) == 0,
		"/placefurnishing and /movefurnishing drive the real doors (%s | %s)" % [place_msg, move_msg],
		"chat commands: place=%s move=%s layout=%s bag bed=%d" % [str(cmd_place), str(cmd_move), str(layout_now), int(bag.count_item("furn_plank_bed"))])
	var plotinfo_ok: bool = svc.handle_housing_command(owner_id, "plotinfo", [])
	_check(plotinfo_ok and notify_stub.last.contains("furnishings: 2") and notify_stub.last.contains("house: house_cottage"),
		"/plotinfo reports the house tier and furnishings count (%s)" % notify_stub.last,
		"/plotinfo said: %s" % notify_stub.last)

	# --- B2. the deed carries the layout; a restarted service restores it -----
	var raw_deed: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	var saved_deed: Dictionary = (raw_deed as Dictionary).get(PLOT_ID, {}) if raw_deed is Dictionary else {}
	var saved_layout: Array = saved_deed.get("furnishings", [])
	_check(str(saved_deed.get("house_tier", "")) == "house_cottage" and saved_layout.size() == 2
			and str(saved_layout[1].get("furnishing_id", "")) == "furn_plank_bed",
		"the persisted deed (housing:owned) stores house_tier and the 2-entry furnishing layout",
		"stored deed: %s" % str(saved_deed))

	# Free the first service's nodes, then boot a new service on the SAME store.
	svc.clear_test_state()
	await process_frame
	await process_frame
	_check(_nodes_for("house_interiors", PLOT_ID).is_empty() and _nodes_for("placed_furnishings", PLOT_ID).is_empty(),
		"releasing the service freed its house, interior and furnishing nodes",
		"leftovers: interiors=%d furnishings=%d" % [_nodes_for("house_interiors", PLOT_ID).size(), _nodes_for("placed_furnishings", PLOT_ID).size()])
	var restart = Svc.new()
	restart.name = "HousingDoorRestart"
	root_node.add_child(restart)
	await process_frame
	await process_frame
	await process_frame
	var r_plot: Dictionary = restart.get_plot(PLOT_ID)
	var r_layout: Array = restart.furnishings_for(PLOT_ID)
	_check(str(r_plot.get("house_tier", "")) == "house_cottage" and r_plot.has("house_id")
			and r_layout.size() == 2 and is_equal_approx(float(r_layout[0].get("x", 99.0)), -1.0)
			and is_equal_approx(float(r_layout[0].get("z", 99.0)), 0.5)
			and str(r_layout[1].get("furnishing_id", "")) == "furn_plank_bed"
			and is_equal_approx(float(r_layout[1].get("x", 99.0)), 0.6) and is_equal_approx(float(r_layout[1].get("z", 99.0)), -0.4),
		"a restarted service reads the deed: house_tier house_cottage and the moved layout survives reload",
		"restart plot=%s layout=%s" % [str(r_plot), str(r_layout)])
	# Give the deferred restore a couple of frames to spawn the nodes.
	await process_frame
	await process_frame
	await process_frame
	var r_origin: Vector3 = restart.interior_origin(PLOT_ID)
	var r_front = null
	for d in _nodes_for("house_doors", PLOT_ID):
		if not bool(d.get("inside")):
			r_front = d
	var r_interiors: Array = _nodes_for("house_interiors", PLOT_ID)
	var r_furn: Array = _nodes_for("placed_furnishings", PLOT_ID)
	var chair_at_ok := false
	var bed_at_ok := false
	for n in r_furn:
		var fid := str(n.get_meta("furnishing_id", ""))
		if fid == "furn_wooden_chair" and n.global_position.distance_to(r_origin + Vector3(-1.0, 0.5, 0.5)) < 0.05:
			chair_at_ok = true
		if fid == "furn_plank_bed" and n.global_position.distance_to(r_origin + Vector3(0.6, 0.5, -0.4)) < 0.05:
			bed_at_ok = true
	if r_front != null:
		r_front.service_override = restart
	_check(r_front != null and r_interiors.size() == 1 and r_furn.size() == 2 and chair_at_ok and bed_at_ok
			and str(r_front.get_interaction_prompt()) == "[E] Enter the house",
		"the restart rebuilt the house door, the interior and both furnishing nodes at their stored spots",
		"restart nodes: front=%s interiors=%d furn=%d chair_at=%s bed_at=%s" % [str(r_front != null), r_interiors.size(), r_furn.size(), str(chair_at_ok), str(bed_at_ok)])
	var r_owner_gate: Dictionary = restart.can_enter_house(owner, PLOT_ID)
	var r_visitor_gate: Dictionary = restart.can_enter_house(stranger, PLOT_ID)
	var r_outsider_gate: Dictionary = restart.can_enter_house(outsider, PLOT_ID)
	_check(bool(r_owner_gate.get("ok", false)) and str(r_owner_gate.get("role", "")) == "owner"
			and bool(r_visitor_gate.get("ok", false)) and str(r_visitor_gate.get("role", "")) == "visitor"
			and str(r_outsider_gate.get("reason", "")) == "not_on_list",
		"the lock survives reload: owner and listed visitor pass, the unlisted outsider is refused \"not_on_list\"",
		"restart gates: owner=%s visitor=%s outsider=%s" % [str(r_owner_gate), str(r_visitor_gate), str(r_outsider_gate)])
	if r_front != null:
		var r_enter: Dictionary = r_front.try_interact(owner)
		_check(bool(r_enter.get("ok", false)) and restart.is_inside(owner_id) and owner.planar_seat
				and owner.global_position.distance_to(restart.interior_origin(PLOT_ID)) < 20.0,
			"the rebuilt front door enters the rebuilt interior for the owner",
			"restart enter: %s" % str(r_enter))
		var r_exit: Dictionary = restart.leave_house(owner)
		if bool(r_exit.get("ok", false)):
			owner.planar_seat = false
	_check(not restart.is_inside(owner_id),
		"leave_house brings the body back out of the rebuilt interior",
		"still inside after leave")

	# --- clean up -------------------------------------------------------------
	restart.clear_test_state()
	await process_frame
	await process_frame
	root_node.remove_child(restart)
	restart.free()
	inv_svc.unregister_inventory(owner_id)
	for n in [entity_stub, notify_stub, owner, stranger, outsider, owner2]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	_finish()
