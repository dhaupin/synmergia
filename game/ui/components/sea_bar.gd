## SeaBar - the sea-state chip (S14.7.3, the swim book's HUD leg).
##
## Sits under HudLayer (name: SeaBar) next to HordeBar/StormBar: while
## the local body is WET (globe_player's _sea_wet book) it tells the
## truth about the water that body is obeying -- the band (SURFACE
## SWIM / SUBMERGED / SQUEEZE / CRUSH), the BREATH bar (seconds left of
## the capacity the breather declares), the deposit pool (the depth
## tax the sea is accruing), and a DROWNING flash when the breath hits
## zero. Dry bodies never see it (the bar hides itself).
##
## Wire-only: polls the local body's swim book every 0.15 s (a
## published-numbers read, the same posture the HUD keeps for the
## wallet), so tests can drive it bare with update_from_body().
## ASCII copy only; the DAMAGE is the body's own law -- this only
## tells the truth about it.
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")

const POLL_S: float = 0.15
const SEA_W: float = 300.0
const SEA_H: float = 88.0
## The storm chip (360x64) sits at y 192..256 in the same centre-top column,
## so the breath chip starts one gap (8) under it. Both widgets used to share
## y 192 and the sea chip painted straight over the storm phase chip whenever
## a swimmer was caught in a royale fog wall.
const STORM_CLEAR_Y: float = 264.0
## Palette keys for the three inks, never raw Color(...) literals.
const INK_BAND: String = "info"
const INK_DROWN: String = "error"
const INK_BREATH: String = "text_primary"
const INK_PRESSURE: String = "warning"

var _title_label: Label
var _band_label: Label
var _breath_bar: ProgressBar
var _breath_label: Label
var _pressure_label: Label

var _drown_flash: bool = false

func _ready() -> void:
	_setup_ui()
	_setup_accessibility()
	visible = false
	# The heartbeat is a Timer, not a per-frame _process: a dry body (the
	# common case) used to run a 60 Hz poll for a book that changes a few
	# times a second. The Timer wakes at the same POLL_S cadence and calls
	# the same poll law.
	var poll_timer := Timer.new()
	poll_timer.name = "SeaBarPoll"
	poll_timer.wait_time = POLL_S
	poll_timer.one_shot = false
	poll_timer.timeout.connect(_poll)
	add_child(poll_timer)
	poll_timer.start()

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Sea state", "Your breath, depth band and pressure while swimming.")

func _set_ink(label: Label, key: String) -> void:
	if label != null and is_instance_valid(label):
		label.add_theme_color_override("font_color", UIStyles.COLORS[key])

## One spoken sentence for the wet state. The numbers a swimmer needs before
## the dark (band, seconds of breath, pressure) travel with the visible text.
func _spoken_state(band_name: String, drown: bool, pressure: float) -> String:
	var parts: Array = [_title_label.text, band_name]
	if drown:
		parts.append("Drowning - surface now")
	else:
		parts.append(_breath_label.text)
	if pressure > 0.05:
		parts.append("Pressure %.1f" % pressure)
	return ". ".join(parts)

## ---------------------------------------------------------------------------
## Driving
## ---------------------------------------------------------------------------

## The local body's own numbers (globe_player's swim book); slot in a
## bare body variant for tests/helpers. body null == dry.
## THE DUCK READ: Object.get() is one-arg, so the two-arg dictionary
## form is out for body properties -- this helper answers "is it in
## the book, and what", once, for every read below.
func _v_s(body: Node, prop: String, default_v: Variant = null) -> Variant:
	if prop in body:
		return body.get(prop)
	return default_v


func update_from_body(body: Node) -> void:
	if _title_label == null:
		return
	if body == null or not is_instance_valid(body) or not bool(_v_s(body, "_sea_wet", false)):
		visible = false
		set("accessibility_name", "Sea state")
		return
	var band: int = int(_v_s(body, "_sea_band", 0))
	var names: Array = ["DRY", "WADING", "SUBMERGED", "SQUEEZE", "CRUSH"]
	var band_name: String = str(names[mini(band, names.size() - 1)])
	if band == 2 and float(_v_s(body, "_sea_depth", 99.0)) <= 2.2:
		band_name = "SURFACE SWIM"  # the top-meter breath law (the hand at the surface)
	_title_label.text = "THE SEA HOLDS YOU"
	_band_label.text = band_name
	_set_ink(_band_label, INK_BAND)
	var bmax: float = maxf(float(_v_s(body, "_sea_breath_max", 45.0)), 1.0)
	var breath_s: float = maxf(float(_v_s(body, "_sea_breath_s", 0.0)), 0.0)
	var br: float = clampf(breath_s / bmax, 0.0, 1.0)
	_breath_bar.max_value = 1.0
	_breath_bar.value = br
	_breath_label.text = "Breath %d:%02d" % [int(breath_s) / 60, int(breath_s) % 60]
	_drown_flash = float(_v_s(body, "_sea_drowning_s", 0.0)) > 0.0
	if _drown_flash:
		_breath_label.text = "DROWNING - surface now"
		_set_ink(_breath_label, INK_DROWN)
	else:
		_set_ink(_breath_label, INK_BREATH)
	var pres: float = float(_v_s(body, "_sea_pressure", 0.0))
	if pres > 0.05:
		_pressure_label.text = "Pressure %.1f" % pres
		_set_ink(_pressure_label, INK_PRESSURE)
	else:
		_pressure_label.text = ""
	set("accessibility_name", _spoken_state(band_name, _drown_flash, pres))
	visible = true

## -------------------------------------------------------------
## Poll heartbeat: read the local body's book on the timer.
## -------------------------------------------------------------

func _poll() -> void:
	var pm = Engine.get_main_loop().root.get_node_or_null(NodePath("PlayerManager")) \
		if Engine.get_main_loop() is SceneTree else null
	if pm == null:
		visible = false
		return
	var body = pm.get("local_player")
	update_from_body(body if body != null and is_instance_valid(body) else null)

## ---------------------------------------------------------------------------
## UI (the StormBar dialect: PanelContainer core + labels + bar)
## ---------------------------------------------------------------------------

func _setup_ui() -> void:
	# THE SEAM: the centre-top column, one gap UNDER the storm chip -- a
	# swimmer looks at their breath, not the weather, and the two chips must
	# never share a pixel.
	# Anchors carry the centring: offsets are written against the anchor, so
	# the chip is centred at ANY canvas width (a raw `position` after the
	# preset put it at x -150, half off a 1280 canvas, in a bare frame).
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	custom_minimum_size = Vector2(SEA_W, SEA_H)
	offset_left = -SEA_W * 0.5
	offset_right = SEA_W * 0.5
	offset_top = STORM_CLEAR_Y
	offset_bottom = STORM_CLEAR_Y + SEA_H

	# Plate: the one panel factory, caption padding so the rows fit the 88 px
	# chip (the theme's default PanelContainer padding overflowed it).
	var panel := PanelContainer.new()
	panel.name = "Plate"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.info, 1, "md", "sm"))
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.name = "SeaTitle"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	vbox.add_child(_title_label)

	_band_label = Label.new()
	_band_label.name = "BandLabel"
	_band_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_band_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	vbox.add_child(_band_label)

	_breath_bar = ProgressBar.new()
	_breath_bar.name = "BreathBar"
	_breath_bar.min_value = 0.0
	_breath_bar.max_value = 1.0
	_breath_bar.show_percentage = false
	_breath_bar.custom_minimum_size.y = float(UIStyles.space("sm") + UIStyles.space("xs"))
	vbox.add_child(_breath_bar)
	UIStyles.apply_bar_styles(_breath_bar, UIStyles.COLORS.info)

	_breath_label = Label.new()
	_breath_label.name = "BreathLabel"
	_breath_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_breath_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	vbox.add_child(_breath_label)

	_pressure_label = Label.new()
	_pressure_label.name = "PressureLabel"
	_pressure_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pressure_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	vbox.add_child(_pressure_label)
