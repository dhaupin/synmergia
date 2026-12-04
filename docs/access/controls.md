---
permalink: /access/controls/
layout: default
title: Controls
description: The keyboard map, which keys a player may rebind, and the one table every binding is read from.
---

# Controls

<p class="lede">Every key the game consumes comes from one table, and the Settings panel edits the rows that table declares rebindable. Nothing else holds a keycode, so a rebind that the panel accepts is a rebind the HUD and the body honour.</p>

## One key, one job

The bindings used to live in two places -- a settings table and a HUD table that matched raw keycodes -- and the two disagreed on five keys. Each of those keys did the wrong thing for one of the two players who pressed it:

| Key | It used to mean | It means now |
|---|---|---|
| `Q` | dodge **and** the quest log | dodge (a body in combat must be able to dodge) |
| `J` | the quest log **and** the chronicle | the quest log (the chronicle is `F7`) |
| `O` | settings **and** friends | settings (friends are `F`) |
| `R` | the ultimate **and** the trade window | the ultimate (trade is `F6`) |
| `ESC` | settings **and** the back stack | the back stack (settings is `O`) |

Two keys still carry two meanings **on purpose**, because the gesture is the same and the context decides which law applies:

- **`TAB`** cycles the target while you are playing, and steps the focus ring while a panel is open.
- **`U`** dismounts while you are mounted (the saddle owns that press) and opens the stable while you are walking.

## Movement and combat

These are the gameplay rows. All of them are rebindable except the one that ships with no key.

| Action | Key | Rebindable |
|---|---|---|
| Move forward / back / left / right | `W` `S` `A` `D` | yes |
| Jump | `Space` | yes |
| Dodge | `Q` | yes |
| Attack | (mouse) | yes -- assign a key if you want one |
| Interact | `E` | yes |
| Ability slots 1-6 | `1` `2` `3` `4` `5` `6` | yes |
| Ultimate (signature slot) | `R` | yes |
| Ability slots 7-8 | `7` `8` | no |
| Sprint | `Shift` | no |
| Crouch | `Ctrl` | no |
| Target yourself / nearest | `F1` `F2` | no |
| Cycle target | `Tab` | no |
| Sit | `Z` | no |
| Emote | `/` | no |

Attack ships with no key: it is bound to the left mouse button, and the pointer path re-injects the same press the action map would produce, so clicking and keying are one action.

## Panels and the HUD

`ESC` runs the **back stack** -- panel, then the menu bar, then the leave-the-world confirmation -- the same way the Android back button and the browser back bridge do. It is the one gesture every entry point shares.

| Opens | Key | Rebindable |
|---|---|---|
| Inventory | `I` | yes |
| Character | `C` | yes |
| Skills (skill academy) | `K` | yes |
| Quest log | `J` | yes |
| World map | `M` | yes |
| Friends | `F` | yes |
| Settings | `O` | yes |
| Party | `P` | no |
| Guild | `G` | no |
| Bank | `B` | no |
| Blacksmith | `H` | no |
| Faction | `N` | no |
| Achievements | `Y` | no |
| Character transfer | `X` | no |
| Trade | `F6` | no |
| Titles | `T` | no |
| Sky almanac | `V` | no |
| Chronicle | `F7` | no |
| Lobby (matchmaking, duels, LFG) | `L` | no |
| Mounts / stable | `U` | no |
| Community voting | `F9` | no |
| Combat log | `F8` | no |
| Chat | `Enter` | no |
| Back stack | `Esc` | no |

## What Settings > Controls can change, and what it will not

The panel authors **22 rows**: the movement keys, jump, dodge, attack, interact, the six ability slots, the ultimate, and the seven panel stops (`I` `C` `K` `J` `M` `F` `O`). A saved row is stored per account and installed into the input map at boot, the moment it changes, and again after login, so a rebind survives a restart and a character switch.

The rest are **not rebindable by design**. `Esc`, `Tab`, `Enter` and the function-key panel stops are the navigation floor: a player who unbinds `Esc` can lock themselves out of the back stack, and a player who unbinds `Tab` loses both target cycling and keyboard panel navigation. The gap is named rather than silently defaulted -- the law declares those bindings, so a HUD stop cannot drift away from the key the panel shows.

## Where the map lives

`game/core/input/keybind_law.gd` is the table. It holds the rebindable rows (setting key, input action and authored default) and the non-rebindable bindings with the panel each one opens. The input manager seeds its dispatch map from it and keeps no keycode of its own; the HUD asks the table which action a press means. `game/tests/test_input_law.gd` gates it: no two bindings may share a key unless `SHARED_KEYS` names the share with its tie-break, every panel action must resolve to a panel or a HUD child, and a saved rebind must change what the resolver answers.

The engine's own bindings live in `game/project.godot`; the movement axes and the mount/dismount action are authored there because the physics body polls them directly.
