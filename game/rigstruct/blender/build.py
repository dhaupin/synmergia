"""Build a body that CONFORMS to the neutral spec, then grade it.

This is the Blender half of rigstruct: it reads `skeleton.json` and
`clips.json` and produces a skinned GLB whose bones, hierarchy and clip names
come from those documents rather than from literals in this file. The point
is not that it makes a pretty body -- it makes a body the runtime already
knows how to animate, and the fixture it builds is what proves the pipeline
(build -> export -> validate) end to end on a machine with no art in it.

USAGE (inside Blender):
    blender --background --factory-startup --python game/rigstruct/blender/build.py \
        -- --out /tmp/rigstruct_fixture/rigstruct_fixture.glb

WHY 'ACTIONS' EXPORT MODE HERE, WHEN THE GAME PIPELINE USES 'SCENE': the game
generators export one clip at a time and merge, because they need control of
NLA slot ranges (scripts/model_export_lib.py explains why). A rigstruct body
is one source scene with one action per canonical clip, so a single ACTIONS
export writes them all, named, in one file -- which is exactly what the
validator wants to grade.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Euler, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC_DIR = os.path.dirname(HERE)
FIXTURE_DIR = "/tmp/rigstruct_fixture"


def load_spec(spec_dir=SPEC_DIR):
	spec = {}
	for name in ("skeleton", "clips"):
		with open(os.path.join(spec_dir, name + ".json"), "r", encoding="utf-8") as f:
			spec[name] = json.load(f)
	return spec


def _mat(name, color, metal=0.0, rough=0.8):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = color
	bsdf.inputs["Metallic"].default_value = metal
	bsdf.inputs["Roughness"].default_value = rough
	return m


def build_armature(skeleton, height_scale=1.0, name="rig_rigstruct"):
	"""One armature, bones and parents straight out of the spec."""
	arm_data = bpy.data.armatures.new(name)
	rig = bpy.data.objects.new(name, arm_data)
	bpy.context.scene.collection.objects.link(rig)
	bpy.context.view_layer.objects.active = rig
	rig.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	eb = arm_data.edit_bones
	for b in skeleton["bones"]:
		bone = eb.new(b["name"])
		bone.head = Vector(b["head"]) * height_scale
		bone.tail = Vector(b["tail"]) * height_scale
	# Parent in a second pass: a parent may be declared after its child.
	for b in skeleton["bones"]:
		if b.get("parent"):
			eb[b["name"]].parent = eb[b["parent"]]
	bpy.ops.object.mode_set(mode="OBJECT")
	return rig


def build_parts(rig, skeleton, height_scale=1.0):
	"""One box per bone, weighted 1.0 to that bone.

	Explicit one-bone-per-part weights, never auto-weight: low-poly boxes
	sharing an auto weight smear at every joint (the lesson the blacksmith
	body taught, restated in labs/prd-3d-pipeline.md). Geometry is a
	fixture, so it is deliberately blocky -- what matters is that every
	canonical bone carries a deform group.
	"""
	mats = {
		"cloth": _mat("rs_cloth", (0.24, 0.27, 0.33, 1.0)),
		"skin": _mat("rs_skin", (0.62, 0.53, 0.44, 1.0)),
		"trim": _mat("rs_trim", (0.55, 0.62, 0.30, 1.0), 0.5, 0.4),
	}
	parts = []
	for b in skeleton["bones"]:
		if b["name"] == "root":
			continue
		head = Vector(b["head"]) * height_scale
		tail = Vector(b["tail"]) * height_scale
		length = (tail - head).length
		if length < 0.02:
			continue
		key = "skin" if b.get("role", "").startswith(("arm", "hand", "head", "leg", "foot")) else "cloth"
		if b.get("role") in ("hand_l", "hand_r", "foot_l", "foot_r"):
			key = "trim"
		mesh = bpy.data.meshes.new("part_" + b["name"])
		obj = bpy.data.objects.new("part_" + b["name"], mesh)
		bpy.context.scene.collection.objects.link(obj)
		w = min(0.10, max(0.045, length * 0.34))
		cx = (head.x + tail.x) / 2.0
		cy = (head.y + tail.y) / 2.0
		cz = (head.z + tail.z) / 2.0
		verts = []
		for sx in (-1, 1):
			for sy in (-1, 1):
				for sz in (-1, 1):
					verts.append((cx + sx * w, cy + sy * w, cz + sz * (length / 2.0)))
		faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
		mesh.from_pydata(verts, [], faces)
		mesh.update()
		mesh.materials.append(mats[key])
		g = obj.vertex_groups.new(name=b["name"])
		g.add(list(range(len(mesh.vertices))), 1.0, "REPLACE")
		obj.parent = rig
		obj.matrix_parent_inverse = rig.matrix_world.inverted()
		mod = obj.modifiers.new("Armature", "ARMATURE")
		mod.object = rig
		parts.append(obj)
	return parts


def author_clips(rig, clips):
	"""One action per canonical clip, keying exactly the bones it names.

	The motion is deliberately simple (a swing on local X, a smaller one on
	Z for turns) -- a fixture is not a performance. The parts that matter:
	quaternion keys only (euler FCurves are silently dropped by the glTF
	exporter), a loop clip closes on its first pose, and a one-shot returns
	to rest so a body does not freeze mid-emote.
	"""
	bpy.context.view_layer.objects.active = rig
	bpy.ops.object.mode_set(mode="POSE")
	if rig.animation_data is None:
		rig.animation_data_create()
	made = []
	for clip in clips["clips"]:
		act = bpy.data.actions.new(clip["id"])
		act.use_fake_user = True
		rig.animation_data.action = act
		f0, f1 = clip["frames"]
		loops = bool(clip.get("loop"))
		span = max(1, int(f1) - int(f0))
		for idx, bone_name in enumerate(clip["bones"]):
			pb = rig.pose.bones[bone_name]
			pb.rotation_mode = "QUATERNION"
			# Three keys: rest -> the move -> rest. A loop whose ends
			# differ would pop on wrap; a one-shot whose ends differ would
			# leave the body posed after the clip.
			amp = (0.28 if loops else 0.38) * (1.0 if idx % 2 == 0 else -0.6)
			axis = (0.0 if bone_name.startswith(("head", "neck")) else amp, 0.0, amp * 0.25)
			for k, f in enumerate((f0, f0 + span / 2.0, f1)):
				ang = (0.0, 0.0, 0.0) if k != 1 else axis
				pb.rotation_quaternion = Euler(ang, "XYZ").to_quaternion()
				pb.keyframe_insert(data_path="rotation_quaternion", frame=f)
		made.append(clip["id"])
		rig.animation_data.action = None
	bpy.ops.object.mode_set(mode="OBJECT")
	return made


def export_glb(rig, out_path):
	os.makedirs(os.path.dirname(out_path), exist_ok=True)
	bpy.ops.object.select_all(action="DESELECT")
	for ob in bpy.data.objects:
		if ob.type in {"ARMATURE", "MESH"}:
			ob.select_set(True)
	bpy.context.view_layer.objects.active = rig
	bpy.ops.export_scene.gltf(
		filepath=out_path,
		export_format="GLB",
		export_yup=True,
		export_animations=True,
		export_animation_mode="ACTIONS",
		export_apply=True,
		export_skins=True,
		export_morph=False,
		export_current_frame=False,
	)
	return out_path


def build_fixture(out_path, height_scale=1.0):
	spec = load_spec()
	bpy.ops.wm.read_factory_settings(use_empty=True)
	rig = build_armature(spec["skeleton"], height_scale)
	build_parts(rig, spec["skeleton"], height_scale)
	author_clips(rig, spec["clips"])
	export_glb(rig, out_path)
	return spec, out_path


def main():
	argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	out = FIXTURE_DIR + "/rigstruct_fixture.glb"
	if "--out" in argv:
		out = argv[argv.index("--out") + 1]
	height = 1.0
	if "--height-scale" in argv:
		height = float(argv[argv.index("--height-scale") + 1])
	_spec, path = build_fixture(out, height)
	sys.path.insert(0, SPEC_DIR)
	import validate  # the stdlib-only law, imported after the build
	spec = validate.load_spec(SPEC_DIR)
	viol, notes, stats = validate.validate_glb(path, spec)
	for n in notes:
		print("RIGSTRUCT_FIXTURE note: " + n)
	if viol:
		for v in viol:
			print("RIGSTRUCT_FIXTURE FAIL: " + v)
		print("RIGSTRUCT_FIXTURE FAILED %s" % path)
		sys.exit(1)
	print("RIGSTRUCT_FIXTURE OK %s bones=%d clips=%d tris=%d" % (
		path, stats.get("bones", 0), len(stats.get("clips", [])), stats.get("triangles", 0)))


if __name__ == "__main__":
	main()
