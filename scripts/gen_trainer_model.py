# Synmergia procedural model generator: skill academy trainer.
#
# Builds a stylized low-poly drill instructor from salvaged-block primitives
# (labs/art-direction.md: an unpowered world, clothes and gear assembled from
# salvage, no factory lines), parents it to the shared meta-rig skeleton,
# weights every part explicitly, bakes two clips (idle + walk), and exports
# .glb named after the model registry id (prd-3d-pipeline.md).
#
# The tavern-side of the Skill Academy interior (art-direction sec. 8.4) is an
# armoured skill-dispenser arch, a training dummy and a stat-reset plinth. The
# trainer is the person who stands in front of them: forearm wraps, a padded
# jerkin with teal seam piping (teal = DORMANT, never magenta/violet on a
# person), a practice blade on the hip, a whistle on a cord and a rolled
# instruction scroll at the belt.
#
# Blender 4.x glTF exporter constraints (all proven experimentally, see
# scripts/model_export_lib.py):
#   1. XYZ-euler bone-rotation FCurves are SILENTLY DROPPED -- key in
#      QUATERNION space.
#   2. NLA strips are IGNORED on export; export once per clip, then merge.
#   3. The exporter SAMPLES THE SCENE frame range, so it is clamped per clip.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_trainer_model.py
#
# Deterministic: no rng anywhere, and box/cone/cylinder only (UV spheres are
# nondeterministic in this Blender build), so the same input gives the same
# .glb geometry within one Blender version.

import bpy
import math
import os
import sys
from mathutils import Euler

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Shared export pipeline (export-once-per-clip + merge + NLA slots).
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib
import npc_body_lib as nbl

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_academy_trainer.glb")

# Palette: grey-green jerkin, linen wraps, dark leather, one teal dormant
# seam. Desaturated on purpose -- the world is grey-green, accents mean
# something.
COL_JERKIN = (0.20, 0.24, 0.18, 1.0)
COL_JERKIN_DARK = (0.13, 0.16, 0.12, 1.0)
COL_WRAP = (0.55, 0.52, 0.44, 1.0)
COL_SKIN = (0.55, 0.38, 0.26, 1.0)
COL_LEATHER = (0.12, 0.10, 0.08, 1.0)
COL_STEEL = (0.24, 0.25, 0.27, 1.0)
COL_TEAL = (0.35, 0.63, 0.63, 1.0)
COL_HAIR = (0.08, 0.07, 0.06, 1.0)


def mat(name, color, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(name, size, loc, material, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2.0, size[1] / 2.0, size[2] / 2.0)
    o.data.materials.append(material)
    return o


def cyl(name, r, depth, loc, rot=(0, 0, 0), verts=10, material=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc,
                                        rotation=rot, vertices=verts)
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


def build_body():
    # Z is up in Blender; the exporter writes +Y up. Feet at z = 0, head top
    # at 1.85 m (a tall, squared instructor next to the 1.6 m smith).
    # Mesh parts never share a name with a bone (the importer renames a
    # colliding bone to <name>_2).
    parts = []

    # Boots: heavy, planted. The squared stance starts here.
    parts.append(box("boot_l", (0.17, 0.28, 0.10), (-0.13, -0.02, 0.05), MAT_LEATHER))
    parts.append(box("boot_r", (0.17, 0.28, 0.10), (0.13, -0.02, 0.05), MAT_LEATHER))
    # Shins: padded leggings with a wrap band at the ankle.
    parts.append(box("shin_l_mass", (0.14, 0.15, 0.42), (-0.13, 0, 0.33), MAT_JERKIN_DARK))
    parts.append(box("shin_r_mass", (0.14, 0.15, 0.42), (0.13, 0, 0.33), MAT_JERKIN_DARK))
    parts.append(cyl("ankle_wrap_l", 0.085, 0.06, (-0.13, 0, 0.14),
                     rot=(math.pi / 2, 0, 0), material=MAT_WRAP))
    parts.append(cyl("ankle_wrap_r", 0.085, 0.06, (0.13, 0, 0.14),
                     rot=(math.pi / 2, 0, 0), material=MAT_WRAP))
    # Thighs.
    parts.append(box("thigh_l_mass", (0.16, 0.17, 0.40), (-0.13, 0, 0.69), MAT_JERKIN_DARK))
    parts.append(box("thigh_r_mass", (0.16, 0.17, 0.40), (0.13, 0, 0.69), MAT_JERKIN_DARK))
    # Belted hips.
    parts.append(box("hips_mass", (0.38, 0.24, 0.20), (0, 0, 0.94), MAT_JERKIN))
    parts.append(box("belt", (0.40, 0.26, 0.07), (0, 0, 0.90), MAT_LEATHER))
    parts.append(box("buckle", (0.07, 0.02, 0.06), (0, -0.135, 0.90), MAT_STEEL))
    # Padded jerkin: chest and a shorter shoulder yoke.
    parts.append(box("torso_mass", (0.46, 0.28, 0.52), (0, 0, 1.26), MAT_JERKIN))
    parts.append(box("yoke", (0.50, 0.30, 0.12), (0, 0, 1.47), MAT_JERKIN_DARK))
    # Teal seam piping: the one dormant accent, two short vertical strips on
    # the jerkin front and one across the yoke.
    parts.append(box("seam_l", (0.02, 0.02, 0.34), (-0.14, -0.145, 1.28), MAT_TEAL))
    parts.append(box("seam_r", (0.02, 0.02, 0.34), (0.14, -0.145, 1.28), MAT_TEAL))
    parts.append(box("seam_yoke", (0.34, 0.02, 0.02), (0, -0.155, 1.47), MAT_TEAL))
    # Shoulders.
    parts.append(box("shoulder_l", (0.17, 0.20, 0.15), (-0.31, 0, 1.48), MAT_JERKIN_DARK))
    parts.append(box("shoulder_r", (0.17, 0.20, 0.15), (0.31, 0, 1.48), MAT_JERKIN_DARK))
    # Arms straight down; the rig poses them.
    parts.append(box("arm_upper_l", (0.12, 0.12, 0.28), (-0.33, 0, 1.28), MAT_JERKIN))
    parts.append(box("arm_upper_r", (0.12, 0.12, 0.28), (0.33, 0, 1.28), MAT_JERKIN))
    parts.append(box("arm_fore_l", (0.11, 0.11, 0.26), (-0.33, 0, 1.02), MAT_SKIN))
    parts.append(box("arm_fore_r", (0.11, 0.11, 0.26), (0.33, 0, 1.02), MAT_SKIN))
    # Cloth wraps on both forearms: three bands each, the instructor tell.
    for i, z in enumerate((1.11, 1.02, 0.93)):
        parts.append(cyl("wrap_l_%d" % i, 0.072, 0.05, (-0.33, 0, z),
                         rot=(math.pi / 2, 0, 0), material=MAT_WRAP))
        parts.append(cyl("wrap_r_%d" % i, 0.072, 0.05, (0.33, 0, z),
                         rot=(math.pi / 2, 0, 0), material=MAT_WRAP))
    # Hands.
    parts.append(box("hand_l", (0.10, 0.10, 0.11), (-0.33, 0, 0.85), MAT_SKIN))
    parts.append(box("hand_r", (0.10, 0.10, 0.11), (0.33, 0, 0.85), MAT_SKIN))
    # Neck + blocky head.
    parts.append(box("neck_mass", (0.11, 0.11, 0.09), (0, 0, 1.60), MAT_SKIN))
    parts.append(box("head_mass", (0.23, 0.24, 0.26), (0, 0, 1.73), MAT_SKIN))
    parts.append(box("jaw", (0.19, 0.20, 0.07), (0, -0.02, 1.62), MAT_SKIN))
    # Cropped hair: a flat cap, not a helmet.
    parts.append(box("hair_cap", (0.25, 0.26, 0.07), (0, 0.01, 1.855), MAT_HAIR))
    parts.append(box("hair_back", (0.05, 0.24, 0.14), (0, 0.13, 1.78), MAT_HAIR))
    # Eyes: two flat dark slots, no glow.
    parts.append(box("eye_l", (0.05, 0.01, 0.02), (-0.055, -0.125, 1.775), MAT_HAIR))
    parts.append(box("eye_r", (0.05, 0.01, 0.02), (0.055, -0.125, 1.775), MAT_HAIR))

    # Practice blade on the right hip: short, blunt, carried not drawn.
    parts.append(box("blade_grip", (0.05, 0.05, 0.13), (0.24, 0.02, 0.80), MAT_LEATHER))
    parts.append(box("blade_guard", (0.11, 0.03, 0.03), (0.24, 0.02, 0.74), MAT_STEEL))
    parts.append(box("blade_practice", (0.07, 0.02, 0.34), (0.24, 0.02, 0.56), MAT_STEEL))
    parts.append(box("blade_frog", (0.06, 0.05, 0.06), (0.24, 0.05, 0.74), MAT_LEATHER))
    # Whistle on a cord across the chest.
    parts.append(box("cord", (0.02, 0.02, 0.30), (-0.12, -0.15, 1.36),
                     MAT_LEATHER, rot=(0, 0.30, 0)))
    parts.append(cyl("whistle", 0.028, 0.10, (0.06, -0.16, 1.22),
                     rot=(0, math.pi / 2, 0), material=MAT_STEEL))
    # Rolled instruction scroll clipped at the left belt.
    parts.append(cyl("scroll", 0.045, 0.26, (-0.22, 0.10, 0.88),
                     rot=(0, math.pi / 2, 0), verts=8, material=MAT_WRAP))
    parts.append(box("scroll_clip", (0.03, 0.06, 0.10), (-0.22, 0.10, 0.94), MAT_LEATHER))

    for p in parts:
        add_mod(p, "EDGE_SPLIT", split_angle=0.5)
    return parts


def build_rig():
    # Built from data, NOT bpy.ops.object.armature_add: the operator seeds an
    # extra bone literally named "Bone" that ships in the GLB and trips the
    # rigstruct bone-hygiene gate. Bone NAMES are the shared biped set so the
    # clip catalog and the animator resolve them.
    arm_data = bpy.data.armatures.new("rig_trainer")
    arm = bpy.data.objects.new("rig_trainer", arm_data)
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
    bone("hips", (0, 0, 0.94), (0, 0, 1.06), "root")
    bone("spine", (0, 0, 1.06), (0, 0, 1.28), "hips")
    bone("chest", (0, 0, 1.28), (0, 0, 1.56), "spine")
    bone("neck", (0, 0, 1.56), (0, 0, 1.65), "chest")
    bone("head", (0, 0, 1.65), (0, 0, 1.88), "neck")
    bone("arm_l", (-0.31, 0, 1.48), (-0.33, 0, 1.20), "chest")
    bone("forearm_l", (-0.33, 0, 1.20), (-0.33, 0, 0.92), "arm_l")
    bone("arm_r", (0.31, 0, 1.48), (0.33, 0, 1.20), "chest")
    bone("forearm_r", (0.33, 0, 1.20), (0.33, 0, 0.92), "arm_r")
    bone("thigh_l", (-0.13, 0, 0.92), (-0.13, 0, 0.50), "hips")
    bone("shin_l", (-0.13, 0, 0.50), (-0.13, 0, 0.12), "thigh_l")
    bone("thigh_r", (0.13, 0, 0.92), (0.13, 0, 0.50), "hips")
    bone("shin_r", (0.13, 0, 0.50), (0.13, 0, 0.12), "thigh_r")

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def assign_weights(parts, arm):
    # Explicit vertex groups beat auto-weights for block bodies: every part
    # gets a deterministic binding, no envelope spill between adjacent boxes.
    groups = {
        "boot_l": ["shin_l"], "boot_r": ["shin_r"],
        "shin_l_mass": ["shin_l"], "shin_r_mass": ["shin_r"],
        "ankle_wrap_l": ["shin_l"], "ankle_wrap_r": ["shin_r"],
        "thigh_l_mass": ["thigh_l"], "thigh_r_mass": ["thigh_r"],
        "hips_mass": ["hips"], "belt": ["hips"], "buckle": ["hips"],
        "torso_mass": ["spine", "chest"], "yoke": ["chest"],
        "seam_l": ["spine", "chest"], "seam_r": ["spine", "chest"],
        "seam_yoke": ["chest"],
        "shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
        "arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
        "arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
        "wrap_l_0": ["forearm_l"], "wrap_l_1": ["forearm_l"], "wrap_l_2": ["forearm_l"],
        "wrap_r_0": ["forearm_r"], "wrap_r_1": ["forearm_r"], "wrap_r_2": ["forearm_r"],
        "hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
        "neck_mass": ["neck"], "head_mass": ["head"], "jaw": ["head"],
        "hair_cap": ["head"], "hair_back": ["head"],
        "eye_l": ["head"], "eye_r": ["head"],
        "blade_grip": ["hips"], "blade_guard": ["hips"], "blade_practice": ["hips"],
        "blade_frog": ["hips"],
        "cord": ["chest"], "whistle": ["chest"],
        "scroll": ["hips"], "scroll_clip": ["hips"],
    }
    # Round 86: the seal parts, weighted to the bones that must not move away.
    for _seal_part, _seal_bones in SEAL:
        groups[_seal_part.name] = _seal_bones
    for p in parts:
        for gname in groups.get(p.name, ["root"]):
            g = p.vertex_groups.new(name=gname)
            g.add(list(range(len(p.data.vertices))), 1.0, "REPLACE")
        parent_keep(p, arm)
        mod = p.modifiers.new("Armature", "ARMATURE")
        mod.object = arm


def pose_arm(arm, arm_l=(0, -0.32, 0), forearm_l=(0, 0.50, 0),
             arm_r=(0, 0.28, 0), forearm_r=(0, -0.45, 0)):
    # Applied once so the BIND pose is the character pose: a squared stance,
    # arms low and slightly forward, both hands ready at the hips (no T-pose
    # artifacts in-game). Same law as the blacksmith.
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for name, rot in (("arm_l", arm_l), ("forearm_l", forearm_l),
                      ("arm_r", arm_r), ("forearm_r", forearm_r)):
        pb = arm.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = rot
    bpy.ops.pose.armature_apply()
    bpy.ops.object.mode_set(mode="OBJECT")


def make_action(arm, name):
    # Fresh action per clip. NEVER nla.bake between clips: baking samples the
    # evaluated pose and pollutes the next clip with the previous clip's keys.
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    arm.animation_data.action = act
    return act


def animate(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    def key_quat(pb_name, frames):
        pb = arm.pose.bones[pb_name]
        pb.rotation_mode = "QUATERNION"
        for f, rot in frames:
            pb.rotation_quaternion = Euler(rot, "XYZ").to_quaternion()
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    # --- idle: breathe, plus a small drill-master head turn (48f) ---
    idle = make_action(arm, "idle")
    idle_keys = (
        ("spine", [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))]),
        ("chest", [(1, (0, 0, 0)), (24, (-0.02, 0, 0)), (48, (0, 0, 0))]),
        ("head", [(1, (0, 0, 0)), (16, (0, 0.10, 0)), (32, (0, -0.06, 0)), (48, (0, 0, 0))]),
        ("arm_r", [(1, (0, 0.28, 0)), (24, (0.03, 0.28, 0)), (48, (0, 0.28, 0))]),
        ("forearm_r", [(1, (0, -0.45, 0)), (24, (-0.03, -0.45, 0)), (48, (0, -0.45, 0))]),
    )
    for name, frames in idle_keys:
        key_quat(name, frames)
    for t in idle.fcurves:
        for kp in t.keyframe_points:
            kp.interpolation = "SINE"

    # --- walk: 32f cycle on a CLEAN action ---
    # Phases SAMPLE the sine at 0, pi/2, pi, 3pi/2, 2pi; sampling only the
    # zero-crossings made a flat clip that never moved a leg.
    walk = make_action(arm, "walk")
    swing = 0.50
    walk_frames = ((1, 0.0), (9, math.pi / 2), (17, math.pi),
                   (25, 3 * math.pi / 2), (32, 2 * math.pi))
    walk_keys = (
        ("thigh_l", [(f, (swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("thigh_r", [(f, (-swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("shin_l", [(f, (max(0.0, -0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("shin_r", [(f, (max(0.0, 0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("arm_l", [(f, (-0.28 * math.sin(p), -0.32, 0)) for f, p in walk_frames]),
        ("arm_r", [(f, (0.28 * math.sin(p), 0.28, 0)) for f, p in walk_frames]),
        ("hips", [(f, (0, 0.04 * math.sin(p), 0)) for f, p in walk_frames]),
    )
    for name, frames in walk_keys:
        key_quat(name, frames)

    # The exporter writes only the action on animation_data.action; the shared
    # pipeline swaps it per clip. Keep both alive without an ADT slot.
    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk

    bpy.ops.object.mode_set(mode="OBJECT")


def export(anim_clip_names):
    """NLA slots: idle 48f, walk 32f at 30 fps -> idle 0.0 s, walk 1.6 s."""
    return model_export_lib.export_model(
        "rig_trainer", OUT, anim_clip_names,
        {"idle": 0.0, "walk": 1.6},
        base_out=os.path.join(model_export_lib.TMP_ROOT, "_base_trainer.glb"),
        clip_dir=os.path.join(model_export_lib.TMP_ROOT, "_clips_trainer"),
    )


# --- build ---
# Factory reset FIRST: read_factory_settings wipes the scene and with it any
# material created before this line.
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_JERKIN = mat("m_jerkin", COL_JERKIN, rough=0.92)
MAT_JERKIN_DARK = mat("m_jerkin_dark", COL_JERKIN_DARK, rough=0.95)
MAT_WRAP = mat("m_wrap", COL_WRAP, rough=0.98)
MAT_SKIN = mat("m_skin", COL_SKIN, rough=0.7)
MAT_LEATHER = mat("m_leather", COL_LEATHER, rough=0.85)
MAT_STEEL = mat("m_steel", COL_STEEL, rough=0.4, metal=0.85)
MAT_TEAL = mat("m_teal", COL_TEAL, rough=0.35)
MAT_HAIR = mat("m_hair", COL_HAIR, rough=0.9)

parts = build_body()
# Round 86: the library's joint seal (shoulders, pelvis, neck, wrists, ankles),
# BY VALUE. Measured before: 15 connected ink islands, the worst in the cast.
SEAL = nbl.seal_parts(MAT_JERKIN, MAT_JERKIN_DARK)
for _seal_part, _seal_bones in SEAL:
    parts.append(_seal_part)
arm = build_rig()
pose_arm(arm)
assign_weights(parts, arm)
animate(arm)
export(["idle", "walk"])

print("GEN_TRAINER_DONE -> " + OUT)
