# probe_calibration.gd - round 9: the calibration tier records are cut.
#
# The five CalibrationTier records were read only by tests/probes; no runtime
# service selected a tier. This receipt now proves the cut and keeps the two
# real runtime clock laws that those records used to describe.
# Script mode: autoloads at runtime (DataService + SignService).
extends SceneTree

var _fails: int = 0
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SignService")
	_check("DataService + SignService present", ds != null and svc != null)
	if ds == null or svc == null:
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()
	svc.ensure_initialized()

	# ---- A. The test-only calibration tier records are cut ------------------
	_check("no calibration tier records load",
		ds.get_calibration_tiers().is_empty())
	_check("the five old tier ids resolve to no record",
		ds.get_calibration_tier("calibration_local") == null
		and ds.get_calibration_tier("calibration_world") == null
		and ds.get_calibration_tier("calibration_system") == null
		and ds.get_calibration_tier("calibration_galaxy") == null
		and ds.get_calibration_tier("calibration_universe") == null)

	# ---- B. The runtime epoch law (the alignment, measured live) -----------
	var unix: float = float(Time.get_unix_time_from_system())
	var concord: float = svc.sky_epoch_days()
	_check("Concord epoch IS the Linux epoch (sky days = unix/7200)",
		absf(concord - unix / svc.SKY_DAY_SECONDS) < 0.000001)
	var day_index: int = svc.current_day_index()
	_check("the sky calendar is floor(unix/86400)",
		day_index == int(floor(unix / 86400.0)))

	# ---- C. The runtime horizon law stays alive without the cut data -------
	var WR: GDScript = load("res://core/frame/srv/world_registry.gd")
	var epoch_i: float = svc.sky_epoch_days()
	var origin: float = 1789861412.0
	var light_speed: float = 299792458.0
	var r0: float = WR.observable_radius_m(origin, epoch_i, light_speed)
	var r1: float = WR.observable_radius_m(origin, epoch_i + 1.0, light_speed)
	_check("the horizon grows at exactly c per sky day",
		r0 > 0.0 and absf((r1 - r0) / (light_speed * WR.SKY_DAY_SECONDS) - 1.0) < 0.000000001)
	_check("nothing is observable before the bang",
		WR.cosmic_age_s(origin, float(origin) / WR.SKY_DAY_SECONDS - 10.0) == 0.0
		and WR.observable_radius_m(origin, float(origin) / WR.SKY_DAY_SECONDS - 10.0, light_speed) == 0.0)

	if _fails == 0:
		print("CALIBRATION PROBE PASSED (%d checks)" % _checks)
		quit(0)
	else:
		push_error("CALIBRATION PROBE FAILED")
		quit(1)

func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)
