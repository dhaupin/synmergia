## test_loot_authority.gd - a joined pickup is the HOST's decision, made once,
## and credited to the peer that asked.
##
## Run: sh ./scripts/godot_test_runner.sh test_loot_authority -j 1
##
## Combat authority landed in rounds 28-31. Loot did not: every pickup moved
## items locally, so a joined player's pickup was its own roll and its own
## credit. This receipt pins the authority leg:
##   - the client's `try_pickup` moves NOTHING; it asks the host and the drop
##     and the bags are untouched until the verdict arrives;
##   - the host resolves the requesting peer's SEAT body and runs the ONE pickup
##     door on it, so the item lands in THAT player's inventory (never the
##     host's own) and the drop leaves the ground once;
##   - a replay of the same pickup refuses `loot_no_drop` and changes nothing
##     (no double credit);
##   - a body out of reach refuses `loot_out_of_range` and the drop stays;
##   - a drop another hand owns refuses `loot_not_yours` and the drop stays;
##   - a full bag refuses `loot_full` and the drop stays;
##   - a peer with no seated body refuses `loot_no_player`;
##   - OFFLINE is untouched: the local pickup still works with no wire traffic.
##
## Two sessions in ONE process on loopback is the harness. What this does NOT
## hold: two machines, and a client-side inventory mirror (the credit lands on
## the host's inventory record for that player id; the client's local bag is not
## replicated to without an inventory sync, which does not exist yet).
extends SceneTree

const PORT: int = 18190
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const POTION: String = "potion_health_small"
const LootIntentGate = preload("res://core/net/loot_intent_gate.gd")
const ItemScript = preload("res://core/schemas/item.gd")

var _pass := 0
var _fail := 0
var _host: NetSession = null
var _client: NetSession = null
var _gls: Node = null
var _isvc: Node = null
var _guest_body = null
var _hero_body = null
var _guest_inv = null
var _hero_inv = null
var _guest_peer: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== LOOT AUTHORITY ===")
	_gls = root.get_node_or_null("GroundLootService")
	_isvc = root.get_node_or_null("InventoryService")
	_assert(_gls != null and _gls.has_method("pickup_for"),
		"the ground-loot service carries the named pickup door")
	_assert(_isvc != null, "InventoryService is up")
	if _gls == null or _isvc == null:
		_finish()
		return

	# --- A. a host, a guest, and the body the host seats for it -------------
	var h: Dictionary = _host_start()
	_assert(bool(h.get("ok", false)), "a host binds %d (%s)" % [PORT, str(h.get("reason", ""))])
	if not bool(h.get("ok", false)):
		_finish()
		return
	_client = NetSession.new()
	_client.agent_id = GUEST
	var c: Dictionary = _client.join("127.0.0.1", PORT, SECRET)
	_assert(bool(c.get("ok", false)), "a client reaches the host (%s)" % str(c.get("reason", "")))
	_assert(_drive(3000), "the client's handshake completes")
	if not bool(_client.status().get("joined", false)):
		_finish()
		return
	var peers: Array = _host.peer_ids()
	_guest_peer = int(peers[0]) if not peers.is_empty() else 0
	_assert(_guest_peer != 0, "the host's roster names the guest peer (%d)" % _guest_peer)

	_guest_body = _mk_body(GUEST)
	_hero_body = _mk_body(HERO)
	_guest_inv = _mk_inventory(GUEST)
	_hero_inv = _mk_inventory(HERO)
	var seat: Dictionary = _host.bind_seat_body(_guest_peer, _guest_body)
	_assert(bool(seat.get("ok", false)),
		"the host seats the guest's own body (%s)" % str(seat.get("reason", "")))
	LootIntentGate.install(_client)
	_assert(LootIntentGate.is_joined(), "the gate is armed on the joined side")

	# --- B. the client asks, and moves NOTHING -----------------------------
	var drop_a: String = str(_gls.create_drop(_guest_body.global_position,
		[{"item_id": POTION, "quantity": 3}], {"source": "enemy"}))
	_assert(drop_a != "", "a kill's drop lands on the host's ground")
	var before_drops: int = _gls.get_drop_count()
	var asked: Array = _gls.try_pickup(_guest_body, drop_a)
	_assert(asked.is_empty(),
		"a joined pickup returns nothing locally (%d)" % asked.size())
	_assert(_guest_inv.get_all_items().is_empty(),
		"the joined pickup moved nothing into the client's bag (%d)" % _guest_inv.get_all_items().size())
	_assert(not _gls.get_drop(drop_a).is_empty(),
		"the drop is still on the ground before the host answers")

	# --- C. the host credits the REQUESTER, once ---------------------------
	var ack_ok := _drive_until(func() -> bool:
		return str(_client.last_loot_ack.get("drop_id", "")) == drop_a, 3000)
	_assert(ack_ok, "the host's loot verdict reaches the client")
	if not ack_ok:
		_finish()
		return
	_assert(str(_client.last_loot_error) == "", "an accepted pickup carries no refusal")
	var ack_items: Array = _client.last_loot_ack.get("items", [])
	_assert(ack_items.size() == 1 and str(ack_items[0].get("item_id", "")) == POTION
			and int(ack_items[0].get("quantity", 0)) == 3,
		"the verdict names the item and quantity (%s)" % str(ack_items))
	var guest_items: Array = _guest_inv.get_all_items()
	_assert(guest_items.size() == 1 and int(guest_items[0].current_stack) == 3,
		"the item landed in the REQUESTING peer's bag (%d rows, stack %d)" % [
			guest_items.size(),
			int(guest_items[0].current_stack) if not guest_items.is_empty() else 0])
	_assert(_hero_inv.get_all_items().is_empty(),
		"the host's own bag was not credited (%d)" % _hero_inv.get_all_items().size())
	_assert(_gls.get_drop(drop_a).is_empty(), "the taken drop left the ground")
	_assert(_gls.get_drop_count() == before_drops - 1,
		"exactly one drop left the ground (%d -> %d)" % [before_drops, _gls.get_drop_count()])

	# --- D. a replay is refused by name and credits nothing ----------------
	var replay := _request(drop_a)
	_assert(str(replay.get("code", "")) == LootIntentGate.CODE_NO_DROP,
		"a replay of the same pickup refuses loot_no_drop ('%s')" % str(replay.get("code", "")))
	_assert(_guest_inv.get_all_items().size() == 1,
		"the replay added nothing to the bag (%d)" % _guest_inv.get_all_items().size())
	_assert(_gls.get_drop_count() == before_drops - 1,
		"the replay created no drop (%d)" % _gls.get_drop_count())

	# --- E. reach is the host's law, not the client's claim ----------------
	var far_pos: Vector3 = _guest_body.global_position + Vector3(40.0, 0.0, 0.0)
	var far_drop: String = str(_gls.create_drop(far_pos,
		[{"item_id": POTION, "quantity": 1}], {"source": "enemy"}))
	var far := _request(far_drop)
	_assert(str(far.get("code", "")) == LootIntentGate.CODE_OUT_OF_RANGE,
		"a drop 40 m away refuses loot_out_of_range ('%s')" % str(far.get("code", "")))
	_assert(not _gls.get_drop(far_drop).is_empty(), "the out-of-range drop stays on the ground")
	_assert(_guest_inv.get_all_items().size() == 1, "the refusal moved nothing")

	# --- F. another hand's window is not the guest's ----------------------
	var owned_drop: String = str(_gls.create_drop(_guest_body.global_position,
		[{"item_id": POTION, "quantity": 1}],
		{"source": "pvp_drop", "owner_id": HERO, "owner_lock_fraction": 1.0}))
	var owned := _request(owned_drop)
	_assert(str(owned.get("code", "")) == LootIntentGate.CODE_NOT_YOURS,
		"a drop owned by another hand refuses loot_not_yours ('%s')" % str(owned.get("code", "")))
	_assert(not _gls.get_drop(owned_drop).is_empty(), "the owned drop stays on the ground")
	_assert(_guest_inv.get_all_items().size() == 1, "the owned refusal moved nothing")

	# --- G. a peer the host cannot place is refused, not guessed ----------
	_host.unbind_seat_body(_guest_peer)
	var unseated := _request(owned_drop)
	_assert(str(unseated.get("code", "")) == LootIntentGate.CODE_NO_PLAYER,
		"an unseated peer refuses loot_no_player ('%s')" % str(unseated.get("code", "")))
	var reseat: Dictionary = _host.bind_seat_body(_guest_peer, _guest_body)
	_assert(bool(reseat.get("ok", false)), "re-seating recovers the peer")

	# --- H. a full bag leaves the drop where it is -------------------------
	_fill_bag(_guest_inv)
	_assert(_guest_inv.get_free_slot_count() == 0,
		"the guest's bag is full (%d free)" % _guest_inv.get_free_slot_count())
	var full_drop: String = str(_gls.create_drop(_guest_body.global_position,
		[{"item_id": "res_iron_ore", "quantity": 1}], {"source": "enemy"}))
	var full := _request(full_drop)
	_assert(str(full.get("code", "")) == LootIntentGate.CODE_FULL,
		"a full bag refuses loot_full ('%s')" % str(full.get("code", "")))
	_assert(not _gls.get_drop(full_drop).is_empty(), "the full-bag drop stays on the ground")

	# --- I. offline is untouched: the local door still works --------------
	LootIntentGate.clear()
	_assert(not LootIntentGate.is_joined(), "clearing the gate returns to offline")
	# The last verdict this side heard was the replay's refusal; an offline
	# pickup must leave both state slots exactly as they were (no request).
	var ack_before: Dictionary = _client.last_loot_ack.duplicate(true)
	var error_before: String = str(_client.last_loot_error)
	var solo_body = _mk_body("solo_looter")
	var solo_inv = _mk_inventory("solo_looter")
	var solo_drop: String = str(_gls.create_drop(Vector3(solo_body.global_position),
		[{"item_id": POTION, "quantity": 1}], {"source": "enemy"}))
	var solo_picked: Array = _gls.try_pickup(solo_body, solo_drop)
	_assert(solo_picked.size() == 1,
		"an offline pickup still moves the item locally (%d)" % solo_picked.size())
	_assert(solo_inv.get_all_items().size() == 1, "the offline item landed in the local bag")
	_assert(_client.last_loot_ack == ack_before and str(_client.last_loot_error) == error_before,
		"the offline pickup sent no loot request (verdict state unchanged)")

	_gls.clear_all()
	_client.close("test done")
	_host.close("test done")
	LootIntentGate.clear()
	_finish()


# --- helpers ---------------------------------------------------------------

func _host_start() -> Dictionary:
	_host = NetSession.new()
	_host.agent_id = HERO
	return _host.host(PORT, SECRET)


func _mk_body(id: String):
	var p = load("res://tests/support/reward_player_stub.gd").new()
	p.entity_id = id
	p.display_name = id
	root.add_child(p)
	p.global_position = Vector3(0.5, 0.0, 0.5)
	return p


func _mk_inventory(id: String):
	var inv = load("res://core/components/inventory_component.gd").new()
	root.add_child(inv)
	_isvc.register_inventory(id, inv)
	return inv


## Ask for one drop and wait for the host's verdict. Returns
## {ok, code, drop_id} from the client's own state.
func _request(drop_id: String) -> Dictionary:
	_client.last_loot_ack = {}
	_client.last_loot_error = ""
	_gls.try_pickup(_guest_body, drop_id)
	var answered := _drive_until(func() -> bool:
		return str(_client.last_loot_ack.get("drop_id", "")) == drop_id \
			or str(_client.last_loot_error) != "", 3000)
	if not answered:
		return {"ok": false, "code": "no-verdict", "drop_id": drop_id}
	var code := ""
	if str(_client.last_loot_error) != "":
		code = _code_of(str(_client.last_loot_error))
	return {"ok": code == "", "code": code, "drop_id": drop_id}


## The refusal text is the session's `net refused: loot '<code>': <detail>`;
## the code is the token between the quotes.
func _code_of(text: String) -> String:
	var at := text.find("loot '")
	if at < 0:
		return ""
	var rest := text.substr(at + 6)
	var end := rest.find("'")
	if end < 0:
		return rest
	return rest.substr(0, end)


func _fill_bag(inv) -> void:
	var n := 0
	while inv.get_free_slot_count() > 0 and n < 400:
		var item: Item = ItemScript.new()
		item.id = "filler_%d" % n
		item.display_name = item.id
		item.stack_size = 1
		item.current_stack = 1
		if not inv.add_item(item):
			break
		n += 1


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
	print("TestLootAuthority: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
