# App format (formatVersion 1 and 2, revision 2.10)

An app is a JSON manifest, not compiled code. Orbit stores manifests in the App Group
(`group.dev.rudek.orbit`, folder `MiniApps/<id>.json`) and draws them with one SwiftUI renderer in
the app, in the generic "App" widget, in the Apple Watch app and in its "App" complication
(the phone sends them over WatchConnectivity; on the watch a `ring`'s `size` is a maximum). New manifests appear in the app and in the widget
picker without an app update.

The JSON Schema in [`miniapp.schema.json`](miniapp.schema.json) is the strict contract; emit
manifests that validate against it. The `orbit` Executor app validates published manifests with a
generated copy: after changing the schema, run `node integrations/executor-orbit/scripts/sync-schema.mjs`
and redeploy it ([README](../integrations/executor-orbit/README.md)).

Orbit decodes leniently so one mistake does not hide a whole app: unknown fields and
unreadable optional values (an unknown `weight`, `style`, `color`, …) are ignored, and a component
with an unknown `type` or missing required fields draws nothing. A manifest is skipped (and logged)
only when it is not JSON, has a newer `formatVersion`, or lacks `id`, `name`, `symbol`, `version`
or `layout` (version 1). `MiniAppValidator` reports what the schema rejects on the decoded manifest: ids,
names, data keys and their kinds, templates, number ranges, unknown and invalid components. Option
values the decoder ignored are only caught by the schema, except the options since revision 2.2
(`widgets.background` and a stack's `background`, `cornerRadius`, text and number `size`, symbol `renderingMode`, `colors` and `fallback`,
`expand`, `frame`, `fixedSize`, `layoutPriority`, `offset`, `opacity`, `minScale`, `monospacedDigit`,
`design`, `tracking`, the `icon`, `shape`, `segmentedBar`, `switch` and `repeat` options, and `when`): the validator reports those as unreadable,
and also a `null` anywhere in them or as a switch `default` or `missing`, which the schema never allows either.
A component tree, the `layout` or one widget family, that contains an `icon`, `shape`, `segmentedBar`, `switch` or `repeat`
nests at most 12 levels and holds at most 400 components, a `repeat`'s item counted once per cell it can draw
(60 items for a computed count; a grid's rows, and the hidden cells that fill its last row, count too, and its
rows add a level); both validators reject larger ones. A tree without these components, all from revision 2.3 or later,
has no limit, so a manifest that was valid before 2.3 stays valid. The widget preview draws no family over
these limits, whatever it contains. Orbit reads JSON nested at most 512 levels deep (about 255 nested
components); the Executor validator reports a deeper manifest or `orbit.json` instead of checking it.

## Manifest

| Field | Type | |
|---|---|---|
| `formatVersion` | `1` | Format of this document; `2` is described under [Web apps](#web-apps). A newer value is rejected. |
| `id` | string | `^[a-z0-9][a-z0-9-]{0,63}$`, unique; names the file. |
| `name` | string | Shown in the list, the title bar and the widget picker. |
| `symbol` | string | SF Symbol name, e.g. `figure.walk`. |
| `tint` | color | Accent color, see [Colors](#colors). |
| `version` | integer ≥ 1 | Content version; every change counts it up. |
| `summary` | string | Optional, one line under the name. |
| `dataBindings` | data keys | Every key the layouts read (see [Data keys](#data-keys)). |
| `state` | object | Optional values the app keeps on the device (see [State](#state)). |
| `queries` | object | Optional lists the device computes, such as the next shifts from a calendar or the reminders due today (see [Queries](#queries)). |
| `layout` | component | The full-screen app. |
| `widgets` | object | One optional component per family: `systemSmall`, `systemMedium`, `systemLarge`, `systemExtraLargePortrait`, `accessoryCircular`, `accessoryRectangular`, `accessoryInline`; and `background` and `tapToggle`. |

A widget family without a layout falls back to the next smaller home screen layout (extra large portrait
→ large → medium → small); lock screen families have no fallback. `systemExtraLargePortrait` (iOS 27)
fills a whole Home Screen page, 4 × 6 cells; older Orbit builds ignore it. `accessoryInline` shows one
line: the first symbol and the text of all `text` and `number` components.

`widgets.background` (revision 2.2) is a [fill](#colors) for the Home Screen families (small, medium,
large, extra large portrait) and their preview in the app, in place of the default background tinted with `tint`. Lock
screen families and the watch keep the system's background. A fill does not change the text color:
on a dark fill set `"color": "white"` on the root component.

`widgets.tapToggle` (revision 2.9) names a `flag` in `state` that a tap on a Home Screen widget flips, to switch
the widget between two views: see [Two views](#two-views).

## Web apps

`formatVersion` 2 (revision 2.0) describes web apps: the full-screen app is `web.html` instead of
`layout`. `web` is required there and `layout` optional; the Apple Watch shows `layout` when
present. Everything else is as in version 1: `dataBindings`, `widgets` (declarative), `tint`,
`symbol`. Version 1 manifests must not have `web`. Older apps skip version 2 manifests, and a
manifest with a newer `web.bridgeVersion` is skipped like a newer `formatVersion`.

Orbit shows the page full screen under its floating bar. The page talks to Orbit only through
`window.orbit` (bridgeVersion 1, typed in [`orbit.d.ts`](orbit.d.ts)):
- `orbit.data.get({source: 'reminders'})` returns the open reminders (optionally completed ones too, or
  one list), `orbit.data.get({source: 'calendar', from, to})` the events in a range (default: today and
  the next 6 days), each with `id`, counts and the lists or calendars.
  `orbit.data.get({source: 'health', keys})` reads Health [data keys](#data-keys) on the device;
  `orbit.health.requestAccess()` asks for access. `orbit.data.subscribe(listener)`
  (or the window's `orbit-data-changed` event) fires when any of them change, in the page or elsewhere.
- `orbit.reminders.create/update/complete/delete` and `orbit.calendar.create/update/delete` write to
  EventKit and resolve to the saved item. Orbit asks for access on the first call (without it reads are
  empty with `access: "denied"`); a delete first asks natively and rejects with `cancelled` on no.
  Repeating events change one occurrence.
- `orbit.theme` plus CSS variables (`--orbit-tint`, `--orbit-bg`, `--orbit-surface`, `--orbit-text`,
  `--orbit-secondary`, `--orbit-radius`, `--orbit-font-size`, `--orbit-safe-*`), `orbit.haptic(style)`
  (the styles of the `system.haptic` action) and `orbit.close()`.
- `orbit.executor.search({query})`, `describe({paths})` and `call({path, input})` find, describe and run
  Executor tools through Orbit's connection; `call` resolves to the tool's plain value. An approval
  pause asks the user natively (no: `cancelled`); no connection or a failed tool: `unavailable`.

Data comes first from `orbit.data` (the iPhone's reminders, calendars and Health), then `orbit.executor`
(connected services, found with `search` and `describe`, never guessed), `localStorage`/IndexedDB only
for the app's own entries, and a public https API only for what neither covers. Never invented, sample
or hard-coded "real" data: a missing source gets a calm hint, missing iPhone data is reported as
missing data. Page text is in the language of the user's request; dates and numbers use the device locale (`undefined` in `Intl`).

The page may use the network over https: scripts, styles, fonts, images and data from
anywhere (CDN libraries such as Chart.js, web APIs via `fetch`), plus inline code, `data:` and `blob:`
(Orbit's Content Security Policy before its markup allows exactly that; plain http is blocked). Each
app keeps its own `localStorage`, IndexedDB and cookies across launches. The page itself never
navigates away: a tapped link or `window.open` opens in Safari (or the app the URL belongs to). Links
inside the app (`#notes`, `?item=3`) stay, and Orbit's Back steps through them and `history.pushState`.
JS errors reach Orbit's log as name and position only. AI generation writes version 2 for new apps and
dashboards, version 1 for widgets, Health logging, counters and edits of version 1 apps; Apple
Intelligence writes only version 1 and cannot edit a web app (Edit with AI is hidden for them).
[`examples/agenda.miniapp.json`](examples/agenda.miniapp.json)
is a sample.

| Field | Type | |
|---|---|---|
| `bridgeVersion` | `1` | The `window.orbit` API version the page uses. A newer value is rejected like a newer `formatVersion`. |
| `html` | string | One HTML document with `<html>` or `<body>`; it may load files over https. At most 262 144 UTF-8 bytes; aim for 64 KB. |
| `actions` | action ids | Reserved: bridge version 1 cannot run actions; leave it out. |
| `baseStyle` | boolean | Optional. `false` leaves out Orbit's element defaults (body padding, headings, lists, buttons, form fields, details, dialog); the native rules and the component kit stay. |

Every page gets Orbit's native rules: a fixed viewport without zoom, selection only in inputs, no tap highlight or callout. It also gets the `orbit-*` component kit (lists, rows, cards, buttons, inputs, round checkboxes, switches, segmented controls, search fields, stat tiles, badges, sheets, empty states, and `orbit-page`/`orbit-split`/`orbit-columns` layouts that adapt to the unfolded iPhone Duo), listed in [`orbit.d.ts`](orbit.d.ts). `<body>` is padded by `--orbit-safe-*` (unfolded, `--orbit-safe-right` covers the Duo's system column); `<html>` gets the class `orbit-wide` from 600 px content width and `--orbit-content-width`.

`MiniAppValidator` rejects pages over the limit and documents without `<html>`/`<body>`, and
actions outside the list above or listed twice. A page Orbit's AI writes has no files of its own, so link
files by absolute https URL (an agent's package can serve files from `ui/public/`, see [Package](#package)). Shared valid and invalid manifests live in [`fixtures/manifests`](fixtures/manifests):
`cases.json` names the path each invalid one must report and describes the generated size cases.
`MiniAppDesign` (and Executor's `design.ts`; same rules, [`fixtures/design`](fixtures/design)) checks
the design apart from validity: errors (text under 11 px) go into the generator's repair round;
warnings (own viewport, website chrome, other fonts, hard-coded colors, hover-only UI, over-wide
widths, fixed locale, hard-coded records, external fetch) are listed by Executor's `validate`.

## Widget-only items

A `formatVersion` 2 manifest without `web` and without `layout` (revision 2.1) is only widgets: it has
no full-screen app. `widgets` needs at least one family; everything else (`dataBindings`, `tint`,
`symbol`, `summary`) is as in version 1, and the widget layouts are the same read-only components.
Leave out `state` unless `widgets.tapToggle` flips it (see [Two views](#two-views)): nothing else on a
widget writes. Orbit shows such an item in the Widgets tab and under "Only Widgets" in the Apps tab, and opens it as a preview of its widget families with a hint how to add it to the Home
Screen; the widget picker offers it like any app with widgets, and the Apple Watch offers its
accessory families as complications (opened in the watch app it only says so). The phone sends the watch
no Home Screen families, `background` or `tapToggle`, so their size does not count toward what fits there. When a request asks
for a widget and neither an app (App, Webapp, Dashboard …) nor something to log, count or tick off
("baue mir ein Widget"), the generator writes one; anything else gets an app with widgets. An edit
that asks for an app turns it into one.
A version 2 manifest with a `layout` but no `web` is invalid (`web` is reported missing).

## Package

An Orbit app built by an agent is its own Executor app, an "Orbit app package": its slug starts with
`orbit-` (the app is named `Orbit · <Name>`) and its source has `orbit.json` at the root. Agents learn it
from the `orbit-app` skill of the `orbit` Executor app; [`orbit-package.schema.json`](orbit-package.schema.json)
specifies `orbit.json`, and [`fixtures/packages/`](fixtures/packages/cases.json) holds the shared valid
and invalid cases.

| File | |
|---|---|
| `index.ts` | `defineApp({}, {})`, or the app's own server tools (online only) |
| `package.json` | `{ name, private, type: "module", dependencies: { apps: <framework.release> } }` |
| `orbit.json` | `{ "package": { "formatVersion": 1, "build"?, "publishID"? }, "manifest": { … } }` |
| `ui/index.html` | the page; present exactly when `manifest.web` exists; at most 262144 bytes |
| `ui/public/**` | optional text files (JS, CSS, JSON, SVG, …), served to the page at `/<path>`; a link to an HTML file opens it in the app |

- **Assembly:** `package` is dropped; the manifest gets `id` and, for a web app, `web.html` = the text of
  `ui/index.html`. The result must pass this document's schema and checks unchanged (`state`, `layout`,
  `widgets` included). The phone's id is the UUID part of the Executor app id (`app_fec556c2-…` →
  `fec556c2-…`): stable across renames, never reused. Executor's `validate({ files })` assembles with a
  placeholder id.
- `package.formatVersion` is `1`; `build` (a coding agent build's UUID) and `publishID` (Orbit's publish
  operation) are optional UUIDs; no other fields.
- **Rejected:** no `orbit.json`, or one that is not `{ package, manifest }`; `id` or `web.html` inside the
  manifest; `ui/index.html` without `web` or the reverse; an entry that is not `{ path, content }` with
  text content (an object entry such as `{ path, object, size }`, a base64 entry, text with U+0000);
  more than 200 files; more than 4 MB (4194304 UTF-8 bytes) under `ui/public/`; an invalid path.
- **Paths:** ASCII only: `/`-separated segments of `[A-Za-z0-9._-]+`, no leading `/`, no `.` or `..`
  segment; unique when compared ASCII-lowercased (`ui/public/A.js` and `ui/public/a.js` collide). Only files under `ui/public/` are served. All checks run before
  anything is written.
- **Offline rule:** the phone runs the deployed files without a network, so JS and CSS the page needs to
  start are inline or in `ui/public/`. For a page Orbit's own AI writes, the phone vendors `https`
  `<script src>` and `<link rel=stylesheet href>` into `ui/public/vendor/` when it publishes.

## Components

Every component is an object with a `type`. All components also take `padding` (points),
`color` (foreground color for it and its children), `expand` (`true` fills the available space), the
[layout options](#layout-options) `frame`, `fixedSize`, `layoutPriority`, `offset` and `opacity`, and (revision 2.4)
`when`: an [expression](#expressions); while it is false or has no value the component is not drawn and takes no
space, as if it were not there (`"when": "=daysUntil(nextDate(12, 24)) == 0"`). In widgets, (revision 2.6)
`link` makes the component tappable, and (revision 2.7) `completeReminder` completes a reminder: see [Links](#links).

| `type` | Fields | Notes |
|---|---|---|
| `vstack`, `hstack`, `zstack` | `children` (required), `spacing`, `alignment`, `background`, `cornerRadius` | `alignment`: `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`; in an `hstack` also `firstTextBaseline` (revision 2.10, see [Text options](#text-options)). `spacing` may be negative down to -40 to overlap children (revision 2.3). `background` is a [fill](#colors) behind the stack and its padding, with rounded corners of `cornerRadius` points, for tiles. |
| `text` | `text` (required), `style`, `weight`, `alignment`, `lineLimit`, `size`, `minScale`, `monospacedDigit`, `design`, `tracking` | `text` is a [template](#templates). `size`: 6 to 120 points, overrides `style` (fixed, not scaled with Dynamic Type). See [Text options](#text-options). |
| `number` | `value` (required), `format`, `style`, `weight`, `size`, `minScale`, `monospacedDigit`, `design`, `tracking` | One large value. Default format `number`, style `title`, weight `semibold`, design `rounded`, monospaced digits, `minScale` 0.5. |
| `ring` | `value`, `goal` (required), `lineWidth`, `size` | Circular progress `value / goal`. Without `size` it fills its space. |
| `progress` | `value`, `goal` (required) | Linear progress bar. |
| `gauge` | `value`, `goal` (required), `text`, `symbol` | The system lock screen gauge; center shows `symbol` and/or `text`. |
| `symbol` | `name` (required), `style`, `size`, `renderingMode`, `colors`, `fallback` | SF Symbol; `size` in points overrides `style`. See [Symbols](#symbols). |
| `icon` | `name` (required), `weight`, `size`, `colors`, `fallback` | A vector icon from Orbit's icon set, drawn the same on every device (revision 2.3). See [Icons](#icons). |
| `shape` | `shape` (required), `fill`, `stroke`, `lineWidth`, `cornerRadius` | `rectangle`, `roundedRectangle`, `capsule` or `circle`, filling its proposed space; size it with `frame` (revision 2.3). `fill` is a [fill](#colors), default `color`; `stroke` a color drawn inside the edge, `lineWidth` default 1; `cornerRadius` for `roundedRectangle`. |
| `segmentedBar` | `segments` (required), `height`, `spacing`, `cornerRadius`, `minLength`, `track` | One bar split into colored segments by their values' shares (revision 2.10). See [Segmented bar](#segmented-bar). |
| `switch` | `value`, `cases` (required), `default`, `missing` | Draws one of several components by a value (revision 2.3). See [Switch](#switch). |
| `repeat` | `count`, `item` (required), `columns`, `direction`, `spacing`, `rowSpacing`, `alignment` | Draws `item` `count` times in a row, a column or a grid (revision 2.4). See [Repeat](#repeat). |
| `spacer` | `minLength` | Flexible space. |
| `divider` | – | A thin line. |

`value` and `goal` are *operands*: a JSON number is a constant, a string is a numeric data key
(`"value": "health.steps.today"`, `"goal": 10000`) or (revision 2.4) an [expression](#expressions) that
computes a number (`"value": "=dayOfYear()"`, `"goal": "=daysInYear()"`). A `number` shows an expression's value
in its `format`.

`style`: `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`,
`footnote`, `caption`, `caption2`. `weight`: `ultraLight`, `thin`, `light`, `regular`, `medium`, `semibold`,
`bold`, `heavy`, `black` (the first three since revision 2.2; older apps draw them regular).

Rings and progress bars draw in the component's `color`, else the tint.

### Layout options

Revision 2.3 adds SwiftUI's layout modifiers to every component. All are optional; older apps ignore them.

| Field | Values | |
|---|---|---|
| `expand` | `true`, `false`, `"horizontal"`, `"vertical"` | Fill the available width and height, or one of them (the axes since 2.3). |
| `frame` | `{ "width", "height", "minWidth", "maxWidth", "minHeight", "maxHeight", "alignment" }` | SwiftUI `.frame`: 0 to 2000 points each; `maxWidth` and `maxHeight` also `"infinity"`; a minimum must not be above its maximum. `alignment` places the content in the frame (default `center`). |
| `fixedSize` | `true`, `"horizontal"`, `"vertical"` | Take the ideal size on that axis instead of the offered one: text never truncates or wraps there. |
| `layoutPriority` | -10 to 10 | Siblings with a higher priority get their space first (default 0). A `switch` without its own passes on the priority of its drawn case. |
| `offset` | `{ "x", "y" }` | Move the drawn component by points without changing the layout. |
| `opacity` | 0 to 1 | |

Orbit applies them in this order: the component with its own options, `fixedSize`, `padding`, `expand`,
`frame`, a stack's `background`, `color`, `offset`, `opacity`, `layoutPriority`. So `frame` sizes the
padded component and a stack's background fills the frame.

### Text options

`text` and `number` take (revision 2.3) `minScale` (0.3 to 1: shrink to this fraction of the size before
truncating), `monospacedDigit` (`true` gives every digit the same width, so columns of numbers line up)
and `design` (`default`, `rounded`, `monospaced`, `serif`). `number` also takes `size` (6 to 120 points).

```json
{ "type": "text", "text": "{weather.condition}", "size": 13, "weight": "semibold", "minScale": 0.9, "lineLimit": 1 }
```

Both also take (revision 2.10) `tracking`: -20 to 20 points added after every character, the last one included.
A large number looks right at about -0.045 × its size; much tighter tracking can clip the last character (seen at -2 on
24 points). The points stay the same when `minScale` shrinks the text, so do not combine the two:
a `number` with `tracking` needs `"minScale": 1`, as its default is 0.5.

`"alignment": "firstTextBaseline"` (revision 2.10) puts the first lines of text in an `hstack` on one baseline,
whatever their sizes; a child without text stands on it with its bottom edge. It works only as the alignment of an
`hstack`, not in other stacks, a `repeat`, a `frame` or a `text`.

```json
{ "type": "hstack", "alignment": "firstTextBaseline", "spacing": 5, "children": [
  { "type": "text", "text": "50,20", "size": 40, "weight": "bold", "tracking": -1.8 },
  { "type": "text", "text": "$ spent", "size": 18, "color": "secondary" } ] }
```

### Symbols

`name` is an SF Symbol name, or (revision 2.2) exactly `{key}` for a data key whose values are SF Symbol
names; the [Data keys](#data-keys) tables mark them "text (SF Symbol)": `weather.symbol`,
`weather.hour1.symbol` … `weather.hour6.symbol` and `motion.activity.symbol`. The key goes into
`dataBindings` like any other. Other keys, `state.*` and text around the placeholder are rejected.
While the key has no value, or its value is no SF Symbol on the device, the symbol draws `fallback`
(a fixed name, default `questionmark`).

`renderingMode` (revision 2.2):

| Value | |
|---|---|
| `monochrome` (default) | One color: the component's `color`, else the inherited one. |
| `hierarchical` | One color in layered opacities. |
| `palette` | `colors` (required, 1 to 3 [colors](#colors)) for the symbol's layers in order. |
| `multicolor` | The symbol's own colors (a yellow sun, a blue rain drop); uncolored parts use `color`. |

```json
{ "type": "symbol", "name": "{weather.hour1.symbol}", "fallback": "cloud", "renderingMode": "multicolor", "size": 17 }
```

### Icons

An `icon` (revision 2.3) draws a vector icon from [docs/icons/icons.json](icons/icons.json) in a square
of `size` points (default 17). It looks the same in the app, in widgets and on Apple Watch, and its layers
take separate colors.

- `name`: a [Phosphor](https://phosphoricons.com) icon (`cloud-sun`, `navigation-arrow`, `drop`, …; MIT,
  see [docs/icons/PHOSPHOR-LICENSE.txt](icons/PHOSPHOR-LICENSE.txt)), or one of Orbit's weather glyphs:
  `weather.clear-day`, `weather.clear-night`, `weather.partly-day`, `weather.partly-night`, `weather.cloud`,
  `weather.fog`, `weather.drizzle`, `weather.rain`, `weather.snow`, `weather.storm`, `weather.sunrise`,
  `weather.sunset`. Or a provider logo: `brand.anthropic`, `brand.claude`, `brand.cursor`, `brand.deepseek`,
  `brand.gemini` (from [Simple Icons](https://simpleicons.org), CC0, see
  [docs/icons/SIMPLE-ICONS-LICENSE.md](icons/SIMPLE-ICONS-LICENSE.md)), `brand.grok` (xAI's Grok mark),
  and `brand.openai` (Phosphor's `open-ai-logo`), each only for the provider it names. Always use a
  provider's official `brand.*` logo rather than a generic icon (add missing provider marks via
  `scripts/generate-icons.mjs`). Monochrome logos (`brand.anthropic`, `brand.cursor`, `brand.grok`,
  `brand.openai`) omit `colors` so they inherit the foreground color in both light and dark appearances. Or
  exactly `{key}` for a data key whose values are icon names, such as
  `weather.icon` and `weather.hour1.icon` … `weather.hour6.icon` (the [Data keys](#data-keys) tables mark
  them "text (icon)"); the key goes into `dataBindings`.
- `weight`: `regular` (default), `bold` or `fill` for Phosphor icons. `thin`, `light` and `duotone`
  are accepted for older apps and drawn as `regular`. Weather glyphs and provider logos have only `fill`
  and draw every weight as `fill`.
- `colors`: layer role to [color](#colors). Phosphor icons and provider logos have one role, `main`. Weather glyph layers have the roles `cloud`, `sun`, `moon`,
  `rain`, `snow`, `fog`, `bolt`, `sunrise` and `sunset`. A layer whose role has no entry draws in the
  component's `color`, else the inherited one.
- `fallback`: a fixed icon name drawn while `{key}` has no value or names no icon (default `question`).

The icon takes a `size` × `size` square in the layout, and a weather glyph's ink stays inside it. With
`"matchSymbol": true` (revision 2.4) a weather glyph is drawn as large as the matching SF Symbol at font size `size` instead
(`weather.cloud` like `cloud.fill`, `weather.partly-day` like `cloud.sun.fill`), so its ink may reach up to a
fifth of `size` past each side of the square, like a symbol's. Leave room for that beside and below text, e.g.
stack `spacing` 7 at size 17, or a `frame` a fifth taller than `size` above text.

```json
{ "type": "icon", "name": "weather.partly-day", "size": 17, "matchSymbol": true, "colors": { "cloud": "#CDD6F4", "sun": "#F9E2AF" } }
```

icons.json is `{ "version": 1, "grid": 256, "license", "icons": { "<name>": { "<weight>": [ { "d", "role",
"opacity" } ] } } }`: each layer is SVG path data in a 256 × 256 grid, filled with the nonzero rule,
drawn in order. `scripts/generate-icons.mjs` builds it from the pinned npm packages `@phosphor-icons/core`
and `simple-icons` (24-unit logos scaled to the grid) and the weather glyphs it draws itself, which may leave the grid; tools that preview widgets read the same file.

### Segmented bar

A `segmentedBar` (revision 2.10) shows how a total splits up: one bar over the offered width (narrow it with `frame`),
cut into 1 to 20 `segments` in the given order, each as long as its value's share of the sum.

| Field | |
|---|---|
| `segments` | `value` (required): an operand. `color` (required): a [color](#colors), may be computed. `label`: a [template](#templates) for VoiceOver. |
| `height` | 1 to 200 points, default 8. |
| `spacing` | The gap between segments, default 2 points. Gaps are transparent. |
| `cornerRadius` | Of the bar's two ends, default half the height (round). Segments meet the gaps with straight edges. |
| `minLength` | The shortest a segment with a value above 0 gets, default 0 points. |
| `track` | A color that fills the bar while no value is above 0, may be computed. Without it the bar then stays empty but keeps its height. |

A value that is 0, below 0 or missing draws no segment and no gap. The segments share the width that the gaps leave;
those shorter than `minLength` get it, and the others share the rest in proportion. When the bar is too narrow, the
gaps take at most half of it and `minLength` at most an equal part of the rest.

In the tinted and clear Home Screen styles, where the system replaces every color with one, the segments keep apart by
opacity: from 100 % for the first in `segments` to 30 % for the last. VoiceOver reads each drawn segment's `label` and its share
("Anthropic 63%, OpenAI 25%"), without a `label` only the share.

```json
{ "type": "segmentedBar", "height": 12, "minLength": 3, "track": "#313244", "segments": [
  { "value": "state.food", "color": "#338CED", "label": "Food" },
  { "value": "state.rent", "color": "#E76624", "label": "Rent" },
  { "value": "=max(0, state.budget - state.food - state.rent)", "color": "gray", "label": "Left" } ] }
```

A whole widget with a total, a bar and a legend: [`api-spend.miniapp.json`](fixtures/segmented-bar/api-spend.miniapp.json).

### Switch

A `switch` (revision 2.3) draws the component in `cases` whose name equals the text of `value`, else
`default`, else nothing. `value` is a data key or `state.<name>` without braces; a whole number of at
most 2^53 (9007199254740992) either way reads as its digits without decimals (`3`, `-12`,
`1000000000000000`; `-0` reads as `0`), a `flag` state as `1` or `0`. Other numbers read as Swift's
`String(Double)` (`2.5`, `1e+16`); match those with `default` instead of a case. Keys inside cases count
for `dataBindings` like any other. An input (`field`, `stepper` or `toggle`) inside a case is drawn
only with its case, so only components in the same case can read it with `{"input": …}`; the same holds for
an input in a component with `when` (revision 2.4): only components inside that one, or inside a sibling with
the same `when` text, read it. A hidden input gives an action no value. Since revision 2.4
`value` can be an [expression](#expressions); its value reads as with `text(…)`:
`"=weekday() >= 6 ? 'weekend' : 'workday'"`.

A value has no data when its key has none: Orbit lacks the permission, nothing was recorded, the source has
not answered yet, or the `state` value is not set; an expression has none when it [has no value](#expressions).
Without `missing` such a switch draws `default` like a value no case names, as before revision 2.4. With
`missing` (revision 2.4) it draws that instead, so a widget can tell "no data" from a real value such as 0:
`"missing": { "type": "text", "text": "Health-Zugriff erlauben" }`. Elsewhere `has("key")` is true while a key
has data: `"when": "=not has('health.steps.today')"`.

```json
{ "type": "switch", "value": "weather.hour1.symbol",
  "cases": { "sun.max.fill": { "type": "icon", "name": "weather.clear-day" },
             "cloud.rain.fill": { "type": "icon", "name": "weather.rain" } },
  "default": { "type": "icon", "name": "weather.cloud" } }
```

### Repeat

A `repeat` (revision 2.4) draws `item` once per number from 0 to `count` − 1; inside `item`, expressions
read that number as `index`. `count` is a whole number from 1 to 60, or an expression whose value is rounded
down and kept within 0 to 60 (`"=daysInMonth()"`, `"=state.count"`; a bare data key is not a count). Without `columns` the items form a row, or a column with `"direction":
"vertical"`, like a stack with `spacing` and `alignment`. With `columns` they form a grid: rows of `columns`
items, `rowSpacing` (default `spacing`) between rows; every cell keeps its place, so items whose `when` is
false and the cells after the last item stay empty. A repeat counts like its item drawn once per cell toward
the 400 components; interactive components cannot be inside one. A [computed color](#colors) gives each item
its own look:

```json
{ "type": "repeat", "count": 24, "columns": 6, "spacing": 5,
  "item": { "type": "text", "text": "{=index + 1}",
            "color": "=index + 1 < day() ? '#CBA6F7' : index + 1 == day() ? 'primary' : '#6C7086'" } }
```

A week strip from Monday: `"count": 7`, the day `{=day(addDays(today(), index + 1 - weekday()))}`, its name
`{=weekdayName(index + 1, 'short')}`, today where `index + 1 == weekday()`. The
[advent calendar](examples/advent-countdown.miniapp.json) and the
[Kalenderblatt](examples/kalenderblatt.miniapp.json) examples use both.

### Links

In a Home Screen widget, `link` (revision 2.6) on any component opens a link when that component is tapped:
a link starting with https:, http:, mailto:, tel:, sms:, maps:, orbit:, calshow:, weather: or
x-apple-reminderkit:, at most 2000 characters, or an [expression](#expressions) that computes one.
`"link": "weather://"` opens the Weather app.
Its usual value is `calendarURL(d)`, which opens the Calendar app at an event's start (iOS has no link to one
event):

```json
{ "type": "repeat", "count": "=query.events.count", "direction": "vertical",
  "item": { "type": "hstack", "link": "=calendarURL(item('events', index + 1, 'start'))",
            "children": [ { "type": "text", "text": "{=item('events', index + 1, 'title')}" } ] } }
```

`"link": "=calendarURL(calendar.next.start)"` does the same for `calendar.next`, `calendar.upcoming1` and the
other event keys. The tap opens the link in its app, such as Calendar, without opening Orbit. `link` works
only in `widgets`; in `layout` use a [button](#interactive-components) with `system.openURL`. Older apps ignore
it.

`completeReminder` (revision 2.7) on any component completes a reminder in place when that component is tapped.
Its value is an expression that computes the reminder's `id`, a field of a [reminders query](#reminders-source-reminders).
The row then stays where it is for about 5 seconds with `completed` 1, also in a query without completed reminders,
and a second tap in that time makes the reminder open again. Draw the circle from `completed`, so the row shows as
done. What the tapped component itself draws from `completed`, `completedAt` and `overdue` changes at the tap; the rest
of the widget, such as a title beside it, follows a moment later, when the reminder is saved. `reminderURL(id)` is the link that opens the reminder in the
Reminders app; Apple does not document its scheme, only forum posts describe it. The open reminders of the default
list, each with a circle that completes it and a title that opens it (`"todo": { "source": "reminders",
"defaultList": "only" }`):

```json
{ "type": "repeat", "count": "=query.todo.count", "direction": "vertical", "alignment": "leading",
  "item": { "type": "hstack", "spacing": 4, "children": [
    { "type": "switch", "value": "=item('todo', index + 1, 'completed')",
      "cases": { "1": { "type": "symbol", "name": "checkmark.circle.fill", "size": 13 } },
      "default": { "type": "symbol", "name": "circle", "size": 13 },
      "frame": { "width": 28, "height": 28 }, "completeReminder": "=item('todo', index + 1, 'id')" },
    { "type": "text", "text": "{=item('todo', index + 1, 'title')}", "lineLimit": 1,
      "link": "=reminderURL(item('todo', index + 1, 'id'))" } ] } }
```

The component's whole frame takes the tap, so give a small circle a larger `frame`. The tap asks for no
confirmation and needs no grant, only the Reminders permission; a reminder that is already completed or deleted
stays as it is, and a repeating one moves on to its next date, which the widget shows once the 5 seconds are over.
A tap on a row that is out of date, such as a completed one after its 5 seconds, only refreshes. `completeReminder` works only in `widgets` and not
on a component with `link`. Older apps ignore it.

What a tap on a widget does:

- Medium, large and extra large: a component with a link opens it, one with `completeReminder` completes its
  reminder (don't nest such components); a tap anywhere else refreshes the widget in place: it reads the calendar,
  reminders and Health again, and the weather once it is older than 30 minutes, and fetches the app's
  [executor queries](#executor-source-executor), whatever their `refreshMinutes`. It does not open Orbit.
- Small: iOS gives it one tap target, so it opens its first drawn link wherever it is tapped, or refreshes
  without one. It never completes a reminder.
- Lock Screen and Watch: open the app; `link` and `completeReminder` are ignored.

A computed link with no value or another scheme is no link: a tap there refreshes.

#### Two views

`widgets.tapToggle` (revision 2.9) is the name of a `flag` in [`state`](#state). A tap that refreshes the widget
flips the flag first, so one tap shows the other view with its data read again, and the next tap goes back:

```json
"state": { "costs": { "kind": "flag" } },
"widgets": {
  "tapToggle": "costs",
  "systemSmall": { "type": "vstack", "children": [
    { "type": "text", "text": "{query.usage.1.percent} %", "when": "=state.costs == 0" },
    { "type": "text", "text": "{query.usage.1.costs} €", "when": "=state.costs == 1" } ] }
}
```

`initial` picks the view before the first tap. All widgets of the app on the iPhone share the flag; the Apple Watch
always shows the `initial` view. A tap that opens a link or completes a reminder does not flip it. A small
widget with a drawn link opens the link, so if only the second view has a link, the widget cannot switch back. The
view switches even when an executor query cannot be fetched; the last values then stay. Older apps ignore `tapToggle` and keep showing the `initial` view.

### Interactive components

These run [actions](#actions) or change [state](#state). They belong in `layout` only: widgets, the
watch and the complication stay read-only (the validator rejects them in `widgets`; the watch draws
them disabled).

| `type` | Fields | Notes |
|---|---|---|
| `button` | `title` (required, template), `actions` (required), `symbol`, `style` | `style`: `prominent` (default), `bordered`, `plain`. |
| `quickLog` | `title` (required, template), `label` (required), `actions` (required), `subtitle` (template), `symbol` | A row with a trailing button, e.g. title "Water", label "+250 ml". |
| `stepper` | `title` (required, template), `state` or `name` (one), `step`, `min`, `max` | − and + for a number state or a number input. |
| `toggle` | `title` (required, template), `state` or `name` (one) | A switch for a flag state or a yes/no input. |
| `field` | `name` (required), `label`, `placeholder`, `kind` | A text (default) or `number` input. |
| `form` | `children` (required), `submitTitle` (required), `actions` (required), `symbol`, `spacing` | Fields and a submit button; clears its inputs after the actions succeed. |

`actions` is a list of 1 to 5 invocations, run in order; the first failure stops the rest:

```json
{ "type": "quickLog", "title": "Water", "symbol": "drop.fill", "label": "+250 ml",
  "actions": [{ "action": "health.logWater", "params": { "milliliters": 250 } }] }
```

A parameter value is a literal (number, string or boolean, checked against the action's type and
range), `{"input": "<name>"}` (the current value of a `field`, `stepper` or `toggle` with that
`name`; names are unique per layout), or `{"data": "<key>"}` (a data key from `dataBindings`, or
`state.<name>`). Choices and state names are literals only. Text from a number field is read as a
number where the action wants one.

### State

`state` declares up to 20 values the app keeps on this device, in the App Group, so its widgets
can show them. They are not synced to Executor or other devices.

```json
"state": {
  "glasses": { "kind": "number", "initial": 0, "min": 0, "max": 20, "daily": true },
  "note": { "kind": "text" },
  "done": { "kind": "flag" },
  "shopping": { "kind": "list" }
}
```

| `kind` | Reads as | |
|---|---|---|
| `number` | `state.<name>` (number) | `min`/`max` clamp every change. |
| `text` | `state.<name>` (text) | Up to 500 characters. |
| `flag` | `state.<name>` (number: 1 on, 0 off) | |
| `list` | `state.<name>` (text, one item per line), `state.<name>.count` (number) | Up to 100 items. |

`initial` is the value before the first change (0, empty, off). `daily: true` returns it to `initial`
at midnight, for counters such as "glasses today". `state.*` keys work in templates and operands
like data keys but are not listed in `dataBindings`; they must be declared in `state`. Change them
with a `stepper` or `toggle` bound to `state`, with the `state.*` actions, or a flag with a tap on a widget
([`widgets.tapToggle`](#two-views)).

### Colors

`tint`, `primary`, `secondary`, `tertiary`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`,
`cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, or `#RRGGBB`.

A *fill* (revision 2.2; `widgets.background` and a stack's `background`) is a color, or a linear gradient of
2 to 4 colors: `{ "colors": ["#1E1E2E", "#181825"], "direction": "vertical" }`. `direction`:
`vertical` (top to bottom, default), `horizontal` (leading to trailing), `diagonal` (top leading to
bottom trailing).

A component's `color`, a stack's `background`, a shape's `fill` and `stroke`, and a segmented bar's segment colors and
`track` can be computed (revision 2.4): an [expression](#expressions) whose value is one of the colors above,
`"=index + 1 == weekday() ? '#CBA6F7' : '#1E1E2E'"`. A value that is no color draws the default (the
inherited color, no background, the default fill or no outline). The validators check that the expression
computes text and that every color it returns as written (`'#CBA6F7'`, `'red'`) is one. `tint`, gradient
colors, symbol and icon colors and `widgets.background` stay fixed.

## Templates

Text is literal except for placeholders: `{key}` or `{key:format}` inserts a data value, `{=expression}` or
`{=expression:format}` (revision 2.4) a computed one ([Expressions](#expressions)), `{{` and `}}` are literal
braces. A missing value shows as `–`.

`Today {health.steps.today:number} of {health.steps.goal:number} steps`

Numbers and dates follow the device's region settings; the examples are for a US region.

| Format | Value | Example (en-US) |
|---|---|---|
| `plain` (default) | number, date or text | `6843`, `12/12/2026, 2:05 PM`, `Running` |
| `number` | number | `6,843` |
| `decimal` | number | `4.2` |
| `percent` | fraction 0…1 | `68%` |
| `time` | date | `2:05 PM` |
| `date` | date | `12/12/2026` |
| `weekday` | date | `Saturday` |
| `duration` | number of seconds | `7 hr, 32 min` |
| `unit` | number | The key's display (see [Data keys](#data-keys)): `2.61 mi`, `97.9°F`, `97%` |

Use `unit` for every key with a unit (distances, energy, temperatures, percentages, durations), so the
value follows the region's units; `number` and `decimal` show the stored value (meters, kcal, °C).
A constant formatted with `unit` shows as `number`.

## Expressions

Revision 2.4 computes values on the device, offline and the same on every device: days until a date, the
week number, a week strip, the doors of an advent calendar. An expression is a string that starts with `=`
in an operand (`value`, `goal`), a switch `value`, a repeat `count` and a [color](#colors); `{=…}` in a
template; and `when` (there the `=` is optional). At most 500 characters (a longer one is invalid before it is
read), nested at most 32 levels (a sum of more than about 30 terms nests deeper than that).

`Noch {=daysUntil(nextDate(12, 24))} Tage` · `"when": "=weekday() >= 6"` · `"value": "=health.steps.today / 1000"`

- Values: numbers, text, `true`/`false`, dates, or no value (a key without data, an impossible operation
  such as `1 / 0`). Literals: `12`, `2.5`, `"text"` or `'text'` (a backslash escapes the next character),
  `true`, `false`.
- Names: data keys (`health.steps.today`, `calendar.next.start`), `state.<name>`, `now` (the same as
  `date.now`: the time the view is drawn) and `index` inside a repeat's item. Keys go into `dataBindings`
  except `date.now`.
- Operators, from strongest binding: `-x`; `*`, `/`, `%`; `+`, `-`; `==`, `!=`, `<`, `<=`, `>`, `>=` (one per
  comparison: write `a < b and b < c`); `not` (or `!`); `and` (or `&&`); `or` (or `||`); `a ?? b` (`a` unless it
  has no value); `condition ? a : b`. Parentheses group.
- `+` adds numbers and joins text when either side is text (`'KW ' + week()`). `%` is the remainder with
  the sign of the divisor (`-1 % 7` is 6). `==` compares any two values (different kinds are unequal); `<`
  and the others compare two numbers, texts (by UTF-16 code units) or dates. `and`, `or`, `not` and `when`
  treat `false`, `0`, empty text and no value as false. An operation on no value, or on the wrong kinds,
  has no value.

| Function | Result |
|---|---|
| `min(a, b, …)`, `max(a, b, …)`, `abs(x)`, `floor(x)`, `ceil(x)` | Numbers. |
| `round(x)`, `round(x, digits)` | Halves away from zero; `digits` 0 to 6. |
| `clamp(x, low, high)` | `x` kept within `low` and `high`. |
| `day(d)`, `month(d)`, `year(d)`, `hour(d)`, `minute(d)` | Parts of the date `d` in the device's time zone; without `d`, of now. |
| `weekday(d)` | 1 (Monday) to 7 (Sunday). |
| `week(d)`, `weekYear(d)` | ISO 8601 week (1 to 53) and the year it belongs to (`week(date(2027, 1, 1))` is 53 of 2026). |
| `dayOfYear(d)`, `daysInYear(d)`, `daysInMonth(d)` | 1 to 366, 365 or 366, 28 to 31. |
| `today()` | The start of today: midnight, or the first time of the day when the clock skips midnight (in Santiago on 6 September 2026 it starts at 01:00). |
| `date(y, m, d)` | The start of that day; months and days roll over (`date(2026, 13, 1)` is 1 January 2027, day 0 the last day of the month before). |
| `nextDate(m, d)` | This year's `date(year(), m, d)`, or next year's once it is past; today counts. |
| `daysUntil(d)`, `daysBetween(a, b)` | Whole calendar days from today to `d` (0 today, negative before), from `a` to `b`, the same across daylight saving changes. |
| `calendarURL(d)` | Revision 2.6: the link that opens the Calendar app at `d`, as `calshow:` and the whole seconds since 2001-01-01 UTC (`calshow:819759600` for `date(2026, 12, 24)` in Berlin), for a [link](#links). |
| `reminderURL(id)` | Revision 2.7: the link that opens the Reminders app at the reminder with that `id`, `x-apple-reminderkit://REMCDReminder/<id>`, for a [link](#links); no value without an id. |
| `addDays(d, n)` | The same clock time `n` days later; a time the clock skips moves forward by the gap, a time it repeats is the first one. |
| `weekdayName(n, style)`, `monthName(n, style)` | Name of weekday 1 to 7 (Monday first) or month 1 to 12 of the Gregorian calendar, in the device language whatever calendar the device uses; `style` `"long"` (default), `"short"` (`Mo`, `Mär`) or `"narrow"`. |
| `format(x, "format")` | Text like `{x:format}` with a [format](#templates); the last digit rounds half to even (`format(2.5, 'number')` is `2`). A data key's own value, also as the branch a condition or `??` takes, keeps the key's unit with `unit` (`format(weather.temperature, 'unit')` is `68 °F` in en-US, like `{weather.temperature:unit}` and `{=weather.temperature:unit}`); a computed number has none. |
| `text(x)` | Plain text: numbers without grouping and with up to 6 decimals (`2.5`), dates as `2026-12-24`. |
| `pad(n, width)` | A whole number with leading zeros: `pad(5, 2)` is `05`. |
| `has("key")` | Whether the data key or `state.<name>` has data, written in quotes: `true` for 0 and empty text, `false` without permission or data. The key goes into `dataBindings`. `has("index")` is true inside a repeat's item. |
| `item("query", n, "field")` | Revision 2.5: the field of row `n` of a [query](#queries), as `query.<query>.<n>.<field>`; the name and field are written in quotes, `n` may be computed: `item("shifts", index + 1, "title")`. No value when `n` is not a whole number from 1 or the row is missing. |

Dates count whole days in the proleptic Gregorian calendar. Unknown functions, wrong argument counts and
syntax errors make the expression invalid; both validators report them with unknown and undeclared keys,
`index` outside a repeat and arguments or operands of the wrong kind. An operand must compute a number (a
computed color text) in at least one of its branches: through conditions, `??`, `+`, arithmetic and functions,
combinations that give no value don't count, and a value of unknown type fits. An
invalid expression has no value on the device. A widget whose expressions read the date updates at midnight;
with `hour()` every hour, with `minute()`, or `now` shown with its time (`{=now:time}`, `{date.now:time}`,
`format(now, 'time')`), every minute. Orbit and the Executor app's widget preview evaluate
expressions with the same rules; [docs/fixtures/expressions.json](fixtures/expressions.json) holds the cases
both are tested against.

## Queries

`queries` (revision 2.5) declares up to 10 lists the device computes from its own data or fetches from
Executor, so an app needs no new data keys for "the next 8 appointments", "Lisa's shifts" or "my important
unread mails". Each entry is named like a state value
(`^[a-z][A-Za-z0-9]{0,31}$`) and has a `source` with that source's parameters. Orbit computes queries in the
app and in the widget extension, where it updates them when an event starts or ends and at midnight, like the
calendar keys. Each app has its own values: two apps may use the same query name.

```json
"queries": {
  "shifts": {
    "source": "calendar", "calendars": ["Lisa"], "days": 21, "limit": 5,
    "titleStartsWith": ["Früh", "Spät", "Nacht", "Bereitschaft", "S3P", "T4P"]
  }
}
```

A query reads as these keys, in templates, operands, switch values, `has()` and actions' `{ "data": … }`. They are
not listed in `dataBindings`; the validators check them against the query instead.

| Key | Kind | |
|---|---|---|
| `query.<name>.count` | number | Rows, at most `limit`. |
| `query.<name>.total` | number | Every matching row, also past `limit`. |
| `query.<name>.<n>.<field>` | field's kind | Field of row `n`, from 1 to `limit`; no value past the rows there are. |
| `query.<name>.<field>` | field's kind | A value of the whole query, where the source has one: `query.<name>.value` of a health query. |

In a `repeat` read the rows with `item("<name>", index + 1, "<field>")` and draw `"count": "=query.<name>.count"`
items. A row's field without a value (an event without a location) has no value either.

### Calendar (`"source": "calendar"`)

The events of all calendars (or `calendars`) from today on, sorted by day, all-day events before timed ones,
then by start. It reads the calendar permission; without it the query has no values.

| Parameter | Default | |
|---|---|---|
| `days` | `14` | Today and the days after it, 1 to 60. |
| `calendars` | all | Calendar names, 1 to 20, any case. |
| `titleStartsWith` | | Keeps events whose title starts with one of these texts as a whole word (see below). |
| `titleContains` | | Keeps events whose title contains one of these texts. |
| `titleExcludes` | | Leaves out events whose title contains one of these texts. |
| `allDay` | `include` | `exclude` leaves all-day events out, `only` keeps only them. |
| `limit` | `8` | Rows, 1 to 20. |
| `startsFrom` | `now` | `now`: events that have not ended, a running one included. `today`: every event of today, ended ones too. |

The title filters are lists of 1 to 20 texts of 1 to 40 characters (code points), each with more than white
space and accents (`" "` and a lone combining accent are rejected). An event passes when its title
starts with a `titleStartsWith` entry (if given), contains a `titleContains` entry (if given) and contains no
`titleExcludes` entry. Titles and entries are compared folded: lowercased, decomposed (Unicode NFD) without
combining marks, and with final `ς` read as `σ`, so `Früh` also matches "FRUH" and `cafe` matches "Café";
`ß` stays `ß`. `titleStartsWith` skips the title's leading white space and needs the entry to be followed by
the title's end or a character that is no letter or digit: `Früh` matches "Früh 6:00" and "Früh-Dienst" but
not "Frühstück". The phone and the Executor preview compare alike.

| Field | Kind | |
|---|---|---|
| `title` | text | |
| `start`, `end` | date | |
| `allDay` | number | 1 for an all-day event, else 0. |
| `days` | number | Days from today to the event's day: 0 today (also for a running event that began earlier), 1 tomorrow. |
| `location`, `calendar` | text | `location` only when the event has one. |
| `color` | text | The calendar's color, `#RRGGBB`. |
| `matched` | text | The `titleStartsWith` entry that matched, as written (the first in the list that matches), else the `titleContains` one: `Früh` for "Früh 6:00 - 13:30 Uhr". |

### Reminders (`"source": "reminders"`)

Open reminders of all lists (or `lists`), and on request recently completed ones. Open ones come first, by
due date, so overdue ones lead and undated ones follow the dated ones; at the same due date the higher
priority, then the title. Completed ones follow, the latest first. It reads the reminders permission;
without it the query has no values.

| Parameter | Default | |
|---|---|---|
| `lists` | all | List names, 1 to 20, any case. |
| `defaultList` | `include` | Revision 2.7: reminders of the default list, the one new reminders go to, whatever its name: `exclude` leaves them out, `only` keeps only them (no rows while there is no default list). |
| `dueWithinDays` | any | Keeps open reminders due by the end of the day this many days from today, 0 to 60 (0: today), overdue ones included. |
| `overdue` | `include` | Open reminders past their due date (a date without a time is past at the end of its day): `exclude` leaves them out, `only` keeps only them. |
| `undated` | `include`, with `dueWithinDays` `exclude` | Open reminders without a due date: `include`, `exclude` or `only`. |
| `completed` | `exclude` | `include` adds completed reminders after the open ones, `only` keeps only them. |
| `completedWithinDays` | `7` | With `completed`: reminders completed today and this many days before it, 0 to 60. |
| `minPriority` | | `low`, `medium` or `high`: keeps reminders with at least this priority. |
| `titleStartsWith`, `titleContains`, `titleExcludes` | | As for calendar queries. |
| `limit` | `8` | Rows, 1 to 20. |

A reminder completed by a tap in a widget keeps its row there for about 5 seconds, with `completed` 1 (see
[Links](#links)). The due filters (`dueWithinDays`, `overdue`, `undated`) apply to open reminders only. The values update when
a reminder becomes overdue and at midnight.

| Field | Kind | |
|---|---|---|
| `title`, `list` | text | |
| `due` | date | Only when the reminder has a due date; midnight for a date without a time. |
| `days` | number | Days from today to the due day: 0 today, 1 tomorrow, -1 yesterday. Only with a due date. |
| `overdue` | number | 1 for an open reminder past its due date, else 0. Only with a due date. |
| `color` | text | The list's color, `#RRGGBB`. |
| `priority` | number | 0 none, 1 low, 2 medium, 3 high. |
| `notes` | text | The first line of the notes, at most 100 characters; only when there are notes. |
| `completed` | number | 1 for a completed reminder, else 0. |
| `completedAt` | date | When it was completed; only for completed ones. |
| `matched` | text | The `titleStartsWith` or `titleContains` entry that matched, as for calendar queries. |
| `id` | text | Revision 2.7: the reminder's id, for `completeReminder` and `reminderURL()` (see [Links](#links)). |
| `location` | text | Revision 2.8: the place of the reminder's location alarm (arriving or leaving), else its own location; the first line, only when there is one. |

### Birthdays (`"source": "birthdays"`)

Your contacts' birthdays from today on, the soonest first, then by name. It reads the contacts permission;
without it the query has no values. The values update at midnight.

| Parameter | Default | |
|---|---|---|
| `days` | `30` | Today and the days after it, 1 to 366. |
| `limit` | `8` | Rows, 1 to 20. |

| Field | Kind | |
|---|---|---|
| `name` | text | |
| `date` | date | The day of the birthday, midnight. |
| `days` | number | Days from today: 0 today, 1 tomorrow. |
| `age` | number | The age on that day; only when the contact's birth year is known. |

### Health, workouts and sleep (`"source": "health"`, `"workouts"`, `"sleep"`)

These read the Health permission; until Health access was asked for they have no values. The app reads them
when it opens, when Health data changes (HealthKit's background delivery, at most hourly) and when a
widget reloads while the phone is unlocked, and caches the values: a widget shows the cached values while the
phone is locked, when HealthKit cannot be read. Values are in the fixed units of the `health.*` keys (meters,
kcal, seconds, the type's unit in [Health data by type](#health-data-by-type)); `unit` formats `duration`,
`distance`, `activeEnergy` and the sleep durations in their display, a health query's `value` shows as a
plain number.

`"source": "health"`: one Health type's value over the last days or per day or week.

| Parameter | Default | |
|---|---|---|
| `type` | required | A quantity or category type id from [Health data by type](#health-data-by-type), such as `stepCount`, `heartRate`, `bodyMass` or `mindfulSession`. |
| `aggregate` | by kind | Cumulative types: `sum` (default) or `avg`, the sum per day. Discrete types: `avg` (default), `min`, `max` or `latest`. Categories: `count` (default) or `duration`, the time the entries cover, in seconds. |
| `days` | `1` | 1 to 90: one row for today and the days before it. Not with `bucket`. |
| `bucket` | | `day` or `week` (calendar weeks, starting on the device's first weekday): one row per bucket, oldest first, the last one today's or this week's so far. |
| `buckets` | `7` | Rows of a bucketed query, 1 to 31. |

| Field | Kind | |
|---|---|---|
| `date` | date | The start of the day, week or window. |
| `value` | number | The aggregate. Sums, counts and durations are 0 without data; a discrete type's average, minimum, maximum and latest value have no value then. |

`query.<name>.value` is the whole window's value: the sum of all buckets, the per-day average over all days,
the lowest, highest or latest of them.

`"source": "workouts"`: the workouts that started in the last days, newest first.

| Parameter | Default | |
|---|---|---|
| `days` | `7` | Today and the days before it, 1 to 90. |
| `activity` | all | One activity, any case, named as `health.workout.lastType` gives it: `Running`, `Cycling`, `Yoga`, `Swimming`, … |
| `limit` | `5` | Rows, 1 to 20. |

| Field | Kind | |
|---|---|---|
| `type` | text | The activity, such as `Running`. |
| `start`, `end` | date | |
| `duration` | number | Seconds. |
| `activeEnergy` | number | kcal. |
| `distance` | number | Meters; only when the workout recorded a distance. |

`"source": "sleep"`: `nights` (1 to 14, default 7) rows, one per night, oldest first; the last is the night
that ended today. A night is the longest sleep that ended on that day, its phases merged as for the
`health.sleep.*` keys.

| Field | Kind | |
|---|---|---|
| `date` | date | The start of the wake-up day. |
| `asleep`, `inBed`, `deep`, `rem`, `core`, `awake` | number | Seconds; 0 for a night without sleep. |
| `bedtime`, `wakeTime` | date | Only for a night with sleep. |

### Executor (`"source": "executor"`)

The result of an Executor tool, such as a server tool of the app's own Executor app or a tool of a connected
service. The app fetches it when it opens, while it is open and in the background as iOS allows, at most
every `refreshMinutes`, and keeps it in the App Group: widgets show the last result offline and never fetch
themselves. A tap that refreshes a Home Screen widget has the app fetch all executor queries of the widget's app at once,
in the background; a tool gets about 8 seconds, and the fetch can take longer when Orbit has to renew its sign-in. Queries with the same `path`, `input`, `rows` and `fields` share one fetch. The tool must run
without approval: when Executor asks for approval or input, Orbit cancels the request, the query has no rows
and `error` says why. Any other failure (offline, a failed tool) keeps the last rows and sets `error`.

| Parameter | Default | |
|---|---|---|
| `path` | required | The tool, `tools.<app>.<tool>` or `tools["<app>"].<tool>`; not `tools.executor.*`. |
| `input` | `{}` | The tool's input exactly as `search` shows its type, the same on every fetch, at most 4096 bytes as JSON. Tools of MCP-backed apps take `{ "accountId": "acc_…", "input": { … } }`. |
| `refreshMinutes` | `30` | Minutes between fetches, 15 to 1440. |
| `rows` | | A dot path to the list in the result whose entries are the rows, such as `messages` or `data.items`. |
| `fields` | | Field names to dot paths in a row, such as `{ "sender": "from.name" }`, 1 to 20. |
| `limit` | `10` | Rows, 1 to 20. |

A tool of an MCP-backed app returns `{ "content": [{ "type": "text", "text": "…" }], "structuredContent"?: … }`;
Orbit reads its `structuredContent`, else the JSON in its text, else the text, and `rows` and `fields` paths
start there. GitHub's `list_branches` gives `[{ "name": …, "sha": …, "protected": … }]` in its text: no `rows`,
fields `name`, `sha` and `protected`. An `isError` result is a failed fetch.

Without `rows`, a list result is the rows; any other result is one row, whose fields also read as
`query.<name>.<field>`. Without `fields`, a row's fields are its own top-level numbers, texts and flags whose
names fit `^[a-z][A-Za-z0-9]{0,31}$`, at most 20; an entry that is a plain value is the field `value`. Dot
paths are 1 to 8 names or list indexes (`items.0.title`), joined by dots.

Values have the kind of the JSON value: numbers, flags as 1 or 0, texts of the form
`YYYY-MM-DDTHH:MM:SS`, an optional fraction, then `Z` or `±HH:MM` (`2026-12-18T09:30:00Z`,
`2026-12-18T10:30:00.5+01:00`) as dates (docs/fixtures/executor-dates.json), other texts as texts cut to 200 characters. Objects,
lists and null have no value. A result keeps at most 20 rows and about 16 KB; rows past that are left out,
`total` still counts the whole list. The validators know the field names when `fields` is given and accept
any field name otherwise; a field's kind is only known once the result is read.

| Key | Kind | |
|---|---|---|
| `query.<name>.updated` | date | When the shown result was fetched; none before the first or after an approval request. |
| `query.<name>.error` | text | Why the last fetch failed; none after a successful one. |
| `query.<name>.<field>` | value's kind | A field of a one-row result (no `rows`, not a list); not `count`, `total`, `updated` or `error`. |

When no tool returns what the widget needs, write a server tool in the widget's own Executor app (`index.ts`,
the `app-authoring` skill of the `executor` app) that returns only what the widget shows, and point the
query at it. A mail widget whose Executor app `orbit-mail` has a tool `important` returning
`{ "messages": [{ "subject": …, "from": { "name": … }, "date": "2026-12-18T08:15:00Z" }] }`:

```ts
const important = query({ description: "Important unread mails, newest first, for the widget.", input: object({}) },
  async (ctx) => ({ messages: await readImportantUnread(ctx) }));
export default defineApp({}, { tools: router({ important }, { title: "Orbit · Mail" }) });
```

```json
"queries": {
  "mails": {
    "source": "executor", "path": "tools.orbit-mail.important", "rows": "messages", "limit": 4,
    "fields": { "subject": "subject", "sender": "from.name", "received": "date" }
  }
}
```

The widget repeats `query.mails.count` rows of `item('mails', index + 1, 'sender')` and `…'subject')`, shows
`{query.mails.updated:time}` and, `when` `has('query.mails.error')`, the error.

## Data keys

<!-- data-keys:begin -->
<!-- Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit. -->
Values are stored in a fixed unit; `{key:unit}` shows a number in its key's display in the
device's region, `{key:duration}` shows seconds as hours and minutes.

| Display | |
|---|---|
| `count` | Whole number: 6,843 |
| `decimal` | One fraction digit: 23.4 |
| `percent` | A fraction as percent: 0.97 → 97% |
| `duration` | Seconds as hours and minutes: 7 hr, 32 min |
| `distance` | Meters as km, or mi where the region uses miles: 4.2 km |
| `height` | Meters as m, or feet and inches: 1.80 m |
| `length` | Meters as cm or m, or inches: 74 cm |
| `weight` | Kilograms as kg, or lb in the US: 72.5 kg |
| `energy` | Kilocalories: 420 kcal |
| `temperature` | Degrees Celsius as °C, or °F in the US: 36.6 °C |
| `speed` | Meters per second as km/h, or mph where the region uses miles: 5.2 km/h |
| `water` | Milliliters as ml or l, or fl oz in the US: 1.5 l |
| `swimDistance` | Meters as m, or yd in the US: 1,500 m |
| `depth` | Meters as m, or ft in the US: 12.5 m |
| `symbol` | The number with the unit symbol given for the key: 62 /min |

### Date and time (German: Datum und Uhrzeit)

| Key | Kind | Display | |
|---|---|---|---|
| `date.now` | date | – | The time the view is drawn (the widget entry's date). |

### Steps (German: Schritte)

Today's steps from HealthKit and, while the app is open, the motion coprocessor.

| Key | Kind | Display | |
|---|---|---|---|
| `health.steps.today` | number | count | Steps since midnight (HealthKit, CoreMotion while the app is open). Reads 0 after midnight until new data arrives. |
| `health.steps.goal` | number | count | Daily step goal (10 000). |
| `health.steps.progress` | number | percent | `today / goal`, for `percent`. Reads 0 after midnight until new data arrives. |
| `health.steps.updated` | date | – | When the step count was last updated. |

### Sleep (German: Schlaf)

Last night: the latest sleep session that ended in the last 24 hours with at least 3 hours asleep, else the longest one that ended in that time. Samples from all sources are merged first: where they overlap, awake wins over a sleep stage (when any source saw the owner awake, that time counts as awake), a stage over unspecified sleep, unspecified sleep over in bed, so no time counts twice. Samples less than an hour apart belong to one session. The values read as missing 24 hours after the session ended.

| Key | Kind | Display | |
|---|---|---|---|
| `health.sleep.asleep` | number | duration | Time asleep last night (all stages). |
| `health.sleep.inBed` | number | duration | Time any sample of last night's session covers: in bed, asleep or awake. |
| `health.sleep.bedtime` | date | – | When last night's session started. |
| `health.sleep.wakeTime` | date | – | When last night's session ended. |
| `health.sleep.core` | number | duration | Core sleep last night. |
| `health.sleep.deep` | number | duration | Deep sleep last night. |
| `health.sleep.rem` | number | duration | REM sleep last night. |
| `health.sleep.awake` | number | duration | Time awake during last night's session. |
| `health.sleep.asleepAvg7d` | number | duration | Average time asleep per night over the last 7 days (the main session of each day that has one). |

### Workouts (German: Trainings)

| Key | Kind | Display | |
|---|---|---|---|
| `health.workout.last.type` | text | – | Activity of the latest workout, e.g. `Running`. |
| `health.workout.last.start` | date | – | When the latest workout started. |
| `health.workout.last.end` | date | – | When the latest workout ended. |
| `health.workout.last.duration` | number | duration | Duration of the latest workout. |
| `health.workout.last.activeEnergy` | number | energy | Active energy of the latest workout. |
| `health.workout.last.distance` | number | distance | Distance of the latest workout; missing for workouts without one. |
| `health.workout.today.count` | number | count | Workouts since midnight. |
| `health.workout.today.duration` | number | duration | Workout time since midnight. |
| `health.workout.week.count` | number | count | Workouts this calendar week (the region's first weekday). |
| `health.workout.week.duration` | number | duration | Workout time this calendar week. |
| `health.workout.week.activeEnergy` | number | energy | Active energy of this calendar week's workouts. |

### Activity rings (German: Aktivitätsringe)

Today's Activity rings, as the Fitness app shows them. The Move ring counts active calories or, in the Move time mode (`health.characteristic.activityMoveMode`), minutes.

| Key | Kind | Display | |
|---|---|---|---|
| `health.activity.move` | number | energy | Move ring in calories: active energy today; missing when the owner uses Move time instead. |
| `health.activity.moveGoal` | number | energy | Move goal in calories; missing when the owner uses Move time instead. |
| `health.activity.moveTime` | number | duration | Move ring in minutes (the Move time mode): move time today; missing in the calorie mode. |
| `health.activity.moveTimeGoal` | number | duration | Move time goal; missing in the calorie mode. |
| `health.activity.moveProgress` | number | percent | Move ring progress in whichever mode the owner uses (1 = closed), for `percent` or a ring with goal 1. |
| `health.activity.exercise` | number | duration | Exercise ring: exercise time today. |
| `health.activity.exerciseGoal` | number | duration | Exercise goal. |
| `health.activity.stand` | number | count | Stand ring: stand hours today. |
| `health.activity.standGoal` | number | count | Stand goal in hours. |

### Profile (German: Profil)

What the owner entered in the Health profile.

| Key | Kind | Display | |
|---|---|---|---|
| `health.characteristic.dateOfBirth` | date | – | Date of birth. |
| `health.characteristic.age` | number | count | Age in years. |
| `health.characteristic.biologicalSex` | text | – | `female`, `male` or `other`. |
| `health.characteristic.bloodType` | text | – | Blood type, e.g. `A+`. |
| `health.characteristic.fitzpatrickSkinType` | text | – | Skin type `I` to `VI`. |
| `health.characteristic.wheelchairUse` | text | – | `yes` or `no`. |
| `health.characteristic.activityMoveMode` | text | – | `Active energy` or `Move time`. |

### Emotions and mood (German: Gefühle und Stimmung)

State of mind entries from the Health app's mood log (momentary emotions and daily moods). Valence runs from -1 (very unpleasant) to 1 (very pleasant).

| Key | Kind | Display | |
|---|---|---|---|
| `health.stateOfMind.latest.valence` | number | decimal | Valence of the latest entry, -1 to 1. |
| `health.stateOfMind.latest.feeling` | text | – | The latest entry's valence in words: `very unpleasant` to `very pleasant`. |
| `health.stateOfMind.latest.kind` | text | – | `Emotion` (a momentary emotion) or `Daily mood` (a daily mood). |
| `health.stateOfMind.latest.labels` | text | – | The latest entry's labels, e.g. `Calm, Grateful`; missing without labels. |
| `health.stateOfMind.latest.associations` | text | – | What the latest entry relates to, e.g. `Work, Family`; missing without any. |
| `health.stateOfMind.latest.date` | date | – | When the latest entry was logged. |
| `health.stateOfMind.count7d` | number | count | Entries in the 7 days before today. |
| `health.stateOfMind.valenceAvg7d` | number | decimal | Average valence of the entries in the 7 days before today. |

### Mental health questionnaires (German: Fragebögen zur psychischen Gesundheit)

The latest anxiety (GAD-7) and depression (PHQ-9) questionnaires from the Health app.

| Key | Kind | Display | |
|---|---|---|---|
| `health.gad7.score` | number | count | Score of the latest GAD-7 questionnaire, 0 to 21. |
| `health.gad7.risk` | text | – | Its anxiety risk: `minimal`, `mild`, `moderate` or `severe`. |
| `health.gad7.date` | date | – | When it was filled in. |
| `health.phq9.score` | number | count | Score of the latest PHQ-9 questionnaire, 0 to 27. |
| `health.phq9.risk` | text | – | Its depression risk: `minimal`, `mild`, `moderate`, `moderately severe` or `severe`. |
| `health.phq9.date` | date | – | When it was filled in. |

### ECG (German: EKG)

Electrocardiograms recorded with the ECG app on Apple Watch.

| Key | Kind | Display | |
|---|---|---|---|
| `health.ecg.latest.classification` | text | – | Result of the latest ECG, e.g. `Sinus rhythm`, `Atrial fibrillation` or `Inconclusive: high heart rate`. |
| `health.ecg.latest.averageHeartRate` | number | symbol | Average heart rate during the latest ECG. |
| `health.ecg.latest.symptoms` | text | – | `symptoms` or `no symptoms`, as entered after the latest ECG; missing when nothing was entered. |
| `health.ecg.latest.date` | date | – | When the latest ECG was recorded. |
| `health.ecg.count7d` | number | count | ECGs in the 7 days before today. |

### Hearing tests and heartbeat series (German: Hörtests und Herzschlagreihen)

Audiograms and beat-to-beat heartbeat series have no single value to show; these keys say when the latest was recorded.

| Key | Kind | Display | |
|---|---|---|---|
| `health.audiogram.latestDate` | date | – | When the latest hearing test (audiogram) was taken. |
| `health.heartbeatSeries.latestDate` | date | – | When the latest heartbeat series was recorded (Apple Watch records them with HRV and irregular-rhythm checks). |

### Medications (German: Medikamente)

Medications from the Health app and their logged doses. iOS shares them only after the separate step “Allow Medications & Vision”, where the owner picks each medication; until then and for unshared medications these keys are missing. HealthKit does not share schedules, so there is no next-dose key.

| Key | Kind | Display | |
|---|---|---|---|
| `health.medications.active.count` | number | count | Shared medications that are not archived. |
| `health.medications.active.names` | text | – | Their names (the nickname when set), e.g. `Ibuprofen, Vitamin D`. |
| `health.medications.today.scheduled` | number | count | Scheduled doses whose scheduled time is today, logged or not; doses taken as needed count by when they were logged. |
| `health.medications.today.taken` | number | count | Doses scheduled for today that were marked as taken, plus doses taken as needed today (by when they were logged). |
| `health.medications.today.skipped` | number | count | Doses scheduled for today that were marked as skipped. |
| `health.medications.today.missed` | number | count | Scheduled doses of today whose reminder got no answer; doses not logged yet do not count. |
| `health.medications.lastTaken.name` | text | – | The medication of the latest dose marked as taken. |
| `health.medications.lastTaken.date` | date | – | When that dose was taken. |

### Vision prescriptions (German: Sehhilfen)

Glasses and contact lens prescriptions from the Health app. iOS shares them only after the step “Allow Medications & Vision”, where the owner picks each prescription.

| Key | Kind | Display | |
|---|---|---|---|
| `health.visionPrescription.latest.type` | text | – | `Glasses` or `Contact lenses`. |
| `health.visionPrescription.latest.issued` | date | – | When the latest prescription was issued. |
| `health.visionPrescription.latest.expires` | date | – | When it expires; missing without an expiry date. |

### Calendar

Read with EventKit once calendar access is allowed; widgets read the calendar themselves. Keys a source leaves out (fewer than three events) read as missing.

| Key | Kind | Display | |
|---|---|---|---|
| `calendar.next.title` | text | – | The next timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next.start` | date | – | Its start. |
| `calendar.next.end` | date | – | Its end. |
| `calendar.next.location` | text | – | Its location, if set. |
| `calendar.next.calendar` | text | – | The name of its calendar. |
| `calendar.next.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.next2.title` | text | – | The second timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next2.start` | date | – | Its start. |
| `calendar.next2.end` | date | – | Its end. |
| `calendar.next2.location` | text | – | Its location, if set. |
| `calendar.next2.calendar` | text | – | The name of its calendar. |
| `calendar.next2.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.next3.title` | text | – | The third timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next3.start` | date | – | Its start. |
| `calendar.next3.end` | date | – | Its end. |
| `calendar.next3.location` | text | – | Its location, if set. |
| `calendar.next3.calendar` | text | – | The name of its calendar. |
| `calendar.next3.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.today.count` | number | count | Events today, all-day events included. |
| `calendar.today.remaining` | number | count | Events today that have not ended. |
| `calendar.tomorrow.count` | number | count | Events tomorrow. |
| `calendar.freeUntil` | date | – | While no timed event is running: the start of the next one (today or tomorrow). |
| `calendar.busyUntil` | date | – | While a timed event is running: its end, extended by events that follow without a gap. |

### Upcoming events (German: Termine)

The events of all calendars in the next 14 days (today included) that have not ended, sorted by start, a day's all-day events before its timed ones. Events that count as shifts (see Shifts) are left out. Read with EventKit once calendar access is allowed; widgets read the calendar themselves. Slots past the last event read as missing.

| Key | Kind | Display | |
|---|---|---|---|
| `calendar.upcoming1.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming1.start` | date | – | Its start. |
| `calendar.upcoming1.end` | date | – | Its end. |
| `calendar.upcoming1.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming1.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming1.location` | text | – | Its location, if set. |
| `calendar.upcoming1.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming1.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming2.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming2.start` | date | – | Its start. |
| `calendar.upcoming2.end` | date | – | Its end. |
| `calendar.upcoming2.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming2.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming2.location` | text | – | Its location, if set. |
| `calendar.upcoming2.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming2.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming3.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming3.start` | date | – | Its start. |
| `calendar.upcoming3.end` | date | – | Its end. |
| `calendar.upcoming3.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming3.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming3.location` | text | – | Its location, if set. |
| `calendar.upcoming3.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming3.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming4.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming4.start` | date | – | Its start. |
| `calendar.upcoming4.end` | date | – | Its end. |
| `calendar.upcoming4.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming4.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming4.location` | text | – | Its location, if set. |
| `calendar.upcoming4.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming4.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming5.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming5.start` | date | – | Its start. |
| `calendar.upcoming5.end` | date | – | Its end. |
| `calendar.upcoming5.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming5.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming5.location` | text | – | Its location, if set. |
| `calendar.upcoming5.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming5.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming6.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming6.start` | date | – | Its start. |
| `calendar.upcoming6.end` | date | – | Its end. |
| `calendar.upcoming6.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming6.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming6.location` | text | – | Its location, if set. |
| `calendar.upcoming6.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming6.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming7.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming7.start` | date | – | Its start. |
| `calendar.upcoming7.end` | date | – | Its end. |
| `calendar.upcoming7.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming7.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming7.location` | text | – | Its location, if set. |
| `calendar.upcoming7.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming7.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming8.title` | text | – | Upcoming event n (1 is the soonest) that has not ended, a running one included: its title. |
| `calendar.upcoming8.start` | date | – | Its start. |
| `calendar.upcoming8.end` | date | – | Its end. |
| `calendar.upcoming8.allDay` | number | count | 1 for an all-day event, else 0. |
| `calendar.upcoming8.days` | number | count | Calendar days from today to its start day; 0 is today or a running event. |
| `calendar.upcoming8.location` | text | – | Its location, if set. |
| `calendar.upcoming8.calendar` | text | – | The name of its calendar. |
| `calendar.upcoming8.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.upcoming.count` | number | count | Upcoming events in the next 14 days that have not ended, shifts left out. |

### Shifts (German: Schichten)

Work shifts among the events of all calendars in the next 14 days, read with EventKit once calendar access is allowed; widgets read the calendar themselves. A shift is an event whose title starts with the word `Früh`, `Spät`, `Nacht` or `Bereitschaft` (any case; `Frühstück` is none) or with a code of 2–4 capital letters and digits, at least one of each, followed by a time (`S3P 17:00 - 0:30 Uhr`). All-day events count too.

| Key | Kind | Display | |
|---|---|---|---|
| `shift.next.kind` | text | – | The next shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next.title` | text | – | Its full title. |
| `shift.next.start` | date | – | Its start, from the event, not the title. |
| `shift.next.end` | date | – | Its end. |
| `shift.next.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next.calendar` | text | – | The name of its calendar. |
| `shift.next2.kind` | text | – | The second shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next2.title` | text | – | Its full title. |
| `shift.next2.start` | date | – | Its start, from the event, not the title. |
| `shift.next2.end` | date | – | Its end. |
| `shift.next2.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next2.calendar` | text | – | The name of its calendar. |
| `shift.next3.kind` | text | – | The third shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next3.title` | text | – | Its full title. |
| `shift.next3.start` | date | – | Its start, from the event, not the title. |
| `shift.next3.end` | date | – | Its end. |
| `shift.next3.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next3.calendar` | text | – | The name of its calendar. |
| `shift.day1.kind` | text | – | The kind of the first shift starting today; missing without one. |
| `shift.day2.kind` | text | – | The kind of the first shift starting tomorrow; missing without one. |
| `shift.day3.kind` | text | – | The kind of the first shift starting today + 2 days; missing without one. |
| `shift.day4.kind` | text | – | The kind of the first shift starting today + 3 days; missing without one. |
| `shift.day5.kind` | text | – | The kind of the first shift starting today + 4 days; missing without one. |
| `shift.day6.kind` | text | – | The kind of the first shift starting today + 5 days; missing without one. |
| `shift.day7.kind` | text | – | The kind of the first shift starting today + 6 days; missing without one. |
| `shift.count7d` | number | count | Shifts starting in the next 7 days, today included. |

### Reminders

Open reminders from all lists, read with EventKit; widgets read them themselves.

| Key | Kind | Display | |
|---|---|---|---|
| `reminders.open.count` | number | count | Open reminders. |
| `reminders.today.count` | number | count | Open reminders due today or earlier, like the Today list. |
| `reminders.overdue.count` | number | count | Open reminders past their due time; one with a date but no time is overdue after its day. |
| `reminders.next.title` | text | – | The next open reminder by due date (overdue ones first): its title. |
| `reminders.next.due` | date | – | Its due date. |
| `reminders.next.list` | text | – | Its list. |
| `reminders.next2.title` | text | – | The second open reminder by due date (overdue ones first): its title. |
| `reminders.next2.due` | date | – | Its due date. |
| `reminders.next2.list` | text | – | Its list. |
| `reminders.next3.title` | text | – | The third open reminder by due date (overdue ones first): its title. |
| `reminders.next3.due` | date | – | Its due date. |
| `reminders.next3.list` | text | – | Its list. |

### Birthdays

Birthdays from Contacts, read by the app and cached for widgets.

| Key | Kind | Display | |
|---|---|---|---|
| `contacts.birthdays.count` | number | count | Contacts' birthdays in the next 30 days, today included. |
| `contacts.birthdays.next.name` | text | – | The next birthday within 30 days: the contact's name. |
| `contacts.birthdays.next.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next.age` | number | count | The age reached, when the birth year is known. |
| `contacts.birthdays.next2.name` | text | – | The second birthday within 30 days: the contact's name. |
| `contacts.birthdays.next2.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next2.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next2.age` | number | count | The age reached, when the birth year is known. |
| `contacts.birthdays.next3.name` | text | – | The third birthday within 30 days: the contact's name. |
| `contacts.birthdays.next3.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next3.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next3.age` | number | count | The age reached, when the birth year is known. |

### Location

The device location while the app is open (when-in-use access), reverse-geocoded.

| Key | Kind | Display | |
|---|---|---|---|
| `location.place` | text | – | The town or city of the last known location. |
| `location.name` | text | – | A short address or place name there. |
| `location.latitude` | number | decimal | Its latitude in degrees. |
| `location.longitude` | number | decimal | Its longitude in degrees. |
| `location.updated` | date | – | When the location was determined. |

### Weather

A 2-day Open-Meteo forecast for the last known location (rounded to about 1 km), fetched at most every 30 minutes by the app or a widget. Daily values follow the forecast location’s local day. Temperatures round to whole degrees with ties toward positive infinity (`6.5` → `7`, `-6.5` → `-6`). `unit` converts to °F in the US before rounding. Use `decimal` for tenths of a degree Celsius. `weather.hour1` starts with the current hour. Orbit inserts upcoming sunrise and sunset within the available hours in time order and keeps the first six columns (`weather.hour1` … `weather.hour6`). Conditions are in German for German locales and English otherwise. Orbit icons are `weather.clear-day`, `weather.clear-night`, `weather.partly-day`, `weather.partly-night`, `weather.cloud`, `weather.fog`, `weather.drizzle`, `weather.rain`, `weather.snow`, `weather.storm`, `weather.sunrise` and `weather.sunset`.

| Key | Kind | Display | |
|---|---|---|---|
| `weather.temperature` | number | temperature | Temperature this hour. |
| `weather.condition` | text | – | The current condition, e.g. `Mostly sunny` or `Meist sonnig`. |
| `weather.symbol` | text (SF Symbol) | – | An SF Symbol name for the condition (night variants at night). |
| `weather.icon` | text (icon) | – | The current Orbit icon name. |
| `weather.code` | number | count | The WMO weather code. |
| `weather.high` | number | temperature | Today's high. |
| `weather.low` | number | temperature | Today's low. |
| `weather.precipitation` | number | percent | Today's highest chance of precipitation. |
| `weather.sunrise` | date | – | Today's sunrise. |
| `weather.sunset` | date | – | Today's sunset. |
| `weather.hour1.time` | text | – | Current hour without leading zeros: `6 Uhr` in German, `6` in other 24-hour locales, `4 PM` in 12-hour ones. |
| `weather.hour1.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour1.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour1.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour1.condition` | text | – | Its localized condition or sun event. |
| `weather.hour1.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour2.time` | text | – | Column 2 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour2.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour2.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour2.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour2.condition` | text | – | Its localized condition or sun event. |
| `weather.hour2.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour3.time` | text | – | Column 3 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour3.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour3.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour3.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour3.condition` | text | – | Its localized condition or sun event. |
| `weather.hour3.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour4.time` | text | – | Column 4 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour4.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour4.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour4.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour4.condition` | text | – | Its localized condition or sun event. |
| `weather.hour4.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour5.time` | text | – | Column 5 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour5.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour5.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour5.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour5.condition` | text | – | Its localized condition or sun event. |
| `weather.hour5.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour6.time` | text | – | Column 6 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour6.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour6.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour6.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour6.condition` | text | – | Its localized condition or sun event. |
| `weather.hour6.precipitation` | number | percent | Its chance of precipitation. |
| `weather.updated` | date | – | When the forecast was fetched. |

### Motion

Core Motion's activity detection while the app is open.

| Key | Kind | Display | |
|---|---|---|---|
| `motion.activity` | text | – | The current activity: `Still`, `Walking`, `Running`, `Cycling`, `Driving` or `Unknown`. Missing 30 minutes after the app last saw it. |
| `motion.activity.symbol` | text (SF Symbol) | – | An SF Symbol name for it. |
| `motion.updated` | date | – | When the activity was detected. |

### Battery

The device battery; widgets read it themselves.

| Key | Kind | Display | |
|---|---|---|---|
| `device.battery.level` | number | percent | Battery charge. |
| `device.battery.state` | text | – | `Charging`, `Full`, `On battery` or `Unknown`. |
| `device.battery.charging` | number | count | 1 while plugged in, else 0. |

### Health data by type

Every readable HealthKit quantity and category type is a key `health.<type>.<aggregation>`, for
example `health.restingHeartRate.latest` or `health.dietaryWater.today`. Which aggregations a
type has depends on how HealthKit adds up its samples. Days, weeks and midnight follow the
device's calendar and time zone.

Quantities that add up (`cumulative`, such as steps or energy):

| Aggregation | Kind | |
|---|---|---|
| `today` | number | Sum since midnight; 0 after midnight until new data arrives. |
| `yesterday` | number | Sum of yesterday. |
| `sum7d` | number | Sum of the 7 days before today. |
| `avg7d` | number | Daily average of the 7 days before today. |

Quantities that are measured (`discrete`, such as heart rate or weight):

| Aggregation | Kind | |
|---|---|---|
| `latest` | number | The latest sample. |
| `latestDate` | date | When the latest sample was taken. |
| `todayAvg` | number | Average since midnight. |
| `todayMin` | number | Lowest since midnight. |
| `todayMax` | number | Highest since midnight. |
| `avg7d` | number | Average of the 7 days before today. |
| `min7d` | number | Lowest of the 7 days before today. |
| `max7d` | number | Highest of the 7 days before today. |

Category types (entries such as mindful sessions, symptoms or notifications):

| Aggregation | Kind | |
|---|---|---|
| `countToday` | number (count) | Entries since midnight; 0 after midnight until new data arrives. |
| `count7d` | number (count) | Entries in the 7 days before today. |
| `durationToday` | number (duration) | Time the entries since midnight cover, overlaps counted once. |
| `duration7d` | number (duration) | Time the entries of the 7 days before today cover. |
| `latestDate` | date | When the latest entry started. |

Category types with value texts (listed below) also have:

| Aggregation | Kind | |
|---|---|---|
| `latestValue` | text | The latest entry's value in words, e.g. `mild` or `Perimenopause`; only types with value texts below have it. |

**Activity**

| Type | | Aggregation | Display |
|---|---|---|---|
| `stepCount` | Steps (German: Schritte) | cumulative | count |
| `distanceWalkingRunning` | Walking and running distance (German: Gehen und Laufen (Strecke)) | cumulative | distance |
| `distanceCycling` | Cycling distance (German: Radfahren (Strecke)) | cumulative | distance |
| `distanceWheelchair` | Wheelchair distance (German: Rollstuhl (Strecke)) | cumulative | distance |
| `distanceSwimming` | Swimming distance (German: Schwimmen (Strecke)) | cumulative | swimDistance |
| `distanceDownhillSnowSports` | Downhill snow sports distance (German: Wintersport (Strecke)) | cumulative | distance |
| `distanceRowing` | Rowing distance (German: Rudern (Strecke)) | cumulative | distance |
| `distancePaddleSports` | Paddle sports distance (German: Paddeln (Strecke)) | cumulative | distance |
| `distanceCrossCountrySkiing` | Cross-country skiing distance (German: Skilanglauf (Strecke)) | cumulative | distance |
| `distanceSkatingSports` | Skating distance (German: Eislaufen (Strecke)) | cumulative | distance |
| `flightsClimbed` | Flights climbed (German: Etagen) | cumulative | count |
| `nikeFuel` | NikeFuel | cumulative | count |
| `pushCount` | Wheelchair pushes (German: Rollstuhlschübe) | cumulative | count |
| `swimmingStrokeCount` | Swimming strokes (German: Schwimmzüge) | cumulative | count |
| `activeEnergyBurned` | Active energy (German: Aktivenergie) | cumulative | energy |
| `basalEnergyBurned` | Resting energy (German: Ruheenergie) | cumulative | energy |
| `appleExerciseTime` | Exercise minutes (German: Trainingszeit) | cumulative | duration |
| `appleMoveTime` | Move minutes (German: Bewegungszeit) | cumulative | duration |
| `appleStandTime` | Stand minutes (German: Stehzeit) | cumulative | duration |
| `timeInDaylight` | Time in daylight (German: Zeit im Tageslicht) | cumulative | duration |
| `vo2Max` | Cardio fitness (VO₂ max) (German: Cardiofitness (VO₂max)) | discrete | symbol (ml/(kg·min)) |
| `walkingSpeed` | Walking speed (German: Gehgeschwindigkeit) | discrete | speed |
| `walkingStepLength` | Walking step length (German: Schrittlänge) | discrete | length |
| `walkingAsymmetryPercentage` | Walking asymmetry (German: Gangasymmetrie) | discrete | percent |
| `walkingDoubleSupportPercentage` | Double support time (German: Doppelstandphase) | discrete | percent |
| `appleWalkingSteadiness` | Walking steadiness (German: Gehsicherheit) | discrete | percent |
| `sixMinuteWalkTestDistance` | Six-minute walk (German: Sechs-Minuten-Gehtest) | discrete | distance |
| `stairAscentSpeed` | Stair speed: up (German: Treppensteigen (aufwärts)) | discrete | speed |
| `stairDescentSpeed` | Stair speed: down (German: Treppensteigen (abwärts)) | discrete | speed |
| `runningSpeed` | Running speed (German: Laufgeschwindigkeit) | discrete | speed |
| `runningStrideLength` | Running stride length (German: Schrittlänge beim Laufen) | discrete | length |
| `runningPower` | Running power (German: Laufleistung) | discrete | symbol (W) |
| `runningGroundContactTime` | Ground contact time (German: Bodenkontaktzeit) | discrete | symbol (ms) |
| `runningVerticalOscillation` | Vertical oscillation (German: Vertikale Bewegung beim Laufen) | discrete | length |
| `cyclingSpeed` | Cycling speed (German: Radgeschwindigkeit) | discrete | speed |
| `cyclingPower` | Cycling power (German: Radleistung) | discrete | symbol (W) |
| `cyclingFunctionalThresholdPower` | Functional threshold power (German: Funktionelle Schwellenleistung) | discrete | symbol (W) |
| `cyclingCadence` | Cycling cadence (German: Trittfrequenz) | discrete | symbol (/min) |
| `crossCountrySkiingSpeed` | Cross-country skiing speed (German: Skilanglauf (Tempo)) | discrete | speed |
| `paddleSportsSpeed` | Paddle sports speed (German: Paddeln (Tempo)) | discrete | speed |
| `rowingSpeed` | Rowing speed (German: Rudern (Tempo)) | discrete | speed |
| `physicalEffort` | Physical effort (German: Körperliche Anstrengung) | discrete | symbol (kcal/(kg·h)) |
| `workoutEffortScore` | Workout effort (German: Trainingsanstrengung) | discrete | decimal |
| `estimatedWorkoutEffortScore` | Estimated workout effort (German: Geschätzte Trainingsanstrengung) | discrete | decimal |
| `underwaterDepth` | Underwater depth (German: Tauchtiefe) | discrete | depth |
| `waterTemperature` | Water temperature (German: Wassertemperatur) | discrete | temperature |

**Body measurements**

| Type | | Aggregation | Display |
|---|---|---|---|
| `height` | Height (German: Größe) | discrete | height |
| `bodyMass` | Weight (German: Gewicht) | discrete | weight |
| `bodyMassIndex` | Body mass index (German: Body-Mass-Index) | discrete | decimal |
| `leanBodyMass` | Lean body mass (German: Fettfreie Körpermasse) | discrete | weight |
| `bodyFatPercentage` | Body fat percentage (German: Körperfettanteil) | discrete | percent |
| `waistCircumference` | Waist circumference (German: Taillenumfang) | discrete | length |
| `bodyTemperature` | Body temperature (German: Körpertemperatur) | discrete | temperature |
| `basalBodyTemperature` | Basal body temperature (German: Basaltemperatur) | discrete | temperature |
| `appleSleepingWristTemperature` | Sleeping wrist temperature (German: Handgelenktemperatur im Schlaf) | discrete | temperature |

**Heart and vitals**

| Type | | Aggregation | Display |
|---|---|---|---|
| `heartRate` | Heart rate (German: Herzfrequenz) | discrete | symbol (/min) |
| `restingHeartRate` | Resting heart rate (German: Ruhepuls) | discrete | symbol (/min) |
| `walkingHeartRateAverage` | Walking heart rate average (German: Gehpuls) | discrete | symbol (/min) |
| `heartRateVariabilitySDNN` | Heart rate variability (German: Herzfrequenzvariabilität) | discrete | symbol (ms) |
| `heartRateVariabilityRMSSD` | Heart rate variability (RMSSD) (German: Herzfrequenzvariabilität (RMSSD)) | discrete | symbol (ms) |
| `heartRateRecoveryOneMinute` | Cardio recovery (German: Herzfrequenzerholung) | discrete | symbol (/min) |
| `atrialFibrillationBurden` | AFib history (German: Vorhofflimmern-Anteil) | discrete | percent |
| `oxygenSaturation` | Blood oxygen (German: Blutsauerstoff) | discrete | percent |
| `respiratoryRate` | Respiratory rate (German: Atemfrequenz) | discrete | symbol (/min) |
| `bloodPressureSystolic` | Blood pressure (systolic) (German: Blutdruck (systolisch)) | discrete | symbol (mmHg) |
| `bloodPressureDiastolic` | Blood pressure (diastolic) (German: Blutdruck (diastolisch)) | discrete | symbol (mmHg) |
| `bloodGlucose` | Blood glucose (German: Blutzucker) | discrete | symbol (mg/dl) |
| `insulinDelivery` | Insulin delivery (German: Insulin) | cumulative | symbol (IE) |
| `bloodAlcoholContent` | Blood alcohol content (German: Blutalkohol) | discrete | percent |
| `numberOfAlcoholicBeverages` | Alcoholic drinks (German: Alkoholische Getränke) | cumulative | count |
| `electrodermalActivity` | Electrodermal activity (German: Elektrodermale Aktivität) | discrete | symbol (µS) |
| `forcedExpiratoryVolume1` | Forced expiratory volume (FEV1) (German: Einsekundenkapazität (FEV1)) | discrete | symbol (l) |
| `forcedVitalCapacity` | Forced vital capacity (German: Forcierte Vitalkapazität) | discrete | symbol (l) |
| `peakExpiratoryFlowRate` | Peak expiratory flow (German: Peak-Flow) | discrete | symbol (l/min) |
| `inhalerUsage` | Inhaler usage (German: Inhalator-Anwendungen) | cumulative | count |
| `numberOfTimesFallen` | Falls (German: Stürze) | cumulative | count |
| `peripheralPerfusionIndex` | Perfusion index (German: Perfusionsindex) | discrete | percent |
| `appleSleepingBreathingDisturbances` | Breathing disturbances (German: Atemstörungen im Schlaf) | discrete | decimal |
| `environmentalAudioExposure` | Environmental sound levels (German: Umgebungslautstärke) | discrete | symbol (dB) |
| `headphoneAudioExposure` | Headphone audio levels (German: Kopfhörerlautstärke) | discrete | symbol (dB) |
| `environmentalSoundReduction` | Environmental sound reduction (German: Geräuschreduzierung) | discrete | symbol (dB) |
| `uvExposure` | UV exposure (German: UV-Belastung) | discrete | decimal |

**Nutrition**

| Type | | Aggregation | Display |
|---|---|---|---|
| `dietaryEnergyConsumed` | Dietary energy (German: Nahrungsenergie) | cumulative | energy |
| `dietaryWater` | Water (German: Wasser) | cumulative | water |
| `dietaryCaffeine` | Caffeine (German: Koffein) | cumulative | symbol (mg) |
| `dietaryProtein` | Protein | cumulative | symbol (g) |
| `dietaryCarbohydrates` | Carbohydrates (German: Kohlenhydrate) | cumulative | symbol (g) |
| `dietaryFiber` | Fiber (German: Ballaststoffe) | cumulative | symbol (g) |
| `dietarySugar` | Sugar (German: Zucker) | cumulative | symbol (g) |
| `dietaryFatTotal` | Total fat (German: Fett) | cumulative | symbol (g) |
| `dietaryFatSaturated` | Saturated fat (German: Gesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryFatMonounsaturated` | Monounsaturated fat (German: Einfach ungesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryFatPolyunsaturated` | Polyunsaturated fat (German: Mehrfach ungesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryCholesterol` | Cholesterol (German: Cholesterin) | cumulative | symbol (mg) |
| `dietarySodium` | Sodium (German: Natrium) | cumulative | symbol (mg) |
| `dietaryPotassium` | Potassium (German: Kalium) | cumulative | symbol (mg) |
| `dietaryCalcium` | Calcium | cumulative | symbol (mg) |
| `dietaryIron` | Iron (German: Eisen) | cumulative | symbol (mg) |
| `dietaryMagnesium` | Magnesium | cumulative | symbol (mg) |
| `dietaryPhosphorus` | Phosphorus (German: Phosphor) | cumulative | symbol (mg) |
| `dietaryZinc` | Zinc (German: Zink) | cumulative | symbol (mg) |
| `dietaryCopper` | Copper (German: Kupfer) | cumulative | symbol (mg) |
| `dietaryManganese` | Manganese (German: Mangan) | cumulative | symbol (mg) |
| `dietaryChloride` | Chloride (German: Chlorid) | cumulative | symbol (mg) |
| `dietarySelenium` | Selenium (German: Selen) | cumulative | symbol (µg) |
| `dietaryIodine` | Iodine (German: Jod) | cumulative | symbol (µg) |
| `dietaryChromium` | Chromium (German: Chrom) | cumulative | symbol (µg) |
| `dietaryMolybdenum` | Molybdenum (German: Molybdän) | cumulative | symbol (µg) |
| `dietaryVitaminA` | Vitamin A | cumulative | symbol (µg) |
| `dietaryVitaminB6` | Vitamin B6 | cumulative | symbol (mg) |
| `dietaryVitaminB12` | Vitamin B12 | cumulative | symbol (µg) |
| `dietaryVitaminC` | Vitamin C | cumulative | symbol (mg) |
| `dietaryVitaminD` | Vitamin D | cumulative | symbol (µg) |
| `dietaryVitaminE` | Vitamin E | cumulative | symbol (mg) |
| `dietaryVitaminK` | Vitamin K | cumulative | symbol (µg) |
| `dietaryThiamin` | Thiamin (B1) | cumulative | symbol (mg) |
| `dietaryRiboflavin` | Riboflavin (B2) | cumulative | symbol (mg) |
| `dietaryNiacin` | Niacin (B3) | cumulative | symbol (mg) |
| `dietaryPantothenicAcid` | Pantothenic acid (German: Pantothensäure) | cumulative | symbol (mg) |
| `dietaryFolate` | Folate (German: Folat) | cumulative | symbol (µg) |
| `dietaryBiotin` | Biotin | cumulative | symbol (µg) |

Category types:

**Activity and mindfulness**

| Type | | Value texts |
|---|---|---|
| `appleStandHour` | Stand hours (German: Stehstunden) | `stood`, `not stood` |
| `mindfulSession` | Mindful minutes (German: Achtsamkeit) | – |
| `handwashingEvent` | Handwashing (German: Händewaschen) | – |
| `toothbrushingEvent` | Toothbrushing (German: Zähneputzen) | – |

**Notifications**

| Type | | Value texts |
|---|---|---|
| `highHeartRateEvent` | High heart rate (German: Hohe Herzfrequenz) | – |
| `lowHeartRateEvent` | Low heart rate (German: Niedrige Herzfrequenz) | – |
| `irregularHeartRhythmEvent` | Irregular rhythm (German: Unregelmäßiger Herzrhythmus) | – |
| `lowCardioFitnessEvent` | Low cardio fitness (German: Niedrige Cardiofitness) | – |
| `appleWalkingSteadinessEvent` | Walking steadiness notification (German: Gehsicherheit (Mitteilung)) | `low`, `very low`, `still low`, `still very low` |
| `environmentalAudioExposureEvent` | Loud environment (German: Laute Umgebung) | – |
| `headphoneAudioExposureEvent` | Headphone audio exposure (German: Laute Kopfhörer) | – |
| `sleepApneaEvent` | Sleep apnea (German: Atemaussetzer im Schlaf) | – |
| `hypertensionEvent` | Hypertension (German: Bluthochdruck) | – |

**Cycle tracking**

| Type | | Value texts |
|---|---|---|
| `menstrualFlow` | Menstruation | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `intermenstrualBleeding` | Spotting (German: Zwischenblutung) | – |
| `infrequentMenstrualCycles` | Infrequent periods (German: Seltene Zyklen) | – |
| `irregularMenstrualCycles` | Irregular cycles (German: Unregelmäßige Zyklen) | – |
| `persistentIntermenstrualBleeding` | Persistent spotting (German: Anhaltende Zwischenblutung) | – |
| `prolongedMenstrualPeriods` | Prolonged periods (German: Verlängerte Periode) | – |
| `ovulationTestResult` | Ovulation test (German: Ovulationstest) | `negative`, `LH surge`, `indeterminate`, `Estrogen surge` |
| `pregnancyTestResult` | Pregnancy test (German: Schwangerschaftstest) | `negative`, `positive`, `indeterminate` |
| `progesteroneTestResult` | Progesterone test (German: Progesterontest) | `negative`, `positive`, `indeterminate` |
| `cervicalMucusQuality` | Cervical mucus (German: Zervixschleim) | `dry`, `sticky`, `creamy`, `watery`, `egg white` |
| `sexualActivity` | Sexual activity (German: Sexuelle Aktivität) | – |
| `contraceptive` | Contraceptives (German: Verhütung) | `unspecified`, `Implant`, `Injection`, `IUD`, `vaginal ring`, `pill`, `Patch` |
| `pregnancy` | Pregnancy (German: Schwangerschaft) | – |
| `lactation` | Lactation (German: Stillzeit) | – |
| `bleedingAfterPregnancy` | Bleeding after pregnancy (German: Blutung nach der Schwangerschaft) | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `bleedingDuringPregnancy` | Bleeding during pregnancy (German: Blutung in der Schwangerschaft) | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `menopausalState` | Menopause | `Menopause`, `Perimenopause`, `none` |
| `bleedingAfterMenopause` | Bleeding after menopause (German: Blutung nach der Menopause) | `bleeding`, `light`, `medium`, `heavy`, `none` |

**Symptoms** – Entries marked as not present are not counted.

| Type | | Value texts |
|---|---|---|
| `abdominalCramps` | Abdominal cramps (German: Bauchkrämpfe) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `acne` | Acne (German: Akne) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `appetiteChanges` | Appetite changes (German: Appetitveränderungen) | `changed`, `no change`, `decreased`, `increased` |
| `bladderIncontinence` | Bladder incontinence (German: Blasenschwäche) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `bloating` | Bloating (German: Blähungen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `breastPain` | Breast pain (German: Brustschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `chestTightnessOrPain` | Chest tightness or pain (German: Engegefühl in der Brust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `chills` | Chills (German: Schüttelfrost) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `constipation` | Constipation (German: Verstopfung) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `coughing` | Coughing (German: Husten) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `diarrhea` | Diarrhea (German: Durchfall) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `dizziness` | Dizziness (German: Schwindel) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `drySkin` | Dry skin (German: Trockene Haut) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fainting` | Fainting (German: Ohnmacht) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fatigue` | Fatigue (German: Erschöpfung) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fever` | Fever (German: Fieber) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `generalizedBodyAche` | Body and muscle aches (German: Gliederschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `hairLoss` | Hair loss (German: Haarausfall) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `headache` | Headache (German: Kopfschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `heartburn` | Heartburn (German: Sodbrennen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `hotFlashes` | Hot flashes (German: Hitzewallungen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lossOfSmell` | Loss of smell (German: Geruchsverlust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lossOfTaste` | Loss of taste (German: Geschmacksverlust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lowerBackPain` | Lower back pain (German: Schmerzen im unteren Rücken) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `memoryLapse` | Memory lapse (German: Gedächtnislücken) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `moodChanges` | Mood changes (German: Stimmungsschwankungen) | `present`, `not present` |
| `nausea` | Nausea (German: Übelkeit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `nightSweats` | Night sweats (German: Nachtschweiß) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `pelvicPain` | Pelvic pain (German: Beckenschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `rapidPoundingOrFlutteringHeartbeat` | Rapid, pounding or fluttering heartbeat (German: Herzrasen oder -flattern) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `runnyNose` | Runny nose (German: Laufende Nase) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `shortnessOfBreath` | Shortness of breath (German: Kurzatmigkeit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `sinusCongestion` | Sinus congestion (German: Verstopfte Nebenhöhlen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `skippedHeartbeat` | Skipped heartbeat (German: Herzstolpern) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `sleepChanges` | Sleep changes (German: Schlafveränderungen) | `present`, `not present` |
| `soreThroat` | Sore throat (German: Halsschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `vaginalDryness` | Vaginal dryness (German: Scheidentrockenheit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `vomiting` | Vomiting (German: Erbrechen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `wheezing` | Wheezing (German: Pfeifende Atmung) | `present`, `not present`, `mild`, `moderate`, `severe` |

Not available:

- Clinical records and documents (allergies, conditions, lab results, medications from providers, immunizations, procedures, vital signs, notes, coverage, CDA documents): reading them needs the Health Records capability in Orbit's entitlements and a regenerated provisioning profile; planned for a later signing batch.
- Blood pressure and food correlations: they only group samples the keys above already read (`bloodPressureSystolic`, `bloodPressureDiastolic`, the `dietary` types).
- Workout routes: GPS tracks have no single value to show; `health.workout.last.distance` covers the distance.
- Hip circumference and the reference sex of the Health profile: new in iOS 27.3, and Orbit runs from iOS 27.0, so reading them needs availability checks in the app first.
- Verifiable health records (vaccination certificates): HealthKit hands them out only one at a time through its own sheet, not to a widget.
- Sleep analysis is not a generic category type: the `health.sleep.*` keys above cover it.
<!-- data-keys:end -->

Providers write their latest values with a timestamp and an optional expiry to `snapshot.json` in
the App Group. Orbit reads the Health keys the stored apps use when it becomes active and when
HealthKit reports new samples for them; widgets read them from HealthKit directly once the app has
asked for access. The app reloads widgets when a value changed and 15 minutes passed, the step goal
was reached, or the app goes to the background.

Health access: Settings › Health › "Allow all Health data" in the app asks iOS for read access to every
type above at once; iOS shows its own sheet, where the owner turns the types on ("Turn On All").
The app cannot grant itself access, and iOS never tells an app whether reading was denied: a denied
type reads like a type without data. An app that reads Health data shows a hint while access was
not asked for yet, and when one of its Health sources has no data at all.

Medications and vision prescriptions are not part of that sheet: iOS shares them one by one.
Settings › Health › "Allow medications & vision prescriptions" shows a sheet per type where the owner
picks what Orbit may read. Until then, and for anything not picked, their keys are missing, and an
app that reads them offers that step ("No medications shared"), from the first launch on.

## Actions

Apps only request actions; Orbit decides. Before an app first uses an action category
that needs a grant, Orbit shows a sheet ("Water wants to: log water to Health") with Allow and Don't
Allow. Grants are per app and cover the actions it uses at that time: a new version that adds an
action in the category asks again. Shortcuts are granted per shortcut name and links per scheme and
host, so an update that changes them asks again, and a shortcut that gets text from a field or a data
value asks every time. When an app disappears (deleted here or by a sync), its grants, state and
journal entries go with it. They are revoked in the app's More menu (Action Permissions)
and in Settings › Data Access › App actions. Destructive actions always ask for confirmation.
iOS permissions are asked when an action first needs them (Health asks per data type). Orbit checks
every parameter again before it runs, limits how often actions run, and logs only action names and
outcomes, never values. Deleting is limited to what the same app created: `health.undoLast`,
`calendar.deleteLastEvent` and `reminders.deleteLast` find their target in a journal of the
app's own entries.

<!-- actions:begin -->
<!-- Generated from docs/actions.json by scripts/generate-bindings.mjs. Do not edit. -->
Parameters in bold are required. A component runs at most 5 actions; Orbit runs at most
30 actions a minute per app and 12 of the same action. Destructive actions always ask
for confirmation.

### Health

Needs the owner's grant for this app. Health: write access, asked per data type the first time an action saves it.

| Action | Parameters | |
|---|---|---|
| `health.logWater` | **`milliliters`**: number 1…5000. Amount in ml (up to 5 l). | Log water |
| `health.logCaffeine` | **`milligrams`**: number 1…1000. Amount in mg; an espresso has about 65. | Log caffeine |
| `health.logEnergy` | **`kilocalories`**: number 1…10000. Energy eaten, in kcal. | Log food energy |
| `health.logProtein` | **`grams`**: number 0.1…500. Grams. | Log protein |
| `health.logCarbohydrates` | **`grams`**: number 0.1…1000. Grams. | Log carbohydrates |
| `health.logFat` | **`grams`**: number 0.1…500. Grams. | Log fat |
| `health.logWeight` | **`kilograms`**: number 20…400. Body weight in kg. | Log weight |
| `health.logBodyMassIndex` | **`value`**: number 10…80. Body mass index. | Log BMI |
| `health.logBodyFat` | **`percent`**: number 2…75. Body fat in percent (2–75). | Log body fat |
| `health.logHeight` | **`centimeters`**: number 40…250. Height in cm. | Log height |
| `health.logHeartRate` | **`bpm`**: number 25…250. Beats per minute, measured by hand. | Log heart rate |
| `health.logBloodGlucose` | **`mgPerDeciliter`**: number 20…600. Blood glucose in mg/dl. | Log blood glucose |
| `health.logBloodPressure` | **`systolic`**: number 60…250. mmHg; must be higher than diastolic.<br>**`diastolic`**: number 30…150. mmHg. | Log blood pressure |
| `health.logMindfulMinutes` | **`minutes`**: number 1…180. A session of this length that ends now. | Log mindful minutes |
| `health.logMood` | **`valence`**: number -1…1. -1 very unpleasant … 0 neutral … 1 very pleasant.<br>`kind`: one of `momentaryEmotion`, `dailyMood`, default `"momentaryEmotion"`. An emotion right now or the mood of the day.<br>`label`: one of `amazed`, `amused`, `angry`, `annoyed`, `anxious`, `ashamed`, `brave`, `calm`, … (38). Optional, one feeling. | Log mood |
| `health.logSleep` | **`hours`**: number 0.25…16. Hours asleep.<br>`endedHoursAgo`: number 0…24, default `0`. When the sleep ended; 0 is now. | Log sleep |
| `health.logWorkout` | **`activity`**: one of `walking`, `running`, `cycling`, `swimming`, `hiking`, `yoga`, `pilates`, `dance`, … (16). The kind of workout.<br>**`minutes`**: number 1…600. Duration; the workout ends now.<br>`kilocalories`: number 1…5000. Optional active energy. | Log workout |
| `health.logMenstrualFlow` | **`flow`**: one of `unspecified`, `light`, `medium`, `heavy`, `none`. How heavy.<br>`cycleStart`: bool, default `false`. Whether this is the first day of a cycle. | Log menstrual flow |
| `health.logSymptom` | **`symptom`**: one of `abdominalCramps`, `acne`, `bladderIncontinence`, `bloating`, `breastPain`, `chestTightnessOrPain`, `chills`, `constipation`, … (36). A symptom type.<br>`severity`: one of `unspecified`, `notPresent`, `mild`, `moderate`, `severe`, default `"unspecified"`. How strong. | Log symptom |
| `health.undoLast` (destructive) | – | Deletes the newest Health sample this app saved. It never deletes other data. |

### Calendar

Needs the owner's grant for this app. Calendar: full access (EventKit).

| Action | Parameters | |
|---|---|---|
| `calendar.createEvent` | **`title`**: text ≤ 200. Event title.<br>`startsInMinutes`: number 0…525600, default `0`. Start, in minutes from now.<br>`durationMinutes`: number 1…10080, default `60`. Length in minutes.<br>`allDay`: bool, default `false`. An all-day event on the start's day.<br>`notes`: text ≤ 500. Optional notes. | Add event |
| `calendar.updateLastEvent` | `title`: text ≤ 200. New title.<br>`startsInMinutes`: number 0…525600. New start, in minutes from now.<br>`durationMinutes`: number 1…10080. New length in minutes. | Changes the newest event this app added. |
| `calendar.deleteLastEvent` (destructive) | – | Deletes the newest event this app added; never other events. |

### Reminders

Needs the owner's grant for this app. Reminders: full access (EventKit).

| Action | Parameters | |
|---|---|---|
| `reminders.create` | **`title`**: text ≤ 200. Reminder title.<br>`list`: text ≤ 100. List name; the default list when missing or not found.<br>`dueInMinutes`: number 0…525600. Optional due time, in minutes from now.<br>`notes`: text ≤ 500. Optional notes. | Add reminder |
| `reminders.setCompleted` | **`title`**: text ≤ 200. Title of the reminder (case-insensitive).<br>`list`: text ≤ 100. Optional list name.<br>`completed`: bool, default `true`. false marks it open again. | Complete reminder |
| `reminders.completeAll` (destructive) | **`list`**: text ≤ 100. List name. | Complete all in list |
| `reminders.deleteLast` (destructive) | – | Deletes the newest reminder this app added; never other reminders. |

### Contacts

Needs the owner's grant for this app. Contacts access.

| Action | Parameters | |
|---|---|---|
| `contacts.create` | **`givenName`**: text ≤ 100. First name.<br>`familyName`: text ≤ 100. Last name.<br>`phone`: text ≤ 40. Phone number.<br>`email`: text ≤ 200. Email address. | Add contact |

### Notifications

Needs the owner's grant for this app. Notifications (alerts and sounds).

| Action | Parameters | |
|---|---|---|
| `notifications.schedule` | **`name`**: text ≤ 40. Names it, so a later schedule replaces it and cancel finds it.<br>**`title`**: text ≤ 100. Notification title.<br>`body`: text ≤ 300. Optional text.<br>**`inMinutes`**: number 1…10080. Delay in minutes (up to 7 days). | Schedule notification |
| `notifications.cancel` | **`name`**: text ≤ 40. The name given to schedule. | Cancel notification |

### Shortcuts and links

Needs the owner's grant for this app. None from iOS; Orbit asks before an app opens other apps.

| Action | Parameters | |
|---|---|---|
| `system.openURL` | **`url`**: text ≤ 2000, a link. A link starting with https:, http:, mailto:, tel:, sms:, maps:, orbit:, calshow: (Calendar at a date, see calendarURL), weather: (weather:// opens the Weather app) or x-apple-reminderkit: (one reminder, see reminderURL). Shortcuts go through system.runShortcut. | Open link |
| `system.runShortcut` | **`name`**: text ≤ 100. The shortcut's name.<br>`input`: text ≤ 500. Optional text passed as input. | Run shortcut |

### This app

Needs no grant. None: the app's own state, haptics and the clipboard.

| Action | Parameters | |
|---|---|---|
| `system.haptic` | `style`: one of `success`, `warning`, `error`, `light`, `medium`, `heavy`, `selection`, default `"success"`. Feedback style. | Haptic |
| `system.copy` | **`text`**: text ≤ 2000. Text to copy to the clipboard. | Copy |
| `state.increment` | **`state`**: state name (number). A number state.<br>`by`: number -100000…100000, default `1`. Amount; negative counts down. The result stays within the state's min and max. | Count up or down |
| `state.setNumber` | **`state`**: state name (number). A number state.<br>**`value`**: number -1000000…1000000. The new value, clamped to the state's min and max. | Set number |
| `state.setText` | **`state`**: state name (text). A text state.<br>**`text`**: text ≤ 500. The new text. | Set text |
| `state.toggle` | **`state`**: state name (flag). A flag state. | Toggle |
| `state.append` | **`state`**: state name (list). A list state.<br>**`text`**: text ≤ 500. The new last item. | Add to list |
| `state.removeLast` | **`state`**: state name (list). A list state. | Remove last item |
| `state.reset` (destructive) | **`state`**: state name (number, text, flag, list). Any state; it goes back to its initial value. | Reset |

Long value lists:

- `health.logMood` `label`: `amazed`, `amused`, `angry`, `annoyed`, `anxious`, `ashamed`, `brave`, `calm`, `confident`, `content`, `disappointed`, `discouraged`, `disgusted`, `drained`, `embarrassed`, `excited`, `frustrated`, `grateful`, `guilty`, `happy`, `hopeful`, `hopeless`, `indifferent`, `irritated`, `jealous`, `joyful`, `lonely`, `overwhelmed`, `passionate`, `peaceful`, `proud`, `relieved`, `sad`, `satisfied`, `scared`, `stressed`, `surprised`, `worried`
- `health.logWorkout` `activity`: `walking`, `running`, `cycling`, `swimming`, `hiking`, `yoga`, `pilates`, `dance`, `functionalStrengthTraining`, `traditionalStrengthTraining`, `highIntensityIntervalTraining`, `rowing`, `elliptical`, `stairClimbing`, `mindAndBody`, `other`
- `health.logSymptom` `symptom`: `abdominalCramps`, `acne`, `bladderIncontinence`, `bloating`, `breastPain`, `chestTightnessOrPain`, `chills`, `constipation`, `coughing`, `diarrhea`, `dizziness`, `drySkin`, `fainting`, `fatigue`, `fever`, `generalizedBodyAche`, `hairLoss`, `headache`, `heartburn`, `hotFlashes`, `lossOfSmell`, `lossOfTaste`, `lowerBackPain`, `memoryLapse`, `nausea`, `nightSweats`, `pelvicPain`, `rapidPoundingOrFlutteringHeartbeat`, `runnyNose`, `shortnessOfBreath`, `sinusCongestion`, `skippedHeartbeat`, `soreThroat`, `vaginalDryness`, `vomiting`, `wheezing`

### Not possible

- `health.logMedicationDose` – Log a medication dose: iOS 26 opened medications to apps read-only: HKUserAnnotatedMedication and HKMedicationDoseEvent can be read with per-object authorization, but the SDK has no way for third-party apps to create dose events (no public initializer, not in the share types). Unclear for iOS 27 betas; recheck when the SDK documents writing.
- `health.deleteOthers` – Delete other apps' Health data: HealthKit only lets an app delete samples it saved itself; Orbit additionally limits deleting to samples saved by the Orbit app that asks (health.undoLast).
- `health.clinical` – Write health records, ECGs, audiograms, cycle tracking predictions or Activity ring goals: Clinical records and ECGs are read-only; audiograms and other device-measured types are out of scope for manual entry; Activity goals belong to the Fitness app.
- `location.set` – Change the location: Core Location reports where the device is; no API lets an app set it.
- `motion.write` – Write motion and fitness data: Core Motion is read-only (activity and pedometer history come from the motion coprocessor). Steps can only be added through Health.
- `battery.write` – Change battery or charging settings: UIDevice battery state is read-only; Low Power Mode and charging limits are Settings-only.
- `weather.write` – Change weather data: Weather is fetched from Open-Meteo; there is nothing to write.
- `apps.data` – Change other apps' data or settings (Focus, Screen Time, Wi-Fi, alarms): iOS sandboxes apps. Run a Shortcut by name (system.runShortcut) for what Shortcuts can do; Focus and alarms need App Intents the owner sets up there.
<!-- actions:end -->

## Versioning

`formatVersion` changes only for changes older apps cannot read; they skip such manifests. Additions
(new data keys, formats, optional fields) raise the revision in the title instead and keep
`formatVersion`. An older app shows a key it does not know as `–` and an unknown format as `plain`.

- 2.10: the component [`segmentedBar`](#segmented-bar); `tracking` for text and numbers and the `hstack` alignment `firstTextBaseline` (see [Text options](#text-options)). Older apps reject an app whose manifest has a `segmentedBar` and keep the version they have; in a manifest without one they ignore `tracking` and center `firstTextBaseline`.
- 2.9: `widgets.tapToggle`, a flag a tap on a widget flips (see [Two views](#two-views)). Older apps ignore it: a tap only refreshes.
- 2.8: the reminders query's `location`. Older apps reject an app whose manifest uses it and keep the version they have.
- 2.7: `completeReminder` on every component in widgets, `reminderURL()` and x-apple-reminderkit: links (see [Links](#links)); the reminders query's `defaultList` and `id`. Older apps ignore `completeReminder`; they reject an app whose manifest uses any of the others and keep the version they have.
- 2.6: [links](#links) in widgets (`link` on every component), `calendarURL()` and calshow: links for `system.openURL`. Older apps ignore `link`; a `calendarURL()` makes the expression invalid there.
- 2.5: [queries](#queries) (`queries`, `query.<name>.…` keys and `item()`). Older apps ignore `queries` and show its keys as `–`; an `item()` makes the expression invalid there.
- 2.4: [expressions](#expressions) in operands, switch values, templates (`{=…}`), [colors](#colors) and the new `when` on every component; the component `repeat` with `index`; a switch's `missing` and `has("key")` for keys without data. Older apps read an expression operand as an unknown key (`–`, 0 in rings), show a `{=…}` placeholder as `–` (the whole text as written when the expression holds a `:`), ignore `when` (they draw the component), draw a computed color as the default, draw nothing for `repeat` and draw `default` instead of a switch's `missing`.
- 2.3: layout options on every component (`expand` axes, `frame`, `fixedSize`, `layoutPriority`, `offset`, `opacity`); negative stack `spacing`; text and number `minScale`, `monospacedDigit` and `design`, number `size`; the components `icon` (Orbit's icon set, [docs/icons/icons.json](icons/icons.json)), `shape` and `switch`; data keys of kind "text (icon)"; icons in `regular`, `bold` and `fill` (`thin`, `light` and `duotone` draw as `regular`). Older apps ignore the new fields, read `expand` axes as not expanding, and draw nothing for the new components.
- 2.2: hourly forecast keys `weather.hour1` … `weather.hour6`; symbol names from data keys (`{weather.symbol}`) with `fallback`; symbol `renderingMode` and `colors`; text `size`; the weights `ultraLight`, `thin` and `light`; fills: `widgets.background` and a stack's `background` and `cornerRadius`. Older apps ignore these fields: they draw a dynamic symbol name as a missing symbol, the default widget background, `style` instead of `size` and regular instead of the new weights.
- 2.1: widget-only items: `formatVersion` 2 without `web` and `layout` (see [Widget-only items](#widget-only-items)).
- 2.0: `formatVersion` 2 for web apps (see [Web apps](#web-apps)); older apps skip such manifests.
- 1.2: actions, interactive components (`button`, `quickLog`, `stepper`, `toggle`, `field`, `form`)
  and `state`. Older apps skip these components and show `state.*` keys as `–`.
- 1.1: Health data by type, sleep, workouts, Activity rings and profile keys; text values; the
  `duration` and `unit` formats.
- 1.0: steps and `date.now`.

## AI generation

Orbit can create and change apps from a description ("New app", "Edit with AI …"), using
Anthropic (Messages API, the schema as the input schema of a `save_miniapp` tool), DeepSeek (chat
completions in JSON mode) or ChatGPT (signed in with the subscription; the reply text is the manifest). The system prompt is this document and the JSON Schema, bundled with the
app (the schema compact, without line breaks). A request that does not ask to log, track, count, note or
remind, for an app without actions or state, gets only the list of action ids instead of the
generated Actions section and the per-action parameter rules, which keeps it about as small as
before actions existed. When a request needs data no key provides, the model reports it instead of a manifest
(Anthropic: the `report_missing_data` tool; DeepSeek: `{"missingData": {"data", "reason", "suggestedKey"}}`);
the app explains what is missing and names the available sources. The app decodes the reply leniently, runs `MiniAppValidator` and
sends the problems back for up to two repair rounds; it also asks for at least a `systemSmall`
widget layout. The host sets `id` and `version`: a change keeps the id and counts the version up, a
new app never replaces another. A finished build publishes and syncs the app at once, and the new app is the
preview; an earlier version comes back through the mini-app's More › Versions … menu. API keys stay
in the app's Keychain (this device only, not synced, not shared with extensions).

With a key stored, "AI providers" loads the provider's model list (Anthropic `GET /v1/models`, all
pages, newest first; DeepSeek `GET /models` without embedding models), marks the default and keeps
"Custom Model ID …" for any other id. The list is cached per provider and reloads on a new key or
"Refresh Models"; offline the cached list stays.

Apple Intelligence (Foundation Models, `SystemLanguageModel.default`) can be the default provider
and takes over when the default provider has no key. Its context window is small, so it does not
get this document. It runs in two steps. First it picks up to 3 data types: types the request names
through a curated list of German and English words (sleep, schlaf, geschlafen, kalorien, gewicht,
HRV, …) or a whole word of a type's name come first, then the model picks from all type ids with
guided generation (only the named types when that fails). Then a short format summary lists up to 3
keys per picked type (8 in all, under 3 000 characters, always `date.now`), and guided generation
fills in a simplified draft (name, symbol, tint, summary, up to five blocks: `title`, `text`,
`value`, `ring`, `progress`, each with one of the listed keys). Orbit turns the draft into a
manifest (blocks stacked in `layout`, the first value as `systemSmall` and `accessoryRectangular`)
and validates it as usual, with one repair round. Instructions and request, including a repair
round, stay under 7 500 characters.

An on-device edit never rebuilds the app: it sees the current name, symbol, tint, summary and
data keys, and Orbit applies the draft as a patch. Name, symbol, tint and summary change, blocks for
data or text the app does not show yet are appended to the layout, and widgets and existing
parts stay. An edit that changes nothing this way ("swap the order") asks for an API key instead.

## Example

Orbit ships no apps; these examples are stored in Executor and reach the phone by sync.
Today's steps with the daily goal: [`examples/steps.miniapp.json`](examples/steps.miniapp.json).
Today's water with +250/+500 ml quick logs and an undo: [`examples/water.miniapp.json`](examples/water.miniapp.json).
Last night's sleep with stages and a weekly average: [`examples/sleep.miniapp.json`](examples/sleep.miniapp.json).
Widget recipes (revision 2.3), each with every family it suits, Lock Screen included:
weather in Catppuccin Mocha with an hour strip [`examples/weather.miniapp.json`](examples/weather.miniapp.json),
a step ring [`examples/steps-ring.miniapp.json`](examples/steps-ring.miniapp.json),
an agenda [`examples/calendar-agenda.miniapp.json`](examples/calendar-agenda.miniapp.json),
a birthday countdown [`examples/birthday-countdown.miniapp.json`](examples/birthday-countdown.miniapp.json)
and a Lock Screen set [`examples/lock-screen.miniapp.json`](examples/lock-screen.miniapp.json).
Computed on the device from the date (revision 2.4): an advent calendar
[`examples/advent-countdown.miniapp.json`](examples/advent-countdown.miniapp.json) and a calendar page with this
week [`examples/kalenderblatt.miniapp.json`](examples/kalenderblatt.miniapp.json).
How to lay out widgets (canvas, height budget, type scale, alignment, colors) is in the Orbit skill's
[Widgets](../integrations/executor-orbit/skills/orbit-app/SKILL.md#widgets) section. A minimal app:

```json
{
  "formatVersion": 1,
  "id": "hello",
  "name": "Hello",
  "symbol": "hand.wave",
  "tint": "orange",
  "version": 1,
  "dataBindings": ["date.now"],
  "layout": { "type": "text", "text": "Hello, today is {date.now:weekday}.", "style": "title" },
  "widgets": {
    "systemSmall": { "type": "text", "text": "{date.now:weekday}", "style": "headline" }
  }
}
```
