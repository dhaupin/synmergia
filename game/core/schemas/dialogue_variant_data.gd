## DialogueVariantData - a weather-aware alternate line for one NPC dialogue.
##
## One record is one row of the variant table (data/dialogue_variants/):
## it replaces the spoken line of ONE dialogue node while the sky is in a
## named weather band, leaving the speaker, choices and actions alone.
## Adding a line is a new .tres file -- no code change.
##
## Matching: weather_band must equal the current resolved weather state
## (weather.gd STATES: clear, cloudy, rain, storm, aurora). The row then
## narrows by dialogue_id (empty = any tree), node_index (-1 = any node)
## and speaker (empty = any speaker). The highest priority wins; ties go
## to the lowest id, so the pick is deterministic for every player.
extends Resource
class_name DialogueVariantData

@export var id: String = ""
## The weather band this line belongs to (clear / cloudy / rain / storm / aurora).
@export var weather_band: String = ""
## The dialogue tree the line belongs to. Empty = any tree.
@export var dialogue_id: String = ""
## The node index the line replaces. -1 = any node in the tree.
@export var node_index: int = -1
## The speaker label the line belongs to. Empty = any speaker.
@export var speaker: String = ""
## Higher wins when two rows match the same line; ties go by id.
@export var priority: int = 0
## The player-facing line shown in place of the node's own text.
@export var text: String = ""


## True when this row replaces the line named by (band, tree, index, speaker).
func applies_to(band: String, tree_id: String, index: int, speaker_name: String) -> bool:
	if text == "" or weather_band == "":
		return false
	if weather_band.to_lower() != band.to_lower():
		return false
	if dialogue_id != "" and dialogue_id != tree_id:
		return false
	if node_index >= 0 and node_index != index:
		return false
	if speaker != "" and speaker != speaker_name:
		return false
	return true
