#!/usr/bin/env python3
"""Eigene Bibel (Zefania XML) in eine GeoBibel-BIBEL.DAT umwandeln.

SongBeamer speichert Bibeln im geschuetzten .bib-Format; dieses Werkzeug
liest .bib bewusst NICHT. Der offizielle, offene Weg ist Zefania XML:
SongBeamer selbst importiert Bibeln aus Zefania XML. Wer eine Uebersetzung
rechtmaessig besitzt (Lizenz!), kann sie als Zefania XML bereitstellen und
hiermit eine eigene BIBEL.DAT fuer GeoBibel erzeugen. Keine lizenzierten
Texte werden mitgeliefert; dieses Werkzeug wandelt nur lokale Dateien um.

Beispiele:
  # Linke Spalte (statt Luther 1912) durch eigene Bibel ersetzen,
  # rechte Spalte (Elberfelder 1905) aus der mitgelieferten BIBEL.DAT:
  python3 tools/zefania_to_bibel_dat.py --base BIBEL.DAT \
      --left meine_bibel_zefania.xml --out BIBEL.DAT

  # Rechte Spalte ersetzen:
  python3 tools/zefania_to_bibel_dat.py --base BIBEL.DAT \
      --right meine_bibel_zefania.xml --out BIBEL.DAT

  # Beide Spalten aus Zefania XML (ohne Basisdatei):
  python3 tools/zefania_to_bibel_dat.py --left a.xml --right b.xml \
      --out BIBEL.DAT

Zefania-XML-Struktur (wie von SongBeamer importiert):
  <XMLBIBLE><INFORMATION><title>...</title></INFORMATION>
    <BIBLEBOOK bnumber="1" bsname="1. Mose">
      <CHAPTER cnumber="1"><VERS vnumber="1">Text</VERS>...</CHAPTER>
    </BIBLEBOOK> ... </XMLBIBLE>
Buchnummern 1..66 in kanonischer Reihenfolge. Fehlende Buecher/Kapitel/
Verse werden leer aufgefuellt; Zusatzbuecher (Apokryphen, bnumber>66)
werden uebergangen, weil GeoBibel den 66-Buecher-Kanon anzeigt.
"""
import argparse, re, struct, sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from build_bibel_dat import build, lz77_decompress, parse_record


def load_zefania(path):
    """-> (Titel, Liste von 66 Buechern [Kapitel [Verse]])"""
    tree = ET.parse(path)
    root = tree.getroot()
    title = ""
    info = root.find("INFORMATION")
    if info is not None:
        t = info.find("title")
        if t is not None and t.text:
            title = t.text.strip()
    books = [[] for _ in range(66)]
    for bb in root.iter("BIBLEBOOK"):
        try:
            bnum = int(bb.get("bnumber", "0"))
        except ValueError:
            continue
        if not 1 <= bnum <= 66:
            continue
        chapters = []
        for ch in bb.iter("CHAPTER"):
            try:
                cnum = int(ch.get("cnumber", "0"))
            except ValueError:
                continue
            if cnum < 1:
                continue
            while len(chapters) < cnum:
                chapters.append([])
            verses = chapters[cnum - 1]
            for v in ch.iter("VERS"):
                try:
                    vnum = int(v.get("vnumber", "0"))
                except ValueError:
                    continue
                if vnum < 1:
                    continue
                while len(verses) < vnum:
                    verses.append("")
                text = "".join(v.itertext())
                verses[vnum - 1] = re.sub(r"\s+", " ", text).strip()
        books[bnum - 1] = chapters
    return title, books


def load_base(path):
    """BIBEL.DAT lesen -> (linke Buecher, rechte Buecher) als Verslisten."""
    data = Path(path).read_bytes()
    if data[:4] != b"GBIB":
        raise SystemExit(f"{path}: keine GeoBibel-BIBEL.DAT (GBIB fehlt)")
    version = data[4]
    n_books = data[5]
    total_ch, index_off, _ = struct.unpack("<HII", data[6:16])
    book_chapters, book_first = [], []
    for b in range(n_books):
        off = 16 + b * 3
        book_chapters.append(data[off])
        book_first.append(struct.unpack("<H", data[off + 1:off + 3])[0])
    sides = [[], []]
    for trans in (0, 1):
        for b in range(n_books):
            chapters = []
            for c in range(book_chapters[b]):
                idx = book_first[b] + c
                off = index_off + (idx * 2 + trans) * 8
                doff, clen, rlen = struct.unpack(
                    "<IHH", data[off:off + 8])
                if version >= 2:
                    hdr, raw = parse_record(data, doff)
                    if (hdr["book"], hdr["chap"], hdr["trans"]) != \
                            (b, c + 1, trans):
                        raise SystemExit(
                            f"{path}: Datensatz-ID falsch bei Buch {b} "
                            f"Kapitel {c + 1}")
                else:
                    raw = lz77_decompress(data[doff:doff + clen], rlen)
                chapters.append(
                    raw.decode("mac_roman").rstrip("\n").split("\n"))
            sides[trans].append(chapters)
    return sides[0], sides[1]


def align(books, chapter_counts):
    """Auf die Kapitelzahlen der Basis bringen (auffuellen/abschneiden)."""
    out = []
    for b in range(66):
        chapters = []
        for c in range(chapter_counts[b]):
            chapters.append(books[b][c] if c < len(books[b]) else [])
        out.append(chapters)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--base", help="vorhandene BIBEL.DAT als Basis")
    ap.add_argument("--left", help="Zefania XML fuer die linke Spalte")
    ap.add_argument("--right", help="Zefania XML fuer die rechte Spalte")
    ap.add_argument("--out", default="BIBEL.DAT")
    args = ap.parse_args()
    if not args.left and not args.right:
        ap.error("--left und/oder --right angeben")

    if args.base:
        left, right = load_base(args.base)
        counts = [len(left[b]) for b in range(66)]
    else:
        if not (args.left and args.right):
            ap.error("ohne --base werden --left und --right gebraucht")
        left = right = None
        counts = None

    if args.left:
        title, books = load_zefania(args.left)
        print(f"links: {title or args.left}")
        left = align(books, counts) if counts else books
    if args.right:
        title, books = load_zefania(args.right)
        print(f"rechts: {title or args.right}")
        right = align(books, counts) if counts else books
    if counts is None:
        # Kapitelzahlen = Maximum beider Seiten, dann angleichen
        counts = [max(len(left[b]), len(right[b])) for b in range(66)]
        left, right = align(left, counts), align(right, counts)

    stats = build(left, right, args.out)
    print(f"{args.out}: {stats['file']} Byte, {stats['chapters']} Kapitel. "
          "BIBEL.DAT nach GEOWORKS\\DOCUMENT\\BIBEL legen "
          "(g1bibel.geo gehoert in WORLD).")


if __name__ == "__main__":
    main()
