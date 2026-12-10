# Synmergia procedural gear generator: CANON-SIZED gear, authored as DATA.
#
# WHY DATA: gear is authored ONCE against the canon rig and scaled per body at
# equip time by the gear-fit law (game/core/equipment/gear_mount.gd, ratios from
# game/data/body/profiles.json). One sword fits every species and both
# presentations -- there is no second sword per body type, which is the owner's
# design call (2026-12-05). The SHAPES are the same kind of content: every part's
# size, offset and material is a row in
# `game/data/models/gear/gear_parts.json`, and this script is only the builder.
# A new piece is a record edit, not a code edit -- and the gate
# (`game/tests/test_gear_models.gd`) reads that SAME record to check the mesh
# against its authored intent, so the table cannot drift from what ships.
#
# The asset's ORIGIN IS THE ATTACH POINT: a weapon's origin is the grip, so
# mounting it on hand_r puts the grip in the hand; an armour piece's origin is
# its own centre, so mounting it on chest centres it on the chest. That is what
# lets the fit law be a single uniform scale.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_gear_models.py
#   blender --background --factory-startup --python scripts/gen_gear_models.py -- gear_helm_canon
#
# Deterministic; no rig, no clips -- gear is a static mesh.

import json
import os
import sys

import bpy

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib  # noqa: F401  (kept: the one exporter lives there)

OUT_DIR = os.path.join(_REPO_ROOT, "game", "data", "models", "gear")
RECORD = os.path.join(OUT_DIR, "gear_parts.json")


def mat(name, color):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = tuple(color)
    # A steel piece reads shiny, leather reads dull; the palette carries only
    # colour, so the roughness pair lives here rather than as a fifth column
    # nobody would tune.
    metal = 0.0 if name in ("leather", "cloth") else 0.8
    bsdf.inputs["Roughness"].default_value = 0.9 if metal == 0.0 else 0.4
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(name, size, loc, material):
    # `size` is the cube's EDGE, so the object scale IS the authored dimension.
    # (The older generators halve it, on the assumption that the primitive is a
    # 2 m cube; a 0.40 m breastplate then measures 0.20 and every number in the
    # record is a lie. Gear is authored in metres and must measure metres.)
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0], size[1], size[2])
    o.data.materials.append(material)
    o.modifiers.new("EdgeSplit", "EDGE_SPLIT").split_angle = 0.5
    return o


def built_extent(parts):
    """The axis-aligned extent of the authored parts, in Blender axes."""
    lo = [1e9, 1e9, 1e9]
    hi = [-1e9, -1e9, -1e9]
    for p in parts:
        for axis in range(3):
            half = float(p["size"][axis]) / 2.0
            centre = float(p["at"][axis])
            lo[axis] = min(lo[axis], centre - half)
            hi[axis] = max(hi[axis], centre + half)
    return (hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2])


def build(asset, palette):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = {k: mat(k, v) for k, v in palette.items()}
    for part in asset["parts"]:
        key = str(part["mat"])
        if key not in mats:
            raise SystemExit("REFUSED: part '%s' names palette entry '%s' that the record does not define"
                             % (part["name"], key))
        box(str(part["name"]), part["size"], part["at"], mats[key])
    out = os.path.join(OUT_DIR, str(asset["id"]) + ".glb")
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
    # Blender X/Y/Z -> glTF X/Z/Y: the exporter turns +Z up into the model's +Y.
    ext = built_extent(asset["parts"])
    declared = asset.get("declared_m", {})
    print("GEN_GEAR_DONE %-26s -> %s  built x=%.3f y=%.3f z=%.3f  declared x=%.3f y=%.3f z=%.3f"
          % (asset["id"], out, ext[0], ext[2], ext[1],
             float(declared.get("x", 0.0)), float(declared.get("y", 0.0)), float(declared.get("z", 0.0))))


def main():
    with open(RECORD, "r", encoding="utf-8") as fh:
        rec = json.load(fh)
    palette = rec.get("palette", {})
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    assets = [a for a in rec.get("assets", []) if not wanted or str(a.get("id")) in wanted]
    if not assets:
        raise SystemExit("REFUSED: no gear asset matched %s" % (wanted or "<all>"))
    for asset in assets:
        build(asset, palette)
    print("GEN_GEAR_TOTAL %d asset(s)" % len(assets))


main()
