## LoreSourceData -- one readable lore source in a hub (round 24 world lane).
##
## A book, plaque, shipped log, notice or note a player can open and read in
## the world's own voice. The prose names real people, places or factions
## through the referenced record ids; at least one source per hub ties the
## reading to a quest or a faction so the work has a reason.
##
## `LoreService` owns which sources a player has read (persisted per player)
## and the Lore UI reads `LoreJournalLaw` for the read/unread shelf.
extends Resource
class_name LoreSourceData

@export var id: String = ""
@export var display_name: String = "A Loose Page"
## Kind of physical object: notice | book | plaque | log | note.
@export var kind: String = "note"
## Hub zone this source stands in.
@export var zone_id: String = ""
## Real records this prose names (optional except zone; at least one of
## quest_id / npc_id / faction_id is authored on every source).
@export var quest_id: String = ""
@export var npc_id: String = ""
@export var faction_id: String = ""
## The readable prose, three to eight sentences in the world's voice.
@export_multiline var body: String = ""
## Authored planar seat offset from the zone bind point (metres, x/z ground).
@export var world_offset: Vector3 = Vector3(14, 0, 8)
