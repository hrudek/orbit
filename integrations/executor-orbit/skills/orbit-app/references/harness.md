Part of the `orbit-app` skill: the test harness for an Orbit page. SKILL.md has the package, deploying, widgets and the manifest.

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
and its widgets with the widget build loop (SKILL.md, Widgets).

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
