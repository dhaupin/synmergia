# Synmergia procedural model generator: The Forest Devourer (enemy_void_lord).
#
# Sculpted faithfully from the canon concept art
# (labs/art-direction.md sec. 8.2 / 8.11):
#   - Hunched colossal faceted stone-hull golem (#7f8580 / #666b66)
#   - Thick draped violet mycelium mantle over shoulders & back (#7654b0 / #8a63c4)
#   - Protruding broken stone monolith spires rising through the mantle
#   - Glowing magenta hostile eye slits & crisp hex-crack fissures (#e030b0, <1% area)
#   - Massive gnarled root-wrapped claw forearms & huge curved talons (#544232)
#   - Stout planted bent legs with broad clawed root-feet grounded at z = 0
#   - Hovering beveled hex-plate shards tethered by curved dark cables
#
# Preserves EXACT rig name (rig_enemy), 7-bone hierarchy
# (root -> robe -> chest -> {hood -> halo, sleeve_l, sleeve_r}),
# scale contract (height ~1.74 m * record scale 2.0 = ~3.5 m boss),
# and idle/walk NLA clip slots (0.0 / 1.6 s) matching shipped enemy_void_lord.glb.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_forest_devourer_model.py
#
# Deterministic: no rng anywhere; same input -> same .glb geometry.

import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix, Euler

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "enemies", "enemy_void_lord.glb")
RIG = "rig_enemy"


def _srgb_to_linear(c):
    if c <= 0.04045:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def hex_rgba(h, alpha=1.0):
    h = h.lstrip("#")
    r = _srgb_to_linear(int(h[0:2], 16) / 255.0)
    g = _srgb_to_linear(int(h[2:4], 16) / 255.0)
    b = _srgb_to_linear(int(h[4:6], 16) / 255.0)
    return (r, g, b, alpha)


# Canon Forest Devourer palette (labs/art-direction.md + concept art)
COL_STONE = hex_rgba("#7f8580")       # primary weathered stone hull
COL_STONE_DARK = hex_rgba("#606560")  # lower plates, shadowed bevels, talons
COL_STONE_HI = hex_rgba("#929892")    # exposed upper facets / hex shards
COL_CORE = hex_rgba("#2f2d30")        # recessed joints, waist core, jaw cavity
COL_MYC_MAIN = hex_rgba("#7552b0")    # violet mycelium mantle body
COL_MYC_HI = hex_rgba("#8a63c4")      # raised fungal folds & spore bumps
COL_MYC_DARK = hex_rgba("#523980")    # deep underhangs & hanging tendrils
COL_ROOT = hex_rgba("#504030")        # gnarled wrapping roots
COL_ROOT_DARK = hex_rgba("#382b20")   # secondary deep roots & underbark
COL_CABLE = hex_rgba("#242828")       # curved dark tether cables
COL_MAGENTA = hex_rgba("#e030b0")     # hostile eyes + hairline hex-crack accents
COL_CRACK_DARK = hex_rgba("#242225")  # dark fissure outlines beside cracks


def make_mat(name, color, rough=0.86, metal=0.0, emission=None, emission_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emission is not None and emission_strength > 0.0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = emission
            bsdf.inputs["Emission Strength"].default_value = emission_strength
        elif "Emission" in bsdf.inputs:
            bsdf.inputs["Emission"].default_value = emission
            if "Emission Strength" in bsdf.inputs:
                bsdf.inputs["Emission Strength"].default_value = emission_strength
    return m


def _norm_weights(wdict):
    clean = {k: float(v) for k, v in wdict.items() if v > 1e-4}
    total = sum(clean.values())
    if total <= 1e-6:
        return {"root": 1.0}
    return {k: v / total for k, v in clean.items()}


def _basis_from_dir(d):
    fwd = d.normalized()
    ref = Vector((0, 0, 1)) if abs(fwd.z) < 0.92 else Vector((1, 0, 0))
    side = fwd.cross(ref).normalized()
    up = side.cross(fwd).normalized()
    return side, up, fwd


def _catmull_point(p0, p1, p2, p3, t):
    t2 = t * t
    t3 = t2 * t
    return 0.5 * (
        (2.0 * p1)
        + (-p0 + p2) * t
        + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
        + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
    )


class DevourerBuilder:
    def __init__(self, materials):
        self.materials = materials
        self.mat_idx = {m.name: i for i, m in enumerate(materials)}
        self.bm = bmesh.new()
        self.weights = []

    def _add_vert(self, co, wdict):
        v = self.bm.verts.new(Vector(co))
        self.weights.append(_norm_weights(wdict))
        return v

    def _face(self, verts, mat_name, smooth=False):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        f.material_index = self.mat_idx[mat_name]
        f.smooth = smooth
        return f

    def add_beveled_block(self, center, size, rot_deg, wdict, mat_name, bevel=0.025,
                          taper_top=(1.0, 1.0), taper_bot=(1.0, 1.0), bevel_mat=None, smooth=False):
        """Faceted stone plate block with crisp chamfered bevel edges & optional taper."""
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        sx, sy, sz = size
        for v in tmp.verts:
            tx, ty = taper_top if v.co.z > 0 else taper_bot
            v.co.x *= sx * tx
            v.co.y *= sy * ty
            v.co.z *= sz
        if bevel > 0.0:
            bmesh.ops.bevel(
                tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                affect="EDGES", clamp_overlap=True,
            )
        rmat = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix()
        vmap = {}
        cvec = Vector(center)
        for tv in tmp.verts:
            vmap[tv.index] = self._add_vert(cvec + rmat @ tv.co, wdict)
        for tf in tmp.faces:
            # Original 6 faces have larger area than narrow bevel chamfers
            m = mat_name
            if bevel_mat and len(tf.verts) == 4:
                # detect narrow chamfer strips heuristically
                ls = [e.calc_length() for e in tf.edges]
                if min(ls) < bevel * 1.9:
                    m = bevel_mat
            self._face([vmap[tv.index] for tv in tf.verts], m, smooth=smooth)
        tmp.free()

    def add_hex_prism(self, center, radius, thickness, rot_deg, wdict, mat_name,
                      bevel=0.014, edge_mat=None, smooth=False):
        """Clean chamfered hexagonal stone plate/shard or monolith pillar."""
        tmp = bmesh.new()
        bmesh.ops.create_cone(
            tmp, cap_ends=True, cap_tris=False, segments=6,
            radius1=radius, radius2=radius * 0.96, depth=thickness,
        )
        if bevel > 0.0:
            bmesh.ops.bevel(
                tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                affect="EDGES", clamp_overlap=True,
            )
        rmat = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix()
        vmap = {}
        cvec = Vector(center)
        for tv in tmp.verts:
            vmap[tv.index] = self._add_vert(cvec + rmat @ tv.co, wdict)
        for tf in tmp.faces:
            m = mat_name
            if edge_mat and len(tf.verts) == 4:
                ls = [e.calc_length() for e in tf.edges]
                if min(ls) < bevel * 2.0:
                    m = edge_mat
            self._face([vmap[tv.index] for tv in tf.verts], m, smooth=smooth)
        tmp.free()

    def add_organic_blob(self, center, radii, rot_deg, wdict, mat_name,
                         segs=10, rings=7, lump_amp=0.14, lump_freq=2.7, smooth=True):
        """Sculpted bumpy fungal/mycelium lobe or organic mass."""
        rmat = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix()
        cvec = Vector(center)

        def _pt(theta, phi):
            sp, cp = math.sin(phi), math.cos(phi)
            d = Vector((sp * math.cos(theta), sp * math.sin(theta), cp))
            lump = 1.0 + lump_amp * (
                0.6 * math.sin(d.x * lump_freq * 2.1 + d.y * lump_freq * 1.4)
                + 0.4 * math.cos(d.z * lump_freq * 1.8 - d.x * lump_freq * 1.6)
            )
            p = Vector((radii[0] * d.x * lump, radii[1] * d.y * lump, radii[2] * d.z * lump))
            return cvec + rmat @ p

        v_top = self._add_vert(_pt(0.0, 0.0), wdict)
        v_bot = self._add_vert(_pt(0.0, math.pi), wdict)
        vrings = []
        for ri in range(1, rings):
            phi = math.pi * ri / rings
            ring = []
            for si in range(segs):
                th = 2.0 * math.pi * si / segs
                ring.append(self._add_vert(_pt(th, phi), wdict))
            vrings.append(ring)

        for si in range(segs):
            sn = (si + 1) % segs
            self._face([v_top, vrings[0][si], vrings[0][sn]], mat_name, smooth=smooth)
            self._face([v_bot, vrings[-1][sn], vrings[-1][si]], mat_name, smooth=smooth)
        for ri in range(len(vrings) - 1):
            for si in range(segs):
                sn = (si + 1) % segs
                self._face([vrings[ri][si], vrings[ri + 1][si], vrings[ri + 1][sn], vrings[ri][sn]],
                           mat_name, smooth=smooth)

    def add_tube(self, points, radii, wdict, mat_name, segs=6, cap_start=True,
                 cap_end=True, smooth=True, wdicts=None):
        """Swept tube along 3D polyline (for roots, cables, tendrils, talons)."""
        vrings = []
        npts = len(points)
        prev_side = None
        for i, p in enumerate(points):
            p = Vector(p)
            if i == 0:
                tangent = Vector(points[1]) - p
            elif i == npts - 1:
                tangent = p - Vector(points[-2])
            else:
                tangent = Vector(points[i + 1]) - Vector(points[i - 1])
            if tangent.length < 1e-6:
                tangent = Vector((0, 0, 1))
            tangent.normalize()
            if prev_side is None:
                side, up, _ = _basis_from_dir(tangent)
            else:
                side = prev_side - tangent * prev_side.dot(tangent)
                if side.length < 1e-4:
                    side, up, _ = _basis_from_dir(tangent)
                else:
                    side.normalize()
                    up = side.cross(tangent).normalized()
            prev_side = side
            r = radii[i] if isinstance(radii, (list, tuple)) else radii
            rx, ry = (r[0], r[1]) if isinstance(r, (list, tuple)) else (r, r)
            wd = wdicts[i] if wdicts is not None else wdict
            ring = []
            for si in range(segs):
                ang = 2.0 * math.pi * si / segs
                co = p + side * (math.cos(ang) * rx) + up * (math.sin(ang) * ry)
                ring.append(self._add_vert(co, wd))
            vrings.append(ring)

        for i in range(npts - 1):
            r0, r1 = vrings[i], vrings[i + 1]
            for si in range(segs):
                sn = (si + 1) % segs
                self._face([r0[si], r0[sn], r1[sn], r1[si]], mat_name, smooth=smooth)
        if cap_start:
            c0 = sum((v.co for v in vrings[0]), Vector()) / segs
            wd0 = wdicts[0] if wdicts is not None else wdict
            vc = self._add_vert(c0, wd0)
            for si in range(segs):
                sn = (si + 1) % segs
                self._face([vc, vrings[0][sn], vrings[0][si]], mat_name, smooth=smooth)
        if cap_end:
            cl = sum((v.co for v in vrings[-1]), Vector()) / segs
            wdl = wdicts[-1] if wdicts is not None else wdict
            vc = self._add_vert(cl, wdl)
            for si in range(segs):
                sn = (si + 1) % segs
                self._face([vc, vrings[-1][si], vrings[-1][sn]], mat_name, smooth=smooth)

    def add_spline_tube(self, ctrl_pts, r_start, r_end, steps, wdict, mat_name,
                        segs=6, smooth=True, droop=0.0):
        pts = [Vector(p) for p in ctrl_pts]
        if len(pts) < 2:
            return
        padded = [pts[0] + (pts[0] - pts[1])] + pts + [pts[-1] + (pts[-1] - pts[-2])]
        sampled = []
        radii = []
        total_segs = len(pts) - 1
        for k in range(steps + 1):
            u = k / steps
            seg_f = u * total_segs
            si = min(int(seg_f), total_segs - 1)
            t = seg_f - si
            p = _catmull_point(padded[si], padded[si + 1], padded[si + 2], padded[si + 3], t)
            if droop != 0.0:
                p.z -= droop * math.sin(math.pi * u)
            sampled.append(p)
            radii.append(r_start + (r_end - r_start) * u)
        self.add_tube(sampled, radii, wdict, mat_name, segs=segs, smooth=smooth)

    def add_crack_strip(self, p_start, p_end, normal, width, wdict, mat_name="m_magenta"):
        """Thin raised glowing magenta fissure ribbon sitting snugly on a stone plate."""
        a = Vector(p_start)
        b = Vector(p_end)
        n = Vector(normal).normalized()
        d = (b - a)
        if d.length < 1e-5:
            return
        side = d.normalized().cross(n).normalized() * (width * 0.5)
        lift = n * 0.008
        v = [
            self._add_vert(a - side + lift, wdict),
            self._add_vert(a + side + lift, wdict),
            self._add_vert(b + side + lift, wdict),
            self._add_vert(b - side + lift, wdict),
        ]
        self._face(v, mat_name, smooth=False)

    def add_crack_polyline(self, pts, normal, width, wdict, mat_name="m_magenta"):
        for i in range(len(pts) - 1):
            self.add_crack_strip(pts[i], pts[i + 1], normal, width, wdict, mat_name)

    def add_talon(self, base_pos, fwd_dir, curve_dir, length, radius, wdict,
                  mat_base="m_stone_dark", mat_tip="m_stone"):
        """Huge curved scythe-like faceted boss talon claw."""
        fwd = Vector(fwd_dir).normalized()
        crv = Vector(curve_dir).normalized()
        side = fwd.cross(crv).normalized()
        pts = []
        radii = []
        steps = 6
        for i in range(steps + 1):
            t = i / steps
            p = Vector(base_pos) + fwd * (length * t) + crv * (length * 0.48 * t * t)
            sc = (1.0 - t) ** 0.72 * 0.94 + 0.06
            pts.append(p)
            radii.append((radius * sc * 0.68, radius * sc * 1.18))
        # Build angled blade-diamond cross-section
        self.add_tube(pts, radii, wdict, mat_base, segs=5, cap_start=True, cap_end=True, smooth=False)
        # Sharp dorsal claw crest ridge plate
        ridge_pts = [p + (-crv) * (r[1] * 0.65) for p, r in zip(pts[:-1], radii[:-1])] + [pts[-1]]
        self.add_tube(ridge_pts, [radius * 0.22 * (1.0 - i / steps) + 0.004 for i in range(steps + 1)],
                      wdict, mat_tip, segs=4, cap_start=True, cap_end=True, smooth=False)

    def finish(self, name):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        for m in self.materials:
            obj.data.materials.append(m)

        vg_map = {}
        for vi, wdict in enumerate(self.weights):
            for gname, w in wdict.items():
                if gname not in vg_map:
                    vg_map[gname] = obj.vertex_groups.new(name=gname)
                vg_map[gname].add([vi], w, "REPLACE")
        return obj


def _build_torso(db):
    cw = {"chest": 1.0}
    rw = {"robe": 1.0}

    # Dark inner core abdomen/waist connecting pelvis to massive chest hull
    db.add_beveled_block((0.0, 0.02, 0.64), (0.34, 0.30, 0.28), (12, 0, 0),
                         rw, "m_core", bevel=0.04, taper_top=(1.1, 1.05), taper_bot=(0.88, 0.90))
    # Heavy stone pelvic girdle
    db.add_beveled_block((0.0, 0.04, 0.52), (0.48, 0.36, 0.22), (8, 0, 0),
                         rw, "m_stone_dark", bevel=0.04, taper_top=(1.08, 1.0), taper_bot=(0.84, 0.92),
                         bevel_mat="m_core")
    # Front loin/hip armor plate with tiny magenta crack accent
    db.add_beveled_block((0.0, -0.14, 0.50), (0.28, 0.14, 0.22), (16, 0, 0),
                         rw, "m_stone", bevel=0.028, taper_top=(1.15, 1.0), taper_bot=(0.62, 0.85))
    # Waist violet fungal fringe oozing from beneath chest rim
    for ox, oy, oz, rr in (
        (-0.18, -0.12, 0.67, (0.11, 0.09, 0.08)),
        (0.0, -0.14, 0.69, (0.14, 0.09, 0.07)),
        (0.18, -0.12, 0.67, (0.11, 0.09, 0.08)),
        (-0.20, 0.06, 0.69, (0.12, 0.12, 0.09)),
        (0.20, 0.06, 0.69, (0.12, 0.12, 0.09)),
    ):
        db.add_organic_blob((ox, oy, oz), rr, (0, 0, 0), cw, "m_myc_dark",
                            segs=8, rings=5, lump_amp=0.18, smooth=True)

    # Massive hunched barrel chest hull (layered faceted stone plates!)
    db.add_beveled_block((0.0, -0.04, 1.02), (0.78, 0.56, 0.62), (20, 0, 0),
                         cw, "m_stone_dark", bevel=0.06, taper_top=(1.16, 1.05), taper_bot=(0.76, 0.82),
                         bevel_mat="m_core")
    # Forward projecting broad sternum / chest armor slabs
    db.add_beveled_block((0.0, -0.27, 0.96), (0.64, 0.28, 0.44), (24, 0, 0),
                         cw, "m_stone", bevel=0.042, taper_top=(1.18, 0.92), taper_bot=(0.74, 0.86),
                         bevel_mat="m_stone_dark")
    # Split angular left/right pectoral bevel plates framing the glowing hex-crack web
    for side in (-1.0, 1.0):
        db.add_beveled_block((side * 0.23, -0.34, 1.02), (0.28, 0.18, 0.34), (22, side * -8, side * 14),
                             cw, "m_stone_hi" if side > 0 else "m_stone", bevel=0.032,
                             taper_top=(1.05, 0.90), taper_bot=(0.82, 0.95), bevel_mat="m_stone_dark")
        # Rib-side armor plates
        db.add_beveled_block((side * 0.38, -0.08, 0.92), (0.20, 0.34, 0.36), (14, side * 18, side * -12),
                             cw, "m_stone_dark", bevel=0.030, taper_bot=(0.82, 0.86))

    # Huge upper dorsal stone hump carapace rising behind the head
    db.add_beveled_block((0.0, 0.08, 1.32), (0.58, 0.50, 0.46), (26, 0, 0),
                         cw, "m_stone", bevel=0.048, taper_top=(0.68, 0.72), taper_bot=(1.16, 1.06),
                         bevel_mat="m_stone_dark")

    # Iconic protruding broken stone monolith pillars erupting through the violet mantle!
    monoliths = (
        # (center, radius, height, rot_deg, mat)
        ((0.02, 0.16, 1.54), 0.14, 0.44, (24, -8, 15), "m_stone_hi"),
        ((0.28, 0.12, 1.44), 0.11, 0.38, (28, 28, -12), "m_stone"),
        ((-0.26, 0.18, 1.39), 0.10, 0.34, (32, -26, 20), "m_stone_dark"),
        ((0.18, 0.28, 1.24), 0.09, 0.32, (46, 22, 10), "m_stone_dark"),
    )
    for center, rad, h, rot, m in monoliths:
        db.add_hex_prism(center, rad, h, rot, cw, m, bevel=0.018, edge_mat="m_stone_dark", smooth=False)

    # Crisp recessed MAGENTA HEX-CRACK WEB across the front chest armor!
    # Matches the concept art: glowing magenta hairline veins inside plate cracks.
    chest_n = Vector((0.0, -0.92, -0.36)).normalized()
    hex_c = Vector((0.03, -0.445, 0.99))
    hex_r = 0.095
    hex_ring = []
    for k in range(6):
        a = math.radians(60 * k + 15)
        hex_ring.append(hex_c + Vector((math.cos(a) * hex_r, -abs(math.cos(a)) * 0.012, math.sin(a) * hex_r)))
    db.add_crack_polyline(hex_ring + [hex_ring[0]], chest_n, 0.014, cw, "m_magenta")
    # Radiating spider-crack arms from the central hex web across both chest slabs
    crack_branches = [
        [hex_ring[0], (0.24, -0.425, 1.04), (0.32, -0.375, 1.13)],
        [hex_ring[1], (0.08, -0.445, 1.15)],
        [hex_ring[2], (-0.16, -0.440, 1.10), (-0.28, -0.380, 1.16)],
        [hex_ring[3], (-0.22, -0.425, 0.94), (-0.29, -0.385, 0.84)],
        [hex_ring[5], (0.22, -0.420, 0.90), (0.28, -0.375, 0.80)],
        [hex_ring[4], (-0.02, -0.415, 0.80)],
    ]
    for br in crack_branches:
        db.add_crack_polyline(br, chest_n, 0.011, cw, "m_magenta")


def _build_head(db):
    hw = {"hood": 1.0}

    # Deep dark recessed collar cavity behind head
    db.add_beveled_block((0.0, -0.30, 1.14), (0.42, 0.28, 0.34), (18, 0, 0),
                         hw, "m_core", bevel=0.03)

    # Angular faceted stone mask-head tucked low between hunched shoulders
    db.add_beveled_block((0.0, -0.43, 1.19), (0.30, 0.30, 0.32), (24, 0, 0),
                         hw, "m_stone", bevel=0.036, taper_top=(0.82, 0.86), taper_bot=(0.64, 0.72),
                         bevel_mat="m_stone_dark")
    # Slanted menacing stone faceplate/brow shield
    db.add_beveled_block((0.0, -0.54, 1.24), (0.25, 0.14, 0.20), (30, 0, 0),
                         hw, "m_stone_hi", bevel=0.025, taper_top=(0.76, 0.85), taper_bot=(0.94, 0.95),
                         bevel_mat="m_stone_dark")
    # Recessed dark eye-slit visor cavity directly under brow
    db.add_beveled_block((0.0, -0.555, 1.135), (0.24, 0.12, 0.085), (22, 0, 0),
                         hw, "m_core", bevel=0.012)
    # Angular lower stone jaw/chin wedge beneath eye cavity
    db.add_beveled_block((0.0, -0.525, 1.055), (0.19, 0.14, 0.11), (18, 0, 0),
                         hw, "m_stone_dark", bevel=0.020, taper_top=(1.05, 1.0), taper_bot=(0.56, 0.78))

    # Fierce slanted vertical brow crack fissure
    face_n = Vector((0.0, -0.88, 0.45)).normalized()
    db.add_crack_polyline(
        [(0.01, -0.608, 1.325), (-0.015, -0.620, 1.245), (0.005, -0.605, 1.175)],
        face_n, 0.011, hw, "m_magenta",
    )
    db.add_crack_polyline(
        [(-0.015, -0.620, 1.245), (-0.095, -0.585, 1.215)],
        face_n, 0.008, hw, "m_crack_dark",
    )

    # TWO glowing magenta slanted triangular hostile eye slits (#e030b0)
    for side in (-1.0, 1.0):
        # Outer fierce tilted eye diamond
        p_in = Vector((side * 0.028, -0.618, 1.122))
        p_top = Vector((side * 0.075, -0.598, 1.168))
        p_out = Vector((side * 0.106, -0.578, 1.158))
        p_bot = Vector((side * 0.068, -0.604, 1.118))
        vs = [db._add_vert(p, hw) for p in (p_in, p_top, p_out, p_bot)]
        if side < 0:
            vs.reverse()
        db._face(vs, "m_magenta", smooth=False)
        # Tiny bright slanted glare whisker line right at outer corner
        db.add_crack_strip(
            p_out, p_out + Vector((side * 0.042, 0.012, 0.018)),
            Vector((0, -1, 0)), 0.009, hw, "m_magenta",
        )


def _build_mycelium_mantle(db):
    """Thick organic violet mycelium mantle draped heavily over shoulders, back & cowl."""
    cw = {"chest": 1.0}

    # Main cowl collar framing the hunched head tightly
    cowl_lobes = [
        # (center, radii, rot_deg, mat, amp)
        ((0.0, 0.02, 1.46), (0.34, 0.28, 0.17), (22, 0, 0), "m_myc_main", 0.16),
        ((-0.24, -0.06, 1.38), (0.24, 0.24, 0.16), (26, -24, 18), "m_myc_hi", 0.18),
        ((0.24, -0.06, 1.38), (0.24, 0.24, 0.16), (26, 24, -18), "m_myc_hi", 0.18),
        # Thick arch sweeping forward over the head
        ((0.0, -0.26, 1.41), (0.28, 0.20, 0.12), (28, 0, 0), "m_myc_main", 0.14),
        ((-0.23, -0.28, 1.29), (0.14, 0.18, 0.17), (18, -28, 14), "m_myc_hi", 0.16),
        ((0.23, -0.28, 1.29), (0.14, 0.18, 0.17), (18, 28, -14), "m_myc_hi", 0.16),
        # Massive draped shoulder mantles spilling onto upper arms!
        ((0.40, -0.02, 1.26), (0.26, 0.30, 0.20), (14, 34, -12), "m_myc_main", 0.18),
        ((-0.40, -0.02, 1.26), (0.26, 0.30, 0.20), (14, -34, 12), "m_myc_main", 0.18),
        ((0.48, 0.04, 1.08), (0.18, 0.24, 0.22), (10, 26, 0), "m_myc_dark", 0.18),
        ((-0.48, 0.04, 1.08), (0.18, 0.24, 0.22), (10, -26, 0), "m_myc_dark", 0.18),
        # Rear cape folds cascading across the stone hump
        ((0.0, 0.24, 1.24), (0.42, 0.22, 0.26), (34, 0, 0), "m_myc_main", 0.17),
        ((0.22, 0.28, 1.06), (0.24, 0.18, 0.26), (26, 12, 0), "m_myc_dark", 0.18),
        ((-0.22, 0.28, 1.06), (0.24, 0.18, 0.26), (26, -12, 0), "m_myc_dark", 0.18),
        # Small raised fungal ridges/pustules catching studio rim light
        ((-0.12, 0.08, 1.54), (0.11, 0.12, 0.09), (0, 0, 0), "m_myc_hi", 0.20),
        ((0.14, 0.06, 1.52), (0.12, 0.10, 0.09), (0, 0, 0), "m_myc_hi", 0.20),
        ((0.36, -0.18, 1.33), (0.11, 0.13, 0.09), (0, 18, 0), "m_myc_hi", 0.22),
        ((-0.36, -0.18, 1.33), (0.11, 0.13, 0.09), (0, -18, 0), "m_myc_hi", 0.22),
    ]
    for c, r, rot, m, amp in cowl_lobes:
        db.add_organic_blob(c, r, rot, cw, m, segs=10, rings=6, lump_amp=amp, smooth=True)

    # Thick dripping violet mycelium veins creeping forward onto chest edge & upper arms
    veins = [
        ([(0.24, -0.26, 1.32), (0.31, -0.36, 1.15), (0.25, -0.43, 0.96), (0.18, -0.41, 0.80)], 0.055, 0.022, "m_myc_hi"),
        ([(-0.24, -0.26, 1.32), (-0.32, -0.35, 1.12), (-0.28, -0.41, 0.92), (-0.22, -0.38, 0.78)], 0.052, 0.020, "m_myc_hi"),
        ([(0.44, -0.10, 1.22), (0.56, -0.16, 1.04), (0.60, -0.22, 0.84)], 0.065, 0.028, "m_myc_main"),
        ([(-0.44, -0.10, 1.22), (-0.56, -0.16, 1.04), (-0.60, -0.22, 0.84)], 0.065, 0.028, "m_myc_main"),
        ([(0.08, -0.28, 1.38), (0.14, -0.38, 1.24), (0.10, -0.42, 1.12)], 0.042, 0.016, "m_myc_dark"),
        ([(-0.10, 0.30, 1.18), (-0.06, 0.34, 0.92), (-0.04, 0.28, 0.72)], 0.062, 0.024, "m_myc_dark"),
        ([(0.16, 0.32, 1.14), (0.20, 0.35, 0.88), (0.14, 0.28, 0.68)], 0.055, 0.022, "m_myc_dark"),
    ]
    for pts, r0, r1, m in veins:
        db.add_spline_tube(pts, r0, r1, 8, cw, m, segs=6, smooth=True)


def _build_arms(db):
    """Massive gnarled root-wrapped stone claw forearms with huge curved talons."""
    for side, bone_name in ((1.0, "sleeve_l"), (-1.0, "sleeve_r")):
        aw = {bone_name: 1.0}
        # Slight natural asymmetry matching the concept art (left arm slightly higher/wider, right reaching forward)
        fwd_off = -0.06 if side < 0 else 0.02
        out_off = 0.04 if side > 0 else 0.0

        # Massive faceted stone shoulder pauldron
        sh_c = Vector((side * (0.47 + out_off * 0.5), -0.08 + fwd_off * 0.3, 1.10))
        db.add_beveled_block(sh_c, (0.34, 0.36, 0.34), (12, side * 18, side * -12),
                             aw, "m_stone", bevel=0.042, taper_top=(0.90, 0.92), taper_bot=(0.82, 0.86),
                             bevel_mat="m_stone_dark")
        # Hairline magenta hex-crack on shoulder pauldron face
        sh_n = Vector((side * 0.68, -0.72, 0.14)).normalized()
        db.add_crack_polyline(
            [
                sh_c + Vector((side * 0.11, -0.175, 0.06)),
                sh_c + Vector((side * 0.175, -0.120, 0.01)),
                sh_c + Vector((side * 0.145, -0.105, -0.08)),
            ],
            sh_n, 0.011, aw, "m_magenta",
        )
        # Compact thick stone upper arm
        ua_c = Vector((side * (0.56 + out_off * 0.6), -0.14 + fwd_off * 0.5, 0.86))
        db.add_beveled_block(ua_c, (0.24, 0.25, 0.30), (22, side * 20, side * -8),
                             aw, "m_stone_dark", bevel=0.032, taper_top=(1.05, 1.0), taper_bot=(0.92, 0.94))

        # Violet mycelium cap draping from shoulder down onto elbow seam
        db.add_organic_blob(ua_c + Vector((side * 0.02, 0.04, 0.12)), (0.17, 0.18, 0.14),
                            (18, side * 24, 0), aw, "m_myc_main", segs=8, rings=5, lump_amp=0.18, smooth=True)

        # COLOSSAL oversized stone gauntlet forearm (wider/heavier than upper arm!)
        fa_top = Vector((side * (0.64 + out_off * 0.8), -0.12 + fwd_off * 0.6, 0.72))
        fa_mid = Vector((side * (0.68 + out_off * 0.9), -0.28 + fwd_off * 0.9, 0.52))
        fa_bot = Vector((side * (0.66 + out_off * 0.85), -0.44 + fwd_off * 1.1, 0.34))
        fa_c = (fa_top + fa_bot) * 0.5
        db.add_beveled_block(fa_c, (0.31, 0.34, 0.54), (42, side * 14, side * -12),
                             aw, "m_stone", bevel=0.045, taper_top=(0.86, 0.88), taper_bot=(1.12, 1.10),
                             bevel_mat="m_stone_dark")
        # Jagged protruding stone elbow spur (iconic concept art detail!)
        spur_pts = [
            fa_top + Vector((side * 0.04, 0.06, -0.02)),
            fa_top + Vector((side * 0.14, 0.22, 0.12)),
            fa_top + Vector((side * 0.18, 0.30, 0.22)),
        ]
        db.add_tube(spur_pts, [0.095, 0.056, 0.016], aw, "m_stone_hi", segs=5, smooth=False)

        # Heavy dark fist/wrist palm socket
        palm_c = fa_bot + Vector((side * -0.01, -0.06, -0.04))
        db.add_beveled_block(palm_c, (0.28, 0.26, 0.18), (38, side * 10, side * -10),
                             aw, "m_core", bevel=0.032)

        # Gnarled twisting BROWN ROOTS wrapping tightly around the forearm & wrist!
        for r_idx in range(4):
            phase = r_idx * (math.pi * 0.5) + (0.25 if side > 0 else 0.7)
            r_pts = []
            for k in range(9):
                t = k / 8.0
                center = fa_top.lerp(fa_bot, t)
                ang = phase + t * math.pi * (2.6 if r_idx % 2 == 0 else -2.3)
                rad_x = 0.165 + 0.022 * t + 0.016 * math.sin(t * 7.0 + r_idx)
                rad_y = 0.175 + 0.020 * t
                off = Vector((math.cos(ang) * rad_x, math.sin(ang) * rad_y * 0.85, 0.0))
                r_pts.append(center + off)
            mroot = "m_root" if r_idx % 2 == 0 else "m_root_dark"
            db.add_spline_tube(r_pts, 0.032 - 0.004 * (r_idx % 2), 0.022, 12, aw, mroot, segs=6, smooth=True)

        # Dangling loose gnarled root tendrils hanging beneath the forearm/wrist
        for tx, ty, dz in ((-0.10, 0.02, -0.24), (0.04, 0.08, -0.29)):
            base = fa_mid + Vector((side * tx, ty, -0.10))
            db.add_spline_tube(
                [base, base + Vector((side * 0.03, 0.04, dz * 0.52)), base + Vector((side * -0.02, 0.02, dz))],
                0.020, 0.006, 7, aw, "m_root_dark", segs=5, smooth=True,
            )

        # HUGE CURVED SCYTHE-LIKE TALONS (3 sweeping outer claws + 1 inner thumb claw!)
        talon_specs = (
            # (local_offset, fwd_dir, curve_dir, length, radius)
            (Vector((side * -0.10, -0.11, -0.06)), Vector((side * -0.20, -0.78, -0.58)), Vector((0.0, 0.35, -0.95)), 0.34, 0.056),
            (Vector((side * 0.00,  -0.13, -0.05)), Vector((0.0, -0.82, -0.55)),          Vector((0.0, 0.42, -0.92)), 0.39, 0.062),
            (Vector((side * 0.11,  -0.09, -0.04)), Vector((side * 0.34, -0.68, -0.62)),  Vector((side * -0.15, 0.35, -0.92)), 0.33, 0.054),
            # Opposing inner thumb talon
            (Vector((side * -0.12, 0.04, -0.08)),  Vector((side * -0.45, -0.35, -0.82)), Vector((side * 0.32, -0.15, -0.90)), 0.25, 0.048),
        )
        for off, fdir, cdir, tlen, trad in talon_specs:
            db.add_talon(palm_c + off, fdir, cdir, tlen, trad, aw,
                         mat_base="m_stone_dark", mat_tip="m_stone_hi")


def _build_legs(db):
    """Stout planted bent legs & gnarled root-clawed feet seated firmly on z = 0.0."""
    rw = {"robe": 1.0}
    for side in (-1.0, 1.0):
        # Broad muscular crouched stone thigh angled outward and forward
        th_c = Vector((side * 0.25, -0.06, 0.40))
        db.add_beveled_block(th_c, (0.24, 0.28, 0.32), (34, side * -12, side * 16),
                             rw, "m_stone", bevel=0.036, taper_top=(1.08, 1.06), taper_bot=(0.82, 0.86),
                             bevel_mat="m_stone_dark")
        # Hairline magenta crack on thigh outer bevel
        db.add_crack_polyline(
            [th_c + Vector((side * 0.12, -0.10, 0.06)), th_c + Vector((side * 0.08, -0.145, -0.04))],
            Vector((side * 0.5, -0.85, 0.1)).normalized(), 0.009, rw, "m_magenta",
        )
        # Angular stone kneecap shield
        db.add_beveled_block(Vector((side * 0.31, -0.19, 0.34)), (0.17, 0.12, 0.17), (16, 0, side * 14),
                             rw, "m_stone_hi", bevel=0.022)
        # Thick tapering bent shin/calf descending into root ankle
        sh_c = Vector((side * 0.32, -0.04, 0.19))
        db.add_beveled_block(sh_c, (0.20, 0.22, 0.26), (-20, side * -8, side * 10),
                             rw, "m_stone_dark", bevel=0.028, taper_top=(0.95, 0.96), taper_bot=(1.08, 1.12))

        # Gnarled root coil around ankle
        ank_pts = []
        for k in range(8):
            a = 2.0 * math.pi * k / 7.0
            ank_pts.append(Vector((side * 0.33 + math.cos(a) * 0.115, -0.02 + math.sin(a) * 0.118, 0.085 + 0.022 * math.sin(a * 2.0))))
        db.add_spline_tube(ank_pts, 0.026, 0.022, 10, rw, "m_root", segs=5, smooth=True)

        # Broad flat root-clawed foot seated strictly at z = 0.0!
        fx, fy = side * 0.33, -0.04
        db.add_beveled_block((fx, fy, 0.045), (0.22, 0.26, 0.09), (0, 0, side * 12),
                             rw, "m_root_dark", bevel=0.020, taper_top=(0.82, 0.85), taper_bot=(1.06, 1.05))
        # Three gnarled splayed foot root-toes flat on ground z=0.0
        for ta, tlen in ((-26, 0.17), (0, 0.20), (26, 0.16)):
            ang = math.radians(side * -12 + ta)
            dvec = Vector((math.sin(ang), -math.cos(ang), 0.0))
            t0 = Vector((fx, fy - 0.06, 0.045)) + dvec * 0.04
            t1 = Vector((fx, fy - 0.06, 0.028)) + dvec * (tlen * 0.62)
            t2 = Vector((fx, fy - 0.06, 0.016)) + dvec * tlen
            db.add_tube([t0, t1, t2], [0.036, 0.026, 0.012], rw, "m_root", segs=5, smooth=True)
        # Rear stabilizer heel root
        db.add_tube(
            [(fx, fy + 0.08, 0.042), (fx, fy + 0.19, 0.016)],
            [0.034, 0.014], rw, "m_root_dark", segs=5, smooth=True,
        )


def _build_floating_shards_and_cables(db):
    """Hovering beveled hex-plate shards tethered by curved dark cables around shoulders."""
    cw = {"chest": 1.0}
    halow = {"halo": 1.0}

    # Left-side cluster (signature larger tethered hex plates matching concept art!)
    left_tethered = [
        # (shard_center, radius, thickness, rot_deg, hull_anchor, cable_droop)
        (Vector((0.76, 0.12, 1.24)), 0.088, 0.030, (78, -14, 18), Vector((0.44, 0.14, 1.06)), 0.09),
        (Vector((0.68, 0.18, 1.44)), 0.072, 0.026, (72, -18, 8),  Vector((0.40, 0.16, 1.18)), 0.07),
        (Vector((0.88, 0.22, 1.38)), 0.056, 0.022, (82, 12, -20), Vector((0.48, 0.16, 1.08)), 0.11),
    ]
    for sc, rad, th, rot, anchor, droop in left_tethered:
        db.add_hex_prism(sc, rad, th, rot, cw, "m_stone_hi", bevel=0.008, edge_mat="m_stone_dark", smooth=False)
        mid = anchor.lerp(sc, 0.5) + Vector((0.04, 0.06, -droop))
        db.add_spline_tube([anchor, mid, sc], 0.013, 0.011, 10, cw, "m_cable", segs=5, smooth=True)

    # Right-side tethered hex plate shard
    right_tethered = [
        (Vector((-0.72, 0.10, 1.28)), 0.078, 0.028, (76, 16, -22), Vector((-0.44, 0.14, 1.08)), 0.09),
        (Vector((-0.62, 0.20, 1.46)), 0.058, 0.022, (70, 22, 14),  Vector((-0.38, 0.18, 1.20)), 0.06),
    ]
    for sc, rad, th, rot, anchor, droop in right_tethered:
        db.add_hex_prism(sc, rad, th, rot, cw, "m_stone_hi", bevel=0.008, edge_mat="m_stone_dark", smooth=False)
        mid = anchor.lerp(sc, 0.5) + Vector((-0.04, 0.06, -droop))
        db.add_spline_tube([anchor, mid, sc], 0.013, 0.011, 10, cw, "m_cable", segs=5, smooth=True)

    # Loose sagging umbilical cables looping under the left arm/chest pocket (concept art detail!)
    chest_loops = [
        [Vector((0.20, -0.18, 0.78)), Vector((0.30, -0.22, 0.62)), Vector((0.44, -0.18, 0.78))],
        [Vector((0.28, -0.14, 0.80)), Vector((0.38, -0.18, 0.66)), Vector((0.50, -0.12, 0.86))],
        [Vector((-0.24, -0.16, 0.78)), Vector((-0.34, -0.20, 0.64)), Vector((-0.46, -0.14, 0.82))],
    ]
    for pts in chest_loops:
        db.add_spline_tube(pts, 0.012, 0.012, 9, cw, "m_cable", segs=5, smooth=True)

    # Upper hovering crown shards (parented to `halo` so they gently float/drift in idle & walk!)
    halo_shards = [
        (Vector((0.52, 0.14, 1.62)), 0.062, 0.022, (62, -26, 30), "m_stone_hi"),
        (Vector((-0.46, 0.10, 1.60)), 0.052, 0.020, (70, 20, -18), "m_stone"),
        (Vector((-0.22, 0.04, 1.68)), 0.044, 0.018, (48, 12, 22), "m_stone_hi"),
        (Vector((0.78, 0.24, 1.56)), 0.040, 0.016, (80, -30, 10), "m_stone"),
        (Vector((0.26, 0.02, 1.72)), 0.032, 0.016, (40, -15, 42), "m_myc_hi"),
    ]
    for sc, rad, th, rot, m in halo_shards:
        db.add_hex_prism(sc, rad, th, rot, halow, m, bevel=0.006, edge_mat="m_stone_dark", smooth=False)


def build_body():
    db = DevourerBuilder([
        MAT_STONE, MAT_STONE_DARK, MAT_STONE_HI, MAT_CORE,
        MAT_MYC_MAIN, MAT_MYC_HI, MAT_MYC_DARK,
        MAT_ROOT, MAT_ROOT_DARK, MAT_CABLE, MAT_MAGENTA, MAT_CRACK_DARK,
    ])
    _build_torso(db)
    _build_head(db)
    _build_mycelium_mantle(db)
    _build_arms(db)
    _build_legs(db)
    _build_floating_shards_and_cables(db)
    body = db.finish("forest_devourer_body")
    return [body]


def build_rig():
    # EXACT 7-bone rig_enemy hierarchy matching shipped enemy_void_lord.glb!
    # Built from data, NOT bpy.ops.object.armature_add (avoids stray "Bone").
    arm_data = bpy.data.armatures.new(RIG)
    arm = bpy.data.objects.new(RIG, arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm_data.edit_bones

    def bone(name, head, tail, par=None):
        b = eb.new(name)
        b.head = head
        b.tail = tail
        if par:
            b.parent = eb[par]
        return b

    bone("root", (0, 0, 0), (0, 0.01, 0))
    bone("robe", (0, 0.04, 0.14), (0, 0.04, 0.66), "root")
    bone("chest", (0, 0.02, 0.66), (0, -0.10, 1.28), "robe")
    bone("hood", (0, -0.34, 1.12), (0, -0.48, 1.24), "chest")
    bone("halo", (0, 0.08, 1.48), (0, 0.08, 1.66), "hood")
    bone("sleeve_l", (0.40, -0.06, 1.08), (0.62, -0.26, 0.68), "chest")
    bone("sleeve_r", (-0.40, -0.06, 1.08), (-0.62, -0.26, 0.68), "chest")

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def assign_weights(parts, arm):
    for p in parts:
        mw = p.matrix_world.copy()
        p.parent = arm
        p.matrix_world = mw
        mod = p.modifiers.new("Armature", "ARMATURE")
        mod.object = arm


def key_loc(arm, pb_name, frames):
    pb = arm.pose.bones[pb_name]
    for f, loc in frames:
        pb.location = loc
        pb.keyframe_insert(data_path="location", frame=f)


def animate(arm):
    kq = model_export_lib.key_quat
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    # --- idle: colossal slow breathing hunch, ominous head scan, drifting shards (48f) ---
    idle = model_export_lib.make_action(arm, "idle")
    kq(arm, "chest", [(1, (0, 0, 0)), (24, (0.045, 0.015, 0)), (48, (0, 0, 0))])
    kq(arm, "hood", [(1, (0, 0, 0)), (16, (0.02, 0, 0.08)), (32, (-0.02, 0, -0.07)), (48, (0, 0, 0))])
    kq(arm, "sleeve_l", [(1, (0, 0, 0.02)), (24, (-0.04, 0, 0.06)), (48, (0, 0, 0.02))])
    kq(arm, "sleeve_r", [(1, (0, 0, -0.02)), (24, (-0.04, 0, -0.06)), (48, (0, 0, -0.02))])
    kq(arm, "halo", [(1, (0, 0, 0)), (16, (0.04, 0.06, 0.08)), (32, (-0.04, -0.05, -0.06)), (48, (0, 0, 0))])
    key_loc(arm, "halo", [(1, (0, 0, 0)), (24, (0, 0, 0.04)), (48, (0, 0, 0))])

    # --- walk: heavy lumbering colossus trudge (32f @ 30fps) ---
    walk = model_export_lib.make_action(arm, "walk")
    kq(arm, "robe", [(1, (0.04, 0, -0.06)), (9, (0.08, 0.05, 0.0)), (17, (0.04, 0, 0.06)), (25, (0.08, -0.05, 0.0)), (32, (0.04, 0, -0.06))])
    kq(arm, "chest", [(1, (0.06, -0.04, 0.08)), (9, (0.10, 0.0, 0.0)), (17, (0.06, 0.04, -0.08)), (25, (0.10, 0.0, 0.0)), (32, (0.06, -0.04, 0.08))])
    kq(arm, "sleeve_l", [(1, (-0.18, 0, 0.05)), (17, (0.18, 0, 0.08)), (32, (-0.18, 0, 0.05))])
    kq(arm, "sleeve_r", [(1, (0.18, 0, -0.05)), (17, (-0.18, 0, -0.08)), (32, (0.18, 0, -0.05))])
    kq(arm, "hood", [(1, (0.02, 0, -0.05)), (17, (0.05, 0, 0.05)), (32, (0.02, 0, -0.05))])
    kq(arm, "halo", [(1, (0, 0, 0)), (16, (0.06, 0.05, 0.10)), (32, (0, 0, 0))])
    key_loc(arm, "root", [(1, (0, 0, 0.0)), (9, (0, 0, 0.055)), (17, (0, 0, 0.0)), (25, (0, 0, 0.055)), (32, (0, 0, 0.0))])

    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk
    bpy.ops.object.mode_set(mode="OBJECT")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)

    global MAT_STONE, MAT_STONE_DARK, MAT_STONE_HI, MAT_CORE
    global MAT_MYC_MAIN, MAT_MYC_HI, MAT_MYC_DARK
    global MAT_ROOT, MAT_ROOT_DARK, MAT_CABLE, MAT_MAGENTA, MAT_CRACK_DARK

    MAT_STONE = make_mat("m_stone", COL_STONE, rough=0.86, metal=0.05)
    MAT_STONE_DARK = make_mat("m_stone_dark", COL_STONE_DARK, rough=0.90, metal=0.06)
    MAT_STONE_HI = make_mat("m_stone_hi", COL_STONE_HI, rough=0.82, metal=0.06)
    MAT_CORE = make_mat("m_core", COL_CORE, rough=0.92, metal=0.10)
    MAT_MYC_MAIN = make_mat("m_myc_main", COL_MYC_MAIN, rough=0.78)
    MAT_MYC_HI = make_mat("m_myc_hi", COL_MYC_HI, rough=0.72)
    MAT_MYC_DARK = make_mat("m_myc_dark", COL_MYC_DARK, rough=0.84)
    MAT_ROOT = make_mat("m_root", COL_ROOT, rough=0.92)
    MAT_ROOT_DARK = make_mat("m_root_dark", COL_ROOT_DARK, rough=0.94)
    MAT_CABLE = make_mat("m_cable", COL_CABLE, rough=0.52, metal=0.45)
    MAT_MAGENTA = make_mat("m_magenta", COL_MAGENTA, rough=0.18, emission=COL_MAGENTA, emission_strength=4.2)
    MAT_CRACK_DARK = make_mat("m_crack_dark", COL_CRACK_DARK, rough=0.95)

    parts = build_body()
    arm = build_rig()
    assign_weights(parts, arm)
    animate(arm)
    model_export_lib.export_model(
        RIG, OUT, ["idle", "walk"],
        {"idle": 0.0, "walk": 1.6},
        base_out="/tmp/synmergia_models/_devourer_base.glb",
        clip_dir="/tmp/synmergia_models/_devourer_clips",
    )
    print("GEN_FOREST_DEVOURER_DONE -> " + OUT)


if __name__ == "__main__":
    main()
