## test_firewall_ban_persist.gd - firewall bans survive a restart.
##
## Red-team issue #406, restart half. AppFirewall kept permanent and temporary
## bans in memory only, so a server restart cleared every ban. Bans now ride
## the NAMED durable store "bans": issuing a ban writes a row under
## firewall_ban:<player_id> or firewall_temp_ban:<player_id>, lifting or
## expiring removes it, and a fresh AppFirewall reloads the live rows in
## _ready().
##
## T162-SYN-8KHHK moved the rows off the UNNAMED "default" store, which is
## plain memory on the memory backend, so a row there dies with the process.
## A4 is the negative control: the row must stay OFF it.
##
## Legs:
##   A  a permanent ban writes its stored row and a fresh AppFirewall over the
##      same store reports the player banned.
##   B  lifting the permanent ban clears the row; a fresh instance is clean.
##   C  a temporary ban survives a fresh instance while unexpired, and lifting
##      it clears the stored row.
##   D  expiry clears the stored row: cleanup() drops a really expired
##      temporary ban from memory and store.
##   E  a fresh load drops an expired temporary row left in the store.
##
## Run: godot --headless --path . --script res://tests/test_firewall_ban_persist.gd
## Exit 0 = every leg passed. Any FAIL exits 1.
extends SceneTree

const FIREWALL_PATH: String = "res://core/utils/app_firewall.gd"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const PERM_PREFIX: String = "firewall_ban:"
const TEMP_PREFIX: String = "firewall_temp_ban:"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== FIREWALL BAN PERSIST ===")
	var stamp: String = "%d_%d" % [int(Time.get_unix_time_from_system() * 1000.0), Time.get_ticks_msec()]
	var perm_id: String = "fw_perm_" + stamp
	var temp_id: String = "fw_temp_" + stamp
	var expiry_id: String = "fw_expiry_" + stamp
	var stale_id: String = "fw_stale_" + stamp
	var store := DictStore.new("bans")

	# --- A. permanent ban survives a fresh instance ------------------------
	var fw1 = await _new_firewall()
	fw1.ban_player(perm_id, "persist probe", "probe_admin")
	_check(fw1.is_banned(perm_id), "A1 the permanent ban is live on the first instance")
	_check(store.has_key(PERM_PREFIX + perm_id), "A2 the permanent ban row is stored")
	_check(not DictStore.new().has_key(PERM_PREFIX + perm_id), "A4 the row is NOT in the unnamed default store")
	var perm_row = store.get_value(PERM_PREFIX + perm_id)
	_check(perm_row is Dictionary and str((perm_row as Dictionary).get("reason", "")) == "persist probe",
		"A3 the stored permanent row keeps the reason (%s)" % str(perm_row))
	_check(not store.has_key(TEMP_PREFIX + perm_id), "A4 no temporary row is written for a permanent ban")
	_free_firewall(fw1)
	await process_frame
	var fw2 = await _new_firewall()
	_check(fw2.is_banned(perm_id), "A5 a fresh AppFirewall over the same store reports the permanent ban")
	var info: Dictionary = fw2.get_ban_info(perm_id)
	_check(bool(info.get("banned", false)) and bool(info.get("permanent", false)),
		"A6 the reloaded ban info names a permanent ban (%s)" % str(info))

	# --- B. lifting the permanent ban clears the row -----------------------
	fw2.lift_ban(perm_id)
	_check(not fw2.is_banned(perm_id), "B1 lifting the ban clears it from memory")
	_check(not store.has_key(PERM_PREFIX + perm_id), "B2 lifting the ban clears the stored row")
	_free_firewall(fw2)
	await process_frame
	var fw3 = await _new_firewall()
	_check(not fw3.is_banned(perm_id), "B3 a fresh instance after the lift sees no ban")
	_free_firewall(fw3)
	await process_frame

	# --- C. temporary ban survives a fresh instance ------------------------
	var fw4 = await _new_firewall()
	fw4.temp_ban_player(temp_id, 3600, "temp persist probe")
	_check(fw4.is_banned(temp_id), "C1 the temporary ban is live on the first instance")
	_check(store.has_key(TEMP_PREFIX + temp_id), "C2 the temporary ban row is stored")
	var temp_row = store.get_value(TEMP_PREFIX + temp_id)
	_check(temp_row is Dictionary and str((temp_row as Dictionary).get("reason", "")) == "temp persist probe",
		"C3 the stored temporary row keeps the reason (%s)" % str(temp_row))
	_check(not store.has_key(PERM_PREFIX + temp_id), "C4 no permanent row is written for a temporary ban")
	_free_firewall(fw4)
	await process_frame
	var fw5 = await _new_firewall()
	_check(fw5.is_banned(temp_id), "C5 a fresh AppFirewall over the same store reports the temporary ban")
	var temp_info: Dictionary = fw5.get_ban_info(temp_id)
	_check(bool(temp_info.get("banned", false)) and not bool(temp_info.get("permanent", true)),
		"C6 the reloaded ban info names a temporary ban (%s)" % str(temp_info))
	fw5.lift_ban(temp_id)
	_check(not fw5.is_banned(temp_id) and not store.has_key(TEMP_PREFIX + temp_id),
		"C7 lifting the temporary ban clears memory and the stored row")
	_free_firewall(fw5)
	await process_frame

	# --- D. expiry clears the stored row -----------------------------------
	var fw6 = await _new_firewall()
	fw6.temp_ban_player(expiry_id, 1, "expiry probe")
	_check(store.has_key(TEMP_PREFIX + expiry_id), "D1 the temporary ban row starts in the store")
	await create_timer(1.2).timeout
	_check(not fw6.is_banned(expiry_id), "D2 the one-second temporary ban has expired")
	var cleaned: int = fw6.cleanup()
	_check(cleaned >= 1, "D3 cleanup() counted the expired temporary ban (%d)" % cleaned)
	_check(not store.has_key(TEMP_PREFIX + expiry_id), "D4 cleanup() cleared the expired stored row")
	_free_firewall(fw6)
	await process_frame

	# --- E. a fresh load drops an expired row left in the store ------------
	store.set_value(TEMP_PREFIX + stale_id, {"expires": Time.get_unix_time_from_system() - 30.0, "reason": "stale"})
	_check(store.has_key(TEMP_PREFIX + stale_id), "E1 an expired temporary row is planted in the store")
	var fw7 = await _new_firewall()
	_check(not fw7.is_banned(stale_id), "E2 a fresh load does not revive an expired temporary row")
	_check(not store.has_key(TEMP_PREFIX + stale_id), "E3 the fresh load erased the expired stored row")
	_free_firewall(fw7)

	# Defensive cleanup of every probe row.
	for pid in [perm_id, temp_id, expiry_id, stale_id]:
		store.erase(PERM_PREFIX + pid)
		store.erase(TEMP_PREFIX + pid)
	_finish()


func _new_firewall() -> Node:
	var fw = load(FIREWALL_PATH).new()
	root.add_child(fw)
	await process_frame
	return fw


func _free_firewall(fw: Node) -> void:
	if fw != null and is_instance_valid(fw):
		fw.free()


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== FIREWALL BAN PERSIST: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== FIREWALL BAN PERSIST: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
