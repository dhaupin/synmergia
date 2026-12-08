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


## Arm the gate with the session a side just opened.
static func install(session) -> void:
	_session = session


## Disarm on leave, a refusal, or the lobby going away.
static func clear() -> void:
	_session = null


static func session():
	return _session


## "offline" | "hosting" | "joined" -- the live session's own role string.
static func role() -> String:
	if _session == null or not is_instance_valid(_session):
		return "offline"
	if not _session.has_method("status"):
		return "offline"
	return str(_session.status().get("role", "offline"))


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
	var sent: Dictionary = _session.request_loot(id)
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

