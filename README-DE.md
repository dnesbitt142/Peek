# Peek – deutsche Fassung

**Prozessmonitor für PC/GEOS Ensemble, deutsche Übersetzung von
Peek 0.10.6.1.**

Alle benutzersichtbaren Texte – Menüs, Registerkarten,
Spaltenköpfe, Detailseiten, Speicheranzeige, Blockinfo,
Statusmeldungen und Warndialoge – sind eingedeutscht, mit echten
Umlauten und passenden Hotkeys. Funktion, Name „Peek“ und Token
sind unverändert; es gibt keine neuen Funktionen und keine Hilfe,
weil auch das englische Original keine hat. Die englischen Quellen
in `Appl/Peek` bleiben unverändert, die deutsche Fassung liegt
daneben in `Appl/Peek-DE`.

Urheber des Originals ist Daniel Nesbitt. Peek steht unter der
Apache License 2.0 (siehe `Appl/Peek/LICENSE` bzw.
`Appl/Peek-DE/LICENSE`).

## Bauen

Die Ordner `Appl/Peek-DE` und `Installed/Appl/Peek-DE` wie beim
Original in einen PC/GEOS-Quellbaum übernehmen, dann:

```sh
cd Installed/Appl/Peek-DE
mkmf
pmake depend
pmake full
```

Der Bau erzeugt `peek-de.geo` (normal) und `peek-deEC.geo`
(Error-Checking). Der Geode-Name im Inneren ist weiterhin
„Peek“ mit demselben Token wie die englische Fassung; die Datei
kann für die Installation in `PEEK.GEO` umbenannt werden.

Voraussetzung wie beim Original: PC/GEOS Ensemble mit EXTUI.GEO
(bzw. EXTUIEC.GEO) und Kernel-Protokoll 654.012 oder neuer
(`MemGetSwapDriverInfo`).

Die Quellen sind reines ASCII: Umlaute stehen in den
Assembler-Dateien als Byte-Werte des GEOS-Zeichensatzes zwischen
den Zeichenkettenteilen (ä=8Ah, ö=9Ah, ü=9Fh, Ä=80h, Ö=85h,
Ü=86h, ß=0A7h) und in der UI-Datei als `\\xNN`-Escapes. Die
Artwork-Quellen (PNG) sind unverändert und liegen nur in
`Appl/Peek/artwork`; die Icons selbst stecken in
`Appl/Peek-DE/UI/peekIcons.ui`.

## Installation

1. PC/GEOS beenden.
2. `PEEK.GEO` (normale Fassung) in den Ordner `WORLD` kopieren.
   Die EC-Fassung ist nur für Error-Checking-Systeme.
3. Nur **eine** Peek-Fassung in `WORLD` lassen: Deutsche,
   englische, normale und EC-Fassung teilen sich Name und Token.
   Eine alte Fassung vorher entfernen.
4. PC/GEOS neu starten und Peek aus dem GeoManager starten.

## Hinweis zu den Einstellungen

Peek speichert zwei Optionen in der GEOS.INI (Abschnitt
`[peek]`). Zwangsbeenden ist standardmäßig aus und warnt vor dem
Aktivieren. Normales Beenden ist immer vorzuziehen.
