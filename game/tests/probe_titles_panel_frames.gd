## probe_titles_panel_frames.gd -- rendered look receipt for the title icons
## (T105 added them to the Titles pane and the Equip dialog; T106 adds the
## Equip dialog action icons and takes the first real screenshot of the pane).
##
## The T105 title icon checks read node state headless. This probe mounts the
## REAL Titles pane on the window theme over a dark backdrop at 1280 x 720 and
## saves two frames a player would see:
##   titles_pane          the pane with five unlocked titles, a worn prefix
##                        and a worn suffix: the 32 px row icons and the 24 px
##                        slot icons
##   titles_equip_dialog  the Equip dialog for Explorer: the 32 px
##                        EquipTitleIcon and the 24 px action button icons
## Each frame is an A/B pair: the icon nodes are hidden (or cleared) for the
## first capture and shown for the second, so the ink delta proves the icons
## really draw. Needs a real renderer (Mesa lavapipe under Xvfb); --headless
## draws nothing, so this file is a receipt, not a build gate. Pinned in
## [untriaged].
##
## Run:
##   SYN_TITLES_FRAME_DIR=/tmp/titles_frames \
##   godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_titles_panel_frames.gd
extends SceneTree

const PANEL_PATH := "res://ui/components/title_ui.gd"
const IconResolver := preload("res://core/utils/icon_resolver.gd")
const PID := "tframe_a"
const UNLOCK := ["explorer", "first_blood", "collector", "guild_founder", "slayer"]
const PREFIX_ID := "explorer"
const SUFFIX_ID := "first_blood"
const STRIDE := 2
const INK_THRESHOLD := 0.05

var _out_dir := ""
var _pass := 0
var _fail := 0
var _svc: Node = null
var _layer: CanvasLayer = null
var _pane: Control = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _collect_icons(n: Node, out: Array) -> void:
	if n == null:
		return
	if n is TextureRect and (n.name == "TitleIcon" or n.name == "PrefixIcon" or n.name == "SuffixIcon"):
		out.append(n)
	for c in n.get_children():
		_collect_icons(c, out)


## Fraction of sampled pixels that changed between the hidden baseline and the
## shown frame.
func _ink_delta(a: Image, b: Image) -> float:
	var w: int = mini(a.get_width(), b.get_width())
	var h: int = mini(a.get_height(), b.get_height())
	var changed: int = 0
	var total: int = 0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			if d > INK_THRESHOLD:
				changed += 1
			total += 1
			x += STRIDE
		y += STRIDE
	return float(changed) / float(maxi(total, 1))


func _run() -> void:
	_out_dir = OS.get_environment("SYN_TITLES_FRAME_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/titles_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	await process_frame
	_svc = root.get_node_or_null("TitleService")
	_assert(_svc != null, "TitleService autoload is present")
	if _svc == null:
		_finish()
		return
	var script: Script = load(PANEL_PATH)
	_assert(script != null, "the Titles pane script loads")
	if script == null:
		_finish()
		return
	_cleanup_player()
	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame

	# Backdrop: the dark window colour the pane sits on, so the frame is not
	# painted over a blank clear colour.
	var backdrop_layer := CanvasLayer.new()
	backdrop_layer.name = "TitlesBackdrop"
	backdrop_layer.layer = -5
	root.add_child(backdrop_layer)
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.09, 0.11, 0.15)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop_layer.add_child(backdrop)
	await process_frame

	_layer = CanvasLayer.new()
	_layer.name = "TitlesFrameLayer"
	root.add_child(_layer)
	await process_frame

	for tid in UNLOCK:
		var ok: bool = bool(_svc.call("unlock", PID, tid))
		_assert(ok, "unlock %s for the frame player" % tid)
	var eq_p: bool = bool(_svc.equip(PID, PREFIX_ID, "prefix"))
	var eq_s: bool = bool(_svc.equip(PID, SUFFIX_ID, "suffix"))
	_assert(eq_p and eq_s, "equip a prefix (%s) and a suffix (%s)" % [PREFIX_ID, SUFFIX_ID])

	_pane = script.new()
	_pane.name = "TitlePanelFrame"
	_layer.add_child(_pane)
	await process_frame
	_pane.open(PID)
	await _frames(6)

	await _shoot_pane()
	await _shoot_equip_dialog()

	_cleanup_player()
	if _pane != null and is_instance_valid(_pane):
		_pane.queue_free()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	if backdrop_layer != null and is_instance_valid(backdrop_layer):
		backdrop_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await _frames(2)
	_finish()


func _shoot_pane() -> void:
	var icons: Array = []
	_collect_icons(_pane, icons)
	var row_icons: Array = []
	var slot_icons: Array = []
	for n in icons:
		var tr := n as TextureRect
		if not tr.visible or tr.texture == null:
			continue
		if str(tr.name) == "TitleIcon":
			row_icons.append(tr)
		else:
			slot_icons.append(tr)
	_assert(row_icons.size() == UNLOCK.size(),
		"titles_pane: one visible TitleIcon per unlocked title (%d of %d)" % [row_icons.size(), UNLOCK.size()])
	var p_tex: Texture2D = IconResolver.try_icon("res://icons/titles/%s.png" % PREFIX_ID)
	var s_tex: Texture2D = IconResolver.try_icon("res://icons/titles/%s.png" % SUFFIX_ID)
	var p_icon: TextureRect = _pane.find_child("PrefixIcon", true, false) as TextureRect
	var s_icon: TextureRect = _pane.find_child("SuffixIcon", true, false) as TextureRect
	_assert(p_icon != null and p_icon.visible and p_tex != null and p_icon.texture == p_tex
			and p_icon.custom_minimum_size == Vector2(24, 24),
		"titles_pane: PrefixIcon shows the worn Explorer icon at 24 px")
	_assert(s_icon != null and s_icon.visible and s_tex != null and s_icon.texture == s_tex
			and s_icon.custom_minimum_size == Vector2(24, 24),
		"titles_pane: SuffixIcon shows the worn Bloodletter icon at 24 px")

	# Every row must clear the scrollbar lane: the vertical bar is drawn at the
	# scroll body's right edge, so an Equip button that reaches it has its right
	# end clipped under the bar (the T106 gutter fix).
	var scroll: Control = _pane.find_child("TitlesScroll", true, false) as Control
	var list_right: float = scroll.get_global_rect().end.x if scroll != null else -1.0
	var bar: VScrollBar = scroll.get_v_scroll_bar() if scroll != null else null
	var bar_left: float = bar.get_global_rect().position.x if bar != null and bar.visible else list_right
	var worst_right := -1.0
	var worst_name := ""
	var all_rows_fit := true
	for child in _pane.find_children("TitleRow_*", "HBoxContainer", true, false):
		var row := child as Control
		for b in row.find_children("Equip_*", "Button", true, false):
			var btn := b as Button
			var right: float = btn.get_global_rect().end.x
			if right > worst_right:
				worst_right = right
				worst_name = btn.name
			if right > bar_left + 0.5:
				all_rows_fit = false
	print("    rows: bar lane starts %.1f, list right edge %.1f, furthest Equip button right edge %.1f (%s), scroll w=%.1f" % [
		bar_left, list_right, worst_right, worst_name, scroll.size.x if scroll != null else -1.0])
	_assert(scroll != null and all_rows_fit and worst_right > 0.0,
		"titles_pane: every row's Equip button clears the scrollbar lane")

	# A/B: hide every row and slot icon, capture the baseline, show, capture.
	for n in icons:
		(n as TextureRect).visible = false
	await _frames(2)
	var before: Image = await _grab()
	for n in icons:
		(n as TextureRect).visible = true
	await _frames(1)
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= 0.002, "titles_pane: the title icons draw real ink (%.2f%% of sampled pixels changed)" % (pct * 100.0))
	var path: String = _out_dir.path_join("titles_pane.png")
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    titles_pane: %.2f%% changed" % (pct * 100.0))


func _find_modal() -> Control:
	for child in _layer.get_children():
		if child is Control and child.has_method("close_modal"):
			return child as Control
	return null


func _shoot_equip_dialog() -> void:
	var equip_btn: Button = _pane.find_child("Equip_%s" % PREFIX_ID, true, false) as Button
	_assert(equip_btn != null, "equip dialog: the Explorer Equip button exists")
	if equip_btn == null:
		return
	equip_btn.pressed.emit()
	await _frames(4)
	var modal: Control = _find_modal()
	_assert(modal != null, "equip dialog: pressing Equip opens the modal")
	if modal == null:
		return
	var head_icon: TextureRect = modal.find_child("EquipTitleIcon", true, false) as TextureRect
	var p_action: Button = modal.find_child("EquipPrefixAction", true, false) as Button
	var s_action: Button = modal.find_child("EquipSuffixAction", true, false) as Button
	_assert(head_icon != null and head_icon.visible and head_icon.texture != null
			and head_icon.custom_minimum_size == Vector2(32, 32),
		"equip dialog: EquipTitleIcon is visible at 32 px with the painted icon")
	_assert(p_action != null and p_action.icon != null and s_action != null and s_action.icon != null
			and p_action.get_theme_constant("icon_max_width") == 24
			and s_action.get_theme_constant("icon_max_width") == 24,
		"equip dialog: both action buttons carry the icon capped at 24 px")

	# A/B: clear the action icons and hide the head icon, capture; restore, capture.
	var p_tex: Texture2D = p_action.icon if p_action != null else null
	var s_tex: Texture2D = s_action.icon if s_action != null else null
	if p_action != null:
		p_action.icon = null
	if s_action != null:
		s_action.icon = null
	if head_icon != null:
		head_icon.visible = false
	await _frames(2)
	var before: Image = await _grab()
	if p_action != null:
		p_action.icon = p_tex
	if s_action != null:
		s_action.icon = s_tex
	if head_icon != null:
		head_icon.visible = true
	await _frames(1)
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= 0.001, "equip dialog: the dialog icons draw real ink (%.2f%% of sampled pixels changed)" % (pct * 100.0))
	var path: String = _out_dir.path_join("titles_equip_dialog.png")
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    titles_equip_dialog: %.2f%% changed" % (pct * 100.0))
	modal.close_modal()
	await _frames(2)


func _cleanup_player() -> void:
	if _svc == null:
		return
	var titles: Dictionary = _svc.get("_player_titles")
	titles.erase(PID)
	_svc.call("_persist_player_titles", PID)


func _finish() -> void:
	print("TitlesPanelFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
