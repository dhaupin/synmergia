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
