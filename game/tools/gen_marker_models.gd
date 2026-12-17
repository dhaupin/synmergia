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
## SCULPTED BODIES (round 90): a plain box read as a black slab in the
## spawn frames. Each marker is now built from carved stone parts -- stepped
## plinth, framed slab, buttresses, lintel, carved bands -- inside the SAME
## bounding box the colliders and seats were authored for, so the world
## layout does not move. Vertex colours carry the carved shading (recesses
## dark, raised edges light); MarkerMaterial multiplies them into the stone
## albedo, so one material still covers every marker.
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

## Carved shading carried in vertex colours (multiplied into the albedo).
const C_STONE := Color(0.92, 0.92, 0.92)
const C_EDGE := Color(1.0, 1.0, 1.0)
const C_RECESS := Color(0.62, 0.62, 0.64)
const C_PLINTH := Color(0.80, 0.80, 0.82)
const C_BAND := Color(0.98, 0.98, 0.98)


func _init() -> void:
	var fails := 0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for spec in SPECS:
		if not _emit(spec):
			fails += 1
	print("gen_marker_models: %s" % ("ok" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


## One sculpted body -> one .glb. The body stays centred on its own origin
## and inside the authored size, so a marker still seats it by setting
## position (the seat law is unchanged).
func _emit(spec: Dictionary) -> bool:
	var id: String = str(spec["id"])
	var size: Vector3 = spec["size"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match id:
		"marker_ancient_door":
			_build_ancient_door(st, size)
		"marker_moon_gate":
			_build_moon_gate(st, size)
		"marker_concord_stone":
			_build_concord_stone(st, size)
		_:
			_box(st, Vector3.ZERO, size, C_STONE)
	st.index()
	var mesh: ArrayMesh = st.commit()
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


## The Ancient Door: a sealed stone slab in a carved frame. Stepped plinth,
## two buttress pillars, a recessed inner slab with a raised border, and a
## lintel cap. The glow strip (added by ancient_door.gd at node y 1.4, the
## mesh's local y 0) sits in the carved channel across the inner slab.
func _build_ancient_door(st: SurfaceTool, size: Vector3) -> void:
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5
	var hd: float = size.z * 0.5
	# Stepped plinth (two steps).
	_box(st, Vector3(0, -hh + 0.14, 0), Vector3(size.x, 0.28, size.z), C_PLINTH)
	_box(st, Vector3(0, -hh + 0.37, 0), Vector3(size.x - 0.14, 0.18, size.z - 0.04), C_PLINTH)
	# Buttress pillars either side.
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * (hw - 0.13), -0.06, 0), Vector3(0.26, 2.0, size.z - 0.06), C_STONE)
		# Pillar cap.
		_box(st, Vector3(sx * (hw - 0.13), 1.0, 0), Vector3(0.32, 0.14, size.z - 0.02), C_EDGE)
	# Inner slab (recessed behind the pillars and frame).
	_box(st, Vector3(0, -0.06, 0), Vector3(size.x - 0.56, 1.94, size.z - 0.18), C_RECESS)
	# Raised border frame on the front face of the inner slab.
	var fz: float = hd - 0.09
	var fw: float = size.x - 0.56
	_box(st, Vector3(0, 0.84, fz), Vector3(fw, 0.12, 0.06), C_EDGE)
	_box(st, Vector3(0, -0.96, fz), Vector3(fw, 0.12, 0.06), C_EDGE)
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * (fw * 0.5 - 0.07), -0.06, fz), Vector3(0.14, 1.68, 0.06), C_EDGE)
	# Carved channel lips above and below the glow strip (local y 0).
	_box(st, Vector3(0, 0.14, fz), Vector3(fw - 0.2, 0.08, 0.05), C_EDGE)
	_box(st, Vector3(0, -0.14, fz), Vector3(fw - 0.2, 0.08, 0.05), C_EDGE)
	# Vertical rune grooves flanking the channel.
	for sx in [-1.0, 1.0]:
		for gy in [0.42, 0.62, -0.42, -0.62]:
			_box(st, Vector3(sx * 0.34, gy, fz - 0.01), Vector3(0.07, 0.14, 0.03), C_RECESS)
	# Lintel cap across the top.
	_box(st, Vector3(0, hh - 0.17, 0), Vector3(size.x - 0.06, 0.34, size.z - 0.02), C_STONE)
	_box(st, Vector3(0, hh - 0.04, 0), Vector3(size.x, 0.08, size.z), C_EDGE)


## The Moon Gate: a stone portal frame. Stepped plinth, two tall pillars, a
## recessed inner panel, a lintel and a capstone. The glow strip (added by
## moon_gate.gd at node y 3.4, the mesh's local y 1.2) crosses the panel.
func _build_moon_gate(st: SurfaceTool, size: Vector3) -> void:
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5
	var hd: float = size.z * 0.5
	# Stepped plinth.
	_box(st, Vector3(0, -hh + 0.15, 0), Vector3(size.x, 0.30, size.z), C_PLINTH)
	_box(st, Vector3(0, -hh + 0.40, 0), Vector3(size.x - 0.2, 0.20, size.z - 0.06), C_PLINTH)
	# Pillars.
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * (hw - 0.24), -0.05, 0), Vector3(0.46, 3.3, size.z - 0.12), C_STONE)
		# Pillar base and capital blocks.
		_box(st, Vector3(sx * (hw - 0.24), -1.62, 0), Vector3(0.54, 0.18, size.z - 0.04), C_EDGE)
		_box(st, Vector3(sx * (hw - 0.24), 1.52, 0), Vector3(0.54, 0.18, size.z - 0.04), C_EDGE)
	# Recessed inner panel.
	_box(st, Vector3(0, -0.05, 0), Vector3(size.x - 0.92, 3.3, size.z - 0.34), C_RECESS)
	# Raised border on the panel front.
	var fz: float = hd - 0.17
	var fw: float = size.x - 0.92
	_box(st, Vector3(0, 1.48, fz), Vector3(fw, 0.12, 0.06), C_EDGE)
	_box(st, Vector3(0, -1.58, fz), Vector3(fw, 0.12, 0.06), C_EDGE)
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * (fw * 0.5 - 0.07), -0.05, fz), Vector3(0.14, 3.06, 0.06), C_EDGE)
	# Carved channel lips around the glow strip (local y 1.2).
	_box(st, Vector3(0, 1.34, fz), Vector3(fw - 0.2, 0.08, 0.05), C_EDGE)
	_box(st, Vector3(0, 1.06, fz), Vector3(fw - 0.2, 0.08, 0.05), C_EDGE)
	# Rune grooves down the panel.
	for sx in [-1.0, 1.0]:
		for gy in [0.7, 0.4, 0.1, -0.2, -0.5, -0.8]:
			_box(st, Vector3(sx * 0.28, gy, fz - 0.01), Vector3(0.07, 0.16, 0.03), C_RECESS)
	# Lintel and capstone.
	_box(st, Vector3(0, 1.86, 0), Vector3(size.x - 0.12, 0.5, size.z - 0.04), C_STONE)
	_box(st, Vector3(0, 2.14, 0), Vector3(size.x, 0.12, size.z), C_EDGE)


## The Concord Stone: a standing menhir on a stepped base. Tapered shaft,
## carved bands, rune grooves, and a chamfered cap. The crystal (added by
## concord_stone.gd at node y 2.5) floats above the cap.
func _build_concord_stone(st: SurfaceTool, size: Vector3) -> void:
	var hh: float = size.y * 0.5
	# Stepped base.
	_box(st, Vector3(0, -hh + 0.09, 0), Vector3(size.x, 0.18, size.z), C_PLINTH)
	_box(st, Vector3(0, -hh + 0.25, 0), Vector3(size.x - 0.12, 0.14, size.z - 0.12), C_PLINTH)
	# Tapered shaft (bottom wider than top, slight lean).
	_taper_box(st, Vector3(0, -0.02, 0), Vector3(0.52, 1.62, 0.52), 0.72, Vector2(0.02, 0.0), C_STONE)
	# Chamfered cap.
	_taper_box(st, Vector3(0.02, 0.86, 0), Vector3(0.38, 0.16, 0.38), 0.62, Vector2.ZERO, C_EDGE)
	_box(st, Vector3(0.02, 0.98, 0), Vector3(0.24, 0.08, 0.24), C_EDGE)
	# Carved bands around the shaft.
	_box(st, Vector3(0.0, -0.42, 0), Vector3(0.56, 0.07, 0.56), C_BAND)
	_box(st, Vector3(0.01, 0.24, 0), Vector3(0.50, 0.07, 0.50), C_BAND)
	# Rune grooves on the front face.
	for gy in [0.06, -0.08, -0.22]:
		_box(st, Vector3(0.0, gy, 0.27), Vector3(0.16, 0.05, 0.03), C_RECESS)
	_box(st, Vector3(0.0, -0.08, 0.27), Vector3(0.05, 0.34, 0.03), C_RECESS)


## An axis-aligned box with flat faces and one vertex colour.
func _box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	_taper_box(st, center, size, 1.0, Vector2.ZERO, col)


## A box whose top face is scaled by `top_scale` and shifted by `top_shift`
## (x, z). Bottom and top faces stay flat; side faces become trapezoids.
func _taper_box(st: SurfaceTool, center: Vector3, size: Vector3, top_scale: float,
		top_shift: Vector2, col: Color) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var cx: float = center.x
	var cy: float = center.y
	var cz: float = center.z
	# Bottom corners (b) and top corners (t): 0=(-x,-z) 1=(+x,-z) 2=(+x,+z) 3=(-x,+z).
	var b := [
		Vector3(cx - hx, cy - hy, cz - hz),
		Vector3(cx + hx, cy - hy, cz - hz),
		Vector3(cx + hx, cy - hy, cz + hz),
		Vector3(cx - hx, cy - hy, cz + hz),
	]
	var thx: float = hx * top_scale
	var thz: float = hz * top_scale
	var tx: float = cx + top_shift.x
	var tz: float = cz + top_shift.y
	var t := [
		Vector3(tx - thx, cy + hy, tz - thz),
		Vector3(tx + thx, cy + hy, tz - thz),
		Vector3(tx + thx, cy + hy, tz + thz),
		Vector3(tx - thx, cy + hy, tz + thz),
	]
	# +Z face (clockwise viewed from +Z): b3, t3, t2, b2.
	_quad(st, b[3], t[3], t[2], b[2], col)
	# -Z face: b1, t1, t0, b0.
	_quad(st, b[1], t[1], t[0], b[0], col)
	# +X face: b2, t2, t1, b1.
	_quad(st, b[2], t[2], t[1], b[1], col)
	# -X face: b0, t0, t3, b3.
	_quad(st, b[0], t[0], t[3], b[3], col)
	# +Y face: t3, t0, t1, t2.
	_quad(st, t[3], t[0], t[1], t[2], col)
	# -Y face: b0, b3, b2, b1.
	_quad(st, b[0], b[3], b[2], b[1], col)


## One flat-shaded quad from four corners in clockwise order seen from outside.
func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	var n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
	for p in [p0, p1, p2, p0, p2, p3]:
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(p)
