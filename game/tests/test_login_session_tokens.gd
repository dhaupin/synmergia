extends SceneTree

## The session-token law (LoginService). The token is the credential a peer
## will bind with (issue #404), so its lifecycle has to be honest even before
## a door reads it:
##   1. LOGIN mints a token and writes the session ROW to the named
##      "sessions" store under session:<token> -> {account, ..., last_seen}.
##   2. LOGOUT deletes exactly that token.
##   3. INVALIDATE-ALL invalidates ALL of them. The old body deleted only the
##      one token this process happened to hold, so a second live session for
##      the same account (a second window, a second shard, a crash before
##      logout) kept working through a "restore invalidated every session"
##      event -- the name was a lie.
##   4. VALIDATE answers the question the door will ask: which account does
##      this token belong to, or "" when it is unknown, expired, logged out or
##      issued before the last invalidate-all.
## Run:
##   godot --headless --path . --script res://tests/test_login_session_tokens.gd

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

## The session ROW lives in the named "sessions" store (the reconnect
## registry), not in the cache: the cache keeps only the epoch counter.
func _store() -> DictStore:
	return DictStore.new("sessions")

func _stored(token: String) -> bool:
	return _store().has_key("session:" + token)

func _epoch() -> int:
	var row = _cache.fetch("session_epoch") if _cache != null else null
	return int(row) if row != null else 0

func _now() -> int:
	return int(Time.get_unix_time_from_system())

func _run() -> void:
	_login = root.get_node_or_null("LoginService")
	if _login == null:
		_fail("LoginService is not reachable")
		return
	var ar = _login._adapter_registry()
	_cache = ar.get_cache("session_cache") if ar else null
	if _cache == null:
		_fail("the session cache is not reachable")
		return

	_account = "token_probe_%d" % Time.get_ticks_msec()
	if not _login.register(_account, "hunter2", "Token Probe", "token@example.com"):
		_fail("the probe account did not register")
		return

	# 1. LOGIN mints and stores.
	var token_a := str(_login.get_current_session_token())
	if token_a.is_empty() or not _stored(token_a):
		_fail("login did not store its token in the sessions store")
		return
	var row = _store().get_value("session:" + token_a)
	if not (row is Dictionary) or str((row as Dictionary).get("account", "")) != _account:
		_fail("the stored session row does not name the account: " + str(row))
		return
	_ok("login mints a token and stores it under session:<token> -> account")

	# 4a. VALIDATE answers with the account for a live token.
	if str(_login.validate_session(token_a)) != _account:
		_fail("validate_session refused a live token: '%s'" % str(_login.validate_session(token_a)))
		return
	_ok("validate_session resolves a live token to its account")

	# 2. LOGOUT deletes exactly that token.
	_login.logout()
	if _stored(token_a):
		_fail("logout left its own token in the sessions store")
		return
	if str(_login.validate_session(token_a)) != "":
		_fail("validate_session accepted a logged-out token")
		return
	_ok("logout deletes the token and validate_session refuses it")

	# 3. INVALIDATE-ALL invalidates ALL. Two logins leave two live tokens
	# (the first is still in the cache when the second mints); the
	# invalidate-all event must kill both.
	if not _login.login(_account, "hunter2"):
		_fail("the first re-login failed")
		return
	var token_b := str(_login.get_current_session_token())
	if not _login.login(_account, "hunter2"):
		_fail("the second re-login failed")
		return
	var token_c := str(_login.get_current_session_token())
	if token_b == token_c:
		_fail("two logins minted the same token")
		return
	if not _stored(token_b) or not _stored(token_c):
		_fail("the two logins did not leave two live tokens")
		return
	_login.invalidate_all_tokens()
	# The current token's row is deleted outright.
	if _stored(token_c):
		_fail("invalidate_all_tokens left the current token row alive")
		return
	# EVERY earlier token is retired by the door. The cache interface has no
	# key scan, so a retired row may linger until its TTL -- what makes the
	# invalidation real is that no door will resolve it, which is what this
	# asserts. (Before the epoch, an older row stayed fully usable.)
	if str(_login.validate_session(token_b)) != "":
		_fail("invalidate_all_tokens left an older token resolvable (the name is a lie)")
		return
	if str(_login.validate_session(token_c)) != "":
		_fail("invalidate_all_tokens left the current token resolvable")
		return
	# And the service still mints working tokens after the bump.
	if not _login.login(_account, "hunter2"):
		_fail("a login after invalidate_all_tokens was refused")
		return
	if str(_login.validate_session(str(_login.get_current_session_token()))) != _account:
		_fail("a token minted after invalidate_all_tokens does not resolve")
		return
	_login.logout()
	_ok("invalidate_all_tokens retires every earlier token and the next login still works")

	# 4b. An unknown token never resolves.
	if str(_login.validate_session("deadbeef" .repeat(4))) != "":
		_fail("validate_session resolved an unknown token")
		return
	if str(_login.validate_session("")) != "":
		_fail("validate_session resolved an empty token")
		return
	_ok("validate_session refuses an unknown and an empty token")

	# 4c. An IDLE token never resolves, and the refusal DELETES its row.
	var doomed := "expired_probe_token"
	var stale: int = _now() - int(_login.SESSION_TTL_SEC) - 60
	_store().set_value("session:" + doomed, {
		"token": doomed, "account": _account, "character": "", "shard": "",
		"zone": "", "minted_at": stale, "last_seen": stale, "epoch": _epoch(),
	})
	if str(_login.validate_session(doomed)) != "":
		_fail("validate_session accepted an idle token")
		return
	if _stored(doomed):
		_fail("validate_session left an idle row in the sessions store")
		return
	_ok("an idle token is refused by validate_session and its row is deleted")

	print("LOGIN-SESSION-TOKENS-ALL-OK")
	quit(0)
