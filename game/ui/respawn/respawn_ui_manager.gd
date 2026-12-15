## RespawnUIManager - Manages the death/respawn UI
## Coordinates between HealthComponent death and RespawnService options.
##
## Division of labor: RespawnService listens for EventHub.player_died and
## drives the respawn cycle itself (it holds the dead player, waits out
## the zone's delay, then executes). This manager is display-only: it
## shows the option screen on death, forwards the player's validated
## choice back into initiate_respawn(), and closes the screen when the
## service's respawn_completed signal fires.
extends Node

var _ui = null
var _current_player = null
var _pending_respawn: Dictionary = {}

func _ready() -> void:
	# ONE death screen per player. hud_layer._install_respawn_ui builds its own
	# display-only copy of this manager beside the autoload, so a death used to
	# instantiate TWO full-screen respawn panels on top of each other. The first
	# manager in the tree wins; a later one stands down by name instead of
	# connecting a second set of handlers.
	if _another_manager_exists():
		GameLog.info("RespawnUIManager: standing down -- another manager is already in the tree")
		return
	# Listen for player death events specifically
	if EventHub:
		EventHub.player_died.connect(_on_player_died)
	# Close the respawn UI when respawn actually completes.
	# RespawnService may not be ready yet (autoload ordering), so guard
	# it -- accessing .respawn_completed on a null instance crashes.
	if RespawnService:
		RespawnService.respawn_completed.connect(_on_respawn_completed)
		RespawnService.respawn_canceled.connect(_on_respawn_canceled)
		RespawnService.revive_completed.connect(_on_respawn_completed)
	GameLog.info("RespawnUIManager: Initialized")

## True when another node in the tree runs this same script and got here
## first (the HUD's copy beside the autoload).
func _another_manager_exists() -> bool:
	if not is_inside_tree():
		return false
	var mine: Script = get_script()
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node != self and node.get_script() == mine:
			return true
		for child in node.get_children():
			stack.append(child)
	return false

func _on_player_died(entity, killer) -> void:
	if entity == null or not is_instance_valid(entity):
		return
	_show_respawn_ui(entity)

func _show_respawn_ui(player) -> void:
	_current_player = player

	# Create/instantiate UI if needed
	if not _ui:
		var scene = load("res://ui/respawn/respawn_ui.tscn")
		if scene:
			_ui = scene.instantiate()
			get_tree().root.add_child(_ui)
			_ui.respawn_selected.connect(_on_respawn_selected)
			_ui.respawn_skipped.connect(_on_respawn_skip_requested)

	if not _ui:
		# UI not available: fall through to the service's default cycle
		# (Revive > Ankh > Timed). The service already parked this death
		# via its own player_died handler.
		return

	# Get available respawn options from RespawnService
	var options = _get_respawn_options(player)

	# Store pending respawn for later
	_pending_respawn = {"player": player, "options": options}

	# Show the UI with config-based settings
	_ui.auto_show_delay = GameConfig.Respawn.RESPAWN_UI_DELAY
	_ui.auto_respawn_timeout = GameConfig.Respawn.AUTO_RESPAWN_TIMEOUT
	_ui.show_respawn_options(options)

func _get_respawn_options(player) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	# Same resolver the service uses to pick the cycle. Reading
	# player.current_zone here built a SECOND zone config whenever the two
	# disagreed, so the panel could show a delay the service never honours.
	var zone_id: String = ZoneManager.get_entity_zone_id(player) if ZoneManager else ""
	if zone_id == "" and "current_zone" in player:
		zone_id = player.current_zone

	# Check what respawn modes are available
	var available_modes = RespawnService.get_available_respawn_modes(player, zone_id)
	var zone_config = RespawnService.get_zone_config(zone_id)

	for mode in available_modes:
		match mode:
			RespawnService.RespawnMode.ANKH:
				var ankh_data = RespawnService.get_bound_ankh(player)
				var in_room: bool = ZoneManager != null and ZoneManager.has_method("is_body_in_room") \
					and bool(ZoneManager.is_body_in_room(player))
				if not in_room and not ankh_data.is_empty():
					options.append({
						"mode": "ankh",
						"name": ankh_data.get("display_name", "Ankh"),
						"ankh_id": ankh_data.get("ankh_id", ""),
						"position": ankh_data.get("position", {}),
						"respawn_modifier": ankh_data.get("respawn_time_modifier", 1.0)
					})
			RespawnService.RespawnMode.TIMED:
				options.append({
					"mode": "timed",
					"time": zone_config.get("timed_respawn_seconds", 30.0),
					"position": Vector3.ZERO
				})
			RespawnService.RespawnMode.GATEWAY:
				options.append({
					"mode": "gateway",
					"name": "Zone Gateway",
					"gateway_ids": zone_config.get("gateway_ids", [])
				})
			RespawnService.RespawnMode.SAFE_ZONE:
				options.append({
					"mode": "safe_zone",
					"name": "Arena Safe Zone",
					"invincibility": zone_config.get("invincibility_duration", 0.0)
				})
			RespawnService.RespawnMode.ARENA_TEAM:
				options.append({
					"mode": "arena",
					"name": "Team Respawn",
					"max_respawns": zone_config.get("max_arena_respawns_per_team", 5)
				})

	# Add corpse option if corpse exists: respawn at the death spot with
	# the zone's timed delay (half of it, matching the old faster-corpse
	# semantics, enforced by the service's delay clamp). A dedicated mode
	# string: the plain "timed" option also uses mode "timed", and the
	# first match would shadow the corpse's death-spot position forever.
	if player.health_component and player.health_component._corpse:
		options.append({
			"mode": "near_corpse",
			"name": "Near Corpse (Faster)",
			"position": player.global_position
		})

	# Soulbinder (premium permit): when the service offers SELF_REVIVE
	# (a ticket rides in the bag), the death spot stands up instantly --
	# or the zone spawn when the fall was sea/rock. The row shows the
	# rider's own held count; the server re-validates and consumes the
	# ticket at initiate, so a stale UI signal stays free.
	if RespawnService.RespawnMode.SELF_REVIVE in available_modes:
		options.append({
			"mode": "soulbind",
			"name": "Soulbind at the Fall (Ticket x%d)" % RespawnService.soulbind_count(player),
			"position": player.global_position
		})

	# A ROOM HAS NO ANKH. An ankh stands in the world; the room's respawn is
	# its own timed cycle. Measured live (round 136): the death screen in
	# Gloamwood offered `[NEAREST ANKH] Village Ankh`, which would have left
	# the room. The service's room arm still answers TIMED, so only the ankh
	# rows go; the world control keeps its nearest-ankh row.
	var in_room: bool = ZoneManager != null and ZoneManager.has_method("is_body_in_room") \
		and bool(ZoneManager.is_body_in_room(player))
	# Nearest-ankh death law: offer the closest ankh whenever one
	# exists in the world (even with no saved bind). The service
	# translates this option onto the ANKH arm.
	if not in_room and RespawnService.has_method("get_nearest_ankh_info"):
		var near_info: Dictionary = RespawnService.call("get_nearest_ankh_info", player)
		if not near_info.is_empty():
			options.append({
				"mode": "nearest_ankh",
				"name": near_info.get("display_name", "Nearest Ankh"),
				"position": near_info.get("position", Vector3.ZERO),
			})

	return options

## UI picked an option: validate it against the options actually offered,
## park the choice on the player, and let RespawnService initiate the
## cycle. The player stays dead (death screen up) until the service's
## respawn_completed signal closes it. A stale or forged UI signal must
## not select an unavailable mode.
func _on_respawn_selected(mode: String, location_data: Dictionary) -> void:
	if not _pending_respawn.has("player"):
		return

	var player = _pending_respawn["player"]

	var valid := false
	var chosen: Dictionary = location_data if location_data is Dictionary else {}
	for option in _pending_respawn.get("options", []):
		if option is Dictionary and option.get("mode", "") == mode:
			valid = true
			chosen = option
			break
	if not valid:
		GameLog.warn("RespawnUIManager: rejected invalid respawn mode '%s'" % mode)
		return

	# Park the choice BEFORE the call (the service consumes it inside), and
	# keep the screen when the service refuses: a refused initiate (a revive
	# already in progress, no mode available) used to leave the player dead
	# with the death screen gone and no way back.
	player._pending_respawn_choice = chosen
	if not bool(RespawnService.initiate_respawn(player)):
		GameLog.warn("RespawnUIManager: respawn '%s' refused; keeping the death screen up" % mode)
		_reshow()
		return
	_pending_respawn = {}

## Player closed the death screen without choosing: fall through to the
## zone's default respawn cycle (priority Revive > Ankh > Timed).
func _on_respawn_skip_requested() -> void:
	if not _pending_respawn.has("player"):
		return
	var player = _pending_respawn["player"]
	if not bool(RespawnService.initiate_respawn(player)):
		GameLog.warn("RespawnUIManager: skipped respawn refused; keeping the death screen up")
		_reshow()
		return
	_pending_respawn = {}

## Put the same options back on the screen after a refused return.
func _reshow() -> void:
	if _ui == null or not is_instance_valid(_ui):
		return
	var opts: Array[Dictionary] = []
	for option in _pending_respawn.get("options", []):
		if option is Dictionary:
			opts.append(option)
	_ui.show_respawn_options(opts)

func _on_respawn_completed(player, _position) -> void:
	_pending_respawn = {}
	_hide_ui()

func _on_respawn_canceled(player, _reason: String) -> void:
	_pending_respawn = {}
	_hide_ui()

func _hide_ui() -> void:
	if _ui and is_instance_valid(_ui):
		# A hide also drops a delayed show that has not landed yet.
		if _ui.has_method("cancel_pending_show"):
			_ui.call("cancel_pending_show")
		_ui._hide()
