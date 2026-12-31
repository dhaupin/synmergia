## MailPostData -- one hub letter post in the world (round 27 world lane).
##
## A post is a real world object at a hub: the player walks up to it and opens
## the Mail pane. The post owns identity, zone and its authored seat offset;
## MailService owns every mailbox, parcel and receipt rule, and MailUI is the
## one pane the post opens. There is no second mail path.
extends Resource
class_name MailPostData

@export var id: String = ""
@export var display_name: String = "Letter Post"
## Hub zone this post stands in.
@export var zone_id: String = ""
## Authored planar seat offset from the zone bind point (metres, x/z ground).
@export var world_offset: Vector3 = Vector3(16, 0, -14)

## Authored delivery (empty = the post is a plain mailbox door). A non-empty
## `delivery_id` makes the post hand one letter/parcel to a player the first
## time they check it; MailService owns the durable once-only receipt.
@export var delivery_id: String = ""
@export var sender_name: String = ""
@export var subject: String = ""
@export var letter: String = ""
## Parcel rows in MailService's own shape: [{item_id, quantity}].
@export var parcel: Array[Dictionary] = []
@export var cash: int = 0
## Optional quest gate: the delivery waits until this quest is COMPLETE or
## REWARDED (empty = no gate).
@export var requires_quest: String = ""
