## test_village_look_round10.gd -- AAA round 10: village architecture + prop dress.
##
## Visual-only pass over StarterVillage / VillageProps. The authored layout
## stays exact (four built rows, the same names, the same seat law); the new
## checks fail on the pre-round-10 tree, where the roofs were bare prisms, the
## doors had no ironwork, the store had no valance and the prop arches were
## three plain boxes.
##
## Before this pass the structures held 58 / 39 / 6 / 58 / 287 meshes (hall,
## forge, signpost, store, harbor); the count legs below red on that tree.
##
##   R1  hall: shingle courses, quoins, gable braces + rear attic window,
##       iron door ring + straps (iron dress weight), two wall lanterns,
##       chimney dress;
##   R2  forge: shingle courses, knee braces, three hanging tool rings on the
##       iron dress weight, coal, quench trough water, bronze crest;
##   R3  signpost: bronze arrowheads/plaques and a hanging lantern;
##   R4  store: shingle courses, nine scalloped valance drops (canvas dress
##       weight), hanging-wares rack, sacks, iron door ring + ironwork, bronze
##       sign emblem;
##   R5  harbor: shingle courses, drying rack, sacks and rope-wrapped
##       bollards, coils and davit sheave (rope + iron dress weight), pennant
##       (harbor mesh weight only ever climbs);
##
## The rings, rope coils, davit sheave and awning valance drops carry no names,
## so the dress fold packs them into their material's draw: the shape legs
## below count WEIGHT per colour (merged_from), not raw node count or tori.
##   R6  props: Moon Gate approach, bout-stone arches with rune plates and a
##       stele, ankh pedestal footing, and the sink shrine's ribs/flutes;
##   R7  law unchanged: the four built rows and the nine prop seats still
##       resolve, and no new material is near-black.
## Run: godot --headless --path . --script res://tests/test_village_look_round10.gd
extends SceneTree

const BUILDER_PATH := "res://entities/starter_village.gd"
const SCHEMA_PATH := "res://core/schemas/village_frame_data.gd"
const RECORD_PATH := "res://data/balance/village_frames.tres"
const PROPS_PATH := "res://entities/village_props.gd"
const RADIUS_M := 100.0
const TILE_LIFT_M := 0.52
const MIN_ALBEDO_LUMA := 0.05

const C_ROOF_TRIM := Color(0.58, 0.36, 0.25)
const C_BRONZE := Color(0.64, 0.47, 0.20)
const C_SACK := Color(0.66, 0.58, 0.42)
const C_COAL := Color(0.17, 0.16, 0.16)
const C_TROUGH := Color(0.26, 0.40, 0.46)
const C_IRON := Color(0.30, 0.31, 0.34)
const C_ROPE := Color(0.58, 0.50, 0.35)
const C_CANVAS := Color(0.82, 0.80, 0.74)
const C_CANVAS_STRIPE := Color(0.62, 0.30, 0.22)

var _pass: int = 0
var _fail: int = 0


func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _flat(_d: Vector3) -> float:
	return 0.0


func _init() -> void:
	call_deferred("_run")


func _meshes(node: Node) -> Array:
	if node == null:
		return []
	return node.find_children("*", "MeshInstance3D", true, false)


func _mat_color(mi: MeshInstance3D) -> Color:
	var m = mi.material_override
	if m is StandardMaterial3D:
		return (m as StandardMaterial3D).albedo_color
	return Color(-1, -1, -1)


## DRESS WEIGHT, not node count: the dress fold (core/world/dress_merge.gd)
## appends every unnamed leaf that shares a material into ONE mesh carrying
## `merged_from`. Count what each fold ate, or a law about the authored dress
## fails the very change it should welcome.
func _weight(meshes: Array) -> int:
	var n: int = 0
	for mi in meshes:
		n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	return n


func _count_color(meshes: Array, c: Color) -> int:
	var n: int = 0
	for mi in meshes:
		if _mat_color(mi).is_equal_approx(c):
			n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	return n


func _count_emissive(meshes: Array) -> int:
	var n: int = 0
	for mi in meshes:
		var m = mi.material_override
		if m is StandardMaterial3D and (m as StandardMaterial3D).emission_enabled \
				and (m as StandardMaterial3D).emission_energy_multiplier > 0.0:
			n += int(mi.get_meta("merged_from", 0)) if mi.has_meta("merged_from") else 1
	return n


func _count_tori(meshes: Array) -> int:
	var n: int = 0
	for mi in meshes:
		if mi.mesh is TorusMesh:
			n += 1
	return n


func _run() -> void:
	var schema = load(SCHEMA_PATH)
	var builder = load(BUILDER_PATH)
	var record = load(RECORD_PATH)
	var VP = load(PROPS_PATH)
	_check(schema != null and builder != null and record != null and VP != null,
		"R0 the builder, schema, record and prop builder all load")
	if schema == null or builder == null or record == null or VP == null:
		_finish()
		return
	_check(schema.install(record), "R0 the shipped frame record installs")
	var parent := Node3D.new()
	root.add_child(parent)
	var village: Node3D = builder.build(parent, RADIUS_M, TILE_LIFT_M, Callable(self, "_flat"))
	var built: Array = (village.get_meta("village_frames", {}) as Dictionary).get("built", [])
	_check(built.size() == 4, "R7 the four authored rows still build (%d)" % built.size())

	var hall: Node3D = village.get_node_or_null("VillageHall") as Node3D
	var forge: Node3D = village.get_node_or_null("ForgeStall") as Node3D
	var signpost: Node3D = village.get_node_or_null("WaySignpost") as Node3D
	var store: Node3D = village.get_node_or_null("GeneralStore") as Node3D
	var harbor: Node3D = village.get_node_or_null("HarborDock") as Node3D

	# R1: the elder's hall.
	var h_meshes: Array = _meshes(hall)
	var h_w: int = _weight(h_meshes)
	_check(hall != null and h_w >= 140,
		"R1 the hall carries its architectural dress (%d dress weight, old 58)" % h_w)
	_check(_count_color(h_meshes, C_ROOF_TRIM) >= 11,
		"R1 the hall roof has shingle courses + ridge tiles (%d)" % _count_color(h_meshes, C_ROOF_TRIM))
	_check(_count_color(h_meshes, C_BRONZE) >= 1 and _count_color(h_meshes, C_IRON) >= 10,
		"R1 the hall carries its bronze emblem and iron dress incl. the door ring (%d iron weight)" % _count_color(h_meshes, C_IRON))
	_check(_count_emissive(h_meshes) >= 8,
		"R1 the hall windows + two lanterns glow (%d emissive meshes)" % _count_emissive(h_meshes))

	# R2: the forge.
	var f_meshes: Array = _meshes(forge)
	var f_w: int = _weight(f_meshes)
	_check(forge != null and f_w >= 72,
		"R2 the forge carries its architectural dress (%d dress weight, old 39)" % f_w)
	_check(_count_color(f_meshes, C_ROOF_TRIM) >= 7,
		"R2 the forge roof has shingle courses + ridge tiles (%d)" % _count_color(f_meshes, C_ROOF_TRIM))
	_check(_count_color(f_meshes, C_IRON) >= 20,
		"R2 three iron rings hang on the side tool rail and ride the iron dress (%d iron weight)" % _count_color(f_meshes, C_IRON))
	_check(_count_color(f_meshes, C_COAL) >= 4 and _count_color(f_meshes, C_TROUGH) >= 1,
		"R2 coal heap (%d) and the quench trough water sheet (%d)"
			% [_count_color(f_meshes, C_COAL), _count_color(f_meshes, C_TROUGH)])
	_check(_count_color(f_meshes, C_BRONZE) >= 1, "R2 the forge carries its bronze crest")

	# R3: the way signpost.
	var s_meshes: Array = _meshes(signpost)
	var s_w: int = _weight(s_meshes)
	_check(signpost != null and s_w >= 20,
		"R3 the signpost carries its bronze + lantern dress (%d dress weight, old 6)" % s_w)
	_check(_count_color(s_meshes, C_BRONZE) >= 6 and _count_emissive(s_meshes) >= 1,
		"R3 seven bronze dress pieces and a hanging lantern (%d bronze, %d emissive)"
			% [_count_color(s_meshes, C_BRONZE), _count_emissive(s_meshes)])

	# R4: the general store.
	var st_meshes: Array = _meshes(store)
	_check(store != null and _weight(st_meshes) >= 115,
		"R4 the store carries its architectural dress (%d dress weight, old 58)" % _weight(st_meshes))
	_check(_count_color(st_meshes, C_CANVAS) >= 10 and _count_color(st_meshes, C_CANVAS_STRIPE) >= 11,
		"R4 nine scalloped valance drops hang under the awning and ride the canvas dress (%d canvas, %d stripe weight)"
			% [_count_color(st_meshes, C_CANVAS), _count_color(st_meshes, C_CANVAS_STRIPE)])
	_check(_count_color(st_meshes, C_ROOF_TRIM) >= 7,
		"R4 the store roof has shingle courses + ridge crest (%d)" % _count_color(st_meshes, C_ROOF_TRIM))
	_check(_count_color(st_meshes, C_SACK) >= 2 and _count_color(st_meshes, C_BRONZE) >= 2,
		"R4 store sacks (%d) and bronze sign dress (%d)"
			% [_count_color(st_meshes, C_SACK), _count_color(st_meshes, C_BRONZE)])
	_check(_count_color(st_meshes, C_IRON) >= 11,
		"R4 the store door carries its ring pull and ironwork (%d iron weight)" % _count_color(st_meshes, C_IRON))

	# R5: the harbor dock.
	var hb_meshes: Array = _meshes(harbor)
	_check(harbor != null and _weight(hb_meshes) >= 340,
		"R5 the harbor dress only grows (%d dress weight, old 287, gate >= 270)" % _weight(hb_meshes))
	_check(_count_color(hb_meshes, C_ROOF_TRIM) >= 6,
		"R5 the goods-shed roof has shingle courses + ridge crest (%d)" % _count_color(hb_meshes, C_ROOF_TRIM))
	_check(_count_color(hb_meshes, C_SACK) >= 6,
		"R5 sacks stacked on the wharf and the pier head (%d)" % _count_color(hb_meshes, C_SACK))
	_check(_count_color(hb_meshes, C_ROPE) >= 41 and _count_color(hb_meshes, C_IRON) >= 54,
		"R5 rope wraps around the bollards join the coils and davit sheave (%d rope weight, %d iron weight)"
			% [_count_color(hb_meshes, C_ROPE), _count_color(hb_meshes, C_IRON)])

	# R7: no near-black material in the new dress.
	var dark: Array = []
	for node in [hall, forge, signpost, store, harbor]:
		for mi in _meshes(node):
			var m = mi.material_override
			if m is StandardMaterial3D:
				var c: Color = (m as StandardMaterial3D).albedo_color
				var luma: float = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
				if luma < MIN_ALBEDO_LUMA:
					dark.append("%s luma %.3f" % [c, luma])
	_check(dark.is_empty(), "R7 no round-10 material is near-black (%s)" % ", ".join(PackedStringArray(dark)))

	# R6: village prop dress.
	var gate: Node3D = VP._moongate("TestGate", Vector3.ZERO, Vector3(1, 0, 0))
	var g_meshes: Array = _meshes(gate)
	_check(gate != null and _weight(g_meshes) >= 14 and _count_emissive(g_meshes) >= 6,
		"R6 the Moon Gate gets its stone approach + rune pylons (%d dress weight, %d emissive)"
			% [_weight(g_meshes), _count_emissive(g_meshes)])
	if gate != null:
		gate.free()
	var arch := Area3D.new()
	VP._stone_arch(arch, Color(0.85, 0.68, 0.25))
	var a_meshes: Array = _meshes(arch)
	_check(a_meshes.size() >= 24 and _count_emissive(a_meshes) >= 8,
		"R6 the bout stone gets a stepped plinth, rune plates and a stele (%d meshes, %d emissive)"
			% [a_meshes.size(), _count_emissive(a_meshes)])
	arch.free()
	var ped := Node3D.new()
	VP._glow_column(ped, Color(0.95, 0.82, 0.30))
	var p_meshes: Array = _meshes(ped)
	_check(p_meshes.size() >= 7 and _count_emissive(p_meshes) >= 5,
		"R6 the ankh pedestal gets a footing step, collar and rune blocks (%d meshes, %d emissive)"
			% [p_meshes.size(), _count_emissive(p_meshes)])
	ped.free()
	var shrine: Node3D = VP._concord_shrine("TestShrine", Vector3.ZERO, Vector3(1, 0, 0))
	root.add_child(shrine)
	await process_frame
	await process_frame
	var sh_meshes: Array = _meshes(shrine)
	_check(_weight(sh_meshes) >= 20 and _count_tori(sh_meshes) >= 2,
		"R6 the sink shrine gets a stepped dais, collar, flutes and rune ribs (%d dress weight, %d tori)"
			% [_weight(sh_meshes), _count_tori(sh_meshes)])
	await process_frame
	if is_instance_valid(shrine):
		shrine.free()

	# R7: prop seats still resolve unchanged.
	var seats: Array = VP.structure_seats(20000.0)
	var want_seats: int = VP.VILLAGE_BATCH.size() + VP.CONCORD_BATCH.size() + VP.CAPITOL_BATCH.size()
	_check(seats.size() == want_seats,
		"R7 the prop seat law still resolves every authored beat (%d of %d)" % [seats.size(), want_seats])

	village.queue_free()
	parent.queue_free()
	if schema.has_method("uninstall"):
		schema.uninstall()
	_finish()


func _finish() -> void:
	print("test_village_look_round10: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
