## test_seat_frame -- two coordinate frames disagreed, and the player paid the
## walk: zone data is planar (the elder's authored offset is 10.82 m from the
## zone's seat) while every body lives on a globe. A data-authored NPC used to
## be placed at raw planar metres, which is not a place on a 100 m planet at all.
##
## What this gate HOLDS:
##   1 LIVE     the giver exists and stands in GLOBE space (its distance from
##              the world centre is the planet's scale, not a planar offset of
##              a few metres) -- the one conversion door placed it;
##   2 LAW      the live position is the conversion's own answer (the same
##              planar point, anchor direction and world radius), within the
##              measured seating wiggle;
##   3 MONOTONE the conversion does real work: a point twice as far along the
##              zone's frame lands farther from the anchor.
##
## What this gate PINS, with the number on the receipt:
##   4 PINNED GAP  the live hero and the live giver are still 123 m apart. The
##              hero is anchored on the GLOBE SCENE (`planet_center +
##              dir * (radius + lift)`), while data NPCs are parented under
##              `world_root` and seated in that node's frame; the two frames
##              differ by a translation. Until those agree, a new player walks
##              123 m to the first quest giver. Flip this leg to `<= reach`
##              when the frames do agree -- do not delete it.
extends "res://tests/support/slice_harness.gd"

const GIVER_ID := "npc_village_elder"
const INTERACT_REACH := 12.0  # UIPanel.DEFAULT_MAX_INTERACT_DISTANCE
const LAW_TOLERANCE_M := 20.0  # the seating wiggle measured below (14.7 m)
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const ZonePins = preload("res://core/world/region_pins.gd")


func title() -> String:
	return "seat frame"


func watchdog_seconds() -> float:
	return 120.0


func stages() -> void:
	var r_m: float = ZoneSpawner.world_radius()

	# --- 1. LIVE -----------------------------------------------------------
	# The body a new player walks up to, and where it actually stands.
	_enter("live")
	var hero_pos: Vector3 = _player.global_position
	var giver = _find_npc(GIVER_ID)
	if giver == null and _ss != null and _ss.has_method("spawn_all_offering_npcs"):
		# The globe boot may not have placed data NPCs yet; ask the ONE spawn
		# path rather than inventing a body to measure.
		_ss.spawn_all_offering_npcs()
		await _wait(0.2)
		giver = _find_npc(GIVER_ID)
	var giver_pos: Vector3 = Vector3.ZERO
	if giver is Node3D and is_instance_valid(giver):
		giver_pos = (giver as Node3D).global_position
	var live_dist := hero_pos.distance_to(giver_pos) if giver_pos.length_squared() > 0.000001 else -1.0
	_check("seat frame -- the giver stands in globe space, not at a planar offset",
		giver != null and giver_pos.length() >= r_m * 0.5,
		"%s at %s (|p|=%.1f m; planet radius %.1f) -- a raw planar placement would read |p|<100" % [
			GIVER_ID, str(giver_pos), giver_pos.length(), r_m])

	# --- 2. LAW ------------------------------------------------------------
	# Same planar point, same anchor direction, same radius: the live position
	# is the conversion's answer, not a lucky offset.
	_enter("law")
	var npc = _ds.get_npc(GIVER_ID)
	var zone_id := str(npc.zone_id) if npc != null else ""
	var zone = _ds.get_zone(zone_id) if zone_id != "" else null
	var planar := Vector3.ZERO
	if npc != null and zone != null:
		planar = (zone.bind_point as Vector3) + (npc.spawn_offset as Vector3)
	var anchor: Variant = ZonePins.zone_globe_position(zone_id) if zone_id != "" else null
	var anchor_unit: Vector3 = (anchor as Vector3).normalized() if anchor is Vector3 else Vector3.ZERO
	var expected: Vector3 = Vector3.ZERO
	if anchor_unit.length_squared() > 0.0:
		expected = ZoneSpawner.planar_to_surface(planar, anchor_unit * r_m, r_m)
	var law_dist := giver_pos.distance_to(expected) if expected.length_squared() > 0.000001 else -1.0
	_check("seat frame -- the live placement is the conversion's own answer",
		expected.length_squared() > 0.000001 and law_dist >= 0.0 and law_dist <= LAW_TOLERANCE_M,
		"zone='%s' planar=%s anchor_dir=%s expected=%s live=%s (%.2f m apart, tolerance %.1f)" % [
			zone_id, str(planar), str(anchor_unit), str(expected), str(giver_pos),
			law_dist, LAW_TOLERANCE_M])

	# --- 3. MONOTONE -------------------------------------------------------
	# The conversion is not a constant: a point twice as far along the zone's
	# frame lands farther from the anchor.
	_enter("monotone")
	var anchor_pt: Vector3 = anchor_unit * r_m
	var near_pt: Vector3 = ZoneSpawner.planar_to_surface(planar, anchor_pt, r_m)
	var far_pt: Vector3 = ZoneSpawner.planar_to_surface(planar * 2.0, anchor_pt, r_m)
	_check("seat frame -- doubling the authored offset moves the point further out on the globe",
		anchor_unit.length_squared() > 0.0
			and far_pt.distance_to(anchor_pt) > near_pt.distance_to(anchor_pt),
		"near=%.2f m far=%.2f m from the anchor" % [
			near_pt.distance_to(anchor_pt), far_pt.distance_to(anchor_pt)])

	# --- 4. PINNED GAP -----------------------------------------------------
	# The frames still disagree by a translation (scene-anchored hero vs
	# world_root-parented NPC), so the player's walk is unchanged by the
	# conversion. This leg names the number and the reason; it flips to
	# `live_dist <= INTERACT_REACH` when the frames agree.
	_enter("pinned")
	_check("seat frame -- PINNED GAP: the hero still walks to the giver (frames differ by a translation)",
		live_dist > INTERACT_REACH,
		"hero=%s giver=%s distance=%.2f m (reach %.1f; hero |p|=%.1f, giver |p|=%.1f) -- the conversion placed the giver in globe space, but the hero is anchored on the scene while NPCs are parented under world_root" % [
			str(hero_pos), str(giver_pos), live_dist, INTERACT_REACH,
			hero_pos.length(), giver_pos.length()])


## EntityService keys its registry how it likes; the probe convention is to scan
## the live entities and match the NPC's own data id.
func _find_npc(npc_id: String):
	if _es == null or not _es.has_method("get_all_entities"):
		return null
	for ent in _es.get_all_entities():
		if is_instance_valid(ent) and ent.get("npc_data") != null \
				and str(ent.npc_data.id) == npc_id:
			return ent
	return null
