## test_mount_panel - the Mounts stable pane's own layout and skin law.
##
## The stable was last dressed by a light pass (row spacing and one button
## width). A 1280x720 layout receipt of the real pane (mounted under a
## CanvasLayer, the way MenuManager hosts it) found:
##
##   * every row button drew 39 px tall -- under the 44 px tap floor;
##   * every button was a raw Button with no theme variation, so Ride and Buy
##     wore the same plain plate as a form field;
##   * "The stable sells:" stayed on screen with no rows under it, and a
##     stable with no service showed an empty heading and no word why;
##   * the empty list said "No mounts yet." with no next step;
##   * a refused purchase was written to GameLog only -- a short purse saw
##     nothing in the pane.
##
## This gate pins the fixes on the laws they read (tap_floor, the registered
## theme variations, the palette) and on the node paths probe_riding walks.
## Run: bash scripts/godot_test_runner.sh test_mount_panel
extends SceneTree

const MOUNT_UI := "res://ui/components/mount_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const UITheme := preload("res://core/ui/ui_theme.gd")
## One caption line: the status line is ellipsised and clipped, so a refusal
## that wrapped (the 658 px board) is the failure this bounds.
const STATUS_LINE_MAX_H_PX: float = 32.0

## A rider body: the only fields the stable's doors read.
class Body:
	extends Node
	var entity_id: String = ""
	var display_name: String = "Probe Rider"
	var gold: int = 0

var _pass: int = 0
var _fail: int = 0
var _pid: String = "mp_probe_rider"
var _rides = null
var _ds = null
var _pm = null
var _inv_svc = null
var _body: Node = null
var _inv: Node = null
var _panel = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _clear_ledger() -> void:
	for mid in _rides.owned_mount_ids(_pid):
		_rides.revoke_mount(_pid, str(mid))
	# A WING is owned in the bag, not the ledger: "nothing owned" has to empty
	# both homes or the shop keeps a row the rider really does own.
	if _inv != null:
		while _inv.get_equipped_glider() != null:
			_inv.unequip_item(Item.EquipSlot.GLIDER)
		var carried: Array = []
		for mid in _rides.get_shop_catalog():
			var wid := str(mid.get("id", ""))
			var rec = _ds.get_mount(wid) if _ds != null else null
			if rec != null and rec.has_method("is_glider") and rec.is_glider() and _inv.find_item(wid) >= 0:
				carried.append(wid)
		for wid in carried:
			_inv.remove_item_by_id(wid, 1)
	_rides.dismiss(_pid)


func _finish() -> void:
	# Leave no deed in the durable ledger for the next run.
	if _rides != null:
		_clear_ledger()
	if _pm != null:
		_pm.set_local_player(null)
	print("")
	if _pass + _fail < 30:
		print("=== MOUNT_PANEL: only %d legs ran ===" % (_pass + _fail))
		quit(2)
		return
	print("MOUNT_PANEL: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _owned_rows() -> Array:
	if _panel == null or _panel._list == null:
		return []
	return _panel._list.get_children()


func _shop_rows() -> Array:
	if _panel == null or _panel._shop_list == null:
		return []
	return _panel._shop_list.get_children()


func _row_button(row: Node) -> Button:
	for c in row.get_children():
		if c is Button:
			return c
	return null


func _row_label(row: Node) -> Label:
	for c in row.get_children():
		if c is Label:
			return c
	return null


## The seat law as the frame judges it: centred, capped, with a margin on all
## four sides of the 1280x720 canvas.
func _seat_ok(tag: String) -> bool:
	var board: Control = _panel.get_panel()
	var canvas: Rect2 = root.get_visible_rect()
	var rect: Rect2 = board.get_global_rect()
	var off_x: float = absf(rect.position.x - (canvas.size.x - rect.size.x) * 0.5)
	var off_y: float = absf(rect.position.y - (canvas.size.y - rect.size.y) * 0.5)
	_check(rect.position.x > 1.0 and rect.position.y > 1.0
		and rect.end.x < canvas.size.x - 1.0 and rect.end.y < canvas.size.y - 1.0
		and off_x <= 1.5 and off_y <= 1.5 and rect.size.y <= canvas.size.y * 0.92 + 0.5,
		"%s -- the board is centred inside the canvas with a margin" % tag,
		"board=%s canvas=%s off=%.1f,%.1f" % [str(rect), str(canvas), off_x, off_y])
	return true


## Every row in both lists: button at the tap floor, inside the board, a
## registered variation, and a label that clips instead of widening the board.
## Owned rows wear the forward-verb plate; shop rows wear the gold purchase
## plate -- two families, one law per row.
func _rows_ok(tag: String, owned_variation: String, shop_variation: String) -> void:
	var board: Rect2 = _panel.get_panel().get_global_rect()
	var floor_units: float = UIStyles.tap_floor()
	var short: Array = []
	var outside: Array = []
	var wrong_var: Array = []
	var no_clip: Array = []
	var checked: int = 0
	var pairs: Array = [[_owned_rows(), owned_variation], [_shop_rows(), shop_variation]]
	for pair in pairs:
		for row in pair[0]:
			checked += 1
			var btn := _row_button(row)
			if btn == null or btn.size.y < floor_units - 0.01:
				short.append("%s=%.1f" % [str(row.name), btn.size.y if btn != null else -1.0])
			if btn == null or not board.grow(1.0).encloses(btn.get_global_rect()):
				outside.append(str(row.name))
			if btn == null or btn.theme_type_variation != pair[1]:
				wrong_var.append("%s=%s" % [str(row.name), btn.theme_type_variation if btn != null else "n/a"])
			var label := _row_label(row)
			if label == null or not label.clip_text \
					or label.text_overrun_behavior != TextServer.OVERRUN_TRIM_ELLIPSIS \
					or label.tooltip_text == "":
				no_clip.append(str(row.name))
	_check(checked > 0 and short.is_empty(),
		"%s -- every row button reaches the tap floor (%.0f px)" % [tag, floor_units],
		"rows=%d short=%s" % [checked, str(short)])
	_check(checked > 0 and outside.is_empty(),
		"%s -- every row button sits inside the board" % tag,
		"outside=%s board=%s" % [str(outside), str(board)])
	_check(checked > 0 and wrong_var.is_empty(),
		"%s -- every row button wears its family's variation (%s / %s)" % [tag, owned_variation, shop_variation],
		"wrong=%s" % str(wrong_var))
	_check(checked > 0 and no_clip.is_empty(),
		"%s -- every row label clips with an ellipsis and carries its full name" % tag,
		"bad=%s" % str(no_clip))


func _run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)

	_rides = root.get_node_or_null("RideService")
	_ds = root.get_node_or_null("DataService")
	_pm = root.get_node_or_null("PlayerManager")
	_inv_svc = root.get_node_or_null("InventoryService")
	_check(_rides != null and _ds != null and _pm != null and _inv_svc != null,
		"the autoloads the stable reads are present",
		"rides=%s data=%s pm=%s inv=%s" % [str(_rides != null), str(_ds != null),
			str(_pm != null), str(_inv_svc != null)])
	if _rides == null or _ds == null or _pm == null or _inv_svc == null:
		_finish()
		return

	_clear_ledger()
	_body = Body.new()
	_body.name = "MountProbeBody"
	_body.entity_id = _pid
	root.add_child(_body)
	_pm.set_local_player(_body)
	# A real rider on the world-entry hook (the probe's own idiom): species
	# human, level 60 -- so the faction and level gates of the shop doors are
	# open and a refusal is the PURSE's own sentence, not the gate's.
	var gm = root.get_node_or_null("GameManager")
	var CD = load("res://core/schemas/character_data.gd")
	var cd = CD.new("human", "human_warrior", "Probe Rider")
	cd.level = 60
	if gm != null and gm.has_method("notify_player_entered_world"):
		gm.notify_player_entered_world(_pid, cd)
	await _frames(2)
	var InvComp = load("res://core/components/inventory_component.gd")
	_inv = InvComp.new()
	_inv.name = "MountProbePurse"
	root.add_child(_inv)
	_inv.set_owner_id(_pid)
	_inv.add_gold(1000)
	_inv_svc.register_inventory(_pid, _inv)

	var catalog_ids: Array = []
	for entry in _rides.get_shop_catalog():
		catalog_ids.append(str(entry.get("id", "")))
	_check(catalog_ids.has("mount_plains_runner") and catalog_ids.has("mount_meadow_pacer"),
		"the real shop catalog carries the runner and the pacer", str(catalog_ids))

	# One owned mount (the runner) so the stable shows BOTH a row and a shop.
	_rides.grant_mount(_pid, "mount_plains_runner")

	var script: Script = load(MOUNT_UI)
	_panel = script.new()
	_panel.name = "MountProbePanel"
	# MenuManager is a CanvasLayer and hosts every panel; mount the same way so
	# the pane's own seat law runs (a bare Window child never reaches it).
	var layer := CanvasLayer.new()
	layer.name = "MountProbeLayer"
	root.add_child(layer)
	layer.add_child(_panel)
	await _frames(2)
	_panel.open(_pid)
	await _frames(5)

	var board: PanelContainer = _panel.get_panel()
	_check(board != null, "the stable built its board")
	if board == null:
		_finish()
		return

	# --- A. the seat and the floor -----------------------------------------
	_seat_ok("A")
	_rows_ok("A", "PrimaryButton", "GoldButton")
	_check(_shop_rows().size() == catalog_ids.size() - 1,
		"A -- the shop lists every catalog mount the rider does not own",
		"shop=%d catalog=%d" % [_shop_rows().size(), catalog_ids.size()])

	# --- B. the skin vocabulary ---------------------------------------------
	var active: Label = _panel._active_label
	_check(active != null and active.text == "Walking"
		and active.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
		"B -- walking is the muted active line", "text='%s' ink=%s" % [
			active.text if active != null else "", str(active.get_theme_color("font_color") if active != null else Color.TRANSPARENT)])
	var hint: Label = _panel.get_node_or_null("Panel/Main/ShopHint")
	_check(hint != null and hint.visible and hint.theme_type_variation == "CaptionLabel",
		"B -- the shop heading is a visible caption", "vis=%s var=%s" % [
			str(hint.visible) if hint != null else "n/a", str(hint.theme_type_variation) if hint != null else "n/a"])
	var fill: Color = Color.TRANSPARENT
	if board.get_theme_stylebox("panel") is StyleBoxFlat:
		fill = (board.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
	_check(fill == UIStyles.COLORS.background,
		"B -- the pane draws the theme's own panel surface", str(fill))

	# --- C. the wire probe_riding walks -------------------------------------
	var runner_summon: Button = board.get_node_or_null(
		"Main/MountList/Row_mount_plains_runner/Summon_mount_plains_runner")
	var runner_label: Label = board.get_node_or_null(
		"Main/MountList/Row_mount_plains_runner/Mount_mount_plains_runner")
	_check(runner_label != null and runner_label.text == "Plains Runner"
		and runner_summon != null and runner_summon.text == "Ride Plains Runner",
		"C -- the owned row keeps its pinned path and verb",
		"label='%s' btn='%s'" % [runner_label.text if runner_label != null else "n/a",
			runner_summon.text if runner_summon != null else "n/a"])
	var pacer_label: Label = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/ShopLabel_mount_meadow_pacer")
	var pacer_buy: Button = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/Buy_mount_meadow_pacer")
	_check(pacer_label != null and pacer_label.text == "Meadow Pacer -- 150 gold"
		and pacer_buy != null and pacer_buy is Button,
		"C -- the shop row keeps its pinned path and price sentence",
		"label='%s'" % [pacer_label.text if pacer_label != null else "n/a"])
	# THE PRICE IS SAID BEFORE THE PRESS: with 1000 gold the row offers its Buy,
	# and says no reason (the negative half of the pair pinned below in E3).
	_check(pacer_buy != null and not pacer_buy.disabled
		and board.get_node_or_null("Main/ShopList/ShopRow_mount_meadow_pacer/ShopWhy_mount_meadow_pacer") == null,
		"C -- an affordable row keeps a live Buy and no refusal line",
		"disabled=%s why=%s" % [str(pacer_buy.disabled if pacer_buy != null else true),
			str(board.get_node_or_null("Main/ShopList/ShopRow_mount_meadow_pacer/ShopWhy_mount_meadow_pacer") != null)])

	# --- D. ride: the row flips to the whistle, the active line turns green --
	if runner_summon != null:
		runner_summon.pressed.emit()
		await _frames(4)
	_check(_rides.active_mount_id(_pid) == "mount_plains_runner"
		and active.text == "Riding: Plains Runner"
		and active.get_theme_color("font_color") == UIStyles.COLORS.accent_green,
		"D -- a Ride press summons, and the active line reads the rider's green",
		"active=%s ink=%s" % [active.text, str(active.get_theme_color("font_color"))])
	var dismiss_btn: Button = board.get_node_or_null(
		"Main/MountList/Row_mount_plains_runner/Summon_mount_plains_runner")
	_check(dismiss_btn != null and dismiss_btn.text == "Dismiss Plains Runner"
		and dismiss_btn.theme_type_variation == "GhostButton" and not dismiss_btn.disabled,
		"D -- the active row's button flips to Dismiss on the GhostButton plate",
		"text='%s' var=%s" % [dismiss_btn.text if dismiss_btn != null else "n/a",
			dismiss_btn.theme_type_variation if dismiss_btn != null else "n/a"])
	if dismiss_btn != null:
		dismiss_btn.pressed.emit()
		await _frames(4)
	_check(_rides.active_mount_id(_pid) == ""
		and active.text == "Walking"
		and active.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
		"D -- a Dismiss press clears the saddle and the line reads Walking again",
		"active=%s" % active.text)
	_seat_ok("D")

	# --- E. a refused purchase speaks on the status line ---------------------
	_inv.remove_gold(_inv.get_gold())
	_inv.add_gold(50)
	# The board's height BEFORE the press: the status line is the ONLY thing
	# this press adds (a refusal keeps its shop row and adds no owned row), so
	# the growth it may cause is one caption line. The leg used to pin an
	# absolute 560 px, which red the moment the catalog grew a legitimate row
	# (the six sewn wings joined the stable) instead of the moment the status
	# line misbehaved.
	var board_h_before: float = board.get_global_rect().size.y
	var buy_btn: Button = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/Buy_mount_meadow_pacer")
	if buy_btn != null:
		buy_btn.pressed.emit()
		await _frames(4)
	var refused: String = _panel.status_line()
	_check(refused.contains("Not enough gold") and refused.contains("150") and refused.contains("50")
		and _panel._status_label.get_theme_color("font_color") == UIStyles.COLORS.error
		and _panel._status_label.visible,
		"E -- a short purse is refused in the service's own words, in the error ink",
		"status='%s' ink=%s" % [refused, str(_panel._status_label.get_theme_color("font_color"))])
	_check(_panel._list.get_child_count() == 1
		and board.get_node_or_null("Main/MountList/Row_mount_meadow_pacer") == null,
		"E -- a refused purchase adds no owned row",
		"owned=%d" % _panel._list.get_child_count())
	var board_h_after: float = board.get_global_rect().size.y
	var seat_cap: float = root.get_visible_rect().size.y * 0.92
	var status_h: float = _panel._status_label.get_global_rect().size.y
	_check(status_h <= STATUS_LINE_MAX_H_PX
			and board_h_after - board_h_before <= status_h + UIStyles.space("md")
			and board_h_after <= seat_cap,
		"E -- the status line is ONE caption line and adds only itself plus its gap, and the board stays inside the 92 % seat cap",
		"before=%.1f after=%.1f grow=%.1f status_h=%.1f cap=%.1f" % [
			board_h_before, board_h_after,
			board_h_after - board_h_before, status_h, seat_cap])
	_seat_ok("E")

	# --- E2. a favor wallet's refusal names the wallet's words, never its id --
	var favor_cur := ""
	for entry in _rides.get_shop_catalog():
		if str(entry.get("id", "")) == "mount_gullwing":
			favor_cur = str(entry.get("currency", ""))
	var favor_buy: Button = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_gullwing/Buy_mount_gullwing")
	_check(favor_cur != "" and favor_buy != null,
		"E2 -- a non-gold shop row is on the board",
		"currency=%s btn=%s" % [favor_cur, str(favor_buy != null)])
	if favor_buy != null:
		favor_buy.pressed.emit()
		await _frames(4)
	var favor_msg: String = _panel.status_line()
	var favor_name: String = ""
	var crec = _ds.get_currency(favor_cur) if favor_cur != "" else null
	if crec != null:
		favor_name = str(crec.display_name)
	_check(favor_name != "" and favor_msg.contains("Not enough") and favor_msg.contains(favor_name)
			and not favor_msg.contains("currency_"),
		"E2 -- a favor refusal speaks the wallet's display name, not its raw id",
		"status='%s' name='%s' raw='%s'" % [favor_msg, favor_name, favor_cur])
	_seat_ok("E2")

	# --- E3. the row says WHY before the press ------------------------------
	# The short purse (50 gold, a 150-gold pacer) must be legible BEFORE a click
	# is spent on learning it: the row greys its Buy and prints the till's own
	# sentence beside the price.
	var short_buy: Button = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/Buy_mount_meadow_pacer")
	var short_why: Label = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/ShopWhy_mount_meadow_pacer")
	_check(short_buy != null and short_buy.disabled,
		"E3 -- a short purse greys the row's Buy before any press",
		"btn=%s disabled=%s" % [str(short_buy != null), str(short_buy.disabled if short_buy != null else true)])
	_check(short_why != null and short_why.text == "Not enough gold (need 150, have 50)"
		and short_why.get_theme_color("font_color") == UIStyles.COLORS.error,
		"E3 -- the row states the till's sentence, in the error ink",
		"why='%s'" % (short_why.text if short_why != null else "n/a"))
	_check(short_buy != null and short_buy.tooltip_text == (short_why.text if short_why != null else ""),
		"E3 -- the greyed button carries the same sentence as its tooltip",
		"tip='%s'" % (short_buy.tooltip_text if short_buy != null else "n/a"))
	_seat_ok("E3")

	# --- F. a paid purchase: the steward's words, rows move, the seat holds --
	_inv.add_gold(1000)
	buy_btn = board.get_node_or_null(
		"Main/ShopList/ShopRow_mount_meadow_pacer/Buy_mount_meadow_pacer")
	if buy_btn != null:
		buy_btn.pressed.emit()
		await _frames(4)
	var bought: String = _panel.status_line()
	_check(bought.contains("Purchased") and bought.contains("Meadow Pacer")
		and _panel._status_label.get_theme_color("font_color") == UIStyles.COLORS.success,
		"F -- a paid purchase answers in the success ink",
		"status='%s' ink=%s gold=%d" % [bought, str(_panel._status_label.get_theme_color("font_color")), _inv.get_gold()])
	var pacer_owned: Button = board.get_node_or_null(
		"Main/MountList/Row_mount_meadow_pacer/Summon_mount_meadow_pacer")
	_check(pacer_owned != null and _panel._list.get_child_count() == 2
		and board.get_node_or_null("Main/ShopList/ShopRow_mount_meadow_pacer") == null,
		"F -- the bought mount leaves the shop and joins the owned list",
		"owned=%d pacer=%s" % [_panel._list.get_child_count(), str(pacer_owned != null)])
	_check(bought == "" or _panel._status_label.visible,
		"F -- the status line stays visible with its answer until the next open")
	_seat_ok("F")

	# Re-open clears the old sentence (a fresh visit starts quiet).
	_panel.close()
	await _frames(2)
	_panel.open(_pid)
	await _frames(4)
	_check(_panel.status_line() == "" and not _panel._status_label.visible,
		"F -- re-opening the stable clears the old status sentence",
		"status='%s' vis=%s" % [_panel.status_line(), str(_panel._status_label.visible)])

	# --- G. every mount owned: the heading goes with its list ----------------
	# A wing is owned in the BAG (grant_mount arms it there), so the stable sells
	# none -- but a wing is not a summonable row: it lives on the character pane.
	var beast_ids: Array = []
	for mid in catalog_ids:
		var mrec = _ds.get_mount(str(mid))
		var is_wing: bool = mrec != null and mrec.has_method("is_glider") and mrec.is_glider()
		if not is_wing:
			beast_ids.append(str(mid))
		_rides.grant_mount(_pid, str(mid))
	_panel.refresh()
	await _frames(5)
	var hint2: Label = board.get_node_or_null("Main/ShopHint")
	_check(hint2 != null and not hint2.visible,
		"G -- the shop heading hides when nothing is for sale",
		"vis=%s" % str(hint2.visible if hint2 != null else "n/a"))
	_check(_panel._shop_empty.visible
		and _panel._shop_empty.text == "You own every mount the stable sells.",
		"G -- the shop section closes with a clear line instead of a dangling heading",
		"text='%s'" % _panel._shop_empty.text)
	_check(_panel._list.get_child_count() == beast_ids.size() and _shop_rows().is_empty(),
		"G -- every BEAST is an owned row and the shop is empty",
		"owned=%d shop=%d" % [_panel._list.get_child_count(), _shop_rows().size()])
	_rows_ok("G", "PrimaryButton", "GoldButton")
	_seat_ok("G")

	# --- H. nothing owned: the empty state names the next step ----------------
	_clear_ledger()
	_panel.refresh()
	await _frames(5)
	_check(_panel._empty_label.visible and _panel._empty_label.text == "No mounts yet."
		and _panel._empty_hint.visible
		and _panel._empty_hint.text.contains("Buy a mount") and _panel._empty_hint.text.contains("Ride"),
		"H -- an empty stable says 'No mounts yet.' and names the next step",
		"empty='%s' hint='%s'" % [_panel._empty_label.text, _panel._empty_hint.text])
	_check(_panel._list.get_child_count() == 0 and _shop_rows().size() == catalog_ids.size()
		and hint2 != null and hint2.visible,
		"H -- an empty owned list shows every catalog mount in the shop",
		"owned=%d shop=%d" % [_panel._list.get_child_count(), _shop_rows().size()])
	_rows_ok("H", "GoldButton", "GoldButton")
	_seat_ok("H")

	# --- I. no service: the pane says so instead of drawing empty sections ---
	var kept = _panel._ride_service
	_panel._ride_service = null
	_panel.refresh()
	await _frames(4)
	_check(_panel._empty_label.visible and _panel._empty_label.text == "No stable is running."
		and not _panel._owned_heading.visible
		and not _panel._empty_hint.visible and hint2 != null and not hint2.visible
		and _shop_rows().is_empty() and active.text == "Walking",
		"I -- a pane with no RideService says so once and hides both sections",
		"empty='%s' hint_vis=%s shop=%d" % [_panel._empty_label.text,
			str(_panel._empty_hint.visible), _shop_rows().size()])
	_panel._ride_service = kept
	_panel.refresh()
	await _frames(3)
	_check(_panel._empty_label.text == "No mounts yet." and _panel._owned_heading.visible
		and hint2 != null and hint2.visible,
		"I -- the service coming back restores both sections",
		"empty='%s' shop_vis=%s" % [_panel._empty_label.text, str(hint2.visible if hint2 != null else "n/a")])

	# --- J. the 800x450 floor: the same law holds on the smaller glass --------
	root.size = Vector2i(800, 450)
	await _frames(4)
	_panel.refresh()
	await _frames(4)
	_seat_ok("J")
	_rows_ok("J", "GoldButton", "GoldButton")
	root.size = Vector2i(1280, 720)
	await _frames(3)

	_finish()
