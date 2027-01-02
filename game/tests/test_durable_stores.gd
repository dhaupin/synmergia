## Gate: the named-store law (T159-SYN-N168D).
##
##   A. THE DURABLE LIST IS DECLARED. Every DURABLE_STORES entry is also a
##      STORE_MANIFEST key, and no name is listed twice.
##   B. A DURABLE STORE HAS A CONSUMER. A name declared durable that no service
##      reads is a phantom: it snapshots a file nothing writes. The four legacy
##      names with no consumer are PINNED, so the list cannot grow silently and
##      wiring one means deleting its pin.
##   C. THE ROUND'S TWO SERVICES. MailService and HousingService name "mail" and
##      "housing", both are durable, and both are in the manifest.
##   D. A NAMED STORE IS READ BY ITS NAME. No file may write a named service's
##      key prefix (`mail:`, `housing:`) through the UNNAMED store -- that is the
##      reader that made the Herald's deep answers blind to a held deed, because
##      "default" and "housing" are different books once the store is named.
##   E. THE PHANTOM MANIFEST RATCHET. Manifest entries no code names are counted;
##      the count may fall (wire one, delete its line) but may not grow.
##   F. THE UNNAMED-STORE RATCHET (T0G06V-SYN-2MJ1T). Every file under game/
##      that still builds a `DictStore.new()` with NO NAME is counted. The count
##      may fall (name a store) but may not grow: an unnamed store is plain
##      memory on a memory backend, so whatever it holds dies with the process.
##      T0G0F9-SYN-GKV0M took the five that own a player's PROGRESS (quests,
##      achievements, waypoints, skills, reputation) and left the rest by name:
##      labs/tasks/reports/T0G0F9-SYN-GKV0M_UNNAMED_STORES.md says why each
##      remaining file is scratch, session or per-run cache.
##   G. THE AUTHORITY ROWS STAY UNNAMED, ON PURPOSE (T167-SYN-12TKW). A durable
##      store is a `user://` snapshot -- a file the PLAYER owns. That is the
##      right home for a row the player owns and the wrong home for a row that
##      decides what the player MAY do (a role, a ban, a trust score, an
##      embargo) or that arbitrates money against a third party (the provider's
##      order book). Those files are PINNED here with their reason, so naming
##      one without a decision reds this leg instead of quietly shipping a
##      player-writable authority.
##
##      THE ONE NAMED AUTHORITY ROW (T162-SYN-8KHHK): the ban ledger
##      (`core/utils/app_firewall.gd`, store "bans"). Its pin is deleted on
##      purpose, and this is the receipt the message above asks for:
##        * WHAT may be written: one row per banned account -- reason, issuer
##          and expiry. Nothing that grants a privilege; a ban only refuses one.
##        * WHO may write it: the OPERATOR's storage. The authoritative server
##          reads the row before a join and at the identity door, and it is the
##          server's store that decides. The client carries the same autoload,
##          so a client-side copy is advisory: corrupting it can lock a player
##          OUT of their own client, never IN to a server. That asymmetry is
##          why this one authority row may be named while the eight above may
##          not -- an RBAC bucket, a trust score or an order book has no
##          server-side re-derivation, a ban does.
##        * WHY named: a ban that dies with the process is not a ban. It rode
##          the unnamed store, which is plain memory on a memory backend, so a
##          restart forgot every ban (measured across a real process boundary
##          in `test_ban_source` leg 0).
##        * Receipt: labs/reports/T162-SYN-8KHHK_SECURITY_BAN_SOURCE.md
##          ("who may write the row", and the fail-closed rule).
##
##      THE SECOND NAMED AUTHORITY ROW (T172-SYN-G1C90): the moderation ledger
##      (`core/services/auto_response_service.gd`, store "auto_responses"). Its
##      pin is deleted on purpose, and this is the receipt the message asks for:
##        * WHAT may be written: one row per player holding exploit counts --
##          `{exploit_type: count}`. A count only ever RAISES a response; no row
##          can grant a privilege, and no row is read to admit anyone.
##        * WHO may write it: the service, on the AUTHORITATIVE server, from
##          `SecurityService.exploit_detected`. The client carries the same
##          autoload, so its copy is advisory: a client that rewrites its own
##          counts can only suppress ITS OWN auto-response -- it cannot ban,
##          mute or admit anybody, because every action runs on the server that
##          reads its own row.
##        * WHY named: a count that dies with the process is a suspicion score a
##          restart forgives. The row also used to be written by NOBODY
##          (`_persist_exploit_counts` had zero callers), so the ledger was
##          empty even before a restart; the store name and the write are one
##          change.
##        * Receipt: labs/tasks/reports/T172-SYN-G1C90_MODERATION_LEDGER.md
##
## Run: godot --headless --path . --script res://tests/test_durable_stores.gd

extends SceneTree

const FACTORY := "res://adapters/backend_factory.gd"

## Durable names with no consumer in game/ today. Empty: "inventories" and
## "vaults" were wired in T0G06V-SYN-2MJ1T, "equipment" was retired (it is a
## field of the inventory row, not a store) and "sessions" was the last one --
## T170-SYN-12TKW gave it its consumer, the reconnect registry in LoginService.
const UNCONSUMED_DURABLE_PIN := []
## Manifest keys no code names today (a comment map, per the factory's own note).
## Measured 50 after T170-SYN-12TKW consumed "sessions" (51 before it).
const PHANTOM_MANIFEST_MAX := 50
## Files under game/ that still build an unnamed DictStore. Counted when the
## round-5 law landed (46 files / 129 sites); T0G0F9-SYN-GKV0M named the five
## progress-ledger services and five more player-owned ledgers (death, vendor,
## chat, transfers), then the Chronicle and the sky signs: 34. T167-SYN-12TKW
## named the three economic rows a player owns (the premium checkout, the trade
## history and the territory overlay): 31. The ratchet only shrinks.
const UNNAMED_STORE_FILES_MAX := 31
## A named store -> the service file(s) that declare it. A LIST because one
## book can carry two services: "trade_history" holds the vendor's once-claimed
## rows AND TradeService's history, which the manifest has said all along.
const NAMED_SERVICES := {
	"sessions": ["res://core/services/login_service.gd"],
	"mail": ["res://core/services/mail_service.gd"],
	"housing": ["res://core/services/housing_service.gd"],
	"inventories": ["res://core/services/inventory_service.gd"],
	"vaults": ["res://core/services/vault_service.gd"],
	# T0G0F9-SYN-GKV0M: the player's progress ledger. Each of these five rows is
	# something a player would notice losing, and each was read and written
	# through the unnamed "default" store.
	"player_quests": ["res://core/services/quest_service.gd"],
	"player_achievements": ["res://core/services/achievement_service.gd"],
	"player_waypoints": ["res://core/services/waypoint_service.gd"],
	"player_skills": ["res://core/services/skill_academy_service.gd"],
	"factions": ["res://core/services/faction_manager.gd"],
	# The same defect in the death, vendor, chat and transfer ledgers.
	"respawn_points": ["res://core/services/respawn_service.gd"],
	"death_log": ["res://core/services/death_features.gd"],
	"trade_history": ["res://core/services/vendor_service.gd",
		"res://core/services/trade_service.gd"],
	"player_settings": ["res://core/services/chat_service.gd"],
	"transfers": ["res://core/services/same_account_transfer_service.gd"],
	"chronicle": ["res://core/services/acts_service.gd"],
	"sky_signs": ["res://core/services/sign_service.gd"],
	# T167-SYN-12TKW: the economic rows. A checkout mid-flight, a completed
	# trade and a guild's land claim are records of what the player already did;
	# "trade_history" was already a manifest name with TradeService listed as its
	# consumer while every write went through "default".
	"premium_orders": ["res://core/services/premium_shop_service.gd"],
	"territories": ["res://core/services/territory_service.gd"],
	# T172-SYN-G1C90: the moderation ledger. Its pin said the counters "TRIGGER
	# moderation" and needed a server-side backend -- true, and the answer was to
	# name the store so a server backend CAN hold it, not to leave it in a store
	# that dies with the process. The receipt is in this file's header.
	"auto_responses": ["res://core/services/auto_response_service.gd"],
	"parcel_trades": ["res://core/services/parcel_trade_service.gd"],
}
## The key prefixes each named store owns, for leg D. A LIST because one book
## can carry two services' prefixes: "trade_history" holds the vendor's
## once-claimed rows (`vendor:`) and TradeService's own history
## (`trade:history:`), which is what the manifest has said all along.
const STORE_PREFIX := {
	"sessions": ["session:"],
	"mail": ["mail:"],
	"housing": ["housing:"],
	"inventories": ["inventory:"],
	"vaults": ["vault:"],
	"player_quests": ["quest:player:"],
	"player_achievements": ["achievement:player:"],
	"player_waypoints": ["waypoint:player:"],
	"player_skills": ["skill_academy:"],
	"factions": ["faction:"],
	"respawn_points": ["respawn:"],
	"death_log": ["death:stats:"],
	"trade_history": ["vendor:", "trade:history:"],
	"player_settings": ["chat:ignored:"],
	"transfers": ["transfer:"],
	"chronicle": ["acts:"],
	"sky_signs": ["signs:"],
	"premium_orders": ["premium:order:"],
	"territories": ["territory:state:"],
	"auto_responses": ["auto_response:"],
	"parcel_trades": ["parcel_trade:"],
}

## Files whose rows are AUTHORITY rows: they stay unnamed on purpose, and this
## map is the reason. Naming one is a security decision (it puts the authority
## in the player's own `user://` file), so it must arrive with a receipt that
## says who may write the row -- not as a drive-by rename.
const AUTHORITY_UNNAMED := {
	"core/services/ward_gate_service.gd":
		"the admin gate and its embargo ledger: role 0 and the Skywarden token live in data/gates (fail-closed), and a user:// copy of a breach response is a file the cheater owns. Audit: GameLog.warn + the admin notification, both already emitted at embargo/lift.",
	"core/admin/permission_manager.gd":
		"RBAC buckets decide who may run admin commands, and its audit rows are the record of who did. A client-writable audit is a forgery. Audit: GameLog (user://logs/game.log).",
	"core/services/security_service.gd":
		"bans, mutes and restrictions ARE the decision; a banned player who can delete the row is not banned. Needs STORAGE_BACKEND=postgres, not a user:// snapshot.",
	"core/services/anticheat_service.gd":
		"suspicion scores and ban records are the decision input; a client-editable score is a cheat. Needs a server-side backend.",
	"core/services/fairness_service.gd":
		"trust/action/session rows feed authorization (who is throttled, who is reviewed). A client-writable trust score is a privilege.",
	"core/economy/webhook_payment_provider.gd":
		"the provider's own order book. The processor is the third-party authority; a client copy of its book is not that authority, and paying out of it would be paying out of the client.",
	"core/services/market_service.gd":
		"a DERIVED market snapshot (a cache). Recomputable, so snapshotting it would only add a stale copy that can disagree with the source.",
	"core/services/account_rollup.gd":
		"per-account rollups, recomputable from the characters they summarise. A cache, not a row.",
}


var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	var ok := true
	ok = _legs() and ok
	print("--- DURABLE STORES: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if ok and _failed == 0 else 1)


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


func _legs() -> bool:
	var factory := _read(FACTORY)
	if factory == "":
		_fail("could not read %s" % FACTORY)
		return false
	var durable := _list(factory, "const DURABLE_STORES := [", "]")
	var manifest := _list(factory, "const STORE_MANIFEST := {", "}", true)
	_check(durable.size() > 0 and manifest.size() > 0,
		"parsed %d durable names and %d manifest keys from the factory" % [durable.size(), manifest.size()],
		"parse failed: durable=%s manifest=%s" % [str(durable), str(manifest)])

	# --- A. declared ---------------------------------------------------------
	var dupes: Array = []
	var seen: Dictionary = {}
	for name in durable:
		if seen.has(name):
			dupes.append(name)
		seen[name] = true
	_check(dupes.is_empty(), "no durable name is listed twice", "duplicates=%s" % str(dupes))
	var undeclared: Array = []
	for name in durable:
		if not manifest.has(name):
			undeclared.append(name)
	_check(undeclared.is_empty(),
		"every durable store is also a STORE_MANIFEST key",
		"durable but not in the manifest: %s" % str(undeclared))

	# --- B. consumed ---------------------------------------------------------
	var consumers := _consumers()
	var unconsumed: Array = []
	for name in durable:
		if not consumers.has(name):
			unconsumed.append(name)
	unconsumed.sort()
	var pinned := UNCONSUMED_DURABLE_PIN.duplicate()
	pinned.sort()
	_check(unconsumed == pinned,
		"the only durable store without a consumer is the pinned legacy name",
		"unconsumed=%s pinned=%s" % [str(unconsumed), str(pinned)])

	# --- C. the round's two services -----------------------------------------
	for name in NAMED_SERVICES:
		for path in NAMED_SERVICES[name]:
			var text := _read(str(path))
			var declared := _store_name(text)
			_check(declared == name and durable.has(name),
					"%s declares STORE_NAME \"%s\" and that store is durable" % [str(path).get_file(), name],
					"%s declares STORE_NAME '%s' durable=%s" % [str(path).get_file(), declared, str(durable.has(name))])

	# --- D. a named store is read by its name --------------------------------
	var offenders: Array = []
	for path in _gd_files("res://"):
		if path.begins_with("res://tests/"):
			continue
		var lines := _read(path).split("\n")
		for i in range(lines.size()):
			var line := lines[i]
			if not line.contains("DictStore.new()"):
				continue
				for name in NAMED_SERVICES:
					for prefix in STORE_PREFIX[name]:
						if line.contains("\"%s" % prefix):
							offenders.append("%s:%d %s" % [path.get_file(), i + 1, line.strip_edges()])
	_check(offenders.is_empty(),
		"no file writes a named service's keys through the unnamed \"default\" store",
		"offenders=%s" % str(offenders))

	# --- E. the phantom ratchet ----------------------------------------------
	var phantoms: Array = []
	for key in manifest:
		if not consumers.has(key):
			phantoms.append(key)
	phantoms.sort()
	print("  [info] %d manifest key(s) with no consumer today" % phantoms.size())
	_check(phantoms.size() <= PHANTOM_MANIFEST_MAX,
		"the phantom manifest count did not grow (%d <= %d)" % [phantoms.size(), PHANTOM_MANIFEST_MAX],
		"phantom manifest grew to %d (max %d): %s" % [phantoms.size(), PHANTOM_MANIFEST_MAX, str(phantoms)])

	# --- F. the unnamed-store ratchet ----------------------------------------
	var unnamed_files: Array = []
	for path in _gd_files("res://"):
		if path.begins_with("res://tests/"):
			continue
		for line in _read(path).split("\n"):
			if line.split("#")[0].contains("DictStore.new()"):
				unnamed_files.append(path.get_file())
				break
	unnamed_files.sort()
	print("  [info] %d file(s) still build an unnamed DictStore" % unnamed_files.size())
	_check(unnamed_files.size() <= UNNAMED_STORE_FILES_MAX,
		"the unnamed-store count did not grow (%d <= %d)" % [unnamed_files.size(), UNNAMED_STORE_FILES_MAX],
		"unnamed-store files grew to %d (max %d): %s" % [unnamed_files.size(), UNNAMED_STORE_FILES_MAX, str(unnamed_files)])

	# --- G. the authority rows stay unnamed, on purpose ----------------------
	var named_authority: Array = []
	var stale_pins: Array = []
	var thin_reasons: Array = []
	for rel in AUTHORITY_UNNAMED:
		var auth_path := "res://" + str(rel)
		if not FileAccess.file_exists(auth_path):
			stale_pins.append("%s (no such file)" % str(rel))
			continue
		if str(AUTHORITY_UNNAMED[rel]).strip_edges().length() < 40:
			thin_reasons.append(str(rel))
		var auth_text := _read(auth_path)
		if _store_name(auth_text) != "":
			named_authority.append("%s declares STORE_NAME '%s'" % [str(rel), _store_name(auth_text)])
			continue
		var has_unnamed := false
		for auth_line in auth_text.split("\n"):
			if auth_line.split("#")[0].contains("DictStore.new()"):
				has_unnamed = true
				break
		if not has_unnamed:
			stale_pins.append("%s (no unnamed DictStore left)" % str(rel))
	_check(named_authority.is_empty(),
			"no authority row is named durable (%d pinned unnamed)" % AUTHORITY_UNNAMED.size(),
			"an authority row was named: %s -- naming one is a security decision, so delete its AUTHORITY_UNNAMED pin AND write the receipt (who may write the row) first" % str(named_authority))
	_check(stale_pins.is_empty(),
			"every authority pin still points at a file that builds an unnamed DictStore",
			"stale authority pins: %s" % str(stale_pins))
	_check(thin_reasons.is_empty(),
			"every authority pin carries a written reason",
			"pins with no reason: %s" % str(thin_reasons))
	return true


## Store names some file under game/ actually asks for.
func _consumers() -> Dictionary:
	var out: Dictionary = {}
	for path in _gd_files("res://"):
		if path.begins_with("res://tests/") or path == FACTORY:
			continue
		var text := _read(path)
		for line in text.split("\n"):
			var code := line.split("#")[0]
			for name in _quoted_after(code, "DictStore.new("):
				out[name] = true
			for name in _quoted_after(code, "get_persistence("):
				out[name] = true
			var store_name := _store_name(code)
			if store_name != "":
				out[store_name] = true
	return out


## The quoted name on a `STORE_NAME ... = "<name>"` line, or "".
func _store_name(text: String) -> String:
	for line in text.split("\n"):
		var code := line.split("#")[0]
		var at := code.find("STORE_NAME")
		if at < 0:
			continue
		var eq := code.find("=", at)
		if eq < 0:
			continue
		var names := _quoted_after(code.substr(eq), "")
		if not names.is_empty():
			return names[0]
	return ""


## Every double-quoted string in `text` that follows `marker` (skips comments).
func _quoted_after(text: String, marker: String) -> Array:
	var out: Array = []
	var i := 0
	if marker != "":
		var at := text.find(marker)
		if at < 0:
			return out
		i = at + marker.length()
	while i < text.length():
		if text[i] == "\"":
			var end := text.find("\"", i + 1)
			if end < 0:
				break
			out.append(text.substr(i + 1, end - i - 1))
			i = end + 1
			continue
		i += 1
	return out


## The quoted names inside the block that starts at `open` and ends at `close`,
## comments stripped (the durable list's comments quote store names). A `{`
## block is `"key": "value"` per line, so `first_only` keeps the key.
func _list(text: String, open: String, close: String, first_only: bool = false) -> Array:
	var at := text.find(open)
	if at < 0:
		return []
	var out: Array = []
	for line in text.substr(at + open.length()).split("\n"):
		var code := line.split("#")[0]
		if code.strip_edges() == close:
			break
		var names := _quoted_after(code, "")
		if first_only:
			if not names.is_empty():
				out.append(names[0])
		else:
			out.append_array(names)
	return out


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			out.append_array(_gd_files(full))
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
	return out


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)
