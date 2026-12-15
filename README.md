# orbit
Orbit – persönliches OS als eine iOS-App: Mini-Apps, Widgets, Watch

## Projekt

Das Xcode-Projekt entsteht aus `project.yml` (XcodeGen, `xcodegen generate`); `Orbit.xcodeproj` wird nicht eingecheckt.
Ziele: `Orbit` (App), `OrbitWidgets`, `OrbitWatch` (watchOS-App, in die iOS-App eingebettet) und `OrbitWatchWidgets`.
`Shared/` wird in alle Ziele kompiliert (App-Group-ID, App-Modelle, Renderer, Speicher). `OrbitTests` enthält die Unit-Tests (nur Linux, siehe unten). iOS 27, watchOS 27, Xcode 27.1 oder neuer.

## App

Orbit öffnet auf einem eigenen Home-Bildschirm mit Uhr, Eingabefeld und Dock im Design „Bergsee“ (Milchglas, Violett). Der Orbit-Knopf öffnet die Seitenleiste mit Home, Apps und den angehefteten Mini-Apps und Kurzbefehlen; auf dem inneren Display des iPhone Duo steht sie links daneben. Unten in der Seitenleiste stehen das erkannte iPhone und das Layout, daneben das Zahnrad zu Settings. Apps und Settings öffnen sich neben der Seitenleiste statt als eigene Fenster, Mini-Apps im Vollbild. Settings ist eine Spalte: Status (jede Verbindung öffnet ihre Seite), Hintergrund (Bergsee, Orbit, Dunes, Coast, Aurora, je hell und Nacht, oder ein Foto aus Fotos), AI providers (jeder mit eigener Seite: Anmeldung oder Schlüssel, Modell, Test, Standard), „Recently deleted“ (gelöschte Apps wiederherstellen), „This iPhone“ und unter „Diagnostics“ die „Logs“. Die Hintergründe erzeugt `node scripts/wallpapers/export.mjs`.
Links: `orbit://overview` (Home), `orbit://drawer`, `orbit://prompt`, `orbit://apps`, `orbit://settings`, `orbit://logs`, `orbit://miniapp/<id>`, `orbit://widgets` (Bereich) bzw. `orbit://widgets/<id>` (Widget-Vorschau), `orbit://watch`, `orbit://ai`, `orbit://executor`.

## Mini-Apps

Mini-Apps sind JSON-Manifeste, kein kompilierter Code: Format in [`docs/miniapp-format.md`](docs/miniapp-format.md), JSON Schema in [`docs/miniapp.schema.json`](docs/miniapp.schema.json).
Die Datenschlüssel (Schritte, Schlaf, Trainings, Aktivitätsringe, Profil, Gefühle, Fragebögen, EKG, Medikamente, Sehhilfen und jeder lesbare Health-Typ) stehen nur in [`docs/data-bindings.json`](docs/data-bindings.json); `node scripts/generate-bindings.mjs` schreibt daraus die Swift-Registry, die Schlüssel im Schema, den Abschnitt in der Formatbeschreibung und im Executor-Skill (`--check` läuft in den Checks). Unter „Health“ fragt die App einmal nach allen Health-Daten.
Orbit liefert keine Mini-Apps mit: Die App ist Hülle, Datenschicht (Datenschlüssel) und Renderer. Web-Apps (formatVersion 2) laufen in einem WKWebView (Netz über https erlaubt, eigener Speicher pro App) und lesen und ändern Kalender und Erinnerungen über `window.orbit` (Löschen fragt nach) ([`docs/orbit.d.ts`](docs/orbit.d.ts)). Jede Mini-App ist eine eigene Executor-App (`Orbit · <Name>`, Slug `orbit-…`, mit `orbit.json` und `ui/`); sie entsteht per KI in der App oder durch einen Agent mit dem Skill `orbit-app` und kommt per Executor-Sync aufs Telefon (Beispiele wie `steps` und `sleep` in [`docs/examples/`](docs/examples)); ohne Mini-Apps bleiben im Dock nur „Apps“ und auf Home der Vorschlag „New mini-app“. Sie liegen in der App Group, das Widget liest nur von dort. Das Widget „Mini-App“ zeigt jede Mini-App, die Widget-Layouts mitbringt.
Ein Update auf dieses Modell löscht einmal alle Mini-Apps früherer Builds samt Verlauf und Sync-Zustand; installierte Executor-Apps bleiben.

Die Watch-App zeigt die Mini-Apps des iPhones: Das iPhone schickt Manifeste und Werte per WatchConnectivity, die Watch zeichnet sie mit demselben Renderer und liest Health-Schlüssel selbst aus HealthKit. Die Komplikation „Mini-App“ teilt den Code des iPhone-Widgets (`OrbitWidgets/MiniAppWidget.swift`) und lässt die Mini-App wählen; fehlt sie, steht dort „Mini-app not found – open Orbit to sync“.

Mini-Apps lassen sich in der App per Beschreibung erstellen und ändern („New Mini-App“, „Edit with AI …“), mit Anthropic, DeepSeek, ChatGPT (Anmeldung mit dem Abo) oder Apple Intelligence auf dem Gerät; Vorschau vor dem Speichern, „Edit request“ für Nachbesserungen. Die API-Schlüssel stehen unter „AI providers“ und liegen nur im Schlüsselbund des Geräts; mit Schlüssel lädt Orbit die Modellliste des Anbieters. Ohne Schlüssel springt Apple Intelligence ein, wenn das Gerät es kann. Jede Mini-App lässt sich löschen. Details: [`docs/miniapp-format.md`](docs/miniapp-format.md#ki-erstellung).

## Executor

Unter „Executor“ verbindet sich Orbit mit [Executor](https://executor.sh) (OAuth mit PKCE, ersatzweise ein persönliches Token; beides nur im Schlüsselbund). Orbit synchronisiert beim Öffnen, per Pull-to-Refresh und mit „Sync now“: `appManagement.list` findet die `orbit-`-Apps, `apps.source` lädt die aktive Version, die dann offline läuft. Was die KI in der App baut oder ändert, veröffentlicht Orbit als Executor-App (`appManagement.create`, `commit`, `deploy`); wurde die App anderswo geändert, bleibt die Änderung ein Entwurf. Der Verlauf sind Executors Versionen (`apps.versions`, Zurückrollen mit `apps.activate`); Löschen entfernt die Executor-App. „Send to T3 Code“ startet einen T3-Code-Thread im Projekt Orbit; die Threads stehen unter „Tasks“. Details: [`docs/executor.md`](docs/executor.md).

## Orbit forken

Von Hand anpassen (Signierung und CI):

- Bundle-IDs und Team: `bundleIdPrefix`, `DEVELOPMENT_TEAM` und die `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml`, App Group und iCloud-Container in `Shared/OrbitShared.swift` und den `*.entitlements`, dazu `.github/orbit/app.json` (Bundle-IDs, App Group, Team, App-Store-Connect-App, TestFlight-Gruppe).
- `ORBIT_REPOSITORY` in `project.yml` auf das eigene `owner/repo`: Dort öffnet T3 Code PRs mit nativen Änderungen.
- CI: Repo-Variable `APPLE_TEAM_ID`, Secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_BASE64` (App-Store-Connect-API-Schlüssel), `IOS_CERTIFICATE_P12_BASE64`, `IOS_CERTIFICATE_PASSWORD`, `IOS_PROFILES_ZIP_BASE64`, `IOS_WATCH_PROFILES_ZIP_BASE64`.

Automatisch nach der Anmeldung bei Executor (Settings › Executor › „Detected“, mit „Re-detect“): die Organisation (aus `whoami`, für die URL eines persönlichen Tokens), das T3-Code-Konto (aus Executors `search`; bei mehreren das erste, wählbar) und das T3-Code-Projekt für Änderungen an Orbit (Repository aus `ORBIT_REPOSITORY`, sonst der Titel „Orbit“, sonst „No project“ mit einmaligem Hinweis). Ohne T3-Code-Konto bleiben Aufgaben und Builds in T3 Code aus.

## Entwicklung

Die Logik ohne Apple-Frameworks (`Shared/`, `Orbit/AI`, `Orbit/Executor`, Navigation, Einrichtungsstatus) und die Tests in `OrbitTests` laufen auch auf Linux, mit der freien Swift-Toolchain: `Package.swift` kompiliert diese Quellen zusammen mit den Tests, Code, der Apple-Frameworks braucht, steht hinter `#if canImport(...)`. Neue Dateien in diesen Ordnern nimmt das Paket von selbst auf. Die Tests laufen nur dort; `project.yml` hat kein Testziel.

```sh
.github/orbit/linux-test.sh   # swift build + swift test im Docker-Image swift:6.4.3 (wie in CI)
swift test                    # auf Linux mit einer lokalen Swift-6.4-Toolchain
```

Was wo läuft:

| Wo | Was |
| --- | --- |
| Linux, jeder PR und `main` | Swift-Logiktests, Skript-Tests, ShellCheck, actionlint, Executor-App |
| macOS-Simulator, PRs | Smoke-Test: Build (mit Watch-App und Widgets), Start auf einem iPhone, ein Screenshot; nur wenn nötig (siehe unten) |
| macOS, nach Merges auf `main` und nachts (blockiert nichts) | Erweiterte Tests: Apple-only-Unit-Tests, iPhone Duo (Home), Apple-Watch-App, wenige Screenshots |
| macOS, `main` | TestFlight-Archiv und Upload |

## CI

Die Apple-Builds laufen auf GitHub-macOS-Runnern (Label `xcode-27`; Repo-Variablen `MACOS_RUNNER`, `MACOS_BUILD_RUNNER` und `XCODE_PATH` überschreiben Runner und Xcode). Skripte und Konfiguration liegen in `.github/orbit/` (`app.json`: Bundle-IDs, App Group, Team, App-Store-Connect-App, TestFlight-Gruppe).

- **Checks** (`orbit-checks.yml`, PRs und `main`): Swift-Logiktests (`linux-test.sh`), Skript-Tests, ShellCheck und actionlint auf Linux.
- **Simulator** (`orbit-simulator.yml`): läuft manuell und bei PRs (nicht mehr nach dem Merge auf `main`: der PR hat denselben Code schon getestet, und der TestFlight-Build kompiliert `main` erneut), die `Orbit*/`, `Shared/`, `project.yml`, eine `Info.plist`, Entitlements oder den Simulator-Job selbst ändern (`simulator-paths.py`). In `project.yml` eingebundene Dateien außerhalb der App-Ordner (etwa `docs/miniapp-format.md`, `docs/miniapp.schema.json`) zählen mit. Andere Docs, `integrations/`, `*.md` und nur Linux-Dateien (`Package.swift`, `linux-test.sh`, `OrbitTests/`) lassen ihn aus; dann steht der Job als übersprungen in der Liste, nicht als ausstehend. Das Label `simulator` am PR erzwingt ihn. Er blockiert keinen Merge, getestet wird auf dem Gerät über TestFlight. Der Job baut die App einmal für einen iPhone-Simulator (Watch-App und Widgets sind eingebettet), prüft die App-Intents-Metadaten des App-Pickers, startet die App mit Beispieldaten und schlägt fehl, wenn sie die Übersicht nicht innerhalb von 60 s zeigt oder abstürzt. Ein Screenshot und die Logs landen im Artefakt `orbit-simulator-<run>`. Ein Watchdog beendet ihn nach 18 Minuten.
- **Extended tests** (`orbit-extended.yml`): laufen im Hintergrund nach Pushes auf `main`, die App, Projekt oder die Apple-only-Tests ändern (`simulator-paths.py --extended`), jede Nacht und manuell; nur der neueste Commit läuft, ältere Läufe werden abgebrochen. Weder PRs noch TestFlight warten darauf. Der Job baut Orbit einmal (Watch-App und Widgets eingebettet) und führt dann einzeln aus: die Unit-Tests, die nur auf dem Simulator laufen (Schema `OrbitTests` mit `HealthKitTests` und `PermissionMappingTests`; der Rest von `OrbitTests/` läuft schon auf Linux), Home auf dem iPhone Duo (ohne Duo im Xcode auf dem neuesten iPhone) und die Watch-App auf einer Apple Watch. Die Geräte wählt `simulators.py`. Screenshots und Logs landen im Artefakt `orbit-extended-<run>`. Jeder Schritt hat ein eigenes Zeitlimit; ein guter Lauf dauert etwa 15 Minuten, der Job endet spätestens nach 30. Schlägt ein Lauf auf `main` fehl, öffnet der Job ein Issue mit dem Label `extended-tests` (oder kommentiert das offene) mit Run-Link und fehlgeschlagenem Schritt; der nächste grüne Lauf schließt es. Der Smoke-Test baut das Schema `OrbitTests` nicht.
- **TestFlight** (`orbit-ci.yml`, Push auf `main` mit App-Änderungen oder manuell, nur auf `main`; auf anderen Branches wird der Lauf übersprungen): Es läuft immer nur ein Build; landen währenddessen mehrere Merges, folgt nur der neueste wartende Lauf (er enthält alle), ältere wartende entfallen, ein laufender wird nie abgebrochen. Ein einziger macOS-Job „Build, sign and upload“ in der Umgebung `orbit-testflight` (nur `main`) wartet nur einmal auf einen Runner: Er baut ein unsigniertes Archiv, dann kommen Zertifikat und beide Profil-Zips in einen temporären Schlüsselbund, das IPA wird aus dem lokalen Archiv manuell signiert, gegen die Entitlements geprüft und mit dem App-Store-Connect-API-Schlüssel hochgeladen. Buildnummer = Run-Nummer. Danach versucht ein Job ohne Fehlerwirkung, den Build und die Teammitglieder der Gruppe „Orbit Internal“ hinzuzufügen.
- **Runner retry** (`orbit-retry.yml`): startet einen macOS-Job, der keinen Runner bekam, bis zu dreimal neu.

IPA und Signier-Logs liegen nur verschlüsselt in den Artefakten; entschlüsseln mit `age -d -i <identity> <datei>.age`.
Ändern sich Capabilities, müssen die Profile neu erzeugt und die Secrets `IOS_PROFILES_ZIP_BASE64` / `IOS_WATCH_PROFILES_ZIP_BASE64` ersetzt werden.
