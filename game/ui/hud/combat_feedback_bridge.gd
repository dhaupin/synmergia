## CombatFeedbackBridge - the shared in-world combat feedback rows.
##
## Installed by HudLayer on EVERY playable scene (world_playable embeds
## hud_layer.tscn; globe_world calls HudLayer.ensure_installed). It is
## the ONE voice for the combat surface both worlds share:
##   - damage_dealt / heal_dealt -> floating numbers + CombatLog rows
##   - hit_resolved (miss/dodge/parry/block) -> floats + log + local toast
##   - kill_rewarded -> "+N XP, +M gold" row + float over the killer
##   - ground_loot_* -> loot row + minimap glints
##   - quest_updated / quest_completed -> tracker rows
##   - skill_refused -> one log row in the skill's own words (local only)
##
## Extracted from world_playable so the globe inherits the same rows
## without a second copy (planar-retirement Step 2); Step 5 deletes the
## planar scene and this stays.
extends Node

const DamageNumbersScript := preload("res://ui/components/damage_numbers.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

## One impact per window: a four-hit burst is one blow to the ear, not four
## stacked samples. A crit inside the window still gets its voice (it is the
## louder event); anything else waits for the next window.
const HIT_SOUND_WINDOW_MSEC: int = 70
## Beyond this, a fight is silent -- the ears localize even when the numbers
## do not. Matches the positional pool's authored falloff (unit_size 4.0,
## quiet by ~40 m) with a little room to spare.
const HIT_AUDIBLE_M: float = 25.0
## The toast type a BLOCK sentence rides. `NotificationService.notify_combat`
## REWRITES a "BLOCK" message to the bare word "Blocked!" (a legacy row from
## before this bridge owned the combat words), so a sentence sent under that
## type can never reach the player: measured, a 9-damage block toasted
## "Blocked!" and named no number in either direction. This bridge is
## notify_combat's ONLY caller, so the type is chosen for the sentence it
## carries. Priority, sound and location are the same defaults the "BLOCK"
## branch sets (LOW / COMBAT / FLOATING), so only the rewrite is skipped.
const BLOCK_TOAST_TYPE: String = "BLOCK_STRUCK"

var _hud: CanvasLayer
var _combat_log: Node
var _minimap: Node
var _damage_numbers: Node
var _last_hit_sound_msec: int = -100000
var _last_hit_sound_was_crit: bool = false


func bind(hud: CanvasLayer) -> void:
	_hud = hud
	_combat_log = _find("CombatLog")
	_minimap = _find("Minimap")
	_ensure_damage_numbers()
	_connect_all()


func _find(node_name: String) -> Node:
	if _hud == null:
		return null
	return _hud.get_node_or_null(node_name)


## The announcement voice. A11yService owns the live region; this bridge only
## feeds it, and resolves it per call so a scene without the service (a probe,
## a bare boot) degrades to silence instead of a null crash.
func _a11y() -> Node:
	return get_node_or_null("/root/A11yService")


## The hub and the player singleton are resolved by PATH for the same reason the
## a11y service is: a script-mode receipt has the nodes up but not the global
## identifiers, and a bare `EventHub` reference makes the whole bridge fail to
## COMPILE there. One door each, so no call site drifts.
func _hub() -> Node:
	return get_node_or_null("/root/EventHub")


func _local() -> Node:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_method("get_local_player"):
		return pm.get_local_player()
	return null


func _announce(text: String, politeness: int = UIStyles.LIVE_POLITE, key: String = "") -> void:
	var a11y := _a11y()
	if a11y != null and a11y.has_method("announce"):
		a11y.announce(text, politeness, key)


## A LOG ROW IS THE HERO'S, A FLOAT IS THE WORLD'S.
##
## The floating number and the minimap glint are world feedback: they are
## drawn where the blow landed, so a fight between two wolves is readable
## over the wolves. The combat log is not: it is the player's own record, and
## it scrolls their screen. Before this law the damage, whiff, block and kill
## rows were written for EVERY body in the world (the heal path was the only
## one that filtered), so a wolf pack fighting across the plain pushed the
## hero's own lines out of a 200-row log. One predicate, used by all four
## writers, so the split cannot drift again.
func _involves_local(a, b = null) -> bool:
	var local = _local()
	if local == null:
		# No seat in this world (a bare probe, a server boot): there is no
		# player's log to protect, so every row is written as before.
		return true
	if a != null and a == local:
		return true
	return b != null and b == local


## A kill is the hero's when the hero struck the blow, or when the reward
## paid the hero (a party share). `KillRewards` reports the credited body as
## `player_id`, so a party kill still writes its row.
func _kill_credited_to_local(killer, rewards: Dictionary) -> bool:
	var local = _local()
	if local == null:
		return true
	if killer != null and killer == local:
		return true
	var pid: String = str(rewards.get("player_id", ""))
	return pid != "" and ("entity_id" in local) and pid == str(local.entity_id)


## Floating combat text lives on the HUD CanvasLayer so both worlds get
## it from one owner (the planar scene used to add it under the scene
## root; a CanvasLayer projects the same way and rides the HUD lifecycle).
func _ensure_damage_numbers() -> void:
	if _hud == null:
		return
	_damage_numbers = _hud.get_node_or_null("DamageNumbers")
	if _damage_numbers == null:
		_damage_numbers = DamageNumbersScript.new()
		_damage_numbers.name = "DamageNumbers"
		_hud.add_child(_damage_numbers)


func _connect_all() -> void:
	var hub := _hub()
	if hub != null:
		if not hub.damage_dealt.is_connected(_on_combat_damage):
			hub.damage_dealt.connect(_on_combat_damage)
		if not hub.hit_resolved.is_connected(_on_hit_resolved):
			hub.hit_resolved.connect(_on_hit_resolved)
		if not hub.heal_dealt.is_connected(_on_combat_heal):
			hub.heal_dealt.connect(_on_combat_heal)
		if hub.has_signal("damage_absorbed") and not hub.damage_absorbed.is_connected(_on_combat_absorbed):
			hub.damage_absorbed.connect(_on_combat_absorbed)
		if not hub.kill_rewarded.is_connected(_on_kill_rewarded):
			hub.kill_rewarded.connect(_on_kill_rewarded)
		if not hub.ground_loot_picked_up.is_connected(_on_ground_loot_picked_up):
			hub.ground_loot_picked_up.connect(_on_ground_loot_picked_up)
		if not hub.ground_loot_spawned.is_connected(_on_ground_loot_spawned):
			hub.ground_loot_spawned.connect(_on_ground_loot_spawned)
		if not hub.ground_loot_despawned.is_connected(_on_ground_loot_despawned):
			hub.ground_loot_despawned.connect(_on_ground_loot_despawned)
	var qs := get_node_or_null("/root/QuestService")
	if qs != null and qs.has_signal("quest_updated"):
		if not qs.quest_updated.is_connected(_on_quest_updated):
			qs.quest_updated.connect(_on_quest_updated)
	if qs != null and qs.has_signal("quest_completed"):
		if not qs.quest_completed.is_connected(_on_quest_completed):
			qs.quest_completed.connect(_on_quest_completed)
	# Round 71: `CombatSystem.skill_refused` carries the sentence a refused
	# press must read. Nobody connected it, so a press that did nothing was
	# silent -- the bar dimmed the slot and the player never learned why.
	var cs := get_node_or_null("/root/CombatSystem")
	if cs != null and cs.has_signal("skill_refused"):
		if not cs.skill_refused.is_connected(_on_skill_refused):
			cs.skill_refused.connect(_on_skill_refused)
	# Round 72: the self frame raises a level and nothing was heard. The level
	# cue rides PlayerManager's own signal, so a level gained by any path (a
	# kill, a quest turn-in) makes the same sound.
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_signal("level_up"):
		if not pm.level_up.is_connected(_on_level_up):
			pm.level_up.connect(_on_level_up)


# == Damage / Heal ========================================================

func _on_combat_damage(source, target, amount: int, damage_type: String, is_crit: bool = false) -> void:
	if amount <= 0:
		return

	# The spoken half: A11yService folds the beats into one line per window, so
	# a fight is heard as totals ("You dealt 19 and took 12 damage"), not as
	# every swing interrupting the reader. Only the local player's own damage.
	var local = _local()
	if local != null and (source == local or target == local):
		var a11y := _a11y()
		if a11y != null and a11y.has_method("combat_delta"):
			a11y.combat_delta(amount if source == local else 0, amount if target == local else 0, is_crit)

	if _damage_numbers and target is Node3D:
		_damage_numbers.show_damage(target, amount, is_crit, damage_type)
	# The heard half: a blow that lands on or from the local player is audible
	# at the body that took it (a hit three zones away must not follow the
	# camera). `amount <= 0` returned above, so an absorbed/zero blow is silent.
	if local != null and (source == local or target == local) and target is Node3D:
		_maybe_play_hit(target.global_position, is_crit)
	# Typed log methods so the Damage/Healing/Loot filters actually route
	# entries; crits get the [CRITICAL] line. The ROW is the hero's own: a blow
	# between two other bodies floats over them and stops there.
	if _combat_log == null:
		return
	if not _involves_local(source, target):
		return
	var source_name: String = "Something"
	if source != null and "display_name" in source:
		source_name = str(source.display_name)
	var target_name: String = "Unknown"
	if target != null and "display_name" in target:
		target_name = str(target.display_name)
	if is_crit:
		_combat_log.log_critical(target_name, amount)
		_notify_crit_toast(source, target_name, amount)
	else:
		_combat_log.log_damage(target_name, amount, damage_type, source_name)


## The loop's other voices. One door, so a cue's category and its fallback
## live in one place: a body that is in the world makes a POSITIONAL sound at
## the body (a kill behind the player should come from behind), and a cue with
## no body is a plain one-shot.
func _play_cue(cue: String, at = null, volume_db: float = -2.0) -> void:
	var audio := get_node_or_null("/root/AudioService")
	if audio == null or not audio.has_method("play"):
		return
	if at != null and is_instance_valid(at) and at is Node3D and audio.has_method("play_at"):
		audio.play_at(cue, (at as Node3D).global_position, volume_db)
		return
	audio.play(cue, volume_db)


## A refused press is a UI answer, not a world noise: it plays on the UI bus,
## so the player's `ui_sounds` toggle silences it with every other click.
func _play_ui_cue(cue: String, volume_db: float = -6.0) -> void:
	var audio := get_node_or_null("/root/AudioService")
	if audio == null or not audio.has_method("play_ui"):
		return
	audio.play_ui(cue, volume_db)


## The impact voice. One call per landing blow, throttled to
## HIT_SOUND_WINDOW_MSEC, crit-voiced, and silent past HIT_AUDIBLE_M from the
## player. A service that is absent (a probe, a bare boot) degrades to silence.
func _maybe_play_hit(position: Vector3, is_crit: bool) -> void:
	var local = _local()
	if local is Node3D and (local as Node3D).global_position.distance_to(position) > HIT_AUDIBLE_M:
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_hit_sound_msec < HIT_SOUND_WINDOW_MSEC:
		if not (is_crit and not _last_hit_sound_was_crit):
			return
	_last_hit_sound_msec = now
	_last_hit_sound_was_crit = is_crit
	var audio := get_node_or_null("/root/AudioService")
	if audio == null or not audio.has_method("play_at"):
		return
	audio.play_at("hit_crit" if is_crit else "hit_land", position, -2.0)


## A barrier took part of a blow. `DamageNumbers.show_absorb()` existed with
## NO caller, so a soaked blow drew nothing -- and a FULLY absorbed hit is
## exactly the case where `damage_dealt` never fires (`amount <= 0` returns
## above). The float carries the amount the pools really ate (the event is
## emitted with the measured soak), so a 150-point barrier that had 5 left
## says `Absorb 5`, never `Absorb 150`.
func _on_combat_absorbed(_source, target, amount: int, _damage_type: String) -> void:
	if amount <= 0:
		return
	if _damage_numbers and target is Node3D:
		_damage_numbers.show_absorb(target, amount)


## Heal floats + combat-log line. Local-player filter for the log keeps
## other players' heals from scrolling the hero's log.
func _on_combat_heal(source, target, amount: int) -> void:
	if amount <= 0:
		return
	if _damage_numbers and target is Node3D:
		_damage_numbers.show_heal(target, amount)
	var local = _local()
	if local == null or target != local:
		return
	if _combat_log == null:
		return
	var source_name: String = "Healing"
	if source != null and "display_name" in source:
		source_name = str(source.display_name)
	_combat_log.log_heal("you", amount, source_name)
	_announce("Healed %d." % amount)


## Hit-table bridge: one handler for every resolved swing.
##   Landed hit  -> damage float + log line arrive via damage_dealt (the
##                  target's take_damage path); blocks also get their
##                  "Blocked X" annotation here.
##   Whiff       -> defender-side "Miss/Dodge/Parry" float, log line, and one
##                  sentence + one toast when the LOCAL player is a party to
##                  the swing. The words name the SIDE (`_whiff_words`): a
##                  whiff AGAINST the hero is the attacker's aim failing, not
##                  the hero's own swing going wide.
func _on_hit_resolved(attacker, defender, outcome: Dictionary, _skill, amount: int) -> void:
	var outcome_id: int = int(outcome.get("hit_result", CombatMath.HitResult.HIT))
	if outcome_id == CombatMath.HitResult.HIT and not bool(outcome.get("is_crit", false)):
		return  # plain landed hit: damage_dealt already drew the number

	var label: String = CombatMath.hit_label(outcome)
	var local = _local()

	# Whiff floats over the DEFENDER ("you dodged" reads best over the
	# dodger's head); blocks land as "Blocked <chip>" on the defender.
	if _damage_numbers and defender != null and defender is Node3D:
		if CombatMath.is_whiff(outcome_id):
			_damage_numbers.show_miss(defender, label)
		elif outcome_id == CombatMath.HitResult.BLOCK:
			# The float carries the number the block really MOVED: the damage the
			# blow lost to the shield, or the chip that got through when a record
			# has none. It reads the same field the words do, so the float and the
			# sentence cannot disagree. `show_miss` keeps the palette keyed by the
			# bare label, so "Block 7" stays block-blue instead of falling through
			# to the grey fallback.
			var soak: int = _block_stopped(outcome)
			var float_amount: int = soak if soak > 0 else amount
			_damage_numbers.show_miss(defender, label, float_amount)

	if _combat_log != null and _combat_log.has_method("log_miss") and _involves_local(attacker, defender):
		var attacker_name: String = "Something"
		if attacker != null and "display_name" in attacker:
			attacker_name = str(attacker.display_name)
		var defender_name: String = "Unknown"
		if defender != null and "display_name" in defender:
			defender_name = str(defender.display_name)
		if CombatMath.is_whiff(outcome_id):
			_combat_log.log_miss("%s's attack (%s vs %s)" % [attacker_name, label, defender_name])
		elif outcome_id == CombatMath.HitResult.BLOCK:
			_combat_log.add_message(
				"%s blocks %s's attack (%d chip through)" % [defender_name, attacker_name, amount],
				0)

	# A block is an OUTCOME WITH A NUMBER: the shield stopped some damage and
	# the rest chipped through. The line is keyed like the whiff line, so a
	# burst of blocks coalesces into one sentence instead of dropping.
	if local != null and outcome_id == CombatMath.HitResult.BLOCK:
		if defender == local:
			_announce(_block_words(outcome, amount, true), UIStyles.LIVE_POLITE, "block")
		elif attacker == local:
			_announce(_block_words(outcome, amount, false), UIStyles.LIVE_POLITE, "block")

	# The spoken half rides the same split as the toast below: the local
	# player hears the whiff they suffered or dealt, not every swing.
	# Measured before this fix (round 88 receipt): a MISS against the hero spoke
	# "You miss." -- the hero never swung, so the feed named the wrong body's
	# swing and round 87's Miss line could not be attributed to anyone. The line
	# is KEYED because A11yService drops an unkeyed repeat inside 1.5 s: the
	# measured second identical dodge was never spoken, and a real dodge is not
	# noise. Keyed lines coalesce, they never drop.
	if local != null and CombatMath.is_whiff(outcome_id):
		if defender == local:
			_announce(_whiff_words(outcome_id, true), UIStyles.LIVE_POLITE, "whiff")
		elif attacker == local:
			_announce(_whiff_words(outcome_id, false), UIStyles.LIVE_POLITE, "whiff")

	# The toast is the same sentence the voice speaks, so the two surfaces
	# cannot disagree about whose swing it was. It rides the legacy
	# notify_combat pipeline; "WHIFF" is not one of the types that pipeline
	# rewrites, so the words arrive verbatim.
	if local == null:
		return
	var notif = get_node_or_null("/root/NotificationService")
	if notif == null or not notif.has_method("notify_combat"):
		return
	if CombatMath.is_whiff(outcome_id):
		if defender == local:
			notif.notify_combat(str(local.entity_id), "WHIFF", _whiff_words(outcome_id, true), true)
		elif attacker == local:
			notif.notify_combat(str(local.entity_id), "WHIFF", _whiff_words(outcome_id, false), false)
	elif outcome_id == CombatMath.HitResult.BLOCK:
		if defender == local:
			notif.notify_combat(str(local.entity_id), BLOCK_TOAST_TYPE, _block_words(outcome, amount, true), true)
		elif attacker == local:
			notif.notify_combat(str(local.entity_id), BLOCK_TOAST_TYPE, _block_words(outcome, amount, false), false)


## The words for one BLOCK, per SIDE, carrying the number the block really
## moved. `outcome["blocked_applied"]` is that number: the damage the blow lost
## to the shield (`CombatMath.calculate_damage` stamps it). `blocked_damage` is
## the shield's RATED soak, which a big shield can exceed the whole blow with --
## reading it claimed "You block 30 damage (1 got through)" out of an 8-damage
## hit. The rating is the fallback for a record that predates the field. A
## record with neither still names the side and the chip: a bare "Blocked!"
## told a player nothing about whether their shield did anything.
static func _block_stopped(outcome: Dictionary) -> int:
	return int(outcome.get("blocked_applied", outcome.get("blocked_damage", 0)))


static func _block_words(outcome: Dictionary, amount: int, is_defender: bool) -> String:
	var stopped: int = _block_stopped(outcome)
	var through: int = maxi(0, amount)
	if stopped <= 0:
		if is_defender:
			return "You block the attack (%d damage got through)." % through
		return "Your attack was blocked (%d damage got through)." % through
	if is_defender:
		return "You block %d damage (%d got through)." % [stopped, through]
	return "Your attack was blocked: %d damage stopped (%d got through)." % [stopped, through]


## The words for one whiff, per SIDE. `is_defender` is the local player's side
## of the swing, and every arm names an act that body really did:
##   MISS   -> the attacker's aim failed; the defender did nothing at all, so
##             only the ATTACK is the subject ("The attack missed you.").
##   EVADE  -> the defender dodged; the attacker's swing was dodged.
##   PARRY  -> the defender parried; the attacker's swing was parried.
##   IMMUNE -> nothing landed and nobody dodged; the blow had no effect.
static func _whiff_words(outcome_id: int, is_defender: bool) -> String:
	match outcome_id:
		CombatMath.HitResult.EVADE:
			return "You dodge." if is_defender else "Your attack was dodged."
		CombatMath.HitResult.PARRY:
			return "You parry." if is_defender else "Your attack was parried."
		CombatMath.HitResult.IMMUNE:
			return "The attack had no effect on you." if is_defender else "Your attack had no effect."
		_:
			return "The attack missed you." if is_defender else "Your attack missed."


## Crit toast through the typed-Kind pipeline (3s window dedupe so a
## crit-streak doesn't spam): the one combat event loud enough to leave
## the combat log and reach the toast layer. Local-player hits only.
func _notify_crit_toast(attacker, target_name: String, amount: int) -> void:
	var local = _local()
	if local == null or attacker == null or attacker != local:
		return
	var notif := get_node_or_null("/root/NotificationService")
	if notif == null or not notif.has_method("notify"):
		return
	var NotifKindConst = load("res://core/notifications/notification_kind.gd").NotifKind
	notif.notify(
		NotifKindConst.CUSTOM,
		"CRITICAL! You hit %s for %d!" % [target_name, amount],
		"CombatSystem",
		"crit:%s:%d" % [target_name, int(Time.get_ticks_msec() / 3000.0)],
		{"target": target_name, "amount": amount})


## A refused cast is the HERO'S row: the bar dims the slot, and this writes the
## reason once, so the press is not silent. Another body's refusal (an enemy
## that cannot pay a cost) stays its own business -- the same split the damage
## and kill rows follow. The words come from `Skill.cast_refusal`, the law both
## cast doors answer with, so this row cannot invent a reason.
func _on_skill_refused(caster, skill: Variant, _code: String, message: String) -> void:
	var local = _local()
	if local != null and caster != local:
		return
	var words: String = str(message)
	if words == "":
		return
	var skill_name := "Your skill"
	if skill != null and skill is Object and ("skill_name" in skill):
		var named: Variant = skill.get("skill_name")
		if named != null and str(named) != "":
			skill_name = str(named)
	if _combat_log != null:
		var row := "%s: %s" % [skill_name, words]
		if _combat_log.has_method("log_system"):
			_combat_log.log_system(row)
		elif _combat_log.has_method("add_message"):
			_combat_log.add_message(row)
	# Heard too: the low refusal buzz, so a press that did nothing sounds
	# refused even before the row is read.
	_play_ui_cue("ui_refuse", -8.0)
	# Spoken too: a screen reader hears the same sentence. The key is the code,
	# so a burst of presses inside one window is heard once.
	_announce(words, UIStyles.LIVE_POLITE, "cast_refused:%s" % str(_code))


# == Kill rewards ========================================================

func _on_kill_rewarded(entity, killer, rewards: Dictionary) -> void:
	var xp: int = int(rewards.get("xp", 0))
	var gold: int = int(rewards.get("gold", 0))
	var local = _local()
	if local != null and killer != null and killer == local:
		var killed: String = "the enemy"
		if entity != null and "display_name" in entity:
			killed = str(entity.display_name)
		_announce("You killed %s." % killed)
		# The body falls where it stood, so the death is heard there.
		_play_cue("kill_land", entity)

	if _combat_log != null and _combat_log.has_method("add_message") and _kill_credited_to_local(killer, rewards):
		var killer_name: String = "Something"
		if killer != null and "display_name" in killer:
			killer_name = killer.display_name
		var enemy_name: String = "enemy"
		if entity != null and "display_name" in entity:
			enemy_name = entity.display_name
		var parts: Array[String] = []
		if xp > 0:
			parts.append("+%d XP" % xp)
		if gold > 0:
			parts.append("+%d gold" % gold)
		if rewards.get("party_shared", false):
			parts.append("(party)")
		if not parts.is_empty():
			_combat_log.add_message(
				"%s killed %s: %s" % [killer_name, enemy_name, ", ".join(parts)])

	# Float over the player only when they earned the reward.
	if _damage_numbers and killer != null and killer is Node3D and gold + xp > 0:
		if local != null and local == killer:
			var parts2: Array[String] = []
			if xp > 0:
				parts2.append("+%d XP" % xp)
			if gold > 0:
				parts2.append("+%d gold" % gold)
			if not parts2.is_empty():
				_damage_numbers.show_text(killer, ", ".join(parts2), UIStyles.COLORS.text_gold)


# == Ground loot =========================================================

func _on_ground_loot_picked_up(player, loot_id: String, items: Array) -> void:
	_clear_loot_marker(loot_id)
	var local = _local()
	if local == null or player != local:
		return
	_play_cue("loot_pickup", player, -4.0)
	if _combat_log == null or not _combat_log.has_method("log_loot"):
		return
	for item in items:
		var item_name: String = "an item"
		if item != null and "display_name" in item:
			item_name = str(item.display_name)
		var qty: int = 1
		if item != null and "current_stack" in item:
			qty = int(item.current_stack)
		_combat_log.log_loot(item_name, qty)
		if qty > 1:
			_announce("Picked up %d %s." % [qty, item_name])
		else:
			_announce("Picked up %s." % item_name)


## Minimap loot glints: a gold 4-point star per live drop, removed on
## pickup/despawn. Markers live on the HudLayer Minimap node.
func _on_ground_loot_spawned(loot_id: String, position: Vector3, _items: Array) -> void:
	if _minimap != null and _minimap.has_method("add_marker"):
		_minimap.add_marker("loot_%s" % loot_id, position, _minimap.MARKER_LOOT, "")


func _on_ground_loot_despawned(loot_id: String, _reason: String) -> void:
	_clear_loot_marker(loot_id)


func _clear_loot_marker(loot_id: String) -> void:
	if _minimap != null and _minimap.has_method("remove_marker"):
		_minimap.remove_marker("loot_%s" % loot_id)


# == Quests ==============================================================

func _on_quest_updated(player_id: String, quest_id: String, objective_id: String, progress: int) -> void:
	var local = _local()
	if local == null or not ("entity_id" in local) or str(local.entity_id) != player_id:
		return
	if _combat_log and _combat_log.has_method("add_message"):
		_combat_log.add_message("Quest %s: %s progress %d" % [quest_id, objective_id, progress])
	# Speak the tick. The key coalesces: a burst of kills inside one window is
	# heard once, at its latest count, instead of once per corpse.
	var line := _objective_speech(quest_id, objective_id, progress)
	if line != "":
		_announce("%s. %s." % [_quest_label(quest_id), line], UIStyles.LIVE_POLITE,
			"quest:%s:%s" % [quest_id, objective_id])


## The spoken line for one objective tick. It reads QuestService.objective_text
## (the journal's own renderer) so the two surfaces cannot disagree about what
## the objective is called, and so a raw id (`zone_deep_root_camp`) can never
## reach a reader.
func _objective_speech(quest_id: String, objective_id: String, current: int) -> String:
	var qs := get_node_or_null("/root/QuestService")
	var ds := get_node_or_null("/root/DataService")
	if qs == null or ds == null or not qs.has_method("objective_text"):
		return ""
	if not ds.has_method("get_quest"):
		return ""
	var quest = ds.get_quest(quest_id)
	if quest == null or not ("objectives" in quest):
		return ""
	for o in quest.objectives:
		if not (o is Dictionary) or str(o.get("id", "")) != objective_id:
			continue
		return qs.objective_text(int(o.get("type", 0)), str(o.get("target", "")),
			current, int(o.get("count", 1)), true)
	return ""


func _on_quest_completed(player_id: String, quest_id: String) -> void:
	var local = _local()
	if local == null or not ("entity_id" in local) or str(local.entity_id) != player_id:
		return
	if _combat_log and _combat_log.has_method("add_message"):
		_combat_log.add_message("QUEST COMPLETE: %s -- return to the quest giver" % quest_id)
	_play_cue("quest_complete", null, -4.0)
	_announce("Quest complete: %s." % _quest_label(quest_id), UIStyles.LIVE_ASSERTIVE)


## A level is the loudest thing that happens to a new player, so it gets its
## own four-note rise. The signal is PlayerManager's, not the HUD's: a level
## gained from a kill and a level gained from a turn-in sound the same.
func _on_level_up(_new_level: int) -> void:
	_play_cue("level_up", null, -3.0)


## Quest display name from the data catalog, falling back to the id so a
## missing record still says something true rather than nothing.
func _quest_label(quest_id: String) -> String:
	var ds := get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_quest"):
		var q = ds.get_quest(quest_id)
		if q != null and "display_name" in q and String(q.display_name) != "":
			return str(q.display_name)
	return quest_id
