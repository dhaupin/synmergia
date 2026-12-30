## Enemy -- basic enemy entity with health and simple AI
extends "res://core/entities/entity.gd"

class_name Enemy
const LootTable = preload("res://core/schemas/loot_table.gd")
const HealthComponent = preload("res://core/components/health_component.gd")
const AggroComponent = preload("res://core/components/aggro_component.gd")
const KillRewards = preload("res://core/services/kill_rewards.gd")
const EventService = preload("res://core/services/event_service.gd")
const EnemyData = preload("res://core/schemas/enemy_data.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const ModelData = preload("res://core/schemas/model_data.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
const SkinMerge = preload("res://core/world/skin_merge.gd")
const FloatingName = preload("res://entities/floating_name.gd")

## Mirror of the Entity damage event with explicit damage_type, consumed
## by the HUD bridge (world_playable) and CombatSystem listeners.
signal damage_dealt(source, target, amount: int, damage_type: String, is_crit: bool)
# enemy_data lives on base Entity (entity.gd) so bosses/elites carry it too.

@export var starting_health: int = 30
@export var starting_level: int = 1
@export var loot_table_id: String = ""

## AI locomotion spends the body's stamina pool (the same field the template
## seeds). A wolf's small pool and a bear's large pool become a real chase
## difference: once exhausted, the enemy drops to the exhausted gait until
## TickService regenerates it.
const MOVE_STAMINA_PER_S: float = 3.0
const EXHAUSTED_SPEED_MULT: float = 0.6

## Set true by spawn pipelines (SpawnService.spawn_enemy_direct,
## HordeEventService._produce_mob) AFTER pre-configuring level/stats/
## health on the node. When set, _ready's _load_from_data() skips the
## template reload that would otherwise clobber those values (a level-7
## /spawn enemy came out as the template's level 1). Plain .new() spawns
## leave it false and keep the default template-driven behavior.
var spawn_data_applied: bool = false

## The health component is looked up at runtime (via _resolve_health)
## rather than via @onready. The @onready form used to fail in 4.7 with a
## "Parent path vanished" warning when the enemy was instantiated
## together with its HealthComponent in the same scene, because the
## child subtree isn't fully resolved at the moment the parent's
## @onready block runs. The deferred lookup runs from _ready after
## the node is fully in the tree.
var health_component: HealthComponent = null
var aggro_component: AggroComponent = null
## Optional enemy loadout. The same InventoryComponent and Item records the
## player uses; absent when a template authors no equipment_ids.
var inventory_component = null
var _ai = null  # EnemyAI child, if attached (set via attach_ai)

## The brain's requested gait. EnemyAI writes this on every state change
## (0 = stand still), and the body's ONE speed source reads it. Without
## the field the brain's chase_speed/patrol_speed were dead writes: the
## body walked every state at the template's base pace, so a chase was as
## slow as a wander and a designer could not tune either.
var move_speed: float = 0.0

var _wander_target: Vector3 = Vector3.ZERO
var _wander_timer: float = 0.0

## Last combatant that damaged this enemy (killer-of-record fallback).
## Set in take_damage; cleared when no valid source. Used by the
## XP/kill-reward hook when no explicit killer reaches _on_died.
var _last_damager: Node = null

## Movement Design System: cached MovementProfile (resolved lazily in
## _movement_profile(); null until first speed query after boot).
var _movement_profile_cache: MovementProfile = null

## AnimationPlayer on the mounted model (null when the enemy has no
## model record or the model carries no animations).
var _model_anim: AnimationPlayer = null
var _model_data_cache: ModelData = null

## LOD chain (#196): level -> mounted root. Empty for a single-mesh model,
## which is every shipped asset today, so the swap below is inert until a
## record authors variants. Level 0 is the ModelRoot mounted by _mount_model.
var _model_lod_roots: Dictionary = {}
var _model_lod_level: int = 0
## Skinned variants still animate (T097): level -> the variant's own player,
## driven from the base body's clip so a far actor does not freeze in bind pose.
var _model_lod_anims: Dictionary = {}

## The stand-at-rest law has run for this body (enemy.gd `_stand_at_rest`).
var _stood_once: bool = false

## Hitbox Profile System: cached profile (resolved lazily; null until
## first _apply_hitbox_profile after boot).
var _hitbox_profile_cache: HitboxProfile = null


func _ready() -> void:
	entity_type = EntityType.ENEMY
	relation = Relation.HOSTILE
	controller_type = ControllerType.HOSTILE_AI
	add_to_group("enemies")

	if enemy_data:
		_load_from_data()
	elif starting_health > 0:
		max_health = starting_health
		current_health = starting_health

	# Equipment is applied before the health component binds, so armor that
	# adds vitality cannot leave the component on a stale pool.
	_apply_equipment_loadout()

	_resolve_health()
	if health_component == null:
		# Runtime-spawned enemies (no scene HealthComponent child) get one here.
		health_component = HealthComponent.new()
		add_child(health_component)
	if health_component:
		health_component.max_health = max_health
		health_component.current_health = current_health
		health_component.health_depleted.connect(_on_died)

	# Skinned .glb models mount here (wolf was the first; the box
	# placeholders stay for everything else until models exist).
	_mount_model()
	# Round 12: the placeholder path is a species-shaped procedural body
	# (no-op when a ModelRoot mounted or no template is set).
	_build_procedural_body()
	# Hitbox Profile System: apply the data-driven collision shape and
	# the matching model scale AFTER _mount_model so the visual and the
	# collider always agree (both read the same EnemyData.scale).
	_apply_hitbox_profile()
	_apply_model_scale()

	# Threat table: enemies track who generates threat (damage, heals,
	# taunts) and EnemyAI reads it for in-combat target switching.
	# Training dummies skip it: no threat can exist without a brain,
	# and a dummy threat table would pollute kill-credit fallbacks.
	if aggro_component == null and not is_training_dummy():
		aggro_component = AggroComponent.new()
		add_child(aggro_component)

	# Fighters carry the combat effect stack (aura mirror + GCD/casting
	# component); training dummies only need the aura tracker.
	_ensure_effect_stack(not is_training_dummy())

	# Nameplate law: every enemy gets a floating name plate. Kind is
	# read from the template's enemy class (elite/boss scale up), and
	# world bosses (metadata WORLD_BOSS) get the big plate from
	# SpawnService; ensure() is create-or-update so double-wiring is
	# harmless.
	var plate_kind := "enemy"
	var plate_cfg := {}
	if enemy_data != null and "enemy_type" in enemy_data:
		var etype := int(enemy_data.enemy_type)
		if etype == EnemyData.EnemyType.WORLD_BOSS or etype == EnemyData.EnemyType.RAID_BOSS:
			plate_kind = "boss"
			plate_cfg = {"big": true}
		elif etype == EnemyData.EnemyType.BOSS:
			plate_kind = "boss"
		elif etype == EnemyData.EnemyType.CHAMPION or etype == EnemyData.EnemyType.ELITE:
			plate_kind = "elite"
	FloatingName.ensure(self, FloatingName.compose_text(display_name, level), plate_kind, plate_cfg)

	GameLog.info("Enemy spawned: %s (lvl %d, %d HP)" % [display_name, level, max_health])


## Equip the template's optional item loadout through the SAME inventory,
## stat, hand-legality and shield lanes a player uses. Items are deep-copied
## from the data catalog so durability and stack state never leak between
## enemy instances.
func _apply_equipment_loadout() -> void:
	if enemy_data == null or not ("equipment_ids" in enemy_data):
		return
	var ids: Array = enemy_data.equipment_ids
	if ids.is_empty():
		return
	var ds = get_node_or_null("/root/DataService")
	if ds == null or not ds.has_method("get_item"):
		return
	var bag = InventoryComponent.new()
	bag.name = "InventoryComponent"
	bag.max_inventory_slots = maxi(24, ids.size() + 4)
	bag.set_owner_id(entity_id)
	add_child(bag)
	inventory_component = bag
	for raw_id in ids:
		var item_id: String = str(raw_id)
		var source = ds.get_item(item_id)
		if source == null:
			GameLog.warn("Enemy %s loadout missing item %s" % [entity_id, item_id])
			continue
		var item: Item = Item.from_dict(source.to_dict())
		if not bag.add_item(item):
			GameLog.warn("Enemy %s loadout could not carry %s" % [entity_id, item_id])
			continue
		var slot: int = bag.find_item(item_id)
		if slot >= 0 and not bag.equip_item(slot):
			GameLog.warn("Enemy %s loadout could not equip %s (hand legality)" % [entity_id, item_id])

## Enemy health is template-owned. Equipment vitality is a real stat bonus,
## but it must not rewrite the authored pool through Entity's generic
## 100 + vitality * 10 formula (a 6500 HP boss would become a 1300 HP mob).
func _calculate_max_resources() -> void:
	if enemy_data != null:
		return
	super._calculate_max_resources()

## The enemy swing: its authored body band plus the equipped main-hand roll.
## Spawn pipelines seed attack_damage_min/max on the stat block; a direct
## scene template falls back to the record's raw authored band.
func get_attack_power() -> int:
	var body: int = get_stat("strength") * 2
	var lo: int = int(stats.get("attack_damage_min", 0))
	var hi: int = int(stats.get("attack_damage_max", 0))
	if hi <= 0 and enemy_data != null and enemy_data.has_method("get_raw_damage_range"):
		var band: Vector2i = enemy_data.get_raw_damage_range()
		lo = band.x
		hi = band.y
	if hi > 0:
		body = randi_range(maxi(lo, 0), maxi(hi, 0))
	var bag = _inventory_bag()
	if bag == null:
		return body
	body += get_weapon_damage_roll(Item.WeaponDamageType.PHYSICAL)
	return _dual_wield_power(body, Item.WeaponDamageType.PHYSICAL, bag)

func _load_from_data() -> void:
	if spawn_data_applied:
		# A spawn pipeline pre-applied template data (possibly with a
		# level override and scaled stats): re-loading from the template
		# here would reset that work (e.g. the horde's "Wolf [3]"
		# display suffix and the level itself). Keep everything as-is.
		return
	if "display_name" in enemy_data and enemy_data.display_name:
		display_name = enemy_data.display_name
	if "level" in enemy_data:
		level = int(enemy_data.level)
	if "health" in enemy_data:
		max_health = int(enemy_data.health)
		current_health = max_health
	# The template's authored stamina is the live pool, exactly like health:
	# an Enemy._ready does not run Entity._calculate_max_resources (which would
	# derive a pool from endurance), so the template is the one source.
	if "stamina" in enemy_data:
		max_stamina = float(maxi(int(enemy_data.stamina), 0))
		current_stamina = max_stamina
	# A directly instantiated template still gets its raw primaries, crit,
	# wards, and body damage band. Spawn pipelines that already seeded the
	# body return above (spawn_data_applied), so this cannot double-scale.
	if enemy_data.has_method("apply_stats_to"):
		enemy_data.apply_stats_to(self)


## Walks the local subtree to find a HealthComponent. The scene attaches
## a child node literally named "HealthComponent" in world_playable.tscn;
## enemies spawned at runtime (e.g. via SpawnService) may use any name, so
## we also fall back to a type-based search.
func _resolve_health() -> void:
	if health_component:
		return
	var named: Node = get_node_or_null("HealthComponent")
	if named and named is HealthComponent:
		health_component = named
		return
	# Type-based fallback: walk children.
	for child in get_children():
		if child is HealthComponent:
			health_component = child
			return


func _physics_process(delta: float) -> void:
	if health_component and health_component._is_dead:
		return
	# First frame in the tree: stand on the surface once, even if this body
	# never gets a steer (a training dummy never does).
	_stand_at_rest()
	_apply_model_lod()
	_tick_procedural_idle(delta)

	# EnemyAI (when attached) steers via move_direction; also apply
	# basic separation-free movement for a wandering feel.
	if _ai != null:
		if move_direction.length_squared() > 0.001:
			var speed: float = _current_speed()
			global_position += move_direction * speed * delta
			_face_travel(move_direction)
			# The chase is work. TickService owns the regen on the same pool.
			current_stamina = maxf(0.0, current_stamina - MOVE_STAMINA_PER_S * delta)
			move_direction = Vector3.ZERO  # consume the steer for this frame
		_update_model_anim(true)
	else:
		_update_model_anim(false)


## THE STAND LAW (the sideways-vertical wolf bug, world-shape aware):
## the body's up is the local planet radial when a planet frame exists
## (spherical world), else classic Y. Forward is the horizon part of
## the wished direction; every steer re-stands the body so patrol
## reads asWalking on the ground, never tipping or rolling.
func _face_travel(dir: Vector3) -> void:
	if dir.length_squared() < 0.000001:
		return
	var up := _surface_up()
	var fwd: Vector3 = dir - up * dir.dot(up)
	if fwd.length_squared() < 0.000001:
		return  # straight up/down wish: no heading to face
	fwd = fwd.normalized()
	# Every other entity class faces -Z; the model root's own PI yaw
	# keeps the authored forward on -Z too. The basis math is the ONE seat
	# law (`SeatLaw.face`), not a third copy of it: pass the TRAVEL heading,
	# because SeatLaw.face puts the node's -Z (the visual forward) on face_dir.
	# Passing -fwd turned every walker around and made guards walk backwards.
	SeatLaw.face(self, fwd, up)
	_update_model_anim(true)


## The body's up: the local planet radial when a planet frame exists (spherical
## world), else classic Y. One law, because the stand at rest and every steer
## must agree or a body would tip the moment it starts walking. The frame is
## resolved by `SeatLaw` (the world that owns it), never by a second copy here.
func _surface_up() -> Vector3:
	# ONE owner (`SeatLaw.planet_up`): the frame is answered by the world that
	# owns it, and a centre at (0,0,0) is a legal centre -- reading zero as
	# "no frame" stood every body on world +Y on the small globes, where the
	# centre really is the origin.
	return SeatLaw.planet_up(self)


## THE STAND AT REST (round 86). `_face_travel` stands a body every time it
## steers, so a wandering wolf is upright -- but a body that NEVER steers kept
## its identity basis, and on the globe that means lying on its side. Measured
## at boot in the real world: every wildlife body's up was 89-90 deg off the
## local radial. The training dummy is the one body with no brain, so it lay
## half under the grass for the whole session, and a player looking at its
## label saw an empty field. Every body is now stood once, on its first physics
## frame in the tree, because the spawn door sets `global_position` AFTER
## `add_child`, so `_ready` is too early. Its authored facing is kept: the
## forward is projected onto the new horizon instead of being reset.
func _stand_at_rest() -> void:
	if _stood_once:
		return
	# A body with NO planet frame is already level on world +Y: there is nothing
	# to stand, and latching is correct. A body WITH a frame is stood even when
	# the frame's up happens to be +Y (a pole seat), so a tilted basis is never
	# excused by the pole. The old law latched BEFORE that test, so a body that
	# spawned ahead of its frame never tried again.
	if not SeatLaw.has_planet_frame(self):
		_stood_once = true
		return
	var up := _surface_up()
	# The enemy MODEL ROOT carries its own PI yaw, so this node's -Z is the
	# visual forward: passing the old -Z keeps the model facing where it faced
	# while standing the body on the new up. Passing +Z flipped resting bodies
	# 180 degrees (guards and dummies faced backwards at rest).
	SeatLaw.face(self, -global_transform.basis.z, up)
	_stood_once = true


## Resolve this enemy's model record. No path fallback: an enemy without
## a model_id runs its placeholder body, and a bad id is a data error.
func _resolve_model() -> ModelData:
	if _model_data_cache != null:
		return _model_data_cache
	if enemy_data == null or enemy_data.model_id.is_empty() or DataService == null:
		return null
	_model_data_cache = DataService.get_model(enemy_data.model_id)
	if _model_data_cache == null:
		# The state name comes from the data's own door, so the log says the
		# same sentence the test and any tooltip say.
		GameLog.warn("Enemy: " + enemy_data.model_state(null))
	return _model_data_cache


## Mount the ModelData asset under a ModelRoot and hide any scene-level
## placeholder mesh the author left behind. The record is the only model
## path; an absent model_id keeps the placeholder.
func _mount_model() -> void:
	var model := _resolve_model()
	if model == null or model.asset_path.is_empty():
		return
	if not _mount_base_model(model):
		return
	_update_model_anim(false)
	_mount_lod_chain(model)
	GameLog.info("Enemy: mounted model %s" % model.id)


## A streamed model landed (#336): re-mount once if this body is still bare.
func _on_model_ready(path: String) -> void:
	var model := _resolve_model()
	if model == null:
		return
	if model.asset_path == path and get_node_or_null("ModelRoot") == null:
		_mount_model()
		return
	# A streamed LOD variant landed after the base: build the level now and
	# take the level this distance earns in the same frame.
	if model.has_lod() and path in model.lod_asset_paths and get_node_or_null("ModelRoot") != null:
		_mount_lod_chain(model)
		_apply_model_lod()


## Mount LEVEL 0 -- the record's own asset -- under ModelRoot, hide the
## author's placeholder mesh, and cache its AnimationPlayer. Split out of
## _mount_model so a probe can mount a record it authored itself: the LOD
## swap is only testable when a real level 0 sits next to the variants.
## Returns false (with a named warning) when the asset cannot be mounted.
func _mount_base_model(model: ModelData) -> bool:
	if model == null or model.asset_path.is_empty():
		return false
	if get_node_or_null("ModelRoot") != null:
		return true
	var path := model.asset_path
	if not ModelStreamLaw.is_streamed(path) and not ResourceLoader.exists(path):
		GameLog.warn("Enemy: model asset missing: " + path)
		return false
	var svc := get_node_or_null("/root/ModelStreamService") as ModelStreamDispatcher
	var packed: PackedScene = null
	if svc != null:
		packed = svc.packed_for(path)
	else:
		packed = load(path) as PackedScene
	if packed == null:
		if svc != null and ModelStreamLaw.is_streamed(path):
			# Web streams the actor GLBs (#336): ask for the bytes and retry on
			# model_ready. The authored placeholder stands in until then.
			if not svc.model_ready.is_connected(_on_model_ready):
				svc.model_ready.connect(_on_model_ready)
			svc.request(path)
			return false
		GameLog.warn("Enemy: model asset failed to load: " + path)
		return false
	var root := Node3D.new()
	root.name = "ModelRoot"
	add_child(root)
	var inst := packed.instantiate()
	inst.name = model.id
	root.add_child(inst)
	# THE BODY FINISH: albedo lift + fresnel rim + the body light layer.
	BodyFinish.finish(inst)
	# THE SKINNED FOLD: the same mount door every actor body calls, so an enemy
	# body costs one draw per material instead of one per part.
	SkinMerge.fold_if_enabled(inst)
	# Face travel direction -Z like every other entity.
	root.rotation.y = PI
	_model_anim = _find_anim_player(inst)
	# Hide the author's placeholder box mesh once the record's model mounts.
	for c in get_children():
		if c is MeshInstance3D:
			c.visible = false
	return true


## Build the record's LOD chain now, hidden, so a swap at range is a
## visibility flip and never a load spike while the player closes in. Which
## levels exist and where they take over is the RECORD's law
## (ModelData.lod_for_distance / lod_asset_for); this only mounts what the
## record names, and a record with no chain mounts nothing (today's case).
func _mount_lod_chain(model: ModelData) -> void:
	if model == null or not model.has_lod():
		return
	var svc := get_node_or_null("/root/ModelStreamService") as ModelStreamDispatcher
	var base_root := get_node_or_null("ModelRoot") as Node3D
	for level in range(1, model.lod_level_count()):
		if _model_lod_roots.has(level):
			continue
		var lod_path: String = model.lod_asset_for(level)
		var packed: PackedScene = null
		if svc != null:
			packed = svc.packed_for(lod_path)
			if packed == null:
				if ModelStreamLaw.is_streamed(lod_path):
					# The base model is already up; the variant streams in later
					# and _on_model_ready builds this level then.
					if not svc.model_ready.is_connected(_on_model_ready):
						svc.model_ready.connect(_on_model_ready)
					svc.request(lod_path)
					continue
				if not ResourceLoader.exists(lod_path):
					# validate() is where a ragged chain is refused by name; a file
					# that vanished after that only costs the level, never the mount.
					GameLog.warn("Enemy: LOD %d asset missing for %s: %s" % [level, model.id, lod_path])
					continue
		else:
			if not ResourceLoader.exists(lod_path):
				GameLog.warn("Enemy: LOD %d asset missing for %s: %s" % [level, model.id, lod_path])
				continue
			packed = load(lod_path) as PackedScene
		if packed == null:
			GameLog.warn("Enemy: LOD %d failed to load for %s: %s" % [level, model.id, lod_path])
			continue
		var root := Node3D.new()
		root.name = "ModelRootLOD%d" % level
		add_child(root)
		var inst := packed.instantiate()
		inst.name = "%s_lod%d" % [model.id, level]
		root.add_child(inst)
		BodyFinish.finish(inst)
		SkinMerge.fold_if_enabled(inst)
		root.rotation.y = PI
		if base_root != null:
			root.scale = base_root.scale
		# The variant keeps its own skeleton and clips (T097 actor LOD): a
		# far actor can play the base body's clip from the same pose.
		var ap := _find_anim_player(inst)
		if ap != null:
			if ap.root_node.is_absolute():
				ap.root_node = ap.get_parent().get_path()
			_model_lod_anims[level] = ap
		root.visible = false
		_model_lod_roots[level] = root
	if not _model_lod_roots.is_empty():
		GameLog.info("Enemy: mounted LOD chain for %s (%d levels)" % [model.id, model.lod_level_count()])


## Show only the level this camera distance earns.
func _apply_model_lod() -> void:
	if _model_lod_roots.is_empty() or _model_data_cache == null:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var want: int = _model_data_cache.lod_for_distance(global_position.distance_to(cam.global_position))
	# A level whose asset was missing falls back to the nearest one that did
	# mount, so a hole never leaves full detail drawing at 2 km.
	while want > 0 and not _model_lod_roots.has(want):
		want -= 1
	if want == _model_lod_level:
		return
	_model_lod_level = want
	var base := get_node_or_null("ModelRoot")
	if base != null:
		base.visible = want == 0
	for level in _model_lod_roots.keys():
		_model_lod_roots[level].visible = int(level) == want
		var ap: AnimationPlayer = _model_lod_anims.get(int(level))
		if ap != null and is_instance_valid(ap) and int(level) != want and ap.is_playing():
			ap.stop()
	_sync_lod_anim()


## Play the base body's current clip on the shown variant from the same time,
## so a skinned actor variant (T097) stands and walks like its level 0 body
## instead of freezing in bind pose. A static variant has no player and is
## left alone.
func _sync_lod_anim() -> void:
	if _model_lod_level <= 0 or _model_anim == null or not is_instance_valid(_model_anim):
		return
	var ap: AnimationPlayer = _model_lod_anims.get(_model_lod_level)
	if ap == null or not is_instance_valid(ap):
		return
	var clip: String = _model_anim.current_animation
	if clip.is_empty() or not ap.has_animation(clip):
		return
	if ap.current_animation != clip or not ap.is_playing():
		ap.play(clip)
		ap.seek(_model_anim.current_animation_position, true)


## The level the swap currently shows (0 = full detail). Observable so a
## probe can assert the switch happened without reading private state, and
## so a debug overlay can print it.
func current_model_lod_level() -> int:
	return _model_lod_level


## Hitbox Profile System: resolve this creature's HitboxProfile from
## EnemyData.hitbox_profile_id (falls back through
## DataService.get_creature_hitbox_profile, which derives the body plan
## from animation_set; cached).
func _hitbox_profile() -> HitboxProfile:
	if _hitbox_profile_cache != null:
		return _hitbox_profile_cache
	if DataService:
		_hitbox_profile_cache = DataService.get_creature_hitbox_profile(enemy_data)
	if _hitbox_profile_cache == null:
		GameLog.warn("Enemy: no hitbox profile resolved for %s -- keeping scene shape" % display_name)
	return _hitbox_profile_cache


## Apply the HitboxProfile collision shape to this enemy. Prefers the
## scene-authored "Hitbox" CollisionShape3D child (StaticBody3D/Hitbox
## in the playable world); otherwise builds one under a StaticBody3D.
## The profile's height_offset centers the shape on the entity origin
## (feet-on-floor), replacing the hand-placed transforms in .tscn files.
func _apply_hitbox_profile() -> void:
	var profile: HitboxProfile = _hitbox_profile()
	if profile == null:
		return
	var base_scale := _body_scale()
	var shape := profile.build_shape(base_scale)
	var dims := profile.get_dims(base_scale)

	var target: CollisionShape3D = null
	# Scene-authored nodes win so level designers keep node-order control.
	var named_body := get_node_or_null("StaticBody3D")
	if named_body != null:
		var named_shape := named_body.get_node_or_null("Hitbox") as CollisionShape3D
		if named_shape != null:
			target = named_shape
		elif named_body is CollisionShape3D:
			target = named_body
	if target == null:
		var direct := get_node_or_null("Hitbox") as CollisionShape3D
		if direct != null:
			target = direct
	if target == null:
		# Guards (and older scenes) author a bare direct CollisionShape3D.
		var plain := get_node_or_null("CollisionShape3D") as CollisionShape3D
		if plain != null:
			target = plain
	if target == null:
		# No scene-authored shape: create the standard StaticBody3D/Hitbox
		# pair. Deferred add: _ready can run while the tree is mid-setup
		# during scene instantiation (guards in world_playable hit this)
		# and a sync add_child there is rejected. Shape/offset are plain
		# properties, so setting them now still applies when the body lands.
		var body := StaticBody3D.new()
		body.name = "StaticBody3D"
		add_child.call_deferred(body)
		target = CollisionShape3D.new()
		target.name = "Hitbox"
		body.add_child(target)

	target.shape = shape
	target.position = Vector3(0.0, float(dims["offset"]), 0.0)
	GameLog.info("Enemy: hitbox '%s' applied to %s" % [profile.id, display_name])


## The body scale: a resolved model record owns it; otherwise the enemy
## template's scale keeps its placeholder/hitbox size.
func _body_scale() -> float:
	var model := _resolve_model()
	if model != null:
		return model.scale
	if enemy_data != null:
		var sc = enemy_data.get("scale")
		if sc != null:
			return float(sc)
	return 1.0


## Scale the mounted model by the resolved body scale so the visual matches
## the clamped hitbox. Placeholders keep their authored size.
func _apply_model_scale() -> void:
	var sc := _body_scale()
	if is_equal_approx(sc, 1.0):
		return
	var model_root := get_node_or_null("ModelRoot") as Node3D
	if model_root == null:
		return
	var profile: HitboxProfile = _hitbox_profile()
	var s: float = profile.clamp_scale(sc) if profile != null else clampf(sc, 0.25, 4.0)
	model_root.scale = Vector3(s, s, s)
	for level in _model_lod_roots.keys():
		_model_lod_roots[level].scale = Vector3(s, s, s)


func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _find_anim_player(c)
		if f != null:
			return f
	return null


## Swap walk/idle clips with movement state. The .glb's AnimationPlayer
## targets an absolute root (like /rig_wolf/Skeleton3D); repoint it
## relative to the model root so instancing under any parent resolves.
func _update_model_anim(moving: bool) -> void:
	if _model_anim == null or not is_instance_valid(_model_anim):
		return
	if _model_anim.root_node.is_absolute():
		_model_anim.root_node = _model_anim.get_parent().get_path()
	var model := _resolve_model()
	if model == null:
		return
	var key := "walk" if moving else "idle"
	var wanted := str(model.animation_clips.get(key, ""))
	if wanted.is_empty():
		return
	if _model_anim.current_animation != wanted and _model_anim.has_animation(wanted):
		_model_anim.play(wanted)
		_sync_lod_anim()


func _current_speed() -> float:
	# The brain's gait wins: CHASE, PATROL and RETURN are different states
	# and must read as different gaits. A body with no brain (or a state
	# that stands still) falls back to the template's authored pace.
	var base: float = 2.0
	if move_speed > 0.0:
		base = move_speed
	elif enemy_data and "move_speed" in enemy_data:
		base = float(enemy_data.move_speed)
	var profile: MovementProfile = _movement_profile()
	if profile == null:
		return base
	# Map enemy move_speed onto the profile's run band proportionally. An
	# exhausted animal still walks, just not at chase pace.
	var speed: float = base * (profile.run_speed / 7.5)
	if current_stamina <= 0.0:
		speed *= EXHAUSTED_SPEED_MULT
	return speed


## Resolve this enemy's movement profile from EnemyData.movement_profile_id
## (falls back to the standard humanoid profile; cached).
func _movement_profile() -> MovementProfile:
	if _movement_profile_cache != null:
		return _movement_profile_cache
	var profile_id: String = "movement_standard"
	if enemy_data != null:
		# 4.7.2: Resource.get(key, default) lost its default arg -- null-check
		# instead of passing "" as a second argument (parse error).
		var requested = enemy_data.get("movement_profile_id")
		if requested != null and not str(requested).is_empty():
			profile_id = str(requested)
	if DataService:
		_movement_profile_cache = DataService.get_movement_profile(profile_id)
	return _movement_profile_cache


func take_damage(amount: int, source = null, damage_type: String = "physical", is_crit: bool = false) -> int:
	# Killer-of-record FIRST: any valid in-tree combatant counts (duck-typed,
	# so the player body qualifies). The death chain below (die() ->
	# _on_died -> KillRewards.award_kill(self, _last_damager)) runs
	# synchronously inside health_component.die(), so this must be set
	# before the lethal branch or one-shot kills credit the PREVIOUS
	# attacker (or nobody). Found by the horde rewards test: a one-shot
	# slime kill paid the stale damager.
	if _is_valid_damager(source):
		_last_damager = source
	# Attribution is BROADER than combatancy: a source that identifies itself
	# (entity_id/player_id) but is not a body -- an environment effect, a
	# scripted killer, a stub in a script-mode receipt -- still dealt the blow,
	# and the instance clear's `cleared_by` names the hand that did it. Threat,
	# aggro and targeting keep the stricter gate above; this only records who
	# to attribute a death to, and a freed node is never credited.
	elif source != null and is_instance_valid(source) \
			and ("entity_id" in source or "player_id" in source):
		_last_damager = source
	# A corpse is out of play. The death chain has already run, so a blow that
	# lands on it removes nothing -- yet it used to walk the whole pipeline,
	# emit `damage_dealt` (the HUD drew a damage float over a dead body) and
	# answer with the request. Nothing happens, so nothing is reported.
	if is_dead or (health_component != null and health_component._is_dead):
		return 0
	# THE SERVICE SHIELD IS EVERY BODY'S DOOR. This override writes the health
	# component directly, so `Entity.take_damage`'s read never ran here: a room's
	# entry grace or a respawn shield was granted, `is_invincible` answered true,
	# and the hit still landed on an enemy body. One static read, the same one
	# the base door takes.
	if Entity.service_shield_blocks(self, source):
		return 0
	# A ROOM IS THE WHOLE OF THE FIGHT, and this override is the door a boss and
	# a room mob really take a hit at.
	if Entity.room_damage_blocks(self, source):
		return 0
	# GENERAL POWER SCALING: the world level law lands before armor (and
	# before shields below), at the terminal receiver. This is what makes a
	# level-5 attacker's hit on a level-50 bear genuinely smaller, even with
	# the same stats and gear. Instance-normalized fighters bypass it.
	amount = CombatMath.apply_level_power(amount, source, self)
	if amount <= 0:
		return 0
	# EnemyData armor/resist mitigation by school: physical hits face
	# armor, magical hits face resistance. Training dummy carries 25/40
	# specifically so players can SEE their mitigation on it. The shared
	# curve uses the attacker's level and both stat multipliers; min 1 so
	# chip damage always lands. Flat damage_reduction still stacks after
	# shields, preserving the old shield/flat order.
	var armor_value: float = 0.0
	if enemy_data != null and "armor" in enemy_data:
		armor_value = float(enemy_data.resistance) \
				if (damage_type == "magical" or damage_type == "magic") \
				else float(enemy_data.armor)
	# A physical hit also faces the enemy's equipped armor and shield. The
	# school ward from the same gear lands later in the canonical pipeline.
	if damage_type != "magical" and damage_type != "magic" \
			and inventory_component != null and inventory_component.has_method("get_equipment_armor"):
		armor_value += float(inventory_component.get_equipment_armor())
	var defense_multiplier: float = 1.0
	var armor_multiplier: float = 1.0
	var flat: float = 0.0
	if "stats" in self:
		defense_multiplier = float(stats.get("defense_multiplier", 1.0))
		armor_multiplier = float(stats.get("armor_multiplier", 1.0))
		flat = float(stats.get("damage_reduction", 0.0))
	var attacker_level: int = level
	if source != null and "level" in source:
		attacker_level = int(source.get("level"))
	var power_normalized: bool = CombatMath.is_power_normalized(self) \
			or CombatMath.is_power_normalized(source)
	var applied: int = CombatMath.calculate_mitigation(
		amount, armor_value, attacker_level, level,
		defense_multiplier, armor_multiplier, 0.0, power_normalized,
		CombatMath.school_resist_for(self, damage_type))
	# Status-effect payloads on the enemy body (this path pokes the health
	# component directly, so Entity.take_damage's reads never run): an active
	# shield pool soaks first, then a flat authored damage_reduction trims
	# what remains. Clamped so a stacked barrier can never reach immunity.
	if "status_effects" in self:
		var before_shields: int = applied
		for effect in status_effects:
			if applied <= 0:
				break
			if effect.has_method("absorb_damage"):
				applied = effect.absorb_damage(applied)
		# What the pools really ate. The HUD draws it as "Absorb N"; a blow a
		# pool swallowed ENTIRELY reports nothing else, so without this line that
		# hit drew no float at all (the defect round 115 named).
		_announce_absorb(before_shields - applied, source, damage_type)
		if applied <= 0:
			# A barrier took the whole blow: the body lost nothing, so no damage
			# is reported and no death runs -- but the blow WAS struck, so the
			# fight starts and the table records ZERO threat (round 93). The
			# landed path below applies the same component law to a hit that took
			# something; this branch returns before it.
			if aggro_component and _is_combatant_source(source):
				aggro_component.add_damage_threat(source, 0)
			return 0
	if flat > 0.0:
		# The school ward already landed in the first pass; this pass only
		# stacks the flat reduction after shields.
		applied = CombatMath.calculate_mitigation(
			applied, 0.0, attacker_level, level, 1.0, 1.0, flat, power_normalized, 0.0)
	# WHAT THE BODY ACTUALLY LOST is the answer (round 89). `amount` was already
	# rewritten by the world level law above and `applied` is what the mitigation
	# pipeline produced; neither is what the health bar lost. A 20-point request
	# against the dummy's armor lands 14, and a 20-point blow on a 3-HP body
	# removes 3 -- not 20. The base Entity answers `damage` and the player body
	# answers `dealt`, so every body now speaks one law: the number the health
	# lost. A caller that credits lifesteal, quest progress or a kill must not be
	# told 20 when 3 happened. Measured before the fix: the dummy applied 14 (the
	# float and the bar both said 14) and this function returned 20.
	var applied_to_health: int = 0
	if health_component:
		# No _is_dead poke here: health_component.die() owns the dead flag
		# and early-returns when it is already set -- setting it first used
		# to make the proper death flow a silent no-op.
		var hp_before: int = health_component.current_health
		health_component.current_health = maxi(0, health_component.current_health - applied)
		applied_to_health = hp_before - health_component.current_health
		# Mirror onto the base Entity field: CombatSystem damage checks,
		# HUD binds and a11y/probe reads all use current_health -- the
		# old unmirrored field reported a full-health enemy after every
		# hit (R37: the a11y world-bridge probe found it).
		current_health = health_component.current_health
		health_changed.emit(
			health_component.current_health,
			health_component.max_health,
			-applied)
		if health_component.current_health <= 0:
			# Proper death flow: die() sets the component's _is_dead/_killer,
			# creates the corpse, emits health_depleted (-> _on_died: loot,
			# kill rewards, unregister) and EventHub.entity_died. Poking
			# _is_dead directly (the old code) skipped all of that.
			# Mirror death onto the base Entity fields BEFORE die(): the
			# whole die chain runs synchronously and is_alive() -- used by
			# CombatSystem hitbox sweeps and kill-credit checks -- must tell
			# the truth inside it, not just after it returns. Entity.die's
			# own convention is set-then-emit; the mirror now matches.
			is_dead = true
			current_health = 0
			health_component.die(source)
	else:
		var hp_before: int = current_health
		current_health -= applied
		applied_to_health = hp_before - current_health
		health_changed.emit(current_health, max_health)
		if current_health <= 0:
			# Entity.die sets is_dead, clears status effects, emits died.
			die(source)

	# HUD feed: the Enemy path bypasses health_component.take_damage (it
	# pokes the component directly), so the combat event is emitted here.
	# Crit flag rides along for DamageNumbers/log/toast styling.
	damage_dealt.emit(source, self, applied, damage_type, is_crit)
	EventHub.damage_dealt.emit(source, self, applied, damage_type, is_crit)

	# Threat: damage on this enemy builds the attacker's position on the
	# threat table (drives in-combat target switching in EnemyAI).
	# Duck-typed: the player body (CharacterBody3D, not an Entity subclass)
	# is the live player, and its attacks must build threat and grudges.
	var is_combatant: bool = _is_combatant_source(source)
	if aggro_component and is_combatant:
		# The LOSS, not the ask: `applied_to_health` is what the bar gave up,
		# while `amount`/`applied` are the request and the pre-clamp hit. A
		# threat table that weighed the ask let a level-scaled blow pull aggro
		# the hit never earned (round 91).
		aggro_component.add_damage_threat(source, applied_to_health)

	# Grudge memory + engagement: let the AI remember and fight back.
	if _ai and is_combatant:
		_ai.on_damaged(source)

	# Reflect a fraction of the landed hit back to the attacker (skipped for
	# the reflected school itself, which breaks a two-barrier ping-pong).
	# Mirror of Entity._apply_damage_reflect.
	if damage_type != StatId.REFLECT_SCHOOL and applied > 0:
		_apply_damage_reflect(source, applied)

	# The health delta, never the request: a lethal blow reports the health it
	# removed and a dead body reports 0. `damage_dealt` above still carries
	# `applied` (the size of the hit, which is what the float should show).
	return applied_to_health

## Deal a fraction of `damage` back to `source`; silent no-op when the
## source is gone, is this same enemy, or carries no reflect surface.
func _apply_damage_reflect(source, damage: int) -> void:
	if source == null or source == self or damage <= 0 or not ("stats" in self):
		return
	var fraction: float = clampf(float(stats.get("damage_reflect", 0.0)), 0.0, StatId.MAX_DAMAGE_REFLECT)
	if fraction <= 0.0:
		return
	var back: int = int(float(damage) * fraction)
	if back <= 0 or not is_instance_valid(source):
		return
	if source.has_method("take_damage"):
		source.take_damage(back, self, StatId.REFLECT_SCHOOL)

## The threat/aggro gate: a combatant body, duck-typed so the player body
## (a CharacterBody3D, not an Entity subclass) qualifies. One owner: the landed
## threat path and the barrier-soaked path both ask this.
func _is_combatant_source(node) -> bool:
	return node is Entity or (node is Node and "entity_id" in node)


## A valid damager: live in-tree Node with a combatant id. Deliberately
## duck-typed so the player body (not an Entity subclass) qualifies.
func _is_valid_damager(node) -> bool:
	if node == null or not (node is Node):
		return false
	if not is_instance_valid(node) or not node.is_inside_tree():
		return false
	return "entity_id" in node or "player_id" in node

## Attach an EnemyAI brain and hook engagement callbacks.
## Training dummies refuse a brain: they never aggro, chase, or retaliate
## no matter which spawn pipeline attaches one (scene, SpawnService,
## horde waves, respawn cycle). Central gate keeps all five sites honest.
func attach_ai(ai) -> void:
	if is_training_dummy():
		return
	_ai = ai
	add_child(ai)


## True when the template marks this entity as a training dummy:
## take_damage is welcome, but no retaliation, no threat, no loot,
## no XP/gold. Duck-typed field check so test doubles stay safe.
func is_training_dummy() -> bool:
	return enemy_data != null and "is_dummy" in enemy_data \
			and bool(enemy_data.is_dummy)


func _on_died() -> void:
	GameLog.info("Enemy died: %s" % display_name)
	# Dummies pay nothing: no loot roll, no kill rewards. Death still
	# runs the normal unregister/free chain so respawn cycles rebuild them.
	if not is_training_dummy():
		_roll_and_drop_loot()
		# XP/kill-reward hook: pays the killer (or top threat holder) via
		# the duck-typed progression surface and broadcasts kill_rewarded.
		KillRewards.award_kill(self, _last_damager)
	# Unify with base Entity death semantics so combat systems
	# (CombatSystem death hooks, threat cleanup) see one signal.
	# The killer travels WITH the signal: `died` declares `died(killer)` and
	# emitting null made every listener that wanted the hand (the instance
	# clear's `cleared_by` is one) reach for a private instead. Every existing
	# listener ignores the argument, so this is additive truth, not a shape
	# change. The authoritative id-level record is still `entity_died`.
	died.emit(_last_damager)
	despawned_from_world()
	queue_free()

## Called before queue_free: allow services to clean up references.
func despawned_from_world() -> void:
	var ml = Engine.get_main_loop()
	if ml == null or not ml is SceneTree:
		return
	var es = (ml as SceneTree).root.get_node_or_null("EntityService")
	if es and entity_id != "" and es.has_method("unregister_entity"):
		es.unregister_entity(self)


func _roll_and_drop_loot() -> void:
	# The roll itself lives in one place (`core/combat/loot_drop.gd`) because a
	# boss spawned by SpawnService is a base Entity with no Enemy drop path --
	# it calls the same helper from its own death, and this is the only
	# implementation of "a template's deposit lands on the ground".
	var LootDrop = preload("res://core/combat/loot_drop.gd")
	LootDrop.roll_and_drop(self, _loot_credit_player_id())


## Loot-credit resolution: same order as the XP/kill-reward hook (direct
## killer first, then threat-table owner) so party loot rules apply to
## exactly the player the kill was credited to.
func _loot_credit_player_id() -> String:
	if _last_damager != null and is_instance_valid(_last_damager) \
			and "entity_id" in _last_damager and not ("loot_table_id" in _last_damager):
		return str(_last_damager.entity_id)
	if "aggro_component" in self and aggro_component != null \
			and aggro_component.has_method("get_highest_threat_target"):
		var owner = aggro_component.get_highest_threat_target()
		if owner != null and is_instance_valid(owner) and "entity_id" in owner \
				and not ("loot_table_id" in owner):
			return str(owner.entity_id)
	return ""

## --- ROUND 12: SPECIES-SHAPED PROCEDURAL BODIES ---------------------------
## The template's ModelData (.glb) is still the one visual when a record
## resolves; this is the PLACEHOLDER path for a body with no mountable model
## (empty or missing model_id, or a model that fails to load). Before this
## every such body drew one generic silhouette. A template now picks a species
## profile from its id (animation_set only as fallback), builds a body of
## named primitive parts (snout, beak, wings, claws, crystals, ...) in a
## per-species palette, and takes a deterministic idle pose from its own id.
## The parts are authored facing +Z (the entity's visual forward), feet at
## y = 0, normalised around 1 m so _body_scale() places them like a model.
##
## Every part name is unique under its parent; the mesh count is bounded
## (<= 20 parts per profile) and the build is deterministic: the same
## template id always yields the same names, transforms and colours.

const SPECIES_PROFILES: Array[String] = [
	"hound", "strider", "flyer", "crustacean", "elemental",
	"humanoid", "colossus", "blob", "construct",
]

## Template-id keyword rules, in priority order. The id is the authored
## identity; animation_set only answers a template whose id names no shape.
const SPECIES_ID_RULES: Array = [
	["flyer", ["moth", "owl", "gull", "pecker", "wisp", "wing", "bird"]],
	["crustacean", ["crab", "spider", "scorpion", "crust", "arachnid"]],
	["blob", ["slime", "polyp", "ooze", "gel"]],
	["elemental", ["void", "tidebound", "elemental", "crystal", "trench"]],
	["construct", ["construct", "clockwork", "saint", "vault_warden", "dummy", "golem", "statue"]],
	["colossus", ["troll", "rootmaw", "matriarch", "brute", "titan"]],
	["humanoid", ["bandit", "human", "wretch", "diver", "custodian", "herald", "warden", "acolyte"]],
	["hound", ["wolf", "hound", "boar", "lizard", "thornhide", "stalker", "tusker", "lynx"]],
	["strider", ["hopper", "runner", "strider", "walker"]],
]

const SPECIES_ANIM_FALLBACK: Dictionary = {
	"wolf": "hound",
	"humanoid": "humanoid",
	"troll": "colossus",
	"slime": "blob",
	"void": "elemental",
}

## Per-species palette: primary hide/stone, secondary underside/armour,
## accent trim, eye glow colour, glow energy.
const PROFILE_PALETTES: Dictionary = {
	"hound": {
		"primary": Color(0.80, 0.70, 0.50), "secondary": Color(0.48, 0.38, 0.26),
		"accent": Color(0.90, 0.60, 0.22), "eye": Color(1.0, 0.72, 0.25), "glow": 2.2,
	},
	"strider": {
		"primary": Color(0.78, 0.60, 0.32), "secondary": Color(0.34, 0.46, 0.44),
		"accent": Color(0.22, 0.68, 0.66), "eye": Color(0.55, 1.0, 0.92), "glow": 1.8,
	},
	"flyer": {
		"primary": Color(0.90, 0.90, 0.86), "secondary": Color(0.44, 0.50, 0.56),
		"accent": Color(0.82, 0.58, 0.20), "eye": Color(1.0, 0.80, 0.30), "glow": 1.6,
	},
	"crustacean": {
		"primary": Color(0.58, 0.26, 0.16), "secondary": Color(0.30, 0.52, 0.44),
		"accent": Color(0.86, 0.48, 0.22), "eye": Color(1.0, 0.45, 0.25), "glow": 1.4,
	},
	"elemental": {
		"primary": Color(0.22, 0.20, 0.44), "secondary": Color(0.36, 0.26, 0.56),
		"accent": Color(0.42, 0.86, 1.0), "eye": Color(0.55, 0.95, 1.0), "glow": 3.0,
	},
	"humanoid": {
		"primary": Color(0.40, 0.32, 0.26), "secondary": Color(0.52, 0.55, 0.60),
		"accent": Color(0.62, 0.20, 0.18), "eye": Color(1.0, 0.86, 0.55), "glow": 0.8,
	},
	"colossus": {
		"primary": Color(0.36, 0.42, 0.24), "secondary": Color(0.26, 0.28, 0.20),
		"accent": Color(0.58, 0.64, 0.34), "eye": Color(0.85, 1.0, 0.45), "glow": 1.5,
	},
	"blob": {
		"primary": Color(0.30, 0.58, 0.36), "secondary": Color(0.20, 0.42, 0.30),
		"accent": Color(0.68, 0.92, 0.48), "eye": Color(0.85, 1.0, 0.50), "glow": 1.6,
	},
	"construct": {
		"primary": Color(0.58, 0.58, 0.55), "secondary": Color(0.36, 0.36, 0.34),
		"accent": Color(0.74, 0.56, 0.26), "eye": Color(1.0, 0.72, 0.25), "glow": 1.2,
	},
}

## Runtime sway: only these parts move in _tick_procedural_idle.
const SPECIES_SWAY_PARTS: Array[String] = [
	"Head", "Tail", "WingL", "WingR", "SpireA", "SpireB", "PseudopodA", "PseudopodB",
]

var _procedural_body: Node3D = null
var _procedural_profile: String = ""
var _procedural_phase: float = 0.0
var _procedural_time: float = 0.0
var _procedural_sway: Dictionary = {}


## Pick the species profile for a template. Accepts an EnemyData record (or
## any object exposing id/animation_set through `in`), never null-safe fail.
static func species_profile_for(enemy_data) -> String:
	var eid: String = ""
	var anim: String = ""
	if enemy_data != null:
		if "id" in enemy_data and enemy_data.id != null:
			eid = str(enemy_data.id).to_lower()
		if "animation_set" in enemy_data and enemy_data.animation_set != null:
			anim = str(enemy_data.animation_set).to_lower()
	for rule in SPECIES_ID_RULES:
		for keyword in rule[1]:
			if eid.find(str(keyword)) >= 0:
				return str(rule[0])
	if SPECIES_ANIM_FALLBACK.has(anim):
		return str(SPECIES_ANIM_FALLBACK[anim])
	return "construct"


## Deterministic checksum of a template id (no engine hash: stable across
## runs and platforms, used for palette tone and idle pose only).
static func id_checksum(seed_id: String) -> int:
	var total: int = 0
	var weight: int = 1
	for i in range(seed_id.length()):
		total = (total + weight * (seed_id.unicode_at(i) % 97)) % 1000003
		weight = (weight * 31) % 997
	return total


## The palette for a profile, toned by the template id so two creatures of one
## species read as relatives, not clones. Copies are returned: callers may
## edit freely without touching PROFILE_PALETTES.
static func species_palette(profile: String, seed_id: String = "") -> Dictionary:
	var p: String = profile if PROFILE_PALETTES.has(profile) else "construct"
	var base: Dictionary = PROFILE_PALETTES[p]
	var shift: float = 0.0
	if seed_id != "":
		shift = (float(id_checksum(seed_id) % 9) - 4.0) * 0.012
	var out: Dictionary = {"profile": p}
	for key in ["primary", "secondary"]:
		var c: Color = base[key]
		out[key] = Color(clampf(c.r + shift, 0.0, 1.0), clampf(c.g + shift, 0.0, 1.0), clampf(c.b + shift, 0.0, 1.0), 1.0)
	out["accent"] = base["accent"]
	out["eye"] = base["eye"]
	out["glow"] = float(base["glow"])
	return out


static func _species_phase(seed_id: String) -> float:
	return float(id_checksum(seed_id) % 628) * 0.01


static func _species_material(color: Color, glow: float = 0.0, roughness: float = 0.72, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	return mat


static func _species_mesh(kind: String, size: Vector3) -> PrimitiveMesh:
	match kind:
		"sphere":
			var sm := SphereMesh.new()
			sm.radius = maxf(size.x, 0.01) * 0.5
			sm.height = maxf(size.y, 0.02)
			sm.radial_segments = 12
			sm.rings = 6
			return sm
		"capsule":
			var cm := CapsuleMesh.new()
			cm.radius = maxf(size.x, 0.01) * 0.5
			cm.height = maxf(size.y, cm.radius * 2.0 + 0.02)
			cm.radial_segments = 10
			cm.rings = 4
			return cm
		"cylinder":
			var cy := CylinderMesh.new()
			cy.top_radius = maxf(size.x, 0.01) * 0.5
			cy.bottom_radius = maxf(size.z, 0.01) * 0.5
			cy.height = maxf(size.y, 0.02)
			cy.radial_segments = 10
			return cy
		"prism":
			var pm := PrismMesh.new()
			pm.size = Vector3(maxf(size.x, 0.01), maxf(size.y, 0.01), maxf(size.z, 0.01))
			return pm
		"torus":
			var tm := TorusMesh.new()
			tm.inner_radius = maxf(size.x, 0.01)
			tm.outer_radius = maxf(size.y, 0.02)
			tm.rings = 12
			tm.ring_segments = 6
			return tm
	var bm := BoxMesh.new()
	bm.size = Vector3(maxf(size.x, 0.01), maxf(size.y, 0.01), maxf(size.z, 0.01))
	return bm


## One named part. A repeated base name gets a counted suffix, so sibling
## names are unique under every parent by construction.
static func _species_part(parent: Node3D, part_name: String, kind: String, size: Vector3, pos: Vector3, rot: Vector3, color: Color, glow: float = 0.0, roughness: float = 0.72, metallic: float = 0.0) -> MeshInstance3D:
	var unique_name: String = part_name
	var suffix: int = 1
	while parent.has_node(NodePath(unique_name)):
		suffix += 1
		unique_name = "%s%d" % [part_name, suffix]
	var mi := MeshInstance3D.new()
	mi.name = unique_name
	mi.mesh = _species_mesh(kind, size)
	mi.position = pos
	mi.rotation = rot
	mi.material_override = _species_material(color, glow, roughness, metallic)
	parent.add_child(mi)
	return mi


## Build a species body for a profile and palette. Pure + deterministic: the
## returned Node3D ("ProceduralBody", meta profile + seed_id) carries named
## MeshInstance3D parts (forward +Z, feet on y = 0, ~1-2.2 m tall) with the
## idle pose already applied. Never null.
static func build_species_body(profile: String, palette: Dictionary, seed_id: String = "") -> Node3D:
	var body := Node3D.new()
	body.name = "ProceduralBody"
	var p: String = profile if SPECIES_PROFILES.has(profile) else "construct"
	body.set_meta("profile", p)
	body.set_meta("seed_id", seed_id)
	var primary: Color = palette.get("primary", Color(0.6, 0.6, 0.6))
	var secondary: Color = palette.get("secondary", Color(0.4, 0.4, 0.4))
	var accent: Color = palette.get("accent", Color(0.8, 0.6, 0.3))
	var eye: Color = palette.get("eye", Color(1.0, 0.8, 0.3))
	var glow: float = float(palette.get("glow", 1.5))
	match p:
		"hound": _species_hound(body, primary, secondary, accent, eye, glow)
		"strider": _species_strider(body, primary, secondary, accent, eye, glow)
		"flyer": _species_flyer(body, primary, secondary, accent, eye, glow)
		"crustacean": _species_crustacean(body, primary, secondary, accent, eye, glow)
		"elemental": _species_elemental(body, primary, secondary, accent, eye, glow)
		"humanoid": _species_humanoid(body, primary, secondary, accent, eye, glow)
		"colossus": _species_colossus(body, primary, secondary, accent, eye, glow)
		"blob": _species_blob(body, primary, secondary, accent, eye, glow)
		_: _species_construct(body, primary, secondary, accent, eye, glow)
	apply_idle_pose(body, p, seed_id)
	return body


static func _species_hound(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Torso", "capsule", Vector3(0.40, 0.86, 0.40), Vector3(0.0, 0.56, 0.02), Vector3(1.45, 0.0, 0.0), primary)
	_species_part(body, "Chest", "box", Vector3(0.44, 0.46, 0.42), Vector3(0.0, 0.60, 0.28), Vector3.ZERO, primary)
	_species_part(body, "Neck", "capsule", Vector3(0.22, 0.36, 0.22), Vector3(0.0, 0.74, 0.46), Vector3(0.5, 0.0, 0.0), secondary)
	_species_part(body, "Head", "box", Vector3(0.30, 0.28, 0.32), Vector3(0.0, 0.88, 0.62), Vector3.ZERO, primary)
	_species_part(body, "Snout", "box", Vector3(0.16, 0.13, 0.26), Vector3(0.0, 0.83, 0.86), Vector3.ZERO, secondary)
	_species_part(body, "Nose", "sphere", Vector3(0.09, 0.09, 0.09), Vector3(0.0, 0.84, 1.00), Vector3.ZERO, accent)
	_species_part(body, "EarL", "prism", Vector3(0.10, 0.18, 0.07), Vector3(0.10, 1.06, 0.60), Vector3(0.0, 0.0, -0.18), secondary)
	_species_part(body, "EarR", "prism", Vector3(0.10, 0.18, 0.07), Vector3(-0.10, 1.06, 0.60), Vector3(0.0, 0.0, 0.18), secondary)
	_species_part(body, "EyeL", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(0.11, 0.92, 0.75), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(-0.11, 0.92, 0.75), Vector3.ZERO, eye, glow)
	_species_part(body, "Collar", "cylinder", Vector3(0.30, 0.07, 0.32), Vector3(0.0, 0.70, 0.50), Vector3(0.5, 0.0, 0.0), accent)
	_species_part(body, "Tail", "capsule", Vector3(0.10, 0.54, 0.10), Vector3(0.0, 0.66, -0.48), Vector3(-0.9, 0.0, 0.0), primary)
	_species_part(body, "LegFL", "capsule", Vector3(0.11, 0.46, 0.11), Vector3(0.15, 0.23, 0.30), Vector3.ZERO, primary)
	_species_part(body, "LegFR", "capsule", Vector3(0.11, 0.46, 0.11), Vector3(-0.15, 0.23, 0.30), Vector3.ZERO, primary)
	_species_part(body, "LegBL", "capsule", Vector3(0.11, 0.46, 0.11), Vector3(0.16, 0.23, -0.26), Vector3.ZERO, primary)
	_species_part(body, "LegBR", "capsule", Vector3(0.11, 0.46, 0.11), Vector3(-0.16, 0.23, -0.26), Vector3.ZERO, primary)
	_species_part(body, "PawFL", "box", Vector3(0.13, 0.06, 0.18), Vector3(0.15, 0.03, 0.34), Vector3.ZERO, secondary)
	_species_part(body, "PawFR", "box", Vector3(0.13, 0.06, 0.18), Vector3(-0.15, 0.03, 0.34), Vector3.ZERO, secondary)
	_species_part(body, "PawBL", "box", Vector3(0.13, 0.06, 0.18), Vector3(0.16, 0.03, -0.22), Vector3.ZERO, secondary)
	_species_part(body, "PawBR", "box", Vector3(0.13, 0.06, 0.18), Vector3(-0.16, 0.03, -0.22), Vector3.ZERO, secondary)


static func _species_strider(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Hip", "sphere", Vector3(0.34, 0.30, 0.34), Vector3(0.0, 0.78, -0.06), Vector3.ZERO, secondary)
	_species_part(body, "Torso", "capsule", Vector3(0.30, 0.60, 0.30), Vector3(0.0, 0.98, 0.06), Vector3(-0.35, 0.0, 0.0), primary)
	_species_part(body, "Neck", "capsule", Vector3(0.14, 0.36, 0.14), Vector3(0.0, 1.24, 0.22), Vector3(0.35, 0.0, 0.0), primary)
	_species_part(body, "Head", "sphere", Vector3(0.24, 0.22, 0.26), Vector3(0.0, 1.40, 0.32), Vector3.ZERO, primary)
	_species_part(body, "Beak", "prism", Vector3(0.12, 0.30, 0.12), Vector3(0.0, 1.38, 0.54), Vector3(PI * 0.5, 0.0, 0.0), accent)
	_species_part(body, "Crest", "prism", Vector3(0.06, 0.22, 0.16), Vector3(0.0, 1.56, 0.24), Vector3(-0.3, 0.0, 0.0), accent)
	_species_part(body, "EyeL", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(0.10, 1.44, 0.40), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(-0.10, 1.44, 0.40), Vector3.ZERO, eye, glow)
	_species_part(body, "Tail", "capsule", Vector3(0.12, 0.56, 0.12), Vector3(0.0, 0.82, -0.42), Vector3(-1.0, 0.0, 0.0), secondary)
	_species_part(body, "ArmL", "capsule", Vector3(0.07, 0.32, 0.07), Vector3(0.18, 1.02, 0.22), Vector3(-0.6, 0.0, 0.0), secondary)
	_species_part(body, "ArmR", "capsule", Vector3(0.07, 0.32, 0.07), Vector3(-0.18, 1.02, 0.22), Vector3(-0.6, 0.0, 0.0), secondary)
	_species_part(body, "LegL", "capsule", Vector3(0.10, 0.64, 0.10), Vector3(0.12, 0.38, -0.02), Vector3(0.15, 0.0, 0.0), primary)
	_species_part(body, "LegR", "capsule", Vector3(0.10, 0.64, 0.10), Vector3(-0.12, 0.38, -0.02), Vector3(0.15, 0.0, 0.0), primary)
	_species_part(body, "ShinL", "capsule", Vector3(0.07, 0.32, 0.07), Vector3(0.12, 0.15, 0.06), Vector3(-0.4, 0.0, 0.0), secondary)
	_species_part(body, "ShinR", "capsule", Vector3(0.07, 0.32, 0.07), Vector3(-0.12, 0.15, 0.06), Vector3(-0.4, 0.0, 0.0), secondary)
	_species_part(body, "FootL", "box", Vector3(0.14, 0.05, 0.28), Vector3(0.12, 0.03, 0.14), Vector3.ZERO, accent)
	_species_part(body, "FootR", "box", Vector3(0.14, 0.05, 0.28), Vector3(-0.12, 0.03, 0.14), Vector3.ZERO, accent)


static func _species_flyer(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Torso", "sphere", Vector3(0.34, 0.42, 0.50), Vector3(0.0, 0.52, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Chest", "sphere", Vector3(0.30, 0.26, 0.32), Vector3(0.0, 0.44, 0.16), Vector3.ZERO, secondary)
	_species_part(body, "Head", "sphere", Vector3(0.24, 0.24, 0.24), Vector3(0.0, 0.78, 0.16), Vector3.ZERO, primary)
	_species_part(body, "Beak", "prism", Vector3(0.10, 0.22, 0.10), Vector3(0.0, 0.76, 0.34), Vector3(PI * 0.5, 0.0, 0.0), accent)
	_species_part(body, "Crest", "prism", Vector3(0.06, 0.16, 0.12), Vector3(0.0, 0.92, 0.10), Vector3(-0.25, 0.0, 0.0), accent)
	_species_part(body, "EyeL", "sphere", Vector3(0.05, 0.05, 0.05), Vector3(0.10, 0.82, 0.26), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.05, 0.05, 0.05), Vector3(-0.10, 0.82, 0.26), Vector3.ZERO, eye, glow)
	_species_part(body, "WingL", "box", Vector3(0.52, 0.05, 0.34), Vector3(0.42, 0.60, -0.04), Vector3(0.0, -0.2, 0.35), secondary)
	_species_part(body, "WingR", "box", Vector3(0.52, 0.05, 0.34), Vector3(-0.42, 0.60, -0.04), Vector3(0.0, 0.2, -0.35), secondary)
	_species_part(body, "WingTipL", "prism", Vector3(0.34, 0.04, 0.22), Vector3(0.82, 0.72, -0.10), Vector3(0.0, -0.2, 0.55), primary)
	_species_part(body, "WingTipR", "prism", Vector3(0.34, 0.04, 0.22), Vector3(-0.82, 0.72, -0.10), Vector3(0.0, 0.2, -0.55), primary)
	_species_part(body, "Tail", "prism", Vector3(0.26, 0.06, 0.28), Vector3(0.0, 0.46, -0.34), Vector3(0.2, 0.0, 0.0), secondary)
	_species_part(body, "TalonL", "capsule", Vector3(0.06, 0.24, 0.06), Vector3(0.10, 0.20, 0.06), Vector3.ZERO, accent)
	_species_part(body, "TalonR", "capsule", Vector3(0.06, 0.24, 0.06), Vector3(-0.10, 0.20, 0.06), Vector3.ZERO, accent)
	_species_part(body, "FootL", "box", Vector3(0.10, 0.04, 0.16), Vector3(0.10, 0.03, 0.10), Vector3.ZERO, accent)
	_species_part(body, "FootR", "box", Vector3(0.10, 0.04, 0.16), Vector3(-0.10, 0.03, 0.10), Vector3.ZERO, accent)


static func _species_crustacean(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Carapace", "sphere", Vector3(0.62, 0.36, 0.54), Vector3(0.0, 0.40, 0.0), Vector3.ZERO, primary)
	_species_part(body, "ShellPlate", "sphere", Vector3(0.48, 0.26, 0.40), Vector3(0.0, 0.50, 0.04), Vector3.ZERO, secondary)
	_species_part(body, "Head", "box", Vector3(0.26, 0.18, 0.20), Vector3(0.0, 0.44, 0.30), Vector3.ZERO, primary)
	_species_part(body, "StalkL", "capsule", Vector3(0.04, 0.18, 0.04), Vector3(0.10, 0.60, 0.34), Vector3.ZERO, secondary)
	_species_part(body, "StalkR", "capsule", Vector3(0.04, 0.18, 0.04), Vector3(-0.10, 0.60, 0.34), Vector3.ZERO, secondary)
	_species_part(body, "EyeL", "sphere", Vector3(0.07, 0.07, 0.07), Vector3(0.10, 0.71, 0.36), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.07, 0.07, 0.07), Vector3(-0.10, 0.71, 0.36), Vector3.ZERO, eye, glow)
	_species_part(body, "ArmL", "capsule", Vector3(0.09, 0.34, 0.09), Vector3(0.34, 0.36, 0.24), Vector3(0.4, 0.0, -0.9), secondary)
	_species_part(body, "ArmR", "capsule", Vector3(0.09, 0.34, 0.09), Vector3(-0.34, 0.36, 0.24), Vector3(0.4, 0.0, 0.9), secondary)
	_species_part(body, "ClawL", "sphere", Vector3(0.28, 0.22, 0.30), Vector3(0.44, 0.36, 0.34), Vector3.ZERO, accent)
	_species_part(body, "ClawR", "sphere", Vector3(0.28, 0.22, 0.30), Vector3(-0.44, 0.36, 0.34), Vector3.ZERO, accent)
	_species_part(body, "PincerL", "prism", Vector3(0.14, 0.26, 0.10), Vector3(0.62, 0.40, 0.42), Vector3(0.0, 0.0, -0.5), accent)
	_species_part(body, "PincerR", "prism", Vector3(0.14, 0.26, 0.10), Vector3(-0.62, 0.40, 0.42), Vector3(0.0, 0.0, 0.5), accent)
	_species_part(body, "TailPlate", "prism", Vector3(0.24, 0.14, 0.22), Vector3(0.0, 0.32, -0.34), Vector3(0.3, 0.0, 0.0), secondary)
	_species_part(body, "LegL1", "capsule", Vector3(0.08, 0.42, 0.08), Vector3(0.36, 0.18, 0.08), Vector3(0.0, 0.0, -0.9), secondary)
	_species_part(body, "LegL2", "capsule", Vector3(0.08, 0.42, 0.08), Vector3(0.38, 0.18, -0.08), Vector3(0.0, 0.0, -1.0), secondary)
	_species_part(body, "LegL3", "capsule", Vector3(0.08, 0.40, 0.08), Vector3(0.34, 0.18, -0.24), Vector3(0.0, 0.0, -0.85), secondary)
	_species_part(body, "LegR1", "capsule", Vector3(0.08, 0.42, 0.08), Vector3(-0.36, 0.18, 0.08), Vector3(0.0, 0.0, 0.9), secondary)
	_species_part(body, "LegR2", "capsule", Vector3(0.08, 0.42, 0.08), Vector3(-0.38, 0.18, -0.08), Vector3(0.0, 0.0, 1.0), secondary)
	_species_part(body, "LegR3", "capsule", Vector3(0.08, 0.40, 0.08), Vector3(-0.34, 0.18, -0.24), Vector3(0.0, 0.0, 0.85), secondary)


static func _species_elemental(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Base", "cylinder", Vector3(0.56, 0.12, 0.68), Vector3(0.0, 0.06, 0.0), Vector3.ZERO, secondary)
	_species_part(body, "Torso", "prism", Vector3(0.52, 1.00, 0.34), Vector3(0.0, 0.74, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Core", "sphere", Vector3(0.24, 0.24, 0.24), Vector3(0.0, 0.86, 0.14), Vector3.ZERO, accent, glow)
	_species_part(body, "Head", "prism", Vector3(0.26, 0.36, 0.24), Vector3(0.0, 1.46, 0.02), Vector3.ZERO, primary)
	_species_part(body, "Visor", "box", Vector3(0.20, 0.06, 0.06), Vector3(0.0, 1.50, 0.14), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeL", "sphere", Vector3(0.045, 0.045, 0.045), Vector3(0.08, 1.52, 0.14), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.045, 0.045, 0.045), Vector3(-0.08, 1.52, 0.14), Vector3.ZERO, eye, glow)
	_species_part(body, "SpireA", "prism", Vector3(0.16, 0.62, 0.16), Vector3(0.26, 1.12, -0.06), Vector3(0.0, 0.0, -0.35), accent, glow * 0.35)
	_species_part(body, "SpireB", "prism", Vector3(0.14, 0.52, 0.14), Vector3(-0.28, 1.06, -0.02), Vector3(0.0, 0.0, 0.42), accent, 0.6)
	_species_part(body, "SpireC", "prism", Vector3(0.10, 0.34, 0.10), Vector3(0.10, 1.56, -0.22), Vector3(-0.5, 0.0, -0.25), accent)
	_species_part(body, "SpireD", "prism", Vector3(0.10, 0.30, 0.10), Vector3(-0.12, 1.54, -0.24), Vector3(-0.5, 0.0, 0.3), secondary)
	_species_part(body, "ArmL", "prism", Vector3(0.16, 0.72, 0.16), Vector3(0.40, 0.90, 0.06), Vector3(0.0, 0.0, -0.18), primary)
	_species_part(body, "ArmR", "prism", Vector3(0.16, 0.72, 0.16), Vector3(-0.40, 0.90, 0.06), Vector3(0.0, 0.0, 0.18), primary)
	_species_part(body, "ShardL", "prism", Vector3(0.10, 0.28, 0.10), Vector3(0.52, 0.52, 0.10), Vector3(0.0, 0.0, -0.5), accent, 0.6)
	_species_part(body, "ShardR", "prism", Vector3(0.10, 0.28, 0.10), Vector3(-0.52, 0.52, 0.10), Vector3(0.0, 0.0, 0.5), secondary)


static func _species_humanoid(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Torso", "box", Vector3(0.44, 0.54, 0.26), Vector3(0.0, 1.15, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Hips", "box", Vector3(0.36, 0.18, 0.24), Vector3(0.0, 0.86, 0.0), Vector3.ZERO, secondary)
	_species_part(body, "Belt", "box", Vector3(0.40, 0.07, 0.27), Vector3(0.0, 0.94, 0.0), Vector3.ZERO, accent)
	_species_part(body, "Head", "sphere", Vector3(0.26, 0.30, 0.26), Vector3(0.0, 1.58, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Hood", "prism", Vector3(0.32, 0.26, 0.30), Vector3(0.0, 1.68, -0.04), Vector3(-0.15, 0.0, 0.0), secondary)
	_species_part(body, "EyeL", "sphere", Vector3(0.045, 0.045, 0.045), Vector3(0.07, 1.60, 0.125), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.045, 0.045, 0.045), Vector3(-0.07, 1.60, 0.125), Vector3.ZERO, eye, glow)
	_species_part(body, "ShoulderL", "sphere", Vector3(0.20, 0.16, 0.20), Vector3(0.27, 1.36, 0.0), Vector3.ZERO, accent)
	_species_part(body, "ShoulderR", "sphere", Vector3(0.20, 0.16, 0.20), Vector3(-0.27, 1.36, 0.0), Vector3.ZERO, accent)
	_species_part(body, "ArmL", "capsule", Vector3(0.10, 0.52, 0.10), Vector3(0.29, 1.08, 0.02), Vector3(0.0, 0.0, -0.10), primary)
	_species_part(body, "ArmR", "capsule", Vector3(0.10, 0.52, 0.10), Vector3(-0.29, 1.08, 0.02), Vector3(0.0, 0.0, 0.10), primary)
	_species_part(body, "ForearmL", "capsule", Vector3(0.08, 0.40, 0.08), Vector3(0.31, 0.72, 0.08), Vector3(-0.35, 0.0, 0.0), secondary)
	_species_part(body, "ForearmR", "capsule", Vector3(0.08, 0.40, 0.08), Vector3(-0.31, 0.72, 0.08), Vector3(-0.35, 0.0, 0.0), secondary)
	_species_part(body, "LegL", "capsule", Vector3(0.13, 0.76, 0.13), Vector3(0.12, 0.42, 0.0), Vector3.ZERO, primary)
	_species_part(body, "LegR", "capsule", Vector3(0.13, 0.76, 0.13), Vector3(-0.12, 0.42, 0.0), Vector3.ZERO, primary)
	_species_part(body, "FootL", "box", Vector3(0.13, 0.08, 0.26), Vector3(0.12, 0.04, 0.05), Vector3.ZERO, secondary)
	_species_part(body, "FootR", "box", Vector3(0.13, 0.08, 0.26), Vector3(-0.12, 0.04, 0.05), Vector3.ZERO, secondary)


static func _species_colossus(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Torso", "box", Vector3(0.86, 0.84, 0.52), Vector3(0.0, 1.34, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Chest", "sphere", Vector3(0.72, 0.52, 0.50), Vector3(0.0, 1.52, 0.14), Vector3.ZERO, secondary)
	_species_part(body, "Belly", "sphere", Vector3(0.62, 0.46, 0.48), Vector3(0.0, 1.06, 0.12), Vector3.ZERO, secondary)
	_species_part(body, "Head", "sphere", Vector3(0.36, 0.34, 0.36), Vector3(0.0, 1.98, 0.08), Vector3.ZERO, primary)
	_species_part(body, "Jaw", "box", Vector3(0.26, 0.14, 0.20), Vector3(0.0, 1.86, 0.24), Vector3.ZERO, primary)
	_species_part(body, "TuskL", "prism", Vector3(0.05, 0.16, 0.05), Vector3(0.10, 1.90, 0.32), Vector3(-0.3, 0.0, 0.0), accent)
	_species_part(body, "TuskR", "prism", Vector3(0.05, 0.16, 0.05), Vector3(-0.10, 1.90, 0.32), Vector3(-0.3, 0.0, 0.0), accent)
	_species_part(body, "EyeL", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(0.11, 2.03, 0.22), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.055, 0.055, 0.055), Vector3(-0.11, 2.03, 0.22), Vector3.ZERO, eye, glow)
	_species_part(body, "ShoulderL", "sphere", Vector3(0.36, 0.30, 0.36), Vector3(0.56, 1.68, 0.0), Vector3.ZERO, primary)
	_species_part(body, "ShoulderR", "sphere", Vector3(0.36, 0.30, 0.36), Vector3(-0.56, 1.68, 0.0), Vector3.ZERO, primary)
	_species_part(body, "ArmL", "capsule", Vector3(0.22, 0.96, 0.22), Vector3(0.64, 1.16, 0.04), Vector3(0.0, 0.0, -0.14), primary)
	_species_part(body, "ArmR", "capsule", Vector3(0.22, 0.96, 0.22), Vector3(-0.64, 1.16, 0.04), Vector3(0.0, 0.0, 0.14), primary)
	_species_part(body, "FistL", "sphere", Vector3(0.30, 0.28, 0.30), Vector3(0.66, 0.58, 0.10), Vector3.ZERO, secondary)
	_species_part(body, "FistR", "sphere", Vector3(0.30, 0.28, 0.30), Vector3(-0.66, 0.58, 0.10), Vector3.ZERO, secondary)
	_species_part(body, "LegL", "capsule", Vector3(0.24, 0.72, 0.24), Vector3(0.24, 0.40, 0.0), Vector3.ZERO, primary)
	_species_part(body, "LegR", "capsule", Vector3(0.24, 0.72, 0.24), Vector3(-0.24, 0.40, 0.0), Vector3.ZERO, primary)
	_species_part(body, "FootL", "box", Vector3(0.28, 0.12, 0.46), Vector3(0.24, 0.06, 0.08), Vector3.ZERO, secondary)
	_species_part(body, "FootR", "box", Vector3(0.28, 0.12, 0.46), Vector3(-0.24, 0.06, 0.08), Vector3.ZERO, secondary)
	_species_part(body, "BackSpines", "prism", Vector3(0.26, 0.44, 0.18), Vector3(0.0, 1.92, -0.24), Vector3(-0.5, 0.0, 0.0), accent)


static func _species_blob(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Body", "sphere", Vector3(0.80, 0.62, 0.78), Vector3(0.0, 0.34, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Membrane", "sphere", Vector3(0.68, 0.46, 0.62), Vector3(0.0, 0.40, -0.04), Vector3.ZERO, secondary)
	_species_part(body, "Core", "sphere", Vector3(0.36, 0.30, 0.36), Vector3(0.0, 0.38, 0.02), Vector3.ZERO, accent, glow)
	_species_part(body, "PseudopodA", "capsule", Vector3(0.16, 0.40, 0.16), Vector3(0.34, 0.14, 0.18), Vector3(0.6, 0.0, -0.9), primary)
	_species_part(body, "PseudopodB", "capsule", Vector3(0.16, 0.38, 0.16), Vector3(-0.34, 0.14, 0.16), Vector3(0.6, 0.0, 0.9), primary)
	_species_part(body, "PseudopodC", "capsule", Vector3(0.15, 0.36, 0.15), Vector3(0.20, 0.12, -0.30), Vector3(-0.9, 0.0, 0.0), primary)
	_species_part(body, "PseudopodD", "capsule", Vector3(0.15, 0.32, 0.15), Vector3(-0.22, 0.11, -0.28), Vector3(-0.9, 0.0, 0.4), primary)
	_species_part(body, "EyeL", "sphere", Vector3(0.10, 0.10, 0.08), Vector3(0.15, 0.48, 0.34), Vector3.ZERO, eye, glow)
	_species_part(body, "EyeR", "sphere", Vector3(0.10, 0.10, 0.08), Vector3(-0.15, 0.48, 0.34), Vector3.ZERO, eye, glow)
	_species_part(body, "BubbleA", "sphere", Vector3(0.09, 0.09, 0.09), Vector3(0.16, 0.58, 0.02), Vector3.ZERO, accent, glow * 0.5)
	_species_part(body, "BubbleB", "sphere", Vector3(0.07, 0.07, 0.07), Vector3(-0.20, 0.52, -0.10), Vector3.ZERO, accent, glow * 0.5)


static func _species_construct(body: Node3D, primary: Color, secondary: Color, accent: Color, eye: Color, glow: float) -> void:
	_species_part(body, "Plinth", "cylinder", Vector3(0.64, 0.14, 0.72), Vector3(0.0, 0.07, 0.0), Vector3.ZERO, secondary)
	_species_part(body, "Post", "cylinder", Vector3(0.14, 1.10, 0.16), Vector3(0.0, 0.69, 0.0), Vector3.ZERO, secondary)
	_species_part(body, "Torso", "box", Vector3(0.56, 0.62, 0.40), Vector3(0.0, 1.24, 0.0), Vector3.ZERO, primary)
	_species_part(body, "ChestPlate", "box", Vector3(0.44, 0.30, 0.08), Vector3(0.0, 1.32, 0.21), Vector3.ZERO, accent)
	_species_part(body, "RuneBand", "box", Vector3(0.36, 0.06, 0.05), Vector3(0.0, 1.12, 0.21), Vector3.ZERO, accent)
	_species_part(body, "ShoulderL", "box", Vector3(0.22, 0.18, 0.26), Vector3(0.38, 1.48, 0.0), Vector3.ZERO, accent)
	_species_part(body, "ShoulderR", "box", Vector3(0.22, 0.18, 0.26), Vector3(-0.38, 1.48, 0.0), Vector3.ZERO, accent)
	_species_part(body, "ArmL", "capsule", Vector3(0.12, 0.66, 0.12), Vector3(0.48, 1.10, 0.02), Vector3(0.0, 0.0, -0.08), secondary)
	_species_part(body, "ArmR", "capsule", Vector3(0.12, 0.66, 0.12), Vector3(-0.48, 1.10, 0.02), Vector3(0.0, 0.0, 0.08), secondary)
	_species_part(body, "Head", "box", Vector3(0.30, 0.30, 0.30), Vector3(0.0, 1.74, 0.0), Vector3.ZERO, primary)
	_species_part(body, "Visor", "box", Vector3(0.22, 0.08, 0.05), Vector3(0.0, 1.76, 0.16), Vector3.ZERO, eye, glow)
	_species_part(body, "LegL", "capsule", Vector3(0.16, 0.62, 0.16), Vector3(0.16, 0.42, 0.0), Vector3.ZERO, primary)
	_species_part(body, "LegR", "capsule", Vector3(0.16, 0.62, 0.16), Vector3(-0.16, 0.42, 0.0), Vector3.ZERO, primary)
	_species_part(body, "FootL", "box", Vector3(0.18, 0.09, 0.34), Vector3(0.16, 0.045, 0.06), Vector3.ZERO, secondary)
	_species_part(body, "FootR", "box", Vector3(0.18, 0.09, 0.34), Vector3(-0.16, 0.045, 0.06), Vector3.ZERO, secondary)
	_species_part(body, "Halo", "torus", Vector3(0.26, 0.32, 0.0), Vector3(0.0, 1.96, -0.18), Vector3(PI * 0.5, 0.0, 0.0), accent, glow * 0.4)


## Deterministic idle pose: head tilt, tail sweep and wing fold seeded by the
## template id. Applied once at build so even a body with no physics tick
## (frozen / far LOD) carries its species rest pose; _tick_procedural_idle
## adds the slow sway on top from the same phase.
static func apply_idle_pose(body: Node3D, profile: String, seed_id: String) -> void:
	if body == null:
		return
	var ph: float = _species_phase(seed_id)
	body.set_meta("idle_phase", ph)
	var amp: float = 0.08 if profile != "blob" else 0.12
	var head: Node3D = body.get_node_or_null("Head") as Node3D
	if head != null:
		head.rotation.y += sin(ph) * amp
		head.rotation.x += cos(ph * 1.7) * amp * 0.5
	var tail: Node3D = body.get_node_or_null("Tail") as Node3D
	if tail != null:
		tail.rotation.y += sin(ph * 1.3 + 0.7) * amp * 1.6
		tail.rotation.x += cos(ph * 0.9) * amp * 0.8
	var wl: Node3D = body.get_node_or_null("WingL") as Node3D
	if wl != null:
		wl.rotation.z += sin(ph * 1.1) * 0.10
		wl.rotation.x += cos(ph * 0.8) * 0.06
	var wr: Node3D = body.get_node_or_null("WingR") as Node3D
	if wr != null:
		wr.rotation.z -= sin(ph * 1.1) * 0.10
		wr.rotation.x += cos(ph * 0.8) * 0.06
	for ear_name in ["EarL", "EarR"]:
		var ear: Node3D = body.get_node_or_null(ear_name) as Node3D
		if ear != null:
			ear.rotation.x += sin(ph * 1.9 + (0.4 if ear_name == "EarR" else 0.0)) * 0.12


## Build the species body for this enemy's template when no ModelRoot mounted
## (the placeholder path). Hides the scene-authored generic placeholder mesh.
func _build_procedural_body() -> void:
	if enemy_data == null or _procedural_body != null or get_node_or_null("ModelRoot") != null:
		return
	var profile: String = species_profile_for(enemy_data)
	var seed_id: String = display_name
	if "id" in enemy_data and enemy_data.id != null and str(enemy_data.id) != "":
		seed_id = str(enemy_data.id)
	var palette: Dictionary = species_palette(profile, seed_id)
	var body: Node3D = build_species_body(profile, palette, seed_id)
	var sc: float = clampf(_body_scale(), 0.25, 4.0)
	if not is_equal_approx(sc, 1.0):
		body.scale = Vector3(sc, sc, sc)
	for c in get_children():
		if c is MeshInstance3D:
			c.visible = false
	add_child(body)
	_procedural_body = body
	_procedural_profile = profile
	_procedural_phase = _species_phase(seed_id)
	_procedural_time = 0.0
	_procedural_sway.clear()
	for part_name in SPECIES_SWAY_PARTS:
		var part: Node3D = body.get_node_or_null(part_name) as Node3D
		if part != null:
			_procedural_sway[part_name] = [part, part.rotation, part.position]


## Which procedural species profile this body built ("" when a real model
## mounted or no template was set).
func procedural_profile() -> String:
	return _procedural_profile


## Slow idle sway on top of the built rest pose. Runs on the same physics
## tick that animates a mounted model; cheap (<= 8 parts) and inert for every
## modeled body.
func _tick_procedural_idle(delta: float) -> void:
	if _procedural_body == null or not is_instance_valid(_procedural_body) or _procedural_sway.is_empty():
		return
	_procedural_time += delta
	var t: float = _procedural_time * 1.6 + _procedural_phase
	for key in _procedural_sway.keys():
		var entry: Array = _procedural_sway[key]
		var part: Node3D = entry[0]
		if part == null or not is_instance_valid(part):
			continue
		var base_rot: Vector3 = entry[1]
		var base_pos: Vector3 = entry[2]
		match str(key):
			"Head":
				part.rotation = base_rot + Vector3(cos(t * 0.7) * 0.03, sin(t) * 0.08, 0.0)
			"Tail":
				part.rotation = base_rot + Vector3(0.0, sin(t * 1.2 + 0.6) * 0.15, 0.0)
			"WingL":
				part.rotation = base_rot + Vector3(sin(t * 2.1) * 0.05, 0.0, sin(t * 2.1) * 0.10)
			"WingR":
				part.rotation = base_rot + Vector3(sin(t * 2.1) * 0.05, 0.0, -sin(t * 2.1) * 0.10)
			"SpireA", "SpireB":
				part.position = base_pos + Vector3(0.0, sin(t * 1.3 + base_pos.x * 3.0) * 0.035, 0.0)
			"PseudopodA":
				part.rotation = base_rot + Vector3(0.0, 0.0, sin(t * 1.5) * 0.10)
			"PseudopodB":
				part.rotation = base_rot + Vector3(0.0, 0.0, -sin(t * 1.5) * 0.10)
			_:
				pass
