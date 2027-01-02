# T190-DATA-99PKF -- Seven remaining seats, spine-tied seat lines, and Bulwark Anchor Plate source

Round 26 DATA lane. Added named speakers and state-aware dialogue for the
Home Ring x3 (Saddle, Pass, High Shoulder) and Deep Root x4 (hearth, arch,
cistern, lake) seats, moved the seven readable hook quests to them, and
extended section G2 of `test_landmark_catalog` plus
`test_dialogue_quest_states` to all 20 seats. Tied every seat's before/read/
done lines and quest reaction to the 12-region story spine: the speaker
holds the half-true belief until the readable is read. No seat needed a
different readable; all seven kept their existing plaque. Gave
`arm_bulwark_pauldrons` (Bulwark Anchor Plate) a shelf row on
`vendor_quartermaster_akkan` at Gate-Warden (min_rank 2, NPC Dagr), with
purchase receipt section I in `test_gear_obtainable`. Mirror refreshed;
codex graph pins updated (62 families, 1812 records, 8496 edges, 100
orphans). Focused Godot 19 files / 1479 checks PASS; codex graph 18/18,
verify:codex 19/19, check:data, check:docs-graph, gen_icons --check, tasks
gate and tasks log index PASS. Implementation commit `6c552564`;
latest `cairn` `e4cb5ffb` merged into the lane. Re-keyed from 189 to 190
because `e4cb5ffb` already holds `T189-SYN-HANKS`. PR #632.

Report: [T190-DATA-99PKF_SEATS_SPINE_AND_PAULDRONS.md](../../reports/T190-DATA-99PKF_SEATS_SPINE_AND_PAULDRONS.md)
