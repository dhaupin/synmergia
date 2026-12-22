#!/usr/bin/env python3
"""Generate Synmergia's 3 stylized cyber-organic world marker 3D models.

Models emitted (single mesh 'Body', single material, COLOR_0 vertex colors, Y-up):
  - game/data/models/markers/marker_ancient_door.glb   (1.6 x 2.8 x 0.5 m)
  - game/data/models/markers/marker_moon_gate.glb      (2.2 x 4.4 x 0.6 m)
  - game/data/models/markers/marker_concord_stone.glb  (0.7 x 2.2 x 0.7 m)

Studio preview contact sheets (3/4 front + back, Cycles CPU):
  - game/data/art/screenshots/marker_ancient_door.png
  - game/data/art/screenshots/marker_moon_gate.png
  - game/data/art/screenshots/marker_concord_stone.png

Art canon: labs/art-direction.md
  - Stylized cyber-organic monoliths with beveled carved stone, dark recesses,
    twisted organic roots, layered olive-green moss pads, pale teal dormant
    circuit tracery, warm gold centerpiece trim, and the Agent Core 4-point
    star mandala emblem. ZERO violet or magenta.

Engine contract (game/core/world/marker_body.gd + marker_material.gd):
  - Each GLB MUST carry ONE MeshInstance3D ('Body') centered on (0,0,0),
    strictly inside its authored collider bounding box, with COLOR_0 vertex
    colors (MarkerMaterial replaces the material override and multiplies
    vertex_color * albedo_color * stone_grain).
  - Blender Z-up, front facing -Y -> glTF Y-up, front facing +Z.

Usage:
  blender --background --factory-startup --python scripts/gen_marker_models_blender.py
  blender --background --factory-startup --python scripts/gen_marker_models_blender.py -- --no-render
  blender --background --factory-startup --python scripts/gen_marker_models_blender.py -- --only moon_gate
"""

import json
import math
import os
import struct
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_MODEL_DIR = os.path.join(REPO_ROOT, "game", "data", "models", "markers")
OUT_SHOT_DIR = os.path.join(REPO_ROOT, "game", "data", "art", "screenshots")
TMP_RENDER_DIR = "/tmp/synmergia_marker_renders"

# Exact collider / seat bounds in Godot (X=width, Y=height, Z=depth).
# In Blender Z-up: X=width, Y=depth, Z=height.
SPECS = {
    "ancient_door": {
        "id": "marker_ancient_door",
        "size_godot": (1.6, 2.8, 0.5),
        "size_bl": (1.6, 0.5, 2.8),
        "cam_dist": 4.9,
        "cam_z": 0.25,
    },
    "moon_gate": {
        "id": "marker_moon_gate",
        "size_godot": (2.2, 4.4, 0.6),
        "size_bl": (2.2, 0.6, 4.4),
        "cam_dist": 7.6,
        "cam_z": 0.35,
    },
    "concord_stone": {
        "id": "marker_concord_stone",
        "size_godot": (0.7, 2.2, 0.7),
        "size_bl": (0.7, 0.7, 2.2),
        "cam_dist": 3.7,
        "cam_z": 0.12,
    },
}


# ---------------------------------------------------------------------------
# Color canon (sRGB hex -> linear RGBA)
# ZERO violet or magenta anywhere.
# ---------------------------------------------------------------------------
def _srgb_to_lin(c):
    if c <= 0.04045:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def hex_rgba(h):
    h = h.lstrip("#")
    r = int(h[0:2], 16) / 255.0
    g = int(h[2:4], 16) / 255.0
    b = int(h[4:6], 16) / 255.0
    return (_srgb_to_lin(r), _srgb_to_lin(g), _srgb_to_lin(b), 1.0)


def lerp_rgba(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(4))


# Palette tags help vertex shading decide whether to apply weathering/AO vs
# keeping emissive teal/gold inlays crisp and luminous.
PALETTE = {
    "stone_hi": hex_rgba("#c8c8c3"),     # chamfered edges & raised highlights
    "stone": hex_rgba("#a8abaa"),        # main dressed stone
    "stone_mid": hex_rgba("#909495"),    # secondary monolith faces
    "stone_dark": hex_rgba("#727679"),   # plinths & shadow courses
    "slate": hex_rgba("#585e63"),        # dark alloy / structural frame trim
    "recess": hex_rgba("#2b3033"),       # carved grooves & rune pockets
    "deep": hex_rgba("#25292b"),         # deepest recesses
    "root_dark": hex_rgba("#382b1f"),    # deep bark crevices
    "root": hex_rgba("#4a3b2c"),         # canon bark-brown twisted roots
    "root_hi": hex_rgba("#64503b"),      # sunlit root ridges
    "moss_dark": hex_rgba("#415235"),    # moss shadow edge
    "moss": hex_rgba("#586d48"),         # canon olive-green moss
    "moss_hi": hex_rgba("#728959"),      # sunlit moss tips
    "teal_deep": hex_rgba("#356a6a"),    # halo around dormant circuits
    "teal": hex_rgba("#80c0c0"),         # canon dormant tech circuit inlays
    "teal_core": hex_rgba("#b0e6e6"),    # bright center of dormant core/nodes
    "gold_dark": hex_rgba("#8f733d"),    # gold bevel shadow
    "gold": hex_rgba("#c0a060"),         # canon warm gold trim
    "gold_hi": hex_rgba("#e2c580"),      # gold crest highlight
}

TAG_STONE = 0
TAG_RECESS = 1
TAG_ROOT = 2
TAG_MOSS = 3
TAG_TEAL = 4
TAG_GOLD = 5


# ---------------------------------------------------------------------------
# Lightweight geometry builder collecting into one BMesh with per-face color
# tags & smooth/flat flags so every model exports as ONE clean MeshInstance3D.
# ---------------------------------------------------------------------------
class MarkerBuilder:
    def __init__(self, spec_key):
        self.spec = SPECS[spec_key]
        sx, sy, sz = self.spec["size_bl"]
        self.hx, self.hy, self.hz = sx * 0.5, sy * 0.5, sz * 0.5
        self.bm = bmesh.new()
        self.color_layer = self.bm.loops.layers.color.new("Col")
        # Track base linear RGB + shading tag per face via parallel lists
        # (populated right after each primitive adds its new faces).
        self.face_info = {}  # BMFace -> (base_rgba, tag, no_ao)

    def _register_faces(self, faces, rgba, tag=TAG_STONE, smooth=False, no_ao=False):
        for f in faces:
            f.smooth = smooth
            self.face_info[f] = (rgba, tag, no_ao)

    def _new_verts_faces(self, before_faces, rgba, tag=TAG_STONE, smooth=False, no_ao=False):
        added = [f for f in self.bm.faces if f not in before_faces]
        self._register_faces(added, rgba, tag=tag, smooth=smooth, no_ao=no_ao)
        return added

    def _transform_verts(self, verts, mat):
        for v in verts:
            v.co = mat @ v.co

    def _bevel_verts_edges(self, verts, width, segments=1, clamp=True):
        edges = list({e for v in verts for e in v.link_edges})
        if not edges or width <= 0.0:
            return []
        res = bmesh.ops.bevel(
            self.bm,
            geom=edges,
            offset=width,
            segments=segments,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=clamp,
        )
        return res["faces"]

    def add_box(self, center, size, color="stone", bevel=0.0, rot=None,
                tag=TAG_STONE, smooth=False, bevel_segments=1, bevel_color=None,
                no_ao=False):
        """Add a centered (optionally beveled, optionally rotated) box."""
        before = set(self.bm.faces)
        sx, sy, sz = size
        scale_mat = Matrix.Diagonal((sx, sy, sz, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=scale_mat)
        verts = res["verts"]
        bvel_faces = []
        if bevel > 0.0:
            # Clamp bevel safely below smallest half-extent.
            max_b = min(sx, sy, sz) * 0.42
            b = min(bevel, max_b)
            if b > 0.0005:
                bvel_faces = self._bevel_verts_edges(verts, b, segments=bevel_segments)
        # Re-gather all connected verts created in this island
        added_faces = [f for f in self.bm.faces if f not in before]
        added_verts = list({v for f in added_faces for v in f.verts})
        mat = Matrix.Translation(Vector(center))
        if rot is not None:
            mat = mat @ rot.to_matrix().to_4x4()
        self._transform_verts(added_verts, mat)
        rgba = PALETTE[color] if isinstance(color, str) else color
        hi_rgba = (PALETTE[bevel_color] if isinstance(bevel_color, str) else bevel_color) if bevel_color else None
        bvel_set = set(bvel_faces)
        for f in added_faces:
            f.smooth = smooth
            use_col = hi_rgba if (hi_rgba is not None and f in bvel_set) else rgba
            self.face_info[f] = (use_col, tag, no_ao)
        return added_faces

    def add_prism(self, points_2d, depth, center=(0, 0, 0), axis="Y",
                  bevel=0.0, taper=1.0, color="stone", bevel_color=None,
                  tag=TAG_STONE, smooth=False, no_ao=False):
        """Extrude a 2D convex/concave polygon along axis ('Y'=front/back, 'Z'=vertical, 'X'=left/right).

        For axis='Y': points_2d are (x, z), extruded across y in [-depth/2, +depth/2].
        For axis='Z': points_2d are (x, y), extruded across z in [-depth/2, +depth/2].
        For axis='X': points_2d are (y, z), extruded across x in [-depth/2, +depth/2].
        `taper` scales the +end ring relative to the -end ring.
        """
        before = set(self.bm.faces)
        n = len(points_2d)
        hd = depth * 0.5
        cx, cy, cz = center

        def to_3d(u, v, w, scale):
            us, vs = u * scale, v * scale
            if axis == "Y":
                return Vector((cx + us, cy + w, cz + vs))
            elif axis == "Z":
                return Vector((cx + us, cy + vs, cz + w))
            else:
                return Vector((cx + w, cy + us, cz + vs))

        # Ensure CCW ordering so face normals point outward
        area = 0.0
        for i in range(n):
            x0, y0 = points_2d[i]
            x1, y1 = points_2d[(i + 1) % n]
            area += x0 * y1 - x1 * y0
        pts = list(points_2d)
        if area < 0.0:
            pts.reverse()

        ring_a = [self.bm.verts.new(to_3d(p[0], p[1], -hd, 1.0)) for p in pts]
        ring_b = [self.bm.verts.new(to_3d(p[0], p[1], hd, taper)) for p in pts]

        # Build side faces & caps with outward normals
        self.bm.faces.new(list(reversed(ring_a)))
        self.bm.faces.new(ring_b)
        for i in range(n):
            j = (i + 1) % n
            self.bm.faces.new([ring_a[i], ring_a[j], ring_b[j], ring_b[i]])

        added_faces = [f for f in self.bm.faces if f not in before]
        bmesh.ops.recalc_face_normals(self.bm, faces=added_faces)

        bvel_faces = []
        if bevel > 0.0:
            # Only bevel the cap perimeter + vertical edges smoothly
            island_verts = list({v for f in added_faces for v in f.verts})
            edges = list({e for v in island_verts for e in v.link_edges})
            res = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=bevel,
                segments=1,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
            bvel_faces = res["faces"]
            added_faces = [f for f in self.bm.faces if f not in before]

        rgba = PALETTE[color] if isinstance(color, str) else color
        hi_rgba = (PALETTE[bevel_color] if isinstance(bevel_color, str) else bevel_color) if bevel_color else None
        bvel_set = set(bvel_faces)
        for f in added_faces:
            f.smooth = smooth
            self.face_info[f] = (hi_rgba if (hi_rgba is not None and f in bvel_set) else rgba, tag, no_ao)
        return added_faces

    def add_cylinder(self, center, r_bot, r_top, height, segs=12, axis="Z",
                     color="stone", bevel=0.0, bevel_color=None, rot_offset=0.0,
                     tag=TAG_STONE, smooth=False, cap=True, no_ao=False):
        pts = []
        for i in range(segs):
            a = rot_offset + (2.0 * math.pi * i) / segs
            pts.append((math.cos(a) * r_bot, math.sin(a) * r_bot))
        taper = (r_top / r_bot) if r_bot > 1e-6 else 1.0
        return self.add_prism(
            pts, height, center=center, axis=axis, bevel=bevel, taper=taper,
            color=color, bevel_color=bevel_color, tag=tag, smooth=smooth, no_ao=no_ao
        )

    def add_ring_arch(self, center_xz, y_center, r_in, r_out, depth,
                      segs=28, a_start=0.0, a_end=2.0 * math.pi,
                      chamfer=0.0, color="stone", chamfer_color="stone_hi",
                      tag=TAG_STONE, smooth_radial=False, no_ao=False):
        """Build a clean beveled ring or arc lying in the XZ plane (extruded along Y).

        Produces outward-facing quads with optional crisp front/back chamfers on
        both inner and outer rims (no self-intersecting bevel glitches!).
        """
        cx, cz = center_xz
        closed = abs((a_end - a_start) - 2.0 * math.pi) < 1e-4
        steps = segs if closed else segs
        hd = depth * 0.5
        c = min(chamfer, (r_out - r_in) * 0.35, depth * 0.35) if chamfer > 0 else 0.0

        # Cross-section profile in (r, y_local) CCW order around the ring tube
        if c > 0.0005:
            profile = [
                (r_out - c, -hd, True),
                (r_out, -hd + c, False),
                (r_out, hd - c, False),
                (r_out - c, hd, True),
                (r_in + c, hd, True),
                (r_in, hd - c, False),
                (r_in, -hd + c, False),
                (r_in + c, -hd, True),
            ]
        else:
            profile = [
                (r_out, -hd, False),
                (r_out, hd, False),
                (r_in, hd, False),
                (r_in, -hd, False),
            ]
        m = len(profile)
        rings = []
        count = steps if closed else steps + 1
        for i in range(count):
            t = i / steps
            ang = a_start + (a_end - a_start) * t
            ca, sa = math.cos(ang), math.sin(ang)
            ring = []
            for r, yl, _is_ch in profile:
                ring.append(self.bm.verts.new(Vector((cx + ca * r, y_center + yl, cz + sa * r))))
            rings.append(ring)

        before = set(self.bm.faces)
        rgba = PALETTE[color] if isinstance(color, str) else color
        hi_rgba = (PALETTE[chamfer_color] if isinstance(chamfer_color, str) else chamfer_color) if chamfer_color else rgba
        seg_count = steps
        for i in range(seg_count):
            ra = rings[i]
            rb = rings[(i + 1) % count]
            for k in range(m):
                kn = (k + 1) % m
                f = self.bm.faces.new([ra[k], ra[kn], rb[kn], rb[k]])
                # Chamfer faces sit right at bevel transitions (odd indices when chamfer > 0)
                is_chamfer = (c > 0.0005 and k in (0, 2, 4, 6))
                f.smooth = smooth_radial
                self.face_info[f] = (hi_rgba if is_chamfer else rgba, tag, no_ao)

        if not closed:
            self.bm.faces.new(list(reversed(rings[0])))
            self.bm.faces.new(rings[-1])
            for f in (set(self.bm.faces) - before):
                if f not in self.face_info:
                    f.smooth = False
                    self.face_info[f] = (rgba, tag, no_ao)

        added = [f for f in self.bm.faces if f not in before]
        bmesh.ops.recalc_face_normals(self.bm, faces=added)
        return added

    def add_tube(self, points, radii, sides=7, color="root", tag=TAG_ROOT,
                 smooth=True, cap_end=True, twist=0.0, flat_scale_y=1.0, no_ao=False):
        """Sweep a smooth tapered organic tube along a polyline of 3D Vector points.

        Uses parallel-transport frames to prevent pinching/twisting flips on curves.
        `radii` is a list matching `points` (or a single float).
        """
        pts = [Vector(p) for p in points]
        n = len(pts)
        if n < 2:
            return []
        if isinstance(radii, (int, float)):
            rads = [float(radii)] * n
        else:
            rads = [float(r) for r in radii]

        # Build parallel transport frames along curve
        tangents = []
        for i in range(n):
            if i == 0:
                t = pts[1] - pts[0]
            elif i == n - 1:
                t = pts[-1] - pts[-2]
            else:
                t = pts[i + 1] - pts[i - 1]
            if t.length < 1e-6:
                t = Vector((0, 0, 1))
            tangents.append(t.normalized())

        ref = Vector((0, 1, 0)) if abs(tangents[0].y) < 0.85 else Vector((1, 0, 0))
        normal = tangents[0].cross(ref).normalized()
        rings = []
        for i in range(n):
            t = tangents[i]
            if i > 0:
                axis = tangents[i - 1].cross(t)
                if axis.length > 1e-6:
                    ang = tangents[i - 1].angle(t)
                    normal = (Matrix.Rotation(ang, 3, axis.normalized()) @ normal).normalized()
            binorm = t.cross(normal).normalized()
            r = max(0.0025, rads[i])
            phase = twist * (i / max(1, n - 1))
            ring = []
            for s in range(sides):
                a = phase + (2.0 * math.pi * s) / sides
                # Slight organic bark ripple
                flute = 1.0 + 0.08 * math.sin(a * 3.0 + i * 0.9)
                off = (normal * math.cos(a) + binorm * (math.sin(a) * flat_scale_y)) * (r * flute)
                ring.append(self.bm.verts.new(pts[i] + off))
            rings.append(ring)

        before = set(self.bm.faces)
        rgba = PALETTE[color] if isinstance(color, str) else color
        hi_col = PALETTE["root_hi"] if tag == TAG_ROOT else rgba
        dk_col = PALETTE["root_dark"] if tag == TAG_ROOT else rgba
        for i in range(n - 1):
            ra, rb = rings[i], rings[i + 1]
            t_mid = (i + 0.5) / max(1, n - 1)
            # Subtle root darkening near soil base, warm ridge toward mid
            col = lerp_rgba(dk_col, rgba, min(1.0, t_mid * 2.2)) if tag == TAG_ROOT else rgba
            col = lerp_rgba(col, hi_col, max(0.0, 0.35 * (t_mid - 0.3))) if tag == TAG_ROOT else col
            for s in range(sides):
                sn = (s + 1) % sides
                f = self.bm.faces.new([ra[s], ra[sn], rb[sn], rb[s]])
                f.smooth = smooth
                self.face_info[f] = (col, tag, no_ao)

        if cap_end:
            f0 = self.bm.faces.new(list(reversed(rings[0])))
            f0.smooth = smooth
            self.face_info[f0] = (dk_col, tag, no_ao)
            tip_pt = pts[-1] + tangents[-1] * max(0.004, rads[-1] * 1.4)
            vtip = self.bm.verts.new(tip_pt)
            for s in range(sides):
                sn = (s + 1) % sides
                ft = self.bm.faces.new([rings[-1][s], rings[-1][sn], vtip])
                ft.smooth = smooth
                self.face_info[ft] = (rgba, tag, no_ao)

        added = [f for f in self.bm.faces if f not in before]
        bmesh.ops.recalc_face_normals(self.bm, faces=added)
        return added

    def add_moss_pad(self, center, radii, rot=None, color="moss", tag=TAG_MOSS,
                     subdiv=1, squash_bottom=True):
        """Add an organic rounded moss cushion (icosphere shaped into a draped pad)."""
        before = set(self.bm.faces)
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=subdiv, radius=1.0)
        verts = res["verts"]
        rx, ry, rz = radii
        cx, cy, cz = center
        seed = cx * 7.3 + cy * 13.1 + cz * 5.7
        rmat = rot.to_matrix() if rot is not None else Matrix.Identity(3)
        for v in verts:
            p = v.co.copy()
            # Organic lobe undulation
            bump = 1.0 + 0.16 * math.sin(p.x * 4.2 + seed) * math.cos(p.y * 3.8 - seed * 0.7)
            bump += 0.10 * math.cos(p.z * 5.1 + p.x * 2.5 + seed)
            p.x *= rx * bump
            p.y *= ry * bump
            if squash_bottom and p.z < 0.0:
                p.z *= rz * 0.35
            else:
                p.z *= rz * bump
            v.co = Vector(center) + (rmat @ p)
        added = [f for f in self.bm.faces if f not in before]
        rgba = PALETTE[color] if isinstance(color, str) else color
        for f in added:
            f.smooth = True
            self.face_info[f] = (rgba, tag, False)
        return added

    def add_moss_cluster(self, center, spread, base_r, count=4, hang_down=0.0, axis_y_sign=0.0):
        """Cluster overlapping organic moss cushions along a ledge, optionally dripping downward."""
        cx, cy, cz = center
        sx, sy, sz = spread
        for i in range(count):
            t = (i / max(1, count - 1)) - 0.5 if count > 1 else 0.0
            ang = i * 2.399 + cx * 3.1 + cz * 1.7
            ox = t * sx + math.cos(ang) * sx * 0.12
            oy = math.sin(ang) * sy * 0.45
            oz = math.sin(ang * 1.3) * sz * 0.35
            sc = 0.78 + 0.34 * (0.5 + 0.5 * math.sin(i * 1.9 + cx * 5.0))
            col = "moss_hi" if i % 3 == 0 else ("moss" if i % 3 == 1 else "moss_dark")
            self.add_moss_pad(
                (cx + ox, cy + oy, cz + oz),
                (base_r[0] * sc, base_r[1] * sc, base_r[2] * sc),
                color=col, subdiv=1, squash_bottom=True
            )
            if hang_down > 0.0 and i % 2 == 0:
                # Teardrop hanging moss tendril trailing down the stone face
                hy = cy + oy + axis_y_sign * base_r[1] * 0.55
                hl = hang_down * (0.65 + 0.55 * (0.5 + 0.5 * math.cos(i * 2.7 + cz)))
                pts = [
                    (cx + ox, hy, cz + oz),
                    (cx + ox + 0.01 * math.sin(i), hy + axis_y_sign * 0.008, cz + oz - hl * 0.48),
                    (cx + ox - 0.008 * math.cos(i), hy + axis_y_sign * 0.004, cz + oz - hl),
                ]
                self.add_tube(
                    pts,
                    [base_r[0] * 0.32, base_r[0] * 0.24, 0.007],
                    sides=5, color="moss_dark" if i % 4 == 0 else "moss",
                    tag=TAG_MOSS, smooth=True, cap_end=True, flat_scale_y=0.55
                )

    def add_agent_core_emblem(self, center, y_sign, outer_r, thickness=0.032):
        """Build the canonical Synmergia Agent Core 4-point star mandala emblem.

        Facing along y_sign (-1 = front -Y, +1 = back +Y).
        Layers from back to front:
          1. Deep dark octagonal socket backing
          2. Beveled stone/slate outer rim with 4 cardinal notch bosses
          3. Warm gold inner ring trim
          4. Sharp 4-point primary star (gold outer bevel + pale teal core)
          5. 4 slender diagonal secondary rays in dormant teal
        """
        cx, cy, cz = center
        d = y_sign

        # 1. Dark recessed backing octagon
        self.add_cylinder(
            (cx, cy + d * thickness * 0.15, cz),
            outer_r * 0.94, outer_r * 0.94, thickness * 0.5,
            segs=8, axis="Y", rot_offset=math.pi / 8.0,
            color="deep", tag=TAG_RECESS, smooth=False, no_ao=True
        )
        # 2. Outer beveled stone/gold mandala frame ring
        self.add_ring_arch(
            (cx, cz), cy + d * thickness * 0.35,
            outer_r * 0.80, outer_r, thickness * 0.95,
            segs=16, chamfer=outer_r * 0.04,
            color="slate", chamfer_color="stone_hi", tag=TAG_STONE, smooth_radial=False
        )
        # 3. Thin warm gold centerpiece ring
        self.add_ring_arch(
            (cx, cz), cy + d * thickness * 0.55,
            outer_r * 0.68, outer_r * 0.78, thickness * 0.75,
            segs=16, chamfer=outer_r * 0.025,
            color="gold", chamfer_color="gold_hi", tag=TAG_GOLD, smooth_radial=False, no_ao=True
        )
        # 4. Cardinal stone/gold notch tabs at N/S/E/W
        for ang in (0.0, math.pi * 0.5, math.pi, math.pi * 1.5):
            nx = cx + math.cos(ang) * outer_r * 0.92
            nz = cz + math.sin(ang) * outer_r * 0.92
            w = outer_r * 0.16
            h = outer_r * 0.18
            sx, sz = (h, w) if abs(math.cos(ang)) > 0.5 else (w, h)
            self.add_box(
                (nx, cy + d * thickness * 0.72, nz), (sx, thickness * 0.65, sz),
                color="gold", bevel=outer_r * 0.02, bevel_color="gold_hi", tag=TAG_GOLD, no_ao=True
            )

        # 5. Four slender diagonal teal secondary rays
        diag_pts = []
        for i in range(8):
            a = math.pi * 0.25 + i * math.pi * 0.25
            rad = outer_r * (0.58 if i % 2 == 0 else 0.14)
            diag_pts.append((math.cos(a) * rad, math.sin(a) * rad))
        self.add_prism(
            diag_pts, thickness * 0.60,
            center=(cx, cy + d * thickness * 0.55, cz), axis="Y",
            color="teal_deep", tag=TAG_TEAL, smooth=False, no_ao=True
        )

        # 6. Sharp 4-point primary star (outer gold casing)
        star_gold = []
        for i in range(8):
            a = i * math.pi * 0.25
            rad = outer_r * (0.82 if i % 2 == 0 else 0.24)
            star_gold.append((math.cos(a) * rad, math.sin(a) * rad))
        self.add_prism(
            star_gold, thickness * 0.78,
            center=(cx, cy + d * thickness * 0.78, cz), axis="Y",
            taper=1.0, bevel=outer_r * 0.015,
            color="gold", bevel_color="gold_hi", tag=TAG_GOLD, smooth=False, no_ao=True
        )

        # 7. Inner glowing dormant teal 4-point star core
        star_teal = []
        for i in range(8):
            a = i * math.pi * 0.25
            rad = outer_r * (0.66 if i % 2 == 0 else 0.15)
            star_teal.append((math.cos(a) * rad, math.sin(a) * rad))
        self.add_prism(
            star_teal, thickness * 0.48,
            center=(cx, cy + d * thickness * 1.12, cz), axis="Y",
            color="teal", tag=TAG_TEAL, smooth=False, no_ao=True
        )

        # 8. Bright core diamond jewel
        diamond = [(0, outer_r * 0.16), (outer_r * 0.16, 0), (0, -outer_r * 0.16), (-outer_r * 0.16, 0)]
        self.add_prism(
            diamond, thickness * 0.36,
            center=(cx, cy + d * thickness * 1.32, cz), axis="Y",
            color="teal_core", tag=TAG_TEAL, smooth=False, no_ao=True
        )

    def add_circuit_channel(self, points_xz, y_surface, y_sign, width=0.028,
                            depth=0.016, nodes_at=(), core_color="teal"):
        """Carve a raised-edged dark recess strip carrying a glowing teal circuit trace."""
        d = y_sign
        for i in range(len(points_xz) - 1):
            x0, z0 = points_xz[i]
            x1, z1 = points_xz[i + 1]
            dx, dz = x1 - x0, z1 - z0
            seg_len = math.hypot(dx, dz)
            if seg_len < 1e-4:
                continue
            mx, mz = (x0 + x1) * 0.5, (z0 + z1) * 0.5
            ang = math.atan2(dz, dx)
            # Dark backing channel
            from mathutils import Euler
            rot = Euler((0.0, -ang, 0.0), "XYZ")
            self.add_box(
                (mx, y_surface + d * depth * 0.25, mz),
                (seg_len + width * 0.9, depth * 0.85, width * 1.45),
                rot=rot, color="deep", tag=TAG_RECESS, no_ao=True
            )
            # Inner glowing teal line
            self.add_box(
                (mx, y_surface + d * depth * 0.72, mz),
                (seg_len + width * 0.35, depth * 0.45, width * 0.62),
                rot=rot, color=core_color, tag=TAG_TEAL, no_ao=True
            )
        # Diamond junction nodes
        for idx in nodes_at:
            nx, nz = points_xz[idx]
            nw = width * 1.15
            self.add_prism(
                [(0, nw), (nw, 0), (0, -nw), (-nw, 0)], depth * 0.95,
                center=(nx, y_surface + d * depth * 0.55, nz), axis="Y",
                color="deep", tag=TAG_RECESS, no_ao=True
            )
            iw = width * 0.65
            self.add_prism(
                [(0, iw), (iw, 0), (0, -iw), (-iw, 0)], depth * 0.62,
                center=(nx, y_surface + d * depth * 0.92, nz), axis="Y",
                color="teal_core", tag=TAG_TEAL, no_ao=True
            )

    def add_rubble(self, center, size, yaw=0.0, color="stone_dark"):
        from mathutils import Euler
        self.add_box(
            center, size, bevel=min(size) * 0.22,
            rot=Euler((0.05 * math.sin(yaw * 3.0), 0.06 * math.cos(yaw * 2.0), yaw), "XYZ"),
            color=color, bevel_color="stone", tag=TAG_STONE
        )

    def clamp_and_shade(self):
        """Clamp stray vertices strictly inside collider bounds and bake vertex colors.

        Applies subtle vertical AO near the base plinth, top-light lift, cool
        shadow grounding on undersides, and gentle painterly stone micro-variation
        while keeping teal/gold emissive inlays vibrant and crisp.
        """
        sx, sy, sz = self.spec["size_bl"]
        # Reserve tiny 0.0005 m safety margin inside collider box
        mx, my, mz = self.hx - 0.0005, self.hy - 0.0005, self.hz - 0.0005
        for v in self.bm.verts:
            if v.co.x < -mx:
                v.co.x = -mx
            elif v.co.x > mx:
                v.co.x = mx
            if v.co.y < -my:
                v.co.y = -my
            elif v.co.y > my:
                v.co.y = my
            if v.co.z < -mz:
                v.co.z = -mz
            elif v.co.z > mz:
                v.co.z = mz

        self.bm.normal_update()
        shadow_tint = PALETTE["deep"]
        hi_tint = PALETTE["stone_hi"]

        for f in self.bm.faces:
            base_rgba, tag, no_ao = self.face_info.get(f, (PALETTE["stone"], TAG_STONE, False))
            fn = f.normal
            for loop in f.loops:
                co = loop.vert.co
                n = loop.vert.normal if f.smooth else fn
                # Normalize height 0 (bottom) .. 1 (top)
                h01 = (co.z + self.hz) / max(0.01, sz)

                if tag in (TAG_TEAL, TAG_GOLD):
                    # Keep emissive teal & gold crisp and clean
                    col = base_rgba
                elif tag == TAG_RECESS:
                    col = lerp_rgba(PALETTE["deep"], base_rgba, 0.75 + 0.25 * h01)
                elif tag == TAG_MOSS:
                    up = max(0.0, n.z)
                    side = 0.5 + 0.5 * n.z
                    col = lerp_rgba(PALETTE["moss_dark"], base_rgba, 0.45 + 0.55 * side)
                    col = lerp_rgba(col, PALETTE["moss_hi"], up * 0.35)
                elif tag == TAG_ROOT:
                    up = max(0.0, n.z)
                    col = lerp_rgba(PALETTE["root_dark"], base_rgba, 0.5 + 0.5 * max(0.0, 0.5 + 0.5 * n.z))
                    col = lerp_rgba(col, PALETTE["root_hi"], up * 0.28)
                else:
                    # Stylized stone shading: subtle ground AO + top-edge light + grain
                    col = base_rgba
                    if not no_ao:
                        ao = 0.72 + 0.28 * min(1.0, h01 / 0.22)
                        col = lerp_rgba(shadow_tint, col, ao)
                    # Subtle cool underside darkening & warm-neutral top catch
                    if n.z < -0.25:
                        col = lerp_rgba(col, shadow_tint, min(0.32, (-n.z - 0.25) * 0.42))
                    elif n.z > 0.35:
                        col = lerp_rgba(col, hi_tint, min(0.22, (n.z - 0.35) * 0.30))
                    # Subtle deterministic painterly mottling
                    grain = 0.5 + 0.5 * (
                        0.6 * math.sin(co.x * 9.7 + co.z * 7.3 + co.y * 11.1)
                        + 0.4 * math.cos(co.z * 16.3 - co.x * 13.7)
                    )
                    col = lerp_rgba(col, shadow_tint, (1.0 - grain) * 0.08)

                loop[self.color_layer] = col

    def finalize_object(self):
        self.clamp_and_shade()
        mesh = bpy.data.meshes.new(self.spec["id"] + "_mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        # Ensure active color attribute is Col
        if mesh.color_attributes:
            mesh.color_attributes.active = mesh.color_attributes["Col"]
            mesh.color_attributes.active_color_index = 0
        mesh.update()

        obj = bpy.data.objects.new("Body", mesh)
        bpy.context.scene.collection.objects.link(obj)
        mat = make_export_material(self.spec["id"] + "_mat")
        obj.data.materials.append(mat)
        return obj


def _catmull_rom_chain(ctrl_pts, samples_per_seg=4):
    """Interpolate a smooth curve passing through all control points."""
    pts = [Vector(p) for p in ctrl_pts]
    if len(pts) < 3:
        return pts
    ext = [pts[0] + (pts[0] - pts[1])] + pts + [pts[-1] + (pts[-1] - pts[-2])]
    out = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for s in range(samples_per_seg):
            t = s / samples_per_seg
            t2, t3 = t * t, t * t * t
            p = 0.5 * (
                (2.0 * p1)
                + (-p0 + p2) * t
                + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
            )
            out.append(p)
    out.append(pts[-1])
    return out


def _taper_radii(n, r_start, r_end, power=1.0):
    return [r_start + (r_end - r_start) * ((i / max(1, n - 1)) ** power) for i in range(n)]


# ---------------------------------------------------------------------------
# MODEL 1: marker_ancient_door  (1.60 x 0.50 x 2.80 m in Blender)
# ---------------------------------------------------------------------------
def build_ancient_door():
    b = MarkerBuilder("ancient_door")
    hx, hy, hz = b.hx, b.hy, b.hz  # 0.80, 0.25, 1.40

    # --- 1. Stepped foundation plinth (Z: -1.40 .. -0.96) ---
    b.add_box((0, 0, -1.29), (1.60, 0.50, 0.22), bevel=0.025, color="stone_dark", bevel_color="stone_mid")
    b.add_box((0, 0, -1.11), (1.44, 0.44, 0.14), bevel=0.020, color="stone_mid", bevel_color="stone_hi")
    b.add_box((0, 0, -1.00), (1.26, 0.39, 0.08), bevel=0.014, color="slate", bevel_color="stone")
    # Dark reveal shadow grooves between plinth steps
    b.add_box((0, 0, -1.175), (1.46, 0.43, 0.02), color="deep", tag=TAG_RECESS, no_ao=True)

    # --- 2. Outer octagonal arch/monolith doorframe silhouette ---
    # Twin heavy beveled flanking pilasters (Z: -0.96 .. +0.78)
    for sx in (-1.0, 1.0):
        px = sx * 0.625
        # Main shaft
        b.add_box((px, 0, -0.09), (0.31, 0.42, 1.74), bevel=0.028,
                  color="stone", bevel_color="stone_hi")
        # Foot base collar
        b.add_box((px, 0, -0.87), (0.34, 0.46, 0.18), bevel=0.022,
                  color="stone_dark", bevel_color="stone_hi")
        # Upper shoulder capital collar (flares into arch springline)
        b.add_box((px, 0, 0.74), (0.34, 0.46, 0.15), bevel=0.022,
                  color="slate", bevel_color="stone_hi")
        # Decorative alloy banding collars
        for bz in (-0.42, 0.36):
            b.add_box((px, 0, bz), (0.33, 0.44, 0.055), bevel=0.010,
                      color="slate", bevel_color="stone_hi")
        # Outer profile side groove (reads nicely in 3/4 and profile)
        b.add_box((sx * 0.785, 0, -0.04), (0.025, 0.10, 1.24),
                  color="deep", tag=TAG_RECESS, no_ao=True)
        b.add_box((sx * 0.788, 0, -0.04), (0.016, 0.036, 1.08),
                  color="teal", tag=TAG_TEAL, no_ao=True)

        # Front & back recessed pilaster rune/circuit channels
        for ys in (-1.0, 1.0):
            face_y = ys * 0.21
            b.add_circuit_channel(
                [(px, -0.68), (px, -0.42), (px, -0.04), (px, 0.36), (px, 0.62)],
                face_y, ys, width=0.024, depth=0.016, nodes_at=(0, 2, 4)
            )
            # Subtle chevron notch flanking the channel
            b.add_box((px - sx * 0.08, face_y + ys * 0.008, 0.14), (0.06, 0.020, 0.026),
                      color="stone_hi")
            b.add_box((px - sx * 0.08, face_y + ys * 0.008, -0.22), (0.06, 0.020, 0.026),
                      color="stone_hi")

    # Octagonal beveled arch crown / lintel (Z: +0.78 .. +1.40)
    crown_pts = [
        (-0.80, 0.78),
        (-0.80, 1.02),
        (-0.46, 1.36),
        (0.46, 1.36),
        (0.80, 1.02),
        (0.80, 0.78),
    ]
    b.add_prism(crown_pts, 0.45, center=(0, 0, 0), axis="Y",
                bevel=0.030, color="stone", bevel_color="stone_hi")
    # Recessed octagonal inner lintel panel
    inner_crown = [
        (-0.62, 0.84),
        (-0.62, 0.99),
        (-0.37, 1.24),
        (0.37, 1.24),
        (0.62, 0.99),
        (0.62, 0.84),
    ]
    b.add_prism(inner_crown, 0.47, center=(0, 0, 0), axis="Y",
                bevel=0.014, color="slate", bevel_color="stone")
    # Stepped capstone keystone reaching exact Z = +1.40
    b.add_prism(
        [(-0.26, 1.20), (-0.18, 1.398), (0.18, 1.398), (0.26, 1.20)],
        0.49, center=(0, 0, 0), axis="Y",
        bevel=0.016, color="stone_dark", bevel_color="stone_hi"
    )
    for ys in (-1.0, 1.0):
        # Gold keystone pin & teal arch tracery on front & back
        b.add_box((0, ys * 0.242, 1.29), (0.11, 0.022, 0.14), bevel=0.008,
                  color="gold", bevel_color="gold_hi", tag=TAG_GOLD, no_ao=True)
        b.add_box((0, ys * 0.250, 1.29), (0.04, 0.016, 0.07),
                  color="teal_core", tag=TAG_TEAL, no_ao=True)
        b.add_circuit_channel(
            [(-0.56, 0.90), (-0.34, 1.14), (-0.14, 1.14)],
            ys * 0.232, ys, width=0.022, depth=0.014, nodes_at=(1,)
        )
        b.add_circuit_channel(
            [(0.56, 0.90), (0.34, 1.14), (0.14, 1.14)],
            ys * 0.232, ys, width=0.022, depth=0.014, nodes_at=(1,)
        )

    # --- 3. Sealed double-slab inner door (recessed behind frame) ---
    b.add_box((0, 0, -0.06), (0.98, 0.27, 1.82), bevel=0.012,
              color="stone_dark", tag=TAG_STONE)
    # Recessed dark vertical double-door seam
    b.add_box((0, 0, -0.06), (0.046, 0.295, 1.78), color="deep", tag=TAG_RECESS, no_ao=True)

    for ys in (-1.0, 1.0):
        sy = ys * 0.14
        # Left & right sculpted door leaves (chamfered heavy panels)
        for sx in (-1.0, 1.0):
            # Upper leaf panel
            b.add_box((sx * 0.245, sy, 0.45), (0.43, 0.042, 0.64), bevel=0.014,
                      color="stone_mid", bevel_color="stone_hi")
            # Lower leaf panel
            b.add_box((sx * 0.245, sy, -0.52), (0.43, 0.042, 0.64), bevel=0.014,
                      color="stone_mid", bevel_color="stone_hi")
            # Subtle inner recessed geometric border frame on lower panel
            b.add_box((sx * 0.245, sy + ys * 0.018, -0.52), (0.28, 0.016, 0.44),
                      color="slate", bevel=0.006, bevel_color="stone")
            # Teal circuit trace running vertically into the threshold seam
            b.add_circuit_channel(
                [(sx * 0.245, -0.78), (sx * 0.245, -0.52), (sx * 0.36, -0.36)],
                sy + ys * 0.025, ys, width=0.018, depth=0.012, nodes_at=(1,)
            )
            # Corner lock bosses beside the central glow channel
            for lz in (0.145, -0.145):
                b.add_box((sx * 0.39, sy + ys * 0.032, lz), (0.085, 0.036, 0.065),
                          bevel=0.009, color="slate", bevel_color="stone_hi")

        # Horizontal lock-bar channel lips (keeps local Z in [-0.08, +0.08] open
        # so ancient_door.gd's glow strip nests cleanly in the recess!)
        b.add_box((0, sy + ys * 0.028, 0.125), (0.94, 0.044, 0.065), bevel=0.010,
                  color="stone", bevel_color="stone_hi")
        b.add_box((0, sy + ys * 0.028, -0.125), (0.94, 0.044, 0.065), bevel=0.010,
                  color="stone", bevel_color="stone_hi")
        # Thin gold pin rivets flanking center seam inside the lock bar lip
        for lz in (0.125, -0.125):
            b.add_box((0, sy + ys * 0.052, lz), (0.075, 0.018, 0.036), bevel=0.004,
                      color="gold", bevel_color="gold_hi", tag=TAG_GOLD, no_ao=True)

        # Recessed dark backing stripe right where the in-game glow bar sits
        b.add_box((0, ys * 0.142, 0.0), (0.94, 0.020, 0.13), color="deep", tag=TAG_RECESS, no_ao=True)
        b.add_box((0, ys * 0.151, 0.0), (0.86, 0.012, 0.038), color="teal_deep", tag=TAG_TEAL, no_ao=True)

        # Iconic Agent Core 4-point star mandala medallion on the upper double slab
        b.add_agent_core_emblem((0, sy + ys * 0.022, 0.48), ys, outer_r=0.255, thickness=0.032)

        # Lower concentric octagonal lock seal echoing the upper mandala
        b.add_ring_arch(
            (0, -0.52), sy + ys * 0.026,
            0.12, 0.185, 0.026, segs=8, chamfer=0.008,
            color="slate", chamfer_color="stone_hi", tag=TAG_STONE
        )
        b.add_ring_arch(
            (0, -0.52), sy + ys * 0.032,
            0.075, 0.105, 0.020, segs=8, chamfer=0.005,
            color="teal", chamfer_color="teal_core", tag=TAG_TEAL, no_ao=True
        )
        b.add_cylinder(
            (0, sy + ys * 0.026, -0.52), 0.055, 0.055, 0.022, segs=8,
            axis="Y", rot_offset=math.pi / 8.0, color="gold", tag=TAG_GOLD, no_ao=True
        )

    # --- 4. Organic twisted roots hugging plinth & climbing pilasters ---
    # Right-front main gnarled root climbing pilaster & forking
    rf_main = _catmull_rom_chain([
        (0.76, -0.23, -1.36),
        (0.73, -0.24, -1.16),
        (0.66, -0.23, -0.96),
        (0.74, -0.235, -0.68),
        (0.76, -0.215, -0.34),
        (0.68, -0.228, -0.02),
        (0.73, -0.225, 0.34),
        (0.69, -0.23, 0.64),
    ], samples_per_seg=3)
    b.add_tube(rf_main, _taper_radii(len(rf_main), 0.036, 0.010, 0.85), sides=6)

    rf_fork = _catmull_rom_chain([
        (0.68, -0.23, -0.96),
        (0.51, -0.215, -1.04),
        (0.36, -0.195, -0.96),
        (0.24, -0.185, -0.84),
    ], samples_per_seg=3)
    b.add_tube(rf_fork, _taper_radii(len(rf_fork), 0.024, 0.008), sides=5)

    # Left-front shorter curling root anchoring foot
    lf_main = _catmull_rom_chain([
        (-0.77, -0.22, -1.34),
        (-0.72, -0.238, -1.10),
        (-0.56, -0.23, -0.95),
        (-0.68, -0.228, -0.64),
        (-0.75, -0.225, -0.30),
        (-0.72, -0.22, 0.04),
    ], samples_per_seg=3)
    b.add_tube(lf_main, _taper_radii(len(lf_main), 0.034, 0.010), sides=6)

    # Back-side mirrored asymmetric roots (rich 360 silhouette)
    lb_main = _catmull_rom_chain([
        (-0.76, 0.23, -1.36),
        (-0.70, 0.238, -1.12),
        (-0.64, 0.225, -0.92),
        (-0.74, 0.23, -0.58),
        (-0.75, 0.215, -0.18),
        (-0.66, 0.226, 0.22),
        (-0.72, 0.225, 0.56),
    ], samples_per_seg=3)
    b.add_tube(lb_main, _taper_radii(len(lb_main), 0.035, 0.010), sides=6)

    rb_main = _catmull_rom_chain([
        (0.75, 0.23, -1.32),
        (0.68, 0.236, -1.08),
        (0.54, 0.225, -0.94),
        (0.45, 0.195, -0.82),
        (0.36, 0.175, -0.68),
    ], samples_per_seg=3)
    b.add_tube(rb_main, _taper_radii(len(rb_main), 0.030, 0.009), sides=5)

    # Upper corner wrapping tendril draping over right shoulder
    top_root = _catmull_rom_chain([
        (0.77, -0.16, 0.68),
        (0.78, -0.02, 0.88),
        (0.66, 0.14, 1.12),
        (0.44, 0.21, 1.29),
    ], samples_per_seg=3)
    b.add_tube(top_root, _taper_radii(len(top_root), 0.020, 0.007), sides=5)

    # --- 5. Layered olive-green moss cushions & hanging drips ---
    # Plinth ledges (front & back)
    b.add_moss_cluster((-0.56, -0.20, -1.02), (0.30, 0.06, 0.02), (0.075, 0.048, 0.032), count=4, hang_down=0.09, axis_y_sign=-1.0)
    b.add_moss_cluster((0.48, -0.19, -1.16), (0.28, 0.06, 0.02), (0.070, 0.048, 0.030), count=3)
    b.add_moss_cluster((0.52, 0.20, -1.02), (0.32, 0.06, 0.02), (0.078, 0.048, 0.034), count=4, hang_down=0.10, axis_y_sign=1.0)
    b.add_moss_cluster((-0.44, 0.19, -1.16), (0.26, 0.05, 0.02), (0.068, 0.046, 0.030), count=3)
    # Shoulder & roof slope moss pads
    b.add_moss_cluster((-0.60, 0.0, 1.17), (0.24, 0.18, 0.04), (0.085, 0.090, 0.040), count=4, hang_down=0.16, axis_y_sign=-1.0)
    b.add_moss_cluster((0.61, 0.04, 1.16), (0.20, 0.16, 0.03), (0.072, 0.082, 0.036), count=3, hang_down=0.13, axis_y_sign=1.0)
    b.add_moss_cluster((-0.74, -0.18, 0.81), (0.08, 0.06, 0.02), (0.058, 0.048, 0.030), count=2, hang_down=0.14, axis_y_sign=-1.0)

    # --- 6. Grounded rubble chips resting on plinth steps ---
    b.add_rubble((-0.36, -0.19, -0.935), (0.10, 0.07, 0.05), yaw=0.45, color="stone_mid")
    b.add_rubble((0.39, -0.195, -0.940), (0.08, 0.06, 0.045), yaw=-0.62, color="stone_dark")
    b.add_rubble((0.32, 0.19, -0.936), (0.11, 0.07, 0.05), yaw=0.35, color="stone_mid")
    b.add_rubble((-0.41, 0.20, -1.015), (0.09, 0.06, 0.048), yaw=-0.50, color="stone_dark")

    return b.finalize_object()


# ---------------------------------------------------------------------------
# MODEL 2: marker_moon_gate  (2.20 x 0.60 x 4.40 m in Blender)
# ---------------------------------------------------------------------------
def build_moon_gate():
    b = MarkerBuilder("moon_gate")
    hx, hy, hz = b.hx, b.hy, b.hz  # 1.10, 0.30, 2.20

    # --- 1. Monumental stepped foundation plinth (Z: -2.20 .. -1.62) ---
    b.add_box((0, 0, -2.08), (2.20, 0.60, 0.24), bevel=0.032, color="stone_dark", bevel_color="stone_mid")
    b.add_box((0, 0, -1.87), (1.98, 0.52, 0.18), bevel=0.025, color="stone_mid", bevel_color="stone_hi")
    b.add_box((0, 0, -1.70), (1.78, 0.45, 0.16), bevel=0.020, color="slate", bevel_color="stone")
    # Dark reveal seam
    b.add_box((0, 0, -1.96), (2.00, 0.51, 0.022), color="deep", tag=TAG_RECESS, no_ao=True)
    # Central stepped ceremonial stair threshold lip (front & back)
    for ys in (-1.0, 1.0):
        b.add_box((0, ys * 0.23, -1.96), (0.76, 0.13, 0.18), bevel=0.018, color="stone", bevel_color="stone_hi")
        b.add_box((0, ys * 0.20, -1.76), (0.64, 0.12, 0.14), bevel=0.016, color="stone_mid", bevel_color="stone_hi")

    # --- 2. Flanking monumental lower piers supporting the great ring ---
    for sx in (-1.0, 1.0):
        # Tapered monolith pier rising from plinth to cradle the circular Moon Ring
        pier_pts = [
            (sx * 0.58, -1.62),
            (sx * 1.02, -1.62),
            (sx * 0.96, 0.46),
            (sx * 0.62, 0.36),
        ]
        b.add_prism(pier_pts, 0.44, center=(0, 0, 0), axis="Y",
                    bevel=0.028, color="stone", bevel_color="stone_hi")
        # Foot block & upper cradle collar
        b.add_box((sx * 0.80, 0, -1.50), (0.48, 0.49, 0.24), bevel=0.026,
                  color="stone_dark", bevel_color="stone_hi")
        b.add_box((sx * 0.79, 0, 0.34), (0.42, 0.48, 0.16), bevel=0.024,
                  color="slate", bevel_color="stone_hi")
        # Curved buttress bracket cradling outer lower rim of the Moon Ring
        butt_pts = [
            (sx * 0.95, 0.34),
            (sx * 1.08, 0.76),
            (sx * 1.04, 1.06),
            (sx * 0.90, 0.92),
            (sx * 0.82, 0.34),
        ]
        b.add_prism(butt_pts, 0.38, center=(0, 0, 0), axis="Y",
                    bevel=0.022, color="stone_mid", bevel_color="stone_hi")
        # Horizontal structural alloy collars
        for bz in (-0.98, -0.34):
            b.add_box((sx * 0.79, 0, bz), (0.45, 0.46, 0.065), bevel=0.012,
                      color="slate", bevel_color="stone_hi")
        # Side-edge teal circuit recess
        b.add_box((sx * 1.00, 0, -0.60), (0.025, 0.10, 1.65),
                  color="deep", tag=TAG_RECESS, no_ao=True)
        b.add_box((sx * 1.008, 0, -0.60), (0.016, 0.036, 1.48),
                  color="teal", tag=TAG_TEAL, no_ao=True)

        # Front & back vertical dormant rune circuits on each pier
        for ys in (-1.0, 1.0):
            fy = ys * 0.22
            b.add_circuit_channel(
                [(sx * 0.79, -1.30), (sx * 0.79, -0.98), (sx * 0.79, -0.34), (sx * 0.79, 0.18)],
                fy, ys, width=0.030, depth=0.018, nodes_at=(0, 1, 2, 3)
            )
            # Small carved horizontal louver ticks
            for tz in (-0.72, -0.54, -0.10, 0.06):
                b.add_box((sx * 0.79, fy + ys * 0.010, tz), (0.20, 0.022, 0.028),
                          bevel=0.004, color="stone_hi")

    # --- 3. Lower recessed portal vault panel (between twin piers) ---
    b.add_box((0, 0, -0.68), (1.20, 0.24, 1.88), color="deep", tag=TAG_RECESS)
    # Recessed decorative double-arch slab inside the lower frame
    for ys in (-1.0, 1.0):
        fy = ys * 0.125
        # Vertical stepped pilaster ribs framing the inner dark void
        for sx in (-1.0, 1.0):
            b.add_box((sx * 0.50, fy, -0.78), (0.14, 0.065, 1.66), bevel=0.014,
                      color="stone_dark", bevel_color="stone")
        # Central dark monolith spine with glowing teal guide rungs
        b.add_box((0, fy, -0.82), (0.22, 0.055, 1.56), bevel=0.012,
                  color="slate", bevel_color="stone_mid")
        for rz in (-1.42, -1.16, -0.90, -0.64, -0.38):
            # Stepped guide-rung (canon: teal guide-rungs descend the steps!)
            w = 0.42 if rz > -1.0 else 0.52
            b.add_box((0, fy + ys * 0.028, rz), (w, 0.026, 0.042), bevel=0.006,
                      color="deep", tag=TAG_RECESS, no_ao=True)
            b.add_box((0, fy + ys * 0.038, rz), (w - 0.10, 0.018, 0.018),
                      color="teal", tag=TAG_TEAL, no_ao=True)
        # Curved diagonal vault ribs springing up to support the Moon Ring
        for sx in (-1.0, 1.0):
            b.add_circuit_channel(
                [(sx * 0.46, -1.46), (sx * 0.46, -0.66), (sx * 0.28, -0.30)],
                fy + ys * 0.024, ys, width=0.020, depth=0.014, nodes_at=(1,)
            )
    # Central tie lintel collar at bottom of the great ring (Z = -0.10)
    b.add_box((0, 0, -0.10), (1.36, 0.36, 0.16), bevel=0.020, color="slate", bevel_color="stone_hi")

    # --- 4. Monumental circular Moon Ring frame (centered Z=+0.98, R_out=1.06) ---
    rc_z = 0.98
    r_out = 1.06
    r_mid = 0.86
    r_in = 0.72

    # Outer beveled stone ring (28 crisp segments)
    b.add_ring_arch(
        (0.0, rc_z), 0.0, r_mid, r_out, 0.52,
        segs=28, chamfer=0.042, color="stone", chamfer_color="stone_hi",
        tag=TAG_STONE, smooth_radial=False
    )
    # Recessed dark alloy track groove between outer & inner rings
    b.add_ring_arch(
        (0.0, rc_z), 0.0, r_in + 0.09, r_mid + 0.02, 0.42,
        segs=28, chamfer=0.010, color="deep", chamfer_color="slate",
        tag=TAG_RECESS, smooth_radial=False, no_ao=True
    )
    # Inner stepped slate bezel ring framing the maze-mandala core
    b.add_ring_arch(
        (0.0, rc_z), 0.0, r_in, r_in + 0.11, 0.48,
        segs=24, chamfer=0.024, color="slate", chamfer_color="stone_hi",
        tag=TAG_STONE, smooth_radial=False
    )

    # 12 dial/rune segments around the Moon Ring face!
    # 11 dormant TEAL segments, and 1 TOP (12 o'clock) WARM GOLD keystone segment!
    for i in range(12):
        ang = math.pi * 0.5 - i * (2.0 * math.pi / 12.0)  # i=0 is top (12 o'clock)
        is_keystone = (i == 0)
        ca, sa = math.cos(ang), math.sin(ang)
        from mathutils import Euler
        rot = Euler((0.0, -ang + math.pi * 0.5, 0.0), "XYZ")
        if is_keystone:
            # Iconic warm gold active keystone segment (canon: "ONE segment lit gold")
            for ys in (-1.0, 1.0):
                b.add_ring_arch(
                    (0.0, rc_z), ys * 0.252,
                    r_in + 0.04, r_out - 0.03, 0.068,
                    segs=4, a_start=ang - 0.22, a_end=ang + 0.22,
                    chamfer=0.012, color="gold", chamfer_color="gold_hi",
                    tag=TAG_GOLD, no_ao=True
                )
            # Crowning monumental keystone crest reaching exact Z = +2.20 m!
            b.add_box((0, 0, 2.08), (0.38, 0.56, 0.16), bevel=0.024,
                      color="slate", bevel_color="stone_hi")
            b.add_prism(
                [(-0.20, 2.06), (-0.11, 2.198), (0.11, 2.198), (0.20, 2.06)],
                0.52, center=(0, 0, 0), axis="Y",
                bevel=0.016, color="gold", bevel_color="gold_hi",
                tag=TAG_GOLD, no_ao=True
            )
            # Small glowing core gem embedded in the crown crest
            for ys in (-1.0, 1.0):
                b.add_prism(
                    [(0, 0.055), (0.045, 0), (0, -0.055), (-0.045, 0)], 0.028,
                    center=(0, ys * 0.278, 2.10), axis="Y",
                    color="teal_core", tag=TAG_TEAL, no_ao=True
                )
        else:
            # Dormant teal glyph inlay wedge + flanking raised stone divider fin
            rx = ca * 0.945
            rz = rc_z + sa * 0.945
            for ys in (-1.0, 1.0):
                # Raised bezel pocket
                b.add_box((rx, ys * 0.258, rz), (0.11, 0.024, 0.068), rot=rot,
                          bevel=0.004, color="deep", tag=TAG_RECESS, no_ao=True)
                # Glowing dormant teal rune bar (alternating long/short ticks)
                rw = 0.065 if (i % 2 == 1) else 0.088
                rh = 0.032 if (i % 3 == 0) else 0.022
                b.add_box((rx, ys * 0.268, rz), (rw, 0.018, rh), rot=rot,
                          color="teal" if i % 2 == 1 else "teal_core",
                          tag=TAG_TEAL, no_ao=True)

        # Crisp stone radial divider rib between segments
        div_a = ang + math.pi / 12.0
        dx, dz = math.cos(div_a) * 0.945, rc_z + math.sin(div_a) * 0.945
        drot = Euler((0.0, -div_a + math.pi * 0.5, 0.0), "XYZ")
        b.add_box((dx, 0, dz), (0.044, 0.555, 0.22), rot=drot, bevel=0.008,
                  color="stone_dark", bevel_color="stone_hi")

    # --- 5. Recessed carved maze-mandala disc + Agent Core emblem ---
    # Solid dark alloy core backing disk
    b.add_cylinder((0, 0, rc_z), r_in + 0.02, r_in + 0.02, 0.26,
                   segs=24, axis="Y", color="deep", tag=TAG_RECESS, no_ao=True)

    for ys in (-1.0, 1.0):
        my = ys * 0.14
        # Concentric labyrinth / maze-mandala broken rings!
        maze_arcs = [
            (0.56, 0.65, 0.18, 1.38),
            (0.56, 0.65, 1.76, 2.96),
            (0.56, 0.65, 3.34, 4.54),
            (0.56, 0.65, 4.92, 6.10),
            (0.41, 0.50, 0.58, 1.98),
            (0.41, 0.50, 2.38, 3.74),
            (0.41, 0.50, 4.14, 5.56),
        ]
        for ra, rb, a0, a1 in maze_arcs:
            b.add_ring_arch(
                (0.0, rc_z), my + ys * 0.024, ra, rb, 0.052,
                segs=7, a_start=a0, a_end=a1, chamfer=0.010,
                color="stone_mid", chamfer_color="stone_hi", tag=TAG_STONE
            )
            # Subtle dormant teal circuit inlay running along the arc slot
            b.add_ring_arch(
                (0.0, rc_z), my + ys * 0.010, ra - 0.026, ra - 0.008, 0.022,
                segs=7, a_start=a0 + 0.08, a_end=a1 - 0.08,
                color="teal", tag=TAG_TEAL, no_ao=True
            )
        # Radial bridge connectors tying the maze rings into a crisp lattice
        for i in range(8):
            a = i * math.pi * 0.25
            ca, sa = math.cos(a), math.sin(a)
            bx, bz = ca * 0.50, rc_z + sa * 0.50
            from mathutils import Euler
            rot = Euler((0.0, -a, 0.0), "XYZ")
            b.add_box((bx, my + ys * 0.020, bz), (0.28, 0.042, 0.040), rot=rot,
                      bevel=0.006, color="slate", bevel_color="stone_hi")

        # Horizontal glow-bar lip seam at local Z = +1.20 (harmonizes with moon_gate.gd's _glow)
        b.add_box((0, my + ys * 0.042, 1.29), (1.06, 0.036, 0.036), bevel=0.006,
                  color="slate", bevel_color="stone_hi")
        b.add_box((0, my + ys * 0.042, 1.11), (1.06, 0.036, 0.036), bevel=0.006,
                  color="slate", bevel_color="stone_hi")

        # Iconic Agent Core 4-point star mandala emblem dead center inside the ring!
        b.add_agent_core_emblem((0.0, my + ys * 0.036, rc_z), ys, outer_r=0.355, thickness=0.040)

    # --- 6. Organic vine-wrapped lower pillars & root anchors ---
    # Left pillar helical vine spiraling front -> outer side -> back -> front
    lv = _catmull_rom_chain([
        (-1.04, -0.25, -2.14),
        (-0.96, -0.26, -1.78),
        (-0.74, -0.245, -1.42),
        (-0.99, -0.23, -1.04),
        (-1.03, 0.0, -0.72),
        (-0.98, 0.235, -0.34),
        (-0.72, 0.245, -0.02),
        (-0.94, 0.22, 0.34),
        (-1.05, 0.02, 0.68),
    ], samples_per_seg=3)
    b.add_tube(lv, _taper_radii(len(lv), 0.048, 0.013, 0.8), sides=7)
    # Branching tendril hugging the inner front plinth corner
    lv_f = _catmull_rom_chain([
        (-0.74, -0.245, -1.42),
        (-0.56, -0.23, -1.58),
        (-0.36, -0.21, -1.66),
        (-0.22, -0.18, -1.50),
    ], samples_per_seg=3)
    b.add_tube(lv_f, _taper_radii(len(lv_f), 0.030, 0.009), sides=5)

    # Right pillar helical vine spiraling up the opposite direction
    rv = _catmull_rom_chain([
        (1.03, 0.26, -2.14),
        (0.95, 0.25, -1.72),
        (0.72, 0.242, -1.36),
        (0.99, 0.225, -0.94),
        (1.02, -0.02, -0.58),
        (0.97, -0.235, -0.20),
        (0.73, -0.245, 0.14),
        (0.96, -0.22, 0.46),
        (1.05, -0.04, 0.82),
    ], samples_per_seg=3)
    b.add_tube(rv, _taper_radii(len(rv), 0.048, 0.013, 0.8), sides=7)
    rv_f = _catmull_rom_chain([
        (0.95, 0.25, -1.72),
        (0.68, 0.235, -1.62),
        (0.46, 0.215, -1.52),
    ], samples_per_seg=3)
    b.add_tube(rv_f, _taper_radii(len(rv_f), 0.028, 0.009), sides=5)

    # Secondary clinging front root climbing left arch lower flank
    arch_vine = _catmull_rom_chain([
        (-1.02, -0.21, 0.56),
        (-0.98, -0.265, 0.96),
        (-0.82, -0.265, 1.38),
        (-0.56, -0.255, 1.66),
    ], samples_per_seg=3)
    b.add_tube(arch_vine, _taper_radii(len(arch_vine), 0.024, 0.007), sides=5)

    # --- 7. Layered moss cushions & dramatic hanging moss curtains ---
    b.add_moss_cluster((-0.80, -0.23, -1.64), (0.34, 0.07, 0.03), (0.095, 0.062, 0.040), count=4, hang_down=0.14, axis_y_sign=-1.0)
    b.add_moss_cluster((0.76, -0.23, -1.80), (0.32, 0.07, 0.03), (0.090, 0.058, 0.038), count=3, hang_down=0.11, axis_y_sign=-1.0)
    b.add_moss_cluster((0.80, 0.23, -1.64), (0.34, 0.07, 0.03), (0.092, 0.060, 0.038), count=4, hang_down=0.15, axis_y_sign=1.0)
    b.add_moss_cluster((-0.72, 0.23, -1.80), (0.28, 0.06, 0.03), (0.085, 0.055, 0.036), count=3)

    # Dramatic moss shoulders + hanging tendrils draping off the lower ring shoulders
    b.add_moss_cluster((-0.90, -0.18, 0.44), (0.20, 0.10, 0.04), (0.080, 0.068, 0.038), count=3, hang_down=0.28, axis_y_sign=-1.0)
    b.add_moss_cluster((0.91, 0.16, 0.44), (0.18, 0.10, 0.04), (0.076, 0.064, 0.036), count=3, hang_down=0.25, axis_y_sign=1.0)
    # Upper ring crown moss tufts (stay clear of the top gold keystone!)
    b.add_moss_cluster((-0.62, -0.16, 1.82), (0.24, 0.09, 0.05), (0.078, 0.062, 0.036), count=3, hang_down=0.22, axis_y_sign=-1.0)
    b.add_moss_cluster((0.60, 0.17, 1.80), (0.22, 0.09, 0.04), (0.074, 0.058, 0.034), count=3, hang_down=0.19, axis_y_sign=1.0)

    # --- 8. Grounded rubble chips on stepped plinth ---
    b.add_rubble((-0.48, -0.20, -1.62), (0.14, 0.08, 0.07), yaw=0.38, color="stone_mid")
    b.add_rubble((0.46, -0.20, -1.625), (0.11, 0.07, 0.06), yaw=-0.54, color="stone_dark")
    b.add_rubble((0.50, 0.21, -1.62), (0.13, 0.08, 0.065), yaw=0.42, color="stone_mid")
    b.add_rubble((-0.42, 0.20, -1.625), (0.10, 0.07, 0.055), yaw=-0.32, color="stone_dark")

    return b.finalize_object()


# ---------------------------------------------------------------------------
# MODEL 3: marker_concord_stone  (0.70 x 0.70 x 2.20 m in Blender)
# ---------------------------------------------------------------------------
def build_concord_stone():
    b = MarkerBuilder("concord_stone")
    hx, hy, hz = b.hx, b.hy, b.hz  # 0.35, 0.35, 1.10

    # --- 1. Stepped faceted hexagonal base plinth (Z: -1.10 .. -0.72) ---
    # Wide chamfered octagon anchor slab touching exact +/-0.35 in X and Y
    b.add_cylinder((0, 0, -1.02), 0.376, 0.358, 0.16, segs=8, axis="Z",
                   rot_offset=math.pi / 8.0, bevel=0.018,
                   color="stone_dark", bevel_color="stone_mid")
    # Middle hexagonal stepped plinth
    b.add_cylinder((0, 0, -0.88), 0.315, 0.285, 0.12, segs=6, axis="Z",
                   rot_offset=0.0, bevel=0.016,
                   color="stone_mid", bevel_color="stone_hi")
    # Upper dark-alloy collar socket
    b.add_cylinder((0, 0, -0.77), 0.258, 0.242, 0.10, segs=6, axis="Z",
                   rot_offset=0.0, bevel=0.012,
                   color="slate", bevel_color="stone_hi")

    # --- 2. Tapered faceted hexagonal obelisk/stele shaft (Z: -0.72 .. +0.86) ---
    # Lower shaft tier
    b.add_cylinder((0, 0, -0.40), 0.232, 0.214, 0.64, segs=6, axis="Z",
                   rot_offset=0.0, bevel=0.018,
                   color="stone", bevel_color="stone_hi")
    # Recessed dark waist band #1 + gold trim lip
    b.add_cylinder((0, 0, -0.05), 0.194, 0.194, 0.065, segs=6, axis="Z",
                   color="deep", tag=TAG_RECESS, no_ao=True)
    b.add_cylinder((0, 0, -0.05), 0.208, 0.208, 0.022, segs=6, axis="Z",
                   color="gold", tag=TAG_GOLD, no_ao=True)
    # Mid shaft tier
    b.add_cylinder((0, 0, 0.25), 0.210, 0.188, 0.54, segs=6, axis="Z",
                   bevel=0.018, color="stone", bevel_color="stone_hi")
    # Recessed dark waist band #2
    b.add_cylinder((0, 0, 0.54), 0.172, 0.172, 0.048, segs=6, axis="Z",
                   color="deep", tag=TAG_RECESS, no_ao=True)
    # Upper shaft crown shoulder tier
    b.add_cylinder((0, 0, 0.70), 0.186, 0.168, 0.28, segs=6, axis="Z",
                   bevel=0.016, color="stone_mid", bevel_color="stone_hi")

    # --- 3. Vertical dormant teal circuit bands & runes on ALL 6 hexagonal faces ---
    from mathutils import Euler
    for fi in range(6):
        ang = (fi + 0.5) * (2.0 * math.pi / 6.0)  # outward face normal angle
        ca, sa = math.cos(ang), math.sin(ang)
        is_primary = fi in (1, 4)  # faces pointing roughly +Y (back) and -Y (front)
        # Normal distance to hex face midpoint (cos(30 deg) * circumradius)
        cos30 = math.cos(math.pi / 6.0)
        rot_face = Euler((0.0, 0.0, ang - math.pi * 0.5), "XYZ")

        def face_pt(z_val, proud=0.0):
            # Linearly interpolate shaft circumradius from Z=-0.72 (0.232) to Z=+0.84 (0.168)
            t = max(0.0, min(1.0, (z_val + 0.72) / 1.56))
            r = (0.232 + (0.168 - 0.232) * t) * cos30 + proud
            return (ca * r, sa * r, z_val)

        if is_primary:
            # Primary faces: prominent recessed teal circuit channel + node diamonds
            for z0, z1 in ((-0.62, -0.11), (0.01, 0.48)):
                zm = (z0 + z1) * 0.5
                zh = z1 - z0
                b.add_box(face_pt(zm, 0.002), (0.044, 0.016, zh), rot=rot_face,
                          color="deep", tag=TAG_RECESS, no_ao=True)
                b.add_box(face_pt(zm, 0.008), (0.018, 0.012, zh - 0.02), rot=rot_face,
                          color="teal", tag=TAG_TEAL, no_ao=True)
            for zn in (-0.52, -0.26, 0.14, 0.36):
                b.add_box(face_pt(zn, 0.011), (0.036, 0.014, 0.036),
                          rot=Euler((0.0, math.pi * 0.25, ang - math.pi * 0.5), "XYZ"),
                          color="teal_core", tag=TAG_TEAL, no_ao=True)
        else:
            # Four angled flank faces: sleek vertical teal circuit groove + chevron bars
            b.add_box(face_pt(0.10, 0.002), (0.030, 0.014, 1.02), rot=rot_face,
                      color="deep", tag=TAG_RECESS, no_ao=True)
            b.add_box(face_pt(0.10, 0.008), (0.013, 0.010, 0.94), rot=rot_face,
                      color="teal_deep" if fi % 2 == 0 else "teal", tag=TAG_TEAL, no_ao=True)
            for zn in (-0.42, 0.24, 0.68):
                b.add_box(face_pt(zn, 0.009), (0.095, 0.016, 0.024), rot=rot_face,
                          bevel=0.004, color="stone_hi")

    # Small Agent Core 4-point star emblem mounted proudly on front & back upper shaft!
    for ys in (-1.0, 1.0):
        # At Z = 0.70, face midpoint Y is ~0.153
        b.add_agent_core_emblem((0.0, ys * 0.158, 0.70), ys, outer_r=0.092, thickness=0.018)

    # --- 4. Flared gold-trimmed capital collar & cupped crystal cradle crown ---
    # (Center depressed to Z=+0.99 so concord_stone.gd's floating crystal bottom
    # tip at local Z=+1.04 hovers cleanly cradled inside the 6 tall crown prongs!)
    b.add_cylinder((0, 0, 0.87), 0.172, 0.212, 0.08, segs=6, axis="Z",
                   bevel=0.012, color="slate", bevel_color="stone_hi")
    b.add_cylinder((0, 0, 0.92), 0.210, 0.194, 0.026, segs=6, axis="Z",
                   color="gold", tag=TAG_GOLD, no_ao=True)
    # Recessed teal energy seat inside crown cup
    b.add_cylinder((0, 0, 0.955), 0.145, 0.080, 0.055, segs=6, axis="Z",
                   color="deep", tag=TAG_RECESS, no_ao=True)
    b.add_cylinder((0, 0, 0.985), 0.082, 0.052, 0.022, segs=6, axis="Z",
                   color="teal", tag=TAG_TEAL, no_ao=True)

    # 6 tapered beveled crown prongs reaching Z = +1.095 cradling the floating crystal
    for i in range(6):
        ang = i * (2.0 * math.pi / 6.0)
        ca, sa = math.cos(ang), math.sin(ang)
        px, py = ca * 0.168, sa * 0.168
        # Slight outward flare
        rot = Euler((0.0, 0.12, ang), "XYZ")
        b.add_box((px, py, 1.012), (0.046, 0.036, 0.165), rot=rot,
                  bevel=0.008, color="stone_mid", bevel_color="gold_hi" if i % 2 == 0 else "stone_hi")
        # Inner teal tip pip facing the floating crystal
        b.add_box((ca * 0.148, sa * 0.148, 1.045), (0.014, 0.016, 0.042),
                  rot=Euler((0.0, 0.0, ang), "XYZ"),
                  color="teal_core", tag=TAG_TEAL, no_ao=True)

    # --- 5. Clinging organic roots spiraling up from stepped base ---
    root_specs = [
        # Long asymmetric root climbing front-left
        [(-0.31, -0.17, -1.07), (-0.25, -0.19, -0.82), (-0.18, -0.16, -0.58),
         (-0.22, -0.05, -0.32), (-0.19, 0.08, -0.06), (-0.13, 0.16, 0.22)],
        # Medium root anchoring back-right
        [(0.31, 0.16, -1.07), (0.24, 0.18, -0.84), (0.19, 0.12, -0.56),
         (0.21, -0.01, -0.30), (0.16, -0.13, -0.08)],
        # Shorter gripping root front-right
        [(0.28, -0.22, -1.07), (0.23, -0.19, -0.86), (0.15, -0.17, -0.64),
         (0.11, -0.19, -0.46)],
        # Shorter gripping root back-left
        [(-0.27, 0.23, -1.07), (-0.22, 0.20, -0.88), (-0.17, 0.16, -0.66),
         (-0.11, 0.18, -0.42)],
    ]
    for idx, ctrl in enumerate(root_specs):
        pts = _catmull_rom_chain(ctrl, samples_per_seg=3)
        r_top = 0.008 if idx == 0 else 0.009
        r_bot = 0.026 if idx < 2 else 0.022
        b.add_tube(pts, _taper_radii(len(pts), r_bot, r_top, 0.85), sides=6)

    # --- 6. Olive-green moss pads clinging to base steps & capital collar ---
    b.add_moss_cluster((-0.22, -0.21, -0.94), (0.12, 0.08, 0.02), (0.056, 0.048, 0.028), count=3, hang_down=0.07, axis_y_sign=-1.0)
    b.add_moss_cluster((0.23, 0.19, -0.94), (0.11, 0.08, 0.02), (0.054, 0.046, 0.026), count=3, hang_down=0.06, axis_y_sign=1.0)
    b.add_moss_cluster((-0.20, 0.18, -0.80), (0.09, 0.06, 0.02), (0.046, 0.042, 0.024), count=2)
    b.add_moss_cluster((0.18, -0.18, -0.80), (0.08, 0.06, 0.02), (0.044, 0.038, 0.022), count=2)
    # Small moss tuft tucked beneath capital collar rim
    b.add_moss_cluster((-0.14, -0.12, 0.85), (0.06, 0.05, 0.02), (0.038, 0.034, 0.020), count=2, hang_down=0.08, axis_y_sign=-1.0)

    # Tiny grounded rubble chips on the wide octagon base
    b.add_rubble((0.29, -0.13, -0.92), (0.065, 0.050, 0.040), yaw=0.55, color="stone_mid")
    b.add_rubble((-0.28, 0.12, -0.92), (0.060, 0.048, 0.038), yaw=-0.42, color="stone_dark")

    return b.finalize_object()


# ---------------------------------------------------------------------------
# Materials: clean glTF export material + enhanced Cycles studio preview shader
# ---------------------------------------------------------------------------
def make_export_material(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.84
    bsdf.inputs["Metallic"].default_value = 0.0
    vcol = nt.nodes.new("ShaderNodeVertexColor")
    vcol.layer_name = "Col"
    nt.links.new(vcol.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_preview_material(name):
    """Cycles-only preview shader reading vertex Col + subtle emissive boost on teal/gold."""
    mat = bpy.data.materials.new(name + "_preview")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.80
    bsdf.inputs["Metallic"].default_value = 0.0

    vcol = nt.nodes.new("ShaderNodeVertexColor")
    vcol.layer_name = "Col"
    nt.links.new(vcol.outputs["Color"], bsdf.inputs["Base Color"])

    # Detect saturated pale teal (#80c0c0) for subtle dormant glow in studio preview.
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(vcol.outputs["Color"], sep.inputs["Color"])
    # Teal test: (G + B) * 0.5 - R > 0.14
    gb_add = nt.nodes.new("ShaderNodeMath")
    gb_add.operation = "ADD"
    nt.links.new(sep.outputs["Green"], gb_add.inputs[0])
    nt.links.new(sep.outputs["Blue"], gb_add.inputs[1])
    gb_avg = nt.nodes.new("ShaderNodeMath")
    gb_avg.operation = "MULTIPLY"
    gb_avg.inputs[1].default_value = 0.5
    nt.links.new(gb_add.outputs["Value"], gb_avg.inputs[0])
    teal_diff = nt.nodes.new("ShaderNodeMath")
    teal_diff.operation = "SUBTRACT"
    nt.links.new(gb_avg.outputs["Value"], teal_diff.inputs[0])
    nt.links.new(sep.outputs["Red"], teal_diff.inputs[1])
    teal_mask = nt.nodes.new("ShaderNodeMapRange")
    teal_mask.clamp = True
    teal_mask.inputs["From Min"].default_value = 0.10
    teal_mask.inputs["From Max"].default_value = 0.22
    teal_mask.inputs["To Min"].default_value = 0.0
    teal_mask.inputs["To Max"].default_value = 1.6
    nt.links.new(teal_diff.outputs["Value"], teal_mask.inputs["Value"])

    # Slight specular/metallic feel only via BSDF defaults kept subtle
    nt.links.new(vcol.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(teal_mask.outputs["Result"], bsdf.inputs["Emission Strength"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# ---------------------------------------------------------------------------
# Export + strict verification
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def verify_glb(path, spec):
    with open(path, "rb") as f:
        data = f.read()
    magic, ver, length = struct.unpack("<III", data[:12])
    assert magic == 0x46546C67 and ver == 2, f"invalid GLB header: {path}"
    clen = struct.unpack("<I", data[12:16])[0]
    js = json.loads(data[20:20 + clen])
    nodes = js.get("nodes", [])
    assert len(nodes) == 1, f"expected 1 node ('Body'), got {len(nodes)}: {nodes}"
    meshes = js.get("meshes", [])
    assert len(meshes) == 1, f"expected 1 mesh, got {len(meshes)}"
    prims = meshes[0].get("primitives", [])
    assert len(prims) == 1, f"expected 1 primitive (single surface for MarkerBody), got {len(prims)}"
    attrs = prims[0].get("attributes", {})
    assert "COLOR_0" in attrs, f"missing COLOR_0 vertex colors in {path} (attrs={list(attrs.keys())})"
    assert "NORMAL" in attrs, f"missing NORMAL in {path}"
    pos = js["accessors"][attrs["POSITION"]]
    idx = js["accessors"][prims[0]["indices"]] if "indices" in prims[0] else None
    tris = (idx["count"] // 3) if idx else (pos["count"] // 3)
    sx, sy, sz = spec["size_godot"]
    tol = 0.0025
    mn, mx = pos["min"], pos["max"]
    assert mn[0] >= -sx * 0.5 - tol and mx[0] <= sx * 0.5 + tol, f"{path} X out of bounds: {mn[0]}..{mx[0]}"
    assert mn[1] >= -sy * 0.5 - tol and mx[1] <= sy * 0.5 + tol, f"{path} Y out of bounds: {mn[1]}..{mx[1]}"
    assert mn[2] >= -sz * 0.5 - tol and mx[2] <= sz * 0.5 + tol, f"{path} Z out of bounds: {mn[2]}..{mx[2]}"
    assert tris <= 12000, f"{path} exceeds 12k tri budget: {tris}"
    return {
        "bytes": len(data),
        "tris": tris,
        "verts": pos["count"],
        "min": [round(v, 3) for v in mn],
        "max": [round(v, 3) for v in mx],
        "attrs": sorted(attrs.keys()),
    }


def export_glb(obj, spec):
    os.makedirs(OUT_MODEL_DIR, exist_ok=True)
    out_path = os.path.join(OUT_MODEL_DIR, spec["id"] + ".glb")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_colors=True,
        export_materials="EXPORT",
        export_animations=False,
    )
    info = verify_glb(out_path, spec)
    return out_path, info


# ---------------------------------------------------------------------------
# Cycles CPU studio preview: 3/4 Front + 3/4 Back side-by-side contact sheet
# ---------------------------------------------------------------------------
def _aim_object(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def _setup_studio(spec):
    sx, sy, sz = spec["size_bl"]
    ground_z = -sz * 0.5
    # Ground plane right under the marker plinth to verify crisp seating
    bpy.ops.mesh.primitive_plane_add(size=18.0, location=(0, 0, ground_z))
    floor = bpy.context.active_object
    floor.name = "studio_floor"
    fm = bpy.data.materials.new("m_studio_floor")
    fm.use_nodes = True
    bsdf = fm.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = hex_rgba("#24292e")
    bsdf.inputs["Roughness"].default_value = 0.92
    floor.data.materials.append(fm)

    # World backdrop (cool slate twilight matching Synmergia mood)
    sc = bpy.context.scene
    sc.world = bpy.data.worlds.new("studio_world")
    sc.world.use_nodes = True
    bg = sc.world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = hex_rgba("#1b2026")
    bg.inputs[1].default_value = 0.85

    # Soft 3-point studio lighting (key, fill, rim)
    bpy.ops.object.light_add(type="AREA", location=(3.2, -4.4, 3.8))
    key = bpy.context.active_object
    key.data.energy = 260.0
    key.data.size = 3.5
    key.data.color = (1.0, 0.97, 0.92)
    _aim_object(key, (0, 0, 0.15))

    bpy.ops.object.light_add(type="AREA", location=(-4.0, -2.5, 2.2))
    fill = bpy.context.active_object
    fill.data.energy = 110.0
    fill.data.size = 4.2
    fill.data.color = (0.80, 0.90, 1.0)
    _aim_object(fill, (0, 0, 0.0))

    bpy.ops.object.light_add(type="AREA", location=(-2.0, 4.2, 3.6))
    rim = bpy.context.active_object
    rim.data.energy = 180.0
    rim.data.size = 3.0
    rim.data.color = (0.82, 0.96, 0.96)
    _aim_object(rim, (0, 0, 0.25))

    bpy.ops.object.light_add(type="AREA", location=(3.0, 4.0, 2.5))
    back_key = bpy.context.active_object
    back_key.data.energy = 150.0
    back_key.data.size = 3.6
    back_key.data.color = (1.0, 0.97, 0.92)
    _aim_object(back_key, (0, 0, 0.15))

    # Render engine setup (Cycles CPU — reliable headless)
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.cycles.use_denoising = False
    sc.render.resolution_x = 768
    sc.render.resolution_y = 896
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "AgX" if "AgX" in [i.identifier for i in sc.view_settings.bl_rna.properties["view_transform"].enum_items] else "Filmic"
    sc.view_settings.look = "None"


def _stitch_side_by_side(left_path, right_path, out_path):
    """Concatenate two same-height PNG renders side-by-side with a thin divider."""
    img_l = bpy.data.images.load(left_path)
    img_r = bpy.data.images.load(right_path)
    w, h = img_l.size[0], img_l.size[1]
    gap = 6
    out_w = w * 2 + gap
    out = bpy.data.images.new("combined", width=out_w, height=h, alpha=False)
    px_l = list(img_l.pixels)
    px_r = list(img_r.pixels)
    buf = [0.0] * (out_w * h * 4)
    row_stride_src = w * 4
    row_stride_dst = out_w * 4
    div = (0.10, 0.13, 0.15, 1.0)
    for y in range(h):
        d0 = y * row_stride_dst
        s0 = y * row_stride_src
        buf[d0:d0 + row_stride_src] = px_l[s0:s0 + row_stride_src]
        for g in range(gap):
            idx = d0 + row_stride_src + g * 4
            buf[idx:idx + 4] = div
        d1 = d0 + row_stride_src + gap * 4
        buf[d1:d1 + row_stride_src] = px_r[s0:s0 + row_stride_src]
    out.pixels.foreach_set(buf)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out.filepath_raw = out_path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(img_l)
    bpy.data.images.remove(img_r)
    bpy.data.images.remove(out)


def render_preview(obj, spec):
    os.makedirs(TMP_RENDER_DIR, exist_ok=True)
    os.makedirs(OUT_SHOT_DIR, exist_ok=True)
    # Swap to enhanced preview material for the render only (GLB already exported)
    prev_mat = make_preview_material(spec["id"])
    obj.data.materials[0] = prev_mat
    _setup_studio(spec)

    dist = spec["cam_dist"]
    cam_z = spec["cam_z"]
    bpy.ops.object.camera_add(location=(dist * 0.42, -dist * 0.92, cam_z + 0.18))
    cam = bpy.context.active_object
    cam.data.lens = 48
    _aim_object(cam, (0, 0, -0.05))
    bpy.context.scene.camera = cam

    front_path = os.path.join(TMP_RENDER_DIR, spec["id"] + "_front.png")
    bpy.context.scene.render.filepath = front_path
    bpy.ops.render.render(write_still=True)

    # 3/4 Back angle
    cam.location = (-dist * 0.44, dist * 0.90, cam_z + 0.24)
    _aim_object(cam, (0, 0, -0.05))
    back_path = os.path.join(TMP_RENDER_DIR, spec["id"] + "_back.png")
    bpy.context.scene.render.filepath = back_path
    bpy.ops.render.render(write_still=True)

    out_path = os.path.join(OUT_SHOT_DIR, spec["id"] + ".png")
    _stitch_side_by_side(front_path, back_path, out_path)
    return out_path


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
BUILDERS = {
    "ancient_door": build_ancient_door,
    "moon_gate": build_moon_gate,
    "concord_stone": build_concord_stone,
}


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    do_render = "--no-render" not in args
    targets = list(BUILDERS.keys())
    if "--only" in args:
        idx = args.index("--only")
        targets = [args[idx + 1]]

    summary = []
    for key in targets:
        clear_scene()
        spec = SPECS[key]
        obj = BUILDERS[key]()
        glb_path, info = export_glb(obj, spec)
        shot_path = None
        if do_render:
            shot_path = render_preview(obj, spec)
        summary.append((spec["id"], glb_path, info, shot_path))
        print(
            f"MARKER_OK id={spec['id']} tris={info['tris']} verts={info['verts']} "
            f"bytes={info['bytes']} min={info['min']} max={info['max']} "
            f"attrs={info['attrs']} shot={shot_path}"
        )

    print(f"gen_marker_models_blender: done ({len(summary)} marker(s))")


if __name__ == "__main__":
    main()
