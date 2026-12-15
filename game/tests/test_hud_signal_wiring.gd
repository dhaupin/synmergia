## test_hud_signal_wiring -- the HUD binds each service signal ONCE, and the
## target frame paints once per update.
##
## Two writers reached the same destination. `TargetFrame._connect_signals()`
## subscribes itself to `TargetingManager.target_updated`, and `HudIntegrator`
## subscribed to the same signal and forwarded it to `_target_frame.
## update_target()`, which calls the frame's own `_on_target_updated`. So the
## frame rendered the same payload twice for every target move, and the second
## path only existed to cover a `has_method` guard that used to be a no-op.
##
## The second leg is `bind()` as a law: HudLayer calls it once per install, but
## re-entry (a HUD rebuilt over a live service) calls it again, and every
## unguarded `connect()` then adds a second handler. The horde and sky-totem
## links were lambdas -- a lambda cannot be asked `is_connected()` -- so a
## second bind doubled every horde row. A lambda is now a named method and
## every connect is guarded, which is what this gate counts.
##
## The third leg is teardown: when the HUD leaves the tree, no handler may be
## left on a live autoload.
extends SceneTree

const HUD_SCRIPT := "res://ui/hud/hud_layer.gd"
const TARGETING_SCRIPT := "res://core/targeting/targeting_manager.gd"

var _pass: int = 0
var _fail: int = 0


## A TargetFrame that counts how many times it actually painted. The subclass
## is the honest counter: the frame's render is `_update_display`, and no other
## node can observe a paint without reading the frame's own labels.
class CountingFrame extends TargetFrame:
	var paints: int = 0

	func _update_display(data: Dictionary) -> void:
		paints += 1
		super._update_display(data)


## A minimap-shaped Control: `_wire_widgets` connects `map_button_pressed` and
## nothing else, and the count on that one signal is the whole question.
class StubMinimap extends Control:
	signal map_button_pressed()


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


## Every handler on a signal, as "object:method" -- the table the gate prints
## and the shape a duplicate shows up in.
func _handlers(sig: Signal) -> Array[String]:
	var out: Array[String] = []
	for conn in sig.get_connections():
		var cb: Callable = conn.get("callable", Callable())
		if not cb.is_valid():
			out.append("<invalid>")
			continue
		var obj: Object = cb.get_object()
		var owner_name: String = "?"
		if obj != null:
			owner_name = String(obj.get("name")) if obj.get("name") != null else String(obj.get_class())
		out.append("%s:%s" % [owner_name, String(cb.get_method())])
	return out


func _count(sig: Signal) -> int:
	return sig.get_connections().size()


func _run() -> void:
	await process_frame
	var tm = root.get_node_or_null("TargetingManager")
	var horde = root.get_node_or_null("HordeEventService")
	if not _check(tm != null, "TargetingManager is up"):
		_finish()
		return

	var world := Node.new()
	world.name = "WiringWorld"
	root.add_child(world)

	var minimap := StubMinimap.new()
	minimap.name = "Minimap"

	var hud: Node = load(HUD_SCRIPT).new()
	hud.name = "HudLayer"
	hud.add_child(minimap)
	var frame := CountingFrame.new()
	frame.name = "TargetFrame"
	hud.add_child(frame)
	world.add_child(hud)
	await process_frame
	await process_frame

	var integrator: Node = hud.get_node_or_null("HudIntegrator")
	if not _check(integrator != null, "the HUD installs one HudIntegrator"):
		_finish()
		return

	# -- 1. ONE SUBSCRIPTION PER OWNER --------------------------------------
	# Two owners may listen for two jobs (the frame draws, the integrator keeps
	# the boss bar and the tracked target), but ONE owner must not appear twice.
	var before: Array[String] = _handlers(tm.target_updated)
	print("  target_updated handlers: %s" % [before])
	var owners: Dictionary = {}
	var twice: Array[String] = []
	for h in before:
		var owner_name: String = h.split(":")[0]
		if owners.has(owner_name):
			twice.append(h)
		owners[owner_name] = true
	_check(twice.is_empty(), "no owner subscribes to target_updated twice",
		"twice: %s" % [twice])
	_check(owners.has("TargetFrame"), "the frame owns its own subscription")

	# -- 2. ONE PAINT PER UPDATE ---------------------------------------------
	var TI = load(TARGETING_SCRIPT).TargetInfo
	var info = TI.new()
	info.id = "wolf_probe"
	info.schema_id = "enemy"
	info.display_name = "Wolf"
	info.metadata = {"level": 2, "health": 50, "max_health": 100}
	frame.set_target(info.to_dict())
	await process_frame
	frame.paints = 0
	tm.target_updated.emit(info)
	await process_frame
	_check(frame.paints == 1, "one target_updated paints the frame once",
		"%d paint(s)" % frame.paints)

	# A moved target keeps the same id; the frame still must paint once.
	frame.paints = 0
	info.position = Vector3(3.0, 0.0, 4.0)
	tm.target_updated.emit(info)
	await process_frame
	_check(frame.paints == 1, "a moved target paints once too", "%d paint(s)" % frame.paints)

	# -- 3. BIND TWICE ADDS NOTHING -----------------------------------------
	var horde_sig: Signal = horde.horde_started if horde != null else Signal()
	var horde_before: int = _count(horde_sig) if horde != null else 0
	var upd_before: int = _count(tm.target_updated)
	integrator.call("bind", hud)
	await process_frame
	print("  horde_started handlers: %s" % [_handlers(horde_sig) if horde != null else []])
	_check(horde == null or _count(horde_sig) == horde_before,
		"a second bind() adds no horde handler",
		"%d -> %d" % [horde_before, _count(horde_sig) if horde != null else 0])
	_check(_count(tm.target_updated) == upd_before,
		"a second bind() adds no target handler",
		"%d -> %d" % [upd_before, _count(tm.target_updated)])

	# -- 4. THE HUD'S OWN WIDGET LINKS ARE IDEMPOTENT -----------------------
	# A re-run of _wire_widgets used to raise `Signal 'admin_action' is already
	# connected` and every other link was one error away from a double row.
	hud.call("_wire_widgets")
	await process_frame
	var perm = root.get_node_or_null("PermissionManager")
	if perm != null and perm.has_signal("admin_action"):
		var ours: int = 0
		for h in _handlers(perm.admin_action):
			if h.begins_with("HudLayer:"):
				ours += 1
		_check(ours == 1,
			"a second _wire_widgets() leaves ONE HudLayer admin_action handler",
			"%d handler(s) of %d" % [ours, _count(perm.admin_action)])

	# The source law behind that: a connect in the HUD's own wiring must carry
	# an `is_connected` guard, which is what makes a second call harmless.
	for path in [HUD_SCRIPT, "res://ui/hud/hud_integrator.gd"]:
		var loose := _unguarded_connects(path)
		print("  unguarded connects in %s: %s" % [path.get_file(), loose])
		_check(loose.is_empty(), "every connect() in %s is guarded" % path.get_file(),
			"%d unguarded" % loose.size())

	# -- 5. TEARDOWN LEAVES NOTHING BEHIND ----------------------------------
	world.queue_free()
	await process_frame
	await process_frame
	_check(_count(tm.target_updated) == 0,
		"the freed HUD leaves no target handler",
		"%d handler(s)" % _count(tm.target_updated))
	if horde != null:
		_check(_count(horde_sig) == 0,
			"the freed HUD leaves no horde handler",
			"%d handler(s)" % _count(horde_sig))

	_finish()


## Connect calls in a HUD wiring file whose line (or the three lines above it,
## where a `\` continuation puts the guard) never asks `is_connected`.
func _unguarded_connects(path: String) -> Array[String]:
	var out: Array[String] = []
	var src := FileAccess.get_file_as_string(path)
	var lines := src.split("\n")
	for i in lines.size():
		var line: String = lines[i]
		if not line.contains(".connect(") or line.contains("is_connected"):
			continue
		if line.strip_edges().begins_with("#"):
			continue
		var window := ""
		for k in range(max(0, i - 3), i):
			window += lines[k]
		if window.contains("is_connected"):
			continue
		# A connect on an object this code just CREATED cannot be a duplicate,
		# and it must say so on the line (or the two above it).
		if window.contains("connect-guard-exempt"):
			continue
		out.append("%d: %s" % [i + 1, line.strip_edges()])
	return out


func _finish() -> void:
	print("HUD_SIGNAL_WIRING: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)
