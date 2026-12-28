## HousingBalanceData - the housing economy's price tables.
## HousingService owns plot registration, purchases and placement gates;
## this record owns the gold costs and the default plot/house choices.
extends Resource
class_name HousingBalanceData

@export var id: String = "housing_balance"
@export var default_plot_price: int = 50000
@export var house_guard_cost: int = 250000
@export var personal_ankh_cost: int = 100000
@export var default_house_id: String = "house_cottage"
## Round 108: how long ONE upkeep payment covers a plot, in hours (a week by
## default). A plot's own `upkeep_gold` (housing_catalog.tres) is the charge per
## period; this is the clock the charge is measured on.
@export var upkeep_period_hours: int = 168


func is_valid() -> bool:
	if id.is_empty():
		return false
	if default_plot_price <= 0 or house_guard_cost <= 0 or personal_ankh_cost <= 0:
		return false
	if default_house_id.is_empty():
		return false
	if upkeep_period_hours < 1:
		return false
	return true
