# Orbit Executor app

A private [Executor](https://executor.sh) app, slug `orbit`, that checks Orbit app packages and serves the
`orbit-app` skill. Each Orbit app is its own Executor app named `Orbit · <Name>` (slug `orbit-…`) with
`orbit.json` and `ui/`; agents create, commit and deploy it with Executor's app management, and the phone
finds it with `appManagement.list` and downloads it with `apps.source`. This app stores no apps.

| Tool | Kind | |
|---|---|---|
| `validate({ files })` | query | `{ valid, issues, designIssues, publicPaths }` for an Orbit app package (files `{ path, content }`), assembled with a placeholder id. Stores nothing. |
| `preview({ files, families?, data?, now?, locale? })` | query | Returns `{ issues, previews }` with one PNG and measured findings per family. Accepts a complete `manifest` in place of `files`. |

Agents learn to build Orbit apps from the packaged skill
[`skills/orbit-app/SKILL.md`](skills/orbit-app/SKILL.md), read with
`skills({ app: "orbit", name: "orbit-app" })`: an Orbit app is its own Executor app named
`Orbit · <Name>` with `orbit.json` and `ui/index.html` (the package section of `docs/miniapp-format.md`),
the format, the `window.orbit` bridge, design rules for the iPhone and the unfolded Duo, a test harness
with a mock bridge, deploying and reporting. The page, harness, data-key and action references ship as
`skills/orbit-app/references/*.md` and the widget recipes as `skills/orbit-app/recipes/*.json`, read with
the `skills` tool's `file`. `validate({ files })` checks such a package as the phone
assembles it, with the design lint ([`package.ts`](package.ts)). How the iOS app talks to Executor is in
[IOS-CLIENT.md](IOS-CLIENT.md).

## Widget previews

Call `tools.orbit.preview` with the same files as `validate`, or pass a complete manifest with its
`id`. Return the image blocks intact from Executor so the agent sees each PNG.

```js
return await tools.orbit.preview({
  files,
  families: ["systemSmall", "systemMedium"],
  data: { "location.place": "Elmsted", "weather.temperature": 10 },
  now: "2026-12-16T16:00:00Z",
  locale: "de-DE"
});
```

Omit `families` for all declared layouts. Explicit requests use Orbit's fallback order from large
to medium to small, then the app symbol and name. Accessories use their own layout or the app
symbol. Inline combines the first visible SF Symbol with the visible text and numbers on one line.
The iPhone 17-class profile follows the point sizes in `Orbit/MiniAppScreen.swift`. PNGs are 2×.

| Family | Width (pt) | Height (pt) | Content inset (pt) |
|---|---:|---:|---:|
| systemSmall | 170 | 170 | 16 |
| systemMedium | 364 | 170 | 16 |
| systemLarge | 364 | 382 | 16 |
| accessoryCircular | 76 | 76 | 0 |
| accessoryRectangular | 172 | 76 | 0 |
| accessoryInline | 257 | 26 | 0 |

The tool uses synthetic values for every binding in `docs/data-bindings.json` and the manifest's
state initializers. The catalog builder uses `docs/fixtures/sample-data.json` when available.
The preview scene includes a 16:25 sunset in fictional Elmsted. It reads no device data. Override any sample
with a string, number or `null` for missing data. `now` sets the clock used by `date.now`. Dates
use the sample time zone (Europe/Berlin) and the hour strip stays fixed unless overridden.
`device` picks the widget sizes: `max` (default, 6.7-inch iPhones: 170×170, 364×170, 364×382 pt) or
`standard` (6.1-inch: 158×158, 338×158, 338×354, circular 72×72, rectangular 160×72 pt).
`locale` (BCP 47, default `de-DE` or the fixture's locale) formats dates, weekdays, times, numbers,
percentages, durations and units the way the app does on a device with that region: `de-DE` gives
"Mittwoch", "16.12.2026", "6.843" and metric units, `en-US` "Wednesday", "12/16/2026", "4:25 PM" (with a narrow no-break space),
"6,843" and US units. Numbers round ties to even like Foundation (2.5 → "2"); weather temperatures
round half up like the app. State starts like the app's: numbers at 0 within `min` and `max`, flags as 1 or 0 and
lists empty with a `.count` of 0. A `switch` matches the raw value as text, like the app: whole numbers
without decimals ("9"), other numbers as Swift prints them ("9.5"), dates in ISO 8601 UTC
("2026-12-16T15:30:00Z"), never the locale-formatted display. A computed value (`=...`) matches as the expression's
plain text, and `missing` is drawn when there is no value. A child larger than its share of a stack is placed with
its own size, so a fixed sibling that makes a row taller leaves the row's texts at full height.

Validation errors populate `issues` and prevent rendering. A widget nested deeper than 12 levels or
with more than 400 components is rejected before validation. Each entry in `previews` has `family`,
`width`, `height`, `image` and `findings`. Each finding has a rule, severity, element path and
measurements in points, scale factors or contrast ratios. Check the following before publishing.

- `text-truncated` includes the rendered string, available and required widths and minimum scale.
  A second pass lays the widget out at the xxxLarge Dynamic Type size, where each text style grows
  by Apple's table (caption2 11 → 17 pt, large title 34 → 40 pt). Findings with `dynamicType: "xxxLarge"`
  apply to that pass alone. Explicit point sizes stay fixed but can be squeezed by growing siblings.
  The image shows the default size.
- `widget-overflow`, `sibling-overlap` and `misaligned-row` identify edges, sibling intersections
  (including offset descendants) and uneven baselines or heights across three or more repeated
  columns. ZStack layering and overlap up to a negative stack spacing are intentional.
- `text-crowded` reports texts in neighbouring columns of a row (repeat cells included) that leave
  less than 2 pt between them, with the `gap`, so a week strip of dates does not read as one number.
  Texts that render empty do not count, nor do adjacent texts in an `hstack` with `spacing: 0` that
  meet at a space or sign ("10" and "°", "8" and " Tage"); `repeat` cells always count.
- `text-scaled` reports text that `minScale` shrank to the proposed width or height, with the drawn
  and requested sizes: a warning below 90 %, else info. Like SwiftUI, a single line shrinks when its
  stack offers less height than one line, so a hero number often has less room than it seems.
- `widget-mask` reports text or icons whose ink the rounded corners or the circular accessory cut.
- `tiny-text` uses the scaled size below 11 pt. `low-contrast` checks the background under the text
  against 4.5:1 or 3:1 for large text (18 pt, or bold at 14 pt). Lock Screen families are checked
  in the vibrant look, where each color shows as its luminance in white (red on black is 1.7:1).
- `sf-symbol-approximate` is informational. Neutral boxes estimate symbol bounds. Use `icon`
  for actual paths and layer colors from `docs/icons/icons.json`.

This is a layout estimate in dark appearance. Digits, colons, periods and commas use SF Pro advances measured on the
device (Text below 20 pt, Display from 20 pt, regular, semibold and rounded); other characters use Inter advances. Line
height (1.193×, rounded up to 3x pixels) and baseline follow SF Pro; stacks default to 8 pt spacing and wallpapers to
their fallback. Rounded and serif glyphs are drawn with Inter's outlines.
The rasterizer draws Latin and common punctuation, with a question mark for unsupported outlines.
Confirm exact system typography, symbol bounds and system controls on the simulator or device.

## Validation

[`validate.ts`](validate.ts) checks a manifest against `docs/miniapp.schema.json` with
`@cfworker/json-schema` (no `eval`, so it runs in Executor's Workers runtime), then adds the checks
`Shared/MiniApp/MiniAppValidator.swift` makes beyond the schema: every key a component reads is in
`dataBindings` (except `date.now`), operands read numeric keys, and templates parse. Each component
is checked against the schema entry for its `type`, so an error names the component's own field
(`layout.children[1].style: must be one of …`) instead of one failed `oneOf` for the whole layout.

The schema covers formatVersion 1 and 2. A `formatVersion` 2 manifest (a web app) is checked against it as is:
`web: { bridgeVersion: 1, html, actions?, baseStyle? }` is required, `layout` is optional, `widgets` stays
required. Without `web` and `layout` it is a widget-only item, which needs at least one widget family. `html` is at most 262144 UTF-8 bytes (counted in bytes), and needs an `<html>` or `<body>` tag outside comments. The page may load
scripts, styles and data over https (Orbit allows the network). `web.actions` may only name catalog `health.*`, `calendar.*` and
`reminders.*` actions. Every other manifest is checked against the version 1 part of the schema
(`versionOne`), so version 1 issues stay as before (`test/v1-issues.golden.json`); version 1 may not carry
`web`. The shared fixtures in `docs/fixtures/manifests` run in both test suites. [`examples/web-hello.json`](examples/web-hello.json) is a minimal web app.

On the wire a 256 KB page grows with JSON escaping (measured in `test/validate.test.ts`): typical code about
1.2× in the manifest and 1.5× in an MCP `tools/call` result (escaped twice); worst case, all quotes, 2× and 4×.

The schema has one source, `docs/miniapp.schema.json`. [`schema.ts`](schema.ts) is generated from
it, and the data keys, formats and component types the validator uses are read from it. The data
keys in the schema and the "Data keys" section of the skill come from `docs/data-bindings.json`:

```sh
node scripts/generate-bindings.mjs                                 # after changing docs/data-bindings.json
node integrations/executor-orbit/scripts/sync-schema.mjs          # after changing the schema
node integrations/executor-orbit/scripts/sync-schema.mjs --check  # run by .github/orbit/checks.sh
```

Then deploy the app again so the server accepts what the phone accepts.

## Develop

```sh
cd integrations/executor-orbit
npm install --no-package-lock
npm run check   # schema in sync, type check, node tests
```

The check and deploy scripts build `preview/catalog.json` from the binding and icon catalogs.
To regenerate the advance tables and compressed outlines with [Inter 4.1](https://github.com/rsms/inter/releases/tag/v4.1)
([SIL Open Font License](preview/INTER-LICENSE.txt)), run the following in this directory.

```sh
curl -fLO https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip
uv run --with fonttools==4.61.1 scripts/inter.py Inter-4.1.zip
```

## Deploy

The app is "Orbit" (slug `orbit`, id `app_f9bf8f54-459c-42c0-8bfb-5014618b0f41`) in the owner's
organization. It is private (only the owner can call it), not published to Explore and keeps no data;
[`migrations/`](migrations) drops the table an earlier version used.

`scripts/deploy-files.mjs` prints the deployable files as `[{ path, content }]`: `index.ts` and
every local module it imports, license files beside them, the README, migrations and skills (no
tests, scripts or dev dependencies). Every `docs/examples/<name>.miniapp.json` ships unchanged as the
skill's reference file `recipes/<name>.json`, so agents read the recipes without the repository. Write them into a directory and deploy it with the signed-in `executor` CLI
(`npm i -g executor@beta`, `executor login`):

```sh
executor apps deploy --app <app id> --files <dir> --message "Update orbit"
```

The MCP `execute` tool is no route for this: its code limit (64 KB) is smaller than the files. Redeploy after
every change to the schema, the skill or `design.ts`.
