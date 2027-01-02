# T0G35P-DATA-H4GEN -- Seven remaining mainland seat NPCs and state-aware hand-off lines

Round 24 DATA lane. Added named NPCs and four-node dialogues at Gull Island,
High Tarn, Taiga Stela, Pale Cairn, Gloamwood Meadow, Novo Concord and Sundered
Strait, each taking a local hook quest aimed at that seat's readable. Dialogue
nodes gained one optional `quest_states` field ({quest_id, before, read, done})
resolved in DialogService across before/IN_PROGRESS, COMPLETE and REWARDED.
Section G gained the seven-seat state-aware drift gate, and
`test_dialogue_quest_states` drives all seven through the real QuestService and
DialogService (106 checks). Codex graph declares
`dialogues.nodes.quest_states.quest_id -> quests`. Relations, data mirror,
baseline doc, Codex pins and receipt hashes updated (62 families, 1797 records
after merging cairn's two new gear models, 8183 edges, 100 orphans). Focused Godot 16/16 PASS, codex graph 18/18,
verify:codex 19/19, check:data, check:docs-graph, gen_icons --check and tasks
gate PASS. PR #612.

Report: [T0G35P-DATA-H4GEN_SEAT_HANDOFF_STATES.md](../../reports/T0G35P-DATA-H4GEN_SEAT_HANDOFF_STATES.md)
