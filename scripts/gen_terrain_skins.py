#!/usr/bin/env python3
"""Mint the five terrain skin tiles (grass, dirt, rock, sand, snow).

The shipped stand-ins were near-flat mottles: one hue per tile with a scatter
of speckles. Stretched over a 6 m tile at boot height (about 2 cm per texel)
they read as painted paper, and the shader's detail relief had almost no
luminance edge to work with. These tiles keep each slot's mean colour (so the
biome blend, fog and snow law are unchanged) and add the structure a ground
skin needs:

  grass  leaf-blade dabs in five greens + dry flecks
  dirt   pebbles with a contact shadow, dry cracks, grit
  rock   wavy strata bands, jagged fractures, lichen patches
  sand   warped ripple bands, gold/dark specks
  snow   soft blue drifts, sparkles, blue dimples

Every field and every stroke wraps at 256 px, so the tiles stay seamless.
Re-runs are idempotent (same bytes for the same seed); `--check` writes
nothing and exits 1 if a shipped tile differs from this generator.

No dependencies beyond the stdlib: the PNG writer is `gen_icons.write_png`.
"""

import math
import random
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import write_png  # noqa: E402  (one PNG writer, not two)

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures" / "terrain"
SIZE = 256
N = SIZE * SIZE
CHECK = "--check" in sys.argv


# --- tileable fields -------------------------------------------------------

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


def fbm(rng, layers):
	acc = [0.0] * N
	total = 0.0
	for cells, weight in layers:
		n = tile_noise(rng, cells)
		for i in range(N):
			acc[i] += n[i] * weight
		total += weight
	return [v / total for v in acc]


# --- pixel helpers ---------------------------------------------------------

def blend(px, x, y, rgb, alpha):
	i = (y % SIZE) * SIZE + (x % SIZE)
	r, g, b = px[i]
	px[i] = (r + (rgb[0] - r) * alpha, g + (rgb[1] - g) * alpha, b + (rgb[2] - b) * alpha)


def blob(px, cx, cy, r, rgb, alpha):
	"""A soft round dab centred at (cx, cy), wrapped at the tile edge."""
	ir = int(math.ceil(r))
	for oy in range(-ir, ir + 1):
		for ox in range(-ir, ir + 1):
			d = (ox * ox + oy * oy) / (r * r)
			if d <= 1.0:
				blend(px, int(cx) + ox, int(cy) + oy, rgb, alpha * (1.0 - d * 0.85))


def speckle(px, rng, count, colors, lo, hi):
	for _ in range(count):
		blend(px, rng.randrange(SIZE), rng.randrange(SIZE), rng.choice(colors), rng.uniform(lo, hi))


def walk(px, rng, x, y, ang, steps, rgb, alpha, wobble, step, edge_rgb=None):
	"""A wrapped random-walk stroke (cracks, fractures)."""
	for s in range(steps):
		blend(px, int(round(x)), int(round(y)), rgb, alpha)
		if edge_rgb is not None and s % 3 == 0:
			blend(px, int(round(x)) + 1, int(round(y)), edge_rgb, alpha * 0.4)
		ang += rng.uniform(-wobble, wobble)
		x += math.cos(ang) * step
		y += math.sin(ang) * step


# --- the five tiles (mean colour kept from the retired flats) --------------

def make_grass():
	rng = random.Random(1101)
	mean = (83.0, 123.0, 63.0)
	macro = fbm(rng, [(4, 1.0), (9, 0.8)])
	# Tuft clumps: a mid-scale field so the sward reads as clumped growth
	# (shaded bases between tufts, lit crowns on top) instead of one mottle.
	tuft = fbm(rng, [(13, 1.0), (27, 0.6)])
	fine = fbm(rng, [(28, 1.0), (64, 0.7)])
	px = []
	for i in range(N):
		clump = tuft[i] - 0.5
		t = 1.0 + (macro[i] - 0.5) * 0.32 + clump * 0.30 + (fine[i] - 0.5) * 0.24
		warm = (macro[i] - 0.5) * 0.5 + clump * 0.25
		px.append((mean[0] * t * (1.0 + warm * 0.5), mean[1] * t * (1.0 + warm * 0.15),
				mean[2] * t * (1.0 - warm * 0.4)))
	# Blade dabs: deep green shadows first, then sunlit tips -- stacked in
	# passes so clumps get shadowed bases and bright crowns.
	blades = [(54, 86, 42), (60, 94, 46), (68, 106, 52), (72, 114, 56), (98, 140, 68), (116, 154, 76), (138, 150, 80)]
	for _ in range(7200):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		length = rng.randint(2, 7)
		depth = int(x) % SIZE
		shade = tuft[depth + (int(y) % SIZE) * SIZE]
		col = rng.choice(blades[:4]) if shade < 0.5 else rng.choice(blades[3:])
		alpha = rng.uniform(0.35, 0.8)
		dx = math.cos(ang)
		dy = math.sin(ang)
		for s in range(length):
			blend(px, int(round(x + dx * s)), int(round(y + dy * s)), col, alpha * (1.0 - 0.12 * s))
	speckle(px, rng, 260, [(158, 160, 92), (170, 168, 108)], 0.35, 0.7)
	# Tiny seed heads and dry straw flecks catch the light at close range.
	for _ in range(180):
		blob(px, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(0.7, 1.2),
				rng.choice([(186, 178, 112), (168, 170, 104)]), 0.55)
	return px


def make_dirt():
	rng = random.Random(2202)
	mean = (112.0, 91.0, 67.0)
	mid = fbm(rng, [(4, 1.0), (10, 0.8), (26, 0.5)])
	fine = fbm(rng, [(48, 1.0), (80, 0.6)])
	px = []
	for i in range(N):
		t = 1.0 + (mid[i] - 0.5) * 0.28 + (fine[i] - 0.5) * 0.16
		px.append((mean[0] * t, mean[1] * t * 0.99, mean[2] * t * 0.97))
	for _ in range(16):
		walk(px, rng, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(0.0, math.tau),
				rng.randint(18, 52), (62, 48, 36), 0.55, 0.5, 1.0, (146, 124, 96))
	# Pebbles: a cast shadow below-right plus a lit crown, so they read as
	# small stones on the surface instead of pale dots.
	for _ in range(190):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.0, 3.8)
		tone = rng.uniform(0.80, 1.38)
		col = (min(255.0, mean[0] * tone + 10.0), min(255.0, mean[1] * tone + 8.0), min(255.0, mean[2] * tone + 6.0))
		blob(px, cx + r * 0.45, cy + r * 0.55, r * 1.15, (mean[0] * 0.5, mean[1] * 0.48, mean[2] * 0.5), 0.42)
		blob(px, cx, cy, r, col, 0.92)
		blob(px, cx - r * 0.25, cy - r * 0.25, r * 0.4, (min(255.0, col[0] + 14.0), min(255.0, col[1] + 12.0), min(255.0, col[2] + 10.0)), 0.55)
	speckle(px, rng, 1800, [(150, 130, 104), (80, 64, 48), (128, 110, 88)], 0.25, 0.55)
	return px


def make_rock():
	rng = random.Random(3303)
	mean = (121.0, 114.0, 105.0)
	body = fbm(rng, [(3, 1.0), (8, 0.9), (22, 0.6), (56, 0.35)])
	warp = fbm(rng, [(4, 1.0), (9, 0.5)])
	px = []
	for y in range(SIZE):
		for x in range(SIZE):
			i = y * SIZE + x
			band = math.sin((y * 4.0 + x * 1.0) * math.tau / SIZE + warp[i] * math.tau * 1.6)
			band2 = math.sin((y * 9.0 - x * 2.0) * math.tau / SIZE - warp[(i + 37) % N] * math.tau * 0.8)
			t = 1.0 + band * 0.115 + band2 * 0.055 + (body[i] - 0.5) * 0.26
			w = (warp[i] - 0.5) * 0.12
			px.append((mean[0] * t * (1.0 + w), mean[1] * t, mean[2] * t * (1.0 - w)))
	# Bedding fractures: long cracks with a lit edge, then short chisel
	# splits crossing them so the stone reads as blocks, not soft mottle.
	for _ in range(20):
		walk(px, rng, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(-0.5, 0.5) + math.pi * 0.5 * rng.randint(0, 1),
				rng.randint(18, 56), (58, 52, 48), 0.56, 0.55, 1.1, (164, 158, 146))
	for _ in range(34):
		walk(px, rng, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(0.0, math.tau),
				rng.randint(5, 14), (86, 80, 74), 0.5, 0.45, 1.0, (152, 146, 136))
	for _ in range(30):
		blob(px, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(2.0, 6.0),
				rng.choice([(140, 146, 122), (150, 152, 132), (128, 138, 124)]), 0.3)
	speckle(px, rng, 2200, [(160, 152, 140), (84, 78, 72), (140, 132, 120)], 0.2, 0.45)
	return px


def make_sand():
	rng = random.Random(4404)
	mean = (174.0, 156.0, 114.0)
	warp = fbm(rng, [(3, 1.0), (7, 0.5)])
	fine = fbm(rng, [(36, 1.0), (72, 0.7)])
	px = []
	for y in range(SIZE):
		for x in range(SIZE):
			i = y * SIZE + x
			ph = (x * 2.0 + y * 6.0) * math.tau / SIZE + warp[i] * math.tau * 1.8
			ripple = math.sin(ph) * 0.085 + math.sin(ph * 2.0 + 1.3) * 0.03
			t = 1.0 + ripple + (fine[i] - 0.5) * 0.18 + (warp[i] - 0.5) * 0.10
			px.append((mean[0] * t, mean[1] * t, mean[2] * t * 0.98))
	speckle(px, rng, 1200, [(196, 178, 134), (146, 128, 92), (204, 190, 150), (128, 112, 82)], 0.25, 0.55)
	return px


def make_snow():
	rng = random.Random(5505)
	mean = (227.0, 232.0, 237.0)
	drift = fbm(rng, [(4, 1.0), (11, 0.8), (30, 0.55)])
	fine = fbm(rng, [(64, 1.0)])
	px = []
	for i in range(N):
		d = (drift[i] - 0.5) * 2.0
		t = 1.0 + d * 0.055 + (fine[i] - 0.5) * 0.05
		sh = max(0.0, -d)
		px.append((mean[0] * t - sh * 20.0, mean[1] * t - sh * 10.0, mean[2] * t + sh * 4.0))
	speckle(px, rng, 420, [(255, 255, 255)], 0.5, 0.9)
	speckle(px, rng, 260, [(176, 196, 226)], 0.15, 0.35)
	return px


TILES = {
	"grass": make_grass,
	"dirt": make_dirt,
	"rock": make_rock,
	"sand": make_sand,
	"snow": make_snow,
}


def rgba(px):
	out = []
	for r, g, b in px:
		out.append((max(0, min(255, int(r + 0.5))), max(0, min(255, int(g + 0.5))),
				max(0, min(255, int(b + 0.5))), 255))
	return out


def main() -> int:
	drift = []
	for name, fn in TILES.items():
		path = OUT / (name + ".png")
		with tempfile.TemporaryDirectory() as td:
			tmp = Path(td) / (name + ".png")
			write_png(tmp, SIZE, SIZE, rgba(fn()))
			data = tmp.read_bytes()
		if CHECK:
			if not path.exists() or path.read_bytes() != data:
				drift.append(name)
			continue
		path.parent.mkdir(parents=True, exist_ok=True)
		path.write_bytes(data)
		print("wrote %s (%d bytes)" % (path.relative_to(GAME.parent), len(data)))
	if CHECK:
		if drift:
			print("terrain skins drifted from the generator: %s" % ", ".join(drift))
			return 1
		print("terrain skins match the generator")
	return 0


if __name__ == "__main__":
	sys.exit(main())
