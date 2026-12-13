# Orbit: Design „Bergsee“ (E)

Orbit ist ein persönliches Betriebssystem in einer App. Es hält kleine Mini-Apps (JSON, gezeichnet vom
festen Komponentenkatalog, siehe `docs/miniapp-format.md`) und zeigt sie in der App, als Widgets und als
Watch-Komplikationen.

**Entschieden: Richtung E „Bergsee“.** Eine gemalte Seenlandschaft steht im Vordergrund. Die Bedienung
schwebt als leichtes Milchglas darüber. Im hellen Modus zeigt sie Dämmerung („hell“), im dunklen Modus
wechselt Orbit automatisch zur gleichen Szene zur blauen Stunde („Nacht“).

![Alle Bildschirme in E, hell und Nacht](mockups/png/overview-e.png)

Werte stehen in [`tokens.json`](tokens.json), die Mockups in [`mockups/`](mockups/) und die
Hintergrund-Assets für die App in [`assets/`](assets/).

## Prinzipien

1. **Das Bild trägt die Stimmung.** Die Landschaft ist auf beiden Displays vollständig sichtbar, nicht
   nur als Kopfleiste. Die UI bleibt leicht und deckt so wenig wie möglich ab.
2. **Milchglas statt Karten.** Helle Flächen (Weiß 62–82 %) mit 24–30 pt Unschärfe, dunkle Schrift und
   weiche Schatten. Nachts ist es dunkles Indigo mit heller Schrift.
3. **OS-Gefühl durch Struktur.** Es gibt eine Systemleiste, ein Startfeld als Haupteingang, ein Dock,
   innen eine Seitenleiste und für jede Mini-App und jeden Systembereich dasselbe Fensterchrom.
4. **Nur echte Inhalte.** Übersicht, die synchronisierte Mini-App Schritte, Neue Mini-App sowie die
   Bereiche Widgets, Watch und Tastatur, wie sie die App heute hat.
5. **Ein Akzent.** Violett (`#6A4DF0` hell, `#B9A6FF` Nacht) für Fokus und Aktionen. Grün nur für
   Schritte und den Zustand „aktiv“.
6. **Die Übersicht bleibt frei.** Sie zeigt nie Widget-Karten, nur Uhr, Datum, Startfeld, Dock und
   Zustand. Mini-Apps erreicht man über Seitenleiste, Dock und Startfeld. So bleibt sie auch mit vielen
   Mini-Apps ruhig.
7. **Mini-Apps kommen von außen.** Sie sind nicht fest in die App eingebaut, sondern werden
   synchronisiert (Schritte kommt per Sync). Die Mockups zeigen Schritte deshalb als eine Mini-App unter
   möglicherweise mehreren, mit dem Hinweis „synchronisiert“.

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

### Äußeres Display (hochkant)
- **Systemleiste**: Orbit-Marke links, rechts ein Chip mit dem Watch-Zustand.
- **Übersicht**: große Uhr, Datum und das Startfeld „Öffnen, fragen, erstellen“ mit `/`. Es gibt keine
  Widget-Karten, die Landschaft bleibt frei. Unten liegt die Einrichtungszeile mit Widgets, Watch und
  Tastatur samt Zustand, darunter das Dock mit den Mini-Apps (hier Schritte), Neue Mini-App und Alle
  Mini-Apps.
- **Mini-App geöffnet** (`miniapp-steps-e-*`): Ein Milchglas-Fenster liegt über dem Bild. Oben stehen
  „‹ Übersicht“, „Als Widget“ und „Mehr“. Darunter folgen App-Symbol, Name und Sync-Stand. Den Inhalt
  rendert das Manifest. Unten sitzt das Startfeld, eingeschränkt auf die App („Schritte ändern …“).
- **Launcher und KI** (`launcher-e-*`): Das Startfeld wächst über die weichgezeichnete Landschaft.
  Treffer unter „Mini-Apps“ lassen sich direkt öffnen. Darunter steht ein Vorschlag „Neue Mini-App“ mit
  einer echt gerenderten Vorschau und den Aktionen „Erstellen“ und „Anpassen“. Kürzel: `/neu`, `/widget`,
  `/watch`.
- **Einrichtung** (`setup-widgets|watch|tastatur-e-*`): dasselbe Fensterchrom mit System-Symbol und
  Zustands-Chip. Die Inhalte kommen 1:1 aus `SetupScreens.swift`: nummerierte Anleitungen,
  „Mini-Apps mit Widget“ mit Vorschau, die Komplikation „Schritte“, „Einstellungen öffnen“ und das
  Testfeld „Hier tippen“.

### Inneres Display (1000 × 704 pt)
- Die Seitenleiste ist aus der heutigen NavigationSplitView entwickelt, als helles Milchglas über dem
  Bild. Sie enthält: Suchen; Übersicht; Mini-Apps mit dem Hinweis „synchronisiert“ (je Mini-App eine
  Zeile mit Live-Wert, hier Schritte, dann Neue Mini-App); Einrichtung (Widgets, Watch, Tastatur mit
  Zustand). Unten stehen Gerät und Version.
- Rechts bleibt die 64 pt breite System-Statusspalte frei.
- **Übersicht**: In der Mitte stehen Uhr, Datum und Startfeld, oben rechts der Chip „Watch verbunden“,
  unten das Dock. Es gibt keine Widget-Karten.
- **Mini-App geöffnet**: dasselbe Fenster im Detailbereich, die Seitenleiste markiert Schritte.

### Widgets, Sperrbildschirm, Watch
- **Home-Bildschirm** (`widgets-e-*`): Schritte klein und mittel sowie das noch leere Widget „Mini-App“.
  Alle nutzen Milchglas, einen grünen Ring und feste Ziffernbreite.
- **Sperrbildschirm** (`lockscreen-e-*`): `accessoryInline` neben dem Datum, darunter
  `accessoryCircular` (Gauge) und `accessoryRectangular` (Balken). Sie sind einfarbig, wie iOS es
  vorgibt.
- **Watch** (`watch-e`): Die Orbit-App zeigt den Schritte-Ring. Daneben ein Zifferblatt mit der Nacht-Szene
  als Foto-Hintergrund und den Komplikationen Kreis und Rechteck.

## Interaktion

- **Übersicht**: Tippen auf ein Dock-Symbol oder einen Seitenleisten-Eintrag öffnet die Mini-App mit
  `navigationTransition(.zoom)` aus der Quelle. Live-Werte (etwa in der Seitenleiste) ändern sich mit
  `contentTransition(.numericText())`. Das Dock zeigt die synchronisierten Mini-Apps; bei vielen
  Mini-Apps führt „Alle Mini-Apps“ zur vollständigen Liste.
- **Startfeld**: Ein Tipp morpht das Feld (`glassEffectID`) nach oben, und die Landschaft wird
  weichgezeichnet. Die Eingabe filtert zuerst vorhandene Mini-Apps. Passt nichts, schlägt Orbit eine neue
  Mini-App vor: Das Modell erzeugt ein Manifest, der Validator prüft es, und die Vorschau ist echt
  gerendert. `/` am Anfang schaltet in den Befehlsmodus.
- **Fenster**: „‹ Übersicht“ oder ein Wisch vom Rand schließt das Fenster. Das Feld unten schickt das
  aktuelle Manifest als Kontext an die KI.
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
4. **Übersicht außen**: `HomeView` mit Systemleiste, Uhr (`TimelineView`), Startfeld, `SetupRow`
   (drei Segmente mit Zustandspunkt) und `OrbitDock`. Das Dock zeigt die synchronisierten Mini-Apps aus
   dem `MiniAppStore`, dann Neue Mini-App und Alle Mini-Apps. Die Übersicht zeigt nie Widget-Karten.
   Das gilt außen wie innen.
5. **Inneres Display**: `NavigationSplitView` mit eigener Seitenleiste `OrbitSidebar` (Milchglas,
   Abschnitt Mini-Apps mit Sync-Hinweis und je Mini-App einer Zeile aus dem Store, Abschnitt Einrichtung,
   Zustand rechts, Gerät unten). Die Detailfläche der Übersicht zeigt nur Uhr, Datum, Startfeld, Dock und
   den Watch-Chip. Die Statusspalte rechts bleibt mit
   `safeAreaInset(edge: .trailing, 64)` frei.
6. **Fensterchrom**: `OrbitWindow` (Kopf mit Zurück, Symbol, Titel, Untertitel, Aktionen und
   Zustands-Chip) für `MiniAppScreen` und die drei Einrichtungsseiten. Die Inhalte der Einrichtung bleiben
   die heutigen Sections, gestylt als Milchglas-Gruppen mit nummerierten Schritten.
7. **Launcher**: `CommandPanel` als Overlay mit `glassEffectID`-Morph, Trefferliste und
   KI-Vorschlagskarte mit echtem `MiniAppRenderer`-Vorschaubild.
8. **Renderer**: `Shared/MiniApp/MiniAppRenderer.swift` übernimmt die Standards oben (einfarbiger Ring,
   kein Glühen).
9. **Widgets und Sperrbildschirm**: `OrbitWidgets` mit Milchglas-Hintergrund (`containerBackground`),
   `widgetAccentable` für getönte Stile, Zubehör-Familien wie in den Mockups.
10. **Watch**: `OrbitWatch` mit Schritte-Ring. Die Komplikationen bleiben wie in `OrbitWatchWidgets`.

## Mockups neu erzeugen

```sh
node docs/design/mockups/build.mjs              # finale E-Bildschirme und Übersicht nach mockups/png/
ALL=1 node docs/design/mockups/build.mjs        # zusätzlich alle früheren Runden (A–D, B+C, Hintergründe)
ONLY=launcher node docs/design/mockups/build.mjs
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

Alle früheren Bilder erzeugt `ALL=1` neu. Ihre Werte stehen in `tokens.json → history`.
