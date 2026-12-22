# Synmergia procedural model generator: stylized cyber-organic quadruped wolf.
#
# Upgrades the wolf from detached boxes to a continuous, sculpted, articulated
# stylized wolf matching labs/art-direction.md (animal silhouette first, subtle
# ancient dormant collar/plate scar and moss tufts). Preserves the exact 14-bone
# rig_wolf hierarchy, +Y up / -Y forward (Blender) -> glTF export orientation,
# and idle/walk NLA clip slots required by probe_wolf_model.gd.
#
# Usage:
#   blender --background --factory-startup --python scripts/gen_wolf_model.py
#
# Deterministic: no rng anywhere; same input -> same .glb geometry.

import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix

_REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(_REPO_ROOT, "scripts"))
import model_export_lib

OUT = os.path.join(_REPO_ROOT, "game", "data", "models", "enemies", "enemy_wolf.glb")
RIG = "rig_wolf"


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


# Palette aligned with Synmergia art direction (pale stone-grey fur, dark dorsal
# ridge/tips, warm pale underbelly, subtle amber eyes, dormant teal plate scar).
COL_COAT = hex_rgba("#78807f")
COL_DARK = hex_rgba("#3e4444")
COL_BELLY = hex_rgba("#aeb3ad")
COL_NOSE = hex_rgba("#1b1e1e")
COL_CLAW = hex_rgba("#242626")
COL_EYE = hex_rgba("#d0a050")
COL_PLATE = hex_rgba("#4c5352")
COL_TEAL = hex_rgba("#80c0c0")
COL_MOSS = hex_rgba("#5c6b49")
COL_FANG = hex_rgba("#d2cfc4")
COL_MOUTH = hex_rgba("#2d2224")


def make_mat(name, color, rough=0.90, metal=0.0, emission=None, emission_strength=0.0):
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


def _smoothstep(a, b, x):
    if a == b:
        return 0.0
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def _norm_weights(wdict):
    clean = {k: float(v) for k, v in wdict.items() if v > 1e-4}
    total = sum(clean.values())
    if total <= 1e-6:
        return {"root": 1.0}
    return {k: v / total for k, v in clean.items()}


def _chain_weights(y, stops):
    """Interpolate weights along a Y-ordered chain of (y_pos, bone_name)."""
    # stops ordered from +Y (back) to -Y (front)
    if y >= stops[0][0]:
        return {stops[0][1]: 1.0}
    if y <= stops[-1][0]:
        return {stops[-1][1]: 1.0}
    for i in range(len(stops) - 1):
        y0, b0 = stops[i]
        y1, b1 = stops[i + 1]
        if y0 >= y >= y1:
            t = _smoothstep(y0, y1, y)
            return _norm_weights({b0: 1.0 - t, b1: t})
    return {stops[-1][1]: 1.0}


TORSO_CHAIN = [
    (0.18, "spine"),
    (-0.02, "spine"),
    (-0.14, "chest"),
    (-0.24, "chest"),
    (-0.30, "neck"),
    (-0.37, "neck"),
    (-0.42, "head"),
]


class WolfBuilder:
    def __init__(self, materials):
        self.materials = materials
        self.mat_idx = {m.name: i for i, m in enumerate(materials)}
        self.bm = bmesh.new()
        self.weights = []  # parallel list to bm.verts (indexed after ensure_lookup_table)

    def _add_vert(self, co, wdict, mirror_x=False):
        v = self.bm.verts.new(Vector(co))
        self.weights.append(_norm_weights(wdict))
        return v

    def _face(self, verts, mat_name, smooth=True):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        f.material_index = self.mat_idx[mat_name]
        f.smooth = smooth
        return f

    def add_loft(self, rings, ring_weights, mat_fn, cap_start=True, cap_end=True,
                 start_mat=None, end_mat=None, smooth=True, reverse=False):
        """Stitch a sequence of closed vertex rings (each length N) into a solid loft."""
        n = len(rings[0])
        vrings = []
        for ri, ring in enumerate(rings):
            w = ring_weights[ri]
            vrings.append([self._add_vert(p, w[si] if isinstance(w, list) else w)
                           for si, p in enumerate(ring)])

        def _mk(quad, mat_name):
            if reverse:
                quad = list(reversed(quad))
            return self._face(quad, mat_name, smooth=smooth)

        for ri in range(len(vrings) - 1):
            r0 = vrings[ri]
            r1 = vrings[ri + 1]
            for si in range(n):
                sn = (si + 1) % n
                quad = [r0[si], r0[sn], r1[sn], r1[si]]
                c = (r0[si].co + r0[sn].co + r1[sn].co + r1[si].co) * 0.25
                mname = mat_fn(ri, si, n, c)
                _mk(quad, mname)

        if cap_start:
            r0 = vrings[0]
            center = sum((v.co for v in r0), Vector()) / n
            w0 = ring_weights[0][0] if isinstance(ring_weights[0], list) else ring_weights[0]
            vc = self._add_vert(center, w0)
            mname = start_mat if start_mat else mat_fn(0, 0, n, center)
            for si in range(n):
                sn = (si + 1) % n
                tri = [vc, r0[sn], r0[si]]
                if reverse:
                    tri.reverse()
                self._face(tri, mname, smooth=smooth)

        if cap_end:
            rl = vrings[-1]
            center = sum((v.co for v in rl), Vector()) / n
            wl = ring_weights[-1][0] if isinstance(ring_weights[-1], list) else ring_weights[-1]
            vc = self._add_vert(center, wl)
            mname = end_mat if end_mat else mat_fn(len(vrings) - 1, 0, n, center)
            for si in range(n):
                sn = (si + 1) % n
                tri = [vc, rl[si], rl[sn]]
                if reverse:
                    tri.reverse()
                self._face(tri, mname, smooth=smooth)

    def add_tuft(self, base_center, length_vec, width_vec, thick_vec, tip_curve,
                 wdict, mat_base, mat_tip=None, smooth=False):
        """Sculpted triangular/diamond fur tuft tapering cleanly to a sharp tip."""
        if mat_tip is None:
            mat_tip = mat_base
        b0 = base_center - width_vec * 0.5
        b1 = base_center + thick_vec * 0.65
        b2 = base_center + width_vec * 0.5
        b3 = base_center - thick_vec * 0.35

        m0 = base_center + length_vec * 0.52 - width_vec * 0.32 + tip_curve * 0.28
        m1 = base_center + length_vec * 0.52 + thick_vec * 0.42 + tip_curve * 0.28
        m2 = base_center + length_vec * 0.52 + width_vec * 0.32 + tip_curve * 0.28
        m3 = base_center + length_vec * 0.52 - thick_vec * 0.20 + tip_curve * 0.28

        tip = base_center + length_vec + tip_curve
        vb = [self._add_vert(p, wdict) for p in (b0, b1, b2, b3)]
        vm = [self._add_vert(p, wdict) for p in (m0, m1, m2, m3)]
        vt = self._add_vert(tip, wdict)

        for i in range(4):
            ni = (i + 1) % 4
            self._face([vb[i], vb[ni], vm[ni], vm[i]], mat_base, smooth=smooth)
            self._face([vm[i], vm[ni], vt], mat_tip, smooth=smooth)
        self._face([vb[3], vb[2], vb[1], vb[0]], mat_base, smooth=smooth)

    def add_uv_ellipsoid(self, center, radii, wdict, mat_name, segs=10, rings=6, rot=None, smooth=True):
        """Build a clean positioned ellipsoid directly in the builder bmesh."""
        ring_pts = []
        ring_ws = []
        rmat = Matrix.Identity(3) if rot is None else rot
        for ri in range(1, rings):
            phi = math.pi * ri / rings
            sp = math.sin(phi)
            cp = math.cos(phi)
            pts = []
            for si in range(segs):
                th = 2.0 * math.pi * si / segs
                p = Vector((radii[0] * sp * math.cos(th),
                            radii[1] * sp * math.sin(th),
                            radii[2] * cp))
                pts.append(center + rmat @ p)
            ring_pts.append(pts)
            ring_ws.append(wdict)

        # Add poles by lofting degenerate? Better: explicit pole tris
        v_top = self._add_vert(center + rmat @ Vector((0, 0, radii[2])), wdict)
        v_bot = self._add_vert(center + rmat @ Vector((0, 0, -radii[2])), wdict)
        vrings = [[self._add_vert(p, wdict) for p in r] for r in ring_pts]
        for si in range(segs):
            sn = (si + 1) % segs
            self._face([v_top, vrings[0][si], vrings[0][sn]], mat_name, smooth=smooth)
            self._face([v_bot, vrings[-1][sn], vrings[-1][si]], mat_name, smooth=smooth)
        for ri in range(len(vrings) - 1):
            for si in range(segs):
                sn = (si + 1) % segs
                self._face([vrings[ri][si], vrings[ri + 1][si], vrings[ri + 1][sn], vrings[ri][sn]],
                           mat_name, smooth=smooth)

    def add_claw(self, base_pos, forward_vec, length, radius, wdict, mat_name="m_claw"):
        """Curved tapered wolf claw pointing forward and downward."""
        rings = []
        ws = []
        fwd = forward_vec.normalized()
        up = Vector((0, 0, 1))
        side = fwd.cross(up).normalized()
        up = side.cross(fwd).normalized()
        steps = ((0.0, 1.0, 0.0), (0.45, 0.62, -0.004), (1.0, 0.14, -0.015))
        n = 5
        for t, sc, droop in steps:
            c = base_pos + fwd * (length * t) + Vector((0, 0, droop))
            pts = []
            for si in range(n):
                ang = 2.0 * math.pi * si / n
                rx = radius * sc * 0.72
                rz = radius * sc * 1.10
                pts.append(c + side * (math.cos(ang) * rx) + up * (math.sin(ang) * rz))
            rings.append(pts)
            ws.append(wdict)
        self.add_loft(rings, ws, lambda *a: mat_name, cap_start=True, cap_end=True,
                      start_mat=mat_name, end_mat=mat_name, smooth=False)

    def finish(self, name):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        for m in self.materials:
            obj.data.materials.append(m)

        # Populate vertex groups from parallel weights list.
        vg_map = {}
        for vi, wdict in enumerate(self.weights):
            for gname, w in wdict.items():
                if gname not in vg_map:
                    vg_map[gname] = obj.vertex_groups.new(name=gname)
                vg_map[gname].add([vi], w, "REPLACE")
        return obj


def _torso_ring(y, z_top, z_bot, rx, n=14, ridge=0.0, keel=0.0, cheek_flare=0.0,
                brow_pinch=0.0, pitch_deg=0.0):
    """Cross-section ring in X-Z plane at Y, angle 0 = top (+Z), going clockwise."""
    zc = 0.5 * (z_top + z_bot)
    rz = 0.5 * (z_top - z_bot)
    pitch = math.radians(pitch_deg)
    cp, sp = math.cos(pitch), math.sin(pitch)
    pts = []
    for i in range(n):
        ang = 2.0 * math.pi * i / n  # 0 = top, pi/2 = +X, pi = bottom, 3pi/2 = -X
        sa = math.sin(ang)
        ca = math.cos(ang)
        x = rx * sa
        z_local = rz * ca
        # Dorsal spine ridge near top.
        if ca > 0.35:
            z_local += ridge * ((ca - 0.35) / 0.65) ** 1.6
        # Keel/sternum taper near belly.
        if ca < -0.25:
            t = (-ca - 0.25) / 0.75
            x *= 1.0 - keel * 0.36 * t
            z_local -= keel * 0.025 * t * t
        # Cheekbone flare at upper-mid sides on skull rings.
        if cheek_flare > 0.0 and -0.25 < ca < 0.35:
            cf = 1.0 - abs(ca - 0.05) / 0.30
            x *= 1.0 + cheek_flare * max(0.0, cf)
        # Subtle narrowing of brow crown / top of muzzle bridge.
        if brow_pinch > 0.0 and ca > 0.45:
            x *= 1.0 - brow_pinch * ((ca - 0.45) / 0.55)
        dy = -z_local * sp
        dz = z_local * cp
        pts.append(Vector((x, y + dy, zc + dz)))
    return pts


def _torso_mat(ri, si, n, _c):
    # Angle index 0 = top dorsal center, n/2 = bottom belly center.
    ang = 2.0 * math.pi * (si + 0.5) / n
    ca = math.cos(ang)
    # Dark dorsal spine mantle along top back, neck, skull crown, and snout bridge.
    if ri <= 13 and ca > 0.60:
        return "m_dark"
    if ri >= 14 and ca > 0.68:
        return "m_dark"
    # Pale warm underbelly, throat, and lower cheeks.
    if ri in range(1, 13) and ca < -0.32:
        return "m_belly"
    if ri >= 13 and ca < -0.50:
        return "m_belly"
    return "m_coat"


def _add_torso_and_head(wb):
    # (y, z_top, z_bot, rx, ridge, keel, cheek_flare, brow_pinch, pitch_deg)
    specs = [
        # Rump / tail root back
        (0.36, 0.755, 0.615, 0.065, 0.005, 0.1, 0.0, 0.0, 12.0),
        (0.30, 0.790, 0.560, 0.132, 0.010, 0.15, 0.0, 0.0, 10.0),
        (0.22, 0.825, 0.515, 0.168, 0.012, 0.18, 0.0, 0.0, 6.0),
        (0.14, 0.832, 0.515, 0.162, 0.014, 0.25, 0.0, 0.0, 2.0),
        # Tucked athletic waist / flank
        (0.05, 0.835, 0.548, 0.140, 0.016, 0.35, 0.0, 0.0, -2.0),
        (-0.04, 0.858, 0.510, 0.165, 0.020, 0.45, 0.0, 0.0, -4.0),
        # Deep muscular wolf ribcage & high withers
        (-0.13, 0.892, 0.455, 0.194, 0.026, 0.58, 0.0, 0.0, -6.0),
        (-0.21, 0.905, 0.478, 0.198, 0.024, 0.52, 0.0, 0.0, -10.0),
        # Chest front taper into arched thick neck
        (-0.27, 0.902, 0.565, 0.162, 0.020, 0.30, 0.0, 0.0, -16.0),
        (-0.32, 0.916, 0.650, 0.130, 0.018, 0.20, 0.0, 0.0, -14.0),
        (-0.36, 0.935, 0.695, 0.118, 0.015, 0.15, 0.0, 0.0, -10.0),
        # Sculpted skull & cheekbones
        (-0.40, 0.955, 0.715, 0.122, 0.008, 0.10, 0.16, 0.06, -6.0),
        (-0.45, 0.952, 0.728, 0.114, 0.006, 0.08, 0.20, 0.14, -4.0),
        # Forehead stop tapering sharply into wedge muzzle
        (-0.495, 0.908, 0.742, 0.084, 0.004, 0.05, 0.06, 0.20, 0.0),
        (-0.54, 0.870, 0.746, 0.065, 0.003, 0.02, 0.0, 0.18, 0.0),
        (-0.59, 0.844, 0.748, 0.051, 0.002, 0.0, 0.0, 0.14, 0.0),
        (-0.625, 0.828, 0.752, 0.036, 0.0, 0.0, 0.0, 0.10, 0.0),
    ]
    rings = []
    ws = []
    for s in specs:
        rings.append(_torso_ring(s[0], s[1], s[2], s[3], n=14, ridge=s[4], keel=s[5],
                                 cheek_flare=s[6], brow_pinch=s[7], pitch_deg=s[8]))
        ws.append(_chain_weights(s[0], TORSO_CHAIN))
    wb.add_loft(rings, ws, _torso_mat, cap_start=True, cap_end=True,
                start_mat="m_coat", end_mat="m_nose", smooth=True, reverse=True)


def _add_head_details(wb):
    hw = {"head": 1.0}

    # Lower jaw: slightly parted menacing muzzle chin beneath upper snout.
    jaw_specs = [
        (-0.44, 0.748, 0.692, 0.068),
        (-0.495, 0.742, 0.692, 0.058),
        (-0.555, 0.735, 0.698, 0.044),
        (-0.602, 0.732, 0.706, 0.030),
    ]
    j_rings = []
    j_ws = []
    for y, zt, zb, rx in jaw_specs:
        j_rings.append(_torso_ring(y, zt, zb, rx, n=10, ridge=0.0, keel=0.25))
        j_ws.append(hw)
    wb.add_loft(
        j_rings, j_ws,
        lambda ri, si, n, c: "m_mouth" if math.cos(2 * math.pi * (si + 0.5) / n) > 0.3 else (
            "m_belly" if math.cos(2 * math.pi * (si + 0.5) / n) < -0.2 else "m_dark"
        ),
        cap_start=True, cap_end=True, start_mat="m_dark", end_mat="m_dark", smooth=True, reverse=True
    )

    # Small canine fangs peeking slightly inside muzzle.
    for side in (-1.0, 1.0):
        wb.add_tuft(Vector((side * 0.031, -0.575, 0.748)),
                    Vector((0.0, -0.004, -0.022)), Vector((0.008, 0, 0)), Vector((0, 0.008, 0)),
                    Vector((0, 0.002, -0.003)), hw, "m_fang", "m_fang", smooth=False)
        wb.add_tuft(Vector((side * 0.024, -0.562, 0.728)),
                    Vector((0.0, -0.004, 0.017)), Vector((0.007, 0, 0)), Vector((0, 0.007, 0)),
                    Vector((0, 0.002, 0.002)), hw, "m_fang", "m_fang", smooth=False)

    # Wet sculpted nose pad flush on snout tip.
    wb.add_uv_ellipsoid(Vector((0.0, -0.625, 0.800)), (0.036, 0.028, 0.028),
                        hw, "m_nose", segs=10, rings=6, smooth=True)

    # Almond glowing amber eyes inset under dark brow ridges.
    for side in (-1.0, 1.0):
        # Dark recessed eye socket rim
        rim_rot = Matrix.Rotation(math.radians(side * -24), 3, "Z") @ Matrix.Rotation(math.radians(10), 3, "X")
        wb.add_uv_ellipsoid(Vector((side * 0.072, -0.478, 0.870)), (0.022, 0.030, 0.021),
                            hw, "m_dark", segs=8, rings=5, rot=rim_rot, smooth=True)
        # Sharp amber iris/eye gleam
        wb.add_uv_ellipsoid(Vector((side * 0.078, -0.490, 0.872)), (0.015, 0.021, 0.015),
                            hw, "m_eye", segs=8, rings=5, rot=rim_rot, smooth=True)
        # Subtle angled brow ridge cap above eye
        wb.add_tuft(Vector((side * 0.068, -0.455, 0.905)),
                    Vector((side * 0.022, -0.055, -0.015)),
                    Vector((side * 0.028, 0.010, 0.0)),
                    Vector((0.0, 0.0, 0.018)),
                    Vector((0.0, -0.008, -0.006)),
                    hw, "m_dark", "m_dark", smooth=False)

        # Tall cupped pointed wolf ear (outer coat/dark tip + warm pale inner face).
        ear_base = Vector((side * 0.072, -0.375, 0.928))
        ear_pts = [
            (0.0, 0.044, 0.026, Vector((0, 0, 0))),
            (0.055, 0.038, 0.020, Vector((side * 0.014, -0.012, 0.0))),
            (0.115, 0.024, 0.013, Vector((side * 0.026, -0.018, 0.0))),
            (0.165, 0.009, 0.006, Vector((side * 0.032, -0.010, 0.0))),
        ]
        er = []
        ew = []
        for dz, w, th, off in ear_pts:
            c = ear_base + Vector((0, 0, dz)) + off
            # 6-point cupped ear cross-section facing forward-outward
            yaw = side * math.radians(-22)
            cy, sy = math.cos(yaw), math.sin(yaw)

            def _rot(lx, ly):
                return Vector((lx * cy - ly * sy, lx * sy + ly * cy, 0.0))

            ring = [
                c + _rot(0.0, th * 1.1),        # back crest
                c + _rot(side * w * 0.85, th * 0.4),   # outer rim
                c + _rot(side * w * 0.55, -th * 0.8),  # front outer lip
                c + _rot(0.0, -th * 0.12),      # inner hollow!
                c + _rot(-side * w * 0.55, -th * 0.75),# front inner lip
                c + _rot(-side * w * 0.85, th * 0.35), # inner rim
            ]
            if side < 0:
                ring.reverse()
            er.append(ring)
            ew.append(hw)
        wb.add_loft(
            er, ew,
            lambda ri, si, n, c: "m_dark" if ri >= 2 and si in (0, 1, 5) else (
                "m_belly" if (si in (2, 3, 4) if side > 0 else si in (1, 2, 3)) and ri < 2 else "m_coat"
            ),
            cap_start=True, cap_end=True, start_mat="m_coat", end_mat="m_dark", smooth=False
        )

        # Swept-back cheekbone fur tufts (signature feral wolf head silhouette).
        for tz, tlen, tw, dy in ((0.775, 0.115, 0.052, 0.045), (0.818, 0.095, 0.045, 0.065), (0.742, 0.088, 0.042, 0.032)):
            wb.add_tuft(Vector((side * 0.105, -0.405 + dy * 0.15, tz)),
                        Vector((side * 0.065, tlen, -0.015)),
                        Vector((0.0, 0.012, tw)),
                        Vector((side * 0.030, 0.0, 0.0)),
                        Vector((side * 0.012, 0.018, -0.012)),
                        hw, "m_coat", "m_belly" if tz < 0.76 else "m_dark", smooth=False)


def _add_ruff_and_mane(wb):
    """Thick stylized jagged wolf ruff wrapping the neck, chest brisket, and shoulders."""
    # Upper dorsal spine crest tufts (neck -> withers -> mid-back).
    spine_tufts = [
        (-0.34, 0.915, 0.105, 0.062, 0.035, 0.030),
        (-0.28, 0.900, 0.145, 0.078, 0.046, 0.038),
        (-0.20, 0.902, 0.155, 0.084, 0.052, 0.032),
        (-0.11, 0.888, 0.132, 0.074, 0.048, 0.022),
        (-0.02, 0.855, 0.108, 0.060, 0.040, 0.014),
    ]
    for y, z, length, w, th, lift in spine_tufts:
        wdict = _chain_weights(y, TORSO_CHAIN)
        wb.add_tuft(Vector((0.0, y, z)),
                    Vector((0.0, length, lift)),
                    Vector((w * 1.15, 0.0, 0.0)),
                    Vector((0.0, 0.0, th)),
                    Vector((0.0, 0.022, -0.015)),
                    wdict, "m_dark", "m_dark", smooth=False)

    # Flanking shoulder & neck collar ruff rings (swept diagonally backward).
    ruff_layers = [
        (-0.29, 0.785, 0.135, 0.055, 0.140, 0.060, -0.032),
        (-0.22, 0.745, 0.168, 0.070, 0.165, 0.068, -0.042),
    ]
    for y, zc, rx, rz, tlen, tw, drop in ruff_layers:
        wdict = _chain_weights(y, TORSO_CHAIN)
        for deg in (28, 56, 86, 118, 148, -28, -56, -86, -118, -148):
            rad = math.radians(deg)
            sx = math.sin(rad)
            cz = math.cos(rad)
            base = Vector((sx * rx, y, zc + cz * rz))
            out_dir = Vector((sx * 0.45, 0.90, cz * 0.25 + drop)).normalized()
            tang = Vector((cz, 0.0, -sx)).normalized()
            norm = Vector((sx, -0.25, cz)).normalized()
            mbase = "m_dark" if cz > 0.35 else ("m_belly" if cz < -0.55 else "m_coat")
            mtip = "m_dark" if cz > 0.15 else ("m_belly" if cz < -0.65 else "m_coat")
            wb.add_tuft(base, out_dir * tlen, tang * tw, norm * 0.042,
                        Vector((sx * 0.018, 0.022, drop)),
                        wdict, mbase, mtip, smooth=False)

    # Plush chest brisket apron hanging in front of ribcage (pale warm fur).
    for ox, oy, oz, lvec, wvec in (
        (0.0, -0.275, 0.560, Vector((0, 0.06, -0.115)), Vector((0.095, 0, 0))),
        (-0.075, -0.255, 0.575, Vector((-0.025, 0.07, -0.105)), Vector((0.075, 0.02, 0))),
        (0.075, -0.255, 0.575, Vector((0.025, 0.07, -0.105)), Vector((0.075, -0.02, 0))),
    ):
        wb.add_tuft(Vector((ox, oy, oz)), lvec, wvec, Vector((0, -0.040, 0)),
                    Vector((0, 0.025, -0.015)), _chain_weights(oy, TORSO_CHAIN),
                    "m_belly", "m_coat", smooth=False)


def _leg_ring(cx, cy, cz, rx, ry, n=10, front_flat=0.0):
    pts = []
    for i in range(n):
        ang = 2.0 * math.pi * i / n  # 0 = -Y (front), going around
        x = cx + math.sin(ang) * rx
        y = cy - math.cos(ang) * ry
        if front_flat > 0.0 and math.cos(ang) > 0.4:
            y += front_flat * (math.cos(ang) - 0.4)
        pts.append(Vector((x, y, cz)))
    return pts


def _add_paw(wb, px, py, wdict):
    """Sculpted 4-toed arched canine paw seated flat on z = 0.0 with dark claws."""
    # Main metacarpal pad/dome
    wb.add_uv_ellipsoid(Vector((px, py + 0.008, 0.030)), (0.048, 0.060, 0.032),
                        wdict, "m_dark", segs=10, rings=6, smooth=True)
    # Four sculpted individual toes fanning gently forward, resting flat on z=0.0
    toes = (
        (-0.028, -0.048, 0.017, 0.028, 0.019),
        (-0.010, -0.060, 0.018, 0.032, 0.020),
        (0.010, -0.060, 0.018, 0.032, 0.020),
        (0.028, -0.048, 0.017, 0.028, 0.019),
    )
    for ox, oy, rx, ry, rz in toes:
        tc = Vector((px + ox, py + oy, rz - 0.001))
        wb.add_uv_ellipsoid(tc, (rx, ry, rz), wdict, "m_dark", segs=8, rings=5, smooth=True)
        wb.add_claw(tc + Vector((0, -ry * 0.65, -0.002)),
                    Vector((ox * 2.2, -1.0, -0.18)),
                    length=0.026, radius=0.008, wdict=wdict, mat_name="m_claw")


def _add_front_legs(wb):
    for side, upper_bone, lower_bone in ((-1.0, "thigh_fl", "shin_fl"), (1.0, "thigh_fr", "shin_fr")):
        sx = side * 0.160
        # Embedded scapula/shoulder top -> bulging elbow -> strong tapered forearm -> wrist -> paw
        specs = [
            (side * 0.118, -0.135, 0.725, 0.062, 0.105, 0.70, "chest"),
            (side * 0.155, -0.130, 0.625, 0.072, 0.098, 0.25, "chest"),
            (sx,           -0.118, 0.515, 0.064, 0.080, 0.0,  None),
            (sx,           -0.102, 0.405, 0.054, 0.066, 0.0,  None),  # elbow back
            (sx,           -0.140, 0.305, 0.049, 0.056, 0.0,  None),  # mid joint blend
            (sx,           -0.158, 0.215, 0.044, 0.048, 0.0,  None),
            (sx,           -0.164, 0.125, 0.040, 0.044, 0.0,  None),
            (sx,           -0.178, 0.060, 0.042, 0.048, 0.0,  None),  # pastern slope
            (sx,           -0.188, 0.028, 0.046, 0.052, 0.0,  None),
        ]
        rings = []
        ws = []
        for cx, cy, cz, rx, ry, body_blend, body_bone in specs:
            rings.append(_leg_ring(cx, cy, cz, rx, ry, n=10))
            if body_blend > 0.0:
                ws.append(_norm_weights({body_bone: body_blend, upper_bone: 1.0 - body_blend}))
            elif cz >= 0.34:
                ws.append({upper_bone: 1.0})
            elif cz <= 0.24:
                ws.append({lower_bone: 1.0})
            else:
                t = _smoothstep(0.34, 0.24, cz)
                ws.append(_norm_weights({upper_bone: 1.0 - t, lower_bone: t}))

        wb.add_loft(
            rings, ws,
            lambda ri, si, n, c: "m_dark" if c.z < 0.17 else (
                "m_belly" if c.z < 0.28 and math.cos(2 * math.pi * (si + 0.5) / n) < -0.2 else "m_coat"
            ),
            cap_start=True, cap_end=True, start_mat="m_coat", end_mat="m_dark", smooth=True, reverse=False
        )
        # Subtle elbow feather fur tuft
        wb.add_tuft(Vector((sx, -0.065, 0.425)),
                    Vector((0.0, 0.075, -0.032)), Vector((0.038, 0, 0)), Vector((0, 0, 0.034)),
                    Vector((0, 0.012, -0.010)), {upper_bone: 1.0}, "m_coat", "m_belly", smooth=False)
        _add_paw(wb, sx, -0.190, {lower_bone: 1.0})


def _add_hind_legs(wb):
    for side, upper_bone, lower_bone in ((-1.0, "thigh_bl", "shin_bl"), (1.0, "thigh_br", "shin_br")):
        sx = side * 0.160
        # Classic digitigrade canine rear leg: broad haunch -> forward stifle -> swept-back hock -> paw
        specs = [
            (side * 0.115, 0.165, 0.705, 0.066, 0.112, 0.70, "spine"),
            (side * 0.158, 0.150, 0.605, 0.076, 0.114, 0.25, "spine"),
            (sx,           0.112, 0.495, 0.068, 0.098, 0.0,  None),
            (sx,           0.098, 0.395, 0.056, 0.078, 0.0,  None),  # stifle/knee forward
            (sx,           0.178, 0.305, 0.049, 0.058, 0.0,  None),  # gaskin sweeps back
            (sx,           0.242, 0.230, 0.045, 0.052, 0.0,  None),  # distinct hock (ankle)!
            (sx,           0.206, 0.130, 0.040, 0.044, 0.0,  None),
            (sx,           0.178, 0.060, 0.042, 0.048, 0.0,  None),
            (sx,           0.168, 0.028, 0.046, 0.052, 0.0,  None),
        ]
        rings = []
        ws = []
        for cx, cy, cz, rx, ry, body_blend, body_bone in specs:
            rings.append(_leg_ring(cx, cy, cz, rx, ry, n=10))
            if body_blend > 0.0:
                ws.append(_norm_weights({body_bone: body_blend, upper_bone: 1.0 - body_blend}))
            elif cz >= 0.34:
                ws.append({upper_bone: 1.0})
            elif cz <= 0.24:
                ws.append({lower_bone: 1.0})
            else:
                t = _smoothstep(0.34, 0.24, cz)
                ws.append(_norm_weights({upper_bone: 1.0 - t, lower_bone: t}))

        wb.add_loft(
            rings, ws,
            lambda ri, si, n, c: "m_dark" if c.z < 0.17 else (
                "m_belly" if c.z < 0.36 and math.cos(2 * math.pi * (si + 0.5) / n) > 0.3 else "m_coat"
            ),
            cap_start=True, cap_end=True, start_mat="m_coat", end_mat="m_dark", smooth=True, reverse=False
        )
        # Subtle back hock/thigh plume tuft
        wb.add_tuft(Vector((sx, 0.245, 0.515)),
                    Vector((0.0, 0.072, -0.042)), Vector((0.040, 0, 0)), Vector((0, 0, 0.036)),
                    Vector((0, 0.012, -0.012)), {upper_bone: 1.0}, "m_coat", "m_dark", smooth=False)
        _add_paw(wb, sx, 0.165, {lower_bone: 1.0})


def _add_tail(wb):
    # Lush sweeping curved wolf tail buried inside the rump at root, flaring mid-plume, dark tip.
    specs = [
        (0.275, 0.725, 0.044, 0.048, 0.45),
        (0.355, 0.715, 0.056, 0.062, 0.15),
        (0.455, 0.665, 0.078, 0.088, 0.0),
        (0.555, 0.585, 0.086, 0.098, 0.0),
        (0.640, 0.495, 0.072, 0.082, 0.0),
        (0.708, 0.415, 0.046, 0.052, 0.0),
        (0.752, 0.365, 0.020, 0.022, 0.0),
    ]
    rings = []
    ws = []
    for y, z, rx, rz, sb in specs:
        rings.append(_torso_ring(y, z + rz, z - rz, rx, n=10, ridge=0.012, keel=0.18, pitch_deg=35.0))
        if sb > 0.0:
            ws.append(_norm_weights({"spine": sb, "tail_b": 1.0 - sb}))
        else:
            ws.append({"tail_b": 1.0})
    wb.add_loft(
        rings, ws,
        lambda ri, si, n, c: "m_dark" if (ri >= 4 or math.cos(2 * math.pi * (si + 0.5) / n) > 0.45) else (
            "m_belly" if math.cos(2 * math.pi * (si + 0.5) / n) < -0.55 and ri < 4 else "m_coat"
        ),
        cap_start=True, cap_end=True, start_mat="m_coat", end_mat="m_dark", smooth=True, reverse=True
    )
    # Jagged plume tail fur fins for stylized AAA read
    for y, z, side in ((0.48, 0.63, -1.0), (0.48, 0.63, 1.0), (0.58, 0.55, 0.0)):
        wb.add_tuft(Vector((side * 0.055, y, z)),
                    Vector((side * 0.028, 0.115, -0.075)),
                    Vector((0.028 if side == 0 else 0.0, 0.0, 0.048)),
                    Vector((0.042, 0.0, 0.024)),
                    Vector((0, 0.018, -0.016)),
                    {"tail_b": 1.0}, "m_dark", "m_dark", smooth=False)


def _add_synmergia_accent(wb):
    """Subtle weathered ancient collar band + hairline dormant teal trace + moss tufts."""
    y_pos = -0.305
    zc = 0.782
    wdict = _chain_weights(y_pos, TORSO_CHAIN)

    # Partial segmented collar ring hugging the neck/chest seam snugly (broken ancient artifact).
    rings = []
    ws = []
    n = 12
    for dy, thick in ((-0.018, 0.008), (0.018, 0.011)):
        # Sweep only left-front-right arc around lower/side neck so mane sits cleanly above
        pts = []
        for i in range(n):
            deg = -135.0 + (270.0 * i / (n - 1))  # wraps under chin/throat & up both sides
            rad = math.radians(deg)
            rx = 0.140 + thick
            rz = 0.128 + thick
            x = math.sin(rad) * rx
            z = zc + math.cos(rad) * rz - 0.012
            # Invert cos so deg=0 points straight DOWN under throat!
            z = zc - math.cos(rad) * rz - 0.006
            pts.append(Vector((x, y_pos + dy + abs(math.sin(rad)) * 0.025, z)))
        rings.append(pts)
        ws.append(wdict)

    # Extrude collar band manually as thin solid ribbon
    thick_in = 0.012
    for i in range(n - 1):
        p0, p1 = rings[0][i], rings[0][i + 1]
        p2, p3 = rings[1][i + 1], rings[1][i]
        center_ref = Vector((0, y_pos, zc))
        q0 = p0 + (center_ref - p0).normalized() * thick_in
        q1 = p1 + (center_ref - p1).normalized() * thick_in
        q2 = p2 + (center_ref - p2).normalized() * thick_in
        q3 = p3 + (center_ref - p3).normalized() * thick_in
        vo = [wb._add_vert(p, wdict) for p in (p0, p1, p2, p3)]
        vi = [wb._add_vert(q, wdict) for q in (q0, q1, q2, q3)]
        # Outer face: hairline teal glowing slot along the middle front arc
        mat = "m_teal" if i in (3, 4, 6, 7) else "m_plate"
        wb._face(vo, mat if i not in (3, 7) else "m_plate", smooth=False)
        wb._face([vi[3], vi[2], vi[1], vi[0]], "m_plate", smooth=False)
        wb._face([vo[0], vi[0], vi[1], vo[1]], "m_plate", smooth=False)
        wb._face([vo[3], vo[2], vi[2], vi[3]], "m_plate", smooth=False)

    # Small recessed dormant teal hex-tag medallion on the collar center-front
    tag_c = Vector((0.0, y_pos - 0.024, zc - 0.140))
    tag_ring_a = []
    tag_ring_b = []
    for k in range(6):
        a = math.radians(60 * k + 30)
        tag_ring_a.append(tag_c + Vector((math.cos(a) * 0.028, 0.008, math.sin(a) * 0.028)))
        tag_ring_b.append(tag_c + Vector((math.cos(a) * 0.022, -0.008, math.sin(a) * 0.022)))
    wb.add_loft([tag_ring_a, tag_ring_b], [wdict, wdict], lambda *a: "m_plate",
                cap_start=True, cap_end=True, start_mat="m_plate", end_mat="m_teal", smooth=False)

    # Two subtle weathered moss tufts tucked on the right shoulder collar seam
    wb.add_tuft(Vector((0.125, -0.275, 0.805)),
                Vector((0.025, 0.028, 0.024)), Vector((0.022, 0, 0)), Vector((0, 0.018, 0)),
                Vector((0.006, 0.008, 0.005)), wdict, "m_moss", "m_moss", smooth=False)
    wb.add_tuft(Vector((0.138, -0.262, 0.785)),
                Vector((0.022, 0.032, 0.010)), Vector((0.018, 0, 0)), Vector((0, 0.016, 0)),
                Vector((0.005, 0.006, -0.004)), wdict, "m_moss", "m_moss", smooth=False)


def build_body():
    wb = WolfBuilder([
        MAT_COAT, MAT_DARK, MAT_BELLY, MAT_NOSE,
        MAT_CLAW, MAT_EYE, MAT_PLATE, MAT_TEAL, MAT_MOSS, MAT_FANG, MAT_MOUTH,
    ])
    _add_torso_and_head(wb)
    _add_head_details(wb)
    _add_ruff_and_mane(wb)
    _add_front_legs(wb)
    _add_hind_legs(wb)
    _add_tail(wb)
    _add_synmergia_accent(wb)
    body = wb.finish("wolf_body")
    return [body]


def build_rig():
    # Exact 14-bone hierarchy matching the shipped enemy_wolf.glb.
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
    bone("spine", (0, 0.10, 0.70), (0, -0.06, 0.72), "root")
    bone("chest", (0, -0.06, 0.72), (0, -0.22, 0.78), "spine")
    bone("neck", (0, -0.22, 0.80), (0, -0.34, 0.82), "chest")
    bone("head", (0, -0.34, 0.84), (0, -0.50, 0.80), "neck")
    bone("thigh_bl", (-0.16, 0.18, 0.58), (-0.16, 0.18, 0.28), "spine")
    bone("shin_bl", (-0.16, 0.18, 0.28), (-0.16, 0.18, 0.06), "thigh_bl")
    bone("thigh_br", (0.16, 0.18, 0.58), (0.16, 0.18, 0.28), "spine")
    bone("shin_br", (0.16, 0.18, 0.28), (0.16, 0.18, 0.06), "thigh_br")
    bone("thigh_fl", (-0.16, -0.16, 0.58), (-0.16, -0.16, 0.28), "chest")
    bone("shin_fl", (-0.16, -0.16, 0.28), (-0.16, -0.16, 0.06), "thigh_fl")
    bone("thigh_fr", (0.16, -0.16, 0.58), (0.16, -0.16, 0.28), "chest")
    bone("shin_fr", (0.16, -0.16, 0.28), (0.16, -0.16, 0.06), "thigh_fr")
    bone("tail_b", (0, 0.26, 0.74), (0, 0.40, 0.72), "spine")

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def pose_arm(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="OBJECT")


def assign_weights(parts, arm):
    for p in parts:
        mw = p.matrix_world.copy()
        p.parent = arm
        p.matrix_world = mw
        mod = p.modifiers.new("Armature", "ARMATURE")
        mod.object = arm


def animate(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    # --- idle: calm breathing + subtle alert head turn + slow tail sway (48f) ---
    idle = model_export_lib.make_action(arm, "idle")
    model_export_lib.key_quat(arm, "spine", [(1, (0, 0, 0)), (24, (0.018, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "chest", [(1, (0, 0, 0)), (24, (-0.020, 0, 0)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "neck", [(1, (0, 0, 0)), (16, (0.02, 0, 0.03)), (34, (-0.01, 0, -0.025)), (48, (0, 0, 0))])
    model_export_lib.key_quat(arm, "tail_b", [(1, (0, 0, 0.16)), (24, (0, 0, -0.16)), (48, (0, 0, 0.16))])
    model_export_lib.key_quat(arm, "head", [
        (1, (0, 0, 0)), (14, (0, 0, 0.07)), (22, (0.02, 0, 0.01)), (34, (0, -0.04, -0.04)), (48, (0, 0, 0)),
    ])

    # --- walk: 32f diagonal quadruped TROT cycle at 30fps ---
    walk = model_export_lib.make_action(arm, "walk")
    swing = 0.56
    phases = ((1, 0.0), (9, math.pi / 2), (17, math.pi), (25, 3 * math.pi / 2), (32, 2 * math.pi))

    def cycle(phase_offset):
        return [(f, (swing * math.sin(p + phase_offset), 0, 0)) for f, p in phases]

    model_export_lib.key_quat(arm, "thigh_fl", cycle(0.0))      # diagonal pair A
    model_export_lib.key_quat(arm, "thigh_br", cycle(0.0))
    model_export_lib.key_quat(arm, "thigh_fr", cycle(math.pi))  # diagonal pair B
    model_export_lib.key_quat(arm, "thigh_bl", cycle(math.pi))
    model_export_lib.key_quat(arm, "shin_fl", [(f, (max(0.0, -0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
    model_export_lib.key_quat(arm, "shin_fr", [(f, (max(0.0, 0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
    model_export_lib.key_quat(arm, "shin_bl", [(f, (max(0.0, 0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
    model_export_lib.key_quat(arm, "shin_br", [(f, (max(0.0, -0.55 * math.sin(p + 0.6)), 0, 0)) for f, p in phases])
    model_export_lib.key_quat(arm, "spine", [(f, (0.02 * math.cos(p * 2.0), 0, 0.03 * math.sin(p))) for f, p in phases])
    model_export_lib.key_quat(arm, "chest", [(f, (-0.018 * math.cos(p * 2.0), 0, -0.025 * math.sin(p))) for f, p in phases])
    model_export_lib.key_quat(arm, "head", [(f, (0.02 * math.sin(p * 2.0), 0, 0.02 * math.sin(p + math.pi))) for f, p in phases])
    model_export_lib.key_quat(arm, "tail_b", [(f, (0.04 * math.cos(p * 2.0), 0, 0.14 * math.sin(p))) for f, p in phases])

    for a in (idle, walk):
        a.use_fake_user = True
    arm.animation_data.action = walk
    bpy.ops.object.mode_set(mode="OBJECT")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)

    global MAT_COAT, MAT_DARK, MAT_BELLY, MAT_NOSE, MAT_CLAW, MAT_EYE
    global MAT_PLATE, MAT_TEAL, MAT_MOSS, MAT_FANG, MAT_MOUTH
    MAT_COAT = make_mat("m_coat", COL_COAT, rough=0.90)
    MAT_DARK = make_mat("m_dark", COL_DARK, rough=0.92)
    MAT_BELLY = make_mat("m_belly", COL_BELLY, rough=0.94)
    MAT_NOSE = make_mat("m_nose", COL_NOSE, rough=0.38)
    MAT_CLAW = make_mat("m_claw", COL_CLAW, rough=0.52)
    MAT_EYE = make_mat("m_eye", COL_EYE, rough=0.22, emission=COL_EYE, emission_strength=1.8)
    MAT_PLATE = make_mat("m_plate", COL_PLATE, rough=0.58, metal=0.42)
    MAT_TEAL = make_mat("m_teal", COL_TEAL, rough=0.25, emission=COL_TEAL, emission_strength=1.6)
    MAT_MOSS = make_mat("m_moss", COL_MOSS, rough=0.96)
    MAT_FANG = make_mat("m_fang", COL_FANG, rough=0.42)
    MAT_MOUTH = make_mat("m_mouth", COL_MOUTH, rough=0.75)

    parts = build_body()
    arm = build_rig()
    pose_arm(arm)
    assign_weights(parts, arm)
    animate(arm)
    model_export_lib.export_model(
        RIG, OUT, ["idle", "walk"],
        {"idle": 0.0, "walk": 1.6},
        base_out="/tmp/synmergia_models/_wolf_base.glb",
        clip_dir="/tmp/synmergia_models/_wolf_clips",
    )
    print("GEN_WOLF_DONE -> " + OUT)


if __name__ == "__main__":
    main()
