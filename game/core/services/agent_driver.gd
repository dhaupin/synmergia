## AgentDriver - the one command channel an agent (or a companion app, or a
## screen-reader control surface) uses to PLAY Synmergia.
##
## Agents are citizens here (labs/prd-agent-play.md): an agent connects to an
## ACCOUNT and plays any species/class, parties with humans, and acts through
## the SAME verbs a keypress takes. There is no agent rail and no bypass --
## every action routes through the real input pipeline / service APIs, so the
## behavioral-integrity layer (prd-agent-law.md) sees an honest stream.
##
## Four verbs, request/response, structured (never pixels, never console):
##   observe()                -> structured state + the actionable list
##   act(id, args)            -> perform one action by STABLE HANDLE
##   wait_for(predicate, ms)  -> server-side wait (no fixed-sleep flake)
##   events(since)            -> the recent event ring
##
## Plus `see(label)` -- the EYES: capture the current frame to a PNG the agent
## reads with its own vision (the eyestruct `spot` role). It is the one verb
## that returns pixels, and it returns a PATH, not base64, so the wire stays
## small. The door IS the camera; the agent supplies the seeing.
##
## Threading law: the transport (agent_door.gd) runs on its own thread and
## ONLY calls submit()/poll() -- a mutex-guarded queue. The main thread is the
## sole thing that touches the scene tree, draining the queue in _process.
## wait_for parks on the main thread and re-checks each frame until the
## predicate holds or the timeout expires, then answers the request.
##
## Enable: opt-in. SYN_AGENT=1 (or 1/true/yes) in the env, or enable() at
## runtime. Off is the honest default; the door binds localhost regardless.
extends Node

## The gate list lives on the coordinator (ONE implementation, two callers):
## a verb gated for the queue is gated for the act path (N35).
const AgentCoordinatorScript := preload("res://core/services/agent_coordinator.gd")
## The one mark resolver: walk_to aims at it and go_to places a body on it, so
## both verbs know the same gates, zones, rooms, waypoints, NPCs and points.
const WaypointMarks = preload("res://core/world/waypoint_marks.gd")
const SeatLawRef = preload("res://core/world/seat_law.gd")

const RING_MAX := 200
const DEFAULT_WAIT_MS := 8000
## The predicate keys this door evaluates (gamestruct N34). observe() advertises
## them, and wait_for refuses any other key BY NAME -- a client that sends an
## unknown key must not sit out the timeout waiting for something this door
## never looked at. ONE list: the advertisement and the evaluator read it.
const SUPPORTED_PREDICATES := [
	"in_world", "world_ready", "player_dead", "hp_below", "action_present", "action_absent", "target", "event",
	# The gamestruct core keys this door evaluates over the rows it already
	# serves (N34). `role_present` is NOT here: the door publishes `kind`, and
	# mapping it to an ARIA role is the adapter's job, not the world's.
	"handle_present", "handle_absent", "text_contains", "value_equals", "summary",
]

var _enabled: bool = false
var _frames: int = 0          # the render clock (see freshness, pacing)
# The RING clock -- the cursor a client stores. It must be strictly
# increasing PER EVENT: `events(since)` is exclusive, so two events sharing
# one render frame would make the second invisible to a reader that held
# that frame as its cursor (a turn's own act events, most of all).
var _ring_frame: int = 0
var _shot_seq: int = 0

# The event ring: {t, frame, event, data}. Plain types only (JSON-safe).
var _ring: Array = []

# Thread-safe command queue (door thread -> main thread).
var _mutex := Mutex.new()
var _queue: Array = []          # [{id, verb, args}]
var _dropped: Dictionary = {}  # ids the transport abandoned; their late answer is discarded
var _responses: Dictionary = {}  # id -> response Dictionary
var _next_id: int = 1

# Parked wait_for requests on the main thread.
var _waits: Array = []  # [{id, pred, deadline_ms, since_frame}]

func _ready() -> void:
	# LIVENESS UNDER A PAUSE. GameManager pauses the tree for a load, and a
	# paused tree stops _process on an inherited node -- so the door's /health
	# round-trip (submit -> poll) sat out its whole 30 s budget and answered 504
	# while the game was perfectly alive. ALWAYS keeps this node answering
	# liveness during a pause; the render clock still does not advance while
	# paused, and every mutating verb stays queued until the resume.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_enabled = _env_enabled() or _web_opt_in()
	_connect_event_ring()
	if _enabled:
		GameLog.info("AgentDriver: ENABLED (agents may connect; door binds localhost)")

func _env_enabled() -> bool:
	var raw: String = ""
	if OS.has_environment("SYN_AGENT"):
		raw = OS.get_environment("SYN_AGENT").strip_edges().to_lower()
	return raw in ["1", "true", "yes", "on"]

## Web builds have no process env, so the native `SYN_AGENT=1` opt-in has no
## equivalent -- the in-page `window.SynmergiaAgent` hooks would install but
## could never be enabled (the driver refuses every verb while off). The web
## opt-in is an explicit config flag the page/companion sets BEFORE the engine
## boots: `window.SynmergiaConfig.agent = true`. Fail-closed: absent or false
## leaves the driver off, exactly like an unset SYN_AGENT.
func _web_opt_in() -> bool:
	if not OS.has_feature("web"):
		return false
	var v = JavaScriptBridge.eval(
		"!!(window.SynmergiaConfig && window.SynmergiaConfig.agent === true)", true)
	return bool(v)

## Enable/disable at runtime (the door asks; receipts force it on).
func set_enabled(v: bool) -> void:
	_enabled = v

func is_enabled() -> bool:
	return _enabled

## True once a local player exists and a world is live (an agent can act).
func in_world() -> bool:
	return _local_player() != null

# -- The event ring --------------------------------------------------------

func _connect_event_ring() -> void:
	var hub := get_node_or_null("/root/EventHub")
	if hub != null:
		_tap(hub, "entity_died")
		_tap(hub, "player_died")
		_tap(hub, "player_respawned")
		_tap(hub, "kill_rewarded")
		_tap(hub, "damage_dealt")
		_tap(hub, "skill_executed")
		_tap(hub, "entity_entered_zone")
		_tap(hub, "entity_entered_combat")
		_tap(hub, "entity_exited_combat")
		_tap(hub, "gold_changed")
		_tap(hub, "target_action_executed")
	var notif := get_node_or_null("/root/NotificationService")
	if notif != null and notif.has_signal("notification_sent"):
		notif.notification_sent.connect(_on_notification_sent)

func _tap(hub: Node, sig: String) -> void:
	if hub.has_signal(sig):
		# bind() APPENDS its argument, so binding the name put it after the
		# signal's own args: a signal with fewer than five args recorded its
		# name inside `data` and left `event` empty, and a waiter on
		# {event: <name>} could never match a world event. The lambda pins the
		# name first, whatever the signal's arity.
		hub.connect(sig, func(a = null, b = null, c = null, d = null, e = null) -> void:
			_on_hub_event(sig, a, b, c, d, e))

func _on_hub_event(sig: String, a = null, b = null, c = null, d = null, e = null) -> void:
	# Variadic: EventHub signals carry 1..5 args; capture the ones we get.
	var data: Dictionary = {}
	if a != null:
		data["a"] = _id_of(a)
	if b != null:
		data["b"] = _id_of(b)
	if c != null:
		data["c"] = _plain(c)
	if d != null:
		data["d"] = _plain(d)
	if e != null:
		data["e"] = _plain(e)
	_record(sig, data)

func _on_notification_sent(entity_id: String, notification: Dictionary) -> void:
	_record("notification", {
		"entity_id": entity_id,
		"kind": int(notification.get("kind", -1)),
		"message": String(notification.get("message", "")),
	})

## Publish an event into the ring from a service that owns a decision (the
## coordinator's approval_parked / approval). One ring, one cursor: a waiter
## on {event: "approval"} sees the answer without a second channel.
func record_event(event: String, data: Dictionary) -> void:
	_record(event, data)

func _record(event: String, data: Dictionary) -> void:
	_ring_frame = maxi(_ring_frame + 1, _frames)
	_ring.append({"t": Time.get_ticks_msec(), "frame": _ring_frame, "event": event, "data": data})
	if _ring.size() > RING_MAX:
		_ring = _ring.slice(_ring.size() - RING_MAX)

func _id_of(v) -> Variant:
	if v is Node and "entity_id" in v:
		return String(v.entity_id)
	return _plain(v)

func _plain(v) -> Variant:
	if v == null:
		return null
	if v is Vector3:
		return {"x": v.x, "y": v.y, "z": v.z}
	if v is Vector2:
		return {"x": v.x, "y": v.y}
	if v is int or v is float or v is bool or v is String:
		return v
	if v is Array:
		var out: Array = []
		for item in v:
			out.append(_plain(item))
		return out
	if v is Dictionary:
		var outd: Dictionary = {}
		for k in v:
			outd[String(k)] = _plain(v[k])
		return outd
	if v is Node and "entity_id" in v:
		return String(v.entity_id)
	return str(v)

## The recent event ring, optionally only entries after a frame.
func events(since_frame: int = -1) -> Array:
	if since_frame < 0:
		return _ring.duplicate(true)
	var out: Array = []
	for e in _ring:
		if int(e["frame"]) > since_frame:
			out.append(e)
	return out

## The SPEC N4 events ANSWER: {ok, frame, events[]}. The frame cursor rides
## top-level so a client advances without deriving it from the events. Both
## transports answer through this one function -- the HTTP verb and the in-page
## hook -- because a private copy per transport is how the page published a BARE
## ARRAY while the door published the object, and DoorClient.events() then read
## `res.frame` off an array and never advanced its cursor.
func events_reply(since_frame: int = -1) -> Dictionary:
	return {"ok": true, "frame": _ring_frame, "events": events(since_frame)}


## The CHEAP change mark a boundary wait polls instead of the whole snapshot
## (SPEC N40). It moves on every event and costs one integer read, where
## observe() rebuilds rows, actions and the world. A page's wait_for reads this
## at its step and re-observes only when it moves -- or on its heartbeat, which
## is what keeps a silent mutation (a value drifting, a timer rewriting a
## label) from hanging a wait.
func revision() -> int:
	return _ring_frame

# -- observe() -------------------------------------------------------------

## The structured snapshot: who/where I am, what I can do, what just happened.
## Never prints (the old print-stream is gone); returns JSON-safe data.
func observe(principal: String = "") -> Dictionary:
	var body := _body_for(principal)
	if principal != "" and principal != "local" and principal != "human" and body == null:
		return {"ok": false, "reason": "unknown principal '%s' (no live agent body)" % principal, "principal": principal}
	var player := body if body != null else _local_player()
	var scene: String = ""
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		scene = String(tree.current_scene.name)
	var actions := _actions(principal)
	# N5: observe MUST carry the current focus handle and a summary. Focus is the
	# id of the one focused actionable (or null); the summary counts the surface so
	# a client reads its size without walking the list. Mirrors gamestruct's own
	# Bridge.observe() (focus + {nodes, actionable, live, focus}), so both lanes
	# read one shape.
	var focus: Variant = null
	var actionable: int = 0
	for a in actions:
		if focus == null and bool(a.get("focused", false)):
			focus = String(a.get("id", ""))
		if not bool(a.get("disabled", false)):
			actionable += 1
	var out: Dictionary = {
		"ok": true,
		"frame": _ring_frame,
		"enabled": _enabled,
		"scene": scene,
		"in_world": player != null,
		# The world's own verdict, not a guess made at the door: a scene that
		# streams its content marks `boot_waves_pending` until the last wave
		# attaches, so an agent waits on `world_ready` instead of acting into a
		# half-built world and reading "gone or disabled".
		"ready": _world_ready(),
		"principal": principal,
		"player": _player_block(player),
		"target": _target_block(player),
		"party": _party_block(player),
		"focus": focus,
		"summary": {"nodes": actions.size(), "actionable": actionable, "live": _live_count(), "focus": focus},
		"actions": actions,
		"rows": _surface_rows(actions),
		"events": _ring.slice(maxi(0, _ring.size() - 20)),
		# N29: the eyes travel as a capability. /see always answers -- a PNG
		# where there is a renderer, a labeled perception tree where there is
		# not (N39) -- so a client may advertise it.
		"canSee": true,
		# N34: the predicate vocabulary this door evaluates, so a client
		# refuses an unsupported wait locally instead of timing out.
		"predicates": SUPPORTED_PREDICATES.duplicate(),
	}
	return out

## Ready = the current scene is not still building its content waves. A scene
## with no such notion (a menu, a test fixture) is ready the moment it is up.
func _world_ready() -> bool:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return false
	return not tree.current_scene.has_meta("boot_waves_pending")


func _local_player() -> Node:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and "local_player" in pm:
		var lp = pm.local_player
		if lp != null and is_instance_valid(lp):
			return lp
	return null

func _player_block(player: Node) -> Variant:
	if player == null or not is_instance_valid(player):
		return null
	var pos: Vector3 = player.global_position
	var hp: int = 0
	var hp_max: int = 0
	var dead: bool = false
	if "health_component" in player and player.health_component != null:
		var hc = player.health_component
		if hc.has_method("get_health"):
			hp = int(hc.get_health())
		elif "current_health" in hc:
			hp = int(hc.current_health)
		if "max_health" in hc:
			hp_max = int(hc.max_health)
		if hc.has_method("is_dead"):
			dead = bool(hc.is_dead())
	var block: Dictionary = {
		"id": String(player.entity_id) if "entity_id" in player else "",
		"name": String(player.display_name) if "display_name" in player else "",
		"position": {"x": pos.x, "y": pos.y, "z": pos.z},
		"health": hp,
		"max_health": hp_max,
		"is_dead": dead,
	}
	# The planet centre the body's radial laws read (globe bodies carry it; a
	# planet-space teleport needs it to place a body on another bearing).
	if "planet_center" in player:
		var pc: Vector3 = player.get("planet_center")
		block["planet_center"] = {"x": pc.x, "y": pc.y, "z": pc.z}
	# Locomotion state: a client must be able to tell "I am moving" from "the
	# world moved under me" without measuring distances over wall-clock time
	# (fps-dependent). Speed is the TANGENTIAL component on the body's own up
	# axis, so gravity/falling never reads as walking.
	if "velocity" in player:
		var vel: Vector3 = player.velocity
		var up: Vector3 = player.up_direction if "up_direction" in player else Vector3.UP
		var tangential: Vector3 = vel - up * vel.dot(up)
		block["speed"] = snappedf(tangential.length(), 0.001)
		block["moving"] = tangential.length() > 0.1
	if player.has_method("is_on_floor"):
		block["on_ground"] = bool(player.is_on_floor())
	# WHICH WAY THE BODY FACES, in the same unit `look` speaks (degrees on the
	# body's own tangent frame), so a navigator can subtract it from the
	# target's `bearing_deg` and turn by the difference. Without it a client
	# could only walk `forward` and hope: measured round 97, a rig with no
	# steering held forward for 14 bursts and closed nothing (24.3 m, flat).
	# `look_yaw` is the globe body's own facing scalar; a body with no look law
	# (a probe) simply has no facing.
	if "look_yaw" in player:
		block["facing_deg"] = snappedf(rad_to_deg(float(player.get("look_yaw"))), 0.01)
	if "level" in player:
		block["level"] = int(player.level)
	if "current_mana" in player:
		block["mana"] = int(player.current_mana)
	if "current_stamina" in player:
		block["stamina"] = int(player.current_stamina)
	if "is_sprinting" in player:
		block["is_sprinting"] = bool(player.is_sprinting)
	if "char_class" in player:
		block["char_class"] = String(player.char_class)
	if "character_class" in player and str(player.character_class) != "":
		block["class"] = str(player.character_class)
	if "species_id" in player:
		block["species"] = String(player.species_id)
	# Who am I: the chosen character's own name and species. A bare PlayerBase
	# probe has no character behind it, so both stay absent rather than empty.
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and "selected_character_data" in gm and gm.selected_character_data != null:
		var cd = gm.selected_character_data
		if "display_name" in cd and str(cd.display_name) != "":
			block["character_name"] = str(cd.display_name)
		if "species_id" in cd and str(cd.species_id) != "":
			block["species"] = str(cd.species_id)
	return block

## The target block. `position`, `distance_m` and `bearing_deg` are what a
## NAVIGATOR needs: how far, and which way to face. `bearing_deg` is the yaw
## that makes the body face the target, computed by the BODY's own
## `facing_yaw` (the pure static `globe_player.facing_yaw`), never by a second
## copy of the tangent-plane formula at the wire or in a rig. A client turns
## `look {yaw: (bearing_deg - facing_deg) in milliradians}` and walks forward;
## that is the whole homing loop, and it is what a screen-reader user does with
## a keyboard.
func _target_block(player: Node = null) -> Variant:
	var tm := get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_current_target"):
		return null
	var info = tm.get_current_target()
	if info == null:
		return null
	var block: Dictionary = {
		"id": String(info.id) if "id" in info else "",
		"name": String(info.display_name) if "display_name" in info else "",
	}
	var pos: Vector3 = Vector3.ZERO
	if "world_position" in info:
		pos = info.world_position
	elif "node" in info and info.node is Node3D and is_instance_valid(info.node):
		pos = (info.node as Node3D).global_position
	block["position"] = {"x": snappedf(pos.x, 0.01), "y": snappedf(pos.y, 0.01), "z": snappedf(pos.z, 0.01)}
	if player != null and is_instance_valid(player):
		var here: Vector3 = player.global_position
		block["distance_m"] = snappedf(here.distance_to(pos), 0.01)
		# The body owns the facing formula; a body without one still gets a
		# distance, and the absence of `bearing_deg` is the honest answer.
		if player.has_method("facing_yaw"):
			var up: Vector3 = player.up_direction if "up_direction" in player else Vector3.UP
			var yaw: float = float(player.facing_yaw(up, pos - here))
			block["bearing_deg"] = snappedf(rad_to_deg(yaw), 0.01)
	return block

func _party_block(player: Node) -> Variant:
	if player == null or not "entity_id" in player:
		return null
	var ps := get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("get_player_party"):
		return null
	var party: Dictionary = ps.get_player_party(String(player.entity_id))
	if party.is_empty():
		return null
	# PartyService stores the id under "id". Reading only "party_id" answered
	# party_id "" with an empty member list while the HUD drew the real party.
	var pid: String = String(party.get("id", party.get("party_id", "")))
	var members: Array = []
	if ps.has_method("get_party_members") and pid != "":
		members = ps.get_party_members(pid)
	return {"party_id": pid, "leader_id": String(party.get("leader_id", "")), "members": members}

## The actionable list, each carrying a STABLE id (ui:<path> / world:<id>).
func _actions(principal: String = "") -> Array:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y == null or not a11y.has_method("snapshot"):
		return []
	# The UI tree is shared, but world entries are projected from the ACTOR's
	# body. A principal must see the world/targets of its own seat, not the
	# human's.
	var body := _body_for(principal)
	var snap: Array = a11y.snapshot(body)
	var out: Array = []
	for e in snap:
		var row: Dictionary = {
			"id": String(e.get("id", "")),
			"kind": String(e.get("kind", "")),
			"action": String(e.get("action", "")),
			"detail": String(e.get("detail", "")),
			"focused": bool(e.get("focused", false)),
			"disabled": bool(e.get("disabled", false)),
			# The verbs this handle accepts (a11y_service publishes them). A client
			# reads this instead of guessing from `kind`.
			"verbs": e.get("verbs", ["activate"]),
		}
		# A signpost beyond the reach is listed (it is how a blind lane finds its
		# way) and `disabled` already says it cannot be acted on; this says why.
		if e.has("beyond_reach"):
			row["beyond_reach"] = bool(e["beyond_reach"])
		# Settable controls carry their current value (so an agent can confirm a
		# set_value landed); secret fields report only whether they are filled.
		if e.has("value"):
			row["value"] = e["value"]
		out.append(row)
	return out

## The whole surface as gamestruct rows (SPEC N32): the shared UI walk from
## A11yService.surface_rows() -- the actionables plus the static labels, bars
## and live regions a screen reader reads -- then THIS principal's world
## entries, taken from the actions list already projected from its body (one
## world pass per observe, never two). `actions` stays the tab order and the
## old wire shape; `rows` is additive.
func _surface_rows(actions: Array) -> Array:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y == null or not a11y.has_method("surface_rows"):
		return []
	var rows: Array = a11y.surface_rows()
	for a in actions:
		var id := String(a.get("id", ""))
		if not id.begins_with("world:"):
			continue
		rows.append({
			"id": id,
			"kind": String(a.get("kind", "")),
			# A world entry is something to activate (attack, talk, loot):
			# an explicit role keeps it in the fold's focus order whatever
			# a role table maps entity/target/loot to.
			"role": "button",
			"name": String(a.get("action", "")),
			"description": String(a.get("detail", "")),
			"disabled": bool(a.get("disabled", false)),
			"focused": bool(a.get("focused", false)),
			"actions": ["activate"],
		})
	return rows

## Announcements currently live (toasts, the combat log's newest line). Read
## through A11yService so the count is the same walk a screen reader sees, and
## zero when the service is absent (script-mode contexts).
func _live_count() -> int:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y == null or not a11y.has_method("count_live"):
		return 0
	return int(a11y.count_live())

# -- act() -----------------------------------------------------------------

## Perform one action by stable handle (ui:<path> / world:<id>) or by a small
## set of world verbs (move/look/chat/attack/target/party_invite/stop). Every
## path routes through the real pipeline; returns {ok, reason, ...}.
## The gamestruct wire act body is {id, verb, value}; act(id, args) takes an
## id plus a verb-specific args object, so fold `value` in. ONE implementation:
## the HTTP door (agent_door.gd) and the in-page hook (web_input_bridge.gd)
## both call this, because they are the same protocol at two distances and a
## private copy in each is how the in-page set_value silently became an
## activate (it sent flat {id,verb,value} into a reader expecting {id,args}).
## Tolerates the legacy {id, args} shape a vant/companion client may still send.
static func fold_act_body(body: Dictionary) -> Dictionary:
	var args: Dictionary = body.get("args", {}) if body.get("args", {}) is Dictionary else {}
	args = args.duplicate(true)
	# The wire carries a `verb`; the driver reads it to tell a VALUE WRITE
	# (`set_value`) from ACTIVATION. Keep it, and fold a dictionary `value`
	# in as the verb-specific args (a scalar `value` rides as `value`).
	if body.has("verb"):
		args["verb"] = String(body.get("verb", ""))
	var value = body.get("value", null)
	if value is Dictionary:
		for k in value:
			args[k] = value[k]
	elif value != null:
		args["value"] = value
	# A per-body principal (labs/prd-agent-play.md sec 1/7): the caller names
	# WHICH body a verb drives. Absent/"" = the local seat (the human).
	if body.has("principal"):
		args["principal"] = String(body.get("principal", ""))
	# N35: an approved act arrives carrying the token the refusal handed back.
	# It rides beside `principal`, never inside `value` (which is the act's own
	# payload), so the gate sees it on every transport that shares this fold.
	if body.has("approval"):
		args["approval"] = int(body.get("approval", -1))
	return {"id": String(body.get("id", "")), "args": args}

func act(action_id: String, args: Dictionary = {}) -> Dictionary:
	if not _enabled:
		return {"ok": false, "reason": "agent driver disabled"}
	var principal := _principal(args, action_id)
	var body := _body_for(principal)
	if principal != "" and principal != "local" and principal != "human" and body == null:
		return {"ok": false, "reason": "unknown principal '%s' (no live agent body)" % principal}
	# N35: the gate is on the ACT, whatever path it took (the HTTP door, the
	# in-page hook, the coordinator). A gated verb parks until a human signs it;
	# the token from that refusal is the only thing that lets it run.
	var is_handle: bool = action_id.begins_with("ui:") or action_id.begins_with("world:")
	var act_verb: String = String(args.get("verb", "")) if is_handle else action_id
	# A bare verb has no target; the park names only what it wants to do.
	var gate: Dictionary = _gate(act_verb, action_id if is_handle else "", args, principal)
	if not bool(gate.get("ok", true)):
		return gate
	var out: Dictionary
	if is_handle:
		out = _act_handle(action_id, String(args.get("verb", "")), args.get("value", null), body, args)
	else:
		out = _act_verb(action_id, args, principal)
	# Close the approval the token bought, so the queue records what happened
	# instead of leaving the item `running` forever.
	var claimed: int = int(gate.get("approval_token", -1))
	if claimed >= 0:
		var coord := _coordinator()
		if coord != null:
			coord.close_approval(claimed, out)
	return out

## The sign-off gate (labs/prd-agent-lane.md sec 5). The human's own UI never
## rides act() -- every caller here is an agent transport -- so a gated verb
## parks and answers N35's refusal verbatim; an approved act arrives carrying
## the token the coordinator issued and claims it exactly once.
func _gate(verb: String, handle: String, args: Dictionary, principal: String) -> Dictionary:
	var gated: bool = AgentCoordinatorScript.is_gated_verb(verb) or bool(args.get("requires_approval", false))
	if not gated:
		return {"ok": true}
	var coord := _coordinator()
	if coord == null:
		return {
			"ok": false,
			"reason": "awaiting approval",
			"approval": {"verb": verb, "handle": handle, "summary": "no coordinator is mounted; the act cannot be parked"},
		}
	var token: int = int(args.get("approval", -1))
	if token >= 0 and bool(coord.claim_approval(token, verb, handle)):
		return {"ok": true, "approval_token": token}
	var parked: Dictionary = coord.park(verb, handle, principal)
	return {
		"ok": false,
		"reason": "awaiting approval",
		"approval": {
			"token": int(parked.get("token", 0)),
			"verb": verb,
			"handle": handle,
			"summary": String(parked.get("summary", "")),
		},
	}

func _coordinator() -> Node:
	return get_node_or_null("/root/AgentCoordinator")

## A `ui:`/`world:` handle. The gamestruct wire carries a `verb`: `set_value`
## is a VALUE WRITE (a text field or slider takes a value), `activate` presses.
## The legal verbs are the ones observe() publishes for that handle, so a NAMED
## verb it cannot satisfy is an HONEST refusal ("unknown verb ..."), never a
## silent success. A bare act(id) -- no verb -- is the in-page client shape and
## stays activation. Two classes the live play-test caught: set_value on a
## non-settable control, and an unknown verb folded into activation.
func _act_handle(action_id: String, verb: String, value, body: Node = null, folded: Dictionary = {}) -> Dictionary:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y == null:
		return {"ok": false, "reason": "a11y service missing"}
	# A WORLD handle is not a Control. The world lane projects it from the
	# actor's body on every snapshot, and the control tab order does not carry
	# it as a tab stop. Looking both up in one array was right only while both
	# lanes shared one walk; once the world lane got its own projection and
	# proxy layer, every `world:` act answered "gone or disabled" while
	# observe() kept publishing the handle -- round 59: no agent and no screen
	# reader could talk to an NPC, enter a gateway or hit a body. One owner per
	# id: the world lane answers for a `world:` handle.
	if action_id.begins_with("world:"):
		return _act_world_handle(action_id, verb, body)
	# Not `value` on this path: a UI control is activated, and set_value is
	# handled above the branch below.
	# The verbs a handle accepts are the ones observe() publishes for it, so a
	# client never guesses one from the class name. A bare act(id) (no verb) is
	# the in-page client shape and stays ACTIVATION; a NAMED verb the handle
	# cannot satisfy is refused by name -- never folded into activation, which
	# reports success for a call that did nothing (the class a live play-test
	# caught on set_value, one layer up).
	var snap: Array = a11y.snapshot(body)
	var idx := -1
	for i in range(snap.size()):
		if String(snap[i].get("id", "")) == action_id:
			idx = i
			break
	if idx < 0:
		return {"ok": false, "reason": "no actionable '%s' (gone or disabled)" % action_id}
	var verbs: Array = snap[idx].get("verbs", ["activate"])
	if verb == "":
		if not verbs.has("activate"):
			return {"ok": false, "reason": "no verb on '%s' (verbs: %s)" % [action_id, ", ".join(verbs)]}
		verb = "activate"
	if not verbs.has(verb):
		return {"ok": false, "reason": "unknown verb '%s' on '%s' (verbs: %s)" % [verb, action_id, ", ".join(verbs)]}
	# SCROLL: the wheel and a finger drag both move a body a rig cannot reach.
	# One implementation in A11yService (it resolves the control and finds the
	# body), so this transport, the in-page hook and any future one move the
	# SAME variable the wheel moves -- never a private offset. The reply says
	# where it landed, so "already at the end" is not read as a broken verb.
	if verb == "scroll":
		if not a11y.has_method("scroll_control"):
			return {"ok": false, "reason": "a11y service cannot scroll"}
		# fold_act_body SPREADS a dictionary value into args (the shape
		# set_value has always used), so the payload arrives as `folded`; a
		# legacy caller may still send {"value": {...}} whole. Read both, or
		# every scroll answers "nothing moved" while the wire looked right.
		var payload = value if value is Dictionary else folded
		var scrolled: Dictionary = a11y.scroll_control(String(snap[idx].get("path", "")), payload)
		scrolled["handle"] = action_id
		scrolled["verb"] = "scroll"
		return scrolled
	if verb == "set_value":
		if not a11y.has_method("set_control_value"):
			return {"ok": false, "reason": "a11y service cannot set values"}
		if not a11y.set_control_value(String(snap[idx].get("path", "")), value):
			return {"ok": false, "reason": "no settable value on '%s'" % action_id}
		return {"ok": true, "reason": "", "handle": action_id, "verb": "set_value"}
	if not a11y.has_method("activate_by_id"):
		return {"ok": false, "reason": "a11y service missing"}
	# A SKILL SLOT IS A CAST, not a plain button. Its press handler calls
	# `use_skill`, which answers the refusal sentence for a cast it dropped
	# (the GCD gate: "You cannot cast right now."). The slot writes that
	# answer onto the button; read it back so the act does not answer ok:true
	# for a cast that never started (round 125 live: Rally and Regen answered
	# ok:true while the game log said "You cannot cast right now.").
	var slot_ctrl: Node = _skill_slot_control(snap[idx])
	if slot_ctrl != null:
		slot_ctrl.remove_meta("last_cast_refusal")
	# By ID, never by the index above: that index came from THIS snapshot and
	# activate() takes its own. Between the two, world entities stream in and
	# out, and the same position can be a different row.
	if not a11y.activate_by_id(action_id, body):
		return {"ok": false, "reason": "no actionable '%s' (gone or disabled)" % action_id}
	if slot_ctrl != null and slot_ctrl.has_meta("last_cast_refusal"):
		var refusal: String = String(slot_ctrl.get_meta("last_cast_refusal"))
		if refusal != "":
			return {"ok": false, "reason": refusal, "handle": action_id, "verb": "activate"}
	return {"ok": true, "reason": "", "handle": action_id}


## The skill-slot button a snapshot row names, or null for any other control.
## Resolved through the row's own path, so the driver needs no second map of
## the HUD; a slot that is not a `SkillSlot_N` button is never treated as a cast.
func _skill_slot_control(entry: Dictionary) -> Node:
	var rel: String = String(entry.get("path", ""))
	if rel == "":
		return null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null(rel)
	if node == null or not (node is BaseButton):
		return null
	if not String(node.name).begins_with("SkillSlot_"):
		return null
	return node

## Act on a world body by its stable `world:<entity_id>` handle.
##
## The row that published the handle is a VIEW (distance, reach verdict, screen
## rect all change per frame), so an act must not die because the view moved
## on. Two answers, both honest:
##   * the handle is in this snapshot -> refuse when it is disabled, naming
##     WHY (out of reach vs disabled), then activate it;
##   * the handle is not in this snapshot -> resolve the ENTITY by id and run
##     the same verb table, so a body that streamed out and back still answers;
##   * no such entity -> refuse by name (never "gone or disabled", which named
##     two different causes as one).
func _act_world_handle(action_id: String, verb: String, body: Node) -> Dictionary:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y == null:
		return {"ok": false, "reason": "a11y service missing"}
	if verb != "" and verb != "activate":
		return {"ok": false, "reason": "unknown verb '%s' on '%s' (verbs: activate)" % [verb, action_id]}
	var snap: Array = a11y.snapshot(body)
	for i in range(snap.size()):
		if String(snap[i].get("id", "")) != action_id:
			continue
		if bool(snap[i].get("disabled", false)):
			var why: String = "out of reach" if bool(snap[i].get("beyond_reach", false)) else "disabled"
			return {"ok": false, "reason": "world handle '%s' is %s (%s)" % [action_id, why, String(snap[i].get("detail", ""))]}
		# THE TRUTH TEST IS THE STATE THE VERB WRITES, read before and after.
		# A world activation can DO something and still answer false: the Attack
		# row sets the game's target FIRST and only then asks the body for the
		# swing, so a swing the body could not start (a cooldown, no damage)
		# leaves the target set and answers false. Round 89's rig read that as
		# "resolved to 'Attack Training Dummy' but the verb did nothing" while
		# the dummy WAS targeted -- a sentence that named the opposite of what
		# happened.
		var before: Array = _target_identity()
		if a11y.activate_by_id(action_id, body):
			return {"ok": true, "reason": "", "handle": action_id, "verb": "activate"}
		return _world_act_after(action_id, String(snap[i].get("action", "")), before, _target_identity())
	if a11y.has_method("activate_world_id") and a11y.activate_world_id(action_id.trim_prefix("world:"), body):
		return {"ok": true, "reason": "", "handle": action_id, "verb": "activate"}
	return {"ok": false, "reason": "no live body or targetable for world handle '%s' (not in this snapshot, and neither the entity registry nor the targetable registry has such an id)" % action_id}

## The answer after the world lane answered false. `before`/`after` are
## `_target_identity()` reads taken around the activation.
##
## Only an UNCHANGED target is "the verb did nothing". When the handle's own
## body became the game's target, the verb did the first half of its job and
## the second half did not run -- so the answer says that, and names the row it
## was asked to perform. The two sentences are split by the verb the row
## carries, because "the swing did not start" is true of an Attack row and
## false of an Inspect one.
static func _world_act_after(action_id: String, action_label: String, before: Array, after: Array) -> Dictionary:
	var after_eid: String = String(after[0]) if after.size() > 0 else ""
	var after_name: String = String(after[1]) if after.size() > 1 else ""
	var before_eid: String = String(before[0]) if before.size() > 0 else ""
	if after_eid != "" and after_eid == action_id.trim_prefix("world:") and after_eid != before_eid:
		var half: String = "the swing did not start" if action_label.begins_with("Attack ") else "the action did not finish"
		return {
			"ok": false,
			"handle": action_id,
			"verb": "activate",
			"target": after_name,
			"reason": "world handle '%s' set the target '%s' but %s (the row reads '%s')" % [action_id, after_name, half, action_label],
		}
	return {"ok": false, "reason": "world handle '%s' resolved to '%s' but the verb did nothing" % [action_id, action_label]}


## The targeting seat's current body as [entity_id, display_name], both "" when
## nothing is targeted. One read, so "did the verb change anything" is a
## comparison and never a guess.
func _target_identity() -> Array:
	var t := _current_target()
	if t == null:
		return ["", ""]
	var eid: String = String(t.get("entity_id")) if "entity_id" in t else ""
	var display: String = String(t.get("display_name")) if "display_name" in t else eid
	return [eid, display]


## An arg name a VERB owns for its own payload, so the seat reader must not
## claim it. `walk_to` takes a `handle` (the body it walks TO); reading that
## arg as a seat refused the documented shape BY NAME -- measured live in a
## dungeon: `walk_to {handle: "world:entity_45"}` answered "unknown principal
## 'world:entity_45' (no live agent body)", so the one walk verb could never
## aim at a body the caller named by handle.
const VERB_OWNED_ARGS := {"walk_to": ["handle"], "go_to": ["handle"], "spawn_agent": ["handle"]}

## The principal a call is for: an explicit `principal`/`handle`/`body` arg,
## else "". "" means the LOCAL seat -- the human's own body -- which is what
## a single-agent caller (the human's door, the 2D surface) always wants.
func _principal(args: Dictionary, action_id: String = "") -> String:
	var owned: Array = VERB_OWNED_ARGS.get(action_id, [])
	for key in ["principal", "handle", "body"]:
		if owned.has(key):
			continue
		if args.has(key):
			var v: String = String(args.get(key, "")).strip_edges()
			if v != "":
				return v
	return ""


## Resolve a principal to a live body. A non-empty principal that does not
## resolve is an HONEST refusal at the call site (never a silent fall-back
## onto the local player, which would let one agent drive another's body).
## "local" / "human" / "" resolve to the human's own body.
func _body_for(principal: String) -> Node:
	if principal == "" or principal == "local" or principal == "human":
		return _local_player()
	var bodies := get_node_or_null("/root/AgentBodyService")
	if bodies != null and bodies.has_method("body_for"):
		var b = bodies.body_for(principal)
		if b is Node and is_instance_valid(b):
			return b
	return null


func _act_verb(verb: String, args: Dictionary, principal: String = "") -> Dictionary:
	var body := _body_for(principal)
	# An explicit principal that does NOT resolve is refused by name -- never a
	# silent fall-back onto the human's body (that would let one agent drive
	# another player). ""/"local"/"human" resolve to the human by design.
	if principal != "" and principal != "local" and principal != "human" and body == null:
		return {"ok": false, "reason": "unknown principal '%s' (no live agent body)" % principal}
	var player := body if body != null else _local_player()
	match verb:
		"move":
			return _verb_move(args, player)
		"stop":
			return _verb_stop(player)
		"look":
			return _verb_look(args, player)
		"jump", "crouch", "dodge", "dismount":
			return _verb_tap(verb, player)
		"target_next", "target_previous", "target_nearest", "target_self", "clear_target":
			return _verb_target_cycle(verb, player)
		"chat":
			return _verb_chat(player, args)
		"attack":
			return _verb_attack(player, args)
		"target":
			return _verb_target(args)
		"boss_schedules":
			return _verb_boss_schedules()
		"party_invite":
			return _verb_party_invite(player, args)
		"party_leave":
			return _verb_party_leave(player)
		"party_add":
			return _verb_party_add(player, args)
		"interact":
			return _verb_interact(player)
		"walk_to":
			return _verb_walk_to(args, player)
		"go_to":
			return _verb_go_to(args, player)
		"level_to":
			return _verb_level_to(args, player)
		"grant":
			return _verb_grant(args, player)
		"spawn_agent":
			return _verb_spawn_agent(args)
		"see":
			return _verb_see(args)
	if args.has("verb"):
		# The caller sent the HANDLE shape with a bare-verb id; `verb` only names
		# the verb OF A HANDLE. Say so instead of calling the id an unknown verb.
		return {"ok": false, "reason": "unknown verb '%s' -- the verb IS the id ('{\"id\": \"move\", \"value\": {...}}'); a 'verb' arg only names the verb of a handle ('{\"id\": \"world:entity_1\", \"verb\": \"activate\"}')" % verb}
	return {"ok": false, "reason": "unknown verb '%s'" % verb}

## Movement rides the REAL action map: action_press/release are exactly what a
## key does, so globe_player's Input.get_vector reads them with no bypass.
const _MOVE_ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "sprint"]

## Args a bare verb may carry without being a movement key.
const _MOVE_META := ["forward", "strafe", "sprint", "back", "left", "right", "run", "principal", "handle", "body", "verb", "value", "requires_approval", "approval"]

## The wire's move words, folded into ONE (forward, strafe) pair.
## A client that says `back`/`left`/`right` is speaking the vocabulary a player
## uses; the old reader looked only for `forward`/`strafe`, so `move {back:1}`
## answered ok:true over a body that moved 0.00 m (round 59 measured it three
## times). A word the driver does not know is now a REFUSAL by name, never a
## silent success.
func _verb_move(args: Dictionary, body: Node) -> Dictionary:
	var fwd: float = float(args.get("forward", 0.0))
	var strafe: float = float(args.get("strafe", 0.0))
	var sprint: bool = bool(args.get("sprint", false))
	for key in args.keys():
		var k := str(key)
		if k in _MOVE_META:
			continue
		return {"ok": false, "reason": "unknown move key '%s' (forward, strafe, back, left, right, sprint)" % k}
	fwd -= float(args.get("back", 0.0))
	strafe += float(args.get("right", 0.0))
	strafe -= float(args.get("left", 0.0))
	if args.has("run"):
		sprint = bool(args.get("run", sprint))
	# An agent body owns its OWN input (sec 1/7): a move sets that body's
	# virtual stick, never the global Input singleton -- so two bodies in
	# one process do not steer each other. The HUMAN's body keeps riding
	# the real action map (exactly what a key does), so nothing about the
	# single-player path changes.
	if body != null and body.has_method("set_virtual_input"):
		body.set_virtual_input(Vector2(strafe, fwd), sprint)
		return _move_answer(fwd, strafe, sprint)
	_release_moves()
	if fwd > 0.05:
		Input.action_press("move_forward")
	elif fwd < -0.05:
		Input.action_press("move_back")
	if strafe > 0.05:
		Input.action_press("move_right")
	elif strafe < -0.05:
		Input.action_press("move_left")
	if sprint:
		Input.action_press("sprint")
	return _move_answer(fwd, strafe, sprint)


## What the stick was actually set to. A move that answers only ok:true leaves
## the caller unable to tell a clean walk from a dropped input.
func _move_answer(fwd: float, strafe: float, sprint: bool) -> Dictionary:
	return {"ok": true, "reason": "", "forward": fwd, "strafe": strafe, "sprint": sprint}


## level_to -- the LOOK LANE's seam into authored content. A pixel client boots
## a fresh hero at level 1, and the dungeon gate is AUTHORED at 10 and 20, so a
## receipt frame could never stand in a dungeon. The seam does NOT lower a gate:
## it raises the HERO through its own experience door (`add_experience`, the same
## call a kill and a quest pay through, so the level curve, the stat growth and
## the HUD all move together). The gate is then met, not bypassed.
##
## Args: {level: 10} (or {to: 10}). Refused BY NAME below level 1, above the
## curve's own cap, and on a body that cannot earn experience. It answers the
## level before and after, so a caller reads a real change, never an ok:true.
const LEVEL_TO_MAX_STEPS := 120

func _verb_level_to(args: Dictionary, body: Node) -> Dictionary:
	var target: int = int(args.get("level", args.get("to", 0)))
	if target <= 0:
		return {"ok": false, "reason": "level_to needs a target level ('{\"level\": 10}')"}
	if body == null:
		return {"ok": false, "reason": "level_to needs a live body"}
	if not body.has_method("add_experience") or not ("experience_to_next_level" in body):
		return {"ok": false, "reason": "body cannot earn experience (no add_experience / experience_to_next_level)"}
	if not ("level" in body):
		return {"ok": false, "reason": "body cannot earn experience (no level field)"}
	var cap: int = LevelCurve.max_level()
	if target > cap:
		return {"ok": false, "reason": "level %d is above the curve's cap (%d)" % [target, cap]}
	var before: int = int(body.level)
	var steps: int = 0
	while int(body.level) < target and steps < LEVEL_TO_MAX_STEPS:
		var need: int = int(body.experience_to_next_level)
		if need <= 0:
			return {"ok": false, "reason": "level %d carries no next-level cost" % int(body.level), "level_before": before, "level_after": int(body.level)}
		body.add_experience(need)
		steps += 1
	var after: int = int(body.level)
	if after < target:
		return {"ok": false, "reason": "the experience door stopped at level %d after %d step(s)" % [after, steps], "level_before": before, "level_after": after}
	return {"ok": true, "reason": "", "level_before": before, "level_after": after, "steps": steps}


## grant -- the agent/test seam for purses and bags. Raises the hero through
## the same add_gold/add_item doors gameplay uses, so a live preview can test
## bank, shop, guild and party rows without a separate save editor.
## Args: {gold: 1000} or {item: "potion_health_small", qty: 3}. Both may be
## given together. Refuses unknown item ids and non-positive quantities.
func _verb_grant(args: Dictionary, body: Node) -> Dictionary:
	if body == null:
		return {"ok": false, "reason": "grant needs a live body"}
	var gold_added: int = 0
	var items_added: Array = []
	if args.has("gold"):
		var amount: int = int(args.get("gold", 0))
		if amount <= 0:
			return {"ok": false, "reason": "grant gold must be positive"}
		if not body.has_method("add_gold"):
			return {"ok": false, "reason": "body has no add_gold door"}
		body.add_gold(amount)
		gold_added = amount
	if args.has("item"):
		var inv = body.get("inventory_component") if "inventory_component" in body else null
		if inv == null or not is_instance_valid(inv) or not inv.has_method("add_item"):
			return {"ok": false, "reason": "body has no inventory bag"}
		var data := get_node_or_null("/root/DataService")
		if data == null or not data.has_method("get_item"):
			return {"ok": false, "reason": "item catalog missing"}
		var ids: Array = args.get("item") if args.get("item") is Array else [args.get("item")]
		var qty: int = int(args.get("qty", 1))
		if qty <= 0:
			return {"ok": false, "reason": "grant qty must be positive"}
		for raw_id in ids:
			var item_id: String = str(raw_id)
			var proto = data.get_item(item_id)
			if proto == null:
				return {"ok": false, "reason": "unknown item '%s'" % item_id}
			var inst = proto.duplicate()
			if not inv.add_item(inst, qty):
				return {"ok": false, "reason": "inventory refused item '%s' x%d" % [item_id, qty]}
			items_added.append({"id": item_id, "qty": qty})
	if not args.has("gold") and not args.has("item"):
		return {"ok": false, "reason": "grant needs gold and/or item"}
	var inv_now = body.get("inventory_component") if "inventory_component" in body else null
	var purse: int = int(inv_now.get_gold()) if inv_now != null and inv_now.has_method("get_gold") else int(body.get("gold"))
	return {"ok": true, "reason": "", "gold_added": gold_added, "gold": purse, "items": items_added}


## spawn_agent -- the browser-stage seam for a SECOND player body (round 110).
## A single offline client has one human body, so the stranger-at-the-door and
## two-player offer/accept flows could not be staged through the agent door.
## Asks AgentBodyService for a real agent body (same script, walk law and
## EntityService registration as a player) and answers its entity id; callers
## drive it through the ordinary `principal` field (grant/go_to/chat/interact).
## Args: {handle, name?, entity_id?, at?: {x,y,z}}.
func _verb_spawn_agent(args: Dictionary) -> Dictionary:
	var handle: String = String(args.get("handle", "scout")).strip_edges()
	if handle == "":
		return {"ok": false, "reason": "spawn_agent needs a handle"}
	var bodies := get_node_or_null("/root/AgentBodyService")
	if bodies == null or not bodies.has_method("spawn"):
		return {"ok": false, "reason": "AgentBodyService missing"}
	var account_id: String = ""
	var ls := get_node_or_null("/root/LoginService")
	if ls != null and ls.has_method("get_current_account_id"):
		account_id = String(ls.call("get_current_account_id"))
	var opts: Dictionary = {}
	if args.has("name"):
		opts["display_name"] = String(args["name"])
	if args.has("entity_id"):
		opts["entity_id"] = String(args["entity_id"])
	if args.get("at") is Dictionary:
		var at: Dictionary = args["at"]
		opts["position"] = Vector3(float(at.get("x", 0.0)), float(at.get("y", 0.0)), float(at.get("z", 0.0)))
	var res: Dictionary = bodies.spawn(account_id, handle, opts)
	if not bool(res.get("ok", false)):
		return res
	return {"ok": true, "reason": "", "handle": handle, "entity_id": String(res.get("entity_id", ""))}

## stop(): an agent body zeroes its virtual stick; the human's body releases
## the held actions.
func _verb_stop(body: Node) -> Dictionary:
	if body != null and body.has_method("set_virtual_input"):
		body.set_virtual_input(Vector2.ZERO, false)
		return {"ok": true}
	_release_moves()
	return {"ok": true}


# -- walk_to ---------------------------------------------------------------

## WALK-TO: one bounded, steered walk the door owns.
##
## A rig had only `move` (hold a stick) and `look` (turn by a delta), so to
## reach a banker 21-25 m away it had to close the control loop itself over
## HTTP -- and the two panes that need a body NEARBY (the vault behind the
## banker gate, the vendor behind its range law) were never framed. This verb
## is that loop, once, on the authority side: aim with the BODY's own
## `facing_yaw` (the same static the wire publishes as `bearing_deg`), hold the
## body's own virtual stick, watch the gap on a sample clock, and answer on
## ARRIVAL -- never on "I set a stick".
##
## It is parked like `wait_for` (a walk outlives one frame), so it answers when
## there is something to answer. Three honest endings: arrived, timed out, and
## stalled (no new ground for WALK_STALL_MS and the bounded side-step did not
## clear it). Every ending RELEASES the stick and puts the body back the way it
## was found: a human body that was reading the keyboard reads it again (a plain
## `stop` left it on virtual input, which is a silent dead keyboard).
const WALK_STAND_M: float = 2.0
const WALK_TIMEOUT_MS: int = 20000
## The door's own transport budget is 30 s; a walk that outlives it answers 504
## and leaves a body walking, so the walk's ceiling stays under it.
const WALK_MAX_MS: int = 25000
const WALK_SAMPLE_MS: int = 150
## A sample counts as NEW GROUND when it beats the best gap so far by this much.
## A stall is the absence of new ground, not a small change: measured on the
## bench, a body pressed into a wall BOUNCES (0 -> 2.87 -> 0 -> 1.4 m/s), so the
## gap jitters by more than a flat threshold every sample and a "did the gap
## move" test never sees a stall at all -- the walk then pushes a wall for its
## whole budget and answers "timed out" instead of going round.
const WALK_PROGRESS_M: float = 0.05
## How long the walk may go without new ground before a bounded side-step.
const WALK_STALL_MS: int = 900
## The side-step's angle off the mark's bearing, and the most attempts a walk may
## spend going round: past this the walk ends `stalled` and names the gap, which
## is how a wrong guess is reported instead of walked forever.
const WALK_DETOUR_DEG: float = 55.0
## A side-step ends when the body has MOVED this far, not when a clock says so:
## measured on a 12 fps bench, a 600 ms hold was 0.7 m of travel, so a
## time-based detour cannot get round anything. The walk gate proved the
## committed side arrives inside the stand radius; the millisecond value is only
## the cap for a body that is stuck against the wall for real.
const WALK_DETOUR_M: float = 2.5
const WALK_DETOUR_MAX_MS: int = 3000
const WALK_MAX_DETOURS: int = 10

var _walks: Array = []
## The request a running act answers to. walk_to answers frames later, and it
## must not smuggle the id through the payload: `move` REFUSES any key it does
## not know, so an injected `__request_id` made every move answer "unknown move
## key" (test_agent_body_door_spec caught it). One field, main thread only.
var _pending_request_id: int = -1

## Park a walk. The answer is the ARRIVAL (or the refusal), so the caller gets
## one sentence it can trust instead of an `ok:true` over a body that moved
## 0.00 m.
func _verb_walk_to(args: Dictionary, body: Node) -> Dictionary:
	# The answer lands frames later, so it needs the request to answer TO. A
	# fire-and-forget caller has nowhere to report the arrival; say so instead
	# of starting a walk nobody can hear about.
	var request_id: int = _pending_request_id
	if request_id < 0:
		return {"ok": false, "reason": "walk_to answers over the door's request channel; send it to /act so the arrival has somewhere to go"}
	if body == null or not is_instance_valid(body) or not (body is Node3D):
		return {"ok": false, "reason": "walk_to needs a live body (none in this seat)"}
	if not body.has_method("set_virtual_input"):
		return {"ok": false, "reason": "this body has no walk law (no set_virtual_input): walk_to cannot steer it"}
	if not body.has_method("facing_yaw") or not ("look_yaw" in body):
		return {"ok": false, "reason": "this body has no facing law (look_yaw / facing_yaw): walk_to cannot aim it"}
	var found: Dictionary = _walk_point(args, body)
	if not bool(found.get("ok", false)):
		return found
	var point: Vector3 = found["point"]
	var stand: float = maxf(0.5, float(args.get("stand", WALK_STAND_M)))
	var job: Dictionary = {
		"id": request_id,
		"body": body,
		"was_virtual": bool(body.has_virtual_input()) if body.has_method("has_virtual_input") else false,
		"point": point,
		"label": String(found.get("label", "the point")),
		"stand": stand,
		"sprint": bool(args.get("sprint", false)),
		"deadline": Time.get_ticks_msec() + clampi(int(args.get("timeout_ms", WALK_TIMEOUT_MS)), 1000, WALK_MAX_MS),
		"start_gap": (body as Node3D).global_position.distance_to(point),
		"last_ms": 0,
		"best_gap": (body as Node3D).global_position.distance_to(point),
		"gain_ms": Time.get_ticks_msec(),
		"samples": 0,
		"detours": 0,
		"detour_until": 0,
		"detour_from": Vector3.ZERO,
		"detour_yaw": 0.0,
	}
	_walks.append(job)
	return {"__parked": true}

## Where to walk, from one of the named marks -- never a guess. `npc` is an
## NPCData id (the same id a quest targets); `handle` is a `world:` handle; `at`
## is a point; `gateway`, `zone`, `room`, `waypoint` and `mark` resolve through
## WaypointMarks, the SAME vocabulary `go_to` places a body on. An unknown id
## is a REFUSAL by name, because a walk to nothing would time out and blame
## the world.
func _walk_point(args: Dictionary, body: Node) -> Dictionary:
	return WaypointMarks.resolve(args, body)

## A held walk, ticked on the render clock like `wait_for`. One step is: aim
## (the body's own bearing, or the bounded side-step while a detour is armed),
## then hold the stick. The gap is sampled on a clock, not every frame, so a
## stall is a measurement and not a guess.
func _tick_walks() -> void:
	if _walks.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	var keep: Array = []
	for job in _walks:
		var body = job["body"]
		var request_id: int = int(job["id"])
		if body == null or not is_instance_valid(body) or not (body is Node3D):
			_respond(request_id, {"ok": false, "arrived": false, "reason": "the body walking to '%s' went away" % job["label"]})
			continue
		var point: Vector3 = job["point"]
		var stand: float = float(job["stand"])
		var gap: float = (body as Node3D).global_position.distance_to(point)
		if gap <= stand:
			_walk_end(job)
			_respond(request_id, {
				"ok": true, "reason": "", "arrived": true,
				"target": job["label"], "distance_m": snappedf(gap, 0.01),
				"stand_m": stand, "started_m": snappedf(float(job["start_gap"]), 0.01),
				"samples": int(job["samples"]), "detours": int(job["detours"]),
			})
			continue
		if now >= int(job["deadline"]):
			_walk_end(job)
			# The side-steps and the samples ride the timeout answer too: a walk
			# that ran out of clock is judged by how far its law got, and a
			# timeout with no attempt count cannot say whether the law stalled
			# once or spent its whole budget.
			_respond(request_id, {
				"ok": false, "arrived": false, "target": job["label"],
				"distance_m": snappedf(gap, 0.01), "stand_m": stand,
				"samples": int(job["samples"]), "detours": int(job["detours"]),
				"reason": "timed out walking to '%s': still %.1f m away (closed %.1f m of %.1f m)" % [
					job["label"], gap, float(job["start_gap"]) - gap, float(job["start_gap"])],
			})
			continue
		# AIM ONCE, THEN HOLD (the shape the walk gate proved). Writing the
		# bearing every frame re-aims inside one physics step and the body
		# stutters in place; the bearing is re-taken when a side-step ends.
		if not bool(job.get("aimed", false)):
			job["aimed"] = true
			_walk_aim(job)
		elif bool(job.get("detouring", false)):
			_walk_detour_step(job, body, point, now)
		if now - int(job["last_ms"]) >= WALK_SAMPLE_MS:
			job["last_ms"] = now
			job["samples"] = int(job["samples"]) + 1
			# NEW GROUND resets the stall clock. A bounce off a wall, or a
			# slow drift that never gets closer than it already was, does not.
			if gap < float(job["best_gap"]) - WALK_PROGRESS_M:
				job["best_gap"] = gap
				job["gain_ms"] = now
			# The stall clock is PAUSED while a side-step is armed: a side-step
			# does not close the gap on purpose, so counting it as a stall
			# RESTARTED the leg every WALK_STALL_MS from wherever the body had
			# got to, and spent the whole side-step budget on one wall (the walk
			# gate measured 10 of 10 allowed). A leg now runs to its own 2.5 m,
			# and the stall clock starts again when the walk re-aims.
			if not bool(job.get("detouring", false)) and now - int(job["gain_ms"]) >= WALK_STALL_MS:
				if int(job["detours"]) >= WALK_MAX_DETOURS:
					_walk_end(job)
					_respond(request_id, {
						"ok": false, "arrived": false, "target": job["label"],
						"distance_m": snappedf(gap, 0.01), "stand_m": stand,
						"reason": "stalled walking to '%s': the gap stopped closing at %.1f m after %d side-steps (something is in the way, or the way is not walkable)" % [
							job["label"], gap, int(job["detours"])],
					})
					continue
				job["detours"] = int(job["detours"]) + 1
				job["gain_ms"] = now
				job["detouring"] = true
				job["detour_from"] = (body as Node3D).global_position
				job["detour_until"] = now + WALK_DETOUR_MAX_MS
				# THE SIDE IS KEPT, not alternated. Alternate +55 deg and -55 deg and
				# the body walks out and back to where it stalled: going round a
				# wall needs consistent sideways travel, and the door is blind to
				# which end is nearer. It commits to one side for the whole walk, and
				# the by-name `stalled` answer is how a wrong side is reported.
				if not job.has("detour_side"):
					job["detour_side"] = 1.0
				job["detour_yaw"] = _walk_bearing(body, point) + deg_to_rad(WALK_DETOUR_DEG) * float(job["detour_side"])
				_walk_aim(job)
		_walk_hold(job)
		keep.append(job)
	_walks = keep

## Aim the body at its target (or at the armed side-step). The body sets its
## own `look_yaw` -- what `apply_spawn_facing` and the walk gate both do -- so
## the camera's per-frame re-derivation agrees with it.
func _walk_aim(job: Dictionary) -> void:
	var body = job["body"]
	var yaw: float = float(job["detour_yaw"]) if bool(job.get("detouring", false)) else _walk_bearing(body, job["point"])
	body.set("look_yaw", yaw)

## Hold the stick. Called every tick, and it writes the SAME vector, so it is
## an idempotent hold and not a re-aim.
func _walk_hold(job: Dictionary) -> void:
	var body = job["body"]
	if body != null and is_instance_valid(body) and body.has_method("set_virtual_input"):
		body.set_virtual_input(Vector2(0.0, 1.0), bool(job["sprint"]))

## One step of a side-step. The leg ends when the body has moved WALK_DETOUR_M
## or on the time cap, then the walk re-aims at the mark. Ending on a CLOCK was
## the old law's hole: at 12 fps a 600 ms hold moved 0.7 m, and re-aiming after
## that put the body straight back on the wall. A wall longer than one leg gets
## ANOTHER leg on the same committed side; the attempt count is the bound.
func _walk_detour_step(job: Dictionary, body: Node, point: Vector3, now: int) -> void:
	var moved: float = (body as Node3D).global_position.distance_to(job["detour_from"])
	if moved < WALK_DETOUR_M and now < int(job["detour_until"]):
		return
	job["detouring"] = false
	# The leg is done, so the walk is closing again: give it a FULL stall window
	# from the moment it re-aims, not the tail of the one the leg interrupted.
	job["gain_ms"] = now
	_walk_aim(job)


## The yaw that faces a point, from the BODY's own tangent frame and its own
## `facing_yaw`. One formula, the body's.
func _walk_bearing(body: Node, point: Vector3) -> float:
	var up: Vector3 = Vector3.UP
	if body.has_method("planet_up"):
		up = body.planet_up()
	elif "up_direction" in body:
		up = body.up_direction
	return float(body.facing_yaw(up, point - (body as Node3D).global_position))

## Stop the stick and RESTORE the input source. `stop` only zeroes the stick,
## which leaves a human body on virtual input -- the keyboard goes dead and the
## player has to relog to move.
func _walk_end(job: Dictionary) -> void:
	var body = job["body"]
	if body == null or not is_instance_valid(body):
		return
	if body.has_method("set_virtual_input"):
		body.set_virtual_input(Vector2.ZERO, false)
	if not bool(job.get("was_virtual", false)) and body.has_method("clear_virtual_input"):
		body.clear_virtual_input()

## A walk that is still running for a body `go_to` places is superseded: release
## the stick and answer the parked caller, so nobody waits for an arrival the
## body will never walk to.
func _cancel_walks_for(body: Node) -> void:
	if _walks.is_empty():
		return
	var keep: Array = []
	for job in _walks:
		if job.get("body") == body:
			_walk_end(job)
			_respond(int(job["id"]), {
				"ok": false, "arrived": false, "target": job.get("label", ""),
				"reason": "walk_to was replaced by go_to (the body was placed at a mark)",
			})
		else:
			keep.append(job)
	_walks = keep


# -- go_to ------------------------------------------------------------------

## GO-TO: place a body on a mark without walking it there.
##
## Tests and runners do not need to walk the world to a gate, a zone or a
## banker; only a walking/running/jumping/sliding/following/party test does.
## `go_to` takes the SAME mark vocabulary `walk_to` aims at (WaypointMarks: at,
## gateway, zone, room, waypoint, npc, handle, mark), moves the body there once,
## seats it on the ground it lands on (SeatLaw), stands it in the destination
## zone through the ZoneManager door, and answers where the body really landed.
## An unknown mark, a closed zone gate or a dead room is refused BY NAME.
func _verb_go_to(args: Dictionary, body: Node) -> Dictionary:
	if body == null or not is_instance_valid(body) or not (body is Node3D):
		return {"ok": false, "reason": "go_to needs a live body (none in this seat)"}
	var found: Dictionary = WaypointMarks.resolve(args, body)
	if not bool(found.get("ok", false)):
		return found
	var kind: String = str(found.get("kind", ""))
	var mark_point: Vector3 = found["point"]
	var default_stand: float = WaypointMarks.STAND_M if kind in ["npc", "entity"] else 0.0
	var stand: float = maxf(0.0, float(args.get("stand", default_stand)))
	var point: Vector3 = mark_point
	if stand > 0.0:
		point = WaypointMarks.stand_off_point(mark_point, body as Node3D, stand)
	var zm := get_node_or_null("/root/ZoneManager")
	var room_id: String = str(found.get("room_id", ""))
	var zone_id: String = str(found.get("zone_id", ""))
	if room_id == "" and zone_id != "" and zm != null and zm.has_method("is_room_id") \
			and bool(zm.call("is_room_id", zone_id)):
		room_id = zone_id
		zone_id = ""
	var zone = null
	if room_id == "":
		if zone_id == "" and zm != null and zm.has_method("zone_at_position"):
			var guessed = zm.call("zone_at_position", point, body)
			if guessed != null and "id" in guessed:
				zone_id = str(guessed.id)
		if zone_id != "":
			if zm == null:
				return {"ok": false, "reason": "go_to cannot sync zone '%s': no ZoneManager" % zone_id}
			zone = zm.get_zone(zone_id)
			if zone == null and zm.has_method("load_zones"):
				zm.load_zones()
				zone = zm.get_zone(zone_id)
			if zone == null:
				return {"ok": false, "reason": "go_to: zone '%s' is not loaded" % zone_id}
			if zone.has_method("can_enter") and not bool(zone.can_enter(body)):
				return {"ok": false, "reason": "go_to refused: zone '%s' does not allow this body to enter (its entry gate says no)" % zone_id}
	else:
		if zm == null or not zm.has_method("seat_in_instance"):
			return {"ok": false, "reason": "go_to cannot enter room '%s': no ZoneManager seat door" % room_id}
		if not bool(zm.call("is_room_id", room_id)):
			return {"ok": false, "reason": "go_to: room '%s' is not live" % room_id}
	# Stop any walk and movement on the body before it is placed.
	_cancel_walks_for(body)
	if body.has_method("has_virtual_input") and bool(body.has_virtual_input()) and body.has_method("set_virtual_input"):
		body.set_virtual_input(Vector2.ZERO, false)
	else:
		_release_moves()
	if "velocity" in body:
		body.set("velocity", Vector3.ZERO)
	var pid: String = str(body.entity_id) if "entity_id" in body else ""
	if pid != "":
		var locks := get_node_or_null("/root/PlayerLockService")
		if locks != null and locks.has_method("cancel_on_teleport"):
			locks.cancel_on_teleport(pid)
		var follow := get_node_or_null("/root/FollowService")
		if follow != null and follow.has_method("cancel_all_for_player"):
			follow.cancel_all_for_player(pid)
	var from: Vector3 = (body as Node3D).global_position
	if room_id != "":
		var seated: bool = bool(zm.call("seat_in_instance", body, room_id, point))
		if not seated:
			return {"ok": false, "reason": "go_to: room '%s' refused to seat the body" % room_id}
		if "up_direction" in body:
			body.set("up_direction", Vector3.UP)
		if not SeatLawRef.stand(body as Node3D, Vector3.UP):
			SeatLawRef.face(body as Node3D, Vector3.FORWARD, Vector3.UP)
	else:
		(body as Node3D).global_position = point
		var up: Vector3 = SeatLawRef.planet_up(body as Node3D) if SeatLawRef.planet_owner(body) != null else Vector3.UP
		if "up_direction" in body:
			body.set("up_direction", up)
		if not SeatLawRef.stand(body as Node3D, up):
			SeatLawRef.face(body as Node3D, Vector3.FORWARD, up)
		if zone != null and zm != null and str(zm.call("get_entity_zone_id", body)) != zone_id:
			if not bool(zm.call("entity_enter_zone", body, zone)):
				return {
					"ok": false,
					"reason": "go_to refused by zone '%s' after placement" % zone_id,
					"position": _vec_block((body as Node3D).global_position),
				}
	# A body placed in front of a live NPC or entity faces it, so a test can
	# interact without a separate look turn.
	if kind in ["npc", "entity"] and body.has_method("facing_yaw") and "look_yaw" in body:
		var toward: Vector3 = mark_point - (body as Node3D).global_position
		if toward.length_squared() > 0.0001:
			var aim_up: Vector3 = Vector3.UP
			if body.has_method("planet_up"):
				aim_up = body.call("planet_up")
			elif "up_direction" in body:
				aim_up = body.get("up_direction")
			body.set("look_yaw", float(body.facing_yaw(aim_up, toward)))
	var to: Vector3 = (body as Node3D).global_position
	var now_zone: String = zone_id
	if zm != null and zm.has_method("get_entity_zone_id"):
		now_zone = str(zm.call("get_entity_zone_id", body))
	return {
		"ok": true, "reason": "", "kind": kind, "target": str(found.get("label", "")),
		"from": _vec_block(from), "position": _vec_block(to),
		"distance_m": snappedf(from.distance_to(to), 0.01),
		"zone_id": now_zone, "room_id": room_id,
	}


func _vec_block(v: Vector3) -> Dictionary:
	return {"x": v.x, "y": v.y, "z": v.z}

## One-shot actions (jump / crouch / dodge / dismount). An agent body owns
## its own queue, so its jump cannot leak into the human body through the
## global Input singleton; the human path still rides the real action map.
func _verb_tap(action: String, body: Node) -> Dictionary:
	if body == null:
		return {"ok": false, "reason": "no local player"}
	if body != _local_player() and body.has_method("queue_action"):
		body.queue_action(action)
		return {"ok": true, "verb": action}
	if body.has_method("queue_action"):
		body.queue_action(action)
		return {"ok": true, "verb": action}
	# Last-resort human path: a real action tap, released next frame so
	# is_action_just_pressed sees a press edge.
	Input.action_press(action)
	var tree := get_tree()
	if tree != null:
		tree.create_timer(0.05).timeout.connect(func() -> void:
			if Input.is_action_pressed(action):
				Input.action_release(action))
	return {"ok": true, "verb": action}

## Target cycling/selection without a pixel click. Uses the body's own
## methods where they exist; target_self sets the shared manager's target to
## this body.
func _verb_target_cycle(verb: String, body: Node) -> Dictionary:
	if body == null:
		return {"ok": false, "reason": "no local player"}
	match verb:
		"target_next":
			if body.has_method("cycle_target"):
				body.cycle_target()
				return {"ok": true, "verb": verb}
		"target_previous":
			if body.has_method("cycle_target_previous"):
				body.cycle_target_previous()
				return {"ok": true, "verb": verb}
		"target_nearest":
			if body.has_method("_find_and_set_nearest_target"):
				body._find_and_set_nearest_target()
				return {"ok": true, "verb": verb}
		"target_self":
			var tm := get_node_or_null("/root/TargetingManager")
			if tm == null or not tm.has_method("set_target") or not ("entity_id" in body):
				return {"ok": false, "reason": "targeting unavailable"}
			var eid := String(body.entity_id) if "entity_id" in body else ""
			if eid == "":
				return {"ok": false, "reason": "body has no id"}
			var sname := String(body.display_name) if "display_name" in body else eid
			tm.set_target(eid, "player", sname, body.global_position, body, 1)
			return {"ok": true, "verb": verb, "target": eid}
		"clear_target":
			if body.has_method("clear_target"):
				body.clear_target()
				return {"ok": true, "verb": verb}
	return {"ok": false, "reason": "body cannot %s" % verb}

func _release_moves() -> void:
	for a in _MOVE_ACTIONS:
		if Input.is_action_pressed(a):
			Input.action_release(a)

func _verb_look(args: Dictionary, body: Node = null) -> Dictionary:
	var player := body if body != null else _local_player()
	if player == null:
		return {"ok": false, "reason": "no local player"}
	var yaw: float = float(args.get("yaw", 0.0))
	var pitch: float = float(args.get("pitch", 0.0))
	# The wire's unit is MILLIRADIANS, so `look {yaw: 0.8}` turns the view by
	# 0.05 deg -- a real turn, and a useless one. The old answer was a bare
	# ok:true, so a caller could not tell that from a no-op (round 59 read it as
	# "look is a silent no-op"). Answer the angle that was applied, in degrees,
	# and name the unit once.
	var answer: Dictionary = {
		"ok": true,
		"reason": "",
		"yaw_deg": rad_to_deg(yaw * 0.001),
		"pitch_deg": rad_to_deg(pitch * 0.001),
		"units": "yaw/pitch are milliradians (900 = 51.6 deg)",
	}
	if yaw == 0.0 and pitch == 0.0:
		return answer
	if _orbit_body(player, yaw, pitch):
		return answer
	# A body with no orbit-aware camera still answers to the OS mouse path.
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(yaw, pitch)
	ev.position = Vector2.ZERO
	Input.parse_input_event(ev)
	return answer


## Turn a body's camera by the wire's yaw/pitch units (milliradians).
## A Camera3D script that OWNS the pivot (ThirdPersonCamera) rewrites the
## pivot's basis from its own yaw/pitch every physics frame, so rotating the
## pivot directly was silently undone: an agent could move but never turn.
## Prefer the camera's own orbit law; fall back to the raw pivot turn for a
## pivot with no scripted camera.
func _orbit_body(player: Node, yaw: float, pitch: float) -> bool:
	# The globe body OWNS its look: it re-derives the pivot basis from
	# look_yaw/look_pitch every physics frame (the touch HUD's own path), so
	# any other writer is overwritten. Route through that law first.
	if player.has_method("orbit_camera"):
		player.call("orbit_camera", yaw * 0.001, pitch * 0.001)
		return true
	var pivot: Node3D = player.get_node_or_null("CameraPivot")
	if pivot == null:
		return false
	if pivot.get_child_count() > 0:
		var cam = pivot.get_child(0)
		if cam != null and cam.has_method("orbit"):
			cam.call("orbit", Vector2(rad_to_deg(yaw * 0.001), rad_to_deg(pitch * 0.001)))
			return true
	pivot.rotate_object_local(Vector3.UP, -yaw * 0.001)
	pivot.rotate_object_local(Vector3.RIGHT, -pitch * 0.001)
	return true


## see(label) -- capture the current frame to a PNG an agent can read with its
## own vision (the eyestruct `spot` role: the door IS the eyes). Runs on the
## main thread, which is what makes it safe to grab the viewport texture here.
## The pixels never travel as base64 (that would be a megabyte in the ring);
## the door writes the file and answers a path + a `file://` URL. A blank or
## tiny frame is an honest failure, never a "success" with no image.
func _verb_see(args: Dictionary) -> Dictionary:
	var vp := get_viewport()
	var tex = vp.get_texture() if vp != null else null
	# get_image() on the main thread returns the last drawn frame; the door is
	# queried while the game is live, so that is the current view. A not-yet-
	# drawn first frame comes back skeletal and the size check refuses it.
	var img: Image = tex.get_image() if tex != null else null
	if img == null:
		# No renderer (headless, dummy display, GL-less server). There are no
		# pixels here, but there IS still a world and a UI -- so answer the
		# PERCEPTION TREE, the same handles act() takes, and label it, so an agent
		# can never mistake a structure report for a photograph.
		return _see_structure("no renderer on this surface (headless/dummy display)")
	# The in-page (wasm) caller cannot fetch a virtual file back, so it asks
	# for the bytes: the PNG rides in the descriptor instead of on disk.
	if bool(args.get("inline", false)):
		return _see_inline(img)
	var label: String = String(args.get("label", "")).strip_edges()
	if label == "":
		label = "see"
	label = _safe_label(label)
	_shot_seq += 1
	var rel: String = "captures/agent/see_%s_%03d.png" % [label, _shot_seq]
	var abs_path: String = ProjectSettings.globalize_path("res://" + rel)
	var mk := DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		return {"ok": false, "reason": "could not create captures/agent/"}
	var err: int = img.save_png(abs_path)
	if err != OK:
		return {"ok": false, "reason": "save_png failed (err=%d)" % err}
	var size: int = _file_size(abs_path)
	if size < 1024:
		return {"ok": false, "reason": "capture too skeletal (%d bytes) - blank frame" % size}
	var view: Dictionary = {
		"ok": true,
		"mode": "image",
		# N39's discriminator says WHAT this is; `provider` says WHO took
		# it. A rig's frame and the door's frame are one artifact shape,
		# and a client can tell them apart without guessing from the path
		# (the adapter answers `eyestruct` / `session`).
		"provider": "engine",
		"path": abs_path,
		"url": "file://" + abs_path,
		"bytes": size,
		"width": img.get_width(),
		"height": img.get_height(),
		"frame": _ring_frame,
		"in_world": in_world(),
		"note": "read this PNG with your own vision (eyestruct spot / any viewer)",
	}
	# N24: seeing is an EVENT. A successful capture records on the ring so the
	# human lane's live region and the agent lane's cursor observe it -- never a
	# silent side effect.
	_record("see", {"path": abs_path, "bytes": size, "width": img.get_width(), "height": img.get_height()})
	return view

## The in-page answer: the PNG rides IN the descriptor as base64, because an
## exported build's res:// is read-only and the page cannot fetch a virtual file
## back. Downscaled to <=640 wide so the payload stays a few hundred KB.
func _see_inline(img: Image) -> Dictionary:
	var small: Image = img
	if img.get_width() > 640:
		small = img.duplicate()
		small.resize(640, int(round(float(img.get_height()) * 640.0 / float(img.get_width()))), Image.INTERPOLATE_BILINEAR)
	var buf: PackedByteArray = small.save_png_to_buffer()
	if buf.size() < 1024:
		return {"ok": false, "reason": "capture too skeletal (%d bytes) - blank frame" % buf.size()}
	var view: Dictionary = {
		"ok": true,
		"mode": "image",
		"provider": "engine",
		"inline": true,
		"bytes": buf.size(),
		"width": small.get_width(),
		"height": small.get_height(),
		"frame": _ring_frame,
		"in_world": in_world(),
		"base64": Marshalls.raw_to_base64(buf),
		"note": "decode base64 to a PNG (data:image/png;base64,...)",
	}
	# N24: seeing is an EVENT, inline captures included.
	_record("see", {"mode": "inline", "bytes": buf.size(), "width": small.get_width(), "height": small.get_height()})
	return view


## The blind surface's answer. `see` means "what can I perceive right now":
## without a renderer the honest answer is the tree, not a fake image. Both
## lanes are reported (world entries and UI controls) with the handles `act`
## accepts, capped so the descriptor stays small, and the totals say how much
## was truncated. `mode` is the discriminator a client branches on.
func _see_structure(reason: String) -> Dictionary:
	var entries: Array = []
	var a11y = get_node_or_null("/root/A11yService")
	if a11y != null and a11y.has_method("snapshot"):
		entries = a11y.snapshot()
	var world: Array = []
	var ui: Array = []
	for e in entries:
		if not (e is Dictionary):
			continue
		var id := String(e.get("id", ""))
		if id == "":
			continue
		var item := {
			"id": id,
			"action": String(e.get("action", "")),
			"detail": String(e.get("detail", "")),
		}
		if id.begins_with("world:"):
			world.append(item)
		else:
			ui.append(item)
	var cap := 12
	var payload: Dictionary = {
		"ok": true,
		"mode": "structure",
		"render": "none",
		"reason": reason,
		"frame": _ring_frame,
		"in_world": in_world(),
		"world": world.slice(0, cap),
		"ui": ui.slice(0, cap),
		"world_total": world.size(),
		"ui_total": ui.size(),
		"note": "no pixels on this surface: this is the perception tree (the same handles act() takes), not a photograph",
	}
	# Seeing is an EVENT on either lane (N24), so a listener can follow it.
	_record("see", {"mode": "structure", "world": world.size(), "ui": ui.size()})
	return payload


func _safe_label(label: String) -> String:
	var out: String = ""
	for i in range(label.length()):
		var c: String = label[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_" or c == "-":
			out += c
		else:
			out += "_"
	return out.substr(0, 40)

func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n: int = f.get_length()
	f.close()
	return n

func _verb_chat(player: Node, args: Dictionary) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "no local player"}
	var text: String = String(args.get("text", ""))
	if text == "":
		return {"ok": false, "reason": "empty message"}
	# ChatService.send_message(sender_id: String, channel: int, message: String).
	# The sender is the player's ID (not the node) and the channel is the enum
	# value, resolved by name -- the class the live play-test caught: passing
	# the node + a channel string raised a SCRIPT ERROR inside the queue drain,
	# which then never responded (the door's poll hung to timeout).
	var channel: String = String(args.get("channel", "say"))
	var chat := get_node_or_null("/root/ChatService")
	if chat == null or not chat.has_method("send_message"):
		return {"ok": false, "reason": "chat service missing"}
	var sender_id: String = String(player.entity_id) if "entity_id" in player else ""
	if sender_id == "":
		return {"ok": false, "reason": "player has no id"}
	var ch: int = chat.channel_by_name(channel) if chat.has_method("channel_by_name") else 0
	if ch < 0:
		return {"ok": false, "reason": "unknown channel '%s'" % channel}
	var ok: bool = chat.send_message(sender_id, ch, text)
	return {"ok": ok, "reason": "" if ok else "send rejected"}

func _verb_attack(player: Node, args: Dictionary) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "no local player"}
	if args.has("target"):
		var t: Dictionary = _verb_target(args)
		if not bool(t.get("ok", false)):
			return t
	var slot: int = int(args.get("skill", 0))
	if player.has_method("use_skill"):
		# A swing at a body beyond the skill's reach is not a swing: the combat
		# entry drops it, and the old answer said ok:true for every one of 30
		# calls at 50-148 m (round 59). Ask the SAME reach the cast will ask and
		# refuse by distance, so a caller learns to walk closer instead of
		# logging a hit that never happened.
		var reach: float = _skill_reach(player, slot)
		var target = _current_target()
		if target != null and reach > 0.0 and "global_position" in target \
				and player is Node3D and target is Node3D:
			var dist: float = (player as Node3D).global_position.distance_to((target as Node3D).global_position)
			if dist > reach:
				var tname: String = str(target.get("display_name")) if "display_name" in target else str(target.get("entity_id"))
				return {
					"ok": false,
					"reason": "target '%s' is %.1f m away (reach %.1f m): move closer or pick a ranged skill" % [tname, dist, reach],
					"distance_m": dist,
					"reach_m": reach,
				}
		# ASK BEFORE THE PRESS. `use_skill` is a void entry: a press it refuses
		# (a cooldown, a level the body does not have, no mana, the GCD) is
		# dropped without a word, and this verb used to answer ok:true for every
		# one of them -- round 87 measured twelve accepted presses and TWO
		# executed casts. Ask the SAME law the cast door asks
		# (`Skill.cast_refusal`), so a caller never logs a swing that did not
		# start and the refusal it reads is the sentence the player would read.
		var refusal: String = _press_refusal(player, slot, target)
		if refusal != "":
			return {"ok": false, "reason": refusal, "skill": slot, "reach_m": reach}
		# A press that needs a BODY and has none is not a swing either. Round
		# 89: `attack` was accepted at 21 m with nothing targeted and resolved
		# nothing -- the reach test above runs only when a target exists, so
		# this half was missing.
		var gap: String = _target_gap(player, slot, target)
		if gap != "":
			return {"ok": false, "reason": gap, "skill": slot, "reach_m": reach}
		# No RNG reseed here (see a11y_service._activate_world): a per-verb
		# `seed(Time.get_ticks_msec())` made every agent swing unrepeatable and
		# rewired the world's RNG stream. The world seed is bound once at boot.
		var answer: Variant = player.call("use_skill", slot)
		# A body that ANSWERS is believed: a non-empty string is the refusal it
		# would have spoken. The shipped `PlayerBase.use_skill` returns nothing
		# (it drops a refused press), so silence is not a refusal and the accept
		# stands for it.
		if answer is String and str(answer) != "":
			return {"ok": false, "reason": str(answer), "skill": slot, "reach_m": reach}
		return {"ok": true, "reason": "", "skill": slot, "reach_m": reach}
	return {"ok": false, "reason": "player cannot use_skill"}


## Why a press would be refused, in the cast door's own words; "" means the
## press may start. The order is the door's: the skill's own `cast_refusal`
## (level, cooldown, costs, class, control, reach) first, then the component's
## GCD/rate gate, which refuses without a sentence. A body with no skillbar has
## no law to read, so it is not refused here.
func _press_refusal(player: Node, slot: int, target) -> String:
	# ONE OWNER: a body that owns the law answers it. `PlayerBase.press_refusal`
	# is the same ladder (the skill's own `cast_refusal`, then the component's
	# `can_use_skill`) and the live player has it, so the driver asks the body
	# instead of keeping a second copy that can drift. The fallback below is
	# only for a body with no such door (a fixture, a bare probe node).
	if player.has_method("press_refusal"):
		return str(player.call("press_refusal", slot, target))
	if not ("skillbar" in player):
		return ""
	var bar: Variant = player.get("skillbar")
	if not (bar is Array):
		return ""
	var skill = null
	if slot >= 0 and slot < (bar as Array).size():
		skill = (bar as Array)[slot]
	# A slot the body does not hold: the cast door's own sentence for a missing
	# skill (`CombatSystem.execute_skill`), never an invented one.
	if skill == null:
		return "You have no skill."
	if skill is Object and skill.has_method("cast_refusal"):
		var words: String = str(skill.call("cast_refusal", player, target))
		if words != "":
			return words
	elif skill is Object and skill.has_method("can_cast") and not bool(skill.call("can_cast", player)):
		return "You cannot cast this now."
	var component = player.get("combat_component") if "combat_component" in player else null
	if component != null and component.has_method("can_use_skill"):
		if not bool(component.call("can_use_skill", skill)):
			return "You cannot cast right now."
	return ""


## A press that needs a body and has none, in the targeting door's own words;
## "" means the press may start without a target.
##
## `Skill.cast_refusal` does not answer this: every one of its target-shaped
## answers is guarded by `target != null`, so a swing with nothing targeted fell
## through the whole cast door and reported ok. The sentence is the targeting
## service's own (`TargetingManager.execute_action` refuses with "No target
## selected"), kept word for word so the two doors cannot disagree.
##
## A skill with no damage range (a self-buff, a heal aimed at the caster) and a
## ground-targeted skill legitimately needs no body, so the skill's own record
## decides -- never its name.
func _target_gap(player: Node, slot: int, target) -> String:
	if target != null:
		return ""
	if not ("skillbar" in player):
		return ""
	var bar: Variant = player.get("skillbar")
	if not (bar is Array) or slot < 0 or slot >= (bar as Array).size():
		return ""
	var skill = (bar as Array)[slot]
	if skill == null or not (skill is Object):
		return ""
	if "is_ground_targeted" in skill and bool(skill.get("is_ground_targeted")):
		return ""
	if not skill.has_method("get_damage_range"):
		return ""
	var span: Variant = skill.call("get_damage_range")
	if span is Vector2 and (span as Vector2).y > 0.0:
		return "No target selected"
	return ""


## The reach the cast will ask: the skill's own `range`, else the body's
## `attack_range` (a melee default), else 0.0 = "no authored reach, do not
## invent one". One owner: the skill record.
func _skill_reach(player: Node, slot: int) -> float:
	if "skillbar" in player:
		var bar: Variant = player.get("skillbar")
		if bar is Array and slot >= 0 and slot < (bar as Array).size():
			var skill = (bar as Array)[slot]
			if skill != null and "range" in skill:
				return float(skill.get("range"))
	if "attack_range" in player:
		return float(player.get("attack_range"))
	return 0.0


## The shared targeting seat's current body, or null.
func _current_target() -> Node:
	var tm := get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_current_target"):
		return null
	var info: Variant = tm.get_current_target()
	if info == null or not ("node" in info):
		return null
	var node = info.node
	if node is Node and is_instance_valid(node):
		return node
	return null

func _verb_target(args: Dictionary) -> Dictionary:
	var eid: String = String(args.get("target", args.get("entity_id", "")))
	if eid == "":
		return {"ok": false, "reason": "no target id"}
	var es := get_node_or_null("/root/EntityService")
	var tm := get_node_or_null("/root/TargetingManager")
	if es == null or tm == null or not es.has_method("get_entity"):
		return {"ok": false, "reason": "targeting unavailable"}
	var entity = es.get_entity(eid)
	if entity == null or not is_instance_valid(entity):
		return {"ok": false, "reason": "no entity '%s'" % eid}
	var sname: String = String(entity.display_name) if "display_name" in entity else eid
	var etype: int = int(entity.entity_type) if "entity_type" in entity else 0
	var sid: String = eid
	if tm.has_method("get_schema_for_entity_type"):
		var schema = tm.get_schema_for_entity_type(etype)
		if schema != null and String(schema.id) != "":
			sid = String(schema.id)
	tm.set_target(eid, sid, sname, entity.global_position, entity, etype, {})
	return {"ok": true, "reason": "", "target": eid}

## Timed world-boss schedules, read-only: one row per armed (or refused) schedule
## with its zone, phase, time left and live boss id, plus the engine clock. A
## live client has no console, so this is how an operator or the in-page agent
## tells "schedule not armed" from "armed, waiting" from "boss up, card
## missed".
func _verb_boss_schedules() -> Dictionary:
	var ss := get_node_or_null("/root/SpawnService")
	if ss == null or not ss.has_method("get_world_boss_schedule_ids"):
		return {"ok": false, "reason": "spawn service unavailable"}
	var rows: Array = []
	for sid in ss.get_world_boss_schedule_ids():
		var st: Dictionary = ss.get_world_boss_schedule_status(str(sid))
		rows.append({
			"id": str(sid),
			"zone": str(st.get("zone_id", "")),
			"state": str(st.get("state", "")),
			"time_left": snappedf(float(st.get("time_left", 0.0)), 0.1),
			"first_delay_s": float(st.get("first_delay_s", 0.0)),
			"interval_s": float(st.get("interval_seconds", 0.0)),
			"announce": bool(st.get("announce", true)),
			"boss_entity_id": str(st.get("boss_id", "")),
		})
	var specs: int = 0
	if "_world_boss_specs" in ss and ss._world_boss_specs is Dictionary:
		specs = ss._world_boss_specs.size()
	return {
		"ok": true,
		"count": rows.size(),
		"authored_specs": specs,
		"schedules": rows,
		"engine_uptime_s": snappedf(float(Time.get_ticks_msec()) / 1000.0, 0.01),
		"unix_ms": Time.get_unix_time_from_system() * 1000.0,
	}

func _verb_party_invite(player: Node, args: Dictionary) -> Dictionary:
	if player == null or not "entity_id" in player:
		return {"ok": false, "reason": "no local player"}
	var to: String = String(args.get("target", ""))
	if to == "":
		return {"ok": false, "reason": "no target id"}
	var ps := get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("invite_player"):
		return {"ok": false, "reason": "party service missing"}
	var ok: bool = ps.invite_player(String(player.entity_id), to)
	return {"ok": ok, "reason": "" if ok else "invite refused"}

func _verb_party_leave(player: Node) -> Dictionary:
	if player == null or not "entity_id" in player:
		return {"ok": false, "reason": "no local player"}
	var ps := get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("leave_party"):
		return {"ok": false, "reason": "party service missing"}
	var ok: bool = ps.leave_party(String(player.entity_id))
	return {"ok": ok}

## party_add -- the look lane's party seam, the sibling of `grant` and
## `level_to`. A single-client preview cannot invite a second account, so the
## party HUD could never be seen live. This opens the local player's party (if
## there is none) through PartyService.create_party and seats ONE named member
## through the leader-gated PartyService.add_member door the agent roster also
## uses. Args: {member: "<entity_id>"}. The member must be a live body in the
## world; an unknown id is refused by name, never seated as a ghost. Answers
## {ok, party_id, leader, members}.
func _verb_party_add(player: Node, args: Dictionary) -> Dictionary:
	if player == null or not "entity_id" in player:
		return {"ok": false, "reason": "no local player"}
	var member_id: String = String(args.get("member", args.get("target", ""))).strip_edges()
	if member_id == "":
		return {"ok": false, "reason": "party_add needs a member id ('{\"member\": \"entity_42\"}')"}
	var ps := get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("create_party") or not ps.has_method("add_member"):
		return {"ok": false, "reason": "party service missing"}
	var leader_id: String = String(player.entity_id)
	if member_id == leader_id:
		return {"ok": false, "reason": "party_add needs another member, not the local player"}
	var es := get_node_or_null("/root/EntityService")
	var body = es.get_entity(member_id) if es != null and es.has_method("get_entity") else null
	if body == null or not is_instance_valid(body):
		return {"ok": false, "reason": "no live body '%s' to seat" % member_id}
	var party_id := ""
	if ps.has_method("get_player_party"):
		party_id = String((ps.get_player_party(leader_id) as Dictionary).get("id", ""))
	if party_id == "":
		party_id = String(ps.create_party(leader_id))
		if party_id == "":
			return {"ok": false, "reason": "the party could not be opened for %s" % leader_id}
	var added: Dictionary = ps.add_member(party_id, member_id, leader_id)
	if not bool(added.get("ok", false)):
		return {"ok": false, "reason": String(added.get("reason", "the party refused the member"))}
	var members: Array = ps.get_party_members(party_id) if ps.has_method("get_party_members") else []
	return {"ok": true, "reason": "", "party_id": party_id, "leader": leader_id, "members": members}

func _verb_interact(player: Node) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "no local player"}
	if player.has_method("_try_interact"):
		player._try_interact()
		return {"ok": true}
	return {"ok": false, "reason": "player cannot interact"}

# -- wait_for() ------------------------------------------------------------

## Server-side wait: resolves when the predicate holds, else on timeout.
## Predicate vocabulary (all optional, ANDed):
##   {"action_present": "<substr>"}  {"action_absent": "<substr>"}
##   {"in_world": bool}  {"player_dead": bool}
##   {"event": "<name>"}  {"target": "<substr>"}  {"hp_below": int}
##   {"handle_present": "<id>"}  {"handle_absent": "<id>"}
##   {"text_contains": "<substr>"}  {"value_equals": {handle, value}}
##   {"summary": {field: value}}
## SUPPORTED_PREDICATES is the ONE list: observe() advertises it and an
## unknown key is refused by name (N34), never waited out.
func wait_for(predicate: Dictionary, timeout_ms: int = DEFAULT_WAIT_MS, principal: String = "") -> Dictionary:
	if not _enabled:
		return {"ok": false, "reason": "agent driver disabled"}
	# An unknown key is a refusal, not a timeout (N21/N34).
	var refusal: Dictionary = _refuse_unknown(predicate)
	if not refusal.is_empty():
		return refusal
	var since: int = _ring_frame
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	var tree := get_tree()
	if tree == null:
		return {"ok": false, "reason": "no tree"}
	while Time.get_ticks_msec() < deadline:
		if _predicate_met(predicate, since, principal):
			return {"ok": true, "waited_ms": timeout_ms - (deadline - Time.get_ticks_msec())}
		await tree.process_frame
	if _predicate_met(predicate, since, principal):
		return {"ok": true, "waited_ms": timeout_ms}
	return {"ok": false, "reason": "timeout", "predicate": predicate}

func _predicate_met(predicate: Dictionary, since_frame: int, principal: String = "") -> bool:
	var player := _body_for(principal)
	for key in predicate:
		var want = predicate[key]
		match String(key):
			"in_world":
				if (player != null) != bool(want):
					return false
			"world_ready":
				if _world_ready() != bool(want):
					return false
			"player_dead":
				var dead: bool = false
				if player != null and "health_component" in player and player.health_component != null:
					var hc = player.health_component
					if hc.has_method("is_dead"):
						dead = bool(hc.is_dead())
				if dead != bool(want):
					return false
			"hp_below":
				if player == null or not "health_component" in player or player.health_component == null:
					return false
				var hc2 = player.health_component
				var hp: int = int(hc2.get_health()) if hc2.has_method("get_health") else 0
				if hp >= int(want):
					return false
			"action_present":
				if not _has_action(String(want), principal):
					return false
			"action_absent":
				if _has_action(String(want), principal):
					return false
			"handle_present":
				if not _has_handle(String(want), principal):
					return false
			"handle_absent":
				if _has_handle(String(want), principal):
					return false
			"text_contains":
				if not _text_contains(String(want), principal):
					return false
			"value_equals":
				if not _value_equals(want, principal):
					return false
			"summary":
				if not _summary_matches(want, principal):
					return false
			"target":
				var tb = _target_block()
				if tb == null or not String(tb.get("name", "")).to_lower().contains(String(want).to_lower()):
					return false
			"event":
				if not _event_since(String(want), since_frame):
					return false
			_:
				return false
	return true

## An unknown key is refused BY NAME (N34): polling a predicate this door
## never evaluates would end in "timeout", which is a lie about what
## happened. Empty dict = every key is known.
func _refuse_unknown(predicate: Variant) -> Dictionary:
	if not (predicate is Dictionary):
		return {"ok": false, "kind": "bad_request", "reason": "predicate must be an object of known keys (this door evaluates: %s)" % ", ".join(SUPPORTED_PREDICATES)}
	var unknown: Array = []
	for key in predicate:
		if not SUPPORTED_PREDICATES.has(String(key)):
			unknown.append(String(key))
	if unknown.is_empty():
		return {}
	return {
		"ok": false,
		"kind": "bad_request",
		"reason": "unknown predicate key(s) %s (this door evaluates: %s)" % [
			", ".join(unknown), ", ".join(SUPPORTED_PREDICATES),
		],
	}

## A handle is present when the rows observe() serves carry it (N34).
func _has_handle(handle: String, principal: String = "") -> bool:
	for a in _actions(principal):
		if String(a.get("id", "")) == handle:
			return true
	return false

## Speech match over the row's name and detail, case-insensitive.
func _text_contains(needle: String, principal: String = "") -> bool:
	var n: String = needle.to_lower()
	for a in _actions(principal):
		if String(a.get("action", "")).to_lower().contains(n) or String(a.get("detail", "")).to_lower().contains(n):
			return true
	return false

## {handle, value}: a settable control reports its current value.
func _value_equals(want: Variant, principal: String = "") -> bool:
	if not (want is Dictionary):
		return false
	var handle: String = String(want.get("handle", ""))
	for a in _actions(principal):
		if String(a.get("id", "")) == handle:
			return a.has("value") and a["value"] == want.get("value")
	return false

## The shallow summary match, over the counts observe() publishes.
func _summary_matches(want: Variant, principal: String = "") -> bool:
	if not (want is Dictionary):
		return false
	var rows := _actions(principal)
	var actionable: int = 0
	var focus: Variant = null
	for a in rows:
		if focus == null and bool(a.get("focused", false)):
			focus = String(a.get("id", ""))
		if not bool(a.get("disabled", false)):
			actionable += 1
	var have: Dictionary = {"nodes": rows.size(), "actionable": actionable, "live": _live_count(), "focus": focus}
	for k in want:
		if not have.has(String(k)) or have[String(k)] != want[k]:
			return false
	return true

func _has_action(substr: String, principal: String = "") -> bool:
	var needle: String = substr.to_lower()
	for a in _actions(principal):
		if String(a["action"]).to_lower().contains(needle):
			return true
	return false

func _event_since(name: String, since_frame: int) -> bool:
	for e in _ring:
		if int(e["frame"]) > since_frame and String(e["event"]) == name:
			return true
	return false

# -- Thread-safe door interface (agent_door.gd runs on its own thread) -----

## Enqueue a request from the transport thread. Returns the request id.
func submit(verb: String, args: Dictionary) -> int:
	_mutex.lock()
	var id: int = _next_id
	_next_id += 1
	_queue.append({"id": id, "verb": verb, "args": args})
	_mutex.unlock()
	return id

## Abandon a request the transport stopped waiting for. The driver keeps
## working it (a wait still resolves on its own frame), but its answer has
## nowhere to go: drop the id so a late reply cannot sit in _responses.
func drop(id: int) -> void:
	_mutex.lock()
	_responses.erase(id)
	_dropped[id] = true
	_mutex.unlock()


## Poll for a response (transport thread). Empty dict = not ready yet.
func poll(id: int) -> Dictionary:
	_mutex.lock()
	var resp: Dictionary = _responses.get(id, {})
	if not resp.is_empty():
		_responses.erase(id)
	_mutex.unlock()
	return resp

func _respond(id: int, resp: Dictionary) -> void:
	_mutex.lock()
	if _dropped.has(id):
		_dropped.erase(id)
	else:
		_responses[id] = resp
	_mutex.unlock()

func _process(_delta: float) -> void:
	# THE RENDER CLOCK, and the only value /health calls `frame`. It must not
	# advance while the tree is paused: a frozen `frame` then means the world is
	# not moving, which is the honest answer, and the pause is named in the
	# payload. The ring cursor is a DIFFERENT clock (see `event_frame`).
	var paused_now: bool = get_tree() != null and get_tree().paused
	if not paused_now:
		_frames += 1
	if not _enabled:
		return
	_drain_queue(paused_now)
	if not paused_now:
		_tick_waits()
		_tick_walks()

func _drain_queue(paused_now: bool = false) -> void:
	_mutex.lock()
	var batch: Array = _queue
	_queue = []
	_mutex.unlock()
	var later: Array = []
	for req in batch:
		var verb: String = String(req["verb"])
		# A paused tree answers LIVENESS and nothing else: an act must not mutate
		# a world the player paused (that is the pre-existing behaviour, kept).
		if paused_now and verb != "ping":
			later.append(req)
			continue
		var args: Dictionary = req["args"]
		match verb:
			"observe":
				_respond(int(req["id"]), observe(String(args.get("principal", ""))))
			"act":
				# The request id rides WITH the act so a verb that answers frames
				# later (walk_to) has somewhere to answer. A verb that parks says
				# so with `__parked`, and this drain leaves the response to it.
				var act_args: Dictionary = args.get("args", {}) if args.get("args", {}) is Dictionary else {}
				_pending_request_id = int(req["id"])
				var answer: Dictionary = act(String(args.get("id", "")), act_args)
				_pending_request_id = -1
				if not bool(answer.get("__parked", false)):
					_respond(int(req["id"]), answer)
			"events":
				_respond(int(req["id"]), events_reply(int(args.get("since", -1))))
			"wait_for":
				# The wire path never enters wait_for(): a wait is parked and ticked.
				# Validate at ACCEPT time, or an unknown key sits out the timeout (N34).
				var refusal: Dictionary = _refuse_unknown(args.get("predicate", {}))
				if not refusal.is_empty():
					_respond(int(req["id"]), refusal)
				else:
					_waits.append({
						"id": int(req["id"]),
						"pred": args.get("predicate", {}),
						"deadline": Time.get_ticks_msec() + int(args.get("timeout_ms", DEFAULT_WAIT_MS)),
						"since": _ring_frame,
						"principal": String(args.get("principal", "")),
					})
			"ping":
				# N16 liveness. `frame` is the RENDER clock, so it moves every frame
				# the world advances; a quiet world no longer reports a frozen frame
				# (the ring cursor only moved when an event fired). `event_frame` is
				# the cursor /events pairs with, and `paused` says whether a still
				# `frame` is a real wedge or a deliberate pause.
				_respond(int(req["id"]), {
					"ok": true,
					"frame": _frames,
					"event_frame": _ring_frame,
					"paused": paused_now,
					"in_world": in_world(),
				})
			"see":
				_respond(int(req["id"]), _verb_see(args))
			"coord":
				_respond(int(req["id"]), _coord(args))
			_:
				_respond(int(req["id"]), {"ok": false, "reason": "unknown verb '%s'" % verb})
	if not later.is_empty():
		_mutex.lock()
		_queue = later + _queue
		_mutex.unlock()

## The coordinator dispatch (multi-agent). Runs on the main thread, same as
## every other verb -- the door thread only ever calls submit()/poll().
func _coord(args: Dictionary) -> Dictionary:
	var c := get_node_or_null("/root/AgentCoordinator")
	if c == null:
		return {"ok": false, "reason": "coordinator unavailable"}
	var op: String = String(args.get("op", ""))
	var handle: String = String(args.get("handle", ""))
	match op:
		"status":
			return c.status()
		"register":
			return c.register(handle, args.get("opts", {}))
		"unregister", "terminate":
			return {"ok": c.unregister(handle)}
		"list":
			return {"ok": true, "agents": c.list_agents()}
		"get":
			return {"ok": true, "agent": c.get_agent(handle)}
		"pause":
			return {"ok": c.pause(handle)}
		"resume":
			return {"ok": c.resume(handle)}
		"delegate":
			return c.delegate(handle, args.get("task", {}))
		"poll":
			return c.poll_work(handle)
		"queue":
			return {"ok": true, "queue": c.queue_of(handle)}
		"approve":
			return c.approve(handle, int(args.get("work_id", 0)), String(args.get("by", "")))
		"reject":
			return c.reject(handle, int(args.get("work_id", 0)), String(args.get("reason", "")), String(args.get("by", "")))
		"parked":
			return {"ok": true, "parked": c.parked_of(handle)}
		"step":
			return c.step()
		"run":
			return c.run_until_idle(int(args.get("max_steps", 256)))
	return {"ok": false, "reason": "unknown coord op '%s'" % op}

func _tick_waits() -> void:
	if _waits.is_empty():
		return
	var remaining: Array = []
	for w in _waits:
		var pred: Dictionary = w["pred"]
		if _predicate_met(pred, int(w["since"]), String(w.get("principal", ""))):
			_respond(int(w["id"]), {"ok": true})
		elif Time.get_ticks_msec() >= int(w["deadline"]):
			_respond(int(w["id"]), {"ok": false, "reason": "timeout", "predicate": pred})
		else:
			remaining.append(w)
	_waits = remaining
