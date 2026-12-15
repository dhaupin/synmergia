# Synmergia procedural model generator: the Haven tidewright.
#
# No. 8 of the generated NPC bodies. Old Fenwick builds the shore's fences and
# rebuilt the barque's deck: knee-high boots in tar, a waxed canvas jacket, a
# net over one shoulder and a sawn plank over the other. Until round 49 he
# wore `player_synthetic_male`.
#
# Shared vocabulary: scripts/npc_body_lib.py. Export: scripts/model_export_lib.py.
#
# Usage:
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_tidewright_model.py
#
# Deterministic: no rng; box / cone / cylinder primitives only.

import math
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import npc_body_lib as nbl

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_tidewright_fenwick.glb")
RIG = "rig_tidewright"

# Palette: waxed canvas and tar for the working clothes, sawn pine for the
# trade, one teal tell at the cap band (art-direction sec. 3).
COL_CANVAS = (0.38, 0.33, 0.22, 1.0)
COL_CANVAS_DARK = (0.26, 0.22, 0.15, 1.0)
COL_TAR = (0.11, 0.11, 0.10, 1.0)
COL_PINE = (0.44, 0.32, 0.18, 1.0)
COL_NET = (0.56, 0.49, 0.33, 1.0)
COL_SKIN = (0.54, 0.40, 0.29, 1.0)
COL_IRON = (0.21, 0.22, 0.23, 1.0)
COL_TEAL = (0.24, 0.47, 0.47, 1.0)


def build_body():
	parts = []
	# Tall tarred boots to the knee, then the leg above them.
	parts.append(nbl.box("boot_l", (0.17, 0.26, 0.34), (-0.12, 0.03, 0.17), MAT_TAR))
	parts.append(nbl.box("boot_r", (0.17, 0.26, 0.34), (0.12, 0.03, 0.17), MAT_TAR))
	parts.append(nbl.box("boot_cuff_l", (0.18, 0.20, 0.06), (-0.12, 0.01, 0.35), MAT_CANVAS))
	parts.append(nbl.box("boot_cuff_r", (0.18, 0.20, 0.06), (0.12, 0.01, 0.35), MAT_CANVAS))
	parts.append(nbl.box("leg_l", (0.14, 0.14, 0.26), (-0.12, 0, 0.52), MAT_CANVAS_DARK))
	parts.append(nbl.box("leg_r", (0.14, 0.14, 0.26), (0.12, 0, 0.52), MAT_CANVAS_DARK))

	# Hips, a wide work belt, and the mallet he dresses timber with.
	parts.append(nbl.box("hips_block", (0.34, 0.22, 0.18), (0, 0, 0.70), MAT_CANVAS))
	parts.append(nbl.box("belt", (0.36, 0.24, 0.07), (0, 0, 0.79), MAT_TAR))
	parts.append(nbl.cyl("mallet_handle", 0.015, 0.26, (0.24, -0.07, 0.72),
	                     rot=(0.12, 0, 0), verts=6, material=MAT_PINE))
	parts.append(nbl.box("mallet_head", (0.07, 0.09, 0.14), (0.25, -0.09, 0.58), MAT_IRON))

	# Waxed jacket: torso, two front panels, a chest strap.
	parts.append(nbl.box("torso", (0.36, 0.24, 0.44), (0, 0, 1.02), MAT_CANVAS))
	parts.append(nbl.box("jacket_l", (0.14, 0.02, 0.34), (-0.09, -0.13, 1.00), MAT_CANVAS_DARK))
	parts.append(nbl.box("jacket_r", (0.14, 0.02, 0.34), (0.09, -0.13, 1.00), MAT_CANVAS_DARK))
	parts.append(nbl.box("chest_strap", (0.34, 0.03, 0.05), (0, -0.14, 1.13), MAT_TAR))
	parts.append(nbl.box("jacket_collar", (0.28, 0.20, 0.06), (0, 0, 1.27), MAT_CANVAS_DARK))

	# Shoulders and arms, one forearm wrapped in tarred rag.
	parts.append(nbl.box("shoulder_l", (0.14, 0.17, 0.15), (-0.30, 0, 1.20), MAT_CANVAS))
	parts.append(nbl.box("shoulder_r", (0.14, 0.17, 0.15), (0.30, 0, 1.20), MAT_CANVAS))
	parts.append(nbl.box("arm_upper_l", (0.11, 0.11, 0.26), (-0.32, 0, 1.05), MAT_CANVAS))
	parts.append(nbl.box("arm_upper_r", (0.11, 0.11, 0.26), (0.32, 0, 1.05), MAT_CANVAS))
	parts.append(nbl.box("arm_fore_l", (0.10, 0.10, 0.24), (-0.32, 0, 0.79), MAT_SKIN))
	parts.append(nbl.box("arm_fore_r", (0.10, 0.10, 0.24), (0.32, 0, 0.79), MAT_TAR))
	parts.append(nbl.box("hand_l", (0.09, 0.09, 0.10), (-0.32, 0, 0.62), MAT_SKIN))
	parts.append(nbl.box("hand_r", (0.09, 0.09, 0.10), (0.32, 0, 0.62), MAT_TAR))

	# Neck, head, jaw and the work cap with its one teal band.
	parts.append(nbl.box("neck_col", (0.09, 0.09, 0.10), (0, 0, 1.32), MAT_SKIN))
	parts.append(nbl.box("skull", (0.19, 0.20, 0.21), (0, 0, 1.47), MAT_SKIN))
	parts.append(nbl.box("brow", (0.19, 0.03, 0.03), (0, -0.10, 1.52), MAT_TAR))
	parts.append(nbl.box("jaw", (0.15, 0.12, 0.07), (0, -0.02, 1.38), MAT_SKIN))
	parts.append(nbl.cyl("cap", 0.115, 0.09, (0, 0, 1.60), verts=12, material=MAT_CANVAS_DARK))
	parts.append(nbl.box("cap_brim", (0.24, 0.10, 0.03), (0, -0.14, 1.575), MAT_CANVAS_DARK))
	parts.append(nbl.cyl("cap_band", 0.118, 0.025, (0, 0, 1.565), verts=12, material=MAT_TEAL))

	# The net over the LEFT shoulder: a carried bundle of cord plus three
	# sinkers, which is what reads as "net" at this scale.
	for i, (dy, tilt) in enumerate(((0.04, 0.25), (0.0, 0.0), (-0.04, -0.25))):
		parts.append(nbl.cyl("net_cord_%d" % i, 0.014, 0.44, (-0.34, 0.02 + dy, 1.02),
		                     rot=(0.10, tilt, 0), verts=6, material=MAT_NET))
	parts.append(nbl.cyl("net_band", 0.052, 0.04, (-0.34, 0.02, 1.20),
	                     rot=(0, math.pi / 2, 0), verts=8, material=MAT_TAR))
	for i, (dy, dz) in enumerate(((0.05, 0.80), (0.02, 0.76), (-0.03, 0.79))):
		parts.append(nbl.box("net_sinker_%d" % i, (0.04, 0.04, 0.05),
		                     (-0.34, 0.02 + dy, dz), MAT_IRON))

	# The sawn plank over the RIGHT shoulder, carried flat.
	parts.append(nbl.box("plank", (0.11, 0.05, 1.00), (0.30, 0.10, 1.30), MAT_PINE))
	parts.append(nbl.box("plank_saw_cut", (0.11, 0.05, 0.02), (0.30, 0.10, 1.81), MAT_CANVAS_DARK))
	return parts


def groups():
	g = {
		"boot_l": ["shin_l"], "boot_r": ["shin_r"],
		"boot_cuff_l": ["shin_l"], "boot_cuff_r": ["shin_r"],
		"leg_l": ["thigh_l"], "leg_r": ["thigh_r"],
		"hips_block": ["hips"], "belt": ["hips"],
		"mallet_handle": ["hips"], "mallet_head": ["hips"],
		"torso": ["spine", "chest"], "jacket_l": ["spine"], "jacket_r": ["spine"],
		"chest_strap": ["chest"], "jacket_collar": ["chest"],
		"shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
		"arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
		"arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
		"hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
		"neck_col": ["neck"], "skull": ["head"], "brow": ["head"], "jaw": ["head"],
		"cap": ["head"], "cap_brim": ["head"], "cap_band": ["head"],
		"net_band": ["arm_l"], "plank": ["chest"], "plank_saw_cut": ["chest"],
	}
	for i in range(3):
		g["net_cord_%d" % i] = ["arm_l"]
		g["net_sinker_%d" % i] = ["arm_l"]
	return g


# --- build ---
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_CANVAS = nbl.mat("m_t_canvas", COL_CANVAS, rough=0.98)
MAT_CANVAS_DARK = nbl.mat("m_t_canvas_dark", COL_CANVAS_DARK, rough=0.98)
MAT_TAR = nbl.mat("m_t_tar", COL_TAR, rough=0.9)
MAT_PINE = nbl.mat("m_t_pine", COL_PINE, rough=0.95)
MAT_NET = nbl.mat("m_t_net", COL_NET, rough=0.95)
MAT_SKIN = nbl.mat("m_t_skin", COL_SKIN, rough=0.8)
MAT_IRON = nbl.mat("m_t_iron", COL_IRON, rough=0.5, metal=0.8)
MAT_TEAL = nbl.mat("m_t_teal", COL_TEAL, rough=0.3, emit=0.4)

parts = build_body()
# Round 86: the library's joint seal, by value. Measured before: 13 islands.
SEAL = nbl.seal_parts(MAT_CANVAS, MAT_CANVAS_DARK)
for _seal_part, _seal_bones in SEAL:
	parts.append(_seal_part)
arm = nbl.build_biped(RIG)
# His stance: both shoulders carry, so the spine is square and the head is
# turned to the work, not to the visitor.
nbl.pose(arm, (("spine", (0.04, 0, 0)), ("chest", (0.02, 0.02, 0)),
               ("head", (-0.04, -0.16, 0)),
               ("arm_l", (0.12, -0.22, 0)), ("forearm_l", (0.30, 0, 0)),
               ("arm_r", (0.30, 0.26, 0)), ("forearm_r", (0.35, 0, 0))))
_seal_groups = groups()
for _seal_part, _seal_bones in SEAL:
	_seal_groups[_seal_part.name] = _seal_bones
nbl.attach(parts, arm, _seal_groups)
nbl.animate(arm, swing=0.40, prop_bone="arm_r", prop_rest=(0.30, 0.26, 0))
nbl.export(RIG, OUT)

print("GEN_TIDEWRIGHT_DONE -> " + OUT)
