## GraphicsService -- the shard's picture settings
##
## The Graphics tab authored twelve rows and nothing read them: every switch
## saved a value into PlayerConfig and changed nothing (the `reduce_motion`
## defect class, once per slider). This service is the READER for the eleven
## engine-level ones; `show_fps_counter` and `show_health_bars` are HUD widgets
## and are read by HudLayer, which owns the widgets they hide.
##
## THE LAW (copied from AudioService on purpose): a boot read and a
## `setting_changed` hook run the SAME install path, so a value can never be
## honoured on boot and ignored live -- or the reverse.
##
## The tier values are DATA: `GraphicsPresetsData` at
## data/balance/graphics_presets.tres holds the resolution list, the window
## modes, the quality ladder, the AA modes and the shadow ladder, so a designer
## retunes a tier without touching code. A missing or malformed record is a
## NAMED REFUSAL (`last_refusal()`): the tier-backed keys keep their shipped
## values instead of inventing a ladder, and the service never falls back to a
## literal copy of the record (that would be the second catalog this design
## exists to prevent).
##
## HEADLESS: the DisplayServer window/vsync calls have no driver, so the CALL is
## skipped while the resolved INTENT is still recorded (`applied_state()`),
## which is what a probe asserts. Everything the engine honours without a device
## (Engine.max_fps, the root viewport's scaling/MSAA/shadow atlas, an
## Environment's glow/SSAO, a node group's visibility, content_scale_factor) is
## asserted for real.
##
## TIER LAWS ON TOP OF THE LADDER: the auto-selected QualityTier band (window
## pixels + mobile, see QualityTier.auto_select) also bounds the web client --
## the render scale never sits above the band's own ladder row, the LOW band is
## capped at WEB_LOW_MAX_FPS, and glow/SSAO are only switched on where the
## band's SkyLaw.build_environment() look carries them. Desktop keeps the
## account ladder exactly as authored.
extends Node

## The canvas changed because the Interface Scale moved. A pane's seat is a
## function of the CANVAS box, and a zoom changes that box without changing the
## window's pixel size, so the root window's own `size_changed` never fires for
## it: a seated pane must hear this one too.
signal canvas_scale_applied(scale: float)

const PRESETS_SCRIPT_PATH := "res://core/schemas/graphics_presets_data.gd"
const QualityTierRef = preload("res://core/world/quality_tier.gd")

## Anisotropic filtering levels (Viewport.AnisotropicFilteringLevel): 2 = 4x,
## 1 = 2x. The project authors 4x for the desktop terrain look; the shipped web
## client (Compatibility renderer) runs 2x on every tier below HIGH, which is
## the 720p-1080p browser band, so its ground texture fetch costs less while a
## desktop window keeps the authored 4x.
const ANISO_PROJECT: int = 2
const ANISO_WEB_BELOW_HIGH: int = 1

## The web client's LOW band (canvas <= 640k px, the phone and small-window
## band) renders at most this many frames a second: the weakest GPU gets twice
## the frame budget. Every other band and every desktop client keeps the
## player's Max FPS.
const WEB_LOW_MAX_FPS: int = 30

## The Graphics tab's ENGINE-BACKED keys. `show_fps_counter` and
## `show_health_bars` are deliberately absent: they belong to HUD widgets, and a
## service that also hid a HUD label would be a second owner of that switch.
const GRAPHICS_SETTING_KEYS := [
	"resolution",
	"window_mode",
	"graphics_quality",
	"antialiasing",
	"shadow_quality",
	"vsync_enabled",
	"max_fps",
	"bloom_effects",
	"ambient_occlusion",
	"particle_effects",
	"ui_scale",
]

## Every node that belongs to the world's particle layer joins this group; the
## switch hides the group instead of walking the tree once per frame.
const PARTICLE_GROUP := "world_particles"

## The band the Graphics tab's live-preview slider authors (0.9x - 1.4x).
const UI_SCALE_MIN := 0.9
const UI_SCALE_MAX := 1.4

var _initialized: bool = false
var _settings_hooked: bool = false
var _world_hooked: bool = false

## Where the preset record is read from. A probe (or a tool shipping its own
## ladder) may point this elsewhere; `invalidate_presets()` drops the cache.
var presets_path: String = PRESETS_SCRIPT_PATH
var _presets: Resource = null
var _refusal: String = ""

## Resolved values: what the player asked for.
var _resolution: int = 0
var _window_mode: int = 0
var _quality: int = 0
var _antialiasing: int = 0
var _shadow_quality: int = 2
var _vsync: bool = true
var _max_fps: int = 60
var _bloom: bool = true
var _ambient_occlusion: bool = true
var _particles: bool = true
var _ui_scale: float = 1.0

## Applied intent: what this service told the engine -- and, in a headless run,
## what it WOULD have told a display driver.
var _applied_resolution: Vector2i = Vector2i.ZERO
var _applied_window_mode: int = -1
var _applied_vsync: bool = true
var _applied_quality_scale: float = 1.0
var _applied_mesh_lod: float = 1.0
var _applied_anisotropy: int = ANISO_PROJECT
var _applied_msaa: int = 0
var _applied_shadow_atlas: int = 0
var _applied_shadow_mode: int = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
var _applied_shadow_blur: float = 1.0
var _applied_particles: bool = true
var _applied_glow: bool = true
var _applied_ssao: bool = true
var _applied_ssil: bool = true

## Probe seam: -1 follows the build's feature set, 0 forces desktop and 1
## forces web, so a headless test can prove the web laws on the APPLIED path
## (not only in the pure functions).
var web_override: int = -1

## A caller may hand the service an Environment (a test, or a tool with no
## tree). The world's own WorldEnvironment nodes are found from the tree.
var _environment_target: Environment = null


func _ready() -> void:
	ensure_initialized()
	# THE ATTACH-ORDER TRAP (AudioService learned it): a script-mode probe can
	# call ensure_initialized() before this node is in the tree, where an
	# absolute PlayerConfig path resolves to null -- the boot read then keeps the
	# shipped values and the hook never connects, both silently. _ready is the
	# first moment the tree is real, so both are re-attempted here.
	_hook_player_config()
	refresh_graphics_settings()


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_install_graphics_settings(_read_graphics_settings())
	_hook_player_config()
	_hook_world_entries()


## Re-resolve every Graphics setting from PlayerConfig and apply it. The boot
## path and the setting_changed path are the SAME path.
func refresh_graphics_settings() -> void:
	ensure_initialized()
	_install_graphics_settings(_read_graphics_settings())


## Apply a settings dictionary (any subset of GRAPHICS_SETTING_KEYS). Public so
## a caller that already resolved the settings can push them straight through.
func apply_graphics_settings(settings: Dictionary) -> void:
	ensure_initialized()
	_install_graphics_settings(settings)


func _install_graphics_settings(settings: Dictionary) -> void:
	_resolution = int(settings.get("resolution", _resolution))
	_window_mode = int(settings.get("window_mode", _window_mode))
	_quality = int(settings.get("graphics_quality", _quality))
	_antialiasing = int(settings.get("antialiasing", _antialiasing))
	_shadow_quality = int(settings.get("shadow_quality", _shadow_quality))
	_vsync = bool(settings.get("vsync_enabled", _vsync))
	_max_fps = int(settings.get("max_fps", _max_fps))
	_bloom = bool(settings.get("bloom_effects", _bloom))
	_ambient_occlusion = bool(settings.get("ambient_occlusion", _ambient_occlusion))
	_particles = bool(settings.get("particle_effects", _particles))
	_ui_scale = clampf(float(settings.get("ui_scale", _ui_scale)), UI_SCALE_MIN, UI_SCALE_MAX)

	_apply_window()
	_apply_quality()
	_apply_antialiasing()
	_apply_shadows()
	_apply_vsync()
	_apply_frame_rate()
	_apply_environment_flags()
	_set_particle_visibility()
	_apply_ui_scale()


## --- resolved / applied state (probes and the settings panel read these) ---

func applied_state() -> Dictionary:
	return {
		"resolution": _applied_resolution,
		"window_mode": _applied_window_mode,
		"vsync": _applied_vsync,
		"quality_scale": _applied_quality_scale,
		"mesh_lod_threshold": _applied_mesh_lod,
		"anisotropy": _applied_anisotropy,
		"msaa": _applied_msaa,
		"shadow_atlas_size": _applied_shadow_atlas,
		"shadow_mode": _applied_shadow_mode,
		"shadow_blur": _applied_shadow_blur,
		"max_fps": Engine.max_fps,
		"quality_tier": QualityTierRef.id(),
		"bloom": _bloom,
		"glow": _applied_glow,
		"ambient_occlusion": _ambient_occlusion,
		"ssao": _applied_ssao,
		"ssil": _applied_ssil,
		"particles": _applied_particles,
		"ui_scale": _ui_scale,
	}


func current_settings() -> Dictionary:
	return {
		"resolution": _resolution,
		"window_mode": _window_mode,
		"graphics_quality": _quality,
		"antialiasing": _antialiasing,
		"shadow_quality": _shadow_quality,
		"vsync_enabled": _vsync,
		"max_fps": _max_fps,
		"bloom_effects": _bloom,
		"ambient_occlusion": _ambient_occlusion,
		"particle_effects": _particles,
		"ui_scale": _ui_scale,
	}


## The world's particle layer follows this switch (the beacon asks at build time
## so a beacon created after the flip does not pop back on).
func particles_enabled() -> bool:
	return _particles


## "" unless the preset record could not be resolved, in which case this says
## why -- the named refusal, never a silent fallback ladder.
func last_refusal() -> String:
	return _refusal


func set_environment_target(environment: Environment) -> void:
	_environment_target = environment
	_apply_environment_flags()


## Drop the cached preset record (a designer edited the .tres, or a probe
## pointed `presets_path` elsewhere) and re-resolve on the next read.
func invalidate_presets() -> void:
	_presets = null
	_refusal = ""


func presets_record() -> Resource:
	if _presets != null:
		return _presets
	if not ResourceLoader.exists(presets_path):
		_refusal = ("graphics presets record missing at %s -- the tier-backed "
			+ "settings keep their shipped values") % presets_path
		return null
	var script = load(presets_path)
	if script == null:
		_refusal = "graphics presets schema at %s does not load" % presets_path
		return null
	# Resolved through the script object, not the class_name identifier: a
	# class_name reference is a PARSE-time dependency, and a missing record then
	# takes every autoload down with it instead of refusing by name.
	var record = script.call("current")
	if record == null:
		_refusal = ("graphics presets record at %s was refused by its own "
			+ "validator -- the tier-backed settings keep their shipped values") % presets_path
		return null
	_presets = record
	return _presets


## One authored ladder row, or {} when the record (or the index) is missing.
func preset_row(list_name: String, index: int) -> Dictionary:
	var record = presets_record()
	if record == null:
		return {}
	var rows = record.call("row", list_name, index)
	return rows if rows is Dictionary else {}


## --- the appliers ---

func _apply_window() -> void:
	var row: Dictionary = preset_row("resolutions", _resolution)
	var size: Variant = row.get("size", null)
	if size is Vector2i and size != Vector2i.ZERO:
		_applied_resolution = size
		if not _is_headless():
			DisplayServer.window_set_size(size)
	var mode_row: Dictionary = preset_row("window_modes", _window_mode)
	var mode: Variant = mode_row.get("mode", null)
	if mode is int:
		_applied_window_mode = int(mode)
		if not _is_headless():
			DisplayServer.window_set_mode(int(mode))
			# Borderless is a flag on a windowed shell, not a fifth mode: the
			# record says which rows want it.
			DisplayServer.window_set_flag(
				DisplayServer.WINDOW_FLAG_BORDERLESS, bool(mode_row.get("borderless", false)))


func _apply_quality() -> void:
	var row: Dictionary = preset_row("quality_tiers", _quality)
	if row.is_empty():
		return
	var viewport := _root_viewport()
	if viewport == null:
		return
	# Quality owns the RENDER SCALE and the mesh LOD threshold. It does not own
	# MSAA (antialiasing does) or shadows (shadow_quality does): one owner per
	# concept, or two dropdowns fight over the same engine value.
	var is_web: bool = _is_web_client()
	_applied_quality_scale = clampf(
		render_scale_for(QualityTierRef.id(), float(row.get("render_scale", 1.0)), is_web), 0.1, 1.0)
	_applied_mesh_lod = float(row.get("mesh_lod_threshold", 1.0))
	viewport.scaling_3d_scale = _applied_quality_scale
	viewport.mesh_lod_threshold = _applied_mesh_lod
	_applied_anisotropy = anisotropy_level_for(QualityTierRef.id(), is_web)
	viewport.anisotropic_filtering_level = _applied_anisotropy


## The render scale a chosen row resolves to: desktop renders at the account
## row's authored scale; the web client never renders above its auto-selected
## band's own ladder row (a 1280x720 browser runs the MEDIUM band, so the
## default "high" account row renders at the MEDIUM 0.8 scale instead of 1.0).
## A lower player choice still applies; nothing is raised. The band's row is
## found by id in the same ladder record, never a literal copy of the scale.
func render_scale_for(tier: String, row_scale: float, is_web: bool) -> float:
	if not is_web:
		return row_scale
	var band: Dictionary = _band_row(tier)
	if band.is_empty():
		return row_scale
	return minf(row_scale, clampf(float(band.get("render_scale", row_scale)), 0.1, 1.0))


## The quality-ladder row of an auto-selected band (low / medium / high), found
## by id in the presets record; {} when the record or the row is missing.
func _band_row(tier: String) -> Dictionary:
	var record = presets_record()
	if record == null:
		return {}
	var rows = record.call("list_rows", "quality_tiers")
	if not (rows is Array):
		return {}
	for band in rows:
		if band is Dictionary and str(band.get("id", "")) == tier:
			return band
	return {}


## The one anisotropy law: desktop keeps the project's 4x terrain look; on the
## web client every band below HIGH drops to 2x. Pure, so a probe can read the
## law for every (tier, web) pair without a browser.
static func anisotropy_level_for(tier: String, is_web: bool) -> int:
	if is_web and tier != QualityTierRef.HIGH:
		return ANISO_WEB_BELOW_HIGH
	return ANISO_PROJECT


## The frame-rate ceiling for this client: desktop honours the account Max FPS
## as authored; the web client's LOW band is capped at WEB_LOW_MAX_FPS. A lower
## player setting still wins, and 0 (uncapped) becomes the cap on that band.
## Pure, so a probe can read the law for every (tier, web) pair.
static func max_fps_for(tier: String, wanted: int, is_web: bool) -> int:
	var fps: int = maxi(wanted, 0)
	if not is_web or tier != QualityTierRef.LOW:
		return fps
	if fps <= 0:
		return WEB_LOW_MAX_FPS
	return mini(fps, WEB_LOW_MAX_FPS)


## The environment flags are the AND of the player's switch and the band's
## capability. SkyLaw.build_environment() authors the tier look (LOW has no
## glow and no SSAO; MEDIUM keeps glow and skips SSAO; HIGH carries both), and
	## this service must never switch a pass on that the band left out -- before
	## T097 it did: boot set bloom/SSAO back on after the world built a LOW or
## MEDIUM environment. Pure, so a probe can read the law for every (tier,
## switch) pair.
static func glow_setting_for(tier: String, bloom: bool) -> bool:
	return bloom and tier != QualityTierRef.LOW


static func ssao_setting_for(tier: String, ambient_occlusion: bool) -> bool:
	return ambient_occlusion and tier == QualityTierRef.HIGH


## Screen-space indirect light (SSIL) follows the same tier law as SSAO: HIGH
## only, and only with the player's ambient-occlusion switch on. It is a
## Forward+ pass; the web's Compatibility client (LOW/MEDIUM) never carries it.
static func ssil_setting_for(tier: String, ambient_occlusion: bool) -> bool:
	return ambient_occlusion and tier == QualityTierRef.HIGH


func _apply_antialiasing() -> void:
	var row: Dictionary = preset_row("aa_modes", _antialiasing)
	if row.is_empty():
		return
	var viewport := _root_viewport()
	if viewport == null:
		return
	_applied_msaa = int(row.get("msaa", Viewport.MSAA_DISABLED))
	viewport.msaa_3d = _applied_msaa


func _apply_shadows() -> void:
	var row: Dictionary = preset_row("shadow_tiers", _shadow_quality)
	if row.is_empty():
		return
	var viewport := _root_viewport()
	if viewport != null:
		_applied_shadow_atlas = int(row.get("atlas_size", 0))
		if _applied_shadow_atlas > 0:
			viewport.positional_shadow_atlas_size = _applied_shadow_atlas
	_applied_shadow_mode = int(row.get("shadow_mode", _applied_shadow_mode))
	_applied_shadow_blur = float(row.get("blur", _applied_shadow_blur))
	for node in _tree_nodes_of_class("DirectionalLight3D"):
		var light: DirectionalLight3D = node
		light.directional_shadow_mode = _applied_shadow_mode
		if light.shadow_enabled:
			light.shadow_blur = _applied_shadow_blur


func _apply_vsync() -> void:
	_applied_vsync = _vsync
	if _is_headless():
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if _vsync else DisplayServer.VSYNC_DISABLED)


func _apply_frame_rate() -> void:
	# Engine.max_fps is honoured with no display driver, so it is never skipped.
	Engine.max_fps = max_fps_for(QualityTierRef.id(), _max_fps, _is_web_client())


func _apply_environment_flags() -> void:
	var tier: String = QualityTierRef.id()
	_applied_glow = glow_setting_for(tier, _bloom)
	_applied_ssao = ssao_setting_for(tier, _ambient_occlusion)
	_applied_ssil = ssil_setting_for(tier, _ambient_occlusion)
	for environment in _environment_targets():
		environment.glow_enabled = _applied_glow
		environment.ssao_enabled = _applied_ssao
		environment.ssil_enabled = _applied_ssil


func _set_particle_visibility() -> void:
	_applied_particles = _particles
	for node in _tree_nodes_in_group(PARTICLE_GROUP):
		if node is VisualInstance3D:
			node.visible = _particles
		elif node is CanvasItem:
			node.visible = _particles


func _apply_ui_scale() -> void:
	var viewport := _root_viewport()
	if viewport == null:
		return
	# content_scale_factor is the ONE UI-zoom lever under the canvas_items
	# stretch mode: scaling each CanvasLayer's .scale instead flew center-anchored
	# panels off-screen and broke every anchor.
	var changed: bool = not is_equal_approx(viewport.content_scale_factor, _ui_scale)
	viewport.content_scale_factor = _ui_scale
	if changed:
		canvas_scale_applied.emit(_ui_scale)


## --- resolution helpers ---

## Every Environment the settings move: an explicitly handed one, plus the
## world's own WorldEnvironment nodes (SkyLaw.build_environment() makes a fresh
## Environment per world, so mutating it is a settings write, not a shared-state
## edit).
func _environment_targets() -> Array:
	var out: Array = []
	if _environment_target != null and is_instance_valid(_environment_target):
		out.append(_environment_target)
	for node in _tree_nodes_of_class("WorldEnvironment"):
		var world_env: WorldEnvironment = node
		if world_env.environment != null and not out.has(world_env.environment):
			out.append(world_env.environment)
	return out


func _tree_nodes_of_class(class_name_text: String) -> Array:
	var tree := _tree()
	if tree == null or tree.root == null:
		return []
	return tree.root.find_children("*", class_name_text, true, false)


func _tree_nodes_in_group(group_name: String) -> Array:
	var tree := _tree()
	if tree == null:
		return []
	return tree.get_nodes_in_group(group_name)


func _root_viewport() -> Viewport:
	var tree := _tree()
	if tree == null:
		return null
	return tree.root


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


## The web-client test: the build's feature set, or the probe seam above.
func _is_web_client() -> bool:
	if web_override >= 0:
		return web_override == 1
	return OS.has_feature("web")


## PlayerConfig is autoload #12 and this service is far down the list, so the
## authored defaults exist before the first read. A missing PlayerConfig (a bare
## script-mode probe) leaves the shipped values standing, never a guess.
func _read_graphics_settings() -> Dictionary:
	var out: Dictionary = {}
	var pc = _player_config_node()
	if pc == null or not pc.has_method("get_account_setting"):
		return out
	for key in GRAPHICS_SETTING_KEYS:
		var value = pc.get_account_setting(key, null)
		if value != null:
			out[key] = value
	return out


func _hook_player_config() -> void:
	if _settings_hooked:
		return
	var pc = _player_config_node()
	if pc == null or not pc.has_signal("setting_changed"):
		return
	pc.setting_changed.connect(_on_player_setting_changed)
	_settings_hooked = true


## A WorldEnvironment or a particle joins the tree AFTER boot (the globe builds
## its environment when the world loads), so the flags are re-applied when one
## arrives -- one signal, no per-frame scan.
func _hook_world_entries() -> void:
	if _world_hooked:
		return
	var tree := _tree()
	if tree == null:
		return
	tree.node_added.connect(_on_node_added)
	_world_hooked = true


func _on_node_added(node: Node) -> void:
	if node is WorldEnvironment:
		_apply_environment_flags()
	elif node.is_in_group(PARTICLE_GROUP):
		_set_particle_visibility()


## Resolve PlayerConfig from the MAIN LOOP's root, not from this node's own
## position: a probe can hold the service before it is parented, and an absolute
## path off an unparented node resolves to null without an error.
func _player_config_node() -> Node:
	var tree := _tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("PlayerConfig")


func _tree() -> SceneTree:
	if is_inside_tree() and get_tree() != null:
		return get_tree()
	var loop = Engine.get_main_loop()
	return loop if loop is SceneTree else null


## A settings reset re-applies everything, which is why "reset" is not a key and
## is not filtered out by the key check.
func _on_player_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if key != "reset" and not GRAPHICS_SETTING_KEYS.has(key):
		return
	refresh_graphics_settings()
