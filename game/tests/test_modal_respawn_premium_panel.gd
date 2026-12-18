## test_modal_respawn_premium_panel -- AAA UI pass 11 gates for the pass-9
## leftovers: the interaction modal, the container pane, the death screen and
## the Concord Sigil Vault (premium) pane.
##
## Each widget is mounted for real at 1280x720 AND at the 800x450 floor and
## read through its published rects:
##   * the card / board sits inside the canvas and inside the 92% box;
##   * every visible button is at the tap floor (max(36, tap_floor()));
##   * the modal's close door is still named CloseButton and speaks its name;
##   * the pane's header close X and action buttons carry variations and
##     accessible names;
##   * no visible child draws past its board (no silent overflow).
##
## Run: godot --headless --path game --script res://tests/test_modal_respawn_premium_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const MODAL_PATH := "res://ui/components/interaction_modal.gd"
const CONTAINER_PATH := "res://ui/components/container_ui.gd"
const PREMIUM_PATH := "res://ui/components/premium_shop_ui.gd"
const RESPAWN_UI_PATH := "res://ui/respawn/respawn_ui.gd"
const RESPAWN_MANAGER_PATH := "res://ui/respawn/respawn_ui_manager.gd"
const RESPAWN_SCENE := "res://ui/respawn/respawn_ui.tscn"

const SIZES: Array[Vector2] = [Vector2(1280.0, 720.0), Vector2(800.0, 450.0)]

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	var ui_theme = load("res://core/ui/ui_theme.gd")
	if ui_theme != null and root.theme == null:
		root.theme = ui_theme.build(null)
	for size in SIZES:
		await _set_canvas(size)
		await _leg_modal(size)
		await _leg_container(size)
		await _leg_respawn(size)
		await _leg_premium(size)
	_leg_source_laws()
	print("MODAL_RESPAWN_PREMIUM_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## The project stretches a canvas_items window with aspect "expand": set the
## WINDOW and the content size together so the visible rect is the canvas the
## widget lays itself out in, and wait for the visible rect to agree.
func _set_canvas(size: Vector2) -> void:
	root.size = Vector2i(int(size.x), int(size.y))
	root.content_scale_size = Vector2i(int(size.x), int(size.y))
	await _frames(4)


func _label(size: Vector2) -> String:
	return "%dx%d" % [int(size.x), int(size.y)]


func _inside(rect: Rect2, canvas: Rect2) -> bool:
	return rect.position.x >= canvas.position.x - 0.5 \
		and rect.position.y >= canvas.position.y - 0.5 \
		and rect.end.x <= canvas.end.x + 0.5 \
		and rect.end.y <= canvas.end.y + 0.5


func _floor_h() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _a11y_name(control: Control) -> String:
	if "accessibility_name" in control:
		return String(control.get("accessibility_name"))
	return ""


## Every visible Button in a subtree that fails the tap-floor law, has no
## theme variation, or speaks no name. Used on the panes' own controls.
func _button_faults(board: Control, floor_h: float) -> Array:
	var faults: Array = []
	for node in board.find_children("*", "Button", true, false):
		var btn := node as Button
		if btn == null or not btn.is_visible_in_tree():
			continue
		if btn.custom_minimum_size.y < floor_h - 0.01 and btn.size.y < floor_h - 0.01:
			faults.append("%s short (%.1f < %.1f)" % [btn.name, minf(btn.custom_minimum_size.y, btn.size.y), floor_h])
		if String(btn.theme_type_variation) == "" and btn.get_theme_stylebox("normal") == null:
			faults.append("%s unstyled" % btn.name)
		if _a11y_name(btn) == "":
			faults.append("%s unnamed" % btn.name)
	return faults


## Visible Controls in a subtree that draw outside the board (grow 1 px).
## The children of a ScrollContainer below the board are clipped by it on
## purpose (a long vault list rides past the board's bottom); they are the
## scroll body's content, not overflow, so they are skipped.
func _overflowing(board: Control, limit: Rect2) -> Array:
	var outside: Array = []
	for node in board.find_children("*", "Control", true, false):
		var c := node as Control
		if c == null or not c.is_visible_in_tree():
			continue
		if _in_scroll_body(c, board):
			continue
		var r: Rect2 = c.get_global_rect()
		if r.size.x <= 0.0 and r.size.y <= 0.0:
			continue
		if not limit.grow(1.0).encloses(r):
			outside.append("%s %s" % [c.name, str(r)])
	return outside


func _in_scroll_body(node: Control, board: Control) -> bool:
	var p := node.get_parent()
	while p != null and p != board:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


## ---------------------------------------------------------------------------
## InteractionModal
## ---------------------------------------------------------------------------
func _leg_modal(size: Vector2) -> void:
	var tag := "modal %s" % _label(size)
	var lib = load(MODAL_PATH)
	_check(lib != null, "%s: interaction_modal.gd loads" % tag)
	if lib == null:
		return
	var layer := CanvasLayer.new()
	layer.name = "ModalLayer"
	root.add_child(layer)
	await _frames(1)
	var host := Control.new()
	host.name = "ModalHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(host)
	await _frames(2)

	var body := "This action removes the chosen player from your friends list. You can send a new request later, but their answer is not kept."
	var builder := func(content: VBoxContainer, _modal) -> void:
		for i in range(5):
			var row := Button.new()
			row.name = "Choice_%d" % i
			row.text = "Pick option %d of the picker" % (i + 1)
			row.custom_minimum_size = Vector2(0.0, UIStyles.TAP_FLOOR_PX)
			row.focus_mode = Control.FOCUS_ALL
			UIStyles.apply_accessibility(row, "Pick option %d" % (i + 1), "Chooses this row")
			content.add_child(row)
	var modal = lib.show_content(host, "A longer dialog title that still has to fit the board",
		body, builder, "Confirm", true, false, Callable(), false)
	await _frames(4)
	var canvas := Rect2(Vector2.ZERO, size)
	var box := modal.find_child("DialogBox", true, false) as Control
	_check(box != null, "%s: the content dialog builds its DialogBox" % tag)
	if box != null:
		var r: Rect2 = box.get_global_rect()
		_check(_inside(r, canvas), "%s: the dialog card sits inside the canvas" % tag, str(r))
		_check(r.size.x <= size.x * 0.92 + 1.0 and r.size.y <= size.y * 0.92 + 1.0,
			"%s: the dialog card fits the 92%% box" % tag, "%s of %s" % [str(r.size), str(size)])
		var outside := _overflowing(box, r)
		_check(outside.is_empty(), "%s: no dialog child draws past the card (%s)" % [tag, str(outside)])
	var x_btn := modal.find_child("CloseButton", true, false) as Button
	_check(x_btn != null and x_btn.is_visible_in_tree(),
		"%s: the close door is still named CloseButton and visible (MenuManager reads it)" % tag)
	if x_btn != null:
		_check(_a11y_name(x_btn) == "Close dialog", "%s: the close door speaks its name" % tag, _a11y_name(x_btn))
		_check(x_btn.custom_minimum_size.x >= _floor_h() - 0.01 and x_btn.custom_minimum_size.y >= _floor_h() - 0.01,
			"%s: the close door is at the tap floor" % tag, str(x_btn.custom_minimum_size))
	var cancel := modal.find_child("CancelButton", true, false) as Button
	var ok := modal.find_child("ConfirmButton", true, false) as Button
	_check(cancel != null and ok != null, "%s: the dialog builds Cancel and Confirm" % tag)
	if cancel != null and ok != null:
		_check(String(cancel.theme_type_variation) == "GhostButton"
				and String(ok.theme_type_variation) == "PrimaryButton",
			"%s: Cancel is GhostButton and Confirm is PrimaryButton" % tag,
			"%s / %s" % [cancel.theme_type_variation, ok.theme_type_variation])
		_check(cancel.custom_minimum_size.y >= _floor_h() - 0.01 and ok.custom_minimum_size.y >= _floor_h() - 0.01,
			"%s: both doors are at the tap floor" % tag)
		_check(_a11y_name(cancel) != "" and _a11y_name(ok) == "Confirm",
			"%s: both doors speak their names" % tag, "%s / %s" % [_a11y_name(cancel), _a11y_name(ok)])
	var faults := _button_faults(box, _floor_h()) if box != null else []
	_check(faults.is_empty(), "%s: every dialog button meets the floor and speaks (%s)" % [tag, str(faults)])

	# A destructive verb wears the danger variation.
	var danger = lib.show_modal(host, "Delete Item", "This cannot be undone.", "Delete", false, Callable(), true)
	await _frames(3)
	var danger_ok := danger.find_child("ConfirmButton", true, false) as Button
	_check(danger_ok != null and String(danger_ok.theme_type_variation) == "DangerButton",
		"%s: a destructive confirm wears DangerButton" % tag)
	danger.close_modal()
	modal.close_modal()
	await _frames(2)
	_check(not is_instance_valid(modal) or not modal.is_inside_tree(),
		"%s: close_modal takes the dialog out of the tree" % tag)
	layer.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## ContainerUI
## ---------------------------------------------------------------------------
func _leg_container(size: Vector2) -> void:
	var tag := "container %s" % _label(size)
	var layer := CanvasLayer.new()
	layer.name = "ContainerLayer"
	root.add_child(layer)
	await _frames(1)
	var pane: Control = load(CONTAINER_PATH).new()
	pane.name = "ContainerPane"
	layer.add_child(pane)
	await _frames(2)
	pane.call("open", "pass11_viewer")
	await _frames(4)
	var canvas := Rect2(Vector2.ZERO, size)
	var board := pane.call("get_panel") as Control
	_check(board != null, "%s: the pane builds its Panel shell" % tag)
	if board == null:
		layer.queue_free()
		await _frames(1)
		return
	var r: Rect2 = board.get_global_rect()
	_check(_inside(r, canvas), "%s: the board sits inside the canvas" % tag, str(r))
	_check(r.size.x <= size.x * 0.92 + 1.0 and r.size.y <= size.y * 0.92 + 1.0,
		"%s: the board fits the 92%% box" % tag, "%s of %s" % [str(r.size), str(size)])
	_check(absf(r.get_center().x - size.x * 0.5) <= 2.0 and absf(r.get_center().y - size.y * 0.5) <= 2.0,
		"%s: the board is centred" % tag, str(r.get_center()))
	var outside := _overflowing(board, r)
	_check(outside.is_empty(), "%s: no child draws past the board (%s)" % [tag, str(outside)])
	var faults := _button_faults(board, _floor_h())
	_check(faults.is_empty(), "%s: every board button meets the floor and speaks (%s)" % [tag, str(faults)])
	var empty_card := pane.find_child("EmptyCard", true, false) as Control
	_check(empty_card != null and r.encloses(empty_card.get_global_rect()),
		"%s: the empty card sits inside the board" % tag,
		str(empty_card.get_global_rect()) if empty_card != null else "<none>")
	var x_btn := pane.find_child("CloseButton", true, false) as Button
	_check(x_btn != null and _a11y_name(x_btn) != "",
		"%s: the panel header close X speaks its name" % tag,
		_a11y_name(x_btn) if x_btn != null else "<none>")
	layer.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## RespawnUI
## ---------------------------------------------------------------------------
func _leg_respawn(size: Vector2) -> void:
	var tag := "respawn %s" % _label(size)
	var packed: PackedScene = load(RESPAWN_SCENE)
	_check(packed != null, "%s: respawn_ui.tscn loads" % tag)
	if packed == null:
		return
	var ui: Control = packed.instantiate()
	root.add_child(ui)
	await _frames(2)
	ui.set("auto_show_delay", 0.0)
	ui.set("auto_respawn_timeout", 0.0)
	var opts: Array[Dictionary] = [
		{"mode": "ankh", "name": "Village Ankh"},
		{"mode": "nearest_ankh", "name": "Nearest Ankh"},
		{"mode": "near_corpse", "name": "Near Corpse (Faster)"},
		{"mode": "soulbind", "name": "Soulbind at the Fall (Ticket x2)"},
		{"mode": "timed", "time": 30.0},
	]
	ui.call("show_respawn_options", opts)
	await _frames(4)
	_check(ui.visible, "%s: the death screen shows" % tag)
	var canvas := Rect2(Vector2.ZERO, size)
	var board := ui.get_node_or_null("PanelContainer") as Control
	_check(board != null, "%s: the board is the scene's PanelContainer" % tag)
	if board == null:
		ui.queue_free()
		await _frames(2)
		return
	var r: Rect2 = board.get_global_rect()
	_check(_inside(r, canvas), "%s: the death board sits inside the canvas" % tag, str(r))
	_check(r.size.x <= size.x * 0.92 + 1.0 and r.size.y <= size.y * 0.92 + 1.0,
		"%s: the death board fits the 92%% box" % tag, "%s of %s" % [str(r.size), str(size)])
	_check(absf(r.get_center().x - size.x * 0.5) <= 2.0 and absf(r.get_center().y - size.y * 0.5) <= 2.0,
		"%s: the death board is centred" % tag, str(r.get_center()))
	var outside := _overflowing(board, r)
	_check(outside.is_empty(), "%s: no death-screen child draws past the board (%s)" % [tag, str(outside)])
	var faults := _button_faults(board, _floor_h())
	_check(faults.is_empty(), "%s: every respawn button meets the floor and speaks (%s)" % [tag, str(faults)])
	for i in range(opts.size()):
		var opt_btn := board.find_child("Option_%d" % i, true, false) as Button
		if opt_btn == null:
			_check(false, "%s: option row %d is built" % [tag, i])
			continue
		_check(String(opt_btn.theme_type_variation) != ""
				and _a11y_name(opt_btn).begins_with("Respawn: "),
			"%s: option row %d wears a variation and speaks 'Respawn: ...'" % [tag, i],
			"%s / %s" % [opt_btn.theme_type_variation, _a11y_name(opt_btn)])
	var scroll := board.find_child("OptionsScroll", true, false) as Control
	_check(scroll != null and scroll.get_parent() != null,
		"%s: the option rows still ride one DragScroll body" % tag)
	ui.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## PremiumShopUI (the Concord Sigil Vault)
## ---------------------------------------------------------------------------
func _leg_premium(size: Vector2) -> void:
	var tag := "premium %s" % _label(size)
	var layer := CanvasLayer.new()
	layer.name = "PremiumLayer"
	root.add_child(layer)
	await _frames(1)
	var pane: Control = load(PREMIUM_PATH).new()
	pane.name = "PremiumPane"
	layer.add_child(pane)
	await _frames(2)
	pane.call("open", "pass11_viewer")
	await _frames(4)
	var canvas := Rect2(Vector2.ZERO, size)
	var board := pane.call("get_panel") as Control
	_check(board != null, "%s: the vault builds its Panel shell" % tag)
	if board == null:
		layer.queue_free()
		await _frames(1)
		return
	var r: Rect2 = board.get_global_rect()
	_check(_inside(r, canvas), "%s: the vault board sits inside the canvas" % tag, str(r))
	_check(r.size.x <= size.x * 0.92 + 1.0 and r.size.y <= size.y * 0.92 + 1.0,
		"%s: the vault board fits the 92%% box" % tag, "%s of %s" % [str(r.size), str(size)])
	_check(absf(r.get_center().x - size.x * 0.5) <= 2.0 and absf(r.get_center().y - size.y * 0.5) <= 2.0,
		"%s: the vault board is centred" % tag, str(r.get_center()))
	var outside := _overflowing(board, r)
	_check(outside.is_empty(), "%s: no vault child draws past the board (%s)" % [tag, str(outside)])
	var faults := _button_faults(board, _floor_h())
	_check(faults.is_empty(), "%s: every vault button meets the floor and speaks (%s)" % [tag, str(faults)])
	var x_btn := pane.find_child("CloseButton", true, false) as Button
	_check(x_btn != null and _a11y_name(x_btn) != "",
		"%s: the vault header close X speaks its name" % tag,
		_a11y_name(x_btn) if x_btn != null else "<none>")
	layer.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## Source laws: palette, ASCII, the modal's CloseButton contract
## ---------------------------------------------------------------------------
func _leg_source_laws() -> void:
	var raw_boxes: Array = []
	var raw_colours: Array = []
	var non_ascii: Array = []
	for path in [MODAL_PATH, CONTAINER_PATH, PREMIUM_PATH, RESPAWN_UI_PATH, RESPAWN_MANAGER_PATH]:
		var src := FileAccess.get_file_as_string(path)
		if src == "":
			_check(false, "source read: %s" % path.get_file())
			continue
		if src.contains("StyleBoxFlat.new("):
			raw_boxes.append(path.get_file())
		if src.contains("Color("):
			raw_colours.append(path.get_file())
		for i in range(src.length()):
			if src.unicode_at(i) > 127:
				non_ascii.append(path.get_file())
				break
	_check(raw_boxes.is_empty(), "no hand-built StyleBoxFlat in the pass-9 leftover files (%s)" % str(raw_boxes))
	_check(raw_colours.is_empty(), "no raw Color(...) literal in the pass-9 leftover files (%s)" % str(raw_colours))
	_check(non_ascii.is_empty(), "the pass-9 leftover files are ASCII only (%s)" % str(non_ascii))
	var modal_src := FileAccess.get_file_as_string(MODAL_PATH)
	_check(modal_src.contains("x_btn.name = \"CloseButton\""),
		"the modal keeps its CloseButton name (MenuManager's Back chip contract)")
	# tap_floor alone shrinks below 36 canvas px on a window wider than the
	# canvas; every action button in these files takes max(36, tap_floor) or
	# the authored TAP_FLOOR_PX floor.
	var premium_src := FileAccess.get_file_as_string(PREMIUM_PATH)
	_check(premium_src.contains("maxf(UIStyles.TAP_FLOOR_PX, UIStyles.tap_floor())"),
		"the vault action buttons take the tap floor against the TAP_FLOOR_PX floor")
