## host_loot_resolver.gd -- the host's AUTHORITY half of a loot pickup.
##
## `GroundLootService.pickup_for` owns WHAT a pickup does (reach, ownership,
## delegation, bag space, the move itself) and names every refusal. This file
## decides WHO is asking: the host resolves the requesting peer's SEAT body from
## its own session (`NetSession.seat_body`, the peer -> body mapping round 31
## wired at spawn), never a client-supplied player id, then runs that service's
## one door on that body.
##
## That is the whole authority contract: the drop is the host's, the credit is
## the requesting peer's live body, and the client's local pickup moves nothing.
##
## Named refusals, never a silent no-op: a peer with no seated body
## (`loot_no_player`), no loot service on this host (`loot_no_service`), a drop
## that is not on the ground (`loot_no_drop`), a body out of reach
## (`loot_out_of_range`), a drop reserved for someone else (`loot_not_yours`),
## no registered inventory (`loot_no_inventory`), or a full bag (`loot_full`).
##
## Preload-only: no autoload, no class_name.
extends RefCounted

const GroundLootServiceScript = preload("res://core/services/ground_loot_service.gd")


## Resolve one peer's pickup request. Returns the service's own result shape:
## {ok, picked, items, code, reason, drop_id}. Nothing moves on a refusal.
static func apply(peer_id: int, drop_id: String, session = null) -> Dictionary:
	var id: String = drop_id.strip_edges()
	if id.is_empty():
		return _refusal(GroundLootServiceScript.CODE_NO_DROP,
			"the request names no drop to lift", id)
	var body = null
	if session != null and is_instance_valid(session) and session.has_method("seat_body"):
		body = session.seat_body(peer_id)
	if body == null or not is_instance_valid(body):
		return _refusal(GroundLootServiceScript.CODE_NO_PLAYER,
			"this host holds no seated body for peer %d" % peer_id, id)
	var gls = Engine.get_main_loop().root.get_node_or_null("GroundLootService")
	if gls == null or not gls.has_method("pickup_for"):
		return _refusal(GroundLootServiceScript.CODE_NO_SERVICE,
			"this host has no GroundLootService to resolve the pickup", id)
	var result: Dictionary = gls.pickup_for(body, id)
	if not result.has("drop_id"):
		result["drop_id"] = id
	return result


static func _refusal(code: String, reason: String, drop_id: String) -> Dictionary:
	return {"ok": false, "picked": [], "items": [], "code": code,
		"reason": reason, "drop_id": drop_id}
