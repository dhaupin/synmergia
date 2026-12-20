## UIStyles - Common styling constants and factory methods for Synmergia UI
extends RefCounted
class_name UIStyles

## ============================================================================
## COLOR PALETTE
## ============================================================================

const COLORS := {
	"background": Color(0.1, 0.1, 0.15, 0.98),
	"background_dark": Color(0.08, 0.08, 0.1, 0.98),
	# The veil behind a modal is NOT a palette colour: one authored alpha
	# (`UIThemeData.scrim_alpha`) serves every scrim, read through
	# `UIStyles.scrim()`.
	# 0.42/0.42/0.5, not 0.3/0.3/0.4: the R38 WCAG audit measured the old
	# border at 2.10:1 on the panel background -- below 1.4.11's 3.0 for
	# component boundaries. The brightened slate is 3.33:1.
	"border": Color(0.42, 0.42, 0.5),
	"border_highlight": Color(0.5, 0.4, 0.3),
	"text_primary": Color(1, 1, 1),
	"text_secondary": Color(0.7, 0.7, 0.7),
	# 0.55, not 0.5: the R38 WCAG audit measured 0.5 at 4.35:1 on the
	# panel background -- below AA 4.5. Disabled states carry actionable
	# hints ("no mana", "locked"), so their text must stay readable.
	"text_disabled": Color(0.55, 0.55, 0.55),
	"accent": Color(0.6, 0.4, 0.2),
	"accent_gold": Color(1, 0.8, 0.2),
	# Synmergia grass green: the primary CTA fill across the flow screens (Start,
	# Login, Play, Enter World). Darker and warmer than the old mint/emerald, so
	# a green CTA sits beside gold and red as a family instead of reading as
	# a default template button. The near-black CTA ink still clears WCAG AA.
	"accent_green": Color(0.32, 0.68, 0.20),
	"accent_green_dark": Color(0.24, 0.52, 0.14),
	"accent_green_deep": Color(0.13, 0.29, 0.08),
	"success": Color(0.2, 0.8, 0.3),
	"error": Color(1, 0.3, 0.3),
	"warning": Color(1, 0.8, 0.2),
	"info": Color(0.3, 0.6, 1),
	"online": Color(0.3, 0.9, 0.3),
	"offline": Color(0.4, 0.4, 0.4),
	"focus_border": Color(1, 0.84, 0, 1),  # #FFD700 gold for focus
	"focus_bg": Color(0.2, 0.18, 0.25, 0.95),
	# The shadow a label casts so it stays legible over a busy surface (a
	# map, a scene). Not `Color.BLACK`: it is black AT an alpha, and the
	# alpha is the token.
	"shadow": Color(0, 0, 0, 0.9),
	# Gold as TEXT (a value worth reading: a price, a chip, a loot beam),
	# distinct from `accent_gold`, which is chrome (a frame, a border).
	"text_gold": Color(1, 0.85, 0.4),
	# The orange for "read this before you click": a bind status, a warning
	# toast. `warning` is the yellow; this is the louder one.
	"caution": Color(1, 0.7, 0.2),
	# A control drawn as not the live one: the slot being dragged, a party
	# member out of range. A modulate, never a fill.
	"dim": Color(1, 1, 1, 0.5),
	# An icon slot with nothing in it yet (an empty action-bar cell).
	"spent": Color(1, 1, 1, 0.3),
	# A raised surface over the panel: the tooltip plate.
	"surface_raised": Color(0.15, 0.15, 0.2, 0.95),
	# Skill Academy: points you can still spend, the class's focal stat, and
	# the tier letter beside a stat row. Screen accents, but the same kind of
	# thing as `text_secondary` -- a colour a label is written in.
	"points_available": Color(0.3, 1.0, 0.5),
	"stat_focal": Color(0.8, 0.8, 1.0),
	"tier_label": Color(0.6, 0.6, 0.6),
	# Combat ink: one entry per damage school, read through `school_color()`.
	# `DamageNumbers` kept its own four-key table of raw literals, so every
	# school but physical/magical/true fell through to the physical red -- a
	# fireball, a frost nova and a poison tick drew the sword's colour.
	"school_physical": Color(1.0, 0.28, 0.25),
	"school_magical": Color(0.72, 0.5, 1.0),
	"school_fire": Color(1.0, 0.55, 0.12),
	"school_frost": Color(0.55, 0.85, 1.0),
	"school_lightning": Color(1.0, 0.92, 0.3),
	"school_poison": Color(0.55, 0.9, 0.25),
	"school_arcane": Color(1.0, 0.45, 0.9),
	"school_holy": Color(1.0, 0.97, 0.75),
	"school_shadow": Color(0.62, 0.55, 0.75),
	"school_true": Color(1, 1, 1),
	"school_nature": Color(0.45, 0.85, 0.55),
	"school_reflected": Color(0.85, 0.85, 0.85),
	# A blow a ward ate. The float carried a private literal until round 116;
	# the absorb lane gave `show_absorb()` its first caller, so the ink it draws
	# in is a palette entry like every other combat result.
	"absorb": Color(0.5, 0.8, 1.0),
	# Combat RESULT ink: a block, a parry, a dodge, a resist, a crit and a crit
	# heal. These five were the last raw `Color()` literals in
	# `damage_numbers.gd` (`miss_color`'s private table plus the crit hue and the
	# crit-heal white), the same drift the school inks had.
	"result_block": Color(0.5, 0.7, 1.0),
	"result_parry": Color(1.0, 0.8, 0.3),
	"result_dodge": Color(0.3, 1.0, 0.5),
	"result_resist": Color(0.7, 0.5, 1.0),
	"crit": Color(1.0, 0.62, 0.1),
	"crit_heal": Color(1.0, 1.0, 0.5),
}

## High Contrast Mode colors (WCAG 4.5:1 compliant)
const HIGH_CONTRAST_COLORS := {
	"background": Color(0.1, 0.1, 0.1, 1),        # #1A1A1A
	"background_dark": Color(0.05, 0.05, 0.05, 1),
	"border": Color(1, 1, 1, 1),                   # Pure white borders
	"border_highlight": Color(1, 1, 0, 1),         # Yellow highlight
	"text_primary": Color(1, 1, 1, 1),             # Pure white text
	"text_secondary": Color(1, 1, 0.8, 1),         # Bright yellow-white
	"text_disabled": Color(0.7, 0.7, 0.7, 1),
	"accent": Color(1, 1, 0, 1),                   # Yellow accent
	"accent_gold": Color(1, 1, 0, 1),              # Yellow gold
	"success": Color(0, 1, 0, 1),                  # Bright green
	"error": Color(1, 0.3, 0.3, 1),
	"warning": Color(1, 1, 0, 1),                  # Yellow warning
	"info": Color(0, 0.8, 1, 1),                   # Bright cyan
	"online": Color(0, 1, 0, 1),
	"offline": Color(0.7, 0.7, 0.7, 1),
	"focus_border": Color(1, 1, 0, 1),             # Yellow focus
	"focus_bg": Color.BLACK,
}

const GameTier = preload("res://core/schemas/game_tier.gd")
const StatId = preload("res://core/schemas/stat_id.gd")

## Tier colours are THE canonical GameTier palette, keyed by rung name.
const RARITY_COLORS := GameTier.COLORS

## Text/label colors (reusable across UI)

## ============================================================================
## UI VOCABULARY -- the words a pane shows, authored once
## ============================================================================

## THE EMPTY WORD. One pane's word for "this slot holds nothing" is every
## pane's word: the character sheet's Titles tab said `[Empty]` while the
## standalone Titles pane said `[None]` for the same absence, so a player had
## to learn two words for one state. Every pane reads this const now -- a
## literal `"[None]"` or `"[Empty]"` in a pane is the defect this closes.
const EMPTY_TEXT: String = "[Empty]"

## The name a title preview is composed onto. Both title surfaces preview the
## SAME composition (prefix + name + suffix) and used to pass different bases:
## `"YourName"` in the standalone Titles pane, `"PlayerName"` in the sheet.
const PREVIEW_BASE_NAME: String = "PlayerName"

## THE TITLE COLOUR IS A PALETTE CHOICE, NOT A PRIVATE TABLE.
## `title_ui.gd` carried eight `Color()` literals of its own and the character
## sheet offered a free `ColorPickerButton` instead, so one setting had two
## rules and neither ever reached the world: the picker repainted the pane,
## was lost on reopen, and `TitleService` had no field for it. A title colour
## is a palette KEY now -- one palette answers for the pane, the sheet and the
## nameplate, and a key that is not in `COLORS` falls back instead of throwing
## (a missing palette key is a runtime error, so readers never index blindly).
const TITLE_COLOR_KEYS: Array[String] = [
	"text_secondary",
	"text_gold",
	"caution",
	"info",
	"stat_focal",
	"accent_green",
	"focus_border",
	"error",
]
## "" (no choice made) and every unknown key read this: the shipped player ink.
const TITLE_COLOR_DEFAULT: String = "text_primary"

## The one reader of a title colour key. Never index `COLORS` with a key that
## came from a saved account: use this.
static func title_color(key: String) -> Color:
	if key == "":
		return COLORS[TITLE_COLOR_DEFAULT]
	return COLORS.get(key, COLORS[TITLE_COLOR_DEFAULT])

## The one swatch row: both title surfaces offer the SAME choices in the SAME
## order, and a pick writes the key. A swatch is a colour chip, so its box is
## the shared factory with a rung radius and no padding; the selected key
## carries the focus border rather than a second stylebox.
## The row leads with DEFAULT: "" is a legal choice (the shipped player ink), and
## without a stop for it a player who once picked a colour could never go back.
## A FLOW, not a box row: at 800x450 nine 44-unit chips plus gaps are wider than
## the sheet's content column, and an HBox drew the last chips past the pane's
## edge (measured: the row ran to canvas 816 inside a 800-wide window). A flow
## wraps to the next line instead.
static func create_swatch_row(selected_key: String, on_pick: Callable) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.name = "ColorSwatches"
	row.add_theme_constant_override("separation", space("sm"))
	var keys: Array[String] = [""]
	keys.append_array(TITLE_COLOR_KEYS)
	for key in keys:
		var swatch := Button.new()
		swatch.name = swatch_name(key)
		swatch.custom_minimum_size = Vector2(44, 44)
		swatch.focus_mode = Control.FOCUS_ALL
		var border: Color = COLORS["focus_border"] if key == selected_key else COLORS["border"]
		var width: int = 2 if key == selected_key else 1
		var chip: StyleBoxFlat = create_panel_style(title_color(key), border, width, "sm", "none")
		# ui-button-exempt: a colour swatch is a filled chip from the shared
		# factory; its three states are the same chip (a chip does not hover).
		swatch.add_theme_stylebox_override("normal", chip)
		swatch.add_theme_stylebox_override("hover", chip)
		swatch.add_theme_stylebox_override("pressed", chip)
		swatch.add_theme_stylebox_override("focus", chip)
		swatch.set_meta("title_color_key", key)
		var words: String = "default" if key == "" else key.replace("_", " ")
		apply_accessibility(swatch, "Title colour: %s" % words,
			"Show your title in this colour", Control.FOCUS_ALL)
		swatch.tooltip_text = words
		swatch.pressed.connect(func() -> void:
			mark_swatch_row(row, key)
			if on_pick.is_valid():
				on_pick.call(key)
		)
		row.add_child(swatch)
	return row


## The node name of a swatch, so `mark_swatch_row` and the builder agree about
## the empty (default) key -- "Swatch_" alone would collide with nothing and
## miss everything.
static func swatch_name(key: String) -> StringName:
	return StringName("Swatch_%s" % ("default" if key == "" else key))


## A picked swatch must READ as picked without a rebuild: the border moves to
## the new key, so the row never shows a selection the service no longer holds.
static func mark_swatch_row(row: Container, key: String) -> void:
	if row == null:
		return
	for child in row.get_children():
		var swatch := child as Button
		if swatch == null:
			continue
		var picked: bool = swatch.name == swatch_name(key)
		var ink_key: String = str(swatch.get_meta("title_color_key", ""))
		var chip: StyleBoxFlat = create_panel_style(title_color(ink_key),
			COLORS["focus_border"] if picked else COLORS["border"],
			2 if picked else 1, "sm", "none")
		# ui-button-exempt: the same shared factory as the row's first paint.
		swatch.add_theme_stylebox_override("normal", chip)
		swatch.add_theme_stylebox_override("hover", chip)
		swatch.add_theme_stylebox_override("pressed", chip)
		swatch.add_theme_stylebox_override("focus", chip)

## ============================================================================
## DAMAGE SCHOOL INK -- one palette entry per school, and ONE reader
## ============================================================================

## The school a damage float is written in. `DamageNumbers` carried a private
## table (`SCHOOL_COLORS`) of raw `Color()` literals with four keys, so the
## other seven schools drew the physical red.
##
## The keys cover every spelling the content authors, not only the nine
## canonical `StatId.DAMAGE_SCHOOLS`: `true` (unresisted), `nature` (the DoT
## family's spelling) and `reflected` (`StatId.REFLECT_SCHOOL`, a blow sent
## back). `test_damage_school_ink` scans `res://data` for both spellings, so a
## new school in a `.tres` fails the gate instead of drawing an unknown ink.
const SCHOOL_COLOR_KEYS: Dictionary = {
	"physical": "school_physical",
	"magical": "school_magical",
	"fire": "school_fire",
	"frost": "school_frost",
	"lightning": "school_lightning",
	"poison": "school_poison",
	"arcane": "school_arcane",
	"holy": "school_holy",
	"shadow": "school_shadow",
	"true": "school_true",
	"nature": "school_nature",
	"reflected": "school_reflected",
}

## What a school with no ink draws. It is the muted ink, NOT the physical red:
## an unknown school must not claim a school it is not.
const SCHOOL_COLOR_UNKNOWN: String = "text_secondary"

## A hit with no authored school is a weapon hit. Every weapon's damage type
## defaults to physical (`Item.WeaponDamageType.PHYSICAL`).
const SCHOOL_DEFAULT: String = "physical"

## The ONE reader of a damage school's ink. An authored alias (`magic`,
## `phys`) resolves through `StatId.canonical_school` first, so the display and
## the resistance lane agree about which school a hit is.
static func school_color(school: String) -> Color:
	var key := StatId.canonical_school(school)
	if key == "":
		key = school.to_lower().strip_edges()
	if key == "":
		key = SCHOOL_DEFAULT
	var palette_key: String = str(SCHOOL_COLOR_KEYS.get(key, SCHOOL_COLOR_UNKNOWN))
	return COLORS.get(palette_key, COLORS[SCHOOL_COLOR_UNKNOWN])

## One palette entry per combat RESULT word -- the third lane of the float's
## ink, beside the damage schools and the ground/panel palette. `Miss` and an
## unknown word read the muted ink; `Immune` is the error red; a crit overrides
## whatever school or result it belongs to, because a crit must pop in a sea of
## numbers that all look alike.
const RESULT_COLOR_KEYS: Dictionary = {
	"miss": "text_secondary",
	"block": "result_block",
	"parry": "result_parry",
	"dodge": "result_dodge",
	"immune": "error",
	"resist": "result_resist",
	"absorb": "absorb",
	"crit": "crit",
	"heal_crit": "crit_heal",
}

## The ONE reader of a combat result's ink. An unknown word falls back to the
## muted ink, never to a result it is not (the school reader's rule).
static func result_color(word: String) -> Color:
	var key: String = str(RESULT_COLOR_KEYS.get(word.to_lower().strip_edges(), "text_secondary"))
	return COLORS.get(key, COLORS["text_secondary"])

## ============================================================================
## STYLE FACTORIES
## ============================================================================

## The one panel surface. Radius and padding are RUNGS, never pixels: a panel
## that wants a tighter box says "sm", it does not say 4. Padding was missing
## entirely until 2026-12-01, so every panel's content sat against its own
## border.
## A radius rung, plus the two SHAPES that are not a scale value: "none" is a
## square block (a slot, a row tint, a bar trough) and "round" is a pill or a
## circle (a map, a drag handle). Everything else is a token.
static func _radius_px(step: String) -> int:
	if step == "none":
		return 0
	if step == "round":
		return 999
	return _tokens().radius(step)

static func create_panel_style(bg_color: Color = COLORS.background,
		border_color: Color = COLORS.border,
		border_width: int = 2,
		radius_step: String = "lg",
		pad_step: String = "lg") -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(_radius_px(radius_step))
	style.set_content_margin_all(_tokens().space(pad_step))
	style.anti_aliasing = true
	style.corner_detail = 8
	# A floating panel reads as a solid object over the world, not a flat
	# rectangle. Radius `none` is a row tint / chip, which stays flush.
	if radius_step != "none":
		style.shadow_color = _shadow_ink(0.36)
		style.shadow_size = 6
		style.shadow_offset = Vector2(0.0, 2.0)
	return style

## A soft drop shadow from the one palette entry (`shadow`), at a chosen alpha.
static func _shadow_ink(alpha: float) -> Color:
	var ink: Color = COLORS.shadow
	ink.a = alpha
	return ink

## A filled block: no border, no padding. A map marker, a compass tick, a row
## tint, a bar trough drawn as a Panel rather than a ProgressBar. A panel is
## the wrong factory for these -- a dot with 16px of panel padding is a blob.
static func create_solid_style(color: Color, radius_step: String = "sm") -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(_radius_px(radius_step))
	style.anti_aliasing = true
	return style

## An outlined row: a transparent plate with a coloured border and NO shadow.
## A row that carries meaning by its hue (the effects bar's green buff / red
## debuff strip) draws a PanelContainer wearing this, because an HBoxContainer
## is not a Panel and never draws a stylebox at all.
static func create_outline_style(border_color: Color = COLORS.border,
		border_width: int = 1,
		radius_step: String = "sm",
		pad_step: String = "xs") -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = border_color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(_radius_px(radius_step))
	style.set_content_margin_all(_tokens().space(pad_step))
	style.anti_aliasing = true
	style.corner_detail = 8
	return style

## A HUD chip drawn ON TOP of the 3D world (a minimap toggle, a menu-bar stop,
## a tooltip action, a context row). It is not a themed Button: it needs a
## translucent surface so the world reads through, and an accent border so it
## is findable. One factory owns that shape; the alpha is authored once
## (`overlay_alpha`), the radius and padding are rungs.
static func create_overlay_button_style(accent: Color = COLORS.accent_gold,
		border_width: int = 1,
		radius_step: String = "sm",
		pad_step: String = "xs",
		high_contrast: bool = false) -> StyleBoxFlat:
	var palette := get_effective_colors(high_contrast)
	var style := StyleBoxFlat.new()
	var base: Color = palette.background_dark
	style.bg_color = Color(base.r, base.g, base.b, _tokens().overlay_alpha)
	style.border_color = accent
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(_radius_px(radius_step))
	style.set_content_margin_all(_tokens().space(pad_step))
	style.anti_aliasing = true
	style.corner_detail = 8
	style.shadow_color = _shadow_ink(0.4)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0.0, 2.0)
	return style

## Install the four states of an overlay chip in one call. `pressed_fill` is
## the accent itself, so a toggle reads as ON without a second stylebox.
## A switch, drawn from the palette and the SPACING RUNGS.
##
## Godot draws a CheckButton's state from theme ICONS, not from a stylebox: the
## `checked` / `unchecked` textures ARE the track and the knob. With no icon the
## control falls back to the engine's stock art, which at a settings row reads as
## a bare grey dot -- an accessibility switch that looks broken in its default
## (OFF) state, which is the state most of them ship in. One factory, one shape,
## four states, and no PNGs to keep in sync with the palette.
##
## The geometry is authored in RUNGS, never pixels: the track is `xl + sm` wide
## and `lg` tall, the knob is `md` across, so retuning the spacing record moves
## the switch with the type scale. Colours come from the palette (`accent_green`
## on, `border` off, `text_primary` / `text_secondary` for the knob).
static func make_toggle_icon(on: bool, enabled: bool = true, high_contrast: bool = false) -> ImageTexture:
	var data := _tokens()
	return _toggle_texture(data.space("xl") + data.space("sm"), data.space("lg"),
		data.space("md"), on, enabled, high_contrast)

## One texture per (size, state) shape; a theme build asks for six and a panel
## that recolours asks for the same six again, so they are built once.
static var _toggle_cache: Dictionary = {}

static func _toggle_texture(w: int, h: int, knob: int, on: bool, enabled: bool,
		high_contrast: bool) -> ImageTexture:
	var key := "%d/%d/%d/%s/%s/%s" % [w, h, knob, on, enabled, high_contrast]
	if _toggle_cache.has(key):
		return _toggle_cache[key]
	var cols := get_effective_colors(high_contrast)
	# OFF is the `border` grey, NOT a darkened one: the first attempt darkened it
	# 35% to look "quiet" and the track landed at ~1.9:1 on the panel, so the
	# rendered switch still read as a bare dot -- the exact defect being fixed.
	# `border` is the authored 3.33:1 component boundary. The knob inside it is
	# text_primary (white on grey, ~5:1); ON is the brand green with the dark
	# surface as its knob, so each knob clears 3:1 against its own track.
	var track: Color = cols["accent_green"] if on else cols["border"]
	var knob_col: Color = cols["background_dark"] if on else cols["text_primary"]
	if not enabled:
		track = track.darkened(0.45)
		knob_col = cols["text_disabled"]
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var radius := float(h) * 0.5
	var cx := float(h) * 0.5 if not on else float(w) - float(h) * 0.5
	var cy := float(h) * 0.5
	var kr := float(knob) * 0.5
	for y in h:
		for x in w:
			var px := float(x) + 0.5
			var py := float(y) + 0.5
			if _in_round_rect(px, py, 0.0, 0.0, float(w), float(h), radius):
				img.set_pixel(x, y, track)
			if Vector2(px - cx, py - cy).length() <= kr:
				img.set_pixel(x, y, knob_col)
	var tex := ImageTexture.create_from_image(img)
	_toggle_cache[key] = tex
	return tex

static func _in_round_rect(px: float, py: float, x0: float, y0: float, x1: float, y1: float,
		r: float) -> bool:
	var nx := clampf(px, x0 + r, x1 - r)
	var ny := clampf(py, y0 + r, y1 - r)
	return Vector2(px - nx, py - ny).length() <= r

## A slider's knob, drawn from the palette like the toggle. Godot draws an
## HSlider's knob from theme ICONS and its trough from the `slider` stylebox;
## with neither themed it fell back to the engine's stock grey rod and dot,
## which read as a disabled control (the Settings Max FPS row and the minimap
## zoom). One disc with a dark rim, cached per state like the toggle.
static func make_slider_grabber(state: String = "normal", high_contrast: bool = false) -> ImageTexture:
	var cols := get_effective_colors(high_contrast)
	var side: int = _tokens().space("md") + _tokens().space("xs")
	var fill: Color = cols["accent_gold"]
	if state == "highlight":
		fill = fill.lightened(0.25)
	elif state == "pressed":
		fill = cols["accent_green"]
	elif state == "disabled":
		fill = cols["text_disabled"]
	var rim: Color = cols["background_dark"]
	var key := "slider/%s/%s/%d" % [state, high_contrast, side]
	if _grabber_cache.has(key):
		return _grabber_cache[key]
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var c := float(side) * 0.5
	for y in side:
		for x in side:
			var d := Vector2(float(x) + 0.5 - c, float(y) + 0.5 - c).length()
			if d <= c - 0.5:
				img.set_pixel(x, y, rim if d > c - 2.5 else fill)
	var tex := ImageTexture.create_from_image(img)
	_grabber_cache[key] = tex
	return tex

static var _grabber_cache: Dictionary = {}

static func apply_overlay_button(btn: Button, accent: Color = COLORS.accent_gold,
		border_width: int = 1,
		radius_step: String = "sm",
		pad_step: String = "xs",
		high_contrast: bool = false) -> void:
	if btn == null:
		return
	var normal := create_overlay_button_style(accent, border_width, radius_step, pad_step, high_contrast)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(normal.bg_color.r, normal.bg_color.g, normal.bg_color.b,
			minf(1.0, normal.bg_color.a + 0.08))
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = accent.darkened(0.35)
	pressed.border_color = accent
	# A disabled chip must still read as a chip. Falling through to the stock
	# Button disabled box erased the border on a refused skill slot (its text
	# floated loose in the bar). Keep the same plate with a dimmed border.
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.border_color = get_effective_colors(high_contrast).border
	disabled.shadow_size = 0
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_stylebox_override("focus", create_focus_style(_tokens().radius(radius_step), high_contrast))

## A bar's shape lives in the theme (`ProgressBar` background/fill), so an
## unstyled bar is already consistent. A site calls this only to say what the
## bar MEANS: the fill colour, and (rarely) a trough that must not be the
## panel surface -- a toast's lifetime bar sits on the toast itself.
static func apply_bar_styles(bar: Range, fill_color: Color = COLORS.accent_green,
		trough_color: Color = Color.TRANSPARENT,
		radius_step: String = "sm") -> void:
	if bar == null:
		return
	var radius := _radius_px(radius_step)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(radius)
	bar.add_theme_stylebox_override("fill", fill)
	if trough_color.a > 0.0:
		var trough := StyleBoxFlat.new()
		trough.bg_color = trough_color
		trough.set_corner_radius_all(radius)
		bar.add_theme_stylebox_override("background", trough)

## A pool bar's trough is a TINT OF ITS OWN FILL mixed into the surface the bar
## is drawn on -- never a grey.
##
## Round 67's rendered frame measured the Experience row at 0 / 1000 as a flat
## grey slab: trough (48, 48, 57) over the (20, 20, 25) panel, i.e. 1.40:1 of
## luminance contrast and 0.04 of chroma, beside a red and a blue bar. An empty
## row therefore read as a DISABLED widget, not as a pool with nothing in it
## yet, and the three rows had no identity of their own.
##
## Round 77's rendered frame found the SECOND half of the same defect: the slot
## carried nearly the fill's own chroma (0.43 against the gold's 0.80) across
## the whole track, so a 0 / 1000 Experience row read as a FILLED bar of muted
## gold rather than as an empty slot. A slot is not a dim fill: it keeps the
## panel's weight and a whisper of the pool's hue, and the FILL is the one
## saturated thing on the row.
##
## The law is therefore two authored numbers: how much of the panel the slot
## keeps, and how far its chroma is tempered toward its own brightest channel.
## Measured over the six pool fills (error / info / accent_gold / success /
## accent_green / caution), slot-on-panel contrast 2.11 / 2.35 / 2.95 / 2.32 /
## 2.35 / 2.75, fill-on-slot 2.64 / 2.71 / 4.11 / 3.71 / 3.72 / 3.71, chroma
## 0.19 / 0.19 / 0.20 / 0.16 / 0.11 / 0.20. Every empty bar is a slot the eye
## can see, the fill stands at least 2.6:1 clear of it, and a part-filled bar
## still shows where its fill ends.
##
## This law started on the self frame and target_frame made it a second caller;
## that is the reuse signal, so it lives here and every pool bar calls it. A
## fourth trough of its own anywhere in `ui/` is drift.
const BAR_TROUGH_PANEL_MIX := 0.62
## How far the slot's chroma is tempered toward its own brightest channel. 0
## keeps the old "dim fill" look; 1 is a grey slab. 0.30 reads as a slot.
const BAR_TROUGH_TEMPER := 0.30

## `panel` is the colour the bar is DRAWN ON, read from the palette, not a
## literal. The default is the HUD's own surface.
static func bar_trough(fill: Color, panel: Color = COLORS.background_dark) -> Color:
	var slot := fill.lerp(panel, BAR_TROUGH_PANEL_MIX)
	var peak := maxf(maxf(slot.r, slot.g), slot.b)
	slot = slot.lerp(Color(peak, peak, peak, slot.a), BAR_TROUGH_TEMPER)
	return slot

## A pool bar in one call: the fill states what the bar MEANS, the trough is
## `bar_trough`. A site that passes a grey, or nothing, is the defect this closes.
static func apply_pool_bar(bar: Range, fill_color: Color,
		panel: Color = COLORS.background_dark, radius_step: String = "sm") -> void:
	apply_bar_styles(bar, fill_color, bar_trough(fill_color, panel), radius_step)

## A panel heading is the `TitleLabel` variation, which owns its size and
## colour. Clearing the overrides is the point: a panel that paints its own
## title is a second source for one heading.
static func apply_panel_title(label: Label) -> void:
	if label == null:
		return
	label.theme_type_variation = "TitleLabel"
	label.remove_theme_font_size_override("font_size")
	label.remove_theme_color_override("font_color")

## NOTHING TO SHOW DRAWS NOTHING (the effects chrome law). A row header
## ("Buffs:", "Debuffs:") and the filter chips explain a LIST. With no icon
## under them they are stray words over the world: the player's own effects bar
## drew both headers empty, and then the target frame drew them again over the
## measured bag frame (artifacts/play/round78/bag_after.png, x 272..320). Two
## widgets, one rule, so the two can never disagree about when chrome is due.
static func show_effect_rows(buffs_row: Control, debuffs_row: Control,
		buffs: int, debuffs: int, filter_bar: Control = null) -> void:
	if buffs_row != null and is_instance_valid(buffs_row):
		buffs_row.visible = buffs > 0
	if debuffs_row != null and is_instance_valid(debuffs_row):
		debuffs_row.visible = debuffs > 0
	if filter_bar != null and is_instance_valid(filter_bar):
		filter_bar.visible = buffs + debuffs > 0

## The authored token record (radius/space/type scale). Resolved through
## DataService and cached for the process.
##
## Only a REAL record is cached. An autoload that builds a Control in its own
## `_ready` runs before DataService has read `data/balance/`, and caching the
## schema defaults at that moment would make the authored record inert for the
## whole session -- the exact trap this guard exists to close.
static var _tokens_cache: UIThemeData = null

## The placeholder record, made ONCE. The old body returned `UIThemeData.new()`
## per call whenever DataService had not loaded `data/balance/` yet -- which is
## exactly the login and main-menu screens, where every label, button and
## spacing lookup calls in here. One instance is the same numbers with none of
## the allocation, and it is NOT cached as the answer, so the authored record
## still takes over the moment it lands.
static var _fallback_tokens: UIThemeData = null

## The DataService node, memoised across calls. Autoloads outlive every caller,
## so one lookup (validated, in case the tree was torn down) replaces a
## `get_node_or_null` on the root per style call.
static var _data_service: Node = null

## High contrast multiplies the authored scrim by this: 0.6 x 1.5 = 0.9, the
## exact value the retired high-contrast palette entry held.
const SCRIM_HIGH_CONTRAST_GAIN := 1.5

static func _tokens() -> UIThemeData:
	if _tokens_cache != null:
		return _tokens_cache
	var ds := _find_data_service()
	if ds != null and ds.has_method("get_ui_theme"):
		var balance = ds.get("_balance")
		# DataService still loading: fall back without caching.
		if balance is Dictionary and not (balance as Dictionary).is_empty():
			var record = ds.get_ui_theme()
			if record is UIThemeData:
				_tokens_cache = record
				return _tokens_cache
	if _fallback_tokens == null:
		_fallback_tokens = UIThemeData.new()
	return _fallback_tokens

static func _find_data_service() -> Node:
	if _data_service != null and is_instance_valid(_data_service):
		return _data_service
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		_data_service = (ml as SceneTree).root.get_node_or_null("DataService")
	return _data_service

## The six type rungs, low to high. A pixel size that is not one of these is
## drift: `test_ui_type_scale` fails on a `font_size` literal that is not a
## rung value, so a new panel cannot quietly add a seventh size.
static func font_rung(step: String) -> int:
	return _tokens().font_size(step)

## The nearest rung to an arbitrary pixel size. Ties climb, so snapping never
## makes text smaller than the site asked for.
static func snap_font(px: int) -> int:
	var best: int = -1
	for value in _tokens().font_steps():
		if best < 0 or abs(px - value) <= abs(px - best):
			best = value
	return best

## The spacing rung for a step name. A layout that needs a gap reads this: a
## literal in `add_theme_constant_override("separation", 10)` was the second
## leak, and `test_ui_theme` scans for it the way the type gate scans font
## sizes.
static func space(step: String) -> int:
	return _tokens().space(step)

## The nearest rung to an arbitrary pixel gap. Ties climb, mirroring
## `snap_font`: a snapped layout is never tighter than the site asked for.
static func snap_space(px: int) -> int:
	var best: int = -1
	for value in _tokens().space_steps():
		if best < 0 or abs(px - value) <= abs(px - best):
			best = value
	return best

## The one veil a modal puts between the world and itself. `weight` derives a
## softer one from the authored alpha (a track behind a bar is `scrim(0.5)`),
## so a site never authors a second dim level. High contrast deepens it.
static func scrim(weight: float = 1.0) -> Color:
	var alpha: float = _tokens().scrim_alpha * maxf(weight, 0.0)
	if is_high_contrast_enabled():
		alpha *= SCRIM_HIGH_CONTRAST_GAIN
	return Color(0, 0, 0, clampf(alpha, 0.0, 1.0))

## ============================================================================
## TOUCH LAW: a finger is a PHYSICAL size, not a canvas size
## ============================================================================

## The smallest a finger target may be, in PHYSICAL pixels (px on the glass).
## Apple's HIG asks 44 pt, Android asks 48 dp; the project takes the smaller
## number as its floor and `tap_floor_canvas()` converts it.
##
## Why this exists: the project stretches a 1280x720 canvas into the window
## (`window/stretch/mode="canvas_items"`), so a 48-CANVAS-unit chip is 24
## physical px at an 800x360 window -- half the floor. The only touch
## compensation that existed scaled FONTS (`get_text_scale()` 1.3), not boxes.
const TAP_FLOOR_PX := 44.0

## A press that moves further than this on the glass is a DRAG (a look), not a
## tap. Below it, the finger is still shaking in place and the press stands.
const TAP_SLOP_PX := 8.0

## The authored canvas the project stretches into the window. Only a fallback
## for a host that answers no viewport (a `--script` run).
const BASE_CANVAS := Vector2(1280, 720)

## How many canvas units one physical pixel is worth: window / canvas.
## Returns 1.0 for a nonsense window (headless, no viewport) so a caller never
## divides by zero and a floor never collapses to nothing.
static func canvas_scale_for(window_px: Vector2, canvas_px: Vector2) -> float:
	if window_px.x <= 0.0 or window_px.y <= 0.0:
		return 1.0
	if canvas_px.x <= 0.0 or canvas_px.y <= 0.0:
		return 1.0
	return window_px.x / canvas_px.x

## The tap floor in CANVAS units for a given window and canvas: the size a
## control must be so that it lands on at least `TAP_FLOOR_PX` physical px.
## A smaller window gives a LARGER canvas number, which is the point.
static func tap_floor_canvas(window_px: Vector2, canvas_px: Vector2) -> float:
	return TAP_FLOOR_PX / canvas_scale_for(window_px, canvas_px)

## The drag-vs-tap slop in CANVAS units, the same way `tap_floor_canvas` works.
static func tap_slop_canvas(window_px: Vector2, canvas_px: Vector2) -> float:
	return TAP_SLOP_PX / canvas_scale_for(window_px, canvas_px)

## The LIVE tap floor for the GLASS this game is drawing on (see
## `_live_sizes`; it is the renderer's answer, not an OS screen size).
static func tap_floor() -> float:
	var sizes := _live_sizes()
	return tap_floor_canvas(sizes[0], sizes[1])

## The LIVE drag slop for the window this game is running in.
static func tap_slop() -> float:
	var sizes := _live_sizes()
	return tap_slop_canvas(sizes[0], sizes[1])

## The width of a scroll body's bar, in canvas units. 8 px of canvas is 5 px on
## an 800x450 glass -- a round-108 frame read the bag's bar as a hairline, and
## three panes each dressed their own bar before this. One width, one dress.
const SCROLLBAR_WIDTH: int = 14

## THE WHOLE-ROW CUT (round 109): how tall a scrolling body may be so it ends on
## a row edge. A body 434 px tall over a 48 px pitch draws nine rows and a 2 px
## sliver of the tenth (the character body's 800x450 frame). This lived on
## `CharacterPanel` only, so the NEXT scroll body repeated it -- the bag's scroll
## end showed its own sliver in round 108. One source now, so a body that
## scrolls asks THIS. Never returns more than it was given.
static func snap_body_height(available: float, pitch: float) -> float:
	if available <= 0.0 or pitch <= 0.0:
		return 0.0
	var rows: float = floorf((available + 0.5) / pitch)
	if rows < 1.0:
		rows = 1.0
	return minf(rows * pitch, available)

## Dress a scroll body's bar so a player can SEE it and DRAG it: the authored
## width, and the palette's own boxes (a stock grey bar on a dark panel reads as
## nothing). Every body that scrolls calls this -- the character body, the bag,
## and every `DragScroll` menu body -- so a pane never builds its own bar.
static func dress_scrollbar(container: ScrollContainer) -> void:
	if container == null:
		return
	container.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var bar: VScrollBar = container.get_v_scroll_bar()
	if bar == null:
		return
	bar.custom_minimum_size.x = SCROLLBAR_WIDTH
	bar.add_theme_stylebox_override("scroll",
		create_solid_style(COLORS.background_dark, "round"))
	bar.add_theme_stylebox_override("grabber",
		create_solid_style(COLORS.border, "round"))
	bar.add_theme_stylebox_override("grabber_highlight",
		create_solid_style(COLORS.text_secondary, "round"))
	bar.add_theme_stylebox_override("grabber_pressed",
		create_solid_style(COLORS.accent_green, "round"))
	bar.visible = true

## Is this touch a DRAG? One law, so the cluster and the stick cannot disagree
## about what a look is.
static func touch_is_drag(start: Vector2, current: Vector2, slop: float) -> bool:
	return start.distance_to(current) > maxf(slop, 0.0)

## The safe-area insets in CANVAS units, as (left, top, right, bottom).
## A phone notch or a home bar eats part of the glass; the touch HUD must keep
## its controls out of it. A host whose safe rect is the whole window answers
## zero, so a desktop run does not move.
static func safe_insets_px(safe_rect: Rect2, window_px: Vector2, canvas_px: Vector2) -> Vector4:
	if window_px.x <= 0.0 or window_px.y <= 0.0:
		return Vector4.ZERO
	if safe_rect.size.x <= 0.0 or safe_rect.size.y <= 0.0:
		return Vector4.ZERO
	var scale: float = canvas_scale_for(window_px, canvas_px)
	var left: float = maxf(safe_rect.position.x, 0.0) / scale
	var top: float = maxf(safe_rect.position.y, 0.0) / scale
	var right: float = maxf(window_px.x - (safe_rect.position.x + safe_rect.size.x), 0.0) / scale
	var bottom: float = maxf(window_px.y - (safe_rect.position.y + safe_rect.size.y), 0.0) / scale
	return Vector4(left, top, right, bottom)

## The LIVE safe-area insets in canvas units.
## `get_display_safe_area` is the one source; a host with no notch answers the
## whole window, and then this is zero by construction. It is fed the same
## glass `_live_sizes()` answers, so a notch and a tap floor never disagree
## about which screen they are on.
static func safe_insets() -> Vector4:
	var sizes := _live_sizes()
	var window_px: Vector2 = sizes[0]
	if window_px.x <= 0.0 or window_px.y <= 0.0:
		return Vector4.ZERO
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	return safe_insets_px(Rect2(safe), window_px, sizes[1])

## Keep a control's CENTRE inside the safe rect. Every touch site seats a
## button this way, so a floored button can never hang off the glass and a
## notch can never cover one.
static func clamp_center_inside(center: Vector2, size: Vector2, canvas_px: Vector2,
		inset: Vector4) -> Vector2:
	var half: Vector2 = size * 0.5
	var min_x: float = inset.x + half.x
	var min_y: float = inset.y + half.y
	var max_x: float = canvas_px.x - inset.z - half.x
	var max_y: float = canvas_px.y - inset.w - half.y
	# A canvas narrower than one button has no good answer; centre it rather
	# than invert the range.
	var x: float = center.x if max_x < min_x else clampf(center.x, min_x, max_x)
	var y: float = center.y if max_y < min_y else clampf(center.y, min_y, max_y)
	return Vector2(x, y)

## [glass_px, canvas_px] for the live run: the canvas the layout draws in, and
## the PHYSICAL px that canvas covers.
##
## The glass is the RENDERER's own answer (`PointerLaw.glass_sizes()`: the
## canvas times `get_final_transform()`), never an OS window-size call.
## A live 800x450 rig answered the SCREEN (1920x1080) while its canvas was
## 1280x720 at 0.625, so that pair made the floor 29.3 units and every caller
## that trusted it (a 48-unit row, a 64-unit chip) drew 30-40 px under a 44 px
## law. The floor lives here, so the wrong pair is fixed HERE and no future
## caller can inherit it.
## A `--script` host has no viewport, so the canvas is the authored base and the
## glass is unknown (zero), which makes every conversion fall back to 1:1.
static func _live_sizes() -> Array:
	var glass: Array = PointerLaw.glass_sizes()
	var canvas_px: Vector2 = glass[1]
	if canvas_px.x <= 0.0 or canvas_px.y <= 0.0:
		canvas_px = BASE_CANVAS
	var window_px: Vector2 = glass[0]
	if window_px.x <= 0.0 or window_px.y <= 0.0:
		window_px = Vector2.ZERO
	return [window_px, canvas_px]

static func apply_font_rung(control: Control, step: String) -> void:
	if control == null:
		return
	control.add_theme_font_size_override("font_size", font_rung(step))

## Attach the one theme to the window this control lives in, if nothing has
## done it yet. A screen built before the HUD (login, lobby, character select)
## is the case this exists for: those scenes must not depend on the HUD booting
## first to look like the rest of the game.
static func ensure_theme(control: Control) -> void:
	if control == null or not control.is_inside_tree():
		return
	var root := control.get_tree().root
	if root == null or root.theme != null:
		return
	var theme_script = load("res://core/ui/ui_theme.gd")
	if theme_script != null:
		theme_script.apply_root(root)

## ============================================================================
## RARITY HELPERS
## ============================================================================

static func get_rarity_color(rarity: String) -> Color:
	# `uncommon` is retired; map any legacy spelling onto the 5-rung scale.
	if rarity.to_lower() == "uncommon":
		return GameTier.color("common")
	return GameTier.color(rarity) if GameTier.is_valid(rarity) else COLORS.text_primary

static func get_rarity_display_name(rarity: String) -> String:
	if rarity.to_lower() == "uncommon":
		return "Common"
	var v := GameTier.value_of(rarity)
	return GameTier.display(v) if v >= 0 else rarity


## The primary call-to-action style (play-test round 8): Synmergia
## green fill, dark text, big hit target, generous font. Used by the
## splash Start and the character-select Enter World -- the two buttons
## that MOVE THE PLAYER FORWARD. Back/secondary buttons keep the
## standard neutral style so the hierarchy reads at a glance.
## The one call to action on a screen is a THEME variation, not a private
## green stylebox: the fill, the dark text and the bezel are authored once in
## UITheme (PrimaryButton) and every screen reads the same ones.
static func apply_cta_button(btn: Button, step: String = "display") -> void:
	if btn == null:
		return
	ensure_theme(btn)
	btn.theme_type_variation = "PrimaryButton"
	btn.add_theme_font_size_override("font_size", font_rung(step))

## ============================================================================
## WIDGET FACTORIES
## ============================================================================

## There is no `create_header` here: it built a title row and, when no close
## callback was passed, wired the X to `func(): pass` -- a close button that
## could not close. It also had no caller in `game/` at all. A panel's title row
## is `UIPanel.create_header_row(title)`, whose X is `create_close_button()` and
## whose heading is the `TitleLabel` variation.

## A tab: the theme's `TabButton` variation (flat when off, accent when on),
## a toggle, and no colour overrides -- the variation already paints the
## three states, so a panel that adds its own `font_color` is re-inventing it.
static func create_tab_button(text: String, icon: String = "") -> Button:
	var btn := Button.new()
	if icon != "":
		btn.text = "%s %s" % [icon, text]
	else:
		btn.text = text
	btn.theme_type_variation = "TabButton"
	btn.toggle_mode = true
	btn.button_pressed = false
	# A tab that hugs its text reads as one run of words ("Active Complete
	# Available" was a screenshot bug). The variation pads the text; this
	# guarantees a stop wide enough to hit and tall enough for a finger.
	btn.custom_minimum_size = Vector2(100, maxf(36.0, tap_floor()))
	# Tag the stop so a panel that was built on a narrow glass can shrink the
	# tab back to the live floor when the window grows (UIPanel resize pass).
	btn.set_meta("tap_floor_tab", true)
	return btn


## A whole tab row: the buttons above, one `ButtonGroup` so two tabs can never
## be lit at once, the first tab on, and `on_select` bound to each tab's id.
## `tabs` entries are `{id, name, icon?}`; an entry without an id binds its
## index. Returns the row for the panel to add.
static func create_tab_row(tabs: Array, on_select: Callable = Callable()) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "TabBar"
	var group := ButtonGroup.new()
	for i in range(tabs.size()):
		var tab: Dictionary = tabs[i]
		var btn := create_tab_button(str(tab.get("name", "")), str(tab.get("icon", "")))
		btn.name = "Tab%d" % i
		btn.button_group = group
		btn.button_pressed = i == 0
		btn.pressed.connect(_on_tab_stop_pressed.bind(btn, on_select, tab.get("id", i)))
		row.add_child(btn)
	return row

## THE ROW OWNS WHICH STOP IS CHOSEN. A tab is a TOGGLE, and a press arrives two
## ways: a pointer click (which toggles the button itself) and an emitted
## `pressed` (the door's a11y activate, a script). On the second way the section
## changed while the lit stop stayed on the old tab, so a round-108 800x450
## frame showed a gold FOCUS ring on the pressed tab BESIDE the lit old one --
## two stops read as chosen. Setting `button_pressed` here makes the chosen state
## follow the press on every path (the ButtonGroup unpresses the rest), so the
## ring and the lit box are never two different stops.
static func _on_tab_stop_pressed(btn: Button, on_select: Callable, tab_id: Variant) -> void:
	btn.button_pressed = true
	if on_select.is_valid():
		on_select.call(tab_id)

static func create_list_item(text: String, subtext: String = "", icon: String = "") -> String:
	var display := text
	if icon != "":
		display = "%s %s" % [icon, text]
	if subtext != "":
		display += "\n  %s" % subtext
	return display

## ============================================================================
## NOTIFICATION HELPERS
## ============================================================================

static func show_notification(message: String, success: bool = true, duration: float = 3.0) -> void:
	var notif := Label.new()
	notif.text = message
	notif.add_theme_color_override("font_color", COLORS.success if success else COLORS.error)
	notif.z_index = 1000
	notif.global_position = Vector2(100, 100)

	var root: Window = Engine.get_main_loop().root
	root.add_child(notif)

	# ui-motion-exempt: the notification's dwell, then free
	var tween := notif.create_tween()
	tween.tween_interval(duration)
	tween.tween_callback(notif.queue_free)

## ============================================================================
## FORMATTING HELPERS
## ============================================================================

static func format_time_ago(unix_time: float) -> String:
	var elapsed := Time.get_unix_time_from_system() - unix_time

	if elapsed < 60:
		return "just now"
	elif elapsed < 3600:
		var mins := int(elapsed / 60)
		return "%d min ago" % mins
	elif elapsed < 86400:
		var hours := int(elapsed / 3600)
		return "%d hour%s ago" % [hours, "s" if hours != 1 else ""]
	else:
		var days := int(elapsed / 86400)
		return "%d day%s ago" % [days, "s" if days != 1 else ""]

static func format_time_remaining(seconds: float) -> String:
	if seconds <= 0:
		return "expired"

	var hours := int(seconds / 3600)
	var mins := int(int(seconds) % 3600 / 60)
	var secs := int(seconds) % 60

	if hours > 0:
		return "%dh %dm" % [hours, mins]
	elif mins > 0:
		return "%dm %ds" % [mins, secs]
	else:
		return "%ds" % secs

static func format_online_status(online: bool, zone: String = "") -> String:
	if online:
		if zone != "":
			return "[color=#3ce54a]Online[/color] in %s" % zone
		return "[color=#3ce54a]Online[/color]"
	else:
		return "[color=#666666]Offline[/color]"

static func get_damage_font() -> Font:
	# Returns null to use default theme font
	# Can be overridden to return a custom damage number font
	return null


## ============================================================================
## ACCESSIBILITY HELPERS
## ============================================================================

## Get effective colors based on high contrast mode
static func get_effective_colors(high_contrast: bool = false) -> Dictionary:
	if high_contrast:
		return HIGH_CONTRAST_COLORS
	return COLORS

## Create focus stylebox with 3px gold border
static func create_focus_style(corner_radius: int = 6, high_contrast: bool = false) -> StyleBoxFlat:
	var colors := get_effective_colors(high_contrast)
	var style := StyleBoxFlat.new()
	# Focus is a RING, not a repaint. The old focus_bg fill covered the button's
	# own variation, so a focused PrimaryButton turned dark and a selected class
	# stopped reading as selected the moment it took focus. Keep the palette's
	# focus_bg for contrast tokens; the ring itself is transparent inside.
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = colors.focus_border
	style.border_width_left = 3
	style.border_width_right = 3
	style.border_width_top = 3
	style.border_width_bottom = 3
	style.corner_radius_top_left = corner_radius
	style.corner_radius_top_right = corner_radius
	style.corner_radius_bottom_left = corner_radius
	style.corner_radius_bottom_right = corner_radius
	return style

## Create high contrast panel style
## The high-contrast twin of create_panel_style: the same rungs and the same
## padding, a thicker border and the high-contrast palette.
static func create_high_contrast_panel_style(border_width: int = 3,
		radius_step: String = "lg", pad_step: String = "lg") -> StyleBoxFlat:
	var colors := HIGH_CONTRAST_COLORS
	var style := StyleBoxFlat.new()
	style.bg_color = colors.background
	style.border_color = colors.border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(_radius_px(radius_step))
	style.set_content_margin_all(_tokens().space(pad_step))
	return style

## Annotate a control for the Accessibility & Agent-Action layer
## (prd-accessibility.md). Godot 4.5+ ships AccessKit: these are REAL
## Control properties now (verified on 4.7.2 -- the old "do not exist"
## comment here predated that integration and sent earlier attempts
## down the wrong path). accessibility_name = the action from the
## user's side (imperative, English); accessibility_description = the
## consequence. One annotation set feeds desktop AT, web AT, agents
## (A11yService.snapshot), and the in-world extension.
static func apply_accessibility(control: Control, accessible_name: String = "", accessible_description: String = "", focus_mode: int = Control.FOCUS_ALL) -> void:
	control.focus_mode = focus_mode
	if accessible_name != "" and "accessibility_name" in control:
		control.set("accessibility_name", accessible_name)
	if accessible_description != "" and "accessibility_description" in control:
		control.set("accessibility_description", accessible_description)

const BUSY_META := "ui_busy_original_text"

## A button that starts work says so. The click that starts a login, a save or
## a purchase is followed by a pause in which the screen has NOT changed yet --
## the user's only feedback is the button, so the button is where the state
## belongs: it disables (a second click cannot start the work twice) and its
## label becomes the work ("Signing in..."). The original label is remembered
## in a meta, so clearing the state restores it and no caller holds a copy.
static func set_busy(button: Button, busy: bool, busy_text: String = "Please wait...") -> void:
	if button == null or not is_instance_valid(button):
		return
	if busy:
		if button.has_meta(BUSY_META):
			return
		button.set_meta(BUSY_META, button.text)
		button.text = busy_text
		button.disabled = true
		apply_accessibility(button, busy_text, busy_text, button.focus_mode)
		return
	if not button.has_meta(BUSY_META):
		return
	button.text = String(button.get_meta(BUSY_META))
	button.remove_meta(BUSY_META)
	button.disabled = false
	apply_accessibility(button, button.text, "", button.focus_mode)

static func is_busy(button: Button) -> bool:
	return button != null and is_instance_valid(button) and button.has_meta(BUSY_META)

## Live-region politeness. Godot's accessibility_live enum is
## Off/Polite/Assertive (0/1/2 -- the engine exposes the hint string but
## no named constants, so this is the one place we name the values).
const LIVE_OFF := 0
const LIVE_POLITE := 1
const LIVE_ASSERTIVE := 2

## Mark a control as a live region: AT announces it unprompted. A name is
## not an announcement -- a screen reader reads a name only when the user
## navigates to it, which is why the world HUD was silent while it was
## fully named (#140). Politeness is the urgency contract: POLITE waits for
## the reader to finish (loot, level-up), ASSERTIVE interrupts (damage
## taken, a refused action).
static func set_live_region(control: Control, politeness: int = LIVE_POLITE) -> void:
	if control == null or not is_instance_valid(control):
		return
	if "accessibility_live" in control:
		control.set("accessibility_live", politeness)

## Create accessible button with standard focus, tooltip, and
## AccessKit annotation (name defaults to the button text, detail to
## the tooltip when provided).
static func create_accessible_button(text: String, accessible_name: String = "", tooltip: String = "", high_contrast: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_ALL
	if tooltip != "":
		btn.tooltip_text = tooltip
	else:
		btn.tooltip_text = text
	apply_accessibility(btn, accessible_name if accessible_name != "" else text, tooltip)

	# Apply focus style
	btn.add_theme_stylebox_override("focus", create_focus_style(8, high_contrast))

	return btn

## Apply high contrast theme to a panel container
static func apply_high_contrast_to_panel(panel: PanelContainer) -> void:
	var style := create_high_contrast_panel_style()
	panel.add_theme_stylebox_override("panel", style)

## Apply text scaling to a control and its children
static func apply_text_scaling(control: Control, scale: float) -> void:
	# Play-day pass 2: the slider only resized Label/Button/RichText —
	# LineEdit/CheckBox/dropdown rows kept their size (the "doesn't size
	# all text" report). Add the common input controls; keep the
	# guard for controls with no explicit font size (they ride the
	# theme default, which we do not touch).
	if control is Label:
		var current_size := control.get_theme_font_size("font_size")
		if current_size > 0:
			control.add_theme_font_size_override("font_size", int(current_size * scale))
	elif control is RichTextLabel:
		var current_size := control.get_theme_font_size("default_font_size")
		if current_size > 0:
			control.add_theme_font_size_override("default_font_size", int(current_size * scale))
	elif control is Button:
		var current_size := control.get_theme_font_size("font_size")
		if current_size > 0:
			control.add_theme_font_size_override("font_size", int(current_size * scale))
	elif control is LineEdit or control is TextEdit:
		var current_size := control.get_theme_font_size("font_size")
		if current_size > 0:
			control.add_theme_font_size_override("font_size", int(current_size * scale))
	elif control is CheckBox or control is CheckButton:
		var current_size := control.get_theme_font_size("font_size")
		if current_size > 0:
			control.add_theme_font_size_override("font_size", int(current_size * scale))
	elif control is OptionButton:
		var current_size := control.get_theme_font_size("font_size")
		if current_size > 0:
			control.add_theme_font_size_override("font_size", int(current_size * scale))

	# Recursively apply to children
	for child in control.get_children():
		if child is Control:
			apply_text_scaling(child, scale)

## Reduce motion is on when the OS asks for it OR the player asked for it.
## The settings panel's toggle (account setting `reduce_motion`) was read by
## nobody -- this getter only consulted the OS feature -- so a player who
## turned motion off still got every tween. Same defect class as ui_text_scale.
static func is_reduce_motion_enabled() -> bool:
	if OS.has_feature("reduce_motion"):
		return true
	var ml := Engine.get_main_loop()
	if ml != null and (ml is SceneTree):
		var pc = (ml as SceneTree).root.get_node_or_null("PlayerConfig")
		if pc != null and pc.has_method("get_account_setting"):
			return bool(pc.get_account_setting("reduce_motion", false))
	return false

## Check if high contrast is enabled (reads from PlayerConfig or OS). It read
## only the OS feature until 2026-12-01, so the settings toggle was a dead
## write -- the same trap `is_reduce_motion_enabled` had.
static func is_high_contrast_enabled() -> bool:
	if OS.has_feature("high_contrast"):
		return true
	var ml := Engine.get_main_loop()
	if ml != null and (ml is SceneTree):
		var pc = (ml as SceneTree).root.get_node_or_null("PlayerConfig")
		if pc != null and pc.has_method("get_account_setting"):
			return bool(pc.get_account_setting("high_contrast", false))
	return false

## Get text scale (reads from PlayerConfig or OS)
static func get_text_scale() -> float:
	# Mobile bump (play-test round 6, item 8): everything read tiny on
	# phones. The canvas_items stretch scales layout but fonts stay at
	# their design size, so the text layer scales up on touch devices
	# -- same detection InputManager uses for the touch HUD (web +
	# touchscreen, or a native mobile OS). Desktop keeps 1.0. The HUD
	# widgets (buff bar, action bar, panels) already multiply their
	# fonts by this value.
	var base: float = 1.0
	if DisplayServer.is_touchscreen_available() \
			and (OS.has_feature("web") or OS.has_feature("mobile")):
		base = 1.3
	# Round 9: the settings panel's UI Text Scale slider (ui_text_scale)
	# previously went nowhere -- the broadcast had zero listeners and
	# this getter ignored it. Compose it in (0.8x - 1.5x). Resolved
	# through the root, not the bare autoload identifier, so --script
	# mode cannot abort compilation.
	var ml := Engine.get_main_loop()
	if ml != null and (ml is SceneTree):
		var pc = (ml as SceneTree).root.get_node_or_null("PlayerConfig")
		if pc != null:
			base *= clampf(float(pc.get_account_setting("ui_text_scale", 1.0)), 0.8, 1.5)
	return base

## Get animation duration (0 if reduce motion enabled)
static func get_animation_duration(default_duration: float) -> float:
	return 0.0 if is_reduce_motion_enabled() else default_duration

## Create a tween that honours reduce motion.
##
## The old body called `set_parallel(true)` on the reduce-motion branch, which
## skips nothing -- it only makes the next tweeners run together, so "reduce
## motion" still animated for the full duration. A speed scale finishes the
## tween on the first frame instead, which is what the setting promises.
static func create_accessible_tween(node: Node, duration: float = 0.3) -> Tween:
	var tween := node.create_tween()
	var skip := get_animation_duration(duration) <= 0.0
	if skip:
		tween.set_speed_scale(1000000.0)
	tween.set_meta("ui_reduce_motion", skip)
	return tween
