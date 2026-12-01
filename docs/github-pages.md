# GitHub Actions und GitHub Pages

Die Website wird aus `LeonGeorgi/rain` über GitHub Pages veröffentlicht. Quellcode liegt in Git; Messdaten liegen als ZIP-Anhänge im [Release `weather-data`](https://github.com/LeonGeorgi/rain/releases/tag/weather-data).

## Workflows

| Datei | Auslöser | Aufgabe |
| --- | --- | --- |
| `.github/workflows/ci.yml` | Pull Requests und Pushes auf andere Branches | Code prüfen, Snapshot laden, Messdateien validieren und Website bauen |
| `.github/workflows/pages.yml` | Push auf `main`, manueller Start oder Aufruf durch Datenworkflow | Snapshot laden, Website prüfen, bauen und veröffentlichen |
| `.github/workflows/update-data.yml` | 00:23 und 12:23 UTC sowie manueller Start | Snapshot laden, Messwerte aktualisieren, validieren und bei Änderungen veröffentlichen |

Der Zeitplan entspricht 09:23 und 21:23 japanischer Zeit. GitHub kann geplante Läufe verzögern. Ein fehlgeschlagener Import, Snapshot-Upload oder Website-Build ändert die bestehende Website nicht. Zeitpläne laufen auf dem Standardbranch.

## Einrichtung und Berechtigungen

- Unter **Settings → Pages → Build and deployment → Source** muss **GitHub Actions** gewählt sein.
- Das Environment `github-pages` muss Deployments von `main` erlauben.
- Der Release `weather-data` ist mit dem geprüften bisherigen Datenstand initialisiert. Er ist als Vorabversion markiert und nicht der neueste Software-Release.
- Der kurzlebige `GITHUB_TOKEN` benötigt zum Laden von Snapshots `contents: read`; nur der Datenjob erhält zum Hochladen und Aufräumen `contents: write`. Es gibt keine Datencommits oder Git-Pushes aus dem Workflow.
- Eigene API-Schlüssel, PAT-Secrets oder Zugangsdaten der Wetterdienste sind nicht erforderlich.

Der Pages-Workflow übernimmt den Basispfad aus `actions/configure-pages`. Das funktioniert sowohl für `/rain/` als auch für eine eigene Domain. Lokal: `pnpm build --base=/rain/` und `pnpm preview --base=/rain/`.

## Release-Snapshots

Ein Snapshot enthält `stations.json` und die 112 Messdateien der 56 Stationen. Sein Name `rain-data-<SHA-256>.zip` enthält die Prüfsumme des gesamten Archivs. Feste ZIP-Zeitstempel sorgen dafür, dass identische Dateien ein identisches Archiv ergeben.

Nur vollständig hochgeladene Snapshots werden geladen. Der neue Snapshot wird zuerst hochgeladen; danach werden ältere Snapshots aufgeräumt. Der aktuelle und der vorherige vollständige Snapshot bleiben erhalten. Ein fehlgeschlagenes Aufräumen wird gemeldet und verhindert die Veröffentlichung des erfolgreichen Uploads nicht.

Der Download prüft Prüfsumme, Archivpfade, Datensätze und Inhaltsrevisionen in einem temporären Verzeichnis, bevor er den lokalen Stand ersetzt. Ein älterer Snapshot lässt sich auch nach Änderungen am Stationskatalog laden; CI und Veröffentlichung prüfen zusätzlich gegen den aktuellen Katalog. Bei fehlenden oder ungültigen Snapshots bricht der Ablauf ab. Ein Actions-Cache ist keine Datenquelle.

## Lokale Arbeit

Zusätzlich zu Node.js und pnpm wird die [GitHub CLI](https://cli.github.com/) benötigt. Einmal mit `gh auth login` anmelden, dann nach einem frischen Checkout:

```bash
pnpm install --frozen-lockfile
pnpm data:download
pnpm data:validate
pnpm dev
```

Die Messdateien liegen lokal und im Build unter `public/data/`. Das Verzeichnis wird von Git ignoriert. Das Frontend lädt dieselben JSON-Dateien wie bisher von der Website und benötigt keinen Zugriff auf die GitHub-API.

Daten lokal aktualisieren und bewusst veröffentlichen:

```bash
pnpm data:download
pnpm data:update
pnpm data:validate
pnpm data:coverage
pnpm data:publish
# Optional: JMA-Historie vollständig neu laden
pnpm data:update --refresh-history
```

Ein bestimmter aufbewahrter Snapshot kann mit `pnpm data:download rain-data-<SHA-256>.zip` geladen werden. `pnpm data:publish` kann ihn anschließend wieder zum aktuellen Stand machen. Vor einer neuen Datenaktualisierung ohne beabsichtigte Rückkehr zunächst den neuesten Snapshot laden.

## Datenformat und Import

Je Station gibt es `<Stationskennung>/history.json` und `current.json`; das Manifest enthält Dateipfade, Zeiträume und SHA-256-Inhaltsrevisionen. Jede Messdatei enthält `schemaVersion`, `stationId`, `revision`, `fetchedAt`, `from`, `to`, `source` und Tageszeilen `[Datum, Niederschlag oder null, Qualitätscode]`. GHCN-Zeilen bewahren zusätzlich die ursprünglichen Mess-/Qualitäts-/Quellenflags als viertes Feld.

Bei JMA bleibt der Originalcode erhalten, beim DWD `QN_4` (fehlendes Kennzeichen als 0). GHCN und KNMI verwenden interne Statuswerte 0 (fehlend/abgelehnt), 1 (verwendbarer Betrag), 2 (Spur, rechnerisch null). Die jeweiligen Regeln und Abrufverzögerungen stehen unter [Internationale Daten](international-data.md).

Vorhandene JMA-Historien werden zum Jahreswechsel ergänzt; `--refresh-history` lädt sie vollständig neu. DWD-, GHCN- und KNMI-Archive werden bei jedem Import neu gelesen, um Korrekturen zu übernehmen. Jahresgrenzen richten sich nach der Stationszeitzone. Am 1. Januar darf das aktuelle Jahr noch leer sein.

Alle Stationen müssen erfolgreich geprüft sein, bevor neue Dateien geschrieben werden. Fehlende Beobachtungen werden nicht als null Millimeter gerechnet. Ein Rückgang verwendbarer Tageswerte oder ein früherer Endtag stoppt den Import nach den vorgesehenen Wiederholungsversuchen. Bisher veröffentlichte Snapshots bleiben dabei erhalten.

Identische Inhalte behalten ihre bisherigen Dateien und Abrufzeitpunkte. Ein unveränderter Snapshot wird nicht erneut hochgeladen und startet kein Deployment. Nach einem neuen Snapshot ruft der Datenworkflow den Pages-Workflow auf. Dieser baut den aktuellen Stand von `main` mit dem neuesten vollständigen Snapshot. Scheitert das Deployment, bleibt der Snapshot gesichert und die vorherige Website online; Pages kann manuell erneut gestartet werden.

Deployments werden nacheinander ausgeführt. Pull Requests werden durch CI geprüft und nicht veröffentlicht. Die verwendeten Actions sind auf vollständige Commit-SHAs festgelegt. Die älteren Datenversionen in der bisherigen Git-Historie werden durch diese Umstellung nicht entfernt.

## Offizielle Dokumentation

- [Release-Anhänge herunterladen](https://cli.github.com/manual/gh_release_download)
- [Release-Anhänge hochladen](https://cli.github.com/manual/gh_release_upload)
- [GitHub Pages mit eigenen Workflows](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages)

[Zurück zur Projektübersicht](../README.md)
