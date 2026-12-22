extends SceneTree
## A load is TWO wire calls, not one per key.
##
## Every service that keeps a ledger loads it with
##     for key in store.all_keys(): x[id] = store.get_value(key)
## which is one HTTP round trip per entry -- the boot bill once a service holds
## a few hundred rows, and on the mycelium bridge the round trip is ~0.75 ms of
## the ~0.9 ms a statement costs. `DictStore.load_prefix` reads the key list
## and then the values in ONE batched call, whatever the size.

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")


class CountingStore extends PersistenceStore:
	var data: Dictionary = {}
	var calls := {
		"all_keys": 0, "get_many": 0, "set_many": 0,
		"get_value": 0, "has_key": 0, "erase": 0,
	}

	func open(_config: Dictionary) -> int:
		return 0

	func all_keys() -> Array:
		calls.all_keys += 1
		return data.keys()

	func get_many(keys: Array) -> Dictionary:
		calls.get_many += 1
		var out: Dictionary = {}
		for key in keys:
			out[key] = data.get(key)
		return out

	func set_many(entries: Dictionary) -> int:
		calls.set_many += 1
		for key in entries.keys():
			data[key] = entries[key]
		return entries.size()

	func set_value(key: String, value: Variant, _ttl_sec: int = 0) -> int:
		data[key] = value
		return 1

	func get_value(key: String) -> Variant:
		calls.get_value += 1
		return data.get(key)

	func has_key(key: String) -> bool:
		calls.has_key += 1
		return data.has(key)

	func erase(key: String) -> void:
		calls.erase += 1
		data.erase(key)

	func delete_many(keys: Array) -> int:
		calls.erase += 1
		for key in keys:
			data.erase(key)
		return keys.size()

	func total_reads() -> int:
		return calls.all_keys + calls.get_many + calls.get_value


class FakeRegistry extends RefCounted:
	var store: PersistenceStore = null

	func get_persistence(_name: String) -> PersistenceStore:
		return store


func _init() -> void:
	var legs := 0
	var failed := 0
	var names: Array[String] = [
		"load_prefix_two_calls", "load_all_matches_get_value",
		"per_key_loop_is_the_bill", "prefix_filter_is_exact",
	]
	for leg in names:
		legs += 1
		if not call("_test_" + leg):
			push_error("FAIL: " + leg)
			failed += 1
	print("--- test_dict_store_load_all: %d passed, %d failed (legs) ---" % [legs - failed, failed])
	quit(0 if failed == 0 else 1)


func _seeded(entries: Dictionary) -> Array:
	var backing := CountingStore.new()
	for key in entries.keys():
		backing.data[key] = entries[key]
	var registry := FakeRegistry.new()
	registry.store = backing
	DictStore.set_adapter_registry(registry)
	var store := DictStore.new("default")
	return [store, backing]


func _test_load_prefix_two_calls() -> bool:
	var entries: Dictionary = {}
	for i in range(50):
		entries["acct:%d" % i] = JSON.stringify({"level": i})
	var pair := _seeded(entries)
	var store: DictStore = pair[0]
	var backing: CountingStore = pair[1]

	var loaded: Dictionary = store.load_prefix("acct:")
	if loaded.size() != 50:
		push_error("load_prefix returned %d entries, expected 50" % loaded.size())
		return false
	if backing.calls.all_keys != 1 or backing.calls.get_many != 1:
		push_error("load_prefix used %d wire calls, expected 2: %s" % [backing.total_reads(), backing.calls])
		return false
	if backing.calls.get_value != 0:
		push_error("load_prefix fell back to per-key get_value")
		return false
	DictStore.set_adapter_registry(null)
	return true


func _test_load_all_matches_get_value() -> bool:
	var entries: Dictionary = {
		"a:one": JSON.stringify({"v": 1}),
		"a:two": JSON.stringify({"v": 2}),
		"b:three": JSON.stringify({"v": 3}),
	}
	var pair := _seeded(entries)
	var store: DictStore = pair[0]
	var loaded: Dictionary = store.load_all()
	if loaded.size() != 3:
		push_error("load_all returned %d entries, expected 3" % loaded.size())
		return false
	for key in entries.keys():
		var single = store.get_value(key)
		if loaded[key] != single:
			push_error("load_all[%s] = %s but get_value = %s" % [key, loaded[key], single])
			return false
	DictStore.set_adapter_registry(null)
	return true


func _test_per_key_loop_is_the_bill() -> bool:
	# The negative control: what the services used to do.
	var entries: Dictionary = {}
	for i in range(50):
		entries["acct:%d" % i] = JSON.stringify({"level": i})
	var pair := _seeded(entries)
	var store: DictStore = pair[0]
	var backing: CountingStore = pair[1]

	for key in store.all_keys():
		store.get_value(key)
	if backing.total_reads() != 51:
		push_error("the old loop should cost 51 reads, it cost %d" % backing.total_reads())
		return false

	backing.calls = {"all_keys": 0, "get_many": 0, "set_many": 0, "get_value": 0, "has_key": 0, "erase": 0}
	store.load_prefix("acct:")
	if backing.total_reads() != 2:
		push_error("load_prefix should cost 2 reads, it cost %d" % backing.total_reads())
		return false
	DictStore.set_adapter_registry(null)
	return true


func _test_prefix_filter_is_exact() -> bool:
	var entries: Dictionary = {
		"shop:buyback:1": JSON.stringify({"gold": 5}),
		"shop:buyback:2": JSON.stringify({"gold": 6}),
		"shop:buybacks:3": JSON.stringify({"gold": 7}),
		"other:buyback:4": JSON.stringify({"gold": 8}),
	}
	var pair := _seeded(entries)
	var store: DictStore = pair[0]
	var loaded: Dictionary = store.load_prefix("shop:buyback:")
	if loaded.size() != 2 or not loaded.has("shop:buyback:1") or not loaded.has("shop:buyback:2"):
		push_error("prefix filter is not exact: %s" % loaded.keys())
		return false
	if store.load_prefix("").size() != 4:
		push_error("load_prefix(\"\") should be every key")
		return false
	if not store.load_prefix("absent:").is_empty():
		push_error("an absent prefix must answer empty, and cost no value read")
		return false
	DictStore.set_adapter_registry(null)
	return true
