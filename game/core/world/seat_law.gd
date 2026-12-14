## SeatLaw - the ONE law that stands a body on the ground it stands on.
##
## A body's up comes from its SEAT (the local radial on the globe), never from
## world +Y, and never from a basis written where the body was PLACED. Two
## measured defects in the same round had that one shape:
##   - the nine capitol NPCs stood 87.1-87.3 deg off their own radial, because
##     `GlobeWorld._align_radial` wrote a LOCAL basis and the roster reparented
##     them under `capitol_monolith`, whose own node basis is a tangent frame;
##   - the HERO body stood 88.2 deg off its radial, because the globe player
##     body never re-derived an up at all: it walked a sphere with world +Y, so
##     wherever its seat is not the pole the hero lay on its side.
##
## The law KEEPS the face the body already has (the body's -Z, projected onto
## the new horizon), so standing a body never spins it.
extends RefCounted
class_name SeatLaw


## Stand `node` on `up`, keeping its face. False when the up is empty (a zero
## vector is a silent refusal) or when the face is parallel to it (no horizon
## to project onto).
static func stand(node: Node3D, up: Vector3) -> bool:
	if node == null or up.length_squared() < 0.000001:
		return false
	var u: Vector3 = up.normalized()
	var face: Vector3 = -node.global_transform.basis.z
	face = face - u * face.dot(u)
	if face.length_squared() < 0.000001:
		return false
	node.global_transform.basis = Basis.looking_at(face.normalized(), u)
	return true


## The angle between a body's up and the seat it should stand on, in degrees.
## A standing body measures ~0; lying down ~90; upside down ~180.
static func tilt_deg(node: Node3D, up: Vector3) -> float:
	if node == null or up.length_squared() < 0.000001:
		return -1.0
	var body_up: Vector3 = node.global_transform.basis.y
	if body_up.length_squared() < 0.000001:
		return -1.0
	return rad_to_deg(body_up.normalized().angle_to(up.normalized()))
