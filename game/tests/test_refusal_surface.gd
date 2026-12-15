## test_refusal_surface - a refusal a player can actually see.
##
## Two named verdicts were built and neither reached a player:
##   - WorldService.use_gateway's place/requirement refusal
##     ("'waypoint_sun_pans' is in 'zone_starter_plains'; you are in ...")
##   - SpawnService.instance_boss_refusal's cleared-room verdict
##     ("instance 'x' is already cleared by 'y'; ...")
## Their only listeners were tests, so a refusal was a silent default with
## extra steps. This gate drives the REAL doors and reads the toast a player
## sees -- the HUD's own NotificationToast stack, by rendered label text --
## not a captured dictionary.
##
## It also asserts the opposite: a door that opens, and a room that opens,
## say nothing at all.
##
## Run: godot --headless --path game --script res://tests/test_refusal_surface.gd
extends SceneTree

const ZONE_HOME := "zone_refusal_home"
const ZONE_AWAY := "zone_refusal_away"
const ZONE_INSTANCED := "zone_dungeon_forest_depths"

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

var _pass := 0
var _fail := 0
var _player: Node = null
var _toast: Control = null
var _hud: Node = null
var _pid := "refusal_hero"


func _initialize() -> void:
	print("--- REFUSAL SURFACE TEST (a no the player can read) ---")
	await process_frame
	await _run()
	_finish()


func _run() -> void:
	var ws = root.get_node_or_null("WorldService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	var ns = root.get_node_or_null("NotificationService")
	var isvc = root.get_node_or_null("InstanceService")
	_ok(ws != null and zm != null and pm != null and ns != null and isvc != null,
		"core services present (world/zone/player/notify/instance)")
	if ws == null or zm == null or pm == null or ns == null or isvc == null:
		return

	# --- The surface the player actually has --------------------------------
	# The live HUD scene installs HudIntegrator (which routes CORNER
	# notifications to the dedicated toast face) and NotificationToast.
	var scene: PackedScene = load("res://ui/hud/hud_layer.tscn")
	if scene == null or not scene.can_instantiate():
		_ok(false, "hud_layer.tscn loads")
		return
	_hud = scene.instantiate()
	root.add_child(_hud)
	await process_frame
	await process_frame
	_toast = _hud.get_node_or_null("NotificationToast")
	_ok(_toast != null, "the HUD mounts the NotificationToast face")
	if _toast == null:
		return

	# --- Harness: two zones and one hero ------------------------------------
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	# A real zone record always carries a DISPLAY NAME; the schema default is the
	# placeholder `Unknown Zone`. A fixture that leaves it unset makes the zone
	# announcement read `Entered: Unknown Zone` and proves nothing about the
	# words a player meets.
	for row in [[ZONE_HOME, Vector3(600, 0, 600), "Refusal Home"],
			[ZONE_AWAY, Vector3(-600, 0, 600), "Refusal Away"]]:
		var z = ZoneDataScript.new()
		z.id = str(row[0])
		z.display_name = str(row[2])
		z.zone_center = row[1]
		z.zone_radius = 80.0
		zm.register_zone(z)
	var PlayerScript = load("res://entities/player/player_base.gd")
	_player = PlayerScript.new()
	_player.display_name = "RefusalHero"
	_player.entity_id = _pid
	_player.level = 5
	root.add_child(_player)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(_player, null, _pid)
	pm.set_local_player(_player)
	await process_frame
	_player.global_position = Vector3(600, 0, 600)
	zm.entity_enter_zone(_player, zm.get_zone(ZONE_HOME))
	await process_frame
	_ok(str(zm.get_entity_zone_id(_player)) == ZONE_HOME,
		"the harness stands the hero in '%s'" % str(zm.get_entity_zone_id(_player)))

	# The zone-entered door must hand the MINIMAP a real zone ID. Round 96 fed it
	# `zone.zone_id`, and no ZoneData has that property (its id is `id`), so the
	# plaque was handed "" on every zone change. The integrator's per-frame tick
	# MASKS that (it feeds the id too), so this leg calls the door itself with a
	# sentinel already on the plaque: only a real id can replace it.
	var minimap = _hud.get_node_or_null("Minimap")
	var services := _find_child_named(_hud, "HudServices")
	if minimap != null and minimap.has_method("set_zone_name"):
		minimap.call("set_zone_name", "sentinel zone")
	if services != null and services.has_method("_on_player_entered_zone"):
		services.call("_on_player_entered_zone", _player, zm.get_zone(ZONE_HOME))
	var plaque := ""
	if minimap != null and minimap.has_method("zone_text_now"):
		plaque = str(minimap.call("zone_text_now"))
	_ok(minimap != null and services != null and plaque != "sentinel zone"
			and not plaque.strip_edges().is_empty() and plaque != "No zone"
			and plaque.contains("Refusal Home"),
		"the zone-entered door names the entered zone on the minimap plaque ('%s')" % plaque)

	ns.reset_dedupe()
	var toasts_before := _toast_count()

	# --- 1. A door you cannot meet yet: the reason reaches the player --------
	var gated: String = ws.register_gateway({
		"display_name": "Refusal Gated Door",
		"position": Vector3(600, 0, 600),
		"from_zone": ZONE_HOME,
		"to_zone": ZONE_AWAY,
		"to_position": Vector3(-600, 0, 600),
		"radius": 5.0,
		"activation_radius": 6.0,
		"required_level": 99,
	})
	var gated_out: Dictionary = ws.use_gateway(gated, _player) if gated != "" else {}
	await process_frame
	await process_frame
	var gated_reason := str(gated_out.get("reason", ""))
	_ok(bool(gated_out.get("refused", false)) and gated_reason != "",
		"an unmet door still refuses with a reason ('%s')" % gated_reason)
	var gated_text := _toast_text()
	# RESTATED (round 100): the stack is HEIGHT-limited at 800x450, so a zone
	# announcement already on screen can own the one visible slot while the fresh
	# refusal waits in the face's own book behind an "N more" row. This file
	# already carries `_toast_reason_seen` for exactly that case (leg 4 uses it);
	# the claim is unchanged -- the reason reached the surface the player reads,
	# visible or queued. The old form graded one panel's text and failed on which
	# toast won a slot, not on whether the reason arrived.
	_ok(_toast_reason_seen(gated_reason) and _count_kind(ns, NotifKind.GATEWAY_REFUSED) == 1,
		"the player SEES that reason as a toast (%d panels, refused=%d, text='%s')" % [
			_toast_count(), _count_kind(ns, NotifKind.GATEWAY_REFUSED), _clip(gated_text)])
	_ok(_last_kind(ns) == NotifKind.GATEWAY_REFUSED,
		"the toast carries the GATEWAY_REFUSED kind (got %d)" % _last_kind(ns))

	await _stand_in(ZONE_HOME)

	# --- 2. A door authored in another zone: both zone names reach the eye --
	var elsewhere: String = ws.register_gateway({
		"display_name": "Refusal Elsewhere Door",
		"position": Vector3(-600, 0, 600),
		"from_zone": ZONE_AWAY,
		"to_zone": ZONE_HOME,
		"to_position": Vector3(600, 0, 600),
		"radius": 5.0,
	})
	var wrong: Dictionary = ws.use_gateway(elsewhere, _player) if elsewhere != "" else {}
	await process_frame
	await process_frame
	var wrong_reason := str(wrong.get("reason", ""))
	_ok(bool(wrong.get("refused", false)) and wrong_reason != "",
		"a wrong-source door refuses with a reason ('%s')" % wrong_reason)
	var wrong_text := _toast_text()
	# RESTATED (round 100) for the same reason as leg 1: both zone ids must reach
	# the player, visible or queued. `_toast_reason_seen` reads the face's book.
	_ok(_toast_reason_seen(ZONE_AWAY) and _toast_reason_seen(ZONE_HOME),
		"the toast names BOTH zones ('%s')" % _clip(wrong_text))

	# --- 3. A door that opens says nothing ----------------------------------
	var open_door: String = ws.register_gateway({
		"display_name": "Refusal Open Door",
		"position": Vector3(600, 0, 600),
		"from_zone": ZONE_HOME,
		"to_zone": ZONE_AWAY,
		"to_position": Vector3(-600, 0, 600),
		"radius": 5.0,
	})
	var opened: Dictionary = ws.use_gateway(open_door, _player) if open_door != "" else {}
	await process_frame
	await process_frame
	_ok(str(opened.get("zone_id", "")) == ZONE_AWAY,
		"the open door travels (zone='%s')" % str(opened.get("zone_id", "")))
	var refusals_now := _count_kind(ns, NotifKind.GATEWAY_REFUSED)
	await process_frame
	_ok(refusals_now == _count_kind(ns, NotifKind.GATEWAY_REFUSED),
		"a door that opens raises no refusal (%d refusals recorded)" % refusals_now)
	await _stand_in(ZONE_HOME)

	# --- 4. A room you already cleared refuses entry, in the room's words ----
	_player.level = 60
	var ds = root.get_node_or_null("DataService")
	if ds != null and zm.get_zone(ZONE_INSTANCED) == null:
		var depths = ds.get_zone(ZONE_INSTANCED)
		if depths != null:
			zm.register_zone(depths)
	await process_frame
	var room: String = str(zm.create_instance(ZONE_INSTANCED, _pid))
	await process_frame
	_ok(room != "", "a room opens for the hero (%s)" % room)
	if room == "":
		return
	zm.mark_instance_cleared(room, _pid)
	await process_frame
	var spawn = root.get_node_or_null("SpawnService")
	var cleared_reason := ""
	if spawn != null and spawn.has_method("instance_boss_refusal"):
		cleared_reason = str(spawn.instance_boss_refusal(room))
	var before_join := _toast_count()
	var joined: Dictionary = isvc.join_instance(_player, ZONE_INSTANCED)
	await process_frame
	await process_frame
	var join_reason := str(joined.get("reason", ""))
	_ok(bool(joined.get("refused", false)) and join_reason != "" and join_reason == cleared_reason,
		"entering a cleared room refuses with the ROOM's own verdict ('%s')" % join_reason)
	_ok(join_reason.contains("already cleared") and join_reason.contains(_pid),
		"that verdict names the clear and the hand that did it ('%s')" % _clip(join_reason))
	# "Sees it" means the reason REACHED the face, not that a new panel
	# appeared: the visible stack holds a fixed number of cards, and a fourth
	# announcement is queued behind it with the "N more announcements waiting"
	# row telling the player. Asserting a panel COUNT made this leg depend on
	# how many refusals happened to precede it (it read 3 -> 3 once the
	# earlier legs filled the stack). `shown_messages()` is the face's own book
	# of what it was handed, published for exactly this question.
	_ok(_toast_reason_seen(join_reason),
		"the player SEES the cleared-room reason (%d panels, %d queued, '%s')" % [
			before_join, _toast_queued(), _clip(join_reason)])
	if _toast_queued() > 0:
		_ok(str(_toast.waiting_text()).contains("waiting"),
			"a crowded stack SAYS how many announcements wait ('%s')" % str(_toast.waiting_text()))
	_ok(_last_kind(ns) == NotifKind.INSTANCE_REFUSED,
		"that toast carries the INSTANCE_REFUSED kind (got %d)" % _last_kind(ns))

	# --- 5. The split law: one owner, one room ------------------------------
	# Asked before minting, so the owner learns why instead of spending the
	# rate-limit token; the double-pay guard is that second mint returning "".
	var split := str(zm.instance_refusal(ZONE_INSTANCED, _pid))
	var second_mint: String = str(zm.create_instance(ZONE_INSTANCED, _pid))
	_ok(split != "" and split.contains("already holds") and second_mint == "",
		"the split law refuses a second room for one owner ('%s', mint='%s')" % [
			_clip(split), second_mint])

	# --- 6. A fresh room opens silently, and a non-dungeon says why not ------
	zm.destroy_instance(room)
	await process_frame
	var open_room: String = str(zm.create_instance(ZONE_INSTANCED))
	await process_frame
	var refused_before := _count_kind(ns, NotifKind.INSTANCE_REFUSED)
	var fresh: Dictionary = isvc.join_instance(_player, ZONE_INSTANCED)
	await process_frame
	_ok(bool(fresh.get("capacity_ok", false)) and open_room != "",
		"a fresh room admits the hero (%s, room=%s)" % [str(fresh.get("instance_id", "")), open_room])
	_ok(refused_before == _count_kind(ns, NotifKind.INSTANCE_REFUSED),
		"a fresh room raises no refusal (%d refusals recorded)" % refused_before)
	var not_dungeon: Dictionary = isvc.join_dungeon(_player, ZONE_HOME)
	await process_frame
	await process_frame
	var not_dungeon_reason := str(not_dungeon.get("reason", ""))
	_ok(bool(not_dungeon.get("refused", false)) and not_dungeon_reason.contains(ZONE_HOME),
		"a non-dungeon door names itself when it refuses ('%s')" % not_dungeon_reason)
	# The face caps how many toasts are visible at once, so a fourth arrives
	# queued -- still handed to the surface, and shown as slots free up.
	var shown := " | ".join(_toast.shown_messages()) if _toast.has_method("shown_messages") else ""
	_ok(shown.contains(not_dungeon_reason),
		"and the toast face was handed that reason too (%d shown/queued)" % _toast.shown_messages().size())

	if open_room != "":
		zm.destroy_instance(open_room)

	_hud.queue_free()
	await process_frame


## Stand the hero in a zone: exit first (entity_enter_zone refuses to
## re-home a body it still holds) and place the body inside the circle, or
## the seamless detector bounces it back.
## A node by name, anywhere under `root` (the HUD builds HudServices at runtime).
func _find_child_named(root_node: Node, wanted: String) -> Node:
	if root_node == null:
		return null
	if str(root_node.name) == wanted:
		return root_node
	for child in root_node.get_children():
		var found := _find_child_named(child, wanted)
		if found != null:
			return found
	return null


func _stand_in(zone_id: String) -> void:
	var zm = root.get_node_or_null("ZoneManager")
	var zone = zm.get_zone(zone_id) if zm != null else null
	if zone == null:
		return
	_player.global_position = zone.zone_center
	zm.entity_exit_zone(_player)
	await process_frame
	zm.entity_enter_zone(_player, zone)
	await process_frame


# ---------------------------------------------------------------- receipts

func _ok(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== REFUSAL SURFACE: %d/%d ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== REFUSAL SURFACE: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


# ------------------------------------------------------------- the surface

## Visible toast panels on the HUD's toast face. The face adds one
## PanelContainer per toast and queues past its visible cap, so counting
## panels IS counting what the player can see.
func _toast_count() -> int:
	return _toast_panels().size()


## How many announcements wait behind the visible stack (the face's own queue).
func _toast_queued() -> int:
	if _toast != null and _toast.has_method("queued_count"):
		return int(_toast.queued_count())
	return 0


## Did this reason reach the toast face? A visible panel carries it, or the
## face's published book does -- a queued announcement is one the player will
## see as a slot frees up, and the "N more" row says so.
func _toast_reason_seen(reason: String) -> bool:
	if reason == "":
		return false
	if _toast_text().contains(reason):
		return true
	if _toast != null and _toast.has_method("shown_messages"):
		for message in _toast.shown_messages():
			if str(message).contains(reason):
				return true
	return false


## Every toast panel currently mounted on the face: a PanelContainer that
## carries the toast payload in its metadata (the face sets it per panel).
func _toast_panels() -> Array:
	var found: Array = []
	_collect_toasts(_toast, found)
	return found


func _collect_toasts(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is PanelContainer and child.has_meta("toast_data"):
			into.append(child)
		_collect_toasts(child, into)


## The rendered text of the toast stack, read off the Labels -- what a
## player reads, not what a service recorded.
func _toast_text() -> String:
	var parts: Array[String] = []
	_collect_labels(_toast, parts)
	return " ".join(parts)


func _collect_labels(node: Node, into: Array[String]) -> void:
	for child in node.get_children():
		if child is Label:
			var text := str((child as Label).text)
			if text != "":
				into.append(text)
		_collect_labels(child, into)


## The kind of the newest recorded notification for the hero. The toast face
## shows text, not the dispatch kind, so the kind is read from the one book
## that records it -- the same notification the toast was rendered from.
func _last_kind(ns: Node) -> int:
	var history: Array = ns.get_history(_pid, 1)
	if history.is_empty():
		return -1
	var row: Dictionary = history[history.size() - 1]
	var data: Dictionary = row.get("data", {})
	return int(data.get("kind", -1))


## How many recorded notifications of one kind the hero has. A refusal is a
## state change in this book, so equality before/after IS "nothing refused".
func _count_kind(ns: Node, kind: int) -> int:
	var history: Array = ns.get_history(_pid, 0)
	var n := 0
	for row in history:
		if not (row is Dictionary):
			continue
		var data: Dictionary = row.get("data", {})
		if int(data.get("kind", -1)) == kind:
			n += 1
	return n


func _clip(text: String) -> String:
	var flat := text.replace("\n", " ").strip_edges()
	if flat.length() > 160:
		return flat.substr(0, 160) + "..."
	return flat
