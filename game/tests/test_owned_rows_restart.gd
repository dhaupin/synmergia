## Gate: the rows a player OWNS cross a real process boundary
## (T0G06V-SYN-2MJ1T, round 5 of the named-store law).
##
## A home, a mailbox, a bag and a vault are worth nothing if closing the client
## erases them. Mail and housing got their named stores in T159-SYN-N168D; the
## bag and the vault were still built on `DictStore.new()` -- the UNNAMED
## "default" store, which is plain memory on a memory backend, so both died
## with the process while BackendFactory listed "inventories" and "vaults" as
## durable names nothing ever asked for.
##
##   A. THE DOOR IS NAMED. InventoryService declares "inventories" and
##      VaultService "vaults", both names are in the factory's DURABLE_STORES,
##      and neither file builds an unnamed DictStore any more. The phantom
##      "equipment" name is retired: equipment is a FIELD of the inventory row
##      (InventoryComponent.to_dict() writes "equipment"), never a store.
##   B. TWO PROCESSES. Process 1 registers a bag, puts gold in it and seeds a
##      personal vault through the services' own doors; process 2 is a REAL
##      engine run whose fresh instances load both rows back.
##   C. NEGATIVE CONTROL. The same two processes writing the same key prefixes
##      through the unnamed store lose both rows, and that store is the
##      non-snapshotting one -- which is what makes B non-vacuous.
##   D. THE PROGRESS LEDGER (T0G0F9-SYN-GKV0M). Quest progress, achievements,
##      discovered waypoints, learned skills and reputation cross the same
##      boundary: process 1 writes one row of each through its service's own
##      persist door, process 2 reads each back through its own LOAD door (so
##      the reader is covered, not just the writer).
##   F. THE ECONOMIC ROWS (T167-SYN-12TKW). An open checkout, a completed
##      trade and a guild's land claim cross the same boundary. The three are
##      the records a player OWNS (the grant is decided by the payment
##      provider on poll; a ban or a role would be an AUTHORITY row and stays
##      unnamed on purpose -- see test_durable_stores leg G).
##
## Run: godot --headless --path . --script res://tests/test_owned_rows_restart.gd

extends SceneTree

const DurableRestart = preload("res://tests/durable_restart.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")

const INV_PATH := "res://core/services/inventory_service.gd"
const VAULT_PATH := "res://core/services/vault_service.gd"
const FACTORY := "res://adapters/backend_factory.gd"
const SELF := "res://tests/test_owned_rows_restart.gd"

## The prefixes the two services write. The control reuses them verbatim.
const BAG_PREFIX := "inventory:player:"
const VAULT_PREFIX := "vault:personal:"

const GOLD := 4321
const VAULT_GOLD := 777

## --- the progress ledger (T0G0F9-SYN-GKV0M) ---------------------------------
## Five rows a player would notice losing. Each is written through its own
## service's persist door and read back through its own LOAD door in a second
## process, so the receipt covers the reader as well as the writer.
const PROGRESS := [
	["player_quests", "res://core/services/quest_service.gd", "quest:player:"],
	["player_achievements", "res://core/services/achievement_service.gd", "achievement:player:"],
	["player_waypoints", "res://core/services/waypoint_service.gd", "waypoint:player:"],
	["player_skills", "res://core/services/skill_academy_service.gd", "skill_academy:"],
	["factions", "res://core/services/faction_manager.gd", "faction:"],
	["respawn_points", "res://core/services/respawn_service.gd", "respawn:"],
	["death_log", "res://core/services/death_features.gd", "death:stats:"],
	["trade_history", "res://core/services/vendor_service.gd", "vendor:"],
	["player_settings", "res://core/services/chat_service.gd", "chat:ignored:"],
	["transfers", "res://core/services/same_account_transfer_service.gd", "transfer:"],
	["chronicle", "res://core/services/acts_service.gd", "acts:"],
	["sky_signs", "res://core/services/sign_service.gd", "signs:"],
	["premium_orders", "res://core/services/premium_shop_service.gd", "premium:order:"],
	["trade_history", "res://core/services/trade_service.gd", "trade:history:"],
	["territories", "res://core/services/territory_service.gd", "territory:state:"],
]
const QUEST_PATH := "res://core/services/quest_service.gd"
const ACH_PATH := "res://core/services/achievement_service.gd"
const WAYPOINT_PATH := "res://core/services/waypoint_service.gd"
const SKILL_PATH := "res://core/services/skill_academy_service.gd"
const FACTION_PATH := "res://core/services/faction_manager.gd"
const RESPAWN_PATH := "res://core/services/respawn_service.gd"
const DEATH_PATH := "res://core/services/death_features.gd"
const VENDOR_PATH := "res://core/services/vendor_service.gd"
const CHAT_PATH := "res://core/services/chat_service.gd"
const TRANSFER_PATH := "res://core/services/same_account_transfer_service.gd"
const ACTS_PATH := "res://core/services/acts_service.gd"
const SIGN_PATH := "res://core/services/sign_service.gd"
const PREMIUM_PATH := "res://core/services/premium_shop_service.gd"
const TRADE_PATH := "res://core/services/trade_service.gd"
const TERR_PATH := "res://core/services/territory_service.gd"
const TerritoryDataScript = preload("res://core/schemas/territory_data.gd")
const SIGILS := 240
const TRADE_PARTNER := "owned_rows_partner"
const TRADE_ITEM := "wep_iron_sword"
const TERR_ID := "territory_receipt_hold"
const TERR_GUILD := "guild_receipt"
const QUEST_ID := "quest_wolves_hunt"
const QUEST_COUNT := 2
const ACH_ID := "first_blood"
const ACH_PROGRESS := 3
const SKILL_ID := "human_shield_toss"
const REP_FACTION := "faction_human"
const REP_VALUE := 250
const WP_NAME := "Receipt Stone"
const KARMA := 7
const STREAK := 3
const ONCE_CLAIM := "npc_general_store"
const IGNORED := "troll_one"
const GOLD_TODAY := 500
const MYSTERY_ID := "mystery_the_first_vault"
const SIGN_MARK := "WAKE"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	# A child of DurableRestart runs ONE scenario and quits; the suite only
	# runs in the parent, so a two-process receipt cannot recurse.
	var scenario := DurableRestart.child_scenario()
	if not scenario.is_empty():
		call_deferred("_run_child", scenario)
		return
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _run() -> void:
	_leg_declared()
	_leg_progress_declared()
	_leg_sky_stale_day()
	await _leg_two_processes()
	await _leg_progress_processes()
	_finish()


func _finish() -> void:
	print("--- OWNED ROWS RESTART: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## --- A. the door is named ---------------------------------------------------

func _leg_declared() -> void:
	var factory := _read(FACTORY)
	var durable := _list(factory, "const DURABLE_STORES := [", "]")
	_check(durable.has("inventories") and durable.has("vaults"),
			"the factory still lists \"inventories\" and \"vaults\" as durable names",
			"durable=%s" % str(durable))
	_check(not durable.has("equipment"),
			"the phantom \"equipment\" name is retired (equipment is a field of the bag row)",
			"equipment is still a durable store name")
	for pair in [["inventories", INV_PATH], ["vaults", VAULT_PATH]]:
		var store_name: String = pair[0]
		var path: String = pair[1]
		var text := _read(path)
		_check(_store_name(text) == store_name,
				"%s declares STORE_NAME \"%s\"" % [path.get_file(), store_name],
				"%s declares STORE_NAME '%s', expected '%s'" % [path.get_file(), _store_name(text), store_name])
		_check(text.contains("return DictStore.new(STORE_NAME)"),
				"%s reaches its store through ONE _store() door" % path.get_file(),
				"%s has no _store() helper returning DictStore.new(STORE_NAME)" % path.get_file())
		var unnamed := 0
		for line in text.split("\n"):
			if line.split("#")[0].contains("DictStore.new()"):
				unnamed += 1
		_check(unnamed == 0,
				"%s builds no unnamed DictStore" % path.get_file(),
				"%s still builds %d unnamed DictStore(s)" % [path.get_file(), unnamed])


## --- D. the progress ledger is named too ------------------------------------

func _leg_progress_declared() -> void:
	var factory := _read(FACTORY)
	var durable := _list(factory, "const DURABLE_STORES := [", "]")
	var manifest := _list(factory, "const STORE_MANIFEST := {", "}", true)
	for row in PROGRESS:
		var store_name: String = row[0]
		var path: String = row[1]
		var text := _read(path)
		var file := path.get_file()
		_check(durable.has(store_name),
				"%s is a durable store name" % store_name,
				"%s is not in DURABLE_STORES" % store_name)
		_check(manifest.has(store_name),
				"%s is a STORE_MANIFEST key" % store_name,
				"%s is missing from STORE_MANIFEST" % store_name)
		_check(_store_name(text) == store_name,
				"%s declares STORE_NAME \"%s\"" % [file, store_name],
				"%s declares STORE_NAME '%s', expected '%s'" % [file, _store_name(text), store_name])
		_check(text.contains("return DictStore.new(STORE_NAME)"),
				"%s reaches its store through ONE _store() door" % file,
				"%s has no _store() helper returning DictStore.new(STORE_NAME)" % file)
		var unnamed := 0
		for line in text.split("\n"):
			if line.split("#")[0].contains("DictStore.new()"):
				unnamed += 1
		_check(unnamed == 0,
				"%s builds no unnamed DictStore" % file,
				"%s still builds %d unnamed DictStore(s)" % [file, unnamed])


## --- E. a stale sky day still clears -----------------------------------------
## The durable sky_signs row is only worth having if a SAME-day reboot keeps it
## AND a NEXT-day reboot drops it. Leg D proves the first half across two
## processes; this proves the second half in-process, because a day is not
## something a child process can be told to wait for.
func _leg_sky_stale_day() -> void:
	var sign_svc: Node = get_root().get_node_or_null("SignService")
	if sign_svc == null:
		_check(false, "the SignService autoload is reachable", "SignService missing")
		return
	var today: int = int(sign_svc.day_index_for(Time.get_unix_time_from_system()))
	var DictStoreScript = load("res://adapters/persistence/dict_store.gd")
	var store = DictStoreScript.new("sky_signs")
	store.set_kv("signs:insights", {"0:0": {"stale_probe": true}})
	store.set_kv("signs:revealed", {"0:0": true})
	store.set_kv("signs:day", today - 1)
	var script = load(SIGN_PATH)
	var probe = script.new()
	probe.name = "OwnedRowsSkyProbe"
	get_root().add_child(probe)
	probe.ensure_initialized()
	_check(int(probe._stored_day) == today,
			"a row written on an older sky day is rolled to today",
			"stored_day=%d today=%d" % [int(probe._stored_day), today])
	_check(probe._insights.is_empty(),
			"a row from an older sky day does not keep yesterday's insights",
			"insights=%s" % str(probe._insights))
	probe.queue_free()
	for key in ["signs:insights", "signs:revealed", "signs:day"]:
		store.erase(key)


func _leg_progress_processes() -> void:
	var nonce := "%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var snap_root := "user://durable_receipts/progress_%s" % nonce
	var w := DurableRestart.run(SELF, ["write-progress", nonce], snap_root)
	var r := DurableRestart.run(SELF, ["read-progress", nonce], snap_root)
	var w_res: Dictionary = w.get("result", {})
	var r_res: Dictionary = r.get("result", {})

	var wrote: Dictionary = w_res.get("wrote", {})
	_check(bool(w_res.get("ok", false)) and bool(wrote.get("quests", false)) \
			and bool(wrote.get("achievement", false)) and bool(wrote.get("waypoint", false)) \
			and bool(wrote.get("skill", false)) and bool(wrote.get("reputation", false)) \
			and bool(wrote.get("karma", false)) and bool(wrote.get("streak", false)) \
			and bool(wrote.get("once", false)) and bool(wrote.get("ignored", false)) \
			and bool(wrote.get("transfer", false)) and bool(wrote.get("chronicle", false)) \
			and bool(wrote.get("sky", false)) \
			and bool(wrote.get("premium", false)) and bool(wrote.get("trade", false)) \
			and bool(wrote.get("territory", false)),
			"process %d wrote one row of each progress store" % int(w.get("pid", -1)),
			"write=%s" % str(w.get("lines", [])))
	_check(bool(w_res.get("snapshots", {}).get("enabled", false)),
			"the writer rode the snapshotting progress stores",
			"snapshots=%s" % str(w_res.get("snapshots")))

	var read_back: Dictionary = r_res.get("read", {})
	_check(int(read_back.get("quest_count", -1)) == QUEST_COUNT,
			"process %d read the quest row back (objective counter %d)" % [int(r.get("pid", -1)), QUEST_COUNT],
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("achievement_progress", -1)) == ACH_PROGRESS,
			"process %d read the achievement row back (progress %d)" % [int(r.get("pid", -1)), ACH_PROGRESS],
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("waypoints", -1)) == 1,
			"process %d read the waypoint row back (1 waypoint)" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(read_back.get("skill", false)),
			"process %d read the learned skill back" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("reputation", -1)) == REP_VALUE,
			"process %d read the reputation row back (%d)" % [int(r.get("pid", -1)), REP_VALUE],
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("karma", -1)) == KARMA,
			"process %d read the karma row back (%d)" % [int(r.get("pid", -1)), KARMA],
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("streak", -1)) == STREAK,
			"process %d read the kill-streak row back (%d)" % [int(r.get("pid", -1)), STREAK],
			"read=%s" % str(r.get("lines", [])))
	_check(bool(read_back.get("once", false)),
			"process %d read the once-claimed vendor row back" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(read_back.get("ignored", false)),
			"process %d read the chat ignore list back" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(read_back.get("chronicle", false)),
			"process %d read the Chronicle mystery ledger back" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(read_back.get("sky", false)),
			"process %d read the sky-sign insight back" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("premium_sigils", -1)) == SIGILS,
			"process %d read the open checkout back (%d sigils quoted)" % [int(r.get("pid", -1)), SIGILS],
			"read=%s" % str(r.get("lines", [])))
	_check(str(read_back.get("trade_partner", "")) == TRADE_PARTNER,
			"process %d read the completed trade back (partner %s)" % [int(r.get("pid", -1)), TRADE_PARTNER],
			"read=%s" % str(r.get("lines", [])))
	_check(str(read_back.get("territory_owner", "")) == TERR_GUILD,
			"process %d read the territory claim back (holder %s)" % [int(r.get("pid", -1)), TERR_GUILD],
			"read=%s" % str(r.get("lines", [])))
	_check(int(read_back.get("gold_today", -1)) == GOLD_TODAY,
			"process %d read the transfer ledger back (%d gold today)" % [int(r.get("pid", -1)), GOLD_TODAY],
			"read=%s" % str(r.get("lines", [])))
	_check(int(w.get("pid", -1)) > 0 and int(r.get("pid", -1)) > 0 \
			and int(w.get("pid", -1)) != int(r.get("pid", -1)),
			"the progress writer and reader are different processes",
			"writer=%s reader=%s" % [str(w.get("pid")), str(r.get("pid"))])
	await process_frame
	_remove_tree(snap_root)


## --- B. two processes -------------------------------------------------------

func _leg_two_processes() -> void:
	var nonce := "%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var snap_root := "user://durable_receipts/owned_%s" % nonce
	var w := DurableRestart.run(SELF, ["write", nonce], snap_root)
	var r := DurableRestart.run(SELF, ["read", nonce], snap_root)
	var w_res: Dictionary = w.get("result", {})
	var r_res: Dictionary = r.get("result", {})

	_check(bool(w_res.get("snapshots_inv", {}).get("enabled", false)) \
					and bool(w_res.get("snapshots_vault", {}).get("enabled", false)),
			"the writer rode the snapshotting \"inventories\" and \"vaults\" stores",
			"write snapshots: inv=%s vault=%s" % [str(w_res.get("snapshots_inv")), str(w_res.get("snapshots_vault"))])
	_check(int(w_res.get("gold", -1)) == GOLD and bool(w_res.get("vault_seeded", false)) \
					and int(w_res.get("vault_gold", -1)) == VAULT_GOLD,
			"process %d wrote a bag of %d gold and a vault of %d gold" % [int(w.get("pid", -1)), GOLD, VAULT_GOLD],
			"write=%s" % str(w.get("lines", [])))
	_check(bool(r_res.get("found", false)) and int(r_res.get("gold", -1)) == GOLD,
			"process %d read the bag back -- a real restart" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(r_res.get("vault_found", false)) and int(r_res.get("vault_gold", -1)) == VAULT_GOLD,
			"process %d read the vault back -- a real restart" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(int(w.get("pid", -1)) > 0 and int(r.get("pid", -1)) > 0 \
					and int(w.get("pid", -1)) != int(r.get("pid", -1)) \
					and int(r.get("pid", -1)) != OS.get_process_id(),
			"the writer and the reader are different processes from this one",
			"writer=%s reader=%s this=%s" % [str(w.get("pid")), str(r.get("pid")), str(OS.get_process_id())])

	# --- C. negative control -------------------------------------------------
	var cw := DurableRestart.run(SELF, ["write-default", nonce], snap_root)
	var cr := DurableRestart.run(SELF, ["read-default", nonce], snap_root)
	_check(not bool(cw.get("result", {}).get("snapshots", {}).get("enabled", true)),
			"negative control: the \"default\" store really is the non-snapshotting one",
			"control=%s" % str(cw.get("result", {}).get("snapshots")))
	_check(not bool(cr.get("result", {}).get("found", true)),
			"negative control: the unnamed \"default\" store lost both rows across the same two processes",
			"control=%s" % str(cr.get("lines", [])))
	await process_frame
	_remove_tree(snap_root)


## --- the child: one scenario, one answer ------------------------------------

func _run_child(scenario: Array) -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var root_node := get_root()
	var bf = root_node.get_node_or_null("BackendFactory")
	if bf == null:
		DurableRestart.child_answer({"error": "no BackendFactory autoload"})
		quit(1)
		return
	bf.boot_defaults()
	var mode := str(scenario[0])
	var nonce := str(scenario[1]) if scenario.size() > 1 else ""
	var owner_id := "owned_rows_" + nonce

	if mode == "write-default" or mode == "read-default":
		var plain := DictStore.new()
		if mode == "write-default":
			plain.set_kv(BAG_PREFIX + owner_id, {"gold": GOLD})
			plain.set_kv(VAULT_PREFIX + owner_id, {"gold": VAULT_GOLD})
			DurableRestart.child_answer({"mode": mode, "snapshots": _snapshots_on("default")})
			quit(0)
			return
		var bag_seen: Variant = plain.get_kv(BAG_PREFIX + owner_id, null)
		var vault_seen: Variant = plain.get_kv(VAULT_PREFIX + owner_id, null)
		DurableRestart.child_answer({"mode": mode,
				"found": bag_seen != null or vault_seen != null,
				"snapshots": _snapshots_on("default")})
		quit(0)
		return

	if mode == "write-progress" or mode == "read-progress":
		var quests := _mount(QUEST_PATH, "OwnedRowsQuestChild")
		var ach := _mount(ACH_PATH, "OwnedRowsAchChild")
		var wps := _mount(WAYPOINT_PATH, "OwnedRowsWaypointChild")
		var skills := _mount(SKILL_PATH, "OwnedRowsSkillChild")
		var factions := _mount(FACTION_PATH, "OwnedRowsFactionChild")
		var respawn := _mount(RESPAWN_PATH, "OwnedRowsRespawnChild")
		var deaths := _mount(DEATH_PATH, "OwnedRowsDeathChild")
		var vendor := _mount(VENDOR_PATH, "OwnedRowsVendorChild")
		var chat := _mount(CHAT_PATH, "OwnedRowsChatChild")
		var transfers := _mount(TRANSFER_PATH, "OwnedRowsTransferChild")
		var acts := _mount(ACTS_PATH, "OwnedRowsActsChild")
		var signs := _mount(SIGN_PATH, "OwnedRowsSignChild")
		var shop := _mount(PREMIUM_PATH, "OwnedRowsPremiumChild")
		var trades = load(TRADE_PATH).new()   # no _ready: its timer and bare autoloads are not needed for a store receipt
		var terr := _mount(TERR_PATH, "OwnedRowsTerritoryChild")
		if mode == "write-progress":
			quests._player_quests[owner_id] = {QUEST_ID: {"state": 1, "objectives": [
				{"type": 0, "current": QUEST_COUNT, "required": 5}]}}
			quests.save_player_quests(owner_id)
			ach._player_achievements[owner_id] = {ACH_ID: {"unlocked": true, "progress": ACH_PROGRESS}}
			ach._persist_player_achievements(owner_id)
			var wp_res: Dictionary = wps.create_waypoint(owner_id, WP_NAME, Vector3(1, 2, 3), "zone_starter_plains")
			skills._player_data[owner_id] = {"learned": [SKILL_ID], "signature": "sig_a"}
			skills._persist_player_data(owner_id)
			factions._player_reputations[owner_id] = {REP_FACTION: REP_VALUE}
			factions._persist_reputation(owner_id)
			respawn._karma[owner_id] = KARMA
			respawn._persist_karma(owner_id)
			deaths._kill_streaks[owner_id] = {"streak": STREAK, "last_kill_time": 0}
			deaths._persist_kill_streak(owner_id)
			vendor._once_claimed[owner_id] = [ONCE_CLAIM]
			vendor._persist_once(owner_id)
			chat._ignored_players[owner_id] = [IGNORED]
			chat._persist_ignored(owner_id)
			transfers._transfer_stats[owner_id] = {"gold_today": GOLD_TODAY, "items_today": 2, "last_reset": 0}
			transfers._persist_transfer_stats(owner_id)
			acts._solved[MYSTERY_ID] = {owner_id: true}
			acts._save_solved()
			signs._insights[owner_id] = [SIGN_MARK]
			shop._open_orders[owner_id] = {"purchase_id": "po_receipt", "sku_id": "sku_sigil_pouch",
					"provider_id": "manual", "sigils": SIGILS}
			shop._persist_open_order(owner_id)
			trades._log_trade(owner_id, TRADE_PARTNER, [TRADE_ITEM], [], 0, 0)
			var terr_row = TerritoryDataScript.new()
			terr_row.id = TERR_ID
			terr_row.display_name = "Receipt Hold"
			terr.register_territory(terr_row)
			var terr_claimed: bool = terr.claim(TERR_ID, TerritoryDataScript.Controller.GUILD, TERR_GUILD, 60)
			signs._save_insights()
			DurableRestart.child_answer({"mode": mode, "ok": bool(wp_res.get("success", false)),
					"wrote": {"quests": quests._player_quests.has(owner_id),
						"achievement": ach._player_achievements.has(owner_id),
						"waypoint": bool(wp_res.get("success", false)),
						"skill": skills._player_data.has(owner_id),
						"reputation": factions._player_reputations.has(owner_id),
					"karma": respawn._karma.has(owner_id),
					"streak": deaths._kill_streaks.has(owner_id),
					"once": vendor._once_claimed.has(owner_id),
					"ignored": chat._ignored_players.has(owner_id),
					"transfer": transfers._transfer_stats.has(owner_id),
					"chronicle": acts._solved.has(MYSTERY_ID),
					"sky": signs._insights.has(owner_id),
					"premium": shop._open_orders.has(owner_id),
					"trade": trades.get_trade_history(owner_id).size() > 0,
					"territory": terr_claimed},
					"snapshots": _snapshots_on("player_quests")})
			quit(0)
			return
		quests.load_player_quests(owner_id)
		ach._load_player_achievements()
		wps._load_waypoints()
		skills._load_state()
		factions._load_factions()
		respawn._load_state()
		deaths._load_state()
		vendor._load_state()
		chat._load_chat_state()
		transfers._load_state()
		acts._load_state()
		signs._load_state()
		shop._hydrate_orders()
		trades._load_trade_history()
		var terr_authored = TerritoryDataScript.new()
		terr_authored.id = TERR_ID
		terr.register_territory(terr_authored)
		terr._load_runtime_state()
		var quest_row: Dictionary = quests._player_quests.get(owner_id, {})
		var quest_count := -1
		if quest_row.has(QUEST_ID):
			var objs: Array = quest_row[QUEST_ID].get("objectives", [])
			if not objs.is_empty():
				quest_count = int(objs[0].get("current", -1))
		var ach_row: Dictionary = ach._player_achievements.get(owner_id, {})
		var ach_progress := -1
		if ach_row.has(ACH_ID):
			ach_progress = int(ach_row[ACH_ID].get("progress", -1))
		var learned: Array = skills._player_data.get(owner_id, {}).get("learned", [])
		DurableRestart.child_answer({"mode": mode, "read": {
				"quest_count": quest_count,
				"achievement_progress": ach_progress,
				"waypoints": wps.get_waypoints(owner_id).size(),
				"skill": learned.has(SKILL_ID),
				"reputation": factions.get_reputation(owner_id, REP_FACTION),
				"karma": int(respawn._karma.get(owner_id, -1)),
				"streak": int(deaths._kill_streaks.get(owner_id, {}).get("streak", -1)),
				"once": (vendor._once_claimed.get(owner_id, []) as Array).has(ONCE_CLAIM),
				"ignored": (chat._ignored_players.get(owner_id, []) as Array).has(IGNORED),
				"gold_today": int(transfers._transfer_stats.get(owner_id, {}).get("gold_today", -1)),
				"chronicle": (acts._solved.get(MYSTERY_ID, {}) as Dictionary).has(owner_id),
				"sky": (signs._insights.get(owner_id, []) as Array).has(SIGN_MARK),
					"premium_sigils": int(shop.get_open_order(owner_id).get("sigils", -1)),
					"trade_partner": str((trades.get_trade_history(owner_id) as Array)[0].get("partner_id", "")) if trades.get_trade_history(owner_id).size() > 0 else "",
					"territory_owner": str(terr.get_territory(TERR_ID).controller_id) if terr.get_territory(TERR_ID) != null else ""}})
		quit(0)
		return

	var Inv = load(INV_PATH)
	var inv = Inv.new()
	inv.name = "OwnedRowsInvChild"
	root_node.add_child(inv)
	var Vault = load(VAULT_PATH)
	var vault = Vault.new()
	vault.name = "OwnedRowsVaultChild"
	root_node.add_child(vault)

	if mode == "write":
		var bag = InvComp.new()
		bag.set_owner_id(owner_id)
		inv.register_inventory(owner_id, bag)
		inv.modify_gold(owner_id, GOLD)
		inv.persist_inventory(owner_id)
		vault.init_personal_vault(owner_id)
		var row: Dictionary = vault._get_vault(owner_id, 0)
		var seeded := not row.is_empty()
		if seeded:
			row["gold"] = VAULT_GOLD
			vault._persist_personal(owner_id)
		DurableRestart.child_answer({"mode": mode, "owner_id": owner_id,
				"gold": inv.get_gold(owner_id), "vault_seeded": seeded,
				"vault_gold": int(row.get("gold", 0)),
				"snapshots_inv": _snapshots_on("inventories"),
				"snapshots_vault": _snapshots_on("vaults")})
		quit(0)
		return

	var found: bool = inv.has_inventory(owner_id)
	var row2: Dictionary = vault._get_vault(owner_id, 0)
	DurableRestart.child_answer({"mode": mode, "owner_id": owner_id, "found": found,
			"gold": inv.get_gold(owner_id), "vault_found": not row2.is_empty(),
			"vault_gold": int(row2.get("gold", 0)),
			"snapshots_inv": _snapshots_on("inventories"),
			"snapshots_vault": _snapshots_on("vaults")})
	quit(0 if found else 1)


## One service instance on the child's root, the same way the bag and vault
## children mount theirs.
func _mount(path: String, node_name: String) -> Node:
	var script = load(path)
	var node = script.new()
	node.name = node_name
	get_root().add_child(node)
	return node


func _snapshots_on(store_name: String) -> Dictionary:
	return DurableRestart.snapshots_on(store_name, get_root())


## --- small readers ----------------------------------------------------------

func _store_name(text: String) -> String:
	for line in text.split("\n"):
		var code := line.split("#")[0]
		if not code.contains("STORE_NAME"):
			continue
		var at := code.find("=")
		if at < 0:
			continue
		var rest := code.substr(at)
		var open := rest.find("\"")
		if open < 0:
			continue
		var close := rest.find("\"", open + 1)
		if close < 0:
			continue
		return rest.substr(open + 1, close - open - 1)
	return ""


func _list(text: String, open: String, close: String, first_only: bool = false) -> Array:
	var out: Array = []
	var at := text.find(open)
	if at < 0:
		return out
	for line in text.substr(at + open.length()).split("\n"):
		var code := line.split("#")[0]
		if code.strip_edges() == close:
			break
		var parts := code.split("\"")
		var i := 1
		while i < parts.size():
			out.append(parts[i])
			i += 2 if not first_only else parts.size()
	return out


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := path.path_join(entry)
			if dir.current_is_dir():
				_remove_tree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)

