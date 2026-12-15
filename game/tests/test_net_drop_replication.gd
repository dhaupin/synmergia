## test_net_drop_replication.gd - a joined client can SEE the host's ground
## drops, so a peer has something to press.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_drop_replication -j 1
##
## Round 83 made a pickup the HOST's call end to end (`test_net_loot_authority`):
## the intent gate settles the client's bag to the host's rows, by the gap only,
## once per drop. What it could not do was give a peer a drop to press: a kill's
## drop id and position were never replicated, so the ask was proven by an id the
## test already knew.
##
## This gate opens with the pre-fix count. The host holds ONE drop on its own
## ground, and the joined client's mirror names ZERO of them. It then pins the
## law that closes it: the host publishes the drop rows with its state, the client
## rebuilds a read-only MIRROR from every state (so a lifted drop leaves the
## mirror without a second message), and the pickup still goes through the host's
## door from round 83 -- no client-side roll, no second authority.
##
## Two sessions in ONE process on loopback is the harness. What this does NOT
## hold: two machines, and drop VISUALS on a client (the mirror carries the id,
## the position and the row count, not a drawn pile).
extends SceneTree

const PORT: int = 18211
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const POTION: String = "potion_health_small"
## A published position is the host's own value, so the mirror must carry it
## exactly; this is the authored tolerance, not a smoothing budget.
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


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== NET DROP REPLICATION ===")
	_gls = root.get_node_or_null("GroundLootService")
	_isvc = root.get_node_or_null("InventoryService")
	_assert(_gls != null and _gls.has_method("get_drops_in_radius"),
		"the ground-loot service carries the drop rows a host publishes")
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

	# --- A. THE DEFECT: the host's drop is invisible to the peer ------------
	var at: Vector3 = _guest_body.global_position + Vector3(0.0, 0.0, 1.0)
	var drop_a: String = str(_gls.create_drop(at,
		[{"item_id": POTION, "quantity": 3}], {"source": "enemy"}))
	_assert(drop_a != "", "a kill's drop lands on the host's ground")
	_assert(_gls.get_drop_count() == 1, "the host holds exactly one drop (%d)" % _gls.get_drop_count())
	# Let several state ticks pass: the pre-fix count is measured after the wire
	# had every chance to carry it. `_drive` returns the instant the side is
	# joined, so a wait on time alone would poll once and measure nothing.
	_drive_frames(120)
	var before_rows: int = _client.known_drops().size()
	_assert(before_rows == 1,
		"the joined client's mirror names the host's one drop (%d before, %d after)" % [
			before_rows, _client.known_drops().size()])
	if before_rows != 1:
		_finish()
		return

	# --- B. the row carries the host's id, position and row count ----------
	_assert(_client.has_drop(drop_a), "the mirrored row is keyed by the host's drop id")
	var pos: Vector3 = _client.drop_position(drop_a)
	_assert(pos.distance_to(at) <= TOL_M,
		"the mirrored position is the host's own (%s vs %s, %.3f m)" % [
			str(pos), str(at), pos.distance_to(at)])
	var row: Dictionary = _client.known_drops().get(drop_a, {})
	_assert(int(row.get("items", -1)) == 1,
		"the mirrored row counts the drop's item rows (%s)" % str(row.get("items", -1)))
	var near: Dictionary = _client.nearest_drop(_guest_body.global_position)
	_assert(str(near.get("id", "")) == drop_a,
		"the nearest mirrored drop is the one the host spawned (%s)" % str(near.get("id", "")))

	# --- C. a pickup is still the host's call ------------------------------
	SkillIntentGate.install(_client)
	_assert(LootIntentGate.role() == "joined",
		"the loot gate reads the one live session ('%s')" % LootIntentGate.role())
	var asked: Array = _gls.try_pickup(_guest_body, drop_a)
	_assert(asked.is_empty(), "the joined pickup moves nothing locally (%d)" % asked.size())
	var ack_ok := _drive_until(func() -> bool:
		return str(_client.last_loot_ack.get("drop_id", "")) == drop_a, 4000)
	_assert(ack_ok, "the host's verdict arrives for the mirrored drop")
	_assert(_held_of(_guest_inv, POTION) == 3,
		"the bag holds the host's 3 after the settle (%d)" % _held_of(_guest_inv, POTION))
	_assert(_gls.get_drop_count() == 0, "the host lifted its drop (%d left)" % _gls.get_drop_count())

	# --- D. a row the host no longer holds leaves the mirror ---------------
	var gone := _drive_until(func() -> bool:
		return _client.known_drops().is_empty(), 4000)
	_assert(gone, "the lifted drop leaves the client's mirror without a removal message (%s)" % str(_client.known_drops()))
	_assert(not _client.has_drop(drop_a), "the client no longer names the lifted drop")

	# --- E. the same law for a second drop, removed by the host's own sweep -
	var drop_b: String = str(_gls.create_drop(at,
		[{"item_id": POTION, "quantity": 1}], {"source": "enemy"}))
	_assert(drop_b != "", "a second drop lands")
	var seen_b := _drive_until(func() -> bool: return _client.has_drop(drop_b), 4000)
	_assert(seen_b, "the second drop reaches the mirror")
	_gls.clear_all()
	var cleared := _drive_until(func() -> bool:
		return _client.known_drops().is_empty(), 4000)
	_assert(cleared, "a swept drop also leaves the mirror (%s)" % str(_client.known_drops()))
	_assert(_client.last_drops_tick > 0,
		"the mirror records the state tick it was built from (%d)" % _client.last_drops_tick)

	_client.close("test done")
	_host.close("test done")
	SkillIntentGate.clear()
	LootIntentGate.clear()
	_finish()


# --- helpers ---------------------------------------------------------------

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


## How many of one item id a bag actually holds, counted from its own rows.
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


## Advance a FIXED number of polls. `_drive` answers the instant a side is
## joined, so it cannot be used to let state ticks pass.
func _drive_frames(n: int) -> void:
	_accumulate(n, 0.02)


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
	print("TestNetDropReplication: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
