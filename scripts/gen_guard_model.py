# Synmergia procedural model generator: village guard.
#
# Builds the village watch from the same salvaged-block vocabulary the
# blacksmith uses (prd-world.md: scarcity, assembled from salvage, no factory
# lines) on the SAME biped rig, so the two NPCs share one skeleton and one
# clip layout. Exports .glb named after the model registry id
# (prd-3d-pipeline.md: the filename IS the id).
#
# Why this exists: round 42 gave every NPC a body by reusing the player
# species bodies, because no Blender was installed. The guard then wore the
# human player body and read as "a person", not as the watch. This generator
# is the bespoke body: closed helm, spear, shield, olive tabard, iron plate,
# and ONE teal dormant accent (art-direction sec. 3: teal = dormant tech).
#
# Usage:
#   export LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu
#   blender --background --factory-startup --python scripts/gen_guard_model.py
#
# Deterministic: no rng anywhere, box/cone/cylinder primitives only (UV-sphere
# exports are nondeterministic in this build -- agent lore), so the same input
# gives the same .glb geometry.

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

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_guard_village.glb")
RIG = "rig_guard"

# Palette (art-direction sec. 3): neutrals carry the body, ONE accent speaks.
COL_LEATHER = (0.075, 0.068, 0.060, 1.0)   # soot leather, straps, boots
COL_TABARD = (0.245, 0.240, 0.185, 1.0)    # olive-khaki, the watch's cloth
COL_SKIN = (0.550, 0.380, 0.260, 1.0)      # hands and the lower jaw
COL_IRON = (0.200, 0.205, 0.215, 1.0)      # hammered plate
COL_STEEL = (0.360, 0.365, 0.380, 1.0)     # spear and shield boss
COL_RUST = (0.340, 0.215, 0.150, 1.0)      # red-brown bindings
COL_WOOD = (0.190, 0.140, 0.095, 1.0)      # shield face
COL_TEAL = (0.235, 0.470, 0.470, 1.0)      # dormant tech: visor slit, gorget


def mat(name, color, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


# One owner for the primitive: `npc_body_lib.box`.
#
# Round 93: this file used to retype the helper, and the copy kept a `/2.0`
# scale that drew every box at HALF its authored size. The parts below are
# authored at full metric size (a 0.23 m helm is a 0.23 m helm), so the
# duplicate is deleted, not patched. Round 59 fixed the same line in the hero
# generator, which is why the hero and these bodies now share one scale.
box = nbl.box


def cyl(name, r, depth, loc, rot=(0, 0, 0), verts=10, material=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc,
                                        rotation=rot, vertices=verts)
    o = bpy.context.active_object
    o.name = name
    if material:
        o.data.materials.append(material)
    return o


def cone(name, r, depth, loc, rot=(0, 0, 0), verts=10, material=None):
    bpy.ops.mesh.primitive_cone_add(radius1=r, radius2=0.0, depth=depth,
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
    """A 1.8 m guard. Part names never equal a bone name: the importer
    renames a BONE that collides with a mesh part (agent lore), and the
    blacksmith's `head` part already sits in that trap."""
    parts = []

    # Feet and legs: leather boots under iron greaves.
    parts.append(box("boot_l", (0.17, 0.11, 0.15), (-0.12, 0.03, 0.075), MAT_LEATHER))
    parts.append(box("boot_r", (0.17, 0.11, 0.15), (0.12, 0.03, 0.075), MAT_LEATHER))
    parts.append(box("leg_l", (0.15, 0.15, 0.40), (-0.12, 0, 0.36), MAT_TABARD))
    parts.append(box("leg_r", (0.15, 0.15, 0.40), (0.12, 0, 0.36), MAT_TABARD))
    parts.append(box("greave_l", (0.16, 0.16, 0.20), (-0.12, -0.01, 0.30), MAT_IRON))
    parts.append(box("greave_r", (0.16, 0.16, 0.20), (0.12, -0.01, 0.30), MAT_IRON))
    parts.append(box("knee_l", (0.13, 0.06, 0.07), (-0.12, -0.09, 0.41), MAT_STEEL))
    parts.append(box("knee_r", (0.13, 0.06, 0.07), (0.12, -0.09, 0.41), MAT_STEEL))

    # Hips, belt, cuirass.
    parts.append(box("hips_block", (0.36, 0.22, 0.18), (0, 0, 0.67), MAT_TABARD))
    parts.append(box("belt", (0.38, 0.24, 0.06), (0, 0, 0.72), MAT_LEATHER))
    parts.append(box("belt_plate", (0.10, 0.03, 0.07), (0, -0.13, 0.72), MAT_RUST))
    parts.append(box("cuirass", (0.44, 0.27, 0.48), (0, 0, 1.02), MAT_IRON))
    # The watch's tabard hangs OVER the plate, front and back.
    parts.append(box("tabard", (0.30, 0.02, 0.62), (0, -0.145, 0.94), MAT_TABARD))
    parts.append(box("tabard_back", (0.26, 0.02, 0.44), (0, 0.145, 1.00), MAT_TABARD))
    # Three iron straps across the chest: plate is repaired, not forged.
    for i, z in enumerate((1.12, 1.04, 0.96)):
        parts.append(box("strap_%d" % i, (0.36, 0.03, 0.035), (0, -0.152, z), MAT_RUST))

    # Shoulders and arms.
    parts.append(box("shoulder_l", (0.16, 0.18, 0.16), (-0.30, 0, 1.20), MAT_TABARD))
    parts.append(box("shoulder_r", (0.16, 0.18, 0.16), (0.30, 0, 1.20), MAT_TABARD))
    parts.append(box("pauldron_l", (0.15, 0.23, 0.07), (-0.30, 0, 1.29), MAT_IRON))
    parts.append(box("pauldron_r", (0.15, 0.23, 0.07), (0.30, 0, 1.29), MAT_IRON))
    parts.append(box("arm_upper_l", (0.11, 0.11, 0.26), (-0.32, 0, 1.02), MAT_TABARD))
    parts.append(box("arm_upper_r", (0.11, 0.11, 0.26), (0.32, 0, 1.02), MAT_TABARD))
    parts.append(box("arm_fore_l", (0.10, 0.10, 0.24), (-0.32, 0, 0.78), MAT_SKIN))
    parts.append(box("arm_fore_r", (0.10, 0.10, 0.24), (0.32, 0, 0.78), MAT_SKIN))
    parts.append(cyl("bracer_l", 0.062, 0.16, (-0.32, 0, 0.84),
                     rot=(math.pi / 2, 0, 0), material=MAT_IRON))
    parts.append(cyl("bracer_r", 0.062, 0.16, (0.32, 0, 0.84),
                     rot=(math.pi / 2, 0, 0), material=MAT_IRON))
    parts.append(box("hand_l", (0.09, 0.09, 0.10), (-0.32, 0, 0.61), MAT_LEATHER))
    parts.append(box("hand_r", (0.09, 0.09, 0.10), (0.32, 0, 0.61), MAT_LEATHER))

    # Neck gorget with the one teal accent, then the closed helm.
    parts.append(cyl("gorget", 0.125, 0.07, (0, 0, 1.26), material=MAT_IRON))
    parts.append(cyl("gorget_glow", 0.128, 0.016, (0, 0, 1.235), material=MAT_TEAL))
    parts.append(box("jaw", (0.15, 0.13, 0.08), (0, -0.02, 1.354), MAT_SKIN))
    parts.append(box("helm", (0.23, 0.25, 0.22), (0, 0, 1.47), MAT_IRON))
    parts.append(cone("helm_crest", 0.05, 0.16, (0, 0, 1.64), material=MAT_RUST))
    parts.append(box("visor_slit", (0.17, 0.02, 0.022), (0, -0.127, 1.48), MAT_TEAL))
    parts.append(box("helm_ridge", (0.03, 0.26, 0.05), (0, 0, 1.575), MAT_STEEL))
    parts.append(box("helm_cheek_l", (0.02, 0.14, 0.14), (-0.125, -0.04, 1.45), MAT_STEEL))
    parts.append(box("helm_cheek_r", (0.02, 0.14, 0.14), (0.125, -0.04, 1.45), MAT_STEEL))

    # The spear, held upright in the right hand. 1.85 m shaft + head.
    parts.append(cyl("spear_shaft", 0.018, 1.78, (0.36, -0.02, 0.90),
                     verts=8, material=MAT_WOOD))
    parts.append(cyl("spear_grip", 0.024, 0.16, (0.36, -0.02, 0.72),
                     verts=8, material=MAT_LEATHER))
    parts.append(cyl("spear_collar", 0.030, 0.06, (0.36, -0.02, 1.78),
                     verts=8, material=MAT_STEEL))
    parts.append(cone("spear_head", 0.045, 0.20, (0.36, -0.02, 1.90),
                      verts=8, material=MAT_STEEL))
    parts.append(cone("spear_butt", 0.022, 0.06, (0.36, -0.02, 0.02),
                      rot=(math.pi, 0, 0), verts=8, material=MAT_STEEL))

    # Round shield slung on the back: face, iron rim, steel boss.
    parts.append(cyl("shield_disc", 0.22, 0.03, (0, 0.20, 1.06),
                     rot=(math.pi / 2, 0, 0), verts=14, material=MAT_WOOD))
    parts.append(cyl("shield_rim", 0.235, 0.022, (0, 0.215, 1.06),
                     rot=(math.pi / 2, 0, 0), verts=14, material=MAT_IRON))
    parts.append(cyl("shield_boss", 0.05, 0.05, (0, 0.235, 1.06),
                     rot=(math.pi / 2, 0, 0), verts=10, material=MAT_STEEL))

    for p in parts:
        add_mod(p, "EDGE_SPLIT", split_angle=0.5)
    return parts


def build_rig():
    """The blacksmith's biped chain, retyped for the guard. Built from data,
    not bpy.ops.object.armature_add (the operator seeds a stray `Bone`)."""
    arm_data = bpy.data.armatures.new(RIG)
    arm = bpy.data.objects.new(RIG, arm_data)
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


def assign_weights(parts, arm):
    """Explicit vertex groups, never auto-weights: adjacent boxes smear."""
    groups = {
        "boot_l": ["shin_l"], "leg_l": ["thigh_l", "shin_l"],
        "greave_l": ["shin_l"], "knee_l": ["thigh_l"],
        "boot_r": ["shin_r"], "leg_r": ["thigh_r", "shin_r"],
        "greave_r": ["shin_r"], "knee_r": ["thigh_r"],
        "hips_block": ["hips"], "belt": ["hips"], "belt_plate": ["hips"],
        "cuirass": ["spine", "chest"], "tabard": ["spine", "chest"],
        "tabard_back": ["spine", "chest"],
        "strap_0": ["chest"], "strap_1": ["spine", "chest"], "strap_2": ["spine"],
        "shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
        "pauldron_l": ["arm_l"], "pauldron_r": ["arm_r"],
        "arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
        "arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
        "bracer_l": ["forearm_l"], "bracer_r": ["forearm_r"],
        "hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
        "gorget": ["neck"], "gorget_glow": ["neck"], "jaw": ["head"],
        "helm": ["head"], "helm_crest": ["head"], "visor_slit": ["head"],
        "helm_ridge": ["head"], "helm_cheek_l": ["head"], "helm_cheek_r": ["head"],
        "spear_shaft": ["forearm_r"], "spear_grip": ["forearm_r"],
        "spear_collar": ["forearm_r"], "spear_head": ["forearm_r"],
        "spear_butt": ["forearm_r"],
        "shield_disc": ["chest"], "shield_rim": ["chest"], "shield_boss": ["chest"],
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


def pose_arm(arm):
    """The watch's stance: left arm relaxed, right forearm raised to the
    spear's grip. Applied once so the BIND pose is the character pose."""
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for name, rot in (("arm_l", (0, -0.35, 0)), ("forearm_l", (0, 0.55, 0)),
                      ("arm_r", (0.10, 0.25, 0)), ("forearm_r", (0.05, -0.55, 0))):
        pb = arm.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = rot
    bpy.ops.pose.armature_apply()
    bpy.ops.object.mode_set(mode="OBJECT")


def make_action(arm, name):
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    arm.animation_data.action = act
    return act


def animate(arm):
    """idle (48f) + walk (32f), keyed in QUATERNION space: XYZ-euler bone
    FCurves are silently dropped by the exporter."""
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    def key_quat(pb_name, frames):
        pb = arm.pose.bones[pb_name]
        pb.rotation_mode = "QUATERNION"
        for f, rot in frames:
            pb.rotation_quaternion = Euler(rot, "XYZ").to_quaternion()
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    idle = make_action(arm, "idle")
    idle_keys = (
        ("spine",     [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))]),
        ("chest",     [(1, (0, 0, 0)), (24, (-0.02, 0, 0)), (48, (0, 0, 0))]),
        ("arm_r",     [(1, (0.10, 0.25, 0)), (24, (0.13, 0.25, 0)), (48, (0.10, 0.25, 0))]),
        ("forearm_r", [(1, (0.05, -0.55, 0)), (24, (0.02, -0.55, 0)), (48, (0.05, -0.55, 0))]),
        ("head",      [(1, (0, 0, 0)), (24, (0, 0.06, 0)), (48, (0, 0, 0))]),
    )
    for name, frames in idle_keys:
        key_quat(name, frames)
    for t in idle.fcurves:
        for kp in t.keyframe_points:
            kp.interpolation = "SINE"

    walk = make_action(arm, "walk")
    swing = 0.50
    walk_frames = ((1, 0.0), (9, math.pi / 2), (17, math.pi),
                   (25, 3 * math.pi / 2), (32, 2 * math.pi))
    walk_keys = (
        ("thigh_l",  [(f, (swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("thigh_r",  [(f, (-swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("shin_l",   [(f, (max(0.0, -0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("shin_r",   [(f, (max(0.0, 0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("arm_l",    [(f, (-0.3 * math.sin(p), 0.35, 0)) for f, p in walk_frames]),
        ("arm_r",    [(f, (0.10 - 0.10 * math.sin(p), 0.25, 0)) for f, p in walk_frames]),
        ("hips",     [(f, (0, 0.04 * math.sin(p), 0)) for f, p in walk_frames]),
    )
    for name, frames in walk_keys:
        key_quat(name, frames)

    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk

    bpy.ops.object.mode_set(mode="OBJECT")


def export(clip_names):
    """idle 48f, walk 32f at 30 fps -> slots at 0.0 s and 1.6 s."""
    return model_export_lib.export_model(
        RIG, OUT, clip_names,
        {"idle": 0.0, "walk": 1.6},
        base_out=os.path.join(model_export_lib.TMP_ROOT, "_guard_base.glb"),
        clip_dir=os.path.join(model_export_lib.TMP_ROOT, "_guard_clips"),
    )


# --- build ---
# Factory reset FIRST: it wipes the scene and every material made before it.
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_LEATHER = mat("m_g_leather", COL_LEATHER, rough=0.9)
MAT_TABARD = mat("m_g_tabard", COL_TABARD, rough=0.95)
MAT_SKIN = mat("m_g_skin", COL_SKIN, rough=0.7)
MAT_IRON = mat("m_g_iron", COL_IRON, rough=0.45, metal=0.8)
MAT_STEEL = mat("m_g_steel", COL_STEEL, rough=0.3, metal=0.9)
MAT_RUST = mat("m_g_rust", COL_RUST, rough=0.8, metal=0.2)
MAT_WOOD = mat("m_g_wood", COL_WOOD, rough=0.95)
MAT_TEAL = mat("m_g_teal", COL_TEAL, rough=0.25)

parts = build_body()
# Round 86: the library's joint seal (shoulders, pelvis, neck, wrists, ankles),
# BY VALUE, so this older body closes the same gaps the newer ones do. Measured
# before: 9 connected ink islands; the count after is in the round-86 note.
SEAL = nbl.seal_parts(MAT_TABARD, MAT_LEATHER)
for _seal_part, _seal_bones in SEAL:
    parts.append(_seal_part)
arm = build_rig()
pose_arm(arm)
assign_weights(parts, arm)
animate(arm)
export(["idle", "walk"])

print("GEN_GUARD_DONE -> " + OUT)
