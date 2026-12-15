# Shared vocabulary for the generated NPC bodies.
#
# Why this file exists: rounds 43-48 authored five bodies (blacksmith, guard,
# village elder, merchant general, academy trainer) as five self-contained
# generators, and each one retyped the same helpers, the same 14-bone biped
# chain and the same idle+walk keying. Four more bodies arrived in round 49
# (herbalist, ferryman, tidewright, deep warden); copying that block four more
# times would have made nine copies of ONE skeleton, so the rig, the part
# helpers, the weighting rule, the pose step and the two clips live here once.
#
# The law this keeps (labs/prd-3d-pipeline.md): every humanoid NPC shares ONE
# skeleton and ONE clip layout, so a clip authored for one body retargets to
# the others. Bone names are the guard's, verbatim.
#
# Deterministic: no rng anywhere, and box / cone / cylinder primitives only --
# UV-sphere exports are nondeterministic in this Blender build (index-buffer
# order), so a head is a box and a hood is a cone.
#
# The export itself is NOT here: it is scripts/model_export_lib.py, whose
# prepare_for_export / rebind_skin_bind_matrices pair is what makes a body
# stand as one piece (round 48). This lib only builds and then calls it.

import math

import bpy
from mathutils import Euler

import model_export_lib
import model_primitives

IDLE_START = 0.0
WALK_START = 1.6


def mat(name, color, rough=0.9, metal=0.0, emit=0.0):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = color
	bsdf.inputs["Roughness"].default_value = rough
	bsdf.inputs["Metallic"].default_value = metal
	if emit > 0.0:
		# Dormant tech reads teal in shade without lighting the scene: the
		# emission strength stays low on purpose (art-direction sec. 3).
		bsdf.inputs["Emission Color"].default_value = color
		bsdf.inputs["Emission Strength"].default_value = emit
	return m


# One owner for the box primitive: `scripts/model_primitives.py`.
#
# Round 94 moved it there, because the same `/ 2.0` scale had been retyped into
# ten generators and found three times (the hero in round 59, the nine NPC
# bodies in round 93, the enemy roster in round 94). This module re-exports it
# so every NPC generator keeps calling `nbl.box(...)` unchanged.
box = model_primitives.box


def cyl(name, r, depth, loc, rot=(0, 0, 0), verts=10, material=None):
	bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc,
	                                    rotation=rot, vertices=verts)
	o = bpy.context.active_object
	o.name = name
	if material:
		o.data.materials.append(material)
	return o


def cone(name, r1, r2, depth, loc, rot=(0, 0, 0), verts=12, material=None):
	bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=depth,
	                                location=loc, rotation=rot,
	                                vertices=verts)
	o = bpy.context.active_object
	o.name = name
	if material:
		o.data.materials.append(material)
	return o


def add_mod(obj, mod_type, **kw):
	m = obj.modifiers.new(kw.get("name", mod_type), mod_type)
	for k, v in kw.items():
		if k != "name" and hasattr(m, k):
			setattr(m, k, v)
	return m


def parent_keep(ob, par):
	mw = ob.matrix_world.copy()
	ob.parent = par
	ob.matrix_world = mw


def build_biped(rig_name):
	"""The one humanoid chain every NPC body rides, built from data.

	NOT bpy.ops.object.armature_add: that operator seeds a stray bone named
	"Bone" which ships in the GLB and trips the rigstruct bone-hygiene gate.
	"""
	arm_data = bpy.data.armatures.new(rig_name)
	arm = bpy.data.objects.new(rig_name, arm_data)
	bpy.context.scene.collection.objects.link(arm)
	bpy.context.view_layer.objects.active = arm
	arm.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	eb = arm_data.edit_bones

	def bone(name, head, tail, par=None):
		b = eb.new(name)
		b.head = head
		b.tail = tail
		if par:
			b.parent = eb[par]
		return b

	bone("root", (0, 0, 0), (0, 0.01, 0))
	bone("hips", (0, 0, 0.67), (0, 0, 0.80), "root")
	bone("spine", (0, 0, 0.80), (0, 0, 1.00), "hips")
	bone("chest", (0, 0, 1.00), (0, 0, 1.26), "spine")
	bone("neck", (0, 0, 1.26), (0, 0, 1.36), "chest")
	bone("head", (0, 0, 1.36), (0, 0, 1.58), "neck")
	bone("arm_l", (-0.30, 0, 1.20), (-0.32, 0, 0.92), "chest")
	bone("forearm_l", (-0.32, 0, 0.92), (-0.32, 0, 0.66), "arm_l")
	bone("arm_r", (0.30, 0, 1.20), (0.32, 0, 0.92), "chest")
	bone("forearm_r", (0.32, 0, 0.92), (0.32, 0, 0.66), "arm_r")
	bone("thigh_l", (-0.12, 0, 0.64), (-0.12, 0, 0.34), "hips")
	bone("shin_l", (-0.12, 0, 0.34), (-0.12, 0, 0.10), "thigh_l")
	bone("thigh_r", (0.12, 0, 0.64), (0.12, 0, 0.34), "hips")
	bone("shin_r", (0.12, 0, 0.34), (0.12, 0, 0.10), "thigh_r")

	bpy.ops.object.mode_set(mode="OBJECT")
	return arm


def seal_joints(add, m):
	"""Bridge the three joints a block biped leaves open, as geometry.

	WHY (round 85, measured): a body built from the part helpers below is a
	sound bind that still DRAWS as detached blocks, because the parts leave
	air between them. Measured on the two worst capitol bodies, in metres:
	  * a shoulder box spans x -0.355..-0.225 while the torso ends at -0.17,
	    so 55 mm of air stands between each arm and the chest;
	  * a leg box tops out at z 0.56 while the hips start at 0.61, so 50 mm
	    of air stands under the pelvis.
	That air is what a silhouette counts: connected ink islands read armory 18
	and jeweler 16 before this law, and the parts were the reason.

	Four pieces close it, each bound to the bone that must not move away:
	  * `shoulder_root_l` / `shoulder_root_r` -- a mantle over each shoulder
	    that reaches from the chest into the shoulder and upper-arm boxes;
	  * `pelvis_bridge` -- fills the gap over both thigh tops;
	  * `neck_gorget` -- seals the head to the neck (5 mm of air sat there).

	It is called AFTER a body's own parts are built, so a role prop may still
	float on purpose (a staff in a hand): ink islands are REPORTED by
	scripts/check_glb_render_frame.py, never failed on, and this law lowers
	them without touching the bind.

	`add` is the generator's `Body.add`, `m` its material dict.
	"""
	for part, bones in seal_parts(m["cloth"], m["cloth_dark"]):
		add(part, bones)


def seal_parts(m_cloth, m_dark):
	"""The same pieces, BY VALUE, as (part, bone groups) pairs.

	WHY (round 86): the nine older bodies (rounds 43-49) build their own
	`parts` list and their own weight table instead of calling a Body builder,
	so they cannot hand `seal_joints` an `add` callback without a rewrite. They
	can append these parts and register each part's bones under its name:

	    for part, bones in nbl.seal_parts(cloth, dark):
	        parts.append(part)
	        EXTRA[part.name] = bones

	The geometry is the library's, unchanged, so every body that shares the
	14-bone chain gets the same seal. A body whose own parts already close a
	joint is measured, not assumed: island counts come from
	scripts/check_glb_render_frame.py, and a body whose count RISES keeps its
	old build (the rule round 86 shipped under).

	Two tuning facts are measurements, not taste:
	  * Two roots, one per side, bound to the CHEST, so they stay put while a
	    shoulder box (bound to the arm) swings inside them. A single yoke bound
	    to chest + both arms was measured and rejected: it added a part and
	    left each arm its own island (armory 18 -> 17, the two arm masses 1466
	    and 1069 px still separate), because a vertex group spread over three
	    bones follows the AVERAGE of their poses. Each root spans x 0.12..0.32,
	    i.e. 50 mm over the torso edge and 95 mm under the shoulder box.
	  * A hand and a boot are placed so their top face MEETS the arm and the
	    leg (both at the same coordinate), and two faces that only meet leave
	    a one-pixel seam. The four fillers overlap both sides by 50 mm.
	"""
	return [
		(box("shoulder_root_l", (0.20, 0.17, 0.13), (-0.22, 0, 1.185), m_cloth), ["chest"]),
		(box("shoulder_root_r", (0.20, 0.17, 0.13), (0.22, 0, 1.185), m_cloth), ["chest"]),
		(box("pelvis_bridge", (0.36, 0.20, 0.12), (0, 0, 0.585), m_dark), ["hips", "thigh_l", "thigh_r"]),
		(box("neck_gorget", (0.15, 0.15, 0.05), (0, 0, 1.375), m_dark), ["neck", "head"]),
		(box("wrist_cuff_l", (0.10, 0.11, 0.09), (-0.31, 0, 0.695), m_dark), ["forearm_l"]),
		(box("wrist_cuff_r", (0.10, 0.11, 0.09), (0.31, 0, 0.695), m_dark), ["forearm_r"]),
		(box("ankle_ring_l", (0.15, 0.23, 0.09), (-0.12, 0.015, 0.135), m_dark), ["shin_l"]),
		(box("ankle_ring_r", (0.15, 0.23, 0.09), (0.12, 0.015, 0.135), m_dark), ["shin_r"]),
	]


def attach(parts, arm, groups):
	"""Edge-split every part, weight it by NAME to explicit bone groups, and
	bind it to the armature.

	Explicit vertex groups, never auto-weights: adjacent boxes smear, and a
	part missing from `groups` is bound to "root" on purpose so a body still
	exports whole instead of silently flying off one bone.
	"""
	for p in parts:
		add_mod(p, "EDGE_SPLIT", split_angle=0.5)
	for p in parts:
		for gname in groups.get(p.name, ["root"]):
			g = p.vertex_groups.new(name=gname)
			g.add(list(range(len(p.data.vertices))), 1.0, "REPLACE")
		parent_keep(p, arm)
		mod = p.modifiers.new("Armature", "ARMATURE")
		mod.object = arm


def pose(arm, rotations):
	"""Apply the character's stance ONCE, so the bind pose IS the stance.

	A stance baked here is the offset the clips are keyed against; leaving it
	as a live pose is what shipped bodies bound to the wrong rest (round 48).
	"""
	bpy.context.view_layer.objects.active = arm
	bpy.ops.object.mode_set(mode="POSE")
	for name, rot in rotations:
		pb = arm.pose.bones[name]
		pb.rotation_mode = "XYZ"
		pb.rotation_euler = rot
	bpy.ops.pose.armature_apply()
	bpy.ops.object.mode_set(mode="OBJECT")


def _make_action(arm, name):
	# Fresh action per clip. NEVER nla.bake between clips: baking samples the
	# evaluated pose and pollutes the next clip's keys on every bone.
	if arm.animation_data is None:
		arm.animation_data_create()
	act = bpy.data.actions.new(name)
	arm.animation_data.action = act
	return act


def animate(arm, swing=0.44, prop_bone="arm_r", prop_rest=(0.0, 0.18, 0.0)):
	"""idle (48f) + walk (32f), keyed in QUATERNION space.

	XYZ-euler bone rotation FCurves are silently dropped by the exporter, so
	every key here is a quaternion. The walk phases SAMPLE the sine at
	0, pi/2, pi, 3pi/2, 2pi -- multipliers of pi alone land on zero crossings
	and the legs never move.
	"""
	bpy.context.view_layer.objects.active = arm
	bpy.ops.object.mode_set(mode="POSE")

	def key_quat(pb_name, frames):
		pb = arm.pose.bones[pb_name]
		pb.rotation_mode = "QUATERNION"
		for f, rot in frames:
			pb.rotation_quaternion = Euler(rot, "XYZ").to_quaternion()
			pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

	idle = _make_action(arm, "idle")
	idle_keys = [
		("spine", [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))]),
		("chest", [(1, (0, 0, 0)), (24, (-0.02, 0, 0)), (48, (0, 0, 0))]),
		("head", [(1, (0, 0, 0)), (24, (0.02, 0.05, 0)), (48, (0, 0, 0))]),
	]
	if prop_bone:
		pr = prop_rest
		idle_keys.append((prop_bone, [(1, pr), (24, (pr[0] + 0.03, pr[1], pr[2])), (48, pr)]))
	for name, frames in idle_keys:
		key_quat(name, frames)
	for fc in idle.fcurves:
		for kp in fc.keyframe_points:
			kp.interpolation = "SINE"

	walk = _make_action(arm, "walk")
	phases = ((1, 0.0), (9, math.pi / 2), (17, math.pi),
	          (25, 3 * math.pi / 2), (32, 2 * math.pi))
	walk_keys = (
		("thigh_l", [(f, (swing * math.sin(p), 0, 0)) for f, p in phases]),
		("thigh_r", [(f, (-swing * math.sin(p), 0, 0)) for f, p in phases]),
		("shin_l", [(f, (max(0.0, -0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases]),
		("shin_r", [(f, (max(0.0, 0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases]),
		("arm_l", [(f, (-0.28 * math.sin(p), -0.18, 0)) for f, p in phases]),
		("hips", [(f, (0, 0.035 * math.sin(p), 0)) for f, p in phases]),
	)
	if prop_bone:
		pr = prop_rest
		walk_keys = walk_keys + (
			(prop_bone, [(f, (pr[0] - 0.08 * math.sin(p), pr[1], pr[2])) for f, p in phases]),
		)
	for name, frames in walk_keys:
		key_quat(name, frames)

	for a in (idle, walk):
		a.use_fake_user = True
	arm.animation_data.action = walk
	bpy.ops.object.mode_set(mode="OBJECT")


def export(rig_name, out_path):
	"""idle 48f, walk 32f at 30 fps -> NLA slots at 0.0 s and 1.6 s."""
	tag = rig_name.replace("rig_", "_") + "_"
	return model_export_lib.export_model(
		rig_name, out_path, ["idle", "walk"],
		{"idle": IDLE_START, "walk": WALK_START},
		base_out=model_export_lib.TMP_ROOT + "/" + tag + "base.glb",
		clip_dir=model_export_lib.TMP_ROOT + "/" + tag + "clips",
	)
