## test_chat_route_coverage.gd - chat verbs and the doors behind them stay one
## list (T103-SYN-16HN6).
##
## Two chat defects in the last rounds had the same shape: the service answered
## a command (`HousingService.handle_housing_command`, `/placestation`,
## `/removestation`, `/payupkeep`) but `ChatService` never routed it, so the
## typed command did nothing. This gate pins the wiring from the source:
##
##   A. HOUSING ROUTES -- every command arm in
##      `HousingService.handle_housing_command` has a ChatService route that
##      calls `_cmd_housing` with the SAME name, and no ChatService housing
##      route names an arm the service does not handle (a bijection).
##   B. DOCS MATCH THE ROUTES -- every `/command` in `labs/prd-housing.md`'s
##      Commands table is routed by ChatService, and every routed housing
##      command is documented (no undocumented or dead verb).
##   C. MARKET ROUTES -- the four chat market verbs route to handlers that call
##      the service methods they name (`place_offer`, `offers_for`,
##      `withdraw_offer`, `accept_offer`), and those methods exist on
##      `MarketService`.
##
## Run: godot --headless --path . --script res://tests/test_chat_route_coverage.gd

extends SceneTree

const HOUSING_PATH := "res://core/services/housing_service.gd"
const CHAT_PATH := "res://core/services/chat_service.gd"
const MARKET_PATH := "res://core/services/market_service.gd"
const DOCS_REL := "../labs/prd-housing.md"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- CHAT ROUTE COVERAGE: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _sorted_unique(values: Array) -> Array:
	var out: Array = []
	for v in values:
		if not out.has(v):
			out.append(v)
	out.sort()
	return out


func _housing_arms(housing_text: String) -> Array:
	var start := housing_text.find("func handle_housing_command(")
	if start < 0:
		return []
	var stop := housing_text.find("\nfunc _cmd_pay_upkeep(", start)
	if stop < 0:
		return []
	var block := housing_text.substr(start, stop - start)
	var re := RegEx.new()
	re.compile("\n\t\t\"([a-z_]+)\":")
	var arms: Array = []
	for m in re.search_all(block):
		arms.append(m.get_string(1))
	return arms


func _chat_housing_routes(chat_text: String) -> Dictionary:
	var re := RegEx.new()
	re.compile("\"([a-z_]+)\":\n\t\t\treturn _cmd_housing\\(sender_id, \"([a-z_]+)\"")
	var routes: Dictionary = {}
	for m in re.search_all(chat_text):
		routes[m.get_string(1)] = m.get_string(2)
	return routes


func _run() -> void:
	var housing_text := FileAccess.get_file_as_string(HOUSING_PATH)
	var chat_text := FileAccess.get_file_as_string(CHAT_PATH)
	var market_text := FileAccess.get_file_as_string(MARKET_PATH)
	if housing_text == "" or chat_text == "" or market_text == "":
		_fail("core service source could not be read (housing/chat/market)")
		_finish()
		return
	_ok("housing, chat and market service sources read")

	# --- A. housing arms <-> ChatService housing routes ------------------------
	var arms: Array = _housing_arms(housing_text)
	var routes: Dictionary = _chat_housing_routes(chat_text)
	_check(arms.size() >= 12,
		"HousingService.handle_housing_command declares %d command arms" % arms.size(),
		"expected at least 12 housing command arms, found %d: %s" % [arms.size(), str(arms)])
	var missing_routes: Array = []
	var bad_target: Array = []
	for arm in arms:
		if not routes.has(arm):
			missing_routes.append(arm)
		elif str(routes[arm]) != str(arm):
			bad_target.append("%s->%s" % [str(arm), str(routes[arm])])
	_check(missing_routes.is_empty() and bad_target.is_empty(),
		"every HousingService command arm has a ChatService housing route to the same target (%s)" % ", ".join(_sorted_unique(arms)),
		"missing_routes=%s bad_target=%s" % [str(missing_routes), str(bad_target)])
	var dead_routes: Array = []
	for cmd in routes.keys():
		if not arms.has(cmd):
			dead_routes.append(cmd)
	_check(dead_routes.is_empty(),
		"no ChatService housing route calls a command HousingService does not handle",
		"dead routes: %s" % str(dead_routes))

	# --- B. the docs Commands table matches the routes -------------------------
	var docs_path: String = ProjectSettings.globalize_path("res://").path_join(DOCS_REL).simplify_path()
	var docs_text := FileAccess.get_file_as_string(docs_path) if FileAccess.file_exists(docs_path) else ""
	_check(docs_text != "", "labs/prd-housing.md is readable at %s" % docs_path,
		"could not read %s" % docs_path)
	if docs_text != "":
		var doc_re := RegEx.new()
		doc_re.compile("(?m)^\\| `/([a-z_]+)")
		var documented: Array = []
		for m in doc_re.search_all(docs_text):
			documented.append(m.get_string(1))
		documented = _sorted_unique(documented)
		var undocumented: Array = []
		for cmd in routes.keys():
			if not documented.has(cmd):
				undocumented.append(cmd)
		var unrouted: Array = []
		for cmd in documented:
			if not routes.has(cmd):
				unrouted.append(cmd)
		_check(documented.size() >= 12 and undocumented.is_empty() and unrouted.is_empty(),
			"labs/prd-housing.md's Commands table and the ChatService housing routes are the same %d commands" % documented.size(),
			"documented=%s undocumented_routes=%s unrouted_docs=%s" % [str(documented), str(undocumented), str(unrouted)])

	# --- C. market chat verbs call real MarketService methods ------------------
	var market_expected: Dictionary = {
		"marketoffer": "place_offer",
		"marketoffers": "offers_for",
		"marketwithdraw": "withdraw_offer",
		"marketaccept": "accept_offer",
	}
	var market_re := RegEx.new()
	market_re.compile("\"([a-z_]+)\":\n\t\t\treturn _cmd_market_[a-z_]+")
	var market_routed: Array = []
	for m in market_re.search_all(chat_text):
		market_routed.append(m.get_string(1))
	market_routed = _sorted_unique(market_routed)
	var market_verbs: Array = market_expected.keys()
	market_verbs.sort()
	_check(market_routed == market_verbs,
		"ChatService routes the four market chat verbs (%s)" % ", ".join(market_routed),
		"routed=%s expected=%s" % [str(market_routed), str(market_verbs)])
	var missing_handlers: Array = []
	var missing_methods: Array = []
	for verb in market_expected.keys():
		var method := str(market_expected[verb])
		# The handler for the verb must call ms.<method>( in its body.
		var handler := ""
		if verb == "marketoffer":
			handler = "_cmd_market_offer"
		elif verb == "marketoffers":
			handler = "_cmd_market_offers"
		elif verb == "marketwithdraw":
			handler = "_cmd_market_withdraw"
		else:
			handler = "_cmd_market_accept"
		var hstart := chat_text.find("func %s(" % handler)
		if hstart < 0:
			missing_handlers.append(handler)
			continue
		var hend := chat_text.find("\nfunc ", hstart + 1)
		var body := chat_text.substr(hstart, (hend - hstart) if hend > hstart else chat_text.length() - hstart)
		if not body.contains("ms.%s(" % method):
			missing_handlers.append("%s!%s" % [handler, method])
		if not market_text.contains("func %s(" % method):
			missing_methods.append(method)
	_check(missing_handlers.is_empty() and missing_methods.is_empty(),
		"each market chat handler calls its MarketService method and every method exists on the service",
		"bad handlers=%s missing service funcs=%s" % [str(missing_handlers), str(missing_methods)])

	_finish()
