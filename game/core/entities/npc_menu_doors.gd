## npc_menu_doors.gd - THE DOOR each NPC service MENU LEG opens.
##
## Round 92 made an unknown menu id refuse by name, which turned three dead legs
## into three honest refusals: `reforge`, `enchant` and `tavern` are real service
## ids in `npc_entity._dispatch_service`, and each one called
## `MenuManager.open_menu(<id>)` for a panel the registry never built. The press
## answered `No panel named 'reforge'.` and the player still could not reforge.
##
## This table is the ONE answer per leg:
##   - `panel_id` names a panel the MenuManager registry really builds;
##   - `words` is the sentence a leg with no service behind it speaks.
## A leg never calls `open_menu` with an id nobody registered.
##
## It lives in its OWN file on purpose. `npc_entity.gd` names autoloads
## (`DataService`), and a `--script` test that compiles it dies with
## "Identifier not found: DataService" before it reaches the table -- the same
## trap `probe_starter_village.gd:41` documents. This file names no autoload, so
## `test_npc_menu_legs` can read the table directly.
##
## `ReforgeService` -> the SMITHY. `BlacksmithService.attempt_upgrade` is the
## forge verb, the smithy panel carries the target / sacrifice / ore picker, and
## `blacksmith` is a panel the registry builds. The leg takes that same door.
##
## No enchant service and no tavern service exist in the tree, so those two legs
## cannot open a panel that does not exist. They say so, by name, in their own
## words -- never the bare `No panel named ...` refusal.
extends RefCounted

## The panel the forge leg opens. Written once; the smithy owns the verb.
const SMITH_PANEL := "blacksmith"

## service id -> door. A door is either `panel_id` or `words` (or both).
const DOORS := {
	"ReforgeService": {
		"panel_id": SMITH_PANEL,
		"words": "",
	},
	"EnchantService": {
		"panel_id": "",
		"words": "No enchanter serves this world yet.",
	},
	"TavernService": {
		"panel_id": "",
		"words": "No tavern keeper serves this world yet.",
	},
}


## The door for a service id, or an empty dictionary when the id has none.
## A copy, so a caller can never edit the table.
static func door_for(service_id: String) -> Dictionary:
	var door: Variant = DOORS.get(service_id, null)
	if door == null:
		return {}
	return (door as Dictionary).duplicate(true)


## Every service id that has a door, sorted, so a gate can enumerate them.
static func door_ids() -> Array:
	var ids: Array = DOORS.keys()
	ids.sort()
	return ids
