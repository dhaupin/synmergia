## MenuCenter - the centring scroll body the login card sits in.
##
## A centred form that is TALLER than the window used to spill past both
## edges (measured at 800x450: the login card drew from y -22 to y 472 in
## sign-in mode and from y -102 to y 552 in register mode, so the title and
## the offline door were off screen). This body is a DragScroll -- the one
## scroll law: wheel, drag, styled bar -- whose single child is centred while
## it fits and scrolls when it does not. The child keeps its authored minimum
## width; this body only moves it. The node keeps the name "Center" so every
## path under it (Center/Panel/Form/...) is unchanged.
##
## The placement is re-solved from layout signals, not once per frame: a
## resize, a re-sort of the scroll body, a scrollbar move, or the child's own
## minimum-size change each re-run the same seat. The pass is still idempotent
## and writes only a changed size or position, because the ScrollContainer
## re-sorts its child on every theme change and minimum-size refresh, and a
## single deferred pass lost the race with that sort (measured: the register
## card snapped back to (0, 0) when its fields appeared).
extends "res://ui/components/drag_scroll.gd"

var _child: Control = null
var _placing: bool = false


func _ready() -> void:
	super._ready()
	if not resized.is_connected(_place_child):
		resized.connect(_place_child)
	if not sort_children.is_connected(_place_child):
		sort_children.connect(_place_child)
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)
	var vbar := get_v_scroll_bar()
	if vbar != null:
		if not vbar.changed.is_connected(_place_child):
			vbar.changed.connect(_place_child)
		if not vbar.value_changed.is_connected(_on_scroll_value_changed):
			vbar.value_changed.connect(_on_scroll_value_changed)
	_place_child.call_deferred()


func _on_visibility_changed() -> void:
	if visible:
		_place_child.call_deferred()


func _on_scroll_value_changed(_value: float) -> void:
	_place_child()


func _place_child() -> void:
	if _placing:
		return
	_placing = true
	_place_child_inner()
	_placing = false


## Centre the child in the body: horizontally always, vertically while it
## fits. When the child is taller than the body the scroll position owns the
## vertical offset and the bar reaches the rest.
func _place_child_inner() -> void:
	if _child == null or not is_instance_valid(_child) or _child.get_parent() != self:
		_child = null
		for c in get_children():
			if c is Control and not (c is Window):
				_child = c as Control
				break
		if _child == null:
			return
		if not _child.minimum_size_changed.is_connected(_place_child):
			_child.minimum_size_changed.connect(_place_child)
	var pad: float = float(UIStyles.space("sm"))
	var child_size: Vector2 = _child.get_combined_minimum_size()
	if _child.size != child_size:
		_child.size = child_size
	var room: Vector2 = size - Vector2(pad, pad) * 2.0
	var x: float = pad + maxf(0.0, floorf((room.x - child_size.x) * 0.5))
	var y: float = pad + floorf((room.y - child_size.y) * 0.5) if child_size.y <= room.y else -float(scroll_vertical)
	var target := Vector2(x, y)
	if _child.position != target:
		_child.position = target
