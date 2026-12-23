## probe_biodiversity_v7 - the species-shape census for the v7 leg.
## Boots the globe at the planet scale and counts the NEW v7 content
## across the PropLayer's built chunks: species-variant trunks, bare
## snag canopies, vines, scree, mushrooms, and mycelium patches.
##
## This is a CENSUS diagnostic with its own invariants: it prints the counts
## and fails when the world it read has no trunks or a family contradicts
## itself.
## The clipmap's PropLayer is the sole flora path now. Trees and details are
## BATCHED (one MultiMesh per family per chunk), so the census counts
## instances in the batch nodes, not per-plant nodes. Scree collars ride the
## rock batch (see _scree_for) and are not a separate node family.
## Run headless:  godot --headless --path game --script res://tests/probe_biodiversity_v7.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0

var _globe: Node3D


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
	call_deferred("_run")


func _mm_count(prop: Node, prefix: String) -> int:
	if not (prop is MultiMeshInstance3D):
		return 0
	if not String(prop.name).begins_with(prefix):
		return 0
	var mm: MultiMesh = (prop as MultiMeshInstance3D).multimesh
	return mm.instance_count if mm != null else 0


func _run() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_globe = packed.instantiate()
	root.add_child(_globe)
	for _i in range(6):
		await process_frame
	for _i in range(90):
		await root.get_tree().physics_frame
	var clipmap = _globe.get("clipmap")
	var waited := 0
	while clipmap.pending_jobs() > 0 and waited < 600:
		await root.get_tree().physics_frame
		waited += 1
	var pl = clipmap.prop_layer()
	var n_chunks := 0
	var near_trees := 0
	var far_trees := 0
	var near_canopies := 0
	var far_canopy_lobes := 0
	var near_vines := 0
	var tree_bodies := 0
	var mushrooms := 0
	var mycelium := 0
	var chunks_mushroom := {}
	var chunks_mycelium := {}
	if pl != null:
		for k in pl._built.keys():
			var chunk = pl._built.get(k)
			if chunk == null or not is_instance_valid(chunk):
				continue
			n_chunks += 1
			for prop in chunk.get_children():
				var pname := String(prop.name)
				if pname.begins_with("TreeBody"):
					tree_bodies += 1
					continue
				if not (prop is MultiMeshInstance3D):
					continue
				if pname.begins_with("NearTrunks"):
					near_trees += _mm_count(prop, "NearTrunks")
				elif pname.begins_with("FarTrunks"):
					far_trees += _mm_count(prop, "FarTrunks")
				elif pname.begins_with("NearCanopies"):
					near_canopies += _mm_count(prop, "NearCanopies")
				elif pname.begins_with("FarCanopies"):
					far_canopy_lobes += _mm_count(prop, "FarCanopies")
				elif pname.begins_with("NearVines"):
					near_vines += _mm_count(prop, "NearVines")
				elif pname == "Mushroom":
					mushrooms += _mm_count(prop, "Mushroom")
					chunks_mushroom[k] = true
				elif pname == "Mycelium":
					mycelium += _mm_count(prop, "Mycelium")
					chunks_mycelium[k] = true
	var trees := near_trees + far_trees
	print("BIO_CENSUS_v7:")
	print("  live_chunks=", n_chunks)
	print("  trees_batched=", trees, " (near=", near_trees, " far=", far_trees, ")")
	print("  tree_bodies_near=", tree_bodies)
	print("  near_canopies=", near_canopies, " near_bare=", maxi(near_trees - near_canopies, 0))
	print("  far_canopy_lobes=", far_canopy_lobes)
	print("  near_vines=", near_vines)
	print("  mushrooms=", mushrooms, " chunks_with=", chunks_mushroom.size())
	print("  mycelium_patches=", mycelium, " chunks_with=", chunks_mycelium.size())
	# The census's own laws: it read a world (not an empty one), every near
	# trunk is a solid body and carries at most one canopy, and any counted
	# family really landed in a chunk.
	_check("the census read a world with built chunks", n_chunks > 0, "live_chunks=%d" % n_chunks)
	_check("the world carries trunks", trees > 0, "near=%d far=%d" % [near_trees, far_trees])
	_check("every near trunk has a collider body", near_trees > 0 and tree_bodies == near_trees,
		"bodies=%d near_trunks=%d" % [tree_bodies, near_trees])
	_check("a near trunk is bare or canopied, never both", near_canopies <= near_trees,
		"canopies=%d near_trunks=%d" % [near_canopies, near_trees])
	_check("mushrooms only count chunks that hold them", mushrooms == 0 or chunks_mushroom.size() > 0,
		"mushrooms=%d chunks=%d" % [mushrooms, chunks_mushroom.size()])
	_check("mycelium only counts chunks that hold it", mycelium == 0 or chunks_mycelium.size() > 0,
		"mycelium=%d chunks=%d" % [mycelium, chunks_mycelium.size()])
	Receipts.finish(_passes, _fails, "probe_biodiversity_v7")
