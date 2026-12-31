#!/usr/bin/env python3
"""Mint the kelp-bed weed texture (T0G06T-SYN-BGNAZ).

The underwater weed bed under the standing-water sheet was a flat procedural
tint: no surface grain, so the kelp bed read as one smooth teal plate. This
generator writes one seamless 256 px GRAYSCALE kelp-frond field (mean ~0.5, so
the shader's bed palette stays the truth while the bed reads as fronds):

  kelp/weed.png  -- vertical kelp fronds with gaps, a fine grain and a soft
                    drift, all wrapping at 256 px so the shader can tile it by
                    world XZ without a seam.

The still-water shader samples it on the underwater (bed) branch, offset by the
ripple normal (refraction) and lit by animated caustics.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`.
Re-runs are idempotent; `--check` writes nothing and exits 1 if the shipped
tile differs from this generator.
"""

import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures" / "kelp"
SIZE = 256
N = SIZE * SIZE
CHECK = "--check" in sys.argv


def clamp8(v):
    return max(0, min(255, int(round(v * 255.0))))


def noise_xy(rng, cx, cy):
    """Wrapping bilinear value noise on a cx x cy lattice (seamless in both axes)."""
    grid = [[rng.random() for _ in range(cx)] for _ in range(cy)]
    out = [0.0] * N
    for y in range(SIZE):
        fy = y * cy / SIZE
        iy = int(fy)
        ty = fy - iy
        ty = ty * ty * (3.0 - 2.0 * ty)
        row0 = grid[iy % cy]
        row1 = grid[(iy + 1) % cy]
        for x in range(SIZE):
            fx = x * cx / SIZE
            ix = int(fx)
            tx = fx - ix
            tx = tx * tx * (3.0 - 2.0 * tx)
            a = row0[ix % cx]
            b = row0[(ix + 1) % cx]
            c = row1[ix % cx]
            d = row1[(ix + 1) % cx]
            top = a + (b - a) * tx
            bot = c + (d - c) * tx
            out[y * SIZE + x] = top + (bot - top) * ty
    return out


def build():
    rng = random.Random(0x4B3E1F)
    # Vertical fronds (a few columns, wobbling) and a finer grain, both seamless.
    frond = noise_xy(rng, 9, 40)
    grain = noise_xy(rng, 48, 96)
    drift = noise_xy(rng, 4, 8)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            u = x / SIZE
            i = y * SIZE + x
            # Column mask: 11 fronds across, with a soft gap between clumps.
            col = 0.5 + 0.5 * math.sin(2.0 * math.pi * 11.0 * u)
            gap = 0.30 + 0.70 * (col * col)
            v = 0.30 + 0.46 * frond[i] * gap + 0.16 * grain[i] + 0.10 * drift[i]
            g = clamp8(v)
            px.append((g, g, g, 255))
    return px


def main():
    px = build()
    path = OUT / "weed.png"
    if CHECK:
        if not path.exists():
            print("kelp textures: weed.png missing", file=sys.stderr)
            return 1
        # Rebuild and compare byte-for-byte by re-writing to a temp buffer.
        import io
        buf = io.BytesIO()

        class _P:
            def write_bytes(self, b):
                buf.write(b)

            parent = None
        # write_png wants a Path; write to a temp file instead.
        import tempfile
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            tmp = Path(tf.name)
        write_png(tmp, SIZE, SIZE, px)
        same = tmp.read_bytes() == path.read_bytes()
        tmp.unlink()
        if not same:
            print("kelp textures: weed.png differs from the generator", file=sys.stderr)
            return 1
        print("kelp textures: ok")
        return 0
    write_png(path, SIZE, SIZE, px)
    print("kelp textures: wrote %s" % path.relative_to(GAME.parent))
    return 0


if __name__ == "__main__":
    sys.exit(main())
