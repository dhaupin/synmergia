## test_horde_surface_ring.gd - a horde wave's ring sits on the WALK SURFACE,
## not in world XZ (#232).
##
## The weather horde used to spawn its wolves at (60, 0, 0): a flat ring in
## world space around the zone's planar center, which on the globe is 60 m
## along +X -- off the shell, with planar spatial addresses. A wave slot now
## asks the world (`horde_ring_slot`) and the globe answers with
## ZoneSpawner.ring_point, the same placement law the proximity roster uses.
##
## This pins that law: every slot rides the walk surface at its own direction,
## the slots are evenly spaced in ground arc, the whole thing is deterministic,
## and the flat XZ ring is kept as the negative control that shows why.
extends SceneTree

const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## The 100 m bench: small enough that a flat 40 m ring is grossly off-shell,
## which is exactly the shape of the defect.
const PLANET_R: float = 100.0
const ARC_M: float = 40.0
const COUNT: int = 8

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== HORDE SURFACE RING TEST ===")
	var spawner = ZoneSpawner.new()
	spawner.configure(Vector3(0, 1, 0), PLANET_R)
	var anchor: Vector3 = Vector3(0, 1, 0) * PLANET_R

	# --- every slot rides the walk surface at its own direction -------------
	var slots: Array = []
	for i in range(COUNT):
		slots.append(spawner.ring_point(anchor, i, COUNT, ARC_M))
	var on_surface := 0
	for p in slots:
		var dir: Vector3 = (p as Vector3).normalized()
		var want: float = PLANET_R + TerrainGen.terrain_height(dir, TerrainGen.world_seed_bytes()) + ZoneSpawner.DEFAULT_SURFACE_LIFT
		if absf((p as Vector3).length() - want) < 0.01:
			on_surface += 1
	_assert(on_surface == COUNT,
		"every slot rides the walk surface (%d/%d)" % [on_surface, COUNT])

	# --- the ring RADIUS is ARC_M of ground arc ------------------------------
	# Every slot sits ARC_M from the anchor along the sphere (not a tangent
	# offset in metres, which would flatten near the horizon on the bench and
	# vanish on the 20 km world).
	var radii: Array = []
	for p in slots:
		radii.append(spawner.arc_distance_m(anchor.normalized(), (p as Vector3).normalized()))
	_assert(absf(radii.min() - ARC_M) < 0.05 and absf(radii.max() - ARC_M) < 0.05,
		"every slot sits %.1f m of ground arc from the anchor (min %.2f, max %.2f)" % [ARC_M, radii.min(), radii.max()])

	# --- and the slots are spread evenly around that ring -------------------
	var steps: Array = []
	for i in range(COUNT):
		var a: Vector3 = (slots[i] as Vector3).normalized()
		var b: Vector3 = (slots[(i + 1) % COUNT] as Vector3).normalized()
		steps.append(spawner.arc_distance_m(a, b))
	_assert(steps.max() - steps.min() < 0.01,
		"the slots are evenly spread around the ring (spacing %.2f..%.2f m)" % [steps.min(), steps.max()])

	# --- deterministic: same inputs, same ring -----------------------------
	var again: Array = []
	for i in range(COUNT):
		again.append(spawner.ring_point(anchor, i, COUNT, ARC_M))
	_assert(again == slots, "the ring is deterministic (server and clients agree)")

	# --- a single slot stays on the point (the boss case) -------------------
	var single: Vector3 = spawner.ring_point(anchor, 0, 1, 0.0)
	_assert(single == anchor, "one slot is the anchor itself (the boss seat)")

	# --- negative control: the OLD flat XZ ring was off the shell -----------
	var planar: Array = []
	for i in range(COUNT):
		var ang: float = TAU * float(i) / float(COUNT)
		planar.append(anchor + Vector3(cos(ang) * ARC_M, 0.0, sin(ang) * ARC_M))
	var flat_off_shell := 0
	for p in planar:
		var want: float = PLANET_R + TerrainGen.terrain_height((p as Vector3).normalized(), TerrainGen.world_seed_bytes()) + ZoneSpawner.DEFAULT_SURFACE_LIFT
		if absf((p as Vector3).length() - want) > 1.0:
			flat_off_shell += 1
	_assert(flat_off_shell == COUNT,
		"negative control: the flat XZ ring leaves the shell (%d/%d slots off)" % [flat_off_shell, COUNT])
	var worst: float = 0.0
	for p in planar:
		worst = maxf(worst, absf((p as Vector3).length() - PLANET_R))
	_assert(worst > 5.0,
		"negative control: the flat ring is visibly airborne/underground (worst %.1f m)" % worst)

	print("HordeSurfaceRing: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)
