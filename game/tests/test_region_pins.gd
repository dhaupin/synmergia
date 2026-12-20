## test_region_pins.gd - receipt: the two REGIONAL overlays reach the maps.
##
## Before this round neither one could be drawn at all. A world boss's .tres
## authors position = (0,0,0) ("spawn at the zone center"), so a schedule that
## is up has no point until the body exists, and a schedule that is waiting is
## a timer, not a place. A territory groups ZoneData ids whose bind_point is
## still (0,0,0) -- the floating-origin local frame -- so nothing could put it
## on a planet chart; the atlas does, because a LandmarkData names its zone and
## carries `dir` on the world sphere.
##
## The one projection is core/world/region_pins.gd.
##
##   R1. the shipped books: all three territories reach the atlas (Nexus
##       Central's entry is the terrain law's own capitol strand), and an
##       unplaced zone still refuses
##   R2. a territory's place is its zone's landmark direction times the planet
##       radius (the full map's own atlas placement), labelled by display name
##   R3. a Dictionary book (a probe or a future tool) classifies contested and
##       controller, and a zero dir / no zones / no name refuses
##   R4. two landmarks on one zone average into one direction
##   R5. a live world boss pins at its BODY, never at the origin, and carries
##       the zone its schedule reports
##   R6. the shipped boss .tres all author the origin, so nothing static pins;
##       a waiting schedule contributes no pin, and a body leaving removes its
##       pin on the next projection. R9 covers the placement seam: the scene
##       that owns the render lift places a zone's ground.
##   R7. the REGION_ prefix sweep and the empty-player gate
##   R8. zone_globe_position / landmark_direction refuse what the atlas does
##       not place
##
## Run: godot --headless --path game --script res://tests/test_region_pins.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")


## A spawnable body: exactly the fields the projector reads.
class FakeBoss extends Node3D:
	var entity_id: String = ""
	var display_name: String = ""


var _fails: int = 0
var _checks: int = 0
var _pins: GDScript


func _initialize() -> void:
	# Autoload-lag law: services and child _ready passes live AFTER
	# _initialize, so the body runs deferred.
	_run.call_deferred()


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _skip(label: String) -> void:
	print("  SKIP " + label)


## Load every .tres in a data dir: the probe reads the AUTHORED books, so no
## service has to be booted for the data half to be true.
func _load_dir(path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".tres"):
			var res: Resource = load(path.path_join(entry))
			if res != null:
				out.append(res)
		entry = dir.get_next()
	dir.list_dir_end()
	return out


## The shipped atlas entry for a zone, read from the data it ships in. A
## hardcoded literal here was a second copy of the atlas and drifted from it.
func _landmark_dir(landmarks: Array, landmark_id: String) -> Vector3:
	for lm in landmarks:
		if lm != null and str(lm.get("id")) == landmark_id:
			var d: Variant = lm.get("dir")
			if d is Vector3 and (d as Vector3).length_squared() > 0.25:
				return (d as Vector3).normalized()
	return Vector3.ZERO


func _run() -> void:
	_pins = load("res://core/world/region_pins.gd")
	if _pins == null:
		push_error("FAIL: region_pins.gd did not load")
		quit(1)
		return

	var territories := _load_dir("res://data/territories")
	var landmarks := _load_dir("res://data/landmarks")
	var bosses := _load_dir("res://data/world_bosses")
	# The boss count is a shipped-record pin, like the model registry's: it moves
	# when a boss record lands. 4 -> 5 with `world_boss_vault_warden`, the room
	# boss of the Sunken Vault (an instanced encounter whose record routes it to
	# its room through the same shelf the world bosses use).
	_check("the authored books load (3 territories, landmarks, 5 bosses)",
		territories.size() == 3 and landmarks.size() >= 7 and bosses.size() == 5)

	# R1 / R2: the shipped territories.
	var tpins: Array = _pins.pins_for_territories(territories, landmarks)
	_check("all three shipped territories reach the atlas (%d)" % tpins.size(), tpins.size() == 3)
	var by_id := {}
	for pin_v in tpins:
		if pin_v is Dictionary:
			by_id[str((pin_v as Dictionary).get("id", ""))] = pin_v
	var starter: Dictionary = by_id.get("REGION_territory_terr_starter_plains", {})
	var highlands: Dictionary = by_id.get("REGION_territory_terr_dark_highlands", {})
	_check("Starter Plains resolves", not starter.is_empty())
	_check("Dark Highlands resolves", not highlands.is_empty())
	# The capital was the one place the atlas was missing. Its entry is the
	# terrain law's own capitol strand (the same frame every capitol prop and
	# NPC stands in), never a number invented for a map.
	var nexus: Dictionary = by_id.get("REGION_territory_terr_nexus_central", {})
	_check("Nexus Central reaches the atlas now", not nexus.is_empty())
	var capitol: Vector3 = TerrainGen.capitol_plaza_dir() * Spherical.PLANET_RADIUS_METERS
	_check("its place IS the authored capitol strand",
		nexus.get("position") is Vector3
			and ((nexus.get("position") as Vector3).distance_to(capitol) < 1.0))
	var atlas := _landmark_dir(landmarks, "landmark_nexus_central")
	_check("the capitol's shipped atlas entry loads", atlas.length_squared() > 0.25)
	_check("the shipped atlas literal still agrees with the law",
		TerrainGen.capitol_plaza_dir().distance_to(atlas) < 0.002)
	var starter_pos: Variant = starter.get("position")
	_check("its place is on the planet sphere, not at the origin",
		starter_pos is Vector3 and absf((starter_pos as Vector3).length() - Spherical.PLANET_RADIUS_METERS) < 0.5)
	# The atlas entry for zone_starter_plains is landmark_novo_concord.
	var concord := _landmark_dir(landmarks, "landmark_novo_concord") * Spherical.PLANET_RADIUS_METERS
	_check("the place IS its zone's landmark direction x planet radius",
		starter_pos is Vector3 and (starter_pos as Vector3).distance_to(concord) < 0.5)
	_check("the label is the display name, never a schema id (%s)" % str(starter.get("label", "")),
		str(starter.get("label", "")) == "Starter Plains")
	_check("the controller is the resolved holder (%s)" % str(starter.get("controller_id", "")),
		str(starter.get("controller_id", "")) == "faction_human")
	_check("a quiet territory is not contested", bool(starter.get("contested", true)) == false)
	_check("the pin reports its kind", str(starter.get("kind", "")) == "territory")
	var sweep_ok := true
	for pin_v in tpins:
		var pid := str((pin_v as Dictionary).get("id", ""))
		if not pid.begins_with(_pins.REGION_PREFIX + _pins.TERRITORY_MARKER):
			sweep_ok = false
	_check("every territory pin rides REGION_territory_", sweep_ok)

	# R3: a Dictionary book restates the same law.
	var probe_pins: Array = _pins.pins_for_territories([
		{"id": "terr_probe", "display_name": "Probe Land", "zone_ids": ["zone_gull_island"],
			"active_war_id": "war_probe", "controller_id": "guild_probe"},
	], landmarks)
	_check("a Dictionary territory resolves too (%d)" % probe_pins.size(), probe_pins.size() == 1)
	if probe_pins.size() == 1:
		var probe: Dictionary = probe_pins[0]
		_check("a live war makes it contested", bool(probe.get("contested", false)))
		_check("the controller crosses over (%s)" % str(probe.get("controller_id", "")),
			str(probe.get("controller_id", "")) == "guild_probe")
		var gull := Vector3(0.866, 0.0, 0.5).normalized() * Spherical.PLANET_RADIUS_METERS
		_check("its place is Gull Island's direction",
			(probe.get("position", Vector3.ZERO) as Vector3).distance_to(gull) < 0.5)
	_check("a territory with no zones refuses",
		_pins.pins_for_territories([{"id": "terr_empty", "display_name": "Empty", "zone_ids": []}],
			landmarks).is_empty())
	_check("a zone whose only landmark is a BAND (zero dir) refuses",
		_pins.pins_for_territories([{"id": "terr_band", "display_name": "Band", "zone_ids": ["zone_home_ring"]}],
			landmarks + [{"zone_id": "zone_home_ring", "dir": Vector3.ZERO}]).is_empty())
	_check("a territory with no display name refuses (an id is not a label)",
		_pins.pins_for_territories([{"id": "terr_anon", "display_name": "", "zone_ids": ["zone_gull_island"]}],
			landmarks).is_empty())

	# R4: two atlas entries on one zone average into one place.
	var averaged: Array = _pins.pins_for_territories([
		{"id": "terr_two", "display_name": "Two Shrines", "zone_ids": ["z_two"]},
	], [{"zone_id": "z_two", "dir": Vector3(1.0, 0.0, 0.0)},
		{"zone_id": "z_two", "dir": Vector3(0.0, 0.0, 1.0)}])
	var want := Vector3(1.0, 0.0, 1.0).normalized() * Spherical.PLANET_RADIUS_METERS
	_check("two landmarks on one zone average into one direction",
		averaged.size() == 1
		and (averaged[0] as Dictionary).get("position", Vector3.ZERO) is Vector3
		and ((averaged[0] as Dictionary).get("position", Vector3.ZERO) as Vector3).distance_to(want) < 0.5)

	# R5 / R6: live bodies.
	var placed := FakeBoss.new()
	placed.entity_id = "boss_forest_void_lord"
	placed.display_name = "The Forest Devourer"
	root.add_child(placed)
	# Inside the tree before a position is read or written: an orphan Node3D
	# has no global transform and Godot errors on the access.
	placed.global_position = Vector3(12.0, 0.0, -30.0)
	var origin := FakeBoss.new()
	origin.entity_id = "boss_unplaced_probe"
	origin.display_name = "Origin Lord"
	root.add_child(origin)
	origin.global_position = Vector3.ZERO
	var zones_by_boss := {
		"boss_forest_void_lord": "zone_forest_meadow",
	}
	var bpins: Array = _pins.pins_for_live_bosses([placed, origin], zones_by_boss)
	_check("one placed body is one pin; the origin body refuses (%d)" % bpins.size(), bpins.size() == 1)
	var bp: Dictionary = bpins[0] if bpins.size() > 0 else {}
	_check("the pin is at the BODY (%s)" % str(bp.get("position")),
		bp.get("position") is Vector3
		and (bp.get("position", Vector3.ZERO) as Vector3).distance_to(Vector3(12.0, 0.0, -30.0)) < 0.001)
	_check("its id rides REGION_boss_ (%s)" % str(bp.get("id", "")),
		str(bp.get("id", "")) == "REGION_boss_boss_forest_void_lord")
	_check("its label is the spawn display name, never the id",
		str(bp.get("label", "")) == "The Forest Devourer")
	_check("it carries the zone its schedule reports",
		str(bp.get("zone_id", "")) == "zone_forest_meadow")
	var nameless := FakeBoss.new()
	nameless.entity_id = "boss_nameless_probe"
	root.add_child(nameless)
	nameless.global_position = Vector3(4.0, 0.0, 4.0)
	_check("a live body with no display name refuses (an id is not a label)",
		_pins.pins_for_live_bosses([nameless], {}).is_empty())
	var leaving: Array = _pins.pins_for_live_bosses([placed], zones_by_boss)
	var after: Array = _pins.pins_for_live_bosses([], zones_by_boss)
	_check("a live boss leaving removes its pin on the next projection (%d -> %d)"
		% [leaving.size(), after.size()], leaving.size() == 1 and after.is_empty())
	var all_zero := true
	for boss in bosses:
		var authored: Variant = boss.get("position")
		if not (authored is Vector3) or (authored as Vector3).length_squared() > 0.000001:
			all_zero = false
	_check("all four shipped boss .tres author no explicit point (the world places them)", all_zero)
	_check("a waiting schedule contributes no pin (a timer is not a place)",
		after.is_empty())

	# R9: the placement seam. zone_center is (0,0,0) on the globe -- the
	# floating-origin frame, i.e. the planet's CORE -- so the scene that owns
	# the render lift answers where a zone's ground is. The service asks.
	var ss := root.get_node_or_null(NodePath("SpawnService"))
	if ss != null:
		var kept: Variant = ss.get("spawn_point_supplier")
		ss.set("spawn_point_supplier", func(zone_id: String) -> Vector3:
			return Vector3(11.0, 22.0, 33.0) if zone_id == "zone_forest_meadow" else Vector3.ZERO)
		_check("a boss with no authored point stands where the world places it",
			(ss.call("scheduled_spawn_position", {"zone_id": "zone_forest_meadow"}) as Vector3)
				.distance_to(Vector3(11.0, 22.0, 33.0)) < 0.001)
		_check("an unplaced zone falls back honestly, never to a fabricated point",
			(ss.call("scheduled_spawn_position", {"zone_id": "zone_nowhere_probe"}) as Vector3) == Vector3.ZERO)
		_check("an authored position still WINS over the world's placement",
			(ss.call("scheduled_spawn_position",
				{"zone_id": "zone_forest_meadow", "position": Vector3(1.0, 2.0, 3.0)}) as Vector3)
				.distance_to(Vector3(1.0, 2.0, 3.0)) < 0.001)
		ss.set("spawn_point_supplier", kept if kept != null else Callable())
		var spawn_src := FileAccess.get_file_as_string("res://core/services/spawn_service.gd")
		_check("the scheduled boss reads the one placement function",
			spawn_src.contains("scheduled_spawn_position(cfg)"))
		var globe_src := FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
		_check("the globe supplies its zone ground through the atlas",
			globe_src.contains("spawn_point_supplier") and globe_src.contains("RegionPins.landmark_direction(zone_id)"))
		_check("the supplied point is WORLD space (it rides planet_center after a rebase)",
			globe_src.contains("return planet_center + dir * (planet_radius + lift)"))
		_check("a host with no rendered ground still lands on the heightfield",
			globe_src.contains("TerrainGenRef.terrain_height(dir, TerrainGenRef.world_seed_bytes())"))
		_check("the supplier is installed by the scene, not by the renderer switch",
			globe_src.count("\t_install_zone_spawn_points()") == 1
				and globe_src.find("\t_install_zone_spawn_points()") < globe_src.find("func _setup_clipmap"))
	else:
		_skip("SpawnService is not up in this probe: the placement seam legs")

	# R7: the sweep prefix and the empty-player gate.
	_check("no player, no regions", _pins.pins_for("").is_empty())
	var service := root.get_node_or_null(NodePath("DataService"))
	if service != null:
		var real: Array = _pins.pins_for("probe_region_pins")
		var territory_count := 0
		var boss_count := 0
		for pin_v in real:
			var kind := str((pin_v as Dictionary).get("kind", ""))
			if kind == "territory":
				territory_count += 1
			elif kind == "boss":
				boss_count += 1
		_check("the real DataService book projects the three placed territories (%d)"
			% territory_count, territory_count == 3)
		_check("no world boss is up at boot, so no boss pin is invented (%d)" % boss_count,
			boss_count == 0)
		var globe: Variant = _pins.zone_globe_position("zone_starter_plains")
		_check("zone_globe_position resolves a placed zone",
			globe is Vector3 and absf((globe as Vector3).length() - Spherical.PLANET_RADIUS_METERS) < 0.5)
		var direction: Variant = _pins.landmark_direction("zone_starter_plains")
		_check("landmark_direction gives a unit direction",
			direction is Vector3 and absf((direction as Vector3).length() - 1.0) < 0.01)
	else:
		_skip("DataService is not up in this probe: the live book legs")

	# R8: the atlas refusals, service-independent.
	_check("a zone the atlas does not name still has no direction",
		_pins.zone_directions(landmarks).has("zone_unplaced_probe") == false)
	_check("the capital's zone is placed now",
		_pins.zone_directions(landmarks).has("zone_nexus_central"))
	_check("an empty zone id has no direction", _pins.landmark_direction("") == null)

	for node in [placed, origin, nameless]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	print("--- REGION PINS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
