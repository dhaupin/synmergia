## RegionPins - the ONE projection for the two REGIONAL overlays.
##
## Both are things a player cares about, and no surface could draw either,
## because neither had a place to draw it at:
##
##   WORLD BOSSES  data/world_bosses/*.tres (WorldBossData) author
##                 `position = Vector3.ZERO`, which the spawner reads as "use
##                 the zone center" -- so when the boss is DOWN there is no
##                 point, and when it is UP the only truth is the body.
##                 SpawnService registers every world boss it spawns in
##                 `_world_bosses` (keyed by entity id, no public getter yet),
##                 so this book reads that, plus the public schedule status
##                 for the zone a boss belongs to. A schedule that is WAITING
##                 is a timer, not a place: it makes no pin. A body standing
##                 at the origin has never been placed either, so it refuses
##                 for the same reason a (0,0,0) gateway does.
##
##   TERRITORIES  data/territories/*.tres (TerritoryData) group ZoneData ids,
##                 and every shipped zone still authors bind_point = (0,0,0) --
##                 the floating-origin LOCAL frame, near-origin meters that
##                 mean nothing as a point on a 20 km sphere. The atlas is the
##                 grounded source: a LandmarkData names the zone it belongs to
##                 (`zone_id`) and carries `dir`, the canonical direction on
##                 the world sphere. A territory's place on a planet chart is
##                 therefore the MEAN of its member zones' landmark directions,
##                 normalized, times Spherical.PLANET_RADIUS_METERS -- exactly
##                 how ui/components/world_map.gd places an atlas landmark. No
##                 landmark for any member zone = no pin (a territory is never
##                 drawn at the planet's core), and a zero `dir` (a band or a
##                 world-level landmark, e.g. the Home Ring) is not a point.
##
## TWO FRAMES, stated once, because mixing them is how surfaces drift: a
## TERRITORY pin is a planet-chart point (a direction on the globe), while a
## BOSS pin is a LOCAL body position (the frame the disk and the entity
## markers already use). Each is drawn on the surface that speaks its frame;
## neither is converted into the other here -- `dir * radius` is not where a
## body stands.
##
## Static and autoload-free at parse time (the sibling law in
## world_anchor_pins.gd): every service is looked up through the SceneTree at
## call time, so a headless probe hands in its own books and a HUD booted
## without SpawnService simply gets [].
extends RefCounted

## Pin ids start with this so a surface sweeps exactly its own set on the next
## sync and can never remove a live entity marker.
const REGION_PREFIX: String = "REGION_"
const BOSS_MARKER: String = "boss_"
const TERRITORY_MARKER: String = "territory_"

## A zero-length direction is the authored default for "no single point".
const EPSILON_SQ: float = 0.000001


## Pins for the local body: regions are shared world state (a territory and a
## world boss belong to no player), so the id only gates "is anyone looking".
static func pins_for_local_player() -> Array:
	var pid := local_player_id()
	if pid == "":
		return []
	return pins_for(pid)


static func local_player_id() -> String:
	var pm := _service("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		return str(pm.call("get_local_player_id"))
	return ""


## Both regional books, in one list. Regions carry no per-player state, so a
## missing player id means "nobody is looking" and returns nothing.
static func pins_for(player_id: String) -> Array:
	var pins: Array = []
	if player_id == "":
		return pins
	pins.append_array(territory_pins())
	pins.append_array(boss_pins())
	return pins


## --- World bosses ----------------------------------------------------------

## Every world boss with a LIVE body, at that body's place.
static func boss_pins() -> Array:
	var service := _service("SpawnService")
	if service == null:
		return []
	var zones_by_boss := _schedule_zones(service)
	var live: Array = []
	# The live register. There is no public getter on SpawnService, and it is
	# the only book that also holds a direct /boss world spawn (one with no
	# schedule), so it is read through the same duck-typed door the rest of
	# this file uses; a boot without it (or without the property) just has no
	# live bosses to pin.
	if "_world_bosses" in service:
		var book: Variant = service.get("_world_bosses")
		if book is Dictionary:
			for bid in (book as Dictionary).keys():
				live.append((book as Dictionary)[bid])
	return pins_for_live_bosses(live, zones_by_boss)


## Pure form: `bosses` is an array of live bodies (anything with entity_id /
## display_name / global_position); `zones_by_boss` maps entity id -> zone id.
## A body at the origin, without a name, or not in the tree refuses.
static func pins_for_live_bosses(bosses: Array, zones_by_boss: Dictionary = {}) -> Array:
	var pins: Array = []
	var seen := {}
	for boss in bosses:
		if boss == null:
			continue
		if not is_instance_valid(boss):
			continue
		if not (boss is Node3D):
			continue
		var boss_id := ""
		if "entity_id" in boss:
			boss_id = str(boss.get("entity_id"))
		if boss_id == "" or seen.has(boss_id):
			continue
		var placed: Vector3 = (boss as Node3D).global_position
		if not placed.is_finite() or placed.length_squared() < EPSILON_SQ:
			continue
		var label := ""
		if "display_name" in boss:
			label = str(boss.get("display_name"))
		if label == "":
			# A spawn-name override may be empty; the id is not a name.
			continue
		seen[boss_id] = true
		pins.append({
			"id": REGION_PREFIX + BOSS_MARKER + boss_id,
			"label": label,
			"position": placed,
			"kind": "boss",
			"zone_id": str(zones_by_boss.get(boss_id, "")),
		})
	return pins


## entity id -> zone id, from the PUBLIC schedule status. A waiting schedule
## reports boss_id "", so only a live one contributes.
static func _schedule_zones(service: Node) -> Dictionary:
	var out: Dictionary = {}
	if not service.has_method("get_world_boss_schedule_ids") \
			or not service.has_method("get_world_boss_schedule_status"):
		return out
	for sid in _as_array(service.call("get_world_boss_schedule_ids")):
		var status: Variant = service.call("get_world_boss_schedule_status", str(sid))
		if not (status is Dictionary):
			continue
		var st: Dictionary = status
		var bid := str(st.get("boss_id", ""))
		if bid != "":
			out[bid] = str(st.get("zone_id", ""))
	return out


## --- Territories ----------------------------------------------------------

## Every territory whose member zones reach the atlas, at the mean of their
## landmark directions on the planet sphere.
static func territory_pins() -> Array:
	var data := _service("DataService")
	if data == null:
		return []
	var territories: Array = []
	if data.has_method("get_all_territories"):
		territories = _as_array(data.call("get_all_territories"))
	var landmarks: Array = []
	if data.has_method("get_all_landmarks"):
		landmarks = _as_array(data.call("get_all_landmarks"))
	return pins_for_territories(territories, landmarks)


## Pure form, for the probe (and for a caller with its own books). Both books
## may hold Resources or plain Dictionaries.
static func pins_for_territories(territories: Array, landmarks: Array = []) -> Array:
	var by_zone := zone_directions(landmarks)
	var pins: Array = []
	for territory in territories:
		if territory == null:
			continue
		var territory_id := _field_str(territory, "id")
		if territory_id == "":
			continue
		var label := _field_str(territory, "display_name")
		if label == "":
			# A territory is named by its display name; an id is not a label.
			continue
		var zone_ids: Array = _as_array(_field(territory, "zone_ids"))
		var sum := Vector3.ZERO
		var found := 0
		for zone_id in zone_ids:
			var direction: Variant = by_zone.get(str(zone_id), null)
			if not (direction is Vector3):
				continue
			sum += direction
			found += 1
		if found == 0 or sum.length_squared() < EPSILON_SQ:
			continue
		pins.append({
			"id": REGION_PREFIX + TERRITORY_MARKER + territory_id,
			"label": label,
			"position": sum.normalized() * Spherical.PLANET_RADIUS_METERS,
			"kind": "territory",
			"contested": _territory_contested(territory),
			"controller_id": _territory_controller(territory),
		})
	return pins


## zone id -> mean unit direction, from the atlas. A zone with several
## landmarks (a settlement and a shrine on the same ground) averages them, so
## two atlas entries for one place still give one answer.
static func zone_directions(landmarks: Array) -> Dictionary:
	var out: Dictionary = {}
	for landmark in landmarks:
		if landmark == null:
			continue
		var zone_id := _field_str(landmark, "zone_id")
		if zone_id == "":
			continue
		var dir: Variant = _field(landmark, "dir")
		if not (dir is Vector3):
			continue
		var direction: Vector3 = dir
		if direction.length_squared() < EPSILON_SQ:
			# A band or a world-level landmark has no single point.
			continue
		var acc: Vector3 = out.get(zone_id, Vector3.ZERO)
		out[zone_id] = acc + direction.normalized()
	return out


## One zone's direction on the world sphere, or null when the atlas does not
## place it. The one atlas lookup both zone_globe_position and the territory
## mean are built on.
static func landmark_direction(zone_id: String) -> Variant:
	if zone_id == "":
		return null
	var data := _service("DataService")
	if data == null or not data.has_method("get_all_landmarks"):
		return null
	var by_zone := zone_directions(_as_array(data.call("get_all_landmarks")))
	var direction: Variant = by_zone.get(zone_id, null)
	if not (direction is Vector3):
		return null
	var unit: Vector3 = direction
	if unit.length_squared() < EPSILON_SQ:
		return null
	return unit.normalized()


## A zone's point on the planet chart: its atlas direction times the planet
## radius (the full map's own placement), or null when the zone has no
## landmark. This is a GLOBE point, not a local body position.
static func zone_globe_position(zone_id: String) -> Variant:
	var direction: Variant = landmark_direction(zone_id)
	if not (direction is Vector3):
		return null
	return (direction as Vector3) * Spherical.PLANET_RADIUS_METERS


## --- Duck-typed field reads (Resource today, Dictionary in a probe) --------

static func _field(book: Variant, key: String) -> Variant:
	if book == null:
		return null
	if book is Dictionary:
		return (book as Dictionary).get(key, null)
	if book is Object and key in (book as Object):
		return (book as Object).get(key)
	return null


static func _field_str(book: Variant, key: String) -> String:
	var value: Variant = _field(book, key)
	if value == null:
		return ""
	return str(value)


## TerritoryData.is_contested() owns the law; a Dictionary book restates the
## same rule (a live war, or more than one claim). A Dictionary has no
## has_method, so the object-only call is guarded by the `is Object` test.
static func _territory_contested(territory: Variant) -> bool:
	if territory is Object and (territory as Object).has_method("is_contested"):
		return bool((territory as Object).call("is_contested"))
	if _field_str(territory, "active_war_id") != "":
		return true
	return _as_array(_field(territory, "claimants")).size() > 1


static func _territory_controller(territory: Variant) -> String:
	if territory is Object and (territory as Object).has_method("controller_key"):
		return str((territory as Object).call("controller_key"))
	return _field_str(territory, "controller_id")


## One book shape for a Variant (an Array today; a Dictionary is legal too).
static func _as_array(book: Variant) -> Array:
	if book is Array:
		return book
	if book is Dictionary:
		return (book as Dictionary).values()
	return []


static func _service(autoload_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(autoload_name))
