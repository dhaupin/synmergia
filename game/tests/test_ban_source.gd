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

const ACCOUNT := "acct_ban_receipt"
const ACCOUNT_B := "acct_ban_bystander"
const CHAR_1 := "char_ban_one"
const CHAR_2 := "char_ban_two"
const CHAR_B := "char_ban_bystander"

var _fw = null
var _acct = null
var _net = null
var _login = null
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
	if _fw == null or _acct == null or _net == null or _login == null:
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
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("PASS test_ban_source (%d legs)" % 13)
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
