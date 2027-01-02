## PlayerBodyModel - the player's species body, resolved like every other body.
##
## WHY THIS IS NOT A PLAYER SPECIAL CASE (issue #194): enemies and NPCs mount
## their model from a ModelData record through DataService, and the player
## must do exactly the same thing -- `species.model_id` -> `get_model()` ->
## `asset_path`. The only player-specific part is WHICH record: a playable
## identity is a species x class pair, so the record is the species'.
##
## Classes are verbs on a body (species.gd), so there is one model per
## species and no per-class model: class identity is gear and effects.
##
## Every failure is a NAMED refusal that leaves the scene's placeholder body
## alone -- a body that renders as a primitive is a missing asset, not a
## licence to guess a path.

extends RefCounted
class_name PlayerBodyModel

const BodyFinish = preload("res://core/world/body_finish.gd")
const SkinMerge = preload("res://core/world/skin_merge.gd")

## Every model asset lives in this tree (prd-models sec 2.4); a path
## outside it is drift, and the registry refuses it by name.
const MODEL_ROOT: String = "res://data/models/"


## The ModelData record for a species, or null with a named refusal.
static func record_for(species_id: String, ds: Node) -> ModelData:
	if ds == null or not ds.has_method("get_species"):
		_refuse("no DataService -- the body keeps its placeholder")
		return null
	var species = ds.get_species(species_id)
	if species == null:
		_refuse("species '%s' is not authored" % species_id)
		return null
	var model_id: String = str(species.model_id)
	if model_id.is_empty():
		_refuse("species '%s' authors no model_id -- the body keeps its placeholder" % species_id)
		return null
	if not ds.has_method("get_model"):
		_refuse("DataService has no get_model -- the body keeps its placeholder")
		return null
	var model: ModelData = ds.get_model(model_id)
	if model == null:
		_refuse("species '%s' names model_id '%s' with no ModelData record" % [species_id, model_id])
	return model


## Mount a species body under `parent`. Returns
## {"root": Node3D|null, "anim": AnimationPlayer|null, "model": ModelData|null}.
static func mount(parent: Node3D, species_id: String, ds: Node) -> Dictionary:
	return mount_record(parent, record_for(species_id, ds))


## The body record for a (species, presentation) pair -- the SIX bodies a
## playable identity can wear (3 species x male/female). `body_type` is
## CharacterData.body_type, the one field that carries the presentation.
##
## An EMPTY body_type is the single case allowed to fall back to the species'
## own `model_id` (a caller that has no presentation yet). A NAMED presentation
## with no record REFUSES by name: a female body must never silently wear the
## male mesh, which is exactly the kind of quiet default this repo keeps
## paying for.
static func record_for_body(species_id: String, body_type: String, ds: Node) -> ModelData:
	var wanted := body_type.strip_edges()
	if wanted.is_empty():
		return record_for(species_id, ds)
	if ds == null or not ds.has_method("get_model"):
		_refuse("no DataService -- the body keeps its placeholder")
		return null
	var model_id := BodyProfile.model_id_for(species_id, wanted)
	var model: ModelData = ds.get_model(model_id)
	if model == null:
		_refuse("body '%s' (%s) names model_id '%s' with no ModelData record" % [
			species_id, wanted, model_id])
	return model


## Mount the (species, presentation) body. Same door as mount(), one more
## field of identity.
static func mount_body(parent: Node3D, species_id: String, body_type: String, ds: Node) -> Dictionary:
	return mount_record(parent, record_for_body(species_id, body_type, ds))


## The streaming service, resolved by node so a --script harness that preloads
## this class before autoloads exist still compiles (a bare autoload identifier
## is a compile error there).
static func _stream_service() -> ModelStreamDispatcher:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("ModelStreamService") as ModelStreamDispatcher
	return null


## Mount a resolved record. Split from species resolution so a probe can
## drive the refusal paths with a record it authored itself.
static func mount_record(parent: Node3D, model: ModelData) -> Dictionary:
	var out := {"root": null, "anim": null, "model": model}
	if parent == null or model == null:
		return out
	var path: String = model.asset_path
	if path.is_empty():
		_refuse("model '%s' has an empty asset_path" % model.id)
		return out
	if not path.begins_with(MODEL_ROOT):
		_refuse("model '%s' asset_path must live under %s (got %s)" % [model.id, MODEL_ROOT, path])
		return out
	if not ModelStreamLaw.is_streamed(path) and not ResourceLoader.exists(path):
		_refuse("model '%s' asset is missing: %s" % [model.id, path])
		return out
	var svc := _stream_service()
	var packed: PackedScene = svc.packed_for(path) if svc != null else (load(path) as PackedScene)
	if packed == null:
		if svc != null and ModelStreamLaw.is_streamed(path):
			# Web streams the actor GLBs (#336): the body keeps its placeholder
			# and the caller's retry re-mounts once the bytes land.
			svc.request(path)
			out["streaming"] = true
			return out
		_refuse("model '%s' asset is not a PackedScene: %s" % [model.id, path])
		return out
	var inst := packed.instantiate()
	if inst == null:
		_refuse("model '%s' asset would not instantiate: %s" % [model.id, path])
		return out
	var root := Node3D.new()
	root.name = "ModelRoot"
	parent.add_child(root)
	inst.name = model.id
	root.add_child(inst)
	# THE BODY FINISH: albedo lift + fresnel rim + the body light layer, so the
	# camera-facing (shadow) side reads as a figure, not a black box.
	BodyFinish.finish(inst)
	# THE SKINNED FOLD: the same mount door every actor body calls, so the hero
	# body costs one draw per material instead of one per part.
	SkinMerge.fold_if_enabled(inst)
	# The model's own forward is -Z once mounted (every entity in this
	# game faces -Z), so the body does not arrive running backwards.
	root.rotation.y = PI
	var anim := find_animation_player(inst)
	if anim != null and anim.root_node.is_absolute():
		# A glTF clip targets an ABSOLUTE node path (e.g. /rig_player/
		# Skeleton3D); repoint it relative to the player so instancing
		# under any parent resolves -- the enemy's documented fix.
		anim.root_node = anim.get_parent().get_path()
	out["root"] = root
	out["anim"] = anim
	return out


## The clip name a record authors for a state ("walk"/"idle"). Empty when
## the record names none -- the caller then plays nothing rather than
## guessing a clip name that does not exist in the asset.
static func clip_for(model: ModelData, state: String) -> String:
	if model == null:
		return ""
	if not (state in model.animation_clips):
		return ""
	return str(model.animation_clips[state])


## Play the record's clip for a state if the asset really has it. Returns
## the clip played ("" when nothing did), so a caller can log the fact.
static func play(anim: AnimationPlayer, model: ModelData, state: String) -> String:
	if anim == null or not is_instance_valid(anim):
		return ""
	var wanted := clip_for(model, state)
	if wanted.is_empty():
		return ""
	if anim.current_animation == wanted:
		return wanted
	if not anim.has_animation(wanted):
		_refuse("model '%s' authors clip '%s' for '%s' but the asset has no such clip" % [
			model.id, wanted, state])
		return ""
	anim.play(wanted)
	return wanted


## The Y a named bone's ORIGIN sits at inside `root` (the ModelRoot the body
## model hangs from), in root-local metres. A rig clip keys ROTATIONS only, so
## an anchor bone's origin is the same in every pose -- which is what lets a
## seat law place a rider without waiting for an animation to settle.
## INF when the root carries no such bone.
static func bone_origin_y(root: Node3D, bone: String) -> float:
	if root == null or not is_instance_valid(root):
		return INF
	var skel := find_skeleton(root)
	if skel == null:
		return INF
	var idx := skel.find_bone(bone)
	if idx < 0:
		return INF
	var to_root: Transform3D = root.global_transform.affine_inverse()
	var pose: Transform3D = skel.get_bone_global_pose(idx)
	var world: Vector3 = to_root * (skel.global_transform * pose.origin)
	return world.y


## The model root's local Y that puts a seat pose's ANCHOR BONE on the pad:
## `pad_local_y` is where the pad's top sits in the body's own space and
## `seat` is the clip's `mount_seat` record. NAN when the anchor cannot be
## measured, so a caller keeps the standing law rather than guessing.
static func seat_root_y(root: Node3D, seat: Dictionary, pad_local_y: float) -> float:
	if seat.is_empty():
		return NAN
	var anchor_y := bone_origin_y(root, str(seat.get("anchor_bone", "")))
	if anchor_y == INF:
		return NAN
	return pad_local_y + float(seat.get("clearance_m", 0.0)) - anchor_y


## The lowest drawn point of the body model inside `root`, in root-local
## metres (the walk GlobeWorldPlayer._seat_species_model does to stand a body
## on the ground). INF when the root draws nothing.
static func lowest_y(root: Node3D) -> float:
	if root == null or not is_instance_valid(root):
		return INF
	var to_root: Transform3D = root.global_transform.affine_inverse()
	var lowest: float = INF
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
			var mi := n as MeshInstance3D
			var ab: AABB = mi.get_aabb()
			var xform: Transform3D = to_root * mi.global_transform
			for xi in [ab.position.x, ab.end.x]:
				for yi in [ab.position.y, ab.end.y]:
					for zi in [ab.position.z, ab.end.z]:
						var p: Vector3 = xform * Vector3(xi, yi, zi)
						lowest = minf(lowest, p.y)
	return lowest


## The body's skeleton -- the one finder, like find_animation_player.
static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var found := find_skeleton(c)
		if found != null:
			return found
	return null


## The body's AnimationPlayer. Public because the emote service and any
## other rig-aware surface must find it the same way -- a second finder is
## a second opinion about which node animates a body.
static func find_animation_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var found := find_animation_player(c)
		if found != null:
			return found
	return null


static func _refuse(message: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
	if gl != null and gl.has_method("warn"):
		gl.warn("PlayerBodyModel: " + message)
	else:
		push_warning("PlayerBodyModel: " + message)
