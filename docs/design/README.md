# Orbit: Designrichtungen (aktuell: E · Bergsee)

Orbit ist ein persönliches Betriebssystem in einer App. Es hält kleine Mini-Apps (JSON, gezeichnet vom
festen Komponentenkatalog, siehe `docs/miniapp-format.md`) und zeigt sie als lebende Kacheln, Widgets und
Watch-Komplikationen. Später entstehen neue Mini-Apps per KI direkt in Orbit.

Dieses Dokument beschreibt die visuelle Richtung, die Informationsarchitektur für iPhone Duo (äußeres und
inneres Display) und Apple Watch sowie einen Umsetzungsplan für SwiftUI. Die Werte stehen in
[`tokens.json`](tokens.json), die Mockups in [`mockups/`](mockups/).

## Variante E · Bergsee (aktueller Vorschlag)

Wunsch: noch näher an die ruhige, helle Seen-Stimmung des ursprünglichen Bezugsbilds, aber als eigenes
Orbit-Design. Die Landschaft steht im Vordergrund und ist auf dem ganzen Bildschirm sichtbar, auch außen.
Die Bedienelemente liegen als leichtes Milchglas darüber.

![Äußeres Display: E hell, E Nacht, B+C Abendsee](mockups/png/compare-e-outer.png)
![Inneres Display: E hell, E Nacht, B+C Abendsee](mockups/png/compare-e-inner.png)

**Hintergrund „Bergsee“** (`bergsee()` in `mockups/wallpapers.mjs`, selbst erzeugtes SVG, fester Seed):
- Himmel in Lavendel und Pfirsich, tief stehende, weich leuchtende Sonne, zwei Dunstschleier.
- Sieben Bergketten in Luftperspektive: Je weiter hinten eine Kette ist, desto heller und unschärfer ist
  sie. Zwischen den Ketten liegt Talnebel, und durch die hinteren Ketten fallen weiche Lichtstrahlen.
- Ein stiller See mit unscharfer Spiegelung, einer Glitzerbahn unter der Sonne und feinen Wellenlinien.
- Dunkle Nadelwälder rahmen das Bild links und rechts, in zwei Tiefen. Dazu kommen Filmkorn und eine
  weiche Vignette.
- **Nacht**: dieselbe Szene zur blauen Stunde, mit Mond statt Sonne, wenigen Sternen und kühlerem Nebel.
  Sie ist für den dunklen Modus gedacht.

**Bedienung über der Landschaft**:
- Systemebene: außen eine schlanke Leiste mit der Orbit-Marke und dem Watch-Chip. Innen eine helle
  Milchglas-Seitenleiste mit den Bereichen der heutigen NavigationSplitView: Übersicht, Mini-Apps
  (Schritte, Neue Mini-App), Einrichtung (Widgets, Watch, Tastatur mit Zustand) und unten das Gerät mit
  der Version.
- Große Uhr mit Datum, darunter das Startfeld „Öffnen, fragen, erstellen“ mit dem `/`-Kürzel.
- Schritte als kompaktes Widget (Ring und Zahl) statt einer großen Karte.
- Dock mit Schritte, Neue Mini-App und „Alle Mini-Apps“.
- Außen sitzt die Einrichtung als kompakte Zeile über dem Dock.
- Milchglas hell: Weiß mit 62 % Deckkraft (Feld 82 %), 24 pt Unschärfe, dunkle Schrift, weiche Schatten.
  Nacht: dunkles Indigo mit 52 % Deckkraft.

Einschätzung: E trifft die gewünschte Stimmung deutlich besser als B+C. Das Bild trägt die Atmosphäre,
die UI bleibt leicht und lesbar. B+C mit Abendsee bleibt als dichtere, technischere Alternative im
Vergleich. In SwiftUI wird die Szene als `Canvas` mit festem Seed gezeichnet und je Größe und Modus
gecacht. Das Milchglas entsteht mit `.glassEffect` bzw. `.background(.ultraThinMaterial)`.

**Schlank gehalten**: Im Repo liegen nur noch die Bilder der finalen Kandidaten (E hell, E Nacht,
B+C Abendsee und die beiden Vergleiche). Alle älteren Runden (A–D, C-Themen, sechs Hintergründe) erzeugt
`ALL=1 node docs/design/mockups/build.mjs` jederzeit neu.

## Hintergründe für B+C (vorige Runde)

B+C „Horizont-Kacheln“ gefällt, der Planet-Horizont mit Sternen noch nicht. Die Struktur bleibt deshalb
genau gleich, nur der Hintergrund wechselt. Alle sechs Motive sind selbst erzeugtes SVG
(`mockups/wallpapers.mjs`): Mittelpunktverschiebung für Bergkämme, Catmull-Rom-Kurven, Gaußsche
Unschärfe, `feTurbulence` für Filmkorn. Es werden keine fremden Bilder verwendet.

_Äußeres Display mit sechs Hintergründen: `compare-wallpaper-outer.png` (mit `ALL=1` erzeugen)_
_Inneres Display mit sechs Hintergründen: `compare-wallpaper-inner.png` (mit `ALL=1` erzeugen)_

| Name | Motiv | Wirkung |
|---|---|---|
| **Abendsee** | Vier Bergketten in Luftperspektive, stiller See mit unscharfer Spiegelung und Lichtstreifen | ruhig, tief, am nächsten an der ursprünglich gemochten Stimmung |
| Polarlicht | Grün-violette Lichtvorhänge (zwei Unschärfe-Ebenen) über flachen Hügeln | lebendig, kühl, stärkster Kontrast im Kopf |
| Höhenlinien | Topografische Linien um zwei Gipfel, warmes Licht oben rechts, nach unten ausblendend | technisch, passt zum Mono-Stil von C |
| Dünenkamm | Sandrücken zur goldenen Stunde mit Lichtkante auf jedem Kamm, tief stehende Sonne | warm, färbt die Kacheln am stärksten |
| Nebelwald | Nadelwald in fünf Schichten mit Nebel dazwischen | still, grünlich-grau, wirkt auf dem breiten Display am besten |
| Farbfeld | Weiches, körniges Verlaufsnetz in Indigo, Koralle und Petrol | abstrakt, modern, ohne Motiv |

Gemeinsamer Rahmen für alle Motive:
- Filmkorn (`feTurbulence`, Überlagerung mit 12–26 % Deckkraft) und eine leichte Vignette.
- Eine Abdunklung ab etwa einem Drittel der Höhe: Der Kopf bekommt das Bild, die Kacheln liegen ruhiger.
- Außen liegen die Kacheln auf 60 % dunklem Glas, damit Text auf jedem Motiv lesbar bleibt.

**Empfehlung: Abendsee.** Er trägt die Dämmerungsstimmung des ursprünglichen Bezugs ohne Planet und
Sterne. Die Tiefe kommt aus den Bergschichten, die Spiegelung füllt die untere Hälfte ruhig, und die
Palette (Indigo, Mauve, Pfirsich) passt zum violetten Akzent und zum Grün der Schritte. Als zweite Wahl
eignet sich Höhenlinien, wenn es technischer und ruhiger sein soll.

In SwiftUI wird der Hintergrund als `Canvas` gezeichnet, mit denselben Seeds wie in `wallpapers.mjs`.
Er wird einmal pro Größe gerendert und gecacht. Das Filmkorn ist eine kleine gekachelte Rauschtextur.

## Richtung D: „Schlicht“ (vorige Runde)

B, C und B+C haben noch nicht überzeugt. D lässt jede Wirkung weg: kein Wallpaper, kein Glas, keine
Verläufe, keine Sterne. Das „OS über iOS“-Gefühl soll allein aus Struktur und Konsistenz entstehen.

_Äußeres Display: D1, D2, B+C: `compare-outer-d.png` (mit `ALL=1` erzeugen)_
_Inneres Display: D1, D2, B+C: `compare-inner-d.png` (mit `ALL=1` erzeugen)_

| | D1 · Monochrom | D2 · Signal (Empfehlung) |
|---|---|---|
| Farbe | nur Graustufen. Fortschritt in Weiß bzw. Schwarz | Graustufen und ein Signal-Orange (`#FF6A1F` dunkel, `#E5530A` hell) für Fortschritt, aktive Zustände und die Abschnittsnummern |
| Gruppen | ohne Rahmen, getrennt nur durch Haarlinien und Abstand | Panels mit 1-pt-Haarlinie, Radius 14 |
| Labels | Abschnittstitel in der Systemschrift | Mono-Labels mit Nummer (`01 MINI-APPS`, `02 SYSTEM`), Kürzel `/neu` und `/` sichtbar |

Empfehlung: **D2**. Bei gleicher Ruhe trägt die eine Akzentfarbe Zustand und Fortschritt, und die Panels
lesen sich auf dem breiten Display besser. D1 bleibt die Rückfalloption, falls auch das Orange zu laut ist.

### Das OS-Gerüst
- **Systemleiste** unter der iOS-Statusleiste: Orbit-Marke, Pfad (`Orbit / Übersicht`, `Orbit / Schritte`),
  rechts der Watch-Zustand und die Einstellungen. Auf dem inneren Display ist das die Kopfzeile neben der
  Seitenleiste.
- **Launcher als Haupteingang**: unten ein festes Feld „Öffnen, fragen, erstellen“ mit Home-Knopf, innen
  zentral in der Kopfzeile. Darin werden Mini-Apps geöffnet, Fragen gestellt und neue Mini-Apps beschrieben.
- **Mini-Apps als eigene Objekte**: Jede Mini-App hat ein App-Symbol (Kachel mit Haarlinie), einen Namen
  und eine Datenquelle (`HEALTH · STAND 20:38`). Beim Öffnen gibt es immer denselben Fensterkopf: zurück,
  Symbol und Name, Beschreibung, rechts „Als Widget“ und „Mehr“. Unten sitzt der Launcher, eingeschränkt
  auf die App („Schritte ändern …“).
- **System als eigener Bereich**: Widgets, Watch und Tastatur stehen unter „System“, jeweils mit einem
  einheitlichen Zustandspunkt (gefüllt = aktiv, Ring = aus).
- **Seitenleiste innen**: aus der heutigen NavigationSplitView entwickelt. Übersicht oben, dann
  Mini-Apps (Schritte mit Live-Zahl, Neue Mini-App), dann System (Widgets, Watch, Tastatur), unten die Version.

_Schritte geöffnet (D2): `miniapp-steps-d2-dark.png` (mit `ALL=1` erzeugen)_

### Woher die Haltung kommt
Kurz recherchiert (Dezember 2026). Nicht jede Seite ließ sich automatisiert lesen. Was nicht belegt ist,
steht als Eindruck da.
- **Anomaly / opencode** (opencode.ai): knappe, textgeführte Sprache, Befehle in Codeblöcken, eigene
  Monoschrift. Übernommen: der Launcher mit Slash-Kürzeln und Mono nur für technische Mikro-Labels.
- **Linear** (linear.app): nummerierte Stufen („1. Intake, 2. Plan …“), kleine Pillen-Tags, kurze
  Überschriften, ein einziges Aktionspaar. Übernommen: nummerierte Abschnitte (`01`, `02`), Kürzel-Pillen,
  eine Hauptaktion pro Bildschirm.
- **Vercel** (vercel.com, Geist-Designsystem): dichte, gruppierte Listen, Haarlinien, fast nur Schwarz und
  Weiß. Übernommen: Listen in Panels mit 1-pt-Linie und neutrale Graustufen.
- **SpaceX** (spacex.com) und **xAI / Grok** (x.ai/grok): Die Seiten waren automatisiert nicht lesbar
  (JavaScript bzw. HTTP 403). Eindruck aus der bekannten Gestaltung: Schwarz, viel Leerraum, große Zahlen,
  ein einziges Eingabefeld als Mittelpunkt. Übernommen: die große Schrittzahl als einziges „Bild“ und das
  Eingabefeld im Zentrum.
- **Teenage Engineering**: Zurückhaltung mit genau einer Signalfarbe (Orange). Daher in D2 genau ein Akzent.

Bewusst weggelassen: dekorative Verläufe, Leuchten, Sterne, Glas und Wallpaper. Bewegung nur mit Zweck:
Zahlen zählen (`contentTransition(.numericText())`), Mini-Apps öffnen per `navigationTransition(.zoom)`
aus ihrer Kachel.

## Frühere Runde: Richtung B

_Äußeres Display: B, C, B+C: `compare-outer-dark.png` (mit `ALL=1` erzeugen)_


| | A · Dämmerung | B · Horizont-Konsole (gewählt) |
|---|---|---|
| Haltung | weich, atmosphärisch | ruhig, aber präzise und befehlsorientiert |
| Labels | normale Versalien | SF Mono, nummeriert (`01 / MINI-APPS`) |
| Flächen | Glas mit Tönungsschimmer, viel Schatten | dunkleres Glas, Haarlinien, kaum Schatten |
| Befehlsfeld | Suche und KI | Suche, KI und Slash-Befehle (`/neu`, `/widget`, `/watch`) |

Gewählt ist B. Sie behält die Stimmung von A und ergänzt Struktur. Orbit ist ein Werkzeug, in das man
tippt. Mono-Nummern und Slash-Befehle machen das sichtbar, ohne die Ruhe zu stören. Alle weiteren Mockups
zeigen B.

### Überarbeitung nach Feedback

- **Referenz ist das innere Display.** Der Planetenhorizont mit Umlaufbahn bleibt dort, wo die Fläche
  breit ist. Auf dem äußeren Display lief der Bogen durch die Kacheln und wirkte unruhig. Jetzt gibt es
  dort nur noch eine **Kopf-Atmosphäre**: Himmel, Sterne und Glühen im oberen Drittel, ohne Planet und
  Bahn. Sie läuft in eine ruhige Grundfläche aus, auf der die Kacheln liegen.
- **Gleiche Hierarchie auf beiden Displays:** Kopf (Datum, Begrüßung bzw. Uhr), Befehlsfeld,
  `01 / Mini-Apps`, `02 / Einrichtung`. Das Befehlsfeld sitzt jetzt auch außen oben unter dem Kopf.
- **Nur was die App heute kann.** Die Mockups zeigen die echten Bereiche (Übersicht, Widgets, Watch,
  Tastatur), die eine echte Mini-App Schritte und das allgemeine Mini-App-Widget. Erfundene Mini-Apps
  sind entfernt. Der Zustand mit nur einer Mini-App ist bewusst gestaltet (siehe Startseite).
- **Inneres Display im echten Format:** 1000 × 704 pt (Bildschirmfoto 2000 × 1407 px). Rechts bleibt eine
  64 pt breite Spalte frei, dort zeigt das System Status, Ort, Uhrzeit und WLAN senkrecht an.
- Die Tagesbahn (ein Bogen über den Tag) ist gestrichen. Sie war ein weiterer Bogen über dem Inhalt.

## Varianten B, C und B+C

Nach der Entscheidung für B kam eine zweite Referenz dazu: Omarchy. Daraus sind zwei weitere Varianten
entstanden. Alle drei zeigen denselben echten Inhalt.

| | B · Horizont-Konsole | C · Kachelwerk | B+C · Horizont-Kacheln |
|---|---|---|---|
| Hintergrund | Horizont (innen ganz, außen nur Kopf) | flache Themenfarbe, feine Bahnkreise | Horizont wie B |
| Flächen | Glas, runde Ecken (20 pt) | deckende Kacheln, 1,5 pt Rahmen, 10 pt Ecken | dunkles Glas mit Rahmen, 12 pt Ecken |
| Abstände | 12 pt | 8 pt, überall gleich | 8 pt, überall gleich |
| Fokus | keiner | aktive Kachel mit Akzentrahmen | wie C |
| Schrift | SF Pro, Mono für Labels | durchgehend SF Mono, kleingeschrieben | Mono für alles außer der Begrüßung |
| Kopf | Begrüßung bzw. große Uhr | Leiste mit Bereichsnummern 1–4, Thema, Datum | Leiste von C über dem Kopf von B |
| Befehlsfeld | oben, „Suchen, fragen, erstellen“ | Launcher unten, `›` mit Blockcursor | oben, im Launcher-Stil |
| Themen | eine Palette | Nacht, Glut, Papier (per `/thema`) | Horizont-Paletten (Dämmerung, Tiefsee, Wald) |

Vergleiche: [äußeres Display](mockups/png/compare-outer-dark.png),
[inneres Display](mockups/png/compare-inner-dark.png), [C in drei Themen](mockups/png/compare-themes-c.png).

### Was von Omarchy übernommen wurde

[Omarchy](https://omarchy.org) ist DHHs vorkonfigurierte Arch-Linux-Umgebung mit Hyprland
([Repo](https://github.com/basecamp/omarchy)). Übernommen ist die Haltung, keine Assets, Namen oder Farben
1:1:

- **Kacheln wie ein Tiling-Fenstermanager:** gleichmäßige Abstände, klare Rahmen, eine fokussierte
  Kachel mit Akzentrahmen. Auf dem Telefon heißt Fokus: Diese Kachel öffnet sich bei Enter bzw. Tipp auf
  den Launcher-Pfeil.
- **Schmale Leiste oben** mit nummerierten Bereichen (1 Übersicht, 2 Widgets, 3 Watch, 4 Tastatur). Auf
  dem Telefon ersetzt sie das Profil-Element. Wischen wechselt den Bereich.
- **Launcher im Zentrum:** Omarchy öffnet fast alles über ein Menü auf Super+Space. Bei Orbit ist das der
  Launcher mit `›` und Blockcursor. Slash-Befehle (`/neu`, `/thema`, `/watch`) sind die Tastenkürzel.
- **Mono zuerst:** Omarchy nutzt standardmäßig JetBrains Mono. Orbit nimmt SF Mono, kleingeschrieben,
  mit großen Mono-Zahlen und einem Blockbalken als Fortschritt.
- **Wechselbare Themen:** Ein Omarchy-Thema färbt Terminal, Leiste, Editor und Sperrbildschirm zugleich.
  Ein Orbit-Thema färbt App, Widgets und Watch gleich. Die drei Beispiele sind eigene Paletten:
  - „Nacht“, kühl, angelehnt an Tokyo Night
  - „Glut“, warm, angelehnt an Gruvbox
  - „Papier“, hell

  Jedes Thema hat einen passenden generierten Hintergrund mit Bahnkreisen.

Bewusst nicht übernommen: Desktop-Fenster, Tastaturkürzel mit Super-Taste, Terminal-Optik bis ins
Detail. Orbit bleibt eine Touch-App mit iOS-Statusleiste, Dynamic Type und SF Symbols.

### Einschätzung

Die Entscheidung trifft der Nutzer. Mein Vorschlag: **B+C**. Sie behält die Ruhe und die Atmosphäre von
B, die auf dem inneren Display gut ankam. Von C bekommt sie Ordnung: gleiche Abstände, Rahmen, Fokus und
die Bereichsleiste, die die vier echten Bereiche direkt erreichbar macht. Themen sind dort Paletten des
Horizonts statt ganz eigener Welten. C pur ist die konsequenteste Variante, wirkt auf dem Telefon aber
eher wie ein Werkzeug als wie ein persönlicher Ort.

## Konzept

**Ein Horizont, um den die Mini-Apps kreisen.** Der Hintergrund ist kein Foto. Er ist eine generierte
Szene: der Rand eines Planeten, dahinter Dämmerungslicht, darüber eine einzige gekippte Umlaufbahn mit
einem Mond. Auf dem breiten inneren Display ist die ganze Szene zu sehen. Auf dem schmalen äußeren Display
und in geöffneten Mini-Apps bleibt nur der Himmel als Kopf-Atmosphäre. Der Name Orbit wird damit zum Bild:
Die eigenen Werkzeuge kreisen um einen ruhigen Mittelpunkt.

### Prinzipien

1. **Daten zuerst.** Jede Kachel zeigt ihren Live-Wert groß (gerundete Ziffern mit fester Breite).
   Name und Symbol sind nur Beschriftung.
2. **Ruhe vor Dichte.** Ein Hintergrund, eine Akzentfarbe (Aurora-Violett) für KI und Hauptaktionen,
   sonst nur die Tönung der jeweiligen Mini-App.
3. **Befehl statt Menü.** Ein Feld direkt unter dem Kopf findet, öffnet und erstellt. In einer
   geöffneten Mini-App sitzt es unten und heißt „… mit KI ändern“.
4. **Auch leer schön.** Eine einzige Mini-App ist der Normalfall am Anfang. Sie wird zur großen Kachel,
   daneben lädt ein Platz „Neue Mini-App“ zum Erstellen ein, darunter steht der Einrichtungsstand.
5. **Tönung als Atmosphäre.** Öffnet man eine Mini-App, wird der Horizont weichgezeichnet und in ihre
   Farbe getaucht. Man ist dann sichtbar „in“ ihr.
6. **Nativ.** Liquid Glass, SF Symbols, Dynamic Type, Hell und Dunkel, Reduce Motion und Transparency
   respektiert. Nichts, was SwiftUI nicht direkt kann.

### Was vom Executor-Screen übernommen wurde und was nicht

Der Executor-Prototyp diente nur als Stimmungsreferenz.

- **Übernommen (Stimmung):** ruhige Dämmerungsfarben (Lavendel, Pfirsich, tiefes Indigo), weiches
  Milchglas, ein zentrales „Finde eine App“-Feld, eine Leiste angepinnter Apps und eine stille
  Seitenleiste mit Geräten.
- **Bewusst anders:**
  - Kein Landschaftsbild mit Bergen und See. Stattdessen ein grafischer Planetenhorizont mit Umlaufbahn,
    komplett aus Verläufen und Vektoren.
  - Auf dem Telefon keine Riesenuhr, die Statusleiste zeigt die Zeit schon. Oben stehen Datum mit
    Tagesstatus und eine Begrüßung. Die große Uhr gibt es nur auf dem inneren Display.
  - Das Suchfeld ist zugleich der KI-Prompt und versteht Slash-Befehle.
  - Kein Dock: Solange es nur eine Mini-App gibt, wäre es leer. Mini-Apps erscheinen als Live-Kacheln, auf
    dem inneren Display zusätzlich in der Seitenleiste.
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
├── Übersicht (Startseite)
│   ├── Kopf: Datum · Tagesstatus · Begrüßung (innen: große Uhr)
│   ├── Befehlsfeld: Suchen, fragen, erstellen, /-Befehle
│   ├── 01 / Mini-Apps: Live-Kacheln (eine Mini-App = große Kachel) + Platz „Neue Mini-App“
│   └── 02 / Einrichtung: Widgets · Watch · Tastatur mit Status (BEREIT, VERBUNDEN, AUS)
├── Mini-App (Vollbild aus `layout`)
│   ├── Zurück · Titel mit Symbol · Mehr (Widget-Vorschau, Manifest ansehen, Löschen)
│   ├── Layout aus dem Manifest auf Tönungs-Atmosphäre
│   ├── Orbit-eigener Zusatz unter dem Layout: „Als Widget & auf der Watch“
│   └── unten: Befehlsfeld „<Name> mit KI ändern …“
├── Befehlsfeld / KI (Overlay)
│   ├── Gefunden: passende Mini-Apps
│   ├── Mit KI erstellen: Entwurf als echte Vorschau + Verfeinern-Chips + Verwerfen/Hinzufügen
│   └── Slash-Befehle: /neu, /widget, /watch
├── Widgets (Anleitung und Vorschau: Schritte, Mini-App-Widget, Sperrbildschirm)
├── Watch (Verbindung, Komplikationen)
└── Tastatur (Status der Orbit-Tastatur, Weg zu den Einstellungen)
```

### iPhone Duo: äußeres Display (kompakt)

Eine Spalte, Navigation per Stack. Die Übersicht ist die Wurzel. Widgets, Watch und Tastatur öffnen sich
aus den Zeilen unter `02 / Einrichtung`. Unten steht nur die Versionsnummer (heute in der Seitenleiste
der App).
Mockups: [Start dunkel](mockups/png/home-outer-dark.png), [Start hell](mockups/png/home-outer-light.png),
[Schritte geöffnet](mockups/png/miniapp-steps-dark.png), [Befehlsfeld/KI](mockups/png/command-ai-dark.png).

### iPhone Duo: inneres Display (breit)

Heute zeigt die App hier ein schlichtes `NavigationSplitView` mit „Orbit“ und den Punkten Übersicht,
Widgets, Watch und Tastatur. Die Gestaltung macht daraus:

- **Seitenleiste** (schwebendes Glas, 260 pt): Marke mit Seitenleisten-Knopf, Suchen, die vier Bereiche
  mit Status (grüner Punkt bei verbundener Watch, `AUS` bei inaktiver Tastatur), `01 / Mini-Apps` mit
  Schritte und Live-Wert, „Neue Mini-App“, unten die Version in Mono.
- **Inhalt:** große Uhr, Datum mit Tagesstatus, mittiges Befehlsfeld, dann Schritte als breite Kachel
  neben dem Platz „Neue Mini-App“ und darunter drei Einrichtungs-Karten. Wählt man eine Mini-App oder
  einen Bereich, ersetzt er den Inhalt. Die Seitenleiste bleibt.
- **Rechter Rand:** 64 pt frei für die senkrechte System-Statusspalte des Duo.

Beim Aufklappen bleibt der Zustand erhalten: Eine auf dem äußeren Display geöffnete Mini-App erscheint
innen rechts, mit der Seitenleiste daneben.
Mockups: [inneres Display hell](mockups/png/home-inner-light.png), [inneres Display dunkel](mockups/png/home-inner-dark.png).

Das äußere Display ist mit 402 × 874 pt angenommen. Das innere folgt dem Bildschirmfoto von Build
0.1.0 (1): 2000 × 1407 px, also etwa 1000 × 704 pt bei 2×. Das Layout richtet sich nach der Size Class,
nicht nach festen Maßen.

### Apple Watch

- **App:** eine Seite je Mini-App (heute: Schritte). Jede Seite zeigt den Hauptwert als Ring mit Zahl, schwarzer
  Grund mit Tönungsschimmer oben (watchOS-typisch, OLED). Dazu eine Glas-Taste „Alle Mini-Apps“.
- **Komplikationen:** aus den Manifest-Layouts `accessoryCircular`, `accessoryRectangular` und
  `accessoryInline`. Ringe ohne Glühen, damit sie im Always-On-Modus ruhig bleiben.

Mockup: [Watch](mockups/png/watch-dark.png).

## Interaktion

**Startseite.** Kacheln zeigen Live-Werte und aktualisieren sich mit `numericText`-Übergang. Tippen
öffnet die Mini-App mit Zoom-Übergang aus der Kachel. Langes Drücken öffnet ein Kontextmenü: Widget
hinzufügen, Mit KI ändern. Die erste Mini-App ist die große Kachel. Ab zwei Mini-Apps folgen kleine
Kacheln in zwei (außen) bzw. drei (innen) Spalten. Der Platz „Neue Mini-App“ bleibt als letzte Kachel und
öffnet das Befehlsfeld im KI-Modus. Die Einrichtungszeilen zeigen ihren Stand in Mono (`BEREIT`,
`VERBUNDEN`, `AUS`) und führen zu den bisherigen Seiten Widgets, Watch und Tastatur.

**Befehlsfeld.** Ein Tipp morpht das Feld (Liquid Glass `glassEffectID`) über die Tastatur. Der
Hintergrund wird abgedunkelt und weichgezeichnet. Die Eingabe filtert zuerst vorhandene Mini-Apps
(„Gefunden“). Passt nichts genau, bietet Orbit „Mit KI erstellen“ an. Das Modell erzeugt ein Manifest,
der Validator prüft es, und der Entwurf erscheint als **echt gerenderte Kachel**, nicht als Text.
Verfeinern-Chips schicken Folgeanweisungen. „Zu Orbit hinzufügen“ speichert das Manifest in der App
Group, „Verwerfen“ löscht den Entwurf. Mit `/` am Anfang wechselt das Feld in den
Befehlsmodus.

**Mini-App öffnen.** Das Layout aus dem Manifest liegt ohne zusätzliche Karte auf der Tönungs-Atmosphäre.
Darunter fügt Orbit eine einheitliche Karte „Als Widget & auf der Watch“ mit Vorschau an. Das Feld unten heißt jetzt „Schritte mit KI ändern …“ und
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
ALL=1 node docs/design/mockups/build.mjs       # auch alle älteren Runden
ONLY=bc- node docs/design/mockups/build.mjs    # nur Seiten, deren Name den Text enthält
```

Die Icons sind eigene Nachzeichnungen der Bedeutung der SF Symbols. In der App werden die echten SF
Symbols verwendet (`figure.walk`, `drop`, `moon`, `scope`, `checklist`, `hourglass`, `sparkles`,
`square.grid.2x2`). Die Schrift in den PNGs ist ein Ersatz, weil SF Pro auf Linux fehlt.

Im Repo liegen (`mockups/png/`):
- Vergleiche: `compare-e-outer.png`, `compare-e-inner.png`
- E: `home-outer-e-hell.png`, `home-outer-e-nacht.png`, `home-inner-e-hell.png`, `home-inner-e-nacht.png`
- B+C mit Abendsee: `home-outer-bc-abendsee.png`, `home-inner-bc-abendsee.png`

Mit `ALL=1` entstehen zusätzlich alle älteren Bilder (A–D, C-Themen, sechs Hintergründe).

Die Mockups zeigen nur, was die App heute hat bzw. mit PR #3 bekommt: die Mini-App Schritte, das
allgemeine Mini-App-Widget und die Bereiche Widgets, Watch und Tastatur. Der KI-Entwurf „Schritte-Prozent“
nutzt nur vorhandene Datenschlüssel und Komponenten. Die KI selbst ist noch nicht gebaut.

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
   `limb` und `sunX`. Variante `.header` ohne Planet und Bahn, nach unten in `surface` ausgeblendet, für
   das äußere Display. Mond-Animation über `TimelineView`, aus bei Reduce Motion und Low Power.
   Variante `.atmosphere(tint:)` mit Blur und Tönung für geöffnete Mini-Apps.
4. **Übersicht** – `Orbit/ContentView.swift` aufteilen in `Orbit/Home/HomeView.swift` (Kopf,
   Mini-App-Kacheln, Einrichtung), `Orbit/Home/MiniAppTile.swift` (rendert `systemMedium` als große
   bzw. `systemSmall` als kleine Kachel mit Glas und Mono-Index), `Orbit/Home/NewMiniAppSlot.swift` und
   `Orbit/Home/SetupList.swift` (Status aus Widget-, Watch- und Tastatur-Zustand). Die bisherigen
   Seiten Widgets, Watch und Tastatur bleiben Ziele dieser Zeilen.
5. **Befehlsfeld** – `Orbit/Command/CommandBar.swift` (schwebend, `.glassEffect(.regular.interactive())`,
   `GlassEffectContainer` + `glassEffectID` für das Morphen) und `Orbit/Command/CommandPanel.swift`
   (Gefunden, Slash-Befehle). Der KI-Teil ist zuerst ein Platzhalter („Bald: Mit KI erstellen“), bis es
   die KI-Einheit gibt.
6. **Mini-App-Bildschirm** – `Orbit/MiniAppScreen.swift`: Atmosphäre-Hintergrund, Titel mit
   Symbol-Badge, Zoom-Übergang (`matchedTransitionSource` + `.navigationTransition(.zoom)`),
   Widget-Karte, Befehlsfeld im Kontextmodus. Der Wochenverlauf folgt erst, wenn ein Verlaufs-Datenschlüssel
   existiert.
7. **Inneres Display** – das bestehende `NavigationSplitView` behalten, die Seitenleiste als
   `Orbit/Home/Sidebar.swift` gestalten (Glas, Status je Bereich, Abschnitt Mini-Apps, Version).
   Rechts den Safe Area-Rand des Duo respektieren (`safeAreaInset`). Die Auswahl bleibt beim Wechsel der
   Size Class erhalten.
8. **Widgets** – `OrbitWidgets/OrbitWidgets.swift`: `containerBackground` mit dem neuen Hintergrund,
   `widgetAccentable()` auf Ring und Zahl, Glühen aus. Sperrbildschirm-Familien unverändert, aber mit den
   neuen Ring-Standards.
9. **Watch** – `OrbitWatch/OrbitWatchApp.swift`: vertikale Seiten pro Mini-App (Ring + Zahl,
   Tönungsschimmer), Taste „Alle Mini-Apps“. `OrbitWatchWidgets/OrbitWatchWidgets.swift`: neue
   Ring-Standards, Glühen aus.
10. **Icon und Feinschliff** – App-Icon aus der Orbit-Marke (Planet mit Bahn auf dem Horizont,
    `Orbit/Assets.xcassets`, `OrbitWatch/Assets.xcassets`), Haptik, Reduce-Transparency-Fallback
    (solide Flächen statt Glas), Screenshots beider Duo-Displays in CI vergleichen.

Nicht Teil dieser Folge-Einheit: KI-Erzeugung von Manifesten, neue Datenschlüssel,
interaktive Komponenten (Knöpfe, Zähler). Sie brauchen jeweils eine Formatänderung.
