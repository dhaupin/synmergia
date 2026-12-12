# Synmergia procedural model generator: the four trade bodies.
#
# No. 15-18 of the generated NPC bodies. Round 83 gave five capitol townsfolk
# their own body and left four NPCs on a PLAYER species body:
# `npc_black_market_fixer` (akkan male), `npc_banker_village` (synthetic male),
# `npc_jeweler_haven` and `npc_salvor_wreck` (human female, the same silhouette
# for two different people). This generator makes all four their own body.
#
# WHY ONE FILE FOR FOUR BODIES. The same reason as gen_capital_npc_models.py:
# these four differ only in cloth, prop and stance, so the parts, the palette
# and the group map live in ONE PROFILES table. A new body is a row, not a file.
#
# Shared vocabulary: scripts/npc_body_lib.py (one 14-bone biped, one part helper
# set, one idle+walk pair). Export: scripts/model_export_lib.py.
#
# Usage (Blender 4.3.2, rootless X/GL deps staged by stage_blender_deps.sh):
#   sh scripts/stage_blender_deps.sh
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_trade_npc_models.py
#
# Deterministic: no rng; box / cone / cylinder primitives only.
#
# NAME TRAP (paid for in round 49): a mesh part whose name equals a BONE name
# makes the importer rename the BONE, and the walk clip then keys a bone that no
# longer exists. Thigh and hip parts are therefore `*_block`, never `thigh_l`.

import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import npc_body_lib as nbl

OUT_DIR = os.path.join(_REPO_ROOT, "game", "data", "models", "npcs")


# --- palette (art-direction sec. 3) -----------------------------------------
# Cloth carries the body, ONE warm neutral speaks of trade, ONE teal band of
# dormant tech. No body uses more than three cloth tones.
COL_SKIN_L = (0.58, 0.42, 0.30, 1.0)
COL_SKIN_D = (0.42, 0.29, 0.20, 1.0)
COL_HAIR_D = (0.20, 0.15, 0.11, 1.0)
COL_HAIR_G = (0.52, 0.50, 0.46, 1.0)
COL_HAIR_R = (0.44, 0.26, 0.14, 1.0)
COL_LEATHER = (0.24, 0.16, 0.10, 1.0)
COL_LEATHER_L = (0.38, 0.27, 0.16, 1.0)
COL_STEEL = (0.42, 0.44, 0.46, 1.0)
COL_TEAL = (0.24, 0.47, 0.47, 1.0)
COL_LINEN = (0.60, 0.58, 0.47, 1.0)
COL_PARCHMENT = (0.72, 0.67, 0.52, 1.0)
COL_WOOL = (0.30, 0.32, 0.36, 1.0)
COL_WOOL_D = (0.20, 0.22, 0.26, 1.0)
COL_UNDER = (0.22, 0.20, 0.19, 1.0)
COL_UNDER_D = (0.14, 0.13, 0.13, 1.0)
COL_ROBE = (0.36, 0.24, 0.26, 1.0)
COL_ROBE_D = (0.24, 0.16, 0.18, 1.0)
COL_OLIVE = (0.34, 0.34, 0.22, 1.0)
COL_OLIVE_D = (0.22, 0.22, 0.14, 1.0)
COL_PEARL = (0.74, 0.74, 0.70, 1.0)
COL_DYED = (0.30, 0.26, 0.40, 1.0)
COL_HOOD = (0.16, 0.17, 0.20, 1.0)
COL_BRASS = (0.52, 0.40, 0.18, 1.0)
COL_BRASS_D = (0.34, 0.26, 0.10, 1.0)
COL_OIL = (0.26, 0.28, 0.24, 1.0)
COL_ROPE = (0.46, 0.40, 0.30, 1.0)


class Body:
	"""Parts and their bone groups, so a part can never be added without a bind."""

	def __init__(self, mats):
		self.parts = []
		self.groups = {}
		self.m = mats

	def add(self, obj, bones):
		if obj.name in self.groups:
			raise AssertionError("duplicate part name: " + obj.name)
		self.parts.append(obj)
		self.groups[obj.name] = bones
		return obj


def base_body(b, spec):
	"""The shared townsfolk shape: boots, legs, hips, torso, arms, head.

	spec keys: cloth, cloth_dark, trim, leather, hair, skin, trousers (bool),
	skirt (bool), apron (bool).
	"""
	m = b.m
	# Feet and legs.
	b.add(nbl.box("boot_l", (0.15, 0.22, 0.12), (-0.12, 0.03, 0.06), m["leather"]), ["shin_l"])
	b.add(nbl.box("boot_r", (0.15, 0.22, 0.12), (0.12, 0.03, 0.06), m["leather"]), ["shin_r"])
	b.add(nbl.box("leg_l", (0.13, 0.13, 0.44), (-0.12, 0, 0.34), m["cloth_dark"]), ["thigh_l", "shin_l"])
	b.add(nbl.box("leg_r", (0.13, 0.13, 0.44), (0.12, 0, 0.34), m["cloth_dark"]), ["thigh_r", "shin_r"])
	b.add(nbl.box("thigh_block_l", (0.14, 0.14, 0.18), (-0.12, 0, 0.55), m["cloth"]), ["thigh_l"])
	b.add(nbl.box("thigh_block_r", (0.14, 0.14, 0.18), (0.12, 0, 0.55), m["cloth"]), ["thigh_r"])
	if spec.get("skirt"):
		b.add(nbl.cone("skirt", 0.30, 0.23, 0.46, (0, 0, 0.52), material=m["cloth_dark"]),
			["hips", "thigh_l", "thigh_r"])
		b.add(nbl.cyl("skirt_hem", 0.30, 0.03, (0, 0, 0.30), material=m["cloth"]), ["hips"])
	# Hips and belt.
	b.add(nbl.box("hips_block", (0.32, 0.22, 0.18), (0, 0, 0.70), m["cloth_dark"]), ["hips"])
	b.add(nbl.box("belt", (0.34, 0.24, 0.06), (0, 0, 0.77), m["leather"]), ["hips"])
	# Torso and collar.
	b.add(nbl.box("torso", (0.34, 0.23, 0.40), (0, 0, 1.02), m["cloth"]), ["spine", "chest"])
	b.add(nbl.box("collar", (0.24, 0.20, 0.05), (0, 0, 1.25), m["cloth_dark"]), ["chest"])
	# Shoulders and arms.
	b.add(nbl.box("shoulder_l", (0.13, 0.16, 0.14), (-0.29, 0, 1.19), m["cloth"]), ["arm_l"])
	b.add(nbl.box("shoulder_r", (0.13, 0.16, 0.14), (0.29, 0, 1.19), m["cloth"]), ["arm_r"])
	b.add(nbl.box("arm_upper_l", (0.10, 0.10, 0.26), (-0.31, 0, 1.04), m["cloth"]), ["arm_l"])
	b.add(nbl.box("arm_upper_r", (0.10, 0.10, 0.26), (0.31, 0, 1.04), m["cloth"]), ["arm_r"])
	b.add(nbl.box("sleeve_cuff_l", (0.11, 0.11, 0.04), (-0.31, 0, 0.92), m["cloth_dark"]), ["forearm_l"])
	b.add(nbl.box("sleeve_cuff_r", (0.11, 0.11, 0.04), (0.31, 0, 0.92), m["cloth_dark"]), ["forearm_r"])
	b.add(nbl.box("arm_fore_l", (0.09, 0.09, 0.22), (-0.31, 0, 0.80), m["skin"]), ["forearm_l"])
	b.add(nbl.box("arm_fore_r", (0.09, 0.09, 0.22), (0.31, 0, 0.80), m["skin"]), ["forearm_r"])
	b.add(nbl.box("hand_l", (0.08, 0.09, 0.10), (-0.31, 0, 0.64), m["skin"]), ["forearm_l"])
	b.add(nbl.box("hand_r", (0.08, 0.09, 0.10), (0.31, 0, 0.64), m["skin"]), ["forearm_r"])
	# Neck and head.
	b.add(nbl.box("neck_col", (0.09, 0.09, 0.10), (0, 0, 1.32), m["skin"]), ["neck"])
	b.add(nbl.box("skull", (0.19, 0.20, 0.21), (0, 0, 1.48), m["skin"]), ["head"])
	b.add(nbl.box("brow", (0.19, 0.03, 0.03), (0, -0.10, 1.52), m["hair"]), ["head"])
	b.add(nbl.box("jaw", (0.15, 0.13, 0.07), (0, -0.02, 1.39), m["skin"]), ["head"])
	b.add(nbl.box("hair_cap", (0.21, 0.22, 0.07), (0, 0.01, 1.60), m["hair"]), ["head"])
	if spec.get("apron"):
		b.add(nbl.box("apron", (0.30, 0.03, 0.52), (0, -0.14, 0.60), m["leather"]), ["hips", "spine"])
		b.add(nbl.box("apron_bib", (0.24, 0.02, 0.18), (0, -0.13, 0.92), m["leather"]), ["chest"])
	# The three gaps every block biped leaves open (one law, shared): 55 mm of
	# air at each shoulder, 50 mm under the pelvis, 5 mm above the neck.
	nbl.seal_joints(b.add, m)


# --- role props -------------------------------------------------------------


def prop_fixer(b):
	"""Underdeck fixer: a deep hood, a satchel of scrap, and a coin scale."""
	m = b.m
	b.add(nbl.cone("hood", 0.19, 0.06, 0.24, (0, 0.03, 1.56), material=m["cloth_dark"]), ["head"])
	b.add(nbl.box("hood_brim", (0.22, 0.20, 0.04), (0, -0.06, 1.62), m["hood"]), ["head"])
	b.add(nbl.box("cloak_panel_l", (0.16, 0.03, 0.46), (-0.08, -0.12, 0.96), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("cloak_panel_r", (0.16, 0.03, 0.46), (0.08, -0.12, 0.96), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("satchel", (0.22, 0.10, 0.18), (0.20, -0.08, 0.72), m["leather"]), ["hips"])
	b.add(nbl.box("satchel_strap", (0.03, 0.20, 0.46), (0.10, -0.02, 0.98), m["leather_light"]), ["chest", "spine"])
	b.add(nbl.box("satchel_clasp", (0.05, 0.02, 0.04), (0.20, -0.13, 0.76), m["steel"]), ["hips"])
	# A coin scale: one short beam with a pan on each side of the belt.
	b.add(nbl.box("scale_beam", (0.26, 0.02, 0.02), (-0.20, -0.10, 0.86), m["brass"]), ["hips"])
	b.add(nbl.cyl("scale_pan_l", 0.05, 0.015, (-0.33, -0.10, 0.82), verts=8, material=m["brass"]), ["hips"])
	b.add(nbl.cyl("scale_pan_r", 0.05, 0.015, (-0.07, -0.10, 0.82), verts=8, material=m["brass"]), ["hips"])
	b.add(nbl.box("scrap_roll", (0.05, 0.05, 0.16), (-0.18, 0.10, 0.80), m["leather_light"]), ["hips"])


def prop_vbanker(b):
	"""Village banker: a long coat, the vault ledger, and the key at the belt."""
	m = b.m
	b.add(nbl.box("coat_skirt", (0.34, 0.21, 0.30), (0, 0, 0.58), m["cloth_dark"]), ["hips"])
	b.add(nbl.box("coat_panel_l", (0.15, 0.03, 0.46), (-0.09, -0.12, 0.96), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("coat_panel_r", (0.15, 0.03, 0.46), (0.09, -0.12, 0.96), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("high_collar", (0.22, 0.18, 0.06), (0, 0.02, 1.30), m["cloth_dark"]), ["chest"])
	b.add(nbl.box("ledger", (0.22, 0.05, 0.15), (-0.22, -0.16, 0.86), m["parchment"]), ["forearm_l"])
	b.add(nbl.box("ledger_spine", (0.03, 0.06, 0.15), (-0.32, -0.16, 0.86), m["leather"]), ["forearm_l"])
	b.add(nbl.box("vault_key", (0.03, 0.02, 0.14), (0.18, -0.12, 0.70), m["brass"]), ["hips"])
	b.add(nbl.box("key_bow", (0.06, 0.02, 0.06), (0.18, -0.12, 0.78), m["brass"]), ["hips"])
	b.add(nbl.box("chain_link", (0.16, 0.015, 0.015), (0, -0.12, 1.18), m["brass"]), ["chest"])
	b.add(nbl.box("spectacle", (0.16, 0.02, 0.03), (0, -0.11, 1.50), m["brass"]), ["head"])


def prop_jeweler(b):
	"""Haven jeweler: a pearl tray, a loupe at the brow, a braid of kelp."""
	m = b.m
	b.add(nbl.box("braid", (0.07, 0.07, 0.32), (0, 0.13, 1.40), m["hair"]), ["head"])
	b.add(nbl.box("braid_tie", (0.08, 0.08, 0.03), (0, 0.13, 1.24), m["trim"]), ["head"])
	b.add(nbl.box("loupe", (0.05, 0.04, 0.05), (0.09, -0.09, 1.56), m["brass"]), ["head"])
	b.add(nbl.cyl("loupe_lens", 0.03, 0.02, (0.11, -0.10, 1.56), verts=8, material=m["pearl"]), ["head"])
	# The tray she works at, held in the left hand.
	b.add(nbl.box("tray", (0.22, 0.14, 0.02), (-0.30, -0.20, 0.74), m["leather"]), ["forearm_l"])
	b.add(nbl.box("tray_rim_f", (0.22, 0.01, 0.03), (-0.30, -0.27, 0.75), m["leather_light"]), ["forearm_l"])
	b.add(nbl.box("tray_rim_b", (0.22, 0.01, 0.03), (-0.30, -0.13, 0.75), m["leather_light"]), ["forearm_l"])
	b.add(nbl.cyl("pearl_a", 0.025, 0.025, (-0.36, -0.22, 0.77), verts=8, material=m["pearl"]), ["forearm_l"])
	b.add(nbl.cyl("pearl_b", 0.022, 0.022, (-0.30, -0.18, 0.77), verts=8, material=m["pearl"]), ["forearm_l"])
	b.add(nbl.cyl("pearl_c", 0.018, 0.018, (-0.24, -0.23, 0.77), verts=8, material=m["pearl"]), ["forearm_l"])
	b.add(nbl.cyl("pearl_band", 0.20, 0.03, (-0.36, -0.22, 0.80), verts=8, material=m["teal"]), ["forearm_l"])
	b.add(nbl.box("pouch_l", (0.09, 0.06, 0.10), (-0.18, -0.10, 0.72), m["leather"]), ["hips"])
	b.add(nbl.box("pouch_r", (0.09, 0.06, 0.10), (0.18, -0.10, 0.72), m["leather"]), ["hips"])


def prop_salvor(b):
	"""Mag the salvor: an oilskin coat, a rope coil, a salvage hook, a lantern."""
	m = b.m
	b.add(nbl.cyl("cloak", 0.31, 0.06, (0, 0, 1.24), material=m["cloth_dark"]), ["chest"])
	b.add(nbl.box("cloak_back", (0.36, 0.03, 0.46), (0, 0.13, 1.00), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("coat_skirt", (0.34, 0.21, 0.26), (0, 0, 0.60), m["cloth_dark"]), ["hips"])
	# Rope coil over the left shoulder: three ringed cylinders read as a coil.
	b.add(nbl.cyl("rope_coil_a", 0.09, 0.05, (-0.26, -0.02, 1.14), rot=(0.3, 0, 0),
		verts=12, material=m["rope"]), ["arm_l"])
	b.add(nbl.cyl("rope_coil_b", 0.09, 0.05, (-0.26, -0.05, 1.10), rot=(0.3, 0, 0),
		verts=12, material=m["rope"]), ["arm_l"])
	b.add(nbl.cyl("rope_coil_c", 0.09, 0.05, (-0.26, -0.08, 1.06), rot=(0.3, 0, 0),
		verts=12, material=m["rope"]), ["arm_l"])
	# The hook hangs at the belt, the lantern in her right hand.
	b.add(nbl.cyl("hook_shaft", 0.02, 0.24, (0.19, -0.11, 0.66), verts=6, material=m["steel"]), ["hips"])
	b.add(nbl.box("hook_barb", (0.04, 0.03, 0.08), (0.19, -0.16, 0.56), m["steel"]), ["hips"])
	b.add(nbl.box("lantern_body", (0.10, 0.10, 0.14), (0.34, -0.12, 0.62), m["brass_dark"]), ["forearm_r"])
	b.add(nbl.cyl("lantern_glow", 0.04, 0.10, (0.34, -0.12, 0.63), verts=8, material=m["lamp"]), ["forearm_r"])
	b.add(nbl.box("lantern_handle", (0.02, 0.02, 0.10), (0.34, -0.12, 0.74), m["steel"]), ["forearm_r"])
	b.add(nbl.box("boot_patch_l", (0.16, 0.23, 0.03), (-0.12, 0.03, 0.13), m["leather_light"]), ["shin_l"])


# --- the roster -------------------------------------------------------------
# One row per body. `swing` is the walk's leg swing: a salvor strides, a jeweler
# holds still. `prop_bone` is the arm the role holds something in.
PROFILES = (
	{
		"id": "npc_black_market_fixer",
		"rig": "rig_fixer",
		"display": "Underdeck Fixer",
		"cloth": COL_UNDER,
		"cloth_dark": COL_UNDER_D,
		"trim": COL_BRASS_D,
		"leather": COL_LEATHER,
		"hair": COL_HAIR_D,
		"skin": COL_SKIN_D,
		"spec": {},
		"prop": prop_fixer,
		"pose": (("spine", (0.05, 0, 0)), ("chest", (0.04, 0, 0)),
			("head", (0.10, -0.10, 0)), ("arm_l", (0.16, -0.10, 0)),
			("forearm_l", (0.34, 0, 0)), ("arm_r", (0.06, 0.12, 0))),
		"swing": 0.30,
		"prop_bone": "arm_l",
		"prop_rest": (0.16, -0.10, 0.0),
	},
	{
		"id": "npc_banker_village",
		"rig": "rig_vbanker",
		"display": "Village Banker",
		"cloth": COL_WOOL,
		"cloth_dark": COL_WOOL_D,
		"trim": COL_BRASS,
		"leather": COL_LEATHER,
		"hair": COL_HAIR_G,
		"skin": COL_SKIN_L,
		"spec": {},
		"prop": prop_vbanker,
		"pose": (("spine", (0.02, 0, 0)), ("chest", (0.03, 0, 0)),
			("head", (0.04, 0.08, 0)), ("arm_l", (0.20, -0.24, 0)),
			("forearm_l", (0.52, 0, 0)), ("arm_r", (0.02, 0.10, 0))),
		"swing": 0.32,
		"prop_bone": "arm_l",
		"prop_rest": (0.20, -0.24, 0.0),
	},
	{
		"id": "npc_jeweler_haven",
		"rig": "rig_jeweler",
		"display": "Haven Jeweler",
		"cloth": COL_LINEN,
		"cloth_dark": COL_OLIVE_D,
		"trim": COL_TEAL,
		"leather": COL_LEATHER_L,
		"hair": COL_HAIR_R,
		"skin": COL_SKIN_L,
		"spec": {"apron": True},
		"prop": prop_jeweler,
		"pose": (("spine", (0.04, 0, 0)), ("head", (0.22, -0.06, 0)),
			("arm_l", (0.30, -0.26, 0)), ("forearm_l", (0.62, 0, 0)),
			("arm_r", (0.04, 0.12, 0))),
		"swing": 0.24,
		"prop_bone": "arm_l",
		"prop_rest": (0.30, -0.26, 0.0),
	},
	{
		"id": "npc_salvor_wreck",
		"rig": "rig_salvor",
		"display": "Mag the Salvor",
		"cloth": COL_OIL,
		"cloth_dark": COL_OLIVE_D,
		"trim": COL_ROPE,
		"leather": COL_LEATHER_L,
		"hair": COL_HAIR_D,
		"skin": COL_SKIN_D,
		"spec": {},
		"prop": prop_salvor,
		"pose": (("spine", (0.03, 0, 0)), ("chest", (0.02, 0, 0)),
			("head", (-0.02, 0.06, 0)), ("arm_l", (0.14, -0.08, 0)),
			("arm_r", (0.22, -0.16, 0)), ("forearm_r", (0.46, 0, 0))),
		"swing": 0.46,
		"prop_bone": "arm_r",
		"prop_rest": (0.22, -0.16, 0.0),
	},
)


def build_one(p):
	# Factory reset FIRST: it wipes the scene and every material made before it.
	bpy.ops.wm.read_factory_settings(use_empty=True)
	mats = {
		"cloth": nbl.mat("m_t_cloth", p["cloth"], rough=0.95),
		"cloth_dark": nbl.mat("m_t_cloth_dark", p["cloth_dark"], rough=0.95),
		"trim": nbl.mat("m_t_trim", p["trim"], rough=0.8),
		"leather": nbl.mat("m_t_leather", p["leather"], rough=0.9),
		"leather_light": nbl.mat("m_t_leather_light", COL_LEATHER_L, rough=0.9),
		"hair": nbl.mat("m_t_hair", p["hair"], rough=0.9),
		"skin": nbl.mat("m_t_skin", p["skin"], rough=0.75),
		"steel": nbl.mat("m_t_steel", COL_STEEL, rough=0.45, metal=0.0),
		"brass": nbl.mat("m_t_brass", COL_BRASS, rough=0.4, metal=0.0),
		"brass_dark": nbl.mat("m_t_brass_dark", COL_BRASS_D, rough=0.5),
		"wood": nbl.mat("m_t_wood", (0.32, 0.22, 0.13, 1.0), rough=0.9),
		"parchment": nbl.mat("m_t_parchment", COL_PARCHMENT, rough=0.95),
		"linen": nbl.mat("m_t_linen", COL_LINEN, rough=0.95),
		"pearl": nbl.mat("m_t_pearl", COL_PEARL, rough=0.25, emit=0.25),
		"teal": nbl.mat("m_t_teal", COL_TEAL, rough=0.3, emit=0.4),
		"hood": nbl.mat("m_t_hood", COL_HOOD, rough=0.95),
		"rope": nbl.mat("m_t_rope", COL_ROPE, rough=0.95),
		# A lamp is its OWN light: emission is what makes it read at night, and
		# the body's metallic stays 0.0 (a metal with no reflection draws black).
		"lamp": nbl.mat("m_t_lamp", (0.86, 0.66, 0.30, 1.0), rough=0.5, emit=1.0),
	}
	b = Body(mats)
	base_body(b, p["spec"])
	p["prop"](b)
	arm = nbl.build_biped(p["rig"])
	nbl.pose(arm, p["pose"])
	nbl.attach(b.parts, arm, b.groups)
	nbl.animate(arm, swing=p["swing"], prop_bone=p["prop_bone"], prop_rest=p["prop_rest"])
	out = os.path.join(OUT_DIR, p["id"] + ".glb")
	nbl.export(p["rig"], out)
	return out


def main():
	made = []
	for p in PROFILES:
		out = build_one(p)
		made.append(out)
		print("GEN_TRADE_DONE %s -> %s" % (p["id"], out))
	print("GEN_TRADE_TOTAL %d" % len(made))


main()
