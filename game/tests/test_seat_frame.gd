## test_seat_frame -- where the first-quest giver actually stands, and why.
##
## The story this file replaces: a booting village held TWO elders. The
## world-content roster (town_npcs in world_content_main.tres, the globe's
## authored seats) placed one on its bearing/reach through the walk law; the
## planar offering sweep placed a second at bind_point + spawn_offset converted
## to the globe -- 15 m away and, on the boot bench, 118 m up the terrain. A
## TALK could target either, and "123 m to the first quest giver" was the gap
## between the body a player could see and the body the data described. It was
## not a coordinate-frame translation: both seats are correct, they were just
## two seats for one NPC.
##
## What this gate HOLDS:
##   1 ONE BODY   exactly one live entity carries the giver's data id, and a
##                second sweep does not create a twin;
##   2 HERO SEAT  the hero stands at the walk law's answer for its own
##                direction (planet radius + tile lift + walk height + skin);
##   3 GIVER SEAT the giver stands at the ROSTER's authored seat through the
##                SAME walk law -- the frame is shared, not converted;
##   4 GAP        the live hero-to-giver distance is the distance between those
##                two authored seats, so the walk is an authored number (reach
##                rad * planet radius) and not a frame defect. The receipt
##                prints that number at the authored radius;
##   5 CONTROL    the planar door's own answer for the same NPC is a DIFFERENT
##                point, outside interaction reach -- if the sweep owned the id
##                again, the player would walk to the wrong seat.
##
## What this file does NOT claim: that the authored distance is short. The
## roster seats the elder 0.009 rad out (180 m at the 20 km planet, and a
## terrain-riding 100 m on the 100 m bench, where an 8 m reach floor becomes
## 4.6 degrees of a planet-scale heightfield). Whether the first giver should
## stand closer is an authoring decision; this gate pins the number.
extends "res://tests/support/slice_harness.gd"

const GIVER_ID := "npc_village_elder"
const INTERACT_REACH := 12.0  # UIPanel.DEFAULT_MAX_INTERACT_DISTANCE
const SEAT_TOLERANCE_M := 1.0
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")


func title() -> String:
	return "seat frame"


func watchdog_seconds() -> float:
	return 120.0


func stages() -> void:
	var r_m: float = ZoneSpawner.world_radius()

	# --- 1. ONE BODY -------------------------------------------------------
	# One NPC, one seat. The sweep is idempotent by LOOKUP, not by its own
	# bookkeeping, so ask it again and count what the world holds.
	_enter("one body")
	if _ss != null and _ss.has_method("spawn_all_offering_npcs"):
		_ss.spawn_all_offering_npcs()
	await _wait(0.2)
	var givers: Array = _all_npcs(GIVER_ID)
	var giver = givers[0] if givers.size() > 0 else null
	_check("seat frame -- one live body carries the giver's id (no twin seat)",
		givers.size() == 1,
		"%d live entities for '%s' after a second offering sweep" % [givers.size(), GIVER_ID])
	if giver == null:
		return

	# --- 2. HERO SEAT ------------------------------------------------------
	# The hero is the world scene's own child; its seat is the walk law's
	# answer in its own direction.
	_enter("hero seat")
	var hero_pos: Vector3 = _player.global_position
	var tile_lift: float = float(_globe.get("TILE_LIFT")) if _globe != null else 0.52
	var skin: float = float(_globe.get("PLAYER_SKIN")) if _globe != null else 1.0
	var hero_dir: Vector3 = hero_pos.normalized()
	var hero_seat: Vector3 = hero_dir * (r_m + tile_lift + _walk(hero_dir) + skin)
	var hero_err: float = hero_pos.distance_to(hero_seat)
	_check("seat frame -- the hero stands at the walk law's answer for its own direction",
		hero_err <= SEAT_TOLERANCE_M,
		"hero=%s predicted=%s (%.2f m apart; radius %.0f, lift %.2f, walk %.2f, skin %.1f)" % [
			str(hero_pos), str(hero_seat), hero_err, r_m, tile_lift, _walk(hero_dir), skin])

	# --- 3. GIVER SEAT -----------------------------------------------------
	# The roster row is the seat. Rebuild it the way _spawn_town_npc does:
	# the spawn plaza's tangent frame, the authored bearing, the authored
	# reach (with the bench floor), the SAME walk law for the lift.
	_enter("giver seat")
	var giver_pos: Vector3 = (giver as Node3D).global_position
	var row: Dictionary = _roster_row(GIVER_ID)
	var seat := _roster_seat(row, r_m, tile_lift)
	var seat_err: float = giver_pos.distance_to(seat)
	_check("seat frame -- the giver stands at the roster's authored seat through the same walk law",
		not row.is_empty() and seat_err <= SEAT_TOLERANCE_M,
		"row=%s live=%s predicted=%s (%.2f m apart, tolerance %.1f)" % [
			str(row), str(giver_pos), str(seat), seat_err, SEAT_TOLERANCE_M])

	# --- 4. GAP ------------------------------------------------------------
	# The distance a player walks is the distance between those two seats.
	# Predict it from the same expressions; if a frame or a body moved, the
	# live distance stops matching the prediction.
	_enter("gap")
	var live_gap: float = hero_pos.distance_to(giver_pos)
	var predicted_gap: float = hero_seat.distance_to(seat)
	var authored_m: float = float(row.get("reach_rad", 0.0)) * r_m if not row.is_empty() else -1.0
	_check("seat frame -- the hero-to-giver gap is the distance between two authored seats",
		absf(live_gap - predicted_gap) <= SEAT_TOLERANCE_M,
		"live=%.2f m predicted=%.2f m (roster reach %.5f rad = %.1f m at radius %.0f); gap %.1f m" % [
			live_gap, predicted_gap, float(row.get("reach_rad", 0.0)) if not row.is_empty() else -1.0,
			authored_m, r_m, live_gap])

	# --- 5. CONTROL: the other door's seat ---------------------------------
	# The planar sweep answers a different point for this NPC. That point is
	# what a second body used to stand on; it must stay outside reach of the
	# roster seat, so a fallback cannot silently become the seat a player is
	# sent to.
	_enter("control")
	var npc = _ds.get_npc(GIVER_ID)
	var zone = _ds.get_zone(str(npc.zone_id)) if npc != null and _ds != null else null
	var planar_seat := Vector3.ZERO
	var planar_gap := -1.0
	if npc != null and zone != null:
		var planar: Vector3 = (zone.bind_point as Vector3) + (npc.spawn_offset as Vector3)
		planar_seat = ZoneSpawner.planar_to_surface(planar, Vector3(1, 0, 0) * r_m, r_m)
		planar_gap = planar_seat.distance_to(seat)
	_check("seat frame -- the planar door's answer for the giver is a different seat, outside reach",
		planar_seat.length_squared() > 0.0 and planar_gap > INTERACT_REACH,
		"planar door=%s roster seat=%s (%.2f m apart; reach %.1f) -- two doors, two seats, one owner" % [
			str(planar_seat), str(seat), planar_gap, INTERACT_REACH])

	# --- 6. MONOTONE -------------------------------------------------------
	# The planar door still does real work for the zones it owns (planar
	# worlds and instanced rooms): a point twice as far along a zone's frame
	# lands farther from the anchor.
	_enter("monotone")
	var anchor: Variant = preload("res://core/world/region_pins.gd").zone_globe_position(str(npc.zone_id)) if npc != null else null
	var anchor_unit: Vector3 = (anchor as Vector3).normalized() if anchor is Vector3 else Vector3.ZERO
	var near_pt: Vector3 = ZoneSpawner.planar_to_surface(Vector3(-6, 0, 1), anchor_unit * r_m, r_m)
	var far_pt: Vector3 = ZoneSpawner.planar_to_surface(Vector3(-12, 0, 2), anchor_unit * r_m, r_m)
	_check("seat frame -- doubling the authored planar offset moves the point further out",
		anchor_unit.length_squared() > 0.0 and far_pt.distance_to(anchor_unit * r_m) > near_pt.distance_to(anchor_unit * r_m),
		"near=%.2f m far=%.2f m from the anchor" % [
			near_pt.distance_to(anchor_unit * r_m), far_pt.distance_to(anchor_unit * r_m)])


## The walk height the whole world shares (clipmap law, terrain law when the
## ground is not streamed -- they answer the same function in a headless run).
func _walk(dir: Vector3) -> float:
	if _globe != null and _globe.get("clipmap") != null:
		return float(_globe.clipmap.walk_surface_h(dir))
	return float(TerrainGenRef.terrain_height(dir, TerrainGenRef.world_seed_bytes()))


## The world content record's row for an NPC, or {} when the record does not
## name it (then no roster seat exists and this gate cannot speak for it).
func _roster_row(npc_id: String) -> Dictionary:
	if _ds == null or not _ds.has_method("get_world_content"):
		return {}
	var content = _ds.get_world_content("main")
	if content == null or not content.has_method("town_npc_plan"):
		return {}
	for row in content.town_npc_plan():
		if str(row.get("npc_id", "")) == npc_id:
			return row
	return {}


## _spawn_town_npc's own arithmetic, in one place: the spawn plaza frame, the
## authored bearing, the authored reach padded to its scale-free floor, and the
## walk law's lift.
func _roster_seat(row: Dictionary, r_m: float, tile_lift: float) -> Vector3:
	if row.is_empty():
		return Vector3.ZERO
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var reach: float = float(row.get("reach_rad", 0.0))
	var reach_floor: float = 0.0 if r_m > 1000.0 else 8.0 / maxf(r_m, 1.0)
	var eff: float = maxf(reach, reach_floor)
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var dir: Vector3 = (center + east * (eff * cos(rad)) + north * (eff * sin(rad))).normalized()
	return dir * (r_m + tile_lift + _walk(dir) + 0.4)


## Every live entity whose own data id is `npc_id` (the registry keys how it
## likes; the id is the fact).
func _all_npcs(npc_id: String) -> Array:
	var out: Array = []
	if _es == null or not _es.has_method("get_all_entities"):
		return out
	for ent in _es.get_all_entities():
		if is_instance_valid(ent) and ent.get("npc_data") != null \
				and str(ent.npc_data.id) == npc_id:
			out.append(ent)
	return out
