# GeoBibel für GeoWorks 1.x

Bibelleser für GeoWorks Ensemble 1.2 (PC/GEOS 1.x), geschrieben in NASM
mit dem pcgeos-1-sdk-v2. Zwei Übersetzungen nebeneinander, versweise
synchron: links **Luther 1912**, rechts **Elberfelder 1905**. Start ist
Johannes 1, zweispaltig. Alle Texte in der Systemschrift Berkeley
(Font-ID 0202h), Umlaute als GEOS-Bytes.

![Layout-Simulation 640](preview-640.png)
![Layout-Simulation 320](preview-320.png)
![Icon](icon-preview.png)

Die Vorschauen sind Layout-Simulationen, keine Screenshots.

## Installation

`g1bibel.geo` **und** `BIBEL.DAT` zusammen in den `WORLD`-Ordner von
GeoWorks legen (z. B. `C:\GEOWORKS\WORLD\`). Fehlt `BIBEL.DAT`, zeigt
GeoBibel eine verständliche Meldung statt abzustürzen; danach Datei
ablegen und GeoBibel neu starten.

## Bedienung

- **Blättern:** Pfeile hoch/runter = Vers, Bild auf/ab oder Leertaste
  (bei leerer Eingabe) = Seite, Pfeile links/rechts oder Schaltflächen
  „< Kap“/„Kap >“ = Kapitel. Maus-Klick in die obere/untere Texthälfte
  blättert zurück/vor.
- **Stelle:** Eingabezeile im Modus „Stelle“, z. B. `Joh 3,16`,
  `Johannes 3:16`, `Ps 23`, `1. Mose 1,1`, `Röm 8,28` (auch `Roem 8,28`),
  dann Eingabe. Der Vers wird hervorgehoben. Alle 66 Bücher mit
  Abkürzungen, Groß/Klein und Umlaut/Umschreibung tolerant.
- **Wort:** Tab oder Schaltfläche „Wort“ wechselt den Eingabemodus.
  Stichwortsuche im Luther-Text über alle 1189 Kapitel, Teilwortsuche,
  mehrere Worte = alle müssen im Vers vorkommen. Trefferliste mit
  Stellenangabe und Textanfang (max. 400 gespeichert, Gesamtzahl wird
  angezeigt), Pfeile/Bild blättern, Eingabe oder Klick springt zur
  Stelle, Esc zurück zum Lesen. Die Suche läuft synchron mit
  Fortschrittsanzeige und dauert in DOSBox (20.000 Cycles) ca. 15 s.
- **Buch:** Schaltfläche „Buch“ öffnet die Liste aller 66 Bücher
  (3 Spalten), Klick oder Pfeile + Eingabe wählt Kapitel 1, Esc zurück.
- **Spalten:** Schaltfläche „Spalten“ schaltet ein-/zweispaltig um
  (einspaltig = nur Luther, volle Breite). Schmales Fenster wird
  automatisch einspaltig.
- **Eingabe:** Tippen geht in die aktive Eingabe, Rücktaste löscht,
  Esc leert bzw. geht zurück. GeoWorks liefert Druck und Loslassen als
  Zeichen; das Loslassen wird über das DL-Flag ignoriert, dazu eine
  Entprellung (Funktionstasten 0,35 s, Eingabezeichen 0,05 s), damit
  Doppelbuchstaben wie in „Himmel“ funktionieren.

## Texte und Quellen

- Lutherbibel 1912, Quelle eBible.org, gemeinfrei (Public Domain).
- Elberfelder Bibel 1905, Quelle getBible.net, gemeinfrei.
- `tools/build_bibel_dat.py` erzeugt `BIBEL.DAT` (Kopf, Buchtabelle,
  Kapitelindex, LZ77-komprimierte Kapitel beider Übersetzungen).

## Eigene Übersetzungen / SongBeamer

Das SongBeamer-Format `.bib` ist binär geschützt (verschlüsselt/
obfuskiert, kein Klartext) und wird von GeoBibel **nicht** gelesen und
nicht geknackt, weil dasselbe Format lizenzierte Übersetzungen schützt.
Der offizielle offene Weg ist **Zefania XML** (SongBeamer importiert
selbst aus Zefania XML). Wer eine Übersetzung rechtmäßig besitzt
(Lizenz beachten!), kann sie als Zefania XML bereitstellen und mit
`tools/zefania_to_bibel_dat.py` eine eigene `BIBEL.DAT` erzeugen; der
Konverter ersetzt die linke und/oder rechte Übersetzung:

```
python3 tools/zefania_to_bibel_dat.py --base BIBEL.DAT \
    --left meine_bibel_zefania.xml --out BIBEL.DAT
python3 tools/zefania_to_bibel_dat.py --base BIBEL.DAT \
    --right meine_bibel_zefania.xml --out BIBEL.DAT
python3 tools/zefania_to_bibel_dat.py --left a.xml --right b.xml \
    --out BIBEL.DAT
```

Nur mit entsprechender Lizenz verwenden. Es werden keine lizenzierten
Texte mitgeliefert; die bereitgestellte Beispiel-`.bib` liegt nicht im
Projekt.

## Bauen

```
cd pcgeos-1-sdk-v2
perl sdk.pl build --project ../geoworks-geobibel
perl sdk.pl check --project ../geoworks-geobibel
```

Token `G1GB`, Name `g1bibel`, Langname `GeoBibel`, Startgröße 640×460,
`window_hint [7,2]`. Der Icon-Support-Patch liegt in
`sdk-patch/icon-support.patch`.

## Annahmen und Grenzen

- Dateizugriff über DOS INT 21h (Öffnen/Lesen/Seek/Schließen) mit
  Pfadliste (`BIBEL.DAT`, `WORLD\BIBEL.DAT`, `..\WORLD\BIBEL.DAT`,
  `GEOWORKS\WORLD\BIBEL.DAT`, `\GEOWORKS\WORLD\BIBEL.DAT`,
  `C:\GEOWORKS\WORLD\BIBEL.DAT`, `D:\GEOWORKS\WORLD\BIBEL.DAT`),
  danach GEOS `FileOpen` (Ordinal 52, AL=40h) als Rückfall.
- DOS-Speicher (AH=48h) geht unter GeoWorks nicht (Fehler 8); Puffer
  daher per `MemAlloc` (Ordinal 0, CX=8000h gesperrt angenommen).
  Die ersten 4 KB jedes Blocks bleiben frei (Schreiben an Offset 0
  zerstörte im Test den Blockkopf/Handle).
- Rückwärts-Seek und Seek über 4 MB sind unter GeoWorks/DOSBox
  unzuverlässig; GeoBibel hält die Datei offen, merkt sich die
  Position, seekt nur vorwärts bzw. überspringt durch Lesen und
  öffnet bei Rückwärtssprüngen neu. Kapitelwechsel ans andere Ende
  der Bibel kann dadurch kurz dauern.
- Tastatur-/Mausnachrichten 007Bh/00C3h, Pfeile VC 90h–93h,
  Bild auf/ab VC 96h/97h angenommen.
- Textbreiten werden geschätzt (keine Textbreiten-API im SDK),
  eher konservativ; die Spalten sind versweise synchron.
- Kein Poll-Tick: Neuzeichnung nur bei Expose und Bedienaktionen,
  daher kein Flackern. Expose zeichnet mit GrBegin/EndUpdate,
  Bedien-Redraws ohne (sonst wird im Test keine Eingabe zugestellt).
- Stichwortsuche ohne Esc-Abbruch während des Laufs (synchron).
- Gelegentlich schlug im DOSBox-Test ein Kapitelwechsel nach vielen
  Dateioperationen fehl („Kapitel konnte nicht geladen werden.“);
  Stelle erneut eingeben hilft. Siehe TESTBERICHT.md.

## Dateien

- `geobibel.nasm` – App-Quelle
- `g1bibel.geo` – gebaute App, `BIBEL.DAT` – Textdaten
- `icon.txt`, `icon-preview.png` – aufgeschlagenes Buch mit Kreuz
- `preview-640.png`, `preview-320.png` – Layout-Simulationen
- `tools/` – BIBEL.DAT-Erzeugung, Zefania-Konverter, Vorschauen
- `tests/` – Host-Tests (`test_logic.py`, `check_source.py`)
- `TESTBERICHT.md`, `LICENSE` (MIT)
