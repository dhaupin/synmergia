## probe_mount_seat_width.gd -- measure every mount model's saddle width.
##
## A seat is two numbers: how HIGH the pad is (`attachment_points.seat_driver`,
## the seat law's own input) and how WIDE the barrel is where the rider's knees
## straddle it. The height was authored in T159; the width is what the splay law
## reads, so it has to come off the MESH, not off a guess.
##
## For every mount record this walks the GLB's vertices and reports, in the
## model's own metres:
##   span_x        the whole model's lateral span (the widest point anywhere)
##   seat_span     the lateral span of the vertices within +-SEAT_BAND_M of the
##                 authored seat line -- the barrel the saddle sits on
##   knee_span     the widest lateral span in the band the rider's KNEES occupy
##                 (seat line -0.35 .. -0.10 m): the barrel the thighs straddle,
##                 and the number `seat_width_m` is authored from
##   top_y         the model's own height, so a seat line above it is visible
##
## Headless: it draws nothing, so it runs anywhere.
##
## Run: godot --headless --path game --script res://tests/probe_mount_seat_width.gd
extends SceneTree

const MountVisual = preload("res://entities/mount_visual.gd")

const SEAT_BAND_M: float = 0.08

## The authored width is read off the belly band, so the two agree inside
## one splay step -- a thigh cannot move by less than this and still read
## as a different stance.
const WIDTH_TOL_M: float = 0.06

var _passes: int = 0
var _fails: Array = []

var _ds = null


func _init() -> void:
	await process_frame
	await process_frame
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		print("FAIL no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()
	var rows: Array = []
	var all: Dictionary = _ds.get_all_mounts()
	for key in all.keys():
		var mount = all[key]
		var id := str(mount.get("id"))
		if mount.has_method("is_glider") and mount.is_glider():
			continue
		var rec = MountVisual.model_for(mount, _ds)
		if rec == null:
			rows.append([id, "no model", 0.0, 0.0, 0.0, 0.0])
			continue
		var seat_y := MountVisual.seat_height_of(rec)
		var m := _measure(rec, seat_y)
		rows.append([id, str(rec.get("asset_path")).get_file(), m.span_x, m.seat_span, m.back_span, m.top_y])
		print("%-24s %-30s span_x %5.2f  seat %.2f @ y %.2f  back %.2f  top %5.2f  (%d verts)" % [
			id, str(rec.get("asset_path")).get_file(), m.span_x, m.seat_span, seat_y, m.back_span, m.top_y, m.verts])
	print("")
	print("MARKDOWN")
	print("| mount | span_x | seat span @ seat line | belly span (-0.15) | top y |")
	print("|---|---|---|---|---|")
	for r in rows:
		print("| `%s` | %.2f | %.2f | %.2f | %.2f |" % [r[0], r[2], r[3], r[4], r[5]])
	print("")
	for key in all.keys():
		var mount = all[key]
		var id := str(mount.get("id"))
		# A sewn wing has no saddle to straddle: the glider family now authors
		# its model and a `grip` point, not a seat, so a probe that measures a
		# saddle is the wrong door for it.
		if mount.has_method("is_glider") and mount.is_glider():
			continue
		var rec = MountVisual.model_for(mount, _ds)
		if rec == null:
			# A record that authors NO model has no mesh to measure; one that
			# names a model must resolve it.
			if str(mount.get("model_path")).is_empty():
				continue
			_fail("%s: the named model resolves" % id)
			continue
		var seat_y := MountVisual.seat_height_of(rec)
		var m := _measure(rec, seat_y)
		_ok("%s: the model carries the authored seat line (top %.2f m, seat %.2f m)" % [id, m.top_y, seat_y],
			m.top_y >= seat_y - 0.02)
		var authored := float(rec.get("seat_width_m"))
		_ok("%s: authors a seat width" % id, authored > 0.0)
		_ok("%s: the authored width is the belly the rider straddles (%.3f m vs %.3f m)" % [id, authored, m.back_span],
			absf(authored - m.back_span) <= WIDTH_TOL_M)
	print("")
	print("MOUNT SEAT WIDTH: %d passed, %d failed" % [_passes, _fails.size()])
	quit(0 if _fails.is_empty() else 1)


func _measure(rec, seat_y: float) -> Dictionary:
	var packed = load(str(rec.get("asset_path")))
	var out := {"span_x": 0.0, "seat_span": 0.0, "back_span": 0.0, "top_y": 0.0, "verts": 0}
	if not (packed is PackedScene):
		return out
	var root_node := (packed as PackedScene).instantiate() as Node3D
	root.add_child(root_node)
	var min_x := INF
	var max_x := -INF
	var top := -INF
	var seat_max := 0.0
	var back_max := 0.0
	var count := 0
	var stack: Array = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		var xform: Transform3D = root_node.global_transform.affine_inverse() * mi.global_transform
		for s in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p: Vector3 = xform * v
				count += 1
				min_x = minf(min_x, p.x)
				max_x = maxf(max_x, p.x)
				top = maxf(top, p.y)
				if absf(p.y - seat_y) <= SEAT_BAND_M:
					seat_max = maxf(seat_max, absf(p.x))
				if absf(p.y - (seat_y - 0.15)) <= SEAT_BAND_M:
					back_max = maxf(back_max, absf(p.x))
	root_node.queue_free()
	out.span_x = maxf(max_x - min_x, 0.0)
	out.seat_span = seat_max * 2.0
	out.back_span = back_max * 2.0
	out.top_y = top
	out.verts = count
	return out


func _ok(what: String, cond: bool) -> void:
	if cond:
		_passes += 1
		print("  PASS %s" % what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_fails.append(what)
	print("  FAIL %s" % what)
