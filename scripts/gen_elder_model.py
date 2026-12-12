# Synmergia procedural model generator: village elder.
#
# Builds a stooped, hooded keeper of an unpowered world from salvaged-block
# primitives (art-direction.md: scarcity, assembled from salvage; a friendly
# NPC carries teal dormant accents only -- NO magenta, NO violet), parents it
# to the same biped rig the blacksmith uses, and bakes idle + walk.
#
# Why this file exists: until round 43 the village elder wore a PLAYER species
# body (player_human_male) because no NPC art existed. One `model_id` line
# swapped it once this generator landed.
#
# Deterministic: no rng anywhere. Box / cone / cylinder primitives ONLY --
# UV-sphere exports are nondeterministic in this Blender build (index-buffer
# order), so the head is a box and the hood is a cone.
#
# Usage (Blender 4.3.2, rootless deps staged by scripts/stage_blender_deps.sh):
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_elder_model.py

import bpy
import math
import os
import sys
from mathutils import Euler

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_village_elder.glb")

# Palette measured against art-direction.md sec. 3: olive-khaki robe (#a0a080),
# stone-light trim, root-wood staff, ONE teal dormant glyph band (#80c0c0).
COL_ROBE = (0.63, 0.63, 0.50, 1.0)
COL_ROBE_DARK = (0.44, 0.44, 0.35, 1.0)
COL_TRIM = (0.69, 0.69, 0.68, 1.0)
COL_SKIN = (0.55, 0.42, 0.32, 1.0)
COL_BEARD = (0.85, 0.83, 0.78, 1.0)
COL_WOOD = (0.30, 0.22, 0.14, 1.0)
COL_TEAL = (0.50, 0.75, 0.75, 1.0)
COL_CLAY = (0.45, 0.36, 0.26, 1.0)


def mat(name, color, rough=0.9, metal=0.0, emit=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit > 0.0:
        # The glyph band is the one dormant-tech tell: it reads teal in shade
        # without lighting the scene (emission strength stays low on purpose).
        bsdf.inputs["Emission Color"].default_value = color
        bsdf.inputs["Emission Strength"].default_value = emit
    return m


def box(name, size, loc, material):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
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


def cone(name, r1, r2, depth, loc, rot=(0, 0, 0), verts=12, material=None):
    bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=depth,
                                    location=loc, rotation=rot, vertices=verts)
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
    parts = []

    # Boots, feet on the ground plane. The robe covers the legs.
    parts.append(box("boot_l", (0.15, 0.22, 0.10), (-0.11, 0.04, 0.05), MAT_DARK))
    parts.append(box("boot_r", (0.15, 0.22, 0.10), (0.11, 0.04, 0.05), MAT_DARK))
    parts.append(box("leg_l", (0.13, 0.13, 0.44), (-0.11, 0, 0.34), MAT_ROBE))
    parts.append(box("leg_r", (0.13, 0.13, 0.44), (0.11, 0, 0.34), MAT_ROBE))
    # Round 88: HIS ankle, measured. A boot tops out at z 0.10 and the hem
    # trim starts at z 0.115, so 10 mm of air stood between them -- the only
    # gap left on this body. The library's shared ankle ring sits at z
    # 0.09..0.18, which is INSIDE this boot (and its shoulder root at z 1.185
    # is 155 mm under this body's shoulder), which is why lifting the eight
    # shared fillers onto the elder closed nothing. One collar per foot spans
    # both faces, 30 mm over each.
    parts.append(box("ankle_seal_l", (0.17, 0.24, 0.12), (-0.11, 0.04, 0.095), MAT_DARK))
    parts.append(box("ankle_seal_r", (0.17, 0.24, 0.12), (0.11, 0.04, 0.095), MAT_DARK))

    # The robe: three layers, widest at the hem. Cones, so the silhouette
    # reads as cloth rather than a barrel.
    parts.append(cone("robe_hem", 0.36, 0.28, 0.30, (0, 0, 0.27), material=MAT_ROBE))
    parts.append(cone("robe_skirt", 0.28, 0.23, 0.52, (0, 0, 0.66), material=MAT_ROBE))
    parts.append(cyl("robe_trim_hem", 0.365, 0.03, (0, 0, 0.13), material=MAT_TRIM))
    parts.append(cone("robe_mid", 0.23, 0.20, 0.40, (0, 0, 1.06), material=MAT_DARK))

    # Torso under the robe, then the chest layer with a stone-light collar.
    parts.append(box("hips", (0.30, 0.20, 0.16), (0, 0, 0.80), MAT_DARK))
    parts.append(box("torso", (0.36, 0.24, 0.40), (0, 0, 1.18), MAT_ROBE))
    parts.append(box("collar", (0.26, 0.20, 0.05), (0, 0, 1.40), MAT_TRIM))
    # Belt, with the clay tablet of a keeper who writes things down.
    parts.append(box("belt", (0.38, 0.26, 0.06), (0, 0, 0.94), MAT_DARK))
    parts.append(box("tablet", (0.10, 0.03, 0.14), (0.16, -0.14, 0.83), MAT_CLAY))

    # Shoulders and arms: sleeves, then bare forearms and hands.
    parts.append(box("shoulder_l", (0.14, 0.16, 0.14), (-0.24, 0, 1.34), MAT_ROBE))
    parts.append(box("shoulder_r", (0.14, 0.16, 0.14), (0.24, 0, 1.34), MAT_ROBE))
    parts.append(box("arm_upper_l", (0.11, 0.11, 0.26), (-0.25, 0, 1.16), MAT_ROBE))
    parts.append(box("arm_upper_r", (0.11, 0.11, 0.26), (0.25, 0, 1.16), MAT_ROBE))
    parts.append(box("arm_fore_l", (0.09, 0.09, 0.22), (-0.25, 0, 0.92), MAT_SKIN))
    parts.append(box("arm_fore_r", (0.09, 0.09, 0.22), (0.25, 0, 0.92), MAT_SKIN))
    parts.append(box("hand_l", (0.08, 0.08, 0.10), (-0.25, 0, 0.77), MAT_SKIN))
    parts.append(box("hand_r", (0.08, 0.08, 0.10), (0.25, 0, 0.77), MAT_SKIN))

    # Neck, head, drawn hood, and the white beard mass (a cone, wide at the
    # bottom, so it hangs instead of reading as a slab).
    parts.append(box("neck", (0.09, 0.09, 0.08), (0, 0, 1.42), MAT_SKIN))
    parts.append(box("head", (0.19, 0.20, 0.21), (0, 0, 1.55), MAT_SKIN))
    parts.append(box("brow", (0.20, 0.04, 0.03), (0, -0.10, 1.59), MAT_DARK))
    parts.append(cone("beard", 0.05, 0.09, 0.20, (0, -0.09, 1.41), material=MAT_BEARD))
    # Hood: a cone over the skull plus a shoulder cape cone. Kept low so the
    # whole body tops out near 1.7 m -- an elder reads SHORTER than the smith.
    parts.append(cone("hood", 0.02, 0.17, 0.22, (0, 0.02, 1.63), material=MAT_DARK))
    parts.append(cone("hood_cape", 0.30, 0.16, 0.22, (0, 0.02, 1.36), material=MAT_DARK))

    # The staff: root-wood, one teal glyph band, a small knob.
    parts.append(cyl("staff", 0.022, 1.30, (0.33, -0.10, 0.70),
                     rot=(0.06, 0.05, 0.0), verts=8, material=MAT_WOOD))
    parts.append(cyl("staff_glyph", 0.030, 0.06, (0.34, -0.11, 1.16),
                     rot=(0.06, 0.05, 0.0), verts=8, material=MAT_TEAL))
    parts.append(cone("staff_knob", 0.05, 0.01, 0.10, (0.36, -0.12, 1.38),
                      material=MAT_WOOD))

    for p in parts:
        add_mod(p, "EDGE_SPLIT", split_angle=0.5)
    return parts


def build_rig():
    # Built from data, NOT bpy.ops.object.armature_add: the operator seeds an
    # extra bone named "Bone" that ships in the GLB and trips the rigstruct
    # bone-hygiene gate. Same rig the blacksmith and the player bodies use, so
    # a clip authored for one body retargets to the others.
    arm_data = bpy.data.armatures.new("rig_elder")
    arm = bpy.data.objects.new("rig_elder", arm_data)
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
    bone("hips", (0, 0, 0.78), (0, 0, 0.90), "root")
    bone("spine", (0, 0, 0.90), (0, 0, 1.10), "hips")
    bone("chest", (0, 0, 1.10), (0, 0, 1.38), "spine")
    bone("neck", (0, 0, 1.36), (0, 0, 1.45), "chest")
    bone("head", (0, 0, 1.45), (0, 0, 1.66), "neck")
    bone("arm_l", (-0.24, 0, 1.32), (-0.25, 0, 1.04), "chest")
    bone("forearm_l", (-0.25, 0, 1.04), (-0.25, 0, 0.80), "arm_l")
    bone("arm_r", (0.24, 0, 1.32), (0.25, 0, 1.04), "chest")
    bone("forearm_r", (0.25, 0, 1.04), (0.25, 0, 0.80), "arm_r")
    bone("thigh_l", (-0.11, 0, 0.76), (-0.11, 0, 0.44), "hips")
    bone("shin_l", (-0.11, 0, 0.44), (-0.11, 0, 0.10), "thigh_l")
    bone("thigh_r", (0.11, 0, 0.76), (0.11, 0, 0.44), "hips")
    bone("shin_r", (0.11, 0, 0.44), (0.11, 0, 0.10), "thigh_r")

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def assign_weights(parts, arm):
    # Explicit vertex groups, never auto-weights: envelope spill is the
    # classic low-poly smear on a robe made of stacked cones.
    groups = {
        "boot_l": ["shin_l"], "boot_r": ["shin_r"],
        "ankle_seal_l": ["shin_l"], "ankle_seal_r": ["shin_r"],
        "leg_l": ["thigh_l", "shin_l"], "leg_r": ["thigh_r", "shin_r"],
        "robe_hem": ["hips", "thigh_l", "thigh_r"],
        "robe_trim_hem": ["hips"],
        "robe_skirt": ["spine", "hips"],
        "robe_mid": ["spine", "chest"],
        "hips": ["hips"], "torso": ["spine", "chest"], "collar": ["chest"],
        "belt": ["hips"], "tablet": ["hips"],
        "shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
        "arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
        "arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
        "hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
        "neck": ["neck"], "head": ["head"], "brow": ["head"],
        "beard": ["head"], "hood": ["head"], "hood_cape": ["chest", "neck"],
        "staff": ["forearm_r"], "staff_glyph": ["forearm_r"],
        "staff_knob": ["forearm_r"],
    }
    for p in parts:
        for gname in groups.get(p.name, ["root"]):
            g = p.vertex_groups.new(name=gname)
            g.add(list(range(len(p.data.vertices))), 1.0, "REPLACE")
        parent_keep(p, arm)
        mod = p.modifiers.new("Armature", "ARMATURE")
        mod.object = arm


def pose_arm(arm):
    # The elder's distinction: a STOOP. Applied once so the bind pose IS the
    # character pose -- spine leans forward, chest follows, head lifts enough
    # to keep the hood off the face. Arms hang slightly forward around the
    # staff. Applying it means the idle clip's small spine keys are offsets
    # from this posture, not a re-straightening of it.
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for name, rot in (("spine", (0.18, 0, 0.0)), ("chest", (0.10, 0, 0.0)),
                      ("head", (-0.20, 0, 0.0)),
                      ("arm_l", (0.10, -0.15, 0)), ("arm_r", (0.10, 0.15, 0)),
                      ("forearm_l", (0.18, 0.0, 0)), ("forearm_r", (0.20, 0.0, 0))):
        pb = arm.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = rot
    bpy.ops.pose.armature_apply()
    bpy.ops.object.mode_set(mode="OBJECT")


def make_action(arm, name):
    # Fresh action per clip. NEVER nla.bake between clips: baking samples the
    # evaluated pose and pollutes the next clip's keys on every bone.
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    arm.animation_data.action = act
    return act


def animate(arm):
    # Key EVERYTHING in QUATERNION space: XYZ-euler bone rotation FCurves are
    # silently dropped by the glTF exporter.
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    def key_quat(pb_name, frames):
        pb = arm.pose.bones[pb_name]
        pb.rotation_mode = "QUATERNION"
        for f, rot in frames:
            pb.rotation_quaternion = Euler(rot, "XYZ").to_quaternion()
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    # --- idle: slow breath under the stoop, a small staff-hand sway (48f).
    idle = make_action(arm, "idle")
    idle_keys = (
        ("spine", [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))]),
        ("chest", [(1, (0, 0, 0)), (24, (-0.02, 0, 0)), (48, (0, 0, 0))]),
        ("head", [(1, (0, 0, 0)), (24, (0.03, 0, 0)), (48, (0, 0, 0))]),
        ("forearm_r", [(1, (0, 0, 0)), (24, (0.04, 0, 0)), (48, (0, 0, 0))]),
    )
    for name, frames in idle_keys:
        key_quat(name, frames)
    for fc in idle.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "SINE"

    # --- walk: a slower 32f cycle than the smith's, smaller swing (an old
    # body does not march). Phases SAMPLE the sine at 0, pi/2, pi, 3pi/2, 2pi
    # -- multipliers of pi alone land on zero crossings and the legs never move.
    walk = make_action(arm, "walk")
    swing = 0.34
    walk_frames = ((1, 0.0), (9, math.pi / 2), (17, math.pi),
                   (25, 3 * math.pi / 2), (32, 2 * math.pi))
    walk_keys = (
        ("thigh_l", [(f, (swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("thigh_r", [(f, (-swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("shin_l", [(f, (max(0.0, -0.45 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("shin_r", [(f, (max(0.0, 0.45 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("arm_l", [(f, (0.12 * math.sin(p), -0.15, 0)) for f, p in walk_frames]),
        ("arm_r", [(f, (-0.10 * math.sin(p), 0.15, 0)) for f, p in walk_frames]),
        ("hips", [(f, (0, 0.03 * math.sin(p), 0)) for f, p in walk_frames]),
        ("spine", [(f, (0.02 * math.sin(p), 0, 0.03 * math.sin(p))) for f, p in walk_frames]),
    )
    for name, frames in walk_keys:
        key_quat(name, frames)

    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk
    bpy.ops.object.mode_set(mode="OBJECT")


def export(clip_names):
    # NLA slots: idle 48f, walk 32f at 30 fps -> idle at 0.0 s, walk at 1.6 s.
    return model_export_lib.export_model(
        "rig_elder", OUT, clip_names,
        {"idle": 0.0, "walk": 1.6},
        base_out=os.path.join(model_export_lib.TMP_ROOT, "_elder_base.glb"),
        clip_dir=os.path.join(model_export_lib.TMP_ROOT, "_elder_clips"),
    )


# --- build ---
# Factory reset FIRST: read_factory_settings wipes the scene and with it any
# material created before this line.
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_ROBE = mat("m_robe", COL_ROBE)
MAT_DARK = mat("m_robe_dark", COL_ROBE_DARK, rough=0.95)
MAT_TRIM = mat("m_trim", COL_TRIM, rough=0.8)
MAT_SKIN = mat("m_skin", COL_SKIN, rough=0.75)
MAT_BEARD = mat("m_beard", COL_BEARD, rough=0.9)
MAT_WOOD = mat("m_wood", COL_WOOD, rough=0.95)
MAT_TEAL = mat("m_teal", COL_TEAL, rough=0.3, emit=0.6)
MAT_CLAY = mat("m_clay", COL_CLAY, rough=0.9)

parts = build_body()
arm = build_rig()
pose_arm(arm)
assign_weights(parts, arm)
animate(arm)
export(["idle", "walk"])

print("GEN_ELDER_DONE -> " + OUT)
