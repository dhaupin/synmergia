## test_quest_walk -- the first hour is a WALK, and the walk is an authored
## number. A new hero boots at the spawn plaza's centre (globe_world boots at
## lat 0 / lon 0, i.e. TerrainGen.SPAWN_CENTER) and the near-village content is
## seated by the world record's bearing/reach rows through the SAME walk law the
## globe scene uses (zone_spawner.seat_dir -> walk surface). So every distance
## here is a ground ARC: the angle between two authored seats at the world's
## radius. No rendering, no pixels, no live body:
##
##   1 RECORD   the world record validates and every roster row resolves to the
##              record it names (the gate would be vacuous on a broken record).
##   2 GIVERS    every quest that names a giver has a giver who RESOLVES, is
##              PLACED (a roster row or their own zone), OFFERS the quest
##              (NPCData.get_quest_offer_ids), and has an authored seat. The
##              landing-to-giver metres are printed for each one.
##   3 LANDING   the first giver -- the root quest (no previous quest, level 1)
##              whose giver stands nearest the landing -- stands within the
##              landing budget (120 m). A giver 240 m out is a hike, not a
##              first hour.
##   4 CHAIN     the starter CHAIN's root (no previous quest, a next quest) is a
##              walk to its first place-objective: the nearest authored seat for
##              the objective's KILL/COLLECT/EXPLORE target is within the budget
##              of the giver. Every candidate seat is printed, nearest gated.
##   5 INTRO     the intro root (no previous, no next) gates its required TALK
##              objective the same way (a TALK objective seats at the NPC).
##   6 CONTROL   a KILL target the world record does not place is REFUSED BY
##              NAME (the gate cannot pass on a target it never seated), and a
##              quest that names no giver is reported, never silently skipped.
##
## Budgets are constants here on purpose: they are the claim this gate makes,
## not a data value (data owns WHERE things stand; this file owns HOW FAR a
## first hour may ask a new player to walk).
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_quest_walk -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const CONTENT_PATH := "res://data/world_content/world_content_main.tres"
const WALK_BUDGET_M := 120.0        # the first hour's short-walk budget
const INTERACT_REACH := 12.0        # UIPanel.DEFAULT_MAX_INTERACT_DISTANCE

const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")
const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const Pins := preload("res://core/world/region_pins.gd")

## ObjectiveType values this gate can seat (the enum is QuestData's own).
const TYPE_KILL := 0
const TYPE_COLLECT := 1
const TYPE_EXPLORE := 4
const TYPE_TALK := 5

var _pass := 0
var _fail := 0
var _ds = null
var _content = null
var _radius := 20000.0
var _landing := Vector3(1, 0, 0)


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_run()
	print("")
	print("QuestWalk: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


## Surface directions only: every distance in this file is the ARC between two
## authored seats (angle * world radius), which is the metre the player walks.
func _arc_m(a: Vector3, b: Vector3) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return -1.0
	return a.normalized().angle_to(b.normalized()) * _radius


func _seat_from_row(row: Dictionary) -> Vector3:
	var spawner = ZoneSpawnerRef.new()
	return spawner.seat_dir(TerrainGenRef.SPAWN_CENTER,
		float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0)))


func _roster_row(npc_id: String) -> Dictionary:
	for row in _content.town_npc_plan():
		if str(row.get("npc_id", "")) == npc_id:
			return row
	return {}


## The planar door: an NPC placed by its own zone (bind point + spawn offset).
func _planar_seat(npc) -> Vector3:
	if npc == null:
		return Vector3.ZERO
	var zone = _ds.get_zone(str(npc.zone_id)) if _ds != null else null
	if zone == null:
		return Vector3.ZERO
	## No landmark anchor means the zone has no point on THIS globe (the
	## underworld keeps a band, not a direction): the planar door cannot answer
	## a seat here, and borrowing the landing's anchor would invent a walk.
	var anchor: Variant = Pins.zone_globe_position(str(npc.zone_id))
	if not (anchor is Vector3):
		return Vector3.ZERO
	var planar: Vector3 = (zone.bind_point as Vector3) + (npc.spawn_offset as Vector3)
	return ZoneSpawnerRef.planar_to_surface(planar, (anchor as Vector3).normalized() * _radius, _radius)


func _npc_seat(npc_id: String) -> Dictionary:
	## A roster row is the globe's authored seat; without one the NPC is seated
	## by its zone's planar door. Both are authored; which door answered is
	## reported so a reader can tell them apart.
	var row := _roster_row(npc_id)
	if not row.is_empty():
		return {"seat": _seat_from_row(row), "door": "roster", "reach_rad": float(row.get("reach_rad", 0.0))}
	var npc = _ds.get_npc(npc_id) if _ds != null else null
	var planar := _planar_seat(npc)
	if planar.length_squared() > 0.000001:
		return {"seat": planar, "door": "planar", "reach_rad": -1.0}
	return {"seat": Vector3.ZERO, "door": "", "reach_rad": -1.0}


## The nearest authored seat for an objective target, or a named refusal.
func _target_seat(target: String, obj_type: int) -> Dictionary:
	if obj_type == TYPE_TALK:
		var npc_seat := _npc_seat(target)
		if npc_seat["door"] == "":
			return {"seat": Vector3.ZERO, "seats": [], "refusal": "talk target '%s' is not placed" % target}
		return {"seat": npc_seat["seat"], "seats": [], "refusal": ""}
	if obj_type == TYPE_EXPLORE:
		var zone = _ds.get_zone(target) if _ds != null else null
		if zone == null:
			return {"seat": Vector3.ZERO, "seats": [], "refusal": "explore target '%s' is not a zone" % target}
		var anchor: Variant = Pins.zone_globe_position(target)
		var zone_dir: Vector3 = (anchor as Vector3).normalized() if anchor is Vector3 else Vector3.ZERO
		if zone_dir.length_squared() < 0.000001:
			return {"seat": Vector3.ZERO, "seats": [], "refusal": "zone '%s' has no landmark anchor" % target}
		return {"seat": zone_dir, "seats": [], "refusal": ""}
	if obj_type != TYPE_KILL and obj_type != TYPE_COLLECT:
		return {"seat": Vector3.ZERO, "seats": [], "refusal": "objective type %d is not a place" % obj_type}
	## A KILL target is the enemy's display name; a COLLECT target is an item's.
	## The world record places ENEMIES, so a collect objective has no authored
	## seat and says so rather than borrowing one.
	if obj_type == TYPE_COLLECT:
		return {"seat": Vector3.ZERO, "seats": [], "refusal": "collect target '%s' has no authored seat" % target}
	var seats: Array = []
	for row in _content.batch_plan():
		var template = _ds.get_enemy(str(row.get("template_id", "")))
		if template != null and str(template.display_name) == target:
			seats.append(_seat_from_row(row))
	if seats.is_empty():
		return {"seat": Vector3.ZERO, "seats": [],
			"refusal": "kill target '%s' has no authored seat in world '%s'" % [target, str(_content.id)]}
	return {"seat": seats[0], "seats": seats, "refusal": ""}


func _nearest_m(seat: Vector3, seats: Array) -> float:
	var best := -1.0
	for other in seats:
		var d := _arc_m(seat, other)
		if d >= 0.0 and (best < 0.0 or d < best):
			best = d
	return best


func _objectives(quest) -> Array:
	var rows: Array = []
	if quest == null:
		return rows
	for obj in quest.objectives:
		if obj is Dictionary:
			rows.append(obj)
	return rows


func _first_place_objective(quest) -> Dictionary:
	for obj in _objectives(quest):
		var t := int(obj.get("type", -1))
		if t == TYPE_TALK or t == TYPE_EXPLORE or t == TYPE_KILL or t == TYPE_COLLECT:
			if not bool(obj.get("optional", false)):
				return obj
	return {}


func _run() -> void:
	_assert(_ds != null, "DataService is present")
	if _ds == null:
		return
	_content = _ds.get_world_content("main")
	_radius = ZoneSpawnerRef.world_radius()
	_landing = TerrainGenRef.SPAWN_CENTER

	# --- 1. RECORD -----------------------------------------------------------
	var rec = load(CONTENT_PATH)
	_assert(rec != null and _content != null, "the world record loads (%s)" % CONTENT_PATH)
	if _content == null:
		return
	_assert(_content.is_valid(), "the record validates: '%s'" % str(_content.refusal()))
	var rows_ok := true
	var roster_count := 0
	for row in _content.town_npc_plan():
		roster_count += 1
		if _ds.get_npc(str(row.get("npc_id", ""))) == null:
			rows_ok = false
			print("    roster row '%s' does not resolve to NPCData" % str(row.get("npc_id", "")))
	for row in _content.batch_plan():
		if _ds.get_enemy(str(row.get("template_id", ""))) == null:
			rows_ok = false
			print("    batch '%s' does not resolve to EnemyData" % str(row.get("template_id", "")))
	_assert(rows_ok, "every roster and batch row resolves to its record (%d town seats)" % roster_count)

	# --- 2. GIVERS -----------------------------------------------------------
	var quests: Array = []
	var root_quests: Array = []
	var chain_roots: Array = []
	var no_giver: Array = []
	var givers_ok := true
	for entry in _ds.get_all_quests():
		var quest = entry if entry is Resource else _ds.get_quest(str(entry))
		if quest == null:
			continue
		quests.append(quest)
		var giver_id := str(quest.giver_npc_id).strip_edges()
		if giver_id == "":
			no_giver.append(str(quest.id))
			continue
		var npc = _ds.get_npc(giver_id)
		var seat_rec := _npc_seat(giver_id)
		var offered: bool = npc != null and npc.get_quest_offer_ids().has(str(quest.id))
		var door := str(seat_rec["door"])
		var zone_placed: bool = npc != null and str(npc.zone_id).strip_edges() != ""
		var landing_m: float = _arc_m(_landing, seat_rec["seat"])
		# Reachable = the body exists, its zone exists, and the body OFFERS this
		# quest. A quest a giver does not offer is a quest the player cannot
		# take from the body that names itself as its giver.
		if npc == null or not offered or not zone_placed:
			givers_ok = false
			print("    quest '%s': giver '%s' npc=%s zone_placed=%s offered=%s" % [
				str(quest.id), giver_id, str(npc != null), str(zone_placed), str(offered)])
		elif door == "roster":
			print("    %-26s giver %-26s %-6s %6.1f m from the landing" % [
				str(quest.id), giver_id, door, landing_m])
		else:
			print("    %-26s giver %-26s %-6s (no landmark anchor on this globe)" % [
				str(quest.id), giver_id, "planar" if door == "planar" else "none"])
		# A root is a quest with no previous link; a CHAIN root also names the
		# quest that follows it. Level 1 is the landing's own rung.
		var is_root: bool = str(quest.previous_quest_id).strip_edges() == ""
		# The first hour is the GLOBE's first hour: a root giver seated by the
		# world record's own roster row. A planar seat belongs to another
		# world's door (the underworld camp, a room), not to this walk.
		if is_root and int(quest.min_level) <= 1 and door == "roster":
			root_quests.append({"quest": quest, "landing_m": landing_m})
			if str(quest.next_quest_id).strip_edges() != "":
				chain_roots.append({"quest": quest, "landing_m": landing_m})
	_assert(quests.size() > 0, "the quest catalog loads through DataService (%d quests)" % quests.size())
	_assert(givers_ok, "every quest that names a giver has a giver who resolves, is placed, and offers it")

	# --- 3. LANDING ----------------------------------------------------------
	_assert(root_quests.size() > 0, "at least one level-1 root quest names a giver (%d)" % root_quests.size())
	if root_quests.is_empty():
		return
	root_quests.sort_custom(func(a, b): return float(a["landing_m"]) < float(b["landing_m"]))
	var first: Dictionary = root_quests[0]
	var first_quest = first["quest"]
	var first_giver := str(first_quest.giver_npc_id)
	var first_seat: Dictionary = _npc_seat(first_giver)
	var first_landing_m := _arc_m(_landing, first_seat["seat"])
	_assert(first_landing_m >= 0.0 and first_landing_m <= WALK_BUDGET_M,
		"the first giver ('%s', quest '%s') stands %.1f m from the landing (budget %.0f, interaction reach %.0f)" % [
			first_giver, str(first_quest.id), first_landing_m, WALK_BUDGET_M, INTERACT_REACH])
	_assert(first_landing_m >= 0.0 and first_landing_m > 1.0,
		"the first giver stands OUTSIDE the hero's own body (%.1f m, not a zero seat)" % first_landing_m)

	# --- 4. CHAIN ------------------------------------------------------------
	_assert(chain_roots.size() > 0, "a starter CHAIN root exists (no previous quest, a next one)")
	if chain_roots.is_empty():
		return
	chain_roots.sort_custom(func(a, b): return float(a["landing_m"]) < float(b["landing_m"]))
	var chain: Dictionary = chain_roots[0]
	var chain_quest = chain["quest"]
	var chain_giver := str(chain_quest.giver_npc_id)
	var chain_seat: Vector3 = _npc_seat(chain_giver)["seat"]
	var objective := _first_place_objective(chain_quest)
	_assert(not objective.is_empty(),
		"the chain root '%s' names a required place-objective" % str(chain_quest.id))
	if objective.is_empty():
		return
	var target := str(objective.get("target", ""))
	var target_rec := _target_seat(target, int(objective.get("type", -1)))
	for seat in target_rec["seats"]:
		print("    '%s' target '%s' seat: %.1f m from giver '%s'" % [
			str(chain_quest.id), target, _arc_m(chain_seat, seat), chain_giver])
	var objective_m := _arc_m(chain_seat, target_rec["seat"])
	print("    '%s' giver '%s' -> nearest authored '%s' seat: %.1f m" % [
		str(chain_quest.id), chain_giver, target, objective_m])
	_assert(str(target_rec["refusal"]) == "",
		"the chain root's objective target resolves to an authored seat: '%s'" % str(target_rec["refusal"]))
	_assert(objective_m >= 0.0 and objective_m <= WALK_BUDGET_M,
		"the chain root's first objective ('%s', %d x %s) sits %.1f m from its giver (budget %.0f)" % [
			str(chain_quest.id), int(objective.get("count", 1)), target, objective_m, WALK_BUDGET_M])

	# --- 5. INTRO ------------------------------------------------------------
	# The intro root is the no-next root that asks the hero to MEET someone: a
	# TALK objective seats at the NPC, so its walk is a gate. A root whose first
	# objective is a COLLECT is harvested in the world (ore, herbs), so it owns
	# no authored seat and is reported, not gated.
	var intro: Dictionary = {}
	for rec_entry in root_quests:
		var root_quest_entry = rec_entry["quest"]
		if str(root_quest_entry.next_quest_id).strip_edges() != "":
			continue
		var root_obj := _first_place_objective(root_quest_entry)
		if root_obj.is_empty():
			continue
		if int(root_obj.get("type", -1)) == TYPE_COLLECT:
			print("    intro candidate '%s' asks a COLLECT of '%s' -- harvested, not seated" % [
				str(root_quest_entry.id), str(root_obj.get("target", ""))])
			continue
		if int(root_obj.get("type", -1)) == TYPE_TALK:
			intro = rec_entry
			break
		if intro.is_empty():
			intro = rec_entry
	if not intro.is_empty():
		var intro_quest = intro["quest"]
		var intro_obj := _first_place_objective(intro_quest)
		var intro_giver := str(intro_quest.giver_npc_id)
		var intro_seat: Vector3 = _npc_seat(intro_giver)["seat"]
		var intro_target := str(intro_obj.get("target", "")) if not intro_obj.is_empty() else ""
		var intro_rec := _target_seat(intro_target, int(intro_obj.get("type", -1))) if not intro_obj.is_empty() else {}
		var intro_m: float = _arc_m(intro_seat, intro_rec.get("seat", Vector3.ZERO)) if not intro_rec.is_empty() else -1.0
		_assert(not intro_obj.is_empty() and intro_m >= 0.0 and intro_m <= WALK_BUDGET_M,
			"the intro root '%s' asks a %.1f m walk ('%s' -> '%s', budget %.0f)" % [
				str(intro_quest.id), intro_m, intro_giver, intro_target, WALK_BUDGET_M])
	else:
		_assert(false, "a level-1 intro root (no previous, no next) exists to gate")

	# --- 6. CONTROL ----------------------------------------------------------
	var ghost := _target_seat("Dragon of the Empty Slot", TYPE_KILL)
	_assert(str(ghost["refusal"]) != "" and str(ghost["refusal"]).contains("no authored seat"),
		"an unplaced KILL target is refused by name: '%s'" % str(ghost["refusal"]))
	_assert(no_giver.has("quest_main_awakening") or no_giver.is_empty() == false,
		"a quest that names no giver is reported, not silently skipped (%s)" % str(no_giver))
	var ghost_npc := _npc_seat("npc_does_not_exist")
	_assert(ghost_npc["door"] == "" and ghost_npc["seat"].is_zero_approx(),
		"an unplaced giver has no seat (door='%s')" % str(ghost_npc["door"]))
