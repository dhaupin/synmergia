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
##   4. A SOAKED BLOW IS DRAWN. `DamageNumbers.show_absorb()` had no caller, so
##      a blow a shield pool swallowed drew nothing -- and a FULLY absorbed
##      hit is the one case where `damage_dealt` never fires. The absorb event
##      carries the MEASURED soak, so the float names what the pool lost.
##
## The CombatLog is a RECORDING STUB here on purpose: the row the bridge writes
## is the thing graded, and the real log's own rendering is `test_chat_dock` /
## `test_combat_log_*` territory. The floating numbers are the REAL
## DamageNumbers node the bridge builds itself.
extends SceneTree

const BridgeScript = preload("res://ui/hud/combat_feedback_bridge.gd")
const ShieldFactory = preload("res://core/combat/status_effect_factory.gd")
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
## What the live region actually said, and what the notification pipeline
## actually sent. A whiff's words are the thing graded in leg 5b, so they are
## recorded from the two surfaces that carry them rather than inferred from
## the bridge's source.
var _a11y: Node = null
var _notif: Node = null
var _spoken: Array = []
var _toasts: Array = []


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


func _on_spoken(text: String, politeness: int) -> void:
	_spoken.append({"text": text, "politeness": politeness})


func _on_notification_sent(entity_id: String, notification: Dictionary) -> void:
	_toasts.append({"to": entity_id, "message": str(notification.get("message", ""))})


## Emit ONE whiff and report the sentence the player would hear plus the toast
## the notification pipeline sent. An empty string means nothing was said --
## a silent whiff is a measurement, not a pass.
func _whiff(attacker, defender, outcome: int) -> Dictionary:
	var spoken_before: int = _spoken.size()
	var toasts_before: int = _toasts.size()
	_hub.hit_resolved.emit(attacker, defender, {"hit_result": outcome}, null, 0)
	var waited := 0.0
	while _spoken.size() <= spoken_before and waited < 4.0:
		await create_timer(0.02).timeout
		waited += 0.02
	var said: String = ""
	if _spoken.size() > spoken_before:
		said = str(_spoken[_spoken.size() - 1].get("text", ""))
	var toast: String = ""
	if _toasts.size() > toasts_before:
		toast = str(_toasts[_toasts.size() - 1].get("message", ""))
	return {"said": said, "toast": toast}


## Emit ONE block and report the sentence the player would hear plus the toast
## the pipeline sent. `stopped` is the soak the hit table puts on the record
## (`blocked_damage`), `through` is the chip the swing still dealt. An empty
## string means nothing was said, which is a measurement, not a pass.
## `applied` is `blocked_applied` -- the damage the block really MOVED, which
## the hit table stamps when it resolves the blow. -1 means the record predates
## that field, so the readout falls back to the rated soak.
func _block(attacker, defender, stopped: int, through: int, applied: int = -1) -> Dictionary:
	var spoken_before: int = _spoken.size()
	var toasts_before: int = _toasts.size()
	var outcome := {"hit_result": CombatMath.HitResult.BLOCK, "blocked_damage": stopped}
	if applied >= 0:
		outcome["blocked_applied"] = applied
	_hub.hit_resolved.emit(attacker, defender, outcome, null, through)
	var waited := 0.0
	while _spoken.size() <= spoken_before and waited < 1.0:
		await create_timer(0.02).timeout
		waited += 0.02
	var said: String = ""
	if _spoken.size() > spoken_before:
		said = str(_spoken[_spoken.size() - 1].get("text", ""))
	var toast: String = ""
	if _toasts.size() > toasts_before:
		toast = str(_toasts[_toasts.size() - 1].get("message", ""))
	return {"said": said, "toast": toast}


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


## The text of every active float of one animation `type` ("Absorb", "Heal",
## a damage school). The hero's regeneration stream draws heal floats in the
## same frames, so a leg names the family it is grading instead of counting.
func _floats_of_type(kind: String) -> Array[String]:
	var out: Array[String] = []
	for n in _numbers():
		if str(n.get("type", "")) != kind:
			continue
		var lbl = n.get("label", null)
		out.append(str(lbl.text) if lbl != null else "?")
	return out


## The text of every active float that is neither a soak nor a heal -- the
## damage float family, whatever school it was written in.
func _damage_floats() -> Array[String]:
	var out: Array[String] = []
	for n in _numbers():
		var kind := str(n.get("type", ""))
		if kind == "Absorb" or kind == "Heal":
			continue
		var lbl = n.get("label", null)
		out.append(str(lbl.text) if lbl != null else "?")
	return out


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
	# Leg 4 hurt the hero, and a body below full health regenerates one point
	# per tick -- a `heal you 1` row each. Those rows are not this leg's, but
	# they land in the same window: a window that spans several ticks counts
	# them (CI godot (g5) failed with rows=10, nine of them heals). Full health
	# writes no heal row, so the hero is topped up first.
	_hero.heal(100000)
	await process_frame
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

	# -- 5b. a whiff's WORDS name the right body ------------------------------
	# Round 87's hypothesis, measured here rather than read off the source: a
	# whiff AGAINST the hero spoke "You miss.", which names the hero's swing
	# for a blow the hero never threw. The feed's Miss line therefore could not
	# be attributed to a body, and that is why round 85's twelve Miss lines went
	# unexplained. Each leg prints what the live region and the toast carried.
	_a11y = root.get_node_or_null("A11yService")
	_notif = root.get_node_or_null("NotificationService")
	# A body at full health regenerates nothing, and a pending line from an
	# earlier leg would be read as this leg's own sentence. Both are drained so
	# the only line in the window is the whiff under test.
	_hero.heal(100000)
	var drain := 0.0
	while drain < 5.0 and (_a11y == null or int(_a11y.pending_announcements()) > 0):
		await create_timer(0.02).timeout
		drain += 0.02
	if _check(_a11y != null and _a11y.has_method("announce"),
			"A11yService is up, so a spoken whiff is measurable"):
		if not _a11y.announcement_spoken.is_connected(_on_spoken):
			_a11y.announcement_spoken.connect(_on_spoken)
	if _check(_notif != null and _notif.has_signal("notification_sent"),
			"NotificationService is up, so a whiff toast is measurable"):
		if not _notif.notification_sent.is_connected(_on_notification_sent):
			_notif.notification_sent.connect(_on_notification_sent)

	# 1. The hero swings and misses: the sentence is the hero's own swing.
	var w := await _whiff(_hero, _npc_a, CombatMath.HitResult.MISS)
	_check(str(w.said) == "Your attack missed.",
		"a MISS the hero threw speaks about the hero's attack ('%s')" % str(w.said))
	_check(str(w.toast) == str(w.said),
		"the miss toast repeats the spoken words ('%s')" % str(w.toast))

	# 2. The hero is the DEFENDER: the attacker's aim failed, so the sentence
	# must not say the hero missed anything.
	w = await _whiff(_npc_a, _hero, CombatMath.HitResult.MISS)
	_check(str(w.said) == "The attack missed you.",
		"a MISS against the hero names the ATTACK, not the hero ('%s')" % str(w.said))
	_check(not str(w.said).begins_with("You miss"),
		"the hero is never told they missed a swing they did not throw ('%s')" % str(w.said))
	_check(str(w.toast) == str(w.said),
		"the defender's miss toast repeats the spoken words ('%s')" % str(w.toast))

	# 3. A dodge IS the defender's own act: the sentence keeps the hero as the
	# actor, and it is one sentence on both surfaces.
	w = await _whiff(_npc_a, _hero, CombatMath.HitResult.EVADE)
	_check(str(w.said) == "You dodge.", "a dodge against the hero says the hero dodged ('%s')" % str(w.said))
	_check(str(w.toast) == str(w.said), "the dodge toast repeats the spoken words ('%s')" % str(w.toast))

	# 4. A parry reads as a parry on both sides (the attacker's swing was
	# parried, not "missed").
	w = await _whiff(_npc_a, _hero, CombatMath.HitResult.PARRY)
	_check(str(w.said) == "You parry.", "a parry against the hero says the hero parried ('%s')" % str(w.said))
	w = await _whiff(_hero, _npc_a, CombatMath.HitResult.EVADE)
	_check(str(w.said) == "Your attack was dodged.",
		"the hero's dodged swing says it was DODGED, not merely missed ('%s')" % str(w.said))
	_check(str(w.toast) == str(w.said),
		"the attacker's dodge toast repeats the spoken words ('%s')" % str(w.toast))

	# 5. A second identical whiff is a second event. The bridge announces with a
	# KEY for this reason: an unkeyed repeat inside A11yService's 1.5 s window is
	# dropped, and a real dodge would go silent.
	await _whiff(_npc_a, _hero, CombatMath.HitResult.EVADE)
	var spoken_before: int = _spoken.size()
	_hub.hit_resolved.emit(_npc_a, _hero, {"hit_result": CombatMath.HitResult.EVADE}, null, 0)
	var waited := 0.0
	while _spoken.size() <= spoken_before and waited < 4.0:
		await create_timer(0.02).timeout
		waited += 0.02
	var repeat_said: String = ""
	if _spoken.size() > spoken_before:
		repeat_said = str(_spoken[_spoken.size() - 1].get("text", ""))
	_check(repeat_said == "You dodge.",
		"a second identical whiff still speaks ('%s' after %d spoken lines)" % [repeat_said, _spoken.size()])

	# 6. A whiff between two other bodies still toasts nothing to the hero
	# (the log-row half of the same split is leg 5 above).
	var toast_before: int = _toasts.size()
	_hub.hit_resolved.emit(_npc_a, _npc_b, {"hit_result": CombatMath.HitResult.MISS}, null, 0)
	await create_timer(0.6).timeout
	_check(_toasts.size() == toast_before,
		"a whiff between two other bodies toasts nothing to the hero",
		"toasts +%d %s" % [_toasts.size() - toast_before, str(_toasts)])
	_log.rows.clear()

	# -- 5c. a block names the number the shield stopped ----------------------
	# MEASURED BEFORE THE FIX: a block toasted the bare word "Blocked!" in both
	# directions (notify_combat REWRITES that type) and nothing was spoken, so
	# a player could not tell a block from a miss with a shield, and could not
	# tell whose shield it was. The two numbers are the hit table's own:
	# `blocked_damage` is the soak, the `amount` argument is the chip.
	var b := await _block(_npc_a, _hero, 9, 3)
	_check(str(b.said).contains("9") and str(b.said).contains("You block"),
		"a block against the hero names the hero's shield and the soaked number ('%s')" % str(b.said))
	_check(str(b.toast) == str(b.said),
		"the block toast repeats the spoken sentence, not a bare word ('%s')" % str(b.toast))
	var b2 := await _block(_hero, _npc_a, 9, 3)
	_check(str(b2.said).contains("9") and str(b2.said).begins_with("Your attack was blocked"),
		"a block the hero threw names the hero's own swing, with the same number ('%s')" % str(b2.said))
	_check(str(b2.said) != str(b.said),
		"the two sides of one block read differently ('%s' vs '%s')" % [str(b.said), str(b2.said)])
	_check(str(b2.toast) == str(b2.said),
		"the attacker's block toast repeats its own sentence ('%s')" % str(b2.toast))
	# The reported number is the damage the block MOVED, not the shield's rated
	# value. MEASURED BEFORE THE FIX: a 30-value shield behind an 8-damage blow
	# spoke "You block 30 damage (1 got through)" -- 31 damage claimed out of 8.
	var b_moved := await _block(_npc_a, _hero, 30, 1, 7)
	_check(str(b_moved.said).contains("7") and not str(b_moved.said).contains("30"),
		"a block reports the 7 it moved, never the 30 it is rated at ('%s')" % str(b_moved.said))
	var b_attacker := await _block(_hero, _npc_a, 30, 1, 7)
	_check(str(b_attacker.said).contains("7") and not str(b_attacker.said).contains("30"),
		"the attacker's side reads the same moved number ('%s')" % str(b_attacker.said))
	# A record with no soak field still names the chip that got through rather
	# than falling back to a word.
	var b3 := await _block(_npc_a, _hero, 0, 4)
	_check(str(b3.said).contains("4 damage got through"),
		"a block with no soak field names the chip that got through ('%s')" % str(b3.said))
	# A block between two other bodies stays off the hero's surfaces, and the
	# hero's own block still writes its log row.
	var toast_before_block: int = _toasts.size()
	var spoken_before_block: int = _spoken.size()
	_hub.hit_resolved.emit(_npc_a, _npc_b,
		{"hit_result": CombatMath.HitResult.BLOCK, "blocked_damage": 5}, null, 2)
	await create_timer(0.6).timeout
	_check(_toasts.size() == toast_before_block and _spoken.size() == spoken_before_block,
		"a block between two other bodies says nothing to the hero",
		"toasts +%d spoken +%d" % [_toasts.size() - toast_before_block, _spoken.size() - spoken_before_block])
	_log.rows.clear()
	_hub.hit_resolved.emit(_npc_a, _hero,
		{"hit_result": CombatMath.HitResult.BLOCK, "blocked_damage": 5}, null, 2)
	await process_frame
	_check(_count_prefix("Training Dummy blocks") == 1,
		"a block against the hero still writes one log row",
		"rows=%d %s" % [_row_count(), str(_rows())])
	_log.rows.clear()

	# -- 5d. the block FLOAT carries the number, and the pipeline stops rewriting
	# MEASURED BEFORE THE FIX: the float over the defender drew the bare label
	# `Block` while a landed hit drew its amount, so a shield stop was the one
	# outcome with no number over the body. And `NotificationService.notify_combat`
	# replaced a BLOCK/DODGE/PARRY sentence with a bare word, so even a correct
	# sentence could not reach the player under those three types.
	_check(_dn.miss_text("Block", 9) == "Block 9",
		"a block float appends the soaked number ('%s')" % str(_dn.miss_text("Block", 9)))
	_check(_dn.miss_text("Block", 0) == "Block" and _dn.miss_text("Miss", 0) == "Miss",
		"a float with no number to show still draws its bare label")
	var block_blue: Color = _dn.miss_color("Block")
	_check(block_blue == Color(0.5, 0.7, 1.0),
		"the block palette entry is unchanged (%s)" % str(block_blue))
	_clear_numbers()
	_hub.hit_resolved.emit(_npc_a, _hero,
		{"hit_result": CombatMath.HitResult.BLOCK, "blocked_damage": 9}, null, 3)
	await process_frame
	await process_frame
	var float_seen: Array[String] = []
	var float_color := Color(0, 0, 0, 0)
	for n in _numbers():
		var flbl = n.get("label", null)
		if flbl == null:
			continue
		float_seen.append(str(flbl.text))
		if str(flbl.text) == "Block 9":
			float_color = n.get("color", Color(0, 0, 0, 0))
	_check(float_seen.has("Block 9"),
		"a real block over the hero draws 'Block 9'",
		"drawn=%s" % str(float_seen))
	_check(float_seen.has("Block 9") and float_color == block_blue,
		"the numbered block float keeps the block colour (%s)" % str(float_color))
	_clear_numbers()
	# The float over the body carries the same moved number the words use.
	_clear_numbers()
	_hub.hit_resolved.emit(_npc_a, _hero,
		{"hit_result": CombatMath.HitResult.BLOCK, "blocked_damage": 30, "blocked_applied": 7}, null, 1)
	await process_frame
	await process_frame
	var moved_seen: Array[String] = []
	for n in _numbers():
		var mlbl = n.get("label", null)
		if mlbl != null:
			moved_seen.append(str(mlbl.text))
	_check(moved_seen.has("Block 7"),
		"a block float draws the moved number ('Block 7', drawn=%s)" % str(moved_seen))
	_clear_numbers()
	# A record with no soak field floats the chip that got through, never a bare
	# word: the same law `_block_words` follows.
	_clear_numbers()
	_hub.hit_resolved.emit(_npc_a, _hero,
		{"hit_result": CombatMath.HitResult.BLOCK}, null, 4)
	await process_frame
	await process_frame
	var chip_seen: Array[String] = []
	for n in _numbers():
		var clbl = n.get("label", null)
		if clbl != null:
			chip_seen.append(str(clbl.text))
	_check(chip_seen.has("Block 4"),
		"a block with no soak field floats the chip ('Block 4')",
		"drawn=%s" % str(chip_seen))
	_clear_numbers()
	# The pipeline's own words, one call at a time. BLOCK must arrive VERBATIM;
	# the three other types keep the one thing each of them promises.
	var notify_case := func(kind: String, text: String) -> String:
		var before: int = _toasts.size()
		_notif.notify_combat(str(_hero.entity_id), kind, text, true)
		var got: String = ""
		if _toasts.size() > before:
			got = str(_toasts[_toasts.size() - 1].get("message", ""))
		return got
	var block_sentence: String = "You block 9 damage (3 got through)."
	_check(str(notify_case.call("BLOCK", block_sentence)) == block_sentence,
		"notify_combat delivers a BLOCK sentence verbatim",
		"got='%s'" % str(notify_case.call("BLOCK", block_sentence)))
	var dodge_sentence: String = "You dodge."
	_check(str(notify_case.call("DODGE", dodge_sentence)) == dodge_sentence,
		"notify_combat delivers a DODGE sentence verbatim")
	var parry_sentence: String = "You parry."
	_check(str(notify_case.call("PARRY", parry_sentence)) == parry_sentence,
		"notify_combat delivers a PARRY sentence verbatim")
	_check(str(notify_case.call("CRITICAL_HIT", "14")).begins_with("CRITICAL! "),
		"a CRITICAL_HIT still carries its prefix")
	_check(str(notify_case.call("KILL", "Wolf")) == "Wolf defeated!",
		"a KILL still appends 'defeated!'")
	_check(str(notify_case.call("DEATH", "anything")) == "You have been defeated...",
		"a DEATH still speaks the death line")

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
	# EXACTLY ONE damage float for the one blow. A raw count was wrong here for
	# the same reason as section 10: the hero's regeneration stream draws heal
	# floats in the same frames, so the number under test is the blow's own.
	var blow_floats: Array[String] = []
	for n in _numbers():
		if str(n.get("type", "")) == "Heal":
			continue
		var blbl = n.get("label", null)
		blow_floats.append(str(blbl.text) if blbl != null else "?")
	_check(blow_floats.size() == 1, "a missing log does not stop the floating number",
		"numbers=%s" % str(blow_floats))
	bare["hud"].queue_free()
	bare_bridge = null

	# -- 10. nothing for nothing ----------------------------------------------
	_log.rows.clear()
	_clear_numbers()
	_hub.damage_dealt.emit(_npc_a, _npc_b, 0, "physical", false)
	await process_frame
	# The hero has been hurt in this run, so its REGENERATION ticks emit their
	# own heal floats (the log-row legs filter on a prefix for the same reason).
	# The number under test is the zero event's own -- a damage float, not a heal
	# -- so the regen stream is named and excluded instead of pretending the
	# frame is quiet.
	var stray: Array[String] = []
	for n in _numbers():
		if str(n.get("type", "")) == "Heal":
			continue
		var slbl = n.get("label", null)
		stray.append(str(slbl.text) if slbl != null else "?")
	_check(_row_count() == 0 and stray.is_empty(),
		"a zero-amount event writes no row and no number",
		"rows=%d numbers=%d stray=%s" % [_row_count(), _numbers().size(), str(stray)])

	# -- 11. a barrier's soak is DRAWN, with the number it really ate ----------
	# `DamageNumbers.show_absorb()` existed with NO caller. A blow a shield pool
	# swallowed drew nothing, and a FULLY absorbed hit is exactly the case where
	# `damage_dealt` never fires (the bridge returns on amount <= 0). The event
	# carries the MEASURED soak, so the float names what the pool lost -- never
	# the pool's rated size (the round-115 lesson about a rated versus applied
	# number). Driven through the real body, the real shield record and the real
	# layer, not a stub.
	_check(_hub.has_signal("damage_absorbed"), "the hub carries the absorb event")
	_check(_hub.damage_absorbed.is_connected(_bridge._on_combat_absorbed),
		"the bridge connected the absorb float")
	var shield_data = load("res://data/status_effects/buff_mana_shield.tres")
	var fx = ShieldFactory.from_data(shield_data)
	if _check(fx != null and int(fx.shield_amount) > 0,
			"the authored mana shield carries a pool (%d)"
				% (int(fx.shield_amount) if fx != null else -1)):
		_npc_b.apply_status_effect(fx)
		var pool: int = int(fx.get("_shield_remaining"))
		_check(pool == int(fx.shield_amount),
			"applying the record fills the pool (%d)" % pool)
		var hp_before: int = _npc_b.health_component.current_health
		_clear_numbers()
		_log.rows.clear()
		_npc_b.take_damage(10, _hero)
		await process_frame
		var eaten: int = pool - int(fx.get("_shield_remaining"))
		_check(eaten > 0 and eaten <= 10, "the pool ate the whole small blow (%d)" % eaten)
		_check(_npc_b.health_component.current_health == hp_before,
			"a fully soaked blow takes no health (%d)"
				% _npc_b.health_component.current_health)
		_check(_floats_of_type("Absorb") == ["Absorb %d" % eaten],
			"the float names the MEASURED soak, not the rated pool (%s)"
				% str(_floats_of_type("Absorb")))
		_check(_count_prefix("damage ") == 0, "a fully soaked blow writes no damage row",
			"rows=%d %s" % [_row_count(), str(_rows())])

		# The chip that gets past the barrier still draws its own number, and the
		# floats must agree with what the body really lost.
		var left: int = int(fx.get("_shield_remaining"))
		var hp_mid: int = _npc_b.health_component.current_health
		_clear_numbers()
		_npc_b.take_damage(400, _hero)
		await process_frame
		var drained: int = left - int(fx.get("_shield_remaining"))
		_check(drained > 0 and drained <= left,
			"the next blow drains what the pool had left (%d of %d)" % [drained, left])
		_check(_floats_of_type("Absorb").has("Absorb %d" % drained),
			"the drained pool reports what it really ate (%s)"
				% str(_floats_of_type("Absorb")))
		var lost: int = hp_mid - _npc_b.health_component.current_health
		var chips := _damage_floats()
		_check((lost > 0 and chips.size() == 1) or (lost == 0 and chips.is_empty()),
			"the damage float matches what the body lost (%d hp, floats %s)"
				% [lost, str(chips)])
		if fx.is_active:
			fx.remove(_npc_b)
		_npc_b.status_effects.erase(fx)

	_finish()


func _finish() -> void:
	print("test_combat_feedback_bridge: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
