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

var min_value: int = 1:
	set(v):
		min_value = v
		_apply(_value)
var max_value: int = 999:
	set(v):
		max_value = v
		_apply(_value)
## How far one press moves the number: one for a count, 100 for a gold send.
var step: int = 1

## Spoken wording. The control is a stepper first (the shop's quantity) and a
## level picker on the lobby's LFG form: the unit word and the three labels
## are configurable so one widget answers both jobs with the right words.
var subject: String = "Quantity"
var value_hint: String = "How many to trade"
var fewer_name: String = "Fewer"
var fewer_hint: String = "One less of this ware"
var more_name: String = "More"
var more_hint: String = "One more of this ware"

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


func _ready() -> void:
	refresh_floor()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(refresh_floor):
		vp.size_changed.connect(refresh_floor)


## Re-read the live glass floor after a resize or canvas zoom. The parts are
## built at `_init` time before a window has a size, so a pane built on one
## glass kept that floor after the window changed.
func refresh_floor() -> void:
	var tap: float = UIStyles.tap_floor()
	custom_minimum_size.y = tap
	if _fewer != null:
		_fewer.custom_minimum_size = Vector2(tap, tap)
	if _more != null:
		_more.custom_minimum_size = Vector2(tap, tap)
	if _value_label != null:
		_value_label.custom_minimum_size = Vector2(_value_column_width(), tap)
	_apply(_value)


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
	UIStyles.apply_accessibility(_fewer, fewer_name, fewer_hint)
	add_child(_fewer)

	_value_label = Label.new()
	_value_label.name = "Quantity"
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# The number keeps its own width so a press cannot move the stops, and the
	# label is tall enough to read as part of the row. It expands inside its
	# own row: a pane that stretches the stepper (the Transfer gold field)
	# wants the three parts to fill the row, not pack left with dead space.
	_value_label.custom_minimum_size = Vector2(_value_column_width(), tap)
	_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_value_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	add_child(_value_label)

	_more = Button.new()
	_more.name = "MoreStop"
	_more.text = "+"
	_more.custom_minimum_size = Vector2(tap, tap)
	_more.pressed.connect(_on_step.bind(1))
	UIStyles.apply_accessibility(_more, more_name, more_hint)
	add_child(_more)

	_apply(_value)


## The value column is wide enough for the range's longest number, so the `+`
## stop does not slide when a count grows past a few digits. A short range
## (1..999) still holds the tap floor's width.
func _value_column_width() -> float:
	var digits: int = maxi(1, str(absi(max_value)).length())
	var digit_px: float = float(UIStyles.font_rung("body")) * 0.62
	var needed: float = ceilf(float(digits) * digit_px) + float(UIStyles.space("xs")) * 2.0
	return maxf(UIStyles.tap_floor(), needed)


func _on_step(delta: int) -> void:
	_apply(_value + delta * maxi(1, step))


## Re-word a built stepper (a level picker instead of a quantity): the value
## label and both stops carry the caller's own words from then on.
func configure_spoken(new_subject: String, new_value_hint: String,
		new_fewer_name: String, new_fewer_hint: String,
		new_more_name: String, new_more_hint: String) -> void:
	subject = new_subject
	value_hint = new_value_hint
	fewer_name = new_fewer_name
	fewer_hint = new_fewer_hint
	more_name = new_more_name
	more_hint = new_more_hint
	if _fewer != null:
		UIStyles.apply_accessibility(_fewer, fewer_name, fewer_hint)
	if _more != null:
		UIStyles.apply_accessibility(_more, more_name, more_hint)
	if _value_label != null:
		UIStyles.apply_accessibility(_value_label, "%s: %d" % [subject, _value], value_hint)


## Set the number, clamp it, and say it -- once, from one place. A stop at the
## end of its range is disabled so it stops looking pressable when it can do
## nothing.
func _apply(raw: int) -> void:
	var before: int = _value
	_value = clampi(raw, min_value, max_value)
	if _value_label != null:
		_value_label.text = str(_value)
		_value_label.custom_minimum_size.x = _value_column_width()
		UIStyles.apply_accessibility(_value_label, "%s: %d" % [subject, _value], value_hint)
	if _fewer != null:
		_fewer.disabled = _value <= min_value
	if _more != null:
		_more.disabled = _value >= max_value
	if _value != before:
		value_changed.emit(_value)
