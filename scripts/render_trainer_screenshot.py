# Render a static design receipt for the academy trainer body.
#
# WHY STATIC: a glTF re-import of the SHIPPED blacksmith model renders its
# parts separated by the same gap (measured 2026-12-10), so the importer
# doubles each node transform and a re-import render is not a picture of the
# game body. The trustworthy static view is the generator's own build with the
# armature modifier OFF: the authored silhouette, at the authored heights.
# The ASSEMBLED .glb is proven numerically instead (probe_trainer_model's AABB
# leg: 1.85 m tall, 0.80 m wide).
#
# Cycles on CPU: EEVEE/Workbench need a display and die headless.
#
# Usage:
#   blender --background --factory-startup --python scripts/render_trainer_screenshot.py

import bpy
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, "gen_trainer_model.py")
SHOT_PATH = os.path.join(os.path.dirname(HERE), "artifacts", "models",
                         "npc_academy_trainer.png")


def _load_build_section():
    """Exec everything before the build call site: functions + palette only.
    __file__ is set to the generator so its repo-root path resolves."""
    src = open(GEN, encoding="utf-8").read().split("parts = build_body()")[0]
    scope = globals()
    scope["__file__"] = GEN
    exec(compile(src, GEN, "exec"), scope)


def _mat(name, color, rough=0.85, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def _stage():
    bpy.ops.mesh.primitive_plane_add(size=12, location=(0, 0, 0))
    ground = bpy.context.active_object
    ground.name = "ground"
    ground.data.materials.append(_mat("m_ground", (0.18, 0.16, 0.13, 1.0), rough=1.0))

    bpy.ops.object.light_add(type="SUN", location=(3, -4, 6))
    sun = bpy.context.active_object
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))

    bpy.ops.object.light_add(type="AREA", location=(-2.5, -3, 2.5))
    fill = bpy.context.active_object
    fill.data.energy = 120
    fill.data.size = 3
    fill.rotation_euler = (math.radians(65), 0, math.radians(-45))

    bpy.ops.object.camera_add(location=(1.6, -3.6, 1.4))
    cam = bpy.context.active_object
    cam.rotation_euler = (math.radians(84), 0, math.radians(24))
    cam.data.lens = 55
    bpy.context.scene.camera = cam


def _render(out_path):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 32
    sc.cycles.use_denoising = False
    sc.render.resolution_x = 800
    sc.render.resolution_y = 1000
    sc.render.image_settings.file_format = "PNG"
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    bg = sc.world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.09, 0.10, 0.13, 1.0)
    bg.inputs[1].default_value = 1.0
    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
    sc.render.filepath = out_path
    bpy.ops.render.render(write_still=True)
    print("SCREENSHOT_OUT=" + os.path.abspath(out_path))


def main():
    _load_build_section()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scope = globals()
    scope["MAT_JERKIN"] = _mat("m_jerkin", COL_JERKIN, rough=0.92)
    scope["MAT_JERKIN_DARK"] = _mat("m_jerkin_dark", COL_JERKIN_DARK, rough=0.95)
    scope["MAT_WRAP"] = _mat("m_wrap", COL_WRAP, rough=0.98)
    scope["MAT_SKIN"] = _mat("m_skin", COL_SKIN, rough=0.7)
    scope["MAT_LEATHER"] = _mat("m_leather", COL_LEATHER, rough=0.85)
    scope["MAT_STEEL"] = _mat("m_steel", COL_STEEL, rough=0.4, metal=0.85)
    scope["MAT_TEAL"] = _mat("m_teal", COL_TEAL, rough=0.35)
    scope["MAT_HAIR"] = _mat("m_hair", COL_HAIR, rough=0.9)

    parts = build_body()
    arm = build_rig()
    pose_arm(arm)
    assign_weights(parts, arm)
    # The bind pose is baked into the rest by pose_arm, so the parts already
    # stand posed; removing the modifier shows them where the export puts them.
    for p in parts:
        for m in list(p.modifiers):
            if m.type == "ARMATURE":
                p.modifiers.remove(m)
    _stage()
    # NOTE: never call this OUT -- the generator's own OUT global is exec'd
    # into this module and names the shipped .glb.
    _render(SHOT_PATH)


main()
