## probe_hud_pixels - the PIXELS receipt: real rendered frames of the HUD, the
## Settings panel, and the colour-blind filter, saved as PNGs under /tmp/px.
##
## Why this exists: every other receipt in this repo is headless, so nothing in
## it has ever been SEEN. Headless has no rendering driver; a probe that claims
## a frame must run under a real (or virtual) X display:
##
##   xvfb-run -a -s "-screen 0 1280x720x24 +extension GLX +render" \
##     godot --path game --script res://tests/probe_hud_pixels.gd \
##     --rendering-driver opengl3 --resolution 1280x720
##
## On a host with no GL at all (this sandbox), stage Mesa into a prefix first;
## see the run recipe in the report. llvmpipe is a software rasterizer, so this
## is slow but real: the same shaders, the same theme, the same scene.
##
## Every frame is checked for having drawn (ink coverage + distinct colours), so
## a black rectangle cannot pass as a screenshot. The colour-blind legs compare
## actual pixel buffers: ON must differ from OFF, and restoring OFF must return
## the control frame byte-for-byte.
extends SceneTree

const OUT_DIR := "/tmp/px"
const BAND_COUNT := 3

var _checks := 0
var _fails := 0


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


## Ink coverage: the fraction of sampled pixels that are not near-black, plus
## how many distinct colours the frame contains. A frame that failed to draw is
## uniform (one colour); a frame that drew UI has many.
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
			var key := "%d,%d,%d" % [int(c.r * 255), int(c.g * 255), int(c.b * 255)]
			if not seen.has(key):
				seen[key] = true
			if c.a > 0.01 and (c.r + c.g + c.b) > 0.06:
				inked += 1
			x += step
		y += step
	return {
		"w": w, "h": h,
		"colours": seen.size(),
		"ink": float(inked) / float(maxi(1, total)),
	}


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
		_checks += 1
		return null
	var path := "%s/%s.png" % [OUT_DIR, name]
	var err := img.save_png(path)
	if err != OK:
		print("  FAIL could not save %s (err=%d)" % [path, err])
		_fails += 1
		_checks += 1
		return img
	var st := _frame_stats(img)
	print("  wrote %s  (%dx%d, ink=%.2f, colours=%d)" % [
		path, st["w"], st["h"], st["ink"], st["colours"]])
	return img


func _same(a: Image, b: Image) -> bool:
	if a == null or b == null:
		return false
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return false
	return a.get_data() == b.get_data()


func _diff_ratio(a: Image, b: Image) -> float:
	if a == null or b == null:
		return 0.0
	var w := mini(a.get_width(), b.get_width())
	var h := mini(a.get_height(), b.get_height())
	var step := maxi(1, int(minf(float(w), float(h)) / 120.0))
	var total := 0
	var diff := 0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.02:
				diff += 1
			total += 1
			x += step
		y += step
	return float(diff) / float(maxi(1, total))


## A known frame: three colour bands, so "did anything draw" is checkable and the
## colour-blind matrices have saturated greens/reds to act on.
func _build_bands() -> Control:
	var canvas := Control.new()
	canvas.name = "ProbeBands"
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bands := [
		Color(0.85, 0.15, 0.15),
		Color(0.15, 0.75, 0.25),
		Color(0.20, 0.30, 0.85),
	]
	for i in range(bands.size()):
		var r := ColorRect.new()
		r.name = "Band%d" % i
		r.color = bands[i]
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.anchor_left = float(i) / float(BAND_COUNT)
		r.anchor_right = float(i + 1) / float(BAND_COUNT)
		r.anchor_top = 0.0
		r.anchor_bottom = 1.0
		canvas.add_child(r)
	root.add_child(canvas)
	return canvas


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var vp := root.get_viewport()
	print("probe_hud_pixels: viewport %s renderer=%s" % [
		str(vp.get_visible_rect().size),
		RenderingServer.get_video_adapter_name()])
	if RenderingServer.get_video_adapter_name().to_lower().contains("dummy"):
		print("  FAIL the dummy renderer is active: run under xvfb, not --headless")
		_fails += 1
		_checks += 1

	var ok := true

	# The theme is part of the picture. Without this the panel and the HUD
	# render in Godot's STOCK theme, which is how a previous round "found" a
	# bare-dot CheckButton: the probe was photographing a theme the game never
	# uses. Any receipt that claims to show the UI must show it themed.
	var UITheme = load("res://core/ui/ui_theme.gd")
	var themed = UITheme.apply_root(root) if UITheme != null else null
	ok = _check("0.1 the real UI theme is applied to the probe window",
		UITheme != null and root.theme != null,
		"theme=%s" % str(root.theme)) and ok
	if themed != null:
		await _wait_frames(2)

	# --- 1. CONTROL FRAME ---------------------------------------------------
	var bands := _build_bands()
	await _wait_frames(4)
	var control := _shot("01_bands_control")
	var st_c := _frame_stats(control)
	ok = _check("1.1 the viewport produced an image", control != null and not control.is_empty(),
		"%dx%d" % [st_c.get("w", 0), st_c.get("h", 0)]) and ok
	ok = _check("1.2 the control frame is not blank (ink >= 0.5)",
		float(st_c.get("ink", 0.0)) >= 0.5,
		"ink=%.3f colours=%d" % [st_c.get("ink", 0.0), st_c.get("colours", 0)]) and ok

	# --- 2. COLOUR-BLIND PASS: off -> on -> off -----------------------------
	# The real filter, mounted exactly the way the a11y service mounts it: one
	# CanvasLayer at LAYER_INDEX over the frame, no BackBufferCopy of its own.
	var CbScript = load("res://core/ui/colorblind_filter.gd")
	ok = _check("2.1 core/ui/colorblind_filter.gd loads", CbScript != null) and ok
	var cb = null
	if CbScript != null:
		cb = CbScript.new()
		root.add_child(cb)
		await process_frame
		var installed: bool = cb.install(0)
		ok = _check("2.2 install(deuteranopia) is accepted", installed,
			"refusal='%s'" % str(cb.last_refusal())) and ok
		await _wait_frames(4)
		var cb_on := _shot("02_colourblind_deuteranopia")
		var d := _diff_ratio(control, cb_on)
		ok = _check("2.3 the ON frame differs from the control frame", d > 0.001,
			"changed=%.1f%% of sampled pixels" % (d * 100.0)) and ok
		ok = _check("2.4 the ON frame is not a black screen (ink >= 0.2)",
			float(_frame_stats(cb_on).get("ink", 0.0)) >= 0.2,
			"ink=%.3f" % _frame_stats(cb_on).get("ink", 0.0)) and ok
		cb.uninstall()
		await _wait_frames(4)
		var restored := _shot("03_bands_restored")
		ok = _check("2.5 switching OFF returns the control frame exactly",
			_same(control, restored),
			"changed=%.2f%%" % (_diff_ratio(control, restored) * 100.0)) and ok
		cb.queue_free()
		bands.queue_free()
		await _wait_frames(2)

	# --- 3. THE SETTINGS PANEL, PER CATEGORY --------------------------------
	var PanelScript = load("res://ui/components/settings_panel.gd")
	ok = _check("3.1 ui/components/settings_panel.gd loads", PanelScript != null) and ok
	if PanelScript != null:
		var panel = PanelScript.new()
		panel.name = "SettingsPanel"
		root.add_child(panel)
		# A Control parented to the Window has no size unless something gives
		# it one (in game MenuManager does); give it the screen like a player's.
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		await _wait_frames(6)
		if panel.has_method("open"):
			panel.open("")
		await _wait_frames(4)
		# The panel reports size (0,0) while parented to a bare Window: no
		# container lays it out here (MenuManager does in game). What is
		# checkable is that it is VISIBLE and its authored UI has real rects.
		var tab_btn: Control = null
		for b in panel.find_children("*", "Button", true, false):
			if b is Control and (b as Control).size.x > 10.0:
				tab_btn = b
				break
		ok = _check("3.2 the panel is visible when opened, with laid-out controls",
			panel.visible and tab_btn != null,
			"visible=%s first-button=%s" % [str(panel.visible),
				str(tab_btn.size) if tab_btn != null else "none"]) and ok

		var cats := [
			[0, "graphics"], [2, "controls"], [4, "accessibility"],
		]
		var first_shot: Image = null
		var shots: Dictionary = {}
		for entry in cats:
			if panel.has_method("_on_category_clicked"):
				panel._on_category_clicked(int(entry[0]))
			await _wait_frames(4)
			var name: String = "04_settings_%s" % String(entry[1])
			var img := _shot(name)
			shots[String(entry[1])] = img
			var st := _frame_stats(img)
			ok = _check("3.%s the %s tab drew a UI frame (ink >= 0.05, colours >= 8)" % [
				String(entry[1]), String(entry[1])],
				float(st.get("ink", 0.0)) >= 0.05 and int(st.get("colours", 0)) >= 8,
				"ink=%.3f colours=%d" % [st.get("ink", 0.0), st.get("colours", 0)]) and ok
			if first_shot == null:
				first_shot = img
		ok = _check("3.5 switching category changes the pixels (Graphics != Controls)",
			not _same(shots.get("graphics"), shots.get("controls")),
			"changed=%.1f%%" % (_diff_ratio(shots.get("graphics"), shots.get("controls")) * 100.0)) and ok
		panel.queue_free()
		await _wait_frames(2)

	# --- 4. THE IN-GAME HUD -------------------------------------------------
	var packed: PackedScene = load("res://ui/hud/hud_layer.tscn")
	ok = _check("4.1 ui/hud/hud_layer.tscn loads", packed != null) and ok
	if packed != null:
		# The HUD is a GAMEPLAY surface: hud_layer.gd hides itself unless
		# GameManager says PLAYING (see _bind_to_world). A probe that skipped
		# that would photograph an empty CanvasLayer and call it the HUD.
		var gm := root.get_node_or_null("GameManager")
		if gm != null and gm.has_method("change_state") and "GameState" in gm:
			gm.change_state(gm.GameState.PLAYING)
		var hud = packed.instantiate()
		hud.name = "HudLayer"
		root.add_child(hud)
		await _wait_frames(10)
		if hud is CanvasLayer and not (hud as CanvasLayer).visible:
			print("  note: the HUD hid itself (no PLAYING state) -- forcing it visible")
			(hud as CanvasLayer).visible = true
		var widgets := ["MenuManager", "ActionBar", "Minimap", "CombatLog", "TargetFrame"]
		var present: Array = []
		for w in widgets:
			if hud.find_child(w, true, false) != null:
				present.append(w)
		ok = _check("4.2 the HUD builds its widgets", present.size() >= 3,
			"found: %s" % ", ".join(present)) and ok

		# The chat dock is not in hud_layer.tscn; ChatUI is mounted by the world.
		# Mount the real widget the way the world does so the dock has pixels.
		var chat = hud.find_child("ChatUI", true, false)
		if chat == null:
			var ChatScript = load("res://ui/components/chat_ui.gd")
			if ChatScript != null:
				chat = ChatScript.new()
				chat.name = "ChatUI"
				hud.add_child(chat)
		# The radar bakes terrain asynchronously. Capturing while it is busy
		# photographs a half-painted disc (it read as a white dome with a black
		# lower half); wait for the bake, bounded so a stuck bake fails loudly.
		var mm = hud.find_child("Minimap", true, false)
		var bake_frames := 0
		while mm != null and bool(mm.get("_bake_busy")) == true and bake_frames < 240:
			await process_frame
			bake_frames += 1
		ok = _check("4.5 the radar finished its terrain bake before the capture",
			mm == null or bool(mm.get("_bake_busy")) == false,
			"%d frames, busy=%s" % [bake_frames,
				str(mm.get("_bake_busy")) if mm != null else "no minimap"]) and ok
		await _wait_frames(6)
		var hud_img := _shot("05_hud")
		var st_h := _frame_stats(hud_img)
		ok = _check("4.3 the HUD frame drew (ink >= 0.05, colours >= 8)",
			float(st_h.get("ink", 0.0)) >= 0.05 and int(st_h.get("colours", 0)) >= 8,
			"ink=%.3f colours=%d" % [st_h.get("ink", 0.0), st_h.get("colours", 0)]) and ok
		var dock = hud.find_child("ChatDock", true, false)
		ok = _check("4.4 the chat dock exists in the mounted HUD", dock != null) and ok
		if dock != null and dock is Control:
			var drect := (dock as Control).get_global_rect()
			print("  chat dock rect: %s visible=%s" % [str(drect), str((dock as Control).visible)])
			# A rect is not ink: the collapsed dock once had a rect and drew
			# NOTHING (its own panel root hid the bar). Sample the rect.
			var dock_ink := 0.0
			if hud_img != null and drect.size.x > 8.0 and drect.size.y > 8.0:
				var drawn := 0
				var seen := 0
				var y0 := int(maxf(drect.position.y, 0.0))
				var y1 := int(minf(drect.end.y, float(hud_img.get_height() - 1)))
				var x0 := int(maxf(drect.position.x, 0.0))
				var x1 := int(minf(drect.end.x, float(hud_img.get_width() - 1)))
				var yy := y0
				while yy <= y1:
					var xx := x0
					while xx <= x1:
						var c := hud_img.get_pixel(xx, yy)
						seen += 1
						if c.a > 0.01 and (c.r + c.g + c.b) > 0.12:
							drawn += 1
						xx += 2
					yy += 2
				dock_ink = float(drawn) / float(maxi(1, seen))
			ok = _check("4.6 the chat dock DREW something (ink in its own rect >= 0.10)",
				dock_ink >= 0.10, "ink=%.3f in %s" % [dock_ink, str(drect)]) and ok

		# Toasts must not sit on top of the HUD's own furniture: the minimap
		# panel and the buff-bar column are the two the stack used to cover.
		var tm = root.get_node_or_null("TooltipManager")
		if tm == null:
			tm = hud.find_child("TooltipManager", true, false)
		if tm != null and tm.has_method("show_toast"):
			for i in range(4):
				tm.show_toast("probe toast %d: a line long enough to fill the column width" % i)
			await _wait_frames(6)
			var toasts: Array = tm.get("_active_toasts") if tm.get("_active_toasts") != null else []
			var furniture: Array = []
			for wname in ["Minimap", "BuffBar"]:
				var node = hud.find_child(wname, true, false)
				if node is Control and (node as Control).is_visible_in_tree():
					furniture.append([wname, (node as Control).get_global_rect()])
			var clashes: Array = []
			for t in toasts:
				if not (t is Control) or not (t as Control).is_visible_in_tree():
					continue
				var tr: Rect2 = (t as Control).get_global_rect()
				for f in furniture:
					if tr.intersects(f[1]):
						clashes.append("%s %s" % [f[0], str(tr.intersection(f[1]).size)])
			ok = _check("4.7 toasts do not cover the minimap or the buff bar",
				clashes.is_empty(),
				"%d toasts, %d furniture, clashes: %s" % [toasts.size(), furniture.size(),
					", ".join(clashes) if not clashes.is_empty() else "none"]) and ok
		hud.queue_free()
		await _wait_frames(2)

	print("probe_hud_pixels: %d checks, %d failed, %s" % [
		_checks, _fails, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)
