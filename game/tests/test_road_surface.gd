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
##               shoulder reports the neutral one, and the same body never
##               walks slower on the road than on its own shoulder.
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
			if float(_player.get("_road_underfoot").x) > RoadSurfaceRef.ON_ROAD_WEIGHT:
				dry_dir = cand
				break
		if dry_dir != Vector3.ZERO:
			break
	var on_applied: float = float(_player.get("road_speed_multiplier")) if "road_speed_multiplier" in _player else -1.0
	var on_state: Vector3 = _player.get("_road_underfoot")
	var on_speed: float = await _drive_speed(true) if dry_dir != Vector3.ZERO else 0.0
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
	var off_speed: float = await _drive_speed(false)
	_check("road -- the shoulder applies no road pace",
		absf(off_applied - 1.0) < 0.0001 and not bool(_player.get("_wading")),
		"applied=%.2fx wading=%s live max=%.2f m/s" % [
			off_applied, str(_player.get("_wading")), off_speed])
	# The ratio this leg can honestly claim: the road NEVER walks slower than
	# its own shoulder. It deliberately does not claim the ratio equals the
	# record's multiplier -- the corridor is graded and the shoulder 5 m out is
	# the cut face, so terrain slope moves the measured number (observed 1.6x
	# against an authored 1.15x). The MULTIPLIER itself is held by the leg
	# above, which reads what the walk applied rather than inferring it from two
	# speeds a slope also multiplies.
	var ratio: float = on_speed / off_speed if off_speed > 0.01 else 0.0
	_check("road -- the same body never walks slower on the road than on its shoulder",
		off_speed > 0.01 and ratio >= 1.0,
		"on=%.2f m/s off=%.2f m/s ratio=%.2fx (authored %.2fx; the excess is the cut face's slope)" % [
			on_speed, off_speed, ratio, on_mult])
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
func _drive_speed(on_road: bool) -> float:
	var best: float = 0.0
	_player.set("auto_walk", true)
	_player.set("auto_walk_road", on_road)
	var yaws: Array = [0.0] if on_road else [0.0, PI / 2.0, PI, -PI / 2.0]
	for yaw in yaws:
		_player.set("auto_walk_yaw", float(yaw))
		for i in range(30 if on_road else 18):
			await physics_frame
			best = maxf(best, _hspd())
	_player.set("auto_walk", false)
	_player.set("auto_walk_road", false)
	_player.set("auto_walk_yaw", 0.0)
	await physics_frame
	return best
