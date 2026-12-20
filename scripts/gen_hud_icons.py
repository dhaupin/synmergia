#!/usr/bin/env python3
"""Mint the HUD's icons: the touch cluster and the minimap layer strip.

Two surfaces carried letter labels because the widget is small:

  touch   -- ATK / JMP / CRH / DSL / MNT / ACT on 56-96 px circles
  map     -- P / N / E / Q / * / $ / W / G / A / T on 22x16 chips, plus M

A letter is a label only for a player who already knows the layout, and it is
nothing at all for a reader -- the spoken name comes from `accessibility_name`
(UIStyles.apply_accessibility), which the icons do not touch.

Each icon is a white silhouette on transparent, 64x64, 4x supersampled so the
circle's edge is smooth at any of the cluster's sizes. White-on-transparent is
deliberate: the Button tints it with `icon_normal_color`, so one file serves
both the normal and the high-contrast palette.

Re-runs are idempotent (same bytes for the same drawing). `--check` writes
nothing and exits 1 if a shipped PNG does not match this script, so the art
cannot drift from its generator the way the embedded bundle could.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`,
the one writer this repo already has.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
TOUCH_DIR = GAME / "ui" / "textures" / "touch"
MAP_DIR = GAME / "ui" / "textures" / "map"
SIZE = 64
SS = 4  # supersample factor per axis
CHECK = "--check" in sys.argv


# --- primitives: unit coordinates (0..1, y down) -> coverage ---------------
def seg(x, y, ax, ay, bx, by, r):
    dx, dy = bx - ax, by - ay
    length2 = dx * dx + dy * dy
    t = 0.0 if length2 == 0.0 else ((x - ax) * dx + (y - ay) * dy) / length2
    t = max(0.0, min(1.0, t))
    px, py = ax + t * dx, ay + t * dy
    return (x - px) ** 2 + (y - py) ** 2 <= r * r


def disc(x, y, cx, cy, r):
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def ring(x, y, cx, cy, r, w):
    d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
    return abs(d - r) <= w


def upper_arc(x, y, cx, cy, r, w):
    return y <= cy and ring(x, y, cx, cy, r, w)


def tri(x, y, ax, ay, bx, by, cx, cy):
    """Point in a filled triangle, by half-plane sign agreement."""
    def side(px, py, qx, qy):
        return (x - qx) * (py - qy) - (px - qx) * (y - qy)
    d1, d2, d3 = side(ax, ay, bx, by), side(bx, by, cx, cy), side(cx, cy, ax, ay)
    neg = d1 < 0 or d2 < 0 or d3 < 0
    pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (neg and pos)


def dome(x, y, cx, cy, r):
    """A filled upper semicircle: shoulders, a hill, a helmet."""
    return y <= cy and (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r


def box(x, y, x0, y0, x1, y1):
    return x0 <= x <= x1 and y0 <= y <= y1


def box_ring(x, y, x0, y0, x1, y1, w):
    return box(x, y, x0, y0, x1, y1) and not box(x, y, x0 + w, y0 + w, x1 - w, y1 - w)


def diamond_ring(x, y, cx, cy, r, w):
    d = abs(x - cx) + abs(y - cy)
    return r - w <= d <= r


# --- the six action silhouettes -------------------------------------------
def attack(x, y):
    # blade, cross guard, pommel -- the action bar's sword, drawn small
    return (
        seg(x, y, 0.30, 0.72, 0.78, 0.24, 0.052)
        or seg(x, y, 0.314, 0.564, 0.456, 0.706, 0.036)
        or disc(x, y, 0.258, 0.762, 0.052)
    )


def jump(x, y):
    # up chevron, a launch stem, the ground it leaves
    return (
        seg(x, y, 0.50, 0.22, 0.27, 0.47, 0.058)
        or seg(x, y, 0.50, 0.22, 0.73, 0.47, 0.058)
        or seg(x, y, 0.50, 0.56, 0.50, 0.68, 0.035)
        or seg(x, y, 0.26, 0.80, 0.74, 0.80, 0.048)
    )


def crouch(x, y):
    # down chevron onto the ground: the mirror of jump, and the difference
    # has to survive a glance, so the ground line is the same and the arrow
    # points the other way
    return (
        seg(x, y, 0.27, 0.31, 0.50, 0.57, 0.058)
        or seg(x, y, 0.73, 0.31, 0.50, 0.57, 0.058)
        or seg(x, y, 0.26, 0.70, 0.74, 0.70, 0.048)
    )


def dodge(x, y):
    # double chevron right: a roll, not a step
    return (
        seg(x, y, 0.30, 0.26, 0.52, 0.50, 0.055)
        or seg(x, y, 0.30, 0.74, 0.52, 0.50, 0.055)
        or seg(x, y, 0.52, 0.26, 0.74, 0.50, 0.055)
        or seg(x, y, 0.52, 0.74, 0.74, 0.50, 0.055)
    )


def mount(x, y):
    # a horseshoe: the one silhouette that says "mount" without a word
    return (
        upper_arc(x, y, 0.50, 0.506, 0.25, 0.052)
        or seg(x, y, 0.25, 0.506, 0.25, 0.746, 0.052)
        or seg(x, y, 0.75, 0.506, 0.75, 0.746, 0.052)
        or disc(x, y, 0.375, 0.376, 0.028)
        or disc(x, y, 0.625, 0.376, 0.028)
    )


def interact(x, y):
    # a tap: ring plus the point of contact
    return ring(x, y, 0.50, 0.50, 0.23, 0.05) or disc(x, y, 0.50, 0.50, 0.085)


ICONS = {
    "attack": attack,
    "jump": jump,
    "crouch": crouch,
    "dodge": dodge,
    "mount": mount,
    "interact": interact,
}


# --- the minimap layer strip: 22x16 chips, so the marks are chunky ---------

def m_party(x, y):
    # two heads over a shared body: "more than one of us"
    return (
        disc(x, y, 0.34, 0.30, 0.115)
        or disc(x, y, 0.66, 0.30, 0.115)
        or dome(x, y, 0.50, 0.90, 0.30)
    )


def m_npcs(x, y):
    # one head, one pair of shoulders: the single-figure twin of party
    return disc(x, y, 0.50, 0.27, 0.14) or dome(x, y, 0.50, 0.90, 0.25)


def m_enemies(x, y):
    # a filled warning triangle: boldest mark that still reads at 14 px
    return tri(x, y, 0.50, 0.14, 0.90, 0.84, 0.10, 0.84)


def m_quests(x, y):
    # the exclamation every quest log uses
    return seg(x, y, 0.50, 0.15, 0.50, 0.56, 0.075) or disc(x, y, 0.50, 0.75, 0.085)


def m_pois(x, y):
    # a map pin: head plus tail
    return disc(x, y, 0.50, 0.35, 0.19) or tri(x, y, 0.36, 0.51, 0.64, 0.51, 0.50, 0.88)


def m_vendors(x, y):
    # a coin: the rim, then the die inside it
    return ring(x, y, 0.50, 0.50, 0.33, 0.05) or disc(x, y, 0.50, 0.50, 0.06)


def m_waypoints(x, y):
    # the diamond every map uses for a fast-travel point
    return diamond_ring(x, y, 0.50, 0.50, 0.34, 0.09)


def m_gates(x, y):
    # a gateway: two posts under an arch
    return (
        seg(x, y, 0.24, 0.86, 0.24, 0.46, 0.06)
        or seg(x, y, 0.76, 0.86, 0.76, 0.46, 0.06)
        or upper_arc(x, y, 0.50, 0.46, 0.26, 0.06)
    )


def m_ankhs(x, y):
    # an ankh is a loop, a stem and a crossbar -- no detail to lose
    return (
        ring(x, y, 0.50, 0.25, 0.13, 0.055)
        or seg(x, y, 0.50, 0.38, 0.50, 0.86, 0.055)
        or seg(x, y, 0.30, 0.53, 0.70, 0.53, 0.055)
    )


def m_towns(x, y):
    # a house, filled: a solid silhouette is what survives 14 px
    return tri(x, y, 0.50, 0.12, 0.92, 0.50, 0.08, 0.50) or box(x, y, 0.22, 0.50, 0.78, 0.88)


def m_home(x, y):
    # a hearth flame on its stone: home reads as fire, not as another house
    return (
        tri(x, y, 0.50, 0.06, 0.74, 0.50, 0.26, 0.50)
        or disc(x, y, 0.50, 0.60, 0.22)
        or seg(x, y, 0.20, 0.90, 0.80, 0.90, 0.07)
    )


def m_sky(x, y):
    # an updraft: the shaft rises off the ground, head open
    return (
        seg(x, y, 0.50, 0.84, 0.50, 0.22, 0.06)
        or seg(x, y, 0.50, 0.18, 0.30, 0.44, 0.06)
        or seg(x, y, 0.50, 0.18, 0.70, 0.44, 0.06)
        or seg(x, y, 0.24, 0.92, 0.76, 0.92, 0.07)
    )


def m_map(x, y):
    # a folded map: the sheet plus its two folds
    return (
        box_ring(x, y, 0.14, 0.24, 0.86, 0.76, 0.055)
        or seg(x, y, 0.38, 0.24, 0.38, 0.76, 0.035)
        or seg(x, y, 0.62, 0.24, 0.62, 0.76, 0.035)
    )


MAP_ICONS = {
    "party": m_party,
    "npcs": m_npcs,
    "enemies": m_enemies,
    "quests": m_quests,
    "pois": m_pois,
    "vendors": m_vendors,
    "waypoints": m_waypoints,
    "gates": m_gates,
    "ankhs": m_ankhs,
    "towns": m_towns,
    "home": m_home,
    "sky": m_sky,
    "map": m_map,
}

GROUPS = {"touch": (TOUCH_DIR, ICONS), "map": (MAP_DIR, MAP_ICONS)}


def render(shape):
    """Supersampled alpha, flattened to a white RGBA pixel list."""
    px = []
    step = 1.0 / (SIZE * SS)
    for y in range(SIZE):
        for x in range(SIZE):
            hits = 0
            for sy in range(SS):
                fy = (y * SS + sy + 0.5) * step
                for sx in range(SS):
                    fx = (x * SS + sx + 0.5) * step
                    if shape(fx, fy):
                        hits += 1
            alpha = round(255 * hits / (SS * SS))
            px.append((255, 255, 255, alpha))
    return px


def main():
    only = None
    for arg in sys.argv[1:]:
        if arg.startswith("--group="):
            only = arg.split("=", 1)[1]
    drift, wrote = [], 0
    for group, (out_dir, icons) in sorted(GROUPS.items()):
        if only and group != only:
            continue
        out_dir.mkdir(parents=True, exist_ok=True)
        for name, shape in sorted(icons.items()):
            path = out_dir / ("%s.png" % name)
            if CHECK:
                if not path.exists():
                    drift.append("%s/%s (missing)" % (group, path.name))
                    continue
                tmp = path.with_name(path.name + ".tmp")
                write_png(tmp, SIZE, SIZE, render(shape), adaptive=True)
                if tmp.read_bytes() != path.read_bytes():
                    drift.append("%s/%s (bytes differ)" % (group, path.name))
                tmp.unlink()
            else:
                write_png(path, SIZE, SIZE, render(shape), adaptive=True)
                wrote += 1
                print("wrote %s" % path.relative_to(GAME.parent))
    if CHECK:
        if drift:
            print("hud icon drift: %s" % ", ".join(drift))
            print("run: python3 scripts/gen_hud_icons.py")
            return 1
        print("hud icons match the generator (%d groups)" % len(GROUPS))
        return 0
    print("%d icons written" % wrote)
    return 0


if __name__ == "__main__":
    sys.exit(main())
