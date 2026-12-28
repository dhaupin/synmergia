## HouseDoor -- the real plot door (round 109).
##
## One node serves both sides of the doorway:
##   inside = false  the door on the house front on the plot: press E to enter
##                   HousingService.enter_house(player, plot_id).
##   inside = true   the exit door inside the house interior: press E to leave
##                   HousingService.leave_house(player).
##
## The service owns every gate (owner / visitor list, no house, no deed) and
## answers {ok, reason, message}; this node only carries the press and names
## the plot. Joins the "house_doors" group so the globe body's E chain and its
## HUD prompt (`nearest_interact_prompt`) resolve it the way they resolve the
## other world props.
extends Node3D

var plot_id: String = ""
## true on the interior exit door; false on the exterior front door.
var inside: bool = false
## The door panel colour: dark timber on the outside, pale inside the room.
@export var panel_color: Color = Color(0.3, 0.2, 0.12, 1.0)
@export var panel_size: Vector3 = Vector3(0.9, 2.0, 0.12)
## The panel hangs ajar on a hinge at its left edge. A closed slab filled 0.9 m
## of the 1.2 m doorway and hid the room behind it from the doorway camera
## (round 110 browser receipt); an open door also reads as a door you may walk
## through. Purely visual: the door has no collider, the gate is try_interact.
@export var open_angle_deg: float = 72.0
## Test seam: a door built by a test service reads THAT service instead of the
## autoload. Production leaves it null and reads /root/HousingService.
var service_override: Node = null


func _ready() -> void:
	add_to_group("house_doors")
	# The plot id is a script property AND meta, so group readers (a test's
	# node census, an inspector) find the plot without touching the script.
	set_meta("plot_id", plot_id)
	set_meta("inside", inside)
	if get_node_or_null("Panel") == null:
		_build_panel()


func _housing() -> Node:
	if service_override != null and is_instance_valid(service_override):
		return service_override
	var tree := get_tree()
	return tree.root.get_node_or_null(NodePath("HousingService")) if tree != null and tree.root != null else null


func _build_panel() -> void:
	var hinge := Node3D.new()
	hinge.name = "Hinge"
	hinge.position = Vector3(-panel_size.x * 0.5, 0.0, 0.0)
	hinge.rotation.y = deg_to_rad(open_angle_deg)
	add_child(hinge)
	var mesh := MeshInstance3D.new()
	mesh.name = "Panel"
	var box := BoxMesh.new()
	box.size = panel_size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = panel_color
	box.material = mat
	mesh.mesh = box
	mesh.position = Vector3(panel_size.x * 0.5, 0.0, 0.0)
	hinge.add_child(mesh)


## The HUD prompt. Both sides name the same key; the exit says what it does.
func get_interaction_prompt() -> String:
	if inside:
		return "[E] Leave the house"
	return "[E] Enter the house"


## Press E on the door. Returns the service's {ok, reason, message} so a
## refusal names its reason (not_on_list, no_house, unowned, ...).
func try_interact(player) -> Dictionary:
	var svc := _housing()
	if svc == null:
		return {"ok": false, "reason": "no_service", "message": "The door does not answer."}
	if inside:
		if not svc.has_method("leave_house"):
			return {"ok": false, "reason": "no_service", "message": "The door does not answer."}
		return svc.leave_house(player)
	if not svc.has_method("enter_house"):
		return {"ok": false, "reason": "no_service", "message": "The door does not answer."}
	return svc.enter_house(player, plot_id)
