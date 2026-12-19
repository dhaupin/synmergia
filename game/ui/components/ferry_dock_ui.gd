## FerryDockUI - the dock front-end (S16.10, prd-ocean-depths sec 9).
##
## Mirrors MountUI's island shape (extends UIPanel; content built into
## the panel's Main in the _setup_content override). The dock invents
## nothing: the schedule chart is FerryService.route_status (the same
## primitive the almanac's sailing page reads -- chart and dock cannot
## disagree), the boards/sailings wake the ride book, and every press
## rides the SAME gate chain the headless probe already rode
## (board_ferry within the window, charter_skiff with the ticket law).
##
## Opening context:
##   open_for_player(pid)  -- Brack's fence at the moor pin.
##
## WAKE LAW surfaced honestly: a player with no recorded ride sees the
## skiff row refused IN the panel (the sea makes you row it once),
## not a hidden failure.
extends "res://ui/components/ui_panel.gd"

class_name FerryDockUI

## The dock's authored width. A wrapped Label needs an authored minimum width
## too: measured at width 0, a wrapping sentence reports a one-pixel-column
## height (~3131 px here), and the PanelContainer grows to fit it. That is
## the same trap HousingUI's `_wrapped` documents.
const PANEL_W: float = 440.0
## The smallest height a dock button is allowed to draw (the tap law's 44 px
## floor); the live glass can ask for more, never less.
const TAP_FLOOR_MIN: float = 44.0

## Runtime autoload lookups (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _ferry_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FerryService")) if tree and tree.root else null

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

## A PORT'S HUMAN NAME for the route line and the wake warp. The gateway
## record owns the name ("Village Center Waypoint"); the trailing "Waypoint"
## is dropped because the dock already says where the player stands. With no
## record the id is read the way the almanac's sailing page reads it
## ("waypoint_village_center" -> "Village Center"), so a route never prints a
## raw data id.
func _port_name(gateway_id: String) -> String:
	var raw: String = gateway_id.strip_edges()
	if raw.is_empty():
		return "?"
	var ds = _data_svc()
	if ds != null and ds.has_method("get_gateway"):
		var g = ds.get_gateway(raw)
		if g != null:
			var named: String = str(g.display_name).strip_edges()
			if named.to_lower().ends_with(" waypoint"):
				named = named.substr(0, named.length() - 9).strip_edges()
			if not named.is_empty():
				return named
	return raw.trim_prefix("waypoint_").replace("_", " ").capitalize()

func _local_player_id() -> String:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var pm = (ml as SceneTree).root.get_node_or_null("PlayerManager")
		if pm != null and pm.has_method("get_local_player_id"):
			return str(pm.get_local_player_id())
	return ""

var _status_label: Label
var _board_heading: Label
var _route_row: Label
var _clock_row: Label
var _wake_row: Label
var _board_btn: Button
var _skiff_btn: Button
var _cycle_btn: Button
var _warp_btn: Button
## The vessel THIS dock calls at (set by the caller; empty = the first
## scheduled ferry or, with a pin set, the pin's first caller). A
## dock is tied to a shoreline, so the moor-side dock names the
## barque -- not "whatever dict order says".
var vehicle_id: String = ""
## THE PIN LAW (the callers-at-this-harbor law): the gateway pin the
## dock was opened for. A harbor pin can front MANY lines (the
## capitol pier carries the Haven Ferry AND the Pans Runner) -- the
## callers resolve from the VEHICLES' own route data (no pin table
## to drift), and the current/p:set cycle button fronts each in turn.
var pin_gateway_id: String = ""
var _picked_caller: int = 0
var _pin_last: String = ""

var _ferry_service = null
## Every dock action button, so the live tap floor can be re-read on resize.
var _floor_buttons: Array = []

## The live button floor: never under TAP_FLOOR_MIN.
func _floor_h() -> float:
	return maxf(TAP_FLOOR_MIN, UIStyles.tap_floor())

func _ready() -> void:
	# Resolve BEFORE super._ready(): the base chain calls _setup_content().
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		_ferry_service = (ml as SceneTree).root.get_node_or_null("FerryService")
	super._ready()
	set_title("Ferry Dock")
	# The board hugs its content: the old 330 left ~90 px of blank plate under
	# the last button when no other line calls here. A state with more buttons
	# (boarding, a second caller, a known wake) grows the seat through the
	# panel's own `_reseat_to_content`, capped at 92% of the viewport.
	set_panel_size(Vector2(PANEL_W, 250))
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor_sizes):
		vp.size_changed.connect(_refresh_floor_sizes)
	_refresh_floor_sizes()

## Re-read the live tap floor on the four dock buttons. Built once at boot,
## they kept the boot glass's floor: a small portrait window left 113 px
## buttons on a 1280x720 canvas (the same stale-floor defect the combat HUD
## and Journal closed).
func _refresh_floor_sizes() -> void:
	var h: float = _floor_h()
	for btn in _floor_buttons:
		if btn is Button and is_instance_valid(btn):
			btn.custom_minimum_size.y = h

func open_for_player(player_id: String) -> void:
	_refresh_floor_sizes()
	if not _is_open:
		open(player_id)
	else:
		_player_id = player_id
		refresh()

## THE OPEN REFRESH: the opener path must re-read the rows too --
## rows built at _ready predate the caller's pin/vehicle assignment
## (the probe caught a stale wake-warp row on the fresh-open path).
func _on_open() -> void:
	_show_status("", true)
	refresh()


## The harbor's callers: every scheduled ferry whose ROUTE names this
## dock's pin (the vehicles' own data truth; an unpinned dock keeps
## the empty list).
func _pin_callers() -> Array:
	if _ferry_service == null or pin_gateway_id.is_empty() \
			or _ferry_service._ferries.is_empty():
		return []
	if _pin_last != pin_gateway_id:
		_pin_last = pin_gateway_id
		_picked_caller = 0
	var out: Array = []
	var ferries: Dictionary = _ferry_service._ferries
	for vid in ferries.keys():
		var v = ferries[vid]
		if v != null and v.route_gateways != null \
				and pin_gateway_id in v.route_gateways:
			out.append(str(vid))
	return out


## The vessel the dock fronts right now: an explicit vehicle_id wins
## (back-compat), then the pin's picked caller, then the first
## scheduled ferry (the v0 default).
func _active_vid() -> String:
	if vehicle_id != "" and _ferry_service != null \
			and _ferry_service._ferries.has(vehicle_id):
		return vehicle_id
	var callers := _pin_callers()
	if not callers.is_empty():
		return str(callers[_picked_caller % callers.size()])
	if _ferry_service != null and not _ferry_service._ferries.is_empty():
		return str(_ferry_service._ferries.keys()[0])
	return ""


## The line switch: the picked caller steps to the next one and the
## panel re-reads (schedule, wake ledger, boarding window -- every
## row is that line's own truth).
func _on_cycle_pressed() -> void:
	var callers := _pin_callers()
	if callers.size() > 1:
		_picked_caller = (_picked_caller + 1) % callers.size()
		refresh()

## A dock sentence that wraps inside the authored board. Unwrapped, the route
## line and the long boarding button pushed the panel to 648 px (measured at
## 1280x720) instead of its authored width. A variation dresses the muted
## lines (the wake ledger is a caption) without a private colour override.
func _dock_label(node_name: String, text: String, variation: String = "") -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	if variation != "":
		label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size.x = PANEL_W - UIStyles.space("lg") * 4.0
	return label

## A dock button: full width, at the tap floor, in a registered panel family
## (the four raw Buttons all wore the plain form-field plate and drew under
## the floor), and elided with an ellipsis so a long verb never widens the
## board -- the whole words stay in its tooltip and spoken name.
func _dock_button(node_name: String, text: String, variation: String, tooltip: String = "") -> Button:
	var btn := create_accessible_button(text, tooltip if tooltip != "" else text)
	btn.name = node_name
	btn.theme_type_variation = variation
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0.0, _floor_h())
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_floor_buttons.append(btn)
	return btn

## A button whose words changed on refresh keeps its tooltip and its spoken
## name in step with the text it now draws.
func _retitle(btn: Button, text: String, tooltip: String = "") -> void:
	if btn == null:
		return
	btn.text = text
	var tip: String = tooltip if tooltip != "" else text
	btn.tooltip_text = tip
	UIStyles.apply_accessibility(btn, text, tip)

## The clock line: primary ink for a plain countdown, the accent gold while
## the gates are open, the muted ink for an empty dock.
func _tint_clock(color: Color) -> void:
	if _clock_row != null:
		_clock_row.add_theme_color_override("font_color", color)

## No line to read: one honest sentence, a muted next line, and EVERY action
## row hidden. The old early return left the warp row and the wake row as
## the previous vessel had drawn them.
func _show_empty(route_text: String, clock_text: String) -> void:
	_route_row.text = route_text
	_route_row.tooltip_text = route_text
	if _board_heading != null:
		_board_heading.tooltip_text = route_text
	_clock_row.text = clock_text
	_clock_row.tooltip_text = clock_text
	_tint_clock(UIStyles.COLORS.text_secondary)
	if _wake_row != null:
		_wake_row.visible = false
	for btn in [_board_btn, _skiff_btn, _cycle_btn, _warp_btn]:
		if btn != null:
			btn.visible = false
	_reseat_to_content.call_deferred()

func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return
	# Dense xs gaps: the full boarding state (heading, route, clock, wake, four
	# buttons and an answer line) stays inside the 800x450 floor's 92% height
	# budget with the heading added; at sm it ran 8 px over.
	main.add_theme_constant_override("separation", UIStyles.space("xs"))
	# A gold label-rung heading, the same section chrome the Market, Titles and
	# Blacksmith boards open with, so the line and its tide do not read as two
	# loose sentences under the header.
	var heading := Label.new()
	heading.name = "BoardHeading"
	heading.text = "Sailing Board"
	heading.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	heading.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	main.add_child(heading)
	_board_heading = heading
	_route_row = _dock_label("RouteRow", "The tide table is blank.")
	main.add_child(_route_row)
	_clock_row = _dock_label("ClockRow", "The dock is dark.")
	main.add_child(_clock_row)
	_wake_row = _dock_label("WakeRow", "The sea keeps count of your crossings.", "CaptionLabel")
	main.add_child(_wake_row)
	# One family per verb: boarding now is the forward green, the priced skiff
	# charter is the gold purchase, and the line switch and wake warp are the
	# quiet ghost stops.
	_board_btn = _dock_button("BoardButton", "Board the Ferry", "PrimaryButton",
		"Step aboard while the gates are open.")
	_board_btn.pressed.connect(_on_board_pressed)
	main.add_child(_board_btn)
	_skiff_btn = _dock_button("SkiffButton", "Charter the Skiff", "GoldButton",
		"Charter the skiff for a ticket, or gold when you carry none.")
	_skiff_btn.pressed.connect(_on_skiff_pressed)
	main.add_child(_skiff_btn)
	_cycle_btn = _dock_button("CycleButton", "Also calling here", "GhostButton",
		"Switch to the other line calling at this dock.")
	_cycle_btn.pressed.connect(_on_cycle_pressed)
	main.add_child(_cycle_btn)
	_warp_btn = _dock_button("WakeWarpButton", "Wake Warp", "GhostButton",
		"Ride this line to learn the wake, then warp across it.")
	_warp_btn.pressed.connect(_on_warp_pressed)
	main.add_child(_warp_btn)
	# One answer line: empty and hidden until a press, clipped with an ellipsis
	# (a wrapping status label measured narrow reports a many-line height and
	# grows the board), and spoken to screen readers.
	_status_label = Label.new()
	_status_label.name = "StatusRow"
	_status_label.text = ""
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_status_label.visible = false
	UIStyles.set_live_region(_status_label)
	main.add_child(_status_label)
	refresh()

func refresh() -> void:
	if _route_row == null:
		return
	_ferry_service = _ferry_svc()
	var player_id: String = _player_id if not _player_id.is_empty() else _local_player_id()
	if _ferry_service == null:
		_show_empty("No ferry runs this shore.", "The dock is dark.")
		return
	var ferries: Dictionary = _ferry_service._ferries
	var vessel_ids: Array = ferries.keys()
	if vessel_ids.is_empty():
		_show_empty("No scheduled vessel calls at this dock.", "Check back when a line is posted.")
		return
	# The dock fronts its data-truth vessel (see _active_vid). The
	# cycle button fronts the shared-harbor lines (a pin with more
	# than one caller shows every line's own schedule in turn).
	var vid: String = _active_vid()
	if vid.is_empty():
		vid = str(vessel_ids[0])
	var callers: Array = _pin_callers()
	if _cycle_btn != null:
		if callers.size() > 1:
			var nxt: String = str(callers[(_picked_caller + 1) % callers.size()])
			var nv = ferries.get(nxt)
			if nv != null:
				_retitle(_cycle_btn, "Also calling: %s -- switch line" % str(nv.display_name),
					"Switch to %s, the other line calling at this dock." % str(nv.display_name))
				_cycle_btn.visible = true
			else:
				_cycle_btn.visible = false
		else:
			_cycle_btn.visible = false
	var v = ferries[vid]
	var legs: Array = []
	for gid in v.route_gateways:
		legs.append(_port_name(str(gid)))
	var route_text: String = "%s: %s (%d cast-offs a day)" % [
		str(v.display_name), " -> ".join(legs), int(v.ferries_per_day)]
	_route_row.text = route_text
	_route_row.tooltip_text = route_text
	if _board_heading != null:
		_board_heading.tooltip_text = route_text
	var st: Dictionary = _ferry_service.route_status(vid)
	var wake: int = _ferry_service.rides_recorded(player_id, vid) if _ferry_service.has_method("rides_recorded") else 0
	if _wake_row != null:
		_wake_row.visible = true
		_wake_row.text = "Your crossings: %d" % wake
		_wake_row.tooltip_text = _wake_row.text
	match str(st.get("status", "in_port")):
		"boarding":
			if _clock_row != null:
				_clock_row.text = "The gates are open -- casting off now."
				_tint_clock(UIStyles.COLORS.accent_gold)
			if _board_btn != null:
				_board_btn.visible = true
				_retitle(_board_btn, "Board the %s (free)" % str(v.display_name),
					"Step aboard the %s -- the gate is open now." % str(v.display_name))
		"at_sea":
			if _clock_row != null:
				_clock_row.text = "She is at sea. The skiff can run."
				_tint_clock(UIStyles.COLORS.text_primary)
			if _board_btn != null:
				_board_btn.visible = false
		_:
			if _clock_row != null:
				var dep: Dictionary = st.get("dep", {})
				var in_h: float = float(dep.get("in_h", 0.0))
				_clock_row.text = "Next cast-off in %.1f h." % in_h
				_tint_clock(UIStyles.COLORS.text_primary)
			if _board_btn != null:
				_board_btn.visible = false
	if _skiff_btn != null:
		_skiff_btn.visible = true
		_retitle(_skiff_btn, "Charter the Skiff (ticket, else %d gold)" % int(_ferry_service.DEFAULT_SKIFF_TICKET),
			"Charter the skiff for a ticket, or gold when you carry none.")
	if _clock_row != null:
		_clock_row.tooltip_text = _clock_row.text
	if _route_row != null:
		_route_row.tooltip_text = _route_row.text
	_refresh_warp_row(player_id, vid, v)
	# A later refresh can show or hide a button (the boarding window opens, a
	# caller appears), so the seat is re-read after the rows settle.
	_reseat_to_content.call_deferred()

func _on_board_pressed() -> void:
	_ferry_service = _ferry_svc()
	if _ferry_service == null:
		return
	var player_id: String = _player_id if not _player_id.is_empty() else _local_player_id()
	if player_id.is_empty():
		return
	var vid: String = _active_vid()
	if vid.is_empty():
		return
	var answer: Dictionary = _ferry_service.board_ferry(player_id, vid)
	if not bool(answer.get("ok", false)):
		_speak_refusal(str(answer.get("reason", "refused")))
	else:
		_speak_ok("Boards are taken. The deck is yours until cast-off.")
	refresh()

## The charter press rides the SAME charted seam the probe rode: the
## service answers {ok, reason} or {ok, skiff}; a refusal is spoken,
## never swallowed (a short purse must say so; the wake law is).
func _on_skiff_pressed() -> void:
	_ferry_service = _ferry_svc()
	if _ferry_service == null:
		return
	var player_id: String = _player_id if not _player_id.is_empty() else _local_player_id()
	if player_id.is_empty():
		return
	var vid: String = _active_vid()
	if vid.is_empty():
		return
	var answer: Dictionary = _ferry_service.charter_skiff(player_id, vid)
	if bool(answer.get("ok", false)) and bool(answer.get("skiff", false)):
		_speak_ok("The skiff is yours -- 2.5x the crossing.")
	else:
		_speak_refusal(str(answer.get("reason", "refused")))
	refresh()


## THE DOCK-WARP ROW: the wake's return. Visible only when the wake
## is KNOWN on this line (ride the route the gate's count first) and
## the dock fronts a REAL pin (a pinless dock cannot state a
## departure). The destination is the route's other end (the
## vehicle's own data, not a pin table).
func _refresh_warp_row(player_id: String, vid: String, v) -> void:
	if _warp_btn == null:
		return
	_warp_btn.visible = false
	if _ferry_service == null or vid.is_empty() or v == null:
		return
	if not _ferry_service.has_method("warp_wake") \
			or not _ferry_service.has_method("wake_is_known"):
		return
	var gateways: Array = v.route_gateways
	if gateways == null or gateways.size() < 2:
		return
	var from_pin: String = pin_gateway_id
	if from_pin.is_empty() or not (from_pin in gateways):
		return
	var target: String = ""
	for gw in gateways:
		if str(gw) != from_pin:
			target = str(gw)
			break
	if target.is_empty():
		return
	if bool(_ferry_service.wake_is_known(player_id, vid)):
		_warp_btn.visible = true
		_warp_btn.disabled = false
		_retitle(_warp_btn, "Wake Warp to %s (the sea keeps count)" % _port_name(target),
			"Warp across to %s on this line's own wake." % _port_name(target))
	else:
		var rides_n: int = _ferry_service.rides_recorded(player_id, vid)
		_warp_btn.visible = true
		_warp_btn.disabled = true
		_retitle(_warp_btn, "Wake Warp (%d/%d crossings -- not yet)" % [rides_n, int(_ferry_service.WAKE_KNOWN_RIDES)],
			"Ride this line %d times to learn the wake." % int(_ferry_service.WAKE_KNOWN_RIDES))

func _on_warp_pressed() -> void:
	_ferry_service = _ferry_svc()
	if _ferry_service == null:
		return
	var player_id: String = _player_id if not _player_id.is_empty() else _local_player_id()
	if player_id.is_empty():
		return
	var vid: String = _active_vid()
	if vid.is_empty():
		return
	var v = _ferry_service._ferries.get(vid)
	if v == null:
		return
	var gateways: Array = v.route_gateways
	if gateways == null or pin_gateway_id.is_empty() or not (pin_gateway_id in gateways):
		return
	var target: String = ""
	for gw in gateways:
		if str(gw) != pin_gateway_id:
			target = str(gw)
			break
	if target.is_empty():
		return
	var answer: Dictionary = _ferry_service.warp_wake(player_id, vid, target)
	if bool(answer.get("ok", false)):
		_speak_ok("The wake carries you across to %s." % str(answer.get("at", target)))
	else:
		_speak_refusal(str(answer.get("reason", "refused")))
	refresh()

func _speak_ok(msg: String) -> void:
	_show_status(msg, true)
	var gl := _glog()
	if gl:
		gl.info("FerryDockUI: %s" % msg)

func _speak_refusal(reason: String) -> void:
	_show_status(reason, false)
	var gl := _glog()
	if gl:
		gl.info("FerryDockUI: refused -- %s" % reason)

## One answer line. Empty text hides it (a quiet dock stays quiet); a success
## takes the success ink and a refusal the error ink -- the same pair every
## pane's status line uses (Bank, Trade, Housing, Mounts).
func _show_status(text: String, ok: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.tooltip_text = text
	_status_label.visible = text != ""
	_status_label.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)

## The status line's words, or "" when no answer is showing (the pane's read).
func status_line() -> String:
	return _status_label.text if _status_label != null and _status_label.visible else ""
