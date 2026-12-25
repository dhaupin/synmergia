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
              attached in the prompt.
  2. IMPORT   `--import ID RAW.jpg [--url URL]` archives the render (512 px
              WebP q90 under game/data/art/src/icons/) and records the prompt,
              subject, size and source URL in its manifest.json.
  3. CUT      `--cut` keys the white background out (border flood fill + an
              alpha matte on the anti-aliased outline edge), crops to the
              silhouette, and scales it to the family's canon size with the
              same ~90 % fill the Gemini icons carry. Writes RGBA PNGs.
  4. REVIEW   `--review OUT.png` writes a labelled contact sheet.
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


def cmd_import(icon_id, raw, url):
    Image = _pil()
    if icon_id not in SPECS:
        sys.exit("unknown icon id: %s" % icon_id)
    src = Path(raw)
    if not src.exists():
        sys.exit("raw render not found: %s" % raw)
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    dst_raw = _raw_path(icon_id)
    im = Image.open(src).convert("RGB")
    im.save(dst_raw, "JPEG", quality=95)
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    name = icon_id.replace("/", "__") + ".webp"
    im.resize((512, 512), Image.LANCZOS).save(ARCHIVE / name, "WEBP", quality=90, method=6)
    entries = _load_manifest()
    entries[icon_id] = {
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
    _write_manifest(entries)
    print("imported %s (%dx%d) -> %s" % (icon_id, im.size[0], im.size[1], name))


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


def cmd_review(path, tile):
    Image = _pil()
    from PIL import ImageDraw
    ids = list(SPECS)
    cols = 8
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
    ap.add_argument("--url")
    ap.add_argument("--cut", action="store_true")
    ap.add_argument("--only", nargs="+")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--review", metavar="PNG")
    ap.add_argument("--tile", type=int, default=128)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.style_sheet:
        cmd_style_sheet(a.style_sheet)
    if a.list:
        cmd_list(a.pending, a.prompt)
    if a.imp:
        cmd_import(a.imp[0], a.imp[1], a.url)
    if a.cut:
        cmd_cut(set(a.only or []), a.force)
    if a.review:
        cmd_review(a.review, a.tile)
    if a.check:
        cmd_check()


if __name__ == "__main__":
    main()
