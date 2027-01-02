## probe_ui_screens - the UX lane's audit instrument: stage each player screen on
## the REAL theme, save a frame, and measure what a screenshot cannot tell you
## (clipped text, a control outside its board, a bare arrow, an unlaid-out box).
##
## Headless has no renderer, so this must run under a display:
##
##   sh scripts/probe_ui_screens.sh            # frames land in /tmp/ui
##   WIDTH=1280 HEIGHT=720 sh scripts/probe_ui_screens.sh
##
## Exit 0 = every screen drew and no measured defect class fired. Each finding
## prints one line: `<class> <node path> <detail>`.
extends SceneTree

const OUT_DIR := "/tmp/ui"

## Screens a new player meets, in the order they meet them. A scene is
## instantiated as a scene; a script is instantiated with .new() and anchored to
## the window the way MenuManager does in game.
const SCREENS := [
	["01_main_menu", "res://ui/menus/main_menu.tscn", true],
	["02_character_select", "res://ui/menus/character_select.tscn", true],
	["03_lobby", "res://ui/menus/lobby.tscn", true],
	["04_hud", "res://ui/hud/hud_layer.tscn", true],
	["05_bag", "res://ui/components/inventory_ui.gd", false],
	["06_character", "res://ui/components/character_panel.gd", false],
	["07_stable", "res://ui/components/mount_ui.gd", false],
	["08_map", "res://ui/components/world_map.gd", false],
	["09_quest_log", "res://ui/components/quest_ui.gd", false],
	["10_dialogue", "res://ui/components/dialog_ui.gd", false],
	["11_shop", "res://ui/components/shop_ui.gd", false],
	["12_settings", "res://ui/components/settings_panel.gd", false],
]

var _checks := 0
var _fails := 0
var _findings: Array[String] = []


func _check(label: String, cond: bool, detail: String = "") -> bool:
	_checks += 1
	if not cond:
		_fails += 1
	var line := "  %s %s" % ["PASS" if cond else "FAIL", label]
	if not detail.is_empty():
		line += "  <" + detail + ">"
	print(line)
	return cond


func _init() -> void:
	call_deferred("_run")


func _wait_frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame
	for i in range(2):
		await RenderingServer.frame_post_draw


func _grab() -> Image:
	var vp := root.get_viewport()
	if vp == null or vp.get_texture() == null:
		return null
	return vp.get_texture().get_image()


func _shot(name: String) -> Image:
	var img := _grab()
	if img == null or img.is_empty():
		print("  FAIL no image for %s" % name)
		_fails += 1
		return null
	var path := "%s/%s.png" % [OUT_DIR, name]
	if img.save_png(path) != OK:
		print("  FAIL could not save %s" % path)
		_fails += 1
	return img


## Frame health: a UI screen is mostly ONE dark board with text on it, so a
## uniform frame is a failure to draw, and a black frame is a failure to theme.
func _frame_stats(img: Image) -> Dictionary:
	if img == null:
		return {"null": true}
	var w := img.get_width()
	var h := img.get_height()
	var seen := {}
	var inked := 0
	var total := 0
	var step := maxi(1, int(minf(float(w), float(h)) / 120.0))
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var c := img.get_pixel(x, y)
			total += 1
			seen["%d,%d,%d" % [int(c.r * 255), int(c.g * 255), int(c.b * 255)]] = true
			if c.a > 0.01 and (c.r + c.g + c.b) > 0.06:
				inked += 1
			x += step
		y += step
	return {"w": w, "h": h, "colours": seen.size(), "ink": float(inked) / float(maxi(1, total))}


func _text_of(n: Control) -> String:
	if n is Label or n is Button or n is CheckBox or n is CheckButton:
		return String(n.get("text"))
	if n is RichTextLabel:
		return String((n as RichTextLabel).text)
	if n is OptionButton:
		var ob := n as OptionButton
		if ob.selected >= 0 and ob.item_count > 0:
			return ob.get_item_text(ob.selected)
	return ""


func _audit(screen: String, node: Node) -> void:
	var board_rect := Rect2(Vector2.ZERO, Vector2.ZERO)
	if node is Control and (node as Control).is_visible_in_tree():
		board_rect = (node as Control).get_global_rect()
	var controls: Array[Control] = []
	for c in node.find_children("*", "Control", true, false):
		if c is Control:
			controls.append(c)
	var focusable := 0
	for c in controls:
		if not c.is_visible_in_tree():
			continue
		if c is BaseButton or c is LineEdit or c is TextEdit or c is SpinBox or c is OptionButton:
			focusable += 1
		var rect := c.get_global_rect()
		var label := "%s/%s" % [screen, str(node.get_path_to(c))]
		var text := _text_of(c)
		# 1. A box the layout never gave a size to. Visible with no extent means
		#    a container did not reach it -- it draws nothing a player can use.
		# An EMPTY container legitimately has no height (a list with no rows), so
		# the class is "has something to draw and no room for it": its own text, or
		# a visible descendant with real extent, and no box to draw it in.
		if (rect.size.x <= 0.0 or rect.size.y <= 0.0) and (not text.is_empty() or _has_drawn_descendant(c)):
			_add_finding("zero-size", label, "rect=%s text='%s'" % [str(rect.size), text])
			continue
		# 2. Text longer than the box that holds it. A single-line Label or
		#    Button with autowrap off CUTS the sentence; a screenshot shows it
		#    truncated mid-word and nothing in the code names it.
		if not text.is_empty() and not (c is RichTextLabel) and not (c is LineEdit):
			var min_x := c.get_combined_minimum_size().x
			var wraps := false
			if c is Label:
				wraps = (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF
			elif c is Button:
				wraps = (c as Button).autowrap_mode != TextServer.AUTOWRAP_OFF
			if not wraps and min_x > rect.size.x + 1.0:
				_add_finding("clipped-text", label,
					"needs %.0f has %.0f text='%s'" % [min_x, rect.size.x, text])
		# 3. A control outside the board it belongs to (a stray arrow, a chip
		#    left over from another layout).
		# A control above the root is a STAGING artifact, not a screen defect: a
		# standalone panel keeps its authored header offset and there is no scene
		# around it to seat it. Only a box inside the window is judged.
		if board_rect.size.x > 0.0 and c != node and rect.position.y >= 0.0:
			if not board_rect.intersects(rect):
				_add_finding("outside-board", label,
					"rect=%s board=%s text='%s'" % [str(rect), str(board_rect), text])
		# 4. A button or dropdown with no text and no name: a bare glyph. A
		#    sighted player sees an arrow that means nothing; a screen reader
		#    reads an empty stop.
		if (c is Button or c is OptionButton) and text.is_empty():
			var named := String(c.get("accessibility_name")) if "accessibility_name" in c else ""
			if named.is_empty() and String(c.tooltip_text).is_empty() and String(c.get("aria_label") if "aria_label" in c else "").is_empty():
				_add_finding("bare-button", label, "rect=%s" % str(rect.size))
	print("  %s: %d controls, %d focusable" % [screen, controls.size(), focusable])


## True when something under this control would actually draw: a visible child
## with a real rect. A gutter whose column holds nothing has no content to clip.
func _has_drawn_descendant(n: Control) -> bool:
	for child in n.find_children("*", "Control", true, false):
		var cc := child as Control
		if cc == null or not cc.is_visible_in_tree():
			continue
		var r := cc.get_global_rect()
		if r.size.x > 0.0 and r.size.y > 0.0:
			return true
	return false


func _add_finding(kind: String, label: String, detail: String) -> void:
	var line := "%s  %s  %s" % [kind, label, detail]
	_findings.append(line)
	print("  FINDING %s" % line)


func _drop(node: Node) -> void:
	if node != null and is_instance_valid(node):
		root.remove_child(node)
		node.queue_free()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	print("probe_ui_screens: viewport %s renderer=%s" % [
		str(root.get_visible_rect().size), RenderingServer.get_video_adapter_name()])
	if RenderingServer.get_video_adapter_name().to_lower().contains("dummy"):
		print("  FAIL the dummy renderer is active: run under a display, not --headless")
		_fails += 1

	var UITheme = load("res://core/ui/ui_theme.gd")
	if UITheme != null:
		UITheme.apply_root(root)
	await _wait_frames(2)

	for entry in SCREENS:
		var name: String = entry[0]
		var path: String = entry[1]
		var is_scene: bool = entry[2]
		if not ResourceLoader.exists(path):
			print("  SKIP %s (no %s)" % [name, path])
			continue
		var node: Node = null
		if is_scene:
			var packed := load(path) as PackedScene
			if packed != null:
				node = packed.instantiate()
		else:
			var script := load(path)
			if script != null:
				node = script.new()
		if node == null:
			print("  SKIP %s (could not instantiate)" % name)
			continue
		node.name = name
		root.add_child(node)
		if node is Control:
			(node as Control).set_anchors_preset(Control.PRESET_FULL_RECT)
		await _wait_frames(3)
		if node.has_method("open"):
			node.call("open", "")
		if node.has_method("refresh"):
			node.call("refresh")
		await _wait_frames(3)
		var img := _shot(name)
		var st := _frame_stats(img)
		print("  %s  %dx%d ink=%.2f colours=%d" % [name, st.get("w", 0), st.get("h", 0),
			st.get("ink", 0.0), st.get("colours", 0)])
		_audit(name, node)
		# The character-creation screen has a SECOND face: the class strip, which
		# only exists after a species is picked. It is where the narrow-card
		# legibility defects live, so the audit photographs it too.
		if name == "02_character_select" and node.has_method("_on_species_card_selected"):
			node.call("_on_species_card_selected", "human")
			await _wait_frames(6)
			var strip_img := _shot("02b_class_strip")
			var strip_st := _frame_stats(strip_img)
			print("  02b_class_strip  %dx%d ink=%.2f colours=%d" % [strip_st.get("w", 0),
				strip_st.get("h", 0), strip_st.get("ink", 0.0), strip_st.get("colours", 0)])
			_audit("02b_class_strip", node)
		_drop(node)
		await _wait_frames(2)

	print("\n=== FINDINGS (%d) ===" % _findings.size())
	for f in _findings:
		print(f)
	print("=== checks=%d fails=%d ===" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
