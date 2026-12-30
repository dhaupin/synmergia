extends SceneTree

## The receipt-signing KEY law. A SeedReceipt is the server's signed statement
## of a character's four seeds; its whole value is that a client can tell a
## real receipt from a forged one. That only holds if the key is a secret.
##
## The retired fallback broke it: with no key configured, both halves derived a
## key by hashing the PUBLIC constant "synmergia_dev_hmac_key", which shipped
## in the client. So any client could mint a receipt for any seeds and the
## client half would verify it. The fallback is gone; this suite pins every
## half of what replaced it:
##   1. NO KEY -> the server key is EMPTY (the old fallback answered 32 bytes).
##   2. NO KEY -> build_seed_receipt refuses BY NAME, and refuses BEFORE it
##      looks anything up (a refusal, not a crash and not a wrong reason).
##   3. NO KEY -> the client key is EMPTY too, so the client cannot invent one.
##   4. A CONFIGURED KEY -> both halves read the same bytes from the env secret,
##      a receipt signed with it verifies, and one signed with the retired dev
##      key does NOT.
##   5. MALFORMED hex is EMPTY (fail closed), never a half-decoded key.
## Run:
##   godot --headless --path . --script res://tests/test_seed_receipt_key.gd

const SeedReceiptScript = preload("res://core/schemas/seed_receipt.gd")

const ENV_KEY := "SYN_SERVER_HMAC_KEY"
const CONFIGURED_HEX := "9f2c4a1d8b3e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8"

var _login = null
var _net = null

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

func _run() -> void:
	_login = root.get_node_or_null("LoginService")
	_net = root.get_node_or_null("NetworkManager")
	if _login == null or _net == null:
		_fail("LoginService / NetworkManager are not reachable")
		return
	if GameConfig.Security.SERVER_HMAC_KEY != "":
		_fail("this host has an authored SERVER_HMAC_KEY; the no-key legs cannot be proven")
		return

	# 1. NO KEY -> empty on the server.
	OS.set_environment(ENV_KEY, "")
	var cold: PackedByteArray = _login._get_server_hmac_key()
	if not cold.is_empty():
		_fail("the server invented a signing key with none configured (%d bytes)" % cold.size())
		return
	_ok("with no key configured the server key is EMPTY (no derived fallback)")

	# 2. NO KEY -> a named refusal, first.
	var receipt: Resource = _login.build_seed_receipt("character_that_does_not_exist")
	if receipt != null:
		_fail("build_seed_receipt built a receipt with no signing key")
		return
	if not str(_login.seed_receipt_refusal).contains("signing key"):
		_fail("the refusal did not name the missing signing key: '%s'" % str(_login.seed_receipt_refusal))
		return
	_ok("with no key configured build_seed_receipt refuses by name, before any lookup")

	# 3. NO KEY -> the client does not invent one either.
	var client_cold: PackedByteArray = _net._get_client_server_key()
	if not client_cold.is_empty():
		_fail("the client invented a verification key with none configured (%d bytes)" % client_cold.size())
		return
	_ok("with no key configured the client key is EMPTY")

	# 4. A CONFIGURED KEY -> both halves agree, and the retired dev key is dead.
	OS.set_environment(ENV_KEY, CONFIGURED_HEX)
	var server_key: PackedByteArray = _login._get_server_hmac_key()
	var client_key: PackedByteArray = _net._get_client_server_key()
	if server_key != CONFIGURED_HEX.hex_decode():
		_fail("the server did not read the configured env key")
		return
	if client_key != server_key:
		_fail("the two halves read different keys from the same configuration")
		return
	var live = SeedReceiptScript.new()
	live.issued_at = int(Time.get_unix_time_from_system() * 1000)
	live.sign(server_key)
	if not live.verify(client_key):
		_fail("a receipt signed with the configured key does not verify on the client")
		return
	var forged = SeedReceiptScript.new()
	forged.issued_at = int(Time.get_unix_time_from_system() * 1000)
	forged.sign(_retired_dev_key())
	if forged.verify(client_key):
		_fail("a receipt signed with the RETIRED public dev key still verifies")
		return
	_ok("a configured key signs and verifies on both halves; the retired dev key no longer does")

	# 5. MALFORMED hex is empty, never a half-decoded key.
	for bad in ["zzzz", "abc", "   ", "9f2c 4a1d"]:
		var decoded: PackedByteArray = _login._decode_hex_key(bad)
		if not decoded.is_empty():
			_fail("a malformed key '%s' decoded to %d bytes" % [bad, decoded.size()])
			return
	_ok("a malformed key is EMPTY (fail closed)")

	OS.set_environment(ENV_KEY, "")
	print("SEED-RECEIPT-KEY-ALL-OK")
	quit(0)

## The exact bytes the retired fallback derived. Kept here as the negative
## control: the point of this suite is that these bytes authenticate nothing.
func _retired_dev_key() -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update("synmergia_dev_hmac_key".to_utf8_buffer())
	return ctx.finish()
