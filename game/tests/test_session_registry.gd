extends SceneTree

## The reconnect registry (LoginService, the named "sessions" store).
##
## `sessions` was a declared durable name with NO consumer: the session row
## lived in the cache, which keeps {account, epoch} and nothing about WHERE the
## session is or WHEN it was last seen. This test pins the row and its one
## expiry rule:
##   A. LOGIN writes ONE row per session -- who, where, when, and the token --
##      into the named store (not "default", not the cache).
##   B. VALIDATE is the heartbeat: it resolves the row AND refreshes last_seen.
##   C. An IDLE row (last_seen past SESSION_TTL_SEC) is refused and DELETED.
##   D. sweep_expired() deletes stale rows and keeps live ones (the boot door).
##   E. MAX_SESSION_ROWS is a hard cap: the oldest rows go first.
##   F. mark_presence() stamps the character and the zone the body stands in.
##   G. invalidate_all_tokens() erases every row (no dead row lingers).
##
## Run:
##   godot --headless --path . --script res://tests/test_session_registry.gd

const DictStore = preload("res://adapters/persistence/dict_store.gd")

var _login = null
var _cache = null
var _account := ""

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

func _store() -> DictStore:
	return DictStore.new("sessions")

func _now() -> int:
	return int(Time.get_unix_time_from_system())

func _epoch() -> int:
	var row = _cache.fetch("session_epoch") if _cache != null else null
	return int(row) if row != null else 0

## Write a row that only the expiry/cap legs use, so those legs never depend on
## a real login.
func _seed_row(token: String, seen: int, account: String = "seed") -> void:
	_store().set_value("session:" + token, {
		"token": token, "account": account, "character": "", "shard": "",
		"zone": "", "minted_at": seen, "last_seen": seen, "epoch": _epoch(),
	})

func _run() -> void:
	_login = root.get_node_or_null("LoginService")
	if _login == null:
		_fail("LoginService is not reachable")
		return
	if str(_login.STORE_NAME) != "sessions":
		_fail("LoginService does not name the sessions store: '%s'" % str(_login.STORE_NAME))
		return
	var ar = _login._adapter_registry()
	_cache = ar.get_cache("session_cache") if ar else null

	# --- A. login writes ONE row with the who/where/when/token shape ----------
	_account = "registry_probe_%d" % Time.get_ticks_msec()
	if not _login.register(_account, "hunter2", "Registry Probe", "registry@example.com"):
		_fail("the probe account did not register")
		return
	var token := str(_login.get_current_session_token())
	if token.is_empty():
		_fail("login minted no token")
		return
	if not _store().has_key("session:" + token):
		_fail("login did not write the row to the named sessions store")
		return
	if DictStore.new().has_key("session:" + token):
		_fail("the row was written to the UNNAMED default store")
		return
	var row: Dictionary = _store().get_value("session:" + token)
	for field in ["token", "account", "character", "shard", "zone", "minted_at", "last_seen", "epoch"]:
		if not row.has(field):
			_fail("the session row has no '%s': %s" % [field, str(row)])
			return
	if str(row["token"]) != token or str(row["account"]) != _account:
		_fail("the row does not name its own token/account: " + str(row))
		return
	if int(row["last_seen"]) <= 0 or int(row["minted_at"]) <= 0:
		_fail("the row carries no timestamps: " + str(row))
		return
	_ok("login writes one row with who/where/when/token to the named store")

	# --- B. validate is the heartbeat ----------------------------------------
	# Age the row by an hour WITHOUT expiring it, then validate: the answer must
	# be the account AND last_seen must move forward (a client that keeps
	# resuming keeps its session).
	var aged := _now() - 3600
	row["last_seen"] = aged
	_store().set_value("session:" + token, row)
	if str(_login.validate_session(token)) != _account:
		_fail("validate_session refused a live row")
		return
	var heartbeated: Dictionary = _store().get_value("session:" + token)
	if int(heartbeated["last_seen"]) <= aged:
		_fail("validate_session did not refresh last_seen (%d -> %d)" % [aged, int(heartbeated["last_seen"])])
		return
	_ok("validate_session resolves the row and refreshes last_seen")

	# --- C. an idle row is refused AND deleted --------------------------------
	var stale: int = _now() - int(_login.SESSION_TTL_SEC) - 60
	_seed_row("idle_probe", stale)
	if str(_login.validate_session("idle_probe")) != "":
		_fail("validate_session accepted a row past the idle window")
		return
	if _store().has_key("session:idle_probe"):
		_fail("the refused idle row was left in the store")
		return
	_ok("an idle row is refused by validate_session and deleted")

	# --- D. the sweep door ----------------------------------------------------
	_seed_row("sweep_dead_1", stale)
	_seed_row("sweep_dead_2", stale - 3600)
	_seed_row("sweep_live", _now())
	var swept := int(_login.sweep_expired())
	if swept < 2:
		_fail("sweep_expired reported %d rows, expected >= 2" % swept)
		return
	if _store().has_key("session:sweep_dead_1") or _store().has_key("session:sweep_dead_2"):
		_fail("sweep_expired left a stale row behind")
		return
	if not _store().has_key("session:sweep_live"):
		_fail("sweep_expired deleted a LIVE row")
		return
	_ok("sweep_expired deletes stale rows and keeps live ones")

	# --- E. the cap is a hard bound ------------------------------------------
	# Fill past the cap with rows of increasing age, then sweep: the count comes
	# back to MAX_SESSION_ROWS and the OLDEST rows are the ones that went.
	var over := int(_login.MAX_SESSION_ROWS) + 4
	for i in range(over):
		_seed_row("cap_%04d" % i, _now() - 10 - i)
	_login.sweep_expired()
	var live_rows := _store().load_prefix("session:")
	if live_rows.size() > int(_login.MAX_SESSION_ROWS):
		_fail("the cap did not bound the store: %d rows > %d" % [live_rows.size(), int(_login.MAX_SESSION_ROWS)])
		return
	if _store().has_key("session:cap_%04d" % (over - 1)):
		_fail("the OLDEST row survived the cap sweep")
		return
	if not _store().has_key("session:cap_0000"):
		_fail("the NEWEST row was swept by the cap")
		return
	_ok("the cap sweeps the oldest rows first (%d rows <= %d)" % [live_rows.size(), int(_login.MAX_SESSION_ROWS)])

	# --- F. presence stamps the character and the zone ------------------------
	_login.mark_presence("char_probe", "zone_starter_plains")
	var presence: Dictionary = _store().get_value("session:" + token)
	if str(presence["character"]) != "char_probe" or str(presence["zone"]) != "zone_starter_plains":
		_fail("mark_presence did not stamp character/zone: " + str(presence))
		return
	var rows: Dictionary = _login.session_rows()
	if not rows.has(token):
		_fail("session_rows() does not list the live session")
		return
	_ok("mark_presence stamps the character and the zone; session_rows lists it")

	# --- G. invalidate-all erases every row -----------------------------------
	_seed_row("doomed_a", _now())
	_seed_row("doomed_b", _now())
	_login.invalidate_all_tokens()
	var left := _store().load_prefix("session:")
	if not left.is_empty():
		_fail("invalidate_all_tokens left %d row(s) behind: %s" % [left.size(), str(left.keys())])
		return
	if str(_login.validate_session(token)) != "":
		_fail("a token survived invalidate_all_tokens")
		return
	_ok("invalidate_all_tokens erases every row and no token resolves")

	print("SESSION-REGISTRY-ALL-OK")
	quit(0)
