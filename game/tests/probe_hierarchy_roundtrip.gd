## Round 9: the unwired data/roots/world/scope_hierarchy.tres record was cut.
## This probe keeps the standalone ScopeNode save/load roundtrip on a temp path.
extends SceneTree

const ScopeHierarchy = preload("res://core/frame/srv/scope_hierarchy.gd")
const ScopeNode = preload("res://core/frame/srv/scope_node.gd")

const Receipts = preload("res://tests/support/test_receipts.gd")
var _passes: int = 0
var _fails: int = 0


## A census is only useful if it says whether what it counted is right, so
## every probe here asserts the invariant it measures and exits non-zero when
## it does not hold. `Receipts.finish` also refuses a run with zero checks.
func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])

func _init() -> void:
	var hierarchy := ScopeHierarchy.new()
	var specs := [
		["world", "", "world/environment.tres"],
		["shard", "world", "../shard/environment.tres"],
		["instance", "shard", "../instance/environment.tres"],
		["player", "instance", "../player/environment.tres"],
	]
	var nodes: Array[ScopeNode] = []
	for spec in specs:
		var node := ScopeNode.new()
		node.name = spec[0]
		node.parent_name = spec[1]
		node.environment_path = spec[2]
		node.rules_overrides = {}
		nodes.append(node)
	hierarchy.nodes = nodes

	var path := "user://scope_hierarchy_roundtrip.tres"
	var save_err := ResourceSaver.save(hierarchy, path)
	print("save err: ", save_err)

	_check("the hierarchy saves", save_err == OK, "err=%d path=%s" % [save_err, path])
	var loaded: Resource = ResourceLoader.load(path)
	_check("the saved hierarchy loads back", loaded != null, "path=%s" % path)
	var lnodes = loaded.get("nodes") if loaded != null else []
	_check("every node survives the roundtrip", lnodes is Array and lnodes.size() == specs.size(),
		"loaded=%s authored=%d" % [str(lnodes.size() if lnodes is Array else -1), specs.size()])
	if lnodes is Array:
		for i in range(lnodes.size()):
			var n = lnodes[i]
			var has_script: bool = n != null and n.get_script() != null
			var want = specs[i] if i < specs.size() else ["", "", ""]
			print("  node[%d] script=%s name=%s parent=%s" % [i, has_script, n.get("name"), n.get("parent_name")])
			_check("node[%d] keeps its script" % i, has_script)
			_check("node[%d] keeps its name and parent" % i,
				str(n.get("name")) == str(want[0]) and str(n.get("parent_name")) == str(want[1]),
				"name=%s parent=%s" % [n.get("name"), n.get("parent_name")])
	_finish()


## This probe runs synchronously in `_init`, before the main loop exists, so
## `Engine.get_main_loop()` is still null there (the shared helper's quit is a
## no-op in that window and the engine then ticks forever). The receipt is
## printed here and quit goes through the instance.
func _finish() -> void:
	if _passes + _fails == 0:
		print("VACUOUS: probe_hierarchy_roundtrip ran zero checks")
		quit(2)
		return
	print("--- probe_hierarchy_roundtrip: %d passed, %d failed ---" % [_passes, _fails])
	quit(0 if _fails == 0 else 1)
