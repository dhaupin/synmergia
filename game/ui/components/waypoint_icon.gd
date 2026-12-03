## WaypointIcon - a waypoint's icon, DRAWN, not a font glyph.
##
## The ASCII purge emptied `WaypointService.get_icon_string()` (all ten
## kinds returned "") and there is no icon font or atlas, so a waypoint
## row showed a blank space where its icon belonged. Emoji are banned in
## source, so the icons are 2D primitives: each kind is a small list of
## lines/polygons/circles/arcs built in normalised 0..1 space and scaled
## to the control. Ink comes from the waypoint's own colour; the outline
## is the same ink darkened (no second palette, no black literal).
##
## The widget is decorative: it never takes focus or the mouse, so the
## row's buttons stay the only interactive stops. `shape_count()` is the
## headless lens on the drawing (there is no rasterizer under
## --headless, so `_draw` never runs there); `draw_call_count()` counts
## real draw calls when a frame actually paints one.
extends Control

## WaypointService.WaypointIcon order -- NEVER renumber (sites carry it).
const KIND_FLAG: int = 0
const KIND_STAR: int = 1
const KIND_CHEST: int = 2
const KIND_SKULL: int = 3
const KIND_HOUSE: int = 4
const KIND_CAVE: int = 5
const KIND_QUEST: int = 6
const KIND_PLAYER: int = 7
const KIND_COMPASS: int = 8
const KIND_CUSTOM: int = 9
const KIND_COUNT: int = 10

const ICON_SIZE: float = 14.0
const ARC_STEPS: int = 16

var _kind: int = KIND_FLAG
var _color: Color = UIStyles.COLORS.text_primary
var _draw_calls: int = 0


func _init() -> void:
	custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	size = Vector2(ICON_SIZE, ICON_SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	tooltip_text = kind_label(_kind)


func _ready() -> void:
	resized.connect(queue_redraw)


## Set the icon kind (a WaypointService.WaypointIcon value) and its ink.
func set_kind(kind: int, color: Color) -> void:
	_kind = clampi(kind, 0, KIND_COUNT - 1)
	_color = color
	tooltip_text = kind_label(_kind)
	queue_redraw()


func get_kind() -> int:
	return _kind


func get_color() -> Color:
	return _color


## Real draw calls issued by the last painted frame (headless: stays 0).
func draw_call_count() -> int:
	return _draw_calls


## How many primitives this kind will paint. Headless-safe: the same
## builder `_draw` consumes, so a kind cannot be "declared" and blank.
func shape_count() -> int:
	return _build_shapes().size()


static func kind_label(kind: int) -> String:
	match clampi(kind, 0, KIND_COUNT - 1):
		KIND_FLAG:
			return "Flag"
		KIND_STAR:
			return "Star"
		KIND_CHEST:
			return "Chest"
		KIND_SKULL:
			return "Skull"
		KIND_HOUSE:
			return "House"
		KIND_CAVE:
			return "Cave"
		KIND_QUEST:
			return "Quest"
		KIND_PLAYER:
			return "Player"
		KIND_COMPASS:
			return "Compass"
		_:
			return "Custom"


func _draw() -> void:
	_draw_calls = 0
	var ink: Color = _color
	# The outline is the ink itself, darkened: a legible edge on any
	# terrain without introducing a second colour source.
	var edge := Color(ink.r * 0.22, ink.g * 0.22, ink.b * 0.22, 0.9)
	var hair: float = maxf(1.0, minf(size.x, size.y) / ICON_SIZE)
	for shape in _build_shapes():
		var col: Color = shape.get("color", ink)
		match str(shape.get("op", "")):
			"line":
				draw_line(shape["a"], shape["b"], col, float(shape.get("w", hair)), true)
			"poly":
				var pts: PackedVector2Array = shape["pts"]
				draw_polygon(pts, PackedColorArray([col]))
				if bool(shape.get("edge", true)):
					var closed := pts.duplicate()
					closed.append(pts[0])
					draw_polyline(closed, edge, hair, true)
			"circle":
				draw_circle(shape["c"], float(shape["r"]), col,
					bool(shape.get("filled", true)), -1.0, true)
			"rect":
				draw_rect(shape["rect"], col, bool(shape.get("filled", true)),
					float(shape.get("w", hair)))
			"arc":
				draw_arc(shape["c"], float(shape["r"]), float(shape["from"]),
					float(shape["to"]), ARC_STEPS, col, float(shape.get("w", hair)), true)
		_draw_calls += 1


## ---- shape builders (normalised 0..1, inset by one hairline) --------

func _span(s: float) -> float:
	return maxf(s - 2.0, 1.0)


func _pt(nx: float, ny: float, s: float) -> Vector2:
	var inner: float = _span(s)
	return Vector2(1.0 + nx * inner, 1.0 + ny * inner)


func _hair(s: float) -> float:
	return maxf(1.0, s / ICON_SIZE)


func _line(x1: float, y1: float, x2: float, y2: float, s: float, wmul: float = 1.0) -> Dictionary:
	return {"op": "line", "a": _pt(x1, y1, s), "b": _pt(x2, y2, s),
		"w": _hair(s) * wmul}


func _poly(normalised: Array, s: float, edged: bool = true) -> Dictionary:
	var pts := PackedVector2Array()
	for n in normalised:
		pts.append(_pt(float(n[0]), float(n[1]), s))
	return {"op": "poly", "pts": pts, "edge": edged}


func _dot(nx: float, ny: float, r: float, s: float, filled: bool = true,
		color: Color = Color.TRANSPARENT) -> Dictionary:
	var out := {"op": "circle", "c": _pt(nx, ny, s), "r": r * _span(s), "filled": filled}
	if color.a > 0.0:
		out["color"] = color
	return out


func _box(x1: float, y1: float, x2: float, y2: float, s: float, filled: bool = true,
		color: Color = Color.TRANSPARENT) -> Dictionary:
	var a := _pt(x1, y1, s)
	var b := _pt(x2, y2, s)
	var out := {"op": "rect", "rect": Rect2(a, b - a), "filled": filled, "w": _hair(s)}
	if color.a > 0.0:
		out["color"] = color
	return out


func _arc(nx: float, ny: float, r: float, from_a: float, to_a: float, s: float,
		wmul: float = 1.0) -> Dictionary:
	return {"op": "arc", "c": _pt(nx, ny, s), "r": r * _span(s), "from": from_a,
		"to": to_a, "w": _hair(s) * wmul}


## The one geometry source: every kind returns at least two primitives.
func _build_shapes() -> Array:
	var s: float = minf(size.x, size.y)
	if s <= 2.0:
		s = maxf(custom_minimum_size.x, ICON_SIZE)
	var ink: Color = _color
	var hollow: Color = Color(ink.r * 0.22, ink.g * 0.22, ink.b * 0.22, 1.0)
	var shapes: Array = []
	match _kind:
		KIND_FLAG:
			shapes.append(_line(0.32, 0.1, 0.32, 0.9, s, 1.8))
			shapes.append(_poly([[0.34, 0.12], [0.88, 0.3], [0.34, 0.48]], s))
		KIND_STAR:
			var star := PackedVector2Array()
			for i in range(10):
				var radius: float = 0.46 if i % 2 == 0 else 0.2
				var angle: float = -PI * 0.5 + float(i) * PI / 5.0
				star.append(_pt(0.5 + cos(angle) * radius, 0.52 + sin(angle) * radius, s))
			shapes.append({"op": "poly", "pts": star, "edge": true})
			shapes.append(_dot(0.5, 0.52, 0.07, s))
		KIND_CHEST:
			shapes.append(_box(0.14, 0.44, 0.86, 0.88, s))
			shapes.append(_arc(0.5, 0.44, 0.36, PI, TAU, s, 1.8))
			shapes.append(_line(0.14, 0.64, 0.86, 0.64, s))
			shapes.append(_box(0.44, 0.56, 0.56, 0.74, s, true, hollow))
		KIND_SKULL:
			shapes.append(_dot(0.5, 0.4, 0.3, s))
			shapes.append(_box(0.37, 0.64, 0.63, 0.86, s))
			shapes.append(_dot(0.39, 0.38, 0.075, s, true, hollow))
			shapes.append(_dot(0.61, 0.38, 0.075, s, true, hollow))
		KIND_HOUSE:
			shapes.append(_box(0.2, 0.48, 0.8, 0.88, s))
			shapes.append(_poly([[0.1, 0.5], [0.5, 0.14], [0.9, 0.5]], s))
			shapes.append(_box(0.42, 0.64, 0.58, 0.88, s, true, hollow))
		KIND_CAVE:
			shapes.append(_arc(0.5, 0.86, 0.44, PI, TAU, s, 2.0))
			shapes.append(_line(0.06, 0.86, 0.94, 0.86, s, 1.4))
			shapes.append(_arc(0.5, 0.86, 0.2, PI, TAU, s, 2.2))
			shapes.append(_line(0.3, 0.86, 0.7, 0.86, s, 1.2))
		KIND_QUEST:
			shapes.append(_box(0.42, 0.12, 0.58, 0.58, s))
			shapes.append(_dot(0.5, 0.78, 0.1, s))
		KIND_PLAYER:
			shapes.append(_dot(0.5, 0.3, 0.17, s))
			shapes.append(_arc(0.5, 0.9, 0.36, PI, TAU, s, 2.4))
			shapes.append(_line(0.14, 0.9, 0.86, 0.9, s, 1.4))
		KIND_COMPASS:
			shapes.append(_dot(0.5, 0.5, 0.4, s, false))
			shapes.append(_poly([[0.5, 0.2], [0.62, 0.52], [0.5, 0.8], [0.38, 0.52]], s))
			shapes.append(_dot(0.5, 0.5, 0.05, s, true, hollow))
		_:  # KIND_CUSTOM: a dashed frame around a solid mark
			shapes.append(_line(0.18, 0.18, 0.42, 0.18, s, 1.4))
			shapes.append(_line(0.82, 0.18, 0.82, 0.42, s, 1.4))
			shapes.append(_line(0.82, 0.82, 0.58, 0.82, s, 1.4))
			shapes.append(_line(0.18, 0.82, 0.18, 0.58, s, 1.4))
			shapes.append(_poly([[0.5, 0.32], [0.68, 0.5], [0.5, 0.68], [0.32, 0.5]], s))
	return shapes
