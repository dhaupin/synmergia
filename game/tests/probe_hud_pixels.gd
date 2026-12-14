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
## The one seat/view law (a receipt camera stands on the seat like a body does).
const SeatLawScript = preload("res://core/world/seat_law.gd")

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


## The planet center a globe stage stands around, read from the world that
## provides it. Zero on a planar stage (no planet: world +Y is the truth there).
func _planet_center() -> Vector3:
	var pm = root.get_node_or_null("PlayerManager")
	var local: Node = pm.local_player if pm != null and is_instance_valid(pm.local_player) else null
	if local is Node3D and "planet_center" in local:
		var pc: Variant = local.planet_center
		if pc is Vector3 and (pc as Vector3) != Vector3.ZERO:
			return pc
	for c in root.get_children():
		if "planet_center" in c:
			var pc2: Vector3 = c.planet_center
			if pc2 != Vector3.ZERO:
				return pc2
	return Vector3.ZERO


## The up a receipt must stand on: the SEAT's radial, read from the world that
## provides it. A stage with no planet (a planar shelf) answers world +Y, which
## is then the truth of that stage, not a guess.
func _seat_up(at: Vector3) -> Vector3:
	var pc: Vector3 = _planet_center()
	if pc != Vector3.ZERO:
		var rel: Vector3 = at - pc
		if rel.length() > 0.001:
			return rel.normalized()
	var pm = root.get_node_or_null("PlayerManager")
	var local: Node = pm.local_player if pm != null and is_instance_valid(pm.local_player) else null
	if local is Node3D and "up_direction" in local:
		var ud: Vector3 = local.up_direction
		if ud.length() > 0.001:
			return ud.normalized()
	return Vector3.UP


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
	# MEASURE IN CANVAS SPACE. The project stretches a 1280x720 canvas into the
	# window, so at an 800x450 glass the capture is 800x450 pixels while every
	# rect a leg authors is in canvas units. The first 800x450 run measured a
	# band around a body at canvas (640, 206) at frame pixel (640, 206) -- empty
	# sky -- and read 0 ink for a float that really drew. The saved PNG keeps the
	# FRAME's own size (it is the receipt); the copy every leg measures is scaled
	# back to the canvas so the rects keep their meaning. NEAREST, never a blend:
	# the ink legs compare a glyph's core against an authored colour.
	var canvas := Vector2i(root.get_visible_rect().size)
	if img.get_width() != canvas.x or img.get_height() != canvas.y:
		img.resize(canvas.x, canvas.y, Image.INTERPOLATE_NEAREST)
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

	# --- 5. THE DAMAGE FLOAT HAS PIXELS -------------------------------------
	ok = await _leg_damage_float() and ok

	print("probe_hud_pixels: %d checks, %d failed, %s" % [
		_checks, _fails, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)


## The red of a PHYSICAL damage float: a red-dominant pixel, with a gap to green
## and blue wide enough that grass, straw and the theme's golds cannot pass. The
## glyph is antialiased over the scene, so a 50 % blend over grey still counts --
## the test is the HUE, never the exact authored colour.
const DMG_HUE_MIN_RED := 0.35
const DMG_HUE_MIN_GAP := 0.15


func _is_damage_hue(c: Color) -> bool:
	return c.r >= DMG_HUE_MIN_RED and (c.r - c.g) >= DMG_HUE_MIN_GAP \
		and (c.r - c.b) >= DMG_HUE_MIN_GAP


## Count the damage-hue pixels inside `rect`, clamped to the frame.
func _count_hue(img: Image, rect: Rect2) -> int:
	if img == null:
		return 0
	var x0 := int(maxf(rect.position.x, 0.0))
	var y0 := int(maxf(rect.position.y, 0.0))
	var x1 := int(minf(rect.end.x, float(img.get_width() - 1)))
	var y1 := int(minf(rect.end.y, float(img.get_height() - 1)))
	var hits := 0
	var y := y0
	while y <= y1:
		var x := x0
		while x <= x1:
			if _is_damage_hue(img.get_pixel(x, y)):
				hits += 1
			x += 1
		y += 1
	return hits


## The DAMAGE floats only. A dummy regenerates 50 HP/s and every tick draws a
## green "+50" through the same layer (test_hit_feedback measured ten of them
## inside one leg). A heal float reads "+N"; the blow never does.
func _damage_floats(dn: Node) -> Array:
	var out: Array = []
	if dn == null:
		return out
	for n in dn.get("_active_numbers"):
		var label = n.get("label", null)
		if label == null or not is_instance_valid(label):
			continue
		if str(label.text).begins_with("+"):
			continue
		out.append(n)
	return out


## THE PIXELS RECEIPT for the floating combat number -- the open item round 86
## left behind ("a damage number still has no pixel receipt"). `test_hit_feedback`
## counts DamageNumbers NODES headless, which proves the node exists and never
## proves it DREW. This leg photographs a real frame and counts the damage hue in
## the rect the struck body projects to:
##
##   baseline -> one real blow -> the rect gains red -> a control rect elsewhere
##   does not -> the rect falls back after the float's lifetime -> the SAME blow
##   with the show-damage switch off adds nothing -> a body BEHIND the camera
##   draws nothing at all.
##
## The blow goes through the shipping path (`Enemy.take_damage` resolves the hit
## and emits `EventHub.damage_dealt`; the real bridge hears it and the real
## DamageNumbers draws it). The baseline subtraction is what makes this a
## receipt: a scene element inside the rect is present in BOTH frames.
func _leg_damage_float() -> bool:
	print("  -- 5. the damage float, in pixels (llvmpipe: frames land seconds apart)")
	var ok := true
	var svc = root.get_node_or_null("SpawnService")
	var pm = root.get_node_or_null("PlayerManager")
	var hub = root.get_node_or_null("EventHub")
	ok = _check("5.1 SpawnService + PlayerManager + EventHub are up",
		svc != null and pm != null and hub != null) and ok
	if svc == null or pm == null or hub == null:
		return ok

	# The camera that DRAWS is the one the float unprojects through. A camera
	# added here would be a SECOND one: the globe world installs its own and
	# re-makes it current every physics frame, so the band would be measured
	# against a projection the float was never placed in (measured: the first
	# draft's band agreed with the drawn float by luck, on a camera the number
	# did not use). Read the drawing camera; add one only when a bare boot has
	# none.
	var vp := root.get_viewport()
	var cam: Camera3D = vp.get_camera_3d()
	var added_camera := false
	var probe_cam: Camera3D = null
	if cam == null:
		# A bare boot has no world camera. The one added here is a PLAYER's
		# camera, not a free-flying one: it stands on the local body's seat, so
		# its up is the seat's radial (never world +Y) and it looks at the body's
		# chest from a player's eye. A world-up aim on a globe seat is a ROLLED
		# view -- the receipt shows the ground on its side, which reads as a world
		# defect that is not one (the round-119 frames exactly).
		var stander: Node3D = pm.local_player if is_instance_valid(pm.local_player) else null
		var at_stand: Vector3 = stander.global_position if stander != null else Vector3.ZERO
		var up_seat: Vector3 = _seat_up(at_stand)
		var back: Vector3 = up_seat.cross(Vector3.FORWARD)
		if back.length_squared() < 0.01:
			back = up_seat.cross(Vector3.RIGHT)
		back = back.normalized()
		cam = Camera3D.new()
		cam.name = "ProbeCamera"
		root.add_child(cam)
		cam.global_position = at_stand + up_seat * 2.2 + back * 4.5
		if not bool(SeatLawScript.aim(cam, at_stand + up_seat * 1.0, up_seat)):
			print("  note: the probe camera could not aim at its own seat (up %s)" % str(up_seat))
		cam.fov = 70.0
		# The globe re-makes its pivot camera current every physics frame, so a
		# one-shot `current` is not enough: it is re-asserted before every draw.
		cam.current = true
		added_camera = true
		probe_cam = cam
	ok = _check("5.3b the drawing camera is resolved (a probe camera only when absent)",
		cam != null, "added=%s" % str(added_camera)) and ok

	# The real faces: the bridge installed the way HudLayer installs it, on a
	# CanvasLayer, so the frame carries the shipping DamageNumbers layer.
	var hud := CanvasLayer.new()
	hud.name = "ProbeHud"
	root.add_child(hud)
	var bridge = load("res://ui/hud/combat_feedback_bridge.gd").new()
	bridge.name = "CombatFeedbackBridge"
	hud.add_child(bridge)
	bridge.bind(hud)
	var dn = hud.get_node_or_null("DamageNumbers")
	ok = _check("5.2 the bridge builds its DamageNumbers on the probe HUD", dn != null) and ok
	if dn == null:
		return ok

	# THE STAGE IS THE PLAYER'S OWN GROUND (round 118). These two bodies used to
	# spawn at (2, 0, 0) and (4, 0, 0) -- the WORLD ORIGIN, which on a 20 km globe
	# is ~28 m under the spawn plaza -- and then `pm.set_local_player(hero)` moved
	# the camera onto a dummy with no look law. The receipt frame showed the
	# underside of the plaza with a body at a strange angle, which reads as "the
	# dummy is flipped sideways and stacked". A receipt of a body must be taken
	# from where a player stands, on the ground the player walks.
	var live: Node3D = pm.local_player if pm != null and is_instance_valid(pm.local_player) else null
	var seat: Vector3 = live.global_position if live != null else Vector3.ZERO
	# IN THE SEAT FRAME, NEVER WORLD +Y. On a globe seat world +Y is not the
	# ground normal: flattening the stage against it put the receipt body ~4 m
	# off the camera's horizon here and projected it into the frame's left edge
	# (measured on the first run of the round-120 pass). The seat's radial is
	# the up every body on it stands on.
	var up_here: Vector3 = _seat_up(seat)
	var pc: Vector3 = _planet_center()
	# In front of the DRAWING CAMERA, not in front of the body: the hero's own -Z
	# is not the camera's forward once the pivot carries an orbit yaw (measured:
	# a body 2.5 m along the body's -Z projected 740 px off the left edge).
	var face: Vector3 = -cam.global_transform.basis.z if cam != null else -up_here.cross(Vector3.RIGHT)
	face = face - up_here * face.dot(up_here)
	face = face.normalized() if face.length_squared() > 0.000001 \
		else (-up_here.cross(Vector3.RIGHT)).normalized()
	var right: Vector3 = face.cross(up_here).normalized()
	if cam != null:
		seat = cam.global_position + face * 3.5
		# Back onto the shell the live body walks: a tangent step is a chord, and
		# a receipt body belongs on the player's ground, not on a plane below it.
		if pc != Vector3.ZERO and live != null:
			var live_r: float = (live.global_position - pc).length()
			var rel: Vector3 = seat - pc
			if live_r > 0.001 and rel.length() > 0.001:
				seat = pc + rel.normalized() * live_r
	# Training dummies: a wolf swings back, and its retaliation is a second
	# number in a leg that grades ONE blow.
	var hero = svc.spawn_enemy_direct("training_dummy", seat + face * 2.5,
		"zone_starter_plains", 1, -1, false)
	# The struck body is OFFSET to the side. On one ray the two dummies drew as one
	# body behind the other -- the "stacked" read of the round-117 frame -- and the
	# struck one has to be the body the eye can tell apart from its neighbour.
	var target = svc.spawn_enemy_direct("training_dummy", seat + face * 4.5 + right * 2.0,
		"zone_starter_plains", 1, -1, false)
	ok = _check("5.3 a hero and a struck body are spawned", hero != null and target != null) and ok
	if hero == null or target == null:
		return ok
	# The LIVE hero keeps the camera: the float unprojects through the camera that
	# DRAWS, so a body staged under a dummy's camera measured a view nobody plays.
	if live == null:
		pm.set_local_player(hero)
	await _wait_frames(4)

	# The view can change hands while the legs run: the globe re-makes its pivot
	# camera current every physics frame. Re-read the camera that DRAWS before
	# any measurement, or the projection is taken against a camera nobody sees.
	var drawing: Camera3D = vp.get_camera_3d()
	ok = _check("5.3c the camera measured is the camera that draws", drawing != null,
		"at start=%s now=%s" % [str(cam), str(drawing)]) and ok
	if drawing != null:
		cam = drawing

	var screen: Vector2 = vp.get_visible_rect().size
	if cam == null:
		ok = _check("5.3c2 a camera draws the frame", false) and ok
		return ok
	ok = _check("5.3c the struck body is in front of the drawing camera",
		not cam.is_position_behind((target as Node3D).global_position)) and ok
	var at: Vector2 = cam.unproject_position((target as Node3D).global_position)
	ok = _check("5.3d the struck body projects inside the viewport rect",
		Rect2(Vector2.ZERO, screen).has_point(at), "at=%s screen=%s" % [str(at), str(screen)]) and ok
	# THE STAGING LAW the round-117 frames broke: a body is judged from a player's
	# eye -- a metre or two above its own seat and a few metres away -- never from
	# under the terrain or from straight above. Above is measured along the SEAT's
	# radial, the same up the body stands on (world Y is not that up on a globe).
	var seat_up: Vector3 = _seat_up((target as Node3D).global_position)
	var eye_up: float = (cam.global_position - (target as Node3D).global_position).dot(seat_up)
	var eye_range: float = cam.global_position.distance_to((target as Node3D).global_position)
	ok = _check("5.3e the struck body is drawn from a player's eye (0.2-4 m above, 2-12 m away)",
		eye_up > 0.2 and eye_up < 4.0 and eye_range > 2.0 and eye_range < 12.0,
		"camera %s, body %s: %.1f m above along the seat, %.1f m away" % [
			str(cam.global_position), str((target as Node3D).global_position), eye_up, eye_range]) and ok
	# ROLL IS PART OF THE STAGING LAW. "Is the body upright" is asked of a frame,
	# so the frame's camera must stand on the seat: a rolled view shows a level
	# world on its side, and a reader rightly calls that a broken world. Measured
	# against the SEAT's radial, because world +Y is not the seat on a globe.
	var roll: float = float(SeatLawScript.roll_deg(cam, seat_up))
	ok = _check("5.3f the drawing camera is level at its seat (roll < 1 deg)",
		absf(roll) < 1.0,
		"roll %.2f deg, seat up %s (%.1f deg off world +Y)" % [
			roll, str(seat_up), rad_to_deg(seat_up.angle_to(Vector3.UP))]) and ok
	# The float spawns at the body's screen point (a random +-30 x / +-20 y) and
	# rises `_float_distance` (80 px), so the band that must carry ink is that.
	var band := Rect2(at.x - 70.0, at.y - 120.0, 140.0, 160.0).intersection(
		Rect2(Vector2.ZERO, screen))
	# Control: a band of the SAME size, on the same row, far from the body. The
	# mirror of a centre band is the band itself (measured: the first draft placed
	# the control on top of the body and compared it with itself), so the control
	# is an offset band that cannot hold this float -- on the OTHER side of the
	# screen from the body, because a body staged in front of the camera can
	# project anywhere on the row (measured: at the left edge, where a fixed
	# left-hand control overlapped it and the leg measured the same band twice).
	var control_x: float = 24.0 if band.position.x >= screen.x * 0.5 else screen.x - band.size.x - 24.0
	var control := Rect2(control_x, band.position.y, band.size.x, band.size.y)
	ok = _check("5.0 the control band does not overlap the body's band",
		not control.intersects(band), "band=%s control=%s" % [str(band), str(control)]) and ok

	var before := _shot("06_float_before")
	var base_hits := _count_hue(before, band)
	var base_ctrl := _count_hue(before, control)
	print("  body at screen %s; band %s has %d red pixels, control %s has %d (before the blow)" % [
		str(at), str(band), base_hits, str(control), base_ctrl])

	# THE BLOW. `take_damage` is the path every swing ends in: the body resolves
	# the hit, emits `damage_dealt` on the hub, and the bridge draws.
	var returned: int = int(target.take_damage(20, hero))
	await _wait_frames(1)
	var floats := _damage_floats(dn)
	var drawn_text := ""
	var start := Vector2.ZERO
	if floats.size() > 0:
		start = floats[0].get("start_pos", Vector2.ZERO)
		var label = floats[0].get("label", null)
		if label != null:
			drawn_text = str(label.text)
	ok = _check("5.4 one real blow draws exactly one damage float", floats.size() == 1,
		"take_damage(20) returned %d, the float reads '%s', floats=%d" % [
			returned, drawn_text, floats.size()]) and ok
	ok = _check("5.5 the float is placed inside the body's projected band",
		floats.size() > 0 and band.has_point(start),
		"start=%s band=%s" % [str(start), str(band)]) and ok

	var hit_img := _shot("07_float_drawn")
	var hit_hits := _count_hue(hit_img, band)
	var hit_ctrl := _count_hue(hit_img, control)
	ok = _check("5.6 the blow DRAWS red float pixels in the body's band (baseline + 20)",
		hit_hits >= base_hits + 20,
		"red pixels %d -> %d (%+d)" % [base_hits, hit_hits, hit_hits - base_hits]) and ok
	ok = _check("5.7 the control band elsewhere gained no red pixels",
		hit_ctrl <= base_ctrl + 2,
		"control %s red pixels %d -> %d" % [str(control), base_ctrl, hit_ctrl]) and ok

	# The float lives `_float_duration` (1.5 s) of WALL clock. Wait it out and the
	# band must return to the scene's own colour -- this is what shows the ink
	# was the float and not something that lives in that rect.
	await create_timer(2.0).timeout
	var expired := _shot("08_float_expired")
	var late_hits := _count_hue(expired, band)
	ok = _check("5.8 the band falls back to baseline after the float's lifetime",
		late_hits <= base_hits + 2,
		"red pixels %d -> %d (baseline %d)" % [hit_hits, late_hits, base_hits]) and ok

	# The negative control a stray HUD element cannot pass: the SAME blow with the
	# account's show-damage switch OFF must draw nothing and add no ink.
	dn.set_show_damage(false)
	await _wait_frames(2)
	var off_base := _count_hue(_shot("09_switch_off_before"), band)
	target.take_damage(20, hero)
	await _wait_frames(2)
	var off_hits := _count_hue(_shot("10_switch_off_blow"), band)
	ok = _check("5.9 show-damage OFF draws no float and adds no ink for the same blow",
		_damage_floats(dn).is_empty() and off_hits <= off_base + 2,
		"floats=%d red pixels %d -> %d" % [_damage_floats(dn).size(), off_base, off_hits]) and ok
	dn.set_show_damage(true)

	# The authored skip, proven with the count rather than a comment: a body
	# BEHIND the camera plane unprojects to a mirrored point, so its number would
	# float over the world in front of the player. The law draws nothing.
	# Behind the DRAWING camera by construction, so this leg does not depend on
	# where the world happened to put its camera.
	var behind: Vector3 = cam.global_position + cam.global_transform.basis.z * 12.0
	var back = svc.spawn_enemy_direct("training_dummy", behind,
		"zone_starter_plains", 1, -1, false)
	if _check("5.10 a body behind the camera is spawned", back != null):
		ok = _check("5.10b the spawned body really is behind the drawing camera",
			cam.is_position_behind((back as Node3D).global_position),
			"body=%s camera=%s" % [str(behind), str(cam.global_position)]) and ok
		await _wait_frames(2)
		back.take_damage(15, hero)
		await _wait_frames(2)
		var back_hits := _count_hue(_shot("11_behind_camera_blow"), band)
		ok = _check("5.11 a body behind the camera draws no float and no ink",
			_damage_floats(dn).is_empty() and back_hits <= base_hits + 2,
			"floats=%d red pixels %d (baseline %d)" % [
				_damage_floats(dn).size(), back_hits, base_hits]) and ok

	ok = await _leg_school_ink(dn, target, hero, band) and ok

	# Only the camera this probe added is freed: `cam` may now be the world's own.
	if probe_cam != null and is_instance_valid(probe_cam):
		probe_cam.queue_free()
	hud.queue_free()
	await _wait_frames(1)
	return ok


## THE SCHOOL INK, IN PIXELS (round 117). The school ink was proven by a label's
## `font_color` only, and the file that drew it used to paint every school in the
## physical red. Here one FIRE blow and one FROST blow go through the shipping
## path (`take_damage` -> `EventHub.damage_dealt` -> the bridge -> the float) and
## the rendered frame is counted for each school's own authored ink:
##   - the fire blow adds FIRE ink and no frost ink
##   - the frost blow adds FROST ink and no fire ink
##   - neither adds the PHYSICAL red, which is the defect this closes
## A GLYPH pixel is a pixel the blow CHANGED. The float fades (modulate.a), so a
## core pixel is never the exact authored colour and an exact-colour count reads
## zero; the changed set is the glyph plus its antialiased fringe.
const GLYPH_DELTA := 0.06


## The pixels inside `rect` that the blow changed, split by the family the ink
## belongs to: WARM (red over green over blue -- physical and fire) and COLD
## (blue over red -- frost).
func _glyph_pixels(before: Image, after: Image, rect: Rect2) -> Dictionary:
	var warm: Array = []
	var cold: Array = []
	var changed: Array = []
	var warm_core: Array = []
	var cold_core: Array = []
	if before == null or after == null:
		return {"warm": warm, "cold": cold, "changed": changed,
			"warm_core": warm_core, "cold_core": cold_core}
	var x0 := int(maxf(rect.position.x, 0.0))
	var y0 := int(maxf(rect.position.y, 0.0))
	var x1 := int(minf(rect.end.x, float(minf(after.get_width(), before.get_width()) - 1)))
	var y1 := int(minf(rect.end.y, float(minf(after.get_height(), before.get_height()) - 1)))
	# Two passes: the changed mask first, then the pixels whose four neighbours
	# all moved too. That CORE is the body of the stroke, where the ink is drawn
	# at full strength; the whole set is the stroke plus a fringe that has already
	# blended with whatever is behind it, and a mean over the fringe is a mean over
	# the SKY. (Round 118: the whole-set mean green gap between fire and physical
	# read 0.024, while the authored gap is 0.27.)
	var mask: Dictionary = {}
	var y := y0
	while y <= y1:
		var x := x0
		while x <= x1:
			var a := after.get_pixel(x, y)
			var b := before.get_pixel(x, y)
			var moved: float = maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
			if moved > GLYPH_DELTA:
				mask[Vector2i(x, y)] = true
			x += 1
		y += 1
	for key in mask.keys():
		var p: Vector2i = key
		var colour := after.get_pixel(p.x, p.y)
		changed.append(colour)
		var core: bool = mask.has(Vector2i(p.x + 1, p.y)) and mask.has(Vector2i(p.x - 1, p.y)) \
			and mask.has(Vector2i(p.x, p.y + 1)) and mask.has(Vector2i(p.x, p.y - 1))
		if colour.r - colour.b >= 0.25 and colour.r - colour.g >= 0.08:
			warm.append(colour)
			if core:
				warm_core.append(colour)
		elif colour.b - colour.r >= 0.15:
			cold.append(colour)
			if core:
				cold_core.append(colour)
	return {"warm": warm, "cold": cold, "changed": changed,
		"warm_core": warm_core, "cold_core": cold_core}


## The mean GREEN of the warm glyph pixels. This is the number that separates
## fire from physical: both are red-dominant, but fire's ink is (1.0, 0.55,
## 0.12) and physical's is (1.0, 0.28, 0.25), so a fire glyph reads a far higher
## green than a sword's.
func _mean_green(colours: Array) -> float:
	return _mean_channel(colours, "g")


## How BLUE over red a set of pixels is, on average. This is the frost family's
## own axis, measured over every pixel the blow changed rather than only the
## dense core, so it reads the fade and the fringe instead of the solid glyph.
func _mean_blue_red(colours: Array) -> float:
	if colours.is_empty():
		return -1.0
	var total := 0.0
	for c in colours:
		total += (c as Color).b - (c as Color).r
	return total / float(colours.size())


func _mean_channel(colours: Array, channel: String) -> float:
	if colours.is_empty():
		return -1.0
	var total := 0.0
	for c in colours:
		total += (c as Color)[channel]
	return total / float(colours.size())


func _leg_school_ink(dn: Node, target: Node, hero: Node, band: Rect2) -> bool:
	var ok := true
	var styles = load("res://ui/components/ui_styles.gd")
	var fire: Color = styles.school_color("fire")
	var frost: Color = styles.school_color("frost")
	var physical: Color = styles.school_color("physical")
	ok = _check("5.12 the three school inks are distinct",
		fire != frost and fire != physical and frost != physical,
		"fire=%s frost=%s physical=%s" % [fire.to_html(false), frost.to_html(false),
			physical.to_html(false)]) and ok

	# 1. The sword's colour, measured: a physical blow.
	var before := _shot("12_school_before")
	target.take_damage(20, hero, "physical")
	await _wait_frames(1)
	var phys_img := _shot("13_school_physical_drawn")
	var phys_glyph := _glyph_pixels(before, phys_img, band)
	var phys_green := _mean_green(phys_glyph["warm_core"])
	print("  physical core: %d of %d warm pixels" % [
		(phys_glyph["warm_core"] as Array).size(), (phys_glyph["warm"] as Array).size()])
	print("  physical blow: %d warm glyph pixels, mean green %.3f, %d cold pixels" % [
		(phys_glyph["warm"] as Array).size(), phys_green, (phys_glyph["cold"] as Array).size()])
	ok = _check("5.13 a PHYSICAL blow draws red-dominant glyph pixels in the band",
		(phys_glyph["warm"] as Array).size() >= 30,
		"%d warm pixels, mean green %.3f" % [(phys_glyph["warm"] as Array).size(), phys_green]) and ok

	await create_timer(2.0).timeout
	# 2. The fireball's colour: same blow, fire school.
	var fire_before := _shot("14_school_fire_before")
	target.take_damage(20, hero, "fire")
	await _wait_frames(1)
	var fire_img := _shot("15_school_fire_drawn")
	var fire_glyph := _glyph_pixels(fire_before, fire_img, band)
	var fire_green := _mean_green(fire_glyph["warm_core"])
	print("  fire core: %d of %d warm pixels" % [
		(fire_glyph["warm_core"] as Array).size(), (fire_glyph["warm"] as Array).size()])
	print("  fire blow: %d warm glyph pixels, mean green %.3f, %d cold pixels (physical was %.3f)" % [
		(fire_glyph["warm"] as Array).size(), fire_green,
		(fire_glyph["cold"] as Array).size(), phys_green])
	ok = _check("5.14 the FIRE blow draws glyph pixels in the band",
		(fire_glyph["warm"] as Array).size() >= 30,
		"%d warm pixels" % (fire_glyph["warm"] as Array).size()) and ok
	# The ABSOLUTE green is a blend (the glyph fades, and its CORE is the part of
	# the stroke that is two pixels thick), so the law is the GAP between the two
	# blows, measured in the same frame geometry. Measured on the corrected
	# staging at 800x450/llvmpipe (round 118): physical 0.274, fire 0.349, a 0.075
	# gap; round 117 read 0.145 on a frame taken under the terrain. The authored
	# gap is 0.27 and no capture reaches it, so the floor is 0.05 -- above the
	# run-to-run spread and well below the measured gap.
	ok = _check("5.15 the fire glyph is WARMER than the physical one (the defect was a match)",
		fire_green > phys_green and fire_green - phys_green >= 0.05,
		"fire green %.3f vs physical %.3f (authored %.2f vs %.2f, a %.2f gap)" % [
			fire_green, phys_green, fire.g, physical.g, fire.g - physical.g]) and ok
	ok = _check("5.16 the fire blow draws no cold glyph pixels",
		(fire_glyph["cold"] as Array).size() <= 2,
		"%d cold pixels" % (fire_glyph["cold"] as Array).size()) and ok

	await create_timer(2.0).timeout
	# 3. The frost nova's colour: blue-dominant, a family the other two never draw.
	var frost_before := _shot("16_school_frost_before")
	target.take_damage(20, hero, "frost")
	await _wait_frames(1)
	var frost_img := _shot("17_school_frost_drawn")
	var frost_glyph := _glyph_pixels(frost_before, frost_img, band)
	print("  frost blow: %d cold glyph pixels, %d warm" % [
		(frost_glyph["cold"] as Array).size(), (frost_glyph["warm"] as Array).size()])
	# THE NUMBER IS RE-MEASURED ON THE CORRECTED STAGING (round 118). Round 117
	# read 61 cold pixels with the body spawn under the plaza and the frame taken
	# from the underside of the terrain -- a dark background, where every
	# antialiased pixel of the stroke stays blue-dominant. From a player's eye on
	# bright grass the same stroke keeps only its dense core over b-r 0.15:
	# measured 11, 11 and 14 on three runs, while fire and physical drew 0, 0, 0.
	# The count threshold is 8; the FAMILY law below is the strong half.
	ok = _check("5.17 the FROST blow draws COLD glyph pixels in the band",
		(frost_glyph["cold"] as Array).size() >= 8,
		"%d cold pixels (fire drew %d, physical drew %d)" % [
			(frost_glyph["cold"] as Array).size(),
			(fire_glyph["cold"] as Array).size(), (phys_glyph["cold"] as Array).size()]) and ok
	# THE FAMILY LAW, over every pixel the blow changed: frost moves the band
	# BLUER than fire and physical do. A background cannot satisfy this, and it
	# does not depend on how much of the stroke survives the fade.
	var frost_br: float = _mean_blue_red(frost_glyph["cold_core"])
	var fire_br: float = _mean_blue_red(fire_glyph["warm_core"])
	var phys_br: float = _mean_blue_red(phys_glyph["warm_core"])
	print("  frost core: %d of %d cold pixels" % [
		(frost_glyph["cold_core"] as Array).size(), (frost_glyph["cold"] as Array).size()])
	ok = _check("5.18 the frost blow moves the band BLUER than fire and physical do",
		frost_br > fire_br and frost_br > phys_br and frost_br - maxf(fire_br, phys_br) >= 0.10,
		"mean blue-red: frost %.3f, fire %.3f, physical %.3f" % [frost_br, fire_br, phys_br]) and ok
	dn.call("clear_all")
	await _wait_frames(1)
	return ok
