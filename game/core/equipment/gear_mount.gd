## GearMount - the gear-fit law: ONE authored asset, scaled to whichever body
## wears it.
##
## THE DESIGN CALL (owner, 2026-12-05): a species has male and female bodies,
## but armour and weapons are NOT doubled per body type. A gear model is
## authored once against the CANON rig; at equip time it mounts on a named
## bone and is scaled by the ratio the body's own profile reports
## (game/data/body/profiles.json, read by BodyProfile):
##
##   fit BONE    scale = profile.bone_scale(attach_bone)
##                     -- a weapon follows the arm it is held in.
##   fit GIRTH   scale = profile.scale * profile.girth_of(gear_region)
##                     -- armour follows the chest/waist/hip it wraps.
##   fit HEIGHT  scale = profile.height_m / CANON_HEIGHT_M
##                     -- a whole-body piece (a cloak) follows standing height.
##
## The asset's ORIGIN IS ITS ATTACH POINT (a weapon: the grip; armour: its own
## centre), which is what lets the fit law be one uniform scale and nothing
## per-body. A body with no profile, a bone the asset does not name, a fit mode
## nobody implements -- each refuses BY NAME and mounts nothing.

class_name GearMount
extends RefCounted

const ItemSchema = preload("res://core/schemas/item.gd")

## Every model asset lives in this tree (prd-models sec 2.4).
const MODEL_ROOT: String = "res://data/models/"


## The uniform scale this item takes on this body.
## Returns {"ratio": float, "why": String} -- `why` is "" on success.
static func fit_ratio(item: ItemSchema, profile: BodyProfile) -> Dictionary:
	if item == null:
		return {"ratio": 1.0, "why": "no item"}
	if profile == null:
		return {"ratio": 1.0, "why": "no body profile -- gear cannot guess a body's proportions"}
	if str(item.gear_model_id).is_empty():
		return {"ratio": 1.0, "why": "item '%s' authors no gear_model_id" % item.id}
	match int(item.gear_fit):
		ItemSchema.GearFit.BONE:
			if str(item.attach_bone).is_empty():
				return {"ratio": 1.0, "why": "item '%s' fits by bone but names no attach_bone" % item.id}
			return {"ratio": profile.fit_ratio_for_bone(str(item.attach_bone)), "why": ""}
		ItemSchema.GearFit.GIRTH:
			if str(item.gear_region).is_empty():
				return {"ratio": 1.0, "why": "item '%s' fits by girth but names no gear_region" % item.id}
			return {"ratio": profile.scale * profile.girth_of(str(item.gear_region)), "why": ""}
		ItemSchema.GearFit.HEIGHT:
			return {"ratio": profile.fit_ratio_height(), "why": ""}
	return {"ratio": 1.0, "why": "item '%s' names an unknown gear_fit (%d)" % [item.id, int(item.gear_fit)]}


## Mount the item's one asset on `body_root` (a mounted body model) at the
## scale the body's profile calls for.
## Returns {"node": Node3D|null, "attachment": BoneAttachment3D|null,
##          "model": ModelData|null, "scale": float, "ratio": float}.
static func mount(body_root: Node, item: ItemSchema, profile: BodyProfile, ds: Node) -> Dictionary:
	var out := {"node": null, "attachment": null, "model": null, "scale": 1.0, "ratio": 1.0}
	if body_root == null or item == null or ds == null:
		_refuse("mount needs a body root, an item and a DataService")
		return out
	var fitted := fit_ratio(item, profile)
	out["ratio"] = float(fitted["ratio"])
	if not str(fitted["why"]).is_empty():
		_refuse(str(fitted["why"]))
		return out
	if not ds.has_method("get_model"):
		_refuse("DataService has no get_model")
		return out
	var model: ModelData = ds.get_model(str(item.gear_model_id))
	if model == null:
		_refuse("item '%s' names gear_model_id '%s' with no ModelData record" % [item.id, item.gear_model_id])
		return out
	out["model"] = model
	var path := model.asset_path
	if path.is_empty() or not path.begins_with(MODEL_ROOT):
		_refuse("gear model '%s' asset must live under %s (got '%s')" % [model.id, MODEL_ROOT, path])
		return out
	if not ResourceLoader.exists(path):
		_refuse("gear model '%s' asset is missing: %s" % [model.id, path])
		return out
	var skel := _find_skeleton(body_root)
	if skel == null:
		_refuse("body has no Skeleton3D -- gear has nothing to hang from")
		return out
	var bone_idx := skel.find_bone(str(item.attach_bone))
	if bone_idx < 0:
		_refuse("body skeleton has no bone '%s' (item '%s')" % [item.attach_bone, item.id])
		return out
	var packed := load(path) as PackedScene
	if packed == null:
		_refuse("gear model '%s' asset is not a PackedScene: %s" % [model.id, path])
		return out
	var inst := packed.instantiate()
	if inst == null:
		_refuse("gear model '%s' asset would not instantiate: %s" % [model.id, path])
		return out
	var attachment := BoneAttachment3D.new()
	attachment.name = "Gear_" + str(model.id)
	skel.add_child(attachment)
	attachment.bone_name = str(item.attach_bone)
	inst.name = str(model.id)
	# ONE uniform scale, derived from the body's own profile. No per-body
	# variant, no second asset, no per-slot offsets.
	inst.scale = Vector3.ONE * float(fitted["ratio"])
	attachment.add_child(inst)
	out["node"] = inst
	out["attachment"] = attachment
	out["scale"] = float(fitted["ratio"])
	return out


static func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var f := _find_skeleton(c)
		if f != null:
			return f
	return null


static func _refuse(message: String) -> void:
	push_warning("GearMount: " + message)
	var tree := Engine.get_main_loop() as SceneTree
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
	if gl != null and gl.has_method("warn"):
		gl.warn("GearMount: " + message)
