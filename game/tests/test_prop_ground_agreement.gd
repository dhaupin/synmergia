## test_prop_ground_agreement -- the prop layer and the ground renderer must
## agree on where the ground IS.
##
## Receipt for the 2026-12-01 round: every prop was seated at
## `radius + ground_height` while the clipmap draws its mesh at
## `radius + draw_lift + ground_height`, so trunks sank 0.52 m and every tuft
## and flower was fully buried (grass is 0.55 m tall). The fix is one contract:
## a renderer tells the prop layer its draw lift, and the layer adds it at every
## seat. This test pins the contract on both sides and proves it can fail:
##   A1  the clipmap's drawn vertex radial is radius + draw_lift + height
##   A2  a prop seated through the layer lands on that SAME radial
##   A3  negative control: ground_lift = 0 seats it on the bare law (0.52 lower)
##   A4  the clipmap hands its own draw_lift to the prop layer
##   A5  a trunk/rock is refused where a standing-water sheet covers the ground
##   A6  negative control: the same site is legal on dry ground
## Run: godot --headless --path . --script res://tests/test_prop_ground_agreement.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GroundProvider = preload("res://core/world/ground_provider.gd")
const Clipmap = preload("res://scenes/worlds/globe_clipmap.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const GROUND: float = 10.0
const LIFT: float = 0.52
const EPS: float = 0.002


class StubProvider extends GroundProvider:
	var wet: bool = false

	func ground_height(_dir: Vector3) -> float:
		return GROUND

	func biome_id(_dir: Vector3) -> int:
		return TerrainGen.BiomeId.GRASSLAND

	func species_at(_dir: Vector3) -> int:
		return TerrainGen.TreeSpecies.CONIFER

	func sea_level() -> float:
		return -1.0e9

	func water_surface(_dir: Vector3) -> float:
		return GROUND + 2.0 if wet else -1.0e9

	func tree_density(_bid: int) -> float:
		return 40000.0

	func detail_density(_bid: int) -> float:
		return 0.0

	func grass_density(_bid: int) -> float:
		return 0.0

	func seed_bytes() -> PackedByteArray:
		return PackedByteArray([7, 3, 5, 9])


var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if not ok:
		_fails += 1
		print("[FAIL] ", label)
	else:
		print("[ok] ", label)


func _run() -> void:
	var holder := Node3D.new()
	get_root().add_child(holder)
	var provider := StubProvider.new()

	# A1: the renderer's drawn surface.
	# The clipmap is RefCounted: it parents its own root, never the tree.
	var cm = Clipmap.new()
	cm.configure(RADIUS, 7.0, holder, provider, LIFT)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	var v: Dictionary = cm._vertex_of(dir)
	var drawn: float = (v["p"] as Vector3).length()
	_check("A1 clipmap draws at radius + draw_lift + ground",
		absf(drawn - (RADIUS + LIFT + GROUND)) < EPS)

	# A2/A3: a prop seats on the drawn surface only when it is told the lift.
	var tree_inst: Dictionary = _first_tree(provider, LIFT)
	var seat_lifted: float = _seat_radial(provider, LIFT, tree_inst)
	var seat_bare: float = _seat_radial(provider, 0.0, tree_inst)
	_check("A2 a lifted prop seats on the drawn surface",
		absf(seat_lifted - drawn) < EPS)
	_check("A3 negative control: no lift seats it under the mesh",
		absf(seat_bare - (RADIUS + GROUND)) < EPS and seat_lifted - seat_bare > 0.5)

	# A4: the clipmap wires its own lift into the layer.
	var layer_lift: float = 0.0
	if cm.prop_layer() != null:
		layer_lift = float(cm.prop_layer().ground_lift)
	_check("A4 the clipmap hands draw_lift to the prop layer", absf(layer_lift - LIFT) < 0.0001)

	# A5/A6: standing water refuses a trunk; dry ground allows it.
	var wet_provider := StubProvider.new()
	wet_provider.wet = true
	var wet_layer = _make_layer(wet_provider)
	var wet_trees: int = _count_trees(wet_layer)
	var dry_provider := StubProvider.new()
	var dry_layer = _make_layer(dry_provider)
	var dry_trees: int = _count_trees(dry_layer)
	_check("A5 a standing-water sheet refuses trees", wet_trees == 0)
	_check("A6 negative control: the same sites are legal dry", dry_trees > 0)

	# A7/A8: THE FRAME LAW for an oriented prop. Every instance the layer
	# orients (tree, stone, kelp strand) rides `_tangent_basis`: its second
	# axis IS the seat's own radial (so the body stands up) and the basis is
	# RIGHT-handed (determinant +1). A deep-sea kelp strand used to be built
	# as `Basis(east, d_k, north)` with east/north taken from the BED's dir
	# and north spelled `up.cross(east)` -- determinant -1, a mirrored body,
	# and an x column that was not square to d_k.
	var frame_layer = _make_layer(provider)
	var frame_basis: Basis = frame_layer._tangent_basis(dir, 0.7)
	var stands_up: bool = frame_basis.y.normalized().dot(dir.normalized()) > 0.9999
	var square: bool = absf(frame_basis.x.length() - 1.0) < 0.0001 \
		and absf(frame_basis.z.length() - 1.0) < 0.0001 \
		and absf(frame_basis.x.dot(frame_basis.y)) < 0.0001
	_check("A7 _tangent_basis stands on the radial and is right-handed",
		stands_up and square and absf(frame_basis.determinant() - 1.0) < 0.0001)
	var hint := Vector3(0, 1, 0)
	var flat_east: Vector3 = (hint - dir * hint.dot(dir)).normalized()
	var mirrored := Basis(flat_east, dir, dir.cross(flat_east))
	_check("A8 negative control: the old kelp shape really was mirrored",
		mirrored.determinant() < -0.9999)

	# A9: the deep bed builds every strand through that ONE frame. A raw
	# `Basis(...)` at the strand site is the defect this leg exists for.
	var layer_src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	# Code lines only: a comment may spell the old shape to explain the fix.
	var raw_strand: bool = false
	for line in layer_src.split("\n"):
		var code_line: String = str(line).strip_edges()
		if code_line.begins_with("#"):
			continue
		if code_line.contains("Basis(east, d_k, north)"):
			raw_strand = true
	_check("A9 the deep-bed strand rides _tangent_basis (no raw basis at the seat)",
		(layer_src.contains("_tangent_basis(layer, d_k,") or layer_src.contains("_tangent_stretch(layer, d_k,")) and not raw_strand)
	# A10: the deep-bed HEIGHT stretch must grow along the radial only.
	# `Basis.scaled(Vector3(1, h, 1))` scales in the parent frame: on a tilted
	# seat it bent the radial column toward world +Y (kelp strands and pearl
	# spires leaned over on web). `_tangent_stretch` stretches the Y column.
	var st: Basis = frame_layer._tangent_stretch(dir, 0.7, 7.0)
	var st_up: bool = st.y.normalized().dot(dir.normalized()) > 0.9999 \
		and absf(st.y.length() - 7.0) < 0.001
	var st_square: bool = absf(st.x.length() - 1.0) < 0.0001 \
		and absf(st.z.length() - 1.0) < 0.0001 \
		and absf(st.x.dot(st.y)) < 0.0001 and absf(st.z.dot(st.y)) < 0.0001
	_check("A10 _tangent_stretch grows along the radial without shearing the basis",
		st_up and st_square and absf(st.determinant() - 7.0) < 0.001)
	var deep_dir: Vector3 = Vector3(-0.695623, 0.397397, 0.598485).normalized()
	var old_bent: Basis = frame_layer._tangent_basis(deep_dir, 0.0).scaled(Vector3(1.0, 7.0, 1.0))
	_check("A10 negative control: Basis.scaled(1, 7, 1) bends the radial column off a tilted seat",
		old_bent.y.normalized().dot(deep_dir) < 0.9)

	print("[test_prop_ground_agreement] %s (%d fails)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(0 if _fails == 0 else 1)


func _first_tree(provider, lift: float) -> Dictionary:
	var layer = _make_layer(provider, lift)
	var key: int = PropChunk.chunk_for_dir(TerrainGen.SPAWN_CENTER, layer.chunk_depth)
	var data: Dictionary = layer.derive_fresh(key)
	for inst in data.get("instances", []):
		if int(inst.get("family", -1)) == PropLayer.FAMILY_TREE:
			return inst
	return {}


func _seat_radial(provider, lift: float, inst: Dictionary) -> float:
	var layer = _make_layer(provider, lift)
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer._build_tree(inst, parent, false)
	if parent.get_child_count() == 0:
		return -1.0
	var tree: Node3D = parent.get_child(0)
	var r: float = tree.position.length()
	parent.queue_free()
	return r


func _make_layer(provider, lift: float = 0.0):
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(provider, RADIUS, parent)
	layer.ground_lift = lift
	layer.chunk_depth = 6
	return layer


func _count_trees(layer) -> int:
	var key: int = PropChunk.chunk_for_dir(TerrainGen.SPAWN_CENTER, layer.chunk_depth)
	var data: Dictionary = layer.derive_fresh(key)
	var n: int = 0
	for inst in data.get("instances", []):
		if int(inst.get("family", -1)) == PropLayer.FAMILY_TREE:
			n += 1
	return n
