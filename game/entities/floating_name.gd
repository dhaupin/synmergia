## FloatingName - the world nameplate law.
##
## One attachment surface for every entity family: a billboard Label3D
## child named "NameLabel" hung above the entity's head. Entities keep
## no bespoke label code -- callers pass the plate kind and the helper
## sizes/colors it (bosses read big, enemies red, NPCs gold, players
## carry the title color). Idempotent: ensure() creates or updates the
## same child, so re-spawns and title changes restamp one node instead
## of stacking plates.
##
## Usage:   FloatingName.ensure(entity, entity.display_name, "enemy")
##          FloatingName.ensure(player, base_name, "player")
extends Node3D

## Kind tuning: the TYPE RUNG a plate reads at, the palette key of its ink, and
## its lift. A plate is text over the 3D world, so its backing is the palette's
## authored label shadow (`COLORS.shadow`, an outline in the 3D pass) -- a
## billboard cannot host a stylebox, and the outline IS the chip that keeps a
## name legible over grass.
##
## The rungs, not pixel literals: `UIStyles.font_rung` is the one type scale, so
## a nameplate cannot drift to a size nothing else uses. `npc` used to read 20
## px, a value the scale does not hold, in a hard-coded gold; the frame at
## 800x450 read a guard's plate in the hostile SALMON, louder than its own body.
const KIND_RUNG := {
	"player": "body",
	"npc": "body",
	"enemy": "body",
	"elite": "label",
	"boss": "display",
}
const KIND_INK := {
	"player": "text_primary",
	"npc": "text_gold",
	"enemy": "error",
	"elite": "caution",
	"boss": "error",
}
const KIND_LIFT := {
	"player": 2.4,
	"npc": 2.4,
	"enemy": 2.2,
	"elite": 2.6,
	"boss": 3.0,
}
## The outline is the plate's backing, so it scales WITH the text: a boss reading
## twice a villager's size needs twice the shadow to stay legible, and a fixed 6
## px was a second, hidden size ladder.
const OUTLINE_RATIO := 0.33
const MIN_OUTLINE := 6
## A body that says it is an NPC gets the NPC plate even when the caller asked
## for the hostile one. `Enemy._ready` stamps "enemy" before a subclass can say
## what it is, and a Guard calls itself an NPC right after (guard.gd) -- so the
## guard's plate wore the hostile salmon with a level bracket.
const _ENTITY_TYPE_NPC := 3
const _RELATION_FRIENDLY := 1

## Compose the plate text: level bracket when level >= 1
## ("Wrathful Wolf [3]"), plain name otherwise.
static func compose_text(name: String, level: int = 0) -> String:
	if level >= 1:
		return "%s [%d]" % [name, level]
	return name


## Create-or-update the host's "NameLabel". Returns the label.
## Optional cfg keys:
##   tint: Color override (used for player title colors)
##   big: bool -> 2x font size (world bosses)
## The nameplate display toggle ("Show Name Plates"). It was a dead write:
## every plate family was built unconditionally. The setting is the LOCAL
## viewer's, so one gate covers players, NPCs, enemies and bosses alike.
## A disabled plate is hidden rather than deleted, so re-enabling restamps
## the same node instead of stacking a second one.
static func plates_enabled() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var pc = (ml as SceneTree).root.get_node_or_null("PlayerConfig")
		if pc != null and pc.has_method("get_account_setting"):
			return bool(pc.get_account_setting("player_nameplates", true))
	return true


## THE PLATE FOLLOWS THE BODY'S FACE, not the caller's guess at it. Boss, elite
## and player requests pass through untouched: those are AUTHORED faces, not a
## guess about hostility. Only "enemy" is re-read, because a body that says it
## is an NPC or a friend is not one.
static func plate_kind_for(host, requested: String) -> String:
	if requested != "enemy":
		return requested
	if host == null or not (host is Object) or not is_instance_valid(host):
		return requested
	if "entity_type" in host and int(host.get("entity_type")) == _ENTITY_TYPE_NPC:
		return "npc"
	if "relation" in host and int(host.get("relation")) == _RELATION_FRIENDLY:
		return "npc"
	return requested


static func ensure(host: Node3D, text: String, kind: String = "npc", cfg: Dictionary = {}) -> Label3D:
	if host == null or not is_instance_valid(host):
		return null
	var label := host.get_node_or_null("NameLabel") as Label3D
	if not plates_enabled():
		if label != null:
			label.visible = false
		return null
	if label != null:
		label.visible = true
	if label == null:
		label = Label3D.new()
		label.name = "NameLabel"
		host.add_child(label)
	# EVERY plate faces the camera and draws one face, including the
	# scene-authored NameLabels (deep_warden.tscn, npc_base.tscn, merchant,
	# smithy, elder). Those ship with billboard OFF and double_sided ON, so
	# from behind a body their text drew mirrored. The old code set these
	# two properties only on labels it created itself.
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.double_sided = false
	var kind_id: String = plate_kind_for(host, kind)
	var rung: String = String(KIND_RUNG.get(kind_id, KIND_RUNG["npc"]))
	var color: Color = tint_for(host, kind_id, cfg)
	var scale_big := 2 if bool(cfg.get("big", false)) else 1
	var size: int = UIStyles.font_rung(rung) * scale_big
	label.text = text
	label.modulate = color
	label.font_size = size
	label.outline_size = maxi(MIN_OUTLINE, int(round(float(size) * OUTLINE_RATIO)))
	label.outline_modulate = UIStyles.COLORS.shadow
	label.pixel_size = 0.008
	# Lift based on the kind's normal height; big plates sit a bit
	# higher so a boss-level font does not clip into the body.
	label.position = Vector3(0, float(KIND_LIFT.get(kind_id, 2.4)) + (0.6 if scale_big == 2 else 0.0), 0)
	return label


## REFRESH A PLAYER'S PLATE: the called-once composition (title prefix, name,
## title suffix) AND its colour, so a plate can never show the text of one
## state and the ink of another. Round 115's cause: nothing in the world ever
## stamped a player plate at all -- `player_text` had no caller -- so an
## equipped title and a chosen colour were visible only inside two panes.
static func ensure_player(host: Node3D) -> Label3D:
	if host == null or not is_instance_valid(host):
		return null
	return ensure(host, player_text(host), "player")


## THE PLATE'S INK. An explicit `cfg.tint` always wins (an authored face).
## A player plate reads the TitleService COLOUR KEY and resolves it through the
## palette, so one saved key paints the pane, the sheet and the world. Any
## other family reads its kind's palette ink.
static func tint_for(host, kind_id: String, cfg: Dictionary) -> Color:
	var explicit: Variant = cfg.get("tint", null)
	if explicit is Color:
		return explicit as Color
	if kind_id == "player":
		return UIStyles.title_color(player_color_key(host))
	var ink_key: String = String(KIND_INK.get(kind_id, KIND_INK["npc"]))
	return UIStyles.COLORS.get(ink_key, UIStyles.COLORS.text_primary)


## The saved colour key of the body's owner ("" when the service or the id is
## missing -- a body in a probe or a script-mode run has no TitleService).
static func player_color_key(host) -> String:
	if host == null or not (host is Object) or not is_instance_valid(host):
		return ""
	if not ("entity_id" in host):
		return ""
	var svc := _title_service()
	if svc == null or not svc.has_method("get_title_color_key"):
		return ""
	return str(svc.call("get_title_color_key", str(host.get("entity_id"))))


static func _title_service() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("TitleService")
	return null


## Refresh a player's plate text from TitleService: prefix before the
## name, suffix after ("[The Slayer] Fang, the unbroken"). Falls back
## to the bare name when the service or a prefix/suffix is missing.
static func player_text(entity: Node) -> String:
	var base_name := ""
	if "display_name" in entity and str(entity.display_name) != "":
		base_name = str(entity.display_name)
	elif "entity_id" in entity:
		base_name = str(entity.entity_id)
	else:
		base_name = entity.name
	var title_svc: Node = null
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		title_svc = (ml as SceneTree).root.get_node_or_null("TitleService")
	if title_svc == null:
		return base_name
	return str(title_svc.call("get_display_name", str(entity.get("entity_id")), base_name))
