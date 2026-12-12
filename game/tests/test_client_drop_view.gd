## test_client_drop_view.gd - a joined client DRAWS a drop it can already pick up.
##
## Run: sh ./scripts/godot_test_runner.sh test_client_drop_view -j 1
##
## Round 85 gave a joined client a read-only mirror of the host's ground drops
## (`test_net_drop_replication`): it can name the nearest drop and ask the host to
## lift it. It still drew NOTHING, so a player pressed a prompt for something that
## was not on the ground.
##
## This gate opens with the pre-fix count: with the mirror naming the host's one
## drop, the client's tree draws ZERO markers. It then pins the law
## `NetDropView` states: one marker per mirrored row, the OFFLINE look
## (`LootDropVisual`, named `LootDrop_<id>`, 0.05 m over the published point), the
## row's own count as its label, and a marker leaves with its row. The view is
## READ-ONLY: the pickup still goes through the host, and a HOST view draws
## nothing because the host draws its own ground through the service.
##
## Two sessions in ONE process on loopback is the harness. What this does NOT
## hold: two machines, and a draw receipt for two separate CLIENTS -- the two-view
## leg below proves one view per side, which is the same law.
extends SceneTree

const PORT: int = 18231
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const POTION: String = "potion_health_small"
## The offline lift `GroundLootService._attach_visual` gives its pile.
const LIFT_M: float = 0.05
const TOL_M: float = 0.001
const LootIntentGate = preload("res://core/net/loot_intent_gate.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _gls: Node = null
var _isvc: Node = null
var _guest_body = null
var _guest_inv = null
var _guest_peer: int = 0
var _view = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== CLIENT DROP VIEW ===")
	_gls = root.get_node_or_null("GroundLootService")
	_isvc = root.get_node_or_null("InventoryService")
	_assert(_gls != null and _gls.has_method("create_drop"),
		"the ground-loot service can spawn a host drop")
	if _gls == null or _isvc == null:
		_finish()
		return

	_host = NetSession.new()
	_host.agent_id = HERO
	var h: Dictionary = _host.host(PORT, SECRET)
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	if not bool(h.get("ok", false)):
		_finish()
		return
	_client = NetSession.new()
	_client.agent_id = GUEST
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	_assert(_drive(4000), "the client's handshake completes")
	if not bool(_client.status().get("joined", false)):
		_finish()
		return
	var peers: Array = _host.peer_ids()
	_guest_peer = int(peers[0]) if not peers.is_empty() else 0
	_assert(_guest_peer != 0, "the host's roster names the guest peer (%d)" % _guest_peer)
	_guest_body = _mk_body(GUEST)
	_guest_inv = _mk_inventory(GUEST)
	var seat: Dictionary = _host.bind_seat_body(_guest_peer, _guest_body)
	_assert(bool(seat.get("ok", false)),
		"the host seats the guest's own body (%s)" % str(seat.get("reason", "")))

	# --- A. THE DEFECT: the mirror names a drop the client never draws -------
	var at: Vector3 = _guest_body.global_position + Vector3(0.0, 0.0, 1.0)
	var drop_a: String = str(_gls.create_drop(at,
		[{"item_id": POTION, "quantity": 3}], {"source": "enemy"}))
	_assert(drop_a != "", "a kill's drop lands on the host's ground")
	var seen := _drive_until(func() -> bool: return _client.has_drop(drop_a), 4000)
	_assert(seen, "the joined client's mirror names the host's drop")
	if not seen:
		_finish()
		return
	var before_drawn := _drawn_markers()
	_assert(before_drawn == 0,
		"the joined client DRAWS nothing for that drop (%d markers before the view)" % before_drawn)

	# --- B. one view, one marker, the offline look --------------------------
	_view = NetDropView.mount(_client)
	_assert(_view != null, "the view mounts on the tree")
	if _view == null:
		_finish()
		return
	_assert(_view.draws_the_mirror(), "a joined side is the side that draws the mirror")
	_assert(_view.drawn_count() == 1,
		"the view draws the mirror's one row (%d markers)" % _view.drawn_count())
	_assert(_view.drawn_ids() == [drop_a],
		"the marker is keyed by the host's drop id (%s)" % str(_view.drawn_ids()))
	var marker: Node = _view.marker_for(drop_a)
	_assert(marker != null, "the marker node exists")
	if marker != null:
		_assert(str(marker.name) == "LootDrop_%s" % drop_a,
			"the marker carries the offline name law (%s)" % str(marker.name))
		var want: Vector3 = at + Vector3(0.0, LIFT_M, 0.0)
		var got: Vector3 = _view.marker_position(drop_a)
		_assert(got.distance_to(want) <= TOL_M,
			"the marker stands on the host's point + the offline lift (%s vs %s, %.4f m)" % [
				str(got), str(want), got.distance_to(want)])
	var label := _item_label_of(marker)
	_assert(label == "1 item(s)",
		"the marker says what the client KNOWS: the row count (%s)" % label)
	_assert(_drawn_markers() == 1,
		"the tree holds exactly one drawn marker (%d)" % _drawn_markers())

	# --- C. a HOST view draws nothing (the host draws its own ground) -------
	# On its OWN home node: `mount` re-binds the one view a parent carries, so a
	# host view mounted on the root would silently re-point the client's view at
	# the host session (measured on the first run of this gate).
	var host_home := Node3D.new()
	host_home.name = "HostSideHome"
	root.add_child(host_home)
	var host_view: Node3D = NetDropView.mount(_host, host_home)
	_assert(host_view != null, "a view binds to the host side too")
	_assert(_view.draws_the_mirror(),
		"mounting a host view elsewhere leaves the client's view as the client's")
	if host_view != null:
		_assert(not host_view.draws_the_mirror(), "a host side does not draw the mirror")
		_assert(host_view.drawn_count() == 0,
			"the host's view draws nothing (%d markers)" % host_view.drawn_count())

	# --- D. a lifted row takes its marker with it --------------------------
	SkillIntentGate.install(_client)
	_assert(LootIntentGate.role() == "joined",
		"the loot gate reads the one live session ('%s')" % LootIntentGate.role())
	_gls.try_pickup(_guest_body, drop_a)
	var ack_ok := _drive_until(func() -> bool:
		return str(_client.last_loot_ack.get("drop_id", "")) == drop_a, 4000)
	_assert(ack_ok, "the host's verdict arrives for the drawn drop")
	_assert(_held_of(_guest_inv, POTION) == 3,
		"the bag holds the host's 3 after the settle (%d)" % _held_of(_guest_inv, POTION))
	var gone := _drive_until(func() -> bool: return _view.drawn_count() == 0, 4000)
	_assert(gone, "the lifted drop's marker leaves the view (%d left)" % _view.drawn_count())
	# `queue_free` lands on the next processed frame, and the drive loop polls
	# sockets without one, so the tree is read after a frame.
	await process_frame
	_assert(_drawn_markers() == 0,
		"the tree holds no orphan marker after the lift (%d)" % _drawn_markers())

	# --- E. a host sweep also clears the client's markers -------------------
	var drop_b: String = str(_gls.create_drop(at,
		[{"item_id": POTION, "quantity": 2}], {"source": "enemy"}))
	_assert(drop_b != "", "a second drop lands")
	var seen_b := _drive_until(func() -> bool: return _view.drawn_count() == 1, 4000)
	_assert(seen_b, "the second drop is drawn (%d markers)" % _view.drawn_count())
	var label_b := _item_label_of(_view.marker_for(drop_b))
	_assert(label_b == "1 item(s)", "the second marker carries its own row count (%s)" % label_b)
	_gls.clear_all()
	var cleared := _drive_until(func() -> bool: return _view.drawn_count() == 0, 4000)
	_assert(cleared, "a swept drop leaves the view (%d markers)" % _view.drawn_count())

	# --- F. two views keep their own markers -------------------------------
	var drop_c: String = str(_gls.create_drop(at,
		[{"item_id": POTION, "quantity": 1}], {"source": "enemy"}))
	_assert(drop_c != "", "a third drop lands")
	_drive_until(func() -> bool: return _view.drawn_count() == 1, 4000)
	var second_home := Node3D.new()
	second_home.name = "SecondSideHome"
	root.add_child(second_home)
	var second: Node3D = NetDropView.new()
	second.name = "NetDropViewSecond"
	second_home.add_child(second)
	second.bind(_client)
	_assert(second.drawn_count() == 1,
		"a second view draws its own marker (%d)" % second.drawn_count())
	_assert(_view.drawn_count() == 1,
		"the first view keeps its own marker (%d)" % _view.drawn_count())
	NetDropView.unmount(second_home)
	await process_frame
	_assert(_view.drawn_count() == 1,
		"dropping one view leaves the other standing (%d)" % _view.drawn_count())

	# --- G. the view is read-only -----------------------------------------
	# A read-only view draws exactly what the host holds: it cannot add a drop
	# to the host's ground, so the counts must agree.
	_assert(_view.drawn_count() == int(_gls.get_drop_count()),
		"the view draws exactly the host's ground (%d drawn, %d held)" % [
			_view.drawn_count(), int(_gls.get_drop_count())])

	NetDropView.unmount()
	_client.close("test done")
	_host.close("test done")
	SkillIntentGate.clear()
	LootIntentGate.clear()
	_finish()


# --- helpers ---------------------------------------------------------------

## Every drawn drop marker in the tree, by the offline naming law. This is the
## count a PLAYER sees, independent of any view's own bookkeeping.
func _drawn_markers() -> int:
	var n := 0
	for node in root.find_children("LootDrop_*", "", true, false):
		if node is Node3D and node.is_inside_tree():
			n += 1
	return n


func _item_label_of(marker: Node) -> String:
	if marker == null:
		return ""
	var label = marker.get_node_or_null("ItemsLabel")
	if label is Label3D:
		return str((label as Label3D).text)
	return ""


func _mk_body(id: String):
	var p = load("res://tests/support/reward_player_stub.gd").new()
	p.entity_id = id
	p.display_name = id
	root.add_child(p)
	p.global_position = Vector3(0.5, 0.0, 0.5)
	return p


func _mk_bag():
	var inv = load("res://core/components/inventory_component.gd").new()
	root.add_child(inv)
	return inv


func _mk_inventory(id: String):
	var inv = _mk_bag()
	_isvc.register_inventory(id, inv)
	return inv


func _held_of(inv, item_id: String) -> int:
	var total := 0
	for item in inv.get_all_items():
		if item != null and str(item.id) == item_id:
			total += int(item.current_stack)
	return total


func _accumulate(frames: int, delta: float) -> void:
	for i in range(frames):
		if _host != null:
			_host.poll(delta)
		if _client != null:
			_client.poll(delta)
		OS.delay_msec(1)


func _drive(ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if _client != null and bool(_client.status().get("joined", false)):
			return true
	return _client != null and bool(_client.status().get("joined", false))


func _drive_until(cond: Callable, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_accumulate(1, 0.02)
		if cond.call():
			return true
	return bool(cond.call())


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	if _gls != null:
		_gls.clear_all()
	print("TestClientDropView: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
