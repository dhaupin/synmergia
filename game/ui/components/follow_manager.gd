## FollowManager - UI for showing follow status and controls
## Displays who you're following and offers cancel option
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")

# NOTE: FollowService is an autoload. The old `const FollowService = preload(...)`
# here shadowed the autoload with the script resource, so signal connections
# targeted the script (where signals don't exist) instead of the instance.

@onready var container: VBoxContainer = get_node_or_null("Panel/VBox")
@onready var target_label: Label = get_node_or_null("Panel/VBox/TargetLabel")
@onready var distance_label: Label = get_node_or_null("Panel/VBox/DistanceLabel")
@onready var cue_label: Label = get_node_or_null("Panel/VBox/CueLabel")
@onready var state_label: Label = get_node_or_null("Panel/VBox/StateLabel")
@onready var cancel_btn: Button = get_node_or_null("Panel/VBox/CancelButton")

var _is_visible: bool = false
var _is_following: bool = false
## The last position the service reported for the leader. Vector3.INF means
## "none yet", the same sentinel FollowService.get_target_position answers.
var _last_target_position: Vector3 = Vector3.INF
## What the strip last wrote: the distance line holds a text and an ink alarm,
## and the cue holds its words. The per-frame read below writes only a changed
## value, so a settled strip costs one read and no theme mutation.
var _distance_words: String = ""
var _distance_warning: int = -1
var _cue_words_shown: String = ""

## The eight compass points, clockwise from north (0 = north, positive =
## east). One table, read by `compass_point`, so the strip cannot drift from
## the instrument.
const COMPASS_POINTS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
## The strip's own box: a narrow column centred near the top of the screen. It
## clamps to the live canvas so a long leader name cannot push the box past a
## phone edge, and the Stop button takes the live tap floor (round 125).
const STRIP_W: float = 300.0
const STRIP_TOP: float = 120.0
const BUTTON_MIN_H: float = 36.0

func _ready() -> void:
	visible = false
	# A full-rect overlay must never eat a click aimed at the HUD: the panel
	# and the button inside it still receive their own input.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if get_parent() is Control or get_parent() is Window:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_rows()
	_ensure_cue_row()
	_style_rows()
	_fit_strip()
	set_process(false)
	if cancel_btn != null and not cancel_btn.pressed.is_connected(_on_cancel_pressed):
		cancel_btn.pressed.connect(_on_cancel_pressed)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)

	# Connect to FollowService signals
	if FollowService:
		FollowService.follow_started.connect(_on_follow_started)
		FollowService.follow_cancelled.connect(_on_follow_cancelled)
		FollowService.follow_state_changed.connect(_on_follow_state_changed)
		FollowService.follow_target_moved.connect(_on_target_moved)


func _on_viewport_size_changed() -> void:
	_fit_strip()


## Type rungs, palette ink and spoken names for every row the strip owns, and
## the button's variation, focus ring and live tap floor. Styling lives here
## so a scene-supplied row and a built row look the same.
func _style_rows() -> void:
	var panel_style := UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border_highlight, 1, "md", "md")
	var panel: Control = container.get_parent() as Control if container != null else null
	if panel is PanelContainer:
		(panel as PanelContainer).add_theme_stylebox_override("panel", panel_style)
		panel.offset_top = STRIP_TOP
	if target_label != null:
		UIStyles.apply_font_rung(target_label, "body")
		target_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
		target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		target_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIStyles.apply_accessibility(target_label, "Following",
			"Who you are following. The distance, direction and status rows update as you walk.",
			Control.FOCUS_NONE)
	if distance_label != null:
		UIStyles.apply_font_rung(distance_label, "small")
		distance_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		UIStyles.apply_accessibility(distance_label, "Distance to leader",
			"How far you are from the leader, out of the follow range.", Control.FOCUS_NONE)
	if cue_label != null:
		UIStyles.apply_font_rung(cue_label, "small")
		cue_label.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	if state_label != null:
		UIStyles.apply_font_rung(state_label, "small")
		state_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		UIStyles.apply_accessibility(state_label, "Follow status",
			"Your follow status: following, catching up, or not following.", Control.FOCUS_NONE)
	if cancel_btn != null:
		if cancel_btn.theme_type_variation == "":
			cancel_btn.theme_type_variation = "GhostButton"
		cancel_btn.focus_mode = Control.FOCUS_ALL
		cancel_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		UIStyles.apply_accessibility(cancel_btn, "Stop Following",
			"End the follow and walk on your own again.")


## Clamp the strip to the live canvas and re-read the finger floor for the
## Stop button. A strip built on a small boot glass kept a giant button after
## the window grew back to 1280x720.
func _fit_strip() -> void:
	if container == null or not is_instance_valid(container):
		return
	var panel := container.get_parent() as Control
	if panel == null:
		return
	var vp_size := get_viewport_rect().size
	if vp_size.x < 1.0 or vp_size.y < 1.0:
		return
	var gap: float = float(UIStyles.space("md"))
	panel.offset_top = STRIP_TOP
	panel.custom_minimum_size.x = clampf(vp_size.x - 2.0 * gap, 160.0, STRIP_W)
	if cancel_btn != null and is_instance_valid(cancel_btn):
		cancel_btn.custom_minimum_size.y = maxf(BUTTON_MIN_H, UIStyles.tap_floor())

## hud_layer.tscn places this node bare -- the script and no children -- so
## every row the @onready reads above resolved to null: follow_started raised
## on `target_label.text` before the strip was shown, and the player never saw
## who they followed or a way to stop. Build the rows when the scene has none.
func _ensure_rows() -> void:
	if container != null:
		return
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 120
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "md", "md"))
	add_child(panel)
	container = VBoxContainer.new()
	container.name = "VBox"
	panel.add_child(container)
	target_label = Label.new()
	target_label.name = "TargetLabel"
	container.add_child(target_label)
	distance_label = Label.new()
	distance_label.name = "DistanceLabel"
	container.add_child(distance_label)
	cue_label = Label.new()
	cue_label.name = "CueLabel"
	container.add_child(cue_label)
	state_label = Label.new()
	state_label.name = "StateLabel"
	container.add_child(state_label)
	cancel_btn = Button.new()
	cancel_btn.name = "CancelButton"
	cancel_btn.text = "Stop Following"
	container.add_child(cancel_btn)

## A scene that ships its own rows still needs the cue row: a strip with no
## cue cannot say WHICH WAY the leader stands, which is the one thing a
## follower reads while walking. Added after the distance row, where a player
## already looks.
func _ensure_cue_row() -> void:
	if container == null:
		return
	if cue_label == null or not is_instance_valid(cue_label):
		cue_label = get_node_or_null("Panel/VBox/CueLabel")
	if cue_label != null:
		return
	cue_label = Label.new()
	cue_label.name = "CueLabel"
	var at: int = 0
	if distance_label != null and is_instance_valid(distance_label):
		at = distance_label.get_index() + 1
	container.add_child(cue_label)
	container.move_child(cue_label, clampi(at, 0, container.get_child_count() - 1))

## No hotkey: F belongs to HudHotkeys (friends), and an _input handler here
## ran ahead of it and ate F while following. The strip's Stop Following
## button is the way out.

func _notification(what: int) -> void:
	# Clean up signals when removed from tree
	if what == NOTIFICATION_PREDELETE:
		if FollowService:
			if FollowService.follow_started.is_connected(_on_follow_started):
				FollowService.follow_started.disconnect(_on_follow_started)
			if FollowService.follow_cancelled.is_connected(_on_follow_cancelled):
				FollowService.follow_cancelled.disconnect(_on_follow_cancelled)
			if FollowService.follow_state_changed.is_connected(_on_follow_state_changed):
				FollowService.follow_state_changed.disconnect(_on_follow_state_changed)
			if FollowService.follow_target_moved.is_connected(_on_target_moved):
				FollowService.follow_target_moved.disconnect(_on_target_moved)

func _process(_delta: float) -> void:
	if not _is_visible:
		return

	# Update distance display
	if FollowService and PlayerManager and distance_label != null:
		var my_id := str(PlayerManager.get_local_player_id())
		var distance := FollowService.get_distance_to_target(my_id)
		var range_limit := FollowService.DEFAULT_FOLLOW_RANGE
		var next_words := "Distance: --"
		var warning := -1

		if distance >= 0:
			next_words = "Distance: %.1f / %.1f" % [distance, range_limit]
			# Warning color if getting close to limit
			warning = 1 if distance > range_limit * 0.8 else 0

		if next_words != _distance_words:
			_distance_words = next_words
			distance_label.text = next_words
		if warning >= 0 and warning != _distance_warning:
			_distance_warning = warning
			distance_label.add_theme_color_override("font_color",
				UIStyles.COLORS.warning if warning == 1 else UIStyles.COLORS.text_secondary)

		# WHICH WAY the leader is. The service reports a moved target and the
		# cue repaints on that frame; this per-frame read keeps the bearing
		# honest when the FOLLOWER moves and the leader does not.
		_refresh_cue(my_id)

func _on_follow_started(follower_id: String, target_id: String) -> void:
	if not PlayerManager:
		return

	var my_id := str(PlayerManager.get_local_player_id())
	if follower_id != my_id:
		return

	# Show UI. The name comes from the entity's own display name when it has
	# one; the raw id is only a fallback for a body with no name registered.
	var who := _leader_name(target_id)
	target_label.text = "Following: %s" % who
	UIStyles.apply_accessibility(target_label, "Following %s" % who,
		"You are following this leader. Distance and direction update as you walk.",
		Control.FOCUS_NONE)
	_update_state_label(FollowService.FollowState.IDLE)
	_fit_strip()
	_distance_words = ""
	_distance_warning = -1
	_cue_words_shown = ""
	visible = true
	_is_visible = true
	_is_following = true
	set_process(true)


## The leader's display name from the entity registry, else the id itself (a
## probe or a body the registry has no name for). Never invents a name.
func _leader_name(target_id: String) -> String:
	var tree := get_tree()
	if tree != null:
		var es := tree.root.get_node_or_null("EntityService")
		if es != null and es.has_method("get_entity"):
			var e = es.call("get_entity", target_id)
			if e != null and is_instance_valid(e) and "display_name" in e:
				var words := str(e.get("display_name")).strip_edges()
				if words != "":
					return words
	return target_id

func _on_follow_cancelled(follower_id: String, target_id: String, reason: String) -> void:
	if not PlayerManager:
		return

	var my_id := str(PlayerManager.get_local_player_id())
	if follower_id != my_id:
		return

	# Hide UI
	visible = false
	_is_visible = false
	_is_following = false
	set_process(false)

	# Show notification
	if NotificationService:
		NotificationService.notify(
			NotificationService.NotificationType.INFO,
			"Stopped following: %s (%s)" % [target_id, reason],
			"FollowService",
			"follow_cancelled:%s" % follower_id,
			{"reason": reason}
		)

func _on_follow_state_changed(follower_id: String, old_state: int, new_state: int) -> void:
	if not PlayerManager:
		return

	var my_id := str(PlayerManager.get_local_player_id())
	if follower_id != my_id:
		return

	_update_state_label(new_state)

## The leader moved. The strip's one job here is the direction cue, repainted
## on the frame the service reports, so a following player can steer instead
## of guessing which way the leader went.
func _on_target_moved(follower_id: String, target_position: Vector3) -> void:
	if not PlayerManager:
		return
	var my_id := str(PlayerManager.get_local_player_id())
	if follower_id != my_id:
		return
	_last_target_position = target_position
	_paint_cue(target_position)

## Repaint the cue from the SERVICE's own read, so the strip and the service
## cannot disagree about where the leader stands. A leader the service can no
## longer place leaves the last cue alone: the service cancels the follow
## (and hides the strip) the moment the target is gone.
func _refresh_cue(my_id: String) -> void:
	if cue_label == null or FollowService == null:
		return
	var target_pos: Vector3 = FollowService.get_target_position(my_id)
	if target_pos == Vector3.INF:
		return
	_paint_cue(target_pos)

func _paint_cue(target_pos: Vector3) -> void:
	if cue_label == null or PlayerManager == null:
		return
	var body = PlayerManager.local_player
	if body == null or not is_instance_valid(body) or not ("global_position" in body):
		return
	var words: String = cue_words(body.global_position, target_pos, _up_of(body))
	if words == _cue_words_shown:
		return
	_cue_words_shown = words
	cue_label.text = "Direction: %s" % words
	# The cue is READ by a screen reader, not only seen: same words, so the
	# eye and the ear cannot disagree about which way the leader stands.
	# FOCUS_NONE keeps a live readout out of the Tab ring -- it is not a
	# control, and a stop that changes every frame would trap a keyboard user.
	UIStyles.apply_accessibility(cue_label, "Leader %s away" % words,
		"The leader you follow stands %s from you." % words, Control.FOCUS_NONE)

func _update_state_label(state: int) -> void:
	if state_label == null:
		return
	var words: String = _state_words(state)
	state_label.text = words
	state_label.add_theme_color_override("font_color", _state_color(state))
	UIStyles.apply_accessibility(state_label, words,
		"Your follow status: following, catching up, or not following.", Control.FOCUS_NONE)

## EVERY state the follow service can answer, named. A state this build has
## never met still quotes the service's own word, never a placeholder: a strip
## that reads "Unknown" hides the choice the service actually made. The three
## real rungs are IDLE (in range), CATCHING_UP (behind) and DISABLED (no
## follow at all).
func _state_words(state: int) -> String:
	if FollowService == null:
		return "Status: state %d" % state
	match state:
		FollowService.FollowState.IDLE:
			return "Status: Following"
		FollowService.FollowState.CATCHING_UP:
			return "Status: Catching up..."
		FollowService.FollowState.DISABLED:
			return "Status: Not following"
	var names: Array = FollowService.FollowState.keys()
	if state >= 0 and state < names.size():
		return "Status: %s" % str(names[state])
	return "Status: state %d" % state

## The colour is a MEANING, so it comes from the one palette: green while in
## range, amber while catching up, muted otherwise.
func _state_color(state: int) -> Color:
	if FollowService == null:
		return UIStyles.COLORS.text_secondary
	match state:
		FollowService.FollowState.IDLE:
			return UIStyles.COLORS.success
		FollowService.FollowState.CATCHING_UP:
			return UIStyles.COLORS.warning
	return UIStyles.COLORS.text_secondary

## The bearing from `from` to `to` on the tangent plane under `up`, in
## degrees, 0 = north and positive = east. THE SAME law the compass tape and
## the minimap arrow use (`Spherical.tangent_east_north`), so the strip and
## the instrument can never disagree about which way is north.
static func bearing_deg_to(from: Vector3, to: Vector3, up: Vector3 = Vector3.UP) -> float:
	var axis: Vector3 = up.normalized() if up.length_squared() > 0.000001 else Vector3.UP
	var flat: Vector3 = to - from
	flat = flat - axis * flat.dot(axis)
	if flat.length_squared() < 0.000001:
		return 0.0
	var basis: Array[Vector3] = Spherical.tangent_east_north(axis)
	return rad_to_deg(atan2(flat.dot(basis[0]), flat.dot(basis[1])))

## A bearing in degrees as one of the eight compass points.
static func compass_point(bearing: float) -> String:
	var index: int = int(floor(fposmod(fposmod(bearing, 360.0) + 22.5, 360.0) / 45.0))
	return COMPASS_POINTS[index % COMPASS_POINTS.size()]

## What the strip says about where the leader is: the compass point and the
## whole-metre gap, e.g. "NE, 7 m". 0 m at the leader's own feet.
static func cue_words(from: Vector3, to: Vector3, up: Vector3 = Vector3.UP) -> String:
	return "%s, %d m" % [compass_point(bearing_deg_to(from, to, up)), int(roundf(from.distance_to(to)))]

## The surface up under a body: its own planet_up() radial where it has one
## (the compass strip's law), else the world up a flat probe stands on.
static func _up_of(body: Node) -> Vector3:
	if body != null and is_instance_valid(body) and body.has_method("planet_up"):
		var up: Vector3 = body.call("planet_up")
		if up.length_squared() > 0.000001:
			return up.normalized()
	return Vector3.UP

func _on_cancel_pressed() -> void:
	_stop_follow()

func _stop_follow() -> void:
	if FollowService and PlayerManager:
		var my_id := str(PlayerManager.get_local_player_id())
		FollowService.stop_follow(my_id, "cancelled_by_player")

## Check if player is currently following someone
func is_following() -> bool:
	return _is_following
