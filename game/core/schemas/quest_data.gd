## QuestData - Quest definition
extends Resource
class_name QuestData

## Quest Types
enum QuestType {
	MAIN,       # Main story quest
	SIDE,       # Side quest
	DAILY,      # Daily repeatable
	WEEKLY,     # Weekly repeatable
	EVENT,      # Event-specific
	GUILD,      # Guild quest
}

## Quest States
enum QuestState {
	LOCKED,     # Prerequisites not met
	AVAILABLE,  # Can be accepted
	IN_PROGRESS,# Active quest
	COMPLETE,   # Objectives done, turn in
	REWARDED,   # Turned in, done
	FAILED      # Failed/expired
}

## Objective Types
enum ObjectiveType {
	KILL,           # Kill X enemies
	COLLECT,        # Collect X items
	ESCORT,         # Escort NPC to location
	DEFEND,         # Defend something for time
	EXPLORE,        # Visit location
	TALK,           # Talk to NPC
	DELIVER,        # Deliver item to NPC
	USE_ITEM,       # Use item X times
	CRAFT,          # Craft X items
	REACH_LEVEL,    # Reach certain level
	ACHIEVE_STEP,   # Progress in achievement
	RECORD_INSIGHT, # Record a sky insight (Skyward Concord, prd-psy.md)
	SWIM,           # Swim a declared ocean volume (prd-ocean-depths)
	GLIDE,          # Glide a cumulative distance in meters (prd-thermal)
}

## Difficulty
enum Difficulty {
	TRIVIAL,
	EASY,
	MEDIUM,
	HARD,
	EXPERT,
	MASTER,
}

@export var id: String = ""
@export var display_name: String = "Quest"
@export var description: String = ""
@export var quest_type: QuestType = QuestType.SIDE
@export var difficulty: Difficulty = Difficulty.MEDIUM

# Quest giver
@export var giver_npc_id: String = ""       # NPC who gives quest
@export var turn_in_npc_id: String = ""    # NPC to turn in (if different)

# Requirements
@export var min_level: int = 1
@export var max_level: int = 100
@export var required_quests: Array = []     # Quest IDs that must be complete
@export var required_faction: String = ""   # Faction required
@export var required_faction_rank: int = 0  # 0-based rank rung index in required_faction (0 = no gate, 1 = second rung)
@export var zone_restriction: String = ""   # Must be in zone to accept

# Objectives -- Array[Dictionary] (not typed inner class) so .tres serialization works
# Each dict: {id, type, target, record_id, count, optional, description}
# `record_id` is the canonical catalog id the step credits (enemy, item, zone,
# NPC, recipe); the Codex graph and the receipt tests read it.
@export var objectives: Array = []

# Rewards -- Array[Dictionary] so .tres serialization works
# Each dict: {type, id, quantity, chance}
@export var rewards: Array = []
@export var reward_choice_count: int = 0    # Choose X from rewards
@export var gold_reward: int = 0
@export var xp_reward: int = 0
@export var faction_reward: String = ""      # Faction to gain rep with
@export var faction_amount: int = 0         # Reputation amount
@export var title_reward: String = ""       # Title to unlock

# Quest flow
@export var next_quest_id: String = ""      # Quest to unlock on complete
@export var previous_quest_id: String = ""   # Required quest before this
## One reaction line, in the giver's own voice, shown in the completion
## notification and the journal when the quest's last step completes.
@export var completion_reaction: String = ""

# Timing
@export var time_limit: float = 0.0        # 0 = no limit
@export var cooldown: float = 0.0           # Cooldown before re-accept (for dailies)
@export var auto_complete: bool = false      # Complete without turn-in NPC

# Visuals
@export var icon_path: String = ""
@export var map_marker: String = ""          # Waypoint marker type

# Repeatability
@export var is_repeatable: bool = false
## How long a repeatable quest waits before it can be earned again, in hours.
## 0 means the record authored NO cadence, and QuestService refuses to accept a
## DAILY/WEEKLY quest without one (a silent 24 h default is not a law). The
## cadence is scheduled on RespawnClock, so it is one time line with every
## other return, and a test advances it instead of waiting.
@export var reset_hours: float = 0.0
@export var max_completions: int = 0         # 0 = infinite

func _init() -> void:
	if id == "":
		id = display_name.to_lower().replace(" ", "_")

## Get total objective count
func get_total_objective_count() -> int:
	return objectives.size()

## Get required (non-optional) objective count
func get_required_objective_count() -> int:
	var count := 0
	for obj in objectives:
		if obj is Dictionary and not obj.get("optional", false):
			count += 1
	return count

## Check if all required objectives are met (given current progress)
func check_completion(progress: Dictionary) -> bool:
	for obj in objectives:
		if obj is Dictionary:
			if obj.get("optional", false):
				continue
			var current: int = progress.get(obj.get("id", ""), 0)
			if current < obj.get("count", 1):
				return false
	return true

## Get progress percentage
func get_progress_percentage(progress: Dictionary) -> float:
	var required := get_required_objective_count()
	if required == 0:
		return 1.0
	var completed := 0
	for obj in objectives:
		if obj is Dictionary:
			if obj.get("optional", false):
				continue
			var current: int = progress.get(obj.get("id", ""), 0)
			if current >= obj.get("count", 1):
				completed += 1
	return float(completed) / float(required)

## Get reward summary for UI
func get_reward_summary() -> Array[Dictionary]:
	var summary: Array[Dictionary] = []
	if xp_reward > 0:
		summary.append({"type": "xp", "amount": xp_reward})
	if gold_reward > 0:
		summary.append({"type": "gold", "amount": gold_reward})
	if faction_reward != "" and faction_amount != 0:
		summary.append({"type": "faction", "faction": faction_reward, "amount": faction_amount})
	if title_reward != "":
		summary.append({"type": "title", "title": title_reward})
	for reward in rewards:
		if reward is Dictionary:
			summary.append({
				"type": reward.get("type", "item"),
				"id": reward.get("id", ""),
				"quantity": reward.get("quantity", 1),
				"chance": float(reward.get("chance", 1.0)) * 100.0
			})
	return summary
