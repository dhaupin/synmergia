## MailUI - the player mailbox (T130-SYN-FTCCZ).
##
## One list of the player's mail (sender, subject, whether anything is
## attached, cash, COD, state), a Send letter modal (recipient, subject,
## letter, parcel, cash, COD price) and a Claim receipt modal. Every word and
## every refusal is the MailService's own: this pane writes no second copy.
##
## Opening: the `mail` panel id (the menu bar's Mail row), which lands in
## open() -> _on_open() -> refresh().
extends "res://ui/components/ui_panel.gd"

class_name MailUI

const Modal = preload("res://ui/components/interaction_modal.gd")

const PANEL_W: float = 560.0
const LIST_MIN_H: float = 110.0
const LIST_MAX_H: float = 260.0
const PANEL_MAX_H: float = 640.0
const STATUS_HINT: String = "Choose a letter and press Claim, or send one."

var _service: Node = null
var _body: Node = null

func _mail() -> Node:
	if _service != null and is_instance_valid(_service):
		return _service
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("MailService")) if tree and tree.root else null

## The gate's seam: tell the pane which mail service to read.
func set_mail_service(service: Node) -> void:
	_service = service

func set_player_body(body: Node) -> void:
	_body = body

func _setup_panel() -> void:
	set_panel_size(Vector2(PANEL_W, PANEL_MAX_H))

func _ready() -> void:
	super._ready()
	set_title("Mailbox")
	set_panel_size(Vector2(PANEL_W, PANEL_MAX_H))
	set_interior_art("res://ui/textures/interiors/interior_dwelling.webp")
	_fit_panel_size.call_deferred()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_canvas_resized):
		vp.size_changed.connect(_on_canvas_resized)

func _on_canvas_resized() -> void:
	_fit_panel_size.call_deferred()

var _rows: VBoxContainer
var _scroll: ScrollContainer
var _status: Label
var _send_btn: Button = null
var _receipt_btn: Button = null
var _claim_buttons: Dictionary = {}
var _last_send_modal: Control = null
var _last_receipt_modal: Control = null
var _send_fields: Dictionary = {}


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return
	var hint := _wrapped("MailHint",
		"Mail waits in your mailbox. Unclaimed mail returns to the sender after %d days." % _expiry_days())
	hint.theme_type_variation = "MutedLabel"
	main.add_child(hint)

	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "MailScroll"
	scroll.custom_minimum_size = Vector2(0, LIST_MIN_H)
	main.add_child(scroll)
	_scroll = scroll
	scroll.size_flags_vertical = Control.SIZE_FILL
	_rows = VBoxContainer.new()
	_rows.name = "Mails"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(_rows)

	var actions := HBoxContainer.new()
	actions.name = "MailActions"
	actions.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(actions)
	_send_btn = create_accessible_button("Send letter", "Open the send letter panel")
	_send_btn.name = "SendLetter"
	_send_btn.theme_type_variation = "PrimaryButton"
	_send_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_send_btn.custom_minimum_size = Vector2(120.0, maxf(36.0, UIStyles.tap_floor()))
	_send_btn.pressed.connect(_on_send_pressed)
	actions.add_child(_send_btn)
	_receipt_btn = create_accessible_button("Last receipt", "Show your latest mail receipt")
	_receipt_btn.name = "LastReceipt"
	_receipt_btn.theme_type_variation = "GhostButton"
	_receipt_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_receipt_btn.custom_minimum_size = Vector2(120.0, maxf(36.0, UIStyles.tap_floor()))
	_receipt_btn.visible = false
	_receipt_btn.pressed.connect(_on_receipt_button_pressed)
	actions.add_child(_receipt_btn)

	_status = _wrapped("MailStatus", STATUS_HINT)
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	UIStyles.set_live_region(_status, UIStyles.LIVE_ASSERTIVE)
	main.add_child(_status)


func _expiry_days() -> int:
	var svc := _mail()
	if svc != null and svc.has_method("expiry_days"):
		return int(svc.expiry_days())
	return 7


func _wrapped(label_name: String, text: String) -> Label:
	var label := Label.new()
	label.name = label_name
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.custom_minimum_size = Vector2(PANEL_W - UIStyles.space("lg") * 4.0, 0)
	return label


func _fit_panel_size() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: Control = panel.get_node_or_null("Main")
	if main == null:
		return
	var tree := get_tree()
	var box := Rect2(Vector2.ZERO, get_viewport_rect().size)
	if tree != null and tree.root != null:
		box = tree.root.get_visible_rect()
	var padding: float = UIStyles.space("lg") * 2.0
	var wanted: float = main.get_combined_minimum_size().y + padding
	var tallest: float = minf(PANEL_MAX_H, box.size.y * 0.92)
	var height: float = clampf(wanted, PANEL_MAX_H * 0.4, tallest)
	seat_board(Vector2(PANEL_W, height))


func _fit_list_height() -> void:
	if _scroll == null or _rows == null:
		return
	var need: float = _rows.get_combined_minimum_size().y
	_scroll.custom_minimum_size = Vector2(0, clampf(need, LIST_MIN_H, LIST_MAX_H))


func _on_open() -> void:
	_reset_status()
	refresh()


func _reset_status() -> void:
	if _status == null:
		return
	_status.text = STATUS_HINT
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)


func refresh() -> void:
	var svc := _mail()
	if svc == null or _rows == null:
		if _status != null:
			_status.text = "No mail service is running."
		return
	_clear(_rows)
	_claim_buttons.clear()
	var rows: Array = svc.list_mailbox(_player_id) if _player_id != "" else []
	for row in rows:
		_rows.add_child(_mail_row(row))
	if rows.is_empty():
		_rows.add_child(_muted("Your mailbox is empty."))
	_fit_list_height()
	if _receipt_btn != null:
		var has_receipt := false
		if _player_id != "" and svc.has_method("latest_receipt_for"):
			var latest = svc.latest_receipt_for(_player_id)
			has_receipt = latest is Dictionary and not (latest as Dictionary).is_empty()
		_receipt_btn.visible = has_receipt
	_fit_panel_size.call_deferred()


func _attachment_words(row: Dictionary) -> String:
	var bits: Array = []
	if bool(row.get("has_parcel", false)):
		bits.append("parcel: %d item(s)" % int(row.get("parcel_items", 0)))
	if int(row.get("cash", 0)) > 0:
		bits.append("cash: %d gold" % int(row.get("cash", 0)))
	if bool(row.get("cod", false)):
		bits.append("COD: %d gold" % int(row.get("cod_price", 0)))
	if bits.is_empty():
		return "no attachment"
	return "attached: " + ", ".join(bits)


func _mail_row(row: Dictionary) -> Control:
	var mail_id := int(row.get("id", 0))
	var line := HBoxContainer.new()
	line.name = "Mail_%d" % mail_id
	line.add_theme_constant_override("separation", UIStyles.space("sm"))

	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.name = "Subject"
	title.text = str(row.get("subject", "(no subject)"))
	if bool(row.get("returned", false)):
		title.text = "[Returned] " + title.text
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.tooltip_text = title.text
	words.add_child(title)

	var sub := Label.new()
	sub.name = "Sub"
	var sender := str(row.get("sender", row.get("sender_id", "")))
	var state := str(row.get("status", "unclaimed"))
	var sub_text := "From %s | %s" % [sender, _attachment_words(row)]
	if state == "claimed":
		sub_text += " | claimed"
	elif bool(row.get("returned", false)):
		sub_text += " | returned"
	sub.text = sub_text
	sub.theme_type_variation = "MutedLabel"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(sub)
	line.add_child(words)

	var claim := create_accessible_button("Claim", "Claim mail #%d" % mail_id)
	claim.name = "Claim_%d" % mail_id
	claim.theme_type_variation = "PrimaryButton"
	claim.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	claim.custom_minimum_size = Vector2(96.0, maxf(36.0, UIStyles.tap_floor()))
	if bool(row.get("cod", false)) and not bool(row.get("returned", false)):
		claim.text = "Claim (%d g)" % int(row.get("cod_price", 0))
	if state == "claimed":
		claim.disabled = true
		var why := _refusal_words("already_claimed")
		claim.tooltip_text = why
		UIStyles.apply_accessibility(claim, "Claim mail #%d, locked" % mail_id, why)
	else:
		claim.pressed.connect(_on_claim_pressed.bind(mail_id))
	line.add_child(claim)
	_claim_buttons[mail_id] = claim
	return line


## ---------- send modal ----------

func send_button() -> Button:
	return _send_btn

func send_modal() -> Control:
	return _last_send_modal if _last_send_modal != null and is_instance_valid(_last_send_modal) else null

func receipt_modal() -> Control:
	return _last_receipt_modal if _last_receipt_modal != null and is_instance_valid(_last_receipt_modal) else null

func claim_button(mail_id: int) -> Button:
	var b = _claim_buttons.get(mail_id, null)
	return b if b is Button else null

func row_count() -> int:
	return _rows.get_child_count() if _rows != null else 0

func row_node(mail_id: int) -> Control:
	if _rows == null:
		return null
	return _rows.get_node_or_null("Mail_%d" % mail_id) as Control

func row_title_text(mail_id: int) -> String:
	var node := row_node(mail_id)
	if node == null:
		return ""
	for child in node.find_children("Subject", "Label", true, false):
		return (child as Label).text
	return ""

func row_sub_text(mail_id: int) -> String:
	var node := row_node(mail_id)
	if node == null:
		return ""
	for child in node.find_children("Sub", "Label", true, false):
		return (child as Label).text
	return ""

func fill_send_fields(recipient: String, subject: String, letter: String,
		parcel_text: String = "", cash: String = "", cod: String = "") -> void:
	if _send_fields.has("recipient"):
		(_send_fields["recipient"] as LineEdit).text = recipient
	if _send_fields.has("subject"):
		(_send_fields["subject"] as LineEdit).text = subject
	if _send_fields.has("letter"):
		(_send_fields["letter"] as LineEdit).text = letter
	if _send_fields.has("parcel"):
		(_send_fields["parcel"] as LineEdit).text = parcel_text
	if _send_fields.has("cash"):
		(_send_fields["cash"] as LineEdit).text = cash
	if _send_fields.has("cod"):
		(_send_fields["cod"] as LineEdit).text = cod

func _on_send_pressed() -> void:
	var svc := _mail()
	if svc == null or _player_body() == null:
		_show({"ok": false, "sentence": "No body is standing in the world to send mail."})
		return
	_send_fields = {}
	_last_send_modal = Modal.show_content(self, "Send a letter",
		"Write a letter or attach a parcel. Add cash or a COD price.",
		Callable(self, "_build_send_form"), "Send", true, false,
		Callable(self, "_on_send_confirmed"), false)

func _build_send_form(content: VBoxContainer, _modal) -> void:
	# Two compact rows (recipient+subject, cash+COD price) so every field,
	# including a filled COD price, sits above the fold on a 1280x720 canvas.
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", UIStyles.space("sm"))
	content.add_child(row1)
	_add_field(row1, "Recipient", "recipient", "player name")
	_add_field(row1, "Subject", "subject", "subject")
	_add_field(content, "Letter", "letter", "letter text")
	_add_field(content, "Parcel", "parcel", "item_id x qty")
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", UIStyles.space("sm"))
	content.add_child(row2)
	_add_field(row2, "Cash", "cash", "cash in gold")
	_add_field(row2, "COD price", "cod", "cash on delivery price")

func _add_field(parent: Container, label_text: String, key: String, placeholder: String) -> void:
	var box := VBoxContainer.new()
	box.name = "Field_%s" % key
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	var label := Label.new()
	label.text = label_text
	label.theme_type_variation = "MutedLabel"
	box.add_child(label)
	var field := LineEdit.new()
	field.name = "%sField" % key.capitalize()
	field.placeholder_text = placeholder
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size = Vector2(0, maxf(36.0, UIStyles.tap_floor()))
	field.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	UIStyles.apply_accessibility(field, label_text)
	box.add_child(field)
	parent.add_child(box)
	_send_fields[key] = field

func _parse_parcel_text(text: String) -> Array:
	var out: Array = []
	var trimmed := text.strip_edges()
	if trimmed == "":
		return out
	for raw_part in trimmed.split(",", false):
		var part := raw_part.strip_edges()
		if part == "":
			continue
		var item_id := part
		var qty := 1
		if part.contains(" x "):
			var bits := part.split(" x ", true, 1)
			item_id = bits[0].strip_edges()
			var qtxt := bits[1].strip_edges()
			qty = int(qtxt) if qtxt.is_valid_int() else 0
		elif part.contains(":"):
			var bits2 := part.split(":", true, 1)
			item_id = bits2[0].strip_edges()
			var qtxt2 := bits2[1].strip_edges()
			qty = int(qtxt2) if qtxt2.is_valid_int() else 0
		out.append({"item_id": item_id, "quantity": qty})
	return out

func _field_text(key: String) -> String:
	if _send_fields.has(key):
		var f = _send_fields[key]
		if f != null and is_instance_valid(f):
			return (f as LineEdit).text.strip_edges()
	return ""

func _on_send_confirmed(_text: String) -> void:
	var svc := _mail()
	var body := _player_body()
	if svc == null or body == null:
		_show({"ok": false, "sentence": "No body is standing in the world to send mail."})
		return
	var recipient := _field_text("recipient")
	var subject := _field_text("subject")
	var letter := _field_text("letter")
	var parcel := _parse_parcel_text(_field_text("parcel"))
	var cash_text := _field_text("cash")
	var cod_text := _field_text("cod")
	var cash := int(cash_text) if cash_text.is_valid_int() else (0 if cash_text == "" else -1)
	var cod := int(cod_text) if cod_text.is_valid_int() else (0 if cod_text == "" else -1)
	var answer: Dictionary = svc.send_mail(body, recipient, subject, letter, parcel, cash, cod)
	_show(answer)
	refresh()
	_send_fields = {}

func _on_claim_pressed(mail_id: int) -> void:
	var svc := _mail()
	var body := _player_body()
	if svc == null or body == null:
		_show({"ok": false, "sentence": "No body is standing in the world to claim mail."})
		return
	var answer: Dictionary = svc.claim_mail(body, mail_id)
	_show(answer)
	refresh()
	if bool(answer.get("ok", false)):
		_open_receipt_modal(answer.get("receipt", {}), "Claim receipt")

func _on_receipt_button_pressed() -> void:
	var svc := _mail()
	if svc == null or _player_id == "" or not svc.has_method("latest_receipt_for"):
		return
	var receipt = svc.latest_receipt_for(_player_id)
	if receipt is Dictionary and not (receipt as Dictionary).is_empty():
		_open_receipt_modal(receipt, "Mail receipt")

func _open_receipt_modal(receipt: Dictionary, title_text: String) -> Control:
	if receipt.is_empty():
		return null
	var svc := _mail()
	var text := str(receipt.get("sentence", ""))
	if svc != null and svc.has_method("format_receipt"):
		text = str(svc.format_receipt(receipt))
	# A receipt is read and closed: one Close door, no Cancel twin beside it.
	_last_receipt_modal = Modal.show_content(self, title_text, text, Callable(), "Close", false, false, Callable(), false)
	return _last_receipt_modal


func _player_body() -> Node:
	if _body != null and is_instance_valid(_body):
		return _body
	if _player_id == "":
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var es = tree.root.get_node_or_null(NodePath("EntityService"))
	if es != null and es.has_method("get_entity"):
		var body = es.get_entity(_player_id)
		if body != null and is_instance_valid(body):
			_body = body
			return body
	var pm = tree.root.get_node_or_null(NodePath("PlayerManager"))
	if pm != null and "local_player" in pm and pm.local_player != null:
		_body = pm.local_player
		return _body
	return null


func _refusal_words(code: String) -> String:
	var svc := _mail()
	if svc != null and svc.has_method("refusal_words"):
		return str(svc.refusal_words(code))
	return "This mail was already claimed."

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "MutedLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.custom_minimum_size.x = PANEL_W - UIStyles.space("lg") * 4.0
	return label

func _clear(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func _show(answer: Dictionary) -> void:
	if _status == null:
		return
	_status.text = str(answer.get("sentence", ""))
	var ok := bool(answer.get("ok", false))
	_status.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)
