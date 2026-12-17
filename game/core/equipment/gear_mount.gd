## GearMount - the gear-fit law: ONE authored asset, scaled to whichever body
## wears it -- mounted once, or TWICE for a piece that comes in twos.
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
##
## A PAIR (boots, pauldrons, bracers) is one asset and `item.gear_pair`: the same
## instance is mounted on `attach_bone` and again on its MIRROR, and the mirror
## convention is the skeleton spec's (`rigstruct/skeleton.json` "mirror"), read
## through `RigStruct.mirror_bone` -- not a string map in this file. Both sides
## take the SAME profile ratio, because they are the same body.

extends RefCounted
class_name GearMount

const ItemSchema = preload("res://core/schemas/item.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")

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


## Mount the item's asset on `body_root` (a mounted body model) at the scale the
## body's profile calls for. A PAIRED piece (`item.gear_pair` -- boots, pauldrons,
## bracers) mounts the SAME asset twice: on `attach_bone` and on its mirror, which
## is read from the skeleton spec's `mirror` block. One authored asset, one uniform
## scale, two bones -- never a second mesh, never a per-side offset.
## A body missing the mirror bone mounts the side it has and NAMES the missing one
## (a legless body is a mod, not a licence to draw half a pair silently).
## Returns {"node", "attachment", "nodes", "attachments", "model", "scale",
##          "ratio", "mirror_bone", "mirror_refusal"}.
static func mount(body_root: Node, item: ItemSchema, profile: BodyProfile, ds: Node) -> Dictionary:
	var out := {"node": null, "attachment": null, "nodes": [], "attachments": [],
		"model": null, "scale": 1.0, "ratio": 1.0, "mirror_bone": "", "mirror_refusal": ""}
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
	var packed := load(path) as PackedScene
	if packed == null:
		_refuse("gear model '%s' asset is not a PackedScene: %s" % [model.id, path])
		return out
	var first := _mount_on(skel, packed, str(item.attach_bone), model, float(fitted["ratio"]))
	if first.get("node", null) == null:
		return out
	out["node"] = first["node"]
	out["attachment"] = first["attachment"]
	out["nodes"].append(first["node"])
	out["attachments"].append(first["attachment"])
	out["scale"] = float(fitted["ratio"])
	if not bool(item.gear_pair):
		return out
	# A pair: the mirror bone comes from the SKELETON SPEC, not from this file.
	var rig := RigStruct.get_instance()
	var mirror := rig.mirror_bone(str(item.attach_bone))
	out["mirror_bone"] = mirror
	if mirror.is_empty():
		out["mirror_refusal"] = rig.last_refusal
		_refuse("item '%s' is a pair but %s -- mounted one side only" % [item.id, rig.last_refusal])
		return out
	if skel.find_bone(mirror) < 0:
		out["mirror_refusal"] = "body skeleton has no mirror bone '%s' (item '%s')" % [mirror, item.id]
		_refuse(str(out["mirror_refusal"]) + " -- mounted one side only")
		return out
	var second := _mount_on(skel, packed, mirror, model, float(fitted["ratio"]))
	if second.get("node", null) == null:
		out["mirror_refusal"] = "the mirror side would not instantiate"
		return out
	out["nodes"].append(second["node"])
	out["attachments"].append(second["attachment"])
	return out


## One side of a mount: an attachment on `bone_name` carrying its own instance of
## the SAME asset. The node name carries the bone so a pair is countable.
static func _mount_on(skel: Skeleton3D, packed: PackedScene, bone_name: String,
		model: ModelData, ratio: float) -> Dictionary:
	var out := {"node": null, "attachment": null}
	var bone_idx := skel.find_bone(bone_name)
	if bone_idx < 0:
		_refuse("body skeleton has no bone '%s' (gear model '%s')" % [bone_name, model.id])
		return out
	var inst := packed.instantiate()
	if inst == null:
		_refuse("gear model '%s' asset would not instantiate: %s" % [model.id, model.asset_path])
		return out
	var attachment := BoneAttachment3D.new()
	attachment.name = "Gear_" + str(model.id) + "_" + bone_name
	skel.add_child(attachment)
	attachment.bone_name = bone_name
	# The instance keeps the model id (each side lives under its OWN attachment,
	# and the equip path names the node by slot); the ATTACHMENT carries the bone.
	inst.name = str(model.id)
	# ONE uniform scale, derived from the body's own profile. No per-body
	# variant, no second asset, no per-slot offsets -- and the mirror side
	# takes the SAME ratio, because it is the same body.
	inst.scale = Vector3.ONE * ratio
	attachment.add_child(inst)
	# THE BODY FINISH: gear wears the same albedo lift, rim and body light
	# layer as the body it hangs on, so a blade is lit like the hand holding it.
	BodyFinish.finish(inst)
	out["node"] = inst
	out["attachment"] = attachment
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
