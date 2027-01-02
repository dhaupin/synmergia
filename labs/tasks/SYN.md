# SYN

One row per task. Column order is fixed and checked. `status` is one of
`todo`, `in progress`, `blocked`, `cancelled`, `done`; `links` is space-separated
refs. What shipped belongs in `log/<date>.md`, not in a row.

| id | title | status | owner | updated | links |
| --- | --- | --- | --- | --- | --- |
| T162-SYN-8KHHK | SECURITY: one ban ledger, named and durable, and every door that reads it -- an issued ban reaches the world, a blind shard refuses to start | done | SYN-openhands | 2027-01-01 | #482 |
| T163-SYN-24F3Q | PERF: raise the H2 mesh ceiling for the content that landed since T107, naming the movers | done | SYN-openhands | 2026-12-31 | #507 |
| T164-SYN-Q9KZD | TERRAIN: the teleport tick's fall search rides the pool, so a re-centre no longer stalls the frame | done | SYN-openhands | 2026-12-31 | #512 |
| T165-SYN-657XV | SCALE: probe_clipmap G5 split into the two costs it had -- the clipmap budget and the flora install are graded, the full-tick budget is pinned to #516 | done | SYN-openhands | 2026-12-31 | #516 |
| T166-SYN-9WZCJ | LEDGER: the log treadmill -- per-lane day files under log/<date>/<lane>.md plus a generated day index, filed as appstruct#138 (design in labs/prd-task-logs.md) | done | SYN-openhands | 2026-12-31 | appstruct#138 |
| T167-SYN-12TKW | EXPERIENCES: name the admin and money stores, with the audit trail they need | done | SYN-openhands | 2026-12-31 | #524 |
| T168-SYN-12TKW | EXPERIENCES: the processor owns the premium amount -- a complete states it, a mismatch is refused | done | SYN-openhands | 2026-12-31 | #528 |
| T169-SYN-12TKW | ART: probe_placeable_stations went red in #525 -- the placed bench's Craft press and the mount law | done | - | 2026-12-31 | #528 #523 |
| T170-SYN-12TKW | EXPERIENCES: give sessions a consumer -- the reconnect registry | done | SYN-openhands | 2026-12-31 | #529 |
| T171-SYN-GR90X | WORLD: The Bench world is retired -- a 100 m stage is a fixture, not a world record | done | SYN-openhands | 2027-01-01 | #550 |
| T172-SYN-G1C90 | SECURITY: the moderation brain is off -- AutoResponse is disabled by default, so a cheat detection counts nothing, alerts no moderator and bans nobody | done | openhands-synmergia-experiences | 2027-01-01 | #482 #573 |
| T173-SYN-K7M2X | UX: the first ten minutes read -- the class strip, the journal's empty state and the interior-pane header band, with an audit instrument and frames | done | ux-openhands | 2027-01-01 | #558 |
| T174-SYN-XHV37 | WORLD: the ground-riding sweep -- one seat law (`GroundSeat`), the capitol belt that stood 9 km off it, and a probe that fails a hand-set Y | done | SYN-openhands | 2027-01-02 | #562 |
| T175-SYN-6P55H | UX: price before the press -- a shop or stable row states the till's refusal before the click, at the trade's own quantity | done | ux-openhands | 2027-01-02 | #630 |
| T176-SYN-3CZ2M | ART: a visual PR carries frames -- `shot_scene.sh` takes them at fixed spots outside the repo, and `gl_stage.sh` is the one staging owner (Mesa + Xvfb, no root) | done | SYN-openhands | 2027-01-02 | #574 |
| T177-SYN-F7N1Y | EXPERIENCES: player-to-player parcel trading with escrow -- both sides put an item and gold into one trade, both confirm, and the goods move in one step with a receipt, on the mail (#432) bag/gold/receipt pattern | done | openhands-synmergia-experiences | 2027-01-01 | #432 #577 |
| T178-SYN-PK885 | CI: two tiers -- a push pays the fast sets and a promote pays the matrix; `scripts/testtiers.conf` is the one map and `test_tier.sh` its only reader | in progress | SYN-openhands | 2027-01-02 | - |
| T179-SYN-J4AN7 | SECURITY: AntiCheat's dormant inputs -- mark agent seats, wire GM exemption and the periodic pass, and DELETE the checks no shard can ever feed, so a clean gate means clean | done | openhands-synmergia-experiences | 2027-01-03 | #405 #582 |
| T180-SYN-QM4VT | UX: the empty states read -- the journal's empty card spans its column and the class strip's summary says what the choice unlocks, with the screen audit re-run at both scales | done | ux-openhands | 2027-01-02 | #583 |
| T181-SYN-XJZ1K | TEST: the screen audit measures a screen in its real pane, not the staged rect -- a 500x450 journal is judged by 500x450, and a stray outside its pane is named | done | ux-openhands | 2027-01-02 | #558 |
| T182-SYN-Q7W3N | UX: an empty journal column shows its card instead of its scroll -- the card fills the column and centres, and the pane stays its authored 500x450 (a grow-to-content seat had left it 1147 then 569 tall) | done | ux-openhands | 2027-01-02 | #593 |
| T183-SYN-WFHQ9 | UX: a Buy the purse cannot cover says how much is missing and will not fire -- the greyed stop reads 'Need N more', the press refuses on the same shortfall, and the class strip's summary reads in two lines | done | ux-openhands | 2027-01-02 | #595 |
| T184-SYN-E43R5 | EXPERIENCES: an incoming parcel trade reaches the other side -- a toast while they are online and a durable mail note when they are away, so a deposit is never silent | done | openhands-synmergia-experiences | 2027-01-03 | #586 #600 |
| T185-SYN-CW4Y2 | UX: a sale the merchant refuses says why at the press -- the Sell stop greys on the till's own sentence, the note states it, and the compact class card cuts a long description at a word with an ellipsis | done | ux-openhands | 2027-01-02 | #601 |
| T186-SYN-AT95J | UX: a refused sale quotes no price it will not pay (the line says WHAT, the note says WHY), and a class description never breaks a word -- a word wider than the card is cut at the boundary before it, or shows the ellipsis alone | done | ux-openhands | 2027-01-02 | #613 |
| T187-SYN-NCKZQ | EXPERIENCES: a party invite can be ANSWERED -- the invitee's own pending invite is the section's subject (visible with no party), Accept and Decline are wired to the service's own doors, and a sent invite still reads as sent | done | openhands-synmergia-experiences | 2027-01-02 | #616 |
| T188-SYN-NV81P | UX: the screen audit runs with no display -- the measure pass is headless on the player's canvas, the ink pass is skipped by name, and the audit is a CI gate in [ui] | done | ux-openhands | 2027-01-02 | #623 |
| T189-SYN-HANKS | UX: the dialogue's seat is measured under the HUD that hosts it -- bottom-wide 50/320/160, the same canvas at 800x450, and a re-flowed small canvas as the control; T175 verified and closed | done | ux-openhands | 2027-01-02 | #630 |
| T192-SYN-4QK7D | UX: a pane is seated in the box a player gets -- the seat box was the root window's square canvas, so the audit printed the journal at y 415 on a 720-tall screen (a number no player sees); the shipped client, driven with Playwright at 1280x720, says (390, 135) | done | ux-openhands | 2027-01-02 | #647 |
| T0G06T-SYN-2MQPM | WORLD: housing, mail, quests and title IDs -- every system already has a row, a service and a test | done | world-freebuff | 2026-12-31 | #492 |
| T0G06T-SYN-7JY32 | DATA: dead content and honest reachability -- every quest, item, recipe and gate reaches a door that reads its own fields | done | data-buffy | 2026-12-31 | #496 |
| T0G06T-SYN-B0SCT | SECURITY: gate the baseline sweep and close the untrusted-input boundary | done | - | 2026-12-31 | #501 #499 #500 |
| T0G06T-SYN-BGNAZ | TERRAIN: finish the rewild correction, then kelp caustics, refraction and a weed texture | done | SYN-openhands | 2026-12-31 | #495 |
| T0G06T-SYN-MMS5J | TERRAIN: attribute the -18.6% hill capture and refresh the stale dry-grass control | done | SYN-openhands | 2026-12-31 | #505 |
| T0G06T-SYN-MXTAX | SCALE: tick budget, client cap, soak and cross-shard handoff -- measured, not asserted | done | SYN-openhands | 2026-12-31 | #488 |
| T0G06V-SYN-0XPWG | ART: an art round on the shipped models, with frames as the receipt | in progress | art-openhands | 2026-12-31 | #494 |
| T0G06V-SYN-26635 | TASKS: adopt the slot store -- migrate the board, gate it in CI | done | openhands | 2026-12-31 | #487 |
| T0G06V-SYN-2MJ1T | EXPERIENCES: the finished experiences the systems add up to | done | SYN-openhands | 2026-12-31 | #491 |
| T0G06V-SYN-VPQ1A | ENGINEERING: keep the gates honest -- the full 831-test run, the playthrough driver, the terrain probes and the heal on write | done | engineering-openhands | 2026-12-31 | #490 |
| T0G08A-SYN-P142B | SCALE: cross-shard handoff and a real long 100-client soak | done | SYN-openhands | 2027-01-01 | - |
| T0G08Q-SYN-6515B | SCALE: the 6x100 soak asserts a fixed 100 while the derived cap varies under load | done | SYN-openhands | 2026-12-31 | #488 #497 |
| T0G09F-SYN-P6RNN | WORLD: swamp biome site -- The Drowned Causeway (landmark, lore and hub chain) | done | world-freebuff | 2026-12-31 | #504 |
| T0G09G-SYN-4ZZY9 | DATA: content depth -- quests, items and recipes the hubs and biomes do not have yet | done | data-buffy | 2026-12-31 | #503 |
| T0G0BJ-SYN-19GCV | CI: the two red checks every PR carried -- dependabot cooldown keys and the ws advisory | done | art-openhands | 2026-12-31 | #506 |
| T0G0BK-SYN-F3VQH | ART: glider span and silhouette pass, then an in-world gliding receipt | done | art-openhands | 2026-12-31 | #508 |
| T0G0CT-SYN-3JZ8F | DATA: the next hub and biome content pass -- NPCs, chains and resource spread | done | data-buffy | 2026-12-31 | #509 |
| T0G0D7-SYN-6QRK9 | ART: a glide camera -- wider, higher, further seat while gliding | done | art-openhands | 2026-12-31 | #511 |
| T0G0DB-SYN-XN3YJ | WORLD: the next biome hub and the lore hooks around it | done | world-freebuff | 2026-12-31 | #510 |
| T0G0F6-SYN-AK5V0 | WORLD: the next thin biome hub, plus rendered frames of the last two | done | world-freebuff | 2026-12-31 | #515 |
| T0G0F9-SYN-GKV0M | EXPERIENCES: the remaining unnamed DictStore sites -- name what owns a row, leave what does not | done | SYN-openhands | 2026-12-31 | #514 |
| T0G0F9-SYN-ZE4F0 | SECURITY: the ws advisory -- #498's bump rode #503, record it | done | SYN-openhands | 2026-12-31 | #503 |
| T0G0G9-SYN-GZ8M8 | DATA: the remaining thin hubs and the biome goods they should sell | done | data-buffy | 2026-12-31 | #519 |
| T0G0HM-SYN-SKA3H | ART: a glider equip lane -- slot, GliderData records and one reachable acquisition path | done | art-openhands | 2026-12-31 | #525 |
| T0G0HZ-SYN-5RVJH | WORLD: make the CauseWay and Emberreach sit in their ground, and clean the hub HUD labels | done | world-freebuff | 2026-12-31 | #527 |
| T0G0JJ-SYN-7633T | DATA: side content and the systems players touch daily -- chests, mail rewards, event tables | done | data-buffy | 2026-12-31 | #523 |
| T0G0PM-SYN-QFHZ0 | DATA: make the hazard cache seals require a focused ward | done | data-buffy | 2026-12-31 | #530 |
| T0G0R7-SYN-TA1TH | DATA: the other factions get standing and a face | done | data-buffy | 2026-12-31 | #532 |
| T0G0RM-SYN-K6P65 | WORLD: arch stone that reads as stone, and water that reads as water | done | world-freebuff | 2026-12-31 | #533 |
| T0G2FK-SYN-2K6CQ | WORLD: still water checked on every lake, and an Arch with a real silhouette | done | world-freebuff | 2027-01-01 | #538 |
| T0G2FQ-SYN-ZBSQH | DATA: the graph drift closes, and the re-dressed places get lore | done | data-buffy | 2027-01-01 | #537 |
| T0G2JH-SYN-TWCFR | WORLD: rugged Arch shafts, clearer lakes, and the lake backdrop check | done | world-freebuff | 2027-01-01 | #552 |
| T0G2JK-SYN-AKY2C | ART: glider_storm_spine reaches a door, priced as the fastest wing | done | art-openhands | 2027-01-01 | #547 |
| T0G2JK-SYN-CFV2G | ART: the wing silhouette brief -- span and lift carry identity | done | art-openhands | 2027-01-01 | #547 |
| T0G2JK-SYN-XANEQ | ART: six wing icons, one per glider record, in the mount icon surface | done | art-openhands | 2027-01-01 | #547 |
| T0G2JW-SYN-HAZST | EXPERIENCES: the admin model -- three ranks, and every privileged power behind a logged-in GM-class body | done | SYN-openhands | 2027-01-01 | #549 |
| T0G2M0-SYN-NV43D | EXPERIENCES: the web admin dashboard rebuilt on the real ladder -- Guide/GM/Admin from #549, the GM-class body, the Skywarden and the owner key, and the real server commands | done | SYN-openhands | 2027-01-01 | #549 #551 #555 |
| T0G2MM-SYN-TVBTF | SCALE: the session follows a handed-off player (stream, sequence, state) | done | SYN-openhands | 2027-01-01 | #554 |
| T0G2N3-SYN-FR5VD | ART: six wing bodies -- each glider gets its own silhouette from sculta | done | art-openhands | 2027-01-01 | #559 |
| T0G2NX-SYN-NRNH2 | WORLD: natural continents through a pure coastline layer | done | world-freebuff | 2027-01-01 | #570 |
| T0G2Q2-SYN-98ZH3 | CI: a superseded run reads CANCELLED, not a failed gate | done | SYN-openhands | 2027-01-01 | #555 |
| T0G2QB-SYN-3T134 | GATE: the closure leg prints the heaviest ten files, so a raise names its source | done | art-openhands | 2027-01-01 | #559 |
| T0G2R6-SYN-0FEVS | BOARD: a round is a file and the day index is generated; a key can carry the work lane as a tag | done | SYN-openhands | 2027-01-01 | #562 |
| T0G2RP-SYN-7GJ4B | ENGINEERING: the journey probe waits on the world, not on a clock -- cairn's g8 red was a 12 s wall bound, not a broken flow | done | SYN-openhands | 2027-01-01 | #564 |
| T0G2RV-SYN-01Q6P | BOARD: staging publishes a playable web build, and a lane claims its own row (next --claim) instead of a hand-written brief | done | SYN-openhands | 2027-01-01 | #563 #565 |
| T0G2SJ-SYN-WSM9N | BOARD: a preview proxies the pack, the engine and the tiles from production, so a promote is playable with no dashboard step | done | SYN-openhands | 2027-01-01 | #565 |
| T0G2TQ-SYN-MY165 | BOARD: a claim is checked against open PRs and only counts once it is pushed -- scripts/task_claim.sh | done | SYN-openhands | 2027-01-01 | #571 |
| T0G2W3-SYN-SES4E | NET: per-peer AOI/diff scoping for the tick -- scope each peer's updates to what it can see, diff against what it was last sent, and re-run the ladder so the budget is measured again (today one row per client reaches every client: 952 KB/tick, 19 MB/s at 100 peers) | done | SYN-openhands | 2027-01-01 | #581 |
| T0G2W6-SYN-C3KPJ | CI: a committed merge-conflict marker fails the docs gate -- the marker pass lints every tracked Markdown file and its own self-test proves each of the six cases can fail | in progress | SYN-openhands | 2027-01-03 | - |
| T0G2W6-SYN-N631A | SECURITY: a check that fires is the violation -- `SecurityService`'s four doors read the rule backwards AND its unregistered path as clean, so the moderation chain could never count; the verdict is now three-state, the dead predicates are deleted, one live door enforces it, and a refusal leaves an admin receipt | in progress | SYN-openhands | 2027-01-03 | - |
| T0G2WA-SYN-9PF5E | ART: the gear pipe carries a real mesh end to end -- six weapon and two armour references cropped and briefed, and a sculta longsword through the import door | done | SYN-openhands | 2027-01-01 | #574 |
| T0G2X6-SYN-SNW5K | WORLD: snowline follows ridges and valleys, the eye-level sky horizon is level, and dry ground grass closes its gap | done | world-freebuff | 2027-01-02 | #609 |
| T0G2YG-SYN-CPTEN | EXPERIENCES: the parcel-trade panel -- pick a counterparty, drop a parcel and gold into your side, watch their side appear, confirm once and read the receipt, behind the panel gates (z-stack, service seam, a11y rows) | done | openhands-synmergia-experiences | 2027-01-01 | #432 #586 |
| T0G2YR-SYN-Y55BE | WORLD: the 100 m bench stage is retired -- every test names the ground it stands on; content stages on world_main, the hero on HERO_STAGE_M, and the arity is gated | done | SYN-openhands | 2027-01-01 | #584 |
| T0G2YX-SYN-7KPCZ | NET: a tick's bytes ride as base64, and the client decodes them so apply_diff works (path interning retired on its own 2% measurement) | done | SYN-openhands | 2027-01-01 | #587 |
| T0G311-SYN-WZFEF | NET: the tick ladder re-run at 100 peers in the production row shape, with the codec before/after and the second-host readiness note | done | SYN-openhands | 2027-01-02 | #594 |
| T0G32F-SYN-SXYAR | CI: a fast run's wall is its slowest group -- the narrow tier splits at 50 tests a group (PER_GROUP_FAST), and a group's setup share is priced from a real log | done | SYN-openhands | 2027-01-02 | #599 |
| T0G337-SYN-A69JD | ART: the armour half of the gear pipe -- per-slot briefs for both plate kits, and a real leather chestpiece worn by the bandit a player loots it from | done | SYN-openhands | 2027-01-02 | #606 |
| T0G33P-SYN-8ZKNJ | NET: 50 shards x 100 -- the cross-shard routing design: what a seam message carries, which budget line pays for it, and the one measured number that scopes the first hop | done | SYN-openhands | 2027-01-03 | #604 |
| T0G34J-SYN-CN0NP | CI: the mesh soak is owed per push-to-main and per an explicit dispatch input, so an ordinary PR pays the tests -- measured 369 s -> 178 s on the same PR shape | done | SYN-openhands | 2027-01-02 | #607 |
| T0G354-SYN-271XY | GATE: the autoload closure ceiling is a budget, not a pin -- the failure names the measured value and the exact line, and the growth is measured before any split | done | SYN-openhands | 2027-01-02 | #611 |
| T0G35E-SYN-MSX0S | NET: the first hop of 50x100 -- a client on a shard seam reads the foreign band from the shard that owns it (a zero read budget refuses by name and leaves it absent AND counted), and the roster refuses a handoff at the cap the socket enforces | done | SYN-openhands | 2027-01-02 | #614 |
| T0G35H-SYN-1RHD1 | ART: the leather chest's close-range pass (stitched side seam + strap-joint buckle plate) and the plate-record handoff for the Data lane | done | SYN-openhands | 2027-01-02 | #615 |
| T0G360-SYN-J5Z58 | GATE: the task store's generated indexes are derived files in the conflict path -- every merge rewrote labs/tasks/README.md (75 of 327 merges in five days), so untrack both indexes and keep the gate regenerating them | done | SYN-openhands | 2027-01-02 | #617 |
| T0G361-SYN-7GDZD | ART: the leather legguards through the same door -- 0.432 x 0.360 x 0.334 m, 21 parts, 604 tris, worn by the smithy-sold Leather Legguards | done | SYN-openhands | 2027-01-02 | #618 |
| T0G37A-SYN-CD3J3 | WORLD: terrain bypass windows are per thread so the deck keeps walk law, test_story_splash reads authored zone lore rows, and fresh eye-level snow edge, horizon and dry ground frames land after the trim | done | world-freebuff | 2027-01-02 | #620 |
| T0G38A-SYN-5R38A | WORLD: the far waterline follows the true coast -- sea-straddling ring quads split four levels deep and only their land side is emitted, so the coast stops bridging over the sea | done | world-freebuff | 2027-01-02 | #635 |
| T0G391-SYN-3KGF4 | CI: a PR's wall is its slowest group -- deal tests by MEASURED cost, and print each test's seconds so the table is a receipt | done | SYN-openhands | 2027-01-02 | #626 |
| T0G392-SYN-PCQPF | EXPERIENCES: the leader's invite book shows each invite's outcome (accepted, declined, expired) and never offers a member, and leaving a party is refused by name when it would strand a member | done | openhands-synmergia-experiences | 2027-01-02 | #628 |
| T0G393-SYN-QAKDN | ART: the leather boots through the same door -- 0.165 x 0.420 x 0.305 m, 24 parts, 512 tris, a mirrored pair off one asset worn by the smithy-sold Leather Boots | done | SYN-openhands | 2027-01-02 | #625 |
| T0G39A-SYN-R39SD | WORLD: the wet shore band is measured along the ground from the waterline (mean 52.7 m -> 4.1 m at the cove), and the round 38 close-out lands: an all-sea ring draws no empty surface, the near-cover test passes, and the savanna probe far clip reaches the true coast | done | world-freebuff | 2027-01-02 | #643 |
| T0G3AM-SYN-C347A | NET: one seam message per PAIR per tick carries a box list -- the owner answers ONE union band and the seat splits it per client, so N boundary clients cost one request (measured toward thousands at the 6000 us cap) | done | - | 2027-01-02 | #614 #631 |
| T0G3VD-SYN-DGZED | TEST: probe_playtest_r12's A11 read a second copy of the map painter -- the chart paints land_map_color and the probe graded map_color, so the full sweep was red on cairn | done | - | 2027-01-02 | #637 |
| T0G3W0-SYN-YTKTP | ART: the Bulwark Anchor Plate, the first plate piece -- 0.400 x 0.400 x 0.300 m asset, pair spans 0.884 m worn, 23 parts, 596 tris, bought from Dagr at Gate-Warden | done | SYN-openhands | 2027-01-02 | #638 |
| T0G3WH-SYN-SPM73 | SRV: the log sink has ONE bounded law -- a flood is rate-limited and drop-counted, a race cannot interleave a line or lose a counter, and rotation prunes by size/count/age inside an authored resource budget | done | SYN-openhands | 2027-01-02 | #646 |
| T0G3WJ-SYN-4CF3X | TOOLING: the CLI's release door cannot release a reservation (note for appstruct) | in progress | SYN-openhands | 2027-01-02 | - |
| T0G3WJ-SYN-Y3ZCV | TOOLING: task_ids.py next asks the store's mint door, never the retired board | in progress | SYN-openhands | 2027-01-02 | - |
| T0G3X0-SYN-N13XZ | EXPERIENCES: the E-prompt answers for what the key opens -- the tracker's first instruction ("Talk to Village Elder") had no on-screen how, both authored include shapes resolve, and a screen reader hears the prompt itself | done | - | 2027-01-02 | #645 |
