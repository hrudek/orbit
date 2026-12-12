# Orbit: Designrichtung „Horizont-Konsole“

Orbit ist ein persönliches Betriebssystem in einer App. Es hält kleine Mini-Apps (JSON, gezeichnet vom
festen Komponentenkatalog, siehe `docs/miniapp-format.md`) und zeigt sie als lebende Kacheln, Widgets und
Watch-Komplikationen. Später entstehen neue Mini-Apps per KI direkt in Orbit.

Dieses Dokument beschreibt die visuelle Richtung, die Informationsarchitektur für iPhone Duo (äußeres und
inneres Display) und Apple Watch sowie einen Umsetzungsplan für SwiftUI. Die Werte stehen in
[`tokens.json`](tokens.json), die Mockups in [`mockups/`](mockups/).

![Zwei Richtungen](mockups/png/directions.png)

## Zwei Richtungen, eine Empfehlung

| | A · Dämmerung | B · Horizont-Konsole (empfohlen) |
|---|---|---|
| Haltung | weich, atmosphärisch | ruhig, aber präzise und befehlsorientiert |
| Labels | normale Versalien | SF Mono, nummeriert (`01 / IM ORBIT`) |
| Flächen | Glas mit Tönungsschimmer, viel Schatten | dunkleres Glas, Haarlinien, kaum Schatten |
| Befehlsfeld | Suche und KI | Suche, KI und Slash-Befehle (`/neu`, `/widget`, `/watch`) |

B behält die Stimmung von A und ergänzt Struktur. Orbit ist ein Werkzeug, in das man tippt. Mono-Nummern
und Slash-Befehle machen das sichtbar, ohne die Ruhe zu stören. Alle weiteren Mockups zeigen B. A bleibt
als Rückfalloption: Es reicht, die `.crisp`-Regeln in `mockups/build.mjs` wegzulassen.

## Konzept

**Ein Horizont, um den die Mini-Apps kreisen.** Der Hintergrund ist kein Foto. Er ist eine generierte
Szene: der Rand eines Planeten, dahinter Dämmerungslicht, darüber eine einzige gekippte Umlaufbahn mit
einem Mond. Darauf schweben die Mini-Apps als Glaskacheln. Der Name Orbit wird damit zum Bild: Die
eigenen Werkzeuge kreisen um einen ruhigen Mittelpunkt.

### Prinzipien

1. **Daten zuerst.** Jede Kachel zeigt ihren Live-Wert groß (gerundete Ziffern mit fester Breite).
   Name und Symbol sind nur Beschriftung.
2. **Ruhe vor Dichte.** Ein Hintergrund, eine Akzentfarbe (Aurora-Violett) für KI und Hauptaktionen,
   sonst nur die Tönung der jeweiligen Mini-App.
3. **Befehl statt Menü.** Ein Feld am unteren Rand (Daumenreichweite) findet, öffnet und erstellt.
   Dasselbe Feld wird in einer geöffneten Mini-App zu „… mit KI ändern“.
4. **Tönung als Atmosphäre.** Öffnet man eine Mini-App, wird der Horizont weichgezeichnet und in ihre
   Farbe getaucht. Man ist dann sichtbar „in“ ihr.
5. **Nativ.** Liquid Glass, SF Symbols, Dynamic Type, Hell und Dunkel, Reduce Motion und Transparency
   respektiert. Nichts, was SwiftUI nicht direkt kann.

### Was vom Executor-Screen übernommen wurde und was nicht

Der Executor-Prototyp diente nur als Stimmungsreferenz.

- **Übernommen (Stimmung):** ruhige Dämmerungsfarben (Lavendel, Pfirsich, tiefes Indigo), weiches
  Milchglas, ein zentrales „Finde eine App“-Feld, eine Leiste angepinnter Apps und eine stille
  Seitenleiste mit Geräten.
- **Bewusst anders:**
  - Kein Landschaftsbild mit Bergen und See. Stattdessen ein grafischer Planetenhorizont mit Umlaufbahn,
    komplett aus Verläufen und Vektoren.
  - Auf dem Telefon keine Riesenuhr, die Statusleiste zeigt die Zeit schon. Oben stehen Begrüßung,
    Tagesstatus und die **Tagesbahn**: ein Bogen über den Tag mit dem Jetzt-Punkt und farbigen Punkten
    für Ereignisse aus Mini-Apps (Fokusblöcke, erreichte Ziele).
  - Das Suchfeld sitzt unten statt in der Mitte (Einhandbedienung) und ist zugleich der KI-Prompt.
  - Das Dock wird auf dem Telefon zu Live-Kacheln. Ein echtes Dock gibt es nur auf dem breiten inneren
    Display.
  - Mono-Labels, Nummerierung und Slash-Befehle kommen nicht aus Executor (siehe unten).

### Weitere Inspiration

Alle Punkte sind Anleihen an Haltung oder Prinzip. Kein Layout und kein Asset ist kopiert.

- **Anomaly (Team hinter opencode, [anoma.ly](https://anoma.ly), [opencode.ai](https://opencode.ai)) und
  [terminal.shop](https://terminal.shop):** Befehle sind die Oberfläche. Knappe, selbstbewusste Sprache,
  Mono-Typografie als Akzent, nummerierte Labels („01 / …“), Zurückhaltung und starker Kontrast. Orbit
  übernimmt davon Mono-Labels, Nummern, Tastenhinweise (`/`) und Slash-Befehle im Befehlsfeld. (Dass
  terminal.shop zum selben Team gehört, steht nicht auf diesen Seiten selbst; es ist hier nur als
  Stilreferenz genannt.)
- **Flighty:** Live-Status als Hauptsache und Glanzpunkte im Sperrbildschirm. Daraus folgt bei Orbit:
  Kacheln, Widgets und Komplikationen zeigen denselben Wert in derselben Form.
- **Things 3:** Viel Luft, klare Typohierarchie, schnelle Eingabe von überall. Vorbild für das immer
  erreichbare Befehlsfeld.
- **Halide:** Instrumentenhafte Präzision bei Zahlen und Anzeigen. Vorbild für Ziffern mit fester Breite,
  Ringe und Messbalken.
- **Play (Apple Design Award 2025, Innovation):** Native SwiftUI-Bausteine statt Mockup-Bilder. Vorbild
  für den KI-Entwurf, der als echte, gerenderte Vorschau erscheint und nicht als Textbeschreibung.
- **CapWords (Apple Design Award 2025, Delight and Fun):** Kleine, taktile Belohnungen. Vorbild für den
  Moment „Ziel erreicht“: Der Ring schließt sich, ein Lichtpunkt läuft einmal um, dazu Haptik.

Mit „Anomaly“ ist das Unternehmen hinter opencode gemeint, nicht eine der gleichnamigen Apps im App Store.

## Informationsarchitektur

```
Orbit
├── Start (Startseite)
│   ├── Kopf: Datum · Begrüßung · Tagesstatus · Tagesbahn
│   ├── 01 / Im Orbit: angepinnte Mini-Apps als Live-Kacheln (eine Hero-Kachel, sonst 2 Spalten)
│   ├── Kachel „Neue Mini-App“ (öffnet das Befehlsfeld im KI-Modus)
│   └── unten: [Alle Mini-Apps] [Befehlsfeld  /  Mikrofon]
├── Alle Mini-Apps (Raster, Suche, Anpinnen, Reihenfolge)
├── Mini-App (Vollbild aus `layout`)
│   ├── Zurück · Titel mit Symbol · Mehr (Widget-Vorschau, Anpinnen, Manifest ansehen, Löschen)
│   ├── Layout aus dem Manifest auf Tönungs-Atmosphäre
│   ├── Orbit-eigene Zusätze unter dem Layout: Verlauf (Woche), „Als Widget & auf der Watch“
│   └── unten: Befehlsfeld „<Name> mit KI ändern …“
├── Befehlsfeld / KI (Overlay)
│   ├── Gefunden: passende Mini-Apps
│   ├── Mit KI erstellen: Entwurf als echte Vorschau + Verfeinern-Chips + Verwerfen/Hinzufügen
│   └── Slash-Befehle: /neu, /widget, /watch, /teilen
├── KI-Entwürfe (nur inneres Display als eigener Punkt, sonst unter „Alle“)
└── Einstellungen (Profil-Knopf oben rechts): Hintergrund, Daten-Freigaben, Geräte
```

### iPhone Duo: äußeres Display (kompakt)

Eine Spalte, Navigation per Stack. Die Startseite ist die Wurzel. Das Befehlsfeld schwebt immer unten.
Mockups: [Start dunkel](mockups/png/home-outer-dark.png), [Start hell](mockups/png/home-outer-light.png),
[Schritte geöffnet](mockups/png/miniapp-steps-dark.png), [Befehlsfeld/KI](mockups/png/command-ai-dark.png).

### iPhone Duo: inneres Display (breit)

Zwei Spalten mit `NavigationSplitView`:

- **Seitenleiste** (schwebendes Glas, 252 pt): Marke, Suchen, Start, Alle Mini-Apps, KI-Entwürfe,
  `01 / Angepinnt`, `02 / Geräte` (iPhone Duo, Apple Watch mit Verbindungspunkt).
- **Inhalt:** große Uhr und Datum mit Tagesstatus, mittiges Befehlsfeld, Kacheln in 3 Spalten und ein
  Dock mit angepinnten Mini-Apps, „Alle“ und einer KI-Taste. Wählt man eine Mini-App, ersetzt sie den
  Inhalt. Die Seitenleiste bleibt.

Beim Aufklappen bleibt der Zustand erhalten: Eine auf dem äußeren Display geöffnete Mini-App erscheint
innen rechts mit der Seitenleiste daneben.
Mockups: [inneres Display hell](mockups/png/home-inner-light.png), [inneres Display dunkel](mockups/png/home-inner-dark.png).

Die genaue Auflösung der Duo-Displays war beim Entwurf nicht bekannt. Die Mockups nehmen 402 × 874 pt
(außen) und 832 × 720 pt (innen) an. Das Layout richtet sich nach der Size Class, nicht nach festen Maßen.

### Apple Watch

- **App:** Liste der angepinnten Mini-Apps. Jede Seite zeigt den Hauptwert als Ring mit Zahl, schwarzer
  Grund mit Tönungsschimmer oben (watchOS-typisch, OLED). Dazu eine Glas-Taste „Alle Mini-Apps“.
- **Komplikationen:** aus den Manifest-Layouts `accessoryCircular`, `accessoryRectangular` und
  `accessoryInline`. Ringe ohne Glühen, damit sie im Always-On-Modus ruhig bleiben.

Mockup: [Watch](mockups/png/watch-dark.png).

## Interaktion

**Startseite.** Kacheln zeigen Live-Werte und aktualisieren sich mit `numericText`-Übergang. Tippen
öffnet die Mini-App mit Zoom-Übergang aus der Kachel. Langes Drücken öffnet ein Kontextmenü: Anpinnen,
Widget hinzufügen, Mit KI ändern. Die erste angepinnte Mini-App wird zur breiten Hero-Kachel. Unter dem
Befehlsfeld laufen die Kacheln weich in einen Verlauf aus.

**Befehlsfeld.** Ein Tipp morpht das Feld (Liquid Glass `glassEffectID`) über die Tastatur. Der
Hintergrund wird abgedunkelt und weichgezeichnet. Die Eingabe filtert zuerst vorhandene Mini-Apps
(„Gefunden“). Passt nichts genau, bietet Orbit „Mit KI erstellen“ an. Das Modell erzeugt ein Manifest,
der Validator prüft es, und der Entwurf erscheint als **echt gerenderte Kachel**, nicht als Text.
Verfeinern-Chips schicken Folgeanweisungen. „Zu Orbit hinzufügen“ speichert das Manifest in der App
Group, „Verwerfen“ legt es unter KI-Entwürfe ab. Mit `/` am Anfang wechselt das Feld in den
Befehlsmodus.

**Mini-App öffnen.** Das Layout aus dem Manifest liegt ohne zusätzliche Karte auf der Tönungs-Atmosphäre.
Darunter fügt Orbit eigene, einheitliche Bausteine an: Wochenverlauf (wenn es Verlaufsdaten gibt) und
„Als Widget & auf der Watch“ mit Vorschau. Das Feld unten heißt jetzt „Schritte mit KI ändern …“ und
schickt das aktuelle Manifest als Kontext mit.

**Widgets.** Klein und mittel kommen aus `systemSmall` und `systemMedium`. Der Hintergrund ist Glas mit
einem Tönungsverlauf. Unter getönten oder klaren Home-Bildschirm-Stilen von iOS greift
`widgetAccentable`: Ring und Zahl bleiben lesbar. Sperrbildschirm: `accessoryCircular` als
Kapazitäts-Gauge, `accessoryRectangular` mit Balken, `accessoryInline` neben dem Datum.
Mockups: [Home-Bildschirm](mockups/png/widgets-home-dark.png), [Sperrbildschirm](mockups/png/lockscreen-dark.png).

**Watch.** Digital Crown blättert zwischen Mini-Apps. Tippen auf den Ring öffnet Details. Komplikationen
öffnen direkt die passende Mini-App.

## Renderer-Standards

Wie die Katalog-Komponenten ohne weitere Angaben aussehen (Details in `tokens.json` → `component`):

| Komponente | Standard |
|---|---|
| `vstack` / `hstack` | Abstand 8, zentriert |
| `text` | `body`, Label-Primärfarbe. `secondary`/`tertiary` nutzen die Label-Token. |
| `number` | `title`, fett, SF Rounded, Ziffern mit fester Breite, Übergang `numericText` |
| `ring` | Linienstärke 9 % der Größe (6–24), Spur Tönung 16 %, Winkelverlauf zu hellerer Tönung, runde Enden, weiches Glühen (nicht in Widgets/Watch), über 100 % eine zweite Runde |
| `progress` | 8 pt hoch, Kapsel, Spur Tönung 18 %, Verlauf |
| `gauge` | Sperrbildschirm: `accessoryCircularCapacity`. Sonst wie `ring` mit Stärke 6. |
| `symbol` | `title3`, hierarchisch, Tönung |
| `divider` | 0,5 pt, tertiär 50 % |
| Layout-Wurzel | Abstand 24, kein eigener Hintergrund |

Die Manifest-Tönungen (`green`, `cyan`, …) bilden auf eine eigene, abgestimmte Palette mit Hell- und
Dunkelwert ab statt auf die rohen Systemfarben. So bleiben sie auf dem Horizont lesbar. Das Format ändert
sich dadurch nicht.

## Mockups

Die Mockups sind eigenständiges HTML/CSS ohne externe Abhängigkeiten (Hintergrund, Icons und Marke sind
generiertes SVG). `mockups/build.mjs` erzeugt die HTML-Dateien und rendert sie mit einem lokalen
Headless-Chrome nach `mockups/png/` (3× für Telefon-Bildschirme, 2× für breite Tafeln):

```sh
node docs/design/mockups/build.mjs            # sucht Playwrights chrome-headless-shell
node docs/design/mockups/build.mjs /pfad/zu/chrome
```

Die Icons sind eigene Nachzeichnungen der Bedeutung der SF Symbols. In der App werden die echten SF
Symbols verwendet (`figure.walk`, `drop`, `moon`, `scope`, `checklist`, `hourglass`, `sparkles`,
`square.grid.2x2`). Die Schrift in den PNGs ist ein Ersatz, weil SF Pro auf Linux fehlt.

Bis auf „Schritte“ sind alle Mini-Apps in den Mockups (Wasser, Schlaf, Fokus, Einkauf, Weihnachten,
Urlaub) nur Beispiele. Sie brauchen Datenschlüssel und Eingaben, die das Format noch nicht hat.

## Umsetzungsplan (Folge-Einheit)

Baut auf PR #3 (`orbit-v0/2-miniapp-host`) auf. Reihenfolge = Abhängigkeit. Jeder Punkt ist ein
landbarer Commit.

1. **Tokens in Swift** – `Shared/Design/OrbitTokens.swift`: Abstände, Radien, Textstile
   (`Font.orbitMonoLabel`, `.orbitValue`), Federkurven. Farben als Asset-Katalog-Farben mit Hell und
   Dunkel (`Shared/Design/OrbitColors.xcassets`: `OrbitLabel*`, `OrbitAccent`, `Tint/*`). Gemeinsam für
   App, Widgets und Watch.
2. **Renderer-Standards** – `Shared/MiniApp/MiniAppRenderer.swift`: `MiniAppColor.color(tint:)` auf die
   Orbit-Palette umstellen. Ring mit Spur, `AngularGradient`, runden Enden, optionalem Glühen über eine
   Umgebungsvariable `miniAppGlow` (aus in Widgets und auf der Watch) und Überlauf-Runde. Progress-Stil,
   Zahlen mit `.rounded` und `monospacedDigit` plus `contentTransition(.numericText())`, Standardabstand
   8. `MiniAppWidgetBackground` auf Glas mit Tönungsverlauf umstellen. Tests: bestehende
   Renderer-/Snapshot-Tests in `OrbitTests` anpassen.
3. **Horizont-Hintergrund** – `Orbit/Design/HorizonBackground.swift`: `Canvas` mit Himmelsverlauf,
   Sonnenglühen, Planet, Bahn (hinterer Teil verdeckt) und Sternen (deterministischer Seed). Parameter
   `limb` und `sunX`. Mond-Animation über `TimelineView`, aus bei Reduce Motion und Low Power.
   Variante `.atmosphere(tint:)` mit Blur und Tönung für geöffnete Mini-Apps.
4. **Startseite** – `Orbit/ContentView.swift` aufteilen in `Orbit/Home/HomeView.swift` (Kopf,
   Tagesbahn, Kacheln), `Orbit/Home/MiniAppTile.swift` (rendert `systemSmall`/`systemMedium` als
   Kachel mit Glas und Mono-Index) und `Orbit/Home/DayArc.swift`. Angepinnte Reihenfolge in
   `OrbitModel` speichern (App Group, eigener Schlüssel, kein Formatwechsel).
5. **Befehlsfeld** – `Orbit/Command/CommandBar.swift` (schwebend, `.glassEffect(.regular.interactive())`,
   `GlassEffectContainer` + `glassEffectID` für das Morphen) und `Orbit/Command/CommandPanel.swift`
   (Gefunden, Slash-Befehle). Der KI-Teil ist zuerst ein Platzhalter („Bald: Mit KI erstellen“), bis es
   die KI-Einheit gibt.
6. **Mini-App-Bildschirm** – `Orbit/MiniAppScreen.swift`: Atmosphäre-Hintergrund, Titel mit
   Symbol-Badge, Zoom-Übergang (`matchedTransitionSource` + `.navigationTransition(.zoom)`),
   Widget-Karte, Befehlsfeld im Kontextmodus. Der Wochenverlauf folgt erst, wenn ein Verlaufs-Datenschlüssel
   existiert.
7. **Inneres Display** – `ContentView` als `NavigationSplitView` mit `Orbit/Home/Sidebar.swift` und Dock
   (`Orbit/Home/Dock.swift`). Auswahl bleibt beim Wechsel der Size Class erhalten.
8. **Widgets** – `OrbitWidgets/OrbitWidgets.swift`: `containerBackground` mit dem neuen Hintergrund,
   `widgetAccentable()` auf Ring und Zahl, Glühen aus. Sperrbildschirm-Familien unverändert, aber mit den
   neuen Ring-Standards.
9. **Watch** – `OrbitWatch/OrbitWatchApp.swift`: vertikale Seiten pro angepinnter Mini-App (Ring + Zahl,
   Tönungsschimmer), Taste „Alle Mini-Apps“. `OrbitWatchWidgets/OrbitWatchWidgets.swift`: neue
   Ring-Standards, Glühen aus.
10. **Icon und Feinschliff** – App-Icon aus der Orbit-Marke (Planet mit Bahn auf dem Horizont,
    `Orbit/Assets.xcassets`, `OrbitWatch/Assets.xcassets`), Haptik, Reduce-Transparency-Fallback
    (solide Flächen statt Glas), Screenshots beider Duo-Displays in CI vergleichen.

Nicht Teil dieser Folge-Einheit: KI-Erzeugung von Manifesten, neue Datenschlüssel (Wasser, Schlaf …),
interaktive Komponenten (Knöpfe, Zähler). Sie brauchen jeweils eine Formatänderung.
