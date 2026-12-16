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

A web app is `formatVersion` 2 with `web` and the page in `ui/index.html`, one HTML document with full HTML,
CSS and JS that Orbit shows in a web view. It talks to the phone through the `window.orbit` bridge; the API
is documented in [`docs/orbit.d.ts`](https://github.com/hrudek/orbit/blob/main/docs/orbit.d.ts) in the Orbit repo.

- `web.bridgeVersion`: `1`, required; a newer one is rejected.
- `ui/index.html`: hard limit 262144 UTF-8 bytes (256 KB); aim for about 64 KB and move big scripts to
  `ui/public/`. It must contain `<html` or `<body`.
- `web.actions`: reserved; bridge version 1 gives the page no way to run actions, so leave it out (only
  `health.*`, `calendar.*` and `reminders.*` actions from [Actions](#actions) would validate).
- `web.baseStyle`: optional, `false` drops Orbit's baseline stylesheet.
- `layout` is optional (the Watch uses it when present); `widgets` is still required (`{}` for none) and
  stays declarative.
- Each app keeps its own `localStorage` and IndexedDB, which survive restarts and updates.

Orbit injects `window.orbit` before the page's scripts run and sets CSS variables on `<html>`:
`--orbit-bg`, `--orbit-surface`, `--orbit-text`, `--orbit-secondary`, `--orbit-tint`, `--orbit-radius`,
`--orbit-font-size`, `--orbit-safe-top/right/bottom/left` (the space Orbit's floating bar and the Duo's
system column cover) and `--orbit-content-width`. A baseline stylesheet pads `<body>` by the safe area;
`web.baseStyle: false` drops it. Use the variables so the app follows dark mode.

### Feel like an Orbit app, not a website

Orbit enforces the native basics on every page: the viewport is fixed to `width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover`
(a page's own viewport tag is overwritten, pinch and double-tap zoom are off), text selects only in
inputs and textareas, and there is no tap highlight, long-press callout or link preview. Don't fight these.

Orbit also always loads a **component kit** (classes in `docs/orbit.d.ts`) and, unless `web.baseStyle` is
`false`, native defaults for plain elements. Write plain semantic HTML plus the kit; add page CSS only for
what the kit lacks (a chart, a ring), with the `--orbit-*` variables.

- Plain elements already look native: headings, top-level `ul`/`ol` as grouped lists, `button`, text, date,
  select and range fields, `textarea`, `progress`, `details` with a chevron, `dialog`.
- Layout: `.orbit-page` (readable column, centered), `.orbit-page.wide` (dashboards, list/detail),
  `.orbit-split` (list and detail side by side once wide enough), `.orbit-columns` (as many columns as fit),
  `.orbit-grid` (tiles), `.orbit-stack` (column, 16 px gap)
- `.orbit-title` (large title), `.orbit-section-header` (label above a group), `.orbit-section-footer` (note below)
- `.orbit-list` of `.orbit-row` (div, button, a or label); inside a row `.orbit-row-body` with
  `.orbit-row-title` and `.orbit-row-detail`, `.orbit-row-accessory` at the end; a row that opens something
  ends with a `span.orbit-chevron`, or has it on `.orbit-row-accessory` (never on the row itself)
- `.orbit-card`; `.orbit-stat` with `.orbit-stat-label` and `.orbit-stat-value` (a tile in `.orbit-grid`);
  `.orbit-badge` (also `.secondary`, `.destructive`) for a count
- `.orbit-button`, `.orbit-button.secondary`, `.orbit-button.destructive` (44 px high)
- `.orbit-input` (input, select, textarea); `.orbit-search` on `<input type="search">`
- On `<input type="checkbox">`: `.orbit-checkbox` (round iOS checkmark) or `.orbit-switch` (iOS switch). Put
  it, like a range slider, in a `label.orbit-row` so the whole row is the touch target
- `.orbit-segmented`: buttons (the selected one `aria-pressed="true"`) or labels holding a radio
- `<dialog class="orbit-sheet">`, opened with `showModal()`: a bottom sheet
- `.orbit-empty` (centered hint, optional `<strong>` title), `.orbit-loading` (pulsing placeholder)
- `.orbit-safe`, `.orbit-safe-top`, `.orbit-safe-bottom`: safe-area padding for fixed or full-bleed parts

Rules:

- No website chrome: no logo header, nav bar, footer, hero or "Welcome to …"; Orbit already shows the
  app's name, so start with the content.
- Native patterns: grouped lists under section headers, actions as visible buttons (no swipe, no hover-only
  UI), a sheet or a subpage for adding and details.
- Text 13 px or larger, touch targets 44 px, colors only from `--orbit-*` (light and dark).
- Text in the language of the user's request; dates and numbers in the device locale: `toLocaleString(undefined, …)`,
  `new Intl.DateTimeFormat(undefined, …)`, never a fixed locale such as `"de-DE"`.
- A loading state, an empty state and a calm hint when access is denied or a source is unavailable.

### Where the data comes from

In this order:

1. `orbit.data`: the owner's reminders and calendars on the iPhone.
2. `orbit.executor`: the owner's connected services (mail, GitHub, notes, weather …). While you build, find
   the tools with Executor's `search` and read their inputs with `describe`; never guess a path or an input
   name. Hard-code the paths you found and handle `unavailable` (not connected, tool failed) with a hint.
   Looking up tools reads no user data; do not call them to look at the owner's real data.
3. `localStorage` / IndexedDB: only for the app's own entries and settings.
4. `fetch` from a public https API: only for what neither `orbit.data` nor `orbit.executor` covers.

Never ship invented, sample or hard-coded "real" data (made-up names, dates, amounts) in the page; sample
data lives only in the harness mock. If the app needs a source none of these has (location, contacts,
logging to Health, a service that is not connected), do not fake it: build what works, show a calm hint where the
data would be, and name the missing source in your report.

### iPhone and the unfolded iPhone Duo

The same page runs on the phone (393 px wide) and unfolded on the Duo (about 1000×700 or 700×1000) with a
system column on the right. Orbit pads `<body>` by `--orbit-safe-top/right/bottom/left`, which cover its
floating bar and that column: keep that padding when you style `body`. Nothing scrolls sideways. One column
on the phone; unfolded, use the width instead of a stretched phone column. `<html>` gets the class
`orbit-wide` from 600 px content width and `--orbit-content-width` in px; prefer the kit's layouts to your
own breakpoints.

```html
<!-- List/detail: side by side when wide; on the phone a row opens the detail as a subpage. -->
<main class="orbit-page wide"><div class="orbit-split">
  <section><h2 class="orbit-section-header">Projekte</h2><div class="orbit-list" id="list"></div></section>
  <section id="detail"></section>
</div></main>
<!-- Dashboard: tiles that wrap, groups in columns. -->
<main class="orbit-page wide"><div class="orbit-grid">
  <div class="orbit-stat"><span class="orbit-stat-label">Offen</span><span class="orbit-stat-value" id="open">–</span></div>
</div><div class="orbit-columns"><section>…</section><section>…</section></div></main>
<!-- Form in a sheet: rows with fields, the action last and visible above the keyboard. -->
<dialog class="orbit-sheet" id="add"><form method="dialog" class="orbit-stack">
  <div class="orbit-list"><label class="orbit-row">Titel <input class="orbit-input" name="title" required></label></div>
  <button class="orbit-button">Add</button>
</form></dialog>
```

Subpages: `history.pushState({ id }, "")` when one opens and render from `event.state` on `popstate`;
Orbit's Back then steps back inside the page instead of closing the app. With the keyboard open a
`position: fixed` bottom bar ends up under it: keep the action in the form or sheet, or make it
`position: sticky; bottom: 0` inside the scrolling content.

### Orbit checks the design

`tools.orbit.validate` returns `designIssues` next to the validity issues, the same check Orbit's own
generator runs. They never make a package invalid. Fix every `error` (today: text below 11 px).
`warning`s mean the page looks less native: an own viewport tag, website chrome, other fonts, hard-coded
colors, `:hover` without `:active`, hover-only content, widths over the phone's, a fixed locale, hard-coded
records without an `orbit.data` / `orbit.executor` call, `fetch` to an external API. Fix them unless the
app really needs it (a game's own palette, a deliberate scroller) and say why in your report.

### Reference and checklist

A compact reference, after the bundled Agenda app (the recipe `recipes/agenda.json`):

```html
<h1 class="orbit-title">Today</h1>
<h2 class="orbit-section-header">Reminders</h2>
<div class="orbit-list" id="reminders"><p class="orbit-row orbit-loading">Loading …</p></div>
<script>
  const list = document.getElementById("reminders");
  const el = (tag, className, text) => Object.assign(document.createElement(tag), { className, textContent: text ?? "" });
  function row(item) {
    const label = el("label", "orbit-row"), body = el("span", "orbit-row-body");
    const box = Object.assign(el("input", "orbit-checkbox"), { type: "checkbox" });
    body.append(el("span", "orbit-row-title", item.title));
    if (item.due) body.append(el("span", "orbit-row-detail", new Date(item.due).toLocaleString(undefined, { weekday: "short", hour: "2-digit", minute: "2-digit" })));
    box.addEventListener("change", () => orbit.reminders.complete(item.id, box.checked).catch(() => { box.checked = !box.checked; }));
    label.append(box, body);
    return label;
  }
  async function load() {
    try {
      const data = await orbit.data.get({ source: "reminders" });
      list.replaceChildren(...(data.items.length ? data.items.map(row)
        : [el("div", "orbit-empty", data.access === "denied" ? "Allow Orbit access in Settings." : "All done.")]));
    } catch { list.replaceChildren(el("div", "orbit-empty", "Not reachable right now.")); }
  }
  load(); orbit.data.subscribe(load);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) load(); });
</script>
```

**Design checklist, before you test and publish:**

- [ ] No logo header, footer, welcome text or viewport tag of your own; content starts at the top.
- [ ] Semantic HTML and kit classes; page CSS only for the rest, colors only from `--orbit-*`.
- [ ] One column at 393 px, the width used on the unfolded Duo; nothing scrolls sideways, touch targets
      44 px, text 13 px or larger.
- [ ] Data from `orbit.data`, then `orbit.executor`; storage only for the app's own entries; nothing invented.
- [ ] Loading, empty, denied and error states in the language of the user's request; dates and numbers in the device locale.
- [ ] Every action is a visible button or control; nothing depends on hover or swipe.
- [ ] Boot JS and CSS inline or in `ui/public/` (offline rule). No design errors from `validate`; the harness passes all five runs and the screenshots look right.

The bridge (bridgeVersion 1, full types in `docs/orbit.d.ts` of github.com/hrudek/orbit):

```ts
orbit.bridgeVersion            // 1
orbit.app                      // { id, name, tint }
orbit.theme                    // { dark, tint, colors: { background, surface, text, secondary, tint }, radius, fontSize, css }
window.addEventListener("orbit-theme", e => …)        // theme changed, e.detail is the new theme

await orbit.data.get({ source: "calendar", from?, to?, calendar? })
// → { source, access: "granted" | "denied", today: { count, remaining }, tomorrow: { count },
//     busyUntil, freeUntil, events: [{ id, title, start, end, allDay, location, notes, calendar, color, recurring }],
//     calendars: [{ title, color, default }] }   (default range: today and the next 6 days)
await orbit.data.get({ source: "reminders", includeCompleted?, list? })
// → { source, access, counts: { open, today, overdue },
//     items: [{ id, title, notes, due, dueHasTime, priority, list, color, completed, completedAt }],
//     lists: [{ title, color, default }] }
await orbit.data.get({ source: "health", keys: ["health.steps.today", "health.sleep.asleep"] })   // 1–24 keys
// → { source, access: "requested" | "notRequested" | "unavailable",
//     values: { [key]: { value, text, updatedAt } | null } }   (null: no data or not shared)
// Keys are Orbit's data keys (docs/data-bindings.json): health.steps.today/goal/progress, health.sleep.*,
// health.activity.*, health.workout.*, health.<type>.<aggregation> (health.heartRate.latest,
// health.bodyMass.latest, health.activeEnergyBurned.today …). value is in the base unit (m, kcal, kg,
// seconds for durations, 0–1 for percentages) or an RFC 3339 date; text is formatted for display.
await orbit.health.requestAccess()   // → { access }; iOS's Health sheet. Call it from a button on "notRequested".
const unsubscribe = orbit.data.subscribe(() => reload())   // reminders, calendars or Health values changed

await orbit.reminders.create({ title, notes?, due?, list?, priority? })
await orbit.reminders.update(id, patch)       // null clears notes or due
await orbit.reminders.complete(id, done = true)
await orbit.reminders.delete(id)              // asks the user first; rejects with code "cancelled" on no
await orbit.calendar.create({ title, start, end?, allDay?, location?, notes?, calendar? })
await orbit.calendar.update(id, patch)
await orbit.calendar.delete(id)               // asks first, like reminders
orbit.haptic(style = "success")               // light, medium, heavy, selection, success, warning, error
orbit.close()                                 // closes the app

// Executor: every app tool the user has in Executor (Gmail, GitHub, weather, notes …), through Orbit's sign-in.
await orbit.executor.search({ query?, namespace?, limit?, offset? })   // → Executor's search result: tool paths and input types
await orbit.executor.describe({ paths: ["tools.gmail.listMessages"] }) // → full signatures; never guess input names
await orbit.executor.call({ path: "tools.gmail.listMessages", input: { maxResults: 5 } })  // → the tool's plain value
```

`orbit.executor.call` runs one tool and resolves to its value. When Executor pauses the call for
approval, Orbit asks the user; a decline rejects with `cancelled`. Not connected to Executor, or the
tool failed: `unavailable` with Executor's message. Find the paths with `tools.search` while you
build, hard-code them in the page, and show a friendly error state for `unavailable`. A page may also find
tools at run time with `orbit.executor.search`, whose result lists them as `items[].path`.

Dates come back as RFC 3339 strings with the phone's offset; pass them to `new Date()`. Send RFC 3339
(`toISOString()`) or `"YYYY-MM-DD"` for a whole day. A rejected call is an `Error` with `code`:
`permission_denied`, `not_found`, `invalid_params`, `rate_limited`, `unavailable` or `cancelled`. With
access denied, counts are `null` and lists empty: show a friendly empty state, never a blank page.
In the harness, `window.__orbitMock.executor[path] = value` answers `orbit.executor.call` for that path;
other paths reject with `unavailable`.

Health is read-only: logging to Health stays a native action of layout apps. There is no bridge for
contacts, location or notifications in web apps yet. An app that needs them is an Orbit change: say so
in your report. In the harness, `window.__orbitMock.health[key] = value` sets a Health value (a number,
or an RFC 3339 string for a date); `setAccess("health", "notRequested")` tests the request button.

## 4. Test with the harness

Keep the package in `apps/<name>/app/` and the two files below in `apps/<name>/`, next to it, so they are
never deployed. `harness.mjs` puts a mock `window.orbit` with sample data in front of your page (the way
Orbit injects the real one), writes `test.html` and, when Playwright can start Chromium, opens it headless
five times: the iPhone at 393×852 in light and dark mode and offline, and the unfolded iPhone Duo at
1000×700 and 700×1000 with `--orbit-safe-right: 56px` for its system column on the right. The page is served as
`http://orbit.test/` and every file in `ui/public/` under the same absolute path as on the phone
(`/app.js`); other requests to that host get a 404, like on the phone. Each run saves
`screenshot-<run>.png` and fails on a page error or `console.error`, an empty page, sideways
scrolling, visible text under 13 px (SVG text is not measured) and touch targets under 44×44 px (a control
counts with its label, so a checkbox in a `label.orbit-row` passes; links inside running text are skipped). `checks.js` is where your app's own
checks go. Exit code 0 means passed, 1 failed, 2 not run in a browser.

```sh
cd apps/<name>
node harness.mjs app                    # builds test.html, runs it when a browser is available
```

If it prints `NOT TESTED` (Playwright missing or Chromium not starting), try
`npm i -D playwright && npx playwright install chromium` in the workspace once (or use a Chromium already on
the machine). `NOT TESTED` is not a pass: if no headless browser can run, at least run
`tools.orbit.validate`, and say in your report that the page never ran in a browser.

Look at the screenshots. Test the flows the request asks for in `checks.js` (tap through screens, add
and remove items, check a game's rules); the mock records every write in `window.__orbitMock.writes`.
The fifth run, `phone-offline`, blocks every request outside `http://orbit.test/` the way airplane mode
does: the page must still start and show a calm hint where online data would be. A request for a package
file that does not exist fails every run.

A package without `web` (a formatVersion 1 layout or a widget-only item) has no page: the harness checks
`orbit.json`, prints `NO PAGE` and exits 0 without a browser. Check such a package with `tools.orbit.validate`
and its widgets with the [widget build loop](#build-loop-mandatory).

`harness.mjs`:

```js
// Orbit app test harness: mock window.orbit with sample data, no real user data.
// Usage: node harness.mjs <package folder> [--no-browser]. Exit 0: passed, 1: failed, 2: not run in a browser.
// Serves the page at http://orbit.test/ and ui/public/<path> at /<path>, as the phone does.
import { readFileSync, writeFileSync, existsSync, statSync } from "node:fs";
import { dirname, extname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const appDir = resolve(process.argv[2] ?? "app");
const noBrowser = process.argv.includes("--no-browser");
const out = dirname(fileURLToPath(import.meta.url));
const orbitFile = JSON.parse(readFileSync(join(appDir, "orbit.json"), "utf8"));
const manifest = orbitFile.manifest ?? {};
const pagePath = join(appDir, "ui", "index.html");
const html = existsSync(pagePath) ? readFileSync(pagePath, "utf8") : "";
const problems = [];
if (orbitFile.package?.formatVersion !== 1) problems.push("orbit.json: package.formatVersion must be 1");
if ("id" in manifest || "html" in (manifest.web ?? {})) problems.push("orbit.json: the manifest has no id and no web.html");
if (manifest.web === undefined) {
  if (existsSync(pagePath)) problems.push("ui/index.html without manifest.web: add web or remove the page");
  if (problems.length) { console.error("FAIL\n- " + problems.join("\n- ")); process.exit(1); }
  console.log("NO PAGE: a package without manifest.web (formatVersion 1 or widget-only) has nothing to render; check it with tools.orbit.validate.");
  process.exit(0);
}
if (manifest.formatVersion !== 2) problems.push("formatVersion must be 2");
if (manifest.web?.bridgeVersion !== 1) problems.push("web.bridgeVersion must be 1");
if (!/<html|<body/i.test(html)) problems.push("ui/index.html must contain <html or <body");
const bytes = Buffer.byteLength(html, "utf8");
if (bytes > 262144) problems.push(`ui/index.html is ${bytes} bytes; the limit is 262144`);
else if (bytes > 65536) console.warn(`note: ui/index.html is ${bytes} bytes; aim for 65536 or less`);
if (/(src|href)=["']http:\/\//i.test(html)) problems.push("plain http is blocked; use https");
if (/<script\b[^>]*\bsrc=["']https?:/i.test(html) || [...html.matchAll(/<link\b[^>]*>/gi)].some(([tag]) => /rel=["']?stylesheet/i.test(tag) && /href=["']https?:/i.test(tag))) {
  problems.push("offline rule: load scripts and stylesheets from ui/public (/vendor/…), not from the network");
}

const mock = `
(() => {
  const day = (offset, h = 0, m = 0) => { const d = new Date(); d.setHours(h, m, 0, 0); d.setDate(d.getDate() + offset); return d; };
  const iso = (d) => { const p = (n) => String(n).padStart(2, "0"); const o = -d.getTimezoneOffset();
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + "T" + p(d.getHours()) + ":" + p(d.getMinutes()) + ":00" +
      (o >= 0 ? "+" : "-") + p(Math.floor(Math.abs(o) / 60)) + ":" + p(Math.abs(o) % 60); };
  const params = new URLSearchParams(location.search);
  const dark = params.get("dark") === "1", duo = params.get("duo") === "1";
  const colors = dark
    ? { background: "#000000", surface: "#1c1c1e", text: "#ffffff", secondary: "#98989f", tint: "#30b0c7" }
    : { background: "#f2f2f7", surface: "#ffffff", text: "#000000", secondary: "#6c6c70", tint: "#30b0c7" };
  const css = { "--orbit-bg": colors.background, "--orbit-surface": colors.surface, "--orbit-text": colors.text,
    "--orbit-secondary": colors.secondary, "--orbit-tint": colors.tint, "--orbit-radius": "12px", "--orbit-font-size": "17px",
    "--orbit-safe-top": duo ? "24px" : "59px", "--orbit-safe-right": duo ? "56px" : "0px", "--orbit-safe-bottom": duo ? "20px" : "34px", "--orbit-safe-left": "0px" };
  for (const [k, v] of Object.entries(css)) document.documentElement.style.setProperty(k, v);
  document.documentElement.style.background = colors.background;
  const calendars = [{ title: "Personal", color: "#34c759", default: true }, { title: "Work", color: "#007aff", default: false }];
  const lists = [{ title: "Reminders", color: "#ff9500", default: true }, { title: "Groceries", color: "#af52de", default: false }];
  let nextId = 100;
  const events = [
    { id: "e1", title: "Standup", start: iso(day(0, 9)), end: iso(day(0, 9, 15)), allDay: false, location: null, notes: null, calendar: "Work", color: "#007aff", recurring: true },
    { id: "e2", title: "Lunch with Alex", start: iso(day(0, 12, 30)), end: iso(day(0, 13, 30)), allDay: false, location: "Corner Café", notes: null, calendar: "Personal", color: "#34c759", recurring: false },
    { id: "e3", title: "Dentist", start: iso(day(1, 8)), end: iso(day(1, 9)), allDay: false, location: null, notes: "Bring the card", calendar: "Personal", color: "#34c759", recurring: false },
    { id: "e4", title: "Vacation", start: iso(day(3)), end: iso(day(5)), allDay: true, location: null, notes: null, calendar: "Personal", color: "#34c759", recurring: false },
  ];
  const reminders = [
    { id: "r1", title: "Buy milk", notes: null, due: iso(day(0)), dueHasTime: false, priority: 0, list: "Groceries", color: "#af52de", completed: false, completedAt: null },
    { id: "r2", title: "File taxes", notes: "Receipts in the folder", due: iso(day(-1, 18)), dueHasTime: true, priority: 1, list: "Reminders", color: "#ff9500", completed: false, completedAt: null },
    { id: "r3", title: "Water the plants", notes: null, due: null, dueHasTime: null, priority: 0, list: "Reminders", color: "#ff9500", completed: false, completedAt: null },
    { id: "r4", title: "Pick up parcel", notes: null, due: iso(day(-2)), dueHasTime: false, priority: 0, list: "Reminders", color: "#ff9500", completed: true, completedAt: iso(day(-1, 10)) },
  ];
  const health = { "health.steps.today": 6843, "health.steps.goal": 10000, "health.steps.progress": 0.6843, "health.sleep.asleep": 26520, "health.heartRate.latest": 64, "health.restingHeartRate.latest": 56, "health.activeEnergyBurned.today": 412, "health.bodyMass.latest": 72.5 };
  const state = { access: { calendar: "granted", reminders: "granted", health: "requested" }, confirmDeletes: true, writes: [], closed: false, executor: {} };
  const listeners = new Set();
  const changed = () => setTimeout(() => { listeners.forEach((l) => l()); window.dispatchEvent(new Event("orbit-data-changed")); }, 0);
  const fail = (code, message) => { const e = new Error(message); e.code = code; return Promise.reject(e); };
  const clone = (v) => JSON.parse(JSON.stringify(v));
  const isDay = (s) => typeof s === "string" && /^\\d{4}-\\d{2}-\\d{2}$/.test(s);
  const toIso = (s) => (s == null ? s : isDay(s) ? iso(new Date(s + "T00:00:00")) : iso(new Date(s)));
  const startOfToday = day(0), endOfToday = day(1);
  const within = (d, a, b) => new Date(d) >= a && new Date(d) < b;
  const get = (query = {}) => {
    if (query.source === "calendar") {
      if (state.access.calendar !== "granted") return Promise.resolve({ source: "calendar", access: "denied", today: { count: null, remaining: null }, tomorrow: { count: null }, busyUntil: null, freeUntil: null, events: [], calendars: [] });
      const from = query.from ? new Date(query.from) : startOfToday, to = query.to ? new Date(query.to) : day(7);
      const list = events.filter((e) => new Date(e.end) > from && new Date(e.start) < to && (!query.calendar || e.calendar === query.calendar)).sort((a, b) => new Date(a.start) - new Date(b.start));
      const today = events.filter((e) => new Date(e.end) > startOfToday && new Date(e.start) < endOfToday);
      const now = new Date(), current = today.find((e) => !e.allDay && new Date(e.start) <= now && new Date(e.end) > now);
      const next = today.find((e) => !e.allDay && new Date(e.start) > now);
      return Promise.resolve(clone({ source: "calendar", access: "granted", today: { count: today.length, remaining: today.filter((e) => new Date(e.end) > now).length },
        tomorrow: { count: events.filter((e) => new Date(e.end) > endOfToday && new Date(e.start) < day(2)).length },
        busyUntil: current ? current.end : null, freeUntil: !current && next ? next.start : null, events: list, calendars }));
    }
    if (query.source === "reminders") {
      if (state.access.reminders !== "granted") return Promise.resolve({ source: "reminders", access: "denied", counts: { open: null, today: null, overdue: null }, items: [], lists: [] });
      const mine = reminders.filter((r) => !query.list || r.list === query.list);
      const open = mine.filter((r) => !r.completed);
      const due = (r) => (r.due ? new Date(r.due) : new Date(8.64e15));
      const items = open.sort((a, b) => due(a) - due(b)).concat(query.includeCompleted ? mine.filter((r) => r.completed) : []);
      return Promise.resolve(clone({ source: "reminders", access: "granted", counts: { open: open.length,
        today: open.filter((r) => r.due && within(r.due, startOfToday, endOfToday)).length,
        overdue: open.filter((r) => r.due && new Date(r.due) < (r.dueHasTime ? new Date() : startOfToday)).length }, items, lists }));
    }
    if (query.source === "health") {
      const keys = query.keys;
      if (!Array.isArray(keys) || keys.length < 1 || keys.length > 24 || keys.some((k) => typeof k !== "string" || !k.startsWith("health."))) return fail("invalid_params", "data.get: keys must be a list of 1 to 24 Health keys");
      const text = (v) => (typeof v === "number" ? v.toLocaleString(undefined, { maximumFractionDigits: 1 }) : new Date(v).toLocaleString());
      const read = state.access.health === "requested";
      return Promise.resolve({ source: "health", access: state.access.health, values: Object.fromEntries(keys.map((k) => [k,
        read && k in health ? { value: health[k], text: text(health[k]), updatedAt: iso(new Date()) } : null])) });
    }
    return fail("invalid_params", "source must be calendar, reminders or health");
  };
  const confirmDelete = () => (state.confirmDeletes ? Promise.resolve() : fail("cancelled", "The user said no."));
  const record = (kind, payload) => state.writes.push({ kind, ...clone(payload) });
  const remindersApi = {
    create(fields) {
      if (!fields || !fields.title) return fail("invalid_params", "title is required");
      const list = lists.find((l) => l.title === (fields.list ?? "Reminders"));
      if (!list) return fail("not_found", "no such list");
      const r = { id: "r" + nextId++, title: fields.title, notes: fields.notes ?? null, due: toIso(fields.due ?? null),
        dueHasTime: fields.due ? !isDay(fields.due) : null, priority: fields.priority ?? 0, list: list.title, color: list.color,
        completed: !!fields.completed, completedAt: fields.completed ? iso(new Date()) : null };
      reminders.push(r); record("reminders.create", fields); changed(); return Promise.resolve(clone(r));
    },
    update(id, patch = {}) {
      const r = reminders.find((x) => x.id === id);
      if (!r) return fail("not_found", "no such reminder");
      for (const k of ["title", "notes", "priority"]) if (k in patch) r[k] = patch[k];
      if ("due" in patch) { r.due = toIso(patch.due); r.dueHasTime = patch.due == null ? null : !isDay(patch.due); }
      if ("list" in patch) { const l = lists.find((x) => x.title === patch.list); if (!l) return fail("not_found", "no such list"); r.list = l.title; r.color = l.color; }
      if ("completed" in patch) { r.completed = !!patch.completed; r.completedAt = r.completed ? iso(new Date()) : null; }
      record("reminders.update", { id, ...patch }); changed(); return Promise.resolve(clone(r));
    },
    complete(id, done = true) { return remindersApi.update(id, { completed: done }); },
    delete(id) {
      const i = reminders.findIndex((x) => x.id === id);
      if (i < 0) return fail("not_found", "no such reminder");
      return confirmDelete().then(() => { reminders.splice(i, 1); record("reminders.delete", { id }); changed(); return { deleted: true, id }; });
    },
  };
  const calendarApi = {
    create(fields) {
      if (!fields || !fields.title || !fields.start) return fail("invalid_params", "title and start are required");
      const cal = calendars.find((c) => c.title === (fields.calendar ?? "Personal"));
      if (!cal) return fail("not_found", "no such calendar");
      const allDay = fields.allDay ?? isDay(fields.start);
      const start = new Date(isDay(fields.start) ? fields.start + "T00:00:00" : fields.start);
      const end = fields.end ? new Date(isDay(fields.end) ? fields.end + "T00:00:00" : fields.end) : new Date(start.getTime() + (allDay ? 864e5 : 36e5));
      const e = { id: "e" + nextId++, title: fields.title, start: iso(start), end: iso(end), allDay, location: fields.location ?? null,
        notes: fields.notes ?? null, calendar: cal.title, color: cal.color, recurring: false };
      events.push(e); record("calendar.create", fields); changed(); return Promise.resolve(clone(e));
    },
    update(id, patch = {}) {
      const e = events.find((x) => x.id === id);
      if (!e) return fail("not_found", "no such event");
      const length = new Date(e.end) - new Date(e.start);
      for (const k of ["title", "location", "notes", "allDay"]) if (k in patch) e[k] = patch[k];
      if ("start" in patch) { e.start = toIso(patch.start); if (!("end" in patch)) e.end = iso(new Date(new Date(e.start).getTime() + length)); }
      if ("end" in patch) e.end = toIso(patch.end);
      if ("calendar" in patch) { const c = calendars.find((x) => x.title === patch.calendar); if (!c) return fail("not_found", "no such calendar"); e.calendar = c.title; e.color = c.color; }
      record("calendar.update", { id, ...patch }); changed(); return Promise.resolve(clone(e));
    },
    delete(id) {
      const i = events.findIndex((x) => x.id === id);
      if (i < 0) return fail("not_found", "no such event");
      return confirmDelete().then(() => { events.splice(i, 1); record("calendar.delete", { id }); changed(); return { deleted: true, id }; });
    },
  };
  const theme = { dark, tint: colors.tint, colors, radius: 12, fontSize: 17, css };
  const executorApi = {
    call({ path, input = {} } = {}) {
      if (!(path in state.executor)) return fail("unavailable", "no mock result for " + path);
      record("executor.call", { path, input });
      return Promise.resolve(state.executor[path]);
    },
    search: () => Promise.resolve({ items: Object.keys(state.executor).map((path) => ({ path })) }),
    describe: ({ paths = [] } = {}) => Promise.resolve({ items: paths.map((path) => ({ path })) }),
  };
  const healthApi = { requestAccess() { if (state.access.health === "notRequested") { state.access.health = "requested"; changed(); } return Promise.resolve({ access: state.access.health }); } };
  window.__orbitMock = { state, events, reminders, health, executor: state.executor, writes: state.writes, setAccess: (source, value) => { state.access[source] = value; changed(); } };
  Object.defineProperty(window, "orbit", { value: Object.freeze({
    bridgeVersion: 1, app: { id: "test", name: ${JSON.stringify(manifest.name ?? "Test")}, tint: colors.tint },
    theme, data: { get, subscribe(listener) { listeners.add(listener); return () => listeners.delete(listener); } },
    reminders: remindersApi, calendar: calendarApi, health: healthApi, executor: executorApi, haptic() {}, close() { state.closed = true; },
  }) });
})();`;
// Orbit injects these into every page (Orbit/WebRuntime/WebAppDocument.swift); keep them in step.
const system = `<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover"><style id="orbit-system">html{-webkit-text-size-adjust:100%!important;text-size-adjust:100%!important;touch-action:manipulation}*,*::before,*::after{-webkit-tap-highlight-color:transparent!important;-webkit-touch-callout:none!important;-webkit-user-select:none!important;user-select:none!important}img:not([draggable=true]),a:not([draggable=true]){-webkit-user-drag:none}input,textarea,select,[contenteditable],[contenteditable] *{-webkit-user-select:text!important;user-select:text!important;-webkit-touch-callout:default!important}</style>`;
const base = manifest.web?.baseStyle === false ? "" : `<style id="orbit-base">:where(*,*::before,*::after){box-sizing:border-box}:where(html){background:transparent;color:var(--orbit-text);font-size:var(--orbit-font-size,17px);accent-color:var(--orbit-tint)}:where(body){margin:0;padding:calc(var(--orbit-safe-top,0px) + 12px) calc(var(--orbit-safe-right,0px) + 16px) calc(var(--orbit-safe-bottom,0px) + 16px) calc(var(--orbit-safe-left,0px) + 16px)}:where(a){color:var(--orbit-tint)}:where(h1){font-size:2em;font-weight:700;letter-spacing:-0.02em;margin:0.1em 0 0.4em}:where(h2){font-size:1.3em;font-weight:700;letter-spacing:-0.01em;margin:1.1em 0 0.4em}:where(h3){font-size:1em;font-weight:600;margin:1em 0 0.3em}:where(img,video){max-width:100%}:where(img:not([height]),video:not([height])){height:auto}:where(hr){height:0.5px;margin:16px 0;border:0;background:var(--orbit-separator)}:where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class])){margin:0 0 1em;padding:0;overflow:hidden;background:var(--orbit-surface);border-radius:var(--orbit-radius)}:where(body,main,section,article,.orbit-page)>:where(ul:not([class])){list-style:none}:where(body,main,section,article,.orbit-page)>:where(ol:not([class])){list-style:decimal inside}:where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class]))>:where(li){min-height:44px;padding:11px 16px}:where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class]))>:where(li+li){box-shadow:inset 0 0.5px 0 var(--orbit-separator)}:where(button){padding:11px 14px;border:0;border-radius:var(--orbit-radius);font:inherit;color:var(--orbit-tint);background:var(--orbit-surface);transition:opacity .15s}:where(button:active){opacity:.6}:where(button:disabled){opacity:.4}:where(:focus-visible){outline:2px solid var(--orbit-tint);outline-offset:2px}:where(input:not([type=checkbox],[type=radio],[type=range],[type=color],[type=file],[type=hidden],[type=button],[type=submit],[type=reset],[type=image]),select,textarea){-webkit-appearance:none;appearance:none;max-width:100%;padding:11px 14px;border:0;border-radius:var(--orbit-radius);background-color:var(--orbit-surface);color:var(--orbit-text);font:inherit;font-size:max(16px,1em)}:where(body,main,section,article,form,fieldset,.orbit-page,.orbit-stack,.orbit-card)>:where(input:not([size],[type=checkbox],[type=radio],[type=color],[type=file],[type=hidden],[type=button],[type=submit],[type=reset],[type=image]),select,textarea:not([cols])):where(:not(:has(+button,+input[type=submit],+input[type=button]))){display:block;width:100%}:where(body,main,section,article,form,fieldset,.orbit-page,.orbit-card)>:where(input,select,textarea)+:where(input,select,textarea){margin-top:12px}:where(.orbit-card) :where(input:not([type=checkbox],[type=radio],[type=range],[type=color],[type=file],[type=hidden],[type=button],[type=submit],[type=reset],[type=image]),select,textarea){background-color:var(--orbit-bg)}:where(input:focus-visible,select:focus-visible,textarea:focus-visible){outline-offset:-2px}:where(input,textarea)::placeholder{color:var(--orbit-secondary)}:where(input)::-webkit-date-and-time-value{text-align:left}:where(select){padding-right:36px;background-repeat:no-repeat;background-position:right 14px center;background-size:10px 16px;background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 16' fill='transparent' stroke='%238e8e93' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M2 6l3-3 3 3M2 10l3 3 3-3'/%3E%3C/svg%3E")}:where(textarea){resize:vertical;line-height:1.35}:where(input[type=range]){margin:0}:where(progress){-webkit-appearance:none;appearance:none;display:block;width:100%;height:4px;border:0;border-radius:2px;overflow:hidden;background:var(--orbit-fill)}:where(progress)::-webkit-progress-bar{background:var(--orbit-fill)}:where(progress)::-webkit-progress-value{background:var(--orbit-tint);border-radius:2px}:where(details:not([class])){margin:0 0 1em;padding:0 16px;background:var(--orbit-surface);border-radius:var(--orbit-radius)}:where(details:not([class])[open]){padding-bottom:12px}:where(details:not([class])>summary:not([class])){min-height:44px;padding:11px 0;font-weight:500}:where(details:not([class])>summary:not([class]))::marker{color:var(--orbit-secondary)}:where(details:not([class])>summary:not([class]))::-webkit-details-marker{color:var(--orbit-secondary)}:where(dialog){width:min(calc(100% - 32px),30rem);max-height:calc(100% - var(--orbit-safe-top,0px) - var(--orbit-safe-bottom,0px) - 32px);padding:20px;border:0;border-radius:calc(var(--orbit-radius) + 6px);background:var(--orbit-surface);color:var(--orbit-text);box-shadow:0 10px 40px rgba(0,0,0,.25)}:where(dialog)::backdrop{background:rgba(0,0,0,.35)}</style>`;
const kit = `<style id="orbit-kit">:where(.orbit-list,.orbit-row,.orbit-card,.orbit-button,.orbit-input,.orbit-checkbox,.orbit-switch,.orbit-segmented,.orbit-search,.orbit-stat,.orbit-page){box-sizing:border-box}:where(:root){--orbit-tint:#007aff;--orbit-bg:light-dark(#f2f2f7,#000);--orbit-surface:light-dark(#fff,#1c1c1e);--orbit-text:light-dark(#000,#fff);--orbit-secondary:light-dark(#6c6c70,#98989f);--orbit-radius:12px;--orbit-separator:color-mix(in srgb,var(--orbit-secondary) 28%,transparent);--orbit-fill:color-mix(in srgb,var(--orbit-secondary) 16%,transparent);--orbit-destructive:light-dark(#ff3b30,#ff453a);--orbit-content-width:100vw;color-scheme:light dark;font-family:-apple-system,system-ui,"SF Pro Text","Helvetica Neue",sans-serif;line-height:1.3}:where(.orbit-safe){padding:var(--orbit-safe-top,0px) var(--orbit-safe-right,0px) var(--orbit-safe-bottom,0px) var(--orbit-safe-left,0px)}:where(.orbit-safe-top){padding-top:var(--orbit-safe-top,0px)}:where(.orbit-safe-bottom){padding-bottom:var(--orbit-safe-bottom,0px)}:where(.orbit-page){width:100%;max-width:42rem;margin-inline:auto;container-type:inline-size}:where(.orbit-page.wide){max-width:72rem}:where(.orbit-columns){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,17rem),1fr));gap:16px;align-items:start}:where(.orbit-split){display:grid;gap:16px;align-items:start}@container (min-width:40rem){:where(.orbit-split){grid-template-columns:minmax(16rem,2fr) 3fr}}:where(.orbit-stack){display:flex;flex-direction:column;gap:16px}:where(.orbit-title){font-size:2em;font-weight:700;letter-spacing:-0.02em;margin:4px 0 0}:where(.orbit-section-header){font-size:max(13px,0.8em);font-weight:500;text-transform:uppercase;letter-spacing:0.04em;color:var(--orbit-secondary);margin:20px 16px 6px}:where(.orbit-section-footer){font-size:0.8em;color:var(--orbit-secondary);margin:6px 16px 20px}:where(.orbit-list){display:flex;flex-direction:column;background:var(--orbit-surface);border-radius:var(--orbit-radius);overflow:hidden;margin:0;padding:0;list-style:none}:where(.orbit-row){display:flex;align-items:center;gap:12px;min-height:44px;padding:11px 16px;width:100%;margin:0;border:0;border-radius:0;background:transparent;color:inherit;font:inherit;text-align:left}:where(.orbit-row+.orbit-row){box-shadow:inset 0 0.5px 0 var(--orbit-separator)}:where(button.orbit-row:active,a.orbit-row:active,label.orbit-row:active){background:var(--orbit-separator);opacity:1}:where(a.orbit-row){text-decoration:none}:where(.orbit-row-body){flex:1;min-width:0;display:flex;flex-direction:column;gap:2px}:where(.orbit-row-title){overflow-wrap:anywhere}:where(.orbit-row-detail){font-size:0.82em;color:var(--orbit-secondary)}:where(.orbit-row-accessory){color:var(--orbit-secondary);font-size:0.9em;flex:none}:where(.orbit-chevron){flex:none;color:var(--orbit-secondary)}:where(.orbit-chevron)::after{content:"";display:inline-block;width:0.5em;height:0.5em;margin-left:0.4em;border:solid currentColor;border-width:2px 2px 0 0;opacity:.6;transform:rotate(45deg);vertical-align:0.1em}:where(.orbit-card){background:var(--orbit-surface);border-radius:var(--orbit-radius);padding:16px}:where(.orbit-button){display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:44px;padding:0 18px;border:0;border-radius:var(--orbit-radius);font:inherit;font-weight:600;background:var(--orbit-tint);color:#fff;text-decoration:none;transition:opacity .15s}:where(.orbit-button.secondary){background:var(--orbit-surface);color:var(--orbit-tint)}:where(.orbit-button.destructive){background:var(--orbit-surface);color:var(--orbit-destructive)}:where(.orbit-button:active){opacity:.6}:where(.orbit-button:disabled){opacity:.4}:where(.orbit-button:focus-visible,.orbit-stat:focus-visible,.orbit-switch:focus-visible,.orbit-checkbox:focus-visible,.orbit-card:focus-visible){outline:2px solid var(--orbit-tint);outline-offset:2px}:where(.orbit-row:focus-visible,.orbit-segmented>:focus-visible){outline:2px solid var(--orbit-tint);outline-offset:-2px}:where(.orbit-input){display:block;width:100%;min-height:44px;padding:10px 14px;border:0;border-radius:var(--orbit-radius);background:var(--orbit-surface);color:var(--orbit-text);font:inherit;font-size:max(16px,1em)}:where(.orbit-input)::placeholder{color:var(--orbit-secondary)}:where(.orbit-card .orbit-input){background:var(--orbit-bg)}:where(.orbit-input:focus){outline:2px solid var(--orbit-tint);outline-offset:-2px}:where(.orbit-search){-webkit-appearance:none;appearance:none;display:block;width:100%;min-height:44px;padding:10px 14px 10px 2.4em;border:0;border-radius:999px;color:var(--orbit-text);font:inherit;font-size:max(16px,1em);background:var(--orbit-fill) no-repeat 0.85em center/1.1em;background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='transparent' stroke='%238e8e93' stroke-width='2' stroke-linecap='round'%3E%3Ccircle cx='7' cy='7' r='5'/%3E%3Cpath d='M11 11l3.5 3.5'/%3E%3C/svg%3E")}:where(.orbit-search)::placeholder{color:var(--orbit-secondary)}:where(.orbit-search)::-webkit-search-decoration{display:none}:where(.orbit-search:focus){outline:2px solid var(--orbit-tint);outline-offset:-2px}:where(.orbit-checkbox){-webkit-appearance:none;appearance:none;flex:none;width:24px;height:24px;margin:0;border-radius:50%;border:2px solid var(--orbit-separator);background:transparent center/14px no-repeat;transition:background-color .15s}:where(.orbit-checkbox:checked){border-color:var(--orbit-tint);background-color:var(--orbit-tint);background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 14 14'%3E%3Cpath d='M2.5 7.5l3 3 6-7' fill='transparent' stroke='white' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E")}:where(.orbit-switch){-webkit-appearance:none;appearance:none;flex:none;width:51px;height:31px;margin:0;border:0;border-radius:16px;background:light-dark(#e9e9ea,#39393d) no-repeat left center/31px 31px;background-image:radial-gradient(circle,#fff 0 12.5px,rgba(0,0,0,.14) 13px,transparent 15px);transition:background-color .2s,background-position .2s}:where(.orbit-switch:checked){background-color:light-dark(#34c759,#30d158);background-position:right center}:where(.orbit-switch:disabled){opacity:.4}:where(.orbit-segmented){display:flex;gap:2px;padding:2px;border-radius:999px;background:var(--orbit-fill)}:where(.orbit-segmented>*){position:relative;flex:1 1 0;min-width:0;display:flex;align-items:center;justify-content:center;min-height:44px;margin:0;padding:0 12px;border:0;border-radius:999px;background:transparent;color:var(--orbit-text);font:inherit;font-size:0.9em;font-weight:500;text-align:center;opacity:1;transition:background-color .2s}:where(.orbit-segmented input){position:absolute;width:0;height:0;margin:0;opacity:0;pointer-events:none}:where(.orbit-segmented>:is([aria-pressed=true],[aria-selected=true],[aria-checked=true],.selected,:has(input:checked))){background:light-dark(#fff,#636366);box-shadow:0 1px 4px rgba(0,0,0,.12);font-weight:600}:where(.orbit-segmented>:active){opacity:.6}:where(.orbit-grid){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,9.5rem),1fr));gap:12px}:where(.orbit-stat){display:flex;flex-direction:column;gap:4px;min-width:0;padding:14px 16px;border:0;border-radius:var(--orbit-radius);background:var(--orbit-surface);color:inherit;font:inherit;text-align:left;text-decoration:none}:where(.orbit-stat-value){font-size:1.75em;font-weight:700;line-height:1.1;font-variant-numeric:tabular-nums;overflow-wrap:anywhere}:where(.orbit-stat-label){font-size:0.82em;font-weight:500;color:var(--orbit-secondary)}:where(button.orbit-stat:active,a.orbit-stat:active,button.orbit-card:active,a.orbit-card:active){opacity:.6}:where(.orbit-badge){display:inline-flex;align-items:center;justify-content:center;flex:none;min-width:1.6em;height:1.6em;padding:0 0.5em;border-radius:999px;background:var(--orbit-tint);color:#fff;font-size:max(13px,0.8em);font-weight:600;line-height:1;font-variant-numeric:tabular-nums}:where(.orbit-badge.secondary){background:var(--orbit-fill);color:var(--orbit-secondary)}:where(.orbit-badge.destructive){background:var(--orbit-destructive)}:where(dialog.orbit-sheet){width:auto;max-width:none;max-height:calc(100% - var(--orbit-safe-top,0px) - 12px);margin:auto max(var(--orbit-safe-right,0px),calc((100% - 40rem)/2)) 0 max(var(--orbit-safe-left,0px),calc((100% - 40rem)/2));padding:20px 16px calc(var(--orbit-safe-bottom,0px) + 20px);border:0;border-radius:calc(var(--orbit-radius) + 10px) calc(var(--orbit-radius) + 10px) 0 0;background:var(--orbit-surface);color:var(--orbit-text)}:where(dialog.orbit-sheet[open]){animation:orbit-sheet-in .3s cubic-bezier(.2,.8,.2,1)}:where(.orbit-empty){display:flex;flex-direction:column;align-items:center;gap:6px;padding:48px 24px;text-align:center;color:var(--orbit-secondary)}:where(.orbit-empty strong){color:var(--orbit-text);font-size:1.1em}:where(.orbit-loading){color:var(--orbit-secondary);animation:orbit-pulse 1.2s ease-in-out infinite alternate}@keyframes orbit-pulse{from{opacity:1}to{opacity:.4}}@keyframes orbit-sheet-in{from{transform:translateY(100%)}}@media (prefers-reduced-motion:reduce){:where(*),:where(*)::before,:where(*)::after{transition:none;animation:none}}:where([hidden]:not([hidden=until-found])){display:none}</style>`;
const layout = `(() => {
  "use strict";
  const root = document.documentElement;
  const inset = (name) => parseFloat(getComputedStyle(root).getPropertyValue(name)) || 0;
  const update = () => {
    const width = Math.max(0, Math.round(root.clientWidth - inset("--orbit-safe-left") - inset("--orbit-safe-right")));
    root.style.setProperty("--orbit-content-width", width + "px");
    // A class set while the parser has not reached <html> would replace the page's own class attribute.
    if (document.readyState !== "loading") root.classList.toggle("orbit-wide", width >= 600);
  };
  update();
  for (const type of ["DOMContentLoaded", "resize", "orbit-theme"]) window.addEventListener(type, update);
})();`;
const inject = `<script>${mock}</script><script>${layout}</script>${system}${base}${kit}`;
const page = /<head[^>]*>/i.test(html) ? html.replace(/<head[^>]*>/i, (m) => m + inject)
  : /<html[^>]*>/i.test(html) ? html.replace(/<html[^>]*>/i, (m) => m + "<head>" + inject + "</head>") : inject + html;
writeFileSync(join(out, "test.html"), page);
if (problems.length) { console.error("FAIL\n- " + problems.join("\n- ")); process.exit(1); }
console.log(`wrote test.html (${bytes} bytes of ui/index.html)`);
if (noBrowser) { console.log("NOT TESTED: --no-browser, only the static checks ran."); process.exit(2); }

let chromium;
try { ({ chromium } = await import("playwright")); } catch {
  console.log("NOT TESTED: Playwright is not installed, so the page never ran. Install it (npm i -D playwright && npx playwright install chromium) and run again.");
  process.exit(2);
}
const checksPath = join(out, "checks.js");
const checks = existsSync(checksPath) ? readFileSync(checksPath, "utf8") : "";
let browser;
try { browser = await chromium.launch(); } catch (e) {
  console.log("NOT TESTED: Chromium did not start (" + e.message.split("\n")[0] + "), so the page never ran. Try npx playwright install chromium.");
  process.exit(2);
}
const inspect = () => {
  const problems = [], root = document.documentElement;
  const shown = (el) => { const r = el.getBoundingClientRect(); return el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && !el.closest("details:not([open]) > :not(summary)") && r.width > 1 && r.height > 1; };
  const inline = (el) => el.tagName === "A" && [...el.parentElement.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
  const name = (el) => el.tagName.toLowerCase() + (el.id ? "#" + el.id : "") + (el.className && typeof el.className === "string" ? "." + el.className.trim().split(/\s+/).join(".") : "") + ` "${(el.textContent || el.getAttribute("aria-label") || "").trim().slice(0, 30)}"`;
  if (root.scrollWidth > root.clientWidth + 1) problems.push(`scrolls sideways: ${root.scrollWidth} px wide in a ${root.clientWidth} px viewport`);
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let node; (node = walker.nextNode());) {
    const el = node.parentElement;
    if (!el || !node.textContent.trim() || el.closest("svg,script,style,[aria-hidden=true]") || !shown(el)) continue;
    const size = parseFloat(getComputedStyle(el).fontSize);
    if (size < 13) problems.push(`text at ${size} px (at least 13): ${name(el)}`);
  }
  const controls = "a[href],button,input:not([type=hidden]),select,textarea,summary,[role=button],[role=switch],[role=tab],[onclick]";
  for (const el of document.querySelectorAll(controls)) {
    if (inline(el)) continue;
    const areas = [el, ...(el.labels ?? []), el.closest("label")].filter((x) => x && shown(x)).map((x) => x.getBoundingClientRect());
    if (!areas.length) continue;
    const width = Math.max(...areas.map((r) => r.width)), height = Math.max(...areas.map((r) => r.height));
    if (width < 43.5 || height < 43.5) problems.push(`touch target ${Math.round(width)}×${Math.round(height)} px (at least 44×44): ${name(el)}`);
  }
  return [...new Set(problems)];
};
const runs = [
  { name: "phone-light", width: 393, height: 852, dark: false, duo: false },
  { name: "phone-dark", width: 393, height: 852, dark: true, duo: false },
  { name: "duo-landscape", width: 1000, height: 700, dark: false, duo: true },
  { name: "duo-portrait", width: 700, height: 1000, dark: false, duo: true },
  { name: "phone-offline", width: 393, height: 852, dark: false, duo: false, offline: true },
];
const origin = "http://orbit.test";
const types = { ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".svg": "image/svg+xml", ".html": "text/html", ".txt": "text/plain", ".csv": "text/csv", ".xml": "application/xml" };
const serve = (run) => async (route) => {
  const url = new URL(route.request().url());
  if (url.origin !== origin) return run.offline ? route.abort("internetdisconnected") : route.continue();
  if (url.pathname === "/") return route.fulfill({ body: page, contentType: "text/html; charset=utf-8" });
  const file = join(appDir, "ui", "public", decodeURIComponent(url.pathname));
  const inside = file.startsWith(join(appDir, "ui", "public") + "/");
  if (inside && existsSync(file) && statSync(file).isFile()) {
    return route.fulfill({ path: file, contentType: (types[extname(file).toLowerCase()] ?? "text/plain") + "; charset=utf-8" });
  }
  return route.fulfill({ status: 404, body: "" });
};
let failed = false;
for (const run of runs) {
  const context = await browser.newContext({ viewport: { width: run.width, height: run.height }, deviceScaleFactor: 2, colorScheme: run.dark ? "dark" : "light", hasTouch: true, isMobile: true });
  await context.route("**/*", serve(run));
  const tab = await context.newPage();
  const errors = [];
  tab.on("pageerror", (e) => errors.push("page error: " + e.message));
  tab.on("response", (r) => {
    const url = new URL(r.url());
    if (url.origin === origin && r.status() >= 400) errors.push(`missing package file: ${url.pathname} (${r.status()})`);
  });
  tab.on("console", (m) => {
    // Offline, the browser logs each blocked network request; a missing package file fails through "response" above.
    if (m.type() === "error" && !(run.offline && m.text().startsWith("Failed to load resource"))) errors.push("console.error: " + m.text());
  });
  await tab.goto(origin + `/?dark=${run.dark ? 1 : 0}&duo=${run.duo ? 1 : 0}`);
  await tab.waitForLoadState("networkidle").catch(() => {});
  await tab.waitForTimeout(500);
  const shot = join(out, `screenshot-${run.name}.png`);
  await tab.screenshot({ path: shot, fullPage: true });
  const empty = await tab.evaluate(() => document.body.innerText.trim().length === 0 && !document.querySelector("canvas,svg,img"));
  if (empty) errors.push("the page shows nothing");
  errors.push(...await tab.evaluate(inspect));
  if (checks) {
    try { await new Function("page", "run", "return (async () => {" + checks + "})()")(tab, run); }
    catch (e) { errors.push("check failed: " + e.message); }
  }
  console.log(`${run.name} ${run.width}×${run.height}: ${errors.length ? "FAIL" : "ok"} (${shot})`);
  for (const e of [...new Set(errors)]) console.log("  - " + e);
  failed ||= errors.length > 0;
  await context.close();
}
await browser.close();
process.exit(failed ? 1 : 0);
```

`checks.js` runs once per run with Playwright's `page` and `run` (`{ name, width, height, dark, duo, offline }`); throw
to fail. For example:

```js
await page.getByRole("button", { name: "Add" }).click();
await page.getByRole("textbox").fill("Toothbrush");
await page.keyboard.press("Enter");
if (!(await page.getByText("Toothbrush").isVisible())) throw new Error("new item not shown");
const writes = await page.evaluate(() => window.__orbitMock.writes);
// Denied access must show an empty state, not an error:
await page.evaluate(() => window.__orbitMock.setAccess("reminders", "denied"));
```

`window.__orbitMock` also has `events`, `reminders` and `state.confirmDeletes` (set it to `false` to make
deletes reject with `cancelled`).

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
with the loop below. **Start from the closest [recipe](#recipes)**: complete, checked widgets that ship with
this skill as reference files. Read one before you write JSON and adapt it. Do not deploy a widget you have
not looked at in the preview.

### Build loop (mandatory)

1. **Plan** one idea per family ([Design from a description](#design-from-a-description),
   [What each family shows](#what-each-family-shows)) and write the [height budget](#height-budget) for each
   family down before you write JSON.
2. **Write** the widgets, starting from the closest recipe: read it with
   `skills({ app: "orbit", name: "orbit-app", file: "recipes/weather.json", version, revision })`, passing the
   `version` and `revision` that reading this skill returned ([Recipes](#recipes)). Keep its structure, its
   sizes and its empty states, and change the data keys, labels, colors and icons. Translate every label
   into the language of the request.
3. **Validate:** `tools.orbit.validate({ files })`; fix every issue.
4. **Preview:** `tools.orbit.preview({ files, data, now, locale, device })` returns `{ issues, previews }`,
   one entry per declared family with `family`, `width`, `height`, `image` (a 2× PNG) and `findings`.
   Return the previews from `execute` with each `image` unchanged: Executor shows them to you as images
   (the Executor `code-mode` skill explains how), and **looking at every image there is enough**. You need
   no PNG files; to keep one anyway, decode `image.data` (base64) and write it with your own file tools.
   Run these passes, each one call over all declared families, and fix every finding in each:
   - **Both canvases:** `device: "max"` (the default: 6.7-inch phones) and `device: "standard"` (6.1-inch:
     small 158 × 158, medium 338 × 158, large 338 × 354; Lock Screen sizes stay). Do not check the smaller
     canvas by hand.
   - **Long values:** `data` (key → string, number or `null`) with the longest realistic values in the
     request's language: a long place or event name (`Garmisch-Partenkirchen`), the longest weather condition
     (`Schneeschauer`, `Teils bewölkt`; in English `Partly cloudy`), `-12` degrees, a five-digit step count.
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
Decide these before you write JSON, and start from the closest [recipe](#recipes):

1. **The hero value.** The one thing the owner reads from across the room: the days left, today's date,
   the step count, the temperature. It gets the largest text (34–48 pt, `regular` or rounded `semibold`)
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
3. **The height budget.** Content height is 130 pt for small and medium (138 minus the root's padding)
   and 342 pt for large. Label row 16 + hero 57 (48 pt) + one meta line 16 = 89 leaves 41 pt for the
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

The [advent calendar](#recipes) and the [Kalenderblatt](#recipes) are worked answers to the two example
requests: open them before you design a countdown or a date widget.

### Canvas

Sizes in points; the system adds a 16 pt margin on each side of Home Screen widgets. The preview renders
the large phones by default and the 6.1-inch phones with `device: "standard"`; preview both.

| Family | Large phones | 6.1-inch phones | Content area (large phones) |
|---|---|---|---|
| `systemSmall` | 170 × 170 | 158 × 158 | 138 × 138 |
| `systemMedium` | 364 × 170 | 338 × 158 | 332 × 138 |
| `systemLarge` | 364 × 382 | 338 × 354 | 332 × 350 |
| `accessoryCircular` | 76 × 76 | 72 × 72 | the whole circle, no margin |
| `accessoryRectangular` | 172 × 76 | 160 × 72 | the whole box, no margin |
| `accessoryInline` | one line, at most 19 characters | | |

The recipes add `padding: 4` on the root (20 pt from the edge in all), like Apple's own widgets.

### Height budget

Sum the fixed heights of every row plus every stack spacing; the sum must fit the content height with
slack. A text line is about 1.2 × its size: 11 → 13, 13 → 16, 15 → 18, 17 → 20, 22 → 26, 28 → 34,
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
| Hero number (temperature, count, days) | 28–48 | `regular` (`semibold` with `design: "rounded"` for counts) | text |
| Title, name, place | 15 | `semibold` | text |
| Label, column header, meta | 13 | `semibold` | muted |
| Smallest allowed | 11 | `semibold` | muted |
| Lock Screen rectangular lines | 15 | first line `semibold`, others `regular` | `secondary` for the last |

Never `ultraLight`, `thin` or `light` for heroes: they fade on the Home Screen's tinted and clear styles.
Set `size` explicitly in widgets (fixed points, predictable layout) instead of `style`.

### Alignment and layout rules

- **Pin the root.** The system centers widget content, and `expand: true` centers too. Give the root stack
  `"frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }` and
  `"alignment": "leading"`. Pin a column inside a row the same way with `frame` and `alignment`, never with
  `expand`.
- **One leading edge.** Everything in the left column starts at the same x; do not mix centered and leading
  text in one column.
- **Columns flush left and right.** Repeated columns (hours, days) go in an `hstack` with `spacing: 0` and
  `expand: "horizontal"`, with `{ "type": "spacer", "minLength": 0 }` *between* columns only: none before
  the first and none after the last, so the first column is flush left and the last flush right. Give
  every text in a column `fixedSize: true`; never `expand` a column.
- **Repeated cells reach both edges, their labels do not.** A `repeat` cannot put spacers between its items.
  Give the item `frame: { "maxWidth": "infinity" }` and the cells split the row into equal widths from edge to
  edge, each label centered in its cell. That is flush when each cell has a visible fill (the Kalenderblatt's
  day pills, advent doors). Bare labels then sit half a cell's slack inside the edges: measured 11 pt left
  and 13 pt right for a 7-day strip of 13 pt names in a medium widget. A spacer before the label (`"when": "=index > 0"`) and one
  after it (`"when": "=index < 6"`) inside the item put the ends flush but leave uneven gaps (28 to 39 pt). For bare labels flush left
  and right, write the columns out in an `hstack` with spacers between them, as in the hour strip.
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
- **Spacers yield.** Flexible spacers between content get `layoutPriority: -1`, so content keeps its size:
  a stack sizes the spacer last, and it takes only what the content leaves. Without it a `spacer` in a
  column takes an equal share first and squeezes a name, a label or a hero with `minScale` below its size.
- **Numbers.** `monospacedDigit: true` on every number that changes, so columns and widths stay put.
- **One line.** `lineLimit: 1` on every text, plus `minScale: 0.9` on names and conditions that vary in
  length. Keep `size × minScale ≥ 11` (13 pt → 11.7) and never go below 0.9 for text under 28 pt: below
  that the preview reports `text-scaled` warnings, and at 13 × 0.8 = 10.4 pt `tiny-text`. 11 and 12 pt text
  gets no `minScale`. Only heroes of 28 pt or more may go lower (0.6 for a step count). When a value still
  does not fit at 0.9, restructure: give it its own row, shorten the label beside it, or move detail to a
  larger family. A deliberate two-line title is the only exception to one line.
- **Baselines.** Stacks align frames, not baselines. For a big number next to a small unit, use
  `alignment: "bottom"` and lift the small text by about 0.24 × the difference in drawn size:
  `offset: { "y": -8 }` for 15 pt next to 48 pt.
- **Heroes keep their size.** `number` (and text with `minScale`) also shrinks to fit a short height, down
  to its `minScale` (0.5 for `number`), and a stack squeezes it against a `spacer`. Give the hero
  `layoutPriority: 1` (or `minScale: 1` when it is short) and budget its full height.

### Color rules

- A widget with its own `widgets.background` sets the palette's text color as `color` on the root, and
  every muted text uses the palette's muted color: never rely on `primary` or `secondary` on a custom fill.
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
  sunrise, sunset, rain risk today, rain this hour and the update time (the weather recipe).
- **Lock Screen** (`accessory*`): monochrome. iOS draws it in one tone over the wallpaper: colors turn
  into shades of white and `widgets.background` is not drawn. A stack `background` is drawn, but as a
  white or gray block, so leave backgrounds out; build hierarchy with weight and `secondary`.
  Circular: a `gauge`, or an icon over one short number. Rectangular: up to three lines, first one
  `semibold`. Inline: one short line; only the first SF `symbol` and the text show.

**Missing data:** a template shows a missing value as `–`, so a widget without permission or data
reads "in – Tagen". Plan three empty states, and never let a `–` reach the screen in a sentence or a
row. The only exception is the circular Lock Screen widget, where a lone `–` under the icon is the
placeholder for the number:

- *No permission or no data yet:* give the top-level `switch` a `missing` component that says what to
  do ("Kontakte in Orbit freigeben"), or show a hint with `"when": "=not has('calendar.today.count')"`.
- *Nothing there* (a count of `0`): a case `"0"` with a short message ("Keine Geburtstage in 30 Tagen").
- *Fewer items than rows:* hide each row with `"when": "=has('calendar.next2.title')"`, and an optional
  line such as a location with `"when": "=has('calendar.next.location')"`.
- *Data present or missing, for a whole family:* make the family's root a `zstack` with two children, the
  widget with `"when": "=has('weather.temperature')"` and a hint with `"when": "=not has('weather.temperature')"`
  (example below and in the weather recipe). Use this instead of a `switch` when you only test presence: a
  `switch` needs at least one entry in `cases`, so a switch with only `missing` and `default` is invalid.

The [birthday](#recipes), [agenda](#recipes) and [weather](#recipes) recipes show them.

```json
{ "type": "zstack", "alignment": "topLeading",
  "frame": { "maxWidth": "infinity", "maxHeight": "infinity", "alignment": "topLeading" }, "children": [
  { "type": "vstack", "alignment": "leading", "spacing": 0, "when": "=has('weather.temperature')", "children": [
    { "type": "text", "text": "{location.place}", "size": 15, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 },
    { "type": "text", "text": "{weather.temperature:number}°", "size": 48, "weight": "regular", "lineLimit": 1, "monospacedDigit": true } ] },
  { "type": "vstack", "alignment": "leading", "spacing": 4, "when": "=not has('weather.temperature')", "children": [
    { "type": "text", "text": "Kein Wetter", "size": 15, "weight": "semibold", "lineLimit": 1 },
    { "type": "text", "text": "Standort in Orbit freigeben", "size": 13, "weight": "semibold", "lineLimit": 2, "color": "secondary" } ] } ] }
```

Declare every family the idea suits (Lock Screen too, where a glance is useful); large falls back to
medium and medium to small, so a missing large shows the medium layout stretched.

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
  give it room for three digits (`"when": "=daysUntil(nextDate(12, 24)) >= 100"` on a smaller hero, as the
  advent recipe does) or write the days in a line (`Noch 348 Tage`).
- Repeated cells: a `repeat` draws its `item` `count` times (1 to 60) as a row, a column
  (`"direction": "vertical"`) or a grid (`"columns": 6`, `rowSpacing`); expressions in the item read
  `index` from 0. A grid of 24 doors is `"count": 24, "columns": 6`. The item counts once per cell toward
  the 400 components, so a 6-component cell in a 24-cell grid costs 144; a computed count counts as 60.
  No interactive components inside.
- Week strip from Monday: `"count": 7`, the name `{=weekdayName(index + 1, 'short')}`, the date
  `{=day(addDays(today(), index + 1 - weekday()))}`, today where `index + 1 == weekday()` (`weekday()` is
  1 for Monday to 7 for Sunday).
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
long chains. The [advent calendar](#recipes) and the [Kalenderblatt](#recipes) use all of the above.

### Icons

Use `icon` for glyphs: Orbit's weather glyphs (`weather.partly-day`, …, with role colors) and the
Phosphor set (`footprints`, `drop`, `cake`, `calendar-blank`, `sun-horizon`, `umbrella`, `clock`,
`navigation-arrow`, …; weights `regular`, `fill`, `bold`). Use `weight: "fill"` at small sizes. Use an
SF `symbol` only where only SF Symbols work: `accessoryInline` and a `gauge`'s `symbol`. Weather glyphs
are as large as SF Symbols, so their ink reaches up to a fifth of `size` past each side of their square,
above and below as well as left and right: give them `spacing` 7 beside text at 17 pt, a frame a fifth
taller than `size` (or that much `spacing`) above or below text, and a frame two fifths wider than
`size` at a widget edge.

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
  (they turn into a white block).
- English labels ("High", "Steps") in a German request, or the other way round; recipe labels left
  untranslated.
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
    except a lone placeholder number in `accessoryCircular`?

### Recipes

The recipes are complete widgets that pass `tools.orbit.validate` and every preview pass. They ship with this
skill as reference files: read one with the `skills` tool, passing the `version` and `revision` that reading
this skill returned and the file name from the table:

```
skills({ app: "orbit", name: "orbit-app", file: "recipes/advent-countdown.json", version, revision })
```

Each file is a whole manifest (`dataBindings`, `widgets` with every family). **Start from the closest one**,
keep its structure, sizes, empty states and special days, and change data keys, labels (they are German),
colors and icons. Never start from an empty file when a recipe is close.

| File | Kind | Families |
|---|---|---|
| `recipes/weather.json` | Weather, Catppuccin Mocha, hour strip with sunset column, detail rows in large, empty state with `has()` | small, medium, large, circular, rectangular, inline |
| `recipes/steps-ring.json` | Single stat with progress ring | small, medium, circular gauge, rectangular, inline |
| `recipes/calendar-agenda.json` | List / agenda, Catppuccin Latte; rows hidden with `has()`, empty states without access or events | small, medium, large, rectangular, inline |
| `recipes/birthday-countdown.json` | Countdown with `switch` for today / tomorrow, a `0` case and a `missing` state | small, medium, circular, rectangular, inline |
| `recipes/advent-countdown.json` | Countdown computed from the date, 24-door `repeat` grid with computed colors, after-Christmas and January states | small, medium, circular, rectangular, inline |
| `recipes/kalenderblatt.json` | Date page: week number, week strip from Monday, today on a pill, Sunday red | small, medium, circular, rectangular, inline |
| `recipes/sleep.json` | Sleep duration with average and deep sleep, system colors | small, rectangular, inline |
| `recipes/lock-screen.json` | Lock Screen set: gauge, 3-line event, one-line weather | circular, rectangular, inline |
| `recipes/agenda.json` | Two counts (events, reminders) in system colors | small |
| `recipes/steps.json` | Steps with goal, system colors | small, medium, circular, rectangular, inline |
| `recipes/water.json` | Water today with a gauge | small, circular |

Long values: the recipes fit the longest weather condition, `-12°` and five-digit step counts on both
canvases. Free-form names longer than the row (`Garmisch-Partenkirchen`, a long event title or contact
name) end in "…" at `minScale` 0.9; that is the only accepted truncation.

The weather medium widget, the reference layout. `G(key)` stands for the glyph
`{ "type": "icon", "name": "{key}", "fallback": "weather.cloud", "size": 17, "colors": C }` with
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
    { "type": "spacer", "minLength": 8 },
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
    { "type": "spacer", "minLength": 0 },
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
    { "type": "icon", "name": "{weather.icon}", "fallback": "weather.cloud", "size": 15, "frame": { "width": 21 } },
    { "type": "text", "text": "{location.place}", "size": 15, "weight": "semibold", "lineLimit": 1, "minScale": 0.9 } ] },
  { "type": "text", "text": "{weather.temperature:number}° {weather.condition}", "size": 15, "lineLimit": 1, "minScale": 0.9 },
  { "type": "text", "text": "H: {weather.high:number}° T: {weather.low:number}°", "size": 15, "lineLimit": 1, "monospacedDigit": true, "color": "secondary" } ] }
```

A row with a fixed-width trailing value (large widgets, lists):

```json
{ "type": "hstack", "spacing": 8, "frame": { "height": 30 }, "children": [
  { "type": "icon", "name": "sun-horizon", "weight": "fill", "size": 17, "color": "#FAB387" },
  { "type": "text", "text": "Sonnenuntergang", "size": 15, "weight": "semibold", "lineLimit": 1, "color": "#A6ADC8", "layoutPriority": 1 },
  { "type": "spacer", "minLength": 8 },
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

All fields except `summary`, `state` and `web` are required. `layout` is required for `formatVersion` 1 and optional for 2, which requires `web` unless the item is widget-only (no `web`, no `layout`, at least one widget). In a package, `orbit.json` holds the manifest without `id` and without `web.html`:

- `formatVersion`: `1` (declarative layout), or `2` for a web app (`web` required; not allowed in 1) or a widget-only item (neither `web` nor `layout`).
- `name`: shown in the list, the title bar and the widget picker; the `<Name>` of `Orbit · <Name>`.
- `symbol`: an SF Symbol name, such as `figure.walk`, `sparkles`, `cup.and.saucer`.
- `tint`: a [color](#colors).
- `version`: integer ≥ 1; raise it on every change.
- `summary`: optional, one line.
- `dataBindings`: every data key the layouts read, except `date.now`. `[]` when none. A web page that reads
  calendars or reminders lists `"calendar.today.count"` or `"reminders.open.count"`, so Orbit asks for access.
- `state`: optional, values the app keeps on the phone (see [State and actions](#state-and-actions)).
- `web`: `{ bridgeVersion: 1, actions?, baseStyle? }`, see [3. The page](#3-the-page); the page itself is `ui/index.html`.
- `layout`: the full-screen component. Optional for `formatVersion` 2.
- `widgets`: `{}` or components for `systemSmall`, `systemMedium`, `systemLarge`,
  `accessoryCircular`, `accessoryRectangular`, `accessoryInline`. Large falls back to medium,
  medium to small; lock screen families have no fallback. `accessoryInline` shows one line: the
  first symbol and the text of all `text` and `number` components. `widgets.background` (a
  [fill](#colors)) replaces the default tinted background of the Home Screen families. Or
  `{"wallpaper": true, "dim": 0.2, "fallback": <fill>}` (only `wallpaper` required; `dim` 0 to 0.6)
  makes the widget look transparent: it shows the Home Screen wallpaper behind it once the user has
  calibrated it in Orbit, and `fallback` (or the default background) until then. Use white text on it.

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

| `type` | Fields (required in bold) |
|---|---|
| `vstack`, `hstack`, `zstack` | **`children`**, `spacing` (down to -40), `alignment`, `background` (a fill), `cornerRadius` |
| `text` | **`text`** (a template), `style`, `weight`, `alignment`, `lineLimit`, `size` (6–120 points, overrides `style`), `minScale` (0.3–1), `monospacedDigit`, `design` (`default`, `rounded`, `monospaced`, `serif`) |
| `number` | **`value`** (operand), `format`, `style`, `weight`, `size`, `minScale`, `monospacedDigit`, `design` |
| `ring` | **`value`**, **`goal`** (operands), `lineWidth`, `size` |
| `progress` | **`value`**, **`goal`** |
| `gauge` | **`value`**, **`goal`**, `text`, `symbol`: the lock screen gauge |
| `symbol` | **`name`**, `style`, `size`, `renderingMode`, `colors`, `fallback` |
| `icon` | **`name`**, `weight`, `size` (default 17), `colors` (layer role → color), `fallback` (default `question`) |
| `shape` | **`shape`** (`rectangle`, `roundedRectangle`, `capsule`, `circle`), `fill`, `stroke`, `lineWidth`, `cornerRadius`: fills its space, size it with `frame` |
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
  icon name (role `main`; weights `regular`, `bold`, `fill`), or exactly `{key}`
  for a key marked "icon" (`{weather.icon}`, `{weather.hour1.icon}`). A role without an entry in `colors`
  draws in `color`.
- `switch` reads its value as text (whole numbers without decimals, flags as `1`/`0`) and draws the matching
  case, else `default`, else nothing. While the value has no data (no permission, nothing recorded, `state`
  not set) it draws `missing` instead, if set.
- `repeat` draws `item` once per `index` from 0 to `count` − 1: a row, a column with `"direction": "vertical"`,
  or a grid with `columns` where every cell keeps its place.
- `alignment`: `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`.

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

A component's `color`, a stack's `background` and a shape's `fill` and `stroke` can be computed: an
expression whose value is a color above, `"=index + 1 == weekday() ? '#CBA6F7' : '#1E1E2E'"`. A value that
is no color draws the default. `tint`, gradients, symbol and icon `colors` and `widgets.background` stay fixed.

## Templates

A template is literal text with `{key}` or `{key:format}` placeholders, and `{=expression}` or
`{=expression:format}` for a computed value; `{{` and `}}` are literal braces. Formats: `plain` (default), `number` (`6,843`), `decimal` (`4.2`), `percent` (for 0…1:
`68%`), `time` (`2:05 PM`), `date` (`12/12/2026`), `weekday` (`Saturday`), `duration` (seconds:
`7 hr, 32 min`), `unit` (the key's display in the phone's units: `2.61 mi`, `97.9°F`). Numbers,
dates and units follow the phone's region settings; the examples are for a US region. Use
`unit` for every key with a unit; `number` shows the stored value (meters, kcal).

Write all text in the language of the user's request. When an app needs data no key below provides (calendar, weather,
location, …), it needs native code: say so in your report, naming the source `docs/data-bindings.json`
would need.

## Expressions

An expression computes a value on the phone, offline: after `=` in an operand, a switch `value`, a repeat
`count`, a color and `when` (there the `=` is optional), and as `{=…}` in a template. At most 500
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
  today counts), `daysUntil(d)`, `daysBetween(a, b)`, `addDays(d, n)`.
- Text: `weekdayName(n, style)`, `monthName(n, style)` (`long`, `short`, `narrow`; device language),
  `format(x, 'number')` (any [template format](#templates)), `text(x)`, `pad(n, width)`.
- `has('key')`: whether the key or `state.<name>` has data (true for 0); the key goes into `dataBindings`.

A widget that reads the date redraws at midnight, with `hour()` every hour, with `minute()` every minute.
`tools.orbit.validate` reports unknown functions and keys, wrong kinds and `index` outside a repeat.

## State and actions

`state` declares up to 20 values kept on the phone (not synced): `{"glasses": {"kind": "number",
"initial": 0, "min": 0, "max": 20, "daily": true}}`. Kinds: `number`, `text`, `flag` (reads 1/0),
`list` (reads one item per line, plus `state.<name>.count`). `daily` resets at midnight. Read them
as `state.<name>` in templates and operands; do not list them in `dataBindings`.

`actions` is a list of 1–5 invocations `{"action": "<id>", "params": {…}}`, run in order. A
parameter is a literal, `{"input": "<name>"}` (a `field`, `stepper` or `toggle` with that `name`) or
`{"data": "<key>"}` (a declared data key or `state.<name>`). The phone asks the owner once per
app and category before the first write, asks again before destructive actions, and checks
every range. Prefer a `quickLog` per common amount plus a `health.undoLast` button for logging apps.

## Actions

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
| `system.openURL` | **`url`**: text ≤ 2000, a link. A link starting with https:, http:, mailto:, tel:, sms:, maps: or orbit:. Shortcuts go through system.runShortcut. | Open link |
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
| `weather.hour1.time` | text | – | Current hour without leading zeros, e.g. `6` or `4 PM`. |
| `weather.hour1.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour1.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour1.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour1.condition` | text | – | Its localized condition or sun event. |
| `weather.hour1.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour2.time` | text | – | Column 2 time, e.g. `16` or `4 PM`. Sun events include minutes, e.g. `6:05` or `4:25 PM`. |
| `weather.hour2.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour2.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour2.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour2.condition` | text | – | Its localized condition or sun event. |
| `weather.hour2.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour3.time` | text | – | Column 3 time, e.g. `16` or `4 PM`. Sun events include minutes, e.g. `6:05` or `4:25 PM`. |
| `weather.hour3.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour3.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour3.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour3.condition` | text | – | Its localized condition or sun event. |
| `weather.hour3.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour4.time` | text | – | Column 4 time, e.g. `16` or `4 PM`. Sun events include minutes, e.g. `6:05` or `4:25 PM`. |
| `weather.hour4.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour4.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour4.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour4.condition` | text | – | Its localized condition or sun event. |
| `weather.hour4.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour5.time` | text | – | Column 5 time, e.g. `16` or `4 PM`. Sun events include minutes, e.g. `6:05` or `4:25 PM`. |
| `weather.hour5.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour5.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour5.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour5.condition` | text | – | Its localized condition or sun event. |
| `weather.hour5.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour6.time` | text | – | Column 6 time, e.g. `16` or `4 PM`. Sun events include minutes, e.g. `6:05` or `4:25 PM`. |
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
- Verifiable health records (vaccination certificates): HealthKit hands them out only one at a time through its own sheet, not to a widget.
- Sleep analysis is not a generic category type: the `health.sleep.*` keys above cover it.
<!-- data-keys:end -->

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
