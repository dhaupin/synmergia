extends SceneTree

## probe_data_boot: time the cold data boot through ResourceScan.load_dir across
## the big families. A fresh process is the only fair measure (a second pass is
## warm). This is the T011 boot-cost baseline. The threaded load_dir (T047)
## measured ~598 ms against ~546 ms synchronous and was REVERTED (2026-12-21).
##
## The probe asserts its own invariant: every family loads at least one
## resource. A timing line alone is measurement without a verdict, which the
## vacuous-pass guard refuses.

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")
const FAMILIES := [
	"models", "balance", "skills", "items", "quests", "enemies", "species",
	"classes", "weapons", "armors", "status_effects", "recipes",
]

func _init() -> void:
	var t0 := Time.get_ticks_usec()
	var total := 0
	var loaded_families := 0
	for fam in FAMILIES:
		var got: int = ResourceScan.load_dir("res://data/" + fam, func(res, p): return p.get_file()).size()
		total += got
		if got > 0:
			loaded_families += 1
	var dt := Time.get_ticks_usec() - t0
	if total > 0 and loaded_families == FAMILIES.size():
		print("PASS: the cold data boot loads %d resources across %d families (%.2f ms)" % [
			total, loaded_families, dt / 1000.0])
		quit(0)
	else:
		print("FAIL: the cold data boot loaded %d resources across %d of %d families (%.2f ms)" % [
			total, loaded_families, FAMILIES.size(), dt / 1000.0])
		quit(1)
