## HudLayer - Top-level CanvasLayer that hosts every in-world HUD widget.
## Instantiated as a child of the playable world scene.
##
## Composition (all created at runtime; no manual scene editing required):
##   - MenuManager (CanvasLayer; owns all panels + slot rows)
##   - ActionBar, QuickAccessBar, BuffBar (HUD widgets)
##   - CombatLog (right side, scrollable)
##   - TargetFrame, BossHealthBar (combat feedback)
##   - Minimap + WorldMap (top-right corner; click expands)
##   - DialogUI (NPC dialog)
##   - SettingsPanel (Esc; toggled by MenuManager)
##   - AdminToolbar (F3; visible to admins only)
##
## All children are added under a single CanvasLayer so they render above
## the 3D world and below any full-screen menu.
extends CanvasLayer
class_name HudLayer
## Runtime autoload lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- test_ui_doors).
func _perm_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func _gcfg() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameConfig")) if tree and tree.root else null

func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _gm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null


const CharacterData := preload("res://core/schemas/character_data.gd")
## The combat log's authored rect (its own constants) for the left column law:
## the law must read the authored rect, never the one it placed last time.
const CombatLogScript := preload("res://ui/components/combat_log.gd")

const LAYER_HUD: int = 10
## Authored compass strip (hud_layer.tscn y 60..100). Landscape keeps it; a
## portrait stack moves it under the tap-floor top bar and restores it later.
const COMPASS_TOP: float = 60.0
const COMPASS_HEIGHT: float = 40.0

static var instance: CanvasLayer = null

## Tree-safe GameLog lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- test_ui_doors).
static func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _event_hub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null

## THE one playable-HUD init (feedback #5): every playable scene calls
## HudLayer.ensure_installed(scene_root) and gets the same composition
## -- hud_layer.tscn (menus, bars, chat, minimap) plus the touch HUD
## bridged to the player's camera when it exposes orbit_camera. Scenes
## that embed hud_layer.tscn directly (world_playable.tscn) need
## nothing; the touch-HUD half of this contract is the InputManager's
## gameplay-state gate, so menus never show controls. Idempotent.
static func ensure_installed(scene_root: Node) -> void:
	if instance != null and is_instance_valid(instance) and instance.is_inside_tree():
		return
	if scene_root.get_node_or_null("HudLayer") != null:
		return
	var packed: PackedScene = load("res://ui/hud/hud_layer.tscn")
	if packed == null:
		var gl := _glog()
		if gl:
			gl.warn("HudLayer: hud_layer.tscn missing; HUD disabled")
		return
	var hud: CanvasLayer = packed.instantiate()
	hud.name = "HudLayer"
	scene_root.add_child(hud)
	var gl_ok := _glog()
	if gl_ok:
		gl_ok.info("HudLayer: installed on %s (single playable-HUD init)" % scene_root.name)

## All widget children are optional; missing widgets just disable their
## own panel. We look them up by name and skip wiring if absent.
@onready var _menu_manager: Node = _find("MenuManager")
@onready var _action_bar: Node = _find("ActionBar")
@onready var _quick_access_bar: Node = _find("QuickAccessBar")
@onready var _buff_bar: Node = _find("BuffBar")
@onready var _combat_log: Node = _find("CombatLog")
@onready var _target_frame: Node = _find("TargetFrame")
@onready var _boss_health_bar: Node = _find("BossHealthBar")
@onready var _minimap: Node = _find("Minimap")
@onready var _world_map: Node = _find("WorldMap")
@onready var _settings_panel: Node = _find("SettingsPanel")
@onready var _admin_toolbar: Node = _find("AdminToolbar")
@onready var _main_menu_bar: Node = _find("MainMenuBar")

## The gameplay hotbar is HUD furniture, not a modal. While a panel/modal or the
## full World Map owns the screen it yields: otherwise a tall panel covers only
## the top row of a two-row SkillBar (leaving the second row peeking below the
## plate) and the full-screen map lets the hotbar draw over its bottom controls.
## Restored through SkillBar's own refresh (`_refresh`) so visibility stays the
## widget's law and is never forced on without a body.
var _skill_bar_yielded: bool = false
var _skill_bar_saved_mode: int = Node.PROCESS_MODE_INHERIT
## Resolved once from the installed node: the per-frame yield check reads this
## reference instead of walking the scene path every frame.
var _skill_bar_cached: Control = null
## Re-entry guard for `_apply_hud_layout`: placing a Control can emit `resized`
## and that signal is connected to the same layout pass for the party column.
var _layout_busy: bool = false


func _ready() -> void:
	# The one theme every Control inherits (menus, HUD, dialogs). Applied
	# before any widget builds so a panel cannot style itself against the
	# stock Godot theme and then sit next to one that inherited ours.
	UITheme.apply_root(get_tree().root)
	if instance == null:
		instance = self
	else:
		queue_free()
		return

	layer = LAYER_HUD
	_setup_accessibility()
	# Both read the local body themselves and are optional at runtime, so they
	# are installed BEFORE the display settings pass (which gates SelfFrame's
	# HP bar) and long before the first frame. The authored scene stays one
	# panel per concept; these two are the always-on gameplay furniture.
	_install_self_frame()
	_install_skill_bar()
	_install_interact_prompt()
	_apply_display_settings()
	var pc := get_node_or_null("/root/PlayerConfig")
	if pc != null and pc.has_signal("setting_changed") \
			and not pc.setting_changed.is_connected(_on_account_setting_changed):
		pc.setting_changed.connect(_on_account_setting_changed)
	_wire_widgets()
	_bind_to_world()
	_install_horde_bar()
	_install_storm_bar()
	_install_sea_bar()
	_install_integrator()
	_install_combat_feedback_bridge()
	_setup_main_menu_bar()
	_apply_hud_layout()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_hud_layout):
		vp.size_changed.connect(_apply_hud_layout)
	# The party frames column comes and goes with the party: the combat log
	# docks under it while it is on screen and returns to the top-left slot
	# when it leaves. The re-solve rides the column's one law.
	var party := _find("PartyFrames") as Control
	if party != null and not party.visibility_changed.is_connected(_apply_hud_layout):
		party.visibility_changed.connect(_apply_hud_layout)
	# The column is content-tall, so a member joining or leaving moves its
	# bottom edge without a visibility change: the dock follows the resize.
	if party != null and not party.resized.is_connected(_apply_hud_layout):
		party.resized.connect(_apply_hud_layout)
	_sync_hotbar_yield()


func _process(_delta: float) -> void:
	# A hidden HUD (menu, loading, cutscene) has nothing to yield or prompt:
	# GameManager hides this layer outside play, and both syncs are reads of
	# a visible HUD's state.
	if not visible:
		return
	_sync_hotbar_yield()
	_sync_interact_prompt()


## True while a dismissible surface (MenuManager panel, interaction modal,
## dialog or full-screen World Map) owns the screen. Uses MenuManager's ONE
## predicate (`any_ui_open`) so this yields exactly when the Back gesture has
## something to close; the World Map check is the fallback for a bare HUD
## with no MenuManager instance.
func _overlay_owns_screen() -> bool:
	var mm: Node = _menu_manager if _menu_manager != null and is_instance_valid(_menu_manager) else _find("MenuManager")
	if mm != null and mm.has_method("any_ui_open") and bool(mm.call("any_ui_open")):
		return true
	var wm: Node = _world_map if _world_map != null and is_instance_valid(_world_map) else _find("WorldMap")
	if wm != null and is_instance_valid(wm) and wm is CanvasItem and (wm as CanvasItem).visible:
		if wm.has_method("is_minimap") and not bool(wm.call("is_minimap")):
			return true
	return false


func _sync_hotbar_yield() -> void:
	var bar: Control = _skill_bar_cached if _skill_bar_cached != null and is_instance_valid(_skill_bar_cached) else null
	if bar == null:
		bar = _find("SkillBar") as Control
		if bar == null:
			return
		_skill_bar_cached = bar
	var yield_now := _overlay_owns_screen()
	if yield_now == _skill_bar_yielded:
		return
	_skill_bar_yielded = yield_now
	if yield_now:
		_skill_bar_saved_mode = bar.process_mode
		bar.process_mode = Node.PROCESS_MODE_DISABLED
		bar.visible = false
	else:
		bar.process_mode = _skill_bar_saved_mode
		if bar.has_method("_refresh"):
			bar.call("_refresh")


## The top-right column is ONE law (HudLayout), applied at ready and again on
## every resize. Before it, each panel placed itself: the quest tracker was
## authored on top of the minimap disk and the buff chips sat on the target
## frame at 800 px wide (see hud_layout.gd). Sizes stay the scene's; only the
## positions are the law's answer.
func _apply_hud_layout() -> void:
	if _layout_busy:
		return
	var vp := get_viewport()
	if vp == null or not is_inside_tree():
		return
	var size := vp.get_visible_rect().size
	if size.x < 1.0 or size.y < 1.0:
		return
	var minimap := _find("Minimap") as Control
	var tracker := _find("QuestTracker") as Control
	var buff := _find("BuffBar") as Control
	var target := _find("TargetFrame") as Control
	if minimap == null or tracker == null or buff == null or target == null:
		return
	_layout_busy = true
	var compass := _find("Compass") as Control
	var main_bar := _find("MainMenuBar") as Control
	var log_widget := _find("CombatLog") as Control
	var party := _find("PartyFrames") as Control
	var self_frame := _find("SelfFrame") as Control
	var portrait: bool = HudLayout.is_portrait(size)
	var stack: Dictionary = {}
	if compass != null:
		if portrait and main_bar != null and main_bar.get_global_rect().size.y > 0.01:
			stack = HudLayout.solve_portrait_stack(size,
				main_bar.get_global_rect().end.y, compass.offset_top,
				COMPASS_HEIGHT, target.get_global_rect(),
				Rect2(CombatLogScript.PANEL_POS, CombatLogScript.PANEL_SIZE),
				buff.get_global_rect())
			compass.offset_top = float(stack["compass_top"])
			compass.offset_bottom = float(stack["compass_bottom"])
			# The live tap floor grows the log's header on small glass; give the
			# strip room for its control row plus a real transcript.
			var portrait_log: Rect2 = stack["log"]
			var want_log_h: float = maxf(portrait_log.size.y, UIStyles.tap_floor() * 2.0 + 36.0)
			portrait_log.size.y = minf(want_log_h, size.y - portrait_log.position.y - HudLayout.PORTRAIT_GAP)
			stack["log"] = portrait_log
			_place_if_changed(target, stack["target"] as Rect2)
			if party != null and party.visible:
				var party_rect: Rect2 = party.get_global_rect()
				party_rect.position.y = maxf(party_rect.position.y, float(stack["content_top"]))
				_place_if_changed(party, party_rect)
		elif not portrait and (not is_equal_approx(compass.offset_top, COMPASS_TOP)
				or not is_equal_approx(compass.offset_bottom, COMPASS_TOP + COMPASS_HEIGHT)):
			compass.offset_top = COMPASS_TOP
			compass.offset_bottom = COMPASS_TOP + COMPASS_HEIGHT
	var solved: Dictionary = HudLayout.solve(size, minimap.get_global_rect(),
		tracker.get_global_rect(), buff.get_global_rect(), target.get_global_rect(),
		minimap.visible)
	var solved_buff: Rect2 = solved["buff"]
	var solved_tracker: Rect2 = solved["tracker"]
	if portrait and not stack.is_empty():
		solved_buff.position.y = float(stack["buff_top"])
		var tracker_floor: float = solved_buff.end.y + HudLayout.GAP
		if solved_tracker.position.y < tracker_floor:
			solved_tracker.position.y = tracker_floor
	_place(minimap, solved["minimap"])
	_place(tracker, solved_tracker)
	_place(buff, solved_buff)
	# Left column: the party frames column and the combat log want the same
	# slot (both 340 px tall in a 480 px column), so with a party on screen
	# the log docks under the party frames, above the self frame.
	if log_widget != null and party != null and self_frame != null:
		var authored := Rect2(CombatLogScript.PANEL_POS, CombatLogScript.PANEL_SIZE)
		if portrait and not stack.is_empty():
			authored = stack["log"]
		var log_rect: Rect2 = HudLayout.solve_left_column(
			party.get_global_rect(), party.visible, authored,
			self_frame.get_global_rect())
		_place_if_changed(log_widget, log_rect)
		if log_widget.has_method("set_compact"):
			log_widget.call("set_compact", portrait
				or log_rect.size.y < float(CombatLogScript.COMPACT_HEIGHT))
	_layout_busy = false


## Apply one answered rect only when it moves or resizes the node. Protects
## the party column's own `resized -> _apply_hud_layout` edge from re-placing
## itself on every pass.
func _place_if_changed(node: Control, rect: Rect2) -> void:
	if node == null or not is_instance_valid(node):
		return
	var on_top_left: bool = node.anchor_left == 0.0 and node.anchor_top == 0.0 \
		and node.anchor_right == 0.0 and node.anchor_bottom == 0.0
	if on_top_left and node.position.distance_to(rect.position) < 0.01 \
			and node.size.distance_to(rect.size) < 0.01:
		return
	_place(node, rect)


## Apply one answered rect. Anchors become top-left so the law's numbers ARE
## the rect; a widget that keeps right/bottom anchors would re-derive a
## different rect the next time its minimum size changed.
func _place(node: Control, rect: Rect2) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.set_anchors_preset(Control.PRESET_TOP_LEFT)
	node.position = rect.position
	node.size = rect.size

## The three UI-side display rows. "Show Minimap" had no reader at all: the
## disk was always built and always visible. `show_fps_counter` and
## `show_health_bars` (the Graphics tab's other two HUD rows) were written by
## the panel and read by nobody, the same defect class. ONE LAW for all three:
## applied at ready and again from the setting_changed handler, so a fresh boot
## and a live toggle take the same path and neither can drift.
const FPS_COUNTER_NAME: String = "FpsCounter"
## The E-prompt label (bottom centre, above the action bar): the nearest
## Concord prop's own words, e.g. "[E] Read the waystone". The globe body
## answers (nearest_interact_prompt); empty text hides the label.
const INTERACT_PROMPT_NAME: String = "InteractPrompt"
## About 4 Hz. A frame-rate readout rewritten every frame costs more than it
## reports, and a number that changes sixty times a second cannot be read.
const FPS_REFRESH_SEC: float = 0.25
## `show_health_bars` gates the BAR, never the whole widget: TargetFrame and
## BossHealthBar also carry a name/level/phase the player still needs, and a
## party member keeps its name, role and distance. Every health bar in this
## tree is named "HPBar", and TargetFrame's numeric "HPLabel" is that bar's
## readout. There are NO floating enemy health bars in this build, so this is
## the setting's full reach -- it is not a general "hide all HP" switch.
## SelfFrame joined the list at round 61: the body the player IS had no
## readout at all, so `show_health_bars` had nothing of the player's own to
## gate (round 59 measured it: Max Health 200 in the sheet, no bar on screen).
const HEALTH_BAR_WIDGETS: Array = ["SelfFrame", "TargetFrame", "BossHealthBar", "PartyFrames"]
const HEALTH_BAR_NODES: Array = ["HPBar", "HPLabel"]

var _fps_counter: Label = null
var _fps_timer: Timer = null
var _interact_prompt: Label = null
var _show_health_bars: bool = true


func _apply_display_settings() -> void:
	_apply_minimap_setting()
	_apply_health_bar_setting()
	_apply_fps_counter_setting()


func _apply_minimap_setting() -> void:
	if _minimap != null and is_instance_valid(_minimap):
		_minimap.visible = bool(PlayerConfig.get_account_setting("show_minimap", true))


func _apply_health_bar_setting() -> void:
	_show_health_bars = bool(PlayerConfig.get_account_setting("show_health_bars", true))
	for widget_name in HEALTH_BAR_WIDGETS:
		var widget := _find(widget_name)
		if widget == null or not is_instance_valid(widget):
			continue
		for node_name in HEALTH_BAR_NODES:
			# owned=false reaches the bars a widget builds in its own _ready --
			# they belong to no packed scene, so an owned-only walk misses them.
			for bar in widget.find_children(node_name, "", true, false):
				if bar is CanvasItem:
					(bar as CanvasItem).visible = _show_health_bars


func _apply_fps_counter_setting() -> void:
	var enabled: bool = bool(PlayerConfig.get_account_setting("show_fps_counter", false))
	var label := _ensure_fps_counter()
	if label == null:
		return
	label.visible = enabled
	if not enabled:
		if _fps_timer != null and is_instance_valid(_fps_timer):
			_fps_timer.stop()
		return
	_refresh_fps_readout()
	var timer := _ensure_fps_timer()
	if timer != null and timer.is_stopped():
		timer.start()


## A small readout in the bottom-right corner. It lives in the HUD's own
## CanvasLayer (10), so it renders under every menu (layer 20) and never joins
## the MenuManager z-stack. Font rung and palette come from UIStyles: a size or
## colour literal here would be a second source (test_ui_type_scale /
## test_ui_buttons gate exactly that).
func _ensure_fps_counter() -> Label:
	if _fps_counter != null and is_instance_valid(_fps_counter):
		return _fps_counter
	var label := Label.new()
	label.name = FPS_COUNTER_NAME
	label.visible = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.anchor_left = 1.0
	label.anchor_top = 1.0
	label.anchor_right = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = -160.0
	label.offset_top = -34.0
	label.offset_right = -8.0
	label.offset_bottom = -6.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	# The palette's label shadow: this readout draws over the 3D world.
	label.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	label.add_theme_constant_override("outline_size", 4)
	UIStyles.apply_accessibility(label, "Frames per second", "Render rate readout", Control.FOCUS_NONE)
	add_child(label)
	_fps_counter = label
	return label


## The interact prompt: one Label, bottom centre above the bottom HUD stack
## (HudLayout.interact_prompt_rect). The entities own the words; the globe
## body picks the nearest one in reach (nearest_interact_prompt); this HUD
## read only shows, places and hides it.
func _install_interact_prompt() -> void:
	if _interact_prompt != null and is_instance_valid(_interact_prompt):
		return
	var label := Label.new()
	label.name = INTERACT_PROMPT_NAME
	label.visible = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size = Vector2(HudLayout.PROMPT_W, HudLayout.PROMPT_H)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	# The palette's label shadow: this prompt draws over the 3D world.
	label.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	label.add_theme_constant_override("outline_size", 5)
	UIStyles.apply_accessibility(label, "Interact prompt", "Press E to use what is in reach", Control.FOCUS_NONE)
	add_child(label)
	_interact_prompt = label


func _sync_interact_prompt() -> void:
	if _interact_prompt == null or not is_instance_valid(_interact_prompt):
		return
	var hero: Node = _live_hero()
	var text: String = ""
	if hero != null and hero.has_method("nearest_interact_prompt"):
		text = str(hero.call("nearest_interact_prompt")).strip_edges()
	if _interact_prompt.text != text:
		_interact_prompt.text = text
		_interact_prompt.visible = text != ""
		# WHAT A SCREEN READER HEARS IS THE PROMPT. The accessible name was the
		# static "Interact prompt", so a blind player heard the label's job and
		# never its words ("[E] Talk to Village Elder") -- the one place the
		# HUD answers "how do I talk to this body".
		UIStyles.apply_accessibility(_interact_prompt,
			text if text != "" else "Interact prompt",
			"Press E to use what is in reach", Control.FOCUS_NONE)
	if _interact_prompt.visible:
		_place_interact_prompt()


## Bottom stack: the prompt clears the hotbar and, when a horde wave is
## showing, the horde bar above it. Both are laid out in logical px.
func _place_interact_prompt() -> void:
	var vp := get_viewport()
	if vp == null or not is_inside_tree():
		return
	var size := vp.get_visible_rect().size
	if size.x < 1.0 or size.y < 1.0:
		return
	var floor_top: float = size.y
	for n in [_find("SkillBar"), _find("HordeBar")]:
		var c: Control = n as Control
		if c == null or not c.visible:
			continue
		var rect: Rect2 = c.get_global_rect()
		if rect.size.y > 0.01:
			floor_top = minf(floor_top, rect.position.y)
	var solved: Rect2 = HudLayout.interact_prompt_rect(size, floor_top)
	if not is_equal_approx(_interact_prompt.position.y, solved.position.y):
		_interact_prompt.position = solved.position


func _ensure_fps_timer() -> Timer:
	if _fps_timer != null and is_instance_valid(_fps_timer):
		return _fps_timer
	var timer := Timer.new()
	timer.name = "FpsCounterTimer"
	timer.wait_time = FPS_REFRESH_SEC
	timer.one_shot = false
	# connect-guard-exempt: this Timer is new, so its timeout has no handler yet.
	timer.timeout.connect(_refresh_fps_readout)
	add_child(timer)
	_fps_timer = timer
	return timer


## The engine's own frame-rate monitor, not a hand-rolled delta average.
## Headless-safe: the monitor exists without a rendering driver and reports 0,
## which is a number, not an error.
func _refresh_fps_readout() -> void:
	if _fps_counter == null or not is_instance_valid(_fps_counter):
		return
	_fps_counter.text = "%d FPS" % int(Performance.get_monitor(Performance.TIME_FPS))


func _on_account_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if key == "show_minimap" or key == "show_health_bars" or key == "show_fps_counter":
		_apply_display_settings()


func _setup_accessibility() -> void:
	# CanvasLayer doesn't have accessibility properties; skip
	# Connect to accessibility setting changes from SettingsPanel
	var hub := _event_hub()
	if hub:
		# Every link is guarded: `_setup_accessibility` runs once today, but a
		# HUD that re-enters the tree would otherwise broadcast twice per change.
		if hub.has_signal("accessibility_text_scale_changed") \
				and not hub.is_connected("accessibility_text_scale_changed", _on_text_scale_changed):
			hub.connect("accessibility_text_scale_changed", _on_text_scale_changed)
		if hub.has_signal("accessibility_reduce_motion_changed") \
				and not hub.is_connected("accessibility_reduce_motion_changed", _on_reduce_motion_changed):
			hub.connect("accessibility_reduce_motion_changed", _on_reduce_motion_changed)
		if hub.has_signal("accessibility_high_contrast_changed") \
				and not hub.is_connected("accessibility_high_contrast_changed", _on_high_contrast_changed):
			hub.connect("accessibility_high_contrast_changed", _on_high_contrast_changed)

## The three broadcast handlers all route through ONE law, in MenuManager:
## the trio is resolved there (through UIStyles, the only reader of the
## account settings) and every widget here takes all three. Calling
## update_accessibility_settings() with no arguments was a runtime arity
## error, so the HUD's own widgets took no setting at all.
func _on_text_scale_changed(scale: float) -> void:
	MenuManager.broadcast_accessibility(self, scale)

func _on_reduce_motion_changed(_enabled: bool) -> void:
	MenuManager.broadcast_accessibility(self)

func _on_high_contrast_changed(_enabled: bool) -> void:
	MenuManager.broadcast_accessibility(self)


## Installs the HordeBar widget (horde/wave encounter display). Lives
## outside the .tscn so the widget is optional at runtime.
## The player's own health/mana/experience readout (ui/hud/self_frame.gd).
## Installed at runtime for the same reason HordeBar is: a missing script
## disables one widget, never the HUD.
func _install_self_frame() -> void:
	if _find("SelfFrame") != null:
		return
	var SelfFrameScript := load("res://ui/hud/self_frame.gd")
	if not SelfFrameScript:
		return
	var frame: Control = SelfFrameScript.new()
	frame.name = "SelfFrame"
	add_child(frame)


## The always-on hotbar drawn from the body's own `skillbar`
## (ui/hud/skill_bar.gd). The authored ActionBar is a UIPanel -- a scrimmed
## menu -- so it was never a play-time surface; this one is.
func _install_skill_bar() -> void:
	if _find("SkillBar") != null:
		_skill_bar_cached = _find("SkillBar") as Control
		return
	var SkillBarScript := load("res://ui/hud/skill_bar.gd")
	if not SkillBarScript:
		return
	var bar: Control = SkillBarScript.new()
	bar.name = "SkillBar"
	_skill_bar_cached = bar
	add_child(bar)


func _install_horde_bar() -> void:
	var HordeBarScript := load("res://ui/components/horde_bar.gd")
	if not HordeBarScript:
		return
	var horde_bar: Control = HordeBarScript.new()
	horde_bar.name = "HordeBar"
	add_child(horde_bar)
	# Sky totem: aurora-window display (weather events). Same optional-
	# at-runtime convention; created right under the horde bar slot.
	var SkyTotemScript := load("res://ui/components/sky_totem.gd")
	if SkyTotemScript:
		var totem: Control = SkyTotemScript.new()
		totem.name = "SkyTotem"
		add_child(totem)


## Installs the StormBar widget (S13 ROYALE fog-wall display), same
## optional-at-runtime convention as HordeBar.
func _install_storm_bar() -> void:
	var StormBarScript := load("res://ui/components/storm_bar.gd")
	if not StormBarScript:
		return
	var storm_bar: Control = StormBarScript.new()
	storm_bar.name = "StormBar"
	add_child(storm_bar)


## Installs the SeaBar widget (S14.7.3 sea-state chip): hidden dry;
## the widget polls the local body's swim book itself, so the install
## stays a one-liner (the same posture the horde bar takes before its
## arena wire).
func _install_sea_bar() -> void:
	var SeaBarScript := load("res://ui/components/sea_bar.gd")
	if not SeaBarScript:
		return
	var sea_bar: Control = SeaBarScript.new()
	sea_bar.name = "SeaBar"
	add_child(sea_bar)


func _install_integrator() -> void:
	var IntegratorScript := load("res://ui/hud/hud_integrator.gd")
	if not IntegratorScript:
		return
	var integrator: Node = IntegratorScript.new()
	integrator.name = "HudIntegrator"
	add_child(integrator)
	integrator.bind(self)
	_install_respawn_ui()
	_install_services()


## The shared combat feedback rows (damage/heal floats, kill-reward +
## loot + quest rows). One owner for both playable worlds; see
## combat_feedback_bridge.gd. Installed AFTER the integrator so the
## CombatLog/Minimap widgets already exist.
func _install_combat_feedback_bridge() -> void:
	var BridgeScript := load("res://ui/hud/combat_feedback_bridge.gd")
	if not BridgeScript:
		return
	var bridge: Node = BridgeScript.new()
	bridge.name = "CombatFeedbackBridge"
	add_child(bridge)
	bridge.bind(self)


func _install_respawn_ui() -> void:
	var RespawnScript := load("res://ui/respawn/respawn_ui_manager.gd")
	if not RespawnScript:
		return
	var respawn_ui: Node = RespawnScript.new()
	respawn_ui.name = "RespawnUIManager"
	add_child(respawn_ui)


func _install_services() -> void:
	var ServicesScript := load("res://ui/hud/hud_services.gd")
	if not ServicesScript:
		return
	var services: Node = ServicesScript.new()
	services.name = "HudServices"
	add_child(services)
	services.bind(self)
	_install_hotkeys()


func _install_hotkeys() -> void:
	var HotkeyScript := load("res://ui/hud/hud_hotkeys.gd")
	if not HotkeyScript:
		return
	var hotkeys: Node = HotkeyScript.new()
	hotkeys.name = "HudHotkeys"
	add_child(hotkeys)
	hotkeys.bind(self)


func _find(node_name: String) -> Node:
	return get_node_or_null(NodePath(node_name))


func _wire_widgets() -> void:
	if _combat_log and _combat_log.has_method("clear"):
		_combat_log.clear()
	if _settings_panel:
		_settings_panel.visible = false
	if _boss_health_bar:
		_boss_health_bar.visible = false
	if _admin_toolbar:
		_admin_toolbar.visible = _is_admin()
	# The scene used to carry a FactionUI and an AchievementUI copy that
	# shadowed the panels MenuManager builds under the same names. Nothing
	# opened them, so they were only ever hidden here; round 93 removed both
	# instances from hud_layer.tscn and the two ext_resource rows with them.
	# MenuManager is now the ONLY owner of those two panels.
	if _world_map and _minimap:
		if _minimap.has_signal("map_button_pressed") \
				and not _minimap.map_button_pressed.is_connected(_toggle_world_map):
			_minimap.map_button_pressed.connect(_toggle_world_map)

	# Connect to _perm_svc() for admin/debug visibility updates
	if _perm_svc() and not _perm_svc().admin_action.is_connected(_on_admin_action):
		_perm_svc().admin_action.connect(_on_admin_action)

func _on_admin_action(entry) -> void:
	# Update admin/debug visibility in main menu bar when permissions change
	if _main_menu_bar and _main_menu_bar.has_method("update_admin_debug_visibility"):
		var is_admin_or_mod := _is_moderator_or_admin()
		var is_dev_mode: bool = _is_admin() or _gcfg() != null
		_main_menu_bar.update_admin_debug_visibility(is_admin_or_mod, is_dev_mode)

func _is_moderator_or_admin() -> bool:
	if not _perm_svc():
		return false
	var player_id: String = "local"
	if _pm() and "character_name" in _pm():
		player_id = _pm().character_name
	if _gm() and _gm().selected_character_data:
		player_id = _gm().selected_character_data.id
	return _perm_svc().has_permission(player_id, _perm_svc().Level.MOD)


func _bind_to_world() -> void:
	if _gm():
		if not _gm().game_state_changed.is_connected(_on_state_changed):
			_gm().game_state_changed.connect(_on_state_changed)
		visible = _gm().is_gameplay_active()
		_push_character_to_widgets()


func _push_character_to_widgets() -> void:
	var data: Resource = _gm().selected_character_data
	if not (data is CharacterData):
		return
	if _action_bar and _action_bar.has_method("set_player_name"):
		_action_bar.set_player_name(data.display_name)


func _on_state_changed(_state: int) -> void:
	var gm_h := _gm()
	if gm_h == null:
		return
	var st: int = gm_h.get_state()
	visible = st == gm_h.GameState.PLAYING or st == gm_h.GameState.PAUSED


func _setup_main_menu_bar() -> void:
	if _main_menu_bar and _main_menu_bar.has_method("bind"):
		_main_menu_bar.bind(self, _menu_manager)

	# Update character info when available
	if _gm() and _gm().selected_character_data:
		_push_character_to_main_menu()


func _push_character_to_main_menu() -> void:
	if not _main_menu_bar or not _main_menu_bar.has_method("update_character_info"):
		return
	var data: Resource = _gm().selected_character_data
	if not (data is CharacterData):
		return

	# Class badge: the class's OWN icon, resolved from its record. The raw
	# icon_path used to be pasted into a Label and rendered as literal text
	# ("res://ui/icons...") on the web build (feedback #4), and the fallback
	# was the keycap "[C]", which read as "press C". The bar loads the image
	# and shows no badge when a class has none.
	var class_icon := ""
	var class_display := ""
	if DataService != null and str(data.class_id) != "":
		var cls = DataService.get_character_class(str(data.class_id))
		if cls != null:
			class_icon = str(cls.icon_path)
			class_display = str(cls.display_name)

	# A LEVEL IS A LIVE FACT, NOT A SAVED ONE. The card was pushed once from the
	# character RECORD, so a body that gained a level (through play, or through
	# the agent door's `level_to` seam) left the card reading "Level 1" beside a
	# self frame reading "Lv 10". Read the live body's level and follow it.
	var live: Node = _live_hero()
	var level: int = int(data.level)
	if live != null and ("level" in live):
		level = int(live.level)
		if live.has_signal("leveled_up") and not live.leveled_up.is_connected(_on_live_hero_leveled):
			live.leveled_up.connect(_on_live_hero_leveled)
	_main_menu_bar.update_character_info(data.display_name, level, class_icon, class_display)


## The body the local seat drives, when the world scene has one.
func _live_hero() -> Node:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return null
	var body = tree.current_scene.get("player")
	return body if body is Node and is_instance_valid(body) else null


func _on_live_hero_leveled(_new_level: int) -> void:
	_push_character_to_main_menu()


func _toggle_world_map() -> void:
	if instance and instance.has_node("WorldMap"):
		var world_map: Node = instance.get_node("WorldMap")
		if world_map and world_map.has_method("toggle"):
			world_map.toggle()


func _is_admin() -> bool:
	if not _perm_svc():
		return false
	# In single-player / dev mode the local player IS the admin.
	var player_id: String = "local"
	if _pm() and "character_name" in _pm():
		player_id = _pm().character_name
	return _perm_svc().has_permission(player_id, _gcfg().Security.ADMIN_LEVEL) if _gcfg() else false


func open_settings() -> void:
	# THE ONE FUNNEL LAW: settings registers with MenuManager's panel
	# registry (back-stack law), so open/close go through open_menu/
	# close_menu -- the registry, the touch-HUD yield, the Back button,
	# and ESC-while-settings-open all stay coherent. Direct fallback
	# kept for the bare position (no MenuManager instance yet).
	var mm = get_node_or_null("/root/MenuManager")
	if mm == null:
		var MenuManagerScript = load("res://ui/components/menu_manager.gd")
		mm = MenuManagerScript.instance if MenuManagerScript != null else null
	if mm != null and mm.has_method("open_menu") and mm.get_panel_node("settings") != null:
		mm.open_menu("settings")
		return
	var panel := _resolve_settings_panel()
	if panel != null:
		# Prefer the UIPanel lifecycle (keeps _is_open in sync so the
		# hotkey toggle and the header X stay coherent) and fall back to
		# a bare visibility flip for non-UIPanel shapes.
		if panel.has_method("open"):
			panel.open("")
		else:
			panel.visible = true


func close_settings() -> void:
	var mm = get_node_or_null("/root/MenuManager")
	if mm == null:
		var MenuManagerScript = load("res://ui/components/menu_manager.gd")
		mm = MenuManagerScript.instance if MenuManagerScript != null else null
	if mm != null and mm.has_method("close_menu") and mm.get_panel_node("settings") != null:
		mm.close_menu("settings")
		return
	var panel := _resolve_settings_panel()
	if panel != null:
		if panel.has_method("close"):
			panel.close()
		else:
			panel.visible = false


## The settings panel re-parents into MenuManager's layer at ready
## (z-stack law: it must render above the touch HUD + menu widgets).
## Resolve by node NAME wherever it now lives: direct HUD child first,
## then through MenuManager's static instance (the post-adoption home).
func _resolve_settings_panel() -> Node:
	if instance == null:
		return null
	if instance.has_node("SettingsPanel"):
		return instance.get_node("SettingsPanel")
	var MenuManagerScript = load("res://ui/components/menu_manager.gd")
	if MenuManagerScript != null and MenuManagerScript.instance != null:
		var found = MenuManagerScript.instance.get_node_or_null("SettingsPanel")
		if found != null:
			return found
	return null


## The faction and achievement panels have ONE owner: MenuManager registers
## them (`get_panel_node("faction")`, z 500, the back-stack row, the touch-HUD
## yield). The HUD layer also carries scene copies under the same names, which
## no path opens -- so these two verbs used to call `open()` on a duplicate and
## the player saw nothing. Ask the registry; fall back to the copy only when no
## MenuManager exists (a bare HUD in a test).
func show_faction_ui() -> void:
	_open_registered_panel("faction")


func show_achievement_ui() -> void:
	_open_registered_panel("achievement")


func _open_registered_panel(panel_id: String) -> void:
	var mm: Node = _menu_manager
	if mm == null or not is_instance_valid(mm):
		var tree := Engine.get_main_loop() as SceneTree
		mm = tree.root.get_node_or_null(NodePath("MenuManager")) if tree and tree.root else null
	if mm != null and mm.has_method("open_menu") and mm.has_method("get_panel_node") \
			and mm.get_panel_node(panel_id) != null:
		mm.open_menu(panel_id)
		return
	# No scene copy exists for these two any more (round 93): MenuManager owns
	# the only FactionUI/AchievementUI, so a HUD with no registry has nothing to
	# open and must SAY so. The old scene-copy fallback is gone with the nodes.
	var log := _glog()
	if log != null and log.has_method("warn"):
		log.warn("HudLayer", "No panel registry for '%s' -- MenuManager is absent." % panel_id)

