## gen_marker_models -- emit the marker BODY meshes as .glb.
##
## WHY: a marker (ancient door, moon gate, concord stone) drew a BoxMesh
## built by its own script, so no ModelData record named its body and no
## consumer could resolve it through DataService (labs/prd-models.md 2.2).
## The body now enters the registry like every other mesh.
##
## The mesh is GENERATED, and the generated file is still provenance: the
## record names this tool as the generator and the license as MIT, so a
## reader can rebuild it byte-for-byte-ish from this script.
##
## Run:  godot --headless --path game --script res://tools/gen_marker_models.gd
extends SceneTree

const OUT_DIR := "res://data/models/markers/"

## id -> the body size in metres. These are the sizes the three scripts
## authored by hand before the registry (ancient_door.gd, moon_gate.gd,
## concord_stone.gd), so the world layout does not move.
const SPECS: Array = [
	{"id": "marker_ancient_door", "size": Vector3(1.6, 2.8, 0.5)},
	{"id": "marker_moon_gate", "size": Vector3(2.2, 4.4, 0.6)},
	{"id": "marker_concord_stone", "size": Vector3(0.7, 2.2, 0.7)},
]


func _init() -> void:
	var fails := 0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for spec in SPECS:
		if not _emit(spec):
			fails += 1
	print("gen_marker_models: %s" % ("ok" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


## One box body -> one .glb. The box is centred on its own origin, so a
## marker still seats it by setting position (the seat law is unchanged).
func _emit(spec: Dictionary) -> bool:
	var id: String = str(spec["id"])
	var size: Vector3 = spec["size"]
	var box := BoxMesh.new()
	box.size = size
	# Export the surface as an ArrayMesh: the glTF writer takes surface
	# arrays, and this keeps the box a plain mesh with no primitive magic.
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	var root := Node3D.new()
	root.name = id
	root.add_child(body)
	body.owner = root

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err != OK:
		print("  FAIL  %s: append_from_scene -> %d" % [id, err])
		return false
	var path := OUT_DIR + id + ".glb"
	err = doc.write_to_filesystem(state, path)
	if err != OK:
		print("  FAIL  %s: write_to_filesystem -> %d" % [id, err])
		return false
	print("  ok    %s -> %s (%s)" % [id, path, str(size)])
	return true
