## FactionManager - Faction relationships and war management
## Handles faction reputation, war declarations, and guild alliances
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const Faction = preload("res://core/schemas/faction.gd")
const TitleDataScript = preload("res://core/schemas/title_data.gd")
# All factions (faction_id -> Faction)
var _factions: Dictionary = {}

# Player reputation per faction (player_id -> {faction_id: reputation})
var _player_reputations: Dictionary = {}

# Authored reputation sources (source_id -> ReputationSourceData), read from
# DataService on first use.
var _reputation_sources: Dictionary = {}
var _sources_loaded: bool = false

# Per-player source receipts (player_id -> source_id -> {last_unix, count}).
# Persisted through DictStore under "faction:source:<player_id>" (round 25).
var _source_states: Dictionary = {}

# Active wars (faction1_id -> faction2_id -> war_data)
var _active_wars: Dictionary = {}

# Guild alliances (guild_id -> [faction_ids])
var _guild_alliances: Dictionary = {}

# War declaration cooldowns (faction_id -> timestamp)
var _war_cooldowns: Dictionary = {}

## DictStore key prefix
const _kv_prefix := "faction:"

## The named store this service's rows live in (T0G0F9-SYN-GKV0M).
## Reputation is earned over hours and gates vendors, quests and
## war; a restart that resets it rewinds the player's standing.
## The unnamed "default" store is plain memory on a memory backend, so a row
## written there died with the client process -- the bag/vault defect one round
## over.
const STORE_NAME: String = "factions"

const WAR_COOLDOWN_HOURS: int = 24
const WAR_DECLARATION_COST: int = 10000  # Gold cost to declare war

signal faction_loaded(faction: Faction)
signal war_declared(faction1: Faction, faction2: Faction)
signal war_ended(faction1: Faction, faction2: Faction)
signal reputation_changed(player_id: String, faction_id: String, old_rep: int, new_rep: int)
signal alliance_formed(guild_id: String, faction: Faction)
signal alliance_broken(guild_id: String, faction: Faction)

# Frame-level notification dispatch (see game/core/notifications/).
# Faction events broadcast server-wide (war/peace) or target a single
# player (rep changes). Dedupe is keyed on (kind, target, identifier)
# so rep ticks during a long quest don't flood the toast panel.
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

func _emit_faction(
	kind: int,
	message: String,
	dedupe_key: String,
	data: Dictionary,
	recipient: String = ""
) -> void:
	if not is_instance_valid(NotificationService):
		return
	# notify() handles both broadcast and per-player routing internally.
	# A blank recipient is broadcast; a real recipient is targeted.
	NotificationService.notify(
		kind,
		message,
		"FactionManager",
		dedupe_key,
		data,
		recipient
	)

func _ready() -> void:
	GameLog.info("FactionManager: Ready")
	_load_factions()

func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

## Load all factions from data
func load_factions() -> void:
	var data_service = DataService
	if not data_service:
		GameLog.warn("FactionManager: DataService not available")
		return

	var faction_data_list: Array = data_service.get_all_factions()
	for faction_data in faction_data_list:
		register_faction(faction_data)

	GameLog.info("FactionManager: Loaded %d factions" % _factions.size())

## Register a faction
func register_faction(faction: Faction) -> void:
	if faction == null:
		return

	_factions[faction.id] = faction
	faction_loaded.emit(faction)
	GameLog.debug("FactionManager: Registered faction %s" % faction.id)

## Get faction by ID
func get_faction(faction_id: String) -> Faction:
	return _factions.get(faction_id)

## Get all factions
func get_all_factions() -> Array:
	return _factions.values()

## Get faction relation between two factions
func get_relation(faction1_id: String, faction2_id: String) -> Faction.Relation:
	var faction1 = _factions.get(faction1_id)
	var faction2 = _factions.get(faction2_id)

	if faction1 == null or faction2 == null:
		return Faction.Relation.NEUTRAL

	# Check if at war
	if is_at_war(faction1_id, faction2_id):
		return Faction.Relation.HOSTILE

	# Check explicit relations
	if faction1.relations.has(faction2_id):
		return faction1.relations[faction2_id]

	# Check species-based auto-alliance
	return faction1.get_relation(faction2_id)

## Check if two factions are at war
func is_at_war(faction1_id: String, faction2_id: String) -> bool:
	if not _active_wars.has(faction1_id):
		return false
	return _active_wars[faction1_id].has(faction2_id)

## Declare war between factions. An optional territory_id puts that
## territory at stake: the war becomes its active contest.
func declare_war(faction1_id: String, faction2_id: String, attacker_id: String = "", territory_id: String = "") -> bool:
	var faction1 = _factions.get(faction1_id)
	var faction2 = _factions.get(faction2_id)

	if faction1 == null or faction2 == null:
		GameLog.warn("FactionManager: Cannot declare war, faction not found")
		return false

	# Check cooldowns
	if is_on_cooldown(faction1_id) or is_on_cooldown(faction2_id):
		GameLog.info("FactionManager: War declaration on cooldown for %s or %s" % [faction1_id, faction2_id])
		return false

	# Already at war
	if is_at_war(faction1_id, faction2_id):
		GameLog.info("FactionManager: %s and %s are already at war" % [faction1_id, faction2_id])
		return false

	# Set war data
	if not _active_wars.has(faction1_id):
		_active_wars[faction1_id] = {}

	_active_wars[faction1_id][faction2_id] = {
		"started_at": Time.get_ticks_msec(),
		"started_by": attacker_id,
		"declarations": 1
	}

	# Bidirectional (for easier lookup)
	if not _active_wars.has(faction2_id):
		_active_wars[faction2_id] = {}
	_active_wars[faction2_id][faction1_id] = {
		"started_at": Time.get_ticks_msec(),
		"started_by": attacker_id,
		"declarations": 1
	}

	# Set cooldown
	_war_cooldowns[faction1_id] = Time.get_ticks_msec() + (WAR_COOLDOWN_HOURS * 60 * 60 * 1000)

	# Update faction relations
	faction1.set_relation(faction2_id, Faction.Relation.HOSTILE)
	faction2.set_relation(faction1_id, Faction.Relation.HOSTILE)

	war_declared.emit(faction1, faction2)
	GameLog.info("FactionManager: WAR declared between %s and %s" % [faction1_id, faction2_id])
	if territory_id != "":
		var territory_service = _territory_service()
		if territory_service:
			territory_service.contest(
				territory_id, "war:%s:%s" % [faction1_id, faction2_id], faction1_id, faction2_id
			)

	# Frame-level toast. Dedupe on the war pair so a re-emit during the same
	# 5s window (e.g. multiple systems reacting to the same event) collapses
	# to one toast.
	_emit_faction(
		NotifKind.FACTION_CHANGED,
		"FACTION WAR: %s has declared war on %s!" % [faction1.display_name, faction2.display_name],
		"war:%s:%s" % [faction1_id, faction2_id],
		{"faction1": faction1_id, "faction2": faction2_id, "attacker_id": attacker_id, "event": "war_declared"}
	)

	return true

## End war between factions. Any territory contested by this pair resolves
## to its strongest claimant.
func end_war(faction1_id: String, faction2_id: String) -> bool:
	if not is_at_war(faction1_id, faction2_id):
		return false

	var faction1 = _factions.get(faction1_id)
	var faction2 = _factions.get(faction2_id)

	if _active_wars.has(faction1_id):
		_active_wars[faction1_id].erase(faction2_id)
	if _active_wars.has(faction2_id):
		_active_wars[faction2_id].erase(faction1_id)

	# Reset to neutral
	if faction1:
		faction1.set_relation(faction2_id, Faction.Relation.NEUTRAL)
	if faction2:
		faction2.set_relation(faction1_id, Faction.Relation.NEUTRAL)

	war_ended.emit(faction1, faction2)
	GameLog.info("FactionManager: War ended between %s and %s" % [faction1_id, faction2_id])
	var territory_service = _territory_service()
	if territory_service:
		territory_service.resolve_war_between(faction1_id, faction2_id)

	# Frame-level toast.
	_emit_faction(
		NotifKind.FACTION_CHANGED,
		"FACTION PEACE: The war between %s and %s has ended." % [faction1.display_name, faction2.display_name],
		"peace:%s:%s" % [faction1_id, faction2_id],
		{"faction1": faction1_id, "faction2": faction2_id, "event": "war_ended"}
	)

	return true

func _territory_service():
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("TerritoryService"))

## Check if faction is on war declaration cooldown
func is_on_cooldown(faction_id: String) -> bool:
	if not _war_cooldowns.has(faction_id):
		return false
	return Time.get_ticks_msec() < _war_cooldowns[faction_id]

## Get remaining cooldown for war declaration
func get_cooldown_remaining(faction_id: String) -> int:
	if not _war_cooldowns.has(faction_id):
		return 0
	var remaining = _war_cooldowns[faction_id] - Time.get_ticks_msec()
	return max(0, remaining)

## Get war data
func get_war_data(faction1_id: String, faction2_id: String) -> Dictionary:
	if not _active_wars.has(faction1_id):
		return {}
	return _active_wars[faction1_id].get(faction2_id, {})

## Get active wars for a faction
func get_faction_wars(faction_id: String) -> Array:
	var wars: Array = []
	if not _active_wars.has(faction_id):
		return wars

	for enemy_id in _active_wars[faction_id]:
		var enemy = _factions.get(enemy_id)
		if enemy:
			wars.append(enemy)
	return wars

## Player reputation management

## Get player reputation with a faction
func get_reputation(player_id: String, faction_id: String) -> int:
	if not _player_reputations.has(player_id):
		return 0
	return _player_reputations[player_id].get(faction_id, 0)

## == Rival standing (round 26) ===========================================

## The rival faction this faction's gains cost, or "" when it has none.
func rival_faction_id(faction_id: String) -> String:
	var f = _rank_faction(faction_id)
	if f == null or f.get("rival_faction_id") == null:
		return ""
	return str(f.get("rival_faction_id"))

## The stated fraction of a gain the rival loses (0.5 = half).
func rival_loss_fraction(faction_id: String) -> float:
	var f = _rank_faction(faction_id)
	if f == null or f.get("rival_loss_fraction") == null:
		return 0.0
	return float(f.get("rival_loss_fraction"))

## The reputation floor rivalry can never push a rival past (0 = Neutral).
func rival_floor(faction_id: String) -> int:
	var f = _rank_faction(faction_id)
	if f == null or f.get("rival_floor") == null:
		return 0
	return int(f.get("rival_floor"))

## How much standing a rival loses when this faction gains `gain` standing.
## The ONE rule the pane, the dialogue copy, the receipt and the service apply:
## floor(gain * fraction), rounded down; 0 for a loss or a non-gain.
func rival_loss(faction_id: String, gain: int) -> int:
	if gain <= 0 or rival_faction_id(faction_id) == "":
		return 0
	var fraction := rival_loss_fraction(faction_id)
	if fraction <= 0.0:
		return 0
	return int(floor(float(gain) * fraction))

## Plain-word rival line for the Factions pane (and mirrored by the
## quartermaster and gated-giver copy). It names the rival, the stated
## fraction, the floor, and the exact numbers for every gain in this round:
## the 15-point hand-in, the 40-point coin deed, and the 10/20-point task steps.
func rival_line(faction_id: String, player_id: String = "") -> String:
	var rival_id := rival_faction_id(faction_id)
	if rival_id == "" or rival_loss(faction_id, 40) <= 0:
		return ""
	var rival_name := rival_id
	var rival = _rank_faction(rival_id)
	if rival != null and rival.get("display_name") != null and str(rival.get("display_name")) != "":
		rival_name = str(rival.get("display_name"))
	var floor_val := rival_floor(faction_id)
	var frac := rival_loss_fraction(faction_id)
	var frac_word := "half" if absf(frac - 0.5) < 0.0001 else "%d%%" % int(round(frac * 100.0))
	var out := "Rival: %s. Gains here lower %s by %s, rounded down, never below %d: a 15-point hand-in lowers it by %d, a 40-point deed by %d (a 10-point task step by %d, a 20-point step by %d)." % [
		rival_name, rival_name, frac_word, floor_val,
		rival_loss(faction_id, 15), rival_loss(faction_id, 40),
		rival_loss(faction_id, 10), rival_loss(faction_id, 20),
	]
	if player_id != "":
		out += " %s standing now: %d." % [rival_name, get_reputation(player_id, rival_id)]
	return out

## Apply the rival loss after an actual positive gain. The rival is lowered
## once, directly (never through modify_reputation, so it cannot cascade), and
## stops at the authored floor.
func _apply_rival_loss(player_id: String, faction_id: String, actual_gain: int) -> void:
	var rival_id := rival_faction_id(faction_id)
	var loss := rival_loss(faction_id, actual_gain)
	if rival_id == "" or loss <= 0:
		return
	var floor_val := rival_floor(faction_id)
	var old_rival := get_reputation(player_id, rival_id)
	if old_rival <= floor_val:
		return
	var new_rival := clampi(maxi(floor_val, old_rival - loss), -10000, 10000)
	if new_rival == old_rival:
		return
	if not _player_reputations.has(player_id):
		_player_reputations[player_id] = {}
	_player_reputations[player_id][rival_id] = new_rival
	_persist_reputation(player_id)
	reputation_changed.emit(player_id, rival_id, old_rival, new_rival)
	GameLog.debug("FactionManager: %s reputation with rival %s: %d -> %d (from %s +%d)" % [
		player_id, rival_id, old_rival, new_rival, faction_id, actual_gain])
	var old_rank: String = get_reputation_rank(old_rival, rival_id)
	var new_rank: String = get_reputation_rank(new_rival, rival_id)
	if old_rank != new_rank:
		_emit_faction(
			NotifKind.FACTION_REP_CHANGED,
			"Reputation with %s: %s -> %s" % [rival_id, old_rank, new_rank],
			"rep_rank:%s:%s" % [player_id, new_rank],
			{"faction_id": rival_id, "old_rank": old_rank, "new_rank": new_rank, "old_rep": old_rival, "new_rep": new_rival, "delta": new_rival - old_rival, "rival_of": faction_id},
			player_id
		)

## Modify player reputation with a faction
func modify_reputation(player_id: String, faction_id: String, delta: int) -> void:
	if not _player_reputations.has(player_id):
		_player_reputations[player_id] = {}

	var old_rep = _player_reputations[player_id].get(faction_id, 0)
	var new_rep = clampi(old_rep + delta, -10000, 10000)
	_player_reputations[player_id][faction_id] = new_rep
	_persist_reputation(player_id)

	reputation_changed.emit(player_id, faction_id, old_rep, new_rep)
	GameLog.debug("FactionManager: %s reputation with %s: %d -> %d" % [player_id, faction_id, old_rep, new_rep])

	# Frame-level toast on rank transitions only. A quest chain can tick
	# +5 rep a hundred times; only the moments where the player crosses
	# into a new rank are interesting. Dedupe on the rank.
	var old_rank: String = get_reputation_rank(old_rep, faction_id)
	var new_rank: String = get_reputation_rank(new_rep, faction_id)
	if old_rank != new_rank:
		_emit_faction(
			NotifKind.FACTION_REP_CHANGED,
			"Reputation with %s: %s -> %s" % [faction_id, old_rank, new_rank],
			"rep_rank:%s:%s" % [player_id, new_rank],
			{"faction_id": faction_id, "old_rank": old_rank, "new_rank": new_rank, "old_rep": old_rep, "new_rep": new_rep, "delta": delta},
			player_id
		)

	# Round 16: rank transitions grant the faction's authored rank titles.
	var old_rank_idx: int = rank_index(faction_id, old_rep)
	var new_rank_idx: int = rank_index(faction_id, new_rep)
	if new_rank_idx > old_rank_idx:
		_grant_rank_titles(player_id, faction_id, new_rank_idx)

	# Round 26: only an actual gain (not a loss, not a capped non-gain) costs
	# the rival, by the faction's stated fraction, down to its floor.
	_apply_rival_loss(player_id, faction_id, new_rep - old_rep)

## Set player reputation with a faction
func set_reputation(player_id: String, faction_id: String, value: int) -> void:
	if not _player_reputations.has(player_id):
		_player_reputations[player_id] = {}

	var old_rep = _player_reputations[player_id].get(faction_id, 0)
	var new_val = clampi(value, -10000, 10000)
	_player_reputations[player_id][faction_id] = new_val
	_persist_reputation(player_id)

	reputation_changed.emit(player_id, faction_id, old_rep, new_val)

	# Round 16: a rank gain at any door (set_reputation included) grants titles.
	var old_rank_idx: int = rank_index(faction_id, old_rep)
	var new_rank_idx: int = rank_index(faction_id, new_val)
	if new_rank_idx > old_rank_idx:
		_grant_rank_titles(player_id, faction_id, new_rank_idx)

## The faction record behind a rank lookup: the registered resource first,
## then DataService (a headless probe may not have registered one).
func _rank_faction(faction_id: String):
	if faction_id != "" and _factions.has(faction_id):
		return _factions[faction_id]
	var ds := _data_svc()
	if ds != null and ds.has_method("get_faction"):
		return ds.get_faction(faction_id)
	return null

## Grant every FACTION_RANK title whose authored rank the player has reached.
## The title record carries its faction and rank; TitleService owns persistence
## and emits title_unlocked. A loss never calls this, and _do_unlock ignores a
## repeat, so a rival penalty cannot mint a rival title.
func _grant_rank_titles(player_id: String, faction_id: String, rank_idx: int) -> void:
	if player_id == "" or faction_id == "" or rank_idx <= 0:
		return
	var ml: MainLoop = Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var title_svc = (ml as SceneTree).root.get_node_or_null("TitleService")
	if title_svc == null or not title_svc.has_method("_do_unlock"):
		return
	var ds := _data_svc()
	if ds == null or not ds.has_method("get_all_titles"):
		return
	for title in ds.get_all_titles():
		if title == null:
			continue
		if int(title.get("unlock_method")) != TitleDataScript.UnlockMethod.FACTION_RANK:
			continue
		if str(title.get("unlock_faction")) != faction_id:
			continue
		if rank_idx >= int(title.get("unlock_rank")):
			var tid := str(title.id)
			if not title_svc._has_title(player_id, tid):
				title_svc.call("_do_unlock", player_id, tid)

## Rank rung index for a faction at a reputation (0 at a missing faction).
func rank_index(faction_id: String, reputation: int) -> int:
	var f = _rank_faction(faction_id)
	if f != null and f.has_method("rank_index_for"):
		return int(f.rank_index_for(reputation))
	return 0 if reputation >= 0 else 0

## Rank name for a faction at a reputation, from that faction's authored
## thresholds (round 25). With no faction_id this falls back to the Human
## Alliance ladder so old single-argument callers never crash.
func get_reputation_rank(reputation: int, faction_id: String = "") -> String:
	var f = _rank_faction(faction_id if faction_id != "" else "faction_human")
	if f != null and f.has_method("rank_for"):
		return str(f.rank_for(reputation))
	if reputation >= 0:
		return "Neutral"
	return "Unfriendly"

## Full rank progress for the Factions pane: current, next, remaining.
func get_rank_progress(faction_id: String, reputation: int) -> Dictionary:
	var f = _rank_faction(faction_id)
	if f != null and f.has_method("rank_progress"):
		return f.rank_progress(reputation)
	return {"index": 0, "name": "Neutral", "threshold": 0, "next_name": "", "next_threshold": 0, "remaining": 0, "is_top": true}

## True when the faction stands at its top rank (the discount rank).
func is_top_rank(faction_id: String, reputation: int) -> bool:
	var f = _rank_faction(faction_id)
	if f != null and f.has_method("is_top_rank"):
		return bool(f.is_top_rank(reputation))
	return false

## == Reputation sources (round 25) ==========================================

func _ensure_sources() -> void:
	if _sources_loaded:
		return
	_sources_loaded = true
	_reputation_sources = {}
	var ds := _data_svc()
	if ds == null or not ds.has_method("get_all_reputation_sources"):
		return
	for src in ds.get_all_reputation_sources():
		if src != null and str(src.get("id")) != "":
			_reputation_sources[str(src.get("id"))] = src

## Re-read the authored source catalog (tests after a data reload).
func reload_reputation_sources() -> void:
	_sources_loaded = false
	_ensure_sources()

func get_reputation_source(source_id: String):
	_ensure_sources()
	return _reputation_sources.get(source_id)

func get_all_reputation_sources() -> Array:
	_ensure_sources()
	return _reputation_sources.values()

func get_reputation_sources_for_npc(npc_id: String) -> Array:
	_ensure_sources()
	var out: Array = []
	for src in _reputation_sources.values():
		if str(src.get("npc_id")) == npc_id:
			out.append(src)
	return out

func _now_unix(now_unix: int = 0) -> int:
	return now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())

func _source_entry(player_id: String, source_id: String) -> Dictionary:
	return (_source_states.get(player_id, {}) as Dictionary).get(source_id, {})

## Why this player cannot hand in this source right now, or "" when allowed.
## ONE law shared by the dialogue choice, the action and the receipt test.
func source_refusal(player_id: String, source_id: String, now_unix: int = 0) -> String:
	var src = get_reputation_source(source_id)
	if src == null:
		return "That offering is not on the quartermaster's list."
	if src.has_method("is_valid") and not src.is_valid():
		return "This offering is not configured correctly."
	var state := _source_entry(player_id, source_id)
	var used: int = int(state.get("count", 0))
	var now := _now_unix(now_unix)
	if bool(src.get("once")) and used > 0:
		return "You have already claimed this one-time deed."
	if not bool(src.get("once")) and used > 0:
		var due: int = int(state.get("last_unix", 0)) + int(round(float(src.get("cooldown_hours")) * 3600.0))
		if now < due:
			var wait_h: int = int(ceil(float(due - now) / 3600.0))
			return "The quartermaster will take another offering in %d h." % maxi(1, wait_h)
	var inv = _inv_svc().get_inventory(player_id) if _inv_svc() != null and _inv_svc().has_method("get_inventory") else null
	var have: int = int(inv.count_item(str(src.get("item_id")))) if inv != null and inv.has_method("count_item") else 0
	var need: int = int(src.get("item_qty"))
	if have < need:
		var item_name := str(src.get("item_id"))
		var ds := _data_svc()
		if ds != null and ds.has_method("get_item"):
			var it = ds.get_item(item_name)
			if it != null and str(it.get("display_name")) != "":
				item_name = str(it.get("display_name"))
		return "You need %d %s (you carry %d)." % [need, item_name, have]
	return ""

## True when the source can be turned in right now.
func can_turn_in_source(player_id: String, source_id: String, now_unix: int = 0) -> bool:
	return source_refusal(player_id, source_id, now_unix) == ""

## What the source ledger knows about this player and source, for UI/tests.
func source_status(player_id: String, source_id: String, now_unix: int = 0) -> Dictionary:
	var src = get_reputation_source(source_id)
	if src == null:
		return {}
	var state := _source_entry(player_id, source_id)
	var refusal := source_refusal(player_id, source_id, now_unix)
	return {
		"source_id": source_id,
		"faction_id": str(src.get("faction_id")),
		"once": bool(src.get("once")),
		"cooldown_hours": float(src.get("cooldown_hours")),
		"used": int(state.get("count", 0)),
		"last_unix": int(state.get("last_unix", 0)),
		"can_turn_in": refusal == "",
		"refusal": refusal,
	}

## Take the authored item, add reputation and keep the receipt. Returns
## {success, message, reputation, faction_id, source_id}.
func turn_in_reputation_source(player_id: String, source_id: String, now_unix: int = 0) -> Dictionary:
	var src = get_reputation_source(source_id)
	if src == null:
		return {"success": false, "message": "That offering is not on the quartermaster's list.", "reputation": 0}
	var why := source_refusal(player_id, source_id, now_unix)
	if why != "":
		return {"success": false, "message": why, "reputation": 0}
	var inv = _inv_svc().get_inventory(player_id) if _inv_svc() != null and _inv_svc().has_method("get_inventory") else null
	var need: int = int(src.get("item_qty"))
	if inv == null or not inv.has_method("remove_item_by_id") or not inv.remove_item_by_id(str(src.get("item_id")), need):
		return {"success": false, "message": "The offering could not be handed over.", "reputation": 0}
	var fid := str(src.get("faction_id"))
	var rep: int = int(src.get("reputation"))
	if not _source_states.has(player_id):
		_source_states[player_id] = {}
	var prev: Dictionary = _source_states[player_id].get(source_id, {})
	_source_states[player_id][source_id] = {
		"last_unix": _now_unix(now_unix),
		"count": int(prev.get("count", 0)) + 1,
	}
	_persist_source_states(player_id)
	var rival_id := rival_faction_id(fid)
	var rival_before: int = get_reputation(player_id, rival_id) if rival_id != "" else 0
	modify_reputation(player_id, fid, rep)
	var result := {
		"success": true,
		"message": "Offering accepted: %s +%d" % [fid, rep],
		"reputation": rep,
		"faction_id": fid,
		"source_id": source_id,
	}
	if rival_id != "":
		var rival_after: int = get_reputation(player_id, rival_id)
		result["rival_faction_id"] = rival_id
		result["rival_before"] = rival_before
		result["rival_after"] = rival_after
		result["rival_loss"] = maxi(0, rival_before - rival_after)
	return result

## The ONE door to this service's rows. Every reader and writer goes through
## it, so a row can never be written into a different book than it is read from.
func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

func _persist_source_states(player_id: String) -> void:
	var store := _store()
	if _source_states.has(player_id):
		store.set_kv(_kv_prefix + "source:" + player_id, _source_states[player_id])
	else:
		store.erase(_kv_prefix + "source:" + player_id)

## Guild alliances

## Form alliance between guild and faction
func form_alliance(guild_id: String, faction_id: String) -> bool:
	var faction = _factions.get(faction_id)
	if faction == null:
		return false

	if not _guild_alliances.has(guild_id):
		_guild_alliances[guild_id] = []

	if _guild_alliances[guild_id].has(faction_id):
		return false  # Already allied

	_guild_alliances[guild_id].append(faction_id)
	_persist_alliances(guild_id)
	alliance_formed.emit(guild_id, faction)
	# Frame-level broadcast: alliances affect the whole guild, so the
	# toast is server-wide. Dedupe on the alliance pair.
	_emit_faction(
		NotifKind.FACTION_CHANGED,
		"Guild %s formed an alliance with %s" % [guild_id, faction.display_name],
		"alliance_formed:%s:%s" % [guild_id, faction_id],
		{"guild_id": guild_id, "faction_id": faction_id, "event": "alliance_formed"}
	)
	GameLog.info("FactionManager: Guild %s allied with faction %s" % [guild_id, faction_id])
	return true

## Break alliance between guild and faction
func break_alliance(guild_id: String, faction_id: String) -> bool:
	if not _guild_alliances.has(guild_id):
		return false

	var faction = _factions.get(faction_id)
	if faction == null:
		return false

	_guild_alliances[guild_id].erase(faction_id)
	alliance_broken.emit(guild_id, faction)
	_emit_faction(
		NotifKind.FACTION_CHANGED,
		"Guild %s broke its alliance with %s" % [guild_id, faction.display_name],
		"alliance_broken:%s:%s" % [guild_id, faction_id],
		{"guild_id": guild_id, "faction_id": faction_id, "event": "alliance_broken"}
	)
	GameLog.info("FactionManager: Guild %s broke alliance with faction %s" % [guild_id, faction_id])
	return true

## Get guild alliances
func get_guild_alliances(guild_id: String) -> Array:
	var results: Array = []
	if not _guild_alliances.has(guild_id):
		return results

	for faction_id in _guild_alliances[guild_id]:
		var faction = _factions.get(faction_id)
		if faction:
			results.append(faction)
	return results

## Check if guild is allied with faction
func is_guild_allied(guild_id: String, faction_id: String) -> bool:
	if not _guild_alliances.has(guild_id):
		return false
	return _guild_alliances[guild_id].has(faction_id)

## Can entity attack target based on faction/pvp rules
func can_attack(attacker, target) -> bool:
	# Same entity
	if attacker == target:
		return false

	# Same faction
	if attacker.faction_id != "" and attacker.faction_id == target.faction_id:
		return false

	# Check if at war
	if attacker.faction_id != "" and target.faction_id != "":
		if is_at_war(attacker.faction_id, target.faction_id):
			return true

	# Check zone-based PvP
	var zone_manager = ZoneManager
	if zone_manager:
		return zone_manager.can_pvp(attacker, target)

	return false

## == Persistence ============================================================

func _load_factions() -> void:
	var store := _store()
	_factions = {}
	_player_reputations = {}
	_source_states = {}
	_guild_alliances = {}
	var factions: Dictionary = store.load_prefix(_kv_prefix + "faction:")
	for key in factions:
		_factions[key.substr(_kv_prefix.length() + 8)] = factions[key]
	var reps: Dictionary = store.load_prefix(_kv_prefix + "rep:")
	for key in reps:
		_player_reputations[key.substr(_kv_prefix.length() + 4)] = reps[key]
	var sources: Dictionary = store.load_prefix(_kv_prefix + "source:")
	for key in sources:
		_source_states[key.substr(_kv_prefix.length() + 7)] = sources[key]
	var alliances: Dictionary = store.load_prefix(_kv_prefix + "alliance:")
	for key in alliances:
		_guild_alliances[key.substr(_kv_prefix.length() + 8)] = alliances[key]

func _persist_faction(faction_id: String) -> void:
	var store := _store()
	if _factions.has(faction_id):
		store.set_kv(_kv_prefix + "faction:" + faction_id, _factions[faction_id])
	else:
		store.erase(_kv_prefix + "faction:" + faction_id)

func _persist_reputation(player_id: String) -> void:
	var store := _store()
	if _player_reputations.has(player_id):
		store.set_kv(_kv_prefix + "rep:" + player_id, _player_reputations[player_id])
	else:
		store.erase(_kv_prefix + "rep:" + player_id)

func _persist_alliances(guild_id: String) -> void:
	var store := _store()
	if _guild_alliances.has(guild_id):
		store.set_kv(_kv_prefix + "alliance:" + guild_id, _guild_alliances[guild_id])
	else:
		store.erase(_kv_prefix + "alliance:" + guild_id)
