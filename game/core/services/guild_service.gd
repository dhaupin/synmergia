## GuildService - Guild management
## Handles guild creation, roster, ranks, permissions, alliances, and guild vs guild
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

## Resolve CooldownService autoload safely.
func _cooldown():
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("CooldownService")
const DictStore = preload("res://adapters/persistence/dict_store.gd")

# Frame-level notification dispatch (see game/core/notifications/).
# _notify_player uses the typed-Kind pipeline; remove_member uses
# PLAYER_WARNED to tell the kicked member that an officer acted.
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const TerritoryData = preload("res://core/schemas/territory_data.gd")

# Guild data (guild_id -> guild data dict)
var _guilds: Dictionary = {}

# Player to guild mapping (entity_id -> guild_id)
var _player_guilds: Dictionary = {}

## Named persistence store (STORE_MANIFEST "guilds"; listed in
## BackendFactory.DURABLE_STORES, like TitleService's "player_titles"), so
## every guild row lives in one store the adapters can swap or snapshot.
const STORE_NAME := "guilds"
## DictStore key prefix
const _kv_prefix := "guild:"
## Row format stamp ("v"). Rows written before guilds persisted their
## roster carry none: they are creation snapshots (leader only, never
## erased on disband), so the loader drops them instead of resurrecting.
const _ROW_VERSION: int = 2
## Bounded audit trail: one entry {who, what, when, detail} per durable change.
const AUDIT_MAX: int = 200

# Guild limits (using GameConfig for centralized configuration)
const MAX_GUILD_NAME_LENGTH: int = GameConfig.Guild.MAX_NAME_LENGTH
const MAX_GUILD_SIZE: int = GameConfig.Guild.MAX_SIZE
const MAX_ALLIANCE_SIZE: int = GameConfig.Guild.MAX_ALLIANCE_SIZE
const GUILD_TAG_LENGTH: int = GameConfig.Guild.MAX_TAG_LENGTH

# Default ranks
enum GuildRank {
				GUILDMASTER = 0,
				OFFICER = 1,
				MEMBER = 2,
				RECRUIT = 3
}

# Permissions
enum Permission {
				INVITE = 1,
				KICK = 2,
				PROMOTE = 4,
				DEMOTE = 8,
				EDIT_INFO = 16,
				SET_RANK_PERMISSIONS = 32,
				CREATE_ALLIANCE = 64,
				DISBAND_ALLIANCE = 128,
				MANAGE_GVG = 256,
				WITHDRAW_GOLD = 512,
				MANAGE_NOTICES = 1024
}

# Rank permissions (defaults)
var _rank_permissions: Dictionary = {
				GuildRank.GUILDMASTER: Permission.INVITE | Permission.KICK | Permission.PROMOTE |
																Permission.DEMOTE | Permission.EDIT_INFO | Permission.SET_RANK_PERMISSIONS |
																Permission.CREATE_ALLIANCE | Permission.DISBAND_ALLIANCE |
																Permission.MANAGE_GVG | Permission.WITHDRAW_GOLD | Permission.MANAGE_NOTICES,
				GuildRank.OFFICER: Permission.INVITE | Permission.KICK | Permission.PROMOTE |
														Permission.DEMOTE | Permission.MANAGE_NOTICES,
				GuildRank.MEMBER: Permission.INVITE,
				GuildRank.RECRUIT: 0
}

# Pending applications (guild_id -> [applications])
var _pending_applications: Dictionary = {}
var _pending_guild_invites: Dictionary = {}
var _next_invite_id: int = 1
var _INVITE_TIMEOUT_SECONDS: int = 300

# Pending alliance invites (alliance_invite_id -> {alliance_id, from_guild_id, to_guild_id, timestamp})
var _pending_alliance_invites: Dictionary = {}
var _next_alliance_invite_id: int = 1

# Alliances (alliance_id -> {name, guild_ids})
var _alliances: Dictionary = {}

## Guild ids whose stored row the loader refused (corrupt / torn). The row is
## kept in the store for inspection and the guild is left unloaded.
var _corrupt_guilds: Dictionary = {}
## Audit trails read back from disband tombstones (id -> Array), so a
## disbanded guild's history stays readable.
var _archived_audits: Dictionary = {}

signal guild_created(guild_id: String, name: String, leader_id: String)
signal guild_disbanded(guild_id: String)
signal player_joined_guild(guild_id: String, player_id: String, rank: GuildRank)
signal player_left_guild(guild_id: String, player_id: String, reason: String)
signal player_kicked(guild_id: String, player_id: String, kicker_id: String)
signal rank_changed(guild_id: String, player_id: String, old_rank: GuildRank, new_rank: GuildRank)
signal leader_changed(guild_id: String, old_leader_id: String, new_leader_id: String)
signal alliance_created(alliance_id: String, name: String, guild_ids: Array)
signal alliance_disbanded(alliance_id: String)
signal alliance_guild_joined(alliance_id: String, guild_id: String)
signal alliance_guild_left(alliance_id: String, guild_id: String)
signal guild_info_updated(guild_id: String)
signal guild_notice_updated(guild_id: String, notice: String)
signal guildMOTD_updated(guild_id: String, motd: String)
signal guild_invite_sent(guild_id: String, from_id: String, to_id: String)
signal guild_invite_accepted(guild_id: String, from_id: String, to_id: String)
signal guild_invite_declined(guild_id: String, from_id: String, to_id: String)
signal guild_invite_expired(guild_id: String, to_id: String)
signal alliance_invite_sent(alliance_id: String, from_guild_id: String, to_guild_id: String)
signal alliance_invite_accepted(alliance_id: String, to_guild_id: String)
signal alliance_invite_declined(alliance_id: String, to_guild_id: String)
signal alliance_invite_expired(alliance_id: String, to_guild_id: String)
## A stored row was refused at load by name; the guild stays unloaded.
signal guild_load_refused(guild_id: String, reason: String)

func _ready() -> void:
	GameLog.info("GuildService: Ready")
	_load_guilds()
	# DEFERRED on purpose: project.godot autoloads GuildService (line 47)
	# BEFORE FriendsService (line 59), so a direct lookup here finds nothing
	# and the bridge would silently never connect.
	call_deferred("_connect_presence_bridge")

## Create a new guild
func create_guild(name: String, tag: String, leader_id: String) -> String:
		# QoS: Rate limit guild creation
	if not QoSService.rate_limit(leader_id, "guild"):
		GameLog.debug("GuildService: Rate limited guild creation for %s" % leader_id)
		return ""

	if _player_guilds.has(leader_id):
		GameLog.warn("GuildService: Player %s already in a guild" % leader_id)
		return ""

			# Security: validate the guild name. Guild names allow spaces ("Cairn Watch")
	# unlike channel names, which the generic channel validator refused as an
	# "Invalid character" with no hint to the player.
	var name_allowed := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_- "
	for ch in name:
		if ch not in name_allowed:
			GameLog.warn("GuildService: Invalid guild name '%s': invalid character" % name)
			return ""

	# Validate name and tag
	if name.length() > MAX_GUILD_NAME_LENGTH or name.length() < 3:
		GameLog.warn("GuildService: Invalid guild name length")
		return ""

	if tag.length() > GUILD_TAG_LENGTH or tag.length() < 2:
		GameLog.warn("GuildService: Invalid guild tag length")
		return ""

	# Unix-ms base, not get_ticks_msec(): ticks restart at 0 with every
	# process, so a guild made soon after a restart could reuse the id of a
	# stored one and overwrite its row. Bump past any id already live.
	var id_ms: int = int(Time.get_unix_time_from_system() * 1000.0)
	var guild_id := "guild_%s_%d" % [tag.to_lower(), id_ms]
	while _guilds.has(guild_id):
		id_ms += 1
		guild_id = "guild_%s_%d" % [tag.to_lower(), id_ms]

	var guild := {
	"id": guild_id,
	"name": name,
	"tag": tag.to_upper(),
	"leader_id": leader_id,
	"members": [{
	"id": leader_id,
	"rank": GuildRank.GUILDMASTER,
	"joined_at": Time.get_unix_time_from_system()
	}],
	"ranks": _get_default_ranks(),
	"rank_permissions": _rank_permissions.duplicate(),
	"info": {
	"description": "",
	"level": 1,
	"experience": 0,
	"gold": 0,
	"created_at": Time.get_unix_time_from_system()
	},
	"settings": {
	"min_invite_rank": GuildRank.RECRUIT,
	"public_applications": true,
	"allow_alts": true
	},
	"alliance_id": "",
	"notice": "",
		"motd": "Welcome to the guild!",
		"applications": [],
		"invites": [],
		"audit": []
	}

	_guilds[guild_id] = guild
	_player_guilds[leader_id] = guild_id
	_commit_guild(guild_id, leader_id, "guild_created", {"name": name, "tag": tag.to_upper()})
	# A new guild owns a vault from its first day: opening the Bank's Guild
	# tab must show the empty vault, not "No vault is open on this tab."
	var vault := _vault_service()
	if vault != null and vault.has_method("init_guild_vault"):
		vault.init_guild_vault(guild_id, leader_id)

	guild_created.emit(guild_id, name, leader_id)
	_grant_guild_founder_title(leader_id)
	GameLog.info("GuildService: Created guild %s (%s)" % [name, guild_id])

	return guild_id

## Founders earn the guild_founder title through the real creation door.
func _grant_guild_founder_title(leader_id: String) -> void:
	if leader_id.is_empty():
		return
	var ml: MainLoop = Engine.get_main_loop()
	if ml == null or not ml is SceneTree:
		return
	var ts: Node = (ml as SceneTree).root.get_node_or_null(NodePath("TitleService"))
	if ts == null or not ts.has_method("_do_unlock"):
		return
	ts.call("_do_unlock", leader_id, "guild_founder")

## Get default ranks
func _get_default_ranks() -> Dictionary:
	return {
	GuildRank.GUILDMASTER: "Guildmaster",
	GuildRank.OFFICER: "Officer",
	GuildRank.MEMBER: "Member",
	GuildRank.RECRUIT: "Recruit"
	}

## Disband a guild
func disband_guild(leader_id: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != leader_id:
		GameLog.warn("GuildService: Only guildmaster can disband")
		return false

		# Leave alliance first
	if guild["alliance_id"] != "":
		leave_alliance(leader_id)

		# Remove all members
	for member in guild["members"]:
		_player_guilds.erase(member["id"])

		# Clean up applications and invites that pointed at this guild
	_pending_applications.erase(guild_id)
	for invite_id in _pending_guild_invites.keys().duplicate():
		if str(_pending_guild_invites[invite_id].get("guild_id", "")) == guild_id:
			_pending_guild_invites.erase(invite_id)

	# One last commit: a tombstone keeps the audit trail readable and leaves
	# no live guild behind; the loader never resurrects a disbanded row.
	_append_audit(guild, leader_id, "guild_disbanded", {})
	var tombstone := {"v": _ROW_VERSION, "id": guild_id, "disbanded": true, "audit": guild.get("audit", [])}
	_guilds.erase(guild_id)
	_store().set_kv(_kv_prefix + guild_id, tombstone)
	_archived_audits[guild_id] = tombstone["audit"]
	guild_disbanded.emit(guild_id)
	GameLog.info("GuildService: Disbanded guild %s" % guild_id)

	return true

## --- Recipient privacy (Settings > Social) ---
##
## `allow_guild_invites` refuses an invite BY NAME to the inviter, and
## `auto_accept_guild_invites` accepts through `accept_guild_invite` -- the
## same path the invite browser uses -- so an auto-joined member is one
## membership, not a second code path that half-joins. Both keys were written
## by the Social tab and read by nobody before this.
##
## WHICH PLAYER'S PREFERENCE: this host holds one account's settings
## (PlayerConfig), so the value is authoritative exactly for the player
## `PlayerManager.get_local_player_id()` names; any other recipient is not
## knowable here and the gate is skipped rather than refused on a guess.
func _player_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null

func _owns_settings_for(player_id: String) -> bool:
	var pm := _player_manager()
	if pm == null or not pm.has_method("get_local_player_id"):
		return false
	return str(pm.call("get_local_player_id")) == player_id

func _recipient_preference(player_id: String, key: String, default: Variant) -> Variant:
	if not _owns_settings_for(player_id):
		return default
	var pc := _player_config()
	if pc == null or not pc.has_method("get_account_setting"):
		return default
	var value = pc.get_account_setting(key, default)
	return default if value == null else value

## == Guild presence alerts ==================================================
##
## Settings > Social > "Guild Member Online Alerts" had a tested helper
## (NotificationService.notify_guild_member_online) and NO emitter, so the
## switch saved a bool and changed nothing. Presence itself is FriendsService's
## book (`_online_players` + `player_status_changed`); this service is a second
## READING of that one flip, never a second presence book. Which flips speak:
## a genuine offline -> online transition for a member of the LOCAL player's
## guild, announced once per arrival.

## The arrivals already spoken. Presence is not tracked here -- only whether
## THIS service has used its one line about that member, so a reconnect or a
## repeated set_player_online cannot repeat the toast.
var _announced_online: Dictionary = {}


func _connect_presence_bridge() -> void:
	var friends := _friends_service()
	if friends == null or not friends.has_signal("player_status_changed"):
		return
	var handler := Callable(self, "_on_member_presence_changed")
	if friends.player_status_changed.is_connected(handler):
		return
	friends.player_status_changed.connect(handler)
	GameLog.info("GuildService: guild-online alerts bridged to FriendsService presence")


func _vault_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("VaultService")) if tree and tree.root else null


func _friends_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FriendsService")) if tree and tree.root else null


func _notification_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null


func _local_player_id() -> String:
	var pm := _player_manager()
	if pm == null or not pm.has_method("get_local_player_id"):
		return ""
	return str(pm.call("get_local_player_id"))


## A display name for a member id, or the id itself when no body is mounted.
## An alert must never render as an empty string.
func _member_display_name(player_id: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var entities: Node = tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null
	if entities != null and entities.has_method("get_entity"):
		var entity = entities.call("get_entity", player_id)
		if entity != null and is_instance_valid(entity) and "display_name" in entity:
			var who := str(entity.get("display_name"))
			if who != "":
				return who
	return player_id


## FriendsService.player_status_changed(player_id, online) carries the status
## of the player WHO FLIPPED, so the alert belongs to their guild-mates -- here,
## the one guild-mate whose settings this host holds.
func _on_member_presence_changed(player_id: String, online: bool) -> void:
	if player_id == "":
		return
	if not online:
		# A genuine departure re-arms the next arrival for a fresh alert.
		_announced_online.erase(player_id)
		return
	var local_id := _local_player_id()
	if local_id == "" or player_id == local_id:
		# Our own seat: a client is never handed a toast about itself.
		return
	var guild_id: String = str(_player_guilds.get(local_id, ""))
	if guild_id == "":
		# No guild, no guild-mates.
		return
	if str(_player_guilds.get(player_id, "")) != guild_id:
		return
	if _announced_online.has(player_id):
		# A re-sync or a reconnect re-emits online while presence never
		# changed; the ledger is what keeps that from being a second toast.
		return
	var ns := _notification_service()
	if ns == null or not ns.has_method("notify_guild_member_online"):
		return
	_announced_online[player_id] = true
	var delivered: bool = bool(ns.call("notify_guild_member_online", local_id, _member_display_name(player_id)))
	if not delivered:
		GameLog.debug("GuildService: guild-online alert for %s was muted at the door" % player_id)


## Invite player to guild
func invite_player(inviter_id: String, target_id: String) -> bool:
		# Use CooldownService for unified cooldown management
	if _cooldown() and not _cooldown().try_start(inviter_id, "guild_invite"):
		return false

		# Security: Check if player is guild restricted
	if SecurityService.is_restricted(inviter_id, "guild"):
		_notify_player(inviter_id, "You are temporarily restricted from guild invites.")
		return false

	if inviter_id == target_id:
		return false

	var guild_id : String = _player_guilds.get(inviter_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

		# Check if inviter has permission
	var inviter_rank := _get_member_rank(guild, inviter_id)
	if not _has_permission(inviter_rank, Permission.INVITE):
		return false

		# Check guild size
	if guild["members"].size() >= MAX_GUILD_SIZE:
		return false

		# Check if target is already in a guild
	if _player_guilds.has(target_id):
		return false

	# The recipient's Social tab decides, by name: the inviter is told why.
	if not bool(_recipient_preference(target_id, "allow_guild_invites", true)):
		_notify_player(inviter_id, "%s is not accepting guild invites." % target_id)
		return false

		# Create guild invite
	var invite_id := str(_next_invite_id)
	_next_invite_id += 1
	_pending_guild_invites[invite_id] = {
	"id": invite_id,
	"guild_id": guild_id,
	"from_id": inviter_id,
	"to_id": target_id,
	"created_at": Time.get_unix_time_from_system(),
	"expires_at": Time.get_unix_time_from_system() + _INVITE_TIMEOUT_SECONDS
	}
	_commit_guild(guild_id, inviter_id, "invite_sent", {"invite_id": invite_id, "to_id": target_id})
	guild_invite_sent.emit(guild_id, inviter_id, target_id)
	GameLog.info("GuildService: %s invited %s to guild %s (invite_id: %s)" % [inviter_id, target_id, guild_id, invite_id])

	# Auto-accept reuses the invite-browser's accept path, so the membership,
	# the signal and the persisted row are the same ones a manual accept makes.
	if bool(_recipient_preference(target_id, "auto_accept_guild_invites", false)):
		accept_guild_invite(invite_id, target_id)

	return true

## Apply to join guild
func apply_to_guild(player_id: String, guild_id: String) -> bool:
	if _player_guilds.has(player_id):
		return false

	if not _guilds.has(guild_id):
		return false

	if not _pending_applications.has(guild_id):
		_pending_applications[guild_id] = []

		# Check if already applied
	var applications: Array = _pending_applications[guild_id]
	for app in applications:
		if app["id"] == player_id:
			return false

	applications.append({
	"id": player_id,
	"applied_at": Time.get_unix_time_from_system(),
	"message": ""
	})
	_commit_guild(guild_id, player_id, "application_submitted", {"applicant_id": player_id})

	GameLog.info("GuildService: %s applied to guild %s" % [player_id, guild_id])
	return true

## Accept application
func accept_application(approver_id: String, applicant_id: String) -> bool:
	var guild_id : String = _player_guilds.get(approver_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

		# Check permission
	var approver_rank := _get_member_rank(guild, approver_id)
	if not _has_permission(approver_rank, Permission.INVITE):
		return false

		# Remove from applications
	var applications: Array = _pending_applications.get(guild_id, [])
	var removed_app: Dictionary = {}
	for i in range(applications.size()):
		if applications[i]["id"] == applicant_id:
			removed_app = applications[i]
			applications.remove_at(i)
			break

	if removed_app.is_empty():
		return false

		# Add to guild; the join commit also writes the removed application
	if not _add_member(guild_id, applicant_id, GuildRank.RECRUIT, approver_id,
			"application_accepted", {"applicant_id": applicant_id}):
		# No commit happened on a refusal: restore the application in memory
		# so memory and the stored row still agree.
		_pending_applications[guild_id].append(removed_app)
		return false
	return true

## Pending guild invites for one guild. guild_ui._refresh_pending called
## this method before it existed -- the invite browser could never
## render. Rows carry player_name (ids are display names here).
func get_pending_invites(guild_id: String) -> Array:
	var out: Array = []
	for invite_id in _pending_guild_invites.keys():
		var inv: Dictionary = _pending_guild_invites[invite_id]
		if str(inv.get("guild_id", "")) != guild_id:
			continue
		out.append({
		"id": str(invite_id),
		"player_id": str(inv.get("to_id", "")),
		"player_name": str(inv.get("to_id", "")),
		"from_id": str(inv.get("from_id", "")),
		"expires_at": float(inv.get("expires_at", 0.0))
		})
	return out

## Accept a pending guild invite by id. closes the half-built invite
## loop: invites were created, persisted, and then unreachable -- no
## accept/decline endpoint existed and guild_ui's connect map for
## guild_invite_accepted/declined fired into a stop sign.
func accept_guild_invite(invite_id: String, player_id: String) -> bool:
	var inv: Dictionary = _pending_guild_invites.get(invite_id, {})
	if inv.is_empty():
		return false
	if str(inv.get("to_id", "")) != player_id:
		return false
	if _player_guilds.has(player_id):
		var held_guild: String = str(inv.get("guild_id", ""))
		_pending_guild_invites.erase(invite_id)
		if _guilds.has(held_guild):
			_commit_guild(held_guild, player_id, "invite_withdrawn", {"invite_id": invite_id})
		return false

	var guild_id: String = str(inv.get("guild_id", ""))
	var inviter_id: String = str(inv.get("from_id", ""))
	_pending_guild_invites.erase(invite_id)

	if not _add_member(guild_id, player_id, GuildRank.RECRUIT, player_id,
			"invite_accepted", {"invite_id": invite_id, "from_id": inviter_id}):
		# No commit happened on a refusal: restore the invite in memory.
		_pending_guild_invites[invite_id] = inv
		return false

	guild_invite_accepted.emit(guild_id, inviter_id, player_id)
	_notify_player(inviter_id, "%s accepted your guild invite." % player_id, NotifKind.SECURITY_BLOCKED, "invite_acc_%s" % invite_id)
	GameLog.info("GuildService: %s accepted invite %s into %s" % [player_id, invite_id, guild_id])
	return true

## Decline a pending guild invite by id.
func decline_guild_invite(invite_id: String, player_id: String) -> bool:
	var inv: Dictionary = _pending_guild_invites.get(invite_id, {})
	if inv.is_empty():
		return false
	if str(inv.get("to_id", "")) != player_id:
		return false

	var guild_id: String = str(inv.get("guild_id", ""))
	var inviter_id: String = str(inv.get("from_id", ""))
	_pending_guild_invites.erase(invite_id)
	if _guilds.has(guild_id):
		_commit_guild(guild_id, player_id, "invite_declined", {"invite_id": invite_id, "from_id": inviter_id})

	guild_invite_declined.emit(guild_id, inviter_id, player_id)
	_notify_player(inviter_id, "%s declined your guild invite." % player_id, NotifKind.SECURITY_BLOCKED, "invite_dec_%s" % invite_id)
	GameLog.info("GuildService: %s declined invite %s" % [player_id, invite_id])
	return true

## Expire sweep for BOTH invite families. Nothing swept before, so
## expired rows sat in memory and the store forever; now both lanes
## clear and announce through their *_expired signals (guild_ui's
## connect map listens on the guild one).
func _sweep_expired_invites() -> void:
	var now := Time.get_unix_time_from_system()
	var expired_by_guild: Dictionary = {}
	for invite_id in _pending_guild_invites.keys().duplicate():
		var inv: Dictionary = _pending_guild_invites[invite_id]
		if float(inv.get("expires_at", 0.0)) <= now:
			var guild_id: String = str(inv.get("guild_id", ""))
			var to_id: String = str(inv.get("to_id", ""))
			_pending_guild_invites.erase(invite_id)
			if not expired_by_guild.has(guild_id):
				expired_by_guild[guild_id] = []
			expired_by_guild[guild_id].append(invite_id)
			guild_invite_expired.emit(guild_id, to_id)
	for guild_id in expired_by_guild.keys():
		if _guilds.has(guild_id):
			_commit_guild(guild_id, "system", "invites_expired", {"invite_ids": expired_by_guild[guild_id]})
	for invite_id in _pending_alliance_invites.keys().duplicate():
		var inv: Dictionary = _pending_alliance_invites[invite_id]
		if float(inv.get("expires_at", 0.0)) <= now:
			var alliance_id: String = str(inv.get("alliance_id", ""))
			var to_guild_id: String = str(inv.get("to_guild_id", ""))
			_pending_alliance_invites.erase(invite_id)
			alliance_invite_expired.emit(alliance_id, to_guild_id)

## Throttled sweater: the invite families are tiny, so a half-minute
## cadence is plenty (GameLog.debug, never per-frame spam).
var _invite_sweep_accum: float = 0.0

func _process(delta: float) -> void:
	_invite_sweep_accum += delta
	if _invite_sweep_accum < 30.0:
		return
	_invite_sweep_accum = 0.0
	if _pending_guild_invites.is_empty() and _pending_alliance_invites.is_empty():
		return
	_sweep_expired_invites()

## Add member to guild. One commit writes the membership and its audit entry.
func _add_member(guild_id: String, player_id: String, rank: GuildRank,
		actor_id: String = "", action: String = "member_joined", detail: Dictionary = {}) -> bool:
	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

	if guild["members"].size() >= MAX_GUILD_SIZE:
		return false

	if _player_guilds.has(player_id):
		return false

	guild["members"].append({
	"id": player_id,
	"rank": rank,
	"joined_at": Time.get_unix_time_from_system()
	})

	_player_guilds[player_id] = guild_id
	var who: String = actor_id if actor_id != "" else player_id
	var what: String = action if action != "" else "member_joined"
	var info: Dictionary = detail.duplicate()
	info["member_id"] = player_id
	info["rank"] = int(rank)
	_commit_guild(guild_id, who, what, info)
	player_joined_guild.emit(guild_id, player_id, rank)

	return true

## Remove member from guild
func remove_member(remover_id: String, target_id: String) -> bool:
	var guild_id : String = _player_guilds.get(remover_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

		# Check if remover has kick permission or is removing self
	var remover_rank := _get_member_rank(guild, remover_id)
	if remover_id != target_id and not _has_permission(remover_rank, Permission.KICK):
		return false

		# Can't kick the guildmaster
	var target_rank := _get_member_rank(guild, target_id)
	if target_rank == GuildRank.GUILDMASTER:
		return false

	# Rows are {id, rank, joined_at}: erase({"id": ...}) never equals one,
	# so it removed nothing and the departed member stayed on the roster.
	var members: Array = guild["members"]
	for i in range(members.size() - 1, -1, -1):
		if members[i] is Dictionary and str(members[i].get("id", "")) == target_id:
			members.remove_at(i)
	_player_guilds.erase(target_id)
	# A seat that left is a stranger again: the next arrival is a new one.
	_announced_online.erase(target_id)
	_commit_guild(guild_id, remover_id, "member_kicked" if remover_id != target_id else "member_left", {"member_id": target_id})

	if remover_id != target_id:
		player_kicked.emit(guild_id, target_id, remover_id)
		# Frame-level dispatch to the kicked member. PLAYER_WARNED is
		# the right kind: an officer (a player, not the system) acted
		# against the kicked member, and the message reads as a notice
		# rather than a security block. Dedupe on (target, guild_id)
		# so a UI double-fire (officer re-clicks "kick") collapses.
		_notify_player(
			target_id,
			"You were removed from the guild by %s." % remover_id,
			NotifKind.PLAYER_WARNED,
			"kick:%s" % guild_id
		)
	else:
		player_left_guild.emit(guild_id, target_id, "Left guild")

	return true

## Leave guild
func leave_guild(player_id: String) -> bool:
	return remove_member(player_id, player_id)

## Change member rank
func change_rank(changer_id: String, target_id: String, new_rank: GuildRank) -> bool:
	var guild_id : String = _player_guilds.get(changer_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

	var changer_rank := _get_member_rank(guild, changer_id)

		# Can only promote/demote to ranks at or below your own rank
	if not _has_permission(changer_rank, Permission.PROMOTE if new_rank < changer_rank else Permission.DEMOTE):
		return false

	var old_rank := _get_member_rank(guild, target_id)

		# Can't change guildmaster rank
	if old_rank == GuildRank.GUILDMASTER:
		return false

		# Update member
	for member in guild["members"]:
		if member["id"] == target_id:
			member["rank"] = new_rank
			_commit_guild(guild_id, changer_id, "rank_changed", {"member_id": target_id, "old_rank": int(old_rank), "new_rank": int(new_rank)})
			rank_changed.emit(guild_id, target_id, old_rank, new_rank)
			return true

	return false

## Transfer guild leadership
func transfer_leadership(current_leader_id: String, new_leader_id: String) -> bool:
	var guild_id : String = _player_guilds.get(current_leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != current_leader_id:
		return false

		# Verify new leader is a member
	var new_rank := _get_member_rank(guild, new_leader_id)
	if new_rank == -1:
		return false

		# Update leader
	guild["leader_id"] = new_leader_id

		# Update ranks
	for member in guild["members"]:
		if member["id"] == current_leader_id:
			member["rank"] = GuildRank.OFFICER
		elif member["id"] == new_leader_id:
			member["rank"] = GuildRank.GUILDMASTER
	_commit_guild(guild_id, current_leader_id, "leader_transferred", {"old_leader_id": current_leader_id, "new_leader_id": new_leader_id})

	leader_changed.emit(guild_id, current_leader_id, new_leader_id)
	GameLog.info("GuildService: Leadership transferred from %s to %s" % [current_leader_id, new_leader_id])

	return true

## Get member rank
func _get_member_rank(guild: Dictionary, player_id: String) -> GuildRank:
	for member in guild["members"]:
		if member["id"] == player_id:
			return member["rank"]
	return -1

## Check if player has permission
func _has_permission(rank: GuildRank, permission: int) -> bool:
	var perms = _rank_permissions.get(rank, 0)
	return (perms & permission) != 0

## Claim a territory for a guild. MANAGE_GVG is the gate; the caller must be
## a guild member whose rank carries it. TerritoryService owns the state.
func claim_territory(guild_id: String, player_id: String, territory_id: String) -> bool:
	var guild: Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return false
	var rank: int = _get_member_rank(guild, player_id)
	if rank == -1 or not _has_permission(rank, Permission.MANAGE_GVG):
		GameLog.warn("GuildService: %s lacks MANAGE_GVG for territory %s" % [player_id, territory_id])
		return false
	var territory_service = _territory_service()
	if territory_service == null:
		return false
	var claimed: bool = territory_service.claim(
		territory_id, TerritoryData.Controller.GUILD, guild_id, 50
	)
	if claimed:
		GameLog.info("GuildService: %s claimed territory %s" % [guild_id, territory_id])
	return claimed

## Read back the territories this guild controls (UI / roster surface).
func get_guild_territories(guild_id: String) -> Array:
	var territory_service = _territory_service()
	if territory_service == null:
		return []
	return territory_service.territories_for_guild(guild_id)

func _territory_service():
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("TerritoryService"))

## Create alliance
func create_alliance(leader_id: String, name: String) -> String:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return ""

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != leader_id:
		return ""

		# Check if already in alliance
	if guild["alliance_id"] != "":
		return ""

	var alliance_id := "alliance_%d" % Time.get_ticks_msec()

	_alliances[alliance_id] = {
	"id": alliance_id,
	"name": name,
	"guild_ids": [guild_id]
	}

	guild["alliance_id"] = alliance_id
	alliance_created.emit(alliance_id, name, [guild_id])
	GameLog.info("GuildService: Created alliance %s" % alliance_id)

	return alliance_id

## Invite guild to alliance
func invite_to_alliance(inviter_id: String, target_guild_id: String) -> bool:
	var guild_id : String = _player_guilds.get(inviter_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != inviter_id:
		return false

	if guild["alliance_id"] == "":
		return false

	var alliance: Dictionary = _alliances.get(guild["alliance_id"], {})
	if alliance.is_empty():
		return false

	if alliance["guild_ids"].size() >= MAX_ALLIANCE_SIZE:
		return false

		# Create alliance invite
	var invite_id := str(_next_alliance_invite_id)
	_next_alliance_invite_id += 1
	_pending_alliance_invites[invite_id] = {
	"alliance_id": alliance["id"],
	"from_guild_id": guild_id,
	"to_guild_id": target_guild_id,
	"created_at": Time.get_unix_time_from_system(),
	"expires_at": Time.get_unix_time_from_system() + _INVITE_TIMEOUT_SECONDS
	}
	alliance_invite_sent.emit(alliance["id"], guild_id, target_guild_id)
	GameLog.info("GuildService: Guild %s invited to alliance %s (invite_id: %s)" % [target_guild_id, alliance["id"], invite_id])

	return true

## Join alliance
func join_alliance(leader_id: String, alliance_id: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != leader_id:
		return false

	if guild["alliance_id"] != "":
		return false

	var alliance: Dictionary = _alliances.get(alliance_id, {})
	if alliance.is_empty():
		return false

	if alliance["guild_ids"].size() >= MAX_ALLIANCE_SIZE:
		return false

	alliance["guild_ids"].append(guild_id)
	guild["alliance_id"] = alliance_id
	alliance_guild_joined.emit(alliance_id, guild_id)

	return true

## Leave alliance
func leave_alliance(leader_id: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != leader_id:
		return false

	var alliance_id: String = guild["alliance_id"]
	if alliance_id == "":
		return false

	var alliance: Dictionary = _alliances.get(alliance_id, {})
	if not alliance.is_empty():
		alliance["guild_ids"].erase(guild_id)

		# Disband if only one guild left
		if alliance["guild_ids"].size() <= 1:
			_alliances.erase(alliance_id)
			alliance_disbanded.emit(alliance_id)
		# Update remaining guild
			for remaining_id in alliance["guild_ids"]:
				var remaining_guild: Dictionary = _guilds.get(remaining_id, {})
				if not remaining_guild.is_empty():
					remaining_guild["alliance_id"] = ""

		alliance_guild_left.emit(alliance_id, guild_id)

	guild["alliance_id"] = ""
	return true

## Get guild by ID
func get_guild(guild_id: String) -> Dictionary:
	return _guilds.get(guild_id, {})

## Get player's guild
func get_player_guild(player_id: String) -> Dictionary:
	var guild_id : String = _player_guilds.get(player_id, "")
	return get_guild(guild_id)

## Check if player is in a guild
func is_in_guild(player_id: String) -> bool:
	return _player_guilds.has(player_id)

## Get guild roster
func get_guild_roster(guild_id: String) -> Array:
	var guild : Dictionary = _guilds.get(guild_id, {})
	return guild.get("members", [])

## The roster rows the Guild panel renders: one dictionary per member with a
## resolved display name and a readable rank. GuildUI called this method for a
## whole build, but only get_guild_roster() existed, so every roster drew
## "0 members" in an otherwise healthy guild.
func get_guild_members(guild_id: String) -> Array:
	var rows: Array = []
	for member in get_guild_roster(guild_id):
		if not (member is Dictionary):
			continue
		var mid: String = str(member.get("id", ""))
		var rank_name := "Member"
		match int(member.get("rank", GuildRank.MEMBER)):
			GuildRank.GUILDMASTER:
				rank_name = "Guildmaster"
			GuildRank.OFFICER:
				rank_name = "Officer"
			GuildRank.RECRUIT:
				rank_name = "Recruit"
		rows.append({"id": mid, "name": _member_display_name(mid), "rank": rank_name})
	return rows

## Set guild info
func set_guild_info(leader_id: String, description: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or guild["leader_id"] != leader_id:
		return false

	guild["info"]["description"] = description
	_commit_guild(guild_id, leader_id, "info_updated", {"description": description})
	guild_info_updated.emit(guild_id)

	return true

## Set guild notice
func set_guild_notice(leader_id: String, notice: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

	var rank := _get_member_rank(guild, leader_id)
	if not _has_permission(rank, Permission.MANAGE_NOTICES):
		return false

	guild["notice"] = notice
	_commit_guild(guild_id, leader_id, "notice_updated", {"notice": notice})
	guild_notice_updated.emit(guild_id, notice)

	return true

## Set MOTD
func set_guild_motd(leader_id: String, motd: String) -> bool:
	var guild_id : String = _player_guilds.get(leader_id, "")
	if guild_id == "":
		return false

	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false

	var rank := _get_member_rank(guild, leader_id)
	if not _has_permission(rank, Permission.MANAGE_NOTICES):
		return false

	guild["motd"] = motd
	_commit_guild(guild_id, leader_id, "motd_updated", {"motd": motd})
	guildMOTD_updated.emit(guild_id, motd)

	return true

## Get alliance info
func get_alliance(alliance_id: String) -> Dictionary:
	return _alliances.get(alliance_id, {})

## Get guild's alliance
func get_guild_alliance(guild_id: String) -> Dictionary:
	var guild : Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return {}
	return get_alliance(guild.get("alliance_id", ""))

# ============ GUILD BANK ============

## Initialize guild bank
func _init_guild_bank(guild: Dictionary) -> void:
	if not guild.has("bank"):
		guild["bank"] = {"gold": 0, "items": [], "logs": []}
		guild["bank_tabs"] = [{"name": "Main", "size": 98, "unlocked": true}]

## Get guild bank
func get_guild_bank(guild_id: String) -> Dictionary:
	var guild : Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return {}
	if not guild.has("bank"):
		_init_guild_bank(guild)
	return guild.get("bank", {})

## Deposit gold to guild bank
func deposit_gold(player_id: String, amount: int) -> bool:
	var guild_id : String = _player_guilds.get(player_id, "")
	if guild_id == "":
		return false
	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false
	if not guild.has("bank"):
		_init_guild_bank(guild)
	guild["bank"]["gold"] += amount
	_log_bank_transaction(guild, "deposit_gold", player_id, {"amount": amount})
	_commit_guild(guild_id, player_id, "bank_deposit_gold", {"amount": amount})
	GameLog.info("GuildService: %s deposited %d gold" % [player_id, amount])
	return true

## Withdraw gold from guild bank
func withdraw_gold(player_id: String, amount: int) -> bool:
	var guild_id : String = _player_guilds.get(player_id, "")
	if guild_id == "":
		return false
	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false
	if not guild.has("bank"):
		_init_guild_bank(guild)
	if guild["bank"]["gold"] < amount:
		return false
	guild["bank"]["gold"] -= amount
	_log_bank_transaction(guild, "withdraw_gold", player_id, {"amount": amount})
	_commit_guild(guild_id, player_id, "bank_withdraw_gold", {"amount": amount})
	return true

## Deposit item to guild bank
func deposit_item(player_id: String, item_id: String, quantity: int, tab_index: int = 0) -> bool:
	var guild_id : String = _player_guilds.get(player_id, "")
	if guild_id == "":
		return false
	var guild : Dictionary = _guilds.get(guild_id)
	if not guild:
		return false
	if not guild.has("bank"):
		_init_guild_bank(guild)
	var items: Array = guild["bank"]["items"]
	for item in items:
		if item["item_id"] == item_id:
			item["quantity"] += quantity
			_log_bank_transaction(guild, "deposit_item", player_id, {"item_id": item_id, "quantity": quantity})
			_commit_guild(guild_id, player_id, "bank_deposit_item", {"item_id": item_id, "quantity": quantity, "tab": tab_index})
			return true
	items.append({"item_id": item_id, "quantity": quantity, "deposited_by": player_id, "deposited_at": Time.get_unix_time_from_system(), "tab": tab_index})
	_log_bank_transaction(guild, "deposit_item", player_id, {"item_id": item_id, "quantity": quantity})
	_commit_guild(guild_id, player_id, "bank_deposit_item", {"item_id": item_id, "quantity": quantity, "tab": tab_index})
	return true

## Withdraw item from guild bank
func withdraw_item(player_id: String, item_id: String, quantity: int) -> bool:
	var guild_id : String = _player_guilds.get(player_id, "")
	if guild_id == "":
		return false
	var guild : Dictionary = _guilds.get(guild_id)
	if not guild or not guild.has("bank"):
		return false
	var items: Array = guild["bank"]["items"]
	for i in range(items.size()):
		var item: Dictionary = items[i]
		if item["item_id"] == item_id and item["quantity"] >= quantity:
			item["quantity"] -= quantity
			if item["quantity"] <= 0:
				items.remove_at(i)
			_log_bank_transaction(guild, "withdraw_item", player_id, {"item_id": item_id, "quantity": quantity})
			_commit_guild(guild_id, player_id, "bank_withdraw_item", {"item_id": item_id, "quantity": quantity})
			return true
	return false

## Get bank items for a tab
func get_bank_items(guild_id: String, tab_index: int = 0) -> Array:
	var guild : Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return []
	var items: Array = guild.get("bank", {}).get("items", [])
	var tab_items: Array = []
	for item in items:
		if item.get("tab", 0) == tab_index:
			tab_items.append(item)
	return tab_items

## Get bank gold
func get_bank_gold(guild_id: String) -> int:
	var guild : Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return 0
	return guild.get("bank", {}).get("gold", 0)

## Get bank logs
func get_bank_logs(guild_id: String, limit: int = 20) -> Array:
	var guild : Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return []
	var logs: Array = guild.get("bank", {}).get("logs", [])
	return logs.slice(max(0, logs.size() - limit), logs.size())

## Log bank transaction
func _log_bank_transaction(guild: Dictionary, transaction_type: String, player_id: String, data: Dictionary) -> void:
	if not guild.has("bank"):
		return
	var logs: Array = guild["bank"]["logs"]
	logs.append({"type": transaction_type, "player_id": player_id, "data": data, "timestamp": Time.get_unix_time_from_system()})
	while logs.size() > 100:
		logs.pop_at(0)

## ============================================================================
## PLAYER NOTIFICATIONS
## ============================================================================

## Send notification to player. Defaults to SECURITY_BLOCKED because
## today's call sites (e.g. bank deposit failures) surface as warnings
## a player needs to act on; callers can override.
func _notify_player(player_id: String, message: String, kind: int = NotifKind.SECURITY_BLOCKED, dedupe_key_suffix: String = "guild") -> void:
	if is_instance_valid(NotificationService):
		NotificationService.notify(
			kind,
			message,
			"GuildService",
			"guild_notif:%s:%s:%s" % [player_id, dedupe_key_suffix, message.hash()],
			{"player_id": player_id},
			player_id
		)
		GameLog.debug("GuildService: Notified %s: %s" % [player_id, message])

## == Persistence ============================================================
##
## One durable home: the named "guilds" store (DictStore + adapters, listed in
## BackendFactory.DURABLE_STORES). One row per guild under "guild:<id>".
## The row carries roster, ranks, rank_permissions, info, settings, notice,
## motd, bank, pending applications, pending guild invites and the bounded
## audit trail. Every durable change goes through ONE write path
## (_commit_guild) that appends one audit entry {who, what, when, detail} and
## writes the whole row in one set_kv call. A crash mid-write leaves either
## the last whole row or a torn row; the loader refuses a broken row whole
## (whole guild loads, or it is flagged and left unloaded, row kept).

func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

func _append_audit(guild: Dictionary, who: String, what: String, detail: Dictionary = {}) -> void:
	var trail: Array = guild.get("audit", []) if guild.get("audit", []) is Array else []
	trail.append({
		"who": who,
		"what": what,
		"when": Time.get_unix_time_from_system(),
		"detail": detail.duplicate(true)
	})
	while trail.size() > AUDIT_MAX:
		trail.pop_front()
	guild["audit"] = trail

## Pending guild invites that belong to one guild, as row-shaped dictionaries
## (each carries its own id). Mirrored into the guild row on every commit so an
## invite is durable through the same single write as the guild it points at.
func _guild_invites(guild_id: String) -> Array:
	var rows: Array = []
	for invite_id in _pending_guild_invites.keys():
		var inv: Dictionary = _pending_guild_invites[invite_id]
		if str(inv.get("guild_id", "")) != guild_id:
			continue
		var row: Dictionary = inv.duplicate(true)
		row["id"] = str(invite_id)
		rows.append(row)
	return rows

## The ONE write path for a durable guild change. Appends the audit entry and
## stores the whole guild row once; no caller writes a guild row any other way.
func _commit_guild(guild_id: String, who: String, what: String, detail: Dictionary = {}) -> void:
	var guild: Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return
	guild["v"] = _ROW_VERSION
	guild["applications"] = (_pending_applications.get(guild_id, []) as Array).duplicate(true)
	guild["invites"] = _guild_invites(guild_id)
	_append_audit(guild, who, what, detail)
	_store().set_kv(_kv_prefix + guild_id, guild)

## Audit trail for one guild, oldest-to-newest tail, optionally including a
## disbanded guild's tombstone history. Each row: {who, what, when, detail}.
func get_guild_audit(guild_id: String, limit: int = 20) -> Array:
	var trail = []
	if _guilds.has(guild_id):
		trail = _guilds[guild_id].get("audit", [])
	elif _archived_audits.has(guild_id):
		trail = _archived_audits[guild_id]
	if not (trail is Array):
		return []
	var start: int = max(0, (trail as Array).size() - limit)
	return (trail as Array).slice(start, (trail as Array).size()).duplicate(true)

## Guild ids the loader refused (corrupt/torn rows), and the refusal by id.
func get_corrupt_guild_ids() -> Array:
	return _corrupt_guilds.keys()

func get_load_refusal(guild_id: String) -> Dictionary:
	return _corrupt_guilds.get(guild_id, {})

func is_guild_flagged(guild_id: String) -> bool:
	return _corrupt_guilds.has(guild_id)

func _load_guilds() -> void:
	var store := _store()
	_guilds = {}
	_player_guilds = {}
	_pending_applications = {}
	_pending_guild_invites = {}
	_corrupt_guilds = {}
	_archived_audits = {}
	var keys: Array = store.all_keys()
	# Guild rows are "guild:<guild_id>" and guild ids carry no colon
	# ("guild_<tag>_<ms>"). The old filter wanted THREE colon parts, so it
	# skipped every real guild row (no guild ever survived a restart) and
	# would have read "guild:invite:<id>" rows as guilds instead.
	var guild_keys: Array = []
	for key in keys:
		var k := str(key)
		if k.begins_with(_kv_prefix) and not k.begins_with(_kv_prefix + "invite:"):
			guild_keys.append(k)

	if guild_keys.is_empty():
		return
	var results: Dictionary = store.get_many(guild_keys)
	# player_id -> [{guild_id, at}] for every roster a player sits in.
	var seats: Dictionary = {}
	for key in guild_keys:
		var guild_id: String = key.substr(_kv_prefix.length())
		var data = results.get(key, null)
		if data is Dictionary:
			var row: Dictionary = data
			if bool(row.get("disbanded", false)):
				# Disband tombstone: keep its audit trail, never load a guild.
				var tomb_v = row.get("v", 0)
				if (tomb_v is int or tomb_v is float) and int(tomb_v) >= _ROW_VERSION:
					var tomb_audit = row.get("audit", [])
					if tomb_audit is Array:
						_archived_audits[guild_id] = tomb_audit
				continue
			# Unstamped rows are legacy creation snapshots: the old code wrote
			# one per create_guild and never updated or erased it, so a store
			# holds every guild ever made, each with only its leader. Loading
			# them put a leader in several rosters and left ghost guilds no
			# one could disband. Drop and erase them.
			var stamp = row.get("v", null)
			if stamp == null or ((stamp is int or stamp is float) and int(stamp) < _ROW_VERSION):
				store.erase(key)
				continue
		var reason: String = _validate_guild_row(guild_id, data)
		if reason != "":
			_refuse_guild_row(guild_id, key, reason)
			continue
		var guild: Dictionary = _normalize_guild_row(data)
		_guilds[guild_id] = guild
		# Alliances are runtime-only (never persisted): a stored
		# alliance_id would point at nothing and block every later
		# create/join, so a reloaded guild starts unallied.
		if not _alliances.has(str(guild.get("alliance_id", ""))):
			guild["alliance_id"] = ""
		var info: Dictionary = guild.get("info", {})
		var created_at: float = float(info.get("created_at", 0.0))
		for member in guild.get("members", []):
			member["rank"] = int(member.get("rank", GuildRank.RECRUIT))
			var pid := str(member["id"])
			var at: float = float(member.get("joined_at", created_at))
			if not seats.has(pid):
				seats[pid] = []
			seats[pid].append({"guild_id": guild_id, "at": at})
		# Pending applications and guild invites ride the row too.
		_pending_applications[guild_id] = guild.get("applications", []).duplicate(true)
		for inv in guild.get("invites", []):
			if not (inv is Dictionary):
				continue
			var invite_id := str(inv.get("id", ""))
			if invite_id == "":
				continue
			_pending_guild_invites[invite_id] = inv
			if invite_id.is_valid_int():
				_next_invite_id = max(_next_invite_id, int(invite_id) + 1)

	# A player belongs to one guild. Should stamped rows still disagree,
	# keep the newest seat (joined_at, else the guild's created_at) and
	# take the player off the others.
	var touched: Dictionary = {}
	for pid in seats.keys():
		var list: Array = seats[pid]
		var keep: Dictionary = list[0]
		for seat in list:
			if float(seat["at"]) > float(keep["at"]):
				keep = seat
		_player_guilds[pid] = keep["guild_id"]
		for seat in list:
			if seat["guild_id"] != keep["guild_id"]:
				_drop_loaded_member(seat["guild_id"], pid)
				touched[seat["guild_id"]] = true
	for guild_id in touched.keys():
		if _guilds.has(guild_id):
			_commit_guild(guild_id, "system", "roster_repaired", {"reason": "duplicate seat"})
		else:
			store.erase(_kv_prefix + guild_id)

## Refuse one broken row: the guild is flagged and left unloaded; the stored
## row is KEPT so an operator can inspect or repair it, rather than wiped.
func _refuse_guild_row(guild_id: String, key: String, reason: String) -> void:
	_corrupt_guilds[guild_id] = {"key": key, "reason": reason, "flagged_at": Time.get_unix_time_from_system()}
	GameLog.error("GuildService: guild row %s refused (corrupt): %s; guild left unloaded, row kept" % [key, reason])
	push_warning("GuildService: guild row %s refused (corrupt): %s" % [key, reason])
	guild_load_refused.emit(guild_id, reason)

## Validate a stored guild row WHOLE. Returns "" when every field present is
## well-formed and the roster/leader core is sound, else a named reason.
## Missing optional sections (bank/audit/applications/invites) are rebuilt by
## _normalize_guild_row, never a refusal.
func _validate_guild_row(guild_id: String, data) -> String:
	if not (data is Dictionary):
		return "row is not a dictionary (raw value: %s)" % (str(data).substr(0, 40) if data != null else "null")
	var d: Dictionary = data
	var stamp = d.get("v", null)
	if stamp == null or not (stamp is int or stamp is float):
		return "row version is missing or not a number"
	if int(stamp) != _ROW_VERSION:
		return "row version %s is not %d" % [str(stamp), _ROW_VERSION]
	if not (d.get("id") is String) or str(d.get("id")) != guild_id:
		return "id does not match the key (%s)" % str(d.get("id"))
	if not (d.get("name") is String) or str(d.get("name")).strip_edges() == "":
		return "name is missing or not a string"
	if not (d.get("tag") is String) or str(d.get("tag")).strip_edges() == "":
		return "tag is missing or not a string"
	if not (d.get("leader_id") is String) or str(d.get("leader_id")) == "":
		return "leader_id is missing or not a string"
	var members = d.get("members", null)
	if not (members is Array) or (members as Array).is_empty():
		return "members is missing, empty or not an array"
	var seen: Dictionary = {}
	for row in members:
		if not (row is Dictionary):
			return "a member row is not a dictionary"
		var mid = row.get("id", null)
		if not (mid is String) or str(mid) == "":
			return "a member row has no string id"
		if seen.has(str(mid)):
			return "duplicate member %s" % str(mid)
		seen[str(mid)] = true
		var rank = row.get("rank", null)
		if not (rank is int or rank is float) or int(rank) < int(GuildRank.GUILDMASTER) or int(rank) > int(GuildRank.RECRUIT):
			return "member %s has an invalid rank (%s)" % [str(mid), str(rank)]
		if row.has("joined_at") and not (row.get("joined_at") is int or row.get("joined_at") is float):
			return "member %s has a non-numeric joined_at" % str(mid)
	if not seen.has(str(d.get("leader_id"))):
		return "leader %s is not on the roster" % str(d.get("leader_id"))
	for field in ["ranks", "rank_permissions", "info", "settings"]:
		if d.has(field) and not (d.get(field) is Dictionary):
			return "%s is not a dictionary" % field
	if d.has("bank"):
		var bank = d.get("bank", null)
		if not (bank is Dictionary):
			return "bank is not a dictionary"
		var gold = bank.get("gold", 0)
		if not (gold is int or gold is float):
			return "bank.gold is not a number"
		if not (bank.get("items", []) is Array):
			return "bank.items is not an array"
		if not (bank.get("logs", []) is Array):
			return "bank.logs is not an array"
		for item in bank.get("items", []):
			if not (item is Dictionary) or not (item.get("item_id") is String):
				return "a bank item row is malformed"
			var qty = item.get("quantity", null)
			if not (qty is int or qty is float):
				return "a bank item row has a non-numeric quantity"
	for field in ["applications", "invites", "audit"]:
		if d.has(field) and not (d.get(field) is Array):
			return "%s is not an array" % field
	for app in d.get("applications", []):
		if not (app is Dictionary) or not (app.get("id") is String) or str(app.get("id")) == "":
			return "an application row is malformed"
	for app in d.get("invites", []):
		if not (app is Dictionary) or not (app.get("id") is String) or str(app.get("id")) == "":
			return "an invite row is malformed"
		if not (app.get("guild_id") is String) or not (app.get("to_id") is String):
			return "an invite row has no guild or recipient"
	for entry in d.get("audit", []):
		if not (entry is Dictionary) or not entry.has("who") or not entry.has("what") or not (entry.get("when") is int or entry.get("when") is float):
			return "an audit entry is malformed"
	for field in ["notice", "motd", "alliance_id"]:
		if d.has(field) and not (d.get(field) is String):
			return "%s is not a string" % field
	return ""

## Restore the JSON shape to the runtime shape: ints back to int, missing
## optional sections rebuilt with their defaults, numeric rank keys back to
## int keys.
func _normalize_guild_row(data: Dictionary) -> Dictionary:
	var d: Dictionary = data
	if not d.has("ranks") or not (d["ranks"] is Dictionary):
		d["ranks"] = _get_default_ranks()
	else:
		var ranks_out: Dictionary = {}
		for k in (d["ranks"] as Dictionary).keys():
			var rank_key = int(str(k)) if (k is String and str(k).is_valid_int()) else k
			ranks_out[rank_key] = str((d["ranks"] as Dictionary)[k])
		d["ranks"] = ranks_out
	if not d.has("rank_permissions") or not (d["rank_permissions"] is Dictionary):
		d["rank_permissions"] = _rank_permissions.duplicate()
	else:
		var perms_out: Dictionary = {}
		for k in (d["rank_permissions"] as Dictionary).keys():
			var perm_key = int(str(k)) if (k is String and str(k).is_valid_int()) else k
			perms_out[perm_key] = int((d["rank_permissions"] as Dictionary)[k])
		d["rank_permissions"] = perms_out
	var info: Dictionary = d.get("info", {}) if d.get("info", {}) is Dictionary else {}
	info["description"] = str(info.get("description", ""))
	info["level"] = int(info.get("level", 1))
	info["experience"] = int(info.get("experience", 0))
	info["gold"] = int(info.get("gold", 0))
	info["created_at"] = float(info.get("created_at", 0.0))
	d["info"] = info
	var settings: Dictionary = d.get("settings", {}) if d.get("settings", {}) is Dictionary else {}
	if not settings.has("min_invite_rank"):
		settings["min_invite_rank"] = int(GuildRank.RECRUIT)
	settings["min_invite_rank"] = int(settings["min_invite_rank"])
	if not settings.has("public_applications"):
		settings["public_applications"] = true
	if not settings.has("allow_alts"):
		settings["allow_alts"] = true
	d["settings"] = settings
	if not d.has("notice") or not (d["notice"] is String):
		d["notice"] = ""
	if not d.has("motd") or not (d["motd"] is String):
		d["motd"] = "Welcome to the guild!"
	if not d.has("alliance_id") or not (d["alliance_id"] is String):
		d["alliance_id"] = ""
	if not d.has("applications") or not (d["applications"] is Array):
		d["applications"] = []
	if not d.has("invites") or not (d["invites"] is Array):
		d["invites"] = []
	if not d.has("audit") or not (d["audit"] is Array):
		d["audit"] = []
	else:
		for entry in d["audit"]:
			if entry is Dictionary:
				entry["when"] = float(entry.get("when", 0.0))
	if d.has("bank") and d["bank"] is Dictionary:
		var bank: Dictionary = d["bank"]
		bank["gold"] = int(bank.get("gold", 0))
		if not (bank.get("items", null) is Array):
			bank["items"] = []
		if not (bank.get("logs", null) is Array):
			bank["logs"] = []
		for item in bank["items"]:
			if item is Dictionary:
				item["quantity"] = int(item.get("quantity", 0))
				item["tab"] = int(item.get("tab", 0))
	d["v"] = _ROW_VERSION
	return d


## Take player_id off a loaded guild's roster (load-time repair). A guild
## left with no members is removed; one that lost its leader passes the
## lead to its highest-ranked, longest-standing member.
func _drop_loaded_member(guild_id: String, player_id: String) -> void:
	var guild: Dictionary = _guilds.get(guild_id, {})
	if guild.is_empty():
		return
	var members: Array = guild.get("members", [])
	for i in range(members.size() - 1, -1, -1):
		if members[i] is Dictionary and str(members[i].get("id", "")) == player_id:
			members.remove_at(i)
	if members.is_empty():
		_guilds.erase(guild_id)
		return
	if str(guild.get("leader_id", "")) != player_id:
		return
	var heir: Dictionary = members[0]
	for m in members:
		var r := int(m.get("rank", GuildRank.RECRUIT))
		var hr := int(heir.get("rank", GuildRank.RECRUIT))
		if r < hr or (r == hr and float(m.get("joined_at", 0.0)) < float(heir.get("joined_at", 0.0))):
			heir = m
	heir["rank"] = GuildRank.GUILDMASTER
	guild["leader_id"] = str(heir.get("id", ""))

## Bulk flush: rewrites every live guild row (and its mirrored applications
## and invites) into the named store without appending an audit entry.
func persist_all() -> void:
	var store := _store()
	for guild_id in _guilds.keys():
		var guild: Dictionary = _guilds[guild_id]
		guild["v"] = _ROW_VERSION
		guild["applications"] = (_pending_applications.get(guild_id, []) as Array).duplicate(true)
		guild["invites"] = _guild_invites(guild_id)
		store.set_kv(_kv_prefix + guild_id, guild)
