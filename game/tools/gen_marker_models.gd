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
## T009 POLISH: the slabs still read as plain white stone at walking distance.
## Every body now carries a deeper carved relief: raised and recessed friezes,
## rune glyph columns, chevrons, diamond medallions, chamfered cornices,
## weathered lichen/moss foot courses and front/back symmetry (the slabs are
## seen from both sides). All parts stay inside the authored bounds.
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
## Wider range than the first pass: deep recesses sit near 0.30, dressed
## faces around 0.78, raised edges and carved glyphs near 0.98.
const C_STONE := Color(0.80, 0.80, 0.80)
const C_STONE_DARK := Color(0.62, 0.62, 0.65)
const C_EDGE := Color(0.98, 0.96, 0.92)
const C_RECESS := Color(0.42, 0.42, 0.45)
const C_DEEP := Color(0.30, 0.30, 0.33)
const C_PLINTH := Color(0.60, 0.60, 0.64)
const C_BAND := Color(0.90, 0.90, 0.88)
const C_MOSS := Color(0.50, 0.64, 0.38)
const C_LICHEN := Color(0.66, 0.72, 0.48)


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
## two buttress pillars, a recessed inner slab with a raised border, carved
## friezes and rune columns on both faces, and a chamfered lintel cap. The
## glow strip (added by ancient_door.gd at node y 1.4, the mesh's local y 0)
## sits in the carved channel across the inner slab, kept clear of relief.
func _build_ancient_door(st: SurfaceTool, size: Vector3) -> void:
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5
	var hd: float = size.z * 0.5
	# Stepped plinth (three steps, the top one dark dressed stone).
	_box(st, Vector3(0, -hh + 0.14, 0), Vector3(size.x, 0.28, size.z), C_PLINTH)
	_box(st, Vector3(0, -hh + 0.37, 0), Vector3(size.x - 0.14, 0.18, size.z - 0.04), C_PLINTH)
	_box(st, Vector3(0, -0.90, 0), Vector3(size.x - 0.28, 0.08, size.z - 0.10), C_STONE_DARK)
	# Buttress pillars either side (outer face sits on the 1.6 m bound).
	var px: float = hw - 0.15
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * px, -0.06, 0), Vector3(0.30, 2.00, size.z - 0.06), C_STONE)
		# Pillar foot block and capital (stacks, inset from the bound).
		_box(st, Vector3(sx * px, -0.82, 0), Vector3(0.30, 0.16, size.z - 0.04), C_STONE_DARK)
		_box(st, Vector3(sx * px, 0.99, 0), Vector3(0.30, 0.14, size.z - 0.04), C_EDGE)
		# Carved rune strip and chevrons on front and back of each pillar.
		for zs in [1.0, -1.0]:
			var pz: float = (size.z * 0.5 - 0.035) * zs
			_box(st, Vector3(sx * px, 0.12, pz), Vector3(0.12, 0.74, 0.03), C_RECESS)
			_glyph(st, Vector2(sx * px, 0.36), pz + 0.018 * zs, 0, 0.90, 0.024, C_EDGE)
			_glyph(st, Vector2(sx * px, 0.12), pz + 0.018 * zs, 2, 0.90, 0.024, C_EDGE)
			_glyph(st, Vector2(sx * px, -0.12), pz + 0.018 * zs, 4, 0.90, 0.024, C_EDGE)
			_chevron(st, Vector2(sx * px, 0.62), pz + 0.018 * zs, 0.78, 0.026, C_BAND)
			_chevron(st, Vector2(sx * px, -0.38), pz + 0.018 * zs, 0.78, 0.026, C_BAND)
			# Horizontal banding courses across the pillar.
			_box(st, Vector3(sx * px, 0.80, pz), Vector3(0.30, 0.07, 0.04), C_BAND)
			_box(st, Vector3(sx * px, -0.58, pz), Vector3(0.30, 0.07, 0.04), C_BAND)
	# Inner slab (recessed behind the pillars and frame).
	var fw: float = size.x - 0.60
	_box(st, Vector3(0, -0.06, 0), Vector3(fw, 1.94, size.z - 0.18), C_RECESS)
	var fz: float = (size.z - 0.18) * 0.5
	# Raised border frame, front and back, plus corner bosses.
	for zs in [1.0, -1.0]:
		var bz: float = (fz + 0.025) * zs
		var gz: float = (fz + 0.050) * zs
		_box(st, Vector3(0, 0.84, bz), Vector3(fw, 0.12, 0.07), C_EDGE)
		_box(st, Vector3(0, -0.96, bz), Vector3(fw, 0.12, 0.07), C_EDGE)
		for sx in [-1.0, 1.0]:
			_box(st, Vector3(sx * (fw * 0.5 - 0.07), -0.06, bz), Vector3(0.14, 1.68, 0.07), C_EDGE)
			_box(st, Vector3(sx * 0.37, 0.84, gz), Vector3(0.10, 0.10, 0.03), C_STONE_DARK)
			_box(st, Vector3(sx * 0.37, -0.96, gz), Vector3(0.10, 0.10, 0.03), C_STONE_DARK)
		# Carved channel lips above and below the glow strip (local y 0).
		_box(st, Vector3(0, 0.14, gz), Vector3(fw - 0.22, 0.08, 0.045), C_EDGE)
		_box(st, Vector3(0, -0.14, gz), Vector3(fw - 0.22, 0.08, 0.045), C_EDGE)
		_box(st, Vector3(0, 0.20, gz), Vector3(fw - 0.30, 0.03, 0.03), C_DEEP)
		_box(st, Vector3(0, -0.20, gz), Vector3(fw - 0.30, 0.03, 0.03), C_DEEP)
		# Upper frieze: central medallion, flanking chevrons and bar glyphs.
		_chevron(st, Vector2(-0.22, 0.36), gz, 0.95, 0.03, C_BAND)
		_chevron(st, Vector2(0.22, 0.36), gz, 0.95, 0.03, C_BAND)
		_glyph(st, Vector2(0.0, 0.58), gz, 2, 1.25, 0.032, C_EDGE)
		_glyph(st, Vector2(-0.22, 0.60), gz, 4, 0.85, 0.030, C_BAND)
		_glyph(st, Vector2(0.22, 0.60), gz, 4, 0.85, 0.030, C_BAND)
		_glyph(st, Vector2(0.0, 0.40), gz, 0, 0.72, 0.028, C_BAND)
		# Lower frieze: mirrored medallion and chevron row.
		_chevron(st, Vector2(-0.22, -0.36), gz, 0.95, 0.03, C_BAND)
		_chevron(st, Vector2(0.22, -0.36), gz, 0.95, 0.03, C_BAND)
		_glyph(st, Vector2(0.0, -0.58), gz, 2, 1.25, 0.032, C_EDGE)
		_glyph(st, Vector2(-0.22, -0.60), gz, 4, 0.85, 0.030, C_BAND)
		_glyph(st, Vector2(0.22, -0.60), gz, 4, 0.85, 0.030, C_BAND)
		_chevron(st, Vector2(0.0, -0.78), gz, 0.80, 0.028, C_BAND)
	# Lintel (inset under the cornice) with a carved keystone on both faces.
	_box(st, Vector3(0, 1.20, 0), Vector3(size.x - 0.02, 0.28, size.z - 0.04), C_STONE)
	for zs in [1.0, -1.0]:
		var lz: float = (size.z * 0.5 - 0.012) * zs
		_glyph(st, Vector2(0.0, 1.20), lz, 2, 1.65, 0.022, C_EDGE)
		_chevron(st, Vector2(-0.48, 1.20), lz, 0.82, 0.024, C_BAND)
		_chevron(st, Vector2(0.48, 1.20), lz, 0.82, 0.024, C_BAND)
		_glyph(st, Vector2(-0.62, 1.20), lz, 0, 0.82, 0.022, C_STONE_DARK)
		_glyph(st, Vector2(0.62, 1.20), lz, 0, 0.82, 0.022, C_STONE_DARK)
	# Chamfered cornice cap: the top stays on the authored 2.8 m bound.
	_taper_box(st, Vector3(0, hh - 0.05, 0), Vector3(size.x, 0.10, size.z), 0.92, Vector2.ZERO, C_EDGE)
	_box(st, Vector3(0, hh - 0.12, 0), Vector3(size.x - 0.14, 0.04, size.z - 0.08), C_STONE_DARK)
	# Weathering: moss and lichen clumps tucked against the foot courses.
	_weather_ancient(st, hw, hh, hd)


## The Moon Gate: a stone portal frame. Stepped plinth, two tall pillars, a
## recessed inner panel, carved friezes and rune columns on both faces, a
## lintel with a lunar medallion, and a chamfered capstone. The glow strip
## (added by moon_gate.gd at node y 3.4, the mesh's local y 1.2) crosses the
## panel and is kept clear of carved relief.
func _build_moon_gate(st: SurfaceTool, size: Vector3) -> void:
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5
	var hd: float = size.z * 0.5
	# Stepped plinth (three steps).
	_box(st, Vector3(0, -hh + 0.15, 0), Vector3(size.x, 0.30, size.z), C_PLINTH)
	_box(st, Vector3(0, -1.80, 0), Vector3(size.x - 0.20, 0.20, size.z - 0.06), C_PLINTH)
	_box(st, Vector3(0, -1.66, 0), Vector3(size.x - 0.34, 0.08, size.z - 0.14), C_STONE_DARK)
	# Pillars (outer face sits on the 2.2 m bound with the foot blocks).
	var px: float = hw - 0.25
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * px, -0.05, 0), Vector3(0.48, 3.30, size.z - 0.12), C_STONE)
		_box(st, Vector3(sx * px, -1.58, 0), Vector3(0.50, 0.20, size.z - 0.06), C_STONE_DARK)
		_box(st, Vector3(sx * px, 1.50, 0), Vector3(0.50, 0.20, size.z - 0.06), C_EDGE)
		# Dressed pilaster panel, fluting grooves and rune stack front/back.
		for zs in [1.0, -1.0]:
			var pz: float = (hd - 0.05) * zs
			_box(st, Vector3(sx * px, -0.05, pz), Vector3(0.30, 2.72, 0.05), C_STONE_DARK)
			for fx in [-0.10, 0.0, 0.10]:
				_box(st, Vector3(sx * px + fx, 0.30, pz + 0.030 * zs), Vector3(0.035, 2.10, 0.03), C_RECESS)
				_box(st, Vector3(sx * px + fx, -1.10, pz + 0.030 * zs), Vector3(0.035, 0.36, 0.03), C_RECESS)
			_glyph(st, Vector2(sx * px, -0.72), pz + 0.034 * zs, 1, 0.90, 0.03, C_EDGE)
			_glyph(st, Vector2(sx * px, -0.46), pz + 0.034 * zs, 2, 0.84, 0.03, C_EDGE)
			_glyph(st, Vector2(sx * px, -0.20), pz + 0.034 * zs, 5, 0.84, 0.03, C_EDGE)
			# Carved collar bands beneath the capital and above the foot.
			_box(st, Vector3(sx * px, 1.28, pz + 0.02 * zs), Vector3(0.46, 0.08, 0.045), C_BAND)
			_box(st, Vector3(sx * px, -1.42, pz + 0.02 * zs), Vector3(0.46, 0.08, 0.045), C_BAND)
			_chevron(st, Vector2(sx * px, 1.08), pz + 0.034 * zs, 0.80, 0.03, C_BAND)
	# Recessed inner panel.
	var fw: float = size.x - 0.92
	_box(st, Vector3(0, -0.05, 0), Vector3(fw, 3.30, size.z - 0.34), C_RECESS)
	var fz: float = (size.z - 0.34) * 0.5
	for zs in [1.0, -1.0]:
		var bz: float = (fz + 0.025) * zs
		var gz: float = (fz + 0.052) * zs
		# Raised border on the panel, mirrored front and back.
		_box(st, Vector3(0, 1.48, bz), Vector3(fw, 0.12, 0.07), C_EDGE)
		_box(st, Vector3(0, -1.58, bz), Vector3(fw, 0.12, 0.07), C_EDGE)
		for sx in [-1.0, 1.0]:
			_box(st, Vector3(sx * (fw * 0.5 - 0.07), -0.05, bz), Vector3(0.14, 3.06, 0.07), C_EDGE)
			_box(st, Vector3(sx * 0.50, 1.48, gz), Vector3(0.10, 0.10, 0.03), C_STONE_DARK)
			_box(st, Vector3(sx * 0.50, -1.58, gz), Vector3(0.10, 0.10, 0.03), C_STONE_DARK)
		# Carved channel lips around the glow strip (local y 1.2).
		_box(st, Vector3(0, 1.36, gz), Vector3(fw - 0.22, 0.08, 0.045), C_EDGE)
		_box(st, Vector3(0, 1.04, gz), Vector3(fw - 0.22, 0.08, 0.045), C_EDGE)
		_box(st, Vector3(0, 1.42, gz), Vector3(fw - 0.30, 0.03, 0.03), C_DEEP)
		_box(st, Vector3(0, 0.98, gz), Vector3(fw - 0.30, 0.03, 0.03), C_DEEP)
		# Central spine of alternating medallions and chevrons below the glow.
		var spine_y: Array = [0.84, 0.52, 0.20, -0.12, -0.44, -0.76, -1.08, -1.38]
		for i in range(spine_y.size()):
			var y: float = float(spine_y[i])
			if i % 2 == 0:
				_glyph(st, Vector2(0.0, y), gz, 2, 1.0, 0.03, C_EDGE)
				if i < spine_y.size() - 1:
					_box(st, Vector3(0, y - 0.16, gz), Vector3(0.035, 0.16, 0.028), C_BAND)
			else:
				_chevron(st, Vector2(0.0, y), gz, 0.88, 0.03, C_BAND)
		# Flanking rune columns down both sides of the panel.
		for sx in [-1.0, 1.0]:
			for i in range(spine_y.size()):
				var y: float = float(spine_y[i])
				var kind: int = (i * 2 + (0 if sx < 0.0 else 3)) % 6
				_glyph(st, Vector2(sx * 0.36, y), gz, kind, 0.78, 0.028, C_BAND)
		# Upper frieze inside the lintel: lunar medallion and flanking glyphs.
		# The keystone relief sits on the lintel face, not the panel.
	# Lintel and capstone.
	_box(st, Vector3(0, 1.86, 0), Vector3(size.x - 0.12, 0.50, size.z - 0.04), C_STONE)
	for zs in [1.0, -1.0]:
		var lz: float = (size.z * 0.5 - 0.016) * zs
		_glyph(st, Vector2(0.0, 1.86), lz, 2, 2.2, 0.026, C_EDGE)
		_chevron(st, Vector2(-0.52, 1.86), lz, 0.92, 0.028, C_BAND)
		_chevron(st, Vector2(0.52, 1.86), lz, 0.92, 0.028, C_BAND)
		_glyph(st, Vector2(-0.84, 1.86), lz, 4, 1.0, 0.026, C_STONE_DARK)
		_glyph(st, Vector2(0.84, 1.86), lz, 4, 1.0, 0.026, C_STONE_DARK)
		_box(st, Vector3(-0.28, 1.86, lz), Vector3(0.08, 0.24, 0.03), C_STONE_DARK)
		_box(st, Vector3(0.28, 1.86, lz), Vector3(0.08, 0.24, 0.03), C_STONE_DARK)
	# Chamfered capstone on the 4.4 m bound, with a thin dark water table.
	_box(st, Vector3(0, 2.10, 0), Vector3(size.x - 0.06, 0.05, size.z - 0.02), C_STONE_DARK)
	_taper_box(st, Vector3(0, 2.14, 0), Vector3(size.x, 0.12, size.z), 0.93, Vector2.ZERO, C_EDGE)
	_weather_moon(st, hw, hh, hd)


## The Concord Stone: a standing menhir on a stepped base. Tapered shaft,
## carved bands, rune glyphs on all faces, a faceted cap and a weathered
## foot. The crystal (added by concord_stone.gd at node y 2.5) floats above
## the cap.
func _build_concord_stone(st: SurfaceTool, size: Vector3) -> void:
	var hh: float = size.y * 0.5
	# Stepped base (three courses, widening toward the ground).
	_box(st, Vector3(0, -hh + 0.09, 0), Vector3(size.x, 0.18, size.z), C_PLINTH)
	_box(st, Vector3(0, -hh + 0.25, 0), Vector3(size.x - 0.12, 0.14, size.z - 0.12), C_PLINTH)
	_box(st, Vector3(0, -0.72, 0), Vector3(0.48, 0.10, 0.48), C_STONE_DARK)
	# Tapered shaft (bottom wider than top, slight lean).
	var shaft_y: float = -0.02
	var shaft_h: float = 1.62
	var shaft_w: float = 0.52
	var shaft_top: float = 0.72
	var shaft_shift := Vector2(0.02, 0.0)
	_taper_box(st, Vector3(0, shaft_y, 0), Vector3(shaft_w, shaft_h, shaft_w), shaft_top, shaft_shift, C_STONE)
	# Chamfered cap and faceted finial point (top stays inside the 2.2 m bound).
	_taper_box(st, Vector3(0.02, 0.86, 0), Vector3(0.38, 0.16, 0.38), 0.62, Vector2(0.012, 0.0), C_EDGE)
	_taper_box(st, Vector3(0.026, 0.975, 0), Vector3(0.26, 0.09, 0.26), 0.34, Vector2.ZERO, C_EDGE)
	# Carved bands around the shaft.
	_box(st, Vector3(0.0, -0.62, 0), Vector3(0.60, 0.07, 0.60), C_BAND)
	_box(st, Vector3(0.0, -0.36, 0), Vector3(0.55, 0.07, 0.55), C_BAND)
	_box(st, Vector3(0.01, 0.26, 0), Vector3(0.50, 0.07, 0.50), C_BAND)
	# Rune column on the front and back faces, seated on the tapered surface.
	for zs in [1.0, -1.0]:
		var rows: Array = [0.56, 0.40, 0.08, -0.08, -0.24, -0.50, -0.66, -0.78]
		for i in range(rows.size()):
			var y: float = float(rows[i])
			var face: float = _menhir_half_width(y, shaft_y, shaft_h, shaft_w, shaft_top)
			var gz: float = (face + 0.004) * zs
			var kind: int = (i * 2 + 1) % 6
			_glyph(st, Vector2(0.0, y), gz, kind, 0.82, 0.034, C_EDGE if i % 3 == 0 else C_BAND)
		# Carved shoulder chevron beneath the cap.
		var top_face: float = _menhir_half_width(0.68, shaft_y, shaft_h, shaft_w, shaft_top)
		_chevron(st, Vector2(0.0, 0.66), (top_face + 0.004) * zs, 0.90, 0.03, C_EDGE)
		# Thin dark seam running up the left edge of the shaft face.
		var seam_face: float = _menhir_half_width(-0.04, shaft_y, shaft_h, shaft_w, shaft_top)
		_box(st, Vector3(-0.18, -0.04, (seam_face + 0.001) * zs),
			Vector3(0.03, 1.16, 0.022), C_RECESS)
	# Side-face runes and lichen scars (the menhir is read from every side).
	for sx in [-1.0, 1.0]:
		for y in [0.32, 0.02, -0.28, -0.58]:
			var t: float = clampf((float(y) - (shaft_y - shaft_h * 0.5)) / shaft_h, 0.0, 1.0)
			var face: float = _menhir_half_width(float(y), shaft_y, shaft_h, shaft_w, shaft_top)
			# The top face shifts +x, so the +x side sits slightly proud.
			var side_x: float = face + shaft_shift.x * t
			_box(st, Vector3(side_x * sx + 0.004 * sx, float(y), 0.0), Vector3(0.03, 0.10, 0.12), C_RECESS if y <= 0.02 else C_BAND)
			_box(st, Vector3(side_x * sx + 0.004 * sx, float(y) + 0.02, 0.0), Vector3(0.024, 0.05, 0.05), C_EDGE)
	# Weathering clumps at the foot.
	_weather_concord(st, hh, shaft_y, shaft_h, shaft_w, shaft_top)


## Half-width of the tapered menhir shaft at local height y (x==z half-size).
func _menhir_half_width(y: float, cy: float, h: float, w: float, top_scale: float) -> float:
	var t: float = clampf((y - (cy - h * 0.5)) / h, 0.0, 1.0)
	return w * 0.5 * lerpf(1.0, top_scale, t)


## Moss and lichen tucked against the Ancient Door's foot and pillar bases.
func _weather_ancient(st: SurfaceTool, hw: float, hh: float, hd: float) -> void:
	for zs in [1.0, -1.0]:
		var z: float = (hd - 0.035) * zs
		_box(st, Vector3(-hw + 0.20, -hh + 0.31, z), Vector3(0.30, 0.05, 0.05), C_MOSS)
		_box(st, Vector3(hw - 0.26, -hh + 0.31, z), Vector3(0.22, 0.05, 0.05), C_LICHEN)
		_box(st, Vector3(-hw + 0.11, -0.78, z), Vector3(0.06, 0.22, 0.04), C_LICHEN)
		_box(st, Vector3(hw - 0.11, -0.90, z), Vector3(0.05, 0.16, 0.04), C_MOSS)
		_box(st, Vector3(-hw + 0.035, -hh + 0.46, z), Vector3(0.05, 0.20, 0.05), C_MOSS)


## Moss and lichen on the Moon Gate's plinth corners and pillar feet.
func _weather_moon(st: SurfaceTool, hw: float, hh: float, hd: float) -> void:
	for sx in [-1.0, 1.0]:
		for zs in [1.0, -1.0]:
			var z: float = (hd - 0.03) * zs
			# Clump on the bottom step lip, outside the second step.
			_box(st, Vector3(sx * (hw - 0.08), -hh + 0.33, z), Vector3(0.16, 0.05, 0.05), C_MOSS)
			# Lichen stain on the second step's front face.
			_box(st, Vector3(sx * (hw - 0.42), -1.80, z), Vector3(0.18, 0.10, 0.045), C_LICHEN)
			# Moss strip on the top step in front of the inner panel.
			_box(st, Vector3(sx * 0.42, -1.595, zs * 0.18), Vector3(0.30, 0.05, 0.08), C_MOSS)
			# Lichen patch on the pillar base block face.
			_box(st, Vector3(sx * (hw - 0.25), -1.53, zs * 0.272), Vector3(0.24, 0.14, 0.045), C_LICHEN)
			# A vertical moss stain on the pillar face above the base.
			_box(st, Vector3(sx * (hw - 0.42), -1.30, zs * (hd - 0.055)), Vector3(0.10, 0.26, 0.04), C_MOSS)


## Moss and lichen on the Concord Stone's stepped base and lower shaft.
func _weather_concord(st: SurfaceTool, hh: float, cy: float, h: float, w: float, top_scale: float) -> void:
	for sx in [-1.0, 1.0]:
		for zs in [1.0, -1.0]:
			var x: float = sx * 0.27
			var z: float = zs * 0.24
			_box(st, Vector3(x, -hh + 0.215, z), Vector3(0.14, 0.055, 0.10), C_MOSS)
			_box(st, Vector3(sx * 0.22, -hh + 0.355, zs * 0.19), Vector3(0.10, 0.05, 0.08), C_LICHEN)
			_box(st, Vector3(sx * 0.30, -hh + 0.10, zs * 0.12), Vector3(0.05, 0.12, 0.12), C_LICHEN)
	var f_moss: float = _menhir_half_width(-0.62, cy, h, w, top_scale)
	_box(st, Vector3(-0.19, -0.62, -f_moss - 0.004), Vector3(0.08, 0.16, 0.034), C_MOSS)
	var f_lich: float = _menhir_half_width(-0.18, cy, h, w, top_scale)
	_box(st, Vector3(0.17, -0.18, f_lich + 0.004), Vector3(0.06, 0.24, 0.034), C_LICHEN)


## One carved glyph on a relief plane facing +Z (mirror by passing a negative
## z sign). `kind` cycles through the stone-carving alphabet. Bars are prism
## plates with real thickness, so grazing light catches them as relief.
func _glyph(st: SurfaceTool, center: Vector2, z: float, kind: int, scale: float, thick: float, col: Color) -> void:
	var x: float = center.x
	var y: float = center.y
	var w: float = 0.045 * scale
	var l: float = 0.15 * scale
	match kind % 6:
		0:  # pillar with lintel
			_prism_xy(st, Vector3(x, y, z), Vector3(w, l, thick), 0.0, col)
			_prism_xy(st, Vector3(x, y + 0.05 * scale, z), Vector3(0.13 * scale, w, thick), 0.0, col)
		1:  # upward chevron
			_prism_xy(st, Vector3(x - 0.045 * scale, y - 0.01 * scale, z), Vector3(w, l, thick), -0.62, col)
			_prism_xy(st, Vector3(x + 0.045 * scale, y - 0.01 * scale, z), Vector3(w, l, thick), 0.62, col)
		2:  # diamond medallion
			_prism_xy(st, Vector3(x, y, z), Vector3(0.105 * scale, 0.105 * scale, thick), PI * 0.25, col)
		3:  # crossed bars
			_prism_xy(st, Vector3(x, y, z), Vector3(w, l, thick), 0.0, col)
			_prism_xy(st, Vector3(x, y + 0.01 * scale, z), Vector3(0.14 * scale, w, thick), 0.0, col)
		4:  # twin bars
			_prism_xy(st, Vector3(x, y + 0.034 * scale, z), Vector3(0.15 * scale, w, thick), 0.0, col)
			_prism_xy(st, Vector3(x, y - 0.034 * scale, z), Vector3(0.15 * scale, w, thick), 0.0, col)
		_:  # downward chevron
			_prism_xy(st, Vector3(x - 0.04 * scale, y + 0.01 * scale, z), Vector3(w, l, thick), 0.66, col)
			_prism_xy(st, Vector3(x + 0.04 * scale, y + 0.01 * scale, z), Vector3(w, l, thick), -0.66, col)


## A pair of diagonal prisms forming a carved chevron / arrowhead.
func _chevron(st: SurfaceTool, center: Vector2, z: float, scale: float, thick: float, col: Color) -> void:
	_prism_xy(st, Vector3(center.x - 0.05 * scale, center.y, z), Vector3(0.042 * scale, 0.17 * scale, thick), -0.62, col)
	_prism_xy(st, Vector3(center.x + 0.05 * scale, center.y, z), Vector3(0.042 * scale, 0.17 * scale, thick), 0.62, col)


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
	_hexahedron(st, b, t, col)


## A box in the XY plane rotated around Z by `angle` (radians) and centred on
## `center`. `size.z` is the relief thickness; width is along local X and
## length along local Y before the rotation.
func _prism_xy(st: SurfaceTool, center: Vector3, size: Vector3, angle: float, col: Color) -> void:
	var hw: float = size.x * 0.5
	var hl: float = size.y * 0.5
	var ht: float = size.z * 0.5
	var ca: float = cos(angle)
	var sa: float = sin(angle)
	var raw_b := [
		Vector3(-hw, -hl, -ht), Vector3(hw, -hl, -ht),
		Vector3(hw, -hl, ht), Vector3(-hw, -hl, ht),
	]
	var raw_t := [
		Vector3(-hw, hl, -ht), Vector3(hw, hl, -ht),
		Vector3(hw, hl, ht), Vector3(-hw, hl, ht),
	]
	var b: Array = []
	var t: Array = []
	for p in raw_b:
		b.append(Vector3(p.x * ca - p.y * sa, p.x * sa + p.y * ca, p.z) + center)
	for p in raw_t:
		t.append(Vector3(p.x * ca - p.y * sa, p.x * sa + p.y * ca, p.z) + center)
	_hexahedron(st, b, t, col)


## Six flat-shaded faces from bottom (b) and top (t) corner rings ordered
## 0=(-x,-z) 1=(+x,-z) 2=(+x,+z) 3=(-x,+z).
func _hexahedron(st: SurfaceTool, b: Array, t: Array, col: Color) -> void:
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
