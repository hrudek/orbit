---
name: orbit-app
description: Build an app, dashboard or widget for Orbit, the owner's iPhone app ("build an app / a dashboard / a widget for Orbit or my iPhone"). An Orbit app is its own Executor app named "Orbit · <Name>" with orbit.json and ui/index.html; the phone downloads it and runs it offline. The package layout, creating, committing and deploying it with the Executor CLI or tools.executor.appManagement, the manifest (layouts, widgets, data keys, actions, state), the window.orbit bridge, design rules for the iPhone and the unfolded iPhone Duo, a test harness with a mock bridge, validation with tools.orbit.validate, widget craft (canvas, height budget, type scale, alignment, colors, recipes) with a mandatory tools.orbit.preview loop, and how to report back.
---

# Build an Orbit app

Orbit is the owner's iPhone app. Every Orbit app is its own Executor app: its own Git source, versions and,
if it needs them, its own server tools. The phone lists the Executor apps whose slug starts with `orbit-`,
downloads the deployed files and runs them on the device, so an app works offline (except what it fetches
itself or calls in Executor) and reads the iPhone's calendars and reminders through `window.orbit`. A
deployed version reaches the phone on its next sync, without an app release.

An app has a full-screen web page (`ui/index.html`, formatVersion 2), or a declarative layout
(formatVersion 1), plus optional home and lock screen widgets, which are always declarative. Prefer a web
page for an app's own screen. A widget-only item has no screen at all.

Rules:

- **Never use live user data** while you build or test. Test only with the harness's sample data; do not
  read the owner's calendar, reminders, Health data or other Orbit apps' content to "check" anything.
- **Do not change Orbit itself** from an app. If the app needs something the bridge or format cannot do (a
  new data source, a native feature), deploy the best version that works now and say exactly what Orbit
  would need in your report.
- Texts in the app are in the language of the user's request; dates and numbers in the device locale.

**Reference files.** This file covers the package, deploying, widgets and the manifest. The long references
ship beside it; read one with the `skills` tool, passing the `version` and `revision` that reading this
skill returned, as in `skills({ app: "orbit", name: "orbit-app", file: "references/data-keys.md", version, revision })`:

| File | Read it when |
|---|---|
| `references/web-page.md` | you write or change a page (`ui/index.html`): the bridge, look and feel, the checklist |
| `references/harness.md` | you test a page before deploying it |
| `references/data-keys.md` | you choose data keys for `dataBindings`, templates or `orbit.data.get` |
| `references/actions.md` | you write `actions` (logging, reminders, calendar, shortcuts, state) |
| `references/queries.md` | you write `queries`: each source's parameters, fields and examples |
| `recipes/<name>.json` | the owner asks to start a widget from a [recipe](#recipes) or an example |

## 1. The package

```
index.ts          defineApp({}, {}): no tools, or the app's own server tools (they work only online)
package.json      { "name", "private": true, "type": "module", "dependencies": { "apps": "<framework.release>" } }
orbit.json        { "package": { "formatVersion": 1 }, "manifest": { … } }
ui/index.html     the page; present exactly when manifest.web exists; at most 262144 bytes
ui/public/**      optional text files the page loads: JS, CSS, JSON, SVG, …
```

`orbit.json` (schema: `docs/orbit-package.schema.json` in github.com/hrudek/orbit):

```json
{
  "package": { "formatVersion": 1 },
  "manifest": {
    "formatVersion": 2,
    "name": "Packing List",
    "symbol": "suitcase",
    "tint": "teal",
    "version": 1,
    "summary": "Still to pack for the trip",
    "dataBindings": [],
    "web": { "bridgeVersion": 1 },
    "widgets": {}
  }
}
```

- The manifest is the [Manifest](#manifest) below **without `id` and without `web.html`**. Orbit adds both
  when it installs the app: the id is the UUID of the Executor app id (`app_fec556c2-…` → `fec556c2-…`),
  which stays the same when the app is renamed; `web.html` is the text of `ui/index.html`.
- `package.formatVersion`: `1`. `package.build`: the full build UUID when your task gives one (Orbit uses it
  to know the build is done). `package.publishID`: Orbit's own; keep it when you find one. No other fields.
- `index.ts` for an app without server tools:

  ```ts
  import { defineApp } from "apps";

  export default defineApp({}, {});
  ```

  Server tools are ordinary Executor app tools (the `app-authoring` skill of the `executor` app); the page
  calls them as `orbit.executor.call({ path: "tools.<slug>.<tool>", … })`, which needs the network.
- Files under `ui/public/` are served to the page at the same absolute path: `ui/public/app.js` is
  `/app.js`, `ui/public/data/items.json` is `/data/items.json`. Other files are never served.
- Paths: ASCII only: `/`-separated segments of letters, digits, `.`, `_` and `-` (`[A-Za-z0-9._-]+`), no
  leading `/`, no `.` or `..` segment, unique when compared lowercased. Every file is text: no images or other binary files (use inline SVG or
  data: URLs). At most 200 files and 4 MB under `ui/public/`.
- No build step runs on the phone: ship plain JS and CSS, not TypeScript, JSX or an unbundled framework.

### Offline rule

The phone runs the deployed files without a network. Everything the page needs to start, its JS and CSS,
is inline in `ui/index.html` or a file in `ui/public/`. Do not load a library from a CDN: put the file you
need (for example a chart library's minified build) into `ui/public/vendor/` and load it as
`<script src="/vendor/chart.umd.min.js">`. A `fetch` to a public API and `orbit.executor` calls work only
online: show a calm "Offline" hint when they fail, and keep the rest of the app usable.

### Names

Name the Executor app `Orbit · <Name>`, such as `Orbit · Packing List`; Executor derives the slug
`orbit-packing-list` from it, and only slugs starting with `orbit-` reach the phone. `<Name>` is the name
the owner sees; keep `manifest.name` the same. `AppNameTaken` means the name is in use: if that app is
the one you are asked to change, edit it (below); otherwise pick another name, such as `Orbit · Packing List 2`.

## 2. Create, change and deploy

Find the app first: `executor apps list` (or `tools.executor.appManagement.list`) shows every app with
`id`, `slug`, `name` and `activeVersion`. Read the `executor` app's `app-authoring` skill, file
`deploy.md`, for the details of each command.

**With a shell and the `executor` CLI** (`executor apps --help` works and you are signed in):

```sh
# New app: one directory per package, e.g. apps/packing-list/app
version="$(executor apps framework | jq -er .version)"   # the apps version for package.json
executor apps create --name "Orbit · Packing List" --files ./app   # prints the app with its id
executor apps source --app <app-id> | jq -r .revision.commit
executor apps deploy --app <app-id> --commit <commit>

# Change an app: always start from its current Git source, never from an older copy
executor apps source --app <app-id> > /tmp/source.json
jq -r .revision.commit /tmp/source.json                  # the commit your edits are based on
# write .files into ./app, edit, then:
executor apps commit --app <app-id> --files ./app --expected <commit> --message "…" > /tmp/commit.json
jq .removed /tmp/commit.json                             # must name no file you meant to keep
executor apps deploy --app <app-id> --commit "$(jq -r .revision.commit /tmp/commit.json)"
```

The CLI sends the whole directory: keep the harness, screenshots and other scratch files outside it.

**Without the CLI**, through `execute`: discover `context.get`, `framework.release` and
`appManagement.create`, `source`, `commit`, `deploy` with `tools.search` and `tools.search.describe` first,
then `tools.executor.appManagement.create({ path: { organization }, body: { name: "Orbit · Packing List", files } })`
and `deploy` with the same files; for a change, `appManagement.source` → edit the `files` in the same
program → `commit` with `expected: source.revision.commit` → `deploy` with the new `revision.commit`.

- A stale `expected` fails with `SourceError` (reason `conflict`): someone changed the app meanwhile. Read
  the source again and apply your change to it; never overwrite blindly.
- The working source can be ahead of the deployed version, for example after a rollback in Orbit. If
  `apps.source` (deployed) and `appManagement.source` (working) differ in files you did not touch, say so
  in your report.
- Keep every file you did not change: `package.json`'s `apps` version, `orbit.json`'s `package` block,
  widgets, `layout`, `state` and the files in `ui/public/`.
- Raise `manifest.version` by one on every change.

**Validate before every deploy:** `tools.orbit.validate({ files })` with every file of the package as
`{ path, content }` assembles it as the phone does and returns `{ valid, issues, designIssues, publicPaths }`.
Fix every issue and every design `error`. Deploy only a valid package: the phone skips an invalid one and
keeps the last working version. A package with widgets also goes through the [widget build loop](#build-loop-mandatory)
with `tools.orbit.preview` before it is deployed.

## 3. The page

The page (`ui/index.html`) has its own reference file: the `window.orbit` bridge, how an Orbit page looks
and feels, where its data comes from, the iPhone and the unfolded iPhone Duo, the design check and the
checklist. **Read it before you write or change a page:** `skills({ app: "orbit", name: "orbit-app", file: "references/web-page.md", version, revision })`.

## 4. Test with the harness

Test every page in the harness before you deploy: a mock `window.orbit` with sample data and five headless
runs (the iPhone in light, dark and offline, the unfolded iPhone Duo in both orientations) with screenshots. The harness script and how to run it are
in `skills({ app: "orbit", name: "orbit-app", file: "references/harness.md", version, revision })`; a widget-only package skips it.

## 5. Report back

End with a short message the owner reads:

- the Executor app name and id, and the version you deployed;
- what you tested (harness on all five runs, or only validation because it printed
  `NOT TESTED`) and what passed, plus any design warnings you kept and why;
- for widgets: the families you built, that the preview showed no findings (or which you kept and why), and
  the acceptance checklist's result;
- anything that does not work yet or needs the network, and any Orbit change the app would need (new
  bridge call, data source, native feature), one line each.

## Widgets

Home and Lock Screen widgets are declarative ([Components](#components)), never HTML. Build every widget
with the loop below. Do not deploy a widget you have not looked at in the preview.

### Build loop (mandatory)

1. **Plan** one idea per family ([Design from a description](#design-from-a-description),
   [What each family shows](#what-each-family-shows)) and write the [height budget](#height-budget) for each
   family down before you write JSON.
2. **Write** the widgets. Translate every label into the language of the request.
3. **Validate:** `tools.orbit.validate({ files })`; fix every issue. `files` is the package as
   `[{ path, content }]`, and `orbit.json`'s content is the JSON text of `{ package: { formatVersion: 1 },
   manifest }`, where `manifest` has no `id` ([1. The package](#1-the-package)). `tools.orbit.preview` takes
   the same `files`:

   ```js
   const manifest = { formatVersion: 2, name: "Kalenderblatt", symbol: "calendar", tint: "#CBA6F7", version: 1,
     dataBindings: [], widgets: { /* the families */ } };
   const files = [{ path: "orbit.json", content: JSON.stringify({ package: { formatVersion: 1 }, manifest }) }];
   const checked = await tools.orbit.validate({ files });
   const shown = await tools.orbit.preview({ files, device: "standard", now: "2026-12-24T09:00:00+01:00" });
   return { issues: checked.issues, previewIssues: shown.issues, previews: shown.previews };
   ```
4. **Preview:** `tools.orbit.preview({ files, data, now, locale, device, families })` returns `{ issues, previews }`,
   one entry per declared family with `family`, `width`, `height`, `image` (a 2× PNG) and `findings`.
   `families` (an array such as `["systemSmall", "accessoryRectangular"]`) limits the images to those
   families; leave it out for every declared one. Fix every entry in `issues` first: while there is one,
   `previews` stays empty. Each finding names its check in `rule`, with `severity` (`warning` or `info`),
   `path` (the component) and measurements.
   Return the previews from `execute` with each `image` unchanged. Executor sends each one to you as an
   image block and leaves only a reference (`{ type, mimeType, contentIndex }`, no `data`) in the JSON
   result. **Look at every returned image block; that is the whole check.** Do not try to save PNG files
   or read base64 from the result: there is none to read.
   Run these passes, each one call over all declared families, and fix every finding in each:
   - **Both canvases:** `device: "max"` (the default: 6.7-inch phones) and `device: "standard"` (6.1-inch:
     small 158 × 158, medium 338 × 158, large 338 × 354, extra large portrait 338 × 550, circular 72 × 72,
     rectangular 160 × 72). Do not check the smaller canvas by hand. With `systemExtraLargePortrait` declared,
     also `device: "duo"` (iPhone Duo: medium 334 × 158, large 334 × 354, extra large portrait 334 × 550).
   - **Long values:** `data` (key → string, number or `null`) with the longest realistic values in the
     request's language: a long place or event name (`Garmisch-Partenkirchen`), the longest weather condition
     (`Schneeschauer`, `Teils bewölkt`; in English `Partly cloudy`), `-12` degrees with `weather.high` `-8`
     and `weather.low` `-15` (`H: -8° T: -15°`), hour temperatures from `-12` to `-17`, hour labels
     `23 Uhr` in German (`11 PM` in `en-US`) and with minutes (`weather.hour2.time` `16:25`, a sunset column;
     `4:25 PM` in `en-US`), percentages at `1`
     (`100 %`), a five-digit step count (`23456`) and two-digit counts (`12` events, `23` reminders).
     A widget with weather glyphs runs this pass once per glyph, with `weather.icon` and every
     `weather.hourN.icon` set to it: `weather.clear-day`, `clear-night`, `partly-day`, `partly-night`,
     `cloud`, `fog`, `drizzle`, `rain`, `snow`, `storm`, `sunrise`, `sunset`. Their ink differs, and snow
     and storm reach furthest.
   - **No data:** every key in `dataBindings` set to `null` (no permission yet) and, for lists, the count keys
     at `0`. When `dataBindings` is empty (the widget computes everything from the date, like the advent
     calendar and the Kalenderblatt), it has no data to miss: skip this pass and the long-value data, and
     preview its date states instead.
   - **Dates:** for a widget that changes by date, `now` (ISO 8601 with offset) on each special day and after
     it: `now: "2026-12-24T09:00:00+01:00"` for "Heute", `"2026-12-25T09:00:00+01:00"` for "Frohes Fest",
     `"2027-01-10T09:00:00+01:00"` for the new countdown in January.
   - **Language:** `locale` (BCP 47, default `de-DE`) sets weekday and month names, number, date and time
     formats; pass `en-US` for an English request (12-hour times, `°F` with `unit`).

   Every call also lays the widget out a second time at the largest standard Dynamic Type size (xxxLarge);
   its findings carry `dynamicType: "xxxLarge"` and count like the others. Text without a fixed `size`
   (sized by `style` or the default) and the whole `accessoryInline` line grow there; a fixed `size` does not.

   | Finding | What to do |
   |---|---|
   | `text-truncated` | Make room: `fixedSize`, `layoutPriority`, a shorter label, a row less. Accepted only in the long-value pass and only for a free-form name (a place, an event title or location, a contact name): it ends in "…" as in Apple's widgets. Never for labels, numbers, dates, times or values from a closed set (weather conditions, weekday and month names). |
   | `text-scaled` | A text shrank to fit (its `minScale`). Severity `info` (scale 0.9 or more) is fine. A `warning` (below 0.9) is fine only for a hero number of 28 pt or more in the long-value pass (23 456 steps); otherwise restructure as for `text-truncated`. |
   | `tiny-text` | A text is drawn below 11 pt, also after scaling: raise `size`, or `minScale` so that `size × minScale ≥ 11`. |
   | `text-crowded` | Texts in neighbouring columns or `repeat` cells are less than 2 pt apart (`gap`) and read as one word ("14151617"). Texts that belong together ("8" and " Tage"): merge them into one text. Else fewer characters per cell (weekday initials instead of dates), a smaller size, or fewer cells. |
   | `widget-overflow`, `sibling-overlap`, `misaligned-row`, `widget-mask`, `hidden-content`, `low-contrast` | Always fix. |
   | `sf-symbol-approximate` | Information only: the preview draws an SF Symbol as a neutral box. Prefer `icon` for colored glyphs, so the preview shows the real shape and colors. |
   | `draw-budget` | The image is partial because the widget draws too much: fewer components or `repeat` cells. |
   | `more-findings` | The list was capped: fix the findings shown and preview again. |

   The preview is a layout estimate (Inter for SF Pro, dark appearance), close but not pixel-exact. Repeat
   from 2 until every pass is clean.
5. **Check** the [acceptance list](#acceptance-checklist): every answer must be yes.
6. **Deploy** ([2. Create, change and deploy](#2-create-change-and-deploy)).

If `tools.orbit.preview` does not exist yet, check the budget and alignment rules by hand and say in your
report that the widgets were not previewed.

### Design from a description

A request names a subject ("Weihnachts-Countdown", "Kalenderblatt", "Schritte heute"), rarely a layout.
Decide these before you write JSON:

1. **The hero value.** The one thing the owner reads from across the room: the days left, today's date,
   the step count, the temperature. It gets the largest text (28–48 pt, `regular` or rounded `semibold`,
   see the [type scale](#type-scale))
   and sits at the bottom left of a small widget, under a 13 pt label row with an icon in the subject's
   accent. Everything else is meta (13–15 pt, muted).
2. **The second idea for medium and large.** What a glance at a wider canvas adds: the advent doors, the
   week strip, the next three events, the hourly strip. Medium puts the hero column on the left and the
   second idea on the right; large adds a list or detail rows below. Size a fixed-width hero column by its
   longest line, not by a standard width: width = the widest of its lines at their size (a label row counts
   its icon and spacing) + about 6 pt. Semibold text is about 0.5 × its size per character (13 pt ≈ 6.5 pt,
   15 pt ≈ 8 pt); hero digits about 0.6 × size. Examples: the advent column is "Bis Heiligabend" 98 + tree
   icon 15 + spacing 5 + 6 = 124 pt; "Schritte heute" (89) with a 15 pt icon and spacing 4 gives 114 pt; an
   English "Days until Christmas" (130) gives 156 pt. Then preview with long values on `device: "standard"`. Repeated cells
   come from a [`repeat`](#computed-values-and-repetition), not from copies.
3. **The height budget.** Content height is 130 pt for small and medium (138 minus the root's padding),
   342 pt for large and 554 pt for extra large portrait on the large phones, 118, 314 and 510 pt on the
   6.1-inch phones; budget for the smaller. Label row 16 + hero 57 (48 pt) + one meta line 16 = 89 leaves 41 pt for the
   spacer in small; a 4-row grid of 28 pt cells with 6 pt gaps takes 130 pt, a whole medium column.
   Write the sums down ([Height budget](#height-budget)).
4. **The palette.** One background, one text color, one muted color and one accent that means the
   subject (Christmas: green tree, red for the 24th; calendar: red weekday, mauve for today; steps:
   green). Take them from the [Catppuccin table](#color-rules); a dark theme (Mocha) suits
   evening and festive subjects, a light one (Latte) agendas. Past and future items differ by fill
   (accent vs surface0), today by an outline or a pill, never by color alone at low contrast.
5. **The Lock Screen variants.** The same hero, monochrome: circular a `gauge` or an icon over the
   number (`8`), rectangular three lines (label `semibold`, the hero, a date in `secondary`), inline one
   line of at most 19 characters including spaces, with the values at their longest. That is what fits beside
   the symbol at the largest text size (measured; 20 already cut): `Noch 8 Tage`, `Mi, 16. Dez · KW 51`,
   `-12° Schneeschauer`. Wide capitals fit fewer; the xxxLarge pass of the preview decides.
6. **The special days and the empty state.** What the widget shows on the day itself (`Heute`), the days
   after (`Frohes Fest` until December 31), from January 1 (the countdown starts over: `nextDate` then
   returns next year's date, 357 days on January 1; draw three digits smaller or say `Noch 348 Tage`), at 0
   and without data or permission ([Missing data](#what-each-family-shows)).

### Canvas

Sizes in points; the system adds a 16 pt margin on each side of Home Screen widgets. The preview renders
the large phones by default and the 6.1-inch phones with `device: "standard"`; preview both. The iPhone
Duo (`device: "duo"`) uses the 6.1-inch sizes with medium, large and extra large portrait 334 pt wide; its
inner display draws them 1.2 times larger, so a layout that fits the 6.1-inch canvas fits there too.

| Family | Large phones | 6.1-inch phones | Content area (large phones) |
|---|---|---|---|
| `systemSmall` | 170 × 170 | 158 × 158 | 138 × 138 |
| `systemMedium` | 364 × 170 | 338 × 158 | 332 × 138 |
| `systemLarge` | 364 × 382 | 338 × 354 | 332 × 350 |
| `systemExtraLargePortrait` | 364 × 594 | 338 × 550 | 332 × 562 |
| `accessoryCircular` | 76 × 76 | 72 × 72 | the whole circle, no margin |
| `accessoryRectangular` | 172 × 76 | 160 × 72 | the whole box, no margin |
| `accessoryInline` | one line, at most 19 characters | | |

Add `padding: 4` on the root of each Home Screen family, or on each child of a root `zstack`
(20 pt from the edge in all), like Apple's own widgets. The height budget below assumes it.

### Height budget

Sum the fixed heights of every row plus every stack spacing; the sum must fit the content height with
slack. Content heights inside that `padding: 4`:

| Family | Large phones | 6.1-inch phones (`device: "standard"`) |
|---|---|---|
| `systemSmall`, `systemMedium` | 130 pt | 118 pt |
| `systemLarge` | 342 pt | 314 pt |
| `systemExtraLargePortrait` | 554 pt | 510 pt |

Budget for the 6.1-inch column: what fits there fits the large phones too. A text line is about 1.2 × its size: 11 → 13, 13 → 16, 15 → 18, 17 → 20, 22 → 26, 28 → 34,
34 → 41, 48 → 57 pt. Icons take their `size`; fixed `frame` heights count as written. Example for the
weather medium widget (content 138 − 8 padding = 130):

```
head: place 18 + temperature 34              = 52
strip: time 16 + 2 + glyph row 21 + 2 + temp 16 = 57 (frame height 57)
fixed total 109 ≤ 130 → 21 pt left for the Spacer between head and strip
```

When the sum does not fit, drop a row or a family's detail; never shrink text below 11 pt.

### Type scale

| Role | Size | Weight | Color |
|---|---|---|---|
| Hero number (temperature, count, days, date) | 28–48 | `regular`, or `semibold` with `design: "rounded"` for counts and dates | text |
| Title, name, place | 15 | `semibold` | text |
| Label, column header, meta | 13 | `semibold` | muted |
| Smallest allowed | 11 | `semibold` | muted |
| Lock Screen rectangular lines | 15 | first line `semibold`, others `regular` | `secondary` for the last |

Heroes stop at 48 pt and at `semibold`. Never `ultraLight`, `thin` or `light`: they fade on the Home
Screen's tinted and clear styles. Not `bold` or heavier either: Apple's own widgets draw big numbers in
regular or rounded semibold, and bold digits run wider (a three-digit count no longer fits a hero column
sized for two). 48 pt is the largest whose line (57 pt) fits a small widget's 118 pt with a label row and a
meta line.
Set `size` explicitly in widgets (fixed points, predictable layout) instead of `style`.

### Alignment and layout rules

- **Pin the root.** The system centers widget content, and `expand: true` centers too. Give the root stack
  `"frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }` and
  `"alignment": "leading"`. Pin a column inside a row the same way with `frame` and `alignment`, never with
  `expand`.
- **One leading edge.** Everything in the left column starts at the same x; do not mix centered and leading
  text in one column.
- **Columns flush left and right.** Repeated columns (hours, days) go in an `hstack` with `spacing: 0` and
  `expand: "horizontal"`, with `{ "type": "spacer", "minLength": 0, "layoutPriority": -1 }` *between* columns only: none before
  the first and none after the last, so the first column is flush left and the last flush right. Give
  every text in a column `fixedSize: true`; never `expand` a column.
- **Seven cells in a small widget hold one character each.** A cell is about 17 pt wide on the 6.1-inch
  phones, narrower than two digits at 12 pt with room to spare: the dates of a week strip run together
  (`text-crowded`). Show weekday initials with today on a pill there (the Kalenderblatt's small widget) and
  the dates from medium up.
- **Repeated cells reach both edges, their labels do not.** A `repeat` cannot put spacers between its items.
  Give the item `frame: { "maxWidth": "infinity" }` and the cells split the row into equal widths from edge to
  edge, each label centered in its cell. That is flush when each cell has a visible fill (the Kalenderblatt's
  day pills, advent doors). Bare labels then sit half a cell's slack inside the edges: measured 11 pt left
  and 13 pt right for a 7-day strip of 13 pt names in a medium widget. A spacer before the label (`"when": "=index > 0"`) and one
  after it (`"when": "=index < 6"`) inside the item put the ends flush but leave uneven gaps (28 to 39 pt). For bare labels flush left
  and right, write the columns out in an `hstack` with spacers between them, as in the hour strip.
- **Text has no background.** `background` and `cornerRadius` belong to stacks: for a label on a pill, wrap
  the `text` in an `hstack` (or put a `shape` behind it in a `zstack`), as the Kalenderblatt's header and
  today's pill do.
- **Fixed-height rows.** Put every glyph of a repeated row in a `zstack` with `frame: { "height": 21 }` (for
  17 pt glyphs) and fix the strip's height (`frame: { "height": 57 }`), so rows stay aligned even when a
  glyph is missing or smaller.
- **A Spacer takes a share before text does.** In `text + spacer + text`, SwiftUI offers each flexible
  child an equal share first, so a long label truncates although the row has room. Give short constant
  texts `fixedSize: "horizontal"` and the important text `layoutPriority: 1`; when both sides hold
  variable text (place and condition), give both columns `layoutPriority: 1`, so only the spacer
  shrinks. The same holds vertically: a multi-line text in a column with a `spacer` needs
  `layoutPriority: 1` to keep its lines.
- **Spacers expand.** Several spacers in one stack split the free space. Use stack `spacing` for fixed
  gaps and exactly one `spacer` where the slack should go.
- **Spacers yield.** Every `spacer` next to content, the ones between strip columns included, gets a
  lower `layoutPriority` than each of its siblings: `layoutPriority: -1` (beside texts with
  `layoutPriority: 1`, the default 0 is low enough). A stack sizes the spacer last, and it takes only what
  the content leaves. Without it a `spacer` takes an equal share first and squeezes a name, a label or a
  hero with `minScale` below its size.
- **Numbers.** `monospacedDigit: true` on every number that changes, so columns and widths stay put.
- **One line.** `lineLimit: 1` on every text, plus `minScale: 0.9` on names and conditions that vary in
  length. Keep `size × minScale ≥ 11` (13 pt → 11.7) and never go below 0.9 for text under 28 pt: below
  that the preview reports `text-scaled` warnings, and at 13 × 0.8 = 10.4 pt `tiny-text`. 11 and 12 pt text
  gets no `minScale`. Only heroes of 28 pt or more may go lower (0.6 for a step count). When a value still
  does not fit at 0.9, restructure: give it its own row, shorten the label beside it, or move detail to a
  larger family. A deliberate two-line title is the only exception to one line.
- **Baselines.** For a big number next to a small unit, give the `hstack` `alignment: "firstTextBaseline"`.
- **Heroes keep their size.** `number` (and text with `minScale`) also shrinks to fit a short height, down
  to its `minScale` (0.5 for `number`), and a stack squeezes it against a `spacer`. Give the hero
  `layoutPriority: 1` (or `minScale: 1` when it is short) and budget its full height.

### Color rules

- A widget with its own `widgets.background` sets the palette's text color as `color` on the root, and
  every muted text uses the palette's muted color: never rely on `primary` or `secondary` on a custom fill.
  Every text there needs a palette color, its own or a parent's, including the empty state a `when` or a
  `switch` swaps in: without one it draws in pure white or black. The same holds inside any stack with its
  own `background`.
- Color glyphs by meaning (role), not decoration: sun and sunrise yellow, sunset peach, moon lavender,
  rain sapphire, clouds in the text color, one accent per widget for its subject (steps green, birthdays
  pink, calendar red/blue).
- Text below 18 pt needs 4.5:1 contrast to its background, larger text 3:1.
- Theme palettes ([Catppuccin](https://catppuccin.com/palette), MIT) as exact hexes:

| Role | Mocha (dark) | Latte (light) |
|---|---|---|
| background (base) | `#1E1E2E` | `#EFF1F5` |
| deeper background (mantle, crust) | `#181825`, `#11111B` | `#E6E9EF`, `#DCE0E8` |
| text | `#CDD6F4` | `#4C4F69` |
| muted text | `#A6ADC8` (subtext0) | `#5C5F77` (subtext1; subtext0 fails 4.5:1) |
| separators, tracks (surface0) | `#313244` | `#CCD0DA` |
| yellow / peach / red | `#F9E2AF` / `#FAB387` / `#F38BA8` | `#DF8E1D` / `#FE640B` / `#D20F39` |
| green / sapphire / blue | `#A6E3A1` / `#74C7EC` / `#89B4FA` | `#40A02B` / `#209FB5` / `#1E66F5` |
| lavender / mauve / pink | `#B4BEFE` / `#CBA6F7` / `#F5C2E7` | `#7287FD` / `#8839EF` / `#EA76CB` |

Without a requested theme, leave `widgets.background` out (the system background follows light and dark
mode) and use `primary`, `secondary` and the app's `tint`.

### What each family shows

- **Small:** one idea. A label row, the hero value, one or two meta lines. No lists.
- **Medium:** the idea plus a strip or a second column: hourly columns, a ring, the next three items.
- **Large:** the medium content plus a list or detail rows (icon, label, trailing value). Weather has no
  multi-day keys, so a large weather widget is the medium head and hour strip plus detail rows for today:
  sunrise, sunset, rain risk today, rain this hour and the update time.
- **Extra large portrait** (`systemExtraLargePortrait`, iOS 27): a whole Home Screen page, 4 × 6 cells,
  the large width and about 1.6 times its height. The large content plus what a page has room for: a
  longer list (the agenda's next eight events), a month grid above the day's events, all detail rows. Use
  the room for more items, not bigger type: the hero keeps its large-widget size.
- **Lock Screen** (`accessory*`): monochrome. iOS draws it in one tone over the wallpaper: colors turn
  into shades of white and `widgets.background` is not drawn. A stack `background` is drawn, but as a
  white or gray block, so no stack has a `background` there; build hierarchy with weight and `secondary`.
  The one exception is a single small highlight that marks one item, such as today in a week strip: a
  `capsule` `shape` filled `white` with a fixed `frame`, shown with `when` behind that item only, and its
  text `black` (the Kalenderblatt's rectangular widget). Never a fill behind every item, a row or the
  whole widget.
  Circular: a `gauge`, or an icon over one short number. Rectangular: up to three lines, first one
  `semibold`. Inline: one short line; only the first SF `symbol` and the text show.

**Missing data:** a template shows a missing value as `–`, so a widget without permission or data
reads "in – Tagen". Plan three empty states, and never let a `–` reach the screen in a sentence or a
row. The only exception is the circular Lock Screen widget, where a lone `–` under the icon is the
placeholder for the number. Its unit sign may stay (`–°`, `–%`); a word beside it
(`– Tage`) may not:

- *No permission or no data yet:* give the top-level `switch` a `missing` component that says what to
  do ("Kontakte in Orbit freigeben"), or show a hint with `"when": "=not has('calendar.today.count')"`.
- *Nothing there* (a count of `0`): a case `"0"` with a short message ("Keine Geburtstage in 30 Tagen").
- *Fewer items than rows:* hide each row with `"when": "=has('calendar.next2.title')"`, and an optional
  line such as a location with `"when": "=has('calendar.next.location')"`.
- *One value of several missing:* hide the line that shows it (`"when": "=has('weather.high') and has('weather.low')"`,
  `"when": "=has('weather.sunset')"` on a detail row, the whole hour strip unless every hour has its
  temperature), or give the template a fallback: `{=location.place ?? 'Hier'}`, `{=weather.condition ?? ''}`.
- *Data present or missing, for a whole family:* make the family's root a `zstack` with two children, the
  widget with `"when": "=has('weather.temperature')"` and a hint with `"when": "=not has('weather.temperature')"`
  (example below). Use this instead of a `switch` when you only test presence: a
  `switch` needs at least one entry in `cases`, so a switch with only `missing` and `default` is invalid.

```json
{ "type": "zstack", "alignment": "topLeading", "color": "#CDD6F4",
  "frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }, "children": [
  { "type": "vstack", "alignment": "leading", "spacing": 0, "when": "=has('weather.temperature')", "children": [
    { "type": "text", "text": "{location.place}", "size": 15, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 },
    { "type": "text", "text": "{weather.temperature:number}°", "size": 48, "weight": "regular", "lineLimit": 1, "monospacedDigit": true } ] },
  { "type": "vstack", "alignment": "leading", "spacing": 4, "when": "=not has('weather.temperature')", "children": [
    { "type": "text", "text": "Kein Wetter", "size": 15, "weight": "semibold", "lineLimit": 1 },
    { "type": "text", "text": "Standort in Orbit freigeben", "size": 13, "weight": "semibold", "lineLimit": 2, "color": "#A6ADC8" } ] } ] }
```

Declare every family the idea suits (Lock Screen too, where a glance is useful); extra large portrait
falls back to large, large to medium and medium to small, so a missing large shows the medium layout
stretched.

### Computed values and repetition

Compute a value on the phone when it follows from the date, a data key or `state`, so the widget stays
right offline and without a data key: days until a date, the week number, a week strip, which doors are
open. Write an [expression](#expressions) after `=` in an operand, a switch `value`, a `color` or `when`,
and as `{=…}` in a template:

- Countdown: `"value": "=daysUntil(nextDate(12, 24))"`; date line `{=day()}. {=monthName(month())}`;
  `KW {=week()}`; plural `{=daysUntil(nextDate(12, 24)) == 1 ? 'Tag' : 'Tage'}`; fallback
  `"value": "=health.steps.today ?? 0"`.
- Special days with `when`: `"when": "=daysUntil(nextDate(12, 24)) == 0"` for "Heute ist Heiligabend",
  `"=month() == 12 and day() > 24"` for "Frohes Fest". A component whose `when` is false takes no space.
- After the date: `nextDate(12, 24)` is this year's date up to and including the day itself and next year's
  from the day after, so on December 25 `daysUntil` jumps to 364. Show "Frohes Fest" while
  `month() == 12 and day() > 24`; from January 1 the countdown runs again (357 days on January 1, 2027), so
  give it room for three digits (`"when": "=daysUntil(nextDate(12, 24)) >= 100"` on a smaller hero) or write the days in a line (`Noch 348 Tage`).
- Repeated cells: a `repeat` draws its `item` `count` times (1 to 60) as a row, a column
  (`"direction": "vertical"`) or a grid (`"columns": 6`, `rowSpacing`); expressions in the item read
  `index` from 0. A grid of 24 doors is `"count": 24, "columns": 6`. The item counts once per cell toward
  the 400 components, so a 6-component cell in a 24-cell grid costs 144; a computed count counts as 60.
  No interactive components inside.
- Week strip from Monday: `"count": 7`, the name `{=weekdayName(index + 1, 'short')}`, the date
  `{=day(addDays(today(), index + 1 - weekday()))}`, today where `index + 1 == weekday()` (`weekday()` is
  1 for Monday to 7 for Sunday).
- Month grid (a large widget): six weeks from the Monday on or before the 1st, as one `repeat` with
  `"count": 42, "columns": 7` under a 7-cell `repeat` of weekday names with the same `spacing`. With
  `first = weekday(date(year(), month(), 1))` (written out in each expression), cell `index` is day
  `index + 2 - first` of this month: the date `{=day(addDays(date(year(), month(), 1), index + 1 - weekday(date(year(), month(), 1))))}`
  (also right for the neighbouring months), today with
  `"when": "=index + 2 - weekday(date(year(), month(), 1)) == day()"` on a highlight shape, and the
  neighbouring months muted where that day is below 1 or above `daysInMonth()`:
  `"color": "=index + 2 - weekday(date(year(), month(), 1)) < 1 or index + 2 - weekday(date(year(), month(), 1)) > daysInMonth() ? '#7F849C' : '#CDD6F4'"`.
  Give cells `frame: { "maxWidth": "infinity", "maxHeight": "infinity" }` so six rows fill the height, and
  day numbers 18 pt, so the muted overlay1 needs only 3:1. The Kalenderblatt's large widget is the
  worked example.
- Per-item looks: a computed color instead of a `switch` per cell, on `color`, a stack's `background`, a
  shape's `fill` or `stroke`:
  `"fill": "=index + 1 < day() ? '#CBA6F7' : index + 1 == 24 ? '#F38BA8' : '#313244'"` (past doors mauve,
  the 24th red, future ones surface0; the advent example also checks `month() == 12`),
  `"stroke": "=index + 1 == day() ? '#CDD6F4' : '#313244'"` (today outlined; the other doors get an outline
  in their own fill color, because an expression must return a color and cannot return "no outline"),
  `"background": "=index + 1 == weekday() ? '#CBA6F7' : '#1E1E2E'"` (today's pill),
  `"color": "=index == 6 ? '#F38BA8' : '#CDD6F4'"` (red Sunday). Return only color names or `#RRGGBB`;
  anything else draws the default.
- Data present or not: `has('key')` is true while a key has data (also for 0); pair it with `when` and a
  switch's `missing` ([Missing data](#what-each-family-shows)).

Keep expressions short (500 characters at most) and repeat the same subexpression rather than building
long chains.

### Icons

Use `icon` for glyphs: Orbit's weather glyphs (`weather.partly-day`, …, with role colors) and the
Phosphor set (`footprints`, `drop`, `cake`, `calendar-blank`, `sun-horizon`, `umbrella`, `clock`,
`navigation-arrow`, …; weights `regular`, `fill`, `bold`). Use `weight: "fill"` at small sizes. Use an
SF `symbol` only where only SF Symbols work: `accessoryInline` and a `gauge`'s `symbol`.

Provider logos (`fill`-only, role `main`, `size` × `size`): `brand.claude` (`#D97757`), `brand.deepseek`
(`#4D6BFE`), `brand.gemini` (`#4285F4`), and mono `brand.anthropic`, `brand.cursor`, `brand.grok`,
`brand.openai` (no `colors`, inheriting text color in light/dark). Always use official `brand.*` logos,
never generic symbols (add missing marks via `scripts/generate-icons.mjs`); `matchSymbol` does not apply.

Give every weather glyph in a new widget `"matchSymbol": true`. It then draws as large
as the matching SF Symbol (`weather.partly-day` like `cloud.sun.fill`), the size Apple's weather widgets
use; without it the ink stays inside the `size` × `size` square and the glyph looks a size too small (only
widgets from before revision 2.4 rely on that). With `matchSymbol` the ink reaches up to a fifth of `size`
past each side of the square, above and below as well as left and right: give the glyph `spacing` 7 beside
text at 17 pt, a frame a fifth taller than `size` (or that much `spacing`) above or below text, and a frame
two fifths wider than `size` at a widget edge.

### Anti-patterns

- `expand: true` on the root or a column (centers it) instead of a pinned `frame`.
- `expand` on hour or day columns, or spacers around columns that also expand: uneven gaps, edges not flush.
- A spacer before the first or after the last column.
- `text + spacer + text` without `fixedSize` or `layoutPriority`: truncated labels with room to spare.
- Several spacers for fixed gaps: the layout floats apart in large.
- Thin, ultraLight or light weights for heroes; text under 11 pt; sizes from `style` in widgets.
- A hero `number` next to a `spacer` without `layoutPriority: 1`: it can shrink down to half its size.
- A flexible `spacer` between content without `layoutPriority: -1`: names and labels shrink although the
  column has room.
- Glyph rows without a fixed height; symbols in an unbounded row; colored glyphs with SF `symbol`.
- `primary` text on a custom dark or light fill; muted colors under 4.5:1.
- Colors or more than three lines on the Lock Screen; any stack `background` there, light ones above all
  (they turn into a white block). One highlight `shape` behind a single item is the exception.
- English labels ("High", "Steps") in a German request, or the other way round.
- More than one idea in a small widget, or a large widget that only scales the medium one up.

### Acceptance checklist

Answer each with yes before you deploy; fix and preview again on any no.

1. Did you write a height budget per family, and does it fit with slack?
2. Does `tools.orbit.validate` report no issues?
3. Did you look at every family's image from `tools.orbit.preview` in every pass of the
   [build loop](#build-loop-mandatory): `device` `max` and `standard`, long values, every key `null` and
   counts at `0` (skipped when `dataBindings` is empty), each special date with `now`, and `locale` for a
   language other than German?
4. Are there zero findings, apart from `sf-symbol-approximate`, `text-scaled` at `info`, and the accepted
   cases in the long-value pass (a free-form name ending in "…", a hero of 28 pt or more scaled down)?
5. Is the root pinned top leading, with one leading edge in each column?
6. Are repeated columns flush left and right, with aligned rows?
7. Is every text one line (or a deliberate two), at least 11 pt, with monospaced digits for changing numbers?
8. Is every glyph colored by its role, and does every text reach 4.5:1 (3:1 from 18 pt)?
9. Does each family show one idea at its size, and are the Lock Screen families monochrome without backgrounds?
10. Is every label in the language of the request?
11. Does every family show a real empty state (a `missing` component, `has()` or a `0` case), with no `–`
    except a lone placeholder number in `accessoryCircular` (`–` or `–°`)? A widget without data keys
    (`dataBindings` empty, everything computed from the date, like the advent calendar and the
    Kalenderblatt) has nothing to miss: answer yes when its special days are drawn instead.

### Recipes

The recipes are complete widgets that pass `tools.orbit.validate` and every preview pass. They ship with this
skill as reference files: read one with the `skills` tool, passing the `version` and `revision` that reading
this skill returned and the file name from the table:

```
skills({ app: "orbit", name: "orbit-app", file: "recipes/advent-countdown.json", version, revision })
```

Each file is a whole manifest as `orbit.json` holds it, without `id` (`dataBindings`, `widgets` with every
family); put it in `orbit.json` as `{ "package": { "formatVersion": 1 }, "manifest": … }`. A recipe's `layout`
or `web.html` (the agenda's page) is its app screen: in a package a page goes to `ui/index.html`, so drop
`web.html` or leave both out for a widget-only item. A recipe is an optional
starting point, used when the owner asks for one (names a recipe or asks to start from an example).

| File | Kind | Families |
|---|---|---|
| `recipes/weather.json` | Weather, Catppuccin Mocha, hour strip with sunset column, detail rows in large, empty state with `has()` | small, medium, large, circular, rectangular, inline |
| `recipes/steps-ring.json` | Single stat with progress ring | small, medium, circular gauge, rectangular, inline |
| `recipes/calendar-agenda.json` | List / agenda, Catppuccin Latte; rows hidden with `has()`, empty states without access or events | small, medium, large, rectangular, inline |
| `recipes/birthday-countdown.json` | Countdown with `switch` for today / tomorrow, a `0` case and a `missing` state | small, medium, circular, rectangular, inline |
| `recipes/advent-countdown.json` | Countdown computed from the date, 24-door `repeat` grid with computed colors, after-Christmas and January states | small, medium, circular, rectangular, inline |
| `recipes/kalenderblatt.json` | Date page: week number, week strip from Monday (initials in small), today on a pill, Sunday red; month grid in large; one highlight capsule on the Lock Screen | small, medium, large, circular, rectangular, inline |
| `recipes/sleep.json` | Sleep duration with average and deep sleep, system colors | small, rectangular, inline |
| `recipes/lock-screen.json` | Lock Screen set: gauge, 3-line event, one-line weather | circular, rectangular, inline |
| `recipes/agenda.json` | Two counts (events, reminders) in system colors | small |
| `recipes/steps.json` | Steps with goal, system colors | small, medium, circular, rectangular, inline |
| `recipes/water.json` | Water today with a gauge | small, circular |

Recipes without large leave it out on purpose: a large widget must add a list or detail rows
([What each family shows](#what-each-family-shows)), and their subject has none to add. A countdown (advent,
birthday) has one number and a fixed grid, a single stat (steps, sleep, water, agenda) one value; Orbit then
draws the next smaller family in large. The Lock Screen set has only Lock Screen families. Add large when your
widget has more to show, as the weather, calendar agenda and Kalenderblatt recipes do.

Long values: the recipes fit the longest weather condition, `-12°` and five-digit step counts on both
canvases. Free-form names longer than the row (`Garmisch-Partenkirchen`, a long event title or contact
name) end in "…" at `minScale` 0.9; that is the only accepted truncation.

The weather medium widget, the reference layout. `G(key)` stands for the glyph
`{ "type": "icon", "name": "{key}", "fallback": "weather.cloud", "size": 17, "matchSymbol": true, "colors": C }` with
`C = { "cloud": "#CDD6F4", "sun": "#F9E2AF", "moon": "#B4BEFE", "rain": "#74C7EC", "snow": "#CDD6F4",
"fog": "#A6ADC8", "bolt": "#F9E2AF", "sunrise": "#F9E2AF", "sunset": "#FAB387" }`; write it out in full.

```json
"background": "#1E1E2E",
"systemMedium": { "type": "vstack", "alignment": "leading", "spacing": 0, "padding": 4, "color": "#CDD6F4",
  "frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }, "children": [
  { "type": "hstack", "alignment": "top", "spacing": 0, "children": [
    { "type": "vstack", "alignment": "leading", "spacing": 0, "layoutPriority": 1, "children": [
      { "type": "hstack", "spacing": 4, "children": [
        { "type": "text", "text": "{location.place}", "size": 15, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 },
        { "type": "icon", "name": "navigation-arrow", "weight": "fill", "size": 17 } ] },
      { "type": "text", "text": "{weather.temperature:number}°", "size": 28, "weight": "regular", "lineLimit": 1, "monospacedDigit": true } ] },
    { "type": "spacer", "minLength": 8, "layoutPriority": -1 },
    { "type": "vstack", "alignment": "trailing", "spacing": 6, "layoutPriority": 1, "children": [
      { "type": "hstack", "spacing": 7, "frame": { "height": 21 }, "children": [ G(weather.icon),
        { "type": "text", "text": "{weather.condition}", "size": 13, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 } ] },
      { "type": "text", "text": "H: {weather.high:number}° T: {weather.low:number}°", "size": 13, "weight": "semibold", "lineLimit": 1, "monospacedDigit": true } ] } ] },
  { "type": "spacer", "minLength": 0, "layoutPriority": -1 },
  { "type": "hstack", "spacing": 0, "expand": "horizontal", "frame": { "height": 57 }, "children": [
    { "type": "vstack", "spacing": 2, "children": [
      { "type": "text", "text": "{weather.hour1.time}", "size": 13, "weight": "semibold", "lineLimit": 1, "color": "#A6ADC8", "fixedSize": true },
      { "type": "zstack", "frame": { "height": 21 }, "children": [ G(weather.hour1.icon) ] },
      { "type": "text", "text": "{weather.hour1.temperature:number}°", "size": 13, "weight": "semibold", "lineLimit": 1, "monospacedDigit": true, "fixedSize": true } ] },
    { "type": "spacer", "minLength": 0, "layoutPriority": -1 },
    "… the same column for hour2, then a spacer, … up to hour6 (no spacer after it)"
  ] } ] }
```

`weather.hour1` is the current hour; Orbit inserts sunrise and sunset as their own columns (time `16:25`,
glyph `weather.sunset`). In English, write `H: … L: …`.

Temperatures: `{weather.temperature:number}°` always shows degrees Celsius, compact (`-12°`), as Apple's
weather widgets do in Celsius countries; the recipes use it because their labels are German. For a request
in a Fahrenheit locale (`en-US`), write `{weather.temperature:unit}` (`50 °F` for 10 °C) for every
temperature instead: `:number` would show Celsius with a bare `°`.

A Lock Screen rectangular weather widget: icon and place, temperature with condition, high and low (no
colors, no background):

```json
{ "type": "vstack", "alignment": "leading", "spacing": 0,
  "frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }, "children": [
  { "type": "hstack", "spacing": 4, "children": [
    { "type": "icon", "name": "{weather.icon}", "fallback": "weather.cloud", "size": 14, "matchSymbol": true, "frame": { "width": 21, "height": 18 } },
    { "type": "text", "text": "{location.place}", "size": 15, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 } ] },
  { "type": "text", "text": "{weather.temperature:number}° {weather.condition}", "size": 15, "lineLimit": 1, "minScale": 0.9 },
  { "type": "text", "text": "H: {weather.high:number}° T: {weather.low:number}°", "size": 15, "lineLimit": 1, "monospacedDigit": true, "color": "secondary" } ] }
```

A row with a fixed-width trailing value (large widgets, lists):

```json
{ "type": "hstack", "spacing": 8, "frame": { "height": 30 }, "children": [
  { "type": "icon", "name": "sun-horizon", "weight": "fill", "size": 17, "color": "#FAB387" },
  { "type": "text", "text": "Sonnenuntergang", "size": 15, "weight": "semibold", "lineLimit": 1, "color": "#A6ADC8", "layoutPriority": 1 },
  { "type": "spacer", "minLength": 8, "layoutPriority": -1 },
  { "type": "text", "text": "{weather.sunset:time}", "size": 15, "weight": "semibold", "lineLimit": 1, "monospacedDigit": true } ] }
```

A ring with a centered value (`ring` draws its own track in a faint tone of its color):

```json
{ "type": "zstack", "frame": { "width": 110, "height": 110 }, "children": [
  { "type": "ring", "value": "health.steps.today", "goal": "health.steps.goal", "lineWidth": 12, "size": 110, "color": "#A6E3A1" },
  { "type": "vstack", "spacing": 0, "children": [
    { "type": "text", "text": "{health.steps.progress:percent}", "size": 22, "weight": "semibold", "lineLimit": 1, "monospacedDigit": true },
    { "type": "text", "text": "geschafft", "size": 11, "weight": "semibold", "lineLimit": 1, "color": "#A6ADC8" } ] } ] }
```

A value that reads differently for special cases (`switch` on the number as text, `missing` without
permission or data):

```json
{ "type": "switch", "value": "contacts.birthdays.next.days",
  "cases": { "0": { "type": "text", "text": "Heute", "size": 15, "weight": "semibold", "lineLimit": 1 },
             "1": { "type": "text", "text": "Morgen", "size": 15, "weight": "semibold", "lineLimit": 1 } },
  "default": { "type": "text", "text": "in {contacts.birthdays.next.days:number} Tagen", "size": 15, "weight": "semibold", "lineLimit": 1 },
  "missing": { "type": "text", "text": "Kontakte in Orbit freigeben", "size": 15, "weight": "semibold", "lineLimit": 2, "color": "#A6ADC8" } }
```

A Lock Screen set (no `background`, no colors):

```json
"accessoryCircular": { "type": "gauge", "value": "health.steps.today", "goal": "health.steps.goal", "symbol": "figure.walk" },
"accessoryRectangular": { "type": "vstack", "alignment": "leading", "spacing": 0,
  "frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }, "children": [
  { "type": "text", "text": "{calendar.next.start:time}", "size": 15, "weight": "semibold", "lineLimit": 1, "monospacedDigit": true },
  { "type": "text", "text": "{calendar.next.title}", "size": 15, "weight": "regular", "lineLimit": 1, "minScale": 0.9 },
  { "type": "text", "text": "{calendar.next.location}", "size": 15, "weight": "regular", "lineLimit": 1, "minScale": 0.9, "color": "secondary",
    "when": "=has('calendar.next.location')" } ] },
"accessoryInline": { "type": "hstack", "children": [
  { "type": "symbol", "name": "{weather.symbol}", "fallback": "cloud" },
  { "type": "text", "text": "{weather.temperature:number}° {weather.condition}" } ] }
```

## Manifest

All fields except `summary`, `state`, `queries` and `web` are required. `layout` is required for `formatVersion` 1 and optional for 2, which requires `web` unless the item is widget-only (no `web`, no `layout`, at least one widget). In a package, `orbit.json` holds the manifest without `id` and without `web.html`:

- `formatVersion`: `1` (declarative layout), or `2` for a web app (`web` required; not allowed in 1) or a widget-only item (neither `web` nor `layout`).
- `name`: shown in the list, the title bar and the widget picker; the `<Name>` of `Orbit · <Name>`.
- `symbol`: an SF Symbol name, such as `figure.walk`, `sparkles`, `cup.and.saucer`.
- `tint`: a [color](#colors).
- `version`: integer ≥ 1; raise it on every change.
- `summary`: optional, one line.
- `dataBindings`: every data key the layouts read, except `date.now`. `[]` when none. A web page that reads
  calendars or reminders lists `"calendar.today.count"` or `"reminders.open.count"`, so Orbit asks for access.
- `state`: optional, values the app keeps on the phone (see [State and actions](#state-and-actions)).
- `queries`: optional, lists the phone computes from its calendars, reminders, contacts' birthdays and Health data (see [Queries](#queries)).
- `web`: `{ bridgeVersion: 1, actions?, baseStyle? }`, see [3. The page](#3-the-page); the page itself is `ui/index.html`.
- `layout`: the full-screen component. Optional for `formatVersion` 2.
- `widgets`: `{}` or components for `systemSmall`, `systemMedium`, `systemLarge`,
  `systemExtraLargePortrait`, `accessoryCircular`, `accessoryRectangular`, `accessoryInline`. Extra
  large portrait falls back to large, large to medium, medium to small; lock screen families have no fallback. `accessoryInline` shows one line: the
  first symbol and the text of all `text` and `number` components. `widgets.background` (a
  [fill](#colors)) replaces the default tinted background of the Home Screen families.

No other fields are allowed, in the manifest or in a component. A layout or widget may nest at most 12
levels deep and hold at most 400 components.

## Components

Every component has `type`, and may set `padding` (points), `color`, `expand` (`true`,
`"horizontal"` or `"vertical"`: fill that space, centered) and the layout options `frame` (`{ width,
height, minWidth, maxWidth, minHeight, maxHeight, alignment }`, `maxWidth`/`maxHeight` also
`"infinity"`), `fixedSize` (`true`, `"horizontal"`, `"vertical"`: ideal size, never truncated there),
`layoutPriority` (-10 to 10), `offset` (`{ x, y }`, draws moved without changing the layout) and
`opacity` (0 to 1), applied like SwiftUI modifiers in this order: fixedSize, padding, expand, frame,
background, color, offset, opacity, layoutPriority. `when` (an [expression](#expressions)) hides the
component and its space while it is false or has no value: `"when": "=has('calendar.next2.title')"`.

`link` (widgets only) makes a component tappable: a link (https:, http:, mailto:, tel:, sms:, maps:, orbit:,
calshow:, weather:, x-apple-reminderkit:) or an expression that computes one; `"weather://"` opens the Weather app. Put it on each
event row so a tap opens the Calendar app at that event's start:
`"link": "=calendarURL(item('events', index + 1, 'start'))"` in a repeat over a calendar query, or
`"=calendarURL(calendar.next.start)"` for a key. Medium and larger widgets open the tapped
component's link (don't nest links) and refresh their data on a tap anywhere else, without opening Orbit (executor
queries are fetched live, whatever their `refreshMinutes`); a
small widget opens its first drawn link wherever it is tapped, else refreshes; Lock Screen widgets ignore
`link` and open the app. In `layout` it is an error: use a button with `system.openURL`.

`completeReminder` (widgets only, not with `link` on the same component) completes a reminder in place when the
component is tapped: `"completeReminder": "=item('todo', index + 1, 'id')"` over a reminders query. The whole
frame takes the tap, so give a 13 pt circle symbol a 28 pt `frame`. The row then stays about 5 seconds with
`completed` 1, and a second tap undoes it, so put `completeReminder` and the `frame` on a `switch` over
`"=item('todo', index + 1, 'completed')"`: case `"1"` a `checkmark.circle.fill` symbol, `default` a `circle`. The tapped
component changes at the tap, the rest of the row 1 to 2 seconds later. Beside it, the title opens the
reminder with `"link": "=reminderURL(item('todo', index + 1, 'id'))"`. Small widgets never complete a reminder.

`widgets.tapToggle` switches a Home Screen widget between two views: it names a `flag` in `state`, and a tap that
would only refresh flips that flag first. Give each view its `when`:
`"state": { "costs": { "kind": "flag" } }`, `"widgets": { "tapToggle": "costs", … }`, `"when": "=state.costs == 0"` on
the first view and `"when": "=state.costs == 1"` on the second. All of the app's widgets on the phone share the flag, and
the Watch shows only the `initial` view. A tap on a link or a `completeReminder` does not flip it. A small
widget with a drawn link opens the link, so leave links out of both views: with one only in the second, it cannot switch back. Check the second view with `preview` and `data: { "state.costs": 1 }`.

| `type` | Fields (required in bold) |
|---|---|
| `vstack`, `hstack`, `zstack` | **`children`**, `spacing` (down to -40), `alignment`, `background` (a fill), `cornerRadius` |
| `text` | **`text`** (a template), `style`, `weight`, `alignment`, `lineLimit`, `size` (6–120 points, overrides `style`), `minScale` (0.3–1), `monospacedDigit`, `design` (`default`, `rounded`, `monospaced`, `serif`), `tracking` (±20 points; hero about -0.045 × `size`, tighter can clip the last character; not with `minScale`) |
| `number` | **`value`** (operand), `format`, `style`, `weight`, `size`, `minScale`, `monospacedDigit`, `design`, `tracking` (as for `text`; needs `"minScale": 1`, default 0.5) |
| `ring` | **`value`**, **`goal`** (operands), `lineWidth`, `size` |
| `progress` | **`value`**, **`goal`** |
| `gauge` | **`value`**, **`goal`**, `text`, `symbol`: the lock screen gauge |
| `symbol` | **`name`**, `style`, `size`, `renderingMode`, `colors`, `fallback` |
| `icon` | **`name`**, `weight`, `size` (default 17), `colors` (layer role → color), `fallback` (default `question`), `matchSymbol` (weather glyphs: `true` draws them as large as the matching SF Symbol; set it on every weather glyph) |
| `shape` | **`shape`** (`rectangle`, `roundedRectangle`, `capsule`, `circle`), `fill`, `stroke`, `lineWidth`, `cornerRadius`: fills its space, size it with `frame` |
| `segmentedBar` | **`segments`** (1–20: **`value`**, **`color`**, `label` for VoiceOver), `height` (default 8), `spacing` (default 2), `cornerRadius` (default round ends), `minLength`, `track` |
| `switch` | **`value`** (a data key, `state.<name>` or an expression, no braces), **`cases`** (text → component), `default`, `missing` |
| `repeat` | **`count`** (1–60 or an expression), **`item`**, `columns`, `direction` (`horizontal`, `vertical`), `spacing`, `rowSpacing`, `alignment` |
| `spacer` | `minLength` |
| `divider` | – |

- Operand: a number is a constant; a string is a numeric data key, such as `"health.steps.today"`, or an
  expression such as `"=dayOfYear()"`.
- `style`: `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `footnote`, `caption`, `caption2`.
- `weight`: `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`, `bold`, `heavy`, `black`.
- Symbol `name`: an SF Symbol name, or exactly `{key}` for a key marked "SF Symbol" under [Data keys](#data-keys)
  (`{weather.symbol}`, `{weather.hour1.symbol}`, `{motion.activity.symbol}`); list the key in `dataBindings`.
  `fallback` (default `questionmark`) is drawn while the key has no value. `renderingMode`: `monochrome`
  (default, in `color`), `hierarchical`, `multicolor` (the symbol's own colors, such as a yellow sun), or
  `palette` with `colors`: 1 to 3 colors for its layers.
- Icon `name`: one of Orbit's weather glyphs (`weather.clear-day`, `weather.clear-night`, `weather.partly-day`,
  `weather.partly-night`, `weather.cloud`, `weather.fog`, `weather.drizzle`, `weather.rain`, `weather.snow`,
  `weather.storm`, `weather.sunrise`, `weather.sunset`; weight `fill` only; layer roles `cloud`, `sun`,
  `moon`, `rain`, `snow`, `fog`, `bolt`, `sunrise`, `sunset`), a [Phosphor](https://phosphoricons.com)
  icon name (role `main`; weights `regular`, `bold`, `fill`), a provider logo (`brand.claude` `#D97757`,
  `brand.deepseek` `#4D6BFE`, `brand.gemini` `#4285F4`; mono `brand.anthropic`, `brand.cursor`, `brand.grok`,
  `brand.openai` with no `colors`; `fill` only; always use original logos), or exactly `{key}`
  for a key marked "icon" (`{weather.icon}`, `{weather.hour1.icon}`). A role without an entry in `colors`
  draws in `color`.
- `switch` reads its value as text (whole numbers without decimals, flags as `1`/`0`) and draws the matching
  case, else `default`, else nothing. While the value has no data (no permission, nothing recorded, `state`
  not set) it draws `missing` instead, if set.
- `repeat` draws `item` once per `index` from 0 to `count` − 1: a row, a column with `"direction": "vertical"`,
  or a grid with `columns` where every cell keeps its place.
- `segmentedBar` splits the full width by the values' shares. Values of 0 or less and missing ones draw nothing;
  `minLength` keeps small ones visible; `track` colors an empty bar. Orbit before revision 2.10 keeps the old app version.
- `alignment`: `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`,
  in an `hstack` also `firstTextBaseline`.

Interactive components (in `layout` only, never in `widgets`):

| `type` | Fields (required in bold) |
|---|---|
| `button` | **`title`** (template), **`actions`**, `symbol`, `style` (`prominent`, `bordered`, `plain`) |
| `quickLog` | **`title`**, **`label`** (e.g. `"+250 ml"`), **`actions`**, `subtitle`, `symbol` |
| `stepper` | **`title`**, `state` or `name` (exactly one), `step`, `min`, `max` |
| `toggle` | **`title`**, `state` or `name` (exactly one) |
| `field` | **`name`**, `label`, `placeholder`, `kind` (`text`, `number`) |
| `form` | **`children`**, **`submitTitle`**, **`actions`**, `symbol`, `spacing` |

### Colors

`tint`, `primary`, `secondary`, `tertiary`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`,
`cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, or `#RRGGBB`.

A fill (`widgets.background`, a stack's `background`) is a color, or a gradient
`{ "colors": ["#1E1E2E", "#181825"], "direction": "vertical" }` with 2 to 4 colors and `direction`
`vertical` (default), `horizontal` or `diagonal`. On a dark fill, set `"color": "white"` on the root
stack so text stays readable in light mode.

A component's `color`, a stack's `background`, a shape's `fill` and `stroke` and a segmented bar's segment colors and `track` can be computed: an
expression whose value is a color above, `"=index + 1 == weekday() ? '#CBA6F7' : '#1E1E2E'"`. A value that
is no color draws the default. `tint`, gradients, symbol and icon `colors` and `widgets.background` stay fixed.

## Templates

A template is literal text with `{key}` or `{key:format}` placeholders, and `{=expression}` or
`{=expression:format}` for a computed value; `{{` and `}}` are literal braces. Formats: `plain` (default), `number` (`6,843`), `decimal` (`4.2`), `percent` (for 0…1:
`68%`), `time` (`2:05 PM`), `date` (`12/12/2026`), `weekday` (`Saturday`), `duration` (seconds:
`7 hr, 32 min`), `unit` (the key's display in the phone's units: `2.61 mi`, `97.9°F`). Numbers,
dates and units follow the phone's region settings; the examples are for a US region. Use
`unit` for every key with a unit; `number` shows the stored value (meters, kcal). The one exception is
a temperature in a widget for a Celsius locale: `{weather.temperature:number}°` gives the compact `-12°`; in a Fahrenheit locale use `unit`.

Write all text in the language of the user's request. When an app needs data no key below provides (calendar, weather,
location, …), it needs native code: say so in your report, naming the source `docs/data-bindings.json`
would need.

## Expressions

An expression computes a value on the phone, offline: after `=` in an operand, a switch `value`, a repeat
`count`, a color and `when` (there the `=` is optional; write it anyway), and as
`{=…}` in a template. At most 500
characters and 32 levels deep.

- Names: data keys (listed in `dataBindings`, except `date.now`), `state.<name>`, `now`, `index` inside a
  repeat. Literals: numbers, `'text'` or `"text"`, `true`, `false`.
- Operators: `-x`; `* / %`; `+ -` (`+` joins text); `== != < <= > >=` (one per comparison); `not`/`!`;
  `and`/`&&`; `or`/`||`; `a ?? b` (`a` unless it has no value); `c ? a : b`. A key without data, `1 / 0`
  or wrong kinds give no value; `when` and `and`/`or` treat it as false.
- Numbers: `min`, `max`, `abs`, `floor`, `ceil`, `round(x, digits)`, `clamp(x, low, high)`.
- Dates (device time zone): `day(d)`, `month(d)`, `year(d)`, `hour(d)`, `minute(d)` (without `d`: now),
  `weekday(d)` (1 Monday … 7 Sunday), `week(d)`, `weekYear(d)` (ISO), `dayOfYear(d)`, `daysInYear(d)`,
  `daysInMonth(d)`, `today()`, `date(y, m, d)`, `nextDate(m, d)` (this year's, or next year's once past;
  today counts), `daysUntil(d)`, `daysBetween(a, b)`, `addDays(d, n)`, `calendarURL(d)` (the
  `calshow:` link that opens Calendar at `d`, for `link`).
- `reminderURL(id)`: the link that opens the reminder with that `id` in Reminders, for `link`.
- Text: `weekdayName(n, style)`, `monthName(n, style)` (`long`, `short`, `narrow`; device language),
  `format(x, 'number')` (any [template format](#templates)), `text(x)`, `pad(n, width)`.
- `has('key')`: whether the key or `state.<name>` has data (true for 0); the key goes into `dataBindings`.
- `item('query', n, 'field')`: field of row `n` of a [query](#queries), `n` may be computed.

A widget that reads the date redraws at midnight, with `hour()` every hour, with `minute()` every minute.
`tools.orbit.validate` reports unknown functions and keys, wrong kinds and `index` outside a repeat.

## State and actions

`state` declares up to 20 values kept on the phone (not synced): `{"glasses": {"kind": "number",
"initial": 0, "min": 0, "max": 20, "daily": true}}`. Kinds: `number`, `text`, `flag` (reads 1/0),
`list` (reads one item per line, plus `state.<name>.count`). `daily` resets at midnight. Read them
as `state.<name>` in templates and operands; do not list them in `dataBindings`. A widget-only item needs it only
for `widgets.tapToggle`.

`actions` is a list of 1–5 invocations `{"action": "<id>", "params": {…}}`, run in order. A
parameter is a literal, `{"input": "<name>"}` (a `field`, `stepper` or `toggle` with that `name`) or
`{"data": "<key>"}` (a declared data key or `state.<name>`). The phone asks the owner once per
app and category before the first write, asks again before destructive actions, and checks
every range. Prefer a `quickLog` per common amount plus a `health.undoLast` button for logging apps.

## Queries

When no fixed data key fits ("Lisa's shifts", "the next 8 appointments", "steps of the last 7 days",
"what is due on the Einkauf list", "birthdays of the next 2 months"),
declare a query: the phone computes it offline in the app and the widget, and it needs no Orbit update.
Up to 10 per manifest, named like state (`^[a-z][A-Za-z0-9]{0,31}$`); two apps may use the same name.

Sources, one per `source`; each source's parameters, fields and more examples are in
`skills({ app: "orbit", name: "orbit-app", file: "references/queries.md", version, revision })`. Read it before you write a query.

- `calendar`: events from today on (`days`, `calendars`, `allDay`, `startsFrom`, title filters).
- `reminders`: open reminders by due date, optionally completed ones (`lists`, `dueWithinDays`, `overdue`,
  `undated`, `completed`, `minPriority`, title filters).
- `birthdays`: contacts' birthdays from today on (`days`, `limit`).
- `health`: one Health type's value over the last days, or per day or week (`type`, `aggregate`, `days`, `bucket`).
- `workouts`: workouts of the last days, newest first (`days`, `activity`, `limit`).
- `sleep`: one row per night, oldest first (`nights`).
- `executor`: an Executor tool's result, fetched by the app, shown offline (`path`, `input`, `rows`, `fields`).

Title filters (`titleStartsWith`, `titleContains`, `titleExcludes`) are lists of plain texts, no regular
expressions; field `matched` is the entry that matched.

Read `query.<name>.count` (rows, at most `limit`), `query.<name>.total` (all matches) and `query.<name>.<n>.<field>` for `n` 1 to `limit`; in a repeat use
`item('<name>', index + 1, '<field>')`. Query keys never go into `dataBindings`. `tools.orbit.preview`
fills every row with sample values; pass `data` (such as `"query.shifts.1.title": "Nacht"`) to override.

Shifts of one calendar, with the shift kind from the title:

```json
{
  "queries": {
    "shifts": {
      "source": "calendar", "calendars": ["Lisa"], "days": 21, "limit": 4,
      "titleStartsWith": ["Früh", "Spät", "Nacht", "Bereitschaft", "S3P", "T4P"]
    }
  },
  "widgets": {
    "systemSmall": {
      "type": "vstack", "alignment": "leading", "spacing": 6,
      "children": [
        { "type": "text", "text": "Schichten", "style": "headline" },
        { "type": "repeat", "count": "=query.shifts.count", "direction": "vertical", "spacing": 4, "alignment": "leading", "item": {
          "type": "hstack", "spacing": 6, "children": [
            { "type": "text", "style": "caption", "color": "secondary",
              "text": "{=item('shifts', index + 1, 'days') == 0 ? 'Heute' : weekdayName(weekday(item('shifts', index + 1, 'start')), 'short')}" },
            { "type": "text", "style": "subheadline", "lineLimit": 1, "minScale": 0.7, "text": "{=item('shifts', index + 1, 'matched')}" }
          ]
        } },
        { "type": "text", "text": "Keine Schichten", "style": "caption", "when": "=query.shifts.count == 0" }
      ]
    }
  }
}
```

## Actions

Every action id with its parameters, ranges and permission category, and what is not possible, is in
`skills({ app: "orbit", name: "orbit-app", file: "references/actions.md", version, revision })`. Read it before you write `actions`.

## Data keys

Every data key (date, steps, sleep, workouts, rings, profile, mood, calendar, reminders, birthdays,
location, weather, motion, battery and Health data by type), with its kind, display and meaning, is in
`skills({ app: "orbit", name: "orbit-app", file: "references/data-keys.md", version, revision })`. Read the part for your subject before you write `dataBindings`: list only keys from it.

## Example

A declarative app (formatVersion 1) as `orbit.json`:

```json
{
  "package": { "formatVersion": 1 },
  "manifest": {
    "formatVersion": 1,
    "name": "Hello Orbit",
    "symbol": "sparkles",
    "tint": "indigo",
    "version": 1,
    "summary": "Came to the phone through Executor.",
    "dataBindings": ["health.steps.today"],
    "layout": {
      "type": "vstack", "spacing": 16, "padding": 24,
      "children": [
        { "type": "symbol", "name": "sparkles", "size": 48, "color": "tint" },
        { "type": "text", "text": "Hello Orbit!", "style": "largeTitle", "weight": "bold" },
        { "type": "text", "text": "Today is {date.now:weekday}, {date.now:time}.", "style": "title3", "color": "secondary" },
        { "type": "text", "text": "{health.steps.today:number} steps so far.", "style": "body" }
      ]
    },
    "widgets": {
      "systemSmall": {
        "type": "vstack", "alignment": "leading", "spacing": 4,
        "children": [
          { "type": "symbol", "name": "sparkles", "style": "title2", "color": "tint" },
          { "type": "spacer" },
          { "type": "text", "text": "Hello Orbit", "style": "headline" },
          { "type": "text", "text": "{date.now:weekday}", "style": "caption", "color": "secondary" }
        ]
      },
      "accessoryInline": { "type": "text", "text": "Hello Orbit · {date.now:time}" }
    }
  }
}
```

A step ring for a small widget: `{ "type": "ring", "value": "health.steps.today", "goal":
"health.steps.goal", "lineWidth": 10 }` with both keys in `dataBindings`. Last night's sleep as a
number: `{ "type": "number", "value": "health.sleep.asleep", "format": "duration" }`; a full sleep
app is the recipe `recipes/sleep.json` (with `id`, as Orbit assembles it).

The full contract is `docs/miniapp.schema.json`, `docs/orbit-package.schema.json` and
`docs/miniapp-format.md` in the `hrudek/orbit` repository.
