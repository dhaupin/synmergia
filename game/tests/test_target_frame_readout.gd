## test_target_frame_readout - what the target frame SAYS, and what its bars
## actually paint.
##
## The frame is the one piece of HUD a player reads in every fight, so this
## gate measures it the way a player does: a mounted frame, a payload, and the
## names, numbers and styleboxes that come out.
##
## Four defects it exists to stop coming back:
##
## 1. **A health fill is a STYLEBOX.** The frame shipped
##    `_hp_bar.add_theme_color_override("fill", COLORS.warning)` to turn the
##    bar yellow as the target weakened. A ProgressBar reads `fill` as a
##    StyleBox; the colour landed in a slot nothing reads, so a target at 5
##    percent and a target at 100 percent painted the same green.
## 2. **An empty bar needs a trough.** `apply_bar_styles` defaults the trough
##    to TRANSPARENT, so a nearly dead target was a sliver of colour on the
##    world with no slot around it.
## 3. **`show_level` is authored and was unread.** Six of the eight shipped
##    records say `show_level = false` (an ankh, a loot bag, a dwelling, a
##    gateway, an NPC, the bout stone); the frame drew "Lv.1" over all of them.
## 4. **Mana was invented.** No producer in the tree writes a `mana` key, and
##    the frame defaulted to 50/50, so every enemy showed a blue bar and
##    "MP: 50 / 50" that no body owned.
##
## Plus the integrator's own path: `HudIntegrator._on_target_updated` calls
## `update_target()` when the frame has one, and it did not, so that call was
## a silent no-op.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_target_frame_readout
##
## Exit 0 = every leg holds.
extends SceneTree

const FRAME_PATH := "res://ui/components/target_frame.gd"
const BOSS_PATH := "res://ui/components/boss_health_bar.gd"
const TARGET_DIR := "res://data/targets"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	# A run that mounts nothing must not read as green.
	_assert(_pass + _fail >= 24, "the whole gate ran (%d legs)" % (_pass + _fail))
	print("")
	print("TargetFrameReadout: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


## WCAG relative luminance of a colour.
func _luminance(c: Color) -> float:
	var out: float = 0.0
	var channels := [c.r, c.g, c.b]
	var weights := [0.2126, 0.7152, 0.0722]
	for i in range(3):
		var v: float = channels[i]
		v = v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
		out += v * weights[i]
	return out


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	var hi: float = maxf(la, lb)
	var lo: float = minf(la, lb)
	return (hi + 0.05) / (lo + 0.05)


func _style_colour(bar: ProgressBar, slot: String) -> Color:
	var style := bar.get_theme_stylebox(slot)
	if style is StyleBoxFlat:
		return style.bg_color
	return Color(0, 0, 0, 0)


func _run() -> void:
	var script = load(FRAME_PATH)
	_assert(script != null, "the target frame script loads")
	if script == null:
		return
	var frame: Node = script.new()
	root.add_child(frame)
	await process_frame
	_assert(frame.has_method("set_target"), "a real frame is in the tree")
	_assert(not frame.visible and not frame.is_processing(),
		"a hidden target frame runs no per-frame _process")

	var panel: Color = UIStyles.COLORS.background_dark

	# == 1. The identity readout ==========================================
	frame.set_target({
		"id": "boar", "schema_id": "enemy", "name": "Thistle Boar",
		"level": 7, "health": 30, "max_health": 60, "relation": "hostile",
	})
	await process_frame
	_assert(frame.visible, "an acquired target shows the frame")
	_assert(frame.is_processing(), "showing the frame starts its _process")
	_assert(frame._name_label.text == "Thistle Boar",
		"the name is the payload's name ('%s')" % frame._name_label.text)
	_assert(frame._level_label.text == "Lv.7",
		"the level is the payload's level ('%s')" % frame._level_label.text)
	_assert(frame._hp_label.text == "HP: 30 / 60",
		"the readout carries the real numbers ('%s')" % frame._hp_label.text)
	_assert(int(frame._hp_bar.value) == 30 and int(frame._hp_bar.max_value) == 60,
		"the bar's value and max are the target's (%d / %d)" % [
			int(frame._hp_bar.value), int(frame._hp_bar.max_value)])

	# == 2. The fill is a stylebox, and it tracks the health band =========
	_assert(_style_colour(frame._hp_bar, "fill").is_equal_approx(UIStyles.COLORS.warning),
		"30 of 60 (half health) paints the WARNING fill (%s)" % str(_style_colour(frame._hp_bar, "fill")))
	frame.set_target({
		"id": "boar", "schema_id": "enemy", "name": "Thistle Boar",
		"level": 7, "health": 60, "max_health": 60,
	})
	await process_frame
	_assert(_style_colour(frame._hp_bar, "fill").is_equal_approx(UIStyles.COLORS.success),
		"a full target paints the SUCCESS fill (%s)" % str(_style_colour(frame._hp_bar, "fill")))
	frame.update_health(9, 60)
	_assert(_style_colour(frame._hp_bar, "fill").is_equal_approx(UIStyles.COLORS.error),
		"9 of 60 paints the ERROR fill (%s)" % str(_style_colour(frame._hp_bar, "fill")))

	# The negative control for the dead law as it shipped: a ProgressBar whose
	# only styling is the old colour override still answers the default fill.
	var probe := ProgressBar.new()
	root.add_child(probe)
	probe.add_theme_color_override("fill", UIStyles.COLORS.error)
	var probe_fill := _style_colour(probe, "fill")
	_assert(not probe_fill.is_equal_approx(UIStyles.COLORS.error),
		"the old colour override is inert: 'fill' is read as a STYLEBOX (%s)" % str(probe_fill))
	probe.queue_free()

	# == 2b. The READOUT grades with the same band ========================
	# Measured on a live 800x450 frame: a guard at FULL health drew
	# `HP: 300 / 300` in the danger red, because the label's ink was pinned to
	# `error` at build time while its own bar was green. The number and the bar
	# must speak one band.
	frame.set_target({"id": "ink", "schema_id": "enemy", "name": "Boar",
		"health": 60, "max_health": 60})
	await process_frame
	var ink_full: Color = frame._hp_label.get_theme_color("font_color")
	_assert(ink_full.is_equal_approx(UIStyles.COLORS.success),
		"60 of 60 draws the readout in the HEALTHY ink (%s), not the danger red" % str(ink_full))
	frame.update_health(30, 60)
	await process_frame
	var ink_half: Color = frame._hp_label.get_theme_color("font_color")
	_assert(ink_half.is_equal_approx(UIStyles.COLORS.warning),
		"30 of 60 draws the readout in the WARNING ink (%s)" % str(ink_half))
	frame.update_health(3, 60)
	await process_frame
	var ink_low: Color = frame._hp_label.get_theme_color("font_color")
	_assert(ink_low.is_equal_approx(UIStyles.COLORS.error),
		"3 of 60 draws the readout in the DANGER ink (%s)" % str(ink_low))
	_assert(not ink_full.is_equal_approx(ink_half) and not ink_half.is_equal_approx(ink_low)
			and not ink_full.is_equal_approx(ink_low),
		"the three bands are three different inks")
	_assert(ink_low.is_equal_approx(_style_colour(frame._hp_bar, "fill")),
		"the readout's ink is the bar's own fill at the same ratio (%s vs %s)" % [
			str(ink_low), str(_style_colour(frame._hp_bar, "fill"))])

	# == 2c. No faction block, and the name IS the relation ===============
	# The frame drew a blue-violet 22 px block beside the name. The three shipped
	# relation PNGs are the same mark on the same plate, so it named no relation.
	_assert(frame.find_child("FactionIcon", true, false) == null,
		"the name row carries no faction icon (the block that named no relation)")
	for row in [["hostile", UIStyles.COLORS.error], ["friendly", UIStyles.COLORS.success],
			["neutral", UIStyles.COLORS.text_primary]]:
		frame.set_target({"id": "rel_" + str(row[0]), "schema_id": "enemy",
			"name": "Body", "health": 10, "max_health": 10, "relation": str(row[0])})
		await process_frame
		var name_ink: Color = frame._name_label.get_theme_color("font_color")
		_assert(name_ink.is_equal_approx(row[1]),
			"a %s body's name is written in the palette's own relation ink (%s)" % [
				str(row[0]), str(name_ink)])

	# == 3. The trough is a slot, not nothing =============================
	var fill_now: Color = _style_colour(frame._hp_bar, "fill")
	var trough: Color = _style_colour(frame._hp_bar, "background")
	_assert(trough.a > 0.0, "the health bar has a trough at all (%s)" % str(trough))
	_assert(trough.is_equal_approx(UIStyles.bar_trough(fill_now, panel)),
		"the trough is the one trough law for the fill that is painted (%s)" % str(trough))
	_assert(_contrast(trough, panel) >= 1.4,
		"the trough is legible on the panel (%.2f:1)" % _contrast(trough, panel))
	_assert(not trough.is_equal_approx(fill_now),
		"the trough is not the fill (%.2f:1 apart)" % _contrast(trough, fill_now))

	# == 4. Mana is not invented ==========================================
	_assert(not frame._mp_bar.visible, "a payload with no mana draws no mana bar")
	_assert(not frame._mp_label.visible, "and no 'MP: 50 / 50' readout")
	frame.set_target({
		"id": "caster", "schema_id": "player", "name": "Adept",
		"level": 3, "health": 40, "max_health": 40, "mana": 12, "max_mana": 30,
	})
	await process_frame
	_assert(frame._mp_bar.visible and frame._mp_label.visible,
		"a payload that carries mana draws the mana row")
	_assert(int(frame._mp_bar.value) == 12 and int(frame._mp_bar.max_value) == 30,
		"the mana bar carries the real numbers (%d / %d)" % [
			int(frame._mp_bar.value), int(frame._mp_bar.max_value)])
	_assert(_style_colour(frame._mp_bar, "background").a > 0.0,
		"the mana bar has a trough too")

	# == 5. show_level is read, not ignored ==============================
	var dir := DirAccess.open(TARGET_DIR)
	_assert(dir != null, "the target record directory opens")
	var checked := 0
	var hidden := 0
	var wrong: Array = []
	if dir != null:
		for file_name in dir.get_files():
			if not file_name.ends_with(".tres"):
				continue
			var record = load(TARGET_DIR + "/" + file_name)
			if record == null or String(record.id) == "":
				continue
			checked += 1
			frame.set_target({
				"id": "sweep_" + String(record.id), "name": String(record.display_name),
				"schema_id": String(record.id), "level": 7,
				"health": 10, "max_health": 10,
			})
			var wants_level := bool(record.show_level)
			if not wants_level:
				hidden += 1
			var shows: bool = frame._level_label.visible \
					and frame._level_label.text.find("Lv.") >= 0
			if shows != wants_level:
				wrong.append("%s (record %s, frame %s)" % [file_name,
						str(wants_level), str(shows)])
	_assert(checked >= 6, "every shipped target record was walked (%d records)" % checked)
	_assert(hidden >= 3, "at least three records author show_level = false (%d)" % hidden)
	_assert(wrong.is_empty(),
		"every record's show_level is honoured" + ("" if wrong.is_empty()
				else ": " + ", ".join(wrong)))

	# A payload with no level of its own must not read "Lv.1".
	frame.set_target({"id": "lvl", "schema_id": "enemy", "name": "Boar",
		"health": 5, "max_health": 5})
	_assert(not frame._level_label.visible,
		"a target with no level draws no level chip ('%s')" % frame._level_label.text)

	# == 6. The frame empties ============================================
	frame._on_target_cleared(null)
	await process_frame
	_assert(not frame.visible, "a lost target hides the frame")
	_assert(String(frame._target_id) == "", "and forgets the id")
	_assert(not frame.is_processing(), "losing the target stops its _process")
	frame.set_target({"id": "x", "schema_id": "enemy", "name": "Boar",
		"level": 2, "health": 5, "max_health": 5})
	await process_frame
	_assert(frame.visible, "a new target shows it again")
	_assert(frame.is_processing(), "a new target restarts its _process")
	frame.clear_target()
	_assert(not frame.visible, "clear_target() hides it")
	_assert(not frame.is_processing(), "clear_target() stops its _process")

	# == 7. The integrator's own path exists =============================
	_assert(frame.has_method("update_target"),
		"HudIntegrator's update_target() call reaches a real method")
	frame.set_target({"id": "b2", "schema_id": "enemy", "name": "Boar",
		"level": 2, "health": 8, "max_health": 8})
	await process_frame
	frame.update_target({"id": "b2", "schema_id": "enemy", "name": "Boar",
		"level": 2, "health": 3, "max_health": 8})
	_assert(int(frame._hp_bar.value) == 3,
		"update_target() repaints the bar (%d)" % int(frame._hp_bar.value))
	frame.clear_target()

	# == 8. The boss bar =================================================
	var boss_script = load(BOSS_PATH)
	_assert(boss_script != null, "the boss bar script loads")
	if boss_script != null:
		var boss: Node = boss_script.new()
		root.add_child(boss)
		await process_frame
		boss.set_boss("boss_probe", "Vault Warden", 0)
		_assert(int(boss._hp_bar.max_value) >= 1,
			"a boss authored with 0 max health still has a legal bar (%d)" % int(boss._hp_bar.max_value))
		boss.set_boss("boss_probe", "Vault Warden", 1000)
		boss.update_health(250, 1000)
		_assert(boss._hp_label.text == "25%", "the boss readout is a percentage ('%s')" % boss._hp_label.text)
		_assert(int(boss._hp_bar.value) == 250, "the boss bar tracks its health")
		_assert(int(boss._phase) == 2, "crossing 75 percent advances the phase (%d)" % int(boss._phase))
		boss.clear_boss()
		_assert(not boss.visible, "clearing the boss hides the bar")
		boss.queue_free()
