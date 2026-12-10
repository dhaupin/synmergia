# Render the EXPORTED glb (not the generator's live scene) so a receipt shows
# the asset the game actually loads. Cycles on CPU: EEVEE needs a display.
#
# Usage:
#   blender --background --factory-startup --python scripts/render_glb.py -- \
#       <in.glb> <out.png> [distance] [height]
#
# This file is a PREVIEW, not a verdict. `scripts/check_glb_render_frame.py`
# is the gate: it renders the same way and then measures the drawn pixels
# against the vertices the file stores, so "the body looks wrong" becomes a
# number instead of an opinion.
#
# Two defects this preview carried until round 50:
#
#   1. FRAMING counted every MESH in `bpy.data.objects`. Blender's glTF
#      importer parks a bone-shape icosphere (2 m across, at the origin) in
#      its own `glTF_not_exported` collection, so the bounds were the union of
#      the body and that sphere: the ground plane landed at z = -1.0 instead
#      of the feet, and the body drew a metre above its own shadow. Bounds now
#      come from the body objects only.
#   2. The bounds read `ob.bound_box`, which is the UNDEFORMED local box of a
#      skinned mesh. A posed body was framed as if it stood at rest. Bounds now
#      come from the evaluated (deformed) geometry.
#
# The drawn pixels are what a reader trusts, so `check_glb_render_frame.py`
# projects each part's stored vertices through this same camera and asserts
# the ink sits inside them. A preview that scatters a body cannot pass it.

import importlib
import math
import os
import sys

import bpy

# Blender's glTF importer parks non-exported helpers (bone shapes) here. They
# must never be framed, lit or counted: they are not part of the asset.
IMPORT_HELPER_COLLECTION = "glTF_not_exported"

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


def _mathutils():
    return importlib.import_module("mathutils")


def body_meshes():
    """Mesh objects that belong to the asset (helpers excluded)."""
    out = []
    for ob in bpy.data.objects:
        if ob.type != "MESH":
            continue
        if any(c.name == IMPORT_HELPER_COLLECTION for c in ob.users_collection):
            continue
        out.append(ob)
    return out


def evaluated_bounds(objects):
    """World bounds of the DEFORMED body at the current frame."""
    Vector = _mathutils().Vector
    depsgraph = bpy.context.evaluated_depsgraph_get()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for ob in objects:
        ev = ob.evaluated_get(depsgraph)
        mesh = ev.to_mesh()
        matrix = ev.matrix_world
        for vert in mesh.vertices:
            world = matrix @ vert.co
            for i in range(3):
                lo[i] = min(lo[i], world[i])
                hi[i] = max(hi[i], world[i])
        ev.to_mesh_clear()
    return lo, hi


def stored_bounds(objects):
    """World bounds of the vertices exactly as the file stores them.

    `ob.data.vertices` is the imported mesh BEFORE the armature modifier, so
    this is the file's own geometry. The gap between this and the evaluated
    body is what the preview would hide if it drew the wrong thing.
    """
    Vector = _mathutils().Vector
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for ob in objects:
        matrix = ob.matrix_world
        for vert in ob.data.vertices:
            world = matrix @ vert.co
            for i in range(3):
                lo[i] = min(lo[i], world[i])
                hi[i] = max(hi[i], world[i])
    return lo, hi


def stage_scene(lo, hi, dist, height, cast_shadows=True):
    """Ground, two lights and a camera aimed at the body's own mid height.

    A fixed tilt cropped the head on a 1.8 m figure and let a 2 m spear leave
    the frame, so the camera looks at the body's mid point and the framing
    size comes from the body's own span.
    """
    Vector = _mathutils().Vector
    mid = Vector(((lo[0] + hi[0]) / 2.0, (lo[1] + hi[1]) / 2.0, (lo[2] + hi[2]) / 2.0))
    span = max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2])

    # Ground plane under the body's FEET, not under an imported helper.
    bpy.ops.mesh.primitive_plane_add(size=max(8.0, span * 4), location=(0, 0, lo[2]))
    ground = bpy.context.active_object
    ground.name = "preview_ground"
    mat = bpy.data.materials.new("m_ground")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.18, 0.16, 0.13, 1.0)
    ground.data.materials.append(mat)

    bpy.ops.object.light_add(type="SUN", location=(3, -4, 6))
    sun = bpy.context.active_object
    sun.data.energy = 4.0
    sun.data.use_shadow = cast_shadows
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))

    bpy.ops.object.light_add(type="AREA", location=(-2.5, -3, 2.5))
    fill = bpy.context.active_object
    fill.data.energy = 200
    fill.data.size = 4
    fill.data.use_shadow = cast_shadows
    fill.rotation_euler = (math.radians(65), 0, math.radians(-45))

    bpy.ops.object.camera_add(location=(dist * 0.5, -dist, mid[2] + height))
    cam = bpy.context.active_object
    direction = mid - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = 55
    bpy.context.scene.camera = cam
    return cam, ground


def configure_render(res_x, res_y, samples):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.image_settings.file_format = "PNG"
    scene.world = bpy.data.worlds.new("w")
    scene.world.use_nodes = True
    node = scene.world.node_tree.nodes["Background"]
    node.inputs[0].default_value = (0.10, 0.11, 0.14, 1.0)
    node.inputs[1].default_value = 1.0
    return scene


def import_body(path, pose="rest"):
    """Import a GLB for a receipt.

    pose="rest" clears every imported action and mutes the NLA tracks the
    importer builds. Without it the preview draws whatever frame the scene
    sits on (frame 1 of the first imported clip), so a receipt of a BIND was
    actually a receipt of one pose: measured on the guard, the animated frame
    moved the spear far enough to put 9.0 % of the body's ink outside the
    boxes its stored vertices occupy. pose="animated" keeps the clip.
    """
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.abspath(path))
    if pose == "rest":
        for ob in bpy.data.objects:
            if ob.type == "ARMATURE":
                # Clearing the action does NOT clear the pose: the bones keep
                # the values the importer's last evaluation wrote. Reset them.
                for pbone in ob.pose.bones:
                    pbone.matrix_basis.identity()
            if ob.animation_data is None:
                continue
            ob.animation_data.action = None
            for track in ob.animation_data.nla_tracks:
                track.mute = True
    bpy.context.view_layer.update()
    return body_meshes()


def main(argv):
    src = argv[0]
    out = argv[1]
    dist = float(argv[2]) if len(argv) > 2 else 4.6
    height = float(argv[3]) if len(argv) > 3 else 1.0

    meshes = import_body(src)

    if not meshes:
        raise SystemExit("render_glb: no body mesh in " + src)
    lo, hi = evaluated_bounds(meshes)
    slo, shi = stored_bounds(meshes)
    print("BOUNDS lo=%s hi=%s" % (tuple(round(v, 3) for v in lo), tuple(round(v, 3) for v in hi)))
    print("STORED lo=%s hi=%s" % (tuple(round(v, 3) for v in slo), tuple(round(v, 3) for v in shi)))
    print("BODY_SPAN=%.3f GROUND_Z=%.3f PARTS=%d" % (max(hi[2] - lo[2], hi[0] - lo[0], hi[1] - lo[1]), lo[2], len(meshes)))

    stage_scene(lo, hi, dist, height)
    scene = configure_render(900, 1100, 48)
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    scene.render.filepath = os.path.abspath(out)
    bpy.ops.render.render(write_still=True)
    print("GLB_RENDER_OUT=" + os.path.abspath(out))
    # Named refusal. Blender's glTF importer rebuilds a skinned mesh from the
    # inverse bind, so this picture CANNOT show a wrong bind: a body whose
    # binds are 1.4 m off draws exactly like a sound one (measured, round 50).
    # Say so on every run, because a receipt that is quoted for the wrong
    # claim is worse than no receipt.
    print(
        "BIND_NOT_SHOWN: this preview draws the vertices the importer rebuilt from the "
        "inverse bind, so it cannot judge a bind. The bind gate is "
        "scripts/check_glb_render_frame.py (pixels vs the file's POSITION accessors) "
        "and game/tests/probe_npc_bodies_bounds.gd (GLB joint x bind == identity)."
    )


if __name__ == "__main__":
    _argv = sys.argv
    _rest = _argv[_argv.index("--") + 1:] if "--" in _argv else []
    if not _rest:
        raise SystemExit("usage: blender -b --factory-startup --python scripts/render_glb.py -- <in.glb> <out.png> [distance] [height]")
    main(_rest)
