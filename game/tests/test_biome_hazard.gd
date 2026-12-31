## Receipt: round 29/30 biome-gated hazards and the badlands harvest seam.
##
## Proves with the real DataService, TerrainGen, WorldHazard, HarvestService,
## PlayerBase and the shipped records:
##   * the BADLANDS biome carries the authored "heat" hazard and the TUNDRA
##     biome carries the authored "cold" hazard, no other biome carries one,
##     and the Emberreach Arch / Pale Cairn seats test BADLANDS -> heat and
##     TUNDRA -> cold;
##   * the decimal accumulator pays whole points on the real body
##     take_damage door, resets when leaving the hazard biome, and the ward
##     still mitigates through WorldHazard.mitigate;
##   * the red-country harvest seam is authored on the badlands biome zone and
##     installs through the one HarvestService catalog door (the resource is
##     gated to that biome site).
##
## Run: godot --headless --path game --script res://tests/test_biome_hazard.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const BiomeHazard = preload("res://core/world/biome_hazard.gd")
const WorldHazard = preload("res://core/schemas/world_hazard.gd")
const RegionPins = preload("res://core/world/region_pins.gd")

var _pass: int = 0
var _fail: int = 0


class WardStub:
	extends RefCounted
	var ward: float = 0.5
	func get_world_ward(_hazard: String) -> float:
		return ward


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS " + label + ("" if detail == "" else " (" + detail + ")"))
	else:
		_fail += 1
		print("  FAIL " + label + ("" if detail == "" else " (" + detail + ")"))


func _finish() -> void:
	print("--- BIOME HAZARD RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	_check(ds != null, "DataService autoload present")
	if ds == null:
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()
	ds.load_landmarks()

	# --- A. THE HAZARD IS GATED BY BIOME -----------------------------------
	var band_row: Dictionary = BiomeHazard.HAZARD_BY_BIOME.get(TerrainGen.BiomeId.BADLANDS, {})
	_check(str(band_row.get("hazard", "")) == "heat" and float(band_row.get("dps", 0.0)) > 0.0,
		"BADLANDS authors the heat hazard with a positive dps (%s)" % str(band_row))
	var tundra_row: Dictionary = BiomeHazard.HAZARD_BY_BIOME.get(TerrainGen.BiomeId.TUNDRA, {})
	_check(str(tundra_row.get("hazard", "")) == "cold" and float(tundra_row.get("dps", 0.0)) > 0.0,
		"TUNDRA authors the cold hazard with a positive dps (%s)" % str(tundra_row))
	var extra: Array = []
	for bid in BiomeHazard.HAZARD_BY_BIOME.keys():
		if int(bid) == TerrainGen.BiomeId.BADLANDS and str(BiomeHazard.HAZARD_BY_BIOME[bid].get("hazard", "")) == "heat":
			continue
		if int(bid) == TerrainGen.BiomeId.TUNDRA and str(BiomeHazard.HAZARD_BY_BIOME[bid].get("hazard", "")) == "cold":
			continue
		extra.append(bid)
	_check(extra.is_empty(), "no other biome authors a hazard and BADLANDS/TUNDRA use the heat/cold keys", str(extra))
	_check(WorldHazard.is_hazard(BiomeHazard.hazard_for_biome(TerrainGen.BiomeId.BADLANDS))
			and WorldHazard.is_hazard(BiomeHazard.hazard_for_biome(TerrainGen.BiomeId.TUNDRA)),
		"both biome hazard keys resolve the WorldHazard vocabulary")
	_check(BiomeHazard.hazard_for_biome(TerrainGen.BiomeId.GRASSLAND) == "",
		"a temperate biome carries no biome hazard")

	var lm = ds.get_landmark("landmark_biome_badlands_arch")
	_check(lm != null, "the Emberreach Arch landmark resolves")
	var arch_dir: Vector3 = lm.dir_normalized() if lm != null and lm.has_position() else Vector3.ZERO
	_check(arch_dir != Vector3.ZERO and BiomeHazard.hazard_for_dir(arch_dir) == "heat",
		"the Emberreach Arch seat resolves BADLANDS and therefore the heat hazard")
	var tun_lm = ds.get_landmark("landmark_biome_tundra_cairn")
	_check(tun_lm != null, "the Pale Cairn landmark resolves")
	var tundra_dir: Vector3 = tun_lm.dir_normalized() if tun_lm != null and tun_lm.has_position() else Vector3.ZERO
	_check(tundra_dir != Vector3.ZERO and BiomeHazard.hazard_for_dir(tundra_dir) == "cold",
		"the Pale Cairn seat resolves TUNDRA and therefore the cold hazard")
	_check(BiomeHazard.hazard_for_dir(TerrainGen.SPAWN_CENTER.normalized()) == "",
		"the spawn meadow carries no biome hazard")

	# --- B. THE ACCUMULATOR AND THE WARD -----------------------------------
	var first: Dictionary = BiomeHazard.step(0.0, 2.5, arch_dir)
	_check(str(first.get("hazard", "")) == "heat" and int(first.get("damage", 0)) == 2
			and is_equal_approx(float(first.get("debt", 0.0)), 0.5),
		"2.5 s in the badlands pays 2 whole heat points and carries 0.5 s", str(first))
	var second: Dictionary = BiomeHazard.step(float(first.get("debt", 0.0)), 0.5, arch_dir)
	_check(int(second.get("damage", 0)) == 1 and is_equal_approx(float(second.get("debt", 0.0)), 0.0),
		"the carried 0.5 s completes the next point", str(second))
	var clear: Dictionary = BiomeHazard.step(0.75, 1.0, TerrainGen.SPAWN_CENTER.normalized())
	_check(int(clear.get("damage", 0)) == 0 and is_equal_approx(float(clear.get("debt", 0.0)), 0.0),
		"leaving the badlands clears the hazard debt", str(clear))
	var cold_first: Dictionary = BiomeHazard.step(0.0, 2.5, tundra_dir)
	_check(str(cold_first.get("hazard", "")) == "cold" and int(cold_first.get("damage", 0)) == 2
			and is_equal_approx(float(cold_first.get("debt", 0.0)), 0.5),
		"2.5 s on the tundra pays 2 whole cold points and carries 0.5 s", str(cold_first))
	var cold_clear: Dictionary = BiomeHazard.step(0.5, 1.0, TerrainGen.SPAWN_CENTER.normalized())
	_check(int(cold_clear.get("damage", 0)) == 0 and is_equal_approx(float(cold_clear.get("debt", 0.0)), 0.0),
		"leaving the tundra clears the hazard debt", str(cold_clear))

	var stub := WardStub.new()
	_check(WorldHazard.mitigate(stub, 10, "heat") == 5,
		"a 50 percent heat ward halves a heat hit through the one WorldHazard law")
	_check(WorldHazard.mitigate(stub, 10, "cold") == 5,
		"an off-focus hazard still uses the baseline ward")

	# --- C. THE REAL BODY DOOR ---------------------------------------------
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = "biome_hazard_probe"
	body.display_name = "Biome Hazard Probe"
	body.name = "BiomeHazardProbeBody"
	root.add_child(body)
	await process_frame
	_check(body.health_component != null and int(body.health_component.current_health) > 0,
		"the real player body mounts its health component")
	if body.health_component != null:
		var hp_before: int = int(body.health_component.current_health)
		var dealt: int = int(body.tick_biome_hazard(2.5, arch_dir))
		var hp_after: int = int(body.health_component.current_health)
		_check(dealt > 0 and hp_before - hp_after > 0 and hp_before - hp_after <= dealt,
			"tick_biome_hazard lands its heat damage on the real body (%d dealt, %d -> %d)" % [dealt, hp_before, hp_after])
		var left: int = int(body.tick_biome_hazard(0.25, TerrainGen.SPAWN_CENTER.normalized()))
		_check(left == 0, "a hazard-free tick deals nothing")
		var hp_before_cold: int = int(body.health_component.current_health)
		var cold_dealt: int = int(body.tick_biome_hazard(2.5, tundra_dir))
		var hp_after_cold: int = int(body.health_component.current_health)
		_check(cold_dealt > 0 and hp_before_cold - hp_after_cold > 0 and hp_before_cold - hp_after_cold <= cold_dealt,
			"tick_biome_hazard lands its cold damage on the real body (%d dealt, %d -> %d)" % [cold_dealt, hp_before_cold, hp_after_cold])
	root.remove_child(body)
	body.queue_free()
	await process_frame

	# --- D. THE BADLANDS-GATED HARVEST RESOURCE ----------------------------
	var rows: Array = ds.get_harvest_nodes() if ds.has_method("get_harvest_nodes") else []
	var row: Dictionary = {}
	for r in rows:
		if r is Dictionary and str(r.get("id", "")) == "node_emberreach_iron_seam":
			row = r
			break
	_check(not row.is_empty(), "the Emberreach iron seam row is authored in the harvest catalog")
	_check(str(row.get("zone_id", "")) == "zone_biome_badlands_arch"
			and str(row.get("item_id", "")) == "res_iron_ore"
			and str(row.get("loot_table_id", "")) == "loot_pan_dust",
		"the seam sits on the badlands zone and names its real item and loot table", str(row))
	var anchor = RegionPins.landmark_direction("zone_biome_badlands_arch")
	_check(anchor is Vector3 and BiomeHazard.hazard_for_dir(anchor) == "heat",
		"the seam's zone anchor resolves the BADLANDS biome, so the resource is gated to it")
	var hs = root.get_node_or_null("HarvestService")
	var report: Dictionary = hs.install_catalog(rows) if hs != null and hs.has_method("install_catalog") else {}
	var installed_ids: Array = hs.node_ids() if hs != null and hs.has_method("node_ids") else []
	_check(int(report.get("installed", 0)) >= 3 and (report.get("refused", []) as Array).is_empty()
			and installed_ids.has("node_emberreach_iron_seam"),
		"the seam installs through the one catalog door (%s)" % str(report))

	_finish()
