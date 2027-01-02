## QuestService - Player quest management
## Handles quest acceptance, progress tracking, and completion
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

const QuestData = preload("res://core/schemas/quest_data.gd")
# Phase 3.2: the per-shard content-pack gate (labs/prd-shard-mesh.md sec.3.2).
# A pack disabled on the LOCAL shard hides its quests from every roster/gate.
const ContentPacks = preload("res://core/mesh/content_packs.gd")
# UIStyles is not an autoload (class_name only). QuestService
# references UIStyles.COLORS.X in BBColor formatting, which requires
# the class_name registered at parse time. Preload it here.
const UIStyles = preload("res://ui/components/ui_styles.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const _kv_prefix := "quest:player:"

## The named store this service's rows live in (T0G0F9-SYN-GKV0M).
## A quest log is the row a player opens first: accepted quests,
## objective counters and turn-ins.
## The unnamed "default" store is plain memory on a memory backend, so a row
## written there died with the client process -- the bag/vault defect one round
## over.
const STORE_NAME: String = "player_quests"

static func _esc(text: String) -> String:
	# Neutralize only '[': a bare ']' cannot open a BBCode tag. Replacing
	# ']' too corrupted the '[lb]' tokens the first replace had just
	# inserted ('[lb]' -> '[lb[rb]'), which RichTextLabel renders as
	# literal text. (AGENTS.md "Security: BBCode XSS".)
	return text.replace("[", "[lb]")

## Singleton
static var instance: QuestService

## Player quests: player_id -> {quest_id -> quest_state}
var _player_quests: Dictionary = {}

## Available quests per player: player_id -> [quest_ids]
var _available_quests: Dictionary = {}

## The one clock the resets are scheduled on (RespawnClock), and the handles
## this service owns keyed "<player>|<quest>". A reschedule cancels its own
## handle first: the clock keeps one pending list, so a quest must not hold
## two returns.
const RESET_FAMILY_DAILY := "quest_daily"
const RESET_FAMILY_WEEKLY := "quest_weekly"
var _reset_handles: Dictionary = {}
## Cadences that could not be armed yet because RespawnClock had not mounted.
## Keyed like _reset_handles; drained by _rearm_resets.
var _queued_resets: Dictionary = {}
## The last cadence refusal this service gave, in words a caller can print.
var last_reset_refusal: String = ""
## The last accept/turn-in refusal this service gave, in words a caller can
## print. A door that answered only `false` left the player with nothing to
## read: the dialogue action logged "choice FAILED" and no reason (round 74).
var last_refusal: String = ""

## Signals
signal quest_accepted(player_id: String, quest_id: String)
signal quest_updated(player_id: String, quest_id: String, objective_id: String, progress: int)
signal quest_completed(player_id: String, quest_id: String)
signal quest_rewarded(player_id: String, quest_id: String, rewards: Dictionary)
signal quest_failed(player_id: String, quest_id: String, reason: String)
## A repeatable quest's cadence elapsed and it may be earned again. The daily
## reset used to be silent (entries simply vanished); a journal that says
## "completed" for a day needs a line that says when it is due.
signal quest_reset(player_id: String, quest_id: String)

## Emitted when a turn-in reveals the authored sequel (`next_quest_id`).
## `previous_quest_id` / `required_quests` are the backward half of the
## chain law (they gate ACCEPTANCE); this is the forward half -- what the
## spine opens next. Derived from the rewarded state, never stored twice.
signal quest_unlocked(player_id: String, quest_id: String)

## Frame-level notification dispatch (typed-Kind pipeline).
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

# Limits
const MAX_ACTIVE_QUESTS: int = 20
const MAX_QUEST_NAME_LENGTH: int = 64

## GLIDE objectives author this literal target (the quest text names the
## goal: "glide 300 meters"); the credit path is ThermalService's
## milestone signal, one step of GLIDE_QUEST_STEP meters per credit.
const GLIDE_QUEST_TARGET: String = "glide_distance"

## THE BRIDGED OBJECTIVE TYPES -- the ONE list of types a live event can
## advance. `is_objective_type_bridged()` is its only read, `accept_refusal()`
## refuses a quest whose objective is NOT in it (BY NAME), and
## `test_quest_bridge_coverage` asserts this list agrees with the wiring in this
## file, so a bridge that is added without a row (or a row without a bridge) is
## red rather than silent.
##
## Round 103 wired three more, each onto an event the game ALREADY emits:
##   REACH_LEVEL  <- PlayerManager.level_up (the local body's own level change)
##   USE_ITEM     <- InventoryService.item_used (the consume door's own signal)
##   ACHIEVE_STEP <- AchievementService.achievement_unlocked (a completed step)
## Round 108 wired the last three onto REAL doors ErrandService owns (nothing
## emits an escort finish, a defended-objective tick or an item handed to an
## NPC by itself, so the door was built first, never a guessed counter):
##   DELIVER      <- ErrandService.delivery_made (the NPC hand-over door)
##   ESCORT       <- ErrandService.escort_completed (post -> destination walk)
##   DEFEND       <- ErrandService.defend_ticked (each second held at the stone)
const BRIDGED_OBJECTIVE_TYPES := [
	QuestData.ObjectiveType.KILL,
	QuestData.ObjectiveType.COLLECT,
	QuestData.ObjectiveType.EXPLORE,
	QuestData.ObjectiveType.TALK,
	QuestData.ObjectiveType.CRAFT,
	QuestData.ObjectiveType.RECORD_INSIGHT,
	QuestData.ObjectiveType.SWIM,
	QuestData.ObjectiveType.GLIDE,
	QuestData.ObjectiveType.REACH_LEVEL,
	QuestData.ObjectiveType.USE_ITEM,
	QuestData.ObjectiveType.ACHIEVE_STEP,
	QuestData.ObjectiveType.ESCORT,
	QuestData.ObjectiveType.DEFEND,
	QuestData.ObjectiveType.DELIVER,
]


## Is this objective type one a live event can advance?
static func is_objective_type_bridged(objective_type: int) -> bool:
	return BRIDGED_OBJECTIVE_TYPES.has(objective_type)


## The type's own name, read off the enum (never a second hand-typed list --
## a GDScript enum is a Dictionary, so the name cannot drift from the value).
static func objective_type_name(objective_type: int) -> String:
	var key: Variant = QuestData.ObjectiveType.find_key(int(objective_type))
	if key == null:
		return "type %d" % int(objective_type)
	return str(key)


## Why a quest with an objective of this type cannot be tracked, in words;
## empty when it can. The one read of the bridged list by the accept door.
static func objective_type_refusal(objective_type: int) -> String:
	if is_objective_type_bridged(objective_type):
		return ""
	return "This quest has an objective this build cannot count (%s)." % objective_type_name(objective_type)


func _ready() -> void:
	instance = self
	GameLog.info("QuestService: Ready")
	_load_player_quests()
	_connect_combat_event_bridges()
	_connect_lore_event_bridges()
	# Insight bridge + daily reset need SignService (a LATER autoload,
	# the _ready null-instance trap) -- defer both past the boot. The
	# swim bridge reads OceanService (also later in the autoload list):
	# same deferral, one pattern.
	call_deferred("_connect_insight_bridge")
	call_deferred("_connect_swim_bridge")
	call_deferred("_connect_glide_bridge")
	call_deferred("_connect_craft_bridge")
	call_deferred("_connect_milestone_bridges")
	call_deferred("_connect_errand_bridges")
	# The reset is NOT a poll of a day index any more. Each repeatable quest
	# carries its own cadence (QuestData.reset_hours) and schedules it on
	# RespawnClock -- one time line with every other return, drivable by a
	# test, and re-armed here after a reload from the state's own stamp.
	call_deferred("_rearm_resets")
	call_deferred("_await_clock_then_drain")


## The sky-solve bridge (prd-psy.md section 10): RECORD_INSIGHT
## objectives credit SignService.insight_recorded. Target is the
## literal "sky_insight" -- quest .tres objectives author the same
## string, one credit path, no candidate fallbacks.
func _connect_insight_bridge() -> void:
	if SignService != null and SignService.has_signal("insight_recorded") \
			and not SignService.insight_recorded.is_connected(_on_insight_recorded):
		SignService.insight_recorded.connect(_on_insight_recorded)


## The swim credit bridge (the cistern's law, prd-ocean-depths):
## OceanService emits water_entered exactly once per dry -> wet entry
## with the ocean volume's data id; quest objectives target the
## ocean_ id verbatim. OceanService is a LATER autoload, so the
## connect is deferred like the insight bridge; has_signal makes the
## bridge optional (old pack contexts without the signal skip it).
func _connect_swim_bridge() -> void:
	var ocean = get_node_or_null("/root/OceanService")
	if ocean != null and ocean.has_signal("water_entered") \
			and not ocean.water_entered.is_connected(_on_water_entered_for_quest):
		ocean.water_entered.connect(_on_water_entered_for_quest)


func _on_water_entered_for_quest(body_id: String, volume_id: String) -> void:
	if str(body_id).is_empty() or str(volume_id).is_empty():
		return
	update_quest_progress(str(body_id), QuestData.ObjectiveType.SWIM, str(volume_id), 1)


## The glide credit bridge (the sky roads, prd-thermal): ThermalService
## emits glide_distance_reached each time a body's cumulative glide
## distance crosses a GLIDE_QUEST_STEP (300 m) boundary. GLIDE
## objectives author a plain target (the quest text names the goal);
## the signal's meter value is the credited amount, so one objective
## completes at the milestone. ThermalService is a LATER autoload, so
## the connect is deferred like the insight/swim bridges; has_signal
## keeps it optional for old pack contexts.
func _connect_glide_bridge() -> void:
	var thermal = get_node_or_null("/root/ThermalService")
	if thermal != null and thermal.has_signal("glide_distance_reached") \
				and not thermal.glide_distance_reached.is_connected(_on_glide_distance_reached):
		thermal.glide_distance_reached.connect(_on_glide_distance_reached)


func _on_glide_distance_reached(player_id: String, meters: float) -> void:
	if str(player_id).is_empty():
		return
	update_quest_progress(player_id, QuestData.ObjectiveType.GLIDE, GLIDE_QUEST_TARGET, 1)


func _on_insight_recorded(player_id: String, _sign_id: String, _window_index: int) -> void:
	update_quest_progress(player_id, QuestData.ObjectiveType.RECORD_INSIGHT, "sky_insight", 1)


## The craft credit bridge (the forge, prd-crafting): CRAFT objectives
## credit CraftingService.craft_completed. Target is the recipe id
## verbatim ("recipe_"-prefixed) -- one id style, one credit path. One
## successful craft is ONE credit (the craft is the action; quest authors
## set count to the number of crafts), matching the SWIM/GLIDE per-event
## convention. CraftingService is a LATER autoload, so the connect is
## deferred like the insight/swim/glide bridges; has_signal keeps it
## optional for old pack contexts.
func _connect_craft_bridge() -> void:
	var crafting = get_node_or_null("/root/CraftingService")
	if crafting != null and crafting.has_signal("craft_completed") \
			and not crafting.craft_completed.is_connected(_on_craft_completed_for_quest):
		crafting.craft_completed.connect(_on_craft_completed_for_quest)


func _on_craft_completed_for_quest(player_id: String, recipe_id: String, _item_id: String, _quantity: int) -> void:
	if str(player_id).is_empty() or str(recipe_id).is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.CRAFT, str(recipe_id), 1)


## ============================================================================
## EVENT BRIDGES (milestones -> objectives): REACH_LEVEL, USE_ITEM, ACHIEVE_STEP
## ============================================================================
##
## Three bridges, one per event the game ALREADY emits. Each connect is deferred
## (PlayerManager/InventoryService/AchievementService is a later autoload than
## this one), and each is optional through `has_signal`, the same shape as the
## insight/swim/glide/craft bridges above.
##
## DATA CONTRACTS (one id style per type, no candidate fallbacks):
##   REACH_LEVEL  the objective's target is the level in decimal ("5"). A level
##                that JUMPS past several targets credits each one it passed.
##   USE_ITEM     the target is the item's display_name, the same contract
##                COLLECT uses ("Moonpetal Flower").
##   ACHIEVE_STEP the target is the achievement id ("achievement_first_blood").
func _connect_milestone_bridges() -> void:
	var pm = get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_signal("level_up") \
			and not pm.level_up.is_connected(_on_level_up_for_quest):
		pm.level_up.connect(_on_level_up_for_quest)
	var inv = get_node_or_null("/root/InventoryService")
	if inv != null and inv.has_signal("item_used") \
			and not inv.item_used.is_connected(_on_item_used_for_quest):
		inv.item_used.connect(_on_item_used_for_quest)
	var ach = get_node_or_null("/root/AchievementService")
	if ach != null and ach.has_signal("achievement_unlocked") \
			and not ach.achievement_unlocked.is_connected(_on_achievement_unlocked_for_quest):
		ach.achievement_unlocked.connect(_on_achievement_unlocked_for_quest)


## REACH_LEVEL: PlayerManager.level_up fires the LOCAL body's new level, so the
## event carries no player id. The scan is the attribution -- the same
## best-effort shape the TALK bridge uses, made exact by update_quest_progress's
## own target check and by its skip of an already-completed objective (a second
## level, or a second identical event, credits nothing twice).
func _on_level_up_for_quest(new_level: int) -> void:
	for entry in _reach_level_entries(int(new_level)):
		update_quest_progress(str(entry["player_id"]),
			QuestData.ObjectiveType.REACH_LEVEL, str(entry["target"]), 1)


## (player_id, target) pairs whose REACH_LEVEL objective this level has reached
## and which are still incomplete.
func _reach_level_entries(new_level: int) -> Array:
	var out: Array = []
	for player_id in _player_quests.keys():
		var quests: Dictionary = _player_quests.get(player_id, {})
		if quests.is_empty():
			continue
		for quest_id in quests:
			var quest_state: Dictionary = quests[quest_id]
			if int(quest_state.get("state", QuestData.QuestState.LOCKED)) != QuestData.QuestState.IN_PROGRESS:
				continue
			for obj in quest_state.get("objectives", []):
				if int(obj.get("type", -1)) != QuestData.ObjectiveType.REACH_LEVEL:
					continue
				if bool(obj.get("completed", false)):
					continue
				var target := str(obj.get("target", ""))
				if target.is_empty() or not target.is_valid_int():
					continue
				if int(target) > new_level:
					continue
				out.append({"player_id": str(player_id), "target": target})
	return out


## USE_ITEM: one use is one credit (the door's own signal fires once per use,
## after the charge left the bag and the effects landed).
func _on_item_used_for_quest(player_id: String, item, _applied: Array) -> void:
	if str(player_id).is_empty() or item == null:
		return
	var d_val = item.get("display_name")
	var target := "" if d_val == null else str(d_val)
	if target.is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.USE_ITEM, target, 1)


## ACHIEVE_STEP: a completed step of achievement progress is ONE credit, keyed
## by the achievement id. `achievement_progressed` (25/50/75 %) is NOT the
## credit path -- a counter that ticks on a toast bucket is a counter a player
## can pass without doing anything.
func _on_achievement_unlocked_for_quest(player_id: String, achievement_id: String) -> void:
	if str(player_id).is_empty() or str(achievement_id).is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.ACHIEVE_STEP, str(achievement_id), 1)


## ============================================================================
## EVENT BRIDGES (world errands -> objectives): ESCORT, DEFEND, DELIVER
## ============================================================================
##
## The last three objective types with no live event (round 108). Each one rides
## a REAL door ErrandService owns (core/services/errand_service.gd):
##   DELIVER  ErrandService.delivery_made(player_id, npc_id, item_id) -- the
##            hand-over at the NPC (`NPCEntity.on_interact` -> try_deliver).
##            The objective target is the RECEIVING NPC id verbatim (the same
##            id style TALK uses and the one quest_map_pins resolves); the
##            parcel is authored on the objective as "item_id".
##   ESCORT   ErrandService.escort_completed(player_id, errand_id) -- the walk
##            from an EscortPost to the catalog destination with the carrier
##            in tow. The objective target is the errand id verbatim.
##   DEFEND   ErrandService.defend_ticked(player_id, errand_id, seconds, required)
##            -- one credit per whole second held inside the waking stone's
##            radius. Target is the errand id verbatim; the quest author sets
##            count to the seconds to hold (the catalog's hold_seconds).
## ErrandService is a LATER autoload than QuestService, so the connect defers
## (the insight/swim/glide/craft/milestone pattern); has_signal keeps it
## optional for pack contexts without the service.
func _connect_errand_bridges() -> void:
	var errands = get_node_or_null("/root/ErrandService")
	if errands == null:
		return
	if errands.has_signal("delivery_made") \
			and not errands.delivery_made.is_connected(_on_delivery_made_for_quest):
		errands.delivery_made.connect(_on_delivery_made_for_quest)
	if errands.has_signal("escort_completed") \
			and not errands.escort_completed.is_connected(_on_escort_completed_for_quest):
		errands.escort_completed.connect(_on_escort_completed_for_quest)
	if errands.has_signal("defend_ticked") \
			and not errands.defend_ticked.is_connected(_on_defend_ticked_for_quest):
		errands.defend_ticked.connect(_on_defend_ticked_for_quest)


func _on_delivery_made_for_quest(player_id: String, npc_id: String, _item_id: String) -> void:
	if str(player_id).is_empty() or str(npc_id).is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.DELIVER, str(npc_id), 1)


func _on_escort_completed_for_quest(player_id: String, errand_id: String) -> void:
	if str(player_id).is_empty() or str(errand_id).is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.ESCORT, str(errand_id), 1)


func _on_defend_ticked_for_quest(player_id: String, errand_id: String, _seconds: int, _required: int) -> void:
	if str(player_id).is_empty() or str(errand_id).is_empty():
		return
	update_quest_progress(str(player_id), QuestData.ObjectiveType.DEFEND, str(errand_id), 1)


## ============================================================================
## CADENCE: when a repeatable quest may be earned again
## ============================================================================
##
## WHAT a cadence is lives in the quest record (`QuestData.reset_hours`); WHEN
## it elapses lives on RespawnClock, in the family the quest's TYPE names. The
## midnight-day-index poll this replaced was a second time line: a player could
## not say when a daily returns without reading SignService, and no test could
## advance it without overriding the calendar.
##
## Two moments are scheduled, and both are the record's own cadence:
##   - ACCEPTED   -> the expiry job: the quest EXPIRES if it is still in progress
##                   at the cadence (a stale half-done daily must not dangle);
##   - REWARDED   -> the re-offer job: the quest may be earned again.
## Each job only does its own transition, and both share one pending handle per
## quest, so a quest never holds two deadlines.
## Abandoning cancels both. A quest with no cadence is refused by name at
## accept time, because a silent 24 h default would be a made-up law.

## The family a quest's cadence is scheduled in, by its type; empty for a type
## that has no cadence (main, side, event, guild).
func reset_family_for(quest: QuestData) -> String:
	if quest == null:
		return ""
	match int(quest.quest_type):
		QuestData.QuestType.DAILY:
			return RESET_FAMILY_DAILY
		QuestData.QuestType.WEEKLY:
			return RESET_FAMILY_WEEKLY
	return ""


## The cadence in seconds, from the record. 0 when none is authored.
func reset_cadence_seconds(quest: QuestData) -> float:
	if quest == null:
		return 0.0
	return maxf(0.0, float(quest.reset_hours) * 3600.0)


## Why a quest cannot be scheduled, in words; empty when it can.
## The DATA half of the law: is a cadence authored for this quest's type? The
## clock's availability is NOT part of this -- a boot race must not refuse a
## daily a player is offered (the schedule is queued and armed when the clock
## mounts; see _schedule_reset).
func cadence_refusal(quest_id: String, quest: QuestData) -> String:
	if quest == null:
		return "quest '%s' does not resolve, so it has no cadence" % quest_id
	if reset_family_for(quest) == "":
		return ""
	if reset_cadence_seconds(quest) <= 0.0:
		return "quest '%s' is %s but authors no cadence (reset_hours 0); author one -- a default is not a law" % [
			quest_id, "DAILY" if int(quest.quest_type) == QuestData.QuestType.DAILY else "WEEKLY"]
	return ""


func reset_refusal(player_id: String, quest_id: String, quest: QuestData) -> String:
	var family := reset_family_for(quest)
	var data_half := cadence_refusal(quest_id, quest)
	if data_half != "":
		return data_half
	if family == "":
		return ""
	var clock = _respawn_clock()
	if clock == null:
		return "RespawnClock is not mounted, so '%s' has nowhere to schedule its cadence" % quest_id
	if not clock.has_family(family):
		return "respawn family '%s' is not authored in respawn_families.json" % family
	return ""


## The clock, resolved even when this service is momentarily OUTSIDE the tree.
## A boot pass can re-parent the service graph, and a quest accepted during that
## window must still find its one clock: the SceneTree is the authority, not the
## node's own ancestry.
func _respawn_clock():
	var tree := get_tree()
	if tree == null:
		var loop := Engine.get_main_loop()
		if loop is SceneTree:
			tree = loop as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("RespawnClock")


## The clock takes a Callable; bind the two ids the reset needs in one place so
## the schedule line reads as what it schedules.
## The clock takes a Callable; bind the two ids AND the phase in one place, so
## a job can only do the transition it was scheduled for (an expiry never
## erases a rewarded quest, and a re-offer never expires one).
func _on_due_bound(player_id: String, quest_id: String, phase: String) -> Callable:
	return _on_reset_due.bind(player_id, quest_id, phase)


const RESET_PHASE_EXPIRY := "expiry"
const RESET_PHASE_REOFFER := "reoffer"


func _reset_key(player_id: String, quest_id: String) -> String:
	return "%s|%s" % [player_id, quest_id]


func _cancel_reset(player_id: String, quest_id: String) -> void:
	var key := _reset_key(player_id, quest_id)
	if not _reset_handles.has(key):
		return
	var clock = _respawn_clock()
	if clock != null:
		clock.cancel(int(_reset_handles[key]))
	_reset_handles.erase(key)


## Schedule (or reschedule) a quest's cadence from its own state stamp, so a
## reload re-arms the SAME deadline rather than a fresh one.
func _schedule_reset(player_id: String, quest_id: String, quest: QuestData, state: Dictionary) -> void:
	var rewarded := int(state.get("state", -1)) == QuestData.QuestState.REWARDED
	var phase := RESET_PHASE_REOFFER if rewarded else RESET_PHASE_EXPIRY
	last_reset_refusal = ""
	_cancel_reset(player_id, quest_id)
	var refusal := reset_refusal(player_id, quest_id, quest)
	if refusal != "":
		if refusal.contains("not mounted"):
			## A boot race: QuestService may accept a quest before RespawnClock's
			## node is up (both are autoloads; their order is not a contract). The
			## cadence is not lost -- it is queued and armed when the clock mounts.
			_queued_resets[_reset_key(player_id, quest_id)] = [player_id, quest_id]
			GameLog.info("QuestService: cadence for %s queued until RespawnClock mounts" % quest_id)
			return
		last_reset_refusal = refusal
		return
	var clock = _respawn_clock()
	var cadence := reset_cadence_seconds(quest)
	var stamp := float(state.get("rewarded_at", 0.0) if rewarded else state.get("accepted_at", 0.0))
	var elapsed := 0.0
	if stamp > 0.0:
		elapsed = maxf(0.0, Time.get_unix_time_from_system() - stamp)
	## The clock's own line has no wall-clock epoch, so the deadline is the
	## REMAINING seconds: a reload must not add a full cadence to a quest that
	## was already half spent. A stamp in the future (a test clock) clamps to
	## the full cadence.
	var remaining := clampf(cadence - elapsed, 0.0, cadence)
	var handle: int = int(clock.schedule(reset_family_for(quest), remaining,
		_on_due_bound(player_id, quest_id, phase), _reset_key(player_id, quest_id)))
	if handle < 0:
		last_reset_refusal = str(clock.last_refusal)
		GameLog.warn("QuestService: could not schedule the cadence for %s: %s" % [quest_id, last_reset_refusal])
		return
	_reset_handles[_reset_key(player_id, quest_id)] = handle


## Wait (bounded) for RespawnClock to mount, then arm whatever was queued during
## the boot race. Bounded on purpose: a clock that never mounts is a named error
## with the count of cadences it stranded, not a coroutine that waits for ever.
const CLOCK_MOUNT_FRAMES := 120
func _await_clock_then_drain() -> void:
	for _i in CLOCK_MOUNT_FRAMES:
		if _respawn_clock() != null:
			_drain_queued_resets()
			return
		await get_tree().process_frame
	if not _queued_resets.is_empty():
		GameLog.error("QuestService: RespawnClock never mounted; %d cadence(s) cannot be armed"
			% _queued_resets.size())


## Arm every cadence that was accepted before RespawnClock mounted.
func _drain_queued_resets() -> void:
	if _queued_resets.is_empty() or _respawn_clock() == null:
		return
	var queued: Dictionary = _queued_resets.duplicate()
	_queued_resets.clear()
	for key in queued.keys():
		var row: Array = queued[key]
		var pid := str(row[0])
		var qid := str(row[1])
		var state: Dictionary = _player_quests.get(pid, {}).get(qid, {})
		var quest = state.get("data")
		if quest == null:
			continue
		_schedule_reset(pid, qid, quest, state)


## Re-arm every live cadence after a reload (or after the service wakes).
func _rearm_resets() -> void:
	for player_id in _player_quests.keys():
		var quests: Dictionary = _player_quests[player_id]
		for quest_id in quests.keys():
			var state: Dictionary = quests[quest_id]
			var quest = state.get("data")
			if quest == null:
				continue
			if reset_family_for(quest) == "":
				continue
			_schedule_reset(str(player_id), str(quest_id), quest, state)
	_drain_queued_resets()


## The cadence elapsed. A REWARDED quest is erased so availability offers it
## again; an IN_PROGRESS quest expires by name (quest_failed had listeners and
## no emitters until this law).
func _on_reset_due(player_id: String, quest_id: String, phase: String) -> void:
	_reset_handles.erase(_reset_key(player_id, quest_id))
	var quests: Dictionary = _player_quests.get(player_id, {})
	if not quests.has(quest_id):
		return
	var state: Dictionary = quests[quest_id]
	var qstate := int(state.get("state", -1))
	# A job does only the transition it was scheduled for. Without this an
	# accept-time expiry would erase a quest the player already turned in, and
	# a re-offer would erase one they were still working on -- the two jobs
	# share one key, so neither may assume which state it finds.
	if phase == RESET_PHASE_EXPIRY and qstate != QuestData.QuestState.IN_PROGRESS:
		return
	if phase == RESET_PHASE_REOFFER and qstate != QuestData.QuestState.REWARDED:
		return
	if qstate == QuestData.QuestState.IN_PROGRESS:
		quests.erase(quest_id)
		_persist_player_quests(player_id)
		quest_failed.emit(player_id, quest_id, "Expired after its authored cadence")
		GameLog.info("QuestService: %s's in-progress %s expired at its cadence" % [player_id, quest_id])
		return
	if qstate != QuestData.QuestState.REWARDED:
		return
	quests.erase(quest_id)
	_persist_player_quests(player_id)
	quest_reset.emit(player_id, quest_id)
	quest_updated.emit(player_id, quest_id, "", 0)
	GameLog.info("QuestService: %s's %s may be earned again (cadence elapsed)" % [player_id, quest_id])


## ============================================================================
## EVENT BRIDGES (combat -> objectives)
## ============================================================================

## Wire combat events into objective tracking. update_quest_progress had
## zero callers -- objectives could never advance. The kill bridge feeds
## off EventHub.kill_rewarded (the same signal the HUD reward floats use),
## so credit semantics match the XP/gold payout exactly: direct killer
## first, threat-table owner as fallback (tank credit, heal threat).
## Party members ALSO progress shared "kill X" objectives when their
## party XP split shows they were present for the kill.
func _connect_combat_event_bridges() -> void:
	if EventHub != null and EventHub.has_signal("kill_rewarded") \
			and not EventHub.kill_rewarded.is_connected(_on_kill_rewarded_for_quest):
		EventHub.kill_rewarded.connect(_on_kill_rewarded_for_quest)

func _on_kill_rewarded_for_quest(entity, killer, rewards: Dictionary) -> void:
	if entity == null:
		return
	var target := ""
	if "display_name" in entity:
		target = str(entity.display_name)
	elif "entity_id" in entity:
		target = str(entity.entity_id)
	if target == "":
		return
	# Alternate key: the enemy record id, so objectives authored by record id
	# credit on the same real kill as legacy display-name objectives.
	var alt_target := ""
	var ed = entity.get("enemy_data") if entity.has_method("get") else null
	if ed != null and "id" in ed:
		alt_target = str(ed.id)
	if alt_target == "" and DataService != null and DataService.has_method("get_all_enemies"):
		for enemy in DataService.get_all_enemies():
			if enemy != null and str(enemy.display_name) == target and "id" in enemy:
				alt_target = str(enemy.id)
				break

	# Primary credit: whoever the reward resolved to (killer == credit).
	var credit_id := str(rewards.get("player_id", ""))
	if credit_id != "":
		update_quest_progress(credit_id, QuestData.ObjectiveType.KILL, target, 1, alt_target)

	# Party members present for the kill also tick shared objectives.
	if rewards.get("party_shared", false):
		var distribution: Dictionary = rewards.get("party_distribution", {})
		for member_id in distribution:
			if str(member_id) == credit_id:
				continue
			update_quest_progress(str(member_id), QuestData.ObjectiveType.KILL, target, 1, alt_target)

## ============================================================================
## EVENT BRIDGES (lore -> objectives)
## ============================================================================

## Talk + Collect bridges. Before these, only KILL objectives could ever
## advance: the Awakening (the game's first quest) is a TALK objective and
## the daily herb run is COLLECT -- both were permanently stuck. Talk
## credits by npc_ id (dialog_service emits dialogue_ended with the
## NPCData id; quest targets author the same id). Collect keys off the
## item's display_name, matching how quest .tres targets are authored
## ("Moonpetal Flower").
func _connect_lore_event_bridges() -> void:
	if DialogService != null and DialogService.has_signal("dialogue_ended") \
			and not DialogService.dialogue_ended.is_connected(_on_dialogue_ended_for_quest):
		DialogService.dialogue_ended.connect(_on_dialogue_ended_for_quest)
	if EventHub != null and EventHub.has_signal("item_picked_up") \
			and not EventHub.item_picked_up.is_connected(_on_item_picked_up_for_quest):
		EventHub.item_picked_up.connect(_on_item_picked_up_for_quest)
	if ZoneManager != null and ZoneManager.has_signal("player_entered_zone") \
			and not ZoneManager.player_entered_zone.is_connected(_on_player_entered_zone_for_quest):
		ZoneManager.player_entered_zone.connect(_on_player_entered_zone_for_quest)

## EXPLORE bridge: zone entry is the objective's world event.
## Data contract: objective targets use the ZoneData id verbatim
## ("zone_"-prefixed). One id style, one credit path -- no trimmed
## or display-name fallback candidates.
func _on_player_entered_zone_for_quest(player, zone) -> void:
	if player == null or zone == null:
		return
	var z_val = zone.get("id")
	if z_val == null or str(z_val) == "":
		return
	var pid_val = player.get("player_id")
	if pid_val == null or str(pid_val) == "":
		pid_val = player.get("entity_id")
	if pid_val == null or str(pid_val) == "":
		return
	update_quest_progress(str(pid_val), QuestData.ObjectiveType.EXPLORE, str(z_val), 1)

func _on_dialogue_ended_for_quest(npc_id: String, _dialogue_id: String) -> void:
	# Data contract: TALK objectives target the NPCData id verbatim
	# ("npc_"-prefixed). dialogue_ended already carries that id -- no
	# display-name resolution, no dual-candidate loop.
	var npc := str(npc_id)
	if npc.is_empty():
		return
	for player_id in _active_dialogue_players(npc):
		update_quest_progress(player_id, QuestData.ObjectiveType.TALK, npc, 1)

## Best-effort attribution for TALK credit: dialogue_ended carries no
## player id, so credit every player whose tracked quest is in progress
## with this npc id as an incomplete TALK objective. Small
## player counts make the scan cheap; correctness is exact because
## update_quest_progress re-validates the objective target.
func _active_dialogue_players(npc_name: String) -> Array:
	var out: Array = []
	for player_id in _player_quests.keys():
		var quests: Dictionary = _player_quests.get(player_id, {})
		if quests.is_empty():
			continue
		for quest_id in quests:
			var quest_state: Dictionary = quests[quest_id]
			if quest_state.get("state") != QuestData.QuestState.IN_PROGRESS:
				continue
			for obj in quest_state.get("objectives", []):
				if obj.get("type") == QuestData.ObjectiveType.TALK \
						and _objective_matches(obj, QuestData.ObjectiveType.TALK, npc_name) \
						and not obj.get("completed", false):
					out.append(str(player_id))
					break
	return out

func _on_item_picked_up_for_quest(entity, item) -> void:
	if entity == null or item == null:
		return
	# .get() over `in` so dynamic and script properties both resolve.
	var player_id := ""
	var pid_val = entity.get("player_id")
	if pid_val == null or str(pid_val) == "":
		pid_val = entity.get("entity_id")
	if pid_val != null:
		player_id = str(pid_val)
	var target := ""
	var t_val = item.get("display_name")
	if t_val == null or str(t_val) == "":
		t_val = item.get("item_name")
	if t_val != null:
		target = str(t_val)
	if player_id == "" or target == "":
		return
	# Alternate key: the item record id, so objectives authored by record id
	# credit on the same real pickup as legacy display-name objectives.
	var alt_target := ""
	var i_val = item.get("id")
	if i_val != null:
		alt_target = str(i_val)
	if alt_target == "" and DataService != null and DataService.has_method("get_all_items"):
		for catalog_item in DataService.get_all_items():
			if catalog_item != null and str(catalog_item.display_name) == target and "id" in catalog_item:
				alt_target = str(catalog_item.id)
				break
	update_quest_progress(player_id, QuestData.ObjectiveType.COLLECT, target, 1, alt_target)

## ============================================================================
## QUEST LOADING / PERSISTENCE
## ============================================================================

## The ONE door to this service's rows. Every reader and writer goes through
## it, so a row can never be written into a different book than it is read from.
func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

func load_player_quests(player_id: String) -> void:
	# The boot loader (_load_player_quests) reads the shared KV through
	# the DictStore with the quest:player:<id> key; the former db-stub
	# load returned {} and DISCARDED synced quest state. Read the same
	# living path per-player (a db-backed specialization stays a
	# later contract -- the adapter layer remains the only storage).
	var store := _store()
	var raw: Variant = store.get_value(_kv_prefix + player_id)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		_player_quests[player_id] = _rehydrate_quests(raw)
		_available_quests[player_id] = _get_available_quest_ids(player_id)
	else:
		_player_quests[player_id] = {}
		_available_quests[player_id] = []
	GameLog.debug("QuestService: Loaded quests for %s" % player_id)

func save_player_quests(player_id: String) -> void:
	# The boot path's writer: the "sync to database" stub swallowed
	# the call, so per-player quest state silently never persisted.
	# Same KV the boot loader reads.
	_persist_player_quests(player_id)

func _get_available_quest_ids(player_id: String) -> Array:
	# Return quest IDs that the player can accept
	var available: Array = []
	var player_data: Dictionary = _player_quests.get(player_id, {})
	var player_level: int = _get_player_level(player_id)

	if DataService:
		# get_all_quests() returns the VALUES (Array[QuestData]); index
		# by the resource's own id, never by the value itself. The old
		# `all_quests[quest_id]` treated the value as a key (broken) and
		# `quest.get("min_level", 1)` used the Resource default arg that
		# 4.7.2 removed (runtime "Expected 1 argument(s)"). Round 20.
		var all_quests: Array = DataService.get_all_quests()
		for quest in all_quests:
			if not quest is QuestData:
				continue
			var qid: String = str(quest.id)
			if qid.is_empty():
				continue
			# Skip already accepted/completed quests
			if player_data.has(qid):
				continue
			# Check level requirement
			if player_level < int(quest.min_level):
				continue
			# Phase 3.2 content-pack gate: a quest owned by a pack disabled
			# on THIS shard is not offered (LOCAL read, never shared).
			if not ContentPacks.local_quest_enabled(qid):
				continue
			# Chain gate (same rule as check_quest_availability).
			if not _first_unmet_prereq(player_data, quest).is_empty():
				continue
			# Faction rank gate (round 25): a gated offer is not in the
			# acceptable roster; the notice board still lists it greyed.
			if faction_gate_refusal(player_id, quest) != "":
				continue
			available.append(qid)
	return available

func get_player_quests(player_id: String) -> Dictionary:
	return _player_quests.get(player_id, {})

func get_active_quests(player_id: String) -> Array:
	var quests := []
	var player_data: Dictionary = _player_quests.get(player_id, {})
	for quest_id in player_data:
		var state: int = player_data[quest_id].get("state", QuestData.QuestState.LOCKED)
		if state == QuestData.QuestState.IN_PROGRESS:
			quests.append(quest_id)
	return quests

## ============================================================================
## QUEST AVAILABILITY
## ============================================================================

func get_available_quests(player_id: String) -> Array:
	# Return quests that can be accepted
	var available: Array = []
	var player_data: Dictionary = _player_quests.get(player_id, {})
	var player_level: int = _get_player_level(player_id)

	if DataService:
		# Values are QuestData resources; read exports directly (4.7.2
		# removed Resource.get's default arg). Round 20.
		var all_quests: Array = DataService.get_all_quests()
		for quest in all_quests:
			if not quest is QuestData:
				continue
			var qid: String = str(quest.id)
			if qid.is_empty():
				continue
			# Skip already accepted quests
			if player_data.has(qid):
				continue
			# Check level requirement
			var min_level: int = int(quest.min_level)
			if player_level < min_level:
				continue
			# Phase 3.2 content-pack gate (LOCAL read; a disabled pack's
			# quests are hidden from the offered roster).
			if not ContentPacks.local_quest_enabled(qid):
				continue
			# Chain gate: the roster must not offer a quest whose authored
			# prerequisite is unmet, or the UI would list a quest the accept
			# gate then refuses.
			if not _first_unmet_prereq(player_data, quest).is_empty():
				continue
			# Faction rank gate (round 25): the roster lists acceptable work
			# only; the notice board reads the gated entry separately.
			if faction_gate_refusal(player_id, quest) != "":
				continue
			var qname: String = str(quest.display_name)
			if qname.is_empty():
				qname = qid
			available.append({
				"id": qid,
				"name": qname,
				"description": str(quest.description),
				"min_level": min_level
			})
	return available

func check_quest_availability(player_id: String, quest_id: String) -> Dictionary:
	var result := {
		"available": false,
		"reason": ""
	}

	var quest := _load_quest_data(quest_id)
	if not quest:
		result.reason = "Quest not found"
		return result

	var player_data: Dictionary = _player_quests.get(player_id, {})

	# Check if already has quest
	if player_data.has(quest_id):
		var state: int = player_data[quest_id].get("state", QuestData.QuestState.LOCKED)
		if state == QuestData.QuestState.IN_PROGRESS:
			result.reason = "Already in progress"
			return result
		elif state == QuestData.QuestState.REWARDED:
			result.reason = "Already completed"
			return result

	# Phase 3.2 content-pack gate: a quest owned by a pack disabled on
	# THIS shard is refused by name (LOCAL read, never shared).
	if not ContentPacks.local_quest_enabled(quest_id):
		result.reason = "Content pack disabled on this shard"
		return result
	# Check level requirements (the helper exists and drives the
	# availability roster already; the gate was left commented there).
	var player_level := _get_player_level(player_id)
	if player_level < quest.min_level:
		result.reason = "Level too low (need %d)" % quest.min_level
		return result

	# Faction rank gate (round 25). The reason names the rank and the current
	# standing so the notice board can grey the row with the same words the
	# accept door refuses with.
	var faction_why: String = faction_gate_refusal(player_id, quest)
	if faction_why != "":
		result.reason = faction_why
		result["faction_gated"] = true
		return result

	# Check the authored quest chain. previous_quest_id and required_quests
	# are declared on QuestData and authored in data/quests/*.tres, but
	# nothing enforced them -- a player could accept a sequel before its
	# prerequisite, or pick up "The Old Roads" before "The Awakening".
	var missing: String = _first_unmet_prereq(player_data, quest)
	if not missing.is_empty():
		result.reason = "Requires quest: %s" % missing
		return result

	result.available = true
	return result

## Why this player's faction standing does not open this quest, or "" when
## it does. `required_faction_rank` is the 0-based rank rung index in that
## faction's authored rank list (1 = the second rung). Missing faction or a
## missing FactionManager refuses closed: a gate never passes by accident.
func faction_gate_refusal(player_id: String, quest: QuestData) -> String:
	if quest == null:
		return ""
	var fid: String = str(quest.required_faction)
	var need: int = int(quest.required_faction_rank)
	if fid == "" or need <= 0:
		return ""
	var ds = _resolve_autoload("DataService")
	var fres = ds.get_faction(fid) if ds != null and ds.has_method("get_faction") else null
	if fres == null:
		return "Requires an unknown faction rank"
	var rs: Array = fres.sorted_ranks() if fres.has_method("sorted_ranks") else []
	if need >= rs.size():
		return "Requires %s rank %d (rank list has %d rungs)" % [str(fres.display_name), need, rs.size()]
	var fsvc = _faction_service()
	if fsvc == null:
		return "Faction standing is unavailable right now"
	var rep: int = int(fsvc.get_reputation(player_id, fid))
	var cur_name: String = str(fres.rank_for(rep)) if fres.has_method("rank_for") else "Neutral"
	var cur_idx: int = int(fres.rank_index_for(rep)) if fres.has_method("rank_index_for") else 0
	if cur_idx >= need:
		return ""
	return "Requires %s rank %s (you are %s)" % [str(fres.display_name), str(rs[need].get("name", "")), cur_name]

## First authored prerequisite the player has not turned in, or "" when
## every prerequisite is met. Both the accept gate and the roster read it
## so the offered list and the accepted set never disagree.
func _first_unmet_prereq(player_data: Dictionary, quest: QuestData) -> String:
	var prereqs: Array = []
	if not quest.previous_quest_id.is_empty():
		prereqs.append(quest.previous_quest_id)
	for req in quest.required_quests:
		if not prereqs.has(str(req)):
			prereqs.append(str(req))
	for prereq_id in prereqs:
		if prereq_id.is_empty():
			continue
		if not player_data.has(prereq_id):
			return prereq_id
		if int(player_data[prereq_id].get("state", QuestData.QuestState.LOCKED)) != QuestData.QuestState.REWARDED:
			return prereq_id
	return ""

## --- The forward half of the chain law ------------------------------------
##
## `previous_quest_id` / `required_quests` gate acceptance; `next_quest_id`
## is the other half of the same link and was authored on quests while being
## read by NOTHING, so the spine dead-ended: turning a quest in announced no
## sequel and nothing could ask what a quest opens. These derive the forward
## link off the records and derive "unlocked" from the rewarded state, so the
## unlock has one source (the authored link + the state) and nothing new to
## persist. `test_quest_chain.gd` walks the spine on all of it.

## The authored sequel id, or "" when the record ends the chain.
func get_quest_successor(quest_id: String) -> String:
	var quest := _load_quest_data(quest_id)
	if quest == null:
		return ""
	return str(quest.next_quest_id)

## Every quest whose `next_quest_id` names `quest_id`. Derived from the
## catalog so a hand-authored `next` and the accept gate cannot disagree
## about who opens what.
func get_quest_predecessors(quest_id: String) -> Array:
	var out: Array = []
	if DataService == null or not DataService.has_method("get_all_quests"):
		return out
	for quest in DataService.get_all_quests():
		if quest == null or not ("next_quest_id" in quest):
			continue
		if str(quest.next_quest_id) == quest_id and str(quest.id) != quest_id:
			out.append(str(quest.id))
	return out

## True when nothing names this quest as its sequel (a spine head or a thread
## root), or when SOME predecessor has been turned in. Any-not-all on
## purpose: a quest with two authored entrances must not need both, and an
## unrewarded branch must not strand the other.
func is_quest_unlocked(player_id: String, quest_id: String) -> bool:
	var preds: Array = get_quest_predecessors(quest_id)
	if preds.is_empty():
		return true
	var player_data: Dictionary = _player_quests.get(player_id, {})
	for pred_id in preds:
		var state := int(player_data.get(pred_id, {}).get("state", QuestData.QuestState.LOCKED))
		if state == QuestData.QuestState.REWARDED:
			return true
	return false

## Sequels currently open to the player: every rewarded quest's successor
## that is not itself rewarded yet. The roster a HUD hint or the quest log
## reads; it is a query, not a second ledger.
func get_unlocked_quests(player_id: String) -> Array:
	var player_data: Dictionary = _player_quests.get(player_id, {})
	var out: Array = []
	for quest_id in player_data:
		if int(player_data[quest_id].get("state", QuestData.QuestState.LOCKED)) != QuestData.QuestState.REWARDED:
			continue
		var next_id := get_quest_successor(str(quest_id))
		if next_id.is_empty() or out.has(next_id):
			continue
		if int(player_data.get(next_id, {}).get("state", QuestData.QuestState.LOCKED)) == QuestData.QuestState.REWARDED:
			continue
		out.append(next_id)
	return out

## Announce a turn-in's sequel exactly once. A dangling link is named, never
## swallowed: the spine's next hop must resolve or the data is wrong.
func _announce_successor(player_id: String, quest: QuestData) -> void:
	var next_id := str(quest.next_quest_id)
	if next_id.is_empty():
		return
	if not _is_valid_quest_id(next_id):
		GameLog.warn("QuestService: %s next_quest_id '%s' resolves to no record" % [str(quest.id), next_id])
		return
	var next_state := int(_player_quests.get(player_id, {}).get(next_id, {}).get("state", QuestData.QuestState.LOCKED))
	if next_state == QuestData.QuestState.REWARDED:
		return
	quest_unlocked.emit(player_id, next_id)
	GameLog.info("QuestService: %s opens %s" % [str(quest.id), next_id])

func _load_quest_data(quest_id: String) -> QuestData:
	if DataService:
		return DataService.get_quest(quest_id)
	return null

## ============================================================================
## QUEST ACCEPTANCE
## ============================================================================

## Why this player cannot accept this quest, in words. An empty answer means
## allowed. ONE law: `accept_quest` is a thin read of it, so the caller that
## asks first and the door that acts can never disagree.
func accept_refusal(player_id: String, quest_id: String, from_npc_id: String = "") -> String:
	# Security: Validate quest_id format
	if not _is_valid_quest_id(quest_id):
		return "That is not a quest id."
	var quest := _load_quest_data(quest_id)
	if quest == null:
		return "No such quest: %s" % quest_id

	var availability := check_quest_availability(player_id, quest_id)
	if not availability.available:
		return str(availability.reason)

	# The giver is checked ONLY when the caller knows who is speaking. A quest
	# offered by one authored body is not offered by every NPC in the village.
	if from_npc_id != "" and str(quest.giver_npc_id) != "" and from_npc_id != str(quest.giver_npc_id):
		return "This quest is not offered here."

	# A quest whose objective NO event can advance is a dead counter: refuse it
	# BY NAME at the one accept door, so a designer cannot ship one and a player
	# never carries a row that can never tick.
	for obj in quest.objectives:
		if not obj is Dictionary:
			continue
		var type_refusal := objective_type_refusal(int(obj.get("type", QuestData.ObjectiveType.KILL)))
		if type_refusal != "":
			return type_refusal

	# The authored active cap was declared and read by nothing.
	if _count_live_quests(player_id) >= MAX_ACTIVE_QUESTS:
		return "You carry too many quests (%d)." % MAX_ACTIVE_QUESTS

	# A repeatable quest with no authored cadence is refused by NAME: a daily
	# that cannot come back is a data bug, and a made-up 24 h default would hide
	# it. Non-repeatable types have no cadence and skip this.
	if reset_family_for(quest) != "":
		var data_refusal := cadence_refusal(quest_id, quest)
		if data_refusal != "":
			last_reset_refusal = data_refusal
			return data_refusal
	return ""

## Why this player cannot turn this quest in, in words. An empty answer means
## allowed; `turn_in_quest` is a thin read of it (same ONE-law shape).
func turn_in_refusal(player_id: String, quest_id: String, by_npc_id: String = "") -> String:
	var data: Dictionary = _player_quests.get(player_id, {})
	if not data.has(quest_id):
		return "You do not have this quest."
	var state: int = int(data[quest_id].get("state", QuestData.QuestState.LOCKED))
	if state == QuestData.QuestState.REWARDED:
		return "This quest is already paid."
	if state != QuestData.QuestState.COMPLETE:
		return "This quest is not finished yet."
	var quest: QuestData = data[quest_id].get("data")
	if quest == null:
		return "The record for this quest is missing."
	# Same rule as the giver: checked only when the caller knows the body.
	if by_npc_id != "" and str(quest.turn_in_npc_id) != "" and by_npc_id != str(quest.turn_in_npc_id):
		return "Take this back to %s." % _npc_display(str(quest.turn_in_npc_id))
	return ""

## Quests that still hold a slot: accepted and unfinished. A REWARDED quest
## does not count (it is history), a COMPLETE one waiting for its giver does.
func _count_live_quests(player_id: String) -> int:
	var count := 0
	var data: Dictionary = _player_quests.get(player_id, {})
	for quest_id in data:
		var state: int = int(data[quest_id].get("state", QuestData.QuestState.LOCKED))
		if state == QuestData.QuestState.IN_PROGRESS or state == QuestData.QuestState.COMPLETE:
			count += 1
	return count

## The spoken name of an NPC id, falling back to a readable id.
func _npc_display(npc_id: String) -> String:
	if npc_id == "":
		return "the quest giver"
	if DataService != null:
		var npc := DataService.get_npc(npc_id)
		if npc != null and String(npc.display_name) != "":
			return String(npc.display_name)
	return npc_id.replace("_", " ").capitalize()

## One refusal door: words for the caller, a warning for the log. It does NOT
## emit quest_failed -- a refusal is not a failure, and the journal listens to
## quest_failed to drop a row it no longer holds.
func _refuse(player_id: String, quest_id: String, why: String) -> void:
	last_refusal = why
	GameLog.warn("QuestService: refused %s for %s - %s" % [quest_id, player_id, why])

func accept_quest(player_id: String, quest_id: String, from_npc_id: String = "") -> bool:
	# QoS: Rate limit quest accepts
	if QoSService and not QoSService.rate_limit(player_id, "quest_accept"):
		_refuse(player_id, quest_id, "Too many quests at once. Try again in a moment.")
		return false

	var why := accept_refusal(player_id, quest_id, from_npc_id)
	if why != "":
		_refuse(player_id, quest_id, why)
		return false

	var quest := _load_quest_data(quest_id)
	if not quest:
		_refuse(player_id, quest_id, "No such quest: %s" % quest_id)
		return false

	# Initialize quest state
	if not _player_quests.has(player_id):
		_player_quests[player_id] = {}

	var objectives := []
	for obj in quest.objectives:
		if not obj is Dictionary:
			continue
		objectives.append({
			"id": obj.get("id", str(objectives.size())),
			"type": int(obj.get("type", QuestData.ObjectiveType.KILL)),
			"target": str(obj.get("target", obj.get("target_id", ""))),
			# Canonical catalog id for the step (Codex graph + receipt tests).
			"record_id": str(obj.get("record_id", "")),
			# DELIVER objectives name the parcel on "item_id"; the hand-over
			# door reads it back from the active objective (pending_delivery).
			"item_id": str(obj.get("item_id", "")),
			"required": int(obj.get("count", 1)),
			"current": 0,
			"completed": false,
			# The optional flag is authored in the .tres but was dropped
			# here, so _are_all_objectives_complete demanded the optional
			# objectives too -- any quest with an optional objective could
			# never complete (quest_intro_core_npcs, the blacksmith's
			# onboarding quest, has two).
			"optional": bool(obj.get("optional", false))
		})

	_player_quests[player_id][quest_id] = {
		"state": QuestData.QuestState.IN_PROGRESS,
		"accepted_at": Time.get_unix_time_from_system(),
		"objectives": objectives,
		"data": quest
	}

	_persist_player_quests(player_id)
	# ACCEPTED starts the cadence: a half-done daily expires at its own deadline.
	if reset_family_for(quest) != "":
		_schedule_reset(player_id, quest_id, quest, _player_quests[player_id][quest_id])
	quest_accepted.emit(player_id, quest_id)
	GameLog.info("QuestService: %s accepted quest %s" % [player_id, quest_id])
	return true

func abandon_quest(player_id: String, quest_id: String) -> bool:
	var player_data: Dictionary = _player_quests.get(player_id, {})
	if not player_data.has(quest_id):
		return false

	var state: int = player_data[quest_id].get("state", QuestData.QuestState.LOCKED)
	if state != QuestData.QuestState.IN_PROGRESS:
		return false

	# Remove quest
	player_data.erase(quest_id)
	## Abandoning cancels the cadence: nothing should fire for a quest the
	## player no longer holds.
	_cancel_reset(player_id, quest_id)
	_persist_player_quests(player_id)
	## The HUD quest tracker listens on quest_updated for its refresh;
	## abandoning left the line on screen forever. Announce the state
	## change so the tracker drops it in the same tick.
	quest_updated.emit(player_id, quest_id, "", 0)
	GameLog.info("QuestService: %s abandoned quest %s" % [player_id, quest_id])
	return true

## ============================================================================
## QUEST PROGRESS
## ============================================================================

## One objective matches an event by its credit string OR its canonical record
## id (new quests author real ids; older quests author display names).
func _objective_matches(obj: Dictionary, objective_type: int, target: String, alt_target: String = "") -> bool:
	if int(obj.get("type", -1)) != objective_type:
		return false
	for key in ["target", "record_id"]:
		var value := str(obj.get(key, ""))
		if value == "":
			continue
		if value == target or (alt_target != "" and value == alt_target):
			return true
	return false

func update_quest_progress(player_id: String, objective_type: int, target: String, amount: int = 1, alt_target: String = "") -> void:
	var player_data: Dictionary = _player_quests.get(player_id, {})
	var updated := []

	for quest_id in player_data:
		var quest_state: Dictionary = player_data[quest_id]
		if quest_state.get("state") != QuestData.QuestState.IN_PROGRESS:
			continue

		var objectives: Array = quest_state.get("objectives", [])
		var changed := false

		for obj in objectives:
			if obj.get("completed", false):
				continue
			if not _objective_matches(obj, objective_type, target, alt_target):
				continue

			# Update progress
			obj["current"] = mini(obj["current"] + amount, obj["required"])
			obj["completed"] = obj["current"] >= obj["required"]
			changed = true

			quest_updated.emit(player_id, quest_id, obj["id"], obj["current"])
			updated.append({"quest": quest_id, "objective": obj["id"]})

		# Check if all objectives complete
		if changed and _are_all_objectives_complete(objectives):
			quest_state["state"] = QuestData.QuestState.COMPLETE
			_persist_player_quests(player_id)
			quest_completed.emit(player_id, quest_id)

			# Frame-level dispatch. QUEST_COMPLETED -> NotifKind.QUEST
			# (autoload maps the kind to NotificationType.QUEST for the
			# legacy render path). Dedupe on (player, quest_id) so a
			# follow-up objective tick that re-evaluates to complete
			# does not double-toast.
			# NOTE: no 2-arg Resource.get here -- 4.7.2 removed the
			# default argument and a completion would SCRIPT ERROR.
			var qdata = quest_state.get("data")
			var qname: String = "Unknown"
			var reaction: String = ""
			if qdata != null and "display_name" in qdata:
				qname = str(qdata.display_name)
			if qdata != null and "completion_reaction" in qdata:
				reaction = str(qdata.completion_reaction).strip_edges()
			# auto_complete is authored in the .tres ("complete without
			# turn-in NPC") but was never read, so quests that set it still
			# demanded a visit to the giver. Pay them the moment they complete.
			var auto: bool = qdata != null and "auto_complete" in qdata and bool(qdata.auto_complete)
			if is_instance_valid(NotificationService):
				var msg: String = "Quest Complete: %s" % qname
				if reaction != "":
					msg += " - %s" % reaction
				if not auto:
					msg += " - Return to quest giver!"
				NotificationService.notify(
					NotifKind.QUEST_COMPLETED,
					msg,
					"QuestService",
					"quest_complete:%s:%s" % [player_id, quest_id],
					{"quest_id": quest_id, "player_id": player_id, "reaction": reaction},
					player_id
				)
			if auto:
				turn_in_quest(player_id, quest_id)

	if updated.is_empty():
		return

	# Every tick is ledger state: only accept / complete / turn-in used to
	# write, so the kills toward an unfinished objective vanished on restart.
	_persist_player_quests(player_id)
	GameLog.debug("QuestService: Updated %d quest(s) for %s" % [updated.size(), player_id])

func _are_all_objectives_complete(objectives: Array) -> bool:
	for obj in objectives:
		# Optional objectives never gate completion (QuestData.check_completion
		# applies the same rule); requiring them stranded every quest that
		# authors one.
		if obj.get("optional", false):
			continue
		if not obj.get("completed", false):
			return false
	return true

## The parcel an active DELIVER objective asks this player to hand to `npc_id`,
## or {} when none: {quest_id, objective_id, item_id, item_name}. The ONE read
## ErrandService.try_deliver uses before it takes the item out of the bag, so
## the objective and the hand-over cannot disagree about the parcel.
func pending_delivery(player_id: String, npc_id: String) -> Dictionary:
	var player_data: Dictionary = _player_quests.get(player_id, {})
	for quest_id in player_data:
		var quest_state: Dictionary = player_data[quest_id]
		if int(quest_state.get("state", QuestData.QuestState.LOCKED)) != QuestData.QuestState.IN_PROGRESS:
			continue
		for obj in quest_state.get("objectives", []):
			if bool(obj.get("completed", false)):
				continue
			if int(obj.get("type", -1)) != QuestData.ObjectiveType.DELIVER:
				continue
			if str(obj.get("target", "")) != npc_id:
				continue
			var item_id := str(obj.get("item_id", ""))
			var item_name := item_id
			if item_id != "" and DataService != null:
				var item = DataService.get_item(item_id)
				if item != null and "display_name" in item and str(item.display_name) != "":
					item_name = str(item.display_name)
			return {
				"quest_id": str(quest_id),
				"objective_id": str(obj.get("id", "")),
				"item_id": item_id,
				"item_name": item_name,
			}
	return {}

## ============================================================================
## QUEST COMPLETION
## ============================================================================

func turn_in_quest(player_id: String, quest_id: String, by_npc_id: String = "") -> bool:
	var why := turn_in_refusal(player_id, quest_id, by_npc_id)
	if why != "":
		_refuse(player_id, quest_id, why)
		return false

	var quest_state: Dictionary = _player_quests[player_id][quest_id]
	var quest: QuestData = quest_state.get("data")
	if not quest:
		_refuse(player_id, quest_id, "The record for this quest is missing.")
		return false

	# Apply rewards
	var rewards := _apply_rewards(player_id, quest)

	# Mark as rewarded
	quest_state["state"] = QuestData.QuestState.REWARDED
	quest_state["rewarded_at"] = Time.get_unix_time_from_system()

	_persist_player_quests(player_id)
	# REWARDED starts the re-offer cadence (replacing the accept-time expiry).
	if reset_family_for(quest) != "":
		_schedule_reset(player_id, quest_id, quest, quest_state)
	quest_rewarded.emit(player_id, quest_id, rewards)
	_announce_successor(player_id, quest)
	GameLog.info("QuestService: %s turned in quest %s" % [player_id, quest_id])
	return true

func _apply_rewards(player_id: String, quest: QuestData) -> Dictionary:
	# quest.rewards is Array[Reward] (one entry per reward line). We fold
	# the array into a summary dict the rest of the game can read without
	# depending on the Reward schema.
	var summary := {
		"experience": 0,
		"gold": 0,
		"items": [],
		"reputation": {},
		"titles": []
	}
	# Two authoring forms exist. The structured `rewards` array is the
	# detailed form (it can carry items with drop chances); the scalar
	# xp_reward/gold_reward/faction/title exports are the summary form.
	# The catalog authors BOTH for the same values, so paying both would
	# double every reward -- the array wins when present, the scalars are
	# the fallback. Reading only `rewards` (the old code) left every quest
	# paying nothing on turn-in.
	var has_xp := false
	var has_gold := false
	for reward in quest.rewards:
		if not reward is Dictionary:
			continue
		var rtype: String = str(reward.get("type", ""))
		match rtype:
			"experience", "xp":
				has_xp = true
				summary["experience"] += int(reward.get("quantity", 0))
			"gold":
				has_gold = true
				summary["gold"] += int(reward.get("quantity", 0))
			"item":
				summary["items"].append({
					"id": reward.get("id", ""),
					"quantity": int(reward.get("quantity", 1)),
				})
			"reputation", "faction":
				summary["reputation"][reward.get("id", "")] = int(reward.get("quantity", 0))
			"title":
				summary["titles"].append(reward.get("id", ""))
	if not has_xp:
		summary["experience"] += int(quest.xp_reward)
	if not has_gold:
		summary["gold"] += int(quest.gold_reward)
	if not quest.faction_reward.is_empty() and int(quest.faction_amount) != 0:
		summary["reputation"][quest.faction_reward] = int(quest.faction_amount)
	if not quest.title_reward.is_empty():
		summary["titles"].append(quest.title_reward)
	_grant_rewards(player_id, summary)
	return summary

## Pay the folded summary through the live services. Every grant is
## duck-typed and late-resolved so a script-mode receipt (no mounted
## wallet, autoloads not pre-loaded) still folds the summary without
## crashing; the reward signal fires either way.
func _grant_rewards(player_id: String, summary: Dictionary) -> void:
	if player_id.is_empty():
		return
	var xp: int = int(summary.get("experience", 0))
	var gold: int = int(summary.get("gold", 0))

	# XP and gold land on the local player node when it is the earner
	# (add_experience/add_gold own the level-up and one-purse lanes) and
	# mirror into PlayerManager -- the persistent stats surface the HUD
	# reads -- exactly like KillRewards does.
	var pm := _pmgr()
	var local_node = null
	if pm != null and pm.has_method("get_local_player"):
		local_node = pm.get_local_player()
	if local_node != null and _node_player_id(local_node) == player_id:
		if xp > 0 and local_node.has_method("add_experience"):
			local_node.call("add_experience", xp)
		if gold > 0 and local_node.has_method("add_gold"):
			local_node.call("add_gold", gold)
	if pm != null:
		if xp > 0 and pm.has_method("add_experience"):
			pm.add_experience(xp)
		if gold > 0 and pm.has_method("add_gold"):
			pm.add_gold(gold)

	# Items: resolve through DataService, grant through the ONE purse.
	var inv_svc := _inventory_service()
	if inv_svc != null and inv_svc.has_method("get_inventory"):
		var inv = inv_svc.get_inventory(player_id)
		if inv != null and inv.has_method("add_item"):
			for entry in summary.get("items", []):
				var item_id: String = str(entry.get("id", ""))
				if item_id.is_empty():
					continue
				var item = _resolve_item(item_id)
				if item != null:
					inv.add_item(item, int(entry.get("quantity", 1)))

	# Titles ride TitleService's own ledger.
	var titles: Array = summary.get("titles", [])
	if not titles.is_empty():
		var tsvc = _resolve_autoload("TitleService")
		if tsvc != null and tsvc.has_method("unlock"):
			for title_id in titles:
				tsvc.unlock(player_id, str(title_id))

	# Reputation rides FactionManager's ledger. _apply_rewards folds the
	# faction_reward/faction_amount (and "reputation"/"faction" reward lines)
	# into the summary but nothing ever paid it -- faction rewards were a
	# silent no-op. Route each delta through modify_reputation (it clamps,
	# persists and emits reputation_changed / the rank-transition toast).
	var reputation: Dictionary = summary.get("reputation", {})
	if not reputation.is_empty():
		var fsvc = _resolve_autoload("FactionManager")
		if fsvc != null and fsvc.has_method("modify_reputation"):
			for faction_id in reputation.keys():
				var delta: int = int(reputation[faction_id])
				if str(faction_id).is_empty() or delta == 0:
					continue
				fsvc.modify_reputation(player_id, str(faction_id), delta)

## Player id of a node, tolerant of both Entity and the player body.
func _node_player_id(node) -> String:
	if node == null:
		return ""
	if "entity_id" in node and str(node.get("entity_id")) != "":
		return str(node.get("entity_id"))
	if "player_id" in node:
		return str(node.get("player_id"))
	return ""

func _resolve_item(item_id: String):
	var ds = _resolve_autoload("DataService")
	if ds != null and ds.has_method("get_item"):
		return ds.get_item(item_id)
	return null

func _inventory_service() -> Node:
	return _resolve_autoload("InventoryService")

## Tree-safe FactionManager lookup (round 25 faction-gated quests).
func _faction_service() -> Node:
	return _resolve_autoload("FactionManager")

func _pmgr() -> Node:
	return _resolve_autoload("PlayerManager")

## Late-resolve an autoload through the tree so script-mode receipts
## (which do not pre-load autoloads) work; bare-identifier fallback for
## full boot. Mirrors the convention in kill_rewards.gd.
func _resolve_autoload(svc_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml != null and (ml is SceneTree):
		return (ml as SceneTree).root.get_node_or_null(svc_name)
	return null


func get_quest_progress(player_id: String, quest_id: String) -> Dictionary:
	var player_data: Dictionary = _player_quests.get(player_id, {})
	if not player_data.has(quest_id):
		return {}

	var quest_state: Dictionary = player_data[quest_id]
	return {
		"state": quest_state.get("state"),
		"objectives": quest_state.get("objectives", []),
		"data": quest_state.get("data")
	}

func get_quest_objectives_text(player_id: String, quest_id: String) -> Array:
	var progress := get_quest_progress(player_id, quest_id)
	if not progress.is_empty():
		return _format_objectives_text(progress.get("objectives", []))
	# Not accepted yet (the journal AVAILABLE tab): format the catalog
	# objectives so the player sees what the quest asks before accepting.
	var quest := _load_quest_data(quest_id)
	if quest == null:
		return []
	var raw := []
	for o in quest.objectives:
		if o is Dictionary:
			raw.append({
				"type": int(o.get("type", QuestData.ObjectiveType.KILL)),
				"target": str(o.get("target", "")),
				"current": 0,
				"required": int(o.get("count", 1)),
				"completed": false
			})
	return _format_objectives_text(raw)

func _format_objectives_text(objectives: Array) -> Array:
	var result := []

	for obj in objectives:
		var obj_type: int = obj.get("type", QuestData.ObjectiveType.KILL)
		var target: String = obj.get("target", "")
		var current: int = obj.get("current", 0)
		var required: int = obj.get("required", 1)
		var completed: bool = obj.get("completed", false)

		var text := objective_text(obj_type, target, current, required)

		if completed:
			text = "[color=%s]%s[/color]" % [UIStyles.COLORS.success.to_html(), _esc(text)]
		else:
			text = "[color=%s]%s[/color]" % [UIStyles.COLORS.text_primary.to_html(), _esc(text)]

		result.append(text)

	return result


## The one human rendering of an objective. The journal rows read it with
## `spoken = false` ("3/10"); the a11y announcer reads it with `spoken = true`
## ("3 of 10"). Both live here on purpose: the friendly-name resolution is the
## part that must not be duplicated, because a raw zone id in one surface and
## a display name in the other is exactly the drift this function prevents.
func objective_text(obj_type: int, target: String, current: int, required: int, spoken: bool = false) -> String:
	var name := _target_display(obj_type, target)
	var count := ("%d of %d" % [current, required]) if spoken else ("%d/%d" % [current, required])
	match obj_type:
		QuestData.ObjectiveType.KILL:
			return "Kill %s: %s" % [name, count]
		QuestData.ObjectiveType.COLLECT:
			return "Collect %s: %s" % [name, count]
		QuestData.ObjectiveType.TALK:
			return "Talk to %s" % name
		QuestData.ObjectiveType.EXPLORE:
			return "Explore %s" % name
		QuestData.ObjectiveType.SWIM:
			return "Swim %s: %s" % [name, count]
		QuestData.ObjectiveType.GLIDE:
			return "Glide: %s m" % count
		QuestData.ObjectiveType.RECORD_INSIGHT:
			return "Watch the sky: %s" % count
		# The three types round 103 wired fell through to the generic
		# fallback, so the row a player read for the elder's own "A Steadier
		# Hand" was "2: 0/1" -- a bare number where the verb belongs, and the
		# announcer said "2: 0 of 1". Every bridged type now has a sentence.
		QuestData.ObjectiveType.USE_ITEM:
			return "Use %s: %s" % [name, count]
		QuestData.ObjectiveType.ACHIEVE_STEP:
			return "Unlock %s: %s" % [name, count]
		QuestData.ObjectiveType.REACH_LEVEL:
			# The target IS the level, and a milestone is reached once: TALK's
			# shape (no count), not a "0/1" that means nothing.
			return "Reach level %s" % name
		# The three errand types (round 108): ESCORT and DEFEND name the
		# errand row, DELIVER names the receiving NPC (same id style TALK
		# uses); each reads its verb, never the generic fallback.
		QuestData.ObjectiveType.ESCORT:
			return "Escort %s: %s" % [name, count]
		QuestData.ObjectiveType.DEFEND:
			return "Defend %s: %s" % [name, count]
		QuestData.ObjectiveType.DELIVER:
			return "Deliver to %s: %s" % [name, count]
	# A CRAFT row is its recipe's own name ("Forge Copper Ingot: 0/1"): the
	# recipe's display_name already carries the verb, so no case is added here.
	return "%s: %s" % [name, count]


## Objective targets carry two shapes. KILL and COLLECT credit by display name
## (the combat and loot bridges match the string), so the target IS the name.
## TALK / EXPLORE / CRAFT carry an id and resolve through the catalog. An
## unknown id is prettified, never shown raw -- `zone_deep_root_camp` reads as
## "Zone Deep Root Camp" rather than leaking an id into a sentence.
func _target_display(obj_type: int, target: String) -> String:
	if target == "":
		return ""
	match obj_type:
		QuestData.ObjectiveType.TALK, QuestData.ObjectiveType.DELIVER:
			if DataService != null:
				var npc = DataService.get_npc(target)
				if npc != null and String(npc.display_name) != "":
					return String(npc.display_name)
		QuestData.ObjectiveType.ESCORT, QuestData.ObjectiveType.DEFEND:
			# The target is an errand catalog id ("errand_..."); resolve the
			# row's own display words instead of prettifying the id.
			if DataService != null and DataService.has_method("get_errand"):
				var errand: Dictionary = DataService.get_errand(target)
				if not errand.is_empty() and str(errand.get("display_name", "")) != "":
					return str(errand.display_name)
		QuestData.ObjectiveType.EXPLORE:
			if DataService != null:
				if target.begins_with("lore_") and DataService.has_method("get_lore_source"):
					var readable = DataService.get_lore_source(target)
					if readable != null and String(readable.display_name) != "":
						return String(readable.display_name)
				var zone = DataService.get_zone(target)
				if zone != null and String(zone.display_name) != "":
					return String(zone.display_name)
		QuestData.ObjectiveType.CRAFT:
			if DataService != null:
				var recipe = DataService.get_recipe(target)
				if recipe != null and "display_name" in recipe and String(recipe.display_name) != "":
					return String(recipe.display_name)
		QuestData.ObjectiveType.ACHIEVE_STEP:
			# The target is an achievement id ("first_blood"); resolve its
			# authored name through the one catalog instead of prettifying it.
			if DataService != null:
				var achievement = DataService.get_achievement(target)
				if achievement != null and "display_name" in achievement and String(achievement.display_name) != "":
					return String(achievement.display_name)
		QuestData.ObjectiveType.KILL:
			if DataService != null:
				var enemy = DataService.get_enemy(target)
				if enemy != null and String(enemy.display_name) != "":
					return String(enemy.display_name)
				if DataService.has_method("get_all_enemies"):
					for e in DataService.get_all_enemies():
						if e != null and String(e.display_name) == target:
							return target
		QuestData.ObjectiveType.COLLECT:
			if DataService != null:
				var item = DataService.get_item(target)
				if item != null and String(item.display_name) != "":
					return String(item.display_name)
				if DataService.has_method("get_all_items"):
					for it in DataService.get_all_items():
						if it != null and String(it.display_name) == target:
							return target
	return target.replace("_", " ").capitalize()

## ============================================================================
## HELPERS
## ============================================================================

func _get_player_level(player_id: String) -> int:
	# The live player node owns `level` (the player body / a player Entity).
	# Read it first: PlayerManager.get_player_info() does not exist (only
	# get_character_data), so the old gate fell through to level 1 for every
	# player -- a quest with min_level > 1 would be wrongly refused to a
	# high-level player (and wrongly offered to a low-level one).
	var pm := _pmgr()
	if pm != null and pm.has_method("get_local_player"):
		var node = pm.get_local_player()
		if node != null and "level" in node and str(_node_player_id(node)) == player_id:
			return int(node.level)
	# Fallback: the persistent local stats surface.
	if pm != null and pm.has_method("get_character_data"):
		var info: Dictionary = pm.get_character_data()
		if info is Dictionary and info.has("level"):
			return int(info.get("level", 1))
	# Default to level 1
	return 1

func _is_valid_quest_id(quest_id: String) -> bool:
	# Security: Validate quest_id format to prevent injection
	if quest_id.is_empty() or quest_id.length() > 64:
		return false
	# Only alphanumeric, underscores, hyphens allowed
	var regex := RegEx.new()
	regex.compile("^[a-zA-Z0-9_-]+$")
	return regex.search(quest_id) != null

func _load_player_quests() -> void:
	var store := _store()
	_player_quests.clear()
	# load_prefix filters OUR prefix: the store is shared KV -- other services'
	# entries used to hit the cast below and crash _ready.
	var loaded: Dictionary = store.load_prefix(_kv_prefix)
	for key in loaded:
		var player_id: String = str(key).replace(_kv_prefix, "")
		var raw = loaded[key]
		if not (raw is Dictionary):
			continue
		var data: Dictionary = raw
		if not data.is_empty():
			_player_quests[player_id] = _rehydrate_quests(data)
	# A reload re-arms every cadence from the state's own stamp: a daily that
	# was turned in before a restart still comes back at ITS deadline, not a
	# fresh one.
	_rearm_resets()

## The store is JSON: a quest state comes back with its QuestData ("data")
## flattened to a "<Resource#...>" string and its enum/count ints as floats.
## Re-resolve the definition from the catalog by quest id and restore the
## ints, so a quest accepted before a restart can still be progressed,
## named, reset (daily) and turned in after it.
func _rehydrate_quests(quests: Dictionary) -> Dictionary:
	for quest_id in quests.keys():
		var state = quests[quest_id]
		if not (state is Dictionary):
			continue
		if not (state.get("data") is QuestData):
			state["data"] = _load_quest_data(str(quest_id))
		if state.has("state"):
			state["state"] = int(state["state"])
		for obj in state.get("objectives", []):
			if not (obj is Dictionary):
				continue
			for k in ["type", "current", "required"]:
				if obj.has(k):
					obj[k] = int(obj[k])
	return quests

func _persist_player_quests(player_id: String) -> void:
	var store := _store()
	var quests: Dictionary = _player_quests.get(player_id, {})
	if quests.is_empty():
		store.erase(_kv_prefix + player_id)
	else:
		store.set_value(_kv_prefix + player_id, quests)
