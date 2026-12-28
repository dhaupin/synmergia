## SkyAlmanacUI -- the Concord's sky almanac (labs/prd-psy.md section 7)
##
## Shows TODAY: the four windows, which glyphs the tribe has revealed,
## observer counts vs the reveal threshold, the current window's Sign
## lore, and whether tomorrow's Ancient is unlocked. The tribal gap is
## the point -- "?" slots are an invitation to go watch the sky
## together, and the almanac never shows un-revealed glyphs.
##
## Hotkey: V (Skyward "V"iew). Registered in MenuManager + HudHotkeys.
extends "res://ui/components/ui_panel.gd"

class_name SkyAlmanacUI

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const WorldRegistry = preload("res://core/frame/srv/world_registry.gd")
## The schedule primitive the DOCK reads (FerryService): the page
## calls the same math so chart and dock cannot disagree -- one
## derivation, two readers (the S14.5 one-law cleanup).
const FerrySchedule = preload("res://core/frame/srv/ferry_schedule.gd")

const WINDOW_HOURS: Array[String] = ["00-06", "06-12", "12-18", "18-24"]
## The first column of a window row: one fixed width, so the four ranges
## line up whether the row carries the gold "Now" marker or not.
const HOURS_COLUMN_W: float = 76.0
## The shared drag-scroll body (touch + mouse drag, the palette scrollbar):
## the page carried a bare ScrollContainer, the one body that did not wear it.
const DragScroll = preload("res://ui/components/drag_scroll.gd")

var _day_label: Label
var _rows: VBoxContainer
var _lore_label: Label
## The current window's Sign icon and name (icons/signs/<name>.png through
## SignProfile.icon_path), leading the lore block. The icon hides when the Sign
## has no resolvable icon.
var _sign_icon: TextureRect
var _sign_name: Label
var _door_label: Label
var _blessed_label: Label
var _acts_rows: VBoxContainer
var _watch_btn: Button
var _chronicle_btn: Button
var _refresh_btn: Button

## The moon page (S16.5, prd-multiworld sec 4): the blank page fills
## with the same closed-form math the Moon Gate reads -- where the
## moon IS, how aligned the sky is, when the next window opens. The
## chart and the stone can never disagree: one derivation, two
## readers.
var _moon_title: Label
var _moon_rows: VBoxContainer
var _sail_rows: VBoxContainer
var _registry = null


func _ready() -> void:
	super._ready()
	set_title("Sky Almanac")
	set_panel_size(Vector2(520, 620))
	refresh()

	# Re-pull SignService truth every time the almanac opens so the
	# rows are live at open (not only at boot).
	panel_opened.connect(refresh)


func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

	# The almanac is a long page (four windows, lore, moon, sailing, acts,
	# three actions). One scroll body keeps the 520x620 board inside the
	# 1280x720 frame instead of growing past its bottom edge.
	var page := DragScroll.new()
	page.name = "AlmanacScroll"
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(page)
	# Reserve the scrollbar's lane so long rows do not clip under the bar.
	var gutter := MarginContainer.new()
	gutter.name = "AlmanacGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	page.add_child(gutter)
	var body := VBoxContainer.new()
	body.name = "AlmanacBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UIStyles.space("sm"))
	gutter.add_child(body)

	# The first page carries the same heading as the other three: the day
	# line alone under the title read as a caption with no section.
	body.add_child(_section_heading("The Windows", "WindowsHeading"))
	_day_label = Label.new()
	_day_label.name = "DayLabel"
	_day_label.theme_type_variation = "CaptionLabel"
	body.add_child(_day_label)

	_rows = VBoxContainer.new()
	_rows.name = "WindowRows"
	_rows.add_theme_constant_override("separation", UIStyles.space("sm"))
	body.add_child(_rows)

	body.add_child(HSeparator.new())

	# The lore wraps and takes only the height it needs: the old 84 px floor
	# left a blank block under a one-line "The sky is quiet.". The current
	# Sign's painted icon and name lead the block (SignProfile.icon_path); the
	# icon hides when the Sign has no icon that resolves.
	var lore_row := HBoxContainer.new()
	lore_row.name = "LoreRow"
	lore_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	body.add_child(lore_row)
	_sign_icon = TextureRect.new()
	_sign_icon.name = "SignIcon"
	_sign_icon.custom_minimum_size = Vector2(48, 48)
	_sign_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sign_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sign_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_sign_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sign_icon.visible = false
	lore_row.add_child(_sign_icon)
	var lore_text := VBoxContainer.new()
	lore_text.name = "LoreText"
	lore_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lore_text.add_theme_constant_override("separation", UIStyles.space("xs"))
	lore_row.add_child(lore_text)
	_sign_name = Label.new()
	_sign_name.name = "SignName"
	_sign_name.text = ""
	_sign_name.theme_type_variation = "CaptionLabel"
	_sign_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sign_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sign_name.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_sign_name.visible = false
	lore_text.add_child(_sign_name)
	_lore_label = _line("", UIStyles.COLORS.text_secondary)
	_lore_label.name = "LoreLabel"
	lore_text.add_child(_lore_label)

	body.add_child(HSeparator.new())

	_door_label = _line("", UIStyles.COLORS.text_primary)
	_door_label.name = "DoorLabel"
	body.add_child(_door_label)

	_blessed_label = _line("", UIStyles.COLORS.text_primary)
	_blessed_label.name = "BlessedLabel"
	body.add_child(_blessed_label)

	body.add_child(HSeparator.new())

	# The moon page (prd-multiworld sec 4): "the almanac gets a moon
	# page that has been blank since forever". It reads the lattice
	# live at open/refresh -- where the moon is, how the sky aligns,
	# when the next window opens.
	_moon_title = _section_heading("The Moon Page", "MoonHeading")
	body.add_child(_moon_title)

	_moon_rows = VBoxContainer.new()
	_moon_rows.add_theme_constant_override("separation", UIStyles.space("xs"))
	body.add_child(_moon_rows)

	body.add_child(HSeparator.new())

	# The sailing page (prd-ocean-depths sec 9: "the almanac gets a
	# sailing page"): the ferry's own declaration, read live -- when
	# the next boat casts off and how long the crossing takes. Closed
	# form off the Concord day, like the moon: chart and dock agree.
	var sail_title := _section_heading("The Sailing Page", "SailingHeading")
	body.add_child(sail_title)

	_sail_rows = VBoxContainer.new()
	_sail_rows.add_theme_constant_override("separation", UIStyles.space("xs"))
	body.add_child(_sail_rows)

	body.add_child(HSeparator.new())

	# Concord Chronicle (labs/prd-psy.md section 5): the acts and
	# chapters the tribe has recorded. The whole page already scrolls, so
	# the list sits straight in the body: it used to ride a second, 118 px
	# scroll box nested inside the page scroll (two scroll laws for one page).
	var acts_label := _section_heading("The Concord Chronicle", "ChronicleHeading")
	body.add_child(acts_label)

	_acts_rows = VBoxContainer.new()
	_acts_rows.name = "ActsRows"
	_acts_rows.add_theme_constant_override("separation", UIStyles.space("xs"))
	_acts_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_acts_rows)

	body.add_child(HSeparator.new())

	# "Watch the sky": records THIS player's insight for the current
	# window from anywhere (the almanac is your far-gaze). This is the
	# same truth the Concord Stone records -- remote players pay the
	# same tribal price (one gaze per window).
	# The three actions share one footer row in the panel's button families:
	# the forward verb is the green PrimaryButton, the Chronicle shelf the
	# gold GoldButton and Refresh the quiet GhostButton. They were three bare
	# stock Buttons stacked full-width down the page.
	var actions := HBoxContainer.new()
	actions.name = "AlmanacActions"
	actions.add_theme_constant_override("separation", UIStyles.space("sm"))
	body.add_child(actions)

	_watch_btn = create_accessible_button("Watch the sky",
		"Record your observation of the current window (works wherever the almanac opens)")
	_watch_btn.name = "WatchButton"
	_watch_btn.theme_type_variation = "PrimaryButton"
	_watch_btn.pressed.connect(_on_watch_pressed)
	actions.add_child(_watch_btn)

	_chronicle_btn = create_accessible_button("Open the Chronicle",
		"Read the acts and chapters the tribe has recorded (J)")
	_chronicle_btn.name = "ChronicleButton"
	_chronicle_btn.theme_type_variation = "GoldButton"
	_chronicle_btn.pressed.connect(_on_chronicle_pressed)
	actions.add_child(_chronicle_btn)

	_refresh_btn = create_accessible_button("Refresh",
		"Re-read the windows, the moon page and the sailing page")
	_refresh_btn.name = "RefreshButton"
	_refresh_btn.theme_type_variation = "GhostButton"
	_refresh_btn.pressed.connect(refresh)
	actions.add_child(_refresh_btn)


## One section heading for the almanac's four pages: the same gold and the same
## rung on every one. The Moon and Sailing pages were muted body text wrapped
## in "--" dashes while the Chronicle was gold, so one page carried three
## heading styles.
func _section_heading(text: String, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return label


## One clear law for every rebuilt list on the page. queue_free() alone leaves the
## old rows IN the container until the end of the frame, so a second refresh in
## the same frame (panel_opened plus a Watch press) appended a duplicate set
## behind them and a row count read twice what the page draws.
func _clear_box(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


## A wrapped body line. The window, moon and sailing rows were plain Labels
## with no wrap, so a long sign name or route drew past its column to the
## panel edge and under the scroll bar. Every dynamic line wraps to the page.
func _line(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", color)
	return label


## Hand off to the dedicated Chronicle reader (J): the almanac block
## stays the readable minimum, the panel is the shelf.
func _on_chronicle_pressed() -> void:
	if MenuManager == null:
		return
	close()
	MenuManager.toggle_menu("chronicle")


## The far-gaze: record this player's insight for the current window
## without standing at a stone (the button the almanac exists for).
## PlayerManager.get_local_player is the local-player source used by
## the HUD; in headless/script mode the fallback id keeps the panel
## testable. Then refresh() rebuilds the rows from SignService truth.
func _on_watch_pressed() -> void:
	if SignService == null:
		return
	var player_id := "almanac_observer"
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_method("get_local_player"):
		var local = pm.get_local_player()
		if local != null and "entity_id" in local:
			var eid := str(local.entity_id)
			if not eid.is_empty():
				player_id = eid
	var result: Dictionary = SignService.record_insight(player_id)
	var ok := bool(result.get("ok", false))
	if NotificationService != null:
		var msg := ""
		if not ok:
			msg = "The sky is unreadable right now."
		elif str(result.get("reason", "")) == "already recorded":
			msg = "You have already marked this window. %d watching." % int(result.get("observers", 1))
		elif bool(result.get("revealed_now", false)):
			msg = "Your gaze completes the Concord: the glyph is shared knowledge."
		else:
			msg = "You mark the current window. %d of %d watching." % [int(result.get("observers", 0)), int(SignService.REVEAL_OBSERVERS)]
		NotificationService.notify(
			NotifKind.SIGN_INSIGHT_RECORDED,
			msg,
			"SkyAlmanacUI",
			"almanac:watch:%s:%s" % [player_id, str(result.get("reason", "ok"))],
			{"player_id": player_id, "observers": int(result.get("observers", 0))},
			player_id
		)
	refresh()


## Rebuild the whole panel from SignService truth. Never shows
## un-revealed glyphs -- the almanac honors the tribal rule.
func refresh() -> void:
	if SignService == null:
		return
	SignService.ensure_initialized()
	var w: Dictionary = SignService.get_current_window()
	var glyphs: Array[String] = SignService.get_revealed_glyphs()
	var day: int = int(w.get("day_index", 0))
	var cur_win: int = int(w.get("window_index", 0))

	_day_label.text = "Day %d -- the Concord watches four windows" % day

	_clear_box(_rows)

	for i in SignService.WINDOWS_PER_DAY:
		var row := HBoxContainer.new()
		row.name = "WindowRow_%d" % i
		row.add_theme_constant_override("separation", UIStyles.space("sm"))
		var hours := Label.new()
		# A caption column: the range is a label, not body copy competing
		# with the sign sentence for the same weight.
		hours.name = "WindowHours"
		hours.theme_type_variation = "CaptionLabel"
		hours.custom_minimum_size.x = HOURS_COLUMN_W
		hours.text = WINDOW_HOURS[i] if i < WINDOW_HOURS.size() else "??"
		var sign_name := _sign_name_for(day, i)
		var glyph_text: String = str(glyphs[i]) if i < glyphs.size() else "?"
		var glyph_label := Label.new()
		glyph_label.name = "WindowGlyph"
		# The sentence wraps in its own column. It used to be one unwrapped
		# Label with the marker appended: the longest row ("The Wandering
		# Grove ... <- now") ran from the hours column to the panel edge and
		# drew over the scroll bar (1280x720 frame).
		glyph_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		glyph_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if glyph_text == "?":
			# Rumor: count without revealing.
			var obs := _observer_count_for(day, i)
			glyph_label.text = "sign of %s -- glyph unknown (%d watching)" % [sign_name, obs]
			glyph_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		else:
			glyph_label.text = "%s -- glyph '%s'" % [sign_name, glyph_text]
			glyph_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
		row.add_child(hours)
		row.add_child(glyph_label)
		if i == cur_win:
			# The current window is a gold caption chip at the row's end.
			# Inside the sentence it sat after the wrap point, so it was the
			# first thing lost when the row ran out of room.
			var now_label := Label.new()
			now_label.name = "NowMarker"
			now_label.text = "Now"
			now_label.theme_type_variation = "CaptionLabel"
			now_label.size_flags_horizontal = Control.SIZE_SHRINK_END
			now_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			now_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
			row.add_child(now_label)
		_rows.add_child(row)

	# Lore block: current window's Sign (only what's already public).
	var sid := str(w.get("sign_id", ""))
	var sign = SignService._signs.get(sid) if sid != "" else null
	if sign != null:
		var lore := str(sign.description)
		var hint := str(sign.observation_hint)
		if not hint.is_empty():
			lore += "\nReading: " + hint
		_lore_label.text = lore
	else:
		_lore_label.text = "The sky is quiet."
	var sign_path: String = str(sign.icon_path) if sign != null else ""
	var sign_tex: Texture2D = IconResolver.try_icon(sign_path) if sign_path != "" else null
	if _sign_icon != null and is_instance_valid(_sign_icon):
		_sign_icon.texture = sign_tex
		_sign_icon.visible = sign_tex != null
	if _sign_name != null and is_instance_valid(_sign_name):
		_sign_name.text = str(sign.display_name) if sign != null else ""
		_sign_name.visible = sign != null and _sign_name.text != ""

	# Door state for TODAY + tomorrow (the payoff the tribe works toward).
	var tomorrow := day + 1
	var today_open: bool = SignService.is_ancient_unlocked(day)
	var tomorrow_open: bool = SignService.is_ancient_unlocked(tomorrow)
	if tomorrow_open:
		_door_label.text = "Tomorrow's Ancient: UNLOCKED. The door will know its name."
		_door_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
	elif today_open:
		_door_label.text = "Today's Ancient stands open -- pay the debt a visit."
		_door_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
	else:
		_door_label.text = "Tomorrow's Ancient: sealed. Reveal all four glyphs to turn the key."
		_door_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)

	# Daily Class Blessing (prd-psy.md section 8): who the wheel named,
	# and whether the day is earned (no solve, no buff).
	var blessed_id: String = SignService.get_blessed_class_id(day)
	var blessed_name := blessed_id
	if DataService != null:
		var cls = DataService.get_character_class(blessed_id)
		if cls != null:
			blessed_name = str(cls.display_name)
	var damage_pct := int((SignService.BLESSED_DAMAGE_MULTIPLIER - 1.0) * 100.0)
	var heal_pct := int((SignService.BLESSED_HEAL_MULTIPLIER - 1.0) * 100.0)
	var xp_pct := int((SignService.BLESSED_XP_MULTIPLIER - 1.0) * 100.0)
	if SignService.is_blessing_active(day):
		_blessed_label.text = "Blessed today: (*) %s (+%d%% damage, +%d%% heal, +%d%% XP, +%d effective levels) -- that sigil rides their name all day" % [blessed_name, damage_pct, heal_pct, xp_pct, SignService.BLESSED_LEVEL_BONUS]
		_blessed_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	else:
		_blessed_label.text = "Tomorrow's wheel names %s -- if the tribe turns the key." % blessed_name
		_blessed_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)

	# The moon page: the same math the Moon Gate reads, derived live.
	# Nothing here is stored -- where the moon is, how aligned the sky
	# is, and when the next window opens are all functions of the
	# epoch (the clock you wind once). The page is the far-gaze's
	# chart: it names the window the Gate will honor.
	_refresh_moon_page(day)

	# The sailing page: the ferry's schedule derived live (sec 9).
	_refresh_sailing_page(day)

	# Concord Chronicle (labs/prd-psy.md section 5): acts + chapters the
	# tribe has recorded. Unrecorded chapters read as the act's frame,
	# never the lesson -- the Chronicle withholds what no door has paid
	# for, same honesty as the tribal glyph rule.
	if _acts_rows == null:
		return
	_clear_box(_acts_rows)
	if ActsService != null:
		ActsService.ensure_initialized()
		var act_ids: Array = ActsService.get_acts().keys()
		act_ids.sort()
		for aid in act_ids:
			var act = ActsService.get_act(str(aid))
			if act == null:
				continue
			var recorded: int = ActsService.get_recorded_chapters(str(aid)).size()
			var total: int = act.get_chapter_count()
			if recorded >= total and total > 0:
				_acts_rows.add_child(_line("%s -- complete" % str(act.display_name), UIStyles.COLORS.success))
			else:
				_acts_rows.add_child(_line(act.get_summary(recorded), UIStyles.COLORS.text_primary))
			for view in ActsService.get_act_chapter_views(str(aid)):
				if view.recorded:
					_acts_rows.add_child(_line(view.get_record_line(), UIStyles.COLORS.text_secondary))
				else:
					_acts_rows.add_child(_line("%d. [not yet recorded]" % int(view.index), UIStyles.COLORS.text_secondary))
	# An empty shelf says so instead of leaving a heading over blank space.
	if _acts_rows.get_child_count() == 0:
		_acts_rows.add_child(_line("No act is recorded yet. Watch the sky to open the first chapter.", UIStyles.COLORS.text_secondary))


## The moon page rows (S16.5). The moon's declaration carries its own
## lore; the page reads the sky live and reports what the Gate's law
## will decide. Window math: WorldRegistry.window_favorability (the
## Gate's threshold is the gate's business -- the chart shows the
## alignment itself, plus the next window the Gate's threshold
## implies).
func _refresh_moon_page(day: int) -> void:
	if _moon_rows == null:
		return
	_clear_box(_moon_rows)
	var reg = _moon_registry()
	var moon = reg.get_world("moon") if reg != null else null
	if reg == null or moon == null:
		_moon_rows.add_child(_line("The moon is not on any chart.", UIStyles.COLORS.text_secondary))
		return
	var main_w = reg.get_world("main")
	var epoch: float = _moon_epoch_days()

	# Where is it: closed-form orbit position (meters, world frame).
	var pos: Vector3 = WorldRegistry.orbit_position(moon, epoch)
	var pos_text := "The pale stone does not move."
	if pos != Vector3.ZERO:
		pos_text = "The pale stone stands %.0f km out, on its %.1f-day walk." % [pos.length() / 1000.0, float(moon.orbit_period_days)]
	_moon_rows.add_child(_line(pos_text, UIStyles.COLORS.text_primary))

	# The sky alignment (the Gate's window law reads the same number).
	var fav: float = WorldRegistry.window_favorability(main_w, moon, epoch)
	var fav_text := ""
	var fav_color: Color = UIStyles.COLORS.text_secondary
	if fav <= 0.25:
		fav_text = "The sky aligns (%.0f%%) -- the gate will take you." % [(1.0 - fav) * 100.0]
		fav_color = UIStyles.COLORS.success
	elif fav >= 0.75:
		fav_text = "The sky is against it (%.0f%% aligned)." % [(1.0 - fav) * 100.0]
		fav_color = UIStyles.COLORS.text_secondary
	else:
		fav_text = "The sky leans your way (%.0f%% aligned) -- soon." % [(1.0 - fav) * 100.0]
		fav_color = UIStyles.COLORS.warning
	_moon_rows.add_child(_line(fav_text, fav_color))

	# The next window (same search the Gate's refusal message uses).
	var next_e: float = WorldRegistry.next_transfer_window(main_w, moon, epoch, 0.25)
	var next_text := "No window opens within the chart's horizon."
	var next_color: Color = UIStyles.COLORS.text_secondary
	if next_e >= 0.0:
		var days_ahead: float = maxf(next_e - epoch, 0.0)
		var day_of: int = day + int(ceil(days_ahead))
		next_text = "Next favorable window: Day %d (%.1f days out)." % [day_of, days_ahead]
		next_color = UIStyles.COLORS.accent_gold
	_moon_rows.add_child(_line(next_text, next_color))

	# The mystery hook (prd-multiworld sec 4): the page has been blank
	# since forever; the lore is the moon's own declaration. One day
	# someone fills it -- the chart already tells them when to go.
	var lore := str(moon.lore).strip_edges()
	if lore != "":
		_moon_rows.add_child(_line(lore, UIStyles.COLORS.text_secondary))


## The moon page's registry: lazy, per-panel, frame primitive.
func _moon_registry():
	if _registry == null:
		_registry = WorldRegistry.new()
		_registry.load_worlds()
	return _registry


## The moon page reads the same canonical epoch as the Gate and the
## sky (SignService.sky_epoch_days -- override-aware).
func _moon_epoch_days() -> float:
	if SignService != null and SignService.has_method("sky_epoch_days"):
		return SignService.sky_epoch_days()
	return float(Time.get_unix_time_from_system()) / 86400.0


## The sailing page rows (prd-ocean-depths sec 9). The ferry's own
## declaration carries its schedule -- closed form off the Concord
## day, exactly like the moon's orbit -- so the chart and the dock
## can never disagree: one declaration, two readers (the almanac now,
## the FerryService when it sails). No scheduled ferry = the page
## stays honest: the tide table is blank.
func _refresh_sailing_page(day: int) -> void:
	if _sail_rows == null:
		return
	_clear_box(_sail_rows)
	var ferries := _sail_ferries()
	if ferries.is_empty():
		_sail_rows.add_child(_line("The tide table is blank. No ferry runs a schedule yet.", UIStyles.COLORS.text_secondary))
		return
	# EVERY scheduled vessel gets its own block (the Pans Runner
	# taught the page its lesson: one row per ferry, the scan order
	# never decides which run exists for the chart).
	for ferry in ferries:
		_sail_rows.add_child(_line("%s: %s (%d cast-offs a day)" % [str(ferry["name"]), str(ferry["route"]), int(ferry["per_day"])], UIStyles.COLORS.text_primary))
		_sail_rows.add_child(_line("The crossing takes %.0f minutes -- the current does the rowing." % [float(ferry["cross_h"]) * 60.0], UIStyles.COLORS.text_secondary))
		var dep: Dictionary = ferry["dep"]
		if bool(dep.get("departing", false)):
			_sail_rows.add_child(_line("CASTING OFF NOW -- be on the dock.", UIStyles.COLORS.success))
		else:
			_sail_rows.add_child(_line("Next cast-off: Day %d, %.2f h into the day (%.1f h from now)." % [day + int(dep.get("day_offset", 0)), float(dep.get("hour", 0.0)), float(dep.get("in_h", 0.0))], UIStyles.COLORS.accent_gold))
	_sail_rows.add_child(_line("The first ride always takes the water. After that, the wake remembers you.", UIStyles.COLORS.text_secondary))


## The scheduled ferries: every vehicle that declares a route + a
## per-day count (data/vehicles scan -- the almanac is a chart, not a
## service; it reads the declarations directly, like the moon page
## reads the worlds). Export-safe scan: the pack stores .tres as
## .res + .tres.remap.
const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

func _sail_ferries() -> Array:
	var out: Array = []
	for p in ResourceScan.list_resources("res://data/vehicles"):
		var v = load(p)
		if v != null and "ferries_per_day" in v and int(v.ferries_per_day) > 0 \
				and v.route_gateways != null and v.route_gateways.size() >= 2:
			out.append(_ferry_row(v))
	return out


## The FULL route reads gateway-by-gateway (village center -- nexus
## central -- capitol pier), so every called leg shows on the page --
## the probe (probe_ocean J) pins all of them.
func _ferry_row(v) -> Dictionary:
	var route: String = ""
	if v.route_gateways != null:
		for i in range(v.route_gateways.size()):
			var leg: String = str(v.route_gateways[i])
			if i > 0:
				route += " -- "
			route += leg.trim_prefix("waypoint_").replace("_", " ")
	return {
		"name": str(v.display_name),
		"route": route,
		"per_day": int(v.ferries_per_day),
		"cross_h": float(v.crossing_hours),
		"dep": FerrySchedule.next_departure(int(v.ferries_per_day), float(v.first_departure_hour), _moon_epoch_days()),
	}


func _sign_name_for(day: int, window: int) -> String:
	if SignService == null:
		return "none"
	var s = SignService.sign_for_window(day, window)
	return str(s.display_name) if s != null else "none"


func _observer_count_for(day: int, window: int) -> int:
	if SignService == null:
		return 0
	return SignService._observer_count(day, window)
