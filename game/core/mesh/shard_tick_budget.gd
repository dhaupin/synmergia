## shard_tick_budget.gd -- reusable per-tick wall-clock budget and carry queue
## for the mesh scale shard harness (T151-SYN-16B6T round 10).
##
## One shard tick must stop starting new work at its deadline (default 50 ms)
## and carry the remainder to the next tick. This helper owns the clock math,
## the deferred-tick counter and the FIFO carry queues shared by mesh_shard.gd,
## mesh_packed_shard.gd and the deterministic mesh_tick_budget_probe.gd.
## No class_name (autoload-collision rule); callers preload this path.
extends RefCounted

const DEFAULT_TICK_BUDGET_US: int = 50000
const CHECK_STRIDE: int = 1
const DRAIN_RESERVE_US: int = 1000

var budget_us: int = DEFAULT_TICK_BUDGET_US
## Callable returning monotonic microseconds. The shard scripts pass the wall
## clock (default); the probe injects a virtual clock to test stall/carry.
var clock: Callable = Callable()
var start_us: int = 0
var deferred_this_tick: bool = false
var deferred_ticks_total: int = 0
## FIFO carry queues: routed messages and outbound route work. Items stay in
## order; drain_pending removes only the processed prefix.
var pending_routed: Array = []
var pending_routed_max: int = 0
var pending_emit: Array = []
var pending_emit_max: int = 0


func _init(p_budget_us: int = DEFAULT_TICK_BUDGET_US, p_clock: Callable = Callable()) -> void:
	budget_us = maxi(1, p_budget_us)
	if p_clock.is_valid():
		clock = p_clock
	else:
		clock = Callable(Time, "get_ticks_usec")


func now_us() -> int:
	return int(clock.call())


func begin_tick(p_start_us: int = -1) -> void:
	start_us = p_start_us if p_start_us >= 0 else now_us()
	deferred_this_tick = false


func elapsed_us() -> int:
	return now_us() - start_us


func remaining_us() -> int:
	return maxi(0, budget_us - elapsed_us())


func expired(reserve_us: int = 0) -> bool:
	return elapsed_us() + reserve_us >= budget_us


func note_deferred() -> void:
	deferred_this_tick = true


## Call once at the end of every tick. Returns true when the tick carried work.
func finish_tick() -> bool:
	if deferred_this_tick:
		deferred_ticks_total += 1
	return deferred_this_tick


func enqueue_routed(items: Array) -> void:
	if items.is_empty():
		return
	pending_routed.append_array(items)
	if pending_routed.size() > pending_routed_max:
		pending_routed_max = pending_routed.size()


func enqueue_emit(items: Array) -> void:
	if items.is_empty():
		return
	pending_emit.append_array(items)
	if pending_emit.size() > pending_emit_max:
		pending_emit_max = pending_emit.size()


func pending_routed_count() -> int:
	return pending_routed.size()


func pending_emit_count() -> int:
	return pending_emit.size()


## Drain one FIFO queue under the current tick deadline. `apply` is called for
## each item in order. The deadline is checked before each item (leaving a
## 1 ms reserve for tick epilogue); when it has elapsed the unprocessed suffix
## is kept for the next tick and the tick is marked deferred. Returns items
## processed.
func drain_pending(kind: String, apply: Callable) -> int:
	var queue: Array = pending_routed if kind == "routed" else pending_emit
	var n: int = queue.size()
	if n == 0:
		return 0
	var i: int = 0
	while i < n:
		if expired(DRAIN_RESERVE_US):
			note_deferred()
			break
		apply.call(queue[i])
		i += 1
	if i > 0:
		var rest: Array = queue.slice(i)
		if kind == "routed":
			pending_routed = rest
		else:
			pending_emit = rest
	return i


## Exit-only lossless drain: process everything still queued without a budget
## check. Callers report the pre-flush pending count honestly.
func flush_pending(kind: String, apply: Callable) -> int:
	var queue: Array = pending_routed if kind == "routed" else pending_emit
	var n: int = queue.size()
	for i in range(n):
		apply.call(queue[i])
	if kind == "routed":
		pending_routed = []
	else:
		pending_emit = []
	return n
