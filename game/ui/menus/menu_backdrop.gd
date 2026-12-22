## MenuBackdrop - the shared atmosphere behind the title, login, lobby and
## character-creation screens.
##
## Those screens used one flat ColorRect each, so the panel, cards and buttons
## floated on a dead fill. This draws a soft vertical gradient, two low-alpha
## accent glows and a faint grid from the one palette -- and, when a screen
## assigns `key_art` (the concept key art cut by scripts/gen_concept_art.py),
## it paints that picture cover-fitted underneath a palette veil so the logo,
## panel and buttons keep their contrast. No shader, and every colour still
## comes from UIStyles.COLORS.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")

const GRID_STEP: float = 72.0
static var _glow_cache: Dictionary = {}

## Concept key art behind the wash (art-direction.md sec. 9). Null keeps the
## painted-only look. `art_veil` is the darkness laid over the picture (0..1)
## and `art_focus` (0..1) picks which part survives the cover crop.
@export var key_art: Texture2D = null
@export_range(0.0, 1.0, 0.05) var art_veil: float = 0.5
@export var art_focus: Vector2 = Vector2(0.5, 0.5)

var _art: Texture2D = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if key_art != null:
		_art = key_art
	resized.connect(queue_redraw)

## Code-built backdrops (LoadingUI) name their art by path.
func set_key_art(path: String, veil: float = -1.0, focus: Vector2 = Vector2(0.5, 0.5)) -> void:
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var tex := load(path) as Texture2D
	if tex == null:
		return
	_art = tex
	if veil >= 0.0:
		art_veil = veil
	art_focus = focus
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var colors: Dictionary = UIStyles.COLORS
	if _art != null:
		_paint_art(w, h)
		# One even veil keeps the picture from fighting the UI, then the same
		# two accent pools and edge vignette the drawn wash carries.
		var veil: Color = colors.background_dark
		veil.a = clampf(art_veil, 0.0, 1.0)
		draw_rect(Rect2(0.0, 0.0, w, h), veil, true)
		_glow(Vector2(w * 0.80, h * 0.06), maxf(w, h) * 0.58, colors.accent_gold, 0.08)
		_glow(Vector2(w * 0.10, h * 0.96), maxf(w, h) * 0.64, colors.accent_green, 0.09)
		_vignette(w, h, colors.background_dark)
		return
	var top: Color = colors.background_dark
	var low: Color = (colors.background as Color).lerp(colors.accent_green_deep as Color, 0.22)
	# Vertical wash: near-black at the top, a soft green breath at the base.
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([top, top, low, low])
	)
	# Two quiet pools of light: warm gold high on the right, green low on the left.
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

## Cover-fit the key art: crop the source (never stretch) so the picture fills
## the rect and `art_focus` decides what falls outside the crop.
func _paint_art(w: float, h: float) -> void:
	var tex_size := _art.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var img_aspect: float = tex_size.x / tex_size.y
	var frame_aspect: float = w / h
	var src := Rect2(Vector2.ZERO, tex_size)
	if img_aspect > frame_aspect:
		var src_w: float = tex_size.y * frame_aspect
		src = Rect2((tex_size.x - src_w) * clampf(art_focus.x, 0.0, 1.0), 0.0, src_w, tex_size.y)
	else:
		var src_h: float = tex_size.x / frame_aspect
		src = Rect2(0.0, (tex_size.y - src_h) * clampf(art_focus.y, 0.0, 1.0), tex_size.x, src_h)
	draw_texture_rect_region(_art, Rect2(0.0, 0.0, w, h), src)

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
