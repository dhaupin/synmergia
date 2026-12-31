extends MountData
class_name GliderData

## A SEWN WING's record (data/gliders/, MountKind.GLIDER). It is a MountData
## because a glider already rides that one catalog, loader and `get_mount`
## door -- this subclass only adds the flight numbers a wing has and a beast
## does not. Nothing here is a second registry.
##
## `span_m` and `lift_m` are MEASURED facts about the shipped mesh, not
## authored taste: span is the model's lateral extent and lift is how far the
## wing skin stands above the grip bar (the bar sits at the body's crown).
## `test_glider_equip` re-measures every GLB and fails a record that disagrees,
## the same agreement law the ground seat and the saddle width already carry.
@export var span_m: float = 0.0
@export var lift_m: float = 0.0

## Flight numbers. Each is 0.0 = "the frame's shipped constant" (an unauthored
## wing flies exactly as the mechanic always has), so a data mistake costs
## nothing it did not already cost. The live consumer is GliderState, stamped
## by the body when it wears the wing.
@export var sink_mps: float = 0.0
@export var level_speed_mps: float = 0.0
@export var dive_speed_mps: float = 0.0


## The wing's own sink (m/s) or the shipped constant when unauthored.
func sink() -> float:
	return sink_mps


func level_speed() -> float:
	return level_speed_mps


func dive_speed() -> float:
	return dive_speed_mps
