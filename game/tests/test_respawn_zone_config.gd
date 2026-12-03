## A zone's authored respawn_timer is the ONE source for its timed respawn
## delay. ZoneRespawnConfig used to keep a hardcoded 10 s and never read the
## zone, so the 12 zones that author 5-8 s all silently got 10 s, and the only
## way to change a delay was a code edit.
##
## Legs:
##   1. an authored value seeds the config (zone_arena_sandpit authors 5.0)
##   2. a second zone reads its OWN value, not the first zone's
##   3. the runtime override wins, and is what get_zone_config reports
##   4. an unknown zone falls back to the class default (10.0)
extends SceneTree

var _pass := 0
var _fail := 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])

func _init() -> void:
	await process_frame
	var rs = get_root().get_node_or_null("RespawnService")
	if rs == null:
		print("FAIL: RespawnService is not up")
		quit(1)
		return

	# 1. authored value seeds the config
	var sandpit: Dictionary = rs.get_zone_config("zone_arena_sandpit")
	_ok("an authored zone timer seeds the config",
		is_equal_approx(float(sandpit.get("timed_respawn_seconds", -1.0)), 5.0),
		"(got %s, zone authors 5.0)" % str(sandpit.get("timed_respawn_seconds")))

	# 2. each zone reads its own value (not a shared default)
	var coliseum: Dictionary = rs.get_zone_config("zone_arena_coliseum")
	_ok("a second zone reads its own value",
		is_equal_approx(float(coliseum.get("timed_respawn_seconds", -1.0)), 8.0),
		"(got %s, zone authors 8.0)" % str(coliseum.get("timed_respawn_seconds")))

	# 3. the runtime override wins and is reported by the public accessor
	rs.set_zone_timed_respawn("zone_arena_sandpit", 1.5)
	var overridden: Dictionary = rs.get_zone_config("zone_arena_sandpit")
	_ok("the runtime override wins",
		is_equal_approx(float(overridden.get("timed_respawn_seconds", -1.0)), 1.5),
		"(got %s)" % str(overridden.get("timed_respawn_seconds")))

	# 4. an unknown zone falls back to the class default
	var unknown: Dictionary = rs.get_zone_config("zone_no_such_zone")
	_ok("an unknown zone falls back to the default",
		is_equal_approx(float(unknown.get("timed_respawn_seconds", -1.0)), 10.0),
		"(got %s)" % str(unknown.get("timed_respawn_seconds")))

	print("RESPAWN_ZONE_CONFIG %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
