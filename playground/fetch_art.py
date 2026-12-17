#!/usr/bin/env python3
"""Download the Blizzard art the playground draws into playground/art/ (git-ignored; the images are Blizzard's).

    python3 playground/fetch_art.py        # from the repo root; safe to re-run, existing files are kept

- art/icons/<name>.jpg      item and spell icons named in the addon source and in data/icons.lua (wow.zamimg.com, 56 px)
- art/tex/<path>.png        the tiled backgrounds, the nav's Shopping list icon and the AH panel's side tab frame (Gethe/wow-ui-textures, forever), lowercase path under Interface
- art/addon/cog.png         the addon's own Media/Cog.tga converted (needs Pillow)

app.js falls back to its drawn stand-ins for anything that is missing.
"""
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "playground" / "art"
ADDON = ROOT / "ForeverAuctionatorLedger"
TEXTURES = [  # what texStyle in wow/render.lua draws as "slate", the nav's Shopping list icon ("tracking"), the side tab frame ("tex")
    "FrameGeneral\\UI-Background-Rock",
    "FrameGeneral\\UI-Background-Marble",
    "DialogFrame\\UI-DialogBox-Background",
    "DialogFrame\\UI-DialogBox-Background-Dark",
    "MINIMAP\\TRACKING\\Auctioneer",
    "SPELLBOOK\\SpellBook-SkillLineTab",
    "Glues\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES",
]
TEX_URL = "https://raw.githubusercontent.com/Gethe/wow-ui-textures/forever/{}.PNG"
ICON_URL = "https://wow.zamimg.com/images/wow/icons/large/{}.jpg"


def fetch(url, dest):
    if dest.exists():
        return True
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "ahl-playground"}), timeout=20) as r:
            data = r.read()
    except Exception as e:  # missing art is not fatal: the stand-in draws
        print(f"  missing {url} ({e})")
        return False
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)
    return True


def icon_names():
    names = set()
    for p in ADDON.rglob("*.lua"):
        names.update(m.lower() for m in re.findall(r'Interface\\\\Icons\\\\([A-Za-z0-9_]+)', p.read_text(encoding="utf-8", errors="ignore")))
    names.update(re.findall(r'"([a-z0-9_]+)",?\s*$', (ROOT / "playground/data/icons.lua").read_text(), re.M))
    return sorted(names)


def main():
    ok = total = 0
    for t in TEXTURES:
        total += 1
        ok += fetch(TEX_URL.format(t.replace("\\", "/")), ART / "tex" / (t.replace("\\", "/").lower() + ".png"))
    for n in icon_names():
        total += 1
        ok += fetch(ICON_URL.format(n), ART / "icons" / (n + ".jpg"))
    try:
        from PIL import Image
        for n in ("Cog",):
            dest = ART / "addon" / (n.lower() + ".png")
            dest.parent.mkdir(parents=True, exist_ok=True)
            Image.open(ADDON / "Media" / (n + ".tga")).save(dest)
    except ImportError:
        print("  Pillow missing: Cog keeps its stand-in (pip install pillow)")
    print(f"{ok}/{total} downloaded or present in {ART}")
    return 0 if ok == total else 1


if __name__ == "__main__":
    sys.exit(main())
