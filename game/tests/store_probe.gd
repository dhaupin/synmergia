## StoreProbe - read or write a SERVICE'S OWN named store from a test
## (T159-SYN-N168D).
##
## A test that seeds `housing:owned` through `DictStore.new()` (the unnamed
## "default" store) is seeding RAM the service does not read once its rows live
## in a named store -- and on a memory backend the two only alias by accident.
## Ask the service where it lives instead of spelling the name again.
extends RefCounted

const DictStore = preload("res://adapters/persistence/dict_store.gd")


static func of(service_path: String) -> DictStore:
	var script = load(service_path)
	if script == null or not ("STORE_NAME" in script):
		push_error("StoreProbe: %s declares no STORE_NAME" % service_path)
		return DictStore.new()
	return DictStore.new(str(script.STORE_NAME))
