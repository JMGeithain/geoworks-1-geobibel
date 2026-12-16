#!/usr/bin/env python3
"""Statischer Check der NASM-Quelle ohne SDK-Ausführung.

Prüft: definierte vs. referenzierte Labels, doppelte Labels,
80186+-Instruktionen (Ziel ist 8086) und die DGROUP-Belegung.
Ersetzt weder NASM noch den SDK-Build.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
src = (ROOT / "geobibel.nasm").read_text(encoding="utf-8")
lines = src.splitlines()

defined = {}
current_global = None
errors = []
for nr, line in enumerate(lines, 1):
    code = line.split(";")[0].rstrip()
    m = re.match(r"^([A-Za-z_][\w]*):", code)
    if m:
        current_global = m.group(1)
        if current_global in defined:
            errors.append(f"Zeile {nr}: Label {current_global} doppelt")
        defined[current_global] = nr
        continue
    m = re.match(r"^\s*(\.[\w]+):", code)
    if m and current_global:
        name = current_global + m.group(1)
        if name in defined:
            errors.append(f"Zeile {nr}: Label {name} doppelt")
        defined[name] = nr

current_global = None
for nr, line in enumerate(lines, 1):
    code = line.split(";")[0].rstrip()
    m = re.match(r"^([A-Za-z_][\w]*):", code)
    if m:
        current_global = m.group(1)
    for target in re.findall(r"\b(?:call|jmp|je|jne|jz|jnz|jb|jae|ja|jbe|jc|jnc)\s+(\.?[A-Za-z_][\w]*)", code):
        name = current_global + target if target.startswith(".") else target
        if name not in defined:
            errors.append(f"Zeile {nr}: Sprungziel {target} nicht definiert")

for nr, line in enumerate(lines, 1):
    code = line.split(";")[0]
    if re.search(r"\bpush\s+(word|byte)\s+-?\d", code):
        errors.append(f"Zeile {nr}: push imm ist kein 8086-Befehl")
    if re.search(r"\b(shl|shr|sar|rol|ror)\s+\w+,\s*[2-9]\b", code):
        errors.append(f"Zeile {nr}: Shift mit Immediate >1 ist kein 8086-Befehl")
    if re.search(r"\b(pusha|popa|^\s*enter\b|leave|movzx|movsx|imul\s+\w+,\s*\w+,\s*-?\d)", code):
        errors.append(f"Zeile {nr}: Instruktion nicht auf 8086 verfügbar")

# DGROUP-Belegung aus den ST_-Defines lesen
offsets = {}
for name, value in re.findall(r"%define\s+(ST_\w+)\s+0x([0-9a-fA-F]+)", src):
    offsets[name] = int(value, 16)
if offsets:
    lo, hi = min(offsets.values()), max(offsets.values())
    if lo < 0x88 or hi > 0xFF:
        errors.append(f"DGROUP-Belegung {lo:#x}..{hi:#x} außerhalb 088h..0FFh")

# Nur dokumentierte Kernel-Ordinale?
documented = {0, 2, 5, 6, 211, 212, 330, 336, 355, 359, 366, 440, 446, 447, 489}
used = {int(n) for n in re.findall(r"KCALL\s+(\d+)", src)}
undocumented = used - documented
if undocumented:
    errors.append(f"Nicht dokumentierte KCALL-Ordinale: {sorted(undocumented)}")

# Systemschrift Berkeley statt eigener Pixel-Schrift?
if "0x0202" not in src:
    errors.append("Berkeley Font-ID 0202h fehlt")
for ordinal in (330, 359, 366):
    if ordinal not in used:
        errors.append(f"Systemschrift-Ordinal {ordinal} wird nicht benutzt")
if "glyphs:" in src:
    errors.append("Eigene 5x7-Glyphentabelle noch vorhanden")
# GeoBibel-Kern vorhanden?
for needle in ("search_word", "parse_stelle", "draw_books", "draw_hits",
               "lz77_decompress", "book_table", "G1_METHOD 0x007b",
               "G1_METHOD 0x00c3"):
    if needle not in src:
        errors.append(f"GeoBibel: {needle} fehlt")
if src.count("db ") < 66:
    errors.append("Buchtabelle unvollstaendig")
import os
if any(f.endswith(".bib") for f in os.listdir(ROOT)):
    errors.append(".bib-Datei darf nicht im Projekt liegen")

# Dateizugriff: DOS INT 21h ohne Seek, kein GEOS FileOpen/FileRead/FilePos
# kein DOS-Seek, keine gecachte Buchtabelle/Index, DOCUMENT\\BIBEL zuerst
undocumented = used - documented
if undocumented:
    errors.append(f"Nicht dokumentierte KCALL-Ordinale: {sorted(undocumented)}")
for ordinal in (52, 54, 58, 60):
    if ordinal in used:
        errors.append(f"GEOS-Dateizugriff Ordinal {ordinal} vorhanden "
                      "(Systemdialog/Kernel-Absturz, s. TESTBERICHT)")
if "0x4200" in src:
    errors.append("DOS-Seek vorhanden (falsche Position auf echtem System)")
paths = re.findall(r'path[0-9]+: db "([^"]+)"', src)
if not paths or "DOCUMENT" not in paths[0]:
    errors.append(f"DOCUMENT\\BIBEL-Pfad muss zuerst kommen: {paths[:1]}")
for needle in ("book_meta", "read_record_header", "crc16_buf",
               "validate_text", "load_current_chapter"):
    if needle not in src:
        errors.append(f"Validierung/Transaktion fehlt: {needle}")
if "KCALL 60" in src:
    errors.append("FilePos noch vorhanden (Kernel-Absturz bei grossem Offset)")
if "SCR_BOOKTAB" in src or "BUF_INDEX" in src:
    errors.append("Gecachte Buchtabelle/Index noch vorhanden")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(f"OK: {len(defined)} Labels, KCALL-Ordinale {sorted(used)}, "
      f"DGROUP {min(offsets.values()):#x}..{max(offsets.values()):#x}")
