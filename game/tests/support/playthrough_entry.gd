## The SceneTree entry every playthrough slice shares: it spawns the slice's
## Node runner (<slice>_runner.gd, derived from this script's own path) and lets
## the runner print the verdict and quit. The runner must be a Node, not this
## script -- see the harness header for why.
extends SceneTree

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/play")
	_run.call_deferred()

func _run() -> void:
	await process_frame
	await process_frame
	var runner_path: String = get_script().resource_path.replace(".gd", "_runner.gd")
	var Runner: GDScript = load(runner_path)
	if Runner == null:
		print("PLAYTHROUGH FAIL: could not load %s" % runner_path)
		quit(1)
		return
	var runner: Node = Runner.new()
	runner.name = "PlaythroughRunner"
	root.add_child(runner)
