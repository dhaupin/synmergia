# Story pass 1: quest reactions, repetition, tone

> **STATUS 2027-01-02 (proposal, pairs with `labs/story-spine.md`).**
> A read-only audit of `game/data/quests`, `game/data/dialogues` and
> `game/data/lore_sources` on cairn at `91aa1fa2`. The proposed lines
> follow the writer rules in `labs/story-spine.md` sec 6: one fact per
> quest, factional reason from the giver, waking as the verb, the Bloom
> as a patient, the five mysteries left open. Nothing here is canon
> until the owner accepts it.

## Pass 1: 43 quests pay out and say nothing

43 of the 123 quests in `game/data/quests` have an empty
`completion_reaction`. The player turns them in and hears nothing back.
Each line below is written to replace that empty field, one fact per
quest, in the voice of the giver or the moment.

| Quest id | Proposed `completion_reaction` |
|---|---|
| quest_arena_trial | Marshal Thane's nod is earned, not given. The dummies were part of the old drill yard before the Silence took it, and they have stood in their positions ever since. |
| quest_boar_tusks | Six tusks on the elder's table. The boars came down when the mast crop failed, and the old survey marked this meadow as good grain ground. The hedge is the elder's side of that line. |
| quest_break_the_shell | The fence line holds. Whatever walked the posts shed its shell and went back to the gloam. The posts were cut from the old rib seam, so the yard is fenced with a dead world's bones, and it still works. |
| quest_bridge_achieve_step | The Concord's ledger has a new line, and your name sits under it. The old world kept every bargain on stone. The Concord has kept the habit. |
| quest_bridge_defend | The waystone steadies, its lamp settling from teal to gold. It woke ahead of its hour because the Silence left it half-awake. It is not broken, only slow. |
| quest_bridge_deliver | The herbalist sets the brass fitting on her still and the still answers with a low hum. Her grandmother salvaged it. Nobody has worked out what the rest of the machine was for. |
| quest_bridge_escort | The seed-carrier reaches the ring with next season's seed and both hands. The old survey cut this road for carts, and the village still walks it the old way, in pairs. |
| quest_bridge_reach_level | Elder Sela watches you set down the pack. "The second rank suits you. The tablet does not wake for a tired hand." |
| quest_bridge_use_item | The potion does its work and the ache goes. The herbalist nods. "Now you know. It is the old Bloom poultice, steeped and strained. We only put it in a flask." |
| quest_copper_seam | Eight ore up from the low seam. The smith turns a green-veined rock in his hands. "Copper runs through the old conduits as well as through the ground. This seam is a conduit floor. We are mining our way up into the machine." |
| quest_cross_the_cistern | You cross dish to dish and climb out shaking. The Warden marks it down. "The pool remembers one more swimmer. It has been keeping count since before the camp." |
| quest_cull_the_warden | The sentinel's log stops at the vault that never answered. It walked its patrol without an order for centuries. Fenwick writes the number down. "It did not fail. It was never called off." |
| quest_deep_toll | Piper counts the grades and the order is met. The trench beds pay the squeeze line back every tide, and the price of the dive is the same one the old world paid. Nobody down there was ever paying for a thing they owned. |
| quest_drill_yard | Boars thinned and you are still standing. The Warden Trainer nods. "The old drill yard trained wardens for gates nobody has found. You are the first student it has had in an age." |
| quest_forest_edge_watch | The moths were gathering on the first violet of the gloam. The treeline is not sick. It is working, the way a garden works when nobody comes to tend it. |
| quest_gloam_harvest | Six spores, sealed in wax. The herbalist turns the jar to the lamp. "They glow from the inside. Whatever the Bloom is doing, it is still doing it softly." |
| quest_gloamwood_ledger | Six stills cleared and mythril in the pouch. Fenwick closes the ledger's last line. The iron rolls up through stalker gullets and comes back to the surface for free. "The debt was never ours to begin with." |
| quest_gull_landing | The landing is clear and the ferry has a place to stand again. The crates carry the Concord's mark, older than the town's. The crossing has been running longer than anyone on the mainland guesses. |
| quest_herb_gathering | Five clean moonpetals, tied in a bunch and hung from the still. The old books name the poultice. The meadow has been growing it since before the books. |
| quest_intro_core_npcs | You have met the smith, the instructor and the merchant. Each keeps a piece of the old world running: a forge, a drill yard, a ledger of accounts. Haven works because they all keep talking. |
| quest_listen_to_the_deep | You stand at the shelf's edge and listen. The glow is not a fire. It rises and falls like a slow breath, counting. The Warden says the roots ask the stone a question, and the stone still answers. |
| quest_main_awakening | The elder looks at the tablet at your belt and smiles. "You are a tablet-bearer. That means the world still answers to someone. It has been a long time since it answered." |
| quest_main_teachings | Three waypoints stand lit on the plains. The elder walks out to the edge to look at them. "The old road is awake. The village is on the map again." |
| quest_market_ledger | The hoppers are cleared and the missing line is accounted for. The merchant closes the ledger. "The page is old and was written for a world with more wagons in it. We keep writing anyway." |
| quest_meadow_moth_swarm | The swarm thins and the meadow edge goes quiet. What the moths were turning to grows in the cold at the treeline. The Bloom was feeding them. |
| quest_mooncap_beds | Four whole caps and a mended fence. The herbalist smells each one. "Something rooted them out, not an animal. Watch the beds. They answer the tide now." |
| quest_nestmaw_shell | The shell is heavy and the pearls are clean. The ferryman turns the shell over. "A nestmaw is a gull that ate well for too many seasons. The old survey said the shoal would grow them brave." |
| quest_pan_glass | The hounds are down and the pan is glass to the horizon. The merchant listens. "Heat cracks the salt into sheets. Somebody counted the cracks in the old days, and left the tally on the stones." |
| quest_pearl_dive | Two intact pearls on the bench. Piper sets the tidecaller seat and pours you a cup. "The deep beds paid for this seat too. The old world priced pearls the same way we do: by the breath you can hold." |
| quest_rooted_beds | Four boars down and the beds are yours to sow. The herbalist rakes the soil back over. "The bulbs they ate were the old strain, the kind that grows where the Bloom is patient. The boars have worse taste than we thought." |
| quest_salt_line | The lines are broken and the plate is clean. The merchant weighs a piece. "Scale plate from the flats. The wretches haul it to the lines like a job they were hired for. Maybe they were." |
| quest_salvage_run | Six wretches down and the wreck line is clear. The salvor walks the lane with her lamp high. "The old crew kept the wreck's ledger. I kept the habit. It balances, if you count what the sea gives back." |
| quest_sentinel_wake | The Sentinel stops on the standing tide and its drag goes slack. Its pearl sits where the garden kept it. Fenwick pays the toll. "It was hauling debris for a garden that had no keeper. It never knew the gardener was gone." |
| quest_shoal_freight | Three crates on the headland before the turn. The ferry crew splits the freight coin and tells the old story: the barque run had a schedule, and the schedule was posted for boats that had not arrived yet. |
| quest_study_the_bloom | The spores settle in the jar and the herbalist holds it to the lamp. "The spiders were not hunting. They were carrying spores into the shade. The Bloom asked them to, in the only way it knows." |
| quest_the_runoff_line | The violet stream thins to a trickle at the edge of the meadow. The herbalist tastes the water off her finger. "It is not a poison. It is the Bloom's blood. It has run through this ground since the Silence." |
| quest_the_silent_stoop | The owl drops and the core rolls free, the cracked clock face still ticking. Fenwick holds it a moment. "It was keeping time. That is all it was ever told to do." |
| quest_tide_markers | Eight markers cut and painted from kelp fiber. The ferryman plants them at the channel edge. "The barque run followed the tide by the chart. The chart is on the beacon, and nobody reads it but the ferry." |
| quest_tide_salvage | The tithe is hauled off the drag and the tide lets go of the fibers. Fenwick marks the deck repaired. "What the sea keeps standing near, it gives back. It kept hauling because it was built to haul." |
| quest_tideline_kelp | Six clean threads cut at the holdfast. The braiding bench keeps its week. "The deep shelf stocked itself every season for boats that no longer come. The shelf does not know." |
| quest_watch_the_sky | You open the almanac and the window answers with its four words. The Chronicle takes its entry. The Concord keeps time by the sky because the sky was the one old machine that never fell silent. |
| quest_wings_over_haven | You hold the warm column and the village shrinks to a handful of roofs. The elder heard the ancients had no stairs. Now she knows they had wings. |
| quest_wolves_hunt | Ten wolves down and proof in hand. The elder counts them. "The pack came down when the treeline thinned. The old books called this meadow safe ground. We are still keeping the survey's word." |

**Check:** each line is one or two sentences, uses woke, answered or
remembered as the verb, never says manufactured or powered on, and
never calls a Bloom-touched thing evil.

## Pass 2: the repeated turn-ins

Two families repeat the same sentence shape so often that turning in
four quests in a row sounds like one template.

### "is read" (8 of the round 23-24 plaque quests)

`quest_deep_root_arch_walk`, `quest_deep_root_cistern_walk`,
`quest_deep_root_hearth_walk`, `quest_deep_root_lake_walk`,
`quest_home_ring_high_shoulder_walk`, `quest_hook_nexus_central`,
`quest_hook_novo_concord`, `quest_hook_sundered_strait` all open with
"X is read". Replace with the fact the plaque gives:

| Quest id | Proposed `completion_reaction` |
|---|---|
| quest_deep_root_arch_walk | You stood under the Root Arch. The rootstone is warm even with the tide asleep, and the hearth count has one more day on it. |
| quest_deep_root_cistern_walk | The rim is swept and the glow tide is written against the stone. The rim carries no owner's name, only the count of fills. |
| quest_deep_root_hearth_walk | The hearth note is read. The glow tide is the Deep Root breathing, and someone is still counting the answers. |
| quest_deep_root_lake_walk | The high marks on the curb say the lake held this line before the camp was built. The bank path stays open. |
| quest_home_ring_high_shoulder_walk | The high shoulder waymark is counted and Bran has the whole ring road. Ysolde will hear the ridge stones still stand true. |
| quest_hook_nexus_central | The gate plaque is read. The lamps flicker teal and amber, and the old-world record has a new line in it. |
| quest_hook_novo_concord | A ledger of stone outlasts a promise spoken over ale. The city strand is written down. |
| quest_hook_sundered_strait | The channel watch has its answer. The barque schedule still holds at the ford, fog or no fog. |

### "the Alliance will hear" (7 quests)

Seven turn-ins end by telling the player the Human Alliance will be
told. Keep it where it is the point (the oath quests) and vary the
rest:

| Quest id | Current ending | Proposed |
|---|---|---|
| quest_arch_salt_word | The Human Alliance will remember the hand. | The Alliance pays its debts, and yours is written. |
| quest_cairn_stela_word | The Human Alliance will remember the hand. | The Alliance has long arms, and it remembers who walked them. |
| quest_mire_word_fieldward | The Human Alliance will hear the Drowned Causeway was kept. | Word of the causeway reaches the Alliance by nightfall. |
| quest_root_thornhide_lip | The Alliance will hear that someone kept the camp shelf whole. | Someone kept the camp shelf whole, and the Alliance will hear of it. |
| quest_haven_alliance_oath | keep | the oath is the point |
| quest_highlands_gate_oath | keep | the oath is the point |
| quest_shrine_pilgrim_word | keep | the faction hand-off is the point |

## Pass 3: tone scan

A scan of `game/data/quests`, `game/data/dialogues` and
`game/data/lore_sources` for the words the writer rules forbid:

| Word | Hits | Result |
|---|---|---|
| evil | 0 | clean. The Bloom is never called evil anywhere. |
| powered on | 0 | clean. The verb is woke. |
| manufactured | 0 | clean. |
| built | 5 | all correct: Haven is built inside the fallen limb, waymarks were built by people, the Convergence built its halls. People build from the ruins. No change. |
| the machine | 2 | both about the old machine as a thing, not about the Convergence as a person. No change. |

No line in the corpus needs a tone fix. The problems are all missing
facts and repeated shapes.

## What Data needs to do

1. Apply Pass 1 and Pass 2 to the `.tres` files. Text only, no ids, no
   schema, no new fields.
2. Run the data gates (`tasks_gate`, the data checks, the focused quest
   tests) and put the counts in the round report.
3. One PR, merged when green, board row per the usual rule.

The six round-23 wardens already got their three-state lines in round
24. Do not rewrite those in this pass.