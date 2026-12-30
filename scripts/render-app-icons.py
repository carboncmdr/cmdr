#!/usr/bin/env python3
"""Render Cmdr app icon assets from Resources/AppIcon/*.svg.

Usage: python3 scripts/render-app-icons.py [--preview <path>]

Requires rsvg-convert and Pillow. Regenerates:
- Assets.xcassets/AppIcon.appiconset (light + dark)
- Assets.xcassets/AppIcon-{Debug,Nightly,RC}.appiconset (light + banner)
- Assets.xcassets/AppIcon{Light,Dark}.imageset (1024)
- AppIcon.icon/Assets/cmdr-icon-glyph.png
"""
import argparse
import os
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "Resources" / "AppIcon"
SIZES = [
    ("16.png", 16),
    ("16@2x.png", 32),
    ("32.png", 32),
    ("32@2x.png", 64),
    ("128.png", 128),
    ("128@2x.png", 256),
    ("256.png", 256),
    ("256@2x.png", 512),
    ("512.png", 512),
    ("512@2x.png", 1024),
]
BANNERS = {
    "Debug": ((255, 107, 0), "DEV"),
    "Nightly": ((140, 60, 220), "NIGHTLY"),
    "RC": ((40, 170, 95), "RC"),
}


def render(svg: Path, size: int) -> Image.Image:
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        out = tmp.name
    subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), str(svg), "-o", out],
        check=True,
    )
    im = Image.open(out).convert("RGBA")
    im.load()
    os.unlink(out)
    return im


def add_banner(base: Image.Image, color: tuple[int, int, int], label: str) -> Image.Image:
    img = base.copy()
    w, h = img.size
    band = max(1, int(h * 0.14))
    mask = base.split()[3].copy()
    draw = ImageDraw.Draw(img)
    draw.rectangle([0, h - band, w, h], fill=color + (255,))
    font_size = max(4, int(band * 0.72))
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", font_size)
    except OSError:
        font = ImageFont.load_default()
    try:
        bbox = draw.textbbox((0, 0), label, font=font)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        draw.text(
            ((w - tw) / 2 - bbox[0], h - band + (band - th) / 2 - bbox[1]),
            label,
            fill=(255, 255, 255, 255),
            font=font,
        )
    except Exception:
        draw.text((w * 0.25, h - band), label, fill=(255, 255, 255, 255))
    img.putalpha(mask)
    return img


def render_preview(master: dict[str, Image.Image], out: Path) -> None:
    sheet = Image.new("RGBA", (1200, 900), (245, 247, 250, 255))
    draw = ImageDraw.Draw(sheet)
    draw.rectangle([600, 0, 1200, 900], fill=(18, 20, 24, 255))
    sizes = [256, 128, 64, 32, 16]
    for mode, x0 in (("light", 40), ("dark", 640)):
        icon = master[mode]
        yy = 40
        for sz in sizes:
            sheet.alpha_composite(icon.resize((sz, sz), Image.LANCZOS), (x0, yy))
            if sz >= 64:
                yy += sz + 24
            else:
                yy += 28
    sheet.convert("RGB").save(out)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview")
    args = parser.parse_args()
    light_svg = SRC / "cmdr-icon-light.svg"
    dark_svg = SRC / "cmdr-icon-dark.svg"
    glyph_svg = SRC / "cmdr-icon-glyph.svg"
    assets = ROOT / "Assets.xcassets"

    master = {"light": render(light_svg, 1024), "dark": render(dark_svg, 1024)}

    appicon = assets / "AppIcon.appiconset"
    for name, size in SIZES:
        master["light"].resize((size, size), Image.LANCZOS).save(appicon / name)
        master["dark"].resize((size, size), Image.LANCZOS).save(
            appicon / name.replace(".png", "_dark.png")
        )

    master["light"].save(assets / "AppIconLight.imageset" / "AppIconLight.png")
    master["dark"].save(assets / "AppIconDark.imageset" / "AppIconDark.png")

    for channel, (color, label) in BANNERS.items():
        directory = assets / f"AppIcon-{channel}.appiconset"
        banner_master = add_banner(master["light"], color, label)
        for name, size in SIZES:
            banner_master.resize((size, size), Image.LANCZOS).save(directory / name)

    glyph = render(glyph_svg, 1024)
    glyph.save(ROOT / "AppIcon.icon" / "Assets" / "cmdr-icon-glyph.png")

    if args.preview:
        render_preview(master, Path(args.preview))
    print("rendered app icons from Resources/AppIcon")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
