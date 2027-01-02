# T0G32C-DATA-1YXAR -- Named NPCs at six quest seats, one per region

Round 23 DATA lane. Added six named NPCs at six quest seats (one per region),
each with role and faction labels, a four-node dialogue tree in the existing
`DialogueData` shape, and its local hook quest as giver and turn-in: Halda at
Emberreach Arch, Ilyra at Verdant Shrine, Neris at Golden Veldt Totem, Bram at
Drowned Causeway, Noll at Haven Shore and Vey at Nexus Central. `NPCData` now
carries `role_title` and `faction_id`, and `npc.faction_id -> factions` is a
declared relation edge reusing existing factions. `test_landmark_catalog.gd`
section G extends the drift gate so a readable landmark with a quest and no
NPC speaker tied to it fails. Relations, data mirror, baseline doc, Codex pins
and receipt hashes updated (62 families, 1777 records, 7833 edges, 100
orphans). Three headless Xvfb+lavapipe eye frames captured for Emberreach Arch,
Verdant Shrine and Drowned Causeway (ignored tree). Focused Godot 12/12 PASS,
codex graph 18/18, verify:codex 19/19, check:data, check:docs-graph,
gen_icons --check and tasks gate PASS. PR #596.

Report: [T0G32C-DATA-1YXAR_QUEST_SEAT_NPCS.md](../../reports/T0G32C-DATA-1YXAR_QUEST_SEAT_NPCS.md)
