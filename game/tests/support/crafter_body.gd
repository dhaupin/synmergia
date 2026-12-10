## Test support: the craft gate reads a crafter's LEVEL through
## EntityService (`CraftingService._crafter_level`), and an unresolved level
## is a refusal (`level_unresolved`), not a pass. So a probe that presses
## Craft through a UI needs a REGISTERED body whose level meets the recipe --
## a script-mode bag with no body is refused, which is the gate working.
##
## One source for that body: a `reward_player_stub` (an Entity, so it already
## carries `entity_id` and the default `level` of 1), registered under the
## crafter's id. No player scene, no movement, no HUD.
##
##   var CrafterBody = load("res://tests/support/crafter_body.gd")
##   CrafterBody.spawn(root, "ui_crafter", 2)
extends RefCounted


## Register a body for `pid` at `level` and return it. The caller's tree owns
## it (the node stays a child of `tree_root`), so the level gate can read it
## for the rest of the probe.
static func spawn(tree_root: Node, pid: String, level: int) -> Node:
	var body = load("res://tests/support/reward_player_stub.gd").new()
	body.entity_id = pid
	body.level = level
	tree_root.add_child(body)
	var es = tree_root.get_node_or_null("/root/EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(body, null, pid)
	return body
