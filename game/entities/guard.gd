## Guard - NPC/enemy hybrid entity.
##
## To every player EXCEPT offenders, a Guard behaves like an NPCEntity:
## FRIENDLY relation, interactable, shows an NPC minimap marker. To a
## player on the watchlist, the SAME node is hostile and attacks.
##
## Why relation stays FRIENDLY globally: EntityService.is_enemy() reads
## the global relation, and flipping it would make every system (aggro
## scans, party checks, minimap, dialog) treat the guard as an enemy for
## everyone. Instead, hostility lives in the GuardAI watchlist -- the
## guard "sees" specific players as enemies without the world changing.
##
## The combat surface is inherited from Enemy (take_damage routes into
## the threat table and the AI), so fighting a guard works exactly like
## fighting any enemy: it fights back, remembers, and other guards join.
extends "res://entities/enemy.gd"

const GuardData = preload("res://core/schemas/guard_data.gd")
const GuardAI = preload("res://core/ai/guard_ai.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
# ModelData is Enemy's own const (inherited): a second preload here is a
# duplicate member, which the parser refuses.

var guard_data = null   # GuardData
var _guard_ai = null    # GuardAI child (also reachable via _ai on Enemy)
var _guard_downed := false      # True between 0 HP and the post respawn.
## Handle on the respawn clock's pending return (see _schedule_post_respawn).
var _guard_respawn_handle: int = -1
## Signature of the watch gear currently attached (see ensure_watch_gear).
var _watch_gear_sig: String = ""


func _ready() -> void:
	# Enemy._ready sets relation = HOSTILE and entity_type = ENEMY; a
	# guard's world-facing identity is the NPC face, so overwrite after.
	super._ready()
	entity_type = EntityType.NPC
	relation = Relation.FRIENDLY
	# The plate was stamped by Enemy._ready while this body still claimed the
	# hostile face, so it wore the enemy ink (salmon) with a level bracket --
	# louder than the guard's own body in the 800x450 night frame. Restamp now
	# that the body's face is its own; the kind law re-reads it (floating_name).
	FloatingName.ensure(self, FloatingName.compose_text(display_name, level), "npc")
	# A guard with no mounted body is a blue capsule standing in the plaza.
	# The mount happens in Enemy._ready (through _resolve_model below); a
	# guard that still has none says WHY, once, instead of looking finished.
	if _model_data_cache == null:
		GameLog.warn("Guard: %s keeps its placeholder body (%s)" % [display_name, _model_refusal()])
	# THE WATCH DRESS (round 12): the guard's own procedural gear, mounted on
	# the body root after Enemy._ready has finished the model mount and scale.
	ensure_watch_gear()


## The guard's model record comes from GuardData, not EnemyData.
##
## Enemy._ready mounts through `_resolve_model()`, which reads
## `enemy_data.model_id` -- and a guard carries GuardData, so that field is
## null and the resolver answered null for every guard. Overriding the ONE
## resolver is enough: the mount, the placeholder hide and the LOD chain are
## the shared Enemy path, so a guard's body behaves like any other actor's.
func _resolve_model() -> ModelData:
	if _model_data_cache != null:
		return _model_data_cache
	if guard_data == null or String(guard_data.model_id).is_empty() or DataService == null:
		return null
	_model_data_cache = DataService.get_model(String(guard_data.model_id))
	if _model_data_cache == null:
		GameLog.warn("Guard: model_id not found: " + String(guard_data.model_id))
	return _model_data_cache


## Why this guard draws no model, BY NAME; "" when it does.
func _model_refusal() -> String:
	if guard_data == null:
		return "no GuardData"
	if String(guard_data.model_id).is_empty():
		return "GuardData authors no model_id"
	return "model record '%s' is missing" % String(guard_data.model_id)


## ============================================================================
## THE WATCH DRESS (round 12): the town guard's procedural gear.
##
## The shared village-watch body (scripts/gen_guard_model.py) carries the bare
## iron plate, one olive tabard and a round shield on the back. Every town
## watch, house guard and gate watch looked the same. The gear below dresses
## that silhouette as distinct worn parts -- pauldrons with rim trim, a layered
## tabard and cloak with the watch's own faction stripe, a belt kit (buckle,
## pouch, lantern on its hook), a kite shield (rim, face, point, heraldic
## stripe, boss) and a polearm (spear or halberd, seeded per guard, with a
## steel collar and ferrule).
##
## The law is pure and deterministic: `watch_seed` folds the guard's identity
## into one integer, `watch_palette` maps the watch group to its colours,
## `watch_polearm` picks the weapon, `watch_gear_plan` is the whole part list,
## and `build_watch_gear` turns the plan into MeshInstance3D children under one
## `WatchGear` parent, then folds them per colour (DressMerge: one draw and one
## material per colour; no colliders, no lights, no scale/facing change to the
## body). The plan part names are labels only, never node handles.
## ============================================================================

const WATCH_GEAR_NAME: String = "WatchGear"
const WATCH_BODY_HEIGHT_M: float = 1.72
const WATCH_MAX_MESHES: int = 30

const WATCH_IRON: Color = Color(0.20, 0.205, 0.215, 1.0)
const WATCH_STEEL: Color = Color(0.36, 0.365, 0.38, 1.0)
const WATCH_BRASS: Color = Color(0.72, 0.60, 0.30, 1.0)
const WATCH_LEATHER: Color = Color(0.13, 0.11, 0.085, 1.0)
const WATCH_LEATHER_DARK: Color = Color(0.075, 0.068, 0.060, 1.0)
const WATCH_WOOD: Color = Color(0.19, 0.14, 0.095, 1.0)
const WATCH_LAMP: Color = Color(1.0, 0.72, 0.34, 1.0)

## Faction swatches: [stripe, trim] per watch family.
const WATCH_PALETTES: Dictionary = {
	"haven": [Color(0.20, 0.42, 0.24), Color(0.78, 0.63, 0.26)],
	"capitol": [Color(0.62, 0.14, 0.18), Color(0.82, 0.68, 0.34)],
	"gate": [Color(0.18, 0.30, 0.48), Color(0.72, 0.64, 0.42)],
	"house": [Color(0.42, 0.16, 0.26), Color(0.70, 0.56, 0.36)],
	"arena": [Color(0.55, 0.36, 0.12), Color(0.70, 0.20, 0.16)],
}
const WATCH_PALETTE_ORDER: Array[String] = ["haven", "capitol", "gate", "house", "arena"]

## One finish per fixed watch colour: the gear shares ONE material per colour
## (one draw per colour after the fold), so every iron part is the same iron,
## every steel part the same steel. Palette colours (stripe, trim, cloth,
## cloth_dark) take their finish from the first plan part that wears them.
const WATCH_FINISH: Dictionary = {
	WATCH_IRON: Vector2(0.40, 0.52),
	WATCH_STEEL: Vector2(0.68, 0.34),
	WATCH_BRASS: Vector2(0.70, 0.34),
	WATCH_LEATHER: Vector2(0.0, 0.90),
	WATCH_LEATHER_DARK: Vector2(0.0, 0.88),
	WATCH_WOOD: Vector2(0.0, 0.80),
	WATCH_LAMP: Vector2(0.0, 0.40),
}


## Which faction palette a watch group wears; "" when the group is unknown.
static func watch_family(watch_group: String) -> String:
	var g: String = watch_group.to_lower()
	if g.contains("capitol") or g.contains("capital") or g.contains("nexus"):
		return "capitol"
	if g.contains("gate"):
		return "gate"
	if g.contains("house") or g.contains("owner") or g.contains("personal"):
		return "house"
	if g.contains("arena"):
		return "arena"
	if g.contains("haven") or g.contains("village"):
		return "haven"
	return ""


## Deterministic integer seed for one guard identity.
static func watch_seed(entity_id: String, display_name: String, watch_group: String) -> int:
	var key: String = "%s|%s|%s" % [entity_id, display_name, watch_group]
	return absi(key.hash())


## The polearm a seed carries: "spear" or "halberd".
static func watch_polearm(seed: int) -> String:
	return "halberd" if ((absi(seed) >> 3) & 1) == 1 else "spear"


static func _watch_cloth(stripe: Color) -> Color:
	return Color.from_hsv(stripe.h, clampf(stripe.s * 0.68, 0.12, 0.82), clampf(stripe.v * 0.58, 0.12, 0.62), 1.0)


## The colours one watch wears. Known groups keep a fixed faction swatch;
## an unknown group picks a swatch deterministically from the seed+group.
static func watch_palette(watch_group: String, seed: int) -> Dictionary:
	var fam: String = watch_family(watch_group)
	var base: Array = []
	if fam != "":
		base = WATCH_PALETTES[fam]
	else:
		var h: int = absi(seed + watch_group.hash())
		base = WATCH_PALETTES[WATCH_PALETTE_ORDER[h % WATCH_PALETTE_ORDER.size()]]
	var stripe: Color = base[0]
	var trim: Color = base[1]
	var cloth: Color = _watch_cloth(stripe)
	var cloth_dark: Color = Color.from_hsv(cloth.h, cloth.s, clampf(cloth.v * 0.72, 0.08, 0.75), 1.0)
	return {"family": fam, "stripe": stripe, "trim": trim, "cloth": cloth, "cloth_dark": cloth_dark}


static func _gear_box(name: String, size: Vector3, pos: Vector3, colour: Color, rot: Vector3 = Vector3.ZERO, metallic: float = 0.0, roughness: float = 0.85, emission: float = 0.0) -> Dictionary:
	return {"name": name, "shape": "box", "size": size, "pos": pos, "rot": rot, "colour": colour, "metallic": metallic, "roughness": roughness, "emission": emission}


static func _gear_cyl(name: String, radius: float, height: float, pos: Vector3, colour: Color, top_radius: float = -1.0, rot: Vector3 = Vector3.ZERO, metallic: float = 0.0, roughness: float = 0.85) -> Dictionary:
	return {"name": name, "shape": "cyl", "size": Vector3(radius, height, top_radius), "pos": pos, "rot": rot, "colour": colour, "metallic": metallic, "roughness": roughness, "emission": 0.0}


static func _gear_sphere(name: String, radius: float, pos: Vector3, colour: Color, metallic: float = 0.0, roughness: float = 0.85) -> Dictionary:
	return {"name": name, "shape": "sphere", "size": Vector3(radius, radius * 1.6, 0.0), "pos": pos, "rot": Vector3.ZERO, "colour": colour, "metallic": metallic, "roughness": roughness, "emission": 0.0}


## The whole watch gear part plan. Coordinates are ModelRoot-local metres:
## +X is the guard's right, +Y is up from the soles, +Z is the guard's own
## forward (ModelRoot carries the half turn that faces the entity -Z).
## Every part name is a unique plan label (node names are auto-generated: the
## builder folds the parts per colour).
static func watch_gear_plan(seed: int, watch_group: String) -> Array:
	var pal: Dictionary = watch_palette(watch_group, seed)
	var stripe: Color = pal["stripe"]
	var trim: Color = pal["trim"]
	var cloth: Color = pal["cloth"]
	var cloth_dark: Color = pal["cloth_dark"]
	var parts: Array = []

	# --- pauldrons with rim trim (layered over the body's bare iron caps) ---
	parts.append(_gear_box("PauldronL", Vector3(0.21, 0.11, 0.27), Vector3(-0.325, 1.315, 0.0), WATCH_IRON, Vector3(0.0, 0.0, 0.20), 0.35, 0.55))
	parts.append(_gear_box("PauldronR", Vector3(0.21, 0.11, 0.27), Vector3(0.325, 1.315, 0.0), WATCH_IRON, Vector3(0.0, 0.0, -0.20), 0.35, 0.55))
	parts.append(_gear_box("PauldronRimL", Vector3(0.235, 0.035, 0.29), Vector3(-0.345, 1.255, 0.0), trim, Vector3(0.0, 0.0, 0.20), 0.55, 0.38))
	parts.append(_gear_box("PauldronRimR", Vector3(0.235, 0.035, 0.29), Vector3(0.345, 1.255, 0.0), trim, Vector3(0.0, 0.0, -0.20), 0.55, 0.38))

	# --- tabard and cloak with the faction stripe ---
	parts.append(_gear_box("Tabard", Vector3(0.31, 0.62, 0.022), Vector3(0.0, 0.94, 0.168), cloth, Vector3.ZERO, 0.0, 0.92))
	parts.append(_gear_box("TabardStripe", Vector3(0.07, 0.60, 0.012), Vector3(0.0, 0.94, 0.184), stripe, Vector3.ZERO, 0.0, 0.88))
	parts.append(_gear_box("Cloak", Vector3(0.46, 0.74, 0.035), Vector3(0.0, 0.87, -0.185), cloth_dark, Vector3(0.06, 0.0, 0.0), 0.0, 0.94))
	parts.append(_gear_box("CloakStripe", Vector3(0.075, 0.70, 0.014), Vector3(0.0, 0.86, -0.208), stripe, Vector3(0.06, 0.0, 0.0), 0.0, 0.90))
	parts.append(_gear_box("CloakHem", Vector3(0.47, 0.055, 0.042), Vector3(0.0, 0.515, -0.226), trim, Vector3(0.06, 0.0, 0.0), 0.25, 0.65))

	# --- belt kit: outer belt, buckle, pouch, lantern hook + lantern ---
	parts.append(_gear_box("Belt", Vector3(0.42, 0.075, 0.28), Vector3(0.0, 0.715, 0.0), WATCH_LEATHER_DARK, Vector3.ZERO, 0.0, 0.88))
	parts.append(_gear_box("BeltBuckle", Vector3(0.085, 0.06, 0.025), Vector3(0.0, 0.715, 0.148), WATCH_BRASS, Vector3.ZERO, 0.7, 0.32))
	parts.append(_gear_box("BeltPouch", Vector3(0.11, 0.14, 0.10), Vector3(-0.225, 0.66, 0.03), WATCH_LEATHER, Vector3.ZERO, 0.0, 0.90))
	parts.append(_gear_box("LanternHook", Vector3(0.16, 0.028, 0.028), Vector3(0.29, 0.725, 0.05), WATCH_BRASS, Vector3.ZERO, 0.7, 0.35))
	parts.append(_gear_cyl("LanternChain", 0.009, 0.06, Vector3(0.365, 0.685, 0.05), WATCH_STEEL, -1.0, Vector3.ZERO, 0.6, 0.40))
	parts.append(_gear_box("LanternCap", Vector3(0.095, 0.025, 0.095), Vector3(0.365, 0.647, 0.05), WATCH_IRON, Vector3.ZERO, 0.4, 0.50))
	parts.append(_gear_box("LanternGlow", Vector3(0.068, 0.075, 0.068), Vector3(0.365, 0.597, 0.05), WATCH_LAMP, Vector3.ZERO, 0.0, 0.40, 1.4))
	parts.append(_gear_box("LanternBase", Vector3(0.088, 0.022, 0.088), Vector3(0.365, 0.548, 0.05), WATCH_IRON, Vector3.ZERO, 0.4, 0.50))

	# --- kite shield carried on the left arm (rim, face, point, stripe, boss) ---
	var shield_z: float = 0.20
	parts.append(_gear_box("ShieldRim", Vector3(0.48, 0.48, 0.022), Vector3(-0.44, 1.02, shield_z - 0.014), WATCH_IRON, Vector3.ZERO, 0.45, 0.50))
	parts.append(_gear_box("ShieldRimPoint", Vector3(0.355, 0.355, 0.022), Vector3(-0.44, 0.79, shield_z - 0.016), WATCH_IRON, Vector3(0.0, 0.0, PI * 0.25), 0.45, 0.50))
	parts.append(_gear_box("ShieldFace", Vector3(0.44, 0.44, 0.026), Vector3(-0.44, 1.02, shield_z + 0.004), WATCH_WOOD, Vector3.ZERO, 0.0, 0.80))
	parts.append(_gear_box("ShieldPoint", Vector3(0.315, 0.315, 0.026), Vector3(-0.44, 0.795, shield_z + 0.002), WATCH_WOOD, Vector3(0.0, 0.0, PI * 0.25), 0.0, 0.80))
	parts.append(_gear_box("ShieldStripe", Vector3(0.07, 0.56, 0.014), Vector3(-0.44, 0.87, shield_z + 0.024), stripe, Vector3.ZERO, 0.0, 0.85))
	parts.append(_gear_sphere("ShieldBoss", 0.06, Vector3(-0.44, 1.02, shield_z + 0.03), WATCH_STEEL, 0.7, 0.30))

	# --- polearm in the right hand: seeded spear or halberd, steel collar +
	# ferrule on either; set outboard of the body's own spear so the two never
	# z-fight.
	if watch_polearm(seed) == "halberd":
		parts.append(_gear_cyl("HalberdShaft", 0.024, 2.00, Vector3(0.41, 1.01, 0.12), WATCH_WOOD, -1.0, Vector3.ZERO, 0.0, 0.80))
		parts.append(_gear_cyl("HalberdCollar", 0.038, 0.065, Vector3(0.41, 2.015, 0.12), WATCH_STEEL, -1.0, Vector3.ZERO, 0.7, 0.35))
		parts.append(_gear_box("HalberdBlade", Vector3(0.19, 0.27, 0.045), Vector3(0.505, 2.02, 0.12), WATCH_STEEL, Vector3(0.0, 0.0, 0.18), 0.7, 0.32))
		parts.append(_gear_box("HalberdBeak", Vector3(0.14, 0.055, 0.045), Vector3(0.335, 2.06, 0.12), WATCH_STEEL, Vector3(0.0, 0.0, -0.30), 0.7, 0.35))
		parts.append(_gear_cyl("HalberdSpike", 0.032, 0.20, Vector3(0.41, 2.13, 0.12), WATCH_STEEL, 0.0, Vector3.ZERO, 0.7, 0.30))
		parts.append(_gear_cyl("HalberdFerrule", 0.032, 0.085, Vector3(0.41, 0.048, 0.12), WATCH_STEEL, 0.022, Vector3.ZERO, 0.7, 0.35))
	else:
		parts.append(_gear_cyl("SpearShaft", 0.024, 1.98, Vector3(0.41, 1.00, 0.12), WATCH_WOOD, -1.0, Vector3.ZERO, 0.0, 0.80))
		parts.append(_gear_cyl("SpearCollar", 0.038, 0.065, Vector3(0.41, 1.985, 0.12), WATCH_STEEL, -1.0, Vector3.ZERO, 0.7, 0.35))
		parts.append(_gear_cyl("SpearHead", 0.06, 0.24, Vector3(0.41, 2.135, 0.12), WATCH_STEEL, 0.0, Vector3.ZERO, 0.7, 0.30))
		parts.append(_gear_cyl("SpearFerrule", 0.032, 0.085, Vector3(0.41, 0.048, 0.12), WATCH_STEEL, 0.022, Vector3.ZERO, 0.7, 0.35))
	return parts


static func _watch_mesh(d: Dictionary) -> PrimitiveMesh:
	var shape: String = str(d["shape"])
	var s: Vector3 = d["size"]
	if shape == "box":
		var b := BoxMesh.new()
		b.size = s
		return b
	if shape == "cyl":
		var c := CylinderMesh.new()
		c.bottom_radius = s.x
		c.height = s.y
		c.top_radius = s.x if s.z < 0.0 else s.z
		c.radial_segments = 10
		c.rings = 1
		return c
	if shape == "sphere":
		var sp := SphereMesh.new()
		sp.radius = s.x
		sp.height = s.y
		sp.radial_segments = 10
		sp.rings = 5
		return sp
	return null


static func _watch_material(col: Color, metallic: float, roughness: float, emission: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "watch_%s" % col.to_html(false)
	m.albedo_color = col
	m.metallic = metallic
	m.roughness = roughness
	m.rim_enabled = true
	m.rim = 0.5
	m.rim_tint = 0.45
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emission
	return m


## Build one guard's watch gear under a single `WatchGear` Node3D. Pure and
## deterministic; materials are shared per colour (one per colour+emission) and
## the parts fold per colour, so a gear is ~11 draws carrying the plan's weight.
static func build_watch_gear(seed: int, watch_group: String) -> Node3D:
	var root := Node3D.new()
	root.name = WATCH_GEAR_NAME
	var kind: String = watch_polearm(seed)
	var pal: Dictionary = watch_palette(watch_group, seed)
	root.set_meta("watch_seed", seed)
	root.set_meta("watch_polearm", kind)
	root.set_meta("watch_family", pal["family"])
	root.set_meta("watch_stripe", pal["stripe"])
	root.set_meta("watch_trim", pal["trim"])
	var mats: Dictionary = {}
	for spec in watch_gear_plan(seed, watch_group):
		if not (spec is Dictionary):
			continue
		var d: Dictionary = spec
		var mi := MeshInstance3D.new()
		mi.mesh = _watch_mesh(d)
		if mi.mesh == null:
			mi.free()
			continue
		var col: Color = d["colour"]
		var emission: float = float(d["emission"])
		var key: String = "%s|%.2f" % [col.to_html(false), emission]
		if not mats.has(key):
			var fin: Vector2 = WATCH_FINISH.get(col, Vector2(float(d["metallic"]), float(d["roughness"])))
			mats[key] = _watch_material(col, fin.x, fin.y, emission)
		mi.material_override = mats[key]
		mi.position = d["pos"]
		mi.rotation = d["rot"]
		mi.layers = mi.layers | BodyFinish.BODY_LAYER
		mi.set_meta("watch_gear", true)
		root.add_child(mi)
	# THE DRESS FOLD: one draw and one material per colour. Only auto-named
	# leaves exist, so the merged nodes carry the whole plan's weight.
	DressMerge.merge_under(root)
	return root


func _watch_group_id() -> String:
	if guard_data != null and "watch_group" in guard_data:
		return str(guard_data.watch_group)
	return ""


func watch_gear_signature() -> String:
	return "%s|%s|%s" % [str(entity_id), str(display_name), _watch_group_id()]


## Create-or-refresh this guard's watch gear under ModelRoot (or under the
## guard itself when no model mounted). Idempotent for an unchanged identity.
func ensure_watch_gear() -> Node3D:
	var host: Node3D = get_node_or_null("ModelRoot") as Node3D
	if host == null:
		host = self
	var sig: String = watch_gear_signature()
	var existing: Node = host.get_node_or_null(WATCH_GEAR_NAME)
	if existing != null and existing is Node3D and _watch_gear_sig == sig:
		return existing as Node3D
	if existing != null:
		host.remove_child(existing)
		existing.queue_free()
	var gear: Node3D = build_watch_gear(watch_seed(str(entity_id), str(display_name), _watch_group_id()), _watch_group_id())
	gear.name = WATCH_GEAR_NAME
	host.add_child(gear)
	_watch_gear_sig = sig
	return gear


## This guard's attached watch gear, or null before the first install.
func watch_gear() -> Node3D:
	var host: Node3D = get_node_or_null("ModelRoot") as Node3D
	if host == null:
		host = self
	return host.get_node_or_null(WATCH_GEAR_NAME) as Node3D


## Attach a GuardAI configured from this guard's GuardData.
func attach_guard_ai(data = null) -> void:
	if data != null:
		guard_data = data
	var ai = GuardAI.new()
	ai.name = "GuardAI"
	attach_ai(ai)
	_guard_ai = ai
	if guard_data != null:
		ai.setup(guard_data)
		_apply_guard_data()


## Enemy reads its stats from EnemyData; guards carry GuardData instead,
## so mirror the shared combat fields onto the entity surface. Called
## after _ready, so the health component is updated in place.
func _apply_guard_data() -> void:
	if "level" in guard_data:
		level = int(guard_data.level)
	if "health" in guard_data and int(guard_data.health) > 0:
		max_health = int(guard_data.health)
		current_health = max_health
	if health_component != null:
		health_component.max_health = max_health
		health_component.current_health = current_health
	if "attack_power" in guard_data and int(guard_data.attack_power) > 0:
		stats["strength"] = max(1, int(guard_data.attack_power) / 2)
	# A changed watch group re-dyes and re-arms the gear (signature check).
	ensure_watch_gear()


## Guard-flavored report_offense passthrough (null-safe).
func report_offense(player_id: String, trigger: int, source_desc: String = "") -> void:
	if _guard_ai != null:
		_guard_ai.report_offense(player_id, trigger, source_desc)


## Interact: offenders get attacked on approach, everyone else gets the
## friendly NPC dialog path (base Entity interaction handles menus).
##
## The words are the ONE prompt shape every body speaks: the key hint the chord
## listener answers, then this body's own name. It answered a bare "Talk", so
## the HUD named neither the key nor the body standing in the plaza.
func get_interaction_prompt() -> String:
	var who := str(display_name).strip_edges()
	return "[E] Talk to %s" % who if who != "" else "[E] Talk"


## ---------------------------------------------------------------------------
## LAWFUL DURABILITY: downed at 0 HP, reform at the post. Lawful guards
## (town watch, house guards) are not loot/XP pinatas and never truly
## die: no loot roll, no kill XP (KillRewards also zeroes them), no
## despawn. Non-lawful guards (arena/event) use the normal death path.
## ---------------------------------------------------------------------------

func is_lawful_guard() -> bool:
	if guard_data == null:
		return true  # null data defaults to the durable guard behavior
	if "is_lawful" in guard_data:
		return bool(guard_data.is_lawful)
	return true


func respawn_delay() -> float:
	if guard_data != null and "respawn_delay" in guard_data:
		return float(guard_data.respawn_delay)
	return 30.0


## Downed guards are out of play: no steering, no attacks, no AI ticks.
## Standing guards regenerate out of combat (1%/s of max, small
## tick-friendly floor) so watch patrols are fresh for real offenders.
func _physics_process(delta: float) -> void:
	if _guard_downed:
		return
	super._physics_process(delta)
	_regen_if_out_of_combat(delta)


func _regen_if_out_of_combat(delta: float) -> void:
	if health_component == null or health_component.current_health >= health_component.max_health:
		return
	# In combat = AI has a live target or the threat table is non-empty.
	var in_combat := false
	if _guard_ai != null and "_target" in _guard_ai and _guard_ai._target != null \
			and is_instance_valid(_guard_ai._target):
		in_combat = true
	if not in_combat and "aggro_component" in self and aggro_component != null \
			and "_threat_table" in aggro_component and not aggro_component._threat_table.is_empty():
		in_combat = true
	if in_combat:
		return
	var amount := maxf(1.0, float(max_health) * 0.01) * delta
	health_component.current_health = mini(int(ceil(amount)) + health_component.current_health, health_component.max_health)
	health_component.health_changed.emit(health_component.current_health, health_component.max_health, int(ceil(amount)))


func take_damage(amount: int, source = null, damage_type: String = "physical", is_crit: bool = false) -> int:
	if _guard_downed:
		return 0  # downed guards are out of play until they reform
	var applied := super.take_damage(amount, source, damage_type, is_crit)
	if is_lawful_guard() and health_component != null \
			and health_component.current_health <= 0 and not _guard_downed:
		_become_downed()
	return applied


## Switch to the DOWNED state: alive-but-out-of-play, respawn scheduled.
func _become_downed() -> void:
	_guard_downed = true
	if health_component != null:
		health_component._is_dead = false
		health_component.current_health = 0
		health_component.health_changed.emit(0, health_component.max_health, 0)
	# The Enemy._ready wired health_depleted -> _on_died; with _is_dead
	# reset BEFORE the depleted emit fires (take_damage emits it when HP
	# crosses 0), _on_died's lawful branch intercepts it there too.
	_schedule_post_respawn()
	GameLog.info("Guard downed: %s (reforms at post in %.0fs)" % [display_name, respawn_delay()])


## Reform at the post after respawn_delay: full health, grudges kept
## (a downed guard does not forget who downed them).
func _schedule_post_respawn() -> void:
	var clock = get_node_or_null("/root/RespawnClock")
	if clock == null:
		GameLog.error("Guard: no RespawnClock -- %s stays down (post not reformed)" % display_name)
		return
	_guard_respawn_handle = clock.schedule("guard", respawn_delay(), _respawn_at_post,
		str(display_name))


func _respawn_at_post() -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_guard_downed = false
	if guard_data != null:
		position = guard_data.post_position
	if health_component != null:
		health_component.current_health = health_component.max_health
		current_health = health_component.max_health
		health_component.health_changed.emit(current_health, health_component.max_health, 0)
	if _guard_ai != null and _guard_ai.has_method("reset_combat"):
		_guard_ai.reset_combat()
	GameLog.info("Guard reformed at post: %s" % display_name)


## Kill credit: guard deaths broadcast so the watch knows one of theirs
## fell (future: bounty/notoriety escalation).
func _on_died() -> void:
	# Lawful guards go DOWNED at 0 HP instead (see take_damage); the
	# normal death path (loot, XP, despawn) never runs for them.
	if is_lawful_guard():
		if not _guard_downed:
			_become_downed()
		return
	if _guard_ai != null and guard_data != null and str(guard_data.watch_group) != "":
		GameLog.info("Guard %s of watch '%s' has fallen" % [display_name, guard_data.watch_group])
	super._on_died()
