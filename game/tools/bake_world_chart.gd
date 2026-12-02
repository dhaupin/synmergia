## bake_world_chart.gd - bake the full-map terrain chart ONCE, for every player.
##
## The chart is a pure function of (world seed, terrain RULESET_VERSION,
## resolution) -- see ui/components/world_chart.gd. Baking it here puts a
## PNG in `game/data/maps/` that ships with the client, so opening the
## map in game paints nothing and is instant; the runtime generator only
## runs for a seed with no shipped bake (and then caches itself).
##
## Run it after ANY change to the terrain law or the seed, then commit
## the PNG (and its .import) it writes:
##
##   godot --headless --path game --script res://tools/bake_world_chart.gd
##   godot --headless --path game --import
##
## The file name carries the ruleset version and a seed tag, so a stale
## chart is never served: `WorldMap` simply will not find it and bakes.
extends SceneTree

const WorldChart = preload("res://ui/components/world_chart.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(WorldChart.BAKED_DIR))
	var seed_bytes: PackedByteArray = TerrainGen.world_seed_bytes()
	if seed_bytes.size() == 0:
		printerr("bake_world_chart: no world seed; nothing to bake")
		quit(1)
		return
	var sig := WorldChart.signature(seed_bytes, WorldChart.SIZE)
	var path := WorldChart.baked_path(sig)
	var started: int = Time.get_ticks_msec()
	var img: Image = await WorldChart.build(self, seed_bytes, WorldChart.SIZE)
	if img == null or img.is_empty():
		printerr("bake_world_chart: the terrain law produced no image")
		quit(1)
		return
	var err: int = img.save_png(ProjectSettings.globalize_path(path))
	if err != OK:
		printerr("bake_world_chart: save failed (%d) for %s" % [err, path])
		quit(1)
		return
	var size: int = 0
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		size = f.get_length()
		f.close()
	print("baked %s (%d x %d, %d bytes, %d ms)" % [
		path, img.get_width(), img.get_height(), size, Time.get_ticks_msec() - started])
	quit(0)
