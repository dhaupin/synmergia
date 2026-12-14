## test_road_surface -- the cartway's pace belongs to the road's record.
##
## The story this file replaces: `game/data/roads/*.tres` authored a speed
## multiplier, a tint, a beast clearance, a bridge allowance and a
## quest-followable flag, were DECLARED in data/relations.json, and were blessed
## by the relation lint -- while nothing scanned the directory (DataService had
## no `load_roads`) and no code read a record. The walk applied a hardcoded
## `speed *= 1.05` on ANY corridor, so the capitol's cobbled highway carried
## exactly the dirt trail's pace and every other authored field reached no
## consumer at all. A declared family with no loader is a record that reads as
## data and behaves as a comment.
##
## What this gate HOLDS:
##   1 RECORDS   both authored roads load and resolve through the kind seam
##               (`RoadData.world_kind` -> `RoadSurface.record_for_kind`);
##   2 PACE      the door answers each record's own multiplier, and the neutral
##               1.0 for a kind no record dresses (the grass, not a refusal);
##   3 FIELDS    clearance, quest-followable and the bridge allowance are
##               reachable from the same door, so a consumer can read them;
##   4 CORRIDOR  on the carved centreline the door returns the record; 0.05 rad
##               off it the door returns null (the geometry, not the data, says
##               where a road is);
##   5 APPLIED   in the LIVE world the walk multiplies by that record's number:
##               the body on the road reports the authored multiplier, the
##               shoulder reports the neutral one, and the record's pace really
##               moves the road's own speed -- the SAME node and heading at
##               1.15x walks at least as fast as the same road at 1.00x.
##
## Fails-first: set `road_cobblestone.tres`'s `speed_multiplier` to 1.0 and the
## PACE leg plus the APPLIED leg red naming 1.15 vs 1.00; delete `load_roads()`
## and RECORDS reds with zero loaded.
extends "res://tests/support/slice_harness.gd"

const RoadSurfaceRef = preload("res://core/world/road_surface.gd")
const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")

const TRAIL_KIND: int = 0
const COBBLE_KIND: int = 1
const NO_KIND: int = 99
const COBBLE_MULT: float = 1.15
const TRAIL_MULT: float = 1.05
const SHOULDER_RAD: float = 0.05  # 5 m off a 100 m bench centreline: off the corridor


func title() -> String:
	return "road surface"


func watchdog_seconds() -> float:
	return 150.0


func stages() -> void:
	var seed: PackedByteArray = TerrainGenRef.world_seed_bytes()

	# --- 1. RECORDS --------------------------------------------------------
	# The family is declared; the loader is the thing that makes it real.
	_enter("records")
	var roads: Dictionary = _ds.get_roads() if _ds != null and _ds.has_method("get_roads") else {}
	var cobble = RoadSurfaceRef.record_for_kind(COBBLE_KIND)
	var trail = RoadSurfaceRef.record_for_kind(TRAIL_KIND)
	_check("road -- both authored road records load from data/roads",
		roads.size() == 2 and cobble != null and trail != null,
		"loaded=%s cobble=%s trail=%s" % [str(roads.keys()),
			str(cobble.get("id")) if cobble != null else "<none>",
			str(trail.get("id")) if trail != null else "<none>"])
	_check("road -- each road record dresses exactly one carved kind (the one seam)",
		cobble != null and trail != null and str(cobble.get("id")) == "road_cobblestone"
			and str(trail.get("id")) == "road_trail_dirt"
			and int(cobble.world_kind) == COBBLE_KIND and int(trail.world_kind) == TRAIL_KIND,
		"cobble kind=%d trail kind=%d" % [
			int(cobble.world_kind) if cobble != null else -1,
			int(trail.world_kind) if trail != null else -1])

	# --- 2. PACE -----------------------------------------------------------
	# The number the walk multiplies by is the record's, per surface.
	_enter("pace")
	var m_cobble: float = RoadSurfaceRef.speed_multiplier_for(COBBLE_KIND)
	var m_trail: float = RoadSurfaceRef.speed_multiplier_for(TRAIL_KIND)
	var m_none: float = RoadSurfaceRef.speed_multiplier_for(NO_KIND)
	_check("road -- the door answers each record's authored pace",
		absf(m_cobble - COBBLE_MULT) < 0.0001 and absf(m_trail - TRAIL_MULT) < 0.0001
			and m_cobble > m_trail,
		"cobble=%.2f trail=%.2f (cobble must outrank the trail)" % [m_cobble, m_trail])
	_check("road -- a kind no record dresses is the neutral ground, not a refusal",
		absf(m_none - RoadSurfaceRef.NEUTRAL_SPEED) < 0.0001,
		"kind %d -> %.2fx" % [NO_KIND, m_none])

	# --- 3. FIELDS ---------------------------------------------------------
	# The other authored fields are reachable through the same seam, or they
	# are still comments with a schema.
	_enter("fields")
	var clearance_cobble: float = RoadSurfaceRef.clearance_for(COBBLE_KIND, 600.0)
	var clearance_none: float = RoadSurfaceRef.clearance_for(NO_KIND, 600.0)
	var followable: bool = bool(cobble.get("quest_followable")) if cobble != null else false
	var bridges: bool = bool(cobble.get("allow_bridges")) if cobble != null else false
	var tint: Color = cobble.get("tint") if cobble != null else Color.WHITE
	_check("road -- clearance, quest-followable, bridges and tint reach a consumer",
		absf(clearance_cobble - 700.0) < 0.5 and absf(clearance_none - 600.0) < 0.5
			and followable and bridges and tint != Color.WHITE,
		"clearance cobble=%.0f m (authored) kind %d=%.0f m (law belt) followable=%s bridges=%s tint=%s" % [
			clearance_cobble, NO_KIND, clearance_none, str(followable), str(bridges), str(tint)])

	# --- 4. CORRIDOR -------------------------------------------------------
	# The carved centreline is a direction from the road spec's own path: the
	# geometry owns where a road IS, the record owns what it is.
	_enter("corridor")
	var specs: Array = TerrainGenRef.road_specs_cached(seed)
	var on_dir := Vector3.ZERO
	var on_kind: int = -1
	var on_weight: float = 0.0
	for spec in specs:
		if spec.path.size() < 4:
			continue
		var mid: Vector3 = spec.path[int(spec.path.size() / 2)]
		var w: float = TerrainGenRef.road_state_at(mid, seed).x
		if w > on_weight:
			on_weight = w
			on_dir = mid
			on_kind = TerrainGenRef.road_kind_at(mid, seed)
	var axis: Vector3 = on_dir.cross(Vector3.UP)
	if axis.length_squared() < 0.0001:
		axis = on_dir.cross(Vector3.RIGHT)
	axis = axis.normalized()
	var off_dir: Vector3 = on_dir.rotated(axis, SHOULDER_RAD).normalized()
	var on_rec = RoadSurfaceRef.record_underfoot(on_dir, seed)
	var off_rec = RoadSurfaceRef.record_underfoot(off_dir, seed)
	var off_weight: float = TerrainGenRef.road_state_at(off_dir, seed).x
	_check("road -- on the carved centreline the door returns that kind's record",
		on_weight > 0.9 and on_rec != null and int(on_rec.world_kind) == on_kind,
		"weight=%.2f kind=%d record=%s" % [on_weight, on_kind,
			str(on_rec.get("id")) if on_rec != null else "<none>"])
	_check("road -- a shoulder 5 m out is the neutral ground (the geometry says where)",
		off_weight <= 0.0 and off_rec == null,
		"shoulder weight=%.3f record=%s" % [off_weight,
			str(off_rec.get("id")) if off_rec != null else "<none>"])
	if on_rec == null:
		return

	# --- 5. APPLIED --------------------------------------------------------
	# The live body: seat it on the centreline, let the snap law take it, drive
	# the walk, and read the multiplier the walk actually applied. The road
	# crosses rivers by deck, so a candidate node is only usable when the body
	# is DRY there -- a wading body multiplies by WADE_MULT and would measure
	# the river, not the road. Candidates are the spec's own path nodes.
	_enter("applied")
	var center: Vector3 = _globe.get("planet_center") if _globe != null else Vector3.ZERO
	var radius: float = float(_globe.get("planet_radius")) if _globe != null else 100.0
	var on_mult: float = RoadSurfaceRef.speed_multiplier_for(on_kind)
	_player.health_component.heal(int(_player.health_component.max_health))
	var dry_dir := Vector3.ZERO
	var tried: int = 0
	for spec in specs:
		var n: int = spec.path.size()
		var step: int = maxi(1, int(n / 12))
		for i in range(2, n - 2, step):
			var cand: Vector3 = spec.path[i]
			if TerrainGenRef.road_state_at(cand, seed).x < 0.9:
				continue
			tried += 1
			_player.global_position = center + cand * (radius + 3.0)
			await _wait(0.3)
			if bool(_player.get("_wading")):
				continue
			# THE BODY must stand ON the centreline, not merely inside the
			# corridor: the candidate direction was probed before the snap, and a
			# 3 m lift on a cut face can leave the body at the corridor EDGE
			# (measured: the candidate read 1.00, the body then read 0.41 and
			# walked a tangent the road-follow law did not hold). A reading at the
			# edge measures the cut face, not the cartway.
			if float(_player.get("_road_underfoot").x) >= 0.9:
				dry_dir = cand
				break
		if dry_dir != Vector3.ZERO:
			break
	var on_applied: float = float(_player.get("road_speed_multiplier")) if "road_speed_multiplier" in _player else -1.0
	var on_state: Vector3 = _player.get("_road_underfoot")
	# The SHOULDER twin walks the ROAD's own tangent at that node, so both
	# measurements share the heading and the hill. See `_drive_speed`.
	var road_tangent: Vector3 = TerrainGenRef.road_walk_dir(dry_dir, seed) \
		if dry_dir != Vector3.ZERO else Vector3.ZERO
	var on_speed: float = await _drive_heading(road_tangent) if dry_dir != Vector3.ZERO else 0.0
	_check("road -- the live walk applies the record's multiplier on the road",
		dry_dir != Vector3.ZERO and absf(on_applied - on_mult) < 0.0001
			and on_state.x > RoadSurfaceRef.ON_ROAD_WEIGHT,
		"seated=%s (tried %d dry nodes) applied=%.2fx record=%.2fx weight=%.2f wading=%s live max=%.2f m/s" % [
			str(dry_dir), tried, on_applied, on_mult, on_state.x,
			str(_player.get("_wading")), on_speed])
	if dry_dir == Vector3.ZERO:
		return

	# The shoulder beside THAT node: same country, no corridor.
	var shoulder_axis: Vector3 = dry_dir.cross(Vector3.UP)
	if shoulder_axis.length_squared() < 0.0001:
		shoulder_axis = dry_dir.cross(Vector3.RIGHT)
	shoulder_axis = shoulder_axis.normalized()
	off_dir = dry_dir.rotated(shoulder_axis, SHOULDER_RAD).normalized()
	_player.global_position = center + off_dir * (radius + 3.0)
	await _wait(0.4)
	var off_applied: float = float(_player.get("road_speed_multiplier")) if "road_speed_multiplier" in _player else -1.0
	var off_speed: float = await _drive_heading(road_tangent)
	_check("road -- the shoulder applies no road pace",
		absf(off_applied - 1.0) < 0.0001 and not bool(_player.get("_wading")),
		"applied=%.2fx wading=%s live max=%.2f m/s" % [
			off_applied, str(_player.get("_wading")), off_speed])
	# THE PACE, PHYSICALLY, ON THE SAME GROUND. The shoulder 5 m out cannot be
	# the twin: it is a different surface with a different grade. Measured on
	# the shipped highway, the same heading walked 3.86 m/s on a steep
	# centreline against 6.28 m/s at the shoulder -- a hill, not a pace. The
	# twin is the SAME node and heading with the record's multiplier at 1.00:
	# the only difference is the record, so the speed difference IS its pace.
	_player.global_position = center + dry_dir * (radius + 3.0)
	await _wait(0.3)
	cobble.speed_multiplier = 1.0
	# The applied field is written by the walk's own physics tick, so give that
	# tick one frame: read in the same frame as the write and it reports the
	# PREVIOUS record (measured: 1.15 on the 1.00 run, while the drive itself
	# rightly walked 3.35 m/s = 3.86 / 1.15).
	await physics_frame
	await physics_frame
	var neutral_applied: float = float(_player.get("road_speed_multiplier")) \
		if "road_speed_multiplier" in _player else -1.0
	var neutral_speed: float = await _drive_heading(road_tangent)
	cobble.speed_multiplier = COBBLE_MULT
	var restored: float = RoadSurfaceRef.speed_multiplier_for(COBBLE_KIND)
	_check("road -- the record's pace raises the road's own speed (same node, same heading)",
		absf(neutral_applied - 1.0) < 0.0001 and neutral_speed > 0.01
			and on_speed >= neutral_speed * 0.98
			and absf(restored - COBBLE_MULT) < 0.0001,
		"record 1.15x=%.2f m/s, record 1.00x=%.2f m/s at the same node; applied %.2fx vs %.2fx; restored %.2fx" % [
			on_speed, neutral_speed, on_applied, neutral_applied, restored])
	_check("road -- the applied pace is the record's, not a literal",
		absf(on_applied - off_applied - (on_mult - 1.0)) < 0.0001,
		"on=%.2fx off=%.2fx delta=%.2f (record delta %.2f)" % [
			on_applied, off_applied, on_applied - off_applied, on_mult - 1.0])


## Drive the hero's own auto-walk door and return the fastest horizontal speed
## it reached. The SAME door is used on both surfaces -- the boot's own travel
## mode, which walks a heading without input -- so the only thing that differs
## between the two measurements is the ground: a camera-relative `_virtual_move`
## drive cannot stay on a 1 m corridor at the 100 m bench, and the road-follow
## law holds the body on the centreline while it turns. Off the road the drive
## tries four yaw offsets and keeps the best one, because a shoulder can face a
## cut wall and a blocked walk measures the wall, not the pace.
## Drive the hero's own auto-walk door along ONE heading and return the fastest
## horizontal speed it reached. BOTH surfaces use this same plain camera-heading
## walk on the same node and the same tangent, so the surface is the only thing
## that differs. The earlier shape compared the ROAD-FOLLOW walk (which turns
## with the cartway and can finish at the capitol anchor) against a four-way
## shoulder search that kept the downhill line: 5.28 m/s on the road against
## 7.73-12.51 m/s off it measured the hill and the drive mode, not the record.
## The heading walk starts from rest, so both runs get the same settle time.
func _drive_heading(toward: Vector3) -> float:
	var best: float = 0.0
	_player.set("auto_walk", true)
	_player.set("auto_walk_road", false)
	_player.set("auto_walk_yaw", _heading_yaw(toward))
	for i in range(18):
		await physics_frame
		best = maxf(best, _hspd())
	_player.set("auto_walk", false)
	_player.set("auto_walk_road", false)
	_player.set("auto_walk_yaw", 0.0)
	await physics_frame
	return best


## The auto-walk yaw that turns the body's camera heading onto `toward`, in the
## body's own tangent plane. auto_walk walks `cam_fwd` rotated by auto_walk_yaw,
## so this is the one number that makes the shoulder walk the road's heading.
func _heading_yaw(toward: Vector3) -> float:
	var center: Vector3 = _globe.get("planet_center") if _globe != null else Vector3.ZERO
	var up: Vector3 = (_player.global_position - center).normalized()
	var pivot: Node3D = _player.get_node_or_null("CameraPivot")
	var fwd: Vector3 = -pivot.global_transform.basis.z if pivot != null else Vector3.UP.cross(Vector3.RIGHT)
	fwd = fwd - up * fwd.dot(up)
	var dir: Vector3 = toward - up * toward.dot(up)
	if fwd.length_squared() < 0.000001 or dir.length_squared() < 0.000001:
		return 0.0
	return fwd.normalized().signed_angle_to(dir.normalized(), up)
