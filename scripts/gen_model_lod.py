#!/usr/bin/env python3
"""gen_model_lod.py -- build a decimated `_lod1.glb` variant of a single-mesh GLB.

The LOD chain law lives in `ModelData` (#196): the record names the variants
and the distances at which they take over, and the consumer (`MarkerBody` /
`enemy.gd`) only flips visibility. This script is the offline half: it reads
one shipped GLB that carries ONE mesh with ONE primitive (POSITION, NORMAL,
TANGENT, COLOR_0, u16/u32 indices -- the shape `scripts/gen_marker_models_blender.py`
writes) and writes a vertex-clustered copy next to it.

Vertex clustering: every vertex snaps to a grid cell of `--grid` cells along
the longest bounding-box axis; a cell keeps one vertex at the mean position.
Normals are kept apart: source normals in one cell that differ by more than
30 degrees get their own vertex (mean normal, mean tangent, first colour),
so a flat box face keeps its face normal at a shared edge instead of
averaging it with the side or bevel faces (averaging tilted the ancient
door's front faces away from the sun and darkened `_lod1` at the switch).
Smooth curves within 30 degrees still average to one normal. Triangles that
collapse onto repeated cells are dropped, and duplicate triangles are kept
once. No skin, no animation: the markers are static bodies; enemies keep
their own LOD path.

Detail prune (optional, for carved bodies whose look lives in a few narrow
features): before clustering, welded connected components (boxes/prisms the
generator emitted) whose largest bounding-box side is under `--prune-below`
metres are dropped -- at the LOD distance those read as specks. A component
whose centre lies inside a `--keep-box` region is exempt, so the feature a
reader must still see (the ancient door's grille bars) survives at the finer
grid while the dressing and micro-carving around it go.

Usage:
  python3 scripts/gen_model_lod.py game/data/models/markers/marker_moon_gate.glb \
      game/data/models/markers/marker_moon_gate_lod1.glb --grid 64
  python3 scripts/gen_model_lod.py game/data/models/markers/marker_ancient_door.glb \
      game/data/models/markers/marker_ancient_door_lod1.glb --grid 112 \
      --prune-below 0.22 \
      --keep-box -0.42,-0.86,0.20,0.42,0.80,0.30 \
      --keep-box -0.42,-0.86,-0.30,0.42,0.80,-0.20
"""
import json
import math
import struct
import sys

## Source normals in one cluster cell within this angle share one vertex
## (their mean). A box edge is 90 degrees, so flat faces stay flat.
NORMAL_GROUP_DEG = 30.0

COMP = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
INT_TYPE = {1: 5121, 2: 5123, 4: 5125}


def load_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError("not a GLB: %s" % path)
    js = None
    binc = b""
    off = 12
    while off < length:
        clen, ctype = struct.unpack_from("<II", data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8"))
        elif ctype == 0x004E4942:
            binc = chunk
    if js is None:
        raise ValueError("no JSON chunk: %s" % path)
    return js, binc


def read_accessor(js, binc, idx):
    acc = js["accessors"][idx]
    bv = js["bufferViews"][acc["bufferView"]]
    fmt, csize = COMP[acc["componentType"]]
    nc = NCOMP[acc["type"]]
    count = acc["count"]
    base = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = bv.get("byteStride", nc * csize)
    out = []
    for i in range(count):
        row = struct.unpack_from("<" + fmt * nc, binc, base + i * stride)
        out.append(row if nc > 1 else row[0])
    return out, acc["type"], acc["componentType"]


def pad4(buf):
    while len(buf) % 4:
        buf += b"\x00"
    return buf


def write_glb(path, arrays, indices, node_name, generator):
    """arrays: dict attr -> (values, type, componentType); indices: list[int]."""
    chunks = []
    views = []
    accessors = []
    offset = 0

    def add_view(raw, target=None):
        nonlocal offset
        raw = pad4(raw)
        view = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
        if target is not None:
            view["target"] = target
        offset += len(raw)
        chunks.append(raw)
        views.append(view)
        return len(views) - 1

    attr_acc = {}
    for attr in ("POSITION", "NORMAL", "TANGENT", "COLOR_0"):
        if attr not in arrays:
            continue
        vals, atype, ctype = arrays[attr]
        fmt, csize = COMP[ctype]
        nc = NCOMP[atype]
        raw = b"".join(struct.pack("<" + fmt * nc, *v) for v in vals)
        view = add_view(raw, 34962)
        acc = {"bufferView": view, "componentType": ctype, "count": len(vals), "type": atype}
        if attr == "POSITION":
            xs = [v[0] for v in vals]
            ys = [v[1] for v in vals]
            zs = [v[2] for v in vals]
            acc["min"] = [min(xs), min(ys), min(zs)]
            acc["max"] = [max(xs), max(ys), max(zs)]
        accessors.append(acc)
        attr_acc[attr] = len(accessors) - 1
    if len(indices) <= 65535:
        # max index decides the component type
        pass
    max_i = max(indices) if indices else 0
    itype = 5123 if max_i <= 65535 else 5125
    ifmt, isize = COMP[itype]
    iview = add_view(b"".join(struct.pack("<" + ifmt, i) for i in indices), 34963)
    accessors.append({"bufferView": iview, "componentType": itype, "count": len(indices), "type": "SCALAR"})
    idx_acc = len(accessors) - 1
    body = b"".join(chunks)
    js = {
        "asset": {"generator": generator, "version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": node_name}],
        "meshes": [{"primitives": [{"attributes": attr_acc, "indices": idx_acc, "mode": 4}]}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(body)}],
    }
    jraw = json.dumps(js, separators=(",", ":")).encode("utf-8")
    jraw += b" " * ((4 - len(jraw) % 4) % 4)
    total = 12 + 8 + len(jraw) + 8 + len(body)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<II", len(jraw), 0x4E4F534A))
        f.write(jraw)
        f.write(struct.pack("<II", len(body), 0x004E4942))
        f.write(body)


def _in_box(center, box):
    return (box[0] <= center[0] <= box[3] and box[1] <= center[1] <= box[4]
            and box[2] <= center[2] <= box[5])


def weld_components(pos, tris, weld=0.0001):
    """Connected components of the triangle soup, vertices welded by position.

    Returns a list of (triangle_indices, centre, size) per component, where
    centre/size describe the component's axis-aligned bounding box.
    """
    inv = 1.0 / weld
    key_to_w = {}
    wid = []
    for p in pos:
        k = (int(round(p[0] * inv)), int(round(p[1] * inv)), int(round(p[2] * inv)))
        slot = key_to_w.get(k)
        if slot is None:
            slot = len(key_to_w)
            key_to_w[k] = slot
        wid.append(slot)
    parent = list(range(len(key_to_w)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for t in tris:
        ra = find(wid[t[0]])
        rb = find(wid[t[1]])
        if ra != rb:
            parent[ra] = rb
        rb = find(wid[t[1]])
        rc = find(wid[t[2]])
        if rb != rc:
            parent[rb] = rc
    groups = {}
    for ti, t in enumerate(tris):
        groups.setdefault(find(wid[t[0]]), []).append(ti)
    out = []
    for root in groups:
        xs = []
        ys = []
        zs = []
        for ti in groups[root]:
            for v in tris[ti]:
                p = pos[v]
                xs.append(p[0])
                ys.append(p[1])
                zs.append(p[2])
        center = ((min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5, (min(zs) + max(zs)) * 0.5)
        size = (max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
        out.append((groups[root], center, size))
    return out


def decimate(src, dst, grid, prune_below=0.0, keep_boxes=()):
    js, binc = load_glb(src)
    meshes = js.get("meshes", [])
    if len(meshes) != 1 or len(meshes[0]["primitives"]) != 1:
        raise SystemExit("%s: expected ONE mesh with ONE primitive (got %d meshes)" % (src, len(meshes)))
    if js.get("skins"):
        raise SystemExit("%s: skinned model; this tool is for static single-mesh props" % src)
    prim = meshes[0]["primitives"][0]
    attrs = prim["attributes"]
    pos, _, _ = read_accessor(js, binc, attrs["POSITION"])
    nrm, _, _ = read_accessor(js, binc, attrs["NORMAL"])
    tan, _, _ = read_accessor(js, binc, attrs["TANGENT"])
    col, _, _ = read_accessor(js, binc, attrs["COLOR_0"])
    ind, _, _ = read_accessor(js, binc, prim["indices"])
    n_in = len(pos)
    tris_all = [(ind[i], ind[i + 1], ind[i + 2]) for i in range(0, len(ind), 3)]
    tris_in = len(tris_all)
    tris = tris_all
    if prune_below > 0.0:
        comps = weld_components(pos, tris_all)
        keep_idx = []
        dropped = 0
        dropped_tris = 0
        for tl, center, size in comps:
            if max(size) < prune_below and not any(_in_box(center, b) for b in keep_boxes):
                dropped += 1
                dropped_tris += len(tl)
                continue
            keep_idx.extend(tl)
        keep_idx.sort()
        tris = [tris_all[i] for i in keep_idx]
        print("  prune < %.2f m: dropped %d of %d components (%d tris), kept %d of %d tris" % (
            prune_below, dropped, len(comps), dropped_tris, len(tris), tris_in))
    used_in = sorted({v for t in tris for v in t})
    xs = [pos[v][0] for v in used_in]
    ys = [pos[v][1] for v in used_in]
    zs = [pos[v][2] for v in used_in]
    bmin = (min(xs), min(ys), min(zs))
    ext = (max(xs) - bmin[0], max(ys) - bmin[1], max(zs) - bmin[2])
    extent = max(ext)
    cell = extent / float(grid)
    cos_group = math.cos(math.radians(NORMAL_GROUP_DEG))
    cells = {}
    cell_of = {}
    cell_p = []
    cell_k = []
    for i in used_in:
        p = pos[i]
        key = (int((p[0] - bmin[0]) // cell), int((p[1] - bmin[1]) // cell), int((p[2] - bmin[2]) // cell))
        slot = cells.get(key)
        if slot is None:
            slot = len(cell_p)
            cells[key] = slot
            cell_p.append([0.0, 0.0, 0.0])
            cell_k.append(0)
        acc = cell_p[slot]
        acc[0] += p[0]
        acc[1] += p[1]
        acc[2] += p[2]
        cell_k[slot] += 1
        cell_of[i] = slot
    cell_mean = [(c[0] / k, c[1] / k, c[2] / k) for c, k in zip(cell_p, cell_k)]
    # One output vertex per (cell, normal group).
    groups = [[] for _ in cell_mean]
    corner_v = {}
    out_grp = []
    out_pos = []
    out_col = []

    def corner_vertex(i):
        slot = corner_v.get(i)
        if slot is not None:
            return slot
        ci = cell_of[i]
        ni = nrm[i]
        grp = None
        for cand in groups[ci]:
            gn = cand["n"]
            gl = (gn[0] * gn[0] + gn[1] * gn[1] + gn[2] * gn[2]) ** 0.5
            if gl > 1e-12 and (gn[0] * ni[0] + gn[1] * ni[1] + gn[2] * ni[2]) / gl >= cos_group:
                grp = cand
                break
        if grp is None:
            grp = {"n": [0.0, 0.0, 0.0], "t": [0.0, 0.0, 0.0], "w": float(tan[i][3]), "v": len(out_pos)}
            groups[ci].append(grp)
            out_grp.append(grp)
            out_pos.append(cell_mean[ci])
            out_col.append(tuple(col[i]))
        grp["n"][0] += ni[0]
        grp["n"][1] += ni[1]
        grp["n"][2] += ni[2]
        grp["t"][0] += tan[i][0]
        grp["t"][1] += tan[i][1]
        grp["t"][2] += tan[i][2]
        slot = grp["v"]
        corner_v[i] = slot
        return slot

    # remap triangles, drop degenerate and duplicate ones
    tri_out = []
    seen = set()
    for t in tris:
        a = corner_vertex(t[0])
        b = corner_vertex(t[1])
        c = corner_vertex(t[2])
        if a == b or b == c or a == c:
            continue
        key = (a, b, c)
        if key in seen:
            continue
        seen.add(key)
        tri_out.append(key)
    out_nrm = []
    out_tan = []
    for k in range(len(out_pos)):
        n = tuple(out_grp[k]["n"])
        nl = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]) ** 0.5
        out_nrm.append((n[0] / nl, n[1] / nl, n[2] / nl) if nl > 1e-9 else (0.0, 0.0, 1.0))
        tg = tuple(out_grp[k]["t"])
        tl = (tg[0] * tg[0] + tg[1] * tg[1] + tg[2] * tg[2]) ** 0.5
        if tl > 1e-9:
            out_tan.append((tg[0] / tl, tg[1] / tl, tg[2] / tl, out_grp[k]["w"]))
        else:
            out_tan.append((1.0, 0.0, 0.0, out_grp[k]["w"]))
    used = sorted({v for tri in tri_out for v in tri})
    compact = {old: new for new, old in enumerate(used)}
    out_pos = [out_pos[v] for v in used]
    out_nrm = [out_nrm[v] for v in used]
    out_tan = [out_tan[v] for v in used]
    out_col = [out_col[v] for v in used]
    indices = [compact[v] for tri in tri_out for v in tri]
    arrays = {
        "POSITION": (out_pos, "VEC3", 5126),
        "NORMAL": (out_nrm, "VEC3", 5126),
        "TANGENT": (out_tan, "VEC4", 5126),
        "COLOR_0": (out_col, "VEC4", 5126),
    }
    node_name = js["nodes"][0].get("name", "Body") if js.get("nodes") else "Body"
    gen = "scripts/gen_model_lod.py (grid %d" % grid
    if prune_below > 0.0:
        gen += ", prune < %.2f m" % prune_below
    gen += ")"
    write_glb(dst, arrays, indices, node_name, gen)
    print("%s -> %s: grid=%d tris %d -> %d (-%.1f%%), verts %d -> %d (-%.1f%%), %d -> %d bytes" % (
        src.split("/")[-1], dst.split("/")[-1], grid, tris_in, len(tri_out),
        100.0 * (tris_in - len(tri_out)) / max(tris_in, 1), n_in, len(out_pos),
        100.0 * (n_in - len(out_pos)) / max(n_in, 1),
        len(open(src, "rb").read()), len(open(dst, "rb").read())))


def main(argv):
    if len(argv) < 3:
        raise SystemExit(__doc__)
    src, dst = argv[1], argv[2]
    grid = 48
    prune_below = 0.0
    keep_boxes = []
    args = argv[3:]
    while args:
        a = args.pop(0)
        if a == "--grid":
            grid = int(args.pop(0))
        elif a == "--prune-below":
            prune_below = float(args.pop(0))
        elif a == "--keep-box":
            vals = [float(x) for x in args.pop(0).split(",")]
            if len(vals) != 6:
                raise SystemExit("--keep-box needs x0,y0,z0,x1,y1,z1")
            keep_boxes.append(tuple(vals))
        else:
            raise SystemExit("unknown arg %s" % a)
    decimate(src, dst, grid, prune_below, keep_boxes)


if __name__ == "__main__":
    main(sys.argv)
