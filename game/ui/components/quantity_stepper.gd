## QuantityStepper - the quantity control, made of parts this project owns.
##
## The round-109 vendor frame showed the last stock control in the shop: a
## `SpinBox` whose up/down arrows are drawn by the engine at about 8 px, outside
## the field at this pane's width, and which answers no name on the a11y surface
## (an unannotated SpinBox is a Range whose LineEdit child the service never
## returns). This control is the same job done from the laws: one `-` stop, the
## value, one `+` stop -- every part at the tap floor (`UIStyles.tap_floor()`,
## the one physical size a finger can hit) and every part named with
## `UIStyles.apply_accessibility`, so a screen reader and an agent hear
## "Fewer", "Quantity: 1", "More".
##
## The value is the pane's one number: it clamps to `min_value`/`max_value`
## (the selected row's stock), and `value_changed` fires only when the number
## really moved -- the same contract the SpinBox offered, so the info line's
## total follows a press.
extends HBoxContainer

const UIStyles = preload("res://ui/components/ui_styles.gd")

signal value_changed(value: int)

var min_value: int = 1
var max_value: int = 999

## Backing field: the setter clamps, so no caller can put the control out of
## its own range (a stale max after a tab change was the SpinBox's one clamp).
var _value: int = 1
var value: int:
	get:
		return _value
	set(new_value):
		_apply(new_value)

var _fewer: Button
var _more: Button
var _value_label: Label


func _init() -> void:
	# The row is one tap target tall: three parts, one height, no overflow.
	custom_minimum_size.y = UIStyles.tap_floor()
	add_theme_constant_override("separation", UIStyles.space("xs"))
	_build()


## The parts exist from construction, so `value` and the annotations can be set
## before the control enters the tree (the pane configures it that way).
func _build() -> void:
	var tap: float = UIStyles.tap_floor()

	# The node NAME is an identifier; the spoken name is the accessibility
	# annotation below. They differ on purpose (test_panel_a11y rejects a
	# control that announces its own node name).
	_fewer = Button.new()
	_fewer.name = "FewerStop"
	_fewer.text = "-"
	_fewer.custom_minimum_size = Vector2(tap, tap)
	_fewer.pressed.connect(_on_step.bind(-1))
	UIStyles.apply_accessibility(_fewer, "Fewer", "One less of this ware")
	add_child(_fewer)

	_value_label = Label.new()
	_value_label.name = "Quantity"
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# The number keeps its own width so a press cannot move the stops, and the
	# label is tall enough to read as part of the row. It does NOT expand: the
	# three parts of one control belong together, so a parent that stretches the
	# row would leave the stops at its ends. Measured on the round-110 frame: the
	# three stops are 3 x 44 px apart, packed left after `Qty`.
	_value_label.custom_minimum_size = Vector2(tap, tap)
	_value_label.size_flags_horizontal = Control.SIZE_FILL
	_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_value_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	add_child(_value_label)

	_more = Button.new()
	_more.name = "MoreStop"
	_more.text = "+"
	_more.custom_minimum_size = Vector2(tap, tap)
	_more.pressed.connect(_on_step.bind(1))
	UIStyles.apply_accessibility(_more, "More", "One more of this ware")
	add_child(_more)

	_apply(_value)


func _on_step(delta: int) -> void:
	_apply(_value + delta)


## Set the number, clamp it, and say it -- once, from one place.
func _apply(raw: int) -> void:
	var before: int = _value
	_value = clampi(raw, min_value, max_value)
	if _value_label != null:
		_value_label.text = str(_value)
		UIStyles.apply_accessibility(_value_label, "Quantity: %d" % _value, "How many to trade")
	if _value != before:
		value_changed.emit(_value)
