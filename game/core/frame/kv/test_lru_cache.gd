## Tests for LRU cache
extends SceneTree

func _init() -> void:
	var legs := 0
	var failed := 0
	var names: Array[String] = [
		"basic_get_set", "lru_eviction", "get_promotes",
		"delete", "has", "clear",
	]
	for leg in names:
		legs += 1
		if not call("_test_" + leg):
			push_error("FAIL: " + leg)
			failed += 1
	print("--- test_lru_cache: %d passed, %d failed (legs) ---" % [legs - failed, failed])
	quit(0 if failed == 0 else 1)

func _test_basic_get_set() -> bool:
	var lru = LRUCache.new(3)
	lru.set_value("a", 1)
	lru.set_value("b", 2)
	assert(lru.get_value("a") == 1)
	assert(lru.get_value("b") == 2)
	assert(lru.get_value("missing") == null)
	assert(lru.size() == 2)
	return true

func _test_lru_eviction() -> bool:
	var lru = LRUCache.new(3)
	lru.set_value("a", 1)
	lru.set_value("b", 2)
	lru.set_value("c", 3)
	lru.set_value("d", 4)
	assert(lru.get_value("a") == null)
	assert(lru.get_value("b") == 2)
	assert(lru.get_value("c") == 3)
	assert(lru.get_value("d") == 4)
	assert(lru.size() == 3)
	return true

func _test_get_promotes() -> bool:
	var lru = LRUCache.new(2)
	lru.set_value("a", 1)
	lru.set_value("b", 2)
	lru.get_value("a")
	lru.set_value("c", 3)
	assert(lru.get_value("a") == 1)
	assert(lru.get_value("b") == null)
	assert(lru.get_value("c") == 3)
	return true

func _test_delete() -> bool:
	var lru = LRUCache.new(5)
	lru.set_value("x", 99)
	assert(lru.delete("x") == true)
	assert(lru.get_value("x") == null)
	assert(lru.delete("missing") == false)
	return true

func _test_has() -> bool:
	var lru = LRUCache.new(5)
	lru.set_value("k", 42)
	assert(lru.has("k") == true)
	assert(lru.has("nope") == false)
	return true

func _test_clear() -> bool:
	var lru = LRUCache.new(5)
	lru.set_value("a", 1)
	lru.set_value("b", 2)
	lru.clear()
	assert(lru.size() == 0)
	assert(lru.get_value("a") == null)
	return true
