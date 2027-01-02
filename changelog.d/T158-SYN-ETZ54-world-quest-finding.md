### World lane round 23: quest finding (icons, map markers, giver badge, faction standing)

Wired `QuestData.icon_path` into the QuestUI journal rows and detail header
(with a safe default when the path is missing or bad), and `QuestData.map_marker`
into the quest map pins on the minimap and full WorldMap (colours per marker
kind, derived fallback when blank) plus a plain-language `Where:` place line in
the quest detail. Added the production `QuestGiverMarker` gold `!` Label3D above
NPCs that currently offer an available quest, refreshed from QuestService
signals and a poll, clearing on accept and final turn-in. Added two 3-step
quest chains on real records for Gull Island (Nessa) and Sundered Sea (Corwin),
each with own-voice offer/reminder/turn-in dialogue, catalog-id targets,
per-step completion reaction and exact one-time rewards; both final steps pay
`faction_human` reputation that the existing FactionUI shows live. Wired
dialogue `action_data.quest_id` into the Codex graph as a
`dialogues -> quests` edge (deep-edge declaration list beside `pathEdges`,
walked by the Godot graph walker and web Codex; 0 dangling). Added
`test_world_quest_finding.gd`, `probe_quest_finding_frames.gd`, and updated
graph pins/hashes and docs baseline. Report:
`labs/reports/T158-SYN-ETZ54_WORLD_QUEST_FINDING.md`.
