#!/usr/bin/env python3
"""Mint the shared stone grain pair for the marker props (albedo + normal).

The marker bodies (ancient door, moon gate, concord stone) are carved stone
meshes with one shared material (MarkerMaterial). A flat albedo made them read
as painted boxes; these two seamless 256 px tiles give the stone a grain:

  stone_grain.png    neutral albedo grain, mean ~0.93 (multiplies the albedo,
                     so the authored stone colour and the night floor stay
                     exactly as authored)
  stone_grain_n.png  tangent-space normal map from the same height field
                     (flat = 128,128,255), so the grain catches the sun

Both fields wrap at 256 px, so triplanar mapping never shows a seam. Re-runs
are idempotent (same bytes for the same seed); `--check` writes nothing and
exits 1 if a shipped tile differs from this generator.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`.
"""

import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures"
SIZE = 256
N = SIZE * SIZE
CHECK = "--check" in sys.argv
SEED = 9041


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
    # Broad mottling + fine grit + a few hairline cracks.
    broad = fbm(rng, [(4, 1.0), (8, 0.8), (16, 0.5)])
    grit = fbm(rng, [(32, 1.0), (64, 0.7), (128, 0.4)])
    height = [0.55 * broad[i] + 0.45 * grit[i] for i in range(N)]
    # Cracks: thin dark veins where the broad field crosses a threshold.
    for i in range(N):
        v = broad[i]
        vein = 1.0 - min(1.0, abs(v - 0.52) / 0.018)
        height[i] -= 0.35 * vein * vein
    # Normalise the height field to 0..1.
    lo, hi = min(height), max(height)
    span = max(1e-6, hi - lo)
    height = [(h - lo) / span for h in height]

    albedo = []
    for i in range(N):
        h = height[i]
        # Mean ~0.93: light grain, dark pores, a faint warm/cool drift.
        v = 0.86 + 0.16 * h
        warm = (broad[i] - 0.5) * 0.04
        r = clamp8(v + warm)
        g = clamp8(v)
        b = clamp8(v - warm * 0.6)
        albedo.append((r, g, b, 255))

    normal = []
    strength = 2.2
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
    return albedo, normal


def main():
    albedo, normal = build()
    targets = [
        (OUT / "stone_grain.png", albedo),
        (OUT / "stone_grain_n.png", normal),
    ]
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
        print("stone grain: %s" % ("ok" if bad == 0 else "FAIL (%d)" % bad))
        sys.exit(0 if bad == 0 else 1)
    for path, px in targets:
        write_png(path, SIZE, SIZE, px, adaptive=True)
        print(f"wrote {path.relative_to(GAME)}")


if __name__ == "__main__":
    main()
