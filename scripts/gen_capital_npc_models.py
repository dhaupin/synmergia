# Synmergia procedural model generator: the capitol's townsfolk.
#
# No. 10-14 of the generated NPC bodies. Until round 83 seven of the nine
# capitol records wore a PLAYER species body (`player_human_male`,
# `player_synthetic_female`, `player_akkan_male`), so the city a hero reaches by
# waypoint was one silhouette with different cloth. This generator makes five of
# them their own body: the armory keeper, the banker, the Concord herald, the
# capitol elder and the capitol merchant.
#
# WHY ONE FILE FOR FIVE BODIES. Rounds 43-49 wrote one generator per body and
# then needed `npc_body_lib.py` to stop nine copies of one skeleton. Five more
# copies of the same build step would undo that: the parts, the palette and the
# group map of a townsfolk body differ only in cloth, prop and stance, so they
# live in ONE PROFILES table here. A new body is a row, not a file.
#
# Shared vocabulary: scripts/npc_body_lib.py (one 14-bone biped, one part helper
# set, one idle+walk pair). Export: scripts/model_export_lib.py.
#
# Usage (Blender 4.3.2, rootless X/GL deps staged by stage_blender_deps.sh):
#   sh scripts/stage_blender_deps.sh
#   LD_LIBRARY_PATH=$HOME/.cache/synmergia/blender-deps/usr/lib/x86_64-linux-gnu \
#   blender --background --factory-startup --python scripts/gen_capital_npc_models.py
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
COL_LEATHER = (0.24, 0.16, 0.10, 1.0)
COL_LEATHER_L = (0.38, 0.27, 0.16, 1.0)
COL_STEEL = (0.42, 0.44, 0.46, 1.0)
COL_TEAL = (0.24, 0.47, 0.47, 1.0)
COL_LINEN = (0.60, 0.58, 0.47, 1.0)
COL_PARCHMENT = (0.72, 0.67, 0.52, 1.0)
COL_WOOL = (0.30, 0.32, 0.36, 1.0)
COL_WOOL_D = (0.20, 0.22, 0.26, 1.0)
COL_ROBE = (0.36, 0.24, 0.26, 1.0)
COL_ROBE_D = (0.24, 0.16, 0.18, 1.0)
COL_OLIVE = (0.34, 0.34, 0.22, 1.0)
COL_OLIVE_D = (0.22, 0.22, 0.14, 1.0)
COL_DYED = (0.30, 0.26, 0.40, 1.0)
COL_HOOD = (0.16, 0.17, 0.20, 1.0)
COL_BRASS = (0.52, 0.40, 0.18, 1.0)
COL_BRASS_D = (0.34, 0.26, 0.10, 1.0)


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


def prop_armory(b):
	"""Armory keeper: a steel bracer on one arm, a smith's hammer at the belt."""
	m = b.m
	b.add(nbl.box("bracer_l", (0.12, 0.12, 0.10), (-0.31, -0.01, 0.86), m["steel"]), ["forearm_l"])
	b.add(nbl.box("harness_strap", (0.04, 0.02, 0.44), (0.11, -0.12, 1.04), m["leather_light"]), ["chest"])
	b.add(nbl.cyl("hammer_haft", 0.015, 0.26, (0.20, -0.09, 0.80), rot=(0.0, 0.2, 0.0),
		verts=6, material=m["wood"]), ["hips"])
	b.add(nbl.box("hammer_head", (0.13, 0.05, 0.05), (0.23, -0.09, 0.94), m["steel"]), ["hips"])
	b.add(nbl.box("key_ring", (0.05, 0.02, 0.05), (-0.19, -0.11, 0.78), m["brass"]), ["hips"])


def prop_banker(b):
	"""Banker: ledger under the left arm, purse and seal at the belt."""
	m = b.m
	b.add(nbl.box("coat_panel_l", (0.14, 0.03, 0.42), (-0.09, -0.12, 0.94), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("coat_panel_r", (0.14, 0.03, 0.42), (0.09, -0.12, 0.94), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("coat_skirt", (0.32, 0.20, 0.22), (0, 0, 0.62), m["cloth_dark"]), ["hips"])
	b.add(nbl.box("ledger", (0.20, 0.05, 0.14), (-0.22, -0.16, 0.86), m["parchment"]), ["forearm_l"])
	b.add(nbl.box("ledger_spine", (0.03, 0.06, 0.14), (-0.31, -0.16, 0.86), m["leather"]), ["forearm_l"])
	b.add(nbl.box("purse", (0.10, 0.07, 0.10), (0.19, -0.11, 0.74), m["brass_dark"]), ["hips"])
	b.add(nbl.box("seal_brooch", (0.05, 0.02, 0.05), (0, -0.12, 1.16), m["teal"]), ["chest"])
	b.add(nbl.box("high_collar", (0.22, 0.18, 0.06), (0, 0.02, 1.30), m["cloth_dark"]), ["chest"])


def prop_herald(b):
	"""Concord herald: a tabard with its band, a hood, and a pennant staff."""
	m = b.m
	b.add(nbl.box("tabard", (0.30, 0.03, 0.54), (0, -0.13, 0.92), m["linen"]), ["spine", "chest"])
	b.add(nbl.box("tabard_band", (0.07, 0.01, 0.54), (0, -0.15, 0.92), m["teal"]), ["spine", "chest"])
	b.add(nbl.box("tabard_hem", (0.31, 0.04, 0.04), (0, -0.13, 0.66), m["teal"]), ["hips"])
	b.add(nbl.cone("hood", 0.17, 0.05, 0.20, (0, 0.04, 1.58), material=m["cloth_dark"]), ["head"])
	b.add(nbl.box("pennant_pole", (0.03, 0.03, 1.42), (0.32, -0.06, 1.00), m["wood"]), ["forearm_r"])
	b.add(nbl.box("pennant_cloth", (0.16, 0.01, 0.30), (0.41, -0.06, 1.55), m["teal"]), ["forearm_r"])
	b.add(nbl.box("pennant_band", (0.16, 0.01, 0.05), (0.41, -0.06, 1.40), m["linen"]), ["forearm_r"])


def prop_elder(b):
	"""Capitol elder: a long robe, a stole, and a bound braid."""
	m = b.m
	b.add(nbl.box("stole_l", (0.05, 0.02, 0.50), (-0.09, -0.13, 1.02), m["trim"]), ["chest", "spine"])
	b.add(nbl.box("stole_r", (0.05, 0.02, 0.50), (0.09, -0.13, 1.02), m["trim"]), ["chest", "spine"])
	b.add(nbl.box("stole_cross", (0.20, 0.02, 0.05), (0, -0.13, 0.86), m["trim"]), ["spine"])
	b.add(nbl.box("braid", (0.07, 0.07, 0.30), (0, 0.13, 1.36), m["hair"]), ["head"])
	b.add(nbl.box("braid_tie", (0.08, 0.08, 0.03), (0, 0.13, 1.22), m["trim"]), ["head"])
	b.add(nbl.cyl("staff", 0.02, 1.55, (-0.34, -0.05, 1.02), verts=8, material=m["wood"]), ["forearm_l"])
	b.add(nbl.cone("staff_cap", 0.05, 0.0, 0.10, (-0.34, -0.05, 1.82), material=m["brass"]), ["forearm_l"])


def prop_merchant(b):
	"""Capitol merchant: a shoulder cloak, a bolt of cloth, a strongbox."""
	m = b.m
	b.add(nbl.cyl("cloak", 0.30, 0.06, (0, 0, 1.24), material=m["cloth_dark"]), ["chest"])
	b.add(nbl.box("cloak_back", (0.36, 0.03, 0.44), (0, 0.13, 1.02), m["cloth_dark"]), ["spine", "chest"])
	b.add(nbl.box("bolt_cloth", (0.12, 0.12, 0.40), (-0.26, -0.14, 0.86), m["trim"]), ["forearm_l"])
	b.add(nbl.box("bolt_band", (0.13, 0.13, 0.03), (-0.26, -0.14, 0.86), m["leather_light"]), ["forearm_l"])
	b.add(nbl.box("strongbox", (0.16, 0.12, 0.12), (0.20, -0.06, 0.72), m["wood"]), ["hips"])
	b.add(nbl.box("strongbox_band", (0.17, 0.13, 0.02), (0.20, -0.06, 0.78), m["brass"]), ["hips"])
	b.add(nbl.box("wide_belt", (0.36, 0.25, 0.09), (0, 0, 0.80), m["leather_light"]), ["hips"])


# --- the roster -------------------------------------------------------------
# One row per body. `swing` is the walk's leg swing: a herald strides, an elder
# shuffles. `prop_bone` is the arm the role holds something in.
PROFILES = (
	{
		"id": "npc_armory_capital",
		"rig": "rig_armory",
		"display": "Capitol Armory Keeper",
		"lt_name": "Armory Keeper",
		"cloth": COL_WOOL,
		"cloth_dark": COL_WOOL_D,
		"trim": COL_STEEL,
		"leather": COL_LEATHER,
		"hair": COL_HAIR_D,
		"skin": COL_SKIN_D,
		"spec": {"apron": True},
		"prop": prop_armory,
		"pose": (("spine", (0.04, 0, 0)), ("head", (-0.05, -0.08, 0)),
			("arm_l", (0.10, -0.14, 0)), ("forearm_l", (0.30, 0, 0))),
		"swing": 0.40,
		"prop_bone": "arm_l",
		"prop_rest": (0.10, -0.14, 0.0),
	},
	{
		"id": "npc_banker_capital",
		"rig": "rig_banker",
		"display": "Capitol Banker",
		"lt_name": "Banker",
		"cloth": COL_WOOL_D,
		"cloth_dark": COL_HOOD,
		"trim": COL_BRASS,
		"leather": COL_LEATHER,
		"hair": COL_HAIR_G,
		"skin": COL_SKIN_L,
		"spec": {},
		"prop": prop_banker,
		"pose": (("spine", (0.02, 0, 0)), ("chest", (0.03, 0, 0)),
			("head", (0.06, 0.10, 0)), ("arm_l", (0.20, -0.26, 0)),
			("forearm_l", (0.55, 0, 0)), ("arm_r", (0.02, 0.10, 0))),
		"swing": 0.34,
		"prop_bone": "arm_l",
		"prop_rest": (0.20, -0.26, 0.0),
	},
	{
		"id": "npc_concord_herald",
		"rig": "rig_herald",
		"display": "Concord Herald",
		"lt_name": "Herald",
		"cloth": COL_LINEN,
		"cloth_dark": COL_HOOD,
		"trim": COL_TEAL,
		"leather": COL_LEATHER_L,
		"hair": COL_HAIR_D,
		"skin": COL_SKIN_L,
		"spec": {},
		"prop": prop_herald,
		"pose": (("spine", (-0.02, 0, 0)), ("chest", (-0.02, 0, 0)),
			("head", (-0.04, 0, 0)), ("arm_r", (0.26, 0.06, 0)),
			("forearm_r", (0.10, 0, 0))),
		"swing": 0.48,
		"prop_bone": "arm_r",
		"prop_rest": (0.26, 0.06, 0.0),
	},
	{
		"id": "npc_elder_capital",
		"rig": "rig_capelder",
		"display": "Capitol Elder",
		"lt_name": "Elder",
		"cloth": COL_ROBE,
		"cloth_dark": COL_ROBE_D,
		"trim": COL_BRASS,
		"leather": COL_LEATHER,
		"hair": COL_HAIR_G,
		"skin": COL_SKIN_D,
		"spec": {"skirt": True},
		"prop": prop_elder,
		"pose": (("spine", (0.10, 0, 0)), ("chest", (0.06, 0, 0)),
			("head", (-0.10, 0.06, 0)), ("arm_l", (0.22, -0.18, 0)),
			("forearm_l", (0.40, 0, 0))),
		"swing": 0.26,
		"prop_bone": "arm_l",
		"prop_rest": (0.22, -0.18, 0.0),
	},
	{
		"id": "npc_merchant_capital",
		"rig": "rig_capmerchant",
		"display": "Capitol Merchant",
		"lt_name": "Merchant",
		"cloth": COL_OLIVE,
		"cloth_dark": COL_OLIVE_D,
		"trim": COL_DYED,
		"leather": COL_LEATHER_L,
		"hair": COL_HAIR_D,
		"skin": COL_SKIN_L,
		"spec": {},
		"prop": prop_merchant,
		"pose": (("spine", (0.03, 0, 0)), ("head", (0.02, -0.06, 0)),
			("arm_l", (0.24, -0.22, 0)), ("forearm_l", (0.50, 0, 0)),
			("arm_r", (0.04, 0.14, 0))),
		"swing": 0.38,
		"prop_bone": "arm_r",
		"prop_rest": (0.04, 0.14, 0.0),
	},
)


def build_one(p):
	# Factory reset FIRST: it wipes the scene and every material made before it.
	bpy.ops.wm.read_factory_settings(use_empty=True)
	mats = {
		"cloth": nbl.mat("m_c_cloth", p["cloth"], rough=0.95),
		"cloth_dark": nbl.mat("m_c_cloth_dark", p["cloth_dark"], rough=0.95),
		"trim": nbl.mat("m_c_trim", p["trim"], rough=0.8),
		"leather": nbl.mat("m_c_leather", p["leather"], rough=0.9),
		"leather_light": nbl.mat("m_c_leather_light", COL_LEATHER_L, rough=0.9),
		"hair": nbl.mat("m_c_hair", p["hair"], rough=0.9),
		"skin": nbl.mat("m_c_skin", p["skin"], rough=0.75),
		"steel": nbl.mat("m_c_steel", COL_STEEL, rough=0.45, metal=0.0),
		"brass": nbl.mat("m_c_brass", COL_BRASS, rough=0.4, metal=0.0),
		"brass_dark": nbl.mat("m_c_brass_dark", COL_BRASS_D, rough=0.5),
		"wood": nbl.mat("m_c_wood", (0.32, 0.22, 0.13, 1.0), rough=0.9),
		"parchment": nbl.mat("m_c_parchment", COL_PARCHMENT, rough=0.95),
		"linen": nbl.mat("m_c_linen", COL_LINEN, rough=0.95),
		"teal": nbl.mat("m_c_teal", COL_TEAL, rough=0.3, emit=0.4),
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
		print("GEN_CAPITAL_DONE %s -> %s" % (p["id"], out))
	print("GEN_CAPITAL_TOTAL %d" % len(made))


main()
