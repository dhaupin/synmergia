# Synmergia procedural model generator: the Sundered ferryman.
#
# No. 7 of the generated NPC bodies. Old Brack kept the strait's crossing
# alive; until round 49 he wore `player_human_male`, which is the hero's own
# body. A ferryman is a silhouette before he is a name: low brim, tarred coat
# to the knee, an oar over the shoulder taller than he is.
#
# Shared vocabulary: scripts/npc_body_lib.py. Export: scripts/model_export_lib.py.
#
# Usage:
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_ferryman_model.py
#
# Deterministic: no rng; box / cone / cylinder primitives only.

import math
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import npc_body_lib as nbl

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs", "npc_ferryman_sundered.glb")
RIG = "rig_ferryman"

# Palette: tar and wet wool for the coat, grey rope, one teal tell that the
# crossing is a dormant-tech crossing (art-direction sec. 3).
COL_TAR = (0.10, 0.11, 0.13, 1.0)
COL_WOOL = (0.27, 0.27, 0.26, 1.0)
COL_LEATHER = (0.16, 0.12, 0.09, 1.0)
COL_SKIN = (0.50, 0.36, 0.25, 1.0)
COL_BEARD = (0.63, 0.61, 0.56, 1.0)
COL_OAR = (0.26, 0.19, 0.11, 1.0)
COL_ROPE = (0.42, 0.35, 0.21, 1.0)
COL_TEAL = (0.24, 0.47, 0.47, 1.0)


def build_body():
	parts = []
	# Tarred boots and the legs inside the coat.
	parts.append(nbl.box("boot_l", (0.16, 0.24, 0.20), (-0.12, 0.03, 0.10), MAT_LEATHER))
	parts.append(nbl.box("boot_r", (0.16, 0.24, 0.20), (0.12, 0.03, 0.10), MAT_LEATHER))
	parts.append(nbl.box("leg_l", (0.13, 0.13, 0.32), (-0.12, 0, 0.34), MAT_WOOL))
	parts.append(nbl.box("leg_r", (0.13, 0.13, 0.32), (0.12, 0, 0.34), MAT_WOOL))
	# Round 88: HIS joints, measured. The library's shared fillers sit at the
	# shared rig's heights, not his, so lifting them here closed nothing (the
	# shoulder root landed at z 1.185, 5 mm under his shoulder box's bottom,
	# and the ankle ring at z 0.09..0.18, inside his 0.20 m boot). Two gaps
	# were left, both measured on the drawn body:
	#   * a boot tops out at z 0.20 while the coat trim starts at z 0.245,
	#     so 23 mm of air stood between them -- one collar per foot;
	#   * baking the stance (arm_l 0.10, -0.10) swings the upper arm 19 mm out
	#     of its shoulder box, because the two rotate about different centres
	#     -- one chest-bound mantle per side, so a swinging arm stays inside.
	parts.append(nbl.box("ankle_seal_l", (0.18, 0.26, 0.26), (-0.12, 0.03, 0.21), MAT_LEATHER))
	parts.append(nbl.box("ankle_seal_r", (0.18, 0.26, 0.26), (0.12, 0.03, 0.21), MAT_LEATHER))
	parts.append(nbl.box("shoulder_seal_l", (0.18, 0.15, 0.20), (-0.29, 0, 1.13), MAT_TAR))
	parts.append(nbl.box("shoulder_seal_r", (0.18, 0.15, 0.20), (0.29, 0, 1.13), MAT_TAR))
	# Round 88, measured on the DRAWN silhouette: the oar aside, the picture
	# split into three ink islands -- the body, the head, and the left
	# shoulder. Two real gaps, both this body's own:
	#   * the torso's drawn box ends at x 0.090 while the shoulder box starts
	#     at 0.265, so each shoulder stood 175 mm off the chest with nothing
	#     under it -- one bridge per side, chest-bound, overlapping the torso
	#     edge and reaching into the shoulder box;
	#   * the coat collar tops out at z 1.285 and the skull starts at 1.417,
	#     and the neck box between them is 23 mm wide, so the head drew as a
	#     separate piece above the coat -- a neck column wide enough to meet
	#     both faces.
	parts.append(nbl.box("arm_seal_l", (0.42, 0.13, 0.18), (-0.19, 0, 1.15), MAT_WOOL))
	parts.append(nbl.box("arm_seal_r", (0.42, 0.13, 0.18), (0.19, 0, 1.15), MAT_WOOL))
	parts.append(nbl.box("neck_seal", (0.16, 0.16, 0.34), (0, 0, 1.335), MAT_SKIN))

	# The coat: a wide hem cone, a skirt split at the front, and a collar.
	parts.append(nbl.cone("coat_hem", 0.33, 0.24, 0.62, (0, 0, 0.56), material=MAT_TAR))
	parts.append(nbl.cyl("coat_trim", 0.33, 0.03, (0, 0, 0.26), material=MAT_LEATHER))
	parts.append(nbl.box("coat_split_l", (0.11, 0.03, 0.36), (-0.08, -0.20, 0.48), MAT_WOOL))
	parts.append(nbl.box("coat_split_r", (0.11, 0.03, 0.36), (0.08, -0.20, 0.48), MAT_WOOL))

	# Hips under the coat, a rope belt, and the coil he pays the crew from.
	parts.append(nbl.box("hips_block", (0.32, 0.22, 0.16), (0, 0, 0.80), MAT_WOOL))
	parts.append(nbl.cyl("belt_rope", 0.185, 0.09, (0, 0, 0.86), rot=(math.pi / 2, 0, 0),
	                     verts=12, material=MAT_ROPE))
	parts.append(nbl.cyl("purser_coil", 0.07, 0.06, (-0.17, -0.12, 0.80),
	                     rot=(math.pi / 2, 0, 0), verts=10, material=MAT_ROPE))
	parts.append(nbl.box("purser_tag", (0.05, 0.02, 0.06), (-0.17, -0.16, 0.72), MAT_OAR))

	# Torso and the open lapels of the coat.
	parts.append(nbl.box("torso", (0.36, 0.24, 0.42), (0, 0, 1.02), MAT_WOOL))
	parts.append(nbl.box("lapel_l", (0.13, 0.02, 0.36), (-0.09, -0.13, 1.02), MAT_TAR))
	parts.append(nbl.box("lapel_r", (0.13, 0.02, 0.36), (0.09, -0.13, 1.02), MAT_TAR))
	parts.append(nbl.box("coat_collar", (0.30, 0.20, 0.06), (0, 0, 1.27), MAT_TAR))
	parts.append(nbl.box("cross_strap", (0.34, 0.02, 0.05), (0, -0.14, 0.94), MAT_LEATHER))

	# Shoulders and arms: one coat sleeve, one bare forearm (the oar arm).
	parts.append(nbl.box("shoulder_l", (0.14, 0.17, 0.15), (-0.30, 0, 1.19), MAT_TAR))
	parts.append(nbl.box("shoulder_r", (0.14, 0.17, 0.15), (0.30, 0, 1.19), MAT_TAR))
	parts.append(nbl.box("arm_upper_l", (0.11, 0.11, 0.26), (-0.32, 0, 1.04), MAT_TAR))
	parts.append(nbl.box("arm_upper_r", (0.11, 0.11, 0.26), (0.32, 0, 1.04), MAT_TAR))
	parts.append(nbl.box("arm_fore_l", (0.10, 0.10, 0.24), (-0.32, 0, 0.79), MAT_SKIN))
	parts.append(nbl.box("arm_fore_r", (0.10, 0.10, 0.24), (0.32, 0, 0.79), MAT_SKIN))
	parts.append(nbl.box("hand_l", (0.09, 0.09, 0.10), (-0.32, 0, 0.62), MAT_SKIN))
	parts.append(nbl.box("hand_r", (0.09, 0.09, 0.10), (0.32, 0, 0.62), MAT_SKIN))

	# Neck, weathered head, grey beard, and the low-brimmed hat.
	parts.append(nbl.box("neck_col", (0.09, 0.09, 0.10), (0, 0, 1.32), MAT_SKIN))
	parts.append(nbl.box("skull", (0.19, 0.20, 0.21), (0, 0, 1.47), MAT_SKIN))
	parts.append(nbl.box("brow", (0.19, 0.03, 0.03), (0, -0.10, 1.52), MAT_TAR))
	parts.append(nbl.cone("beard", 0.06, 0.10, 0.18, (0, -0.09, 1.34), verts=8, material=MAT_BEARD))
	parts.append(nbl.cyl("hat_brim", 0.21, 0.03, (0, 0, 1.585), verts=14, material=MAT_LEATHER))
	parts.append(nbl.cone("hat_crown", 0.135, 0.11, 0.15, (0, 0, 1.66), verts=12, material=MAT_TAR))
	parts.append(nbl.cyl("hat_band", 0.14, 0.04, (0, 0, 1.60), verts=12, material=MAT_ROPE))

	# The oar: shaft, collar and blade, planted and carried upright.
	# Round 88: the shaft stood at x 0.37 while the grip hand's own drawn box
	# ends at x 0.343, so with the stance baked the oar drew as a SEPARATE
	# stick beside him (measured: 3 ink islands, the oar bar and its collar
	# apart from a 1-island body). Brought in 25 mm, the shaft crosses the
	# hand, which is what holding an oar looks like.
	parts.append(nbl.cyl("oar_shaft", 0.025, 2.10, (0.345, -0.02, 0.86),
	                     rot=(0, 0.03, 0), verts=8, material=MAT_OAR))
	parts.append(nbl.cyl("oar_collar", 0.033, 0.06, (0.345, -0.02, 1.72),
	                     verts=8, material=MAT_LEATHER))
	parts.append(nbl.box("oar_blade", (0.05, 0.16, 0.34), (0.355, -0.02, 2.00), MAT_OAR))
	parts.append(nbl.cyl("oar_grip", 0.030, 0.18, (0.345, -0.02, 0.70),
	                     verts=8, material=MAT_ROPE))
	parts.append(nbl.box("oar_glow", (0.03, 0.03, 0.05), (0.335, -0.06, 0.80), MAT_TEAL))
	return parts


def groups():
	return {
		"boot_l": ["shin_l"], "boot_r": ["shin_r"],
		"ankle_seal_l": ["shin_l"], "ankle_seal_r": ["shin_r"],
		"shoulder_seal_l": ["chest"], "shoulder_seal_r": ["chest"],
		"arm_seal_l": ["chest"], "arm_seal_r": ["chest"],
		"neck_seal": ["neck", "chest"],
		"leg_l": ["thigh_l", "shin_l"], "leg_r": ["thigh_r", "shin_r"],
		"coat_hem": ["hips", "thigh_l", "thigh_r"], "coat_trim": ["hips"],
		"coat_split_l": ["hips", "thigh_l"], "coat_split_r": ["hips", "thigh_r"],
		"hips_block": ["hips"], "belt_rope": ["hips"], "purser_coil": ["hips"],
		"purser_tag": ["hips"],
		"torso": ["spine", "chest"], "lapel_l": ["spine", "chest"],
		"lapel_r": ["spine", "chest"], "coat_collar": ["chest"],
		"cross_strap": ["spine"],
		"shoulder_l": ["arm_l"], "shoulder_r": ["arm_r"],
		"arm_upper_l": ["arm_l"], "arm_upper_r": ["arm_r"],
		"arm_fore_l": ["forearm_l"], "arm_fore_r": ["forearm_r"],
		"hand_l": ["forearm_l"], "hand_r": ["forearm_r"],
		"neck_col": ["neck"], "skull": ["head"], "brow": ["head"], "beard": ["head"],
		"hat_brim": ["head"], "hat_crown": ["head"], "hat_band": ["head"],
		"oar_shaft": ["forearm_r"], "oar_collar": ["forearm_r"],
		"oar_blade": ["forearm_r"], "oar_grip": ["forearm_r"],
		"oar_glow": ["forearm_r"],
	}


# --- build ---
bpy.ops.wm.read_factory_settings(use_empty=True)

MAT_TAR = nbl.mat("m_f_tar", COL_TAR, rough=0.92)
MAT_WOOL = nbl.mat("m_f_wool", COL_WOOL, rough=0.98)
MAT_LEATHER = nbl.mat("m_f_leather", COL_LEATHER, rough=0.85)
MAT_SKIN = nbl.mat("m_f_skin", COL_SKIN, rough=0.8)
MAT_BEARD = nbl.mat("m_f_beard", COL_BEARD, rough=0.95)
MAT_OAR = nbl.mat("m_f_oar", COL_OAR, rough=0.95)
MAT_ROPE = nbl.mat("m_f_rope", COL_ROPE, rough=0.95)
MAT_TEAL = nbl.mat("m_f_teal", COL_TEAL, rough=0.3, emit=0.4)

parts = build_body()
arm = nbl.build_biped(RIG)
# His stance: the oar hand grips at chest height, the free shoulder drops --
# a man who has rowed for forty years stands crooked.
nbl.pose(arm, (("spine", (0.06, 0, 0.03)), ("head", (-0.05, 0.08, 0)),
               ("arm_l", (0.10, -0.10, 0)),
               ("arm_r", (0.35, 0.20, 0)), ("forearm_r", (0.55, 0, 0))))
nbl.attach(parts, arm, groups())
nbl.animate(arm, swing=0.36, prop_bone="arm_r", prop_rest=(0.35, 0.20, 0))
nbl.export(RIG, OUT)

print("GEN_FERRYMAN_DONE -> " + OUT)
