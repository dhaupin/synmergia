## test_chat_settings - the Gameplay/Social tab's chat keys were dead writes.
##
## The panel authored chat_font_size, chat_opacity, chat_timestamps, chat_sounds,
## profanity_filter and seven per-channel "Show X Channel" rows. Nothing read
## any of them: the transcript rendered at one size forever, kept its hardcoded
## 0.9 alpha, never prefixed a timestamp, never clicked, never masked a word,
## and never hid a channel.
##
## Every leg flips the setting and asserts the DOCK moved, on the real
## instantiated control:
##   1. FONT     - chat_font_size lands as the transcript's font size, and the
##                 one UI text scale multiplies it exactly once.
##   2. OPACITY  - chat_opacity lands on the transcript BACKDROP's alpha, and
##                 the text stays opaque (the setting must not fade the words).
##   3. STAMPS   - 0 / 12h / 24h render no prefix / an AM-PM clock / [HH:MM],
##                 and a rendered line actually carries it.
##   4. SOUND    - chat_sounds gates the one sound path (the send itself is
##                 proved separately: no audio device exists headless).
##   5. PROFANITY- the display mask changes only what is printed; off is
##                 untouched.
##   6. CHANNELS - a channel toggled off does not render and does not tick the
##                 unread count; its neighbours still do; an absent toggle is
##                 not an off switch.
##
## Every write uses save=false so a test run cannot leave a dirty account.
##
##   sh ./scripts/godot_test_runner.sh test_chat_settings -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const ChatUIScript = preload("res://ui/components/chat_ui.gd")
const ChatSvcScript = preload("res://core/services/chat_service.gd")

## The authored default channel record, restored on the way out.
const DEFAULT_TOGGLES := {
	"global": true, "zone": true, "party": true, "guild": true,
	"whisper": true, "trade": true, "system": true,
}

var _pass := 0
var _fail := 0
var _pc: Node = null
var _svc: Node = null
var _chat: Control = null


func _initialize() -> void:
	print("=== CHAT SETTINGS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_svc = root.get_node_or_null("ChatService")
	_ok("PlayerConfig autoload present", _pc != null)
	_ok("ChatService autoload present", _svc != null)
	if _pc == null or _svc == null:
		_finish()
		return
	# A known baseline before the dock boots, so every leg starts from the
	# same transcript instead of whatever the last run left behind.
	_write("ui_text_scale", 1.0)
	_write("chat_font_size", 14)
	_write("chat_opacity", 0.9)
	_write("chat_timestamps", 0)
	_write("chat_sounds", true)
	_write("profanity_filter", false)
	_write("channel_toggles", DEFAULT_TOGGLES.duplicate(true))

	_chat = ChatUIScript.new()
	root.add_child(_chat)
	await process_frame
	await process_frame
	_ok("the chat dock instantiates", _chat != null and is_instance_valid(_chat))
	if _chat == null:
		_finish()
		return
	await _test_font()
	await _test_opacity()
	await _test_timestamps()
	await _test_sounds()
	await _test_profanity()
	await _test_channel_toggles()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


func _history() -> RichTextLabel:
	return _chat.get("_chat_history") as RichTextLabel


func _font_size() -> int:
	return _history().get_theme_font_size("default_font_size")


func _backdrop() -> StyleBoxFlat:
	return _history().get_theme_stylebox("normal") as StyleBoxFlat


## chat_font_size is the player's rung; UIStyles.get_text_scale() is the one
## multiplier every panel shares. Reading the theme's CURRENT size and
## multiplying it (what the old accessibility pass did) compounds on every
## broadcast, so the second leg re-reads the same value instead.
func _test_font() -> void:
	print("--- chat_font_size -> the transcript ---")
	_write("chat_font_size", 20)
	await process_frame
	_ok("a larger chat font is applied", _font_size() == 20, "size=%d" % _font_size())
	_write("chat_font_size", 10)
	await process_frame
	_ok("a smaller one follows immediately", _font_size() == 10, "size=%d" % _font_size())

	_write("chat_font_size", 16)
	_write("ui_text_scale", 1.25)
	await process_frame
	_ok("the one UI text scale multiplies it once", _font_size() == 20, "size=%d" % _font_size())
	_write("ui_text_scale", 1.0)
	_write("chat_font_size", 14)
	await process_frame
	_ok("and comes back off cleanly", _font_size() == 14, "size=%d" % _font_size())


## Opacity is the BACKDROP, not the text. A modulate on the label would fade
## the words the player opened the panel to read.
func _test_opacity() -> void:
	print("--- chat_opacity -> the transcript backdrop ---")
	_write("chat_opacity", 0.4)
	await process_frame
	var sb := _backdrop()
	_ok("the transcript carries a backdrop", sb != null)
	if sb == null:
		return
	_ok("its alpha follows chat_opacity", absf(sb.bg_color.a - 0.4) < 0.001,
		"alpha=%.3f" % sb.bg_color.a)
	_ok("the text itself stays opaque", absf(_history().modulate.a - 1.0) < 0.001,
		"modulate.a=%.3f" % _history().modulate.a)
	_write("chat_opacity", 1.0)
	await process_frame
	_ok("a fully opaque setting applies", absf(_backdrop().bg_color.a - 1.0) < 0.001)


## 0 off, 1 twelve-hour, 2 twenty-four hour. The prefix sits outside the
## channel's BBCode colour span, so it must survive into the parsed line.
func _test_timestamps() -> void:
	print("--- chat_timestamps -> every rendered line ---")
	_write("chat_timestamps", 0)
	await process_frame
	_ok("off renders no prefix", str(_chat.call("_timestamp_prefix")) == "")

	_write("chat_timestamps", 2)
	await process_frame
	var stamp24 := str(_chat.call("_timestamp_prefix"))
	var rx := RegEx.new()
	rx.compile("^\\[\\d\\d:\\d\\d\\] $")
	_ok("24h renders [HH:MM]", rx.search(stamp24) != null, "prefix='%s'" % stamp24)

	_write("chat_timestamps", 1)
	await process_frame
	var stamp12 := str(_chat.call("_timestamp_prefix"))
	_ok("12h renders an AM/PM clock",
		stamp12.ends_with("AM] ") or stamp12.ends_with("PM] "), "prefix='%s'" % stamp12)

	# The helper existing is not the setting being read; a rendered line is.
	_write("chat_timestamps", 2)
	await process_frame
	_chat.call("add_message", "npc_witness", ChatSvcScript.Channel.PARTY, "the gate is open")
	await process_frame
	var rendered := _history().get_parsed_text()
	_ok("a rendered line actually carries the stamp",
		rendered.contains(stamp24) and rendered.contains("the gate is open"),
		"parsed='%s'" % rendered.replace("\n", "\\n"))


## A headless run has no audio device, so the honest receipt is the GATE the
## sound path reads -- not a claim that a speaker made noise.
func _test_sounds() -> void:
	print("--- chat_sounds -> the received-line click ---")
	_write("chat_sounds", false)
	await process_frame
	_ok("the chat sound is off", not bool(_chat.call("_should_play_chat_sound")))
	_write("chat_sounds", true)
	await process_frame
	_ok("and back on", bool(_chat.call("_should_play_chat_sound")))
	_ok("a sound name exists for it", str(ChatUIScript.CHAT_NOTIFY_SOUND) != "",
		"sound=%s" % str(ChatUIScript.CHAT_NOTIFY_SOUND))


## The word list is the one the service already loads; this leg injects it
## directly so the mask is proved without a user:// config file.
func _test_profanity() -> void:
	print("--- profanity_filter -> the DISPLAY mask ---")
	_svc.set("_profanity_list", ["damn"])
	_write("profanity_filter", false)
	await process_frame
	var kept: String = _svc.call("filter_for_display", "damn wolf", false)
	_ok("off leaves the word alone", kept == "damn wolf", "'%s'" % kept)
	var masked: String = _svc.call("filter_for_display", "damn wolf", true)
	_ok("on masks it", masked == "**** wolf", "'%s'" % masked)

	_write("profanity_filter", true)
	await process_frame
	_chat.call("add_message", "npc_witness", ChatSvcScript.Channel.GUILD, "damn wolf")
	await process_frame
	var rendered := _history().get_parsed_text()
	_ok("the transcript prints the mask", rendered.contains("**** wolf"),
		"parsed='%s'" % rendered.replace("\n", "\\n"))
	# The mask is the DOCK's display leg, not the formatter's: the message the
	# service routes is still composed verbatim, so nothing downstream (history,
	# receipts, other viewers) ever sees a rewritten line.
	var raw_line: String = _svc.call("format_message", "npc_witness",
		ChatSvcScript.Channel.GUILD, "damn wolf", "npc_witness")
	_ok("the routing formatter leaves the message verbatim",
		raw_line.contains("damn wolf"), "line='%s'" % raw_line)


## A channel switched off must not render AND must not tick the unread count
## on the collapsed bar -- a hidden line the player never saw is not unread.
func _test_channel_toggles() -> void:
	print("--- channel_toggles -> the transcript filter ---")
	var toggles := DEFAULT_TOGGLES.duplicate(true)
	toggles["zone"] = false
	_write("channel_toggles", toggles)
	await process_frame

	var before_count := _history().get_paragraph_count()
	var before_unread := int(_chat.get("_unread"))
	_chat.call("add_message", "npc_witness", ChatSvcScript.Channel.ZONE, "hidden zone line")
	await process_frame
	_ok("a toggled-off channel does not render",
		_history().get_paragraph_count() == before_count,
		"%d -> %d" % [before_count, _history().get_paragraph_count()])
	_ok("and does not tick the unread count",
		int(_chat.get("_unread")) == before_unread,
		"%d -> %d" % [before_unread, int(_chat.get("_unread"))])

	_chat.call("add_message", "npc_witness", ChatSvcScript.Channel.PARTY, "visible party line")
	await process_frame
	_ok("its neighbours still render",
		_history().get_paragraph_count() > before_count,
		"%d paragraph(s)" % _history().get_paragraph_count())

	# The negative control: an absent toggle is not an off switch.
	_write("channel_toggles", {})
	await process_frame
	var untoggled_before := _history().get_paragraph_count()
	_chat.call("add_message", "npc_witness", ChatSvcScript.Channel.ZONE, "zone line with no toggle")
	await process_frame
	_ok("a channel the record does not name stays visible",
		_history().get_paragraph_count() > untoggled_before)


func _finish() -> void:
	# Leave the account store and the service clean for whatever runs next.
	if _pc != null:
		_write("chat_font_size", 14)
		_write("chat_opacity", 0.9)
		_write("chat_timestamps", 2)
		_write("chat_sounds", true)
		_write("profanity_filter", true)
		_write("channel_toggles", DEFAULT_TOGGLES.duplicate(true))
		_write("ui_text_scale", 1.0)
	if _svc != null:
		_svc.set("_profanity_list", [])
	if _chat != null and is_instance_valid(_chat):
		_chat.queue_free()
		_chat = null
		await process_frame
	print("=== CHAT SETTINGS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
