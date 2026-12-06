extends SceneTree

const ItemSchema = preload("res://core/schemas/item.gd")

## The armour asset's MEASURED canon width, in metres, at scale 1.0.
## This was 0.20 while the gear generator halved every size (scale = size/2 on
## a 1 m cube), so the authored 0.40 breastplate shipped at half its record.
## `scripts/gen_gear_models.py` now builds the authored metres and
## `test_gear_models` measures every piece against its own table, so the width
## here is 0.40 -- the number in the data, which is what a mount is graded on.
const CANON_ARMOUR_WIDTH: float = 0.40

## The canon contract every body and every piece of gear shares.
const CANON_BONES: Array[String] = [
	"root", "hips", "spine", "chest", "neck", "head",
	"clavicle_l", "upper_arm_l", "lower_arm_l", "hand_l",
	"clavicle_r", "upper_arm_r", "lower_arm_r", "hand_r",
	"thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r",
]

## Gate: the SIX playable bodies (3 species x male/female) and the gear-fit
## law that lets ONE authored weapon/armour asset dress every one of them.
##
## Legs:
##   1. six body profiles exist, are complete, and their authored height is
##      what the built mesh actually reaches (a height is a claim, not a note)
##   2. every (species, presentation) resolves to its own ModelData, asset
##      exists, and the asset carries the five canon clips
##   3. male and female of the same species really differ (mounted height and
##      girth), and both carry the SAME 20 canon bone names -- a presentation
##      is proportions on one rig, never a second skeleton
##   4. GEAR: one sword and one chest piece mount on BOTH bodies from the SAME
##      asset path; the ratio comes from the body's profile (fit BONE on
##      hand_r, fit GIRTH on chest); the grip lands on the hand bone; the
##      mounted blade width tracks the girth ratio
##   5. refusals are named and mount nothing: no profile, unknown bone, a
##      presentation with no record
##
## There is no GPU here: everything asserted is geometry, bone names and
## numbers decoded from the mounted nodes -- no pixel claims.

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _initialize() -> void:
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()

	var species := ["human", "akkan", "synthetic"]
	var pres := ["male", "female"]

	# --- 1. profiles: six, complete, and honest about height ---
	var profiles: Dictionary = BodyProfile.all()
	_check(profiles.size() == 6, "six body profiles authored (got %d)" % profiles.size())
	for sid in species:
		for ptype in pres:
			var p: BodyProfile = BodyProfile.for_body(sid, ptype)
			_check(p != null, "profile exists for %s/%s" % [sid, ptype])
			if p == null:
				continue
			_check(p.refusal() == "", "profile %s is complete (%s)" % [p.id, p.refusal()])
			_check(p.species_id == sid and p.body_type == ptype,
				"profile %s names its own species/presentation" % p.id)

	# --- 2. six records, six assets, five clips each ---
	var recs := {}
	for sid in species:
		for ptype in pres:
			var rec: ModelData = ds.get_model(BodyProfile.model_id_for(sid, ptype))
			_check(rec != null, "%s/%s resolves a ModelData (%s)" % [sid, ptype, BodyProfile.model_id_for(sid, ptype)])
			if rec == null:
				continue
			recs["%s/%s" % [sid, ptype]] = rec
			_check(ResourceLoader.exists(rec.asset_path),
				"asset exists for %s (%s)" % [rec.id, rec.asset_path.get_file()])
			var clips := []
			for state in ["idle", "walk", "attack", "emote_wave", "emote_bow"]:
				var clip := PlayerBodyModel.clip_for(rec, state)
				_check(not clip.is_empty(), "%s maps state '%s'" % [rec.id, state])
				clips.append(clip)
			_check(clips.size() == 5, "%s maps all five canon clips" % rec.id)

	# --- 3. presentations differ; the rig is the same ---
	for sid in species:
		var male_rec: ModelData = recs.get("%s/male" % sid, null)
		var female_rec: ModelData = recs.get("%s/female" % sid, null)
		if male_rec == null or female_rec == null:
			continue
		var host_m := Node3D.new()
		root.add_child(host_m)
		var m: Dictionary = PlayerBodyModel.mount_record(host_m, male_rec)
		var host_f := Node3D.new()
		root.add_child(host_f)
		var f: Dictionary = PlayerBodyModel.mount_record(host_f, female_rec)
		var hm := _mounted_height(m.get("root", null))
		var hf := _mounted_height(f.get("root", null))
		_check(hm > 0.0 and hf > 0.0, "%s: both presentations mounted (%.3f / %.3f m)" % [sid, hm, hf])
		_check(absf(hm - hf) > 0.02, "%s: the two presentations differ in height (%.3f vs %.3f m)" % [sid, hm, hf])
		var pm: BodyProfile = BodyProfile.for_body(sid, "male")
		var pf: BodyProfile = BodyProfile.for_body(sid, "female")
		if pm != null:
			_check(absf(hm - pm.height_m) / pm.height_m < 0.03,
				"%s/male measures its authored height (%.3f vs %.3f m)" % [sid, hm, pm.height_m])
		if pf != null:
			_check(absf(hf - pf.height_m) / pf.height_m < 0.03,
				"%s/female measures its authored height (%.3f vs %.3f m)" % [sid, hf, pf.height_m])
		var sk_m := _find_skel(m.get("root", null))
		var sk_f := _find_skel(f.get("root", null))
		_check(sk_m != null and sk_f != null, "%s: both bodies carry a Skeleton3D" % sid)
		if sk_m != null and sk_f != null:
			# The importer adds the armature itself as a skeleton node, so the
			# count is 20 canon bones + 1 root wrapper. What matters is that
			# both presentations carry the SAME rig and every canon bone.
			_check(sk_m.get_bone_count() == sk_f.get_bone_count(),
				"%s: both presentations use the same rig (%d / %d bones)" % [sid, sk_m.get_bone_count(), sk_f.get_bone_count()])
			var same := true
			for i in sk_m.get_bone_count():
				if sk_m.get_bone_name(i) != sk_f.get_bone_name(i):
					same = false
			_check(same, "%s: the two presentations name the same bones in the same order" % sid)
			var missing := []
			for canon_bone in CANON_BONES:
				if sk_m.find_bone(canon_bone) < 0 or sk_f.find_bone(canon_bone) < 0:
					missing.append(canon_bone)
			_check(missing.is_empty(),
				"%s: every canon bone exists on both (%s)" % [sid, "all 20" if missing.is_empty() else str(missing)])
		host_m.queue_free()
		host_f.queue_free()

	# --- 4. THE GEAR LAW: one asset, two bodies ---
	var sword := ItemSchema.new()
	sword.id = "test_sword"
	sword.gear_model_id = "gear_sword_canon"
	sword.attach_bone = "hand_r"
	sword.gear_fit = ItemSchema.GearFit.BONE
	var armour := ItemSchema.new()
	armour.id = "test_armour"
	armour.gear_model_id = "gear_armor_chest_canon"
	armour.attach_bone = "chest"
	armour.gear_fit = ItemSchema.GearFit.GIRTH
	armour.gear_region = "chest"

	var fits := {}
	var widths := {}
	for ptype in pres:
		var rec: ModelData = recs.get("human/%s" % ptype, null)
		var prof: BodyProfile = BodyProfile.for_body("human", ptype)
		if rec == null or prof == null:
			_fail("human/%s body + profile available for the gear legs" % ptype)
			continue
		var host := Node3D.new()
		root.add_child(host)
		var mounted: Dictionary = PlayerBodyModel.mount_record(host, rec)
		var body_root = mounted.get("root", null)
		var skel := _find_skel(body_root)
		var s_res: Dictionary = GearMount.mount(body_root, sword, prof, ds)
		var a_res: Dictionary = GearMount.mount(body_root, armour, prof, ds)
		# A BoneAttachment3D resolves its bone on the next transform update, so
		# the frames are part of the measurement, not politeness: without them
		# every mounted gear node still sits at the skeleton origin.
		await process_frame
		await process_frame
		if skel != null:
			skel.force_update_all_bone_transforms()
		var s_ok: bool = s_res.get("node", null) != null
		var a_ok: bool = a_res.get("node", null) != null
		_check(s_ok, "human/%s: the sword mounts on the body" % ptype)
		_check(a_ok, "human/%s: the armour mounts on the body" % ptype)
		if s_ok:
			_check(s_res["model"] == ds.get_model("gear_sword_canon"),
				"human/%s: the sword is the SAME authored asset" % ptype)
			var want: float = prof.bone_scale("hand_r")
			_check(absf(float(s_res["scale"]) - want) < 0.001,
				"human/%s: sword scale = hand_r ratio (%.4f vs %.4f)" % [ptype, float(s_res["scale"]), want])
			var hand := skel.find_bone("hand_r")
			if skel != null and hand >= 0:
				var hand_pos: Vector3 = skel.global_transform * skel.get_bone_global_pose(hand).origin
				var grip: Vector3 = (s_res["node"] as Node3D).global_position
				_check(grip.distance_to(hand_pos) < 0.01,
					"human/%s: the grip sits on the hand bone (%.4f m off)" % [ptype, grip.distance_to(hand_pos)])
		if a_ok:
			_check(a_res["model"] == ds.get_model("gear_armor_chest_canon"),
				"human/%s: the armour is the SAME authored asset" % ptype)
			var want_a: float = prof.scale * prof.girth_of("chest")
			_check(absf(float(a_res["scale"]) - want_a) < 0.001,
				"human/%s: armour scale = scale x girth(chest) (%.4f vs %.4f)" % [ptype, float(a_res["scale"]), want_a])
			# GROUND TRUTH, not profile arithmetic: the armour asset is authored
			# 0.40 m wide (scripts/gen_gear_models.py ARMOR_CHEST breastplate),
			# so the MOUNTED mesh must measure 0.40 x ratio. Comparing the two
			# profiles to each other cannot fail -- this can (a mount that
			# ignored the ratio would measure a flat 0.40 on both bodies).
			var width := _mounted_width(a_res.get("node", null))
			_check(absf(width - CANON_ARMOUR_WIDTH * float(a_res["scale"])) < 0.02,
				"human/%s: the mounted armour measures its canon width x ratio (%.3f vs %.3f m)" % [
					ptype, width, CANON_ARMOUR_WIDTH * float(a_res["scale"])])
			fits[ptype] = float(a_res["scale"])
			widths[ptype] = width
		host.queue_free()

	if fits.has("male") and fits.has("female"):
		var pm: BodyProfile = BodyProfile.for_body("human", "male")
		var pf: BodyProfile = BodyProfile.for_body("human", "female")
		var want_ratio: float = floats_ratio(pf.scale * pf.girth_of("chest"), pm.scale * pm.girth_of("chest"))
		var got_ratio: float = floats_ratio(fits["female"], fits["male"])
		_check(absf(got_ratio - want_ratio) < 0.001,
			"the same armour is %.3f x narrower on the female body, as its girth says (want %.3f)" % [got_ratio, want_ratio])
		_check(got_ratio < 0.99, "the female armour really is smaller, not identical (%.3f)" % got_ratio)
		if widths.has("male") and widths.has("female"):
			_check(widths["female"] < widths["male"],
				"the SAME armour measures narrower on the female body (%.3f vs %.3f m)" % [widths["female"], widths["male"]])

	# --- 5. named refusals ---
	var no_profile: Dictionary = GearMount.fit_ratio(sword, null)
	_check(not str(no_profile["why"]).is_empty(),
		"gear with no body profile refuses by name (%s)" % no_profile["why"])

	var ghost := ItemSchema.new()
	ghost.id = "test_ghost_bone"
	ghost.gear_model_id = "gear_sword_canon"
	ghost.attach_bone = "tail"
	ghost.gear_fit = ItemSchema.GearFit.BONE
	var host_r := Node3D.new()
	root.add_child(host_r)
	var rec_r: ModelData = recs.get("human/male", null)
	var mounted_r: Dictionary = PlayerBodyModel.mount_record(host_r, rec_r)
	var bad: Dictionary = GearMount.mount(mounted_r.get("root", null), ghost,
		BodyProfile.for_body("human", "male"), ds)
	_check(bad.get("node", null) == null, "gear on an unknown bone refuses and mounts nothing")
	host_r.queue_free()

	var missing_rec: ModelData = PlayerBodyModel.record_for_body("human", "other", ds)
	_check(missing_rec == null, "a presentation with no record refuses (no silent fallback)")
	var female_rec2: ModelData = PlayerBodyModel.record_for_body("human", "female", ds)
	_check(female_rec2 != null and female_rec2.id == "player_human_female",
		"a named presentation resolves its own record (%s)" % (female_rec2.id if female_rec2 else "null"))

	print("=== BODY PRESENTATION RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("BODY PRESENTATION RECEIPT PASSED")
		quit(0)
	else:
		push_error("BODY PRESENTATION RECEIPT FAILED")
		quit(1)


func floats_ratio(a: float, b: float) -> float:
	return 0.0 if b == 0.0 else a / b


func _mounted_height(node: Node) -> float:
	if node == null:
		return 0.0
	var lo := INF
	var hi := -INF
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			var aabb: AABB = n.get_aabb()
			var p0: Vector3 = n.global_transform * aabb.position
			var p1: Vector3 = n.global_transform * (aabb.position + Vector3(0, aabb.size.y, 0))
			lo = minf(lo, minf(p0.y, p1.y))
			hi = maxf(hi, maxf(p0.y, p1.y))
		for c in n.get_children():
			stack.append(c)
	return 0.0 if hi < lo else hi - lo


func _mounted_width(node: Node) -> float:
	"""World X extent of a mounted gear node's meshes."""
	if node == null:
		return 0.0
	var lo := INF
	var hi := -INF
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			var aabb: AABB = n.get_aabb()
			for i in 8:
				var corner := aabb.position + Vector3(
					aabb.size.x if (i & 1) else 0.0,
					aabb.size.y if (i & 2) else 0.0,
					aabb.size.z if (i & 4) else 0.0)
				var wx: float = (n.global_transform * corner).x
				lo = minf(lo, wx)
				hi = maxf(hi, wx)
		for c in n.get_children():
			stack.append(c)
	return 0.0 if hi < lo else hi - lo


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	if n == null:
		return null
	for c in n.get_children():
		var f := _find_skel(c)
		if f != null:
			return f
	return null
