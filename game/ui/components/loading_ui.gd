## LoadingUI - the unified loading overlay.
##
## A full-screen atmosphere with one centered brand lockup: the star emblem
## inside a fine gold ring, a quiet kicker, the status line, and a slim
## indeterminate shimmer (or the real progress bar when a caller reports
## progress). The old screen was a flat dark rectangle with four coloured
## cards spinning in the middle; it read as a prototype, not the first frame
## of the game. Every colour still comes from `UIStyles.COLORS`, the backdrop
## is the same painted atmosphere as the menus, and reduce-motion keeps every
## loop still.
##
## Two owners:
##  - BootLoadingLayer (GameManager's root CanvasLayer 100): survives
##    scene swaps -- this is the one that covers menu -> world.
##  - hud_layer.tscn embeds a second LoadingUI for in-game states; the
##    static `instance` clobber risk is handled by _exit_tree.
##
## The overlay is built over UIPanel's Panel path for compatibility, but the
## visible surface is the full-rect backdrop and its centered stack.
extends "res://ui/components/ui_panel.gd"
class_name LoadingUI

const MenuBackdropScript = preload("res://ui/menus/menu_backdrop.gd")


## Loading states
enum LoadingState { IDLE, LOADING, PROGRESS, SUCCESS, ERROR }

## Singleton
static var instance: LoadingUI

## State
var _current_state: LoadingState = LoadingState.IDLE
var _progress: float = 0.0
var _status_text: String = ""
var _sub_text: String = ""

## Components
var _backdrop: ColorRect
var _atmosphere: Control
var _panel: PanelContainer
var _icon_container: Control
var _spinner: Control
var _progress_bar: ProgressBar
var _shimmer: Control
var _status_label: Label
var _sub_label: Label
var _kicker: Label
var _footer: Label
## The percent readout beside the progress bar. PROGRESS used to draw a bar
## with `show_percentage = false` and no number anywhere, so a long load never
## said how far along it was (round 125).
var _percent_label: Label
## The progress bar itself, named for a screen reader (`Loading progress`).
const LOCKUP_W: float = 440.0
const BAR_W: float = 320.0
const RETRY_MIN_H: float = 48.0

## Animation
var _spinner_rotation: float = 0.0
var _shimmer_phase: float = 0.0

## Failure: a load that could not complete says so and offers the way out.
var _retry_box: HBoxContainer
var _retry_button: Button
var _retry_callable: Callable
var _last_announced: String = ""
## The state whose ink the status line was last painted in: a repeated
## `_update_display` for the same state writes nothing.
var _display_ink_state: int = -1


func _ready() -> void:
	super._ready()
	instance = self
	_setup_ui()
	_fit_lockup()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	hide()
	visible = false
	set_process(false)


## The static `instance` points into whatever scene owns this HUD node.
## When that scene is freed (change_scene_to_file defers the free), a
## stale pointer survives and the next hide_loading() call segfaults the
## engine -- the PLAYING -> MAIN_MENU crash. Null it on tree exit.
func _exit_tree() -> void:
	if instance == self:
		instance = null


func _setup_ui() -> void:
	# STRAY PANEL KILL: the boot overlay is built with LUI.new() straight on
	# the CanvasLayer, so no scene provides a "Panel" -- UIPanel._ready's
	# safety net auto-built its standard centered 400x500 PanelContainer on
	# top of the backdrop. The overlay is ONLY the full-rect atmosphere +
	# centered stack; any auto panel dies here.
	var stray := get_node_or_null("Panel")
	if stray != null:
		stray.queue_free()

	# Full-rect root: assign anchors AND zero offsets explicitly. On the boot
	# path the node has no Control parent and its rect is 0x0; a bare preset
	# would freeze minus-viewport offsets and collapse the overlay to the
	# top-left corner. grow both so viewport changes track.
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_STOP

	# The same painted atmosphere as the title, login, lobby and creation
	# screens: vertical wash, gold/green pools, survey grid, edge vignette.
	_atmosphere = MenuBackdropScript.new()
	_atmosphere.name = "Atmosphere"
	_atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Key art behind the ring lockup: the Gateway chamber is the activation
	# verb a load is waiting on. The navy Backdrop veil below adds to this one.
	_atmosphere.set_key_art("res://ui/textures/menus/keyart_gateway.webp", 0.30)
	add_child(_atmosphere)
	_atmosphere.anchor_left = 0.0
	_atmosphere.anchor_top = 0.0
	_atmosphere.anchor_right = 1.0
	_atmosphere.anchor_bottom = 1.0
	_atmosphere.offset_left = 0.0
	_atmosphere.offset_top = 0.0
	_atmosphere.offset_right = 0.0
	_atmosphere.offset_bottom = 0.0

	# A quiet navy veil over the atmosphere so the lockup owns the middle.
	# The probe looks up `Backdrop` as a ColorRect, so it stays a ColorRect.
	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	var veil: Color = UIStyles.COLORS.background_dark
	veil.a = 0.38
	_backdrop.color = veil
	_size_backdrop()
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	# Soft warm halo behind the emblem; no second bright source, just focus.
	var halo := TextureRect.new()
	halo.name = "Halo"
	halo.texture = _make_halo(UIStyles.COLORS.accent_gold, 0.10)
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.stretch_mode = TextureRect.STRETCH_SCALE
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	halo.anchor_left = 0.5
	halo.anchor_top = 0.5
	halo.anchor_right = 0.5
	halo.anchor_bottom = 0.5
	halo.offset_left = -360.0
	halo.offset_top = -360.0
	halo.offset_right = 360.0
	halo.offset_bottom = 360.0
	add_child(halo)

	# Centered stack: emblem/ring, kicker, status, sub, track, retry.
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var stack := VBoxContainer.new()
	stack.name = "Stack"
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", UIStyles.space("sm"))
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(stack)

	_build_emblem(stack)
	_build_status(stack)
	_build_track(stack)
	_build_footer()
	UIStyles.apply_accessibility(self, "Loading",
		"The game is loading. The status line says what is happening and the retry button appears if it fails.")


## Fit the lockup and the progress track to the live canvas. The fixed 440 px
## block overflowed a narrow phone canvas, and the retry button kept its boot
## height after the window grew back to 1280x720.
func _on_viewport_size_changed() -> void:
	_fit_lockup()


func _fit_lockup(canvas: Vector2 = Vector2.ZERO) -> void:
	if not is_inside_tree() and canvas == Vector2.ZERO:
		return
	var vp_size: Vector2 = canvas if canvas.x >= 1.0 and canvas.y >= 1.0 else get_viewport_rect().size
	if vp_size.x < 1.0 or vp_size.y < 1.0:
		return
	var pad: float = float(UIStyles.space("xl")) * 2.0
	var w: float = clampf(vp_size.x - pad, 200.0, LOCKUP_W)
	if _kicker != null:
		_kicker.custom_minimum_size.x = w
	if _status_label != null:
		_status_label.custom_minimum_size.x = w
	if _sub_label != null:
		_sub_label.custom_minimum_size.x = w
	var bar_w: float = clampf(w - 2.0 * float(UIStyles.space("sm")), 140.0, BAR_W)
	if _shimmer != null:
		_shimmer.custom_minimum_size.x = bar_w
	if _progress_bar != null:
		_progress_bar.custom_minimum_size.x = bar_w
	if _percent_label != null:
		_percent_label.custom_minimum_size.x = bar_w
	if _retry_button != null:
		_retry_button.custom_minimum_size.y = maxf(RETRY_MIN_H, UIStyles.tap_floor())
	if _footer != null:
		_footer.offset_left = -w * 0.5
		_footer.offset_right = w * 0.5


func _size_backdrop() -> void:
	if _backdrop == null:
		return
	_backdrop.anchor_left = 0.0
	_backdrop.anchor_top = 0.0
	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0
	_backdrop.offset_left = 0.0
	_backdrop.offset_top = 0.0
	_backdrop.offset_right = 0.0
	_backdrop.offset_bottom = 0.0
	_backdrop.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_backdrop.grow_vertical = Control.GROW_DIRECTION_BOTH


## The star emblem sits inside a fine ring. The ring is drawn by `_spinner`,
## which is the node `_process` rotates; the emblem itself stays upright.
func _build_emblem(stack: VBoxContainer) -> void:
	_icon_container = Control.new()
	_icon_container.name = "Icon"
	_icon_container.custom_minimum_size = Vector2(124, 124)
	_icon_container.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_icon_container)

	_spinner = Control.new()
	_spinner.name = "Spinner"
	_spinner.custom_minimum_size = Vector2(124, 124)
	_spinner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spinner.anchor_left = 0.0
	_spinner.anchor_top = 0.0
	_spinner.anchor_right = 1.0
	_spinner.anchor_bottom = 1.0
	_spinner.offset_left = 0.0
	_spinner.offset_top = 0.0
	_spinner.offset_right = 0.0
	_spinner.offset_bottom = 0.0
	_spinner.draw.connect(_paint_spinner)
	_spinner.resized.connect(_on_spinner_resized)
	_icon_container.add_child(_spinner)
	_on_spinner_resized()

	var BrandScript = load("res://core/utils/branding.gd")
	var emblem: Texture2D = null
	if BrandScript != null:
		emblem = BrandScript.emblem()
		if emblem == null:
			emblem = BrandScript.emblem_small()
	if emblem != null:
		var emblem_rect := TextureRect.new()
		emblem_rect.name = "Emblem"
		emblem_rect.texture = emblem
		emblem_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		emblem_rect.anchor_left = 0.5
		emblem_rect.anchor_top = 0.5
		emblem_rect.anchor_right = 0.5
		emblem_rect.anchor_bottom = 0.5
		emblem_rect.offset_left = -39.0
		emblem_rect.offset_top = -39.0
		emblem_rect.offset_right = 39.0
		emblem_rect.offset_bottom = 39.0
		emblem_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_container.add_child(emblem_rect)
	else:
		# Partial brand pack: a quiet initial keeps the lockup intact.
		var fallback := Label.new()
		fallback.name = "EmblemFallback"
		fallback.text = "S"
		fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fallback.add_theme_font_size_override("font_size", UIStyles.font_rung("display"))
		fallback.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
		fallback.anchor_left = 0.0
		fallback.anchor_top = 0.0
		fallback.anchor_right = 1.0
		fallback.anchor_bottom = 1.0
		fallback.offset_left = 0.0
		fallback.offset_top = 0.0
		fallback.offset_right = 0.0
		fallback.offset_bottom = 0.0
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_container.add_child(fallback)


func _on_spinner_resized() -> void:
	if _spinner == null:
		return
	_spinner.pivot_offset = _spinner.size * 0.5
	_spinner.queue_redraw()


func _build_status(stack: VBoxContainer) -> void:
	_kicker = Label.new()
	_kicker.name = "Kicker"
	_kicker.text = "S Y N M E R G I A"
	_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kicker.custom_minimum_size.x = 440.0
	_kicker.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_kicker.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_kicker.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	_kicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_kicker)

	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.text = "Loading..."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.x = 440.0
	_status_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("display"))
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_status_label)

	_sub_label = Label.new()
	_sub_label.name = "SubStatus"
	_sub_label.text = ""
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_label.custom_minimum_size.x = 440.0
	_sub_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_sub_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_sub_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_sub_label)


func _build_track(stack: VBoxContainer) -> void:
	# Indeterminate shimmer: the loading screen is alive even when no caller
	# reports real progress. It is a line, not a spinner row; reduce-motion
	# leaves the highlight parked in the middle.
	_shimmer = Control.new()
	_shimmer.name = "Shimmer"
	_shimmer.custom_minimum_size = Vector2(320, 8)
	_shimmer.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_shimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shimmer.draw.connect(_paint_shimmer)
	_shimmer.visible = false
	stack.add_child(_shimmer)

	_progress_bar = ProgressBar.new()
	_progress_bar.name = "ProgressBar"
	_progress_bar.min_value = 0
	_progress_bar.max_value = 100
	_progress_bar.value = 0
	_progress_bar.custom_minimum_size = Vector2(320, 10)
	_progress_bar.show_percentage = false
	UIStyles.apply_pool_bar(_progress_bar, UIStyles.COLORS.accent_gold)
	UIStyles.apply_accessibility(_progress_bar, "Loading progress",
		"How much of the load is complete.", Control.FOCUS_NONE)
	_progress_bar.visible = false
	_progress_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(_progress_bar)

	# The number the bar draws but never said: PROGRESS used to show a bar with
	# no percentage anywhere on screen.
	_percent_label = Label.new()
	_percent_label.name = "Percent"
	_percent_label.text = ""
	_percent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_percent_label.custom_minimum_size.x = 320.0
	_percent_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_percent_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_percent_label.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	_percent_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_percent_label.visible = false
	UIStyles.apply_accessibility(_percent_label, "Loading progress",
		"Percent of the load that is complete.", Control.FOCUS_NONE)
	stack.add_child(_percent_label)

	# The way out of a failed load. Hidden unless show_error() arms it: an error
	# screen with no action is a dead end, and the only thing worse than a dead
	# end is one that appears on a successful load.
	_retry_box = HBoxContainer.new()
	_retry_box.name = "RetryRow"
	_retry_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_retry_box.visible = false
	stack.add_child(_retry_box)
	_retry_button = Button.new()
	_retry_button.name = "Retry"
	_retry_button.text = "Try again"
	_retry_button.theme_type_variation = "PrimaryButton"
	_retry_button.custom_minimum_size = Vector2(180, 48)
	UIStyles.apply_accessibility(_retry_button, "Try loading again")
	_retry_button.pressed.connect(_on_retry_pressed)
	_retry_box.add_child(_retry_button)


func _build_footer() -> void:
	_footer = Label.new()
	_footer.name = "Footer"
	_footer.text = "PLEASE WAIT"
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer.anchor_left = 0.5
	_footer.anchor_right = 0.5
	_footer.anchor_top = 1.0
	_footer.anchor_bottom = 1.0
	_footer.offset_left = -220.0
	_footer.offset_right = 220.0
	_footer.offset_top = -40.0
	_footer.offset_bottom = -18.0
	_footer.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_footer.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_footer)


## A soft radial wash built from one palette tint; no asset and no shader.
func _make_halo(tint: Color, alpha: float) -> GradientTexture2D:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	ramp.colors = PackedColorArray([
		Color(tint.r, tint.g, tint.b, alpha),
		Color(tint.r, tint.g, tint.b, alpha * 0.36),
		Color(tint.r, tint.g, tint.b, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = ramp
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	return tex


## The ring around the emblem. The node itself is rotated by `_process`; this
## paints a quiet track, a bright crescent and a head dot. Error/success tint
## the ring to match the status line and stop the rotation.
func _paint_spinner() -> void:
	if _spinner == null:
		return
	var s: Vector2 = _spinner.size
	if s.x <= 0.0 or s.y <= 0.0:
		s = _spinner.custom_minimum_size
	var c: Vector2 = s * 0.5
	var rad: float = minf(s.x, s.y) * 0.5 - 8.0
	var colors: Dictionary = UIStyles.COLORS
	var ring_col: Color = colors.accent_gold
	var sweep: float = PI * 1.15
	if _current_state == LoadingState.ERROR:
		ring_col = colors.error
		sweep = PI * 0.72
	elif _current_state == LoadingState.SUCCESS:
		ring_col = colors.success
		sweep = TAU - 0.02

	# Dark plate under the star so the emblem has its own ground.
	var plate: Color = colors.background
	plate.a = 0.62
	_spinner.draw_circle(c, rad - 13.0, plate)

	var track: Color = colors.border
	track.a = 0.34
	_spinner.draw_arc(c, rad, 0.0, TAU, 64, track, 2.0, true)
	var inner: Color = colors.border
	inner.a = 0.14
	_spinner.draw_arc(c, rad - 9.0, 0.0, TAU, 48, inner, 1.0, true)

	var start: float = -PI * 0.5
	_spinner.draw_arc(c, rad, start, start + sweep, 48, ring_col, 3.0, true)
	var head: Color = ring_col.lightened(0.38)
	head.a = 0.92
	_spinner.draw_arc(c, rad, start + sweep * 0.62, start + sweep, 24, head, 3.0, true)
	if _current_state != LoadingState.SUCCESS:
		var tip: Vector2 = c + Vector2(cos(start), sin(start)) * rad
		_spinner.draw_circle(tip, 3.4, ring_col)

	# Four quiet ticks outside the track give the orbit a measured scale.
	var tick: Color = colors.border
	tick.a = 0.55
	for i in range(4):
		var a: float = TAU * float(i) / 4.0
		var d := Vector2(cos(a), sin(a))
		_spinner.draw_line(c + d * (rad + 5.0), c + d * (rad + 9.0), tick, 1.5, true)


func _paint_shimmer() -> void:
	if _shimmer == null:
		return
	var w: float = _shimmer.size.x
	if w <= 0.0:
		w = _shimmer.custom_minimum_size.x
	var y: float = _shimmer.size.y * 0.5
	if y <= 0.0:
		y = _shimmer.custom_minimum_size.y * 0.5
	var colors: Dictionary = UIStyles.COLORS
	var track: Color = colors.border
	track.a = 0.30
	_shimmer.draw_line(Vector2(0.0, y), Vector2(w, y), track, 3.0, true)
	var seg: float = w * 0.30
	var x: float = 0.0
	if _current_state == LoadingState.LOADING or _current_state == LoadingState.PROGRESS:
		if not UIStyles.is_reduce_motion_enabled():
			x = fposmod(_shimmer_phase, 1.0) * (w + seg) - seg
		else:
			x = (w - seg) * 0.5
	else:
		x = -seg
	var a: float = clampf(x, 0.0, w)
	var b: float = clampf(x + seg, 0.0, w)
	if b > a:
		_shimmer.draw_line(Vector2(a, y), Vector2(b, y), colors.accent_gold, 3.0, true)
		_shimmer.draw_circle(Vector2(a, y), 1.5, colors.accent_gold)
		_shimmer.draw_circle(Vector2(b, y), 1.5, colors.accent_gold)


## Speak a state change. The overlay is modal and full-screen: a reader does
## not navigate to it, it is put over whatever the user was reading, so its
## name alone would never be announced.
func _announce(text: String, politeness: int, key: String) -> void:
	if text.strip_edges() == "" or text == _last_announced:
		return
	_last_announced = text
	var svc := get_node_or_null("/root/A11yService")
	if svc != null and svc.has_method("announce"):
		svc.announce(text, politeness, key)

func _on_retry_pressed() -> void:
	var retry := _retry_callable
	_retry_callable = Callable()
	hide_loading()
	if retry.is_valid():
		retry.call()


func _process(delta: float) -> void:
	if not visible:
		return

	# A spin is a LOOP, so the reduce-motion contract cannot "skip" it -- it
	# must never start. The ring, the bar and the status line carry the state
	# instead (they are shapes and text, which is what a reader and a
	# motion-sensitive player both get). The static ring still marks work.
	var reduce_motion: bool = UIStyles.is_reduce_motion_enabled()
	if (_current_state == LoadingState.LOADING or _current_state == LoadingState.PROGRESS) and not reduce_motion:
		_spinner_rotation += 220.0 * delta
		if _spinner:
			_spinner.rotation = deg_to_rad(_spinner_rotation)
		_shimmer_phase += delta * 0.55
		if _shimmer:
			_shimmer.queue_redraw()


## Paint the state only when a setter asks: the animation loop above never
## touches a label or a theme colour. It used to call this every frame, which
## re-wrote three theme overrides on the status label sixty times a second
## while a load was merely spinning.
func _update_display() -> void:
	if _progress_bar and not is_equal_approx(_progress_bar.value, _progress):
		_progress_bar.value = _progress

	if _status_label:
		if _status_label.text != _status_text:
			_status_label.text = _status_text
		if _display_ink_state != int(_current_state) and UIStyles:
			_display_ink_state = int(_current_state)
			if _current_state == LoadingState.ERROR:
				_status_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
			elif _current_state == LoadingState.SUCCESS:
				_status_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
			else:
				_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)

	if _sub_label and _sub_label.text != _sub_text:
		_sub_label.text = _sub_text

	if _percent_label:
		var show_pct: bool = _current_state == LoadingState.PROGRESS
		if _percent_label.visible != show_pct:
			_percent_label.visible = show_pct
		if show_pct:
			var pct_text := "%d%% complete" % int(round(_progress))
			if _percent_label.text != pct_text:
				_percent_label.text = pct_text
				UIStyles.apply_accessibility(_percent_label, pct_text,
					"Percent of the load that is complete.", Control.FOCUS_NONE)

	if _footer:
		var footer_text := "PLEASE WAIT"
		if _current_state == LoadingState.ERROR:
			footer_text = "LOAD FAILED"
		elif _current_state == LoadingState.SUCCESS:
			footer_text = "READY"
		if _footer.text != footer_text:
			_footer.text = footer_text

	if _spinner:
		_spinner.queue_redraw()
	if _shimmer:
		_shimmer.queue_redraw()


static func singleton() -> LoadingUI:
	return instance


func show_loading(message: String = "Loading...", sub_message: String = "") -> void:
	_current_state = LoadingState.LOADING
	_status_text = message
	_sub_text = sub_message
	_progress = 0.0
	_shimmer_phase = 0.0
	# Restore modal pointer blocking while genuinely visible (the
	# hide_loading counterpart of this is MOUSE_FILTER_IGNORE).
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _backdrop:
		_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP

	if _progress_bar:
		_progress_bar.visible = false
	if _shimmer:
		_shimmer.visible = true
		_shimmer.queue_redraw()
	if _spinner:
		_spinner.visible = true
	if _retry_box:
		_retry_box.visible = false
	_retry_callable = Callable()

	show()
	set_process(true)
	_update_display()
	_announce(message, UIStyles.LIVE_POLITE, "loading")


func show_progress(progress: float, message: String = "", sub_message: String = "") -> void:
	_current_state = LoadingState.PROGRESS
	_progress = clampf(progress, 0, 100)
	_status_text = message if not message.is_empty() else "Loading..."
	_sub_text = sub_message
	# Same modal guard as show_loading(): a progress call on its own must still
	# block the pointer and stop the shimmer.
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _backdrop:
		_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP

	if _progress_bar:
		_progress_bar.visible = true
	if _shimmer:
		_shimmer.visible = false
	if _spinner:
		_spinner.visible = true
	if _retry_box:
		_retry_box.visible = false
	_retry_callable = Callable()

	show()
	set_process(true)
	_update_display()
	# One key for the whole load: a progress line replaces the previous one
	# instead of queueing forty "Loading... 40%" announcements behind it.
	_announce(_status_text, UIStyles.LIVE_POLITE, "loading")


func show_success(message: String = "Complete!", sub_message: String = "") -> void:
	_current_state = LoadingState.SUCCESS
	_status_text = message
	_sub_text = sub_message
	if _progress_bar:
		_progress_bar.visible = false
	if _shimmer:
		_shimmer.visible = false
	if _spinner:
		_spinner.visible = true
	if _retry_box:
		_retry_box.visible = false
	_retry_callable = Callable()
	show()
	set_process(false)
	_update_display()
	_announce(message, UIStyles.LIVE_POLITE, "loading")


## A load that could not finish. This is the only way into the ERROR state --
## the enum and the red status colour existed with no door, so a failed
## transition fell through to whatever the old scene was.
func show_error(message: String = "Something went wrong.", retry: Callable = Callable()) -> void:
	_current_state = LoadingState.ERROR
	_status_text = message
	_sub_text = ""
	_retry_callable = retry
	_progress = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _backdrop:
		_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	if _progress_bar:
		_progress_bar.visible = false
	if _shimmer:
		_shimmer.visible = false
	if _spinner:
		_spinner.visible = true
	if _retry_box:
		_retry_box.visible = retry.is_valid()
	show()
	set_process(false)
	_update_display()
	# The retry is the only action an error screen offers: put keyboard focus
	# on it so Enter retries without hunting for the tab stop.
	if retry.is_valid() and _retry_button != null:
		_retry_button.call_deferred("grab_focus")
	# ASSERTIVE: the user's action was supposed to change the screen and did
	# not, so this interrupts rather than waits.
	_announce(message, UIStyles.LIVE_ASSERTIVE, "loading")


func hide_loading() -> void:
	_current_state = LoadingState.IDLE
	_retry_callable = Callable()
	if _retry_box:
		_retry_box.visible = false
	hide()
	set_process(false)
	# Also stop blocking the pointer: the full-rect backdrop is built
	# MOUSE_FILTER_STOP for genuine loading modal duty, but a hidden
	# control must never win pointer hit-tests -- a stale pick from an
	# invisible backdrop silently ate agent clicks aimed at HUD slots.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _backdrop:
		_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_status(message: String) -> void:
	_status_text = message
	_update_display()


func set_sub_status(message: String) -> void:
	_sub_text = message
	_update_display()


func set_progress(value: float) -> void:
	_progress = clampf(value, 0, 100)
	_update_display()


func is_loading() -> bool:
	return visible and (_current_state == LoadingState.LOADING or _current_state == LoadingState.PROGRESS)


func get_state() -> LoadingState:
	return _current_state
