# Judge a GLB preview by its PIXELS, not by an opinion.
#
# The law this gate holds: a preview of a body must draw that body where the
# FILE stores it. "Where the file stores it" means the POSITION accessors in
# the GLB -- read here directly, not through Blender.
#
# Why the file's own data and not the imported mesh: Blender's glTF importer
# REBUILDS a skinned mesh into the bind pose (measured in round 50: shifting
# every inverseBindMatrices entry by 1.4 m moved the imported vertices by
# 1.400 m and left the drawn picture identical in shape). So a preview can
# never show a wrong inverse bind by eye, and a check that compared ink with
# the imported vertices would pass a body whose bind is metres wrong. The
# pixel check catches it anyway, because the ink lands where the import put
# it, not where the file's POSITION accessors are.
#
# How it measures (no guessing):
#   1. import the GLB exactly as `scripts/render_glb.py` does (rest pose) and
#      stage it with the same function;
#   2. give every part a pure emission material and render one sample: the
#      body's ink is then exact, and sampling noise cannot be mistaken for
#      geometry (a difference of two 8-sample renders put 7-38 % of the frame
#      "outside the body", which was the noise);
#   3. project every part's POSITION vertices from the file through the same
#      camera and require the ink to sit inside those boxes (plus a margin);
#   4. `--control` builds the failure on purpose: a copy of the body with every
#      inverse bind shifted 1.4 m, which the gate must REFUSE.
#
# Usage (five bodies plus the control, one command):
#   blender --background --factory-startup --python scripts/check_glb_render_frame.py -- \
#       game/data/models/npcs/npc_guard_village.glb ... \
#       --control game/data/models/npcs/npc_guard_village.glb
#
# Exit 0 only when every body passes and the control is refused.

import os
import struct
import sys
import tempfile

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_glb as rg  # noqa: E402  (the path must be set first)

RES_X = 400
RES_Y = 480
MARGIN_PX = 8
# A body's ink may not stray outside the boxes its own stored vertices occupy.
MAX_OUTSIDE_FRACTION = 0.01
# The ink must fill the projected box to within this fraction on each side.
MAX_BOX_SLACK = 0.04
CONTROL_SHIFT_M = 1.4
# The probe material is pure emission, so extra samples buy antialiasing, not
# brightness: at 1 sample a thin part can break into two islands on a jagged
# edge, which would over-count the pieces of a sound body.
PROBE_SAMPLES = 8


def _read_vec3(js, bin_data, accessor):
    """A float VEC3 accessor's values, honouring bufferView stride."""
    if accessor.get("type") != "VEC3" or accessor.get("componentType") != 5126:
        raise SystemExit("check_glb_render_frame: POSITION is not a float VEC3")
    view = js["bufferViews"][accessor["bufferView"]]
    offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    stride = view.get("byteStride") or 12
    out = []
    for i in range(accessor["count"]):
        out.append(struct.unpack_from("<3f", bin_data, offset + i * stride))
    return out


def file_positions(path):
    """Per-mesh-node POSITION vertices, in Blender's Z-up frame.

    glTF is Y-up: (x, y, z)_gltf -> (x, -z, y)_blender, the same conversion
    the importer applies. A mesh node that carries its own transform is
    refused by name rather than approximated: the exported bodies bake their
    transforms, so a transformed mesh node means the reader's assumption
    broke, not that the body moved.
    """
    import model_export_lib as lib
    js, bin_data = lib._read_glb(path)
    out = {}
    for index, node in enumerate(js.get("nodes", [])):
        if "mesh" not in node:
            continue
        for key in ("translation", "rotation", "scale", "matrix"):
            if key in node:
                raise SystemExit(
                    "check_glb_render_frame: mesh node '%s' carries a %s transform; "
                    "this reader assumes baked transforms" % (node.get("name", index), key)
                )
        points = []
        for prim in js["meshes"][node["mesh"]]["primitives"]:
            points.extend(_read_vec3(js, bin_data, js["accessors"][prim["attributes"]["POSITION"]]))
        out[node.get("name", "node%d" % index)] = [(p[0], -p[2], p[1]) for p in points]
    return out


def _load_pixels(path):
    img = bpy.data.images.load(path, check_existing=False)
    pixels = list(img.pixels)
    bpy.data.images.remove(img)
    return pixels


def _probe_material():
    """A pure emission material: every covered pixel is red at ANY sample
    count, so the body's ink is exact."""
    mat = bpy.data.materials.new("m_frame_probe")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    emit = nodes.new("ShaderNodeEmission")
    emit.inputs[0].default_value = (1.0, 0.0, 0.0, 1.0)
    emit.inputs[1].default_value = 1.0
    out = nodes.new("ShaderNodeOutputMaterial")
    mat.node_tree.links.new(emit.outputs[0], out.inputs[0])
    return mat


def _mask_pixels(path):
    """Red pixels of the probe pass, row-major from the BOTTOM of the image."""
    pixels = _load_pixels(path)
    return [pixels[i] > 0.5 for i in range(0, len(pixels), 4)]


def _islands(mask):
    """4-connected ink islands, largest first, in pixels.

    A body drawn as one figure is one island. This number is what an eyeball
    used to guess at: the parts of a block body can leave real air between
    them, and only a count says how much. It is REPORTED, never failed on:
    the gap is an authored-look question, not a renderer question.
    """
    seen = bytearray(len(mask))
    sizes = []
    for start in range(len(mask)):
        if not mask[start] or seen[start]:
            continue
        stack = [start]
        seen[start] = 1
        size = 0
        while stack:
            i = stack.pop()
            size += 1
            row, col = divmod(i, RES_X)
            if col > 0 and mask[i - 1] and not seen[i - 1]:
                seen[i - 1] = 1
                stack.append(i - 1)
            if col < RES_X - 1 and mask[i + 1] and not seen[i + 1]:
                seen[i + 1] = 1
                stack.append(i + 1)
            if row > 0 and mask[i - RES_X] and not seen[i - RES_X]:
                seen[i - RES_X] = 1
                stack.append(i - RES_X)
            if row < RES_Y - 1 and mask[i + RES_X] and not seen[i + RES_X]:
                seen[i + RES_X] = 1
                stack.append(i + RES_X)
        sizes.append(size)
    return sorted(sizes, reverse=True)


def _project(scene, cam, world):
    from bpy_extras.object_utils import world_to_camera_view
    co = world_to_camera_view(scene, cam, world)
    return co.x * RES_X, (1.0 - co.y) * RES_Y, co.z


def _part_boxes(positions, scene, cam):
    """Screen box (name, x0, y0, x1, y1) of each part's FILE vertices."""
    Vector = _mathutils().Vector
    boxes = []
    for name, points in positions.items():
        xs = []
        ys = []
        for point in points:
            px, py, depth = _project(scene, cam, Vector(point))
            if depth <= 0.0:
                continue
            xs.append(px)
            ys.append(py)
        if xs:
            boxes.append((name, min(xs), min(ys), max(xs), max(ys)))
    return boxes


def _mathutils():
    import importlib
    return importlib.import_module("mathutils")


def _import_drift(parts, positions):
    """How far the IMPORTED mesh sits from the file's own vertices.

    Near zero for a sound body. The importer corrects a wrong bind, so this
    number is where a broken bind would hide: it is reported, and the pixel
    test is what refuses."""
    from mathutils import Vector
    worst = (0.0, "")
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for ob in parts:
        points = positions.get(ob.name)
        if not points:
            continue
        file_lo = [min(p[i] for p in points) for i in range(3)]
        file_hi = [max(p[i] for p in points) for i in range(3)]
        file_c = Vector(((file_lo[0] + file_hi[0]) / 2, (file_lo[1] + file_hi[1]) / 2, (file_lo[2] + file_hi[2]) / 2))
        ev = ob.evaluated_get(depsgraph)
        mesh = ev.to_mesh()
        if not mesh.vertices:
            ev.to_mesh_clear()
            continue
        verts = [ev.matrix_world @ v.co for v in mesh.vertices]
        lo = [min(v[i] for v in verts) for i in range(3)]
        hi = [max(v[i] for v in verts) for i in range(3)]
        drawn_c = Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2))
        ev.to_mesh_clear()
        d = (file_c - drawn_c).length
        if d > worst[0]:
            worst = (d, ob.name)
    return worst


def _inside_any(px, py, boxes):
    for _name, x0, y0, x1, y1 in boxes:
        if x0 <= px <= x1 and y0 <= py <= y1:
            return True
    return False


def measure(path):
    positions = file_positions(path)
    parts = rg.import_body(path)
    if not parts:
        return {"path": path, "ok": False, "reason": "no body mesh"}
    lo, hi = rg.evaluated_bounds(parts)
    cam, ground = rg.stage_scene(lo, hi, 4.6, 1.0, cast_shadows=False)
    scene = rg.configure_render(RES_X, RES_Y, PROBE_SAMPLES)

    # The probe pass: body is pure emission, nothing else is in the scene.
    probe = _probe_material()
    for ob in parts:
        ob.data.materials.clear()
        ob.data.materials.append(probe)
    ground.hide_render = True
    for ob in list(bpy.data.objects):
        if ob.type == "LIGHT":
            bpy.data.objects.remove(ob, do_unlink=True)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.0

    tmp = tempfile.mkdtemp(prefix="glb_frame_")
    body_png = os.path.join(tmp, "body.png")
    scene.render.filepath = body_png
    bpy.ops.render.render(write_still=True)

    mask = _mask_pixels(body_png)
    ink = sum(1 for m in mask if m)
    if ink == 0:
        return {"path": path, "ok": False, "reason": "no ink drawn"}

    boxes = _part_boxes(positions, scene, cam)
    padded = [(n, x0 - MARGIN_PX, y0 - MARGIN_PX, x1 + MARGIN_PX, y1 + MARGIN_PX) for n, x0, y0, x1, y1 in boxes]

    outside = 0
    ink_x0 = ink_y0 = 1e9
    ink_x1 = ink_y1 = -1e9
    # `mask` is bottom-up: index = row * width + col.
    for row in range(RES_Y):
        base = row * RES_X
        for col in range(RES_X):
            if not mask[base + col]:
                continue
            px, py = col + 0.5, RES_Y - row - 0.5
            if not _inside_any(px, py, padded):
                outside += 1
            ink_x0 = min(ink_x0, px)
            ink_x1 = max(ink_x1, px)
            ink_y0 = min(ink_y0, py)
            ink_y1 = max(ink_y1, py)

    bx0 = min(b[1] for b in boxes)
    by0 = min(b[2] for b in boxes)
    bx1 = max(b[3] for b in boxes)
    by1 = max(b[4] for b in boxes)

    outside_fraction = outside / float(ink)
    slack = max(
        (ink_x0 - bx0) / float(RES_X),
        (ink_y0 - by0) / float(RES_Y),
        (bx1 - ink_x1) / float(RES_X),
        (by1 - ink_y1) / float(RES_Y),
    )
    drift, drift_part = _import_drift(parts, positions)
    islands = _islands(mask)
    ok = outside_fraction <= MAX_OUTSIDE_FRACTION and slack <= MAX_BOX_SLACK
    return {
        "path": path,
        "ok": ok,
        "parts": len(parts),
        "ink": ink,
        "islands": len(islands),
        "biggest_island_share": round(islands[0] / float(ink), 3) if islands else 0.0,
        "outside_fraction": round(outside_fraction, 5),
        "slack": round(slack, 5),
        "import_drift": round(drift, 4),
        "import_drift_part": drift_part,
        "ink_box": [round(ink_x0, 1), round(ink_y0, 1), round(ink_x1, 1), round(ink_y1, 1)],
        "file_box": [round(bx0, 1), round(by0, 1), round(bx1, 1), round(by1, 1)],
        "png": body_png,
    }


def scatter_copy(src, dst, shift_m=CONTROL_SHIFT_M):
    """Write a copy whose inverse binds are shifted: the round-48 defect.

    The file's POSITION vertices do not move; only the skin does. The importer
    rebuilds the mesh from that skin, so the drawn body moves and the gate
    must refuse it.
    """
    import model_export_lib as lib
    js, bin_data = lib._read_glb(src)
    bin_data = bytearray(bin_data)
    shifted = 0
    for skin in js.get("skins", []):
        accessor = js["accessors"][skin["inverseBindMatrices"]]
        view = js["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        for k in range(accessor["count"]):
            # glTF matrices are column-major: element 13 is the Y translation.
            at = offset + k * 64 + 13 * 4
            value = struct.unpack_from("<f", bin_data, at)[0]
            struct.pack_into("<f", bin_data, at, value + shift_m)
            shifted += 1
    lib._write_glb(dst, js, bytes(bin_data))
    return shifted


def main(argv):
    paths = []
    control = None
    i = 0
    while i < len(argv):
        if argv[i] == "--control":
            i += 1
            control = argv[i]
        else:
            paths.append(argv[i])
        i += 1

    results = [measure(path) for path in paths]

    control_row = None
    if control:
        tmp = tempfile.mkdtemp(prefix="glb_control_")
        bad = os.path.join(tmp, "scattered_" + os.path.basename(control))
        shifted = scatter_copy(control, bad)
        print("CONTROL built %s (inverse binds shifted %.2f m, %d matrices)" % (bad, CONTROL_SHIFT_M, shifted))
        control_row = measure(bad)
        control_row["path"] = "CONTROL " + os.path.basename(control)

    failures = 0
    for row in results:
        if not row.get("ok"):
            failures += 1
    if control_row is not None and control_row.get("ok"):
        # A gate that cannot fail is not a gate.
        failures += 1

    for row in results + ([control_row] if control_row else []):
        print(
            "FRAME %-34s ok=%-5s parts=%-3s ink=%-6s outside=%.3f slack=%.3f import_vs_file=%.3f islands=%-3s biggest=%.3f"
            % (
                os.path.basename(row["path"]),
                row.get("ok"),
                row.get("parts", "-"),
                row.get("ink", "-"),
                row.get("outside_fraction", -1.0),
                row.get("slack", -1.0),
                row.get("import_drift", -1.0),
                row.get("islands", "-"),
                row.get("biggest_island_share", -1.0),
            )
        )
        if row.get("reason"):
            print("      refused: %s" % row["reason"])
    print("RESULT %s failures=%d" % ("PASS" if failures == 0 else "FAIL", failures))
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    _argv = sys.argv
    _rest = _argv[_argv.index("--") + 1:] if "--" in _argv else []
    if not _rest:
        raise SystemExit(
            "usage: blender -b --factory-startup --python scripts/check_glb_render_frame.py -- <glb>... [--control <glb>]"
        )
    sys.exit(main(_rest))
