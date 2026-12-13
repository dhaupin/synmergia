## HudServices - Wires HUD social panels and admin tools to their
## respective backend services. Bridges MenuManager (which owns the
## panels) with PartyService, GuildService, FriendsService, etc.
##
## The MenuManager creates panels but doesn't bind them to data. This
## node is the place where every "open X panel -> load from Y service"
## translation happens.
extends Node

var _hud: CanvasLayer
var _mm: Node  # MenuManager

## Cached panel references.
var _inventory: Node
var _character: Node
var _friends: Node
var _party: Node
var _guild: Node
var _trade: Node
var _quest: Node
var _chat: Node
var _admin_toolbar: Node

## Active state.
var _character_data: Resource = null
var _minimap: Node

## Cached service references (resolved in _connect_services).
var _party_svc: Node
var _guild_svc: Node
var _friends_svc: Node
var _trade_svc: Node
var _quest_svc: Node
var _skill_svc: Node
var _inv_svc: Node
var _xfer_svc: Node
var _qos: Node
var _blacksmith_svc: Node
var _loot_svc: Node
var _faction_svc: Node
var _chat_svc: Node
var _respawn_svc: Node
var _vault_svc: Node
var _entity_svc: Node
var _notif: Node
var _ach: Node
var _follow_svc: Node
var _waypoint_svc: Node


func bind(hud: CanvasLayer) -> void:
	_hud = hud
	_resolve_panels()
	_connect_services()
	_refresh_from_game_manager()


func _resolve_panels() -> void:
	if not _hud:
		return
	# MenuManager is itself a child; its child panels are accessed via
	# its API (get_panel) or directly by name.
	_mm = _hud.get_node_or_null("MenuManager")
	# Many panels are added to the HudLayer directly (we don't want to
	# duplicate them under MenuManager). We also probe MenuManager.
	_inventory = _find_panel(["InventoryUI", "Inventory"])
	_character = _find_panel(["CharacterPanel", "CharacterUI", "CharacterStatsUI"])
	_friends = _find_panel(["FriendsListUI", "FriendsUI", "FriendsList"])
	_party = _find_panel(["PartyUI"])
	_guild = _find_panel(["GuildUI"])
	_trade = _find_panel(["TradeUI"])
	_quest = _find_panel(["QuestUI", "QuestJournal"])
	_chat = _hud.get_node_or_null("ChatUI")
	_admin_toolbar = _hud.get_node_or_null("AdminToolbar")
	_minimap = _hud.get_node_or_null("Minimap")
	if not _minimap:
		_minimap = _hud.get_node_or_null("WorldMap")


func _find_panel(names: Array) -> Node:
	for n in names:
		var p: Node = _hud.get_node_or_null(n)
		if p:
			return p
	if _mm:
		for n in names:
			var p: Node = _mm.get_node_or_null(n)
			if p:
				return p
	return null


func _connect_services() -> void:
	# Resolve autoload instances (script is loaded+instantiated, not autoloaded).
	_party_svc = get_node_or_null("/root/PartyService")
	_guild_svc = get_node_or_null("/root/GuildService")
	_friends_svc = get_node_or_null("/root/FriendsService")
	_trade_svc = get_node_or_null("/root/TradeService")
	_quest_svc = get_node_or_null("/root/QuestService")
	_skill_svc = get_node_or_null("/root/SkillAcademyService")
	_inv_svc = get_node_or_null("/root/InventoryService")
	_xfer_svc = get_node_or_null("/root/SameAccountTransferService")
	_qos = get_node_or_null("/root/QoSService")
	_blacksmith_svc = get_node_or_null("/root/BlacksmithService")
	_loot_svc = get_node_or_null("/root/LootService")
	_faction_svc = get_node_or_null("/root/FactionService")
	_chat_svc = get_node_or_null("/root/ChatService")
	_respawn_svc = get_node_or_null("/root/RespawnService")
	_vault_svc = get_node_or_null("/root/VaultService")
	_entity_svc = get_node_or_null("/root/EntityService")
	_notif = get_node_or_null("/root/NotificationService")
	_ach = get_node_or_null("/root/AchievementService")
	_follow_svc = get_node_or_null("/root/FollowService")
	_waypoint_svc = get_node_or_null("/root/WaypointService")

	# Party events -> PartyUI.
	if _party and _party_svc:
		if _party_svc.has_signal("player_joined_party"):
			_party_svc.player_joined_party.connect(_on_party_member_changed)
		if _party_svc.has_signal("player_left_party"):
			_party_svc.player_left_party.connect(_on_party_member_changed)
		if _party_svc.has_signal("party_created"):
			_party_svc.party_created.connect(_on_party_member_changed)
		if _party_svc.has_signal("party_disbanded"):
			_party_svc.party_disbanded.connect(_on_party_disbanded)
		# The share split's companion line: kill_rewards drives
		# share_xp, and the HUD now hears the result (party-side soft
		# refresh without inventing a new panel).
		if _party_svc.has_signal("xp_shared"):
			_party_svc.xp_shared.connect(_on_xp_shared)

	# Guild events -> GuildUI.
	if _guild and _guild_svc:
		if _guild_svc.has_signal("player_joined_guild"):
			_guild_svc.player_joined_guild.connect(_on_guild_changed)
		if _guild_svc.has_signal("player_left_guild"):
			_guild_svc.player_left_guild.connect(_on_guild_changed)
		if _guild_svc.has_signal("guild_info_updated"):
			_guild_svc.guild_info_updated.connect(_on_guild_changed)

	# Friends events -> FriendsListUI.
	if _friends and _friends_svc:
		if _friends_svc.has_signal("friend_added"):
			_friends_svc.friend_added.connect(_on_friends_changed)
		if _friends_svc.has_signal("friend_removed"):
			_friends_svc.friend_removed.connect(_on_friends_changed)

	# Trade events -> TradeUI.
	if _trade and _trade_svc:
		if _trade_svc.has_signal("trade_started"):
			_trade_svc.trade_started.connect(_on_trade_started)
		if _trade_svc.has_signal("trade_completed"):
			_trade_svc.trade_completed.connect(_on_trade_completed)
		if _trade_svc.has_signal("trade_cancelled"):
			_trade_svc.trade_cancelled.connect(_on_trade_cancelled)
		if _trade_svc.has_signal("trade_expired"):
			_trade_svc.trade_expired.connect(_on_trade_expired)
		if _trade_svc.has_signal("trade_failed"):
			_trade_svc.trade_failed.connect(_on_trade_failed)

	# Quest events -> QuestUI.
	if _quest and _quest_svc:
		if _quest_svc.has_signal("quest_accepted"):
			_quest_svc.quest_accepted.connect(_on_quest_changed)
		if _quest_svc.has_signal("quest_updated"):
			_quest_svc.quest_updated.connect(_on_quest_changed)
		if _quest_svc.has_signal("quest_completed"):
			_quest_svc.quest_completed.connect(_on_quest_changed)
		if _quest_svc.has_signal("quest_failed"):
			_quest_svc.quest_failed.connect(_on_quest_changed)

	# SkillAcademy events -> CharacterPanel.
	if _character and _skill_svc:
		if _skill_svc.has_signal("upgrade_applied"):
			_skill_svc.upgrade_applied.connect(_on_skill_upgrade_applied)
		if _skill_svc.has_signal("respec_completed"):
			_skill_svc.respec_completed.connect(_on_skill_respec_completed)
		if _skill_svc.has_signal("signature_selected"):
			_skill_svc.signature_selected.connect(_on_signature_selected)

	# Inventory events -> InventoryUI + notifications.
	if _inv_svc:
		if _inv_svc.has_signal("item_transferred"):
			_inv_svc.item_transferred.connect(_on_item_transferred)
		if _inv_svc.has_signal("gold_transferred"):
			_inv_svc.gold_transferred.connect(_on_gold_transferred)

	# SameAccountTransfer events -> CharacterTransferUI.
	var char_transfer: Node = _find_panel(["CharacterTransferUI"])
	if char_transfer and SameAccountTransferService:
		if _xfer_svc.has_signal("transfer_completed"):
			_xfer_svc.transfer_completed.connect(_on_transfer_completed)
		if _xfer_svc.has_signal("transfer_cancelled"):
			_xfer_svc.transfer_cancelled.connect(_on_transfer_cancelled)
		if _xfer_svc.has_signal("transfer_limit_reached"):
			_xfer_svc.transfer_limit_reached.connect(_on_transfer_limit_reached)
		if _xfer_svc.has_signal("cooldown_active"):
			_xfer_svc.cooldown_active.connect(_on_transfer_cooldown_active)

	# QoS events -> toast + status bar.
	if _qos:
		if _qos.has_signal("connection_quality_changed"):
			_qos.connection_quality_changed.connect(_on_connection_quality_changed)
		if _qos.has_signal("latency_warning"):
			_qos.latency_warning.connect(_on_latency_warning)
		if _qos.has_signal("throttled"):
			_qos.throttled.connect(_on_qos_throttled)

	# Blacksmith events -> BlacksmithUI.
	if _blacksmith_svc:
		if _blacksmith_svc.has_signal("repair_completed"):
			_blacksmith_svc.repair_completed.connect(_on_repair_completed)
		if _blacksmith_svc.has_signal("repair_failed"):
			_blacksmith_svc.repair_failed.connect(_on_repair_failed)
		if _blacksmith_svc.has_signal("item_too_broken"):
			_blacksmith_svc.item_too_broken.connect(_on_item_too_broken)

	# Loot events -> toast player.
	if _loot_svc:
		if _loot_svc.has_signal("loot_picked_up"):
			_loot_svc.loot_picked_up.connect(_on_loot_picked_up)
		if _loot_svc.has_signal("loot_assigned"):
			_loot_svc.loot_assigned.connect(_on_loot_assigned)
		if _loot_svc.has_signal("loot_expired"):
			_loot_svc.loot_expired.connect(_on_loot_expired)
		if _loot_svc.has_signal("loot_dropped"):
			_loot_svc.loot_dropped.connect(_on_loot_dropped)
		if _loot_svc.has_signal("loot_rolled"):
			_loot_svc.loot_rolled.connect(_on_loot_rolled)

	# Achievement events -> toast player (AchievementService is not autoloaded).
	if _ach.has_method("singleton"):
		var ach_inst = _ach.singleton()
		if ach_inst and ach_inst.has_signal("achievement_unlocked"):
			ach_inst.achievement_unlocked.connect(_on_achievement_unlocked)
		if ach_inst and ach_inst.has_signal("achievement_progressed"):
			ach_inst.achievement_progressed.connect(_on_achievement_progressed)

	# Faction events -> toast player.
	if FactionManager:
		if FactionManager.has_signal("war_declared"):
			FactionManager.war_declared.connect(_on_faction_war_declared)
		if FactionManager.has_signal("war_ended"):
			FactionManager.war_ended.connect(_on_faction_war_ended)
		if FactionManager.has_signal("reputation_changed"):
			FactionManager.reputation_changed.connect(_on_reputation_changed)

	# RespawnService events -> toast.
	if RespawnService:
		if _respawn_svc.has_signal("respawn_completed"):
			_respawn_svc.respawn_completed.connect(_on_respawn_completed)
		if _respawn_svc.has_signal("karma_gained"):
			_respawn_svc.karma_gained.connect(_on_karma_gained)
		if _respawn_svc.has_signal("karma_lost"):
			_respawn_svc.karma_lost.connect(_on_karma_lost)

	# DeathFeatures events -> toast.
	if DeathFeatures:
		if DeathFeatures.has_signal("kill_streak_rewarded"):
			DeathFeatures.kill_streak_rewarded.connect(_on_kill_streak_rewarded)
		if DeathFeatures.has_signal("death_penalty_applied"):
			DeathFeatures.death_penalty_applied.connect(_on_death_penalty_applied)

	# VaultService events -> refresh BankUI.
	if VaultService:
		if _vault_svc.has_signal("item_deposited"):
			_vault_svc.item_deposited.connect(_on_vault_item_changed)
		if _vault_svc.has_signal("item_withdrawn"):
			_vault_svc.item_withdrawn.connect(_on_vault_item_changed)
		if _vault_svc.has_signal("gold_deposited"):
			_vault_svc.gold_deposited.connect(_on_vault_gold_changed)
		if _vault_svc.has_signal("gold_withdrawn"):
			_vault_svc.gold_withdrawn.connect(_on_vault_gold_changed)

	# Entity events (player join/leave).
	if EntityService:
		if _entity_svc.has_signal("player_joined"):
			_entity_svc.player_joined.connect(_on_player_joined)
		if _entity_svc.has_signal("player_left"):
			_entity_svc.player_left.connect(_on_player_left)


	# ZoneManager events.
	if ZoneManager:
		if ZoneManager.has_signal("player_entered_zone"):
			ZoneManager.player_entered_zone.connect(_on_player_entered_zone)

	# CommunityGovernance events.
	if CommunityGovernance:
		if CommunityGovernance.has_signal("level_up"):
			CommunityGovernance.level_up.connect(_on_level_up)
		if CommunityGovernance.has_signal("vote_created"):
			CommunityGovernance.vote_created.connect(_on_vote_created)
		if CommunityGovernance.has_signal("vote_closed"):
			CommunityGovernance.vote_closed.connect(_on_vote_closed)
		if CommunityGovernance.has_signal("vote_expired"):
			CommunityGovernance.vote_expired.connect(_on_vote_expired)

	# FactionManager: alliance_formed.
	if FactionManager:
		if FactionManager.has_signal("alliance_formed"):
			FactionManager.alliance_formed.connect(_on_alliance_formed)

	# RespawnService: respawn_canceled.
	if RespawnService:
		if _respawn_svc.has_signal("respawn_canceled"):
			_respawn_svc.respawn_canceled.connect(_on_respawn_canceled)

	# Character creation events -> CharacterPanel refresh.
	if GameManager:
		GameManager.game_state_changed.connect(_on_game_state_changed)

## The share split landed: refresh the party panel (the consumer the
## xp_shared contract was built for; kill_rewards already calls
## share_xp, so the loop finally closes).
func _on_xp_shared(_party_id: String, _base_xp: int, _distribution: Dictionary, _killer_id: String) -> void:
	if _party and _party.has_method("refresh"):
		_party.refresh()


func _refresh_from_game_manager() -> void:
	if not GameManager:
		return
	_apply_character_data(GameManager.selected_character_data)


func _on_game_state_changed(_state: int) -> void:
	# Reload character data when we transition to PLAYING (the player
	# may have just chosen a character).
	_apply_character_data(GameManager.selected_character_data)


func _apply_character_data(data: Resource) -> void:
	_character_data = data
	if not data:
		return
	if _character and _character.has_method("set_character_data"):
		_character.set_character_data(data)
	elif _character and _character.has_method("refresh_stats"):
		_character.refresh_stats()
	if _inventory and _inventory.has_method("refresh_inventory"):
		_inventory.refresh_inventory()


# == Party ================================================================

func _on_party_member_changed(_a = null, _b = null, _c = null) -> void:
	if _party and _party.has_method("refresh"):
		_party.refresh()


func _on_party_disbanded(_party_id: String) -> void:
	if _party and _party.has_method("refresh"):
		_party.refresh()
	if _mm and _mm.has_method("close_menu"):
		_mm.close_menu("party")


# == Guild ================================================================

func _on_guild_changed(_a = null, _b = null, _c = null) -> void:
	if _guild and _guild.has_method("refresh_all"):
		_guild.refresh_all()


# == Friends ==============================================================

func _on_friends_changed(_a = null, _b = null) -> void:
	if _friends and _friends.has_method("refresh_all"):
		_friends.refresh_all()


# == Trade ===============================================================

func _on_trade_started(trade_id: String, player1: String, player2: String) -> void:
	if _trade and _trade.has_method("open_trade"):
		_trade.open_trade(player1, player2)
	if _mm and _mm.has_method("open_menu"):
		_mm.open_menu("trade")


func _on_trade_completed(_trade_id: String, _trades: Dictionary) -> void:
	if _mm and _mm.has_method("close_menu"):
		_mm.close_menu("trade")


func _on_trade_cancelled(_trade_id: String, _cancelled_by: String) -> void:
	if _mm and _mm.has_method("close_menu"):
		_mm.close_menu("trade")


func _on_trade_expired(_trade_id: String) -> void:
	if _mm and _mm.has_method("close_menu"):
		_mm.close_menu("trade")


func _on_trade_failed(_trade_id: String) -> void:
	if _mm and _mm.has_method("close_menu"):
		_mm.close_menu("trade")


# == Quest ================================================================

func _on_quest_changed(_a = null, _b = null, _c = null, _d = null) -> void:
	if _quest and _quest.has_method("refresh_quest_list"):
		_quest.refresh_quest_list()


# == SkillAcademy =========================================================

func _on_skill_upgrade_applied(_player_id: String, skill_id: String, new_level: int) -> void:
	if _character and _character.has_method("refresh_skills"):
		_character.refresh_skills()
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.SKILL_UPGRADED,
			"Skill upgraded to level %d" % new_level,
			"SkillAcademyService",
			"skill_upgrade:%s:%s" % [_player_id, skill_id],
			{"skill_id": skill_id, "new_level": new_level},
			_player_id
		)

func _on_skill_respec_completed(_player_id: String, points_refunded: int) -> void:
	if _character and _character.has_method("refresh_skills"):
		_character.refresh_skills()
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.SKILL_RESPEC,
			"Respec complete: %d points refunded" % points_refunded,
			"SkillAcademyService",
			"skill_respec:%s" % _player_id,
			{"points_refunded": points_refunded},
			_player_id
		)

func _on_signature_selected(_player_id: String, signature_id: String, _is_free: bool) -> void:
	if _character and _character.has_method("refresh_skills"):
		_character.refresh_skills()


# == Inventory ============================================================

func _on_item_transferred(from_id: String, to_id: String, _item, quantity: int) -> void:
	if _inventory and _inventory.has_method("refresh_inventory"):
		_inventory.refresh_inventory()
	if is_instance_valid(_notif):
		var msg := "Transferred %d items" % quantity
		_notif.notify(
			_notif.NotifKind.ITEM_TRANSFERRED,
			msg,
			"InventoryService",
			"item_transfer:%s:%s:%d" % [from_id, to_id, quantity],
			{"from": from_id, "to": to_id, "quantity": quantity},
			""
		)

func _on_gold_transferred(from_id: String, to_id: String, amount: int) -> void:
	if _inventory and _inventory.has_method("refresh_inventory"):
		_inventory.refresh_inventory()
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.GOLD_TRANSFERRED,
			"Transferred %d gold" % amount,
			"InventoryService",
			"gold_transfer:%s:%s:%d" % [from_id, to_id, amount],
			{"from": from_id, "to": to_id, "amount": amount},
			""
		)


# == SameAccountTransfer ========================================

func _on_transfer_completed(from_char: String, to_char: String, gold: int, items: Array) -> void:
	var char_transfer: Node = _find_panel(["CharacterTransferUI"])
	if char_transfer and char_transfer.has_method("refresh"):
		char_transfer.refresh()
	if _inventory and _inventory.has_method("refresh_inventory"):
		_inventory.refresh_inventory()
	if is_instance_valid(_notif):
		var msg := "Transfer complete: %d gold, %d items" % [gold, items.size()]
		_notif.notify(
			_notif.NotifKind.ITEM_TRANSFERRED,
			msg,
			"SameAccountTransferService",
			"transfer:%s:%s" % [from_char, to_char],
			{"from": from_char, "to": to_char, "gold": gold, "items": items.size()},
			from_char
		)

func _on_transfer_cancelled(from_char: String, to_char: String, reason: String) -> void:
	var char_transfer: Node = _find_panel(["CharacterTransferUI"])
	if char_transfer and char_transfer.has_method("refresh"):
		char_transfer.refresh()

func _on_transfer_limit_reached(account_id: String, limit_type: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ITEM_FULL,
			"Transfer limit reached: %s" % limit_type,
			"SameAccountTransferService",
			"transfer_limit:%s:%s" % [account_id, limit_type],
			{"limit_type": limit_type},
			""
		)
# == Blacksmith =========================================================

func _on_repair_completed(player_id: String, items_repaired: int, total_cost: int) -> void:
	var bs_panel: Node = _find_panel(["BlacksmithUI"])
	if bs_panel and bs_panel.has_method("refresh"):
		bs_panel.refresh()
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ITEM_REPAIRED,
			"Repaired %d items for %d gold!" % [items_repaired, total_cost],
			"BlacksmithService",
			"repair:%s:%d" % [player_id, items_repaired],
			{"items_repaired": items_repaired, "total_cost": total_cost},
			player_id
		)

func _on_repair_failed(player_id: String, reason: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			reason,
			"BlacksmithService",
			"repair_fail:%s:%d" % [player_id, reason.hash()],
			{"reason": reason},
			player_id
		)

func _on_item_too_broken(player_id: String, item_id: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ITEM_FULL,
			"Item %s is too damaged to repair." % item_id,
			"BlacksmithService",
			"too_broken:%s:%s" % [player_id, item_id],
			{"item_id": item_id},
			player_id
		)

# == Loot ================================================================

func _on_loot_picked_up(player_id: String, items: Array) -> void:
	if is_instance_valid(_notif):
		var names := items.map(func(it): return it.get("display_name", "?") if it else "?")
		var msg := "Loot: %s" % ", ".join(names) if not names.is_empty() else "Loot picked up"
		_notif.notify(
			_notif.NotifKind.LOOT_DROPPED,
			msg,
			"LootService",
			"loot:%s:%d" % [player_id, items.size()],
			{"item_count": items.size()},
			player_id
		)

func _on_loot_assigned(loot_id: String, player_id: String, items: Array) -> void:
	if is_instance_valid(_notif):
		var names := items.map(func(it): return it.get("display_name", "?") if it else "?")
		var msg := "You won: %s" % ", ".join(names)
		_notif.notify(
			_notif.NotifKind.ITEM_ADDED,
			msg,
			"LootService",
			"loot_win:%s:%s" % [loot_id, player_id],
			{"loot_id": loot_id, "item_count": items.size()},
			player_id
		)

func _on_loot_expired(loot_id: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			"Loot expired and was discarded.",
			"LootService",
			"loot_expired:%s" % loot_id,
			{"loot_id": loot_id},
			""
		)

func _on_loot_dropped(source_id: String, loot_id: String, items: Array, currency: Dictionary) -> void:
	if not is_instance_valid(_notif):
		return
	var item_count := items.size() if items else 0
	var msg := "Loot dropped: %d item%s" % [item_count, "s" if item_count != 1 else ""]
	_notif.notify(
		_notif.NotifKind.LOOT_DROPPED,
		msg,
		"LootService",
		"loot_dropped:%s" % loot_id,
		{"loot_id": loot_id, "item_count": item_count, "source_id": source_id},
		""
	)

func _on_loot_rolled(loot_id: String, player_id: String, roll_type, roll_value: int) -> void:
	if not is_instance_valid(_notif):
		return
	var roll_names := ["Need", "Greed", "Pass"]
	var roll_idx := roll_type as int  # RollType enum is backed by int
	var roll_name: String = roll_names[roll_idx] if roll_idx < roll_names.size() else "Roll"
	_notif.notify(
		_notif.NotifKind.CUSTOM,
		"You rolled %s: %d" % [roll_name, roll_value],
		"LootService",
		"loot_roll:%s:%s" % [loot_id, player_id],
		{"loot_id": loot_id, "roll_type": roll_idx, "roll_value": roll_value},
		player_id
	)

# == Achievement ========================================================

func _on_achievement_unlocked(player_id: String, achievement_id: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ACHIEVEMENT_UNLOCKED,
			"Achievement unlocked: %s" % achievement_id,
			"AchievementService",
			"achieve:%s:%s" % [player_id, achievement_id],
			{"achievement_id": achievement_id},
			player_id
		)

func _on_achievement_progressed(player_id: String, achievement_id: String, progress: float) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ACHIEVEMENT_PROGRESSED,
			"Achievement progress: %s (%.0f%%)" % [achievement_id, progress * 100.0],
			"AchievementService",
			"achieve_progress:%s:%s" % [player_id, achievement_id],
			{"achievement_id": achievement_id, "progress": progress},
			player_id
		)

# == Faction ============================================================

func _on_faction_war_declared(faction1, faction2) -> void:
	if is_instance_valid(_notif):
		var n1: String = faction1.get("faction_name", "?") if faction1 else "?"
		var n2: String = faction2.get("faction_name", "?") if faction2 else "?"
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			"War declared: %s vs %s" % [n1, n2],
			"FactionManager",
			"war_declared:%s:%s" % [n1, n2],
			{},
			""
		)

func _on_faction_war_ended(faction1, faction2) -> void:
	if is_instance_valid(_notif):
		var n1: String = faction1.get("faction_name", "?") if faction1 else "?"
		var n2: String = faction2.get("faction_name", "?") if faction2 else "?"
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			"War ended between %s and %s" % [n1, n2],
			"FactionManager",
			"war_ended:%s:%s" % [n1, n2],
			{},
			""
		)

func _on_reputation_changed(player_id: String, faction_id: String, old_rep: int, new_rep: int) -> void:
	var delta := new_rep - old_rep
	if delta == 0:
		return
	var sign := "+" if delta > 0 else ""
	var msg := "Faction reputation %s%d (now %d)" % [sign, delta, new_rep]
	_notif.notify(
		_notif.NotifKind.CUSTOM,
		msg,
		"FactionManager",
		"rep:%s:%s:%d" % [player_id, faction_id, new_rep],
		{"faction_id": faction_id, "old": old_rep, "new": new_rep, "delta": delta},
		player_id
	)

# == Entity =============================================================

func _on_player_joined(player, metadata) -> void:
	pass  # Future: update player count in minimap/HUD

func _on_player_left(player, metadata) -> void:
	pass  # Future: update player count in minimap/HUD

## The schema's own default is a PLACEHOLDER word, not a name: a record built in
## code (a test fixture, a hand-made room) carries it. Printing it told a player
## `Entered: Unknown Zone`; one resolver turns the id into the place it names.
const ZONE_PLACEHOLDER_NAMES: Array = ["", "Unknown Zone"]

func _on_player_entered_zone(player, zone) -> void:
	var pid: String = player.entity_id if player and "entity_id" in player else ""
	# ZoneData is a Resource: no 2-arg get() in 4.7.2, and the display
	# name property is display_name (not zone_name). The ID property is `id`
	# (round 100: this door read `zone_id`, which no ZoneData has, so the
	# minimap was handed "" on every zone change and showed `No zone` until
	# the integrator's next tick).
	var zone_id: String = str(zone.id) if zone != null and "id" in zone else ""
	var zone_display: String = ""
	if zone != null and "display_name" in zone:
		zone_display = str(zone.display_name).strip_edges()
	if ZONE_PLACEHOLDER_NAMES.has(zone_display):
		zone_display = ""
	var zone_name: String = ZoneLabelLaw.text(zone_id, zone_display)
	# Update minimap zone name. A zone ID, not words: the minimap owns the
	# resolver, so this door and the integrator's tick cannot disagree.
	if is_instance_valid(_minimap) and _minimap.has_method("set_zone_id"):
		_minimap.set_zone_id(zone_id)
	# Toast the player
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.ZONE_CHANGED,
			"Entered: %s" % zone_name,
			"ZoneManager",
			"zone_enter:%s:%s" % [pid, zone_name],
			{"zone_name": zone_name},
			pid
		)

func _on_level_up(player_id: String, new_level: int) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.LEVEL_UP,
			"Level up! You are now level %d" % new_level,
			"CommunityGovernance",
			"level_up:%s:%d" % [player_id, new_level],
			{"new_level": new_level},
			player_id
		)

func _on_vote_created(vote) -> void:
	if is_instance_valid(_notif):
		var title: String = vote.get("title", "?") if vote else "?"
		_notif.notify(
			_notif.NotifKind.VOTE_CREATED,
			"New vote: %s" % title,
			"CommunityGovernance",
			"vote_created:%s" % title.hash(),
			{"title": title},
			""
		)

func _on_vote_closed(vote) -> void:
	if is_instance_valid(_notif):
		var title: String = vote.get("title", "?") if vote else "?"
		_notif.notify(
			_notif.NotifKind.VOTE_ENDED,
			"Vote closed: %s" % title,
			"CommunityGovernance",
			"vote_closed:%s" % title.hash(),
			{"title": title},
			""
		)

func _on_vote_expired(vote) -> void:
	if is_instance_valid(_notif):
		var title: String = vote.get("title", "?") if vote else "?"
		_notif.notify(
			_notif.NotifKind.VOTE_ENDED,
			"Vote expired: %s" % title,
			"CommunityGovernance",
			"vote_expired:%s" % title.hash(),
			{"title": title},
			""
		)

func _on_alliance_formed(guild_id: String, faction) -> void:
	if is_instance_valid(_notif):
		var faction_name: String = faction.get("faction_name", "?") if faction else "?"
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			"Alliance formed: %s" % faction_name,
			"FactionManager",
			"alliance:%s:%s" % [guild_id, faction_name],
			{"faction_name": faction_name},
			""
		)

# --- SameAccountTransfer ---------------------------------------------

func _on_transfer_cooldown_active(account_id: String, seconds_remaining: int) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.SAME_ACCOUNT_TRANSFER_COOLDOWN,
			"Transfer on cooldown: %d seconds remaining" % seconds_remaining,
			"SameAccountTransferService",
			"cooldown:%s:%d" % [account_id, seconds_remaining],
			{"seconds_remaining": seconds_remaining},
			""
		)

# --- QoS -----------------------------------------------------------

func _on_connection_quality_changed(player_id: String, quality) -> void:
	# ConnectionQuality enum: _qos.ConnectionQuality.keys()[value] -> name string.
	var quality_str := str(quality)  # fallback to integer if not resolved
	if _qos and typeof(quality) == 2:
		var keys: Array = _qos.ConnectionQuality.keys()
		if quality >= 0 and quality < keys.size():
			quality_str = keys[quality]
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.CONNECTION_QUALITY,
			"Connection: %s" % quality_str,
			"QoSService",
			"qos_conn:%s:%s" % [player_id, quality_str],
			{"quality": quality_str},
			player_id
		)

func _on_latency_warning(player_id: String, latency_ms: int) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.QOS_DEGRADED,
			"High latency: %dms" % latency_ms,
			"QoSService",
			"qos_lat:%s:%d" % [player_id, latency_ms],
			{"latency_ms": latency_ms},
			player_id
		)

func _on_qos_throttled(player_id: String, reason: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.THROTTLED,
			reason,
			"QoSService",
			"qos_throttle:%s" % player_id,
			{"reason": reason},
			player_id
		)

# --- Respawn -------------------------------------------------------

func _on_respawn_completed(player, respawn_point) -> void:
	var pid: String = player.entity_id if player and "entity_id" in player else ""
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.RESPAWNED,
			"You have respawned.",
			"RespawnService",
			"respawn:%s" % pid,
			{},
			pid
		)

func _on_respawn_canceled(player, reason: String) -> void:
	var pid: String = player.entity_id if player and "entity_id" in player else ""
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.CUSTOM,
			"Respawn cancelled: %s" % reason,
			"RespawnService",
			"respawn_canceled:%s" % pid,
			{"reason": reason},
			pid
		)

func _on_karma_gained(entity_id: String, amount: int, reason: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.KARMA_CHANGED,
			"Karma +%d (%s)" % [amount, reason],
			"RespawnService",
			"karma_gain:%s:%d" % [entity_id, amount],
			{"amount": amount, "reason": reason},
			entity_id
		)

func _on_karma_lost(entity_id: String, amount: int, reason: String) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.KARMA_CHANGED,
			"Karma -%d (%s)" % [amount, reason],
			"RespawnService",
			"karma_loss:%s:%d" % [entity_id, amount],
			{"amount": amount, "reason": reason},
			entity_id
		)

# --- DeathFeatures -------------------------------------------------

func _on_kill_streak_rewarded(killer_id: String, streak: int, xp_bonus: int, gold_bonus: int) -> void:
	if is_instance_valid(_notif):
		_notif.notify(
			_notif.NotifKind.KILL_STREAK,
			"Kill streak %d! +%d XP, +%d gold" % [streak, xp_bonus, gold_bonus],
			"DeathFeatures",
			"kill_streak:%s:%d" % [killer_id, streak],
			{"streak": streak, "xp_bonus": xp_bonus, "gold_bonus": gold_bonus},
			killer_id
		)

func _on_death_penalty_applied(entity_id: String, xp_loss: int, gold_loss: int, durability_loss: float) -> void:
	if is_instance_valid(_notif):
		var parts := []
		if xp_loss > 0:
			parts.append("-%d XP" % xp_loss)
		if gold_loss > 0:
			parts.append("-%d gold" % gold_loss)
		if durability_loss > 0:
			parts.append("-%.0f%% durability" % (durability_loss * 100))
		var msg := "Death penalty: " + ", ".join(parts) if not parts.is_empty() else "Death penalty applied"
		_notif.notify(
			_notif.NotifKind.RESPAWN_PENALTY_APPLIED,
			msg,
			"DeathFeatures",
			"death_penalty:%s" % entity_id,
			{"xp_loss": xp_loss, "gold_loss": gold_loss, "durability_loss": durability_loss},
			entity_id
		)

# --- Vault ---------------------------------------------------------

func _on_vault_item_changed(player_id: String, vault_type, item_id: String, quantity: int) -> void:
	var bank_panel: Node = _find_panel(["BankUI", "VaultUI"])
	if bank_panel and bank_panel.has_method("_refresh_vault"):
		bank_panel._refresh_vault()

func _on_vault_gold_changed(player_id: String, vault_type, amount: int) -> void:
	var bank_panel: Node = _find_panel(["BankUI", "VaultUI"])
	if bank_panel and bank_panel.has_method("_refresh_vault"):
		bank_panel._refresh_vault()
