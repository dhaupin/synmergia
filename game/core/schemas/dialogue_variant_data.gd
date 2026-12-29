## DialogueVariantData - a weather-aware alternate line for one NPC dialogue.
##
## One record is one row of the variant table (data/dialogue_variants/):
## it replaces the spoken line of ONE dialogue node while the sky is in a
## named weather band and/or a named weather event is active, leaving the
## speaker, choices and actions alone. Adding a line is a new .tres file --
## no code change.
##
## Matching: weather_band (when set) must equal the current resolved weather
## state (weather.gd STATES: clear, cloudy, rain, storm, aurora), and
## weather_event (when set) must name an active weather event from
## data/weather_events/ (storm_pack, fog_mystery, aurora_window, kp_gate,
## bloom_stir) as published by the AmbienceDriver. A row with neither set
## never applies. The row then narrows by dialogue_id (empty = any tree),
## node_index (-1 = any node) and speaker (empty = any speaker). The highest
## priority wins; ties go to the lowest id, so the pick is deterministic.
extends Resource
class_name DialogueVariantData

@export var id: String = ""
## The weather band this line belongs to (clear / cloudy / rain / storm / aurora).
@export var weather_band: String = ""
## The named weather event this line belongs to (a data/weather_events id:
## storm_pack / fog_mystery / aurora_window / kp_gate / bloom_stir). Empty =
## band-only, no named event required.
@export var weather_event: String = ""
## The housing plot deed the local player must hold for this line to apply
## (a data/balance/housing_catalog.tres plot id). Empty = no deed condition.
@export var deed_plot: String = ""
## The dialogue tree the line belongs to. Empty = any tree.
@export var dialogue_id: String = ""
## The node index the line replaces. -1 = any node in the tree.
@export var node_index: int = -1
## The speaker label the line belongs to. Empty = any speaker.
@export var speaker: String = ""
## Higher wins when two rows match the same line; ties go by id.
@export var priority: int = 0
## Rotation order among rows that match the same node and sky (0 = first,
## 1 = second talk, ...). Rows with the same ordinal tie-break by id.
@export var visit_ordinal: int = 0
## The player-facing line shown in place of the node's own text.
@export var text: String = ""


## True when this row replaces the line named by (band, events, tree, index,
## speaker, owned_deed_plot). `events` is the active named weather event ids
## (may be empty); `owned_deed_plot` is the local player's housing deed plot
## id (empty when no deed is held). A row needs at least one condition: a
## weather band, a named weather event, or a deed plot. Every condition the
## row sets must match.
func applies_to(band: String, events: Array, tree_id: String, index: int, speaker_name: String, owned_deed_plot: String = "") -> bool:
	if text == "":
		return false
	if weather_band == "" and weather_event == "" and deed_plot == "":
		return false
	if weather_band != "" and weather_band.to_lower() != band.to_lower():
		return false
	if weather_event != "" and not events.has(weather_event):
		return false
	if deed_plot != "" and deed_plot != owned_deed_plot:
		return false
	if dialogue_id != "" and dialogue_id != tree_id:
		return false
	if node_index >= 0 and node_index != index:
		return false
	if speaker != "" and speaker != speaker_name:
		return false
	return true
