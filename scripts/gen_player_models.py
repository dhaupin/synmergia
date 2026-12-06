# Synmergia procedural model generator: the three playable species bodies.
#
# WHY ONE GENERATOR FOR THREE MODELS: classes are verbs on a species body
# (species.gd), so the game needs exactly three player models -- akkan,
# human, synthetic -- and they are the same biped with different
# proportions and palette. A per-species script would be three copies of
# the same rig, and the rig is the part that must not drift (#194).
#
# The export pipeline is the shared one (scripts/model_export_lib.py):
# export once per clip, merge, NLA slot fixup. The Blender-exporter traps
# it encodes (quaternion keys only, no NLA strips, scene range clamped to
# the action) are documented in labs/prd-3d-pipeline.md section 6.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_player_models.py
#   blender --background --factory-startup --python scripts/gen_player_models.py -- human
#
# Deterministic: no rng anywhere; same input -> same .glb geometry.
#
# Output (one .glb per species, filename IS the registry id):
#   game/data/models/players/player_akkan.glb
#   game/data/models/players/player_human.glb
#   game/data/models/players/player_synthetic.glb

import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib

OUT_DIR = os.path.join(_REPO_ROOT, "game", "data", "models", "players")
RIG = "rig_player"

# The biped rig, authored once. Every part below is weighted to one of
# these bones; the three species differ in proportion and palette only.
# (head, tail, parent) in Blender coords (Z up, forward = -Y).
BONES = (
    ("root", (0, 0, 0), (0, 0.01, 0), None),
    ("hips", (0, 0, 0.95), (0, 0, 1.06), "root"),
    ("spine", (0, 0, 1.06), (0, 0, 1.30), "hips"),
    ("chest", (0, 0, 1.30), (0, 0, 1.50), "spine"),
    ("neck", (0, 0, 1.52), (0, 0, 1.62), "chest"),
    ("head", (0, 0, 1.62), (0, 0, 1.86), "neck"),
    ("clavicle_l", (0.06, 0, 1.47), (0.24, 0, 1.45), "chest"),
    ("upper_arm_l", (0.24, 0, 1.45), (0.27, 0, 1.16), "clavicle_l"),
    ("lower_arm_l", (0.27, 0, 1.16), (0.27, 0, 0.90), "upper_arm_l"),
    ("hand_l", (0.27, 0, 0.90), (0.27, 0, 0.82), "lower_arm_l"),
    ("clavicle_r", (-0.06, 0, 1.47), (-0.24, 0, 1.45), "chest"),
    ("upper_arm_r", (-0.24, 0, 1.45), (-0.27, 0, 1.16), "clavicle_r"),
    ("lower_arm_r", (-0.27, 0, 1.16), (-0.27, 0, 0.90), "upper_arm_r"),
    ("hand_r", (-0.27, 0, 0.90), (-0.27, 0, 0.82), "lower_arm_r"),
    ("thigh_l", (0.11, 0, 0.94), (0.11, 0, 0.58), "hips"),
    ("shin_l", (0.11, 0, 0.58), (0.11, 0, 0.28), "thigh_l"),
    ("foot_l", (0.11, 0, 0.28), (0.11, -0.17, 0.10), "shin_l"),
    ("thigh_r", (-0.11, 0, 0.94), (-0.11, 0, 0.58), "hips"),
    ("shin_r", (-0.11, 0, 0.58), (-0.11, 0, 0.28), "thigh_r"),
    ("foot_r", (-0.11, 0, 0.28), (-0.11, -0.17, 0.10), "shin_r"),
)

# Per-species silhouette + palette. `wide` and `tall` multiply the whole
# body and rig so one generator covers all three; class identity stays in
# gear and effects (issue #194), never in a fourth model.
SPECIES = {
    "akkan": {
        "tall": 1.10,
        "wide": 1.14,
        "skin": (0.60, 0.55, 0.70, 1.0),
        "cloth": (0.30, 0.24, 0.34, 1.0),
        "trim": (0.72, 0.58, 0.28, 1.0),
        "boot": (0.14, 0.12, 0.16, 1.0),
        "hair": (0.10, 0.09, 0.12, 1.0),
        "eye": (0.85, 0.72, 0.30, 1.0),
        "metal": 0.15,
        "rough": 0.85,
    },
    "human": {
        "tall": 1.00,
        "wide": 1.00,
        "skin": (0.90, 0.75, 0.60, 1.0),
        "cloth": (0.24, 0.32, 0.44, 1.0),
        "trim": (0.62, 0.50, 0.32, 1.0),
        "boot": (0.18, 0.14, 0.11, 1.0),
        "hair": (0.20, 0.15, 0.10, 1.0),
        "eye": (0.30, 0.50, 0.80, 1.0),
        "metal": 0.10,
        "rough": 0.90,
    },
    "synthetic": {
        "tall": 1.06,
        "wide": 0.96,
        "skin": (0.70, 0.75, 0.80, 1.0),
        "cloth": (0.34, 0.38, 0.44, 1.0),
        "trim": (0.55, 0.62, 0.68, 1.0),
        "boot": (0.22, 0.26, 0.30, 1.0),
        "hair": (0.42, 0.47, 0.52, 1.0),
        "eye": (0.35, 0.85, 0.90, 1.0),
        "metal": 0.70,
        "rough": 0.30,
    },
}

# (part name, size (x, y, z), centre, palette key, bone)
# Proportions are the human base; `tall`/`wide` scale them per species.
PARTS = (
    ("pelvis", (0.30, 0.22, 0.22), (0, 0, 0.98), "cloth", "hips"),
    ("torso", (0.36, 0.24, 0.40), (0, 0, 1.26), "cloth", "spine"),
    ("chestplate", (0.40, 0.26, 0.16), (0, 0, 1.44), "cloth", "chest"),
    ("belt", (0.34, 0.24, 0.06), (0, 0, 1.08), "trim", "hips"),
    ("neck_skin", (0.10, 0.10, 0.10), (0, 0, 1.56), "skin", "neck"),
    ("head", (0.22, 0.24, 0.24), (0, 0, 1.72), "skin", "head"),
    ("hair", (0.24, 0.26, 0.07), (0, 0.01, 1.85), "hair", "head"),
    ("eye_l", (0.04, 0.02, 0.04), (0.055, -0.12, 1.74), "eye", "head"),
    ("eye_r", (0.04, 0.02, 0.04), (-0.055, -0.12, 1.74), "eye", "head"),
    ("shoulder_l", (0.14, 0.18, 0.14), (0.25, 0, 1.45), "trim", "clavicle_l"),
    ("shoulder_r", (0.14, 0.18, 0.14), (-0.25, 0, 1.45), "trim", "clavicle_r"),
    ("upper_arm_l", (0.11, 0.12, 0.30), (0.26, 0, 1.30), "skin", "upper_arm_l"),
    ("upper_arm_r", (0.11, 0.12, 0.30), (-0.26, 0, 1.30), "skin", "upper_arm_r"),
    ("lower_arm_l", (0.09, 0.10, 0.28), (0.27, 0, 1.02), "skin", "lower_arm_l"),
    ("lower_arm_r", (0.09, 0.10, 0.28), (-0.27, 0, 1.02), "skin", "lower_arm_r"),
    ("hand_l", (0.09, 0.10, 0.10), (0.27, 0, 0.85), "skin", "hand_l"),
    ("hand_r", (0.09, 0.10, 0.10), (-0.27, 0, 0.85), "skin", "hand_r"),
    ("thigh_l", (0.14, 0.16, 0.36), (0.11, 0, 0.76), "cloth", "thigh_l"),
    ("thigh_r", (0.14, 0.16, 0.36), (-0.11, 0, 0.76), "cloth", "thigh_r"),
    ("shin_l", (0.12, 0.13, 0.32), (0.11, 0, 0.44), "boot", "shin_l"),
    ("shin_r", (0.12, 0.13, 0.32), (-0.11, 0, 0.44), "boot", "shin_r"),
    ("foot_l", (0.14, 0.26, 0.10), (0.11, -0.06, 0.26), "boot", "foot_l"),
    ("foot_r", (0.14, 0.26, 0.10), (-0.11, -0.06, 0.26), "boot", "foot_r"),
)


def mat(name, color, rough=0.9, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(name, size, loc, material):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2.0, size[1] / 2.0, size[2] / 2.0)
    o.data.materials.append(material)
    return o


def parent_keep(ob, par):
    mw = ob.matrix_world.copy()
    ob.parent = par
    ob.matrix_world = mw


def build_body(spec, mats):
    wide = spec["wide"]
    tall = spec["tall"]
    parts = []
    for name, size, loc, key, _bone in PARTS:
        dims = (size[0] * wide, size[1] * wide, size[2] * tall)
        pos = (loc[0] * wide, loc[1] * wide, loc[2] * tall)
        o = box(name, dims, pos, mats[key])
        # Edge-split keeps the low-poly boxes reading as hard planes.
        o.modifiers.new("EdgeSplit", "EDGE_SPLIT").split_angle = 0.5
        parts.append(o)
    return parts


def build_rig(spec):
    wide = spec["wide"]
    tall = spec["tall"]
    bpy.ops.object.armature_add(radius=0.1, location=(0, 0, 0))
    arm = bpy.context.active_object
    arm.name = RIG
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones

    def bone(name, head, tail, par=None):
        b = eb.new(name)
        b.head = (head[0] * wide, head[1] * wide, head[2] * tall)
        b.tail = (tail[0] * wide, tail[1] * wide, tail[2] * tall)
        if par:
            b.parent = eb[par]
        return b

    for name, head, tail, par in BONES:
        bone(name, head, tail, par)

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def assign_weights(parts, arm, spec):
    # Explicit one-bone-per-part groups. No auto-weight: low-poly boxes
    # sharing an auto weight smear at the joints (the blacksmith's
    # lesson, restated in prd-3d-pipeline).
    by_name = {p[0]: p[4] for p in PARTS}
    for p in parts:
        gname = by_name.get(p.name, "root")
        g = p.vertex_groups.new(name=gname)
        g.add(list(range(len(p.data.vertices))), 1.0, "REPLACE")
        parent_keep(p, arm)
        mod = p.modifiers.new("Armature", "ARMATURE")
        mod.object = arm


def animate(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    # --- idle: 48f. Breathing chest, a slow head turn, arms settled. ---
    model_export_lib.make_action(arm, "idle")
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (24, (-0.012, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (16, (0, 0, 0.06)), (32, (0, 0, -0.04)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (24, (0.02, 0, 0.08)), (48, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (24, (0.02, 0, -0.08)), (48, (0, 0, -0.06))])

    # --- walk: 32f cycle at 30fps. Contralateral limbs (left arm with
    #     right leg), the defining biped gait; keys land on the sine
    #     zero crossings and extremes, never only on the zero crossing
    #     (the blacksmith's first attempt keyed zeros and moved nothing).
    #     Bone local X is the swing axis: the rig is Z-up, forward -Y.
    model_export_lib.make_action(arm, "walk")
    swing = 0.45
    frame_phases = (
        (1, 0.0),
        (9, swing),
        (17, 0.0),
        (25, -swing),
        (33, 0.0),
    )

    def swing_keys(bone, sign):
        return [(f, (sign * ang, 0, 0)) for f, ang in frame_phases]

    model_export_lib.key_quat(arm, "thigh_l", swing_keys("thigh_l", 1.0))
    model_export_lib.key_quat(arm, "thigh_r", swing_keys("thigh_r", -1.0))
    # Knee: bends on the back half of each leg's cycle (never straight
    # through the swing -- that is the stiff-legged walk).
    model_export_lib.key_quat(arm, "shin_l", [(1, (0, 0, 0)), (9, (-0.35, 0, 0)), (17, (0, 0, 0)), (25, (-0.12, 0, 0)), (33, (0, 0, 0))])
    model_export_lib.key_quat(arm, "shin_r", [(1, (0, 0, 0)), (9, (-0.12, 0, 0)), (17, (0, 0, 0)), (25, (-0.35, 0, 0)), (33, (0, 0, 0))])
    # Arms oppose the legs and hang from the shoulder.
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (9, (-0.38, 0, 0.08)), (17, (0, 0, 0.06)), (25, (0.38, 0, 0.08)), (33, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (9, (0.38, 0, -0.08)), (17, (0, 0, -0.06)), (25, (-0.38, 0, -0.08)), (33, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.12, 0, 0)), (9, (0.28, 0, 0)), (17, (0.12, 0, 0)), (25, (0.20, 0, 0)), (33, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (9, (0.20, 0, 0)), (17, (0.12, 0, 0)), (25, (0.28, 0, 0)), (33, (0.12, 0, 0))])
    # Hips counter-rotate so the walk is not a swinging statue.
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0, 0)), (9, (0, 0.06, 0)), (17, (0, 0, 0)), (25, (0, -0.06, 0)), (33, (0, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (9, (0, -0.05, 0)), (17, (0, 0, 0)), (25, (0, 0.05, 0)), (33, (0, 0, 0))])
    # LEAVE POSE MODE: export_model's first op is object-mode select_all,
    # and in background mode a POSE context makes its poll fail outright.
    bpy.ops.object.mode_set(mode="OBJECT")



def build_species(name):
    spec = SPECIES[name]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = {
        "skin": mat("skin_" + name, spec["skin"], spec["rough"], spec["metal"] * 0.2),
        "cloth": mat("cloth_" + name, spec["cloth"], spec["rough"], spec["metal"]),
        "trim": mat("trim_" + name, spec["trim"], 0.55, spec["metal"] + 0.25),
        "boot": mat("boot_" + name, spec["boot"], 0.75, spec["metal"] * 0.5),
        "hair": mat("hair_" + name, spec["hair"], 0.95, 0.0),
        "eye": mat("eye_" + name, spec["eye"], 0.25, 0.0),
    }
    parts = build_body(spec, mats)
    arm = build_rig(spec)
    assign_weights(parts, arm, spec)
    animate(arm)
    out = os.path.join(OUT_DIR, "player_%s.glb" % name)
    model_export_lib.export_model(
        RIG, out, ["idle", "walk"],
        {"idle": 0.0, "walk": 1.6},  # same slot layout as the wolf/blacksmith
        base_out="/tmp/synmergia_models/_player_%s_base.glb" % name,
        clip_dir="/tmp/synmergia_models/_player_%s_clips" % name,
    )
    print("GEN_PLAYER_DONE %s -> %s" % (name, out))


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names = [a for a in args if a in SPECIES] or list(SPECIES.keys())
    for name in names:
        build_species(name)


main()
