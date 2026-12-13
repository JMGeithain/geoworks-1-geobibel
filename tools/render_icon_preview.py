#!/usr/bin/env python3
"""Icon-Vorschau aus icon.txt auf hellem, dunklem und Schachbrett-Grund.

Die '.'-Pixel der Icon-Grafik sind transparent (Maske im Moniker);
die drei Hintergruende machen das sichtbar.
"""
from PIL import Image, ImageDraw, ImageFont
from pathlib import Path

PALETTE = {
    ".": (0, 0, 0, 0), "k": (0, 0, 0, 255), "b": (0, 0, 170, 255),
    "d": (0, 170, 0, 255), "c": (0, 170, 170, 255),
    "R": (170, 0, 0, 255), "m": (170, 0, 170, 255),
    "o": (170, 85, 0, 255), "l": (170, 170, 170, 255),
    "g": (85, 85, 85, 255), "B": (85, 85, 255, 255),
    "G": (85, 255, 85, 255), "C": (85, 255, 255, 255),
    "r": (255, 85, 85, 255), "M": (255, 85, 255, 255),
    "y": (255, 255, 85, 255), "w": (255, 255, 255, 255),
}
ROOT = Path(__file__).resolve().parent.parent


def main():
    rows = [r for r in (ROOT / "icon.txt").read_text().splitlines() if r]
    icon = Image.new("RGBA", (len(rows[0]), len(rows)))
    icon.putdata([PALETTE[c] for row in rows for c in row])
    icon = icon.resize((256, 160), Image.Resampling.NEAREST)
    out = Image.new("RGB", (840, 240), (240, 240, 240))
    d = ImageDraw.Draw(out)
    panels = [(10, (245, 245, 245), "hell"), (290, (35, 35, 40), "dunkel"),
              (570, None, "transparent")]
    try:
        font = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 20)
    except OSError:
        font = ImageFont.load_default()
    for x, bg, label in panels:
        if bg is None:
            for yy in range(10, 190, 20):
                for xx in range(x, x + 260, 20):
                    col = (205, 205, 205) if ((xx + yy) // 20) % 2 else (150, 150, 150)
                    d.rectangle((xx, yy, xx + 19, yy + 19), fill=col)
        else:
            d.rectangle((x, 10, x + 259, 189), fill=bg)
        out.paste(icon, (x + 2, 20), icon)
        d.text((x + 8, 202), label, font=font, fill=(20, 20, 20))
    out.save(ROOT / "icon-preview.png")
    print(ROOT / "icon-preview.png", out.size)


if __name__ == "__main__":
    main()
