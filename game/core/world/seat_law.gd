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


## The world node that owns this body's planet frame. ONE order, so two copies
## of a frame can never disagree about which one is true:
##   1. the nearest ANCESTOR that declares `planet_center` -- the world owns the
##      frame and keeps it in sync with the floating-origin rebase;
##   2. the body's own `planet_center`, when it was spawned beside its world (an
##      agent body, a unit fixture) and no ancestor carries one;
##   3. the session's local body.
## Null when nothing declares one -- a planar room or a bare fixture, where
## world +Y is the truth. A node (or ancestor) declaring `planar_seat` is such
## a room and stops the walk: its floor is world +Y, never a radial.
##
## PRESENCE answers "is there a frame", never the VALUE. A small globe (the
## 1200 m moon, the 100 m bench) sits on the world ORIGIN, so its centre is
## (0,0,0) -- a legal centre. The older laws read zero as "no planet frame" and
## stood every wildlife body on world +Y, which is a lying body on those globes.
static func planet_owner(node: Node) -> Node:
	if node == null:
		return null
	# The WORLD first. A body that carries its own copy of the centre (the hero,
	# an agent body) reads a copy, and a copy must never overrule the scene that
	# owns the frame: after a rebase the two would answer different centres.
	var n: Node = node
	while n != null:
		# A PLANAR room is a frame declaration too, and the nearest declaration
		# wins: a dungeon boss parented under globe_world used to inherit the
		# globe's radial and stand 90.0 deg off its own room floor. Measured
		# in `test_dungeon_seat`.
		if "planar_seat" in n and bool(n.planar_seat):
			return null
		if n != node and "planet_center" in n:
			return n
		n = n.get_parent()
	# No world above the body: a copy it carries is the only frame it has.
	if "planet_center" in node:
		return node
	# A body spawned beside the world instead of under it (a fixture body in a
	# test, a body the spawn door parents to the tree root) still rides the
	# session's frame: the local body the player walks in.
	var tree: SceneTree = node.get_tree()
	var pm: Node = tree.root.get_node_or_null("PlayerManager") if tree != null and tree.root != null else null
	# A FREED local body is not a frame. `PlayerManager.local_player` keeps
	# pointing at a freed node after its owner is torn down (a booted globe
	# handed back, a character screen), and assigning a freed instance to a
	# typed Node is an ENGINE ERROR on every body's physics frame -- measured:
	# 98 errors a second from nine dungeon enemies after a globe teardown, so
	# the test's own log could not be read. Read it untyped, validate, THEN use.
	var local = pm.get("local_player") if pm != null and is_instance_valid(pm) else null
	if local != null and is_instance_valid(local) and "planet_center" in local:
		return local
	return null


## Does this body stand in a planet frame at all?
static func has_planet_frame(node: Node) -> bool:
	return planet_owner(node) != null


## The world-space centre of the planet frame `node` stands in (the world's
## `planet_center`, kept in sync with the floating-origin rebase), or
## Vector3.ZERO when no frame owns it. A caller that judges a globe point by
## direction must subtract THIS centre, never the world origin: after a rebase
## the origin is metres from the body while the centre is a whole radius away.
static func planet_center_of(node: Node) -> Vector3:
	if node == null:
		return Vector3.ZERO
	var owner: Node = planet_owner(node)
	if owner == null:
		return Vector3.ZERO
	var c: Variant = owner.get("planet_center")
	if c is Vector3:
		return c as Vector3
	return Vector3.ZERO


## The up this body stands on: the radial from its planet frame's centre, or
## world +Y when no ancestor owns a frame. A body exactly AT the centre has no
## radial and keeps world +Y.
static func planet_up(body: Node3D) -> Vector3:
	if body == null:
		return Vector3.UP
	var owner: Node = planet_owner(body)
	if owner == null:
		return Vector3.UP
	var center: Vector3 = owner.get("planet_center")
	var rel: Vector3 = body.global_position - center
	if rel.length() < 0.001:
		return Vector3.UP
	return rel.normalized()


## Stand a body on `up` with its -Z on `face`. `stand` keeps the face a body
## already has; this one puts it where the caller asks (a walk heading, a rest
## facing), with the same horizon projection and the same refusal rules. A face
## parallel to the up falls back to a horizontal hint, because "face the sky" is
## not a heading a body can stand on.
static func face(node: Node3D, face_dir: Vector3, up: Vector3) -> bool:
	if node == null or up.length_squared() < 0.000001:
		return false
	var u: Vector3 = up.normalized()
	var f: Vector3 = face_dir - u * face_dir.dot(u)
	if f.length_squared() < 0.000001:
		f = Vector3.FORWARD - u * Vector3.FORWARD.dot(u)
	if f.length_squared() < 0.000001:
		f = Vector3.RIGHT - u * Vector3.RIGHT.dot(u)
	if f.length_squared() < 0.000001:
		return false
	node.global_transform.basis = Basis.looking_at(f.normalized(), u)
	return true


## Aim `node`'s face (-Z) at `target` while its up stands on the seat's horizon:
## the VIEW half of the same law a body obeys. A receipt camera is a body at a
## seat, so its up is the radial, never world +Y: an aim with a world-up hint on
## a globe seat shows a level world on its side, and a reader rightly calls that
## a broken world. `Basis.looking_at` puts the up hint on the node's own Y, so
## the view carries NO roll around the line of sight. False when the seat up is
## empty, or when the target sits on the seat's own pole (there is no horizon to
## stand the view on).
static func aim(node: Node3D, target: Vector3, up: Vector3) -> bool:
	if node == null or up.length_squared() < 0.000001:
		return false
	var u: Vector3 = up.normalized()
	var to_target: Vector3 = target - node.global_position
	var dir: Vector3 = to_target - u * to_target.dot(u)
	if dir.length_squared() < 0.000001:
		return false
	node.global_transform.basis = Basis.looking_at(dir.normalized(), u)
	return true


## A view's ROLL against its seat, in signed degrees: 0 is level, 90 shows the
## world on its side, 180 is upside down. Read as atan2(right . up, view_up . up)
## so the view's own up answers the pole too -- `abs(right . up)` alone calls an
## upside-down camera level.
static func roll_deg(node: Node3D, up: Vector3) -> float:
	if node == null or up.length_squared() < 0.000001:
		return -1.0
	var u: Vector3 = up.normalized()
	var b: Basis = node.global_transform.basis
	return rad_to_deg(atan2(b.x.dot(u), b.y.dot(u)))
