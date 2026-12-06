## test_water_surface -- where the waterline is, and whether a seat is ever in it.
##
## The story this gate replaces: OceanService measured the world sea against
## its own DEFAULT_FLOOR_RADIUS constant (20 km) while every other placement
## law reads the live world's radius (`synmergia/world/planet_radius`, the
## setting `globe_boot` overwrites). On the 100 m prototype bench the sea's
## waterline therefore sat 19,900 m above the world: no bench position was
## ever wet, and the swim law disagreed with the terrain that paints the shore.
##
## What this gate HOLDS:
##   1 ONE SOURCE  the waterline radius is the live world radius plus the
##                 seed's sea level, at BOTH scales -- a 20 km world and a
##                 100 m bench. A constant here reds the bench leg;
##   2 THE SIGN    five metres below the line reads five metres of water and
##                 the SUBMERGED band; five above reads a negative depth and
##                 DRY. The bands are the volume's, never re-derived;
##   3 NO WET SEAT every live zone's seat is DRY in every shipped volume -- a
##                 seat under the sea is a body dropped into it at spawn. The
##                 count swept is printed, and a WET zone is named;
##   4 NO WET DOOR every gateway's destination zone resolves and its seat is
##                 dry (round 20 made a gateway land on its zone's seat);
##   5 CONTROL     a point two metres under the line is flagged wet by the
##                 same predicate the sweep uses, so leg 3 can fail;
##   6 THE HERO    the live hero is not wet and its own position reads dry.
##
## What this file does NOT claim: that the sea is swimmable (test_sundered_
## sea_swim owns the body handoff) or that any frame looks like water. Every
## leg is a number, a band name or a position.
extends "res://tests/support/slice_harness.gd"

const SEA_VOLUME_ID := "ocean_sundered_sea"
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")
const RADIUS_SETTING := "synmergia/world/planet_radius"
const BENCH_RADIUS_M := 100.0
const SAMPLE_M := 5.0
const UNDER_LINE_M := 2.0


func title() -> String:
	return "water surface"


func watchdog_seconds() -> float:
	return 120.0


func stages() -> void:
	var os = root.get_node_or_null("OceanService")
	_enter("one waterline")
	_check("water surface -- OceanService is live", os != null, "node=OceanService")
	if os == null:
		return
	os.call("ensure_loaded")
	var vol = os.call("get_volume", SEA_VOLUME_ID)
	_check("water surface -- the world sea volume resolves", vol != null,
		"volume=%s" % SEA_VOLUME_ID)
	if vol == null:
		return

	# --- 1. ONE SOURCE -------------------------------------------------------
	# The radius follows the WORLD, and the world's radius is a setting. Ask at
	# the live scale, then at a bench scale, and put the setting back exactly.
	var sea_level: float = TerrainGenRef.sea_level(TerrainGenRef.world_seed_bytes())
	var world_r: float = ZoneSpawner.world_radius()
	var door_r: float = float(os.call("sea_surface_radius"))
	_check("water surface -- the waterline is the world radius plus the seed's sea, not a constant",
		is_equal_approx(door_r, world_r + sea_level),
		"door=%.2f world=%.2f sea=%.2f" % [door_r, world_r, sea_level])
	var saved_r: float = float(ProjectSettings.get_setting(RADIUS_SETTING, 20000.0))
	ProjectSettings.set_setting(RADIUS_SETTING, BENCH_RADIUS_M)
	var bench_r: float = float(os.call("sea_surface_radius"))
	ProjectSettings.set_setting(RADIUS_SETTING, saved_r)
	_check("water surface -- the waterline follows a %d m bench world" % int(BENCH_RADIUS_M),
		is_equal_approx(bench_r, BENCH_RADIUS_M + sea_level),
		"bench=%.2f expected=%.2f (a 20000 constant would read here as %.2f)"
			% [bench_r, BENCH_RADIUS_M + sea_level, 20000.0 + sea_level])

	# --- 2. THE COLUMN, at the world the volume describes -------------------
	# The shipped world sea's rock is authored for the 20 km world (19400), so
	# the column only exists at that scale: ask there, then put the setting
	# back. A 100 m bench is NOT this volume's world and correctly claims
	# nothing -- the sweep below asks the claim door, not this leg.
	ProjectSettings.set_setting(RADIUS_SETTING, 20000.0)
	var sea_r: float = float(os.call("sea_surface_radius"))
	var in_column: Vector3 = Vector3(0.0, 1.0, 0.0) * 19500.0
	var above_line: Vector3 = Vector3(0.0, 1.0, 0.0) * (sea_r + SAMPLE_M)
	var deep_depth: float = float(os.call("sample_depth", in_column, vol))
	var dry_depth: float = float(os.call("sample_depth", above_line, vol))
	ProjectSettings.set_setting(RADIUS_SETTING, saved_r)
	_check("water surface -- inside the 20 km sea's column the sample reads the water above it",
		deep_depth > 0.0 and is_equal_approx(deep_depth, sea_r - 19500.0),
		"depth=%.2f expected=%.2f" % [deep_depth, sea_r - 19500.0])
	_check("water surface -- the volume's own band calls that SUBMERGED",
		int(vol.call("band_for", deep_depth, 0.0)) >= 3,
		"band=%d" % int(vol.call("band_for", deep_depth, 0.0)))
	_check("water surface -- and a sample above the line is negative and DRY",
		dry_depth < 0.0 and int(vol.call("band_for", dry_depth, 0.0)) == 0,
		"depth=%.2f band=%d" % [dry_depth, int(vol.call("band_for", dry_depth, 0.0))])

	# --- 3. NO WET SEAT -----------------------------------------------------
	# ONE door for the swimmer's question: band_at resolves which volume claims
	# the point (the claim, not a per-volume depth). DRY is the only pass.
	_enter("no wet seat")
	var zones: Array = _ds.get_all_zones() if _ds != null else []
	var wet: Array = []
	var seats: int = 0
	for z in zones:
		var seat: Vector3 = _zm.zone_seat(z)
		if seat.is_zero_approx():
			continue
		seats += 1
		var band: int = int(os.call("band_at", seat, 0.0))
		if band != 0:
			wet.append("%s@%s band=%d" % [str(z.id), str(seat), band])
	_check("water surface -- every live zone seat is DRY through the claim door",
		seats > 0 and wet.is_empty(),
		"%d seats swept, wet=%s" % [seats, str(wet)])

	# --- 5. CONTROL ---------------------------------------------------------
	# The claim door must be able to say WET, or leg 3 is decoration. The Haven
	# Shelf is a 2.5 km dish at y=0 centred on (3000,0,0): its middle is water.
	var shelf = os.call("get_volume", "ocean_haven_shelf")
	var shelf_mid: Vector3 = Vector3(3000.0, 0.0, 0.0)
	var shelf_dry: Vector3 = Vector3(3000.0, 200.0, 0.0)
	_check("water surface -- the claim door finds the shelf's own water",
		shelf != null and int(os.call("band_at", shelf_mid, 0.0)) != 0
			and int(os.call("band_at", shelf_dry, 0.0)) == 0,
		"mid band=%d above band=%d (shelf=%s)"
			% [int(os.call("band_at", shelf_mid, 0.0)), int(os.call("band_at", shelf_dry, 0.0)),
				str(shelf != null)])

	# --- 4. NO WET DOOR -----------------------------------------------------
	_enter("no wet door")
	var gateways: Array = _ds.get_all_gateways() if _ds != null else []
	var unresolved: Array = []
	var wet_doors: Array = []
	for g in gateways:
		var dest_id: String = str(g.destination_zone_id)
		var dest = _ds.get_zone(dest_id)
		if dest == null:
			unresolved.append("%s->%s" % [str(g.id), dest_id])
			continue
		var dest_seat: Vector3 = _zm.zone_seat(dest)
		if dest_seat.is_zero_approx():
			continue
		if int(os.call("band_at", dest_seat, 0.0)) != 0:
			wet_doors.append("%s->%s" % [str(g.id), str(dest_seat)])
	_check("water surface -- every gateway destination resolves and lands on a DRY seat",
		not gateways.is_empty() and unresolved.is_empty() and wet_doors.is_empty(),
		"%d gateways, unresolved=%s, wet=%s" % [gateways.size(), str(unresolved), str(wet_doors)])

	# --- 6. THE HERO --------------------------------------------------------
	# The hero standing where the world put it is not swimming.
	_enter("the hero")
	await _wait(0.2)
	var hero_wet: bool = bool(_player.get("_sea_wet")) if "_sea_wet" in _player else false
	var hero_pos: Vector3 = _player.global_position
	var hero_band: int = int(os.call("band_at", hero_pos, 0.0))
	_check("water surface -- the live hero stands DRY where the world put it",
		not hero_wet and hero_band == 0,
		"wet=%s band=%d pos=%s" % [str(hero_wet), hero_band, str(hero_pos)])
