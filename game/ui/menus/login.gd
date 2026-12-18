## LoginUI - Account login and register (guest play is RETIRED).
##
## First screen after the splash. Routes to Lobby on success. Two
## modes in one panel:
##  - Login: existing account
##  - Register: create new account (email required, auto-logs-in)
##
## Every ACCOUNT is email-bound; the anonymous guest door is retired. A
## stranger still has a front door: "Continue offline" opens a local profile
## on this machine (no account, no email, nothing leaves the device), which
## round 19 added because a new player could not otherwise play without
## inventing an email. All three paths end at LOBBY.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")


@onready var _username: LineEdit = $Center/Panel/Form/UsernameField
@onready var _password: LineEdit = $Center/Panel/Form/PasswordField
@onready var _display_name: LineEdit = $Center/Panel/Form/DisplayNameField
@onready var _email: LineEdit = $Center/Panel/Form/EmailField
@onready var _error_label: Label = $Center/Panel/Form/ErrorLabel
@onready var _subtitle: Label = $Center/Panel/Form/Subtitle
@onready var _login_btn: Button = $Center/Panel/Form/Buttons/LoginButton
@onready var _register_btn: Button = $Center/Panel/Form/Buttons/RegisterButton
@onready var _offline_btn: Button = $Center/Panel/Form/Buttons/OfflineButton
@onready var _offline_note: Label = $Center/Panel/Form/OfflineNote
@onready var _display_name_row: Control = $Center/Panel/Form/DisplayNameField
@onready var _email_row: Control = $Center/Panel/Form/EmailField
@onready var _display_name_label: Label = $Center/Panel/Form/DisplayNameLabel
@onready var _email_label: Label = $Center/Panel/Form/EmailLabel

enum Mode { LOGIN, REGISTER }
var _mode: int = Mode.LOGIN

func _ready() -> void:
	_login_btn.pressed.connect(_on_login_pressed)
	_register_btn.pressed.connect(_on_register_pressed)
	_offline_btn.pressed.connect(_on_offline_pressed)
	_password.secret = true
	_set_mode(Mode.LOGIN)
	_apply_styles()
	_clear_error()

	# Enter key in text fields submits the form
	_username.text_submitted.connect(_on_username_submitted)
	_password.text_submitted.connect(_on_password_submitted)

	if LoginService:
		LoginService.login_failed.connect(_on_login_failed)
		LoginService.login_succeeded.connect(_on_login_succeeded)

func _apply_styles() -> void:
	if not UIStyles:
		return
	UIStyles.ensure_theme(self)
	# The screen fill is a palette token, never a literal in the scene file.
	var background := get_node_or_null("Background") as ColorRect
	if background != null:
		background.color = UIStyles.COLORS.background_dark
	# One clear hierarchy: sign in is the green primary; creating an account is
	# the gold alternate door; the local profile is a quiet ghost door.
	_login_btn.theme_type_variation = "PrimaryButton"
	_register_btn.theme_type_variation = "GoldButton"
	_offline_btn.theme_type_variation = "GhostButton"
	if _error_label != null:
		_error_label.add_theme_color_override("font_color", UIStyles.COLORS.error)

func _set_mode(mode: int) -> void:
	_mode = mode
	var registering: bool = mode == Mode.REGISTER
	# A visible field needs a visible label: hiding the row used to leave the
	# display-name label alone on screen (sign-in) and the email field labelled
	# only by its placeholder (register).
	_display_name_row.visible = registering
	_email_row.visible = registering
	_display_name_label.visible = registering
	_email_label.visible = registering
	match mode:
		Mode.LOGIN:
			_subtitle.text = "Sign in to continue"
			_login_btn.text = "Login"
			_register_btn.text = "Create Account"
			# The alternate forward door is the gold CTA only in sign-in mode.
			_register_btn.theme_type_variation = "GoldButton"
			UIStyles.apply_accessibility(_login_btn, "Login", "Sign in to your account")
			UIStyles.apply_accessibility(_register_btn, "Create Account", "Create a new account")
		Mode.REGISTER:
			_subtitle.text = "Create your account"
			# "Back to sign in" is a way out, not a second call to action.
			_register_btn.theme_type_variation = "GhostButton"
			# Label in Name (WCAG 2.5.3): the accessible name IS the visible text,
			# because a voice user says what they see -- and the PRD's canonical
			# action name is imperative English ("Create account and enter"), so
			# the button says it too instead of a terse paraphrase. The action
			# lives in the description, which flips with the mode; it used to stay
			# in the sign-in wording while the button created the account.
			_login_btn.text = "Create account and enter"
			_register_btn.text = "Back to sign in"
			UIStyles.apply_accessibility(_login_btn, "Create account and enter", "Create an account and enter the world")
			UIStyles.apply_accessibility(_register_btn, "Back to sign in", "Return to the sign-in form")
	_clear_error()

func _on_login_pressed() -> void:
	# This is the PRIMARY button: "Login" in login mode, "Create account and enter"
	# in register mode. It must do whatever its current label says.
	if UIStyles.is_busy(_login_btn):
		return
	if _mode == Mode.REGISTER:
		_do_register()
		return
	_do_login()

## The offline door: a local profile, stated as such. It does not fill the
## username field, does not create a LoginService account, and does not hide
## what it is -- a player who wanted an account must be able to tell they did
## not get one.
func _on_offline_pressed() -> void:
	if UIStyles.is_busy(_offline_btn):
		return
	if not LoginService:
		_show_error("LoginService unavailable")
		return
	UIStyles.set_busy(_offline_btn, true, "Opening offline profile...")
	await get_tree().process_frame
	var opened := LoginService.enter_offline_profile()
	if UIStyles.is_busy(_offline_btn):
		UIStyles.set_busy(_offline_btn, false)
	if not opened:
		_show_error("Could not open an offline profile")
		return
	if DebugOverlay:
		DebugOverlay.log_click("OfflineButton", "offline", true)

func _on_register_pressed() -> void:
	# This is the SECONDARY button: "Create Account" flips INTO register
	# mode; "Back to sign in" flips back. It never submits a form.
	if _mode == Mode.REGISTER:
		_set_mode(Mode.LOGIN)
		return
	_set_mode(Mode.REGISTER)

func _do_login() -> void:
	var u := _username.text
	var p := _password.text
	if u.strip_edges() == "":
		# print removed: print("[LOGIN] LoginButton -> no username, error shown")
		if DebugOverlay:
			DebugOverlay.log_click("LoginButton", "login", false)
		_show_error("Enter a username")
		return
	if not LoginService:
		if DebugOverlay:
			DebugOverlay.log_click("LoginButton", "login", false)
		_show_error("LoginService unavailable")
		return
	# The service is SYNCHRONOUS (password derivation + a rollup rebuild), so
	# the work blocks the frame it runs in. Yield one frame first: a label set
	# and then blocked in the same frame never paints, and a frozen button
	# reads as "nothing happened" -- which is what makes people click twice.
	UIStyles.set_busy(_login_btn, true, "Signing in...")
	await get_tree().process_frame
	LoginService.login(u, p)
	# login_succeeded/login_failed clear the state; a silent false must not
	# leave the button disabled forever.
	if UIStyles.is_busy(_login_btn):
		UIStyles.set_busy(_login_btn, false)
	if DebugOverlay:
		DebugOverlay.log_click("LoginButton", "login", true)

func _do_register() -> void:
	var u := _username.text
	var p := _password.text
	var dn := _display_name.text if _display_name else ""
	var em := _email.text if _email else ""
	if u.strip_edges() == "":
		if DebugOverlay:
			DebugOverlay.log_click("RegisterButton", "register", false)
		_show_error("Enter a username")
		return
	if p.length() < 6:
		if DebugOverlay:
			DebugOverlay.log_click("RegisterButton", "register", false)
		_show_error("Password must be at least 6 characters")
		return
	if em.strip_edges() == "":
		if DebugOverlay:
			DebugOverlay.log_click("RegisterButton", "register", false)
		_show_error("Enter an email (required to create an account)")
		return
	if not LoginService:
		if DebugOverlay:
			DebugOverlay.log_click("RegisterButton", "register", false)
		_show_error("LoginService unavailable")
		return
	UIStyles.set_busy(_login_btn, true, "Creating account...")
	await get_tree().process_frame
	LoginService.register(u, p, dn, em)
	if UIStyles.is_busy(_login_btn):
		UIStyles.set_busy(_login_btn, false)
	if DebugOverlay:
		DebugOverlay.log_click("RegisterButton", "register", true)

func _on_login_succeeded(_account_id: String) -> void:
	UIStyles.set_busy(_login_btn, false)
	if GameManager:
		GameManager.change_state(GameManager.GameState.LOBBY)

func _on_login_failed(reason: String) -> void:
	UIStyles.set_busy(_login_btn, false)
	_show_error(reason)

func _show_error(msg: String) -> void:
	if _error_label:
		_error_label.text = msg
		_error_label.visible = true
		# A refusal is spoken as well as shown: the error line is below the
		# form, and a screen-reader user stays on the field they just left.
		if UIStyles:
			UIStyles.set_live_region(_error_label, UIStyles.LIVE_ASSERTIVE)

func _clear_error() -> void:
	if _error_label:
		_error_label.text = ""
		_error_label.visible = false

func _on_username_submitted(_text: String) -> void:
	_password.grab_focus()

func _on_password_submitted(text: String) -> void:
	if text.strip_edges() == "":
		_show_error("Enter a password")
		return
	_on_login_pressed()

# TAB = focus navigation (accessibility). Former F5/F6 auto-login
# debug hotkeys removed: they fired real account actions from any
# scene and collided with the Settings keybind UI. Headless tests
# drive the buttons directly.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_TAB:
				# Focus cycling lives on A11yService (one implementation
				# for every menu; prd-accessibility.md sec 8 disposition).
				# `shift_pressed`, and a step the service made is consumed
				# so the engine does not move again (see main_menu.gd).
				var vp := get_viewport()
				var before := vp.gui_get_focus_owner()
				if event.shift_pressed:
					A11yService.focus_prev()
				else:
					A11yService.focus_next()
				if vp.gui_get_focus_owner() != before:
					vp.set_input_as_handled()
