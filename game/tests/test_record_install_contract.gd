## test_record_install_contract.gd - the record-install contract, as a GATE.
##
## The last six rounds (#180 kill curve, #182 storm ladder, #183 vault, #184
## repair pricing, #185 vendor ladder, #181 container catalog) all did the same
## thing: a code-resident value table moved into `core/schemas/*_data.gd` +
## one authored `game/data/**` record + one install point + a refusal that
## keeps the PREVIOUS record rather than inventing a default. That was a habit.
## This file makes it the contract.
##
## Per record (one row in RECORDS, so adding a record is adding a line):
##   1. the schema declares the shape: `install()` + `current()` + a validator
##      (`is_valid()` for a bool, `validate()` for named problems);
##   2. ONE install point: exactly one file under `core/services/` calls
##      `<Class>.install(` / `<Class>` at all;
##   3. the authored record exists, loads, and validates;
##   4. `install(null)` is refused -- the only place a missing record can be
##      refused is the install guard, since a validator needs an instance;
##   5. a MALFORMED record is refused AND leaves the previous record in force
##      (install-on-success only) -- the value read back after the refusal is
##      still the good one;
##   6. exactly ONE authored `.tres` under `res://data` declares that id (a
##      second copy is the drift this contract exists to stop);
##   7. no literal row catalog in the schema (a >= 4-entry Dictionary literal),
##      unless the symbol is named in EXEMPT with a one-line reason.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_record_install_contract -j 1
##
## Exit 0 = every row holds the contract.

extends SceneTree

var _pass := 0
var _fail := 0

## The records this contract governs. `corrupt_prop` + `corrupt_value` is the
## malformation used to prove refusal; a null `corrupt_value` means "clear this
## array" (an empty ladder is always malformed).
const RECORDS := [
	{
		"id": "vault_balance",
		"class": "VaultBalanceData",
		"schema": "res://core/schemas/vault_balance_data.gd",
		"record": "res://data/balance/vault_balance.tres",
		"corrupt_prop": "slots_per_step",
		"corrupt_value": 0,
	},
	{
		"id": "repair_balance",
		"class": "RepairBalanceData",
		"schema": "res://core/schemas/repair_balance_data.gd",
		"record": "res://data/balance/repair_balance.tres",
		"corrupt_prop": "base_cost_per_durability",
		"corrupt_value": 0.0,
	},
	{
		"id": "kill_reward_balance",
		"class": "KillRewardBalanceData",
		"schema": "res://core/schemas/kill_reward_balance_data.gd",
		"record": "res://data/balance/kill_reward_balance.tres",
		"corrupt_prop": "xp_per_enemy_level",
		"corrupt_value": 0,
	},
	{
		"id": "storm_balance",
		"class": "StormBalanceData",
		"schema": "res://core/schemas/storm_balance_data.gd",
		"record": "res://data/balance/storm_balance.tres",
		"corrupt_prop": "phases",
		"corrupt_value": null,
	},
	{
		"id": "vendor_balance",
		"class": "VendorBalanceData",
		"schema": "res://core/schemas/vendor_balance_data.gd",
		"record": "res://data/balance/vendor_balance.tres",
		"corrupt_prop": "location_multipliers",
		"corrupt_value": null,
	},
	{
		"id": "scope_bands",
		"class": "ScopeBandData",
		"schema": "res://core/schemas/scope_band_data.gd",
		"record": "res://data/balance/scope_bands.tres",
		"corrupt_prop": "heal",
		"corrupt_value": null,
		## ScopeBandData is the one record whose validator is the named-problem
		## form, and whose cache lives in ScopeBand (autoload-free on purpose),
		## so its install()/current() live in that reader, not in the schema.
		"install_via": "ScopeBand",
		"installer": "res://core/combat/scope_band.gd",
	},
	{
		"id": "container_configs",
		"class": "ContainerConfigData",
		"schema": "res://core/schemas/container_config_data.gd",
		"record": "res://data/containers/container_configs.tres",
		"corrupt_prop": "containers",
		"corrupt_value": null,
	},
	{
		"id": "sigil_sink_catalog",
		"class": "SigilSinkCatalogData",
		"schema": "res://core/schemas/sigil_sink_catalog_data.gd",
		"record": "res://data/balance/sigil_sink_catalog.tres",
		"corrupt_prop": "sinks",
		"corrupt_value": null,
	},
	{
		"id": "cooldown_balance",
		"class": "CooldownBalanceData",
		"schema": "res://core/schemas/cooldown_balance_data.gd",
		"record": "res://data/balance/cooldown_balance.tres",
		"corrupt_prop": "cooldowns",
		"corrupt_value": null,
	},
	{
		"id": "player_lock_config",
		"class": "PlayerLockConfigData",
		"schema": "res://core/schemas/player_lock_config_data.gd",
		"record": "res://data/balance/player_lock_config.tres",
		"corrupt_prop": "locks",
		"corrupt_value": null,
	},
]

## A >= 4-entry Dictionary literal inside a schema is a row catalog trying to
## live in code. A vocabulary table (an enum's names) is not a catalog, so it is
## named here with its reason -- an exception is a decision, never a skip.
## Shape: {"<schema file>": {"<symbol>": "<why this is vocabulary, not rows>"}}
## Empty on purpose: all six extractions (#180/#181/#182/#183/#184/#185) left
## no literal rows behind, so there is nothing to exempt today. An exception
## added here has to be earned.
const EXEMPT := {}


func _initialize() -> void:
	await process_frame
	_check_contract()
	print("")
	print("RecordInstallContract: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check_contract() -> void:
	var authored := _authored_records()
	for spec in RECORDS:
		_check_one(spec, authored)


## Every .tres under res://data, once, so the id scan below is one pass.
func _authored_records() -> Array:
	var out: Array = []
	_scan_tres("res://data", out)
	return out


func _scan_tres(dir_path: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if not name.begins_with("."):
			var path := dir_path.path_join(name)
			if d.current_is_dir():
				_scan_tres(path, out)
			elif name.ends_with(".tres"):
				out.append(path)
		name = d.get_next()
	d.list_dir_end()


func _check_one(spec: Dictionary, authored: Array) -> void:
	var id: String = str(spec["id"])
	var class_name_: String = str(spec["class"])
	var schema_path: String = str(spec["schema"])
	var record_path: String = str(spec["record"])
	var install_via: String = str(spec.get("install_via", class_name_))

	# 1. the schema declares the shape.
	var schema_src := FileAccess.get_file_as_string(schema_path)
	if schema_src.is_empty():
		_fail_line(id, "schema %s does not exist" % schema_path)
		return
	# A record whose cache is a reader (ScopeBand) declares install/current
	# there; the validator always belongs to the record itself.
	var shape_src := schema_src
	if spec.has("installer"):
		shape_src = FileAccess.get_file_as_string(str(spec["installer"]))
	var has_install := shape_src.contains("static func install(") or shape_src.contains("func install(")
	# A reader may expose "is it installed" instead of "which record": the
	# contract is that the cache can be QUERIED, not a particular name.
	var has_current := shape_src.contains("static func current(") or shape_src.contains("func current(") \
		or shape_src.contains("static func is_installed(") or shape_src.contains("func is_installed(")
	var has_validator := schema_src.contains("func is_valid(") or schema_src.contains("func validate(")
	_expect(id, has_install, "schema declares install()")
	_expect(id, has_current, "schema declares current()")
	_expect(id, has_validator, "schema declares a validator (is_valid() or validate())")
	if not (has_install and has_current and has_validator):
		return

	# 2. exactly one install point, and it is a service.
	var service_hits := _install_point_files(install_via)
	_expect(id, service_hits.size() == 1,
		"exactly one install point for %s (found %d: %s)" % [install_via, service_hits.size(), ", ".join(service_hits)])

	# 3. the authored record exists, loads and validates.
	if not ResourceLoader.exists(record_path):
		_fail_line(id, "authored record missing: %s" % record_path)
		return
	var good = load(record_path)
	if good == null:
		_fail_line(id, "authored record failed to load: %s" % record_path)
		return
	var schema = load(schema_path)
	if schema == null:
		_fail_line(id, "schema failed to load: %s" % schema_path)
		return
	_expect(id, str(good.get("id")) == id,
		"authored record carries id '%s' (found '%s')" % [id, str(good.get("id"))])
	_expect(id, _valid(good), "authored record validates")

	# The cache may be the record itself (install/current on the schema) or a
	# reader that keeps its own table (ScopeBand), which is why the installer is
	# a per-row fact rather than an assumption.
	var inst = schema
	if spec.has("installer"):
		inst = load(str(spec["installer"]))
		if inst == null:
			_fail_line(id, "installer failed to load: %s" % str(spec["installer"]))
			return

	# 5a. the good record installs, and becomes the one read back.
	_expect(id, _install(inst, good), "authored record installs through %s" % install_via)
	var installed = _readback(inst, schema)
	if inst == schema:
		_expect(id, _same(installed, good), "the installed record is the one read back")
	else:
		_expect(id, bool(installed.get("installed", false)), "the reader reports the record installed")

	# 4. a missing record is refused. A validator needs an instance, so the
	# install guard is the ONE place a null can be refused; this leg pins it.
	_expect(id, not _install(inst, null), "install(null) is refused")

	# 5b. a malformed record is refused AND leaves the previous one in force.
	var bad = good.duplicate(true)
	_corrupt(bad, str(spec["corrupt_prop"]), spec.get("corrupt_value"))
	_expect(id, not _valid(bad), "the malformed copy fails validation (%s)" % str(spec["corrupt_prop"]))
	_expect(id, not _install(inst, bad), "the malformed copy is refused")
	_expect(id, _same(_readback(inst, schema), installed),
		"a refused install leaves the previous record in force")

	# 6. exactly one authored record is an instance of this schema, and the id
	# it declares (when it declares one -- a record may inherit DATA_ID) is the
	# expected one. A second .tres of the same schema is the drift that matters.
	var schema_file := schema_path.get_file()
	var holders: Array = []
	for path in authored:
		var text := FileAccess.get_file_as_string(str(path))
		if text.contains("script_class=\"%s\"" % class_name_) or text.contains("path=\"%s\"" % schema_path):
			holders.append(str(path))
	_expect(id, holders.size() == 1,
		"exactly one authored %s record (found %d: %s)" % [class_name_, holders.size(), ", ".join(holders)])
	_expect(id, holders.is_empty() or str(holders[0]) == record_path,
		"the one %s record is %s" % [class_name_, record_path])
	var schema_note := "%s" % schema_file
	if schema_note.is_empty():
		_fail_line(id, "schema path has no file name")

	# 7. no literal row catalog in the schema.
	var literals := _literal_catalog_lines(schema_path)
	var exempt: Dictionary = EXEMPT.get(schema_path, {})
	var unflagged: Array = []
	for hit in literals:
		var symbol := str(hit["symbol"])
		if not exempt.has(symbol):
			unflagged.append("%s (line %d, %d entries)" % [symbol, int(hit["line"]), int(hit["entries"])])
	_expect(id, unflagged.is_empty(),
		"no literal row catalog in %s%s" % [schema_path.get_file(),
			"" if unflagged.is_empty() else " -- " + ", ".join(unflagged)])


## Clear an array property or set a scalar one. A cleared ladder is always
## malformed, which is why a null corrupt_value means "empty it".
func _corrupt(record, prop: String, value) -> void:
	if value == null:
		var held = record.get(prop)
		if held is Array:
			held.clear()
		elif held is Dictionary:
			held.clear()
		return
	record.set(prop, value)


func _valid(record) -> bool:
	if record.has_method("is_valid"):
		return bool(record.call("is_valid"))
	if record.has_method("validate"):
		var problems = record.call("validate")
		return problems is Array and problems.is_empty()
	return false


func _install(inst, record) -> bool:
	return bool(inst.call("install", record))


## What the cache reports now: the record itself, or (for a reader-owned cache)
## the table it just installed. `_same` knows how to compare either.
func _readback(inst, schema):
	if inst == schema:
		return schema.call("current")
	return {
		"installed": bool(inst.call("is_installed")),
		"table": inst.call("heal_band", 1),
	}


func _same(now, was) -> bool:
	if now is Dictionary or was is Dictionary:
		return now == was
	return now == was


## Service files that name this install target at all: one is the rule, two is
## the second cache this contract exists to prevent.
func _install_point_files(symbol: String) -> Array:
	var hits: Array = []
	var d := DirAccess.open("res://core/services")
	if d == null:
		return hits
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.ends_with(".gd"):
			var src := FileAccess.get_file_as_string("res://core/services".path_join(name))
			if src.contains(symbol + ".install("):
				hits.append(name)
		name = d.get_next()
	d.list_dir_end()
	return hits


## Multi-line Dictionary literals with >= 4 `"...": value` entries. A one-line
## `{}` default is a shape, not a catalog, so it never trips.
func _literal_catalog_lines(path: String) -> Array:
	var out: Array = []
	var lines := FileAccess.get_file_as_string(path).split("\n")
	var depth := 0
	var entries := 0
	var start_line := 0
	var first_line := ""
	for i in lines.size():
		var line: String = lines[i]
		var opens := line.count("{")
		var closes := line.count("}")
		if depth == 0:
			if opens > closes:
				depth = opens - closes
				entries = 0
				start_line = i + 1
				first_line = line.strip_edges()
			continue
		depth += opens - closes
		if depth <= 0:
			if entries >= 4:
				out.append({
					"symbol": _symbol_for(first_line) if _symbol_for(first_line) != "" else first_line,
					"line": start_line,
					"entries": entries,
				})
			depth = 0
			continue
		var trimmed := line.strip_edges()
		if trimmed.begins_with("\"") and trimmed.find(":") > 0:
			entries += 1
	return out


## `const ContainerType: Dictionary = {` -> `ContainerType`, so an exception can
## be named by the symbol a reader would grep for.
func _symbol_for(first_line: String) -> String:
	for prefix in ["const ", "var ", "@export var "]:
		if first_line.begins_with(prefix):
			var rest := first_line.substr(prefix.length()).strip_edges()
			var cut := rest.find(":")
			if cut > 0:
				return rest.substr(0, cut).strip_edges()
			cut = rest.find("=")
			if cut > 0:
				return rest.substr(0, cut).strip_edges()
	return ""


func _expect(id: String, ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("[FAIL] %s: %s" % [id, what])


func _fail_line(id: String, what: String) -> void:
	_fail += 1
	print("[FAIL] %s: %s" % [id, what])
