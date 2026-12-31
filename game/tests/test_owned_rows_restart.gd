## Gate: the rows a player OWNS cross a real process boundary
## (T0G06V-SYN-2MJ1T, round 5 of the named-store law).
##
## A home, a mailbox, a bag and a vault are worth nothing if closing the client
## erases them. Mail and housing got their named stores in T159-SYN-N168D; the
## bag and the vault were still built on `DictStore.new()` -- the UNNAMED
## "default" store, which is plain memory on a memory backend, so both died
## with the process while BackendFactory listed "inventories" and "vaults" as
## durable names nothing ever asked for.
##
##   A. THE DOOR IS NAMED. InventoryService declares "inventories" and
##      VaultService "vaults", both names are in the factory's DURABLE_STORES,
##      and neither file builds an unnamed DictStore any more. The phantom
##      "equipment" name is retired: equipment is a FIELD of the inventory row
##      (InventoryComponent.to_dict() writes "equipment"), never a store.
##   B. TWO PROCESSES. Process 1 registers a bag, puts gold in it and seeds a
##      personal vault through the services' own doors; process 2 is a REAL
##      engine run whose fresh instances load both rows back.
##   C. NEGATIVE CONTROL. The same two processes writing the same key prefixes
##      through the unnamed store lose both rows, and that store is the
##      non-snapshotting one -- which is what makes B non-vacuous.
##
## Run: godot --headless --path . --script res://tests/test_owned_rows_restart.gd

extends SceneTree

const DurableRestart = preload("res://tests/durable_restart.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")

const INV_PATH := "res://core/services/inventory_service.gd"
const VAULT_PATH := "res://core/services/vault_service.gd"
const FACTORY := "res://adapters/backend_factory.gd"
const SELF := "res://tests/test_owned_rows_restart.gd"

## The prefixes the two services write. The control reuses them verbatim.
const BAG_PREFIX := "inventory:player:"
const VAULT_PREFIX := "vault:personal:"

const GOLD := 4321
const VAULT_GOLD := 777

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	# A child of DurableRestart runs ONE scenario and quits; the suite only
	# runs in the parent, so a two-process receipt cannot recurse.
	var scenario := DurableRestart.child_scenario()
	if not scenario.is_empty():
		call_deferred("_run_child", scenario)
		return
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


func _run() -> void:
	_leg_declared()
	await _leg_two_processes()
	_finish()


func _finish() -> void:
	print("--- OWNED ROWS RESTART: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## --- A. the door is named ---------------------------------------------------

func _leg_declared() -> void:
	var factory := _read(FACTORY)
	var durable := _list(factory, "const DURABLE_STORES := [", "]")
	_check(durable.has("inventories") and durable.has("vaults"),
			"the factory still lists \"inventories\" and \"vaults\" as durable names",
			"durable=%s" % str(durable))
	_check(not durable.has("equipment"),
			"the phantom \"equipment\" name is retired (equipment is a field of the bag row)",
			"equipment is still a durable store name")
	for pair in [["inventories", INV_PATH], ["vaults", VAULT_PATH]]:
		var store_name: String = pair[0]
		var path: String = pair[1]
		var text := _read(path)
		_check(_store_name(text) == store_name,
				"%s declares STORE_NAME \"%s\"" % [path.get_file(), store_name],
				"%s declares STORE_NAME '%s', expected '%s'" % [path.get_file(), _store_name(text), store_name])
		_check(text.contains("return DictStore.new(STORE_NAME)"),
				"%s reaches its store through ONE _store() door" % path.get_file(),
				"%s has no _store() helper returning DictStore.new(STORE_NAME)" % path.get_file())
		var unnamed := 0
		for line in text.split("\n"):
			if line.split("#")[0].contains("DictStore.new()"):
				unnamed += 1
		_check(unnamed == 0,
				"%s builds no unnamed DictStore" % path.get_file(),
				"%s still builds %d unnamed DictStore(s)" % [path.get_file(), unnamed])


## --- B. two processes -------------------------------------------------------

func _leg_two_processes() -> void:
	var nonce := "%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var snap_root := "user://durable_receipts/owned_%s" % nonce
	var w := DurableRestart.run(SELF, ["write", nonce], snap_root)
	var r := DurableRestart.run(SELF, ["read", nonce], snap_root)
	var w_res: Dictionary = w.get("result", {})
	var r_res: Dictionary = r.get("result", {})

	_check(bool(w_res.get("snapshots_inv", {}).get("enabled", false)) \
					and bool(w_res.get("snapshots_vault", {}).get("enabled", false)),
			"the writer rode the snapshotting \"inventories\" and \"vaults\" stores",
			"write snapshots: inv=%s vault=%s" % [str(w_res.get("snapshots_inv")), str(w_res.get("snapshots_vault"))])
	_check(int(w_res.get("gold", -1)) == GOLD and bool(w_res.get("vault_seeded", false)) \
					and int(w_res.get("vault_gold", -1)) == VAULT_GOLD,
			"process %d wrote a bag of %d gold and a vault of %d gold" % [int(w.get("pid", -1)), GOLD, VAULT_GOLD],
			"write=%s" % str(w.get("lines", [])))
	_check(bool(r_res.get("found", false)) and int(r_res.get("gold", -1)) == GOLD,
			"process %d read the bag back -- a real restart" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(bool(r_res.get("vault_found", false)) and int(r_res.get("vault_gold", -1)) == VAULT_GOLD,
			"process %d read the vault back -- a real restart" % int(r.get("pid", -1)),
			"read=%s" % str(r.get("lines", [])))
	_check(int(w.get("pid", -1)) > 0 and int(r.get("pid", -1)) > 0 \
					and int(w.get("pid", -1)) != int(r.get("pid", -1)) \
					and int(r.get("pid", -1)) != OS.get_process_id(),
			"the writer and the reader are different processes from this one",
			"writer=%s reader=%s this=%s" % [str(w.get("pid")), str(r.get("pid")), str(OS.get_process_id())])

	# --- C. negative control -------------------------------------------------
	var cw := DurableRestart.run(SELF, ["write-default", nonce], snap_root)
	var cr := DurableRestart.run(SELF, ["read-default", nonce], snap_root)
	_check(not bool(cw.get("result", {}).get("snapshots", {}).get("enabled", true)),
			"negative control: the \"default\" store really is the non-snapshotting one",
			"control=%s" % str(cw.get("result", {}).get("snapshots")))
	_check(not bool(cr.get("result", {}).get("found", true)),
			"negative control: the unnamed \"default\" store lost both rows across the same two processes",
			"control=%s" % str(cr.get("lines", [])))
	await process_frame
	_remove_tree(snap_root)


## --- the child: one scenario, one answer ------------------------------------

func _run_child(scenario: Array) -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var root_node := get_root()
	var bf = root_node.get_node_or_null("BackendFactory")
	if bf == null:
		DurableRestart.child_answer({"error": "no BackendFactory autoload"})
		quit(1)
		return
	bf.boot_defaults()
	var mode := str(scenario[0])
	var nonce := str(scenario[1]) if scenario.size() > 1 else ""
	var owner_id := "owned_rows_" + nonce

	if mode == "write-default" or mode == "read-default":
		var plain := DictStore.new()
		if mode == "write-default":
			plain.set_kv(BAG_PREFIX + owner_id, {"gold": GOLD})
			plain.set_kv(VAULT_PREFIX + owner_id, {"gold": VAULT_GOLD})
			DurableRestart.child_answer({"mode": mode, "snapshots": _snapshots_on("default")})
			quit(0)
			return
		var bag_seen: Variant = plain.get_kv(BAG_PREFIX + owner_id, null)
		var vault_seen: Variant = plain.get_kv(VAULT_PREFIX + owner_id, null)
		DurableRestart.child_answer({"mode": mode,
				"found": bag_seen != null or vault_seen != null,
				"snapshots": _snapshots_on("default")})
		quit(0)
		return

	var Inv = load(INV_PATH)
	var inv = Inv.new()
	inv.name = "OwnedRowsInvChild"
	root_node.add_child(inv)
	var Vault = load(VAULT_PATH)
	var vault = Vault.new()
	vault.name = "OwnedRowsVaultChild"
	root_node.add_child(vault)

	if mode == "write":
		var bag = InvComp.new()
		bag.set_owner_id(owner_id)
		inv.register_inventory(owner_id, bag)
		inv.modify_gold(owner_id, GOLD)
		inv.persist_inventory(owner_id)
		vault.init_personal_vault(owner_id)
		var row: Dictionary = vault._get_vault(owner_id, 0)
		var seeded := not row.is_empty()
		if seeded:
			row["gold"] = VAULT_GOLD
			vault._persist_personal(owner_id)
		DurableRestart.child_answer({"mode": mode, "owner_id": owner_id,
				"gold": inv.get_gold(owner_id), "vault_seeded": seeded,
				"vault_gold": int(row.get("gold", 0)),
				"snapshots_inv": _snapshots_on("inventories"),
				"snapshots_vault": _snapshots_on("vaults")})
		quit(0)
		return

	var found: bool = inv.has_inventory(owner_id)
	var row2: Dictionary = vault._get_vault(owner_id, 0)
	DurableRestart.child_answer({"mode": mode, "owner_id": owner_id, "found": found,
			"gold": inv.get_gold(owner_id), "vault_found": not row2.is_empty(),
			"vault_gold": int(row2.get("gold", 0)),
			"snapshots_inv": _snapshots_on("inventories"),
			"snapshots_vault": _snapshots_on("vaults")})
	quit(0 if found else 1)


func _snapshots_on(store_name: String) -> Dictionary:
	return DurableRestart.snapshots_on(store_name, get_root())


## --- small readers ----------------------------------------------------------

func _store_name(text: String) -> String:
	for line in text.split("\n"):
		var code := line.split("#")[0]
		if not code.contains("STORE_NAME"):
			continue
		var at := code.find("=")
		if at < 0:
			continue
		var rest := code.substr(at)
		var open := rest.find("\"")
		if open < 0:
			continue
		var close := rest.find("\"", open + 1)
		if close < 0:
			continue
		return rest.substr(open + 1, close - open - 1)
	return ""


func _list(text: String, open: String, close: String) -> Array:
	var out: Array = []
	var at := text.find(open)
	if at < 0:
		return out
	for line in text.substr(at + open.length()).split("\n"):
		var code := line.split("#")[0]
		if code.strip_edges() == close:
			break
		var parts := code.split("\"")
		var i := 1
		while i < parts.size():
			out.append(parts[i])
			i += 2
	return out


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := path.path_join(entry)
			if dir.current_is_dir():
				_remove_tree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)

