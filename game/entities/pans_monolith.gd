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

const DressMerge = preload("res://core/world/dress_merge.gd")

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

	## ROUND 12: the atoll dress around the apron -- salt crystals, a broken
	## colonnade, wind stakes, dry reeds, glyph plaques and brazier points.
	_atoll_dress(pans)
	# THE DRESS MERGE: the atoll dress, the moor and the obelisk's unnamed detail
	# are ~900 primitives, one draw each. Folded per material (DressMerge) the whole
	# install is a handful of draws; a NAMED part (a brazier prong, a crystal, a
	# waystone, the bollard) is a reference handle and is left alone. After attach so
	# the collider's AABB is the authored one.
	PropCollider.attach(pans)
	DressMerge.merge_under(pans)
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


## --- ROUND 12: the Sun Pans atoll dress -----------------------------------
## Every piece stands on the pan ring OUTSIDE the apron slab (local XZ
## radius 6.2 m and out), clear of the plinth steps, waystones and guide
## cairns. The ring is authored from the index alone (golden-angle scatter,
## no RNG state), so two builds mint the same names, positions and meshes.
const DRESS_CRYSTALS: int = 12
const DRESS_PILLARS: int = 6
const DRESS_DRUMS: int = 5
const DRESS_STAKES: int = 8
const DRESS_REEDS: int = 10
const DRESS_REED_BLADES: int = 6
const DRESS_PLAQUES: int = 8
const DRESS_BRAZIERS: int = 3


static func _dress_node(parent: Node3D, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


static func _atoll_dress(pans: Node3D) -> void:
	var dress := _dress_node(pans, "PansAtollDress")

	# --- SALT-PAN CRYSTALS: faceted glassy clusters on the pan ring --------
	var crystals := _dress_node(dress, "SaltCrystals")
	var shard_i: int = 0
	for k in range(DRESS_CRYSTALS):
		var ang: float = 0.62 + float(k) * 2.399963
		var rad: float = 7.4 + 1.1 * float(k % 3) + 0.25 * float(k % 2)
		var cluster := _dress_node(crystals, "SaltCrystal%02d" % k)
		cluster.position = Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		cluster.rotation.y = ang * 0.7 + float(k) * 0.31
		var shard_n: int = 4 + (k % 3)
		var main_h: float = 0.98 + 0.13 * float(k % 4)
		for s in range(shard_n):
			var h: float = main_h
			var sr: float = 0.23
			var sx: float = 0.0
			var sz: float = 0.0
			var lean: float = 0.05
			var lean_a: float = 0.0
			if s > 0:
				lean_a = TAU * float(s - 1) / float(shard_n - 1) + float(k) * 0.37
				var off: float = 0.34 + 0.07 * float(s % 2)
				sx = cos(lean_a) * off
				sz = sin(lean_a) * off
				h = 0.40 + 0.11 * float((s + k) % 3)
				sr = 0.12 + 0.03 * float((s + k) % 2)
				lean = 0.22 + 0.06 * float(s % 2)
			var mat: StandardMaterial3D = _CRYSTAL_MINT if ((k + s) % 3 != 1) else _CRYSTAL_AMBER
			var shard := _crystal_shard(cluster, "Shard%d" % s, Vector3(sx, 0.0, sz),
				sr, h, 5 + (shard_i % 2), mat)
			if s > 0:
				shard.rotation = Vector3(lean * sin(lean_a), 0.0, -lean * cos(lean_a))
			shard_i += 1

	# --- COLONNADE RUINS: broken sandstone pillars on the approach arc -----
	var col := _dress_node(dress, "ColonnadeRuins")
	var pillar_ang: Array = [-2.72, -2.46, -2.14, -1.00, -0.68, -0.42]
	var pillar_h: Array = [4.8, 4.8, 2.6, 3.8, 1.9, 3.4]
	var pillar_r: float = 9.8
	for k in range(DRESS_PILLARS):
		var ang: float = float(pillar_ang[k])
		var h: float = float(pillar_h[k])
		var pillar := _dress_node(col, "BrokenPillar%02d" % k)
		pillar.position = Vector3(cos(ang) * pillar_r, 0.0, sin(ang) * pillar_r)
		pillar.rotation.y = -ang + 0.15 * float(k % 3)
		var base := _box(pillar, Vector3(0, 0.05, 0), Vector3(1.16, 0.4, 1.16), _SANDCUT)
		base.name = "PillarBase"
		_box(pillar, Vector3(0, 0.28, 0), Vector3(0.98, 0.1, 0.98), _SAND).name = "PillarStep"
		var full_drums: int = int(floor((h - 0.33) / 0.86))
		var y: float = 0.33
		for di in range(full_drums):
			var drum := _cyl(pillar, Vector3(0, y + 0.43, 0), 0.42 - 0.015 * float(di % 2), 0.86, _SAND)
			drum.name = "PillarDrum%d" % di
			y += 0.86
		if h >= 4.5:
			_box(pillar, Vector3(0, y + 0.12, 0), Vector3(1.12, 0.24, 1.12), _SANDCUT).name = "PillarCapital"
			_box(pillar, Vector3(0, y + 0.3, 0), Vector3(1.3, 0.12, 1.3), _SAND).name = "PillarAbacus"
		else:
			var rem: float = maxf(h - y - 0.05, 0.16)
			var breach := _box(pillar, Vector3(0.08, y + rem * 0.5, -0.05), Vector3(0.66, rem, 0.72), _SANDCUT)
			breach.name = "PillarBreach"
			breach.rotation = Vector3(0.12 * float(k % 2), 0.2 * float(k), 0.16 * float(k % 3))
	# Fallen drums lie on the pan beside the pillar arc.
	var drum_ang: Array = [-2.31, -1.86, -0.98, -0.56, -0.16]
	var drum_rad: Array = [8.3, 8.6, 8.4, 8.9, 8.2]
	for k in range(DRESS_DRUMS):
		var ang: float = float(drum_ang[k])
		var rad: float = float(drum_rad[k])
		var drum := _cyl(col, Vector3(cos(ang) * rad, 0.4, sin(ang) * rad), 0.42, 0.86, _SAND)
		drum.name = "FallenDrum%02d" % k
		drum.rotation = Vector3(PI * 0.5, ang * 1.3 + 0.2 * float(k), 0.0)
	# Lintel fragments: one still spans two intact pillars, one lies fallen.
	var lint0 := _box(col, Vector3(cos(-2.59) * pillar_r, 5.38, sin(-2.59) * pillar_r),
		Vector3(0.62, 0.42, 2.72), _SANDCUT)
	lint0.name = "LintelFragment0"
	lint0.rotation = Vector3(0.0, 2.59, 0.0)
	_box(lint0, Vector3(0, 0.0, 0.0), Vector3(0.68, 0.06, 2.2), _SCORCH).name = "LintelInlay"
	var lint1 := _box(col, Vector3(cos(-0.56) * 8.5, 0.24, sin(-0.56) * 8.5),
		Vector3(0.58, 0.36, 1.7), _SANDCUT)
	lint1.name = "LintelFragment1"
	lint1.rotation = Vector3(0.2, -0.56, 0.12)

	# --- WIND-WORN BOUNDARY STAKES with tattered banners --------------------
	var stakes := _dress_node(dress, "WindStakes")
	for k in range(DRESS_STAKES):
		var ang: float = 0.35 + float(k) * TAU / float(DRESS_STAKES)
		var stake := _dress_node(stakes, "BoundaryStake%02d" % k)
		stake.position = Vector3(cos(ang) * 12.8, 0.0, sin(ang) * 12.8)
		stake.rotation.y = -ang + TAU * 0.25
		_box(stake, Vector3(0, 1.08, 0), Vector3(0.14, 2.36, 0.14), _TIMBER).name = "StakePost"
		_box(stake, Vector3(0, 0.02, 0), Vector3(0.42, 0.22, 0.42), _SANDCUT).name = "StakeBase"
		_box(stake, Vector3(0, 2.28, 0), Vector3(0.22, 0.09, 0.22), _BRONZE).name = "StakeCap"
		_torus(stake, Vector3(0, 1.72, 0), 0.09, 0.17, _BRONZE).name = "StakeCollar"
		var banner := _dress_node(stake, "TatteredBanner")
		banner.position = Vector3(0.36, 1.98, 0.0)
		_box(banner, Vector3(0, 0.16, 0), Vector3(0.94, 0.05, 0.05), _TIMBER).name = "BannerRod"
		var strip_len: Array = [0.46, 0.34, 0.28]
		var strip_y: Array = [0.0, 0.06, 0.09]
		var strip_x: Array = [0.14, 0.39, 0.61]
		for s in range(3):
			var strip := _box(banner, Vector3(float(strip_x[s]), float(strip_y[s]) - float(strip_len[s]) * 0.5, 0.0),
				Vector3(0.22 if s == 0 else (0.19 if s == 1 else 0.12), float(strip_len[s]), 0.03),
				_SCORCH if s != 1 else _TIMBER)
			strip.name = "Streamer%d" % s
			strip.rotation.z = 0.07 * float(s) - 0.05

	# --- DRY REED CLUMPS on the pan ---------------------------------------
	var reeds := _dress_node(dress, "DryReeds")
	for k in range(DRESS_REEDS):
		var ang: float = 0.55 + float(k) * TAU / float(DRESS_REEDS)
		var rad: float = 6.6 + 0.6 * float(k % 4)
		var clump := _dress_node(reeds, "ReedClump%02d" % k)
		clump.position = Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		clump.rotation.y = ang
		for b in range(DRESS_REED_BLADES):
			var ba: float = TAU * float(b) / float(DRESS_REED_BLADES) + float(k) * 0.29
			var br: float = 0.1 + 0.04 * float((b + k) % 3)
			var bh: float = 0.72 + 0.17 * float((b * 2 + k) % 4)
			var blade := _cyl(clump, Vector3(cos(ba) * br, bh * 0.5 - 0.06, sin(ba) * br),
				0.028, bh, _REED)
			blade.name = "Reed%d" % b
			blade.mesh = _blade_mesh(0.03, 0.012, bh)
			blade.rotation = Vector3(sin(ba) * 0.24, 0.0, -cos(ba) * 0.24)

	# --- GLYPH PLAQUES: two rows of four flanking the processional way ----
	var plaques := _dress_node(dress, "GlyphPlaques")
	var bar_w: Array = [0.46, 0.34, 0.42, 0.26]
	var bar_x: Array = [-0.02, 0.02, -0.01, 0.05]
	for k in range(DRESS_PLAQUES):
		var side: float = -1.0 if k < 4 else 1.0
		var row: int = k % 4
		var plaque := _dress_node(plaques, "GlyphPlaque%02d" % k)
		plaque.position = Vector3(side * 2.7, 0.0, -6.0 - 1.15 * float(row))
		plaque.rotation.y = side * -0.16
		_box(plaque, Vector3(0, 0.04, 0), Vector3(1.08, 0.2, 0.54), _SAND).name = "PlaqueStep"
		_box(plaque, Vector3(0, 0.48, 0), Vector3(0.9, 0.72, 0.34), _SANDCUT).name = "PlaqueStand"
		_box(plaque, Vector3(0, 1.1, 0.13), Vector3(0.82, 0.64, 0.1), _GILT).name = "PlaqueFrame"
		_box(plaque, Vector3(0, 1.1, 0.16), Vector3(0.7, 0.52, 0.08), _BRONZE).name = "PlaqueFace"
		_box(plaque, Vector3(0, 1.44, 0.15), Vector3(0.94, 0.08, 0.22), _SAND).name = "PlaqueCap"
		for b in range(4):
			var bar := _box(plaque, Vector3(float(bar_x[b]), 1.25 - 0.09 * float(b), 0.205),
				Vector3(float(bar_w[b]), 0.055, 0.03), _GLOW)
			bar.name = "GlyphBar%d" % b

	# --- BRAZIER GLOW POINTS around the pan ring ---------------------------
	var braziers := _dress_node(dress, "BrazierPoints")
	for k in range(DRESS_BRAZIERS):
		var ang: float = PI / 3.0 + float(k) * TAU / float(DRESS_BRAZIERS)
		var braz := _dress_node(braziers, "BrazierPoint%d" % k)
		braz.position = Vector3(cos(ang) * 7.8, 0.0, sin(ang) * 7.8)
		_cyl(braz, Vector3(0, 0.06, 0), 0.44, 0.34, _SANDCUT).name = "BrazierBase"
		_cyl(braz, Vector3(0, 0.62, 0), 0.2, 0.86, _SANDCUT).name = "BrazierColumn"
		_cyl(braz, Vector3(0, 1.14, 0), 0.46, 0.24, _BRONZE).name = "BrazierBowl"
		_torus(braz, Vector3(0, 1.27, 0), 0.42, 0.54, _GILT).name = "BrazierRim"
		_sphere(braz, Vector3(0, 1.27, 0), 0.2, _GLOW).name = "BrazierEmber"
		for p in range(3):
			var pa: float = TAU * float(p) / 3.0 + float(k) * 0.4
			var prong := _box(braz, Vector3(cos(pa) * 0.34, 1.3, sin(pa) * 0.34), Vector3(0.05, 0.34, 0.05), _IRON)
			prong.name = "BrazierProng%d" % p
			prong.rotation = Vector3(sin(pa) * 0.3, 0.0, -cos(pa) * 0.3)


## One faceted salt shard: a pointed prism with flat-shaded faces and a
## sunk base, so it sits in the pan without a gap.
static func _crystal_shard(parent: Node3D, node_name: String, pos: Vector3,
		radius: float, height: float, sides: int, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _shard_mesh(radius, height, sides)
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _shard_mesh(radius: float, height: float, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base_y: float = -0.16
	var tip := Vector3(0.0, height, 0.0)
	var center := Vector3(0.0, base_y, 0.0)
	var ring: Array = []
	for i in range(sides):
		var a: float = TAU * float(i) / float(sides)
		ring.append(Vector3(cos(a) * radius, base_y, sin(a) * radius))
	for i in range(sides):
		var j: int = (i + 1) % sides
		_tri(st, tip, ring[i], ring[j])
		_tri(st, ring[j], ring[i], center)
	st.index()
	return st.commit()


## A tapered reed blade mesh (thin at the tip, wider at the root).
static func _blade_mesh(bottom_r: float, top_r: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides: int = 5
	var y0: float = -height * 0.5
	var y1: float = height * 0.5
	var low: Array = []
	var high: Array = []
	for i in range(sides):
		var a: float = TAU * float(i) / float(sides)
		low.append(Vector3(cos(a) * bottom_r, y0, sin(a) * bottom_r))
		high.append(Vector3(cos(a) * top_r, y1, sin(a) * top_r))
	for i in range(sides):
		var j: int = (i + 1) % sides
		_tri(st, high[i], low[i], low[j])
		_tri(st, high[i], low[j], high[j])
	st.index()
	return st.commit()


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
## Round 12 atoll dress: pale mint / amber glassy salt crystals and dry reeds.
static var _CRYSTAL_MINT: StandardMaterial3D = _make_crystal(Color(0.66, 0.88, 0.80), Color(0.34, 0.56, 0.48), 0.22)
static var _CRYSTAL_AMBER: StandardMaterial3D = _make_crystal(Color(0.90, 0.74, 0.42), Color(0.60, 0.42, 0.18), 0.28)
static var _REED: StandardMaterial3D = _make_mat(Color(0.68, 0.58, 0.36))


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


## Glassy salt crystal: low roughness, a faint inner glow in its own tint.
static func _make_crystal(c: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.22
	m.metallic = 0.08
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m
