import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { decode } from "fast-png";
import { bindings, format, samples, template } from "../preview/data.js";
import { preview, render, sizes } from "../preview/index.js";
import { layout } from "../preview/layout.js";
import { reference } from "./reference.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const weather = read("../../docs/fixtures/weather-legacy.json");
const steps = read("../../docs/examples/steps.miniapp.json");

test("preview renders each requested family to a 2x PNG, including medium fallback for large", () => {
  const { previews, issues } = preview({ manifest: steps, families: Object.keys(sizes) });
  assert.deepEqual(issues, []);
  assert.equal(previews.length, 6);
  for (const { family, image, findings } of previews) {
    const [w, h] = sizes[family];
    assert.equal(image.type, "image");
    assert.equal(image.mimeType, "image/png");
    const png = decode(Buffer.from(image.data, "base64"));
    assert.deepEqual([png.width, png.height], [w * 2, h * 2]);
    assert.ok(findings.some(f => f.rule === "sf-symbol-approximate" && f.severity === "info"));
  }
});

test("preview accepts packages and reports invalid inputs before rendering", () => {
  const { id, ...manifest } = weather;
  const files = [{ path: "orbit.json", content: JSON.stringify({ package: { formatVersion: 1 }, manifest }) }];
  const families = ["systemSmall"];
  assert.deepEqual(preview({ files, families }), preview({ manifest: weather, families }));
  for (const input of [{}, { files: [] }, { files, manifest }, { manifest }, { files, now: "invalid" },
    { files, data: { x: {} } }, { files, families: ["constructor"] }]) {
    const result = preview(input);
    assert.ok(result.issues.length);
    assert.deepEqual(result.previews, []);
  }
});

test("a strip of columns between spacers cuts the sunset time at default size, like the device", () => {
  const columns: object[] = [];
  for (let i = 1; i <= 6; i++) {
    const hour = "weather.hour" + i;
    if (i > 1) columns.push({ type: "spacer", minLength: 0 });
    columns.push({ type: "vstack", spacing: 6, children: [
      { type: "text", text: `{${hour}.time}`, size: 13, weight: "semibold", lineLimit: 1 },
      { type: "symbol", name: `{${hour}.symbol}`, fallback: "cloud", renderingMode: "multicolor", size: 17 },
      { type: "text", text: `{${hour}.temperature:number}°`, size: 13, weight: "semibold", lineLimit: 1 },
    ] });
  }
  const medium = structuredClone(weather.widgets.systemMedium);
  medium.children[1] = { type: "hstack", children: columns };
  const data = samples({}, { "weather.hour1.time": "16:25", "weather.hour1.symbol": "sunset.fill", "weather.hour2.time": "17" });
  const result = render({ ...weather, widgets: { ...weather.widgets, systemMedium: medium } }, "systemMedium", data);
  const cut = result.findings.find(f => f.rule === "text-truncated" && f.text === "16:25")!;
  assert.equal(cut.dynamicType, "large");
  assert.equal(cut.path, "widgets.systemMedium.children[1].children[0].children[0]");
  assert.ok(cut.available < cut.required);

  const strip = layout(medium.children[1], "strip", data, { w: 332, h: 60 });
  const [first, ...rest] = strip.children.filter(c => c.node.type === "vstack");
  const gaps = strip.children.filter(c => c.node.type === "spacer").map(c => c.w);
  assert.equal(first.x, 0);
  assert.equal(Math.round(rest.at(-1)!.x + rest.at(-1)!.w), 332);
  assert.ok(gaps.every(gap => Math.abs(gap - first.w) < 0.01));
});

test("the equal-width example columns keep 16:25 at default size and shift with symbol bounds", () => {
  const data = samples({}, { "weather.hour2.time": "16:25", "weather.hour2.symbol": "sunset.fill" });
  const medium = render(weather, "systemMedium", data);
  assert.ok(!medium.findings.some(f => f.rule === "text-truncated" && f.text === "16:25"));
  assert.ok(medium.findings.some(f => f.rule === "misaligned-row" && f.baseline !== f.referenceBaseline));
});

test("fixed labels, flexible gaps and equal icon rows fit the reference", () => {
  const result = render(reference, "systemMedium", samples());
  assert.deepEqual(result.findings, []);
  const { data } = decode(Buffer.from(result.image.data, "base64"));
  assert.deepEqual([...data.slice(4 * 728 * 170, 4 * 728 * 170 + 4)], [30, 30, 46, 255]);
  assert.ok(Buffer.from(data).includes(Buffer.from([249, 226, 175, 255])));
});

test("sample values cover the catalog and honor state, clock, missing values and overrides", () => {
  const data = samples({ goal: { initial: 42 } }, { "calendar.next.title": null, "location.place": "Paris" }, "2026-03-07T08:13:00Z");
  for (const key of Object.keys(bindings)) assert.ok(key in data && data[key] !== undefined, key);
  assert.equal(template(data, "{{{location.place}}} {date.now:time} {state.goal} {calendar.next.title}"), "{Paris} 09:13 42 –");
  assert.equal(samples()["location.place"], "Elmsted");
  assert.equal(format({ "health.dietaryWater.today": 1500 }, "health.dietaryWater.today", "unit"), "1,5\u00a0l");
});

test("offset and negative spacing affect visible bounds, opacity affects contrast on a shape", () => {
  const result = render({ ...reference, widgets: { systemSmall: { type: "zstack", children: [
    { type: "shape", shape: "rectangle", fill: "#ffffff" },
    { type: "hstack", spacing: -4, children: [
      { type: "text", size: 10, text: "Hello", color: "black", opacity: 0.1 },
      { type: "text", size: 13, text: "test", color: "black" },
      { type: "icon", name: "question", offset: { x: 120 } },
    ] },
  ] } } }, "systemSmall", samples());
  assert.deepEqual(result.findings.map(f => f.rule).sort(), ["low-contrast", "tiny-text", "widget-overflow"]);
});

test("switch selects numeric cases, null selects default, zstack overlap is intentional", () => {
  const manifest = { ...reference, widgets: { systemSmall: { type: "switch", value: "weather.temperature",
    cases: { "10": { type: "text", size: 9, text: "case" } },
    default: { type: "zstack", children: [{ type: "shape" }, { type: "icon", name: "question" }] },
  } } };
  const branch = render(manifest, "systemSmall", samples());
  assert.equal(branch.findings[0].path, "widgets.systemSmall.cases.10");
  assert.deepEqual(render(manifest, "systemSmall", samples({}, { "weather.temperature": null })).findings, []);
});

test("contrast uses the local gradient, stack fill and large text threshold", () => {
  const result = render({ ...reference, widgets: {
    background: { colors: ["#000000", "#FFFFFF"] },
    systemSmall: { type: "vstack", spacing: 0, children: [
      { type: "text", text: "Top", size: 13, color: "white" },
      { type: "spacer" },
      { type: "vstack", spacing: 0, background: "white", children: [
        { type: "text", text: "Small", size: 13, color: "#888888" },
        { type: "text", text: "Large", size: 18, color: "#888888" },
      ] },
      { type: "text", text: "Bottom", size: 13, color: "white" },
    ] },
  } }, "systemSmall", samples());
  assert.deepEqual(result.findings.map(f => [f.rule, f.path, f.threshold]), [
    ["low-contrast", "widgets.systemSmall.children[2].children[0]", 4.5],
    ["low-contrast", "widgets.systemSmall.children[3]", 4.5],
  ]);
});

const widget = (systemSmall: object, state?: object) => render({ ...reference, state, widgets: { systemSmall } } as never, "systemSmall",
  samples(state as never));
const rules = (result: ReturnType<typeof render>) => result.findings.map(f => f.rule);

test("state samples read like the app: flags as 1 or 0, numbers within min, list counts, switch on a flag", () => {
  const state = { on: { kind: "flag", initial: true }, n: { kind: "number", min: 10 }, items: { kind: "list" } };
  const data = samples(state as never);
  assert.equal(template(data, "{state.on} {state.n} {state.items.count}"), "1 10 0");
  const result = widget({ type: "switch", value: "state.on", cases: { "1": { type: "text", text: "on", size: 9 }, "0": { type: "text", text: "off" } } }, state);
  assert.deepEqual(result.findings.map(f => f.path), ["widgets.systemSmall.cases.1"]);
});

test("dates follow the sample clock's time zone", () => {
  assert.equal(template(samples({}, { "weather.sunset": "2026-12-16T15:25:00Z" }), "{weather.sunset:time} {date.now:date}"), "16:25 16.12.2026");
});

test("rows are compared only across three or more repeated columns", () => {
  const head = { type: "hstack", children: [
    { type: "vstack", children: [{ type: "text", text: "Rain", size: 13 }, { type: "icon", name: "question", size: 17 }] },
    { type: "vstack", children: [{ type: "icon", name: "question", size: 17 }, { type: "text", text: "Rain", size: 13 }] },
  ] };
  const stats = { type: "hstack", children: [
    { type: "vstack", alignment: "leading", children: [{ type: "text", text: "Steps", style: "caption" }, { type: "text", text: "6,843", style: "largeTitle" }] },
    { type: "spacer" },
    { type: "vstack", alignment: "trailing", children: [{ type: "text", text: "Goal", style: "caption" }, { type: "text", text: "10,000", style: "headline" }] },
  ] };
  assert.ok(!rules(widget(head)).includes("misaligned-row"));
  assert.ok(!rules(widget(stats)).includes("misaligned-row"));
});

test("negative spacing may overlap neighbours, offsets and circular masks may not", () => {
  const tight = { type: "hstack", spacing: -6, children: [{ type: "shape", frame: { width: 20, height: 20 } }, { type: "shape", frame: { width: 20, height: 20 } }] };
  assert.ok(!rules(widget(tight)).includes("sibling-overlap"));
  const nested = { type: "vstack", spacing: 14, children: [
    { type: "text", text: "Title", size: 13 },
    { type: "hstack", children: [{ type: "text", text: "Title", size: 13, offset: { y: -30 } }] },
  ] };
  assert.ok(rules(widget(nested)).includes("sibling-overlap"));
  const circular = render({ ...reference, widgets: { accessoryCircular: { type: "vstack", children: [
    { type: "text", text: "Rain later", size: 13 }, { type: "spacer" },
  ] } } } as never,
    "accessoryCircular", samples());
  assert.ok(rules(circular).includes("widget-mask"));
});

test("weather glyph ink that leaves its square counts for sibling overlap", () => {
  const row = (spacing: number) => ({ type: "hstack", spacing, children: [
    { type: "icon", name: "{weather.hour1.icon}", fallback: "weather.cloud", size: 17 }, { type: "text", text: "Rain", size: 13 },
  ] });
  const draw = (systemSmall: object) => rules(render({ ...reference, widgets: { systemSmall } } as never, "systemSmall",
    samples({}, { "weather.hour1.icon": "weather.partly-day" })));
  assert.ok(draw(row(0)).includes("sibling-overlap"));
  assert.ok(!draw(row(4)).includes("sibling-overlap"));
  assert.ok(!rules(widget({ ...row(0), children: [{ type: "icon", name: "drop", size: 17 }, { type: "text", text: "Rain", size: 13 }] })).includes("sibling-overlap"));
  const speaker = (weight: string) => rules(widget({ type: "hstack", spacing: 0, children: [
    { type: "icon", name: "speaker-simple-x", weight, size: 64 }, { type: "text", text: "Mute", size: 13 },
  ] }));
  assert.ok(!speaker("regular").includes("sibling-overlap"));
  assert.ok(!speaker("fill").includes("sibling-overlap"));
  assert.ok(speaker("bold").includes("sibling-overlap"));
  const edge = render({ ...reference, widgets: { accessoryRectangular: { type: "hstack", children: [
    { type: "icon", name: "weather.partly-day", size: 17 }, { type: "spacer" },
  ] } } } as never, "accessoryRectangular", samples());
  assert.ok(rules(edge).includes("widget-overflow"));
});

test("a truncation at larger type is reported even when a dynamic sibling causes it", () => {
  const result = widget({ type: "hstack", spacing: 4, children: [
    { type: "text", text: "Wednesday", size: 13, lineLimit: 1 },
    { type: "text", text: "Sunny", style: "body", lineLimit: 1, layoutPriority: 1 },
  ] });
  const cut = result.findings.find(f => f.rule === "text-truncated" && f.text === "Wednesday");
  assert.equal(cut?.dynamicType, "xxxLarge");
});

test("deep or huge trees fail fast with an issue", () => {
  let node: object = { type: "text", text: "Hi" };
  for (let i = 0; i < 400; i++) node = { type: "vstack", children: [node] };
  const started = Date.now();
  const deep = preview({ manifest: { ...reference, widgets: { systemSmall: node } } });
  assert.match(deep.issues[0].message, /deeper than 12/);
  const wide = preview({ manifest: { ...reference, widgets: { systemSmall: { type: "vstack", children: Array.from({ length: 500 }, () => ({ type: "spacer" })) } } } });
  assert.match(wide.issues[0].message, /more than 400/);
  assert.ok(Date.now() - started < 1000);
});

test("a deep pre-2.3 layout previews, one deeper than Orbit reads gives an issue", () => {
  const fixture = (name: string) => JSON.parse(readFileSync(`../../docs/fixtures/manifests/${name}`, "utf8"));
  const widgets = { systemSmall: { type: "text", text: "Hi" } };
  const deep = preview({ manifest: { ...fixture("v1-deep-tree.json"), widgets } });
  assert.deepEqual([deep.issues, deep.previews.length], [[], 1]);
  const tooDeep = preview({ manifest: { ...fixture("v1-too-deep-tree.json"), widgets } });
  assert.equal(tooDeep.issues[0].path, "layout");
});

test("the locale formats dates, numbers, durations and units like the device", () => {
  const values = { "date.now": "2026-12-16T15:25:00Z", "health.steps.today": 6843, "health.sleep.asleep": 27120,
    "health.steps.progress": 0.68, "health.workout.last.distance": 4200, "weather.temperature": 9.5 };
  const text = "{date.now:weekday}|{date.now:date}|{date.now:time}|{health.steps.today:number}|{health.sleep.asleep:duration}|" +
    "{health.steps.progress:percent}|{health.workout.last.distance:unit}|{weather.temperature}|{weather.temperature:unit}";
  const at = (locale: string) => template(samples({}, values, values["date.now"], locale), text).split("|");
  assert.deepEqual(at("de-DE"), ["Mittwoch", "16.12.2026", "16:25", "6.843", "7 Std., 32 Min.", "68\u00a0%", "4,2 km", "10", "10 °C"]);
  assert.deepEqual(at("en-US"), ["Wednesday", "12/16/2026", "4:25 PM", "6,843", "7 hr, 32 min", "68%", "2.61 mi", "10", "49 °F"]);
  assert.match(preview({ manifest: weather, locale: "no such locale!" }).issues[0].path, /locale/);
});

test("a valid tree near the limits previews every family quickly", () => {
  const branch = (depth: number): object => depth === 0 ? { type: "text", text: "Hi there", size: 11, lineLimit: 1 }
    : { type: depth % 2 ? "hstack" : "vstack", children: [branch(depth - 1), { type: "spacer" }, branch(depth - 1)] };
  const tree = branch(7);
  const started = Date.now();
  const result = preview({ manifest: { ...reference, widgets: Object.fromEntries(Object.keys(sizes).map(f => [f, tree])) } });
  assert.deepEqual(result.issues, []);
  assert.equal(result.previews.length, 6);
  assert.ok(Date.now() - started < 3000, `${Date.now() - started} ms`);
});
