# Rain — Niederschlag im historischen Vergleich

Eine statische React-Webseite für tägliche Niederschlagsmessungen aus 13 Ländern. Sie vergleicht das laufende Jahr mit vollständigen historischen Kalenderjahren derselben Station.

## Entwicklung

Node.js ab 24, pnpm 11.25.0 und die angemeldete [GitHub CLI](https://cli.github.com/):

```bash
pnpm install --frozen-lockfile
pnpm data:download
pnpm dev
pnpm check
pnpm build
pnpm preview
```

Vite startet lokal auf `http://localhost:5173`; die Vorschau des Produktionsbuilds auf `http://localhost:4173`. Der statische Build liegt in `dist/`.

## Oberfläche

- Helles oder dunkles Farbschema folgt automatisch der Systemeinstellung, einschließlich Diagramm, Stationskarte und PNG-Export.

- Native Stationsauswahl, nach Land gruppiert, plus Karten-Button. Der Base-UI-Dialog zeigt links die Länderwahl und rechts den Landesumriss mit direkt auswählbaren Stationen. Die Länderwahl ist nativ und scrollbar; auf kleinen Displays steht sie als Dropdown über der Karte.
- Japan: Tokyo, Kyoto, Osaka, Sapporo, Fukuoka und Naha (JMA).
- Deutschland: Berlin-Tempelhof, Hamburg-Fuhlsbüttel, München-Stadt, Frankfurt/Main, Köln/Bonn und Dresden-Klotzsche (DWD).
- USA: New York, Seattle, Los Angeles, San Francisco, Chicago und Miami (NOAA GHCN-Daily).
- Australien: Perth, Melbourne, Darwin, Brisbane, Sydney und Hobart (NOAA GHCN-Daily/Bureau of Meteorology).
- Niederlande: De Bilt, De Kooy, Amsterdam Schiphol, Groningen Eelde, Vlissingen und Maastricht (KNMI).
- Frankreich: Paris Orly, Marseille, Rennes und Nice; Großbritannien: Oxford, Eskdalemuir, Lerwick und Stornoway; Schweden: Lund, Uppsala, Kiruna und Sveg (NOAA GHCN-Daily).
- Spanien: Madrid Retiro, Barcelona Airport und San Sebastián–Igueldo; Schweiz: Zürich Fluntern, Geneva Observatory und Lugano; Österreich: Vienna, Salzburg und Innsbruck; Irland: Dublin Phoenix Park und Malin Head; Norwegen: Tromsø, Stavanger Sola und Bulken (NOAA GHCN-Daily).
- Native Jahresauswahl mit Minus-/Plus-Buttons für verfügbare Messjahre. Standard ist das laufende Jahr; die Auswahl bleibt beim Stationswechsel erhalten, soweit dort verfügbar.
- Kumulierte Jahressummen oder geglätteter Tagesverlauf mit Gauß-Kernel (σ = 11 Tage).
- Historischer Median, mittlere 50 % und 90 %, Min–Max; Referenz alle vollständigen Jahre oder 1991–2020.
- Optional drei Vergleichsjahre mit den höchsten Summen zum selben Stichtag; standardmäßig aus.
- Messwerte per Maus oder Pfeiltasten ablesen; CSV und PNG mit Datenquellen exportieren.

Das Diagramm steht im Mittelpunkt. Der Kartendialog verwendet Base UI; Auswahlfelder und Checkboxen sind native HTML-Elemente. Die Statistik wird im Browser berechnet; ein Anwendungsserver ist nicht erforderlich.

## Datenimport und Veröffentlichung

GitHub Actions aktualisiert alle Stationen zweimal täglich und speichert geprüfte Datenstände als ZIP-Anhänge im [Release `weather-data`](https://github.com/LeonGeorgi/rain/releases/tag/weather-data). Der Build lädt den neuesten vollständigen Snapshot; die Messdaten werden nicht in Git eingecheckt. Jeder Push auf `main` prüft, baut und veröffentlicht die Website über GitHub Pages. Pull Requests werden durch CI geprüft. [Betrieb und Workflows](docs/github-pages.md).

```bash
pnpm data:update
pnpm data:validate
pnpm data:coverage
# JMA-Historie vollständig neu abrufen:
pnpm data:update --refresh-history
```

JMA-Dateien beginnen im Abruffenster 1876; das ist keine Aussage über den tatsächlichen Messbeginn einer Station. Vorhandene historische Dateien werden wiederverwendet und zum Jahreswechsel ergänzt. Der Importer dekodiert die originalen CSV-Antworten als Shift-JIS.

DWD-Dateien beginnen beim veröffentlichten Stationsbeginn. Der Importer liest die ZIP-Archive mit `fflate`, übernimmt `RSK` in mm und bewahrt die ursprünglichen `QN_4`-Prüfverfahrenscodes. Historische Archive werden bei jedem Lauf neu gelesen, damit auch jährliche Korrekturen übernommen werden. Nur `historical` geht in die Referenz ein; ein noch nicht im Archiv veröffentlichtes Vorjahr bleibt fehlend. `recent` liefert das laufende Jahr und ist ausdrücklich vorläufig. Zeiträume richten sich nach `Asia/Tokyo` beziehungsweise `Europe/Berlin`; die Tagesdatierung der Quelle bleibt unverändert.

NOAA GHCN-Daily und KNMI werden als vollständige Stationsarchive bei jedem Lauf erneut gelesen. Einheiten, Spuren, Qualitätsflags und Veröffentlichungsverzögerungen sind in [Internationale Daten](docs/international-data.md) dokumentiert. Länder und Datenanbieter sind getrennt modelliert; insgesamt stehen 56 Stationen zur Verfügung.

Stationskennungen, Zahlen, Qualitätscodes und Datumsfolgen werden geprüft. Fehlende DWD-Tage und der Fehlwert `-999` bleiben `null`; ein fehlendes Qualitätskennzeichen `-999` wird intern als 0 gespeichert. Bei einem formal erfolgreichen Abruf mit früherem Endtag oder weniger verwendbaren Tageswerten wird dieselbe Station bis zu dreimal insgesamt abgerufen, mit einer beziehungsweise zwei Sekunden Pause. Jeder Versuch wird gegen den unveränderten veröffentlichten Stand geprüft. Abruf- und Parserfehler behalten die bisherigen anbieterspezifischen Fehlerregeln. Bleibt der Rückschritt bestehen oder schlägt ein Abruf fehl, bricht der gesamte Import vor dem Schreiben ab. Die veröffentlichten Dateien bleiben dann unverändert; es gibt keinen stillen Stations-Fallback.

Rückschritte werden getrennt nach `history` und `current` mit Anbieter, altem/neuem Endtag, Anzahl verwendbarer Tage und bis zu zehn verlorenen Tagen samt alten/neuen Werten und Qualitätsflags protokolliert. Für jeden abgelehnten Versuch speichert der Importer außerdem eine JSON-Diagnose mit den vollständigen alten und neuen betroffenen Datensätzen (normalisierte Tageswerte einschließlich ursprünglicher Flags, keine originalen HTTP-/ZIP-Antworten). Lokal liegen diese unter `.cache/data-update-diagnostics/<Zeitstempel>/`; `DATA_UPDATE_DIAGNOSTICS_DIR` überschreibt das Ziel. Der Update-Workflow bewahrt die Dateien auch bei einem fehlgeschlagenen Import oder später erfolgreichem Retry sieben Tage als Actions-Artefakt auf. Sie werden nicht in `public/data/` veröffentlicht oder in Git eingecheckt. Kann eine Diagnose nicht geschrieben werden, wird dies gemeldet, ohne die Schutzprüfung oder weitere Versuche zu umgehen.

Lokal und im Website-Build liegen die Daten unter `public/data/`, getrennt nach Station und historischem/aktuellem Zeitraum. Dieses Verzeichnis wird von Git ignoriert. `pnpm data:download` lädt den neuesten Release-Snapshot und prüft seine SHA-256-Prüfsumme sowie die Messdateien, bevor es den lokalen Stand ersetzt. Für Veröffentlichungen mit `pnpm data:publish` werden nur der aktuelle und der vorherige vollständige Snapshot aufbewahrt. Japanische IDs bleiben unverändert; DWD-, GHCN- und KNMI-IDs tragen die Präfixe `dwd-`, `ghcn-` beziehungsweise `knmi-`. Ein Manifest enthält Zeiträume und SHA-256-Inhaltsrevisionen. Inhaltlich identische Abrufe behalten ihre bisherigen Dateien und Zeitstempel; nur Änderungen werden neu veröffentlicht. Der Browser lädt ausschließlich diese vorbereiteten Dateien und nutzt seinen HTTP-Cache. Bei einem fehlgeschlagenen Refresh bleiben die bereits angezeigten Daten sichtbar. Es gibt keine zusätzliche Offline-Speicherung. „Aktualisieren“ prüft den veröffentlichten Stand erneut; es startet keinen Import.

Die Karten verwenden gemeinfreie [Natural-Earth-Umrisse](https://www.naturalearthdata.com/) und offizielle JMA-, DWD-, NOAA- und KNMI-Stationskoordinaten. Es werden keine externen Kartenkacheln geladen. [Geometrie und Quellen](src/assets/maps/README.md).

## Methodik und Grenzen

Für die Referenz werden nur vollständige Kalenderjahre verwendet. Das ausgewählte Jahr wird aus der Referenz und den optionalen Vergleichsjahren ausgeschlossen. Die exakte Kurve endet an der ersten Lücke. Sind danach wieder verwendbare Messungen vorhanden, zeigt die kumulative Ansicht sie gestrichelt als Untergrenze; fehlende Tage werden nicht als null Millimeter gerechnet, und Ranglisten bleiben auf den exakten Zeitraum begrenzt. Die Referenz bleibt der gewählte Archivzeitraum und kann auch spätere Jahre enthalten. JMA-Werte benötigen Qualitätscode 8. Beim DWD werden die dokumentierten QN-Verfahren 1, 2, 3, 5, 7, 8, 9 und 10 akzeptiert, jedoch ausschließlich aus dem abgeschlossenen historischen Archiv. QN ist keine Rangskala. Die aktuellen DWD-Werte haben ihre Qualitätskontrolle noch nicht vollständig durchlaufen.

Kumulative Kurven summieren den 29. Februar mit auf; nur sein Achsenpunkt entfällt. Die Jahressumme bleibt erhalten. Vor der Gauß-Glättung wird der 29. Februar entfernt. Vollständige Jahre werden zyklisch geglättet, einschließlich der ausgewählten Jahreskurve. Unvollständige Jahre verwenden vollständige vorhergehende Dezemberwerte, soweit verfügbar; am offenen Ende wird der Kernel neu normiert. Seine letzten 44 Tage sind gestrichelt. Die ausgewählte Kurve endet am ersten fehlenden oder unbrauchbaren Tag.

Quantile werden pro Kalendertag mit linearer Interpolation (Typ 7) berechnet. Die Flächen sind historische Verteilungen, keine Konfidenzintervalle oder Prognosen. Stationsverlegungen, Klimaänderungen und Änderungen von Messverfahren/Tagesgrenzen werden nicht herausgerechnet. Es werden keine verschiedenen Stationen zu einer Stadt-Zeitreihe zusammengefügt. Für Tokyo wurden ursprünglich 1.800 Monatssummen zusätzlich gegen JMA-Monatsdaten geprüft; andere Stationen haben bislang keinen zusätzlichen Monatsabgleich.

## Quellen und Lizenz

- [Japan Meteorological Agency: Datenabruf](https://www.data.jma.go.jp/risk/obsdl/)
- [NOAA NCEI: GHCN-Daily v3](https://doi.org/10.7289/V5D21VHZ)
- [KNMI: tägliche Stationsarchive](https://www.knmi.nl/nederland-nu/klimatologie/daggegevens)
- [DWD Climate Data Center: tägliche Stationsbeobachtungen](https://opendata.dwd.de/climate_environment/CDC/observations_germany/climate/daily/kl/)
- [DWD-Datensatzbeschreibung und Qualitätsverfahren](https://opendata.dwd.de/climate_environment/CDC/observations_germany/climate/daily/kl/BESCHREIBUNG_obsgermany-climate-daily-kl_de.pdf)

Datenbasis der deutschen Auswertungen: Deutscher Wetterdienst, Climate Data Center, tägliche Stationsbeobachtungen, Version v24.3; [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Die Daten werden hier in Jahreskurven, Quantile und Vergleiche umgerechnet. Oberfläche und Exporte enthalten die Quellenangabe; CSV-Dateien enthalten zusätzlich die verwendeten Archiv-URLs. JMA-Daten werden nicht unter die DWD-Lizenz gestellt.

## Struktur und Prüfung

```text
src/App.tsx                Oberfläche, Exporte und Datenladeablauf
src/components/            Diagramm, Kartendialog und Methodik
src/assets/maps/           Lokale Landesumrisse und Quellenangaben
src/lib/                   Stationskatalog, Datenformat und Statistik
src/styles/                Styles
scripts/jma.ts             JMA-CSV-Adapter
scripts/dwd.ts             DWD-Archiv- und Tageswerte-Adapter
scripts/ghcn.ts            NOAA-Festbreitenformat mit ursprünglichen Flags
scripts/knmi.ts            KNMI-ZIP-Archive und RH-Tageswerte
scripts/dataset.ts         Inhaltsrevisionen und Schutz vor Datenverlust
scripts/update-data.ts     Gemeinsamer Import mit Prüfung vor dem Schreiben
scripts/data-release.ts    Geprüfte Release-Snapshots laden und veröffentlichen
scripts/validate-data.ts   Prüfung aller veröffentlichten Dateien
public/data/               Lokale Messwerte und Manifest, nicht versioniert
tests/                     Parser, Qualität, Statistik, Jahreswechsel und Fehlerfälle
.github/workflows/         CI, Datenimport und GitHub Pages
```

`pnpm check` führt Typprüfung, ESLint und Tests aus. Tests decken unter anderem native Qualitätscodes, fehlende Tage gegenüber null Millimetern, falsche Stationen, ZIP-Auswahl, Schaltjahressummen, Gauß-Glättung, länderspezifische Jahreswechsel und den Erhalt veröffentlichter Daten bei Abruffehlern ab. `pnpm data:validate` prüft die tatsächlich veröffentlichten Dateien einschließlich ihrer Inhaltsrevisionen.

