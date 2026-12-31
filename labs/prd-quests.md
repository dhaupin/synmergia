# Synmergia — Quests & Achievements (Design Bible)

> **Status:** CANON for quest/achievement design. Companion to
> `labs/prd-story.md` (the world's story -- read that first). This
> document is the law for what a Synmergia quest IS, and the
> engineering map of the quest engine.
>
> 2026-09-25. Written alongside the quest-engine repair: TALK and
> COLLECT bridges + NPC id normalization (see TASKS.md).

---

## 1. Philosophy: every quest is the world's verb

The tired formula -- "kill 5 wolves" -- fails because the objective
is the POINT. In Synmergia the objective is never the point; it is
the smallest unit of the world waking up. Every quest must answer:
**what piece of the dormant world comes back online because I did
this?** If the answer is "nothing, you just get gold," the quest is
not done -- it is a chore, and chores are why players say quests suck.

The three laws:

1. **Diegetic objectives only.** Objectives are things people in the
   world would actually do: WAKE, LISTEN, RECOVER, RETURN, REPAIR,
   GROW, TRADE, GUARD. "Kill 10 wolves" is only legal when the wolf
   problem is a story problem (the pack is Bloom-stirred, not
   hungry).
2. **The world remembers.** A completed quest changes something
   visible: a waypoint stays lit, an NPC's dialogue advances, a room
   opens. (The woken-state scoreboard from prd-story.md sec. 7 --
   multiplayer IS lore.)
3. **No fetch-task language.** Copy voice follows prd-story.md
   sec. 8: "The Elder asks you to wake the old road," never "Quest:
   activate 3 waypoints." The tracker shows what you ARE doing; the
   journal tells you what it MEANS.

## 2. The objective palette (mapped to the engine)

`QuestData.ObjectiveType` already ships 10 types. Their Synmergia
meanings and canon examples:

| Type | In-world meaning | Canon example |
|------|------------------|---------------|
| KILL | Cull a Bloom-stirred or dangerous threat | Wolf Hunt (wolves stirred by something under Gloamwood) |
| COLLECT | Recover what the world scattered | Herb Gathering; "Recover Lost Schematics" (HUD canon) |
| ESCORT | Walk someone home through the quiet | A seed-carrier to Haven |
| DEFEND | Hold a woken thing while it stabilizes | Defend a just-woken waypoint until its mandala holds gold |
| EXPLORE | Wake / survey a place | "The Old Roads" (quest_main_teachings) -- wake 3 waypoints |
| TALK | Listen; the world's memory is in people | The Awakening |
| DELIVER | Reconnect two places | Carry the alchemist's order to the storekeeper |
| USE_ITEM | Use the tablet the way it wants | Use a schema fragment at a ruin |
| CRAFT | Practice a relearned craft | Forge the first repair-ingot |
| REACH_LEVEL / ACHIEVE_STEP | Milestones, used sparingly | Academy attunement |

**Design rule:** a quest mixing 2 objective types beats 3 of one
type. "Wake the waypoint (EXPLORE), then listen to what it says
(TALK)" is a moment; "kill 6, collect 6, kill 6" is a spreadsheet.

## 3. Quest shapes (anti-grind architecture)

- **Threads, not chains.** The main story is a SPINE
  (main_* .tres, chained via next_quest_id). Around it hang THREADS
  that can be done in any order and still make sense. No thread may
  gate the spine; the spine may gate threads.
- **The wake-chain pattern** (signature structure): every Act gets
  one multi-stage quest where each completed stage visibly wakes
  something -- a stone, a door, a hall. The Forest Depths elevator
  (Act 2 close) and the Nexus Core (Act 3) are the endpoints.
- **Dailies are economies, not errands.** The daily tier
  (Siphon Aether, herb runs, patrol reports) funds the Waking:
  their rewards feed repair materials, faction standing, and
  schematics. A daily should take 5 minutes and teach one system.
- **No quest exists with a single beat** unless it is a tutorial.
  Two beats minimum: do the thing, then see the world answer
  (TALK the result, watch a light change, get a letter).

## 4. Reward law

Gold and XP close loops; they never carry meaning. The memorable
rewards are: **titles** (TitleService -- "Waymaker" for the first
woken road), **schema fragments** (lore + USE_ITEM hooks),
**faction standing** (the Alliance/Horde/Collective each value
different quest types), **cosmetics** (banner dyes from faction
quests), and **world-state** (the woken thing itself). A quest that
only pays gold should not exist.

Achievement law: achievements celebrate the world's verbs, not
grind counters. Canon set already skews right (first_boss,
horde_mvp, explorer) -- extend with wake-counts (Waymaker tiers),
Bloom-containment deeds, and companion/mount bonds, never with
"collect 10,000 herbs."

**Title grant law.** A `TitleData.unlock_source` is DOCUMENTATION
ONLY -- `TitleService._do_unlock` grants by id alone and never reads
it. The one generic grant path is `AchievementService._grant_rewards`
routing a def's `title_reward` through `TitleService.unlock`, so a
title declaring `unlock_method = 0` (ACHIEVEMENT) + a source
achievement is reachable ONLY when that achievement carries the
matching `title_reward`. An achievement that names a title that does
not exist is caught by the naming lint; the mirror case -- a title
whose source achievement never grants it -- is caught by the same
lint's grant-parity leg plus `game/tests/test_title_grant_parity.gd`
(the live `AchievementService.unlock -> _grant_rewards -> TitleService.unlock`
path). `guild_founder` (method QUEST, source `found_guild`) is a
reserved door with no grant path yet -- leave it, do not delete.
The same parity law now covers quest-granted titles: a quest's
`title_reward` is paid through `QuestService._apply_rewards` ->
`TitleService.unlock`, so every QUEST-method title with a real quest
source must match that quest's `title_reward` (`test_title_grant_parity.gd`
leg 3; first live pair is `relay_kin` on `quest_nexus_gantry_lease`).
Nexus Central's first chain (`concord_herald_intro`: `quest_nexus_relay_tally`
-> `quest_nexus_relay_wire` -> `quest_nexus_gantry_lease`) exercises
the pattern end to end.

## 5. Engineering map (what exists, what is wired)

- **Engine:** QuestService (autoload) -- accept/abandon/complete,
  per-player persistence via DictStore KV
  (`_player_quests`, `_persist_player_quests`), signals
  quest_accepted/quest_updated/quest_completed (typed NotifKind
  toasts, deduped).
- **Objective bridges (2026-09-25 repair):**
  - KILL <- EventHub.kill_rewarded (pre-existing; killer credit +
    party-share credit).
  - TALK <- DialogService.dialogue_ended (NEW). Credits every
    in-progress player whose TALK objective matches the npc_ id
    (single form -- quest targets author the NPCData id verbatim;
    the old display-name OR id dual-candidate loop was removed
    with the id-convention cleanup).
  - COLLECT <- EventHub.item_picked_up (NEW). Keys off
    item display_name/item_name; player via player_id/entity_id.
  - EXPLORE <- ZoneManager.player_entered_zone (NEW, 2026-09-25).
    Credits the ZoneData id verbatim (single form; the trimmed
    dual-candidate law was removed with the id-convention cleanup).
    "The Old Roads" (quest_main_teachings) is the
    first consumer and is playable end-to-end; when a true world-
    waypoint wake mechanic lands, its events tick the same contract
    and stack additively.
  - RECORD_INSIGHT <- SignService.insight_recorded (prd-psy.md
    sec. 10). Target is the literal "sky_insight". Deferred connect
    (SignService is a later autoload).
  - SWIM <- OceanService.water_entered (prd-ocean-depths). Fires
    once per dry -> wet entry; objectives target the ocean_ volume
    id verbatim. Deferred connect; `has_signal` keeps it optional.
  - GLIDE <- ThermalService.glide_distance_reached (prd-thermal).
    Fires each time cumulative glide crosses a GLIDE_QUEST_STEP
    (300 m) boundary; the signal's meters are the credited amount.
    Deferred connect; optional.
  - CRAFT <- CraftingService.craft_completed. Fires once per
    SUCCESSFUL craft with the recipe id; objectives target the
    "recipe_"-prefixed id verbatim. Deferred connect; optional.
    The Copper Seam (the smith's quest) uses it: collect 8 ore,
    then smelt the ingot -- the payoff its description promised.
  - REACH_LEVEL <- PlayerManager.level_up (round 103); USE_ITEM <-
    InventoryService.item_used (round 103); ACHIEVE_STEP <-
    AchievementService.achievement_unlocked (round 103).
  - DELIVER <- ErrandService.delivery_made (round 108). The hand-over is
    a real door: `ErrandService.try_deliver(player_id, npc_id)` is called
    by `NPCEntity.on_interact` and by the globe body's
    `_try_deliver_nearby_npc`; it reads the parcel from
    `QuestService.pending_delivery`, removes one unit from the bag, then
    emits `delivery_made`. The objective target is the RECEIVING npc id
    verbatim; the parcel is authored on the objective as `item_id`
    (validated against `data/items` by `test_data_naming_lint`).
  - ESCORT <- ErrandService.escort_completed (round 108). A live
    `EscortPost` (`game/entities/escort_post.gd`, placed by
    `VillageProps.build_errand_sites` from `data/balance/errands.tres`)
    answers E with `begin_escort`; each tick the carrier follows the
    player (leaving it 14 m behind fails `left_behind`), and reaching the
    catalog destination with the carrier in tow emits `escort_completed`.
    Target is the errand id verbatim.
  - DEFEND <- ErrandService.defend_ticked (round 108). A live
    `DefendSite` (`game/entities/defend_site.gd`, same catalog) answers E
    with `wake_site`; each whole second inside the row's `radius_m` emits
    `defend_ticked` (target = errand id verbatim, count = seconds to hold);
    stepping out pauses, the last second emits `defend_completed`, a second
    wake is refused `already_stabilized`.
  - **Wired set (14 of 14):** KILL, COLLECT, TALK, EXPLORE,
    RECORD_INSIGHT, SWIM, GLIDE, CRAFT, REACH_LEVEL, USE_ITEM,
    ACHIEVE_STEP, ESCORT, DEFEND, DELIVER. The errand rows are data
    (`game/data/balance/errands.tres`, `ErrandCatalogData`); the bridge
    receipt is `game/tests/test_quest_errand_bridges.gd`, which names the
    gate for each of the three errand types.
  - **Coverage gate:** `game/tests/test_quest_bridge_coverage.gd`
    asserts that every objective type used in `game/data/quests/*.tres`
    has a live bridge in QuestService (a reference to the enum member
    before the display-text switch), so authoring an unwired type
    fails CI instead of shipping a dead counter. The bridge tests
    (`test_quest_lore_bridges`, `test_quest_explore_bridge`,
    `test_quest_swim_bridge`, `test_quest_glide_bridge`,
    `test_quest_craft_bridge`, `test_quest_milestone_bridges`,
    `test_quest_errand_bridges`) are in DEFAULT_SET alongside it.
- **Data:** `game/data/quests/*.tres` (QuestData schema: objectives
  array of {id, type, target, count}, rewards array, chain fields
  next_quest_id/previous_quest_id, required_quests, repeatable +
  cooldown, auto_complete). NPCs load from `game/data/npc/` -- the
  ONLY npc data dir (the old `game/data/npcs/` duplicates were
  migrated + deleted; ids are now npc_-prefixed, matching every
  consumer).
- **Tests:** `game/tests/test_quest_lore_bridges.gd` (TALK + COLLECT
  end-to-end, 8 asserts), `test_quest_explore_bridge.gd` (EXPLORE
  end-to-end, 6 asserts), `test_quest_swim_bridge.gd` (SWIM, 9),
  `test_quest_glide_bridge.gd` (GLIDE, 10), `test_quest_bridge_coverage.gd`
  (data types subset of wired bridges, 5), `test_notif_migration_quest.gd`
  (10), `test_achievement_flow.gd`, `test_achievements.gd`,
  `test_title_grant_parity.gd` (title granted by its source
  achievement, 7).
- **Known drift:** village elder dialogue fixed to Gloamwood
  (prd-story.md sec. 10). Quest icon paths reference
  `res://icons/quests/` which is mostly empty -- icons are
  art-pipeline work (gemini_interiors_ui.md icon family).

## 6. Content queue (story-first build order)

1. **Act 1 spine (playable now):** Awakening -> The Old Roads ->
   2-3 more main_* beats ending at the Gloamwood gate. Every beat
   uses TALK/EXPLORE/COLLECT only (all three wired and tested).
2. **Dialogue depth:** village_elder_greeting is the only real tree;
   author per-institution greetings (smith, alchemist, storekeeper)
   with quest hooks, using the tone rules.
3. **Thread seeds:** one per faction method toward the Bloom
   (Alliance cuts, Horde wards, Collective listens) -- same Act 2
   area, three philosophies, shared world-state outcomes.
4. **Achievement listeners audit:** achievement_listeners.gd covers
   combat/horde/social; add wake-listeners when EXPLORE bridges land.
