### World lane round 22: first real quest chains

Added three data-driven three-step quest chains on existing quest machinery:
Haven (Tamsin, the Hull Keeper), Meadowhaven (Maren, the Fieldward) and
Gloamwood Meadow (Edda, the Woodcutter). Each step targets a real NPC, zone,
enemy or resource, uses the existing dialogue `GIVE_QUEST` / `COMPLETE_QUEST`
actions and event bridges, carries a completion reaction line, and pays a
real gold/XP/item/faction reward once at turn-in. The journal shows the
reaction line on completed quests. Added `record_id` objective links and the
`quests.objectives.record_id` Codex graph edge; fixed stacked item pickups so
COLLECT quests credit every unit. Added `test_world_quests.gd`, extended the
data naming lint and Codex graph pins, and captured ACTIVE and COMPLETE
journal frames. Report:
`labs/reports/T156-SYN-XYYFP_WORLD_QUESTS.md`.
