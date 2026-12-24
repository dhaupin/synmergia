#!/usr/bin/env python3
"""Mint the near-field terrain detail normal map (detail_n.png).

The terrain skin shader already bumps the ground normal from the blended
albedo's own gradient, but that bump only follows colour: a pebble and a
painted pebble shade the same. This tile is a real tangent-space normal map
of fine ground relief -- scattered pebbles, grit and faint strata ripples --
sampled triplanar-free on the ground plane at a ~2 m tile and faded out with
distance, so the near field catches light on every stone.

  detail_n.png   seamless 256 px tangent-space normal map, flat = (128,128,255)

The height field wraps at 256 px, so the tile never shows a seam. Re-runs are
idempotent (same bytes for the same seed); `--check` writes nothing and exits
1 if the shipped tile differs from this generator.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`.
"""

import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures" / "terrain"
SIZE = 256
N = SIZE * SIZE
CHECK = "--check" in sys.argv
SEED = 9053


def tile_noise(rng, cells):
    """Value noise on a `cells` lattice that wraps at SIZE (seamless)."""
    grid = [[rng.random() for _ in range(cells)] for _ in range(cells)]
    out = [0.0] * N
    for y in range(SIZE):
        fy = y * cells / SIZE
        iy = int(fy)
        ty = fy - iy
        ty = ty * ty * (3.0 - 2.0 * ty)
        row0 = grid[iy % cells]
        row1 = grid[(iy + 1) % cells]
        base = y * SIZE
        for x in range(SIZE):
            fx = x * cells / SIZE
            ix = int(fx)
            tx = fx - ix
            tx = tx * tx * (3.0 - 2.0 * tx)
            x0 = ix % cells
            x1 = (ix + 1) % cells
            a = row0[x0] + (row0[x1] - row0[x0]) * tx
            b = row1[x0] + (row1[x1] - row1[x0]) * tx
            out[base + x] = a + (b - a) * ty
    return out


def fbm(rng, octaves):
    """Sum of wrapping value-noise octaves, normalised to 0..1."""
    acc = [0.0] * N
    amp = 1.0
    total = 0.0
    for cells, weight in octaves:
        layer = tile_noise(rng, cells)
        for i in range(N):
            acc[i] += layer[i] * amp * weight
        total += amp * weight
        amp *= 0.55
    return [v / total for v in acc]


def clamp8(v):
    return max(0, min(255, int(round(v * 255.0))))


def build():
    rng = random.Random(SEED)
    # Grit: fine high-frequency grain.
    grit = fbm(rng, [(32, 1.0), (64, 0.8), (128, 0.5)])
    # Strata ripples: a warped directional wave, low amplitude.
    warp = fbm(rng, [(4, 1.0), (8, 0.6)])
    ripples = [0.0] * N
    for y in range(SIZE):
        for x in range(SIZE):
            i = y * SIZE + x
            phase = (x * 0.9 + y * 0.35) * (2.0 * math.pi / 26.0) + warp[i] * 5.0
            ripples[i] = 0.5 + 0.5 * math.sin(phase)
    height = [0.55 * grit[i] + 0.18 * ripples[i] for i in range(N)]

    # Pebbles: rounded bumps scattered on the torus, each with a soft rim.
    pebbles = 110
    for _ in range(pebbles):
        cx = rng.uniform(0.0, SIZE)
        cy = rng.uniform(0.0, SIZE)
        rx = rng.uniform(2.2, 6.0)
        ry = rx * rng.uniform(0.65, 1.0)
        amp = rng.uniform(0.35, 0.95)
        x0 = int(cx - rx - 1)
        x1 = int(cx + rx + 2)
        y0 = int(cy - ry - 1)
        y1 = int(cy + ry + 2)
        for py in range(y0, y1):
            for px in range(x0, x1):
                dx = (px + 0.5 - cx) / rx
                dy = (py + 0.5 - cy) / ry
                d2 = dx * dx + dy * dy
                if d2 >= 1.0:
                    continue
                # Smooth dome with a slightly flattened top.
                dome = math.sqrt(1.0 - d2)
                idx = (py % SIZE) * SIZE + (px % SIZE)
                height[idx] += amp * dome * dome

    # Normalise the height field to 0..1.
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    height = [(h - lo) / span for h in height]

    normal = []
    strength = 3.2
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


def main():
    normal = build()
    path = OUT / "detail_n.png"
    if CHECK:
        import tempfile
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td) / path.name
            write_png(tmp, SIZE, SIZE, normal, adaptive=True)
            same = path.exists() and path.read_bytes() == tmp.read_bytes()
        print("terrain detail: %s" % ("ok" if same else "DIFF data/textures/terrain/detail_n.png"))
        sys.exit(0 if same else 1)
    write_png(path, SIZE, SIZE, normal, adaptive=True)
    print(f"wrote {path.relative_to(GAME)}")


if __name__ == "__main__":
    main()
