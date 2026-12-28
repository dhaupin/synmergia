#!/usr/bin/env python3
"""Painted icon pack workflow: flat/missing record icons -> Gemini-style icons.

The Gemini drop painted `game/icons/` and `game/ui/icons/` in one hand-painted
style (thick dark ink outline, chunky silhouette, saturated colour, transparent
background, 64/96/128 px). 67 icons were never painted: they were still the
32 px flat silhouettes `gen_icons.py` minted (8-15 colours on an opaque
tile). This tool owns the workflow that replaces them with painted icons in
the SAME style. Later data records that shipped with an empty `icon_path`
(8 ward tablets, 8 mounts, 4 quests, 1 dungeon portal -- 2026-12-24) were
added to SPECS and painted through the same workflow:

  1. SOURCE   `--list` prints the pending icons and their prompts; each icon
              is rendered once with the workspace image tool, on a flat pure
              white background, with the style reference sheet (`--style-sheet`)
              attached in the prompt. A 4x4 sheet (16 icons on one pure white
              render, listed row-major in the prompt) is sliced into cells by
              the white gutters; `--import-sheet` handles that path.
  2. IMPORT   `--import ID RAW.jpg [--url URL]` archives the render (512 px
              WebP q90 under game/data/art/src/icons/) and records the prompt,
              subject, size and source URL in its manifest.json.
              `--import-sheet SHEET --ids ID... [--url URL]` cuts the sheet into
              cells (white-gutter band detection, 4 columns by default) and
              imports each cell in row-major order.
  3. CUT      `--cut` keys the white background out (border flood fill + an
              alpha matte on the anti-aliased outline edge), crops to the
              silhouette, and scales it to the family's canon size with the
              same ~90 % fill the Gemini icons carry. Writes RGBA PNGs.
  4. REVIEW   `--review OUT.png` writes a labelled contact sheet;
              `--review-only ID...` limits the sheet to the named icons.
  5. CHECK    `--check` exits non-zero if any listed icon is missing, still
              flat (fewer than 100 opaque colours), or the wrong size.

No dependency beyond Pillow (run with `~/.venvs/art/bin/python`). The flat
placeholders stay under the old `gen_icons.py --check` law: the paths and
names do not change, only the pixels.

Run:
  ~/.venvs/art/bin/python scripts/icon_art.py --list
  ~/.venvs/art/bin/python scripts/icon_art.py --import items/armor_leather_boots raw.jpg --url ...
  ~/.venvs/art/bin/python scripts/icon_art.py --cut
  ~/.venvs/art/bin/python scripts/icon_art.py --review artifacts/art_work/icons/pack_sheet.png
  ~/.venvs/art/bin/python scripts/icon_art.py --check
"""

import argparse
import json
import sys
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
ICONS = GAME / "icons"
ARCHIVE = GAME / "data" / "art" / "src" / "icons"
MANIFEST = ARCHIVE / "manifest.json"
RAW_DIR = ROOT / "artifacts" / "art_work" / "icons" / "raw"

# Painted means: at least this many distinct opaque colours. The flat
# placeholders have 8-15; the Gemini icons have 289-4000+.
PAINTED_MIN_COLOURS = 100
# Background key: a pixel within this distance of white (255 - min(r,g,b))
# and connected to the border is background.
BG_T = 26
# Share of the canvas the silhouette fills (the Gemini icons fill ~0.88-0.91).
FILL = 0.90

# The style reference sheet: six Gemini-painted icons from the shipped pack.
STYLE_REFS = ["items/axe_iron", "currency/concord_sigil", "status/burn",
              "mounts/meadow_pacer", "resources/iron_ore", "buffs/haste"]

STYLE = ("Hand-painted 2D fantasy RPG game icon in the style of the reference sheet: "
         "bold chunky silhouette, thick dark ink outline around the whole shape, rich saturated "
         "colours, smooth painterly shading with a few crisp highlights, readable at 64 pixels. "
         "One single centred object that fills most of the square frame, three-quarter view. "
         "Flat pure white background (#FFFFFF). No drop shadow, no ground, no outer glow, "
         "no frame, no border, no text, no letters, no watermark.")

REF_STYLE = ("Use the attached reference sheet ONLY for its art style: hand-painted 2D fantasy "
             "game icons with thick dark ink outlines, chunky bold silhouettes, rich saturated "
             "colours, smooth painterly shading and crisp small highlights. Draw ONE new icon in "
             "exactly that style: {subject}. Centred, one standalone object filling most of the "
             "square frame, three-quarter view. Flat pure white background (#FFFFFF). No drop "
             "shadow, no ground, no outer glow, no frame, no border, no text, no letters, no watermark.")


def _s(family, title, subject, size=64):
    return {"family": family, "title": title, "subject": subject, "size": size}


# id -> spec. The original 67 were the flat 32 px placeholders
# (25 achievements, 11 furnishings, 16 items, 12 quests, 1 enemy, 1 event,
# 1 vehicle); the 21 ids marked 2026-12-24 are record icons added later.
# Sizes follow the family: 64 px like items/resources/status/buffs,
# 96 px for mounts/portals/houses/the vehicle.
SPECS = {
    # -- achievements (25) ---------------------------------------------------
    "achievements/collector": _s("achievements", "Collector",
        "a small open wooden treasure chest overflowing with trinkets, cut gems and gold coins"),
    "achievements/elite_hunter": _s("achievements", "Elite Hunter",
        "a horned beast skull trophy mounted on a round wooden shield with two crossed arrows behind it"),
    "achievements/explorer": _s("achievements", "Explorer",
        "a brass compass with a small rolled map tied beside it"),
    "achievements/first_blood": _s("achievements", "Trial by Fire",
        "a padded straw training dummy with a painted red target ring on its chest, a wooden practice sword striking it"),
    "achievements/first_boss": _s("achievements", "Giant Slayer",
        "a huge dark horned giant crown toppled and split by a glowing sword driven into it"),
    "achievements/first_chat": _s("achievements", "Breaking the Silence",
        "two overlapping speech bubbles, one pale parchment and one gold, with three dots on the front bubble"),
    "achievements/first_pvp_kill": _s("achievements", "Last Light",
        "a golden war banner with a burning star emblem, its cloth rippling"),
    "achievements/guild": _s("achievements", "Guild Member",
        "a quartered heraldic guild shield with a gold ribbon draped under it"),
    "achievements/horde_breaker": _s("achievements", "Bloom Contained",
        "a sealed glass jar holding a glowing violet fungal bloom, bound with two iron chains"),
    "achievements/horde_mvp": _s("achievements", "Horde MVP",
        "a golden star medal hanging from a crimson ribbon with laurel leaves"),
    "achievements/kill_streak_10": _s("achievements", "Bloodthirsty",
        "a single-edged iron blade with a crimson edge and one bright red blood drop at the tip"),
    "achievements/kill_streak_25": _s("achievements", "Juggernaut",
        "a heavy dark iron war-helm with two short horns and a riveted brow band"),
    "achievements/kill_streak_3": _s("achievements", "Heating Up",
        "a short iron sword wrapped in a small warm orange flame"),
    "achievements/kill_streak_5": _s("achievements", "On Fire",
        "a sword engulfed in bright roaring orange flame"),
    "achievements/kill_streak_50": _s("achievements", "Unkillable",
        "a battered iron round shield with golden light glowing from its cracks"),
    "achievements/master_slayer": _s("achievements", "Master Slayer",
        "a golden skull crest over two crossed swords framed by a laurel wreath"),
    "achievements/ob_explorer": _s("achievements", "Know the Land",
        "a folded parchment map with a glowing teal waypoint marker on it"),
    "achievements/ob_first_blood": _s("achievements", "First Steps in Battle",
        "a short iron sword stuck upright in a cut wooden stump"),
    "achievements/ob_first_skill": _s("achievements", "First Techniques",
        "an open spellbook with a glowing blue rune rising from its pages"),
    "achievements/ob_graduation": _s("achievements", "Beyond the Shards",
        "three glowing crystal shards splitting apart with light between them"),
    "achievements/ob_loot": _s("achievements", "Spoils of War",
        "a tied brown leather loot sack with gold coins spilling from its mouth"),
    "achievements/ob_wake": _s("achievements", "A New Dawn",
        "a golden rising sun with long rays breaking over a dark horizon line"),
    "achievements/slayer": _s("achievements", "Slayer",
        "a broadsword driven straight through a pale skull"),
    "achievements/social": _s("achievements", "Social Butterfly",
        "a golden butterfly with a small crimson ribbon"),
    "achievements/trader": _s("achievements", "Trader",
        "a brass balance scale with a gold coin on each pan"),
    # -- furnishings (11) ----------------------------------------------------
    "furnishings/anvil_iron": _s("furnishings", "Iron Anvil",
        "a heavy black iron anvil on a cut wooden stump"),
    "furnishings/bed_plank": _s("furnishings", "Plank Bed",
        "a simple wooden plank bed with a rolled wool blanket and a white pillow"),
    "furnishings/bookshelf_salvage": _s("furnishings", "Salvage Bookshelf",
        "a weathered wooden salvage bookshelf crowded with books and loose papers"),
    "furnishings/cauldron_brew": _s("furnishings", "Brew Cauldron",
        "a squat black iron cauldron of bubbling green brew over a low orange flame"),
    "furnishings/chair_wood": _s("furnishings", "Wooden Chair",
        "a plain sturdy oak chair, three-quarter view"),
    "furnishings/coat_rack_root": _s("furnishings", "Root Coat Rack",
        "a coat rack grown from a curling wooden root holding a traveler's green cloak and a satchel"),
    "furnishings/fireplace_stone": _s("furnishings", "Stone Fireplace",
        "a cozy grey stone fireplace with a warm orange fire burning inside"),
    "furnishings/forge_coal": _s("furnishings", "Coal Forge",
        "a charcoal forge with glowing orange coals and leather bellows on its side"),
    "furnishings/lantern_post": _s("furnishings", "Lantern Post",
        "a timber post topped with an amber glass lantern glowing warm yellow"),
    "furnishings/potted_megaseed": _s("furnishings", "Potted Megaseed",
        "a green megaseed sprout curling out of a metal gear-cog planter"),
    "furnishings/workbench_oak": _s("furnishings", "Oak Workbench",
        "a sturdy oak carpenter's workbench with a saw, a hammer and wood shavings"),
    # -- items (16) ----------------------------------------------------------
    "items/armor_leather_boots": _s("items", "Zenithforged Leather Boots",
        "a pair of sturdy tan leather boots with a folded cuff and thick stitched soles"),
    "items/armor_leather_gloves": _s("items", "Zenithforged Leather Handwraps",
        "a pair of tan leather fingerless handwraps with thick stitched wrist straps"),
    "items/armor_leather_helm": _s("items", "Zenithforged Helm",
        "a brown leather flight helm with stitched seams, cheek flaps and a small brass buckle"),
    "items/armor_leather_legs": _s("items", "Leather Legguards",
        "a pair of waxed dark-brown leather leg guards with double stitching"),
    "items/breather_abyss_pearl": _s("items", "Abyssal Breather",
        "a luminous azure pearl hanging on a braided kelp cord beside a short reed tube"),
    "items/breather_lungshell": _s("items", "Lungshell",
        "a cream and rose spiral conch shell with a mouth-blown opening at its tip"),
    "items/breather_reed": _s("items", "Hollow Reed",
        "a short hollow reed pipe (bamboo-like breathing tube) with a notched mouthpiece, green-brown, lying diagonally, no blade"),
    "items/coin_ancient": _s("items", "Festival Token",
        "a stamped brass token coin with a worn star emblem and a small hole for a cord"),
    "items/crate_sky": _s("items", "Sky Crate",
        "a small wooden crate sealed with a glowing blue sky-sign stamp on its lid"),
    "items/scrap_lumber": _s("items", "Scrap Lumber",
        "a bundle of drift-sanded wooden planks tied with rope"),
    "items/sealed_crate": _s("items", "Sealed Crate",
        "a small iron-banded wooden supply crate closed with a round wax seal"),
    "items/sealed_writ": _s("items", "Sealed Writ",
        "a rolled parchment writ sealed with a glowing blue conduit wax seal and a cord"),
    "items/skiff_ticket": _s("items", "Skiff Ticket",
        "a punched parchment ticket stub with a small painted skiff and wave marks"),
    "items/skysplitter": _s("items", "Skysplitter",
        "a huge starmetal greatsword with a dark blue blade full of starry glints and a gold guard"),
    "items/strait_charm": _s("items", "Strait Charm",
        "a small knot of rope sealed in glossy black pitch, hung as a talisman"),
    "items/ticket_soulbind": _s("items", "Soulbinder's Ticket",
        "a pillared stub of pale Concord lead stamped with a spiral soulbinder's mark"),
    # -- ward tablets (8, added 2026-12-24 for the acc_tablet_* records) ------
    "items/tablet_clay": _s("items", "Clay Ward Tablet",
        "a palm-sized fired red river-clay tablet pressed with a carved spiral Convergence sigil and a warm ember edge"),
    "items/tablet_ember": _s("items", "Ember Ward Tablet",
        "a slab of soot-dark slate tablet with one glowing orange line of rune script across its face"),
    "items/tablet_mycel": _s("items", "Mycel Ward Tablet",
        "a porous moss-green stone tablet threaded with living white fungal filaments and tiny mushrooms at its base"),
    "items/tablet_rime": _s("items", "Rime Ward Tablet",
        "a pale icy-blue stone tablet furred with white frost and etched with a slow spiral rune"),
    "items/tablet_storm": _s("items", "Storm Ward Tablet",
        "a jagged storm-grey stone plate with pale-blue lightning branches forking across its etched face"),
    "items/tablet_tide": _s("items", "Tide Ward Tablet",
        "a slab of blue-green sea-glass tablet with a slow luminous current swirling beneath its surface"),
    "items/tablet_void": _s("items", "Void Ward Tablet",
        "a smooth black void-stone tablet with no reflection and a single pale star glowing at its centre"),
    "items/tablet_wayfarer": _s("items", "Wayfarer's Tablet",
        "a palm-sized clouded teal crystal tablet with a single hairline glowing crack across its face"),
    # -- enemies (1) ---------------------------------------------------------
    "enemies/slime": _s("enemies", "Slime",
        "a round gelatinous green meadow slime with shiny highlights, two dark eyes and a dripping underside"),
    # -- enemy records (31, added 2026-12-24 for the empty enemy icon_paths) --
    "enemies/bandit": _s("enemies", "Bandit",
        "a ragged hooded outlaw bandit gripping a rusty notched short sword"),
    "enemies/blight_lizard": _s("enemies", "Blight-Lizard",
        "a long-limbed bruised-violet blight lizard with pale lichen patches and wild eyes"),
    "enemies/bloomwrought_warden": _s("enemies", "Bloomwrought Warden",
        "rusted sentinel plate armour overgrown with glowing violet fungal bloom"),
    "enemies/clockwork_saint": _s("enemies", "The Clockwork Saint",
        "a cracked porcelain saint statue with a broken brass clock face in its chest"),
    "enemies/coast_pecker": _s("enemies", "Coast Pecker",
        "a scruffy white gull with a hooked orange beak holding a stolen gold ring"),
    "enemies/depths_thornhide": _s("enemies", "Depths Thornhide",
        "a hound-shaped beast woven from dark thorns and green moss with glowing amber eyes"),
    "enemies/drowned_custodian": _s("enemies", "Drowned Custodian",
        "a barnacled drowned clerk in a tattered coat clutching a soggy ledger"),
    "enemies/feral_spore_spider": _s("enemies", "Feral Spore-Spider",
        "a hunched bristling violet spider with a cracked glass sac venting glowing spores"),
    "enemies/field_hopper": _s("enemies", "Field Hopper",
        "a bright green meadow grasshopper with huge eyes and long folded jumping legs"),
    "enemies/gloam_polyp": _s("enemies", "Gloam Polyp",
        "a huge fleshy violet fungal polyp with a gaping spore-spewing maw"),
    "enemies/gloam_whisp_moth": _s("enemies", "Gloam Whisp Moth",
        "a large dusky grey moth dusted with glowing pale-blue pollen on its wings"),
    "enemies/gloamwood_stalker": _s("enemies", "Gloamwood Stalker",
        "a hunched shadowy moss-backed forest stalker with long claws and glowing pale eyes"),
    "enemies/gull_nestmaw": _s("enemies", "Nestmaw of Gull Island",
        "a giant gaping woven nest maw ringed with stolen anchors and gold rings"),
    "enemies/ledgewarden_construct": _s("enemies", "The Ledgewarden",
        "a riveted brass and iron old-order construct with glowing teal joints"),
    "enemies/mirage_hound": _s("enemies", "Mirage Hound",
        "a sandy desert hound with a shimmering doubled heat-haze outline behind it"),
    "enemies/mossbound_herald": _s("enemies", "The Mossbound Herald",
        "a colossal mossy tortoise carrying a ruined temple garden on its shell"),
    "enemies/rootmaw_brute": _s("enemies", "Rootmaw Brute",
        "a lanky bark-skinned troll-kin brute with long root-tusk jaws"),
    "enemies/rust_root_crab": _s("enemies", "Rust-Root-Crab",
        "a huge mossy crab whose one claw has overgrown into a split rusted boulder mace"),
    "enemies/salt_wretch": _s("enemies", "Salt Wretch",
        "a cracked pan-crusted salt creature with shimmering brine skin"),
    "enemies/shrike_owl": _s("enemies", "Shrike-Owl",
        "a sleek cruel grey owl with twin flattened sensor ears and barbed metal talons"),
    "enemies/sporebound_matriarch": _s("enemies", "The Sporebound Matriarch",
        "a vast many-limbed violet fungal matriarch mass with glowing spore pods"),
    "enemies/thistle_boar": _s("enemies", "Thistle Boar",
        "a dark wild boar with a thick mane of purple thistle armour on its shoulders"),
    "enemies/tidebound_ancient": _s("enemies", "Tidebound Ancient",
        "an ancient barnacled sea-swimmer spirit with flowing fin ridges"),
    "enemies/tidecursed_diver": _s("enemies", "Tidecursed Diver",
        "a drowned deep-sea diver in a cracked brass helmet with kelp wrapped around it"),
    "enemies/training_dummy": _s("enemies", "Training Dummy",
        "a sturdy straw practice dummy on a wooden post with a painted red target on its chest"),
    "enemies/trench_sentinel": _s("enemies", "The Trench Sentinel",
        "a kelp-wrapped bone sentinel clutching a huge glowing abyss pearl"),
    "enemies/troll_elite": _s("enemies", "Elite Cave Troll",
        "a hulking grey cave troll covered in glowing violet arcane rune tattoos"),
    "enemies/tusker_sow": _s("enemies", "Tusker Sow",
        "a broad-shouldered wild sow with curling ivory tusks and a snarl"),
    "enemies/vault_warden": _s("enemies", "The Vault Warden",
        "a waterlogged armoured vault warden with a rusted ledger plate and polearm"),
    "enemies/void_lord": _s("enemies", "Void Lord",
        "a floating armoured void lord wreathed in dark starry temporal distortion"),
    "enemies/wolf": _s("enemies", "Wolf",
        "a fierce grey timber wolf with bared fangs"),
    # -- buff records (48, added 2026-12-24 for the empty buff icon_paths) ---
    "buffs/aggro_horn": _s("buffs", "Aggro Horn",
        "a curved brass hunting horn with glowing red sound rings bursting from its bell"),
    "buffs/amplify": _s("buffs", "Amplified",
        "a glowing golden plus sign rising inside a bright radiant ring of light"),
    "buffs/ancestral_guardian": _s("buffs", "Ancestral Guardian",
        "a translucent teal ancestral spirit guardian with open arms shielding a small figure"),
    "buffs/barrier_field": _s("buffs", "Barrier Field",
        "a translucent golden dome barrier shimmering around a glowing core"),
    "buffs/barrier_zone": _s("buffs", "Barrier Zone",
        "a glowing cyan energy wall segment raised like a small fortress barrier"),
    "buffs/battle_cry": _s("buffs", "Battle Cry",
        "a glowing red-orange clenched gauntlet raised with upward surge lines"),
    "buffs/battle_cry_dmg": _s("buffs", "Battle Fury",
        "a red war banner with a roaring flame and an upward bright arrow"),
    "buffs/catalyst_crit": _s("buffs", "Catalyzed",
        "a golden spark bursting from a tipped vial shaped like a crosshair star"),
    "buffs/damage_shunt": _s("buffs", "Damage Shunt",
        "a glowing blue cube core with three orange damage arrows deflected into a hexagonal lattice"),
    "buffs/deaggro": _s("buffs", "Threat Reset",
        "a golden eye closing with three small curved arrows sinking down and away"),
    "buffs/defensive_stance": _s("buffs", "Defensive Stance",
        "an iron-buckled shield braced behind crossed forearms in a guarded stance"),
    "buffs/divine_shield": _s("buffs", "Divine Shield",
        "a golden halo-rimmed shield of light with a white star glowing in its centre"),
    "buffs/earthshield": _s("buffs", "Earthshield",
        "a floating shield made of living grey stone and green moss plates"),
    "buffs/emergency_override": _s("buffs", "Emergency Override",
        "a glowing red-orange warning beacon light with a sturdy iron shield over it"),
    "buffs/enchant_weapon": _s("buffs", "Enchanted Weapon",
        "a steel sword blade wrapped in glowing violet-cyan rune light"),
    "buffs/energy_transfer": _s("buffs", "Energy Transfer",
        "two glowing blue energy orbs linked by a bright arc of flowing power"),
    "buffs/firewall_protect": _s("buffs", "Firewall Protected",
        "a wall of bright orange flame blocking a stream of dark arrows"),
    "buffs/fortify": _s("buffs", "Fortified",
        "a heavy iron shield reinforced with rivets and a golden brace plate"),
    "buffs/group_shield": _s("buffs", "Shield Wall",
        "three small allies sheltered under one large glowing golden dome shield"),
    "buffs/heal_link": _s("buffs", "Soul Link",
        "two glowing golden rings linked by a chain of soft green healing light"),
    "buffs/immortal_form": _s("buffs", "Immortal Form",
        "a glowing golden armoured titan figure standing like a statue with radiant light"),
    "buffs/immunity": _s("buffs", "Last Bastion",
        "a gleaming golden bastion shield surrounded by a bright unbroken halo"),
    "buffs/intervene": _s("buffs", "Intervened",
        "a gauntleted arm reaching out to shield a smaller armoured ally with golden light"),
    "buffs/last_stand": _s("buffs", "Last Stand",
        "a cracked iron shield planted on the ground with bright golden light burning from its cracks"),
    "buffs/layered": _s("buffs", "Shield Redundancy",
        "three overlapping translucent blue and gold shield plates stacked together"),
    "buffs/mana_shield": _s("buffs", "Mana Shield",
        "an arcane blue energy shield with a glowing mana crystal core"),
    "buffs/mana_surge": _s("buffs", "Mana Surge",
        "a swirling fountain of bright blue mana energy rising in a spiral"),
    "buffs/overcharge": _s("buffs", "Overcharged",
        "a glowing orange overcharged core with vivid red lightning arcs"),
    "buffs/overclock_ally": _s("buffs", "Overclocked",
        "a brass clockwork gear spinning fast with bright orange speed streaks"),
    "buffs/rally_dd": _s("buffs", "Rallied",
        "a raised golden war banner with a glowing star and rising golden sparks"),
    "buffs/reflect": _s("buffs", "Reflective Barrier",
        "a mirror-like curved golden barrier bouncing a red sword strike back"),
    "buffs/resistance_stolen": _s("buffs", "Resistance Siphon",
        "a glowing violet-blue shield orb draining bright motes from a cracked dark enemy rune"),
    "buffs/rune_transfer": _s("buffs", "Rune Energy",
        "a glowing cyan rune stone pouring bright blue energy into a small blue gem"),
    "buffs/rune_ward": _s("buffs", "Rune Ward",
        "a glowing cyan rune circle etched on an oval ward stone with sparks deflecting away"),
    "buffs/sanctuary_aura": _s("buffs", "Sanctuary Aura",
        "a warm golden-green aura ring with soft floating heal sparkles"),
    "buffs/shield_all": _s("buffs", "Shielded",
        "a row of three glowing blue-cyan energy shields side by side"),
    "buffs/shield_aoe": _s("buffs", "Bulwark Override",
        "a bright hexagonal blue-gold defensive matrix shield expanding outward"),
    "buffs/shield_wall": _s("buffs", "Shield Wall",
        "a tall solid wall of interlocking glowing golden-cyan shields"),
    "buffs/smart_link": _s("buffs", "Redundancy Link",
        "a glowing teal chain of three small hearts linked in a circle of healing light"),
    "buffs/stack_haste": _s("buffs", "Haste Cascade",
        "three stacked glowing green chevron arrows pointing upward with motion streaks"),
    "buffs/storm_aura": _s("buffs", "Storm Aura",
        "a small swirling storm cloud with bright blue lightning bolts circling a warrior"),
    "buffs/system_shield": _s("buffs", "System Shield",
        "a glowing cyan holographic shield with a circuit-board pattern"),
    "buffs/threat_matrix": _s("buffs", "Threat Matrix",
        "a glowing red-orange grid of targeting reticles and an alert eye at its centre"),
    "buffs/time_anchor": _s("buffs", "Time Anchored",
        "a golden compass-like clock hand pinned to a glowing anchor weight"),
    "buffs/time_warp_haste": _s("buffs", "Time Warp",
        "a melting golden pocket watch with green speed streaks around it"),
    "buffs/stealth_deep": _s("buffs", "Deep Stealth",
        "a shadowy hooded rogue figure dissolving into dark blue-purple deep shadow"),
    "buffs/stealth_light": _s("buffs", "Light Stealth",
        "a hooded rogue silhouette half-hidden behind pale grey smoke"),
    "buffs/stealth_vanish": _s("buffs", "Vanish",
        "a hooded rogue silhouette vanishing into a burst of pale cyan smoke rings"),
    # -- debuff records (37, added 2026-12-24 for the empty debuff icon_paths) -
    "status/adaptive_corruption": _s("status", "Adaptive Corruption",
        "a jagged violet-black crack breaking through a glowing blue armor rune"),
    "status/adaptive_trap": _s("status", "Adaptive Trap",
        "a steel jaw trap with a glowing violet weakness spark in its centre"),
    "status/aggro_horn": _s("status", "Aggro Horn Target",
        "a curved brass hunting horn blaring red rings toward a small frightened figure"),
    "status/arcane_slow": _s("status", "Arcane Slow",
        "a glowing violet arcane rune with a heavy blue snail-shell spiral slowing it down"),
    "status/armor_reduce": _s("status", "Armor Reduced",
        "a battered cracked iron chestplate with a large dent and a missing chunk"),
    "status/clock_surge": _s("status", "Clock Surged",
        "a smoking broken brass clockwork gear with jagged lightning sparks"),
    "status/desync": _s("status", "Clock Desync",
        "two broken clock hands pointing away from each other with frayed blue glitch lines"),
    "status/full_stall": _s("status", "Full Stall",
        "a stuck brass gear jammed by a heavy red iron lock with frozen motion lines"),
    "status/hack": _s("status", "Hacked",
        "a glowing red terminal rune key with crackling crimson code bolts"),
    "status/hex": _s("status", "Hexed",
        "a stitched violet witch-doll with a glowing green needle and dark aura"),
    "status/holy_wound": _s("status", "Divine Judgment",
        "a golden-white searing light brand burning a dark wound mark"),
    "status/marked": _s("status", "Marked",
        "a bright red bullseye target painted on a dark stone tablet with an arrow in the centre"),
    "status/redirect": _s("status", "Redirected",
        "a curved red arrow bouncing off a small mirror away from a tiny armored figure"),
    "status/regen_mitigate": _s("status", "Regeneration Mitigated",
        "a glowing green healing cross crossed out by a heavy dark iron bar"),
    "status/resistance_drain": _s("status", "Resistance Drained",
        "a glowing blue-violet rune shield leaking bright droplets into a dark funnel"),
    "status/resistance_reduce": _s("status", "Resistance Reduced",
        "a cracked glowing blue-purple rune shield with one broken half"),
    "status/revealed_armor": _s("status", "Farsight",
        "a glowing eye projecting a bright beam onto a simple grey armor plate"),
    "status/silence": _s("status", "Silenced",
        "a grey hooded face with a glowing purple X seal over its mouth"),
    "status/slow_field": _s("status", "Slowed",
        "a blue snail-shell spiral on a frosty puddle with heavy purple sluggish rings"),
    "status/stun": _s("status", "Stunned",
        "a bright yellow star burst spinning above a dazed helmeted head"),
    "status/sunder": _s("status", "Sundered",
        "a split sundered steel breastplate with a bright orange strike crack"),
    "status/system_amplify": _s("status", "System Amplify",
        "a red-glowing cracked rune sigil with an upward red arrow and glitch sparks"),
    "status/system_breach": _s("status", "System Breach",
        "a cyan circuit shield split open by a glowing red breach bolt"),
    "status/system_lock": _s("status", "System Lock",
        "a heavy red iron padlock clamped over a glowing cyan circuit chip"),
    "status/taunt": _s("status", "Taunted",
        "a glowing red angry eye with sharp insulting red rings and a pointing gauntlet"),
    "status/tick_slow": _s("status", "Tick Slow",
        "a slow dull brass pendulum clock with a heavy grey weight dragging it"),
    "status/time_slow": _s("status", "Temporal Rift",
        "a melting violet hourglass with sand trickling slowly"),
    "status/time_stop": _s("status", "Time Stopped",
        "a frozen blue hourglass stopped in mid-fall with a pale icy glow"),
    "status/time_warp": _s("status", "Time Warped",
        "a warped distortion ring bending a small clock hand sideways"),
    "status/time_warp_slow": _s("status", "Time Warp",
        "a purple-blue distorted clock face with swirling slowed time ripples"),
    "status/void_curse": _s("status", "Void Curse",
        "a black-violet void eye with a dripping dark curse sigil"),
    "status/void_mark": _s("status", "Void Mark",
        "a black-violet brand rune searing a jagged dark star mark"),
    "status/void_snare": _s("status", "Void Snare",
        "glowing black-violet chains forming a snare ring around a small shadowy foot"),
    "status/vulnerability": _s("status", "Sensor Array",
        "a cracked glowing orange-red circular sensor lens with a jagged fault line"),
    "status/wall_block": _s("status", "Wall Blocked",
        "a solid grey stone wall barrier with a bright red X painted across it"),
    "status/weakness": _s("status", "Weakness Exploit",
        "a shattered pale grey glass star with a glowing violet crack in its centre"),
    "status/knockback_common": _s("status", "Knockback",
        "a heavy wave of bright blue-white force pushing a small figure back"),
    # -- events (1) ----------------------------------------------------------
    "events/xp_weekend": _s("events", "Double XP Weekend",
        "a golden hourglass overflowing with glowing rising blue-white sparkles"),
    # -- quests (12) ---------------------------------------------------------
    "quests/arena_trial": _s("quests", "Arena Trial",
        "a crossed training sword and a round wooden arena shield over a stone ring"),
    "quests/awakening": _s("quests", "The Awakening",
        "a golden eye opening inside a bright dawn sunburst"),
    "quests/deep_toll": _s("quests", "The Market Toll",
        "a stack of copper coins beside a brass market weight on a small scale"),
    "quests/gloamwood_ledger": _s("quests", "The Gloamwood Ledger",
        "a leather-bound ledger with iron corners and a quill pen resting on it"),
    "quests/herb": _s("quests", "Herb Gathering",
        "a bunch of fresh green marsh herbs with two small white flowers, tied with twine"),
    "quests/pearl_dive": _s("quests", "Pearl Dive",
        "a glowing blue-white pearl resting in an open spiral shell with a water drop"),
    "quests/sentinel_wake": _s("quests", "Sentinel's Wake",
        "a weathered stone sentinel mask with glowing teal eyes and carved runes"),
    "quests/tide_salvage": _s("quests", "Tide Salvage",
        "salvaged ship timber with barnacles and a coil of rope on it"),
    "quests/tideline": _s("quests", "Tideline",
        "a bundle of pale blue glass shards from the salt pans with kelp threads"),
    "quests/waypoint": _s("quests", "Waypoint",
        "a standing waypoint stone monolith with glowing teal runes"),
    "quests/wolf_hunt": _s("quests", "Thistle Tusk Hunt",
        "two curved ivory tusks crossed over a purple thistle flower"),
    "quests/wreck": _s("quests", "Salvage Run",
        "a broken ship's prow with a tattered sail rising from blue waves"),
    # -- quests added 2026-12-24 (4) -----------------------------------------
    "quests/cross_the_cistern": _s("quests", "Cross the Cistern",
        "a glowing turquoise cistern pool with three round stone stepping dishes and a bright swimming wake across them"),
    "quests/intro_core_npcs": _s("quests", "Meet the People Doing the Work",
        "a wooden notice board pinned with four small parchment portraits and a brass bell on its corner"),
    "quests/listen_to_the_deep": _s("quests", "Listen to the Deep",
        "a dark abyssal shelf edge with a glowing pale root rising from the deep and soft rings of light spreading outward"),
    "quests/watch_the_sky": _s("quests", "Watch the Sky",
        "an open leather almanac with a glowing golden sun-and-moon star chart rising from its pages"),
    # -- mounts added 2026-12-24 (8) -----------------------------------------
    "mounts/gm_skywarden": _s("mounts", "Skywarden",
        "a winding luminous wind-serpent steed made of swirling pale cyan and gold wind ribbons", 96),
    "mounts/moonwing_moth": _s("mounts", "Moonwing",
        "a vast pale cream moth mount with broad lunar-dusted wings bearing soft glowing moon markings", 96),
    "mounts/pearl_ray": _s("mounts", "Pearl Ray",
        "a wide pearl-white manta ray mount with shimmering opalescent wings gliding forward", 96),
    "mounts/reef_glider": _s("mounts", "Reef Glider",
        "a reddish-orange reef octopus mount in a jet-burst pose, siphon forward, tentacles trailing", 96),
    "mounts/skyreef_soarer": _s("mounts", "Skyreef Soarer",
        "a huge sky-blue manta ray mount with wings wide spread, pale belly and glowing teal wing tips", 96),
    "mounts/storm_lancer": _s("mounts", "Storm Lancer",
        "a swift storm-grey raptor bird mount with swept wings and small lightning arcs along its feathers", 96),
    "mounts/trench_wyrm": _s("mounts", "Trench Wyrm",
        "a long deep-sea serpentine wyrm mount with dark blue scales, ridge fins and pale glowing eyes", 96),
    "mounts/vesper_whale": _s("mounts", "Vesper",
        "a colossal dark indigo whale mount with pale constellation specks along its back and a calm gentle eye", 96),
    # -- portals added 2026-12-24 (1) ----------------------------------------
    "portals/sunken_vault": _s("portals", "Sunken Vault Stair",
        "a worn stone stair descending into a dark flooded vault doorway with teal water lapping the steps", 96),
    # -- vehicles (1) --------------------------------------------------------
    "vehicles/ferry": _s("vehicles", "Gullwing Ferry",
        "a shallow-draft wooden skiff with one wide white gullwing sail skimming blue water", 96),
    # -- skill records (259, added 2026-12-24 for the empty skill icon_paths) -
    # Akkan Attacker tree (13)
    "skills/akkan_attacker_sig": _s("skills", "Void Strike",
        "a black-violet void-tipped spear thrusting forward with a bright white impact star"),
    "skills/akkan_void_cleave": _s("skills", "Void Cleave",
        "a wide crescent slash of black-violet void energy carving the air"),
    "skills/akkan_void_harvest": _s("skills", "Void Harvest",
        "a curved dark scythe blade with glowing violet droplets drawn back into its wielder"),
    "skills/akkan_void_maelstrom": _s("skills", "Void Maelstrom",
        "a swirling black-violet vortex maelstrom with a dark blade at its eye"),
    "skills/akkan_void_onslaught": _s("skills", "Void Onslaught",
        "three crossed black-violet void blade streaks rushing forward with red fury sparks"),
    "skills/akkan_void_pierce": _s("skills", "Void Pierce",
        "a narrow glowing violet spear point punching through a cracked stone shield"),
    "skills/akkan_void_reap": _s("skills", "Void Reap",
        "a dark curved reaper scythe sweeping low with a violet trail"),
    "skills/akkan_void_rend": _s("skills", "Void Rend",
        "three jagged darkviolet claw slashes tearing a glowing wound"),
    "skills/akkan_void_rupture": _s("skills", "Void Rupture",
        "a black-violet void orb splitting open with glowing cracks and erupting light"),
    "skills/akkan_void_slash": _s("skills", "Void Slash",
        "a single glowing black-violet sword slash arc with a bright purple edge"),
    "skills/akkan_void_step": _s("skills", "Void Step",
        "a dark hooded foot stepping through a swirling black-violet portal flash"),
    "skills/human_attacker_sig": _s("skills", "Rune Blade",
        "a steel sword etched with glowing blue runes trailing bright rune sparks"),
    "skills/synthetic_attacker_sig": _s("skills", "System Blade",
        "a sleek metal energy blade projecting a cyan holographic edge from a bracer"),
    # Bender tree (39)
    "skills/akkan_gravity_well": _s("skills", "Gravity Well",
        "a dark purple singularity orb with small stones and light streaks pulled inward"),
    "skills/akkan_overclocker_sig": _s("skills", "Frequency Surge",
        "a glowing cyan tuning fork ringing with concentric violet energy pulses"),
    "skills/akkan_regen_mitigate": _s("skills", "Regen Mitigate",
        "a glowing green plus sign clamped in a dark spiked vise"),
    "skills/akkan_resistance_drain": _s("skills", "Resistance Drain",
        "a glowing blue-violet rune shield leaking bright droplets into a dark funnel"),
    "skills/akkan_revive_ally": _s("skills", "Revive Ally",
        "a pale hand reaching down from a violet void portal toward a fallen ally with golden light"),
    "skills/akkan_seer_foresight": _s("skills", "Foresight",
        "a glowing violet third eye inside a starry crescent with tiny future sparks"),
    "skills/akkan_seer_mind_spike": _s("skills", "Mind Spike",
        "a sharp glowing violet energy spike driving into a pale blue mind rune"),
    "skills/akkan_seer_phase_shift": _s("skills", "Phase Shift",
        "a cloaked figure half-dissolved into flickering blue-violet afterimages"),
    "skills/akkan_seer_void_ward": _s("skills", "Void Ward",
        "an oval black-violet shield shell with a glowing pale star at its centre"),
    "skills/akkan_spatial_push": _s("skills", "Spatial Push",
        "a bright blue-white shockwave ring pushing small stones and arrows outward"),
    "skills/akkan_temporalist_sig": _s("skills", "Temporal Rift",
        "a jagged glowing blue-violet vertical rift in space with clock hands bending around it"),
    "skills/akkan_void_aura": _s("skills", "Void Aura",
        "a dark violet aura ring halo with small stars flickering around a shadowy figure"),
    "skills/akkan_void_bolt": _s("skills", "Void Bolt",
        "a black-violet ball of void energy trailing bright purple lightning"),
    "skills/human_haste_ally": _s("skills", "Haste Ally",
        "a glowing green winged boot with fast motion streaks"),
    "skills/human_mana_shield": _s("skills", "Mana Shield",
        "an arcane blue energy shield with a glowing mana crystal core"),
    "skills/human_mana_surge": _s("skills", "Mana Surge",
        "a swirling fountain of bright blue mana energy rising in a spiral"),
    "skills/human_overclocker_sig": _s("skills", "Haste Cascade",
        "three stacked glowing green chevron arrows pointing upward with motion streaks"),
    "skills/human_revive_ally": _s("skills", "Revive Ally",
        "a warm golden clockwork hand lifting a fallen ally in a swirl of blue-white light"),
    "skills/human_seer_sig": _s("skills", "Farsight",
        "a glowing golden eye with a long bright beam scanning distant tiny enemies"),
    "skills/human_slow_field": _s("skills", "Slow Field",
        "a glowing blue snail-shell spiral on a frosty puddle with heavy purple sluggish rings"),
    "skills/human_temporal_aura": _s("skills", "Temporal Aura",
        "a ring of two clock hands, one glowing green and one violet, circling a figure"),
    "skills/human_temporalist_accelerate": _s("skills", "Time Slip",
        "a hooded runner blinking through a bright blue time-fold arc"),
    "skills/human_temporalist_stasis": _s("skills", "Stasis",
        "a pale blue figure frozen inside a clear glowing crystal block"),
    "skills/human_time_anchor": _s("skills", "Time Anchor",
        "a golden compass-like clock hand pinned to a glowing anchor weight"),
    "skills/human_time_stop": _s("skills", "Time Stop",
        "a frozen blue hourglass stopped in mid-fall with a pale icy glow"),
    "skills/human_time_warp": _s("skills", "Time Warp",
        "a warped distortion ring bending a small clock hand sideways"),
    "skills/synthetic_clock_surge": _s("skills", "Clock Surge",
        "a spinning brass clockwork gear crackling with bright orange-blue lightning"),
    "skills/synthetic_full_stall": _s("skills", "Full Stall",
        "a stuck brass gear jammed by a heavy red iron lock with frozen motion lines"),
    "skills/synthetic_overclock_ally": _s("skills", "Overclock Ally",
        "a brass clockwork gear spinning fast with bright orange speed streaks"),
    "skills/synthetic_overclocker_haste_field": _s("skills", "Haste Field",
        "a glowing green circular speed field with tiny winged boots rising from it"),
    "skills/synthetic_overclocker_rewind": _s("skills", "Rewind",
        "a glowing green clock hand spinning backwards with a small blue back-arrow"),
    "skills/synthetic_overclocker_time_dilation": _s("skills", "Time Dilation",
        "a glowing violet clock face stretched into an oval with slow concentric ripples"),
    "skills/synthetic_redirect": _s("skills", "Redirect",
        "a curved red arrow bouncing off a small mirror away from a tiny armored figure"),
    "skills/synthetic_revive_ally": _s("skills", "Revive Ally",
        "a glowing cyan power core rebooting a fallen ally with bright white light rays"),
    "skills/synthetic_seer_sig": _s("skills", "Sensor Array",
        "a glowing cyan radar dish with concentric scan rings and three red target dots"),
    "skills/synthetic_sync_aura": _s("skills", "Sync Aura",
        "a glowing teal ring of linked icons, a green upward arrow and a violet downward arrow"),
    "skills/synthetic_temporalist_sig": _s("skills", "Clock Desync",
        "two broken clock hands pointing away from each other with frayed blue glitch lines"),
    "skills/synthetic_tick_slow": _s("skills", "Tick Slow",
        "a slow dull brass pendulum clock with a heavy grey weight dragging it"),
    "skills/synthetic_warp_point": _s("skills", "Warp Point",
        "a glowing blue-white portal ring folded around a small walking figure"),
    # General tree (10)
    "skills/general_amplify": _s("skills", "Amplify",
        "a glowing golden plus sign rising inside a bright radiant ring of light"),
    "skills/general_bind": _s("skills", "Bind",
        "a glowing pale-gold chain coil pinning a shadowy foot to the ground"),
    "skills/general_purge": _s("skills", "Purge",
        "a bright white-gold cleansing flame burning away dark purple smoke"),
    "skills/general_rally": _s("skills", "Rally",
        "a raised golden war banner with a glowing star and rising golden sparks"),
    "skills/general_recover": _s("skills", "Recover",
        "two open cupped hands holding a warm glowing green-white light"),
    "skills/general_regen": _s("skills", "Regen",
        "a glowing green leaf-wrapped heart with a bright green healing pulse"),
    "skills/general_shield": _s("skills", "Shield",
        "a sturdy steel-rimmed round shield with a glowing golden centre boss"),
    "skills/general_slow": _s("skills", "Slow",
        "a heavy iron ball and chain wrapped around a tiny boot in a blue-violet glow"),
    "skills/general_sprint": _s("skills", "Sprint",
        "a winged green leather boot bursting forward with bright speed lines"),
    "skills/general_stun": _s("skills", "Stun",
        "a bright yellow star burst spinning above a dazed helmeted head"),
    # Healer tree (39)
    "skills/akkan_ancestral_guardian": _s("skills", "Ancestral Guardian",
        "a translucent teal ancestral spirit guardian with open arms shielding a small figure"),
    "skills/akkan_chain_heal": _s("skills", "Chain Heal",
        "a bright green healing wave arcing from one glowing hand to two more hands"),
    "skills/akkan_cleric_sig": _s("skills", "Divine Judgment",
        "a blazing golden sword of light descending from a cloud with a halo ring"),
    "skills/akkan_conduit_sig": _s("skills", "Soul Conduit",
        "a glowing cyan chalice pouring green healing light while red motes drain in"),
    "skills/akkan_earthshield_totem": _s("skills", "Earthshield Totem",
        "a carved mossy stone totem with a floating stone shield orbiting its top"),
    "skills/akkan_healing_totem": _s("skills", "Healing Totem",
        "a painted wooden totem pole with a glowing green cross and soft rising sparkles"),
    "skills/akkan_hex": _s("skills", "Hex",
        "a stitched violet witch-doll with a glowing green needle and dark aura"),
    "skills/akkan_shaman_ancestral_blessing": _s("skills", "Ancestral Blessing",
        "a glowing teal spirit hand resting over a kneeling figure with green light"),
    "skills/akkan_shaman_curse_of_earth": _s("skills", "Curse of Earth",
        "a heavy cracked mud ball with thorny vines wrapping a glowing dark rune"),
    "skills/akkan_shaman_lightning_shock": _s("skills", "Lightning Shock",
        "a bright blue-white lightning bolt striking a small dazed skull"),
    "skills/akkan_shaman_spirit_link": _s("skills", "Spirit Link",
        "a glowing teal spirit wolf linked by a bright cord to a standing figure"),
    "skills/akkan_spirit_bolt": _s("skills", "Spirit Bolt",
        "a glowing teal-white spirit orb with a wolf-like trail flying forward"),
    "skills/akkan_storm_aura": _s("skills", "Storm Aura",
        "a small swirling storm cloud with bright blue lightning bolts circling a warrior"),
    "skills/human_blinding_light": _s("skills", "Blinding Light",
        "a brilliant white-gold burst of light flaring from a glowing sun medallion"),
    "skills/human_cleric_blessing_of_might": _s("skills", "Blessing of Might",
        "a glowing golden fist raised inside a bright blessing halo"),
    "skills/human_cleric_holy_nova": _s("skills", "Holy Nova",
        "a radiant ring of golden-white holy light expanding outward with small ray sparks"),
    "skills/human_cleric_renew": _s("skills", "Renew",
        "a glowing green healing cross wrapped in soft golden prayer beads"),
    "skills/human_cleric_smite_heretic": _s("skills", "Smite Heretic",
        "a golden hammer of light striking down a cracked dark heretic rune"),
    "skills/human_conduit_sig": _s("skills", "Bio Feedback",
        "a glowing green heart wrapped in cyan circuit lines with tiny energy loops"),
    "skills/human_divine_shield": _s("skills", "Divine Shield",
        "a golden halo-rimmed shield of light with a white star glowing in its centre"),
    "skills/human_holy_light": _s("skills", "Holy Light",
        "a warm beam of golden-white light pouring from an open palm onto a wounded ally"),
    "skills/human_prayer_of_mending": _s("skills", "Prayer of Mending",
        "a string of golden prayer beads with a glowing green healing light between them"),
    "skills/human_resurrection": _s("skills", "Resurrection",
        "a radiant golden-winged figure rising from a bright ring of light"),
    "skills/human_sanctuary_aura": _s("skills", "Sanctuary Aura",
        "a warm golden-green aura ring with soft floating heal sparkles"),
    "skills/human_shaman_sig": _s("skills", "Soul Link",
        "two glowing golden rings linked by a chain of soft green healing light"),
    "skills/human_smite": _s("skills", "Smite",
        "a bright golden lightning hammer striking down with a radiant flash"),
    "skills/synthetic_barrier_field": _s("skills", "Barrier Field",
        "a translucent golden dome barrier shimmering around a glowing core"),
    "skills/synthetic_cleric_sig": _s("skills", "Medical Protocol",
        "a glowing white-gold medical cross with a small hovering syringe and green light"),
    "skills/synthetic_conduit_nano_repair": _s("skills", "Nano Repair",
        "a swirling cloud of tiny glowing cyan repair bots around a green plus sign"),
    "skills/synthetic_conduit_power_surge": _s("skills", "Power Surge",
        "a glowing blue battery cell bursting upward with bright golden energy arcs"),
    "skills/synthetic_conduit_restore": _s("skills", "Restore",
        "a glowing cyan energy orb pouring a bright green stream of healing light"),
    "skills/synthetic_conduit_system_purge": _s("skills", "System Purge",
        "a glowing cyan circle of cleansing flame wiping away dark purple glitch blocks"),
    "skills/synthetic_drain_pulse": _s("skills", "Drain Pulse",
        "a glowing red-green pulse ring pulling bright motes from a dark orb into a hand"),
    "skills/synthetic_energy_transfer": _s("skills", "Energy Transfer",
        "two glowing blue energy orbs linked by a bright arc of flowing power"),
    "skills/synthetic_overcharge_ally": _s("skills", "Overcharge Ally",
        "a glowing orange-yellow lightning-charged gauntlet with crackling sparks"),
    "skills/synthetic_redistribute": _s("skills", "Redistribute",
        "four small glowing green-and-blue orbs evenly balanced over a bright ring"),
    "skills/synthetic_shaman_sig": _s("skills", "Redundancy Link",
        "a glowing teal chain of three small hearts linked in a circle of healing light"),
    "skills/synthetic_shield_all": _s("skills", "Shield All",
        "a row of three glowing blue-cyan energy shields side by side"),
    "skills/synthetic_system_crash": _s("skills", "System Crash",
        "a cracked glowing red computer chip exploding into bright broken shards"),
    # Human Warrior tree (13)
    "skills/akkan_warrior_sig": _s("skills", "Arcane Strike",
        "a steel sword slashing with bright violet-blue arcane energy trailing"),
    "skills/human_battle_cry": _s("skills", "Battle Cry",
        "a roaring warrior head with vivid red shock rings bursting from the shout"),
    "skills/human_charge": _s("skills", "Charge",
        "an armoured shoulder rushing forward with bright red speed lines"),
    "skills/human_defensive_stance": _s("skills", "Defensive Stance",
        "an iron-buckled shield braced behind crossed forearms in a guarded stance"),
    "skills/human_rend": _s("skills", "Rend",
        "three jagged red claw slashes tearing through cracked grey armor"),
    "skills/human_shatter": _s("skills", "Shatter",
        "a bright arcane hammer smashing a cracked glowing crystal into flying shards"),
    "skills/human_shield_bash": _s("skills", "Shield Bash",
        "a heavy round wooden shield slamming forward with a bright white impact star"),
    "skills/human_strike": _s("skills", "Strike",
        "a plain steel sword swinging in a clean silver arc with a bright edge glint"),
    "skills/human_warrior_execute": _s("skills", "Execute",
        "a heavy iron axe blade falling on a broken pale skull with a red flash"),
    "skills/human_warrior_hamstring": _s("skills", "Hamstring",
        "a curved scimitar cutting low at the back of a leg with a red streak"),
    "skills/human_warrior_sig": _s("skills", "Warrior's Fury",
        "a glowing red-orange greatsword blazing with fiery fury runes"),
    "skills/human_warrior_whirlwind": _s("skills", "Whirlwind",
        "a spinning warrior blade forming a wide silver-red circular arc"),
    "skills/synthetic_warrior_sig": _s("skills", "Mechanical Strike",
        "a heavy steel piston gauntlet punching forward with bright orange sparks"),
    # Mage tree (39)
    "skills/akkan_exploding_rune": _s("skills", "Exploding Rune",
        "a glowing red-orange rune stone cracking open with a burst of flame and sparks"),
    "skills/akkan_rune_chain": _s("skills", "Rune Chain",
        "three glowing violet rune stones linked by a jagged arc of bright lightning"),
    "skills/akkan_rune_human_sig": _s("skills", "Ancestral Runes",
        "a carved stone rune tablet wreathed in teal ancestral ghost-fire"),
    "skills/akkan_rune_sig": _s("skills", "Rune Mastery",
        "a floating glowing cyan rune circle with a dark purple gem in its centre"),
    "skills/akkan_rune_sigil": _s("skills", "Rune Sigil",
        "a bright violet glowing rune sigil circle on the ground about to burst"),
    "skills/akkan_rune_strike": _s("skills", "Rune Strike",
        "a glowing orange rune burning on the ground beneath a descending boot"),
    "skills/akkan_rune_synthetic_sig": _s("skills", "System Rune",
        "a glowing cyan circuit-board rune glyph sparking with white energy"),
    "skills/akkan_rune_transfer": _s("skills", "Rune Transfer",
        "a glowing cyan rune stone pouring bright blue energy into a small blue gem"),
    "skills/akkan_rune_tremor": _s("skills", "Rune Tremor",
        "cracked ground with a glowing violet rune lattice and rising shock lines"),
    "skills/akkan_rune_void_bolt": _s("skills", "Void Bolt",
        "a black-violet ball of void energy trailing bright purple lightning"),
    "skills/akkan_rune_ward": _s("skills", "Rune Ward",
        "a glowing cyan rune circle etched on an oval ward stone with sparks deflecting away"),
    "skills/akkan_sorcerer_human_sig": _s("skills", "Void Arcane",
        "a swirling black-violet magic orb with an arcane blue comet tail"),
    "skills/akkan_sorcerer_synthetic_sig": _s("skills", "Void Cascade",
        "a chain of three black-violet void bursts tumbling outward in a cascade"),
    "skills/akkan_void_flay": _s("skills", "Void Flay",
        "a thin dark-violet whipping void tendril peeling a glowing wound"),
    "skills/akkan_void_shield": _s("skills", "Void Shield",
        "an oval black-violet shield shell with a glowing pale star at its centre"),
    "skills/human_arcane_aura": _s("skills", "Arcane Aura",
        "a glowing violet-blue magic circle with small rune sparks orbiting a crystal"),
    "skills/human_arcane_barrier": _s("skills", "Arcane Barrier",
        "a translucent violet-blue hexagonal magic barrier wall"),
    "skills/human_arcane_bolt": _s("skills", "Arcane Bolt",
        "a bright blue-violet comet-like bolt of arcane energy"),
    "skills/human_arcane_explosion": _s("skills", "Arcane Explosion",
        "a bright violet-blue arcane blast bursting outward in a ring of sparks"),
    "skills/human_arcane_slow": _s("skills", "Arcane Slow",
        "a glowing violet arcane rune with a heavy blue snail-shell spiral slowing it down"),
    "skills/human_enchant_weapon": _s("skills", "Enchant Weapon",
        "a steel sword blade wrapped in glowing violet-cyan rune light"),
    "skills/human_sorcerer_arcane_missiles": _s("skills", "Arcane Missiles",
        "three small glowing violet-blue arcane darts streaking forward"),
    "skills/human_sorcerer_fireball": _s("skills", "Fireball",
        "a roiling orange-red fireball with a bright glowing core and trailing flame"),
    "skills/human_sorcerer_frost_nova": _s("skills", "Frost Nova",
        "a ring of bright icy-blue frost spikes bursting outward from a snowflake"),
    "skills/human_sorcerer_human_sig": _s("skills", "Arcane Surge",
        "a bright blue-violet arcane pillar erupting upward with glowing runes"),
    "skills/human_sorcerer_mage_ward": _s("skills", "Mage Ward",
        "a lattice of glowing blue mana threads woven into a small oval shield"),
    "skills/human_sorcerer_synthetic_sig": _s("skills", "System Breach",
        "a cyan circuit shield split open by a glowing red breach bolt"),
    "skills/synthetic_psion_amplify_self": _s("skills", "Amplify Self",
        "a glowing violet crystal prism splitting one light beam into three brighter ones"),
    "skills/synthetic_psion_mind_flay": _s("skills", "Mind Flay",
        "a jagged violet psychic whip pulling glowing blue thoughts from a head rune"),
    "skills/synthetic_psion_neural_lock": _s("skills", "Neural Lock",
        "a glowing blue brain-shaped rune wrapped in violet chain links"),
    "skills/synthetic_psion_psychic_scream": _s("skills", "Psychic Scream",
        "a screaming pale face bursting with violet concentric sound rings"),
    "skills/synthetic_psion_synthetic_sig": _s("skills", "System Corruption",
        "a black-violet glitching skull made of corrupted code blocks"),
    "skills/synthetic_psionic_shield": _s("skills", "Psionic Shield",
        "a glowing violet-blue mental shield shaped like a calm eye"),
    "skills/synthetic_sorcerer_human_sig": _s("skills", "Adaptive Corruption",
        "a jagged violet-black crack breaking through a glowing blue armor rune"),
    "skills/synthetic_system_amplify": _s("skills", "System Amplify",
        "a red-glowing cracked rune sigil with an upward red arrow and glitch sparks"),
    "skills/synthetic_system_bolt": _s("skills", "System Bolt",
        "a flickering red-cyan glitch bolt streaking like a corrupted arrow"),
    "skills/synthetic_system_nuke": _s("skills", "System Nuke",
        "a glowing red-orange digital bomb core with a bright ring of expanding code"),
    "skills/synthetic_system_override": _s("skills", "System Override",
        "a glowing red hand key pressing down on a cyan circuit seal"),
    "skills/synthetic_system_spam": _s("skills", "System Spam",
        "a swarm of tiny glowing cyan-red envelopes flooding a small computer chip"),
    # Melee tree (13)
    "skills/akkan_exploiter_sig": _s("skills", "Vital Point Strike",
        "a glowing violet dagger point striking a bright red target point on a ribcage rune"),
    "skills/human_exploiter_sig": _s("skills", "Weakness Exploit",
        "a glowing violet targeting reticle cracking a grey armor plate at its weak seam"),
    "skills/synthetic_energy_strike_exploiter": _s("skills", "Energy Strike",
        "a sleek gauntlet blade sparking with bright cyan energy mid-swing"),
    "skills/synthetic_exploiter_bleed_code": _s("skills", "Bleed Code",
        "a dark red digitized wound dripping glowing red code droplets"),
    "skills/synthetic_exploiter_emp_burst": _s("skills", "EMP Burst",
        "a bright blue-white electromagnetic ring bursting from a small metal core"),
    "skills/synthetic_exploiter_sig": _s("skills", "System Breach",
        "a cyan circuit shield split open by a glowing red breach bolt"),
    "skills/synthetic_exploiter_zero_day": _s("skills", "Zero Day",
        "a glowing white key-shaped blade opening a crack in a dark code lock"),
    "skills/synthetic_hack_pulse_exploiter": _s("skills", "Hack Pulse",
        "a glowing green-blue wave pulse scrambling three small red targeting eyes"),
    "skills/synthetic_nanite_swarm_exploiter": _s("skills", "Nanite Swarm",
        "a swirling cloud of tiny glowing cyan repair bots around a green plus sign"),
    "skills/synthetic_overclock_exploiter": _s("skills", "Overclock",
        "a glowing orange redlined gauge needle with sharp white speed streaks"),
    "skills/synthetic_packet_flood": _s("skills", "Packet Flood",
        "a swarm of tiny glowing cyan-red envelopes flooding a small computer chip"),
    "skills/synthetic_plasma_cutter_exploiter": _s("skills", "Plasma Cutter",
        "a wrist-mounted blade projecting a searing hot white-cyan plasma edge"),
    "skills/synthetic_system_crash_exploiter": _s("skills", "System Crash",
        "a cracked glowing red computer chip exploding into bright broken shards"),
    # Monster tree (15)
    "skills/monster_bite": _s("skills", "Bite",
        "a snarling beast jaw with sharp white fangs and a red bite flash"),
    "skills/monster_cleave": _s("skills", "Cleave",
        "a heavy crude cleaver blade sweeping a wide red arc"),
    "skills/monster_gloam_dust": _s("skills", "Gloam Dust",
        "a drifting scarf of glowing violet-blue pollen dust swept from a small moth wing"),
    "skills/monster_grip": _s("skills", "Grip",
        "a cold grey-green clawed hand clenching around a struggling glowing rune"),
    "skills/monster_howl": _s("skills", "Howl",
        "a wolfish open maw howling with pale blue sound rings"),
    "skills/monster_leap_strike": _s("skills", "Leap Strike",
        "a long-legged grasshopper silhouette springing through a bright green arc"),
    "skills/monster_ooze": _s("skills", "Corrosive Ooze",
        "a dripping glob of glowing green acid slime eating a small metal plate"),
    "skills/monster_rend": _s("skills", "Rend",
        "three ragged red claw slashes tearing through a dark hide piece"),
    "skills/monster_slam": _s("skills", "Slam",
        "two heavy grey fists smashing the ground with cracked earth and a shock ring"),
    "skills/monster_sow_bristle": _s("skills", "Bristle and Gore",
        "a bristling dark boar hide with sharp thistle spikes and two curved ivory tusks"),
    "skills/monster_spit": _s("skills", "Spit",
        "a bright green glob of venom spit flying with a wet trail"),
    "skills/monster_spore_burst": _s("skills", "Spore Burst",
        "a puff of glowing violet fungal spores bursting from a cracked mushroom cap"),
    "skills/monster_tusk_charge": _s("skills", "Tusk Charge",
        "a pair of curved ivory tusks charging forward with red speed lines"),
    "skills/monster_void_bolt": _s("skills", "Void Bolt",
        "a black-violet ball of void energy trailing bright purple lightning"),
    "skills/monster_wail": _s("skills", "Wail",
        "a pale ghostly open mouth wailing with heavy violet sound waves"),
    # Ranger tree (39)
    "skills/akkan_aimed_shot": _s("skills", "Aimed Shot",
        "a drawn bow with a glowing green-tipped arrow aimed dead straight"),
    "skills/akkan_ambush": _s("skills", "Ambush",
        "a hooded ranger dagger striking from dark violet shadow behind a guard silhouette"),
    "skills/akkan_marksman_sig": _s("skills", "Void Snare",
        "glowing black-violet chains forming a snare ring around a small shadowy foot"),
    "skills/akkan_pounce": _s("skills", "Pounce",
        "a leaping shadowy panther-like hunter pouncing with bright violet claws"),
    "skills/akkan_sorcerer_sig": _s("skills", "Arcane Surge",
        "a bright blue-violet arcane pillar erupting upward with glowing runes"),
    "skills/akkan_stalker_marked_prey": _s("skills", "Marked Prey",
        "a glowing violet arrow pinned into a bright red target brand on dark hide"),
    "skills/akkan_stalker_shadowstep": _s("skills", "Shadowstep",
        "a hooded ranger stepping out of a black-violet shadow portal mid-stride"),
    "skills/akkan_stalker_sig": _s("skills", "Void Mark",
        "a black-violet brand rune searing a jagged dark star mark"),
    "skills/akkan_stalker_venom_trap": _s("skills", "Venom Trap",
        "a concealed steel jaw trap dripping bright green venom"),
    "skills/akkan_stalker_void_arrow": _s("skills", "Void Arrow",
        "a dark arrow with a glowing violet head trailing black smoke"),
    "skills/akkan_stealth_deep": _s("skills", "Deep Stealth",
        "a shadowy hooded rogue figure dissolving into dark blue-purple deep shadow"),
    "skills/akkan_stealth_light": _s("skills", "Light Stealth",
        "a hooded rogue silhouette half-hidden behind pale grey smoke"),
    "skills/akkan_stealth_vanish": _s("skills", "Vanish",
        "a hooded rogue silhouette vanishing into a burst of pale cyan smoke rings"),
    "skills/akkan_tracker_sig": _s("skills", "Void Snare",
        "a glowing violet snare loop of void energy tightening around a boot"),
    "skills/akkan_trap_roots": _s("skills", "Trap: Roots",
        "twisting brown roots bursting from the ground around a small jaw trap"),
    "skills/human_aimed_shot": _s("skills", "Aimed Shot",
        "a drawn longbow with a glowing green-tipped arrow aimed dead straight"),
    "skills/human_ambush": _s("skills", "Ambush",
        "a hooded ranger dagger striking from shadow behind a guard silhouette"),
    "skills/human_eagle_eye": _s("skills", "Eagle Eye",
        "a sharp golden eagle eye with a bright crosshair glint"),
    "skills/human_marksman_concussive_shot": _s("skills", "Concussive Shot",
        "a heavy glowing orange arrowhead bursting with a blue-white impact ring"),
    "skills/human_marksman_hunters_mark": _s("skills", "Hunter's Mark",
        "a glowing red-brown paw-print brand ringed by a small hunter sigil"),
    "skills/human_marksman_piercing_shot": _s("skills", "Piercing Shot",
        "a bright steel arrowhead punching clean through a cracked grey armor plate"),
    "skills/human_marksman_rapid_fire": _s("skills", "Rapid Fire",
        "three glowing green arrows streaking in quick parallel lines"),
    "skills/human_marksman_sig": _s("skills", "Predator Strike",
        "a glowing red-eyed hawk diving with sharp golden talons"),
    "skills/human_multi_shot": _s("skills", "Multi-Shot",
        "three arrows fanning out from one glowing bowstring"),
    "skills/human_stealth_light": _s("skills", "Light Stealth",
        "a hooded rogue silhouette half-hidden behind pale grey smoke"),
    "skills/human_tracker_sig": _s("skills", "Adaptive Trap",
        "a steel trap with three glowing colored pressure plates and a red spark"),
    "skills/human_trap_roots": _s("skills", "Trap: Roots",
        "twisting brown roots bursting from the ground around a small jaw trap"),
    "skills/synthetic_aimed_shot": _s("skills", "Aimed Shot",
        "a sleek cyan laser sight line aimed on a glowing red crosshair"),
    "skills/synthetic_backdoor": _s("skills", "Backdoor",
        "a glowing violet key passing through a hidden crack in a cyan circuit wall"),
    "skills/synthetic_marksman_sig": _s("skills", "System Lock",
        "a heavy red iron padlock clamped over a glowing cyan circuit chip"),
    "skills/synthetic_multi_shot": _s("skills", "Multi-Shot",
        "three cyan energy bolts fanning out from one glowing emitter"),
    "skills/synthetic_ping_scan": _s("skills", "Ping Scan",
        "a glowing cyan sonar ping ring revealing three small red enemy dots"),
    "skills/synthetic_stealth_deep": _s("skills", "Deep Stealth",
        "a sleek dark-blue cloaked figure dissolving into deep blue-purple shadow"),
    "skills/synthetic_stealth_light": _s("skills", "Light Stealth",
        "a sleek hooded figure half-hidden behind pale grey smoke"),
    "skills/synthetic_stealth_vanish": _s("skills", "Vanish",
        "a sleek hooded figure vanishing into a burst of pale cyan smoke rings"),
    "skills/synthetic_tracker_ghost_protocol": _s("skills", "Ghost Protocol",
        "a glowing pale-blue ghost silhouette of a sniper fading into dots"),
    "skills/synthetic_tracker_incendiary_round": _s("skills", "Incendiary Round",
        "a glowing orange-red bullet trailing a curling flame tail"),
    "skills/synthetic_tracker_mark_target": _s("skills", "Mark Target",
        "a glowing red targeting reticle stamped over a small dark silhouette"),
    "skills/synthetic_tracker_snare_round": _s("skills", "Snare Round",
        "a glowing blue-white bullet trailing a looped glowing snare wire"),
    # Tank tree (39)
    "skills/akkan_battle_cry": _s("skills", "Battle Cry",
        "a roaring warrior head with vivid red shock rings bursting from the shout"),
    "skills/akkan_bulwark_ironhide": _s("skills", "Ironhide",
        "a thick plated iron hide shield with rivets and a dull metallic sheen"),
    "skills/akkan_bulwark_retribution": _s("skills", "Retribution",
        "a spiked iron shield with a bright red-orange counter-strike spark"),
    "skills/akkan_bulwark_shield_slam": _s("skills", "Shield Slam",
        "a heavy round shield slamming forward with a bright white impact star"),
    "skills/akkan_bulwark_shockwave": _s("skills", "Shockwave",
        "a glowing violet-orange shockwave ring cracking the ground outward"),
    "skills/akkan_bulwark_strike": _s("skills", "Bulwark Strike",
        "a heavy earthen mace slamming the ground with a bright orange shock ring"),
    "skills/akkan_earthwall": _s("skills", "Earthwall",
        "a rising wall of grey stone blocks with glowing green moss in its cracks"),
    "skills/akkan_guardian_sig": _s("skills", "Last Bastion",
        "a cracked iron shield planted on the ground with bright golden light burning from its cracks"),
    "skills/akkan_immortal_form": _s("skills", "Immortal Form",
        "a glowing golden armoured titan figure standing like a statue with radiant light"),
    "skills/akkan_pummel": _s("skills", "Pummel",
        "two heavy iron gauntlets striking downward in a quick blur of impact stars"),
    "skills/akkan_reflect": _s("skills", "Reflect",
        "a mirror-like curved golden barrier bouncing a red sword strike back"),
    "skills/akkan_taunt": _s("skills", "Taunt",
        "a glowing red angry eye with sharp insulting red rings and a pointing gauntlet"),
    "skills/akkan_warden_sig": _s("skills", "Fortress Protocol",
        "a small stone fortress tower behind a glowing blue hexagonal shield wall"),
    "skills/human_bulwark_sig": _s("skills", "Bulwark Surge",
        "a heavy shield glowing with warm golden light and rising surge lines"),
    "skills/human_charge_guardian": _s("skills", "Shield Charge",
        "an armoured shoulder with a round shield rushing forward with bright speed lines"),
    "skills/human_guardian_bulwark_stance": _s("skills", "Bulwark Stance",
        "a sturdy tower shield planted firmly on the ground with a glowing golden edge"),
    "skills/human_guardian_ground_slam": _s("skills", "Ground Slam",
        "two armoured fists smashing the ground with cracked earth and a bright orange ring"),
    "skills/human_guardian_guardian_aura": _s("skills", "Guardian Aura",
        "a warm golden aura dome ringing three small glowing shield icons"),
    "skills/human_guardian_shield_charge": _s("skills", "Shield Ram",
        "a heavy metal shield thrusting forward into a small cowering enemy"),
    "skills/human_intervene": _s("skills", "Intervene",
        "a gauntleted arm reaching out to shield a smaller armoured ally with golden light"),
    "skills/human_last_stand": _s("skills", "Last Stand",
        "a lone tattered warrior standing firm on a cracked rock with golden light around"),
    "skills/human_shield_bash_guardian": _s("skills", "Shield Bash",
        "a steel-rimmed round shield smashing into a dazed horned helmet"),
    "skills/human_shield_toss": _s("skills", "Shield Toss",
        "a spinning round shield flying through the air with a curved silver trail"),
    "skills/human_shield_wall": _s("skills", "Shield Wall",
        "a tall solid wall of interlocking glowing golden-cyan shields"),
    "skills/human_taunt": _s("skills", "Taunt",
        "a glowing red angry eye with sharp insulting red rings and a pointing gauntlet"),
    "skills/human_warden_sig": _s("skills", "Shield Wall",
        "three armoured allies standing behind a glowing wall of golden shields"),
    "skills/synthetic_bulwark_sig": _s("skills", "Bulwark Override",
        "a heavy glowing cyan hexagonal shield matrix with a golden lock rune"),
    "skills/synthetic_damage_shunt": _s("skills", "Damage Shunt",
        "a glowing blue cube core with three orange damage arrows deflected into a hexagonal lattice"),
    "skills/synthetic_deaggro_pulse": _s("skills", "Deaggro Pulse",
        "a soft blue-white pulse ring pushing three red targeting eyes away"),
    "skills/synthetic_emergency_override": _s("skills", "Emergency Override",
        "a glowing red-orange warning beacon light with a sturdy iron shield over it"),
    "skills/synthetic_fortify": _s("skills", "Fortify",
        "a heavy iron shield reinforced with rivets and a golden brace plate"),
    "skills/synthetic_guardian_sig": _s("skills", "Shield Redundancy",
        "three overlapping translucent blue and gold shield plates stacked together"),
    "skills/synthetic_system_lockdown": _s("skills", "System Lockdown",
        "a glowing red-orange containment ring clamping a cyan circuit core"),
    "skills/synthetic_system_shield": _s("skills", "System Shield",
        "a glowing cyan holographic shield with a circuit-board pattern"),
    "skills/synthetic_threat_matrix": _s("skills", "Threat Matrix",
        "a glowing red-orange grid of targeting reticles and an alert eye at its centre"),
    "skills/synthetic_warden_aegis": _s("skills", "Aegis",
        "a large layered blue-and-gold shield with a glowing white star at its centre"),
    "skills/synthetic_warden_lockdown_field": _s("skills", "Lockdown Field",
        "a glowing orange-cyan containment circle pinning three small shadowy figures"),
    "skills/synthetic_warden_repulsor": _s("skills", "Repulsor",
        "a bright blue-white blast ring pushing three small enemies outward"),
    "skills/synthetic_warden_taunt": _s("skills", "Warden Taunt",
        "a glowing red priority-interrupt beacon with a bold red arrow pointing inward"),
    # -- titles (28, added 2026-12-28 for the empty TitleData.icon_path) -----
    "titles/beastfriend": _s("titles", "Beast Friend",
        "a braided leather bridle with three small silver beast-head charms hanging from it"),
    "titles/bloodthirsty": _s("titles", "Bloodthirsty",
        "a snarling iron wolf-skull pendant hanging from a torn crimson ribbon with one red blood drop"),
    "titles/bloomwarden": _s("titles", "Bloomwarden",
        "a warden's iron lantern holding a caged violet bloom flower behind black bars"),
    "titles/collector": _s("titles", "Collector",
        "a bulging tied leather pouch with a brass key and three cut gems spilling out"),
    "titles/deepseabaron": _s("titles", "Deep Sea Baron",
        "a tall brass crown set with dark pearls and a strip of green kelp"),
    "titles/explorer": _s("titles", "Explorer",
        "worn brown leather boots with a rolled map and a small brass spyglass tucked beside them"),
    "titles/first_blood": _s("titles", "Bloodletter",
        "a short iron knife with a single bright red blood drop on its blade tip"),
    "titles/guild_founder": _s("titles", "Guild Founder",
        "a tall heraldic guild banner on a wooden pole topped with a gold finial"),
    "titles/hordebreaker": _s("titles", "Hordebreaker",
        "a heavy iron mace smashing through a cracked violet monster skull"),
    "titles/juggernaut": _s("titles", "Juggernaut",
        "a massive riveted iron tower shield with two crossed iron bands and big rivets"),
    "titles/last_light": _s("titles", "The Last Light",
        "a stone lighthouse lantern tower with a bright golden flame burning at the top"),
    "titles/longwatch": _s("titles", "The Long Watch",
        "a brass telescope on a small wooden tripod beside a burning candle lantern"),
    "titles/mvp": _s("titles", "MVP",
        "a golden champion's trophy cup with a star engraved on it and a small laurel branch"),
    "titles/pillarsworn": _s("titles", "Pillarsworn",
        "a carved white stone pillar bound with three brass rings and a hanging round brass seal medallion"),
    "titles/roadkeeper": _s("titles", "Roadkeeper",
        "a wooden signpost with three arrow boards standing on a small cobblestone road"),
    "titles/skykeeper": _s("titles", "Keeper of the Sky",
        "a brass armillary sphere with a glowing white star in its centre"),
    "titles/skywatcher": _s("titles", "Skywatcher",
        "an open star almanac book with a glowing teal constellation rising above its pages"),
    "titles/slayer": _s("titles", "Slayer",
        "two crossed broadswords over a round red shield"),
    "titles/social_butterfly": _s("titles", "Social Butterfly",
        "two golden goblets clinking in a toast with small bright sparkles"),
    "titles/streaker": _s("titles", "Streaker",
        "a steel dagger wreathed in a fast trailing streak of orange flame"),
    "titles/trader": _s("titles", "Trader",
        "a small merchant strongbox with a brass lock and gold coins stacked beside it"),
    "titles/unkillable": _s("titles", "Unkillable",
        "a knight's steel breastplate glowing with golden light, a bright golden halo behind it"),
    "titles/vault_reader": _s("titles", "Vault-Reader",
        "a thick ancient brown tome with a glowing teal keyhole rune on its cover and a small brass key"),
    "titles/veteran": _s("titles", "Veteran",
        "a worn bronze officer's medal with a ribbon and three gold chevrons"),
    "titles/veteran_account": _s("titles", "Veteran (A Year)",
        "an hourglass with golden sand and a small brass laurel wreath around its base"),
    "titles/wardens_word": _s("titles", "The Warden's Word",
        "a silver warden's whistle on a chain beside a rolled parchment decree with a red wax seal"),
    "titles/waymaker": _s("titles", "Waymaker",
        "a glowing golden milestone stone with a carved teal arrow rune on its face"),
    "titles/wind_rider": _s("titles", "Wind Rider",
        "a wooden hang-glider wing with leather straps riding on a swirl of pale wind clouds"),
    # -- npcs (20, added 2026-12-28 for the empty NPCData.icon_path) ---------
    "npcs/armory_capital": _s("npcs", "Royal Armorer",
        "a polished steel breastplate with a royal brass crest mounted on a wooden stand"),
    "npcs/banker_capital": _s("npcs", "Concord Banker",
        "a heavy iron-banded strongbox with a brass seal and neat stacked gold coins"),
    "npcs/banker_village": _s("npcs", "Village Banker",
        "a small wooden coin chest with a brass lock and a stack of gold coins"),
    "npcs/black_market_fixer": _s("npcs", "Underdeck Fixer",
        "a black leather coin purse with a slim silver dagger stuck through its strap"),
    "npcs/blacksmith_capital": _s("npcs", "Concord Smithy",
        "a heavy black anvil crossed with a smith's hammer and glowing orange sparks"),
    "npcs/blacksmith_village": _s("npcs", "Village Smithy",
        "a smith's hammer resting on a black anvil beside a horseshoe"),
    "npcs/concord_herald": _s("npcs", "Concord Herald",
        "a brass herald's horn with a long teal pennant hanging from it"),
    "npcs/deep_warden": _s("npcs", "Deep Warden",
        "a glowing molten-orange hearth brazier burning on an iron tripod"),
    "npcs/elder_capital": _s("npcs", "Strand Keeper",
        "a tall carved stone baywalk lantern pillar with a teal flame burning inside"),
    "npcs/ferryman_sundered": _s("npcs", "Old Brack, the Ferryman",
        "a wooden ferry boat's steering oar crossed with a coil of rope"),
    "npcs/herbalist_capital": _s("npcs", "Strand Apothecary",
        "a small rack of sea-glass potion bottles in green and blue with cork stoppers"),
    "npcs/herbalist_village": _s("npcs", "Herbalist",
        "a stone mortar and pestle filled with green herbs beside a tied herb bundle"),
    "npcs/jeweler_haven": _s("npcs", "Haven Jeweler",
        "a large iridescent blue-green abyss pearl set in a brass ring beside a kelp strand"),
    "npcs/merchant_capital": _s("npcs", "Strand Merchant",
        "a brass trade purse with a small square ship-coin and a folded bolt of blue cloth"),
    "npcs/merchant_general": _s("npcs", "General Merchant",
        "a bulging merchant's leather backpack with a bedroll and a cooking pot tied on"),
    "npcs/salvor_wreck": _s("npcs", "Mag the Salvor",
        "a brass diving helmet with a rusty iron anchor caught in a coil of rope"),
    "npcs/skill_academy_capital": _s("npcs", "Master Trainer",
        "a steel training sword crossed with an open skill book and a gold master's ribbon"),
    "npcs/skill_academy_village": _s("npcs", "Warden Trainer",
        "a wooden practice sword crossed with a round wooden buckler"),
    "npcs/tidewright_fenwick": _s("npcs", "Haven Tidewright",
        "a woodworker's saw and a wooden mallet crossed over fresh cut planks"),
    "npcs/village_elder": _s("npcs", "Village Elder",
        "a gnarled wooden walking staff with a hanging amber lantern and a tied scroll"),
    # -- signs (3, added 2026-12-28 for the empty SignProfile.icon_path) -----
    "signs/the_awakening": _s("signs", "The Awakening",
        "a carved rune stone slab with a rising sun rune glowing gold at its centre"),
    "signs/the_sunken_choir": _s("signs", "The Sunken Choir",
        "a barnacle-crusted stone tablet carved with a singing mouth and wavy musical runes, dripping seawater"),
    "signs/the_wandering_grove": _s("signs", "The Wandering Grove",
        "a moss-covered wooden signpost shaped like a small living tree with green leaves and a spiral rune"),
    # -- canon gear items (12, added 2026-12-28: these records pointed at
    #    sealed_crate.png, a crate icon, as a placeholder) -------------------
    "items/sword_canon": _s("items", "Concord Longsword",
        "a plain silver longsword with a brass crossguard and dark leather grip, angled slightly"),
    "items/axe_canon": _s("items", "Concord War Axe",
        "a single-bitted iron war axe with a brass collar and leather-wrapped haft"),
    "items/dagger_canon": _s("items", "Concord Dirk",
        "a short steel dirk with a brass pommel and dark leather grip"),
    "items/staff_canon": _s("items", "Concord Quarterstaff",
        "a tall ironwood staff with a brass-banded crown and leather grip"),
    "items/shield_canon": _s("items", "Concord Kite Shield",
        "a steel kite shield with a brass rim and a round brass boss"),
    "items/breastplate_canon": _s("items", "Concord Breastplate",
        "a polished steel breastplate with a brass gorget and a leather belt strap"),
    "items/helm_canon": _s("items", "Concord Helm",
        "a steel dome helmet with a brass brim and a small blue cloth crest"),
    "items/pauldrons_canon": _s("items", "Concord Pauldrons",
        "a single steel shoulder plate with brass trim"),
    "items/boots_canon": _s("items", "Canon Boots",
        "a tall brown leather boot with a brass buckle on the cuff"),
    "items/girdle_canon": _s("items", "Canon Girdle",
        "a wide brown leather belt with a square brass buckle"),
    "items/cloak_canon": _s("items", "Concord Cloak",
        "a deep blue hooded travelling cloak with a folded collar"),
    "items/harness_canon": _s("items", "Concord Harness",
        "brown leather shoulder harness straps with steel buckles"),
    # -- equipment icons wave 1 (35 weapons + 1 item, added 2026-12-28): the
    #    35 staff / wand / relic records all shared staff_walnut.png, and
    #    item_brass_fitting was the last sealed_crate.png placeholder ------ --
    "items/wep_cleric_staff_starter": _s("items", "Cleric's Ashwood Staff (Recruit)",
        "a simple ashwood cleric staff with a small brass ring at the top and a white cloth ribbon tied under the head"),
    "items/wep_cleric_staff": _s("items", "Cleric's Ashwood Staff",
        "an ornate ashwood cleric staff topped with a glowing golden sun-disc halo and a white-gold gem, brass bands on the shaft"),
    "items/wep_overclocker_staff_starter": _s("items", "Overclocker Cycle Staff (Recruit)",
        "a plain oak staff with a small brass cog wheel strapped near the top and a copper wire wrap"),
    "items/wep_overclocker_staff": _s("items", "Overclocker Cycle Staff",
        "a mechanical overclocker staff topped with a large spinning brass gear and a copper coil around a glowing teal core"),
    "items/wep_psion_staff_starter": _s("items", "Psion's Waking Staff (Recruit)",
        "a simple pale ash staff with a small violet crystal shard tied at the top"),
    "items/wep_psion_staff": _s("items", "Psion's Waking Staff",
        "a slim silver psion staff with two prongs holding a floating glowing teal mind crystal"),
    "items/wep_rune_staff_starter": _s("items", "Runesmith's Inscribed Staff (Recruit)",
        "a simple dark ironwood staff with a single glowing teal carved rune band near the top"),
    "items/wep_rune_staff": _s("items", "Runesmith's Inscribed Staff",
        "a heavy dark ironwood runesmith staff covered in glowing teal carved rune bands with a flat stone head bearing a bright rune"),
    "items/wep_shaman_staff_starter": _s("items", "Shaman's Spirit Staff (Recruit)",
        "a simple driftwood staff with one green feather and a bone bead tied at the top"),
    "items/wep_shaman_staff": _s("items", "Shaman's Spirit Staff",
        "a gnarled driftwood shaman staff with three feathers, a bone charm and a glowing green spirit orb held in twisted roots"),
    "items/wep_sorcerer_staff_starter": _s("items", "Sorcerer's Focus Staff (Recruit)",
        "a plain dark staff topped with a small amber fire orb held in two little brass claws"),
    "items/wep_sorcerer_staff": _s("items", "Sorcerer's Focus Staff",
        "a black sorcerer staff topped with a large glowing amber-orange fire orb cradled in iron claws with brass rings on the shaft"),
    "items/wep_temporalist_staff_starter": _s("items", "Temporalist's Hourglass Staff (Recruit)",
        "a simple wooden staff with a small brass hourglass hanging from a top hook"),
    "items/wep_temporalist_staff": _s("items", "Temporalist's Hourglass Staff",
        "a brass-framed hourglass full of glowing golden sand mounted on a walnut staff"),
    "items/wep_walnut_staff": _s("items", "Walnut Staff",
        "a plain knotted walnut wood staff with a leather grip wrap at the middle"),
    "items/wep_zenithforged_staff_high": _s("items", "Zenithforged Staff",
        "a radiant pale gold and silver staff with a winged crossguard, a bright sky-blue crystal at the crown and a small glowing halo"),
    "items/wep_starmetal_master_cleric": _s("items", "Starmetal Battle Staff of the Cleric",
        "a blue-grey star-metal battle staff with brass bands and a golden sun-disc halo holding a teal gem"),
    "items/wep_starmetal_master_overclocker": _s("items", "Starmetal Battle Staff of the Overclocker",
        "a blue-grey star-metal battle staff with a brass gear ring and a glowing teal coil at the head"),
    "items/wep_starmetal_master_psion": _s("items", "Starmetal Battle Staff of the Psion",
        "a blue-grey star-metal battle staff with a ring of silver prongs around a floating violet crystal cluster"),
    "items/wep_starmetal_master_rune": _s("items", "Starmetal Battle Staff of the Runesmith",
        "a blue-grey star-metal battle staff with a flat dark stone head bearing a bright glowing teal rune"),
    "items/wep_starmetal_master_shaman": _s("items", "Starmetal Battle Staff of the Shaman",
        "a blue-grey star-metal battle staff with antler forks, green feathers and a glowing green orb"),
    "items/wep_starmetal_master_sorcerer": _s("items", "Starmetal Battle Staff of the Sorcerer",
        "a blue-grey star-metal battle staff with iron claws holding a blazing red-orange flame orb"),
    "items/wep_starmetal_master_temporalist": _s("items", "Starmetal Battle Staff of the Temporalist",
        "a blue-grey star-metal battle staff with a brass hourglass head full of glowing golden sand"),
    "items/item_brass_fitting": _s("items", "Brass Fitting",
        "a small square brass fitting block with one round bolt hole and a filed flat edge, warm brass shine"),
    "items/wep_conduit_wand_starter": _s("items", "Conduit Channeling Wand (Recruit)",
        "a short plain yew wand with a tiny glowing teal orb at the tip"),
    "items/wep_conduit_wand": _s("items", "Conduit Channeling Wand",
        "a copper-wound conduit wand with two forked prongs holding a crackling teal lightning orb"),
    "items/wep_seer_wand_starter": _s("items", "Seer's Voidgaze Wand (Recruit)",
        "a short dark wand with a small violet gem at the tip"),
    "items/wep_seer_wand": _s("items", "Seer's Voidgaze Wand",
        "a charcoal seer wand topped with a deep violet void orb ringed by a thin silver crescent and tiny star specks"),
    "items/wep_willow_wand": _s("items", "Willow Wand",
        "a pale green willow wand with a fresh leaf sprout and a small soft white-green glow at the tip"),
    "items/wep_mythril_wand_high": _s("items", "Mythril Wand",
        "a slim silver-blue mythril wand with a crescent cradle holding an aqua gem"),
    "items/wep_sunforged_wand_high": _s("items", "Sunforged Wand",
        "a golden sunforged wand topped with a radiant sun-disc and a ring of orange flame"),
    "items/wep_zenithforged_wand_high": _s("items", "Zenithforged Wand",
        "an ornate pale gold and silver wand with winged prongs and a bright sky-blue crystal"),
    "items/wep_starmetal_master_conduit": _s("items", "Starmetal Wand of the Conduit",
        "a short star-metal wand with brass prongs holding a bright teal orb"),
    "items/wep_starmetal_master_seer": _s("items", "Starmetal Wand of the Seer",
        "a star-metal wand with a silver ring around a dark violet iris orb with a glowing slit"),
    "items/wep_oak_reliquary": _s("items", "Oak Reliquary",
        "a simple carved oak reliquary shrine box with brass bands and a small amber gem on its face"),
    "items/wep_grand_reliquary": _s("items", "Grand Reliquary",
        "an ornate golden sunburst reliquary with eight rays, a short chain and a glowing emerald-teal core gem"),
    #    item_brass_fitting was the last sealed_crate.png placeholder ------ --
    # -- equipment icon wave 2-4 (T106-SYN-M9F66, 2026-12-28): the remaining
    #    70 weapons, 78 armors and 39 accessories that still shared a
    #    placeholder icon (sword_iron, axe_iron, bow_long, armor_iron_mail,
    #    armor_golden_scale, ring_first_light, cloak_wanderer, ...); one
    #    painted icon per record, so every weapon, armor and accessory record
    #    now names its own file.
    "items/wep_attacker_sword": _s("items", "Voidraze Saber",
        "a curved dark-steel sabre with a glowing violet void edge and a black wrapped grip"),
    "items/wep_attacker_sword_starter": _s("items", "Voidraze Saber (Recruit)",
        "a plain short notched sabre in dull grey steel with a worn leather-wrapped grip"),
    "items/wep_exploiter_fang": _s("items", "Exploiter Twin Fangs",
        "two paired curved bronze daggers crossed in an X, teal poison gleam along both blades"),
    "items/wep_exploiter_fang_starter": _s("items", "Exploiter Twin Fangs (Recruit)",
        "two plain short iron knives crossed in an X with scuffed wooden handles"),
    "items/wep_stalker_fang": _s("items", "Stalker's Voidfang Dagger",
        "a sleek dark dagger with a curved purple-glowing blade and a hood-shaped pommel"),
    "items/wep_stalker_fang_starter": _s("items", "Stalker's Voidfang Dagger (Recruit)",
        "a simple straight iron dagger with a plain dark leather grip"),
    "items/wep_guardian_maul": _s("items", "Haven Bulwark Maul",
        "a heavy two-handed war hammer with a white-gold banded hammer head, a blue shield emblem on its face and a long wooden haft"),
    "items/wep_guardian_maul_starter": _s("items", "Haven Bulwark Maul (Recruit)",
        "a plain wooden-hafted iron mallet with a chipped grey head"),
    "items/wep_bulwark_towershield": _s("items", "Bulwark Tower Shield",
        "a tall rectangular steel tower shield with a bronze anchor emblem and a riveted blue-grey face"),
    "items/wep_warden_towershield": _s("items", "Warden Bastion Shield",
        "a broad kite-shaped tower shield with a gold lock emblem and a green-grey painted face"),
    "items/wep_marksman_bow": _s("items", "Marksman's Yew Bow",
        "a tall golden-brown yew war bow with a green feather charm and a taut string"),
    "items/wep_marksman_bow_starter": _s("items", "Marksman's Yew Bow (Recruit)",
        "a simple plain wooden short bow with a rough cord string"),
    "items/wep_tracker_crossbow": _s("items", "Tracker's Longshot Crossbow",
        "a polished wooden crossbow with a brass winch and a glinting steel bolt"),
    "items/wep_tracker_crossbow_starter": _s("items", "Tracker's Longshot Crossbow (Recruit)",
        "a crude plain wooden crossbow with a simple iron latch and no winch"),
    "items/wep_warrior_sword": _s("items", "Soldier's Arming Sword",
        "a broad steel arming sword with a brass crossguard and a red chevron on the blade"),
    "items/wep_warrior_sword_starter": _s("items", "Soldier's Arming Sword (Recruit)",
        "a short plain iron sword with a simple round pommel and a dull edge"),
    "items/wep_iron_sword": _s("items", "Iron Sword",
        "a simple straight iron sword with a grey blade and a plain steel crossguard"),
    "items/wep_iron_greatsword": _s("items", "Iron Greatsword",
        "a long two-handed grey iron greatsword with a wide blade and a simple wrapped grip"),
    "items/wep_silver_rapier": _s("items", "Silver Rapier",
        "a slender swept-hilt silver rapier with a bright polished blade"),
    "items/wep_silver_sword_high": _s("items", "Silver Arming Sword",
        "a bright silver knightly arming sword with an ornate pale-blue crossguard and a shining moonlit blade"),
    "items/wep_iron_dagger": _s("items", "Iron Dagger",
        "a short stubby iron dagger with a plain dark wooden grip"),
    "items/wep_mythril_shortblade": _s("items", "Mythril Shortblade",
        "a short elegant pale-blue mythril blade with a wave-etched edge and a silver pommel"),
    "items/wep_copper_cleaver": _s("items", "Copper Cleaver",
        "a broad heavy copper-bladed cleaver with a rusty-orange edge and a wooden handle"),
    "items/wep_iron_axe": _s("items", "Iron Axe",
        "a simple bearded iron axe with a grey head and a wooden haft"),
    "items/wep_iron_greataxe": _s("items", "Iron Greataxe",
        "a massive two-handed iron greataxe with a double grey head and a long haft"),
    "items/wep_iron_scythe": _s("items", "Iron Scythe",
        "a curved iron scythe with a long crooked wooden snath and a dark grey blade"),
    "items/wep_iron_warhammer": _s("items", "Iron Warhammer",
        "a blocky iron warhammer with a square grey head and a leather-wrapped grip"),
    "items/wep_silver_warhammer": _s("items", "Silver Warhammer",
        "a polished silver warhammer with a flanged head and a golden band"),
    "items/wep_mythril_halberd": _s("items", "Mythril Halberd",
        "a tall pale-blue mythril halberd with an axe blade and a spike on a long shaft"),
    "items/wep_iron_spear": _s("items", "Iron Spear",
        "a simple iron spear with a leaf-shaped grey head and a wooden shaft"),
    "items/wep_iron_lance": _s("items", "Iron Lance",
        "a long thick iron-tipped cavalry lance with a conical steel point"),
    "items/wep_short_lance": _s("items", "Short Lance",
        "a shorter stubby javelin-like lance with a broad iron tip"),
    "items/wep_longbow": _s("items", "Haven Shorebow",
        "a driftwood longbow with a pale coral-bone tip and a sea-blue wrapped grip"),
    "items/wep_iron_crossbow": _s("items", "Iron Crossbow",
        "a sturdy dark iron-armed crossbow with a wooden stock and a steel bolt"),
    "items/wep_mythril_crossbow_high": _s("items", "Mythril Crossbow",
        "an elegant pale-blue mythril crossbow with silver inlays and a star-tipped bolt"),
    "items/wep_golden_axe_high": _s("items", "Golden War Axe",
        "a gleaming golden war axe with a crescent blade and a red gem in the head"),
    "items/wep_iron_wristguard": _s("items", "Iron Wristguard",
        "a riveted iron forearm wrist bracer with two buckled brown leather straps"),
    "items/wep_starmetal_wristguard": _s("items", "Starmetal Wristguard",
        "a dark blue-black starmetal bracer with tiny silver star specks and a blue gem"),
    "items/wep_starmetal_bow_high": _s("items", "Starmetal War Bow",
        "a dark blue starmetal war bow with silver star specks and a glowing pale-blue string"),
    "items/wep_starmetal_crossbow_high": _s("items", "Starmetal Crossbow",
        "a dark blue starmetal crossbow with silver star-rune inlays and a glowing bolt"),
    "items/wep_starmetal_fang_high": _s("items", "Starmetal Shortblade",
        "a short dark blue starmetal blade with tiny embedded star points and a silver guard"),
    "items/wep_starmetal_maul_high": _s("items", "Starmetal Maul",
        "a heavy two-handed war hammer with a dark blue starry starmetal block head, silver bands and a long haft"),
    "items/wep_starmetal_spear_high": _s("items", "Starmetal War Spear",
        "a long dark blue starmetal spear with a star-filled silver-edged leaf tip"),
    "items/wep_starmetal_sword_high": _s("items", "Starmetal Arming Sword",
        "a dark blue starmetal arming sword with silver star specks and a curved guard"),
    "items/wep_mythril_spear_high": _s("items", "Mythril War Spear",
        "a tall pale-blue mythril war spear with a broad wave-patterned tip and a silver collar"),
    "items/wep_skyforged_bow_high": _s("items", "Skyforged War Bow",
        "a sky-blue and white bow with small feathered wing tips and a bright white string"),
    "items/wep_skyforged_fang_high": _s("items", "Skyforged Shortblade",
        "a short pale sky-blue blade with a cloud-white edge and a small wing-shaped guard"),
    "items/wep_skyforged_maul_high": _s("items", "Skyforged Maul",
        "a large two-handed war hammer with a sky-blue head engraved with white clouds, feather-shaped flanges and a pale haft"),
    "items/wep_skyforged_sword_high": _s("items", "Skyforged Arming Sword",
        "a bright sky-blue arming sword with a white feathered crossguard and cloud engraving"),
    "items/wep_sunforged_axe_high": _s("items", "Sunforged War Axe",
        "a radiant gold-orange war axe with a sun-disc emblem on the blade and flame-licked edges"),
    "items/wep_sunforged_crossbow_high": _s("items", "Sunforged Crossbow",
        "a gold-and-orange sunforged crossbow with a sun-ring winch and a blazing bolt tip"),
    "items/wep_sunforged_spear_high": _s("items", "Sunforged War Spear",
        "a radiant gold war spear with a sun-shaped collar and a glowing flame-coloured tip"),
    "items/wep_sunforged_sword_high": _s("items", "Sunforged Arming Sword",
        "a glowing gold-orange arming sword with a sunburst guard and a fiery fuller"),
    "items/wep_zenithforged_axe_high": _s("items", "Zenithforged Battleaxe",
        "a white-gold and star-silver battleaxe with a radiant sun-star emblem and double crescent blades"),
    "items/wep_zenithforged_bow_high": _s("items", "Zenithforged War Bow",
        "a white-gold zenithforged bow with a starburst at the grip and a gleaming pale string"),
    "items/wep_zenithforged_crossbow_high": _s("items", "Zenithforged Crossbow",
        "a white-gold and star-silver crossbow with a radiant star emblem and a shining bolt"),
    "items/wep_zenithforged_fang_high": _s("items", "Zenithforged Shortblade",
        "a white-gold star-silver short blade with a radiant stellar edge and an ivory grip"),
    "items/wep_zenithforged_maul_high": _s("items", "Zenithforged Maul",
        "a white-gold two-handed war hammer with a blazing star emblem on its block head and shining silver bands"),
    "items/wep_zenithforged_shield_high": _s("items", "Zenithforged Bulwark",
        "a white-gold tower shield with a radiant star emblem and a shining silver rim"),
    "items/wep_zenithforged_spear_high": _s("items", "Zenithforged War Spear",
        "a white-gold war spear with a star-pointed radiant tip and a silver collar"),
    "items/wep_zenithforged_sword_high": _s("items", "Zenithforged Arming Sword",
        "a white-gold arming sword with a radiant star-like guard and a gleaming silver blade"),
    "items/wep_starmetal_master_attacker": _s("items", "Starmetal Arming Sword of the Attacker",
        "a dark blue starmetal sword with a crimson gem and a sharp spiked guard"),
    "items/wep_starmetal_master_bulwark": _s("items", "Starmetal Tower Shield of the Bulwark",
        "a tall dark blue starmetal tower shield with a silver anchor emblem and star specks"),
    "items/wep_starmetal_master_exploiter": _s("items", "Starmetal Shortblade of the Exploiter",
        "a short dark blue starmetal blade with twin teal gems and a hooked guard"),
    "items/wep_starmetal_master_guardian": _s("items", "Starmetal Maul of the Guardian",
        "a heavy two-handed war hammer in dark blue starmetal with a glowing blue shield sigil on its head"),
    "items/wep_starmetal_master_marksman": _s("items", "Starmetal War Bow of the Marksman",
        "a dark blue starmetal bow with a silver hawk feather charm and star-filled limbs"),
    "items/wep_starmetal_master_stalker": _s("items", "Starmetal Shortblade of the Stalker",
        "a short dark blue starmetal blade with a shadowed guard and a violet gem"),
    "items/wep_starmetal_master_tracker": _s("items", "Starmetal Crossbow of the Tracker",
        "a dark blue starmetal crossbow with a silver sight ring and starry runes"),
    "items/wep_starmetal_master_warden": _s("items", "Starmetal Tower Shield of the Warden",
        "a tall dark blue starmetal tower shield with a silver key-lock emblem"),
    "items/wep_starmetal_master_warrior": _s("items", "Starmetal Arming Sword of the Warrior",
        "a dark blue starmetal arming sword with a red chevron gem and a sturdy silver guard"),
    "items/arm_attacker_chest": _s("items", "Voidraze Harness",
        "a dark leather-and-iron chest harness with a glowing violet void gem at the collar"),
    "items/arm_bulwark_pauldrons": _s("items", "Bulwark Anchor Plate",
        "heavy blue-grey steel pauldrons with a bronze anchor crest and riveted trim"),
    "items/arm_cleric_chest": _s("items", "Cleric's Devotional Vestment",
        "a cream-and-gold priest robe with a sun-disc medallion at the chest"),
    "items/arm_conduit_chest": _s("items", "Conduit Relay Vestment",
        "a teal-and-bronze robe with a glowing relay orb set in the chest"),
    "items/arm_copper_helm": _s("items", "Copper Helm",
        "a simple rounded copper cap helmet with a riveted rim and a leather chin strap"),
    "items/arm_diving_helm": _s("items", "Diving Helm",
        "a brass deep-sea diving helmet with a round glass porthole and a bolted collar"),
    "items/arm_exploiter_chest": _s("items", "Exploiter Sync Harness",
        "a fitted leather chest harness with twin crossed dagger sheaths and teal buckles"),
    "items/arm_golden_boots_high": _s("items", "Golden Boots",
        "a pair of bright golden leather boots with folded golden cuffs"),
    "items/arm_golden_scale_chest": _s("items", "Golden Scale Coat",
        "a golden scaled coat of armour with layered gold scales and a red sash"),
    "items/arm_guardian_chest": _s("items", "Haven Wall Plate",
        "heavy blue-gold plate armour with a white stone-wall emblem on the chest"),
    "items/arm_iron_armguards": _s("items", "Iron Armguards",
        "a pair of riveted grey iron forearm bracers with dark leather straps"),
    "items/arm_iron_mail_chest": _s("items", "Iron Mail Coat",
        "a simple knee-length grey iron chainmail hauberk with short sleeves"),
    "items/arm_leather_boots": _s("items", "Leather Boots",
        "a pair of sturdy brown leather boots with simple cuffs and buckles"),
    "items/arm_leather_chest": _s("items", "Leather Chestpiece",
        "a simple tan leather chest jerkin with stitched seams and two buckles"),
    "items/arm_leather_gloves": _s("items", "Leather Gloves",
        "a pair of brown leather work gloves with stitched cuffs"),
    "items/arm_leather_helm": _s("items", "Leather Helm",
        "a simple brown leather cap helmet with a nose guard and straps"),
    "items/arm_leather_legs": _s("items", "Leather Legguards",
        "a pair of brown leather leg wraps with knee patches and straps"),
    "items/arm_marksman_chest": _s("items", "Marksman's Fieldcoat",
        "an olive-green hooded ranger field coat with a leather belt and a quiver strap"),
    "items/arm_mythril_gauntlets": _s("items", "Mythril Gauntlets",
        "a pair of pale-blue mythril plate gauntlets with silver knuckle ridges"),
    "items/arm_mythril_gauntlets_high": _s("items", "Mythril Gauntlets (High)",
        "a pair of heavy pale-blue mythril gauntlets with gold-riveted cuffs and a rune on the back"),
    "items/arm_mythril_helm_high": _s("items", "Mythril Helm",
        "a pale-blue mythril knight helm with a silver crest and an open visor"),
    "items/arm_mythril_legs_high": _s("items", "Mythril Legguards",
        "a pair of pale-blue mythril plate leg guards with silver knee cops and gold trim"),
    "items/arm_mythril_wardmail": _s("items", "Mythril Wardmail",
        "a pale-blue mythril chain shirt with a silver rune-etched chest plate and layered scales"),
    "items/arm_overclocker_legs": _s("items", "Overclocker Continuum Plating",
        "bronze-and-teal clockwork leg armour with a glowing clock face at the knee and a small gear"),
    "items/arm_psion_chest": _s("items", "Psion's Mindward Robe",
        "a violet hooded robe with a glowing eye-like amethyst gem at the chest"),
    "items/arm_rune_gauntlets": _s("items", "Runesmith's Sigil Gauntlets",
        "heavy iron-and-bronze gauntlets with a glowing carved rune on the back of each hand"),
    "items/arm_seer_chest": _s("items", "Seer's Farseeing Robe",
        "a deep-blue robe with a silver crescent moon clasp and a star-stitched hem"),
    "items/arm_shaman_chest": _s("items", "Shaman's Ancestral Mantle",
        "a ragged fur-and-leather mantle with a carved animal-bone necklace"),
    "items/arm_shield_haven_wall": _s("items", "Haven Wall",
        "a blue-grey shield with a white stone-wall emblem and a bronze rim"),
    "items/arm_shield_iron_wall": _s("items", "Iron Wall Shield",
        "a broad grey iron shield with bolted plates and a reinforced rim"),
    "items/arm_silver_chest_high": _s("items", "Silver Chestguard",
        "a bright silver iron-plate cuirass with polished shoulder guards"),
    "items/arm_silver_scale_legs": _s("items", "Silver-Scaled Leggings",
        "a pair of silver-scaled leg coverings with shiny overlapping metal scales"),
    "items/arm_skyforged_boots_high": _s("items", "Skyforged Boots",
        "a pair of sky-blue boots with white feathered cuffs and silver soles"),
    "items/arm_skyforged_chest_high": _s("items", "Skyforged Chestguard",
        "a sky-blue chest plate with white cloud engravings and feathered shoulders"),
    "items/arm_skyforged_helm_high": _s("items", "Skyforged Helm",
        "a sky-blue helm with white wing crests on the sides and silver trim"),
    "items/arm_skyforged_legs_high": _s("items", "Skyforged Legguards",
        "a pair of sky-blue leg guards with white feather motifs and silver knee plates"),
    "items/arm_sorcerer_pauldrons": _s("items", "Sorcerer's Stormweave Mantle",
        "a dark indigo shoulder mantle with crackling pale-blue lightning embroidery"),
    "items/arm_stalker_chest": _s("items", "Stalker's Shadowhide Jerkin",
        "a dark grey-black leather jerkin with a deep hood and shadow-grey stitching"),
    "items/arm_starmetal_boots_high": _s("items", "Starmetal Boots",
        "a pair of dark blue starmetal boots with tiny star specks and silver buckles"),
    "items/arm_starmetal_bulwark": _s("items", "Starmetal Bulwark",
        "a dark blue starmetal chest armour with a star-filled round emblem on the breastplate"),
    "items/arm_starmetal_chest_high": _s("items", "Starmetal Chestguard",
        "a dark blue starmetal plate chestguard with silver star specks and layered pauldrons"),
    "items/arm_starmetal_gauntlets_high": _s("items", "Starmetal Gauntlets",
        "a pair of dark blue starmetal gauntlets with silver star points and blue gem knuckles"),
    "items/arm_starmetal_helm_high": _s("items", "Starmetal Helm",
        "a dark blue starmetal helm with silver star specks and a tall crescent crest"),
    "items/arm_starmetal_legs_high": _s("items", "Starmetal Legguards",
        "a pair of dark blue starmetal leg plates with silver star-etched knees and greaves"),
    "items/arm_starmetal_pauldrons_high": _s("items", "Starmetal Pauldrons",
        "a pair of dark blue starmetal shoulder plates with star specks and silver rims"),
    "items/arm_sunforged_boots_high": _s("items", "Sunforged Boots",
        "a pair of gold-orange boots with sunburst cuffs and flame-coloured soles"),
    "items/arm_sunforged_chest_high": _s("items", "Sunforged Chestguard",
        "a radiant gold chestguard with a blazing sun emblem on the chest"),
    "items/arm_sunforged_gauntlets_high": _s("items", "Sunforged Gauntlets",
        "a pair of gold gauntlets with sun-ray ridges and glowing orange knuckles"),
    "items/arm_sunforged_helm_high": _s("items", "Sunforged Helm",
        "a gold sunforged helm with a blazing sun-ray crest and an open face guard"),
    "items/arm_sunforged_legs_high": _s("items", "Sunforged Legguards",
        "a pair of gold leg guards with sun-disc knee plates and orange trim"),
    "items/arm_temporalist_legs": _s("items", "Temporalist's Continuum Robe",
        "a teal-and-gold robe with a spiral clock motif and a glowing hourglass clasp"),
    "items/arm_tracker_chest": _s("items", "Tracker's Fieldcloak Rig",
        "a brown-and-green hooded field cloak with a brass spyglass and a coiled rope at the chest"),
    "items/arm_warden_chest": _s("items", "Warden Lockplate",
        "a slate-blue plate cuirass with a large silver padlock emblem and a gold-trimmed collar"),
    "items/arm_warrior_chest": _s("items", "Soldier's Ringmail",
        "a sturdy grey ringmail shirt with a small red chevron cloth tabard over it"),
    "items/arm_zenithforged_boots_high": _s("items", "Zenithforged Boots",
        "a pair of white-gold plate boots with radiant star-silver trim and shining cuffs"),
    "items/arm_zenithforged_chest_high": _s("items", "Zenithforged Chestguard",
        "a white-gold chest plate with a blazing star emblem on the breastplate"),
    "items/arm_zenithforged_cloth_boots": _s("items", "Zenithforged Cloth Boots",
        "a pair of white-and-gold cloth boots with star-stitched soft cuffs"),
    "items/arm_zenithforged_cloth_chest": _s("items", "Zenithforged Cloth Raiment",
        "a white-and-gold cloth robe with a shining star medallion at the collar"),
    "items/arm_zenithforged_cloth_gauntlets": _s("items", "Zenithforged Cloth Handwraps",
        "a pair of white cloth hand wraps with gold bands and a tiny star mark"),
    "items/arm_zenithforged_cloth_helm": _s("items", "Zenithforged Cloth Hood",
        "a white cloth hood with a gold star-stitched rim and a pale blue lining"),
    "items/arm_zenithforged_cloth_legs": _s("items", "Zenithforged Cloth Legwraps",
        "a pair of white cloth leg wraps with gold star-patterned bands"),
    "items/arm_zenithforged_cloth_pauldrons": _s("items", "Zenithforged Cloth Mantle",
        "a white cloth shoulder mantle with gold star embroidery and a round clasp"),
    "items/arm_zenithforged_gauntlets_high": _s("items", "Zenithforged Gauntlets",
        "a pair of white-gold plate gauntlets with radiant star-silver knuckle ridges"),
    "items/arm_zenithforged_helm_high": _s("items", "Zenithforged Helm",
        "a white-gold knightly helm with a radiant sun-star crest and a silver face guard"),
    "items/arm_zenithforged_leather_boots": _s("items", "Zenithforged Leather Boots",
        "a pair of white-and-gold leather boots with star-stamped cuffs and silver buckles"),
    "items/arm_zenithforged_leather_chest": _s("items", "Zenithforged Leather Raiment",
        "a white-and-gold leather chest raiment with a star emblem on the chest"),
    "items/arm_zenithforged_leather_gauntlets": _s("items", "Zenithforged Leather Handwraps",
        "a pair of white leather bracers with gold star stitching"),
    "items/arm_zenithforged_leather_helm": _s("items", "Zenithforged Leather Hood",
        "a white-and-gold leather hood with a silver star clasp on the brow"),
    "items/arm_zenithforged_leather_legs": _s("items", "Zenithforged Leather Legwraps",
        "a pair of white leather leg wraps with gold star-studded straps"),
    "items/arm_zenithforged_leather_pauldrons": _s("items", "Zenithforged Leather Mantle",
        "a white leather mantle with gold star edging and a feathered silver clasp"),
    "items/arm_zenithforged_legs_high": _s("items", "Zenithforged Legguards",
        "a pair of white-gold plate leg guards with radiant star-silver knee plates"),
    "items/arm_zenithforged_mail_boots": _s("items", "Zenithforged Mail Boots",
        "a pair of white-gold mail boots with shining star-silver toe caps"),
    "items/arm_zenithforged_mail_chest": _s("items", "Zenithforged Mail Raiment",
        "a white-gold chained mail shirt with a blazing star emblem on the chest"),
    "items/arm_zenithforged_mail_gauntlets": _s("items", "Zenithforged Mail Handwraps",
        "a pair of white-gold chain mail handwraps with silver star-studded cuffs"),
    "items/arm_zenithforged_mail_helm": _s("items", "Zenithforged Mail Hood",
        "a white-gold chain mail hood with a shining star-silver brow band"),
    "items/arm_zenithforged_mail_legs": _s("items", "Zenithforged Mail Legwraps",
        "a pair of white-gold chain mail leg wraps with silver star buckles"),
    "items/arm_zenithforged_mail_pauldrons": _s("items", "Zenithforged Mail Mantle",
        "a white-gold chain mail shoulder mantle with a gleaming star-shaped collar"),
    "items/arm_zenithforged_pauldrons_high": _s("items", "Zenithforged Pauldrons",
        "a pair of white-gold plate pauldrons with blazing star-silver ridges"),
    "items/acc_belt_high": _s("items", "Highcountry Girdle",
        "a sturdy mountain-brown leather belt with a carved silver peak buckle and hanging pouches"),
    "items/acc_belt_reclaimer": _s("items", "Reclaimer Toolbelt",
        "a rugged leather toolbelt with a small hammer, a coil of rope and a glowing green vial"),
    "items/acc_belt_skyforged": _s("items", "Skyforged Girdle",
        "a sky-blue leather belt with a white feathered buckle and silver studs"),
    "items/acc_belt_sunforged": _s("items", "Sunforged War Girdle",
        "a gold war belt with a burning sun-disc buckle and orange-red cloth tassels"),
    "items/acc_belt_titanhide": _s("items", "Titanhide War Girdle",
        "a thick belt of dark teal beast hide with a big ivory fang buckle"),
    "items/acc_belt_zenithforged": _s("items", "Zenithforged Girdle",
        "a white-gold belt with a radiant star buckle and shining silver plates"),
    "items/acc_bracelet_copper": _s("items", "Copper Bracelet",
        "a simple band of hammered copper with one small reddish bead"),
    "items/acc_bracelet_high": _s("items", "Highcountry Bracelet",
        "a thick mountain-bronze cuff with pale mountain-stone inlays"),
    "items/acc_bracelet_skyforged": _s("items", "Skyforged Bracer",
        "a sky-blue bracer with tiny white wings and silver edging"),
    "items/acc_bracelet_starmetal": _s("items", "Starmetal Bracer",
        "a dark blue starmetal bracer with silver star specks and a round blue gem"),
    "items/acc_bracelet_sunforged": _s("items", "Sunforged Bracer",
        "a radiant gold bracer with a small sun disc and orange glowing runes"),
    "items/acc_bracelet_tide": _s("items", "Tidewrought Bracelet",
        "a sea-green bangle shaped like a curling wave with a small pearl"),
    "items/acc_bracelet_titanhide": _s("items", "Titanhide Bracer",
        "a dark teal beast-hide bracer with ivory claw studs and rough stitching"),
    "items/acc_bracelet_zenithforged": _s("items", "Zenithforged Bracer",
        "a white-gold bracer with a blazing star emblem and shining silver bands"),
    "items/acc_breather_pearl_sigil": _s("items", "Pearl Sigil of the Deep Sentinel",
        "a large iridescent pearl pendant set in a bronze octopus-shaped frame on a chain"),
    "items/acc_cloak_saltworn": _s("items", "Saltworn Cloak",
        "a faded sea-blue hooded cloak with a tattered salt-bleached hem and a rope clasp"),
    "items/acc_cloak_skyforged": _s("items", "Skyforged Cloak",
        "a sky-blue cloak with a white wing-shaped collar and a golden star clasp"),
    "items/acc_cloak_stormwrought": _s("items", "Stormwrought Cloak",
        "a dark storm-grey cloak with crackling pale-blue lightning across the hem"),
    "items/acc_cloak_sunforged": _s("items", "Sunforged Mantle",
        "a radiant orange-gold shoulder cloak with a burning sun clasp and a flame-trimmed edge"),
    "items/acc_cloak_titanhide": _s("items", "Titanhide Cloak",
        "a heavy dark teal beast-hide cloak with ivory bone clasps and a thick fur collar"),
    "items/acc_cloak_wanderer": _s("items", "Wanderer's Cloak",
        "a plain moss-green travelling cloak with a wooden toggle clasp and a patched hem"),
    "items/acc_cloak_zenithforged": _s("items", "Zenithforged Cloak",
        "a white-gold cloak with a radiant star clasp and a shining silver-trimmed collar"),
    "items/acc_necklace_haven_pearl": _s("items", "Haven Pearl",
        "a simple shining pale-blue pearl pendant on a simple silver chain"),
    "items/acc_necklace_highward": _s("items", "Highward Necklace",
        "a bronze chain necklace with a round green ward-stone set in a mountain-shaped frame"),
    "items/acc_necklace_paleshard_ward": _s("items", "Paleshard Ward",
        "a white rune-carved crystal shard pendant on a leather cord with a faint pale glow"),
    "items/acc_necklace_sinew": _s("items", "Sinew Strand",
        "a simple necklace of braided animal sinew with three small bone beads"),
    "items/acc_necklace_skyforged": _s("items", "Skyforged Ward",
        "a pale sky-blue crystal pendant in a silver wing-shaped setting on a fine chain"),
    "items/acc_necklace_sunforged": _s("items", "Sunforged Pendant",
        "a glowing amber-gold sun-disc pendant on a golden chain"),
    "items/acc_necklace_titanbone": _s("items", "Titanbone Torc",
        "a heavy ivory bone torc ring with carved grooves and a dark teal band"),
    "items/acc_necklace_zenithforged": _s("items", "Zenithforged Ward",
        "a white-gold star-cut crystal pendant on a shining silver chain"),
    "items/acc_ring_copper_band": _s("items", "Copper Band",
        "a simple polished copper ring with a tiny hammered notch"),
    "items/acc_ring_first_light": _s("items", "Ring of First Light",
        "a pale gold ring with a small glowing white-yellow dawn-stone"),
    "items/acc_ring_golden_high": _s("items", "Golden Ring of the Ledger",
        "a thick golden ring with a square green ledger gem and coin engravings"),
    "items/acc_ring_golden_signet": _s("items", "Ledger Warder's Signet",
        "a broad gold signet ring with a stamped shield-and-key seal on its face"),
    "items/acc_ring_skyforged": _s("items", "Skyforged Signet",
        "a pale sky-blue signet ring with a small white wing emblem and a silver band"),
    "items/acc_ring_starbinder": _s("items", "Starbinder Ring",
        "a dark blue ring with a spiral silver band and a small glowing star-stone"),
    "items/acc_ring_sunforged": _s("items", "Sunforged Ring",
        "a bright gold-orange ring set with a tiny blazing sun gem"),
    "items/acc_ring_titanbone": _s("items", "Titanbone Ring",
        "a rough ring carved from a curved ivory beast fang with a teal wrap"),
    "items/acc_ring_zenithforged": _s("items", "Zenithforged Signet",
        "a white-gold signet ring with a radiant star seal and shining silver shoulders"),
}


# ---------------------------------------------------------------- helpers

def _pil():
    from PIL import Image
    return Image


def _distinct_opaque_colours(im):
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
    seen = set()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a > 128:
                seen.add((r, g, b))
    return len(seen)


def _status(icon_id):
    p = ICONS / (icon_id + ".png")
    if not p.exists():
        return "missing"
    im = _pil().open(p)
    n = _distinct_opaque_colours(im)
    return "flat" if n < PAINTED_MIN_COLOURS else "painted"


def _raw_path(icon_id):
    return RAW_DIR / (icon_id.replace("/", "__") + ".jpg")


def _write_manifest(entries):
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    payload = {
        "source": "workspace image tool (image-to-image, style reference sheet)",
        "style_sheet": "artifacts/art_work/icons/style_ref_sheet.png (untracked; built by --style-sheet from six Gemini icons)",
        "style": REF_STYLE,
        "items": [entries[k] for k in sorted(entries)],
    }
    MANIFEST.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


def _load_manifest():
    if MANIFEST.exists():
        try:
            data = json.loads(MANIFEST.read_text(encoding="utf-8"))
            return {e["id"]: e for e in data.get("items", [])}
        except Exception:
            return {}
    return {}


# ---------------------------------------------------------------- cutout

def cut_painted(src_path, size, fill=FILL):
    """White-background render -> square RGBA icon with a transparent ground.

    Border flood fill (distance from white <= BG_T) removes the paper. The
    anti-aliased rim between paper and outline gets a proportional alpha and
    its colour is un-mixed from white, so the icon keeps a clean dark outline
    on any UI background. The silhouette is then cropped, scaled to `fill` of
    the canvas and centred.
    """
    Image = _pil()
    im = Image.open(src_path).convert("RGB")
    w, h = im.size
    px = im.load()

    def d_of(c):
        return 255 - min(c)

    bg = bytearray(w * h)
    q = deque()

    def push(x, y):
        i = y * w + x
        if not bg[i] and d_of(px[x, y]) <= BG_T:
            bg[i] = 1
            q.append((x, y))

    for x in range(w):
        push(x, 0)
        push(x, h - 1)
    for y in range(h):
        push(0, y)
        push(w - 1, y)
    while q:
        x, y = q.popleft()
        if x > 0:
            push(x - 1, y)
        if x < w - 1:
            push(x + 1, y)
        if y > 0:
            push(x, y - 1)
        if y < h - 1:
            push(x, y + 1)

    # Alpha: 0 on the background; the anti-aliased rim (background-adjacent
    # pixels that are not background, plus one more ring) is scaled by its
    # own distance from white relative to the dark ink it belongs to.
    alpha = [1.0] * (w * h)
    for i in range(w * h):
        if bg[i]:
            alpha[i] = 0.0
    rim = []
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            i = y * w + x
            if bg[i]:
                continue
            if bg[i - 1] or bg[i + 1] or bg[i - w] or bg[i + w]:
                rim.append((x, y, i))
    for x, y, i in rim:
        d = d_of(px[x, y])
        # Reference ink: the darkest distance in the 5x5 neighbourhood.
        dmax = 0
        for yy in range(max(0, y - 2), min(h, y + 3)):
            for xx in range(max(0, x - 2), min(w, x + 3)):
                j = yy * w + xx
                if not bg[j]:
                    v = d_of(px[xx, yy])
                    if v > dmax:
                        dmax = v
        ref = max(70, min(230, dmax))
        a = d / float(ref)
        if a > 1.0:
            a = 1.0
        alpha[i] = a

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    opx = out.load()
    for y in range(h):
        for x in range(w):
            i = y * w + x
            a = alpha[i]
            if a <= 0.04:
                continue
            r, g, b = px[x, y]
            if a < 1.0:
                # un-mix the white paper from the edge pixel
                r = int(max(0, min(255, 255 - (255 - r) / a)))
                g = int(max(0, min(255, 255 - (255 - g) / a)))
                b = int(max(0, min(255, 255 - (255 - b) / a)))
            opx[x, y] = (r, g, b, int(round(a * 255)))

    bb = out.split()[3].point(lambda v: 255 if v > 24 else 0).getbbox()
    if bb is None:
        return out
    crop = out.crop(bb)
    cw, ch = crop.size
    target = max(2, int(round(size * fill)))
    sc = target / float(max(cw, ch))
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))
    # Premultiplied resize: no light/dark halo from the transparent ground.
    small = crop.convert("RGBa").resize((nw, nh), Image.LANCZOS).convert("RGBA")
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(small, ((size - nw) // 2, (size - nh) // 2))
    # Clamp the low-alpha dust a LANCZOS pass can leave around the edge.
    cpx = canvas.load()
    for y in range(size):
        for x in range(size):
            r, g, b, a = cpx[x, y]
            if 0 < a < 6:
                cpx[x, y] = (r, g, b, 0)
    return canvas


# ---------------------------------------------------------------- commands

def cmd_style_sheet(path):
    Image = _pil()
    cell = 256
    sheet = Image.new("RGB", (cell * 3, cell * 2), (110, 112, 118))
    for i, r in enumerate(STYLE_REFS):
        im = Image.open(ICONS / (r + ".png")).convert("RGBA").resize((200, 200), Image.LANCZOS)
        sheet.paste(im, ((i % 3) * cell + (cell - 200) // 2, (i // 3) * cell + (cell - 200) // 2), im)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print("style sheet -> %s (%dx%d)" % (path, sheet.size[0], sheet.size[1]))


def cmd_list(pending_only, with_prompt):
    for icon_id in SPECS:
        st = _status(icon_id)
        if pending_only and st == "painted":
            continue
        raw = " raw" if _raw_path(icon_id).exists() else ""
        print("%-36s %2dpx %-7s%s" % (icon_id, SPECS[icon_id]["size"], st, raw))
        if with_prompt:
            print("    " + prompt_for(icon_id))


def prompt_for(icon_id):
    return REF_STYLE.format(subject=SPECS[icon_id]["subject"])


def _save_import(icon_id, im, url, extra=None):
    """Archive one RGB render for `icon_id` and append its manifest row."""
    Image = _pil()
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    im.save(_raw_path(icon_id), "JPEG", quality=95)
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    name = icon_id.replace("/", "__") + ".webp"
    im.resize((512, 512), Image.LANCZOS).save(ARCHIVE / name, "WEBP", quality=90, method=6)
    entries = _load_manifest()
    row = {
        "id": icon_id,
        "kind": "icon",
        "family": SPECS[icon_id]["family"],
        "title": SPECS[icon_id]["title"],
        "file": name,
        "width": im.size[0],
        "height": im.size[1],
        "size": SPECS[icon_id]["size"],
        "subject": SPECS[icon_id]["subject"],
        "prompt": prompt_for(icon_id),
        "source_url": url or "",
    }
    if extra:
        row.update(extra)
    entries[icon_id] = row
    _write_manifest(entries)
    print("imported %s (%dx%d) -> %s" % (icon_id, im.size[0], im.size[1], name))


def cmd_import(icon_id, raw, url):
    Image = _pil()
    if icon_id not in SPECS:
        sys.exit("unknown icon id: %s" % icon_id)
    src = Path(raw)
    if not src.exists():
        sys.exit("raw render not found: %s" % raw)
    im = Image.open(src).convert("RGB")
    _save_import(icon_id, im, url)


def _sheet_bands(im, axis, expected=None, bg_tol=18, min_gap=8, min_band=24):
    """Occupied column (axis=0) or row (axis=1) bands of a white-background sheet.

    A tight 4x4 sheet can put two rows so close that a few pixels bridge the
    gutter. When `expected` is given and too few bands come back, the tallest
    band is split at the quietest row/column near its middle until the count
    matches; the crop then trims 2 px on each cut edge.
    """
    px = im.load()
    w, h = im.size
    counts = []
    if axis == 0:
        for x in range(w):
            c = 0
            for y in range(h):
                r, g, b = px[x, y]
                if 255 - min(r, g, b) > bg_tol:
                    c += 1
            counts.append(c)
    else:
        for y in range(h):
            c = 0
            for x in range(w):
                r, g, b = px[x, y]
                if 255 - min(r, g, b) > bg_tol:
                    c += 1
            counts.append(c)
    runs = []
    start = None
    last = None
    for i, c in enumerate(counts):
        if c > 1:
            if start is None:
                start = i
            elif i - last > min_gap:
                runs.append((start, last + 1))
                start = i
            last = i
    if start is not None:
        runs.append((start, last + 1))
    runs = [(a, b) for a, b in runs if b - a >= min_band]
    if expected:
        while len(runs) < expected:
            k = max(range(len(runs)), key=lambda j: runs[j][1] - runs[j][0])
            a, b = runs[k]
            if b - a < 48:
                break
            mid = (a + b) // 2
            win = int((b - a) * 0.3)
            lo, hi = max(a + 16, mid - win), min(b - 16, mid + win)
            cut = min(range(lo, hi + 1), key=lambda v: (counts[v], abs(v - mid)))
            runs[k:k + 1] = [(a, cut), (cut, b)]
    return sorted(runs)


def cmd_import_sheet(sheet, ids, url, cols):
    """Slice a pure-white multi-icon sheet into cells and import them row-major.

    Bands come from the white gutters (column and row projections), not from
    fixed quarters, so a slightly off-centre cell still slices clean. Every
    non-empty cell in reading order maps to the next id; the count must match
    exactly, otherwise nothing is written.
    """
    Image = _pil()
    src = Path(sheet)
    if not src.exists():
        sys.exit("sheet not found: %s" % sheet)
    for icon_id in ids:
        if icon_id not in SPECS:
            sys.exit("unknown icon id: %s" % icon_id)
    im = Image.open(src).convert("RGB")
    w, h = im.size
    rows_need = -(-len(ids) // cols)
    xb = _sheet_bands(im, 0, cols)
    yb = _sheet_bands(im, 1, rows_need)
    px = im.load()
    cells = []
    for r, (y0, y1) in enumerate(yb):
        for c, (x0, x1) in enumerate(xb):
            dark = 0
            for y in range(y0 + 2, y1 - 2):
                for x in range(x0 + 2, x1 - 2):
                    rr, gg, bb = px[x, y]
                    if 255 - min(rr, gg, bb) > 18:
                        dark += 1
            if dark > 60:
                cells.append((r, c, x0 + 2, y0 + 2, x1 - 2, y1 - 2))
    print("sheet %s: %d columns, %d rows, %d filled cells for %d ids" % (
        src.name, len(xb), len(yb), len(cells), len(ids)))
    if len(xb) != cols or not (len(xb) <= len(ids) and len(yb) * len(xb) >= len(ids)):
        sys.exit("sheet layout does not match %d columns: %s x %s" % (cols, [b - a for a, b in xb], [b - a for a, b in yb]))
    if len(cells) != len(ids):
        sys.exit("sheet has %d filled cells, expected %d ids" % (len(cells), len(ids)))
    for icon_id, (r, c, x0, y0, x1, y1) in zip(ids, cells):
        cell = im.crop((x0, y0, x1, y1))
        # Pad with pure white so the cutout's border flood fill always has paper to key.
        pad = 8
        framed = Image.new("RGB", (cell.size[0] + pad * 2, cell.size[1] + pad * 2), (255, 255, 255))
        framed.paste(cell, (pad, pad))
        _save_import(icon_id, framed, url, {
            "sheet": src.name,
            "sheet_cell": [r, c],
            "sheet_grid": [len(xb), len(yb)],
        })


def cmd_cut(only, force):
    Image = _pil()
    done = 0
    for icon_id, spec in SPECS.items():
        if only and icon_id not in only:
            continue
        out = ICONS / (icon_id + ".png")
        if out.exists() and _status(icon_id) == "painted" and not force:
            continue
        src = _raw_path(icon_id)
        if not src.exists():
            archived = ARCHIVE / (icon_id.replace("/", "__") + ".webp")
            if archived.exists():
                src = archived
            else:
                print("  no raw render for %s" % icon_id)
                continue
        icon = cut_painted(src, spec["size"])
        out.parent.mkdir(parents=True, exist_ok=True)
        icon.save(out, "PNG", optimize=True)
        n = _distinct_opaque_colours(icon)
        print("  cut %-36s %2dpx  colours=%d  bytes=%d" % (icon_id, spec["size"], n, out.stat().st_size))
        done += 1
    print("cut %d icon(s)" % done)


def cmd_review(path, tile, only=None):
    Image = _pil()
    from PIL import ImageDraw
    ids = [i for i in only if i in SPECS] if only else list(SPECS)
    cols = 4 if (only and len(ids) <= 16) else 8
    rows = (len(ids) + cols - 1) // cols
    lab = 16
    sheet = Image.new("RGB", (cols * tile, rows * (tile + lab)), (28, 30, 35))
    d = ImageDraw.Draw(sheet)
    for i, icon_id in enumerate(ids):
        x = (i % cols) * tile
        y = (i // cols) * (tile + lab)
        d.rectangle([x + 2, y + 2, x + tile - 3, y + tile - 3], fill=(43, 46, 52))
        p = ICONS / (icon_id + ".png")
        if p.exists():
            im = Image.open(p).convert("RGBA")
            s = tile - 16
            im = im.resize((s, s), Image.LANCZOS)
            sheet.paste(im, (x + 8, y + 8), im)
        name = icon_id.split("/", 1)[1]
        d.text((x + 4, y + tile + 2), name[:24], fill=(210, 214, 220))
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print("review sheet -> %s (%dx%d)" % (path, sheet.size[0], sheet.size[1]))


def cmd_check():
    bad = []
    flat = []
    for icon_id, spec in SPECS.items():
        st = _status(icon_id)
        if st == "missing":
            bad.append("%s: missing" % icon_id)
            continue
        p = ICONS / (icon_id + ".png")
        im = _pil().open(p)
        if st != "painted":
            flat.append(icon_id)
        if im.size != (spec["size"], spec["size"]):
            bad.append("%s: size %s != %d" % (icon_id, im.size, spec["size"]))
    print("icon pack: %d listed, %d still flat, %d bad" % (len(SPECS), len(flat), len(bad)))
    for f in flat:
        print("  FLAT:", f)
    for b in bad:
        print("  BAD:", b)
    sys.exit(1 if (flat or bad) else 0)


def main():
    ap = argparse.ArgumentParser(description="Painted icon pack workflow")
    ap.add_argument("--style-sheet", metavar="PNG")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--pending", action="store_true")
    ap.add_argument("--prompt", action="store_true")
    ap.add_argument("--import", dest="imp", nargs=2, metavar=("ID", "RAW"))
    ap.add_argument("--import-sheet", dest="imp_sheet", metavar="SHEET")
    ap.add_argument("--ids", nargs="+")
    ap.add_argument("--cols", type=int, default=4)
    ap.add_argument("--url")
    ap.add_argument("--cut", action="store_true")
    ap.add_argument("--only", nargs="+")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--review", metavar="PNG")
    ap.add_argument("--review-only", nargs="+", dest="review_only")
    ap.add_argument("--tile", type=int, default=128)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.style_sheet:
        cmd_style_sheet(a.style_sheet)
    if a.list:
        cmd_list(a.pending, a.prompt)
    if a.imp:
        cmd_import(a.imp[0], a.imp[1], a.url)
    if a.imp_sheet:
        if not a.ids:
            sys.exit("--import-sheet needs --ids ID ...")
        cmd_import_sheet(a.imp_sheet, a.ids, a.url, a.cols)
    if a.cut:
        cmd_cut(set(a.only or []), a.force)
    if a.review:
        cmd_review(a.review, a.tile, a.review_only)
    if a.check:
        cmd_check()


if __name__ == "__main__":
    main()
