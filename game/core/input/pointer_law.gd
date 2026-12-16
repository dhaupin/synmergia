## PointerLaw - one answer to "what is this event, really?"
##
## Godot's two pointing emulations manufacture events for the other device:
## `emulate_mouse_from_touch` (a finger also emits mouse events) and
## `emulate_touch_from_mouse` (a mouse also emits touch events). Every ghost
## they make carries `device == InputEvent.DEVICE_ID_EMULATION` (-1).
##
## A handler that acts on a ghost acts twice on one gesture: a drag scrolls
## twice, a finger that is scrolling also "hovers" and pops a tooltip, a hold
## fires in the middle of a drag. The law is: act on the REAL event, ignore
## the ghost.
##
##     if PointerLaw.is_ghost(event): return      # a copy of another device
##     PointerLaw.is_finger(event)                # a real touch (device >= 0)
##     PointerLaw.is_pointer(event)               # a real mouse (device >= 0)
##     PointerLaw.last_is_finger()                # what last really happened
##
## `note()` must be fed every event by something that sees them all
## (TooltipManager is an autoload). Until it has, `last_known()` is false and
## callers keep their own hardware probe as the fallback.
##
## Emulation itself is not the enemy: `emulate_mouse_from_touch` is what makes
## a mouse-only Button work under a finger. The law only says a gesture is
## driven by the device that really made it.
extends RefCounted
class_name PointerLaw

enum Device { UNKNOWN, POINTER, FINGER }

## How far a press may travel and still be a press. Beyond this a hold is a
## drag: the long-press timers cancel, and the drag laws begin.
const DRAG_SLOP := 10.0

static var _last: Device = Device.UNKNOWN


## True when `event` was manufactured by an emulation, i.e. it is the shadow
## of an event the other device really sent.
static func is_ghost(event: InputEvent) -> bool:
	return event != null and event.device == InputEvent.DEVICE_ID_EMULATION


static func is_pointer(event: InputEvent) -> bool:
	return event is InputEventMouse and not is_ghost(event)


static func is_finger(event: InputEvent) -> bool:
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	return touch and not is_ghost(event)


static func note(event: InputEvent) -> void:
	if is_finger(event):
		_last = Device.FINGER
	elif is_pointer(event):
		_last = Device.POINTER


static func last_known() -> bool:
	return _last != Device.UNKNOWN


static func last_is_finger() -> bool:
	return _last == Device.FINGER


## Test seam: a headless run never sees a real device.
static func reset() -> void:
	_last = Device.UNKNOWN


## ============================================================================
## THE GLASS LAW (round 107): how many PHYSICAL px one canvas unit draws on.
##
## A tap floor is a measurement of the glass, so the pair it is fed must be the
## glass. `DisplayServer.window_get_size()` is NOT that pair: a live 800x450
## rig answered (1920, 1080) -- the whole screen -- while its canvas was
## 1280x720 and one canvas unit was 0.625 px. The floor then came out 29.3
## units, a `max(48, floor)` row stayed 48 units, and 48 x 0.625 = 30 physical
## px: the frame read "an equipment row is 30 px" on a HUD that claimed 44.
## The renderer's own `get_final_transform()` is the factor a finger feels.
## ============================================================================

## The canvas -> glass factor the renderer applies to `win` (null = the root
## window). 1.0 when there is no glass at all -- a headless run, where one
## canvas unit IS one px -- or when the transform is nonsense, so a floor never
## collapses to nothing and never balloons (a headless root's transform once
## answered 0.05 and made a 48-unit row 880 units).
static func drawable_scale(win: Window = null) -> float:
	var w: Window = win
	if w == null:
		var ml := Engine.get_main_loop()
		if ml is SceneTree:
			w = (ml as SceneTree).root
	if w == null:
		return 1.0
	if DisplayServer.get_name() == "headless":
		return 1.0
	# The window box over the canvas box is the same factor the renderer
	# applies, and it is the pair the player's glass really has. The final
	# transform answered 0.44 in the web build for a 1280x720 canvas drawn at
	# 1280x720, which made `tap_floor()` 100 units: Bank and Shop cells, tabs
	# and close X doubled in size. Prefer the box ratio when it is valid; keep
	# the renderer transform as the fallback for hosts with no window box.
	var canvas: Vector2 = w.get_visible_rect().size
	if canvas.x > 0.0 and canvas.y > 0.0 and w.size.x > 0 and w.size.y > 0:
		return float(w.size.x) / canvas.x
	var t: Transform2D = w.get_final_transform()
	var s: float = minf(absf(t.x.x), absf(t.y.y))
	return s if s > 0.0 else 1.0


## The glass a canvas of `canvas_px` covers, at `scale` px per canvas unit.
## Pure, so a gate can ask about a phone of any size without owning one.
static func glass_size_for(canvas_px: Vector2, scale: float) -> Vector2:
	var s: float = scale if scale > 0.0 else 1.0
	return canvas_px * s


## [glass_px, canvas_px] for the window this game is running in. A host with no
## viewport answers zeros, which `UIStyles.canvas_scale_for` reads as 1:1 (the
## 44-unit fallback), never as a divide by zero.
static func glass_sizes() -> Array:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var win: Window = (ml as SceneTree).root
		if win != null:
			var canvas: Vector2 = win.get_visible_rect().size
			if canvas.x > 0.0 and canvas.y > 0.0:
				return [glass_size_for(canvas, drawable_scale(win)), canvas]
	return [Vector2.ZERO, Vector2.ZERO]
