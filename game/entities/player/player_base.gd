## PlayerBase - the shared surface every playable body carries.
##
## WHY THIS EXISTS: the game has two player bodies -- the planar
## the player body and the spherical GlobeWorldPlayer -- that were
## SIBLINGS with no shared base. ~20 shared systems gate on
## `is the player body` (resurrection targeting, player_died,
## player_killed_player), so the globe body silently fell outside them
## and the two worlds drifted (see labs/archive/prd/prd-planar-retirement.md). This
## base owns the surface those systems gate on, so both bodies are
## `is PlayerBase` and the gates work on either.
##
## The base DECLARES the whole surface on purpose: GDScript resolves
## identifiers at parse time per script, so a method here cannot read a
## field that only a subclass declares (verified -- "Identifier X not
## declared in the current scope"). Both subclasses therefore DROP their
## duplicate declarations and inherit these.
##
## What lives here: identity + progression + health/mana + stats + the
## ONE-purse currency surface + the player death/level signals. What does
## NOT: movement (planar vs radial), interaction, targeting -- those stay
## in each body.
extends CharacterBody3D
class_name PlayerBase

const HealthComponent = preload("res://core/components/health_component.gd")
const StatId = preload("res://core/schemas/stat_id.gd")
const ItemScript = preload("res://core/schemas/item.gd")
const WorldHazard = preload("res://core/schemas/world_hazard.gd")
const BiomeHazard = preload("res://core/world/biome_hazard.gd")

## THE PROGRESSION RATIO LAW: the cap and the curve live in ONE authority;
## the body consults it, never forks it.
const LevelCurveScript = preload("res://core/progression/level_curve.gd")

## Runtime autoload lookup (script-mode-safe; bare identifiers fail to
## compile when autoloads are absent).
func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

# --- Identity -------------------------------------------------------------
var entity_id: String = ""
## Entity.EntityType.PLAYER constant, mirrored so `entity.entity_type`
## reads work without an Entity cast.
var entity_type: int = 1
var display_name: String = "Player"
var level: int = 1
## The player's class id ("human_warrior", ...). Required by Skill.can_cast's
## required_class gate; boot paths without login use the default class so the
## starting skillbar is actually castable.
var character_class: String = "human_warrior"

# --- Allegiance -----------------------------------------------------------
## Read by EntityService.is_enemy / is_ally, the aura friendly/hostile
## checks, and FactionManager wars ("entity.faction == Entity.Relation.X").
## Both bodies carry the surface so the shared combat services resolve it
## on the globe exactly as they did on the planar controller.
var faction: int = 0
var relation: int = 0
## Services (FactionManager wars, RespawnService rez rules, ZoneData entry
## gates, PlacementAccess) read faction_id off any combatant. Empty string
## = unaligned. Entity parity: Entity declares the same field.
var faction_id: String = ""
var team_id: int = 0

## Standard stat block (Entity-compatible shape used by the get_* accessors),
## seeded from THE canonical vocabulary so the player body and Entity cannot
## drift as new stat lanes (resists, ratings) are added.
var stats: Dictionary = StatId.base_block()

# --- Health + mana --------------------------------------------------------
## The component owns the damage/heal path; the fields mirror it for the
## services (TickService regen, HUD) that read them directly -- the same
## dual-store both bodies kept (R37 audit).
var health_component: HealthComponent = null
## The mounted bag (InventoryComponent) when a body has one. Declared on the
## shared base so the combat surface can duck-type it without a subclass
## field; a bare probe simply leaves it null.
var inventory_component = null
var max_health: int = 100
var current_health: int = 100
var current_mana: int = 100
var max_mana: int = 100
## THE shared stamina pool: climbing, sprinting and stamina-cost skills all
## draw from these fields, and TickService owns baseline/flat regen. The old
## globe-only climb_stamina pool was a second resource that could not be
## reached by skills or the HUD.
var max_stamina: float = 100.0
var current_stamina: float = 100.0

## Guards _apply_class_crit_identity so the class crit/attack-speed bonus folds
## onto the stat block exactly once per body.
var _class_identity_applied: bool = false

signal health_changed(current: int, maximum: int, delta: int)
signal mana_changed(current: int, maximum: int)
signal stamina_changed(current: float, maximum: float)
signal player_died(killer)

# --- Progression ----------------------------------------------------------
var experience: int = 0
var experience_to_next_level: int = 1000

signal experience_changed(current: int, level: int)
signal gold_changed(current: int)
signal leveled_up(new_level: int)

## Respawn cycle state parked here by RespawnService between the death
## signal and the delayed respawn execution. Declared on the node because
## GDScript 4 cannot add undeclared properties via dot-assignment.
var _pending_respawn_mode_int = null      # int(RespawnMode) or null
var _pending_respawn_position = null      # Vector3 or null
var _pending_respawn_choice: Dictionary = {}

# --- THE ONE PURSE --------------------------------------------------------
## The mounted InventoryComponent is the authoritative wallet for this
## player; `gold` is its synced mirror (persistence, HUD, and duck-typed
## payers read it). Direct writes to `gold` (restore, horde shares, housing
## spends) convert into REAL deltas in the component purse, so every payment
## speaks through the ONE wallet-voice lane instead of a silent field write.
var _wallet_swallow: bool = false

var gold: int = 0:
	set(value):
		var v := maxi(0, int(value))
		if _wallet_swallow:
			gold = v
			return
		var comp: Variant = null
		if "inventory_component" in self:
			comp = self.get("inventory_component")
		if comp != null and is_instance_valid(comp) and comp.has_method("add_gold"):
			var current := int(comp.get_gold())
			if v > current:
				comp.add_gold(v - current)
				_wallet_swallow = true
				gold = int(comp.get_gold())
				_wallet_swallow = false
				return
			if v < current and comp.has_method("remove_gold"):
				if comp.remove_gold(current - v):
					_wallet_swallow = true
					gold = int(comp.get_gold())
					_wallet_swallow = false
					return
				# The purse refused (fresh body adopted a richer bag, then a
				# stale restore wanted less). Keep the mirror in sync with the
				# truth the purse holds.
			_wallet_swallow = true
			gold = int(comp.get_gold()) if comp != null and is_instance_valid(comp) else v
			_wallet_swallow = false
			return
		gold = v
		gold_changed.emit(v)

# --- Hitbox surface (the ONE player hitbox) -------------------------------
## Hitbox Profile System: cached profile (resolved via the species-fairness
## path) + current stance ("standing" | "crouch"). Crouch/Slide states swap
## the stance; the capsule changes size, never scale -- players of every
## species/sex/body_type share ONE hitbox. Moved here from the planar
## controller (planar-retirement Step 5) so every playable body carries the
## fair hitbox, not just the scene-authored one.
var _hitbox_profile: HitboxProfile = null
var _hitbox_stance: String = "standing"

# --- The species body (#194) ----------------------------------------------
## The player mounts its species' ModelData record exactly like an enemy
## does (`species.model_id` -> `DataService.get_model()` -> `asset_path`).
## Classes are verbs on a body, so one model per SPECIES carries all 18
## classes. A refusal leaves the scene's placeholder in place: a body that
## renders as a primitive is a missing asset, never a guessed path.
var _species_id: String = ""
var _body_type: String = ""
var body_model: Node3D = null
var body_model_anim: AnimationPlayer = null
## The ONE clip chooser for this body (rigstruct locomotion bands + one-shot
## priorities). Null until a body mounts; every play routes through it.
var rig_animator: RigAnimator = null
var _body_model: ModelData = null
## The identity the CURRENT mount wears. A body that mounts before its
## character record lands (a resume) must be able to MOUNT AGAIN when the
## record arrives with a different species/presentation -- see
## `_retry_identity()`.
var _mounted_species: String = ""
var _mounted_body_type: String = ""
## The last reason the species body could not mount ("" once it did). A body
## that renders as a primitive is a missing asset, never a guessed path -- and
## never a silent covering: the reason is readable and logged once.
var _identity_refusal: String = ""
## The retry window is WALL CLOCK, not an attempt count: what a body waits for
## is the CONTENT BOOT (the character record and the model catalog land in boot
## waves after the world body can exist). Measured on a slow boot (round 36):
## the starter-quest wave ran 41.9 s after ready, and DataService has no model
## records until its own load ends -- so the old 24 x 0.25 s = 6.0 s window
## expired with the hero still an anonymous ball and no further attempt. The
## spacing backs off to a ceiling so a long wait costs almost nothing.
const IDENTITY_RETRY_SEC: float = 0.25
const IDENTITY_RETRY_MAX_SEC: float = 2.0
const IDENTITY_WINDOW_S: float = 120.0
## The content boot this window was measured against (round 36, named in the
## gate so a shorter window cannot silently come back).
const IDENTITY_MEASURED_BOOT_S: float = 41.9
var _identity_attempts: int = 0
var _identity_timer: Timer = null
## When the current retry window opened (ms). 0 = no window open.
var _identity_window_start_ms: int = 0
## The documented identity when NO record exists yet. Never CACHED into
## `_species_id` / `_body_type`: a record that lands later must win.
const DEFAULT_SPECIES: String = "human"
const DEFAULT_BODY_TYPE: String = "male"


## ONE source for "which species is this body". The hitbox law and the
## body model both read it, so a body can never wear one species' capsule
## and another species' mesh.
func resolve_species_id() -> String:
	var gm := _gm()
	var char_data = gm.selected_character_data if is_instance_valid(gm) else null
	if char_data != null and "species_id" in char_data and not str(char_data.species_id).is_empty():
		_species_id = str(char_data.species_id)
		return _species_id
	# No record yet (a resume builds the body before the account record lands).
	# Answer the documented default but do NOT cache it: the old code wrote
	# "human" into `_species_id` here, so a later akkan/synthetic record could
	# never change the body it already wore.
	return _species_id if not _species_id.is_empty() else DEFAULT_SPECIES

## WHICH PRESENTATION this body wears -- the second half of its identity
## (species, body_type). CharacterData.body_type is the ONE source; an empty
## value means the player has not chosen yet, and the species' default body is
## the male profile -- never a coin flip between the two meshes. Lives next to
## resolve_species_id() so a caller reading one reads the other from the same
## place.
func resolve_body_type() -> String:
	var gm := _gm()
	var char_data = gm.selected_character_data if is_instance_valid(gm) else null
	if char_data != null and "body_type" in char_data and not str(char_data.body_type).is_empty():
		_body_type = str(char_data.body_type)
		return _body_type
	return _body_type if not _body_type.is_empty() else DEFAULT_BODY_TYPE


## Resolve + apply the player collision shape. FAIRNESS RULE (species PvP):
## resolution goes through the species-fair path
## (_ds().resolve_player_hitbox_profile) so every playable species lands on
## the SAME profile. Species, sex, and body_type never scale or swap the
## player hitbox; hitbox_player.tres clamps scale to 1.0 hard.
func _apply_hitbox_profile() -> void:
	if _ds() == null:
		return
	var species_id := resolve_species_id()
	_hitbox_profile = _ds().resolve_player_hitbox_profile(species_id)
	if _hitbox_profile == null:
		var gl := _glog()
		if gl:
			gl.warn("PlayerBase: hitbox profile missing -- keeping scene capsule")
		return
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		# Deferred: _ready-time tree setup can reject sync adds.
		shape_node = CollisionShape3D.new()
		shape_node.name = "CollisionShape3D"
		add_child.call_deferred(shape_node)
	shape_node.shape = _hitbox_profile.build_shape(1.0, _hitbox_stance)
	var dims: Dictionary = _hitbox_profile.get_dims(1.0, _hitbox_stance)
	shape_node.position = Vector3(0.0, float(dims["offset"]), 0.0)
	var gl2 := _glog()
	if gl2:
		gl2.info("PlayerBase: applied hitbox profile '%s' (species-fair: %s)" % [_hitbox_profile.id, str(_hitbox_profile.pvp_fair)])

## Stance swap for Crouch/Slide states: same profile, same species, SAME
## scale -- only the crouch variant's smaller capsule applies. Falls back to
## standing when the profile has no crouch variant.
func set_hitbox_stance(stance: String) -> void:
	if _hitbox_profile == null:
		_hitbox_stance = stance
		return
	if stance == _hitbox_stance:
		return
	if stance != "standing" and stance != "crouch":
		return
	_hitbox_stance = stance
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		return
	shape_node.shape = _hitbox_profile.build_shape(1.0, _hitbox_stance)
	var dims: Dictionary = _hitbox_profile.get_dims(1.0, _hitbox_stance)
	shape_node.position = Vector3(0.0, float(dims["offset"]), 0.0)

# --- Shared ready surface -------------------------------------------------
## THE SHARED PLAYER-READY LAW (planar-retirement Step 5): the surface
## every playable body wires on entering the tree -- the health component,
## the "players" group membership (ActionBar + PlayerProgress resolve their
## caster through get_first_node_in_group("players")), the class skillbar,
## and the combat effect stack. Both bodies wired these themselves (the same
## four lines in each); they now call super._ready() so the shared setup has
## ONE home, and a bare PlayerBase (probes, fixture tests) gets the same
## surface without a scene.
func _ready() -> void:
	_adopt_selected_character_name()
	_ensure_health_component()
	_refresh_max_stamina()
	current_stamina = max_stamina
	stamina_changed.emit(current_stamina, max_stamina)
	add_to_group("players")
	_setup_starting_skills()
	# The default basic attack (the fallback the Attack state and the globe
	# body's combat entry point both read). Owned here so a bare PlayerBase
	# (probes, fixture tests) and the globe body carry it, not just the
	# planar controller.
	if basic_attack == null:
		basic_attack = _create_basic_attack()
	_ensure_effect_stack(true)
	_setup_gm_indicator()
	# The species body (#194): deferred, because mounting adds a child and
	# _ready-time tree setup can reject a sync add.
	_apply_species_model.call_deferred()


## Carry the chosen hero's display name onto the body before the nameplate
## and PlayerManager read it. The default "Player" is only a fallback for
## probes with no selected character.
func _adopt_selected_character_name() -> void:
	if not is_inside_tree():
		return
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not ("selected_character_data" in gm):
		return
	var cd = gm.get("selected_character_data")
	if cd == null:
		return
	var chosen := ""
	if "display_name" in cd and str(cd.display_name) != "":
		chosen = str(cd.display_name)
	elif "character_name" in cd and str(cd.character_name) != "":
		chosen = str(cd.character_name)
	if chosen != "":
		display_name = chosen


## Mount the species body from its ModelData record (#194). Stores the
## mount so the body can animate from the record's own clip list.
func _apply_species_model(refresh: bool = false) -> void:
	var species := resolve_species_id()
	var presentation := resolve_body_type()
	if body_model != null and not refresh \
			and species == _mounted_species and presentation == _mounted_body_type:
		return
	if _ds() == null:
		_refuse_identity("no DataService: the species body has no record source yet")
		_arm_identity_retry()
		return
	var mounted: Dictionary = PlayerBodyModel.mount_body(self, species, presentation, _ds())
	if mounted.get("root", null) == null:
		if bool(mounted.get("streaming", false)):
			# The web model is still in flight (#336): keep the placeholder and
			# let the retry timer try again. This is not a refusal.
			_arm_identity_retry()
			return
		_refuse_identity("no model record mounted for %s/%s (placeholder kept visible)" % [species, presentation])
		_arm_identity_retry()
		return
	# A SECOND mount (the record landed later, or a different presentation):
	# release the old root so the body never wears two models at once.
	if body_model != null and is_instance_valid(body_model):
		var old_parent: Node = body_model.get_parent()
		if old_parent != null:
			old_parent.remove_child(body_model)
		# Rename before the deferred free: the NEW root is added on this frame,
		# and two children cannot both be named ModelRoot (the engine would
		# suffix the new one), so the released node steps aside first.
		body_model.name = "ModelRootReleased"
		body_model.queue_free()
	body_model = mounted.get("root", null)
	body_model_anim = mounted.get("anim", null)
	_body_model = mounted.get("model", null)
	_mounted_species = species
	_mounted_body_type = presentation
	_identity_refusal = ""
	# A body that mounted the DEFAULT identity (no character record yet) must
	# keep watching for the record: the resume path can hand it over later, and
	# the record's species then wins over the default.
	if _character_record() == null:
		_arm_identity_retry()
	rig_animator = null
	if body_model != null:
		_seat_species_model(body_model)
		rig_animator = RigAnimator.new(body_model, body_model_anim, _body_model)
	if body_model != null:
		_hide_placeholder_meshes()
		# Gear is a VIEW of the equipment state (the one-asset law): the body
		# has to exist before a blade can hang from its hand, so the same
		# reconciler the equip path calls runs here too. A bag attached later
		# (a load) refreshes itself on _ready.
		if inventory_component != null and inventory_component.has_method("refresh_gear_visuals"):
			inventory_component.refresh_gear_visuals()
		_update_body_model_anim(0.0)


## Seat the mounted visual on the body's ground line. The planar body's origin
## is already at its feet, so the base does nothing; a subclass whose origin
## sits above the ground (the globe body is its SKIN-radius sphere centre)
## overrides this to put the model's soles on the walk surface.
func _seat_species_model(_root: Node3D) -> void:
	pass


## Why the species body is a primitive right now, BY NAME; "" once mounted.
func identity_refusal() -> String:
	return _identity_refusal


## The character record this body belongs to, or null before it lands.
func _character_record():
	var gm := _gm()
	if not is_instance_valid(gm):
		return null
	return gm.selected_character_data


## Log a refusal ONCE per distinct reason, and keep the placeholder visible.
func _refuse_identity(reason: String) -> void:
	if reason == _identity_refusal:
		return
	_identity_refusal = reason
	var gl := _glog()
	if gl:
		gl.warn("PlayerBase: species body not mounted -- %s" % reason)


## Retry the mount for a bounded window, because the character record and the
## model catalog both land after the body can exist (a resume). A timer, not a
## per-frame poll: a body that has its model must pay nothing.
func _arm_identity_retry() -> void:
	if _identity_timer != null and is_instance_valid(_identity_timer):
		if not _identity_timer.is_stopped():
			return
		# A fresh wait opens a fresh window: the reason it was armed for may
		# only appear now (a resume hands the record over at any time).
		_identity_attempts = 0
		_identity_window_start_ms = Time.get_ticks_msec()
		_identity_timer.wait_time = IDENTITY_RETRY_SEC
		_identity_timer.start()
		return
	var t := Timer.new()
	t.name = "IdentityRetry"
	t.wait_time = IDENTITY_RETRY_SEC
	t.one_shot = false
	t.autostart = false
	t.timeout.connect(_on_identity_retry_tick)
	add_child(t)
	_identity_timer = t
	_identity_attempts = 0
	_identity_window_start_ms = Time.get_ticks_msec()
	t.start()


## The spacing before attempt N: the base doubling to a ceiling. Pure, so a
## gate can ask it (and so the number is one law, not a spread of literals).
static func identity_retry_spacing(attempt: int) -> float:
	var step: int = maxi(attempt, 0)
	return minf(IDENTITY_RETRY_SEC * pow(2.0, float(step)), IDENTITY_RETRY_MAX_SEC)


## Has the retry window expired? Wall clock: the thing a body waits for is the
## content boot, so a count of ticks is the wrong meter.
static func identity_retry_expired(elapsed_s: float) -> bool:
	return elapsed_s >= IDENTITY_WINDOW_S


func _on_identity_retry_tick() -> void:
	var elapsed_s: float = float(Time.get_ticks_msec() - _identity_window_start_ms) / 1000.0
	if identity_retry_expired(elapsed_s):
		if _identity_timer != null:
			_identity_timer.stop()
		if not _identity_refusal.is_empty():
			var gl := _glog()
			if gl:
				gl.warn("PlayerBase: species body still not mounted after %.0f s -- %s" % [elapsed_s, _identity_refusal])
		return
	_apply_species_model()
	# A mount that succeeded AND a record that is here means nothing is left to
	# wait for: stop paying the timer. A mount on the DEFAULT identity with no
	# record keeps watching, because the resume hand-over can still arrive.
	if body_model != null and _identity_refusal.is_empty() and _character_record() != null:
		if _identity_timer != null and not _identity_timer.is_stopped():
			_identity_timer.stop()
		return
	_identity_attempts += 1
	if _identity_timer != null:
		# Backoff takes effect on the next cycle (a running Timer keeps the
		# interval it started with).
		_identity_timer.wait_time = identity_retry_spacing(_identity_attempts)


## The scene's placeholder primitive is what the record REPLACES, so it is
## hidden only once the record's model really mounted -- and only when it is
## actually a placeholder by name. A blanket hide of every MeshInstance3D
## child would also swallow a body marker a scene or component deliberately
## attached (the GM star rides its own GMIndicator node for that reason).
func _hide_placeholder_meshes() -> void:
	for c in get_children():
		if c is MeshInstance3D and String(c.name).to_lower().contains("placeholder"):
			c.visible = false


## The body's clip, chosen by SPEED through the rigstruct contract -- the
## animator owns the bands, so no threshold lives here. The name still comes
## from the record's `animation_clips` (a record that names none plays
## nothing). An emote owns the body until it finishes; moving cancels an
## INTERRUPTIBLE one, and a non-interruptible one keeps playing.
func _update_body_model_anim(speed: float) -> void:
	if rig_animator == null:
		return
	var emotes := EmoteService.get_instance()
	if emotes.is_busy(entity_id):
		# A hold whose CLIP declares `ends_on_move` ends the moment the body
		# leaves the standing band; a one-shot keeps the body until it is
		# done. Both laws live in the contract, not in this door.
		var ended := emotes.on_body_moved(entity_id, speed)
		if not ended and (not rig_animator.is_moving(speed) or not emotes.cancel(entity_id)):
			return
	var clip := rig_animator.apply_speed(speed)
	if clip.is_empty():
		return
	# A one-shot that has finished hands the body back to locomotion.
	rig_animator.tick()


## Play a one-shot on this body (a hurt flinch, a cast, the attack swing).
## The animator owns the priority law; this is the body's one door into it.
## Returns {"ok", "clip", "reason"} -- a refusal names what outranks it.
func play_body_one_shot(clip_id: String) -> Dictionary:
	if rig_animator == null:
		return {"ok": false, "clip": "", "reason": "the body has not mounted a rig yet"}
	return rig_animator.request_one_shot(clip_id)

# --- GM star (the GMIndicator feature, wired 2026-11-13) ------------------
## A GM body wears a floating gold star above it -- the 3D twin of the
## "[GM]" chat tag / gold nameplate. Attached ONLY when the body's class
## is a GM class (role 0), so ordinary players never see it. The class
## check is duck-typed through CharacterData.is_gm_class, so it works for
## any class id and never crashes when the schema/DataService is absent
## (bare PlayerBase probes).
func _setup_gm_indicator() -> void:
	if get_node_or_null("GMIndicator") != null:
		return
	var cd_script = load("res://core/schemas/character_data.gd")
	if cd_script == null:
		return
	if not cd_script.is_gm_class(character_class):
		return
	var ind := Node3D.new()
	ind.name = "GMIndicator"
	ind.set_script(load("res://entities/player/components/gm_indicator.gd"))
	add_child(ind)

## Decimal accumulator for the biome-gated environmental hazard (round 29).
var _biome_hazard_debt: float = 0.0

## Advance the biome hazard while the body stands at `up_dir` on the globe.
## Returns the whole damage points sent through take_damage (0 on safe ground).
## The heat ward still mitigates inside take_damage via WorldHazard.
func tick_biome_hazard(delta: float, up_dir: Vector3) -> int:
	var step: Dictionary = BiomeHazard.step(_biome_hazard_debt, delta, up_dir)
	_biome_hazard_debt = float(step.get("debt", 0.0))
	var dmg: int = int(step.get("damage", 0))
	if dmg > 0:
		take_damage(dmg, null, str(step.get("hazard", "")))
	return dmg

# --- World mitigation -----------------------------------------------------
## The equipped tablet's ward for a named environmental hazard. This is the
## body-surface read WorldHazard.mitigate() and the sea damage driver use;
## enemies get the same method on Entity.
func get_world_ward(hazard: String) -> float:
	var inv = inventory_component
	if inv == null or not inv.has_method("get_world_ward"):
		return 0.0
	return clampf(float(inv.get_world_ward(hazard)), 0.0, StatId.MAX_RESIST)

# --- Health surface -------------------------------------------------------
## Receive damage from any combatant (enemies route here through
## EnemyAI._perform_attack and skill.gd's untyped take_damage).
func take_damage(amount: int, source = null, damage_type: String = "physical", is_crit: bool = false) -> int:
	if health_component == null:
		return 0
	if WorldHazard.is_hazard(damage_type):
		amount = WorldHazard.mitigate(self, amount, damage_type)
	var dealt: int = health_component.take_damage(amount, source, damage_type, is_crit)
	if dealt > 0:
		# A LANDED BLOW IS ACTIVITY for the dungeon AFK ledger (the player's
		# real damage door is this one, not Entity.take_damage).
		Entity.note_instance_activity(self)
		# Emit the health_component truth, not the stale local field -- the
		# component owns the damage path (the R37 dual-store lesson).
		health_changed.emit(health_component.current_health, health_component.max_health, -dealt)
		# Being hit is visible: the hurt flinch outranks every other one-shot
		# (clips.json priority), so a landed blow is never a silent number.
		play_body_one_shot("hurt")
		var gl := _glog()
		if gl:
			gl.info("Player hit: %d %s damage (HP %d/%d)" % [
				dealt, damage_type, health_component.current_health, health_component.max_health])
	return dealt

## Heal (skill.gd target.heal / self-heal path).
func heal(amount: int, source = null) -> int:
	if health_component == null:
		return 0
	return health_component.heal(amount, source)

func is_dead() -> bool:
	return health_component != null and health_component.is_dead()

## Create the health component if a body's _ready did not (idempotent, so a
## subclass may call it and so standalone probes still get one). Wires the
## component's health_changed into the field mirror.
func _ensure_health_component() -> void:
	if health_component != null:
		return
	health_component = HealthComponent.new()
	health_component.max_health = max_health
	health_component.current_health = current_health
	add_child(health_component)
	health_component.health_changed.connect(_on_component_health_changed)

## Mirror the component back into the fields the live HUD and the regen step
## read (the intentional double-store).
func _on_component_health_changed(current: int, maximum: int, _delta: int) -> void:
	current_health = current
	max_health = maximum

## THE stamina ceiling: the same endurance formula Entity uses, so the two
## player bodies and every NPC speak one pool size. Called on ready and
## whenever endurance changes (equipment, level-up, buffs).
func _refresh_max_stamina() -> void:
	max_stamina = StatId.max_stamina_for_endurance(float(get_stat("endurance")))
	current_stamina = minf(current_stamina, max_stamina)

func use_stamina(amount: float) -> bool:
	if current_stamina >= amount:
		current_stamina -= amount
		stamina_changed.emit(current_stamina, max_stamina)
		return true
	return false

func restore_stamina(amount: float) -> void:
	current_stamina = minf(max_stamina, current_stamina + amount)
	stamina_changed.emit(current_stamina, max_stamina)

# --- Stat surface ---------------------------------------------------------
func get_stat(stat_name: String) -> int:
	return int(stats.get(stat_name, 0))

## Entity-parity stat surface. A CharacterBody3D player is not an Entity, so
## it lacks the get_stat/set_stat pair InventoryComponent._apply_equipment_stats
## drives. set_stat is deliberately silent -- the player has no stat_changed
## listener (a zero-listener emit would be void under the no-void law).
func set_stat(stat_name: String, value: int) -> void:
	stats[stat_name] = value
	# Endurance owns the stamina pool's size. Equipment applies its delta
	# through this setter, so a +endurance piece raises the ceiling without
	# refilling the current pool.
	if stat_name == "endurance":
		_refresh_max_stamina()
		stamina_changed.emit(current_stamina, max_stamina)

func add_stat(stat_name: String, amount: int) -> void:
	set_stat(stat_name, get_stat(stat_name) + amount)

## The mounted bag, or null. One read for every hand/gear lane below.
func _equipment_bag():
	if "inventory_component" not in self:
		return null
	var bag = get("inventory_component")
	if bag == null or not bag.has_method("get_equipped"):
		return null
	return bag

## The dual-wield off-hand contribution and small all-lane power lift,
## parity with Entity. InventoryComponent owns the legality and scale.
func _dual_wield_power(base: int, damage_lane: int, bag) -> int:
	if bag == null or not bag.has_method("is_dual_wielding") or not bag.is_dual_wielding():
		return base
	if bag.has_method("get_offhand_damage_roll"):
		var off: int = int(bag.get_offhand_damage_roll(damage_lane))
		base += int(float(off) * float(bag.DUAL_WIELD_OFFHAND_DAMAGE_SCALE))
	return int(float(base) * float(bag.get_dual_wield_power_multiplier()))

func get_attack_power() -> int:
	# Strength is the body's base physical power; the equipped physical
	# main hand is the other half. InventoryComponent owns the range and
	# zeroes it when broken. A swing ROLLS inside that range instead of
	# always taking the average, so authored min/max is a real damage band.
	# A staff/wand/relic band is not physical and is skipped here.
	var power := get_stat("strength") * 2
	var bag = _equipment_bag()
	if bag != null and bag.has_method("get_main_hand_damage_roll"):
		power += int(bag.get_main_hand_damage_roll(ItemScript.WeaponDamageType.PHYSICAL))
		power = _dual_wield_power(power, ItemScript.WeaponDamageType.PHYSICAL, bag)
	return power

## The equipped main-hand weapon, or null. The one read every weapon
## identity surface (damage, cadence, crit) goes through.
func _main_hand_weapon():
	var bag = _equipment_bag()
	if bag == null:
		return null
	return bag.get_equipped(ItemScript.EquipSlot.MAIN_HAND)

func get_spell_power() -> int:
	# INT body + the magical staff/wand band. A one-handed focus in the off
	# hand contributes its half-band while dual wielding.
	var power := get_stat("intelligence") * 2
	var bag = _equipment_bag()
	if bag != null and bag.has_method("get_main_hand_damage_roll"):
		power += int(bag.get_main_hand_damage_roll(ItemScript.WeaponDamageType.MAGICAL))
		power = _dual_wield_power(power, ItemScript.WeaponDamageType.MAGICAL, bag)
	return power

func get_healing_power() -> int:
	# WIS body + the relic's healing band; the same min/max roll law as the
	# other two lanes, just spent on restoration.
	var power := get_stat("wisdom") * 2
	var bag = _equipment_bag()
	if bag != null and bag.has_method("get_main_hand_damage_roll"):
		power += int(bag.get_main_hand_damage_roll(ItemScript.WeaponDamageType.HEALING))
		power = _dual_wield_power(power, ItemScript.WeaponDamageType.HEALING, bag)
	return power

func get_defense() -> int:
	return get_stat("vitality") * 2

func get_attack_speed() -> float:
	# THE attack-speed formula (StatId), parity with Entity. The class
	# cadence folds into attack_speed_multiplier, so a rogue body swings
	# faster through the same stat block every combat consumer reads. A
	# weapon rides that cadence by DEFAULT (1.0 multiplier) and can override
	# it with its own authored attack_speed.
	var speed: float = StatId.attack_speed_of(
		float(get_stat("agility")), float(stats.get("attack_speed_multiplier", 1.0)) - 1.0)
	var weapon = _main_hand_weapon()
	if weapon != null and weapon.has_method("get_effective_attack_speed"):
		speed *= float(weapon.get_effective_attack_speed())
	var bag = _equipment_bag()
	if bag != null and bag.has_method("is_dual_wielding") and bag.is_dual_wielding():
		speed *= float(bag.get_dual_wield_attack_speed_multiplier())
	return clampf(speed, 0.1, StatId.MAX_ATTACK_SPEED_MULT)

func get_crit_chance() -> float:
	# THE crit formula (StatId): base + agility + the crit_chance stat delta,
	# so a crit buff lands on the player body too (parity with Entity). The
	# main hand then adds its own crit identity on top.
	var delta: float = float(stats.get("crit_chance", 0.0))
	var weapon = _main_hand_weapon()
	if weapon != null and weapon.has_method("get_effective_crit_chance"):
		delta += float(weapon.get_effective_crit_chance())
	var bag = _equipment_bag()
	if bag != null and bag.has_method("get_offhand_crit_chance"):
		delta += float(bag.get_offhand_crit_chance())
	return StatId.crit_chance_of(float(get_stat("agility")), delta)

func get_crit_multiplier() -> float:
	var delta: float = float(stats.get("crit_damage", 0.0))
	var weapon = _main_hand_weapon()
	if weapon != null and weapon.has_method("get_effective_crit_damage"):
		delta += float(weapon.get_effective_crit_damage())
	var bag = _equipment_bag()
	if bag != null and bag.has_method("get_offhand_crit_damage"):
		delta += float(bag.get_offhand_crit_damage())
	return StatId.crit_damage_of(delta)

# --- Progression surface (duck-typed Entity API) --------------------------
func add_experience(amount: int) -> void:
	if amount <= 0:
		return
	experience += amount
	# THE CAP LAW: the body never encodes the cap -- LevelCurve is the ONE
	# authority. Overflow XP past the cap banks (the experience field keeps
	# its value; no level, no stat, no heal), so a seasonal cap raise pays
	# out from what the body already banked.
	while experience >= experience_to_next_level \
			and level < LevelCurveScript.max_level():
		experience -= experience_to_next_level
		level += 1
		experience_to_next_level = LevelCurveScript.level_cost(level)
		# Full restore on level up.
		if health_component != null:
			max_health += 10
			# Sync into the component: it owns the damage/heal path, so the
			# bump must land where take_damage actually reads.
			health_component.max_health = max_health
			current_health = max_health
			health_component.current_health = current_health
		leveled_up.emit(level)
		var gl := _glog()
		if gl:
			gl.info("Player level up: now level %d" % level)
	experience_changed.emit(experience, level)

func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	# THE ONE PURSE: when the component wallet is mounted, it is the
	# authoritative purse and its gold_changed is the ONE speak lane -- the
	# mirror just follows (no duplicate node emit). Standalone bodies (probes,
	# unmounted stubs) keep their own voice.
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp != null and is_instance_valid(comp) and comp.has_method("add_gold"):
		comp.add_gold(amount)
		return
	gold += amount
	gold_changed.emit(gold)

## Mirror-sync leg: the component purse was paid/spent through a path that
## does not touch the node (vendors, restores into the adopted bag, vault
## transfers). Keep `gold` equal to the truth the purse holds -- silently;
## the PURSE emits the roster rows.
func _on_component_gold_changed_mirror(_delta: int) -> void:
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp == null or not is_instance_valid(comp):
		return
	_wallet_swallow = true
	gold = int(comp.get_gold())
	_wallet_swallow = false

## Bind the ONE PURSE mirror to the mounted bag: resync the node `gold`
## from the purse (a boot-restored wallet may already be loaded) and keep it
## following every purse emit. Both bodies call this after their bag exists;
## without it the globe node's `gold` never moved on a kill payout.
func _bind_purse_mirror() -> void:
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp == null or not is_instance_valid(comp):
		return
	if comp.has_signal("gold_changed") and not comp.gold_changed.is_connected(_on_component_gold_changed_mirror):
		comp.gold_changed.connect(_on_component_gold_changed_mirror)
	_wallet_swallow = true
	gold = int(comp.get_gold())
	_wallet_swallow = false

# --- Duck-typed currency surface (the ONE purse for every currency) --------
## Prefer the component when mounted; standalone bodies keep an honest zero
## (never invent balance).
func get_currency_amount(currency_id: String) -> int:
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp != null and is_instance_valid(comp) and comp.has_method("get_currency_amount"):
		return int(comp.get_currency_amount(currency_id))
	return 0

func add_currency(currency_id: String, amount: int) -> bool:
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp != null and is_instance_valid(comp) and comp.has_method("add_currency"):
		return bool(comp.add_currency(currency_id, amount))
	return false

func remove_currency(currency_id: String, amount: int) -> bool:
	var comp: Variant = null
	if "inventory_component" in self:
		comp = self.get("inventory_component")
	if comp != null and is_instance_valid(comp) and comp.has_method("remove_currency"):
		return bool(comp.remove_currency(currency_id, amount))
	return false

# --- World seams (duck-typed data lookups) --------------------------------
## The vessel a dock pin fronts: the ferry whose ROUTE names the pin
## (moor/seaward -> the Sundered Barque; village/capitol pier -> the Haven
## Ferry; village/island dock -> the Island Ferry). One truth door: the pin
## id only resolves through a vehicle's data-truth route gateways -- no
## pin-to-boat lookup table to drift. Moved here from the planar controller
## (planar-retirement Step 5) so every playable body carries the walk-up
## dock seam.
func _dock_vehicle_for_pin(gateway_pin_id: String) -> String:
	var ds := _ds()
	if ds == null:
		return ""
	for v in ds.get_all_vehicles():
		if v == null or int(v.ferries_per_day) <= 0:
			continue
		for port in v.route_gateways:
			if str(port) == gateway_pin_id:
				return str(v.id)
	return ""

# --- Combat surface (cast + effect stack) ---------------------------------
## WHY THIS LIVES HERE: the ActionBar casts through `player.use_skill(slot)`
## and the hitbox sweep calls `target.apply_status_effect(...)` on whatever it
## hits. The planar controller carried both; the globe body did not, so on the
## planet the ActionBar no-oped and live DoTs/CCs could not land -- the same
## two-worlds drift PlayerBase exists to close (labs/archive/prd/prd-planar-retirement.md
## Step 2). Both bodies now inherit the surface; the skillbar is the only
## per-body state (each body loads its own from class data).
const Skill = preload("res://core/combat/skill.gd")
const Entity = preload("res://core/entities/entity.gd")
const CcImmunity = preload("res://core/combat/cc_immunity.gd")
const AuraComponentScript = preload("res://core/components/aura_component.gd")
const CombatComponentScript = preload("res://core/components/combat_component.gd")

@export var basic_attack: Skill = null
@export var skillbar: Array = []
@export var attack_range: float = 2.5

var status_effects: Array = []
var aura_component = null
var combat_component = null

## Runtime autoload lookups (script-mode-safe; bare identifiers fail to
## compile when autoloads are absent).
func _tm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TargetingManager")) if tree and tree.root else null

func _cs() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("CombatSystem")) if tree and tree.root else null

func _ds() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

func _gm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null

func _im() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InputManager")) if tree and tree.root else null

## THE class-data resolver. Every class-driven surface (the skillbar, the
## class crit identity, the GM star) reads the SAME class resource through
## here, so a body can never resolve a class from one source and gate on
## another. Returns null when neither the character nor the DataService can
## name a class (a bare PlayerBase probe).
func _resolve_class_data():
	var char_data = _gm().selected_character_data if is_instance_valid(_gm()) else null
	if char_data != null and "class_data" in char_data and char_data.class_data != null:
		return char_data.class_data
	var class_id: String = character_class
	if char_data != null and "class_id" in char_data and str(char_data.class_id) != "":
		class_id = str(char_data.class_id)
	if is_instance_valid(_ds()) and _ds().has_method("get_character_class"):
		return _ds().get_character_class(class_id)
	return null

## Fold the resolved class's crit identity (crit_chance_bonus / crit_damage_bonus)
## and attack-speed identity (attack_speed_bonus) onto the body's stat block, so
## the ranger's higher base crit and faster swing are DATA properties of the
## class, not a hardcoded body.
##
## Applies exactly ONCE per body (guarded by _class_identity_applied) and ADDS
## onto the 0.0 / 1.0 base, so a later haste or crit buff stacks on top of the
## class base instead of being clobbered by a re-resolve.
func _apply_class_crit_identity(class_data) -> void:
	if class_data == null or _class_identity_applied:
		return
	_class_identity_applied = true
	var chance := float(class_data.get("crit_chance_bonus")) if "crit_chance_bonus" in class_data else 0.0
	var damage := float(class_data.get("crit_damage_bonus")) if "crit_damage_bonus" in class_data else 0.0
	var haste := float(class_data.get("attack_speed_bonus")) if "attack_speed_bonus" in class_data else 0.0
	var movement := float(class_data.get("movement_speed_bonus")) if "movement_speed_bonus" in class_data else 0.0
	# Add onto the base (crit_chance 0.0, attack_speed_multiplier 1.0,
	# movement_speed_multiplier 1.0) so a buff applied later rides on top
	# rather than being overwritten. A class's movement lane is authored
	# data just like its crit and cadence.
	stats["crit_chance"] = float(stats.get("crit_chance", 0.0)) + chance
	stats["crit_damage"] = float(stats.get("crit_damage", 0.0)) + damage
	stats["attack_speed_multiplier"] = float(stats.get("attack_speed_multiplier", 1.0)) + haste
	stats["movement_speed_multiplier"] = float(stats.get("movement_speed_multiplier", 1.0)) + movement
	if "damage_resists" in class_data and class_data.damage_resists is Dictionary:
		for school in class_data.damage_resists:
			var key := StatId.resist_key_for(str(school))
			if key != "":
				stats[key] = float(stats.get(key, 0.0)) + float(class_data.damage_resists[school])

## Populate the skillbar from the character's class data (idempotent). The
## class's starting_skills resolve to runtime Skill resources; boot paths
## without login run the default class so keys 1-8 are actually castable.
func _setup_starting_skills() -> void:
	if not skillbar.is_empty():
		return
	var class_data = _resolve_class_data()
	# Keep can_cast's class gate consistent with the skillbar source.
	if class_data != null and "id" in class_data and str(class_data.id) != "":
		character_class = str(class_data.id)
	# The class crit identity rides the same resolved class data.
	_apply_class_crit_identity(class_data)
	# Round 81: the CLASS KIT leads the bar. The keys ability_1..ability_8 cast
	# skillbar[0..7] in order, so a pool that led with the ten general verbs
	# pushed a warrior's own kit to slots 10 and 11 -- past the keys and past the
	# drawn row, so a level-1 hero could not attack with a class skill at all.
	# A hero's identity verb belongs on slot 1.
	if class_data != null and ("starting_skills" in class_data):
		for skill_id: String in class_data.starting_skills:
			if is_instance_valid(_ds()) and _ds().has_method("get_skill"):
				var schema = _ds().get_skill(skill_id)
				if schema != null:
					skillbar.append(Skill.from_schema(schema))
	# Then the class-agnostic verbs (Bind, Recover) every walker of the Concord
	# owns. They load even when a class has no starting_skills of its own, so a
	# kit-less class still has a bar.
	if is_instance_valid(_ds()) and _ds().has_method("get_general_skills"):
		for gschema in _ds().get_general_skills():
			skillbar.append(Skill.from_schema(gschema))
	if not skillbar.is_empty():
		var gl := _glog()
		if gl:
			gl.info("Player skillbar loaded: %d starting skill(s)" % skillbar.size())

## Attach the effect stack (aura tracker + optional GCD/casting component).
## The hitbox sweep calls apply_status_effect on whatever family it hits, so
## every player body needs this to receive live DoTs/CCs.
func _ensure_effect_stack(with_combat: bool = false) -> void:
	if aura_component == null:
		aura_component = AuraComponentScript.new()
		add_child(aura_component)
	if with_combat and combat_component == null:
		combat_component = CombatComponentScript.new()
		add_child(combat_component)

func apply_status_effect(effect) -> void:
	if effect == null or effect.is_expired():
		return
	# Immunity gate -- same choke point and same law as Entity: a ward that
	# refuses this control keeps the effect out of the stack entirely.
	if CcImmunity.body_is_immune_to(self, str(effect.get("cc_tag"))):
		return
	status_effects.append(effect)
	effect.apply(self)
	# effect_expired is a no-arg signal; bind the effect so the handler
	# receives it (same reasoning as Entity). Ticks apply through
	# StatusEffect._apply_tick_effect (duck-typed take_damage/heal) -- no
	# local tick_occurred connect, which would DOUBLE-apply damage.
	effect.effect_expired.connect(_on_status_effect_expired.bind(effect))
	# Mirror into the aura tracker, as Entity.apply_status_effect does: the
	# HUD's BuffBar listens to AuraComponent.buff_added/debuff_added. Without
	# this line a self-buff (Amplify, Regen, Shield) landed in status_effects
	# but the buff bar stayed empty for the whole fight.
	if aura_component:
		aura_component.track_effect(effect)

func _on_status_effect_expired(effect) -> void:
	status_effects.erase(effect)
	if aura_component:
		aura_component.untrack_effect(effect)

func remove_status_effect(effect) -> void:
	if status_effects.has(effect):
		effect.remove(self)
		status_effects.erase(effect)
		if aura_component:
			aura_component.untrack_effect(effect)

func clear_all_status_effects() -> void:
	for effect in status_effects:
		effect.remove(self)
		if aura_component:
			aura_component.untrack_effect(effect)
	status_effects.clear()

## Cast the skill bound to a skillbar slot (ActionBar keys 1-8 / touch). The
## target resolves from the shared TargetingManager; the component path owns
## the GCD/casting/anticheat surface when mounted.
##
## ANSWERS, never silent: "" means the press started a cast, and the sentence
## the player must read means it did not. Round 89 measured this door dropping
## a level-locked press with no words at all -- the bar disables a refused slot
## (round 88) and the agent's attack verb asks the law before it presses, but
## `globe_player._on_player_input` calls `use_skill(slot)` straight from a
## NUMBER KEY, so the third door was the one that stayed mute. The refusal goes
## out through the cast door's own shape (`CombatSystem.refused`), so the
## bridge's existing listener writes the log row, plays the buzz and speaks the
## sentence -- one feedback path, never a second one here.
func use_skill(slot: int) -> String:
	var skill: Skill = null
	if slot >= 0 and slot < skillbar.size():
		skill = skillbar[slot]
	var target: Node = null
	var tm := _tm()
	var target_info: Variant = tm.get_current_target() if tm else null
	if target_info:
		target = target_info.node
	var refusal: String = press_refusal(slot, target)
	if refusal != "":
		_refuse_press(skill, refusal)
		return refusal
	if skill == null:
		return ""
	if combat_component:
		if skill.is_ground_targeted:
			combat_component.execute_skill(skill, null, _get_ground_target_position(skill.ground_target_range))
		else:
			combat_component.execute_skill(skill, target)
		return ""
	# Legacy fallback (no component attached).
	if skill.is_ground_targeted:
		_cs().execute_skill(self, skill, null, _get_ground_target_position(skill.ground_target_range))
	else:
		_cs().execute_skill(self, skill, target as Entity)
	return ""


## THE PRESS LAW, in words: the sentence a press on `slot` must read, or ""
## when the cast may start. One owner for every door -- a number key, the touch
## bar, the agent's attack verb -- so they cannot disagree about WHY a press was
## dropped. The order is the cast door's: the skill's own `cast_refusal` first
## (death, cooldown, control, costs, level, class, role, reach), then the
## combat component's GCD/rate gate, which refuses without a sentence. A slot
## holding no skill names that instead of inventing a reason.
func press_refusal(slot: int, target = null) -> String:
	var skill: Skill = null
	if slot >= 0 and slot < skillbar.size():
		skill = skillbar[slot]
	if skill == null:
		return "You have no skill."
	if skill.has_method("cast_refusal"):
		var words: String = str(skill.call("cast_refusal", self, target))
		if words != "":
			return words
	elif skill.has_method("can_cast") and not bool(skill.call("can_cast", self, target)):
		return "You cannot cast this now."
	if combat_component != null and combat_component.has_method("can_use_skill"):
		if not bool(combat_component.call("can_use_skill", skill)):
			return "You cannot cast right now."
	return ""


## The cast door's refusal shape, ASKED rather than copied: one code, one
## sentence, one signal (`CombatSystem.refused`). A tree with no combat door (a
## bare probe body) still ANSWERS its caller with the sentence; it simply has
## nobody to tell.
const PRESS_REFUSAL_CODE := "cannot_cast"

func _refuse_press(skill, message: String) -> void:
	var door := _cs()
	if door != null and door.has_method("refused"):
		door.call("refused", self, skill, PRESS_REFUSAL_CODE, message)

## Swing the body's basic attack at `target` through the same combat entry
## point a keypress takes (CombatComponent when attached, else the hitbox
## path). Callers that mean "attack" use this instead of assuming skillbar
## slot 0 is an attack -- the skillbar order is not an attack contract.
func basic_attack_target(target = null) -> bool:
	if basic_attack == null:
		return false
	_sync_basic_attack_lane()
	if not basic_attack.can_cast(self):
		return false
	if combat_component:
		return combat_component.execute_skill(basic_attack, target)
	create_hitbox(basic_attack, target)
	return true

## A staff/wand's basic strike is a magical bolt, so its authored band rides
## spell power instead of the physical lane. A relic is a focus, not a
## damage weapon; its basic strike stays a physical bonk (the healing band
## still only feeds heals).
func _sync_basic_attack_lane() -> void:
	var lane := "physical"
	var weapon = _main_hand_weapon()
	if weapon != null and int(weapon.weapon_damage_type) == ItemScript.WeaponDamageType.MAGICAL:
		lane = "magical"
	basic_attack.damage_type = lane

func _get_ground_target_position(max_range: float) -> Vector3:
	var direction: Vector2 = _im().last_direction if _im() else Vector2(0, -1)
	if direction == Vector2.ZERO:
		direction = Vector2(0, -1)
	return _cs().get_ground_target_position(self, direction, max_range)

## The default melee basic attack (the fallback both bodies use). Moved here
## from the planar controller so the globe body's combat entry point works.
func _create_basic_attack() -> Skill:
	var skill: Skill = Skill.new()
	skill.skill_name = "Strike"
	skill.skill_id = "strike"
	skill.skill_type = Skill.SkillType.MELEE
	skill.damage = 20
	skill.mana_cost = 0
	skill.cast_time = 0.0
	skill.cooldown = 1.0
	skill.animation_duration = 0.4
	skill.range = 2.5
	skill.hitbox_size = 1.5
	skill.allow_movement = true
	skill.allow_jumping = true
	skill.combo_chain = ["heavy_strike"]
	return skill

## Swing a skill's hitbox through CombatSystem (the Attack state and the
## globe body's combat entry point both call this). Moved here from the
## planar controller so the shared body carries the combat entry point.
func create_hitbox(skill: Skill, target = null, ground_pos: Vector3 = Vector3.ZERO) -> void:
	_cs().create_hitbox(self, skill, target, ground_pos)
