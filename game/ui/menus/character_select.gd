## CharacterSelect - Species and class selection screen
## Uses UIStyles for consistent theming
##
## Pass 10 (AAA polish): both step headers wear the shared TitleLabel variation
## (gold title rung, no per-call font/colour overrides), the species cards are
## PrimaryButton CTAs at the tap floor while class cards stay GhostButton until
## picked, the picked class card draws a gold-bordered sheet and its button
## reads "Selected", the bottom bar carries a "Change Species" GhostButton once
## a species is chosen (the only way back to the species strip before was to
## leave the screen), and the selection summary is a live region that speaks
## the exact species + class Enter World will create.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")


const SpeciesCard := preload("res://ui/menus/species_card.tscn")
const ClassCard := preload("res://ui/menus/class_card.tscn")
const CharacterData := preload("res://core/schemas/character_data.gd")
const Responsive := preload("res://ui/components/responsive.gd")
const BodyProfile := preload("res://core/schemas/body_profile.gd")

var selected_species_id: String = ""
var selected_class_id: String = ""
var selected_class: CharacterClass
var selected_species: Species
var player_name: String = "Hero"
## The picked BODY presentation. "male" is the species default (see
## BodyProfile.for_body); the picker always writes a named one into the
## character, so a save reloads the body the player chose.
var selected_body_type: String = "male"
var _presentation_row: Control = null
## A fit pass awaits frames, and a species switch may free the cards under it.
## The generation token makes a stale pass stop instead of dressing dead nodes.
var _strip_generation: int = 0
## One fit at a time: a fit changes the flow's height, which would otherwise
## re-request the fit from its own `resized` signal, five times a frame.
var _fit_running: bool = false
## A fit requested while one is in flight (a fast species switch) must still
## happen, so the request is remembered and re-issued when the latch clears.
var _fit_pending: bool = false

@onready var species_container: FlowContainer = $SpeciesScroll/List/SpeciesContainer
@onready var list_container: VBoxContainer = $SpeciesScroll/List
@onready var play_button: Button = $PlayButton
@onready var back_button: Button = $BackButton

var _class_header: Label = null
## The visible confirmation of the CHOICE. Round 59: picking a class changed
## nothing on screen except the far-away Enter World button, so a player (and a
## reviewer reading a frame) could not tell what was selected.
var _selection_summary: Label = null
## The way back to the species strip from a class pick: shown only while the
## class cards are on screen (bottom bar, beside Back).
var _change_species_btn: Button = null

signal character_confirmed(data: CharacterData)


## The class strip must FIT the drawn frame. A card's text cannot shrink, so a
## natural 260-wide card is 380-464 tall and six of them make a two-row strip
## 993 px tall inside the 484 px scroll viewport of the 1280x720 canvas: the
## last two cards published rects at y 683..1157 (round 62). `act` reached them
## by handle; a pointer could not, because they were below the drawn frame.
## The strip now measures itself and steps down to ONE compact row.
const STRIP_NATURAL_W := 260.0
const STRIP_NATURAL_H := 380.0
const STRIP_COMPACT_MIN_W := 150.0
const STRIP_COMPACT_DESC_LINES := 3
## One height for every compact card. Natural height follows each card's wrapped
## text, which left the row of six with uneven tops and bottoms; a shared
## board height lines every name and every Select button up. The concept card
## art is painted BEHIND the text (card_art.gd), so it costs no height.
const STRIP_COMPACT_H := 340.0


func _ready() -> void:
	# print removed: print("[CHAR_SELECT] _ready called")
	# The class strip only scrolls (a card cannot shrink below its own text), so
	# a resize has to re-announce what fell below the fold -- and re-fit, because
	# a shorter canvas may no longer hold the natural card.
	if not species_container.resized.is_connected(_announce_class_overflow):
		species_container.resized.connect(_announce_class_overflow)
	# The fit belongs to the VIEWPORT, not to the strip: a viewport that gets
	# shorter may no longer hold the natural card.
	var scroll_box := get_node_or_null("SpeciesScroll") as Control
	if scroll_box != null and not scroll_box.resized.is_connected(_on_strip_resized):
		scroll_box.resized.connect(_on_strip_resized)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_portrait_layout):
		vp.size_changed.connect(_apply_portrait_layout)
	back_button.pressed.connect(_on_back_pressed)
	play_button.pressed.connect(_on_play_pressed)
	play_button.disabled = true
	# The screen fill is a palette token, never a literal in the scene file.
	var bg := get_node_or_null("BG") as ColorRect
	if bg != null:
		bg.color = UIStyles.COLORS.background_dark
	_apply_button_styles()
	# Accessibility & Agent-Action layer (prd-accessibility.md).
	if UIStyles:
		UIStyles.apply_accessibility(back_button, "Back to lobby", "Returns to the character lobby without creating")
		UIStyles.apply_accessibility(play_button, "Enter World", "Creates the chosen character and enters the world immediately")
	# The step header owns the shared gold title variation instead of the scene's
	# 16 px muted override.
	if has_node("SpeciesLabel"):
		UIStyles.apply_panel_title($SpeciesLabel)
	_ensure_selection_summary()
	_ensure_change_species_button()
	_apply_portrait_layout()
	_load_species()


## Portrait/tall viewports (the expand stretch keeps the 1280 px width and
## grows the height): the header and cards belong under the title, not floating
## in the middle of a 2000 px scroll body. Landscape keeps the authored
## vertically centred strip with both spacers expanding.
func _apply_portrait_layout() -> void:
	var tall: bool = Responsive.is_portrait()
	var top_spacer := get_node_or_null("SpeciesScroll/List/TopSpacer") as Control
	var bottom_spacer := get_node_or_null("SpeciesScroll/List/BottomSpacer") as Control
	if top_spacer != null:
		var top_flag: int = Control.SIZE_SHRINK_BEGIN if tall else Control.SIZE_EXPAND_FILL
		if top_spacer.size_flags_vertical != top_flag:
			top_spacer.size_flags_vertical = top_flag
		var top_min: float = 8.0 if tall else 0.0
		if not is_equal_approx(top_spacer.custom_minimum_size.y, top_min):
			top_spacer.custom_minimum_size.y = top_min
	if bottom_spacer != null:
		var bottom_flag: int = Control.SIZE_EXPAND_FILL
		if bottom_spacer.size_flags_vertical != bottom_flag:
			bottom_spacer.size_flags_vertical = bottom_flag


## One line in the bottom bar between Back and Enter World: the exact
## species + class the button would send, in display names, or what is still
## missing. Created here, named here, so a frame can point at it.
func _ensure_selection_summary() -> void:
	if _selection_summary != null and is_instance_valid(_selection_summary):
		return
	var label := Label.new()
	label.name = "SelectionSummary"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = -220.0
	label.offset_right = 220.0
	# TWO LINES: the identity on the first, what the choice UNLOCKS on the
	# second. A 28 px band could only ever hold one, and the second line is the
	# one that answers 'what do I get'.
	label.offset_top = -132.0
	label.offset_bottom = -84.0
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	_selection_summary = label
	# A polite live region: the choice is spoken as it changes.
	UIStyles.set_live_region(_selection_summary)
	_refresh_selection_summary()


## The bottom-bar door back to the species strip. Shown only while a species
## is chosen and the class cards are on screen (slots beside Back, same band).
func _ensure_change_species_button() -> void:
	if _change_species_btn != null and is_instance_valid(_change_species_btn):
		return
	var btn := Button.new()
	btn.name = "ChangeSpeciesButton"
	btn.text = "Change Species"
	btn.theme_type_variation = "GhostButton"
	btn.anchor_left = 0.0
	btn.anchor_right = 0.0
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = 220.0
	btn.offset_right = 400.0
	btn.offset_top = -76.0
	btn.offset_bottom = -12.0
	btn.custom_minimum_size = Vector2(180.0, 64.0)
	btn.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_font_rung(btn, "label")
	UIStyles.apply_accessibility(btn, "Change Species", "Go back to the species list")
	btn.pressed.connect(_on_change_species_pressed)
	btn.visible = false
	add_child(btn)
	_change_species_btn = btn


## Back to the species strip: the species and class picks both reset, so Enter
## World cannot send a class that belongs to a species no longer shown.
func _on_change_species_pressed() -> void:
	selected_species_id = ""
	selected_species = null
	selected_class_id = ""
	selected_class = null
	selected_body_type = "male"
	play_button.disabled = true
	_refresh_selection_summary()
	_load_species()


## The summary reads the SELECTION state, never a second copy of it.
func _refresh_selection_summary() -> void:
	if _selection_summary == null or not is_instance_valid(_selection_summary):
		return
	var species_name: String = String(selected_species.display_name) if selected_species else ""
	# NOT `class_name`: that word is reserved.
	var picked_class: String = String(selected_class.display_name) if selected_class else ""
	if picked_class == "":
		# The strip's own header already says "CHOOSE A CLASS - <SPECIES>" (or the
		# species step's "CHOOSE A SPECIES"), so a summary repeating that sentence
		# read as the same instruction twice, dim grey over the backdrop. This line
		# says the one thing the header does not: what the choice UNLOCKS.
		_selection_summary.text = "Enter World unlocks once a class is chosen"
		_selection_summary.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		UIStyles.apply_accessibility(_selection_summary, _selection_summary.text, "Nothing selected yet")
		return
	# THE SECOND LINE SAYS WHAT THE CHOICE UNLOCKS. The role words and the
	# identity verb are the schema's own (CharacterClass.role_label /
	# identity_verb), so a class that re-authors its lane moves this line with
	# it -- there is no second copy of the mapping here.
	var role_i: int = int(selected_class.role) if selected_class else 0
	var verb: String = CharacterClass.identity_verb(role_i)
	var lane: String = CharacterClass.role_label(role_i)
	var second: String = ("Role: %s -- the %s lane" % [lane, verb]) if verb != "" else ("Role: %s" % lane)
	_selection_summary.text = "Selected: %s %s\n%s" % [species_name, picked_class, second]
	_selection_summary.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	UIStyles.apply_accessibility(_selection_summary, "Selected: %s %s" % [species_name, picked_class], second)

func _load_species() -> void:
	for child in species_container.get_children():
		child.queue_free()
	# The class step owns its header label and body picker; the species step
	# frees both so a return draws no stale class header or body tabs.
	if _class_header != null and is_instance_valid(_class_header):
		_class_header.queue_free()
	_class_header = null
	if _presentation_row != null and is_instance_valid(_presentation_row):
		_presentation_row.queue_free()
	_presentation_row = null
	if _change_species_btn != null and is_instance_valid(_change_species_btn):
		_change_species_btn.visible = false
	if has_node("SpeciesLabel"):
		$SpeciesLabel.visible = true

	var all_species := CharacterData.get_all_species()
	for sp in all_species:
		var card := SpeciesCard.instantiate()
		# STABLE AGENT HANDLE: a dynamically-added node gets an auto name
		# (@PanelContainer@NNN) that changes with layout, so an agent's
		# ui: handle would not survive a rebuild. Name the card from its
		# DATA id instead -- the handle becomes
		# ui:CharacterSelect/.../SpeciesContainer/species_human/Margin/VBox/SelectBtn.
		card.name = "species_%s" % sp.id
		# RESPONSIVE (round 9): card mins adapt to the viewport class
		# (two-up on portrait phones, base size on wide screens).
		card.custom_minimum_size = Responsive.card_size(Vector2(300, 340))
		species_container.add_child(card)
		card.species_selected.connect(_on_species_card_selected)
		card.setup(sp)
		_dress_species_card(card)


## The species card's action is the card's whole CTA: PrimaryButton at the tap
## floor (the scene authored a GhostButton for both card kinds).
func _dress_species_card(card: Control) -> void:
	var btn := card.get_node_or_null("Margin/VBox/SelectBtn") as Button
	if btn != null:
		btn.theme_type_variation = "PrimaryButton"
		btn.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())


## The class card's action is the secondary "Select" stop until picked; the
## picked one is promoted by _on_class_selected.
func _dress_class_card(card: Control) -> void:
	var btn := card.get_node_or_null("Margin/VBox/SelectBtn") as Button
	if btn != null:
		btn.theme_type_variation = "GhostButton"
		btn.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())


func _on_species_card_selected(species_id: String) -> void:
	selected_species_id = species_id
	selected_species = CharacterData.load_species(species_id)
	# A new species resets the presentation: every species authors male, and
	# the picker refuses any presentation without an authored body.
	selected_body_type = "male"
	# A species change also drops the chosen CLASS: classes belong to a
	# species, and keeping the old id let Enter World create an elf with a
	# human class (and left the button enabled for a choice no longer shown).
	selected_class_id = ""
	selected_class = null
	play_button.disabled = true
	_refresh_selection_summary()
	_show_class_selection()


func _show_class_selection() -> void:
	for child in species_container.get_children():
		child.queue_free()
	# Round 9: the static SPECIES header overlapped the CLASSES header
	# (both visible at once on the portrait screenshot). One header at
	# a time.
	if has_node("SpeciesLabel"):
		$SpeciesLabel.visible = false
	# The class header is a ROW ABOVE the card strip (the List VBox),
	# not an inline sibling of the cards.
	if _class_header != null and is_instance_valid(_class_header):
		_class_header.queue_free()

	var label := Label.new()
	label.name = "ClassHeader"
	label.text = "CHOOSE A CLASS  -  " + selected_species.display_name.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyles.apply_panel_title(label)
	_class_header = label
	if _change_species_btn != null and is_instance_valid(_change_species_btn):
		_change_species_btn.visible = true
	list_container.add_child(label)
	# The list starts with a flexible spacer, so the header and cards sit
	# after it and the whole group stays centred when it fits.
	list_container.move_child(label, 1)
	_build_presentation_row()

	var all_classes := CharacterData.get_available_classes_for_species(selected_species_id)
	for cls in all_classes:
		var card := ClassCard.instantiate()
		# STABLE AGENT HANDLE: name the class card from its data id (see the
		# species leg above) so the ui: handle survives a rebuild.
		card.name = "class_%s" % cls.id
		# RESPONSIVE (round 9): the class strip was a hard HBox that
		# clipped at both edges on portrait phones; the container is now
		# an HFlowContainer (wraps like flex) and card mins shrink so
		# two cards share a narrow row. The fit pass below owns the width.
		card.custom_minimum_size = Responsive.card_size(Vector2(STRIP_NATURAL_W, STRIP_NATURAL_H), 2.4)
		species_container.add_child(card)
		card.class_selected.connect(_on_class_selected)
		card.setup(cls, selected_species)
		_dress_class_card(card)

	_prefit_class_strip()
	_strip_generation += 1
	_announce_class_overflow.call_deferred()
	_fit_class_strip.call_deferred(_strip_generation)


## The FIRST painted frame must already be the right one. The measured pass
## (`_fit_class_strip`) awaits two frames per attempt, and on the shipped wasm
## client a first visit to this screen costs seconds per frame: measured on the
## local build at 640x360, the natural two-row strip stayed on screen and the
## last two cards kept rects at y 1025 / 1054, so a real pointer press at that
## point landed outside the page and selected nothing. Whether the natural card
## can fit the viewport is arithmetic, so decide it HERE and dress the compact
## row before the first draw. The measured pass still confirms and may step
## down further; this only removes the wrong first paint.
func _prefit_class_strip() -> void:
	var scroll := get_node_or_null("SpeciesScroll") as ScrollContainer
	if scroll == null or species_container == null:
		return
	var cards := _class_cards()
	if cards.is_empty():
		return
	var view := scroll.size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	if _natural_fits(cards, view):
		return
	var n: int = cards.size()
	var gap: int = UIStyles.space("md")
	# The old strip may still have a vertical bar up while this row is dressed,
	# and that bar takes width the row would otherwise spend: six cards that add
	# up to exactly the viewport wrap the last one onto a second row. Reserve it,
	# and floor to whole pixels (a fractional width rounds UP in the flow).
	var bar := scroll.get_v_scroll_bar()
	# One rung of slack too: the flow container's own available width is a few
	# pixels under the scroll's (the row is centred 4 px left of the exact
	# middle), and a row sized to the very edge wrapped its sixth card.
	var usable: float = view.x - float(UIStyles.space("xl")) - float(UIStyles.space("md")) - (bar.size.x if bar.visible else 0.0)
	var width: float = floorf((usable - float(gap) * float(n - 1)) / float(n))
	width = clampf(width, STRIP_COMPACT_MIN_W, STRIP_NATURAL_W)
	species_container.add_theme_constant_override("h_separation", gap)
	for card in cards:
		_dress_card(card, width, true)


func _on_strip_resized() -> void:
	_announce_class_overflow()
	_fit_class_strip.call_deferred(_strip_generation)


## The class cards this screen built, in strip order. A card the species switch
## already freed is not a card any more, even before the frame ends.
func _class_cards() -> Array:
	var out: Array = []
	if species_container == null:
		return out
	for child in species_container.get_children():
		if child == null or not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		if String(child.name).begins_with("class_"):
			out.append(child)
	return out


## Measure, then step down until the strip is wholly inside the drawn frame.
## Pass 1 is the natural card wrapped by the flow. Pass 2 is one compact row:
## card width comes from the viewport, the description is capped at two lines
## and the stat lines wrap, so six cards share 1280 px and still read.
func _fit_class_strip(gen: int = -1) -> void:
	if gen >= 0 and gen != _strip_generation:
		return
	if _fit_running:
		_fit_pending = true
		return
	_fit_running = true
	await _fit_class_strip_passes(gen)
	_fit_running = false
	if _fit_pending:
		_fit_pending = false
		_fit_class_strip.call_deferred(_strip_generation)


## How many rows the NATURAL card makes in this viewport. One law, read by the
## synchronous prefit and by the measured pass: when the two disagreed the pass
## re-dressed the two-row strip after prefit chose compact, which is the frame a
## pointer clicked into nothing.
func _natural_rows(cards: Array, view: Vector2) -> int:
	var row_gap: int = UIStyles.space("xl")
	var per_row: int = maxi(1, int(floor((view.x + float(row_gap)) / (STRIP_NATURAL_W + float(row_gap)))))
	return int(ceil(float(cards.size()) / float(per_row)))


func _natural_fits(cards: Array, view: Vector2) -> bool:
	var rows: int = _natural_rows(cards, view)
	var natural_h: float = float(rows) * STRIP_NATURAL_H + float(rows - 1) * float(UIStyles.space("lg"))
	return natural_h <= view.y


## The measured passes. The caller holds the one-at-a-time latch.
func _fit_class_strip_passes(gen: int) -> void:
	var scroll := get_node_or_null("SpeciesScroll") as ScrollContainer
	if scroll == null or species_container == null:
		return
	var cards := _class_cards()
	if cards.is_empty():
		return
	var view := scroll.size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	# A fit is judged from the top of the strip, not from wherever it was left.
	scroll.scroll_vertical = 0

	# Pass 1: the natural card, ONLY when the arithmetic says it can fit. A
	# natural strip that the viewport cannot hold is never dressed again.
	if _natural_fits(cards, view):
		species_container.add_theme_constant_override("h_separation", UIStyles.space("xl"))
		for card in cards:
			_dress_card(card, Responsive.card_size(Vector2(STRIP_NATURAL_W, STRIP_NATURAL_H), 2.4).x, false)
		await get_tree().process_frame
		await get_tree().process_frame
		if gen >= 0 and gen != _strip_generation:
			return
		cards = _class_cards()
		if not cards.is_empty() and _strip_inside(cards, scroll):
			return

	# Pass 2: one compact row, sized from the viewport so every card fits. The
	# vertical bar the natural strip needs takes width away from the row, so it
	# is measured and reserved; each attempt is checked, and a row that still
	# spills gets narrower before the scroll is allowed to keep it.
	if cards.is_empty():
		return
	var n: int = cards.size()
	var gap: int = UIStyles.space("md")
	var bar := scroll.get_v_scroll_bar()
	# The same one-rung slack the prefit uses: a row sized to the very edge
	# wraps its last card onto a second row (measured: 203 px cards, sixth card
	# at y 550 inside a 484 px viewport).
	var usable: float = view.x - float(UIStyles.space("xl")) - float(UIStyles.space("md")) - (bar.size.x if bar.visible else 0.0)
	for _attempt in 3:
		var width: float = floorf((usable - float(gap) * float(n - 1)) / float(n))
		width = clampf(width, STRIP_COMPACT_MIN_W, STRIP_NATURAL_W)
		species_container.add_theme_constant_override("h_separation", gap)
		for card in cards:
			_dress_card(card, width, true)
		await get_tree().process_frame
		await get_tree().process_frame
		if gen >= 0 and gen != _strip_generation:
			return
		cards = _class_cards()
		if cards.is_empty() or _strip_inside(cards, scroll):
			break
		usable -= float(gap) * 2.0
	# Pass 3: a viewport that still cannot hold the row keeps the scroll and the
	# overflow hint -- that pair is the honest door, never a silent clip.
	_announce_class_overflow()


## One card's minimum. Compact caps the description and wraps the stat lines,
## which is what keeps the card short enough to sit in the frame.
func _dress_card(card: Control, width: float, compact: bool) -> void:
	if card == null or not is_instance_valid(card):
		return
	card.custom_minimum_size = Vector2(width, STRIP_COMPACT_H if compact else STRIP_NATURAL_H)
	var desc := card.get_node_or_null("Margin/VBox/Desc") as Label
	if desc != null:
		# THE CUT IS TEXT, NOT AN ENGINE FLAG. `max_lines_visible` + an overrun
		# behaviour hides the rest of a long sentence behind a line cap, and the
		# receipt cannot read what the engine decided to keep -- the round-119 frame
		# was the only witness that the compact card cut "slowin..." mid-word.
		# The dress now spends the card's own lines and appends the ellipsis itself,
		# so the label's TEXT is what a reader sees and a leg can grade it.
		if not desc.has_meta("full_text"):
			desc.set_meta("full_text", desc.text)
		var full := str(desc.get_meta("full_text", desc.text))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		desc.max_lines_visible = -1
		if compact:
			desc.text = _desc_clamped(full, desc, _desc_width(card, width), STRIP_COMPACT_DESC_LINES)
		else:
			desc.text = full
		# Compact: hold the description at its lines so every card's stat block
		# starts on the same baseline. The spare height goes to the Push spacer
		# under the stats, which keeps every Select button on the card's foot.
		desc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if compact else Control.SIZE_EXPAND_FILL
		desc.custom_minimum_size.y = 60.0 if compact else 0.0
	var push := card.get_node_or_null("Margin/VBox/Push") as Control
	if push != null:
		push.visible = compact
	for leaf in ["ResourceLabel", "ArmorLabel", "SkillsLabel"]:
		var label := card.get_node_or_null("Margin/VBox/%s" % leaf) as Label
		if label == null:
			continue
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if compact else TextServer.AUTOWRAP_OFF
		label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	# Compact: hold the armor row at two lines so a card whose armor list
	# wraps (Cloth / Leather / Mail) is as tall as one that fits on one line
	# (Leather / Mail / Plate). The Push spacer spends the spare height, so
	# every card has one height and every Select button sits on its foot.
	var armor := card.get_node_or_null("Margin/VBox/ArmorLabel") as Label
	if armor != null:
		if compact:
			var font: Font = armor.get_theme_font("font")
			var fs: int = armor.get_theme_font_size("font_size")
			armor.custom_minimum_size.y = font.get_multiline_string_size(
				"Ag\nAg", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).y if font != null else float(fs * 3)
		else:
			armor.custom_minimum_size.y = 0.0



## The width the description really has inside a card of `width` (the card's own
## margin is authored in the scene, so read it rather than guessing a gutter).
func _desc_width(card: Control, width: float) -> float:
	var pad := 0.0
	var margin := card.get_node_or_null("Margin") as MarginContainer
	if margin != null:
		pad = float(margin.get_theme_constant("margin_left") + margin.get_theme_constant("margin_right"))
	return maxf(40.0, width - pad)


## `full` cut to at most `lines` lines at `avail` px, at a WORD boundary, with
## the ellipsis in the text. The whole sentence comes back when it fits, so a
## card that has room never wears a cut it does not need.
func _desc_clamped(full: String, label: Label, avail: float, lines: int) -> String:
	var font: Font = label.get_theme_font("font")
	var fs: int = label.get_theme_font_size("font_size")
	if font == null or avail <= 8.0 or lines <= 0:
		return full
	var budget: float = font.get_height(fs) * float(lines) + 1.0
	if font.get_multiline_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, avail, fs).y <= budget:
		return full
	var words := full.split(" ", false)
	var out := ""
	for i in range(words.size()):
		# A WORD IS NEVER BROKEN, neither trimmed nor wrapped. A word wider than the
		# card's own line cannot be drawn whole, so the cut stops BEFORE it instead of
		# letting the wrap split it across two lines.
		if font.get_string_size(words[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail + 0.5:
			break
		var cand: String = (out + " " + words[i]).strip_edges()
		if font.get_multiline_string_size(cand + "...", HORIZONTAL_ALIGNMENT_LEFT, avail, fs).y > budget:
			break
		out = cand
	# NOT EVEN ONE WORD FITS a line: the card cannot show a word without breaking
	# it, so it says "there is more text than I can show" and shows none of it. The
	# ellipsis alone is the honest answer; a fragment of a word never is.
	if out == "":
		return "..."
	return out + "..."
## True when every card's whole rect is inside the scroll's visible rect.
func _strip_inside(cards: Array, scroll: ScrollContainer) -> bool:
	var view := scroll.get_global_rect().grow(-1.0)
	for card in cards:
		if card == null or not is_instance_valid(card):
			continue
		if not view.encloses((card as Control).get_global_rect()):
			return false
	return true


## --- The body presentation (male / female) -------------------------------
## A playable identity is a species x class WORN BY A BODY. The six bodies are
## the species' canon rig at male/female proportions, and gear is ONE authored
## asset scaled to whichever is worn (GearMount), so the presentation belongs
## in creation, not in a cosmetic menu. A presentation the species has no
## authored body for is visibly unavailable: the same named door the rest of
## the game uses (BodyProfile.for_body) decides, and the picker never offers a
## choice the world cannot dress.
func _build_presentation_row() -> void:
	if _presentation_row != null and is_instance_valid(_presentation_row):
		_presentation_row.queue_free()
	_presentation_row = null
	var wrap := HBoxContainer.new()
	wrap.name = "BodyTypeRow"
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_theme_constant_override("separation", UIStyles.space("sm"))
	var cap := Label.new()
	cap.text = "BODY"
	cap.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	cap.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	wrap.add_child(cap)
	var tabs: Array = [
		{"id": "male", "name": "Male"},
		{"id": "female", "name": "Female"},
	]
	var row := UIStyles.create_tab_row(tabs, _on_body_type_selected)
	row.name = "Tabs"
	wrap.add_child(row)
	var i := 0
	for tab in tabs:
		var ptype := str(tab.get("id", ""))
		var btn := row.get_child(i) as Button
		i += 1
		if BodyProfile.for_body(selected_species_id, ptype) == null:
			btn.disabled = true
			btn.tooltip_text = "no %s body authored for %s" % [ptype, selected_species_id]
			UIStyles.apply_accessibility(btn, "%s body (unavailable)" % ptype.capitalize(),
				"no %s body is authored for %s" % [ptype, selected_species_id])
		else:
			UIStyles.apply_accessibility(btn, "%s body" % ptype.capitalize(),
				"wear the %s %s body" % [ptype, selected_species.display_name if selected_species else selected_species_id])
		btn.button_pressed = ptype == selected_body_type and not btn.disabled
	list_container.add_child(wrap)
	list_container.move_child(wrap, 2)
	_presentation_row = wrap


## A class strip taller than its window must SAY so. The 2026-12-08 play frame
## showed six human classes with four drawn, the rest below the fold, and no
## sign that anything was missing: the cards cannot shrink below their text, so
## scrolling is the only way through and this notice is its visible affordance.
## It names how many classes are off screen and the first few by name.
func _announce_class_overflow() -> void:
	var scroll := get_node_or_null("SpeciesScroll") as Control
	if scroll == null or species_container == null:
		return
	var hint := get_node_or_null("ClassOverflowHint") as Label
	if hint == null:
		hint = Label.new()
		hint.name = "ClassOverflowHint"
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.theme_type_variation = "CaptionLabel"
		hint.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hint.offset_left = -340
		hint.offset_right = 340
		# Sits ABOVE the selection summary line (-112..-84) so the notice and
		# the confirmation never draw over each other.
		hint.offset_top = -134
		hint.offset_bottom = -110
		UIStyles.set_live_region(hint)
		add_child(hint)

	# What can be READ is what the scroll actually shows: a card counts only
	# when its whole rect is inside the scroll's visible rect. Round 59's hint
	# named Cleric (a fully drawn card) and missed one below it, because the
	# old test compared only the bottom edge with a 24 px slack.
	var visible_ids: Dictionary = {}
	var view: Rect2 = scroll.get_global_rect().grow(-1.0)
	for child in species_container.get_children():
		var card := child as Control
		if card == null or not card.visible:
			continue
		if not view.encloses(card.get_global_rect()):
			continue
		var shown = card.get("cls")
		if shown != null:
			visible_ids[String(shown.id)] = true
	# The list is the CLASS CATALOG minus what is fully drawn, so a name can
	# neither repeat nor go missing: the data is the one source.
	var hidden_names: Array = []
	for cls in CharacterData.get_available_classes_for_species(selected_species_id):
		if not visible_ids.has(String(cls.id)):
			hidden_names.append(String(cls.display_name))

	hint.visible = not hidden_names.is_empty()
	if not hint.visible:
		# A strip that fits leaves NO text behind: a hidden label that still
		# says "5 classes below the fold" is a stale claim one visibility
		# flip away from being drawn (round 73).
		hint.text = ""
		return
	var named: Array = hidden_names.slice(0, 3)
	var suffix := "" if hidden_names.size() <= 3 else " and %d more" % (hidden_names.size() - 3)
	hint.text = "%d %s below the fold - scroll to see: %s%s" % [
		hidden_names.size(),
		"class" if hidden_names.size() == 1 else "classes",
		", ".join(named),
		suffix,
	]

## The tab row's handler. A presentation the species has no body for is
## refused by name and the previous choice stands -- never a silent default.
func _on_body_type_selected(body_type) -> void:
	var ptype := str(body_type).strip_edges()
	if ptype.is_empty():
		return
	if BodyProfile.for_body(selected_species_id, ptype) == null:
		GameLog.warn("CharacterSelect: no %s body authored for %s" % [ptype, selected_species_id])
		return
	selected_body_type = ptype


## The identity creation hands to the world. ONE builder, so a probe reads the
## same data Enter World would send without starting a session.
func _build_character_data() -> CharacterData:
	var data := CharacterData.new(selected_species_id, selected_class_id, player_name)
	data.species_data = selected_species
	data.class_data = selected_class
	data.body_type = selected_body_type
	# The home zone must NAME a real zone: a species may point at a zone that
	# is not authored, and a phantom zone_id on a live character is a dead end.
	# Resolve it against the zone catalog and fall back to the spawn zone.
	# (The data is now gated by the naming lint home_zone leg, so an unauthored
	# home zone is a lint failure, not a silent fallback.)
	var home_zone: String = selected_species.home_zone if selected_species else ""
	var boot_zone := _boot_zone(home_zone)
	data.zone_id = boot_zone if boot_zone != "" else "zone_starter_plains"
	return data


func _on_class_selected(class_id: String) -> void:
	selected_class_id = class_id
	selected_class = CharacterData.load_class(class_id)
	play_button.disabled = false
	# The picked CARD says so, and every other card says its own name again:
	# one visible answer to "what did I just tap", on the card tapped.
	for child in species_container.get_children():
		var card := child as Control
		if card == null:
			continue
		var cls = card.get("cls")
		var btn = card.get_node_or_null("Margin/VBox/SelectBtn")
		if cls == null or btn == null or not (btn is Button):
			continue
		var chosen: bool = String(cls.id) == class_id
		var button := btn as Button
		button.text = "Selected" if chosen else "Select"
		button.theme_type_variation = "PrimaryButton" if chosen else "GhostButton"
		# One painted answer on the sheet itself: the picked card wears a
		# gold-bordered plate (the theme factory, never a raw StyleBoxFlat),
		# every other card keeps the CardPanel variation.
		if chosen:
			card.add_theme_stylebox_override("panel",
				UIStyles.create_panel_style(UIStyles.COLORS.background_dark,
					UIStyles.COLORS.accent_gold, 2, "lg", "lg"))
		else:
			card.remove_theme_stylebox_override("panel")
	_refresh_selection_summary()


func _on_play_pressed() -> void:
	if selected_class_id == "" or selected_species_id == "":
		return
	if UIStyles.is_busy(play_button):
		return

	# Enter World starts a synchronous save on the lobby path, then the world
	# load runs behind the full-screen loading overlay. Name the wait on the
	# button and paint it before the work blocks the frame.
	var creating_for: String = GameManager.get_meta("creating_for_account", "") if GameManager else ""
	var busy_text: String = "Creating hero..." if creating_for != "" and AccountService else "Entering world..."
	UIStyles.set_busy(play_button, true, busy_text)
	await get_tree().process_frame

	# GM classes are filtered out by get_available_classes_for_species()
	# so non-admins can never select them. Server should still validate.

	var data := _build_character_data()

	# The confirmed-selection announce (cheap-pair loop): BOTH legs here
	# are creation paths (a fresh CharacterData either way), so Enter
	# World emits the declared signal. StarterKitService's tree relay
	# listens on it to mark the character fresh, which is how the
	# starting kit starts firing once per character instead of once per
	# boot (returning characters were collecting the kit again).
	character_confirmed.emit(data)

	# If we got here from the lobby "Create New" button, link the new
	# character to the current account and persist it; then go back to
	# the lobby. If we got here from the main menu path, go directly
	# to playing.
	if creating_for != "" and AccountService:
		data.character_id = "%s_%d" % [creating_for, Time.get_ticks_msec()]
		# Save to local characters.json first: the save boundary assigns
		# the unique roster name, and the account link records the SAME
		# name (a second "Hero" becomes "Hero 2" in both).
		_lobby_save_character(data, creating_for)
		AccountService.link_character(data.character_id, creating_for, {
			"name": data.display_name,
			"species_id": data.species_id,
			"class_id": data.class_id,
			"zone_id": data.zone_id,
		})
		GameLog.info("CharacterSelect: Linked new character %s (%s) to account %s" % [data.character_id, data.display_name, creating_for])
		# Signal Lobby._ready() to auto-select and play this character
		GameManager.set_meta("last_character_id", data.character_id)
		GameManager.set_meta("creating_for_account", "")
		GameManager.change_state(GameManager.GameState.LOBBY)
		return

	# Direct play from main menu (offline/single-player flow)
	GameManager.selected_character_data = data
	GameManager.change_state(GameManager.GameState.PLAYING)

# TAB = focus navigation (accessibility). _auto_select/_auto_play
# remain as methods for headless tests, but no longer bound to keys.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_TAB:
			# Focus cycling lives on A11yService (one implementation for
			# every menu; prd-accessibility.md sec 8 disposition).
			# `shift_pressed`, and a step the service made is consumed so
			# the engine does not move again (see main_menu.gd).
			var vp := get_viewport()
			var before := vp.gui_get_focus_owner()
			if event.shift_pressed:
				A11yService.focus_prev()
			else:
				A11yService.focus_next()
			if vp.gui_get_focus_owner() != before:
				vp.set_input_as_handled()


func _auto_select() -> void:
	# print removed: print("[CHAR_SELECT] _auto_select called, selected_species_id=", selected_species_id)
	if selected_species_id == "":
		# Select first species
		var all_species = CharacterData.get_all_species()
	# print removed: print("[CHAR_SELECT] all_species count=", all_species.size() if all_species else 0)
		if all_species and not all_species.is_empty():
			var first = all_species[0]
	# print removed: print("[CHAR_SELECT] first species id=", first.id)
			_on_species_card_selected(first.id)
			# Select first class after species
			await get_tree().process_frame
			await get_tree().process_frame
			var all_classes = CharacterData.get_available_classes_for_species(selected_species_id)
	# print removed: print("[CHAR_SELECT] all_classes count=", all_classes.size() if all_classes else 0)
			if all_classes and not all_classes.is_empty():
				var first_class = all_classes[0]
	# print removed: print("[CHAR_SELECT] first class id=", first_class.id)
				_on_class_selected(first_class.id)

func _auto_play() -> void:
	if not play_button.disabled:
		_on_play_pressed()


func _get_registry() -> Node:
	if get_tree() == null:
		return null
	return get_tree().root.get_node_or_null("AdapterRegistry")

func _get_store() -> PersistenceStore:
	var reg := _get_registry()
	if reg == null:
		GameLog.warn("CharacterSelect: AdapterRegistry not found")
		return null
	var store: PersistenceStore = reg.get_persistence("characters")
	if store == null:
		GameLog.warn("CharacterSelect: characters store not registered")
	return store

func _lobby_save_character(data: CharacterData, _account_id: String) -> void:
	# Save character blob to AdapterRegistry characters store
	var store := _get_store()
	if store == null:
		return

	# Load existing characters for this account
	var key := "account:%s" % _account_id
	var rows = store.query("SELECT value FROM kv WHERE key = $1", [key])
	var by_account: Dictionary = {}
	if not rows.is_empty():
		var raw = rows[0].get("value", "")
		if raw != "":
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				by_account = parsed

	var list: Array = by_account.get(_account_id, [])
	# A display name is unique within the roster. The first holder keeps the
	# base; a duplicate keeps the base and appends " 2", " 3", ... The
	# account link records the SAME name (this runs before it).
	var existing_names: Array = []
	for blob in list:
		if blob is Dictionary:
			existing_names.append(str(blob.get("display_name", "")))
	data.display_name = CharacterData.unique_display_name(data.display_name, existing_names)
	list.append(data.to_dict())
	by_account[_account_id] = list

	var json = JSON.stringify(by_account)
	store.execute("DELETE FROM kv WHERE key = $1", [key])
	store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])


func _apply_button_styles() -> void:
	# CTA hierarchy (play-test round 8, item 7): Enter World is THE
	# forward action -- Synmergia green, large, unmistakable. Back is a
	# neutral secondary. Card buttons say "Select" (a selection, not a
	# jump into the world); Enter World is what enters the world.
	play_button.custom_minimum_size = Vector2(340, 64)
	UIStyles.apply_cta_button(play_button)
	back_button.custom_minimum_size = Vector2(180, 64)
	UIStyles.ensure_theme(back_button)
	back_button.theme_type_variation = "GhostButton"
	back_button.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))

func _on_back_pressed() -> void:
	# If we were routed here from the lobby "Create New" flow, return
	# to the lobby. Otherwise, fall back to the main menu (legacy path).
	var creating_for: String = GameManager.get_meta("creating_for_account", "") if GameManager else ""
	if creating_for != "" and GameManager:
		GameManager.set_meta("creating_for_account", "")
		GameManager.change_state(GameManager.GameState.LOBBY)
		return
	get_tree().change_scene_to_file("res://ui/menus/main_menu.tscn")


## The ZONE a character boots into for `zone_id`, or "" when the name is
## neither a zone nor a live room. A character saved inside a dungeon carries
## `instance_1`, which no zone catalog can answer -- `ZoneManager.boot_zone_id`
## resolves it to the room's base zone, and the filesystem fallback keeps the
## menu usable when DataService is absent (the CharacterData pattern).
func _boot_zone(zone_id: String) -> String:
	var id := str(zone_id).strip_edges()
	if id == "":
		return ""
	var zm := get_node_or_null(NodePath("/root/ZoneManager"))
	if zm != null and zm.has_method("boot_zone_id"):
		var boot := str(zm.boot_zone_id(id))
		if boot != "":
			return boot
	if DataService != null:
		return id if DataService.get_zone(id) != null else ""
	return id if ResourceLoader.exists("res://data/zones/%s.tres" % id) else ""
