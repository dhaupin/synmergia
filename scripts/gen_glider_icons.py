#!/usr/bin/env python3
"""gen_glider_icons.py - the six sewn wings get one icon each.

Every glider record used to point `icon_path` at `res://icons/mounts/gullwing.png`,
a BEAST mount's icon, so a bag or stable row could not tell a Drift Kite from a
Storm Spine. This generator mints one icon per wing into the mount icon surface
(`game/icons/mounts/`), driven by the record itself:

  * the PLAN SILHOUETTE is the shipped GLB's own geometry projected onto the
    ground (Godot X/Z), so the icon is the wing the player really wears -- not a
    stand-in drawing. The six wings currently share one plan (a swept delta with
    a spar pair; aspect 2.75 on all six), which is why the MARK below carries
    the identity the silhouettes do not yet;
  * the FILL is the record's authored `tint`, light-to-dark;
  * the MARK is the wing's own emblem, one per record id, drawn in the family's
    pale-gold accent with a dark halo so it reads at 96 px.

Framing, ink and sizing follow the painted icon pack (`scripts/icon_art.py`):
transparent ground, a dark ink outline, and a premultiplied LANCZOS resize to the
family's 96 px at 90 % fill.

Usage:
    python3 scripts/gen_glider_icons.py                 # write the six icons
    python3 scripts/gen_glider_icons.py --sheet OUT.png # + a labelled receipt sheet
    python3 scripts/gen_glider_icons.py --only glider_storm_spine

Needs Pillow + numpy (the art venv: ~/.venvs/art/bin/python, or any python3 with
`pip install pillow numpy`). Run `godot --headless --path game --import` after
minting, then `sh scripts/godot_test_runner.sh test_icon_paths test_glider_equip`.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
GLIDER_DIR = ROOT / "game" / "data" / "gliders"
ICON_DIR = ROOT / "game" / "icons" / "mounts"

ICON_SIZE = 96          # the mount icon family's shipped size
FILL = 0.90             # fraction of the icon the art fills (icon_art.cut_painted)
WORK = 512              # compose at 4x the icon, then resize down
INK = (18, 21, 27)      # the pack's outline ink
ACCENT = (232, 216, 168)  # pale gold: the sewn-wing family's mark colour

# One emblem per record id. A mark is drawn in a -1..1 unit box, then scaled.
MARKS = {
    "glider_drift_kite": "kite",
    "glider_sewn_swallow": "swallow",
    "glider_gullwing_shade": "gull",
    "glider_reclaimer_ribs": "ribs",
    "glider_storm_spine": "bolt",
    "glider_weaver_kite": "weave",
}


# ---------------------------------------------------------------- data records
def _float(text: str, key: str, default: float = 0.0) -> float:
    m = re.search(r"^%s = ([-\d.eE+]+)" % key, text, re.MULTILINE)
    return float(m.group(1)) if m else default


def _string(text: str, key: str, default: str = "") -> str:
    m = re.search(r'^%s = "([^"]*)"' % key, text, re.MULTILINE)
    return m.group(1) if m else default


def _color(text: str, key: str) -> tuple[float, float, float]:
    m = re.search(r"^%s = Color\(([\d.]+), ([\d.]+), ([\d.]+)" % key, text, re.MULTILINE)
    if not m:
        return (0.6, 0.68, 0.78)
    return tuple(float(g) for g in m.groups())  # type: ignore[return-value]


def records(only: list[str] | None = None) -> list[dict]:
    out: list[dict] = []
    for path in sorted(GLIDER_DIR.glob("glider_*.tres")):
        text = path.read_text(encoding="utf-8")
        rid = _string(text, "id", path.stem)
        if only and rid not in only:
            continue
        out.append({
            "id": rid,
            "name": _string(text, "display_name", rid),
            "tint": _color(text, "tint"),
            "span_m": _float(text, "span_m"),
            "lift_m": _float(text, "lift_m"),
            "model": _string(text, "model_path"),
            "icon": _string(text, "icon_path"),
            "mark": MARKS.get(rid, "kite"),
        })
    return out


# --------------------------------------------------------------------- GLB read
_COMPONENT = {5120: ("i1", 1), 5121: ("u1", 1), 5122: ("i2", 2), 5123: ("u2", 2),
              5125: ("u4", 4), 5126: ("f4", 4)}
_WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def _glb(path: Path) -> tuple[dict, bytes]:
    blob = path.read_bytes()
    if blob[:4] != b"glTF":
        raise SystemExit("%s is not a GLB" % path)
    offset, doc, binary = 12, {}, b""
    while offset < len(blob):
        length, kind = struct.unpack("<II", blob[offset:offset + 8])
        chunk = blob[offset + 8:offset + 8 + length]
        offset += 8 + length
        if kind == 0x4E4F534A:
            doc = json.loads(chunk)
        elif kind == 0x004E4942:
            binary = chunk
    return doc, binary


def _accessor(doc: dict, binary: bytes, index: int) -> np.ndarray:
    acc = doc["accessors"][index]
    view = doc["bufferViews"][acc["bufferView"]]
    dtype, width = _COMPONENT[acc["componentType"]]
    ncomp = _WIDTH[acc["type"]]
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = view.get("byteStride") or width * ncomp
    rows = [np.frombuffer(binary, dtype=dtype, count=ncomp, offset=start + i * stride)
            for i in range(acc["count"])]
    return np.array(rows)


def triangles(glb: Path) -> np.ndarray:
    """Every triangle of the model as an (n, 3, 3) float array (Godot Y-up)."""
    doc, binary = _glb(glb)
    parts: list[np.ndarray] = []
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            pos = _accessor(doc, binary, prim["attributes"]["POSITION"]).astype("f4")
            if "indices" in prim:
                idx = _accessor(doc, binary, prim["indices"]).astype("i4").ravel()
            else:
                idx = np.arange(len(pos), dtype="i4")
            parts.append(pos[idx.reshape(-1, 3)])
    if not parts:
        raise SystemExit("%s carries no triangles" % glb)
    return np.concatenate(parts)


def plan_mask(tris: np.ndarray, px: int = WORK, pad: float = 0.04) -> tuple[Image.Image, tuple[float, float]]:
    """The model's ground-plan silhouette (Godot X/Z) and its span/chord in metres."""
    pts = tris[:, :, [0, 2]].reshape(-1, 2)
    lo, hi = pts.min(0), pts.max(0)
    extent = hi - lo
    scale = (1.0 - 2.0 * pad) * px / max(float(extent.max()), 1e-6)
    centre = (hi + lo) / 2.0
    mask = Image.new("L", (px, px), 0)
    draw = ImageDraw.Draw(mask)
    for tri in tris[:, :, [0, 2]]:
        poly = [((p[0] - centre[0]) * scale + px / 2.0,
                 (p[1] - centre[1]) * scale + px / 2.0) for p in tri]
        draw.polygon(poly, fill=255)
    return mask, (float(extent[0]), float(extent[1]))


# ------------------------------------------------------------------- the marks
def _mark_path(kind: str, r: float) -> list[list[tuple[float, float]]]:
    """A mark as a list of polylines (and one closed polygon) in a -r..r box."""
    if kind == "kite":                      # a long lozenge: the wide, slow kite
        return [[(0, -r), (r * 0.62, 0), (0, r), (-r * 0.62, 0), (0, -r)]]
    if kind == "swallow":                   # nested chevrons: the swallow's tail
        return [[(-r, -r * 0.55), (0, r * 0.15), (r, -r * 0.55)],
                [(-r * 0.62, r * 0.62), (0, r * 0.02), (r * 0.62, r * 0.62)]]
    if kind == "gull":                      # a gull in flight: two swept wings and a tail
        return [[(-r, -r * 0.15), (-r * 0.52, -r * 0.52), (0, r * 0.02),
                 (r * 0.52, -r * 0.52), (r, -r * 0.15)],
                [(0, r * 0.02), (0, r * 0.72)]]
    if kind == "ribs":                      # three salvaged ribs, lashed across the wing
        return [[(-r * 0.86, -r * 0.58), (r * 0.86, -r * 0.2)],
                [(-r * 0.86, 0.0), (r * 0.86, r * 0.38)],
                [(-r * 0.86, r * 0.58), (r * 0.86, r * 0.96)]]
    if kind == "bolt":                      # the storm's spine
        return [[(-r * 0.28, -r), (r * 0.42, -r * 0.18), (r * 0.02, -r * 0.18),
                 (r * 0.3, r), (-r * 0.44, r * 0.02), (-r * 0.02, r * 0.02), (-r * 0.28, -r)]]
    # weave: three strands crossing at the loom (a six-arm star)
    return [[(-r, -r * 0.55), (r, r * 0.55)],
            [(-r, r * 0.55), (r, -r * 0.55)],
            [(-r * 0.95, 0), (r * 0.95, 0)]]


def draw_mark(layer: Image.Image, kind: str, centre: tuple[float, float], size: float) -> None:
    """Halo first, then the accent: a mark that reads over any tint."""
    draw = ImageDraw.Draw(layer)
    r = size / 2.0
    paths = [[(centre[0] + x, centre[1] + y) for (x, y) in path]
             for path in _mark_path(kind, r)]
    closed = kind in ("kite", "bolt")
    for width, colour in ((max(6, int(size * 0.20)), INK), (max(3, int(size * 0.10)), ACCENT)):
        for path in paths:
            draw.line(path, fill=colour + (255,), width=width, joint="curve")
            if closed:
                draw.polygon(path, fill=colour + (255,))


# --------------------------------------------------------------------- compose
def compose(rec: dict, mark_on: bool = False) -> tuple[Image.Image, dict]:
    tris = triangles(ROOT / rec["model"].replace("res://", "game/"))
    mask, extent = plan_mask(tris)

    # A soft vertical gradient in the record's own tint: lit from the leading edge.
    tint = np.array(rec["tint"], dtype="f4")
    top = np.clip(tint * 1.30 + 0.06, 0, 1)
    bottom = np.clip(tint * 0.52, 0, 1)
    ramp = np.linspace(0.0, 1.0, WORK, dtype="f4")[:, None]
    field = top[None, :] * (1 - ramp) + bottom[None, :] * ramp
    body = Image.fromarray((np.repeat(field[:, None, :], WORK, axis=1) * 255).astype("u1"), "RGB")

    # A sheen across the middle third keeps a flat plan from reading as a slab.
    sheen = Image.new("L", (WORK, WORK), 0)
    ImageDraw.Draw(sheen).ellipse(
        (WORK * 0.10, WORK * 0.28, WORK * 0.90, WORK * 0.62), fill=54)
    sheen = sheen.filter(ImageFilter.GaussianBlur(WORK * 0.05))
    body = Image.composite(Image.new("RGB", (WORK, WORK), (255, 255, 255)), body, sheen.point(lambda v: v // 3))

    art = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
    art.paste(body, (0, 0), mask)

    # Ink outline: the pack's dark edge, grown from the silhouette itself.
    grown = mask.filter(ImageFilter.MaxFilter(9))
    ring = Image.fromarray(np.where((np.array(grown) > 0) & (np.array(mask) == 0), 255, 0).astype("u1"), "L")
    art.paste(Image.new("RGBA", (WORK, WORK), INK + (255,)), (0, 0), ring)

    # The MARK was the identity carrier while all six bodies shared one plan.
    # They do not any more (six silhouettes, six aspects -- test_glider_equip
    # leg A), so the plan is the identity and the emblem only covers it. It is
    # opt-in now (`--mark`), kept for a future family whose bodies are alike.
    box = mask.getbbox() or (0, 0, WORK, WORK)
    if mark_on:
        centre = ((box[0] + box[2]) / 2.0, (box[1] + box[3]) / 2.0)
        mark = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
        draw_mark(mark, rec["mark"], centre,
                  max((box[3] - box[1]) * 0.98, (box[2] - box[0]) * 0.34))
        art = Image.alpha_composite(art, mark)

    art = art.crop(box)
    stats = {
        "id": rec["id"],
        "span_m": round(extent[0], 3),
        "chord_m": round(extent[1], 3),
        "aspect": round(extent[0] / max(extent[1], 1e-6), 2),
        "record_span_m": rec["span_m"],
        "tint": "#%02x%02x%02x" % tuple(int(round(c * 255)) for c in rec["tint"]),
    }
    return art, stats


def to_icon(art: Image.Image, size: int = ICON_SIZE, fill: float = FILL) -> Image.Image:
    """Premultiplied LANCZOS resize onto a transparent square (no halo)."""
    w, h = art.size
    target = max(2, int(round(size * fill)))
    scale = target / max(w, h)
    small = art.convert("RGBa").resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    small = small.convert("RGBA")
    canvas.paste(small, ((size - small.size[0]) // 2, (size - small.size[1]) // 2))
    return canvas


def colours(im: Image.Image) -> int:
    return len({px for px in im.getdata() if px[3] > 200})


# ----------------------------------------------------------------------- sheet
def sheet(rows: list[dict], out: Path, tile: int = 192) -> Path:
    """The receipt: every icon at 2x with its name, span and plan."""
    pad, label, strip = 18, 34, 76
    cols = 3
    rows_n = (len(rows) + cols - 1) // cols
    W = cols * (tile + pad) + pad
    H = rows_n * (tile + label + pad) + pad + strip
    canvas = Image.new("RGBA", (W, H), (24, 27, 34, 255))
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
    except OSError:
        font = ImageFont.load_default()
    for i, row in enumerate(rows):
        cx = pad + (i % cols) * (tile + pad)
        cy = pad + (i // cols) * (tile + label + pad)
        draw.rounded_rectangle((cx, cy, cx + tile, cy + tile), 14, fill=(38, 42, 52, 255))
        icon = row["icon"].resize((tile, tile), Image.LANCZOS)
        canvas.alpha_composite(icon, (cx, cy))
        draw.text((cx + 2, cy + tile + 8), row["name"], font=font, fill=(226, 230, 238, 255))
        draw.text((cx + 2, cy + tile + 8 + 16), "%s  %s" % (row["mark"], row["id"].replace("glider_", "")),
                  font=font, fill=(150, 158, 172, 255))
    # The strip is the readability proof: the same six icons at the bag's own
    # 48 px, side by side, which is where "one wing from another" has to hold.
    sy = H - strip + 10
    draw.text((pad + 2, sy), "at UI size (48 px)", font=font, fill=(150, 158, 172, 255))
    for i, row in enumerate(rows):
        small = row["icon"].resize((48, 48), Image.LANCZOS)
        canvas.alpha_composite(small, (pad + 120 + i * 58, sy - 6))
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out, "PNG")
    return out


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Mint one icon per glider record.")
    ap.add_argument("--only", nargs="+", default=None, help="record ids to mint")
    ap.add_argument("--sheet", default=None, help="write a labelled receipt sheet PNG")
    ap.add_argument("--mark", action="store_true",
                    help="stamp each wing's emblem over its plan (the six bodies differ now)")
    args = ap.parse_args(argv)

    ICON_DIR.mkdir(parents=True, exist_ok=True)
    rows: list[dict] = []
    for rec in records(args.only):
        art, stats = compose(rec, mark_on=args.mark)
        icon = to_icon(art)
        name = rec["id"].replace("glider_", "") + ".png"
        icon.save(ICON_DIR / name, "PNG", optimize=True)
        rows.append({"name": rec["name"], "mark": rec["mark"], "id": rec["id"], "icon": icon})
        print("%-24s -> icons/mounts/%-20s %2dpx colours=%3d plan=%.2fx%.2fm aspect=%.2f tint=%s (record span %.3fm)" % (
            rec["id"], name, ICON_SIZE, colours(icon), stats["span_m"], stats["chord_m"],
            stats["aspect"], stats["tint"], stats["record_span_m"]))
    if not rows:
        print("no glider records matched", file=sys.stderr)
        return 1
    if args.sheet:
        path = sheet(rows, Path(args.sheet))
        print("sheet -> %s" % path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
