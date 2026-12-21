extends SceneTree

## probe_data_boot: time the threaded ResourceScan.load_dir across the big
## data families, so the T011 boot-load change is measured, not assumed.
## The cold DataService.load_all_data() is the real cost; this isolates the
## per-resource load path it now drives.

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

func _init() -> void:
	var families := ["models", "balance", "skills", "items", "quests", "enemies", "species", "classes"]
	var total := 0
	var t_all0 := Time.get_ticks_usec()
	for fam in families:
		var t0 := Time.get_ticks_usec()
		var r := ResourceScan.load_dir("res://data/" + fam, func(res, p): return p.get_file())
		var t1 := Time.get_ticks_usec()
		total += r.size()
		print("load_dir %s: %.2f ms (%d)" % [fam, (t1 - t0) / 1000.0, r.size()])
	var t_all1 := Time.get_ticks_usec()
	print("load_dir total (%d families, %d res): %.2f ms" % [families.size(), total, (t_all1 - t_all0) / 1000.0])
	quit(0)
