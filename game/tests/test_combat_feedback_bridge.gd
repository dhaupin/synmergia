## test_combat_feedback_bridge -- one voice for the combat HUD, for the right
## body only.
##
## The bridge (`ui/hud/combat_feedback_bridge.gd`) is installed on EVERY
## playable scene, so its receivers are the surfaces the player looks at all
## session: the CombatLog rows, the floating numbers, the minimap loot glints
## and the A11yService live region. Three questions are graded here:
##
##   1. THE EVENT TABLE IS LIVE. Every hub signal the bridge subscribes to has
##      a real emitter somewhere (damage_dealt / hit_resolved / heal_dealt in
##      entity.gd, combat_system.gd, skill.gd, enemy_ai.gd; kill_rewarded in
##      kill_rewards.gd; the three ground_loot_* rows in ground_loot_service.gd;
##      quest_updated / quest_completed on QuestService). Leg 1 asserts the hub
##      really carries each signal and the bridge really connected it, so a
##      renamed signal fails here instead of going silent in the field.
##
##   2. THE HERO'S LOG IS THE HERO'S. Measured before this round: a blow between
##      two distant NPCs, and a distant NPC's kill, each wrote a row into the
##      local player's combat log -- the heal path filtered by local player and
##      the damage / whiff / kill paths did not, so a wolf pack fighting across
##      the plain scrolled the hero's log with lines they never saw happen. The
##      floating number is still drawn over ANY body (it is world feedback, and
##      it is drawn where the blow landed), but a LOG ROW is the player's own.
##
##   3. ONE CONNECTION, ONE ROW. `bind()` is the only entry point and HudLayer
##      calls it once per install; a second call must not double every row, and
##      a bridge whose CombatLog is absent must still draw its numbers.
##
## The CombatLog is a RECORDING STUB here on purpose: the row the bridge writes
## is the thing graded, and the real log's own rendering is `test_chat_dock` /
## `test_combat_log_*` territory. The floating numbers are the REAL
## DamageNumbers node the bridge builds itself.
extends SceneTree

const BridgeScript = preload("res://ui/hud/combat_feedback_bridge.gd")
const ZONE: String = "zone_starter_plains"


## The rows the bridge asked the log to write.
class RecordingLog extends Node:
	var rows: Array[String] = []

	func add_message(text: String, _entry_type: int = 2) -> void:
		rows.append(text)

	func log_damage(target: String, amount: int, _type: String = "", attacker: String = "") -> void:
		rows.append("damage %s %d %s" % [target, amount, attacker])

	func log_critical(target: String, amount: int) -> void:
		rows.append("crit %s %d" % [target, amount])

	func log_heal(target: String, amount: int, _source: String = "") -> void:
		rows.append("heal %s %d" % [target, amount])

	func log_miss(text: String) -> void:
		rows.append("miss %s" % text)

	func log_loot(item_name: String, quantity: int = 1) -> void:
		rows.append("loot %s %d" % [item_name, quantity])

	func log_system(message: String) -> void:
		rows.append("system %s" % message)


## The minimap glints: the bridge adds `loot_<id>` and removes it on pickup.
class RecordingMinimap extends Node:
	const MARKER_LOOT: int = 9
	var markers: Dictionary = {}

	func add_marker(entity_id: String, _position: Vector3, _type: int, _label: String = "", _x: Variant = null, _y: Variant = null) -> void:
		markers[entity_id] = true

	func remove_marker(entity_id: String) -> void:
		markers.erase(entity_id)


## The bridge reads `skill_name` off whatever the signal carries; the refusal
## row must name the skill, so the fake names it.
class FakeNamedSkill extends RefCounted:
	var skill_id := ""
	var skill_name := ""

	func _init(id: String, display: String) -> void:
		skill_id = id
		skill_name = display


var _pass: int = 0
var _fail: int = 0
var _hub: Node = null
var _pm: Node = null
var _hud: CanvasLayer = null
var _bridge: Node = null
var _log: RecordingLog = null
var _map: RecordingMinimap = null
var _dn: Node = null
var _hero = null
var _npc_a = null
var _npc_b = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


func _rows() -> Array[String]:
	return _log.rows


func _row_count() -> int:
	return _log.rows.size()


## Rows whose text starts with `prefix` -- the log also carries the hero's
## regeneration ticks and a reward row, which are not the row under test.
func _count_prefix(prefix: String) -> int:
	var n: int = 0
	for row in _log.rows:
		if row.begins_with(prefix):
			n += 1
	return n


func _numbers() -> Array:
	var out: Array = []
	for n in _dn.get("_active_numbers"):
		if n.get("label", null) == null:
			continue
		out.append(n)
	return out


func _clear_numbers() -> void:
	_dn.get("_active_numbers").clear()


## A fresh HUD with (or without) a CombatLog, a Minimap and a bridge, the way
## HudLayer installs them.
func _mount(name: String, with_log: bool) -> Dictionary:
	var hud := CanvasLayer.new()
	hud.name = name
	root.add_child(hud)
	var log := RecordingLog.new() if with_log else null
	if log != null:
		log.name = "CombatLog"
		hud.add_child(log)
	var map := RecordingMinimap.new()
	map.name = "Minimap"
	hud.add_child(map)
	var bridge: Node = BridgeScript.new()
	bridge.name = "CombatFeedbackBridge"
	hud.add_child(bridge)
	bridge.bind(hud)
	return {"hud": hud, "log": log, "map": map, "bridge": bridge,
		"dn": hud.get_node_or_null("DamageNumbers")}


func _run() -> void:
	await process_frame
	_hub = root.get_node_or_null("EventHub")
	_pm = root.get_node_or_null("PlayerManager")
	var svc = root.get_node_or_null("SpawnService")
	if not _check(_hub != null and _pm != null and svc != null,
			"SpawnService + PlayerManager + EventHub are up"):
		_finish()
		return

	# The camera must be IN FRONT of the bodies: `_spawn_number` refuses a body
	# behind the camera (a mirrored point would float in the wrong place), so a
	# camera at the origin with the dummies on its own z plane draws nothing.
	var cam := Camera3D.new()
	var cam_root := Node3D.new()
	root.add_child(cam_root)
	cam_root.add_child(cam)
	cam.position = Vector3(0.0, 2.0, 10.0)
	cam.look_at(Vector3(2.0, 0.0, 0.0))
	cam.current = true
	await process_frame

	# -- 1. the event table is live -------------------------------------------
	# A renamed or deleted hub signal is the failure this is for: the bridge's
	# guards are `has_signal`-shaped, so a rename leaves it silently deaf.
	for sig in ["damage_dealt", "hit_resolved", "heal_dealt", "kill_rewarded",
			"ground_loot_spawned", "ground_loot_picked_up", "ground_loot_despawned"]:
		_check(_hub.has_signal(sig), "the hub carries the bridge's signal: %s" % sig)
	var qs = root.get_node_or_null("QuestService")
	_check(qs != null and qs.has_signal("quest_updated") and qs.has_signal("quest_completed"),
		"QuestService carries the bridge's two quest signals")

	var mounted := _mount("HudLayer", true)
	_hud = mounted["hud"]
	_bridge = mounted["bridge"]
	_log = mounted["log"]
	_map = mounted["map"]
	_dn = mounted["dn"]
	if not _check(_dn != null, "the bridge builds its DamageNumbers on the HUD"):
		_finish()
		return
	_check(_hub.damage_dealt.is_connected(_bridge._on_combat_damage)
			and _hub.kill_rewarded.is_connected(_bridge._on_kill_rewarded)
			and _hub.ground_loot_picked_up.is_connected(_bridge._on_ground_loot_picked_up),
		"the bridge connected the hub's combat and loot rows onto the live hud")
	_check(qs == null or qs.quest_completed.is_connected(_bridge._on_quest_completed),
		"the bridge connected the quest rows")

	# -- the bodies -----------------------------------------------------------
	_hero = svc.spawn_enemy_direct("training_dummy", Vector3(2.0, 0.0, 0.0), ZONE, 1, -1, false)
	_npc_a = svc.spawn_enemy_direct("training_dummy", Vector3(9.0, 0.0, 0.0), ZONE, 1, -1, false)
	_npc_b = svc.spawn_enemy_direct("training_dummy", Vector3(12.0, 0.0, 0.0), ZONE, 1, -1, false)
	if not _check(_hero != null and _npc_a != null and _npc_b != null, "the three bodies are spawned"):
		_finish()
		return
	_pm.set_local_player(_hero)
	await process_frame

	# -- 2. the hero's own blow writes the row --------------------------------
	_clear_numbers()
	_log.rows.clear()
	var rows_before: int = _row_count()
	_npc_b.take_damage(7, _hero)
	await process_frame
	_check(_row_count() == rows_before + 1, "the hero's blow writes one log row",
		"rows %d -> %d %s" % [rows_before, _row_count(), str(_rows())])
	_check(_numbers().size() == 1, "the hero's blow draws one number",
		"numbers=%d" % _numbers().size())

	# -- 3. a blow between two distant NPCs stays out of the hero's log --------
	# MEASURED BEFORE THE FIX: this wrote a "damage <name> 7 " row, so a fight
	# across the plain scrolled the hero's log with a blow they never saw.
	_clear_numbers()
	_log.rows.clear()
	_npc_b.take_damage(7, _npc_a)
	await process_frame
	_check(_row_count() == 0, "an NPC-on-NPC blow writes NO hero log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	_check(_numbers().size() == 1, "an NPC-on-NPC blow still floats over the body it hit",
		"numbers=%d" % _numbers().size())

	# -- 4. heals: the row is the hero's, the float is the world's -------------
	_log.rows.clear()
	_npc_a.heal(5)
	await process_frame
	_check(_row_count() == 0, "another body's heal writes NO hero log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	# A body at full health heals for zero and the hub stays quiet, so the hero
	# is hurt first: the row under test is a heal that really happened. The
	# hero also regenerates every tick, so the check counts the row under test
	# (a 5-point heal), not the whole log.
	_hero.take_damage(20, _npc_a)
	await process_frame
	_log.rows.clear()
	_hero.heal(5)
	await process_frame
	_check(_count_prefix("heal you 5") == 1, "the hero's own heal writes one log row",
		"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 5. whiffs: same split ------------------------------------------------
	_log.rows.clear()
	var miss := {"hit_result": CombatMath.HitResult.MISS}
	_hub.hit_resolved.emit(_npc_a, _npc_b, miss, null, 0)
	await process_frame
	_check(_row_count() == 0, "a whiff between two NPCs writes NO hero log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	_log.rows.clear()
	_hub.hit_resolved.emit(_npc_a, _hero, miss, null, 0)
	await process_frame
	_check(_row_count() == 1, "a whiff against the hero writes one log row",
		"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 6. kills: the hero's credit only -------------------------------------
	_log.rows.clear()
	_hub.kill_rewarded.emit(_npc_b, _npc_a, {"xp": 5, "gold": 2})
	await process_frame
	_check(_row_count() == 0, "another body's kill writes NO hero log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	# The hero has been hurt above, so it regenerates every tick and a RAW row
	# count grades the regen floats. The kill row is the one under test.
	_log.rows.clear()
	_hub.kill_rewarded.emit(_npc_b, _hero, {"xp": 5, "gold": 2})
	await process_frame
	_check(_count_prefix("Training Dummy killed") == 1, "the hero's kill writes one log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	_log.rows.clear()
	_hub.kill_rewarded.emit(_npc_b, _npc_a,
		{"xp": 5, "gold": 2, "party_shared": true, "player_id": str(_hero.entity_id)})
	await process_frame
	_check(_count_prefix("Training Dummy killed") == 1,
		"a party-shared kill credited to the hero writes one row",
		"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 7. loot: the glint is the world's, the row is the hero's -------------
	_log.rows.clear()
	_map.markers.clear()
	_hub.ground_loot_spawned.emit("loot_a", Vector3(9.0, 0.0, 0.0), [])
	await process_frame
	_check(_map.markers.has("loot_loot_a"), "a spawned drop adds a minimap glint",
		str(_map.markers.keys()))
	_hub.ground_loot_picked_up.emit(_npc_a, "loot_a", [])
	await process_frame
	_check(not _map.markers.has("loot_loot_a"), "a pickup removes the glint",
		str(_map.markers.keys()))
	# The hero regenerates during this leg, so a raw row count would grade the
	# regen floats. A loot row is the one under test.
	_check(_count_prefix("loot ") == 0, "another body's pickup writes NO hero loot row",
		"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 8. one connection, one row -------------------------------------------
	# HudLayer installs once, but a re-install or a manual bind must not double
	# every row: the connect guards are what stop it.
	_log.rows.clear()
	_bridge.bind(_hud)
	_npc_b.take_damage(3, _hero)
	await process_frame
	_check(_row_count() == 1, "a second bind() still writes one row per blow",
		"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 8b. a refused cast is spoken once, for the hero only -----------------
	# Round 71: `CombatSystem.skill_refused` existed and nobody connected it, so
	# a press that did nothing said nothing. The row is the hero's own, in the
	# skill's own words, and one per refusal.
	var cs = root.get_node_or_null("CombatSystem")
	if _check(cs != null and cs.has_signal("skill_refused"),
			"CombatSystem carries the skill_refused signal"):
		_check(cs.skill_refused.is_connected(_bridge._on_skill_refused),
			"the bridge connected the refusal row")
		_log.rows.clear()
		cs.skill_refused.emit(_hero, FakeNamedSkill.new("skill_alpha", "Alpha"),
			"no_mana", "Not enough mana (10 needed).")
		await process_frame
		_check(_count_prefix("system ") == 1, "the hero's refused cast writes one log row",
			"rows=%d %s" % [_row_count(), str(_rows())])
		_check(_count_prefix("system Alpha: Not enough mana (10 needed).") == 1,
			"the refusal row names the skill and keeps the words",
			"rows=%d %s" % [_row_count(), str(_rows())])
		_log.rows.clear()
		cs.skill_refused.emit(_npc_a, FakeNamedSkill.new("skill_beta", "Beta"),
			"no_mana", "Not enough mana (10 needed).")
		await process_frame
		_check(_row_count() == 0, "another body's refused cast writes NO hero row",
			"rows=%d %s" % [_row_count(), str(_rows())])
		# A refusal with no words is not a row: the bar already dims the slot.
		_log.rows.clear()
		cs.skill_refused.emit(_hero, null, "no_skill", "")
		await process_frame
		_check(_row_count() == 0, "a refusal with no words writes no row",
			"rows=%d %s" % [_row_count(), str(_rows())])
		# A second bind must not double the row: the connect guard is the law.
		_log.rows.clear()
		_bridge.bind(_hud)
		cs.skill_refused.emit(_hero, null, "no_mana", "Not enough mana (10 needed).")
		await process_frame
		_check(_count_prefix("system ") == 1, "a second bind() still writes one refusal row",
			"rows=%d %s" % [_row_count(), str(_rows())])

	# -- 9. a missing receiver degrades, it does not crash --------------------
	var bare := _mount("HudLayerBare", false)
	var bare_bridge: Node = bare["bridge"]
	var bare_dn: Node = bare["dn"]
	_check(bare_bridge != null and bare_dn != null,
		"a bridge with no CombatLog still builds its numbers")
	_clear_numbers()
	_npc_a.take_damage(4, _hero)
	await process_frame
	_check(_numbers().size() == 1, "a missing log does not stop the floating number",
		"numbers=%d" % _numbers().size())
	bare["hud"].queue_free()
	bare_bridge = null

	# -- 10. nothing for nothing ----------------------------------------------
	_log.rows.clear()
	_clear_numbers()
	_hub.damage_dealt.emit(_npc_a, _npc_b, 0, "physical", false)
	await process_frame
	_check(_row_count() == 0 and _numbers().is_empty(),
		"a zero-amount event writes no row and no number",
		"rows=%d numbers=%d" % [_row_count(), _numbers().size()])

	_finish()


func _finish() -> void:
	print("test_combat_feedback_bridge: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
