## test_minimap_radar_frame.gd -- the terrain radar follows the body's seat.
##
## Measured (round 11 preview): after teleporting to the Sun Pans the minimap
## disk stayed a flat mountain-grey circle labelled with the wrong zone. Two
## causes, both pinned here:
##   1 FRAME  the radar rebaked only when the local POSITION moved a quarter
##            span. A teleport/rebase changes the body's up, radius and planet
##            centre while its world position stays near the origin, so the
##            bake never restarted -- the Sun Pans showed the Haven bake.
##   2 COLOUR the radar used height-only `map_color`, which calls the 28-35 m
##            Haven plain "mountain" (one flat grey disk) and the 122 m Sun
##            Pans desert "snow" (a pale blank disk). The land now reads the
##            drawn climate biome palette (`land_map_color`).
## Run: godot --headless --path . --script res://tests/test_minimap_radar_frame.gd
extends SceneTree

const PLANET_R := 20000.0

## Stand-in for the local body: the three frame reads the minimap makes.
class StubBody extends Node:
	var planet_center: Vector3 = Vector3.ZERO
	var up: Vector3 = Vector3.RIGHT
	var distance: float = PLANET_R
	func planet_up() -> Vector3:
		return up
	func planet_distance() -> float:
		return distance


var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	if _pass + _fail == 0:
		printerr("test_minimap_radar_frame: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== minimap radar frame: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== minimap radar frame: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var sea: float = TerrainGen.sea_level(seed_b)

	# --- 1. COLOUR: the land reads the ground palette, not height bands ------
	var spawn_c: Color = TerrainGen.land_map_color(TerrainGen.SPAWN_CENTER.normalized(), seed_b, sea)
	var spawn_h: float = TerrainGen.terrain_height(TerrainGen.SPAWN_CENTER.normalized(), seed_b)
	_check(spawn_h >= 28.0 and TerrainGen.map_color(spawn_h, sea).is_equal_approx(Color(0.45, 0.43, 0.40)),
		"1 the Haven plain really sits in map_color's 'mountain' band (the flat grey disk)",
		"h=%.1f m" % spawn_h)
	_check(spawn_c.g > spawn_c.r and spawn_c.g > spawn_c.b and spawn_c.g > 0.45,
		"1 the radar paints the Haven plain GREEN (biome palette)",
		"color=%s" % str(spawn_c))
	var pans_dir: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var pans_h: float = TerrainGen.terrain_height(pans_dir, seed_b)
	var pans_c: Color = TerrainGen.land_map_color(pans_dir, seed_b, sea)
	_check(TerrainGen.map_color(pans_h, sea).is_equal_approx(Color(0.88, 0.90, 0.92)),
		"1 the Sun Pans plateau really sits in map_color's 'snow' band (the pale blank disk)",
		"h=%.1f m" % pans_h)
	_check(pans_c.r > pans_c.b and pans_c.r > 0.55 and not (pans_c.r > 0.82 and pans_c.g > 0.82),
		"1 the radar paints the Sun Pans DESERT SAND, not snow",
		"color=%s" % str(pans_c))
	var deep_dir: Vector3 = TerrainGen.SPAWN_CENTER.normalized().rotated(Vector3(0, 0, 1), 0.3)
	var deep_c: Color = TerrainGen.land_map_color(deep_dir, seed_b, sea)
	_check(deep_c.b > deep_c.r or TerrainGen.terrain_height(deep_dir, seed_b) >= sea + 1.5,
		"1 the radar keeps water on the map_color depth bands",
		"color=%s h=%.1f" % [str(deep_c), TerrainGen.terrain_height(deep_dir, seed_b)])

	# --- 2. FRAME: a rebase/teleport that keeps the local position restarts the bake
	var pm = root.get_node_or_null("PlayerManager")
	_check(pm != null, "PlayerManager is up")
	if pm == null:
		_finish()
		return
	var mm = load("res://ui/components/minimap.gd").new()
	var stub := StubBody.new()
	root.add_child(stub)
	var old_local = pm.get("local_player")
	pm.set("local_player", stub)
	var cap_dir: Vector3 = TerrainGen.capitol_plaza_dir().normalized()
	# The bake in flight was painted at Haven after the boot rebase.
	mm._bake_frame_valid = true
	mm._bake_up = TerrainGen.SPAWN_CENTER.normalized()
	mm._bake_radius = PLANET_R
	mm._bake_center = Vector3(-20029.52, 0.0, 0.0)
	mm._bake_east = Vector3(0.0, 0.0, 1.0)
	mm._bake_north = Vector3(0.0, 1.0, 0.0)
	mm._view_basis_ready = false
	stub.up = TerrainGen.SPAWN_CENTER.normalized()
	stub.planet_center = Vector3(-20029.52, 0.0, 0.0)
	stub.distance = PLANET_R
	mm._player_position = Vector3(-25.48, 980.98, -16.02)
	_check(not mm._radar_frame_moved(), "2 the same seat is not a frame move")
	# Teleport to the capitol: up and centre change, the local position barely.
	stub.up = cap_dir
	stub.planet_center = Vector3(-20025.0, 0.0, -80.0)
	mm._player_position = Vector3(-24.9, 981.0, -16.0)
	_check(mm._radar_frame_moved(),
		"2 a teleport/rebase that leaves the position put is a FRAME move (rebakes)",
		"up=%s centre=%s" % [str(mm._view_up), str(mm._bake_center)])
	_check(mm._view_up.dot(cap_dir) > 0.999,
		"2 the view basis actually re-derived to the new seat's up")
	# Same seat, new centre only (a pure floating-origin shift): still rebakes
	# because the scroll origin is in the moved frame.
	mm._bake_up = cap_dir
	mm._bake_center = stub.planet_center
	mm._view_basis_ready = false
	_check(not mm._radar_frame_moved(), "2 the freshly baked capitol seat is settled")
	stub.planet_center = Vector3(-19000.0, 500.0, 300.0)
	_check(mm._radar_frame_moved(), "2 a pure rebase (centre moved, up unchanged) still rebakes")

	pm.set("local_player", old_local)
	stub.queue_free()
	mm.free()
	_finish()
