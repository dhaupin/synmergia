#!/usr/bin/env python3
"""Mint the village architecture material tiles (albedo + normal pairs).

The starter village buildings were flat single-colour boxes: plaster walls with
no surface, plain brown roofs, smooth stone. This generator writes four
seamless 256 px tiles plus a tangent-space normal map for each, all neutral
grain (mean ~0.92) so the authored palette colours stay the truth while the
surface reads as plaster, planks, roof tiles and stone blockwork:

  village/plaster.png  + _n.png   trowelled lime stucco
  village/wood.png     + _n.png   vertical timber planks with seams
  village/roof.png     + _n.png   overlapping shingle rows
  village/stone.png    + _n.png   coursed ashlar stone blocks

All fields wrap at 256 px, so triplanar mapping never shows a seam. Re-runs
are idempotent; `--check` writes nothing and exits 1 if a shipped tile differs
from this generator.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`.
"""

import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures" / "village"
SIZE = 256
N = SIZE * SIZE
CHECK = "--check" in sys.argv


def clamp8(v):
    return max(0, min(255, int(round(v * 255.0))))


def noise_xy(rng, cx, cy):
    """Wrapping value noise on a cx x cy lattice (cx == cy is isotropic)."""
    grid = [[rng.random() for _ in range(cx)] for _ in range(cy)]
    out = [0.0] * N
    for y in range(SIZE):
        fy = y * cy / SIZE
        iy = int(fy)
        ty = fy - iy
        ty = ty * ty * (3.0 - 2.0 * ty)
        row0 = grid[iy % cy]
        row1 = grid[(iy + 1) % cy]
        base = y * SIZE
        for x in range(SIZE):
            fx = x * cx / SIZE
            ix = int(fx)
            tx = fx - ix
            tx = tx * tx * (3.0 - 2.0 * tx)
            x0 = ix % cx
            x1 = (ix + 1) % cx
            a = row0[x0] + (row0[x1] - row0[x0]) * tx
            b = row1[x0] + (row1[x1] - row1[x0]) * tx
            out[base + x] = a + (b - a) * ty
    return out


def fbm_xy(rng, octaves):
    acc = [0.0] * N
    total = 0.0
    for cx, cy, weight in octaves:
        layer = noise_xy(rng, cx, cy)
        for i in range(N):
            acc[i] += layer[i] * weight
        total += weight
    return [v / total for v in acc]


def normal_from_height(height, strength):
    normal = []
    for y in range(SIZE):
        for x in range(SIZE):
            hl = height[y * SIZE + ((x - 1) % SIZE)]
            hr = height[y * SIZE + ((x + 1) % SIZE)]
            hu = height[((y - 1) % SIZE) * SIZE + x]
            hd = height[((y + 1) % SIZE) * SIZE + x]
            dx = (hl - hr) * strength
            dy = (hu - hd) * strength
            nz = 1.0
            ln = math.sqrt(dx * dx + dy * dy + nz * nz)
            nx, ny, nz = dx / ln, dy / ln, nz / ln
            normal.append((clamp8(nx * 0.5 + 0.5), clamp8(ny * 0.5 + 0.5),
                           clamp8(nz * 0.5 + 0.5), 255))
    return normal


def shade_pixels(height, warm_field, lo, hi, warm_amt, alpha_fn=None):
    """Neutral grain: v in [lo, hi] from height, a faint warm drift."""
    px = []
    for y in range(SIZE):
        base = y * SIZE
        for x in range(SIZE):
            i = base + x
            v = lo + (hi - lo) * height[i]
            warm = (warm_field[i] - 0.5) * warm_amt
            r = clamp8(v + warm)
            g = clamp8(v)
            b = clamp8(v - warm * 0.6)
            a = 255 if alpha_fn is None else alpha_fn(x, y)
            px.append((r, g, b, a))
    return px


def build_plaster():
    rng = random.Random(3101)
    broad = fbm_xy(rng, [(4, 4, 1.0), (8, 8, 0.7)])
    # Trowel strokes: long horizontal sweeps with a fine vertical ripple.
    stroke = fbm_xy(rng, [(6, 48, 1.0), (14, 96, 0.5)])
    grit = fbm_xy(rng, [(64, 64, 1.0), (128, 128, 0.6)])
    height = [0.42 * broad[i] + 0.33 * stroke[i] + 0.25 * grit[i] for i in range(N)]
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    height = [(h - lo) / span for h in height]
    albedo = shade_pixels(height, broad, 0.86, 0.99, 0.035)
    return albedo, normal_from_height(height, 1.5)


def build_wood():
    rng = random.Random(3102)
    planks = 6
    pw = SIZE / planks
    # Grain: stretched along the plank (vertical), fine across it.
    grain_a = fbm_xy(rng, [(48, 6, 1.0), (96, 12, 0.6)])
    grain_b = fbm_xy(rng, [(16, 4, 1.0), (32, 8, 0.5)])
    plank_tone = [rng.uniform(0.86, 1.0) for _ in range(planks)]
    height = [0.0] * N
    seam = [0.0] * N
    for y in range(SIZE):
        for x in range(SIZE):
            i = y * SIZE + x
            p = min(planks - 1, int(x / pw))
            xp = x - p * pw
            edge = min(xp, pw - xp)
            # Dark seam at the plank joints, a light chamfer beside it.
            s = 1.0 - min(1.0, edge / 2.0)
            seam[i] = s
            g = 0.55 * grain_a[i] + 0.45 * grain_b[i]
            h = plank_tone[p] * (0.86 + 0.14 * g)
            height[i] = h * (1.0 - 0.55 * s)
            # A few knots: circular dark dips along the grain.
    for _k in range(7):
        kx = rng.uniform(8, SIZE - 8)
        ky = rng.uniform(8, SIZE - 8)
        kr = rng.uniform(2.5, 5.0)
        for yy in range(int(ky - kr * 2), int(ky + kr * 2) + 1):
            for xx in range(int(kx - kr * 2), int(kx + kr * 2) + 1):
                d = math.hypot(xx - kx, (yy - ky) * 0.55)
                if d < kr * 2:
                    i = (yy % SIZE) * SIZE + (xx % SIZE)
                    height[i] *= 1.0 - 0.28 * max(0.0, 1.0 - d / (kr * 2))
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    hn = [(h - lo) / span for h in height]
    albedo = []
    for i in range(N):
        v = 0.84 + 0.16 * hn[i]
        v *= 1.0 - 0.42 * seam[i]
        g = clamp8(v)
        albedo.append((clamp8(v * 1.02), g, clamp8(v * 0.92), 255))
    return albedo, normal_from_height(hn, 2.4)


def build_roof():
    rng = random.Random(3103)
    rows = 8
    cols = 8
    rh = SIZE / rows
    cw = SIZE / cols
    tone = [[rng.uniform(0.80, 1.0) for _ in range(cols * 2)] for _ in range(rows)]
    grain = fbm_xy(rng, [(32, 32, 1.0), (64, 64, 0.6)])
    height = [0.0] * N
    gap = [0.0] * N
    for y in range(SIZE):
        for x in range(SIZE):
            i = y * SIZE + x
            r = int(y / rh)
            ry = y - r * rh
            # Shingle rows overlap: each row's lower lip sits proud.
            # Alternate rows are offset by half a shingle.
            off = (cw * 0.5) if (r % 2) == 1 else 0.0
            xo = (x + off) % SIZE
            c = int(xo / cw)
            cx = xo - c * cw
            edge_x = min(cx, cw - cx)
            lip = ry / rh
            # Rounded shingle bottom: corners of the lip cut away.
            cut = max(0.0, 1.0 - min(1.0, edge_x / 3.0))
            lip_h = max(0.0, 1.0 - (1.0 - lip) * (1.0 + 0.9 * cut) / 0.24)
            row_seam = 1.0 - min(1.0, ry / 2.2) if ry < 2.2 else 0.0
            col_gap = 1.0 - min(1.0, edge_x / 1.6) if edge_x < 1.6 else 0.0
            base = tone[r][c]
            grain_v = 0.90 + 0.10 * grain[i]
            # Height rises across the visible face of the shingle and drops at
            # the lip and the seams.
            h = (0.35 + 0.65 * lip) * grain_v * base
            h -= 0.32 * row_seam + 0.24 * col_gap
            height[i] = h
            gap[i] = max(row_seam, col_gap)
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    hn = [(h - lo) / span for h in height]
    albedo = []
    for i in range(N):
        v = (0.80 + 0.20 * hn[i]) * (1.0 - 0.35 * gap[i])
        albedo.append((clamp8(v * 1.02), clamp8(v), clamp8(v * 0.95), 255))
    return albedo, normal_from_height(hn, 3.0)


def build_stone():
    rng = random.Random(3104)
    rows = 6
    rh = SIZE / rows
    row_edges = []
    for r in range(rows):
        x = 0.0
        edges = []
        while x < SIZE - 1:
            w = rng.uniform(34.0, 62.0)
            if x + w > SIZE - 24.0:
                w = SIZE - x
            edges.append((x, w))
            x += w
        row_edges.append(edges)
    tone = {}
    for r, edges in enumerate(row_edges):
        for k, (x0, w) in enumerate(edges):
            tone[(r, k)] = rng.uniform(0.80, 1.0)
    grain = fbm_xy(rng, [(32, 32, 1.0), (64, 64, 0.7)])
    grit = fbm_xy(rng, [(128, 128, 1.0)])
    height = [0.0] * N
    mortar = [0.0] * N
    for y in range(SIZE):
        r = int(y / rh)
        ry = y - r * rh
        for x in range(SIZE):
            i = y * SIZE + x
            k = 0
            for kk, (x0, w) in enumerate(row_edges[r]):
                if x0 <= x < x0 + w:
                    k = kk
                    break
            x0, w = row_edges[r][k]
            xp = x - x0
            edge = min(xp, w - xp, ry, rh - ry)
            m = 1.0 - min(1.0, edge / 2.6)
            mortar[i] = m
            bevel = min(1.0, edge / 5.0)
            h = tone[(r, k)] * (0.72 + 0.28 * bevel) * (0.86 + 0.10 * grain[i] + 0.04 * grit[i])
            height[i] = h * (1.0 - 0.55 * m)
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    hn = [(h - lo) / span for h in height]
    albedo = []
    for i in range(N):
        v = (0.82 + 0.18 * hn[i]) * (1.0 - 0.38 * mortar[i])
        albedo.append((clamp8(v), clamp8(v), clamp8(v * 0.97), 255))
    return albedo, normal_from_height(hn, 2.8)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    builders = [
        ("plaster", build_plaster),
        ("wood", build_wood),
        ("roof", build_roof),
        ("stone", build_stone),
    ]
    targets = []
    for name, fn in builders:
        albedo, normal = fn()
        targets.append((OUT / f"{name}.png", albedo))
        targets.append((OUT / f"{name}_n.png", normal))
    if CHECK:
        import tempfile
        bad = 0
        for path, px in targets:
            with tempfile.TemporaryDirectory() as td:
                tmp = Path(td) / path.name
                write_png(tmp, SIZE, SIZE, px, adaptive=True)
                if not path.exists() or path.read_bytes() != tmp.read_bytes():
                    print(f"DIFF {path.relative_to(GAME)}")
                    bad += 1
        print("village textures: %s" % ("ok" if bad == 0 else "FAIL (%d)" % bad))
        sys.exit(0 if bad == 0 else 1)
    for path, px in targets:
        write_png(path, SIZE, SIZE, px, adaptive=True)
        print(f"wrote {path.relative_to(GAME)}")


if __name__ == "__main__":
    main()
