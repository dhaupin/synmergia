## ConcordStone -- the physical place where insights happen
## (labs/prd-psy.md section 7, "look-up interaction" slice).
##
## SignService.record_insight() was admin-only before this: the tribal
## reveal loop had no player-facing trigger. A Concord Stone is a
## standing monolith under open sky; press E within range and your
## observation of the current window is recorded. Repeats are
## idempotent (one insight per player per window -- the stone reminds
## you), so it cannot be spammed.
##
## Interaction: walk up, press E (the player body's _try_interact
## resolves the "concord_stones" group the same way it resolves
## ancient_doors and ankhs).
##
## Voice (prd-psy.md law): the stone OBSERVES, it does not bless. No
## ritual worship language -- attention is the reverence this world
## knows.
extends Node3D

## Range at which E resolves this stone (mirrors ancient_doors).
const INTERACT_RANGE: float = 4.0

@export var display_name: String = "Concord Stone"
## The monolith is a REGISTRY mesh (labs/prd-models.md): one ModelData
## record names the asset, and MarkerBody mounts it. No GLB path lives here.
@export var model_id: String = "marker_concord_stone"

var _crystal: MeshInstance3D = null
var _pulse_time: float = 0.0
## The monolith's body material: it carries the shared night floor so the
## stone reads as moonlit stone instead of a black slab after dark.
var _body_mat: StandardMaterial3D = null
## T099 idle ticker: the crystal pulse, LOD pick and night floor only read
## while a viewer is near. A stone farther than SLEEP_RANGE_M from the
## active camera (or the local player) stops ticking; a 0.5 s timer poll
## wakes it again. No viewer in reach (headless harness) keeps it awake.
const SLEEP_RANGE_M: float = 120.0
const SLEEP_POLL_S: float = 0.5
var _asleep: bool = false


func _ready() -> void:
	add_to_group("concord_stones")
	_build_visuals()


func _process(delta: float) -> void:
	_tick(delta)
	if _viewer_distance_sq() > SLEEP_RANGE_M * SLEEP_RANGE_M:
		_sleep_far()


func _tick(delta: float) -> void:
	MarkerBody.apply_lod(self)
	MarkerMaterial.push_night(_body_mat, MarkerMaterial.sky_phase())
	if _crystal == null:
		return
	# Slow breathing pulse: brighter when the current window is already
	# shared knowledge (the tribe has spoken), dim while it waits.
	_pulse_time += delta
	var mat := _crystal.material_override as StandardMaterial3D
	if mat == null:
		mat = _crystal.get_surface_override_material(0) as StandardMaterial3D
	if mat == null:
		return
	var w: Dictionary = SignService.get_current_window() if SignService else {}
	var energy := 0.9 + 0.6 * sin(_pulse_time * 2.0) if bool(w.get("revealed", false)) else 0.35 + 0.15 * sin(_pulse_time * 1.2)
	mat.emission_energy_multiplier = energy


## Squared distance to the active camera (else the local player); -1.0 when
## no viewer exists, which keeps the ticker awake.
func _viewer_distance_sq() -> float:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_3d()
		if cam != null:
			return global_position.distance_squared_to(cam.global_position)
	var tree := get_tree()
	if tree != null and tree.root != null:
		var pm: Node = tree.root.get_node_or_null("PlayerManager")
		if pm != null:
			var lp = pm.get("local_player")
			if lp != null and is_instance_valid(lp) and lp is Node3D:
				return global_position.distance_squared_to((lp as Node3D).global_position)
	return -1.0


func _sleep_far() -> void:
	if _asleep:
		set_process(false)
		return
	_asleep = true
	set_process(false)
	_watch_viewer()


func _watch_viewer() -> void:
	while is_inside_tree():
		await get_tree().create_timer(SLEEP_POLL_S).timeout
		if not is_inside_tree():
			return
		var d: float = _viewer_distance_sq()
		if d < 0.0 or d <= SLEEP_RANGE_M * SLEEP_RANGE_M:
			_asleep = false
			set_process(true)
			return


## Player pressed E at this stone. Thin bridge: all state logic lives
## in SignService.record_insight; the stone owns only the fiction and
## the toast payload shape (same contract as AncientDoor.try_interact).
func try_interact(player) -> Dictionary:
	if SignService == null:
		return {"ok": false, "reason": "SignService missing", "message": "The stone is silent."}
	var player_id := ""
	if player != null and "entity_id" in player:
		player_id = str(player.entity_id)
	elif player != null:
		player_id = str(player.get_instance_id())
	var w: Dictionary = SignService.get_current_window()
	var result: Dictionary = SignService.record_insight(player_id)
	if not bool(result.get("ok", false)):
		return {"ok": false, "reason": str(result.get("reason", "")), "message": "The stone is silent."}
	if str(result.get("reason", "")) == "already recorded":
		return {
			"ok": true,
			"reason": "already",
			"message": "The stone holds your gaze. %d watching this window." % int(result.get("observers", 1)),
		}
	if bool(result.get("revealed_now", false)):
		return {
			"ok": true,
			"reason": "revealed",
			"message": "The tribe sees it too. Glyph of %s is shared knowledge (%d of 4)." % [str(w.get("sign_name", "")), int(result.get("observers", 0))],
		}
	return {
		"ok": true,
		"reason": "recorded",
		"message": "You mark the %s in the sky. %d of %d watching." % [str(w.get("sign_name", "")), int(result.get("observers", 0)), int(w.get("reveal_threshold", 3))],
	}


## Prompt shown by proximity UI / context menus.
func get_interaction_prompt() -> String:
	return "[E] Watch the sky"


## Placeholder visuals: dark monolith + glowing crystal cap. The cap
## pulses with the window's reveal state (see _process). Real art later;
## state logic already matches what a skinned model would drive.
func _build_visuals() -> void:
	if get_node_or_null("Monolith") != null:
		_crystal = get_node_or_null("Crystal") as MeshInstance3D
		_body_mat = MarkerMaterial.adopt(get_node_or_null("Monolith") as MeshInstance3D)
		return
	var mount := MarkerBody.mount(self, model_id, {
		"albedo": Color(0.37, 0.40, 0.44, 1),
		"roughness": 0.88,
		"size": Vector3(0.7, 2.2, 0.7),
		"seat": Vector3(0, 1.1, 0),
	})
	if not str(mount.get("refusal", "")).is_empty():
		GameLog.warn("ConcordStone: " + str(mount["refusal"]))
	_body_mat = mount["material"]
	var mono: MeshInstance3D = mount["mesh"]
	if mono != null:
		mono.name = "Monolith"

	var cry_mat := StandardMaterial3D.new()
	cry_mat.albedo_color = Color(0.45, 0.92, 0.88, 1)
	cry_mat.emission_enabled = true
	cry_mat.emission = Color(0.35, 0.85, 0.8, 1)
	cry_mat.emission_energy_multiplier = 0.35
	_crystal = MeshInstance3D.new()
	_crystal.name = "Crystal"
	_crystal.mesh = _crystal_mesh()
	_crystal.material_override = cry_mat
	_crystal.position = Vector3(0, 2.5, 0)
	add_child(_crystal)

	# Collision so the world blocks on the stone.
	var body := StaticBody3D.new()
	body.name = "StaticBody3D"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 2.6, 0.7)
	shape.shape = box
	shape.position = Vector3(0, 1.3, 0)
	body.add_child(shape)
	add_child(body)


## The crystal cap: a faceted bipyramid (a cut gem, not a cube). Flat
## normals so each facet catches the light on its own.
static func _crystal_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, 0.36, 0)
	var bot := Vector3(0, -0.36, 0)
	var ring: Array = [
		Vector3(0.21, 0.02, 0),
		Vector3(0, 0.02, 0.21),
		Vector3(-0.21, 0.02, 0),
		Vector3(0, 0.02, -0.21),
	]
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		_tri(st, top, a, b)
		_tri(st, bot, b, a)
	st.index()
	return st.commit()


static func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	var n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
	for p in [p0, p1, p2]:
		st.set_normal(n)
		st.add_vertex(p)
