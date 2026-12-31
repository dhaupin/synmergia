## RigStruct - the runtime side of the rig / clip / emote contract.
##
## WHAT THIS IS: one reader for `res://rigstruct/*.json`, which is the neutral
## spec (skeleton, clips, emotes) shared by the Blender builder and the
## validator. rigstruct is written to be liftable out of this game later, so
## the neutral documents and `validate.py` import nothing from `game/`; this
## file is the Godot adapter, and the ONLY place game code reads them.
##
## WHY THE JSON IS THE SOURCE AND NOT A .tres MIRROR: a second copy would let
## the Blender side and the runtime disagree about a bone name while both
## files look right. The validator grades the .glb against these documents;
## a mirrored .tres would be a third party to that argument.
##
## REFUSALS ARE NAMED. `bone()`, `clip()` and `emote()` return an empty
## Dictionary for an unknown id and record why in `last_refusal`, because a
## silent {} is how "the emote did nothing" becomes a bug report about a
## player instead of about the data.
extends RefCounted
class_name RigStruct

const SPEC_ROOT: String = "res://rigstruct/"

static var _instance: RigStruct

var skeleton: Dictionary = {}
var clips: Dictionary = {}
var emotes: Dictionary = {}
var last_refusal: String = ""
## Shape problems found while loading. Empty means the spec is internally
## consistent (parents resolve, every clip bone and emote clip exists).
var errors: PackedStringArray = PackedStringArray()


static func get_instance() -> RigStruct:
	if _instance == null:
		_instance = RigStruct.new()
	return _instance


## Drop the cached spec (a test that edits a JSON, or a hot reload).
static func reset() -> void:
	_instance = null


func _init() -> void:
	skeleton = _read_json("skeleton.json")
	clips = _read_json("clips.json")
	emotes = _read_json("emotes.json")
	_check_shape()


func _read_json(file_name: String) -> Dictionary:
	var path := SPEC_ROOT + file_name
	if not FileAccess.file_exists(path):
		errors.append("missing spec document: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		errors.append("%s is not a JSON object" % path)
		return {}
	return parsed as Dictionary


## The spec must be consistent with ITSELF before any asset is graded
## against it: one root, every parent and fit bone is a bone, every clip
## bone exists, every emote clip exists.
func _check_shape() -> void:
	var names := bone_names()
	if names.is_empty():
		errors.append("skeleton.json names no bones")
		return
	var seen := {}
	var roots := 0
	for b in skeleton.get("bones", []):
		var n := str(b.get("name", ""))
		if n.is_empty():
			errors.append("a bone has no name")
			continue
		if seen.has(n):
			errors.append("duplicate bone name '%s'" % n)
		seen[n] = true
		var par: Variant = b.get("parent")
		if par == null:
			roots += 1
		elif not seen.has(str(par)) and not names.has(str(par)):
			errors.append("bone '%s' names parent '%s' which is not a bone" % [n, str(par)])
	if roots != 1:
		errors.append("skeleton must have exactly one root bone (found %d)" % roots)
	for key in skeleton.get("fit_bones", {}).keys():
		var target := str(skeleton["fit_bones"][key])
		if not names.has(target):
			errors.append("fit_bones.%s names '%s', which is not a bone" % [key, target])
	var mirror: Dictionary = skeleton.get("mirror", {})
	if not mirror.is_empty():
		var opposite: Dictionary = mirror.get("opposite", {})
		if opposite.is_empty():
			errors.append("skeleton.json mirror block has no 'opposite' map")
		for suffix in opposite.keys():
			var other := str(opposite[suffix])
			if not opposite.has(other):
				errors.append("mirror '%s' -> '%s' is not symmetric (no '%s' key)" % [suffix, other, other])
			elif str(opposite[other]) != str(suffix):
				errors.append("mirror '%s' -> '%s' does not map back to '%s'" % [suffix, other, suffix])
	for group in mirror.get("sides", []):
		var paired := 0
		for n in names:
			if str(n).ends_with(str(group)):
				paired += 1
		if paired == 0:
			errors.append("mirror side '%s' names no bone in the canon" % str(group))
	var clip_ids := clip_ids()
	for c in clips.get("clips", []):
		var cid := str(c.get("id", ""))
		if cid.is_empty():
			errors.append("a clip has no id")
		for bn in c.get("bones", []):
			if not names.has(str(bn)):
				errors.append("clip '%s' animates '%s', which is not a bone" % [cid, str(bn)])
		var frames: Array = c.get("frames", [])
		if frames.size() != 2 or float(frames[0]) >= float(frames[1]):
			errors.append("clip '%s' frames must be [first, last] ascending (got %s)" % [cid, str(frames)])
		var kind := str(c.get("kind", ""))
		if kind != "loop" and kind != "hold" and kind != "one_shot":
			errors.append("clip '%s' kind must be 'loop', 'hold' or 'one_shot' (got '%s')" % [cid, kind])
		if (kind == "one_shot" or kind == "hold") and int(c.get("priority", 0)) <= 0:
			errors.append("clip '%s' is a %s with no priority" % [cid, kind])
		if kind == "loop" and c.get("locomotion", {}).is_empty():
			errors.append("clip '%s' is a loop with no locomotion band" % cid)
		# A hold is a looping pose, so it MUST say how it ends -- a pose with
		# no way out is a body stuck in a dance until it is hit.
		if kind == "hold" and not c.has("ends_on_move"):
			errors.append("clip '%s' is a hold with no ends_on_move" % cid)
		# A seat names the bone the pad meets; a typo there would silently put
		# the rider at the model origin, so it is refused by name.
		if c.has("mount_seat"):
			var seat: Dictionary = c.get("mount_seat", {})
			if not names.has(str(seat.get("anchor_bone", ""))):
				errors.append("clip '%s' seats on '%s', which is not a bone" % [cid, str(seat.get("anchor_bone", ""))])
			if float(seat.get("clearance_m", 0.0)) < 0.0:
				errors.append("clip '%s' has a negative seat clearance" % cid)
			if float(seat.get("blend_s", 0.0)) < 0.0:
				errors.append("clip '%s' has a negative seat blend" % cid)
			if seat.has("base_width_m") and float(seat.get("base_width_m", 0.0)) <= 0.0:
				errors.append("clip '%s' authors a seat base_width_m that is not > 0" % cid)
	_check_locomotion_bands()
	for e in emotes.get("emotes", []):
		var eid := str(e.get("id", ""))
		var clip := str(e.get("clip", ""))
		if eid.is_empty():
			errors.append("an emote has no id")
		if not clip_ids.has(clip):
			errors.append("emote '%s' names clip '%s', which the clip catalog does not define" % [eid, clip])
		if float(e.get("cooldown_s", 0.0)) < 0.0:
			errors.append("emote '%s' has a negative cooldown" % eid)
		if str(e.get("line", "")).is_empty():
			errors.append("emote '%s' has no chat line" % eid)
		# An aimed verb without its aimed phrasing would fall back to the solo
		# line and read as if nobody was addressed.
		if bool(e.get("targetable", false)) and str(e.get("line_target", "")).is_empty():
			errors.append("emote '%s' is targetable but has no line_target" % eid)
		if not bool(e.get("targetable", false)) and not str(e.get("line_target", "")).is_empty():
			errors.append("emote '%s' has a line_target but is not targetable" % eid)


func bone_names() -> PackedStringArray:
	var out := PackedStringArray()
	for b in skeleton.get("bones", []):
		out.append(str(b.get("name", "")))
	return out


func bone(bone_id: String) -> Dictionary:
	for b in skeleton.get("bones", []):
		if str(b.get("name", "")) == bone_id:
			return b
	_refuse("unknown bone '%s' (the canon has %d bones; see res://rigstruct/skeleton.json)" % [
		bone_id, bone_names().size()])
	return {}


## The bone a piece of gear of this kind attaches to, or "" plus a refusal.
func fit_bone(slot: String) -> String:
	var fit: Dictionary = skeleton.get("fit_bones", {})
	if not fit.has(slot):
		_refuse("unknown fit slot '%s' (known: %s)" % [slot, ", ".join(fit.keys())])
		return ""
	var b := str(fit[slot])
	if not bone_names().has(b):
		_refuse("fit slot '%s' names bone '%s', which the canon does not have" % [slot, b])
		return ""
	return b


## The opposite-sided bone for a piece that comes in two ("clavicle_l" ->
## "clavicle_r"). The convention is OWNED BY THE SPEC (skeleton.json "mirror"),
## never by gear code or a string map in a caller -- a rig that names its sides
## differently changes this document, not three mount sites. "" plus a refusal
## when the bone is not sided or the opposite is not a canon bone.
func mirror_bone(bone_id: String) -> String:
	var spec: Dictionary = skeleton.get("mirror", {})
	if spec.is_empty():
		_refuse("skeleton.json declares no mirror convention, so '%s' has no opposite to mount on" % bone_id)
		return ""
	var opposite: Dictionary = spec.get("opposite", {})
	if opposite.is_empty():
		_refuse("skeleton.json mirror block has no 'opposite' map")
		return ""
	for suffix in opposite.keys():
		var tail := str(suffix)
		if not bone_id.ends_with(tail) or bone_id.length() <= tail.length():
			continue
		var mirrored := bone_id.substr(0, bone_id.length() - tail.length()) + str(opposite[tail])
		if not bone_names().has(mirrored):
			_refuse("'%s' mirrors to '%s', which the canon does not have" % [bone_id, mirrored])
			return ""
		return mirrored
	_refuse("bone '%s' is not sided (%s), so a paired piece cannot mount twice on it" % [
		bone_id, ", ".join(PackedStringArray(opposite.keys()))])
	return ""


func clip_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for c in clips.get("clips", []):
		out.append(str(c.get("id", "")))
	return out


func clip(clip_id: String) -> Dictionary:
	for c in clips.get("clips", []):
		if str(c.get("id", "")) == clip_id:
			return c
	_refuse("unknown clip '%s' (canon: %s)" % [clip_id, ", ".join(clip_ids())])
	return {}


func emote_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for e in emotes.get("emotes", []):
		out.append(str(e.get("id", "")))
	return out


func emote(emote_id: String) -> Dictionary:
	for e in emotes.get("emotes", []):
		if str(e.get("id", "")) == emote_id:
			return e
	_refuse("unknown emote '%s' (known: %s)" % [emote_id, ", ".join(emote_ids())])
	return {}


## The emote's chat verb ("waves"), for the message line. "" when unknown.
func emote_label(emote_id: String) -> String:
	var e := emote(emote_id)
	return str(e.get("label", "")) if not e.is_empty() else ""


func _refuse(message: String) -> void:
	last_refusal = message
	var tree := Engine.get_main_loop() as SceneTree
	var gl: Node = tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
	if gl != null and gl.has_method("warn"):
		gl.warn("RigStruct: " + message)
	else:
		push_warning("RigStruct: " + message)

## The locomotion contract must tile 0..infinity with no gap and no overlap:
## a speed that falls in a gap selects nothing, and a silent nothing is the
## defect this document exists to prevent.
func _check_locomotion_bands() -> void:
	var bands: Array = []
	for c in clips.get("clips", []):
		if str(c.get("kind", "")) != "loop":
			continue
		var band: Dictionary = c.get("locomotion", {})
		if band.is_empty():
			continue
		bands.append({"id": str(c.get("id", "")),
			"lo": float(band.get("speed_min", 0.0)), "hi": band.get("speed_max")})
	if bands.is_empty():
		errors.append("no loop clip carries a locomotion band")
		return
	bands.sort_custom(func(a, b): return a["lo"] < b["lo"])
	if absf(float(bands[0]["lo"])) > 0.0001:
		errors.append("locomotion bands start at %.2f m/s, not 0" % float(bands[0]["lo"]))
	for i in bands.size():
		var b: Dictionary = bands[i]
		if b["hi"] == null:
			if i != bands.size() - 1:
				errors.append("locomotion band '%s' has no upper bound but is not the last" % b["id"])
			continue
		if float(b["hi"]) <= float(b["lo"]):
			errors.append("locomotion band '%s' ends (%.2f) at or below where it starts (%.2f)" % [
				b["id"], float(b["hi"]), float(b["lo"])])
		if i + 1 < bands.size() and absf(float(bands[i + 1]["lo"]) - float(b["hi"])) > 0.0001:
			errors.append("locomotion bands '%s' and '%s' do not meet (%.2f vs %.2f)" % [
				b["id"], bands[i + 1]["id"], float(b["hi"]), float(bands[i + 1]["lo"])])


## The loop clip whose speed band covers `speed` m/s (horizontal, absolute).
## This is the ONLY selection law: an animator that writes its own thresholds
## has forked the clip catalog. "" plus a refusal when nothing covers it.
func locomotion_clip(speed: float) -> String:
	var s := absf(speed)
	for c in clips.get("clips", []):
		if str(c.get("kind", "")) != "loop":
			continue
		var band: Dictionary = c.get("locomotion", {})
		if band.is_empty():
			continue
		var lo := float(band.get("speed_min", 0.0))
		var hi_raw: Variant = band.get("speed_max")
		var hi := INF if hi_raw == null else float(hi_raw)
		if s >= lo and s < hi:
			return str(c.get("id", ""))
	_refuse("no locomotion clip covers %.2f m/s (bands: %s)" % [s, band_list()])
	return ""


## Human-readable bands, for a refusal that can be read without the JSON.
func band_list() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for c in clips.get("clips", []):
		if str(c.get("kind", "")) != "loop":
			continue
		var band: Dictionary = c.get("locomotion", {})
		if band.is_empty():
			continue
		var hi_raw: Variant = band.get("speed_max")
		parts.append("%s %.1f..%s" % [str(c.get("id", "")), float(band.get("speed_min", 0.0)),
			("inf" if hi_raw == null else "%.1f" % float(hi_raw))])
	return ", ".join(parts)


## The clip's kind: "loop", "hold" or "one_shot" ("" plus a refusal).
func clip_kind(clip_id: String) -> String:
	var c := clip(clip_id)
	if c.is_empty():
		return ""
	return str(c.get("kind", ""))


## A looping POSE (a dance, a sit) that is not a locomotion state.
func is_hold(clip_id: String) -> bool:
	return clip_kind(clip_id) == "hold"


## Does this hold end when the body walks? Reads the clip catalog; "" for a
## kind that cannot hold a pose answers false (never a silent true).
func hold_ends_on_move(clip_id: String) -> bool:
	var c := clip(clip_id)
	if c.is_empty() or str(c.get("kind", "")) != "hold":
		return false
	return bool(c.get("ends_on_move", false))


## The seat a MOUNTED body holds this pose at, or {} when the clip authors
## none (a dance is not a seat). `anchor_bone` is the bone the pad meets,
## `clearance_m` is how far that bone's own flesh reaches below it (the pelvis
## bottom), and `blend_s` is how long the pose takes to settle. ONE reader: the
## seat law (GlobeWorldPlayer._seat_species_model) and its probes.
func mount_seat(clip_id: String) -> Dictionary:
	var c := clip(clip_id)
	if c.is_empty():
		return {}
	var seat: Dictionary = c.get("mount_seat", {})
	if seat.is_empty():
		return {}
	if not bone_names().has(str(seat.get("anchor_bone", ""))):
		_refuse("clip '%s' seats on '%s', which is not a bone" % [clip_id, str(seat.get("anchor_bone", ""))])
		return {}
	return seat


## The saddle width the seat pose was AUTHORED for, in metres: the knee span
## the shipped clip bakes. A mount's own `ModelData.seat_width_m` is measured
## against this, so the splay is a delta from the pose and not from a guess.
## A seat record that authors none answers SeatSplay's default (one number).
func seat_base_width() -> float:
	var clip := seat_clip()
	if clip.is_empty():
		return SeatSplay.DEFAULT_BASE_WIDTH_M
	var seat := mount_seat(clip)
	var w := float(seat.get("base_width_m", 0.0))
	return w if w > 0.0 else SeatSplay.DEFAULT_BASE_WIDTH_M


## The clip the catalog marks as a MOUNT SEAT (the pose a mounted body holds),
## or "" when the catalog declares none. One source: a seat is whatever authors
## `mount_seat`, so the ride pose is never named in gameplay code.
func seat_clip() -> String:
	var found := ""
	for c in clips.get("clips", []):
		if c.has("mount_seat") and not (c.get("mount_seat", {}) as Dictionary).is_empty():
			if not found.is_empty():
				_refuse("two clips author a mount_seat ('%s' and '%s'); the seat is one pose" % [
					found, str(c.get("id", ""))])
				return ""
			found = str(c.get("id", ""))
	return found


func is_one_shot(clip_id: String) -> bool:
	var c := clip(clip_id)
	return not c.is_empty() and str(c.get("kind", "")) == "one_shot"


func one_shot_priority(clip_id: String) -> int:
	var c := clip(clip_id)
	return int(c.get("priority", 0)) if not c.is_empty() else 0


func one_shot_interrupts(clip_id: String) -> bool:
	var c := clip(clip_id)
	return bool(c.get("interrupts", false)) if not c.is_empty() else false

