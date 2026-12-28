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

Actor bodies (T097): a GLB with a skin or several part primitives takes the
actor path instead. Each part primitive is clustered on its own (same grid +
normal-group rule, a part is never merged into its neighbour), parts whose
largest bbox side is under --prune-below metres are dropped, and the
skeleton, skin, inverse bind matrices, materials, embedded textures and all
clips are kept, so the variant still animates on the same rig. JOINTS_0 /
WEIGHTS_0 follow the source vertex with the dominant weight; a part that
clustering leaves unchanged reuses its original accessors byte-for-byte.

Usage:
  python3 scripts/gen_model_lod.py game/data/models/markers/marker_moon_gate.glb \
      game/data/models/markers/marker_moon_gate_lod1.glb --grid 64
  python3 scripts/gen_model_lod.py game/data/models/markers/marker_ancient_door.glb \
      game/data/models/markers/marker_ancient_door_lod1.glb --grid 112 \
      --prune-below 0.22 \
      --keep-box -0.42,-0.86,0.20,0.42,0.80,0.30 \
      --keep-box -0.42,-0.86,-0.30,0.42,0.80,-0.20
  python3 scripts/gen_model_lod.py game/data/models/npcs/npc_guard_village.glb \
      game/data/models/npcs/npc_guard_village_lod1.glb --grid 16 --prune-below 0.12
"""
import copy
import json
import math
import struct
import sys

## Source normals in one cluster cell within this angle share one vertex
## (their mean). A box edge is 90 degrees, so flat faces stay flat.
NORMAL_GROUP_DEG = 30.0

COMP = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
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
    # Actor bodies (skinned kit parts, or a multi-part static mesh) take the
    # actor path below: per-part clustering that keeps the skin, skeleton and
    # clips. A single static mesh keeps the original single-mesh path.
    if js.get("skins") or len(meshes) != 1 or len(meshes[0].get("primitives", [])) != 1:
        if keep_boxes:
            raise SystemExit("--keep-box applies only to the single-mesh static path")
        decimate_actor(src, dst, grid, prune_below)
        return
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


def pack_vals(values, atype, ctype):
    fmt, _ = COMP[ctype]; nc = NCOMP[atype]
    if nc == 1:
        return b"".join(struct.pack("<" + fmt, v) for v in values)
    return b"".join(struct.pack("<" + fmt * nc, *v) for v in values)


class Packer:
    """Shared views per attribute kind + raw copies of untouched views."""
    def __init__(self):
        self.accs = []
        self.kinds = {}          # kind -> {"raw": bytearray, "seen": {key: acc_idx}, "target": int|None}
        self.acc_kind = {}       # acc idx -> kind
        self.raw_slots = {}      # acc idx -> old accessor idx
        self.raw_views = []      # list of (old bv idx) -> new view idx map
        self.view_map = {}
        self.finalized = False
        self.raw_cache = {}

    def shared_acc(self, kind, values, atype, ctype, target, minmax=False):
        k = self.kinds.setdefault(kind, {"raw": bytearray(), "seen": {}, "target": target})
        key = (atype, ctype, tuple(values))
        if key in k["seen"]:
            return k["seen"][key]
        raw = k["raw"]
        while len(raw) % 4:
            raw += b"\x00"
        off = len(raw)
        raw += pack_vals(values, atype, ctype)
        acc = {"bufferView": None, "byteOffset": off, "componentType": ctype, "count": len(values), "type": atype}
        if minmax:
            xs = [v[0] for v in values]; ys = [v[1] for v in values]; zs = [v[2] for v in values]
            acc["min"] = [min(xs), min(ys), min(zs)]; acc["max"] = [max(xs), max(ys), max(zs)]
        idx = len(self.accs); self.accs.append(acc); self.acc_kind[idx] = kind
        k["seen"][key] = idx
        return idx

    def raw_acc(self, old_idx):
        if old_idx in self.raw_cache:
            return self.raw_cache[old_idx]
        idx = len(self.accs); self.accs.append(None); self.raw_slots[idx] = old_idx
        self.raw_cache[old_idx] = idx
        return idx

    def raw_view(self, js, binc, old_bv):
        # allocate a view slot; bytes collected at finalize (needs js/binc)
        if old_bv in self.view_map:
            return self.view_map[old_bv]
        nv = len(self.view_map); self.view_map[old_bv] = nv
        self.raw_views.append(old_bv)
        return nv

    def finalize(self, js, binc):
        views = []; chunks = []; offset = 0

        def add_view(raw, target=None, stride=None):
            nonlocal offset
            while len(raw) % 4:
                raw += b"\x00"
            v = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
            if stride is not None: v["byteStride"] = stride
            if target is not None: v["target"] = target
            offset += len(raw); chunks.append(raw); views.append(v)
            return len(views) - 1

        kind_view = {}
        for kind, k in self.kinds.items():
            if k["raw"]:
                kind_view[kind] = add_view(bytes(k["raw"]), k["target"])
        for idx, kind in self.acc_kind.items():
            self.accs[idx]["bufferView"] = kind_view[kind]
        for idx, old_idx in self.raw_slots.items():
            acc = js["accessors"][old_idx]
            if "bufferView" in acc:
                self.raw_view(js, binc, acc["bufferView"])
        raw_view_ids = []
        for old_bv in self.raw_views:
            bv = js["bufferViews"][old_bv]
            start = bv.get("byteOffset", 0)
            raw = binc[start:start + bv["byteLength"]]
            raw_view_ids.append(add_view(bytes(raw), bv.get("target"), bv.get("byteStride")))
        for idx, old_idx in self.raw_slots.items():
            acc = js["accessors"][old_idx]
            if "bufferView" not in acc:
                self.accs[idx] = copy.deepcopy(acc)
            else:
                na = copy.deepcopy(acc)
                na["bufferView"] = raw_view_ids[self.view_map[acc["bufferView"]]]
                self.accs[idx] = na
        body = b"".join(chunks)
        while len(body) % 4:
            body += b"\x00"
        return self.accs, views, body


def cluster_prim(pos, nrm, joints, weights, uv, ind, cell, bmin):
    cos_group = math.cos(math.radians(NORMAL_GROUP_DEG))
    cells = {}; cell_p = []; cell_k = []; cell_of = [0] * len(pos)
    for i, p in enumerate(pos):
        key = (int((p[0] - bmin[0]) // cell), int((p[1] - bmin[1]) // cell), int((p[2] - bmin[2]) // cell))
        slot = cells.get(key)
        if slot is None:
            slot = len(cell_p); cells[key] = slot
            cell_p.append([0.0, 0.0, 0.0]); cell_k.append(0)
        a = cell_p[slot]; a[0] += p[0]; a[1] += p[1]; a[2] += p[2]; cell_k[slot] += 1
        cell_of[i] = slot
    cell_mean = [(c[0] / k, c[1] / k, c[2] / k) for c, k in zip(cell_p, cell_k)]
    groups = [[] for _ in cell_mean]
    corner_v = {}
    out_pos = []; out_grp = []

    def corner(i):
        s = corner_v.get(i)
        if s is not None: return s
        ci = cell_of[i]; ni = nrm[i]
        grp = None
        for cand in groups[ci]:
            gn = cand["n"]; gl = (gn[0]*gn[0] + gn[1]*gn[1] + gn[2]*gn[2]) ** 0.5
            if gl > 1e-12 and (gn[0]*ni[0] + gn[1]*ni[1] + gn[2]*ni[2]) / gl >= cos_group:
                grp = cand; break
        if grp is None:
            grp = {"n": [0.0, 0.0, 0.0], "v": len(out_pos), "src": i, "uv": [0.0, 0.0], "k": 0}
            groups[ci].append(grp); out_grp.append(grp); out_pos.append(cell_mean[ci])
        grp["n"][0] += ni[0]; grp["n"][1] += ni[1]; grp["n"][2] += ni[2]
        if uv is not None:
            grp["uv"][0] += uv[i][0]; grp["uv"][1] += uv[i][1]
        grp["k"] += 1
        if weights is not None and weights[i][0] > weights[grp["src"]][0]:
            grp["src"] = i
        corner_v[i] = grp["v"]
        return grp["v"]

    tri_out = []; seen = set()
    for k in range(0, len(ind), 3):
        a = corner(ind[k]); b = corner(ind[k+1]); c = corner(ind[k+2])
        if a == b or b == c or a == c: continue
        key = (a, b, c)
        if key in seen: continue
        seen.add(key); tri_out.append(key)
    if not tri_out:
        return None
    out_n = []
    for g in out_grp:
        n = g["n"]; l = (n[0]*n[0] + n[1]*n[1] + n[2]*n[2]) ** 0.5
        out_n.append((n[0]/l, n[1]/l, n[2]/l) if l > 1e-9 else (0.0, 0.0, 1.0))
    out_j = [joints[g["src"]] for g in out_grp] if joints is not None else None
    out_w = [weights[g["src"]] for g in out_grp] if weights is not None else None
    out_uv = [(g["uv"][0] / g["k"], g["uv"][1] / g["k"]) for g in out_grp] if uv is not None else None
    used = sorted({v for t in tri_out for v in t})
    cmap = {o: i for i, o in enumerate(used)}
    flat = [cmap[v] for t in tri_out for v in t]
    return {
        "used": used, "pos": [out_pos[v] for v in used], "nrm": [out_n[v] for v in used],
        "joints": [out_j[v] for v in used] if out_j is not None else None,
        "weights": [out_w[v] for v in used] if out_w is not None else None,
        "uv": [out_uv[v] for v in used] if out_uv is not None else None,
        "ind": flat, "tri_out": tri_out,
    }


def _close(a, b, eps=1e-5):
    return abs(a - b) <= eps


def is_untouched(res, pos, nrm, joints, weights, uv, ind):
    used = res["used"]
    if len(used) != len(pos) or len(res["tri_out"]) != len(ind) // 3:
        return False
    for k, o in enumerate(used):
        pa, pb = res["pos"][k], pos[o]
        if not (_close(pa[0], pb[0]) and _close(pa[1], pb[1]) and _close(pa[2], pb[2])): return False
        na, nb = res["nrm"][k], nrm[o]
        if not (_close(na[0], nb[0]) and _close(na[1], nb[1]) and _close(na[2], nb[2])): return False
        if joints is not None and tuple(res["joints"][k]) != tuple(joints[o]): return False
        if weights is not None and tuple(res["weights"][k]) != tuple(weights[o]): return False
    cmap = {o: i for i, o in enumerate(used)}
    mapped = [cmap[ind[i]] for i in range(len(ind))]
    flat = [v for t in res["tri_out"] for v in t]
    return mapped == flat


def decimate_actor(src, dst, grid, prune_below=0.0):
    """Actor-body LOD: per-part vertex clustering that keeps the rig.

    Every part primitive (each a skinned kit part, or a primitive of a
    multi-part static body) is clustered on its own: one vertex per (grid
    cell, normal group) with the normal-group rule the static path uses, so
    flat box faces stay flat and round parts (spheres, cylinders) lose
    segments. The cell is `--grid` cells along the body's longest bbox
    axis; parts whose largest bbox side is under `--prune-below` metres are
    dropped (at LOD range they read as specks). A part whose clustering
    changes nothing reuses its original interleaved accessors byte-for-byte.
    JOINTS_0 / WEIGHTS_0 are carried from the source vertex with the
    dominant weight, the skeleton, skin, inverse bind matrices, materials,
    embedded textures and every animation clip are preserved, so the
    variant still stands, walks and plays its clips on the same rig.
    """
    js, binc = load_glb(src)
    nodes = js["nodes"]; meshes = js["meshes"]
    xs0 = []; ys0 = []; zs0 = []; xs1 = []; ys1 = []; zs1 = []
    for n in nodes:
        if "mesh" not in n: continue
        for pr in meshes[n["mesh"]]["primitives"]:
            pa = js["accessors"][pr["attributes"]["POSITION"]]
            xs0.append(pa["min"][0]); ys0.append(pa["min"][1]); zs0.append(pa["min"][2])
            xs1.append(pa["max"][0]); ys1.append(pa["max"][1]); zs1.append(pa["max"][2])
    bmin = (min(xs0), min(ys0), min(zs0))
    body_ext = max(max(xs1) - bmin[0], max(ys1) - bmin[1], max(zs1) - bmin[2])
    cell = body_ext / float(grid)
    P = Packer()
    new_meshes = []; mesh_map = {}; drop_nodes = set()
    tris_before = tris_after = parts_before = parts_after = verts_before = verts_after = 0
    untouched = 0; dropped = 0; clustered = 0
    for ni, n in enumerate(nodes):
        if "mesh" not in n: continue
        old_m = meshes[n["mesh"]]
        new_prims = []
        for pr in old_m["primitives"]:
            parts_before += 1
            a = pr["attributes"]
            for attr in a:
                if attr not in ("POSITION", "NORMAL", "JOINTS_0", "WEIGHTS_0", "TEXCOORD_0"):
                    raise SystemExit("%s: attribute %s is not supported by the actor path" % (src, attr))
            pos = read_accessor(js, binc, a["POSITION"])[0]
            pa = js["accessors"][a["POSITION"]]
            part_size = max(pa["max"][k] - pa["min"][k] for k in range(3))
            ind = read_accessor(js, binc, pr["indices"])[0]
            tris_before += len(ind) // 3; verts_before += len(pos)
            if prune_below > 0.0 and part_size < prune_below:
                dropped += 1; continue
            nrm = read_accessor(js, binc, a["NORMAL"])[0] if "NORMAL" in a else None
            if nrm is None: nrm = [(0.0, 0.0, 1.0)] * len(pos)
            joints = read_accessor(js, binc, a["JOINTS_0"])[0] if "JOINTS_0" in a else None
            weights = read_accessor(js, binc, a["WEIGHTS_0"])[0] if "WEIGHTS_0" in a else None
            uv = read_accessor(js, binc, a["TEXCOORD_0"])[0] if "TEXCOORD_0" in a else None
            res = cluster_prim(pos, nrm, joints, weights, uv, ind, cell, bmin)
            if res is None:
                dropped += 1; continue
            if is_untouched(res, pos, nrm, joints, weights, uv, ind):
                untouched += 1
                np = {"attributes": {k: P.raw_acc(v) for k, v in a.items()}, "indices": P.raw_acc(pr["indices"]), "mode": 4}
                if "material" in pr: np["material"] = pr["material"]
                new_prims.append(np)
                tris_after += len(ind) // 3; verts_after += len(pos); parts_after += 1
                continue
            clustered += 1; parts_after += 1
            attr_acc = {}
            attr_acc["POSITION"] = P.shared_acc("pos", res["pos"], "VEC3", 5126, 34962, minmax=True)
            attr_acc["NORMAL"] = P.shared_acc("nrm", res["nrm"], "VEC3", 5126, 34962)
            if res["joints"] is not None:
                jt = js["accessors"][a["JOINTS_0"]]["componentType"]
                attr_acc["JOINTS_0"] = P.shared_acc("joints", res["joints"], "VEC4", jt, 34962)
            if res["weights"] is not None:
                wt = js["accessors"][a["WEIGHTS_0"]]["componentType"]
                vals = res["weights"]
                if wt != 5126:
                    if wt in (5121, 5123):
                        mx = 255 if wt == 5121 else 65535
                        vals = [tuple(int(round(x * mx)) for x in w) for w in vals]
                attr_acc["WEIGHTS_0"] = P.shared_acc("weights", vals, "VEC4", wt, 34962)
            if res["uv"] is not None:
                attr_acc["TEXCOORD_0"] = P.shared_acc("uv", res["uv"], "VEC2", 5126, 34962)
            mi = max(res["ind"]) if res["ind"] else 0
            itype = 5123 if mi <= 65535 else 5125
            idx_acc = P.shared_acc("idx", res["ind"], "SCALAR", itype, 34963)
            np = {"attributes": attr_acc, "indices": idx_acc, "mode": 4}
            if "material" in pr: np["material"] = pr["material"]
            new_prims.append(np)
            tris_after += len(res["ind"]) // 3; verts_after += len(res["pos"])
        if not new_prims:
            drop_nodes.add(ni)
        else:
            mesh_map[n["mesh"]] = len(new_meshes)
            nm = {"primitives": new_prims}
            if "name" in old_m: nm["name"] = old_m["name"]
            new_meshes.append(nm)
    # Nodes an animation channel targets must survive (keep them as empty roots
    # when every primitive on them was clustered away).
    protected = set()
    for a2 in js.get("animations", []):
        for c in a2["channels"]:
            protected.add(c["target"]["node"])
    for ni2 in list(drop_nodes):
        if ni2 in protected:
            drop_nodes.discard(ni2)
    new_skins = []
    for sk in js.get("skins", []):
        ns = dict(sk)
        if "inverseBindMatrices" in sk:
            ns["inverseBindMatrices"] = P.raw_acc(sk["inverseBindMatrices"])
        new_skins.append(ns)
    new_images = []
    for img in js.get("images", []):
        nimg = dict(img)
        if "bufferView" in img:
            nimg["bufferView"] = P.raw_view(js, binc, img["bufferView"])
        new_images.append(nimg)
    new_anims = []
    for a2 in js.get("animations", []):
        na = {"name": a2.get("name", ""), "samplers": [], "channels": []}
        for s in a2["samplers"]:
            ns = dict(s); ns["input"] = P.raw_acc(s["input"]); ns["output"] = P.raw_acc(s["output"])
            na["samplers"].append(ns)
        for c in a2["channels"]:
            na["channels"].append({"sampler": c["sampler"], "target": dict(c["target"])})
        new_anims.append(na)
    accs, views, body = P.finalize(js, binc)
    keep = [i for i in range(len(nodes)) if i not in drop_nodes]
    remap = {old: new for new, old in enumerate(keep)}
    new_nodes = []
    for old in keep:
        nn = copy.deepcopy(nodes[old])
        if "children" in nn:
            nn["children"] = [remap[c] for c in nn["children"] if c in remap]
            if not nn["children"]: del nn["children"]
        if "mesh" in nn:
            if nn["mesh"] in mesh_map:
                nn["mesh"] = mesh_map[nn["mesh"]]
            else:
                del nn["mesh"]
                nn.pop("skin", None)
        new_nodes.append(nn)
    new_scenes = []
    for sc in js["scenes"]:
        ns = copy.deepcopy(sc)
        ns["nodes"] = [remap[x] for x in sc["nodes"] if x in remap]
        new_scenes.append(ns)
    for sk in new_skins:
        if "joints" in sk: sk["joints"] = [remap[j] for j in sk["joints"]]
        if "skeleton" in sk and sk["skeleton"] in remap: sk["skeleton"] = remap[sk["skeleton"]]
    for a2 in new_anims:
        for c in a2["channels"]:
            c["target"]["node"] = remap[c["target"]["node"]]
    out = {}
    for k in js:
        if k in ("accessors", "bufferViews", "buffers", "meshes", "nodes", "scenes", "skins", "animations", "images", "scene"):
            continue
        out[k] = copy.deepcopy(js[k])
    out["asset"] = dict(js.get("asset", {}))
    out["asset"]["generator"] = "scripts/gen_model_lod.py (actor grid %d%s)" % (grid, (", prune < %.2f m" % prune_below) if prune_below > 0 else "")
    out["scene"] = js.get("scene", 0)
    out["scenes"] = new_scenes
    out["nodes"] = new_nodes
    out["meshes"] = new_meshes
    if new_skins: out["skins"] = new_skins
    if new_images: out["images"] = new_images
    if new_anims: out["animations"] = new_anims
    out["accessors"] = accs
    out["bufferViews"] = views
    out["buffers"] = [{"byteLength": len(body)}]
    jraw = json.dumps(out, separators=(",", ":")).encode("utf-8")
    jraw += b" " * ((4 - len(jraw) % 4) % 4)
    total = 12 + 8 + len(jraw) + 8 + len(body)
    with open(dst, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<II", len(jraw), 0x4E4F534A)); f.write(jraw)
        f.write(struct.pack("<II", len(body), 0x004E4942)); f.write(body)
    print("%s -> %s: grid=%d prune=%.2f tris %d -> %d (-%.1f%%) verts %d -> %d parts %d -> %d (untouched %d clustered %d dropped %d) %d -> %d bytes" % (
        src.split("/")[-1], dst.split("/")[-1], grid, prune_below, tris_before, tris_after,
        100.0 * (tris_before - tris_after) / max(tris_before, 1), verts_before, verts_after, parts_before, parts_after,
        untouched, clustered, dropped, len(open(src, "rb").read()), total))
    return tris_before, tris_after, parts_before, parts_after, total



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
