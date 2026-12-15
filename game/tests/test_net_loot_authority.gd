## test_net_loot_authority.gd - a joined pickup is the HOST's call in the
## SHIPPED wiring, and the client's bag settles to the host's rows.
##
## Run: sh ./scripts/godot_test_runner.sh test_net_loot_authority -j 1
##
## `test_loot_authority` pins the host's door: the requesting peer's seat body,
## every named refusal, and once-only credit. It arms the gate BY HAND
## (`LootIntentGate.install(_client)`), which is exactly what production never
## did -- the lobby arms `SkillIntentGate` on host/join and knows no other door.
## So on a real joined client `LootIntentGate.role()` answered "offline",
## `try_pickup` took the local path, and the pickup was the client's own roll
## and its own credit. That is the defect this receipt opens with.
##
## It then pins the half `test_loot_authority` says it does not hold: a
## client-side bag. The host's verdict names the rows it credited; the client's
## bag settles to those rows -- the GAP only, the same settle-don't-duplicate
## rule the cast lane uses on health -- and a refused pickup leaves the bag
## untouched with the host's reason in words.
##
## Two sessions in ONE process on loopback is the harness. What this does NOT
## hold: two machines, and drop VISUALS on a client (a kill's drop is not
## replicated, so a joined player has no pile to press; the ask is proven by id).
extends SceneTree

const PORT: int = 18210
const SECRET: String = "heron"
const HERO: String = "hero"
const GUEST: String = "guest"
const POTION: String = "potion_health_small"
const LootIntentGate = preload("res://core/net/loot_intent_gate.gd")
const SkillIntentGate = preload("res://core/net/skill_intent_gate.gd")
const ItemScript = preload("res://core/schemas/item.gd")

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
	print("=== NET LOOT AUTHORITY ===")
	_gls = root.get_node_or_null("GroundLootService")
	_isvc = root.get_node_or_null("InventoryService")
	_assert(_gls != null and _gls.has_method("pickup_for"),
		"the ground-loot service carries the named pickup door")
	_assert(_isvc != null and _isvc.has_method("get_inventory"),
		"InventoryService resolves a bag by player id")
	if _gls == null or _isvc == null:
		_finish()
		return

	var h: Dictionary = _host_start()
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

	# --- A. THE DEFECT: production arms ONE door, so loot must read it -------
	# The lobby arms SkillIntentGate at host/join (`net_lobby_ui.press_host` /
	# `press_join`) and nothing arms the loot gate. A gate that says "offline"
	# here sends every joined pickup down the local path.
	SkillIntentGate.install(_client)
	var role := LootIntentGate.role()
	_assert(role == "joined",
		"the loot gate reads the one live session the lobby arms ('%s')" % role)
	_assert(LootIntentGate.is_joined(), "a joined side routes its pickup to the host")

	# --- B. the ask reaches the host with NO hand-arming ---------------------
	var drop_a: String = str(_gls.create_drop(_guest_body.global_position,
		[{"item_id": POTION, "quantity": 3}], {"source": "enemy"}))
	_assert(drop_a != "", "a kill's drop lands on the host's ground")
	var asked: Array = _gls.try_pickup(_guest_body, drop_a)
	_assert(asked.is_empty(), "the joined pickup moves nothing locally (%d)" % asked.size())
	var ack_ok := _drive_until(func() -> bool:
		return str(_client.last_loot_ack.get("drop_id", "")) == drop_a, 4000)
	_assert(ack_ok, "the host's verdict arrives with the gate never hand-armed")
	if not ack_ok:
		_finish()
		return
	var rows: Array = _client.last_loot_ack.get("items", [])
	_assert(rows.size() == 1 and int(rows[0].get("quantity", 0)) == 3,
		"the verdict names the credited rows (%s)" % str(rows))

	# --- C. the bag settles to the host's number, never doubles up ----------
	# In one process the host's credit and the settle address one bag, which is
	# the strongest form of this leg: a settle that ADDS blindly reads 6 here.
	var held := _held_of(_guest_inv, POTION)
	_assert(held == 3,
		"the bag holds the host's 3 after the settle, not 6 (%d)" % held)

	# --- D. the gap, on a bag of its own ------------------------------------
	var apart = _mk_bag()
	_add_potions(apart, 1)
	var settled: Dictionary = LootIntentGate.settle_ack("drop_gap_1", rows, apart)
	_assert(bool(settled.get("ok", false)),
		"the settle law accepts the host's rows (%s)" % str(settled.get("reason", "")))
	_assert(_held_of(apart, POTION) == 3,
		"a bag holding 1 settles to the host's 3 (%d)" % _held_of(apart, POTION))
	_assert(int(settled.get("credited", 0)) == 1,
		"the settle credited only the gap (1 row, %d)" % int(settled.get("credited", 0)))
	var again: Dictionary = LootIntentGate.settle_ack("drop_gap_1", rows, apart)
	_assert(int(again.get("credited", 0)) == 0 and _held_of(apart, POTION) == 3,
		"a second verdict for the same drop credits nothing (%d held)" % _held_of(apart, POTION))

	# --- E. a refusal leaves the bag alone, and names why -------------------
	_fill_bag(_guest_inv)
	var before: int = _guest_inv.get_all_items().size()
	_client.last_loot_ack = {}
	_client.last_loot_error = ""
	var full_drop: String = str(_gls.create_drop(_guest_body.global_position,
		[{"item_id": "res_iron_ore", "quantity": 1}], {"source": "enemy"}))
	_gls.try_pickup(_guest_body, full_drop)
	var refused := _drive_until(func() -> bool:
		return str(_client.last_loot_error) != "", 4000)
	_assert(refused, "a full bag is refused by the host")
	var code := _code_of(str(_client.last_loot_error))
	_assert(code == LootIntentGate.CODE_FULL,
		"the refusal names loot_full ('%s')" % code)
	_assert(_guest_inv.get_all_items().size() == before,
		"the refused pickup added nothing to the bag (%d -> %d)" % [
			before, _guest_inv.get_all_items().size()])
	_assert(str(_client.last_loot_ack.get("drop_id", "")) == "",
		"a refusal carries no ack to settle")

	_gls.clear_all()
	_client.close("test done")
	_host.close("test done")
	SkillIntentGate.clear()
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


func _mk_bag():
	var inv = load("res://core/components/inventory_component.gd").new()
	root.add_child(inv)
	return inv


func _mk_inventory(id: String):
	var inv = _mk_bag()
	_isvc.register_inventory(id, inv)
	return inv


func _add_potions(inv, count: int) -> void:
	for i in range(count):
		var item: Item = ItemScript.new()
		item.id = POTION
		item.display_name = POTION
		item.stack_size = 99
		item.current_stack = 1
		if not inv.add_item(item):
			break


## How many of one item id a bag actually holds, counted from its own rows.
func _held_of(inv, item_id: String) -> int:
	var total := 0
	for item in inv.get_all_items():
		if item != null and str(item.id) == item_id:
			total += int(item.current_stack)
	return total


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


## The refusal text is the session's `net refused: loot '<code>': <detail>`.
func _code_of(text: String) -> String:
	var at := text.find("loot '")
	if at < 0:
		return ""
	var rest := text.substr(at + 6)
	var end := rest.find("'")
	if end < 0:
		return rest
	return rest.substr(0, end)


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
	print("TestNetLootAuthority: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
