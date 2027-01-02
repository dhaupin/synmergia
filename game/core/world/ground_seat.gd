## GroundSeat -- the ONE seat law for content placed on a globe's ground.
##
## A prop is placed at a DIRECTION, never at a Y. The ground law says how high
## the DRAWN ground stands at that direction (the clipmap's walk surface, or a
## provider's ground_height), and the seat is `dir * (radius + lift + h)`.
## Writing `dir * (radius + lift)` instead buries a prop under the plaza (the
## plaza flat stands ~28 m above the bare shell on the 20 km planet) and
## writing a WORLD anchor into a node whose parent already stands somewhere
## throws it a whole radius away -- the capitol's ankh, moon gate, bout stones
## and Concord shrine measured 8,914-9,040 m off the capitol that way.
##
## Two readers, because a seat is only half the law:
##   `world(...)`  the world-space seat. The parent is at the planet origin
##                 with an identity frame (the StarterVillage root).
##   `local(...)`  the seat in the PARENT's frame. The parent already stands
##                 on the ground and carries its own basis (CapitolMonolith,
##                 the ferry, a room root). `to_local` on the parent is the
##                 conversion, so a rotated parent cannot tilt the seat.
## and the matching up: `radial_basis(...)` in world space,
## `radial_basis_local(...)` in the parent's frame.
##
## Tabs, ASCII only; static helpers, no autoload, no class_name (a probe
## preloads it in --script mode, where autoloads do not exist).
extends RefCounted

const SeatLaw = preload("res://core/world/seat_law.gd")


## The height the ground law puts under a direction: the renderer's lift plus
## the law's own height. The ONE arithmetic every seat shares.


static func seat_h(dir: Vector3, lift: float, ground_h: Callable) -> float:
	var d: Vector3 = dir.normalized()
	return lift + float(ground_h.call(d))


## The world-space seat for a direction (planet centre at the origin).


static func world(dir: Vector3, planet_radius: float, lift: float,
		ground_h: Callable) -> Vector3:
	var d: Vector3 = dir.normalized()
	return d * (planet_radius + seat_h(d, lift, ground_h))


## The seat in `parent`'s own frame. `world(...)` answers a point in the
## PLANET frame (the world root's space), so the conversion adds the planet
## centre before `to_local`: the globe's floating origin translates the world
## root a whole radius from the world origin, and a seat written as a bare
## world point lands one radius away (measured: 20,028 m). `SeatLaw` owns the
## centre, so this reads it instead of guessing.
static func local(parent: Node3D, dir: Vector3, planet_radius: float,
		lift: float, ground_h: Callable) -> Vector3:
	var seat: Vector3 = world(dir, planet_radius, lift, ground_h)
	if parent == null or not is_instance_valid(parent):
		return seat
	return parent.to_local(SeatLaw.planet_center_of(parent) + seat)


## up = the radial (the ground normal on a globe), east tangent-derived.


static func radial_basis(dir: Vector3) -> Basis:
	var up: Vector3 = dir.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length_squared() < 0.000001:
		east = Vector3(1, 0, 0).cross(up)
	east = east.normalized()
	return Basis(east, up, east.cross(up).normalized())


## The same frame expressed in `parent`'s space, so a node placed under a
## rotated root still stands upright on its own radial.


static func radial_basis_local(parent: Node3D, dir: Vector3) -> Basis:
	var b: Basis = radial_basis(dir)
	if parent == null or not is_instance_valid(parent):
		return b
	return parent.global_transform.basis.inverse() * b


## How far a seat is off the law, in metres. `rel` is the node's position
## relative to the planet centre; `dir` the direction the seat is authored at.
## A hand-set Y answers a residual of the law's own height (metres, never
## noise), which is what the ground-riding probe fails on.


static func residual(rel: Vector3, planet_radius: float, lift: float,
		ground_h: Callable, dir: Vector3 = Vector3.ZERO) -> float:
	var d: Vector3 = dir.normalized() if dir.length_squared() > 0.000001 else rel.normalized()
	return rel.length() - (planet_radius + seat_h(d, lift, ground_h))
