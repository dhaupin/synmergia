# Synmergia procedural model generator: village herbalist.
#
# No. 6 of the generated NPC bodies. Until round 49 she wore
# `player_synthetic_female` -- an entire species body lent to an apothecary,
# so the plaza had one silhouette with different cloth. This body is the
# apothecary: apron over a linen shift, a satchel on the hip, and a bundle of
# stems gathered in her left hand.
#
# Shared vocabulary: scripts/npc_body_lib.py (one 14-bone biped, one part
# helper set, one idle+walk pair). Export: scripts/model_export_lib.py.
#
# Usage (Blender 4.3.2, rootless X/GL deps staged by stage_blender_deps.sh):
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_herbalist_model.py
#
# Deterministic: no rng; box / cone / cylinder primitives only.

import math
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import npc_body_lib as nbl

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_herbalist_village.glb")
RIG = "rig_herbalist"

# Palette (art-direction sec. 3): linen and leaf carry the body, ONE clay
# tablet speaks of record-keeping, ONE teal band of dormant tech.
COL_LINEN = (0.60, 0.58, 0.47, 1.0)
COL_LINEN_DARK = (0.41, 0.39, 0.31, 1.0)
COL_LEAF = (0.22, 0.34, 0.18, 1.0)
COL_LEATHER = (0.24, 0.16, 0.10, 1.0)
COL_SKIN = (0.58, 0.42, 0.30, 1.0)
COL_HAIR = (0.29, 0.21, 0.13, 1.0)
COL_STEM = (0.40, 0.35, 0.14, 1.0)
COL_CLAY = (0.45, 0.36, 0.26, 1.0)
COL_TEAL = (0.24, 0.47, 0.47, 1.0)


def build_body():
	parts = []
	# Boots, legs, and the working thigh line.
	parts.append(nbl.box("boot_l", (0.15, 0.22, 0.12), (-0.12, 0.03, 0.06), MAT_LEATHER))
	parts.append(nbl.box("boot_r", (0.15, 0.22, 0.12), (0.12, 0.03, 0.06), MAT_LEATHER))
	parts.append(nbl.box("leg_l", (0.13, 0.13, 0.44), (-0.12, 0, 0.34), MAT_LINEN_DARK))
	parts.append(nbl.box("leg_r", (0.13, 0.13, 0.44), (0.12, 0, 0.34), MAT_LINEN_DARK))
	# Named thigh_block_*, never thigh_l: a mesh part whose name equals a BONE
	# name makes the importer rename the BONE, and the walk clip then keys a
	# bone that no longer exists (measured round 49: 12 of 14 bones found).
	parts.append(nbl.box("thigh_block_l", (0.14, 0.14, 0.18), (-0.12, 0, 0.55), MAT_LINEN))
	parts.append(nbl.box("thigh_block_r", (0.14, 0.14, 0.18), (0.12, 0, 0.55), MAT_LINEN))

	# The skirt and the apron over it.
	parts.append(nbl.cone("skirt", 0.30, 0.23, 0.46, (0, 0, 0.52), material=MAT_LINEN_DARK))
	parts.append(nbl.cyl("skirt_hem", 0.30, 0.03, (0, 0, 0.30), material=MAT_LINEN))
	parts.append(nbl.box("apron", (0.30, 0.03, 0.52), (0, -0.14, 0.60), MAT_LINEN))
	parts.append(nbl.box("apron_pocket", (0.13, 0.02, 0.10), (-0.06, -0.155, 0.44), MAT_LINEN_DARK))
	parts.append(nbl.box("apron_stain", (0.10, 0.01, 0.08), (0.07, -0.157, 0.70), MAT_LEAF))

	# Hips, belt, and the satchel she carries her trade in.
	parts.append(nbl.box("hips_block", (0.32, 0.22, 0.18), (0, 0, 0.70), MAT_LINEN_DARK))
	parts.append(nbl.box("belt", (0.34, 0.24, 0.06), (0, 0, 0.77), MAT_LEATHER))
	parts.append(nbl.box("satchel", (0.16, 0.11, 0.16), (0.22, -0.05, 0.80), MAT_LEATHER))
	parts.append(nbl.box("satchel_flap", (0.17, 0.12, 0.04), (0.22, -0.05, 0.87), MAT_LEATHER))
	parts.append(nbl.box("satchel_strap", (0.03, 0.02, 0.40), (-0.09, -0.12, 1.03), MAT_LEATHER))

	# Torso, collar, and the clay tally tablet at the belt (a keeper of counts).
	parts.append(nbl.box("torso", (0.34, 0.23, 0.40), (0, 0, 1.02), MAT_LINEN))
	parts.append(nbl.box("collar", (0.24, 0.20, 0.05), (0, 0, 1.25), MAT_LINEN_DARK))
	parts.append(nbl.box("tablet", (0.09, 0.02, 0.12), (-0.16, -0.12, 0.86), MAT_CLAY))

	# Shoulders and arms, sleeves rolled to the elbow.
	parts.append(nbl.box("shoulder_l", (0.13, 0.16, 0.14), (-0.29, 0, 1.19), MAT_LINEN))
	parts.append(nbl.box("shoulder_r", (0.13, 0.16, 0.14), (0.29, 0, 1.19), MAT_LINEN))
	parts.append(nbl.box("arm_upper_l", (0.10, 0.10, 0.26), (-0.31, 0, 1.04), MAT_LINEN))
	parts.append(nbl.box("arm_upper_r", (0.10, 0.10, 0.26), (0.31, 0, 1.04), MAT_LINEN))
	parts.append(nbl.box("sleeve_cuff_l", (0.11, 0.11, 0.04), (-0.31, 0, 0.92), MAT_LINEN_DARK))
	parts.append(nbl.box("sleeve_cuff_r", (0.11, 0.11, 0.04), (0.31, 0, 0.92), MAT_LINEN_DARK))
	parts.append(nbl.box("arm_fore_l", (0.09, 0.09, 0.22), (-0.31, 0, 0.80), MAT_SKIN))
	parts.append(nbl.box("arm_fore_r", (0.09, 0.09, 0.22), (0.31, 0, 0.80), MAT_SKIN))
	parts.append(nbl.box("hand_l", (0.08, 0.09, 0.10), (-0.31, 0, 0.64), MAT_SKIN))
	parts.append(nbl.box("hand_r", (0.08, 0.09, 0.10), (0.31, 0, 0.64), MAT_SKIN))

	# Neck, head, brow, and a tied bundle of hair.
	parts.append(nbl.box("neck_col", (0.09, 0.09, 0.10), (0, 0, 1.32), MAT_SKIN))
	parts.append(nbl.box("skull", (0.19, 0.20, 0.21), (0, 0, 1.48), MAT_SKIN))
	parts.append(nbl.box("brow", (0.19, 0.03, 0.03), (0, -0.10, 1.52), MAT_HAIR))
	parts.append(nbl.box("jaw", (0.15, 0.13, 0.07), (0, -0.02, 1.39), MAT_SKIN))
	parts.append(nbl.box("hair_cap", (0.21, 0.22, 0.07), (0, 0.01, 1.60), MAT_HAIR))
	parts.append(nbl.box("hair_bun", (0.09, 0.09, 0.08), (0, 0.12, 1.60), MAT_HAIR))
	parts.append(nbl.box("headscarf", (0.22, 0.23, 0.03), (0, 0.01, 1.635), MAT_TEAL))

	# The gathered bundle: three stems, five leaves, one binding. Held in the
	# LEFT hand, so the satchel hand stays free.
	for i, (dx, dz, tilt) in enumerate(((-0.03, 0.80, 0.10), (0.0, 0.82, 0.0), (0.03, 0.80, -0.10))):
		parts.append(nbl.cyl("stem_%d" % i, 0.012, 0.36, (-0.31 + dx, -0.04, dz),
		                     rot=(0.06, tilt, 0), verts=6, material=MAT_STEM))
	for i, (dx, dz) in enumerate(((-0.05, 0.96), (-0.02, 1.00), (0.02, 0.99), (0.05, 0.95), (0.0, 1.03))):
		parts.append(nbl.cone("leaf_%d" % i, 0.035, 0.0, 0.10, (-0.31 + dx, -0.05, dz),
		                      rot=(0.4, 0, 0.6), verts=6, material=MAT_LEAF))
	parts.append(nbl.cyl("bundle_tie", 0.028, 0.03, (-0.31, -0.04, 0.84),
	                     verts=8, material=MAT_LEATHER))
	return parts


def groups():
	g = {
		"boot_l": ["shin_l"], "boot_r": ["shin_r"],
		"leg_l": ["thigh_l", "shin_l"], "leg_r": ["thigh_r", "shin_r"],
		"thigh_block_l": ["thigh_l"], "thigh_block_r": ["thigh_r"],
		"skirt": ["hips", "thigh_l", "thigh_r"], "skirt_hem": ["hips"],
		"apron": ["hips", "spine"], "apron_pocket": ["hips"], "apron_stain": ["hips"],
		"hips_block": ["hips"], "belt": ["hips"], "satchel": ["hips"],
		"satchel_flap": ["hips"], "satchel_strap": ["spine", "chest"],
		"torso": ["spine", "chest"], "collar": ["chest"], "tablet": ["hips"],
		"shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
		"arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
		"sleeve_cuff_l": ["forearm_l"], "sleeve_cuff_r": ["forearm_r"],
		"arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
		"hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
		"neck_col": ["neck"], "skull": ["head"], "brow": ["head"], "jaw": ["head"],
		"hair_cap": ["head"], "hair_bun": ["head"], "headscarf": ["head"],
	}
	for i in range(3):
		g["stem_%d" % i] = ["forearm_l"]
	for i in range(5):
		g["leaf_%d" % i] = ["forearm_l"]
	g["bundle_tie"] = ["forearm_l"]
	return g


# --- build ---
# Factory reset FIRST: it wipes the scene and every material made before it.
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_LINEN = nbl.mat("m_h_linen", COL_LINEN, rough=0.95)
MAT_LINEN_DARK = nbl.mat("m_h_linen_dark", COL_LINEN_DARK, rough=0.95)
MAT_LEAF = nbl.mat("m_h_leaf", COL_LEAF, rough=0.95)
MAT_LEATHER = nbl.mat("m_h_leather", COL_LEATHER, rough=0.9)
MAT_SKIN = nbl.mat("m_h_skin", COL_SKIN, rough=0.75)
MAT_HAIR = nbl.mat("m_h_hair", COL_HAIR, rough=0.9)
MAT_STEM = nbl.mat("m_h_stem", COL_STEM, rough=0.9)
MAT_CLAY = nbl.mat("m_h_clay", COL_CLAY, rough=0.9)
MAT_TEAL = nbl.mat("m_h_teal", COL_TEAL, rough=0.3, emit=0.4)

parts = build_body()
# Round 86: the library's joint seal (shoulders, pelvis, neck, wrists, ankles),
# BY VALUE, so this older body closes the same gaps the newer ones do.
# Measured before: 12 connected ink islands.
SEAL = nbl.seal_parts(MAT_LINEN, MAT_LINEN_DARK)
for _seal_part, _seal_bones in SEAL:
	parts.append(_seal_part)
arm = nbl.build_biped(RIG)
# Her stance: a small forward lean over the bundle, head tipped to read it.
nbl.pose(arm, (("spine", (0.08, 0, 0)), ("chest", (0.05, 0, 0)),
               ("head", (-0.14, 0.10, 0)),
               ("arm_l", (0.25, -0.20, 0)), ("forearm_l", (0.45, 0, 0)),
               ("arm_r", (0.05, 0.12, 0))))
_seal_groups = groups()
for _seal_part, _seal_bones in SEAL:
	_seal_groups[_seal_part.name] = _seal_bones
nbl.attach(parts, arm, _seal_groups)
nbl.animate(arm, swing=0.40, prop_bone="arm_l", prop_rest=(0.25, -0.20, 0))
nbl.export(RIG, OUT)

print("GEN_HERBALIST_DONE -> " + OUT)
