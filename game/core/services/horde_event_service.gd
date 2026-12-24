## HordeEventService - gameplay driver for horde/wave events.
##
## Turns the state-tree horde machinery (zone-scoped projection, tick
## coalescing, per-zone snapshots) into actual gameplay: a wave state
## machine that produces mobs into a zone, a boss finale, per-wave and
## completion signals for UI, and full teardown guarantees.
##
## Mob production: built directly on SpawnService._create_enemy's data
## path (full Enemy with HealthComponent + AI + real EnemyData stats)
## rather than spawn points, because SpawnService's proximity guard
## blocks spawns within 30m of players -- the opposite of what a horde
## needs. Bosses go through spawn_boss() for the shared boss pipeline.
## Cleanup is total: per-wave tracking means an aborted horde (region
## teardown, shutdown) sweeps every living horde mob, and lifecycle
## handlers re-fire even if mobs die out-of-band (guards, despawns).
##
## Signals (all carry horde_id; UI wires here, not into internals):
##   horde_started(horde_id, zone_id, total_waves)
##   horde_wave_started(horde_id, wave_number, total_waves)
##   horde_wave_progress(horde_id, wave_number, remaining)
##   horde_wave_cleared(horde_id, wave_number)
##   horde_boss_spawned(horde_id, boss)
##   horde_completed(horde_id, success)
extends Node

const EnemyScript = preload("res://entities/enemy.gd")
const EnemyDataScript = preload("res://core/schemas/enemy_data.gd")
const EnemyAIScript = preload("res://core/ai/enemy_ai.gd")
const SpawnMetadata = preload("res://core/events/spawn_metadata.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const HordeDataResolver = preload("res://core/schemas/horde_data_resolver.gd")
# Phase 3.2: the per-shard content-pack gate (labs/prd-shard-mesh.md
# sec.3.2). A horde mob/boss whose template sits in a pack disabled on
# the LOCAL shard is refused here (the boss path also gates in spawn_boss).
const ContentPacks = preload("res://core/mesh/content_packs.gd")

## Mob production limits per wave tick (all-or-nothing batch would
## hitch the frame; this spreads 100 mobs over several frames).
const MAX_SPAWNS_PER_FRAME := 8
## Grace window (seconds) after the last horde mob dies before the wave
## is called cleared -- stragglers spawning from AI/corpses settle out.
const WAVE_CLEAR_GRACE := 0.75

signal horde_started(horde_id: String, zone_id: String, total_waves: int)
signal horde_wave_started(horde_id: String, wave_number: int, total_waves: int)
signal horde_wave_progress(horde_id: String, wave_number: int, remaining: int)
signal horde_wave_cleared(horde_id: String, wave_number: int)
signal horde_boss_spawned(horde_id: String, boss)
signal horde_rewards_distributed(horde_id: String, rewards: Dictionary)
signal horde_completed(horde_id: String, success: bool)

## Kill credit weight: each credited kill counts as this much damage
## when computing reward shares, so a pure finisher is not zeroed out.
const KILL_WEIGHT := 50.0

## horde_id -> horde state Dictionary (see _start_horde_state).
## Automatic portal trigger: a player entering a zone whose record carries a
## `horde_config_id` starts that horde. On by default. A gate that stages a
## QUIET room (the dungeon seat law) turns it off so wave mobs cannot bump the
## body whose seat it measures.
var auto_trigger_enabled: bool = true
var _hordes: Dictionary = {}
var _next_horde_num: int = 1
## instance_id -> horde_id: one live horde per dungeon/arena instance
## (the zone-conflict guard's instance analogue).
var _instance_hordes: Dictionary = {}

func _ready() -> void:
	var es := get_node_or_null("/root/EntityService")
	if es != null and es.has_signal("entity_unregistered"):
		if not es.entity_unregistered.is_connected(_on_entity_unregistered):
			es.entity_unregistered.connect(_on_entity_unregistered)
	# Participation sources: damage on horde entities (attacker credited)
	# and credited kills (KillRewards resolves direct-killer OR threat
	# owner and reports the winner's player_id in the rewards dict).
	if EventHub != null:
		if EventHub.has_signal("damage_dealt") and not EventHub.damage_dealt.is_connected(_on_damage_dealt):
			EventHub.damage_dealt.connect(_on_damage_dealt)
		if EventHub.has_signal("kill_rewarded") and not EventHub.kill_rewarded.is_connected(_on_kill_rewarded):
			EventHub.kill_rewarded.connect(_on_kill_rewarded)
	# Portal -> horde loop: a zone whose ZoneData declares horde_config_id
	# starts that horde when the first PLAYER enters (dungeon entrance
	# gateways drop the party into zone_dungeon_forest_depths -> the
	# vault_seal instance horde begins). Duck-typed per the --script-mode
	# preload lesson.
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_signal("player_entered_zone") \
			and not zm.player_entered_zone.is_connected(_on_player_entered_zone):
		zm.player_entered_zone.connect(_on_player_entered_zone)
	GameLog.info("HordeEventService: Ready")

## ---------------------------------------------------------------------------
## Public API
## ---------------------------------------------------------------------------

## Start a horde in a zone. config (all keys optional except zone_id):
##   waves: int (default 3)
##   mobs_per_wave: int (default 8)
##   template_id: String - enemy template id (DataService.get_enemy);
##     falls back to the first template the zone's spawn points carry
##     so a zone's horde matches its population.
##   boss_template_id: String - template for the finale (default: same
##     as template_id, spawned through spawn_boss).
##   boss_name: String - display name for the finale.
##   inter_wave_delay: float - seconds between waves (default 5.0).
##   scale_levels: bool - wave N spawns at level + N-1 (default false).
## Returns horde_id ("" on failure).
func start_horde(zone_id: String, config: Dictionary = {}) -> String:
	var zid := zone_id.strip_edges()
	if zid.is_empty():
		return ""
	if _has_active_horde_in_zone(zid):
		GameLog.warn("HordeEventService: zone %s already has an active horde" % zid)
		return ""

	var template_id := str(config.get("template_id", ""))
	var wave_defs: Array = config.get("wave_defs", [])
	if template_id.is_empty() and wave_defs.is_empty():
		template_id = _template_for_zone(zid)
	if template_id.is_empty() and wave_defs.is_empty():
		GameLog.warn("HordeEventService: no template for horde in zone %s" % zid)
		return ""
	var scope: String = str(config.get("instance_scope", ""))
	if scope != "" and _instance_hordes.has(scope):
		GameLog.warn("HordeEventService: instance %s already has an active horde" % scope)
		return ""

	var horde_id := "horde_%s_%d" % [zid, _next_horde_num]
	_next_horde_num += 1

	var waves := maxi(1, int(config.get("waves", 3)))
	var h := {
		"id": horde_id,
		"zone_id": zid,
		"instance_scope": scope,
		"template_id": template_id,
		"wave_defs": wave_defs,
		# No default: a config that omits a boss (or passes "") is a
		# BOSSLESS horde -- defaulting to the mob template would spawn a
		# phantom finale boss out of trash mobs.
		"boss_template_id": str(config.get("boss_template_id", "")),
		"boss_name": str(config.get("boss_name", "")),
		# Wave bosses announce to the zone (+ neighbors) when set: the
		# open-world siege path. Instance hordes keep it off -- the party
		# is already inside the dungeon.
		"bosses_alert": bool(config.get("bosses_alert", false)),
		# Set when the boss being fought is the horde's finale (last
		# wave's boss or the horde-level one): its death completes the
		# horde instead of rolling into the next wave.
		"boss_is_finale": false,
		"waves": waves,
		"mobs_per_wave": maxi(1, int(config.get("mobs_per_wave", 8))),
		"inter_wave_delay": maxf(0.0, float(config.get("inter_wave_delay", 5.0))),
		"scale_levels": bool(config.get("scale_levels", false)),
		"reward_gold": maxi(0, int(config.get("reward_gold", 0))),
		"reward_xp": maxi(0, int(config.get("reward_xp", 0))),
		"participants": {},
		# Everyone pinned via zone entry (auto-start trigger + late
		# joiners), tracked separately from combat participants so the
		# sweep releases their scope pins even if they never fight.
		"zone_entrants": {},
		"wave_number": 0,
		"mobs_spawned_this_wave": 0,
		"mobs_left_to_spawn": 0,
		"spawn_queue": [],
		"mobs_spawned_ids": [],
		"all_mob_ids": [],
		"boss_id": "",
		"state": "starting",
		"grace_left": 0.0,
	}
	_hordes[horde_id] = h
	if scope != "":
		_instance_hordes[scope] = horde_id

	horde_started.emit(horde_id, zid, waves)
	_notify_zone(zid, "A horde approaches %s! (%d waves)" % [zid, waves],
			"horde_start:%s" % horde_id)
	_begin_next_wave(horde_id)
	return horde_id

## Data-driven entry point: load a HordeData config by id and start it.
## config_id matches the .tres stem in data/hordes/ ("trollmoot" ->
## horde_trollmoot.tres). Runtime config overrides beat the file.
## Returns horde_id ("" on unknown config or start failure).
func start_horde_from_config(config_id: String, zone_id: String, config: Dictionary = {}) -> String:
	var res = HordeDataResolver.load_config(config_id)
	if res == null or not res.has_method("to_config"):
		GameLog.warn("HordeEventService: unknown horde config '%s'" % config_id)
		return ""
	var cfg: Dictionary = res.to_config()
	for key in config:
		cfg[key] = config[key]
	return start_horde(zone_id, cfg)

## Portal -> horde loop: the first PLAYER to enter a zone whose
## ZoneData declares horde_config_id starts that config's horde. This
## is the dungeon-entrance path: a gateway teleports the party into
## zone_dungeon_forest_depths, this fires, and vault_seal begins inside
## the instance scope. Mobs are NOT projected yet when this runs (the
## zone-enter signal lands before the projection flush), which is fine:
## _produce_mob pins each mob as it spawns. Re-entrancy safe: the zone
## guard rejects a second horde while one is live, and a failed start
## (unknown config) warns instead of blocking entry -- the party still
## gets the dungeon, just not the event.
func _on_player_entered_zone(player, zone) -> void:
	if not auto_trigger_enabled:
		return
	if player == null or zone == null or not ("id" in zone) or not ("entity_id" in player):
		return
	var zid := str(zone.id)
	var config_id := ""
	if "horde_config_id" in zone:
		config_id = str(zone.horde_config_id)
	if config_id.is_empty():
		return
	if _has_active_horde_in_zone(zid):
		# Late party member joining a LIVE horde: pin them to the
		# instance scope so their AOI delivers the dungeon diff.
		var live_id := active_horde_in_zone(zid)
		var h: Dictionary = _hordes.get(live_id, {})
		if not h.is_empty():
			_pin_participant(h, str(player.entity_id))
			h["zone_entrants"][str(player.entity_id)] = true
		return
	var horde_id := start_horde_from_config(config_id, zid)
	if horde_id != "":
		# Pin the triggering player at start: the entrant who opens the
		# dungeon must see the horde's diffs from the first frame, not
		# wait for their first hit. Recorded in zone_entrants so the
		# sweep releases the pin even if they never deal damage.
		var h: Dictionary = _hordes.get(horde_id, {})
		if not h.is_empty():
			_pin_participant(h, str(player.entity_id))
			h["zone_entrants"][str(player.entity_id)] = true
		GameLog.info("HordeEventService: auto-started '%s' from zone %s (portal trigger)" % [
			config_id, zid])

## Horde configs available to the trigger command. Merged from the
## filesystem scan (data/hordes/*.tres, works in --script mode) and the
## DataService catalog (get_all_hordes, the authoritative boot-time
## load), deduped -- a config present in both appears once.
const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

func list_configs() -> Array:
	var out: Array = []
	# Export-safe scan: the pack stores .tres as .res + .tres.remap.
	for p in ResourceScan.list_resources("res://data/hordes"):
		var cid: String = ResourceScan.resource_base(p.get_file()).trim_prefix("horde_")
		if not out.has(cid):
			out.append(cid)
	var ds := get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_all_hordes"):
		for res in ds.get_all_hordes():
			if res == null or not res.has_method("to_config"):
				continue
			var cid := ""
			if "id" in res:
				cid = str(res.id)
			if cid == "":
				continue
			if not out.has(cid):
				out.append(cid)
	out.sort()
	return out

## Stop a horde: sweeps all living horde mobs, cancels pending spawns.
func stop_horde(horde_id: String, reason: String = "stopped") -> void:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return
	_hordes.erase(horde_id)
	_unbind_instance_scope(h)
	_sweep_horde(h, reason)
	horde_completed.emit(horde_id, false)

## Free the instance slot so the next instance horde can start.
func _unbind_instance_scope(h: Dictionary) -> void:
	var scope: String = str(h.get("instance_scope", ""))
	if scope != "" and str(_instance_hordes.get(scope, "")) == str(h.get("id", "")):
		_instance_hordes.erase(scope)

## The one active horde in a zone ("" when none).
func active_horde_in_zone(zone_id: String) -> String:
	for horde_id in _hordes:
		if str(_hordes[horde_id].get("zone_id", "")) == zone_id:
			return str(horde_id)
	return ""

## Zone ids with a horde currently running (LOD tiering and Phase 4
## diagnostics key off this; empty when no horde is active).
func active_horde_zones() -> Array:
	var zones: Array = []
	for horde_id in _hordes:
		var zid := str(_hordes[horde_id].get("zone_id", ""))
		if zid != "" and not zones.has(zid):
			zones.append(zid)
	return zones

## Live status snapshot (for debug UI / admin commands).
func get_horde_status(horde_id: String) -> Dictionary:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return {}
	return {
		"id": horde_id,
		"zone_id": h["zone_id"],
		"wave_number": h["wave_number"],
		"waves": h["waves"],
		"remaining": _living_mob_count(h),
		"mobs_left_to_spawn": h["mobs_left_to_spawn"],
		"state": h["state"],
		"boss_id": h["boss_id"],
	}

## ---------------------------------------------------------------------------
## Wave engine
## ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	for horde_id in _hordes.keys():
		var h: Dictionary = _hordes[horde_id]
		match str(h["state"]):
			"spawning":
				_process_spawn_queue(horde_id, h, delta)
			"fighting":
				_process_fighting(horde_id, h, delta)
			"inter_wave":
				h["grace_left"] = maxf(0.0, float(h["grace_left"]) - delta)
				if float(h["grace_left"]) <= 0.0:
					_begin_next_wave(horde_id)
			"boss":
				pass  # boss fight runs through normal combat; entity_died drives it

func _begin_next_wave(horde_id: String) -> void:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return
	var next_wave: int = int(h["wave_number"]) + 1
	if next_wave > int(h["waves"]):
		_finish_horde(horde_id, true)
		return
	h["wave_number"] = next_wave
	h["state"] = "spawning"
	h["spawn_queue"] = _build_spawn_queue(h)
	h["mobs_left_to_spawn"] = h["spawn_queue"].size()
	h["mobs_spawned_this_wave"] = 0
	h["mobs_spawned_ids"] = []
	horde_wave_started.emit(horde_id, next_wave, int(h["waves"]))
	_notify_zone(str(h["zone_id"]), "Wave %d of %d incoming!" % [next_wave, int(h["waves"])],
			"horde_wave:%s:%d" % [horde_id, next_wave])
	# A wave that declares no mob spawns but carries a boss (pure boss
	# wave) skips the spawn phase entirely -- an empty queue here would
	# otherwise trip the "produced no mobs" abort in the spawn step.
	if h["spawn_queue"].is_empty() and not _wave_boss_template(h).is_empty():
		_spawn_boss(horde_id, h)

## Deterministic ring pattern around the zone center, spread over the
## radius so a wave forms a circle rather than a stack. With mixed
## wave_defs, each slot carries its own template_id (spawns are laid
## out count-first, interleaved around the ring).
func _build_spawn_queue(h: Dictionary) -> Array:
	var center: Vector3 = _zone_center_radius(str(h["zone_id"]))[0]
	var radius: float = _ring_radius(str(h["zone_id"]))
	var queue: Array = []
	var total := _wave_mob_total(h)
	if total <= 0:
		return queue
	var defs: Array = h.get("wave_defs", [])
	var wave_idx: int = int(h["wave_number"]) - 1
	var spawns: Array = []
	if wave_idx >= 0 and wave_idx < defs.size() and defs[wave_idx] is Dictionary:
		spawns = defs[wave_idx].get("spawns", [])
	# Expand per-template counts into ordered template ids (trash first,
	# elites later -- content order reads as escalation around the ring).
	var templates: Array = []
	if spawns.is_empty():
		for _i in range(total):
			templates.append(str(h["template_id"]))
	else:
		for s in spawns:
			if s is Dictionary:
				var n: int = int(s.get("count", 0))
				var tid: String = str(s.get("template_id", ""))
				if tid != "":
					for _i in range(n):
						templates.append(tid)
	for i in range(templates.size()):
		var angle := TAU * float(i) / float(templates.size())
		var pos := _ring_slot(str(h["zone_id"]), i, templates.size(), radius, center, angle)
		queue.append({"pos": pos, "angle": angle, "template_id": templates[i]})
	return queue


## Where one wave slot actually stands (#232). The horde owns waves and
## templates, not the shape of the world: a flattened XZ ring put the
## weather horde's wolves at (60, 0, 0) -- 60 m along world +X, off the
## shell, with planar spatial addresses -- so a slot asks the WORLD for a
## seat on its own surface. A world that knows its ground answers
## `horde_ring_slot` (the globe reuses ZoneSpawner's placement law); a
## planar instance has no such method and keeps the old ring, which is
## correct for a flat room.
func _ring_slot(zone_id: String, i: int, count: int, radius: float, planar_center: Vector3, angle: float) -> Vector3:
	var tree := get_tree()
	var world = tree.current_scene if tree != null else null
	if world != null and world.has_method("horde_ring_slot"):
		var seated: Vector3 = world.horde_ring_slot(zone_id, i, count, radius)
		if seated != Vector3.ZERO:
			return seated
	return planar_center + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

## Total mobs the CURRENT wave produces: the wave_def's spawn counts,
## or the flat mobs_per_wave for plain hordes.
func _wave_mob_total(h: Dictionary) -> int:
	var defs: Array = h.get("wave_defs", [])
	var wave_idx: int = int(h["wave_number"]) - 1
	if wave_idx >= 0 and wave_idx < defs.size() and defs[wave_idx] is Dictionary:
		return WaveMobCount(defs[wave_idx])
	return int(h["mobs_per_wave"])

static func WaveMobCount(wave_def: Dictionary) -> int:
	var n: int = 0
	for s in wave_def.get("spawns", []):
		if s is Dictionary:
			n += int(s.get("count", 0))
	return n

## Spread the spawn batch over frames; each spawn is the full Enemy
## pipeline (data -> stats -> AI -> services -> metadata).
func _process_spawn_queue(horde_id: String, h: Dictionary, _delta: float) -> void:
	var spawned_this_frame := 0
	while not h["spawn_queue"].is_empty() and spawned_this_frame < MAX_SPAWNS_PER_FRAME:
		var slot: Dictionary = h["spawn_queue"].pop_front()
		var level: int = 0
		if bool(h["scale_levels"]):
			level = int(h["wave_number"]) - 1
		var mob = _produce_mob(h, slot["pos"], level, str(slot.get("template_id", h["template_id"])))
		if mob != null:
			h["mobs_spawned_this_wave"] += 1
			h["mobs_spawned_ids"].append(str(mob.entity_id))
			h["all_mob_ids"].append(str(mob.entity_id))
			spawned_this_frame += 1
		h["mobs_left_to_spawn"] = h["spawn_queue"].size()
	if h["spawn_queue"].is_empty():
		if int(h["mobs_spawned_this_wave"]) == 0:
			# Nothing spawned (no template, no data): fail fast, loudly.
			GameLog.error("HordeEventService: wave %d produced no mobs; aborting horde %s" % [int(h["wave_number"]), horde_id])
			_finish_horde(horde_id, false)
			return
		h["state"] = "fighting"
		h["grace_left"] = 0.0
		h["last_living"] = -1

func _produce_mob(h: Dictionary, pos: Vector3, extra_level: int, template_id: String = ""):
	var ds := get_node_or_null("/root/DataService")
	if template_id.is_empty():
		template_id = str(h["template_id"])
	var template = null
	if ds != null and ds.has_method("get_enemy"):
		template = ds.get_enemy(template_id)
	if template == null:
		return null
	# Phase 3.2 content-pack gate (LOCAL read).
	if not ContentPacks.local_enemy_enabled(template_id):
		return null

	var enemy = EnemyScript.new()
	enemy.enemy_data = template
	enemy.display_name = str(template.display_name)
	enemy.entity_type = Entity.EntityType.ENEMY
	enemy.relation = Entity.Relation.HOSTILE
	enemy.faction_id = template.faction
	enemy.level = int(template.level) + extra_level
	if extra_level > 0:
		enemy.display_name = "%s [%d]" % [str(template.display_name), enemy.level]

	# Stats through the one seeder: the primaries scaled to the horde
	# level, plus the crit identity.
	template.apply_stats_to(enemy, enemy.level)

	enemy.max_health = template.get_scaled_stat(template.health, enemy.level)
	enemy.current_health = enemy.max_health

	# Mark the pre-applied data so Enemy._ready's _load_from_data() does
	# not clobber the scaled level back to the template's base level when
	# add_child runs ("Wolf [3]" came out as level 1 otherwise).
	enemy.spawn_data_applied = true

	# Parent into the scene tree under this service. Without a tree
	# presence _is_valid_combatant (KillRewards) rejects the mob, so
	# every horde kill was creditless: no kill_rewarded, no participation
	# kill credit, no per-kill rewards. The service node is always in
	# the tree (autoload), so this works headless and in-world alike.
	# Parent BEFORE assigning global_position -- setting it on a node
	# outside the tree errors once per spawn (get_global_transform).
	add_child(enemy)
	enemy.global_position = pos

	# Same AI attachment surface as the Enemy API (sets _ai + add_child),
	# configured from the template so horde mobs honor authored speed/ranges.
	var ai = EnemyAIScript.new()
	ai.configure_from_data(template)
	enemy.attach_ai(ai)

	var metadata := SpawnMetadata.enemy(
		enemy.display_name, str(h["zone_id"]), pos, enemy.level
	)
	metadata.faction = enemy.faction

	var es := get_node_or_null("/root/EntityService")
	if es == null or not es.has_method("register_entity"):
		return null
	es.register_entity(enemy, metadata)

	# Instance-scoped hordes pin their mobs under /world/instances/<scope>/
	# in the state tree (dungeon state stays out of overworld snapshots).
	var scope: String = str(h.get("instance_scope", ""))
	if scope != "":
		var proj := get_node_or_null("/root/WorldStateProjection")
		if proj != null and proj.has_method("set_entity_scope_override"):
			proj.set_entity_scope_override(str(enemy.entity_id), scope)

	var zm := get_node_or_null("/root/ZoneManager")
	var zone = _zone_data(str(h["zone_id"]))
	if zm != null and zone != null and zm.has_method("entity_enter_zone"):
		zm.entity_enter_zone(enemy, zone)
	# A ROOM BODY DECLARES ITS OWN FRAME, WHICHEVER DOOR SPAWNED IT. This door
	# parents a mob under the service, which carries no planet frame today, so
	# the body happens to stand on +Y. It must not DEPEND on that: a parent that
	# later sits under the globe scene would hand the mob the planet radial and
	# stand it 90 deg off its room floor. This is the same one declaration the
	# spawn door and the seat door make (`ZoneManager.declare_room_frame`).
	if zm != null and zm.has_method("is_room_zone") and zm.has_method("declare_room_frame") \
			and zm.is_room_zone(str(h["zone_id"])):
		zm.declare_room_frame(enemy)
	return enemy

## Fighting: watch the living count; after the last death, a short grace
## window absorbs stragglers, then the wave is cleared. Progress emits
## only on change (a 60fps re-emit would spam the HUD).
func _process_fighting(horde_id: String, h: Dictionary, delta: float) -> void:
	var living: int = _living_mob_count(h)
	var last: int = int(h.get("last_living", -1))
	if living != last:
		h["last_living"] = living
		horde_wave_progress.emit(horde_id, int(h["wave_number"]), living)
	if living > 0:
		h["grace_left"] = WAVE_CLEAR_GRACE
		return
	h["grace_left"] = maxf(0.0, float(h["grace_left"]) - delta)
	if float(h["grace_left"]) > 0.0:
		return
	# Wave cleared. A wave with its own boss (wave_defs boss_template_id,
	# or the horde-level boss on the last wave) hands off to the boss
	# state; a bossless wave rolls into the inter-wave break.
	var wave: int = int(h["wave_number"])
	var next_boss: String = _wave_boss_template(h)
	if next_boss.is_empty() and wave >= int(h["waves"]):
		next_boss = str(h["boss_template_id"])
	if not next_boss.is_empty():
		_spawn_boss(horde_id, h)
	else:
		_merge_wave_rewards(h, wave)
		horde_wave_cleared.emit(horde_id, wave)
		_notify_zone(str(h["zone_id"]), "Wave %d cleared!" % wave,
				"horde_wcleared:%s:%d" % [horde_id, wave])
		h["state"] = "inter_wave"
		h["grace_left"] = float(h["inter_wave_delay"])

## The CURRENT wave's boss template: per-wave bosses (wave_defs
## boss_template_id) take precedence; empty means the horde-level
## finale (or a bossless horde when that is empty too).
func _wave_boss_template(h: Dictionary) -> String:
	var defs: Array = h.get("wave_defs", [])
	var wave_idx: int = int(h["wave_number"]) - 1
	if wave_idx >= 0 and wave_idx < defs.size() and defs[wave_idx] is Dictionary:
		return str(defs[wave_idx].get("boss_template_id", ""))
	return ""

## The radius every wave stands on, in metres. ONE source: the spawn queue and
## a mid-run champion both ask here, so a champion stands on the ring of the
## wave it leads instead of a second radius literal.
func _ring_radius(zone_id: String) -> float:
	var radius: float = 40.0
	var authored: float = float(_zone_center_radius(zone_id)[1])
	if authored > 10.0:
		radius = minf(authored * 0.6, 60.0)
	# A ROOM HAS A HALL, NOT A COUNTRYSIDE. Its authored radius is the base
	# zone's disc (160-200 m) while its slab is only `ROOM_HALL_M` (20 m) out,
	# so the same 60 m ring stood a wave 40 m past the room's floor, in the
	# void under the world (measured: slot 60.00 m from the seat on a 20 m
	# hall). The ring is capped to the last point still on the room's own
	# floor.
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("is_room_zone") and zm.is_room_zone(zone_id):
		radius = minf(radius, float(zm.ROOM_HALL_M) - 4.0)
	return radius


## Where a mid-run champion stands: on the wave's own ring, because the finale's
## seat already belongs to the room's boss (two bosses on one point are one
## fight with two health bars).
func _champion_seat(zone_id: String) -> Vector3:
	return _ring_slot(zone_id, 0, 1, _ring_radius(zone_id),
		_zone_center_radius(zone_id)[0], 0.0)


## The boss a room already owns, if any. An instance id resolves through the
## instance law, never through a zone record: a room is not a zone.
func _room_boss(zone_id: String):
	var zm := get_node_or_null("/root/ZoneManager")
	if zm == null or not zm.has_method("is_room_id"):
		return null
	if not zm.is_room_id(zone_id):
		return null
	var ss := get_node_or_null("/root/SpawnService")
	if ss == null or not ss.has_method("get_instance_boss"):
		return null
	var body = ss.get_instance_boss(zone_id)
	if body == null or not is_instance_valid(body):
		return null
	return body

## Wave boss through the shared spawn_boss pipeline. Mid-horde wave
## bosses roll into the next wave on death; the finale (last wave's
## boss, or the horde-level boss after the last wave) completes the
## horde. Bossless horde: finishing the last wave IS completion
## (spawn_boss("") would error the template lookup).
func _spawn_boss(horde_id: String, h: Dictionary) -> void:
	var boss_template := _wave_boss_template(h)
	if boss_template.is_empty():
		boss_template = str(h.get("boss_template_id", ""))
	if boss_template.is_empty():
		_finish_horde(horde_id, true)
		return
	var boss_name := ""
	var defs: Array = h.get("wave_defs", [])
	var wave_idx: int = int(h["wave_number"]) - 1
	if wave_idx >= 0 and wave_idx < defs.size() and defs[wave_idx] is Dictionary:
		boss_name = str(defs[wave_idx].get("boss_name", ""))
	if boss_name.is_empty():
		boss_name = str(h.get("boss_name", ""))
	var is_finale: bool = int(h["wave_number"]) >= int(h["waves"])
	h["boss_is_finale"] = is_finale
	var ss := get_node_or_null("/root/SpawnService")
	var zm := get_node_or_null("/root/ZoneManager")
	var in_room: bool = zm != null and zm.has_method("is_room_id") and zm.is_room_id(str(h["zone_id"]))
	# The boss stands with the wave (#232): same surface seat as the ring, so
	# a horde on the globe never drops its boss at a planar XZ point.
	var zone_center: Vector3 = _ring_slot(str(h["zone_id"]), 0, 1, 0.0, _zone_center_radius(str(h["zone_id"]))[0], 0.0)
	# A ROOM'S BOSS IS THE FINALE. Spawning the record's template next to an
	# established instance boss put two bosses in one room (checked against the
	# entity registry, not against either service's map). Adopting the room's
	# boss means its death completes the horde and clears the room -- the same
	# body, not a copy.
	#
	# MID-RUN IS NOT THE FINALE (round 42). Adopting the room's boss for a wave
	# champion killed the room's own boss on beat two and cleared the room before
	# the run's last beat, so a dungeon could never hold a second encounter. A
	# mid-run champion stands as its own body on the wave ring; only the finale
	# is the room's boss.
	var boss = null
	if is_finale:
		boss = _room_boss(str(h["zone_id"]))
		if boss != null:
			GameLog.info("HordeEventService: horde %s adopts the room's own boss %s instead of spawning a second" % [
				horde_id, str(boss.entity_id)])
	# A CLEARED ROOM DOES NOT RE-ARM, through this path too. `spawn_instance_boss`
	# already refuses by name; the horde's own `spawn_boss` call walked past it and
	# put a fresh Vault Warden in a room whose boss had already paid.
	if boss == null and is_finale and in_room and ss != null and ss.has_method("instance_boss_refusal"):
		var cleared: String = str(ss.instance_boss_refusal(str(h["zone_id"])))
		if cleared != "":
			GameLog.error("HordeEventService: horde %s refused its finale: %s" % [horde_id, cleared])
			_notify_zone(str(h["zone_id"]), "The run ends: %s" % cleared,
				"horde_refused:%s" % horde_id)
			_finish_horde(horde_id, false)
			return
	if boss == null and ss != null and ss.has_method("spawn_boss"):
		var alert_scopes: Array = []
		if bool(h.get("bosses_alert", false)):
			# Zone + neighbors for open-world events (a town siege wants
			# nearby defenders). AlertScope objects only: a bare string
			# crashes NotificationService's broadcast scope walk.
			alert_scopes = [NotificationService.AlertScope.zone(str(h["zone_id"]), true)]
		var seat: Vector3 = zone_center if is_finale else _champion_seat(str(h["zone_id"]))
		boss = ss.spawn_boss(
			boss_template,
			seat,
			str(h["zone_id"]),
			boss_name,
			alert_scopes
		)
	if boss == null:
		# A beat that cannot stand is a REFUSAL, never a payout. This used to
		# complete the horde as a SUCCESS, paying for a body nobody fought -- a
		# skipped beat that looked like a cleared one.
		var beat := "finale" if is_finale else "wave %d champion" % int(h["wave_number"])
		var why := "horde %s refused its %s '%s': no body could stand (no payout)" % [
			horde_id, beat, boss_template]
		GameLog.error("HordeEventService: %s" % why)
		_notify_zone(str(h["zone_id"]), "The run ends: '%s' could not stand." % boss_template,
			"horde_refused:%s" % horde_id)
		_finish_horde(horde_id, false)
		return
	# Instance-scoped hordes pin their boss too: the boss carries
	# enemy_data, so it projects like a mob -- unpinned it would leak
	# into the overworld zone snapshot (the leak instance scoping
	# exists to prevent). The died->completion binding below still
	# fires: it watches the signal, not the projection path.
	var scope: String = str(h.get("instance_scope", ""))
	if scope != "" and "entity_id" in boss:
		var proj := get_node_or_null("/root/WorldStateProjection")
		if proj != null and proj.has_method("set_entity_scope_override"):
			proj.set_entity_scope_override(str(boss.entity_id), scope)
	# alert_scopes=[] keeps the metadata's own scope objects (a bare
	# string like "zone" would crash NotificationService's broadcast
	# when it walks the scopes array).
	# The boss is a bare Entity (no health_component chain), so its
	# unregistration never fires on death -- watch the died signal
	# directly to complete the horde.
	if boss.has_signal("died") and not boss.died.is_connected(_on_boss_died):
		boss.died.connect(_on_boss_died.bind(horde_id))
	h["boss_id"] = str(boss.entity_id)
	h["state"] = "boss"
	horde_boss_spawned.emit(horde_id, boss)
	_notify_zone(str(h["zone_id"]),
			"The horde leader has arrived!" if is_finale else "A wave champion has arrived!",
			"horde_boss:%s" % horde_id)

func _finish_horde(horde_id: String, success: bool) -> void:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return
	_hordes.erase(horde_id)
	_unbind_instance_scope(h)
	if success:
		var rewards := _distribute_rewards(horde_id, h)
		_track_horde_achievements(horde_id, h, rewards)
		_notify_zone(str(h["zone_id"]), "Horde defeated!", "horde_done:%s" % horde_id)
	horde_completed.emit(horde_id, success)

## ---------------------------------------------------------------------------
## Participation -> proportional rewards -> achievements
## ---------------------------------------------------------------------------

## EventHub.damage_dealt(source, target, amount, type): attribute damage
## to the horde the TARGET belongs to. Both horde mobs and the boss use
## EnemyData, so one template lookup resolves either.
func _on_damage_dealt(source, target, amount: int, _damage_type: String, _is_crit: bool = false) -> void:
	if source == null or target == null or not is_instance_valid(target):
		return
	if not ("entity_id" in source) or not ("enemy_data" in target) or target.enemy_data == null:
		return
	var tid := str(target.entity_id)
	for horde_id in _hordes:
		var h: Dictionary = _hordes[horde_id]
		if tid in h.get("all_mob_ids", []) or str(h.get("boss_id", "")) == tid:
			_record_participation(h, str(source.entity_id), "damage", absi(int(amount)))
			return

## EventHub.kill_rewarded(entity, killer, rewards): rewards.player_id is
## the credited winner (direct killer or threat owner) resolved by
## KillRewards -- reuse its verdict rather than re-deriving credit.
func _on_kill_rewarded(_entity, _killer, rewards: Dictionary) -> void:
	var player_id := str(rewards.get("player_id", ""))
	if player_id == "":
		return
	var eid := ""
	if _entity != null and "entity_id" in _entity:
		eid = str(_entity.entity_id)
	if eid == "":
		return
	for horde_id in _hordes:
		var h: Dictionary = _hordes[horde_id]
		if eid in h.get("all_mob_ids", []) or str(h.get("boss_id", "")) == eid:
			_record_participation(h, player_id, "kills", 1)
			return

func _record_participation(h: Dictionary, player_id: String, kind: String, amount: int) -> void:
	if player_id.is_empty() or amount == 0:
		return
	var parts: Dictionary = h["participants"]
	if not parts.has(player_id):
		parts[player_id] = {"damage": 0, "kills": 0, "last_seen": 0}
	parts[player_id][kind] = int(parts[player_id][kind]) + amount
	parts[player_id]["last_seen"] = Time.get_ticks_msec()
	# Participants of an instance-scoped horde get their live state
	# pinned next to the horde (their AOI resolves inside the instance).
	_pin_participant(h, player_id)

## Pin a player's live state to the horde's instance scope. Participants
## (damage/kills) AND zone entrants both land here: an entrant must be
## pinned at entry so their AOI receives the horde's diff entries from
## the first frame -- waiting for their first hit would blind them to
## the event they walked into, and late party members entering a live
## horde would never pin at all (the start guard rejects, not re-roots).
func _pin_participant(h: Dictionary, player_id: String) -> void:
	var scope: String = str(h.get("instance_scope", ""))
	if scope == "":
		return
	var proj := get_node_or_null("/root/WorldStateProjection")
	if proj != null and proj.has_method("set_entity_scope_override"):
		proj.set_entity_scope_override(player_id, scope)

## Proportional completion payout. Shares weight damage + kills; a top
## contributor takes roughly double a mid contributor. Everyone who
## swung at least once gets a share; nobody gets a free ride.
func _distribute_rewards(horde_id: String, h: Dictionary) -> Dictionary:
	var parts: Dictionary = h.get("participants", {})
	if parts.is_empty():
		return {}
	var total_gold := int(h.get("reward_gold", 0))
	var total_xp := int(h.get("reward_xp", 0))
	var weights: Dictionary = {}
	var weight_sum := 0.0
	for pid in parts:
		var p: Dictionary = parts[pid]
		var w := float(p.get("damage", 0)) + float(p.get("kills", 0)) * KILL_WEIGHT
		if w > 0.0:
			weights[pid] = w
			weight_sum += w
	if weights.is_empty() or weight_sum <= 0.0:
		return {}
	var es := get_node_or_null("/root/EntityService")
	var report: Dictionary = {}
	var gold_left := total_gold
	var xp_left := total_xp
	var count := weights.size()
	for pid in weights:
		var share: float = float(weights[pid]) / weight_sum
		var gold := 0
		var xp := 0
		if count == 1:
			gold = total_gold
			xp = total_xp
		else:
			gold = mini(gold_left, int(round(float(total_gold) * share)))
			xp = mini(xp_left, int(round(float(total_xp) * share)))
		gold_left -= gold
		xp_left -= xp
		report[pid] = {"gold": gold, "xp": xp,
			"damage": int(parts[pid].get("damage", 0)),
			"kills": int(parts[pid].get("kills", 0))}
	# Rounding leftovers: largest weight absorbs the remainder.
	if gold_left > 0 or xp_left > 0:
		var top: String = ""
		var top_w := -1.0
		for pid in weights:
			if weights[pid] > top_w:
				top_w = weights[pid]
				top = str(pid)
		if top != "":
			report[top]["gold"] = int(report[top]["gold"]) + gold_left
			report[top]["xp"] = int(report[top]["xp"]) + xp_left
	# Grant through the same duck-typed surface KillRewards uses.
	for pid in report:
		var player = es.get_entity(str(pid)) if es != null and es.has_method("get_entity") else null
		if player == null or not is_instance_valid(player):
			continue
		var gold: int = int(report[pid]["gold"])
		var xp: int = int(report[pid]["xp"])
		if xp > 0 and player.has_method("add_experience"):
			player.add_experience(xp)
		elif xp > 0 and "xp" in player:
			player.xp = int(player.xp) + xp
		if gold > 0 and player.has_method("add_gold"):
			player.add_gold(gold)
		elif gold > 0 and "gold" in player:
			player.gold = int(player.gold) + gold
	horde_rewards_distributed.emit(horde_id, report)
	return report

## ---------------------------------------------------------------------------
## Death tracking (authoritative via EntityService unregistration)
## ---------------------------------------------------------------------------

func _on_entity_unregistered(entity, _metadata = null) -> void:
	if entity == null:
		return
	for horde_id in _hordes.keys():
		var h: Dictionary = _hordes[horde_id]
		if str(h["boss_id"]) == str(entity.entity_id) and str(h["state"]) == "boss":
			_advance_after_boss(horde_id)
			return

## The boss Entity emits died(killer) on death; bound with horde_id.
## Bosses are bare Entities (no health chain), so unregistration never
## fires on death -- this signal IS the boss-completion trigger.
## Kill participation for the boss blow comes from SpawnService's
## _on_boss_entity_died -> KillRewards.award_kill -> kill_rewarded
## (connected before this one, while the horde is still live) -- do
## NOT re-attribute here or the finishing blow double-counts.
func _on_boss_died(_killer, horde_id: String) -> void:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return
	if str(h["state"]) == "boss":
		_advance_after_boss(horde_id)

## A wave boss went down: the finale completes the horde; a mid-horde
## wave boss pays its wave rewards, clears the wave, and rolls into
## the inter-wave break (next wave follows).
func _advance_after_boss(horde_id: String) -> void:
	var h: Dictionary = _hordes.get(horde_id, {})
	if h.is_empty():
		return
	var wave: int = int(h["wave_number"])
	if bool(h.get("boss_is_finale", false)) or wave >= int(h["waves"]):
		# The finale wave's own payout (wave_def reward) is merged here:
		# its mobs were cleared into _spawn_boss (no merge on that path)
		# and this boss death is the completion event.
		_merge_wave_rewards(h, wave)
		_finish_horde(horde_id, true)
		return
	_merge_wave_rewards(h, wave)
	horde_wave_cleared.emit(horde_id, wave)
	_notify_zone(str(h["zone_id"]), "Wave %d cleared!" % wave,
			"horde_wcleared:%s:%d" % [horde_id, wave])
	h["boss_id"] = ""
	h["state"] = "inter_wave"
	h["grace_left"] = float(h["inter_wave_delay"])

## Per-wave payout: a wave_def may pay on CLEAR (merged into the
## completion pool so the end-of-horde proportional distribution
## includes it).
func _merge_wave_rewards(h: Dictionary, wave: int) -> void:
	var defs: Array = h.get("wave_defs", [])
	var wave_idx: int = wave - 1
	if wave_idx >= 0 and wave_idx < defs.size() and defs[wave_idx] is Dictionary:
		var wdef: Dictionary = defs[wave_idx]
		var wgold: int = int(wdef.get("reward_gold", -1))
		var wxp: int = int(wdef.get("reward_xp", -1))
		if wgold >= 0:
			h["reward_gold"] = int(h["reward_gold"]) + wgold
		if wxp >= 0:
			h["reward_xp"] = int(h["reward_xp"]) + wxp

## Completion-side achievement credit: every participant gets "horde"
## tracked once; MVP (largest weight) also gets "horde_mvp". Bloom hordes
## also credit "bloom" (containment). Persistence and unlock logic live in
## AchievementService; this only feeds events.
## AchievementService has no class_name -- resolve via the main loop, the same
## route AchievementService._service uses: an absolute "/root/..." path is
## rejected in --script/headless contexts and would silently no-op.
func _track_horde_achievements(horde_id: String, h: Dictionary, rewards: Dictionary) -> void:
	var ach := _achievement_service()
	if ach == null:
		return
	if rewards.is_empty():
		return
	var parts: Dictionary = h.get("participants", {})
	var mvp := ""
	var mvp_w := -1.0
	for pid in parts:
		var p: Dictionary = parts[pid]
		var w := float(p.get("damage", 0)) + float(p.get("kills", 0)) * KILL_WEIGHT
		if w > mvp_w:
			mvp_w = w
			mvp = str(pid)
	# Bloom hordes are containment deeds as well as hordes (prd-quests.md
	# section 4: "extend with ... Bloom-containment deeds").
	var is_bloom := horde_id.begins_with("bloom")
	for pid in rewards:
		ach.track(str(pid), "horde", 1)
		if is_bloom:
			ach.track(str(pid), "bloom", 1)
	if mvp != "" and rewards.has(mvp):
		ach.track(mvp, "horde_mvp", 1)

## ---------------------------------------------------------------------------
## Helpers
## ---------------------------------------------------------------------------

func _achievement_service() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml == null or not ml is SceneTree:
		return null
	var r: Window = (ml as SceneTree).root
	if r == null:
		return null
	return r.get_node_or_null("AchievementService")

## Living horde mobs: tracked ids resolved through EntityService (a mob
## killed by guards/despawns still unregisters, so the count stays
## honest even when deaths happen out-of-band).
func _living_mob_count(h: Dictionary) -> int:
	var es := get_node_or_null("/root/EntityService")
	if es == null or not es.has_method("get_entity"):
		return 0
	var living := 0
	for eid in h.get("mobs_spawned_ids", []):
		var e = es.get_entity(str(eid))
		if e == null or not is_instance_valid(e):
			continue
		var dead: bool = bool(e.get("is_dead")) if "is_dead" in e else false
		if not dead:
			living += 1
	return living

func _has_active_horde_in_zone(zone_id: String) -> bool:
	return active_horde_in_zone(zone_id) != ""

func _zone_data(zone_id: String):
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_zone"):
		return zm.get_zone(zone_id)
	return null

## [center, radius] for a zone, duck-typed: ZoneData carries
## zone_center/zone_radius; stub dictionaries may use center/radius.
## Defaults [Vector3.ZERO, 0.0] when unknown.
func _zone_center_radius(zone_id: String) -> Array:
	# A room id is not a zone id, and `get_zone()` answers null for both
	# mistakes. That cost a second "Vault Warden" at the world origin once; the
	# question now has ONE answer (ZoneManager.resolve_zone_or_room), so this
	# site cannot be the next one to guess.
	var zm := get_node_or_null("/root/ZoneManager")
	if zm == null or not zm.has_method("resolve_zone_or_room"):
		return [Vector3.ZERO, 0.0]
	var answer: Dictionary = zm.resolve_zone_or_room(zone_id)
	var refusal := str(answer.get("refusal", ""))
	if refusal != "":
		GameLog.info("HordeEventService: %s" % refusal)
		return [Vector3.ZERO, 0.0]
	if str(answer.get("kind", "")) == "room":
		# A room rings around the seat its own shelf derives -- never the origin.
		return [answer.get("seat", Vector3.ZERO), float(answer.get("radius", 0.0))]
	var zone = answer.get("zone", null)
	if zone == null:
		return [Vector3.ZERO, 0.0]
	var center: Vector3 = Vector3.ZERO
	var radius: float = 0.0
	if "zone_center" in zone:
		center = zone.zone_center
	elif "center" in zone:
		center = zone.center
	if "zone_radius" in zone:
		radius = float(zone.zone_radius)
	elif "radius" in zone:
		radius = float(zone.radius)
	return [center, radius]


## Horde mobs inherit a template from the zone's own spawn points so a
## horde matches what the zone already populates with.
func _template_for_zone(zone_id: String) -> String:
	var ss := get_node_or_null("/root/SpawnService")
	if ss == null or not ss.has_method("get_zone_spawn_points"):
		return ""
	var points: Array = ss.get_zone_spawn_points(zone_id)
	for point in points:
		var template_id := ""
		if point is Dictionary:
			template_id = str(point.get("enemy_template_id", ""))
		elif "enemy_template_id" in point:
			template_id = str(point.enemy_template_id)
		if not template_id.is_empty():
			return template_id
	return ""

## Zone-scoped notification (server scope, deduped by key).
func _notify_zone(zone_id: String, message: String, dedupe: String) -> void:
	if NotificationService == null:
		return
	NotificationService.notify(
		NotifKind.ADMIN_ALERT,
		message,
		"HordeEventService",
		dedupe,
		{"zone_id": zone_id},
		""
	)

## Sweep every living horde mob (stop/abort path). Horde ids live in
## EntityService metadata; this walks the horde's known mob ids plus
## any registered entity whose metadata tags this horde.
func _sweep_horde(h: Dictionary, reason: String) -> void:
	var es := get_node_or_null("/root/EntityService")
	if es != null and es.has_method("get_entity"):
		# Cumulative list: every mob the horde ever produced, not just
		# the current wave.
		for eid in h.get("all_mob_ids", []):
			var e = es.get_entity(str(eid))
			if e != null and is_instance_valid(e):
				if es.has_method("unregister_entity"):
					es.unregister_entity(e, "horde_sweep")
				e.queue_free()
	# Release instance-scope pins (mobs + participants) so the next
	# horde's state starts from a clean scope.
	var proj := get_node_or_null("/root/WorldStateProjection")
	if proj != null and proj.has_method("clear_entity_scope_override"):
		for eid in h.get("all_mob_ids", []):
			proj.clear_entity_scope_override(str(eid))
		for pid in h.get("participants", {}):
			proj.clear_entity_scope_override(str(pid))
		for pid in h.get("zone_entrants", {}):
			proj.clear_entity_scope_override(str(pid))
	var boss_id := str(h.get("boss_id", ""))
	if boss_id != "":
		var es2 := get_node_or_null("/root/EntityService")
		if es2 != null and es2.has_method("get_entity"):
			var boss = es2.get_entity(boss_id)
			if boss != null and is_instance_valid(boss):
				var ss := get_node_or_null("/root/SpawnService")
				if ss != null and ss.has_method("despawn_boss"):
					ss.despawn_boss(boss)
	GameLog.info("HordeEventService: swept horde %s (%s)" % [str(h.get("id", "?")), reason])
