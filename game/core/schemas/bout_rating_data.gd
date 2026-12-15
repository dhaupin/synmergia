## BoutRatingData - the RANKED rating ladder, as authored data.
##
## BoutHostService already owns the win/loss gates and the payout ledger; it
## had no rating at all, so a bout paid XP and gold and left no standing behind.
## This record owns the numbers that ladder uses, so a season retune is an edit
## to `data/balance/bout_ratings.tres`, not a code change (AGENTS.md: define
## from schema + data).
##
## The law is Elo, in the open:
##
##   expected  = 1 / (1 + 10 ^ ((opponent - own) / scale))
##   delta     = round(k_factor * (score - expected))       score: 1 win, 0 loss
##   k_factor  = even_gain * 2
##
## `even_gain` is the AUTHORED number a player actually feels: two fighters at
## the same rating are an even match, so expected is 0.5 and each side moves
## exactly `even_gain` (16 by default). Everything else follows from the curve:
## a win over a STRONGER opponent pays more than 16, a win over a weaker one
## pays less, and a LOSS to a weaker opponent costs more than 16.
##
## Two rules are NOT Elo, and they are decisions, not oversights:
##   - a DRAW moves neither rating. The clock running out is not evidence that
##     either fighter was better, so the bout is recorded and no points move.
##     (A strict Elo draw against a stronger opponent would pay the underdog.)
##   - a WIN never pays less than `min_gain`, so beating a far weaker opponent
##     still moves the ladder rather than reading as "nothing happened".
##
## No fallback ladder in code: a missing or malformed record makes the service
## REFUSE to rate (and say so by name), because a second copy of these numbers
## is exactly the drift this file exists to prevent.
extends Resource
class_name BoutRatingData

const DATA_ID: String = "bout_ratings"

## The record's own id, carried the way every balance record carries one
## (`combat_balance_data.gd` declares the same field). `test_data_naming_lint`
## fails a record that authors a field its schema does not declare, which is how
## this line came to exist: the .tres authored `id` and the schema had only the
## const, so the value was dropped on load while the lint named it a phantom.
@export var id: String = DATA_ID

## The starting rating of a fighter with no record (a fresh challenger).
@export var starting_rating: int = 1200

## The points an EVEN match moves each side. k_factor is twice this.
@export var even_gain: int = 16

## The Elo curve width, in rating points. 400 means a 400-point gap is a
## 10:1 expected score.
@export var scale: float = 400.0

## A win never pays less than this, however weak the opponent.
@export var min_gain: int = 4

## The ladder's ends. A rating is clamped here, never left out of range.
@export var ceiling: int = 3000
@export var floor_rating: int = 0


func is_valid() -> bool:
	if starting_rating <= 0:
		return false
	if even_gain <= 0:
		return false
	if scale <= 0.0:
		return false
	if min_gain < 0 or min_gain > even_gain:
		return false
	if ceiling <= starting_rating:
		return false
	if floor_rating < 0 or floor_rating >= starting_rating:
		return false
	return true


## The Elo k-factor this record implies. One read, so no caller inlines it.
func k_factor() -> int:
	return even_gain * 2


## The score the curve expects from `own` against `opponent` (0..1).
func expected_score(own: int, opponent: int) -> float:
	var gap: float = float(opponent - own) / scale
	return 1.0 / (1.0 + pow(10.0, gap))


## The rating CHANGE for one bout. `won` false scores 0, which is a loss.
## A draw is not a case here on purpose: the service moves nothing on a draw.
func delta(own: int, opponent: int, won: bool) -> int:
	var score: float = 1.0 if won else 0.0
	var raw: float = float(k_factor()) * (score - expected_score(own, opponent))
	var moved: int = int(round(raw))
	if won and moved < min_gain:
		moved = min_gain
	return moved


## Apply one bout to `own`, clamped to the ladder's ends.
func apply(own: int, opponent: int, won: bool) -> int:
	return clamp_rating(own + delta(own, opponent, won))


func clamp_rating(value: int) -> int:
	return clampi(value, floor_rating, ceiling)
