# orbit
Orbit – persönliches OS als eine iOS-App: Mini-Apps, Widgets, Watch, Tastatur

## Projekt

Das Xcode-Projekt entsteht aus `project.yml` (XcodeGen, `xcodegen generate`); `Orbit.xcodeproj` wird nicht eingecheckt.
Ziele: `Orbit` (App), `OrbitWidgets`, `OrbitKeyboard`, `OrbitWatch` (watchOS-App, in die iOS-App eingebettet) und `OrbitWatchWidgets`.
`Shared/` wird in alle Ziele kompiliert (App-Group-ID, Mini-App-Modelle, Renderer, Speicher). `OrbitTests` enthält die Unit-Tests. iOS 27, watchOS 26, Xcode 27.1 oder neuer.

## App

Die Seitenleiste (auf schmalen Displays eine Liste) zeigt die Übersicht, die Mini-Apps und unter „Einrichtung“ Widgets, Watch, Tastatur und KI-Anbieter.
Links: `orbit://overview`, `orbit://miniapp/<id>`, `orbit://widgets` (Bereich) bzw. `orbit://widgets/<id>` (Widget-Vorschau), `orbit://watch`, `orbit://keyboard`, `orbit://ai`.

## Mini-Apps

Mini-Apps sind JSON-Manifeste, kein kompilierter Code: Format in [`docs/miniapp-format.md`](docs/miniapp-format.md), JSON Schema in [`docs/miniapp.schema.json`](docs/miniapp.schema.json).
Eingebaute Mini-Apps liegen als `Orbit/MiniApps/<id>.miniapp.json` der App bei; die App installiert sie beim Start in die App Group, das Widget liest nur von dort. Das Widget „Mini-App“ zeigt jede Mini-App, die Widget-Layouts mitbringt.

Mini-Apps lassen sich in der App per Beschreibung erstellen und ändern („Neue Mini-App“, „Mit KI ändern …“), mit Anthropic oder DeepSeek; Vorschau vor dem Speichern, „Ändern …“ für Nachbesserungen. Die API-Schlüssel stehen unter „KI-Anbieter“ und liegen nur im Schlüsselbund des Geräts. Selbst erstellte Mini-Apps lassen sich löschen, eingebaute nach einer Änderung wiederherstellen. Details: [`docs/miniapp-format.md`](docs/miniapp-format.md#ki-erstellung).

## CI

Alles baut auf GitHub-macOS-Runnern (Label `xcode-27`; Repo-Variablen `MACOS_RUNNER`, `MACOS_BUILD_RUNNER` und `XCODE_PATH` überschreiben Runner und Xcode). Skripte und Konfiguration liegen in `.github/orbit/` (`app.json`: Bundle-IDs, App Group, Team, App-Store-Connect-App, TestFlight-Gruppe).

- **Checks** (`orbit-checks.yml`, PRs und `main`): Skript-Tests, ShellCheck und actionlint auf Linux.
- **Simulator** (`orbit-simulator.yml`, PRs): baut für iOS- und watchOS-Simulator, führt die Unit-Tests aus, startet die App (mit Beispieldaten) auf dem neuesten iPhone, dem iPhone Duo (falls der Runner ihn kennt) und der Apple Watch und lädt die Screenshots (Start, Übersicht, Mini-App „Schritte“, Widget-Vorschau, Widgets, Watch, Tastatur, KI-Anbieter) als Artefakt `orbit-screenshots-<run>` hoch.
- **TestFlight** (`orbit-ci.yml`, Push auf `main` mit App-Änderungen oder manuell): baut ein unsigniertes Archiv und verschlüsselt es mit age (das Repo ist öffentlich). Der Job „Sign and upload“ läuft in der Umgebung `orbit-testflight` (nur `main`): Zertifikat und beide Profil-Zips kommen in einen temporären Schlüsselbund, das IPA wird manuell signiert, gegen die Entitlements geprüft und mit dem App-Store-Connect-API-Schlüssel hochgeladen. Buildnummer = Run-Nummer. Danach versucht ein Job ohne Fehlerwirkung, den Build und die Teammitglieder der Gruppe „Orbit Internal“ hinzuzufügen.
- **Runner retry** (`orbit-retry.yml`): startet einen macOS-Job, der keinen Runner bekam, bis zu dreimal neu.

IPA und Signier-Logs liegen nur verschlüsselt in den Artefakten; entschlüsseln mit `age -d -i <identity> <datei>.age`.
Ändern sich Capabilities, müssen die Profile neu erzeugt und die Secrets `IOS_PROFILES_ZIP_BASE64` / `IOS_WATCH_PROFILES_ZIP_BASE64` ersetzt werden.
