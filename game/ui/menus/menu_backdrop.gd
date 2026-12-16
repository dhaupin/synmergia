## MenuBackdrop - the shared atmosphere behind the title, login, lobby and
## character-creation screens.
##
## Those screens used one flat ColorRect each, so the panel, cards and buttons
## floated on a dead fill. This draws a soft vertical gradient, two low-alpha
## accent glows and a faint grid from the one palette. No asset, no shader, and
## every colour still comes from UIStyles.COLORS.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")

const GRID_STEP: float = 72.0
static var _glow_cache: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var colors: Dictionary = UIStyles.COLORS
	var top: Color = colors.background_dark
	var low: Color = (colors.background as Color).lerp(colors.accent_green_deep as Color, 0.22)
	# Vertical wash: near-black at the top, a cold sea-green breath at the base.
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([top, top, low, low])
	)
	# Two quiet pools of light: warm gold high on the right, mint low on the left.
	_glow(Vector2(w * 0.80, h * 0.06), maxf(w, h) * 0.58, colors.accent_gold, 0.085)
	_glow(Vector2(w * 0.10, h * 0.96), maxf(w, h) * 0.64, colors.accent_green, 0.10)
	# A faint survey grid gives the empty space scale without competing with text.
	var rule: Color = colors.border
	rule.a = 0.055
	var x := GRID_STEP
	while x < w:
		draw_line(Vector2(x, 0.0), Vector2(x, h), rule, 1.0)
		x += GRID_STEP
	var y := GRID_STEP
	while y < h:
		draw_line(Vector2(0.0, y), Vector2(w, y), rule, 1.0)
		y += GRID_STEP
	# Edge vignette: keeps the eye on the centred board.
	_vignette(w, h, colors.background_dark)

func _glow(center: Vector2, radius: float, tint: Color, alpha: float) -> void:
	var key := "%s/%s" % [tint.to_html(), alpha]
	if not _glow_cache.has(key):
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
		ramp.colors = PackedColorArray([
			Color(tint.r, tint.g, tint.b, alpha),
			Color(tint.r, tint.g, tint.b, alpha * 0.42),
			Color(tint.r, tint.g, tint.b, 0.0),
		])
		var tex := GradientTexture2D.new()
		tex.gradient = ramp
		tex.width = 256
		tex.height = 256
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		_glow_cache[key] = tex
	draw_texture_rect(_glow_cache[key], Rect2(center - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0)), false)

func _vignette(w: float, h: float, ink: Color) -> void:
	var dark := Color(ink.r, ink.g, ink.b, 0.55)
	var clear := Color(ink.r, ink.g, ink.b, 0.0)
	var band_x: float = w * 0.16
	var band_y: float = h * 0.16
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, band_y), Vector2(0, band_y)]),
		PackedColorArray([dark, dark, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(0, h), Vector2(w, h), Vector2(w, h - band_y), Vector2(0, h - band_y)]),
		PackedColorArray([dark, dark, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(band_x, 0), Vector2(band_x, h), Vector2(0, h)]),
		PackedColorArray([dark, clear, clear, dark]))
	draw_polygon(PackedVector2Array([Vector2(w, 0), Vector2(w - band_x, 0), Vector2(w - band_x, h), Vector2(w, h)]),
		PackedColorArray([dark, clear, clear, dark]))
