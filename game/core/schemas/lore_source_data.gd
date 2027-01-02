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
## Optional landmark this readable stands at (empty = a hub readable at the
## zone's bind point; set = a landmark readable on the structure's own dir).
@export var landmark_id: String = ""
## Named anchor this readable stands at when the landmark has no single point:
## a band anchor id (`LandmarkData.anchor_points`) or the world anchor id
## (`WorldData.landmark_anchor_id`) for a world-level landmark. Empty for a
## point landmark; required when the landmark itself has no dir.
@export var landmark_anchor_id: String = ""
## Real records this prose names (optional except zone; at least one of
## quest_id / npc_id / faction_id is authored on every source).
@export var quest_id: String = ""
@export var npc_id: String = ""
@export var faction_id: String = ""
## The readable prose, three to eight sentences in the world's voice.
@export_multiline var body: String = ""
## Seat offset in metres (x/z ground, y = height above the seat). For a hub
## source it stands from the zone bind point; for a landmark source it stands
## in the landmark's own tangent frame (x east, z forward on the horizon).
## A non-zero y lifts the readable onto a raised deck (the Sundered Strait
## tide beacon); all ground-seat sources keep y = 0.
@export var world_offset: Vector3 = Vector3(14, 0, 8)
