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

- `g1bibel.geo` in den `WORLD`-Ordner von GeoWorks legen
  (z. B. `C:\GEOWORKS\WORLD\`).
- `BIBEL.DAT` in `GEOWORKS\DOCUMENT\BIBEL\` legen
  (z. B. `C:\GEOWORKS\DOCUMENT\BIBEL\BIBEL.DAT`). Dort sucht
  GeoBibel zuerst; `WORLD` dient nur als Rückfall für alte
  Installationen.

Fehlt `BIBEL.DAT`, zeigt GeoBibel eine verständliche Meldung mit
diesem Ablageort statt abzustürzen oder einen Systemdialog zu
zeigen; danach Datei ablegen und GeoBibel neu starten.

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
  Fortschrittsanzeige und kann in DOSBox einige zehn Sekunden
  dauern.
- **Buch:** Schaltfläche „Buch“ öffnet die Liste aller 66 Bücher
  (3 Spalten), Klick oder Pfeile + Eingabe wählt Kapitel 1, Esc zurück.
- **Spalten:** Schaltfläche „Spalten“ schaltet ein-/zweispaltig um
  (einspaltig = nur Luther, volle Breite). Schmales Fenster wird
  automatisch einspaltig.
- **Eingabe:** Tippen geht in die aktive Eingabe, Rücktaste löscht,
  Esc leert bzw. geht zurück. GeoWorks liefert Druck und Loslassen als
  Zeichen; das Loslassen wird über das DL-Flag ignoriert. Dazu kommt
  eine Entprellung nur für Funktionstasten (0,35 s) und Satzzeichen
  (0,15 s, gegen „Joh 3,**“). Buchstaben und Ziffern werden nie
  entprellt, damit Doppelbuchstaben und -ziffern wie in „Philipper“
  und „Offenbarung 22“ immer funktionieren. `*` wird im
  Stellen-Parser wie ein Komma als Vers-Trennzeichen akzeptiert.

## Texte und Quellen

- Lutherbibel 1912, Quelle eBible.org, gemeinfrei (Public Domain).
- Elberfelder Bibel 1905, Quelle getBible.net, gemeinfrei.
- `tools/build_bibel_dat.py` erzeugt `BIBEL.DAT` im Format
  **Version 2**: Kopf, Buchtabelle (nur für Werkzeuge), Kapitelindex
  und je Kapitel/Übersetzung ein Datensatz mit eigenem Kopf
  (Magic, Version, Buch-ID, Kapitel, Übersetzung, Verszahl, Längen,
  CRC16-Prüfsumme des Rohtexts) vor dem LZ77-komprimierten Text.
  GeoBibel verifiziert jeden Datensatz vor der Anzeige; bei einer
  Abweichung wird einmal mit frisch geöffneter Datei neu versucht,
  danach erscheint eine klare Fehlermeldung statt falschem Text
  oder Buchstabensalat.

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

- **Ablage:** App in `WORLD`, `BIBEL.DAT` in
  `GEOWORKS\DOCUMENT\BIBEL\` (dort wird zuerst gesucht, `WORLD`
  nur als Rückfall). Absolute Pfade zuerst (`C:\...`, `D:\...`,
  `\GEOWORKS\...`), relative Varianten zuletzt, weil ein relativer
  Pfad nach Verzeichniswechsel ins Leere zeigen kann.
- **Dateizugriff nur über DOS INT 21h** (Öffnen/Lesen/Schließen),
  **kein Seek**: Absoluter DOS-Seek landete auf echtem GeoWorks
  1.2.8 an falscher Position, GEOS-`FileOpen` erzeugte dort einen
  Systemdialog, und GEOS-`FileRead`/`FilePos` stürzten in der
  DOSBox-Testumgebung bei großer Dateiposition (Johannes 1,
  3,97 MB) mit fataler Division durch 0 im Kernel ab.
  Positioniert wird daher nur durch Vorwärts-Lesen in
  8-KB-Häppchen; ein Rückwärtssprung schließt die Datei und
  öffnet sie über den gemerkten Pfad neu. Kein gecachter Index
  und keine gespeicherte Dateiposition dienen als Wahrheitsquelle:
  Indexeinträge werden frisch gelesen, jeder Datensatz trägt
  Buch-/Kapitel-/Übersetzungs-ID und CRC16 und wird vor der
  Anzeige verifiziert (siehe oben). Die Stichwortsuche liest alle
  Datensätze sequentiell und prüft die erwartete Reihenfolge
  gegen die statische Buchtabelle im Codesegment.
  Kapitelwechsel ans andere Ende der Bibel kann durch das
  Überspringen per Lesen kurz dauern.
- **Buchmetadaten statisch:** Kapitelzahlen und erstes globales
  Kapitel aller 66 Bücher stehen fest im Codesegment, nicht in
  einem beweglichen Puffer. Kopfzeile, Text und Hervorhebung
  werden erst gemeinsam übernommen, wenn beide Spalten
  verifiziert geladen sind (transaktional); bei einem Ladefehler
  bleibt das bisherige Kapitel stehen. Kapitelnummern werden
  gegen die Kapitelzahl des Buchs geprüft (kein „2. Mose 254“),
  ungültige Eingaben überschreiben den Anzeigezustand nicht.
- **Speicher:** DOS-Speicher (AH=48h) geht unter GeoWorks nicht
  (Fehler 8); Puffer daher per `MemAlloc` (Ordinal 0) mit
  CX=C080h (fest + gesperrt + nullinitialisiert angefordert).
  Es wird **nie** `MemUnlock` aufgerufen, die Segmentwerte
  bleiben für die Lebensdauer der App gültig. (Früher wurden
  bewegliche Puffer nach `MemUnlock` über gespeicherte Segmente
  weiterverwendet – das war die Hauptursache für falschen Text
  unter richtiger Kopfzeile und Buchstabensalat.) Die ersten
  4 KB jedes Blocks bleiben frei (Schreiben an Offset 0
  zerstörte im Test den Blockkopf/Handle).
- Tastatur-/Mausnachrichten 007Bh/00C3h, Pfeile VC 90h–93h,
  Bild auf/ab VC 96h/97h angenommen.
- Textbreiten werden geschätzt (keine Textbreiten-API im SDK),
  eher konservativ; die Spalten sind versweise synchron. Die
  Kapazitätsformel rechnet 32-bittig und wird geklemmt, damit
  maximiert einspaltig keine schmale Textsäule entsteht.
- Kein Poll-Tick: Neuzeichnung nur bei Expose und Bedienaktionen,
  daher kein Flackern. Expose zeichnet mit GrBegin/EndUpdate,
  Bedien-Redraws ohne (sonst wird im Test keine Eingabe zugestellt).
- Stichwortsuche ohne Esc-Abbruch während des Laufs (synchron).

## Dateien

- `geobibel.nasm` – App-Quelle
- `g1bibel.geo` – gebaute App, `BIBEL.DAT` – Textdaten
- `icon.txt`, `icon-preview.png` – aufgeschlagenes Buch mit Kreuz
- `preview-640.png`, `preview-320.png` – Layout-Simulationen
- `tools/` – BIBEL.DAT-Erzeugung, Zefania-Konverter, Vorschauen
- `tests/` – Host-Tests (`test_logic.py`, `check_source.py`)
- `TESTBERICHT.md`, `LICENSE` (MIT)
