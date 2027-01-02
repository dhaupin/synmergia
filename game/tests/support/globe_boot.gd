## Shared globe-boot helper for live tests/probes (planar-retirement Step 5).
##
## The planar world_playable scene is retired; every live test boots the
## GLOBE (the open world) instead. This wraps the boot contract the globe
## receipts already use so the ports stay uniform:
##
##   var boot = load("res://tests/support/globe_boot.gd")
##   var globe = await boot.boot(self)          # self is the SceneTree
##   var player = boot.player(globe)
##   var world_root = boot.world_root(globe)
##   ...
##   await boot.teardown(globe)
##
## No class_name: tests load() it at runtime (script mode has no autoloads,
## and a parse-time class reference would fail the same way game scripts do).
extends RefCounted

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const WORLD_RECORD_DIR := "res://data/worlds/"
const BOOT_TIMEOUT_MS := 90000

## Instantiate the globe under `tree.root` and wait for the boot waves +
## the async mesh lane to settle. Returns the scene node (or null).
##
## THE WORLD IS NAMED. `world_id` is the record the scene boots
## (`data/worlds/world_<id>.tres`), and the globe installs that record's paving
## in its own boot -- so a probe that wants the shipped world passes "main" and
## one that measures the natural prototype shell passes "" (no world record, the
## documented natural law). A non-empty id that has no record REFUSES the boot
## by name: a probe may never measure an unnamed world and call it a world.
##
## The meta is set BEFORE the scene enters the tree because `_world_data()`
## reads it in `_ready` (the round-32 gap: hand-setting the meta in one probe
## was the only way to get the paving, so every other 100 m boot silently ran
## the natural ground).
static func boot(tree: SceneTree, radius: float = 100.0, world_id: String = "") -> Node:
	ProjectSettings.set_setting(RADIUS_SETTING, radius)
	if world_id != "":
		var record_path: String = WORLD_RECORD_DIR + "world_%s.tres" % world_id
		if load(record_path) == null:
			push_error("globe_boot: no world record for '%s' (%s) -- boot REFUSED (a probe may not boot an unnamed world)" % [world_id, record_path])
			return null
	var packed: PackedScene = load(GLOBE_SCENE)
	if packed == null or not packed.can_instantiate():
		push_error("globe_boot: %s failed to load" % GLOBE_SCENE)
		return null
	var globe := packed.instantiate()
	if world_id != "":
		globe.set_meta("world_id", world_id)
	tree.root.add_child(globe)
	var deadline: int = Time.get_ticks_msec() + BOOT_TIMEOUT_MS
	while not globe.has_meta("boot_waves_done_ms") and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	await drain(globe, tree)
	return globe


## The world id this globe booted under ("" = the natural shell, no record).
static func world_id(globe: Node) -> String:
	if globe == null or not is_instance_valid(globe):
		return ""
	return str(globe.get_meta("world_id", ""))


## The fully-flat paving the ground ACTUALLY carries, in metres at this
## globe's radius, read through the same accessor the flatten law uses.
static func paving_flat_m(globe: Node) -> float:
	if globe == null or not is_instance_valid(globe):
		return 0.0
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	return float(Gen.plaza_flat_full_ang()) * float(globe.get("planet_radius"))


## The natural law's own fully-flat paving in metres at this radius (the
## negative control a paved world is measured against).
static func natural_flat_m(globe: Node) -> float:
	if globe == null or not is_instance_valid(globe):
		return 0.0
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	return float(Gen.SPAWN_FLAT_FULL_ANG) * float(globe.get("planet_radius"))


## Back to the natural law (the documented no-world state). A named boot after
## this must install its own paving again, which is the point.
static func clear_paving() -> void:
	load("res://scenes/worlds/terrain_gen.gd").install_plaza_flat(0.0, 0.0)


## Wait for the async terrain mesh lane to finish before touching the world.
static func drain(globe: Node, tree: SceneTree) -> void:
	if globe == null or not is_instance_valid(globe):
		return
	var clipmap = globe.get("clipmap")
	var deadline: int = Time.get_ticks_msec() + BOOT_TIMEOUT_MS
	while clipmap != null and clipmap.has_method("mesh_pending") \
			and clipmap.mesh_pending() > 0 and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	await tree.process_frame


## The local player body (the globe anchors it on the scene node).
static func player(globe: Node) -> Node:
	if globe == null or not is_instance_valid(globe):
		return null
	return globe.get("player")


## The world_root the content builder parents placed props under.
static func world_root(globe: Node) -> Node:
	if globe == null or not is_instance_valid(globe):
		return null
	return globe.get("world_root")


## Drain the mesh lane, then free the scene cleanly.
static func teardown(globe: Node, tree: SceneTree) -> void:
	if globe == null or not is_instance_valid(globe):
		return
	await drain(globe, tree)
	globe.free()
