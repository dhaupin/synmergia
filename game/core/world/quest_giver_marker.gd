## QuestGiverMarker - the ONE law for the "!" badge over a quest giver's head.
##
## An NPC who currently offers an AVAILABLE quest (QuestService.
## get_available_quests for the local player) shows a gold "!" Label3D above
## their nameplate. The marker is a pure read of the quest book: accepting the
## offered chain clears it (the quest is no longer available), finishing the
## chain clears it for good (no successor), and turning in a step re-shows it
## only when the next step becomes available.
##
## Static and autoload-free at parse time: services are looked up through the
## SceneTree at call time, so a headless test can stamp a host node against the
## real QuestService or a stand-in, and an NPC in a probe booted without
## QuestService simply gets no marker.
extends RefCounted

const MARKER_NAME: String = "QuestGiverMarker"
const MARKER_TEXT: String = "!"
const MARKER_COLOR: Color = Color(1.0, 0.8, 0.2, 1.0)
const MARKER_OUTLINE: Color = Color(0.05, 0.04, 0.08, 1.0)
const MARKER_LIFT: float = 3.5
const MARKER_FONT_SIZE: int = 40
const MARKER_PIXEL_SIZE: float = 0.008

## The quest ids this NPC currently offers to `player_id` (empty when the
## service, the player or the catalog is absent, or the giver does not match).
static func offers_for(npc_id: String, player_id: String) -> Array:
	var out: Array = []
	if npc_id == "" or player_id == "":
		return out
	var qs := _service("QuestService")
	if qs == null or not qs.has_method("get_available_quests"):
		return out
	var ds := _service("DataService")
	if ds == null or not ds.has_method("get_quest"):
		return out
	var book: Variant = qs.call("get_available_quests", player_id)
	if not (book is Array):
		return out
	for entry in book:
		var quest_id := ""
		if entry is Dictionary:
			quest_id = str((entry as Dictionary).get("id", ""))
		elif entry != null:
			quest_id = str(entry)
		if quest_id == "":
			continue
		var quest: Variant = ds.call("get_quest", quest_id)
		if quest == null:
			continue
		if str(quest.get("giver_npc_id")) == npc_id:
			out.append(quest_id)
	return out


## Create, show or hide the marker on `host` (an NPCEntity) for `player_id`
## ("" = the local player). Returns the Label3D when the marker is on, else
## null. The label is hidden rather than freed so a chain that unlocks its
## second step restamps the same node instead of stacking a second one.
static func refresh(host: Node3D, player_id: String = "") -> Label3D:
	if host == null or not is_instance_valid(host):
		return null
	var pid := player_id if player_id != "" else local_player_id()
	var npc_id := npc_id_of(host)
	var label := host.get_node_or_null(MARKER_NAME) as Label3D
	var offers := offers_for(npc_id, pid)
	if offers.is_empty():
		if label != null:
			label.visible = false
		return null
	if label == null:
		label = Label3D.new()
		label.name = MARKER_NAME
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.double_sided = false
		label.text = MARKER_TEXT
		label.modulate = MARKER_COLOR
		label.outline_modulate = MARKER_OUTLINE
		label.font_size = MARKER_FONT_SIZE
		label.outline_size = 12
		label.pixel_size = MARKER_PIXEL_SIZE
		label.position = Vector3(0, MARKER_LIFT, 0)
		label.no_depth_test = true
		label.render_priority = 2
		label.set_meta("npc_id", npc_id)
		host.add_child(label)
	label.visible = true
	label.set_meta("offered_quests", offers.duplicate())
	return label


## The marker is on only when the host currently offers work to the player.
static func is_on(host: Node3D, player_id: String = "") -> bool:
	if host == null or not is_instance_valid(host):
		return false
	var label := host.get_node_or_null(MARKER_NAME) as Label3D
	return label != null and label.visible


static func npc_id_of(host: Node) -> String:
	if host == null:
		return ""
	var npc_data: Variant = host.get("npc_data")
	if npc_data != null:
		var id := str(npc_data.get("id"))
		if id != "":
			return id
	if "entity_id" in host:
		return str(host.get("entity_id"))
	return ""


static func local_player_id() -> String:
	var pm := _service("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		return str(pm.call("get_local_player_id"))
	return ""


static func _service(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))
