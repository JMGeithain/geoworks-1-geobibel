# Testbericht GeoBibel

Stand: 13. Dezember 2026. Kein GitHub-Upload.

## Build

- SDK: `perl sdk.pl build --project ../geoworks-geobibel` erfolgreich,
  ohne Warnungen im Build-Log.
- `perl sdk.pl check --project ../geoworks-geobibel`:
  „OK g1bibel: geoworks-geobibel; Ensemble 1.2 application; CPU 8086“.
- `perl sdk.pl inspect build/g1bibel/g1bibel.geo`: strukturell gültig,
  Name `g1bibel`, Langname `GeoBibel`, Token `G1GB` (47314742),
  Kernel-Protokoll 622.3, UI 693.0.
- `g1bibel.geo`: 16.980 Byte,
  SHA256 `fb3fd575cde1046cc96a3bb0e2dd85f35471cf04040fc39c8b67d87002c7247a`.
- `BIBEL.DAT`: 4.695.960 Byte,
  SHA256 `cdf8129a5d341cb9866b0659bd4b933ed9f2836af519d839e989a4ebe2ed07d2`.
- Quelle `geobibel.nasm` SHA256
  `3f6f3c584df46042500dad7ea0b54c08edd06f0a32007e52f86944d453d7383d`.

## Host-Tests

- `python3 tests/test_logic.py`: 0 Fehler (LZ77, 66 Bücher, 1189
  Kapitel, Joh 3,16 beide Übersetzungen, Ps 119 mit 176 Versen,
  Umlaut-Bytes, Stellen-Parser inkl. `Roem 8,28`, Suche „Liebe“).
- `python3 tests/check_source.py`: OK, 429 Labels, KCALL-Ordinale
  [0, 52, 54, 58, 60, 211, 212, 330, 336, 355, 359, 366, 440, 446,
  447, 489], DGROUP 0x88..0xfe, keine `.bib` im Projekt.

## DOSBox-Laufzeittest

Kopie des deutschen GeoWorks 1.2.8 in DOSBox (SVGA, 20.000 Cycles,
Xvfb), `G1BIBEL.GEO` + `BIBEL.DAT` in `WORLD`, Start über GEOS.INI.
Screenshots ausgewertet, u. a.:

- **Start:** Fenster „GeoBibel“, Johannes 1 zweispaltig lesbar,
  links Luther 1912, rechts Elberfelder 1905, versweise synchron,
  Versnummern rot, Umlaute korrekt („daß“, „hieß“), Spaltentrenner,
  Eingabezeile und Schaltflächen Buch/< Kap/Kap >/Stelle/Wort/Spalten.
  Icon in der Titelleiste sichtbar; GeoManager-Icon nicht gesondert
  geprüft (Start erfolgte direkt), Icon-Vorschau in `icon-preview.png`.
- **Blättern:** Maus-Klick untere Texthälfte Johannes 1 → Verse 6–10;
  obere Hälfte zurück ans Ende von Lukas 24; Pfeile/Tab funktionieren.
- **Stellensuche:** „Joh 3,16“ → Johannes 3, Verse 15–16, Vers 16 in
  beiden Spalten gelb hervorgehoben, Status „Johannes 3,16“.
  „Ps 23“ → Psalm 23 zweispaltig. „Roem 8,28“ → Römer 8, Vers 28
  hervorgehoben (Kapitel liegt über 4 MB in BIBEL.DAT).
  Ungültige Stelle → rote Statusmeldung.
- **Stichwortsuche:** „Liebe“ → Fortschrittsanzeige
  („Suche läuft … Kapitel x von 1189“), danach Trefferliste
  „Über 599 Treffer (erste 400 gezeigt)“, erste Treffer
  1. Mose 19,2 / 19,7 / 23,6 mit Textanfang; Eingabe springt zu
  1. Mose 19, Vers 2 hervorgehoben. „Anfang“ → 81 Treffer,
  „Bethanien“ → Treffer mit Sprung zu Matthäus 21,17.
  Dauer je Suche in DOSBox ca. 15 s.
- **Buchliste:** Alle 66 Bücher in 3 Spalten, aktuelle Auswahl
  markiert (Lukas/Psalmen), Auswahl per Pfeiltasten + Eingabe
  (2. Johannes 1) und per Maus (Römer) geprüft.
- **Fehlende BIBEL.DAT:** Verständliche Meldung im Fenster
  („BIBEL.DAT nicht gefunden – bitte neben GeoBibel in WORLD legen“),
  kein Absturz.
- **Einspaltig/kleines Fenster:** Umschalten über „Spalten“ im Code
  und Layout-Simulation `preview-320.png`; im DOSBox-Test nicht
  abschließend per Screenshot verifiziert.

## Wichtige Befunde während der Entwicklung

- DOS-Speicher AH=48h scheitert unter GeoWorks (Fehler 8);
  `MemAlloc` funktioniert. Schreiben an Offset 0 eines MemAlloc-Blocks
  zerstört den Blockkopf → 4 KB Schutzzone je Segment.
- Relative DOS-Pfade schlugen fehl, `C:\GEOWORKS\WORLD\BIBEL.DAT`
  funktioniert; erfolgreicher Pfad wird gemerkt.
- Rückwärts-Seek und Seek über 4 MB unzuverlässig → Datei offen
  halten, Position merken, vorwärts seeken/überspringen durch Lesen,
  bei Rückwärtssprung neu öffnen.
- Tastatur: Druck DL=4, Wiederholung DL=2, Loslassen DL=1;
  Loslassen ignorieren plus Entprellung.
- `add sp,n` löscht das Carry-Flag → Rückgabewerte über
  Arbeitsvariable statt CF nach Stack-Aufräumen.
- Expose mit GrBegin/EndUpdate, Bedien-Redraws ohne; mit
  Begin/EndUpdate im Bedien-Redraw wurde keine Eingabe zugestellt.

## Offene Punkte / Grenzen

- Gelegentlich schlug ein Kapitelwechsel nach vielen
  Dateioperationen im DOSBox-Test fehl („Kapitel konnte nicht
  geladen werden.“, leere Spalten); erneute Stelleneingabe bzw.
  Neustart half. Kernabläufe (Start, Johannes 1, Joh 3,16,
  „Liebe“-Suche mit Sprung, Blättern) liefen danach wiederholt.
- GeoManager-Icon und Einspaltig-Umschaltung nicht abschließend
  per Screenshot verifiziert.
- Stichwortsuche synchron ohne Esc-Abbruch, ca. 15 s in DOSBox.
- Echter Hardware-Test durch Johannes steht aus.
