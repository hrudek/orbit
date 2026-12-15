---
name: agent-webapp
description: Build a web app for Orbit as a coding agent (for example a T3 Code thread Orbit started). The formatVersion 2 manifest, the window.orbit bridge, the size limit, a self-contained test harness with a mock bridge and sample data for a headless browser, publishing new apps and edits with tools.orbit.miniapps.put, and how to report back.
---

# Build a web app for Orbit as an agent

Orbit is the owner's iPhone app. When a request is too big for Orbit's in-app generator (several
screens, real logic, external APIs, games, larger CRUD apps), Orbit hands it to a coding agent with
this guide. You write one HTML document, test it against a mock of the phone's bridge, and publish it
through Executor. The phone syncs it on its own and opens it when it arrives.

Rules:

- **Never use live user data.** Test only with the harness's sample data. Do not read the owner's
  calendar, reminders, Health data or other Orbit apps' content to "check" anything.
- **Do not change Orbit itself** from this workspace. If the app needs something the bridge or format
  cannot do (a new data source, a native feature), publish the best version that works now and say
  exactly what Orbit would need in your final message.
- Keep each app in its own folder, `apps/<app-id>/`, with `manifest.json`, the page as `index.html`
  and the harness files. Commit there; there is no remote to push to.

## 1. The manifest

A web app is a manifest with `formatVersion: 2` and `web.html`. The full format is in the `miniapps`
skill (`skills({ app: "orbit", name: "miniapps" })`, sections "Manifest" and "Web apps"). The short form:

```json
{
  "formatVersion": 2,
  "id": "packliste",
  "name": "Packliste",
  "symbol": "suitcase",
  "tint": "teal",
  "version": 1,
  "summary": "Was für die Reise noch fehlt",
  "dataBindings": [],
  "web": { "bridgeVersion": 1, "html": "<!doctype html><html>…</html>" },
  "widgets": {}
}
```

- `id`: `^[a-z0-9][a-z0-9-]{0,63}$`. For a new app pick a short, unused id (`tools.orbit.miniapps.list({})`
  shows the taken ones). For an edit, keep the id you were given.
- `version`: `1` for a new app; for an edit the stored version plus one.
- `symbol`: an SF Symbol name; `tint`: a color from the `miniapps` skill ("Colors").
- `dataBindings`: `[]`, or `"calendar.today.count"` / `"reminders.open.count"` when the page reads calendar
  or reminders, so Orbit asks for access.
- `web.actions`: leave it out; the bridge writes reminders and events directly.
- `widgets`: `{}`. Widgets stay declarative and are not part of an agent-built web app.
- Texts in the app are in the owner's language (German unless the request is in another language).

## 2. The page and the bridge

`web.html` is one complete HTML document (`<html` or `<body>` required). Inline your CSS and JS. It
may load libraries from a CDN over https and `fetch` https APIs (plain http is blocked; relative URLs
load nothing). Each app has its own `localStorage` and IndexedDB, which survive restarts: use them for the
app's own data (lists, scores, settings); where the rest comes from is below.

**Size:** the hard limit is 262144 UTF-8 bytes (256 KB) for `web.html`; aim for 64 KB or less. Load big
libraries from a CDN instead of inlining them.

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

- No website chrome: no logo header, nav bar, footer, hero or "Willkommen bei …"; Orbit already shows the
  app's name, so start with the content.
- Native patterns: grouped lists under section headers, actions as visible buttons (no swipe, no hover-only
  UI), a sheet or a subpage for adding and details.
- Text 13 px or larger, touch targets 44 px, colors only from `--orbit-*` (light and dark).
- Text in German (the owner's language); dates and numbers in the device locale: `toLocaleString(undefined, …)`,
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
data lives only in the harness mock. If the app needs a source none of these has (Health, location,
contacts, a service that is not connected), do not fake it: build what works, show a calm hint where the
data would be, and name the missing source in your report (Orbit's "An T3 Code senden" path).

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
  <button class="orbit-button">Hinzufügen</button>
</form></dialog>
```

Subpages: `history.pushState({ id }, "")` when one opens and render from `event.state` on `popstate`;
Orbit's Back then steps back inside the page instead of closing the app. With the keyboard open a
`position: fixed` bottom bar ends up under it: keep the action in the form or sheet, or make it
`position: sticky; bottom: 0` inside the scrolling content.

### Orbit checks the design

`tools.orbit.miniapps.validate` and `put` return `designIssues` next to the validity issues, the same check
Orbit's own generator runs. They never make a manifest invalid. Fix every `error` (today: text below 11 px).
`warning`s mean the page looks less native: an own viewport tag, website chrome, other fonts, hard-coded
colors, `:hover` without `:active`, hover-only content, widths over the phone's, a fixed locale, hard-coded
records without an `orbit.data` / `orbit.executor` call, `fetch` to an external API. Fix them unless the
app really needs it (a game's own palette, a deliberate scroller) and say why in your report.

### Reference and checklist

A compact reference, after the bundled Agenda app (`docs/examples/agenda.miniapp.json`):

```html
<h1 class="orbit-title">Heute</h1>
<h2 class="orbit-section-header">Erinnerungen</h2>
<div class="orbit-list" id="reminders"><p class="orbit-row orbit-loading">Lädt …</p></div>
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
        : [el("div", "orbit-empty", data.access === "denied" ? "Erlaube Orbit den Zugriff in den Einstellungen." : "Alles erledigt.")]));
    } catch { list.replaceChildren(el("div", "orbit-empty", "Gerade nicht erreichbar.")); }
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
- [ ] Loading, empty, denied and error states in German; dates and numbers in the device locale.
- [ ] Every action is a visible button or control; nothing depends on hover or swipe.
- [ ] No design errors from `validate`; the harness passes on all four sizes and the screenshots look right.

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
const unsubscribe = orbit.data.subscribe(() => reload())   // reminders or calendars changed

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

There is no bridge for Health, contacts, location or notifications in web apps yet. An app that needs
them is an Orbit change: say so in your report.

## 3. Test with the harness

Write the two files below into `apps/<app-id>/`. `harness.mjs` puts a mock `window.orbit` with sample
data in front of your page (the way Orbit injects the real one), writes `test.html`, and, when Playwright
can start Chromium, opens it headless four times: the phone at 393×852 in light and dark mode, and the
unfolded Duo at 1000×700 and 700×1000 with `--orbit-safe-right: 56px` for its system column. Each run
saves `screenshot-<run>.png` and fails on a page error or `console.error`, an empty page, sideways
scrolling, visible text under 13 px (SVG text is not measured) and touch targets under 44×44 px (a control
counts with its label, so a checkbox in a `label.orbit-row` passes; links inside running text are skipped). `checks.js` is where your app's own
checks go. Exit code 0 means passed, 1 failed, 2 not run in a browser.

```sh
cd apps/<app-id>
node harness.mjs manifest.json          # builds test.html, runs it when a browser is available
```

If it prints `NOT TESTED` (Playwright missing or Chromium not starting), try
`npm i -D playwright && npx playwright install chromium` in the workspace once (or use a Chromium already on
the machine). `NOT TESTED` is not a pass: if no headless browser can run, at least run
`tools.orbit.miniapps.validate`, and say in your report that the page never ran in a browser.

Look at the screenshots. Test the flows the request asks for in `checks.js` (tap through screens, add
and remove items, check a game's rules); the mock records every write in `window.__orbitMock.writes`.

`harness.mjs`:

```js
// Orbit web app test harness: mock window.orbit with sample data, no real user data.
// Usage: node harness.mjs manifest.json [--no-browser]. Exit 0: passed, 1: failed, 2: not run in a browser.
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const manifestPath = resolve(process.argv[2] ?? "manifest.json");
const noBrowser = process.argv.includes("--no-browser");
const dir = dirname(manifestPath);
const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
const html = manifest.web?.html ?? "";
const problems = [];
if (manifest.formatVersion !== 2) problems.push("formatVersion must be 2");
if (manifest.web?.bridgeVersion !== 1) problems.push("web.bridgeVersion must be 1");
if (!/<html|<body/i.test(html)) problems.push("web.html must contain <html or <body");
const bytes = Buffer.byteLength(html, "utf8");
if (bytes > 262144) problems.push(`web.html is ${bytes} bytes; the limit is 262144`);
else if (bytes > 65536) console.warn(`note: web.html is ${bytes} bytes; aim for 65536 or less`);
if (/(src|href)=["']http:\/\//i.test(html)) problems.push("plain http is blocked; use https");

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
  const calendars = [{ title: "Privat", color: "#34c759", default: true }, { title: "Arbeit", color: "#007aff", default: false }];
  const lists = [{ title: "Erinnerungen", color: "#ff9500", default: true }, { title: "Einkauf", color: "#af52de", default: false }];
  let nextId = 100;
  const events = [
    { id: "e1", title: "Standup", start: iso(day(0, 9)), end: iso(day(0, 9, 15)), allDay: false, location: null, notes: null, calendar: "Arbeit", color: "#007aff", recurring: true },
    { id: "e2", title: "Mittagessen mit Alex", start: iso(day(0, 12, 30)), end: iso(day(0, 13, 30)), allDay: false, location: "Café Mitte", notes: null, calendar: "Privat", color: "#34c759", recurring: false },
    { id: "e3", title: "Zahnarzt", start: iso(day(1, 8)), end: iso(day(1, 9)), allDay: false, location: null, notes: "Karte mitnehmen", calendar: "Privat", color: "#34c759", recurring: false },
    { id: "e4", title: "Urlaub", start: iso(day(3)), end: iso(day(5)), allDay: true, location: null, notes: null, calendar: "Privat", color: "#34c759", recurring: false },
  ];
  const reminders = [
    { id: "r1", title: "Milch kaufen", notes: null, due: iso(day(0)), dueHasTime: false, priority: 0, list: "Einkauf", color: "#af52de", completed: false, completedAt: null },
    { id: "r2", title: "Steuer abgeben", notes: "Belege im Ordner", due: iso(day(-1, 18)), dueHasTime: true, priority: 1, list: "Erinnerungen", color: "#ff9500", completed: false, completedAt: null },
    { id: "r3", title: "Pflanzen gießen", notes: null, due: null, dueHasTime: null, priority: 0, list: "Erinnerungen", color: "#ff9500", completed: false, completedAt: null },
    { id: "r4", title: "Paket abholen", notes: null, due: iso(day(-2)), dueHasTime: false, priority: 0, list: "Erinnerungen", color: "#ff9500", completed: true, completedAt: iso(day(-1, 10)) },
  ];
  const state = { access: { calendar: "granted", reminders: "granted" }, confirmDeletes: true, writes: [], closed: false, executor: {} };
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
    return fail("invalid_params", "source must be calendar or reminders");
  };
  const confirmDelete = () => (state.confirmDeletes ? Promise.resolve() : fail("cancelled", "The user said no."));
  const record = (kind, payload) => state.writes.push({ kind, ...clone(payload) });
  const remindersApi = {
    create(fields) {
      if (!fields || !fields.title) return fail("invalid_params", "title is required");
      const list = lists.find((l) => l.title === (fields.list ?? "Erinnerungen"));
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
      const cal = calendars.find((c) => c.title === (fields.calendar ?? "Privat"));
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
  window.__orbitMock = { state, events, reminders, executor: state.executor, writes: state.writes, setAccess: (source, value) => { state.access[source] = value; changed(); } };
  Object.defineProperty(window, "orbit", { value: Object.freeze({
    bridgeVersion: 1, app: { id: ${JSON.stringify(manifest.id ?? "test")}, name: ${JSON.stringify(manifest.name ?? "Test")}, tint: colors.tint },
    theme, data: { get, subscribe(listener) { listeners.add(listener); return () => listeners.delete(listener); } },
    reminders: remindersApi, calendar: calendarApi, executor: executorApi, haptic() {}, close() { state.closed = true; },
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
writeFileSync(join(dir, "test.html"), page);
writeFileSync(join(dir, "index.html"), html);
if (problems.length) { console.error("FAIL\n- " + problems.join("\n- ")); process.exit(1); }
console.log(`wrote test.html (${bytes} bytes of web.html)`);
if (noBrowser) { console.log("NOT TESTED: --no-browser, only the static checks ran."); process.exit(2); }

let chromium;
try { ({ chromium } = await import("playwright")); } catch {
  console.log("NOT TESTED: Playwright is not installed, so the page never ran. Install it (npm i -D playwright && npx playwright install chromium) and run again.");
  process.exit(2);
}
const checksPath = join(dir, "checks.js");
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
];
let failed = false;
for (const run of runs) {
  const context = await browser.newContext({ viewport: { width: run.width, height: run.height }, deviceScaleFactor: 2, colorScheme: run.dark ? "dark" : "light", hasTouch: true, isMobile: true });
  const tab = await context.newPage();
  const errors = [];
  tab.on("pageerror", (e) => errors.push("page error: " + e.message));
  tab.on("console", (m) => { if (m.type() === "error") errors.push("console.error: " + m.text()); });
  await tab.goto("file://" + join(dir, "test.html") + `?dark=${run.dark ? 1 : 0}&duo=${run.duo ? 1 : 0}`);
  await tab.waitForLoadState("networkidle").catch(() => {});
  await tab.waitForTimeout(500);
  const shot = join(dir, `screenshot-${run.name}.png`);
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

`checks.js` runs once per size with Playwright's `page` and `run` (`{ name, width, height, dark, duo }`); throw
to fail. For example:

```js
await page.getByRole("button", { name: "Hinzufügen" }).click();
await page.getByRole("textbox").fill("Zahnbürste");
await page.keyboard.press("Enter");
if (!(await page.getByText("Zahnbürste").isVisible())) throw new Error("new item not shown");
const writes = await page.evaluate(() => window.__orbitMock.writes);
// Denied access must show an empty state, not an error:
await page.evaluate(() => window.__orbitMock.setAccess("reminders", "denied"));
```

`window.__orbitMock` also has `events`, `reminders` and `state.confirmDeletes` (set it to `false` to make
deletes reject with `cancelled`).

## 4. Publish

1. `tools.orbit.miniapps.validate({ manifest })`; fix every issue and every `designIssues` error.
2. **New app:** `tools.orbit.miniapps.put({ manifest, source, baseRevision: 0 })`. `MINIAPP_CONFLICT`
   means the id is taken: pick another.
3. **Edit of an existing app id:** `tools.orbit.miniapps.get({ id })`, change its manifest, set
   `version` to the stored one plus one and keep the `id`, then
   `tools.orbit.miniapps.put({ manifest, source, baseRevision: <revision from get> })`. On
   `MINIAPP_CONFLICT`, get it again and merge. If `get` finds nothing (the app only lived on the phone),
   build it from the manifest in your task with the same id and `baseRevision: 0`.
4. `source`: exactly the string your task gives (Orbit uses it to know the build is done and that later
   edits go back to an agent). Without one, use `"t3-code thread <your thread id>"`.

Orbit syncs on its own; the app opens on the phone when the owner taps "<Name> is ready".

## 5. Report back

End with a short message the owner reads in T3 Code:

- the app id and version you published;
- what you tested (harness on all four sizes, or only validation because it printed `NOT TESTED`) and what
  passed, plus any design warnings you kept and why;
- anything that does not work yet, and any Orbit change the app would need (new bridge call, data
  source, native feature), one line each.
