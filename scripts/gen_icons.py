#!/usr/bin/env python3
"""Generate the catalog's placeholder icons.

Every icon_path a declaration names -- in game/data/**/*.tres AND in the
GDScript that composes its own vocabulary -- but the pngs never existed:
an aspirational law. This script MINTS the files for real so the path law
becomes honest: scan every `icon_path` / `"icon":` literal in the tree,
add the names that are composed at runtime from an enum, derive a
deterministic silhouette per path (family color + shape motif + id-hash
jitter), and write a real RGBA PNG at the matching on-disk location under
game/ui/icons/, game/ui/textures/<family>/, or game/icons/.

`--check` writes nothing and exits non-zero if any referenced icon is
absent, so CI grades the vocabulary without minting.

No dependencies beyond Python stdlib (zlib + struct for the PNG
chunks). Re-runs are idempotent: the deterministic math produces the
exact same bytes for the same path.

The icons are PLACEHOLDER art: silhouettes, not finished pixels. Real
art may replace them later; this script refuses to overwrite an
existing PNG unless --force.
"""

import hashlib
import re
import struct
import sys
import zlib
from pathlib import Path

GAME = Path(__file__).resolve().parent.parent / "game"
SIZE = 32
FORCE = "--force" in sys.argv
# --check never writes: it reports the residue (referenced, absent) and exits
# non-zero, so CI grades the icon vocabulary without minting anything.
CHECK = "--check" in sys.argv

FAMILY_COLORS = {
    "achievements": (200, 170, 40),
    "ankh": (240, 220, 140),
    "buffs": (120, 210, 130),
    "currency": (230, 200, 80),
    "furnishings": (170, 130, 90),
    "houses": (176, 138, 96),
    "enemies": (170, 60, 160),
    "events": (150, 110, 230),
    "factions": (110, 130, 240),
    "items": (180, 180, 190),
    "landmarks": (120, 170, 200),
    "mounts": (200, 120, 60),
    "portals": (130, 80, 220),
    "quests": (230, 190, 90),
    "resources": (150, 130, 100),
    "species": (90, 190, 230),
    "status": (220, 80, 60),
    "vehicles": (110, 140, 200),
    "waypoint": (240, 200, 100),
    "classes": (120, 160, 220),
    # UI chrome: panel/container buttons, effect marks, target-frame roles.
    "icons": (150, 170, 200),
    "effects": (120, 210, 130),
}
DEFAULT_COLOR = (170, 170, 170)


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


_ABS_SIGNED = [min(i, 256 - i) for i in range(256)]


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _filter_row(cur: bytes, prev: bytes, bpp: int) -> bytes:
    """Pick the PNG scanline filter with the smallest signed-byte sum.

    Same pixels, smaller IDAT: the noisy terrain tiles compress well under
    Up/Paeth because neighbouring rows and pixels correlate. Filter 0 (None)
    is the fallback the plain writer used for every row.
    """
    n = len(cur)
    best_type = 0
    best = bytes(cur)
    best_score = sum(_ABS_SIGNED[b] for b in cur)
    for ftype in (1, 2, 3, 4):
        out = bytearray(n)
        for i in range(n):
            left = cur[i - bpp] if i >= bpp else 0
            if ftype == 1:
                pred = left
            elif ftype == 2:
                pred = prev[i]
            elif ftype == 3:
                pred = (left + prev[i]) >> 1
            else:
                upleft = prev[i - bpp] if i >= bpp else 0
                pred = _paeth(left, prev[i], upleft)
            out[i] = (cur[i] - pred) & 0xFF
        score = sum(_ABS_SIGNED[b] for b in out)
        if score < best_score:
            best_score = score
            best_type = ftype
            best = bytes(out)
    return bytes([best_type]) + best


def write_png(path: Path, w: int, h: int, px: list, adaptive: bool = False) -> None:
    if adaptive:
        raw = bytearray()
        prev = bytes(w * 4)
        for y in range(h):
            cur = b"".join(struct.pack("BBBB", *px[y * w + x]) for x in range(w))
            raw += _filter_row(cur, prev, 4)
            prev = cur
        raw = bytes(raw)
    else:
        raw = b""
        for y in range(h):
            raw += b"\x00"
            for x in range(w):
                raw += struct.pack("BBBB", *px[y * w + x])
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", ihdr)
        + png_chunk(b"IDAT", zlib.compress(raw, 9))
        + png_chunk(b"IEND", b"")
    )


def hash01(name: str) -> float:
    return int(hashlib.sha256(name.encode()).hexdigest()[:8], 16) / 0xFFFFFFFF


def tint(base, name: str, amt: float = 0.14):
    """Deterministic hue jitter so same-family icons do not read as twins."""
    j = (hash01(name) - 0.5) * 2.0 * amt
    r = round(base[0] * (1 + j))
    g = round(base[1] * (1 - abs(j) * 0.5))
    b = round(base[2] * (1 - j))
    return (max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))


# --- shape predicates: (x, y) in [0,32) -> coverage 0..1 -------------
def disc(x, y, cx=16, cy=16, r=11.0, ring=False):
    d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
    if ring:
        return 1.0 if abs(d - r) < 2.5 else 0.0
    return 1.0 if d <= r else 0.0


def diamond(x, y, r=13.0):
    return 1.0 if abs(x - 16) + abs(y - 16) <= r else 0.0


def square(x, y, half=10.0, rr=4.0):
    dx = abs(x - 16) - (half - rr)
    dy = abs(y - 16) - (half - rr)
    if dx <= 0 or dy <= 0:
        return 1.0 if abs(x - 16) <= half and abs(y - 16) <= half else 0.0
    return 1.0 if (dx * dx + dy * dy) <= rr * rr else 0.0


def blade(x, y):
    """A sword on the anti-diagonal: blade, crossguard, pommel.

    The old version tested a band on two rotated axes whose ranges never
    overlapped for a point inside the 32 px tile, so every sword/dagger/spear/
    axe placeholder was a fully transparent PNG -- a blank icon that still
    passed every path check. `test_icon_paths` now counts the ink.
    """
    if abs((x + y) - 31) / 1.4142 <= 2.2 and 9 <= x <= 25 and 6 <= y <= 22:
        return 1.0
    if abs((x - y) + 9) <= 1.6 and 5 <= x <= 16 and 14 <= y <= 24:
        return 1.0
    if (x - 8) ** 2 + (y - 24) ** 2 <= 5.0:
        return 1.0
    return 0.0


def flask(x, y):
    if disc(x, y, cx=16, cy=18, r=8.0):
        return 1.0
    if abs(x - 16) <= 3 and 8 <= y <= 12:
        return 1.0
    return 0.0


def trophy(x, y):
    if disc(x, y, ring=True, r=9.0) or disc(x, y, r=5.0):
        return 1.0
    if 24 <= y <= 28 and abs(x - 16) <= 6:
        return 1.0
    return 0.0


def chevron(x, y):
    if abs(y - 16) <= 7 and abs(x - 16) <= 11:
        return 1.0 if abs(x - 16) * 0.6 >= abs(y - 16) else 0.0
    return 0.0


def arch(x, y):
    if disc(x, y, cx=16, cy=20, r=11.0) and y >= 20:
        return 1.0
    if 8 <= y <= 20 and abs(x - 16) <= 2:
        return 1.0
    return 0.0


def bolt(x, y):
    """A lightning bolt: the "this cast can be interrupted" mark."""
    if 10 <= y <= 13 and 14 <= x <= 22:
        return 1.0
    if 13 <= y <= 18 and 12 <= x <= 20:
        return 1.0
    if 18 <= y <= 22 and 10 <= x <= 17:
        return 1.0
    return 0.0


def shield(x, y):
    """A shield: flat shoulders, tapering to a point."""
    if 8 <= y <= 17 and 8 <= x <= 24:
        return 1.0
    if 17 < y <= 24:
        half = 8.0 * (24 - y) / 7.0 + 1.0
        return 1.0 if abs(x - 16) <= half else 0.0
    return 0.0


def plus(x, y):
    """A cross: the healer's mark."""
    if abs(x - 16) <= 4 and 6 <= y <= 26:
        return 1.0
    if abs(y - 16) <= 4 and 6 <= x <= 26:
        return 1.0
    return 0.0


def crossed(x, y):
    """Two blades crossing: hostile."""
    u = abs((x - 16) + (y - 16))
    v = abs((x - 16) - (y - 16))
    return 1.0 if (u <= 3 or v <= 3) and abs(x - 16) <= 11 and abs(y - 16) <= 11 else 0.0


def two_discs(x, y):
    """Two overlapping dots: an ally, a bond."""
    return 1.0 if disc(x, y, cx=11, cy=16, r=7.5) or disc(x, y, cx=21, cy=16, r=7.5) else 0.0


def arrows(x, y):
    """Two opposed arrows: trade, exchange."""
    if abs(y - 11) <= 2 and 8 <= x <= 22:
        return 1.0
    if abs(y - 21) <= 2 and 10 <= x <= 24:
        return 1.0
    if abs(x - 24) <= 4 and 6 <= y <= 16:
        return 1.0 if abs(y - 11) <= 5 - abs(x - 24) else 0.0
    if abs(x - 8) <= 4 and 16 <= y <= 26:
        return 1.0 if abs(y - 21) <= 5 - abs(x - 8) else 0.0
    return 0.0


def tag(x, y):
    """A price tag: a rotated square with a hole in the corner."""
    d = abs(x - 16) + abs(y - 16)
    if 4 <= d <= 12 and not (abs(x - 10) + abs(y - 10) <= 2):
        return 1.0
    return 0.0


def chest(x, y):
    """A strongbox: lid, body, latch."""
    if 9 <= y <= 12 and 6 <= x <= 26:
        return 1.0
    if 12 < y <= 24 and (6 <= x <= 8 or 24 <= x <= 26):
        return 1.0
    if 12 < y <= 24 and 6 <= x <= 26 and y in (12, 24):
        return 1.0
    if 15 <= y <= 20 and 14 <= x <= 18:
        return 1.0
    return 0.0


def bag(x, y):
    """A satchel: body plus a handle arc."""
    if 12 <= y <= 26 and 7 <= x <= 25:
        return 1.0
    if 6 <= y <= 12 and 12 <= x <= 20 and (y <= 8 or x in (12, 20)):
        return 1.0
    return 0.0


def chevron_up_ring(x, y):
    """Up-chevron in a ring: a buff."""
    if disc(x, y, r=13.0, ring=True):
        return 1.0
    if abs(x - 16) <= 7 and 10 <= y <= 21:
        return 1.0 if abs(x - 16) <= (y - 10) else 0.0
    return 0.0


def chevron_down_ring(x, y):
    """Down-chevron in a ring: a debuff."""
    if disc(x, y, r=13.0, ring=True):
        return 1.0
    if abs(x - 16) <= 7 and 10 <= y <= 21:
        return 1.0 if abs(x - 16) <= (21 - y) else 0.0
    return 0.0


SHAPE_LADDER = (
    # The container / target-frame vocabulary. These come first because their
    # names also contain words the generic ladder below would claim
    # ("house_storage" is a strongbox, not a house; "mount_inventory" is a
    # horseshoe, not a bag).
    (("mount_inventory", "saddle"), bag),
    (("mount",), arch),
    (("interrupt",), bolt),
    (("role_tank", "tank"), shield),
    (("role_healer", "healer", "heal"), plus),
    (("role_dps", "dps"), blade),
    # "debuff" contains "buff", so the down-chevron must be tested first.
    (("debuff",), chevron_down_ring),
    (("buff",), chevron_up_ring),
    (("hostile", "enemy"), crossed),
    (("friendly", "ally"), two_discs),
    (("neutral",), lambda x, y: disc(x, y, ring=True)),
    (("trade", "exchange"), arrows),
    (("shop", "vendor", "market"), tag),
    (("bank", "vault", "storage", "strongbox"), chest),
    (("loot",), lambda x, y: disc(x, y, ring=True)),
    (("inventory", "bag", "satchel"), bag),
    (("equipment", "gear"), square),
    (("potion", "vial", "brew", "elixir", "tea", "draught"), flask),
    (("sword", "dagger", "spear", "axe"), blade),
    (("ore", "stone", "ingot", "timber", "scrap", "slag"), diamond),
    (("kelp", "pearl", "shell", "reed", "fiber"), lambda x, y: disc(x, y, r=10.0)),
    (
        ("helm", "boots", "legs", "gloves", "belt", "mail", "shield", "cloak"),
        square,
    ),
    (("coin", "sigil", "shard", "scrip", "favor", "gold", "gem"), lambda x, y: disc(x, y, ring=True)),
    (("bow", "staff"), chevron),
    (("quest", "writ", "seal", "collect", "hunter", "blood", "boss", "wolf",
      "wreck", "arena", "awaken", "herb", "explor"), trophy),
    (("mount", "gullwing", "pacer", "runner", "storm"), arch),
    (("house", "claim", "cottage", "hall"), arch),
    (("forge", "anvil", "workbench", "fireplace", "cauldron"), square),
)


def pick_shape(name: str):
    for keywords, shape in SHAPE_LADDER:
        for kw in keywords:
            if kw in name:
                return shape
    return diamond


MINTABLE = ("res://icons/", "res://ui/icons/", "res://ui/textures/")


def family_for(rel: str) -> str:
    """The family is the file's own directory, when that directory has a colour."""
    parts = rel.rsplit("/", 2)
    sub = parts[1] if len(parts) >= 3 else "items"
    return sub if sub in FAMILY_COLORS else "items"


def make_icon(path_str: str):
    if not path_str.startswith(MINTABLE):
        return None
    rel = path_str[len("res://") :]
    name = rel.rsplit("/", 1)[-1][:-4]
    col = tint(FAMILY_COLORS[family_for(rel)], path_str)
    shape = pick_shape(name)
    px = []
    for y in range(SIZE):
        for x in range(SIZE):
            a = shape(x, y)
            if a <= 0.0:
                on_edge = x in (0, 31) or y in (0, 31)
                px.append((20, 22, 26, 255) if on_edge else (0, 0, 0, 0))
            else:
                # Soft 1px edge: darker on the boundary row/column.
                edge = 0.62 if x in (0, 30, 31) or y in (0, 30, 31) else 1.0
                shear = 1.0 - 0.05 * abs(y - 16) / 16.0
                j = (hash01(name) - 0.5) * 2.0 * 0.06
                px.append(
                    (
                        max(0, min(255, round(col[0] * edge * shear * (1 + j * 0.4)))),
                        max(0, min(255, round(col[1] * edge * shear))),
                        max(0, min(255, round(col[2] * edge * shear * (1 - j * 0.4)))),
                        255,
                    )
                )
    write_png(GAME / rel, SIZE, SIZE, px, adaptive=True)
    return rel


# Paths composed at RUNTIME from an enum, so no literal exists to scan. Each
# family is (directory, names): the names are the vocabulary the consumer can
# actually ask for, so they are minted whether or not a call site spells them.
RUNTIME_COMPOSED = (
    ("ui/textures/factions", ("hostile", "friendly", "neutral")),
    ("ui/textures/effects", ("buff_default", "debuff_default")),
)

ICON_LITERAL = re.compile(r'"(res://[^"]*\.png)"')


def referenced_paths() -> set:
    """Every icon a declaration names, from .tres AND .gd.

    Two blind spots this closes: the container buttons and the target frame
    declare their icons in GDScript (never scanned when this only read .tres),
    and some of them pass the path as an inline argument rather than an
    `icon_path =` assignment (so a key-based scan still missed them). Either
    way the png was never minted and the resolver served its grey fallback.
    """
    paths: set = set()
    for source in list(GAME.rglob("*.tres")) + list(GAME.rglob("*.gd")):
        # A test may name a path on purpose (a missing-icon fixture), so tests
        # are not part of the shipped vocabulary -- same rule as test_icon_paths.
        if "tests" in source.parts:
            continue
        text = "".join(source.read_text(errors="ignore"))
        for m in ICON_LITERAL.finditer(text):
            p = m.group(1)
            if "%s" not in p:
                paths.add(p)
    for directory, names in RUNTIME_COMPOSED:
        for name in names:
            paths.add("res://%s/%s.png" % (directory, name))
    return paths


def main() -> None:
    paths = referenced_paths()
    written, kept, blocked = 0, 0, []
    for p in sorted(paths):
        f = GAME / p[len("res://") :]
        if f.exists() and not FORCE:
            kept += 1
            continue
        if CHECK:
            # --check never writes: the residue below is the whole verdict.
            continue
        if make_icon(p) is None:
            blocked.append(p)
            continue
        written += 1
    residue = [p for p in sorted(paths) if not (GAME / p[len("res://") :]).exists()]
    print(
        f"gen_icons: {len(paths)} referenced, {written} mints, {kept} kept, "
        f"residue {len(residue)}"
    )
    for m in residue:
        print("  MISSING:", m)
    for m in blocked:
        print("  UNMINTABLE:", m)
    return 0 if not residue else 1


if __name__ == "__main__":
    sys.exit(main())
