#!/usr/bin/env python3
"""Layout-Simulation (kein Screenshot): Johannes 1 zweispaltig/einspaltig."""
import struct, sys, textwrap
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
sys.path.insert(0, str(Path(__file__).parent))
from build_bibel_dat import lz77_decompress
ROOT = Path(__file__).resolve().parent.parent
d = (ROOT / "BIBEL.DAT").read_bytes()
def chapter(g, t):
    o, c, r = struct.unpack("<IHH", d[214 + 8 * (g * 2 + t):214 + 8 * (g * 2 + t) + 8])
    return lz77_decompress(d[o:o+c], r).decode("mac_roman").split("\n")
L, E = chapter(997, 0), chapter(997, 1)
def font(s):
    try: return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", s)
    except OSError: return ImageFont.load_default()
def render(w, h, cols, name):
    img = Image.new("RGB", (w, h), "white"); dr = ImageDraw.Draw(img)
    dr.rectangle((2, 2, w-3, h-3), outline=(85,85,85))
    dr.text((10, 6), "Johannes  1", font=font(20 if cols==2 else 16), fill=(170,0,0))
    dr.text((w-90, 10), "GeoBibel", font=font(13), fill=(85,85,85))
    y = 38
    if cols == 2:
        dr.text((10, y), "Luther 1912", font=font(13), fill="black")
        dr.text((w//2+8, y), "Elberfelder 1905", font=font(13), fill="black")
        dr.line((w//2, y, w//2, h-105), fill=(85,85,85)); y += 22
        for i in range(5):
            rows = []
            for col, txt in enumerate((L[i], E[i])):
                lines = textwrap.wrap(txt, 34)
                rows.append(len(lines))
                x = 28 if col == 0 else w//2 + 28
                dr.text((x-18, y), str(i+1), font=font(14), fill=(170,0,0))
                for j, ln in enumerate(lines):
                    dr.text((x, y + j*17), ln, font=font(14), fill="black")
            y += max(rows)*17 + 8
    else:
        dr.text((10, y), "Luther 1912", font=font(12), fill="black"); y += 20
        for i in range(4):
            lines = textwrap.wrap(L[i], 42)
            dr.text((10, y), str(i+1), font=font(13), fill=(170,0,0))
            for j, ln in enumerate(lines):
                dr.text((28, y + j*16), ln, font=font(13), fill="black")
            y += len(lines)*16 + 7
    dr.text((10, h-92), "Stelle eingeben, z. B. Joh 3,16 - Tab: Wortsuche", font=font(11), fill="black")
    dr.rectangle((10, h-72, w-11, h-48), outline="black")
    dr.text((14, h-67), "Stelle: _", font=font(13), fill=(170,0,0))
    labels = ["Buch", "< Kap", "Kap >", "Stelle", "Wort", "Spalten"]
    bw = (w - 50) // 6
    for i, lab in enumerate(labels):
        x = 10 + i*(bw+6)
        dr.rectangle((x, h-40, x+bw, h-10), fill=(255,255,85) if lab=="Stelle" else (170,170,170), outline="black")
        dr.text((x+6, h-33), lab, font=font(12), fill="black")
    img.save(ROOT / name); print(name, img.size)
render(640, 460, 2, "preview-640.png")
render(320, 360, 1, "preview-320.png")
