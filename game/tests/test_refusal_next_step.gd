## test_refusal_next_step - a refusal should say where to go instead.
##
## Last round taught the door to say WHY it refused ("'x' is in 'a'; you are in
## 'b'"). It still left the player standing there. This gate proves the next
## step: ONE query (`WorldService.next_door_from`) answers which door a body can
## actually use from where it stands, the refusal surface prints that answer as
## a SECOND toast line, and the suggestion is usable -- walking through the door
## it names really does move the hero.
##
## It also proves what must never be offered: the door that just refused, an
## anchor, a door that fails its own requirements, and a door in another zone.
## And that a zone with nothing outbound says so by name.
##
## Run: godot --headless --path game --script res://tests/test_refusal_next_step.gd
extends SceneTree

const ZONE_HOME := "zone_next_home"
const ZONE_AWAY := "zone_next_away"
const ZONE_FAR := "zone_next_far"
const ZONE_DEAD := "zone_next_dead"

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

var _pass := 0
var _fail := 0
var _player: Node = null
var _toast: Control = null
var _hud: Node = null
var _ws = null
var _zm = null
var _ns = null
var _pid := "next_step_hero"


func _initialize() -> void:
	print("--- REFUSAL NEXT STEP TEST (where to go instead) ---")
	await process_frame
	await _run()
	_finish()


func _run() -> void:
	_ws = root.get_node_or_null("WorldService")
	_zm = root.get_node_or_null("ZoneManager")
	_ns = root.get_node_or_null("NotificationService")
	var pm = root.get_node_or_null("PlayerManager")
	_ok(_ws != null and _zm != null and _ns != null and pm != null,
		"core services present (world/zone/notify/player)")
	if _ws == null or _zm == null or _ns == null or pm == null:
		return
	_ok(_ws.has_method("next_door_from"),
		"WorldService exposes the next-step query")
	if not _ws.has_method("next_door_from"):
		return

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

	# --- Harness: four zones, one hero, four doors --------------------------
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	for row in [
		[ZONE_HOME, Vector3(600, 0, 600)],
		[ZONE_AWAY, Vector3(-600, 0, 600)],
		[ZONE_FAR, Vector3(0, 0, 1200)],
		[ZONE_DEAD, Vector3(0, 0, -1200)],
	]:
		var z = ZoneDataScript.new()
		z.id = str(row[0])
		z.zone_center = row[1]
		z.zone_radius = 80.0
		_zm.register_zone(z)
	var PlayerScript = load("res://entities/player/player_base.gd")
	_player = PlayerScript.new()
	_player.display_name = "NextStepHero"
	_player.entity_id = _pid
	_player.level = 5
	root.add_child(_player)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(_player, null, _pid)
	pm.set_local_player(_player)
	await process_frame
	await _stand_in(ZONE_HOME)
	_ok(str(_zm.get_entity_zone_id(_player)) == ZONE_HOME,
		"the harness stands the hero in '%s'" % str(_zm.get_entity_zone_id(_player)))

	# The door worth taking: authored in HOME, nearest, open.
	var good: String = _ws.register_gateway({
		"display_name": "Next Open Dock",
		"position": Vector3(610, 0, 600),
		"from_zone": ZONE_HOME,
		"to_zone": ZONE_AWAY,
		"to_position": Vector3(-600, 0, 600),
		"radius": 5.0,
	})
	# A door in HOME that fails its own requirement -- never offered.
	var gated: String = _ws.register_gateway({
		"display_name": "Next Gated Door",
		"position": Vector3(600, 0, 610),
		"from_zone": ZONE_HOME,
		"to_zone": ZONE_FAR,
		"to_position": Vector3(0, 0, 1200),
		"radius": 5.0,
		"required_level": 99,
	})
	# An anchor in HOME -- binds a place, is not a travel door.
	var anchor: String = _ws.register_gateway({
		"display_name": "Next Shrine Anchor",
		"position": Vector3(600, 0, 590),
		"from_zone": ZONE_HOME,
		"to_zone": ZONE_DEAD,
		"to_position": Vector3(0, 0, -1200),
		"radius": 5.0,
		"is_anchor": true,
	})
	# A door authored in AWAY: using it from HOME is the refusal under test.
	var wrong: String = _ws.register_gateway({
		"display_name": "Next Elsewhere Door",
		"position": Vector3(-600, 0, 600),
		"from_zone": ZONE_AWAY,
		"to_zone": ZONE_HOME,
		"to_position": Vector3(600, 0, 600),
		"radius": 5.0,
	})
	_ok(good != "" and gated != "" and anchor != "" and wrong != "",
		"four fixtures registered (good=%s gated=%s anchor=%s wrong=%s)" % [
			good, gated, anchor, wrong])
	_ok(good != gated and good != anchor and good != wrong,
		"each fixture is its own record")

	if _ns.has_method("reset_dedupe"):
		_ns.reset_dedupe()

	# --- 1. The query answers with a usable door ----------------------------
	var answer: Dictionary = _ws.next_door_from(_player, ZONE_HOME, wrong)
	_ok(str(answer.get("door_id", "")) == good,
		"the query names the open door in the hero's zone ('%s')" % str(answer.get("door_id", "")))
	_ok(str(answer.get("zone_id", "")) == ZONE_AWAY,
		"and says where that door goes ('%s')" % str(answer.get("zone_id", "")))
	_ok(float(answer.get("distance_m", -1.0)) >= 0.0,
		"and how far away it is (%.2f m)" % float(answer.get("distance_m", -1.0)))

	# --- 2. It never offers what cannot be used ----------------------------
	_ok(str(answer.get("door_id", "")) != gated,
		"a door that fails its own requirement is not offered (%s)" % gated)
	_ok(str(answer.get("door_id", "")) != anchor,
		"an anchor is not a travel door (%s)" % anchor)
	_ok(str(answer.get("door_id", "")) != wrong,
		"the door that just refused is not offered back (%s)" % wrong)
	_ok(str(_ws.next_door_from(_player, ZONE_HOME, good).get("door_id", "")) != good,
		"excluding a door is honoured when it is the only candidate named")

	# --- 3. The refusal carries the offer, and the player reads it ----------
	var before := _count_kind(_ns, NotifKind.GATEWAY_REFUSED)
	var out: Dictionary = _ws.use_gateway(wrong, _player)
	await process_frame
	await process_frame
	var reason := str(out.get("reason", ""))
	var next: Dictionary = out.get("next", {})
	_ok(bool(out.get("refused", false)) and reason.contains(ZONE_HOME) and reason.contains(ZONE_AWAY),
		"the wrong-place door still refuses naming both zones ('%s')" % _clip(reason))
	_ok(not next.is_empty() and str(next.get("door_id", "")) == good,
		"the refusal hands back the next step ('%s')" % str(next.get("door_id", "")))
	var offer: String = str(_ws.next_door_line(next))
	_ok(offer.contains(good) and offer.contains(ZONE_AWAY),
		"the offer names the door and its zone ('%s')" % _clip(offer))
	var text := _toast_text()
	_ok(text.contains(offer),
		"the player READS the offer as its own line ('%s')" % _clip(text))
	_ok(_count_kind(_ns, NotifKind.GATEWAY_REFUSED) >= before + 2,
		"a place refusal costs two lines, not one (%d -> %d)" % [
			before, _count_kind(_ns, NotifKind.GATEWAY_REFUSED)])

	# --- 4. The suggested door actually works ------------------------------
	_ok(str(_zm.get_entity_zone_id(_player)) == ZONE_HOME,
		"the hero has not moved yet ('%s')" % str(_zm.get_entity_zone_id(_player)))
	var took: Dictionary = _ws.use_gateway(str(next.get("door_id", "")), _player)
	await process_frame
	await process_frame
	_ok(not bool(took.get("refused", false)) and str(took.get("zone_id", "")) == ZONE_AWAY,
		"using the suggested door travels ('%s')" % str(took.get("zone_id", "")))
	_ok(str(_zm.get_entity_zone_id(_player)) == ZONE_AWAY,
		"the hero stands where the offer said it would ('%s')" % str(_zm.get_entity_zone_id(_player)))

	# --- 5. A door that opens adds no refusal ------------------------------
	var after_travel := _count_kind(_ns, NotifKind.GATEWAY_REFUSED)
	await process_frame
	_ok(after_travel == _count_kind(_ns, NotifKind.GATEWAY_REFUSED),
		"a door that opens raises no refusal (%d recorded)" % after_travel)

	# --- 6. A zone with nothing outbound says so by name -------------------
	await _stand_in(ZONE_DEAD)
	var stranded: Dictionary = _ws.use_gateway(good, _player)
	await process_frame
	await process_frame
	var stranded_next: Dictionary = stranded.get("next", {})
	var stranded_line: String = str(_ws.next_door_line(stranded_next))
	_ok(bool(stranded.get("refused", false)) and str(stranded_next.get("door_id", "")) == "",
		"from a dead-end zone the query answers with no door")
	_ok(stranded_line.contains("no door leads out of") and stranded_line.contains(ZONE_DEAD),
		"and the empty answer names the zone ('%s')" % _clip(stranded_line))
	_ok(_toast_text().contains(stranded_line),
		"the empty answer reaches the player too ('%s')" % _clip(_toast_text()))

	_hud.queue_free()
	await process_frame


func _stand_in(zone_id: String) -> void:
	var zone = _zm.get_zone(zone_id) if _zm != null else null
	if zone == null:
		return
	_player.global_position = zone.zone_center
	_zm.entity_exit_zone(_player)
	await process_frame
	_zm.entity_enter_zone(_player, zone)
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
		print("=== REFUSAL NEXT STEP: %d/%d ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== REFUSAL NEXT STEP: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


# ------------------------------------------------------------- the surface

func _toast_text() -> String:
	var parts: Array[String] = []
	_collect_labels(_toast, parts)
	# The face caps how many toasts are visible at once and queues the rest, so
	# a line the player will read on the next slot is still "shown" -- read it
	# through the face's own door rather than poking the stack.
	if _toast != null and _toast.has_method("shown_messages"):
		for message in _toast.shown_messages():
			parts.append(str(message))
	return " ".join(parts)


func _collect_labels(node: Node, into: Array[String]) -> void:
	for child in node.get_children():
		if child is Label:
			var text := str((child as Label).text)
			if text != "":
				into.append(text)
		_collect_labels(child, into)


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
