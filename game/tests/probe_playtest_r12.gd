## Probe: play-test round 12 panel fixes.
##
## A. WorldMap opens FULL-SIZED. R6 wired the minimap button to
##    toggle(), but toggle only flipped visibility: _ready had pinned
##    the control to 150x150 corner geometry, so "the map" was a tiny
##    empty corner box. toggle() now expands to full-rect + shows, and
##    closing restores the corner geometry. The full map also carries a
##    backdrop now (the globe streams per-face terrain, mounts no
##    ZoneData, so MapTexture is textureless and the map drew black).
## B. FactionUI shows faction NAMES. The schema field is display_name;
##    the panel read "name" and rendered a column of "? Rep: 0".
## C. QuestUI tabs are buttons with real widths (Bank treatment), not
##    one crammed text run.
##
## NOTE: probe scripts compile before autoloads register -- resolve
## services via root.get_node_or_null.
##
## Run: godot --headless --path game --script res://tests/probe_playtest_r12.gd
extends SceneTree

var _checks := 0


func _check(label: String, cond: bool) -> bool:
	_checks += 1
	print("  %s %s" % ["PASS" if cond else "FAIL", label])
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	var vp_size: Vector2 = root.get_viewport().get_visible_rect().size

	# --- A. WorldMap opens full-sized -----------------------------------
	var MapScript = load("res://ui/components/world_map.gd")
	var map = MapScript.new()
	root.add_child(map)
	await process_frame
	# _ready hides it and pins corner geometry (150x150).
	map.toggle()
	await process_frame
	ok = _check("A1 toggle() opens the map", map.visible) and ok
	ok = _check("A2 open map is NOT minimap mode", not map.is_minimap()) and ok
	ok = _check("A3 open map covers the viewport",
		map.size.x >= vp_size.x * 0.9 and map.size.y >= vp_size.y * 0.9) and ok
	var backdrop = map.find_child("MapBackdrop", true, false)
	ok = _check("A4 full map has a backdrop (not raw black)", backdrop != null) and ok
	# Round 13: the full map generates a world canvas from the terrain
	# law (the streaming globe has no ZoneData texture) and carries a
	# CLOSE button that sits below the web shell's EDIT chip.
	var tex = map.find_child("MapTexture", true, false)
	ok = _check("A5 world canvas generated on open",
		tex != null and tex.texture != null) and ok
	var close_btn = map.find_child("CloseButton", true, false)
	ok = _check("A6 close button present and visible", close_btn != null and close_btn.visible) and ok
	map.set_player_lat_lon(0.0, 0.0)
	await process_frame
	var marker = map.find_child("Player", true, false)
	var vp2: Vector2 = root.get_viewport().get_visible_rect().size
	var inside := false
	if marker != null:
		var mp: Vector2 = marker.position
		inside = mp.x >= 0.0 and mp.x <= vp2.x and mp.y >= 0.0 and mp.y <= vp2.y
	ok = _check("A7 player dot positioned on the canvas", inside) and ok
	# Round 15: the canvas MUST be north-up (Image row 0 = north pole)
	# and share ONE lat/lon->UV convention with the dot. Before the fix
	# the canvas painted row 0 as the SOUTH pole (lat = -90 + ...) while
	# the marker read py = (90 - lat): the map rendered upside down and
	# the dot disagreed with it.
	var uv_n: Vector2 = MapScript.lat_lon_to_uv(60.0, 0.0)
	var uv_s: Vector2 = MapScript.lat_lon_to_uv(-60.0, 0.0)
	ok = _check("A10 lat/lon->UV is north-up (v(+60)=%.3f < v(-60)=%.3f)" % [uv_n.y, uv_s.y], \
		uv_n.y < uv_s.y) and ok
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var Sph = load("res://core/frame/math/spherical.gd")
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	var sea: float = Gen.sea_level(seed_b)
	# The canvas is painted asynchronously (4 rows per yielded frame, so
	# ~48 frames for a 192px sky). _canvas_image is only the FINISHED
	# painting at the end of _run_canvas_generation; the first frames
	# hold the fallback ocean chart, which would sink every land row.
	# Wait for the generation flag to drop before sampling.
	var wait_frames := 0
	while map._generating and wait_frames < 300:
		await process_frame
		wait_frames += 1
	var canvas_tex: ImageTexture = map._canvas_texture
	# Read the CPU-side image: ImageTexture.get_image() has no rasterizer
	# read-back in headless -- it returns an empty (alpha-0) image and
	# the row law could never match (the _canvas_image mirror exists for
	# exactly this wish; world_map keeps them in sync).
	var canvas_img: Image = map._canvas_image
	if canvas_img == null and canvas_tex != null:
		canvas_img = canvas_tex.get_image()
	var discrim := 0
	var matches := 0
	if canvas_img != null:
		var img: Image = canvas_img
		var iw: int = img.get_width()
		var ih: int = img.get_height()
		# Round 35: the coastline layer makes lon 0 symmetric between hemispheres
		# in every sampled band (0/0 discriminating pairs), so sample several
		# longitudes and keep every pair whose law differs north vs south.
		for lon in [-180.0, -135.0, -90.0, -45.0, 0.0, 45.0, 90.0, 135.0]:
			for la in [75.0, 60.0, 45.0, 30.0, 15.0, -15.0, -30.0, -45.0, -60.0, -75.0]:
				var cn: Color = _canvas_expected(Gen, Sph, seed_b, sea, la, lon)
				var cm: Color = _canvas_expected(Gen, Sph, seed_b, sea, -la, lon)
				if _color_near(cn, cm):
					continue  # law is symmetric here -- cannot discriminate
				discrim += 1
				var uv: Vector2 = MapScript.lat_lon_to_uv(la, lon)
				var col: int = int(uv.x * float(iw))
				var row: int = int(uv.y * float(ih))
				# The canvas writes pixels at (px + 0.5) / N; compare the pixel at
				# its own centre instead of a half-pixel boundary point.
				var c_lat: float = 90.0 - 180.0 * (float(row) + 0.5) / float(ih)
				var c_lon: float = -180.0 + 360.0 * (float(col) + 0.5) / float(iw)
				var cn_px: Color = _canvas_expected(Gen, Sph, seed_b, sea, c_lat, c_lon)
				if _color_near(img.get_pixel(col, row), cn_px):
					matches += 1
	ok = _check("A11 canvas is north-up, not mirrored (%d/%d discriminating samples match the law)" % [matches, discrim], \
		discrim > 0 and matches == discrim) and ok
	# close_modal is the interaction-stack path (Back gesture).
	map.close_modal()
	await process_frame
	ok = _check("A8 close_modal() closes the map", not map.visible) and ok
	ok = _check("A9 closed map restored corner size", map.size.x <= 200.0) and ok
	map.queue_free()

	# --- B. FactionUI names ---------------------------------------------
	# Script mode has no loaded faction KV store; the fix under test is
	# the ROW rendering (_create_faction_row reading display_name). Feed
	# it the real faction resource and a defensive Dictionary.
	var FacScript = load("res://ui/social/faction_ui.gd")
	var fui = FacScript.new()
	root.add_child(fui)
	await process_frame
	var faction_res = load("res://data/factions/faction_human.tres")
	ok = _check("B1 faction resource loads", faction_res != null) and ok
	var row = fui._create_faction_row(faction_res)
	var first_name := _first_label_text(row)
	ok = _check("B2 resource row shows display_name (got '%s')" % first_name,
		first_name == "Human Alliance") and ok
	var dict_row = fui._create_faction_row({"id": "faction_x", "display_name": "Dict Faction"})
	var dict_name := _first_label_text(dict_row)
	ok = _check("B3 dict row shows display_name (got '%s')" % dict_name,
		dict_name == "Dict Faction") and ok
	var anon_row = fui._create_faction_row({})
	var anon_name := _first_label_text(anon_row)
	ok = _check("B4 empty faction never renders '?' (got '%s')" % anon_name,
		anon_name != "?" and anon_name != "") and ok
	fui.queue_free()

	# --- C. QuestUI tab widths -------------------------------------------
	var QuestScript = load("res://ui/components/quest_ui.gd")
	var qui = QuestScript.new()
	root.add_child(qui)
	await process_frame
	var widths_ok := true
	var btn_count := 0
	for btn in qui._tab_buttons:
		if btn is Button:
			btn_count += 1
			if btn.custom_minimum_size.x < 80.0:
				widths_ok = false
	ok = _check("C1 quest tabs present (3)", btn_count == 3) and ok
	ok = _check("C2 quest tabs have real widths", widths_ok) and ok
	qui.queue_free()

	print("probe_playtest_r12: %d checks, %s" % [_checks, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)


## The colour the chart PAINTS at a lat/lon: `WorldChart.build`'s own law
## (`TerrainGen.land_map_color` -- the climate biome base plus snow cover,
## with `map_color`'s depth bands under the shoreline). This used to be a
## second copy of the painter reading `map_color(terrain_height(d))`; when the
## chart moved to the land palette the copy went stale and the leg graded a law
## the map no longer paints (6/14). Read the owner, never re-inline it.
func _canvas_expected(Gen, Sph, seed_b: PackedByteArray, sea: float, lat: float, lon: float) -> Color:
	var d: Vector3 = Sph.spherical_to_cartesian(lat, lon, 1.0, 20000.0).normalized()
	return Gen.land_map_color(d, seed_b, sea)



func _color_near(a: Color, b: Color) -> bool:
	var tol := 2.0 / 255.0
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


## First Label text walking a faction row (row > HBox > name Label).
func _first_label_text(row: Control) -> String:
	for child in row.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Label:
					return sub.text
	return ""
