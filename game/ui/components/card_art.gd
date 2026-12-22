## CardArt - the concept render painted as a card's full-bleed background.
##
## Character-creation cards are small (a compact class card is ~190x340 px on
## the 1280x720 canvas), so the art cannot be a separate banner above the text
## without pushing the strip out of its frame. It sits BEHIND the text block
## instead: the picture is cover-fitted, then two palette scrims (a lighter
## veil over the head, a heavier one under the stat block) keep every label
## legible. Every colour comes from UIStyles.COLORS; `top_veil`/`foot_veil`
## set how much of the painting shows.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")

@export_range(0.0, 1.0, 0.05) var top_veil: float = 0.6
@export_range(0.0, 1.0, 0.05) var foot_veil: float = 0.92
## 0..1 anchor within the picture that survives the cover crop (x for a tall
## card, y for a wide one). Portrait figures keep their head near the top.
@export var focus: Vector2 = Vector2(0.5, 0.3)

var _art: Texture2D = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	resized.connect(queue_redraw)

## Give the card its picture. Null keeps the plain card surface.
func set_art(tex: Texture2D) -> void:
	_art = tex
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var ink: Color = UIStyles.COLORS.background_dark
	if _art == null:
		return
	var tex_size := _art.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var img_aspect: float = tex_size.x / tex_size.y
	var frame_aspect: float = w / h
	var src := Rect2(Vector2.ZERO, tex_size)
	if img_aspect > frame_aspect:
		var src_w: float = tex_size.y * frame_aspect
		src = Rect2((tex_size.x - src_w) * clampf(focus.x, 0.0, 1.0), 0.0, src_w, tex_size.y)
	else:
		var src_h: float = tex_size.x / frame_aspect
		src = Rect2(0.0, (tex_size.y - src_h) * clampf(focus.y, 0.0, 1.0), tex_size.x, src_h)
	draw_texture_rect_region(_art, Rect2(0.0, 0.0, w, h), src)
	# Two-stop veil: lighter over the head, heavier under the stat rows.
	var top_a: float = clampf(top_veil, 0.0, 1.0)
	var foot_a: float = clampf(foot_veil, 0.0, 1.0)
	var mid_a: float = lerpf(top_a, foot_a, 0.45)
	var top := Color(ink.r, ink.g, ink.b, top_a)
	var mid := Color(ink.r, ink.g, ink.b, mid_a)
	var foot := Color(ink.r, ink.g, ink.b, foot_a)
	var split: float = h * 0.38
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, split), Vector2(0, split)]),
		PackedColorArray([top, top, mid, mid]))
	draw_polygon(
		PackedVector2Array([Vector2(0, split), Vector2(w, split), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([mid, mid, foot, foot]))
