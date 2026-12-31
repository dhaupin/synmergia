## BiomeHazard -- the authored biome environmental hazard law (round 29).
##
## The world already owns one hazard vocabulary (`WorldHazard`: heat, cold,
## storm, miasma, deep, void) and every body's tablet ward rides
## `take_damage(..., damage_type)`. Until now only the sea used it (the
## "drowning" -> deep alias). This law gates a hazard to a BIOME, not a zone
## or a scripted room: the broken red BADLANDS country carries a dry heat
## hazard, and the frozen TUNDRA plateau carries a cold hazard (round 30), so
## a body standing on that ground takes fractional damage of that type unless
## its equipped tablet wards it. The damage still lands through the body's
## real take_damage door, so mitigation stays one law.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WorldHazard = preload("res://core/schemas/world_hazard.gd")

## biome id -> {hazard: WorldHazard key, dps: points per second}.
const HAZARD_BY_BIOME := {
	TerrainGen.BiomeId.BADLANDS: {"hazard": "heat", "dps": 1.0},
	TerrainGen.BiomeId.TUNDRA: {"hazard": "cold", "dps": 1.0},
}


static func hazard_for_biome(biome_id: int) -> String:
	var row: Dictionary = HAZARD_BY_BIOME.get(biome_id, {})
	return str(row.get("hazard", ""))


static func dps_for_biome(biome_id: int) -> float:
	var row: Dictionary = HAZARD_BY_BIOME.get(biome_id, {})
	return float(row.get("dps", 0.0))


## The hazard key for a unit direction on the shipped world seed, or "".
static func hazard_for_dir(dir: Vector3, world_seed: PackedByteArray = PackedByteArray()) -> String:
	if dir.length_squared() <= 0.0:
		return ""
	if world_seed.is_empty():
		world_seed = TerrainGen.world_seed_bytes()
	return hazard_for_biome(TerrainGen.climate_biome_id(dir.normalized(), world_seed))


## Advance the decimal damage accumulator by `delta` seconds at `up_dir`.
## Returns {hazard, damage, debt}: `damage` is whole points to send through
## take_damage; a hazard-free biome clears the debt.
static func step(debt: float, delta: float, up_dir: Vector3, world_seed: PackedByteArray = PackedByteArray()) -> Dictionary:
	if up_dir.length_squared() <= 0.0:
		return {"hazard": "", "damage": 0, "debt": 0.0}
	if world_seed.is_empty():
		world_seed = TerrainGen.world_seed_bytes()
	var biome_id: int = TerrainGen.climate_biome_id(up_dir.normalized(), world_seed)
	var hazard: String = hazard_for_biome(biome_id)
	if hazard == "" or not WorldHazard.is_hazard(hazard) or delta <= 0.0:
		return {"hazard": "", "damage": 0, "debt": 0.0}
	var acc: float = maxf(0.0, debt) + dps_for_biome(biome_id) * delta
	var damage: int = int(floor(acc))
	return {"hazard": hazard, "damage": damage, "debt": acc - float(damage)}
