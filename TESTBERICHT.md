# Testbericht GeoBibel

Stand: 13. Dezember 2026, korrigierte Version nach Johannes' zweiter
Fehlerrunde. **Kein GitHub-Upload** – die Veröffentlichung bleibt
pausiert, bis Johannes diese Version auf seinem System bestätigt.
`native_runtime_tested` bleibt `false`.

## Auslieferungsdateien

- `g1bibel.geo`: **18.128 Byte**, Token `G1GB`,
  SHA256 `28829ba41de991fc83184b5534905543936a089fb73254a31b9a02f5618a0c01`
- `BIBEL.DAT` (Format Version 2): **4.734.008 Byte**,
  SHA256 `3efcb4b6f201da4ff4df0e8880233e3a641b852b3adebe5c2be725c963ef5574`
- Quelle `geobibel.nasm`: 94.245 Byte,
  SHA256 `e3ff7019c6dcf3b83578c491e211bfdb02f4bad84a015f817dd8076ba9526e7c`
- Installation: `g1bibel.geo` nach `GEOWORKS\WORLD\`,
  `BIBEL.DAT` nach `GEOWORKS\DOCUMENT\BIBEL\` (App sucht dort
  zuerst, `WORLD` nur als Rückfall).

## Build

- SDK: `perl sdk.pl build --project ../geoworks-geobibel`
  erfolgreich (Kernel-Protokoll 622.3, UI 693.0 wie bisher).

## Host-Tests

- `python3 tests/test_logic.py`: **0 Fehler**, u. a. LZ77,
  66 Bücher / 1189 Kapitel, Format Version 2, Joh 3,16 in beiden
  Übersetzungen, 1. Mose 1,1, Ps 23,1, Ps 119 = 176 Verse,
  Offenbarung 22, Umlaut-Bytes, Stellen-Parser (Joh 3,16 /
  Johannes 3:16 / Ps 23 / 1. Mose 1,1 / Roem 8,28 / 1Kor 13 /
  ungültiges Kapitel und Buch), Suche Liebe / Gott+Liebe /
  Bethlehem, **sequentieller Scan aller 2378 Datensätze mit
  Buch-/Kapitel-/Übersetzungs-IDs und CRC16 bis Dateiende**,
  gefälschte Buch-ID und beschädigter Datensatz fallen auf,
  CRC16-Referenzwert, Index lückenlos bis Dateiende,
  „2. Mose 254“ abgelehnt, „2. Mose 40“ ok.
- `python3 tests/check_source.py`: OK, 474 Labels,
  KCALL-Ordinale [0, 211, 212, 330, 336, 355, 359, 366, 440,
  446, 447, 489], DGROUP 0x88..0xfe. Prüft u. a.: kein
  GEOS-FileOpen/FileClose/FileRead/FilePos (52/54/58/60), kein
  DOS-Seek, `DOCUMENT\BIBEL`-Pfad zuerst, statische Buchtabelle,
  Datensatzkopf-/CRC-/Textvalidierung vorhanden, kein
  Index-/Buchtabellen-Cache.
- Zefania-Konverter gegen Format v2 mit synthetischer Testbibel
  geprüft: linke Spalte ersetzt (Johannes 1 = Testtext mit
  Ümlaut/ß), Elberfelder rechts unverändert, Ausgabe Version 2.

## DOSBox-Laufzeittest (GeoWorks 1.2.8-Kopie)

Frische Kopie des deutschen GeoWorks 1.2.8 in DOSBox (SVGA,
60.000 Cycles, Xvfb), `G1BIBEL.GEO` in `WORLD`, `BIBEL.DAT` in
`DOCUMENT\BIBEL`. Screenshot je Schritt, Kopfzeile und Text
abgeglichen:

- **Start über GeoManager-Icon:** GeoBibel-Icon (aufgeschlagenes
  Buch mit Kreuz) in `WORLD` sichtbar, Doppelklick startet die
  App, Johannes 1 zweispaltig ab Vers 1 korrekt (Luther links,
  Elberfelder rechts). Fenster schließen (Doppelklick oben
  links) und erneuter Start über das Icon funktionieren.
- **Kapitel-Matrix per Stelleneingabe:** 1. Mose 1,
  1. Korinther 1 (Korinther-Text, nicht mehr 1. Mose),
  Galater 1, Philipper 1, Ps 23, Offenbarung 22, danach zurück
  1. Mose 1 – jeweils Kopfzeile und beide Spalten korrekt.
- **„Joh 3,16“ per Eingabe:** Eingabe erscheint einfach
  (kein „Joh 3,**“), Johannes 3 mit Vers 16 in beiden Spalten
  gelb hervorgehoben. „Philipper 1“ und „Offenbarung 22“
  beweisen, dass Doppelbuchstaben und -ziffern nicht mehr von
  der Entprellung geschluckt werden.
- **Ungültige Stelle:** „2. Mose 254“ wird mit „Stelle nicht
  gefunden“ abgelehnt, das bisherige Kapitel bleibt stehen.
- **Stichwortsuche „Liebe“:** Trefferliste „Über 599 Treffer
  (erste 400 gezeigt)“ mit Buchname, Stelle und Textanfang
  (1. Mose 19,2 u. a.), Eingabe springt zu 1. Mose 19 mit
  hervorgehobenem Vers 2.
- **Buchliste:** alle 66 Bücher in 3 Spalten mit korrekten
  Umlauten; Klick auf Römer (dritte Spalte) öffnet Römer 1,
  Klick auf „Buch“/„Spalten“ und Text-Klick zum Blättern
  funktionieren.
- **Fenstergrößen:** normal (640×460) zweispaltig, maximiert
  zweispaltig und maximiert einspaltig korrekt (keine schmale
  Textsäule, keine Überlagerung), minimieren/wiederherstellen
  ok. Kleines Fenster (420×320, testweise Startgröße)
  automatisch einspaltig; dabei fiel rechts abgeschnittener
  Text auf, die Kapazitätsformel wurde konservativer gestellt
  (Faktor 76 → 68) und im kleinen Fenster erneut geprüft.
- **Fehlende `BIBEL.DAT`** (umbenannte Kopie): klare Meldung
  „BIBEL.DAT nicht gefunden – bitte in
  GEOWORKS\DOCUMENT\BIBEL legen (App in WORLD). Danach GeoBibel
  neu starten.“, kein Systemdialog, kein Salat. Nach
  Wiederherstellen der Datei lädt Johannes 1 wieder korrekt
  (Start über GeoManager-Icon, siehe oben).

## Ursachen der Fehler und Umbau

Johannes' Screenshots (zweite Runde): Johannes 1 links falscher
Text ab Joh 1,13, rechts Buchstabensalat; „1. Korinther 1“,
„Galater 1“ und „Philipper 1“ jeweils mit 1.-Mose-Text;
„Joh 3,16“ nicht gefunden, Eingabe „Joh 3,**“; maximiert
einspaltig schmale Textsäule.

Ursachen und Fixes:

1. **Bewegliche Puffer:** Buchtabelle, Kapitelindex,
   Dateiposition und Eingabe lagen in `MemAlloc`-Blöcken, die
   nach `MemUnlock` über gespeicherte Segmentwerte
   weiterverwendet wurden; GEOS darf solche Blöcke verschieben.
   Jetzt: Buchmetadaten statisch im Codesegment, Puffer mit
   CX=C080h fest+gesperrt angefordert und **nie** entsperrt,
   kein Index-/Buchtabellen-Cache.
2. **Datensätze ohne Identität:** Der alte Index enthielt nur
   Offset und Längen; falscher, aber lesbarer Text konnte unter
   falscher Kopfzeile erscheinen. Jetzt `BIBEL.DAT` Version 2:
   jeder Datensatz mit Magic, Version, Buch-ID, Kapitel,
   Übersetzung, Verszahl, Längen und CRC16. Verifikation vor
   der Anzeige, bei Abweichung ein Neuversuch mit frisch
   geöffneter Datei, danach klare Fehlermeldung. Strenge
   Textvalidierung (nur die in beiden Übersetzungen vorkommenden
   GEOS-Zeichen, letztes Byte Zeilenende, Verszahl geprüft).
3. **Nicht transaktionaler Zustand:** Buch/Kapitel wurden vor
   dem Laden geändert. Jetzt werden Kopfzeile, Text und
   Hervorhebung erst nach verifiziertem Laden beider Spalten
   gemeinsam übernommen; bei Fehlern bleibt das alte Kapitel.
4. **Dateizugriff:** Kein Seek, kein GEOS-FileOpen/FileRead/
   FilePos (Systemdialog auf Johannes' System bzw. Kernel-
   Absturz „Division durch 0“ bei großer Dateiposition in der
   Testumgebung). Nur DOS-Öffnen/Lesen/Schließen,
   Vorwärts-Lesen zum Positionieren, Schließen+Neuöffnen
   rückwärts, Elberfelder-Datensatz sequentiell nach Luther.
   Layout-Begründung: Eine einzige `BIBEL.DAT` mit
   verifizierten Datensatzköpfen ist einfacher und sicherer als
   viele Buchdateien; der Index dient nur als Wegweiser, die
   Wahrheit steht im Datensatzkopf und in der CRC.
5. **Ablage:** `BIBEL.DAT` gehört nach
   `GEOWORKS\DOCUMENT\BIBEL\` (Johannes' Vorgabe), App bleibt
   in `WORLD`, `WORLD` nur als Rückfall.
6. **Eingabe/Parser:** Parser hängt nicht mehr vom
   Navigationszustand ab; `*` gilt als Vers-Trennzeichen;
   Entprellung nur für Funktionstasten und Satzzeichen,
   Buchstaben/Ziffern nie (Doppelbuchstaben/-ziffern gehen).
7. **Layout maximiert:** Kapazitätsformel war ein
   16-Bit-Überlauf (DX nach `mul` gelöscht); jetzt 32-bittig
   mit Klemmung und konservativerem Faktor, Schriftgröße
   geklemmt.

## Offene Punkte

- **Johannes' Retest auf seinem System steht aus** (siehe
  Prüfliste im Begleitbericht). Erst nach seiner Bestätigung
  wird das fertige Paket in das GitHub-Repository
  `geoworks-1-geobibel` hochgeladen; die dort liegenden
  Textdateien sind noch der alte Stand.
- Die Stichwortsuche läuft synchron ohne Esc-Abbruch und kann
  einige zehn Sekunden dauern.
- Kapitelwechsel ans andere Ende der Bibel kann durch das
  Überspringen per Lesen kurz dauern (kein Seek, siehe oben).
