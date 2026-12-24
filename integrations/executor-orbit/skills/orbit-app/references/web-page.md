Part of the `orbit-app` skill: the page of an Orbit app. SKILL.md has the package, deploying, widgets and the manifest.

## 3. The page

A web app is `formatVersion` 2 with `web` and the page in `ui/index.html`, one HTML document with full HTML,
CSS and JS that Orbit shows in a web view. It talks to the phone through the `window.orbit` bridge; the API
is documented in [`docs/orbit.d.ts`](https://github.com/hrudek/orbit/blob/main/docs/orbit.d.ts) in the Orbit repo.

- `web.bridgeVersion`: `1`, required; a newer one is rejected.
- `ui/index.html`: hard limit 262144 UTF-8 bytes (256 KB); aim for about 64 KB and move big scripts to
  `ui/public/`. It must contain `<html` or `<body`.
- `web.actions`: reserved; bridge version 1 gives the page no way to run actions, so leave it out (only
  `health.*`, `calendar.*` and `reminders.*` actions from [Actions](actions.md) would validate).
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
