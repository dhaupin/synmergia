#!/usr/bin/env python3
"""Cut the story art (zone splashes, boss intro splashes, service interiors).

Sources
-------
* Generated sheets in `artifacts/art_work/gen/raw/` (untracked working set):
  `z_<zone_key>.jpg`, `b_<boss_id>.jpg`, `i_<interior_key>.jpg`. Each one is
  copied to the tracked archive `game/data/art/src/generated/` as WebP (q90)
  so the canon lives in the repo, not in a scratch folder.
* The three canon interior sheets already archived in
  `game/data/art/src/concept/` (45 blacksmith, 46 skill academy, 47 vault):
  the art area is cropped above the caption strip, so no caption words leak
  into the backdrop.

Outputs (game/ui/textures/, WebP q88)
-------------------------------------
* `zones/splash_<zone_key>.webp`        1024x576  (16:9)  zone-entry splash
* `bosses/splash_<boss_id>.webp`        1280x720  (16:9)  boss intro splash
* `interiors/interior_<key>.webp`       1152x600          service panel backdrop

Run:  ~/.venvs/art/bin/python scripts/gen_story_art.py [--review DIR]
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RAW = os.path.join(ROOT, "artifacts", "art_work", "gen", "raw")
SRC = os.path.join(ROOT, "game", "data", "art", "src")
CONCEPT = os.path.join(SRC, "concept")
GEN = os.path.join(SRC, "generated")
TEX = os.path.join(ROOT, "game", "ui", "textures")

ZONE_SIZE = (1024, 576)
BOSS_SIZE = (1280, 720)
INTERIOR_SIZE = (1152, 600)

# zone key -> (display name, zone_id, one-line prompt used for the render)
ZONES = {
    "starter_plains": ("Meadowhaven", "zone_starter_plains",
        "Starter Plains: seed-pod megaflora half-buried like sleeping whales, one gold-seamed, one violet-veined; Root-Crab herd; teal waypoint stones; winding path."),
    "gloamwood_meadow": ("Gloamwood Meadow", "zone_forest_meadow",
        "Misty conifer clearing, violet veins up the trunks, violet stream under a mossy bridge, wolf pack at the treeline, dormant waypoint stone."),
    "village_of_haven": ("Haven", "zone_village_center",
        "The one warm scene: village inside a fallen machine limb, amber windows, fire pit, laundry, smoke, two lit Aether-Conduits, Akkan guards."),
    "forest_depths": ("Gloamwood Depths", "zone_dungeon_forest_depths",
        "Root-wrapped geometric stairway, teal guide-veins down the steps, violet spore-haze below, owl in the light shaft."),
    "dark_highlands": ("Dark Highlands", "zone_dark_highlands",
        "Bruised sky, floating islets pouring waterfalls, monolith field, dark-bronze Akkan banners, ember-orange sigil, cairn ridge; no teal/violet."),
    "nexus_central": ("Nexus Central", "zone_nexus_central",
        "Cathedral-scale dormant hall, vine-wrapped server-monoliths, Synthetics on catwalks, cable-roots, central spire of stacked Agent Core emblems."),
    "arena_coliseum": ("Haven Coliseum", "zone_arena_coliseum",
        "Reclaimed circular stone arena ringed by tiers and root-wrapped arches under the fallen machine limb; empty sand."),
    "arena_sandpit": ("Haven Sandpit", "zone_arena_sandpit",
        "Sunken pale-sand training pit beside the coliseum, boulders, rope fence, weapon racks, root-pierced walls."),
    "emberreach_arch": ("The Emberreach Arch", "zone_biome_badlands_arch",
        "Broken red badlands around a wind-cut sandstone arch, ember-orange glow in the cracks, mesas, dry scrub."),
    "verdant_shrine": ("The Verdant Shrine", "zone_biome_jungle_shrine",
        "Dense warm rainforest, canopy closed overhead, carved shrine with a dormant teal dais in a mossy clearing."),
    "golden_veldt_totem": ("The Golden Veldt Totem", "zone_biome_savanna_totem",
        "Golden savanna, flat-topped trees, carved totem pole with gold bands and ember inlays, grazing Root-Crabs, mesas."),
    "frostpine_stela": ("The Frostpine Stela", "zone_biome_taiga_stela",
        "Cold blue-green taiga shoulder, snow-dusted pines, a tall black stela carved with faint teal rune lines."),
    "pale_cairn": ("The Pale Cairn", "zone_biome_tundra_cairn",
        "High frozen tundra plateau, stacked pale-stone cairn bound with a ribbon, teal-veined waypoint stone, jagged peaks."),
    "drowned_causeway": ("The Drowned Causeway", "zone_biome_swamp_causeway",
        "Low marsh around a broken timber causeway, reed beds closing around leaning waymarker posts, still water on both sides, amber lantern in the mist."),
    "root_camp": ("The Root Camp", "zone_deep_root_camp",
        "Strata-lit shelf in a cavern of giant roots: camp fire, tents, lit Aether-Conduit terminal, ledge path over a glowing chasm."),
    "sunken_vault": ("The Sunken Vault", "zone_dungeon_sunken_vault",
        "Flooded strongroom, mirror-still water, half-submerged octagonal Agent Core vault door, ledger on a drowned door, toppled shelves."),
    "gull_island": ("Gull Island", "zone_gull_island",
        "Volcanic plateau island offshore, basalt cliffs, windy grass top, gulls, ferry dock and sailboat below."),
    "sundered_valley": ("The Sundered Valley", "zone_royale_valley",
        "Rift-scarred valley, a glowing fissure splitting the floor, broken stone war-machine ribs, a broken gateway arch on the ridge."),
    "sun_pans": ("The Sun Pans", "zone_sun_pans",
        "Desert atoll: broken red badlands ringing white salt flats with shallow teal pools and bleached pillars."),
    "sundered_sea": ("Sundered Sea", "zone_sundered_sea",
        "Strait between two headlands, wreck shoal of ship ribs, patched-sail barques in the channel, teal waves and gulls."),
}

# boss id -> (display name, subtitle, prompt line)
BOSSES = {
    "forest_void_lord": ("The Forest Devourer", "Corrupted colossus of Gloamwood",
        "Cracked stone hull, violet fungal mantle venting spores, drifting hex shards, magenta hex-crack chest, roots grown into the limbs; spore-spiders."),
    "clockwork_saint": ("The Clockwork Saint", "Half-woken keeper of the Depths",
        "Porcelain-white cracked-plate colossus rising from a kneel, teal fractured clock-face core with a shard halo, one magenta eye, one hollow socket."),
    "mossbound_herald": ("The Mossbound Herald", "The walking ruin of the plains",
        "Colossal tortoise-fortress carrying a rooftop-garden ruin (trees, chapel arch, bell tower), calm teal circuits, moss waterfall, no corruption."),
    "trench_sentinel": ("The Trench Sentinel", "What the squeeze line kept out",
        "Kelp-wrapped skeletal colossus grown around a huge abyss pearl, hauling a net of debris up the trench wall on the standing tide."),
    "vault_warden": ("The Vault Warden", "The last signature on the ledger",
        "Armored keeper wading the flooded vault, ledger chained to its wrist, notched vault-key halberd, octagonal Agent Core door behind."),
}

# interiors drawn from the canon sheets (art area above the caption strip)
INTERIOR_FROM_SHEET = {
    "blacksmith": ("Blacksmith", "45_interior_blacksmith.webp",
        "Dormant forge workshop: agent-core furnace, anvil, hex shelving and an Aether-Conduit console."),
    "academy": ("Skill Academy", "46_interior_skill_academy.webp",
        "Skill Academy hall: armored skill-dispenser arch, training dummy, stat-reset plinth and Aether-Conduit."),
    "vault": ("Vault", "47_interior_vault.webp",
        "Vault interior: octagonal Agent Core door, root-overgrown shelving, valuation counter and Aether-Conduit."),
}

# interiors drawn fresh in the same interior grammar (match the three sheets)
INTERIOR_GENERATED = {
    "storekeeper": ("Storekeeper", "Storekeeper shop: counter-and-conduit, teal Aether-Conduit terminal, salvage gear racks, crates, hex shelving."),
    "inn": ("Inn", "Hearth room in an overgrown ruin: long tables, amber hearth, a DARK dormant Aether-Conduit at the bar, stairs to rooms."),
    "dwelling": ("Dwelling", "Cozy dwelling: cot, workbench with a LIT teal Aether-Conduit, round window, plants, chest, rug."),
    "gateway": ("Gateway", "Gateway hall: colossal dormant Agent Core ring door with one gold-lit segment, stepped dais, console pedestal, teal guide lines."),
}


def _crop_aspect(im: Image.Image, target_aspect: float, ax: float = 0.5, ay: float = 0.5) -> Image.Image:
    w, h = im.size
    cur = w / h
    if cur > target_aspect:
        nw = int(round(h * target_aspect))
        x0 = int(round((w - nw) * ax))
        return im.crop((x0, 0, x0 + nw, h))
    if cur < target_aspect:
        nh = int(round(w / target_aspect))
        y0 = int(round((h - nh) * ay))
        return im.crop((0, y0, w, y0 + nh))
    return im


def _write(im: Image.Image, path: str, size, quality: int = 88) -> int:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = im.resize(size, Image.LANCZOS)
    out.save(path, "WEBP", quality=quality, method=6)
    return os.path.getsize(path)


def _load_raw(name: str) -> Image.Image | None:
    for ext in (".jpg", ".png", ".webp"):
        p = os.path.join(RAW, name + ext)
        if os.path.exists(p):
            return Image.open(p).convert("RGB")
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--review", default="", help="write contact sheets here")
    args = ap.parse_args()

    os.makedirs(GEN, exist_ok=True)
    manifest = {"source": "generated stills + canon interior sheets", "items": []}
    made = {"zones": 0, "bosses": 0, "interiors": 0}
    total = 0

    def archive(key: str, kind: str, title: str, im: Image.Image, note: str) -> None:
        dst = os.path.join(GEN, key + ".webp")
        im.save(dst, "WEBP", quality=90, method=6)
        manifest["items"].append({
            "id": key, "kind": kind, "title": title, "file": os.path.basename(dst),
            "width": im.size[0], "height": im.size[1], "note": note,
        })

    # ---- zones -----------------------------------------------------------
    for key, (name, zone_id, prompt) in ZONES.items():
        im = _load_raw("z_" + key)
        if im is None:
            print("MISSING raw z_%s" % key)
            continue
        archive("zone_" + key, "zone", name, im, prompt)
        n = _write(_crop_aspect(im, 16 / 9), os.path.join(TEX, "zones", "splash_%s.webp" % key), ZONE_SIZE)
        total += n
        made["zones"] += 1

    # ---- bosses ----------------------------------------------------------
    for boss_id, (name, sub, prompt) in BOSSES.items():
        im = _load_raw("b_" + boss_id)
        if im is None:
            print("MISSING raw b_%s" % boss_id)
            continue
        archive("boss_" + boss_id, "boss", name, im, prompt)
        n = _write(_crop_aspect(im, 16 / 9, ay=0.42), os.path.join(TEX, "bosses", "splash_%s.webp" % boss_id), BOSS_SIZE)
        total += n
        made["bosses"] += 1

    # ---- interiors: generated -------------------------------------------
    for key, (name, prompt) in INTERIOR_GENERATED.items():
        im = _load_raw("i_" + key)
        if im is None:
            print("MISSING raw i_%s" % key)
            continue
        archive("interior_" + key, "interior", name, im, prompt)
        n = _write(_crop_aspect(im, INTERIOR_SIZE[0] / INTERIOR_SIZE[1]), os.path.join(TEX, "interiors", "interior_%s.webp" % key), INTERIOR_SIZE)
        total += n
        made["interiors"] += 1

    # ---- interiors: canon sheets (art area cropped above the captions) --
    for key, (name, sheet, prompt) in INTERIOR_FROM_SHEET.items():
        src_path = os.path.join(CONCEPT, sheet)
        im = Image.open(src_path).convert("RGB")
        w, h = im.size
        box = (int(w * 0.02), int(h * 0.02), int(w * 0.98), int(h * 0.83))
        art = im.crop(box)
        archive("interior_" + key, "interior", name, art, prompt + " (cropped from concept/" + sheet + ")")
        n = _write(_crop_aspect(art, INTERIOR_SIZE[0] / INTERIOR_SIZE[1]), os.path.join(TEX, "interiors", "interior_%s.webp" % key), INTERIOR_SIZE)
        total += n
        made["interiors"] += 1

    with open(os.path.join(GEN, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    print("story art: zones=%d bosses=%d interiors=%d, %.2f MB of game textures" % (
        made["zones"], made["bosses"], made["interiors"], total / (1024 * 1024)))

    if args.review:
        os.makedirs(args.review, exist_ok=True)
        for folder, cols, cw in (("zones", 4, 420), ("bosses", 3, 560), ("interiors", 4, 420)):
            files = sorted(os.listdir(os.path.join(TEX, folder)))
            files = [f for f in files if f.endswith(".webp")]
            if not files:
                continue
            ch = int(cw * 0.5625) + 6
            rows = (len(files) + cols - 1) // cols
            sheet = Image.new("RGB", (cols * cw, rows * ch), (16, 16, 20))
            for k, f in enumerate(files):
                im = Image.open(os.path.join(TEX, folder, f)).convert("RGB")
                im.thumbnail((cw - 6, ch - 6))
                sheet.paste(im, ((k % cols) * cw + 3, (k // cols) * ch + 3))
            sheet.save(os.path.join(args.review, folder + ".jpg"), quality=86)
        print("review sheets written to", args.review)
    return 0


if __name__ == "__main__":
    sys.exit(main())
