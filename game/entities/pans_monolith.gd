## PansMonolith -- the Sun Pans waypoint's own installation (the flats'
## answer to the Capitol monolith: the far country's marker). The
## gateway pin (data/gateways/waypoint_sun_pans.tres) registers the
## walk-up law; this builder stands the ART the pin points at:
##
##   - placement rides `TerrainGen.sun_pans_dir()` (the atoll's own
##     bearing on its outer bank), lifted by the SAME frame every
##     authored install rides (planet_radius + tile lift +
##     walk_surface_h);
##   - the obelisk is plain authored boxes/prisms/frustums in a SUNBAKED
##     palette (pale sandstone + scorched bronze), the desert's
##     honest dialect;
##   - two mooring posts on the seaward flank mark the berth the
##     Pans Runner ties off at;
##   - the whole structure carries the one-law collider belt.
##
## RefCounted builder (static build()), no autoload, no class_name --
## the capitol build dialect (entities/capitol_monolith.gd).
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const PropCollider = preload("res://entities/prop_collider.gd")

# The moor beat: the berthing flank sits a step seaward of the
# obelisk's bank (small rotations around the south axis read the
# same tangent dialect the capitol pier steps use).
const PAN_MOOR_STEP: float = 0.004

# The tapered shaft envelope: base sits in the pedestal, crown meets
# the bronze capstone. One owner for the taper so bands, glyphs and the
# collider all read the same silhouette.
const SHAFT_BASE_Y: float = 1.35
const SHAFT_TOP_Y: float = 14.9
const SHAFT_BASE_W: float = 2.6
const SHAFT_TOP_W: float = 1.6


static func build(parent: Node3D, planet_radius: float, surface_lift: float,
		walk_surface_h: Callable) -> Node3D:
	var pans := Node3D.new()
	pans.name = "PansMonolith"
	parent.add_child(pans)

	# THE OUTER BANK: the atoll's bearing itself (the beach ring band).
	var dir: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var lift: float = surface_lift + float(walk_surface_h.call(dir))
	pans.position = dir * (planet_radius + lift)
	# The celestial frame: up = radial; the tangent frame is styled
	# north-west so the obelisk faces the approach sea (the bearing a
	# run from the capitol pier arrives on).
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	var up: Vector3 = dir
	var zref: Vector3 = east.cross(up).normalized()
	pans.basis = Basis(east, up, zref)

	## THE PLINTH: a broad sun-baked step, half-sunk in the pan (the
	## climbing bank's first hold).
	var plinth := _box(pans, Vector3(0, 0.5, 0), Vector3(6.4, 1.0, 6.4), _SAND)
	## THE OBELISK: the desert's own marker -- a tapered shaft, 13.55 m
	## tall, its band rows carved with the salt-wind cuts.
	var shaft := _frustum(pans, Vector3(0, (SHAFT_BASE_Y + SHAFT_TOP_Y) * 0.5, 0),
		SHAFT_TOP_Y - SHAFT_BASE_Y, SHAFT_BASE_W, SHAFT_TOP_W, _SANDCUT)
	## THE CAPSTONE: a low bronze prism crowning the shaft (Concord capsule).
	var capstone := _prism(pans, Vector3(0, 15.2, 0), Vector3(3.0, 1.3, 3.0), _BRONZE)
	_pans_detail(plinth, shaft, capstone)
	## THE GUIDESTONES: two squat cairns flanking the approach arc
	## (the cartway's dyslexic cousins -- the pans is far country).
	for side in [-1.0, 1.0]:
		var guide := _box(pans, Vector3(side * 4.2, 0.75, 3.0), Vector3(1.1, 1.5, 1.1), _SAND)
		_box(guide, Vector3(0, -0.66, 0), Vector3(1.28, 0.18, 1.28), _SANDCUT)
		_box(guide, Vector3(0, 0.77, 0), Vector3(1.2, 0.14, 1.2), _SANDCUT)
		for gs in [-1.0, 1.0]:
			_box(guide, Vector3(gs * 0.56, 0.10, 0), Vector3(0.04, 0.46, 0.32), _SCORCH)
			_box(guide, Vector3(gs * 0.56, 0.40, 0), Vector3(0.04, 0.08, 0.46), _GLOW)
			_box(guide, Vector3(0, 0.10, gs * 0.56), Vector3(0.32, 0.46, 0.04), _SCORCH)
			_box(guide, Vector3(0, 0.40, gs * 0.56), Vector3(0.46, 0.08, 0.04), _GLOW)
		var pole := _pole(pans, Vector3(side * 4.2, 2.2, 3.0), 2.4)
		_sphere(pole, Vector3(0, 1.31, 0), 0.13, _BRONZE)
		_cyl(pole, Vector3(0, 0.98, 0), 0.11, 0.08, _BRONZE)
		_box(guide, Vector3(0, 0.88, 0), Vector3(0.84, 0.12, 0.84), _SAND)
		_sphere(guide, Vector3(0, 1.0, 0), 0.1, _BRONZE)
		var banner := _box(pans, Vector3(side * 4.2, 2.9, 3.0), Vector3(0.7, 0.5, 0.05), _SCORCH)
		_box(banner, Vector3(0, -0.19, 0), Vector3(0.74, 0.07, 0.07), _BRONZE)
		for bz in [-1.0, 1.0]:
			_rot_cyl(banner, Vector3(0, 0.02, bz * 0.04), 0.12, 0.03, _BRONZE, Vector3(PI / 2.0, 0, 0))
		# Round 10: pole collars, tassel cord and an ember boss on the banner.
		_torus(pole, Vector3(0, 0.86, 0), 0.09, 0.16, _BRONZE)
		_torus(pole, Vector3(0, 0.32, 0), 0.09, 0.16, _BRONZE)
		_box(banner, Vector3(0, -0.33, 0), Vector3(0.05, 0.18, 0.05), _BRONZE)
		_sphere(banner, Vector3(0, -0.46, 0), 0.06, _GILT)
		_rot_cyl(banner, Vector3(0, 0.0, 0), 0.09, 0.035, _GLOW, Vector3(PI / 2.0, 0, 0))
	## THE MOORING FLANK: two heavy posts + a stone bitt on the
	## seaward side -- the Pans Runner's lines. The berthing dir is
	## the obelisk's bearing rotated a step seaward (PAN_MOOR_STEP)
	## around the same south axis the capitol pier walks.
	var south_axis: Vector3 = TerrainGen.SPAWN_CENTER.cross(dir).normalized()
	var moor_dir: Vector3 = dir.rotated(south_axis, PAN_MOOR_STEP).normalized()
	var moor_lift: float = surface_lift + float(walk_surface_h.call(moor_dir))
	var moor := Node3D.new()
	moor.name = "PansMoor"
	moor.position = moor_dir * (planet_radius + moor_lift)
	var med: Vector3 = Vector3(0, 1, 0).cross(moor_dir).normalized()
	moor.basis = Basis(med, moor_dir, med.cross(moor_dir).normalized())
	pans.add_child(moor)
	for side in [-1.0, 1.0]:
		var moor_pole := _pole(moor, Vector3(side * 1.3, 1.0, 0), 2.6)
		_sphere(moor_pole, Vector3(0, 1.42, 0), 0.14, _BRONZE)
		_torus(moor_pole, Vector3(0, 0.22, 0), 0.1, 0.2, _ROPE)
		_torus(moor_pole, Vector3(0, 0.33, 0), 0.1, 0.19, _ROPE)
	_box(moor, Vector3(0, 0.4, 0), Vector3(2.0, 0.5, 2.0), _SAND)
	_box(moor, Vector3(0, 0.66, 0), Vector3(2.08, 0.08, 2.08), _SCORCH)
	# Round 10 moor dress: a stone bitt with a bronze cap, a hanging iron ring,
	# a coil of line and bronze keel rails across the berthing slab.
	var boll := _cyl(moor, Vector3(0, 0.95, 0), 0.3, 0.46, _SANDCUT)
	boll.name = "MoorBollard"
	_cyl(moor, Vector3(0, 1.22, 0), 0.36, 0.1, _BRONZE)
	_sphere(moor, Vector3(0, 1.31, 0), 0.09, _GILT)
	var bring := _torus(moor, Vector3(0, 0.96, 0.34), 0.09, 0.18, _IRON)
	bring.name = "MoorRing"
	bring.rotation.x = PI / 2.0
	_torus(moor, Vector3(0.92, 0.79, 0.34), 0.14, 0.3, _ROPE)
	_torus(moor, Vector3(0.9, 0.86, 0.34), 0.12, 0.26, _ROPE)
	for bsx in [-1.0, 1.0]:
		_box(moor, Vector3(bsx * 0.76, 0.715, 0.1), Vector3(0.09, 0.03, 1.7), _BRONZE)
	_box(moor, Vector3(0, 0.715, 0.8), Vector3(1.7, 0.03, 0.09), _BRONZE)

	PropCollider.attach(pans)
	return pans


## The obelisk's half-width at a world height: the one taper read by the
## bands, the carved glyph registers and the sun discs.
static func _shaft_half_world(y: float) -> float:
	var f: float = clampf((y - SHAFT_BASE_Y) / (SHAFT_TOP_Y - SHAFT_BASE_Y), 0.0, 1.0)
	return lerpf(SHAFT_BASE_W, SHAFT_TOP_W, f) * 0.5


## The obelisk dress: stepped plinth with braziers and sun inlays, tapered
## base pedestal and band rows, ember glyph registers, bronze sun discs,
## and the capped crown with a glowing sun orb. Every piece is a child of
## the existing plinth/shaft/capstone node, so the pans root's child roster
## stays as authored.
static func _pans_detail(plinth: Node3D, shaft: Node3D, capstone: Node3D) -> void:
	# --- PLINTH: lower skirt, crown step, sun inlay, processional steps ---
	_box(plinth, Vector3(0, -0.34, 0), Vector3(7.2, 0.32, 7.2), _SANDCUT)
	_box(plinth, Vector3(0, 0.61, 0), Vector3(4.4, 0.22, 4.4), _SANDCUT)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, 0.30, sz * 3.22), Vector3(3.9, 0.12, 0.06), _SCORCH)
		_box(plinth, Vector3(0, 0.30, sz * 3.255), Vector3(3.0, 0.05, 0.035), _GLOW)
	for sx in [-1.0, 1.0]:
		_box(plinth, Vector3(sx * 3.22, 0.30, 0), Vector3(0.06, 0.12, 3.9), _SCORCH)
		_box(plinth, Vector3(sx * 3.255, 0.30, 0), Vector3(0.035, 0.05, 3.0), _GLOW)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, -0.08, sz * 3.55), Vector3(3.2, 0.18, 0.62), _SANDCUT)
		_box(plinth, Vector3(0, -0.24, sz * 3.85), Vector3(3.8, 0.18, 0.62), _SANDCUT)
		_box(plinth, Vector3(0, -0.15, sz * 4.14), Vector3(3.8, 0.03, 0.04), _BRONZE)
	# Base pedestal: fills the shaft foot and seats it on the plinth.
	_box(plinth, Vector3(0, 0.90, 0), Vector3(3.2, 0.48, 3.2), _SANDCUT)
	_box(plinth, Vector3(0, 1.08, 0), Vector3(3.28, 0.12, 3.28), _BRONZE)
	for sz in [-1.0, 1.0]:
		_box(plinth, Vector3(0, 0.90, sz * 1.615), Vector3(1.5, 0.08, 0.04), _GLOW)
	for sx in [-1.0, 1.0]:
		_box(plinth, Vector3(sx * 1.615, 0.90, 0), Vector3(0.04, 0.08, 1.5), _GLOW)
	# Corner braziers on the plinth crown.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(plinth, Vector3(sx * 2.75, 0.75, sz * 2.75), Vector3(0.5, 0.5, 0.5), _SANDCUT)
			_box(plinth, Vector3(sx * 2.75, 0.82, sz * 2.75), Vector3(0.56, 0.1, 0.56), _BRONZE)
			_cyl(plinth, Vector3(sx * 2.75, 1.05, sz * 2.75), 0.28, 0.12, _BRONZE)
			_sphere(plinth, Vector3(sx * 2.75, 1.15, sz * 2.75), 0.17, _GLOW)
	# --- SHAFT: band rows, ember glyph registers, bronze sun discs ---
	for y in [2.6, 5.7, 8.8, 11.9]:
		var hw: float = _shaft_half_world(y)
		_box(shaft, Vector3(0, y - 8.125, 0), Vector3(hw * 2.0 + 0.12, 0.20, hw * 2.0 + 0.12), _SCORCH)
	for y in [1.78, 14.44]:
		var hb: float = _shaft_half_world(y)
		_box(shaft, Vector3(0, y - 8.125, 0), Vector3(hb * 2.0 + 0.12, 0.12, hb * 2.0 + 0.12), _BRONZE)
	for sz in [-1.0, 1.0]:
		for y in [4.15, 7.25, 13.0]:
			var ly: float = y - 8.125
			var off: float = _shaft_half_world(y) + 0.025
			_box(shaft, Vector3(0, ly, sz * off), Vector3(0.14, 1.2, 0.06), _GLOW)
			for sx in [-1.0, 1.0]:
				_box(shaft, Vector3(sx * 0.36, ly, sz * off), Vector3(0.07, 0.7, 0.06), _GLOW)
				_box(shaft, Vector3(sx * 0.36, ly + 0.42, sz * off), Vector3(0.22, 0.06, 0.06), _GLOW)
				_box(shaft, Vector3(sx * 0.36, ly - 0.42, sz * off), Vector3(0.22, 0.06, 0.06), _GLOW)
	for sx in [-1.0, 1.0]:
		for y in [4.15, 7.25, 13.0]:
			var ly2: float = y - 8.125
			var off2: float = _shaft_half_world(y) + 0.025
			_box(shaft, Vector3(sx * off2, ly2, 0), Vector3(0.06, 1.2, 0.14), _GLOW)
			for sz in [-1.0, 1.0]:
				_box(shaft, Vector3(sx * off2, ly2, sz * 0.36), Vector3(0.06, 0.7, 0.07), _GLOW)
				_box(shaft, Vector3(sx * off2, ly2 + 0.42, sz * 0.36), Vector3(0.06, 0.06, 0.22), _GLOW)
				_box(shaft, Vector3(sx * off2, ly2 - 0.42, sz * 0.36), Vector3(0.06, 0.06, 0.22), _GLOW)
	# Bronze sun discs set into the third register on all four faces.
	for sz in [-1.0, 1.0]:
		var d_off: float = _shaft_half_world(10.2) + 0.04
		_rot_cyl(shaft, Vector3(0, 10.2 - 8.125, sz * d_off), 0.34, 0.10, _BRONZE, Vector3(PI / 2.0, 0, 0))
		_rot_cyl(shaft, Vector3(0, 10.2 - 8.125, sz * (d_off + 0.055)), 0.17, 0.04, _GLOW, Vector3(PI / 2.0, 0, 0))
	for sx in [-1.0, 1.0]:
		var d_off2: float = _shaft_half_world(10.2) + 0.04
		_rot_cyl(shaft, Vector3(sx * d_off2, 10.2 - 8.125, 0), 0.34, 0.10, _BRONZE, Vector3(0, 0, PI / 2.0))
		_rot_cyl(shaft, Vector3(sx * (d_off2 + 0.055), 10.2 - 8.125, 0), 0.17, 0.04, _GLOW, Vector3(0, 0, PI / 2.0))
	# --- CAPSTONE: stone collar, ridge, corner spires, sun orb and halo ---
	_box(capstone, Vector3(0, -0.60, 0), Vector3(3.2, 0.16, 3.2), _SANDCUT)
	_box(capstone, Vector3(0, 0.68, 0), Vector3(0.18, 0.12, 2.9), _SCORCH)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(capstone, Vector3(sx * 1.16, -0.44, sz * 1.16), Vector3(0.24, 0.5, 0.24), _SANDCUT)
			_prism(capstone, Vector3(sx * 1.16, -0.09, sz * 1.16), Vector3(0.30, 0.30, 0.30), _BRONZE)
	_box(capstone, Vector3(0, 0.78, 0), Vector3(0.16, 0.26, 0.16), _SCORCH)
	_sphere(capstone, Vector3(0, 1.05, 0), 0.24, _GLOW)
	_torus(capstone, Vector3(0, 1.05, 0), 0.30, 0.42, _BRONZE)
	# --- ROUND 10 DRESS: apron joints, curbs, offering bowls, waystones,
	# --- edge bands, sun-ray bursts, studded bands, crown frieze, halo ----
	# (plinth node sits at root y 0.5, so root y = plinth local y + 0.5.)
	_box(plinth, Vector3(0, -0.53, 0), Vector3(9.0, 0.1, 9.0), _SANDCUT)
	for dj in [-4.0, -2.0, 2.0, 4.0]:
		_box(plinth, Vector3(0, -0.477, dj), Vector3(8.9, 0.012, 0.045), _SCORCH)
		_box(plinth, Vector3(dj, -0.477, 0), Vector3(0.045, 0.012, 8.9), _SCORCH)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(plinth, Vector3(sx * 4.34, -0.44, sz * 4.34), Vector3(0.62, 0.2, 0.62), _SAND)
			_box(plinth, Vector3(sx * 4.34, -0.31, sz * 4.34), Vector3(0.7, 0.06, 0.7), _BRONZE)
	# Bronze offering bowls on the plinth shoulders, embers glowing.
	for sx in [-1.0, 1.0]:
		var bowl := _cyl(plinth, Vector3(sx * 2.78, 0.66, 0), 0.22, 0.32, _SANDCUT)
		bowl.name = "OfferingBowl%d" % (0 if sx < 0.0 else 1)
		_cyl(plinth, Vector3(sx * 2.78, 0.87, 0), 0.32, 0.14, _BRONZE)
		_torus(plinth, Vector3(sx * 2.78, 0.95, 0), 0.27, 0.36, _GILT)
		_sphere(plinth, Vector3(sx * 2.78, 0.95, 0), 0.15, _GLOW)
	# Low waystones ring the apron, clear of the steps and the guide cairns.
	var wps: Array = [Vector2(5.25, 0.0), Vector2(-5.25, 0.0), Vector2(2.25, -5.2), Vector2(-2.25, -5.2)]
	for wi in range(wps.size()):
		var wp: Vector2 = wps[wi]
		var wy: float = -0.5
		var stone := _box(plinth, Vector3(wp.x, wy + 0.34, wp.y), Vector3(0.62, 0.68, 0.62), _SAND)
		stone.name = "Waystone%d" % wi
		_box(plinth, Vector3(wp.x, wy + 0.72, wp.y), Vector3(0.7, 0.1, 0.7), _SANDCUT)
		_sphere(plinth, Vector3(wp.x, wy + 0.82, wp.y), 0.09, _BRONZE)
		var inward: Vector2 = -wp.normalized()
		if absf(inward.x) > absf(inward.y):
			_box(plinth, Vector3(wp.x + inward.x * 0.34, wy + 0.38, wp.y + inward.y * 0.34), Vector3(0.05, 0.26, 0.3), _GLOW)
		else:
			_box(plinth, Vector3(wp.x + inward.x * 0.34, wy + 0.38, wp.y + inward.y * 0.34), Vector3(0.3, 0.26, 0.05), _GLOW)
	# Gilt corner edge bands in three segments that follow the taper.
	var peb_i: int = 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for ey in [2.8, 7.4, 12.0]:
				var hwe: float = _shaft_half_world(ey)
				var eb := _box(shaft, Vector3(sx * hwe, ey - 8.125, sz * hwe), Vector3(0.09, 1.7, 0.09), _GILT)
				eb.name = "EdgeBand%d" % peb_i
				peb_i += 1
	# Gilt sun-ray bursts around the four bronze sun discs (root y 10.2).
	var hwr: float = _shaft_half_world(10.2)
	var pray_i: int = 0
	for sz in [-1.0, 1.0]:
		for k in range(8):
			var ang: float = TAU * float(k) / 8.0
			var ray := _box(shaft, Vector3(cos(ang) * 0.52, 10.2 - 8.125 + sin(ang) * 0.52, sz * (hwr + 0.06)),
				Vector3(0.22, 0.06, 0.06), _GILT)
			ray.rotation.z = ang
			ray.name = "SunRay%d" % pray_i
			pray_i += 1
	for sx in [-1.0, 1.0]:
		for k in range(8):
			var ang2: float = TAU * float(k) / 8.0
			var ray2 := _box(shaft, Vector3(sx * (hwr + 0.06), 10.2 - 8.125 + sin(ang2) * 0.52, cos(ang2) * 0.52),
				Vector3(0.06, 0.06, 0.22), _GILT)
			ray2.rotation.x = -ang2
			ray2.name = "SunRay%d" % pray_i
			pray_i += 1
	# Gilt diamond studs along three band rows.
	for by in [5.7, 8.8, 11.9]:
		var bs: float = _shaft_half_world(by) + 0.07
		for sz in [-1.0, 1.0]:
			for gx in [-0.42, 0.0, 0.42]:
				var st := _box(shaft, Vector3(gx, by - 8.125, sz * bs), Vector3(0.09, 0.09, 0.04), _GILT)
				st.rotation.z = PI / 4.0
		for sx in [-1.0, 1.0]:
			for gz in [-0.42, 0.0, 0.42]:
				var st2 := _box(shaft, Vector3(sx * bs, by - 8.125, gz), Vector3(0.04, 0.09, 0.09), _GILT)
				st2.rotation.x = PI / 4.0
	# Ember diamond frieze under the crown band.
	var pfr_i: int = 0
	for sz in [-1.0, 1.0]:
		for gx in [-0.42, -0.21, 0.0, 0.21, 0.42]:
			var fr := _box(shaft, Vector3(gx, 14.02 - 8.125, sz * (_shaft_half_world(14.02) + 0.03)), Vector3(0.11, 0.11, 0.04), _GLOW)
			fr.rotation.z = PI / 4.0
			fr.name = "CrownFrieze%d" % pfr_i
			pfr_i += 1
	for sx in [-1.0, 1.0]:
		for gz in [-0.42, -0.21, 0.0, 0.21, 0.42]:
			var fr2 := _box(shaft, Vector3(sx * (_shaft_half_world(14.02) + 0.03), 14.02 - 8.125, gz), Vector3(0.04, 0.11, 0.11), _GLOW)
			fr2.rotation.x = PI / 4.0
			fr2.name = "CrownFrieze%d" % pfr_i
			pfr_i += 1
	# Gilt sun-ray halo around the crown orb and sun discs on the gables.
	for k in range(8):
		var ha: float = TAU * float(k) / 8.0
		var hd := Vector2(cos(ha), sin(ha))
		var fin := _box(capstone, Vector3(hd.x * 0.56, 1.05, hd.y * 0.56), Vector3(0.3, 0.055, 0.07), _GILT)
		fin.rotation.y = -ha
		fin.name = "HaloFin%d" % k
	for sz in [-1.0, 1.0]:
		var cm := _rot_cyl(capstone, Vector3(0, -0.1, sz * 1.51), 0.24, 0.08, _SCORCH, Vector3(PI / 2.0, 0, 0))
		cm.name = "CapstoneDisc%d" % (0 if sz < 0.0 else 1)
		_rot_cyl(capstone, Vector3(0, -0.1, sz * 1.555), 0.12, 0.03, _GILT, Vector3(PI / 2.0, 0, 0))


static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _prism(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## A four-sided tapered obelisk shaft: a truncated square pyramid with
## flat-shaded faces (no smooth normals, no diagonal shading seam).
static func _frustum(parent: Node3D, pos: Vector3, height: float,
		bottom_w: float, top_w: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _frustum_mesh(height, bottom_w, top_w)
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _frustum_mesh(height: float, bottom_w: float, top_w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0: float = -height * 0.5
	var y1: float = height * 0.5
	var b: float = bottom_w * 0.5
	var t: float = top_w * 0.5
	var tc: Array = [
		Vector3(-t, y1, t), Vector3(t, y1, t),
		Vector3(t, y1, -t), Vector3(-t, y1, -t),
	]
	var bc: Array = [
		Vector3(-b, y0, b), Vector3(b, y0, b),
		Vector3(b, y0, -b), Vector3(-b, y0, -b),
	]
	for i in range(4):
		var j: int = (i + 1) % 4
		_tri(st, tc[i], bc[j], bc[i])
		_tri(st, tc[i], tc[j], bc[j])
	var top_c := Vector3(0, y1, 0)
	for i in range(4):
		var j2: int = (i + 1) % 4
		_tri(st, top_c, tc[j2], tc[i])
	st.index()
	return st.commit()


static func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	var n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
	for p in [p0, p1, p2]:
		st.set_normal(n)
		st.add_vertex(p)


static func _cyl(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _rot_cyl(parent: Node3D, pos: Vector3, radius: float, height: float,
		mat: Material, rot: Vector3) -> MeshInstance3D:
	var mi := _cyl(parent, pos, radius, height, mat)
	mi.rotation = rot
	return mi


static func _sphere(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _torus(parent: Node3D, pos: Vector3, inner: float, outer: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 16
	mesh.ring_segments = 10
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _pole(parent: Node3D, pos: Vector3, height: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.08
	mesh.bottom_radius = 0.10
	mesh.height = height
	mi.mesh = mesh
	mi.material_override = _TIMBER
	mi.position = pos
	parent.add_child(mi)
	return mi


## The sunbaked palette: pale bank sand, a wind-cut obelisk face,
## scorched banding, dry timber, rope, flake bronze (the Concord's
## marker metal -- the same tint family the capitol bands read), and
## the warm ember glow of the sun discs and braziers.
static var _SAND: StandardMaterial3D = _make_mat(Color(0.78, 0.70, 0.52))
static var _SANDCUT: StandardMaterial3D = _make_mat(Color(0.72, 0.62, 0.44))
static var _SCORCH: StandardMaterial3D = _make_mat(Color(0.42, 0.34, 0.30))
static var _BRONZE: StandardMaterial3D = _make_mat(Color(0.60, 0.42, 0.22))
static var _TIMBER: StandardMaterial3D = _make_mat(Color(0.40, 0.27, 0.16))
static var _ROPE: StandardMaterial3D = _make_mat(Color(0.58, 0.50, 0.34))
static var _GLOW: StandardMaterial3D = _make_glow(Color(0.95, 0.72, 0.36), Color(1.0, 0.62, 0.24), 0.9)
## Round 10 dress: gilt rays and studs on the obelisk, dark iron ring.
static var _GILT: StandardMaterial3D = _make_mat(Color(0.80, 0.62, 0.28))
static var _IRON: StandardMaterial3D = _make_mat(Color(0.24, 0.25, 0.27))


static func _make_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


static func _make_glow(c: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m
