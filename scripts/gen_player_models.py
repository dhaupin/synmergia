# Synmergia procedural model generator: the playable bodies.
#
# WHY ONE GENERATOR FOR EVERY BODY: a body is the CANON RIG at different
# ratios, not a different rig (owner ruling 2026-12-05). Three species x two
# presentations = six bodies, all from this file, all carrying the same 20
# bones and the same five clips. Classes stay verbs on a body; identity is
# gear and effects, never a seventh body.
#
# THE PROPORTIONS ARE DATA: game/data/body/profiles.json holds each body's
# scale, per-bone ratios, girth and target height. game/core/schemas/
# body_profile.gd reads the SAME file for the gear-fit law, so one weapon is
# authored once and scaled per body instead of doubling every gear model.
#
# The export pipeline is the shared one (scripts/model_export_lib.py): export
# once per clip, merge, NLA slot fixup. Its Blender-4.x traps (quaternion keys
# only, only SCENE mode exports one action, scene range clamped to the action)
# are documented in labs/prd-3d-pipeline.md section 6.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_player_models.py
#   blender ... --python scripts/gen_player_models.py -- human male
#   blender ... --python scripts/gen_player_models.py -- body_akkan_female
#
# Deterministic: no rng anywhere; same input -> same .glb geometry.
#
# Output (one .glb per body, filename IS the registry id):
#   game/data/models/players/player_human_male.glb
#   game/data/models/players/player_human_female.glb
#   ... one per profile in profiles.json
#
# THE CANON CONTRACT (do not rename -- rigstruct and the gear-fit law read
# these): the 20 bones in BONES below, and the clips idle, walk, run, attack,
# cast, hurt, emote_wave, emote_bow.

import json
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib
import model_primitives

OUT_DIR = os.path.join(_REPO_ROOT, "game", "data", "models", "players")
PROFILES_PATH = os.path.join(_REPO_ROOT, "game", "data", "body", "profiles.json")
RIG = "rig_player"

# The canon biped rig, authored once. Every part below is weighted to one of
# these bones; a body differs from canon in proportion and palette only.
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
CANON = {b[0]: b for b in BONES}

# The clips every body carries. Order matters: fix_clip_ranges lays the first
# two in their pinned NLA slots and appends the rest after them.
CLIPS = ("idle", "walk", "run", "attack", "cast", "hurt", "emote_wave", "emote_bow",
         "emote_dance", "emote_sit", "emote_cheer", "ride_sit")

# (part name, size (x, y, z), centre, palette key, bone, girth region)
# Girth regions: shoulder / chest / waist / hip. A part with no region
# follows the body's uniform scale only (limbs, head, hands, feet).
PARTS = (
    ("pelvis", (0.30, 0.22, 0.22), (0, 0, 0.98), "cloth", "hips", "hip"),
    ("torso", (0.36, 0.24, 0.40), (0, 0, 1.26), "cloth", "spine", "chest"),
    ("chestplate", (0.40, 0.26, 0.16), (0, 0, 1.44), "cloth", "chest", "chest"),
    ("belt", (0.34, 0.24, 0.06), (0, 0, 1.08), "trim", "hips", "waist"),
    ("neck_skin", (0.10, 0.10, 0.10), (0, 0, 1.56), "skin", "neck", ""),
    ("head", (0.22, 0.24, 0.24), (0, 0, 1.72), "skin", "head", ""),
    ("hair", (0.24, 0.26, 0.07), (0, 0.01, 1.85), "hair", "head", ""),
    ("eye_l", (0.04, 0.02, 0.04), (0.055, -0.12, 1.74), "eye", "head", ""),
    ("eye_r", (0.04, 0.02, 0.04), (-0.055, -0.12, 1.74), "eye", "head", ""),
    ("shoulder_l", (0.14, 0.18, 0.14), (0.25, 0, 1.45), "trim", "clavicle_l", "shoulder"),
    ("shoulder_r", (0.14, 0.18, 0.14), (-0.25, 0, 1.45), "trim", "clavicle_r", "shoulder"),
    ("upper_arm_l", (0.11, 0.12, 0.30), (0.26, 0, 1.30), "skin", "upper_arm_l", ""),
    ("upper_arm_r", (0.11, 0.12, 0.30), (-0.26, 0, 1.30), "skin", "upper_arm_r", ""),
    ("lower_arm_l", (0.09, 0.10, 0.28), (0.27, 0, 1.02), "skin", "lower_arm_l", ""),
    ("lower_arm_r", (0.09, 0.10, 0.28), (-0.27, 0, 1.02), "skin", "lower_arm_r", ""),
    ("hand_l", (0.09, 0.10, 0.10), (0.27, 0, 0.85), "skin", "hand_l", ""),
    ("hand_r", (0.09, 0.10, 0.10), (-0.27, 0, 0.85), "skin", "hand_r", ""),
    ("thigh_l", (0.14, 0.16, 0.36), (0.11, 0, 0.76), "cloth", "thigh_l", "hip"),
    ("thigh_r", (0.14, 0.16, 0.36), (-0.11, 0, 0.76), "cloth", "thigh_r", "hip"),
    ("shin_l", (0.12, 0.13, 0.32), (0.11, 0, 0.44), "boot", "shin_l", ""),
    ("shin_r", (0.12, 0.13, 0.32), (-0.11, 0, 0.44), "boot", "shin_r", ""),
    ("foot_l", (0.14, 0.26, 0.10), (0.11, -0.06, 0.26), "boot", "foot_l", ""),
    ("foot_r", (0.14, 0.26, 0.10), (-0.11, -0.06, 0.26), "boot", "foot_r", ""),
)

# Palette per species. A presentation does not change the palette: the body
# TYPE changes proportion, not the species' colours.
SPECIES = {
    "akkan": {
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


def load_profiles():
    """Read the ONE proportion source. A missing file is a named refusal."""
    if not os.path.exists(PROFILES_PATH):
        raise SystemExit("REFUSED: no body profiles at %s" % PROFILES_PATH)
    with open(PROFILES_PATH, "r", encoding="utf-8") as f:
        data = json.load(f)
    profiles = {}
    for row in data.get("profiles", []):
        pid = str(row.get("id", ""))
        if not pid:
            raise SystemExit("REFUSED: a body profile has no id")
        for key in ("species_id", "body_type"):
            if not str(row.get(key, "")):
                raise SystemExit("REFUSED: body profile '%s' names no %s" % (pid, key))
        if row["species_id"] not in SPECIES:
            raise SystemExit("REFUSED: body profile '%s' names unknown species '%s'"
                             % (pid, row["species_id"]))
        profiles[pid] = row
    return profiles


def bone_scale(profile, bone):
    # A bone the profile does not name is canon length; `scale` multiplies all.
    return float(profile.get("scale", 1.0)) * float(profile.get("bone_ratios", {}).get(bone, 1.0))


def girth(profile, region):
    if not region:
        return 1.0
    return float(profile.get("girth", {}).get(region, 1.0))


def bone_geometry(profile):
    """Rest heads/tails with each bone's length ratio applied.

    A child's head rides its parent's scaled offset, so a longer thigh
    carries the knee down instead of leaving it behind.
    """
    geom = {}
    for name, head, tail, par in BONES:
        s = bone_scale(profile, name)
        if par is None:
            h = head
        else:
            ph, _pt = geom[par]
            o = CANON[par][1]
            ps = bone_scale(profile, par)
            h = (ph[0] + (head[0] - o[0]) * ps,
                 ph[1] + (head[1] - o[1]) * ps,
                 ph[2] + (head[2] - o[2]) * ps)
        t = (h[0] + (tail[0] - head[0]) * s,
             h[1] + (tail[1] - head[1]) * s,
             h[2] + (tail[2] - head[2]) * s)
        geom[name] = (h, t)
    return geom


def mat(name, color, rough=0.9, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


# One owner for the primitive: `model_primitives.box`.
#
# Round 59 fixed the `/ 2.0` scale in this file's copy (it halved every part:
# the hero drew as ~8 disconnected cuboids while the bones kept their authored
# spacing). This fold deletes the correct copy too, because a second copy is
# how the defect came back. `primitive_cube_add(size=1.0)` is already a 1 m
# cube, so the authored size IS the scale.
box = model_primitives.box


def parent_keep(ob, par):
    mw = ob.matrix_world.copy()
    ob.parent = par
    ob.matrix_world = mw


def mesh_extent(parts):
    """The built geometry's own vertical span, from its vertices."""
    lo = 1e9
    hi = -1e9
    for ob, _bone in parts:
        mw = ob.matrix_world
        for v in ob.data.vertices:
            z = (mw @ v.co).z
            lo = min(lo, z)
            hi = max(hi, z)
    return lo, hi


def build_body(profile, geom, mats):
    parts = []
    for name, size, loc, key, bone, region in PARTS:
        s = bone_scale(profile, bone)
        xy = float(profile.get("scale", 1.0)) * girth(profile, region)
        # A part rides its own bone: its height follows the bone's scale and
        # its centre keeps the canon offset from that bone's head, scaled.
        head_z = CANON[bone][1][2]
        cz = geom[bone][0][2] + (loc[2] - head_z) * s
        dims = (size[0] * xy, size[1] * xy, size[2] * s)
        pos = (loc[0] * xy, loc[1] * xy, cz)
        # The mesh node is "part_<name>", never the bone's own name. A mesh
        # and a bone sharing a name is legal glTF, but it makes every bone-name
        # lookup (`Skeleton3D.find_bone("hand_r")`, which the gear-fit law
        # mounts by) depend on importer collision handling -- not a bet worth
        # taking. NOTE: a "hand_r_2" sighting during this round turned out to
        # be a STALE IMPORT CACHE, not a collision; the prefix is precautionary,
        # and the real lesson is to re-import before trusting bone names.
        o = box("part_" + name, dims, pos, mats[key])
        # Edge-split keeps the low-poly boxes reading as hard planes.
        o.modifiers.new("EdgeSplit", "EDGE_SPLIT").split_angle = 0.5
        parts.append((o, bone))
    return parts


def build_rig(profile, geom):
    # Built from data, NOT bpy.ops.object.armature_add: the operator seeds an
    # extra bone named "Bone" which ships in the GLB, so rigstruct's validator
    # counts 21 joints against a closed canon list of 20. Five of the old bones
    # also came out parented to the armature root rather than to their parent.
    arm_data = bpy.data.armatures.new(RIG)
    arm = bpy.data.objects.new(RIG, arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm_data.edit_bones

    for name, _head, _tail, par in BONES:
        b = eb.new(name)
        b.head = geom[name][0]
        b.tail = geom[name][1]
        if par:
            b.parent = eb[par]

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def assign_weights(parts, arm, spec):
    # Explicit one-bone-per-part groups. No auto-weight: low-poly boxes
    # sharing an auto weight smear at the joints (the blacksmith's lesson).
    # The bone comes from the PARTS tuple, not the object name -- the object
    # name is prefixed and would not match.
    for p, gname in parts:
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

    # --- walk: 32f cycle at 30fps. Contralateral limbs, keys on the sine
    #     extremes as well as the zero crossings (keying only zeros moves
    #     nothing -- the blacksmith's first attempt).
    model_export_lib.make_action(arm, "walk")
    swing = 0.45
    frame_phases = ((1, 0.0), (9, swing), (17, 0.0), (25, -swing), (33, 0.0))

    def swing_keys(sign):
        return [(f, (sign * ang, 0, 0)) for f, ang in frame_phases]

    model_export_lib.key_quat(arm, "thigh_l", swing_keys(1.0))
    model_export_lib.key_quat(arm, "thigh_r", swing_keys(-1.0))
    model_export_lib.key_quat(arm, "shin_l", [(1, (0, 0, 0)), (9, (-0.35, 0, 0)), (17, (0, 0, 0)), (25, (-0.12, 0, 0)), (33, (0, 0, 0))])
    model_export_lib.key_quat(arm, "shin_r", [(1, (0, 0, 0)), (9, (-0.12, 0, 0)), (17, (0, 0, 0)), (25, (-0.35, 0, 0)), (33, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (9, (-0.38, 0, 0.08)), (17, (0, 0, 0.06)), (25, (0.38, 0, 0.08)), (33, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (9, (0.38, 0, -0.08)), (17, (0, 0, -0.06)), (25, (-0.38, 0, -0.08)), (33, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.12, 0, 0)), (9, (0.28, 0, 0)), (17, (0.12, 0, 0)), (25, (0.20, 0, 0)), (33, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (9, (0.20, 0, 0)), (17, (0.12, 0, 0)), (25, (0.28, 0, 0)), (33, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0, 0)), (9, (0, 0.06, 0)), (17, (0, 0, 0)), (25, (0, -0.06, 0)), (33, (0, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (9, (0, -0.05, 0)), (17, (0, 0, 0)), (25, (0, 0.05, 0)), (33, (0, 0, 0))])

    # --- run: 24f cycle. The walk's gait at a shorter cycle, a bigger swing
    #     and a forward lean; the only band above a walk, so it must read as
    #     a different speed at a glance, not a faster walk.
    model_export_lib.make_action(arm, "run")
    model_export_lib.key_quat(arm, "thigh_l", [(1, (0.85, 0, 0)), (7, (-0.15, 0, 0)), (13, (-0.85, 0, 0)), (19, (0.15, 0, 0)), (25, (0.85, 0, 0))])
    model_export_lib.key_quat(arm, "thigh_r", [(1, (-0.85, 0, 0)), (7, (0.15, 0, 0)), (13, (0.85, 0, 0)), (19, (-0.15, 0, 0)), (25, (-0.85, 0, 0))])
    model_export_lib.key_quat(arm, "shin_l", [(1, (-0.25, 0, 0)), (7, (-1.15, 0, 0)), (13, (-0.2, 0, 0)), (19, (-0.55, 0, 0)), (25, (-0.25, 0, 0))])
    model_export_lib.key_quat(arm, "shin_r", [(1, (-0.2, 0, 0)), (7, (-0.55, 0, 0)), (13, (-0.25, 0, 0)), (19, (-1.15, 0, 0)), (25, (-0.2, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (-0.7, 0, 0.1)), (7, (0, 0, 0.12)), (13, (0.7, 0, 0.1)), (19, (0, 0, 0.12)), (25, (-0.7, 0, 0.1))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0.7, 0, -0.1)), (7, (0, 0, -0.12)), (13, (-0.7, 0, -0.1)), (19, (0, 0, -0.12)), (25, (0.7, 0, -0.1))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.75, 0, 0)), (7, (0.5, 0, 0)), (13, (0.75, 0, 0)), (19, (0.55, 0, 0)), (25, (0.75, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.75, 0, 0)), (7, (0.55, 0, 0)), (13, (0.75, 0, 0)), (19, (0.5, 0, 0)), (25, (0.75, 0, 0))])
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0.1, 0)), (7, (0, 0, 0)), (13, (0, -0.1, 0)), (19, (0, 0, 0)), (25, (0, 0.1, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0.22, 0, 0)), (7, (0.26, -0.06, 0)), (13, (0.22, 0, 0)), (19, (0.26, 0.06, 0)), (25, (0.22, 0, 0))])

    # --- attack: 20f one-shot. Right arm winds back, then drives forward
    #     past the guard while the chest follows through. A combat clip that
    #     only twitches a wrist reads as nothing at range.
    model_export_lib.make_action(arm, "attack")
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (5, (-0.9, 0, -0.2)), (12, (0.95, 0, -0.35)), (20, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (5, (1.1, 0, 0)), (12, (0.05, 0, 0)), (20, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (5, (0, 0.35, 0)), (12, (0, -0.3, 0)), (20, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (12, (0, 0, 0.35)), (20, (0, 0, 0.06))])

    # --- cast: 32f one-shot. Both arms lift clear of the silhouette, the
    #     chest opens and holds the channel, then the hands drive forward on
    #     the release and settle. A spell must read at ten metres.
    model_export_lib.make_action(arm, "cast")
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (8, (-0.5, 0, 1.05)), (22, (-0.5, 0, 1.05)), (32, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (8, (-0.5, 0, -1.05)), (22, (-0.5, 0, -1.05)), (32, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.12, 0, 0)), (8, (0.15, 0, 0.35)), (22, (0.15, 0, 0.35)), (28, (0.9, 0, 0)), (32, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (8, (0.15, 0, -0.35)), (22, (0.15, 0, -0.35)), (28, (0.9, 0, 0)), (32, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (8, (-0.14, 0, 0)), (22, (-0.14, 0, 0)), (32, (0, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (8, (-0.08, 0, 0)), (22, (-0.08, 0, 0)), (32, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (8, (-0.18, 0, 0)), (22, (-0.18, 0, 0)), (32, (0, 0, 0))])

    # --- hurt: 14f one-shot. A hit has to be visible or the player cannot
    #     tell a landed blow from a lag spike: the chest recoils, the head
    #     snaps and the arms flinch.
    model_export_lib.make_action(arm, "hurt")
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (3, (-0.4, 0, 0.08)), (8, (0.1, 0, 0)), (14, (0, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (3, (-0.25, 0, 0)), (14, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (3, (-0.45, 0, 0.1)), (8, (0.08, 0, 0)), (14, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (3, (-0.5, 0, 0.35)), (14, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (3, (-0.5, 0, -0.35)), (14, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0, 0)), (3, (0.08, 0, 0)), (14, (0, 0, 0))])

    # --- emote_wave: 40f one-shot. The right arm lifts clear of the body and
    #     the hand swings twice; the head turns to the greeting.
    model_export_lib.make_action(arm, "emote_wave")
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (8, (0, 0.35, -1.45)), (40, (0, 0.35, -1.45))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (8, (0, 0.9, 0)), (14, (0, 0.55, 0)), (20, (0, 0.95, 0)), (26, (0, 0.55, 0)), (32, (0, 0.9, 0)), (40, (0, 0.9, 0))])
    model_export_lib.key_quat(arm, "hand_r", [(1, (0, 0, 0)), (14, (0, 0, 0.3)), (20, (0, 0, -0.25)), (26, (0, 0, 0.3)), (40, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (8, (0, 0, -0.2)), (32, (0, 0, -0.2)), (40, (0, 0, 0))])

    # --- emote_bow: 48f one-shot. Spine folds, the head follows, the arms
    #     open a little, and the body comes back up -- a bow that ends bent
    #     is a bug, not a flourish.
    model_export_lib.make_action(arm, "emote_bow")
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (16, (0.5, 0, 0)), (30, (0.5, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (16, (0.18, 0, 0)), (30, (0.18, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (16, (0.25, 0, 0)), (30, (0.25, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (16, (-0.3, 0, 0.45)), (30, (-0.3, 0, 0.45)), (48, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (16, (-0.3, 0, -0.45)), (30, (-0.3, 0, -0.45)), (48, (0, 0, -0.06))])

    # --- emote_dance: 60f HOLD. Two bars of sway -- hips circle, the arms
    #     counter-swing, the head keeps time. It LOOPs (rigstruct kind
    #     "hold"), so the last key must equal the first or the loop snaps.
    model_export_lib.make_action(arm, "emote_dance")
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0, 0)), (15, (0, 0.16, 0)), (31, (0, 0, 0)), (45, (0, -0.16, 0)), (61, (0, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (15, (0, -0.1, 0.08)), (31, (0, 0, 0)), (45, (0, 0.1, -0.08)), (61, (0, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (15, (0, -0.12, 0)), (31, (0, 0, 0)), (45, (0, 0.12, 0)), (61, (0, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (15, (-0.7, 0, 0.9)), (31, (0, 0, 0.06)), (45, (-0.3, 0, 0.4)), (61, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (15, (-0.3, 0, -0.4)), (31, (0, 0, -0.06)), (45, (-0.7, 0, -0.9)), (61, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.12, 0, 0)), (15, (0.6, 0, 0.3)), (31, (0.12, 0, 0)), (45, (0.35, 0, 0)), (61, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (15, (0.35, 0, 0)), (31, (0.12, 0, 0)), (45, (0.6, 0, -0.3)), (61, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (15, (0, 0, 0.18)), (31, (0, 0, 0)), (45, (0, 0, -0.18)), (61, (0, 0, 0))])

    # --- emote_sit: 40f HOLD. Fold onto the heels and settle: thighs go flat,
    #     shins tuck, the chest lowers and the head comes up to look ahead.
    #     The last key equals the first so the held pose loops without a pop.
    model_export_lib.make_action(arm, "emote_sit")
    model_export_lib.key_quat(arm, "hips", [(1, (0, 0, 0)), (12, (0.35, 0, 0)), (40, (0.35, 0, 0))])
    model_export_lib.key_quat(arm, "thigh_l", [(1, (0, 0, 0)), (12, (1.35, 0, 0)), (40, (1.35, 0, 0))])
    model_export_lib.key_quat(arm, "thigh_r", [(1, (0, 0, 0)), (12, (1.35, 0, 0)), (40, (1.35, 0, 0))])
    model_export_lib.key_quat(arm, "shin_l", [(1, (0, 0, 0)), (12, (-1.5, 0, 0)), (40, (-1.5, 0, 0))])
    model_export_lib.key_quat(arm, "shin_r", [(1, (0, 0, 0)), (12, (-1.5, 0, 0)), (40, (-1.5, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (12, (-0.12, 0, 0)), (24, (-0.08, 0, 0)), (40, (-0.12, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (12, (0.1, 0, 0)), (40, (0.1, 0, 0))])

    # --- emote_cheer: 36f one-shot. Both arms drive up, the chest opens, a
    #     bounce, then back down -- reads as celebration across a room.
    model_export_lib.make_action(arm, "emote_cheer")
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (0, 0, 0.06)), (8, (-0.2, 0, 1.55)), (20, (-0.2, 0, 1.35)), (36, (0, 0, 0.06))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (0, 0, -0.06)), (8, (-0.2, 0, -1.55)), (20, (-0.2, 0, -1.35)), (36, (0, 0, -0.06))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (0.12, 0, 0)), (8, (0.5, 0, 0.2)), (20, (0.35, 0, 0.2)), (36, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (0.12, 0, 0)), (8, (0.5, 0, -0.2)), (20, (0.35, 0, -0.2)), (36, (0.12, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (8, (-0.2, 0, 0)), (20, (-0.05, 0, 0)), (36, (0, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (8, (-0.12, 0, 0)), (20, (0, 0, 0)), (36, (0, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0, 0, 0)), (8, (-0.25, 0, 0)), (20, (-0.1, 0, 0)), (36, (0, 0, 0))])

    # --- ride_sit: 60f HOLD. The mounted pose: astride a saddle, thighs forward
    #     and splayed clear of the barrel, shins hanging with the feet behind the
    #     girth, the torso a touch forward and the hands carried down-forward to
    #     the saddle's grip. It is a HOLD, not a one-shot: the seat law holds it
    #     for as long as the body is mounted (clips.json `mount_seat` names the
    #     anchor the pad meets), and the last key equals the first so the sway
    #     loops without a pop. This is NOT emote_sit: that one folds onto the
    #     heels (thigh +1.35 swings the legs UNDER the body), which astride a
    #     beast would put both legs through the saddle.
    #     SIGNS (measured, probe_clip_look): +x swings a limb BACKWARD, so a
    #     forward thigh is NEGATIVE x; a knee that hangs the shin down after a
    #     forward thigh is POSITIVE x; +z on the left thigh (and -z on the
    #     right) splays it outward.
    # --- ride_sit: 60f HOLD. The mounted pose: astride a saddle, thighs swung
    #     forward and splayed clear of the barrel, shins hanging with the feet
    #     beside the girth, the torso a touch forward and the hands carried
    #     down-forward to the grip. It is a HOLD, not a one-shot: the seat law
    #     holds it while the body is mounted (clips.json `mount_seat` names the
    #     anchor the pad meets), and the last key equals the first so the sway
    #     loops without a pop. NOT emote_sit: that one folds onto the heels
    #     (thigh +1.35 swings the legs UNDER the body), which astride a beast
    #     would put both legs through the saddle.
    #     Every number is a DELTA from the standing pose the model ships (the
    #     bind pose is not identity, so a bone written to a raw euler flies to
    #     rest -- that trap cost this round three renders). SIGNS, measured on
    #     the built body: thigh -x swings the leg FORWARD; shin +x hangs the
    #     shin DOWN after it; thigh -z on the left (and +z on the right) splays
    #     the knee OUT.
    model_export_lib.make_action(arm, "ride_sit")
    model_export_lib.key_quat(arm, "hips", [(1, (-0.06, 0, 0)), (31, (-0.04, 0.03, 0)), (61, (-0.06, 0, 0))])
    model_export_lib.key_quat(arm, "thigh_l", [(1, (-0.55, 0, -0.25)), (31, (-0.53, 0, -0.27)), (61, (-0.55, 0, -0.25))])
    model_export_lib.key_quat(arm, "thigh_r", [(1, (-0.55, 0, 0.25)), (31, (-0.53, 0, 0.27)), (61, (-0.55, 0, 0.25))])
    model_export_lib.key_quat(arm, "shin_l", [(1, (0.60, 0, 0)), (31, (0.62, 0, 0)), (61, (0.60, 0, 0))])
    model_export_lib.key_quat(arm, "shin_r", [(1, (0.60, 0, 0)), (31, (0.62, 0, 0)), (61, (0.60, 0, 0))])
    model_export_lib.key_quat(arm, "foot_l", [(1, (-0.10, 0, 0)), (61, (-0.10, 0, 0))])
    model_export_lib.key_quat(arm, "foot_r", [(1, (-0.10, 0, 0)), (61, (-0.10, 0, 0))])
    model_export_lib.key_quat(arm, "spine", [(1, (-0.03, 0, 0)), (31, (-0.05, -0.02, 0)), (61, (-0.03, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (-0.05, 0, 0)), (31, (-0.07, 0.02, 0)), (61, (-0.05, 0, 0))])
    model_export_lib.key_quat(arm, "head", [(1, (0.06, 0, 0)), (31, (0.04, 0.03, 0)), (61, (0.06, 0, 0))])
    model_export_lib.key_quat(arm, "upper_arm_l", [(1, (-0.10, 0, 0.10)), (31, (-0.12, 0, 0.12)), (61, (-0.10, 0, 0.10))])
    model_export_lib.key_quat(arm, "upper_arm_r", [(1, (-0.10, 0, -0.10)), (31, (-0.12, 0, -0.12)), (61, (-0.10, 0, -0.10))])
    model_export_lib.key_quat(arm, "lower_arm_l", [(1, (-0.30, 0, 0.06)), (31, (-0.33, 0, 0.08)), (61, (-0.30, 0, 0.06))])
    model_export_lib.key_quat(arm, "lower_arm_r", [(1, (-0.30, 0, -0.06)), (31, (-0.33, 0, -0.08)), (61, (-0.30, 0, -0.06))])


    # LEAVE POSE MODE: export_model's first op is object-mode select_all,
    # and in background mode a POSE context makes its poll fail outright.
    bpy.ops.object.mode_set(mode="OBJECT")


def build_body_model(profile):
    species = str(profile["species_id"])
    spec = SPECIES[species]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    tag = str(profile["id"])
    mats = {
        "skin": mat("skin_" + tag, spec["skin"], spec["rough"], spec["metal"] * 0.2),
        "cloth": mat("cloth_" + tag, spec["cloth"], spec["rough"], spec["metal"]),
        "trim": mat("trim_" + tag, spec["trim"], 0.55, spec["metal"] + 0.25),
        "boot": mat("boot_" + tag, spec["boot"], 0.75, spec["metal"] * 0.5),
        "hair": mat("hair_" + tag, spec["hair"], 0.95, 0.0),
        "eye": mat("eye_" + tag, spec["eye"], 0.25, 0.0),
    }
    geom = bone_geometry(profile)
    parts = build_body(profile, geom, mats)
    arm = build_rig(profile, geom)
    assign_weights(parts, arm, spec)
    animate(arm)
    out = os.path.join(OUT_DIR, "player_%s_%s.glb" % (species, profile["body_type"]))
    model_export_lib.export_model(
        RIG, out, list(CLIPS),
        {"idle": 0.0, "walk": 1.6},  # first two slots; the rest append after
        base_out="/tmp/synmergia_models/_%s_base.glb" % tag,
        clip_dir="/tmp/synmergia_models/_%s_clips" % tag,
    )
    # The height a profile authors is the GEOMETRY's own extent, measured from
    # the built vertices (not a bone tail, which floats above the boots). The
    # gate measures the same thing on the mounted mesh, so a claim that drifts
    # is refused here rather than discovered there.
    lo, hi = mesh_extent(parts)
    measured = round(hi - lo, 3)
    authored = float(profile.get("height_m", measured))
    print("GEN_BODY_DONE %s -> %s (measured height %.3f m, authored %.3f m)"
          % (tag, out, measured, authored))
    if authored > 0 and abs(measured - authored) / authored > 0.02:
        raise SystemExit(
            "REFUSED: profile '%s' claims %.3f m but the build reaches %.3f m -- "
            "fix the record, do not let the gate discover it later" % (tag, authored, measured))


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    profiles = load_profiles()
    wanted = []
    if args:
        if args[0] in profiles:
            wanted = [profiles[a] for a in args]
        elif len(args) >= 2:
            wanted = [p for p in profiles.values()
                      if p["species_id"] == args[0] and p["body_type"] == args[1]]
    if not wanted:
        wanted = list(profiles.values())
    for profile in wanted:
        build_body_model(profile)


main()
