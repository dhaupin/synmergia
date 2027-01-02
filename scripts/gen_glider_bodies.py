#!/usr/bin/env python3
"""gen_glider_bodies.py - six wings, six silhouettes.

The six gliders shipped ONE plan: every body was the same swept delta scaled to
its record's span (measured: aspect 2.75 on all six, one vertex count per
family), so a Drift Kite and a Storm Spine wore the same wing and the identity
lived only in the numbers. This generator emits one Sculta-Pipe source per wing
whose PLAN carries that wing's own claim:

  * glider_drift_kite      wide, deep, low aspect (2.5) -- the slow kite
  * glider_storm_spine     narrow, long, high aspect (4.7) + dorsal spines -- fast
  * glider_reclaimer_ribs  four bare ribs, tattered panels, gaps -- salvaged
  * glider_gullwing_shade  a gull elbow (inner panel low, outer panel raised)
                           -- the tallest body, the record's 0.99 m lift
  * glider_sewn_swallow    swept points + a deep forked tail
  * glider_weaver_kite     a hexagonal kite face on a woven lattice + a streamer

Every wing keeps the family contract, which is what makes the swap safe:
`pivot("base")` at the grip bar (sculta z = 0), nose at sculta +Y (Godot -Z),
airframe z 0.55..0.60 with the skin ON its top face (z 0.60..0.62), and the
harness hanging under it with straps that butt the keel at z 0.55. The grip bar
sits at sculta (0, 0.16, 0) in every body, so `ModelData.attachment_points`
("grip") and the visual's seat law hold unchanged.

Usage:
    python3 scripts/gen_glider_bodies.py --write          # emit the six sources
    python3 scripts/gen_glider_bodies.py --eval           # + GLB into game/data/models/gliders
    python3 scripts/gen_glider_bodies.py --eval --render /tmp/wings   # + iso/top renders
    python3 scripts/gen_glider_bodies.py --sheet OUT.png  # labelled receipt sheet
    python3 scripts/gen_glider_bodies.py --measure        # span/lift read per wing
    python3 scripts/gen_glider_bodies.py --check          # six distinct plans + GLBs present

Sculta is the npx lane (no cargo, no GPU): `npx --yes sculta-3d@0.6.0 eval`.
Run `godot --headless --path game --import` after --eval, then
`sh scripts/godot_test_runner.sh test_glider_equip`.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT / "game" / "data" / "art" / "src"
MODEL_DIR = ROOT / "game" / "data" / "models" / "gliders"
SCULTA = ["npx", "--yes", "sculta-3d@0.6.0"]

# Every wing's harness is the family's: the grip bar at sculta (0, 0.16, 0) so
# the exported pivot("base") IS the bar the body's hands hold.
GRIP_Y = 0.16
KEEL_Z0, KEEL_Z1 = 0.51, 0.60      # airframe slab: keel/spars ride here
SKIN_Z0, SKIN_Z1 = 0.60, 0.62      # the skin sits ON the airframe's top face
STRAP_Z1 = 0.55                    # straps butt the keel's underside

PLANS: dict[str, dict] = {
    # ---------------------------------------------------------------- slow kite
    "glider_drift_kite": dict(
        name="Drift Kite",
        span=6.60,
        chord=2.60,
        # A broad, gently swept delta with a rounded tip: 6.60 / 2.60 = 2.5.
        plan=[(-0.03, 1.30), (1.10, 1.18), (2.30, 0.88), (3.10, 0.48),
              (3.30, 0.24), (3.30, 0.02), (2.10, -0.70), (0.90, -1.18),
              (-0.03, -1.30)],
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(1.20, -1.20),
        spar=[(0.00, 1.28), (1.10, 1.16), (2.30, 0.86), (3.26, 0.20)],
        cross_x=0.90,
        materials=dict(
            frame=('kite_willow', (0.45, 0.33, 0.20), 0.85, None),
            skin=('kite_linen', (0.86, 0.82, 0.70), 0.95, None),
            rib=('kite_rib', (0.62, 0.52, 0.36), 0.90, None),
            accent=('kite_teal', (0.10, 0.60, 0.58), 0.40, (0.10, 0.70, 0.66)),
            strap=('kite_strap', (0.30, 0.24, 0.16), 0.90, None),
            wrap=('kite_wrap', (0.20, 0.16, 0.12), 0.90, None),
        ),
        # Two willow ridges across the chord: the slow kite's deep camber.
        ridges=[(1.20, 0.34, -0.55), (2.30, 0.30, -0.60)],
        accent="seam",
        note="wide slow kite: aspect 2.5, deep chord, rounded tip",
    ),
    # ------------------------------------------------------------- fast spine
    "glider_storm_spine": dict(
        name="Storm Spine",
        span=7.00,
        chord=1.50,
        # Slender and long: 7.00 / 1.50 = 4.7, a 60 deg sweep to a sharp tip.
        plan=[(-0.03, 0.75), (1.40, 0.52), (2.70, 0.26), (3.44, 0.04),
              (3.50, -0.04), (2.40, -0.38), (1.00, -0.66), (-0.03, -0.75)],
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(0.70, -0.70),
        spar=[(0.00, 0.73), (1.40, 0.50), (2.70, 0.24), (3.46, 0.00)],
        cross_x=0.62,
        materials=dict(
            frame=('storm_bone', (0.34, 0.36, 0.40), 0.80, None),
            skin=('storm_dark', (0.24, 0.26, 0.30), 0.88, None),
            rib=('storm_steel', (0.38, 0.42, 0.46), 0.55, None),
            accent=('storm_arc', (0.36, 0.72, 0.86), 0.35, (0.30, 0.75, 0.95)),
            strap=('kite_strap', (0.30, 0.24, 0.16), 0.90, None),
            wrap=('kite_wrap', (0.20, 0.16, 0.12), 0.90, None),
        ),
        # The spine: five dorsal blades along the keel, tallest mid-chord.
        spines=[(0.60, 0.16), (0.28, 0.22), (-0.04, 0.26),
                (-0.36, 0.20), (-0.64, 0.12)],
        accent="arc",
        note="narrow fast spine: aspect 4.7, sharp swept tip, dorsal blades",
    ),
    # --------------------------------------------------------------- salvaged
    "glider_reclaimer_ribs": dict(
        name="Reclaimer Ribs",
        span=6.90,
        chord=2.40,
        # Four bare ribs, no continuous sail: tattered panels hang between them.
        plan=None,
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(1.10, -1.10),
        spar=None,
        cross_x=0.95,
        ribs=[(0.10, 0.95, 1.70, 0.80, 3.30, 0.42),
              (0.10, 0.45, 1.75, 0.34, 3.42, 0.10),
              (0.10, -0.05, 1.70, -0.16, 3.35, -0.22),
              (0.10, -0.55, 1.60, -0.66, 3.10, -0.55)],
        teeth=3,
        materials=dict(
            frame=('rib_iron', (0.28, 0.22, 0.18), 0.80, None),
            skin=('rib_parchment', (0.80, 0.74, 0.56), 0.95, None),
            rib=('rib_bone', (0.76, 0.72, 0.60), 0.85, None),
            accent=('rib_ember', (0.55, 0.30, 0.16), 0.60, None),
            strap=('rib_leather', (0.34, 0.26, 0.18), 0.90, None),
            wrap=('rib_leather', (0.34, 0.26, 0.18), 0.90, None),
        ),
        accent="patch",
        note="ragged reclaimer: four exposed ribs, tattered panels, gaps",
    ),
    # ------------------------------------------------------------------- gull
    "glider_gullwing_shade": dict(
        name="Gullwing Shade",
        span=6.20,
        chord=2.00,
        # The gull elbow: the inner panel flies at the airframe, the outer panel
        # is RAISED -- the tallest body in the family, which is its 0.99 m lift.
        plan=None,
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(1.00, -1.00),
        spar=[(0.00, 0.98), (0.90, 0.90), (1.55, 0.60), (2.05, 0.30)],
        cross_x=0.85,
        inner=[(-0.03, 1.00), (0.90, 0.92), (1.55, 0.62), (2.05, 0.34),
               (2.05, -0.50), (1.20, -0.86), (-0.03, -1.00)],
        outer=[(2.05, 0.34), (2.55, 0.30), (3.10, 0.12), (3.10, -0.02),
               (2.50, -0.16), (2.05, -0.50)],
        elbow_z=(0.60, 0.94),
        materials=dict(
            frame=('gull_iron', (0.30, 0.31, 0.34), 0.70, None),
            skin=('gull_bone', (0.74, 0.72, 0.64), 0.90, None),
            rib=('gull_slate', (0.26, 0.28, 0.32), 0.70, None),
            accent=('gull_rust', (0.42, 0.26, 0.16), 0.80, None),
            strap=('gull_strap', (0.26, 0.22, 0.18), 0.90, None),
            wrap=('gull_strap', (0.26, 0.22, 0.18), 0.90, None),
        ),
        accent="notch",
        note="gull wing: inner panel low, outer raised (the family's tallest body)",
    ),
    # --------------------------------------------------------------- swallow
    "glider_sewn_swallow": dict(
        name="Sewn Swallow",
        span=6.80,
        chord=2.00,
        # Swept points and a DEEP FORK: two long streamers split the tail.
        plan=[(-0.03, 1.00), (1.30, 0.86), (2.60, 0.44), (3.34, 0.12),
              (3.40, 0.00), (2.20, -0.36), (1.10, -0.62), (-0.03, -0.68)],
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(0.95, -0.65),
        spar=[(0.00, 0.98), (1.30, 0.84), (2.60, 0.42), (3.36, 0.04)],
        cross_x=0.90,
        fork=[(0.06, -0.66), (0.52, -0.72), (0.40, -1.86), (0.10, -1.52)],
        stitches=[0.30, 0.05, -0.20, -0.45],
        materials=dict(
            frame=('kite_willow', (0.45, 0.33, 0.20), 0.85, None),
            skin=('swallow_cream', (0.88, 0.84, 0.70), 0.95, None),
            rib=('swallow_indigo', (0.18, 0.20, 0.38), 0.80, None),
            accent=('swallow_indigo', (0.18, 0.20, 0.38), 0.60, None),
            strap=('kite_strap', (0.30, 0.24, 0.16), 0.90, None),
            wrap=('kite_wrap', (0.20, 0.16, 0.12), 0.90, None),
        ),
        accent="stitch",
        note="sewn swallow: swept points, deep forked tail, stitched seams",
    ),
    # ---------------------------------------------------------------- weaver
    "glider_weaver_kite": dict(
        name="Weaver's Kite",
        span=6.40,
        chord=2.80,
        # A hexagonal kite FACE (a true kite plan), not a delta: 6.40 / 2.80.
        plan=[(-0.03, 1.40), (1.20, 0.98), (2.40, 0.48), (3.20, 0.02),
              (2.40, -0.52), (1.20, -0.98), (-0.03, -1.40)],
        skin_z=(SKIN_Z0, SKIN_Z1),
        keel_y=(1.30, -1.30),
        spar=[(0.00, 1.38), (1.20, 0.96), (2.40, 0.46), (3.16, 0.00)],
        cross_x=1.10,
        lattice=[((0.06, 1.20), (2.90, -0.30)), ((0.06, 0.60), (3.00, 0.30)),
                 ((0.06, -1.10), (2.20, 0.55))],
        streamer=2.60,
        materials=dict(
            frame=('weaver_reed', (0.36, 0.30, 0.16), 0.85, None),
            skin=('weaver_ochre', (0.74, 0.60, 0.32), 0.92, None),
            rib=('weaver_green', (0.30, 0.44, 0.24), 0.85, None),
            accent=('weaver_green', (0.30, 0.44, 0.24), 0.60, None),
            strap=('kite_strap', (0.30, 0.24, 0.16), 0.90, None),
            wrap=('kite_wrap', (0.20, 0.16, 0.12), 0.90, None),
        ),
        accent="weave",
        note="weaver's kite: hexagonal face, woven battens, long streamer tail",
    ),
}


def _fmt(v: float) -> str:
    return ("%.4f" % v).rstrip("0").rstrip(".") if v != int(v) else "%d" % int(v)


def _mat(key: str, m: dict) -> str:
    name, colour, rough, emissive = m[key]
    body = 'mat("%s", color=(%s, %s, %s), roughness=%s' % (
        name, _fmt(colour[0]), _fmt(colour[1]), _fmt(colour[2]), _fmt(rough))
    if emissive:
        body += ", emissive=(%s, %s, %s)" % tuple(_fmt(c) for c in emissive)
    return body + ")"


def _poly(points: list[tuple[float, float]]) -> str:
    return "[" + ", ".join("(%s, %s)" % (_fmt(x), _fmt(y)) for x, y in points) + "]"


def emit(spec: dict) -> str:
    """One wing's Sculta-Pipe source, from its plan.

    Three exported parts, and no more: `frame`, `harness`, `wing`. Every
    crossing member (seams, ridges, spines, ribs, patches, fork, battens,
    streamer, the gull's elbow) is boolean-UNIONED into the wing, because a
    union is one solid and cannot report a contact -- the layer law the family
    has always used.
    """
    m = spec["materials"]
    z0, z1 = spec["skin_z"]
    keel_nose, keel_tail = spec["keel_y"]
    keel_len = keel_nose - keel_tail
    top = z1 + 0.002
    lines: list[str] = []
    add = lines.append

    add("# %s.sculta -- the %s body." % (spec["id"], spec["name"]))
    add("# Generated by scripts/gen_glider_bodies.py (edit the PLAN there, not here):")
    add("#   %s" % spec["note"])
    add("#")
    add("# Family contract (every wing): pivot(\"base\") at the grip bar (z = 0),")
    add("# nose at sculta +Y, airframe z %.2f..%.2f, skin ON its top face (%.2f..%.2f),"
        % (KEEL_Z0, KEEL_Z1, z0, z1))
    add("# harness under it with straps butting the keel at z %.2f." % STRAP_Z1)
    add("#")
    add("# Eval:")
    add("#   npx --yes sculta-3d@0.6.0 eval --scene --critique --json \\")
    add("#     -o %s.glb --render %s.png --size 512 %s.sculta"
        % (spec["id"], spec["id"], spec["id"]))
    add("")
    add("# --- airframe: keel, crossbar, leading-edge spars (one solid) -----------")
    add("_keel = box(0.09, %s, 0.09) | bevel(top_rim, 0.01) | %s | align(z, min, %s) | align(y, center, %s)"
        % (_fmt(keel_len), _mat("frame", m), _fmt(KEEL_Z0), _fmt((keel_nose + keel_tail) / 2.0)))
    add("_cross = cyl(0.020, %s, segs=10) | rot(0.0, 90.0, 0.0) | %s | align(z, center, 0.575) | align(y, center, 0.02)"
        % (_fmt(spec["cross_x"] * 2.0), _mat("frame", m)))
    if spec.get("spar"):
        pts = list(spec["spar"])
        # The spar starts INSIDE the keel AND 8 cm across the centreline: a
        # member that merely touches x = 0 makes `mirror(x)` a shifted-tool
        # boolean (measured: 4.35 m vertex displacement, refused), while an
        # overlap unions cleanly and keeps the frame one shell.
        pts[0] = (-0.08, keel_nose - 0.10)
        path = ", ".join("(%s, %s, 0.575)" % (_fmt(x), _fmt(y)) for x, y in pts)
        add("_spar_r = tube([%s], r=0.022) | %s" % (path, _mat("frame", m)))
        add("_spar_l = _spar_r | mirror(x)")
        add("frame = union([_keel, _cross, _spar_r, _spar_l])")
    else:
        add("frame = union([_keel, _cross])")

    add("")
    add("# --- harness: grip bar, grips, straps (the family's, unmoved) -----------")
    add("_bar = cyl(0.022, 0.44, segs=10) | rot(0.0, 90.0, 0.0) | %s | align(z, min, 0.0) | align(x, center, 0.0) | align(y, center, %s)"
        % (_mat("frame", m), _fmt(GRIP_Y)))
    for side, sx in (("r", "0.25"), ("l", "-0.25")):
        add("_grip_%s = cyl(0.030, 0.12, segs=8) | rot(0.0, 90.0, 0.0) | %s | align(z, min, 0.0) | align(x, center, %s) | align(y, center, %s)"
            % (side, _mat("wrap", m), sx, _fmt(GRIP_Y)))
    for side, sx in (("r", "0.20"), ("l", "-0.20"), ("c", "0.0")):
        add("_strap_%s = box(0.03, 0.03, %s) | %s | align(z, min, 0.02) | align(x, center, %s) | align(y, center, %s)"
            % (side, _fmt(STRAP_Z1 - 0.06), _mat("strap", m), sx, _fmt(GRIP_Y)))
    add("harness = union([_bar, _grip_r, _grip_l, _strap_r, _strap_l, _strap_c])")

    add("")
    parts: list[str] = []
    if spec.get("plan"):
        add("# --- skin: the wing's own PLAN, extruded on the airframe's top face ----")
        add("_sail = extrude2d(%s, %s, %s, plane=\"xy\") | %s"
            % (_poly(spec["plan"]), _fmt(z0), _fmt(z1), _mat("skin", m)))
        parts.append("_sail")
    elif spec.get("ribs"):
        add("# --- skin: NO continuous sail -- tattered panels between bare ribs -----")
        ribs = spec["ribs"]
        for i, (x0, y0, x1, y1, x2, y2) in enumerate(ribs):
            add("_rib_%d = tube([(-0.08, %s, 0.575), (%s, %s, 0.575), (%s, %s, 0.575)], r=0.030) | %s"
                % (i, _fmt(y0), _fmt(x1), _fmt(y1), _fmt(x2), _fmt(y2), _mat("rib", m)))
            parts.append("_rib_%d" % i)
        for i in range(len(ribs) - 1):
            _, ya0, xa1, ya1, xa2, ya2 = ribs[i]
            _, yb0, xb1, yb1, xb2, yb2 = ribs[i + 1]
            panel = _tattered_panel(ya0, ya1, ya2, yb0, yb1, yb2,
                                    xa1, xa2, xb1, xb2, spec["teeth"])
            add("_panel_%d = extrude2d(%s, %s, %s, plane=\"xy\") | %s"
                % (i, _poly(panel), _fmt(z0), _fmt(z1), _mat("skin", m)))
            parts.append("_panel_%d" % i)
    elif spec.get("inner"):
        add("# --- skin: the GULL ELBOW -- inner panel low, outer panel RAISED ------")
        ez0, ez1 = spec["elbow_z"]
        add("_inner = extrude2d(%s, %s, %s, plane=\"xy\") | %s"
            % (_poly(spec["inner"]), _fmt(z0), _fmt(z1), _mat("skin", m)))
        add("_outer = extrude2d(%s, %s, %s, plane=\"xy\") | %s"
            % (_poly(spec["outer"]), _fmt(ez0), _fmt(ez1), _mat("skin", m)))
        add("_elbow = box(0.14, %s, %s) | %s | align(x, min, 2.00) | align(z, min, %s) | align(y, center, -0.08)"
            % (_fmt(spec["chord"] * 0.42), _fmt(ez1 - z0), _mat("rib", m), _fmt(z0)))
        parts += ["_inner", "_outer", "_elbow"]

    add("")
    _emit_accent(add, spec, m, z0, z1, parts)
    add("")
    add("# --- assembly: the wing is ONE solid per side, then the pair -------------")
    if spec.get("ribs"):
        # A reclaimer's ribs are BARE members: they cross each other at the keel
        # and cross their own torn panels, so a single union is a non-manifold
        # refusal (measured: 109 bad edges). The ribs and the salvage are two
        # parts instead -- the ribs a union per side, the panels+patches a union.
        add("ribs_r = union([%s])" % ", ".join(parts[:len(spec["ribs"])]))
        add("ribs = union([ribs_r, ribs_r | mirror(x)])")
        add("salvage_r = union([%s])" % ", ".join(parts[len(spec["ribs"]):]))
        add("salvage = union([salvage_r, salvage_r | mirror(x)])")
    else:
        add("wing_r = union([%s])" % ", ".join(parts))
        add("wing = union([wing_r, wing_r | mirror(x)])")
    add("")
    add("pivot(\"base\")")
    return "\n".join(lines) + "\n"


def _tattered_panel(ya0, ya1, ya2, yb0, yb1, yb2, xa1, xa2, xb1, xb2,
                    teeth) -> list[tuple[float, float]]:
    """A torn panel between two ribs, as a simple polygon.

    The OUTBOARD edge is the torn one: it walks from rib A's tip to rib B's tip
    biting inboard between the teeth, so the wing's silhouette is ragged where
    a player sees it (a torn edge hidden at the keel reads as a solid slab --
    the first cut put the teeth there and the plan looked like a box). The
    corners stop 3 % short of the rib tips: an edge landing exactly on a rib's
    end cap grazes it, and a grazing union is a non-manifold refusal.
    """
    t = 0.97
    ax = xa2 + (xa1 - xa2) * (1.0 - t)
    ay = ya2 + (ya1 - ya2) * (1.0 - t)
    bx = xb2 + (xb1 - xb2) * (1.0 - t)
    by = yb2 + (yb1 - yb2) * (1.0 - t)
    root_x = 0.12
    pts: list[tuple[float, float]] = [(root_x, ya0 - 0.02), (ax, ay - 0.02)]
    steps = teeth * 2
    for i in range(1, steps):
        u = i / float(steps)
        x = ax + (bx - ax) * u
        y = (ay - 0.02) + ((by + 0.02) - (ay - 0.02)) * u
        bite = 0.20 if i % 2 else 0.06
        pts.append((x - bite, y))
    pts += [(bx, by + 0.02), (root_x, yb0 + 0.02)]
    return pts


def _emit_accent(add, spec: dict, m: dict, z0: float, z1: float, parts: list[str]) -> None:
    """The one detail that names each wing, unioned into the wing itself."""
    kind = spec["accent"]
    top = z1 + 0.002
    if kind == "seam":
        add("# --- accent: a teal seam along each leading edge + two willow ridges --")
        pts = [(-0.08, spec["spar"][0][1])] + list(spec["spar"][1:])
        path = ", ".join("(%s, %s, %s)" % (_fmt(x), _fmt(y), _fmt(top)) for x, y in pts)
        add("_seam = tube([%s], r=0.014) | %s" % (path, _mat("accent", m)))
        parts.append("_seam")
        for i, (x, half, y) in enumerate(spec["ridges"]):
            add("_ridge_%d = tube([(%s, %s, %s), (%s, 0, %s), (%s, %s, %s)], r=0.013) | %s"
                % (i, _fmt(x), _fmt(half), _fmt(top), _fmt(x + 0.16), _fmt(top),
                   _fmt(x), _fmt(y), _fmt(top), _mat("rib", m)))
            parts.append("_ridge_%d" % i)
    elif kind == "arc":
        add("# --- accent: dorsal blades on the spine, an arc along each leading edge -")
        for i, (y, h) in enumerate(spec["spines"]):
            add("_spine_%d = cone(0.055, 0.006, %s, segs=6) | %s | align(z, min, %s) | align(x, center, 0.0) | align(y, center, %s)"
                % (i, _fmt(h), _mat("rib", m), _fmt(z0), _fmt(y)))
            parts.append("_spine_%d" % i)
        pts = [(-0.08, spec["spar"][0][1])] + list(spec["spar"][1:])
        path = ", ".join("(%s, %s, %s)" % (_fmt(x), _fmt(y), _fmt(top)) for x, y in pts)
        add("_arc = tube([%s], r=0.012) | %s" % (path, _mat("accent", m)))
        parts.append("_arc")
    elif kind == "patch":
        add("# --- accent: ember-lashed patches over two of the torn panels ----------")
        add("_patch_a = extrude2d([(0.55, 0.66), (1.30, 0.52), (1.26, 0.30), (0.52, 0.44)], %s, %s, plane=\"xy\") | %s"
            % (_fmt(z1 - 0.008), _fmt(z1 + 0.012), _mat("accent", m)))
        add("_patch_b = extrude2d([(0.70, -0.16), (1.45, -0.28), (1.40, -0.44), (0.66, -0.34)], %s, %s, plane=\"xy\") | %s"
            % (_fmt(z1 - 0.008), _fmt(z1 + 0.012), _mat("accent", m)))
        parts += ["_patch_a", "_patch_b"]
    elif kind == "notch":
        add("# --- accent: rust tabs on each raised tip, and a slate rib per panel ---")
        ez1 = spec["elbow_z"][1]
        add("_tip = extrude2d([(2.98, 0.16), (3.12, 0.11), (3.12, 0.02), (2.98, 0.06)], %s, %s, plane=\"xy\") | %s"
            % (_fmt(ez1), _fmt(ez1 + 0.012), _mat("accent", m)))
        add("_rib = tube([(0.30, 0.80, %s), (1.30, 0.20, %s), (2.00, -0.34, %s)], r=0.016) | %s"
            % (_fmt(top), _fmt(top), _fmt(top), _mat("rib", m)))
        add("_fold = tube([(2.06, 0.32, %s), (2.06, -0.10, %s), (2.06, -0.48, %s)], r=0.020) | %s"
            % (_fmt(ez1), _fmt(ez1), _fmt(ez1), _mat("rib", m)))
        parts += ["_tip", "_rib", "_fold"]
    elif kind == "stitch":
        add("# --- accent: indigo stitch rows across the sail, and the fork's edge ---")
        for i, y in enumerate(spec["stitches"]):
            add("_stitch_%d = box(2.90, 0.02, 0.014) | %s | align(z, min, %s) | align(x, center, 1.70) | align(y, center, %s)"
                % (i, _mat("accent", m), _fmt(top), _fmt(y)))
            parts.append("_stitch_%d" % i)
        add("_fork = extrude2d(%s, %s, %s, plane=\"xy\") | %s"
            % (_poly(spec["fork"]), _fmt(z0), _fmt(z1), _mat("skin", m)))
        parts.append("_fork")
    elif kind == "weave":
        add("# --- accent: the woven lattice, and a long tail streamer ---------------")
        for i, (a, b) in enumerate(spec["lattice"]):
            add("_batten_%d = tube([(-0.08, %s, %s), (%s, %s, %s)], r=0.016) | %s"
                % (i, _fmt(a[1]), _fmt(top), _fmt(b[0]), _fmt(b[1]), _fmt(top), _mat("rib", m)))
            parts.append("_batten_%d" % i)
        tail = spec["streamer"]
        add("_streamer = tube([(-0.08, %s, 0.555), (0.10, %s, 0.470), (-0.08, %s, 0.520)], r=0.012) | %s"
            % (_fmt(spec["keel_y"][1] + 0.10), _fmt(spec["keel_y"][1] - tail * 0.55),
               _fmt(spec["keel_y"][1] - tail), _mat("accent", m)))
        parts.append("_streamer")


def source_path(wid: str) -> Path:
    return SRC_DIR / wid / ("%s.sculta" % wid)


def glb_path(wid: str) -> Path:
    return MODEL_DIR / ("%s.glb" % wid)


def write_all() -> int:
    n = 0
    for wid, spec in PLANS.items():
        spec = dict(spec, id=wid)
        path = source_path(wid)
        path.parent.mkdir(parents=True, exist_ok=True)
        text = emit(spec)
        old = path.read_text(encoding="utf-8") if path.exists() else None
        path.write_text(text, encoding="utf-8")
        print("%-26s %s %s" % (wid, "wrote" if old != text else "unchanged", path.relative_to(ROOT)))
        n += 1
    return n


def eval_all(render_dir: Path | None) -> int:
    if render_dir:
        render_dir.mkdir(parents=True, exist_ok=True)
    for wid in PLANS:
        src = source_path(wid)
        out = glb_path(wid)
        cmd = SCULTA + ["eval", "--scene", "--critique", "--json", "-o", str(out)]
        if render_dir:
            for view in ("iso", "top"):
                pass
            cmd += ["--render", str(render_dir / ("%s_iso.png" % wid)), "--view", "iso", "--size", "512"]
        cmd.append(str(src))
        res = subprocess.run(cmd, capture_output=True, text=True)
        ok = res.returncode == 0
        print("%-26s eval %s%s" % (wid, "ok" if ok else "FAILED",
                                   "" if ok else " :: " + (res.stderr or res.stdout)[-400:]))
        if not ok:
            return 1
        if render_dir:
            res2 = subprocess.run(SCULTA + ["eval", "--scene", "--view", "top", "--size", "512",
                                            "--render", str(render_dir / ("%s_top.png" % wid)),
                                            str(src)], capture_output=True, text=True)
            if res2.returncode != 0:
                print("%-26s top render FAILED" % wid)
                return 1
    return 0


def measure() -> list[dict]:
    """Each shipped GLB's lateral span and skin height, from its own vertices.

    Sculta writes every part as a NODE with its own translation (frame at
    y = 0.51, wing at y = 0.60, harness at z = -0.16), so the vertices must be
    walked through the node transforms -- reading the raw buffers reports the
    parts' LOCAL boxes (measured: every wing "lift 0.510", the harness's own
    height) instead of the body's.
    """
    sys.path.insert(0, str(ROOT / "scripts"))
    from gen_glider_icons import _glb  # the one GLB reader

    rows = []
    for wid in PLANS:
        tris = _placed_triangles(glb_path(wid))
        pts = tris.reshape(-1, 3)
        span = float(pts[:, 0].max() - pts[:, 0].min())
        lift = float(pts[:, 1].max())          # GLB is Y-up: Godot Y = sculta z
        chord = float(pts[:, 2].max() - pts[:, 2].min())
        # The aspect is the PLAN's own claim: the measured chord would count a
        # tail streamer (the weaver reads 5.30 m with its streamer, 2.80 m of
        # wing), so the identity column is span / authored chord.
        rows.append(dict(id=wid, span=span, lift=lift, chord=chord,
                         aspect=span / float(PLANS[wid]["chord"]),
                         tris=int(tris.shape[0])))
    return rows


def _placed_triangles(glb: Path) -> "object":
    """Every triangle of the GLB in scene space (node translations applied)."""
    import numpy as np
    sys.path.insert(0, str(ROOT / "scripts"))
    from gen_glider_icons import _accessor, _glb

    doc, binary = _glb(glb)
    nodes = doc.get("nodes", [])
    out = []
    for node in nodes:
        if "mesh" not in node:
            continue
        t = np.array(node.get("translation", [0.0, 0.0, 0.0]), dtype="f8")
        sc = np.array(node.get("scale", [1.0, 1.0, 1.0]), dtype="f8")
        rot = node.get("rotation")
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            pos = _accessor(doc, binary, prim["attributes"]["POSITION"]).astype("f8")
            if "indices" in prim:
                idx = _accessor(doc, binary, prim["indices"]).astype("i4").ravel()
            else:
                idx = np.arange(len(pos), dtype="i4")
            pts = pos * sc
            if rot:
                x, y, z, w = rot
                m = np.array([
                    [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                    [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                    [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
                pts = pts @ m.T
            out.append((pts + t)[idx.reshape(-1, 3)])
    import numpy as _np
    return _np.concatenate(out)


def check() -> int:
    rows = measure()
    bad = 0
    seen_aspect: list[float] = []
    for r in rows:
        print("%-26s span %.3f m  lift %.3f m  chord %.2f m  aspect %.2f  %d tris"
              % (r["id"], r["span"], r["lift"], r["chord"], r["aspect"], r["tris"]))
        for other in seen_aspect:
            if abs(other - r["aspect"]) < 0.15:
                print("  FAIL %s and a sibling share aspect %.2f (one plan scaled)" % (r["id"], r["aspect"]))
                bad += 1
        seen_aspect.append(r["aspect"])
    # the family's own law: no two bodies may be the same mesh up to scale
    counts = [r["tris"] for r in rows]
    if len(set(counts)) < len(counts):
        print("  FAIL two bodies carry the same triangle count (one plan scaled)")
        bad += 1
    print("six bodies: %d distinct plans, %d failure(s)" % (len(set(counts)), bad))
    return 1 if bad else 0


def sheet(out: Path, render_dir: Path) -> int:
    from PIL import Image, ImageDraw, ImageFont

    rows = {r["id"]: r for r in measure()}
    cell_w, cell_h, pad, label_h = 260, 260, 12, 46
    width = pad + 2 * (cell_w + pad)
    height = pad + len(PLANS) * (cell_h + label_h + pad)
    canvas = Image.new("RGB", (width, height), (24, 26, 31))
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
        small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 13)
    except OSError:
        font = small = ImageFont.load_default()
    for i, (wid, spec) in enumerate(PLANS.items()):
        y = pad + i * (cell_h + label_h + pad)
        for j, view in enumerate(("iso", "top")):
            png = render_dir / ("%s_%s.png" % (wid, view))
            if not png.exists():
                print("missing render %s" % png)
                return 1
            img = Image.open(png).convert("RGB").resize((cell_w, cell_h), Image.LANCZOS)
            canvas.paste(img, (pad + j * (cell_w + pad), y))
        r = rows[wid]
        draw.text((pad, y + cell_h + 4), "%s  (%s)" % (spec["name"], view_name(view)),
                  fill=(232, 228, 216), font=font)
        draw.text((pad, y + cell_h + 24),
                  "span %.3f m  lift %.3f m  chord %.2f m  aspect %.2f"
                  % (r["span"], r["lift"], r["chord"], r["aspect"]),
                  fill=(150, 190, 210), font=small)
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out)
    print("sheet -> %s (%dx%d)" % (out, canvas.width, canvas.height))
    return 0


def view_name(view: str) -> str:
    return "iso" if view == "iso" else "plan (top)"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--write", action="store_true", help="emit the six .sculta sources")
    ap.add_argument("--eval", action="store_true", help="eval each source into its GLB")
    ap.add_argument("--render", metavar="DIR", help="write iso + top renders here")
    ap.add_argument("--sheet", metavar="PNG", help="labelled receipt sheet of the renders")
    ap.add_argument("--measure", action="store_true", help="span/lift read per wing")
    ap.add_argument("--check", action="store_true", help="six distinct plans, GLBs present")
    args = ap.parse_args()
    if not any([args.write, args.eval, args.sheet, args.measure, args.check]):
        ap.print_help()
        return 2
    if args.write:
        write_all()
    if args.eval:
        rc = eval_all(Path(args.render) if args.render else None)
        if rc:
            return rc
    if args.measure:
        for r in measure():
            print("%-26s span %.3f m  lift %.3f m  chord %.2f m  aspect %.2f"
                  % (r["id"], r["span"], r["lift"], r["chord"], r["aspect"]))
    if args.sheet:
        return sheet(Path(args.sheet), Path(args.render or "/tmp/wings"))
    if args.check:
        return check()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
