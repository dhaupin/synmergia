## NoticeBoardData -- one settlement notice board (round 24 world lane).
##
## A board is a real world object at a hub. Its contents are DERIVED from
## QuestService + the giver NPCs of the zone: every quest offered or ready
## to turn in at that hub, listed by giver, one-line summary and reward.
## Accepting is still the giver's dialogue door, never the board.
##
## The record owns identity, zone and its authored seat offset; the panel
## and the receipt read `NoticeBoardLaw` (core/world/notice_board_law.gd).
extends Resource
class_name NoticeBoardData

@export var id: String = ""
@export var display_name: String = "Notice Board"
## Zone whose offered / turn-in work this board lists.
@export var zone_id: String = ""
## One line carved on the board frame (the world's own welcome).
@export_multiline var intro: String = ""
## Visual mount: board | pillar.
@export var mount_kind: String = "board"
## Authored planar seat offset from the zone bind point (metres, x/z ground).
@export var world_offset: Vector3 = Vector3(10, 0, 6)
