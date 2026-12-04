## ColorblindFilter - the one colour-correction filter over the game view
##
## The Accessibility tab authored `colorblind_mode` / `colorblind_type` and the
## settings panel's `_apply_colorblind_shader()` only logged the mode NAME: no
## filter was ever installed, so the switch was a dead write that claimed to
## work. This is the mechanism that makes it real: one full-screen ColorRect
## with the authored shader (data/shaders/colorblind.gdshader), in a CanvasLayer
## at LAYER_INDEX.
##
## CORE / DATA SPLIT: the shader is the DATA (the three correction matrices live
## there, in one place); this class is the HOW (mount it, pick a type, remove
## it). No matrix is copied here -- a caller sets `filter_type` and nothing else.
##
## NAMED REFUSAL, NOT A SILENT NO-OP. A missing or unloadable shader refuses the
## WHOLE filter (`install()` returns false, `last_refusal()` says which asset is
## gone) and leaves the view unfiltered. A filter that mounted but did nothing
## would be worse than none: the player would believe the mode was on.
##
## It never eats input (`MOUSE_FILTER_IGNORE`): it is a screen pass, not a
## surface, and a full-screen Control that swallowed clicks would break the HUD
## under it.
extends CanvasLayer
class_name ColorblindFilter

const SHADER_PATH := "res://data/shaders/colorblind.gdshader"

## Above the 3D world, below the HUD (CanvasLayer 10) and the menus (20+): the
## interface keeps its authored palette, the world is corrected.
const LAYER_INDEX := 1

const LAYER_NAME := "ColorblindFilterLayer"

## The types the shader serves, in index order. The service and the settings
## dropdown read the same three names; the validator below refuses anything
## else rather than clamping to a mode the player did not choose.
const TYPES := ["deuteranopia", "protanopia", "tritanopia"]

## Where the shader is read from. A probe may point this elsewhere to prove the
## refusal path; `install()` re-reads it every time.
var shader_path: String = SHADER_PATH

var _rect: ColorRect = null
var _material: ShaderMaterial = null
var _shader: Shader = null
var _type: int = 0
var _refusal: String = ""


func _init() -> void:
	name = LAYER_NAME
	layer = LAYER_INDEX
	# A screen pass is never a menu: it must not pause, and it must not take
	# part in the game's input handling.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Mount the filter for `type_idx`. False means REFUSED: ask `last_refusal()`
## for the reason. A refused filter paints nothing and is not active.
func install(type_idx: int = 0) -> bool:
	if TYPES.is_empty():
		return _refuse("no colour-blind types are declared")
	if type_idx < 0 or type_idx >= TYPES.size():
		return _refuse("unknown colour-blind type %d (known: %s)"
			% [type_idx, ", ".join(TYPES)])
	if not ResourceLoader.exists(shader_path):
		return _refuse("the colour-blind shader is missing (%s)" % shader_path)
	var shader := load(shader_path) as Shader
	if shader == null:
		return _refuse("the colour-blind shader did not load (%s)" % shader_path)
	_shader = shader
	if _rect == null or not is_instance_valid(_rect):
		_rect = ColorRect.new()
		_rect.name = "ColorblindPass"
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_material = ShaderMaterial.new()
		_material.shader = _shader
		_rect.material = _material
		_rect.color = Color(1.0, 1.0, 1.0, 1.0)
		add_child(_rect)
	elif _material == null or _material.shader != _shader:
		# A re-install after the path moved: one material, never a second.
		_material = ShaderMaterial.new()
		_material.shader = _shader
		_rect.material = _material
	_refusal = ""
	_rect.visible = true
	return apply_type(type_idx)


## Pick the correction. An unknown index REFUSES and keeps the previous type --
## silently clamping would show a player a filter they did not choose.
func apply_type(type_idx: int) -> bool:
	if type_idx < 0 or type_idx >= TYPES.size():
		return _refuse("unknown colour-blind type %d (known: %s)"
			% [type_idx, ", ".join(TYPES)])
	if _material == null:
		return _refuse("the colour-blind filter is not installed")
	_material.set_shader_parameter("filter_type", type_idx)
	_material.set_shader_parameter("strength", 1.0)
	_type = type_idx
	_refusal = ""
	return true


## Take the pass off the screen and drop the material. The node stays so a
## second enable reuses it; the service frees the whole layer when the mode is
## switched off.
func uninstall() -> void:
	if _rect != null and is_instance_valid(_rect):
		_rect.visible = false
		_rect.material = null
	_material = null


func is_active() -> bool:
	return _refusal == "" and _rect != null and is_instance_valid(_rect) \
		and _rect.visible and _material != null


func filter_type() -> int:
	return _type


func type_name() -> String:
	if _type < 0 or _type >= TYPES.size():
		return ""
	return String(TYPES[_type])


## The live shader parameters. A probe reads the material itself, so it can
## never disagree with what the GPU was handed.
func shader_parameters() -> Dictionary:
	if _material == null:
		return {}
	return {
		"filter_type": _material.get_shader_parameter("filter_type"),
		"strength": _material.get_shader_parameter("strength"),
	}


## The drawn pass, or null when the filter was refused / not installed.
func filter_rect() -> ColorRect:
	if _rect != null and is_instance_valid(_rect):
		return _rect
	return null


## Why the filter is not mounted ("" means it is fine).
func last_refusal() -> String:
	return _refusal


func _refuse(reason: String) -> bool:
	_refusal = reason
	if _rect != null and is_instance_valid(_rect):
		_rect.visible = false
	return false
