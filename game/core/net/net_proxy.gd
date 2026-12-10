## net_proxy.gd -- a body that stands where somebody else's body stands.
##
## A proxy is NOT an entity: it is not registered with EntityService, it takes
## no damage, holds no aggro and runs no AI. It exists so a client can see a
## hero it does not own. Anything that needs a real body (combat, loot, quests)
## must still happen on that body's owner.
extends Node3D
class_name NetProxy

const SMOOTH_RATE: float = 12.0

var entity_id: String = ""
var target_position: Vector3 = Vector3.ZERO
var target_yaw: float = 0.0
var last_tick: int = -1
var ticks_seen: int = 0


func _init(id: String = "") -> void:
	entity_id = id
	name = "NetProxy_%s" % id


## Take one published state for this body.
func apply(p: Vector3, yaw: float, tick: int) -> void:
	target_position = p
	target_yaw = yaw
	last_tick = tick
	ticks_seen += 1


## Move toward the last published state. A proxy is a presentation, so it
## eases; `snap` is what a fresh join uses so it never slides in from origin.
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	var k: float = 1.0 - exp(-SMOOTH_RATE * delta)
	position = position.lerp(target_position, k)
	rotation.y = lerp_angle(rotation.y, target_yaw, k)


func snap() -> void:
	position = target_position
	rotation.y = target_yaw


func distance_to_target() -> float:
	return position.distance_to(target_position)
