## test_world_boss_placement.gd - no shipped world boss resolves to the world
## origin (#254).
##
## `SpawnService.scheduled_spawn_position` walks three doors: the schedule's
## authored `position`, then the globe's `spawn_point_supplier` (which is
## `GlobeWorld._zone_spawn_point` -> `RegionPins.landmark_direction(zone_id)`),
## then `zone.zone_center`. A zone with no `LandmarkData` and a zero
## `zone_center` therefore lands the boss at (0,0,0) -- the planet's core on
## the globe, announced but nowhere.
##
## THE MEADOW'S PLACE IS DERIVED, NOT TYPED: `spawn_forest_meadow.tres` (the
## Gloamwood treeline) authors four `bearing_deg`/`reach_rad` clusters, and
## `GlobeWorld._load_zone_spawn_tables` anchors that table on the spawn tangent
## frame (it is not in the far-landmass anchor map). `landmark_gloamwood_meadow`
## sits at the MEAN of those four authored directions, and the leg below
## RE-DERIVES that mean with the same `ZoneSpawner` tangent-frame math, so a
## retuned table fails this gate instead of drifting from the atlas.
##
## The instanced zone is an explicit exemption, not a grandfather: the depths
## are `is_instanced = true` (capacity 5, 1 h limit), so an open-world schedule
## is the wrong shape for them. Their schedule still spawns at the origin
## today; suppressing it is a `SpawnService` change (issue #254, option 2), and
## that ratchet leg goes red the day it lands so this file cannot quietly keep
## excusing it.
extends SceneTree

const LandmarkDataScript = preload("res://core/schemas/landmark_data.gd")
const SpawnTableDataScript = preload("res://core/schemas/spawn_table_data.gd")
## SpawnService is reached through the TREE, not preloaded: the service uses
## bare autoload identifiers (GameLog and kin) that cannot compile in
## --script mode, the trap vendor_service documents.
const RegionPins = preload("res://core/world/region_pins.gd")
const Spherical = preload("res://core/frame/math/spherical.gd")

const MEADOW_ZONE: String = "zone_forest_meadow"
const DEPTHS_ZONE: String = "zone_dungeon_forest_depths"
const MEADOW_LANDMARK: String = "landmark_gloamwood_meadow"
const MEADOW_TABLE: String = "res://data/spawn_tables/spawn_forest_meadow.tres"
const BOSS_DIR: String = "res://data/world_bosses"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## The ZoneSpawner tangent frame at SPAWN_CENTER (1,0,0) -- the frame every
## table without a far-landmass anchor rides.
func _site_dir(bearing_deg: float, reach: float) -> Vector3:
	var center := Vector3(1, 0, 0)
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var rad: float = deg_to_rad(bearing_deg)
	return (center + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


## The zone record for an id: DataService's catalog first, then the zone
## file itself (a --script boot has not necessarily loaded every zone).
func _zone_of(zone_id: String):
	var ds = root.get_node_or_null("DataService")
	if ds != null and ds.has_method("get_zone"):
		var z = ds.get_zone(zone_id)
		if z != null:
			return z
	return load("res://data/zones/%s.tres" % zone_id)


func _boss_files() -> Array:
	var out: Array = []
	var dir := DirAccess.open(BOSS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".tres"):
			out.append(BOSS_DIR + "/" + name)
		name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out


func _run() -> void:
	await process_frame

	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	_check(ds != null and zm != null, "DataService + ZoneManager are up")

	var radius: float = float(Spherical.PLANET_RADIUS_METERS)

	# --- A. the meadow's atlas entry -------------------------------------
	var lm = load("res://data/landmarks/landmark_gloamwood_meadow.tres")
	_check(lm is LandmarkDataScript, "the Gloamwood Meadow landmark loads")
	if lm is LandmarkDataScript:
		_check(lm.id == MEADOW_LANDMARK, "its id is %s" % MEADOW_LANDMARK)
		_check(lm.zone_id == MEADOW_ZONE, "it names the meadow zone (%s)" % lm.zone_id)
		_check(lm.has_position(), "it carries a real direction")
		_check(absf(lm.dir.length() - 1.0) < 0.001,
			"its dir is unit length (%.5f)" % lm.dir.length())

	# --- B. the gate: the literal IS the spawn table's own site ----------
	var table = load(MEADOW_TABLE)
	_check(table is SpawnTableDataScript, "the meadow spawn table loads")
	if table is SpawnTableDataScript and lm is LandmarkDataScript:
		_check(table.zone_id == MEADOW_ZONE, "the table names the same zone (%s)" % table.zone_id)
		var entries: Array = table.entries
		_check(entries.size() > 0, "the table authors %d clusters" % entries.size())
		var sum := Vector3.ZERO
		for e in entries:
			sum += _site_dir(float(e.get("bearing_deg", 0.0)), float(e.get("reach_rad", 0.0)))
		var law_dir: Vector3 = sum.normalized()
		var agree: bool = lm.dir_normalized().distance_to(law_dir) < 0.002
		_check(agree, "the landmark dir IS the table's own site (mean of %d clusters; d=%.5f)"
			% [entries.size(), lm.dir_normalized().distance_to(law_dir)])

	# --- C. the service's own placement chain ----------------------------
	# The globe supplies `_zone_spawn_point`; headless there is no globe, so
	# the supplier is emulated with the same two steps it runs: the atlas
	# direction for the zone, times the planet radius (the lift it adds is a
	# walk-surface height, not a position law).
	var svc = root.get_node_or_null("SpawnService")
	_check(svc != null, "SpawnService resolves for the placement chain")
	if svc == null:
		_finish()
		return
	var saved: Callable = svc.spawn_point_supplier
	svc.spawn_point_supplier = func(zone_id: String) -> Vector3:
		var dir_v: Variant = RegionPins.landmark_direction(zone_id)
		if not (dir_v is Vector3):
			return Vector3.ZERO
		return (dir_v as Vector3).normalized() * radius

	var files: Array = _boss_files()
	# The count is a shipped-record pin, like the model registry's: it moves
	# when a boss record lands. 4 -> 5 with `world_boss_vault_warden`, the room
	# boss of the Sunken Vault (an instanced encounter whose record routes it
	# to its room through the same shelf the open-world bosses use).
	_check(files.size() == 5, "the boss catalog ships five schedules (%d)" % files.size())
	var unresolved: Array = []
	var instanced: Array = []
	var placed: Dictionary = {}
	for path in files:
		var res = load(path)
		if res == null or not res.has_method("to_config"):
			unresolved.append("%s (does not load)" % path)
			continue
		var cfg: Dictionary = res.to_config()
		var zone_id := str(cfg.get("zone_id", ""))
		var zone = _zone_of(zone_id)
		var pos: Vector3 = svc.scheduled_spawn_position(cfg)
		placed[str(res.id)] = pos
		if zone != null and "is_instanced" in zone and bool(zone.is_instanced):
			instanced.append(str(res.id))
			continue
		if pos == Vector3.ZERO:
			unresolved.append(str(res.id))
	_check(unresolved.is_empty(),
		"every open-world boss resolves to a grounded point %s" % str(unresolved))
	var off_sphere: Array = []
	for bid in placed:
		if instanced.has(bid):
			continue
		var p: Vector3 = placed[bid]
		if absf(p.length() - radius) > 1.0:
			off_sphere.append("%s (r=%.1f)" % [bid, p.length()])
	_check(off_sphere.is_empty(),
		"every resolved boss stands on the planet sphere %s" % str(off_sphere))

	# --- D. the two bosses #254 named ------------------------------------
	var meadow_pos: Vector3 = placed.get("forest_void_lord", Vector3.ZERO)
	_check(meadow_pos != Vector3.ZERO, "The Forest Devourer has a place")
	if meadow_pos != Vector3.ZERO and lm is LandmarkDataScript:
		var want: Vector3 = lm.dir_normalized() * radius
		_check(meadow_pos.distance_to(want) < 1.0,
			"and it is the meadow's atlas point (d=%.2f m)" % meadow_pos.distance_to(want))
	# The atlas the compass, the map and the supplier share.
	var pin: Variant = RegionPins.landmark_direction(MEADOW_ZONE)
	_check(pin is Vector3 and (pin as Vector3).distance_to(lm.dir_normalized()) < 0.002,
		"RegionPins resolves the meadow's direction")
	# The two bosses that already worked must not regress.
	_check(placed.get("mossbound_herald", Vector3.ZERO) != Vector3.ZERO,
		"The Mossbound Herald still resolves")
	_check(placed.get("trench_sentinel", Vector3.ZERO) != Vector3.ZERO,
		"The Trench Sentinel still resolves")

	# --- E. the instanced zone is refused, and the refusal is one law -----
	# #254 option 2: the depths are instanced (capacity 5, 1 h limit), so an
	# open-world timer is the wrong shape for them. The law reads the ZONE's own
	# `is_instanced` field -- never a list of names -- and both the arming path
	# and the spawn path consult it. (The old leg here was a ratchet asserting
	# this boss still resolved to the origin; it is gone because it is no longer
	# armed at all.)
	var depths = _zone_of(DEPTHS_ZONE)
	_check(depths != null and "is_instanced" in depths and bool(depths.is_instanced),
		"the depths zone is explicitly instanced (the refusal is data, not a name)")
	# Two shipped schedules name an instanced zone: the depths (The Clockwork
	# Saint) and the vault (The Vault Warden, the room's own finale). Both are
	# refused by the zone's own field, never by a list of names.
	instanced.sort()
	_check(instanced == ["clockwork_saint", "vault_warden"],
		"exactly the two instanced-zone schedules are exempt %s" % str(instanced))
	var depths_cfg: Dictionary = load(BOSS_DIR + "/world_boss_clockwork_saint.tres").to_config()
	var refusal: String = str(svc.call("world_boss_schedule_refusal", depths_cfg))
	_check(refusal.contains(DEPTHS_ZONE) and refusal.contains("instanced"),
		"the service names why the depths schedule cannot run: '%s'" % refusal)
	var vault_cfg: Dictionary = load(BOSS_DIR + "/world_boss_vault_warden.tres").to_config()
	var vault_refusal: String = str(svc.call("world_boss_schedule_refusal", vault_cfg))
	_check(vault_refusal.contains(str(vault_cfg.get("zone_id", "")))
			and vault_refusal.contains("instanced"),
		"and why the vault's room schedule cannot run: '%s'" % vault_refusal)
	var meadow_cfg: Dictionary = load(BOSS_DIR + "/world_boss_forest_void_lord.tres").to_config()
	_check(str(svc.call("world_boss_schedule_refusal", meadow_cfg)) == "",
		"the meadow schedule is not refused (its zone is open-world)")
	# Boot actually skipped it: the armed ids are the three open-world ones.
	var armed: Array = svc.get_world_boss_schedule_ids()
	_check(armed.size() == 3 and not armed.has("clockwork_saint"),
		"boot arms the three open-world schedules and skips the instanced one %s" % str(armed))
	_check(armed.has("forest_void_lord") and armed.has("mossbound_herald")
			and armed.has("trench_sentinel"),
		"and the three it keeps are the open-world bosses")
	# ONE function, TWO callers: a zone that turns instanced after it was armed
	# is refused at the spawn too, not only at arm time.
	var spawn_src := FileAccess.get_file_as_string("res://core/services/spawn_service.gd")
	_check(spawn_src.count("world_boss_schedule_refusal(") >= 3,
		"the refusal is one function with two callers (%d references)"
			% spawn_src.count("world_boss_schedule_refusal("))

	svc.spawn_point_supplier = saved
	_finish()


func _finish() -> void:
	print("WorldBossPlacement: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
