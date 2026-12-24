extends RefCounted
class_name GatherReach

## GatherReach -- which ready gatherable node a body can reach, in the
## planet-relative frame HarvestService registered the node in.
##
## The live gather door (`GlobeWorldPlayer._try_interact` -> `_try_harvest_nearby`)
## used to have no such door at all: HarvestService.harvest() was reachable
## only from probes and tests, so a player standing on an ore seam or swimming
## over a kelp bed could not gather it. The door needs one honest question --
## "which ready node is in arm's reach?" -- answered here so a headless test
## can drive the exact law the browser drives.
##
## A node's `pos` is a radial vector from the planet centre (`dir * (radius +
## lift + height)`). The body's distance to it is measured as the chord of the
## angular separation (metres = angle * planet_radius) plus the radial gap, so
## a floating-origin rebase or a planet-space teleport never moves a node out
## of reach. Deep-bed plants sit on the sea floor and are gathered from the
## water column above them (PropLayer.DEEP_GATHER_REACH_M = 6 m), so the door's
## reach covers the full band the service's depth gate admits.
const MAX_REACH_M: float = 8.0


## The nearest READY node within `reach_m` of the body, or "".
## `hs` is HarvestService (duck-typed: node_ids / node_record / is_depleted).
static func nearest_ready(hs, body_dir: Vector3, body_r: float,
		planet_radius: float, reach_m: float = MAX_REACH_M) -> String:
	if hs == null or not hs.has_method("node_ids") or not hs.has_method("node_record"):
		return ""
	var best_id: String = ""
	var best_d: float = maxf(reach_m, 0.01)
	var seen: int = 0
	for raw in hs.node_ids():
		var nid: String = str(raw)
		if hs.has_method("is_depleted") and bool(hs.is_depleted(nid)):
			continue
		var rec: Dictionary = hs.node_record(nid)
		var pos_v: Variant = rec.get("pos", null)
		if not (pos_v is Vector3):
			continue
		var pos: Vector3 = pos_v
		var nr: float = pos.length()
		if nr < 0.001:
			continue
		seen += 1
		var ang_m: float = body_dir.angle_to(pos / nr) * planet_radius
		var dr: float = body_r - nr
		var d: float = sqrt(ang_m * ang_m + dr * dr)
		if d <= best_d:
			best_d = d
			best_id = nid
	return best_id
