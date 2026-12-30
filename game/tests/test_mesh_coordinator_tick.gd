## test_mesh_coordinator_tick.gd -- receipt for the TCP mesh broker transport
## and the coordinator's targeted cross-shard routing tick (T144-SYN-EMGD9).
##
## Legs:
##   1. TcpShardBus opens against the real mesh-broker sidecar and fails
##      honestly when no broker answers.
##   2. Two buses round-trip through the broker: publish fans out to the OTHER
##      subscriber, the publisher never hears its own message (no echo).
##   3. CoordinatorService bound to the TCP bus routes a real shard request to
##      the target shard's own topic: explicit target_shard resolves as
##      "shard", target_player resolves from the roster as "player", unknown
##      targets are dropped, roster_add updates the roster through the same
##      tick pipe, non-target shards receive nothing, and the tick cost stays
##      inside COORDINATOR_TICK_BUDGET_US (50 ms).
##
## Run: cd game && godot --headless --path . --script res://tests/test_mesh_coordinator_tick.gd
extends SceneTree

const TCP_BUS_PATH := "res://core/mesh/tcp_shard_bus.gd"
const COORDINATOR_PATH := "res://core/services/coordinator_service.gd"
const BUDGET_US: int = 50000

var _passed: int = 0
var _failed: int = 0
var _broker_pid: int = -1
var _port: int = 0
var _env_saved: Dictionary = {}


func _initialize() -> void:
	print("--- MESH COORDINATOR TICK ---")
	await process_frame
	_save_env()
	_port = 18000 + (OS.get_process_id() % 1000)
	var broker_script: String = ProjectSettings.globalize_path("res://").path_join("../srv/mesh-broker/main.py").simplify_path()
	if not FileAccess.file_exists(broker_script):
		_fail("mesh broker script missing at %s" % broker_script)
		_finish()
		return
	OS.set_environment("MESH_BROKER_HOST", "127.0.0.1")
	OS.set_environment("MESH_BROKER_PORT", str(_port))
	_broker_pid = OS.create_process("python3", [broker_script], false)
	if _broker_pid <= 0:
		_fail("could not spawn the mesh broker")
		_finish()
		return
	if not _wait_broker():
		_fail("mesh broker did not accept connections on port %d" % _port)
		_cleanup()
		_finish()
		return
	await _test_open_and_fail_honest()
	await _test_round_trip()
	await _test_coordinator_routes()
	_cleanup()
	_finish()


func _wait_broker() -> bool:
	var deadline: int = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var probe = load(TCP_BUS_PATH).new()
		if probe.open({"host": "127.0.0.1", "port": _port}) == 0:
			probe.close()
			return true
		OS.delay_msec(50)
	return false


func _test_open_and_fail_honest() -> void:
	var bus = load(TCP_BUS_PATH).new()
	_assert(bus.open({"host": "127.0.0.1", "port": _port}) == 0, "tcp bus opens against the live broker")
	_assert(bus.healthy(), "live tcp bus reports healthy")
	_assert(bus.get_id() == "tcp", "tcp bus reports id 'tcp'")
	bus.close()
	var dead = load(TCP_BUS_PATH).new()
	var rc: int = dead.open({"host": "127.0.0.1", "port": 1})
	_assert(rc != 0, "tcp bus open() fails honestly with no broker")
	_assert(not dead.healthy(), "failed tcp bus reports unhealthy")
	_assert(dead.poll("t").is_empty(), "failed tcp bus polls empty")
	await process_frame


func _test_round_trip() -> void:
	var a = load(TCP_BUS_PATH).new()
	a.open({"host": "127.0.0.1", "port": _port})
	a.set_self_id("rt_a")
	a.subscribe("rt")
	var b = load(TCP_BUS_PATH).new()
	b.open({"host": "127.0.0.1", "port": _port})
	b.set_self_id("rt_b")
	b.subscribe("rt")
	# The broker handles sub lines asynchronously; let them land first.
	await _wait_ms(120)
	var sent: int = a.publish("rt", {"n": 7})
	_assert(sent == 1, "tcp publish reports the line was written")
	var got: Array = []
	var deadline: int = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and got.is_empty():
		got.append_array(b.poll("rt"))
		if got.is_empty():
			OS.delay_msec(5)
	_assert(got.size() == 1 and int(got[0].get("n", 0)) == 7, "the other subscriber drains the published message")
	_assert(a.poll("rt").is_empty(), "the publisher does not receive its own fan-out (no echo)")
	_assert(b.poll("rt").is_empty(), "a drained tcp inbox stays drained")
	# Topic isolation: mail for another topic waits for that topic's poll.
	b.subscribe("rt_other")
	await _wait_ms(120)
	a.publish("rt_other", {"x": 1})
	await _wait_ms(80)
	_assert(b.poll("rt").is_empty(), "mail for another topic is not returned by poll(topic)")
	var other: Array = []
	deadline = Time.get_ticks_msec() + 1000
	while Time.get_ticks_msec() < deadline and other.is_empty():
		other.append_array(b.poll("rt_other"))
		if other.is_empty():
			OS.delay_msec(5)
	_assert(other.size() == 1 and int(other[0].get("x", 0)) == 1, "the other topic drains on its own poll")
	a.close()
	b.close()
	await process_frame


func _test_coordinator_routes() -> void:
	OS.set_environment("SHARD_BUS_BACKEND", "tcp")
	OS.set_environment("MESH_BROKER_PORT", str(_port))
	OS.set_environment("START_MODE", "coordinator")
	OS.set_environment("SHARD_ID", "")
	var coord = load(COORDINATOR_PATH).new()
	root.add_child(coord)
	await process_frame
	await process_frame
	if coord.bus() == null or coord.bus().get_id() != "tcp":
		_fail("coordinator did not bind the tcp bus")
		coord.queue_free()
		return
	_assert(coord.COORDINATOR_TICK_BUDGET_US == BUDGET_US, "coordinator tick budget constant is 50 ms")
	_assert(coord.COORDINATOR_TICK_BUDGET_MS == 50.0, "coordinator tick budget ms is 50.0")
	# Isolate from any state the autoload instance persisted in this process.
	coord._shards.clear()
	coord._player_shard_map.clear()
	coord._player_presence.clear()
	coord.register_shard("shard_a", {"name": "shard_a", "player_count": 0, "status": "online", "max_players": 100})
	coord.register_shard("shard_b", {"name": "shard_b", "player_count": 0, "status": "online", "max_players": 100})
	var a_bus = load(TCP_BUS_PATH).new()
	a_bus.open({"host": "127.0.0.1", "port": _port})
	a_bus.set_self_id("shard_a")
	a_bus.subscribe(coord.shard_topic("shard_a"))
	var b_bus = load(TCP_BUS_PATH).new()
	b_bus.open({"host": "127.0.0.1", "port": _port})
	b_bus.set_self_id("shard_b")
	b_bus.subscribe(coord.shard_topic("shard_b"))
	await _wait_ms(120)

	# Roster arrives through the same ROUTE_TOPIC pipe as gameplay routes.
	a_bus.publish(coord.ROUTE_TOPIC, {
		"event_type": coord.MSG_SHARD_ROUTE,
		"source_shard": "shard_b",
		"source_entity_id": "p_b_1",
		"hlc_timestamp": 1001,
		"payload": {"kind": "roster_add", "player_id": "p_b_1", "count": 1},
	})
	await _wait_ms(100)
	var roster_seen: int = 0
	var deadline: int = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and roster_seen == 0:
		var r: Dictionary = coord.coordinator_tick()
		roster_seen += int(r.get("roster", 0))
		if roster_seen == 0:
			OS.delay_msec(5)
	_assert(roster_seen == 1, "roster_add is consumed by the coordinator tick")
	_assert(coord._player_shard_map.get("p_b_1", "") == "shard_b", "roster_add maps the player to its shard")

	# Two routable events (explicit target + roster-resolved player) and one
	# event whose target shard is unknown (dropped).
	a_bus.publish(coord.ROUTE_TOPIC, {
		"event_type": coord.MSG_SHARD_ROUTE,
		"source_shard": "shard_a",
		"source_entity_id": "p_a_1",
		"hlc_timestamp": 1002,
		"payload": {"kind": "event", "seq": 11, "target_shard": "shard_b"},
	})
	a_bus.publish(coord.ROUTE_TOPIC, {
		"event_type": coord.MSG_SHARD_ROUTE,
		"source_shard": "shard_a",
		"source_entity_id": "p_a_2",
		"hlc_timestamp": 1003,
		"payload": {"kind": "event", "seq": 12, "target_player": "p_b_1"},
	})
	a_bus.publish(coord.ROUTE_TOPIC, {
		"event_type": coord.MSG_SHARD_ROUTE,
		"source_shard": "shard_a",
		"source_entity_id": "p_a_3",
		"hlc_timestamp": 1004,
		"payload": {"kind": "event", "seq": 13, "target_shard": "shard_missing"},
	})
	await _wait_ms(100)
	var routed: int = 0
	var dropped: int = 0
	var by_player: int = 0
	var by_shard: int = 0
	var tick_ok: bool = true
	var max_tick_us: int = 0
	deadline = Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline and (routed < 2 or dropped < 1):
		var res: Dictionary = coord.coordinator_tick()
		routed += int(res.get("routed", 0))
		dropped += int(res.get("dropped", 0))
		by_player += int(res.get("by_player", 0))
		by_shard += int(res.get("by_shard", 0))
		var tu: int = int(res.get("tick_us", 0))
		if tu > max_tick_us:
			max_tick_us = tu
		if tu < 0 or tu >= BUDGET_US or bool(res.get("over_budget", false)):
			tick_ok = false
		if routed < 2 or dropped < 1:
			OS.delay_msec(5)
	_assert(routed == 2, "coordinator routed the two valid events")
	_assert(dropped == 1, "coordinator dropped the event with an unknown target")
	_assert(by_shard == 1, "explicit target_shard resolved as a shard route")
	_assert(by_player == 1, "target_player resolved from the roster as a player route")
	_assert(tick_ok, "every coordinator tick stayed inside the 50 ms budget (max %d us)" % max_tick_us)
	_assert(max_tick_us < BUDGET_US, "coordinator tick max is below 50000 us (got %d)" % max_tick_us)

	var got: Array = []
	deadline = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and got.size() < 2:
		for raw in b_bus.poll(coord.shard_topic("shard_b")):
			if raw is Array:
				got.append_array(raw)
			else:
				got.append(raw)
		if got.size() < 2:
			OS.delay_msec(5)
	_assert(got.size() == 2, "the target shard bus received exactly the two routed events")
	var target_ok: bool = true
	var source_ok: bool = true
	var type_ok: bool = true
	var seqs: Array = []
	var routed_bys: Dictionary = {}
	for msg in got:
		if not (msg is Dictionary):
			type_ok = false
			continue
		type_ok = type_ok and str(msg.get("event_type", "")) == coord.MSG_SHARD_ROUTED
		target_ok = target_ok and str(msg.get("target_shard", "")) == "shard_b"
		source_ok = source_ok and str(msg.get("source_shard", "")) == "shard_a"
		seqs.append(int(msg.get("payload", {}).get("seq", 0)))
		routed_bys[str(msg.get("routed_by", ""))] = true
	_assert(type_ok, "routed envelope event_type is shard_routed")
	_assert(target_ok, "routed envelope names the target shard")
	_assert(source_ok, "routed envelope preserves the source shard")
	_assert(seqs.has(11) and seqs.has(12), "routed payloads preserve their seq (11 and 12)")
	_assert(routed_bys.has("player") and routed_bys.has("shard"), "routed_by covers both player and shard resolution")

	# Batch leg: one Array publish carrying two route requests is flattened and
	# routed event by event; the target receives both in one Array envelope.
	a_bus.publish(coord.ROUTE_TOPIC, [
		{
			"event_type": coord.MSG_SHARD_ROUTE,
			"source_shard": "shard_a",
			"source_entity_id": "p_a_4",
			"hlc_timestamp": 1005,
			"payload": {"kind": "event", "seq": 14, "target_shard": "shard_b"},
		},
		{
			"event_type": coord.MSG_SHARD_ROUTE,
			"source_shard": "shard_a",
			"source_entity_id": "p_a_5",
			"hlc_timestamp": 1006,
			"payload": {"kind": "event", "seq": 15, "target_shard": "shard_b"},
		},
	])
	await _wait_ms(100)
	var more: int = 0
	deadline = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and more < 2:
		var rb: Dictionary = coord.coordinator_tick()
		more += int(rb.get("routed", 0))
		if more < 2:
			OS.delay_msec(5)
	_assert(more == 2, "an Array batch of two route requests is routed event by event")
	var got_batch: Array = []
	deadline = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and got_batch.size() < 2:
		for raw2 in b_bus.poll(coord.shard_topic("shard_b")):
			if raw2 is Array:
				got_batch.append_array(raw2)
			else:
				got_batch.append(raw2)
		if got_batch.size() < 2:
			OS.delay_msec(5)
	var batch_seqs: Array = []
	for msg2 in got_batch:
		if msg2 is Dictionary:
			batch_seqs.append(int(msg2.get("payload", {}).get("seq", 0)))
	_assert(got_batch.size() == 2 and batch_seqs.has(14) and batch_seqs.has(15),
		"the target received both batched route requests intact")
	await _wait_ms(80)
	_assert(a_bus.poll(coord.shard_topic("shard_a")).is_empty(), "non-target shard receives no routed traffic")

	var stats: Dictionary = coord.get_coordinator_stats()
	_assert(int(stats.get("routed_total", -1)) == 4, "stats routed_total is 4")
	_assert(int(stats.get("dropped_total", -1)) == 1, "stats dropped_total is 1")
	_assert(int(stats.get("by_player_total", -1)) == 1, "stats by_player_total is 1")
	_assert(int(stats.get("by_shard_total", -1)) == 3, "stats by_shard_total is 3")
	_assert(int(stats.get("roster_messages", -1)) == 1, "stats roster_messages is 1")
	_assert(int(stats.get("tick_count", 0)) >= 2, "stats counts every coordinator tick")
	_assert(float(stats.get("budget_ms", 0.0)) == 50.0, "stats report the 50 ms tick budget")
	_assert(int(stats.get("budget_us", 0)) == BUDGET_US, "stats report the 50000 us tick budget")
	_assert(int(stats.get("registered_shards", -1)) == 2, "stats report the two registered shards")
	_assert(int(stats.get("roster_players", -1)) == 1, "stats report one roster player")
	_assert(int(stats.get("batch_max", 0)) >= 2, "stats report the largest route batch")
	var shard_b: Dictionary = coord.get_shard_info("shard_b")
	_assert(int(shard_b.get("player_count", -1)) == 1, "roster_add updated shard_b player_count")
	a_bus.close()
	b_bus.close()
	coord.queue_free()
	await process_frame
	await _wait_ms(50)


func _wait_ms(ms: int) -> void:
	var deadline: int = Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		OS.delay_msec(1)


func _cleanup() -> void:
	if _broker_pid > 0:
		OS.kill(_broker_pid)
		_broker_pid = -1
		OS.delay_msec(50)
	_restore_env()


func _save_env() -> void:
	for k in ["SHARD_BUS_BACKEND", "MESH_BROKER_HOST", "MESH_BROKER_PORT", "START_MODE", "SHARD_ID"]:
		_env_saved[k] = OS.get_environment(k)


func _restore_env() -> void:
	for k in _env_saved:
		OS.set_environment(k, str(_env_saved[k]))


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("PASS: ", label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failed += 1
	print("FAIL: ", label)


func _finish() -> void:
	print("--- MESH COORDINATOR TICK: %d passed / %d failed ---" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
