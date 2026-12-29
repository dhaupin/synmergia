## test_terrain_module_split -- R6 of labs/OPTIMIZATION_NIGHT.md: the
## authored world layout anchors were extracted from terrain_gen.gd into
## scenes/worlds/terrain_layout.gd with NO behaviour change.
##
## What this pins:
##   1. the module exists and loads;
##   2. TerrainGen still EXPOSES every extracted law as a static function
##      (the public facade: thin wrappers, checked through the script's own
##      method list) and every moved constant is re-exported unchanged;
##   3. the facade answers IDENTICALLY to the module (exact `==`, floats
##      included) across spawn, tangent offsets, the cove shelf bands and
##      the antipode -- a wrapper that drifted by one ULP fails here;
##   4. pinned values (cove axis, shelf heights, waterline, pier head,
##      detail anchor, sun-pans factors, SPAWN_HEIGHT) so a changed formula
##      fails even if facade and module drift together;
##   5. the functions that STAYED on TerrainGen because they preload the
##      terrain backend (strait_center_dir, spawn_table_anchor) still read
##      the moved sun-pans law and answer as before.
##
## Run: godot --headless --path game --script res://tests/test_terrain_module_split.gd
extends SceneTree

const GEN_PATH := "res://scenes/worlds/terrain_gen.gd"
const MODULE_PATH := "res://scenes/worlds/terrain_layout.gd"
## The extracted functions (the public facade TerrainGen must keep).
const EXTRACTED_FUNCS: Array = ["cove_axis", "cove_bearing_dir", "cove_shelf_h",
	"cove_waterline_ang", "pier_plank_dirs", "pier_head_dir", "pier_berth_dir",
	"detail_anchors", "sun_pans_dir", "sun_pans_factor", "_sun_pans_island",
	"capitol_dir"]

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	var abs_module: String = ProjectSettings.globalize_path(MODULE_PATH)
	_check("module file exists on disk (%s)" % MODULE_PATH, FileAccess.file_exists(abs_module))
	var Gen = load(GEN_PATH)
	var Mod = load(MODULE_PATH)
	_check("terrain_gen.gd loads", Gen != null)
	_check("terrain_layout.gd loads", Mod != null)
	if Gen == null or Mod == null:
		_finish()
		return
	_check("module and facade are distinct scripts", Gen != Mod)

	# -- 1. the facade still exposes every extracted law as a static method --
	var method_names: Dictionary = {}
	for m in Gen.get_script_method_list():
		method_names[str(m.get("name", ""))] = true
	var missing: Array = []
	for fn in EXTRACTED_FUNCS:
		if not method_names.has(str(fn)):
			missing.append(fn)
	_check("TerrainGen exposes all %d extracted functions as static methods (missing=%s)" % [EXTRACTED_FUNCS.size(), str(missing)],
		missing.is_empty())
	var mod_names: Dictionary = {}
	for m in Mod.get_script_method_list():
		mod_names[str(m.get("name", ""))] = true
	var mod_missing: Array = []
	for fn in EXTRACTED_FUNCS:
		if not mod_names.has(str(fn)):
			mod_missing.append(fn)
	_check("terrain_layout.gd defines all %d extracted functions (missing=%s)" % [EXTRACTED_FUNCS.size(), str(mod_missing)],
		mod_missing.is_empty() and Mod.get_script_method_list().size() > 0)

	# -- 2. moved constants are re-exported with the same values -------------
	_check("constant re-exports: cove/capitol flat",
		Gen.COVE_BEARING_DEG == 90.0 and Mod.COVE_BEARING_DEG == 90.0
			and Gen.COVE_HALF_WIDTH == 0.15 and Gen.CAPITOL_FLAT_IN_ANG == 0.043
			and Gen.CAPITOL_FLAT_OUT_ANG == 0.055 and Gen.CAPITOL_BASE_LIFT == 22.0
			and Gen.COVE_FLOOR_DROP == 8.0 and Gen.COVE_SALT == 733)
	_check("constant re-exports: cove shelf/LOD + village hillside",
		Gen.COVE_BANK_OUT_ANG == 0.0585 and Gen.COVE_STRAND_LIFT == 0.9
			and Gen.COVE_STRAND_OUT_ANG == 0.0592 and Gen.COVE_BEACH_OUT_ANG == 0.0604
			and Gen.COVE_BEACH_DROP == 1.6 and Gen.COVE_SEABED_OUT_ANG == 0.0660
			and Gen.COVE_LOD_ANCHOR_ANG == 0.0600 and Gen.COVE_LOD_CELL_M == 6.0
			and Gen.COVE_LOD_HALF_X_M == 144.0 and Gen.COVE_LOD_Z_LO_M == -150.0
			and Gen.COVE_LOD_Z_HI_M == 150.0 and Gen.COVE_LOD_MARGIN_M == 120.0
			and Gen.COVE_LOD_MARGIN_CELLS == 2
			and Gen.VILLAGE_HILLSIDE_LIFT == 19.0 and Mod.VILLAGE_HILLSIDE_LIFT == 19.0
			and Gen.SPAWN_HEIGHT == 28.0)
	_check("constant re-exports: pier law",
		Gen.PIER_START_ANG == 0.0590 and Gen.PIER_STEP_ANG == 0.00036
			and Gen.PIER_PLANK_COUNT == 6 and Gen.PIER_PLANK_LEN_M == 6.6
			and Gen.PIER_HEAD_HALF_ANG == 0.000105 and Gen.PIER_DECK_CLEAR == 1.125
			and Gen.PIER_BERTH_SIDE_ANG == 0.00024)
	_check("constant re-exports: sun pans + spawn center",
		Gen.SUN_PANS_HEAT == 0.08 and Gen.SUN_PANS_DRY == 0.48 and Gen.SUN_PANS_ANG == 0.028
			and Mod.SUN_PANS_ANG == 0.028
			and Gen.SPAWN_CENTER == Vector3(1.0, 0.0, 0.0)
			and Mod.SPAWN_CENTER == Vector3(1.0, 0.0, 0.0))

	# -- 3. facade == module, EXACT, over a set of directions ----------------
	var spawn: Vector3 = Gen.SPAWN_CENTER
	var d_bearing: Vector3 = Gen.cove_bearing_dir(37.0, 0.21)
	var d_north: Vector3 = (spawn + Vector3(0.0, 0.0, 1.0) * 0.004).normalized()
	var d_up: Vector3 = (spawn + Vector3(0.0, 1.0, 0.0) * 0.008).normalized()
	var d_anti: Vector3 = -spawn
	var dirs: Array = [spawn, d_bearing, d_north, d_up, d_anti]
	var eq_axis: bool = Gen.cove_axis() == Mod.cove_axis()
	var eq_bearing: bool = Gen.cove_bearing_dir(37.0, 0.21) == Mod.cove_bearing_dir(37.0, 0.21)
	_check("cove_axis / cove_bearing_dir facade == module", eq_axis and eq_bearing)
	var shelf_eq: bool = true
	for a in [0.0, 0.043, 0.050, 0.055, 0.0585, 0.0592, 0.0597, 0.0604, 0.064, 0.0660, 0.08]:
		if Gen.cove_shelf_h(float(a), 5.4) != Mod.cove_shelf_h(float(a), 5.4):
			shelf_eq = false
		if Gen.cove_shelf_h(float(a), 2.0) != Mod.cove_shelf_h(float(a), 2.0):
			shelf_eq = false
	_check("cove_shelf_h facade == module across every shelf band (exact)", shelf_eq)
	_check("cove_waterline_ang facade == module", Gen.cove_waterline_ang(5.4) == Mod.cove_waterline_ang(5.4)
		and Gen.cove_waterline_ang(2.0) == Mod.cove_waterline_ang(2.0))
	_check("pier law facade == module (planks, head, berth)",
		Gen.pier_plank_dirs() == Mod.pier_plank_dirs()
			and Gen.pier_head_dir() == Mod.pier_head_dir()
			and Gen.pier_berth_dir() == Mod.pier_berth_dir())
	var da_g: Array = Gen.detail_anchors()
	var da_m: Array = Mod.detail_anchors()
	var da_eq: bool = da_g.size() == 1 and da_m.size() == 1
	if da_eq:
		var a0: Dictionary = da_g[0]
		var b0: Dictionary = da_m[0]
		da_eq = a0["dir"] == b0["dir"] and a0["cell_m"] == b0["cell_m"]
		da_eq = da_eq and a0["core_x"] == b0["core_x"] and a0["core_z"] == b0["core_z"]
		da_eq = da_eq and a0["margin_m"] == b0["margin_m"] and a0["margin_cells"] == b0["margin_cells"]
	_check("detail_anchors facade == module (every field exact)", da_eq)
	var eq_pans: bool = Gen.sun_pans_dir() == Mod.sun_pans_dir()
	var eq_factor: bool = true
	var eq_island: bool = true
	for d in dirs:
		if Gen.sun_pans_factor(d) != Mod.sun_pans_factor(d):
			eq_factor = false
		if Gen._sun_pans_island(d) != Mod._sun_pans_island(d):
			eq_island = false
	var pans: Vector3 = Gen.sun_pans_dir()
	var pans_off: Vector3 = (pans + Vector3(0.0, 1.0, 0.0).cross(pans).normalized() * sin(Gen.SUN_PANS_ANG * 0.8)).normalized()
	if Gen.sun_pans_factor(pans_off) != Mod.sun_pans_factor(pans_off):
		eq_factor = false
	if Gen._sun_pans_island(pans_off) != Mod._sun_pans_island(pans_off):
		eq_island = false
	_check("sun_pans_dir / sun_pans_factor / _sun_pans_island facade == module (exact)",
		eq_pans and eq_factor and eq_island)
	_check("capitol_dir facade == module", Gen.capitol_dir() == Mod.capitol_dir())

	# -- 4. pinned values (a drifted formula fails even if both drift) ------
	_check("pin: cove_axis (0.9988, 0.04898, 0)",
		Gen.cove_axis().is_equal_approx(Vector3(0.9988, 0.04898, 0.0)))
	_check("pin: cove_bearing_dir(37, 0.21) = (0.978031, 0.125454, -0.166483)",
		Gen.cove_bearing_dir(37.0, 0.21).is_equal_approx(Vector3(0.978031, 0.125454, -0.166483)))
	_check("pin: cove_shelf_h(0.055, 5.4) = 27.4 (flat rim = sea + 22) and (0.0596, 5.4) = 5.65185",
		absf(Gen.cove_shelf_h(0.055, 5.4) - 27.4) < 0.0001
			and absf(Gen.cove_shelf_h(0.0596, 5.4) - 5.65185185185186) < 0.001)
	_check("pin: cove_waterline_ang(5.4) = 0.05968665",
		absf(Gen.cove_waterline_ang(5.4) - 0.05968665) < 0.000001)
	_check("pin: pier_head_dir = (0.998124, 0.061227, 0), berth z = 0.00024",
		Gen.pier_head_dir().is_equal_approx(Vector3(0.998124, 0.061227, 0.0))
			and absf(Gen.pier_berth_dir().z - 0.00024) < 0.00001
			and Gen.pier_plank_dirs().size() == 6)
	_check("pin: detail_anchors[0] dir = (0.998201, 0.059964, 0), cell 6 m, core z [-150, 150]",
		da_g.size() == 1 and (da_g[0]["dir"] as Vector3).is_equal_approx(Vector3(0.998201, 0.059964, 0.0))
			and float(da_g[0]["cell_m"]) == 6.0 and da_g[0]["core_z"] == Vector2(-150.0, 150.0))
	_check("pin: sun_pans_dir = (-0.57735, 0.57735, -0.57735); factor/island at 0.8*SUN_PANS_ANG = 0.19861 / 0.41768",
		Gen.sun_pans_dir().is_equal_approx(Vector3(-0.57735, 0.57735, -0.57735))
			and absf(Gen.sun_pans_factor(pans_off) - 0.19860522342063) < 0.00001
			and absf(Gen._sun_pans_island(pans_off) - 0.41767663643749) < 0.00001
			and Gen.sun_pans_factor(pans) == 1.0 and Gen._sun_pans_island(pans) == 1.0)
	_check("pin: capitol_dir = cove_axis; SPAWN_HEIGHT = 28.0; SPAWN_FLAT_FULL_ANG = 0.016",
		Gen.capitol_dir() == Gen.cove_axis() and Gen.SPAWN_HEIGHT == 28.0
			and absf(Gen.SPAWN_FLAT_FULL_ANG - 0.016) < 0.000001)

	# -- 5. the anchors that stayed on TerrainGen still read the moved law ---
	_check("spawn_table_anchor('spawn_sun_pans') still resolves sun_pans_dir",
		Gen.spawn_table_anchor("spawn_sun_pans") == Gen.sun_pans_dir())
	_check("spawn_table_anchor('spawn_sundered_sea') still resolves the strait anchor",
		Gen.spawn_table_anchor("spawn_sundered_sea") == Gen.strait_center_dir())
	_check("terrain_gen.gd keeps the facade preload of terrain_layout.gd",
		FileAccess.get_file_as_string("res://scenes/worlds/terrain_gen.gd").contains(
			"const TerrainLayout = preload(\"res://scenes/worlds/terrain_layout.gd\")"))

	_finish()


func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("PASSED: %s" % label)
	else:
		_failed += 1
		print("FAILED: %s" % label)


func _finish() -> void:
	print("")
	print("--- RESULTS: %d passed, %d failed (%s) ---" % [_passed, _failed, "OK" if _failed == 0 else "FAILED"])
	quit(0 if _failed == 0 and _passed > 0 else 1)
