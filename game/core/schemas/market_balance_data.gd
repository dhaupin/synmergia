## MarketBalanceData - the player market's listing clock.
##
## A listing is not forever (round 108): after `listing_hours` the board takes
## it down and returns the held item to the seller's bag. The hours are DATA
## (`data/balance/market_balance.tres`, read through
## `DataService.get_market_balance()`); a missing or malformed record means the
## market refuses to post rather than inventing a lifetime in code.
extends Resource
class_name MarketBalanceData

const DATA_ID: String = "market_balance"

@export var id: String = DATA_ID

## Hours a listing stays on the board before it expires (>= 1).
@export var listing_hours: int = 72


func is_valid() -> bool:
	if id.is_empty():
		return false
	if listing_hours < 1:
		return false
	return true
