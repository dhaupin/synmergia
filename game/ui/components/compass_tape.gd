## compass_tape.gd - the pure law of the heading tape.
##
## WHY THIS FILE EXISTS. `compass.gd` names the `WaypointService` and
## `PlayerManager` autoloads, so a `--script` run cannot compile it outside a
## booted tree -- the same trap `probe_starter_village.gd:41` records. The
## arithmetic a gate CAN drive therefore lives here: the cardinal words, the
## degree readout and the band's own rect. `compass.gd` preloads this file and
## asks it, so the widget and its gate share ONE law instead of the gate
## copying a formula out of the widget.
##
## The SOURCE is ASCII on purpose (the project bans non-ASCII in source), so a
## degree sign is never typed into this file: it is produced at RUNTIME from
## `char(176)`, and the readout reads `312` + the sign + ` NW`. The round-98
## frame showed the old `312 NW` with no sign at all and read as two words.
extends RefCounted

## The eight cardinal points, in bearing order (0 = north, positive = east).
const POINTS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
const POINT_STEP_DEG: float = 45.0

## A bearing within half a step of a point still reads as that point, which is
## what makes the words agree with the letter the tape paints nearest to it.
const POINT_HALF_WINDOW_DEG: float = POINT_STEP_DEG * 0.5

## The band is ONE strip behind the marks: a 20 px chip row plus the 6 px tick
## row above it, so a tick and its letter stand on the same surface.
const BAND_HEIGHT: float = 26.0

## How far the band reaches above the chip row (the tick row sits there).
const BAND_TOP_OVERLAP: float = 6.0


## 0..360, never negative and never 360 after rounding (a 359.7 heading is 0).
static func normalise(bearing_deg: float) -> float:
	var a: float = fposmod(bearing_deg, 360.0)
	if a >= 359.5:
		a = 0.0
	return a


## The cardinal word for a bearing: 350 and 11 both answer `N`, 67 answers
## `NE` and 68 answers `E` (the boundary is a half step, not a guess).
static func point_for(bearing_deg: float) -> String:
	var a: float = normalise(bearing_deg)
	var index: int = int(round(a / POINT_STEP_DEG)) % POINTS.size()
	return POINTS[index]


## The one degree readout: `312` + the degree sign + ` NW`.
static func heading_text(bearing_deg: float) -> String:
	var a: float = normalise(bearing_deg)
	return "%d%s %s" % [int(round(a)) % 360, char(176), point_for(a)]


## The band's rect in the compass control's LOCAL frame: centred on the strip
## and reaching BAND_TOP_OVERLAP above the chip row so the ticks stand on it.
## The caller adds the control's own global origin, so the band follows the
## strip at every window class instead of a second hand-written offset.
## `lead` is the readout cell the band carries on its LEFT end: the degree
## number stands ON the band instead of floating beside it (round-98 frame:
## the readout sat outside the strip, small, dim and sign-less). The lead is
## part of the same continuous box, so the number reads as part of the
## instrument and the marks keep their own span.
static func band_rect(tape_width: float, row_top: float,
		height: float = BAND_HEIGHT, lead: float = 0.0) -> Rect2:
	var w: float = maxf(tape_width, 1.0)
	var l: float = maxf(lead, 0.0)
	return Rect2(-w * 0.5 - l, row_top - BAND_TOP_OVERLAP, w + l, height)
