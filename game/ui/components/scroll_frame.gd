## ScrollFrame - a scrollable body with overflow hint arrows.
##
## Play-day feedback #5b: menus must scroll on low-res devices, and the
## player must KNOW there is more below. Any Control can ride inside:
##
##   var frame := ScrollFrameScript.new()   # preload this script
##   frame.set_content(my_vbox)
##   some_panel.add_child(frame)
##
## The arrows are Buttons (tappable on touch) and only appear when the
## content actually overflows in that direction, so short menus stay
## clean. Reusable across menus and panels by design.
extends VBoxContainer

const UIStyles = preload("res://ui/components/ui_styles.gd")

## THE CANONICAL DRAG-SCROLL LAW: the body is DragScroll (one drag-scroll
## handler). Every panel that rides ScrollFrame gets touch + mouse drag
## scroll for free; individual panels no longer patch their own.
const DRAG_SCROLL := preload("res://ui/components/drag_scroll.gd")

var _scroll: ScrollContainer
var _up_btn: Button
var _down_btn: Button

func _init() -> void:
	# Built in _init so set_content()/add_scroll_child() work before the
	# frame enters the tree (builders call them between new() and
	# add_child()).
	_up_btn = _make_arrow_btn("^")
	_up_btn.pressed.connect(_page_up)
	_up_btn.visible = false
	add_child(_up_btn)

	_scroll = DRAG_SCROLL.new()
	_scroll.name = "Scroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)

	_down_btn = _make_arrow_btn("v")
	_down_btn.pressed.connect(_page_down)
	_down_btn.visible = false
	add_child(_down_btn)

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Track scroll position so the up-arrow disappears at the top. Signals
	# drive the two hint arrows: there is no per-frame poll.
	var vbar := _scroll.get_v_scroll_bar()
	if vbar != null:
		if not vbar.value_changed.is_connected(_on_scroll_value_changed):
			vbar.value_changed.connect(_on_scroll_value_changed)
		if not vbar.changed.is_connected(_update_arrows):
			vbar.changed.connect(_update_arrows)
	if not resized.is_connected(_update_arrows):
		resized.connect(_update_arrows)
	if not _scroll.resized.is_connected(_update_arrows):
		_scroll.resized.connect(_update_arrows)
	if not sort_children.is_connected(_update_arrows):
		sort_children.connect(_update_arrows)
	if not visibility_changed.is_connected(_update_arrows):
		visibility_changed.connect(_update_arrows)
	_update_arrows.call_deferred()


func _on_scroll_value_changed(_value: float) -> void:
	_update_arrows()

## The hint is a small CHIP, centred under (or over) the body. A full-width
## Button with one letter in the middle read as a broken dropdown across the
## bottom of Settings (1280x720 frame), not as a scroll hint. The GhostButton
## variation keeps it quiet until hover; the glyph stays the affordance.
func _make_arrow_btn(label_text: String) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.tooltip_text = "More content" if label_text == "v" else "Back up"
	# The glyph is the visual affordance; the name is what gets announced.
	# FOCUS_NONE stays: these are pointer shortcuts, keyboard users page with keys.
	UIStyles.apply_accessibility(
		btn,
		"Scroll down" if label_text == "v" else "Scroll up",
		"Show more content" if label_text == "v" else "Show earlier content",
		Control.FOCUS_NONE
	)
	btn.theme_type_variation = "GhostButton"
	# A tappable chip takes the live finger floor: 24 px drew under the 44 px
	# tap law on a 1280x720 glass.
	btn.custom_minimum_size = Vector2(56, maxf(36.0, UIStyles.tap_floor()))
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	return btn

## Replace the scrollable content (previous content is freed).
func set_content(content: Control) -> void:
	for child in _scroll.get_children():
		_scroll.remove_child(child)
		child.queue_free()
	if content != null:
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.add_child(content)
	_update_arrows.call_deferred()

## Append without clearing (convenience for list builders).
func add_scroll_child(child: Control) -> void:
	if _scroll.get_child_count() == 0:
		var wrap := VBoxContainer.new()
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.add_child(wrap)
	var wrap2 := _scroll.get_child(0)
	wrap2.add_child(child)
	_update_arrows.call_deferred()

func _page_up() -> void:
	_scroll.scroll_vertical -= int(_scroll.size.y * 0.8)

func _page_down() -> void:
	_scroll.scroll_vertical += int(_scroll.size.y * 0.8)

## Re-read the live tap floor. The arrows are built once at boot; when the
## window changes size the floor changes, and a chip made on a narrow glass
## must not keep its larger height after the window grows.
func _refresh_arrow_floor() -> void:
	var h: float = maxf(36.0, UIStyles.tap_floor())
	for btn in [_up_btn, _down_btn]:
		if btn != null and is_instance_valid(btn):
			btn.custom_minimum_size.y = h

func _update_arrows() -> void:
	if _scroll == null or _up_btn == null or _down_btn == null:
		return
	_refresh_arrow_floor()
	var vbar := _scroll.get_v_scroll_bar()
	if vbar == null:
		return
	var overflow: float = vbar.max_value - _scroll.size.y
	var show_up: bool = _scroll.scroll_vertical > 1.0
	var show_down: bool = overflow > 1.0 \
		and _scroll.scroll_vertical < vbar.max_value - _scroll.size.y - 1.0
	if _up_btn.visible != show_up:
		_up_btn.visible = show_up
	if _down_btn.visible != show_down:
		_down_btn.visible = show_down
