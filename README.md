# orbit
Orbit – persönliches OS als eine iOS-App: Mini-Apps, Widgets, Watch

## Projekt

Das Xcode-Projekt entsteht aus `project.yml` (XcodeGen, `xcodegen generate`); `Orbit.xcodeproj` wird nicht eingecheckt.
Ziele: `Orbit` (App), `OrbitWidgets`, `OrbitWatch` (watchOS-App, in die iOS-App eingebettet) und `OrbitWatchWidgets`.
`Shared/` wird in alle Ziele kompiliert (App-Group-ID, Mini-App-Modelle, Renderer, Speicher). `OrbitTests` enthält die Unit-Tests. iOS 27, watchOS 27, Xcode 27.1 oder neuer.

## App

Orbit öffnet auf einem eigenen Home-Bildschirm mit Uhr, Eingabefeld und Vorschlägen. Unter Settings › Design stehen zwei Gestaltungen zur Wahl: E „Bergsee“ (Milchglas, Violett, Dock) und F „Horizon“ (feste Flächen, Koralle, Mini-Apps auf einer Umlaufbahn); dazu ein Hintergrund (Bergsee, Orbit, Dunes, Coast, Aurora, je hell und Nacht, oder ein Foto aus Fotos). Der Orbit-Knopf öffnet die Seitenleiste mit Home, Apps, Mini-Apps, Kurzbefehlen, Zustand, Logs und Settings; auf dem inneren Display des iPhone Duo steht sie (bzw. in F eine Symbolleiste) links daneben. Mini-Apps, Apps und Settings öffnen sich als eigene Fenster. Die Hintergründe erzeugt `node scripts/wallpapers/export.mjs`.
Links: `orbit://overview` (Home), `orbit://drawer`, `orbit://prompt`, `orbit://apps`, `orbit://settings`, `orbit://logs`, `orbit://miniapp/<id>`, `orbit://widgets` (Bereich) bzw. `orbit://widgets/<id>` (Widget-Vorschau), `orbit://watch`, `orbit://ai`, `orbit://executor`.

## Mini-Apps

Mini-Apps sind JSON-Manifeste, kein kompilierter Code: Format in [`docs/miniapp-format.md`](docs/miniapp-format.md), JSON Schema in [`docs/miniapp.schema.json`](docs/miniapp.schema.json).
Die Datenschlüssel (Schritte, Schlaf, Trainings, Aktivitätsringe, Profil, Gefühle, Fragebögen, EKG, Medikamente, Sehhilfen und jeder lesbare Health-Typ) stehen nur in [`docs/data-bindings.json`](docs/data-bindings.json); `node scripts/generate-bindings.mjs` schreibt daraus die Swift-Registry, die Schlüssel im Schema, den Abschnitt in der Formatbeschreibung und im Executor-Skill (`--check` läuft in den Checks). Unter „Health“ fragt die App einmal nach allen Health-Daten.
Orbit liefert keine Mini-Apps mit: Die App ist Hülle, Datenschicht (Datenschlüssel) und Renderer. Mini-Apps entstehen per KI in der App oder kommen per Executor-Sync (Beispiele wie `steps` und `sleep` in [`docs/examples/`](docs/examples)); ohne Mini-Apps bleiben im Dock nur „Apps“ und auf Home der Vorschlag „New mini-app“. Sie liegen in der App Group, das Widget liest nur von dort. Das Widget „Mini-App“ zeigt jede Mini-App, die Widget-Layouts mitbringt.
Ein Update entfernt die früher eingebaute „Schritte“ (`steps`), wenn sie unverändert ist (sie kommt per Sync zurück); eine geänderte Kopie bleibt als eigene Mini-App.

Die Watch-App zeigt die Mini-Apps des iPhones: Das iPhone schickt Manifeste und Werte per WatchConnectivity, die Watch zeichnet sie mit demselben Renderer und liest Health-Schlüssel selbst aus HealthKit. Die Komplikation „Mini-App“ teilt den Code des iPhone-Widgets (`OrbitWidgets/MiniAppWidget.swift`) und lässt die Mini-App wählen; fehlt sie, steht dort „Mini-app not found – open Orbit to sync“.

Mini-Apps lassen sich in der App per Beschreibung erstellen und ändern („Neue Mini-App“, „Mit KI ändern …“), mit Anthropic, DeepSeek oder Apple Intelligence auf dem Gerät; Vorschau vor dem Speichern, „Ändern …“ für Nachbesserungen. Die API-Schlüssel stehen unter „KI-Anbieter“ und liegen nur im Schlüsselbund des Geräts; mit Schlüssel lädt Orbit die Modellliste des Anbieters. Ohne Schlüssel springt Apple Intelligence ein, wenn das Gerät es kann. Jede Mini-App lässt sich löschen. Details: [`docs/miniapp-format.md`](docs/miniapp-format.md#ki-erstellung).

## Executor

Unter „Executor“ verbindet sich Orbit mit [Executor](https://executor.sh) (OAuth mit PKCE, ersatzweise ein persönliches Token; beides nur im Schlüsselbund). Orbit synchronisiert Mini-Apps aus der Executor-App `orbit` beim Öffnen, per Pull-to-Refresh und mit „Jetzt synchronisieren“. Eigene Mini-Apps und Löschungen überträgt es dorthin („In Executor speichern“), damit alle Agents sie sehen; wurde eine Mini-App auf beiden Seiten geändert, behält Orbit die lokale Version und zeigt einen Konflikt. „An T3 Code senden“ startet einen T3-Code-Thread im Projekt Orbit; die Threads stehen unter „Aufgaben“. Details: [`docs/executor.md`](docs/executor.md).

## Entwicklung

Die Logik ohne Apple-Frameworks (`Shared/`, `Orbit/AI`, `Orbit/Executor`, Navigation, Einrichtungsstatus) und die Tests in `OrbitTests` laufen auch auf Linux, mit der freien Swift-Toolchain: `Package.swift` kompiliert diese Quellen zusammen mit den Tests, wie das Ziel `OrbitTests` in `project.yml`. Code, der Apple-Frameworks braucht, steht hinter `#if canImport(...)`. Neue Dateien in diesen Ordnern nimmt das Paket von selbst auf. Das Paket ist nur für Linux gedacht: auf macOS ist `canImport(HealthKit)` wahr, dann kompiliert `HealthKitTests` mit und braucht `Orbit/Health`, das nicht im Paket ist. Auf macOS laufen die Tests über Xcode bzw. den Simulator-Job.

```sh
.github/orbit/linux-test.sh   # swift build + swift test im Docker-Image swift:6.4.3 (wie in CI)
swift test                    # auf Linux mit einer lokalen Swift-6.4-Toolchain
```

Was wo läuft:

| Wo | Was |
| --- | --- |
| Linux, jeder PR und `main` | Swift-Logiktests, Skript-Tests, ShellCheck, actionlint, Executor-App |
| macOS-Simulator | Build für iOS und watchOS, alle Unit-Tests mit den Apple-SDKs, Screenshots; nur wenn nötig (siehe unten) |
| macOS, `main` | TestFlight-Archiv und Upload |

## CI

Die Apple-Builds laufen auf GitHub-macOS-Runnern (Label `xcode-27`; Repo-Variablen `MACOS_RUNNER`, `MACOS_BUILD_RUNNER` und `XCODE_PATH` überschreiben Runner und Xcode). Skripte und Konfiguration liegen in `.github/orbit/` (`app.json`: Bundle-IDs, App Group, Team, App-Store-Connect-App, TestFlight-Gruppe).

- **Checks** (`orbit-checks.yml`, PRs und `main`): Swift-Logiktests (`linux-test.sh`), Skript-Tests, ShellCheck und actionlint auf Linux.
- **Simulator** (`orbit-simulator.yml`): läuft bei jedem Push auf `main`, manuell und bei PRs, die `Orbit*/`, `Shared/`, `project.yml`, eine `Info.plist`, Entitlements oder den Simulator-Job selbst ändern (`simulator-paths.py`). In `project.yml` eingebundene Dateien außerhalb der App-Ordner (etwa `docs/miniapp-format.md`, `docs/miniapp.schema.json`) zählen mit. Andere Docs, `integrations/`, `*.md` und nur Linux-Dateien (`Package.swift`, `linux-test.sh`) lassen ihn aus; dann steht der Job als übersprungen in der Liste, nicht als ausstehend. Das Label `simulator` am PR erzwingt ihn. Der Job baut für iOS- und watchOS-Simulator, führt die Unit-Tests aus, startet die App (mit Beispieldaten) auf dem neuesten iPhone, dem iPhone Duo (falls der Runner ihn kennt) und der Apple Watch und lädt die Screenshots (leere Übersicht, Start, Übersicht, Mini-Apps `steps` und `sleep` aus `docs/examples`, Widget-Vorschau, Health, Widgets, Watch, KI-Anbieter, Executor; auf der Watch leer, Liste und `steps`) als Artefakt `orbit-screenshots-<run>` hoch.
- **TestFlight** (`orbit-ci.yml`, Push auf `main` mit App-Änderungen oder manuell): baut ein unsigniertes Archiv und verschlüsselt es mit age (das Repo ist öffentlich). Der Job „Sign and upload“ läuft in der Umgebung `orbit-testflight` (nur `main`): Zertifikat und beide Profil-Zips kommen in einen temporären Schlüsselbund, das IPA wird manuell signiert, gegen die Entitlements geprüft und mit dem App-Store-Connect-API-Schlüssel hochgeladen. Buildnummer = Run-Nummer. Danach versucht ein Job ohne Fehlerwirkung, den Build und die Teammitglieder der Gruppe „Orbit Internal“ hinzuzufügen.
- **Runner retry** (`orbit-retry.yml`): startet einen macOS-Job, der keinen Runner bekam, bis zu dreimal neu.

IPA und Signier-Logs liegen nur verschlüsselt in den Artefakten; entschlüsseln mit `age -d -i <identity> <datei>.age`.
Ändern sich Capabilities, müssen die Profile neu erzeugt und die Secrets `IOS_PROFILES_ZIP_BASE64` / `IOS_WATCH_PROFILES_ZIP_BASE64` ersetzt werden.
