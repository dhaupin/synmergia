# test_guild_durability.gd - T116-SYN-KPH7M: a guild survives a restart and a
# crash, and every durable change is one write with one audit entry.
#
# Before this round the guild row under the unnamed memory store held the
# roster, ranks and settings, but the bank (gold/items/logs), pending guild
# invites, pending applications and any audit trail lived only in memory.
# Now every durable change goes through GuildService._commit_guild into the
# named "guilds" store, appends {who, what, when, detail} to the row's audit
# trail, and writes the whole row once. The load path validates a row WHOLE:
# a broken row is flagged and left unloaded (row kept, named refusal + log
# line) instead of half-applying a roster or wiping the guild.
#
# Run: godot --headless --path . --script res://tests/test_guild_durability.gd
extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const SVC_PATH := "res://core/services/guild_service.gd"
const STORE_NAME := "guilds"

var _passed: int = 0
var _failed: int = 0
var _created_keys: Array = []


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  PASS: ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  FAIL: ", msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _finish() -> void:
	var store := DictStore.new(STORE_NAME)
	for key in _created_keys:
		store.erase(key)
	print("--- GUILD DURABILITY: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _new_service(node_name: String):
	var svc = load(SVC_PATH).new()
	svc.name = node_name
	root.add_child(svc)
	return svc


func _free_service(svc) -> void:
	if svc == null or not is_instance_valid(svc):
		return
	if svc.get_parent() != null:
		svc.get_parent().remove_child(svc)
	svc.free()


func _join(svc, leader: String, who: String) -> bool:
	var cd: Node = root.get_node_or_null("CooldownService")
	if cd != null:
		cd.cancel_cooldown(leader, "guild_invite")
	if not svc.invite_player(leader, who):
		return false
	for invite_id in svc._pending_guild_invites.keys():
		if str(svc._pending_guild_invites[invite_id].get("to_id", "")) == who:
			return svc.accept_guild_invite(invite_id, who)
	return false


func _invite(svc, inviter: String, who: String) -> String:
	var cd: Node = root.get_node_or_null("CooldownService")
	if cd != null:
		cd.cancel_cooldown(inviter, "guild_invite")
	if not svc.invite_player(inviter, who):
		return ""
	for invite_id in svc._pending_guild_invites.keys():
		if str(svc._pending_guild_invites[invite_id].get("to_id", "")) == who:
			return str(invite_id)
	return ""


func _roster_ids(guild: Dictionary) -> Array:
	var out: Array = []
	for row in guild.get("members", []):
		out.append(str(row.get("id", "")))
	out.sort()
	return out


func _rank_of(guild: Dictionary, pid: String) -> int:
	for row in guild.get("members", []):
		if str(row.get("id", "")) == pid:
			return int(row.get("rank", -1))
	return -1


func _audit_whats(svc, gid: String) -> Array:
	var out: Array = []
	for entry in svc.get_guild_audit(gid, 100):
		out.append(str(entry.get("what", "")))
	return out


func _audit_wellformed(svc, gid: String) -> bool:
	var trail: Array = svc.get_guild_audit(gid, 100)
	if trail.is_empty():
		return false
	for entry in trail:
		if not (entry is Dictionary):
			return false
		if str(entry.get("who", "")) == "" and str(entry.get("what", "")) != "invites_expired":
			return false
		if str(entry.get("what", "")) == "":
			return false
		if not (entry.get("when", null) is float or entry.get("when", null) is int) or float(entry.get("when", 0.0)) <= 0.0:
			return false
	return true


func _seed_guild(svc, leader: String, name: String, tag: String) -> String:
	var gid: String = svc.create_guild(name, tag, leader)
	if gid != "":
		_created_keys.append("guild:" + gid)
	return gid


func _run() -> void:
	await process_frame
	var store := DictStore.new(STORE_NAME)

	# === A. BUILD A GUILD ON ONE SERVICE INSTANCE =========================
	var svc1 = _new_service("GuildDurabilitySvc1")
	await process_frame
	var leader := "gd_lead"
	var gid: String = _seed_guild(svc1, leader, "Durable Watch", "DW")
	_check(gid != "", "A1 the guild is created (%s)" % gid)
	_check(_join(svc1, leader, "gd_m1"), "A2 m1 joins through the invite door")
	_check(_join(svc1, leader, "gd_m2"), "A3 m2 joins through the invite door")
	_check(svc1.change_rank(leader, "gd_m1", svc1.GuildRank.OFFICER), "A4 m1 is promoted to officer")
	_check(svc1.set_guild_info(leader, "Hold the cairn"), "A5 the guild description is set")
	_check(svc1.set_guild_notice(leader, "Watch at dusk"), "A6 the guild notice is set")
	_check(svc1.set_guild_motd(leader, "Stand together"), "A7 the guild MOTD is set")
	_check(svc1.deposit_gold(leader, 120), "A8 120 gold is deposited into the guild bank")
	_check(svc1.deposit_item(leader, "iron_ore", 3), "A9 three iron ore are deposited into the bank")
	_check(svc1.withdraw_gold(leader, 20), "A10 20 gold is withdrawn from the bank")
	_check(svc1.apply_to_guild("gd_applicant", gid), "A11 a player applies to the guild")
	var invite_id: String = _invite(svc1, leader, "gd_invitee")
	_check(invite_id != "", "A12 an invite is sent to a second player (id %s)" % invite_id)

	var created: Dictionary = svc1.get_guild(gid)
	var expected_settings: Dictionary = created.get("settings", {}).duplicate(true)
	var expected_ranks: Dictionary = created.get("ranks", {}).duplicate(true)
	var expected_perms: Dictionary = created.get("rank_permissions", {}).duplicate(true)
	_check(int(expected_settings.get("min_invite_rank", -1)) == int(svc1.GuildRank.RECRUIT)
			and bool(expected_settings.get("public_applications", false))
			and bool(expected_settings.get("allow_alts", false)),
		"A13 the guild settings are authored (min rank, public applications, alts)")

	# Every durable change appended one audit entry (who, what, when).
	var whats: Array = _audit_whats(svc1, gid)
	var required_actions := [
		"guild_created", "invite_accepted", "rank_changed",
		"info_updated", "notice_updated", "motd_updated", "bank_deposit_gold",
		"bank_deposit_item", "bank_withdraw_gold", "application_submitted", "invite_sent",
	]
	var missing_actions: Array = []
	for action in required_actions:
		if not whats.has(action):
			missing_actions.append(action)
	_check(missing_actions.is_empty(), "A14 every durable change wrote an audit entry (missing: %s)" % str(missing_actions))
	_check(_audit_wellformed(svc1, gid), "A15 every audit entry carries who, what and when")
	var audit_leader_entries: Array = []
	for entry in svc1.get_guild_audit(gid, 100):
		if str(entry.get("who", "")) == leader:
			audit_leader_entries.append(str(entry.get("what", "")))
	_check(audit_leader_entries.has("guild_created") and audit_leader_entries.has("bank_deposit_gold")
			and audit_leader_entries.has("invite_sent"),
		"A16 the audit entry names the actor who made the change")

	# One durable home: the row is in the named "guilds" store and carries the
	# bank, settings, pending application/invite and the audit trail.
	var raw_row = store.get_kv("guild:" + gid, {})
	_check(raw_row is Dictionary and int((raw_row as Dictionary).get("v", 0)) == 2,
		"A17 the guild row is in the named guilds store at v2")
	var raw_bank: Dictionary = (raw_row as Dictionary).get("bank", {}) if raw_row is Dictionary else {}
	var raw_audit: Array = (raw_row as Dictionary).get("audit", []) if raw_row is Dictionary else []
	_check(int(raw_bank.get("gold", -1)) == 100 and (raw_bank.get("items", []) as Array).size() == 1
			and raw_audit.size() >= required_actions.size(),
		"A18 the stored row carries the bank (100 gold, 1 item row) and the audit trail")
	_check(((raw_row as Dictionary).get("settings", {}) as Dictionary).has("min_invite_rank")
			and ((raw_row as Dictionary).get("applications", []) as Array).size() == 1
			and ((raw_row as Dictionary).get("invites", []) as Array).size() == 1,
		"A19 the stored row carries settings, the pending application and the pending invite")
	# A8/A9/A10 each wrote the row once (one set_kv through _commit_guild).
	var svc_src: String = FileAccess.get_file_as_string(SVC_PATH)
	_check(svc_src.find("func _commit_guild(") != -1
			and svc_src.find("_persist_guild") == -1
			and svc_src.find("DictStore.new()") == -1,
		"A20 GuildService has ONE write path (_commit_guild) and names the guilds store")

	# === B. RESTART: A NEW SERVICE INSTANCE READS THE SAME STORE ==========
	_free_service(svc1)
	await process_frame
	var svc2 = _new_service("GuildDurabilitySvc2")
	await process_frame
	var reloaded: Dictionary = svc2.get_guild(gid)
	_check(not reloaded.is_empty(), "B1 the guild is back after the service restarts")
	_check(_roster_ids(reloaded) == ["gd_lead", "gd_m1", "gd_m2"] and str(reloaded.get("leader_id", "")) == leader,
		"B2 the roster and leader come back (%s, leader %s)" % [str(_roster_ids(reloaded)), str(reloaded.get("leader_id", ""))])
	_check(_rank_of(reloaded, "gd_m1") == int(svc2.GuildRank.OFFICER)
			and _rank_of(reloaded, leader) == int(svc2.GuildRank.GUILDMASTER)
			and _rank_of(reloaded, "gd_m2") == int(svc2.GuildRank.RECRUIT),
		"B3 the ranks come back as ints (officer, guildmaster, recruit)")
	_check(reloaded.get("ranks", {}) == expected_ranks and reloaded.get("rank_permissions", {}) == expected_perms,
		"B4 the rank names and rank permission map come back equal")
	_check((reloaded.get("settings", {}) as Dictionary).get("min_invite_rank") == expected_settings.get("min_invite_rank")
			and int((reloaded.get("settings", {}) as Dictionary).get("min_invite_rank", -1)) == int(svc2.GuildRank.RECRUIT)
			and reloaded.get("settings", {}) == expected_settings,
		"B5 the settings come back equal (%s)" % str(reloaded.get("settings", {})))
	_check(str(reloaded.get("motd", "")) == "Stand together" and str(reloaded.get("notice", "")) == "Watch at dusk"
			and str((reloaded.get("info", {}) as Dictionary).get("description", "")) == "Hold the cairn",
		"B6 notice, MOTD and the description come back")
	_check(svc2.get_bank_gold(gid) == 100, "B7 the bank gold comes back (100, got %d)" % svc2.get_bank_gold(gid))
	var bank_items: Array = svc2.get_bank_items(gid, 0)
	_check(bank_items.size() == 1 and str(bank_items[0].get("item_id", "")) == "iron_ore"
			and int(bank_items[0].get("quantity", 0)) == 3 and int(bank_items[0].get("tab", -1)) == 0,
		"B8 the bank item row comes back in tab 0 (got %s)" % str(bank_items))
	_check(svc2.get_bank_logs(gid, 20).size() == 3, "B9 the bank logs come back (%d)" % svc2.get_bank_logs(gid, 20).size())
	var reloaded_whats: Array = _audit_whats(svc2, gid)
	var audit_lost: Array = []
	for action in required_actions:
		if not reloaded_whats.has(action):
			audit_lost.append(action)
	_check(audit_lost.is_empty() and _audit_wellformed(svc2, gid),
		"B10 the whole audit trail comes back (missing: %s)" % str(audit_lost))
	_check(svc2.is_in_guild("gd_m1") and svc2.is_in_guild("gd_m2") and svc2.is_in_guild(leader),
		"B11 every member maps back to the guild")

	# Pending applications and invites survive a restart and still answer.
	_check(svc2.accept_application(leader, "gd_applicant"), "B12 the pending application survives and is accepted after restart")
	_check(_roster_ids(svc2.get_guild(gid)).has("gd_applicant")
			and _rank_of(svc2.get_guild(gid), "gd_applicant") == int(svc2.GuildRank.RECRUIT),
		"B13 the accepted applicant joins at recruit")
	_check(_audit_whats(svc2, gid).has("application_accepted"), "B14 accepting an application appends its audit entry")
	var pending: Array = svc2.get_pending_invites(gid)
	_check(pending.size() == 1 and str(pending[0].get("player_id", "")) == "gd_invitee"
			and str(pending[0].get("id", "")) == invite_id,
		"B15 the pending invite survives the restart (%s)" % str(pending))
	_check(svc2.accept_guild_invite(invite_id, "gd_invitee"), "B16 the restored invite is accepted after restart")
	_check(_roster_ids(svc2.get_guild(gid)).has("gd_invitee")
			and _audit_whats(svc2, gid).has("invite_accepted")
			and (svc2.get_pending_invites(gid) as Array).is_empty(),
		"B17 the invitee joins and the accepted invite is no longer pending")
	var new_invite_id: String = _invite(svc2, leader, "gd_invitee2")
	_check(new_invite_id != "" and new_invite_id != invite_id and int(new_invite_id) > int(invite_id),
		"B18 the next invite id does not collide with the restored one (%s > %s)" % [new_invite_id, invite_id])

	# === C. CORRUPT ROW: WHOLE REFUSAL, FLAGGED, ROW KEPT =================
	var gid_good: String = _seed_guild(svc2, "gd_good_lead", "Good Neighbour", "GN")
	_check(gid_good != "" and _join(svc2, "gd_good_lead", "gd_good_m1"),
		"C1 a second healthy guild is built beside the probe")
	var bad_key := "guild:" + gid
	var bad_row: Dictionary = (store.get_kv(bad_key, {}) as Dictionary).duplicate(true)
	bad_row["members"] = []
	bad_row["leader_id"] = "ghost_leader"
	store.set_kv(bad_key, bad_row)
	_free_service(svc2)
	await process_frame
	var svc3 = _new_service("GuildDurabilitySvc3")
	await process_frame
	_check(svc3.get_guild(gid).is_empty(), "C2 the corrupt guild is refused whole and left unloaded")
	_check(not svc3.is_in_guild("gd_lead") and not svc3.is_in_guild("gd_m1") and not svc3.is_in_guild("gd_invitee"),
		"C3 no member of the corrupt guild is half-applied to the player map")
	_check(svc3.is_guild_flagged(gid) and str(svc3.get_load_refusal(gid).get("reason", "")) != "",
		"C4 the corrupt guild is flagged with a named reason (%s)" % str(svc3.get_load_refusal(gid).get("reason", "")))
	var refusal_reason: String = str(svc3.get_load_refusal(gid).get("reason", ""))
	_check(refusal_reason.find("members") != -1 or refusal_reason.find("leader") != -1,
		"C5 the refusal names the broken field (%s)" % refusal_reason)
	_check(store.has_key(bad_key) and str((store.get_kv(bad_key, {}) as Dictionary).get("leader_id", "")) == "ghost_leader",
		"C6 the corrupt row is kept in the store for repair, not wiped")
	var good_after: Dictionary = svc3.get_guild(gid_good)
	_check(_roster_ids(good_after) == ["gd_good_lead", "gd_good_m1"] and str(good_after.get("leader_id", "")) == "gd_good_lead",
		"C7 the healthy guild beside it loads whole")
	_check(svc_src.find("GuildService: guild row %s refused (corrupt)") != -1
			and svc_src.find("guild left unloaded, row kept") != -1,
		"C8 the refusal is a named log line")

	# === D. CRASH MID-WRITE: A TORN ROW IS REFUSED WHOLE ==================
	var gid_torn: String = _seed_guild(svc3, "gd_torn_lead", "Torn Write", "TW")
	_check(gid_torn != "" and _join(svc3, "gd_torn_lead", "gd_torn_m1")
			and svc3.set_guild_motd("gd_torn_lead", "Last good line"),
		"D1 a guild is committed whole (roster + MOTD) before the crash")
	var torn_key := "guild:" + gid_torn
	var last_audit: Array = _audit_whats(svc3, gid_torn)
	_check(last_audit.has("guild_created") and last_audit.has("invite_accepted") and last_audit.has("motd_updated"),
		"D2 the last good commit is explainable in the audit trail (%s)" % str(last_audit))
	var whole_json: String = JSON.stringify(store.get_kv(torn_key, {}))
	var backend = root.get_node_or_null("AdapterRegistry")
	var torn_written := false
	if backend != null and backend.has_method("get_persistence"):
		var persist = backend.get_persistence(STORE_NAME)
		if persist != null and persist.has_method("set_many"):
			# Crash mid-write: only the first half of the JSON bytes landed.
			persist.set_many({torn_key: whole_json.substr(0, int(whole_json.length() / 2))})
			torn_written = true
	_check(torn_written, "D3 the torn-write store accepted a half row (simulated crash mid-write)")
	_free_service(svc3)
	await process_frame
	var svc4 = _new_service("GuildDurabilitySvc4")
	await process_frame
	_check(svc4.get_guild(gid_torn).is_empty(), "D4 the torn row is refused whole and left unloaded")
	_check(not svc4.is_in_guild("gd_torn_lead") and not svc4.is_in_guild("gd_torn_m1"),
		"D5 no half roster from the torn row reaches the player map")
	_check(svc4.is_guild_flagged(gid_torn) and str(svc4.get_load_refusal(gid_torn).get("reason", "")) != "",
		"D6 the torn row is flagged by name (%s)" % str(svc4.get_load_refusal(gid_torn).get("reason", "")))
	_check(store.has_key(torn_key), "D7 the torn row is kept in the store, not wiped")
	_check(_roster_ids(svc4.get_guild(gid_good)) == ["gd_good_lead", "gd_good_m1"],
		"D8 the healthy guild still loads whole after the torn write")
	_check(int((store.get_kv(torn_key, "") as String).length()) == int(whole_json.length() / 2),
		"D9 the torn bytes in the store are the half-written row (the crash really happened mid-write)")

	# === E. MISSING OPTIONAL SECTIONS REBUILD WITH DEFAULTS ===============
	var gid_thin: String = _seed_guild(svc4, "gd_thin_lead", "Thin Legacy", "TH")
	var thin_key := "guild:" + gid_thin
	var thin_row: Dictionary = (store.get_kv(thin_key, {}) as Dictionary).duplicate(true)
	for optional_field in ["bank", "audit", "applications", "invites", "settings"]:
		thin_row.erase(optional_field)
	store.set_kv(thin_key, thin_row)
	_free_service(svc4)
	await process_frame
	var svc5 = _new_service("GuildDurabilitySvc5")
	await process_frame
	var rebuilt: Dictionary = svc5.get_guild(gid_thin)
	_check(_roster_ids(rebuilt) == ["gd_thin_lead"] and str(rebuilt.get("leader_id", "")) == "gd_thin_lead",
		"E1 a row missing optional sections still loads the guild whole, not wiped")
	_check(int((rebuilt.get("settings", {}) as Dictionary).get("min_invite_rank", -1)) == int(svc5.GuildRank.RECRUIT)
			and bool((rebuilt.get("settings", {}) as Dictionary).get("public_applications", false))
			and bool((rebuilt.get("settings", {}) as Dictionary).get("allow_alts", false)),
		"E2 the missing settings are rebuilt with the defaults")
	_check(svc5.get_guild_bank(gid_thin).has("gold") and svc5.get_guild_audit(gid_thin, 10).is_empty(),
		"E3 the missing bank and audit sections are rebuilt empty, not refused")

	# === F. DISBAND: TOMBSTONE KEEPS THE AUDIT, GUILD NEVER RESURRECTS ====
	_check(svc5.disband_guild("gd_thin_lead"), "F1 the rebuilt guild can be disbanded")
	_check(svc5.get_guild(gid_thin).is_empty() and not svc5.is_in_guild("gd_thin_lead"),
		"F2 a disbanded guild is gone from the live map")
	var tomb_audit: Array = _audit_whats(svc5, gid_thin)
	_check(tomb_audit.has("guild_disbanded"), "F3 the disband wrote its own audit entry (%s)" % str(tomb_audit))
	_free_service(svc5)
	await process_frame
	var svc6 = _new_service("GuildDurabilitySvc6")
	await process_frame
	_check(svc6.get_guild(gid_thin).is_empty() and not svc6.is_guild_flagged(gid_thin),
		"F4 the disband tombstone is never loaded as a guild and never flagged corrupt")
	_check(_audit_whats(svc6, gid_thin).has("guild_disbanded"),
		"F5 the disband audit history stays readable after a restart")
	_free_service(svc6)
	_finish()
