extends SceneTree

## The BAN SOURCE OF TRUTH (T162-SYN-8KHHK).
##
## A ban is only real if it outlives the process, binds the account, reaches a
## live session, and refuses the next reconnect at a door nobody can route
## around. Every leg below is a receipt for one of those, and each one is
## proven to FAIL when its guard is removed (the report names the guard and
## the red run for each).
##
## Run:
##   godot --headless --path . --script res://tests/test_ban_source.gd

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const DurableRestart = preload("res://tests/durable_restart.gd")
const BanAuthority = preload("res://core/admin/ban_authority.gd")
const CharacterDataScript = preload("res://core/schemas/character_data.gd")

const ACCOUNT := "acct_ban_receipt"
const ACCOUNT_B := "acct_ban_bystander"
const CHAR_1 := "char_ban_one"
const CHAR_2 := "char_ban_two"
const CHAR_B := "char_ban_bystander"

var _fw = null
var _acct = null
var _net = null
var _login = null
var _admin = null
var _failures: Array = []


func _initialize() -> void:
	# A child of DurableRestart runs ONE phase and quits; the suite only runs in
	# the parent, so a two-process receipt cannot recurse.
	var scenario := DurableRestart.child_scenario()
	if not scenario.is_empty():
		_run_child.call_deferred(scenario)
		return
	_run.call_deferred()


## One phase of the restart receipt: `ban <id>` writes the row, `read <id>`
## looks for it in a LATER process. The ban goes to the named "bans" store and a
## control row to the UNNAMED store, so the same two processes prove both
## halves: what crosses the boundary, and what does not.
func _run_child(scenario: Array) -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var bf = root.get_node_or_null("BackendFactory")
	if bf != null and bf.has_method("boot_defaults"):
		# The autoloads may have booted before the env was read; boot again so
		# the named stores open their snapshot in THIS process.
		bf.boot_defaults()
	var fw = root.get_node_or_null("AppFirewall")
	if fw == null:
		DurableRestart.child_answer({"error": "no AppFirewall autoload"})
		quit(1)
		return
	var mode := str(scenario[0])
	var who := str(scenario[1])
	var control_key := "ban_receipt_control:" + who
	var answer: Dictionary = {
		"mode": mode,
		"who": who,
		"snapshots": DurableRestart.snapshots_on("bans", root),
	}
	if mode == "ban":
		fw.ban_player(who, "restart receipt", "receipt")
		DictStore.new().set_kv(control_key, "plain memory row")
		answer["banned"] = bool(fw.is_banned(who))
		answer["control_written"] = DictStore.new().has_key(control_key)
	else:
		fw._load_bans()
		answer["banned"] = bool(fw.is_banned(who))
		answer["control_seen"] = DictStore.new().has_key(control_key)
	DurableRestart.child_answer(answer)
	quit(0)


func _fail(msg: String) -> void:
	_failures.append(msg)
	push_error("FAIL: " + msg)


func _ok(msg: String) -> void:
	print("[OK] " + msg)


func _run() -> void:
	_fw = root.get_node_or_null("AppFirewall")
	_acct = root.get_node_or_null("AccountService")
	_net = root.get_node_or_null("NetworkManager")
	_login = root.get_node_or_null("LoginService")
	_admin = root.get_node_or_null("AdminCommands")
	if _fw == null or _acct == null or _net == null or _login == null or _admin == null:
		_fail("AppFirewall / AccountService / NetworkManager / LoginService are not reachable")
		_finish()
		return

	# The door needs its ledger wired. _init_firewall is call_deferred from
	# NetworkManager._ready, and this suite may run before it lands.
	if _net._firewall == null:
		_net._init_firewall()
	if _net._firewall == null:
		_fail("NetworkManager has no ban ledger to consult")
		_finish()
		return

	_seed_accounts()
	_leg_restart_outlives_the_process()
	_leg_store_is_named_and_durable()
	_leg_account_keying()
	_leg_door_before_join()
	_leg_identity_door()
	_leg_mid_session_and_two_shards()
	_leg_sweep_catches_a_ban_from_elsewhere()
	_leg_reconnect_after_ban()
	_leg_unban_restores()
	_leg_unreadable_row_refuses()
	_leg_authority_law()
	_leg_banned_gm_cannot_unban_self()
	_leg_ledger_is_named_and_required()
	_leg_tempban_door()
	_leg_sweep_latency()
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("PASS test_ban_source (%d legs)" % 16)
		quit(0)
	else:
		print("FAIL test_ban_source: %d leg(s) red" % _failures.size())
		quit(1)


## Two accounts: A owns CHAR_1 and CHAR_2 (two sessions, one account), B owns
## CHAR_B (the bystander that must never be touched by A's ban).
func _seed_accounts() -> void:
	for aid in [ACCOUNT, ACCOUNT_B]:
		if _acct.get_account(aid).is_empty():
			_acct.create_account(aid)
	_acct.link_character(CHAR_1, ACCOUNT, {"name": "One", "class_id": "warrior"})
	_acct.link_character(CHAR_2, ACCOUNT, {"name": "Two", "class_id": "warrior"})
	_acct.link_character(CHAR_B, ACCOUNT_B, {"name": "By", "class_id": "warrior"})
	_fw.lift_ban(ACCOUNT)
	_fw.lift_ban(ACCOUNT_B)


## LEG 0 -- a ban crosses a PROCESS boundary. This is the leg the whole round
## exists for: the defect was that a ban died with the process, and a second
## service INSTANCE in one process shares the same RAM, so only a real second
## process proves it. The control row in the UNNAMED store must NOT survive.
func _leg_restart_outlives_the_process() -> void:
	var nonce := "%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var snap_root := "user://durable_receipts/ban_%s" % nonce
	var who := "char_ban_restart_" + nonce
	var w := DurableRestart.run("res://tests/test_ban_source.gd", ["ban", who], snap_root)
	var r := DurableRestart.run("res://tests/test_ban_source.gd", ["read", who], snap_root)
	var wr: Dictionary = w.get("result", {})
	var rr: Dictionary = r.get("result", {})
	var w_pid := int(w.get("pid", -1))
	var r_pid := int(r.get("pid", -1))
	var two_processes := w_pid > 0 and r_pid > 0 and w_pid != r_pid and r_pid != OS.get_process_id()
	if not bool(wr.get("banned", false)):
		_fail("leg 0: the writer process did not record the ban (%s)" % str(w.get("lines", [])))
		return
	if not bool(rr.get("banned", false)):
		_fail("leg 0: a LATER process admitted a banned account -- the row did not survive (%s)" % str(r.get("lines", [])))
		return
	if not two_processes:
		_fail("leg 0: the read did not come from a second process (write pid %d, read pid %d)" % [w_pid, r_pid])
		return
	if bool(rr.get("control_seen", false)):
		_fail("leg 0: the control row in the UNNAMED store survived too, so the receipt proves nothing")
		return
	_ok("leg 0: process %d banned the account, process %d refused it; the unnamed store lost its control row" % [w_pid, r_pid])

## LEG 1 -- the ledger is the NAMED durable store, not "default".
## Fails if anyone reverts `_ban_store()` to `DictStore.new()`: the row then
## lives in "default" (plain memory) and is invisible to the named store.
func _leg_store_is_named_and_durable() -> void:
	_fw.ban_player(CHAR_1, "leg1", "receipt")
	var named: Dictionary = DictStore.new("bans").load_prefix(_fw.KV_PERM_BAN_PREFIX)
	var unnamed: Dictionary = DictStore.new().load_prefix(_fw.KV_PERM_BAN_PREFIX)
	if not named.has(_fw.KV_PERM_BAN_PREFIX + ACCOUNT):
		_fail("leg 1: the ban row is not in the named 'bans' store")
	elif unnamed.has(_fw.KV_PERM_BAN_PREFIX + ACCOUNT):
		_fail("leg 1: the ban row also sits in the unnamed 'default' store (two books again)")
	else:
		_ok("leg 1: the ban row lives in the named 'bans' store only")

	# A second firewall is a fresh process's view of the same ledger.
	# Runtime load, not preload: a preload compiles app_firewall.gd before the
	# autoload identifiers exist in --script mode (the known code-36 trap).
	var reborn = load("res://core/utils/app_firewall.gd").new()
	reborn._load_bans()
	if not reborn.is_banned(CHAR_1):
		_fail("leg 1: a freshly booted firewall does not read the ban back (restart forgets it)")
	else:
		_ok("leg 1: a freshly booted firewall reads the ban back")
	reborn.free()


## LEG 2 -- one row per ACCOUNT: a sibling character is banned too.
func _leg_account_keying() -> void:
	if _fw.ban_key(CHAR_1) != ACCOUNT:
		_fail("leg 2: the ban key is %s, not the account %s" % [_fw.ban_key(CHAR_1), ACCOUNT])
		return
	if not _fw.is_banned(CHAR_2):
		_fail("leg 2: banning char_1 left char_2 of the same account free")
		return
	_ok("leg 2: one ban row covers every character of the account")


## LEG 3 -- the door answers before a join, and names the reason.
func _leg_door_before_join() -> void:
	var why: String = _net.ban_refusal_for(CHAR_1)
	if why == "":
		_fail("leg 3: the door admitted a banned character")
		return
	if not why.contains("leg1"):
		_fail("leg 3: the door refused without the ledger's reason (got '%s')" % why)
		return
	if _net.ban_refusal_for(CHAR_B) != "":
		_fail("leg 3: the door refused an unbanned character (a ban leaked across accounts)")
		return
	_ok("leg 3: the door refuses the banned account with its reason, and admits the bystander")


## LEG 4 -- the IDENTITY door refuses too, so a caller cannot skip the handler.
func _leg_identity_door() -> void:
	_net.is_server = true
	var before := str(_login.seed_receipt_refusal)
	var receipt: Resource = _login.on_character_selected(CHAR_1, 77)
	if receipt != null:
		_fail("leg 4: LoginService admitted a banned character")
		return
	if not str(_login.seed_receipt_refusal).begins_with("banned:"):
		_fail("leg 4: the identity door refused without naming the ban (got '%s')" % str(_login.seed_receipt_refusal))
		return
	_ok("leg 4: the identity door refuses a banned character by name")
	_login.seed_receipt_refusal = before


## LEG 5 -- a ban drops every live session of the account, and only those.
func _leg_mid_session_and_two_shards() -> void:
	# Two shards' worth of peers: p1/p2 on account A, p3 on account B.
	_net.connected_peers[1] = {"player_id": CHAR_1, "ip": "10.0.0.1"}
	_net.connected_peers[2] = {"player_id": CHAR_2, "ip": "10.0.0.2"}
	_net.connected_peers[3] = {"player_id": CHAR_B, "ip": "10.0.0.3"}
	var dropped: int = _net.enforce_ban(CHAR_1)
	if dropped != 2:
		_fail("leg 5: a ban dropped %d live session(s) of a two-session account (want 2)" % dropped)
		return
	if not _net.connected_peers.has(3):
		_fail("leg 5: the ban reached a bystander account's session")
		return
	_ok("leg 5: a ban drops both sessions of the account and leaves the bystander")
	# The live path: ban_player itself must drop (this is the guard a caller
	# could forget), so prove it through the public door.
	_net.connected_peers.clear()
	_net.connected_peers[4] = {"player_id": CHAR_1, "ip": "10.0.0.4"}
	_fw.lift_ban(ACCOUNT)
	var live_dropped: int = _net.ban_player(CHAR_1, "leg5-live", "receipt")
	if not _fw.is_banned(CHAR_1):
		_fail("leg 5b: NetworkManager.ban_player did not record the ban")
		return
	if live_dropped != 1:
		_fail("leg 5b: NetworkManager.ban_player recorded the ban but dropped %d live session(s) (want 1)" % live_dropped)
		return
	_ok("leg 5b: NetworkManager.ban_player records the ban AND drops the live session")


## LEG 5c -- a ban written by ANOTHER process is caught by the sweep.
## enforce_ban reaches this process's peer table; a ban issued on a different
## shard (or by a CLI) never calls it, so every shard re-reads the ledger on a
## timer and drops what it finds.
func _leg_sweep_catches_a_ban_from_elsewhere() -> void:
	_fw.lift_ban(ACCOUNT)
	_net.connected_peers.clear()
	_net.connected_peers[5] = {"player_id": CHAR_1, "ip": "10.0.0.5"}
	# The row lands in the ledger directly, as another process would write it.
	DictStore.new("bans").set_value(_fw.KV_PERM_BAN_PREFIX + ACCOUNT, {
		"reason": "issued on another shard", "banned_by": "admin", "timestamp": 1.0
	})
	_fw._load_bans()
	var dropped: int = _net.sweep_bans()
	if dropped != 1:
		_fail("leg 5c: the sweep dropped %d session(s) for a ban written elsewhere (want 1)" % dropped)
		return
	# The account STAYS banned here: leg 6 is the reconnect that meets this row.
	_ok("leg 5c: the sweep drops a live session whose ban was written by another process")

## LEG 6 -- a reconnect after a ban is refused by the SAME row.
func _leg_reconnect_after_ban() -> void:
	# The peer from leg 5b was dropped; its reconnect asks the door again.
	if _net.ban_refusal_for(CHAR_1) == "":
		_fail("leg 6: a reconnect after a ban was admitted")
		return
	if not _fw.is_banned(CHAR_2):
		_fail("leg 6: the sibling character could reconnect on the account's ban")
		return
	_ok("leg 6: a reconnect after a ban is refused for the whole account")


## LEG 7 -- unban frees the account.
func _leg_unban_restores() -> void:
	_fw.lift_ban(CHAR_1)
	if _fw.is_banned(CHAR_1) or _fw.is_banned(CHAR_2):
		_fail("leg 7: unban left the account banned")
		return
	if _net.ban_refusal_for(CHAR_1) != "":
		_fail("leg 7: the door still refuses after an unban")
		return
	_ok("leg 7: an unban frees every character of the account and the door admits")



## LEG 13 -- the ledger is NAMED at boot, and a deployment that forgot the
## name is refused rather than silently served from process-local memory.
func _leg_ledger_is_named_and_required() -> void:
	var st: Dictionary = _fw.ledger_status()
	if not bool(st.get("ok", false)):
		_fail("leg 13a: the live registry has no usable ban ledger: %s" % str(st.get("reason", "")))
		return
	if str(st.get("store", "")) != "bans":
		_fail("leg 13a: the ledger names the store '%s' (want 'bans')" % str(st.get("store", "")))
		return
	var backend := str(st.get("backend", ""))
	if backend == "" or backend == "RefCounted":
		_fail("leg 13a: the ledger's backend is unnamed ('%s')" % backend)
		return
	if _fw.ledger_refusal() != "":
		_fail("leg 13b: a ready ledger still reports a refusal: %s" % _fw.ledger_refusal())
		return
	_ok("leg 13a: the ban ledger is ready on store 'bans' via %s" % backend)
	# The missing case, as a deployment that dropped the name would have it.
	var reg = root.get_node_or_null("AdapterRegistry")
	if reg == null:
		_fail("leg 13b: no AdapterRegistry to simulate a missing store")
		return
	var saved = reg.get_persistence("bans")
	reg.register_persistence("bans", null)
	var why: String = _fw.ledger_refusal()
	var door_why: String = _net.ban_ledger_refusal()
	var started: bool = _net.start_server(17991)
	reg.register_persistence("bans", saved)
	if why.find("bans") < 0:
		_fail("leg 13b: a missing ledger refused without naming 'bans': '%s'" % why)
		return
	if door_why != why:
		_fail("leg 13c: the server door does not read the ledger's own refusal")
		return
	if started:
		_fail("leg 13c: the server started with no ban ledger")
		return
	if _fw.ledger_refusal() != "":
		_fail("leg 13d: restoring the store did not clear the refusal")
		return
	_ok("leg 13b/c: a missing 'bans' store is named and refuses the server door")


## LEG 14 -- /tempban: the same authority path as /ban, with a duration. The
## role ladder is BanAuthority's (admin any, gm any, guide <= 1 h, else none),
## and a granted temp ban writes ONE account-keyed row with an expiry, drops
## the live session, and stops refusing once it expires.
func _leg_tempban_door() -> void:
	# The parser the command leans on.
	var cases := {"30m": 1800, "2h": 7200, "7d": 604800, "45s": 45, "30": 1800, "nope": 0, "0": 0, "-5m": 0}
	for text in cases.keys():
		var got: int = _admin.parse_duration(text)
		if got != int(cases[text]):
			_fail("leg 14a: parse_duration('%s') = %d (want %d)" % [text, got, int(cases[text])])
			return
	_ok("leg 14a: durations parse (30m/2h/7d/45s/bare minutes, junk refused)")
	# The ladder, on the pure law.
	if BanAuthority.refusal_for(BanAuthority.ACTION_TEMP_BAN, BanAuthority.ADMIN_RUNG, true, false, false, 604800) != "":
		_fail("leg 14b: an admin was refused a 7-day temp ban")
		return
	if BanAuthority.refusal_for(BanAuthority.ACTION_TEMP_BAN, BanAuthority.GM_RUNG, true, false, false, 86400) != "":
		_fail("leg 14b: a gm was refused a 1-day temp ban")
		return
	if BanAuthority.refusal_for(BanAuthority.ACTION_TEMP_BAN, BanAuthority.GUIDE_RUNG, true, false, false, 7200) == "":
		_fail("leg 14b: a guide was admitted a 2-hour temp ban (the cap is one hour)")
		return
	if BanAuthority.refusal_for(BanAuthority.ACTION_TEMP_BAN, BanAuthority.GUIDE_RUNG, true, false, false, 1800) != "":
		_fail("leg 14b: a guide was refused a 30-minute temp ban")
		return
	if BanAuthority.refusal_for(BanAuthority.ACTION_TEMP_BAN, 0, true, false, false, 60) == "":
		_fail("leg 14b: a plain player was admitted a temp ban")
		return
	_ok("leg 14b: the temp-ban ladder holds (admin/gm any, guide 1 h, below guide none)")
	# The DOOR: a real temp ban through NetworkManager.
	_fw.lift_ban(ACCOUNT)
	_net.connected_peers.clear()
	_net.connected_peers[6] = {"player_id": CHAR_1, "ip": "10.0.0.6"}
	var before := Time.get_unix_time_from_system()
	var dropped: int = _net.temp_ban_player(CHAR_2, 3600, "tempban receipt", "receipt")
	if dropped != 1:
		_fail("leg 14c: a temp ban dropped %d live session(s) (want 1)" % dropped)
		return
	if not _fw.is_banned(CHAR_1) or not _fw.is_banned(CHAR_2):
		_fail("leg 14c: a temp ban did not bind the whole account")
		return
	var info: Dictionary = _fw.get_ban_info(CHAR_1)
	var expires := float(info.get("expires", 0.0))
	if bool(info.get("permanent", true)):
		_fail("leg 14c: the temp row reads back as a PERMANENT ban")
		return
	if expires < before + 3599.0 or expires > before + 3602.0:
		_fail("leg 14c: the temp row expires %0.1f s from now (want ~3600)" % (expires - before))
		return
	# Expiry is the door: a row whose time has passed stops refusing.
	var key: String = _fw.ban_key(CHAR_1)
	var store := DictStore.new("bans")
	store.erase(_fw.KV_PERM_BAN_PREFIX + key)
	store.set_value(_fw.KV_TEMP_BAN_PREFIX + key, {
		"expires": Time.get_unix_time_from_system() - 1.0,
		"reason": "expired receipt",
		"account": key,
		"character": CHAR_1
	})
	_fw._load_bans()
	if _fw.is_banned(CHAR_1) or _net.ban_refusal_for(CHAR_1) != "":
		_fail("leg 14d: an expired temp ban still refuses the account")
		return
	_fw.lift_ban(ACCOUNT)
	_fw._load_bans()
	_ok("leg 14c/d: a temp ban binds the account, drops the session, and expires")
	# The COMMAND surface, end to end, as a real staff account.
	var why := _run_tempban_command()
	if why != "":
		_fail("leg 14e: " + why)
		return
	_ok("leg 14e: /tempban is admitted for staff and refused for a plain player")


## Seed one GM-class character and drive /tempban through the real dispatcher.
func _run_tempban_command() -> String:
	var acct_id := "acct_ban_staff"
	var char_id := "char_ban_admin"
	if _acct.get_account(acct_id).is_empty():
		_acct.create_account(acct_id)
	if _acct.get_character(char_id).is_empty():
		if not _acct.link_character(char_id, acct_id, {"name": "Warden Ban", "class_id": "gm_human"}):
			return "could not seed the staff character %s" % char_id
	# The ladder reads TWO keys: the account level AND the session book
	# (WardGateService's rider rows). A command dispatched with no body in
	# world is refused by name -- so the staff body is seated before it types.
	_enter_world(char_id, "gm_human", "Warden Ban")
	var target := "char_ban_tempban_target"
	_fw.lift_ban(target)
	var res: Dictionary = _admin.execute_command("tempban", [target, "2h", "receipt", "reason"], char_id)
	if not bool(res.get("success", false)):
		return "/tempban refused a real admin: %s" % str(res.get("message", ""))
	if not _fw.is_banned(target):
		return "/tempban reported success but wrote no row"
	var info: Dictionary = _fw.get_ban_info(target)
	if bool(info.get("permanent", true)):
		return "/tempban wrote a PERMANENT row"
	var plain := "char_ban_plain"
	if _acct.get_account("acct_ban_plain").is_empty():
		_acct.create_account("acct_ban_plain")
	if _acct.get_character(plain).is_empty():
			_acct.link_character(plain, "acct_ban_plain", {"name": "Plain Ban", "class_id": "warrior"})
	_enter_world(plain, "warrior", "Plain Ban")
	var plain_target := "char_ban_tempban_plain_target"
	_fw.lift_ban(plain_target)
	var refused: Dictionary = _admin.execute_command("tempban", [plain_target, "2h", "nope"], plain)
	if bool(refused.get("success", true)):
		return "a plain player's /tempban was admitted"
	if _fw.is_banned(plain_target):
		return "a plain player's refused /tempban still wrote a row"
	_fw.lift_ban(target)
	return ""



## Seat one body in the session book the ladder reads. A live staff body is in
## world before it can type, so the fixture enters it the same way the game does.
func _enter_world(player_id: String, class_id: String, display_name: String) -> void:
	var gm = root.get_node_or_null("GameManager")
	if gm == null or not gm.has_method("notify_player_entered_world"):
		return
	gm.notify_player_entered_world(player_id, CharacterDataScript.new("human", class_id, display_name))

## LEG 15 -- how long a ban takes to reach a session that is already in world.
## A ban written by ANOTHER process cannot touch this peer table directly, so
## the sweep is the cross-process bound: one pass over every live session every
## BAN_SWEEP_SECONDS. This measures the pass, so the report can state the real
## worst case instead of guessing.
func _leg_sweep_latency() -> void:
	var sessions := 2000
	_net.connected_peers.clear()
	for i in sessions:
		_net.connected_peers[i + 1] = {"player_id": "char_latency_%d" % i, "ip": "10.1.%d.%d" % [i / 256, i % 256]}
	_net.connected_peers[1] = {"player_id": CHAR_1, "ip": "10.1.0.1"}
	_fw.lift_ban(ACCOUNT)
	DictStore.new("bans").set_value(_fw.KV_PERM_BAN_PREFIX + ACCOUNT, {
		"reason": "latency receipt", "banned_by": "admin", "timestamp": 1.0
	})
	_fw._load_bans()
	var t0 := Time.get_ticks_usec()
	var dropped: int = _net.sweep_bans()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_net.connected_peers.clear()
	_fw.lift_ban(ACCOUNT)
	_fw._load_bans()
	if dropped != 1:
		_fail("leg 15: the sweep dropped %d session(s) of %d live (want 1)" % [dropped, sessions])
		return
	# The sweep must stay cheap: it runs every 5 s on a live shard.
	if ms > 250.0:
		_fail("leg 15: one sweep pass over %d sessions cost %0.2f ms (budget 250 ms)" % [sessions, ms])
		return
	_ok("leg 15: a sweep pass over %d sessions costs %0.2f ms; worst-case visibility is BAN_SWEEP_SECONDS (%.0f s) + this pass" % [sessions, ms, _net.BAN_SWEEP_SECONDS])

## LEG 8 -- a row that EXISTS but cannot be read refuses entry.
func _leg_unreadable_row_refuses() -> void:
	var store := DictStore.new("bans")
	store.set_value(_fw.KV_PERM_BAN_PREFIX + "acct_corrupt", "not a ban record")
	_fw._load_bans()
	if not _fw.is_banned("acct_corrupt"):
		_fail("leg 8: an unreadable ban row was read as 'no ban' and the account was admitted")
		store.erase(_fw.KV_PERM_BAN_PREFIX + "acct_corrupt")
		_fw._load_bans()
		return
	var info: Dictionary = _fw.get_ban_info("acct_corrupt")
	if not bool(info.get("unreadable", false)):
		_fail("leg 8: an unreadable row refused but did not say why")
	else:
		_ok("leg 8: an unreadable ban row refuses entry and names itself")
	store.erase(_fw.KV_PERM_BAN_PREFIX + "acct_corrupt")
	_fw._load_bans()


## LEG 9 -- the layered authority: GM-class + rung + not-banned + not-own-account.
func _leg_authority_law() -> void:
	var legs := [
		# action, level, gm_class, caller_banned, same_account, duration, want_refused
		[BanAuthority.ACTION_PERMANENT_BAN, 100, true, false, false, -1, false],
		[BanAuthority.ACTION_PERMANENT_BAN, 100, false, false, false, -1, true],   # class key
		[BanAuthority.ACTION_PERMANENT_BAN, 50, true, false, false, -1, true],     # rung
		[BanAuthority.ACTION_TEMP_BAN, 50, true, false, false, 86400, false],
		[BanAuthority.ACTION_TEMP_BAN, 10, true, false, false, 600, false],        # guide short
		[BanAuthority.ACTION_TEMP_BAN, 10, true, false, false, 7200, true],        # guide ceiling
		[BanAuthority.ACTION_UNBAN, 10, true, false, false, -1, true],             # guide cannot
		[BanAuthority.ACTION_UNBAN, 100, true, true, false, -1, true],             # banned caller
		[BanAuthority.ACTION_UNBAN, 100, true, false, true, -1, true],             # own account
		["promote_self", 200, true, false, false, -1, true],                       # unknown action
	]
	var n := 0
	for leg in legs:
		var why: String = BanAuthority.refusal_for(
			str(leg[0]), int(leg[1]), bool(leg[2]), bool(leg[3]), bool(leg[4]), int(leg[5]))
		var want_refused := bool(leg[6])
		if want_refused and why == "":
			_fail("leg 9: %s at level %d (gm=%s banned=%s own=%s dur=%d) was ADMITTED" % [
				leg[0], leg[1], leg[2], leg[3], leg[4], leg[5]])
			continue
		if not want_refused and why != "":
			_fail("leg 9: %s at level %d (gm=%s) was refused: %s" % [leg[0], leg[1], leg[2], why])
			continue
		n += 1
	if n == legs.size():
		_ok("leg 9: the layered gate admits %d/%d authored cases and refuses the rest" % [n, legs.size()])


## LEG 10 -- a banned GM cannot unban themselves, composed end to end.
func _leg_banned_gm_cannot_unban_self() -> void:
	_fw.ban_player(CHAR_1, "leg10", "receipt")
	var why: String = BanAuthority.refusal_for(
		BanAuthority.ACTION_UNBAN, 100, true, true, true, -1)
	if why == "":
		_fail("leg 10: a banned GM on the target account could unban themselves")
	elif not why.contains("banned character may not"):
		# The refusal must be the BAN leg, not merely the own-account leg:
		# a banned GM is refused on ANY target, and this leg pins that.
		_fail("leg 10: refused, but not for being banned (got '%s')" % why)
	else:
		_ok("leg 10: a banned GM cannot unban their own account (%s)" % why)
	_fw.lift_ban(CHAR_1)
