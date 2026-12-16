#!/usr/bin/env python3
"""BIBEL.DAT fuer GeoBibel erzeugen.

Quellen (beide gemeinfrei / Public Domain):
  - Lutherbibel 1912, eBible.org USFM:  https://ebible.org/Scriptures/deu1912_usfm.zip
  - Elberfelder 1905, getBible.net JSON: https://api.getbible.net/v2/elberfelder1905.json

Aufruf:
  python3 tools/build_bibel_dat.py [--luther deu1912_usfm.zip]
                                   [--elberfelder elberfelder1905.json]
                                   [--out BIBEL.DAT] [--download]

Ohne --download werden die Dateien im Arbeitsverzeichnis bzw. unter den
angegebenen Pfaden erwartet. Mit --download werden sie geholt.

Format BIBEL.DAT Version 2 (little endian):
  Kopf 16 Byte: "GBIB", Version(1)=2, Buecher(1)=66, Kapitel gesamt(2),
                Index-Offset(4), Daten-Offset(4)
  Buchtabelle ab 16: 66 * (Kapitelzahl(1), erstes Kapitel(2))
                (nur fuer Werkzeuge; die App hat die Tabelle fest
                im Codesegment und traut keinem Cache)
  Index ab Index-Offset: 1189 Kapitel * 2 Uebersetzungen *
                (Offset(4), komprimierte Laenge(2), Rohlaenge(2))
                Offset zeigt auf den Datensatz-Kopf. Reihenfolge je
                Kapitel: Luther, Elberfelder.
  Daten: je Kapitel/Uebersetzung ein selbstbeschreibender Datensatz:
                Kopf 16 Byte: "GR", Version(1)=2, Uebersetzung(1),
                Buch(1, 0..65), Kapitel(1, 1..), Verszahl(1),
                reserviert(1)=0, komprimierte Laenge(2), Rohlaenge(2),
                CRC16-CCITT des Rohtexts(2), reserviert(2)=0;
                danach der LZ77-Strom. Rohtext: Verse durch 0x0A
                getrennt, GEOS-Zeichensatz (MacRoman-Bytewerte).
                Die App verifiziert Kopf, Laengen, Verszahl und CRC
                vor der Anzeige - falscher Text unter falscher
                Kopfzeile ist damit ausgeschlossen.
LZ77: Steuerbyte <128: Literalfolge Laenge Steuerbyte+1.
      Steuerbyte >=128: Match Laenge (Steuerbyte&0x0F)+3,
      Offset (((Steuerbyte>>4)&7)<<8 | naechstes Byte) + 1 (Fenster 2048).
"""
import argparse, io, json, re, struct, sys, urllib.request, zipfile
from pathlib import Path

LUTHER_URL = "https://ebible.org/Scriptures/deu1912_usfm.zip"
ELB_URL = "https://api.getbible.net/v2/elberfelder1905.json"

# Kanonische Reihenfolge (USFM-Codes), 66 Buecher
BOOK_CODES = (
    "GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST "
    "JOB PSA PRO ECC SNG ISA JER LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB "
    "ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH "
    "1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV").split()


def clean_usfm_text(s):
    s = re.sub(r"\\f\s.*?\\f\*", " ", s, flags=re.S)      # Fussnoten
    s = re.sub(r"\\x\s.*?\\x\*", " ", s, flags=re.S)      # Querverweise
    s = re.sub(r"\\w\s+([^|\\]*)(?:\|[^\\]*)?\\w\*", r"\1", s)  # Wort-Marker
    s = re.sub(r"\\\+?[a-zA-Z]+\d?\*?\s?", " ", s)       # uebrige Marker
    s = s.replace("~", " ")
    return re.sub(r"\s+", " ", s).strip()


def parse_usfm_book(text):
    """-> Liste von Kapiteln, jedes Kapitel Liste von Vers-Texten."""
    chapters = []
    cur_ch = None
    # In Kapitel-/Vers-Abschnitte zerlegen
    parts = re.split(r"\\(c|v)\s+(\d+)\s*", text)
    # parts: [vor, marker, nr, inhalt, marker, nr, inhalt, ...]
    for i in range(1, len(parts) - 2, 3):
        marker, nr, body = parts[i], int(parts[i + 1]), parts[i + 2]
        if marker == "c":
            while len(chapters) < nr:
                chapters.append([])
            cur_ch = chapters[nr - 1]
        elif marker == "v" and cur_ch is not None:
            while len(cur_ch) < nr:
                cur_ch.append("")
            cur_ch[nr - 1] = clean_usfm_text(body)
    return chapters


def load_luther(path):
    books = {}
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            m = re.search(r"-([A-Z0-9]{3})deu1912\.usfm$", name)
            if not m:
                continue
            books[m.group(1)] = parse_usfm_book(
                z.read(name).decode("utf-8", "replace"))
    missing = [c for c in BOOK_CODES if c not in books]
    if missing:
        raise SystemExit(f"Luther: fehlende Buecher {missing}")
    return [books[c] for c in BOOK_CODES]


def load_elberfelder(path):
    d = json.load(open(path, encoding="utf-8"))
    out = []
    for book in d["books"]:
        chapters = []
        for ch in book["chapters"]:
            verses = []
            for v in ch["verses"]:
                while len(verses) < v["verse"]:
                    verses.append("")
                verses[v["verse"] - 1] = re.sub(
                    r"\s+", " ", v["text"]).strip()
            chapters.append(verses)
        out.append(chapters)
    if len(out) != 66:
        raise SystemExit(f"Elberfelder: {len(out)} Buecher statt 66")
    return out


def lz77_compress(data, window=2048, max_match=18):
    out = bytearray()
    n = len(data)
    table = {}
    i = 0
    lit_start = 0

    def flush_literals(end):
        s = lit_start
        while s < end:
            run = min(128, end - s)
            out.append(run - 1)
            out.extend(data[s:s + run])
            s += run

    while i < n:
        best_len, best_off = 0, 0
        if i + 3 <= n:
            key = data[i:i + 3]
            for cand in reversed(table.get(key, [])[-24:]):
                off = i - cand
                if off > window or off <= 0:
                    continue
                length = 0
                while (length < max_match and i + length < n
                       and data[cand + length] == data[i + length]):
                    length += 1
                if length > best_len:
                    best_len, best_off = length, off
                    if length >= max_match:
                        break
        if best_len >= 3:
            flush_literals(i)
            o = best_off - 1
            out.append(0x80 | ((o >> 8) << 4) | (best_len - 3))
            out.append(o & 0xFF)
            for j in range(i, i + best_len):
                if j + 3 <= n:
                    table.setdefault(data[j:j + 3], []).append(j)
            i += best_len
            lit_start = i
        else:
            if i + 3 <= n:
                table.setdefault(data[i:i + 3], []).append(i)
            i += 1
    flush_literals(n)
    return bytes(out)


def lz77_decompress(data, raw_len):
    out = bytearray()
    i = 0
    while i < len(data) and len(out) < raw_len:
        ctrl = data[i]; i += 1
        if ctrl < 128:
            run = ctrl + 1
            out.extend(data[i:i + run]); i += run
        else:
            length = (ctrl & 0x0F) + 3
            off = (((ctrl >> 4) & 7) << 8 | data[i]) + 1; i += 1
            start = len(out) - off
            for k in range(length):
                out.append(out[start + k])
    return bytes(out)


def crc16(data, crc=0xFFFF):
    """CRC16-CCITT (Polynom 0x1021), wie in der App geprueft."""
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 \
                else (crc << 1) & 0xFFFF
    return crc


RECORD_HEADER_LEN = 16


def record_header(book, chap, trans, verses, comp_len, raw):
    """16-Byte-Datensatzkopf (Buch 0..65, Kapitel 1-basiert)."""
    return (b"GR" + bytes([2, trans, book, chap, min(len(verses), 255), 0])
            + struct.pack("<HHH", comp_len, len(raw), crc16(raw))
            + b"\x00\x00")


def parse_record(data, offset):
    """Datensatz an offset pruefen -> (kopf_dict, rohtext_bytes)."""
    hdr = data[offset:offset + RECORD_HEADER_LEN]
    if len(hdr) < RECORD_HEADER_LEN or hdr[:2] != b"GR" or hdr[2] != 2:
        raise ValueError("kein v2-Datensatzkopf")
    comp_len, raw_len, crc = struct.unpack("<HHH", hdr[8:14])
    comp = data[offset + RECORD_HEADER_LEN:
                offset + RECORD_HEADER_LEN + comp_len]
    if len(comp) != comp_len:
        raise ValueError("Datensatz abgeschnitten")
    raw = lz77_decompress(comp, raw_len)
    if len(raw) != raw_len or crc16(raw) != crc:
        raise ValueError("CRC/Laenge falsch")
    return ({"trans": hdr[3], "book": hdr[4], "chap": hdr[5],
             "verses": hdr[6], "comp_len": comp_len, "raw_len": raw_len},
            raw)


def chapter_bytes(verses):
    text = "\n".join(verses) + "\n"
    return text.encode("mac_roman", "replace")


def build(luther, elb, out_path):
    n_books = 66
    # Kapitelzahlen aus Luther (Kanon); Elberfelder ggf. auffuellen
    book_chapters = [len(luther[b]) for b in range(n_books)]
    total_ch = sum(book_chapters)
    header_len = 16
    booktab_off = header_len
    index_off = booktab_off + n_books * 3
    index_len = total_ch * 2 * 8
    data_off = index_off + index_len

    index = bytearray()
    data = bytearray()
    stats = {"raw": 0, "comp": 0, "verse_mismatch": 0, "chapters": total_ch}
    for b in range(n_books):
        for c in range(book_chapters[b]):
            for t, trans in enumerate((luther, elb)):
                verses = []
                if c < len(trans[b]):
                    verses = trans[b][c]
                raw = chapter_bytes(verses)
                comp = lz77_compress(raw)
                assert lz77_decompress(comp, len(raw)) == raw
                index += struct.pack("<IHH", data_off + len(data),
                                     len(comp), len(raw))
                data += record_header(b, c + 1, t, verses, len(comp), raw)
                data += comp
                stats["raw"] += len(raw); stats["comp"] += len(comp)
            lv = len(luther[b][c])
            ev = len(elb[b][c]) if c < len(elb[b]) else 0
            if lv != ev:
                stats["verse_mismatch"] += 1

    out = bytearray()
    out += b"GBIB" + bytes([2, n_books]) + struct.pack(
        "<HII", total_ch, index_off, data_off)
    first = 0
    for b in range(n_books):
        out += bytes([book_chapters[b]]) + struct.pack("<H", first)
        first += book_chapters[b]
    assert len(out) == index_off
    out += index
    assert len(out) == data_off
    out += data
    Path(out_path).write_bytes(out)
    stats["file"] = len(out)
    return stats


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--luther", default="deu1912_usfm.zip")
    ap.add_argument("--elberfelder", default="elberfelder1905.json")
    ap.add_argument("--out", default="BIBEL.DAT")
    ap.add_argument("--download", action="store_true")
    args = ap.parse_args()
    if args.download:
        for url, dst in ((LUTHER_URL, args.luther), (ELB_URL, args.elberfelder)):
            print("hole", url)
            urllib.request.urlretrieve(url, dst)
    luther = load_luther(args.luther)
    elb = load_elberfelder(args.elberfelder)
    stats = build(luther, elb, args.out)
    print(f"BIBEL.DAT: {stats['file']} Byte, {stats['chapters']} Kapitel, "
          f"Rohtext {stats['raw']} -> komprimiert {stats['comp']} Byte, "
          f"Kapitel mit abweichender Verszahl: {stats['verse_mismatch']}")


if __name__ == "__main__":
    main()
