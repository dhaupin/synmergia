#!/usr/bin/env python3
"""gen_concept_art.py - derive in-game card art, class portraits and menu key art
from the concept-art canon tracked in `game/data/art/src/concept/`.

WHAT THIS IS
  The 48 concept sheets (Synmergia Concept Art, Drive folder
  1JwkJ_URFRSbYDOrID5YXLmin4JV9RNzt) are archived as WebP under
  `game/data/art/src/concept/` with a manifest.json. This script cuts the
  engine-facing art the art-direction bible names first (labs/art-direction.md
  sec. 9):

    species card art   game/ui/textures/species/<species_id>.webp   600x400
    class card art     game/ui/textures/classes/card_<class_id>.webp 480x320
    class portraits    game/ui/textures/classes/<class_id>.png       128x128
                       (the HUD / party-frame / target-frame lookup path)
    menu key art       game/ui/textures/menus/keyart_<name>.webp     1280 wide

  It is deterministic: same sheets + same boxes -> same bytes. Run with any
  Python that has Pillow (e.g. `~/.venvs/art/bin/python scripts/gen_concept_art.py`).

  `--review DIR` also writes contact sheets of every crop for a visual check.

BOXES
  Boxes are pixel rectangles (x0, y0, x1, y1) on the 1408x768 (or 1376x768)
  sheet. Where a sheet prints a class label next to a figure, the label
  rectangle is listed in LABEL_MASKS and is first painted over with the
  sheet's own paper tone, so no artifact word leaks into an asset.
"""
import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONCEPT = os.path.join(ROOT, "game", "data", "art", "src", "concept")
OUT_UI = os.path.join(ROOT, "game", "ui", "textures")

SHEET_SPECIES = "27_the_three_species.webp"
SHEET_HUMAN = "28_human_classes.webp"
SHEET_AKKAN = "30_akkan_classes.webp"
SHEET_SYNTH = "31_synthetic_classes.webp"
SHEET_TRIO = "32_keyart_coop_trio_convergence_spire.webp"
SHEET_DUEL = "42_keyart_duel_akkan_vs_synthetic.webp"
SHEET_GATEWAY = "43_keyart_gateway_chamber.webp"
SHEET_MONUMENT = "44_keyart_overgrown_monument.webp"

# Label / title rectangles painted over with paper tone before cropping.
LABEL_MASKS = {
    SHEET_HUMAN: [
        (0, 0, 594, 94),        # SYNMERGIA: HUMAN CLASSES
        (148, 378, 292, 424),   # WARRIOR
        (462, 378, 622, 426),   # GUARDIAN
        (818, 360, 988, 406),   # MARKSMAN
        (422, 716, 592, 764),   # SORCERER
        (710, 710, 852, 762),   # CLERIC
        (1078, 712, 1298, 766), # TEMPORALIST
    ],
    SHEET_AKKAN: [
        (0, 0, 580, 92),        # [STYLE LOCK] + SYNMERGIA: AKKAN CLASSES
        (604, 44, 712, 88),     # STALKER
        (984, 46, 1132, 90),    # RUNEBLADE (top)
        (1122, 352, 1268, 394), # RUNEBLADE (bottom)
    ],
    SHEET_SYNTH: [
        (0, 0, 590, 64),        # SYNMERGIA: SYNTHETIC CLASSES
        (28, 86, 152, 136),     # CONDUIT
        (450, 82, 602, 136),    # EXPLOITER
        (910, 78, 1094, 136),   # OVERCLOCKER
        (330, 352, 426, 404),   # PSION
        (606, 398, 730, 458),   # TRACKER
        (990, 408, 1120, 458),  # WARDEN
    ],
}

# species id -> (sheet, card box)
SPECIES = {
    "human": (SHEET_SPECIES, (55, 86, 475, 366)),
    "akkan": (SHEET_SPECIES, (600, 20, 1020, 300)),
    "synthetic": (SHEET_SPECIES, (975, 60, 1395, 340)),
}
SPECIES_SIZE = (600, 400)

# class id -> (sheet, card box, head centre for the 128 portrait)
CLASSES = {
    "human_warrior": (SHEET_HUMAN, (25, 100, 335, 307), (225, 140)),
    "human_guardian": (SHEET_HUMAN, (393, 88, 712, 301), (548, 128)),
    "human_marksman": (SHEET_HUMAN, (716, 98, 1028, 306), (790, 140)),
    "human_sorcerer": (SHEET_HUMAN, (366, 420, 680, 629), (505, 452)),
    "human_cleric": (SHEET_HUMAN, (678, 388, 994, 599), (805, 432)),
    "human_temporalist": (SHEET_HUMAN, (1042, 84, 1360, 296), (1180, 135)),
    "akkan_bulwark": (SHEET_AKKAN, (93, 99, 495, 367), (228, 148)),
    "akkan_seer": (SHEET_AKKAN, (455, 352, 770, 562), (585, 396)),
    "akkan_shaman": (SHEET_AKKAN, (748, 360, 1078, 580), (882, 405)),
    "akkan_attacker": (SHEET_AKKAN, (1062, 398, 1392, 618), (1215, 442)),
    "akkan_stalker": (SHEET_AKKAN, (640, 22, 970, 242), (777, 62)),
    "akkan_rune": (SHEET_AKKAN, (950, 18, 1360, 291), (1178, 55)),
    "synthetic_conduit": (SHEET_SYNTH, (15, 85, 415, 352), (215, 128)),
    "synthetic_exploiter": (SHEET_SYNTH, (540, 45, 915, 295), (718, 95)),
    "synthetic_overclocker": (SHEET_SYNTH, (1020, 18, 1380, 258), (1188, 118)),
    "synthetic_psion": (SHEET_SYNTH, (338, 340, 638, 540), (472, 380)),
    "synthetic_tracker": (SHEET_SYNTH, (600, 392, 980, 645), (765, 428)),
    "synthetic_warden": (SHEET_SYNTH, (1030, 402, 1400, 649), (1207, 447)),
}
# The HUD looks a class badge up by DISPLAY name (`warrior.png`), while class
# records are keyed by id (`human_warrior`), so the 128 px portrait is written
# under both names. GM-only classes are not playable and get no art.
CLASS_DISPLAY_NAMES = {
    "human_warrior": "Warrior", "human_guardian": "Guardian", "human_marksman": "Marksman",
    "human_sorcerer": "Sorcerer", "human_cleric": "Cleric", "human_temporalist": "Temporalist",
    "akkan_bulwark": "Bulwark", "akkan_seer": "Seer", "akkan_shaman": "Shaman",
    "akkan_attacker": "Attacker", "akkan_stalker": "Stalker", "akkan_rune": "Runesmith",
    "synthetic_conduit": "Conduit", "synthetic_exploiter": "Exploiter",
    "synthetic_overclocker": "Overclocker", "synthetic_psion": "Psion",
    "synthetic_tracker": "Tracker", "synthetic_warden": "Warden",
}
CARD_SIZE = (400, 268)
PORTRAIT_SIZE = (128, 128)
PORTRAIT_SPAN = 150  # source pixels around the head centre

# key art name -> (sheet, interior frame box)
KEYART = {
    "trio": (SHEET_TRIO, (2, 54, 1374, 768)),
    "duel": (SHEET_DUEL, (20, 16, 1384, 726)),
    "gateway": (SHEET_GATEWAY, (0, 0, 1408, 716)),
    "monument": (SHEET_MONUMENT, (12, 4, 1396, 716)),
}
KEYART_WIDTH = 1280
KEYART_QUALITY = 88

_sheet_cache = {}


def paper_tone(im):
    """The sheet's own background tone: median of its top-left corner patch."""
    patch = im.crop((0, im.height - 40, 40, im.height))
    px = list(patch.getdata())
    px.sort(key=lambda c: c[0] + c[1] + c[2])
    return px[len(px) // 2]


def load_sheet(name, masked=True):
    key = (name, masked)
    if key in _sheet_cache:
        return _sheet_cache[key].copy()
    path = os.path.join(CONCEPT, name)
    if not os.path.isfile(path):
        sys.exit("missing concept sheet: %s" % path)
    im = Image.open(path).convert("RGB")
    if masked and name in LABEL_MASKS:
        tone = paper_tone(im)
        for box in LABEL_MASKS[name]:
            region = im.crop(box)
            # Soft edge: paint the label box with the paper tone, then blur
            # just the box so the fill does not read as a hard rectangle.
            fill = Image.new("RGB", region.size, tone)
            region = region.copy()
            region.paste(fill, (0, 0))
            region = region.filter(ImageFilter.GaussianBlur(1.2))
            im.paste(region, (box[0], box[1]))
    _sheet_cache[key] = im
    return im.copy()


def crop_box(im, box):
    x0, y0, x1, y1 = box
    x0 = max(0, x0)
    y0 = max(0, y0)
    x1 = min(im.width, x1)
    y1 = min(im.height, y1)
    return im.crop((x0, y0, x1, y1))


def save_webp(im, path, quality=90):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, "WEBP", quality=quality, method=6)
    return os.path.getsize(path)


def save_png(im, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, "PNG", optimize=True)
    return os.path.getsize(path)


def build(review_dir=None):
    written = []

    # Species card art.
    for sid, (sheet, box) in SPECIES.items():
        im = crop_box(load_sheet(sheet), box).resize(SPECIES_SIZE, Image.LANCZOS)
        out = os.path.join(OUT_UI, "species", "%s.webp" % sid)
        written.append((out, save_webp(im, out, 90), im))

    # Class card art + 128 px portraits.
    for cid, (sheet, box, head) in CLASSES.items():
        card = crop_box(load_sheet(sheet), box).resize(CARD_SIZE, Image.LANCZOS)
        out = os.path.join(OUT_UI, "classes", "card_%s.webp" % cid)
        written.append((out, save_webp(card, out, 90), card))

        sheet_im = load_sheet(sheet)
        half = PORTRAIT_SPAN // 2
        hx, hy = head
        pbox = (hx - half, hy - half, hx + half, hy + half)
        # Clamp inside the sheet while keeping the span.
        px0 = max(0, min(pbox[0], sheet_im.width - PORTRAIT_SPAN))
        py0 = max(0, min(pbox[1], sheet_im.height - PORTRAIT_SPAN))
        port = sheet_im.crop((px0, py0, px0 + PORTRAIT_SPAN, py0 + PORTRAIT_SPAN))
        port = port.resize(PORTRAIT_SIZE, Image.LANCZOS)
        out = os.path.join(OUT_UI, "classes", "%s.png" % cid)
        written.append((out, save_png(port, out), port))
        alias = CLASS_DISPLAY_NAMES.get(cid, "").lower()
        if alias and alias != cid:
            out = os.path.join(OUT_UI, "classes", "%s.png" % alias)
            written.append((out, save_png(port, out), port))

    # Menu key art: drop the sheet frame / caption band, then scale to 1280 wide.
    for name, (sheet, box) in KEYART.items():
        art = crop_box(load_sheet(sheet, masked=False), box)
        w = KEYART_WIDTH
        h = int(round(art.height * (w / float(art.width)) / 2.0) * 2)
        im = art.resize((w, h), Image.LANCZOS)
        out = os.path.join(OUT_UI, "menus", "keyart_%s.webp" % name)
        written.append((out, save_webp(im, out, KEYART_QUALITY), im))

    if review_dir:
        os.makedirs(review_dir, exist_ok=True)
        cards = [(p, im) for p, _, im in written if im.width == CARD_SIZE[0]]
        _contact(cards, os.path.join(review_dir, "cards.jpg"), 4, 300, 200)
        species = [(p, im) for p, _, im in written if im.width == SPECIES_SIZE[0]]
        _contact(species, os.path.join(review_dir, "species.jpg"), 3, 400, 267)
        ports = [(p, im) for p, _, im in written if im.width == PORTRAIT_SIZE[0]]
        _contact(ports, os.path.join(review_dir, "portraits.jpg"), 6, 128, 128)
        keys = [(p, im) for p, _, im in written if im.width == KEYART_WIDTH]
        _contact(keys, os.path.join(review_dir, "keyart.jpg"), 2, 640, 360)
        print("review sheets ->", review_dir)

    total = sum(size for _, size, _ in written)
    for path, size, _ in written:
        print("%7d  %s" % (size, os.path.relpath(path, ROOT)))
    print("%d files, %.1f KB total" % (len(written), total / 1024.0))


def _contact(items, path, cols, tw, th):
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * tw, rows * th), (18, 18, 18))
    for i, (_, im) in enumerate(items):
        thumb = im.copy()
        thumb.thumbnail((tw - 4, th - 4), Image.LANCZOS)
        sheet.paste(thumb, ((i % cols) * tw + 2, (i // cols) * th + 2))
    sheet.save(path, "JPEG", quality=86)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--review", default=None, help="write contact sheets here")
    args = ap.parse_args()
    build(args.review)
