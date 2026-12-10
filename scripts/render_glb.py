# Render the EXPORTED glb (not the generator's live scene) so a receipt shows
# the asset the game actually loads. Cycles on CPU: EEVEE needs a display.
#
# Usage:
#   blender --background --factory-startup --python scripts/render_glb.py -- \
#       <in.glb> <out.png> [distance] [height]

import math
import os
import sys

import bpy

argv = sys.argv
rest = argv[argv.index("--") + 1:] if "--" in argv else []
src = rest[0]
out = rest[1]
dist = float(rest[2]) if len(rest) > 2 else 4.6
height = float(rest[3]) if len(rest) > 3 else 1.0

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.abspath(src))

# Frame the imported body: bounds from every mesh, camera on -Y.
lo = [1e9, 1e9, 1e9]
hi = [-1e9, -1e9, -1e9]
for ob in bpy.data.objects:
    if ob.type != "MESH":
        continue
    for corner in ob.bound_box:
        w = ob.matrix_world @ __import__("mathutils").Vector(corner)
        for i in range(3):
            lo[i] = min(lo[i], w[i])
            hi[i] = max(hi[i], w[i])
print("BOUNDS lo=%s hi=%s" % (lo, hi))
mid = [(lo[i] + hi[i]) / 2.0 for i in range(3)]
span = max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2])

# Ground plane under the body.
bpy.ops.mesh.primitive_plane_add(size=max(8.0, span * 4), location=(0, 0, lo[2]))
ground = bpy.context.active_object
gm = bpy.data.materials.new("m_ground")
gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.18, 0.16, 0.13, 1.0)
ground.data.materials.append(gm)

bpy.ops.object.light_add(type="SUN", location=(3, -4, 6))
sun = bpy.context.active_object
sun.data.energy = 4.0
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
bpy.ops.object.light_add(type="AREA", location=(-2.5, -3, 2.5))
fill = bpy.context.active_object
fill.data.energy = 200
fill.data.size = 4
fill.rotation_euler = (math.radians(65), 0, math.radians(-45))

bpy.ops.object.camera_add(location=(dist * 0.5, -dist, mid[2] + height))
cam = bpy.context.active_object
# Aim the camera at the body's mid height: a fixed tilt cropped the head on
# a 1.8 m figure and let a 2 m spear leave the frame.
direction = __import__("mathutils").Vector((mid[0], mid[1], mid[2])) - cam.location
cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
cam.data.lens = 55
bpy.context.scene.camera = cam

sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 48
sc.cycles.use_denoising = False
sc.render.resolution_x = 900
sc.render.resolution_y = 1100
sc.render.image_settings.file_format = "PNG"
sc.world = bpy.data.worlds.new("w")
sc.world.use_nodes = True
bg = sc.world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.10, 0.11, 0.14, 1.0)
bg.inputs[1].default_value = 1.0

os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
print("GLB_RENDER_OUT=" + os.path.abspath(out))
