## test_transfer_panel - the Transfer to Alt sheet works in words and stays in
## its plate.
##
## Pass 9's AAA sweep of the transfer sheet found:
##   * the description promised items/gold while the sheet only sends gold;
##   * the body was one flat 350x400 column whose minimum height passed the
##     800x450 92% clamp (414 px), so the Transfer button fell off the plate;
##   * the cooldown line was blank when ready (a jump when a cooldown began),
##     the limit line hid the daily ceiling, and the primary action stayed
##     enabled with nobody to send to;
##   * a missing service was reported as "No other characters";
##   * the target loop cast every entry to Dictionary, while the service hands
##     out character IDs: the list errored on its first real target.
##
## Part A drives the REAL SameAccountTransferService and AccountService.
## Part B swaps a stub service in for the autoload to drive the populated list,
## the cooldown, and the transfer call (the real service only lists online
## characters, which a headless script run cannot bring online).
## Run: bash scripts/godot_test_runner.sh test_transfer_panel
extends SceneTree

const TRANSFER_UI := "res://ui/social/character_transfer_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const QuantityStepper := preload("res://ui/components/quantity_stepper.gd")

const PROBE_ACCOUNT := "xfer_panel_acct"
const PROBE_MAIN := "xfer_panel_main"
const PROBE_ALT_A := "xfer_panel_alt_a"
const PROBE_ALT_B := "xfer_panel_alt_b"


## A stand-in for the SameAccountTransferService autoload: same signals, same
## read methods, and a transfer() that records its arguments.
class StubTransferService extends Node:
	signal transfer_completed(from_char: String, to_char: String, gold: int, items: Array)
	signal transfer_cancelled(from_char: String, to_char: String, reason: String)
	signal transfer_limit_reached(account_id: String, limit_type: String)
	signal cooldown_active(account_id: String, seconds_remaining: int)
	var targets: Array = []
	var cooldown: int = 0
	var limits: Dictionary = {}
	var calls: Array = []

	func get_transfer_targets(_from: String) -> Array:
		return targets.duplicate()

	func get_cooldown_remaining(_account: String) -> int:
		return cooldown

	func get_remaining_limits(_account: String) -> Dictionary:
		return limits.duplicate()

	func transfer(from_id: String, to_id: String, gold: int, items: Array) -> Dictionary:
		calls.append({"from": from_id, "to": to_id, "gold": gold, "items": items})
		return {"success": true}


## The HUD toast face the base panel looks for (UIPanel.show_notification):
## takes the message synchronously instead of the 3 s Label fallback timer.
class StubToast extends Node:
	var messages: Array = []

	func show_toast(message: String, _kind = null, _icon: String = "", _duration: float = 3.0) -> void:
		messages.append(message)


var _pass: int = 0
var _fail: int = 0
var _svc: Node = null
var _acct: Node = null
var _ui: Node = null
var _layer: CanvasLayer = null
var _stub: Node = null


## MenuManager is a CanvasLayer and hosts every panel; mount the same way so
## the pane's own full-rect seat law runs (a bare Window child never reaches it).
func _mount(script: Script) -> Node:
	_layer = CanvasLayer.new()
	_layer.name = "TransferProbeLayer"
	root.add_child(_layer)
	_ui = script.new()
	_layer.add_child(_ui)
	return _ui


func _unmount() -> void:
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
		await process_frame
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
		await process_frame
	_ui = null
	_layer = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("TRANSFER_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_svc = root.get_node_or_null("SameAccountTransferService")
	_acct = root.get_node_or_null("AccountService")
	_check("the SameAccountTransferService and AccountService autoloads are present",
		_svc != null and _acct != null)
	if _svc == null or _acct == null:
		return
	var script: Script = load(TRANSFER_UI)
	_check("the Transfer to Alt pane script loads", script != null)
	if script == null:
		return

	# --- Part A: the REAL service, no other characters ----------------------
	_mount(script)
	await _frames(2)
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	_check("the pane builds its standard Panel shell", panel != null)
	if panel == null:
		await _unmount()
		return
	_ui.open("")
	await _frames(4)

	_leg_chrome(panel)
	_leg_fit(panel)
	_leg_empty_with_real_service()
	_leg_real_targets_with_online_alt()
	await _leg_small_glass(panel)

	await _unmount()

	# --- Part B: a stub service for the populated paths ---------------------
	await _leg_targets_flow(script)
	await _leg_missing_service(script)

	root.size = Vector2i(1280, 720)
	await _frames(2)


func _leg_chrome(panel: PanelContainer) -> void:
	var canvas: Rect2 = root.get_visible_rect()
	var rect: Rect2 = panel.get_global_rect()
	_check("the board sits inside the 1280x720 canvas", canvas.encloses(rect), "rect=%s" % str(rect))
	_check("the board is centred in the canvas",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	_check("the board takes its authored size on 1280x720",
		panel.custom_minimum_size == Vector2(380, 460), str(panel.custom_minimum_size))
	var title := _ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check("the header reads 'Transfer to Alt' in the TitleLabel variation",
		title != null and title.text == "Transfer to Alt"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	_check("the header carries the close (X) chip",
		_ui.get_node_or_null("Panel/Main/Header/CloseButton") != null)
	var spoken: String = str(panel.get("accessibility_name"))
	_check("the board speaks its own title", spoken == "Transfer to Alt", spoken)
	var desc := _ui.find_child("Description", true, false) as Label
	_check("the description is a caption that promises only gold",
		desc != null and String(desc.theme_type_variation) == "CaptionLabel"
			and desc.text == "Send gold to another character on this account.",
		desc.text if desc != null else "<no desc>")
	_check("the description paints no private ink over its variation",
		desc != null and not desc.has_theme_color_override("font_color"))


func _leg_fit(panel: PanelContainer) -> void:
	var scroll := _ui.find_child("BodyScroll", true, false)
	_check("the sheet body rides a DragScroll",
		scroll is ScrollContainer and scroll.get_script() != null
			and String(scroll.get_script().resource_path).ends_with("drag_scroll.gd"),
		str(scroll.get_script().resource_path) if scroll != null and scroll.get_script() != null else "none")
	var main := _ui.get_node_or_null("Panel/Main") as Control
	_check("the pane builds its standard Main column", main != null)
	if main != null and panel != null:
		var style := panel.get_theme_stylebox("panel")
		var need_h: float = main.get_combined_minimum_size().y + style.get_minimum_size().y
		_check("the content's own minimum height fits the 800x450 92% clamp (414 px)",
			need_h <= 414.0, "need=%.1f" % need_h)
	var btn := _ui.find_child("TransferButton", true, false) as Button
	_check("the primary action is a PrimaryButton named Transfer with a tap floor",
		btn != null and btn.text == "Transfer" and String(btn.theme_type_variation) == "PrimaryButton"
			and btn.custom_minimum_size.y >= 44.0,
		"%s min_h=%.0f" % [String(btn.theme_type_variation) if btn != null else "none",
			btn.custom_minimum_size.y if btn != null else 0.0])
	var list := _ui.find_child("TargetsList", true, false) as ItemList
	_check("the target list speaks a name of its own",
		list != null and str(list.get("accessibility_name")) == "Target characters",
		str(list.get("accessibility_name")) if list != null else "<no list>")
	var gold := _ui.find_child("GoldInput", true, false) as QuantityStepper
	_check("the gold field is the shared stepper and speaks a name of its own",
		gold != null and str(gold.get("accessibility_name")) == "Gold to send",
		str(gold.get("accessibility_name")) if gold != null else "<no field>")


## The real service used to answer [] for every account: AccountService asked
## Engine.has_singleton("PlayerService"), which never existed. Presence now
## comes from PlayerManager (a spawned body is online), so an online alt on
## the same account is a transfer target.
func _leg_real_targets_with_online_alt() -> void:
	var acct_id := "probe_xfer_acct"
	var from_id := "probe_xfer_from"
	var alt_id := "probe_xfer_alt"
	_acct.create_account(acct_id)
	_acct.link_character(from_id, acct_id, {"name": "Probe From"})
	_acct.link_character(alt_id, acct_id, {"name": "Probe Alt"})
	_check("the real service lists no target while no alt body is online",
		(_svc.get_transfer_targets(from_id) as Array).is_empty(),
		str(_svc.get_transfer_targets(from_id)))
	var es := root.get_node_or_null("EntityService")
	var body: Node = null
	if es != null and es.has_method("register_entity"):
		var BodyScript = load("res://entities/player/player_base.gd")
		body = BodyScript.new()
		body.display_name = "Probe Alt"
		body.entity_id = alt_id
		root.add_child(body)
		es.register_entity(body, null, alt_id)
	var targets: Array = _svc.get_transfer_targets(from_id)
	_check("an online alt on the same account is a transfer target",
		targets.size() == 1 and str(targets[0]) == alt_id, str(targets))
	_check("the sender is never its own target", not targets.has(from_id), str(targets))
	if es != null and body != null:
		es.unregister_entity(body, "probe")
	if body != null and is_instance_valid(body):
		body.queue_free()
	_acct.unlink_character(alt_id)
	_acct.unlink_character(from_id)
	_acct.delete_account(acct_id)


func _leg_empty_with_real_service() -> void:
	var view := _ui.find_child("EmptyStateView", true, false) as CenterContainer
	_check("the empty card takes the list's place", view != null and view.visible)
	var title := _ui.find_child("EmptyTitle", true, false) as Label
	_check("the empty card titles itself",
		title != null and title.text == "No other characters"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	var hint := _ui.find_child("EmptyHint", true, false) as Label
	_check("the empty hint names the way out",
		hint != null and hint.text == "Create another character on this account to send gold."
			and String(hint.theme_type_variation) == "CaptionLabel",
		hint.text if hint != null else "<no hint>")
	_check("the empty hint paints no second ink over CaptionLabel",
		hint != null and not hint.has_theme_color_override("font_color"))
	var list := _ui.find_child("TargetsList", true, false) as ItemList
	_check("the list hides itself when empty", list != null and not list.visible)
	var btn := _ui.find_child("TransferButton", true, false) as Button
	_check("Transfer is disabled with nobody to send to", btn != null and btn.disabled)
	_check("and its tooltip names the reason",
		btn != null and btn.tooltip_text == "No other character on this account yet.",
		btn.tooltip_text if btn != null else "<no button>")
	var cd := _ui.find_child("CooldownLabel", true, false) as Label
	_check("the cooldown line is a caption live region that stays quiet with nobody to send to",
		cd != null and String(cd.theme_type_variation) == "CaptionLabel" and cd.text == "",
		cd.text if cd != null else "<no cooldown>")
	var limits := _ui.find_child("LimitsLabel", true, false) as Label
	_check("the limits line names what is left AND the daily ceiling",
		limits != null and limits.text == "Daily limit left: 100,000 of 100,000 gold, 50 of 50 items."
			and String(limits.theme_type_variation) == "CaptionLabel",
		limits.text if limits != null else "<no limits>")


func _leg_small_glass(panel: PanelContainer) -> void:
	# Headless cannot give the root window an 800x450 canvas (the project's
	# stretch mode keeps the 1280x720 canvas), so the pane is mounted in a real
	# 800x450 parent box, the way a small host lays it out, and seated again.
	var host := Control.new()
	host.name = "SmallGlass"
	host.position = Vector2.ZERO
	host.size = Vector2(800, 450)
	root.add_child(host)
	_ui.reparent(host)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	_ui._seat_in_canvas()
	await _frames(3)
	var rect: Rect2 = panel.get_global_rect()
	var canvas := Rect2(host.global_position, host.size)
	_check("in an 800x450 box the board fits inside the box", canvas.encloses(rect),
		"rect=%s box=%s" % [str(rect), str(canvas)])
	_check("in an 800x450 box the board height is clamped to the 92% box (414 px)",
		panel.get_combined_minimum_size().y <= 414.0 and rect.size.y <= 414.0,
		"min=%s rect=%s" % [str(panel.get_combined_minimum_size()), str(rect.size)])
	var btn := _ui.find_child("TransferButton", true, false) as Button
	_check("in an 800x450 box the Transfer button is still built inside the body",
		btn != null and btn.is_visible_in_tree())
	_ui.reparent(_layer)
	await _frames(2)
	root.remove_child(host)
	host.free()


func _leg_targets_flow(script: Script) -> void:
	# A probe account with two linked characters so the ID branch can resolve
	# names and levels from the real AccountService.
	_acct.delete_account(PROBE_ACCOUNT)
	_acct.create_account(PROBE_ACCOUNT, "")
	_acct.link_character(PROBE_ALT_A, PROBE_ACCOUNT, {"name": "Brann", "level": 7})
	_acct.link_character(PROBE_ALT_B, PROBE_ACCOUNT, {"name": "Sera", "level": 12})

	root.remove_child(_svc)
	_stub = StubTransferService.new()
	_stub.name = "SameAccountTransferService"
	root.add_child(_stub)
	_stub.targets = [PROBE_ALT_A, PROBE_ALT_B]
	_stub.cooldown = 0
	_stub.limits = {"gold_remaining": 99000, "gold_max": 100000,
		"items_remaining": 49, "items_max": 50}

	_mount(script)
	await _frames(2)
	_ui.open(PROBE_MAIN)
	await _frames(4)

	var list := _ui.find_child("TargetsList", true, false) as ItemList
	var view := _ui.find_child("EmptyStateView", true, false) as Control
	var btn := _ui.find_child("TransferButton", true, false) as Button
	var cd := _ui.find_child("CooldownLabel", true, false) as Label
	var limits := _ui.find_child("LimitsLabel", true, false) as Label

	_check("with targets the list is shown and the empty card hidden",
		list != null and list.visible and view != null and not view.visible)
	_check("character IDs resolve to names and levels from the account record",
		list != null and list.item_count == 2
			and list.get_item_text(0) == "[Online] Brann (Lv.7)"
			and list.get_item_text(1) == "[Online] Sera (Lv.12)",
		"%s | %s" % [list.get_item_text(0) if list != null and list.item_count > 0 else "?",
			list.get_item_text(1) if list != null and list.item_count > 1 else "?"])
	_check("a target row explains its online state on its tooltip",
		list != null and list.get_item_tooltip(0).contains("Online - can receive gold now."),
		list.get_item_tooltip(0) if list != null and list.item_count > 0 else "<none>")
	_check("with targets and no cooldown Transfer is enabled", btn != null and not btn.disabled)
	_check("and its tooltip names the action",
		btn != null and btn.tooltip_text == "Send the gold to the selected character.",
		btn.tooltip_text if btn != null else "<no button>")
	_check("the ready state is said in words",
		cd != null and cd.text == "Ready to send." and not cd.has_theme_color_override("font_color"),
		cd.text if cd != null else "<no cooldown>")
	_check("the limits line follows the service numbers",
		limits != null and limits.text == "Daily limit left: 99,000 of 100,000 gold, 49 of 50 items.",
		limits.text if limits != null else "<no limits>")

	# Sending gold goes through the service with the selected alt's ID.
	var toast := StubToast.new()
	toast.name = "NotificationToast"
	root.add_child(toast)
	_ui._targets_list.select(0)
	_ui._gold_input.value = 2500
	_ui._on_transfer()
	await _frames(1)
	var calls: Array = _stub.calls
	_check("Transfer sends the selected alt's ID and the gold amount",
		calls.size() == 1 and calls[0].get("from") == PROBE_MAIN
			and calls[0].get("to") == PROBE_ALT_A and int(calls[0].get("gold")) == 2500
			and (calls[0].get("items") as Array).is_empty(),
		str(calls))
	_check("a completed transfer announces itself in words",
		toast.messages == ["Transfer complete!"], str(toast.messages))
	root.remove_child(toast)
	toast.free()

	# Cooldown: warning ink, singular/plural word, disabled primary action.
	_stub.cooldown = 42
	_ui._update_cooldown()
	_check("a cooldown is said in words and takes the warning ink",
		cd != null and cd.text == "Cooldown: 42 seconds left."
			and cd.get_theme_color("font_color") == UIStyles.COLORS.warning,
		cd.text if cd != null else "<no cooldown>")
	_check("and Transfer is disabled while it runs", btn != null and btn.disabled)
	_stub.cooldown = 1
	_ui._update_cooldown()
	_check("one second is singular",
		cd != null and cd.text == "Cooldown: 1 second left.", cd.text if cd != null else "<none>")
	_stub.cooldown = 0
	_ui._update_cooldown()
	_check("when the cooldown ends the ready line returns and Transfer is enabled",
		cd != null and cd.text == "Ready to send." and not cd.has_theme_color_override("font_color")
			and btn != null and not btn.disabled,
		cd.text if cd != null else "<none>")

	# Dictionary targets (the older shape) still render with their own online state.
	_stub.targets = [
		{"id": "d1", "name": "Brann", "level": 7, "online": true},
		{"id": "d2", "name": "Sera", "level": 12, "online": false},
	]
	_ui.refresh()
	await _frames(2)
	_check("dictionary targets render too, with their own online state",
		list != null and list.item_count == 2
			and list.get_item_text(0) == "[Online] Brann (Lv.7)"
			and list.get_item_text(1) == "[Offline] Sera (Lv.12)",
		"%s | %s" % [list.get_item_text(0) if list != null and list.item_count > 0 else "?",
			list.get_item_text(1) if list != null and list.item_count > 1 else "?"])
	_check("an offline row says why it cannot receive gold",
		list != null and list.get_item_tooltip(1).contains("Offline - cannot receive gold"),
		list.get_item_tooltip(1) if list != null and list.item_count > 1 else "<none>")

	# The targets vanish (the alt logged out): the empty card returns.
	_stub.targets = []
	_ui.refresh()
	await _frames(2)
	var title := _ui.find_child("EmptyTitle", true, false) as Label
	_check("when the last target leaves the empty card returns",
		view != null and view.visible and list != null and not list.visible
			and title != null and title.text == "No other characters",
		title.text if title != null else "<no title>")
	_check("and Transfer is disabled again with the reason on its tooltip",
		btn != null and btn.disabled and btn.tooltip_text == "No other character on this account yet.",
		btn.tooltip_text if btn != null else "<none>")
	_check("the ready line hides with nobody to send to",
		cd != null and cd.text == "", cd.text if cd != null else "<none>")

	await _unmount()

	# Put the real autoload back in its place.
	root.remove_child(_stub)
	_stub.queue_free()
	_stub = null
	root.add_child(_svc)
	await _frames(2)
	_acct.delete_account(PROBE_ACCOUNT)
	await _frames(1)
	_check("the probe account is cleaned up",
		(_acct.get_character(PROBE_ALT_A) as Dictionary).is_empty()
			and (_acct.get_character(PROBE_ALT_B) as Dictionary).is_empty())


func _leg_missing_service(script: Script) -> void:
	root.remove_child(_svc)
	await _frames(1)
	_mount(script)
	await _frames(2)
	_ui.open(PROBE_MAIN)
	await _frames(4)
	var title := _ui.find_child("EmptyTitle", true, false) as Label
	var hint := _ui.find_child("EmptyHint", true, false) as Label
	var btn := _ui.find_child("TransferButton", true, false) as Button
	var limits := _ui.find_child("LimitsLabel", true, false) as Label
	_check("a missing service is named as unavailable, not as 'No other characters'",
		title != null and title.text == "Transfers unavailable",
		title.text if title != null else "<no title>")
	_check("and its hint says the service is not running",
		hint != null and hint.text == "The transfer service is not running right now.",
		hint.text if hint != null else "<no hint>")
	_check("Transfer is disabled with no service", btn != null and btn.disabled)
	_check("and the limits line stays empty with no service",
		limits != null and limits.text == "", limits.text if limits != null else "<no limits>")
	await _unmount()
	root.add_child(_svc)
	await _frames(2)
