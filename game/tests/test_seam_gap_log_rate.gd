## test_seam_gap_log_rate -- the seam-gap note is one line per zone/kind/10 m
## bucket, not one line per frame.
##
## Measured (T0G37C-SYN-K7P2M): a body standing where no zone region holds it
## wrote a `ZoneManager: no zone region holds (...)` WARN into the engine log
## EVERY physics frame, because the dedupe key was built from the refusal TEXT
## -- and that text embeds the live position and both distances, so a body that
## moved one centimetre produced a new key and a new line. The engine's own
## `user://logs/godot.log` reached 289 MB, after which every boot died with
## SIGXFSZ under the runner's 256 MB cap ("File size limit exceeded": 87 tests
## reported failed in one run without one of them running).
##
## The key is the stable KIND now. This gate pins all three halves: a moving
## body inside one bucket is quiet, a new bucket speaks, and a different kind
## speaks even at the same spot.
extends SceneTree

const BODY_ID: String = "seam_gap_probe_body"
const REACH_REFUSAL: String = ""
const BEYOND_REFUSAL: String = ""


class GapBody extends Node3D:
	var entity_id: String = ""
	var display_name: String = "Seam Gap Probe"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var zm: Node = root.get_node_or_null("ZoneManager")
	if zm == null:
		print("FAIL: ZoneManager is not reachable")
		quit(1)
		return

	var body := GapBody.new()
	body.entity_id = BODY_ID
	body.display_name = "Seam Gap Probe"
	root.add_child(body)
	body.global_position = Vector3(1200.0, 0.0, 3400.0)

	var refusal_a: String = "no zone region holds %s: nearest seat 'zone_x' is 2137.7 m away, beyond the 400 m fallback reach, so the body keeps its last zone" % str(body.global_position)
	zm._record_seam_gap(body, null, 2137.7, refusal_a, "beyond_reach")
	var key_first: String = str(zm._seam_gap_log_keys.get(BODY_ID, ""))

	# Same bucket, one centimetre away, and the refusal text changed with it.
	body.global_position = Vector3(1200.01, 0.0, 3400.0)
	var refusal_b: String = "no zone region holds %s: nearest seat 'zone_x' is 2137.6 m away, beyond the 400 m fallback reach, so the body keeps its last zone" % str(body.global_position)
	zm._record_seam_gap(body, null, 2137.6, refusal_b, "beyond_reach")
	var key_moved: String = str(zm._seam_gap_log_keys.get(BODY_ID, ""))

	var checks: int = 0
	var failed: int = 0

	checks += 1
	if key_first == "":
		failed += 1
		print("FAIL: L1 the first gap note set no key -- the recorder never ran")
	elif key_moved != key_first:
		failed += 1
		print("FAIL: L1 a body that moved 1 cm spoke again (key '%s' -> '%s'): the dedupe key carries the live message" % [key_first, key_moved])
	else:
		print("PASS: L1 one centimetre inside the bucket stays quiet (key '%s')" % key_first)

	# A different bucket must speak: the dedupe is a rate, not a mute.
	body.global_position = Vector3(1200.0, 0.0, 3420.0)
	zm._record_seam_gap(body, null, 2117.0, "no zone region holds %s" % str(body.global_position), "beyond_reach")
	var key_far: String = str(zm._seam_gap_log_keys.get(BODY_ID, ""))
	checks += 1
	if key_far == key_moved:
		failed += 1
		print("FAIL: L2 twenty metres away kept the old key ('%s') -- a new bucket never speaks" % key_far)
	else:
		print("PASS: L2 a new 10 m bucket speaks (key '%s')" % key_far)

	# A different KIND at the same spot must speak: the note names what changed.
	zm._record_seam_gap(body, null, 2117.0, "no zone region holds %s: seat refuses this body" % str(body.global_position), "seat_refuses_body")
	var key_kind: String = str(zm._seam_gap_log_keys.get(BODY_ID, ""))
	checks += 1
	if key_kind == key_far:
		failed += 1
		print("FAIL: L3 a different refusal kind kept the old key ('%s') -- the change is silent" % key_kind)
	else:
		print("PASS: L3 a different refusal kind speaks at the same spot (key '%s')" % key_kind)

	checks += 1
	if key_first.count("|") != 2 or key_first.find("2137") != -1:
		failed += 1
		print("FAIL: L4 the key is not zone|kind|bucket ('%s')" % key_first)
	else:
		print("PASS: L4 the key is zone|kind|bucket with no live distance in it ('%s')" % key_first)

	body.queue_free()
	print("=== SEAM GAP LOG RATE: %d checks, %d failed ===" % [checks, failed])
	print("%s test_seam_gap_log_rate" % ("PASS" if failed == 0 else "FAIL"))
	quit(0 if failed == 0 else 1)
