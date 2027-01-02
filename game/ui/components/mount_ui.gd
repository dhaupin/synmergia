## MountUI - the rider's stable panel (R45, labs/prd-mounts.md sec 9).
##
## Mirrors BankUI's island shape (extends UIPanel; content built into
## the panel's Main in the _setup_content override the base _ready
## already calls): a list of the rider's owned mounts with
## Summon/Dismiss buttons, the shop window that sells the rest, and one
## status line that speaks every answer the service gives.
## Mount TRUTH comes from RideService's ledger (the one book) -- the panel
## invents nothing: what is owned, what is active, what a button does. Every
## control carries text (the a11y layer reads buttons, never icons alone)
## and every player action rides the typed notification pipeline.
##
## The AAA pass (2026-12-18) fixed five things a 1280x720 layout receipt
## (test_mount_panel) and a code audit found:
##   1. every row button drew 39 px tall -- under the 44 px tap floor;
##   2. every button was a raw Button with no variation, so Ride and Buy wore
##      the same plain plate as a form field. Ride is the theme's
##      PrimaryButton, Dismiss is GhostButton, Buy (a gold purchase) is
##      GoldButton;
##   3. "The stable sells:" stayed on screen with no rows under it (every
##      mount owned), and a stable with no service showed an empty heading
##      and no word why;
##   4. the empty list said "No mounts yet." with no next step;
##   5. a refused purchase was written to GameLog only -- a short purse saw
##      NOTHING. `StableStatus` now shows the service's own message (error
##      ink for a refusal, success ink for a purchase).
##
## Node paths pinned by probe_riding (do not move these rows out of Main):
##   Main/MountList/Row_<id>/Mount_<id>, .../Summon_<id>
##   Main/ShopList/ShopRow_<id>/ShopLabel_<id>, .../Buy_<id>
extends "res://ui/components/ui_panel.gd"

class_name MountUI

## One width for every row's button, so the stable reads as one column: a
## per-label minimum drew seven right-aligned buttons with four different left
## edges (1280x720 frame).
const ACTION_BTN_W: float = 190.0
## The board's authored width. The height is content-sized: the seat law grows
## the plate to its rows (up to the 92 % canvas cap), so a stable with seven
## mounts never pushes its last row past the plate's own edge. 520 wide leaves
## the "Reclaimer Ribs -- 400 Reclaimer Favor" row whole beside its Buy button.
const PANEL_W: float = 520.0
const PANEL_MIN_H: float = 240.0

var _list: VBoxContainer
var _active_label: Label
var _owned_heading: Label
var _empty_label: Label
var _empty_hint: Label
var _shop_hint: Label
var _shop_list: VBoxContainer
var _shop_empty: Label
var _status_label: Label
var _ride_service = null  # RideService autoload (resolved before super._ready)

## Runtime autoload lookups (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null


func _ready() -> void:
	# Resolve BEFORE super._ready(): the base chain calls
	# _setup_content(), which refreshes from the ledger.
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		_ride_service = (ml as SceneTree).root.get_node_or_null("RideService")
	if _ride_service != null:
		if not _ride_service.mount_summoned.is_connected(_on_ride_changed):
			_ride_service.mount_summoned.connect(_on_ride_changed)
		if not _ride_service.mount_dismounted.is_connected(_on_ride_changed):
			_ride_service.mount_dismounted.connect(_on_ride_changed)
	super._ready()
	set_title("Mounts")
	set_panel_size(Vector2(PANEL_W, PANEL_MIN_H))


## The stable rides the same wire the body does: a summon or a dismiss
## anywhere in the session refreshes the panel live (active line and
## button labels), no reopen needed. Grants arrive through purchase --
## the buyer has the panel open, so the next refresh picks the row up.
func _on_ride_changed(_player_id: String, _mount_id: String) -> void:
	refresh()


## UIPanel's open funnel lands here: a fresh open starts with no old sentence
## on the status line, then re-reads the ledger.
func _on_open() -> void:
	_show_status("", true)
	refresh()


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# What the rider is on right now: the ONE readout at the top of the stable.
	# "Walking" is muted; "Riding: <name>" wears the active green (probe_riding
	# pins the TEXT of this label: "Walking" / "Riding: <name>").
	_active_label = Label.new()
	_active_label.name = "ActiveMount"
	_active_label.text = "Walking"
	_active_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_active_label)

	# Section headings on the caption rung, so the two lists read as one family
	# (Bank's gold row and the shop's gold row use the same muted caption ink).
	_owned_heading = Label.new()
	_owned_heading.name = "OwnedHeading"
	_owned_heading.text = "Your mounts"
	_owned_heading.theme_type_variation = "CaptionLabel"
	main.add_child(_owned_heading)

	# `_list` and `_shop_list` stay DIRECT children of Main: probe_riding walks
	# the paths Main/MountList/Row_* and Main/ShopList/ShopRow_*.
	_list = VBoxContainer.new()
	_list.name = "MountList"
	_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	main.add_child(_list)

	_empty_label = Label.new()
	_empty_label.name = "NoMounts"
	_empty_label.text = "No mounts yet."
	_empty_label.theme_type_variation = "MutedLabel"
	_empty_label.visible = false
	main.add_child(_empty_label)

	# An empty state names the NEXT step, not only the absence (Bank's vault
	# status line and Market's empty cards carry a hint line the same way).
	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.text = "Buy a mount from the stable below, then press Ride."
	_empty_hint.theme_type_variation = "CaptionLabel"
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	_empty_hint.visible = false
	main.add_child(_empty_hint)

	# The stable SELLS (R47): the vendor door needs a shop window.
	# Same truth law as the owned list -- the catalog is RideService's
	# data-truth, prices are the .tres, and a buy is the SAME typed
	# gate chain the headless probe already rode.
	_shop_hint = Label.new()
	_shop_hint.name = "ShopHint"
	_shop_hint.text = "The stable sells:"
	_shop_hint.theme_type_variation = "CaptionLabel"
	_shop_hint.visible = false
	main.add_child(_shop_hint)

	_shop_list = VBoxContainer.new()
	_shop_list.name = "ShopList"
	_shop_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	main.add_child(_shop_list)

	# Every mount owned: the heading above is hidden with its list, and this
	# closes the section instead of leaving a dangling "The stable sells:".
	_shop_empty = Label.new()
	_shop_empty.name = "ShopEmpty"
	_shop_empty.theme_type_variation = "MutedLabel"
	_shop_empty.text = "You own every mount the stable sells."
	_shop_empty.visible = false
	main.add_child(_shop_empty)

	# The status line: one place for the service's own answer to a press.
	# Empty and hidden until the first press (a quiet pane stays quiet). One
	# line that ellipsizes (the tooltip keeps the whole sentence): a WRAPPING
	# label measured at the column's narrowest width reports a many-line
	# minimum height, and that height is what blew the board to 658 px in the
	# 1280x720 receipt (the trap housing_ui's `_wrapped` documents).
	_status_label = Label.new()
	_status_label.name = "StableStatus"
	_status_label.text = ""
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_status_label.visible = false
	# The stable's answer to Ride or Buy lands here, so a blind player hears a
	# refusal (or a purchase) when it arrives, not only on a walk back to it.
	UIStyles.set_live_region(_status_label, UIStyles.LIVE_ASSERTIVE)
	main.add_child(_status_label)

	refresh()


## Detach immediately, free deferred: an immediate remove_child frees
## the NAME for reuse (Godot auto-renames a child whose name collides
## with a living sibling -- a queue_free'd row still owns its name, so
## a same-frame refresh burst used to rename the fresh rows to
## @HBoxContainer@N and orphan every lookup), while the deferred free
## keeps a button press that triggers refresh() emission-safe.
func _clear_container(c: Node) -> void:
	for child in c.get_children():
		c.remove_child(child)
		child.call_deferred("free")


## Rebuild the list from the ledger. Idempotent: clear and rebuild, so
## a refresh after grant/purchase/summon never duplicates rows.
func refresh() -> void:
	if _list == null:
		return
	_clear_container(_list)
	_clear_container(_shop_list)
	if _ride_service == null:
		# No ledger to read: say so once, in place of both sections, instead
		# of an empty heading and a shop that sells nothing.
		_owned_heading.visible = false
		_empty_label.text = "No stable is running."
		_empty_label.visible = true
		_empty_hint.visible = false
		_shop_hint.visible = false
		_shop_empty.visible = false
		_set_active_line("Walking", false)
		_reseat_if_open()
		return
	var player_id: String = _local_player_id()
	var owned: Array = _owned_mount_ids(player_id)
	var mounted: bool = _ride_service.active_mount(player_id) != null
	_owned_heading.visible = true
	_set_active_line(_active_line(player_id), mounted)
	_empty_label.text = "No mounts yet."
	_empty_label.visible = owned.is_empty()
	_empty_hint.visible = owned.is_empty()
	for mount_id in owned:
		_list.add_child(_make_row(player_id, str(mount_id)))
	var shop_rows: Array = _shop_rows(player_id)
	_shop_hint.visible = not shop_rows.is_empty()
	_shop_empty.visible = shop_rows.is_empty()
	_shop_empty.text = "You own every mount the stable sells."
	for row in shop_rows:
		_shop_list.add_child(row)
	_reseat_if_open()


## The active readout: one label, two inks -- muted while walking, the active
## green while a mount carries the rider.
func _set_active_line(text: String, mounted: bool) -> void:
	if _active_label == null:
		return
	_active_label.text = text
	_active_label.add_theme_color_override("font_color",
		UIStyles.COLORS.accent_green if mounted else UIStyles.COLORS.text_secondary)


## A row whose content changed after open (a purchase adds an owned row and
## takes a shop row away, a refusal shows the status line) re-seats through
## the base's one seat law, so the plate never grows off its own centre.
func _reseat_if_open() -> void:
	if _is_open:
		# Re-measure from the authored minimum, not from the last seated size:
		# the old height then sticks as the new content minimum and the plate
		# never shrinks back when its rows settle or go away.
		var panel := get_panel()
		if panel != null:
			panel.custom_minimum_size = Vector2(PANEL_W, PANEL_MIN_H)
		_seat_authored = Vector2(PANEL_W, PANEL_MIN_H)
		_clamp_panel_to_viewport.call_deferred()


## One row button for both lists: the authored column width, the tap floor
## height (the old 39 px plate was under the 44 px floor) and a registered
## theme variation (a raw Button wore the default form-field plate).
func _row_button(btn_name: String, text: String, variation: String) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = text
	btn.theme_type_variation = variation
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The finger floor, with the 36 px canvas minimum every other pane uses:
	# on a window much larger than the canvas the raw floor drops under it.
	btn.custom_minimum_size = Vector2(ACTION_BTN_W, maxf(36.0, UIStyles.tap_floor()))
	return btn


## A row label: fills the column, ellipsizes a name longer than the column
## (never widens the board), carries the whole name in its tooltip, and sits
## on the row's centre line beside the button.
func _row_label(label_name: String, text: String) -> Label:
	var label := Label.new()
	label.name = label_name
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	return label


func _make_row(player_id: String, mount_id: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Row_" + mount_id
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	var display := _mount_label(mount_id)
	var label := _row_label("Mount_" + mount_id, display)
	row.add_child(label)
	# The verb IS the button: unique labels read one meaning to eyes,
	# screen readers, and agents alike (R47; the Summon_/Dismiss_ node
	# names keep the headless probe's wire contract).
	var active: bool = _ride_service != null \
		and _ride_service.active_mount_id(player_id) == mount_id
	var btn := _row_button("Summon_" + mount_id,
		"Dismiss %s" % display if active else "Ride %s" % display,
		"GhostButton" if active else "PrimaryButton")
	btn.pressed.connect(_on_summon_pressed.bind(player_id, mount_id))
	row.add_child(btn)
	return row


## One button, one meaning: summon an owned mount, or dismiss it if
## this very mount is already active (the row flips to the whistle).
## RideService announces both through the typed pipeline; the panel
## only refreshes truth. A summon the ledger refuses (level, faction)
## answers on the status line instead of doing nothing.
func _on_summon_pressed(player_id: String, mount_id: String) -> void:
	if _ride_service == null:
		return
	if _ride_service.active_mount_id(player_id) == mount_id:
		_ride_service.dismiss(player_id)
	else:
		var ok: bool = _ride_service.summon(player_id, mount_id)
		if not ok:
			_show_status("Could not ride %s." % _mount_label(mount_id), false)
	refresh()


## The shop window (R47): one row per vendor-priced mount the rider
## does NOT own -- data truth from get_shop_catalog (gold and
## vendor-currency wallets alike; what the rider already owns is
## not a good). One button, one meaning: "Buy <name>".
func _shop_rows(player_id: String) -> Array:
	var rows: Array = []
	if _ride_service == null or _data_svc() == null:
		return rows
	for entry in _ride_service.get_shop_catalog():
		var mount_id := str(entry.get("id", ""))
		if mount_id.is_empty():
			continue
		# One ownership question, two homes: a beast is on the ride ledger,
		# a WING is in the bag. Asking only the ledger left a bought wing's
		# "Buy" row lit forever.
		if _owns_record(player_id, mount_id):
			continue
		var display := _mount_label(mount_id)
		var currency := str(entry.get("currency", ""))
		var cur_name := "gold"
		if currency != "" and _data_svc().get_currency(currency) != null:
			cur_name = str(_data_svc().get_currency(currency).display_name)
		# One casing for the coin: the currency sheet spells it "Gold" while
		# entries without a currency sheet fall back to "gold", so one list read
		# "150 gold" beside "120 Gold". The buy buttons all say "gold".
		if cur_name.to_lower() == "gold":
			cur_name = "gold"
		var row := HBoxContainer.new()
		row.name = "ShopRow_" + mount_id
		row.add_theme_constant_override("separation", UIStyles.space("sm"))
		# The row's words are pinned by probe_riding ("Meadow Pacer -- 150 gold").
		var label := _row_label("ShopLabel_" + mount_id,
			"%s -- %d %s" % [display, int(entry.get("price", 0)), cur_name])
		row.add_child(label)
		# A gold purchase sits on the theme's GoldButton plate (the alternate
		# forward door beside the green Ride), the same family as Sell and
		# Withdraw.
		var btn := _row_button("Buy_" + mount_id, "Buy %s" % display, "GoldButton")
		btn.pressed.connect(_on_buy_pressed.bind(player_id, mount_id))
		row.add_child(btn)
		# THE PRICE IS SAID BEFORE THE PRESS. Eight identical lit Buy buttons for a
		# rider with 0 gold was the frame's defect: the refusal existed, but only
		# after a click spent on learning it. The row asks the till's own ladder
		# now and says the same words beside the price.
		var why: String = ""
		if player_id != "" and _ride_service.has_method("purchase_refusal"):
			why = _ride_service.purchase_refusal(player_id, mount_id)
		if why != "":
			label.size_flags_stretch_ratio = 2.0
			btn.disabled = true
			btn.tooltip_text = why
			UIStyles.apply_accessibility(btn, "Buy %s" % display, why, Control.FOCUS_ALL)
			var why_label := _row_label("ShopWhy_" + mount_id, why)
			why_label.size_flags_stretch_ratio = 1.0
			why_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
			row.add_child(why_label)
		rows.append(row)
	return rows


## The buy press rides the SAME gate chain as every other door: the
## service answers {success, message}, the typed pipeline announces
## (MOUNT_ACQUIRED on success), and the panel refreshes truth. A
## refusal is spoken on the status line in the service's own words --
## a short purse must SEE why the purchase did not happen.
func _on_buy_pressed(player_id: String, mount_id: String) -> void:
	if _ride_service == null:
		return
	var answer: Dictionary = _ride_service.purchase_mount(player_id, mount_id)
	var ok := bool(answer.get("success", false))
	var message := _readable_message(str(answer.get("message", "")), mount_id)
	if not ok:
		# The refusal is spoken, never swallowed -- and logged for the audit.
		var gl := _glog()
		if gl:
			gl.info("MountUI: buy refused for %s: %s" % [mount_id, message if message != "" else "refused"])
	_show_status(message if message != "" else ("Purchased %s" % _mount_label(mount_id) if ok else ""), ok)
	refresh()


## One answer line. Empty text hides it (a quiet pane stays quiet); a refusal
## takes the error ink and a purchase the success ink (the same pair every
## pane's status line uses -- Bank, Trade, Housing).
func _show_status(text: String, ok: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.tooltip_text = text
	_status_label.visible = text != ""
	_status_label.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)


## The service's refusal sentence, with a non-gold wallet's raw currency id
## ("currency_reclaimer_favor") swapped for the currency's own display name
## ("Reclaimer Favor") -- the same words the shop row already shows. A gold
## refusal is untouched; a wallet the data cannot name is left as spoken.
func _readable_message(message: String, mount_id: String) -> String:
	if message == "" or _ride_service == null or _data_svc() == null:
		return message
	var cur_id := ""
	for entry in _ride_service.get_shop_catalog():
		if str(entry.get("id", "")) == mount_id:
			cur_id = str(entry.get("currency", ""))
			break
	if cur_id == "" or cur_id == "currency_gold" or not message.contains(cur_id):
		return message
	var cd = _data_svc().get_currency(cur_id)
	if cd == null:
		return message
	var display := str(cd.display_name)
	if display == "" or display == cur_id:
		return message
	return message.replace(cur_id, display)


## The status line's words, or "" when no answer is showing (the test's read).
func status_line() -> String:
	return _status_label.text if _status_label != null and _status_label.visible else ""


func _active_line(player_id: String) -> String:
	if _ride_service == null:
		return "Walking"
	var mount = _ride_service.active_mount(player_id)
	if mount == null:
		return "Walking"
	return "Riding: %s" % str(mount.display_name)


## The display name of a mount id, or the id itself when data cannot answer.
func _mount_label(mount_id: String) -> String:
	var mount = _mount_data(mount_id)
	return str(mount.display_name) if mount != null else mount_id


func _owns_record(player_id: String, mount_id: String) -> bool:
	if _ride_service == null:
		return false
	if _ride_service.has_method("owns_record"):
		return bool(_ride_service.owns_record(player_id, mount_id))
	return _owned_mount_ids(player_id).has(mount_id)


## The rider's book, read-only. Read through the SERVICE that owns the
## ledger -- the panel must not re-derive the store namespace (the R48
## durable store is `durable_mounts`, not the default; a direct DictStore
## read here returned nothing, so the stable showed an empty list and
## offered mounts the rider already owned).
func _owned_mount_ids(player_id: String) -> Array:
	if player_id.is_empty() or _ride_service == null:
		return []
	if _ride_service.has_method("owned_mount_ids"):
		return _ride_service.owned_mount_ids(player_id)
	return []


func _mount_data(mount_id: String):
	if _data_svc() != null:
		return _data_svc().get_mount(mount_id)
	return null


func _local_player_id() -> String:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var pm = (ml as SceneTree).root.get_node_or_null("PlayerManager")
		if pm != null and pm.has_method("get_local_player_id"):
			return str(pm.get_local_player_id())
	return ""
