## test_xss_bbcode.gd - user-supplied text cannot become a BBCode TAG.
##
## Every RichTextLabel in the game has bbcode_enabled = true, so a player name,
## a chat line, an admin kick reason or a command argument that reaches a format
## string unescaped becomes markup: "[color=red]" paints, "[url=...]" links out,
## "[img]" fetches. AGENTS.md documents the law; this asserts it holds in the
## two places that own it.
##
## Two escapers exist (chat_service._escape_bbcode for the service, chat_ui._esc
## for the panel). Both must apply the SAME law -- [ -> [lb] -- because two
## escape laws is how one of them rots. The AGENTS.md prose still says
## "full-width equivalents", which neither uses: [lb] is the bbcode literal
## escape (it renders as a real "["), so the prose is stale, not the code. That
## mismatch is reported, not silently "fixed" here.
##
## Covers:
##   1. The payload table: no tag can survive the service law.
##   2. The panel law is the same transformation (runtime when the UI script
##      loads in script mode, a source leg when it does not).
##   3. Both escapers are WIRED (a dead escaper is not a defence).
##   4. A negative control: the same assertion FAILS on an unescaped format,
##      so leg 1 is not vacuous.
##
## Script mode: ChatService is resolved as an autoload at runtime; chat_ui is
## loaded by path because a preload of a UI script drags its autoloads into the
## parse. Exit 0 = all pass.
extends SceneTree

const CHAT_UI_PATH := "res://ui/components/chat_ui.gd"
const CHAT_SVC_PATH := "res://core/services/chat_service.gd"

## The payloads a player can actually type. Each one would render as live markup
## in a RichTextLabel if it reached a format string unescaped.
const PAYLOADS := [
	"[color=red]pwned[/color]",
	"[url=https://example.invalid]click[/url]",
	"[img]https://example.invalid/x.png[/img]",
	"[font_size=999]huge[/font_size]",
	"[lb]already[/lb]",
	"]orphan[",
	"name[color=yellow]",
]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("  XssBbcode: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  [PASS] %s %s" % [label, detail])
	else:
		_fail += 1
		print("  [FAIL] %s %s" % [label, detail])


## True when every "[" in the text is part of an [lb] marker, i.e. no tag can
## have formed. This is the whole law in one predicate.
func _tag_free(text: String) -> bool:
	var residue := str(text).replace("[lb]", "")
	return not residue.contains("[")


func _run() -> void:
	var chat = root.get_node_or_null("ChatService")
	_ok(chat != null, "ChatService present (the service escaper lives there)")
	if chat == null:
		return

	# -- 1. The payload table through the service law.
	var leaks: Array = []
	for payload in PAYLOADS:
		var escaped: String = chat._escape_bbcode(str(payload))
		if not _tag_free(escaped):
			leaks.append("%s -> %s" % [str(payload), escaped])
	_ok(leaks.is_empty(), "no payload can form a BBCode tag", str(leaks))

	# -- 2. The panel law is the same transformation.
	var chat_ui = load(CHAT_UI_PATH)
	_ok(chat_ui != null, "chat_ui.gd loads", CHAT_UI_PATH)
	if chat_ui != null and chat_ui.has_method("_esc"):
		var disagree: Array = []
		for payload in PAYLOADS:
			var svc: String = chat._escape_bbcode(str(payload))
			var ui: String = chat_ui._esc(str(payload))
			if svc != ui:
				disagree.append("%s: svc=%s ui=%s" % [str(payload), svc, ui])
		_ok(disagree.is_empty(), "the panel escaper applies the SAME law", str(disagree))
		var ui_leaks: Array = []
		for payload in PAYLOADS:
			if not _tag_free(chat_ui._esc(str(payload))):
				ui_leaks.append(str(payload))
		_ok(ui_leaks.is_empty(), "no payload can form a tag through the panel law", str(ui_leaks))
	else:
		# Script mode could not instantiate the UI script: assert the source.
		var src := FileAccess.get_file_as_string(CHAT_UI_PATH)
		_ok(src.contains("replace('[', '[lb]')") or src.contains("replace(\"[\", \"[lb]\")"),
			"SOURCE LEG: the panel escaper carries the [lb] law (script mode could not load it)")

	# -- 3. Both escapers are wired, not dead code.
	var svc_src := FileAccess.get_file_as_string(CHAT_SVC_PATH)
	_ok(svc_src.count("_escape_bbcode(") >= 2,
		"the service escaper has call sites, not just a definition",
		"(%d references)" % svc_src.count("_escape_bbcode("))
	if chat_ui != null or not FileAccess.get_file_as_string(CHAT_UI_PATH).is_empty():
		var ui_src := FileAccess.get_file_as_string(CHAT_UI_PATH)
		var ui_calls := ui_src.count("_esc(")
		_ok(ui_calls >= 3, "the panel escaper has call sites, not just a definition",
			"(%d references)" % ui_calls)

	# -- 4. Negative control: the predicate can say NO. An unescaped format is
	# exactly what this test exists to catch, so it must be caught here.
	var raw := "[color=red]%s[/color]" % str(PAYLOADS[0])
	_ok(not _tag_free(raw), "NEGATIVE CONTROL: an unescaped format is NOT tag-free")
	# The wrapper's own tags are INTENDED, so the law for a formatted line is
	# "the tag count is exactly the wrapper's": the argument added none.
	var safe := "[color=red]%s[/color]" % chat._escape_bbcode(str(PAYLOADS[0]))
	_ok(safe.count("[color=") == 1 and safe.count("[/color]") == 1,
		"a formatted line carries ONLY the wrapper's tags",
		"(opens %d, closes %d)" % [safe.count("[color="), safe.count("[/color]")])
	_ok(safe.contains("[lb]color=red"), "the injected tag survives as literal text")
