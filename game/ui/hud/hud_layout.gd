## HudLayout - the one law for the top-right HUD column.
##
## What it fixes (real frames, 2026-12-08, 800x450): the quest tracker was
## authored at x -340..-10, y 12..310, and the minimap at x -200..-10,
## y 12..288, so the tracker was painted ON TOP of the disk -- the tracker
## panel and its "The Awakening" title covered the map, and at 800 px wide
## the buff chips (x -380..-200, y 82..142) sat over the target frame
## (x -180..180 about the centre, y 40..120). Two collisions, one cause:
## every panel placed itself and nobody owned the column.
##
## The law takes the panels' OWN authored rects (their sizes are authored
## data; the scene still sets them) and answers where each one goes for a
## given viewport. Sizes are never invented here, and nothing is nudged by a
## magic pixel: the tracker starts one gap under the minimap, and the buff
## row moves under the target frame only when the two would intersect.
##
## Pure static math, so a test can ask it at 800x450, 1280x720 and 1920x1080
## and prove zero intersections without a renderer.
extends RefCounted
class_name HudLayout

## The right edge inset the scene authored (offsets -10 from the right).
const EDGE: float = 10.0
## The space between two stacked panels.
const GAP: float = 8.0
## The smallest tracker worth drawing: below this it cannot show a title and
## an objective line, so the law stops shrinking (the panel clips instead).
const TRACKER_MIN_HEIGHT: float = 88.0
## The smallest docked combat log worth drawing: below this the strip cannot
## hold its header and one transcript line, so the log keeps its authored slot.
const LOG_MIN_HEIGHT: float = 120.0


## Where the right-hand panels go.
##
## `minimap`, `tracker`, `buff` and `target` are the rects the scene built
## (sizes authored, positions as authored). `minimap_visible` is the player's
## `show_minimap` setting: with the disk hidden the tracker takes the top
## slot, because a hidden map must not leave a hole.
##
## Returns {"minimap", "tracker", "buff"} Rect2s. The target frame is not
## moved: it is centred by the scene and everything else avoids it.
static func solve(viewport: Vector2, minimap: Rect2, tracker: Rect2, buff: Rect2,
		target: Rect2, minimap_visible: bool = true) -> Dictionary:
	var right := maxf(8.0, viewport.x - EDGE)
	var top := minimap.position.y

	var disk := Rect2(minimap.position, minimap.size)
	if minimap_visible:
		disk.position.x = right - minimap.size.x

	var track_size := Vector2(min(tracker.size.x, maxf(8.0, viewport.x - 2.0 * EDGE)), tracker.size.y)
	var track_top := top
	if minimap_visible:
		track_top = disk.position.y + disk.size.y + GAP
	var room := viewport.y - GAP - track_top
	if room >= TRACKER_MIN_HEIGHT:
		track_size.y = min(track_size.y, room)
	elif minimap_visible and viewport.y - GAP - top >= TRACKER_MIN_HEIGHT:
		# A short window cannot stack two panels. The tracker is the readout
		# a player needs, so it takes the top slot and the disk yields --
		# the opposite order hides the quest line behind a map.
		track_top = top
		track_size.y = min(track_size.y, viewport.y - GAP - top)
	else:
		track_size.y = maxf(0.0, viewport.y - GAP - track_top)
	var track := Rect2(Vector2(right - track_size.x, track_top), track_size)

	# The buff row lives in the band LEFT of the map column, so the disk and
	# its plaque are never covered. Narrow windows push the target frame into
	# that band, so the buff row drops below the target frame when it must.
	var buff_pos := Vector2(disk.position.x - GAP - buff.size.x, buff.position.y)
	if buff_pos.x < EDGE:
		buff_pos.x = EDGE
	var row := Rect2(buff_pos, buff.size)
	if row.intersects(target):
		row.position.y = target.position.y + target.size.y + GAP
		if row.position.y + row.size.y > viewport.y - GAP:
			row.position.y = maxf(top, viewport.y - GAP - row.size.y)
	return {"minimap": disk, "tracker": track, "buff": row}


## Where the combat log goes in the LEFT column.
##
## The log (10, 108) 340x340 owns the top-left column above the self frame.
## The party frames column (20, 60) 260x340 is written over the same slot
## whenever a party is on screen, and the combat log used to be painted
## straight across the party cards. With party frames visible the log docks
## UNDER them: its top is one gap under the party column and its height is
## the room left above the self frame (the full authored height when that
## room is larger). `log_authored` is the scene's own rect, never the rect
## this law placed last time -- a second solve reads the same input and
## answers the same rect. When the window is too short to dock, the authored
## rect is kept (the HUD cannot hold both there).
static func solve_left_column(party: Rect2, party_visible: bool, log_authored: Rect2,
		self_frame: Rect2) -> Rect2:
	if not party_visible:
		return log_authored
	var dock_top: float = party.end.y + GAP
	var room: float = self_frame.position.y - GAP - dock_top
	if room < LOG_MIN_HEIGHT:
		return log_authored
	return Rect2(Vector2(log_authored.position.x, dock_top),
		Vector2(log_authored.size.x, minf(log_authored.size.y, room)))


## Does this rect sit inside the viewport's safe area? Used by the gate so
## "nothing overlaps" cannot be reached by pushing a panel off the screen.
static func inside(rect: Rect2, viewport: Vector2) -> bool:
	return rect.position.x >= 0.0 and rect.position.y >= 0.0 \
		and rect.end.x <= viewport.x + 0.5 and rect.end.y <= viewport.y + 0.5
