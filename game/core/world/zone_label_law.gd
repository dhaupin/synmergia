## ZoneLabelLaw - the ONE resolver for a zone row a player reads.
##
## The defect it closes (round 95, a real 800x450 frame): the minimap plaque
## named `Dark Highlands` while the quest tracker said `STARTER PLAINS` in the
## same frame. The row had two writers and two rules --
## `hud_integrator._get_current_zone` built a display name and fell back to a
## MADE-UP place (`Meadowhaven`) when nothing resolved, and
## `hud_services._on_player_entered_zone` wrote `?` for a record with no display
## name. Whichever door ran last decided what the player read.
##
## The law is small on purpose and has NO dependency (not even an autoload), so
## a `--script` gate can ask it directly:
##
##   - the catalog's own display name wins, because it is authored data;
##   - a bare id still reads as the place it names
##     (`zone_starter_plains` -> `Starter Plains`);
##   - nothing at all says `No zone`. A place name that does not exist is worse
##     than an honest blank, because the player will walk toward it.
##
## Read this through `Minimap.set_zone_id`, which resolves the record and hands
## the id here. Do not build a second copy in a HUD door: the second call site
## is the signal to use this one (AGENTS.md, "one source per concept").
extends RefCounted
class_name ZoneLabelLaw

const NO_ZONE_TEXT: String = "No zone"


static func text(zone_id: String, display: String = "") -> String:
	var named := display.strip_edges()
	if not named.is_empty():
		return named
	var clean := zone_id.strip_edges()
	if clean.is_empty():
		return NO_ZONE_TEXT
	# `zone_starter_plains` -> `starter plains` -> `Starter Plains`. The prefix
	# and the separator are the id law's, not this file's invention.
	return clean.trim_prefix("zone_").replace("_", " ").capitalize()
