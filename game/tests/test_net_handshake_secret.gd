extends SceneTree

## The session handshake's SECRET LAW: the shared secret never travels.
##
## Before this law the guest put the secret itself in its hello, so anyone who
## could see one handshake (ENet is plain UDP) held the key and could join, or
## replay the hello, forever. The handshake is now a challenge-response:
##   host -> guest   challenge {nonce}      (fresh per peer, single-use)
##   guest -> host   hello {response}       HMAC(secret, nonce)
##   host            verifies, consumes the nonce, then welcomes or refuses.
## This suite pins every half:
##   1. THE OLD FORM IS DEAD: a hello carrying the plaintext secret (the old
##      protocol, correct secret and all) is REFUSED -- it proves nothing.
##   2. THE ANSWER IS ACCEPTED: a hello answering the host's own nonce joins.
##   3. A WRONG ANSWER is refused by the same name the tests have always read.
##   4. THE NONCE IS SINGLE-USE: replaying the identical hello is refused,
##      because the nonce it answered was consumed.
##   5. THE BUILDER CARRIES NO SECRET: the guest's own hello message contains
##      the digest and never the secret, in the dictionary or in its bytes.
## Run:
##   godot --headless --path . --script res://tests/test_net_handshake_secret.gd

const NetSessionScript = preload("res://core/net/net_session.gd")

const SESSION_SECRET := "session-secret-fixture-do-not-reuse"

var _host = null

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

func _run() -> void:
	_host = NetSessionScript.new()
	var started: Dictionary = _host.host(0, SESSION_SECRET)
	if not bool(started.get("ok", false)):
		_fail("the probe host did not start: " + str(started.get("reason")))
		return

	# 1a. THE OLD FORM IS DEAD, unchallenged. A guest that skips the
	# challenge (the retired protocol sent hello straight off CONNECTED)
	# proves nothing and is refused by name.
	_host._handle_host_message(41, "hello", {
		"version": _host.protocol_version,
		"secret": SESSION_SECRET,
		"agent": "",
	})
	if not str(_host.last_error).contains("expected a challenge"):
		_fail("an unchallenged hello was not refused: " + str(_host.last_error))
		return
	if _host._peers.has(41):
		_fail("an unchallenged hello took a seat")
		return
	# 1b. THE OLD FORM IS DEAD, challenged. Even greeted with a nonce, a
	# hello that presents the correct plaintext secret (and no answer)
	# is refused: the secret is never what the host checks.
	_host._on_enet_peer_connected(40)
	_host._handle_host_message(40, "hello", {
		"version": _host.protocol_version,
		"secret": SESSION_SECRET,
		"agent": "",
	})
	if str(_host.last_error) != "net refused: wrong secret":
		_fail("a challenged hello carrying the plaintext secret was not refused as a wrong answer: " + str(_host.last_error))
		return
	if _host._peers.has(40):
		_fail("a plaintext-secret hello took a seat")
		return
	_ok("the old hello form (plaintext secret) is refused, challenged or not, and takes no seat")

	# 2. THE ANSWER IS ACCEPTED. The host greets the peer, and the guest
	# answers the host's OWN nonce.
	_host._on_enet_peer_connected(42)
	var nonce := str(_host._challenges.get(42, ""))
	if nonce.is_empty():
		_fail("the host did not challenge a connecting peer")
		return
	var guest = NetSessionScript.new()
	guest._secret = SESSION_SECRET
	guest.agent_id = ""
	var hello: Dictionary = guest._hello_message(nonce)
	_host._handle_host_message(42, "hello", hello)
	if not _host._peers.has(42):
		_fail("a correct challenge answer was not welcomed: " + str(_host.last_error))
		return
	_ok("a hello answering the host's nonce joins the session")

	# 3. A WRONG ANSWER keeps the refusal name the peer tests read.
	_host._on_enet_peer_connected(43)
	var nonce43 := str(_host._challenges.get(43, ""))
	var liar = NetSessionScript.new()
	liar._secret = "not-the-secret"
	liar.agent_id = ""
	_host._handle_host_message(43, "hello", liar._hello_message(nonce43))
	if str(_host.last_error) != "net refused: wrong secret":
		_fail("a wrong answer was not refused as 'wrong secret': " + str(_host.last_error))
		return
	if _host._peers.has(43):
		_fail("a wrong answer took a seat")
		return
	_ok("a wrong answer is refused by name ('wrong secret') and takes no seat")

	# 4. THE NONCE IS SINGLE-USE. Replaying the identical hello -- the
	# capture-and-replay attack -- finds its nonce already consumed.
	_host._handle_host_message(42, "hello", hello)
	if str(_host.last_error).contains("wrong secret") or not str(_host.last_error).contains("expected a challenge"):
		_fail("a replayed hello was not refused as a consumed challenge: " + str(_host.last_error))
		return
	_ok("a replayed hello finds its nonce consumed and is refused")

	# 5. THE BUILDER CARRIES NO SECRET, in the dictionary or the bytes.
	var fresh_nonce := "0123456789abcdef0123456789abcdef"
	var built: Dictionary = guest._hello_message(fresh_nonce)
	if built.has("secret"):
		_fail("the guest hello still carries a 'secret' key")
		return
	var wire := var_to_bytes(built).get_string_from_utf8()
	if wire.contains(SESSION_SECRET):
		_fail("the guest hello's BYTES still carry the session secret")
		return
	var expected := _hmac_hex(SESSION_SECRET, fresh_nonce)
	if str(built.get("response", "")) != expected:
		_fail("the guest hello did not answer with HMAC(secret, nonce)")
		return
	_ok("the hello builder carries the digest, never the secret (dictionary and bytes)")

	# 6. AN OPEN SESSION STILL ADMITS ITS GUEST. A lobby with no password is a
	# LAN session: there is no secret to prove, and HMAC under an empty key is
	# an engine error rather than an answer. The challenge still costs the
	# round trip and the nonce is still consumed, but a secret-less host that
	# DEMANDED an answer refused every guest (test_net_lobby's seat leg found
	# it). The same empty answer is still refused by a session WITH a secret,
	# which is the negative control below.
	var open_host = NetSessionScript.new()
	var open_started: Dictionary = open_host.host(0, "")
	if not bool(open_started.get("ok", false)):
		_fail("the open probe host did not start: " + str(open_started.get("reason")))
		return
	open_host._on_enet_peer_connected(51)
	var open_nonce := str(open_host._challenges.get(51, ""))
	if open_nonce.is_empty():
		_fail("the open host did not greet its peer with a nonce")
		return
	open_host._handle_host_message(51, "hello", {
		"version": open_host.protocol_version,
		"response": "",
		"agent": "",
	})
	if not open_host._peers.has(51):
		_fail("an OPEN session refused its guest: " + str(open_host.last_error))
		return
	_ok("an open session (no secret) admits a guest after the challenge")
	# 6b. The negative control: the same empty answer against a session that
	# DOES carry a secret is still refused.
	_host._on_enet_peer_connected(52)
	_host._handle_host_message(52, "hello", {
		"version": _host.protocol_version,
		"response": "",
		"agent": "",
	})
	if _host._peers.has(52) or str(_host.last_error) != "net refused: wrong secret":
		_fail("an empty answer was accepted by a session with a secret: " + str(_host.last_error))
		return
	_ok("the same empty answer is refused 'wrong secret' when a secret IS set")
	open_host.close("probe done")

	_host.close("probe done")
	print("NET-HANDSHAKE-SECRET-ALL-OK")
	quit(0)

func _hmac_hex(secret: String, text: String) -> String:
	var hmac := HMACContext.new()
	hmac.start(HashingContext.HASH_SHA256, secret.to_utf8_buffer())
	hmac.update(text.to_utf8_buffer())
	return hmac.finish().hex_encode()
