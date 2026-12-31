## RespawnService - Manages all respawn modes
## Flexible respawn system supporting timed, ankh, revive, and PVP modes
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const Ankh = preload("res://core/schemas/ankh.gd")
const StatusEffectFactory = preload("res://core/combat/status_effect_factory.gd")
# Entity is not an autoload (it has class_name Entity, see
# project.godot). RespawnService uses `: Entity` type annotations in
# several method signatures, which require Entity's class_name to be
# registered at parse time. Preloading it here guarantees that --
# the same idiom the 27-call workaround used before the autoload
# was removed. No shadow: Entity is a class_name, not an autoload
# identifier, so the const and the class_name are the same script.
const Entity = preload("res://core/entities/entity.gd")
signal respawn_initiated(player, mode: RespawnMode, data: Dictionary)
signal respawn_completed(player, respawn_point: Vector3)
signal respawn_canceled(player, reason: String)
signal revive_started(target, healer)
signal revive_completed(target, healer)
signal revive_interrupted(target, healer, reason: String)
signal karma_gained(entity_id: String, amount: int, reason: String)
signal karma_lost(entity_id: String, amount: int, reason: String)

# Frame-level notification dispatch (see game/core/notifications/).
# RespawnService surfaces respawn / revive events through the toast pipeline
# with per-event dedupe keys so a stuck respawn loop can't toast 100 times.
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

func _emit_lifecycle(
	player_id: String,
	kind: int,
	message: String,
	dedupe_key: String = "",
	data: Dictionary = {}
) -> void:
	if not is_instance_valid(NotificationService):
		return
	NotificationService.notify(
		kind,
		message,
		"RespawnService",
		dedupe_key,
		data,
		player_id
	)

## Respawn modes
enum RespawnMode {
	TIMED,           # Standard timed respawn
	ANKH,            # Respawn at bound ankh
	REVIVE,          # Resurrected by another player
	SELF_REVIVE,     # Item/spell self-resurrect
	ARENA_TEAM,      # Arena team respawn
	CONTESTED,       # Fight for respawn
	GATEWAY,         # Respawn at zone gateway
	SAFE_ZONE,       # Safe area respawn with invincibility
}

## Revive settings
const REVIVE_CAST_TIME: float = 3.0  # Seconds to cast revive
const REVIVE_RANGE: float = 5.0      # Must be this close
const REVIVE_COOLDOWN: float = 30.0  # Seconds between revives
const REVIVE_KARMA_REWARD: int = 10  # Karma for friendly revive
const REVIVE_KARMA_PENALTY_CROSS_FACTION: int = 5  # Extra karma for cross-faction revive

## Context-aware abuse detection thresholds

## --- THE SOULBIND BOOK ------------------------------------------------
## The Soulbinder's Ticket (data/items/item_soulbind_ticket.tres) is a
## PREPAID resurrection permit: the Concord sink's RESPAWN grant leg
## stamps it into the bag with real sigils, and these two legs are the
## ONLY consumers -- the death screen's SELF_REVIVE stand-up (self, at
## the death spot; a sea-owned death spot pays back the zone spawn) and
## the party lifeline in start_revival (pay at a fallen ally when no
## healer reaches). Never vendored, never drunk at the bag's use door.
const SOULBIND_TICKET_ID := "item_soulbind_ticket"
const SOULBIND_RESPAWN_DELAY: float = 3.0

func _soulbind_inventory_of(entity) -> Node:
	var inv_svc: Node = InventoryService if InventoryService else null
	if entity == null or not ("entity_id" in entity) or inv_svc == null:
		return null
	return inv_svc.get_inventory(entity.entity_id)

## How many tickets a body holds (0 in headless/stub boots: the count
## is honest about absent doors, never invented).
func soulbind_count(entity) -> int:
	var inv: Node = _soulbind_inventory_of(entity)
	if inv == null:
		return 0
	if inv.has_method("count_item"):
		return int(inv.call("count_item", SOULBIND_TICKET_ID))
	if not inv.has_method("get_all_items"):
		return 0
	var held: int = 0
	for it in inv.call("get_all_items"):
		if it != null and str(it.get("id")) == SOULBIND_TICKET_ID:
			var cs = it.get("current_stack")
			held += maxi(1, int(cs) if cs != null else 1)
	return held

## DEBIT BEFORE GRANT: one ticket out, then the cycle schedules. A
## refused consume refuses the respawn by name; the books never half-pay.
func _consume_soulbind(entity) -> bool:
	var inv: Node = _soulbind_inventory_of(entity)
	if inv == null or not inv.has_method("remove_item_by_id"):
		return false
	return bool(inv.call("remove_item_by_id", SOULBIND_TICKET_ID, 1))

## The stand-up site law: a body that fell under the sea never drowns
## twice, and a body that fell inside the rock needs a door. Both buy
## back the zone spawn ("a safe place near"); honest dry falls stand
## in place. Absent ocean door = dry by default (fail-dry, not fail-up).
## The depth read is injectable (the transport-seam law): receipts ride
## _depth_resolver; runtime rides the default ocean chain.
var _depth_resolver = null

func _spot_refuses_a_stand_up(pos: Vector3) -> bool:
	var depth
	if _depth_resolver != null:
		depth = _depth_resolver.call(pos)
	else:
		var ocean: Node = OceanService if OceanService else null
		if ocean == null or not ocean.has_method("sample_depth"):
			return false
		depth = ocean.call("sample_depth", pos)
	if depth == null or not (typeof(depth) == TYPE_FLOAT or typeof(depth) == TYPE_INT):
		return false
	var d := float(depth)
	return bool(d >= 0.0 or d <= -1.0)
## Different zones/modes have different expected revive frequencies
class ReviveAbuseConfig:
	var revives_per_hour: int = 20      # Threshold before flagging
	var window_hours: float = 1.0       # Time window
	var penalty: int = 5                 # Karma penalty on flag
	var cooldown_minutes: float = 5.0    # Healer cooldown when flagged

	func _init(rph: int = 20, wh: float = 1.0, pen: int = 5, cm: float = 5.0):
		revives_per_hour = rph
		window_hours = wh
		penalty = pen
		cooldown_minutes = cm

var _abuse_configs: Dictionary = {
	"open_world": ReviveAbuseConfig.new(30, 1.0, 5, 5),      # PVE: Very forgiving
	"dungeon": ReviveAbuseConfig.new(20, 1.0, 10, 5),        # Dungeon: Normal
	"raid": ReviveAbuseConfig.new(15, 1.0, 15, 10),          # Raid: Strict (expected deaths)
	"pvp_zone": ReviveAbuseConfig.new(25, 1.0, 10, 5),       # PVP zone: Medium
	"arena": ReviveAbuseConfig.new(100, 1.0, 0, 0),          # Arena: No limit (it's the point)
	"battleground": ReviveAbuseConfig.new(50, 1.0, 5, 5),   # Battleground: Forgiving
	"contested": ReviveAbuseConfig.new(10, 1.0, 20, 15),     # Contested: Very strict
}

## Context-aware ability to revive
class ReviveAbilityConfig:
	var can_revive_others: bool = true
	var can_be_revived: bool = true
	var revive_limit_per_hour: int = 0   # 0 = unlimited
	var self_revive_available: bool = true
	var self_revive_cooldown_hours: float = 2.0  # Hours between self-revives

	func _init(cro: bool = true, cbr: bool = true, rlh: int = 0, sra: bool = true, srch: float = 2.0):
		can_revive_others = cro
		can_be_revived = cbr
		revive_limit_per_hour = rlh
		self_revive_available = sra
		self_revive_cooldown_hours = srch

var _ability_configs: Dictionary = {
	"open_world": ReviveAbilityConfig.new(true, true, 0, true, 2.0),       # Full revive
	"dungeon": ReviveAbilityConfig.new(true, true, 0, true, 2.0),         # Full revive
	"raid": ReviveAbilityConfig.new(true, true, 0, true, 1.0),            # More self-revives
	"pvp_zone": ReviveAbilityConfig.new(true, true, 50, true, 1.0),       # Limited revive others
	"arena": ReviveAbilityConfig.new(true, true, 100, false, 0),           # No self-revive
	"battleground": ReviveAbilityConfig.new(true, true, 0, true, 1.0),    # Full revive
	"contested": ReviveAbilityConfig.new(false, true, 0, true, 0.5),     # Can't revive others
}

# State tracking
var _active_revives: Dictionary = {}  # target_id -> {healer, start_time, cast_time}
var _revive_cooldowns: Dictionary = {}  # healer_id -> last_revoke_time
var _karma: Dictionary = {}  # entity_id -> karma amount
var _revive_counts: Dictionary = {}  # entity_id -> {context: count}

## DictStore key prefix
const _kv_prefix := "respawn:"

## The named store this service's rows live in (T0G0F9-SYN-GKV0M).
## Karma and revive counts are the death ledger a player earns back over
## hours; a restart that zeroes them forgives every death.
## The unnamed "default" store is plain memory on a memory backend, so a row
## written there died with the client process -- the bag/vault defect one round
## over.
const STORE_NAME: String = "respawn_points"
var _abuse_flags: Dictionary = {}  # entity_id -> abuse_count
var _current_context: String = "open_world"  # Current zone/mode context
var _self_revive_timestamps: Dictionary = {}  # entity_id -> last_self_revive_time
var _team_respawn_counts: Dictionary = {}  # team_id -> respawns_remaining
var _gateway_positions: Dictionary = {}  # gateway_id -> Vector3

# Zone respawn configs
var _zone_configs: Dictionary = {}  # zone_id -> ZoneRespawnConfig

class ZoneRespawnConfig:
	var default_mode: RespawnMode = RespawnMode.ANKH
	var timed_respawn_seconds: float = 10.0
	var ankh_required: bool = true
	var arena_mode: bool = false
	var max_arena_respawns_per_team: int = 5
	var contested_respawn: bool = false
	var safe_zone_ankh_id: String = ""
	var invincibility_duration: float = 5.0
	var gateway_ids: Array[String] = []

func _ready() -> void:
	GameLog.info("RespawnService: Flexible respawn system initialized")
	_load_state()
	# Self-drive the player death cycle: hold the dead player, then
	# respawn them via the zone's default cycle (Revive > Ankh > Timed)
	# when the UI never submits a choice. RespawnUIManager forwards the
	# player's explicit choice through initiate_respawn(), guarded below.
	if EventHub:
		EventHub.player_died.connect(_on_player_died)

## A player died: enter the service-managed respawn cycle. The UI
## (RespawnUIManager) shows options in parallel; an explicit choice
## re-enters initiate_respawn() with the choice parked on the player
## (validated against the zone's available modes there).
func _on_player_died(entity, _killer) -> void:
	initiate_respawn(entity)

## Register a player
func register_player(player) -> void:
	if not _karma.has(player.entity_id):
		_karma[player.entity_id] = 0
		_revive_counts[player.entity_id] = 0

## Get karma for entity
func get_karma(entity_id: String) -> int:
	return _karma.get(entity_id, 0)

## Add karma
func add_karma(entity_id: String, amount: int, reason: String) -> void:
	_karma[entity_id] = _karma.get(entity_id, 0) + amount
	_persist_karma(entity_id)
	karma_gained.emit(entity_id, amount, reason)

## Remove karma
func remove_karma(entity_id: String, amount: int, reason: String) -> void:
	_karma[entity_id] = max(0, _karma.get(entity_id, 0) - amount)
	_persist_karma(entity_id)
	karma_lost.emit(entity_id, amount, reason)

## Initiate respawn for a player
func initiate_respawn(player, zone_id: String = "") -> bool:
	# Guard: a UI choice re-enters this function while the service-driven
	# cycle from the death signal is already pending. Updating the parked
	# mode/position is fine (the executor reads them late), but scheduling
	# a second timer would respawn the player twice. Pending state uses
	# player.get() (null = unset) rather than "x" in player, because a
	# nulled dynamic property still reports membership.
	if player.get("_pending_respawn_mode_int") != null:
		GameLog.info("RespawnService: respawn already pending for %s; updating choice only" % player.display_name)
		_apply_ui_choice(player)
		return true

	# Prevent respawn if a revive is in progress. A refused cycle still HOLDS
	# the body: the previous return left the component's legacy timer at 0.0 s,
	# so without the hold the hero stood up on the very next frame -- past the
	# death screen and past the revive that refused the cycle.
	if _active_revives.has(player.entity_id):
		GameLog.info("RespawnService: Respawn blocked for %s - revive in progress" % player.display_name)
		_hold_refused(player, "revive in progress")
		return false

	# Resolve zone context for the self-driven death path: the death
	# signal calls initiate_respawn without a zone, so derive it from
	# the player's current zone. Zone-configured delays/modes then apply
	# to the whole service-driven cycle.
	if zone_id == "" and ZoneManager:
		zone_id = ZoneManager.get_entity_zone_id(player)

	var config := _get_zone_config(zone_id)
	var mode: RespawnMode = config.default_mode
	var respawn_data := {}

	# Check what modes are available
	var available_modes := get_available_respawn_modes(player, zone_id)

	if available_modes.is_empty():
		GameLog.warn("RespawnService: No respawn modes available for %s" % player.display_name)
		_hold_refused(player, "no respawn mode available")
		return false

	# UI choice (respawn_ui.gd emits the selected option dictionary;
	# RespawnUIManager parks it on the player). Validated against the
	# zone's available modes so a stale UI can't inject one that isn't
	# offered. Choice is consumed (cleared) here.
	var selected: Dictionary = _consume_ui_choice(player)

	# Priority: Revive > Ankh > Timed (the default when the player
	# skipped the UI or made no explicit choice).
	if available_modes.has(RespawnMode.REVIVE):
		mode = RespawnMode.REVIVE
	elif available_modes.has(RespawnMode.ANKH):
		mode = RespawnMode.ANKH
	elif available_modes.has(RespawnMode.TIMED):
		mode = RespawnMode.TIMED
	else:
		mode = available_modes[0]

	if not selected.is_empty() and available_modes.has(_mode_for_choice(selected)):
		mode = _mode_for_choice(selected)

	# Build respawn data
	match mode:
		RespawnMode.ANKH:
			# Nearest-ankh death law: an explicit "nearest_ankh" UI
			# choice, or a player who never bound one, revives at the
			# closest ankh instead of the saved one. The law lives in
			# one helper because the executor re-reads it after the
			# delay, and a UI choice made in between must not leave the
			# blessing pointing at a different ankh than the body's.
			var ankh: Ankh = _respawn_ankh_for(player, selected)
			if ankh:
				respawn_data = {
					"ankh_id": ankh.ankh_id,
					"position": ankh.global_position,
					"respawn_time": ankh.get_respawn_time(config.timed_respawn_seconds),
					"blessed_duration": ankh.blessed_duration,
					"debuffs": ankh.debuffs_on_respawn
				}
		RespawnMode.TIMED:
			# Respawn at the zone spawn point. If the player explicitly
			# chose a spot (near-corpse option), use theirs instead. A
			# zero position is treated as unset (the generic TIMED option
			# ships Vector3.ZERO), not as "respawn at origin".
			var timed_pos: Vector3 = _get_default_respawn_position(player)
			if selected.has("position") and selected["position"] is Vector3 \
					and (selected["position"] as Vector3) != Vector3.ZERO:
				timed_pos = selected["position"]
			respawn_data = {
				"respawn_time": config.timed_respawn_seconds,
				"position": timed_pos
			}
		RespawnMode.GATEWAY:
			respawn_data = {
				"gateway_id": _get_nearest_gateway(player, config.gateway_ids),
				"respawn_time": config.timed_respawn_seconds * 0.5
			}
		RespawnMode.SAFE_ZONE:
			respawn_data = {
				"ankh_id": config.safe_zone_ankh_id,
				"invincibility_duration": config.invincibility_duration,
				"position": _get_safe_zone_position(player, config.safe_zone_ankh_id)
			}
		RespawnMode.ARENA_TEAM:
			var team := _get_arena_team(player)
			respawn_data = {
				"team_id": team,
				"remaining_respawns": _get_team_respawns(player, config),
				"safe_zone_position": true,
				"position": _get_default_respawn_position(player)
			}
		RespawnMode.REVIVE:
			# The revive flow completes through complete_revival(), which
			# respawns at the healer. This arm exists because initiate_respawn
			# can still resolve REVIVE (healer nearby when death fired): hold
			# the player briefly with a position so _start_respawn never reads
			# respawn_data["respawn_time"] on an empty dictionary. If the heal
			# lands first, _execute_pending_respawn no-ops (health restored).
			respawn_data = {
				"respawn_time": config.timed_respawn_seconds,
				"position": _get_default_respawn_position(player)
			}
		RespawnMode.SELF_REVIVE:
			# THE SOULBIND STAND-UP: where you fell, three seconds later
			# -- or the zone spawn when the fall was sea/rock (a safe
			# place near). DEBIT BEFORE GRANT: the ticket leaves the bag
			# before the cycle schedules; a refused consume refuses the
			# respawn by name and the rider picks another rail.
			var soul_pos: Vector3 = _get_default_respawn_position(player)
			if selected.has("position") and selected["position"] is Vector3 \
					and (selected["position"] as Vector3) != Vector3.ZERO:
				soul_pos = selected["position"]
			if _spot_refuses_a_stand_up(soul_pos):
				soul_pos = _get_default_respawn_position(player)
			if not _consume_soulbind(player):
				GameLog.warn("RespawnService: %s's soulbind consume refused after gates; respawn denied" % player.display_name)
				_hold_refused(player, "soulbind ticket refused")
				return false
			respawn_data = {
				"respawn_time": SOULBIND_RESPAWN_DELAY,
				"position": soul_pos,
				"soulbind": true
			}
		_:
			# SELF_REVIVE / CONTESTED have no cycle yet: fall back to the
			# zone spawn point rather than crashing the executor.
			respawn_data = {
				"respawn_time": config.timed_respawn_seconds,
				"position": _get_default_respawn_position(player)
			}

	# Remember the resolved mode and position for the execution step
	# (_execute_pending_respawn reads these after the mode's delay).
	player._pending_respawn_mode_int = int(mode)
	if respawn_data.has("position") and respawn_data["position"] is Vector3:
		player._pending_respawn_position = respawn_data["position"]

	respawn_initiated.emit(player, mode, respawn_data)
	GameLog.info("RespawnService: %s initiating respawn in mode %s" % [player.display_name, RespawnMode.keys()[mode]])

	# Start the respawn
	_start_respawn(player, mode, respawn_data)
	return true

## A refused respawn cycle still keeps the body DOWN. The hold carries no
## delay: the revive, the death screen or the next choice decides when the
## hero stands back up. One door, so every refusal behaves the same way.
func _hold_refused(player, why: String) -> void:
	if player == null or not is_instance_valid(player):
		return
	var hc = player.get("health_component")
	if hc == null or not is_instance_valid(hc) or not hc.has_method("begin_service_respawn"):
		return
	if hc.has_method("is_dead") and not bool(hc.call("is_dead")):
		return
	hc.call("begin_service_respawn", 0.0)
	GameLog.info("RespawnService: holding %s dead (%s)" % [str(player.get("display_name")), why])


## Get available respawn modes for a player
func get_available_respawn_modes(player, zone_id: String = "") -> Array[RespawnMode]:
	var available: Array[RespawnMode] = []
	var config := _get_zone_config(zone_id)

	# Timed - always available
	available.append(RespawnMode.TIMED)

	# Ankh - if the player has bound one, OR if any ankh exists in the
	# world (the nearest-ankh death law: death asks "saved ankh or the
	# closest one"). The zone config flag is ankh_required ("must bind
	# an ankh to respawn here"), which GATES nothing about offering the
	# bound-ankh mode; an empty bound id
	# simply means the mode is unavailable. (Previously the flag
	# INVERTED the check, hiding the ANKH option exactly when the player
	# HAD bound an ankh.)
	#
	# AN ANKH IS A PLACE ON THE GLOBE. A body that dies in a dungeon room and
	# takes one is moved off the room's own floor with the room's planar frame
	# still on: measured live (round 134), the hero came back at y -337.98
	# over the village and fell, 318 m from the room. A room death therefore
	# has NO ankh to take. Its floor is the answer (TIMED, the room's own
	# landing point), so the ankh is not offered and the priority below picks
	# TIMED.
	if _room_of(player) == "":
		if "respawn_ankh_id" in player and player.respawn_ankh_id != "":
			var ankh := _get_ankh_by_id(player.respawn_ankh_id)
			if ankh != null:
				available.append(RespawnMode.ANKH)
		elif _get_nearest_ankh(player) != null:
			available.append(RespawnMode.ANKH)

	# Gateway - if in zone with gateways
	if not config.gateway_ids.is_empty():
		available.append(RespawnMode.GATEWAY)

	# Safe zone - always for arena/pvp
	if config.safe_zone_ankh_id != "":
		available.append(RespawnMode.SAFE_ZONE)

	# Arena team respawn
	if config.arena_mode:
		available.append(RespawnMode.ARENA_TEAM)

	# Revive - check for nearby healers
	var healers := _get_nearby_potential_healers(player)
	if not healers.is_empty():
		available.append(RespawnMode.REVIVE)

	# Soulbinder (self): a ticket in the bag offers the death-spot
	# stand-up. The free rails (timed/near_corpse) stay untouched and
	# free; the ticket buys the INSTANT leg, sea-safe (see
	# initiate_respawn's SELF_REVIVE arm).
	if soulbind_count(player) > 0:
		available.append(RespawnMode.SELF_REVIVE)

	return available

## Start a revival attempt (healer initiates)
func start_revival(healer, target, context: String = "") -> bool:
	if context == "":
		context = _current_context

	# Check if healer can revive others in this context. The clergy leg
	# keeps its free path; a holder of a Soulbinder's Ticket may pay a
	# LIFELINE through the gate instead (consumed at the book below, after
	# every other gate holds, so a ranged or abusive attempt spends
	# nothing).
	var lifeline := false
	if not can_revive_others(healer, context):
		if soulbind_count(healer) > 0:
			lifeline = true
			GameLog.info("RespawnService: %s offers a soulbind lifeline in %s (ticket paid at the book)" % [healer.display_name, context])
		else:
			GameLog.warn("RespawnService: %s cannot revive others in %s context" % [healer.display_name, context])
			return false

	# Check if target can be revived in this context
	if not can_be_revived(target, context):
		GameLog.warn("RespawnService: %s cannot be revived in %s context" % [target.display_name, context])
		return false

	# Check cooldown
	if _is_on_revival_cooldown(healer):
		return false

	# Check range
	var distance: float = healer.global_position.distance_to(target.global_position)
	if distance > REVIVE_RANGE:
		return false

	# Check target state
	if not target.health_component or not target.health_component.is_dead():
		return false

	# Check context-aware abuse detection
	if _check_revoke_abuse(healer, context):
		var config: ReviveAbuseConfig = _abuse_configs.get(context, ReviveAbuseConfig.new())
		# Apply karma penalty
		remove_karma(healer.entity_id, config.penalty, "Revive abuse in %s" % context)
		# Apply temporary cooldown
		_revive_cooldowns[healer.entity_id] = Time.get_ticks_msec() + (config.cooldown_minutes * 60000)

		# Send abuse warning notification
		if NotificationService:
			NotificationService.notify_revive_abuse_warning(healer.entity_id, context)
		# Frame-level toast: penalty applied, surfaces in the toast panel
		# alongside the legacy chat-log line. Dedupe on the context so the
		# same player spamming revives doesn't toast 100 times.
		_emit_lifecycle(
			healer.entity_id,
			NotifKind.RESPAWN_PENALTY_APPLIED,
			"Revive abuse: karma penalty applied (%s)" % context,
			"respawn_abuse:%s:%s" % [healer.entity_id, context],
			{"context": context, "penalty": config.penalty, "cooldown_minutes": config.cooldown_minutes}
		)

		GameLog.warn("RespawnService: Revive abuse detected for %s in %s context" % [healer.display_name, context])
		return false

	# Start revive. The lifeline pays HERE (DEBIT BEFORE GRANT): every
	# gate above has held, so the ticket buys this cast and nothing else.
	if lifeline:
		if not _consume_soulbind(healer):
			GameLog.warn("RespawnService: %s's soulbind lifeline consume refused after gates" % healer.display_name)
			return false
		GameLog.info("RespawnService: SOULBIND LIFELINE -- %s paid one ticket to stand %s up (%s context)" % [healer.display_name, target.display_name, context])
	_active_revives[target.entity_id] = {
		"healer": healer,
		"target": target,
		"start_time": Time.get_ticks_msec(),
		"cast_time": REVIVE_CAST_TIME,
		"context": context
	}

	revive_started.emit(target, healer)

	# Send notification to target
	if NotificationService:
		NotificationService.notify_revive_started(target.entity_id, healer.display_name)

	GameLog.info("RespawnService: %s starting revival on %s in %s" % [healer.display_name, target.display_name, context])

	return true

## Check if a player is currently being revived
func is_being_revived(entity_id: String) -> bool:
	return _active_revives.has(entity_id)

## Get revive progress for a player (0.0 to 1.0)
func get_revival_progress(entity_id: String) -> float:
	if not _active_revives.has(entity_id):
		return 0.0

	var revive_data: Dictionary = _active_revives[entity_id]
	var elapsed: float = (Time.get_ticks_msec() - revive_data["start_time"]) / 1000.0
	var cast_time: float = revive_data["cast_time"]

	return clamp(elapsed / cast_time, 0.0, 1.0)

## Complete a revival
func complete_revival(target_id: String) -> bool:
	if not _active_revives.has(target_id):
		return false

	var revive_data: Dictionary = _active_revives[target_id]
	var healer = revive_data["healer"]
	var target = revive_data["target"]
	var context: String = revive_data.get("context", _current_context)

	# Remove from active
	_active_revives.erase(target_id)

	# Set cooldown for healer
	_revive_cooldowns[healer.entity_id] = Time.get_ticks_msec()

	# Track revive count (context-aware)
	_increment_revoke_count(healer.entity_id, context)

	# Karma reward
	var karma_amount := REVIVE_KARMA_REWARD

	# Cross-faction bonus
	if healer.faction_id != target.faction_id:
		karma_amount += REVIVE_KARMA_PENALTY_CROSS_FACTION
		add_karma(healer.entity_id, karma_amount, "Cross-faction revival in %s" % context)
	else:
		add_karma(healer.entity_id, karma_amount, "Friendly revival in %s" % context)

	# Respawn target
	_do_respawn_at(target, healer.global_position, RespawnMode.REVIVE)

	revive_completed.emit(target, healer)

	# Send notifications
	if NotificationService:
		NotificationService.notify_revive_completed(target.entity_id, healer.display_name)
	# Frame-level toast: the player sees "revived by X" (not the generic
	# respawn message). Dedupe key combines target + healer so a fresh
	# revive from a different healer is a separate toast.
	_emit_lifecycle(
		target.entity_id,
		NotifKind.RESPAWNED,
		"Revived by %s" % healer.display_name,
		"revive:%s:%s" % [target.entity_id, healer.entity_id],
		{"healer_id": healer.entity_id, "context": context}
	)

	GameLog.info("RespawnService: %s revived %s in %s" % [healer.display_name, target.display_name, context])

	return true

## Interrupt a revival
func interrupt_revival(target_id: String, reason: String) -> void:
	if not _active_revives.has(target_id):
		return

	var revive_data: Dictionary = _active_revives[target_id]
	var healer = revive_data["healer"]
	var target = revive_data["target"]

	_active_revives.erase(target_id)

	# Send notification
	if NotificationService:
		NotificationService.notify_revive_failed(target.entity_id, reason)

	revive_interrupted.emit(target, healer, reason)
	# Frame-level toast: HIGH priority so it lands in the center-screen slot.
	_emit_lifecycle(
		target.entity_id,
		NotifKind.RESPAWN_FAILED,
		"Revival interrupted: %s" % reason,
		"revive_interrupted:%s:%s" % [target.entity_id, reason],
		{"healer_id": healer.entity_id, "reason": reason}
	)
	GameLog.info("RespawnService: Revival of %s interrupted by %s: %s" % [target.display_name, healer.display_name, reason])

## Cancel a revival
func cancel_revival(healer_id: String) -> void:
	for target_id in _active_revives.keys():
		var data: Dictionary = _active_revives[target_id]
		if data["healer"].entity_id == healer_id:
			var target = data["target"]
			var healer = data["healer"]
			_active_revives.erase(target_id)
			revive_interrupted.emit(target, healer, "Cancelled")
			# Frame-level toast (the cancelled-by-healer case). Without this,
			# a healer-initiated cancel would not surface in the toast panel.
			_emit_lifecycle(
				target.entity_id,
				NotifKind.RESPAWN_FAILED,
				"Revival cancelled by healer",
				"revive_cancelled:%s:%s" % [target.entity_id, healer.entity_id],
				{"healer_id": healer.entity_id, "reason": "Cancelled"}
			)
			break

## Internal: Start respawn
func _start_respawn(player, mode: RespawnMode, data: Dictionary) -> void:
	## RespawnService owns the player respawn cycle. Instead of writing
	## respawn intent into HealthComponent fields that nothing consumed,
	## hold the dead player (legacy timer suspended, corpse/UI active),
	## wait out the mode's delay, then execute the respawn with the
	## mode + position chosen in initiate_respawn().
	var delay: float = 0.0
	# GameConfig.Respawn.MAX_RESPAWN_TIME clamps pathological zone data.
	var max_delay: float = 300.0
	if GameConfig and "Respawn" in GameConfig and GameConfig.Respawn.MAX_RESPAWN_TIME > 0.0:
		max_delay = GameConfig.Respawn.MAX_RESPAWN_TIME
	delay = clampf(float(data["respawn_time"]), 0.0, max_delay)
	var hc = player.health_component
	if hc and hc.has_method("begin_service_respawn"):
		hc.begin_service_respawn(delay)
	if delay > 0.0:
		# One clock for every return (see core/services/respawn_clock.gd).
		# A boot with no clock must never leave a hero stuck at the corpse,
		# so it executes the return now and says why -- a named fallback, not
		# a silent default.
		var clock = get_node_or_null("/root/RespawnClock")
		if clock == null:
			GameLog.error("RespawnService: no RespawnClock -- executing the return now instead of waiting %.1fs" % delay)
			_execute_pending_respawn(player)
			return
		clock.schedule("player_death", delay, _execute_pending_respawn.bind(player))
	else:
		_execute_pending_respawn(player)


## Execute the pending service-driven respawn for `player`.
## The player may have quit mid-delay: SceneTreeTimers outlive nodes, so
## validate before touching anything.
func _execute_pending_respawn(player) -> void:
	if player == null or not is_instance_valid(player):
		return
	var hc = player.health_component
	if hc == null or not is_instance_valid(hc):
		return
	# A revive that completed while the timed respawn was pending wins
	# (HealthComponent is alive again; nothing to respawn).
	if not hc.is_dead():
		## respawn_canceled had listeners (respawn_ui_manager + the HUD)
		## and zero emitters: when a healer beat the timer, the death
		## screen kept its countdown until another event came along.
		## The pending UI cycle is now explicitly canceled.
		respawn_canceled.emit(player, "Revive completed first")
		return
	var position: Vector3 = _get_default_respawn_position(player)
	var mode: RespawnMode = _mode_of(player)
	var pending_pos = player.get("_pending_respawn_position")
	if pending_pos != null and pending_pos is Vector3:
		position = pending_pos
	_do_respawn_at(player, position, mode)


## Pull the player's UI respawn choice off the player (if any),
## consuming it. Returns {} when there was no choice.
func _consume_ui_choice(player) -> Dictionary:
	if "_pending_respawn_choice" in player and player._pending_respawn_choice is Dictionary:
		var chosen: Dictionary = player._pending_respawn_choice
		player._pending_respawn_choice = {}
		return chosen
	return {}


## Consume the UI choice and update the parked mode/position for an
## already-pending cycle (respawn UI picked an option after the death
## signal already started the default cycle).
func _apply_ui_choice(player) -> void:
	var selected: Dictionary = _consume_ui_choice(player)
	if selected.is_empty():
		return
	var available_modes := get_available_respawn_modes(player)
	var chosen_mode: RespawnMode = _mode_for_choice(selected)
	if not available_modes.has(chosen_mode):
		return
	var hc = player.health_component if "health_component" in player else null
	if hc and hc.has_method("death_hold_active"):
		# The cycle's clock is the SceneTreeTimer scheduled in _start_respawn;
		# it cannot be shortened, so schedule a replacement timer at the
		# reduced delay (the faster semantics the UI promises). Whichever
		# timer fires first executes; the later one no-ops because the
		# player is alive again by then (_execute_pending_respawn checks).
		var delay: float = hc._respawn_timer
		var shrunk := false
		if str(selected.get("mode", "")) in ["timed", "near_corpse"] \
				and selected.has("position"):
			var zone_seconds: float = 10.0
			var zone_id: String = ZoneManager.get_entity_zone_id(player) if ZoneManager else ""
			if zone_id != "":
				var zone_cfg: Dictionary = get_zone_config(zone_id)
				zone_seconds = float(zone_cfg.get("timed_respawn_seconds", 10.0))
			var reduced: float = minf(delay, zone_seconds * 0.5)
			shrunk = reduced < delay
			delay = reduced
		hc._respawn_timer = delay
		if shrunk:
			var clock = get_node_or_null("/root/RespawnClock")
			if clock != null:
				clock.schedule("player_death", delay, _execute_pending_respawn.bind(player))
	player._pending_respawn_mode_int = int(chosen_mode)
	# A zero position means "unset" (the generic timed option ships
	# Vector3.ZERO), not "respawn at origin": park only real positions
	# and let the executor fall back to the zone spawn point otherwise.
	if selected.has("position") and selected["position"] is Vector3 \
			and (selected["position"] as Vector3) != Vector3.ZERO:
		player._pending_respawn_position = selected["position"]


## Resolve the pending mode for a player between initiate and execute.
func _mode_of(player) -> RespawnMode:
	var raw = player.get("_pending_respawn_mode_int")
	if raw != null:
		var m: int = int(raw)
		if m >= 0 and m < RespawnMode.size():
			return m as RespawnMode
	return RespawnMode.TIMED


## Map a UI choice dictionary (mode string from respawn_ui.gd) to a
## RespawnMode. "near_corpse" has no dedicated mode: it resolves to
## TIMED with the choice's position (death spot) carried through the
## TIMED arm of initiate_respawn. Unknown strings resolve to TIMED;
## the availability check in initiate_respawn rejects invalid ones.
func _mode_for_choice(selected: Dictionary) -> RespawnMode:
	var m: String = str(selected.get("mode", ""))
	match m:
		"timed", "near_corpse":
			return RespawnMode.TIMED
		"nearest_ankh":
			return RespawnMode.ANKH
		"ankh":
			return RespawnMode.ANKH
		"revive":
			return RespawnMode.REVIVE
		"soulbind":
			return RespawnMode.SELF_REVIVE
		"gateway":
			return RespawnMode.GATEWAY
		"safe_zone":
			return RespawnMode.SAFE_ZONE
		"arena":
			return RespawnMode.ARENA_TEAM
		_:
			return RespawnMode.TIMED


## Internal: Execute respawn
func _do_respawn_at(player, position: Vector3, mode: RespawnMode) -> void:
	# Resolve the ankh BEFORE the body moves: the nearest-ankh law measures
	# from where the player fell, and service_respawn relocates them.
	var ankh: Ankh = null
	if mode == RespawnMode.ANKH:
		ankh = _respawn_ankh_for(player)
	# Clear pending state (single choke point for all respawn paths) so
	# the next death starts a fresh cycle instead of tripping the
	# "already pending" guard. player.set(null) removes dynamic props.
	player.set("_pending_respawn_mode_int", null)
	player.set("_pending_respawn_position", null)
	var hc = player.health_component if "health_component" in player else null
	if hc and hc.has_method("service_respawn"):
		# HealthComponent clears death state, restores health, moves the
		# entity, drops the corpse, and re-broadcasts the unified signals
		# (entity_spawned + player_respawned) so downstream listeners
		# (DeathFeatures invincibility, HUD, ZoneManager) fire once.
		hc.service_respawn(position, mode as int)
	else:
		# Duck-typed fallback for stubs without a real HealthComponent.
		player.global_position = position
		EventHub.entity_spawned.emit(player, null)
		EventHub.player_respawned.emit(player, position, mode)

	# The authored payload rides the SAME completion point every mode goes
	# through, so a timed death near a blessed ankh gets no blessing (the
	# ankh did not place the body) and an ankh death gets exactly the one
	# the ankh authored.
	if ankh != null and is_instance_valid(ankh):
		_apply_ankh_respawn_effects(player, ankh)

	# The zone's authored shield: every respawn that an ankh did NOT place
	# gets the zone's post-respawn protection. An ANKH death is governed by
	# the ankh's own payload above -- its blessing IS that mode's promise, so
	# the zone value neither stacks with it nor stands in for a neutral
	# ankh (the pinned "a neutral ankh grants no invincibility" law).
	# Before this read, `invincibility_duration` was authored, displayed and
	# written into respawn_data and reached no body at all.
	if mode != RespawnMode.ANKH:
		var room_id: String = _room_of(player)
		if room_id != "":
			# A ROOM'S GRACE IS THE ROOM'S OWN LAW (`instance_entry`, 10 s) -- the
			# same door the join calls. The generic shield below names
			# "respawn_shield", a reason `DeathFeatures.should_block_damage` does
			# not list, so it blocks nothing: measured in test_dungeon_seat P8e-2,
			# the hero came back on the room's landing and The Vault Warden slew
			# it again in the same second while both shields reported invincible.
			if ZoneManager != null and ZoneManager.has_method("grant_room_entry_shield"):
				ZoneManager.grant_room_entry_shield(player, room_id)
		else:
			var shield := _zone_shield_seconds(player)
			if shield > 0.0 and is_instance_valid(DeathFeatures) \
					and DeathFeatures.has_method("grant_invincibility"):
				DeathFeatures.grant_invincibility(
					str(player.entity_id), shield, "respawn_shield")

	respawn_completed.emit(player, position)
	# Frame-level toast. Dedupe key includes the mode so a player who cycles
	# modes (timed -> ankh) gets one toast per event, not one per spam.
	var mode_name: String = RespawnMode.keys()[mode] if mode >= 0 and mode < RespawnMode.size() else "unknown"
	_emit_lifecycle(
		player.entity_id,
		NotifKind.RESPAWNED,
		"You have respawned (%s)" % mode_name,
		"respawn:%s:%s" % [player.entity_id, mode_name],
		{"mode": mode, "position_x": position.x, "position_y": position.y, "position_z": position.z}
	)

## Internal: Get zone config
func _get_zone_config(zone_id: String) -> ZoneRespawnConfig:
	# A ROOM IS ANSWERED BY ITS BASE ZONE'S RECORD. A room id (`instance_0`) is
	# not a zone record, so `DataService.get_zone` warned "Zone not found" on
	# every death in a room and the authored `respawn_timer` was never read.
	if zone_id != "" and ZoneManager != null and ZoneManager.is_room_id(zone_id):
		var room: Dictionary = ZoneManager.resolve_zone_or_room(zone_id)
		var base: String = str(room.get("base_zone_id", ""))
		if base != "":
			zone_id = base
	if not _zone_configs.has(zone_id):
		var config := ZoneRespawnConfig.new()
		# ZoneData.respawn_timer is authored per zone. Without this read the
		# config kept the class default (10 s), so a designer's value did
		# nothing and the only way to change the delay was a code edit.
		if zone_id != "" and DataService != null:
			var zone = DataService.get_zone(zone_id)
			if zone != null:
				config.timed_respawn_seconds = zone.respawn_timer
		_zone_configs[zone_id] = config
	return _zone_configs[zone_id]


## THE DUNGEON ROOM a body is tracked in, or "" when it is not in one. ONE read
## of "is this body in a room": the landing ask, the ankh refusal and the
## room's own respawn answer all ask here, so the three can never disagree.
func _room_of(player) -> String:
	if player == null or not is_instance_valid(player) or ZoneManager == null:
		return ""
	if not ("entity_id" in player):
		return ""
	var zone_id: String = str(ZoneManager.get_entity_zone_id(player))
	if zone_id == "" or not ZoneManager.is_room_id(zone_id):
		return ""
	var room: Dictionary = ZoneManager.resolve_zone_or_room(zone_id)
	if str(room.get("kind", "")) != "room" or str(room.get("refusal", "")) != "":
		return ""
	return zone_id

## The zone's authored post-respawn shield, in seconds. The zone config's
## 5.0 default is the documented fallback when a zone authors nothing --
## `configure_zone()` is how a designer (or a test) moves it, so one value
## serves every respawn mode through this single door.
func _zone_shield_seconds(player) -> float:
	var zone_id: String = ""
	if ZoneManager != null and player != null and "entity_id" in player:
		zone_id = ZoneManager.get_entity_zone_id(player)
	return maxf(0.0, float(get_zone_config(zone_id).get("invincibility_duration", 5.0)))


## Set the timed respawn delay for a zone (seconds). The value seeds from
## ZoneData.respawn_timer; this is the runtime override (a GM tuning a zone,
## or a driver that must not wait out the authored delay).
func set_zone_timed_respawn(zone_id: String, seconds: float) -> void:
	_get_zone_config(zone_id).timed_respawn_seconds = maxf(0.0, seconds)

## Get zone respawn config (public accessor)
func get_zone_config(zone_id: String) -> Dictionary:
	var config := _get_zone_config(zone_id)
	return {
		"default_mode": config.default_mode,
		"timed_respawn_seconds": config.timed_respawn_seconds,
		"ankh_required": config.ankh_required,
		"arena_mode": config.arena_mode,
		"max_arena_respawns_per_team": config.max_arena_respawns_per_team,
		"contested_respawn": config.contested_respawn,
		"safe_zone_ankh_id": config.safe_zone_ankh_id,
		"invincibility_duration": config.invincibility_duration,
		"gateway_ids": config.gateway_ids
	}

## The ankh a death resolves to right now: the saved one, or the nearest
## when the player never bound one (or explicitly chose "nearest_ankh").
## ONE law, read by the ANKH arm and by the executor.
func _respawn_ankh_for(player, selected: Dictionary = {}) -> Ankh:
	var ankh := _get_bound_ankh(player)
	if ankh == null or str(selected.get("mode", "")) == "nearest_ankh":
		var nearest: Ankh = _get_nearest_ankh(player)
		if nearest != null:
			ankh = nearest
	return ankh


## Apply the placed ankh's authored post-respawn payload. The cost
## modifier is deliberately absent here: it belongs where the cost is
## computed (DeathFeatures reads the bound ankh's public record).
func _apply_ankh_respawn_effects(player, ankh: Ankh) -> void:
	if player == null or not is_instance_valid(player):
		return
	if ankh.blessed_duration > 0.0 and is_instance_valid(DeathFeatures):
		if DeathFeatures.has_method("grant_invincibility"):
			DeathFeatures.grant_invincibility(
				str(player.entity_id), ankh.blessed_duration, "ankh_blessing")
	if ankh.debuffs_on_respawn.is_empty():
		return
	if not player.has_method("apply_status_effect"):
		GameLog.warn("RespawnService: ankh %s authors debuffs but %s cannot take one" % [
			ankh.ankh_id, player.display_name])
		return
	for effect_id in ankh.debuffs_on_respawn:
		var eid := str(effect_id)
		if eid.is_empty():
			continue
		var fx := StatusEffectFactory.from_id(eid, 0.0)
		if fx == null:
			GameLog.warn("RespawnService: ankh %s authors unknown debuff '%s'" % [ankh.ankh_id, eid])
			continue
		player.apply_status_effect(fx)


## Internal: Get player's bound ankh
func _get_bound_ankh(player) -> Ankh:
	if player == null or not ("respawn_ankh_id" in player) or player.respawn_ankh_id == "":
		return null
	return _get_ankh_by_id(player.respawn_ankh_id)


## The closest ankh to a dead player, rescuing them from the running
## world (group "ankhs"). Used by both the UI option ("Nearest Ankh")
## and the ANKHR arm's fallback when the player never bound one.
func _get_nearest_ankh(player) -> Ankh:
	if player == null or not is_instance_valid(player) or not is_inside_tree():
		return null
	var nearest: Ankh = null
	var nearest_dist := INF
	for ankh in get_tree().get_nodes_in_group("ankhs"):
		if ankh == null or not is_instance_valid(ankh):
			continue
		var dist: float = ankh.global_position.distance_to(player.global_position)
		if dist < nearest_dist:
			nearest_dist = dist
			nearest = ankh
	return nearest

## Get the nearest ankh's info for the death-screen "Nearest Ankh"
## option (public). Empty dict = no ankh exists / player missing.
func get_nearest_ankh_info(player) -> Dictionary:
	var ankh := _get_nearest_ankh(player)
	if ankh == null or not is_instance_valid(ankh):
		return {}
	return {
		"ankh_id": ankh.ankh_id,
		"display_name": ankh.display_name,
		"zone_id": ankh.zone_id,
		"position": ankh.global_position,
		"respawn_time_modifier": ankh.respawn_time_modifier,
	}

## Get player's bound ankh info (public)
func get_bound_ankh(player) -> Dictionary:
	var ankh := _get_bound_ankh(player)
	if not ankh:
		return {}
	return {
		"ankh_id": ankh.ankh_id,
		"display_name": ankh.display_name,
		"ankh_type": ankh.ankh_type,
		"zone_id": ankh.zone_id,
		"position": {
			"x": ankh.global_position.x,
			"y": ankh.global_position.y,
			"z": ankh.global_position.z
		},
		"respawn_time_modifier": ankh.respawn_time_modifier,
		"respawn_cost_modifier": ankh.respawn_cost_modifier,
		"blessed_duration": ankh.blessed_duration
	}

## Internal: Get ankh by ID
func _get_ankh_by_id(ankh_id: String) -> Ankh:
	var ankhs := get_tree().get_nodes_in_group("ankhs")
	for ankh in ankhs:
		if ankh.ankh_id == ankh_id:
			return ankh
	return null

## Internal: Get default respawn position
func _get_default_respawn_position(player) -> Vector3:
	# A ROOM IS CHECKED BEFORE THE GLOBE. A dungeon hero keeps the globe player
	# script, so `planet_up()` exists and the branch below answered the globe
	# shell: a death in a room respawned on the meadow ABOVE it. The room's own
	# answer is the floor every other door stands a body on, stepped one mark
	# clear of the boss that holds the seat (the join door's own landing law).
	var room_id: String = _room_of(player)
	if room_id != "":
		var ins = get_node_or_null("/root/InstanceService")
		if ins != null and ins.has_method("dungeon_landing_point"):
			var landing: Vector3 = ins.dungeon_landing_point(room_id)
			if not landing.is_zero_approx():
				return landing
		return ZoneManager.resolve_zone_or_room(room_id).get("seat", Vector3.ZERO)
	# GLOBE (play-test round 7, item 4): planar zone coords are
	# meaningless on a spherical world -- a Vector3 from a zone .tres
	# decodes to a point that is almost never ON the shell (arbitrary
	# ocean or deep inside the planet). Respawn ON the walk surface at
	# the body's own direction instead: the exact resting law
	# globe_player uses for its radial snap (radius + ground offset +
	# skin + terrain lift), so the body is already glued where its own
	# snap law wants it the frame after respawn. No retired streamer, no seed,
	# no scene coupling needed. Dry-land deaths respawn dry; the boot
	# spawn sea guard in globe_world keeps the plaza case honest.
	if player != null and player.has_method("planet_up"):
		var up: Vector3 = player.planet_up()
		# Seat on the BASE shell, not on a pre-computed lift. The lift is
		# the streamed walk law, and a streamed law is not safe to sample
		# ahead of the teleport: at the 100 m bench the same direction read
		# +79.1 m when this line sampled it and -6.3 m a moment later, so
		# the old `radius + ground_offset + SKIN + lift(death_pos)` put the
		# body 79 m in the air and dropped it in (test_respawn_live, #232).
		# The body's own radial snap is the ONE seat law -- it runs every
		# physics frame and is what keeps a walking body on the surface, so
		# respawn hands it a point on the shell and lets it seat the body
		# where the walk surface actually is. No second copy of the lift
		# math, and no dependence on which patches happened to be streamed
		# when the death fired.
		var rest_r: float = player.planet_radius + player.ground_offset + player.SKIN
		return player.planet_center + up * rest_r
	# Get zone spawn point from ZoneManager
	if ZoneManager:
		var zone := ZoneManager.get_entity_zone(player)
		if zone:
			return zone.get_respawn_position()
	# Fallback to zone center
	var zone_id := ZoneManager.get_entity_zone_id(player)
	if zone_id != "":
		var zone := ZoneManager.get_zone(zone_id)
		if zone:
			return zone.get_respawn_position()
	# Ultimate fallback
	return Vector3(0, 0, 0)

## Internal: Check revive cooldown
func _is_on_revival_cooldown(healer) -> bool:
	if not _revive_cooldowns.has(healer.entity_id):
		return false
	var last_revoke_ms: int = _revive_cooldowns[healer.entity_id]
	var elapsed: float = Time.get_ticks_msec() - last_revoke_ms
	return elapsed < (REVIVE_COOLDOWN * 1000)

## Internal: Check revive abuse
## Check if healer is abusing revives in current context
func _check_revoke_abuse(healer, context: String = "") -> bool:
	if context == "":
		context = _current_context

	var config: ReviveAbuseConfig = _abuse_configs.get(context)
	if config == null:
		config = ReviveAbuseConfig.new()

	_cleanup_old_revoke_counts(context)

	var counts: Dictionary = _revive_counts.get(healer.entity_id, {})
	var context_count: int = counts.get(context, 0)

	return context_count >= config.revives_per_hour

## Increment revive count for context
func _increment_revoke_count(entity_id: String, context: String = "") -> void:
	if context == "":
		context = _current_context

	if not _revive_counts.has(entity_id):
		_revive_counts[entity_id] = {}

	var counts: Dictionary = _revive_counts[entity_id]
	if not counts.has(context):
		counts[context] = []

	var context_times: Array = counts[context]
	context_times.append(Time.get_unix_time_from_system())
	counts[context] = context_times

## Cleanup old counts for context
func _cleanup_old_revoke_counts(context: String) -> void:
	var now := Time.get_unix_time_from_system()
	var config: ReviveAbuseConfig = _abuse_configs.get(context, ReviveAbuseConfig.new())
	var window_seconds := config.window_hours * 3600
	var cutoff := now - window_seconds

	for entity_id in _revive_counts:
		var counts: Dictionary = _revive_counts[entity_id]
		if counts.has(context):
			var context_times: Array = counts[context]
			context_times = context_times.filter(func(t): return t > cutoff)
			counts[context] = context_times

## Set current context (called when entering zone)
func set_context(context: String) -> void:
	_current_context = context
	GameLog.info("RespawnService: Context set to %s" % context)

## Get current context
func get_context() -> String:
	return _current_context

## Check if entity can revive others in current context
func can_revive_others(entity, context: String = "") -> bool:
	if context == "":
		context = _current_context

	var config: ReviveAbilityConfig = _ability_configs.get(context)
	if config == null:
		return true  # Default allow

	return config.can_revive_others

## Check if entity can be revived in current context
func can_be_revived(entity, context: String = "") -> bool:
	if context == "":
		context = _current_context

	var config: ReviveAbilityConfig = _ability_configs.get(context)
	if config == null:
		return true  # Default allow

	return config.can_be_revived

## Check if entity can self-revive in current context
func can_self_revive(entity, context: String = "") -> bool:
	if context == "":
		context = _current_context

	var config: ReviveAbilityConfig = _ability_configs.get(context)
	if config == null or not config.self_revive_available:
		return false

	# Check cooldown
	var last_time: float = _self_revive_timestamps.get(entity.entity_id, 0)
	var cooldown_seconds := config.self_revive_cooldown_hours * 3600
	var now := Time.get_unix_time_from_system()

	return (now - last_time) >= cooldown_seconds

## Use self-revive
func use_self_revive(entity) -> bool:
	if not can_self_revive(entity):
		return false

	_self_revive_timestamps[entity.entity_id] = Time.get_unix_time_from_system()
	return true

## Get revive ability info for context
func get_revive_ability_info(context: String = "") -> Dictionary:
	if context == "":
		context = _current_context

	var ability: ReviveAbilityConfig = _ability_configs.get(context, ReviveAbilityConfig.new())
	var abuse: ReviveAbuseConfig = _abuse_configs.get(context, ReviveAbuseConfig.new())

	return {
		"context": context,
		"can_revive_others": ability.can_revive_others,
		"can_be_revived": ability.can_be_revived,
		"revive_limit_per_hour": ability.revive_limit_per_hour,
		"self_revive_available": ability.self_revive_available,
		"self_revive_cooldown_hours": ability.self_revive_cooldown_hours,
		"abuse_threshold_per_hour": abuse.revives_per_hour,
		"abuse_penalty": abuse.penalty
	}

## Internal: Get nearby healers (shared interest helper, round 10:
## one "nearby" law -- all entity types, controller-filtered here).
func _get_nearby_potential_healers(player) -> Array:
	var nearby: Array = []
	var Interest = load("res://core/services/entity_interest.gd")
	var entities: Array = Interest.query_all(player.global_position, REVIVE_RANGE, [player])
	for entity in entities:
		# Interest returns every nearby entity, NPCs included, and an NPC has no
		# health_component: reading it directly threw and aborted the whole
		# respawn flow (get_available_respawn_modes -> respawn UI) on any player
		# death near an NPC. Duck-type the property before touching it.
		if not ("health_component" in entity) or entity.health_component == null:
			continue
		if not entity.health_component.is_dead():
			# "Is this a player" is the CLASS law the death path already uses
			# (health_component.gd:266 `entity is PlayerBase`), not a
			# `controller_type` read: a PlayerBase is a CharacterBody3D and has no
			# such property, so the direct read threw and aborted the whole
			# respawn flow on any player death near another player -- the same
			# defect class as the health_component read above.
			if entity is PlayerBase:
				nearby.append(entity)
	return nearby

## Internal: Get arena team
func _get_arena_team(player) -> int:
	var party := PartyService.get_player_party(player.entity_id)
	if not party.is_empty() and party.has("id"):
		return party["id"].hash() % 2  # Split party into teams
	return player.team_id

## Internal: Get team respawns remaining
func _get_team_respawns(player, config: ZoneRespawnConfig) -> int:
	var team := _get_arena_team(player)
	if not _team_respawn_counts.has(team):
		_team_respawn_counts[team] = config.max_arena_respawns_per_team
	return _team_respawn_counts[team]

## Internal: Get nearest gateway
func _get_nearest_gateway(player: Entity, gateway_ids: Array[String]) -> String:
	if gateway_ids.is_empty():
		return ""
	var nearest_id: String = gateway_ids[0]
	var nearest_dist: float = INF
	var player_pos: Vector3 = player.global_position
	for gateway_id in gateway_ids:
		if _gateway_positions.has(gateway_id):
			var gateway_pos: Vector3 = _gateway_positions[gateway_id]
			var dist: float = player_pos.distance_to(gateway_pos)
			if dist < nearest_dist:
				nearest_dist = dist
				nearest_id = gateway_id
	return nearest_id
## Internal: Get safe zone position
func _get_safe_zone_position(player, safe_zone_ankh_id: String) -> Vector3:
	var ankh := _get_ankh_by_id(safe_zone_ankh_id)
	if ankh:
		return ankh.global_position
	return player.global_position

## Process revival timers (call from _process)
func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	var to_remove: Array[String] = []

	for target_id in _active_revives.keys():
		var data: Dictionary = _active_revives[target_id]
		var elapsed: float = now - data["start_time"]

		# Check if healer moved too far
		var healer = data["healer"]
		var target = data["target"]
		var distance: float = healer.global_position.distance_to(target.global_position)

		if distance > REVIVE_RANGE:
			interrupt_revival(target_id, "Healer moved out of range")
			to_remove.append(target_id)
			continue

		# Check if complete
		if elapsed >= data["cast_time"] * 1000:
			complete_revival(target_id)
			to_remove.append(target_id)

	for target_id in to_remove:
		_active_revives.erase(target_id)

## Configure a zone's respawn settings
func configure_zone(zone_id: String, config: Dictionary) -> void:
	var zone_config := _get_zone_config(zone_id)

	if config.has("default_mode"):
		zone_config.default_mode = config["default_mode"]
	if config.has("timed_respawn_seconds"):
		zone_config.timed_respawn_seconds = config["timed_respawn_seconds"]
	if config.has("ankh_required"):
		zone_config.ankh_required = config["ankh_required"]
	if config.has("arena_mode"):
		zone_config.arena_mode = config["arena_mode"]
	if config.has("max_arena_respawns_per_team"):
		zone_config.max_arena_respawns_per_team = config["max_arena_respawns_per_team"]
	if config.has("contested_respawn"):
		zone_config.contested_respawn = config["contested_respawn"]
	if config.has("safe_zone_ankh_id"):
		zone_config.safe_zone_ankh_id = config["safe_zone_ankh_id"]
	if config.has("invincibility_duration"):
		zone_config.invincibility_duration = config["invincibility_duration"]
	if config.has("gateway_ids"):
		zone_config.gateway_ids = config["gateway_ids"]

## == Persistence ============================================================

## The ONE door to this service's rows. Every reader and writer goes through
## it, so a row can never be written into a different book than it is read from.
func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

func _load_state() -> void:
	var store := _store()
	_karma = {}
	_revive_counts = {}
	var keys: Array = store.all_keys()
	var karma_keys: Array = []
	var revive_keys: Array = []
	for key in keys:
		if key.begins_with(_kv_prefix + "karma:"):
			karma_keys.append(key)
		elif key.begins_with(_kv_prefix + "revives:"):
			revive_keys.append(key)

	if not karma_keys.is_empty():
		var karma_results: Dictionary = store.get_many(karma_keys)
		for key in karma_keys:
			var entity_id = key.substr(_kv_prefix.length() + 6)
			_karma[entity_id] = int(karma_results.get(key, {}).get("karma", 0))

	if not revive_keys.is_empty():
		var revive_results: Dictionary = store.get_many(revive_keys)
		for key in revive_keys:
			var entity_id = key.substr(_kv_prefix.length() + 8)
			_revive_counts[entity_id] = revive_results.get(key, {})

func _persist_karma(entity_id: String) -> void:
	var store := _store()
	if _karma.has(entity_id):
		store.set_kv(_kv_prefix + "karma:" + entity_id, {"karma": _karma[entity_id]})
	else:
		store.erase(_kv_prefix + "karma:" + entity_id)


func persist_all() -> void:
	var store := _store()
	var entries: Dictionary = {}
	for entity_id in _karma.keys():
		entries[_kv_prefix + "karma:" + entity_id] = {"karma": _karma[entity_id]}
	for entity_id in _revive_counts.keys():
		entries[_kv_prefix + "revives:" + entity_id] = _revive_counts[entity_id]
	if not entries.is_empty():
		store.set_batch(entries)
