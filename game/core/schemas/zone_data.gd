## ZoneData - Zone/area definition
## Defines zone boundaries, entry requirements, and PvP rules
extends Resource
class_name ZoneData

enum PvPZoneMode {
	SAFE,         # No PvP at all - all species coexist
	SPECIES_PVP,  # Different species can fight (like RYL2 arena)
	FACTION_PVP,  # Different factions can fight
	FREE_PVP,    # Everyone can fight everyone
	WARZONE      # Guild wars active, full loot
}

@export var id: String = ""
@export var display_name: String = "Unknown Zone"
@export var description: String = ""

# Zone PvP mode
@export var pvp_mode: PvPZoneMode = PvPZoneMode.SAFE

# Level requirements
@export var level_requirement: int = 1
@export var max_level: int = 999

# Entry restrictions (empty = all allowed)
@export var allowed_factions: Array[String] = []  # Empty = all allowed
@export var blocked_factions: Array[String] = []   # Explicitly blocked factions
@export var blocked_species: Array[String] = []   # Species that cannot enter

# Respawn settings
@export var respawn_at_bind: bool = true  # Respawn at bind point vs zone spawn
@export var respawn_timer: float = 10.0   # Seconds before respawn

# Zone bounds (for auto-detection when entity enters/exits)
@export var bounds: AABB = AABB(Vector3(-500, 0, -500), Vector3(1000, 100, 1000))
@export var zone_center: Vector3 = Vector3.ZERO
@export var zone_radius: float = 500.0  # For circular zones
## THE GLOBE SEAT: a unit direction on the planet shell that this zone's disc
## stands around -- the surface twin of the planar `bind_point`. Zero means the
## zone's authored coordinates ARE its own frame (an instance room, the
## underworld camp), so a globe body is never measured against it and the
## planar law below stays in charge. Every main-world zone authors one;
## `tools/gen_zone_seats.gd` derives the number from the record's own seat
## (bind_point, else zone_center) through the plaza tangent frame, so it cannot
## drift from `ZoneSpawner.planar_to_surface`. A zone whose landmark stands
## off the plaza states the terrain law's own direction instead (the capitol
## strand for `zone_nexus_central`, the atoll for `zone_sun_pans`).
@export var zone_seat_dir: Vector3 = Vector3.ZERO

## THE HARVEST-ZONE LAW: which biomes this zone's ground IS.
##
## `GroundProvider.zone_for_dir` answers a prop site's zone, and it used to
## answer from a nine-biome `match` in `terrain_provider.gd` -- so the badlands
## and the alpine matched nothing: their ore was DRAWN and never registered
## with HarvestService (round 42 measured six of thirty-six land sites with no
## zone and no gather door). A biome is a fact about a PLACE, so the claim is
## authored data: the one zone whose record lists the biome owns every harvest
## site standing on it. An empty list means "this zone claims no ground by
## biome", which is the honest answer for a room or a subworld camp whose
## coordinates are its own frame.
##
## `test_zone_geometry` fails a biome claimed by two zones, an id that is not a
## `TerrainGen.BiomeId`, and any land site the world draws that no zone owns.
@export var biome_ids: Array[int] = []

# Environment
@export var ambient_light_color: Color = Color(0.5, 0.5, 0.5)
@export var ambient_light_energy: float = 1.0
@export var environment_path: String = ""  # Environment resource path
## The music cue played while a body is in this zone: a name under
## res://audio/music/<name>.wav. Empty is SILENCE -- a corridor with no cue
## is a state the audio service names, not an error.
@export var music: String = ""

# Weather effects (future)
@export var has_weather: bool = false
@export var weather_type: String = "clear"  # clear, rain, snow, fog, etc.

# Spawn points
@export var spawn_points: Array[Vector3] = []
@export var bind_point: Vector3 = Vector3.ZERO  # Where player binds/respawns

# NPCs in this zone
@export var npcs: Array[String] = []  # NPC IDs to spawn

# Loot multiplier for this zone
@export var loot_multiplier: float = 1.0
@export var xp_multiplier: float = 1.0

# World scoping (S16 lattice): which world this zone lives in. Empty
# = the main world (planar world coords). A non-main zone (e.g. the
# underworld camp) holds SUBWORLD-local coordinates and must never be
# consumed by planar paths: spawn_all_offering_npcs skips its NPCs
# (the owning globe scene spawns them itself in its own frame), and
# planar transition/respawn law never claims entities into it.
@export var world_id: String = ""

# Zone is instanced (dungeons)
@export var is_instanced: bool = false
@export var instance_capacity: int = 0  # 0 = unlimited
# THE ROOM'S OWN FLOOR: metres this zone's room stands under the seat it
# derives. A dungeon is a zone RECORD with no scene, so the room, its boss and
# its party would stand on the base zone's ground; the seat door drops them by
# this depth so they share one floor line of their own. Authored DATA, so the
# same dungeon sits at the same height on every visit. 0 = no room space of its
# own (an arena's scene builds its floor).
@export var instance_room_depth: float = 0.0
# S9 lobby contract: seconds this zone's lobby waits for a full
# party before auto-launching short-handed. 0 = the shared default
# (InstanceContract.DEFAULT_ENTRY_DEADLINE; InstanceService reads it
# through InstanceContract.entry_deadline).
@export var instance_entry_deadline: float = 0.0

# S9+ bout contract: what kind of bouts this zone hosts
# (InstanceContract.InstanceMode; see InstanceContract.bout_rules).
@export var instance_mode: int = 0  # 0 = ELIMINATION
# Mode tuning overrides; 0 keeps the InstanceContract default.
@export var instance_kill_target: int = 0       # TDM: kills to win
@export var instance_time_limit: float = 0.0    # Bout time cap
@export var instance_spawn_shield: float = 0.0  # TDM spawn shield
@export var instance_afk_kick: float = 0.0      # AFK kick; 0 = contract default
# S13 ROYALE storm (the fog wall): seconds after bout start the wall
# arms, and a speed multiplier on the phase ladder (1.0 = contract
# timing; 2.0 = the storm moves twice as fast). Negative storm_start
# disables the wall for a zone; 0 keeps the contract default.
@export var instance_storm_start: float = 0.0
@export var instance_storm_scale: float = 1.0

## Horde event auto-start: when set (a HordeData id in data/hordes/),
## the FIRST player to enter this zone starts that horde through
## HordeEventService.start_horde_from_config (see HordeEventService
## _on_player_entered_zone). Empty = no auto-start. Example:
## zone_dungeon_forest_depths.tres sets this to "vault_seal".
@export var horde_config_id: String = ""

func _init() -> void:
	if id == "":
		id = display_name.to_lower().replace(" ", "_")

## WHO may enter this zone, as a reason. Empty means yes.
##
## This is the one home of the entry law: `can_enter` is a boolean read of
## this string, so a door that must tell a player WHY (a room board, a
## gateway, a spawn) asks the zone instead of re-deriving level/faction
## rules in a second place. "A named refusal beats a silent default" -- a
## bare `false` is exactly the silent default this replaces.
func entry_refusal(entity) -> String:
	# NO BODY IS A REAL CALLER, not a bug in the caller. A room board can be
	# built before a hero binds to it (the board is a read of the law, and the
	# law is asked with nobody in hand), and `"level" in null` is an ENGINE
	# ERROR in 4.7.2 -- measured: `Invalid operands 'String' and 'Nil'` on every
	# row of a board opened with no local body. A named sentence is the same
	# answer every other refusal gives, and it says exactly what was asked.
	if entity == null:
		return "'%s' was asked to admit a body, and none was offered" % id
	# ONLY A PLAYER IS A GUEST. The level, faction and species gates admit a
	# PLAYER character; a mob a zone's own spawner or horde places in the zone
	# is not a visitor. Measured live (round 136): a dungeon's horde slimes are
	# level 1 in a level-10 room, so `entity_enter_zone` refused every wave
	# (six `ZoneManager: Slime cannot enter zone instance_0` lines) while the
	# horde banner counted six mobs that stood in no zone. A player body still
	# gets the named refusal below.
	if "entity_type" in entity and int(entity.entity_type) != int(Entity.EntityType.PLAYER):
		return ""
	# Level check (stubs without level always pass)
	if not "level" in entity:
		return "entry to '%s' needs a body with a level, and this one has none" % id
	if entity.level < level_requirement:
		return "'%s' requires level %d, this body is %d" % [display_name, level_requirement, int(entity.level)]
	if entity.level > max_level and max_level > 0:
		return "'%s' admits levels up to %d, this body is %d" % [display_name, max_level, int(entity.level)]

	# Faction check. Entity carries faction_id; the player body and
	# other stubs may not (4.7.2: direct access on a missing property
	# is a runtime error, so guard every read).
	var faction_id := ""
	if "faction_id" in entity:
		faction_id = str(entity.faction_id)

	if not allowed_factions.is_empty():
		if faction_id == "" or not allowed_factions.has(faction_id):
			return "'%s' admits only its own factions, and this body carries none of them" % display_name

	if faction_id != "" and blocked_factions.has(faction_id):
		return "'%s' bars this body's faction" % display_name

	# Species check
	if "species_id" in entity:
		if blocked_species.has(entity.species_id):
			return "'%s' bars this body's species" % display_name

	return ""

## Check if a player can enter this zone.
func can_enter(entity) -> bool:
	return entry_refusal(entity) == ""

## Resolve a faction id off a duck-typed combatant (Entity carries
## faction_id; the player body/stubs may carry neither).
static func _faction_of(entity) -> String:
	if entity == null:
		return ""
	if "faction_id" in entity:
		return str(entity.faction_id)
	return ""

## Can entity1 attack entity2 in this zone?
func can_pvp(entity1, entity2) -> bool:
	match pvp_mode:
		PvPZoneMode.SAFE:
			return false

		PvPZoneMode.SPECIES_PVP:
			# Different species can fight
			if "species_id" in entity1 and "species_id" in entity2:
				return entity1.species_id != entity2.species_id
			return _faction_of(entity1) != _faction_of(entity2)

		PvPZoneMode.FACTION_PVP:
			# Different factions can fight
			return _faction_of(entity1) != _faction_of(entity2)

		PvPZoneMode.FREE_PVP:
			# Everyone can fight
			return true

		PvPZoneMode.WARZONE:
			# Everyone can fight, full loot
			return true

	return false

## Is this a full-loot zone?
func is_full_loot() -> bool:
	return pvp_mode == PvPZoneMode.WARZONE

## Get respawn position for this zone
func get_respawn_position() -> Vector3:
	if respawn_at_bind and bind_point != Vector3.ZERO:
		return bind_point
	if not spawn_points.is_empty():
		return spawn_points[randi() % spawn_points.size()]
	return zone_center

## Check if a position is within this zone's PLANAR bounds.
##
## This is the disc law for a zone whose coordinates are its own frame (a
## room, a subworld camp): metres on a flat plane around `zone_center`. A body
## standing on a GLOBE must not be judged here -- see `contains_surface`.
func contains_position(position: Vector3) -> bool:
	if zone_radius > 0:
		return position.distance_to(zone_center) <= zone_radius
	return bounds.has_point(position)


## Does this zone hold a body standing on a GLOBE shell?
##
## Measured defect (round 75): a globe body was judged by
## `contains_position`, a Euclidean distance from the PLANET CENTRE. That
## measures how HIGH a body stands, not where it stands: the elder's seat is
## 26 m of ground arc from the plaza, but the body's radius carries ~60 m of
## relief, so it read 20,060 m from the centre and fell outside the 150 m
## village disc -- while the 250 m gull-island disc (a different place) claimed
## it. Five shipped town NPCs and the hero's own boot re-assert were re-homed
## that way.
##
## A globe disc is an ARC: the angle between the body's own direction and the
## zone's seat direction, times the planet radius. `planet_radius` is the
## caller's statement that this position is on a globe (the shell it stands
## on); 0 keeps the planar law, and a zone with no seat direction keeps it too.
##
## The globe's centre is a parameter, not the world origin: the floating-origin
## rebase moves the planet to `planet_center` while the body stands near the
## world origin, so `position.normalized()` is no longer the body's seat
## direction (measured: after a rebase every globe body read as outside every
## zone region, and the seat fallback re-homed the hero to the wrong zone).
func contains_surface(position: Vector3, planet_radius: float,
		planet_center: Vector3 = Vector3.ZERO) -> bool:
	if planet_radius <= 0.0 or zone_seat_dir.length_squared() < 0.25:
		return contains_position(position)
	if zone_radius <= 0.0:
		return bounds.has_point(position)
	var rel: Vector3 = position - planet_center
	if rel.length_squared() < 0.000001:
		return false
	var arc_m: float = rel.normalized().angle_to(zone_seat_dir.normalized()) * planet_radius
	return arc_m <= zone_radius

## Does this zone own the ground of `biome_id`? The one read of `biome_ids`,
## so a caller never compares the array itself.
func admits_biome(biome_id: int) -> bool:
	return biome_ids.has(biome_id)


## Get zone difficulty for scaling
func get_difficulty() -> int:
	# Higher = more difficult
	var base_difficulty := (level_requirement / 10) as int
	match pvp_mode:
		PvPZoneMode.WARZONE:
			base_difficulty += 5
		PvPZoneMode.FREE_PVP:
			base_difficulty += 3
		PvPZoneMode.SPECIES_PVP:
			base_difficulty += 2
	return base_difficulty

## Get display info for UI
func get_info() -> Dictionary:
	return {
		"id": id,
		"name": display_name,
		"description": description,
		"pvp_mode": PvPZoneMode.keys()[pvp_mode],
		"level_range": "%d-%d" % [level_requirement, max_level],
		"loot_multiplier": loot_multiplier,
		"xp_multiplier": xp_multiplier
	}
