## GlobeWorld - spherical-world scene root (prd-spherical-mvp.md S3).
## Builds the shell (visual sphere + sphere-shell collider), the player,
## the sun, and the arena gateway. The playable HUD is installed by the
## shared HudLayer.ensure_installed() init so every playable scene gets
## the same composition.
##
## S8 FLOATING ORIGIN: everything planet-bound (shell, streamed
## patches, surface pad) lives under world_root; the player is a direct
## child of this scene and stays near the world origin. When the player
## drifts past SHIFT_RADIUS, the whole planet is translated back around
## it (_maybe_shift_world). At planet scale ground support is a single
## re-anchored surface pad (see _build_surface_pad) - the megasphere
## SphereShape and face-scale patch trimeshes both degenerate at
## R = 20 km (measured, S8).
extends Node3D

const UIStyles = preload("res://ui/components/ui_styles.gd")

## Named collision bits (round 10): data/physics_layers/ LayerProfile.
const Layers = preload("res://core/schemas/layer_profile.gd")
## The shared visible-water builder (labs/prd-clipmap.md 11a): the world sea
## shell is a WaterKit call reading its `OceanVolume` declaration, the render
## twin of the swim law (the moon/underworld draw their water the same way).
const WaterKit = preload("res://core/world/water_kit.gd")
const SkyLaw = preload("res://core/world/sky_law.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")
const MaterialShare = preload("res://core/world/material_share.gd")
## The main world's sea declaration: the visible shell and the swim law read
## ONE `OceanVolume` (data/oceans/ocean_sundered_sea.tres).
const SEA_VOLUME_ID: String = "ocean_sundered_sea"

## Runtime autoload lookups (script-mode-safe; the bare identifiers fail
## to compile when autoloads are absent -- same law as the player bodies).
func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _im() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InputManager")) if tree and tree.root else null

func _sign() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SignService")) if tree and tree.root else null

const PLAYER_SKIN: float = 1.0
## Visual shell sits slightly above the collider to avoid z-fighting.
const SKIN_THICKNESS: float = 0.5
## Configurable planet scale: `synmergia/world/planet_radius` (meters).
## Default 100 = the prototype globe; 20000 = the v1 planet scale
## (prd.md). S8 probe verifies systems at both scales.
const PLANET_RADIUS_SETTING: String = "synmergia/world/planet_radius"
## S8: keep in sync with globe_clipmap.TILE_LIFT (0.52) --
## the walk surface sits this far above the base shell. (Constant
## mirrored rather than preloaded to keep the scene's load order
## simple.)
const TILE_LIFT: float = 0.52
## The atlas frame: a zone's place on the world sphere, the same book the
## regional overlays project. Read for world-boss scheduling, so a boss with
## no authored local point lands on its zone's GROUND and not at the core.
const RegionPins = preload("res://core/world/region_pins.gd")
## S8: shells larger than this cannot resolve a 1 m body contact
## (the S8 stall threshold note lives in _build_shell/_surface_lift).
## S8 surface pad geometry: curved disc, outer ring radius in meters
## and ring segment count. Local shape coordinates stay <= PAD_RADIUS
## (physics needs SMALL shape coordinates); the pad hugs the sphere
## via the exact sagitta per ring.
const PAD_RADIUS: float = 64.0
const PAD_SEGMENTS: int = 16
## Terrain-conforming pad grid: radial rings from centre to PAD_RADIUS.
## The flat disc could not follow the walk surface, so on rolling ground
## the body's flat contact plane stood proud of the next rise and stopped
## it dead (the "invisible wall" report). The terrain pad bakes the walk
## height at every vertex instead, so collision and the generated ground
## are the same law.
const PAD_RINGS: int = 8
const SPAWN_LAT_DEG: float = 0.0
const SPAWN_LON_DEG: float = 0.0
const WALK_SECONDS: float = 30.0
## ~40% of a full equator lap at 6 m/s on a 100 m sphere.
const WALK_DISTANCE_METERS: float = 250.0

var planet_radius: float = 100.0
## S8: the shell's CollisionShape3D, always disabled (the megasphere
## cannot support a body); the re-anchored surface pad is physics truth.
var shell_col: CollisionShape3D
## S8: the planet-scale ground collider, re-anchored under the player
## every physics frame (null at prototype scale; see _build_surface_pad).
var surface_pad: StaticBody3D
## Terrain pad shape (planet scale only): rebuilt every physics frame from
## the walk-surface law under the player. Local coords are <= PAD_RADIUS;
## local +Y is the walk-surface height above planet_radius at that offset.
var _pad_shape: ConcavePolygonShape3D
## Direction the terrain pad shape was last baked at (rebuild throttle:
## the shape only follows when the player has moved a few metres).
var _pad_built_dir: Vector3 = Vector3.ZERO
## S8: how many floating-origin rebases have run (probe observability).
var scene_shift_count: int = 0
## S8 FLOATING ORIGIN: everything that lives on the planet (shell,
## streamed patches, probe markers) is a child of this node. When the
## player drifts past SHIFT_RADIUS from the world origin, the whole
## world root is translated by -player_offset so the player re-lands
## near the origin and every float32 transform stays small.
var world_root: Node3D
## World-space position of the planet center == world_root.position
## (the planet is centered on the world root by construction).
var planet_center: Vector3 = Vector3.ZERO
## S8: how far the player may drift from the world origin before the
## world is shifted back. 1500 m is comfortably inside the measured
## stall threshold (~2 km walks free, ~5 km degraded).
const SHIFT_RADIUS: float = 1500.0

## S5: when true the ground visual is STREAMED (the sphere StaticBody
## stays the physics truth either way).
var stream_terrain: bool = true

## THE RENDERER (clipmap round): the player-centred polar clipmap is the
## SOLE terrain renderer. The legacy icosa face-patch streamer was retired
## once the clipmap proved out at every scale; this setting is kept only as
## a compatibility read (a stale pin is warned about, then ignored).
const TERRAIN_RENDER_SETTING: String = "synmergia/world/terrain_render"
var terrain_render: String = "clipmap"

## WATER (terrain arc): at planet scale the scene paints a water shell
## at the terrain sea line (TerrainGen.sea_level). The shell is visual
## only -- the floor is the displaced terrain itself (the ocean depth
## law: the sea floor IS the ground law, no second collision truth).
const WATER_ON: bool = true
## The sea shell's tessellation (see _build_water: chord sag 1.5 m at 20 km).
const SEA_SHELL_SEGMENTS: int = 384
const SEA_SHELL_RINGS: int = 192
var water_body: MeshInstance3D = null
## THE LIVE SEA SUN (labs/prd-terrain-aaa.md 3.7): the shell material and the
## last sun direction pushed into it, so _push_sea_sun only writes when the
## day clock actually moved the sun.
var _sea_mat: ShaderMaterial = null
var _sea_sun_last: Vector3 = Vector3.ZERO

## The active ground renderer (GlobeClipmap); untyped -- preload-by-path
## pattern. Exposes update/build_all/ground_meshes/pending_jobs etc.
var clipmap

## The touch HUD's look handler, kept as one Callable so _setup_touch_hud is
## idempotent: a fresh lambda is a DIFFERENT Callable and would connect twice.
var _touch_look_handler: Callable = Callable()
var player  # GlobeWorldPlayer; untyped on purpose - set_script + dynamic
# dispatch keeps this scene free of parse-time class_name dependencies.

## Round 22: readable-seat arrival. EXPLORE objectives that target a readable
## list (landmark hooks and the Home Ring walk) credit when the player stands
## at that readable's seat; throttled so the scan stays cheap.
var _readable_arrival_accum: float = 0.0
const READABLE_ARRIVAL_TICK_S: float = 0.25
const READABLE_ARRIVAL_REACH_M: float = 12.0

## Predictive prefetch arming (idempotent): flips once the local body
## carries an identity, so the flora layer starts warming the predicted
## next canonical chunk.
var _prefetch_armed: bool = false

## PLANAR-RETIREMENT STEP 2: the globe's wildlife. One record per
## scene-placed enemy so a kill rebuilds it at its spawn point after
## EnemyData.respawn_time (ported from world_playable's SceneSpawn law).
class GlobeSpawn:
	var template_id: String = ""
	var display_name: String = ""
	var level: int = 1
	var spawn_position: Vector3 = Vector3.ZERO
	var respawn_time: float = 60.0
	var entity_id: String = ""
	var respawn_pending: bool = false

## The spawn roster is AUTHORED CONTENT now (#192): this scene carries no
## batch table. `data/world_content/world_content_<world>.tres` names the
## world's wildlife -- (template_id, bearing_deg, reach_rad), placed on the
## spawn plaza's tangent frame via the town-NPC walk law -- and a world with no
## record places none and says so by name. A literal here was a second roster
## wearing a default's clothes; there is deliberately no fallback copy.
var _globe_spawns: Array[GlobeSpawn] = []

## THE ZONE SPAWN RUNG (the world's own placement rung): a proximity
## roster built from data/spawn_tables/*.tres. The ZoneSpawner decides
## which authored entries are live for the tracked players; this scene
## does the node work (build/free bodies, keep the respawn records).
## Anchors: most tables ride the spawn frame; a far landmass (the pans,
## the island) passes its own world dir so its bearing/reach is honest.
const ZoneSpawnerRef = preload("res://core/world/zone_spawner.gd")
var _zone_spawner = null
## key -> Array of the live bodies for one spawn entry.
var _zone_bodies: Dictionary = {}
## Throttle: the roster reconciles a few times a second, not every tick.
var _zone_spawn_accum: float = 0.0
const ZONE_SPAWN_TICK_S: float = 0.5

## PLANAR-RETIREMENT STEP 3: the town watch. The roster is AUTHORED
## CONTENT (#192): `guards` in data/world_content/world_content_<world>.tres
## names (GuardData id, bearing_deg, reach_rad) on the spawn tangent frame --
## an ANGLE, not the metres this constant used to carry, because eleven metres
## is a different fraction of Synmergia than of the moon. Guards are created
## from their GuardData (the planar scene's authored guards), given a GuardAI
## brain + EntityService registration, and posted at their spawn point (the
## return-to-post law needs a REAL post, so the loaded GuardData is duplicated
## before its post_position is stamped).
## The Ascent + the dev Moon Gate stand a short walk from the plaza, on
## their own bearings clear of the Concord props (door -40, stone 40)
## and the village belt (ankh -150, moongate -110, boutstones 120).
## THE STRUCTURAL ROWS ARE THE RECORD (#192, slice 3). The two transit gates,
## the dungeon portal and the demo housing plot used to be four constants here,
## each naming a node, a label, a target world and a metre reach. They are
## `structures` rows in data/world_content/world_content_<world>.tres now, and
## `_structure_rows(kind)` refuses by name when its kind has no row -- there is
## no literal placement left to fall back to.
const GLOBE_ZONE_ID: String = "zone_village_center"

## S14-web: the playable HUD. Kept as a thin wrapper for back-compat:
## the real install is the shared HudLayer.ensure_installed() init
## (feedback #5 -- one cohesive playable-HUD system loaded the same way
## on every playable scene).
var hud: CanvasLayer = null
## Spawn-truth throttle (round 7, item 4): the on-screen lat/lon/
## height line refreshes twice a second, not every physics tick.
var _truth_accum: float = 0.0
var _boot_start_ms: int = 0

## THE CORE-STEP RECEIPT (BOOT_TRACE=1): one gated line after each
## core attach, so the ready-wall's cost has a NAME per step -- the
## wall the game-side overlay legally hides behind is exactly this.
func _bt(label: String) -> void:
	if OS.get_environment("BOOT_TRACE") == "1":
		print("[boottrace] %s @ %d ms" % [label, Time.get_ticks_msec() - _boot_start_ms])

## The truth line itself (built into the playable HUD CanvasLayer).
var _truth_label: Label = null


func _ready() -> void:
	_boot_start_ms = Time.get_ticks_msec()
	# The canon radius comes from world_main.tres (20000, the v1 planet
	# scale); the project setting must match it (AGENTS data law: the
	# .tres is the declaration). The 100 m prototype is a TEST scale --
	# probes pin it explicitly; the shipped game boots the real planet
	# (terrain heightfield, ocean, island -- all planet-scale systems).
	planet_radius = float(ProjectSettings.get_setting(PLANET_RADIUS_SETTING, 20000.0))
	# S8 floating origin: planet-bound content lives under world_root.
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	# The home destination root: the conjured worlds' return gates resolve
	# "main" from this group and their scope swap reparents the visitor
	# under THIS node, so MoonGate._adapt_visitor reaches this scene's
	# receive_visitor (the way home).
	world_root.add_to_group("world_root_main")
	add_child(world_root)
	_build_shell()
	_bt("shell")
	_build_surface_pad()
	_bt("pad")
	_install_world_backend()
	_bt("backend")
	# WORLD BOSS PLACEMENT is grounded BEFORE the renderer switch: a headless
	# or stream-less host runs the same scene and must answer too (the scene
	# is loaded in EVERY mode -- drawing is the only thing headless omits).
	_install_zone_spawn_points()
	_install_presolve_props()
	_install_authored_harvest()
	_build_rivers()
	_bt("rivers")
	_bt("presolve")
	_build_sun()
	_build_sky_sun()
	_build_sky_moon()
	_build_sky_signs()
	_bt("sky")
	# Clipmap FIRST: the player spawn height rides the terrain law
	# (walk surface at the spawn direction), so the ground must exist
	# before the boot lands on it.
	_setup_clipmap()
	_bt("clipmap")
	_build_water()
	_bt("water")
	_install_harvest_view()
	_bt("harvest-view")
	# THE PLAYABLE-FIRST BOOT (the loading-speed round law): the
	# game-side "Loading world..." overlay can only hide AFTER _ready
	# returns, and the POI/NPC builds cost seconds per attach on wasm
	# -- every synchronous stretch froze the spinner AND the frame
	# loop, which is the whole 3-minute hang. So the boot core stops
	# at PLAYABLE (spawn-ground clipmap + player + planet wiring +
	# HUD), and the ensuite builds ride the frame-by-frame boot waves
	# below, after the overlay is already down.
	_build_player()
	_bt("player")
	planet_center = world_root.position
	player.planet_center = planet_center
	_register_player()
	_bt("player-register")
	# THE OPENING STATE IS NOT CONTENT. The starter grant used to be the 16th
	# boot wave, so a new hero read "No quest tracked" for the whole time the
	# world took to dress -- measured 2026-12-09: the tracker filled at t+8 s
	# on a fast boot and was still empty in the 04:38 frame, because the wave
	# ran 41.9 s after ready. It runs HERE, before the HUD is built, so the
	# tracker's first paint already names the quest. The wave below stays as
	# an idempotent retry (it skips a quest the hero already holds).
	_accept_starter_quests()
	_bt("starter-quests")
	_install_hud()
	_setup_touch_hud()
	_bt("hud")
	# SPAWN TRUTH (play-test round 7, item 4): the Android reporter
	# cannot read GameLog, so the boot/terrain truth also lives ON
	# SCREEN -- one small line, top-right of the playable HUD: lat/lon,
	# ground height, sea line. The next "I spawned on the ocean" report
	# settles WHERE and WHETHER with one glance (WET vs dry). Built
	# HERE, after _install_hud(): _build_player runs before the HUD
	# exists, and the line parents into it.
	_build_spawn_truth()
	_bt("spawn-truth")
	# THE BOOT WAVES: POIs, NPCs, decor + ambience land frame-by-frame
	# AFTER the scene is current -- the overlay is down, the player
	# stands on law terrain, and the world fills in visibly, like the
	# LOD streams beside it.
	# The door's readiness flag (AgentDriver._world_ready): set until the last
	# wave lands, so an agent waits instead of acting into a half-built world.
	set_meta("boot_waves_pending", true)
	_boot_waves()


## THE DECLARED CONTENT MANIFEST (planar-retirement Step 4). This is the
## globe's content list, ONCE -- the ordered families the world hosts.
## The WorldContentBuilder runs it and reports any declared family with
## no builder LOUD, so "the globe is missing X" can never ship silently
## again (the drift that produced the planar-retirement debt).
const CONTENT_MANIFEST: Array = [
	"arena_gateway",
	"starter_village",
	"capitol_monolith",
	"pans_monolith",
	"biome_landmark",
	"pans_ferry",
	"sundered_barque",
	"garden_binder",
	"town_npcs",
	"hub_readables",
	"wildlife",
	"zone_spawns",
	"transit_gates",
	"town_watch",
	"dungeon_portal",
	"housing",
	"starter_quests",
	"concord_loop",
	"blessed_marks",
	"ambience",
]

## The declared content driver (built in _boot_waves; the receipt reads
## its report to prove every declared family is backed by a builder).
var content_builder = null

## THE BOOT WAVES (the loading-speed round): the world's ensuite
## builds land across frames after the playable core, each wave a
## frame apart (the wasm main thread gets its render budget back
## every frame) and each attach tree-guarded so a scene swap or
## teardown mid-wave can never touch a dying tree.
##
## PLANAR-RETIREMENT STEP 4: the wave list is no longer a bare inline
## array -- the globe DECLARES CONTENT_MANIFEST and registers one
## builder per family on a WorldContentBuilder; the builder runs the
## manifest in declared order and reports any family left without a
## builder. The declaration is the single source of truth for what the
## globe contains.
func _boot_waves() -> void:
	var builder = load("res://core/world/world_content_builder.gd").new()
	builder.declare(CONTENT_MANIFEST)
	builder.add_family("arena_gateway", _build_arena_gateway)
	builder.add_family("starter_village", _build_starter_village)
	builder.add_family("capitol_monolith", _build_capitol_monolith)
	builder.add_family("pans_monolith", _build_pans_monolith)
	builder.add_family("biome_landmark", _build_biome_landmarks)
	builder.add_family("pans_ferry", _build_pans_ferry)
	builder.add_family("sundered_barque", _build_sundered_barque)
	builder.add_family("garden_binder", _install_garden_binder)
	builder.add_family("town_npcs", _build_town_npcs)
	builder.add_family("hub_readables", _build_hub_readables)
	builder.add_family("wildlife", _build_globe_enemies)
	builder.add_family("zone_spawns", _load_zone_spawn_tables)
	builder.add_family("transit_gates", _build_globe_gates)
	builder.add_family("town_watch", _build_globe_guards)
	builder.add_family("dungeon_portal", _build_globe_portal)
	builder.add_family("housing", _build_globe_housing)
	builder.add_family("starter_quests", _accept_starter_quests)
	builder.add_family("concord_loop", _build_concord_loop)
	builder.add_family("blessed_marks", _setup_blessed_marks)
	builder.add_family("ambience", _setup_ambience)
	content_builder = builder
	# THE GAP GATE: a declared family with no builder is logged LOUD
	# before the waves even run (the declaration and the placement
	# must agree; a mismatch is a code error, not a lore choice).
	var missing: Array = builder.missing_builders()
	if not missing.is_empty():
		_log_backend("error", "GlobeWorld: content manifest declares %s with NO builder -- the world would ship a gap" % str(missing))
	for family in builder.manifest():
		await get_tree().process_frame
		if not is_inside_tree() or is_queued_for_deletion():
			return
		## THE BOOT-WAVE RECEIPT (the loading-speed round's meter): one
		## gated line per wave attach, so the probe (and the owner's own
		## GameLog watch) can see the world filling in AFTER the overlay
		## is already down.
		if OS.get_environment("BOOT_TRACE") == "1":
			print("[bootwave] + %s (%d ms after ready)" % [str(family), Time.get_ticks_msec() - _boot_start_ms])
		builder.build_one(family)
	## STATIC MATERIAL SHARE + SHADOW TRIM (T096): the world is fully built, so
	## every static draw that mints a private copy of a material another draw
	## already holds now points at ONE instance (the full-state match and the
	## dynamic-owner exclusions live in MaterialShare), and transparent /
	## unshaded / near-black emitter draws stop paying a shadow pass. Both are
	## idempotent and report into metas so the probe and the perf bill can read
	## the boot receipt without a second walk.
	set_meta("material_share", MaterialShare.dedupe_under(world_root))
	set_meta("shadow_trim", MaterialShare.trim_shadow_casters(self))
	## THE WAVES-DONE STAMP: the probe reads this meta as the honest
	## "world is fully dressed" moment; a meta ABSENT after 90 s is the
	## environment verdict (old boots carry no stamp at all).
	set_meta("boot_waves_done_ms", int(Time.get_ticks_msec() - _boot_start_ms))
	remove_meta("boot_waves_pending")


## THE AUTHORED TERRAFORM (data-driven, backend-seam-first): the
## world's WorldData declares `terrain_backend_id` -- which authored
## heightfield legally reshapes THIS world's raw land. Empty = the
## natural analytic law (no declaration, no install). THE CLIPMAP
## MUST SEE IT: install BEFORE _setup_clipmap() reads its first
## height, so patch 0 renders the authored world, not a two-frame
## flash of the natural one. The id resolves through the BACKEND
## REGISTRY (terrain backends class_name map); an unknown id is a
## DATA error and logs loud (fail the lore, not the boot -- the
## natural law still renders and the world stays playable).
func _install_world_backend() -> void:
	var wd = _world_data()
	# THE PAVING IS INSTALLED BEFORE ANY TERRAIN READ: the world declares its
	# plaza flat (WorldData.plaza_flat_ang / plaza_flat_full_ang); 0 keeps the
	# natural law. This runs before the backend and before the boot waves build
	# the village, so the seat law and the flatten law read the same paving.
	if wd != null:
		var GenFlat = load("res://scenes/worlds/terrain_gen.gd")
		GenFlat.install_plaza_flat(float(wd.plaza_flat_ang), float(wd.plaza_flat_full_ang))
	if wd == null or str(wd.terrain_backend_id).is_empty():
		return
	var ids := str(wd.terrain_backend_id)
	var script_path := "res://scenes/worlds/backend_%s.gd" % ids
	if not ResourceLoader.exists(script_path):
		_log_backend("error", "world '%s' declares terrain_backend_id '%s' -- no res://scenes/worlds/backend_%s.gd. Natural law renders; fix the declaration or ship the backend." % [wd.id, ids, ids])
		return
	var backend_script = load(script_path)
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	Gen.install_terrain_backend(Callable(backend_script, "field"))
	_log_backend("info", "authored terrain backend '%s' installed for world '%s' (the strait is real)" % [ids, wd.id])


## PRESOLVE PROPS (perf-bridge Facet 3, live consumer): install the
## committed prop artifact (data/presolve/props_<world>.txt, emitted offline
## by srv/julia-bridge/prop_presolve.jl) so the frame skips the PCG32
## derive. PresolveProps VALIDATES the artifact against the live law before
## installing; a mismatch keeps the analytic law. Silent when the world has
## no artifact -- that is the normal case for authored/experimental worlds.
func _install_presolve_props() -> void:
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var wid := str(get_meta("world_id", "main"))
	var PresolveProps = load("res://core/world/presolve_props.gd")
	var report: Dictionary = PresolveProps.load_for(Gen.world_seed_bytes(), wid)
	if bool(report.get("installed", false)):
		_log_backend("info", "prop presolve artifact installed for world '%s' (%d rocks, %d boulders, %d faces; %.1fx derive saved)" % [wid, report["rocks"], report["boulders"], report["faces"], 17.7])
	elif str(report.get("reason", "")).begins_with("no artifact"):
		pass
	else:
		_log_backend("warn", "prop presolve artifact for world '%s' rejected: %s (analytic law runs)" % [wid, report.get("reason", "?")])


## The islands-suite law: bare autoload reads fail --script-mode
## compilation, so every autoload touch goes through root lookup.
func _log_backend(level: String, msg: String) -> void:
	var log4 = get_node_or_null("/root/GameLog")
	if log4 == null:
		return
	var callable: Callable = Callable(log4, level)
	if callable.is_valid():
		callable.call(msg)


## This scene's WorldData: probed via the boot sequence's world id if
## available (meta "world_id" set by the boot/lobby journey), else
## the MAIN world (the playable home is world_main's declaration).
func _world_data():
	var wid := str(get_meta("world_id", "main"))
	var reg = get_node_or_null("/root/WorldRegistry")
	if reg != null and reg.has_method("get_world"):
		return reg.get_world(wid)
	var packed = load("res://data/worlds/world_%s.tres" % wid)
	return packed if packed != null else null


## S8 floating-origin rebase: when the player has drifted SHIFT_RADIUS
## from the world origin, translate world_root (the whole planet) by
## -player_offset. The player's next global transform is then near
## origin (small float32 magnitude) while the planet geometry is
## unchanged. The player's planet_center reference is re-read from the
## moved world_root; nothing else needs to know.
## ONE push for the planet frame: the clipmap's shader and the ocean's radial
## volumes (the moon crater pool, the Sundered sea, the river corridors) read
## the same centre. A rebase that moves the world root must move BOTH, or the
## stale origin lets the moon pool claim the cove (measured: a body 981 m
## from the origin read 206 m deep in `ocean_lunar_crater` and floated up).
func _push_planet_center() -> void:
	if clipmap != null and clipmap.has_method("set_planet_center"):
		clipmap.set_planet_center(planet_center)
	var os = get_node_or_null("/root/OceanService")
	if os != null and os.has_method("set_planet_center"):
		os.set_planet_center(planet_center)


func _maybe_shift_world() -> void:
	if player == null:
		return
	var offset: Vector3 = player.global_position
	if offset.length() < SHIFT_RADIUS:
		return
	# Translate the planet so the player's next position re-lands near
	# the world origin...
	world_root.position -= offset
	planet_center = world_root.position
	_push_planet_center()
	# ...and move the player body by the SAME delta. The body's own
	# transform is exactly what floating origin fixes (measured: at
	# |r| ~20 km the body's float32 integration stalls locomotion even
	# on a perfect local floor); the planet geometry is what "moves".
	# Zeroing velocity drops the pre-shift motion so no stale slide
	# survives the teleport.
	player.global_position -= offset
	player.velocity = Vector3.ZERO
	player.planet_center = planet_center
	scene_shift_count += 1
	# Registered housing plot centres live in the world frame too; the nodes
	# placed on them are children of world_root and ride the shift already.
	var dw_shift = get_node_or_null("/root/HousingService")
	if dw_shift != null and dw_shift.has_method("shift_world_origin"):
		dw_shift.shift_world_origin(-offset)
	# Streamer patches are planet-relative children of world_root, so
	# the shift moves them for free. Re-anchor the pad under the moved
	# player now (its next move_and_slide must find ground) and reset
	# the loop metrics for honest post-shift walk measurements.
	_update_surface_pad()
	player.begin_loop()


## True while the local player renders under another world's root (the
## moon, the Deep Root): its coordinates are then that world's radial
## frame, not this planet's. The main world must stand down (no pad
## re-anchor, no clipmap streaming, no floating-origin rebase) while the
## visitor is away: the Deep Root camp sits 2000 m from the world origin,
## past SHIFT_RADIUS, so the first tick used to rebase the whole main
## world around the camp and stamp the visitor with the main planet frame.
func _is_player_away() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var scope = get_node_or_null("/root/ScopeService")
	if scope != null and scope.has_method("is_off_world") and "entity_id" in player:
		return bool(scope.is_off_world(str(player.entity_id)))
	# Script-mode probes (no ScopeService): the visitor lives under the
	# conjured world's root, which is in group world_root_<id>.
	var par: Node = player.get_parent()
	return par != null and (par.is_in_group("world_root_moon") or par.is_in_group("world_root_underworld"))


## RECEIVE A VISITOR HOME (the return leg of the Moon Gate's Earthward
## Gate and the Deep Root's Sunward Gate): the return gate names "main",
## its destination root is this world's world_root, the scope swap
## reparents the body under it and MoonGate._adapt_visitor calls this seam
## (the moon and the underworld receive_visitor pattern). The body arrives
## with the far world's frame still stamped on it -- planet_center (0,0,0),
## its radius, gravity, ground law and coordinates -- so put it back in the
## main frame on the seat it left (MoonGate._transit stamps
## "main_return_pos"; spawn-seat fallback), under the scene itself (the
## floating-origin anchor law: the player never lives under world_root) and
## wearing the main walk law.
func receive_visitor(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	if body.get_parent() != self:
		body.reparent(self, true)
	if body.has_method("bind_to_world"):
		body.bind_to_world("main")
	if "world_id" in body:
		body.set("world_id", "main")
	if "planet_center" in body:
		body.set("planet_center", planet_center)
	if "planet_radius" in body:
		body.set("planet_radius", planet_radius)
	# bind_to_world leaves gravity alone for "main" (the boot world), so a
	# visitor carrying the moon's 6 m/s^2 home would keep it: take the main
	# declaration's gravity.
	var wd = _world_data()
	if wd != null and "gravity_force" in body:
		body.set("gravity_force", float(wd.gravity_force))
	if "ground_offset" in body:
		body.set("ground_offset", TILE_LIFT)
	if body == player:
		_install_walk_provider()
	elif "snap_height_provider" in body and clipmap != null:
		body.set("snap_height_provider", func(wpos: Vector3) -> float:
			var dir_v: Vector3 = (wpos - planet_center).normalized()
			return clipmap.walk_surface_h(dir_v))
	# Seat: the main-world spot the visitor left; a body with no stamp
	# (script-mode caller) lands on the boot spawn seat.
	var seat: Vector3 = Vector3.ZERO
	if body.has_meta("main_return_pos"):
		var saved: Variant = body.get_meta("main_return_pos")
		body.remove_meta("main_return_pos")
		if saved is Vector3:
			seat = saved as Vector3
	if seat == Vector3.ZERO:
		var sdir: Vector3 = _spawn_dir()
		var sh: float = clipmap.walk_surface_h(sdir) if clipmap != null else 0.0
		seat = planet_center + sdir * (planet_radius + TILE_LIFT + sh + PLAYER_SKIN)
	body.global_position = seat
	if "velocity" in body:
		body.set("velocity", Vector3.ZERO)
	_update_surface_pad()
	if body == player and player.has_method("begin_loop"):
		player.begin_loop()


## S14-web: instantiate the playable HUD. The globe previously booted
## bare (no menus, no bars, no touch controls) because the HUD lived
## only inside world_playable.tscn and this scene builds itself at
## runtime. Same composition, one CanvasLayer, added last so it draws
## above the world.
func _install_hud() -> void:
	if hud != null:
		return
	HudLayer.ensure_installed(self)
	hud = get_node_or_null("HudLayer") as CanvasLayer
	if hud != null:
		var _gl := _glog()
		if _gl:
			_gl.info("GlobeWorld: playable HUD installed")


## Bridge the touch HUD into the globe player's camera (same shape as
## WorldPlayable._setup_touch_hud): the VirtualJoystick emits
## camera_look in raw pixel deltas; the player's orbit_camera turns
## them into yaw/pitch on the local tangent frame.
func _setup_touch_hud() -> void:
	if player == null or not player.has_method("orbit_camera"):
		return
	if _touch_look_handler.is_valid():
		return
	var im := _im()
	# The MANAGER's camera_move, not the HUD instance's camera_look. The HUD is
	# mounted on demand (a desktop player turning touch controls on in Settings,
	# or SYN_TOUCH_HUD=1), so at world-ready there is often no instance to
	# connect to -- and the late HUD then had a look drag that orbited nothing.
	# InputManager already re-emits every HUD drag on this signal, so one door
	# serves an early mount and a late one.
	if im == null or not im.has_signal("camera_move"):
		return
	var cam_speed: float = 0.003
	var sensitivity: float = 1.0
	if "sensitivity" in player:
		sensitivity = float(player.sensitivity)
	_touch_look_handler = func(delta_px: Vector2) -> void:
		player.orbit_camera(delta_px.x * cam_speed * 1.5 * sensitivity, \
			delta_px.y * cam_speed * 1.5 * sensitivity)
	im.camera_move.connect(_touch_look_handler)
	var _gl := _glog()
	if _gl:
		_gl.info("GlobeWorld: touch HUD wired to orbit_camera")


## THE CLIPMAP FENCE (issue #19): when the world leaves the tree --
## scene swap, probe exit, teardown -- stop the clipmap AND reap it:
## the fence's sync part is a FAST quick lap (finished threads only,
## never a wait on a busy worker); the non-blocking frame drain runs
## ON THE ORPHANED CLIPMAP OBJECT after this returns, so _exit_tree
## is instant and the derives finish through the next frames' applies.
## The unjoined threads were the source of the teardown stderr spam
## ("Nonexistent function", "get_ticks_msec on null", "Thread
## destroyed without wait_to_finish"). Guarded so a fence-less (or
## mock) clipmap stays silent.
func _exit_tree() -> void:
	var clipmap = get("clipmap")
	if clipmap != null and clipmap.has_method("async_shutdown"):
		clipmap.async_shutdown()
	var os = get_node_or_null("/root/OceanService")
	if os != null and os.has_method("set_planet_center"):
		os.set_planet_center(Vector3.ZERO)

func _setup_clipmap() -> void:
	if not stream_terrain:
		return
	# THE RENDERER SWITCH (clipmap round): the clipmap is the SOLE terrain
	# renderer now. The legacy icosa streamer was retired once the clipmap
	# proved out at every scale (probe_clipmap + probe_stream_flow_100m at
	# R=100); the setting is kept only so a stale project.godot pin does not
	# silently disable terrain.
	terrain_render = str(ProjectSettings.get_setting(TERRAIN_RENDER_SETTING, terrain_render))
	if terrain_render != "clipmap":
		var log5 = get_node_or_null("/root/GameLog")
		if log5:
			log5.warn("GlobeWorld: terrain_render '%s' is retired; using clipmap." % terrain_render)
		terrain_render = "clipmap"
	clipmap = load("res://scenes/worlds/globe_clipmap.gd").new()
	clipmap.configure(planet_radius, 7.0, world_root)
	clipmap.terrain_on = true
	_push_planet_center()
	clipmap.update(_spawn_dir() * planet_radius)
	clipmap.build_all()
	# SPAWN MESH GATE (round 10): the boot must be able to SEE its own
	# ground. The first update is synchronous, so an unloaded spawn face
	# means the clipmap is broken -- fail LOUD here instead of booting
	# over a bare water shell (the round-5/9 "spawned on the ocean"
	# reports were render-side; this gate splits loader failure from
	# renderer failure with one log line).
	var log4 = get_node_or_null("/root/GameLog")
	if clipmap.is_loaded(clipmap.current_face):
		if log4:
			log4.info("GlobeWorld: spawn face %d mesh-ready at boot (%d faces, %d tris) [%s]" % [clipmap.current_face, clipmap.active_faces().size(), clipmap.triangle_count(), terrain_render])
	else:
		if log4:
			log4.error("GlobeWorld: spawn face %d did NOT load at boot -- the world will render as bare shell/water. %s load path is broken." % [clipmap.current_face, terrain_render])


## WORLD BOSS PLACEMENT (the atlas frame): a scheduled boss with no authored
## position lands on its zone's atlas direction, lifted by the walk surface
## (the SAME seat every prop stands on) -- never at zone_center, which is
## (0,0,0) on the globe, i.e. the planet's core. The service owns the spawn;
## this scene owns the lift, so it supplies the point.
##
## THREE things this must get right: (1) it is installed whether or not the
## ground is STREAMED (a headless host draws no mesh and still stands bodies
## on the heightfield); (2) the point is WORLD space, so it carries
## `planet_center` after a floating-origin rebase -- `dir * radius` alone
## would send a boss to where the planet used to be; (3) the lift pages the
## renderer when there is one and the terrain law when there is not.
func _install_zone_spawn_points() -> void:
	var ss = get_node_or_null("/root/SpawnService")
	if ss != null:
		ss.set("spawn_point_supplier", _zone_spawn_point)


func _zone_spawn_point(zone_id: String) -> Vector3:
	if zone_id == "":
		return Vector3.ZERO
	var dir_v: Variant = RegionPins.landmark_direction(zone_id)
	if not (dir_v is Vector3):
		return Vector3.ZERO
	var dir: Vector3 = (dir_v as Vector3).normalized()
	var lift: float = TILE_LIFT
	if clipmap != null:
		lift += float(clipmap.walk_surface_h(dir))
	else:
		# No rendered ground: the heightfield IS the ground truth.
		lift += TerrainGenRef.terrain_height(dir, TerrainGenRef.world_seed_bytes())
	return planet_center + dir * (planet_radius + lift)


## The player's radial snap rides the WALK SURFACE (displaced terrain
## + seeded rock caps) via the clipmap's single ground law. Callable
## receives the player's WORLD position; directions are derived
## relative to planet_center (floating origin: the world origin is
## NOT the planet center after the first shift). Installed by
## _build_player (the clipmap is built first; the player second).
func _install_walk_provider() -> void:
	if clipmap == null or player == null:
		return
	player.snap_height_provider = func(wpos: Vector3) -> float:
		var dir: Vector3 = (wpos - planet_center).normalized()
		return clipmap.walk_surface_h(dir)


## One slot of a horde wave's ring, seated on the walk surface (#232).
## The horde service owns waves/mobs, not the sphere frame: a world that
## knows its surface answers here, and a planar world simply has no such
## method, so the service keeps its own XZ ring for that case. Reuses
## ZoneSpawner's placement law -- the same one the proximity roster uses --
## rather than a second copy of "where is the ground".
## Returns Vector3.ZERO when the zone has no landmark (caller falls back).
func horde_ring_slot(zone_id: String, i: int, count: int, arc_radius_m: float) -> Vector3:
	if _zone_spawner == null:
		return Vector3.ZERO
	var center: Vector3 = _zone_spawn_point(zone_id)
	if center == Vector3.ZERO:
		return Vector3.ZERO
	# ZoneSpawner works in the PLANET frame (its radius, its walk law), so
	# hand it the canonical radius point and put planet_center back after --
	# a floating-origin shift moves the world origin off the planet.
	var dir: Vector3 = (center - planet_center).normalized()
	var local: Vector3 = _zone_spawner.ring_point(dir * planet_radius, i, count, arc_radius_m)
	return planet_center + local


## Terrain-only read at a world position (the player's mobility law
## samples this seam so walk-over rock caps never read as hills).
func terrain_h_at(wpos: Vector3) -> float:
	if clipmap == null:
		return 0.0
	return clipmap.terrain_h((wpos - planet_center).normalized())


## The ford law's flag seam (globe_player.terrain_on_local resolves
## this up the parent chain): one truthful answer, no re-derivation.
func terrain_on_flag() -> bool:
	return clipmap != null and clipmap.terrain_on


## Arm the flora layer's predictive prefetch once the local body has an
## identity. Idempotent: the first frame the player carries a non-empty
## entity_id enables it, later frames no-op (cheap string compare).
func _arm_prop_prefetch() -> void:
	if _prefetch_armed or clipmap == null:
		return
	var pid: String = str(player.entity_id) if "entity_id" in player else ""
	if pid == "":
		return
	if clipmap.has_method("enable_prop_prefetch"):
		clipmap.enable_prop_prefetch(pid)
		_prefetch_armed = true


## THE ROOM IS ITS OWN SPACE. A dungeon room's floor line is the zone's own
## planar point dropped by `instance_room_depth`, held in the WORLD's
## coordinates. On the boot globe the village stands at the +X pole, so that
## line is 120 m along the SURFACE, and the room box straddles the planet's
## shell: the clipmap terrain and its grass drew THROUGH the room's slab and
## walls (round-137 pixel receipt: a green terrain wall in the room). While
## the local body stands in a room the globe and everything on it are not
## there to draw; leaving the room puts the world back.
var _room_hid_world: bool = false
## True while the room law has switched the clipmap's terrain off.
var _room_stopped_terrain: bool = false
## True while the visitor's own sky billboards (children of the player) are
## hidden because the local player renders under another world's root.
var _away_hid_sky: bool = false

## The zone door, resolved ONCE. `_update_room_scope_visibility` runs every
## physics frame, and a per-frame `get_node_or_null("/root/ZoneManager")` is a
## tree walk for a singleton that never changes.
var _zm_cache: Node = null

func _zone_manager() -> Node:
	if _zm_cache == null or not is_instance_valid(_zm_cache):
		_zm_cache = get_node_or_null("/root/ZoneManager")
	return _zm_cache


func _update_room_scope_visibility() -> void:
	# THE VISITOR'S SKY (T074 live frame): the sun disc + halo, the moon
	# billboard and the Concord signs are children of the PLAYER (the
	# celestial frame), so they rode the visitor into the moon's conjured
	# world: the main sun's glare and billboards hung in the airless black
	# sky. Hide them while the visitor is away; receive_visitor brings the
	# planet home and the next tick shows them again.
	var away: bool = _is_player_away()
	if away != _away_hid_sky:
		_away_hid_sky = away
		if player != null and is_instance_valid(player):
			for nm in ["SkySun", "SkyMoon", "SkySigns"]:
				var sky: Variant = player.get_node_or_null(nm)
				if sky is Node3D:
					(sky as Node3D).visible = not away
	if world_root == null:
		return
	var in_room: bool = false
	var zm = _zone_manager()
	if not away and player != null and is_instance_valid(player) and ("entity_id" in player) \
			and zm != null and zm.has_method("is_body_in_room"):
		in_room = bool(zm.is_body_in_room(player))
	# THE HOME WORLD IS NOT DRAWN FROM ANOTHER GLOBE (T074 live frame): the
	# main sea shell (a 20 km sphere at the home planet's centre) passes a few
	# hundred metres outside the moon and the Deep Root camp, so a visitor
	# there saw a giant pale-cyan ocean wall with a sun glint around the
	# conjured world. Hide the whole home root while away (the conjured world
	# hangs off the scene, not this root); it returns with the visitor.
	var hide_world: bool = in_room or away
	if hide_world != _room_hid_world:
		_room_hid_world = hide_world
		world_root.visible = not hide_world
	# The globe's clipmap and props keep streaming behind a hidden root unless
	# the terrain is switched off too: the room then pays the open world's
	# chunk build and prop memory for pixels nobody sees (the live room's
	# 7+ GB). terrain_on also turns the walk surface off, which is correct in a
	# room -- its floor is the room's own slab.
	# (Only a room turns the terrain off: the away case already stands the
	# streaming down and its clipmap must still be whole when the visitor
	# comes home.)
	if in_room != _room_stopped_terrain:
		_room_stopped_terrain = in_room
		if clipmap != null and "terrain_on" in clipmap:
			clipmap.terrain_on = not in_room


func _physics_process(delta: float) -> void:
	if player == null:
		return
	# A visitor off on another globe is NOT standing on this planet:
	# running the pad / streaming / floating-origin law on the far world's
	# coordinates re-anchors the main pad at a bogus direction and rebases
	# the whole main world around the moon or the Deep Root. Stand down
	# until receive_visitor brings the body home.
	if _is_player_away():
		# Hide the home world and the player's sky billboards while away.
		_update_room_scope_visibility()
		return
	_update_room_scope_visibility()
	# Pad first: the player's move_and_slide this frame must find
	# ground at its CURRENT position (this scene node processes before
	# its player child).
	_update_surface_pad()
	if clipmap:
		# Planet-relative position: patches are parented planet-relative
		# under world_root, so face addressing uses the direction from
		# the planet CENTER, never the world origin (invariant across
		# floating-origin shifts).
		clipmap.update(player.global_position - planet_center)
		_tick_zone_spawns(delta)
		_arm_prop_prefetch()
	_maybe_shift_world()
	# SPAWN TRUTH (round 7, item 4): keep the on-screen position line
	# fresh at 2 Hz. No-op until _build_spawn_truth() made the label
	# (terrain globes with a playable HUD only).
	_truth_accum += delta
	if _truth_accum >= 0.5:
		_truth_accum = 0.0
		_update_spawn_truth()


func _build_shell() -> void:
	var shell := StaticBody3D.new()
	shell.name = "GlobeShell"
	shell.physics_material_override = PhysicsMaterial.new()
	shell.physics_material_override.friction = 1.0
	shell.physics_material_override.bounce = 0.0

	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = planet_radius
	col.shape = sphere
	shell.add_child(col)
	# S8 fix: the megasphere contact cannot support a 1 m body (solver
	# precision; the body sinks through at |v_r| ~2.7 m/s). The
	# re-anchored surface pad (see _build_surface_pad) is the physics
	# truth, so the sphere collider is never the ground.
	shell_col = col
	col.disabled = true

	var mesh_inst := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = planet_radius + SKIN_THICKNESS
	mesh.height = (planet_radius + SKIN_THICKNESS) * 2.0
	mesh.radial_segments = 96
	mesh.rings = 48
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.55, 0.35)  # grass green
	mat.roughness = 0.95
	mesh.material = mat
	mesh_inst.mesh = mesh
	# THE SHELL-VISUAL LAW (ground-law audit round): the flat green base
	# sphere would read as a second ground under the clipmap's patches,
	# so its DRAW is never shown (node + collider bookkeeping untouched).
	# The planar prototype that used it as the ground is gone.
	mesh_inst.name = "ShellVisual"
	mesh_inst.visible = false
	shell.add_child(mesh_inst)

	world_root.add_child(shell)


## S8 planet-scale ground support: ONE re-anchored surface pad.
## Measured (S8 experiments): the megasphere SphereShape cannot
## support a 1 m body at R = 20 km, and per-patch trimesh colliders
## carry face-scale local coordinates (a whole icosahedron face spans
## ~10 km at R = 20 km) that the concave solver also handles badly.
## The reliable primitive is a SMALL local collider with meter-scale
## coordinates re-anchored under the body every frame. The pad is a
## fixed curved disc (local coords <= PAD_RADIUS) whose rings dip by
## the exact spherical sagitta; only its transform ever changes.
func _build_surface_pad() -> void:
	var body := StaticBody3D.new()
	body.name = "SurfacePad"
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 1.0
	body.physics_material_override.bounce = 0.0
	var col := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	# Winding-independent: the pad is contacted from above only.
	shape.backface_collision = true
	shape.set_faces(_pad_faces())
	col.shape = shape
	body.add_child(col)
	world_root.add_child(body)
	surface_pad = body
	_pad_shape = shape
	_update_surface_pad()


## The pad's fixed local-space triangles: center vertex ON the walk
## surface, two rings dipped by the sphere's sagitta at their chord
## distance (local y is radial: negative = below the surface).
func _pad_faces() -> PackedVector3Array:
	var faces: PackedVector3Array = PackedVector3Array()
	var ring_radii: Array = [PAD_RADIUS * 0.5, PAD_RADIUS]
	var rings: Array = []
	for d in ring_radii:
		var dip: float = planet_radius - sqrt(planet_radius * planet_radius - d * d)
		var ring: PackedVector3Array = PackedVector3Array()
		for i in range(PAD_SEGMENTS):
			var a: float = TAU * float(i) / float(PAD_SEGMENTS)
			ring.append(Vector3(cos(a) * d, -dip, sin(a) * d))
		rings.append(ring)
	var inner: PackedVector3Array = rings[0]
	var outer: PackedVector3Array = rings[1]
	for i in range(PAD_SEGMENTS):
		var j: int = (i + 1) % PAD_SEGMENTS
		faces.append(Vector3.ZERO)
		faces.append(inner[i])
		faces.append(inner[j])
		faces.append(inner[i])
		faces.append(outer[i])
		faces.append(outer[j])
		faces.append(inner[i])
		faces.append(outer[j])
		faces.append(inner[j])
	return faces


## Terrain-conforming pad faces: a centre vertex plus PAD_RINGS rings out
## to PAD_RADIUS. Each vertex's local +Y is the WALK-SURFACE height above
## planet_radius sampled along the vertex's own radial direction (the
## sphere sagitta is added per ring so the disc hugs the curvature between
## samples). Physics needs SMALL shape coordinates, so local coords stay
## <= PAD_RADIUS. `dir` is the pad's unit direction and `basis` its
## orientation; the walk law is the SAME one the snap provider and props
## ride, so the collided ground matches the drawn ground by construction.
func _terrain_pad_faces(dir: Vector3, basis: Basis) -> PackedVector3Array:
	var faces: PackedVector3Array = PackedVector3Array()
	var cols: int = maxi(PAD_SEGMENTS, 8)
	var h_center: float = clipmap.walk_surface_h(dir) if clipmap != null else 0.0
	var center_v := Vector3(0.0, h_center, 0.0)
	var rings: Array = []
	for r in range(1, PAD_RINGS + 1):
		var d: float = PAD_RADIUS * float(r) / float(PAD_RINGS)
		var sag: float = planet_radius - sqrt(maxf(planet_radius * planet_radius - d * d, 0.0))
		var ring: PackedVector3Array = PackedVector3Array()
		for i in range(cols):
			var a: float = TAU * float(i) / float(cols)
			var lx: float = cos(a) * d
			var lz: float = sin(a) * d
			# The pad's world position is dir * planet_radius; offset in the
			# pad's own plane, then renormalize to a direction for the law.
			var wdir: Vector3 = (dir * planet_radius + basis * Vector3(lx, 0.0, lz)).normalized()
			var h: float = clipmap.walk_surface_h(wdir) if clipmap != null else 0.0
			ring.append(Vector3(lx, h - sag, lz))
		rings.append(ring)
	# Fan from the centre vertex to the first ring (the centre is a single
	# point, never a zero-radius ring -- a degenerate ring leaves a hole the
	# body can fall through when the radial snap is off).
	var first: PackedVector3Array = rings[0]
	for i in range(cols):
		var j: int = (i + 1) % cols
		faces.append(center_v)
		faces.append(first[i])
		faces.append(first[j])
	for r in range(1, PAD_RINGS):
		var inner: PackedVector3Array = rings[r - 1]
		var outer: PackedVector3Array = rings[r]
		for i in range(cols):
			var j: int = (i + 1) % cols
			faces.append(inner[i])
			faces.append(outer[i])
			faces.append(outer[j])
			faces.append(inner[i])
			faces.append(outer[j])
			faces.append(inner[j])
	return faces


## Re-anchor the pad under the player: set the planet-relative
## transform from the player's current radial direction. Runs every
## physics frame BEFORE the player's move_and_slide, and again after
## every floating-origin shift.
func _update_surface_pad() -> void:
	if surface_pad == null or player == null:
		return
	var dir: Vector3 = (player.global_position - planet_center).normalized()
	surface_pad.position = dir * (planet_radius + _surface_lift())
	# Align local +Y with radial up. The disc is rotationally
	# symmetric, so only the up axis matters; keep the basis proper
	# (right-handed, same convention as the player camera).
	var north: Vector3 = Vector3(0, 1, 0)
	if abs(dir.dot(north)) > 0.999:
		north = Vector3(0, 0, -1)
	north = (north - dir * north.dot(dir)).normalized()
	var east: Vector3 = north.cross(dir)
	var basis := Basis(east, dir, -north)
	surface_pad.basis = basis
	# Terrain scale: rebuild the shape so the collided ground FOLLOWS
	# the walk-surface law under the player (a flat disc stands proud of
	# the next rise and stops the walk dead). The pad origin already
	# rides the terrain (via _surface_lift), so each vertex's local +Y is
	# its walk height relative to the pad origin.
	# Rebuild throttle: the walk law is smooth, so re-baking only every few
	# metres keeps the collider flush without rebuilding the shape (and its
	# broadphase) on every physics frame while standing still.
	var rebuild: bool = _pad_built_dir == Vector3.ZERO \
			or dir.angle_to(_pad_built_dir) * planet_radius > 3.0
	if clipmap != null and _pad_shape != null and rebuild:
		_pad_built_dir = dir
		# The origin sits at planet_radius + TILE_LIFT + terrain_h(dir), so
		# subtract that terrain term to express each vertex relative to it;
		# the remaining local +Y is the walk-surface lift over the terrain
		# (plus any walk-over cap), keeping collision flush with the ground.
		var terrain_center: float = clipmap.terrain_h(dir)
		var faces: PackedVector3Array = _terrain_pad_faces(dir, basis)
		var i := 0
		while i < faces.size():
			faces[i].y -= terrain_center
			i += 1
		_pad_shape.set_faces(faces)


## Height of the WALKABLE SURFACE above planet_radius. At prototype
## scale the collision shell IS the walk surface (lift 0): the
## streamed tiles are visual-only there (no colliders, S5b) and the
## player must keep shell contact (probe_globe_world asserts radial
## rest). At planet scale the re-anchored pad carries the collision
## at planet_radius + TILE_LIFT + TERRAIN: the walk surface is the
## displaced terrain under the player (the clipmap's ground law --
## the same law the snap provider rides), so hills lift the pad and
## the sea floor drops it.
func _surface_lift() -> float:
	if clipmap == null:
		return TILE_LIFT
	var dir: Vector3 = _spawn_dir()
	if player != null:
		dir = (player.global_position - planet_center).normalized()
	return TILE_LIFT + clipmap.terrain_h(dir)


## The spawn direction (unit) -- the scene's lat/lon convention.
func _spawn_dir() -> Vector3:
	var Sph = load("res://core/frame/math/spherical.gd")
	return Sph.spherical_to_cartesian(SPAWN_LAT_DEG, SPAWN_LON_DEG, 0.0, 1.0)


## WATER (terrain arc): the world sea, drawn from its DECLARATION. The
## visible shell and the swim law read ONE `OceanVolume`
## (data/oceans/ocean_sundered_sea.tres): the waterline radius is the seed's
## sea (OceanService.sea_surface_radius, the same number the physics
## measures) and the look is the declaration's own surface fields. The shell
## wraps the whole globe -- a far-field body past the clipmap's drawn reach,
## so it is a shell, never the per-direction sheet (which draws the rivers
## and high ponds). Visual only: the ocean floor is the displaced terrain
## (one ground law; the sea floor IS the ground). The gate is WATER_ON alone.
func _build_water() -> void:
	if not WATER_ON:
		return
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var sea: float = Gen.sea_level(clipmap.world_seed)
	# The declaration is the look's source of truth; resolve it through the
	# OceanService autoload (script-mode-safe) so a bare/provider-only boot
	# still paints the sea. A missing service or volume falls back to the
	# schema defaults, which are today's shipped look.
	var wk = WaterKit.new()
	var vol = null
	var svc = get_node_or_null("/root/OceanService")
	if svc != null and svc.has_method("get_volume"):
		vol = svc.get_volume(SEA_VOLUME_ID)
	var sea_radius: float = planet_radius + TILE_LIFT + sea
	# THE SHELL RESOLUTION (cove shelf pass): the sphere's triangle chords sag
	# by r*(1 - cos(pi/N)) -- at 96 segments that is 10.7 m on the 20 km
	# planet, BELOW the cove's -8 m bay floor, so the sea vanished from the
	# cove. 256x128 keeps the sag at ~1.5 m (well above the floor); the
	# clipmap's detail patch carries the exact local waterline on top.
	# THE SEA SHADER FLAG (terrain/biomes AAA pass): the shell asks WaterKit
	# for the shared sea_water.gdshader material (ripples, Fresnel, glint,
	# foam); a missing shader falls back to the StandardMaterial look.
	var shell_style: Dictionary = {"name": "WaterShell", "shader": true,
		"radial_segments": SEA_SHELL_SEGMENTS, "rings": SEA_SHELL_RINGS}
	if vol != null:
		water_body = wk.build_sea_shell(world_root, sea_radius, vol, shell_style)
	else:
		# No declaration reachable: build the shell from a bare volume so the
		# sea still paints (schema defaults carry the shipped look).
		var OceanVolumeScript = load("res://core/schemas/ocean_volume.gd")
		water_body = wk.build_sea_shell(world_root, sea_radius, OceanVolumeScript.new(), shell_style)
	var sea_mat: Material = null
	if water_body != null:
		sea_mat = water_body.mesh.surface_get_material(0)
		if sea_mat == null:
			sea_mat = water_body.material_override
	_sea_mat = sea_mat as ShaderMaterial if sea_mat is ShaderMaterial else null
	_sea_sun_last = Vector3.ZERO
	if water_body != null and clipmap != null and clipmap.has_method("set_sea_look"):
		if sea_mat != null:
			clipmap.set_sea_look(sea_mat)
	# The live sun direction (world space) from SkySun; the shader keeps its
	# default when no sun node is reachable yet, and _process pushes it as the
	# day clock moves (the local sea sheets follow through the look refresh).
	if _sea_mat != null:
		_push_sea_sun()


## Push the live sun direction into the sea shell material and the clipmap's
## existing local sea-sheet material in place when it moved. One helper for
## build and _process; returns true when the sun was applied. The direction
## cache (WaterKit.sea_sun_changed) keeps a still sky from touching any
## material, and no material is ever copied here.
func _push_sea_sun() -> bool:
	if _sea_mat == null or not is_instance_valid(_sea_mat):
		return false
	var sd: Vector3 = _sea_sun_dir()
	var applied: Vector3 = WaterKit.push_sea_sun([_sea_mat], sd, _sea_sun_last)
	if applied == Vector3.ZERO:
		return false
	_sea_sun_last = applied
	if clipmap != null and clipmap.has_method("push_sea_sun"):
		clipmap.push_sea_sun(applied)
	return true


## The sun direction (unit vector, world space) for the sea shader, read
## from the live SkySun node; Vector3.ZERO when none is reachable.
func _sea_sun_dir() -> Vector3:
	var sun := get_node_or_null("SkySun")
	if sun == null and player != null:
		sun = player.get_node_or_null("SkySun")
	if sun != null and sun.has_method("sun_direction"):
		var d: Vector3 = sun.sun_direction()
		if d.length_squared() > 0.000001:
			return d.normalized()
	return Vector3.ZERO


## Play-day feedback #8: the visible sun on the globe too (the clock
## arc rides on top of the scene's static fill light).
## CELESTIAL FRAME: the sun node is a child of the PLAYER, not the
## scene/world_root -- at planet scale the floating origin slides the
## world under the player, and a scene-anchored disc swung across the
## sky with every step (round 5). As a player child it rides the
## rebase for free and stays a fixed star overhead.
func _build_sky_sun() -> void:
	var sun_script: GDScript = load("res://entities/sky_sun.gd")
	if sun_script == null:
		return
	var sun := Node3D.new()
	sun.name = "SkySun"
	sun.set_script(sun_script)
	if player != null:
		player.add_child(sun)
	else:
		# Player not built yet (build order); fall back to the scene
		# and let the player adopt it after _build_player.
		add_child(sun)
		sun.set_meta("adopt_by_player", true)


## The moon in the globe sky: same entity the planar world mounts
## (disc + synodic phase shading + moonlight). Built beside the sun
## so the player adoption re-parents them together.
func _build_sky_moon() -> void:
	var moon_script: GDScript = load("res://entities/sky_moon.gd")
	if moon_script == null:
		return
	var moon := Node3D.new()
	moon.name = "SkyMoon"
	moon.set_script(moon_script)
	if player != null:
		player.add_child(moon)
	else:
		# Player not built yet (build order); fall back to the scene
		# and let the player adopt it after _build_player (the sun's
		# fallback pattern; the adopt block re-parents it).
		add_child(moon)


## THE SKY SIGNS (planar-retirement Step 1): the Skyward Concord
## constellation renderer -- purely visual, one per world. The planar
## scene mounted it under itself; on the globe it rides under the
## player (the sun/moon school) so it follows the local body. Sealed
## windows render dim + patternless until the tribe reveals the glyph.
func _build_sky_signs() -> void:
	var sky_script: GDScript = load("res://entities/sky_sign_renderer.gd")
	if sky_script == null:
		return
	var sky := Node3D.new()
	sky.name = "SkySigns"
	sky.set_script(sky_script)
	if player != null:
		player.add_child(sky)
	else:
		add_child(sky)
		sky.set_meta("adopt_by_player", true)


## THE CONCORD LOOP ON THE GLOBE (planar-retirement Step 1, the
## flagship): the Ancient Door + the Concord Stone. Before this the
## globe built neither, so `ActsService` (which scans the
## "ancient_doors" group) never saw a door and the whole
## watch-the-sky -> solve-the-day -> the-door-opens-at-dawn loop was
## dead on the planet the player actually plays. The props ride the
## village prop belt's own placement law (spawn tangent frame, lifted
## by the walk surface) via VillageProps.build_concord.
func _build_concord_loop() -> void:
	var VP: GDScript = load("res://entities/village_props.gd")
	VP.build_concord(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))
	# THE ERRAND SITES (round 108): the escort posts and defend stones the
	# ESCORT and DEFEND objectives count, seated from the errands catalog
	# (`data/balance/errands.tres`) on the same meter-reach spawn frame.
	var errand_rows: Array = []
	var ds: Node = get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_errand_catalog"):
		var catalog = ds.get_errand_catalog()
		if catalog != null:
			errand_rows = catalog.rows
	if not errand_rows.is_empty():
		VP.build_errand_sites(world_root, planet_radius, TILE_LIFT, \
			Callable(clipmap, "walk_surface_h"), errand_rows)
	var gl := _glog()
	if gl:
		gl.info("GlobeWorld: the Concord loop is live (Ancient Door + Concord Stone + Haven Waystone on the spawn plaza)")
		gl.info("GlobeWorld: %d errand site(s) live (escort posts + defend stones)" % errand_rows.size())


## THE BLESSED MARKS (planar-retirement Step 1): the shard's chosen
## class wears the sky's favor (mote ring + halo) -- one BlessedMark
## per player body, live-checked on a cadence inside the mark. Ported
## from world_playable._setup_blessed_marks; the mark is parented to
## the body so it rides the player.
func _setup_blessed_marks() -> void:
	var mark_script: GDScript = load("res://entities/blessed_mark.gd")
	if mark_script == null:
		return
	for p in get_tree().get_nodes_in_group("players"):
		if not is_instance_valid(p) or not ("character_class" in p):
			continue
		if p.get_node_or_null("BlessedMark") != null:
			continue
		var mark := Node3D.new()
		mark.name = "BlessedMark"
		mark.set_script(mark_script)
		p.add_child(mark)
		mark.set_wearer(str(p.character_class), p)
		var gl := _glog()
		if gl:
			gl.info("GlobeWorld: BlessedMark on %s (%s)" % [str(p.entity_id), str(p.character_class)])



## THE STRUCTURAL ROWS (#192, slice 3): the rows of ONE kind, read off the
## world's own content record. An absent record, an empty category or a kind
## with no rows is a NAMED refusal here -- never a literal that stands in for
## the row a designer forgot to author.
func _structure_rows(kind: String) -> Array:
	var DS = get_node_or_null("/root/DataService")
	if DS == null or not DS.has_method("get_world_content"):
		_log_backend("error", "GlobeWorld: no DataService -- structures '%s' REFUSED" % kind)
		return []
	var content = DS.get_world_content(_content_world_id())
	if content == null:
		_log_backend("error", "GlobeWorld: no world content record for '%s' -- structures '%s' REFUSED (author data/world_content/world_content_*.tres)" % [_content_world_id(), kind])
		return []
	var reason: String = str(content.category_refusal("structures"))
	if reason == "":
		reason = str(content.kind_refusal(kind))
	if reason != "":
		_log_backend("warn", "GlobeWorld: %s -- no %s places" % [reason, kind])
		return []
	return content.structures_for(kind)


## The same seat, authored as an ANGLE: `reach_rad` out along `center`'s
## tangent frame at `bearing_deg`, riding the walk law's lift. This is the form
## a world content record authors, because an angle means the same thing on
## Synmergia and on the moon.
func _globe_angle_surface(center: Vector3, bearing_deg: float, reach_rad: float) -> Vector3:
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var rad: float = deg_to_rad(bearing_deg)
	var dir: Vector3 = (center + east * (reach_rad * cos(rad)) \
		+ north * (reach_rad * sin(rad))).normalized()
	return dir * (planet_radius + TILE_LIFT \
		+ float(clipmap.walk_surface_h(dir)))


## Radial-align a prop to the planet surface at `dir` (the village_props
## _align_radial law: local +Y is the surface up).
func _align_radial(node: Node3D, dir: Vector3) -> void:
	var east: Vector3 = Vector3(0, 1, 0).cross(dir).normalized()
	node.basis = Basis(east, dir, east.cross(dir).normalized())


## PLANAR-RETIREMENT STEP 3: the transit gates (S16 multiworld). The
## Moon Gate (dev hatch to the pale stone) + the Ascent (dev hatch to
## the Deep Root) stand a short walk off the plaza, mirroring
## world_playable._setup_moon_gate / _setup_ascent_gate. Both carry
## dev_hatch so probes + dev work can transit; players still read the
## sealed mystery shell (the entry law refuses OFFLINE worlds).
func _build_globe_gates() -> void:
	var gate_script: GDScript = load("res://entities/moon_gate.gd")
	if gate_script == null:
		return
	var rows: Array = _structure_rows("gate")
	if rows.is_empty():
		return
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var names: Array = []
	for row in rows:
		var gate: Node3D = gate_script.new()
		gate.name = str(row["node"])
		gate.set("display_name", str(row["label"]))
		gate.set("target_world", str(row["target_world"]))
		gate.set("dev_hatch", true)
		world_root.add_child(gate)
		var surface: Vector3 = _globe_angle_surface(center, float(row["bearing_deg"]), float(row["reach_rad"]))
		gate.global_position = world_root.global_position + surface
		_align_radial(gate, surface.normalized())
		names.append(str(row["node"]))
	_log_backend("info", "GlobeWorld: %d transit gates stand (%s)" % [names.size(), ", ".join(names)])


## PLANAR-RETIREMENT STEP 3: the town watch, ported from
## world_playable._setup_guards. Each guard loads its GuardData, gets a
## GuardAI brain (attach AFTER the tree add so Enemy._ready's health
## component exists -- the planar scene's order), registers with
## EntityService, and is posted at its spawn point.
func _build_globe_guards() -> void:
	var guard_script: GDScript = load("res://entities/guard.gd")
	if guard_script == null:
		return
	var es = get_node_or_null("/root/EntityService")
	var tm = get_node_or_null("/root/TargetingManager")
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	# THE WATCH IS THE RECORD (#192): guards, bearing_deg + reach_rad on the
	# spawn tangent frame. No record, no watch -- refused by name.
	var DS = get_node_or_null("/root/DataService")
	var content = DS.get_world_content(_content_world_id()) if DS != null and DS.has_method("get_world_content") else null
	if content == null:
		_log_backend("error", "GlobeWorld: no world content record for '%s' -- town watch REFUSED (author data/world_content/world_content_*.tres)" % _content_world_id())
		return
	var empty_reason: String = str(content.category_refusal("guards"))
	if empty_reason != "":
		_log_backend("warn", "GlobeWorld: %s -- no guards on the watch" % empty_reason)
		return
	var placed: int = 0
	for entry in content.guard_plan():
		var guard_id := str(entry["guard_id"])
		var data = load("res://data/guards/%s.tres" % guard_id)
		if data == null:
			_log_backend("warn", "GlobeWorld: guard data '%s' missing" % guard_id)
			continue
		# Duplicate so the post position can be stamped without
		# mutating the shared .tres resource (the return-to-post
		# law needs a REAL post at the guard's own spawn point).
		data = data.duplicate()
		var surface: Vector3 = _globe_angle_surface(center, float(entry["bearing_deg"]), float(entry["reach_rad"]))
		data.post_position = surface
		var guard: Node3D = guard_script.new()
		guard.display_name = str(data.display_name)
		guard.set("guard_data", data)
		# Visuals BEFORE the tree add: Enemy._ready's _apply_hitbox_profile
		# reuses a scene-authored CollisionShape3D instead of creating a
		# deferred StaticBody3D/Hitbox, so the guard never carries two
		# colliders.
		_build_guard_visuals(guard)
		world_root.add_child(guard)
		guard.global_position = world_root.global_position + surface
		guard.attach_guard_ai(data)
		if es != null and es.has_method("register_entity"):
			var SpawnMetadataScript = load("res://core/events/spawn_metadata.gd")
			var metadata = SpawnMetadataScript.enemy(guard.display_name, \
				GLOBE_ZONE_ID, guard.global_position, guard.level)
			es.register_entity(guard, metadata)
		var gid: String = str(guard.entity_id)
		if tm != null and tm.has_method("register_targetable") and gid != "":
			tm.register_targetable(gid, "npc", guard, \
				guard.display_name, guard.global_position, int(guard.entity_type))
		placed += 1
	_log_backend("info", "GlobeWorld: %d guards on the watch" % placed)


## Placeholder guard body (the planar scene's capsule: blue capsule mesh
## + a matching CapsuleShape3D). Enemy._ready would create a hitbox from
## the creature profile, but a scene-less guard has no EnemyData, so the
## body authors its own shape + visual (the planar .tscn's exact setup).
##
## THE CAPSULE IS A FALLBACK, NOT THE BODY. The guard mounts its
## GuardData.model_id in Enemy._ready, and that mount hides every
## MeshInstance3D child -- so the capsule must carry the name the hide pass
## and the placeholder law look for (`BodyPlaceholder`). Unnamed, it stayed
## drawn over the mounted body, which is the same defect the hero's gold
## ball had (round 35).
func _build_guard_visuals(guard: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.35, 0.85)
	mat.metallic = 0.4
	mat.roughness = 0.5
	var mi := MeshInstance3D.new()
	mi.name = "BodyPlaceholder"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.45
	mesh.height = 1.8
	# T103: a 1.8 m fallback capsule (hidden once the guard model mounts):
	# 12x6 = 504 tris, was the 64x8 default at 3,456.
	mesh.radial_segments = 12
	mesh.rings = 6
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = Vector3(0, 0.9, 0)
	guard.add_child(mi)
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.45
	shape.height = 1.8
	col.shape = shape
	col.position = Vector3(0, 0.9, 0)
	guard.add_child(col)


## PLANAR-RETIREMENT STEP 3: the dungeon portal, ported from
## world_playable._setup_portal. A visual portal node + the authored
## GatewayData registered with WorldService, targetable as TELEPORT so
## the walk-up Enter path resolves it. Entry lands in the dungeon zone
## (whose horde_config_id auto-starts vault_seal).
func _build_globe_portal() -> void:
	var rows: Array = _structure_rows("portal")
	if rows.is_empty():
		return
	var ws = get_node_or_null("/root/WorldService")
	var tm = get_node_or_null("/root/TargetingManager")
	if ws == null or not ws.has_method("register_gateway"):
		return
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var placed: int = 0
	for row in rows:
		# The gateway RECORD is the row's ref_id: a portal naming a gateway
		# that does not exist stays dark and says which two names disagree.
		var gateway_data = load("res://data/gateways/%s.tres" % str(row["ref_id"]))
		if gateway_data == null:
			_log_backend("warn", "GlobeWorld: portal '%s' names gateway '%s' and there is no such record; it stays dark" % [str(row["node"]), str(row["ref_id"])])
			continue
		var surface: Vector3 = _globe_angle_surface(center, float(row["bearing_deg"]), float(row["reach_rad"]))
		var portal := Node3D.new()
		portal.name = str(row["node"])
		world_root.add_child(portal)
		portal.global_position = world_root.global_position + surface
		_align_radial(portal, surface.normalized())
		_build_portal_visuals(portal)
		# The gateway record owns the label and the destination: a row does not
		# re-author what the gateway already says.
		var display_name: String = str(row["label"]).strip_edges()
		if display_name == "":
			display_name = str(gateway_data.display_name)
		var gateway_id: String = ws.register_gateway({
			"display_name": display_name,
			"position": portal.global_position,
			# The record owns where its door stands. The globe zone is only
			# the fallback for a record that names no source.
			"from_zone": str(gateway_data.source_zone_id) if str(gateway_data.source_zone_id) != "" else GLOBE_ZONE_ID,
			"to_zone": str(gateway_data.destination_zone_id),
			"to_position": gateway_data.destination_position,
			"required_level": int(gateway_data.min_level),
			"radius": 5.0,
			"activation_radius": 6.0,
			"is_anchor": bool(gateway_data.is_anchor),
		})
		if tm != null and tm.has_method("register_targetable"):
			tm.register_targetable(gateway_id, "gateway", portal, \
				display_name, portal.global_position, \
				Entity.EntityType.TELEPORT)
		placed += 1
		_log_backend("info", "GlobeWorld: dungeon portal active (%s -> %s)" \
			% [gateway_id, str(gateway_data.destination_zone_id)])
	_log_backend("info", "GlobeWorld: %d dungeon portal(s) active" % placed)


## The portal: a small stone arch around an upright teal ring, with a thin
## inner shimmer disc and a rune band on the lintel. It used to be a lone
## torus floating at y 1.6 (a dark halo with a ring shadow on the grass).
## The lamp keeps its authored colour/energy/range (the light law); the
## palette's teal is dormant tech, never a saturated green pool.
func _build_portal_visuals(portal: Node3D) -> void:
	# Stone arch: two low pillars, caps, a lintel. Plain stone, no textures.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.52, 0.50, 0.47)
	stone.roughness = 0.9
	for sx in [-1.0, 1.0]:
		var pillar := MeshInstance3D.new()
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(0.32, 2.6, 0.42)
		pillar.mesh = pmesh
		pillar.material_override = stone
		pillar.position = Vector3(sx * 1.58, 1.3, 0)
		portal.add_child(pillar)
		var cap := MeshInstance3D.new()
		var cmesh := BoxMesh.new()
		cmesh.size = Vector3(0.46, 0.18, 0.54)
		cap.mesh = cmesh
		cap.material_override = stone
		cap.position = Vector3(sx * 1.58, 2.69, 0)
		portal.add_child(cap)
	var lintel := MeshInstance3D.new()
	var lmesh := BoxMesh.new()
	lmesh.size = Vector3(3.44, 0.34, 0.5)
	lintel.mesh = lmesh
	lintel.material_override = stone
	lintel.position = Vector3(0, 2.95, 0)
	portal.add_child(lintel)
	# Rune band across the lintel front (teal emissive).
	var rune_mat := StandardMaterial3D.new()
	rune_mat.albedo_color = Color(0.10, 0.26, 0.28)
	rune_mat.emission_enabled = true
	rune_mat.emission = Color(0.20, 0.62, 0.60)
	rune_mat.emission_energy_multiplier = 0.9
	var band := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1.5, 0.10, 0.06)
	band.mesh = bmesh
	band.material_override = rune_mat
	band.position = Vector3(0, 2.95, 0.27)
	portal.add_child(band)
	# The ring: upright torus between the pillars (3.0 m across).
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.26, 0.28)
	mat.emission_enabled = true
	mat.emission = Color(0.20, 0.62, 0.60)
	mat.emission_energy_multiplier = 1.0
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.1
	torus.outer_radius = 1.5
	# T103: a 0.4 m tube ring reads round at 24x10 (480 tris, was 64x32 = 4,096).
	torus.rings = 24
	torus.ring_segments = 10
	ring.mesh = torus
	ring.material_override = mat
	ring.position = Vector3(0, 1.6, 0)
	ring.rotation_degrees = Vector3(90, 0, 0)
	portal.add_child(ring)
	# Inner shimmer disc: thin, transparent, unshaded, no shadow.
	var shimmer_mat := StandardMaterial3D.new()
	shimmer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shimmer_mat.albedo_color = Color(0.35, 0.78, 0.74, 0.25)
	shimmer_mat.emission_enabled = true
	shimmer_mat.emission = Color(0.25, 0.70, 0.66)
	shimmer_mat.emission_energy_multiplier = 0.6
	shimmer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shimmer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := MeshInstance3D.new()
	var dmesh := CylinderMesh.new()
	dmesh.top_radius = 1.08
	dmesh.bottom_radius = 1.08
	dmesh.height = 0.04
	# T103: a flat shimmer disc needs no 64x4 grid: 24x1 = 144 tris (was 768).
	dmesh.radial_segments = 24
	dmesh.rings = 1
	disc.mesh = dmesh
	disc.material_override = shimmer_mat
	disc.position = Vector3(0, 1.6, 0)
	disc.rotation_degrees = Vector3(90, 0, 0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	portal.add_child(disc)
	var light := OmniLight3D.new()
	light.light_color = Color(0.58, 0.78, 0.76)
	light.light_energy = 0.4
	light.omni_range = 5.5
	SkyLaw.fade_omni(light)
	light.position = Vector3(0, 1.6, 0)
	portal.add_child(light)
	# The stone arch is five unnamed boxes sharing one material: fold them per
	# material. The ring, band and shimmer disc each carry their own material and
	# stay their own nodes.
	DressMerge.merge_under(portal)


## PLANAR-RETIREMENT STEP 3: the demo housing plot, ported from
## world_playable._setup_housing -- registers the purchasable plot with
## HousingService so /buyplot, /placeguard and /placeankh have
## something to act on.
func _build_globe_housing() -> void:
	var dw = get_node_or_null("/root/HousingService")
	if dw == null or not dw.has_method("register_plot"):
		return
	var rows: Array = _structure_rows("plot")
	if rows.is_empty():
		return
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	# WORLD frame (the one player.global_position speaks): the gates, the
	# portal and the guards sit at `world_root.global_position + surface`
	# because the world root carries the floating-origin rebase. A bare
	# surface point was ~20 km from the hero after the first rebase, so the
	# demo plot was unpurchasable beside its own yard (live: "No purchasable
	# plot here.", T096 live pass).
	var origin: Vector3 = world_root.global_position
	# The plaza point the yard opens toward: an authored house front (+Z) and
	# its door face it, so the hero walks up to the door.
	var plaza_world: Vector3 = origin + _globe_angle_surface(center, 0.0, 0.0)
	var placed: int = 0
	for row in rows:
		var surface: Vector3 = _globe_angle_surface(center, float(row["bearing_deg"]), float(row["reach_rad"]))
		var plot_center: Vector3 = origin + surface
		# The plot's YARD is a size in metres, not a distance across a sphere,
		# so it stays authored in metres while the setback is an angle.
		# A plot HAS no record to point at, so its id IS its node name (the record
		# documents the same: a plot carries a node and a yard, and `ref_id` is the
		# gateway a portal leads to).
		dw.register_plot(str(row["node"]), GLOBE_ZONE_ID, plot_center, \
			float(row["radius_m"]), -1, "", plaza_world - plot_center)
		placed += 1
	_log_backend("info", "GlobeWorld: %d demo plot(s) registered (stand near one, /buyplot)" % placed)



func _build_sun() -> void:
	# THE ONE-SUN LAW: the static fixed sun light is retired -- the
	# re-parented SkySun owns the arc-tracking DirectionalLight that
	# dims to the night floor on the clock (globe sun build, round 5).
	# This node owns the SKY SHADE: background + ambient, driven per
	# frame by the same day curve the bodies ride.
	#
	# THE CHARACTER FILL: a shadowless key that lights only the body layer
	# (`SkyLaw.configure_body_fill`), riding the camera's own frame so the
	# camera-facing side of the hero and every NPC is lit from any angle.
	# SkyLaw drives its energy, colour and basis per frame.
	var fill := DirectionalLight3D.new()
	SkyLaw.configure_body_fill(fill)
	add_child(fill)
	_body_fill = fill
	var env := WorldEnvironment.new()
	var e: Environment = SkyLaw.build_environment()
	add_child(env)
	env.environment = e
	_env = e
	SkyLaw.apply(e, _sky_phase())


# THE SKY SHADE LAW lives in core/world/sky_law.gd: the dome, the aerial
# haze, the exposure curve and the sun's shadow footprint, all pure
# functions of the one sky clock. This node owns the WorldEnvironment node
# and the per-frame push only, so the ramps have ONE home (the second copy
# that used to live here is how the background drifted from the sun light).

var _env: Environment = null
## The body-layer fill light built in `_build_sun()`, driven per frame from the
## active camera's frame (`_push_body_fill`).
var _body_fill: DirectionalLight3D = null
## The night fill's practical light: ONE lamp, hung on the live body. The sky
## law owns when it burns (SkyLaw.lamp_energy), so the day path never sees it.
var _night_lamp: OmniLight3D = null
## The last refusal the lamp reported, so a reason is logged once and not per
## frame (an empty string means the light is lit).
var _night_refusal_logged: String = ""


## The sky phase the atmosphere is drawn at: the SAME epoch SkySun, SkyMoon
## and SignService read. One clock, no second accumulation.
## The epoch read itself lives in MarkerMaterial.sky_phase (one copy), so a
## marker prop and the atmosphere can never drift onto two clocks.
func _sky_phase() -> float:
	return MarkerMaterial.sky_phase()


func _process(_delta: float) -> void:
	_tick_readable_seat_arrivals(_delta)
	var phase: float = _sky_phase()
	_push_village_fill(phase)
	_push_body_fill(phase)
	_push_sea_sun()
	if _env == null:
		return
	SkyLaw.apply(_env, phase, _sky_up_dir())
	_push_sky_moon(phase)
	_push_trail_fill(phase)
	_push_night_lamp(phase)


func _tick_readable_seat_arrivals(delta: float) -> void:
	_readable_arrival_accum += delta
	if _readable_arrival_accum < READABLE_ARRIVAL_TICK_S:
		return
	_readable_arrival_accum = 0.0
	if player == null or not is_instance_valid(player):
		return
	var pid := ""
	if "player_id" in player and str(player.player_id) != "":
		pid = str(player.player_id)
	elif "entity_id" in player:
		pid = str(player.entity_id)
	if pid == "":
		return
	var qs = get_node_or_null("/root/QuestService")
	if qs == null or not qs.has_method("update_quest_progress"):
		return
	var ppos: Vector3 = (player as Node3D).global_position
	for n in get_tree().get_nodes_in_group("readables"):
		if n == null or not is_instance_valid(n) or not (n is Node3D):
			continue
		if "record_id" not in n or "source_kind" not in n:
			continue
		if str(n.source_kind) != "lore" or str(n.record_id) == "":
			continue
		if (n as Node3D).global_position.distance_to(ppos) <= READABLE_ARRIVAL_REACH_M:
			qs.update_quest_progress(pid, 4, str(n.record_id), 1)


## Feed the live moon into the sky's glow (SkyLaw.apply_moon): the disc's
## direction and lit fraction paint a silver-blue halo on the moon's half of
## the night sky. No moon node (or no moon data yet) drops the glow to zero.
## The viewer's planet-local up in WORLD space (the floating-origin-rebased
## planet centre to the live body; the camera is the fallback). The sky dome
## rotates its horizon to this frame so eye-level views on the sphere keep a
## level horizon instead of a vertical haze wedge.
func _sky_up_dir() -> Vector3:
	if player != null and is_instance_valid(player):
		var p: Vector3 = player.global_position - planet_center
		if p.length_squared() > 0.000001:
			return p.normalized()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var c: Vector3 = cam.global_position - planet_center
		if c.length_squared() > 0.000001:
			return c.normalized()
	return Vector3.ZERO


func _push_sky_moon(phase: float) -> void:
	if _env == null:
		return
	var moon := get_node_or_null("SkyMoon")
	if moon == null and player != null:
		moon = player.get_node_or_null("SkyMoon")
	if moon != null and moon.has_method("moon_direction") and moon.has_method("lit_fraction"):
		SkyLaw.apply_moon(_env, phase, moon.moon_direction(), moon.lit_fraction())
	else:
		SkyLaw.apply_moon(_env, phase, Vector3.ZERO, 0.0)


## Feed the character fill light the active camera's frame and the sky phase.
## No camera yet means no push -- the light keeps its last pose instead of
## guessing a direction.
func _push_body_fill(phase: float) -> void:
	if _body_fill == null or not is_instance_valid(_body_fill):
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	SkyLaw.push_body_fill(_body_fill, cam.global_transform.basis, phase)


## The village fill is a DAYLIGHT bounce (StarterVillage.fill_energy), so it
## follows the SAME clock the sky does. Built once at its authored energy it
## kept burning at night: a 0.35 omni over the plaza washed out the moon fill
## and the player's lamp, and the village read as day at midnight.
func _push_village_fill(phase: float) -> void:
	if _village_fill == null or not is_instance_valid(_village_fill) or _village_law == null:
		return
	var energy: float = float(_village_law.fill_energy(phase))
	_village_fill.light_energy = energy
	# The daylight bounce is parked once the sky law says 0 (deep night):
	# a visible 0.0 omni still sits in the light list (T097 idle lights).
	_village_fill.visible = energy > 0.0


## Push the night fill's practical light: the law says how strong it is at this
## phase, this node owns the one node that carries it. A missing world or body
## is a named refusal logged once, never a quiet dark village.
## NIGHT EARTH FLOOR (T078): the terrain trails get an unlit earth fill at
## DEEP NIGHT only, so the packed-earth ribbon never crushes to black under
## the dim night ambient. The ramp is tight (0.88..0.97 of night_factor): the
## lamp ramp (0.15..0.75) turned the fill on in bright low-sun mornings and
## afternoon, washing the ribbon to pale sand in live day frames. 0 through
## the day, so the sunlit earth is untouched. The clipmap owns the fill colour
## and writes the uniform.
const TRAIL_FILL_NIGHT_LO: float = 0.88
const TRAIL_FILL_NIGHT_HI: float = 0.97

func _push_trail_fill(phase: float) -> void:
	if clipmap == null or not clipmap.has_method("set_trail_fill"):
		return
	var night: float = SkyLaw.night_factor(phase)
	clipmap.set_trail_fill(smoothstep(TRAIL_FILL_NIGHT_LO, TRAIL_FILL_NIGHT_HI, night))


func _push_night_lamp(phase: float) -> void:
	var reason: String = SkyLaw.night_light_refusal(_env, player)
	if not reason.is_empty():
		if _night_refusal_logged != reason:
			_night_refusal_logged = reason
			var gl: Node = _glog()
			if gl != null:
				gl.warn("GlobeWorld: the night light is dark -- " + reason)
		return
	_night_refusal_logged = ""
	var lamp: OmniLight3D = _night_lamp_for(player)
	if lamp == null:
		return
	var energy: float = SkyLaw.lamp_energy(phase)
	lamp.light_energy = energy
	lamp.visible = energy > 0.0


## The body's lamp, built on first need and MOVED with the body on a respawn
## (one lamp per world: a second would double the light and never be freed).
func _night_lamp_for(body: Node) -> OmniLight3D:
	if body == null:
		return null
	if _night_lamp != null and _night_lamp.get_parent() != body:
		var old_parent: Node = _night_lamp.get_parent()
		if old_parent != null:
			old_parent.remove_child(_night_lamp)
		body.add_child(_night_lamp)
	if _night_lamp == null:
		var lamp := OmniLight3D.new()
		lamp.name = "NightLamp"
		lamp.light_color = SkyLaw.LAMP_COLOR
		lamp.omni_range = SkyLaw.LAMP_RANGE_M
		lamp.omni_attenuation = SkyLaw.LAMP_ATTENUATION
		SkyLaw.fade_omni(lamp)
		# A shadow pass per frame is the wrong trade for a walking light: the
		# village props already read from the moon fill and the sun's cascades.
		lamp.shadow_enabled = false
		# OUTSIDE the body's own bounds. A lamp inside the torso lights only the
		# inward-facing half of a closed mesh, which is exactly how the player
		# came out as a black dome in the first merged night frame.
		lamp.position = SkyLaw.lamp_offset(body)
		var seat_reason: String = SkyLaw.lamp_offset_refusal(body)
		if not seat_reason.is_empty():
			var gl: Node = _glog()
			if gl != null:
				gl.warn("NightLamp: " + seat_reason)
		body.add_child(lamp)
		_night_lamp = lamp
	return _night_lamp


## How far the arena stone sits from the spawn seat, measured along the
## surface. Wider than the trigger box (10 m) plus a body width, so a spawn
## is never inside it.
const ARENA_STONE_ARC_M: float = 26.0

## S10: the arena gateway trigger at the village edge. An Area3D under
## world_root (shift-invariant: it rides the world rebase like every
## other planet-bound node) whose body_entered fires InstanceService.
func _build_arena_gateway() -> void:
	var GatewayScript = load("res://scenes/worlds/arena_gateway.gd")
	var gateway: Area3D = GatewayScript.new()
	gateway.zone_id = "zone_arena_coliseum"
	gateway.name = "ArenaGateway"
	# East of spawn on the sand line, ON the walk surface (a fixed radius + 1
	# would be buried under the plaza at planet scale -- 9 m of terrain above
	# the bare shell) and lifted a body-height so the walking player crosses it.
	#
	# The direction is an ARC off the spawn seat. `Vector3(14,0,0).normalized()`
	# -- the line that stood here -- is the SPAWN's own direction (SPAWN_CENTER
	# is +X), so the 10 x 6 x 4 trigger box sat 1 m ABOVE the spawn, not east of
	# it. Every fresh body spawned inside the arena gate, queued for the bout
	# and was carried into the coliseum ~1 s after boot (measured on the ring:
	# "Player exited zone zone_village_center" -> "Entered: Haven Coliseum"
	# before the first walk). An arc keeps the stone off the spawn: the tangent
	# east is the same frame TerrainGen uses for its own bearings.
	var up: Vector3 = _spawn_dir()
	var east: Vector3 = Vector3(0.0, 1.0, 0.0).cross(up).normalized()
	var arc: float = ARENA_STONE_ARC_M / maxf(1.0, planet_radius)
	var gw_dir: Vector3 = (up * cos(arc) + east * sin(arc)).normalized()
	var gw_r: float = planet_radius + TILE_LIFT \
		+ (clipmap.walk_surface_h(gw_dir) if clipmap else 0.0) + 1.0
	gateway.position = gw_dir * gw_r
	world_root.add_child(gateway)
	arena_gateway = gateway


var arena_gateway: Node3D = null


## THE STARTER VILLAGE PROTO (the ledger's parked build): the authored
## boots-and-stalls village on the spawn plaza flats -- hall, forge
## stall, signpost riding the plaza's own laws (exact flat ground,
## dry apron, cartway bent around the ring). Placed on the SAME frame
## the gateway rides, colliders via the one-law prop belt.
func _build_starter_village() -> void:
	var SV: GDScript = load("res://entities/starter_village.gd")
	starter_village = SV.build(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))
	# The plaza fill's energy is the sky law's, pushed every frame (see
	# _push_village_fill): the builder owns the node, this scene owns the clock.
	_village_law = SV
	_village_fill = starter_village.get_node_or_null("VillageFill") as OmniLight3D
	# THE GAME-FUNCTION PROPS (turn 15, the owner's law): the ankh
	# shrine, moon gate, and bout queue stones ride the same walk-law
	# frame under the village's own root (the props' dir-bearing
	# block sits 120..-150 deg around the plaza, so they clear the
	# authored structures' bearings).
	var VP: GDScript = load("res://entities/village_props.gd")
	VP.build_village(starter_village, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))


## THE CAPITOL MONOLITH (the ledger's coast build): the authored
## megalith the road law walks the cart to -- the arrival anchor ring
## points here; the structure rides the same authored-install frame
## the village carries.
func _build_capitol_monolith() -> void:
	var CM: GDScript = load("res://entities/capitol_monolith.gd")
	capitol_monolith = CM.build(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))
	# THE CAPITOL PROPS (same turn-15 law): ankh, moon gate, bout
	# stones -- the plaza beats ride the plaza flat in the strand's
	# own tangent frame so the city plaza carries them too.
	var VP2: GDScript = load("res://entities/village_props.gd")
	VP2.build_capitol(capitol_monolith, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))


var starter_village: Node3D = null


## ROUND 24: the hub notice boards and lore sources. One ReadableProp per
## declared record standing near its zone's seat / bind point. Underworld
## records (zone world_id != main) are placed by globe_underworld; here they
## are skipped so no readable lands on the surface sphere.
func _build_hub_readables() -> void:
	var VP: GDScript = load("res://entities/readable_prop.gd")
	var ds = get_node_or_null("/root/DataService")
	if VP == null or ds == null:
		_log_backend("warn", "GlobeWorld: hub readables idle (DataService or readable_prop missing)")
		return
	var made := 0
	if ds.has_method("get_all_notice_boards"):
		for board in ds.get_all_notice_boards():
			if board == null:
				continue
			if _spawn_readable_prop(VP, ds, "notice_board", str(board.id), str(board.zone_id), \
					str(board.display_name), str(board.mount_kind), board.world_offset):
				made += 1
	if ds.has_method("get_all_lore_sources"):
		for src in ds.get_all_lore_sources():
			if src == null:
				continue
			if "landmark_id" in src and str(src.landmark_id) != "":
				if _spawn_landmark_lore_prop(VP, ds, src):
					made += 1
				continue
			if _spawn_readable_prop(VP, ds, "lore", str(src.id), str(src.zone_id), \
					str(src.display_name), str(src.kind), src.world_offset):
				made += 1
	if ds.has_method("get_all_mail_posts"):
		for post in ds.get_all_mail_posts():
			if post == null:
				continue
			if _spawn_readable_prop(VP, ds, "mail_post", str(post.id), str(post.zone_id), \
					str(post.display_name), "mail_post", post.world_offset):
				made += 1
	_log_backend("info", "GlobeWorld: hub readables placed (%d)" % made)


func _spawn_readable_prop(VP: GDScript, ds, kind: String, record_id: String,
		zone_id: String, shown_name: String, prop_kind: String, offset: Vector3) -> bool:
	if ds == null or not ds.has_method("get_zone"):
		return false
	var zone = ds.get_zone(zone_id)
	if zone == null:
		return false
	if "world_id" in zone and str(zone.world_id) != "" and str(zone.world_id) != "main":
		return false
	var anchor: Vector3
	if "zone_seat_dir" in zone and (zone.zone_seat_dir as Vector3).length_squared() > 0.25:
		anchor = (zone.zone_seat_dir as Vector3).normalized() * planet_radius
	else:
		anchor = TerrainGenRef.SPAWN_CENTER.normalized() * planet_radius
	var planar: Vector3 = (zone.bind_point as Vector3) + offset
	var pos: Vector3 = ZoneSpawnerRef.planar_to_surface(planar, anchor, planet_radius, TILE_LIFT)
	var node: Node3D = VP.new()
	node.name = "Readable_" + record_id
	node.call("setup", kind, record_id, zone_id, shown_name, prop_kind)
	world_root.add_child(node)
	node.position = pos
	var dir: Vector3 = pos.normalized()
	if dir.length_squared() > 0.0001:
		_align_radial(node, dir)
	return true


## A landmark readable (round 17): a lore source that names a landmark stands
## at that landmark's own seat, not at the zone bind point. Its world_offset is
## a tangent-frame offset from the seat's dir; the node is seated on the drawn
## ground at that spot, and only a landmark the world actually built can carry
## one. Round 20: a band landmark (Home Ring) has no single dir; its readable
## names an anchor point (`landmark_anchor_id`) and stands at that anchor's
## built structure.
func _spawn_landmark_lore_prop(VP: GDScript, ds, src) -> bool:
	if ds == null or not ds.has_method("get_landmark"):
		return false
	var lm_id := str(src.landmark_id)
	var lm = ds.get_landmark(lm_id)
	if lm == null:
		return false
	if "world_id" in lm and str(lm.world_id) != "" and str(lm.world_id) != "main":
		return false
	var seat_key: String = lm_id
	var dir: Vector3 = Vector3.ZERO
	if lm.has_position():
		dir = lm.dir_normalized()
	elif lm.has_anchors():
		var anchor_id := str(src.landmark_anchor_id)
		if anchor_id == "":
			return false
		seat_key = lm_id + "__" + anchor_id
		dir = lm.anchor_dir(anchor_id)
		if dir.length_squared() < 0.000001:
			return false
	else:
		return false
	if not biome_landmarks.has(seat_key):
		return false
	var BL: GDScript = load("res://entities/biome_landmark.gd")
	if BL == null:
		return false
	var frame: Basis = BL.surface_basis(dir)
	var offset: Vector3 = src.world_offset
	var local: Vector3 = frame.x * offset.x + frame.z * offset.z
	var spot: Vector3 = (dir * planet_radius + local).normalized()
	var h: float = 0.0
	if clipmap != null and clipmap.has_method("walk_surface_h"):
		h = float(clipmap.walk_surface_h(spot))
	else:
		h = TerrainGenRef.terrain_height(spot, TerrainGenRef.world_seed_bytes())
	var node: Node3D = VP.new()
	node.name = "Readable_" + str(src.id)
	node.call("setup", "lore", str(src.id), str(src.zone_id), str(src.display_name), str(src.kind))
	world_root.add_child(node)
	# world_offset.y lifts a readable onto a raised structure deck (the
	# Sundered Strait tide beacon); every ground-seat source leaves it 0.
	node.position = spot * (planet_radius + TILE_LIFT + h + offset.y)
	_align_radial(node, spot)
	return true
## The village's plaza fill and the law that owns its energy (round 41).
var _village_fill: OmniLight3D = null
var _village_law: GDScript = null
var capitol_monolith: Node3D = null
var pans_monolith: Node3D = null
## Round 15: the procedural biome landmarks built at their atlas rows,
## keyed by landmark id (e.g. "landmark_biome_badlands_arch").
var biome_landmarks: Dictionary = {}
## T077-SYN-R7BHC: the plaza-skirt + shore-tideline garnish receipt from
## `entities/detail_garnish.gd` ({hub, shore, kinds, ...}); {} until built.
var world_garnish: Dictionary = {}
var pans_ferry_vessel: Node3D = null
var pier_beacon: Node3D = null
var moor_guide: Node3D = null


const FERRY_VESSEL_LAW = preload("res://entities/ferry_vessel.gd")
const HARBOR_LIGHTS = preload("res://entities/harbor_lights.gd")

## THE PANS MONOLITH (the far country's marker): the Sun Pans
## waypoint's own installation -- a sunbaked obelisk + mooring flank
## standing on the atoll's outer bank, riding the same authored
## install frame the capitol carries. The gateway pin
## (data/gateways/waypoint_sun_pans.tres) registers the walk-up law;
## this is the ART the pin points at.
func _build_pans_monolith() -> void:
	var PM: GDScript = load("res://entities/pans_monolith.gd")
	pans_monolith = PM.build(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"))


## BIOME LANDMARKS (round 15): every atlas row whose id starts
## `landmark_biome_` and names a known kind stands its own procedural
## structure at the landmark's dir, on the same drawn-surface seat the
## monoliths ride. The placement door lives in entities/biome_landmark.gd;
## this wave is only the world's hand-off (atlas rows + surface lift).
func _build_biome_landmarks() -> bool:
	var DS = get_node_or_null("/root/DataService")
	if DS != null and DS.has_method("get_all_landmarks"):
		var BL: GDScript = load("res://entities/biome_landmark.gd")
		var ground_h: Callable
		if clipmap != null:
			ground_h = Callable(clipmap, "walk_surface_h")
		else:
			ground_h = func(d: Vector3) -> float:
				return TerrainGenRef.terrain_height(d, TerrainGenRef.world_seed_bytes())
		biome_landmarks = BL.place_landmarks(world_root, DS.get_all_landmarks(),
			planet_radius, TILE_LIFT, ground_h)
	_dress_biome_landmarks()
	# T077-SYN-R7BHC (issue #341): the plaza skirt and the shore tideline ride
	# the same wave whether or not the atlas holds any landmark rows.
	_dress_world_garnish()
	return true


## THE WORLD GARNISH (T077-SYN-R7BHC, issue #341): the rest of the 23
## per-instance detail builders' live caller. `_dress_biome_landmarks` covers
## 10 of the 22 detail kinds; `entities/detail_garnish.gd` dresses the spawn
## plaza skirt (FLOWER .. ORE, 11 kinds) and the nearest shore tideline
## (SHELL, WRACK, REED, CATTAIL, MARISCO), all through `place_detail`. The
## receipt lands in `world_garnish`; the nodes carry `dress_kind` /
## `dress_source` meta so the probes can count what really landed.
func _dress_world_garnish() -> void:
	if clipmap == null or not clipmap.has_method("prop_layer") or not clipmap.has_method("walk_surface_h"):
		return
	var layer = clipmap.prop_layer()
	if layer == null:
		return
	var DG: GDScript = load("res://entities/detail_garnish.gd")
	if DG == null:
		return
	var frame_seats: Array = []
	if starter_village != null and is_instance_valid(starter_village) and starter_village.has_meta("village_frames"):
		var report: Variant = starter_village.get_meta("village_frames")
		if report is Dictionary:
			frame_seats = (report as Dictionary).get("seats", [])
	world_garnish = DG.dress(world_root, layer, clipmap, planet_radius, TILE_LIFT, frame_seats)


## THE LANDMARK DRESS (issue #341): each authored biome landmark wears five
## to eight single details placed through `PropLayer.place_detail` -- the
## per-instance detail law (`_build_flower` .. `_build_pinesapling`) has its
## live caller here, outside the chunk scatter. Deterministic bearings around
## the base, seated on the drawn ground the landmark itself rides; paint only
## (no harvest registration, because the hand-placed records carry no site_id).
## The table spreads the 17 land kinds across the five landmark kinds (the
## five shore kinds land at the tideline in `_dress_world_garnish`).
func _dress_biome_landmarks() -> void:
	if biome_landmarks.is_empty() or clipmap == null or not clipmap.has_method("prop_layer"):
		return
	var layer = clipmap.prop_layer()
	if layer == null:
		return
	var PL = load("res://core/world/prop_layer.gd")
	var BL = load("res://entities/biome_landmark.gd")
	var dress: Dictionary = {
		"badlands_arch": [PL.KIND_CACTUS, PL.KIND_DRYGRASS, PL.KIND_PANSCRUB, PL.KIND_ORE,
			PL.KIND_ORE, PL.KIND_BUSH, PL.KIND_STUMP, PL.KIND_LOG],
		"jungle_shrine": [PL.KIND_FERN, PL.KIND_MUSHROOM, PL.KIND_BROADLEAF, PL.KIND_FLOWER,
			PL.KIND_LOG, PL.KIND_MYCELIUM, PL.KIND_BERRY, PL.KIND_TALLGRASS],
		"taiga_stela": [PL.KIND_PINESAPLING, PL.KIND_LICHEN, PL.KIND_LICHEN, PL.KIND_BERRY,
			PL.KIND_LOG, PL.KIND_STUMP, PL.KIND_BUSH, PL.KIND_MUSHROOM],
		"savanna_totem": [PL.KIND_PANSCRUB, PL.KIND_DRYGRASS, PL.KIND_WILDFLOWER, PL.KIND_TALLGRASS,
			PL.KIND_FLOWER, PL.KIND_STUMP, PL.KIND_ORE, PL.KIND_BUSH],
		"tundra_cairn": [PL.KIND_LICHEN, PL.KIND_DRYGRASS, PL.KIND_PANSCRUB, PL.KIND_STUMP,
			PL.KIND_ORE, PL.KIND_LOG, PL.KIND_BUSH],
		"swamp_causeway": [PL.KIND_BROADLEAF, PL.KIND_FERN, PL.KIND_MUSHROOM, PL.KIND_REED,
			PL.KIND_TALLGRASS, PL.KIND_LOG, PL.KIND_LICHEN, PL.KIND_BUSH],
	}
	var dress_root := Node3D.new()
	dress_root.name = "BiomeLandmarkDress"
	world_root.add_child(dress_root)
	for id in biome_landmarks.keys():
		var node: Node3D = biome_landmarks[id]
		if node == null or not is_instance_valid(node):
			continue
		var kind: String = str(BL.kind_for_landmark(str(id)))
		var row: Array = dress.get(kind, [])
		if row.is_empty():
			continue
		var dir: Vector3 = node.position.normalized()
		var frame: Basis = BL.surface_basis(dir)
		for i in range(row.size()):
			var ang: float = TAU * float(i) / float(row.size()) + 0.9
			var reach: float = 6.5 + 1.3 * float(i)
			var local: Vector3 = frame.x * (cos(ang) * reach) + frame.z * (sin(ang) * reach)
			var spot: Vector3 = (dir * planet_radius + local).normalized()
			var h: float = float(clipmap.walk_surface_h(spot))
			if kind == "swamp_causeway":
				# ROUND 31: land dress stays on the mud bank, never underwater.
				var ws_row: float = float(TerrainGenRef.hydro_water_surface(spot, clipmap.world_seed))
				if ws_row > -1.0e8 and ws_row > h + 0.05:
					continue
			var rec: Dictionary = PL.detail_record(int(row[i]), spot, h,
				{"yaw": ang * 1.7 + float(i) * 0.6, "tint": 0.35 + 0.15 * float(i), "hue": 0.4 + 0.1 * float(i)})
			var placed: Node3D = layer.place_detail(rec, dress_root)
			if placed != null:
				placed.set_meta("dress_kind", int(row[i]))
				placed.set_meta("dress_source", "landmark")
		if kind == "swamp_causeway":
			# ROUND 31: the reeds/cattails stand in a real belt around the
			# basin waterline, sampled against the ground + water laws.
			for i in range(24):
				var ang_m: float = TAU * float(i) / 24.0 + 0.37
				var reach_m: float = 4.2 + 22.5 * fposmod(float(i) * 0.6180339 + 0.17, 1.0)
				var loc_m: Vector3 = frame.x * (cos(ang_m) * reach_m) + frame.z * (sin(ang_m) * reach_m)
				var spot_m: Vector3 = (dir * planet_radius + loc_m).normalized()
				var h_m: float = float(clipmap.walk_surface_h(spot_m))
				var ws_m: float = float(TerrainGenRef.hydro_water_surface(spot_m, clipmap.world_seed))
				if ws_m < -1.0e8:
					continue
				var gap_m: float = h_m - ws_m
				var mkind: int = -1
				if gap_m <= 0.12 and gap_m >= -0.78:
					mkind = PL.KIND_CATTAIL if i % 3 == 0 else PL.KIND_REED
				elif gap_m > 0.12 and gap_m < 0.85:
					mkind = PL.KIND_TALLGRASS if i % 2 == 0 else PL.KIND_FERN
				if mkind < 0:
					continue
				var rec_m: Dictionary = PL.detail_record(mkind, spot_m, h_m,
					{"yaw": ang_m * 1.9 + float(i) * 0.4, "tint": 0.4, "hue": 0.35 + 0.1 * float(i % 4)})
				var placed_m: Node3D = layer.place_detail(rec_m, dress_root)
				if placed_m != null:
					placed_m.set_meta("dress_kind", mkind)
					placed_m.set_meta("dress_source", "marsh_belt")
	# Each wrapper holds one leaf per material, so the per-wrapper fold in
	# place_detail cannot fire; fold the auto-named leaves across the wrappers
	# and merge the static MultiMesh parts that share a mesh + material into
	# one batch per part shape (wrappers keep their name and meta).
	dress_root.set_meta("dress_fold", DressMerge.fold_leaves(dress_root))
	dress_root.set_meta("dress_batch", DressMerge.batch_multimeshes(dress_root))


## THE PANS RUNNER (S14.5's boat): the vessel physically rides the
## harbor pier <-> Sun Pans lane. The route + schedule are closed
## form (FerrySchedule off the Concord epoch -- the same math the
## almanac's sailing page and FerryService read); a one-second timer
## tick drives the ride law: berthed at the pier in port, visibly at
## sea during a crossing -- and whoever stands on her deck rides the
## lane with her (the S14.6 carry, one law in place()).
func _build_pans_ferry() -> void:
	var FS = get_node_or_null("/root/FerryService")
	var FV: GDScript = load("res://entities/ferry_vessel.gd")
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var sea: float = Gen.sea_level(clipmap.world_seed) if clipmap else 0.0
	pans_ferry_vessel = FV.build(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"), sea)
	var logb = get_node_or_null("/root/GameLog")
	if FS == null:
		if logb:
			logb.warn("GlobeWorld: FerryService absent -- the Pans Runner stays berthed")
		return
	var ferry = FS.call("get_ferry", "veh_pans_ferry")
	if ferry == null:
		if logb:
			logb.warn("GlobeWorld: veh_pans_ferry not loaded -- the Pans Runner stays berthed")
		return
	# THE DECK WAKE IDENTITY: the vehicle's own route data names the
	# two ports (stamped once at the boot read; the raw .tres stays
	# the one truth -- no magic strings here).
	_wake_vehicle_id = str(ferry.id)
	if ferry.route_gateways != null and ferry.route_gateways.size() >= 2:
		_wake_pier_gateway = str(ferry.route_gateways[0])
		_wake_pans_gateway = str(ferry.route_gateways[ferry.route_gateways.size() - 1])
	# THE WAKE WARP (tier 3): the world owns the placement -- listen
	# for validated warps and put the local body ashore.
	FS.connect("wake_warped", _execute_wake_warp)
	# THE HARBOR LIGHTS (the coast's answer to the stern lantern): a
	# caged beacon beside the pier head and a moor ember guide at the
	# pans bank. Both landings ride the SAME night law
	# (HarborLights.place_night) off the epoch this tick already
	# holds -- lit dusk to dawn, dark to the sun.
	var lane: Array = FERRY_VESSEL_LAW.lane_dirs()
	var HLB = load("res://entities/harbor_lights.gd")
	pier_beacon = HLB.build_pier_beacon(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"), lane[0], sea)
	moor_guide = HLB.build_moor_guide(world_root, planet_radius, TILE_LIFT, \
		Callable(clipmap, "walk_surface_h"), lane[1], sea)
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_pans_ferry_tick.bind(int(ferry.ferries_per_day), \
		float(ferry.first_departure_hour), float(ferry.crossing_hours)))
	add_child(tick)


## ---- THE SUNDERED BARQUE (S14.7.3): the strait's own scheduled ride --
## the data route veh_sundered_barque already declares (6 cast-offs/day,
## first at 5.5 h, a 0.6 h crossing) and the physical hull was the one
## thing missing: the boat now rides the same closed-form FerrySchedule
## law the runner rides, between the two pin dirs ITS OWN gateway data
## names (DataService truth -- never an in-file bearing), carrying who
## stands on her deck (place()'s one carry law) and paying the deck
## wake the same ledger law pays. The 0.5 m/s RUN current stays the
## sea's own flow (the swim step's lane); the crossed arc the BARQUE
## law runs is the wakes'/pins' law.
const BARQUE_VEHICLE := "veh_sundered_barque"
const BARQUE_MOOR_GATEWAY := "waypoint_strait_moor"
const BARQUE_SEAWARD_GATEWAY := "waypoint_strait_seaward"
var sund_ferry_vessel: Node3D = null
var _barque_buoy_moor: Node3D = null
var _barque_buoy_seaward: Node3D = null
var _barque_vehicle_id: String = BARQUE_VEHICLE
var _barque_pier_gateway: String = BARQUE_MOOR_GATEWAY
var _barque_pans_gateway: String = BARQUE_SEAWARD_GATEWAY
var _barque_wake_seen: Dictionary = {}
var _barque_wake_last_t: float = -1.0

func _build_sundered_barque() -> void:
	var FS = get_node_or_null("/root/FerryService")
	var FV: GDScript = load("res://entities/ferry_vessel.gd")
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var sea: float = Gen.sea_level(clipmap.world_seed) if clipmap else 0.0
	var DS = get_node_or_null("/root/DataService")
	var moor: Vector3 = Vector3.ZERO
	var seaward: Vector3 = Vector3.ZERO
	var ok_pins := false
	if DS != null and DS.has_method("get_gateway"):
		var g1 = DS.get_gateway(BARQUE_MOOR_GATEWAY)
		var g2 = DS.get_gateway(BARQUE_SEAWARD_GATEWAY)
		if g1 != null and g2 != null:
			moor = (g1.source_position as Vector3).normalized()
			seaward = (g2.source_position as Vector3).normalized()
			ok_pins = true
	var logb = get_node_or_null("/root/GameLog")
	var ferry = null
	if FS != null:
		ferry = FS.call("get_ferry", BARQUE_VEHICLE)
	if ferry != null and ferry.route_gateways != null and ferry.route_gateways.size() >= 2:
		_barque_vehicle_id = str(ferry.id)
		_barque_pier_gateway = str(ferry.route_gateways[0])
		_barque_pans_gateway = str(ferry.route_gateways[ferry.route_gateways.size() - 1])
	if not ok_pins or ferry == null:
		if logb:
			logb.warn("GlobeWorld: the Sundered barque stays tied up (gateway data or ferry data absent)")
		return
	sund_ferry_vessel = FV.build_barque(world_root, moor, seaward,
		planet_radius, TILE_LIFT,
		Callable(clipmap, "walk_surface_h"), sea)
	# THE HARBOR BUOYS (S14.7.4): the two pins get their floating marks
	# the runner's landings already have lights for -- drum + mast + amber
	# lamp ON the sea line, one flank step off each berth. They ride the
	# SAME night law the other harbor lights do (place_night off the
	# epoch this route's tick already holds).
	var HLB = load("res://entities/harbor_lights.gd")
	if HLB != null and HLB.has_method("build_strait_buoys"):
		var buoys: Array = HLB.call("build_strait_buoys", world_root,
			planet_radius, TILE_LIFT, moor, seaward, sea)
		if buoys.size() == 2:
			_barque_buoy_moor = buoys[0]
			_barque_buoy_seaward = buoys[1]
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_barque_ferry_tick.bind(int(ferry.ferries_per_day),
		float(ferry.first_departure_hour), float(ferry.crossing_hours)))
	add_child(tick)


## The barque's ride-law tick: the SAME closed form the runner runs
## (FerrySchedule.vessel_t off the Concord epoch), place()'s one carry
## law, and its OWN wake text -- the berthing glue stamps the standing
## roster once per berth through record_deck_wake, exactly the ledger
## the dock path and the runner pay.
func _barque_ferry_tick(per_day: int, first_h: float, cross_h: float) -> void:
	if sund_ferry_vessel == null:
		return
	var Schedule = load("res://core/frame/srv/ferry_schedule.gd")
	var sign_svc := _sign()
	var epoch: float = sign_svc.sky_epoch_days() if sign_svc else \
		float(Time.get_unix_time_from_system()) / 86400.0
	var t: float = Schedule.vessel_t(per_day, first_h, cross_h, epoch)
	FERRY_VESSEL_LAW.place(sund_ferry_vessel, t)
	_barque_credit_deck_riders(t)
	# THE BUOY LIGHTS: night law off the same epoch (the runner's harbor
	# law, second route).
	HARBOR_LIGHTS.place_night(_barque_buoy_moor, epoch)
	HARBOR_LIGHTS.place_night(_barque_buoy_seaward, epoch)

func _barque_credit_deck_riders(t: float) -> void:
	var fs = get_node_or_null("/root/FerryService")
	if fs == null or not fs.has_method("record_deck_wake"):
		return
	var sea_before: bool = _barque_wake_last_t > 0.02 and _barque_wake_last_t < 0.98
	if sea_before:
		var end_id: String = _barque_pier_gateway if t <= 0.5 else _barque_pans_gateway
		for id in _barque_wake_seen:
			fs.call("record_deck_wake", str(_barque_wake_seen[id]), _barque_vehicle_id, end_id)
		_barque_wake_seen.clear()
	var at_sea: bool = t > 0.02 and t < 0.98
	if at_sea:
		var roster: Dictionary = sund_ferry_vessel.get_meta("ride_roster") \
			if sund_ferry_vessel.has_meta("ride_roster") else {}
		for id in roster:
			var b: Node = instance_from_id(id)
			if b == null or not is_instance_valid(b):
				continue
			# Players ride as physics bodies; NPC rosters (code-moved
			# Entities) are never credited -- no purse.
			if not (b is CharacterBody3D):
				continue
			var pid = b.get("entity_id")
			if pid == null or str(pid) == "":
				continue
			_barque_wake_seen[id] = str(pid)
	_barque_wake_last_t = t


## THE AUTHORED GATHERERS: the world registers the harvest sites the catalog
## authors (data/balance/harvest_nodes.tres) through HarvestService's one
## install door. Until this call existed NO shipped node was ever registered
## (registration lived only in probes), so two authored loot tables
## (`loot_copper_seam`, `loot_salvage_yard`) named no node and their rows never
## rolled. A direct scene run or a headless boot may reach here before the
## data pass, so the lazy-load follows the zone-def pattern (on demand, never
## an assumption that something else already ran).
## THE DRAWN NODES: the harvest catalog is installed before the clipmap
## exists, so the view is built here, after the renderer that owns the draw
## lift. The lift comes from the prop layer (the same value every tree and rock
## rides), never from a literal; a world with no clipmap says so and leaves
## the nodes undrawn rather than seating them under the mesh.
func _install_harvest_view() -> void:
	var hs = get_node_or_null("/root/HarvestService")
	if hs == null or not hs.has_method("node_ids"):
		return
	if clipmap == null:
		GameLog.warn("GlobeWorld: no clipmap -- harvest nodes stay undrawn")
		return
	var lift := 0.0
	var layer = clipmap.prop_layer() if clipmap.has_method("prop_layer") else null
	if layer != null and "ground_lift" in layer:
		lift = float(layer.ground_lift)
	var View = load("res://scenes/worlds/harvest_nodes_view.gd")
	if View == null:
		GameLog.warn("GlobeWorld: harvest node view missing -- nodes stay undrawn")
		return
	View.build(world_root, hs, lift)


func _install_authored_harvest() -> void:
	var hs = get_node_or_null("/root/HarvestService")
	var ds = get_node_or_null("/root/DataService")
	if hs == null or ds == null:
		return
	if not hs.has_method("install_catalog") or not ds.has_method("get_harvest_nodes"):
		return
	var rows: Array = ds.get_harvest_nodes()
	if rows.is_empty() and not bool(ds.get("_loaded")) and ds.has_method("load_all_data"):
		ds.load_all_data()
		rows = ds.get_harvest_nodes()
	var report: Dictionary = hs.install_catalog(rows)
	GameLog.info("GlobeWorld: harvest catalog -> %d installed, %d already, %d refused" % [
		int(report.get("installed", 0)), int(report.get("already", 0)),
		(report.get("refused", []) as Array).size()])


## THE DEEP GARDEN BINDER (S14.7.3): the paint now follows the truth --
## one world-side listener joins HarvestService's harvest/respawn
## signals and hides each bed's grove while ALL three of its plants are
## depleted (the cove stands empty), reveals it when any respawn lands.
func _install_garden_binder() -> void:
	var BGB = load("res://entities/deep_garden_binder.gd")
	if BGB != null and BGB.has_method("bind"):
		BGB.call("bind", world_root)


## The ride law's tick: FerrySchedule.vessel_t is the ONE law -- the
## closed-form berth alternation. Mid-crossing it rides the crossing
## clock (mirrored on the return run); in port the boat WAITS at the
## next cast-off's origin, so the boarding end always has her and the
## pans moor visibly holds her between sailings (the boat never
## teleport-returns unseen). After the carry, the DECK WAKE glue: a
## body who stood the sea ticks earns the wake when the boat next
## berths (the same ledger the dock path pays).
func _pans_ferry_tick(per_day: int, first_h: float, cross_h: float) -> void:
	if pans_ferry_vessel == null:
		return
	var Schedule = load("res://core/frame/srv/ferry_schedule.gd")
	var sign_svc := _sign()
	var epoch: float = sign_svc.sky_epoch_days() if sign_svc else \
		float(Time.get_unix_time_from_system()) / 86400.0
	var t: float = Schedule.vessel_t(per_day, first_h, cross_h, epoch)
	FERRY_VESSEL_LAW.place(pans_ferry_vessel, t)
	_wake_credit_deck_riders(t)
	# THE HARBOR LIGHTS: the night law's tick (same epoch, one sky).
	HARBOR_LIGHTS.place_night(pier_beacon, epoch)
	HARBOR_LIGHTS.place_night(moor_guide, epoch)


## THE DECK WAKE (S14.6): the tick glue. Riders standing on the deck
## are marked on every SEA tick (the carry law's roster); the tick
## AFTER a sea tick that lands on a berth credits every marked player
## ONCE through FerryService.record_deck_wake. A pier-standing idle
## between cast-offs never earns (no sea tick preceded); a step-off
## before the berth never earns (never marked at the berthing tick).
## Identity comes from the VEHICLE'S OWN ROUTE DATA (stamped at the
## boot read; the fallback vehicle id is the pans runner's).
const WAKE_FALLBACK_VEHICLE := "veh_pans_ferry"
var _wake_vehicle_id: String = WAKE_FALLBACK_VEHICLE
var _wake_pier_gateway: String = "waypoint_capitol_pier"
var _wake_pans_gateway: String = "waypoint_sun_pans"
var _deck_wake_seen: Dictionary = {}
var _deck_wake_last_t: float = -1.0

func _wake_credit_deck_riders(t: float) -> void:
	var fs = get_node_or_null("/root/FerryService")
	if fs == null or not fs.has_method("record_deck_wake"):
		return
	var sea_before: bool = _deck_wake_last_t > 0.02 and _deck_wake_last_t < 0.98
	if sea_before:
		var end_id: String = _wake_pier_gateway if t <= 0.5 else _wake_pans_gateway
		for id in _deck_wake_seen:
			fs.call("record_deck_wake", str(_deck_wake_seen[id]), _wake_vehicle_id, end_id)
		_deck_wake_seen.clear()
	var at_sea: bool = t > 0.02 and t < 0.98
	if at_sea:
		var roster: Dictionary = pans_ferry_vessel.get_meta("ride_roster") \
			if pans_ferry_vessel.has_meta("ride_roster") else {}
		for id in roster:
			var b: Node = instance_from_id(id)
			if b == null or not is_instance_valid(b):
				continue
			# Players ride as physics bodies; NPC rosters (# carried
			# code-moved Entities) are never credited -- no purse.
			if not (b is CharacterBody3D):
				continue
			var pid = b.get("entity_id")
			if pid == null or str(pid) == "":
				continue
			_deck_wake_seen[id] = str(pid)
	_deck_wake_last_t = t


## THE WAKE WARP (tier 3): the world owns the placement. Only the
## LOCAL body moves (a foreign player id is a warning, never a
## yank); the landing is the destination pin's own spot: the pier
## head's deck top at the pier gateway, the moor bank at the pans
## gateway. World-root-local coords converted through the root's
## global transform -- the floating origin law handled once.
func _execute_wake_warp(player_id: String, vehicle_id: String, gateway_id: String) -> void:
	var logb = get_node_or_null("/root/GameLog")
	if player == null:
		return
	if str(player.entity_id) != str(player_id):
		if logb:
			logb.warn("GlobeWorld: wake warp ignored for non-local body %s" % player_id)
		return
	# The route owns its landing law: the runner's two landings are the
	# capitol pier and the pans moor bank; the barque's are HER OWN two
	# pins (the strait's moor and seaward marks). One wake signal, one
	# vehicle-true landing.
	var local: Vector3 = _barque_wake_landing(gateway_id) \
		if vehicle_id == _barque_vehicle_id else _wake_landing(gateway_id)
	if local == Vector3.INF:
		if logb:
			logb.warn("GlobeWorld: wake warp has no landing for %s" % gateway_id)
		return
	player.global_position = world_root.global_transform * local
	player.velocity = Vector3.ZERO
	if logb:
		logb.info("GlobeWorld: the wake carries %s ashore at %s" % [player_id, gateway_id])


## The landing spot (WORLD-ROOT-LOCAL) for a wake-warp gateway: the
## vessel law's own lane dirs keep both ends one derivation; walk
## height comes from the clipmap's single ground law.
func _wake_landing(gateway_id: String) -> Vector3:
	var lane: Array = FERRY_VESSEL_LAW.lane_dirs()
	var dir: Vector3
	var stand_extra: float
	if gateway_id == _wake_pier_gateway:
		# THE PIER HEAD DECK TOP (TerrainGen's pier law): land on the head
		# itself, over the water, at max(walk + 0.14, sea + PIER_DECK_CLEAR).
		dir = TerrainGenRef.pier_head_dir()
		stand_extra = float(TerrainGenRef.PIER_DECK_CLEAR) + 0.95
	elif gateway_id == _wake_pans_gateway:
		dir = lane[1]
		stand_extra = 0.6 + 0.95    # the moor bank + body center
	else:
		return Vector3.INF
	var walk: float = float(clipmap.walk_surface_h(dir.normalized())) if clipmap else 0.0
	if gateway_id == _wake_pier_gateway and clipmap != null:
		walk = maxf(walk, TerrainGenRef.sea_level(clipmap.world_seed))
	return dir.normalized() * (planet_radius + walk + stand_extra)


## THE BARQUE'S LANDINGS (the dock-warp tier's second route): the wake
## steps between her two pins. The dir comes from the VESSEL'S OWN
## metas (the lane the hull rides is the lane the sailor lands on --
## never a re-derived bearing), and the body never spawns UNDER the
## sea: the vessel law's own max(walk, sea) clamp keeps the landing at
## or above the water line, drowning takes the body only by its own
## swim, never by a warp.
func _barque_wake_landing(gateway_id: String) -> Vector3:
	if sund_ferry_vessel == null:
		return Vector3.INF
	var lane_a: Vector3 = sund_ferry_vessel.get_meta("lane_a")
	var lane_b: Vector3 = sund_ferry_vessel.get_meta("lane_b")
	var dir: Vector3
	if gateway_id == _barque_pier_gateway:
		dir = lane_a.normalized()
	elif gateway_id == _barque_pans_gateway:
		dir = lane_b.normalized()
	else:
		return Vector3.INF
	var walk: float = float(clipmap.walk_surface_h(dir)) if clipmap else 0.0
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var sea: float = Gen.sea_level(clipmap.world_seed) if clipmap else 0.0
	# the moor-bank law's stand (bank + body center) + the sea clamp
	return dir * (planet_radius + maxf(walk, sea) + 0.6 + 0.95)


## THE TOWN ROSTERS (the owner's turn-15 law: "the starter village
## should have all the NPCs; capitol too"). On the PLANAR world the
## spawn_all_offering_npcs path places NPCs from zone bind points;
## on the GLOBE planar coords are meaningless (the underworld's own
## camp-keeper law answers this: the owning globe scene spawns its
## NPCs itself in its own frame). The village four stand around the
## spawn plaza's tangent frame; the capitol two stand in the strand
## frame -- each riding its dir's walk lift + a stall raise.
## Ducks SpawnService like the underworld does (script-mode safe).
##
## The rosters are AUTHORED CONTENT (#192): `town_npcs` in
## data/world_content/world_content_<world>.tres names every seat as
## (npc_id, bearing_deg, reach_rad, frame). The two per-plaza constants this
## replaced (the village roster and the capitol roster -- see the record's own
## notes for their history) implied the frame by WHICH constant a row sat in;
## the record SAYS it, so a row cannot silently move plazas.
const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")
## frame id -> the tangent frame its bearings ride, resolved at placement time.
const NPC_FRAME_SPAWN: String = "spawn"
const NPC_FRAME_CAPITOL: String = "capitol"


func _build_town_npcs() -> void:
	var SS = get_node_or_null("/root/SpawnService")
	var DS = get_node_or_null("/root/DataService")
	if SS == null or DS == null or not SS.has_method("spawn_npc_entity"):
		_log_backend("warn", "GlobeWorld: town NPCs idle (SpawnService/DataService absent)")
		return
	# THE ROSTER IS THE RECORD. No record, no roster: say so by name rather
	# than fall back to a table in code.
	var content = DS.get_world_content(_content_world_id()) if DS.has_method("get_world_content") else null
	if content == null:
		_log_backend("error", "GlobeWorld: no world content record for '%s' -- town rosters REFUSED (author data/world_content/world_content_*.tres)" % _content_world_id())
		return
	var plan: Array = content.town_npc_plan()
	var empty_reason: String = str(content.category_refusal("town_npcs"))
	if empty_reason != "":
		_log_backend("warn", "GlobeWorld: %s -- zero town NPCs" % empty_reason)
		return
	var village: int = 0
	var capitol: int = 0
	for entry in plan:
		var frame := str(entry["frame"])
		if frame == NPC_FRAME_CAPITOL:
			_spawn_town_npc(str(entry["npc_id"]), TerrainGenRef.capitol_plaza_dir(), \
				float(entry["bearing_deg"]), float(entry["reach_rad"]), SS, DS, capitol_monolith)
			capitol += 1
		elif frame == NPC_FRAME_SPAWN:
			_spawn_town_npc(str(entry["npc_id"]), TerrainGenRef.SPAWN_CENTER, \
				float(entry["bearing_deg"]), float(entry["reach_rad"]), SS, DS, starter_village)
			village += 1
		else:
			# The record's own validator refuses an unknown frame, so this
			# is only reachable for a record installed before that leg.
			_log_backend("warn", "GlobeWorld: town NPC '%s' rides unknown frame '%s'; not placed" % [str(entry["npc_id"]), frame])
	_log_backend("info", "GlobeWorld: town rosters placed (%d village, %d capitol)" % [village, capitol])


## One town NPC at `center`'s tangent bearing `reach` out, riding the
## walk law's lift; reparented under `parent_root` so it folds away
## with the globe (the underworld's reparent law). Zone bookkeeping
## rides the NPCData's own zone_id (quest TALK credit stays lawful).
func _spawn_town_npc(npc_id: String, center: Vector3, bearing_deg: float,
		reach: float, SS, DS, parent_root: Node3D) -> void:
	var npc_data = DS.get_npc(npc_id) if DS.has_method("get_npc") else null
	if npc_data == null:
		_log_backend("warn", "GlobeWorld: %s missing; the beat stays empty" % npc_id)
		return
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	# THE BENCH-CLEAR REACH (the same law starter_village.build carries):
	# the authored reaches are ANGULAR (the planet-scale layout), but a
	# bench/prototype radius collapses them to ~1 m -- 17 solid NPC bodies
	# piled on the spawn and boxed the player in (the globe probe's auto-
	# walk wedged at 6.5 m against a town merchant). Pad every reach out to
	# a scale-free 8 m floor when the radius is a bench; the planet keeps
	# the authored layout (floor 0 above 1000 m).
	var reach_floor: float = maxf(0.0, 8.0 / maxf(planet_radius, 1.0))
	if planet_radius > 1000.0:
		reach_floor = 0.0
	var eff_reach: float = maxf(reach, reach_floor)
	var rad: float = deg_to_rad(bearing_deg)
	var dir: Vector3 = (center + east * (eff_reach * cos(rad)) \
		+ north * (eff_reach * sin(rad))).normalized()
	var surface: Vector3 = dir * (planet_radius + TILE_LIFT \
		+ float(clipmap.walk_surface_h(dir)))
	var zone_id: String = str(npc_data.get("zone_id")) if "zone_id" in npc_data else ""
	# THE ROSTER OWNS THE SEAT. If a body for this id already lives (the
	# planar offering sweep boots before this family on some paths), adopt it
	# and move it here instead of spawning a twin: two elders meant two seats
	# and a TALK could pick the wrong one. `claim_npc` is SpawnService's one
	# registry for "this id is placed".
	var entity = SS.live_npc(npc_id) if SS.has_method("live_npc") else null
	if entity == null:
		entity = SS.spawn_npc_entity(zone_id, surface, npc_data)
	if entity == null:
		return
	# Reparent under the town root (globe content, not persistent
	# world state) -- the underworld's fold-away law.
	if entity.get_parent() != parent_root and entity.get_parent() != null:
		entity.get_parent().remove_child(entity)
		parent_root.add_child(entity)
	entity.global_position = world_root.global_position + surface
	if SS.has_method("claim_npc"):
		SS.claim_npc(npc_id, entity)
	# Radial-align the body (local +Y = surface up) then face it. Without
	# this the NPC kept world-Y up (tilted off the sphere -- the sideways
	# bug) and an identity facing (the backwards bug). Enemies get both
	# laws via EnemyAI._entity_up + enemy.gd; gates/portals call
	# _align_radial. NPCData.spawn_rotation is a yaw around local up:
	# default 0 faces the plaza (inward), any authored value rotates it.
	_align_radial(entity, dir)
	_face_npc(entity, dir, center, npc_data)


## Face a placed NPC: yaw around its own local up. Default (spawn_rotation 0)
## looks back toward the plaza center -- inward -- so a plaza ring reads as
## facing the player who walks in. An authored spawn_rotation (radians) is an
## offset from that inward facing.
func _face_npc(entity: Node3D, dir: Vector3, center: Vector3, npc_data) -> void:
	var up: Vector3 = dir
	# THE INWARD TANGENT (measured 2026-12-14): the old line was
	# `(-dir).slide(up)` with `up == dir`, which is exactly the zero vector, so
	# the guard ALWAYS fired and no town NPC was ever turned -- all 17 kept their
	# spawn yaw and stood 89.9-90.9 deg off inward, side-on to a player walking
	# into the plaza. The plaza centre is a DIRECTION on the sphere, so the part
	# of it that points inward is that direction projected onto the horizon.
	var to_center: Vector3 = center.slide(up)
	if to_center.length_squared() < 0.000000001:
		return
	to_center = to_center.normalized()
	var yaw: float = float(npc_data.get("spawn_rotation")) if "spawn_rotation" in npc_data else 0.0
	var fwd: Vector3 = to_center.rotated(up, yaw).normalized()
	entity.global_transform.basis = Basis.looking_at(fwd, up)


## PLANAR-RETIREMENT STEP 2: the globe's wildlife. Places each roster
## enemy on the spawn plaza's tangent frame via the town-NPC walk law
## (bearing + reach out, riding the terrain walk surface), attaches an
## EnemyAI brain (EnemyAI already carries the spherical up/tangent law),
## registers it with EntityService/TargetingManager, and captures a
## GlobeSpawn record so a kill respawns it. Ducks SpawnService (the
## scene owns placement; the town-NPC path does the same).
func _build_globe_enemies() -> void:
	var DS = get_node_or_null("/root/DataService")
	if DS == null or clipmap == null:
		_log_backend("warn", "GlobeWorld: wildlife idle (DataService/clipmap absent)")
		return
	var es = get_node_or_null("/root/EntityService")
	var tm = get_node_or_null("/root/TargetingManager")
	# THE ROSTER IS THE RECORD (#192). No record, no roster: refuse by name
	# and place nothing -- an empty world with an error is honest, an empty
	# world behind a hardcoded table is not.
	var content = DS.get_world_content(_content_world_id()) if DS.has_method("get_world_content") else null
	if content == null:
		_log_backend("error", "GlobeWorld: no world content record for '%s' -- wildlife REFUSED (author data/world_content/world_content_*.tres)" % _content_world_id())
		return
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	for entry in content.batch_plan():
		var template_id: String = str(entry["template_id"])
		var surface: Vector3 = _globe_enemy_surface(center, float(entry["bearing_deg"]), float(entry["reach_rad"]))
		var enemy = _spawn_globe_enemy(template_id, surface, DS, es, tm)
		if enemy == null:
			continue
		var record := GlobeSpawn.new()
		record.template_id = template_id
		record.display_name = str(enemy.display_name)
		record.level = int(enemy.level)
		record.spawn_position = surface
		if enemy.enemy_data != null and "respawn_time" in enemy.enemy_data:
			record.respawn_time = float(enemy.enemy_data.respawn_time)
		record.entity_id = str(enemy.entity_id)
		_globe_spawns.append(record)
	# Death hook via root lookup (bare autoload identifiers fail script-mode
	# compilation, the same reason every other autoload touch here resolves
	# through /root).
	var hub = get_node_or_null("/root/EventHub")
	if hub != null and hub.has_signal("entity_died") \
			and not hub.entity_died.is_connected(_on_globe_enemy_died):
		hub.entity_died.connect(_on_globe_enemy_died)
	_log_backend("info", "GlobeWorld: %d wildlife placed + tracked for respawn" \
		% _globe_spawns.size())


## The world id this scene boots, as the content record keys on it: the
## scene's own WorldData id when the registry/file resolves, else the boot
## meta's world id with the `world_` prefix (the file naming law).
func _content_world_id() -> String:
	var wd = _world_data()
	if wd != null and "content_world" in wd and str(wd.content_world) != "":
		return str(wd.content_world)
	if wd != null and "id" in wd and str(wd.id) != "":
		return str(wd.id)
	return "world_" + str(get_meta("world_id", "main"))


## THE ZONE SPAWN RUNG: load the authored spawn tables and register
## each at its honest anchor. Most zones ride the spawn tangent frame;
## the far landmasses (the Sun Pans atoll, Gull Island) ride their own
## world dir so their bearing/reach frames are true to that place. The
## bridge/sea tables (the Sundered channel) ride the strait centre.
func _load_zone_spawn_tables() -> void:
	var DS = get_node_or_null("/root/DataService")
	if DS == null or not DS.has_method("get_all_spawn_tables"):
		_log_backend("warn", "GlobeWorld: zone spawn rung idle (DataService absent)")
		return
	_zone_spawner = ZoneSpawnerRef.new()
	_zone_spawner.configure(TerrainGenRef.SPAWN_CENTER, planet_radius, -1.0, -1.0, TILE_LIFT)
	# The anchor law is TerrainGen's (one owner): the far landmasses ride
	# their own centre, everything else rides the spawn frame.
	var placed: int = 0
	for table in DS.get_all_spawn_tables():
		if table == null:
			continue
		var tid: String = str(table.id)
		var anchor: Vector3 = TerrainGenRef.spawn_table_anchor(tid)
		_zone_spawner.add_table(table, anchor)
		placed += 1
	_log_backend("info", "GlobeWorld: zone spawn rung loaded (%d tables)" % placed)


## THE ZONE SPAWN TICK: reconcile the proximity roster against the
## tracked players' directions and materialise/retire bodies. Runs on a
## throttle (a few times a second), never per frame -- the roster is
## interest, not simulation.
func _tick_zone_spawns(delta: float) -> void:
	if _zone_spawner == null:
		return
	_zone_spawn_accum += delta
	if _zone_spawn_accum < ZONE_SPAWN_TICK_S:
		return
	_zone_spawn_accum = 0.0
	var dirs := _tracked_player_dirs()
	if dirs.is_empty():
		return
	var DS = get_node_or_null("/root/DataService")
	var es = get_node_or_null("/root/EntityService")
	var tm = get_node_or_null("/root/TargetingManager")
	var plan: Dictionary = _zone_spawner.reconcile(dirs)
	for key in plan.get("retire", []):
		_retire_zone_bodies(str(key))
	for rec in plan.get("spawn", []):
		_materialize_zone_entry(rec, DS, es, tm)


## The directions of every player the scene tracks (the local player plus
## any remote bodies under the world root). MMO interest reads them all:
## a region lives because someone is in it.
func _tracked_player_dirs() -> Array:
	var out: Array = []
	if player != null and is_instance_valid(player):
		var pdir: Vector3 = player.global_position - planet_center
		if pdir.length_squared() > 0.000001:
			out.append(pdir.normalized())
	var es = get_node_or_null("/root/EntityService")
	if es != null and es.has_method("get_all_players"):
		for p in es.get_all_players():
			if p == player or p == null or not is_instance_valid(p):
				continue
			var d: Vector3 = p.global_position - planet_center
			if d.length_squared() > 0.000001:
				out.append(d.normalized())
	return out


## Build the bodies for one live spawn entry: `count` enemies scattered
## deterministically around the point (server + every client agree on the
## positions), each tracked for respawn exactly like the boot roster.
func _materialize_zone_entry(rec: Dictionary, DS, es, tm) -> void:
	var key: String = str(rec.get("key", ""))
	if key.is_empty() or _zone_bodies.has(key):
		return
	var template_id: String = str(rec.get("template_id", ""))
	var point: Vector3 = rec.get("position", Vector3.ZERO)
	var count: int = maxi(1, int(rec.get("count", 1)))
	var radius_m: float = float(rec.get("radius_m", 6.0))
	var lvl: int = int(rec.get("level", 0))
	var bodies: Array = []
	for i in range(count):
		var pos: Vector3 = _zone_spawner.body_position(point, key, i, count, radius_m)
		var enemy = _spawn_globe_enemy(template_id, pos, DS, es, tm, lvl)
		if enemy == null:
			continue
		var record := GlobeSpawn.new()
		record.template_id = template_id
		record.display_name = str(enemy.display_name)
		record.level = int(enemy.level)
		record.spawn_position = pos
		if enemy.enemy_data != null and "respawn_time" in enemy.enemy_data:
			record.respawn_time = float(enemy.enemy_data.respawn_time)
		record.entity_id = str(enemy.entity_id)
		_globe_spawns.append(record)
		bodies.append(enemy)
	if not bodies.is_empty():
		_zone_bodies[key] = bodies


## Retire a live entry: free its bodies and drop the respawn records so a
## retire never resurrects into an unloaded region.
func _retire_zone_bodies(key: String) -> void:
	var bodies: Array = _zone_bodies.get(key, [])
	var ids := {}
	for b in bodies:
		if b != null and is_instance_valid(b):
			if "entity_id" in b:
				ids[str(b.entity_id)] = true
			b.queue_free()
	_zone_bodies.erase(key)
	_zone_spawner.forget(key)
	if not ids.is_empty():
		var kept: Array[GlobeSpawn] = []
		for record in _globe_spawns:
			if not ids.has(record.entity_id):
				kept.append(record)
		_globe_spawns = kept


## The quests a fresh body is GRANTED at boot rather than offered. Only two
## things belong here: an objective bridge that must have a live quest to credit
## (the sky daily), and the opening state (the Awakening).
##
## `quest_wolves_hunt` is deliberately NOT here: it is the village elder's
## OFFER, and a giver a player never speaks to is not a giver. Nothing is lost by
## removing it -- `QuestService.update_quest_progress` credits only IN_PROGRESS
## quests, so with no hunt there is simply nothing to credit until the player
## accepts one. `test_first_offer` pins the offer path.
##
## ONE SOURCE: `test_data_naming_lint` (chain symmetry) and
## `test_quest_chain` (the spine walk) read this list to know which beats may
## not carry a gating `previous_quest_id` -- a gate would refuse the grant
## that happens here.
const STARTER_QUESTS: Array = [
	"quest_watch_the_sky",
	"quest_main_awakening",
]

## Auto-accept the Watch-the-sky daily and the opening Awakening beat for the
## local player (planar-retirement Step 2, ported from world_playable):
## the kill + insight objective bridges need live quests to credit. The
## player accepts the hunt through the elder in the full flow; the daily
## rides the Concord loop (prd-psy.md section 10).
##
## Runs TWICE on purpose: once from `_ready` (the opening state, before the
## HUD exists) and once as the `starter_quests` boot wave (a retry for a host
## whose player is seated late). Both calls are idempotent -- a quest the hero
## already holds is skipped -- so the second call grants nothing.
func _accept_starter_quests() -> void:
	var qs = get_node_or_null("/root/QuestService")
	var reason: String = starter_grant_refusal(player, qs)
	if not reason.is_empty():
		# A silent return here is how the opening state went missing for a
		# whole boot: name it once per distinct reason, never per frame.
		if _starter_grant_refusal_logged != reason:
			_starter_grant_refusal_logged = reason
			_log_backend("warn", "starter quests: %s" % reason)
		return
	_starter_grant_refusal_logged = ""
	var player_id := str(player.entity_id)
	var active: Array = qs.get_active_quests(player_id) if qs.has_method("get_active_quests") else []
	for quest_id in STARTER_QUESTS:
		if not active.has(quest_id):
			qs.accept_quest(player_id, quest_id)


## The last starter-grant refusal reported, so a reason is logged once.
var _starter_grant_refusal_logged: String = ""


## Why the opening state cannot be granted right now, BY NAME; "" when it can.
## Pure, so a receipt can ask it without booting a planet.
static func starter_grant_refusal(body: Node, qs: Node) -> String:
	if body == null or not ("entity_id" in body):
		return "no live player: the opening state waits for a seat"
	if str(body.entity_id).is_empty():
		return "the player has no entity_id, so no quest can be granted"
	if qs == null or not qs.has_method("accept_quest"):
		return "QuestService is missing or has no accept_quest door"
	return ""


## The spawn surface for a wildlife entry: the town-NPC walk law
## (bearing + reach on the spawn tangent frame, riding the clipmap's
## walk surface). Reach is padded for a bench radius exactly like
## _spawn_town_npc so the planet keeps the authored layout.
func _globe_enemy_surface(center: Vector3, bearing_deg: float, reach: float) -> Vector3:
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var reach_floor: float = maxf(0.0, 12.0 / maxf(planet_radius, 1.0))
	if planet_radius > 1000.0:
		reach_floor = 0.0
	var eff_reach: float = maxf(reach, reach_floor)
	var rad: float = deg_to_rad(bearing_deg)
	var dir: Vector3 = (center + east * (eff_reach * cos(rad)) \
		+ north * (eff_reach * sin(rad))).normalized()
	var surface: Vector3 = dir * (planet_radius + TILE_LIFT \
		+ float(clipmap.walk_surface_h(dir)))
	return surface


## Build one wildlife enemy from its EnemyData template (the same
## configuration spawn_enemy_direct applies, minus the SpawnService
## registration so the scene owns the node + the respawn record).
func _spawn_globe_enemy(template_id: String, surface: Vector3, DS, es, tm, level_override: int = 0):
	var template = DS.get_enemy(template_id) if DS.has_method("get_enemy") else null
	if template == null:
		_log_backend("warn", "GlobeWorld: enemy template '%s' missing; the beat stays empty" % template_id)
		return null
	# Phase 3.2 content-pack gate: a disabled pack's enemy is refused here.
	if not ContentPacks.local_enemy_enabled(template_id):
		_log_backend("info", "GlobeWorld: %s is in a disabled content pack" % template_id)
		return null
	var EnemyScript = load("res://entities/enemy.gd")
	var EnemyAIScript = load("res://core/ai/enemy_ai.gd")
	if EnemyScript == null or EnemyAIScript == null:
		return null
	var enemy = EnemyScript.new()
	enemy.enemy_data = template
	enemy.display_name = template.display_name
	enemy.entity_type = Entity.EntityType.ENEMY
	enemy.relation = Entity.Relation.HOSTILE
	enemy.faction_id = template.faction
	enemy.level = level_override if level_override > 0 else template.level
	# Species modifiers shift stats, so apply before copying them.
	if "species_id" in template and str(template.species_id) != "" and DS.has_method("get_species"):
		var species = DS.get_species(str(template.species_id))
		if species != null:
			enemy.apply_species(species)
	# The one seeder: primaries + the crit identity (wildlife can crit too).
	template.apply_stats_to(enemy, level_override)
	enemy.max_health = template.get_scaled_stat(template.health, enemy.level)
	enemy.current_health = enemy.max_health
	# Pre-applied data: Enemy._ready skips the template reload so the
	# level + scaled stats survive add_child (the direct-spawn law).
	enemy.spawn_data_applied = true
	# Parent under the world root so the enemy rides the floating-origin
	# rebase (world_root.position moves; content under it comes along).
	world_root.add_child(enemy)
	enemy.global_position = world_root.global_position + surface
	# AI configured from the template's ranges; a training dummy keeps its
	# inert stand (attach_ai no-ops on dummies).
	var ai = EnemyAIScript.new()
	ai.configure_from_data(template)
	enemy.attach_ai(ai)
	if es != null and es.has_method("register_entity"):
		var SpawnMetadataScript = load("res://core/events/spawn_metadata.gd")
		var metadata = SpawnMetadataScript.enemy(enemy.display_name, "zone_village_center", \
			enemy.global_position, enemy.level)
		es.register_entity(enemy, metadata)
	if tm != null and tm.has_method("register_targetable"):
		tm.register_targetable(enemy.entity_id, "enemy", enemy, enemy.display_name, \
			enemy.global_position, enemy.entity_type)
	var zm = get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_zone") and zm.has_method("entity_enter_zone"):
		var zone = zm.get_zone("zone_village_center")
		if zone:
			zm.entity_enter_zone(enemy, zone)
	return enemy


## A tracked wildlife enemy died: schedule its respawn at the original
## spawn point after EnemyData.respawn_time.
func _on_globe_enemy_died(entity, _killer, _metadata) -> void:
	if entity == null or not is_instance_valid(entity):
		return
	var dead_id: String = str(entity.entity_id) if "entity_id" in entity else ""
	for record in _globe_spawns:
		if record.entity_id == dead_id and not record.respawn_pending:
			record.respawn_pending = true
			_respawn_globe_enemy_later(record)
			return


func _respawn_globe_enemy_later(record: GlobeSpawn) -> void:
	# The respawn clock owns WHEN a body comes back; the record owns HOW LONG
	# (EnemyData.respawn_time, clamped by the family's authored bounds). A boot
	# with no clock cannot honour the contract, so it says so rather than
	# quietly leaving the spawn point empty forever.
	var clock = get_node_or_null("/root/RespawnClock")
	if clock == null:
		record.respawn_pending = false
		_log_backend("error", "GlobeWorld: no RespawnClock -- %s will not respawn" % record.template_id)
		return
	clock.schedule("enemy_wildlife", record.respawn_time,
		func(): _respawn_globe_enemy(record), str(record.template_id))


## Rebuild one wildlife enemy from its record: fresh node, real data,
## AI brain, fresh registration (the death unregistered the old one).
func _respawn_globe_enemy(record: GlobeSpawn) -> void:
	if not is_inside_tree():
		return
	record.respawn_pending = false
	var DS = get_node_or_null("/root/DataService")
	if DS == null:
		return
	var es = get_node_or_null("/root/EntityService")
	var tm = get_node_or_null("/root/TargetingManager")
	var enemy = _spawn_globe_enemy(record.template_id, record.spawn_position, DS, es, tm)
	if enemy == null:
		return
	# Re-point the record at the new entity so a second kill also respawns.
	record.entity_id = str(enemy.entity_id)
	_log_backend("info", "GlobeWorld: %s respawned at its spawn point" % enemy.display_name)


## Ambience driver (entities/ambience_driver.gd): resolves weather at
## the player every 2s and feeds AudioService.apply_weather. The same
## seam world_playable carries; on the globe the driver reads the
## player's REAL cartesian lat/lon (its own bulb law), so band/season
## weather follows the sphere's cells.
func _setup_ambience() -> void:
	var amb_script: GDScript = load("res://entities/ambience_driver.gd")
	if amb_script == null:
		return
	var amb := Node3D.new()
	amb.name = "AmbienceDriver"
	amb.set_script(amb_script)
	add_child(amb)
	_setup_weather_events()
	var _gl := _glog()
	if _gl:
		_gl.info("GlobeWorld: ambience driver active (the weather sings)")


## WeatherEventService (core/services/weather_event_service.gd): the
## sun-to-sword seam, armed on the globe exactly like world_playable
## arms it. Listens to CosmicService sparks + the weather band and
## stages the world's reaction (stirred packs, aurora mystery
## windows); the ambience driver's band-change push finds this sibling
## by name. Child of the scene so it follows the world's lifecycle.
func _setup_weather_events() -> void:
	var we_script: GDScript = load("res://core/services/weather_event_service.gd")
	if we_script == null:
		return
	var we := Node3D.new()
	we.name = "WeatherEvents"
	we.set_script(we_script)
	add_child(we)


func _build_player() -> void:
	var script: GDScript = load("res://entities/globe_player.gd")
	player = CharacterBody3D.new()
	player.set_script(script)
	player.name = "GlobePlayer"
	# Named bits (round 10): the player rides the entity layer; the mask
	# is world props (solid) + walk surfaces (ground via the pad, solid
	# via PropCollider).
	player.collision_layer = Layers.layer_bit("entity")
	player.collision_mask = Layers.group_mask("entity_solid")

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = PLAYER_SKIN
	col.shape = shape
	player.add_child(col)

	var mi := MeshInstance3D.new()
	# THE PLACEHOLDER LAW (#194): PlayerBase._apply_species_model() mounts the
	# species body from its ModelData record and then HIDES the placeholder
	# meshes by name ("placeholder"). This sphere carried no name, so the
	# hide pass never found it and the hero wore a gold ball OVER the mounted
	# body -- the round-34 frame's "smooth ball". The name is the contract:
	# a renderer that teaches a different word must also teach the hide pass.
	mi.name = "BodyPlaceholder"
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	# T103: the fallback ball the species model hides: 10x5 = 120 tris, was
	# the 64x32 default at 4,224.
	mesh.radial_segments = 10
	mesh.rings = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.75, 0.3)
	mesh.material = mat
	mi.mesh = mesh
	mi.position = Vector3(0, 0, 0)
	player.add_child(mi)

	var pivot := Node3D.new()
	pivot.name = "CameraPivot"
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position = player.CAMERA_SEAT
	cam.rotation.x = deg_to_rad(player.CAMERA_PITCH_DEG)
	cam.fov = 70.0
	pivot.add_child(cam)
	player.add_child(pivot)

	# Spawn on the equator via the shared spherical convention, on the
	# WALK SURFACE (S8): with streaming the tiles sit TILE_LIFT above
	# the base shell, so spawn height = radius + TILE_LIFT + skin. The
	# same offset feeds the player's snap target and glue check. The
	# player is added to THIS scene (NOT world_root): it is the
	# floating-origin anchor and stays near the world origin.
	# The body's ground_offset is the STATIC tile lift only -- the
	# terrain law arrives through the snap provider (double-counting
	# it here would float the body a terrain-height above the ground).
	# The spawn POSITION does ride the terrain (born on the surface;
	# the frame-1 snap would otherwise teleport it up from inside the
	# hill).
	var static_lift: float = TILE_LIFT
	var spawn_terrain: float = clipmap.terrain_h(_spawn_dir()) if clipmap else 0.0
	# SEA GUARD (play-test round 6, item 4): the spawn plaza flattens to
	# SPAWN_HEIGHT (9 m) and the sea line tops out at SEA_LEVEL_MIN +
	# SEA_LEVEL_SPAN (7 m), so the boot can never legally land in water.
	# Enforce it here anyway -- a future const drift or seed-rule change
	# must fail LOUD (log + lifted boot) instead of quietly drowning the
	# player ("I spawned on the ocean, green above me").
	var Gen4Spawn = load("res://scenes/worlds/terrain_gen.gd")
	var sea_at_spawn: float = Gen4Spawn.sea_level(clipmap.world_seed) if clipmap else 0.0
	if spawn_terrain < sea_at_spawn:
		if get_node_or_null("/root/GameLog"):
			get_node_or_null("/root/GameLog").error(
				"GlobeWorld: spawn height %.1f m is BELOW the sea line %.1f m -- lifting the boot onto dry land. Fix the terrain law (SPAWN_HEIGHT vs sea band)." % [spawn_terrain, sea_at_spawn])
		spawn_terrain = sea_at_spawn + 1.0
	# IDENTITY (round 7, item 3): the planar world stamps its player's
	# entity_id before registration; the globe never did, so the body
	# had no id to register a bag under and the starter kit had no
	# owner. Prefer the selected character's id (the account flow's
	# identity), fall back to the planar scene's local id.
	if str(player.entity_id) == "":
		var gm_id = get_node_or_null("/root/GameManager")
		var cd_id = (gm_id.selected_character_data if gm_id != null and "selected_character_data" in gm_id else null)
		if cd_id != null and "character_id" in cd_id and str(cd_id.character_id) != "":
			player.entity_id = str(cd_id.character_id)
		else:
			player.entity_id = "player_1"
	var Sph = load("res://core/frame/math/spherical.gd")
	var spawn: Vector3 = Sph.spherical_to_cartesian(
		SPAWN_LAT_DEG, SPAWN_LON_DEG, PLAYER_SKIN, planet_radius + static_lift + spawn_terrain)
	player.position = spawn
	# Boot truth line (round-6 follow-up): one always-on log so the next
	# play-test report can settle "spawned in the ocean" with the spawn
	# height vs the sea line in black and white. Prototype globes run
	# terrain-off (no water exists there), so say so instead of reading
	# like an underwater boot.
	if get_node_or_null("/root/GameLog"):
		get_node_or_null("/root/GameLog").info(
			"GlobeWorld: boot at lat %.1f lon %.1f, walk surface %.1f m (sea line %.1f m)" % [SPAWN_LAT_DEG, SPAWN_LON_DEG, spawn_terrain, (load("res://scenes/worlds/terrain_gen.gd").sea_level(clipmap.world_seed) if clipmap else 0.0)])
	player.planet_radius = planet_radius
	player.ground_offset = static_lift
	add_child(player)
	_install_walk_provider()
	# Adopt the sky sun (built before the player existed): the celestial
	# frame is the PLAYER (floating origin -- see _build_sky_sun).
	var sky_sun := get_node_or_null("SkySun")
	if sky_sun != null:
		sky_sun.position = Vector3.ZERO
		sky_sun.get_parent().remove_child(sky_sun)
		player.add_child(sky_sun)
	# Adopt the moon the same way: the pale stone rides the celestial
	# frame next to the sun (the floating-origin law, one frame).
	var sky_moon := get_node_or_null("SkyMoon")
	if sky_moon != null:
		sky_moon.position = Vector3.ZERO
		sky_moon.get_parent().remove_child(sky_moon)
		player.add_child(sky_moon)
	# Adopt the sky signs (the Concord constellation): built before the
	# player existed, so it rides the same celestial frame (Step 1).
	var sky_signs := get_node_or_null("SkySigns")
	if sky_signs != null:
		sky_signs.get_parent().remove_child(sky_signs)
		player.add_child(sky_signs)
	player.begin_loop()
	# WORLD ENTRY (round 7, item 3): world_playable emits
	# player_entered_world so StarterKitService grants the kit; the
	# globe scene never did -- players spawned with an empty bag and
	# the character/eq tabs rendered blank. Same emission, defensively
	# resolved (script-mode probes mount no autoloads).
	_notify_world_entry()


## PLANAR-RETIREMENT STEP 2: register the local globe body with the
## entity + targeting layer, the same wiring world_playable._register_player
## does. Without it EnemyAI's EntityInterest.query_players (which reads
## EntityService.get_entities_in_radius(..., PLAYER)) never sees the body,
## so no enemy can aggro the player and the target frame can't resolve
## them. entity_id is already stamped by _build_player before this runs.
func _register_player() -> void:
	if player == null or not is_instance_valid(player):
		return
	var player_id: String = str(player.entity_id) if "entity_id" in player else ""
	if player_id.is_empty():
		return
	var tm = get_node_or_null("/root/TargetingManager")
	if tm != null:
		if tm.has_method("unregister_targetable"):
			tm.unregister_targetable("")
		if tm.has_method("set_local_player"):
			tm.set_local_player(player_id)
		if tm.has_method("register_targetable"):
			tm.register_targetable(player_id, "player", player, \
				str(player.display_name), player.global_position, player.entity_type)
	var es = get_node_or_null("/root/EntityService")
	if es != null and es.has_method("register_entity"):
		if es.has_method("get_entity_metadata") and es.get_entity_metadata(player_id) == null:
			var SpawnMetadataScript = load("res://core/events/spawn_metadata.gd")
			var metadata = SpawnMetadataScript.new(0, str(player.display_name), \
				"zone_village_center", player.global_position)
			es.register_entity(player, metadata, player_id)
	var zm = get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_zone") and zm.has_method("entity_enter_zone"):
		# Direct scene runs skip initialize_world, which is the only boot
		# caller of load_zones -- so the zone table is empty here and the
		# player would boot zone-less (the planar _enter_scene_zone loaded
		# on demand; the globe port dropped that leg). Lazy-load, then enter.
		var zone = zm.get_zone("zone_village_center")
		if zone == null and zm.has_method("load_zones"):
			zm.load_zones()
			zone = zm.get_zone("zone_village_center")
		if zone:
			zm.entity_enter_zone(player, zone)
			# BOOT TRUTH (first-hour round): the boot's fixed spherical placement
			# happens before the floating origin settles, so the seamless entry
			# detector can hand a fresh hero to a larger neighbouring disc in the
			# first frames -- measured: a hero seated in the village was claimed by
			# zone_gull_island four seconds after boot, 123 m from its own seat and
			# from the village elder. Re-assert the boot's own zone once the
			# position is meaningful; a body that has genuinely left it is not
			# dragged back (the law checks containment first).
			_reassert_boot_zone.call_deferred()
		else:
			_log_backend("warn", "GlobeWorld: player zone zone_village_center not registered")


## The boot zone's own re-assert (first-hour round). Waits a few physics frames
## for the floating origin to place the body, then asks ZoneManager to put the
## hero back in the zone the boot assigned -- but only while the hero is still
## inside that zone's authored disc, so a real departure is never undone.
func _reassert_boot_zone() -> void:
	# The window matters: the floating origin settles over the first seconds,
	# and the hero was measured being re-homed ~4 s after boot. Hold the boot
	# zone through that settling window; containment is the guard, so a hero who
	# has really walked out of the village is never dragged back.
	var zm = get_node_or_null("/root/ZoneManager")
	if zm == null or not zm.has_method("reassert_zone"):
		return
	var holds := 0
	for i in 300:
		await get_tree().physics_frame
		if player == null or not is_instance_valid(player):
			return
		if i % 10 != 0:
			continue
		if zm.reassert_zone(player, "zone_village_center"):
			holds += 1
			_log_backend("info", "GlobeWorld: the hero is seated in zone_village_center (boot zone re-asserted after the floating origin settled)")
		elif str(zm.get_entity_zone_id(player)) == "zone_village_center":
			holds += 1
	if holds == 0:
		_log_backend("warn", "GlobeWorld: the boot zone never held for the fresh hero -- the spawn is outside zone_village_center")


## Emit player_entered_world exactly once per boot for the local globe
## player (StarterKitService listens and grants the kit into the bag
## the player just registered -- one frame later, via its own
## _register_bag deferral).
func _notify_world_entry() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("notify_player_entered_world"):
		return
	var cd = gm.selected_character_data if "selected_character_data" in gm else null
	var player_id := str(player.entity_id) if player != null and "entity_id" in player else ""
	if player_id.is_empty():
		return
	gm.notify_player_entered_world(player_id, cd)


## Build the on-screen spawn-truth line into the playable HUD (round
## 7, item 4). Terrain globes only: prototype globes run terrain-off
## (no sea exists there), and probes mount no HUD. Silent no-op when
## either is missing.
func _build_spawn_truth() -> void:
	if clipmap == null or hud == null:
		return
	var label := Label.new()
	label.name = "SpawnTruthLabel"
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 4)
	label.text = ""
	# Developer chrome, hidden by default (round 59: this line sat across
	# every frame and read as game UI -- "mesh:f16 x1/10240 vis5 | ALT ...").
	# Its switch is the one debug door that already exists: F11 toggles
	# DebugOverlay, and _update_spawn_truth follows it. Nothing new to click.
	label.visible = false
	# Top-right, growing leftward: the menu bar owns the top-left and
	# the touch joystick owns the bottom-left.
	label.anchor_left = 1.0
	label.anchor_right = 1.0
	# Round 10: the line grew the mesh-stream tag; widen the box so the
	# extra segment never clips on the right-anchored label.
	label.offset_left = -620.0
	label.offset_right = -12.0
	label.offset_top = 8.0
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud.add_child(label)
	_truth_label = label
	_update_spawn_truth()


## Refresh the spawn-truth line from the player's live position:
## lat/lon (same convention as the boot log), ground height at the
## player's direction, the sea line, and the MESH STREAM STATE (round
## 10). WET tints the line amber so an ocean report is self-evident
## from a screenshot; mesh:OFF / mesh:fN tell the render half of the
## story -- "dry at 9.0 m" over a rendered ocean is now visible AS a
## render bug on the screenshot itself (the sim-vs-render split).
func _update_spawn_truth() -> void:
	if _truth_label == null or player == null or clipmap == null:
		return
	# The line is developer chrome: shown only while the F11 debug overlay is
	# up, so the play frame carries the world and not a mesh counter.
	var debug_on := _debug_overlay_visible()
	_truth_label.visible = debug_on
	var Sph = load("res://core/frame/math/spherical.gd")
	var dir: Vector3 = (player.global_position - planet_center).normalized()
	var ll: Vector2 = Sph.cartesian_to_spherical(dir * planet_radius, planet_radius)
	var Gen4 = load("res://scenes/worlds/terrain_gen.gd")
	var ground: float = clipmap.terrain_h(dir)
	var sea: float = Gen4.sea_level(clipmap.world_seed)
	var wet: bool = ground < sea
	var faces: int = clipmap.active_faces().size()
	var stream_tag: String = "mesh:OFF"
	if faces > 0:
		stream_tag = "mesh:f%d x%d/%d" % [clipmap.current_face, faces, clipmap.triangle_count()]
	# ALT: the PLAYER BODY's actual altitude above the base shell. The
	# ground/sea readings are the terrain LAW; ALT is the body. Round-12
	# web question: law said dry but pixels showed ocean -- if ALT ~ 10
	# while the screen is teal, the body never sank and the break is in
	# the draw; if ALT collapsed to ~6 (the sea line), the body sank.
	var alt_m: float = -1.0
	if player != null and is_instance_valid(player):
		alt_m = (player.global_position - planet_center).length() - planet_radius
	var vis: int = clipmap.visible_patch_count()
	# Mesh tag FIRST: the right end of this line sits under the minimap
	# on phone/portrait layouts, and the round-10 pack-freshness question
	# ("did the client run the UV-fix pack?") is exactly the tag that got
	# hidden. Leading segment = always on screen.
	# Build stamp (pack-freshness law): CI bakes the packed game content
	# hash into project settings at export time (`git rev-parse --short
	# HEAD` -> config/build/hash); default_project_settings.gsi falls back
	# to "dev" outside CI. A screenshot of this line IS the answer to
	# "is my preview stale?": the PCK content commit reads directly off
	# the running client.
	var content: String = ProjectSettings.get_setting("application/config/build_hash") if ProjectSettings.has_setting("application/config/build_hash") else "dev"
	if debug_on:
		_truth_label.text = "%s vis%d | ALT %.1f | lat %.2f lon %.2f | ground %.1f m | sea %.1f m | %s | %s" % \
			[stream_tag, vis, alt_m, ll.x, ll.y, ground, sea, "WET" if wet else "dry", content]
		_truth_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.2, 0.95) if wet else Color(1, 1, 1, 0.85))
	# Feed the full map's player dot (round 13: the map is generated
	# from the terrain law; the gold dot rides the same lat/lon). This is
	# game state, not debug text, so it runs whether the line is shown or not.
	var map := hud.find_child("WorldMap", true, false) if hud != null else null
	if map != null and map.has_method("set_player_lat_lon"):
		map.set_player_lat_lon(ll.x, ll.y)


## Is the F11 debug overlay up? ONE existing switch decides whether the
## spawn-truth line draws; a second setting would be a second door.
func _debug_overlay_visible() -> bool:
	var dbg := get_node_or_null("/root/DebugOverlay")
	return dbg is CanvasLayer and (dbg as CanvasLayer).visible


## Drive the auto-walk for `seconds` of wall-clock physics, then stop.
func run_walk(seconds: float = WALK_SECONDS) -> void:
	player.auto_walk = true
	player.auto_walk_yaw = 0.0
	var elapsed: float = 0.0
	while elapsed < seconds and is_inside_tree():
		await get_tree().create_timer(0.5).timeout
		elapsed += 0.5
	player.auto_walk = false


## Distance from the player's body center to the walk surface, above
## planet_radius (probe). Planet-relative: immune to floating-origin
## shifts (the world origin is NOT the planet center after a shift).
func player_surface_error() -> float:
	return player.planet_distance() - (planet_radius + _surface_lift())


## How far the player has walked along the surface (probe).
func player_path_walked() -> float:
	return player.path_walked


## Straight-line displacement since begin_loop (probe).
func player_displacement() -> float:
	return _loop_start_position().distance_to(player.global_position)


## Streamer observability (probe): face ids currently streaming.
func stream_active_faces() -> Array:
	return clipmap.active_faces() if clipmap else []


## Streamer observability (probe): live triangle count.
func stream_triangle_count() -> int:
	return clipmap.triangle_count() if clipmap else 0


func _loop_start_position() -> Vector3:
	# begin_loop() recorded it (player script state; dynamic access).
	return player._loop_start



## THE RIVERS: the starter river is GENERATED, not authored -- its path
## follows the seed's range, village and capitol bearings -- so the world
## builds the corridor volume and hands it to OceanService, which owns it.
var _rivers_built: int = 0


func _build_rivers() -> void:
	if OceanService == null:
		return
	var Gen = load("res://scenes/worlds/terrain_gen.gd")
	var VolScript = load("res://core/schemas/ocean_volume.gd")
	# THE RIVER LOOK (#187, #188) is AUTHORED: the delta's flare, its foam band
	# and the falls' paint all come from one record. No record, no fan and no
	# falls -- a data mistake costs paint, never law, and the warning names it
	# instead of drawing a second catalog's worth of numbers.
	var feats = null
	if DataService != null and DataService.has_method("get_water_features"):
		feats = DataService.get_water_features()
	if feats == null and GameLog != null:
		GameLog.warn("rivers: no water-features record; deltas draw flat and waterfalls are off")
	for rd in Gen.river_corridor_defs(Gen.world_seed_bytes()):
		var v = VolScript.new()
		v.id = str(rd["id"])
		v.display_name = "River"
		v.liquid = VolScript.Liquid.WATER
		v.floor_is_radial = true
		v.waterline_is_radial = true
		v.corridor_path = rd["path"]
		v.corridor_bed = rd["bed"]
		v.corridor_surface = rd["surface"]
		v.corridor_half_width = float(rd["half_width"])
		# The per-segment falls come straight off the river law (RiverSpec.drops);
		# the renderer never re-derives a drop from heights.
		v.corridor_drops = rd.get("drops", PackedFloat32Array())
		# Flow follows the fall: the current runs DOWN the corridor.
		var p: PackedVector3Array = rd["path"]
		var downstream: Vector3 = p[p.size() - 1] - p[0]
		downstream = downstream - p[0] * downstream.dot(p[0])
		v.current_direction = downstream.normalized() if downstream.length() > 0.001 else Vector3.ZERO
		v.current_strength = 0.35
		OceanService.add_volume(v)
		# The RENDER twin: one call, reading the same record the swim law
		# samples, so the drawn river can never disagree with the swimmable one.
		var flare: float = float(feats.mouth_flare) if feats != null else 1.0
		var flare_from: float = float(feats.mouth_flare_from_t) if feats != null else 0.8
		# THE FALLS: the SHELF law, not the raw seam set. The seam constant says
		# which nodes drop; a fall is drawn only where a segment drops well beyond
		# this river's own habit, because these rivers descend tens of metres per
		# segment as a matter of course and splitting the ribbon over every one of
		# them erases the water surface (measured: 3 of 10 rivers, zero water).
		# `fall_shelf_k` is authored in the record; with no record we draw no falls
		# rather than guessing a threshold.
		var falls: PackedInt32Array = PackedInt32Array()
		if feats != null:
			falls = WaterKit.shelf_segments(v.corridor_drops, Gen.WATERFALL_MIN_DROP,
				float(feats.fall_shelf_k))
		var style: Dictionary = {
			"name": "WaterCorridor_%s" % v.id,
			"albedo": Color(0.20, 0.46, 0.62),
			"alpha": 0.86,
			"roughness": 0.05,
			"metallic": 0.15,
			"emission": Color(0.02, 0.09, 0.14),
			"shader": true,
			"mouth_flare": flare,
			"mouth_flare_from_t": flare_from,
			"drop_segments": falls,
			"flow_speed": 1.6,
		}
		if feats != null:
			style["foam_width_k"] = feats.foam_width_k
			style["foam_color"] = feats.foam_color
			style["foam_alpha"] = feats.foam_alpha
		WaterKit.new().build_corridor(world_root, v, style)
		if feats != null and not falls.is_empty():
			# The ribbon is split over these segments (drop_segments above) and the
			# falling face is drawn here: one mesh, two surfaces, one node.
			WaterKit.new().build_falls(world_root, v, feats, Gen.WATERFALL_MIN_DROP, {
				"name": "WaterFalls_%s" % v.id,
				"mouth_flare": flare,
				"mouth_flare_from_t": flare_from,
			})
		_rivers_built += 1
	if _rivers_built > 0 and GameLog != null:
		GameLog.info("rivers: %d water corridors built from the carved hydrology" % _rivers_built)
