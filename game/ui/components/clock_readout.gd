## clock_readout.gd - the pure law of the minimap's clock words.
##
## WHY THIS FILE EXISTS. `minimap.gd` resolves its services at runtime and
## builds its plaque in `_setup_ui()`, so a `--script` gate cannot reach the
## arithmetic that lives inside that build path. The words a player reads are
## arithmetic, so the law lives here and the widget ASKS it: the readout and its
## gate share ONE owner instead of the gate copying a format string.
##
## THE DEFECT THIS CLOSES. The plaque's label was authored as the literal
## `12:00`, and `WorldService.time_changed` fires only when the PHASE changes
## (dawn / day / dusk / night), never every hour. A midnight boot therefore read
## `12:00` -- no AM/PM, and wrong by twelve hours -- until the next phase flip.
## 24-hour words are unambiguous in every locale and need no extra copy, and the
## UNSET placeholder is not a time, so a fabricated one can never be read again.
extends RefCounted

## What the plaque says before the world clock has answered. It is NOT a time.
const UNSET: String = "--:--"

## The 24-hour words for a clock reading. Out-of-range input is clamped, not
## wrapped: an hour of 25 is a bug in the caller and must not read as 01:00.
static func words(hour: int, minute: int = 0) -> String:
	var h: int = clampi(hour, 0, 23)
	var m: int = clampi(minute, 0, 59)
	return "%02d:%02d" % [h, m]

## The words for a world-clock total in minutes (`WorldService.world_time_minutes`).
## The day wraps at 24 h because the clock is a time of day, not a stopwatch.
static func from_minutes(total_minutes: int) -> String:
	var m: int = maxi(total_minutes, 0)
	return words((m / 60) % 24, m % 60)

## True when `text` names a real 24-hour time. The UNSET placeholder is not one.
## The four digits must be ASCII digits: `is_valid_int` accepts a sign and
## whitespace, so " 1:00", "+1:00" and "-1:30" used to pass as real readings.
static func is_time(text: String) -> bool:
	if text.length() != 5 or text.substr(2, 1) != ":":
		return false
	var hh: String = text.substr(0, 2)
	var mm: String = text.substr(3, 2)
	if not _two_digits(hh) or not _two_digits(mm):
		return false
	return int(hh) <= 23 and int(mm) <= 59

static func _two_digits(text: String) -> bool:
	if text.length() != 2:
		return false
	for i in 2:
		var c: int = text.unicode_at(i)
		if c < 48 or c > 57:
			return false
	return true


## The phase word the world's own clock uses, for a caller that wants a caption
## next to the time. It is DERIVED from the hour by the same boundaries
## `WorldService._update_time_of_day` uses, so a caption can never name a phase
## the world is not in.
static func phase_for(hour: int) -> String:
	var h: int = clampi(hour, 0, 23)
	if h >= 6 and h < 8:
		return "dawn"
	if h >= 8 and h < 18:
		return "day"
	if h >= 18 and h < 20:
		return "dusk"
	return "night"
