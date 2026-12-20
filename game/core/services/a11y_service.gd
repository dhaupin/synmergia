## A11yService - the Accessibility & Agent-Action layer (prd-accessibility.md)
##
## ONE walking snapshot of every actionable Control, in focus order,
## annotated with the engine's native AccessKit properties
## (accessibility_name / accessibility_description on Godot 4.5+).
## Four consumers, one tree: desktop screen readers (AccessKit), web AT
## (AccessKit's web adapter), agents/probes (snapshot()/dump()), and the
## in-world extension (later rounds; same schema).
##
## Design law (PRD sec 4): NO shadow registry. This class WALKS the live
## scene tree on demand. Annotations live on the Controls themselves --
## a side-car would rot the moment someone adds a button and forgets it.
## No per-frame TREE work, ever: snapshots are on-demand walks. (The only
## per-frame cost is the announcement flush, which is a queue-length check
## plus a float compare until something is actually pending.)
extends Node

## Debounced (0.25s) notice that the actionable set may have changed --
## scene swaps, panels opening/closing, buttons disabling.
signal focusables_changed

## One sentence actually reached the live region. Probes and the agent layer
## listen here instead of scraping the tree for the newest name.
signal announcement_spoken(text: String, politeness: int)

## Announcements are the other half of accessibility (#140): a name is read
## only when the user navigates to it, so a surface that must speak on its own
## carries accessibility_live. Toasts and the combat log do that for their own
## Controls, but the combat log boots hidden and toasts are transient -- so the
## service owns a voice of its own that any system can speak through.
##
## Two nodes, not one: AccessKit fires on a NAME CHANGE, so the same sentence
## twice on one node is silent the second time. Alternating nodes makes every
## line a change -- the incoming node goes live with the new name, the outgoing
## one drops its politeness first, so clearing it announces nothing.
const ANNOUNCE_INTERVAL := 0.4    ## one spoken line per window
const ANNOUNCE_QUEUE_CAP := 8     ## a burst coalesces instead of piling up
const ANNOUNCE_REPEAT_MS := 1500  ## the same sentence this soon is noise

const UIStyles := preload("res://ui/components/ui_styles.gd")

var _announcers: Array[Control] = []
var _announcer_idx: int = 0
var _pending: Array = []
var _announce_cd: float = 0.0
var _last_text: String = ""
var _last_ms: int = 0
var _combat_dealt: int = 0
var _combat_taken: int = 0
var _combat_crit: bool = false

var _dirty: bool = false
var _debounce: float = 0.0
var _tree_conn_made: bool = false

## Instance ids of every node whose SUBTREE holds a Control, a CanvasLayer or a
## PopupMenu (a PopupMenu is a Window, not a Control, and its items are rows
## too). surface_rows() only ever emits for UI, so descending into the world's
## geometry -- 4,400 of the 7,740 nodes in a live globe -- can only find rows
## that are not there, and observe() pays for the descent on every poll (an
## in-page wait_for polls observe() every 25 ms). Marked as UI enters the tree,
## so the check is one dictionary lookup per node.
var _ui_bearing: Dictionary = {}

## --- Visual accessibility (the Accessibility tab's reader) ----------------
##
## The Accessibility tab authored five switches and nothing outside the panel
## read them: `_apply_colorblind_shader()` logged a mode NAME and mounted no
## filter, so "Colorblind Mode" was a dead write that claimed to work (the
## `reduce_motion` defect class). These are the accessibility service's own
## switches, so their reader lives here.
##
## `flash_effects` and `damage_number_scale` are deliberately NOT here: they
## gate combat-feedback widgets, and `DamageNumbers` owns those widgets. One
## owner per switch -- the same split HudLayer has for `show_fps_counter`.
const ColorblindFilterScript = preload("res://core/ui/colorblind_filter.gd")
const A11Y_VISUAL_KEYS := ["colorblind_mode", "colorblind_type", "screen_reader"]
const SCREEN_READER_KEY := "screen_reader"

## Untyped on purpose: the mechanism is reached by duck-typed calls so this
## service still parses against a tree whose global class cache predates the
## filter script.
var _color_filter = null
var _visuals_hooked: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_announcers()
	_hook_account_visuals()
	var tree := get_tree()
	if tree != null:
		if not tree.node_added.is_connected(_on_node_added):
			tree.node_added.connect(_on_node_added)
		_seed_ui_bearing(tree.root)


func _on_node_added(node: Node) -> void:
	if node is Control or node is CanvasLayer or node is PopupMenu:
		_mark_ui_bearing(node)


## Mark a UI node and every ancestor up to the root. The walk always runs to
## the root, even when the node is already marked: a node that is REPARENTED
## under a bare Node3D re-enters the tree (node_added fires), and stopping at
## the already-marked node would leave its new host unmarked -- a pruned
## subtree holding a live row. ~10 dictionary writes, only when UI enters.
## A stale mark (a Control that left the tree) costs a descent that finds
## nothing, never a missing row.
func _mark_ui_bearing(node: Node) -> void:
	var walk := node
	while walk != null:
		_ui_bearing[walk.get_instance_id()] = true
		walk = walk.get_parent()


func _seed_ui_bearing(root_node: Node) -> void:
	if root_node == null:
		return
	for node in root_node.find_children("*", "Control", true, false):
		_mark_ui_bearing(node)
	for node in root_node.find_children("*", "CanvasLayer", true, false):
		_mark_ui_bearing(node)
	for node in root_node.find_children("*", "PopupMenu", true, false):
		_mark_ui_bearing(node)


func _process(delta: float) -> void:
	# PlayerConfig may land AFTER this autoload (autoload order is a load order,
	# not a promise): retry the hook until it resolves rather than keeping the
	# shipped values forever, which is the trap GraphicsService documents.
	if not _visuals_hooked:
		_hook_account_visuals()
	_process_announcements(delta)
	if not _dirty:
		return
	_debounce += delta
	if _debounce >= 0.25:
		_dirty = false
		_debounce = 0.0
		_emit_if_changed()

## Announce AND self-describe: whenever the actionable SET actually
## changes (label signature, not raw node churn -- world-build node
## adds/removes must not spam), emit focusables_changed and dump the
## new set as [A11Y] JSON lines. This is what makes the layer
## "intuitive" for agents: land on any screen, read its actions.
var _last_sig: String = ""

func _emit_if_changed() -> void:
	var snap := snapshot()
	var sig := _snapshot_signature(snap)
	if sig == _last_sig:
		return
	_last_sig = sig
	for entry in snap:
		print("[A11Y] ", JSON.stringify(entry))
	focusables_changed.emit()


## The announcement signature. It MUST fold every field an agent or screen
## reader acts on -- label, disabled state, and value -- not the label alone.
## A control that only becomes ACTIONABLE (a Play button enabling once a
## class is chosen) or whose value changes is a real state change the lane
## has to announce; a label-only signature stayed silent for those, so a
## listener that trusts the [A11Y] stream never learned the button unlocked
## (found by the web journey probe: class selected -> Enter World enabled,
## zero new [A11Y] lines).
static func _snapshot_signature(snap: Array) -> String:
	var parts: Array = []
	for entry in snap:
		parts.append("%s|%s|%s|%s" % [
			String(entry.get("id", "")),
			String(entry.get("action", "")),
			"1" if bool(entry.get("disabled", false)) else "0",
			str(entry.get("value", "")),
		])
	return ",".join(parts)


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and not _tree_conn_made:
		# get_tree() is valid from ENTER_TREE on; connect once, forever.
		get_tree().node_added.connect(_on_tree_mutated)
		get_tree().node_removed.connect(_on_tree_mutated)
		_tree_conn_made = true


func _on_tree_mutated(_node: Node) -> void:
	# Mark only -- do NOT reset the debounce window: services churn
	# nodes every frame (TickService/LOD internals), and a reset-on-
	# mutation debounce starves forever under that churn. Draining at
	# the deadline snapshots whatever the tree looks like THEN; a
	# mutation that lands after a drain re-marks dirty for the next
	# cycle (eventual consistency, ~0.25s late at worst).
	_dirty = true
	_surface_valid = false


## Is this control something an agent or AT user can act on right now?
func _is_actionable(ctrl: Control) -> bool:
	if ctrl == null or not is_instance_valid(ctrl):
		return false
	# Skip the loading overlay family (game-manager's loading canvas):
	# it is chrome around state transitions, not an actionable surface.
	# Skip rule: any control under a CanvasLayer named BootLoadingLayer
	# (GameManager._ensure_boot_loading_overlay's family).
	var ancestor: Node = ctrl
	while ancestor != null:
		if ancestor is CanvasLayer and ancestor.name == "BootLoadingLayer":
			return false
		ancestor = ancestor.get_parent()
	# A live region is an ANNOUNCEMENT, not an action: a toast reads itself and
	# there is nothing to activate, so carrying the sentence it speaks must not
	# turn it into a tab stop. Only a genuinely operable control stays actionable.
	if "accessibility_live" in ctrl and int(ctrl.get("accessibility_live")) != 0:
		return ctrl is BaseButton or ctrl is LineEdit or ctrl is ItemList or ctrl is Slider or ctrl is Tree or ctrl is TabBar
	# R36: an EXPLICITLY ANNOTATED control is actionable regardless of
	# kind (CustomSlot PanelContainers, labeled panels); unannotated
	# non-buttons never are. `is` checks, not is_class(): is_class
	# matches the EXACT class name and would miss HSlider/VSlider under
	# "Slider". CheckBox/OptionButton are BaseButton subclasses.
	if "accessibility_name" in ctrl:
		var annotated = ctrl.get("accessibility_name")
		if annotated != null and String(annotated) != "":
			return true
	return ctrl is BaseButton or ctrl is LineEdit or ctrl is ItemList or ctrl is Slider or ctrl is Tree or ctrl is TabBar


## The one contract. Ordered (focus = tree) list of actionables:
##   path  : node path (controls) or world/<kind>:<id> (entity/target/loot)
##   kind  : engine class or "entity"
##   action: accessibility_name -- the human/agent action label
##   detail: accessibility_description -- the consequence
##   rect  : canvas-space geometry {x,y,w,h} for click-through
##   focused / disabled / visible: current truth
##
## R37 (PRD sec 6): when a local player exists and a world is live,
## entity actions are APPENDED after the UI entries, ordered nearest-
## first, so one snapshot serves the menu AND the world and focus
## order reads as "what is in front of me".
## The tree root this service walks, or null with a NAMED reason.
##
## A `--script` run instantiates the autoloads as children of the root BEFORE
## the SceneTree seats that root, so `get_tree()` answers null (and prints an
## engine error of its own) until the first frame. Round 33 saw the result once
## per script run: `Invalid access to property or key 'root'` from a walk that
## dereferenced the null tree. Every walk now asks here, so the refusal is one
## sentence instead of a null dereference at each site, and `is_inside_tree()`
## keeps the engine's own error out of the log.
var _root_refusal: String = ""


func tree_root() -> Node:
	if not is_inside_tree():
		_note_root_refusal("no scene tree: the surface cannot be walked outside a tree")
		return null
	var tree := get_tree()
	if tree == null or tree.root == null:
		_note_root_refusal("no tree root: the scene tree has not seated its root yet")
		return null
	_root_refusal = ""
	return tree.root


## Why the last walk could not run, BY NAME; "" when it ran. A caller that got
## an empty answer can tell "nothing is here" from "nothing could be walked".
func root_refusal() -> String:
	return _root_refusal


func _note_root_refusal(reason: String) -> void:
	if _root_refusal == reason:
		return
	_root_refusal = reason
	push_warning("A11yService: %s" % reason)


func snapshot(actor: Node = null) -> Array:
	var out: Array = []
	var root := tree_root()
	if root == null:
		return out
	# Paths are /root-relative ("MainMenu/MenuButtons/StartButton"):
	# unambiguous, and always resolvable via root.get_node_or_null --
	# current_scene-relative paths break in script-mode tests and
	# during scene swaps.
	_walk(root, "", out)
	_append_world_entries(out, actor)
	_sync_world_proxies(out)
	return out

## ---- In-world entity actions (PRD sec 6) --------------------------------
## The world is not a second system: InteractionLayer verbs are carried
## into the SAME snapshot schema. Entries are emitted by a bridge (never
## a side-car scan), sorted by screen distance from the cursor/center.
## Focus order in-world = proximity, so TAB cycles world targets the way
## it cycles menu buttons.

## The documented fallback reach, used only when no authored record resolves.
const DEFAULT_WORLD_RADIUS := 40.0
## A per-process override: a body may hear further or shorter than the record
## says (a scoped sense, a probe, a shard with its own sensor budget).
var _world_radius_override: float = 0.0
var _world_sig: String = ""

## ---- Native world exposure (AccessKit) -----------------------------------
## A screen reader can only traverse Controls: this engine gives Node3D no
## accessibility surface at all (Control carries accessibility_name,
## accessibility_description, accessibility_live and the relation properties;
## Node3D carries none), so a world action that exists only as agent JSON is
## invisible to assistive technology.
##
## Every world entry therefore also gets a transparent Button proxy in a
## dedicated layer, named and described exactly like the entry and placed over
## its screen rect so focus order follows proximity. The proxy is NOT a second
## verb: pressing it calls the same activate_by_id() a pointer or the agent door
## uses, so the native tree, the keyboard and the door act through one path.
const WORLD_PROXY_LAYER := "WorldA11yLayer"
var _proxy_layer: CanvasLayer = null
var _proxy_root: Control = null
var _proxies: Dictionary = {}   # world entry id -> Button proxy
var _proxy_sig: String = ""

func _ensure_proxy_layer() -> void:
	if _proxy_layer != null and is_instance_valid(_proxy_layer) and _proxy_layer.is_inside_tree():
		return
	var root := tree_root()
	if root == null:
		return
	_proxy_layer = CanvasLayer.new()
	_proxy_layer.name = WORLD_PROXY_LAYER
	_proxy_layer.layer = 1
	root.add_child(_proxy_layer)
	_proxy_root = Control.new()
	_proxy_root.name = "WorldA11yProxies"
	_proxy_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_proxy_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_proxy_layer.add_child(_proxy_root)


## How far the world lane reaches: ONE number shared by the agent snapshot and
## the native proxies, authored in data/balance/a11y_exposure.tres. Both lanes
## read it here so a screen reader and an agent never see different worlds.
##
## A missing/malformed record falls back to DEFAULT_WORLD_RADIUS; the value is
## clamped to the record's own bounds so a units typo cannot walk a zone.
func world_radius() -> float:
	if _world_radius_override > 0.0:
		return _world_radius_override
	var ds = get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_a11y_exposure"):
		var record = ds.get_a11y_exposure()
		if record != null:
			return clampf(float(record.world_radius), 1.0, A11yExposureData.MAX_RADIUS)
	return DEFAULT_WORLD_RADIUS


## How many nearest bodies the lane signs when nothing is inside the reach.
func fallback_count() -> int:
	var ds = get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_a11y_exposure"):
		var record = ds.get_a11y_exposure()
		if record != null:
			return int(record.fallback_count)
	return 0


## How far the signpost may look. Always >= world_radius() in a valid record.
func fallback_radius() -> float:
	var ds = get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_a11y_exposure"):
		var record = ds.get_a11y_exposure()
		if record != null:
			return maxf(float(record.fallback_radius), world_radius())
	return world_radius()


## Widen or narrow this process's reach. Returns false (and changes nothing)
## when the value is outside the authored bounds -- a refused override must not
## silently become the new reach.
func set_world_radius(radius: float) -> bool:
	if not is_finite(radius) or radius < 1.0 or radius > A11yExposureData.MAX_RADIUS:
		return false
	_world_radius_override = radius
	_world_sig = ""
	_proxy_sig = ""
	return true


## Drop the override and go back to the authored reach.
func clear_world_radius() -> void:
	_world_radius_override = 0.0
	_world_sig = ""
	_proxy_sig = ""


## How many world proxies the native tree currently carries. The driver's
## observe() summary reports this so a client can tell a screen-reader-visible
## world from a silent one.
func world_proxy_count() -> int:
	return _proxies.size()


## The proxy for one world handle, or null. Read-only accessor for probes and
## for a client that wants to name the native node it will focus.
func world_proxy_for(entry_id: String) -> Control:
	var proxy = _proxies.get(entry_id, null)
	if proxy != null and is_instance_valid(proxy):
		return proxy
	return null


## Mirror the world entries into native Controls. Rebuilds only when the set or
## its labels/positions changed; queue_free is deferred, so a proxy can never
## be destroyed inside its own pressed signal.
func _sync_world_proxies(entries: Array) -> void:
	var has_world := false
	for e in entries:
		if _is_world_entry(e):
			has_world = true
			break
	# A menu with no world in front of it gets no layer and no proxies.
	if not has_world and _proxies.is_empty():
		return
	_ensure_proxy_layer()
	if _proxy_root == null or not is_instance_valid(_proxy_root):
		return
	var parts: Array = []
	for e in entries:
		if not _is_world_entry(e):
			continue
		var rect: Dictionary = e.get("rect", {})
		parts.append("%s|%s|%.0f,%.0f,%.0f,%.0f" % [
			String(e.get("id", "")), String(e.get("action", "")),
			float(rect.get("x", 0.0)), float(rect.get("y", 0.0)),
			float(rect.get("w", 0.0)), float(rect.get("h", 0.0))])
	var sig := ",".join(parts)
	if sig == _proxy_sig:
		return
	_proxy_sig = sig

	var wanted: Dictionary = {}
	for e in entries:
		if _is_world_entry(e):
			wanted[String(e.get("id", ""))] = e
	for id in _proxies.keys():
		if wanted.has(id):
			continue
		var stale: Control = _proxies[id]
		_proxies.erase(id)
		if is_instance_valid(stale):
			stale.queue_free()

	for e in entries:
		if not _is_world_entry(e):
			continue
		var eid := String(e.get("id", ""))
		var proxy: Button = _proxies.get(eid, null)
		if proxy == null or not is_instance_valid(proxy):
			proxy = Button.new()
			proxy.name = "WorldProxy_" + eid.replace("world/", "").replace(":", "_").replace("/", "_")
			proxy.flat = true
			proxy.focus_mode = Control.FOCUS_ALL
			proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
			# Drawn nowhere: the world is drawn by the 3D layer. The control stays
			# visible (and therefore in the accessibility tree) at zero alpha.
			proxy.modulate = Color(1.0, 1.0, 1.0, 0.0)
			proxy.pressed.connect(_on_world_proxy_pressed.bind(eid))
			_proxy_root.add_child(proxy)
			_proxies[eid] = proxy
		proxy.accessibility_name = String(e.get("action", ""))
		proxy.accessibility_description = String(e.get("detail", ""))
		var rect: Dictionary = e.get("rect", {})
		proxy.position = Vector2(float(rect.get("x", 0.0)), float(rect.get("y", 0.0)))
		proxy.size = Vector2(maxf(float(rect.get("w", 1.0)), 1.0), maxf(float(rect.get("h", 1.0)), 1.0))
		proxy.show()


func _is_world_entry(entry: Dictionary) -> bool:
	var kind := String(entry.get("kind", ""))
	return (kind == "entity" or kind == "target" or kind == "loot") and String(entry.get("id", "")) != ""


func _on_world_proxy_pressed(entry_id: String) -> void:
	activate_by_id(entry_id)

func _local_player() -> Node:
	var pm = get_node_or_null("/root/PlayerManager")
	if pm != null and "local_player" in pm and pm.local_player != null and is_instance_valid(pm.local_player):
		return pm.local_player
	return null

## The body a snapshot is for. A principal/agent body is passed in by the
## driver; the human's own body is the fallback (and the only seat in a
## single-player process).
func _actor_player(actor: Node = null) -> Node:
	if actor != null and is_instance_valid(actor) and actor.is_inside_tree():
		return actor
	return _local_player()

func _camera(player: Node = null) -> Camera3D:
	if player == null:
		player = _local_player()
	if player != null and "camera_pivot" in player:
		var pivot = player.camera_pivot
		if pivot != null and pivot.get_child_count() > 0:
			var cam = pivot.get_child(0)
			if cam is Camera3D:
				return cam
	var vp := get_viewport()
	if vp != null:
		return vp.get_camera_3d()
	return null

## One screen rect per world entity via camera projection (controls
## and entities end up in the same screen space).
func _entity_rect(cam: Camera3D, entity: Node, dist: float = -1.0) -> Dictionary:
	return _world_rect(cam, entity.global_position, dist)

func _world_rect(cam: Camera3D, world_pos: Vector3, dist: float = -1.0) -> Dictionary:
	var vp := get_viewport()
	if vp == null:
		return {"x": 0, "y": 0, "w": 0, "h": 0}
	var size: Vector2 = Vector2(56, 56)
	if cam != null and cam.is_inside_tree() and cam.is_current():
		var screen: Vector2 = cam.unproject_position(world_pos)
		var x: float = clampf(screen.x - size.x * 0.5, 0, vp.get_visible_rect().size.x)
		var y: float = clampf(screen.y - size.y * 0.5, 0, vp.get_visible_rect().size.y)
		return {"x": x, "y": y, "w": size.x, "h": size.y}
	# Camera-less fallback (script mode / boot edge): a centered rect
	# scaled by distance keeps the entry clickable and the ordering
	# meaningful until a camera exists. Real gameplay always has one.
	var _vp_size: Vector2 = vp.get_visible_rect().size
	var reach: float = maxf(world_radius(), 1.0)
	var strength: float = clampf(1.0 - (dist if dist > 0 else reach) / reach, 0.3, 1.0)
	var cx: float = _vp_size.x * 0.5
	var cy: float = _vp_size.y * 0.62
	return {"x": cx - size.x * 0.5 * strength, "y": cy - size.y * 0.5 * strength, "w": size.x * strength, "h": size.y * strength}

## The verb: what an agent or player WANTS to do with this thing.
func _entity_verb(entity: Node) -> String:
	# NPC=4, ENEMY=2 (Entity.EntityType values).
	var etype: int = int(entity.entity_type) if "entity_type" in entity else 0
	if "npc_data" in entity and entity.npc_data != null:
		return "Talk"
	if etype == 2:
		return "Attack"
	return "Inspect"

## Human label for a TargetingManager action id. The action id is the
## machine key; the label is what a screen reader or agent planner reads.
func _target_action_label(action_id: String) -> String:
	match action_id:
		"loot": return "Loot"
		"enter": return "Enter"
		# A bout stone's one verb is the queue (schema `bout_stone`). Without
		# this line the row would read "Queue_bout <stone>" -- the schema id,
		# not words. The stone used to publish `enter`, so the row said
		# "Enter Bout Stone" while the act queued the body.
		"queue_bout": return "Queue for"
		"leave_bout_queue": return "Leave"
		"view_gate": return "View gate at"
		"use": return "Use"
		"talk": return "Talk"
		"whisper": return "Whisper"
		"trade": return "Trade"
		"invite_party": return "Invite to party"
		"invite_guild": return "Invite to guild"
		"add_friend": return "Add friend"
		"ignore": return "Ignore"
		"report": return "Report"
		"resurrect": return "Resurrect"
		"inspect": return "Inspect"
	return action_id.capitalize()

## Every TargetingManager targetable near the actor: loot drops, gateways,
## ankhs, dwellings, and any future schema. EntityService supplies the three
## live families above; this adds the static/registered world verbs that used
## to be invisible to the snapshot.
func _append_targetables(entries: Array, player: Node, cam: Camera3D, origin: Vector3, seen: Dictionary, radius: float = -1.0, beyond: bool = false) -> void:
	var tm = get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_targets_in_radius"):
		return
	var reach: float = world_radius() if radius < 0.0 else radius
	var ids: Array = tm.get_targets_in_radius(origin, reach)
	for raw_id in ids:
		var eid := String(raw_id)
		if seen.has(eid):
			continue
		var data: Dictionary = tm.get_targetable(eid) if tm.has_method("get_targetable") else {}
		if data.is_empty():
			continue
		var node = data.get("node", null)
		# A targetable with NO body is legitimate (a loot drop carries a
		# position only). One whose body has been FREED is not a target at all --
		# and in 4.7.2 an `is` test or property read on a freed instance raises
		# instead of answering false, so it would re-raise on every listing pass.
		# `node == null` is TRUE for a freed instance, so test typeof, not null.
		if typeof(node) == TYPE_OBJECT and not is_instance_valid(node):
			continue
		if node == player:
			continue
		var pos: Vector3 = node.global_position if node is Node3D else data.get("position", origin)
		var dist: float = origin.distance_to(pos)
		# A dead enemy is a corpse, not an Attack target. Its loot drop is a
		# separate targetable; do not surface the corpse as an attack handle.
		if node is Node and "entity_type" in node and int(node.entity_type) == 2 and "is_dead" in node:
			var dead: bool = bool(node.is_dead()) if node.has_method("is_dead") else bool(node.get("is_dead"))
			if dead:
				continue
		var actions: Array = tm.get_available_actions_for(eid) if tm.has_method("get_available_actions_for") else []
		var action_id: String = String(actions[0]) if actions.size() > 0 else "inspect"
		var schema_id := String(data.get("schema_id", ""))
		var name := String(data.get("name", eid))
		var kind := "target"
		if schema_id == "loot":
			kind = "loot"
		elif node is Node and "entity_type" in node:
			kind = "entity"
		entries.append({
			"id": "world:%s" % eid,
			"path": "world/%s:%s" % [kind, eid],
			"kind": kind,
			"action": "%s %s" % [_target_action_label(action_id), name],
			"detail": _dist_detail(dist, beyond),
			"beyond_reach": beyond,
			"rect": _world_rect(cam, pos, dist),
			"focused": false,
			"disabled": beyond,
			"verbs": ["activate"],
			"target_action": action_id,
			"schema_id": schema_id,
			"actions": actions,
			"_dist": dist,
		})
		seen[eid] = true

## GroundLootService drops are world objects, not EntityService nodes. They
## still need a stable handle so an agent can loot without pixel aim.
func _append_ground_loot(entries: Array, _player: Node, cam: Camera3D, origin: Vector3, seen: Dictionary, radius: float = -1.0, beyond: bool = false) -> void:
	var loot = get_node_or_null("/root/GroundLootService")
	if loot == null or not loot.has_method("get_drops_in_radius"):
		return
	var reach: float = world_radius() if radius < 0.0 else radius
	var drops: Array = loot.get_drops_in_radius(origin, reach)
	for drop in drops:
		if not (drop is Dictionary):
			continue
		var eid := String(drop.get("id", ""))
		if eid == "" or seen.has(eid):
			continue
		entries.append(_loot_row(eid, drop, origin, cam, beyond))
		seen[eid] = true

## ONE loot row: the listing pass and the by-id act must publish the same
## handle, or a row the snapshot showed answers "gone" when it is pressed.
## The id is the DROP id -- a ground drop is a GroundLootService record, not an
## entity and not a targetable, so its pickups live in the id's own namespace.
func _loot_row(eid: String, drop: Dictionary, origin: Vector3, cam: Camera3D, beyond: bool = false) -> Dictionary:
	var pos: Vector3 = drop.get("position", origin)
	var dist: float = origin.distance_to(pos)
	var items: Array = drop.get("items", [])
	var label := "Loot"
	if items.size() > 0:
		label = "Loot %d item%s" % [items.size(), "" if items.size() == 1 else "s"]
	return {
		"id": "world:%s" % eid,
		"path": "world/loot:%s" % eid,
		"kind": "loot",
		"action": label,
		"detail": _dist_detail(dist, beyond),
		"beyond_reach": beyond,
		"rect": _world_rect(cam, pos, dist),
		"focused": false,
		"disabled": beyond,
		"verbs": ["activate"],
		"target_action": "loot",
		"schema_id": "loot",
		"actions": ["loot"],
		"_dist": dist,
	}

## The live drop a raw id names, or {} when no such drop is on the ground.
## The by-id doors ask THIS before they hand an id to `try_pickup`: a wrong id
## used to reach the pickup with no drop name, and an empty name means "take
## the nearest drop" -- so a stale handle looted a neighbour and said it
## worked. A miss is now a miss.
func _live_loot_drop(eid: String) -> Dictionary:
	if eid == "":
		return {}
	var loot = get_node_or_null("/root/GroundLootService")
	if loot == null or not loot.has_method("get_drop"):
		return {}
	var drop = loot.get_drop(eid)
	if drop is Dictionary:
		return drop
	return {}

## The point the world lane measures from. The actor is usually a 3D body, but
## the driver may hand the seat itself (a HUD Control, a 2D marker); reading
## `global_position` straight into a Vector3 threw on those, and the throw took
## the WHOLE world half of the snapshot with it -- the actor heard nothing
## rather than hearing the world from a coarse origin.
func _actor_origin(player: Node) -> Vector3:
	if player is Node3D:
		return (player as Node3D).global_position
	if player is Node2D:
		var flat := (player as Node2D).global_position
		return Vector3(flat.x, 0.0, flat.y)
	if player is Control:
		var seat := (player as Control).global_position
		return Vector3(seat.x, 0.0, seat.y)
	return Vector3.ZERO


func _append_world_entries(out: Array, actor: Node = null) -> void:
	var player := _actor_player(actor)
	if player == null:
		_world_sig = ""
		return
	# Camera may legitimately be null mid-swap / in script mode: the
	# distance-scaled fallback rect keeps the bridge alive (real
	# gameplay always has one, and the fallback center sits below the
	# crosshair where world actions belong).
	var cam := _camera(player)
	var origin := _actor_origin(player)
	var entries: Array = []
	var seen: Dictionary = {}
	_collect_entities(entries, seen, player, cam, origin, world_radius(), false)
	_append_targetables(entries, player, cam, origin, seen, world_radius(), false)
	_append_ground_loot(entries, player, cam, origin, seen, world_radius(), false)
	# Sign, not silence: with nothing inside the reach the lane announces the
	# NEAREST few rather than handing a screen reader a void -- and says plainly
	# that they are out of reach, so nobody plans a swing they cannot land.
	if entries.is_empty():
		_append_nearest_fallback(entries, player, cam, origin)
	entries.sort_custom(func(a, b): return float(a["_dist"]) < float(b["_dist"]))
	for e in entries:
		e.erase("_dist")
		out.append(e)
	# Announce world actions when their SET changes (same signature law
	# as the UI announcements). Fold disabled too -- an entity that becomes
	# actionable is a real change. NOT `detail`: it carries live distance
	# ("12m away"), so folding it would re-announce every frame the player
	# moves.
	var parts: Array = []
	for e in entries:
		parts.append("%s|%s|%s|%s" % [
			String(e["id"]),
			String(e["action"]),
			"1" if bool(e.get("disabled", false)) else "0",
			"b" if bool(e.get("beyond_reach", false)) else "-",
		])
	var sig := ",".join(parts)
	if sig != _world_sig:
		_world_sig = sig
		for e in entries:
			print("[A11Y] ", JSON.stringify(e))


## One entity pass at a given radius. Family codes from Entity.EntityType
## (entity.gd): ENEMY=2, NPC=4, PLAYER=1. Enemies first (combat is the urgent
## verb), then NPCs, then players. `beyond` marks entries outside the authored
## reach; only the fallback pass sets it.
func _collect_entities(entries: Array, seen: Dictionary, player: Node, cam: Camera3D, origin: Vector3, radius: float, beyond: bool) -> void:
	var es = get_node_or_null("/root/EntityService")
	for family in [2, 4, 1]:
		if es == null or not es.has_method("get_entities_in_radius"):
			return
		var found: Array = es.get_entities_in_radius(origin, radius, family)
		for entity in found:
			if entity == null or not is_instance_valid(entity):
				continue
			if entity == player:
				continue
			# `is_dead` is a property on Entity but a method on PlayerBase.
			# Call the method when present; otherwise read the property.
			# Never hand a Callable to bool() (the old bug).
			if "is_dead" in entity:
				var _dead: bool = bool(entity.is_dead()) if entity.has_method("is_dead") else bool(entity.get("is_dead"))
				if _dead:
					continue
			var label: String = str(entity.display_name) if "display_name" in entity else str(entity.entity_id)
			var dist: float = origin.distance_to(entity.global_position)
			var verb: String = _entity_verb(entity)
			var detail := _dist_detail(dist, beyond)
			if "level" in entity and int(entity.level) > 0:
				detail += ", level %d" % int(entity.level)
			var eid := String(entity.entity_id)
			seen[eid] = true
			entries.append({
				"id": "world:%s" % eid,
				"path": "world/entity:%s" % eid,
				"kind": "entity",
				"action": "%s %s" % [verb, label],
				"detail": detail,
				"rect": _entity_rect(cam, entity, dist),
				"focused": false,
				"disabled": beyond,
				"verbs": ["activate"],
				"beyond_reach": beyond,
				"_dist": dist,
			})


## Nearest-few pass: bounded by the authored fallback reach and capped by the
## authored count, so a blind lane gets a signpost rather than a zone scan.
func _append_nearest_fallback(entries: Array, player: Node, cam: Camera3D, origin: Vector3) -> void:
	var cap := fallback_count()
	var wide := fallback_radius()
	if cap <= 0 or wide <= world_radius():
		return
	var seen: Dictionary = {}
	_collect_entities(entries, seen, player, cam, origin, wide, true)
	_append_targetables(entries, player, cam, origin, seen, wide, true)
	_append_ground_loot(entries, player, cam, origin, seen, wide, true)
	entries.sort_custom(func(a, b): return float(a["_dist"]) < float(b["_dist"]))
	while entries.size() > cap:
		entries.pop_back()


## The one place a distance becomes words. An entry outside the reach says so --
## the lane never implies a verb it cannot land.
func _dist_detail(dist: float, beyond: bool) -> String:
	if beyond:
		return "%.0fm away, beyond reach" % dist
	return "%.0fm away" % dist


func _walk(node: Node, base_path: String, out: Array) -> void:
	# The native world-proxy layer is an OUTPUT of the snapshot, never an input:
	# walking it would re-announce every world action as a ui: control.
	if node is CanvasLayer and String(node.name) == WORLD_PROXY_LAYER:
		return
	# Chrome for the developer, never a control a player acts on.
	if node is CanvasLayer and String(node.name) == "DebugOverlay":
		return
	if node is Control:
		var ctrl := node as Control
		if _is_actionable(ctrl) and ctrl.is_visible_in_tree():
			var rel: String = _rel_path(ctrl, base_path)
			out.append(_control_entry(ctrl, rel))
			_append_row_handles(ctrl, rel, out)
	# A PopupMenu is a Window, not a Control: it never enters the Control walk
	# above, yet its items are choices an agent still has to be able to pick.
	if node is PopupMenu and (node as PopupMenu).visible:
		_append_popup_rows(node as PopupMenu, _rel_path(node, base_path), out)
	for child in node.get_children():
		_walk(child, base_path, out)


## One actionable control as a snapshot entry. Shared by the tab-order walk
## and the surface walk so the two can never describe the same control twice
## in two shapes.
func _control_entry(ctrl: Control, rel: String) -> Dictionary:
	var entry := {
		# `id` is the STABLE agent handle (never an index or rect):
		# ui:<root-relative-path>. Agents act by id; the rect stays for
		# human/pointer consumers only.
		"id": "ui:" + rel,
		"path": rel,
		"kind": ctrl.get_class().to_lower(),
		"action": _action_label(ctrl),
		"detail": _detail_label(ctrl),
		"rect": _rect_dict(ctrl),
		"focused": ctrl.has_focus(),
		"disabled": ctrl.is_disabled() if ctrl is BaseButton else false,
		# The verbs this handle accepts, published so a client never guesses
		# one from the class name -- and so the wire can REFUSE a verb the
		# control cannot satisfy instead of folding it into activation.
		"verbs": _control_verbs(ctrl),
	}
	var value = _control_value(ctrl)
	if value != null:
		entry["value"] = value
	return entry


## ---- The whole surface as rows (gamestruct SPEC N32) ----------------------
## snapshot() is the TAB ORDER: only what a user can act on. A screen reader
## reads more than the focusables -- the static labels, the health bar, the
## toast that announces itself -- so the surface is a second walk over the
## same tree that keeps those too, as flat rows a gamestruct fold
## (`buildSurface({ rows, roleMap })`) turns into one tree. The tab order is
## untouched: focus_next/activate/the [A11Y] dump all still read snapshot().
##
## An actionable or item row is { id, kind, role, name, description,
## disabled, focused, actions, value?, min?, max?, selected?, parent?, meta? }.
## A static row is { id, kind, role, name, actions: [], description?, value?,
## min?, max?, live?, meta? }: N32 treats description and disabled as optional
## (absent reads as "" and false) and never reads focused, and a label is
## never disabled or focused, so the defaults are left off. Every row carries an
## explicit `role`, so no role table can drop an operable control out of the
## focus order (an annotated PanelContainer slot is a button, not a group) or
## make a label operable:
##   - an actionable carries the verbs the door really serves: `set_value` for
##     a text field, slider or spin box, `activate` for everything else. A live
##     actionable keeps its role and reports its politeness in `meta.live`
##     (a row-level `live` would demote it to a status).
##   - a list/option/tab/tree/popup item names its container in `parent`: its
##     `#` handle has no path segment of its own to fold by.
##   - a static row has `actions: []`. A live region is `status` (polite) or
##     `alert` (assertive) with `live: true`; a progress bar is `progressbar`
##     (annotated or not -- a display bar takes no value write).
## Static text is skipped only when a screen reader already hears it: empty,
## or already spoken by an actionable or live ancestor's name (a Label inside
## a Button, a toast's title under its live panel) -- the same words, or a run
## of whole words of 3+ characters with a letter, never a bare "E" or "2"
## that happens to occur inside "Cast Fireball" or "Potion x12". A static name
## is capped at SURFACE_NAME_CAP characters (a chat history is not one
## sentence): a single-line Label keeps its HEAD, a RichTextLabel or any
## multi-line text keeps its TAIL (the newest chat line is at the bottom).
## A row whose path crosses an auto-named (`@`) node is KEPT --
## most runtime UI lives under unnamed containers -- but its handle changes
## every run, so it carries `meta.unstableHandle: true`.
## UI rows only: the world entries are projected per actor, so the driver
## appends its own actor's world rows (AgentDriver.observe()).
const SURFACE_NAME_CAP := 240

## Non-ASCII punctuation a word never contains: curly quotes (U+2018/2019,
## U+201C/201D), dashes (U+2013/2014), the ellipsis (U+2026) and the
## no-break space (U+00A0). Every other non-ASCII character is a letter, so a
## name in another script still tokenizes. Code points keep this file ASCII.
const SURFACE_WORD_SEPARATORS := {
	0x2018: true, 0x2019: true, 0x201C: true, 0x201D: true,
	0x2013: true, 0x2014: true, 0x2026: true, 0x00A0: true,
}

## Sub-item kinds (see _append_row_handles) -> the role of one choice.
## gamestruct has no tree-item role, so a Tree row is a list item.
const SURFACE_ITEM_ROLES := {
	"itemlist_item": "listitem",
	"option_item": "option",
	"tab_item": "tab",
	"tree_item": "listitem",
	"popup_item": "menuitem",
}


## The last walked surface, valid until the tree mutates. observe() polls this
## at 25 ms in an in-page wait_for, and the walk is 54 us on a live globe; the
## mutation hook already marks `_dirty` for the snapshot, so the same edge
## invalidates this cache. A caller gets a deep copy so mutating a row can
## never poison the cache.
var _surface_cache: Array = []
var _surface_valid: bool = false
var _surface_frame: int = -1


func surface_rows() -> Array:
	# A `visible` flip fires no tree signal, so a mutation-only key would serve
	# a stale row after a host is shown (the surface_rows test's own leg). A
	# one-frame window is exact: a repeated poll inside the same frame reuses
	# the walk, and the next frame re-reads whatever changed.
	if _surface_valid and _surface_frame == Engine.get_process_frames():
		return _surface_cache.duplicate(true)
	var out: Array = []
	var root := tree_root()
	if root == null:
		return out
	_walk_surface(root, "", out, [])
	_surface_cache = out
	_surface_valid = true
	_surface_frame = Engine.get_process_frames()
	return out.duplicate(true)


## `voiced` is the word lists (_words) of the actionable/live ancestors'
## names: text a screen reader already hears when it reaches them.
func _walk_surface(node: Node, base_path: String, out: Array, voiced: Array) -> void:
	# Nothing below a node that holds no UI can become a row. The world's geometry
	# is most of the tree; the empty check keeps the walk whole when the marks were
	# never seeded (a service built outside a tree).
	if not _ui_bearing.is_empty() and not _ui_bearing.has(node.get_instance_id()):
		return
	# A hidden Control or CanvasLayer hides its WHOLE subtree: is_visible_in_tree()
	# is false for every descendant, so descending can only find rows that are
	# already disqualified. A hidden menu was 1,860 of the 3,156 controls a live
	# globe holds -- walked on every observe(), which an in-page wait_for polls
	# at 25 ms.
	if node is Control and not (node as Control).visible:
		return
	if node is CanvasLayer and not (node as CanvasLayer).visible:
		return
	if node is CanvasLayer and String(node.name) == WORLD_PROXY_LAYER:
		return
	# The loading overlay is chrome around a transition, never surface.
	if node is CanvasLayer and String(node.name) == "BootLoadingLayer":
		return
	# The debug overlay is chrome for the developer -- pointer state and a state
	# label -- never part of the surface a player is working in.
	if node is CanvasLayer and String(node.name) == "DebugOverlay":
		return
	var child_voiced: Array = voiced
	if node is Control:
		var ctrl := node as Control
		if ctrl.is_visible_in_tree():
			var rel: String = _rel_path(ctrl, base_path)
			var speaks := ""
			if ctrl is ProgressBar or ctrl is TextureProgressBar:
				out.append(_bar_row(ctrl, rel))
			elif _is_actionable(ctrl):
				var row := _actionable_row(ctrl, rel)
				out.append(row)
				speaks = String(row["name"])
				var subs: Array = []
				_append_row_handles(ctrl, rel, subs)
				for e in subs:
					out.append(_item_row(e, "ui:" + rel))
			else:
				var row := _static_row(ctrl, rel, voiced)
				if not row.is_empty():
					out.append(row)
				# The row's (capped) name: an empty row is either silent or
				# already covered by an ancestor's words.
				if _live_politeness(ctrl) != 0:
					speaks = String(row.get("name", ""))
			if speaks.strip_edges() != "":
				child_voiced = voiced.duplicate()
				child_voiced.append(_words(speaks))
	if node is PopupMenu and (node as PopupMenu).visible:
		var rel_menu: String = _rel_path(node, base_path)
		var items: Array = []
		_append_popup_rows(node as PopupMenu, rel_menu, items)
		for e in items:
			out.append(_item_row(e, "ui:" + rel_menu))
	for child in node.get_children():
		_walk_surface(child, base_path, out, child_voiced)


func _live_politeness(ctrl: Control) -> int:
	if "accessibility_live" in ctrl:
		return int(ctrl.get("accessibility_live"))
	return 0


## The role of one actionable control. Anything operable that is not one of
## the engine's own widgets (an annotated PanelContainer slot, a TextureRect
## card) is a button: activation is what the door does with it.
func _actionable_role(ctrl: Control) -> String:
	if ctrl is CheckBox or ctrl is CheckButton:
		return "checkbox"
	if ctrl is OptionButton:
		return "combobox"
	if ctrl is BaseButton:
		return "button"
	if ctrl is LineEdit or ctrl is TextEdit:
		return "textbox"
	if ctrl is Slider or ctrl is SpinBox:
		return "slider"
	if ctrl is ItemList:
		return "list"
	if ctrl is Tree:
		return "table"
	if ctrl is TabBar:
		return "tablist"
	return "button"


## The verbs the door serves for one actionable control: a value write for the
## classes set_control_value() writes AND that take one from a user (not a
## display bar or a scroll bar), activation for the rest, and `scroll` for any
## control that lives inside a scrollable body.
##
## WHY a row carries `scroll`: a mouse player turns the wheel and a touch player
## drags, and BOTH move the same ScrollContainer. A rig has neither, so a list
## taller than its viewport was a wall: the equipment tab showed 9 of 16 rows
## and the TABLET was unreadable on the wire. The verb is published rather than
## assumed, so the driver can refuse it by name on a control that has no
## scrollable body around it.
func _control_verbs(ctrl: Control) -> Array:
	var verbs: Array = ["activate"]
	if ctrl is LineEdit or ctrl is TextEdit or ctrl is Slider or ctrl is SpinBox:
		verbs = ["set_value"]
	if scroll_box_for(ctrl) != null:
		verbs.append("scroll")
	return verbs


## The scrollable body around a control (itself included), or null. ONE read of
## the ancestry: `_control_verbs` publishes from it and `scroll_control` moves
## through it, so a control can never advertise a scroll the driver cannot find.
func scroll_box_for(ctrl: Control) -> ScrollContainer:
	var node: Node = ctrl
	while node != null:
		if node is ScrollContainer:
			return node as ScrollContainer
		node = node.get_parent()
	return null


## Where a scroll body can go: the largest value `scroll_vertical` accepts. The
## SETTER owns the clamp, so ask it instead of deriving content.size - view.size
## (a second opinion about layout, and the one that drifted when a panel
## changed). Restored to the caller's position, so a read is not a move.
func scroll_max(box: ScrollContainer) -> int:
	var at: int = box.scroll_vertical
	box.scroll_vertical = 1 << 30
	var top: int = box.scroll_vertical
	box.scroll_vertical = at
	return top


## Move one scroll body the way the wheel and the drag do, by a control's
## root-relative path. `value` is the caller's words:
##   {"notches": 3}   -> three of the control's own heights (a row pitch)
##   {"to": "end"}    -> the end; {"to": "start"} -> the top
##   {"fraction": 0.5} -> half way down the travel
## The reply CARRIES where it landed (scroll_vertical, max, at_end, moved),
## because "it was already at the end" and "the verb did nothing" are different
## answers and a silent no-op is the failure this project keeps paying for.
func scroll_control(rel_path: String, value) -> Dictionary:
	var node := _resolve(rel_path)
	if node == null:
		return {"ok": false, "reason": "no control at '%s'" % rel_path}
	if not (node is Control):
		return {"ok": false, "reason": "'%s' is not a control" % rel_path}
	var ctrl := node as Control
	var box := scroll_box_for(ctrl)
	if box == null:
		return {"ok": false, "reason": "'%s' has no scrollable body around it" % rel_path}
	var arg: Dictionary = value if value is Dictionary else {}
	var before: int = box.scroll_vertical
	var max_at: int = scroll_max(box)
	var step: int = scroll_step(ctrl, box)
	if arg.has("to"):
		var where: String = String(arg["to"]).to_lower()
		if where == "end":
			box.scroll_vertical = max_at
		elif where == "start" or where == "top":
			box.scroll_vertical = 0
		else:
			return {"ok": false, "reason": "unknown scroll word 'to:%s' (use: end, start)" % where}
	elif arg.has("fraction"):
		var frac: float = clampf(float(arg["fraction"]), 0.0, 1.0)
		box.scroll_vertical = int(round(max_at * frac))
	elif arg.has("notches"):
		var notches: int = int(arg["notches"])
		if notches == 0:
			return {"ok": false, "reason": "scroll needs a non-zero 'notches' (0 would move nothing)"}
		box.scroll_vertical = before + notches * step
	else:
		return {"ok": false, "reason": "scroll needs 'notches', 'to' or 'fraction' (nothing moved)"}
	var after: int = box.scroll_vertical
	return {
		"ok": true,
		"reason": "",
		"scroll_vertical": after,
		"max": max_at,
		"at_end": after >= max_at,
		"moved": after - before,
		# What ONE notch means HERE, so a rig can say "moved two rows" from
		# the answer instead of assuming a pitch it cannot see.
		"step": step,
	}


## What one `notches` unit means, in pixels, for a control in a body:
##   1. the pitch its siblings are drawn at (a VBox row, a grid row);
##   2. else the control's own height;
##   3. else a fifth of the viewport (what one Godot wheel notch moves).
## The order matters: the viewport fraction was tried FIRST and won on the
## live equipment list (86 px against a 48 px row), so two notches moved a
## row and a half -- a number the wire reported but a rig could not predict.
func scroll_step(ctrl: Control, box: ScrollContainer) -> int:
	var parent: Node = ctrl.get_parent()
	if parent != null:
		var kids: Array = parent.get_children()
		if kids.size() >= 2 and kids[0] is Control:
			var first := kids[0] as Control
			var best: float = 0.0
			for i in range(1, mini(kids.size(), 6)):
				if not (kids[i] is Control):
					continue
				var dy: float = (kids[i] as Control).position.y - first.position.y
				if dy > 1.0 and (best == 0.0 or dy < best):
					best = dy
			if best >= 1.0:
				return int(round(best))
	if ctrl.size.y > 1.0:
		return int(round(ctrl.size.y))
	return int(round(box.size.y * 0.2))


func _actionable_row(ctrl: Control, rel: String) -> Dictionary:
	var entry := _control_entry(ctrl, rel)
	var row := {
		"id": String(entry["id"]),
		"kind": String(entry["kind"]),
		"role": _actionable_role(ctrl),
		"name": String(entry["action"]),
		"description": String(entry["detail"]),
		"disabled": bool(entry["disabled"]),
		"focused": bool(entry["focused"]),
		"actions": _control_verbs(ctrl),
	}
	if entry.has("value"):
		row["value"] = entry["value"]
	if ctrl is Range:
		row["min"] = (ctrl as Range).min_value
		row["max"] = (ctrl as Range).max_value
	# An OptionButton's button_pressed is not its value: the choice is. (Its
	# NAME is still the selected item when unannotated -- a known gap, see
	# docs/access/gamestruct.md.)
	if ctrl is OptionButton:
		row.erase("value")
		var opt := ctrl as OptionButton
		if opt.selected >= 0:
			row["value"] = opt.get_item_text(opt.selected)
	_mark_live(row, _live_politeness(ctrl))
	_mark_unstable(row, rel)
	return row


## A live control keeps its role: a row-level `live` would make the fold
## promote it to a status, so the politeness rides in meta.live.
func _mark_live(row: Dictionary, politeness: int) -> void:
	if politeness == 0:
		return
	var meta: Dictionary = row.get("meta", {})
	meta["live"] = politeness
	row["meta"] = meta


## A path through an auto-named node (`@VBoxContainer@63`) is a handle that
## changes every run: the row is real, the handle is not stable.
func _mark_unstable(row: Dictionary, rel: String) -> void:
	if not (rel.begins_with("@") or rel.contains("/@")):
		return
	var meta: Dictionary = row.get("meta", {})
	meta["unstableHandle"] = true
	row["meta"] = meta


## One choice inside a list/dropdown/tree/tab bar/popup, parented explicitly.
func _item_row(entry: Dictionary, parent_id: String) -> Dictionary:
	var kind := String(entry.get("kind", ""))
	var row := {
		"id": String(entry.get("id", "")),
		"kind": kind,
		"role": String(SURFACE_ITEM_ROLES.get(kind, "button")),
		"parent": parent_id,
		"name": String(entry.get("action", "")),
		"description": String(entry.get("detail", "")),
		"disabled": bool(entry.get("disabled", false)),
		"focused": bool(entry.get("focused", false)),
		"actions": ["activate"],
	}
	if entry.has("selected"):
		row["selected"] = bool(entry["selected"])
	_mark_unstable(row, parent_id.trim_prefix("ui:"))
	return row


## A display bar: its value is the information. Named only by its annotation
## -- a node name ("HealthBar", "ProgressBar") is an identifier, not speech, so
## an unannotated bar stays unnamed (N32).
func _bar_row(ctrl: Control, rel: String) -> Dictionary:
	var rng := ctrl as Range
	var row := _static_shell(ctrl, rel, "progressbar", _cap(_spoken_text(ctrl)))
	row["value"] = rng.value
	row["min"] = rng.min_value
	row["max"] = rng.max_value
	_mark_live(row, _live_politeness(ctrl))
	return row


## A visible control that is not a tab stop but still says something: a live
## region or a label with text. Everything else (containers, decoration, empty
## labels, noise -- see the section header) returns {}; the fold mints the
## containers from the handle paths, so they need no row of their own.
##
## A SpinBox is a Range, not a tab stop unless annotated, and its LineEdit is
## an INTERNAL child that get_children() never returns: an unannotated SpinBox
## is in neither snapshot() nor the rows (an annotated one is a slider row).
func _static_row(ctrl: Control, rel: String, voiced: Array) -> Dictionary:
	var politeness := _live_politeness(ctrl)
	var role := ""
	if politeness != 0:
		role = "alert" if politeness == UIStyles.LIVE_ASSERTIVE else "status"
	elif ctrl is Label or ctrl is RichTextLabel:
		role = "text"
	else:
		return {}
	var spoken := _spoken_text(ctrl).strip_edges()
	if spoken == "":
		return {}
	# A rich label (a chat history) and multi-line text grow at the bottom, so
	# they keep the newest end; a single-line label keeps its start.
	var capped := _cap_tail(spoken) if (ctrl is RichTextLabel or spoken.contains("\n")) else _cap(spoken)
	# Tokenized only under a voiced ancestor, and only the capped text: a long
	# chat history is not re-split on every observe.
	if not voiced.is_empty():
		var said := _words(capped)
		for heard in voiced:
			if _already_spoken(said, heard):
				return {}
	var row := _static_shell(ctrl, rel, role, capped)
	if politeness != 0:
		row["live"] = true
	return row


## Does an ancestor's name already say this text? The same words, or a run of
## whole words that is at least 3 characters and has a letter. A bare "E",
## "2" or "10" inside a longer name is its own information (a keybind, a
## stack count), never a repeat.
func _already_spoken(said: Array, heard: Array) -> bool:
	if said.is_empty():
		return false
	if said == heard:
		return true
	var joined := " ".join(said)
	if joined.length() < 3 or not _has_letter(joined):
		return false
	for start in range(heard.size() - said.size() + 1):
		if heard.slice(start, start + said.size()) == said:
			return true
	return false


func _has_letter(text: String) -> bool:
	for i in range(text.length()):
		var c := text.unicode_at(i)
		if (c >= 97 and c <= 122) or (c > 127 and not SURFACE_WORD_SEPARATORS.has(c)):
			return true
	return false


## Lowercased alphanumeric word tokens: "Loot. You found" -> [loot, you, found].
## Any non-ASCII character except SURFACE_WORD_SEPARATORS counts as a word
## character, so a name in another script still tokenizes while a curly
## apostrophe, a dash or an ellipsis splits words as their ASCII forms do.
func _words(text: String) -> Array:
	var out: Array = []
	var cur := ""
	var low := text.to_lower()
	for i in range(low.length()):
		var c := low.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or (c > 127 and not SURFACE_WORD_SEPARATORS.has(c)):
			cur += low[i]
		elif cur != "":
			out.append(cur)
			cur = ""
	if cur != "":
		out.append(cur)
	return out


func _static_shell(ctrl: Control, rel: String, role: String, spoken: String) -> Dictionary:
	var row := {
		"id": "ui:" + rel,
		"kind": ctrl.get_class().to_lower(),
		"role": role,
		"name": spoken,
		"actions": [],
	}
	var detail := _detail_label(ctrl)
	if detail != "":
		row["description"] = detail
	_mark_unstable(row, rel)
	return row


## Head cap: a single-line label or an annotated name reads from its start.
func _cap(text: String) -> String:
	if text.length() <= SURFACE_NAME_CAP:
		return text
	return text.substr(0, SURFACE_NAME_CAP - 3) + "..."


## Tail cap: "..." and the last SURFACE_NAME_CAP - 3 characters, starting at a
## line boundary when one falls in the first half of the kept tail, else at a
## word boundary there, so the row never opens mid-word.
func _cap_tail(text: String) -> String:
	if text.length() <= SURFACE_NAME_CAP:
		return text
	var keep := SURFACE_NAME_CAP - 3
	var tail := text.right(keep)
	var cut := tail.find("\n")
	if cut < 0 or cut > keep / 2:
		cut = tail.find(" ")
		if cut > keep / 2:
			cut = -1
	if cut >= 0:
		tail = tail.substr(cut + 1)
	return "..." + tail.strip_edges(true, false)


## What a static control speaks: its annotated name when it carries one (a
## live region names its newest line, not its whole history), else its text.
## Never the node name.
func _spoken_text(ctrl: Control) -> String:
	if "accessibility_name" in ctrl:
		var annotated = ctrl.get("accessibility_name")
		if annotated != null and String(annotated) != "":
			return String(annotated)
	if ctrl is Label:
		return (ctrl as Label).text
	if ctrl is RichTextLabel:
		return (ctrl as RichTextLabel).get_parsed_text()
	return ""

## Lists, dropdowns, trees and tabs are one Control but many choices. A single
## handle for the container cannot tell an agent WHICH row to pick, so every
## visible choice gets its own stable handle and activation selects it and
## emits the signal a human click would.
func _append_row_handles(ctrl: Control, rel: String, out: Array) -> void:
	if ctrl is ItemList:
		_append_item_list_rows(ctrl as ItemList, rel, out)
	elif ctrl is OptionButton:
		_append_option_rows(ctrl as OptionButton, rel, out)
	elif ctrl is Tree:
		_append_tree_rows(ctrl as Tree, rel, out)
	elif ctrl is TabBar:
		_append_tab_rows(ctrl as TabBar, rel, out)


func _row_entry(kind: String, rel: String, row: int, text: String, detail: String, rect: Dictionary) -> Dictionary:
	return {
		"id": "ui:%s#row:%d" % [rel, row],
		"path": rel,
		"kind": kind,
		"action": text,
		"detail": detail,
		"rect": rect,
		"focused": false,
		"disabled": false,
		"verbs": ["activate"],
		"row": row,
	}


func _append_item_list_rows(list: ItemList, rel: String, out: Array) -> void:
	for i in range(list.item_count):
		var text := list.get_item_text(i)
		if text.strip_edges() == "":
			continue
		out.append(_row_entry("itemlist_item", rel, i, text,
			"Row %d of %d" % [i + 1, list.item_count], _rect_dict(list)))


func _append_option_rows(opt: OptionButton, rel: String, out: Array) -> void:
	for i in range(opt.item_count):
		var text := opt.get_item_text(i)
		if text.strip_edges() == "":
			continue
		out.append(_row_entry("option_item", rel, i, text,
			"Row %d of %d" % [i + 1, opt.item_count], _rect_dict(opt)))


## A Tree is rows of rows. The handle carries the CHILD-INDEX PATH from the
## hidden root ("0/2/1"), so it survives a re-render that reorders or relabels
## rows, where a flat ordinal would silently point at a different item.
func _append_tree_rows(tree: Tree, rel: String, out: Array) -> void:
	var root_item := tree.get_root()
	if root_item == null:
		return
	_walk_tree_rows(tree, root_item, rel, "", {"n": 0}, out)


func _walk_tree_rows(tree: Tree, parent_item: TreeItem, rel: String, path_prefix: String, seen: Dictionary, out: Array) -> void:
	var child_idx := 0
	var child := parent_item.get_first_child()
	while child != null:
		var path := str(child_idx) if path_prefix == "" else "%s/%d" % [path_prefix, child_idx]
		var text := child.get_text(0)
		if text.strip_edges() != "":
			seen["n"] = int(seen["n"]) + 1
			var entry := _row_entry("tree_item", rel, int(seen["n"]), text,
				"Tree row %d" % int(seen["n"]), _rect_dict(tree))
			entry["id"] = "ui:%s#item:%s" % [rel, path]
			entry["row_path"] = path
			out.append(entry)
		_walk_tree_rows(tree, child, rel, path, seen, out)
		child_idx += 1
		child = child.get_next()


func _append_tab_rows(bar: TabBar, rel: String, out: Array) -> void:
	for i in range(bar.tab_count):
		var text := bar.get_tab_title(i)
		if text.strip_edges() == "":
			continue
		var entry := _row_entry("tab_item", rel, i, text,
			"Tab %d of %d" % [i + 1, bar.tab_count], _rect_dict(bar))
		entry["selected"] = i == bar.current_tab
		out.append(entry)


## Popup items, including disabled ones (a screen reader must still hear that a
## choice exists and is unavailable). Separators are chrome, never a choice.
func _append_popup_rows(menu: PopupMenu, rel: String, out: Array) -> void:
	for i in range(menu.item_count):
		if menu.is_item_separator(i):
			continue
		var text := menu.get_item_text(i)
		if text.strip_edges() == "":
			continue
		var entry := _row_entry("popup_item", rel, i, text,
			"Item %d of %d" % [i + 1, menu.item_count], _window_rect(menu))
		entry["item_id"] = menu.get_item_id(i)
		entry["disabled"] = menu.is_item_disabled(i)
		out.append(entry)


## Speak one sentence. `key` coalesces: a second announce() with the same key
## replaces the pending line instead of queueing behind it, so a burst of hits
## is one sentence rather than eight interrupts a reader cannot finish.
func announce(text: String, politeness: int = UIStyles.LIVE_POLITE, key: String = "") -> void:
	var line := text.strip_edges()
	if line == "":
		return
	# "Screen Reader Support" off means the voice is off. The labels and
	# tooltips stay -- a sighted player reads those -- but nothing is spoken.
	if not screen_reader_enabled():
		return
	# A keyed line is a live total (combat), never a duplicate: suppressing it
	# would swallow a real hit. Only unkeyed repeats are noise.
	if key == "" and line == _last_text and Time.get_ticks_msec() - _last_ms < ANNOUNCE_REPEAT_MS:
		return
	if key != "":
		for i in range(_pending.size() - 1, -1, -1):
			if String(_pending[i].get("key", "")) == key:
				_pending[i] = {"text": line, "politeness": politeness, "key": key}
				return
	_pending.append({"text": line, "politeness": politeness, "key": key})
	while _pending.size() > ANNOUNCE_QUEUE_CAP:
		_pending.pop_front()


## Fold one combat beat into the pending line. Called per hit, so a fight is
## one periodic sentence ("You dealt 19 and took 12 damage") instead of a
## stream of interrupts. Damage TAKEN is assertive (it is the one thing a blind
## player cannot wait for); a clean exchange is polite.
func combat_delta(dealt: int = 0, taken: int = 0, crit: bool = false) -> void:
	if not screen_reader_enabled():
		_combat_dealt = 0
		_combat_taken = 0
		_combat_crit = false
		return
	if dealt > 0:
		_combat_dealt += dealt
	if taken > 0:
		_combat_taken += taken
	if crit:
		_combat_crit = true
	if _combat_dealt <= 0 and _combat_taken <= 0:
		return
	var line := "Critical hit. " if _combat_crit else ""
	if _combat_dealt > 0 and _combat_taken > 0:
		line += "You dealt %d and took %d damage." % [_combat_dealt, _combat_taken]
	elif _combat_dealt > 0:
		line += "You dealt %d damage." % _combat_dealt
	else:
		line += "You took %d damage." % _combat_taken
	announce(line, UIStyles.LIVE_ASSERTIVE if _combat_taken > 0 else UIStyles.LIVE_POLITE, "combat")


## What the voice is saying right now ("" when it has never spoken). Reads the
## live region the same way a screen reader does, so a probe cannot disagree
## with the engine about what was announced.
func current_announcement() -> String:
	for ctrl in _announcers:
		if ctrl == null:
			continue
		if int(ctrl.get("accessibility_live")) != 0:
			var name = ctrl.get("accessibility_name")
			return "" if name == null else String(name)
	return ""


## Pending lines not yet spoken (a burst collapses into few entries).
func pending_announcements() -> int:
	return _pending.size()


func _build_announcers() -> void:
	var layer := CanvasLayer.new()
	layer.name = "A11yAnnouncerLayer"
	layer.layer = 128
	add_child(layer)
	for i in 2:
		var ctrl := Control.new()
		ctrl.name = "A11yAnnouncer%d" % i
		# Zero-paint, never focusable, never in the way: the sr-only pattern.
		ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ctrl.focus_mode = Control.FOCUS_NONE
		ctrl.size = Vector2(1, 1)
		layer.add_child(ctrl)
		_announcers.append(ctrl)


func _process_announcements(delta: float) -> void:
	if _announce_cd > 0.0:
		_announce_cd -= delta
	if _pending.is_empty() or _announce_cd > 0.0:
		return
	if not screen_reader_enabled():
		# A line queued before the switch went off is dropped rather than read
		# later: replaying a backlog when the voice comes back would read stale
		# lines. The check sits AFTER the empty test so an idle frame never pays
		# for a PlayerConfig read.
		_pending.clear()
		return
	_speak(_pending.pop_front())
	_announce_cd = ANNOUNCE_INTERVAL


func _speak(item: Dictionary) -> void:
	if _announcers.is_empty():
		return
	var text := String(item.get("text", ""))
	var politeness := int(item.get("politeness", UIStyles.LIVE_POLITE))
	var out := _announcers[_announcer_idx]
	var prev := _announcers[1 - _announcer_idx]
	if "accessibility_live" in prev:
		prev.set("accessibility_live", UIStyles.LIVE_OFF)
		prev.set("accessibility_name", "")
	if "accessibility_live" in out:
		out.set("accessibility_live", politeness)
	out.set("accessibility_name", text)
	_announcer_idx = 1 - _announcer_idx
	_last_text = text
	_last_ms = Time.get_ticks_msec()
	if String(item.get("key", "")) == "combat":
		_combat_dealt = 0
		_combat_taken = 0
		_combat_crit = false
	announcement_spoken.emit(text, politeness)


## Live regions: the controls that announce themselves unprompted. A name is
## not an announcement, so a surface that must speak on its own (a toast, the
## combat log's newest line) carries accessibility_live. Counted separately
## from the actionables because an announcement is not something to activate,
## and only while visible -- a hidden region cannot speak.
func live_regions() -> Array:
	var out: Array = []
	var root := tree_root()
	if root == null:
		return out
	_walk_live(root, "", out)
	return out


## How many announcements the current tree carries. AgentDriver.observe()
## reports this as summary.live so a client can tell an announcing surface
## from a silent one without walking the tree itself.
func count_live() -> int:
	return live_regions().size()


func _walk_live(node: Node, base_path: String, out: Array) -> void:
	if node is Control:
		var ctrl := node as Control
		if ctrl.is_visible_in_tree() and "accessibility_live" in ctrl:
			var politeness := int(ctrl.get("accessibility_live"))
			if politeness != 0:
				out.append({
					"id": "ui:" + _rel_path(ctrl, base_path),
					"politeness": politeness,
					"action": _action_label(ctrl),
				})
	for child in node.get_children():
		_walk_live(child, base_path, out)


## One line per actionable as a single JSON object, prefixed for easy
## probe grepping. This is the R35+ e2e contract (replaces all pixel
## archaeology and per-scene geometry dumps).
func dump() -> void:
	var snap := snapshot()
	for entry in snap:
		print("[A11Y] ", JSON.stringify(entry))


## Focus navigation shared by every menu (the three per-menu
## _cycle_focus copies fold onto this). Wraps within the snapshot.
func focus_next() -> bool:
	return _step_focus(1)


func focus_prev() -> bool:
	return _step_focus(-1)


func _step_focus(dir: int) -> bool:
	var snap := snapshot()
	if snap.is_empty():
		return false
	var current_idx := -1
	for i in range(snap.size()):
		if bool(snap[i]["focused"]):
			current_idx = i
			break
	var next_idx := 0 if current_idx == -1 else wrapi(current_idx + dir, 0, snap.size())
	return focus_index(next_idx)


func focus_index(index: int) -> bool:
	var snap := snapshot()
	if index < 0 or index >= snap.size():
		return false
	var path: String = snap[index]["path"]
	var node := _resolve(path)
	if node != null and node is Control:
		(node as Control).grab_focus()
		return true
	return false


## Activate by snapshot index: keyboard activation semantics (button =
## emit pressed; line edit = focus + let the agent type; annotated
## non-buttons = synthesized click, which their gui_input handlers
## handle exactly like a real one). Agents act by name/index here, then
## confirm effects through the game's own logs -- never by bypassing
## the input pipeline.
func activate(index: int, actor: Node = null) -> bool:
	var snap := snapshot(actor)
	if index < 0 or index >= snap.size():
		return false
	return _activate_entry(snap[index], index, actor)


## The entry itself, resolved from the snapshot the caller is acting on. Both
## entry points land here, so an index read from one snapshot can never index a
## second, shifted one (world entities stream in and out between frames).
func _activate_entry(entry: Dictionary, index: int, actor: Node = null) -> bool:
	if bool(entry["disabled"]):
		return false
	# A `world/` path is a WORLD row, whatever its kind. The test used to be
	# `kind == "entity"`, so a schema targetable -- the arena stone's
	# `world:arena_stone_<zone>` row, a ground drop -- fell through to the
	# CONTROL resolution of a `world/target:...` path, resolved no Control and
	# answered "the verb did nothing": a handle the snapshot PUBLISHED and no
	# agent could act on (round 62 refused the stone by name). One law: the
	# path names the lane, the kind only picks the verb table inside it.
	if String(entry.get("path", "")).begins_with("world/"):
		return _activate_world(entry, actor)
	if String(entry["kind"]) in ["itemlist_item", "option_item", "tree_item", "tab_item", "popup_item"]:
		return _activate_row(entry)
	var node = _resolve(entry["path"])
	if node == null:
		return false
	if node is BaseButton:
		focus_index(index)
		(node as BaseButton).pressed.emit()
		return true
	if node is Control:
		focus_index(index)
		_synthesize_click(node as Control)
		return true
	return false


## Convenience: activate the first actionable whose action label matches
## (exact, case-insensitive). Returns the index used, or -1.
func activate_by_action(action_label: String) -> int:
	var snap := snapshot()
	var wanted := action_label.to_lower()
	for i in range(snap.size()):
		if String(snap[i]["action"]).to_lower() == wanted:
			return i if activate(i) else -1
	return -1


## Act on a world body by ENTITY ID, without the row a snapshot projected.
##
## A row is a VIEW of the body (distance, reach verdict, screen rect), and every
## part of that view changes per frame. An act addressed by id must not depend
## on the view that published it: round 59's agents held `world:entity_20` from
## observe() and watched every act answer "no actionable ... (gone or
## disabled)", because the driver read the control tab order for an id only the
## world lane carries. Returns false when the registry holds no such body, so the
## caller names the refusal itself.
func activate_world_id(entity_id: String, actor: Node = null) -> bool:
	if entity_id == "":
		return false
	var entity := _resolve_world_entity(entity_id)
	if entity == null or not is_instance_valid(entity):
		# A ground drop is neither an entity nor a targetable: it is a record in
		# GroundLootService, and its handle IS the drop id. Without this leg a
		# loot handle that streamed out of the snapshot named nothing, and the
		# act refused a drop that was lying in the grass.
		var drop := _live_loot_drop(entity_id)
		if not drop.is_empty():
			var origin: Vector3 = _actor_origin(actor) if actor != null else Vector3.ZERO
			return _activate_world(_loot_row(entity_id, drop, origin, _camera(actor), false), actor)
		# A schema targetable (a bout stone, an ankh, a dwelling) lives in
		# TargetingManager, not EntityService, yet it publishes a `world:`
		# handle like any body. An act addressed by that id must reach the same
		# target verb table the row does; without this leg a stone that
		# streamed out of the snapshot was a handle nobody could use.
		return _activate_targetable_by_id(entity_id, actor)
	var label: String = str(entity.display_name) if "display_name" in entity else entity_id
	var entry := {
		"id": "world:%s" % entity_id,
		"path": "world/entity:%s" % entity_id,
		"action": "%s %s" % [_entity_verb(entity), label],
		"disabled": false,
	}
	return _activate_world(entry, actor)

## Act on a registered targetable by its raw id, with no snapshot row to read.
## Builds the SAME entry `_append_targetables` publishes (kind, target_action,
## schema) and hands it to the one world-activation path, so the registry and
## the row cannot disagree about what a handle means.
func _activate_targetable_by_id(eid: String, actor: Node = null) -> bool:
	var tm = get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_targetable"):
		return false
	var data: Dictionary = tm.get_targetable(eid)
	if data.is_empty():
		return false
	var node = data.get("node", null)
	if typeof(node) == TYPE_OBJECT and not is_instance_valid(node):
		return false
	var actions: Array = tm.get_available_actions_for(eid) if tm.has_method("get_available_actions_for") else []
	var action_id: String = String(actions[0]) if actions.size() > 0 else "inspect"
	var schema_id := String(data.get("schema_id", ""))
	var kind := "target"
	if schema_id == "loot":
		kind = "loot"
	elif node is Node and "entity_type" in node:
		kind = "entity"
	var entry := {
		"id": "world:%s" % eid,
		"path": "world/%s:%s" % [kind, eid],
		"kind": kind,
		"action": "%s %s" % [_target_action_label(action_id), String(data.get("name", eid))],
		"schema_id": schema_id,
		"target_action": action_id,
		"disabled": false,
	}
	return _activate_world(entry, actor)

## The agent-facing activation: act by STABLE id (ui:<path> / world:<id>).
## Ids survive re-renders and list reordering (indexes do not), which is
## exactly why agents address actions this way. Returns true when a verb ran.
func activate_by_id(action_id: String, actor: Node = null) -> bool:
	var snap := snapshot(actor)
	for i in range(snap.size()):
		if String(snap[i].get("id", "")) == action_id:
			_last_swing_started = true
			var ran: bool = _activate_entry(snap[i], i, actor)
			# TWO ANSWERS, because two doors ask two questions. A screen-reader
			# row press asks "did the verb change the world" (`_activate_world`,
			# which counts the target it set). The agent door asks "did the
			# WHOLE verb run" -- round 90's law -- so an Attack row that only
			# moved the frame still answers false, and the driver names both
			# halves in its own words (`AgentDriver._world_act_after`).
			if String(snap[i].get("action", "")).begins_with("Attack "):
				return ran and _last_swing_started
			return ran
	return false

## Select one row in an ItemList/OptionButton and fire the consumer signal.
func _activate_row(entry: Dictionary) -> bool:
	var node := _resolve(String(entry.get("path", "")))
	if node == null:
		return false
	var row: int = int(entry.get("row", -1))
	if row < 0:
		return false
	if node is ItemList:
		var list := node as ItemList
		if row >= list.item_count:
			return false
		list.select(row)
		list.item_selected.emit(row)
		return true
	if node is OptionButton:
		var opt := node as OptionButton
		if row >= opt.item_count:
			return false
		opt.select(row)
		opt.item_selected.emit(row)
		return true
	if node is TabBar:
		var bar := node as TabBar
		if row < 0 or row >= bar.tab_count:
			return false
		# The property setter emits tab_changed, exactly like a click.
		bar.current_tab = row
		return true
	if node is Tree:
		return _activate_tree_row(node as Tree, String(entry.get("row_path", "")))
	if node is PopupMenu:
		var menu := node as PopupMenu
		if row < 0 or row >= menu.item_count:
			return false
		# Mirror Godot's own click contract: index_pressed always, id_pressed
		# only for a real (non-zero) id.
		menu.index_pressed.emit(row)
		var item_id := menu.get_item_id(row)
		if item_id != 0:
			menu.id_pressed.emit(item_id)
		return true
	return false


## Resolve a Tree row by its child-index path ("0/2/1") and select it through
## the same selection a click sets, then emit item_selected for its consumer.
func _activate_tree_row(tree: Tree, row_path: String) -> bool:
	if row_path == "":
		return false
	var item := tree.get_root()
	if item == null:
		return false
	for step in row_path.split("/", false):
		var idx := int(step)
		var child := item.get_child(idx)
		if child == null:
			return false
		item = child
	tree.set_selected(item, 0)
	tree.item_selected.emit()
	return true


## The agent-facing VALUE write: set a control's value by STABLE id (the
## gamestruct `set_value` verb). A text control takes a string; a slider/range
## takes a number. Returns false -- an honest no-op, never a silent success --
## when the id is unknown or the control holds no value, so the caller can
## report the refusal. The write routes through the same focus + signal path a
## human edit takes (`text_changed` fires), never a bare field poke.
func set_value_by_id(action_id: String, value) -> bool:
	var snap := snapshot()
	for i in range(snap.size()):
		if String(snap[i].get("id", "")) == action_id:
			return set_control_value(String(snap[i]["path"]), value)
	return false


## Set a control's value by root-relative path (the id's `path`). Named
## `set_control_value` (not `set_value`) so it never shadows a native method.
func set_control_value(rel_path: String, value) -> bool:
	var node := _resolve(rel_path)
	if node == null:
		return false
	if node is LineEdit:
		var le := node as LineEdit
		le.grab_focus()
		le.text = String(value)
		le.caret_column = le.text.length()
		le.text_changed.emit(le.text)
		_announce_write(le)
		return true
	if node is TextEdit:
		var te := node as TextEdit
		te.grab_focus()
		te.text = String(value)
		te.text_changed.emit()
		_announce_write(te)
		return true
	if node is Range:
		var rng := node as Range
		rng.value = float(value)
		rng.value_changed.emit(rng.value)
		_announce_write(rng)
		return true
	return false


## A write nobody hears is a write a screen-reader user cannot confirm. The
## spoken value comes from `_control_value`, so a SECRET field says "<set>"
## and the password never reaches the announcement stream.
func _announce_write(ctrl: Control) -> void:
	var label := _action_label(ctrl)
	var value = _control_value(ctrl)
	var spoken := label
	if value != null:
		spoken = "%s: %s" % [label, _spoken_value(value)]
	announce(spoken, UIStyles.LIVE_POLITE, "write:" + _rel_path(ctrl, ""))


func _spoken_value(value: Variant) -> String:
	if value is bool:
		return "on" if bool(value) else "off"
	if value is float:
		return str(snappedf(float(value), 0.01))
	return str(value)


func _resolve(rel_path: String) -> Node:
	var root := tree_root()
	if root == null:
		return null
	return root.get_node_or_null(rel_path)


func _rel_path(node: Node, _base_path: String) -> String:
	var root := tree_root()
	if root == null:
		# No root to trim against: the absolute path is the honest answer.
		return String(node.get_path())
	return String(node.get_path()).trim_prefix(String(root.get_path()) + "/")


## The action label priority: annotated accessibility_name, else the
## button's own text, else its accessible-name-style node leaf. This is
## what makes un-annotated legacy UI still agent-navigable.
func _action_label(ctrl: Control) -> String:
	if "accessibility_name" in ctrl:
		var annotated = ctrl.get("accessibility_name")
		if annotated != null and String(annotated) != "":
			return String(annotated)
	if ctrl is Button and (ctrl as Button).text != "":
		return (ctrl as Button).text
	if ctrl is LineEdit:
		var le := ctrl as LineEdit
		if le.placeholder_text != "":
			return le.placeholder_text
	return ctrl.name


func _detail_label(ctrl: Control) -> String:
	if "accessibility_description" in ctrl:
		var annotated = ctrl.get("accessibility_description")
		if annotated != null:
			return String(annotated)
	return ""


## The control's current value, for a settable control (so an agent can confirm
## a write landed). A SECRET field reports only whether it is filled -- never
## the password itself (the snapshot may leave the process). Non-settable
## controls return null (omitted from the entry).


func _control_value(ctrl: Control) -> Variant:
	if ctrl is LineEdit:
		var le := ctrl as LineEdit
		if le.secret:
			return "<set>" if le.text != "" else ""
		return le.text
	if ctrl is TextEdit:
		return (ctrl as TextEdit).text
	if ctrl is Range:
		return (ctrl as Range).value
	if ctrl is BaseButton and (ctrl as BaseButton).toggle_mode:
		return (ctrl as BaseButton).button_pressed
	return null


func _rect_dict(ctrl: Control) -> Dictionary:
	var r := ctrl.get_global_rect()
	return {"x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y}


## A PopupMenu is a Window, so its geometry comes from the window rect rather
## than a Control's canvas rect; the shape stays the same for consumers.
func _window_rect(win: Window) -> Dictionary:
	var size := win.size
	return {"x": float(win.position.x), "y": float(win.position.y), "w": float(size.x), "h": float(size.y)}


## Synthesized click for annotated non-buttons (skill slots, touch-
## cluster buttons with custom input handlers): press + release at the
## control center, with the viewport focus set so gui_input routing
## matches a real user tap. Nothing bypasses the input pipeline.
func _synthesize_click(ctrl: Control) -> void:
	var rect := ctrl.get_global_rect()
	var center := rect.position + rect.size * 0.5
	var vp := ctrl.get_viewport()
	if vp == null:
		return
	# THE HIT TEST IS AT THE POINT, NOT AT THE POINTER. The guard below reads the
	# viewport's HOVERED control, which is the control under the human's mouse --
	# not under this click. A rig therefore selected the cell the pointer happened
	# to sit on and nothing else (measured on the vendor: the first cell selected,
	# every other cell was refused in silence). A motion at the point moves the
	# hover there first, which is what a real pointer does before it clicks, so
	# the guard still judges THIS point.
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	vp.push_input(motion, true)
	# Hit-test guard: whatever the viewport's pointer path would pick at
	# that point must be (or be inside) the target. An invisible overlay
	# (e.g. a button in a hidden-but-hit-testable CanvasLayer, or a slot
	# whose texture is gone) would otherwise win the pointer pick and
	# the click would vanish -- found by the R36 suite when a hidden
	# BootLoadingLayer button ate a probe click.
	var winner := vp.gui_get_hovered_control()
	if winner != null and winner != ctrl and not _is_at_or_above(winner, ctrl, center) and not ctrl.is_ancestor_of(winner):
		return
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = center
	down.global_position = center
	var up: InputEventMouseButton = down.duplicate()
	up.pressed = false
	# Route through the GUI input path explicitly: headless/script-mode
	# viewports only deliver to gui_input handlers when in_gui=true
	# (found by the test suite -- plain push_input dropped the event).
	vp.push_input(down, true)
	vp.push_input(up, true)


## True when `candidate` is the target itself or the target's ancestor
## chain covers the click point (hit-testing delivers to the deepest
## control; ancestors legitimately receive it too).
func _is_at_or_above(candidate: Control, ctrl: Control, _point: Vector2) -> bool:
	var node: Node = candidate
	while node != null:
		if node == ctrl:
			return true
		node = node.get_parent()
	return false


## ---- World-side activation (same pipeline rule: real game verbs) --------

## Resolve a world/entity:<id> snapshot path back to the live node.
func _resolve_world_entity(entity_id: String) -> Node:
	var es = get_node_or_null("/root/EntityService")
	if es == null or not es.has_method("get_entity"):
		return null
	return es.get_entity(entity_id)

## World activation: EVERY verb routes through the game's real combat /
## interaction verbs -- Attack goes through CombatComponent.execute_skill
## (the same gate a player keypress takes), Talk talks, Inspect selects.
## Returns true when a verb executed.
func _activate_world(entry: Dictionary, actor: Node = null) -> bool:
	var path: String = String(entry["path"])
	if not path.begins_with("world/"):
		return false
	var colon: int = path.find(":")
	if colon < 0:
		return false
	var kind: String = path.substr(6, colon - 6)
	var eid: String = path.substr(colon + 1)
	var player := _actor_player(actor)
	if player == null:
		return false
	# Schema targetables (gateway/ankh/dwelling/loot) have their own paths;
	# they are not EntityService nodes, so they route to the target verb table.
	if kind == "target" or kind == "loot":
		var ta := String(entry.get("target_action", ""))
		if ta == "":
			ta = "inspect"
		return _activate_targetable(entry, eid, ta, player)
	if kind != "entity":
		return false
	var target_action := String(entry.get("target_action", ""))
	if target_action != "":
		return _activate_targetable(entry, eid, target_action, player)
	var entity := _resolve_world_entity(eid)
	if entity == null or not is_instance_valid(entity):
		return false
	var action: String = String(entry["action"])
	if action.begins_with("Attack "):
		# Set the game's own target FIRST (TargetingManager), then swing the
		# body's basic attack at it through the real combat entry point
		# (CombatComponent: GCD + live stack). Attack must not depend on
		# skillbar ORDER -- a shared verb can sort into slot 0.
		#
		# No RNG reseed here. A per-activation `seed(Time.get_ticks_msec())`
		# used to sit on this line; it made the combat roll unrepeatable (and
		# made the whole world's RNG stream depend on how often a screen reader
		# pressed Attack). The world RNG is already seeded once at boot from the
		# world registry, so combat stays deterministic per world seed and a
		# test can pin the roll with seed().
		#
		# THE ANSWER IS A STATE COMPARISON, and a refused swing still speaks.
		# On HEAD this returned `basic_attack_target(...)` alone, so a press on a
		# live enemy that set the frame and then failed the reach check answered
		# `false` -- "the verb did nothing" -- with no sentence at all. Round 90
		# made the agent door name that half; this door now agrees with it: the
		# target change IS an effect, and the refused swing says why through the
		# cast door's one refusal shape.
		if _body_is_dead(entity):
			_last_swing_started = false
			announce(SWING_DEAD_REFUSAL, UIStyles.LIVE_ASSERTIVE, SWING_DEAD_KEY)
			return false
		var was_targeted: bool = _current_target_node() == entity
		var target_set: bool = _set_game_target(entity)
		var swung := false
		if player.has_method("basic_attack_target"):
			swung = bool(player.basic_attack_target(entity))
			if not swung:
				_speak_swing_refusal(player, entity)
		elif player.has_method("use_skill"):
			# `use_skill` answers the sentence it refused with (round 90) and
			# sends it through the cast door itself, so it is not repeated here.
			swung = str(player.use_skill(0)).strip_edges() == ""
		else:
			return false
		# The second half of the answer, for the door that asks for it.
		_last_swing_started = swung
		# A swing started, or the frame moved to a body it was not on.
		return swung or (target_set and not was_targeted)
	if action.begins_with("Talk "):
		# The NPC's OWN entry point is `on_interact(player)` (npc_entity.gd).
		# The old list named `interact` and `_on_interact`, which no body in this
		# tree has, so a world "Talk <npc>" act resolved the body and then did
		# nothing -- round 59: the mission-critical "Talk to Village Elder" was
		# unreachable for every agent and every screen reader. Ask the body for
		# each name in ONE list, the NPC's real door first.
		for method in ["on_interact", "interact", "_on_interact"]:
			if entity.has_method(method):
				entity.call(method, player)
				return true
		return false
	# Inspect: set the game's own target (the targeting pool), which
	# lights the target frame -- the agent sees the same UI a player does.
	var ok: bool = _set_game_target(entity)
	return true if ok else false

## A schema-driven targetable (gateway, ankh, loot drop). Prefer the body's
## own real verb where one exists (loot pickup, gateway activation, ankh
## bind), then fall back to TargetingManager's action table.
func _activate_targetable(entry: Dictionary, eid: String, action: String, player: Node) -> bool:
	if action == "loot":
		# The id must NAME a drop. `try_pickup(player, "")` takes the NEAREST
		# drop, so passing an id from another namespace (an entity or a
		# targetable) looted whatever was closest and reported success.
		if _live_loot_drop(eid).is_empty():
			return false
		var loot = get_node_or_null("/root/GroundLootService")
		if loot != null and loot.has_method("try_pickup"):
			var picked = loot.try_pickup(player, eid)
			if picked is Array and (picked as Array).size() > 0:
				return true
		if player.has_method("_pickup_loot_target"):
			# The body's own door answers nothing, so ask the registry whether
			# the drop really left instead of claiming a pickup that did not
			# happen (a full bag, a locked drop, out of reach).
			player._pickup_loot_target(eid)
			return _live_loot_drop(eid).is_empty()
		return false
	# A bout stone has ONE verb, and it is the stone's own `attempt_queue` --
	# the same public surface the pointer's context menu calls (`queue_bout`).
	# The gateway schema offers "enter", whose TargetingManager action only
	# ANSWERS success (an echo stub), so a stone acted through its row queued
	# nobody while reporting success. Ask the body that owns the behavior.
	var tm_stone = get_node_or_null("/root/TargetingManager")
	if tm_stone != null and tm_stone.has_method("get_targetable"):
		var tdata: Dictionary = tm_stone.get_targetable(eid)
		var body = tdata.get("node", null)
		if typeof(body) == TYPE_OBJECT and is_instance_valid(body) and body.has_method("attempt_queue"):
			var queued: Dictionary = body.call("attempt_queue", player)
			return bool(queued.get("success", false))
	if action == "enter" and player.has_method("_activate_gateway_target"):
		player._activate_gateway_target(eid)
		return true
	if action == "use" and String(entry.get("schema_id", "")) == "ankh" and player.has_method("_handle_ankh_action"):
		player._handle_ankh_action("bind", eid)
		return true
	var tm = get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("execute_action_on"):
		return false
	# Name the body that asked, so the permission check and the action callback
	# run as that principal rather than as whoever happens to be local.
	var who: String = String(player.get("entity_id")) if player != null and "entity_id" in player else ""
	var res: Dictionary = tm.execute_action_on(action, eid, who)
	return bool(res.get("success", false)) or bool(res.get("ok", false))

## Whether the LAST world activation actually started a swing. `_activate_world`
## answers "did the world change" (a target it set counts); `activate_by_id`
## answers "did the whole verb run" and reads this for the second half. It is
## written and read inside one call -- no await sits between them.
var _last_swing_started: bool = true

## The words a body that presses Attack on a corpse reads. The world lane never
## offers a dead body as an actionable row, so this is the screen-reader lane's
## own answer, and it is keyed: two presses in one second are one sentence.
const SWING_DEAD_REFUSAL := "That body is dead."
const SWING_DEAD_KEY := "a11y_swing_dead"

## The skill's own sentence for a refused swing, spoken through the cast door's
## ONE refusal shape (`CombatSystem.refused` via the body's `_refuse_press`), so
## the bridge's listener writes the log row, plays the buzz and says the line --
## never a second feedback path built here. A tree with no door still hears the
## sentence from `announce`.
const SWING_REFUSAL_FALLBACK := "You cannot attack right now."

func _speak_swing_refusal(player: Node, target: Node) -> String:
	var skill = player.get("basic_attack")
	var words := ""
	if skill != null and skill.has_method("cast_refusal"):
		words = str(skill.call("cast_refusal", player, target)).strip_edges()
	if words == "":
		# The combat component's GCD/rate gate refuses without a sentence.
		words = SWING_REFUSAL_FALLBACK
	if player.has_method("_refuse_press"):
		player.call("_refuse_press", skill, words)
		return words
	var door = get_node_or_null("/root/CombatSystem")
	if door != null and door.has_method("refused"):
		door.call("refused", player, skill, "cannot_cast", words)
	else:
		announce(words, UIStyles.LIVE_ASSERTIVE)
	return words

## True when the body refuses life. Absent, `is_alive() == false`,
## `is_dead() == true` or a dead health component all count; a body with no
## health surface at all (a probe, an NPC record) is not judged dead.
func _body_is_dead(entity: Node) -> bool:
	if entity == null or not is_instance_valid(entity):
		return true
	if entity.has_method("is_alive"):
		return not bool(entity.is_alive())
	if entity.has_method("is_dead"):
		return bool(entity.is_dead())
	var hc = entity.get("health_component")
	if hc != null and hc.has_method("is_dead"):
		return bool(hc.is_dead())
	return false

## The body the frame is on now, or null. The target frame's own record, so a
## press is judged against what the player is LOOKING at.
func _current_target_node():
	var tm = get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_current_target"):
		return null
	var info = tm.get_current_target()
	if info == null:
		return null
	# The frame's record answers `node` whether it is a TargetInfo object or a
	# plain dictionary (a probe's stub), so one read serves both.
	return info.get("node")

## Set TargetingManager's current target to this entity (rid real UI
## routing: lights the target frame; use_skill reads it for Attack).
func _set_game_target(entity: Node) -> bool:
	var tm = get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("set_target"):
		return false
	var eid: String = String(entity.entity_id) if "entity_id" in entity else ""
	var sname: String = String(entity.display_name) if "display_name" in entity else eid
	var etype: int = int(entity.entity_type) if "entity_type" in entity else 0
	var sid: String = eid
	if tm.has_method("get_schema_for_entity_type"):
		var schema = tm.get_schema_for_entity_type(etype)
		if schema != null and String(schema.id) != "":
			sid = String(schema.id)
	tm.set_target(eid, sid, sname, entity.global_position, entity, etype, {})
	return true


## ---- the Accessibility tab's visual switches ------------------------------
##
## The boot read and the `setting_changed` hook run the SAME path (the
## AudioService / GraphicsService law), so a saved colour-blind mode is honoured
## at boot and a live change is honoured immediately -- never one without the
## other.
func _hook_account_visuals() -> void:
	if _visuals_hooked:
		return
	var pc := player_config_node()
	if pc == null:
		return
	_visuals_hooked = true
	if pc.has_signal("setting_changed") and not pc.setting_changed.is_connected(_on_visual_setting_changed):
		pc.setting_changed.connect(_on_visual_setting_changed)
	apply_visual_settings()


## The account config, or null before it lands. Runtime lookup, never the bare
## autoload identifier: this service is preloaded by script-mode probes that
## have no autoloads at all.
func player_config_node() -> Node:
	return get_node_or_null("/root/PlayerConfig")


func _on_visual_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if A11Y_VISUAL_KEYS.has(key):
		apply_visual_settings()


func apply_visual_settings() -> void:
	var pc := player_config_node()
	if pc == null or not pc.has_method("get_account_setting"):
		return
	apply_colorblind(bool(pc.get_account_setting("colorblind_mode", false)),
		int(pc.get_account_setting("colorblind_type", 0)))


## The one writer of the colour filter. Off REMOVES the pass entirely -- a
## filter mounted at zero strength would still cost a full-screen read every
## frame. True means "what the player asked for is what is on screen"; a refused
## install (a missing shader) returns false and `colorblind_refusal()` names it.
func apply_colorblind(enabled: bool, type_idx: int = 0) -> bool:
	if not enabled:
		_remove_color_filter()
		return true
	if _color_filter == null or not is_instance_valid(_color_filter):
		if not is_inside_tree():
			return false
		_color_filter = ColorblindFilterScript.new()
		add_child(_color_filter)
	if not _color_filter.is_active():
		return bool(_color_filter.install(type_idx))
	return bool(_color_filter.apply_type(type_idx))


func _remove_color_filter() -> void:
	if _color_filter == null or not is_instance_valid(_color_filter):
		_color_filter = null
		return
	if _color_filter.has_method("uninstall"):
		_color_filter.uninstall()
	_color_filter.queue_free()
	_color_filter = null


## The mounted filter, or null. Untyped for the same reason `_color_filter` is.
func colorblind_filter():
	if _color_filter != null and is_instance_valid(_color_filter):
		return _color_filter
	return null


func colorblind_active() -> bool:
	var f = colorblind_filter()
	return f != null and bool(f.is_active())


func colorblind_type() -> int:
	var f = colorblind_filter()
	return int(f.filter_type()) if f != null else -1


func colorblind_refusal() -> String:
	var f = colorblind_filter()
	return String(f.last_refusal()) if f != null else ""


## "Screen Reader Support" gates the voice. Read with the authored default ON: a
## process with no PlayerConfig (a script-mode probe, a tool) must still speak,
## because silence is the one failure a blind player cannot recover from. Off is
## a deliberate act, and it silences the spoken lane only -- the named controls,
## the labels and the tooltips stay exactly as they are.
func screen_reader_enabled() -> bool:
	var pc := player_config_node()
	if pc == null or not pc.has_method("get_account_setting"):
		return true
	return bool(pc.get_account_setting(SCREEN_READER_KEY, true))
