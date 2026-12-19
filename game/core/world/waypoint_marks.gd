## WaypointMarks - the ONE resolver for the named places a travel verb (or a
## test) can send a body to without walking it there.
##
## The agent door had two ways to name a destination: walk_to could aim at a
## live body (npc/handle) or a raw point (at). A rig still had to know the
## coordinates of a gate, a zone, a room or a saved waypoint, so the only way
## to reach one was to walk. This helper answers "where is the mark" for every
## mark kind, so walk_to and go_to share one vocabulary and one projection:
##
##   at       {x, y, z}                   raw world point
##   gateway  <GatewayData id>            a waypoint stone / gate pin (waypoint_*)
##   zone     <ZoneData id>               the zone's stand point
##   room     <live room id>              the room's own floor seat
##   waypoint <name or id>                a WaypointService waypoint of the body
##   npc      <npc id / entity id / name> the nearest live matching NPC
##   handle   <world: id / entity id>     any live entity
##   mark     <id or name>                tries gateway, zone, room, waypoint, npc, entity
##
## A gateway, zone and waypoint are authored in the zone's planar tangent
## metres; on a globe they are placed through the SAME law a spawn uses
## (ZoneSpawner.planar_to_surface), so a placed body stands where a spawned
## body stands. A planar room keeps its metres.
##
## Static and autoload-free at parse time: every service is read through the
## SceneTree at call time (the WorldAnchorPins pattern), so a headless probe
## and a live door use the same law.
extends RefCounted

const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const WorldAnchorPins = preload("res://core/world/world_anchor_pins.gd")
const Seat = preload("res://core/world/seat_law.gd")

## How far off a live body (an NPC or an entity) go_to stands by default.
const STAND_M: float = 2.0

## Every key that names a mark. One list, so resolve() and the `mark` prefix
## fold can never disagree about the vocabulary.
const MARK_KEYS: Array = ["at", "gateway", "zone", "room", "instance", "waypoint", "mark", "npc", "handle", "entity"]


## Resolve a mark from `args` to a world point.
## Returns {ok, reason, kind, point: Vector3, label, zone_id, room_id}.
static func resolve(args: Dictionary, body = null) -> Dictionary:
	if args.has("at"):
		var raw_at = args["at"]
		var at_point := Vector3.ZERO
		if raw_at is Vector3:
			at_point = raw_at
		elif raw_at is Dictionary and raw_at.has("x") and raw_at.has("y") and raw_at.has("z"):
			at_point = Vector3(float(raw_at["x"]), float(raw_at["y"]), float(raw_at["z"]))
		else:
			return _refuse("'at' must be {x, y, z} (or a Vector3): got %s" % str(raw_at))
		var at_zone_id: String = ""
		var at_zone = _zone_at(at_point, body)
		if at_zone != null:
			at_zone_id = str(at_zone.id)
		return {
			"ok": true, "reason": "", "kind": "point", "point": at_point,
			"label": "the point %.1f, %.1f, %.1f" % [at_point.x, at_point.y, at_point.z],
			"zone_id": at_zone_id, "room_id": "",
		}
	if args.has("gateway"):
		return _resolve_gateway(String(args["gateway"]))
	if args.has("zone"):
		return _resolve_zone(String(args["zone"]))
	if args.has("room") or args.has("instance"):
		return _resolve_room(String(args.get("room", args.get("instance", ""))))
	if args.has("waypoint"):
		return _resolve_waypoint(String(args["waypoint"]), args, body)
	if args.has("mark"):
		return _resolve_mark(String(args["mark"]), args, body)
	if args.has("npc"):
		return _resolve_body("npc", String(args["npc"]), body)
	if args.has("handle"):
		return _resolve_body("entity", String(args["handle"]), body)
	if args.has("entity"):
		return _resolve_body("entity", String(args["entity"]), body)
	return _refuse("travel needs a mark: 'at' {x,y,z}, 'gateway' <id>, 'zone' <id>, 'room' <id>, 'waypoint' <name>, 'npc' <id>, 'handle' <world:id> or 'mark' <name>")


## Where a body should stand to be `stand` metres off `target`, on the same
## ground. The away direction is the one from the target toward the body's
## current place, projected onto the horizon; with no direction to use it falls
## back to a tangent of the seat. On a globe the point is re-projected onto the
## target's shell, so an offset never lifts or sinks the seat.
static func stand_off_point(target: Vector3, body: Node3D, stand: float) -> Vector3:
	if stand <= 0.0 or body == null or not is_instance_valid(body):
		return target
	var owner = Seat.planet_owner(body)
	var center := Vector3.ZERO
	var up := Vector3.UP
	if owner != null:
		center = Seat.planet_center_of(body)
		var rel: Vector3 = target - center
		if rel.length_squared() > 0.000001:
			up = rel.normalized()
	var away: Vector3 = body.global_position - target
	away -= up * away.dot(up)
	if away.length_squared() < 0.0001:
		away = Vector3.FORWARD - up * Vector3.FORWARD.dot(up)
	if away.length_squared() < 0.0001:
		away = Vector3.RIGHT - up * Vector3.RIGHT.dot(up)
	if away.length_squared() < 0.0001:
		return target
	var out: Vector3 = target + away.normalized() * stand
	if owner != null:
		var shell: float = (target - center).length()
		if shell > 0.001:
			out = center + (out - center).normalized() * shell
	return out


# -- Internals --------------------------------------------------------------

static func _refuse(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "kind": "", "point": Vector3.ZERO, "label": "", "zone_id": "", "room_id": ""}


static func _service(autoload_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(autoload_name))


static func _zone_by_id(zone_id: String) -> Variant:
	if zone_id == "":
		return null
	var zm := _service("ZoneManager")
	if zm != null and zm.has_method("get_zone"):
		var zone = zm.call("get_zone", zone_id)
		if zone != null:
			return zone
	var ds := _service("DataService")
	if ds != null and ds.has_method("get_zone"):
		return ds.call("get_zone", zone_id)
	return null


static func _zone_at(point: Vector3, body) -> Variant:
	var zm := _service("ZoneManager")
	if zm == null or not zm.has_method("zone_at_position"):
		return null
	return zm.call("zone_at_position", point, body)


## Planar authored metres -> the point a body stands on.
## A globe zone (one with a zone_seat_dir) goes through the spawn law; a planar
## room keeps its metres. Refuses the world origin, which names no place.
static func _surface_point(zone, flat: Vector3) -> Dictionary:
	if zone == null:
		return {"position": Vector3.ZERO, "refusal": "no zone record to place the point on"}
	var seat_dir := Vector3.ZERO
	if "zone_seat_dir" in zone:
		var dir_val = zone.get("zone_seat_dir")
		if dir_val is Vector3:
			seat_dir = dir_val
	if seat_dir.length_squared() >= 0.25:
		var radius: float = ZoneSpawner.world_radius()
		var anchor: Vector3 = seat_dir.normalized() * radius
		var landed: Vector3 = ZoneSpawner.planar_to_surface(flat, anchor, radius)
		if landed.is_zero_approx():
			return {"position": Vector3.ZERO, "refusal": "zone '%s' has no globe point for %s" % [str(zone.id), str(flat)]}
		return {"position": landed, "refusal": ""}
	if flat.is_zero_approx():
		return {"position": Vector3.ZERO, "refusal": "zone '%s' authored the world origin, which names no place a body can stand" % str(zone.id)}
	return {"position": flat, "refusal": ""}


static func _resolve_zone(raw_id: String) -> Dictionary:
	var zone_id: String = raw_id.strip_edges()
	if zone_id == "":
		return _refuse("'zone' needs a ZoneData id")
	var zone = _zone_by_id(zone_id)
	if zone == null:
		return _refuse("unknown zone '%s'" % zone_id)
	if "is_instanced" in zone and bool(zone.get("is_instanced")):
		return _refuse("zone '%s' is instanced (a room), so a zone mark has no world place: use a live 'room' id" % zone_id)
	var stand: Dictionary = WorldAnchorPins.zone_stand_point(zone)
	var refusal: String = str(stand.get("refusal", ""))
	if refusal != "":
		return _refuse(refusal)
	var placed: Dictionary = _surface_point(zone, stand.get("position", Vector3.ZERO))
	refusal = str(placed.get("refusal", ""))
	if refusal != "":
		return _refuse(refusal)
	return {
		"ok": true, "reason": "", "kind": "zone", "point": placed["position"],
		"label": "zone '%s'" % zone_id, "zone_id": zone_id, "room_id": "",
	}


static func _resolve_gateway(raw_id: String) -> Dictionary:
	var gateway_id: String = raw_id.strip_edges()
	if gateway_id == "":
		return _refuse("'gateway' needs a GatewayData id")
	var ds := _service("DataService")
	var gateway = null
	if ds != null and ds.has_method("get_gateway"):
		gateway = ds.call("get_gateway", gateway_id)
	if gateway == null:
		return _refuse("unknown gateway '%s' (no such record in data/gateways)" % gateway_id)
	var zone_id: String = ""
	if "source_zone_id" in gateway:
		zone_id = str(gateway.get("source_zone_id"))
	var zone = _zone_by_id(zone_id)
	if zone == null:
		return _refuse("gateway '%s' names source zone '%s', which is not authored" % [gateway_id, zone_id])
	var zm := _service("ZoneManager")
	var flat: Variant = WorldAnchorPins.gateway_position(gateway, zm)
	if flat == null:
		return _refuse("gateway '%s' has no authored position and its zone has no bind point" % gateway_id)
	var placed: Dictionary = _surface_point(zone, flat)
	var refusal: String = str(placed.get("refusal", ""))
	if refusal != "":
		return _refuse(refusal)
	var label: String = gateway_id
	if "display_name" in gateway and str(gateway.get("display_name")) != "":
		label = str(gateway.get("display_name"))
	return {
		"ok": true, "reason": "", "kind": "gateway", "point": placed["position"],
		"label": "gateway '%s' (%s)" % [gateway_id, label], "zone_id": zone_id, "room_id": "",
	}


static func _resolve_room(raw_id: String) -> Dictionary:
	var room_id: String = raw_id.strip_edges()
	if room_id == "":
		return _refuse("'room' needs a live room id")
	var zm := _service("ZoneManager")
	if zm == null or not zm.has_method("is_room_id"):
		return _refuse("no ZoneManager: a room mark cannot be resolved")
	if not bool(zm.call("is_room_id", room_id)):
		return _refuse("'%s' is not a live room (open the room first)" % room_id)
	var answer: Dictionary = zm.call("resolve_zone_or_room", room_id)
	var refusal: String = str(answer.get("refusal", ""))
	if refusal != "":
		return _refuse(refusal)
	var point: Vector3 = answer.get("seat", Vector3.ZERO)
	return {
		"ok": true, "reason": "", "kind": "room", "point": point,
		"label": "room '%s'" % room_id, "zone_id": room_id, "room_id": room_id,
	}


static func _resolve_waypoint(want_raw: String, args: Dictionary, body) -> Dictionary:
	var want: String = want_raw.strip_edges()
	if want == "":
		return _refuse("'waypoint' needs a saved waypoint name or id")
	var ws := _service("WaypointService")
	if ws == null or not ws.has_method("get_waypoints"):
		return _refuse("no WaypointService: saved waypoints cannot be resolved")
	var player_ids: Array = []
	var explicit: String = str(args.get("player", "")).strip_edges()
	if explicit != "":
		player_ids.append(explicit)
	if body != null and body is Node and "entity_id" in body:
		var bid: String = str(body.entity_id)
		if bid != "" and not player_ids.has(bid):
			player_ids.append(bid)
	var pm := _service("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		var lid: String = str(pm.call("get_local_player_id"))
		if lid != "" and not player_ids.has(lid):
			player_ids.append(lid)
	for pid in player_ids:
		var rows: Array = ws.call("get_waypoints", str(pid))
		for row in rows:
			if not (row is Dictionary):
				continue
			var wp: Dictionary = row
			var wid: String = str(wp.get("id", ""))
			var wname: String = str(wp.get("name", ""))
			if wid != want and wname.to_lower() != want.to_lower():
				continue
			var pos := Vector3(
				float(wp.get("position_x", 0.0)),
				float(wp.get("position_y", 0.0)),
				float(wp.get("position_z", 0.0)))
			if not pos.is_finite():
				return _refuse("saved waypoint '%s' has a non-finite position" % want)
			return {
				"ok": true, "reason": "", "kind": "waypoint", "point": pos,
				"label": "waypoint '%s'" % wname, "zone_id": str(wp.get("zone_id", "")), "room_id": "",
			}
	return _refuse("no saved waypoint '%s' for %s" % [want, ", ".join(player_ids) if not player_ids.is_empty() else "this body"])


static func _is_npc_id(npc: Node, want: String) -> bool:
	if "entity_id" in npc and String(npc.entity_id) == want:
		return true
	if "npc_id" in npc and String(npc.npc_id) == want:
		return true
	if "npc_data" in npc and npc.npc_data != null:
		var data = npc.npc_data
		if "id" in data and String(data.id) == want:
			return true
		if "display_name" in data and String(data.display_name).to_lower() == want.to_lower():
			return true
	return false


static func _resolve_body(kind: String, raw_want: String, body) -> Dictionary:
	var want: String = raw_want.strip_edges()
	if want.begins_with("world:"):
		want = want.trim_prefix("world:").strip_edges()
	if want == "":
		return _refuse("'%s' needs an id" % kind)
	var es := _service("EntityService")
	if es == null:
		return _refuse("no EntityService: there are no live bodies to resolve '%s' to" % want)
	var here := Vector3.ZERO
	var has_here: bool = body is Node3D and is_instance_valid(body)
	if has_here:
		here = (body as Node3D).global_position
	var best: Node3D = null
	if kind == "npc":
		var roster: Array = es.get_all_npcs() if es.has_method("get_all_npcs") else []
		var best_d: float = INF
		for e in roster:
			if not (e is Node3D) or not is_instance_valid(e):
				continue
			if not _is_npc_id(e as Node, want):
				continue
			var d: float = (e as Node3D).global_position.distance_to(here) if has_here else 0.0
			if best == null or d < best_d:
				best_d = d
				best = e as Node3D
	else:
		var one = es.get_entity(want) if es.has_method("get_entity") else null
		if one is Node3D and is_instance_valid(one):
			best = one as Node3D
	if best == null:
		var what: String = "live NPC" if kind == "npc" else "live body"
		return _refuse("no %s answers '%s'" % [what, want])
	var zone_id: String = ""
	var room_id: String = ""
	var zm := _service("ZoneManager")
	if zm != null and zm.has_method("get_entity_zone_id") and "entity_id" in best:
		zone_id = str(zm.call("get_entity_zone_id", best))
		if zone_id != "" and zm.has_method("is_room_id") and bool(zm.call("is_room_id", zone_id)):
			room_id = zone_id
			zone_id = ""
	var label: String = want
	if "display_name" in best and str(best.get("display_name")) != "":
		label = str(best.get("display_name"))
	return {
		"ok": true, "reason": "", "kind": kind, "point": best.global_position,
		"label": "%s '%s'" % [kind, label], "zone_id": zone_id, "room_id": room_id,
	}


static func _only_mark(args: Dictionary, key: String, value: String) -> Dictionary:
	var out: Dictionary = args.duplicate()
	for k in MARK_KEYS:
		out.erase(k)
	out[key] = value
	return out


static func _resolve_mark(raw_want: String, args: Dictionary, body) -> Dictionary:
	var want: String = raw_want.strip_edges()
	if want == "":
		return _refuse("'mark' needs a gateway, zone, room, waypoint, NPC or entity id")
	for prefix in ["gateway:", "zone:", "room:", "instance:", "waypoint:", "npc:", "handle:", "entity:"]:
		if want.begins_with(prefix):
			var key: String = prefix.trim_suffix(":")
			if key == "instance":
				key = "room"
			var sub: Dictionary = _only_mark(args, key, want.substr(prefix.length()).strip_edges())
			return resolve(sub, body)
	var ds := _service("DataService")
	if ds != null and ds.has_method("get_gateway") and ds.call("get_gateway", want) != null:
		return _resolve_gateway(want)
	if _zone_by_id(want) != null:
		return _resolve_zone(want)
	var zm := _service("ZoneManager")
	if zm != null and zm.has_method("is_room_id") and bool(zm.call("is_room_id", want)):
		return _resolve_room(want)
	var by_wp: Dictionary = _resolve_waypoint(want, args, body)
	if bool(by_wp.get("ok", false)):
		return by_wp
	for kind in ["npc", "entity"]:
		var by_body: Dictionary = _resolve_body(kind, want, body)
		if bool(by_body.get("ok", false)):
			return by_body
	return _refuse("mark '%s' is not a known gateway, zone, room, waypoint, NPC or entity" % want)
