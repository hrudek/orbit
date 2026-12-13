# Orbit: Design „Bergsee“ (E) · Runde 7 „Orbit OS“

Orbit ist ein persönliches Betriebssystem in einer App. Es hält kleine Mini-Apps (JSON, gezeichnet vom
festen Komponentenkatalog, siehe `docs/miniapp-format.md`) und zeigt sie in der App, als Widgets und als
Watch-Komplikationen.

**Entschieden: Richtung E „Bergsee“**, in Runde 7 verfeinert: Wer Orbit öffnet, soll nicht in einer App
landen, sondern auf dem Home-Bildschirm eines eigenen Betriebssystems. Die Eingabe ist der Haupteingang,
Einstellungen und Zustand liegen hinter dem Orbit-Knopf, und Mini-Apps öffnen sich als eigenständige Apps.
Alle UI-Texte in den Mockups sind Englisch (die App wird englisch zuerst).

![Alle Bildschirme in E, hell und Nacht](mockups/png/overview-e.png)

Werte stehen in [`tokens.json`](tokens.json), die Mockups in [`mockups/`](mockups/) und die
Hintergrund-Assets für die App in [`assets/`](assets/). Zur Auswahl stehen außerdem vier weitere
Hintergründe ([Übersicht](mockups/png/overview-wallpapers.png)) und die frische Alternative F
([Übersicht](mockups/png/overview-f.png)).

## Prinzipien

1. **Ein eigenes Betriebssystem, kein App-Fenster.** Beim Öffnen sieht man nur Hintergrund, Uhr, Datum
   und das Eingabefeld. Es gibt keine Markenleiste, keine Kopfzeile und keine Zustands-Chips. Orbit kopiert
   nicht den iPhone-Home-Bildschirm: Es gibt kein Symbolraster auf der Startseite, sondern die Eingabe.
2. **Eingabe zuerst.** Das Feld „Ask, tell, or build anything“ ist das größte und hellste Element unter
   der Uhr, mit ✦-Symbol, Mikrofon und einem weichen Akzent-Halo. Darunter stehen höchstens drei
   Vorschlags-Chips. Fragen, Sagen und Bauen laufen alle über dieses Feld.
3. **Mini-Apps sind eigenständige Apps.** Sie haben ein eigenes Symbol, stehen im Launcher „Apps“ und im
   Dock und öffnen sich in einem eigenen, fast deckenden App-Fenster mit eigener Farbe oben, eigener
   Titelzeile, „Edit“ (✦, ändern per KI) und Schließen. Sie sind nicht in die Startseite eingebaut.
4. **Einstellungen und Zustand sind versteckt, aber nah.** Außen öffnet der runde Orbit-Knopf oben links
   eine Schublade: dieselbe Seitenleiste wie innen, mit Home, Apps, Mini-Apps, Kurzbefehlen, dem Zustand
   (Executor, KI-Anbieter, Datenzugriff, Watch), Logs und Einstellungen. Innen ist die Seitenleiste immer
   sichtbar.
5. **Das Bild trägt die Stimmung.** Die Landschaft ist auf beiden Displays vollständig sichtbar. Die UI
   bleibt leichtes Milchglas, App-Fenster sind deckender, damit sie sich vom System abheben.
6. **Ein Akzent.** Violett (`#6A4DF0` hell, `#B9A6FF` Nacht) für Eingabe, Fokus und Aktionen. Grün nur für
   Schritte und den Zustand „aktiv“.
7. **Nur echte Inhalte.** KI-Eingabe und neue Mini-App, Mini-Apps (Schritte, synchronisiert, als eine unter
   möglicherweise mehreren), vom Nutzer hinzugefügte Kurzbefehle und Links (nichts ist vorbelegt), Logs und
   die Einstellungen: KI-Anbieter und Modelle, Executor, Datenzugriff, Widgets, Watch und optional ein Foto
   aus Fotos als Hintergrund. Es gibt keine Widget-Karten auf der Startseite.

## Hintergrund „Bergsee“

Die Szene ist selbst erzeugtes SVG (`bergsee()` in [`mockups/wallpapers.mjs`](mockups/wallpapers.mjs),
fester Seed 41). Sie verwendet keine fremden Bilder.

- Der Himmel verläuft von Lavendel zu Pfirsich. Eine tief stehende, weich leuchtende Sonne und zwei
  Dunstschleier liegen darin.
- Sieben Bergketten stehen in Luftperspektive: Hintere Ketten sind heller und weicher. Zwischen den
  Ketten liegt Talnebel, und weiche Lichtstrahlen fallen durch die hinteren Ketten.
- Darunter liegt ein stiller See mit unscharfer Spiegelung, einer Glitzerbahn unter der Sonne und feinen
  Wellenlinien.
- Nadelwälder in zwei Tiefen rahmen das Bild links und rechts. Dazu kommen Filmkorn (12 %) und eine
  weiche Vignette.
- **Nacht**: dieselbe Geometrie, aber mit Mond statt Sonne, wenigen Sternen, kühlem Nebel und dunkleren
  Wäldern.

### Assets für die App

`node docs/design/mockups/export-assets.mjs` schreibt nach `docs/design/assets/`:

| Datei | Größe | Verwendung |
|---|---|---|
| `bergsee-hell-outer@3x.jpg`, `bergsee-nacht-outer@3x.jpg` | 1206 × 2622 px (402 × 874 pt) | äußeres Display, hochkant |
| `bergsee-hell-inner@3x.jpg`, `bergsee-nacht-inner@3x.jpg` | 3000 × 2112 px (1000 × 704 pt) | inneres Duo-Display, quer |
| `bergsee-*.svg` | in Punkten | Quelle zum Neuerzeugen und Anpassen |

Die JPEGs sind je 130–360 KB groß (Qualität 0,88). Für HEIC auf dem Mac:
`sips -s format heic bergsee-hell-inner@3x.jpg --out bergsee-hell-inner.heic`. Die SVG-Quellen nutzen
Filter (Unschärfe, Rauschen). Sie dienen deshalb als Quelle, nicht direkt als Asset-Katalog-Vektor.

## Bildschirme

### Äußeres Display (402 × 874 pt, hochkant)
- **Home** (`home-outer-e-*`): Orbit-Knopf oben links, Uhr, Datum, Eingabefeld, drei Vorschläge
  („New mini-app“, „How did I sleep?“, „Steps today“). Unten das Dock: der Launcher „Apps“, dann
  Angeheftetes (hier Schritte). Sonst nichts.
- **Schublade** (`drawer-outer-e-*`): Ein Tipp auf den Orbit-Knopf zieht die Seitenleiste von links herein,
  die Startseite dahinter wird abgedunkelt. Unten stehen Logs und Settings mit der Version.
- **Apps** (`apps-outer-e-*`): der Launcher. Mini-Apps (Schritte, „New“), „Shortcuts and links“ mit
  leerem „Add“-Platz und System (Settings, Logs). Unten bleibt die Eingabe („Find an app or ask Orbit“).
- **Mini-App-Fenster** (`miniapp-steps-e-*`): Schritte als eigene App. Fast deckendes Fenster mit grüner
  Tönung oben, Schließen, „Edit“ und „Mehr“. Den Inhalt rendert das Manifest.
- **Eingabe beim Tippen** (`prompt-typing-e-*`): Das Feld wandert nach oben, die Landschaft wird
  weichgezeichnet. Darunter steht „Build“ mit einer echt gerenderten Vorschau der vorgeschlagenen
  Mini-App („Build it“, „Customize“), dann „Ask“ für eine einmalige Antwort und die Befehle `/new`, `/ask`,
  `/settings`, `/logs`.
- **Antwort und Bauen** (`prompt-reply-e-*`): Orbit antwortet in einer Zeile und baut sichtbar: Manifest,
  Prüfung gegen den Katalog, Datenzugriff, „Adding to Apps“. Die Vorschau ist echt, „Open Sleep“ wird aktiv,
  sobald alles fertig ist. Unten bleibt das Feld zum Nachschärfen.
- **Einstellungen** (`settings-outer-e-*`): Connections (Executor, AI providers and models, Data access),
  Wallpaper (Bergsee oder „Use a photo from Photos“, weil iOS den Systemhintergrund nicht herausgibt),
  „On other screens“ (Widgets, Watch) und Logs. Unterseiten: `settings-widgets-e-*`, `settings-watch-e-*`.
- **Alternative Startseite** (`home-outer-thumb-e-*`): Uhr links oben, Eingabe unten in Daumenreichweite,
  daneben der Launcher-Knopf, kein Dock.

### Inneres Display (1000 × 704 pt)
- **Home** (`home-inner-e-*`): Seitenleiste links (wie die Schublade), in der Mitte Uhr, Datum, Eingabe,
  Vorschläge und das Dock. Rechts liegt die Duo-Systemspalte: iOS-Status, darunter nur Zurück (hier
  ausgegraut) und „+“ für eine neue Mini-App.
- **Mini-App-Fenster** (`miniapp-steps-inner-e-*`): dasselbe App-Fenster im Detailbereich, die Seitenleiste
  markiert Schritte, Zurück in der Duo-Spalte ist aktiv.

### Widgets, Sperrbildschirm, Watch
- **Home-Bildschirm** (`widgets-e-*`), **Sperrbildschirm** (`lockscreen-e-*`) und **Watch** (`watch-e`)
  bleiben wie in Runde 6, nur auf Englisch.

## Hintergründe zur Auswahl

Bergsee bleibt Standard, bis eine Wahl getroffen ist. Vier weitere Motive, je hell und Nacht, sind
prozedurales SVG in [`mockups/wallpapers.mjs`](mockups/wallpapers.mjs) (keine fremden Bilder). Sie liegen
unter der fertigen Startseite in `png/wall-<motiv>-hell|nacht.png`, verglichen in
`png/overview-wallpapers.png`.

| Motiv | Idee |
|---|---|
| Orbit | Planet mit weißem Ring und Mond wie im App-Symbol; Morgendunst bzw. Sternenhimmel |
| Dunes | Dünen zur goldenen Stunde, nachts im Mondlicht |
| Coast | Steilküste und Meer mit Sonnen- bzw. Mondbahn |
| Aurora | weicher Pastellverlauf am Tag, Polarlicht in der Nacht |

Alle halten die obere Hälfte ruhig, damit Uhr und Feld lesbar bleiben.

## Alternative F „Horizon“

Eine frische Umsetzung desselben Briefings, getrennt von E (`*-f-*`, `png/overview-f.png`): Orbit-Planet
als Hintergrund, feste Flächen statt Milchglas, dünne große Uhr links, Mini-Apps als runde Symbole auf
einem Bogen („Monde auf einer Umlaufbahn“), Eingabe unten, Koralle als Akzent. Innen ersetzt eine schmale
Symbolleiste die Seitenleiste. Bildschirme: Home, Schublade, Mini-App-Fenster, Antwort und Bauen (außen),
Home innen, jeweils hell und Nacht.

## Interaktion

- **Home**: Ein Tipp auf das Feld morpht es (`glassEffectID`) nach oben, und die Landschaft wird
  weichgezeichnet. Die Eingabe filtert vorhandene Mini-Apps, beantwortet Fragen oder schlägt eine neue
  Mini-App vor: Das Modell erzeugt ein Manifest, der Validator prüft es, und die Vorschau ist echt
  gerendert. `/` am Anfang schaltet in den Befehlsmodus. Die Chips füllen das Feld vor.
- **Orbit-Knopf**: öffnet die Schublade (Wisch vom linken Rand geht auch). Ein Punkt am Knopf zeigt, wenn
  ein Zustand Aufmerksamkeit braucht (etwa Executor nicht synchronisiert).
- **Apps und Dock**: Ein Tipp öffnet die Mini-App mit `navigationTransition(.zoom)` aus dem Symbol als
  eigenes Fenster. Schließen oder ein Wisch nach unten führt zurück. Innen übernimmt die Duo-Spalte
  Zurück und „+“.
- **Edit (✦)** im App-Fenster öffnet die Eingabe mit dem aktuellen Manifest als Kontext.
- **Dunkler Modus**: Orbit folgt `colorScheme` und blendet die Szene mit 0,6 s Überblendung von hell zu
  Nacht. Es gibt keine eigene Einstellung.

## Renderer-Standards

| Komponente | Standard in E |
|---|---|
| `vstack` / `hstack` | Abstand 8, zentriert |
| `text` | `body`, Primärfarbe. `secondary`/`tertiary` mit 62 % bzw. 42 % Deckkraft. |
| `number` | fett, feste Ziffernbreite, Übergang `numericText` |
| `ring` | einfarbige Tönung, Spur 15 %, runde Enden, kein Glühen, Linienstärke etwa 8 % der Größe |
| `progress` | 8 pt hoch (Widgets 6 pt), Kapsel, einfarbig |
| `gauge` | Sperrbildschirm: `accessoryCircularCapacity` |
| `symbol` | hierarchisch, Tönung |
| `divider` | 1 px, Milchglas-Kante |
| Layout-Wurzel | Abstand 24, kein eigener Hintergrund (liegt im Fenster) |

## Umsetzungsplan (SwiftUI)

1. **Tokens**: `Shared/Design/OrbitTokens.swift` mit Farben, Radien und Abständen aus
   `tokens.json → variantE`. Hell- und Nacht-Werte stehen als Farb-Assets in `OrbitColors.xcassets`
   (Any/Dark).
2. **Hintergrund**: Die vier JPEGs (oder HEIC) aus `docs/design/assets/` kommen als Image Set
   `Bergsee` mit Appearance Any/Dark in den Asset-Katalog. Davon gibt es zwei Sets, `BergseeOuter` und
   `BergseeInner`. `Orbit/Design/BergseeBackground.swift` wählt das Set nach Größenklasse bzw.
   Seitenverhältnis. Das Bild liegt mit `scaledToFill` unter `ignoresSafeArea()`, und ein Wechsel des
   `colorScheme` blendet animiert über.
3. **Milchglas**: Die Modifikatoren `.orbitPanel()` und `.orbitField()` nutzen unter iOS 27 Liquid Glass
   (`.glassEffect(.regular.tint(...))`, `GlassEffectContainer`), sonst `.ultraThinMaterial` mit weißer
   bzw. indigofarbener Tönung. Schatten: `y 12, radius 32`, 16 % Violett hell bzw. 35 % Schwarz nachts.
4. **Home außen**: `HomeView` nur mit Uhr (`TimelineView`), `PromptField` (✦, Platzhalter, Mikrofon,
   Akzent-Halo), `SuggestionChips` und `OrbitDock` (Launcher, dann Angeheftetes aus dem Store). Oben links
   `OrbitButton`, der die Schublade öffnet. Keine Widget-Karten, keine Zustands-Chips.
5. **Seitenleiste und Schublade**: eine `OrbitSidebar` (Home, Apps, Mini-Apps mit Sync-Hinweis,
   Kurzbefehle, Zustand, Logs, Settings). Innen in der `NavigationSplitView` immer sichtbar, außen als
   Schublade über der Startseite. Die Duo-Systemspalte rechts trägt nur `ToolbarItem`s für Zurück und
   „+“; der Inhalt bleibt mit `safeAreaInset(edge: .trailing, 64)` frei.
6. **App-Fenster**: `OrbitAppWindow` (Schließen bzw. Zurück, Symbol, Titel, Sync-Stand, Edit ✦, Mehr,
   App-Farbe oben, deckende Fläche) für `MiniAppScreen` und die Systembereiche Settings und Logs.
7. **Eingabe**: `PromptPanel` als Overlay mit `glassEffectID`-Morph: Build-Vorschlag mit echtem
   `MiniAppRenderer`-Vorschaubild, Ask, Befehle; danach `PromptThread` mit Antwort, Bau-Schritten und
   „Open“. Launcher `AppsView` mit Mini-Apps, Kurzbefehlen und System.
8. **Renderer**: `Shared/MiniApp/MiniAppRenderer.swift` übernimmt die Standards oben (einfarbiger Ring,
   kein Glühen).
9. **Widgets und Sperrbildschirm**: `OrbitWidgets` mit Milchglas-Hintergrund (`containerBackground`),
   `widgetAccentable` für getönte Stile, Zubehör-Familien wie in den Mockups.
10. **Watch**: `OrbitWatch` mit Schritte-Ring. Die Komplikationen bleiben wie in `OrbitWatchWidgets`.
11. **Einstellungen**: Connections, Wallpaper (Bergsee oder `PhotosPicker`), Widgets, Watch, Logs.

## Mockups neu erzeugen

```sh
node docs/design/mockups/build.mjs              # E, Hintergrund-Optionen und F samt Übersichten nach mockups/png/
ALL=1 node docs/design/mockups/build.mjs        # zusätzlich alle früheren Runden (A–D, B+C, Hintergründe)
ONLY=prompt node docs/design/mockups/build.mjs
node docs/design/mockups/export-assets.mjs      # Hintergrund-Assets nach docs/design/assets/
```

Gerendert wird mit Playwrights `chrome-headless-shell` (oder `CHROME=/pfad`). Die Schrift in den PNGs ist
Liberation Sans als Ersatz für SF Pro. Die Icons sind eigene Nachzeichnungen, die App nutzt die echten SF
Symbols.

## Verlauf

| Runde | Richtung | Ergebnis |
|---|---|---|
| 1 | A „Horizont“ / B „Horizont-Konsole“ (Planet, Glas, Mono-Labels) | B gewählt, außen zu unruhig |
| 2 | B überarbeitet, nur echte Inhalte, inneres Display 1000 × 704 | Grundstruktur bestätigt |
| 3 | C „Kachelwerk“ (Kacheln, Mono, Themen) und B+C | B+C gefiel, Hintergrund nicht |
| 4 | D „Schlicht“ (D1 monochrom, D2 Signal-Orange) | zu nüchtern |
| 5 | B+C mit sechs Hintergründen (Abendsee, Polarlicht, Höhenlinien, Dünenkamm, Nebelwald, Farbfeld) | Wunsch: näher an die helle Seen-Stimmung |
| 6 | **E „Bergsee“** hell und Nacht | **entschieden** |
| 7 | E als „Orbit OS“: Eingabe zuerst, Schublade, eigenständige App-Fenster, Englisch; vier Hintergründe; Alternative F | offen: Hintergrund, F oder E, Startseiten-Variante |

Alle früheren Bilder erzeugt `ALL=1` neu. Ihre Werte stehen in `tokens.json → history`.
