## KillRewardBalanceData - the kill reward curve as authored data (#180).
##
## `kill_rewards.gd` carried its own "one tunable table": XP and gold per
## enemy level, the grey-kill floor, the lowbie-farming cap and the level
## spread that reaches the floor. Those are content.
##
## What stays in the service is the ALGORITHM: which combatant gets credit,
## the level-gap formula, the party split and the grant path.
##
## Two constants in the old table never had a reader and are NOT authored
## here, because a value with no formula is not a value:
##   - XP_PER_KILLER_LEVEL / GOLD_PER_KILLER_LEVEL -- the fallback only ever
##     multiplied the ENEMY's level; a killer-level term was never added.
##   - (the cap below is authored, and `_level_scale` now actually clamps to
##     it, so it has a reader for the first time.)
##
## No fallback catalog: the fields start at 0, `is_valid()` refuses the
## record, and the service REFUSES a kill reward by name (no XP, no gold, no
## `kill_rewarded` event) rather than paying zero and looking like a kill
## that was simply worth nothing.
extends Resource
class_name KillRewardBalanceData

const DATA_ID: String = "kill_reward_balance"

@export var id: String = DATA_ID

## Base reward per ENEMY level, used when the enemy carries no EnemyData.
@export var xp_per_enemy_level: int = 0
@export var gold_per_enemy_level: int = 0

## Multiplier floor for a grey kill, and the ceiling the curve clamps to.
@export var min_reward_scale: float = 0.0
@export var max_reward_scale: float = 0.0

## A killer this many levels above the enemy gets the floor.
@export var grey_level_spread: int = 0

static var _current: KillRewardBalanceData = null


static func install(record: KillRewardBalanceData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> KillRewardBalanceData:
	return _current


func is_valid() -> bool:
	if xp_per_enemy_level <= 0 or gold_per_enemy_level <= 0:
		return false
	if min_reward_scale <= 0.0 or max_reward_scale <= 0.0:
		return false
	if min_reward_scale > max_reward_scale:
		return false
	if grey_level_spread < 1:
		return false
	return true
