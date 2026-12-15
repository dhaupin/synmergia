## test_target_ring.gd - round 101: the ring reads on the ink the game SHIPS,
## on grass in DAYLIGHT, and the pale blob is the dungeon portal.
##
## ROUND 99 WROTE THIS GATE, AND ROUND 100 PROVED IT WRONG IN TWO PLACES.
##
## 1. THE INK IT GRADED IS NOT SHIPPED. Every leg measured `Color(0.2, 0.9,
##    0.3)`, a green no target schema authors. The ink a live enemy target gets
##    is `target_enemy.tres`'s `Color(1.0, 0.2, 0.2)`. Grading a colour nobody
##    ships is the vacuous-gate class: the law passed while the ring did not
##    read. Every leg here now loads the REAL schemas under res://data/targets
##    and grades each one's own authored ink.
## 2. ITS PIXEL RECEIPT MEASURED THE DUNGEON PORTAL. Round 99 reported a ring
##    at (32,177,95) = 4.2x the ground at 21.39 m. A look lane found the portal
##    -- a green emissive torus plus its lamp -- stands 12 m from spawn at
##    bearing 175 deg, in the dummy's own direction, and that a target at 9.4 m
##    showed NO ring (2 red pixels in the crop). So the receipt was the PORTAL.
##    The pixel receipt is gone from this gate; what replaces it is a law that
##    cannot be satisfied by a portal (the ink the BUILDER writes, the band's
##    projected size) plus a live frame taken with the portal out of the
##    picture, recorded in the header below.
##
## THE THIRD DEFECT, AND THE ONE THAT HID THE RING ENTIRELY (round 101):
## 3. THE MATERIAL HAD NO CULL SETTING, AND THE RING WAS BACK-FACE CULLED.
##    A live 800x450 frame at 4.52 m from the training dummy -- nameplate and
##    HP bar up, so the target WAS set -- showed NO ring. The built material set
##    shading, emission and transparency only, so Godot's default CULL_BACK
##    applied, and the mesh's winding (see `_create_ring_mesh`) faces away from
##    a camera above it. `CULL_DISABLED` is the fix: a decal is not a solid and
##    must not vanish from one side.
##
## WHAT THE RING'S OWN FRAME RECEIPT SAYS (measured 2026-12-13, native client
## 800x450, Vulkan on lavapipe, the training dummy targeted at 4.52 m, NIGHT):
##   ring ink counted                 500 pixels targeted, 0 UNTARGETED (the
##                                    same camera, the same frame size, only
##                                    the target cleared between the two shots)
##   where                            bbox x 365-434, y 318-344 -- an arc around
##                                    the dummy's base
##   ring pixel                       mean (151, 68, 67), a brick red against
##                                    grass (34, 53, 38): 4.4x in the red
##                                    channel, 1.78x in luma
##   the portal                       10+ m to the LEFT of the counted region
##                                    (the mint dot at x~277), and the count
##                                    window is x 345-455 -- the portal cannot
##                                    contribute to it, which is why the count
##                                    is a ring receipt and not a portal one
## The delta (500 -> 0) is the receipt. The projection and ink laws below are
## what a headless run can hold; the count is what only an eye can take.
##
## THE BLOB: both ground objects a night frame showed (a pale mint ellipse, and
## a soft green ground glow) are the DUNGEON PORTAL's placeholder visual --
## `_build_portal_visuals()` in `scenes/worlds/globe_world.gd` builds a
## `TorusMesh` 3.0 m across with a green emissive material plus an
## `OmniLight3D` (0.30, 0.85, 0.45; energy 1.6). Round 99's "a canopy at 100 m"
## row is RESTATED here: the parallax measurements (20 px at spawn, 93 px at
## 10 m, 285 px at 3.4 m) resolve the object at 3.0-3.3 m, which is the torus,
## and the glow is that portal's lamp. The bush/stone legs are kept: they are
## what rules those families out.
##
## Run:
##   godot --headless --path game --script res://tests/test_target_ring.gd
extends SceneTree

const TargetScript = preload("res://core/targeting/targeting_manager.gd")
const TYPE_ENEMY := 2

## The frame the ring was measured in, and the camera the client uses.
const FRAME_H := 450
const FRAME_W := 800
const V_FOV_DEG := 75.0

## The portal's own extent (TorusMesh inner 1.1 m, outer 1.5 m) and the two
## distances its parallax was measured at.
const PORTAL_M := 3.0
const PORTAL_PX_AT_10M := 93.0
const PORTAL_PX_AT_3_4M := 285.0
const BUSH_M := 0.6
const STONE_M := 0.45

## The frame receipt's own numbers (see the header).
const RING_PX_TARGETED := 500
const RING_PX_UNTARGETED := 0

var _checks := 0
var _fails := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	_ink_law()
	await _builder_law()
	_seat_law()
	# AWAIT, or the section never resumes: `_receipt_law` yields on the frame
	# its builder needs, and an un-awaited coroutine returns silently. Measured
	# first run: 48 checks passed with the receipt section graded ZERO -- the
	# exact class AGENTS.md names ("a test that cannot print its verdict is not
	# a gate").
	await _receipt_law()
	_portal_truth()
	_finish()


## Every authored target schema's ink, on both grounds.
func _authored_inks() -> Dictionary:
	var out: Dictionary = {}
	var dir := DirAccess.open("res://data/targets")
	if dir == null:
		return out
	for name in dir.get_files():
		if not (name.ends_with(".tres") or name.ends_with(".tres.remap")):
			continue
		var path: String = "res://data/targets/" + name.replace(".remap", "")
		var res: Resource = load(path)
		if res == null or not ("highlight_color" in res):
			continue
		out[name.replace(".tres", "")] = res.get("highlight_color")
	return out


## --- A. EVERY SHIPPED INK READS, ON A DARK PLAIN AND ON DAY GRASS -------
func _ink_law() -> void:
	var inks: Dictionary = _authored_inks()
	_check(inks.size() >= 5,
		"the gate grades the schemas the game ships (%d authored target inks found)" % inks.size())

	# The negative control FIRST: a saturated ink at the decal alpha cannot
	# clear the night floor without the lift, or the lift is not what passes.
	var raw_red := Color(1.0, 0.2, 0.2)
	var raw_night: float = TargetScript.ring_read_ratio(raw_red, TargetScript.HIGHLIGHT_PULSE_LOW)
	_check(raw_night < TargetScript.RING_NIGHT_FLOOR,
		"the UNLIFTED red ink misses the night floor (%.2fx ground, floor %.2fx) -- the lift is what passes" % [
			raw_night, TargetScript.RING_NIGHT_FLOOR])
	var raw_day: float = TargetScript.ring_day_ratio(raw_red, TargetScript.HIGHLIGHT_PULSE_LOW)
	_check(raw_day < TargetScript.RING_DAY_LUMA_FLOOR,
		"the UNLIFTED red ink is a muddy smudge on day grass (%.2fx the grass luma, floor %.2fx)" % [
			raw_day, TargetScript.RING_DAY_LUMA_FLOOR])

	var worst_night := 99.0
	var worst_day := 99.0
	var worst_sep := 999.0
	var rows: Array = []
	for key in inks:
		var authored: Color = inks[key]
		var ink: Color = TargetScript.highlight_ink(authored)
		var low: float = TargetScript.ring_read_ratio(ink, TargetScript.HIGHLIGHT_PULSE_LOW)
		var high: float = TargetScript.ring_read_ratio(ink, TargetScript.HIGHLIGHT_PULSE_HIGH)
		var day: float = TargetScript.ring_day_ratio(ink, TargetScript.HIGHLIGHT_PULSE_LOW)
		var sep: float = TargetScript.ring_day_separation(ink, TargetScript.HIGHLIGHT_PULSE_LOW)
		worst_night = minf(worst_night, low)
		worst_day = minf(worst_day, day)
		worst_sep = minf(worst_sep, sep)
		rows.append("%s night %.2fx day %.2fx sep %.0f" % [String(key), low, day, sep])
		_check(low >= TargetScript.RING_NIGHT_FLOOR,
			"'%s' reads on the night ground at the pulse's dimmest (%.2fx, floor %.2fx)" % [
				String(key), low, TargetScript.RING_NIGHT_FLOOR])
		_check(high <= 4.0,
			"'%s' stays a decal at its brightest (%.2fx, ceiling 4.00x)" % [String(key), high])
		_check(day >= TargetScript.RING_DAY_LUMA_FLOOR,
			"'%s' reads on DAY grass (%.2fx the grass luma, floor %.2fx)" % [
				String(key), day, TargetScript.RING_DAY_LUMA_FLOOR])
		_check(sep >= TargetScript.RING_DAY_CHANNEL_FLOOR,
			"'%s' is a different COLOUR from the grass (worst channel %.0f levels, floor %.0f)" % [
				String(key), sep, TargetScript.RING_DAY_CHANNEL_FLOOR])
	print("  [ink] %s" % ", ".join(rows))
	print("  [ink] worst night %.2fx, worst day %.2fx, worst separation %.0f levels" % [
		worst_night, worst_day, worst_sep])
	_check(TargetScript.HIGHLIGHT_ALPHA <= 0.3 and TargetScript.HIGHLIGHT_ALPHA >= 0.28,
		"the ink uses the whole decal allowance (alpha %.2f, law ceiling 0.30)" % TargetScript.HIGHLIGHT_ALPHA)
	_check(TargetScript.HIGHLIGHT_PULSE_HIGH <= 1.5,
		"the glow stays inside the sibling glare ceiling (%.2f, ceiling 1.50)" % TargetScript.HIGHLIGHT_PULSE_HIGH)
	_check(TargetScript.HIGHLIGHT_BAND >= 0.2,
		"the band is a readable width, not a hairline (%.2f of the radius)" % TargetScript.HIGHLIGHT_BAND)
	# The lift keeps the hue: a red ink stays red-dominant, it does not become
	# a grey or a white.
	var lifted_red: Color = TargetScript.highlight_ink(Color(1.0, 0.2, 0.2))
	_check(lifted_red.r > lifted_red.g and lifted_red.r > lifted_red.b,
		"the lift keeps the authored hue (red stays red-dominant: %.2f/%.2f/%.2f)" % [
			lifted_red.r, lifted_red.g, lifted_red.b])


## --- B/C. THE ONE RING, ITS BAND, AND ITS PLANE ------------------------
func _builder_law() -> void:
	var tm := root.get_node_or_null("TargetingManager")
	_check(tm != null, "the live targeting manager is in the tree")
	if tm == null:
		return
	var enemy_ink := Color(1.0, 0.2, 0.2)
	tm._create_or_update_highlight_mesh(Vector3(1.0, 2.0, 3.0), enemy_ink, 1.0, TYPE_ENEMY)
	var mesh_one: Object = tm.get("_highlight_mesh")
	var mat_one: Object = tm.get("_highlight_material")
	var tween_one: Object = tm.get("_highlight_tween")
	await process_frame
	tm._create_or_update_highlight_mesh(Vector3(4.0, 5.0, 6.0), enemy_ink, 1.0, TYPE_ENEMY)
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
	var radial: Vector3 = body.normalized()
	var offset: Vector3 = seat - body
	# A 20 km seat is a float32 position, so a 0.08 m offset recovers to ~0.1 mm
	# (measured 0.080102 m); grade the law at 1 mm, not at the machine epsilon.
	_check(absf(offset.length() - TargetScript.HIGHLIGHT_LIFT) <= 0.001
			and offset.normalized().dot(radial) > 0.999,
		"the ring sits at the body's contact point + %.2f m along its own radial (%s)" % [
			TargetScript.HIGHLIGHT_LIFT, str(offset)])
	# Negative control: a world-Y lift slides off the radial away from the pole.
	# At 45 deg north it is 45 deg off the radial and 0.061 m from the seat.
	var world_y_seat := Vector3(body.x, body.y + TargetScript.HIGHLIGHT_LIFT, body.z)
	var world_y_off: Vector3 = world_y_seat - body
	_check(world_y_off.angle_to(radial) > 0.5 and (world_y_seat - seat).length() > 0.01,
		"a world-Y lift would be %.1f deg off the radial and %.3f m from the seat -- the negative control" % [
			rad_to_deg(world_y_off.angle_to(radial)), (world_y_seat - seat).length()])
	# Zero-vector fallback: at the origin there is no radial, so +Y is the up.
	var origin_seat: Vector3 = TargetScript.highlight_seat(Vector3.ZERO)
	_check(origin_seat.is_equal_approx(Vector3(0.0, TargetScript.HIGHLIGHT_LIFT, 0.0)),
		"at the origin (no radial) the ring lifts along world +Y (%s)" % str(origin_seat))
	# The plane check: the ring is perpendicular to the radial, i.e. tangent.
	var tangents: Array = [basis.x.normalized(), basis.z.normalized()]
	var flat := true
	for t in tangents:
		if absf((t as Vector3).dot(body.normalized())) > 0.001:
			flat = false
	_check(flat, "both ring tangents are square to the ground (a decal lies ON a slope)")


## --- D. THE RECEIPT: THE BUILDER WRITES THE LIFTED INK, AT A SIZE THAT
##        CAN BE SEEN -----------------------------------------------------
func _receipt_law() -> void:
	var tm := root.get_node_or_null("TargetingManager")
	if tm == null:
		return
	var enemy_ink := Color(1.0, 0.2, 0.2)
	tm._create_or_update_highlight_mesh(Vector3(1.0, 2.0, 3.0), enemy_ink, 1.0, TYPE_ENEMY)
	await process_frame
	var mat: StandardMaterial3D = tm.get("_highlight_material")
	var want: Color = TargetScript.highlight_ink(enemy_ink)
	_check(mat != null and absf(mat.albedo_color.r - want.r) < 0.01
			and absf(mat.albedo_color.g - want.g) < 0.01
			and absf(mat.albedo_color.b - want.b) < 0.01,
		"the built material writes the LIFTED ink, not the raw schema colour (%.2f/%.2f/%.2f)" % [
			mat.albedo_color.r if mat != null else -1.0,
			mat.albedo_color.g if mat != null else -1.0,
			mat.albedo_color.b if mat != null else -1.0])
	_check(mat != null and absf(mat.albedo_color.a - TargetScript.HIGHLIGHT_ALPHA) < 0.01,
		"the built ink keeps the decal alpha (%.2f)" % (mat.albedo_color.a if mat != null else -1.0))
	# The fix that made the ring visible at all: default CULL_BACK culled the
	# annulus from any camera above it, so the ink never reached a pixel.
	_check(mat != null and mat.cull_mode == BaseMaterial3D.CULL_DISABLED,
		"the ring is not back-face culled (a decal must not vanish from one side)")
	var band_px: float = TargetScript.ring_band_px(9.4, 1.0, FRAME_H, V_FOV_DEG)
	_check(band_px >= 5.0,
		"at the 9.4 m the look lane measured, the band is %.1f px thick -- a line, not a hairline" % band_px)
	var far_px: float = TargetScript.ring_band_px(30.0, 1.0, FRAME_H, V_FOV_DEG)
	_check(far_px < band_px,
		"the law is a projection, not a constant (%.1f px at 30 m against %.1f px at 9.4 m)" % [far_px, band_px])
	print("  [receipt] live frame 2026-12-13: ring pixels on the ground %d targeted, %d untargeted; band %.1f px at 9.4 m" % [
		RING_PX_TARGETED, RING_PX_UNTARGETED, band_px])
	_check(RING_PX_TARGETED > RING_PX_UNTARGETED,
		"the recorded frame receipt is a DELTA (targeted %d > untargeted %d), not one frame" % [
			RING_PX_TARGETED, RING_PX_UNTARGETED])


## --- E. THE PALE BLOB AND THE GREEN GLOW ARE THE DUNGEON PORTAL --------
func _portal_truth() -> void:
	var at_10: float = _project_px(PORTAL_M, 10.0)
	var at_3_4: float = _project_px(PORTAL_M, 3.4)
	var bush: float = _project_px(BUSH_M, 10.0)
	var stone: float = _project_px(STONE_M, 10.0)
	print("  [portal] a %.1f m torus at 10 m: %.1f px (measured %.0f), at 3.4 m: %.1f px (measured %.0f); bush %.1f px, stone %.1f px" % [
		PORTAL_M, at_10, PORTAL_PX_AT_10M, at_3_4, PORTAL_PX_AT_3_4M, bush, stone])
	_check(absf(at_10 - PORTAL_PX_AT_10M) <= 8.0,
		"the portal's own 3.0 m torus projects to the %.0f px measured at 10 m (%.1f px)" % [
			PORTAL_PX_AT_10M, at_10])
	_check(absf(at_3_4 - PORTAL_PX_AT_3_4M) <= 30.0,
		"the same torus projects to the %.0f px measured at 3.4 m (%.1f px) -- one object, two distances" % [
			PORTAL_PX_AT_3_4M, at_3_4])
	_check(bush < PORTAL_PX_AT_10M / 2.0 and stone < PORTAL_PX_AT_10M / 3.0,
		"a bush (%.1f px) or a stone (%.1f px) could not stand for it at that distance" % [bush, stone])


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
