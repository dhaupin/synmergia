## test_net_lobby.gd - the session door gets a front door.
##
## NetSession was a transport with no surface: a player could not host, could
## not join, and could not see who was in the session without writing code.
## This gate pins the LOBBY panel:
##   1 THE DOOR. `open_session` resolves through KeybindLaw to the `session`
##     panel (F4), its key clashes with nothing, and MenuManager opens it.
##   2 OFFLINE IS NAMED. A panel nobody has pressed reads "offline", holds no
##     seats, and says so in words.
##   3 A BAD PORT IS REFUSED BY NAME. Not a silent no-op: a non-number and an
##     out-of-range port each leave the session offline and say why.
##   4 HOSTING. Host binds the authored port, the panel reports hosting, and
##     the seat list is the SESSION's roster (empty until somebody joins).
##   5 ALREADY LIVE. Join while hosting answers the session's own refusal.
##   6 A SEAT APPEARS. A second session that joins the loopback port shows up
##     in the seat list from the panel's own polling -- the test never polls
##     the session for it.
##   7 LEAVING. Leave closes the session, empties the roster and names why.
##   8 KEY AND BACK. F4 toggles the panel and the back stack (ESC/Android
##     back/web back) closes it.
##
## What this does NOT hold: combat or loot authority, prediction, two
## machines, or a lobby that survives its host.
##
## Run:
##   godot --headless --path game --script res://tests/test_net_lobby.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1.
extends SceneTree

const PORT: int = 18114
const MENU_MANAGER := "res://ui/components/menu_manager.gd"
const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const KeybindLaw = preload("res://core/input/keybind_law.gd")

var _pass: int = 0
var _fail: int = 0
var _guest: NetSession = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _run() -> void:
	await process_frame

	# --- 1. the door ------------------------------------------------------
	_check(KeybindLaw.panel_for("open_session") == "session",
		"the keybind law routes 'open_session' to the 'session' panel",
		"panel=%s" % KeybindLaw.panel_for("open_session"))
	_check(KeybindLaw.other_key("open_session") == KEY_F4,
		"and F4 is its key",
		"key=%d" % KeybindLaw.other_key("open_session"))
	_check(KeybindLaw.other_action_for_key(KEY_F4) == "open_session",
		"F4 resolves back to the same action",
		KeybindLaw.other_action_for_key(KEY_F4))
	_check(KeybindLaw.duplicate_keys().is_empty(),
		"no two bindings claim F4",
		str(KeybindLaw.duplicate_keys()))

	var packed: PackedScene = load(HUD_SCENE)
	var hud = packed.instantiate() if packed != null else null
	if hud != null:
		root.add_child(hud)
	await process_frame
	await process_frame
	var MenuManagerScript = load(MENU_MANAGER)
	var mm: Node = MenuManagerScript.instance if "instance" in MenuManagerScript else null
	_check(mm != null, "the HUD mounted a MenuManager", "node=%s" % str(mm))
	if mm == null:
		_finish()
		return

	MenuManagerScript.open_menu("session")
	await process_frame
	var panel = MenuManagerScript.get_panel_node("session")
	_check(panel != null and panel.visible,
		"the lobby opens through the MenuManager door", "panel=%s" % str(panel))
	if panel == null or not panel.has_method("seat_rows"):
		_finish()
		return
	_check(str(panel.name) == "NetLobbyUI", "the panel is the lobby", str(panel.name))

	# --- 2. offline is named ---------------------------------------------
	_check(str(panel.state_word()) == "offline",
		"a lobby nobody pressed reads offline", str(panel.state_word()))
	_check(panel.seat_rows().is_empty(),
		"and holds no seats", str(panel.seat_rows()))
	_check(str(panel.status_line()).to_lower().find("offline") >= 0,
		"the status line says so in words", str(panel.status_line()))
	var seat_empty := panel.find_child("SeatEmpty", true, false) as CenterContainer
	var seat_scroll := panel.find_child("SeatScroll", true, false) as ScrollContainer
	var empty_title := panel.find_child("SeatEmptyTitle", true, false) as Label
	var empty_hint := panel.find_child("SeatEmptyHint", true, false) as Label
	_check(seat_empty != null and seat_empty.visible
			and seat_scroll != null and not seat_scroll.visible,
		"an empty lobby shows the centred seat card and hides the blank scroll box")
	_check(empty_title != null and empty_title.text == "No one has joined yet"
			and String(empty_title.theme_type_variation) == "TitleLabel"
			and empty_hint != null and empty_hint.text == "Seats show up here as players join."
			and String(empty_hint.theme_type_variation) == "CaptionLabel",
		"the seat card names the empty state in the gold title variation with one caption hint",
		empty_title.text if empty_title != null else "<none>")
	var state_rows: Array = panel.find_children("StateRow", "Label", true, false)
	_check(state_rows.is_empty(), "the lobby shows one status line, not a second Session: offline row")

	# --- 3. a bad port is refused by name --------------------------------
	panel.set_port_text("abc")
	panel.press_host()
	await process_frame
	_check(str(panel.state_word()) == "offline",
		"a non-number port leaves the session offline", str(panel.state_word()))
	_check(str(panel.status_line()).begins_with(NetSession.REFUSAL_PREFIX),
		"and is a named refusal", str(panel.status_line()))
	_check(str(panel.status_line()).contains("port"),
		"the refusal mentions the port", str(panel.status_line()))
	panel.set_port_text("70000")
	panel.press_host()
	await process_frame
	_check(str(panel.state_word()) == "offline" and str(panel.status_line()).contains("65535"),
		"an out-of-range port is refused with the range it broke",
		str(panel.status_line()))

	# --- 4. hosting -------------------------------------------------------
	panel.set_port_text(str(PORT))
	panel.press_host()
	await process_frame
	_check(str(panel.state_word()) == "hosting",
		"Host binds and the lobby reads hosting", str(panel.status_line()))
	_check(str(panel.status_line()).contains(str(PORT)),
		"the status line names the port", str(panel.status_line()))
	_check(panel.seat_rows().size() == 1 and str(panel.seat_rows()[0]).contains("(host)"),
		"nobody has joined, so the only seat is the host's own", str(panel.seat_rows()))
	_check(seat_scroll != null and seat_scroll.visible
			and seat_empty != null and not seat_empty.visible,
		"a live seat brings the seat list back and hides the empty card")
	var session: NetSession = panel.session()
	_check(session != null and session.is_live(),
		"the panel owns a live session", str(session))
	if session == null:
		_finish()
		return

	# --- 5. already live --------------------------------------------------
	panel.press_join()
	await process_frame
	_check(str(panel.status_line()) == "net refused: this session is already live",
		"Join while hosting answers the session's own refusal",
		str(panel.status_line()))
	_check(str(panel.state_word()) == "hosting",
		"and the host keeps hosting", str(panel.state_word()))

	# --- 6. a seat appears from the panel's own polling ------------------
	_guest = NetSession.new()
	var g: Dictionary = _guest.join("127.0.0.1", PORT, "")
	_check(bool(g.get("ok", false)), "a guest reaches the lobby (%s)" % str(g.get("reason", "")))
	var seen: bool = await _await_seats(panel, 2, 4000)
	_check(seen, "the guest appears in the seat list beside the host", str(panel.seat_rows()))
	_check(session.peer_ids().size() == 1,
		"the roster is the session's own (%d)" % session.peer_ids().size())
	if not panel.seat_rows().is_empty() and session.peer_ids().size() == 1:
		_check(str(panel.seat_rows()).contains(str(session.peer_ids()[0])),
			"and a row names the peer id the session reports",
			"%s / %s" % [str(panel.seat_rows()), str(session.peer_ids()[0])])
	_check(str(panel.status_line()).contains("2"),
		"the status line counts both seats", str(panel.status_line()))
	_guest.close("test done")
	var emptied: bool = await _await_seats(panel, 1, 4000)
	_check(emptied and str(panel.seat_rows()[0]).contains("(host)"),
		"when the guest leaves the seat goes and the host's stays", str(panel.seat_rows()))

	# --- 7. leaving -------------------------------------------------------
	panel.press_leave()
	await process_frame
	_check(str(panel.state_word()) == "offline",
		"Leave takes the lobby offline", str(panel.state_word()))
	_check(not session.is_live(), "and the session is closed")
	_check(str(session.close_reason).find("lobby") >= 0,
		"the close carries its reason", str(session.close_reason))
	_check(panel.seat_rows().is_empty(), "the roster is empty", str(panel.seat_rows()))
	_check(seat_empty != null and seat_empty.visible
			and seat_scroll != null and not seat_scroll.visible,
		"leaving the session brings the empty seat card back")

	# --- 8. key and back --------------------------------------------------
	_check(str(panel.state_word()) == "offline" and panel.is_open(),
		"the panel stays open after leaving the session")
	MenuManagerScript.toggle_menu("session")
	await process_frame
	_check(not panel.visible and not panel.is_open(),
		"F4's toggle closes the panel (visible=%s)" % str(panel.visible))
	MenuManagerScript.toggle_menu("session")
	await process_frame
	_check(panel.visible and panel.is_open(), "and opens it again")
	MenuManagerScript.request_back()
	await process_frame
	_check(not panel.visible and not panel.is_open(),
		"the back stack closes it (visible=%s)" % str(panel.visible))

	_finish()


## Wait for the panel's own polling to show `count` seats. The test never
## polls the PANEL's session -- a seat that needs the test to service the
## host side is a lobby that does not host. The GUEST is polled here because
## its own side of the wire has no frame loop of its own (a real client
## build's session is serviced by that build).
func _await_seats(panel, count: int, ms: int) -> bool:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame
		if _guest != null:
			_guest.poll(0.02)
		if panel.seat_rows().size() == count:
			return true
	return panel.seat_rows().size() == count


func _finish() -> void:
	if _guest != null:
		_guest.close("test done")
	print("")
	if _fail == 0:
		print("=== NET LOBBY: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== NET LOBBY: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
