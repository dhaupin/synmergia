# T0G0PM-SYN-QFHZ0 -- hazard cache seals require a focused ward

Akkan rank 1 and heat/cold wards were already earnable: Dagr's quartermaster hand-ins (2x iron ore daily +15; ancient coin once +40) reach Cairn-Sworn at 100, and Haven Jeweler sells Ember (180g, level 6) and Rime (240g, level 7) tablets. The real gap was the hazard cache gate: `WorldHazard.ward_for(...) > 0.0` let the free starter Wayfarer tablet's 0.05 general ward open both seals.

Added optional `min_hazard_ward` to harvest rows, validated and enforced in `HarvestService`; set 0.10 on the heat and cold caches so only focused Ember/Rime tablets (0.14) pass, while general/cross-domain wards are refused. Updated the refusal toast and tests (real tablet values, both elements, install refusals, reachability negative control). Focused Godot tests, check:data, codex graph, docs graph, web build, naming lint and tasks gate PASS. Live client skipped.
