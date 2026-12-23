#!/usr/bin/env python3
"""Mint the seven terrain skin tiles and their normal maps.

Slots (AAA terrain skin pass, labs/prd-terrain-aaa.md sec 3.2):
  grass   leaf blades, clumped sward, dry flecks (mean green kept)
  dirt    packed earth, cracks, pebbles with contact shadows
  rock    wavy strata bands, jagged fractures, lichen patches
  sand    warped ripple bands, gold/dark specks
  litter  forest floor: needles, leaf dabs, moss patches
  scree   gravel and small stones with shadowed bases and lit crowns
  snow    wind-drift ridges, cool blue hollows, ice glints and dimples

Every albedo tile is 512 px RGBA: RGB is the colour (each tile keeps its
shipped mean so the fog, palette and skin blend stay close; snow carries a
darker, cooler albedo around 0.76-0.87 so sunlit fields shade into blue
hollows instead of clipping to flat white), alpha is the
layer's height map 0..1 for height-aware blending in terrain_splat.
Each tile also mints `<slot>_n.png`: a tangent-space normal map derived
from that height field (wrapping Sobel), for the HIGH-tier layer normals.
The normal map is opaque RGB (no alpha channel): alpha is unused there
(T061 dropped it to save pack size), so the generator writes RGB and the
drift gate compares exact bytes again.

Every field and stroke wraps at SIZE, so the tiles stay seamless. Runs
are idempotent (same bytes for the same seed); `--check` writes nothing
and exits 1 if any shipped tile differs from this generator.

No dependencies beyond the stdlib: the PNG writers reuse `gen_icons`'
filter picker and chunk writer.
"""

import math
import random
import struct
import sys
import tempfile
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_icons import _filter_row, png_chunk, write_png  # noqa: E402

GAME = Path(__file__).resolve().parent.parent / "game"
OUT = GAME / "data" / "textures" / "terrain"
SIZE = 512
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


def hblob(hgt, cx, cy, r, value, alpha):
	"""Lift/dip the height field with the same wrapped dab footprint."""
	ir = int(math.ceil(r))
	for oy in range(-ir, ir + 1):
		for ox in range(-ir, ir + 1):
			d = (ox * ox + oy * oy) / (r * r)
			if d <= 1.0:
				i = ((int(cy) + oy) % SIZE) * SIZE + ((int(cx) + ox) % SIZE)
				a = alpha * (1.0 - d * 0.85)
				hgt[i] = hgt[i] + (value - hgt[i]) * a


def hwalk(hgt, rng, x, y, ang, steps, value, alpha, wobble, step):
	for s in range(steps):
		i = (int(round(y)) % SIZE) * SIZE + (int(round(x)) % SIZE)
		hgt[i] = hgt[i] + (value - hgt[i]) * alpha
		ang += rng.uniform(-wobble, wobble)
		x += math.cos(ang) * step
		y += math.sin(ang) * step


def normals_from_height(hgt, strength):
	"""Tangent-space normal map (OpenGL +Y up, wrapping Sobel)."""
	out = [0.0] * (N * 3)
	for y in range(SIZE):
		ym = ((y - 1) % SIZE) * SIZE
		y0 = y * SIZE
		yp = ((y + 1) % SIZE) * SIZE
		for x in range(SIZE):
			xm = (x - 1) % SIZE
			xp = (x + 1) % SIZE
			dx = (hgt[y0 + xp] - hgt[y0 + xm]) * 2.0 \
				+ (hgt[ym + xp] - hgt[ym + xm]) + (hgt[yp + xp] - hgt[yp + xm])
			dy = (hgt[yp + x] - hgt[ym + x]) * 2.0 \
				+ (hgt[yp + xm] - hgt[ym + xm]) + (hgt[yp + xp] - hgt[ym + xp])
			nx = -dx * strength
			ny = dy * strength
			nz = 1.0
			inv = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
			i3 = (y0 + x) * 3
			out[i3] = (nx * inv * 0.5 + 0.5) * 255.0
			out[i3 + 1] = (ny * inv * 0.5 + 0.5) * 255.0
			out[i3 + 2] = (nz * inv * 0.5 + 0.5) * 255.0
	return out


# --- the seven tiles --------------------------------------------------------

def make_grass():
	rng = random.Random(1101)
	# MEADOW RETUNE (top-10 win 2): the neon-lime meadow read as a saturated
	# sheet of bright speckles that repeated every 6 m. The albedo now sits on
	# a sage / olive mean (the green mean stays inside the tile gate), the large
	# drift fields carry the colour (cells enlarged, micro contrast cut), and
	# the blade / speckle / dab strokes are fewer and softer so the tile has no
	# high-contrast signature to repeat.
	mean = (106.0, 121.0, 88.0)
	# Large slow fields: zone ~ half the tile, macro ~ third, tuft ~ sixth.
	zone = fbm(rng, [(2, 1.0), (4, 0.45)])
	macro = fbm(rng, [(3, 1.0), (6, 0.65)])
	tuft = fbm(rng, [(9, 1.0), (19, 0.55)])
	fine = fbm(rng, [(22, 1.0), (48, 0.5)])
	px = []
	hgt = []
	for i in range(N):
		z = zone[i] - 0.5
		clump = tuft[i] - 0.5
		t = 1.0 + z * 0.20 + (macro[i] - 0.5) * 0.26 + clump * 0.16 + (fine[i] - 0.5) * 0.08
		warm = z * 0.9 + (macro[i] - 0.5) * 0.5 + clump * 0.12
		# Dry straw patches on the warm side, deeper sage on the cool side.
		dry = max(0.0, warm - 0.20) * 1.35
		lush = max(0.0, -warm - 0.12) * 0.9
		px.append((mean[0] * t * (1.0 + warm * 0.42) + dry * 22.0 - lush * 10.0,
				mean[1] * t * (1.0 + warm * 0.12) + dry * 5.0 + lush * 5.0,
				mean[2] * t * (1.0 - warm * 0.34) - dry * 8.0 + lush * 4.0))
		hgt.append(max(0.0, min(1.0, 0.36 + clump * 0.34 + (fine[i] - 0.5) * 0.20 + (macro[i] - 0.5) * 0.16 + z * 0.20)))
	blades = [(78, 100, 64), (86, 106, 70), (96, 114, 76), (104, 120, 82), (114, 128, 90), (124, 134, 96), (142, 140, 100)]
	straw = [(146, 138, 96), (154, 146, 104), (136, 132, 92)]
	deep = [(66, 88, 58), (72, 96, 62), (80, 102, 66)]
	for _ in range(6500):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		length = rng.randint(3, 9)
		bi = (int(x) % SIZE) + (int(y) % SIZE) * SIZE
		shade = tuft[bi]
		zi = zone[bi]
		if zi > 0.58 and rng.random() < 0.5:
			col = rng.choice(straw)
		elif zi < 0.42 and rng.random() < 0.45:
			col = rng.choice(deep)
		else:
			col = rng.choice(blades[:4]) if shade < 0.5 else rng.choice(blades[3:])
		alpha = rng.uniform(0.16, 0.40)
		dx = math.cos(ang)
		dy = math.sin(ang)
		lift = 0.22 + 0.30 * shade
		for s in range(length):
			bx = int(round(x + dx * s))
			by = int(round(y + dy * s))
			blend(px, bx, by, col, alpha * (1.0 - 0.09 * s))
			i = (by % SIZE) * SIZE + (bx % SIZE)
			hgt[i] = max(0.0, min(1.0, hgt[i] + lift * 0.06 * (1.0 - 0.08 * s)))
	speckle(px, rng, 220, [(146, 150, 110), (156, 152, 112)], 0.16, 0.34)
	for _ in range(160):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.6, 3.2)
		blob(px, cx, cy, r, rng.choice([(160, 154, 114), (152, 152, 112)]), 0.34)
		hblob(hgt, cx, cy, r, 0.80, 0.30)
	# Clover / seed-head dabs: soft cool-green spots that break the blade carpet.
	for _ in range(420):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.8, 4.0)
		blob(px, cx, cy, r, rng.choice([(86, 112, 72), (80, 106, 68), (96, 118, 78)]), 0.24)
		hblob(hgt, cx, cy, r, 0.78, 0.22)
	return px, hgt


def make_dirt():
	rng = random.Random(2202)
	mean = (112.0, 91.0, 67.0)
	zone = fbm(rng, [(2, 1.0), (6, 0.6)])
	mid = fbm(rng, [(4, 1.0), (10, 0.8), (26, 0.5)])
	fine = fbm(rng, [(48, 1.0), (80, 0.6)])
	px = []
	hgt = []
	for i in range(N):
		z = zone[i] - 0.5
		damp = max(0.0, -z) * 1.6
		dust = max(0.0, z) * 1.4
		t = 1.0 + z * 0.20 + (mid[i] - 0.5) * 0.28 + (fine[i] - 0.5) * 0.16
		px.append((mean[0] * t * (1.0 - damp * 0.10) + dust * 10.0,
				mean[1] * t * (0.99 - damp * 0.08) + dust * 8.0,
				mean[2] * t * (0.97 - damp * 0.04) + dust * 6.0))
		hgt.append(max(0.0, min(1.0, 0.42 + z * 0.14 + (mid[i] - 0.5) * 0.4 + (fine[i] - 0.5) * 0.3)))
	for _ in range(40):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		steps = rng.randint(30, 96)
		walk(px, rng, x, y, ang, steps, (62, 48, 36), 0.55, 0.5, 1.4, (146, 124, 96))
		hwalk(hgt, rng, x, y, ang, steps, 0.08, 0.7, 0.5, 1.4)
	for _ in range(760):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.6, 7.0)
		tone = rng.uniform(0.80, 1.38)
		col = (min(255.0, mean[0] * tone + 10.0), min(255.0, mean[1] * tone + 8.0), min(255.0, mean[2] * tone + 6.0))
		blob(px, cx + r * 0.45, cy + r * 0.55, r * 1.15, (mean[0] * 0.5, mean[1] * 0.48, mean[2] * 0.5), 0.42)
		hblob(hgt, cx + r * 0.45, cy + r * 0.55, r * 1.15, 0.22, 0.35)
		blob(px, cx, cy, r, col, 0.92)
		hblob(hgt, cx, cy, r, 0.9, 0.88)
		blob(px, cx - r * 0.25, cy - r * 0.25, r * 0.4, (min(255.0, col[0] + 14.0), min(255.0, col[1] + 12.0), min(255.0, col[2] + 10.0)), 0.55)
	# Hairline cracks and soft dust drifts over the packed earth.
	for _ in range(26):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		steps = rng.randint(18, 54)
		walk(px, rng, x, y, ang, steps, (74, 60, 46), 0.38, 0.6, 1.1)
	for _ in range(90):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(8.0, 20.0)
		blob(px, cx, cy, r, (150, 130, 102), 0.16)
		hblob(hgt, cx, cy, r, 0.56, 0.22)
	speckle(px, rng, 7000, [(150, 130, 104), (80, 64, 48), (128, 110, 88)], 0.25, 0.55)
	return px, hgt


def make_rock():
	rng = random.Random(3303)
	mean = (121.0, 114.0, 105.0)
	zone = fbm(rng, [(2, 1.0), (5, 0.6)])
	body = fbm(rng, [(3, 1.0), (8, 0.9), (22, 0.6), (56, 0.35)])
	warp = fbm(rng, [(4, 1.0), (9, 0.5)])
	px = []
	hgt = []
	for y in range(SIZE):
		for x in range(SIZE):
			i = y * SIZE + x
			z = zone[i] - 0.5
			band = math.sin((y * 4.0 + x * 1.0) * math.tau / SIZE + warp[i] * math.tau * 1.6)
			band2 = math.sin((y * 9.0 - x * 2.0) * math.tau / SIZE - warp[(i + 37) % N] * math.tau * 0.8)
			band3 = math.sin((y * 6.0 + x * 3.0) * math.tau / SIZE + warp[(i + 91) % N] * math.tau * 1.2)
			t = 1.0 + band * 0.115 + band2 * 0.055 + band3 * 0.04 + (body[i] - 0.5) * 0.26 + z * 0.10
			w = (warp[i] - 0.5) * 0.12 + z * 0.10
			# Warm iron-stained strata against cool slate regions (zone drift).
			px.append((mean[0] * t * (1.0 + w + z * 0.07), mean[1] * t * (1.0 + z * 0.01), mean[2] * t * (1.0 - w - z * 0.07)))
			hgt.append(max(0.0, min(1.0, 0.46 + band * 0.22 + band2 * 0.10 + band3 * 0.06 + (body[i] - 0.5) * 0.42 + z * 0.10)))
	for _ in range(48):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(-0.5, 0.5) + math.pi * 0.5 * rng.randint(0, 1)
		steps = rng.randint(30, 100)
		walk(px, rng, x, y, ang, steps, (58, 52, 48), 0.56, 0.55, 1.5, (164, 158, 146))
		hwalk(hgt, rng, x, y, ang, steps, 0.08, 0.7, 0.55, 1.5)
	for _ in range(90):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		steps = rng.randint(7, 22)
		walk(px, rng, x, y, ang, steps, (86, 80, 74), 0.5, 0.45, 1.3, (152, 146, 136))
		hwalk(hgt, rng, x, y, ang, steps, 0.12, 0.6, 0.45, 1.3)
	for _ in range(110):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(3.0, 12.0)
		blob(px, cx, cy, r, rng.choice([(140, 146, 122), (150, 152, 132), (128, 138, 124)]), 0.3)
		hblob(hgt, cx, cy, r, 0.72, 0.35)
	# Pale crust flecks between the lichen patches.
	for _ in range(150):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(2.0, 7.0)
		blob(px, cx, cy, r, rng.choice([(158, 162, 136), (170, 166, 140), (112, 130, 112)]), 0.26)
	speckle(px, rng, 8000, [(160, 152, 140), (84, 78, 72), (140, 132, 120)], 0.2, 0.45)
	return px, hgt


def make_sand():
	rng = random.Random(4404)
	mean = (174.0, 156.0, 114.0)
	zone = fbm(rng, [(2, 1.0), (5, 0.6)])
	warp = fbm(rng, [(3, 1.0), (7, 0.5)])
	fine = fbm(rng, [(36, 1.0), (72, 0.7)])
	px = []
	hgt = []
	for y in range(SIZE):
		for x in range(SIZE):
			i = y * SIZE + x
			z = zone[i] - 0.5
			ph = (x * 2.0 + y * 6.0) * math.tau / SIZE + warp[i] * math.tau * 1.8
			ripple = math.sin(ph) * 0.085 + math.sin(ph * 2.0 + 1.3) * 0.03
			# A faint cross wind-ripple breaks the single directional pattern.
			cross = math.sin((x * 5.0 - y * 2.0) * math.tau / SIZE + warp[i] * math.tau * 1.1 + 2.1) * 0.035
			t = 1.0 + z * 0.12 + ripple + cross + (fine[i] - 0.5) * 0.18 + (warp[i] - 0.5) * 0.10
			px.append((mean[0] * t * (1.0 + z * 0.05), mean[1] * t, mean[2] * t * (0.98 - z * 0.05)))
			hgt.append(max(0.0, min(1.0, 0.5 + z * 0.14 + math.sin(ph) * 0.28 + math.sin(ph * 2.0 + 1.3) * 0.08 + cross * 0.9 + (fine[i] - 0.5) * 0.24)))
	speckle(px, rng, 4500, [(196, 178, 134), (146, 128, 92), (204, 190, 150), (128, 112, 82)], 0.25, 0.55)
	for _ in range(160):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.2, 2.8)
		hblob(hgt, cx, cy, r, 0.85, 0.5)
	# Dark garnet and pale quartz grains scattered across the dune sand.
	for _ in range(220):
		blob(px, rng.uniform(0.0, SIZE), rng.uniform(0.0, SIZE), rng.uniform(1.2, 2.6),
			rng.choice([(118, 92, 64), (214, 198, 154), (96, 84, 70)]), 0.5)
	return px, hgt


def make_litter():
	"""Forest floor: needle drifts, fallen leaf dabs, moss patches."""
	rng = random.Random(6606)
	mean = (84.0, 72.0, 48.0)
	zone = fbm(rng, [(2, 1.0), (6, 0.55)])
	macro = fbm(rng, [(4, 1.0), (10, 0.8)])
	moss = fbm(rng, [(7, 1.0), (17, 0.6)])
	fine = fbm(rng, [(36, 1.0), (72, 0.6)])
	px = []
	hgt = []
	for i in range(N):
		z = zone[i] - 0.5
		mo = max(0.0, moss[i] - 0.52 + z * 0.25) * 2.6
		t = 1.0 + z * 0.22 + (macro[i] - 0.5) * 0.34 + (fine[i] - 0.5) * 0.22
		r = mean[0] * t * (1.0 - mo * 0.22) + mo * 14.0
		g = mean[1] * t * (1.0 + mo * 0.55) + mo * 24.0
		b = mean[2] * t * (1.0 - mo * 0.30) + mo * 6.0
		px.append((r, g, b))
		hgt.append(max(0.0, min(1.0, 0.36 + (macro[i] - 0.5) * 0.3 + (fine[i] - 0.5) * 0.26 + mo * 0.22)))
	# Needle drifts: short straight strokes in duff browns.
	needles = [(46, 36, 22), (62, 46, 26), (78, 56, 30), (98, 72, 38), (56, 50, 28)]
	for _ in range(5200):
		x = rng.uniform(0.0, SIZE)
		y = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		length = rng.randint(6, 16)
		col = rng.choice(needles)
		alpha = rng.uniform(0.4, 0.85)
		dx = math.cos(ang)
		dy = math.sin(ang)
		for s in range(length):
			bx = int(round(x + dx * s))
			by = int(round(y + dy * s))
			blend(px, bx, by, col, alpha * (1.0 - 0.04 * s))
			i = (by % SIZE) * SIZE + (bx % SIZE)
			hgt[i] = min(1.0, hgt[i] + 0.05)
	# Fallen leaves: a stem spine plus a rounded blade in autumn tones.
	leaves = [(128, 74, 32), (150, 96, 36), (112, 60, 30), (142, 110, 44), (96, 82, 34)]
	for _ in range(900):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		ang = rng.uniform(0.0, math.tau)
		length = rng.uniform(4.0, 9.0)
		width = rng.uniform(1.6, 3.4)
		col = rng.choice(leaves)
		dx = math.cos(ang)
		dy = math.sin(ang)
		steps = int(length * 2.0) + 1
		for s in range(steps):
			f = s / max(1, steps - 1)
			w = width * math.sin(f * math.pi) ** 0.7
			ox = cx + dx * (f * length * 2.0)
			oy = cy + dy * (f * length * 2.0)
			for k in range(-int(w), int(w) + 1):
				bx = int(round(ox - dy * k))
				by = int(round(oy + dx * k))
				blend(px, bx, by, col, 0.72 * (1.0 - 0.4 * abs(k) / max(w, 1.0)))
				i = (by % SIZE) * SIZE + (bx % SIZE)
				hgt[i] = min(1.0, hgt[i] + 0.09)
	# Moss tufts and twig flecks.
	for _ in range(460):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(2.0, 6.0)
		blob(px, cx, cy, r, rng.choice([(66, 96, 40), (78, 108, 46), (56, 84, 36)]), 0.45)
		hblob(hgt, cx, cy, r, 0.82, 0.5)
	# Twigs and small cones: dark flecks with a lit edge for close-up read.
	for _ in range(260):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.6, 3.6)
		blob(px, cx + 1.0, cy + 1.0, r, (40, 30, 20), 0.5)
		blob(px, cx, cy, r * 0.8, rng.choice([(96, 70, 40), (70, 54, 34), (120, 94, 52)]), 0.72)
		hblob(hgt, cx, cy, r, 0.88, 0.6)
	speckle(px, rng, 3600, [(160, 130, 70), (44, 34, 22), (110, 92, 52)], 0.2, 0.5)
	return px, hgt


def make_scree():
	"""Gravel apron: many small stones, shadowed bases, lit crowns, grit."""
	rng = random.Random(7707)
	mean = (138.0, 132.0, 120.0)
	zone = fbm(rng, [(2, 1.0), (6, 0.6)])
	mid = fbm(rng, [(5, 1.0), (14, 0.8), (34, 0.5)])
	fine = fbm(rng, [(60, 1.0), (96, 0.6)])
	px = []
	hgt = []
	for i in range(N):
		z = zone[i] - 0.5
		t = 1.0 + z * 0.16 + (mid[i] - 0.5) * 0.26 + (fine[i] - 0.5) * 0.22
		px.append((mean[0] * t * (1.0 + z * 0.04), mean[1] * t * 0.99, mean[2] * t * (0.97 - z * 0.04)))
		hgt.append(max(0.0, min(1.0, 0.30 + z * 0.10 + (mid[i] - 0.5) * 0.35 + (fine[i] - 0.5) * 0.3)))
	for _ in range(1100):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(1.8, 7.5)
		tone = rng.uniform(0.66, 1.38)
		warm = rng.uniform(-0.10, 0.12) + (zone[(int(cx) % SIZE) + (int(cy) % SIZE) * SIZE] - 0.5) * 0.10
		col = (min(255.0, mean[0] * tone * (1.0 + warm) + 6.0),
			min(255.0, mean[1] * tone + 4.0),
			min(255.0, mean[2] * tone * (1.0 - warm) + 2.0))
		blob(px, cx + r * 0.42, cy + r * 0.5, r * 1.2, (mean[0] * 0.42, mean[1] * 0.42, mean[2] * 0.44), 0.5)
		hblob(hgt, cx + r * 0.42, cy + r * 0.5, r * 1.2, 0.14, 0.4)
		blob(px, cx, cy, r, col, 0.92)
		hblob(hgt, cx, cy, r, 0.88, 0.9)
		blob(px, cx - r * 0.28, cy - r * 0.28, r * 0.42,
			(min(255.0, col[0] + 18.0), min(255.0, col[1] + 16.0), min(255.0, col[2] + 14.0)), 0.55)
	speckle(px, rng, 9000, [(178, 170, 154), (82, 78, 72), (150, 142, 130), (108, 102, 94)], 0.2, 0.5)
	return px, hgt


def make_snow():
	"""Snowfield: soft wind-packed drifts over broad, cool-shadowed hollows.

	The tile is built from low-frequency fields and multi-texel dabs only. A
	first pass used single-pixel blue speckles and fine grain; up close that
	read as blue-white confetti instead of snow. The shader layers the slow
	drift field over this tile, so the tile itself stays calm and smooth.
	"""
	rng = random.Random(5505)
	# Shaded snow albedo (NOT paper white): the shader multiplies by the biome
	# tint, macro tone and sun, so a 0.9+ tile clipped every ridge to one sheet.
	mean = (196.0, 207.0, 222.0)
	# A very slow 2-cell swell breaks the tile's repetition while staying
	# smooth (no high-frequency speckle: the whiteout lesson).
	zone = fbm(rng, [(2, 1.0), (5, 0.5)])
	drift = fbm(rng, [(3, 1.0), (7, 0.75), (15, 0.45)])
	ripple = fbm(rng, [(10, 1.0), (22, 0.5)])
	fine = fbm(rng, [(36, 1.0)])
	px = []
	hgt = []
	for i in range(N):
		z = zone[i] - 0.5
		d = (drift[i] - 0.5) * 2.0
		r = (ripple[i] - 0.5) * 2.0
		# Wind-scoured troughs (cool blue) against wind-packed crests (warm).
		hollow = max(0.0, -d * 0.75 - r * 0.40)
		crest = max(0.0, d * 0.65 + r * 0.30)
		t = 1.0 + z * 0.020 + d * 0.060 + r * 0.032 + (fine[i] - 0.5) * 0.010
		rr = mean[0] * t + crest * 7.0 - hollow * 20.0 + z * 4.0
		gg = mean[1] * t + crest * 5.5 - hollow * 13.0 + z * 3.0
		bb = mean[2] * t + crest * 2.0 + hollow * 1.0 + z * 1.0
		px.append((rr, gg, bb))
		hgt.append(max(0.0, min(1.0, 0.48 + z * 0.10 + d * 0.30 + r * 0.16 + (fine[i] - 0.5) * 0.020)))
	# Broad soft dimples and crest lifts (5..15 px, never single-pixel): the
	# shader reads drift relief from the height plus its own slow field.
	for _ in range(90):
		cx = rng.uniform(0.0, SIZE)
		cy = rng.uniform(0.0, SIZE)
		r = rng.uniform(5.0, 15.0)
		blob(px, cx, cy, r, (176, 194, 218), 0.12)
		blob(px, cx - r * 0.3, cy - r * 0.3, r * 0.6, (226, 231, 239), 0.10)
		hblob(hgt, cx, cy, r, 0.14, 0.30)
	return px, hgt


# Normal-map strength per slot (height units to slope gain).
TILES = {
	"grass": (make_grass, 3.2),
	"dirt": (make_dirt, 4.0),
	"rock": (make_rock, 6.5),
	"sand": (make_sand, 3.2),
	"litter": (make_litter, 4.2),
	"scree": (make_scree, 8.0),
	"snow": (make_snow, 2.2),
}


def encode_rgba(px, hgt):
	"""Pack colour + height into the 4-tuple list write_png expects."""
	out = []
	for i in range(N):
		r, g, b = px[i]
		out.append((max(0, min(255, int(r + 0.5))), max(0, min(255, int(g + 0.5))),
				max(0, min(255, int(b + 0.5))), max(0, min(255, int(hgt[i] * 255.0 + 0.5)))))
	return out


def encode_normal(nrm):
	"""Normal map pixels as RGB triples (opaque: no alpha channel)."""
	out = [(0, 0, 0)] * N
	for i in range(N):
		i3 = i * 3
		out[i] = (max(0, min(255, int(nrm[i3] + 0.5))), max(0, min(255, int(nrm[i3 + 1] + 0.5))),
				max(0, min(255, int(nrm[i3 + 2] + 0.5))))
	return out


def write_png_rgb(path: Path, w: int, h: int, px: list) -> None:
	"""Write an 8-bit RGB PNG with the adaptive scanline filter.

	Same filter picker and zlib level as `gen_icons.write_png`, at 3 bytes
	per pixel (bpp 3), IHDR colour type 2. Normal maps are fully opaque, so
	they carry no alpha channel (T061 dropped it: -381 KB pck, lossless).
	"""
	raw = bytearray()
	prev = bytes(w * 3)
	for y in range(h):
		cur = b"".join(bytes(px[y * w + x]) for x in range(w))
		raw += _filter_row(cur, prev, 3)
		prev = cur
	ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
	path.parent.mkdir(parents=True, exist_ok=True)
	path.write_bytes(
		b"\x89PNG\r\n\x1a\n"
		+ png_chunk(b"IHDR", ihdr)
		+ png_chunk(b"IDAT", zlib.compress(bytes(raw), 9))
		+ png_chunk(b"IEND", b"")
	)


def mint(fn, strength):
	px, hgt = fn()
	albedo = encode_rgba(px, hgt)
	normal = encode_normal(normals_from_height(hgt, strength))
	return albedo, normal


def write_tile_bytes(albedo, normal):
	out = {}
	with tempfile.TemporaryDirectory() as td:
		tmp = Path(td) / "tile.png"
		write_png(tmp, SIZE, SIZE, albedo, adaptive=True)
		out[".png"] = tmp.read_bytes()
		tmp_n = Path(td) / "tile_n.png"
		write_png_rgb(tmp_n, SIZE, SIZE, normal)
		out["_n.png"] = tmp_n.read_bytes()
	return out


def main() -> int:
	drift = []
	for name, (fn, strength) in TILES.items():
		albedo, normal = mint(fn, strength)
		blobs = write_tile_bytes(albedo, normal)
		for suffix, data in blobs.items():
			path = OUT / (name + suffix)
			if CHECK:
				if not path.exists() or path.read_bytes() != data:
					drift.append(name + suffix)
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
