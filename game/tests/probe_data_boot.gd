extends SceneTree

## probe_data_boot: time the cold data boot through ResourceScan.load_dir across
## the big families. A fresh process is the only fair measure (a second pass is
## warm). This is the T011 boot-cost baseline. The threaded load_dir (T047)
## measured ~598 ms against ~546 ms synchronous and was REVERTED (2026-12-21).

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")
const FAMILIES := [
	"models", "balance", "skills", "items", "quests", "enemies", "species",
	"classes", "weapons", "armors", "status_effects", "recipes",
]

func _init() -> void:
	var t0 := Time.get_ticks_usec()
	var total := 0
	for fam in FAMILIES:
		total += ResourceScan.load_dir("res://data/" + fam, func(res, p): return p.get_file()).size()
	var dt := Time.get_ticks_usec() - t0
	print("data_boot: %.2f ms (%d res, %d families)" % [dt / 1000.0, total, FAMILIES.size()])
	quit(0)
