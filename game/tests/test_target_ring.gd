## test_target_ring.gd - round 99: the target ring READS at night, and the
## pale blob a night frame showed is NAMED.
##
## The defect this gate was written for: a live 800x450 night frame targeting a
## body at 13.4 m showed NO ring at all. Reading the builder found three
## reasons, and each has a leg here:
##
##   A. THE INK WAS TOO THIN FOR A DARK PLAIN. The ring is unshaded (a decal
##      must read at night), so its composed pixel is its albedo at the decal
##      alpha plus its emission, blended over the ground. Measured against the
##      grass lane's own night ground ((22,40,30), luma 0.131), the old ink
##      (0.22 alpha, glow 1.0) read 2.08x that ground; a decal needs about
##      2.3x to be seen on a dark field. The new ink is 0.30 alpha (the ceiling
##      the 0.3 decal law allows) with a 0.9..1.5 pulse (the sibling
##      `test_world_labels` glare ceiling), which reads 2.45x..2.58x.
##   B. THE BAND WAS A HAIRLINE. 16 % of the radius at a 1 m ring is 0.16 m of
##      ink; at 13 m that is two or three pixels. It is 22 % now, and the mesh
##      leg measures the inner radius it really built.
##   C. THE RING WAS NOT IN THE GROUND'S PLANE. The mesh is an annulus in local
##      XZ with +Y as its normal, and the world is a SPHERE: a ring rotated by
##      nothing is parallel to the ground only at the +Y pole, and everywhere
##      else it cuts into the terrain. `highlight_basis` maps the mesh's +Y to
##      the body's own radial up, and the leg drives a body OFF the pole to
##      prove the ring's plane follows the ground.
##
## The second half is a RECEIPT for the pale mint blob a night frame showed
## ~100 m out. What is PROVEN here: at an 800x450 frame and a 75 deg vertical
## FOV a 5.2 m tree crown at 100 m projects to ~15 px, a 0.6 m bush to ~2 px and
## a stone to ~1 px, so the blob's ~19 px is a canopy-sized object and cannot be
## a bush or a stone; and a live night frame of the ring at 21 m (round 99,
## `artifacts/look/round99/`) measured the ring's own brightest pixel at
## (32,177,95), SATURATED green, against the blob's (107,155,114), which is
## desaturated -- so the blob is NOT the target ring either.
##
## What this gate does NOT prove: WHICH family owns the blob. The projection
## narrows it to a canopy-sized object; nothing in it names the mesh, and no
## live server was reachable with that blob in frame. Treat the blob as an open
## look item, not a closed one.
##
## Run:
##   godot --headless --path game --script res://tests/test_target_ring.gd
extends SceneTree

const TargetScript = preload("res://core/targeting/targeting_manager.gd")
const TYPE_ENEMY := 2

## The frame the blob was measured in, and the camera the client uses.
const FRAME_H := 450
const FRAME_W := 800
const V_FOV_DEG := 75.0
## The blob's measured height in that frame (round 98 look lane).
const BLOB_PX := 19.0
const BLOB_DIST_M := 100.0

## The tree crown family's real extent: `crown` 1.1..2.0 times `canopy_h`
## 0.55..2.6 (prop_layer.TREE_SHAPE), so a grown canopy is 4.4..5.2 m across.
const CANOPY_M := 5.2
const BUSH_M := 0.6
const STONE_M := 0.45

var _checks := 0
var _fails := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	_ink_law()
	await _builder_law()
	_seat_law()
	_blob_id()
	_finish()


## --- A. THE INK READS ON THE NIGHT GROUND -------------------------------
func _ink_law() -> void:
	# The negative control FIRST: the ink this gate replaced must FAIL the floor,
	# or the floor is not the thing being graded.
	var old_ratio: float = TargetScript.ring_read_ratio(Color(0.2, 0.9, 0.3), 1.0, 0.22)
	_check(old_ratio < 2.3,
		"the OLD ink (0.22 alpha, glow 1.0) was below the night read floor (%.2fx ground)" % old_ratio)
	var low: float = TargetScript.ring_read_ratio(Color(0.2, 0.9, 0.3), TargetScript.HIGHLIGHT_PULSE_LOW)
	var high: float = TargetScript.ring_read_ratio(Color(0.2, 0.9, 0.3), TargetScript.HIGHLIGHT_PULSE_HIGH)
	_check(low >= 2.3,
		"the ring reads on a dark plain at the pulse's dimmest (%.2fx ground, floor 2.30x)" % low)
	_check(high >= low,
		"the pulse brightens, never dims (%.2fx -> %.2fx ground)" % [low, high])
	_check(high <= 4.0,
		"the ring is a decal, not a glare (%.2fx ground at its brightest, ceiling 4.00x)" % high)
	_check(TargetScript.HIGHLIGHT_ALPHA <= 0.3 and TargetScript.HIGHLIGHT_ALPHA >= 0.28,
		"the ink uses the whole decal allowance (alpha %.2f, law ceiling 0.30)" % TargetScript.HIGHLIGHT_ALPHA)
	_check(TargetScript.HIGHLIGHT_PULSE_HIGH <= 1.5,
		"the glow stays inside the sibling glare ceiling (%.2f, ceiling 1.50)" % TargetScript.HIGHLIGHT_PULSE_HIGH)
	_check(TargetScript.HIGHLIGHT_BAND >= 0.2,
		"the band is a readable width, not a hairline (%.2f of the radius)" % TargetScript.HIGHLIGHT_BAND)


## --- B/C. THE ONE RING, ITS BAND, AND ITS PLANE ------------------------
func _builder_law() -> void:
	var tm := root.get_node_or_null("TargetingManager")
	_check(tm != null, "the live targeting manager is in the tree")
	if tm == null:
		return
	tm._create_or_update_highlight_mesh(Vector3(1.0, 2.0, 3.0), Color(0.2, 0.9, 0.3), 1.0, TYPE_ENEMY)
	var mesh_one: Object = tm.get("_highlight_mesh")
	var mat_one: Object = tm.get("_highlight_material")
	var tween_one: Object = tm.get("_highlight_tween")
	await process_frame
	tm._create_or_update_highlight_mesh(Vector3(4.0, 5.0, 6.0), Color(0.2, 0.9, 0.3), 1.0, TYPE_ENEMY)
	await process_frame
	_check(mesh_one != null and mesh_one == tm.get("_highlight_mesh")
			and mat_one != null and mat_one == tm.get("_highlight_material")
			and tween_one != null and tween_one == tm.get("_highlight_tween"),
		"a repeated targeting update reuses ONE mesh, ONE material, ONE tween")

	var mesh_node: MeshInstance3D = tm.get("_highlight_mesh")
	var mesh: Mesh = mesh_node.mesh if mesh_node != null else null
	var inner: float = -1.0
	if mesh != null and mesh.get_surface_count() > 0:
		var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		# The inner rim is the smallest radius in the built ring.
		for v in verts:
			var r: float = Vector2(v.x, v.z).length()
			if inner < 0.0 or r < inner:
				inner = r
	var want_inner: float = 1.0 * (1.0 - TargetScript.HIGHLIGHT_BAND)
	_check(inner > 0.0 and absf(inner - want_inner) <= 0.01,
		"the built band is %.2f m of ink inside a 1.00 m ring (inner %.2f m, wanted %.2f m)" % [
			TargetScript.HIGHLIGHT_BAND, inner, want_inner])


## --- C. THE RING LIES IN THE GROUND'S PLANE ----------------------------
func _seat_law() -> void:
	# A body OFF the pole: the village sits near +Y, so a pole test would pass
	# even with no basis at all. This one is 45 degrees away.
	var body := Vector3(1.0, 1.0, 0.0).normalized() * 20000.0
	var basis: Basis = TargetScript.highlight_basis(body)
	var up: Vector3 = basis.y.normalized()
	_check(up.dot(body.normalized()) > 0.999,
		"the ring's normal is the body's own radial up (dot %.4f)" % up.dot(body.normalized()))
	var seat: Vector3 = TargetScript.highlight_seat(body)
	_check(seat.is_equal_approx(Vector3(body.x, body.y + TargetScript.HIGHLIGHT_LIFT, body.z)),
		"the ring sits at the body's contact point + %.2f m" % TargetScript.HIGHLIGHT_LIFT)
	# The plane check: the ring is perpendicular to the radial, i.e. tangent.
	var tangents: Array = [basis.x.normalized(), basis.z.normalized()]
	var flat := true
	for t in tangents:
		if absf((t as Vector3).dot(body.normalized())) > 0.001:
			flat = false
	_check(flat, "both ring tangents are square to the ground (a decal lies ON a slope)")


## --- THE PALE BLOB IS A TREE, NOT A MARKER ----------------------------
func _blob_id() -> void:
	var canopy_px: float = _project_px(CANOPY_M, BLOB_DIST_M)
	var bush_px: float = _project_px(BUSH_M, BLOB_DIST_M)
	var stone_px: float = _project_px(STONE_M, BLOB_DIST_M)
	print("  [blob] at %.0f m in an %dx%d frame: canopy %.1f px, bush %.1f px, stone %.1f px (measured blob %.0f px)" % [
		BLOB_DIST_M, FRAME_W, FRAME_H, canopy_px, bush_px, stone_px, BLOB_PX])
	_check(absf(canopy_px - BLOB_PX) <= 4.0,
		"the blob's %.0f px is a canopy's SCALE at that distance (%.1f px) -- which family owns it is OPEN" % [
			BLOB_PX, canopy_px])
	_check(bush_px < BLOB_PX - 8.0 and stone_px < bush_px,
		"a bush (%.1f px) or a stone (%.1f px) could not stand for the blob at that distance" % [
			bush_px, stone_px])


## A vertical extent in metres at `distance` -> pixels in the frame.
func _project_px(size_m: float, distance: float) -> float:
	var half_fov: float = deg_to_rad(V_FOV_DEG) * 0.5
	return size_m * float(FRAME_H) / (2.0 * distance * tan(half_fov))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("  ok    %s" % label)
	else:
		_fails += 1
		print("  FAIL  %s" % label)


func _finish() -> void:
	print("TargetRing: %d passed, %d failed" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
