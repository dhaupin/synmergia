## test_shard_client_capacity.gd -- the measured per-client tick budget law.
##
## T0G06T-SYN-MXTAX (SCALE round): the shard's client cap must be DERIVED from
## a measured per-client tick cost, not asserted as a round number. This pins
## the law (core/mesh/client_capacity.gd), MEASURES a real per-client unit of
## work, and checks the shard is wired to report the derived cap and its honesty.
##
## Legs:
##   A. max_clients() is the budget quotient (exact, with negative controls).
##   B. per_client_us() divides, and 0 clients costs 0 per client.
##   C. fits() is the same law, inclusive at the boundary.
##   D. effective_cap() clamps the quotient to HARD_CAP.
##   E. a REAL measurement: the per-client state-row unit is timed; 100 clients
##      (the soak size) fit the 50 ms budget at the measured cost.
##   F. wiring: HARNESS_MAX_SEATS is the law's HARD_CAP and the shard emits
##      tick_us_per_client_max / tick_us_per_client_p99 / cap_derived /
##      cap_honest from a measured cost, deriving the cap from the p99.
##   G. the ESTIMATOR (T0G08Q-SYN-6515B): the cap reads the p99 of the
##      full-load samples, so one scheduler hiccup cannot invent a short cap
##      -- and a real overload still fails (most samples above the budget).
##
## Run: cd game && godot --headless --path . --script res://tests/test_shard_client_capacity.gd
extends SceneTree

const ClientCapacity := preload("res://core/mesh/client_capacity.gd")
const TickLatencyHist := preload("res://core/mesh/tick_latency_hist.gd")
const BUDGET_US: int = 50000
const SHARD_SRC := "res://tests/support/mesh_shard.gd"

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	print("--- SHARD CLIENT CAPACITY (measured cap law) ---")
	_test_max_clients()
	_test_per_client()
	_test_fits()
	_test_effective_cap()
	_test_real_measurement()
	_test_wiring()
	_test_estimator()
	print("SHARD CLIENT CAPACITY: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("PASS: " + label)
	else:
		_failed += 1
		print("FAIL: " + label)


func _test_max_clients() -> void:
	_ok(ClientCapacity.max_clients(BUDGET_US, 100.0) == 500, "A 500 clients at 100 us each fill 50 ms")
	_ok(ClientCapacity.max_clients(BUDGET_US, 250.0) == 200, "A 200 clients at 250 us each fill 50 ms")
	_ok(ClientCapacity.max_clients(BUDGET_US, 1.0e9) == 1, "A a huge per-client cost floors to 1, never 0")
	_ok(ClientCapacity.max_clients(BUDGET_US, 0.0) == 0, "A a zero cost returns the unbounded sentinel 0")
	_ok(ClientCapacity.max_clients(BUDGET_US, 100.0) != 499, "A negative control: 500 is not 499")
	_ok(ClientCapacity.max_clients(BUDGET_US, 100.0) != 501, "A negative control: 500 is not 501")


func _test_per_client() -> void:
	_ok(is_equal_approx(ClientCapacity.per_client_us(50000, 500), 100.0), "B 50000 us / 500 clients = 100 us")
	_ok(ClientCapacity.per_client_us(12345, 0) == 0.0, "B zero clients costs 0 per client")


func _test_fits() -> void:
	_ok(ClientCapacity.fits(500, 100.0, BUDGET_US), "C 500 x 100 us fits exactly")
	_ok(not ClientCapacity.fits(501, 100.0, BUDGET_US), "C 501 x 100 us does not fit")
	_ok(ClientCapacity.fits(0, 100.0, BUDGET_US), "C zero clients always fits")


func _test_effective_cap() -> void:
	_ok(ClientCapacity.HARD_CAP == 512, "D the transport hard cap is 512")
	_ok(ClientCapacity.effective_cap(BUDGET_US, 100.0) == 500, "D a 500-client quotient is under the hard cap")
	_ok(ClientCapacity.effective_cap(BUDGET_US, 1.0) == ClientCapacity.HARD_CAP, "D a 50000-client quotient clamps to HARD_CAP")
	_ok(ClientCapacity.effective_cap(BUDGET_US, 0.0) == ClientCapacity.HARD_CAP, "D an unbounded cost yields HARD_CAP")


func _test_real_measurement() -> void:
	var work: Callable = func(i: int) -> void:
		var row: Dictionary = {
			"id": "p_%d" % i,
			"pos": Vector3(float(i), 0.0, float(i % 10)),
			"hp": 100 - (i % 100),
			"mp": 50 + (i % 25),
			"flags": i & 7,
		}
		var _bytes: PackedByteArray = var_to_bytes(row)
	var per_client: float = ClientCapacity.measure_us(20000, work)
	print("  measured per-client unit: %.3f us" % per_client)
	_ok(per_client > 0.0, "E a real per-client state-row unit measures above 0 us")
	_ok(ClientCapacity.fits(100, per_client, BUDGET_US), "E 100 clients (the soak size) fit 50 ms at the measured cost")
	_ok(ClientCapacity.max_clients(BUDGET_US, per_client) >= 100, "E the derived cap at the measured cost is at least 100")
	var too_many: int = ClientCapacity.max_clients(BUDGET_US, per_client) + 1
	_ok(not ClientCapacity.fits(too_many, per_client, BUDGET_US), "E negative control: one past the derived cap does not fit")


func _test_wiring() -> void:
	var f := FileAccess.open(SHARD_SRC, FileAccess.READ)
	if f == null:
		_failed += 1
		print("FAIL: F cannot read %s" % SHARD_SRC)
		return
	var src: String = f.get_as_text()
	f.close()
	_ok(src.find("HARNESS_MAX_SEATS: int = ClientCapacity.HARD_CAP") != -1, "F HARNESS_MAX_SEATS is the law's HARD_CAP (one source)")
	_ok(src.find("ClientCapacity.per_client_us") != -1, "F the shard measures per-client cost with the law")
	_ok(src.find("tick_us_per_client_max") != -1, "F the shard reports the measured per-client cost")
	_ok(src.find("tick_us_per_client_p99") != -1, "F the shard reports the p99 per-client cost the cap rides on")
	_ok(src.find("_per_client_hist.percentile(0.99)") != -1, "F the cap reads the p99 of the full-load samples")
	_ok(src.find("_pass_cost_us += bundle_cost + broadcast_cost") != -1, "F a sample SUMS the ticks that carried one full pass")
	_ok(src.find("if _tick_slice_done:") != -1 and src.find("_pass_active = false") != -1, "F only a COMPLETED pass is a sample")
	_ok(src.find("per_client_us(broadcast_cost, maxi(1, visited))") == -1, "F negative control: no sliced tick's broadcast is projected onto the whole set")
	_ok(src.find("full_passes=%d") != -1, "F the shard reports how many passes it measured")
	_ok(src.find("effective_cap(TICK_BUDGET_US, float(per_client_p99))") != -1, "F the derived cap is the law applied to that p99")
	_ok(src.find("_bcast_us_per_client_max") == -1, "F negative control: no worst-sample field feeds the cap any more")
	_ok(src.find("cap_derived") != -1 and src.find("cap_honest") != -1, "F the shard reports the derived cap and its honesty")


## G. The estimator: CI's 6x100 run measured a 604 us/peer worst tick beside a
## healthy p99 on the same shard. The cap must follow the p99 (worst sample
## reported, not obeyed), and must still refuse a shard that is genuinely over.
func _test_estimator() -> void:
	var ci_shape = TickLatencyHist.new()
	for i in range(99):
		ci_shape.add(41)
	ci_shape.add(1200)
	var ci_p99: int = ci_shape.percentile(0.99)
	_ok(ci_p99 <= 100, "G one 1200 us hiccup among 99 healthy ticks leaves the p99 at the healthy bucket (p99=%d)" % ci_p99)
	_ok(ClientCapacity.effective_cap(BUDGET_US, float(ci_p99)) >= 100, "G the p99-derived cap still covers 100 clients (the CI shape passes)")
	_ok(ClientCapacity.effective_cap(BUDGET_US, float(ci_shape.max_us)) < 100, "G negative control: the worst-sample cap would refuse the same healthy run (the bug)")

	var overload = TickLatencyHist.new()
	for i in range(99):
		overload.add(700)
	overload.add(800)
	var overload_p99: int = overload.percentile(0.99)
	_ok(overload_p99 >= 700, "G a shard that pays 700 us/peer on most ticks reads its p99 there (p99=%d)" % overload_p99)
	_ok(ClientCapacity.effective_cap(BUDGET_US, float(overload_p99)) < 100, "G the same law still refuses 100 clients on a genuinely overloaded shard")
	_ok(not ClientCapacity.fits(100, float(overload_p99), BUDGET_US), "G fits() agrees: 100 clients at that p99 do not fit one 50 ms tick")

	var boundary = TickLatencyHist.new()
	for i in range(100):
		boundary.add(500)
	_ok(ClientCapacity.effective_cap(BUDGET_US, float(boundary.percentile(0.99))) == 100, "G the boundary is inclusive: 500 us/peer derives exactly 100")
