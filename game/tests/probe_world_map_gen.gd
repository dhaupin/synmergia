## Probe: opening the world map never freezes the frame, and the chart
## resolves ONCE (shipped bake, or a chunked bake cached on disk).
##   godot --headless --path game --script res://tests/probe_world_map_gen.gd
##
##   M1. OPEN IS INSTANT: no frame in the first 30 of an open exceeds
##       500 ms (the old canvas sampled 147k terrain points in ONE
##       synchronous loop under the menu-freeze report).
##   M2. THE CHART RESOLVES: a texture and a full-size equirect source
##       exist once any fallback bake finishes; a shipped bake means it
##       was there before the open returned.
##   M3. NO DOUBLE-GENERATION: a second open never re-bakes.
extends SceneTree

const Chart = preload("res://ui/components/world_chart.gd")

var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if not cond:
		_fails += 1
		printerr("FAIL: " + label)
	else:
		print("PASS: " + label)


func _run() -> void:
	var WM = load("res://ui/components/world_map.gd")
	var wm = WM.new()
	root.add_child(wm)
	await process_frame
	await process_frame

	wm.show_map()
	var worst_ms := 0.0
	for i in range(30):
		var t0: int = Time.get_ticks_msec()
		await process_frame
		var dt: float = float(Time.get_ticks_msec() - t0)
		if dt > worst_ms:
			worst_ms = dt
	_check(worst_ms < 500.0, "open-frame worst %.1f ms < 500 ms" % worst_ms)

	# M2: a shipped bake is already in place; otherwise the chunked
	# fallback has to finish and commit.
	if bool(wm.get("_generating")):
		print("  no shipped bake for this seed: waiting for the chunked fallback")
		var waited := 0.0
		while bool(wm.get("_generating")) and waited < 30.0:
			await create_timer(0.5).timeout
			waited += 0.5
		_check(not bool(wm.get("_generating")), "fallback generation completes (%.1f s)" % waited)
	_check(wm.get("_canvas_texture") != null, "the map holds a chart texture (M2)")
	var img: Image = wm.get("_canvas_image")
	_check(img != null and (img.get_width() == Chart.SIZE or img.get_width() == Chart.FALLBACK_SIZE),
		"the equirect source is a full chart (%s px, M2)" % ("1024" if img != null and img.get_width() == Chart.SIZE else "fallback"))
	print("  chart source: %s" % str(wm.get("_chart_source")))

	# M3: idempotence.
	var first: Texture2D = wm.get("_canvas_texture")
	var first_image: Image = wm.get("_canvas_image")
	wm.show_map()
	_check(wm.get("_canvas_texture") == first, "re-open does not regenerate the texture (M3)")
	_check(wm.get("_canvas_image") == first_image, "re-open does not re-bake the chart (M3)")

	print("WORLD MAP GEN probe: %d failure(s)" % _fails)
	quit(1 if _fails > 0 else 0)
