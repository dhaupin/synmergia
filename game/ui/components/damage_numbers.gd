## DamageNumbers - Floating combat text system
## Shows damage, healing, miss/block/parry with animations
extends CanvasLayer
class_name DamageNumbers
const UIStyles = preload("res://ui/components/ui_styles.gd")


## Singleton
static var instance: DamageNumbers

## Pool of reusable labels
var _label_pool: Array[Label] = []
const POOL_SIZE: int = 50

## Active floating numbers
var _active_numbers: Array[Dictionary] = []
var _to_remove: Array[int] = []

## Settings
var _show_damage: bool = true
var _show_healing: bool = true
var _show_miss: bool = true
var _show_crit: bool = true
## The Accessibility tab's two combat-feedback switches. They live HERE because
## this layer owns the widgets they gate -- the same split HudLayer has for
## `show_fps_counter` -- so there is one owner per switch and no service that
## would have to reach into another node's labels.
var _scale_numbers: bool = true
var _flash_effects: bool = true
## The one crit flash pass, built lazily (a player who never crits never pays
## for a full-screen Control).
var _flash_rect: ColorRect = null
## Base glyph size. The record is resolved in `_ready` because a script-load
## initializer runs before DataService has read `data/balance/`.
var _font_size: int = 0
var _float_distance: float = 80.0
var _float_duration: float = 1.5

func _ready() -> void:
	instance = self
	layer = 20
	if _font_size <= 0:
		_font_size = UIStyles.font_rung("title")
	_init_pool()
	_apply_account_settings()
	# No number is in flight at boot: the layer idles with process off and
	# wakes in show_damage (the first append), then sleeps again when the
	# last glyph is retired.
	set_process(false)
	var pc := get_node_or_null("/root/PlayerConfig")
	if pc != null and pc.has_signal("setting_changed") \
			and not pc.setting_changed.is_connected(_on_account_setting_changed):
		pc.setting_changed.connect(_on_account_setting_changed)


## The player's display toggle. `_show_damage` / `_show_healing` / `_show_miss`
## were authored flags with no reader of the account setting, so the "Show
## Damage Numbers" switch was a dead write: turning it off hid nothing. The
## flags stay the gate the public API reads; this is their one writer.
func _apply_account_settings() -> void:
	var pc := get_node_or_null("/root/PlayerConfig")
	if pc == null or not pc.has_method("get_account_setting"):
		return
	var show_numbers: bool = bool(pc.get_account_setting("show_damage_numbers", true))
	_show_damage = show_numbers
	_show_healing = show_numbers
	_show_miss = show_numbers
	# "Scale Damage Numbers" and "Flash Effects" were authored switches with no
	# reader at all: a crit grew and shrank whatever the player chose, and the
	# promised crit flash did not exist. Both now read the account row, at boot
	# and live (see the handler below).
	_scale_numbers = bool(pc.get_account_setting("damage_number_scale", true))
	_flash_effects = bool(pc.get_account_setting("flash_effects", true))


func _on_account_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if key == "show_damage_numbers" or key == "damage_number_scale" or key == "flash_effects":
		_apply_account_settings()

func _init_pool() -> void:
	for i in range(POOL_SIZE):
		var label := Label.new()
		label.name = "DamageNumber_%d" % i
		_style_pooled_label(label)
		add_child(label)
		_label_pool.append(label)

func _get_pooled_label() -> Label:
	for label in _label_pool:
		if not label.visible:
			return label

	# Pool exhausted, create new one. It must be dressed like the pool (the old
	# extra skipped the damage font, so a busy frame drew a second typeface).
	var label := Label.new()
	label.name = "DamageNumber_Extra_%d" % _label_pool.size()
	_style_pooled_label(label)
	add_child(label)
	_label_pool.append(label)
	return label


## The one dress for a pooled label. `_init_pool` and an exhausted pool both go
## through it so an extra can never look unlike the fifty.
func _style_pooled_label(label: Label) -> void:
	label.visible = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", _font_size)
	var dmg_font: Font = UIStyles.get_damage_font()
	if dmg_font != null:
		label.add_theme_font_override("font", dmg_font)


## The crit rung: 1.5x the authored size, or the authored size when the player
## turned scaling off (the crit still reads through colour and the prefix).
func _crit_font_size() -> int:
	return int(_font_size * 1.5) if _scale_numbers else _font_size


## The one spawn-style law. Every spawn states its size, so a reused label can
## never keep a crit's size for the plain hit that follows it.
func _apply_spawn_style(label: Label, is_crit: bool) -> void:
	label.add_theme_font_size_override("font_size", _crit_font_size() if is_crit else _font_size)
	label.modulate = Color.WHITE


## The pool is the bound, not a hint. The old code grew the label list without a
## cap, so a burst of AoE numbers allocated labels that never came back. The
## OLDEST number is retired first, the same rule the fade uses.
const MAX_ACTIVE: int = POOL_SIZE


func _cap_active() -> void:
	while _active_numbers.size() >= MAX_ACTIVE:
		_retire(_active_numbers[0])


## Retire one float: the number and its crit shadow leave together. The shadow
## used to be queue_freed at the end while still opaque, so a crit turned into a
## black glyph in its last frames.
func _retire(anim: Dictionary) -> void:
	var label = anim.get("label")
	if label != null and is_instance_valid(label):
		label.visible = false
	if anim.has("outline") and is_instance_valid(anim.outline):
		anim.outline.visible = false
		anim.outline.queue_free()
	_active_numbers.erase(anim)
	if _active_numbers.is_empty():
		set_process(false)

## ============================================================================
## PUBLIC API
## ============================================================================

## School ink lives in the ONE palette (`UIStyles.SCHOOL_COLOR_KEYS`, read
## through `UIStyles.school_color`). This file kept its own four-key table of
## raw literals, so every school the table did not name -- fire, frost,
## lightning, poison, arcane, holy, shadow -- drew the physical red.
## Crits override with hot orange so a crit pops even inside a sea of
## same-school numbers. The hue is the palette's `crit` entry: the number and the
## screen tint it raises are written from one value.
const CRIT_PREFIX := "CRIT! "


## The crit ink. A function, not a const, so the palette stays the owner (a
## const would freeze a copy of a colour the theme may retune).
static func crit_color() -> Color:
	return UIStyles.result_color("crit")

func show_damage(target: Node3D, amount: int, is_crit: bool = false, damage_type: String = "physical") -> void:
	if not _show_damage or not is_instance_valid(target):
		return
	if is_crit and not _show_crit:
		return

	var color: Color = UIStyles.school_color(damage_type)
	if is_crit:
		color = crit_color()

	var text := "%s%d" % [CRIT_PREFIX if is_crit else "", amount]
	_spawn_number(target, text, color, is_crit, damage_type)

func show_heal(target: Node3D, amount: int, is_crit: bool = false) -> void:
	if not _show_healing or not is_instance_valid(target):
		return

	var color := UIStyles.COLORS.success
	if is_crit:
		color = UIStyles.result_color("heal_crit")

	var text := "+%d" % amount
	_spawn_number(target, text, color, is_crit, "Heal")

## A whiff or a block over the defender. `amount` is the number the outcome
## really moved (a block's soak, or the chip that got through); 0 draws the bare
## label, which is what a miss means. The number is APPENDED to the label but
## the colour is still resolved from the bare label, so "Block 9" keeps the
## block blue: measured before this fix, the block float drew the bare word
## `Block` while every landed hit drew its amount.
func show_miss(target: Node3D, miss_type: String = "Miss", amount: int = 0) -> void:
	if not _show_miss or not is_instance_valid(target):
		return

	_spawn_number(target, miss_text(miss_type, amount), miss_color(miss_type), false, "Miss")


## The ONE words for a miss label: the label alone when there is no number to
## show, `<label> <n>` when there is. Static so a gate can pin the law without a
## camera (a float with no camera draws nothing).
static func miss_text(label: String, amount: int = 0) -> String:
	return label if amount <= 0 else "%s %d" % [label, amount]


## The palette entry for a miss label, keyed by the LABEL -- never by the drawn
## text, or a numbered block would fall through to the grey fallback. The words
## and their inks live in ONE map (`UIStyles.RESULT_COLOR_KEYS`); this file kept
## its own five raw literals, the same drift the school inks had.
static func miss_color(label: String) -> Color:
	return UIStyles.result_color(label)

## A blow a ward ate. The ink is the palette's `absorb` entry, not a literal:
## an absorb is a combat result like a school is, so it has one owner.
func show_absorb(target: Node3D, amount: int) -> void:
	if not is_instance_valid(target) or amount <= 0:
		return
	_spawn_number(target, "Absorb %d" % amount, UIStyles.result_color("absorb"), false, "Absorb")

## Floating reward/text notice over a target (XP gains, level-ups,
## reputation, "+5 Gold", etc). Reuses the damage-number pool and float
## animation; num_type is only metadata on the animation.
func show_text(target: Node3D, text: String, color: Color) -> void:
	if not is_instance_valid(target) or text.is_empty():
		return
	_spawn_number(target, text, color, false, "Reward")

func set_show_damage(show: bool) -> void:
	_show_damage = show

func set_show_healing(show: bool) -> void:
	_show_healing = show

func set_show_miss(show: bool) -> void:
	_show_miss = show

func set_show_crit(show: bool) -> void:
	_show_crit = show

## ============================================================================
## PRIVATE
## ============================================================================

func _spawn_number(target: Node3D, text: String, color: Color, is_crit: bool, num_type: String) -> void:
	# A blow with no camera has no screen point: the old code dereferenced a null
	# camera, which is one engine error per hit on a scene between cameras. A
	# body BEHIND the camera unprojects to a mirrored point, so its number would
	# float over the world in front of the player -- that draws nothing either.
	var viewport := get_viewport()
	if viewport == null:
		return
	var camera := viewport.get_camera_3d()
	if camera == null or camera.is_position_behind(target.global_position):
		return

	_cap_active()
	var label := _get_pooled_label()
	label.text = text
	label.add_theme_color_override("font_color", color)
	_apply_spawn_style(label, is_crit)
	label.visible = true

	# Position at target's screen position with random offset
	var screen_pos := camera.unproject_position(target.global_position)

	var offset_x := randf_range(-30, 30)
	var offset_y := randf_range(-20, 20)

	label.global_position = screen_pos + Vector2(offset_x, offset_y)

	# Animation data
	var anim_data := {
		"label": label,
		"start_pos": label.global_position,
		"end_pos": label.global_position + Vector2(0, -_float_distance),
		"start_time": Time.get_ticks_msec() / 1000.0,
		"duration": _float_duration,
		"color": color,
		"is_crit": is_crit,
		"scale": 1.5 if (is_crit and _scale_numbers) else 1.0,
		"type": num_type
	}

	_active_numbers.append(anim_data)
	if not is_processing():
		set_process(true)

	# Crit effects. The growth is gated by "Scale Damage Numbers": off means the
	# crit still reads as a crit (colour + outline + prefix) at the authored rung,
	# which is exactly what a player who turned scaling off asked for.
	if is_crit:
		# Add outline effect. It is a shadow BEHIND the number (a later sibling
		# would draw over the glyph), and it fades with the number below.
		var outline := Label.new()
		outline.text = text
		outline.add_theme_font_size_override("font_size", _crit_font_size())
		var outline_ink: Color = UIStyles.COLORS.shadow
		outline_ink.a = 0.8
		outline.add_theme_color_override("font_color", outline_ink)
		outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outline.z_index = -1
		outline.global_position = label.global_position + Vector2(2, 2)
		add_child(outline)
		anim_data["outline"] = outline
		_flash_screen()

func _process(delta: float) -> void:
	if _active_numbers.is_empty():
		return
	var current_time: float = Time.get_ticks_msec() / 1000.0
	_to_remove.clear()

	for i in range(_active_numbers.size()):
		var anim := _active_numbers[i]
		var elapsed: float = current_time - anim.start_time
		var progress: float = elapsed / anim.duration

		if progress >= 1.0:
			_to_remove.append(i)
			continue

		var label: Label = anim.label
		if not is_instance_valid(label):
			_to_remove.append(i)
			continue

		# Ease out animation
		var eased: float = 1.0 - pow(1.0 - progress, 3)

		# Position
		var pos: Vector2 = anim.start_pos.lerp(anim.end_pos, eased)
		label.global_position = pos

		# Fade out. A theme override is a map mutation plus a theme-changed
		# notification, so writing one per number per frame re-resolved the
		# label's whole theme 60x a second; modulate.a is a plain property.
		label.modulate = Color(1.0, 1.0, 1.0, 1.0 - progress)

		# Update outline if crit. It carries the number's alpha: a shadow that
		# kept its own opacity outlived the glyph it belongs to.
		if anim.has("outline") and is_instance_valid(anim.outline):
			anim.outline.global_position = pos + Vector2(2, 2)
			anim.outline.modulate = label.modulate

		# Scale for crit. The size is an int, so it only changes a few times
		# per animation -- cache it and skip the redundant overrides.
		if anim.is_crit and _scale_numbers:
			var scale: float = anim.scale * (1.0 - progress * 0.3)
			var size := int(_font_size * scale)
			if size != int(anim.get("size", 0)):
				anim["size"] = size
				label.add_theme_font_size_override("font_size", size)
				if anim.has("outline") and is_instance_valid(anim.outline):
					anim.outline.add_theme_font_size_override("font_size", size)

	# Remove finished animations (reverse order to maintain indices)
	_to_remove.reverse()
	for i in _to_remove:
		_retire(_active_numbers[i])

## --- the crit screen flash (the Accessibility tab's "Flash Effects") ------
##
## "Enable screen flash on crit/damage" was authored in the Accessibility tab
## with NOTHING to gate: the effect it names did not exist, so the switch was a
## dead write and the promise was never delivered. This is that effect, owned by
## the layer that already draws the crit (so the number and its flash can never
## land apart).
##
## It is a tint, never a strobe: 0.12 alpha at the peak, a 0.24 s round trip.
## Reduce motion skips it entirely -- a flash cannot be "sped up out of the way",
## the same reason the loading spinner never starts under that setting.
const FLASH_PEAK_ALPHA := 0.12
const FLASH_RISE_SEC := 0.06
const FLASH_FALL_SEC := 0.18


func _flash_screen() -> void:
	if not _should_flash():
		return
	var rect := _get_flash_rect()
	if rect == null:
		return
	_apply_flash_alpha(0.0)
	rect.visible = true
	# The accessible helper, not a raw tween: reduce motion already skips this
	# effect entirely (see _should_flash), and the helper keeps the one door every
	# other UI animation goes through.
	var tween := UIStyles.create_accessible_tween(self, FLASH_RISE_SEC + FLASH_FALL_SEC)
	tween.tween_method(_apply_flash_alpha, 0.0, FLASH_PEAK_ALPHA, FLASH_RISE_SEC)
	tween.tween_method(_apply_flash_alpha, FLASH_PEAK_ALPHA, 0.0, FLASH_FALL_SEC)
	tween.tween_callback(func() -> void:
		if is_instance_valid(_flash_rect):
			_flash_rect.visible = false)


func _should_flash() -> bool:
	if not _flash_effects:
		return false
	if UIStyles.is_reduce_motion_enabled():
		return false
	return is_inside_tree()


## A plain colour write, never a theme override: an override on a per-frame fade
## re-resolves the node's whole theme (the lesson `test_damage_numbers_fade`
## pins for the numbers themselves).
func _apply_flash_alpha(alpha: float) -> void:
	if _flash_rect == null or not is_instance_valid(_flash_rect):
		return
	var ink := crit_color()
	_flash_rect.color = Color(ink.r, ink.g, ink.b, clampf(alpha, 0.0, 1.0))


## The flash pass, or null when it has never been built (flash effects off).
func flash_rect() -> ColorRect:
	if _flash_rect != null and is_instance_valid(_flash_rect):
		return _flash_rect
	return null


func _get_flash_rect() -> ColorRect:
	if _flash_rect != null and is_instance_valid(_flash_rect):
		return _flash_rect
	_flash_rect = ColorRect.new()
	_flash_rect.name = "CritFlash"
	# A screen tint is never a surface: a full-screen Control that swallowed
	# clicks would break the HUD under it.
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var ink := crit_color()
	_flash_rect.color = Color(ink.r, ink.g, ink.b, 0.0)
	_flash_rect.visible = false
	add_child(_flash_rect)
	return _flash_rect


func clear_all() -> void:
	for anim in _active_numbers.duplicate():
		_retire(anim)
