#!/usr/bin/env python3
"""Host-Tests fuer GeoBibel: Datenformat, Stellen-Parser, Stichwortsuche.

Der Parser hier ist die Referenz fuer die NASM-Umsetzung in der App.
Ausfuehren: python3 tests/test_logic.py   (BIBEL.DAT im Projektordner)
"""
import struct, sys, unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "tools"))
from build_bibel_dat import (crc16, lz77_compress, lz77_decompress,
                             parse_record)

ROOT = Path(__file__).parent.parent

# (Name, Abkuerzungen) in kanonischer Reihenfolge
BOOKS = [
    ("1. Mose", ["1mo", "gen"]), ("2. Mose", ["2mo", "ex"]),
    ("3. Mose", ["3mo", "lev"]), ("4. Mose", ["4mo", "num"]),
    ("5. Mose", ["5mo", "dtn"]), ("Josua", ["jos"]),
    ("Richter", ["ri"]), ("Rut", ["rut", "ru"]),
    ("1. Samuel", ["1sam"]), ("2. Samuel", ["2sam"]),
    ("1. Könige", ["1kön", "1koen"]), ("2. Könige", ["2kön", "2koen"]),
    ("1. Chronik", ["1chr"]), ("2. Chronik", ["2chr"]),
    ("Esra", ["esr"]), ("Nehemia", ["neh"]), ("Ester", ["est"]),
    ("Hiob", ["hi"]), ("Psalmen", ["ps", "psalm"]),
    ("Sprüche", ["spr"]), ("Prediger", ["pred", "koh"]),
    ("Hohes Lied", ["hld", "hl"]), ("Jesaja", ["jes"]),
    ("Jeremia", ["jer"]), ("Klagelieder", ["klgl", "kla"]),
    ("Hesekiel", ["hes"]), ("Daniel", ["dan"]),
    ("Hosea", ["hos"]), ("Joel", ["joel"]), ("Amos", ["am"]),
    ("Obadja", ["obd"]), ("Jona", ["jon"]), ("Micha", ["mi"]),
    ("Nahum", ["nah"]), ("Habakuk", ["hab"]), ("Zefanja", ["zef"]),
    ("Haggai", ["hag"]), ("Sacharja", ["sach"]), ("Maleachi", ["mal"]),
    ("Matthäus", ["mt", "matth"]), ("Markus", ["mk"]),
    ("Lukas", ["lk"]), ("Johannes", ["joh"]),
    ("Apostelgeschichte", ["apg"]), ("Römer", ["röm", "roem"]),
    ("1. Korinther", ["1kor"]), ("2. Korinther", ["2kor"]),
    ("Galater", ["gal"]), ("Epheser", ["eph"]), ("Philipper", ["phil"]),
    ("Kolosser", ["kol"]), ("1. Thessalonicher", ["1thess"]),
    ("2. Thessalonicher", ["2thess"]), ("1. Timotheus", ["1tim"]),
    ("2. Timotheus", ["2tim"]), ("Titus", ["tit"]), ("Philemon", ["phlm"]),
    ("Hebräer", ["hebr"]), ("Jakobus", ["jak"]),
    ("1. Petrus", ["1petr"]), ("2. Petrus", ["2petr"]),
    ("1. Johannes", ["1joh"]), ("2. Johannes", ["2joh"]),
    ("3. Johannes", ["3joh"]), ("Judas", ["jud"]),
    ("Offenbarung", ["offb", "off"]),
]


def norm(s):
    s = s.lower().replace("ä", "ae").replace("ö", "oe") \
         .replace("ü", "ue").replace("ß", "ss")
    return "".join(c for c in s if c.isalnum())


def parse_reference(text, book_chapters):
    """'Joh 3,16' -> (buch_index, kapitel, vers) oder None."""
    import re
    m = re.match(r"^\s*(.+?)\s*(\d+)\s*(?:[,:]\s*(\d+))?\s*$", text)
    if not m:
        return None
    name, chap, verse = norm(m.group(1)), int(m.group(2)), \
        int(m.group(3)) if m.group(3) else 1
    for i, (full, abbrs) in enumerate(BOOKS):
        if name in [norm(full)] + [norm(a) for a in abbrs]:
            if 1 <= chap <= book_chapters[i] and verse >= 1:
                return (i, chap, verse)
            return None
    # Praefix-Treffer, z. B. "johan" -> Johannes (eindeutig)
    hits = [i for i, (full, _) in enumerate(BOOKS)
            if norm(full).startswith(name) and len(name) >= 3]
    if len(hits) == 1 and 1 <= chap <= book_chapters[hits[0]]:
        return (hits[0], chap, verse)
    return None


class BibelDat:
    def __init__(self, path):
        self.data = Path(path).read_bytes()
        assert self.data[:4] == b"GBIB"
        self.version, self.n_books = self.data[4], self.data[5]
        self.total_ch, self.index_off, self.data_off = struct.unpack(
            "<HII", self.data[6:16])
        self.book_chapters = []
        self.book_first = []
        for b in range(self.n_books):
            off = 16 + b * 3
            self.book_chapters.append(self.data[off])
            self.book_first.append(struct.unpack(
                "<H", self.data[off + 1:off + 3])[0])

    def chapter(self, book, chap, trans=0):
        """chap 1-basiert, trans 0=Luther 1=Elberfelder -> Versliste.
        Datensatzkopf (Buch/Kapitel/Uebersetzung) und CRC werden
        wie in der App verifiziert."""
        idx = self.book_first[book] + chap - 1
        off = self.index_off + (idx * 2 + trans) * 8
        doff, clen, rlen = struct.unpack("<IHH", self.data[off:off + 8])
        hdr, raw = parse_record(self.data, doff)
        assert (hdr["book"], hdr["chap"], hdr["trans"]) == (book, chap, trans), hdr
        assert hdr["comp_len"] == clen and hdr["raw_len"] == rlen
        assert hdr["verses"] == raw.count(b"\n")
        return raw.decode("mac_roman").rstrip("\n").split("\n")

    def search(self, words, trans=0, limit=100000):
        words = [w.lower() for w in words]
        hits = []
        for b in range(self.n_books):
            for c in range(1, self.book_chapters[b] + 1):
                for vi, verse in enumerate(self.chapter(b, c, trans), 1):
                    low = verse.lower()
                    if all(w in low for w in words):
                        hits.append((b, c, vi))
                        if len(hits) >= limit:
                            return hits
        return hits


def main():
    fails = []

    def check(name, cond):
        print(("OK  " if cond else "FAIL"), name)
        if not cond:
            fails.append(name)

    # LZ77-Rundlauf
    for sample in [b"", b"a", b"abcabcabcabc" * 50,
                   bytes(range(256)) * 8, b"Liebe " * 500]:
        check(f"LZ77 {len(sample)} Byte",
              lz77_decompress(lz77_compress(sample), len(sample)) == sample)

    dat = BibelDat(ROOT / "BIBEL.DAT")
    check("66 Buecher", dat.n_books == 66)
    check("1189 Kapitel", dat.total_ch == 1189)
    check("Kapitelsumme", sum(dat.book_chapters) == 1189)
    check("Psalmen 150 Kapitel", dat.book_chapters[18] == 150)
    check("Format Version 2", dat.version == 2)

    joh3 = dat.chapter(42, 3, 0)
    check("Joh 3,16 Luther", "Also hat Gott die Welt geliebt" in joh3[15])
    joh3e = dat.chapter(42, 3, 1)
    check("Joh 3,16 Elberfelder", "hat Gott die Welt geliebt" in joh3e[15])
    check("Verszahl Joh 3 gleich", len(joh3) == len(joh3e))
    gen1 = dat.chapter(0, 1, 0)
    check("1. Mose 1,1", gen1[0].startswith("Am Anfang schuf Gott"))
    ps23 = dat.chapter(18, 23, 0)
    check("Ps 23,1", "Der HERR ist mein Hirte" in ps23[0])
    ps119 = dat.chapter(18, 119, 0)
    check("Ps 119 hat 176 Verse", len(ps119) == 176)
    off22 = dat.chapter(65, 22, 1)
    check("Offb 22 Elberfelder", len(off22) == 21)
    # Umlaute im GEOS-Zeichensatz vorhanden
    check("Umlaut-Bytes", any(b in dat.data for b in (0x8A, 0x9A, 0x9F)))

    bc = dat.book_chapters
    check("Parser Joh 3,16", parse_reference("Joh 3,16", bc) == (42, 3, 16))
    check("Parser Johannes 3:16",
          parse_reference("Johannes 3:16", bc) == (42, 3, 16))
    check("Parser Ps 23", parse_reference("Ps 23", bc) == (18, 23, 1))
    check("Parser 1. Mose 1,1",
          parse_reference("1. Mose 1,1", bc) == (0, 1, 1))
    check("Parser Roem 8,28", parse_reference("Röm 8,28", bc) == (44, 8, 28))
    check("Parser 1Kor 13", parse_reference("1Kor 13", bc) == (45, 13, 1))
    check("Parser ungueltig Kapitel",
          parse_reference("Joh 99,1", bc) is None)
    check("Parser ungueltig Buch", parse_reference("Xyz 1,1", bc) is None)

    hits = dat.search(["Liebe"])
    check("Suche Liebe Treffer > 100", len(hits) > 100)
    check("Suche Liebe enthaelt 1Kor 13",
          any(b == 45 and c == 13 for b, c, v in hits))
    hits2 = dat.search(["Gott", "Liebe"])
    check("Suche Gott+Liebe weniger", 0 < len(hits2) < len(hits))
    hits3 = dat.search(["Bethlehem"])
    check("Suche Bethlehem", any(b == 32 for b, c, v in hits3))  # Micha

    # Sequentieller Datensatz-Scan wie die Stichwortsuche in der App:
    # Kopf lesen+verifizieren, Luther entpacken, Elberfelder
    # ueberspringen - ohne Index, nur vorwaerts.
    pos = dat.data_off
    scan_ok = True
    liebe_scan = 0
    for b in range(66):
        for c in range(1, dat.book_chapters[b] + 1):
            for trans in (0, 1):
                hdr, raw = parse_record(dat.data, pos)
                if (hdr["book"], hdr["chap"], hdr["trans"]) != (b, c, trans):
                    scan_ok = False
                if trans == 0:
                    liebe_scan += raw.decode("mac_roman").lower().count("liebe")
                pos += 16 + hdr["comp_len"]
    check("Sequentieller Scan aller 2378 Datensaetze, IDs+CRC ok",
          scan_ok and pos == len(dat.data))
    check("Scan findet Liebe-Vorkommen", liebe_scan > 100)

    # Falsche IDs / beschaedigte Daten werden erkannt (App: Meldung
    # statt falschem Text)
    idx = dat.book_first[42]  # Johannes 1 Luther
    doff = struct.unpack("<I", dat.data[dat.index_off + idx * 16:
                                        dat.index_off + idx * 16 + 4])[0]
    hdr, raw = parse_record(dat.data, doff)
    check("Johannes-1-Datensatz-ID", (hdr["book"], hdr["chap"]) == (42, 1))
    bad = bytearray(dat.data)
    bad[doff + 4] = 0  # Buch-ID auf 1. Mose faelschen
    hdr_bad, _ = parse_record(bytes(bad), doff)
    check("Gefälschte Buch-ID faellt auf", hdr_bad["book"] != 42)
    bad2 = bytearray(dat.data)
    bad2[doff + 16 + 10] ^= 0xFF  # komprimierte Daten beschaedigen
    try:
        parse_record(bytes(bad2), doff)
        crc_ok = False
    except Exception:
        crc_ok = True
    check("Beschaedigter Datensatz faellt auf (CRC/Laenge)", crc_ok)
    check("CRC16 Referenz", crc16(b"123456789") == 0x29B1)

    # Index lueckenlos und Laengen in Grenzen (App-Validierung)
    expect = dat.data_off
    index_ok = True
    for i in range(1189 * 2):
        doff, clen, rlen = struct.unpack(
            "<IHH", dat.data[dat.index_off + i * 8: dat.index_off + i * 8 + 8])
        if doff != expect or not (0 < clen <= 8192) or not (0 < rlen <= 16384):
            index_ok = False
            break
        expect += 16 + clen  # Datensatzkopf + komprimierte Daten
    check("Index lueckenlos bis Dateiende",
          index_ok and expect == len(dat.data))

    # Kapitel-Bereichspruefung (kein "2. Mose 254")
    check("Kapitelbereich 2. Mose max 40", dat.book_chapters[1] == 40)
    check("Parser 2. Mose 254 abgelehnt",
          parse_reference("2. Mose 254", bc) is None)
    check("Parser 2. Mose 40 ok",
          parse_reference("2. Mose 40", bc) == (1, 40, 1))

    print(f"\n{len(fails)} Fehler")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
