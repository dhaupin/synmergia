# Synmergia procedural gear generator: the CANON-SIZED gear prototypes.
#
# WHY CANON SIZE: gear is authored ONCE against the canon rig and scaled per
# body at equip time by the gear-fit law (game/core/equipment/gear_mount.gd,
# ratios from game/data/body/profiles.json). One sword fits every species and
# both presentations -- there is no second sword per body type, which is the
# owner's design call (2026-12-05).
#
# The asset's ORIGIN IS THE ATTACH POINT: a weapon's origin is the grip, so
# mounting it on hand_r puts the grip in the hand; an armour piece's origin is
# its own centre, so mounting it on chest centres it on the chest. That is
# what lets the fit law be a single uniform scale.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_gear_models.py
#
# Deterministic; no rig, no clips -- gear is a static mesh.

import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib

OUT_DIR = os.path.join(_REPO_ROOT, "game", "data", "models", "gear")

# (part name, size (x, y, z), centre, palette key)
# Blender Z up, forward -Y; the glTF export turns +Z into the model's +Y.
SWORD = (
    ("grip", (0.045, 0.045, 0.15), (0, 0, 0.0), "leather"),
    ("pommel", (0.065, 0.065, 0.05), (0, 0, -0.095), "brass"),
    ("guard", (0.30, 0.05, 0.045), (0, 0, 0.095), "brass"),
    ("blade", (0.075, 0.022, 0.86), (0, 0, 0.555), "steel"),
)

ARMOR_CHEST = (
    ("breastplate", (0.40, 0.26, 0.24), (0, 0, 0), "steel"),
    ("gorget", (0.18, 0.18, 0.06), (0, 0, 0.14), "brass"),
    ("belt_strap", (0.36, 0.24, 0.05), (0, 0, -0.13), "leather"),
)

PALETTE = {
    "steel": ((0.62, 0.66, 0.72, 1.0), 0.35, 0.85),
    "brass": ((0.72, 0.58, 0.28, 1.0), 0.45, 0.80),
    "leather": ((0.26, 0.18, 0.12, 1.0), 0.95, 0.0),
}


def mat(name, color, rough, metal):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(name, size, loc, material):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2.0, size[1] / 2.0, size[2] / 2.0)
    o.data.materials.append(material)
    o.modifiers.new("EdgeSplit", "EDGE_SPLIT").split_angle = 0.5
    return o


def build(name, parts):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = {k: mat(k, *v) for k, v in PALETTE.items()}
    for part_name, size, loc, key in parts:
        box(part_name, size, loc, mats[key])
    out = os.path.join(OUT_DIR, name + ".glb")
    # export_model() expects a rig for clips; for a static mesh the base
    # export is the whole job, so call the exporter directly.
    bpy.ops.object.select_all(action="DESELECT")
    for ob in bpy.data.objects:
        if ob.type == "MESH":
            ob.select_set(True)
            bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        export_yup=True,
        export_animations=False,
        export_apply=True,
        export_skins=False,
        export_morph=False,
    )
    print("GEN_GEAR_DONE %s -> %s" % (name, out))


def main():
    build("gear_sword_canon", SWORD)
    build("gear_armor_chest_canon", ARMOR_CHEST)


main()
