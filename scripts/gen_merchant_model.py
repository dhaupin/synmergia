# Synmergia procedural model generator: general merchant.
#
# A travelling trader for the village market (HitboxProfile hitbox_humanoid):
# a bulky dry-olive canvas coat with a rope belt, a heavy shoulder satchel
# on a crossed strap, coin pouches at the belt, a wide flat-brim hat, and a
# ledger board with one gold clasp and one gold seal (gold = active /
# premium per art-direction sec. 3; no magenta, no violet anywhere).
#
# Rides the blacksmith's biped meta-rig (spine + 2 arms + 2 legs) and bakes
# two clips through the shared export pipeline (model_export_lib:
# export-once-per-clip + stdlib merge + NLA slots):
#
#   idle  -- breathe + ledger-hand micro sway (48f @ 30fps)
#   walk  -- a 32f gait cycle; npc_entity swaps idle/walk on movement, so
#            the merchant strides when they walk to the market.
#
# Primitives are box / cone / cylinder ONLY. The lane lore (labs/TASKS.md,
# 2026-11-16) measured UV-sphere exports as NONDETERMINISTIC in this
# Blender build (index-buffer order), so the head is a box and the hat is
# two cylinders: same input, same .glb, every run.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_merchant_model.py
#
# Deterministic: no rng anywhere; same input -> same .glb geometry
# (byte-identical within one blender version).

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

# Final artifact lands IN THE REPO (filename == ModelData id, the model
# registry per prd-3d-pipeline.md). Intermediates stay in /tmp.
OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_merchant_general.glb")
RIG = "rig_merchant"

# Palette: dry olive canvas, rope, worn leather, muted skin, iron toecaps,
# and the one premium accent the art bible allows a vendor: gold.
COL_COAT = (0.30, 0.29, 0.195, 1.0)
COL_COAT_DARK = (0.215, 0.205, 0.135, 1.0)
COL_ROPE = (0.42, 0.36, 0.22, 1.0)
COL_LEATHER = (0.145, 0.105, 0.075, 1.0)
COL_TROUSER = (0.19, 0.175, 0.155, 1.0)
COL_SKIN = (0.55, 0.39, 0.27, 1.0)
COL_IRON = (0.24, 0.24, 0.26, 1.0)
COL_GOLD = (0.75, 0.63, 0.375, 1.0)
COL_PARCHMENT = (0.66, 0.62, 0.50, 1.0)
COL_SHADOW = (0.05, 0.045, 0.04, 1.0)


def patch_gltf_exporter_for_blender4():
    # Blender 4.x defaults the glTF exporter to ACTIONS (writes EVERY
    # action in the file) and gltf_export_anim_single_armature to True
    # (force-includes every armature action). Both break the per-clip
    # export the merge step depends on, so restore the single-active-
    # action behaviour and name each clip after the assigned action.
    op_cls = bpy.types.EXPORT_SCENE_OT_gltf
    orig_execute = op_cls.execute

    def patched_execute(self, context):
        if self.export_animations:
            self.export_animation_mode = "ACTIVE_ACTIONS"
            self.export_anim_single_armature = False
            clip_name = "Animation"
            for ob in bpy.data.objects:
                ad = getattr(ob, "animation_data", None)
                if ad is not None and ad.action is not None:
                    clip_name = ad.action.name
                    break
            self.export_nla_strips_merged_animation_name = clip_name
        return orig_execute(self, context)

    op_cls.execute = patched_execute


def mat(name, color, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(name, size, loc, material, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2.0, size[1] / 2.0, size[2] / 2.0)
    o.rotation_euler = Euler(rot, "XYZ")
    o.data.materials.append(material)
    return o


def cyl(name, r, depth, loc, rot=(0, 0, 0), verts=10, material=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.active_object
    o.name = name
    if material:
        o.data.materials.append(material)
    return o


def cone(name, r1, r2, depth, loc, rot=(0, 0, 0), verts=10, material=None):
    bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot, vertices=verts)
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

    # Sturdy boots with iron toecaps (feet on the y=0 ground plane).
    parts.append(box("boot_l", (0.17, 0.13, 0.15), (-0.12, 0.02, 0.075), MAT_LEATHER))
    parts.append(box("boot_r", (0.17, 0.13, 0.15), (0.12, 0.02, 0.075), MAT_LEATHER))
    parts.append(box("toecap_l", (0.16, 0.06, 0.09), (-0.12, -0.07, 0.05), MAT_IRON))
    parts.append(box("toecap_r", (0.16, 0.06, 0.09), (0.12, -0.07, 0.05), MAT_IRON))
    # Trouser legs.
    parts.append(box("leg_l", (0.15, 0.15, 0.42), (-0.12, 0, 0.37), MAT_TROUSER))
    parts.append(box("leg_r", (0.15, 0.15, 0.42), (0.12, 0, 0.37), MAT_TROUSER))
    # Hips ("_block": a mesh part may not share a bone's name).
    parts.append(box("hips_block", (0.38, 0.24, 0.18), (0, 0, 0.67), MAT_TROUSER))

    # The coat: a heavy barrel torso, wider than the smith's, plus a skirt
    # of three canvas panels that hang over the hips.
    parts.append(box("torso", (0.52, 0.34, 0.52), (0, 0, 1.02), MAT_COAT))
    parts.append(box("coat_skirt_f", (0.46, 0.04, 0.26), (0, -0.17, 0.72), MAT_COAT))
    parts.append(box("coat_skirt_b", (0.46, 0.04, 0.26), (0, 0.17, 0.72), MAT_COAT))
    parts.append(box("coat_skirt_l", (0.04, 0.30, 0.26), (-0.255, 0, 0.72), MAT_COAT))
    parts.append(box("coat_skirt_r", (0.04, 0.30, 0.26), (0.255, 0, 0.72), MAT_COAT))
    # Coat lapels: two dark panels down the chest opening.
    parts.append(box("lapel_l", (0.12, 0.02, 0.40), (-0.10, -0.175, 1.06), MAT_COAT_DARK))
    parts.append(box("lapel_r", (0.12, 0.02, 0.40), (0.10, -0.175, 1.06), MAT_COAT_DARK))
    # The rope belt: one band, and a knot at the front.
    parts.append(box("belt", (0.54, 0.36, 0.055), (0, 0, 0.80), MAT_ROPE))
    parts.append(box("belt_knot", (0.10, 0.05, 0.09), (0.06, -0.175, 0.79), MAT_ROPE))
    parts.append(box("belt_tail", (0.05, 0.03, 0.16), (0.06, -0.185, 0.70), MAT_ROPE))

    # Coin pouches: two at the belt, one bulging.
    parts.append(box("pouch_l", (0.11, 0.09, 0.12), (-0.19, -0.16, 0.70), MAT_LEATHER))
    parts.append(box("pouch_r", (0.09, 0.08, 0.10), (-0.05, -0.17, 0.69), MAT_LEATHER))
    parts.append(box("pouch_l_flap", (0.12, 0.10, 0.03), (-0.19, -0.16, 0.77), MAT_COAT_DARK))

    # The shoulder satchel: a heavy bag on the right hip, with a flap and
    # one small gold buckle. It hangs from a strap crossed over the chest.
    parts.append(box("satchel", (0.28, 0.14, 0.26), (0.30, 0.10, 0.66), MAT_LEATHER))
    parts.append(box("satchel_flap", (0.30, 0.15, 0.04), (0.30, 0.10, 0.79), MAT_COAT_DARK))
    parts.append(box("satchel_clasp", (0.05, 0.02, 0.05), (0.30, 0.03, 0.71), MAT_GOLD))
    parts.append(box("strap_main", (0.07, 0.03, 0.62), (0.10, -0.17, 1.06), MAT_LEATHER,
        rot=(0, math.radians(-24), 0)))
    parts.append(box("strap_back", (0.07, 0.03, 0.58), (0.10, 0.17, 1.06), MAT_LEATHER,
        rot=(0, math.radians(-24), 0)))
    # A second, thinner strap over the left shoulder (travelling kit).
    parts.append(box("strap_second", (0.055, 0.03, 0.54), (-0.12, -0.17, 1.07), MAT_ROPE,
        rot=(0, math.radians(18), 0)))

    # Shoulders, sleeves, forearms, hands.
    parts.append(box("shoulder_l", (0.18, 0.20, 0.18), (-0.31, 0, 1.20), MAT_COAT))
    parts.append(box("shoulder_r", (0.18, 0.20, 0.18), (0.31, 0, 1.20), MAT_COAT))
    parts.append(box("arm_upper_l", (0.12, 0.12, 0.26), (-0.33, 0, 1.02), MAT_COAT))
    parts.append(box("arm_upper_r", (0.12, 0.12, 0.26), (0.33, 0, 1.02), MAT_COAT))
    parts.append(box("arm_fore_l", (0.10, 0.10, 0.24), (-0.33, 0, 0.78), MAT_SKIN))
    parts.append(box("arm_fore_r", (0.10, 0.10, 0.24), (0.33, 0, 0.78), MAT_SKIN))
    parts.append(box("hand_l", (0.095, 0.095, 0.11), (-0.33, 0, 0.61), MAT_SKIN))
    parts.append(box("hand_r", (0.095, 0.095, 0.11), (0.33, 0, 0.61), MAT_SKIN))
    # A coat cuff at each wrist.
    parts.append(cyl("cuff_l", 0.075, 0.06, (-0.33, 0, 0.70), rot=(math.pi / 2, 0, 0), material=MAT_COAT_DARK))
    parts.append(cyl("cuff_r", 0.075, 0.06, (0.33, 0, 0.70), rot=(math.pi / 2, 0, 0), material=MAT_COAT_DARK))

    # Neck and head: a box head (spheres are nondeterministic, see header),
    # a nose, brows and a short chin beard.
    parts.append(box("neck_block", (0.11, 0.11, 0.09), (0, 0, 1.31), MAT_SKIN))
    parts.append(box("head_block", (0.21, 0.21, 0.24), (0, 0, 1.45), MAT_SKIN))
    parts.append(box("nose", (0.05, 0.06, 0.06), (0, -0.12, 1.43), MAT_SKIN))
    parts.append(box("brow", (0.19, 0.02, 0.03), (0, -0.105, 1.52), MAT_SHADOW))
    parts.append(box("beard_chin", (0.13, 0.06, 0.09), (0, -0.09, 1.34), MAT_COAT_DARK))
    # A high coat collar behind the neck.
    parts.append(box("collar", (0.27, 0.20, 0.10), (0, 0.02, 1.31), MAT_COAT_DARK))

    # The wide flat-brim hat: a low crown and a broad brim.
    parts.append(cyl("hat_brim", 0.27, 0.025, (0, 0, 1.575), verts=16, material=MAT_COAT_DARK))
    parts.append(cyl("hat_crown", 0.145, 0.15, (0, 0, 1.655), verts=16, material=MAT_COAT_DARK))
    parts.append(cyl("hat_band", 0.152, 0.035, (0, 0, 1.60), verts=16, material=MAT_ROPE))

    # The ledger board, carried in the left hand: a parchment face on a
    # dark board, one gold clasp at the bottom edge and one gold seal.
    parts.append(box("ledger_board", (0.22, 0.025, 0.28), (-0.36, -0.16, 0.74), MAT_COAT_DARK,
        rot=(math.radians(12), 0, 0)))
    parts.append(box("ledger_face", (0.19, 0.012, 0.24), (-0.36, -0.172, 0.745), MAT_PARCHMENT,
        rot=(math.radians(12), 0, 0)))
    parts.append(box("ledger_clasp", (0.06, 0.02, 0.035), (-0.36, -0.176, 0.625), MAT_GOLD,
        rot=(math.radians(12), 0, 0)))
    parts.append(cyl("ledger_seal", 0.022, 0.012, (-0.31, -0.178, 0.84),
        rot=(math.pi / 2 + math.radians(12), 0, 0), verts=12, material=MAT_GOLD))

    for p in parts:
        add_mod(p, "EDGE_SPLIT", split_angle=0.5)
    return parts


def build_rig():
    # Built from data, NOT bpy.ops.object.armature_add: the operator seeds
    # an extra bone literally named "Bone" that ships in the GLB and trips
    # the rigstruct bone-hygiene gate. Same fix as gen_player_models.py.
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

    # Chain up: hips -> spine -> chest -> neck -> head.
    bone("root", (0, 0, 0), (0, 0.01, 0))
    bone("hips", (0, 0, 0.67), (0, 0, 0.80), "root")
    bone("spine", (0, 0, 0.80), (0, 0, 1.00), "hips")
    bone("chest", (0, 0, 1.00), (0, 0, 1.26), "spine")
    bone("neck", (0, 0, 1.26), (0, 0, 1.36), "chest")
    bone("head", (0, 0, 1.36), (0, 0, 1.58), "neck")
    # Arms: shoulder -> elbow -> wrist.
    bone("arm_l", (-0.31, 0, 1.20), (-0.33, 0, 0.92), "chest")
    bone("forearm_l", (-0.33, 0, 0.92), (-0.33, 0, 0.66), "arm_l")
    bone("arm_r", (0.31, 0, 1.20), (0.33, 0, 0.92), "chest")
    bone("forearm_r", (0.33, 0, 0.92), (0.33, 0, 0.66), "arm_r")
    # Legs: thigh -> shin.
    bone("thigh_l", (-0.12, 0, 0.64), (-0.12, 0, 0.34), "hips")
    bone("shin_l", (-0.12, 0, 0.34), (-0.12, 0, 0.10), "thigh_l")
    bone("thigh_r", (0.12, 0, 0.64), (0.12, 0, 0.34), "hips")
    bone("shin_r", (0.12, 0, 0.34), (0.12, 0, 0.10), "thigh_r")

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def apply_part_transforms(parts):
	# APPLY EACH PART'S SCALE AND ROTATION BEFORE ANY SKINNING. A part built
	# as a unit cube then scaled to its box size carries that scale on the
	# OBJECT, and the Armature modifier deforms in object space: the bone
	# transform's translation is then multiplied by the object scale, so every
	# part is pushed away from the origin in proportion to its own size. The
	# visual is a body whose pieces float apart (the merchant's first render
	# showed it, and the shipped blacksmith screenshot has the same defect).
	# The glb's inverse bind matrices are correct either way, so this is a
	# Blender-side evaluation bug; applying the transforms makes the scene
	# agree with the file.
	for p in parts:
		bpy.ops.object.select_all(action="DESELECT")
		p.select_set(True)
		bpy.context.view_layer.objects.active = p
		bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)


def assign_weights(parts, arm):
	# Explicit vertex groups beat auto-weights for block-bodies: every part
	# gets a deterministic binding, no envelope spill between adjacent
	# boxes (the classic auto-weight smear on low-poly).
    groups = {
        "boot_l": ["shin_l"], "leg_l": ["thigh_l", "shin_l"],
        "boot_r": ["shin_r"], "leg_r": ["thigh_r", "shin_r"],
        "toecap_l": ["shin_l"], "toecap_r": ["shin_r"],
        "hips_block": ["hips"],
        "torso": ["spine", "chest"],
        "coat_skirt_f": ["hips"], "coat_skirt_b": ["hips"],
        "coat_skirt_l": ["hips"], "coat_skirt_r": ["hips"],
        "lapel_l": ["chest"], "lapel_r": ["chest"],
        "belt": ["hips"], "belt_knot": ["hips"], "belt_tail": ["hips"],
        "pouch_l": ["hips"], "pouch_r": ["hips"], "pouch_l_flap": ["hips"],
        "satchel": ["hips"], "satchel_flap": ["hips"], "satchel_clasp": ["hips"],
        "strap_main": ["chest"], "strap_back": ["chest"], "strap_second": ["chest"],
        "shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
        "arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
        "arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
        "hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
        "cuff_l": ["forearm_l"], "cuff_r": ["forearm_r"],
        "neck_block": ["neck"], "head_block": ["head"], "nose": ["head"],
        "brow": ["head"], "beard_chin": ["head"], "collar": ["chest"],
        "hat_brim": ["head"], "hat_crown": ["head"], "hat_band": ["head"],
        "ledger_board": ["forearm_l"], "ledger_face": ["forearm_l"],
        "ledger_clasp": ["forearm_l"], "ledger_seal": ["forearm_l"],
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


def pose_arm(arm, arm_l=(0, -0.62, 0), forearm_l=(0, 0.95, 0), arm_r=(0, 0.32, 0), forearm_r=(0, -0.42, 0)):
    # The trader's stance: left arm raised so the ledger board reads at
    # chest height, right arm loose. Applied once so the bind pose IS the
    # character pose (no T-pose artifacts in game).
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for name, rot in (("arm_l", arm_l), ("forearm_l", forearm_l), ("arm_r", arm_r), ("forearm_r", forearm_r)):
        pb = arm.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = rot
    bpy.ops.pose.armature_apply()
    bpy.ops.object.mode_set(mode="OBJECT")


def animate(arm):
    # Two NLA clips -> two glTF animation samplers -> Godot AnimationPlayers.
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    # --- idle: breathe + ledger-hand micro sway (48f) ---
    # Key EVERYTHING in QUATERNION space: the exporter silently DROPS
    # XYZ-euler bone rotation FCurves. key_quat converts euler->quaternion.
    idle = model_export_lib.make_action(arm, "idle")
    idle_keys = (
        ("spine",     [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))]),
        ("chest",     [(1, (0, 0, 0)), (24, (-0.02, 0, 0)), (48, (0, 0, 0))]),
        ("head",      [(1, (0, 0, 0)), (24, (0.035, 0.05, 0)), (48, (0, 0, 0))]),
        ("arm_l",     [(1, (0, -0.62, 0)), (24, (0.05, -0.62, 0)), (48, (0, -0.62, 0))]),
        ("forearm_l", [(1, (0, 0.95, 0)), (24, (-0.05, 0.95, 0)), (48, (0, 0.95, 0))]),
    )
    for name, frames in idle_keys:
        model_export_lib.key_quat(arm, name, frames)
    for t in idle.fcurves:
        for kp in t.keyframe_points:
            kp.interpolation = "SINE"

    # --- walk: 32f cycle on a CLEAN action (no bake pollution) ---
    # Key phases SAMPLE the sine at meaningful points (0, pi/2, pi, 3pi/2,
    # 2pi); phases on zero-crossings would key a flat curve and the legs
    # would never move.
    walk = model_export_lib.make_action(arm, "walk")
    swing = 0.55
    walk_frames = ((1, 0.0), (9, math.pi / 2), (17, math.pi), (25, 3 * math.pi / 2), (32, 2 * math.pi))
    walk_keys = (
        ("thigh_l",  [(f, (swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("thigh_r",  [(f, (-swing * math.sin(p), 0, 0)) for f, p in walk_frames]),
        ("shin_l",   [(f, (max(0.0, -0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("shin_r",   [(f, (max(0.0, 0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in walk_frames]),
        ("arm_l",    [(f, (-0.22 * math.sin(p), -0.62, 0)) for f, p in walk_frames]),
        ("arm_r",    [(f, (0.3 * math.sin(p), 0.32, 0)) for f, p in walk_frames]),
        ("hips",     [(f, (0, 0.04 * math.sin(p), 0)) for f, p in walk_frames]),
    )
    for name, frames in walk_keys:
        model_export_lib.key_quat(arm, name, frames)

    # The exporter writes ONLY the action currently assigned to
    # animation_data.action -- NLA strips are ignored and a cleared action
    # means zero animations. Leave the LAST clip assigned; export_model
    # swaps the active action per clip and merges after.
    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk

    bpy.ops.object.mode_set(mode="OBJECT")


# --- build ---
# Factory reset FIRST: read_factory_settings wipes the scene and with it any
# material created before this line.
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_COAT = mat("m_coat", COL_COAT, rough=0.95)
MAT_COAT_DARK = mat("m_coat_dark", COL_COAT_DARK, rough=0.95)
MAT_ROPE = mat("m_rope", COL_ROPE, rough=0.95)
MAT_LEATHER = mat("m_leather", COL_LEATHER, rough=0.8)
MAT_TROUSER = mat("m_trouser", COL_TROUSER, rough=0.95)
MAT_SKIN = mat("m_skin", COL_SKIN, rough=0.7)
MAT_IRON = mat("m_iron", COL_IRON, rough=0.45, metal=0.8)
MAT_GOLD = mat("m_gold", COL_GOLD, rough=0.3, metal=0.9)
MAT_PARCHMENT = mat("m_parchment", COL_PARCHMENT, rough=0.95)
MAT_SHADOW = mat("m_shadow", COL_SHADOW, rough=0.9)

parts = build_body()
# Round 86: the library's joint seal (shoulders, pelvis, neck, wrists, ankles),
# BY VALUE. Measured before: 11 connected ink islands.
SEAL = nbl.seal_parts(MAT_COAT, MAT_COAT_DARK)
for _seal_part, _seal_bones in SEAL:
    parts.append(_seal_part)
apply_part_transforms(parts)
arm = build_rig()
pose_arm(arm)
assign_weights(parts, arm)
animate(arm)
patch_gltf_exporter_for_blender4()
model_export_lib.export_model(
    RIG, OUT, ["idle", "walk"],
    {"idle": 0.0, "walk": 1.6},  # 48f + 32f @ 30fps, the blacksmith slot layout
    base_out="/tmp/synmergia_models/_merchant_base.glb",
    clip_dir="/tmp/synmergia_models/_merchant_clips",
)

print("GEN_MERCHANT_DONE -> " + OUT)
