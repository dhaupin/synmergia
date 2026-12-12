# Synmergia procedural model generator: the enemy roster (#193).
#
# WHY ONE GENERATOR FOR 26 MODELS: an enemy already authors its body plan.
# `EnemyData.animation_set` is documented as "hints the unmodeled hitbox body
# plan" and the schema ships four: humanoid, wolf, slime, troll (plus void,
# and `none` for the bosses). `EnemyData.scale` is the size. So the roster is
# not 26 art commissions, it is 7 body plans plus a palette per family --
# and a per-enemy script would be 26 copies of the same rig, which is the
# drift #193 exists to prevent.
#
# THE SIZE LAW (why the record carries the scale, not the geometry):
# `enemy.gd::_body_scale()` returns `model.scale` once a model record
# resolves and DROPS `enemy_data.scale`. So every generated record must be
# imported with `--scale` equal to the enemy's authored scale, or a 2.6 m
# boss renders at 1.0. Geometry is authored at one base size per plan;
# `scripts/model_import.sh --scale N` writes the authored size into the
# record, which is the one place a size can live (prd-models sec 2).
#
# THE PLAN IS CHECKED, NOT ASSUMED: the table below names a plan per enemy,
# and `main()` refuses (exit 2) if that plan contradicts the enemy's own
# authored `animation_set`, unless the entry records `why` an override is
# right. Bodies are painted from a family palette; nothing is rng.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_enemy_models.py
#   blender --background --factory-startup --python scripts/gen_enemy_models.py -- gloamwood_stalker troll_elite
#
# Output: /tmp/synmergia_models_out/enemy_<id>.glb, one per enemy. They are
# NOT copied into the repo here: `scripts/model_import.sh` is the one door
# (it owns the id rule and the record). See scripts/build_enemy_models.sh for
# the generate -> import -> point-model_id loop.

import math
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib
import model_primitives

OUT_DIR = "/tmp/synmergia_models_out"
RIG = "rig_enemy"

# Family palettes: (primary, secondary, accent, eye). Biome/element identity
# lives here, so two enemies of the same plan read as different creatures.
PALETTES = {
	"gloam": ((0.16, 0.22, 0.14, 1.0), (0.28, 0.34, 0.20, 1.0), (0.42, 0.50, 0.26, 1.0), (1.00, 0.72, 0.22, 1.0)),
	"bloom": ((0.52, 0.48, 0.40, 1.0), (0.68, 0.62, 0.52, 1.0), (0.82, 0.42, 0.46, 1.0), (0.90, 0.30, 0.34, 1.0)),
	"coast": ((0.24, 0.32, 0.34, 1.0), (0.42, 0.50, 0.48, 1.0), (0.60, 0.66, 0.58, 1.0), (0.30, 0.80, 0.85, 1.0)),
	"tide": ((0.10, 0.20, 0.28, 1.0), (0.16, 0.32, 0.40, 1.0), (0.30, 0.52, 0.56, 1.0), (0.40, 0.90, 0.95, 1.0)),
	"highland": ((0.30, 0.30, 0.31, 1.0), (0.44, 0.42, 0.38, 1.0), (0.56, 0.52, 0.44, 1.0), (0.95, 0.55, 0.18, 1.0)),
	"rust": ((0.36, 0.20, 0.12, 1.0), (0.48, 0.28, 0.16, 1.0), (0.62, 0.40, 0.22, 1.0), (1.00, 0.62, 0.20, 1.0)),
	"void": ((0.10, 0.08, 0.16, 1.0), (0.18, 0.14, 0.28, 1.0), (0.34, 0.24, 0.48, 1.0), (0.55, 0.90, 1.00, 1.0)),
	"brass": ((0.42, 0.34, 0.18, 1.0), (0.56, 0.46, 0.24, 1.0), (0.72, 0.60, 0.30, 1.0), (1.00, 0.80, 0.30, 1.0)),
	"mirage": ((0.52, 0.44, 0.30, 1.0), (0.66, 0.58, 0.42, 1.0), (0.80, 0.72, 0.52, 1.0), (0.35, 0.75, 0.85, 1.0)),
}

# --- body plans -----------------------------------------------------------
# A plan is a rig (bones) plus parts (name, shape, size, centre, palette key,
# bone). Shapes: box and sph. Blender coords: Z up, the creature faces -Y.
# Base sizes are deliberately modest: the enemy's authored scale multiplies
# the whole body at runtime, so a plan is a SHAPE, not a size.

BIPED_BONES = (
	("root", (0, 0, 0), (0, 0.01, 0), None),
	("hips", (0, 0, 0.90), (0, 0, 1.02), "root"),
	("spine", (0, 0, 1.02), (0, 0, 1.28), "hips"),
	("chest", (0, 0, 1.28), (0, 0, 1.46), "spine"),
	("head", (0, 0, 1.50), (0, 0, 1.72), "chest"),
	("upper_arm_l", (0.22, 0, 1.40), (0.26, 0, 1.14), "chest"),
	("lower_arm_l", (0.26, 0, 1.14), (0.26, 0, 0.90), "upper_arm_l"),
	("upper_arm_r", (-0.22, 0, 1.40), (-0.26, 0, 1.14), "chest"),
	("lower_arm_r", (-0.26, 0, 1.14), (-0.26, 0, 0.90), "upper_arm_r"),
	("thigh_l", (0.10, 0, 0.88), (0.10, 0, 0.50), "hips"),
	("shin_l", (0.10, 0, 0.50), (0.10, 0, 0.12), "thigh_l"),
	("thigh_r", (-0.10, 0, 0.88), (-0.10, 0, 0.50), "hips"),
	("shin_r", (-0.10, 0, 0.50), (-0.10, 0, 0.12), "thigh_r"),
)

HUMAN_PARTS = (
	("pelvis", "box", (0.30, 0.22, 0.20), (0, 0, 0.94), "sec", "hips"),
	("torso", "box", (0.34, 0.24, 0.34), (0, 0, 1.18), "pri", "spine"),
	("chest", "box", (0.38, 0.26, 0.18), (0, 0, 1.38), "pri", "chest"),
	("neck", "box", (0.10, 0.10, 0.08), (0, 0, 1.50), "sec", "head"),
	("head", "box", (0.20, 0.22, 0.22), (0, 0, 1.62), "sec", "head"),
	("brow", "box", (0.22, 0.06, 0.05), (0, -0.10, 1.66), "acc", "head"),
	("eye_l", "box", (0.04, 0.02, 0.03), (0.06, -0.12, 1.62), "eye", "head"),
	("eye_r", "box", (0.04, 0.02, 0.03), (-0.06, -0.12, 1.62), "eye", "head"),
	("upper_arm_l", "box", (0.10, 0.12, 0.28), (0.25, 0, 1.27), "sec", "upper_arm_l"),
	("lower_arm_l", "box", (0.09, 0.10, 0.26), (0.26, 0, 1.02), "acc", "lower_arm_l"),
	("upper_arm_r", "box", (0.10, 0.12, 0.28), (-0.25, 0, 1.27), "sec", "upper_arm_r"),
	("lower_arm_r", "box", (0.09, 0.10, 0.26), (-0.26, 0, 1.02), "acc", "lower_arm_r"),
	("thigh_l", "box", (0.14, 0.16, 0.36), (0.10, 0, 0.70), "sec", "thigh_l"),
	("shin_l", "box", (0.12, 0.13, 0.34), (0.10, 0, 0.32), "pri", "shin_l"),
	("thigh_r", "box", (0.14, 0.16, 0.36), (-0.10, 0, 0.70), "sec", "thigh_r"),
	("shin_r", "box", (0.12, 0.13, 0.34), (-0.10, 0, 0.32), "pri", "shin_r"),
)

# Heavy hunched biped: wide shoulders, long arms reaching the ground, short
# legs, small head sunk between the shoulders. Reads as bulk at any scale.
TROLL_PARTS = (
	("pelvis", "box", (0.44, 0.32, 0.26), (0, 0, 0.86), "sec", "hips"),
	("torso", "box", (0.56, 0.40, 0.40), (0, 0, 1.14), "pri", "spine"),
	("chest", "box", (0.66, 0.44, 0.26), (0, 0, 1.40), "pri", "chest"),
	("hump", "box", (0.40, 0.30, 0.16), (0, 0.10, 1.54), "sec", "chest"),
	("head", "box", (0.18, 0.20, 0.18), (0, -0.16, 1.48), "sec", "head"),
	("jaw", "box", (0.16, 0.14, 0.08), (0, -0.24, 1.40), "acc", "head"),
	("eye_l", "box", (0.04, 0.02, 0.03), (0.05, -0.24, 1.52), "eye", "head"),
	("eye_r", "box", (0.04, 0.02, 0.03), (-0.05, -0.24, 1.52), "eye", "head"),
	("upper_arm_l", "box", (0.16, 0.18, 0.44), (0.36, 0, 1.20), "sec", "upper_arm_l"),
	("lower_arm_l", "box", (0.16, 0.17, 0.40), (0.40, 0, 0.86), "acc", "lower_arm_l"),
	("upper_arm_r", "box", (0.16, 0.18, 0.44), (-0.36, 0, 1.20), "sec", "upper_arm_r"),
	("lower_arm_r", "box", (0.16, 0.17, 0.40), (-0.40, 0, 0.86), "acc", "lower_arm_r"),
	("thigh_l", "box", (0.18, 0.22, 0.30), (0.14, 0, 0.66), "sec", "thigh_l"),
	("shin_l", "box", (0.16, 0.18, 0.30), (0.14, 0, 0.30), "pri", "shin_l"),
	("thigh_r", "box", (0.18, 0.22, 0.30), (-0.14, 0, 0.66), "sec", "thigh_r"),
	("shin_r", "box", (0.16, 0.18, 0.30), (-0.14, 0, 0.30), "pri", "shin_r"),
)

# Quadruped: low spine chain, four two-bone legs, wedge head, tail.
QUAD_BONES = (
	("root", (0, 0, 0), (0, 0.01, 0), None),
	("spine", (0, 0.12, 0.62), (0, -0.06, 0.64), "root"),
	("chest", (0, -0.06, 0.64), (0, -0.22, 0.70), "spine"),
	("neck", (0, -0.22, 0.72), (0, -0.34, 0.74), "chest"),
	("head", (0, -0.34, 0.76), (0, -0.50, 0.72), "neck"),
	("thigh_bl", (-0.15, 0.18, 0.50), (-0.15, 0.18, 0.24), "spine"),
	("shin_bl", (-0.15, 0.18, 0.24), (-0.15, 0.18, 0.04), "thigh_bl"),
	("thigh_br", (0.15, 0.18, 0.50), (0.15, 0.18, 0.24), "spine"),
	("shin_br", (0.15, 0.18, 0.24), (0.15, 0.18, 0.04), "thigh_br"),
	("thigh_fl", (-0.15, -0.16, 0.50), (-0.15, -0.16, 0.24), "chest"),
	("shin_fl", (-0.15, -0.16, 0.24), (-0.15, -0.16, 0.04), "thigh_fl"),
	("thigh_fr", (0.15, -0.16, 0.50), (0.15, -0.16, 0.24), "chest"),
	("shin_fr", (0.15, -0.16, 0.24), (0.15, -0.16, 0.04), "thigh_fr"),
	("tail", (0, 0.26, 0.66), (0, 0.42, 0.62), "spine"),
)

QUAD_PARTS = (
	("chest_body", "box", (0.38, 0.42, 0.36), (0, 0, 0.66), "pri", "chest"),
	("belly", "box", (0.34, 0.40, 0.26), (0, 0, 0.50), "sec", "spine"),
	("rump", "box", (0.34, 0.34, 0.32), (0, 0.20, 0.62), "pri", "spine"),
	("neck", "box", (0.18, 0.24, 0.20), (0, -0.26, 0.72), "pri", "neck"),
	("skull", "box", (0.20, 0.22, 0.20), (0, -0.38, 0.76), "pri", "head"),
	("muzzle", "box", (0.12, 0.16, 0.11), (0, -0.52, 0.70), "sec", "head"),
	("jaw", "box", (0.10, 0.14, 0.05), (0, -0.50, 0.62), "acc", "head"),
	("eye_l", "box", (0.04, 0.03, 0.04), (0.08, -0.44, 0.80), "eye", "head"),
	("eye_r", "box", (0.04, 0.03, 0.04), (-0.08, -0.44, 0.80), "eye", "head"),
	("ear_l", "box", (0.05, 0.07, 0.11), (0.07, -0.34, 0.90), "acc", "head"),
	("ear_r", "box", (0.05, 0.07, 0.11), (-0.07, -0.34, 0.90), "acc", "head"),
	("tail", "box", (0.08, 0.30, 0.08), (0, 0.34, 0.62), "acc", "tail"),
	("thigh_fl_m", "box", (0.10, 0.12, 0.28), (-0.15, -0.16, 0.38), "pri", "thigh_fl"),
	("shin_fl_m", "box", (0.08, 0.10, 0.22), (-0.15, -0.16, 0.14), "acc", "shin_fl"),
	("thigh_fr_m", "box", (0.10, 0.12, 0.28), (0.15, -0.16, 0.38), "pri", "thigh_fr"),
	("shin_fr_m", "box", (0.08, 0.10, 0.22), (0.15, -0.16, 0.14), "acc", "shin_fr"),
	("thigh_bl_m", "box", (0.10, 0.12, 0.28), (-0.15, 0.18, 0.38), "pri", "thigh_bl"),
	("shin_bl_m", "box", (0.08, 0.10, 0.22), (-0.15, 0.18, 0.14), "acc", "shin_bl"),
	("thigh_br_m", "box", (0.10, 0.12, 0.28), (0.15, 0.18, 0.38), "pri", "thigh_br"),
	("shin_br_m", "box", (0.08, 0.10, 0.22), (0.15, 0.18, 0.14), "acc", "shin_br"),
)

# Slime: one gel body that owns the whole silhouette, three inner cores (the
# thing you actually see moving inside it), two eye stalks.
SLIME_BONES = (
	("root", (0, 0, 0), (0, 0.01, 0), None),
	("belly", (0, 0, 0.10), (0, 0, 0.48), "root"),
	("crown", (0, 0, 0.48), (0, 0, 0.72), "belly"),
	("core", (0, 0, 0.24), (0, 0, 0.30), "belly"),
)

SLIME_PARTS = (
	("gel", "sph", (0.62, 0.62, 0.52), (0, 0, 0.34), "pri", "belly"),
	("crown_gel", "sph", (0.42, 0.42, 0.34), (0, 0, 0.62), "sec", "crown"),
	("core_a", "sph", (0.14, 0.14, 0.14), (0.10, 0, 0.30), "acc", "core"),
	("core_b", "sph", (0.10, 0.10, 0.10), (-0.12, 0.04, 0.22), "acc", "core"),
	("core_c", "sph", (0.08, 0.08, 0.08), (0.02, -0.12, 0.40), "acc", "core"),
	("eye_l", "sph", (0.06, 0.06, 0.06), (0.14, -0.22, 0.66), "eye", "crown"),
	("eye_r", "sph", (0.06, 0.06, 0.06), (-0.14, -0.22, 0.66), "eye", "crown"),
	("stalk_l", "box", (0.05, 0.05, 0.16), (0.14, -0.14, 0.58), "sec", "crown"),
	("stalk_r", "box", (0.05, 0.05, 0.16), (-0.14, -0.14, 0.58), "sec", "crown"),
)

# Void: a floating robe with no legs -- a cone body, a hood, two sleeves and
# a halo ring. Hovers; the whole point is that nothing touches the ground.
VOID_BONES = (
	("root", (0, 0, 0), (0, 0.01, 0), None),
	("robe", (0, 0, 0.10), (0, 0, 0.90), "root"),
	("chest", (0, 0, 0.90), (0, 0, 1.30), "robe"),
	("hood", (0, 0, 1.30), (0, 0, 1.60), "chest"),
	("sleeve_l", (0.18, 0, 1.24), (0.44, -0.06, 1.00), "chest"),
	("sleeve_r", (-0.18, 0, 1.24), (-0.44, -0.06, 1.00), "chest"),
	("halo", (0, 0, 1.66), (0, 0, 1.72), "hood"),
)

VOID_PARTS = (
	("robe", "cone", (0.70, 0.70, 1.20), (0, 0, 0.60), "pri", "robe"),
	("shawl", "box", (0.52, 0.36, 0.28), (0, 0, 1.16), "sec", "chest"),
	("hood", "box", (0.26, 0.28, 0.28), (0, -0.02, 1.44), "pri", "hood"),
	("cowl", "box", (0.32, 0.10, 0.12), (0, -0.16, 1.50), "acc", "hood"),
	("eye_l", "box", (0.04, 0.02, 0.05), (0.06, -0.16, 1.44), "eye", "hood"),
	("eye_r", "box", (0.04, 0.02, 0.05), (-0.06, -0.16, 1.44), "eye", "hood"),
	("sleeve_l_m", "box", (0.16, 0.18, 0.34), (0.34, -0.02, 1.10), "sec", "sleeve_l"),
	("sleeve_r_m", "box", (0.16, 0.18, 0.34), (-0.34, -0.02, 1.10), "sec", "sleeve_r"),
	("halo_ring", "sph", (0.30, 0.30, 0.04), (0, 0, 1.68), "eye", "halo"),
)

# Winged: a bird/hoverer -- compact body, hooked beak, two wide wings.
WINGED_BONES = (
	("root", (0, 0, 0), (0, 0.01, 0), None),
	("body", (0, 0, 0.70), (0, 0, 0.90), "root"),
	("neck", (0, -0.10, 0.92), (0, -0.16, 1.04), "body"),
	("head", (0, -0.16, 1.04), (0, -0.28, 1.02), "neck"),
	("wing_l", (0.16, 0, 0.90), (0.62, 0.06, 0.96), "body"),
	("wing_r", (-0.16, 0, 0.90), (-0.62, 0.06, 0.96), "body"),
	("tail", (0, 0.18, 0.74), (0, 0.44, 0.66), "body"),
)

WINGED_PARTS = (
	("body", "sph", (0.40, 0.44, 0.36), (0, 0, 0.80), "pri", "body"),
	("neck", "box", (0.14, 0.14, 0.16), (0, -0.14, 0.96), "sec", "neck"),
	("head", "box", (0.20, 0.22, 0.18), (0, -0.22, 1.06), "pri", "head"),
	("beak", "cone", (0.10, 0.18, 0.10), (0, -0.36, 1.02), "acc", "head"),
	("eye_l", "box", (0.04, 0.03, 0.04), (0.07, -0.30, 1.08), "eye", "head"),
	("eye_r", "box", (0.04, 0.03, 0.04), (-0.07, -0.30, 1.08), "eye", "head"),
	("wing_l_m", "box", (0.44, 0.24, 0.05), (0.36, 0.02, 0.92), "sec", "wing_l"),
	("wing_r_m", "box", (0.44, 0.24, 0.05), (-0.36, 0.02, 0.92), "sec", "wing_r"),
	("tail_feathers", "box", (0.20, 0.30, 0.05), (0, 0.32, 0.70), "acc", "tail"),
	("talon_l", "box", (0.06, 0.10, 0.12), (0.08, -0.02, 0.56), "acc", "body"),
	("talon_r", "box", (0.06, 0.10, 0.12), (-0.08, -0.02, 0.56), "acc", "body"),
)

PLANS = {
	"humanoid": (BIPED_BONES, HUMAN_PARTS, "biped"),
	"troll": (BIPED_BONES, TROLL_PARTS, "biped"),
	"construct": (BIPED_BONES, HUMAN_PARTS, "biped"),
	"quadruped": (QUAD_BONES, QUAD_PARTS, "quadruped"),
	"slime": (SLIME_BONES, SLIME_PARTS, "blob"),
	"void": (VOID_BONES, VOID_PARTS, "hover"),
	"winged": (WINGED_BONES, WINGED_PARTS, "winged"),
}

# The roster. (plan, palette, why-override-or-empty). The plan must agree with
# the enemy's authored `animation_set` unless `why` says why it does not:
# `none` is authored for bosses whose plan the data never states, and a moth
# or an owl authored "wolf" is a hitbox hint, not a silhouette.
ROSTER = {
	"blight_lizard": ("quadruped", "bloom", ""),
	"bloomwrought_warden": ("humanoid", "bloom", ""),
	"clockwork_saint": ("construct", "brass", "authored animation_set is empty: a clockwork boss gets the blocky construct bodies (same rig as humanoid, blockier parts)"),
	"coast_pecker": ("winged", "coast", "authored 'wolf' is a hitbox hint; a pecker is a bird and the silhouette is the read"),
	"depths_thornhide": ("quadruped", "void", ""),
	"drowned_custodian": ("humanoid", "tide", ""),
	"feral_spore_spider": ("quadruped", "bloom", ""),
	"field_hopper": ("quadruped", "coast", ""),
	"gloam_polyp": ("slime", "gloam", ""),
	"gloam_whisp_moth": ("winged", "void", "authored 'wolf' is a hitbox hint; a moth must read as wings, not a quadruped"),
	"gloamwood_stalker": ("quadruped", "gloam", ""),
	"gull_nestmaw": ("winged", "coast", "authored 'wolf' is a hitbox hint; a gull-shaped maw reads as a bird"),
	"ledgewarden_construct": ("construct", "highland", "authored 'void' would float; the name says construct and the silhouette should stand"),
	"mirage_hound": ("quadruped", "mirage", ""),
	"mossbound_herald": ("troll", "gloam", "authored animation_set is empty: a rooted herald is a hulking biped"),
	"rootmaw_brute": ("troll", "rust", ""),
	"rust_root_crab": ("troll", "rust", ""),
	"salt_wretch": ("humanoid", "coast", ""),
	"shrike_owl": ("winged", "highland", "authored animation_set is empty: an owl reads as wings"),
	"sporebound_matriarch": ("troll", "bloom", ""),
	"tidebound_ancient": ("void", "tide", ""),
	"tidecursed_diver": ("humanoid", "tide", ""),
	"trench_sentinel": ("void", "tide", ""),
	"troll_elite": ("troll", "highland", ""),
	"tusker_sow": ("troll", "rust", ""),
	# The Sunken Vault's warden shared the ledge construct's record: a 1.8 m
	# boss rendered at 1.3 m and looked exactly like the surface construct it
	# was cloned from. Its authored plan is void (it hovers), so it gets the
	# hover rig and a tide palette -- a drowned warden, not a highland one.
	"vault_warden": ("void", "tide", ""),
	"void_lord": ("void", "void", ""),
}

PLAN_FOR_SET = {"humanoid": "humanoid", "wolf": "quadruped", "slime": "slime", "troll": "troll", "void": "void", "": None}


# --- authored-data read ---------------------------------------------------

def enemy_field(tres_path, key):
	"""Read one scalar field out of a .tres, the same way the schema stores it."""
	with open(tres_path, "r", encoding="utf-8") as f:
		for line in f:
			if line.startswith(key + " = "):
				return line[len(key) + 3:].strip()
	return None


def authored(enemy_id):
	"""(animation_set, scale) as the enemy authors them, plus the record path."""
	path = os.path.join(_REPO_ROOT, "game", "data", "enemies", "enemy_%s.tres" % enemy_id)
	if not os.path.exists(path):
		raise SystemExit("[gen] REFUSED: no enemy record for '%s' (%s)" % (enemy_id, path))
	aset = (enemy_field(path, "animation_set") or '""').strip('"')
	scale_raw = enemy_field(path, "scale") or "1.0"
	return aset, float(scale_raw), path


# --- build helpers --------------------------------------------------------

def mat(name, color, rough=0.85, metal=0.0):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = color
	bsdf.inputs["Roughness"].default_value = rough
	bsdf.inputs["Metallic"].default_value = metal
	return m


def box(name, size, loc, material):
	# One owner for the primitive (`model_primitives.box`), plus this roster's
	# own flat-shading rule.
	#
	# Round 94: this copy kept a `/ 2.0` scale, so every box part on all 27
	# roster bodies drew at HALF its authored size while `sph()`/`cone()` did
	# not -- the same defect rounds 59 and 93 fixed in the hero and NPC
	# generators.
	o = model_primitives.box(name, size, loc, material)
	o.modifiers.new("EdgeSplit", "EDGE_SPLIT").split_angle = 0.5
	return o


def sph(name, size, loc, material, segs=10, rings=6):
	bpy.ops.mesh.primitive_uv_sphere_add(radius=0.5, location=loc, segments=segs, ring_count=rings)
	o = bpy.context.active_object
	o.name = name
	o.scale = size
	o.data.materials.append(material)
	return o


def cone(name, size, loc, material):
	# Cone pointing -Y (a beak) or +Z (a robe): the plan passes a tall size for
	# robes, a forward size for beaks. Radius comes from X.
	bpy.ops.mesh.primitive_cone_add(radius1=size[0] / 2.0, depth=size[2], vertices=8, location=loc)
	o = bpy.context.active_object
	o.name = name
	o.scale = (1.0, size[1] / max(size[0], 0.001), 1.0)
	o.data.materials.append(material)
	return o


def parent_keep(ob, par):
	mw = ob.matrix_world.copy()
	ob.parent = par
	ob.matrix_world = mw


def build_parts(parts, mats):
	out = []
	for name, shape, size, loc, key, _bone in parts:
		if shape == "box":
			out.append(box(name, size, loc, mats[key]))
		elif shape == "sph":
			out.append(sph(name, size, loc, mats[key]))
		elif shape == "cone":
			out.append(cone(name, size, loc, mats[key]))
		else:
			raise SystemExit("[gen] REFUSED: unknown part shape '%s' on '%s'" % (shape, name))
	return out


def build_rig(bones):
	# Built from data, NOT bpy.ops.object.armature_add: the operator
	# seeds an extra bone literally named "Bone" that ships in the GLB
	# and trips the rigstruct bone-hygiene gate. Same fix as
	# scripts/gen_player_models.py (2026-12-05q).
	arm_data = bpy.data.armatures.new(RIG)
	arm = bpy.data.objects.new(RIG, arm_data)
	bpy.context.scene.collection.objects.link(arm)
	bpy.context.view_layer.objects.active = arm
	arm.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	eb = arm_data.edit_bones
	for name, head, tail, par in bones:
		b = eb.new(name)
		b.head = head
		b.tail = tail
		if par:
			b.parent = eb[par]
	bpy.ops.object.mode_set(mode="OBJECT")
	return arm


def assign_weights(parts, bones, arm):
	# Explicit one-bone-per-part groups (the low-poly lesson: an auto weight
	# smears adjacent boxes at every joint).
	bone_for = {p[0]: p[5] for p in bones}
	for p in parts:
		gname = bone_for.get(p.name, "root")
		g = p.vertex_groups.new(name=gname)
		g.add(list(range(len(p.data.vertices))), 1.0, "REPLACE")
		parent_keep(p, arm)
		mod = p.modifiers.new("Armature", "ARMATURE")
		mod.object = arm


def key_loc(arm, bone, frames):
	pb = arm.pose.bones[bone]
	for f, loc in frames:
		pb.location = loc
		pb.keyframe_insert(data_path="location", frame=f)


# --- gaits ----------------------------------------------------------------
# Every gait keys a real cycle at the sine extremes, never only the zero
# crossings (the blacksmith's first walk keyed zeros and moved nothing).

def gait_biped(arm, heavy):
	kq = model_export_lib.key_quat
	swing = 0.42 if heavy < 0.5 else 0.30
	model_export_lib.make_action(arm, "idle")
	kq(arm, "chest", [(1, (0, 0, 0)), (24, (0.03, 0, 0)), (48, (0, 0, 0))])
	kq(arm, "head", [(1, (0, 0, 0)), (16, (0, 0, 0.05)), (32, (0, 0.04, 0)), (48, (0, 0, 0))])
	kq(arm, "upper_arm_l", [(1, (0, 0, 0.05)), (24, (0.03, 0, 0.07)), (48, (0, 0, 0.05))])
	kq(arm, "upper_arm_r", [(1, (0, 0, -0.05)), (24, (0.03, 0, -0.07)), (48, (0, 0, -0.05))])
	model_export_lib.make_action(arm, "walk")
	phases = ((1, 0.0), (9, swing), (17, 0.0), (25, -swing), (33, 0.0))

	def cycle(sign):
		return [(f, (sign * ang, 0, 0)) for f, ang in phases]

	kq(arm, "thigh_l", cycle(1.0))
	kq(arm, "thigh_r", cycle(-1.0))
	kq(arm, "shin_l", [(1, (0, 0, 0)), (9, (-0.30, 0, 0)), (17, (0, 0, 0)), (25, (-0.10, 0, 0)), (33, (0, 0, 0))])
	kq(arm, "shin_r", [(1, (0, 0, 0)), (9, (-0.10, 0, 0)), (17, (0, 0, 0)), (25, (-0.30, 0, 0)), (33, (0, 0, 0))])
	kq(arm, "upper_arm_l", [(1, (0, 0, 0.05)), (9, (-swing * 0.8, 0, 0.07)), (17, (0, 0, 0.05)), (25, (swing * 0.8, 0, 0.07)), (33, (0, 0, 0.05))])
	kq(arm, "upper_arm_r", [(1, (0, 0, -0.05)), (9, (swing * 0.8, 0, -0.07)), (17, (0, 0, -0.05)), (25, (-swing * 0.8, 0, -0.07)), (33, (0, 0, -0.05))])
	kq(arm, "hips", [(1, (0, 0, 0)), (9, (0, 0.05, 0)), (17, (0, 0, 0)), (25, (0, -0.05, 0)), (33, (0, 0, 0))])
	if heavy >= 0.5:
		key_loc(arm, "root", [(1, (0, 0, 0)), (9, (0, 0, 0.03)), (17, (0, 0, 0)), (25, (0, 0, 0.03)), (33, (0, 0, 0))])


def gait_quadruped(arm):
	kq = model_export_lib.key_quat
	model_export_lib.make_action(arm, "idle")
	kq(arm, "spine", [(1, (0, 0, 0)), (24, (0.02, 0, 0)), (48, (0, 0, 0))])
	kq(arm, "tail", [(1, (0, 0, 0.2)), (24, (0, 0, -0.2)), (48, (0, 0, 0.2))])
	kq(arm, "head", [(1, (0, 0, 0)), (16, (0, 0, 0.06)), (32, (0, 0.05, 0)), (48, (0, 0, 0))])
	model_export_lib.make_action(arm, "walk")
	swing = 0.55
	phases = ((1, 0.0), (9, math.pi / 2), (17, math.pi), (25, 3 * math.pi / 2), (32, 2 * math.pi))

	def cycle(offset):
		return [(f, (swing * math.sin(p + offset), 0, 0)) for f, p in phases]

	# Diagonal pairs share a phase: the defining quadruped trot.
	kq(arm, "thigh_fl", cycle(0.0))
	kq(arm, "thigh_br", cycle(0.0))
	kq(arm, "thigh_fr", cycle(math.pi))
	kq(arm, "thigh_bl", cycle(math.pi))
	kq(arm, "shin_fl", [(f, (max(0.0, -0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
	kq(arm, "shin_fr", [(f, (max(0.0, 0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
	kq(arm, "shin_bl", [(f, (max(0.0, 0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
	kq(arm, "shin_br", [(f, (max(0.0, -0.6 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
	kq(arm, "head", [(f, (0, 0, 0.02 * math.sin(p + math.pi))) for f, p in phases])
	key_loc(arm, "root", [(1, (0, 0, 0)), (9, (0, 0, 0.02)), (17, (0, 0, 0)), (25, (0, 0, 0.02)), (32, (0, 0, 0))])


def gait_blob(arm):
	kq = model_export_lib.key_quat
	model_export_lib.make_action(arm, "idle")
	kq(arm, "belly", [(1, (0, 0, 0)), (24, (0.03, 0.04, 0)), (48, (0, 0, 0))])
	kq(arm, "crown", [(1, (0, 0, 0)), (24, (-0.05, 0, 0.04)), (48, (0, 0, 0))])
	model_export_lib.make_action(arm, "walk")
	# A slime does not stride: it compresses, launches, lands, and wobbles.
	kq(arm, "belly", [(1, (0, 0, 0)), (8, (0.16, 0, 0)), (16, (-0.10, 0, 0)), (26, (0.05, 0, 0)), (32, (0, 0, 0))])
	kq(arm, "crown", [(1, (0, 0, 0)), (8, (-0.14, 0, 0)), (16, (0.09, 0, 0)), (32, (0, 0, 0))])
	kq(arm, "core", [(1, (0, 0, 0)), (16, (0.4, 0, 0.3)), (32, (0, 0, 0))])
	key_loc(arm, "root", [(1, (0, 0, 0)), (8, (0, 0, -0.04)), (18, (0, 0, 0.16)), (26, (0, 0, 0.02)), (32, (0, 0, 0))])


def gait_hover(arm):
	kq = model_export_lib.key_quat
	model_export_lib.make_action(arm, "idle")
	kq(arm, "robe", [(1, (0, 0, 0)), (24, (0.03, 0.02, 0)), (48, (0, 0, 0))])
	kq(arm, "hood", [(1, (0, 0, 0)), (16, (0, 0, 0.05)), (32, (0, 0.04, 0)), (48, (0, 0, 0))])
	key_loc(arm, "root", [(1, (0, 0, 0)), (24, (0, 0, 0.08)), (48, (0, 0, 0))])
	model_export_lib.make_action(arm, "walk")
	# Drifting: a forward lean, sleeves trailing, a slow bob. No legs to move,
	# so the readable motion is the robe sway and the height.
	kq(arm, "robe", [(1, (0.10, 0, 0)), (12, (0.18, 0, 0.05)), (24, (0.10, 0, 0)), (32, (0.18, 0, -0.05))])
	kq(arm, "sleeve_l", [(1, (0.1, 0, 0.15)), (12, (0.35, 0, 0.05)), (24, (0.1, 0, 0.15)), (32, (0.35, 0, 0.22))])
	kq(arm, "sleeve_r", [(1, (0.1, 0, -0.15)), (12, (0.35, 0, -0.22)), (24, (0.1, 0, -0.15)), (32, (0.35, 0, -0.05))])
	kq(arm, "hood", [(1, (0, 0, 0)), (16, (0.03, 0, 0.04)), (32, (0, 0, 0))])
	key_loc(arm, "root", [(1, (0, 0, 0)), (8, (0, 0, 0.10)), (16, (0, 0, 0)), (24, (0, 0, 0.10)), (32, (0, 0, 0))])


def gait_winged(arm):
	kq = model_export_lib.key_quat
	model_export_lib.make_action(arm, "idle")
	kq(arm, "body", [(1, (0, 0, 0)), (24, (0.03, 0, 0)), (48, (0, 0, 0))])
	kq(arm, "wing_l", [(1, (0, 0, 0.12)), (24, (0, 0, 0.20)), (48, (0, 0, 0.12))])
	kq(arm, "wing_r", [(1, (0, 0, -0.12)), (24, (0, 0, -0.20)), (48, (0, 0, -0.12))])
	kq(arm, "head", [(1, (0, 0, 0)), (18, (0, 0, 0.08)), (36, (0.04, 0, 0)), (48, (0, 0, 0))])
	model_export_lib.make_action(arm, "walk")
	# Flight: alternate a real downstroke with a glide, plus a body bob so the
	# locomotion reads even without a ground contact.
	kq(arm, "wing_l", [(1, (0, 0, 0.15)), (8, (0, 0, 0.75)), (16, (0, 0, 0.15)), (24, (0, 0, 0.60)), (32, (0, 0, 0.15))])
	kq(arm, "wing_r", [(1, (0, 0, -0.15)), (8, (0, 0, -0.75)), (16, (0, 0, -0.15)), (24, (0, 0, -0.60)), (32, (0, 0, -0.15))])
	kq(arm, "body", [(1, (0.06, 0, 0)), (16, (-0.02, 0, 0)), (32, (0.06, 0, 0))])
	kq(arm, "tail", [(1, (0, 0, 0.05)), (16, (0, 0, -0.08)), (32, (0, 0, 0.05))])
	key_loc(arm, "root", [(1, (0, 0, 0)), (8, (0, 0, 0.10)), (16, (0, 0, 0)), (24, (0, 0, 0.14)), (32, (0, 0, 0))])


GAITS = {
	"biped": lambda arm, heavy: gait_biped(arm, heavy),
	"quadruped": lambda arm, heavy: gait_quadruped(arm),
	"blob": lambda arm, heavy: gait_blob(arm),
	"hover": lambda arm, heavy: gait_hover(arm),
	"winged": lambda arm, heavy: gait_winged(arm),
}


def build_enemy(enemy_id):
	plan_name, palette_name, why = ROSTER[enemy_id]
	aset, scale, path = authored(enemy_id)
	expected = PLAN_FOR_SET.get(aset, "?")
	if expected == "?":
		raise SystemExit("[gen] REFUSED: '%s' authors animation_set '%s' and no plan maps it" % (enemy_id, aset))
	if expected is not None and expected != plan_name and not why:
		raise SystemExit(
			"[gen] REFUSED: '%s' authors animation_set '%s' (plan %s) but the roster says %s; "
			"either fix the table or record why the override is right" % (enemy_id, aset, expected, plan_name))
	if expected is None and not why:
		raise SystemExit("[gen] REFUSED: '%s' authors no animation_set, so its plan needs a recorded reason" % enemy_id)

	bones, parts, gait = PLANS[plan_name]
	pal = PALETTES[palette_name]
	bpy.ops.wm.read_factory_settings(use_empty=True)
	mats = {
		"pri": mat("pri_" + enemy_id, pal[0], 0.9),
		"sec": mat("sec_" + enemy_id, pal[1], 0.85),
		"acc": mat("acc_" + enemy_id, pal[2], 0.55, 0.15),
		"eye": mat("eye_" + enemy_id, pal[3], 0.25),
	}
	built = build_parts(parts, mats)
	arm = build_rig(bones)
	assign_weights(built, parts, arm)
	bpy.context.view_layer.objects.active = arm
	bpy.ops.object.mode_set(mode="POSE")
	GAITS[gait](arm, 1.0 if plan_name in ("troll", "construct") else 0.0)
	bpy.ops.object.mode_set(mode="OBJECT")
	out = os.path.join(OUT_DIR, "enemy_%s.glb" % enemy_id)
	model_export_lib.export_model(
		RIG, out, ["idle", "walk"],
		{"idle": 0.0, "walk": 1.6},
		base_out="/tmp/synmergia_models/_enemy_%s_base.glb" % enemy_id,
		clip_dir="/tmp/synmergia_models/_enemy_%s_clips" % enemy_id,
	)
	print("GEN_ENEMY_DONE %s plan=%s palette=%s authored_set=%s authored_scale=%s -> %s" % (
		enemy_id, plan_name, palette_name, aset or "(none)", scale, out))


def main():
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	names = [a for a in args if a in ROSTER] or list(ROSTER.keys())
	unknown = [a for a in args if a not in ROSTER]
	if unknown:
		raise SystemExit("[gen] REFUSED: not in the roster: %s" % ", ".join(unknown))
	os.makedirs(OUT_DIR, exist_ok=True)
	for name in names:
		build_enemy(name)
	print("GEN_ENEMY_ALL_DONE %d model(s)" % len(names))


main()
