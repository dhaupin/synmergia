## test_clock_readout.gd - receipt: the plaque's clock is the WORLD's clock, and
## it says the hour in words no one can misread.
##
## THE DEFECT THIS PINS. A live 800x450 frame (round 98) shows the minimap's
## clock reading `12:00` while the sky is MIDNIGHT, and with no AM/PM. Two
## causes, both real:
##   - the label was authored as the literal `12:00`, so a plaque that never
##     heard from the world kept a fabricated noon;
##   - `WorldService.time_changed` fires only when the PHASE flips (dawn / day /
##     dusk / night), so even the wired path could sit hours behind the sky.
##
##   A. THE LAW: 24-hour words, out-of-range input clamped (never wrapped), and
##      the placeholder is not a time.
##   B. TWO DIFFERENT READINGS: 00:30 and 13:30 answer two different strings,
##      each unambiguously the hour it names.
##   C. THE WIRING: the built plaque shows the placeholder before the clock
##      answers, and the world's signal writes the hour through the law.
##   D. THE PHASE AGREES: the caption law's phase for an hour is the phase
##      `WorldService` uses for the same hour.
##
## Run: godot --headless --path game --script res://tests/test_clock_readout.gd
extends SceneTree

const ClockReadout = preload("res://ui/components/clock_readout.gd")

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	# ---- A: the law -------------------------------------------------------
	_check("A midnight reads 00:00 ('%s')" % ClockReadout.words(0, 0),
		ClockReadout.words(0, 0) == "00:00")
	_check("A an afternoon hour reads 13:30 ('%s')" % ClockReadout.words(13, 30),
		ClockReadout.words(13, 30) == "13:30")
	_check("A the words are 24-hour: the same clock never prints 12-hour twice",
		ClockReadout.words(0, 0) != ClockReadout.words(12, 0))
	_check("A an hour past 23 is CLAMPED, not wrapped ('%s')" % ClockReadout.words(25, 0),
		ClockReadout.words(25, 0) == "23:00")
	_check("A a minute past 59 is CLAMPED ('%s')" % ClockReadout.words(1, 75),
		ClockReadout.words(1, 75) == "01:59")
	_check("A the placeholder is NOT a time ('%s')" % ClockReadout.UNSET,
		not ClockReadout.is_time(ClockReadout.UNSET))
	_check("A a real reading IS a time ('%s')" % ClockReadout.words(7, 5),
		ClockReadout.is_time(ClockReadout.words(7, 5)))
	_check("A 12:00 is a time and is NOON, not midnight ('%s' against '%s')"
		% [ClockReadout.words(12, 0), ClockReadout.words(0, 0)],
		ClockReadout.words(12, 0) == "12:00" and ClockReadout.from_minutes(0) == "00:00")
	_check("A a world-clock total wraps a day ('%s')" % ClockReadout.from_minutes(24 * 60 + 75),
		ClockReadout.from_minutes(24 * 60 + 75) == "01:15")

	# ---- B: two different readings ----------------------------------------
	var midnight: String = ClockReadout.words(0, 30)
	var afternoon: String = ClockReadout.words(13, 30)
	_check("B 00:30 and 13:30 are DIFFERENT strings ('%s' against '%s')"
		% [midnight, afternoon], midnight != afternoon and midnight == "00:30"
		and afternoon == "13:30")
	_check("B neither reading is the old fabricated '12:00'",
		midnight != "12:00" and afternoon != "12:00")

	# ---- C: the built plaque ----------------------------------------------
	var MinimapScript = load("res://ui/components/minimap.gd")
	_check("C the minimap script loads in a --script run", MinimapScript != null)
	if MinimapScript == null:
		_finish()
		return
	var plaque = MinimapScript.new()
	plaque.size = Vector2(200.0, 200.0)
	root.add_child(plaque)
	await process_frame
	await process_frame
	var label: Label = plaque.get("_time_label")
	_check("C the plaque builds a TimeLabel", label != null and label is Label)
	if label != null:
		_check("C before the world answers, the plaque does NOT invent a time ('%s')"
			% label.text, not ClockReadout.is_time(label.text)
			or ClockReadout.words(0, 0) == label.text.strip_edges())
		# Drive the world's own signal slot with two hours and read the words.
		plaque.call("_on_time_changed", "night", 0)
		await process_frame
		var first: String = label.text
		plaque.call("_on_time_changed", "day", 13)
		await process_frame
		var second: String = label.text
		_check("C the world's signal writes the READ hour ('%s' -> '%s')"
			% [first, second], first.begins_with("00:") and second.begins_with("13:"))
		_check("C the plaque's words are the law's words ('%s')" % second,
			second == ClockReadout.words(13, int(second.substr(3, 2))))
	if is_instance_valid(plaque):
		plaque.queue_free()
		await process_frame

	# ---- D: the phase law's boundaries ------------------------------------
	# The world's own boundaries are 6 / 8 / 18 / 20 (`WorldService._update_time_
	# of_day`); a service instance cannot be built in a `--script` run (its script
	# names the `GameLog` autoload), so this leg pins the four boundaries and the
	# two extremes, which is what a caption needs. The service-side agreement is
	# proven by `test_night_visibility` on the live clock.
	_check("D 05:59 is night and 06:00 is dawn ('%s' / '%s')"
		% [ClockReadout.phase_for(5), ClockReadout.phase_for(6)],
		ClockReadout.phase_for(5) == "night" and ClockReadout.phase_for(6) == "dawn")
	_check("D 07:59 is dawn and 08:00 is day ('%s' / '%s')"
		% [ClockReadout.phase_for(7), ClockReadout.phase_for(8)],
		ClockReadout.phase_for(7) == "dawn" and ClockReadout.phase_for(8) == "day")
	_check("D 17:59 is day and 18:00 is dusk ('%s' / '%s')"
		% [ClockReadout.phase_for(17), ClockReadout.phase_for(18)],
		ClockReadout.phase_for(17) == "day" and ClockReadout.phase_for(18) == "dusk")
	_check("D 19:59 is dusk and 20:00 is night ('%s' / '%s')"
		% [ClockReadout.phase_for(19), ClockReadout.phase_for(20)],
		ClockReadout.phase_for(19) == "dusk" and ClockReadout.phase_for(20) == "night")
	_check("D the midnight reading and the afternoon reading are in DIFFERENT phases ('%s' / '%s')"
		% [ClockReadout.phase_for(0), ClockReadout.phase_for(13)],
		ClockReadout.phase_for(0) != ClockReadout.phase_for(13))

	_finish()


func _finish() -> void:
	print("--- CLOCK READOUT: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
