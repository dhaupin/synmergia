## client_capacity.gd -- the measured per-client tick budget law.
##
## The shard's client cap must be DERIVED from a measured per-client cost, not
## asserted as a round number. `max_clients(budget, per_client)` answers "how
## many clients fit one tick's budget at a measured per-client cost"; the shard
## measures that cost each tick (bundle + broadcast per peer) and reports the
## derived cap beside the run, and the soak summary refuses a run whose client
## count exceeds its own measured cap.
##
## No class_name (autoload-collision rule); callers preload this path. Pure
## arithmetic plus one timing helper -- no state, no autoload dependency, so a
## script-mode test can pin it.
extends RefCounted

## The transport's hard seat bound. A budget can never raise the cap above this;
## `mesh_shard.gd` refuses a seat_cap outside 1..HARD_CAP.
const HARD_CAP: int = 512


## Microseconds per client for `clients` clients costing `total_us`. Returns 0.0
## when there are no clients (an empty broadcast costs nothing per client).
static func per_client_us(total_us: int, clients: int) -> float:
	if clients <= 0:
		return 0.0
	return float(total_us) / float(clients)


## The budget-derived maximum client count: how many `per_client_us_value`
## clients fit inside `budget_us`. Returns 0 as the "no budget bound" sentinel
## when the per-client cost is non-positive (callers fall back to HARD_CAP);
## never returns less than 1 for a positive cost. Not clamped to HARD_CAP --
## that clamp belongs to the caller so the law stays a pure budget quotient.
static func max_clients(budget_us: int, per_client_us_value: float) -> int:
	if per_client_us_value <= 0.0:
		return 0
	return maxi(1, int(floor(float(budget_us) / per_client_us_value)))


## True when `clients` at `per_client_us_value` each fit inside `budget_us`.
## A zero/negative cost or zero clients always fits (nothing to bound).
static func fits(clients: int, per_client_us_value: float, budget_us: int) -> bool:
	if clients <= 0 or per_client_us_value <= 0.0:
		return true
	return float(clients) * per_client_us_value <= float(budget_us)


## The cap a shard should honour: the budget quotient, but never above the
## transport's HARD_CAP. A non-positive per-client cost yields HARD_CAP.
static func effective_cap(budget_us: int, per_client_us_value: float) -> int:
	var budget_cap: int = max_clients(budget_us, per_client_us_value)
	if budget_cap <= 0:
		return HARD_CAP
	return mini(HARD_CAP, budget_cap)


## Time `iterations` calls of `work` and return the per-iteration microseconds.
## A real measurement the caller feeds to `max_clients`; nothing is asserted
## here. Returns 0.0 for a non-positive iteration count.
static func measure_us(iterations: int, work: Callable) -> float:
	if iterations <= 0 or not work.is_valid():
		return 0.0
	var t0: int = Time.get_ticks_usec()
	for i in range(iterations):
		work.call(i)
	var dt: int = Time.get_ticks_usec() - t0
	return float(dt) / float(iterations)
