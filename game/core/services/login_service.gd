## LoginService - Account login, registration, and session management
##
## Persists accounts + hashed passwords in user://accounts.json so the
## game is fully playable offline (single-machine / dev). When a real
## authoritative server is connected, the same API can be re-pointed
## to NetworkManager RPCs without touching UI code.
##
## Security notes:
##  - Passwords are PBKDF2-hashed with a per-account salt via Godot's
##    HashingContext (SHA-256, 4096 iterations). Plaintext is never
##    written to disk.
##  - Login attempts are rate-limited through QoSService to mitigate
##    brute force (5 attempts / 10s / account).
##  - Display names flow through SecurityService.validate_player_name.
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

# QoSService exposes a static facade (QoSService.rate_limit(...)), so a
# const preload here resolves to the class and the static methods still
# dispatch to the singleton at runtime -- no shadow.
const CacheStore = preload("res://adapters/cache/cache_store.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")
const SeedReceiptScript = preload("res://core/schemas/seed_receipt.gd")
const SeedChainScript = preload("res://core/frame/kv/seed_chain.gd")

## The reconnect registry: one row per live session, keyed `session:<token>`.
## A row is {token, account, character, shard, zone, minted_at, last_seen,
## epoch} -- WHO holds the session, WHERE (shard, zone), WHEN it was minted and
## last seen, and the token a client presents to resume. Named durable so a
## browser reload comes back to a resumable session instead of a stranger.
const STORE_NAME: String = "sessions"
const _session_key_prefix := "session:"
var _handoff_notes: int = 0
## The IDLE window, and the one expiry rule: a row is live while
## `now - last_seen <= SESSION_TTL_SEC`. `validate_session` is the heartbeat
## (it refreshes `last_seen`), and `sweep_expired()` deletes what it refuses.
const SESSION_TTL_SEC := 86400  # 24 hours
## A hard ceiling on live rows. A mint past it drops the oldest rows first, so
## the registry is bounded by construction even if sessions are never logged out.
const MAX_SESSION_ROWS := 512
const _session_cache_name := "session_cache"
## The session EPOCH. Every row carries the epoch it was minted in, and
## invalidate-all simply bumps this counter: every older token fails the epoch
## check at once, across every process sharing the cache. (The counter lives in
## the cache because it is a cross-shard counter, not a row; the ROWS live in
## the named "sessions" store, which can be scanned, so a bump also sweeps them.)
const _session_epoch_key := "session_epoch"

## Helper functions to safely resolve autoloads (avoids parse-time "Identifier not declared")
func _adapter_registry() -> Variant:
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("AdapterRegistry")

func _network_manager() -> Variant:
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("NetworkManager")

## This is the client-side gate. Server should always re-validate.

signal login_succeeded(account_id: String)
signal login_failed(reason: String)
signal logged_out
signal account_registered(account_id: String)
signal seed_receipt_ready(character_id: String, receipt: Resource)

const PBKDF2_ITERATIONS := 4096
const HASH_BYTES := 32                # SHA-256 output
const SALT_BYTES := 16
const MAX_LOGIN_ATTEMPTS := 5
const LOGIN_COOLDOWN_SEC := 10.0
const SESSION_TOKEN_BYTES := 24
const MAX_ACCOUNT_ID_LENGTH := 64
const MAX_PASSWORD_LENGTH := 256

## DictStore key prefix for accounts
const _kv_prefix := "login:account:"

## The one id an offline profile may own. Reserved: registration of this name is
## refused below, so no account can shadow a local player's saves.
const OFFLINE_PROFILE_ID := "offline"

static var instance: LoginService

# In-memory state
var _current_account_id: String = ""
var _current_session_token: String = ""
## Why the last build_seed_receipt refused ("" when it did not). The peer
## hears this by name instead of a bare "failed to build".
var seed_receipt_refusal: String = ""
var _failed_attempts: Dictionary = {}   # account_id -> [timestamps]
var _offline: bool = false              # the current session is a local profile

# Disk-backed state (id -> {salt, hash, display_name, created_at})
var _accounts: Dictionary = {}

func _ready() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_accounts()
	# A row that outlived its idle window is a leak, so boot sweeps before
	# anyone can read the registry.
	var swept := sweep_expired()
	_connect_zone_heartbeat.call_deferred()
	GameLog.info("LoginService: Ready (%d stored accounts, %d expired session row(s) swept)" % [_accounts.size(), swept])


## The named store this service owns. Every session row goes through here, so
## the name in DURABLE_STORES is the name the rows are actually written under.
func _store() -> DictStore:
	return DictStore.new(STORE_NAME)


## The world tells the session where the body is: ZoneManager announces a
## player's zone, and that is the one place a live session's `zone` moves.
func _connect_zone_heartbeat() -> void:
	var ml = Engine.get_main_loop()
	if not ml is SceneTree:
		return
	var zones = (ml as SceneTree).root.get_node_or_null("ZoneManager")
	if zones == null or not zones.has_signal("player_entered_zone"):
		return
	if not zones.player_entered_zone.is_connected(_on_player_entered_zone):
		zones.player_entered_zone.connect(_on_player_entered_zone)


func _on_player_entered_zone(entity, zone) -> void:
	if entity == null or not ("entity_id" in entity):
		return
	var zone_id: String = str(zone.id) if zone != null and "id" in zone else ""
	mark_presence(str(entity.entity_id), zone_id)


# == Public API =========================================================

func login(account_id: String, password: String) -> bool:
	account_id = _sanitize_id(account_id)
	if account_id.length() > MAX_ACCOUNT_ID_LENGTH or password.length() > MAX_PASSWORD_LENGTH:
		_fail("Incorrect password")
		return false
	if not _check_rate_limit(account_id):
		_fail("Too many attempts. Please wait before trying again.")
		return false

	# The subaccount has NO login door (labs/prd-agent-play.md sec 17.1):
	# it is a managed agent lane, never logged into by anyone -- human or
	# agent. Agents connect through the parent human's presence gate.
	if _is_managed(account_id):
		_fail("This account is managed by a human account; agents connect through the parent's presence.")
		return false

	if not _accounts.has(account_id):
		_fail("Account not found")
		return false

	if not _verify_password(account_id, password):
		_fail("Incorrect password")
		return false

	_current_account_id = account_id
	_current_session_token = _mint_session_token()
	_failed_attempts.erase(account_id)

	_mint_session_row(account_id)

	if AccountService:
		AccountService.update_last_login(account_id)
	if AccountRollup:
		AccountRollup.rebuild_rollup_static(account_id)
	GameLog.info("LoginService: %s logged in" % account_id)
	login_succeeded.emit(account_id)
	return true

func register(account_id: String, password: String, display_name: String = "", email: String = "") -> bool:
	account_id = _sanitize_id(account_id)
	if account_id == "":
		_fail("Account name cannot be empty")
		return false
	if account_id.length() > MAX_ACCOUNT_ID_LENGTH:
		_fail("Account name is too long")
		return false
	# The subaccount id space is reserved (sec 17.1): a human may not
	# register an id in it (no squatting the managed lane's name).
	if account_id.ends_with("~agent"):
		_fail("That account name is reserved.")
		return false
	if account_id == OFFLINE_PROFILE_ID:
		_fail("That account name is reserved for the offline profile.")
		return false
	if password.length() < 6:
		_fail("Password must be at least 6 characters")
		return false
	if password.length() > MAX_PASSWORD_LENGTH:
		_fail("Password is too long")
		return false
	if _accounts.has(account_id):
		_fail("Account already exists")
		return false

	if not _valid_email(email):
		_fail("A valid email is required to create an account")
		return false
	# Display name is OPTIONAL (the panel says so). An empty one falls back
	# to the account id below, so only validate a name the player actually
	# typed -- validating "" would reject every blank-field registration as
	# "Name too short".
	if display_name.strip_edges() != "":
		var validation: Dictionary = SecurityService.validate_player_name(display_name) if SecurityService else {"valid": true}
		if not validation.get("valid", true):
			_fail("Display name invalid: %s" % validation.get("reason", "unknown"))
			return false

	var salt := _random_bytes(SALT_BYTES)
	var hash := _derive_hash(password, salt)
	_accounts[account_id] = {
		"salt": salt.hex_encode(),
		"hash": hash.hex_encode(),
		"display_name": display_name if display_name != "" else account_id,
		"email": email.strip_edges(),
		"created_at": Time.get_unix_time_from_system(),
	}
	_persist_account(account_id)

	# Mirror to AccountService so the rest of the game sees a real account
	if AccountService:
		AccountService.create_account(account_id, email.strip_edges())

	GameLog.info("LoginService: Registered %s" % account_id)
	account_registered.emit(account_id)

	# Auto-login after register
	return login(account_id, password)

func logout() -> void:
	if _current_account_id == "":
		return
	var prev := _current_account_id
	var prev_token := _current_session_token
	_current_account_id = ""
	_current_session_token = ""
	_offline = false
	# Remove the session ROW (the token is dead the moment its row is gone)
	if prev_token != "":
		_store().erase(_session_key_prefix + prev_token)

	GameLog.info("LoginService: %s logged out" % prev)
	logged_out.emit()

## Invalidates ALL session tokens (called on manifest restore). Bumping the
## epoch retires every token minted before now -- including one minted by
## another process, and one this process forgot when it crashed. Deleting
## only the current token (the old body) left every other live session
## working through a "restore invalidated every session" event.
func invalidate_all_tokens() -> void:
	GameLog.info("LoginService: Invalidating all session tokens")

	var ar = _adapter_registry()
	var session_cache: CacheStore = ar.get_cache(_session_cache_name) if ar else null
	var epoch := 0
	if session_cache:
		epoch = _session_epoch(session_cache) + 1
		session_cache.store(_session_epoch_key, epoch, 0)

	# Every row minted in an older epoch is retired NOW, not at its idle window:
	# the store can be scanned, so a bump is a sweep and no dead row lingers.
	var retired: Array = _store().load_prefix(_session_key_prefix).keys()
	if _current_session_token != "" and not retired.has(_session_key_prefix + _current_session_token):
		retired.append(_session_key_prefix + _current_session_token)
	if not retired.is_empty():
		_store().erase_batch(retired)

	# Clear current session
	_current_account_id = ""
	_current_session_token = ""

	# Clear rate limit tracking
	_failed_attempts.clear()

	# Emit signal for any listeners
	logged_out.emit()
	GameLog.info("LoginService: All tokens invalidated")

func is_logged_in() -> bool:
	return _current_account_id != ""

func get_current_account_id() -> String:
	return _current_account_id

## The door a peer binding will ask: which account does this token belong
## to? "" means unknown, expired, logged out, or minted before the last
## invalidate-all. This is also the HEARTBEAT: a live row's `last_seen` is
## refreshed here, so a client that keeps resuming keeps its session, and a
## client that stops is swept by the idle window.
func validate_session(token: String) -> String:
	if token.strip_edges() == "":
		return ""
	var key := _session_key_prefix + token
	var row = _store().get_value(key)
	if not row is Dictionary:
		return ""
	var now := _now()
	if _row_expired(row, now):
		_store().erase(key)
		return ""
	var ar = _adapter_registry()
	var session_cache: CacheStore = ar.get_cache(_session_cache_name) if ar else null
	var epoch := int((row as Dictionary).get("epoch", 0))
	var current_epoch := _session_epoch(session_cache) if session_cache != null else 0
	if epoch != current_epoch:
		return ""
	var account := str((row as Dictionary).get("account", ""))
	if account == "":
		return ""
	(row as Dictionary)["last_seen"] = now
	_store().set_value(key, row)
	return account


# == The reconnect registry ==============================================

## One row per live session: WHO (account, character), WHERE (shard, zone),
## WHEN (minted_at, last_seen), and the token a client presents to resume.
func session_rows(now: int = -1) -> Dictionary:
	var at := _now() if now < 0 else now
	var rows := _store().load_prefix(_session_key_prefix)
	var live: Dictionary = {}
	for key in rows:
		var row = rows[key]
		if not row is Dictionary:
			continue
		if _row_expired(row, at):
			_store().erase(str(key))
			continue
		live[str(key).trim_prefix(_session_key_prefix)] = row
	return live


## The row for one token, or {} (an expired row is deleted on the way out).
func session_row(token: String, now: int = -1) -> Dictionary:
	if token.strip_edges() == "":
		return {}
	var at := _now() if now < 0 else now
	var key := _session_key_prefix + token
	var row = _store().get_value(key)
	if not row is Dictionary:
		return {}
	if _row_expired(row, at):
		_store().erase(key)
		return {}
	return row


## Delete every row past its idle window, then drop the oldest rows beyond
## MAX_SESSION_ROWS. Returns how many rows went. Called at boot, by the tests
## and by any operator door that wants the registry trimmed now.
func sweep_expired(now: int = -1) -> int:
	var at := _now() if now < 0 else now
	var rows := _store().load_prefix(_session_key_prefix)
	var dead: Array = []
	for key in rows:
		var row = rows[key]
		if not row is Dictionary or _row_expired(row, at):
			dead.append(str(key))
	# The cap is a hard bound: oldest `last_seen` goes first, so a mint storm
	# can never grow the registry past MAX_SESSION_ROWS.
	var live: Array = []
	for key in rows:
		if not dead.has(str(key)):
			live.append({"key": str(key), "seen": int((rows[key] as Dictionary).get("last_seen", 0))})
	if live.size() > MAX_SESSION_ROWS:
		live.sort_custom(func(a, b): return a["seen"] < b["seen"])
		for i in range(live.size() - MAX_SESSION_ROWS):
			dead.append(live[i]["key"])
	if dead.is_empty():
		return 0
	_store().erase_batch(dead)
	return dead.size()


## A handoff moves ROSTER ownership, and the session row records the new
## owner WITHOUT moving `shard`: `shard` is where the client's SOCKET is, and
## moving it strands the client's stream (measured on the order probe: 20 of
## 160 events left the client's shard at the seams). Delivery follows `shard`,
## game logic follows `owner`. Returns how many rows were stamped.
func note_handoff(character_id: String, from_shard: String, to_shard: String) -> int:
	if character_id.strip_edges() == "" or to_shard.strip_edges() == "":
		return 0
	var stamped: int = 0
	for token in session_rows().keys():
		var key := _session_key_prefix + str(token)
		var row = _store().get_value(key)
		if not row is Dictionary:
			continue
		if str((row as Dictionary).get("character", "")) != character_id:
			continue
		if str((row as Dictionary).get("owner", "")) == to_shard:
			continue
		(row as Dictionary)["owner"] = to_shard
		(row as Dictionary)["handed_from"] = from_shard
		(row as Dictionary)["last_seen"] = _now()
		_store().set_value(key, row)
		stamped += 1
	_handoff_notes += stamped
	return stamped


## The shard holding this character's SOCKET (the delivery target), or ""
## when no live session names it. The roster owns the player; this is where
## the client actually is, which is what a routed event must reach.
func delivery_shard(character_id: String) -> String:
	if character_id.strip_edges() == "":
		return ""
	for token in session_rows().keys():
		var row = _store().get_value(_session_key_prefix + str(token))
		if not row is Dictionary:
			continue
		if str((row as Dictionary).get("character", "")) == character_id:
			return str((row as Dictionary).get("shard", ""))
	return ""


## How many session rows have recorded a handoff (the receipt a test reads).
func handoff_note_count() -> int:
	return _handoff_notes

## The live session's whereabouts. The one caller is ZoneManager's player-zone
## announce, so a row's `zone` is the place the body really stands in.
func mark_presence(character_id: String, zone_id: String) -> void:
	if _current_session_token == "":
		return
	var key := _session_key_prefix + _current_session_token
	var row = _store().get_value(key)
	if not row is Dictionary:
		return
	if character_id != "":
		(row as Dictionary)["character"] = character_id
	if zone_id != "":
		(row as Dictionary)["zone"] = zone_id
	(row as Dictionary)["last_seen"] = _now()
	_store().set_value(key, row)


func _mint_session_row(account_id: String) -> void:
	var now := _now()
	var ar = _adapter_registry()
	var session_cache: CacheStore = ar.get_cache(_session_cache_name) if ar else null
	var epoch := _session_epoch(session_cache) if session_cache != null else 0
	var row := {
		"token": _current_session_token,
		"account": account_id,
		"character": "",
		"shard": _shard_id(),
		"zone": "",
		"minted_at": now,
		"last_seen": now,
		"epoch": epoch,
	}
	_store().set_value(_session_key_prefix + _current_session_token, row)
	sweep_expired(now)


## The shard this session lives on ("" when no shard service is up, e.g. an
## offline profile). Read, never guessed: ShardManager owns the name.
func _shard_id() -> String:
	var ml = Engine.get_main_loop()
	if not ml is SceneTree:
		return ""
	var shards = (ml as SceneTree).root.get_node_or_null("ShardManager")
	if shards != null and ("shard_id" in shards):
		return str(shards.shard_id)
	return ""


func _row_expired(row, now: int) -> bool:
	if not row is Dictionary:
		return true
	var seen := int((row as Dictionary).get("last_seen", 0))
	if seen <= 0:
		return true
	return now - seen > SESSION_TTL_SEC


func _now() -> int:
	return int(Time.get_unix_time_from_system())


## The cache's current session epoch (0 before the first invalidate-all).
func _session_epoch(session_cache: CacheStore) -> int:
	var row = session_cache.fetch(_session_epoch_key)
	return int(row) if row != null else 0


func get_current_session_token() -> String:
	return _current_session_token

## Guest play -- an ANONYMOUS NETWORK guest, entering a shared world with no
## local identity -- is retired: every such body would need an email-bound
## account to own its characters, and pretending otherwise is how a player ends
## up with a hero nobody can log back into. Kept as an honest refusal so a stale
## caller fails loudly, never silently.
func login_as_guest() -> bool:
	_fail("Guest play is retired - continue offline, or create an account with an email")
	return false

## AN OFFLINE PROFILE is the front door for someone with no account: a local
## profile on this machine, no email, no password, nothing sent anywhere. It is
## the deliberate successor to the retired guest door (round 19: a stranger
## opened the client and could not play without inventing an email).
##
## It is an AccountService record with an EMPTY email and an `offline` setting,
## so character ownership, save blobs and the lobby all work unchanged -- and it
## is NOT a LoginService account (no salt, no hash), so it can never be signed
## into by name and never appears in an account's sign-in list. A player who
## later creates a real account keeps the character: it lives in the same
## persistence store under this profile id.
func enter_offline_profile() -> bool:
	if _offline and _current_account_id == OFFLINE_PROFILE_ID:
		# Idempotent: a second press must not mint a second profile.
		login_succeeded.emit(OFFLINE_PROFILE_ID)
		return true
	if AccountService and AccountService.get_account(OFFLINE_PROFILE_ID).is_empty():
		AccountService.create_account(OFFLINE_PROFILE_ID, "")
		AccountService.set_account_setting(OFFLINE_PROFILE_ID, "offline", true)
	_current_account_id = OFFLINE_PROFILE_ID
	# No session token: a token exists to carry a session across a machine
	# boundary, and an offline profile never crosses one.
	_current_session_token = ""
	_offline = true
	GameLog.info("LoginService: offline profile opened (local, no account)")
	login_succeeded.emit(OFFLINE_PROFILE_ID)
	return true

func is_offline_profile() -> bool:
	return _offline

## A body not owned by an email account is a guest in the world's terms. The
## door that used to create one anonymously is retired; the offline profile is
## the honest way to be one.
func is_guest() -> bool:
	return _offline

## Minimal email shape check: one '@', a dot after it, no spaces.
## The real verification is the (future) hosted auth provider; this is
## the account-binding floor, not a deliverability proof.
func _valid_email(email: String) -> bool:
	var e: String = email.strip_edges()
	if e == "" or e.contains(" "):
		return false
	var at: int = e.find("@")
	if at <= 0 or at != e.rfind("@"):
		return false
	var domain: String = e.substr(at + 1)
	return domain.find(".") > 0 and not domain.ends_with(".")


func has_account(account_id: String) -> bool:
	return _accounts.has(_sanitize_id(account_id))

## Builds a SeedReceipt for the given character.
## Derives the 4 seeds (world, shard, instance, player) from the
## character's scope stack, computes the manifest hash, signs with
## the server key, and emits seed_receipt_ready.
## Returns the SeedReceipt resource, or null if character not found.
func build_seed_receipt(character_id: String) -> Resource:
	seed_receipt_refusal = ""
	# FAIL CLOSED, and first: with no signing key there is no receipt to
	# build, and every later step would be work done for a refusal.
	var server_key := _get_server_hmac_key()
	if server_key.is_empty():
		seed_receipt_refusal = "the server signing key is not configured"
		GameLog.warn("LoginService: no SeedReceipt signing key configured (set Security.SERVER_HMAC_KEY or SYN_SERVER_HMAC_KEY); refusing to build a receipt")
		return null

	if not AccountService:
		GameLog.warn("LoginService: AccountService not available")
		return null

	var character_data: Dictionary = AccountService.get_character(character_id)
	if character_data.is_empty():
		GameLog.warn("LoginService: Character %s not found" % character_id)
		return null

	var account_id: String = character_data.get("account_id", "")
	if account_id == "":
		GameLog.warn("LoginService: Character %s has no account" % character_id)
		return null

	# Edge Case B: Double-Join & Connection Hijacking
	# Check for existing active session for this character and kick it
	var nm = _network_manager()
	if nm and nm.is_server:
		nm.kick_player_by_character_id(character_id, "New login for character")

	# Build scope stack for this character: [player_seed, shard_seed, world_seed]
	# The seeds are derived from the character's persistent scope tree
	var scope_stack := _build_scope_stack(account_id, character_id)
	if scope_stack.size() < 3:
		GameLog.warn("LoginService: Incomplete scope stack for %s" % character_id)
		return null

	# Derive the 4 seeds using SeedChain
	var world_seed: PackedByteArray = SeedChainScript.derive_seed(scope_stack, "/world")
	var shard_seed: PackedByteArray = SeedChainScript.derive_seed(scope_stack, "/shard")
	var player_seed: PackedByteArray = SeedChainScript.derive_seed(scope_stack, "/player/%s" % character_id)

	# Check OpenSeedRegistry for active instance seed within TTL (D032 reconnect window)
	var instance_seed: PackedByteArray
	if OpenSeedRegistry:
		instance_seed = OpenSeedRegistry.lookup(character_id)
	if instance_seed.is_empty():
		instance_seed = SeedChainScript.derive_seed(scope_stack, "/instance")
		if OpenSeedRegistry:
			OpenSeedRegistry.register(character_id, instance_seed)

	# Compute manifest hash from world state
	var manifest_hash := _compute_manifest_hash()

	# Create and sign receipt
	var receipt = SeedReceiptScript.new()
	receipt.world_seed = world_seed
	receipt.shard_seed = shard_seed
	receipt.instance_seed = instance_seed
	receipt.player_seed = player_seed
	receipt.manifest_hash = manifest_hash
	receipt.issued_at = Time.get_unix_time_from_system() * 1000
	receipt.sign(server_key)

	GameLog.info("LoginService: Built seed receipt for %s" % character_id)
	seed_receipt_ready.emit(character_id, receipt)
	return receipt

## Server-side handler for character selection.
## Associates the peer with the character, kicks any existing session
## for the same character (Edge Case B), builds and sends SeedReceipt.
## Returns the SeedReceipt resource, or null if character not found.
func on_character_selected(character_id: String, peer_id: int) -> Resource:
	var nm = _network_manager()
	if not nm or not nm.is_server:
		GameLog.warn("LoginService.on_character_selected: Not running as server")
		return null

	# The ban door, again and on purpose: THIS is the identity door that
	# admits a character, so a caller that reaches it directly cannot skip the
	# ledger by not going through NetworkManager._handle_character_select.
	if nm.has_method("ban_refusal_for"):
		var ban_why := str(nm.call("ban_refusal_for", character_id))
		if ban_why != "":
			seed_receipt_refusal = "banned: " + ban_why
			GameLog.warn("LoginService.on_character_selected: refusing banned character %s (%s)" % [character_id, ban_why])
			return null

	# Associate peer with character (so _find_peer_for_character works)
	nm.associate_peer_with_character(peer_id, character_id)

	# Build seed receipt (includes kick check for Edge Case B)
	return build_seed_receipt(character_id)

## The receipt signing key, or EMPTY when none is configured. There is
## deliberately NO derived fallback: the old one hashed a public constant
## ("synmergia_dev_hmac_key") that also shipped in the client, so anyone
## could forge a receipt the client half would happily verify. Two doors,
## both operator-owned: the authored `Security.SERVER_HMAC_KEY`, then the
## `SYN_SERVER_HMAC_KEY` env secret (hex) -- the same env idiom
## PAYMENT_WEBHOOK_SECRET uses. A malformed value is EMPTY, never a
## half-decoded key.
func _get_server_hmac_key() -> PackedByteArray:
	var key_str := ""
	if GameConfig and GameConfig.has_method("get_server_hmac_key"):
		key_str = str(GameConfig.get_server_hmac_key())
	if key_str == "":
		key_str = OS.get_environment("SYN_SERVER_HMAC_KEY")
	return _decode_hex_key(key_str)


## Hex text -> key bytes, or EMPTY for anything that is not clean hex.
func _decode_hex_key(text: String) -> PackedByteArray:
	var key_str := text.strip_edges()
	if key_str == "" or key_str.length() % 2 != 0 or not key_str.is_valid_hex_number():
		return PackedByteArray()
	return key_str.hex_decode()

func _build_scope_stack(account_id: String, character_id: String) -> Array[PackedByteArray]:
	# Stack order: [player_seed, shard_seed, world_seed] (top to bottom)
	# Bottom-up derivation: world folds first, then shard, then player
	var stack: Array[PackedByteArray] = []

	# Try to get seeds from character's persistent state
	if AccountService and AccountService.has_method("get_character_scope_seeds"):
		var seeds: Dictionary = AccountService.get_character_scope_seeds(character_id)
		if not seeds.is_empty():
			var player_seed := (seeds.get("player_seed", "") as String).hex_decode()
			var shard_seed := (seeds.get("shard_seed", "") as String).hex_decode()
			var world_seed := (seeds.get("world_seed", "") as String).hex_decode()
			if player_seed.size() == 32:
				stack.append(player_seed)
			if shard_seed.size() == 32:
				stack.append(shard_seed)
			if world_seed.size() == 32:
				stack.append(world_seed)

	# If missing, generate deterministic seeds from character_id + account_id
	if stack.size() < 3:
		var base := (account_id + ":" + character_id).to_utf8_buffer()
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(base)
		ctx.update("world".to_utf8_buffer())
		var ws := ctx.finish()

		ctx = HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(base)
		ctx.update("shard".to_utf8_buffer())
		var ss := ctx.finish()

		ctx = HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(base)
		ctx.update("player".to_utf8_buffer())
		var ps := ctx.finish()

		stack = [ps, ss, ws]

	return stack

func _compute_manifest_hash() -> PackedByteArray:
	# Hash of the current world manifest (zones, gateways, static data)
	var parts: Array[PackedByteArray] = []

	if WorldService:
		var ws = WorldService
		if ws.has_method("get_world_seed"):
			var seed_val: int = ws.get_world_seed()
			var b := PackedByteArray()
			b.resize(8)
			for i in range(8):
				b[i] = (seed_val >> (i * 8)) & 0xFF
			parts.append(b)

	# Add zone data hashes. The old read was ZoneManager.get_loaded_zones(),
	# which never existed: the guard kept it from raising, and the hash folded
	# NOTHING about the zone set -- two worlds with different zones signed the
	# same manifest_hash. get_zone_ids() is sorted, so the order the zones were
	# registered in cannot change the hash either.
	if ZoneManager:
		for zone_id in ZoneManager.get_zone_ids():
			parts.append(zone_id.to_utf8_buffer())

	# Combine all parts
	var combined := PackedByteArray()
	for p in parts:
		combined.append_array(p)

	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if not combined.is_empty():
		ctx.update(combined)
	return ctx.finish()


# == Internals ==========================================================

func _sanitize_id(raw: String) -> String:
	return raw.strip_edges().to_lower()

## Is this id a managed subaccount (no login door)? Read through
## AccountService when it is mounted; the suffix marker is the fallback so
## the refusal holds even before AccountService loads.
func _is_managed(account_id: String) -> bool:
	if AccountService and AccountService.has_method("is_subaccount"):
		if AccountService.is_subaccount(account_id):
			return true
	return account_id.ends_with("~agent")

func _check_rate_limit(account_id: String) -> bool:
	if not QoSService:
		return true
	var now := Time.get_ticks_msec()
	var window_ms := int(LOGIN_COOLDOWN_SEC * 1000.0)
	if not _failed_attempts.has(account_id):
		return true
	var recent: Array = _failed_attempts[account_id].filter(func(t): return now - t < window_ms)
	_failed_attempts[account_id] = recent
	return recent.size() < MAX_LOGIN_ATTEMPTS

func _record_failed_attempt(account_id: String) -> void:
	if not _failed_attempts.has(account_id):
		_failed_attempts[account_id] = []
	var arr: Array = _failed_attempts[account_id]
	arr.append(Time.get_ticks_msec())
	_failed_attempts[account_id] = arr

func _verify_password(account_id: String, password: String) -> bool:
	var entry: Dictionary = _accounts.get(account_id, {})
	if entry.is_empty():
		return false
	var salt := (entry.get("salt", "") as String).hex_decode()
	var expected := (entry.get("hash", "") as String).hex_decode()
	var actual := _derive_hash(password, salt)
	if actual.size() != expected.size():
		_record_failed_attempt(account_id)
		return false
	var mismatch: int = 0
	for i in range(actual.size()):
		mismatch |= actual[i] ^ expected[i]
	if mismatch != 0:
		_record_failed_attempt(account_id)
		return false
	return true

func _derive_hash(password: String, salt: PackedByteArray) -> PackedByteArray:
	# PBKDF2-style iterated SHA-256: H( H( ... H(salt || password) ... ))
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return PackedByteArray()
	ctx.update(salt)
	ctx.update(password.to_utf8_buffer())
	var h := ctx.finish()
	for i in range(PBKDF2_ITERATIONS - 1):
		var c2 := HashingContext.new()
		c2.start(HashingContext.HASH_SHA256)
		c2.update(h)
		h = c2.finish()
	return h

func _random_bytes(n: int) -> PackedByteArray:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(n)

func _mint_session_token() -> String:
	return _random_bytes(SESSION_TOKEN_BYTES).hex_encode()

func _fail(reason: String) -> void:
	GameLog.warn("LoginService: %s" % reason)
	login_failed.emit(reason)

func _load_accounts() -> void:
	var ar = _adapter_registry()
	var store: PersistenceStore = ar.get_persistence("accounts") if ar else null
	if not store:
		_accounts = {}
		return
	if not store.has_key(_kv_prefix + "_init"):
		_accounts = {}
		return
	var keys: Array = store.all_keys()
	var account_keys: Array = []
	for key in keys:
		if key.begins_with(_kv_prefix) and key != _kv_prefix + "_init":
			account_keys.append(key)
	if account_keys.is_empty():
		return
	var results: Dictionary = store.get_many(account_keys)
	for key in account_keys:
		var account_id = key.substr(_kv_prefix.length())
		var entry: Dictionary = results.get(key, {})
		if not entry.is_empty():
			_accounts[account_id] = entry

func _persist_account(account_id: String) -> void:
	var ar = _adapter_registry()
	var store: PersistenceStore = ar.get_persistence("accounts") if ar else null
	if not store:
		return
	var entry: Dictionary = _accounts.get(account_id, {})
	if entry.is_empty():
		store.erase(_kv_prefix + account_id)
	else:
		store.set_kv(_kv_prefix + account_id, entry)
	if not store.has_key(_kv_prefix + "_init"):
		store.set_kv(_kv_prefix + "_init", {"ts": Time.get_unix_time_from_system()})
