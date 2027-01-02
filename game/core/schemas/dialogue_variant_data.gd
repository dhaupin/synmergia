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
## The zone whose own lore row this line draws on (T126): applies only while
## the local player stands in this zone. `text` may carry `{lore_detail}`,
## resolved from that zone's world_content lore overview by DialogService.
## Empty = no lore condition.
@export var lore_zone: String = ""
## The band the local player walked most recently (T131): applies only when
## the last place in the shared session visit ledger is this band id. `text`
## may carry `{lore_detail}`, filled from THIS band's own world_content row
## (the band wins over lore_zone as the detail source). Empty = no band
## condition.
@export var last_band: String = ""
## Whether an unwalked place still exists for the local player (T138):
## "some" applies while DataService.next_unwalked_place(ledger) returns a
## place, "none" applies when every place is walked. `text` may carry
## `{next_unwalked}`, filled with DataService.next_unwalked_hint(ledger) --
## the same wording as the arrival card, Chronicle and Codex. `{hinted_detail}`
## (T151) is filled from the arrived place's own lore row by
## DataService.get_place_detail(). Empty = no condition.
@export var next_unwalked: String = ""
## The callback state for the next-unwalked hint (T142): "arrived" applies
## on a speaker's opening node after this tree gave the local player a
## next-unwalked hint (a `next_unwalked = "some"` row was shown) and the
## hinted place is now in the visited ledger. `text` may carry
## `{hinted_place}`, filled with the hinted place's title, and (T151)
## `{hinted_detail}` from DataService.get_place_detail() -- one true detail of
## the arrived place. The pending hint is consumed when the row is shown, so
## it fires once per choice. Empty = no callback condition.
@export var hint_return: String = ""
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
## speaker, owned_deed_plot, current_place, last_band_walked). `events` is the
## active named weather event ids (may be empty); `owned_deed_plot` is the
## local player's housing deed plot id (empty when no deed is held);
## `current_place` is the zone the local player stands in (empty when outside
## every zone); `last_band_walked` is the last place in the session visit
## ledger (a band id when the last walked place was a band). A row needs at
## least one condition: a weather band, a named weather event, a deed plot, a
## lore zone, or a last band. Every condition the row sets must match.
func applies_to(band: String, events: Array, tree_id: String, index: int, speaker_name: String, owned_deed_plot: String = "", current_place: String = "", last_band_walked: String = "", next_unwalked_state: String = "", hint_return_state: String = "") -> bool:
	if text == "":
		return false
	if weather_band == "" and weather_event == "" and deed_plot == "" and lore_zone == "" and last_band == "" and next_unwalked == "" and hint_return == "":
		return false
	if weather_band != "" and weather_band.to_lower() != band.to_lower():
		return false
	if weather_event != "" and not events.has(weather_event):
		return false
	if deed_plot != "" and deed_plot != owned_deed_plot:
		return false
	if lore_zone != "" and lore_zone != current_place:
		return false
	if last_band != "" and last_band != last_band_walked:
		return false
	if next_unwalked != "" and next_unwalked != next_unwalked_state:
		return false
	if hint_return != "" and hint_return != hint_return_state:
		return false
	if dialogue_id != "" and dialogue_id != tree_id:
		return false
	if node_index >= 0 and node_index != index:
		return false
	if speaker != "" and speaker != speaker_name:
		return false
	return true


## The place whose lore overview fills `{lore_detail}` for this row: the band
## when the row reacts to a walked band, otherwise the standing zone.
func lore_source_id() -> String:
	if last_band != "":
		return last_band
	return lore_zone


## The spoken text with `{lore_detail}` filled from the place's own lore row,
## `{next_unwalked}` filled with the shared next-unwalked hint, and
## `{hinted_place}` / `{hinted_detail}` filled with the title and one true
## detail of the place this speaker hinted. A row without the placeholders
## returns its text unchanged.
func resolved_text(lore_detail: String = "", next_unwalked_hint: String = "", hinted_place_title: String = "", hinted_place_detail: String = "") -> String:
	var out := text
	if out.find("{lore_detail}") >= 0:
		out = out.replace("{lore_detail}", lore_detail)
	if out.find("{next_unwalked}") >= 0:
		out = out.replace("{next_unwalked}", next_unwalked_hint)
	if out.find("{hinted_place}") >= 0:
		out = out.replace("{hinted_place}", hinted_place_title)
	if out.find("{hinted_detail}") >= 0:
		out = out.replace("{hinted_detail}", hinted_place_detail)
	return out
