## test_river_water_features -- the river's two edge features, as DATA (#187,
## #188) and as gates.
##
## #188: the delta's foam band. The fan's width and the foam's width come from
## ONE call (`WaterKit.corridor_flare_k`), so "change the flare, the foam
## follows" is structural. The record's `foam_width_k` is the only knob and 0
## draws no foam at all.
##
## #187: the waterfall. The drop per segment is the river law's own
## `RiverSpec.drops`, carried to the renderer on the volume as
## `corridor_drops`; `WaterKit.fall_segments` is the ONE place the threshold
## (`TerrainGen.WATERFALL_MIN_DROP`, the seam mask's constant) is applied, so
## the drawn fall cannot sit at a different node than the painted seam. The
## ribbon is split over those segments and `build_falls` draws the vertical
## face + spray.
##
## Both are PAINT: a missing or malformed record refuses the whole look
## (no fan, no falls) rather than drawing a second catalog's numbers.
##
## Run: godot --headless --path . --script res://tests/test_river_water_features.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WaterKit = preload("res://core/world/water_kit.gd")
const VolScript = preload("res://core/schemas/ocean_volume.gd")
const FeatureScript = preload("res://core/schemas/water_feature_data.gd")

const RECORD_PATH: String = "res://data/balance/water_features.tres"
var SEED_BYTES: PackedByteArray = PackedByteArray([7, 11, 13, 17])

var _ok: bool = true


func _init() -> void:
	_record_legs()
	_flare_and_foam_legs()
	_falls_legs()
	quit(0 if _ok else 1)


## 1. THE RECORD: authored once, and every refusal named.
func _record_legs() -> void:
	var rec = load(RECORD_PATH)
	_ok = _check("the river-features record is authored", rec is FeatureScript) and _ok
	if not (rec is FeatureScript):
		return
	_ok = _check("the authored record validates", rec.is_valid()) and _ok
	_ok = _check("the record declares its own id (%s)" % rec.id, rec.id == FeatureScript.DATA_ID) and _ok
	# THE DELTA IS DERIVED FROM THE RECORD: the flare the geometry fans with is
	# written down once.
	_ok = _check("the authored delta flares (%.2f from %.2f of the path)" % [
		rec.mouth_flare, rec.mouth_flare_from_t], rec.mouth_flare > 1.0) and _ok

	# THE REFUSALS, by name: a narrowing flare, a flare start outside the path,
	# a foam band that cannot be honoured, an invisible paint.
	_ok = _check("a flare below 1.0 is refused", _refused_by(rec, "mouth_flare", 0.5, "narrows")) and _ok
	_ok = _check("a flare start of 1.0 is refused", _refused_by(rec, "mouth_flare_from_t", 1.0, "inside the path")) and _ok
	_ok = _check("a zero foam band is refused", _refused_by(rec, "foam_width_k", 0.0, "foam_width_k")) and _ok
	_ok = _check("a zero foam alpha is refused", _refused_by(rec, "foam_alpha", 0.0, "foam_alpha")) and _ok
	_ok = _check("a zero fall face depth is refused", _refused_by(rec, "fall_face_depth_k", 0.0, "fall_face_depth_k")) and _ok
	# THE SHELF IS A LOOK THRESHOLD, and 1.0 would call the river's ordinary
	# descent a fall -- refused by name, not silently clamped.
	_ok = _check("a shelf factor of 1.0 is refused (it calls the ordinary descent a fall)",
		_refused_by(rec, "fall_shelf_k", 1.0, "fall_shelf_k")) and _ok
	_ok = _check("the authored shelf is above 1.0 (%.2f)" % rec.fall_shelf_k,
		float(rec.fall_shelf_k) > 1.0) and _ok
	_ok = _check("a spray card with no reach is refused", _refused_by(rec, "fall_spray_radius_k", 0.0, "fall_spray_radius_k")) and _ok
	_ok = _check("a blank id is refused", _refused_by(rec, "id", "", "no id")) and _ok
	# install() is the one door: a bad copy must not replace a good one.
	var good = rec.duplicate()
	var bad = rec.duplicate()
	bad.mouth_flare = 0.2
	FeatureScript.install(good)
	var kept: bool = FeatureScript.install(bad) == false \
		and FeatureScript.current() != null \
		and is_equal_approx(float(FeatureScript.current().mouth_flare), float(good.mouth_flare))
	_ok = _check("a refused install leaves the previous record in force", kept) and _ok
	FeatureScript.clear()
	_ok = _check("clear() leaves no record to draw with", FeatureScript.current() == null) and _ok


## 2. THE DELTA AND THE FOAM: one law, derived width.
func _flare_and_foam_legs() -> void:
	var n: int = 21
	_ok = _check("no flare before the authored start",
		is_equal_approx(WaterKit.corridor_flare_k(int(0.5 * (n - 1)), n, 2.6, 0.8), 1.0)) and _ok
	_ok = _check("the mouth reaches the authored flare",
		is_equal_approx(WaterKit.corridor_flare_k(n - 1, n, 2.6, 0.8), 2.6)) and _ok
	_ok = _check("a flare of 1.0 fans nothing",
		is_equal_approx(WaterKit.corridor_flare_k(n - 1, n, 1.0, 0.8), 1.0)) and _ok
	# THE FOAM FOLLOWS THE FLARE: no width without a fan, and a wider fan is a
	# wider band. This is the probe leg #188 asks for.
	var none: float = WaterKit.corridor_foam_uv(1.0, 0.9)
	var narrow: float = WaterKit.corridor_foam_uv(1.6, 0.9)
	var wide: float = WaterKit.corridor_foam_uv(2.6, 0.9)
	_ok = _check("a flat mouth has no foam band (%.4f)" % none, is_zero_approx(none)) and _ok
	_ok = _check("the foam band widens with the flare (%.4f -> %.4f)" % [narrow, wide],
		narrow > 0.0 and wide > narrow) and _ok
	# The band is a share of the half width, so it saturates at the centre (0.5);
	# below that, the record's knob is the scale.
	_ok = _check("the record's foam_width_k scales it (%.4f vs %.4f)" % [
		WaterKit.corridor_foam_uv(2.6, 0.4), WaterKit.corridor_foam_uv(2.6, 0.7)],
		WaterKit.corridor_foam_uv(2.6, 0.7) > WaterKit.corridor_foam_uv(2.6, 0.4)) and _ok
	# In meters, at a node: zero before the fan, positive inside it.
	var r: float = 20000.0
	var ang: float = 0.004
	_ok = _check("no foam half width before the fan",
		is_zero_approx(WaterKit.corridor_foam_half_m(r, ang, int(0.5 * (n - 1)), n, 2.6, 0.8, 0.9))) and _ok
	_ok = _check("a foam half width at the mouth (%.2f m)" % WaterKit.corridor_foam_half_m(r, ang, n - 1, n, 2.6, 0.8, 0.9),
		WaterKit.corridor_foam_half_m(r, ang, n - 1, n, 2.6, 0.8, 0.9) > 1.0) and _ok


## 3. THE FALLS: the river law's own drops, one threshold, a split ribbon.
func _falls_legs() -> void:
	var defs: Array = TerrainGen.river_corridor_defs(SEED_BYTES)
	_ok = _check("the carved rivers carry their drops (%d rivers)" % defs.size(), defs.size() >= 1) and _ok
	if defs.is_empty():
		return
	var rd: Dictionary = defs[0]
	var path: PackedVector3Array = rd["path"]
	var drops: PackedFloat32Array = rd.get("drops", PackedFloat32Array())
	var n: int = path.size()
	# THE SOURCE: the drops are the path's own segments, not a second ladder.
	_ok = _check("one drop per path segment (%d / %d)" % [drops.size(), n - 1],
		drops.size() == n - 1) and _ok
	# THE THRESHOLD IS THE SEAM'S: same constant, so the drawn fall and the
	# painted seam agree on which segment falls.
	var thresh: float = TerrainGen.WATERFALL_MIN_DROP
	var segs: PackedInt32Array = WaterKit.fall_segments(drops, thresh)
	var brute: PackedInt32Array = PackedInt32Array()
	for i in drops.size():
		if drops[i] >= thresh:
			brute.append(i)
	_ok = _check("fall_segments is exactly the river law's own drops (%d of %d segments)" % [
		segs.size(), drops.size()], segs == brute) and _ok
	var real_falls: int = segs.size()
	# A river with no fall draws nothing: the negative control.
	_ok = _check("no drops means no falls", WaterKit.fall_segments(PackedFloat32Array([0.0, 0.1, 0.4]), thresh).is_empty()) and _ok
	_ok = _check("a drop below the threshold is not a fall",
		WaterKit.fall_segments(PackedFloat32Array([thresh - 0.01]), thresh).is_empty()) and _ok
	_ok = _check("a drop at the threshold is a fall",
		WaterKit.fall_segments(PackedFloat32Array([thresh]), thresh) == PackedInt32Array([0])) and _ok
	# THE SHIPPED SEED ACTUALLY FALLS. The count is printed below, but a seed
	# whose rivers never reached the threshold would ship the whole feature and
	# never draw it, and a print cannot fail. This is the leg that says the
	# game has a waterfall in it.
	_ok = _check("the shipped seed's rivers fall (%d of %d segments)" % [real_falls, drops.size()],
		real_falls >= 1) and _ok

	var vol = VolScript.new()
	vol.id = str(rd["id"])
	vol.floor_is_radial = true
	vol.corridor_path = path
	vol.corridor_bed = rd["bed"]
	vol.corridor_surface = rd["surface"]
	vol.corridor_half_width = float(rd["half_width"])
	vol.corridor_drops = drops
	var kit = WaterKit.new()
	var holder := Node3D.new()

	# NO FALL, NO FACE: a volume whose drops are all zero builds nothing.
	var flat = VolScript.new()
	flat.id = "river_flat"
	flat.floor_is_radial = true
	flat.corridor_path = path
	flat.corridor_surface = rd["surface"]
	flat.corridor_half_width = float(rd["half_width"])
	flat.corridor_drops = PackedFloat32Array()
	flat.corridor_drops.resize(n - 1)
	var rec = load(RECORD_PATH)
	_ok = _check("a river without a fall draws no fall face",
		kit.build_falls(holder, flat, rec, thresh, {}) == null) and _ok
	_ok = _check("a null record draws no fall face either (paint refuses, it does not guess)",
		kit.build_falls(holder, vol, null, thresh, {}) == null) and _ok

	# ONE PLANTED FALL, at the segment the array names. The real seed is
	# reported, not assumed to have one.
	var planted: PackedFloat32Array = drops.duplicate()
	for pi in planted.size():
		planted[pi] = 0.0
	var idx: int = mini(3, planted.size() - 1)
	planted[idx] = thresh * 2.0
	var pv = VolScript.new()
	pv.id = "river_planted"
	pv.floor_is_radial = true
	pv.corridor_path = path
	pv.corridor_surface = rd["surface"]
	pv.corridor_half_width = float(rd["half_width"])
	pv.corridor_drops = planted
	print("  .. real seed: %d of %d river segments fall at >= %.1f m (first river)" % [
		real_falls, drops.size(), thresh])
	var falls: MeshInstance3D = kit.build_falls(holder, pv, rec, thresh, {})
	_ok = _check("a fall above the threshold builds a fall mesh", falls != null and falls.mesh != null) and _ok
	if falls != null and falls.mesh != null:
		# Two surfaces (the face, the spray), one mesh, one node: the issue's
		# "never a mesh per fall".
		_ok = _check("one mesh carries both the face and the spray (%d surfaces)" % falls.mesh.get_surface_count(),
			falls.mesh.get_surface_count() == 2) and _ok
		var fv: PackedVector3Array = falls.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var fi: PackedInt32Array = falls.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		var sv: PackedVector3Array = falls.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
		_ok = _check("the face is one quad at the named node (4 verts, 6 indices)",
			fv.size() == 4 and fi.size() == 6) and _ok
		_ok = _check("the spray is one card at the landing (4 verts)", sv.size() == 4) and _ok
		# THE FALL IS VERTICAL WATER, not a slope: the face's bottom edge sits at
		# a SMALLER radius than its top edge, on the drop's own direction.
		var surf: PackedFloat32Array = pv.corridor_surface
		var top_r: float = (fv[0] + fv[1]).length() * 0.5
		var bot_r: float = (fv[2] + fv[3]).length() * 0.5
		_ok = _check("the face hangs below the drop's waterline (%.2f m -> %.2f m)" % [top_r, bot_r],
			bot_r < top_r - thresh * 0.5) and _ok
		_ok = _check("the face starts at the fall node's own waterline (%.2f vs %.2f)" % [top_r, surf[idx]],
			absf(top_r - float(surf[idx])) < 0.05) and _ok
		# THE SPRAY LANDS BELOW: its card sits at a smaller radius than the
		# landing node's waterline.
		var spray_r: float = (sv[0] + sv[1] + sv[2] + sv[3]).length() * 0.25
		_ok = _check("the spray sits at the landing (%.2f m below the top)" % (top_r - spray_r),
			spray_r < top_r) and _ok
	# THE SPLIT: the ribbon loses exactly the falling segment's two triangles,
	# so the water does not also draw a stretched slope over the fall.
	var whole: MeshInstance3D = kit.build_corridor(holder, pv, {"mouth_flare": 1.0})
	var split: MeshInstance3D = kit.build_corridor(holder, pv, {
		"mouth_flare": 1.0,
		"drop_segments": WaterKit.fall_segments(planted, thresh),
	})
	_ok = _check("the ribbon is split over a fall (%d -> %d indices)" % [
		whole.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size(),
		split.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()],
		split.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() \
			== whole.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() - 6) and _ok
	# THE SPLIT ON THE SHIPPED RIVER: the same agreement, on the seed the game
	# boots, against the river law's own segment list rather than a planted
	# one -- so the drawn water and the falls cannot drift apart segment by
	# segment without this failing.
	var whole_real: MeshInstance3D = kit.build_corridor(holder, vol, {"mouth_flare": 1.0})
	var real_split: MeshInstance3D = kit.build_corridor(holder, vol, {
		"mouth_flare": 1.0,
		"drop_segments": segs,
	})
	var lost: int = whole_real.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() \
		- real_split.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	_ok = _check("the shipped river's ribbon loses one quad per falling segment (%d lost for %d falls)" % [
		lost, segs.size()], lost == segs.size() * 6) and _ok

	# THE CHUTE, CONSTRUCTED: every segment drops a seam's worth. That is the
	# shape the shipped seed actually had (three rivers), and it is the shape
	# no threshold alone can save -- the seam set takes every segment and the
	# ribbon split over it has no water surface left. Proven on a constructed
	# river so no seed can hide it.
	var shelf_k: float = float(rec.fall_shelf_k)
	var chute: PackedFloat32Array = drops.duplicate()
	for ci in chute.size():
		chute[ci] = thresh * 1.33
	var chute_vol = VolScript.new()
	chute_vol.id = "river_chute"
	chute_vol.floor_is_radial = true
	chute_vol.corridor_path = path
	chute_vol.corridor_bed = rd["bed"]
	chute_vol.corridor_surface = rd["surface"]
	chute_vol.corridor_half_width = float(rd["half_width"])
	chute_vol.corridor_drops = chute
	var chute_seam: PackedInt32Array = WaterKit.fall_segments(chute, thresh)
	var chute_shelf: PackedInt32Array = WaterKit.shelf_segments(chute, thresh, shelf_k)
	var chute_whole: MeshInstance3D = kit.build_corridor(holder, chute_vol, {"mouth_flare": 1.0})
	var chute_split: MeshInstance3D = kit.build_corridor(holder, chute_vol, {
		"mouth_flare": 1.0,
		"drop_segments": chute_seam,
	})
	var chute_wet: MeshInstance3D = kit.build_corridor(holder, chute_vol, {
		"mouth_flare": 1.0,
		"drop_segments": chute_shelf,
	})
	var chute_whole_idx: int = chute_whole.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	var chute_split_idx: int = chute_split.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	var chute_wet_idx: int = chute_wet.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	_ok = _check("a chute falls on every segment under the seam set (%d of %d)" % [
		chute_seam.size(), chute.size()],
		chute_seam.size() == chute.size()) and _ok
	# THE SURFACE FLOOR: an all-segment split would add no surface at all (the
	# engine refuses an empty index array), so it is refused and the ribbon is
	# drawn whole. A river always draws water.
	_ok = _check("a split over every segment is refused: the chute still draws all its water (%d of %d indices)" % [
		chute_split_idx, chute_whole_idx],
		chute_split_idx == chute_whole_idx and chute_split_idx > 0) and _ok
	_ok = _check("the shelf law never asks for that split on a chute (%d falls)" % chute_shelf.size(),
		chute_shelf.is_empty() and chute_wet_idx == chute_whole_idx) and _ok

	# THE SHIPPED SEED, EVERY RIVER: the look set is a strict subset of the seam
	# set, no river falls on more than half its segments (so the water surface
	# always survives), and the look set is a FRACTION of the drops the paint
	# law marks -- the point of owning a second, narrower law.
	var seam_total: int = 0
	var shelf_total: int = 0
	var dry_at_seam: int = 0
	var surface_ok: bool = true
	var subset_ok: bool = true
	var bound_ok: bool = true
	for ri in defs.size():
		var rdx: Dictionary = defs[ri]
		var dx: PackedFloat32Array = rdx.get("drops", PackedFloat32Array())
		if dx.is_empty():
			continue
		var seamx: PackedInt32Array = WaterKit.fall_segments(dx, thresh)
		var shelfx: PackedInt32Array = WaterKit.shelf_segments(dx, thresh, shelf_k)
		seam_total += seamx.size()
		shelf_total += shelfx.size()
		for sx in shelfx.size():
			if not seamx.has(shelfx[sx]):
				subset_ok = false
		bound_ok = bound_ok and shelfx.size() * 2 <= dx.size()
		# THE DEFECT, PER RIVER: a seam set that covers every segment has no
		# quad left to draw. This is the count the shelf law has to take to zero.
		if seamx.size() >= dx.size():
			dry_at_seam += 1
		var vx = VolScript.new()
		vx.id = str(rdx["id"])
		vx.floor_is_radial = true
		vx.corridor_path = rdx["path"]
		vx.corridor_bed = rdx["bed"]
		vx.corridor_surface = rdx["surface"]
		vx.corridor_half_width = float(rdx["half_width"])
		vx.corridor_drops = dx
		var vx_shelf: MeshInstance3D = kit.build_corridor(holder, vx, {
			"mouth_flare": 1.0,
			"drop_segments": shelfx,
		})
		var vx_shelf_idx: int = vx_shelf.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
		surface_ok = surface_ok and vx_shelf_idx > 0 and shelfx.size() < dx.size()
	print("  .. seam set alone covers every segment on %d of %d rivers (no water left to draw)" % [dry_at_seam, defs.size()])
	_ok = _check("the seam set alone would erase %d shipped river(s) -- the defect the shelf law takes to zero" % dry_at_seam,
		dry_at_seam >= 1) and _ok
	_ok = _check("every drawn fall is a painted seam (the look law narrows, never widens)", subset_ok) and _ok
	_ok = _check("no shipped river falls on more than half its segments", bound_ok) and _ok
	_ok = _check("every shipped river keeps its water surface under the shelf law", surface_ok) and _ok
	_ok = _check("the look set is a fraction of the seam set (%d falls of %d seam nodes)" % [
		shelf_total, seam_total], shelf_total >= 1 and shelf_total * 3 <= seam_total) and _ok

	# THE FACE AND THE SPLIT AGREE ON THE REAL RIVER: `build_falls` applies the
	# same shelf law, so the faces it draws sit on exactly the nodes the ribbon
	# was split at -- the node count is the check.
	var real_segs: PackedInt32Array = WaterKit.shelf_segments(drops, thresh, shelf_k)
	var faces: MeshInstance3D = kit.build_falls(holder, vol, rec, thresh, {})
	if real_segs.is_empty():
		_ok = _check("the shipped river has no shelf, so it draws no face", faces == null) and _ok
	else:
		var fv2: PackedVector3Array = faces.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		_ok = _check("the shipped river's faces sit on its shelf nodes (%d falls, %d face verts)" % [
			real_segs.size(), fv2.size()], faces != null and fv2.size() == real_segs.size() * 4) and _ok
	holder.queue_free()

	# THE SHADER CARRIES THE DERIVED FOAM: the material the globe builds reads
	# the same `corridor_foam_uv` the legs above pin, and the record's colour.
	var holder2 := Node3D.new()
	var shader_ribbon: MeshInstance3D = kit.build_corridor(holder2, vol, {
		"shader": true,
		"mouth_flare": float(rec.mouth_flare),
		"mouth_flare_from_t": float(rec.mouth_flare_from_t),
		"foam_width_k": float(rec.foam_width_k),
		"foam_color": rec.foam_color,
		"foam_alpha": float(rec.foam_alpha),
	})
	_ok = _check("the corridor surface is a shader", shader_ribbon != null \
		and shader_ribbon.material_override is ShaderMaterial) and _ok
	if shader_ribbon != null and shader_ribbon.material_override is ShaderMaterial:
		var mat: ShaderMaterial = shader_ribbon.material_override
		var want: float = WaterKit.corridor_foam_uv(float(rec.mouth_flare), float(rec.foam_width_k))
		_ok = _check("the shader's foam band is the flare-derived one (%.4f)" % want,
			is_equal_approx(float(mat.get_shader_parameter("foam_uv")), want)) and _ok
		_ok = _check("the foam band starts where the flare starts",
			is_equal_approx(float(mat.get_shader_parameter("foam_from_node")),
				float(n - 1) * float(rec.mouth_flare_from_t))) and _ok
		var fc: Color = mat.get_shader_parameter("foam_color")
		_ok = _check("the foam colour is the record's", is_equal_approx(fc.r, rec.foam_color.r) \
			and is_equal_approx(fc.a, float(rec.foam_alpha))) and _ok
	# A record with no foam knob draws no foam band (the refusal direction).
	var plain: MeshInstance3D = kit.build_corridor(holder2, vol, {"shader": true, "mouth_flare": 2.6})
	if plain != null and plain.material_override is ShaderMaterial:
		_ok = _check("no foam_width_k means no foam band",
			is_zero_approx(float(plain.material_override.get_shader_parameter("foam_uv")))) and _ok
	holder2.queue_free()


## A copy of `rec` with one field retuned must be refused, and the refusal text
## has to name the field -- a silent clamp is the defect this record exists to
## avoid.
func _refused_by(rec, field: String, value, needle: String) -> bool:
	var bad = rec.duplicate()
	bad.set(field, value)
	if bad.is_valid():
		return false
	return str(bad.refusal()).findn(needle) >= 0


func _check(label: String, cond: bool) -> bool:
	print(("  PASS " if cond else "  FAIL ") + label)
	return cond
