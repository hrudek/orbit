import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { Validator, type Schema } from "@cfworker/json-schema";
import { manifestSchema } from "../schema.js";
import { assemblePackage } from "../package.js";
import { titleMatch } from "../queries.js";
import { hasDocumentTag, maxWebHtmlBytes, templateKeys, validateManifest } from "../validate.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const hello = () => read("examples/hello-orbit.json");

test("accepts the steps example and the Hello Orbit example", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/steps.miniapp.json")), []);
  assert.deepEqual(validateManifest(hello()), []);
});

test("revision 2.2: accepts the weather widget, checks dynamic symbols, palettes, backgrounds and text sizes", () => {
  const weather = read("../../docs/examples/weather.miniapp.json");
  assert.deepEqual(validateManifest(weather), []);
  const symbol = (fields: Record<string, unknown>) => {
    const manifest = hello();
    manifest.dataBindings.push("weather.symbol", "motion.activity.symbol", "weather.condition");
    manifest.widgets = { systemSmall: { type: "symbol", name: "{weather.symbol}", ...fields } };
    return validateManifest(manifest);
  };
  assert.deepEqual(symbol({ fallback: "cloud", renderingMode: "multicolor" }), []);
  assert.deepEqual(symbol({ name: "{motion.activity.symbol}", renderingMode: "palette", colors: ["white", "#FFD60A"] }), []);
  assert.deepEqual(symbol({ name: "{weather.condition}" }).map((issue) => issue.path), ["widgets.systemSmall.name"]);
  assert.match(symbol({ name: "{weather.condition}" })[0].message, /does not hold an SF Symbol name/);
  assert.deepEqual(symbol({ name: "{weather.hour1.symbol}" }), [
    { path: "widgets.systemSmall.name", message: '"weather.hour1.symbol" is missing from dataBindings' },
  ]);
  assert.deepEqual(symbol({ name: "cloud.{weather.symbol}" }).map((issue) => issue.path), ["widgets.systemSmall.name"]);
  assert.deepEqual(symbol({ colors: ["red", "green", "blue", "pink"] }).map((issue) => issue.path), ["widgets.systemSmall.colors"]);
  weather.widgets.systemMedium.children[0].children[0].background = { colors: ["#1E1E2E"] };
  weather.widgets.systemMedium.children[0].children[0].children[1].weight = "hairline";
  assert.deepEqual(validateManifest(weather).map((issue) => issue.path), [
    "widgets.systemMedium.children[0].children[0].background",
    "widgets.systemMedium.children[0].children[0].background.colors",
    "widgets.systemMedium.children[0].children[0].children[1].weight",
  ]);
});

test("revision 2.2: a wallpaper background with an optional dim and fallback", () => {
  const background = (value: unknown) => {
    const manifest = hello();
    manifest.widgets = { systemSmall: { type: "text", text: "Hi" }, background: value };
    return validateManifest(manifest);
  };
  assert.deepEqual(background({ wallpaper: true }), []);
  assert.deepEqual(background({ wallpaper: true, dim: 0.6, fallback: { colors: ["#1E1E2E", "black"], direction: "diagonal" } }), []);
  assert.deepEqual(background({ wallpaper: true, dim: 0.7 }).map((issue) => issue.path), ["widgets.background.dim"]);
  assert.deepEqual(background({ wallpaper: true, dim: "dark" }).map((issue) => issue.path), ["widgets.background.dim"]);
  assert.deepEqual(background({ wallpaper: true, fallback: { colors: ["red"] } }).map((issue) => issue.path), ["widgets.background.fallback"]);
  assert.deepEqual(background({ wallpaper: false, blur: 3 }).map((issue) => issue.path), ["widgets.background.wallpaper", "widgets.background.blur"]);
});

test("accepts the sleep example and generic Health keys", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/sleep.miniapp.json")), []);
  const manifest = hello();
  manifest.dataBindings.push("health.restingHeartRate.latest", "health.activity.move", "health.activity.moveGoal",
    "health.stateOfMind.latest.feeling", "health.gad7.score", "health.menopausalState.latestDate",
    "health.menopausalState.latestValue", "health.ecg.latest.classification", "health.medications.today.taken");
  manifest.layout.children.push(
    { type: "text", text: "{health.restingHeartRate.latest:unit}" },
    { type: "text", text: "{health.stateOfMind.latest.feeling} · {health.menopausalState.latestDate:date}" },
    { type: "number", value: "health.gad7.score" },
    { type: "text", text: "{health.menopausalState.latestValue} · {health.ecg.latest.classification}" },
    { type: "progress", value: "health.medications.today.taken", goal: 2 },
    { type: "ring", value: "health.activity.move", goal: "health.activity.moveGoal" },
  );
  assert.deepEqual(validateManifest(manifest), []);
});

test("accepts calendar, reminder, birthday, weather, motion and battery keys", () => {
  const manifest = hello();
  manifest.dataBindings.push("calendar.next.title", "calendar.next.start", "reminders.overdue.count", "contacts.birthdays.next.name",
    "weather.temperature", "weather.precipitation", "motion.activity", "device.battery.level");
  manifest.layout.children.push(
    { type: "text", text: "{calendar.next.title} {calendar.next.start:time} · {contacts.birthdays.next.name}" },
    { type: "text", text: "{weather.temperature:unit} {weather.precipitation:percent} · {motion.activity}" },
    { type: "number", value: "reminders.overdue.count" },
    { type: "progress", value: "device.battery.level", goal: 1 },
  );
  assert.deepEqual(validateManifest(manifest), []);
});

test("accepts shift keys", () => {
  const manifest = hello();
  manifest.dataBindings.push("shift.next.kind", "shift.next.start", "shift.next.days", "shift.day1.kind", "shift.day7.kind", "shift.count7d");
  manifest.layout.children.push(
    { type: "text", text: "{shift.next.kind} {shift.next.start:time} · {shift.day1.kind} {shift.day7.kind}" },
    { type: "number", value: "shift.next.days" },
    { type: "number", value: "shift.count7d" },
  );
  assert.deepEqual(validateManifest(manifest), []);
});

test("accepts upcoming calendar keys", () => {
  const manifest = hello();
  manifest.dataBindings.push("calendar.upcoming1.title", "calendar.upcoming1.start", "calendar.upcoming1.allDay", "calendar.upcoming8.days", "calendar.upcoming8.color", "calendar.upcoming.count");
  manifest.layout.children.push(
    { type: "text", text: "{calendar.upcoming1.title} {calendar.upcoming1.start:time} {calendar.upcoming8.color}" },
    { type: "number", value: "calendar.upcoming1.allDay" },
    { type: "number", value: "calendar.upcoming8.days" },
    { type: "number", value: "calendar.upcoming.count" },
  );
  assert.deepEqual(validateManifest(manifest), []);
});

test("explains unknown and non-numeric Health keys", () => {
  const manifest = hello();
  manifest.dataBindings = ["health.heartRate.today", "health.workout.last.type"];
  manifest.layout.children.push({ type: "number", value: "health.workout.last.type" });
  const messages = validateManifest(manifest).map((issue) => `${issue.path}: ${issue.message}`);
  assert.deepEqual(messages, [
    'dataBindings[0]: unknown data key "health.heartRate.today"; see "Data keys" in the orbit-app skill',
    'layout.children[3].text: "health.steps.today" is missing from dataBindings',
    'layout.children[4].value: "health.workout.last.type" is not a number',
  ]);
});

test("names the field of a wrong option", () => {
  const manifest = hello();
  manifest.layout.children[1].style = "huge";
  manifest.tint = "rainbow";
  const paths = validateManifest(manifest).map((issue) => issue.path);
  assert.ok(paths.includes("layout.children[1].style"), paths.join());
  assert.ok(paths.includes("tint"), paths.join());
});

test("reports unknown components and missing required fields", () => {
  const manifest = hello();
  manifest.layout.children.push({ type: "slider", label: "Hi" }, { type: "ring", value: 1 });
  delete manifest.name;
  const issues = validateManifest(manifest);
  assert.ok(issues.some((issue) => issue.path === "layout.children[4].type" && /unknown component type "slider"/.test(issue.message)));
  assert.ok(issues.some((issue) => issue.path === "layout.children[5]" && /goal/.test(issue.message)));
  assert.ok(issues.some((issue) => /name/.test(issue.message)));
});

test("checks bindings and templates like MiniAppValidator", () => {
  const manifest = hello();
  manifest.dataBindings = [];
  manifest.layout.children.push({ type: "text", text: "{weather.temp}" }, { type: "text", text: "{date.now:fancy}" });
  manifest.layout.children.push({ type: "progress", value: "health.steps.today", goal: 10000 });
  const messages = validateManifest(manifest).map((issue) => `${issue.path}: ${issue.message}`);
  assert.ok(messages.some((m) => m.startsWith('layout.children[3].text: "health.steps.today" is missing from dataBindings')), messages.join("\n"));
  assert.ok(messages.some((m) => m.startsWith('layout.children[4].text: unknown data key "weather.temp"')), messages.join("\n"));
  assert.ok(messages.some((m) => m.startsWith('layout.children[5].text: invalid template: unknown format "fancy"')), messages.join("\n"));
  assert.ok(messages.some((m) => m.startsWith("layout.children[6].value")), messages.join("\n"));
});

test("rejects a whitespace-only name like MiniAppValidator", () => {
  const manifest = hello();
  manifest.name = "  \t";
  assert.deepEqual(validateManifest(manifest), [{ path: "name", message: "must not be only whitespace" }]);
});

test("parses templates like TextTemplate.swift", () => {
  assert.deepEqual(templateKeys("{{x}} {a} {b:number}"), ["a", "b"]);
  assert.match(templateKeys("{a") as string, /unclosed/);
  assert.match(templateKeys("a}") as string, /unmatched/);
  assert.match(templateKeys("{ }") as string, /empty/);
});

test("the skill's example is examples/hello-orbit.json as orbit.json", () => {
  const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
  const example = JSON.parse(skill.match(/## Example\n[\s\S]*?```json\n([\s\S]*?)```/)![1]);
  assert.deepEqual(example.package, { formatVersion: 1 });
  assert.deepEqual({ ...example.manifest, id: "hello-orbit" }, hello());
});

test("accepts the water example with actions, a form and state", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/water.miniapp.json")), []);
});

const withActions = (node: Record<string, unknown>, extra: Record<string, unknown> = {}) => {
  const manifest = { ...hello(), ...extra };
  manifest.layout.children.push(node);
  return validateManifest(manifest);
};
const has = (issues: { path: string; message: string }[], path: string, pattern: RegExp) =>
  issues.some((issue) => issue.path === path && pattern.test(issue.message));

test("rejects unknown actions, unknown and missing parameters, wrong types and ranges", () => {
  const issues = withActions({
    type: "button", title: "Go",
    actions: [
      { action: "health.logWaterz", params: {} },
      { action: "health.logWater", params: { milliliters: 6000 } },
      { action: "health.logWater", params: { liters: 1 } },
      { action: "health.logWater", params: { milliliters: "250" } },
      { action: "health.logWater" },
    ],
  });
  assert.ok(has(issues, "layout.children[4].actions[0].action", /must be one of/), JSON.stringify(issues));
  assert.ok(issues.some((issue) => issue.path.startsWith("layout.children[4].actions[1].params.milliliters")), JSON.stringify(issues));
  assert.ok(issues.some((issue) => issue.path.startsWith("layout.children[4].actions[2].params")), JSON.stringify(issues));
  assert.ok(issues.some((issue) => issue.path.startsWith("layout.children[4].actions[3].params.milliliters")), JSON.stringify(issues));
  assert.ok(issues.some((issue) => issue.path.startsWith("layout.children[4].actions[4]")), JSON.stringify(issues));
});

test("checks inputs, data references and state names", () => {
  const issues = withActions({
    type: "form", submitTitle: "Save",
    children: [{ type: "field", name: "note" }, { type: "toggle", title: "Done", name: "done" }],
    actions: [
      { action: "health.logWater", params: { milliliters: { input: "note" } } },
      { action: "health.logWater", params: { milliliters: { input: "missing" } } },
      { action: "health.logWater", params: { milliliters: { data: "health.steps.goal" } } },
      { action: "state.increment", params: { state: "notes" } },
      { action: "state.toggle", params: { state: "count" } },
    ],
  }, { state: { count: { kind: "number" }, notes: { kind: "list" } } });
  assert.ok(has(issues, "layout.children[4].actions[0].params.milliliters", /holds text, not number/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[4].actions[1].params.milliliters", /no field/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[4].actions[2].params.milliliters", /missing from dataBindings/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[4].actions[3].params.state", /is a list, not number/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[4].actions[4].params.state", /is a number, not flag/), JSON.stringify(issues));
});

test("keeps widgets read-only and requires declared state", () => {
  const manifest = hello();
  manifest.widgets.systemSmall = { type: "button", title: "Log", actions: [{ action: "system.haptic" }] };
  manifest.layout.children.push({ type: "number", value: "state.glasses" }, { type: "stepper", title: "x", state: "glasses" });
  const issues = validateManifest(manifest);
  assert.ok(has(issues, "widgets.systemSmall.type", /widgets are read-only/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[4].value", /not declared in state/), JSON.stringify(issues));
  assert.ok(has(issues, "layout.children[5].state", /not declared in state/), JSON.stringify(issues));
});

test("accepts only allowed link schemes, like the app", () => {
  const link = (url: string) => withActions({ type: "button", title: "Open", actions: [{ action: "system.openURL", params: { url } }] });
  assert.deepEqual(link("https://example.com/a"), []);
  assert.deepEqual(link("mailto:me@example.com"), []);
  assert.deepEqual(link("weather://"), []);
  for (const url of ["shortcuts://run-shortcut?name=x", "ftp://example.com", "javascript:alert(1)", "HTTPS://example.com"]) {
    assert.ok(link(url).some((issue) => issue.path.startsWith("layout.children[4].actions[0].params.url")), url);
  }
});

test("revision 2.3: accepts the widget recipes, checks icons and switches", () => {
  for (const recipe of ["steps-ring", "calendar-agenda", "birthday-countdown", "lock-screen"]) {
    assert.deepEqual(validateManifest(read(`../../docs/examples/${recipe}.miniapp.json`)), [], recipe);
  }
  const widget = (systemSmall: Record<string, unknown>) => {
    const manifest = hello();
    manifest.dataBindings.push("weather.condition");
    manifest.widgets = { systemSmall };
    return validateManifest(manifest);
  };
  assert.deepEqual(widget({ type: "icon", name: "cloud-sun", weight: "duotone", colors: { main: "#F9E2AF" }, fallback: "question" }), []);
  assert.deepEqual(widget({ type: "icon", name: "weather.storm", colors: { cloud: "white", bolt: "yellow" }, frame: { maxWidth: "infinity" } }), []);
  assert.deepEqual(widget({ type: "icon", name: "clowd" }), [
    { path: "widgets.systemSmall.name", message: 'unknown icon "clowd"; see docs/icons/icons.json' },
  ]);
  assert.deepEqual(widget({ type: "icon", name: "weather.rain", weight: "thin" }), []);
  for (const name of ["brand.anthropic", "brand.claude", "brand.deepseek", "brand.openai"]) {
    assert.deepEqual(widget({ type: "icon", name, colors: { main: "#D97757" } }), [], name);
  }
  assert.deepEqual(widget({ type: "icon", name: "sun", weight: "bold" }), []);
  assert.deepEqual(widget({ type: "icon", name: "weather.rain", weight: "regular" }), []);
  assert.deepEqual(widget({ type: "icon", name: "{weather.condition}", fallback: "nope" }), [
    { path: "widgets.systemSmall.name", message: '"weather.condition" does not hold an icon name; use an icon key such as weather.icon, weather.hour1.icon, weather.hour2.icon' },
    { path: "widgets.systemSmall.fallback", message: 'unknown icon "nope"; see docs/icons/icons.json' },
  ]);
  const choice = { type: "switch", value: "weather.condition", cases: { Rain: { type: "icon", name: "weather.rain" } } };
  assert.deepEqual(widget({ ...choice, default: { type: "text", text: "{weather.condition}", minScale: 0.5 } }), []);
  assert.deepEqual(widget({ ...choice, default: { type: "text", text: "{weather.high}" } }), [
    { path: "widgets.systemSmall.default.text", message: '"weather.high" is missing from dataBindings' },
  ]);
  assert.deepEqual(widget({ ...choice, value: "state.mode" }), [{ path: "widgets.systemSmall.value", message: '"state.mode" is not declared in state' }]);
  assert.deepEqual(widget({ ...choice, cases: { a: { type: "toggle", title: "T", state: "x" } } }).map((issue) => issue.path), [
    "widgets.systemSmall.cases.a.type",
  ]);
});

test("version 1 issues match main's validator exactly", () => {
  for (const { name, manifest, issues } of read("test/v1-issues.golden.json")) {
    assert.deepEqual(validateManifest(manifest), issues, name);
  }
});

const webApp = (html = "<!doctype html><html><body>Hi</body></html>", extra: Record<string, unknown> = {}) => ({
  formatVersion: 2, id: "web", name: "Web", symbol: "globe", tint: "teal", version: 1, dataBindings: [], widgets: {},
  web: { bridgeVersion: 1, html, ...extra },
});
const firstPath = (manifest: unknown) => validateManifest(manifest)[0]?.path;

test("accepts web apps with or without layout, and the example", () => {
  assert.deepEqual(validateManifest(read("examples/web-hello.json")), []);
  assert.deepEqual(validateManifest(webApp()), []);
  assert.deepEqual(validateManifest({ ...hello(), formatVersion: 2, web: webApp().web }), []);
  assert.deepEqual(validateManifest(webApp(undefined, { actions: ["health.logWater"], baseStyle: false })), []);
});

test("formatVersion 2 requires web with a layout and a supported bridge; formatVersion 1 forbids web", () => {
  const { web, ...noWeb } = webApp();
  assert.equal(firstPath({ ...noWeb, layout: hello().layout }), "web");
  assert.equal(firstPath(noWeb), "widgets");
  assert.deepEqual(validateManifest({ ...noWeb, dataBindings: hello().dataBindings, widgets: { systemSmall: hello().layout } }), []);
  assert.equal(firstPath({ ...hello(), web: webApp().web }), "web");
  assert.equal(firstPath(webApp(undefined, { bridgeVersion: 2 })), "web.bridgeVersion");
  assert.equal(firstPath({ ...webApp(), web: { bridgeVersion: 1 } }), "web");
});

test("limits web.html to 262144 UTF-8 bytes", () => {
  const filler = (bytes: number) => `<body>${"x".repeat(bytes - 13)}</body>`;
  assert.deepEqual(validateManifest(webApp(filler(maxWebHtmlBytes))), []);
  assert.equal(firstPath(webApp(filler(maxWebHtmlBytes + 1))), "web.html");
  assert.equal(firstPath(webApp(`<body>${"é".repeat(maxWebHtmlBytes / 2)}</body>`)), "web.html");
});

test("web.html needs a real <html> or <body> tag outside comments", () => {
  for (const html of ["<HTML lang=de>", "<body>", "<body/>", "<!-- x --><html\n>"]) assert.ok(hasDocumentTag(html), html);
  for (const html of ["<htmlx>", "<bodyguard>", "<!-- <html> -->", "<p>no document</p>", "<!-- <body> unterminated"]) {
    assert.ok(!hasDocumentTag(html), html);
  }
  assert.equal(firstPath(webApp("<!-- <html> --><div>Hi</div>")), "web.html");
});

test("web.actions must be unique catalog actions of health, calendar or reminders", () => {
  assert.equal(firstPath(webApp(undefined, { actions: ["health.logNothing"] })), "web.actions[0]");
  assert.equal(firstPath(webApp(undefined, { actions: ["notifications.schedule"] })), "web.actions[0]");
  assert.ok(validateManifest(webApp(undefined, { actions: ["health.logWater", "health.logWater"] })).length > 0);
});

// Size of a 256 KB web app on the wire. The change feed sends the manifest as JSON; the MCP `tools/call` result
// wraps that JSON as the text of a content item, which escapes it a second time.
test("measures the escaped JSON size of a 256 KB web app", () => {
  const wire = (html: string) => {
    const manifest = JSON.stringify(webApp(html));
    return { manifest: manifest.length, mcp: JSON.stringify({ result: { content: [{ type: "text", text: manifest }] } }).length };
  };
  const limit = maxWebHtmlBytes;
  const typical = "<body>" + 'const a = "b";\n'.repeat(Math.floor((limit - 13) / 15)) + "</body>";
  const worst = `<body>${'"'.repeat(limit - 13)}</body>`;
  const sizes = { typical: wire(typical), worst: wire(worst) };
  assert.ok(sizes.typical.manifest < 1.25 * limit && sizes.typical.mcp < 1.6 * limit, JSON.stringify(sizes));
  assert.ok(sizes.worst.manifest < 2.1 * limit && sizes.worst.mcp < 4.1 * limit, JSON.stringify(sizes));
});

test("shared manifest fixtures", () => {
  const dir = "../../docs/fixtures/manifests";
  const index = read(`${dir}/cases.json`);
  for (const { file, valid, path } of index.cases) {
    const issues = validateManifest(read(`${dir}/${file}`));
    if (valid) assert.deepEqual(issues, [], file);
    else assert.equal(issues[0]?.path, path, `${file}: ${JSON.stringify(issues)}`);
  }
  for (const { name, from, html, valid, path } of index.generated) {
    const manifest = read(`${dir}/${from}`);
    const fill = html.utf8Bytes - Buffer.byteLength(html.prefix) - Buffer.byteLength(html.suffix);
    manifest.web.html = html.prefix + html.repeat.repeat(fill / Buffer.byteLength(html.repeat)) + html.suffix;
    assert.equal(Buffer.byteLength(manifest.web.html), html.utf8Bytes, name);
    const issues = validateManifest(manifest);
    if (valid) assert.deepEqual(issues, [], name);
    else assert.equal(issues[0]?.path, path, name);
  }
});

test("a tree deeper than Orbit can read gives an issue, never a stack overflow", () => {
  const manifest = read("../../docs/fixtures/manifests/v1-too-deep-tree.json");
  const message = "nests deeper than 512 JSON levels, more than Orbit can read; flatten the layout";
  assert.deepEqual(validateManifest(manifest), [{ path: "layout", message }]);
  delete manifest.id;
  const { issues } = assemblePackage([{ path: "orbit.json", content: JSON.stringify({ package: { formatVersion: 1 }, manifest }) }]);
  assert.deepEqual(issues, [{ path: "manifest.layout", message }]);
});

test("a tree over the limits gets the same per-component checks as a small one", () => {
  const leaf = { type: "text", text: "x", goal: "health.steps.today" };
  const nested = (depth: number) => {
    let node: Record<string, unknown> = leaf;
    for (let level = 1; level < depth; level++) node = { type: "vstack", children: [node] };
    return node;
  };
  const wide = { type: "vstack", children: [leaf, ...Array.from({ length: 400 }, () => ({ type: "spacer" }))] };
  const check = (layout: unknown, widget: unknown = { type: "text", text: "hi" }) => {
    const manifest = hello();
    assert.ok(manifest.dataBindings.includes("health.steps.today"));
    manifest.layout = layout;
    manifest.widgets = { systemSmall: widget };
    return validateManifest(manifest);
  };
  const unknown = "unknown field; the format does not allow it";
  assert.deepEqual(check(nested(1)), [{ path: "layout.goal", message: unknown }]);
  assert.deepEqual(check(nested(12)), [{ path: `layout${".children[0]".repeat(11)}.goal`, message: unknown }]);
  assert.deepEqual(check(nested(13)), [{ path: `layout${".children[0]".repeat(12)}.goal`, message: unknown }]);
  assert.deepEqual(check(wide), [{ path: "layout.children[0].goal", message: unknown }]);
  assert.deepEqual(check({ type: "vstack", children: wide.children.slice(1) }, leaf), [{ path: "widgets.systemSmall.goal", message: unknown }]);
});

test("frame: a minimum must not be above its maximum", () => {
  const widget = (frame: Record<string, unknown>) => {
    const manifest = hello();
    manifest.widgets = { systemSmall: { type: "text", text: "x", frame } };
    return validateManifest(manifest);
  };
  assert.deepEqual(widget({ minWidth: 80, maxWidth: 40, minHeight: 20, maxHeight: 20 }), [
    { path: "widgets.systemSmall.frame.minWidth", message: "must not be above maxWidth" },
  ]);
  assert.deepEqual(widget({ minWidth: 80, maxWidth: "infinity", minHeight: 30, maxHeight: 10 }), [
    { path: "widgets.systemSmall.frame.minHeight", message: "must not be above maxHeight" },
  ]);
});

test("a component tree with an icon, shape or switch nests at most 12 levels and holds at most 400 components, checked in linear time", () => {
  const nested = (depth: number) => {
    let node: Record<string, unknown> = { type: "text", text: "x" };
    for (let level = 1; level < depth; level++) {
      node = level % 3 === 0 ? { type: "switch", value: "weather.condition", cases: { a: node } }
        : level % 3 === 1 ? { type: "vstack", children: [node] } : { type: "hstack", children: [node] };
    }
    return node;
  };
  const check = (tree: unknown, at: "layout" | "widgets") => {
    const manifest = hello();
    manifest.dataBindings.push("weather.condition");
    if (at === "layout") manifest.layout = tree;
    else manifest.widgets = { systemSmall: tree };
    return validateManifest(manifest);
  };
  const timed = (run: () => unknown) => {
    const start = performance.now();
    run();
    return performance.now() - start;
  };
  assert.deepEqual(check(nested(12), "layout"), []);
  let stacks: Record<string, unknown> = { type: "text", text: "x" };
  for (let level = 1; level < 12; level++) stacks = { type: level % 2 ? "vstack" : "hstack", children: [stacks] };
  assert.ok(timed(() => assert.deepEqual(check(stacks, "widgets"), [])) < 100);
  const deep = check(nested(13), "layout");
  assert.equal(deep.length, 1);
  assert.equal(deep[0].path, `layout${".cases.a.children[0].children[0]".repeat(4)}`);
  assert.equal(deep[0].message, "nests deeper than 12 levels; flatten the layout");
  assert.ok(timed(() => assert.equal(check(nested(30), "widgets").length, 1)) < 1000);
  assert.ok(timed(() => assert.equal(check(nested(5000), "widgets").length, 1)) < 1000);
  const children = (count: number, first: Record<string, unknown>) => ({ type: "vstack", children: Array.from({ length: count }, (_, index) =>
    index === 0 ? first : { type: "text", text: "x" }) });
  const shape = { type: "shape", shape: "circle" };
  assert.deepEqual(check(children(399, shape), "widgets"), []);
  assert.deepEqual(check(children(400, shape), "widgets"), [{ path: "widgets.systemSmall", message: "has more than 400 components" }]);
  assert.deepEqual(check(children(400, { type: "divider" }), "widgets"), []);
  stacks = { type: "vstack", children: [stacks] };
  assert.deepEqual(check(stacks, "layout"), []);
  assert.equal(check({ type: "vstack", children: [stacks, shape] }, "layout")[0].message,
    "nests deeper than 12 levels; flatten the layout");
});

test("the schema takes a dynamic icon name only from an icon key", () => {
  const icon = new Validator({ $id: manifestSchema.$id, $defs: manifestSchema.$defs, $ref: "#/$defs/icon" } as Schema, "2020-12", false);
  assert.ok(icon.validate({ type: "icon", name: "{weather.icon}" }).valid);
  assert.ok(!icon.validate({ type: "icon", name: "{weather.condition}" }).valid);
  assert.ok(!icon.validate({ type: "icon", name: "{state.icon}" }).valid);
});

test("revision 2.5: queries take checked parameters and their keys fit the query", () => {
  const base = read("../../docs/fixtures/manifests/v2-queries-calendar.json");
  const check = (queries: unknown, text = "{query.shifts.count}") =>
    validateManifest({ ...base, queries, widgets: { systemSmall: { type: "text", text } } }).map((issue) => `${issue.path}: ${issue.message}`);
  const shifts = { shifts: { source: "calendar", limit: 3 } };
  assert.deepEqual(check(shifts, "{query.shifts.1.title} {query.shifts.3.start:time} {query.shifts.total} {=item('shifts', 2, 'matched')}"), []);
  assert.deepEqual(check({ shifts: { source: "calendar", titleContains: "zahn" } }).map((issue) => issue.split(":")[0]), ["queries.shifts.titleContains"]);
  assert.deepEqual(check({ shifts: { source: "calendar", titleStartsWith: ["a".repeat(41)] } }).map((issue) => issue.split(":")[0]), ["queries.shifts.titleStartsWith[0]"]);
  assert.deepEqual(check({ shifts: { source: "calendar", titleContains: ["👩‍💻".repeat(10)] } }), []);
  assert.deepEqual(check({ shifts: { source: "calendar", allDay: "sometimes" } }).map((issue) => issue.split(":")[0]), ["queries.shifts.allDay"]);
  assert.deepEqual(check({ shifts: { source: "calendar", title: "Früh" } }), ["queries.shifts.title: unknown field; the format does not allow it"]);
  assert.deepEqual(check({ shifts: { source: "mail" } }).map((issue) => issue.split(":")[0]), ["queries.shifts.source"]);
  const many = Object.fromEntries(Array.from({ length: 11 }, (_, index) => [`q${index}`, { source: "calendar" }]));
  assert.deepEqual(check({ ...many, shifts: { source: "calendar" } }).map((issue) => issue.split(":")[0]), ["queries"]);
  assert.deepEqual(check(shifts, "{query.other.count}"), ['widgets.systemSmall.text: query "other" is not declared in queries']);
  assert.deepEqual(check(shifts, "{query.shifts.4.title}"), ['widgets.systemSmall.text: "query.shifts.4.title": query "shifts" has slots 1 to 3 (its limit)']);
  assert.match(check(shifts, "{=item('shifts', 1, 'name')}")[0], /calendar queries have no field "name"/);
  assert.deepEqual(check(shifts, "{=item('shifts', 'one', 'title')}"), ["widgets.systemSmall.text: item() argument 2 must be a number, not text"]);
  assert.match(check(shifts, "{=item('shifts', 1, text(1))}")[0], /item\(\) takes a query name and a field in quotes/);
  const number = validateManifest({ ...base, queries: shifts, widgets: { systemSmall: { type: "number", value: "query.shifts.1.title" } } });
  assert.deepEqual(number, [{ path: "widgets.systemSmall.value", message: '"query.shifts.1.title" is not a number' }]);
  assert.deepEqual(validateManifest({ ...base, dataBindings: ["query.shifts.count"] }).map((issue) => issue.path), ["dataBindings[0]"]);
});

test("revision 2.5: shared title filter cases fold case and accents and match whole words at the start", () => {
  const { cases } = read("../../docs/fixtures/title-filters.json");
  assert.ok(cases.length > 20);
  for (const { title, query, passes, matched } of cases) assert.deepEqual(titleMatch(title, query), passes ? { passes, matched } : { passes }, title);
});

test("revision 2.5: health, workouts and sleep queries check their parameters as the phone does", () => {
  const base = read("../../docs/fixtures/manifests/v2-queries-calendar.json");
  const check = (queries: unknown, text = "{query.q.count}") =>
    validateManifest({ ...base, queries, widgets: { systemSmall: { type: "text", text } } }).map((issue) => `${issue.path}: ${issue.message}`);
  const steps = { q: { source: "health", type: "stepCount", bucket: "week", buckets: 4 } };
  assert.deepEqual(check(steps, "{query.q.value} {query.q.4.value} {query.q.1.date:date}"), []);
  assert.deepEqual(check(steps, "{query.q.5.value}"), ['widgets.systemSmall.text: "query.q.5.value": query "q" has slots 1 to 4 (its limit)']);
  assert.deepEqual(check({ q: { source: "health", type: "stepCount", aggregate: "max" } }), ["queries.q.aggregate: stepCount is a cumulative quantity; use one of sum, avg"]);
  assert.deepEqual(check({ q: { source: "health", type: "heartRate", aggregate: "count" } }), ["queries.q.aggregate: heartRate is a discrete quantity; use one of avg, min, max, latest"]);
  assert.match(check({ q: { source: "health", type: "steps" } })[0], /^queries\.q\.type: must be a quantity or category type id/);
  assert.deepEqual(check({ q: { source: "health" } }).map((issue) => issue.split(":")[0]), ["queries.q"]);
  assert.deepEqual(check({ q: { source: "health", type: "stepCount", bucket: "day", days: 3 } }), ["queries.q.days: a bucketed query covers its buckets; leave out days"]);
  assert.deepEqual(check({ q: { source: "health", type: "stepCount", buckets: 3 } }), ["queries.q.buckets: needs bucket (day or week)"]);
  assert.deepEqual(check({ q: { source: "health", type: "stepCount", days: 91 } }).map((issue) => issue.split(":")[0]), ["queries.q.days"]);
  assert.deepEqual(check({ q: { source: "workouts", activity: "running" } }, "{query.q.5.distance} {query.q.1.type}"), []);
  assert.deepEqual(check({ q: { source: "workouts", activity: "Jogging" } }), ['queries.q.activity: "Jogging" is not a workout activity; use a name such as Running, Cycling or Yoga']);
  assert.deepEqual(check({ q: { source: "sleep", nights: 3 } }, "{query.q.3.asleep} {query.q.1.bedtime:time}"), []);
  assert.match(check({ q: { source: "sleep" } }, "{query.q.value}")[0], /unknown data key "query.q.value"/);
});

test("revision 2.5: title filter entries of only white space and accents are rejected in every source", () => {
  const { empty } = read("../../docs/fixtures/title-filters.json");
  const base = read("../../docs/fixtures/manifests/v2-queries-calendar.json");
  assert.ok(empty.length >= 3);
  for (const source of ["calendar", "reminders"]) {
    for (const param of ["titleStartsWith", "titleContains", "titleExcludes"]) {
      for (const entry of empty) {
        const issues = validateManifest({ ...base, queries: { shifts: { source, [param]: ["Früh", entry] } }, widgets: { systemSmall: { type: "text", text: "{query.shifts.count}" } } });
        assert.deepEqual(issues, [{ path: `queries.shifts.${param}`, message: "must hold texts with more than white space and accents" }], `${source} ${param} ${JSON.stringify(entry)}`);
      }
    }
  }
});

test("revision 2.5: reminders and birthdays queries check only their own parameters and fields", () => {
  const base = read("../../docs/fixtures/manifests/v2-queries-reminders-birthdays.json");
  const check = (queries: unknown, text = "{query.todo.count}") =>
    validateManifest({ ...base, queries, widgets: { systemSmall: { type: "text", text } } }).map((issue) => `${issue.path}: ${issue.message}`);
  const todo = { todo: { source: "reminders", completed: "include", limit: 3 } };
  assert.deepEqual(check(todo, "{query.todo.1.title} {query.todo.1.due:date} {query.todo.3.completedAt:time} {=item('todo', 2, 'days') < 0 ? 'late' : ''}"), []);
  assert.deepEqual(check({ todo: { source: "reminders", limit: 30 } }), ["queries.todo.limit: 30 is greater than 20"]);
  assert.deepEqual(check({ todo: { source: "reminders", undated: "sometimes" } }), ["queries.todo.undated: must be one of include, exclude, only"]);
  assert.deepEqual(check({ todo: { source: "reminders", days: 3 } }), ["queries.todo.days: unknown field; the format does not allow it"]);
  assert.deepEqual(check({ todo: { source: "reminders", titleMatches: "^Milch" } }), ["queries.todo.titleMatches: unknown field; the format does not allow it"]);
  assert.deepEqual(check({ todo: { source: "reminders", titleContains: "Milch" } }).map((issue) => issue.split(":")[0]), ["queries.todo.titleContains"]);
  assert.match(check(todo, "{query.todo.1.start}")[0], /reminders queries have no field "start"/);
  const people = { todo: { source: "birthdays", days: 366 } };
  assert.deepEqual(check(people, "{query.todo.1.name} {query.todo.1.date:date} {=item('todo', 1, 'age') + 1}"), []);
  assert.deepEqual(check({ todo: { source: "birthdays", days: 367 } }), ["queries.todo.days: 367 is greater than 366"]);
  assert.deepEqual(check({ todo: { source: "birthdays", lists: ["Home"] } }), ["queries.todo.lists: unknown field; the format does not allow it"]);
  assert.deepEqual(check({ todo: { source: "mail" } }), ["queries.todo.source: must be one of calendar, health, workouts, sleep, reminders, birthdays, executor"]);
});

test("revision 2.5: executor queries check their parameters, fields and values", () => {
  const base = read("../../docs/fixtures/manifests/v2-queries-executor.json");
  const check = (queries: unknown, text = "{query.mails.count}") =>
    validateManifest({ ...base, queries, widgets: { systemSmall: { type: "text", text } } }).map((issue) => `${issue.path}: ${issue.message}`);
  const mails = { mails: { source: "executor", path: "tools.orbit-mail.important", rows: "messages", fields: { subject: "subject", sender: "from.name" }, limit: 3 } };
  assert.deepEqual(check(mails, "{query.mails.1.subject} {query.mails.3.sender} {query.mails.updated:time} {query.mails.error} {=item('mails', 2, 'subject')}"), []);
  assert.deepEqual(check(mails, "{query.mails.1.body}"), ['widgets.systemSmall.text: "query.mails.1.body": this query\'s fields are sender, subject']);
  assert.deepEqual(check(mails, "{query.mails.subject}"), ['widgets.systemSmall.text: "query.mails.subject": a query with rows has only count, total, updated and error besides its rows']);
  const weather = { weather: { source: "executor", path: 'tools["open-weather"].now' } };
  assert.deepEqual(check(weather, "{query.weather.temperature} {query.weather.1.summary}"), []);
  assert.match(check(weather, "{query.weather.Temp}")[0], /is not a field name/);
  assert.deepEqual(check({ mails: { ...mails.mails, path: "tools.executor.apps.list" } }), ["queries.mails.path: cannot call Executor's own tools (tools.executor.*)"]);
  assert.deepEqual(check({ mails: { ...mails.mails, fields: { count: "n" } } }), ['queries.mails.fields: "count" is not a field name: not count, total, updated or error']);
  assert.deepEqual(check({ mails: { ...mails.mails, input: { text: "x".repeat(5000) } } }), ["queries.mails.input: must be at most 4096 bytes as JSON"]);
  for (const [param, value] of [["refreshMinutes", 10], ["rows", "a..b"], ["limit", 21], ["path", "mail.important"], ["days", 3]] as const) {
    assert.deepEqual(check({ mails: { ...mails.mails, [param]: value } }).map((issue) => issue.split(":")[0]), [`queries.mails.${param}`], param);
  }
  assert.deepEqual(check({ mails: { source: "executor" } }).map((issue) => issue.split(":")[0]), ["queries.mails"]);
  assert.deepEqual(check({ shifts: { source: "calendar", allDay: "sometimes" } }, "{query.shifts.count}").map((issue) => issue.split(":")[0]), ["queries.shifts.allDay"]);
});
