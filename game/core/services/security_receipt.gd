## The admin-facing receipt for a door's REFUSAL -- ONE line, addressed to the
## admins, never broadcast.
##
## Loaded on first refusal (`SecurityService._receipt_refusal` -> `load()`), so it
## stays OUT of the autoload boot closure: nothing needs a receipt at boot, and
## `test_autoload_audit`'s ceiling exists to keep boot-only code small.
extends RefCounted

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## Test seam: a receipt addressed to nobody could not be asserted.
static var admin_ids_override: Array = []


## Leave the receipt for a refused item-duplication add: the durable `ADMIN:`
## log line, then one `ADMIN_ALERT` per admin. `admin_ids` overrides the live
## audience (the test seam); empty means "ask the role gate".
##
## A receipt quotes the WINDOW THAT FIRED and nothing it does not know: the
## per-item meter passes its count, and a GATE refusal passes -1 plus the gate
## code -- there is no per-item count then, and a 0 read as "nothing happened"
## while 120 creations had been refused.
static func refusal(player_id: String, item_id: String, quantity: int, per_minute: int, gate_code: String = "") -> void:
	var fired: String = ("%d in 60s" % per_minute) if per_minute >= 0 else ("gate: %s" % (gate_code if gate_code != "" else "unknown"))
	var message := "Item duplication refused: %s -> %s x%d (%s)" % [player_id, item_id, quantity, fired]
	GameLog.warn("ADMIN: " + message)
	var ns = _autoload("NotificationService")
	if ns == null:
		return
	for admin_id in (admin_ids_override if not admin_ids_override.is_empty() else _admin_player_ids()):
		ns.notify(
			NotifKind.ADMIN_ALERT,
			message,
			"SecurityService",
			"sec_refused:%s:%s:%s" % [admin_id, player_id, item_id],
			{"player_id": player_id, "item_id": item_id, "quantity": quantity, "per_minute": per_minute, "gate_code": gate_code},
			admin_id
		)


## The audience: the ONE role gate (`PermissionManager.is_admin`) over the live
## player list. No admin online means no toast; the log line is the durable half.
static func _admin_player_ids() -> Array:
	var out: Array = []
	var pm: Node = _autoload("PermissionManager")
	var es: Node = _autoload("EntityService")
	if pm == null or es == null or not pm.has_method("is_admin") or not es.has_method("get_all_players"):
		return out
	for body in es.get_all_players():
		if is_instance_valid(body) and bool(pm.is_admin(str(body.entity_id))):
			out.append(str(body.entity_id))
	return out


static func _autoload(service_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(service_name))
