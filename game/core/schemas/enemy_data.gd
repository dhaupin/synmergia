## EnemyData - Enemy/NPC template definition
## Base schema for enemy templates
extends Resource
class_name EnemyData

const LootTableResolver = preload("res://core/schemas/loot_table_resolver.gd")
const StatId = preload("res://core/schemas/stat_id.gd")

enum EnemyType {
	NORMAL,
	ELITE,
	CHAMPION,
	BOSS,
	WORLD_BOSS,
	RAID_BOSS
}

@export var id: String = ""
@export var display_name: String = "Enemy"
@export var description: String = ""

# Classification
@export var enemy_type: EnemyType = EnemyType.NORMAL
@export var level: int = 1
@export var faction: String = "hostile"
@export var species_id: String = ""  # Links to Species for faction relationships

# Stats (base values)
@export var health: int = 100
@export var mana: int = 0
## THE body's movement/combat stamina pool. Authored per creature (a bear
## carries more than a wolf); apply_stats_to seeds the live Entity fields on
## every spawn path, scaled with level when the spawn raises it.
@export var stamina: int = 50

@export var strength: int = 10
@export var agility: int = 10
@export var intelligence: int = 5
@export var vitality: int = 10

# Combat stats
@export var attack_power: int = 10
## The enemy's own damage band. A swing rolls inside this pair; a broken
## weapon or an empty loadout never removes the body's authored band. Both
## zero falls back to attack_power, so older records keep a sane swing.
@export var attack_damage_min: int = 0
@export var attack_damage_max: int = 0
@export var spell_power: int = 5
@export var armor: int = 5
@export var resistance: int = 0
## Per-school resistance fractions, authored as school -> fraction. This is
## the enemy lane of the same canonical `resist_*` stats armor and shields
## use, so a fire-aligned elemental can be warded against its own school.
@export var damage_resists: Dictionary = {}

## Crit identity. Every enemy extends Entity, so crit already flows through
## the StatId formula (base + agility); these two author a template-specific
## bonus on top. A boss authors a high pair so its swings crit hard and often,
## while a trash mob leaves them at 0 and crits off agility alone.
@export var crit_chance: float = 0.0
@export var crit_damage: float = 0.0

# Attack settings
@export var attack_range: float = 2.0
@export var attack_speed: float = 1.0  # Attacks per second
@export var move_speed: float = 4.0

# AI settings
@export var aggro_range: float = 15.0  # Detection radius
@export var chase_range: float = 25.0  # How far enemy will chase
@export var wander_range: float = 5.0  # How far from spawn point they'll wander
@export var see_stealth: bool = false  # Can detect invisible targets

# Behavior flags
@export var is_aggressive: bool = true   # Attacks on sight
@export var is_passive: bool = false     # Only attacks when hit
@export var is_dummy: bool = false       # Training dummy: no retaliation, no loot, no rewards
@export var is_elite: bool = false
@export var is_boss: bool = false
@export var is_social: bool = true       # Calls for help when attacked

# Loot
@export var loot_table_id: String = ""
## The elite/boss seam: a SECOND table (elites carry a skill-book
## drop AND a forge-grade seam drop) rolled and APPENDED. Optional;
## empty means none.
@export var secondary_loot_table_id: String = ""
@export var gold_min: int = 0
@export var gold_max: int = 10
@export var xp_reward: int = 10

# Skills
@export var skills: Array[String] = []  # Skill IDs

## Optional equipment loadout: item ids the spawn equips on this body.
## Weapons, armor and shields all use the same Item records players use; an
## empty list means the enemy fights with its body alone. The order matters
## only for hand legality (two-handed weapon, then a wrist shield).
@export var equipment_ids: Array[String] = []

# Movement (Movement Design System). Empty = movement_standard humanoid
# profile; per-mob override for e.g. quadruped wolves.
@export var movement_profile_id: String = ""

# Hitbox (Hitbox Profile System). Empty = derived from animation_set
# via DataService.get_creature_hitbox_profile; per-mob override for
# odd body plans (a hovering boss, a wide colossus).
@export var hitbox_profile_id: String = ""

# Visual. model_id resolves through DataService to a ModelData record;
# scale is the body scale for actors without a model record. A resolved
# ModelData.scale wins, which is why `test_enemy_models` holds the two equal.
# animation_set hints the unmodeled hitbox body plan.
@export var model_id: String = ""
@export var icon_path: String = ""
@export var scale: float = 1.0
@export var animation_set: String = ""

# Respawn
@export var respawn_time: float = 60.0  # Seconds
@export var despawn_time: float = 0.0   # 0 = never despawn

# Difficulty scaling
@export var difficulty_modifier: float = 1.0

func _init() -> void:
	if id == "":
		id = display_name.to_lower().replace(" ", "_")

## The NAMED state of this template's visual, given the record it resolved
## (or null). A body may render the placeholder, but the template must SAY so:
## the silent fallbacks -- an empty id that draws a grey box, a typo'd id that
## warns once and draws the same grey box -- are what `test_enemy_models`
## refuses. One door, so a HUD tooltip, a log line and a test cannot disagree.
func model_state(resolved_model) -> String:
	var mid := model_id.strip_edges()
	if mid.is_empty():
		return "placeholder (no model_id authored)"
	if resolved_model == null:
		return "missing model id '%s'" % mid
	return "resolved (%s)" % mid


## Get scaled stats based on level
func get_scaled_stat(base_value: int, level_override: int = -1) -> int:
	var lvl := level_override if level_override > 0 else level
	var scale_factor := 1.0 + (lvl - 1) * 0.1  # 10% increase per level
	return int(base_value * scale_factor * difficulty_modifier)

## Get scaled health
func get_scaled_health() -> int:
	return get_scaled_stat(health)

## Get scaled damage
func get_scaled_damage(lvl_override: int = -1) -> int:
	return get_scaled_stat(attack_power, lvl_override)

## The authored band before level scaling. A spawn pipeline applies this
## when it copies the raw template primaries; get_damage_range scales it
## when the spawn is level-raised.
func get_raw_damage_range() -> Vector2i:
	var lo: int = attack_damage_min if attack_damage_min > 0 else attack_power
	var hi: int = attack_damage_max if attack_damage_max > 0 else attack_power
	return Vector2i(mini(lo, hi), maxi(lo, hi))

## The authored enemy damage band, level-scaled and normalized so a max
## below min can never escape. An unauthored pair falls back to attack_power.
func get_damage_range(lvl_override: int = -1) -> Vector2i:
	var raw := get_raw_damage_range()
	var lo: int = get_scaled_stat(raw.x, lvl_override)
	var hi: int = get_scaled_stat(raw.y, lvl_override)
	return Vector2i(mini(lo, hi), maxi(lo, hi))

## Create actual stats dictionary for spawning
func get_stats_for_level(lvl_override: int = -1) -> Dictionary:
	return {
		"health": get_scaled_stat(health, lvl_override),
		"mana": get_scaled_stat(mana, lvl_override),
		"stamina": get_scaled_stat(stamina, lvl_override),
		"strength": get_scaled_stat(strength, lvl_override),
		"agility": get_scaled_stat(agility, lvl_override),
		"intelligence": get_scaled_stat(intelligence, lvl_override),
		"vitality": get_scaled_stat(vitality, lvl_override),
		"attack_power": get_scaled_damage(lvl_override),
		"attack_damage_min": get_damage_range(lvl_override).x,
		"attack_damage_max": get_damage_range(lvl_override).y,
		"spell_power": get_scaled_stat(spell_power, lvl_override),
		"armor": get_scaled_stat(armor, lvl_override),
		"resistance": get_scaled_stat(resistance, lvl_override),
		# Crit identity: a flat delta (never scaled by level), so a boss's
		# authored crit is the same whether it spawns at level 1 or 60.
		"crit_chance": crit_chance,
		"crit_damage": crit_damage
	}

## Seed a spawned entity's live `stats` block from this template. THE one
## stat-copy path: every spawn pipeline (SpawnService.spawn_enemy_direct /
## spawn_boss / _create_enemy, the horde producer, the globe wildlife
## spawner) calls this instead of hand-copying the primaries. Before this,
## five sites each copied their own subset and three of them dropped the
## crit identity, so an authored boss crit_chance never reached the entity.
##
## level_override > 0 scales the primaries (the horde path's behavior, and
## how spawn_enemy_direct's level-raised spawns are meant to be tougher);
## otherwise the template's raw primaries are copied, matching the direct /
## boss / globe paths. crit_chance / crit_damage are a flat authored
## identity and are never level-scaled.
func apply_stats_to(entity, level_override: int = -1) -> void:
	if entity == null or not ("stats" in entity) or not (entity.stats is Dictionary):
		return
	var scaled: bool = level_override > 0
	var primaries: Dictionary = {
		"strength": strength,
		"agility": agility,
		"intelligence": intelligence,
		"vitality": vitality,
	}
	for key in primaries:
		var base: int = int(primaries[key])
		entity.stats[key] = get_scaled_stat(base, level_override) if scaled else base
	entity.stats["crit_chance"] = crit_chance
	entity.stats["crit_damage"] = crit_damage
	# The enemy's body damage band rides the same stat block every actor
	# reads. A weapon loadout adds its own main-hand roll on top. Scale it
	# only when the spawn pipeline is scaling the primaries above.
	var damage_band: Vector2i
	if scaled:
		damage_band = get_damage_range(level_override)
	else:
		damage_band = get_raw_damage_range()
	entity.stats["attack_damage_min"] = damage_band.x
	entity.stats["attack_damage_max"] = damage_band.y
	for school in damage_resists:
		var resist_key := StatId.resist_key_for(str(school))
		if resist_key != "":
			entity.stats[resist_key] = float(damage_resists[school])
	# Stamina is a body field, not a StatId (the pool's ceiling is authored
	# here because EnemyData has no endurance primary). Seed it on the same
	# one path as the primaries; a level-raised spawn scales it.
	if "max_stamina" in entity:
		var stamina_pool: int = get_scaled_stat(stamina, level_override) if scaled else stamina
		entity.max_stamina = float(maxi(stamina_pool, 0))
		entity.current_stamina = entity.max_stamina


## Check if this is a boss
func is_boss_type() -> bool:
	return enemy_type == EnemyType.WORLD_BOSS or enemy_type == EnemyType.RAID_BOSS or is_boss

## Get loot drop. Pass the caller's reward stream (`LootService.reward_rng`) so
## a seeded run replays: with no stream the roll keeps its old global draw.
func roll_loot(rng: RandomNumberGenerator = null) -> Dictionary:
	var lo: int = mini(gold_min, gold_max)
	var hi: int = maxi(gold_min, gold_max)
	var gold_roll: int = rng.randi_range(lo, hi) if rng != null else randi() % (hi - lo + 1) + lo
	var loot := {
		"gold": gold_roll,
		"xp": xp_reward,
		"items": [],
		"currencies": {}
	}

	# Roll against loot table if configured. loot_table_id is a bare
	# table id ("loot_slime_basic"), the same convention every consumer
	# uses; resolve it through the data directory, then tolerate a full
	# res:// path for any direct-path authoring.
	if not loot_table_id.is_empty():
		var table = LootTableResolver.load_table(loot_table_id)
		if table != null:
			var roll_result: Dictionary = table.roll_drop(rng)
			loot["items"] = roll_result.get("items", [])
			if roll_result.get("currency"):
				_merge_roll_currency(loot, roll_result["currency"])
	## The secondary seam (elites/bosses): a SECOND table rolled and
	## APPENDED. Its items join the primary roll, its currency merges
	## into gold. Same resolver law: bare id through the data
	## directory, res:// path tolerated. Empty = none.
	if not secondary_loot_table_id.is_empty():
		var seam = LootTableResolver.load_table(secondary_loot_table_id)
		if seam != null:
			var seam_roll: Dictionary = seam.roll_drop(rng)
			for it in seam_roll.get("items", []):
				loot["items"].append(it)
			if seam_roll.get("currency"):
				_merge_roll_currency(loot, seam_roll["currency"])
	return loot

## Merge a table roll's currency dictionary: gold stays under "gold", every
## other currency (Conduit Shards, scrip) lands in "currencies" keyed by id.
func _merge_roll_currency(loot: Dictionary, rolled: Dictionary) -> void:
	for cid in rolled:
		var amount := int(rolled[cid])
		if amount <= 0:
			continue
		var key := str(cid)
		if key == "" or key == "gold" or key == "currency_gold":
			loot["gold"] = int(loot.get("gold", 0)) + amount
		else:
			var extra: Dictionary = loot.get("currencies", {})
			extra[key] = int(extra.get(key, 0)) + amount
			loot["currencies"] = extra

## Get display info for UI
func get_info() -> Dictionary:
	return {
		"id": id,
		"name": display_name,
		"level": level,
		"type": EnemyType.keys()[enemy_type],
		"is_boss": is_boss_type(),
		"health": get_scaled_health()
	}
