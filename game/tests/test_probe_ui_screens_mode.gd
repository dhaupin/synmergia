## test_probe_ui_screens_mode -- the screen audit runs on a host with no display.
##
## The audit is the UX lane's only receipt, and it could not run where it is most
## often needed. `scripts/probe_ui_screens.sh` exec'd `xvfb-run` unconditionally,
## so a fresh sandbox answered `exec: xvfb-run: not found` and reported nothing;
## `--headless` hung instead, because `_wait_frames` awaited
## `RenderingServer.frame_post_draw` -- a signal that never fires without a
## renderer. Thirteen screens measured zero.
##
## The law now: the audit has TWO passes, the measure pass needs no display, and
## a skipped ink pass is NAMED. A headless run measures the same canvas a player
## has (the stretch target), not the window's square default.
##
## Run: sh ./scripts/godot_test_runner.sh test_probe_ui_screens_mode
## Exit 0 = every leg passed.
extends SceneTree

const PROBE := "res://tests/probe_ui_screens.gd"
const WRAPPER := "res://../scripts/probe_ui_screens.sh"

var _checks := 0
var _fails := 0

func _init() -> void:
	var ok := true
	ok = _test_mode_law() and ok
	ok = _test_wait_guard() and ok
	ok = _test_shot_skip() and ok
	ok = _test_wrapper_fallback() and ok
	ok = _test_canvas_is_the_stretch_target() and ok
	print("probe_ui_screens_mode: %d passed, %d failed" % [_checks - _fails, _fails])
	quit(0 if ok and _fails == 0 else 1)


func _check(label: String, cond: bool, detail: String = "") -> bool:
	_checks += 1
	if not cond:
		_fails += 1
	var line := "  %s %s" % ["PASS" if cond else "FAIL", label]
	if not detail.is_empty():
		line += "  <" + detail + ">"
	print(line)
	return cond


## 1. THE MODE LAW, with a seam: the answer is the SERVER'S NAME, so the test can
## drive both answers on a host that only has one.
func _test_mode_law() -> bool:
	var probe := load(PROBE)
	if probe == null:
		return _check("the audit script loads", false, PROBE)
	var live: bool = probe.display_present()
	var ok := true
	ok = _check("a headless host answers 'no display'", not live, "display_present()=%s" % str(live)) and ok
	ok = _check("a real server answers 'display'", probe.display_present("x11") and probe.display_present("opengl3"),
		"x11/opengl3") and ok
	ok = _check("the headless server answers 'no display' by name", not probe.display_present("headless"),
		"headless") and ok
	ok = _check("an empty name reads the live server", probe.display_present("") == live,
		"live=%s" % str(live)) and ok
	return ok


## 2. THE HANG LAW. `frame_post_draw` never fires without a renderer, so the
## number of DRAWN frames a pass waits for must be zero there -- and the wait
## loop must read that number rather than a literal 2.
func _test_wait_guard() -> bool:
	var probe := load(PROBE)
	var ok := true
	ok = _check("no display waits for no drawn frame", probe.draw_waits(false) == 0,
		"draw_waits(false)=%d" % probe.draw_waits(false)) and ok
	ok = _check("a display still waits for two drawn frames", probe.draw_waits(true) == 2,
		"draw_waits(true)=%d" % probe.draw_waits(true)) and ok
	var src := _read(PROBE)
	var awaits := src.count("await RenderingServer.frame_post_draw")
	ok = _check("the draw await happens once, in the guarded loop", awaits == 1, "%d await(s)" % awaits) and ok
	ok = _check("the guarded loop is the only owner of that await",
		src.contains("for i in range(draw_waits(display_present())):"),
		"range(draw_waits(display_present()))") and ok
	return ok


## 3. A SKIPPED INK PASS IS NAMED, never silent: a silent skip reads as a clean
## frame, which is the one thing a receipt must not do.
func _test_shot_skip() -> bool:
	var src := _read(PROBE)
	var ok := true
	ok = _check("a shot with no display is refused before the grab",
		src.contains("func _shot(name: String) -> Image:"), PROBE) and ok
	var shot_at := src.find("func _shot(name: String) -> Image:")
	var skip_at := src.find("INK SKIPPED", shot_at)
	ok = _check("the skip says INK SKIPPED by screen name",
		shot_at >= 0 and skip_at > shot_at and skip_at < src.find("func _frame_stats", shot_at),
		"skip@%d" % skip_at) and ok
	ok = _check("the skip is guarded by the mode law",
		src.substr(shot_at, 400).contains("if not display_present():"), "guard") and ok
	return ok


## 4. THE WRAPPER FALLS BACK, instead of dying on a missing `xvfb-run`. The
## display branch keeps its `exec xvfb-run`; the fallback is a `--headless` exec
## that says which pass it is running.
func _test_wrapper_fallback() -> bool:
	var path := ProjectSettings.globalize_path(WRAPPER)
	if not FileAccess.file_exists(path):
		return _check("the audit wrapper is on disk", false, path)
	var sh := _read_abs(path)
	var ok := true
	ok = _check("the wrapper names its mode knob", sh.contains("PROBE_MODE"), "PROBE_MODE") and ok
	var branch := sh.find('if [ "$MODE" = "display" ]')
	var xvfb := sh.find("exec xvfb-run")
	var headless := sh.find("--headless")
	ok = _check("xvfb-run runs only inside the display branch",
		branch >= 0 and xvfb > branch, "branch@%d xvfb@%d" % [branch, xvfb]) and ok
	ok = _check("the wrapper has a headless fallback", headless > 0, "--headless@%d" % headless) and ok
	ok = _check("the fallback says the ink pass is skipped",
		sh.contains("MEASUREMENT pass only"), "MEASUREMENT pass only") and ok
	ok = _check("the wrapper still runs the audit script",
		sh.contains("res://tests/probe_ui_screens.gd"), "script path") and ok
	return ok


## 5. THE CANVAS IS THE PLAYER'S. A headless pass stages into a SubViewport of the
## project's STRETCH TARGET, so a panel that asks the viewport for room (the
## settings board does) answers what a player's screen answers -- the window's
## own default is a square and measured the settings board 1101x1101 on a
## 1280x720 canvas.
func _test_canvas_is_the_stretch_target() -> bool:
	var src := _read(PROBE)
	var ok := true
	ok = _check("the pass reads the stretch target, not the window",
		src.contains('display/window/size/viewport_width') and src.contains('display/window/size/viewport_height'),
		"project settings") and ok
	ok = _check("the pass stages into a canvas-sized SubViewport",
		src.contains("SubViewport.new()") and src.contains("_stage.size = Vector2i(int(canvas.x), int(canvas.y))"),
		"stage") and ok
	var w := float(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	ok = _check("the project's canvas is a landscape screen", w == 1280.0 and h == 720.0,
		"%dx%d" % [int(w), int(h)]) and ok
	return ok


func _read(res_path: String) -> String:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _read_abs(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text
