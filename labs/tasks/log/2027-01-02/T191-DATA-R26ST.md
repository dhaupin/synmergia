# T191-DATA-R26ST -- Twelve regions, one story from the data side

Round 26 DATA lane. Checked all 12 story-spine regions across quest chains,
seat lines, lore stones and place descriptions, and made them state the same
fact. Added nine landmark readables for regions whose fact no stone stated
(Haven Shore, Nexus Central, Golden Veldt, Verdant Shrine, Gull Island, High
Tarn, Pale Cairn, Gloamwood Meadow, Deep Root) and fixed the texts that
contradicted the spine: Haven's placed hull (not a fallen limb), Nexus as the
Convergence city that kept accounts (not a ruling capital), the Drowned
Causeway's chosen break (not a flood loss), the Sundered Strait's posted
schedule (not last barques), and Gull Island's open ground (not held by the
ferry). Gave the Home Ring and Frostpine plaques their water-tally undercut and
aligned the seat read lines that claimed more than their plaque says; the
half-true pre-read beliefs and all done facts stay. The Haven quest text was
checked for doc-only facts and the one found (the old-network door) is now
grounded by the new Haven Shore stone. Counts moved to 42 lore sources (14 hub
/ 28 landmark), codex pins to 62 families / 1822 records / 8524 edges / 100
orphans-leaves, hash `83bb71c7690f33421a102fabeed1d72628e6d812be324f22a688c1ab7a915616`.
Focused Godot tests (10 files), check:data, codex graph 18/18, verify:codex
19/19, check:docs-graph, gen_icons --check and the task gates PASS. Branch
`freebuff/story-round26-regions` from `cairn` `717a64d9`, merged with latest
`cairn` heads through `6351d5a5`, commit `95f2c899`. PR #641.

Report: [T191-DATA-R26ST_REGIONS_ONE_STORY.md](../../reports/T191-DATA-R26ST_REGIONS_ONE_STORY.md)
