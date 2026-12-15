## loot_intent_gate.gd -- the production door between a local pickup and the
## host's loot law.
##
## Combat has `NetAuthority` (may this intent be judged) + `HostIntentResolver`
## (what the host applies). Loot has the same shape and, until this file, no
## production caller: `GroundLootService.try_pickup` always moved the items
## locally, so a joined player's pickup was its own roll and its own credit.
##
## What it does:
##   - OFFLINE (or unarmed) is not routed at all: the single-player game is
##     untouched, and a pickup is exactly the local call it always was;
##   - HOSTING is not routed either: the host IS the authority, and its own seat
##     picks up through the same local door;
##   - JOINED sends one request naming the drop id. The host resolves the
##     requesting peer's SEAT body, checks reach, ownership and delegation, and
##     credits THAT player's inventory -- once. The client's own pickup moves
##     nothing; the verdict arrives on `NetSession.loot_acknowledged` /
##     `loot_refused`.
##
## The refusal codes live here because they are the wire vocabulary both sides
## speak: `GroundLootService.pickup_for` names them on the host, the resolver
## sends them, and the client stores the host's reason verbatim.
##
## Round 83 adds what was missing in production and on the client:
##   - NOBODY ARMED THIS GATE. The lobby arms `SkillIntentGate` on host/join and
##     knows no other door, so on a real joined client `role()` answered
##     "offline", `try_pickup` took the local path, and the pickup was the
##     client's own roll. There is ONE live session in this game, and the skill
##     gate already holds it: `session()` now reads that one when nothing was
##     installed here. One owner, two doors -- no second install, no lobby edit.
##     The read is a RUNTIME `load`, because a preload here would close a cycle
##     (gate -> skill gate -> session -> host loot resolver -> ground loot -> gate).
##   - THE CLIENT'S BAG NEVER SETTLED. The host credits the rows and sends them;
##     the client stored them and drew nothing, so the item existed only in the
##     host's record for that player. `settle_ack` closes the GAP -- the same
##     settle-don't-duplicate rule the cast lane uses on health -- so a bag that
##     already holds one settles to the host's three and a verdict that arrives
##     twice cannot credit twice.
##
## Preload-only: no autoload, no class_name. The lobby installs its one live
## session (the same object it arms `SkillIntentGate` with).
extends RefCounted


## No drop on the ground under that id (already taken, expired, or never made).
const CODE_NO_DROP: String = "loot_no_drop"
## The player's body is further from the drop than the pickup reach.
const CODE_OUT_OF_RANGE: String = "loot_out_of_range"
## The drop is reserved for someone else (owner lock, share, delegation).
const CODE_NOT_YOURS: String = "loot_not_yours"
## The bags could not take the items.
const CODE_FULL: String = "loot_full"
## No inventory is registered for that player id.
const CODE_NO_INVENTORY: String = "loot_no_inventory"
## No live body carries the pickup.
const CODE_NO_PLAYER: String = "loot_no_player"
## This host has no GroundLootService to resolve against.
const CODE_NO_SERVICE: String = "loot_no_service"

## The live session the lobby owns (null while offline).
static var _session = null
## The session whose verdicts this side is already listening to, so a second
## read of `session()` cannot stack a second connection.
static var _watched = null
## Drop ids whose verdict was already applied to a bag, so a duplicate verdict
## (a retry, a late copy) cannot credit the same pickup twice.
static var _settled: Dictionary = {}
## Bound on the settled set: a long session must not grow a ledger forever.
const SETTLED_CAP: int = 256


## Arm the gate with the session a side just opened.
static func install(session) -> void:
	_session = session
	_watch(session)


## Disarm on leave, a refusal, or the lobby going away.
static func clear() -> void:
	_session = null
	_watched = null


## The ONE live session in this game. Production arms `SkillIntentGate` at
## host/join and nothing else, so an unarmed loot gate reads that same object
## rather than answering "offline" while a session is live. The fallback is a
## runtime `load` on purpose: a preload here would close a preload cycle
## (this file <- ground_loot_service <- host_loot_resolver <- net_session
##  <- skill_intent_gate <- this file).
static func session():
	if _session != null and is_instance_valid(_session):
		_watch(_session)
		return _session
	var gate_script = load("res://core/net/skill_intent_gate.gd")
	if gate_script == null or not gate_script.has_method("session"):
		return null
	var live = gate_script.session()
	if live != null and is_instance_valid(live):
		_watch(live)
		return live
	return null


## "offline" | "hosting" | "joined" -- the live session's own role string.
static func role() -> String:
	var live = session()
	if live == null or not is_instance_valid(live):
		return "offline"
	if not live.has_method("status"):
		return "offline"
	return str(live.status().get("role", "offline"))


## True when a pickup must be judged by a host this side is not.
static func is_joined() -> bool:
	return role() == "joined"


## True only on the side that hosts and judges.
static func is_hosting() -> bool:
	return role() == "hosting"


## Ask the host to lift `drop_id` for this side's player.
## Returns {ok, routed, sent, code, reason, drop_id}; `routed == false` means
## the gate has no opinion and the caller keeps its local path.
static func request_pickup(drop_id: String) -> Dictionary:
	var id: String = drop_id.strip_edges()
	if id.is_empty():
		return {"ok": false, "routed": true, "sent": false, "code": CODE_NO_DROP,
			"reason": "the pickup names no drop to lift", "drop_id": ""}
	if not is_joined():
		return {"ok": true, "routed": false, "sent": false, "code": "",
			"reason": "", "drop_id": id}
	var live = session()
	if live == null or not is_instance_valid(live):
		return {"ok": false, "routed": true, "sent": false, "code": CODE_NO_PLAYER,
			"reason": "this side has no live session to ask", "drop_id": id}
	var sent: Dictionary = live.request_loot(id)
	if not bool(sent.get("ok", false)):
		return {"ok": false, "routed": true, "sent": false,
			"code": str(sent.get("code", "")), "reason": str(sent.get("reason", "")),
			"drop_id": id}
	return {"ok": true, "routed": true, "sent": true, "code": "",
		"reason": "", "drop_id": id}


## The session's own prefix + code + detail, for a caller that already matches
## `net refused:`. The prefix is READ from the session script, not preloaded:
## preloading it here closed a preload cycle
## (gate -> session -> loot resolver -> ground loot -> gate).
static func refusal_text(code: String, detail: String) -> String:
	return "%sloot '%s': %s" % [_refusal_prefix(), code, detail]


static func _refusal_prefix() -> String:
	var script = load("res://core/net/net_session.gd")
	if script == null:
		return "net refused: "
	return str(script.get_script_constant_map().get("REFUSAL_PREFIX", "net refused: "))


## Listen to this side's verdicts once. The client's bag settles from the ack;
## a refusal needs no restore here, because a joined pickup never moved
## anything locally in the first place.
static func _watch(live) -> void:
	if live == null or not is_instance_valid(live):
		return
	if _watched == live:
		return
	_watched = live
	if live.has_signal("loot_acknowledged") \
			and not live.loot_acknowledged.is_connected(_on_loot_acknowledged):
		live.loot_acknowledged.connect(_on_loot_acknowledged)


static func _on_loot_acknowledged(drop_id: String, items: Array) -> void:
	settle_ack(drop_id, items)


## Settle a bag to the rows the host credited. `inventory` defaults to the
## LOCAL player's bag (the joined side's own store); a caller may pass another
## bag to state the law against it.
## Returns {ok, credited, gap, reason}: `credited` counts the rows ADDED, and
## `gap` names what was missing per item id.
static func settle_ack(drop_id: String, items: Array, inventory = null) -> Dictionary:
	var id: String = drop_id.strip_edges()
	if id.is_empty():
		return {"ok": false, "credited": 0, "gap": {}, "code": CODE_NO_DROP,
			"reason": "the verdict names no drop to settle"}
	if _settled.has(id):
		return {"ok": true, "credited": 0, "gap": {},
			"reason": "drop '%s' was already settled on this side" % id}
	var bag = inventory
	if bag == null or not is_instance_valid(bag):
		bag = _local_bag()
	if bag == null or not is_instance_valid(bag):
		return {"ok": false, "credited": 0, "gap": {}, "code": CODE_NO_INVENTORY,
			"reason": "this side has no bag registered for its own player"}
	var need: Dictionary = {}
	for raw in items:
		if not (raw is Dictionary):
			continue
		var item_id := str((raw as Dictionary).get("item_id", ""))
		var quantity := int((raw as Dictionary).get("quantity", 0))
		if item_id == "" or quantity <= 0:
			continue
		need[item_id] = int(need.get(item_id, 0)) + quantity
	# THE GAP ONLY: what the bag already holds counts toward the host's number,
	# so a settle can never double-credit a pickup the host's own record already
	# carries (one process) or an earlier prediction.
	var gap: Dictionary = {}
	for item_id in need:
		var missing: int = int(need[item_id]) - _held_of(bag, str(item_id))
		if missing > 0:
			gap[item_id] = missing
	var credited := 0
	for item_id in gap:
		var item = _item_for(str(item_id), int(gap[item_id]))
		if item == null:
			continue
		if bag.has_method("add_item") and bag.add_item(item):
			credited += 1
	_settled[id] = true
	if _settled.size() > SETTLED_CAP:
		_settled.clear()
	return {"ok": true, "credited": credited, "gap": gap, "reason": ""}


## The local player's bag on this side, through the one inventory door.
static func _local_bag():
	var live = session()
	if live == null or not is_instance_valid(live):
		return null
	var player_id := str(live.agent_id) if "agent_id" in live else ""
	if player_id.strip_edges().is_empty():
		return null
	var ml := Engine.get_main_loop()
	if ml == null:
		return null
	var root_node: Node = ml.root
	if root_node == null:
		return null
	var svc := root_node.get_node_or_null("InventoryService")
	if svc == null or not svc.has_method("get_inventory"):
		return null
	return svc.get_inventory(player_id)


## How many of one item id a bag's own rows hold.
static func _held_of(bag, item_id: String) -> int:
	if bag == null or not is_instance_valid(bag) or not bag.has_method("get_all_items"):
		return 0
	var total := 0
	for item in bag.get_all_items():
		if item != null and str(item.get("id")) == item_id:
			total += int(item.get("current_stack"))
	return total


## An Item instance for one row, through the authored catalog (never a stub).
static func _item_for(item_id: String, quantity: int):
	var ml := Engine.get_main_loop()
	if ml == null or ml.root == null:
		return null
	var ds: Node = ml.root.get_node_or_null("DataService")
	if ds == null or not ds.has_method("get_item"):
		return null
	var record = ds.get_item(item_id)
	if record == null:
		return null
	var inst = record.duplicate(true)
	inst.current_stack = quantity
	return inst

