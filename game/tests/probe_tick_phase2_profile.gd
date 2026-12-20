extends SceneTree

## probe_tick_phase2_profile - measure _phase2_world_step on a populated world.
##
## The tick emits phase timings, but a live boot cannot tell you WHICH part of
## phase 2 (the AI step, the effect decay, the regen) costs the time. This
## probe spawns N entities, runs the real step, and reports the wall time and
## the per-entity share. It is a look lane, not a gate: the number is the
## receipt, not a threshold.
##
## Run: godot --headless --path game --script res://tests/probe_tick_phase2_profile.gd

const ENTITY_N: int = 400

var _checks: int = 0
var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS %s %s" % [label, detail])
	else:
		_fails += 1
		print("  FAIL %s %s" % [label, detail])


func _run() -> void:
	print("--- TICK PHASE 2 PROFILE ---")
	var tick = root.get_node_or_null("TickService")
	var es = root.get_node_or_null("EntityService")
	_check("tick_service", tick != null)
	_check("entity_service", es != null)
	if tick == null or es == null:
		print("--- RESULTS: %d checks, %d failed ---" % [_checks, _fails])
		quit(0 if _fails == 0 else 1)
		return
	var made: int = 0
	for i in range(ENTITY_N):
		var e = Entity.new()
		e.entity_id = "probe_phase2_%d" % i
		es.register_entity(e)
		made += 1
	_check("spawned", made == ENTITY_N, "(%d)" % made)
	# Three passes: the first is COLD (the per-body capability flags resolve
	# here), the last is the steady-state tick a live world pays. Reporting
	# only the first would blame the cache for its own warm-up.
	var last_us: int = 0
	for i in range(3):
		var t0: int = Time.get_ticks_usec()
		var res: Dictionary = tick._phase2_world_step()
		last_us = Time.get_ticks_usec() - t0
		_check("step_returns", res is Dictionary)
		var per_i: float = float(last_us) / float(maxi(ENTITY_N, 1))
		print("  pass %d: %.2f ms for %d entities (%.1f us/entity)" % [i + 1, float(last_us) / 1000.0, ENTITY_N, per_i])
	var sec: Dictionary = tick.get("_phase2_sections")
	if sec is Dictionary and not sec.is_empty():
		print("  sections (warm): step %.2f ms | decay %.2f ms | regen %.2f ms" % [
			float(sec.get("step_us", 0)) / 1000.0,
			float(sec.get("decay_us", 0)) / 1000.0,
			float(sec.get("regen_us", 0)) / 1000.0])
	print("  steady-state: %.1f us/entity" % (float(last_us) / float(maxi(ENTITY_N, 1))))
	# Phase 3 (re-root + diff) and phase 4 (AOI diff + LOD + flatten +
	# send) are measured separately so the tick budget is read whole.
	var p3_us: int = 0
	var p4_us: int = 0
	for i in range(3):
		var t3: int = Time.get_ticks_usec()
		var r3: Dictionary = tick._phase3_reroot_and_diff()
		p3_us = Time.get_ticks_usec() - t3
		_check("phase3_returns", r3 is Dictionary)
		var t4: int = Time.get_ticks_usec()
		var r4: Dictionary = tick._phase4_diff_emit()
		p4_us = Time.get_ticks_usec() - t4
		_check("phase4_returns", r4 is Dictionary)
	print("  phase3 (re-root+diff): %.2f ms" % (float(p3_us) / 1000.0))
	print("  phase4 (aoi+lod+emit): %.2f ms" % (float(p4_us) / 1000.0))
	print("--- RESULTS: %d checks, %d failed ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
