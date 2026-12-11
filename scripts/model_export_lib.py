# Shared Blender -> Godot glTF export library.
#
# Extracted from gen_blacksmith_model.py when the wolf joined: the
# export-once-per-clip + stdlib-merge + NLA-slot-fixup pipeline is
# model-agnostic. Generators build body + rig + actions, then call
# export_model(...) with their clip list.
#
# Blender 3.0 glTF exporter constraints (all proven experimentally --
# full writeup in labs/prd-3d-pipeline.md section 6):
#   1. XYZ-euler bone-rotation FCurves are SILENTLY DROPPED -- key in
#      QUATERNION space.
#   2. NLA strips are ignored; only the action on animation_data.action
#      is exported -> export once per clip, then merge.
#   3. The exporter SAMPLES THE SCENE frame range -- clamp scene
#      start/end to each action's own range or clips balloon.
#   4. Single-clip exports compact keys to time 0 ->
#      fix_clip_ranges.py rewrites input accessors into NLA slots
#      (shift each UNIQUE input accessor exactly once; never trim
#      trailing zero bytes from the binary chunk).

import json
import math
import os
import struct

import bpy  # blender-only module: this lib runs inside blender scripts

TMP_ROOT = "/tmp/synmergia_models"


def _padded_json(s):
	raw = s.encode("utf-8")
	while len(raw) % 4:
		raw += b" "
	return raw


def _padded_bin(b):
	while len(b) % 4:
		b += b"\x00"
	return b


def _read_glb(path):
	with open(path, "rb") as f:
		data = f.read()
	magic, _ver, _length = struct.unpack("<III", data[:12])
	if magic != 0x46546C67:
		raise ValueError("not a glb: " + path)
	chunk_len = struct.unpack("<I", data[12:16])[0]
	js = json.loads(data[20:20 + chunk_len])
	# Bin chunk layout: [8-byte header: length + type][payload]. Slice
	# AFTER the header. Every file's payload offsets are relative to
	# the payload start; including the header here shifted every clip
	# buffer by 8 bytes and corrupted index buffers (Godot:
	# "indices_w out of bounds").
	bin_chunk = b""
	pos = 20 + chunk_len
	while pos + 8 <= len(data):
		bin_len, bin_type = struct.unpack("<II", data[pos:pos + 8])
		if bin_type == 0x004E4942:  # BIN
			bin_chunk = data[pos + 8:pos + 8 + bin_len]
			break
		pos += 8 + bin_len
	return js, bin_chunk


def _write_glb(out_path, js, bin_data):
	js_bytes = _padded_json(json.dumps(js, separators=(",", ":")))
	bin_bytes = _padded_bin(bin_data)
	total = 12 + 8 + len(js_bytes) + 8 + len(bin_bytes)
	with open(out_path, "wb") as f:
		f.write(struct.pack("<III", 0x46546C67, 2, total))
		f.write(struct.pack("<II", len(js_bytes), 0x4E4F534A))
		f.write(js_bytes)
		f.write(struct.pack("<II", len(bin_bytes), 0x004E4942))
		f.write(bin_bytes)


def _rename_single_animation(path, name):
	"""Blender 4.x's SCENE export mode writes exactly one animation, and
	calls it "Animation". The merge step and Godot's clip lookup both key
	on the authored clip name, so rewrite it here once instead of in every
	generator."""
	js, bin_data = _read_glb(path)
	anims = js.get("animations", [])
	if not anims:
		print("WARN: clip exported zero animations: " + path)
		return
	js["animations"] = [anims[0]]
	js["animations"][0]["name"] = name
	_write_glb(path, js, bin_data)


def _node_trs(node):
	"""Column-rows matrix for a glTF node's TRS (T * R * S)."""
	t = node.get("translation", [0.0, 0.0, 0.0])
	q = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
	s = node.get("scale", [1.0, 1.0, 1.0])
	x, y, z, w = q
	r = [
		[1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - z * w), 2.0 * (x * z + y * w)],
		[2.0 * (x * y + z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - x * w)],
		[2.0 * (x * z - y * w), 2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)],
	]
	return [
		[r[0][0] * s[0], r[0][1] * s[1], r[0][2] * s[2], t[0]],
		[r[1][0] * s[0], r[1][1] * s[1], r[1][2] * s[2], t[1]],
		[r[2][0] * s[0], r[2][1] * s[1], r[2][2] * s[2], t[2]],
		[0.0, 0.0, 0.0, 1.0],
	]


def _mul4(a, b):
	return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def _invert4(m):
	"""Gauss-Jordan inverse. A singular matrix here means a broken rig, so it
	raises instead of returning a guess."""
	aug = [list(m[i]) + [1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]
	for col in range(4):
		pivot = max(range(col, 4), key=lambda r: abs(aug[r][col]))
		if abs(aug[pivot][col]) < 1e-9:
			raise ValueError("singular joint matrix (col %d)" % col)
		aug[col], aug[pivot] = aug[pivot], aug[col]
		scale = aug[col][col]
		aug[col] = [v / scale for v in aug[col]]
		for r in range(4):
			if r == col:
				continue
			f = aug[r][col]
			if f != 0.0:
				aug[r] = [aug[r][c] - f * aug[col][c] for c in range(8)]
	return [row[4:] for row in aug]


def rebind_skin_bind_matrices(path):
	"""Rewrite every skin's inverseBindMatrices from the EXPORTED rest pose.

	THE DEFECT THIS FIXES (round 48). A generator poses the rig (a smithy
	stance) and then skins the parts. Blender's exporter computed the bind
	matrices against a pose that did not match the joint nodes it wrote, so
	every part's skin matrix was not identity at rest and the drawn body came
	apart: measured on npc_guard_village.glb, all 46 parts sat 1.385-1.415 m
	from where their vertices were authored, which is the scatter of boxes a
	player sees in the plaza. Nothing was wrong with the vertices (they are
	world-space and assembled); only the bind was.

	The law: at rest, joint_global * inverse_bind MUST be the identity. The
	joint nodes in the file ARE the bind pose, so the inverse bind is just the
	inverse of each joint's own global transform. One helper, every model:
a generator can no longer ship a body that stands in pieces.
	"""
	js, bin_data = _read_glb(path)
	nodes = js.get("nodes", [])
	parent = {}
	for i, n in enumerate(nodes):
		for c in n.get("children", []):
			parent[c] = i
	cache = {}

	def world(i):
		if i in cache:
			return cache[i]
		m = _node_trs(nodes[i])
		if i in parent:
			m = _mul4(world(parent[i]), m)
			cache[i] = m
		else:
			cache[i] = m
		return m

	bin_data = bytearray(bin_data)
	rewritten = 0
	for skin in js.get("skins", []):
		acc_i = skin.get("inverseBindMatrices")
		if acc_i is None:
			raise ValueError("skin has no inverseBindMatrices: " + path)
		acc = js["accessors"][acc_i]
		if acc.get("type") != "MAT4" or acc.get("componentType") != 5126:
			raise ValueError("inverseBindMatrices is not a float MAT4: " + path)
		bv = js["bufferViews"][acc["bufferView"]]
		off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
		joints = skin["joints"]
		if acc["count"] != len(joints):
			raise ValueError("inverseBindMatrices count %d != %d joints" % (acc["count"], len(joints)))
		for k, node_i in enumerate(joints):
			inv = _invert4(world(node_i))
			flat = [inv[r][c] for c in range(4) for r in range(4)]
			struct.pack_into("<16f", bin_data, off + k * 64, *flat)
		rewritten += len(joints)
	_print("REBIND: %d bind matrices rebuilt from the rest pose (%s)" % (rewritten, os.path.basename(path)))
	_write_glb(path, js, bytes(bin_data))
	return rewritten


def _print(msg):
	print(msg)


def merge_glb(base_path, clip_paths, out_path):
	"""Merge clip animations into the base GLB. All exports come from
	the same scene, so node indices match 1:1; only the animation
	buffers/accessors/samplers need re-indexing."""
	base_js, base_bin = _read_glb(base_path)
	# NOTE: never strip trailing zeros from a binary chunk -- a real
	# accessor can end in 0x00 bytes (e.g. index 0). The chunk length
	# is already 4-aligned; use it verbatim.
	if "animations" not in base_js:
		base_js["animations"] = []

	for clip_path in clip_paths:
		js, cbin = _read_glb(clip_path)
		anims = js.get("animations", [])
		if not anims:
			print("WARN: clip exported zero animations: " + clip_path)
			continue
		# re-index accessors/bufferViews from the clip into the base
		node_map = {}  # clip node idx -> base node idx (by name)
		base_by_name = {n.get("name", ""): i for i, n in enumerate(base_js["nodes"])}
		for ci, cn in enumerate(js["nodes"]):
			node_map[ci] = base_by_name.get(cn.get("name", ""), 0)
		acc_off = len(base_js["accessors"])
		bv_off = len(base_js["bufferViews"])
		bin_off = len(base_bin)
		for bv in js.get("bufferViews", []):
			nbv = dict(bv)
			nbv["buffer"] = 0
			nbv["byteOffset"] = bv.get("byteOffset", 0) + bin_off
			base_js["bufferViews"].append(nbv)
		for acc in js.get("accessors", []):
			nacc = dict(acc)
			nacc["bufferView"] = acc.get("bufferView", 0) + bv_off
			base_js["accessors"].append(nacc)
		base_bin += cbin
		for anim in anims:
			nanim = {"name": anim.get("name", "clip"), "samplers": [], "channels": []}
			for s in anim.get("samplers", []):
				ns = dict(s)
				ns["input"] = s["input"] + acc_off
				ns["output"] = s["output"] + acc_off
				nanim["samplers"].append(ns)
			for ch in anim.get("channels", []):
				nch = dict(ch)
				nch["sampler"] = ch["sampler"]  # sampler idx is local, stays
				nch["target"] = dict(ch["target"])
				if "node" in nch["target"]:
					nch["target"]["node"] = node_map.get(nch["target"]["node"], 0)
				nanim["channels"].append(nch)
			base_js["animations"].append(nanim)
		print("MERGE: +", anims[0].get("name"), len(anims), "anim(s) from", os.path.basename(clip_path))

	_write_glb(out_path, base_js, base_bin)


def _part_z_range(ob):
	lo = 1e9
	hi = -1e9
	mw = ob.matrix_world
	for v in ob.data.vertices:
		z = (mw @ v.co).z
		lo = min(lo, z)
		hi = max(hi, z)
	return lo, hi


def close_body_gaps(max_extend=0.12):
	"""Make a block body TOUCH itself.

	The parts are authored boxes; measured on the shipped bodies the union of
	their heights left real holes (guard: 0.140 m between boot and greave,
	0.165 m across the thigh, blacksmith and merchant 0.150 m at the shin). A
	gap is what a player reads as a broken body, so each gap is closed by
	growing the two parts that face it toward each other -- the lower part
	grows UP from its own base, the upper part grows DOWN from its own top,
	so feet stay on the ground and heads stay at their authored height. Long
	props (a spear, a staff) are skipped: they span the body on purpose.
	"""
	parts = []
	for ob in bpy.data.objects:
		if ob.type != "MESH" or not ob.modifiers:
			continue
		lo, hi = _part_z_range(ob)
		if hi - lo > 0.6:
			continue
		parts.append([lo, hi, ob])
	if not parts:
		return 0
	parts.sort(key=lambda r: r[0])
	# Union sweep: each entry is [lo, hi, lower_part, upper_part] for a hole.
	holes = []
	cur = [parts[0][0], parts[0][1], parts[0][2], parts[0][2]]
	for lo, hi, ob in parts[1:]:
		if lo > cur[1] + 0.005:
			holes.append(cur + [lo, ob])
			cur = [lo, hi, ob, ob]
		elif hi > cur[1]:
			cur[1] = hi
			cur[3] = ob
	closed = 0
	for lo, hi, lower, _upper, next_lo, next_ob in holes:
		gap = next_lo - hi
		if gap <= 0.0 or gap > 0.6:
			continue
		ext = min(gap / 2.0 + 0.01, max_extend)
			# The lower part grows UP from its base; the upper part grows DOWN
			# from its top. Same law, one anchor per part.
		for ob, anchor in ((lower, lo), (next_ob, _part_z_range(next_ob)[1])):
			plo, phi = _part_z_range(ob)
			span = phi - plo
			if span <= 0.001:
				continue
			factor = (span + ext) / span
			for v in ob.data.vertices:
				v.co.z = anchor + (v.co.z - anchor) * factor
			ob.data.update()
		closed += 1
	print("CLOSE: %d part(s) grown to close %d body hole(s)" % (closed, len(holes)))
	return closed


def prepare_for_export(rig_name):
	"""Make the bind pose, the exported rest pose and the vertex data agree.

	THE DEFECT THIS FIXES (round 48). A part mesh kept its placement in the
	OBJECT transform and its vertices in part-local space. glTF skinning has
	one inverse-bind per JOINT, so several parts bound to one bone cannot each
	carry their own offset: the exporter then wrote joint nodes in the POSED
	stance while its inverse binds came from the unposed rest, and the draw
	scattered every part by the pose delta (measured: 1.385-1.415 m on the
	guard, which is the pile of boxes a player sees in the plaza).

	The law: at rest, joint_global * inverse_bind MUST be identity, and the
	vertices MUST already sit where the body is. So, once, before export:
	  1. apply the stance as the armature's REST pose (the bind IS the pose);
	  2. apply each part's armature deform and object transform into its mesh
	     data, then re-add the modifier so the exporter still sees a skin;
	  3. (rebind_skin_bind_matrices) rewrite every inverse bind from that rest.
	"""
	arm = bpy.data.objects.get(rig_name)
	if arm is None or arm.type != "ARMATURE":
		raise ValueError("prepare_for_export: no armature named " + str(rig_name))
	bpy.ops.object.mode_set(mode="OBJECT")
	bpy.ops.object.select_all(action="DESELECT")
	arm.select_set(True)
	bpy.context.view_layer.objects.active = arm
	# 1) the pose the generator authored becomes the rest pose.
	bpy.ops.object.mode_set(mode="POSE")
	bpy.ops.pose.select_all(action="SELECT")
	bpy.ops.pose.armature_apply(selected=False)
	bpy.ops.object.mode_set(mode="OBJECT")

		# 2) bake the deform and the placement into every part's vertices.
	baked = 0
	meshes = [ob for ob in bpy.data.objects if ob.type == "MESH"]
	for ob in meshes:
		mod = None
		for m in list(ob.modifiers):
			if m.type == "ARMATURE":
				mod = m
				break
		# Name the modifier BEFORE applying it: modifier_apply frees the
		# struct, and reading mod.name afterwards is a use-after-free that
		# usually returns the old name and occasionally returns garbage
		# (round 49: "UnicodeDecodeError: 0xcd" while baking the herbalist).
		mod_name = mod.name if mod is not None else ""
		bpy.ops.object.select_all(action="DESELECT")
		ob.select_set(True)
		bpy.context.view_layer.objects.active = ob
		if mod is not None:
			bpy.ops.object.modifier_apply(modifier=mod_name)
		if ob.data.users > 1:
			ob.data = ob.data.copy()
		from mathutils import Matrix
		mw = ob.matrix_world.copy()
		ob.data.transform(mw)
		ob.data.update()
		ob.matrix_world = Matrix.Identity(4)
		if mod_name:
			fresh = ob.modifiers.new(mod_name, "ARMATURE")
			fresh.object = arm
		baked += 1
	print("PREPARE: pose applied as rest, %d part meshes baked to world space" % baked)
	close_body_gaps()


def export_model(rig_name, out_path, clip_names, clip_starts, base_out=None, clip_dir=None):
	"""Export the skinned model once per animation clip, merge the
	single-animation GLBs, then place clips in their NLA time slots.

	rig_name:    name of the armature object in the scene
	out_path:    final .glb path (in-repo; the filename IS the registry)
	clip_names:  action names to export, e.g. ["idle", "walk"]
	clip_starts: {clip_name: start_seconds} NLA slot layout
	base_out/clip_dir: optional intermediate paths (default /tmp).

	Returns out_path.
	"""
	prepare_for_export(rig_name)
	base_out = base_out or os.path.join(TMP_ROOT, "_base.glb")
	clip_dir = clip_dir or os.path.join(TMP_ROOT, "_clips")
	os.makedirs(os.path.dirname(base_out), exist_ok=True)
	os.makedirs(os.path.dirname(out_path), exist_ok=True)
	os.makedirs(clip_dir, exist_ok=True)

	bpy.ops.object.select_all(action="DESELECT")
	for ob in bpy.data.objects:
		if ob.type in {"ARMATURE", "MESH"}:
			ob.select_set(True)
	bpy.context.view_layer.objects.active = bpy.data.objects[rig_name]

	# 1) base export (no animations) -- the mesh/skin/material payload
	bpy.ops.export_scene.gltf(
		filepath=base_out,
		export_format="GLB",
		export_yup=True,
		export_animations=False,
		export_apply=True,
		export_skins=True,
		export_morph=False,
		export_current_frame=False,
	)

	# 2) one export per clip: the exporter only writes the action
	#    currently on animation_data.action (NLA strips are ignored).
	#    It also SAMPLES THE SCENE frame range, so clamp scene_start/end
	#    to the action's own range or clips balloon.
	clip_paths = []
	adt = bpy.data.objects[rig_name].animation_data
	scene = bpy.context.scene
	for clip in clip_names:
		act = bpy.data.actions[clip]
		adt.action = act
		fr = act.frame_range
		scene.frame_start = int(math.floor(fr[0]))
		scene.frame_end = int(math.ceil(fr[1]))
		path = os.path.join(clip_dir, clip + ".glb")
		bpy.ops.export_scene.gltf(
			filepath=path,
			export_format="GLB",
			export_yup=True,
			export_animations=True,
			# Blender 4.x offers no mode that exports ONLY the assigned
			# action: ACTIONS writes every action on the armature and
			# ACTIVE_ACTIONS writes all actions on the active object (both
			# measured on 4.2 -- the merge then yields idle+walk twice).
			# SCENE writes exactly one animation of the clamped frame
			# range, which is what this loop assumes; its default name
			# ("Animation") is rewritten to the clip name below.
			export_animation_mode="SCENE",
			export_apply=True,
			export_skins=True,
			export_morph=False,
			export_current_frame=False,
		)
		clip_paths.append(path)
		adt.action = None
		_rename_single_animation(path, clip)


	# 3) merge into the final .glb
	merge_glb(base_out, clip_paths, out_path)

	# 4) place clips in their NLA time slots (stdlib post-processor;
	#    single-clip exports compact keys to time 0).
	import subprocess
	import sys as _sys
	repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
	try:
		subprocess.run([
			_sys.executable if _sys.executable else "python3",
			os.path.join(repo_root, "scripts", "fix_clip_ranges.py"),
			out_path,
		], check=True)
	except Exception as e:
		print("WARN: fix_clip_ranges failed (%s) -- run it manually" % e)

	# 5) rebuild the skin bind from the rest pose the file actually carries.
	#    Without this a posed rig exports parts that fly metres from the body
	#    at rest (see rebind_skin_bind_matrices).
	rebind_skin_bind_matrices(out_path)

	print("EXPORT_MODEL_OUT=" + out_path)
	return out_path


def key_quat(arm, pb_name, frames):
	"""Key a pose bone's rotation in QUATERNION space (euler FCurves are
	dropped by the exporter). frames: [(frame, xyz_euler_radians)]."""
	from mathutils import Euler
	pb = arm.pose.bones[pb_name]
	pb.rotation_mode = "QUATERNION"
	for f, rot in frames:
		pb.rotation_quaternion = Euler(rot, "XYZ").to_quaternion()
		pb.keyframe_insert(data_path="rotation_quaternion", frame=f)


def make_action(arm, name):
	# Fresh action per clip. NEVER nla.bake between clips: baking
	# samples the evaluated pose and pollutes the next clip with the
	# previous clip's keys on every bone.
	if arm.animation_data is None:
		arm.animation_data_create()
	act = bpy.data.actions.new(name)
	arm.animation_data.action = act
	return act
