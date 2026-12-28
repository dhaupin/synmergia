## Waystone -- the Haven plaza's sky tally, the Concord loop's reading stone.
##
## The Ancient Door (payoff) and the Concord Stone (record an insight) are
## the two E-stops of the Skyward Concord loop (labs/prd-psy.md sec 6).
## The Haven Waystone is the loop's guide at the plaza's open edge: press E
## and it reads the live tally from SignService -- how many of today's four
## glyphs the tribe has shared, the current window's Sign, and whether
## tomorrow's Ancient has been unlocked. It changes NO state (one gaze per
## window stays the Concord Stone's price), so it cannot replace either.
##
## Interaction: walk up, press E (the globe body's _try_interact resolves
## the "waystones" group the same way it resolves "ancient_doors" and
## "concord_stones").
##
## Visual: the sculta-built `waystone` ModelData prop (data/models/props/
## waystone.glb, 7 parts, 3 PBR materials) mounted through DataService, a
## cyan rune halo that holds steady when the code is whole, and a
## PropCollider PropBody sized from the model's own meshes.
extends Node3D

const SkyLaw = preload("res://core/world/sky_law.gd")

## Range at which E resolves this waystone (mirrors ancient_doors and
## concord_stones; the globe body's _nearest_in_group uses its own 4 m).
const INTERACT_RANGE: float = 4.0

@export var display_name: String = "Waystone"
## The prop is a REGISTRY mesh (labs/prd-models.md): one ModelData record
## names the asset; no GLB path lives here.
@export var model_id: String = "waystone"

var _halo: OmniLight3D = null
var _pulse_time: float = 0.0
## The PropBody PropCollider attached from the model's own bounds.
var _body: StaticBody3D = null


func _ready() -> void:
	add_to_group("waystones")
	_build_visuals()


func _process(delta: float) -> void:
	if _halo == null:
		return
	_pulse_time += delta
	if SignService != null and SignService.is_ancient_unlocked(SignService.current_day_index() + 1):
		# The code is whole: the halo holds a steady bright ring.
		_halo.light_energy = 1.05
	else:
		_halo.light_energy = 0.6 + 0.15 * sin(_pulse_time * 1.2)


## Resolve the ModelData record through the live DataService (the same door
## MarkerBody.resolve_model reads). Null when the autoload is absent.
static func resolve_model(id: String) -> ModelData:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var ds: Node = (loop as SceneTree).root.get_node_or_null("DataService")
		if ds != null and ds.has_method("get_model"):
			return ds.get_model(id)
	return null


## Player pressed E at this waystone. Read-only: SignService owns the sky
## state; the waystone only reports it in the {ok, reason, message}
## contract the other Concord props share.
func try_interact(_player) -> Dictionary:
	if SignService == null:
		return {"ok": false, "reason": "SignService missing", "message": "The waystone is dark."}
	var glyphs: Array[String] = SignService.get_revealed_glyphs()
	var known := 0
	for g in glyphs:
		if g != "?":
			known += 1
	var w: Dictionary = SignService.get_current_window()
	var tomorrow: int = SignService.current_day_index() + 1
	if SignService.is_ancient_unlocked(tomorrow):
		return {
			"ok": true,
			"reason": "code_whole",
			"message": "The waystone burns steady: the sky's code is whole. The Ancient is unlocked.",
		}
	var sign_name := str(w.get("sign_name", ""))
	if bool(w.get("revealed", false)):
		return {
			"ok": true,
			"reason": "shared",
			"message": "The waystone reads the tally: %d of 4 glyphs known. %s is shared knowledge." % [known, sign_name],
		}
	var watchers := int(w.get("observers", 0))
	var need := int(w.get("reveal_threshold", 3))
	var more: int = maxi(need - watchers, 0)
	return {
		"ok": true,
		"reason": "waiting",
		"message": "The waystone reads the tally: %d of 4 glyphs known. %s waits for %d more watchers." % [known, sign_name, more],
	}


## Prompt shown by proximity UI / context menus (mirrors AncientDoor).
func get_interaction_prompt() -> String:
	return "[E] Read the waystone"


## Mount the registry model, add the rune halo, and attach the solid body.
## A missing record/asset is a NAMED warning and a bare stand (the 1 m
## PropCollider stub keeps it solid), never a crash.
func _build_visuals() -> void:
	var model: ModelData = resolve_model(model_id)
	if model == null or model.asset_path.is_empty() or not ResourceLoader.exists(model.asset_path):
		push_warning("Waystone: model '%s' is missing (ModelData record or asset)" % model_id)
	else:
		var packed := load(model.asset_path) as PackedScene
		if packed == null:
			push_warning("Waystone: asset is not a PackedScene: %s" % model.asset_path)
		else:
			var inst: Node = packed.instantiate()
			if inst == null:
				push_warning("Waystone: asset would not instantiate: %s" % model.asset_path)
			else:
				inst.name = "Model"
				add_child(inst)
				inst.scale = Vector3.ONE * maxf(model.scale, 0.001)
	# Soft cyan halo at the rune ring (y 1.35 m) so the threshold reads at dusk.
	_halo = OmniLight3D.new()
	_halo.name = "RuneHalo"
	_halo.light_color = Color(0.45, 0.85, 0.95)
	_halo.light_energy = 0.7
	_halo.omni_range = 4.5
	# Drop out of the light list past the halo's own reach (T097 idle lights).
	SkyLaw.fade_omni(_halo)
	_halo.position = Vector3(0, 1.35, 0)
	add_child(_halo)
	# The solid body, sized from the model's own meshes (PropCollider's AABB
	# union, prop-local). _ready() runs in-tree, so the union resolves now.
	_body = PropCollider.attach(self)
