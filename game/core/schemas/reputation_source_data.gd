## ReputationSourceData -- one way to earn faction standing outside quests
## (round 25 world lane, T160).
##
## A source is a real hand-in: the named NPC takes `item_qty` of `item_id`
## from the player and adds `reputation` to `faction_id`. Every source is
## either ONE-TIME (`once = true`) or RATE LIMITED (`cooldown_hours > 0`);
## a record that declares neither is refused by the ledger.
##
## The receipt state (last turn-in time and count) persists per player in
## FactionManager through DictStore. The records are read by the quartermaster
## dialogue through DialogActionType.TURN_IN_REPUTATION.
extends Resource
class_name ReputationSourceData

@export var id: String = ""
@export var display_name: String = "Faction Offering"
@export_multiline var description: String = ""
## Which standing this action raises (a factions record id).
@export var faction_id: String = ""
## Which NPC takes the hand-in (a data/npc record id).
@export var npc_id: String = ""
## What the player gives (a real item catalog id).
@export var item_id: String = ""
@export var item_qty: int = 1
## Reputation added on a successful turn-in.
@export var reputation: int = 10
## "hand_in" (repeatable gathering offering) or "deed" (one-time lost item).
@export var kind: String = "hand_in"
## One-time: the ledger refuses a second turn-in forever.
@export var once: bool = false
## Repeatable cadence in hours; ignored when `once` is true. Must be > 0
## when `once` is false.
@export var cooldown_hours: float = 0.0
## The lore source that carries this faction's purpose (optional, graph ref).
@export var lore_source_id: String = ""

## Structural gate: the source names a real owner, item, positive reward,
## and declares exactly one cadence (one-time or a positive cooldown).
func is_valid() -> bool:
	if id == "" or faction_id == "" or npc_id == "" or item_id == "":
		return false
	if item_qty <= 0 or reputation <= 0:
		return false
	if kind != "hand_in" and kind != "deed":
		return false
	if once:
		return cooldown_hours >= 0.0
	return cooldown_hours > 0.0

## Plain words for the cadence, shown in the report and dialogue.
func cadence_label() -> String:
	if once:
		return "one-time deed"
	if cooldown_hours == 24.0:
		return "once per day"
	return "once every %g hours" % cooldown_hours
