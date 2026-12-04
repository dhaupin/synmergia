## Ported from vant axolotl lib/brain.js
## ScopeHierarchy Resource: declared scope tree (nodes + validation).
## ScopeNode lives in scope_node.gd (standalone) because inner-class
## Resources cannot round-trip through ResourceSaver/ResourceLoader.
extends Resource

const ScopeNodeClass = preload("res://core/frame/srv/scope_node.gd")

@export var nodes: Array[ScopeNode] = []

func _validate() -> Array[String]:
	var errors: Array[String] = []
	var name_set := {}
	var root_count := 0

	for node in nodes:
		errors.append_array(ScopeNodeClass._validate_node(node))

		if node.name in name_set:
			errors.append("Duplicate scope name: '%s'" % node.name)
		name_set[node.name] = true

		if node.parent_name == "":
			root_count += 1

	if root_count != 1:
		errors.append("Hierarchy must have exactly one root (parent_name == ''), found %d" % root_count)

	for node in nodes:
		if node.parent_name != "" and not name_set.has(node.parent_name):
			errors.append("Scope '%s' references missing parent '%s'" % [node.name, node.parent_name])

	# Cycles: NOT a walk that starts at the roots. A node in a loop has a
	# parent, so no root traversal can ever reach it -- the old check only
	# fired on a hierarchy with zero roots (a two-node loop), which the root
	# count already refuses. A loop BESIDE a valid root sailed through and the
	# engine built a partial tree from it.
	#
	# The law: with exactly one root, every declared node must be REACHABLE
	# from it. A node that is not is either in a loop or orphaned, and its
	# parent chain says which (a name that repeats in the chain is the loop).
	# (Iterative, since GDScript does not allow nested func declarations.)
	if root_count == 1:
		var root_name := ""
		for node in nodes:
			if node.parent_name == "":
				root_name = node.name
				break
		var reached := {}
		var frontier: Array = [root_name]
		while not frontier.is_empty():
			var current: String = frontier.pop_back()
			if reached.has(current):
				continue
			reached[current] = true
			for child in nodes:
				if child.parent_name == current:
					frontier.append(child.name)
		var reported := {}
		for node in nodes:
			if reached.has(node.name):
				continue
			var chain := {}
			var walk: String = node.name
			var steps: int = nodes.size() + 1
			while walk != "" and steps > 0:
				if chain.has(walk):
					break
				chain[walk] = true
				var parent := ""
				for other in nodes:
					if other.name == walk:
						parent = other.parent_name
						break
				walk = parent
				steps -= 1
			if walk != "" and chain.has(walk):
				if not reported.has(walk):
					reported[walk] = true
					errors.append("Cycle detected in hierarchy through '%s'" % walk)
			else:
				errors.append("Scope '%s' is not reachable from the root '%s'" % [node.name, root_name])

	return errors

func _get_environment_full_path(base_dir: String, node: ScopeNode) -> String:
	return base_dir.path_join(node.environment_path)

func _check_environment_paths(base_dir: String) -> Array[String]:
	var errors: Array[String] = []
	for node in nodes:
		var full_path: String = _get_environment_full_path(base_dir, node)
		if not ResourceLoader.exists(full_path):
			errors.append("Environment file not found for scope '%s': '%s'" % [node.name, full_path])
	return errors
