#!/usr/bin/env python3
"""Single-object gear crops out of the canon concept sheets.

A concept sheet puts six classes on one canvas, and an image-to-3D run wants ONE
object on a plain field. This tool is the hand-off between the two: the BOXES
below are the authored data (sheet pixels, picked by eye), the output is one
white-padded 1024 square per object plus a contact sheet to check the boxes.

The crops are scratch, never content: they default to `artifacts/art_work/`
(gitignored) and the RECEIPT a round reports is the box table, not the image.
The prompts that go with each crop live in the round's briefs report.

Usage:
    python3 scripts/gear_crop_sheets.py                # all boxes -> artifacts/art_work/gear_crops
    python3 scripts/gear_crop_sheets.py --check        # boxes still fit their sheet? (no writes)
    python3 scripts/gear_crop_sheets.py --out /path    # somewhere else

Needs Pillow (`pip install pillow`; a `~/.venvs/art` venv is the house pattern).
"""
from __future__ import annotations

import argparse
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
SHEETS = REPO / "game" / "data" / "art" / "src" / "concept"
DEFAULT_OUT = REPO / "artifacts" / "art_work" / "gear_crops"
SIDE = 1024
MARGIN = 0.84  # of the square; the rest is white air around the object

# (id, sheet, box=(l, t, r, b) in the 1408x768 sheet, what the box holds)
CROPS = [
    ("wep_rifle_marksman", "28_human_classes", (838, 122, 1058, 232),
     "Marksman's long sniper rifle, both hands on it"),
    ("wep_sword_warrior", "28_human_classes", (14, 188, 170, 362),
     "Warrior's straight double-edged longsword"),
    ("wep_shield_round", "28_human_classes", (256, 164, 354, 344),
     "Warrior's warded round shield, cyan glyph ring"),
    ("wep_greatsword_runeblade", "30_akkan_classes", (920, 184, 1144, 346),
     "Runeblade's engraved two-hand greatsword"),
    ("wep_hammer_bulwark", "30_akkan_classes", (0, 396, 130, 552),
     "Bulwark's square-headed war hammer"),
    ("wep_staff_seer", "30_akkan_classes", (640, 358, 720, 730),
     "Seer's totem staff, bone skull bird on the crown"),
    ("armor_vanguard_plate", "28_human_classes", (82, 84, 360, 391),
     "Warrior's full plate kit (held sword and shield are not part of it)"),
    ("armor_bulwark_plate", "30_akkan_classes", (56, 82, 340, 680),
     "Akkan Bulwark plate kit, gold-banded brown steel"),
]


def _pad_square(im, side: int):
    from PIL import Image
    w, h = im.size
    scale = (side * MARGIN) / max(w, h)
    im = im.resize((max(1, round(w * scale)), max(1, round(h * scale))), Image.LANCZOS)
    canvas = Image.new("RGB", (side, side), (255, 255, 255))
    canvas.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    return canvas


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--check", action="store_true", help="verify the boxes, write nothing")
    args = ap.parse_args()

    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("gear_crop_sheets: Pillow is missing (pip install pillow)", file=sys.stderr)
        return 2

    out = pathlib.Path(args.out)
    if not args.check:
        out.mkdir(parents=True, exist_ok=True)

    bad = 0
    made = []
    for name, sheet, box, _what in CROPS:
        path = SHEETS / f"{sheet}.webp"
        if not path.exists():
            print(f"  MISSING sheet {path}", file=sys.stderr)
            bad += 1
            continue
        src = Image.open(path).convert("RGB")
        l, t, r, b = box
        if not (0 <= l < r <= src.width and 0 <= t < b <= src.height):
            print(f"  BOX OUT OF SHEET {name}: {box} vs {src.size}", file=sys.stderr)
            bad += 1
            continue
        crop = src.crop(box)
        if args.check:
            # A crop that is mostly sheet-background means the box missed the object.
            grey = crop.convert("L")
            px = grey.load()
            ink = sum(1 for y in range(0, crop.height, 2) for x in range(0, crop.width, 2)
                      if px[x, y] < 235)
            samples = ((crop.width + 1) // 2) * ((crop.height + 1) // 2)
            frac = ink / max(1, samples)
            flag = "ok" if 0.10 <= frac <= 0.95 else "SUSPECT"
            if flag != "ok":
                bad += 1
            print(f"  {name:28} {crop.width:4}x{crop.height:4} ink={frac:4.0%} {flag}")
            made.append((name, crop.size))
            continue
        crop.save(out / f"{name}_raw.png")
        _pad_square(crop, SIDE).save(out / f"{name}.png")
        made.append((name, crop.size))
        print(f"  {name:28} {crop.width:4}x{crop.height:4}")

    if args.check:
        print(f"gear_crop_sheets: {len(CROPS) - bad}/{len(CROPS)} boxes ok")
        return 1 if bad else 0

    cell = 320
    sheet_img = Image.new("RGB", (cell * 4, (cell + 22) * ((len(made) + 3) // 4)), (245, 245, 245))
    draw = ImageDraw.Draw(sheet_img)
    for i, (name, _size) in enumerate(made):
        thumb = Image.open(out / f"{name}.png").resize((cell, cell), Image.LANCZOS)
        x, y = (i % 4) * cell, (i // 4) * (cell + 22)
        sheet_img.paste(thumb, (x, y))
        draw.text((x + 4, y + cell + 4), name, fill=(20, 20, 20))
    sheet_img.save(out / "contact_sheet.png")
    print(f"gear_crop_sheets: {len(made)} crops + contact_sheet -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
