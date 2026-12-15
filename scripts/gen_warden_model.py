# Synmergia procedural model generator: the Deep Warden.
#
# No. 9 of the generated NPC bodies. The Warden keeps the Root Camp and counts
# the glow tide; until round 49 he wore `player_akkan_male` -- a player body,
# borrowed. A keeper of the deep is heavy in the shoulders, hooded against the
# dark, and carries the one light down there in his own hand.
#
# Shared vocabulary: scripts/npc_body_lib.py. Export: scripts/model_export_lib.py.
#
# Usage:
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_warden_model.py
#
# Deterministic: no rng; box / cone / cylinder primitives only.

import math
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import npc_body_lib as nbl

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_deep_warden.glb")
RIG = "rig_warden"

# Palette: root-black cloth and deep moss, ash-grey iron, and the lantern's
# teal -- the ONE emissive tell in the whole underworld roster.
COL_CLOAK = (0.09, 0.09, 0.10, 1.0)
COL_MOSS = (0.14, 0.20, 0.16, 1.0)
COL_IRON = (0.21, 0.22, 0.23, 1.0)
COL_SKIN = (0.52, 0.45, 0.38, 1.0)
COL_ASH = (0.30, 0.30, 0.29, 1.0)
COL_TEAL = (0.35, 0.72, 0.72, 1.0)


def build_body():
	parts = []
	# Heavy boots and the legs under the cloak.
	parts.append(nbl.box("boot_l", (0.19, 0.26, 0.14), (-0.12, 0.03, 0.07), MAT_CLOAK))
	parts.append(nbl.box("boot_r", (0.19, 0.26, 0.14), (0.12, 0.03, 0.07), MAT_CLOAK))
	parts.append(nbl.box("leg_l", (0.16, 0.16, 0.44), (-0.12, 0, 0.34), MAT_MOSS))
	parts.append(nbl.box("leg_r", (0.16, 0.16, 0.44), (0.12, 0, 0.34), MAT_MOSS))
	parts.append(nbl.box("greave_l", (0.17, 0.17, 0.16), (-0.12, -0.01, 0.22), MAT_IRON))
	parts.append(nbl.box("greave_r", (0.17, 0.17, 0.16), (0.12, -0.01, 0.22), MAT_IRON))

	# The cloak: a wide hem cone, a trim ring, and two open front folds.
	parts.append(nbl.cone("cloak_hem", 0.42, 0.31, 0.70, (0, 0, 0.55), material=MAT_CLOAK))
	parts.append(nbl.cyl("cloak_trim", 0.42, 0.03, (0, 0, 0.21), material=MAT_ASH))
	parts.append(nbl.box("cloak_fold_l", (0.13, 0.03, 0.40), (-0.10, -0.22, 0.62), MAT_MOSS))
	parts.append(nbl.box("cloak_fold_r", (0.13, 0.03, 0.40), (0.10, -0.22, 0.62), MAT_MOSS))

	# Hips, a broad belt, and three glow-tide vials strung on it.
	parts.append(nbl.box("hips_block", (0.38, 0.24, 0.18), (0, 0, 0.74), MAT_MOSS))
	parts.append(nbl.box("belt", (0.42, 0.26, 0.08), (0, 0, 0.81), MAT_CLOAK))
	parts.append(nbl.box("buckle", (0.09, 0.03, 0.09), (0, -0.14, 0.81), MAT_IRON))
	for i, dx in enumerate((-0.12, -0.04, 0.04)):
		parts.append(nbl.cyl("vial_%d" % i, 0.026, 0.10, (dx, -0.15, 0.90),
		                     verts=8, material=MAT_TEAL))

	# The heavier torso: broad chest, iron plate, and a shoulder mantle.
	parts.append(nbl.box("torso", (0.46, 0.28, 0.44), (0, 0, 1.03), MAT_MOSS))
	parts.append(nbl.box("chest_plate", (0.30, 0.03, 0.26), (0, -0.16, 1.06), MAT_IRON))
	parts.append(nbl.box("mantle", (0.46, 0.30, 0.10), (0, 0, 1.24), MAT_CLOAK))
	parts.append(nbl.box("mantle_edge", (0.47, 0.31, 0.03), (0, 0, 1.19), MAT_ASH))

	# Wide shoulders, thick arms, iron pauldrons.
	parts.append(nbl.box("shoulder_l", (0.18, 0.20, 0.16), (-0.31, 0, 1.21), MAT_MOSS))
	parts.append(nbl.box("shoulder_r", (0.18, 0.20, 0.16), (0.31, 0, 1.21), MAT_MOSS))
	parts.append(nbl.box("pauldron_l", (0.17, 0.24, 0.07), (-0.31, 0, 1.31), MAT_IRON))
	parts.append(nbl.box("pauldron_r", (0.17, 0.24, 0.07), (0.31, 0, 1.31), MAT_IRON))
	parts.append(nbl.box("arm_upper_l", (0.13, 0.13, 0.26), (-0.33, 0, 1.05), MAT_MOSS))
	parts.append(nbl.box("arm_upper_r", (0.13, 0.13, 0.26), (0.33, 0, 1.05), MAT_MOSS))
	parts.append(nbl.box("arm_fore_l", (0.12, 0.12, 0.24), (-0.33, 0, 0.78), MAT_SKIN))
	parts.append(nbl.box("arm_fore_r", (0.12, 0.12, 0.24), (0.33, 0, 0.78), MAT_SKIN))
	parts.append(nbl.cyl("bracer_l", 0.072, 0.16, (-0.33, 0, 0.84),
	                     rot=(math.pi / 2, 0, 0), verts=10, material=MAT_IRON))
	parts.append(nbl.cyl("bracer_r", 0.072, 0.16, (0.33, 0, 0.84),
	                     rot=(math.pi / 2, 0, 0), verts=10, material=MAT_IRON))
	parts.append(nbl.box("hand_l", (0.10, 0.10, 0.11), (-0.33, 0, 0.60), MAT_SKIN))
	parts.append(nbl.box("hand_r", (0.10, 0.10, 0.11), (0.33, 0, 0.60), MAT_SKIN))

	# Neck, hooded head: the face is a shadow with two teal eyes.
	parts.append(nbl.box("neck_col", (0.10, 0.10, 0.16), (0, 0, 1.34), MAT_SKIN))
	parts.append(nbl.cone("hood_cape", 0.34, 0.22, 0.24, (0, 0.01, 1.38), material=MAT_CLOAK))
	parts.append(nbl.box("skull", (0.18, 0.19, 0.19), (0, 0, 1.50), MAT_SKIN))
	parts.append(nbl.cone("hood", 0.24, 0.06, 0.32, (0, 0.01, 1.56), material=MAT_CLOAK))
	parts.append(nbl.box("face_shadow", (0.15, 0.02, 0.11), (0, -0.10, 1.51), MAT_CLOAK))
	parts.append(nbl.box("eye_l", (0.025, 0.01, 0.02), (-0.04, -0.111, 1.53), MAT_TEAL))
	parts.append(nbl.box("eye_r", (0.025, 0.01, 0.02), (0.04, -0.111, 1.53), MAT_TEAL))

	# The lantern in the left hand: ring, cap, four posts, glowing core, base.
	parts.append(nbl.cyl("lantern_ring", 0.030, 0.02, (-0.33, -0.06, 0.53),
	                     rot=(0, math.pi / 2, 0), verts=8, material=MAT_IRON))
	parts.append(nbl.box("lantern_top", (0.10, 0.10, 0.02), (-0.33, -0.06, 0.49), MAT_IRON))
	parts.append(nbl.box("lantern_core", (0.06, 0.06, 0.11), (-0.33, -0.06, 0.42), MAT_TEAL))
	parts.append(nbl.box("lantern_base", (0.11, 0.11, 0.03), (-0.33, -0.06, 0.35), MAT_IRON))
	for i, (dx, dy) in enumerate(((-0.045, -0.045), (-0.045, 0.045),
	                              (0.045, -0.045), (0.045, 0.045))):
		parts.append(nbl.box("lantern_post_%d" % i, (0.012, 0.012, 0.13),
		                     (-0.33 + dx, -0.06 + dy, 0.42), MAT_IRON))
	return parts


def groups():
	g = {
		"boot_l": ["shin_l"], "boot_r": ["shin_r"],
		"leg_l": ["thigh_l", "shin_l"], "leg_r": ["thigh_r", "shin_r"],
		"greave_l": ["shin_l"], "greave_r": ["shin_r"],
		"cloak_hem": ["hips", "thigh_l", "thigh_r"], "cloak_trim": ["hips"],
		"cloak_fold_l": ["hips", "thigh_l"], "cloak_fold_r": ["hips", "thigh_r"],
		"hips_block": ["hips"], "belt": ["hips"], "buckle": ["hips"],
		"torso": ["spine", "chest"], "chest_plate": ["chest"],
		"mantle": ["chest"], "mantle_edge": ["chest"],
		"shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
		"pauldron_l": ["arm_l"], "pauldron_r": ["arm_r"],
		"arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
		"arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
		"bracer_l": ["forearm_l"], "bracer_r": ["forearm_r"],
		"hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
		"neck_col": ["neck"], "hood_cape": ["chest", "neck"],
		"skull": ["head"], "hood": ["head"], "face_shadow": ["head"],
		"eye_l": ["head"], "eye_r": ["head"],
	}
	for i in range(3):
		g["vial_%d" % i] = ["hips"]
	g["lantern_ring"] = ["forearm_l"]
	g["lantern_top"] = ["forearm_l"]
	g["lantern_core"] = ["forearm_l"]
	g["lantern_base"] = ["forearm_l"]
	for i in range(4):
		g["lantern_post_%d" % i] = ["forearm_l"]
	return g


# --- build ---
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_CLOAK = nbl.mat("m_w_cloak", COL_CLOAK, rough=0.95)
MAT_MOSS = nbl.mat("m_w_moss", COL_MOSS, rough=0.95)
MAT_IRON = nbl.mat("m_w_iron", COL_IRON, rough=0.45, metal=0.8)
MAT_SKIN = nbl.mat("m_w_skin", COL_SKIN, rough=0.8)
MAT_ASH = nbl.mat("m_w_ash", COL_ASH, rough=0.9)
MAT_TEAL = nbl.mat("m_w_teal", COL_TEAL, rough=0.2, emit=1.2)

parts = build_body()
# Round 86: the library's joint seal, by value. Measured before: 4 islands.
SEAL = nbl.seal_parts(MAT_MOSS, MAT_CLOAK)
for _seal_part, _seal_bones in SEAL:
	parts.append(_seal_part)
arm = nbl.build_biped(RIG)
# His stance: squared, chin down, the lantern arm held away from the cloak so
# the light is not smothered. A keeper does not lean on anything.
nbl.pose(arm, (("spine", (0.03, 0, 0)), ("chest", (-0.02, 0, 0)),
               ("head", (0.06, 0, 0)),
               ("arm_l", (0.18, -0.26, 0)), ("forearm_l", (0.22, 0, 0)),
               ("arm_r", (0.04, 0.18, 0))))
_seal_groups = groups()
for _seal_part, _seal_bones in SEAL:
	_seal_groups[_seal_part.name] = _seal_bones
nbl.attach(parts, arm, _seal_groups)
nbl.animate(arm, swing=0.30, prop_bone="arm_l", prop_rest=(0.18, -0.26, 0))
nbl.export(RIG, OUT)

print("GEN_WARDEN_DONE -> " + OUT)
