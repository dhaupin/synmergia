## test_graphics_service - the Graphics tab's engine-backed switches have a
## READER, and the reader is proved on the real engine object.
##
## The defect class: the settings panel authored the row, nothing read the key,
## so the switch saved a value and changed nothing. Each leg here flips the
## setting through PlayerConfig and asserts the CONSUMER moved -- and the value
## it moved to is read from the ladder record, never from a hardcoded literal
## (a test that repeats the data would pass with the record deleted).
##
## What is asserted for real in a headless run: Engine.max_fps, the root
## viewport's scaling_3d_scale / mesh_lod_threshold / msaa_3d /
## positional_shadow_atlas_size / content_scale_factor, an Environment's
## glow_enabled and ssao_enabled, and a node group's visibility. The
## DisplayServer window/vsync calls have no driver here, so those legs assert the
## resolved INTENT (applied_state()), which is the most a headless boot can
## honestly observe.
##
## The tier legs: glow/SSAO are the AND of the player switch and the band that
## SkyLaw.build_environment() authors (LOW: neither, MEDIUM: glow only, HIGH:
## both); on the web the auto-selected band bounds the render scale (never
## above the band's ladder row) and caps LOW at 30 fps. `web_override` stands
## in for OS.has_feature("web") so the applied path is proved headlessly.
##
##   sh ./scripts/godot_test_runner.sh test_graphics_service -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const QualityTierRef = preload("res://core/world/quality_tier.gd")

var _pass := 0
var _fail := 0
var _pc: Node = null
var _gfx: Node = null
var _written: Array = []
var _old_max_fps := 0
var _old_ui_scale := 1.0


func _initialize() -> void:
	print("=== GRAPHICS SERVICE ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_gfx = root.get_node_or_null("GraphicsService")
	_ok("PlayerConfig autoload present", _pc != null)
	_ok("GraphicsService autoload present", _gfx != null)
	if _pc == null or _gfx == null:
		_finish()
		return
	# Script-mode guard: the autoload's _ready may not have fired yet.
	_gfx.ensure_initialized()
	_gfx.refresh_graphics_settings()
	_old_max_fps = Engine.max_fps
	_old_ui_scale = root.content_scale_factor
	await process_frame

	_test_shape()
	_test_record()
	_test_anisotropy()
	_test_tier_glow_law()
	_test_tier_web_scale_and_fps()
	_test_settings_move_their_consumers()
	_test_windows_and_vsync_intent()
	await _test_environment()
	await _test_particles()
	_test_ui_scale_clamped()
	_test_boot_read()
	_test_reset_signal()
	_test_negative_control()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write(key: String, value: Variant) -> void:
	if not _written.has(key):
		_written.append(key)
	_pc.set_account_setting(key, value, false)


## Every key this service reads must be a key the settings SHAPE accepts: a key
## outside AccountSettingsData.KEYS was a write the validator would refuse, so it
## could not survive a reload even when the engine obeyed it.
func _test_shape() -> void:
	print("--- every read key is a shaped account setting ---")
	var unknown: Array = []
	for key in _gfx.GRAPHICS_SETTING_KEYS:
		if not AccountSettingsData.KEYS.has(key):
			unknown.append(key)
	_ok("all %d read keys are in AccountSettingsData.KEYS" % _gfx.GRAPHICS_SETTING_KEYS.size(),
		unknown.is_empty(), "unknown=%s" % str(unknown))
	var record: AccountSettingsData = AccountSettingsData.current()
	_ok("the defaults record resolves", record != null)
	if record != null:
		_ok("the record is valid (all %d shaped rows present)" % AccountSettingsData.KEYS.size(),
			record.validation_error().is_empty(), record.validation_error())
	_ok("the live hook reached PlayerConfig.setting_changed", bool(_gfx.get("_settings_hooked")))


func _test_record() -> void:
	print("--- the ladder record ---")
	var record: GraphicsPresetsData = GraphicsPresetsData.current()
	_ok("presets record resolves from data/balance", record != null,
		"refusal=%s" % str(_gfx.last_refusal()))
	if record == null:
		return
	_ok("presets record validates", record.validation_error().is_empty(),
		record.validation_error())
	for list_name in GraphicsPresetsData.LISTS:
		var rows: Array = GraphicsPresetsData.rows_of(list_name)
		var labels: PackedStringArray = GraphicsPresetsData.labels(list_name)
		_ok("%s authors rows whose labels are all shown" % list_name,
			rows.size() > 0 and labels.size() == rows.size(),
			"%d rows" % rows.size())
	_ok("an unknown ladder name answers empty", _gfx.preset_row("no_such_ladder", 0).is_empty())
	_ok("an out-of-range index answers empty", _gfx.preset_row("quality_tiers", 99).is_empty())
	_ok("no refusal with a valid record", _gfx.last_refusal() == "", str(_gfx.last_refusal()))


## MSAA default and anisotropy by tier. The engine default is MSAA off
## (project setting); the account setting's AA row turns 2x/4x/8x on. Anisotropy
## keeps the project 4x on desktop and on web HIGH, and drops the web client
## below HIGH (the 720p-1080p browser band) to 2x.
func _test_anisotropy() -> void:
	print("--- MSAA default / anisotropy by tier ---")
	_ok("the project's engine default is MSAA off",
		int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")) == Viewport.MSAA_DISABLED,
		"project msaa_3d=%s" % str(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")))
	_gfx.refresh_graphics_settings()
	_ok("desktop / headless keeps the project 4x anisotropy",
		int(root.anisotropic_filtering_level) == int(_gfx.ANISO_PROJECT) \
			and int(_gfx.applied_state().anisotropy) == int(_gfx.ANISO_PROJECT),
		"anisotropic_filtering_level=%d applied=%s" % [int(root.anisotropic_filtering_level), str(_gfx.applied_state().anisotropy)])
	_ok("anisotropy law: desktop stays 4x on every tier",
		int(_gfx.anisotropy_level_for("high", false)) == 2 \
			and int(_gfx.anisotropy_level_for("medium", false)) == 2 \
			and int(_gfx.anisotropy_level_for("low", false)) == 2)
	_ok("anisotropy law: web HIGH keeps 4x, web MEDIUM/LOW drop to 2x",
		int(_gfx.anisotropy_level_for("high", true)) == 2 \
			and int(_gfx.anisotropy_level_for("medium", true)) == 1 \
			and int(_gfx.anisotropy_level_for("low", true)) == 1)


## Glow and SSAO by tier: the player switch is ANDed with the band's capability
## that SkyLaw.build_environment() authors. The service must never turn a pass
## back on that the world's band left out.
func _test_tier_glow_law() -> void:
	print("--- glow / SSAO by tier (the switch never overrides the band) ---")
	_ok("glow law: LOW never glows, MEDIUM/HIGH follow the switch",
		not _gfx.glow_setting_for("low", true) \
			and _gfx.glow_setting_for("medium", true) \
			and _gfx.glow_setting_for("high", true) \
			and not _gfx.glow_setting_for("high", false))
	_ok("SSAO law: HIGH only, and only with the switch on",
		_gfx.ssao_setting_for("high", true) \
			and not _gfx.ssao_setting_for("high", false) \
			and not _gfx.ssao_setting_for("medium", true) \
			and not _gfx.ssao_setting_for("low", true))
	var env := Environment.new()
	_gfx.set_environment_target(env)
	_write("bloom_effects", true)
	_write("ambient_occlusion", true)
	QualityTierRef.install("low", {}, "test")
	_gfx.refresh_graphics_settings()
	_ok("LOW band: bloom switch on still leaves glow and SSAO off",
		env.glow_enabled == false and env.ssao_enabled == false \
			and bool(_gfx.applied_state().get("glow", true)) == false \
			and bool(_gfx.applied_state().get("ssao", true)) == false,
		"glow=%s ssao=%s" % [str(env.glow_enabled), str(env.ssao_enabled)])
	QualityTierRef.install("medium", {}, "test")
	_gfx.refresh_graphics_settings()
	_ok("MEDIUM band: glow comes back, SSAO stays off",
		env.glow_enabled == true and env.ssao_enabled == false \
			and bool(_gfx.applied_state().get("glow", false)) == true \
			and bool(_gfx.applied_state().get("ssao", true)) == false,
		"glow=%s ssao=%s" % [str(env.glow_enabled), str(env.ssao_enabled)])
	QualityTierRef.install("high", {}, "test-restore")
	_gfx.refresh_graphics_settings()
	_ok("HIGH band: both follow the switches, applied_state names the band",
		env.glow_enabled == true and env.ssao_enabled == true \
			and str(_gfx.applied_state().get("quality_tier", "")) == QualityTierRef.HIGH,
		"tier=%s" % str(_gfx.applied_state().get("quality_tier")))
	_gfx.set_environment_target(null)


## Web tier wiring: on the web the auto-selected band bounds the render scale
## (never above the band's own ladder row) and caps the LOW band at 30 fps;
## desktop keeps the account row and the player's Max FPS untouched.
func _test_tier_web_scale_and_fps() -> void:
	print("--- web tier wiring: render scale cap + LOW frame cap ---")
	var low_scale: float = float(GraphicsPresetsData.row("quality_tiers", 0).get("render_scale", -1.0))
	var medium_scale: float = float(GraphicsPresetsData.row("quality_tiers", 1).get("render_scale", -1.0))
	_ok("render scale law: web never renders above the band's row (medium %.2f, low %.2f)" % [medium_scale, low_scale],
		is_equal_approx(_gfx.render_scale_for("medium", 1.0, true), medium_scale) \
			and is_equal_approx(_gfx.render_scale_for("low", 1.0, true), low_scale) \
			and is_equal_approx(_gfx.render_scale_for("high", 1.0, true), 1.0))
	_ok("render scale law: a lower player choice still applies, desktop is uncapped",
		is_equal_approx(_gfx.render_scale_for("medium", 0.5, true), 0.5) \
			and is_equal_approx(_gfx.render_scale_for("low", low_scale, false), low_scale) \
			and is_equal_approx(_gfx.render_scale_for("medium", 1.0, false), 1.0))
	_ok("frame cap law: web LOW caps at %d fps, lower wins, MEDIUM/desktop untouched" % int(_gfx.WEB_LOW_MAX_FPS),
		int(_gfx.max_fps_for("low", 60, true)) == int(_gfx.WEB_LOW_MAX_FPS) \
			and int(_gfx.max_fps_for("low", 24, true)) == 24 \
			and int(_gfx.max_fps_for("low", 0, true)) == int(_gfx.WEB_LOW_MAX_FPS) \
			and int(_gfx.max_fps_for("medium", 60, true)) == 60 \
			and int(_gfx.max_fps_for("low", 60, false)) == 60 \
			and int(_gfx.max_fps_for("high", 0, true)) == 0)
	# The applied path, as a browser sees it (web_override stands in for
	# OS.has_feature("web"), which a headless run cannot flip).
	_gfx.web_override = 1
	_write("graphics_quality", 2)
	_write("max_fps", 60)
	QualityTierRef.install("medium", {}, "test")
	_gfx.refresh_graphics_settings()
	_ok("web MEDIUM band + default high account row applies the MEDIUM render scale",
		is_equal_approx(float(root.scaling_3d_scale), medium_scale) \
			and is_equal_approx(float(_gfx.applied_state().quality_scale), medium_scale),
		"scaling_3d_scale=%f want=%f" % [root.scaling_3d_scale, medium_scale])
	_ok("web MEDIUM band keeps the player's 60 fps", Engine.max_fps == 60,
		"Engine.max_fps=%d" % Engine.max_fps)
	QualityTierRef.install("low", {}, "test")
	_gfx.refresh_graphics_settings()
	_ok("web LOW band applies the LOW render scale and the %d fps cap" % int(_gfx.WEB_LOW_MAX_FPS),
		is_equal_approx(float(root.scaling_3d_scale), low_scale) \
			and Engine.max_fps == int(_gfx.WEB_LOW_MAX_FPS),
		"scaling_3d_scale=%f Engine.max_fps=%d" % [root.scaling_3d_scale, Engine.max_fps])
	_write("max_fps", 20)
	_ok("web LOW band: a 20 fps player choice is not raised to the cap", Engine.max_fps == 20,
		"Engine.max_fps=%d" % Engine.max_fps)
	_write("max_fps", 60)
	_gfx.web_override = -1
	QualityTierRef.install("high", {}, "test-restore")
	_write("graphics_quality", 2)
	_gfx.refresh_graphics_settings()


## graphics_quality, antialiasing, shadow_quality, max_fps: each moves a real
## engine value, and the value it moves to comes from the record.
func _test_settings_move_their_consumers() -> void:
	print("--- quality / AA / shadows / frame rate ---")

	_write("graphics_quality", 0)
	var low: Dictionary = GraphicsPresetsData.row("quality_tiers", 0)
	_ok("graphics_quality=low sets the render scale",
		is_equal_approx(float(root.scaling_3d_scale), float(low.get("render_scale", -1.0))),
		"scaling_3d_scale=%f row=%s" % [root.scaling_3d_scale, str(low.get("render_scale"))])
	_ok("graphics_quality=low sets the mesh LOD threshold",
		is_equal_approx(float(root.mesh_lod_threshold), float(low.get("mesh_lod_threshold", -1.0))),
		"mesh_lod_threshold=%f" % root.mesh_lod_threshold)
	_write("graphics_quality", 2)
	_ok("graphics_quality=high restores full render scale",
		is_equal_approx(float(root.scaling_3d_scale), 1.0),
		"scaling_3d_scale=%f" % root.scaling_3d_scale)

	_write("antialiasing", 3)
	_ok("antialiasing=8x sets the root viewport MSAA",
		int(root.msaa_3d) == int(GraphicsPresetsData.row("aa_modes", 3).get("msaa", -1)),
		"msaa_3d=%d" % root.msaa_3d)
	_write("antialiasing", 1)
	_ok("antialiasing=2x sets it back", int(root.msaa_3d) == Viewport.MSAA_2X,
		"msaa_3d=%d" % root.msaa_3d)

	_write("shadow_quality", 0)
	_ok("shadow_quality=low sets the positional shadow atlas",
		int(root.positional_shadow_atlas_size) == int(GraphicsPresetsData.row("shadow_tiers", 0).get("atlas_size", -1)),
		"atlas=%d" % root.positional_shadow_atlas_size)
	_ok("shadow_quality=low carries its directional mode",
		int(_gfx.applied_state().shadow_mode) == int(GraphicsPresetsData.row("shadow_tiers", 0).get("shadow_mode", -1)))
	_write("shadow_quality", 2)
	_ok("shadow_quality=high sets the atlas up",
		int(root.positional_shadow_atlas_size) == 4096,
		"atlas=%d" % root.positional_shadow_atlas_size)

	_write("max_fps", 144)
	_ok("max_fps reaches Engine.max_fps", Engine.max_fps == 144, "Engine.max_fps=%d" % Engine.max_fps)
	_write("max_fps", 60)
	_ok("max_fps follows a second change", Engine.max_fps == 60, "Engine.max_fps=%d" % Engine.max_fps)


## The window/vsync switches: no display driver in a headless run, so the leg is
## the resolved intent rather than a DisplayServer readback.
func _test_windows_and_vsync_intent() -> void:
	print("--- resolution / window mode / vsync (intent) ---")
	_write("resolution", 2)
	var want_size: Variant = GraphicsPresetsData.row("resolutions", 2).get("size", null)
	_ok("resolution=index 2 resolves that row's size",
		want_size is Vector2i and _gfx.applied_state().resolution == want_size,
		"applied=%s want=%s" % [str(_gfx.applied_state().resolution), str(want_size)])
	_write("window_mode", 1)
	_ok("window_mode=borderless resolves the row's mode and flag",
		int(_gfx.applied_state().window_mode) == int(GraphicsPresetsData.row("window_modes", 1).get("mode", -1)),
		"applied=%d" % int(_gfx.applied_state().window_mode))
	_ok("borderless is a FLAG on a windowed shell, not a fifth mode",
		bool(GraphicsPresetsData.row("window_modes", 1).get("borderless", false)))
	_write("vsync_enabled", false)
	_ok("vsync off resolves", _gfx.applied_state().vsync == false)
	_write("vsync_enabled", true)
	_ok("vsync on resolves", _gfx.applied_state().vsync == true)
	_write("resolution", 0)
	_write("window_mode", 0)


## bloom_effects and ambient_occlusion move the live Environment -- including one
## that enters the tree AFTER the setting was flipped (the globe builds its
## WorldEnvironment when the world loads).
func _test_environment() -> void:
	print("--- bloom / ambient occlusion ---")
	var holder := Node.new()
	holder.name = "EnvHost"
	root.add_child(holder)
	var env := Environment.new()

	_write("bloom_effects", false)
	_write("ambient_occlusion", false)
	holder.add_child(WorldEnvironment.new())
	var world_env: WorldEnvironment = holder.get_child(0)
	world_env.environment = env
	# The node_added hook is what catches a world that loads late.
	_ok("bloom off reaches an Environment added after the flip", env.glow_enabled == false)
	_ok("ambient occlusion off reaches it too", env.ssao_enabled == false)

	_write("bloom_effects", true)
	_write("ambient_occlusion", true)
	_ok("bloom on reaches the same Environment", env.glow_enabled == true)
	_ok("ambient occlusion on reaches it too", env.ssao_enabled == true)

	# An explicitly handed target (a tool with no tree) is honoured the same way.
	var second := Environment.new()
	_gfx.set_environment_target(second)
	_ok("a handed-in Environment takes the same flags",
		second.glow_enabled == true and second.ssao_enabled == true)
	_gfx.set_environment_target(null)
	holder.queue_free()
	await process_frame


func _test_particles() -> void:
	print("--- particle effects (the world_particles group) ---")
	var particles := GPUParticles3D.new()
	particles.name = "TestParticles"
	root.add_child(particles)
	particles.add_to_group("world_particles")
	_write("particle_effects", false)
	_ok("particle off hides the group", particles.visible == false)
	_write("particle_effects", true)
	_ok("particle on shows the group again", particles.visible == true)
	_write("particle_effects", false)
	_ok("particles_enabled() reports the switch", _gfx.particles_enabled() == false)
	_write("particle_effects", true)
	_ok("particles_enabled() follows it back", _gfx.particles_enabled() == true)
	particles.queue_free()
	await process_frame


func _test_ui_scale_clamped() -> void:
	print("--- ui_scale (the graphics tab's live preview) ---")
	_write("ui_scale", 1.3)
	_ok("ui_scale reaches content_scale_factor",
		is_equal_approx(root.content_scale_factor, 1.3),
		"content_scale_factor=%f" % root.content_scale_factor)
	_write("ui_scale", 5.0)
	_ok("ui_scale is clamped to the authored 1.4 ceiling",
		is_equal_approx(root.content_scale_factor, 1.4),
		"content_scale_factor=%f" % root.content_scale_factor)
	_write("ui_scale", 0.1)
	_ok("ui_scale is clamped to the authored 0.9 floor",
		is_equal_approx(root.content_scale_factor, 0.9),
		"content_scale_factor=%f" % root.content_scale_factor)
	_write("ui_scale", 1.0)


## The BOOT leg: refresh re-READS PlayerConfig, so a saved value is honoured
## before the settings panel is ever opened (no signal involved).
func _test_boot_read() -> void:
	print("--- boot read ---")
	_write("max_fps", 240)
	_gfx.set("_max_fps", 1)
	Engine.max_fps = 1
	_gfx.refresh_graphics_settings()
	_ok("refresh re-reads the saved frame rate", Engine.max_fps == 240,
		"Engine.max_fps=%d" % Engine.max_fps)
	_write("max_fps", 60)


## A settings reset must re-apply EVERYTHING, or a reset leaves the engine at
## the previous values. `reset` is not a graphics key, so it is only honoured
## because the handler special-cases it -- and the negative control pins that an
## unknown key is still ignored.
func _test_reset_signal() -> void:
	print("--- reset ---")
	_write("max_fps", 45)
	_gfx.set("_max_fps", 1)
	Engine.max_fps = 1
	# The panel's Defaults button resets the store and emits this same signal;
	# emitting it here proves the handler without writing a saved reset.
	_pc.setting_changed.emit(0, "reset", true)
	_ok("a reset re-reads the config", Engine.max_fps == 45,
		"Engine.max_fps=%d" % Engine.max_fps)

	_gfx.set("_max_fps", 1)
	Engine.max_fps = 1
	_pc.setting_changed.emit(0, "not_a_graphics_key", true)
	_ok("an unknown key is ignored by the handler", Engine.max_fps == 1,
		"Engine.max_fps=%d" % Engine.max_fps)
	_write("max_fps", 60)


## NEGATIVE CONTROL: with the record gone the service refuses BY NAME and keeps
## the engine where it was -- it never invents a tier.
func _test_negative_control() -> void:
	print("--- negative control: no record, no ladder ---")
	_write("graphics_quality", 2)
	var before_scale: float = root.scaling_3d_scale
	var old_path: String = _gfx.presets_path
	_gfx.presets_path = "res://data/balance/no_such_graphics_presets.tres"
	_gfx.invalidate_presets()
	_gfx.apply_graphics_settings({"graphics_quality": 0})
	_ok("a missing record refuses by name",
		_gfx.last_refusal().contains("no_such_graphics_presets"), _gfx.last_refusal())
	_ok("no tier is invented from code", is_equal_approx(root.scaling_3d_scale, before_scale),
		"scaling_3d_scale=%f (was %f)" % [root.scaling_3d_scale, before_scale])

	_gfx.presets_path = old_path
	_gfx.invalidate_presets()
	_gfx.refresh_graphics_settings()
	_ok("the real record resolves again", _gfx.last_refusal() == "", _gfx.last_refusal())
	_ok("and the ladder applies once more", is_equal_approx(float(root.scaling_3d_scale), 1.0),
		"scaling_3d_scale=%f" % root.scaling_3d_scale)


func _finish() -> void:
	# Leave the account store and the engine clean for whatever runs next.
	if _pc != null:
		for key in _written:
			_pc.set_account_setting(key, AccountSettingsData.get_default(key), false)
	if _gfx != null:
		_gfx.refresh_graphics_settings()
	Engine.max_fps = _old_max_fps
	root.content_scale_factor = _old_ui_scale
	print("=== GRAPHICS SERVICE SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
