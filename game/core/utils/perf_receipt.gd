## PerfReceipt -- the ONE performance table (R0 of labs/OPTIMIZATION_NIGHT.md).
##
## Every perf round quotes numbers from here, so the field names and their units
## live in one place: the HTTP door's `/health` block, the in-page `perf` hook,
## and `test_perf_receipt` all read `PerfReceipt.block()`. A second copy of this
## dict is how two instruments start reporting different "fps".
##
## WHAT A HEADLESS HOST CAN HONESTLY SAY: it runs the dummy renderer, so
## draw_calls / primitives / video_mem_mb are 0 there. That is an answer about a
## machine with no GPU, not a failure -- the browser read (`play.mjs perf`) is
## the receipt for those fields, and the structural bill (`draw_bill`) is the
## part a headless probe can prove, because it is the same number everywhere.
extends RefCounted
class_name PerfReceipt

const BYTES_MB: float = 1048576.0


## The runtime counters every host reports. Units: ms, MB, counts.
static func block() -> Dictionary:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	return {
		"fps": int(fps),
		"frame_ms": snapped(1000.0 / fps, 0.01) if fps > 0.0 else 0.0,
		"memory_mb": snapped(Performance.get_monitor(Performance.MEMORY_STATIC) / BYTES_MB, 0.01),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snapped(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / BYTES_MB, 0.01),
	}


## The draw bill a scene OWNS, counted structurally. A MultiMesh is one draw per
## surface, so instances are reported beside batches: a family that drops its
## batch turns 1 batch into N meshes and the mesh count moves, which is the
## regression this measures.
static func draw_bill(scene_root: Node) -> Dictionary:
	var meshes: int = 0
	var multimeshes: int = 0
	var instances: int = 0
	var nodes: int = 0
	var materials: Dictionary = {}
	if scene_root == null or not is_instance_valid(scene_root):
		return {"nodes": 0, "meshes": 0, "multimeshes": 0, "multimesh_instances": 0, "materials": 0}
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		nodes += 1
		for c in n.get_children():
			stack.append(c)
		if n is MultiMeshInstance3D:
			multimeshes += 1
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			if mm != null:
				instances += mm.instance_count
				# A MultiMeshInstance3D is a GeometryInstance3D, not a MeshInstance3D:
				# the mesh belongs to the MultiMesh, and reading `.mesh` off the node
				# is a runtime error, not a null.
				_collect_surface_materials(materials, mm.mesh)
			_collect_material(materials, (n as MultiMeshInstance3D).material_override)
		elif n is MeshInstance3D:
			# A MeshInstance3D with NO mesh draws nothing (a visual group root
			# whose own mesh was folded into a sibling batch keeps its children
			# and counts as a node, never as a draw).
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			meshes += 1
			_collect_material(materials, mi.material_override)
			_collect_surface_materials(materials, mi.mesh)
	return {
		"nodes": nodes,
		"meshes": meshes,
		"multimeshes": multimeshes,
		"multimesh_instances": instances,
		"materials": materials.size(),
	}


static func _collect_material(bucket: Dictionary, mat: Material) -> void:
	if mat != null:
		bucket[mat.get_instance_id()] = true


static func _collect_surface_materials(bucket: Dictionary, mesh: Mesh) -> void:
	if mesh == null:
		return
	for i in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(i)
		_collect_material(bucket, mat)


## One line per field, so a round's note can quote the block verbatim and a
## diff between two rounds reads as a diff of lines.
static func format_block(d: Dictionary, prefix: String = "[perf]") -> String:
	var keys: Array = d.keys()
	keys.sort()
	var lines: PackedStringArray = []
	for k in keys:
		lines.append("%s %s=%s" % [prefix, str(k), str(d[k])])
	return "\n".join(lines)
